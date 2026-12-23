import CryptoKit
import Darwin
import Foundation

struct Change: Codable, Hashable, Identifiable, Sendable {
  let path: String
  let allocatedDelta: Int64
  let observation: String
  let privateDelta: Int64?
  var id: String { path }
  var measured: Bool { observation == "measured" }
}

struct Comparison: Codable, Sendable {
  let before: String
  let after: String
  let freeDelta: Int64
  let partial: Bool
  let changes: [Change]
}

func compareSnapshots(_ a: Snapshot, _ b: Snapshot) throws -> Comparison {
  guard a.compatible(with: b) else {
    throw LensError(
      "These scans used different locations or size thresholds. Run another scan with the same settings."
    )
  }
  let old = Dictionary(a.rows.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
  let new = Dictionary(b.rows.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
  var changes = [Change]()
  let partial = a.isPartial || b.isPartial
  let roots = a.roots.sorted { $0.count > $1.count }
  for p in Set(old.keys).union(new.keys) {
    let x = old[p]?.bytes
    let y = new[p]?.bytes
    guard (x?.omitted ?? 0) == 0, (y?.omitted ?? 0) == 0 else { continue }
    if partial && (x == nil || y == nil) {
      guard let root = roots.first(where: { inside(p, $0) }),
        old[root]?.bytes.omitted == 0 && new[root]?.bytes.omitted == 0
      else { continue }
    }
    let delta = Int64(clamping: y?.allocated ?? 0) - Int64(clamping: x?.allocated ?? 0)
    let exclusive: Int64?
    if let first = x?.exclusive, let second = y?.exclusive {
      exclusive = Int64(clamping: second) - Int64(clamping: first)
    } else {
      exclusive = nil
    }
    if delta != 0 || exclusive ?? 0 != 0 {
      changes.append(
        Change(
          path: p, allocatedDelta: delta,
          observation: x == nil ? "newly indexed" : y == nil ? "no longer indexed" : "measured",
          privateDelta: exclusive))
    }
  }
  changes.sort {
    abs($0.allocatedDelta) == abs($1.allocatedDelta)
      ? $0.path < $1.path : abs($0.allocatedDelta) > abs($1.allocatedDelta)
  }
  return Comparison(
    before: a.date, after: b.date, freeDelta: Int64(clamping: b.free) - Int64(clamping: a.free),
    partial: partial, changes: changes)
}

func possibleMatches(_ s: Snapshot) -> [[Row]] {
  struct Key: Hashable { let size: UInt64, count: Int }
  let groups = Dictionary(
    grouping: s.rows.filter {
      $0.isDirectory && $0.bytes.files > 0 && $0.bytes.logical >= s.minimumBytes
        && $0.bytes.omitted == 0
    }
  ) { Key(size: $0.bytes.logical, count: $0.bytes.files) }
  var results = [[Row]]()
  var ancestors = [String: Int]()
  for key in groups.keys.sorted(by: { $0.size == $1.size ? $0.count > $1.count : $0.size > $1.size }
  ) {
    guard let candidates = groups[key], candidates.count > 1 else { continue }
    var unique = [Row]()
    var accepted = Set<String>()
    var parents = Set<Int>()
    var isSubset = true
    for candidate in candidates.sorted(by: {
      $0.path.count == $1.path.count ? $0.path < $1.path : $0.path.count < $1.path.count
    }) {
      var parent = parentPath(candidate.path)
      var found: Int?
      var nested = false
      while parent != "/" {
        if accepted.contains(parent) {
          nested = true
          break
        }
        if found == nil { found = ancestors[parent] }
        parent = parentPath(parent)
      }
      if nested { continue }
      unique.append(candidate)
      accepted.insert(candidate.path)
      if let found { parents.insert(found) } else { isSubset = false }
    }
    if unique.count > 1 && !(isSubset && parents.count == 1) {
      for r in unique { ancestors[r.path] = results.count }
      results.append(unique)
    }
  }
  return results
}

struct FileMatch: Codable, Sendable {
  let left: String
  let right: String
  let bytes: UInt64
  let sha256: String
}

struct DirectoryHashes: Sendable {
  var byDigest: [String: [(String, UInt64)]] = [:]
  var fileCount = 0
  var total: UInt64 = 0
  var ignoredLinks = 0
  var ignoredEmpty = 0
  func sameContents(as other: DirectoryHashes) -> Bool {
    guard fileCount > 0, fileCount == other.fileCount, byDigest.count == other.byDigest.count else {
      return false
    }
    return byDigest.allSatisfy { digest, files in
      other.byDigest[digest]?.count == files.count
    }
  }
}

func hashes(_ base: String, control: WorkControl) throws -> DirectoryHashes {
  guard base != "/", path(base) == path(URL(fileURLWithPath: base).resolvingSymlinksInPath().path)
  else { throw LensError("Choose local folders without symbolic links.") }
  var root = stat()
  guard lstat(base, &root) == 0, root.st_mode & S_IFMT == S_IFDIR,
    root.st_flags & UInt32(SF_DATALESS) == 0
  else { throw LensError("The folder is missing, unavailable or offline.") }
  var failed = false
  guard
    let files = fm.enumerator(
      at: URL(fileURLWithPath: base), includingPropertiesForKeys: nil, options: [],
      errorHandler: { _, _ in
        failed = true
        return false
      })
  else { throw LensError("Cannot list this folder.") }
  var result = DirectoryHashes()
  control.report(base, files: 0, bytes: 0, force: true)
  for case let url as URL in files {
    try control.check()
    var s = stat()
    let p = url.path
    guard lstat(p, &s) == 0, s.st_flags & UInt32(SF_DATALESS) == 0, s.st_dev == root.st_dev else {
      throw LensError("A file is missing, offline or on a different volume. Run a fresh scan.")
    }
    if s.st_mode & S_IFMT == S_IFDIR { continue }
    if s.st_mode & S_IFMT != S_IFREG {
      result.ignoredLinks += 1
      continue
    }
    if s.st_size == 0 {
      result.ignoredEmpty += 1
      continue
    }
    let fd = open(p, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
    guard fd >= 0 else { throw LensError("Could not read all files in this folder.") }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? file.close() }
    var current = stat()
    guard fstat(fd, &current) == 0, current.st_ino == s.st_ino, current.st_dev == s.st_dev,
      current.st_mode & S_IFMT == S_IFREG
    else { throw LensError("A file changed before verification. Try again.") }
    var h = SHA256()
    var bytes: UInt64 = 0
    while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
      try control.check()
      bytes += UInt64(chunk.count)
      h.update(data: chunk)
      control.report(base, files: 0, bytes: UInt64(chunk.count), folders: 0)
    }
    guard fstat(fd, &current) == 0, current.st_size == s.st_size, bytes == UInt64(s.st_size),
      current.st_mtimespec.tv_sec == s.st_mtimespec.tv_sec,
      current.st_mtimespec.tv_nsec == s.st_mtimespec.tv_nsec
    else { throw LensError("A file changed during verification. Try again.") }
    let digit = Array("0123456789abcdef".utf8)
    let digest = String(
      decoding: h.finalize().flatMap { [digit[Int($0 >> 4)], digit[Int($0 & 15)]] }, as: UTF8.self)
    result.byDigest[digest, default: []].append((p, bytes))
    result.total += bytes
    result.fileCount += 1
    control.report(base, files: 1, bytes: 0, folders: 0)
  }
  if failed { throw LensError("Some files could not be read. No match was confirmed.") }
  return result
}

struct CheckResult: Sendable, Equatable {
  let matching: Bool
  let directories: Int
  let filesPerCopy: Int
  let bytesPerCopy: UInt64
  let ignored: Int
}

func verifyContents(_ group: [Row], control: WorkControl) throws -> CheckResult {
  guard group.count >= 2, normalizedRoots(group.map(\.path)).count == group.count else {
    throw LensError("Choose at least two separate folders.")
  }
  var first: DirectoryHashes?
  var same = true
  var ignored = 0
  for folder in group {
    try control.check()
    let result = try hashes(folder.path, control: control)
    if let first {
      same = same && first.sameContents(as: result)
    } else {
      first = result
    }
    ignored += result.ignoredEmpty + result.ignoredLinks
    if result.total != folder.bytes.logical
      || result.fileCount + result.ignoredEmpty != folder.bytes.files
    {
      throw LensError(
        "The contents differ from this scan or include hard links across folders. Scan again before comparing."
      )
    }
  }
  guard let first, first.fileCount > 0 else { throw LensError("No nonempty files to compare.") }
  return CheckResult(
    matching: same, directories: group.count, filesPerCopy: first.fileCount,
    bytesPerCopy: first.total, ignored: ignored)
}
