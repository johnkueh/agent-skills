import Darwin
import Foundation

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser.path
let cache =
  ProcessInfo.processInfo.environment["DISKLENS_HOME"] ?? home + "/Library/Caches/DiskLens"
let defaults =
  [
    "Projects", "src", "code", "dev", "Downloads", "Library/Application Support/Slack",
    "Library/Application Support/Code", "Library/Application Support/Spotify",
    "Library/Developer", "Library/Caches", "Library/pnpm",
    "Library/Logs", "Library/Application Support/Claude", "Library/Application Support/Codex",
    "Library/Application Support/Cursor", "Library/Application Support/Google",
    "Library/Application Support/Notion", "Library/Android", ".codex", ".claude", ".grok",
    ".cursor", ".npm", ".cache", ".cargo", ".gradle", ".android", ".rustup", ".local",
    ".config", ".bun", ".nvm", ".pnpm-store", ".docker", ".orbstack",
  ].map { home + "/" + $0 } + [
    "/private/tmp", "/private/var/folders", "/opt/homebrew", "/Applications", "/Library/Developer",
    "/usr/local",
  ]

struct LensError: LocalizedError, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
  var errorDescription: String? { description }
}

func encode<T: Encodable>(_ x: T) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
  return try encoder.encode(x)
}

func inside(_ item: String, _ root: String) -> Bool {
  item == root || item.hasPrefix(root == "/" ? "/" : root + "/")
}

func path(_ value: String) -> String {
  let normalized = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
    .standardizedFileURL.path
  if ["/var", "/tmp", "/etc"].contains(where: { inside(normalized, $0) }) {
    return "/private" + normalized
  }
  return normalized
}

func shortPath(_ p: String) -> String {
  inside(p, home) ? "~" + p.dropFirst(home.count) : p
}

func cleanLabel(_ s: String) -> String {
  let codes = s.unicodeScalars.map { scalar -> String in
    switch scalar.value {
    case 0...31, 127...159, 0x2028...0x202e, 0x2066...0x2069:
      return String(format: "\\u%04X", scalar.value)
    default: return String(scalar)
    }
  }
  return codes.joined()
}

func fileName(_ p: String) -> String {
  if p == "/" { return "/" }
  return String(p[p.index(after: p.lastIndex(of: "/") ?? p.startIndex)...])
}

func parentPath(_ p: String) -> String {
  guard let i = p.lastIndex(of: "/"), i != p.startIndex else { return "/" }
  return String(p[..<i])
}

func joinedPath(_ folder: String, _ name: String) -> String {
  folder == "/" ? "/" + name : folder + "/" + name
}

func volumeCapacity(_ directory: String = "/System/Volumes/Data") -> (total: UInt64, free: UInt64)?
{
  var fs = statfs()
  guard statfs(directory, &fs) == 0 else { return nil }
  return (UInt64(fs.f_blocks) * UInt64(fs.f_bsize), UInt64(fs.f_bavail) * UInt64(fs.f_bsize))
}

func normalizedRoots(_ values: [String]) -> [String] {
  let all = Set(values.map(path))
  return all.filter { p in !all.contains { p != $0 && inside(p, $0) } }.sorted()
}

func defaultRoots() -> [String] { normalizedRoots(defaults.filter { fm.fileExists(atPath: $0) }) }

struct Bytes: Codable, Hashable, Sendable {
  var logical: UInt64 = 0
  var allocated: UInt64 = 0
  var privateBytes: UInt64 = 0
  var unknownFiles = 0
  var hardLinks = 0
  var files = 0
  var omitted = 0
  var newest: Int64 = 0

  var exclusive: UInt64? { unknownFiles > 0 ? nil : privateBytes }
  mutating func add(_ x: Bytes) {
    logical &+= x.logical
    allocated &+= x.allocated
    privateBytes &+= x.privateBytes
    unknownFiles += x.unknownFiles
    hardLinks += x.hardLinks
    files += x.files
    omitted += x.omitted
    newest = max(newest, x.newest)
  }
}

struct Row: Codable, Hashable, Identifiable, Sendable {
  let path: String
  let kind: String
  let bytes: Bytes
  var id: String { path }
  var isDirectory: Bool { kind != "large file" }
  var name: String { fileName(path) }
}

struct Snapshot: Codable, Sendable {
  let schema: Int
  let minimumBytes: UInt64
  let date: String
  let free: UInt64
  let roots: [String]
  let skipped: [String]
  let rows: [Row]
  var capacity: UInt64?
  var elapsedSeconds: Double?
  var timedOut: Bool?
  var skippedCount: Int?
  var skippedReasons: [String: String]?
  var volume:String?
  var isPartial: Bool { !skipped.isEmpty || (skippedCount ?? 0) > 0 || timedOut == true }
  var timestamp: Date? { ISO8601DateFormatter().date(from: date) }

  func compatible(with other: Snapshot) -> Bool {
    roots == other.roots && minimumBytes == other.minimumBytes && schema == other.schema
  }
}

func category(_ p: String, _ name: String) -> String {
  switch name {
  case "node_modules", "Pods", ".venv", "venv", ".tox", "Carthage": return "dependencies"
  case "DerivedData", "Build", "build", "ModuleCache.noindex", "Intermediates.noindex", ".build", "SDKStatCaches.noindex",
    ".next", ".turbo", "target", "Index.noindex", "CompilationCache.noindex", ".parcel-cache",
    ".gradle", ".nuxt", ".svelte-kit", ".dart_tool":
    return "build"
  case "Archives", "SourcePackages", ".git", "archived_sessions", "sessions", "vm_bundles",
    "models", "checkpoints", "content-vault", "vaults":
    return "preserve"
  case ".model_cache", "jobs", "store", "Caches", ".cache", "metadata", "metadata-full",
    "metadata-full-filtered", ".pytest_cache", ".ruff_cache", "__pycache__", ".mypy_cache":
    return "cache review"
  case "worktrees", ".worktrees", "wt": return "worktrees"
  default: break
  }
  if p.hasSuffix("/CoreSimulator/Devices/" + name) { return "simulator" }
  if p.hasSuffix("/ndk/" + name) || p.hasSuffix("/toolchains/" + name)
    || p.hasSuffix("/system-images/" + name)
  {
    return "toolchain"
  }
  if p.hasSuffix("/Caches/" + name) { return "cache review" }
  if p.hasSuffix("/Build/Products") {return "build"}
  return "folder"
}

enum SnapshotStore {
  static func url(_ name: String) -> URL { URL(fileURLWithPath: cache + "/" + name + ".json") }

  static func load(_ name: String = "latest") throws -> Snapshot {
    let location = url(name)
    guard fm.fileExists(atPath: location.path) else {
      throw LensError("No \(name) scan saved. Run a scan to get started.")
    }
    let snap = try JSONDecoder().decode(
      Snapshot.self, from: Data(contentsOf: location, options: .mappedIfSafe))
    guard snap.schema == 1, snap.timestamp != nil, !snap.roots.isEmpty,
      Set(snap.rows.map(\.path)).count == snap.rows.count,
      snap.roots.allSatisfy({ $0.hasPrefix("/") }),
      snap.rows.allSatisfy({ item in
        item.path.hasPrefix("/") && !item.path.contains("/../") && !item.path.hasSuffix("/..")
          && item.bytes.files >= 0 && item.bytes.omitted >= 0
          && item.bytes.allocated <= UInt64(Int64.max)
          && item.bytes.logical <= UInt64(Int64.max) && item.bytes.privateBytes <= UInt64(Int64.max)
      })
    else { throw LensError("This scan is invalid or from a newer version. Start a new scan.") }
    return snap
  }

  static func save(_ snap: Snapshot) throws {
    try fm.createDirectory(
      atPath: cache, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let lockFD = open(cache + "/index.lock", O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard lockFD >= 0 else { throw LensError("Cannot open the DiskLens index.") }
    defer { close(lockFD) }
    guard flock(lockFD, LOCK_EX) == 0 else { throw LensError("Cannot lock the DiskLens index.") }
    let data = try encode(snap)
    if let previous = try? load(), previous.compatible(with: snap) {
      try Data(contentsOf: url("latest")).write(to: url("previous"), options: .atomic)
    } else if fm.fileExists(atPath: url("previous").path) {
      try Data("null".utf8).write(to: url("previous"), options: .atomic)
    }
    try data.write(to: url("latest"), options: .atomic)
  }
}
