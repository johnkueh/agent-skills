import Darwin
import Foundation

struct FileUse: Codable,Equatable,Sendable {
  let checkedAt:String
  var apps:[String]=[]
  var references:Int=0
  var issue:String?
  var busy:Bool {references>0}
  var requiresReview:Bool {issue != nil || busy}
  var title:String {
    if let issue {return issue}
    if busy {
      let label=apps.prefix(2).joined(separator:", ")
      return "Open in "+label+(apps.count>2 ? " and \(apps.count-2) more":"")
    }
    return "No open files seen"
  }
}

enum ActivityReader {
  static let caveat="This checks open files for your account at one moment. It can miss activity. Recheck before making changes."
  static func read(_ paths:[String]) throws -> [String:FileUse] {
    let now=ISO8601DateFormatter().string(from:Date())
    var output=[String:FileUse]()
    var valid=Set<String>()
    for p in paths {
      var record=FileUse(checkedAt:now)
      var item=stat()
      if p.contains("\\") || p.unicodeScalars.contains(where:{$0.value<32 || $0.value==127}) {
        record.issue="Name can’t be checked reliably"
      } else if lstat(p,&item) != 0 {
        record.issue="Path unavailable"
      } else if (item.st_flags & UInt32(SF_DATALESS)) != 0 {
        record.issue="File unavailable offline"
      } else if item.st_mode & S_IFMT == S_IFLNK || path(URL(fileURLWithPath:p).resolvingSymlinksInPath().path) != p {
        record.issue="Path includes a symbolic link"
      } else if item.st_mode & S_IFMT != S_IFDIR && item.st_mode & S_IFMT != S_IFREG {
        record.issue="Unsupported file type"
      } else {
        valid.insert(p)
      }
      output[p]=record
    }
    guard !valid.isEmpty else {return output}
    let process=Process()
    process.executableURL=URL(fileURLWithPath:"/usr/sbin/lsof")
    process.arguments=["-nP","-b","-w","+c","0","-Fpcn0","-u",String(getuid())]
    let pipe=Pipe()
    process.standardOutput=pipe
    process.standardError=FileHandle.nullDevice
    process.standardInput=FileHandle.nullDevice
    try process.run()
    let timeout=DispatchWorkItem {
      if process.isRunning {process.terminate()}
    }
    DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+8,execute:timeout)
    defer {
      timeout.cancel()
      try? pipe.fileHandleForReading.close()
      if process.isRunning {process.terminate()}
    }
    var total=0
    var parser=FileUseParser(targets:valid,date:now)
    while let data=try pipe.fileHandleForReading.read(upToCount:131072),!data.isEmpty {
      total+=data.count
      guard total<=64*1024*1024 else {throw LensError("Too many open files to check.")}
      parser.consume(data)
    }
    process.waitUntilExit()
    guard process.terminationStatus==0, parser.sawPaths else {throw LensError("Couldn’t check open files. Try again.")}
    output.merge(parser.result){_,observed in observed}
    return output
  }
}

struct FileUseParser {
  let targets:Set<String>
  let date:String
  private(set) var result=[String:FileUse]()
  private(set) var sawPaths=false
  private var field=Data()
  private var app=""
  init(targets:Set<String>,date:String) {
    self.targets=targets
    self.date=date
  }
  mutating func consume(_ bytes:Data) {
    var start=bytes.startIndex
    while let end=bytes[start...].firstIndex(of:0) {
      field.append(bytes[start..<end])
      handle(field)
      field.removeAll(keepingCapacity:true)
      start=end+1
    }
    if start<bytes.endIndex {field.append(bytes[start...])}
  }
  private mutating func handle(_ data:Data) {
    let token=data.drop(while:{$0==10})
    guard let flag=token.first else {return}
    if flag==112 {app="";return}
    if flag==99 {
      app=cleanLabel(String(decoding:token.dropFirst(),as:UTF8.self))
      return
    }
    guard flag==110,token.dropFirst().first==47 else {return}
    sawPaths=true
    var p=String(decoding:token.dropFirst(),as:UTF8.self)
    if inside(p,"/System/Volumes/Data") {p=String(p.dropFirst("/System/Volumes/Data".count))}
    if inside(p,"/var") || inside(p,"/tmp") {p="/private"+p}
    while true {
      if targets.contains(p) {
        var record=result[p] ?? FileUse(checkedAt:date)
        let owner=app.isEmpty ? "Unknown process":app
        if !record.apps.contains(owner) {record.apps.append(owner)}
        record.references+=1
        result[p]=record
      }
      if p=="/" {break}
      p=parentPath(p)
    }
  }
}
