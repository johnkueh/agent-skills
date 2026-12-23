import Foundation

enum Confidence: String, Sendable {
  case verify="Verify first"
  case protected="Keep"
  case generated="Rebuildable"

  var symbol:String {
    switch self {
    case .verify:return "magnifyingglass"
    case .protected:return "lock"
    case .generated:return "arrow.clockwise"
    }
  }
}

struct Guidance: Equatable, Sendable {
  var level:Confidence
  var message:String
}

extension Row {
  var isXcodeOutput:Bool {
    path.contains("/DerivedData/") || path.contains("/.derived-") || path.contains("/ios/build/")
  }
  var isXcodeCache:Bool {
    isXcodeOutput && ["ModuleCache.noindex","Intermediates.noindex","Index.noindex","CompilationCache.noindex","SDKStatCaches.noindex"].contains(name)
  }
  var isPythonCache:Bool {
    [".pytest_cache",".ruff_cache","__pycache__",".mypy_cache"].contains(name)
  }
  var isManagedDisk:Bool {
    let p=path+"/"
    return p.contains("/vm_bundles/") || p.contains("/.orbstack/") || p.contains(".dev.orbstack/") || p.contains("/com.docker.docker/") || p.contains("/Docker.raw") || name.hasSuffix(".img") || name.hasSuffix(".cxbd") || name.hasSuffix(".qcow2") || name.hasSuffix(".vmdk")
  }
  var isAgentHistory:Bool {
    let p=path+"/"
    return p.contains("/archived_sessions/") || p.contains("/sessions/") || p.contains("/.claude/projects/") || p.contains("/thread_history_")
  }
  var isSystemPackage:Bool {
    inside(path,"/opt") || inside(path,"/usr") || inside(path,"/System") || inside(path,"/Library") || inside(path,"/Applications") || path.contains(".app/") || path.contains(".framework/") || path.contains(".bundle/")
  }

  var guidance:Guidance {
    let p=path+"/"
    let keep=Confidence.protected, verify=Confidence.verify, generated=Confidence.generated
    func hint(_ level:Confidence,_ message:String)->Guidance {Guidance(level:level,message:message)}
    if p.contains("/SourcePackages/") {return hint(keep,"Swift packages can include edited checkouts. Check the owning build before changing package files.")}
    if p.contains("/Xcode/Archives/") || p.contains(".xcarchive/") {return hint(keep,"Release archives contain debug symbols for diagnosing crashes. Keep them with their builds.")}
    if p.contains("/.git/") || p.contains("/.ssh/") || p.contains("/.gnupg/") || p.contains("/content-vault/") || p.contains("/Keychains/") || p.contains("/.config/") {
      return hint(keep,"This location may contain source history, credentials or configuration. Preserve it.")
    }
    if isAgentHistory {
      return hint(keep,"Conversation history may be irreplaceable. Use the owning app to review retention and backups.")
    }
    if isManagedDisk {
      return hint(keep,"This is managed storage. Review it in the owning app. Removing an image can destroy an entire environment.")
    }
    if p.contains("/CoreSimulator/Devices/") {
      return hint(verify,"Removing a simulator erases its apps, logins and test data. Verify the device name and state in Xcode first.")
    }
    if p.contains("/toolchains/") || p.contains("/ndk/") || p.contains("/system-images/") {
      return hint(verify,"Check project version requirements and recent compiler use. Use the SDK or toolchain manager for changes.")
    }
    if isSystemPackage {
      return hint(keep,"This is part of an installed app or a managed tool. Use its installer or package manager and preserve its internal files.")
    }
    if name=="jobs" || p.contains("/jobs/") {
      return hint(verify,"A job cache can contain unfinished exports. Confirm completion, source availability and active workers first.")
    }
    if p.contains("/.model_cache/") || p.contains("/models/") {
      return hint(verify,"Check for another local copy and confirm how to restore these models before changing anything.")
    }
    if p.contains("/store/") && p.contains("/pnpm/") {
      return hint(keep,"Several projects may share this package store. Let pnpm manage it.")
    }
    if p.contains("/node_modules/") || p.contains("/Pods/") || p.contains("/.venv/") || kind=="dependencies" {
      return hint(verify,"Dependencies can share storage across checkouts. Check for local changes, a lockfile and a working reinstall first.")
    }
    if kind=="repository" || kind=="linked checkout" || kind=="worktrees" {
      return hint(verify,"Preserve the checkout. Check its Git owner, local changes and running tasks. Inspect generated subfolders separately.")
    }
    if bytes.omitted>0 {return hint(verify,"Some paths could not be read. Compare only the measured portion and check the missing paths first.")}
    if isXcodeOutput {
      if isXcodeCache {
        return hint(generated,"Compilers can recreate this output. Confirm no active build is using it. The next build may take longer.")
      }
      return hint(verify,"Check loaded frameworks and builds. Keep source packages and release archives. Select individual outputs when possible.")
    }
    if isPythonCache {
      return hint(generated,"These development caches can be rebuilt. Check the project and running processes first.")
    }
    if kind=="build" {return hint(verify,"Build folders sometimes contain release files or edited sources. Identify their owner and check open files.")}
    if kind=="cache review" || p.contains("/Caches/") {
      return hint(verify,"Check what the app stores here and whether it is running. Even a cache can contain unique files.")
    }
    if !isDirectory {return hint(verify,"Check the owning app, open handles and backups before changing this file.")}
    return hint(verify,"Explore the contents before choosing a whole folder. Check for original work and active processes.")
  }
}

func nonoverlapping(_ candidates:[Row])->[Row] {
    var found=Set<String>()
    var kept=[Row]()
    for row in candidates.sorted(by:{($0.path.utf8.count,$0.path) < ($1.path.utf8.count,$1.path)}) {
      if found.contains(row.path) {continue}
      var p=parentPath(row.path)
      while p != "/" && !found.contains(p) {p=parentPath(p)}
      if !found.contains(p) {found.insert(row.path);kept.append(row)}
    }
    return kept
  }

enum ReviewType: String, CaseIterable, Identifiable, Codable, Sendable {
  case xcode, products, builds, pods, node, python, web, environments, simulators, android, rust, tools, downloads, jobs, models, packages, appCaches, history, virtualDisks, git, sources, vaults
  var id:String {rawValue}
  var label:String {
    switch self {
    case .xcode:return "Xcode caches"
    case .products:return "Xcode build products"
    case .builds:return "Other build folders"
    case .pods:return "CocoaPods"
    case .node:return "Node dependencies"
    case .python:return "Python caches"
    case .web:return "Web build caches"
    case .environments:return "Local environments"
    case .simulators:return "iOS simulators"
    case .android:return "Android SDKs & images"
    case .rust:return "Rust toolchains"
    case .tools:return "Tool caches"
    case .downloads:return "Downloads"
    case .jobs:return "Job folders"
    case .models:return "Local models"
    case .packages:return "Package store"
    case .appCaches:return "App caches"
    case .history:return "Agent history"
    case .virtualDisks:return "Virtual disks & runtimes"
    case .git:return "Git history"
    case .sources:return "Swift package sources"
    case .vaults:return "Archives & original files"
    }
  }
  var level:Confidence {
    switch self {
    case .xcode,.python:return .generated
    case .git,.sources,.packages,.vaults,.virtualDisks,.history:return .protected
    default:return .verify
    }
  }
  var hint:String {
    switch self {
    case .xcode:return "Indexes and compiler caches can rebuild. Check for active builds first."
    case .products:return "Running apps can still have these frameworks open."
    case .builds:return "Check for release files, edited sources and running builds."
    case .pods:return "Verify the lockfile and local edits before reinstalling dependencies."
    case .node:return "Look at private size. Projects often share most of these files."
    case .python:return "These caches regenerate when Python or a test runner starts."
    case .web:return "Check for running development servers and unique build output."
    case .environments:return "Confirm the environment can be recreated from pinned packages."
    case .simulators:return "Check device names and state. Removing a device erases its data."
    case .android:return "Check Gradle version pins and tool use before changing SDKs."
    case .rust:return "Check project overrides and active toolchains with rustup."
    case .tools:return "Check download costs and active installs before clearing caches."
    case .downloads:return "Look for originals and confirm you can download each item again."
    case .jobs:return "Check that jobs finished and source media is still available."
    case .models:return "Look for duplicate data and confirm how to restore it."
    case .packages:return "Use the package manager to inspect shared packages."
    case .appCaches:return "Check the owning app. Some caches hold unfinished work."
    case .history:return "These files can include conversations and local databases."
    case .virtualDisks:return "Use the owning app to manage images and environments."
    case .git:return "These folders hold local commits, metadata and repository history."
    case .sources:return "These packages may include edited checkouts."
    case .vaults:return "Keep original material and release archives with their projects."
    }
  }

  static func classify(_ row:Row) -> Self? {
    let p=row.path
    let n=row.name
    guard row.bytes.allocated>0 else {return nil}
    if p.contains(".app/") || p.contains(".framework/") || p.contains("/.git/") || p.contains("/SourcePackages/") || p.contains("/CoreSimulator/Devices/") && row.kind != "simulator" || p.contains("/node_modules/") || p.contains("/.venv/") || p.contains("/Pods/") || p.contains("/site-packages/") || p.contains("/.pnpm/") || p.contains("/.config/") {return nil}
    if parentPath(p)==home+"/Downloads" {return .downloads}
    if row.kind=="simulator" {return .simulators}
    if row.kind=="toolchain" {
      if p.contains("/ndk/") || p.contains("/system-images/") {return .android}
      if p.contains("/.rustup/") {return .rust}
    }
    if row.isAgentHistory && (n=="sessions" || n=="archived_sessions" || p.hasSuffix("/.claude/projects") || n.hasPrefix("thread_history_")) {return .history}
    if n=="vm_bundles" || !row.isDirectory && row.isManagedDisk {return .virtualDisks}
    if !row.isDirectory || row.isSystemPackage {return nil}
    if row.kind=="repository" || row.kind=="linked checkout" {return nil}
    if n==".git" {return .git}
    if n=="SourcePackages" {return .sources}
    if n=="Archives" || n=="content-vault" || n=="vaults" {return .vaults}
    if p==home+"/Library/pnpm/store" {return .packages}
    if n=="jobs" {return .jobs}
    if ["models",".model_cache","checkpoints"].contains(n) {return .models}
    if row.isXcodeCache {return .xcode}
    if row.isXcodeOutput && n=="Products" && p.hasSuffix("/Build/Products") {return .products}
    if row.isXcodeOutput || n=="DerivedData" || n.hasPrefix(".derived-") || p.hasSuffix("/ios/build") {return nil}
    if row.isPythonCache {return .python}
    switch n {
    case "Pods":return .pods
    case "node_modules":return .node
    case ".venv","venv",".tox","Carthage":return .environments
    case ".turbo",".next",".nuxt",".parcel-cache",".svelte-kit":return .web
    case "build","Build","target",".build",".dart_tool":return .builds
    default:break
    }
    if ["metadata","metadata-full","metadata-full-filtered"].contains(n) && p.contains("/Caches/pnpm/") {return .tools}
    if parentPath(p)==home+"/.cache" || p==home+"/.npm/_cacache" || p==home+"/.gradle/caches" || p==home+"/.cargo/registry" {return .tools}
    if parentPath(p)==home+"/Library/Caches" && !["pnpm","DiskLens"].contains(n) {return .appCaches}
    return nil
  }
}

struct ReviewGroup:Identifiable,Sendable {
  let type:ReviewType
  let members:[Row]
  let total:Bytes
  var id:ReviewType {type}
  var hasUnknown:Bool {total.exclusive==nil}
  static func build(_ snapshot:Snapshot) -> [ReviewGroup] {
    var tags=[String:ReviewType]()
    var candidates=[Row]()
    for row in snapshot.rows {
      guard let type=ReviewType.classify(row) else {continue}
      tags[row.path]=type
      candidates.append(row)
    }
    let grouped=Dictionary(grouping:nonoverlapping(candidates)){tags[$0.path]!}
    return grouped.map{type,rows in
      let total=rows.reduce(into:Bytes()){$0.add($1.bytes)}
      let members=rows.sorted {
        if $0.bytes.privateBytes != $1.bytes.privateBytes {return $0.bytes.privateBytes > $1.bytes.privateBytes}
        if $0.bytes.allocated != $1.bytes.allocated {return $0.bytes.allocated > $1.bytes.allocated}
        return $0.path < $1.path
      }
      return ReviewGroup(type:type,members:members,total:total)
    }.sorted{a,b in
      if (a.type.level == .protected) != (b.type.level == .protected) {return b.type.level == .protected}
      if a.hasUnknown != b.hasUnknown {return b.hasUnknown}
      if a.total.privateBytes != b.total.privateBytes {return a.total.privateBytes>b.total.privateBytes}
      if a.total.allocated != b.total.allocated {return a.total.allocated>b.total.allocated}
      return a.type.rawValue<b.type.rawValue
    }
  }
}
