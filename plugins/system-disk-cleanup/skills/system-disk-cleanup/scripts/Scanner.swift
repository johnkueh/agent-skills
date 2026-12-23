import Darwin
import Dispatch
import Foundation

struct ProgressReading: Sendable {
  var files = 0
  var folders = 0
  var bytes: UInt64 = 0
  var path = ""
  var elapsed: Double = 0
}

final class WorkControl: @unchecked Sendable {
  private let lock = NSLock()
  private var stopped = false
  private var progress = ProgressReading()
  private let updated: (@Sendable (ProgressReading) -> Void)?
  private var last: Double = 0
  let start = ProcessInfo.processInfo.systemUptime

  init(_ update: (@Sendable (ProgressReading) -> Void)? = nil) {
    updated = update
  }

  func cancel() {
    lock.lock()
    stopped = true
    lock.unlock()
  }

  var cancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }

  func check() throws { if cancelled { throw CancellationError() } }

  func report(_ location: String, files: Int, bytes: UInt64, folders: Int = 1, force: Bool = false)
  {
    guard let updated else { return }
    lock.lock()
    progress.files += files
    progress.bytes &+= bytes
    progress.folders += folders
    let t = ProcessInfo.processInfo.systemUptime
    guard !stopped, force || t - last > 0.2 else {
      lock.unlock()
      return
    }
    progress.path = location
    progress.elapsed = t - start
    last = t
    let value = progress
    lock.unlock()
    updated(value)
  }
}

private struct FileKey: Hashable { let device: dev_t, inode: UInt64 }

private struct LinkedFile: Sendable {
  let path:String
  let bytes:Bytes
  let root:Int
  let top:Bool
}

private final class HardLinks: @unchecked Sendable {
  private let lock = NSLock()
  private var files = [FileKey:LinkedFile]()
  func record(_ key:FileKey,_ file:LinkedFile)->Bool {
    lock.lock()
    defer { lock.unlock() }
    if let prior=files[key] {
      if file.path < prior.path {files[key]=file}
      return false
    }
    files[key]=file
    return true
  }
  func attribute(to worker:Worker) {
    guard !files.isEmpty else {return}
    let options=worker.options
    let roots=Set(options.roots)
    var added=[String:Bytes]()
    for file in files.values {
      var delta=file.bytes
      delta.hardLinks=0
      let parent=parentPath(file.path)
      added[parent,default:Bytes()].add(delta)
      worker.counts[file.root].add(delta)
      if file.top || delta.allocated>=max(options.minimumBytes,1_000_000) {
        worker.rows.append(Row(path:file.path,kind:"large file",bytes:file.bytes))
      }
    }
    var totals=[String:Bytes]()
    for (directory,size) in added {
      var p=directory
      while !roots.contains(p) && p != "/" {
        totals[p,default:Bytes()].add(size)
        p=parentPath(p)
      }
    }
    worker.rows=worker.rows.compactMap {row in
      guard row.isDirectory,row.bytes.hardLinks>0 else {return row}
      var bytes=row.bytes
      if let extra=totals[row.path] {bytes.add(extra)}
      guard (bytes.allocated>0 && bytes.allocated>=options.minimumBytes)
        || (row.kind != "folder" && bytes.allocated>=1_000_000)
        || (options.includeTopFiles && roots.contains(parentPath(row.path))) else {return nil}
      return Row(path:row.path,kind:row.kind,bytes:bytes)
    }
  }
}

struct ScanOptions: Sendable {
  let roots: [String]
  var minimumBytes: UInt64 = 25_000_000
  var seconds: Double = 600
  var workers: Int = 5
  var includeTopFiles = false
}

private struct Branch: Sendable {
  let root: Int
  let path: String
  let device: dev_t
}

private final class Branches: @unchecked Sendable {
  private var next = 0
  private let lock = NSLock()
  let jobs: [Branch]

  init(_ jobs: [Branch]) { self.jobs = jobs }

  func take() -> Branch? {
    lock.lock()
    defer { lock.unlock() }
    guard next < jobs.count else { return nil }
    let job = jobs[next]
    next += 1
    return job
  }
}

private final class Worker: @unchecked Sendable {
  let options: ScanOptions
  let control: WorkControl
  let links: HardLinks
  let deadline: Double
  var rows = [Row]()
  var errors = [String: String]()
  var counts: [Bytes]
  var kinds: [String]
  var timedOut = false

  init(_ options: ScanOptions, _ control: WorkControl, _ links: HardLinks) {
    self.options = options
    self.control = control
    self.links = links
    deadline = control.start + options.seconds
    counts = .init(repeating: Bytes(), count: options.roots.count)
    kinds = .init(repeating: "folder", count: options.roots.count)
  }

  func skipped(_ location: String, _ reason: String, _ b: inout Bytes) {
    b.omitted += 1
    if errors.count < 300 { errors[location] = reason }
  }

  func failed(_ p: String, _ code: Int32, _ b: inout Bytes) {
    switch code {
    case EACCES, EPERM: skipped(p, "Access restricted", &b)
    case ENOENT: skipped(p, "Path disappeared", &b)
    case EXDEV: skipped(p, "Different volume", &b)
    case ELOOP: skipped(p, "Symbolic link", &b)
    case ENOTDIR: skipped(p, "Not a directory", &b)
    default: skipped(p, "Could not read directory", &b)
    }
  }

  func visit(
    _ p: String, device: dev_t, depth: Int,
    root: Int, collect: ((Branch) -> Void)? = nil
  ) -> Bytes {
    var b = Bytes()
    if control.cancelled { return b }
    if depth >= 160 {
      skipped(p, "Depth limit", &b)
      return b
    }
    if timedOut || ProcessInfo.processInfo.systemUptime >= deadline {
      timedOut = true
      skipped(p, "Time limit", &b)
      return b
    }
    guard let reader = lensOpen(p, device) else {
      failed(p, errno, &b)
      return b
    }
    defer { lensClose(reader) }
    var entry = LensEntry()
    var repo: String?
    var ownCount = 0
    var ownBytes: UInt64 = 0
    var fileIndex=0
    var checked = 0
    while true {
      if checked == 1024 {
        if control.cancelled { break }
        if ProcessInfo.processInfo.systemUptime >= deadline {
          timedOut = true
          skipped(p, "Time limit", &b)
          break
        }
        control.report(p, files: ownCount, bytes: ownBytes, folders: 0)
        ownCount = 0
        ownBytes = 0
        checked = 0
      }
      checked += 1
      let n = lensNext(reader, &entry)
      if n == 0 { break }
      if n < 0 {
        skipped(p, n == -1 ? "Listing interrupted" : "Unavailable file metadata", &b)
        if n == -1 { break }
        continue
      }
      if entry.directory != 0 || entry.offline != 0 {
        guard let name = String(validatingCString: entry.name) else {
          skipped(p, "Unreadable name", &b)
          continue
        }
        let child = joinedPath(p, name)
        if child == cache { continue }
        if entry.offline != 0 {
          skipped(child, "Offline item", &b)
          continue
        }
        if name == ".git" { repo = "repository" }
        if let collect {
          collect(Branch(root: root, path: child, device: device))
        } else {
          b.add(visit(child, device: device, depth: depth + 1, root: root))
        }
        if control.cancelled { break }
        continue
      }
      if entry.name[0] == 46 && strcmp(entry.name, ".git") == 0 { repo = "linked checkout" }
      fileIndex+=1
      let top=depth == 0 && options.includeTopFiles && fileIndex<=10_000
      if entry.links > 1 {
        guard let name=String(validatingCString:entry.name) else {skipped(p,"Unreadable name",&b);continue}
        b.hardLinks += 1
        b.newest=max(b.newest,entry.modified)
        let value=Bytes(logical:entry.logical,allocated:entry.allocated,hardLinks:1,files:1,newest:entry.modified)
        let link=LinkedFile(path:joinedPath(p,name),bytes:value,root:root,top:top)
        if links.record(FileKey(device:device,inode:entry.inode),link) {
          ownCount+=1
          ownBytes &+= entry.allocated
        }
        continue
      }
      let item = Bytes(
        logical: entry.logical, allocated: entry.allocated,
        privateBytes: entry.unknown != 0 ? 0 : entry.exclusive,
        unknownFiles: entry.unknown != 0 ? 1 : 0, files: 1, newest: entry.modified)
      b.add(item)
      ownCount += 1
      ownBytes &+= item.allocated
      if entry.allocated >= max(options.minimumBytes, 1_000_000) || top,
        let name = String(validatingCString: entry.name)
      {
        rows.append(Row(path: joinedPath(p, name), kind: "large file", bytes: item))
      }
    }
    control.report(p, files: ownCount, bytes: ownBytes)
    if depth == 0 {
      kinds[root] = repo ?? category(p, fileName(p))
    } else if b.hardLinks>0 || b.allocated >= 1_000_000 || b.allocated >= options.minimumBytes
      || depth == 1 && options.includeTopFiles
    {
      let name = fileName(p)
      let kind = repo ?? category(p, name)
      if b.hardLinks>0 || (b.allocated > 0 && b.allocated >= options.minimumBytes)
        || (kind != "folder" && b.allocated >= 1_000_000) || depth == 1 && options.includeTopFiles
      {
        rows.append(Row(path: p, kind: kind, bytes: b))
      }
    }
    return b
  }
}

enum DiskScanner {
  static func scan(_ options: ScanOptions, control: WorkControl = WorkControl()) throws -> Snapshot
  {
    guard !options.roots.isEmpty else { throw LensError("Choose a folder to scan.") }
    let links = HardLinks()
    let boss = Worker(options, control, links)
    var tasks = [Branch]()
    var validRoots = [Int]()
    for (i, p) in options.roots.enumerated() {
      try control.check()
      control.report(p, files: 0, bytes: 0, folders: 0)
      var st = stat()
      guard lstat(p, &st) == 0 else {
        var b = Bytes()
        boss.failed(p, errno, &b)
        boss.counts[i] = b
        continue
      }
      guard st.st_mode & S_IFMT == S_IFDIR, st.st_flags & UInt32(SF_DATALESS) == 0 else {
        var b = Bytes()
        boss.skipped(
          p, st.st_flags & UInt32(SF_DATALESS) != 0 ? "Offline folder" : "Not a local directory", &b
        )
        boss.counts[i] = b
        continue
      }
      validRoots.append(i)
      boss.counts[i] = boss.visit(p, device: st.st_dev, depth: 0, root: i) { tasks.append($0) }
    }
    let queue = Branches(tasks)
    let workers = (0..<min(max(options.workers, 1), tasks.count)).map { _ in
      Worker(options, control, links)
    }
    DispatchQueue.concurrentPerform(iterations: workers.count) { idx in
      let worker = workers[idx]
      while !control.cancelled, let task = queue.take() {
        let total = worker.visit(task.path, device: task.device, depth: 1, root: task.root)
        worker.counts[task.root].add(total)
      }
    }
    try control.check()
    for worker in workers {
      for i in validRoots { boss.counts[i].add(worker.counts[i]) }
      boss.rows.append(contentsOf: worker.rows)
      boss.errors.merge(worker.errors) { a, _ in a }
      if worker.timedOut { boss.timedOut = true }
    }
    links.attribute(to:boss)
    try control.check()
    for i in validRoots {
      boss.rows.append(Row(path: options.roots[i], kind: boss.kinds[i], bytes: boss.counts[i]))
    }
    guard boss.rows.contains(where: { $0.bytes.files > 0 || $0.bytes.omitted == 0 }) else {
      if boss.timedOut {
        throw LensError(
          "The time limit was reached before any folders could be measured. Try a smaller folder.")
      }
      throw LensError("No folders could be read. Check the path and its permissions.")
    }
    let allRows = boss.rows.sorted {
      $0.bytes.allocated == $1.bytes.allocated
        ? $0.path < $1.path : $0.bytes.allocated > $1.bytes.allocated
    }
    let volume=options.roots.count==1 ? options.roots[0]:"/System/Volumes/Data"
    guard let space = volumeCapacity(volume) else {
      throw LensError("Could not read Mac storage capacity.")
    }
    let locations = Array(boss.errors.keys.sorted().prefix(300))
    let reasons = boss.errors.filter { locations.contains($0.key) }
    let duration = ProcessInfo.processInfo.systemUptime - control.start
    return Snapshot(
      schema: 1, minimumBytes: options.minimumBytes,
      date: ISO8601DateFormatter().string(from: Date()),
      free: space.free, roots: options.roots, skipped: locations, rows: allRows,
      capacity: space.total, elapsedSeconds: duration, timedOut: boss.timedOut,
      skippedCount: boss.counts.reduce(0) { $0 + $1.omitted }, skippedReasons: reasons,
      volume:volume)
  }
}
