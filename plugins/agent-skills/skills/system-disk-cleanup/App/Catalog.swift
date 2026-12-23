import Foundation

enum LensSection: String, CaseIterable, Identifiable, Hashable {
  case map = "Storage map"
  case review = "Cleanup review"
  case changes = "Changes"
  case matches = "Similar folders"
  case large = "Large files"
  case worktrees = "Worktrees"
  case dependencies = "Dependencies"
  case builds = "Build output"
  case agents = "Coding agents"
  case caches = "Caches"
  case tooling = "Simulators & SDKs"
  case selected = "Selected"

  var id: String {rawValue}
  var symbol: String {
    switch self {
    case .map: return "chart.pie"
    case .review: return "checklist"
    case .changes: return "chart.xyaxis.line"
    case .matches: return "square.on.square"
    case .large: return "doc.text"
    case .worktrees: return "arrow.triangle.branch"
    case .dependencies: return "shippingbox"
    case .builds: return "hammer"
    case .agents: return "terminal"
    case .caches: return "archivebox"
    case .tooling: return "iphone.gen3"
    case .selected: return "checkmark.circle"
    }
  }
  var blurb: String {
    switch self {
    case .review: return "Compare related items across locations. Each path appears in one group."
    case .changes: return "Compare measured sizes between scans of the same locations."
    case .matches: return "These folders share a size and file count. Verify their contents before treating them as copies."
    case .large: return "Individual files above the scan threshold, including files inside apps and archives."
    case .worktrees: return "Checkouts with a Git file. Ask your agent to check their owner, branch and local changes."
    case .dependencies: return "Installed packages and environments. A small private size can mean little space to recover."
    case .builds: return "Build products and compiler caches. Keep source packages and release archives."
    case .agents: return "Agent data includes conversations, worktrees and model files. Some of it may be irreplaceable."
    case .caches: return "App and tool caches can contain unfinished work. Check for active jobs and original files."
    case .tooling: return "Installed simulators and development tools. Check project versions and device state first."
    case .selected: return "Only checked paths go into your prompt. DiskLens never deletes files."
    case .map: return ""
    }
  }
}

enum Measure: String, CaseIterable, Identifiable, Hashable {
  case allocated="Allocated"
  case exclusive="Private"
  var id:String {rawValue}
  func value(_ row:Row)->UInt64 {self == .allocated ? row.bytes.allocated : row.bytes.exclusive ?? 0}
  func optional(_ row:Row)->UInt64? {self == .allocated ? row.bytes.allocated : row.bytes.exclusive}
}

enum Order: String, CaseIterable, Hashable {
  case privateSize="Private"
  case allocation="Allocated"
  case name="Name"
  case recent="Last change"
  case change="Change"
}

enum ChangeMode: String, CaseIterable, Identifiable {
  case growth="Grew"
  case smaller="Shrank"
  case entered="New to scan"
  case left="Left scan"
  var id:String { rawValue }
}

struct Place: Equatable, Hashable {
  var section:LensSection = .map
  var folder:String?
  var group:ReviewType?
  static let overview = Place()
  static func browse(_ folder:String)->Place {Place(section:.map,folder:folder)}
  static func review(_ group:ReviewType)->Place {Place(section:.review,group:group)}
}

enum FileAge:Int,CaseIterable,Identifiable {
  case all=0, week=7, month=30, quarter=90
  var id:Int {rawValue}
  var label:String {self == .all ? "Any time":"Over \(rawValue) days ago"}
  func includes(_ row:Row,at date:Date)->Bool {
    self == .all || (row.bytes.newest>0 && Double(row.bytes.newest)<=date.timeIntervalSince1970-Double(rawValue*86400))
  }
}

enum Display {
  static func size(_ bytes:UInt64?, precision:Int?=nil)->String {
    guard let bytes else {return "Unknown"}
    let (number,unit)=parts(bytes,precision:precision)
    return number+" "+unit
  }

  static func parts(_ bytes:UInt64,precision:Int?=nil)->(String,String) {
    let units=["B","KB","MB","GB","TB","PB","EB"]
    var n=Double(bytes)
    var unit=0
    while n>=999.95 && unit<units.count-1 {n/=1000;unit+=1}
    let digits = unit==0 ? 0 : (precision ?? (n>=10 ? 1:2))
    var value=String(format:"%.*f",digits,n)
    if precision==nil && value.contains(".") {
      while value.hasSuffix("0") {value.removeLast()}
      if value.hasSuffix(".") {value.removeLast()}
    }
    return (value,units[unit])
  }
  static func change(_ bytes:Int64)->String {
    (bytes>0 ? "+" : bytes<0 ? "−" : "")+size(bytes.magnitude)
  }
  static func elapsed(_ seconds:Double)->String {
    let t=Int(max(0,seconds))
    return t<60 ? "\(t)s":"\(t/60)m \(t%60)s"
  }

  static func time(_ date:Date)->String {
    if Calendar.current.isDateInToday(date) {return "Today, "+date.formatted(date:.omitted,time:.shortened)}
    if Calendar.current.isDateInYesterday(date) {return "Yesterday, "+date.formatted(date:.omitted,time:.shortened)}
    return date.formatted(date:.abbreviated,time:.shortened)
  }
  static func label(_ r:Row)->String {
    let names=[
      home+"/.codex":"Codex",home+"/.claude":"Claude Code",home+"/.grok":"Grok",home+"/.cursor":"Cursor",
      home+"/.cache":"Tool caches",home+"/.rustup":"Rust",home+"/.npm":"npm",home+"/.gradle":"Gradle",
      home+"/.local":"Local tools",home+"/.config":"App settings",home+"/.cargo":"Cargo",home+"/.bun":"Bun",
      home+"/Library/Developer":"Developer",home+"/Library/Caches":"App caches",home+"/Library/Logs":"App logs",
      home+"/Library/pnpm":"pnpm",home+"/Library/Application Support/Codex":"Codex app",
      home+"/Library/Application Support/Cursor":"Cursor app","/Library/Developer":"Shared developer files",
      "/opt/homebrew":"Homebrew","/private/tmp":"Temporary files","/private/var/folders":"System caches","/usr/local":"Local software"
    ]
    if let name=names[r.path] {return name}
    if r.kind=="simulator" {return "Simulator · "+String(r.name.prefix(8))}
    return cleanLabel(r.name)
  }
  static func symbol(_ r:Row)->String {
    if r.path==home+"/Projects" {return "folder.fill"}
    if r.path=="/Applications" || r.name.hasSuffix(".app") {return "square.grid.2x2.fill"}
    if r.path==home+"/Downloads" {return "arrow.down.circle.fill"}
    if r.path==home+"/Library/Developer" || r.path=="/Library/Developer" {return "hammer.fill"}
    if r.path=="/opt/homebrew" {return "shippingbox.fill"}
    if r.path==home+"/.codex" || r.path==home+"/.claude" || r.path==home+"/.grok" {return "terminal.fill"}
    if r.name=="archived_sessions" || r.name=="Archives" {return "archivebox.fill"}
    switch r.kind {
    case "toolchain":return "wrench.and.screwdriver.fill"
    case "simulator":return "iphone.gen3"
    case "linked checkout","worktrees": return "arrow.triangle.branch"
    case "repository":return "folder.fill"
    case "build":return "hammer.fill"
    case "dependencies":return "shippingbox.fill"
    case "cache review":return "archivebox.fill"
    case "large file":
      switch (r.path as NSString).pathExtension.lowercased() {
      case "mp4","mov","mkv","webm","avi","m4v":return "film.fill"
      case "zip","gz","tar","7z","apk","ipa","bz2","xz","rar":return "doc.zipper"
      case "sqlite","db","sqlite3":return "cylinder.fill"
      case "mp3","wav","m4a","flac":return "waveform"
      case "jpeg","png","heic","jpg","tiff","webp":return "photo.fill"
      case "dmg","raw","img","cxbd":return "externaldrive.fill"
      default:return "doc.fill"
      }
    default:return "folder.fill"
    }
  }
}

struct MatchGroup:Identifiable,Hashable,Sendable {
  let members:[Row]
  var id:String {members[0].path}
  var title:String {
    let first=members[0].name
    return members.allSatisfy{$0.name==first} ? cleanLabel(first) : cleanLabel(first)+" and "+String(members.count-1)+(members.count>2 ? " others":" other")
  }
}

final class LibraryIndex: @unchecked Sendable {
  let snapshot:Snapshot
  let previous:Snapshot?
  let current:[String:Row]
  let older:[String:Row]
  let changes:[String:Change]
  let comparison:Comparison?
  let groups:[MatchGroup]
  let reviewGroups:[ReviewGroup]
  let parent:[String:String]
  let children:[String:[Row]]
  let sections:[LensSection:[Row]]
  let roots:[Row]
  let searchable:[(key:String,row:Row)]
  let summary:Bytes
  let topRoots:Set<String>

  init(_ s:Snapshot, previous old:Snapshot?=nil) {
    snapshot=s
    let earlier=old.flatMap{$0.compatible(with:s) ? $0:nil}
    previous=earlier
    let diff=earlier.flatMap{try? compareSnapshots($0,s)}
    comparison=diff
    changes=Dictionary((diff?.changes ?? []).map{($0.path,$0)},uniquingKeysWith:{a,_ in a})
    older=Dictionary((earlier?.rows ?? []).map{($0.path,$0)},uniquingKeysWith:{a,_ in a})
    let byPath=Dictionary(s.rows.map{($0.path,$0)},uniquingKeysWith:{a,_ in a})
    current=byPath
    let starts=Set(s.roots)
    topRoots=starts
    let top=s.roots.compactMap{byPath[$0]}
    roots=top
    summary=top.reduce(into:Bytes()){$0.add($1.bytes)}
    var relations=[String:String]()
    var tree=[String:[Row]]()
    var items=[LensSection:[Row]]()
    var searches=[(key:String,row:Row)]()
    let agentRoots=[".codex",".claude",".grok",".cursor","Library/Application Support/Claude","Library/Application Support/Codex","Library/Application Support/Cursor",".cache/codex-runtimes"].map{home+"/"+$0}
    let excluded=["/node_modules/","/.git/","/.venv/","/SourcePackages/","/Pods/","/.pnpm/","/site-packages/"]
    for row in s.rows {
      let p=row.path
      if !starts.contains(p) {
        var up=parentPath(p)
        while up != "/" && byPath[up]==nil {up=parentPath(up)}
        if byPath[up] != nil && up != p {
          tree[up,default:[]].append(row)
          relations[p]=up
        }
      }
      searches.append(((p+" "+row.kind).lowercased(),row))
      if !row.isDirectory {
        items[.large,default:[]].append(row)
        continue
      }
      if agentRoots.contains(p) {items[.agents,default:[]].append(row)}
      if row.kind=="linked checkout" {items[.worktrees,default:[]].append(row)}
      if excluded.contains(where:{p.contains($0)}) {continue}
      if row.kind=="dependencies" {items[.dependencies,default:[]].append(row)}
      if row.kind=="build" {items[.builds,default:[]].append(row)}
      if ["simulator","toolchain"].contains(row.kind) {items[.tooling,default:[]].append(row)}
      if row.kind=="cache review" && !["Caches",".cache"].contains(row.name) || parentPath(p)==home+"/.cache" {
        items[.caches,default:[]].append(row)
      }
    }
    for section in [LensSection.dependencies,.builds,.caches,.tooling,.agents] {
      items[section]=nonoverlapping(items[section] ?? [])
    }
    reviewGroups=ReviewGroup.build(s)
    items[.map]=top
    sections=items
    children=tree
    parent=relations
    searchable=searches
    groups=possibleMatches(s).map(MatchGroup.init).sorted {a,b in
      let x=a.members.map(\.bytes.privateBytes).reduce(0,&+)
      let y=b.members.map(\.bytes.privateBytes).reduce(0,&+)
      return x==y ? a.id<b.id : x>y
    }
  }

  func ancestors(of p:String)->[Row] {
    var result=[Row]()
    var cursor=parent[p]
    while let currentPath=cursor, let row=current[currentPath], result.count<160 {
      result.append(row)
      cursor=parent[currentPath]
    }
    return result.reversed()
  }
  func pick(_ row:Row)->Pick {
    let project=ancestors(of:row.path).contains{$0.kind=="repository" || $0.kind=="linked checkout"}
    return Pick(row:row,scanned:snapshot.date,broad:topRoots.contains(row.path),project:project)
  }
  func search(_ query:String)->[Row] {
    let terms=query.lowercased().replacingOccurrences(of:"~/",with:home.lowercased()+"/").split(whereSeparator:{$0.isWhitespace}).map(String.init)
    guard !terms.isEmpty else {return []}
    return searchable.compactMap { item in terms.allSatisfy{item.key.contains($0)} ? item.row:nil }
  }
  func changeRows(_ mode: ChangeMode)->[Row] {
    guard let comparison else {return []}
    let candidates=comparison.changes.compactMap { change -> Row? in
      switch mode {
      case .growth where change.measured && change.allocatedDelta>0:return current[change.path]
      case .smaller where change.measured && change.allocatedDelta<0:return current[change.path]
      case .entered where change.observation=="newly indexed":return current[change.path]
      case .left where change.observation=="no longer indexed":return older[change.path]
      default:return nil
      }
    }
    if mode == .entered || mode == .left {return nonoverlapping(candidates)}
    let set=Set(candidates.map(\.path))
    let leaves=candidates.filter{row in
      let delta=abs(changes[row.path]?.allocatedDelta ?? 0)
      let significant=(children[row.path] ?? []).contains { child in
        set.contains(child.path) && abs(changes[child.path]?.allocatedDelta ?? 0) >= max(1,delta/2)
      }
      return !significant && delta>=1_000_000
    }
    return nonoverlapping(leaves)
  }
}

func sortedRows(_ rows:[Row],by order:Order,descending:Bool,changes:[String:Change]=[:],labels:[String:String]=[:])->[Row] {
  rows.sorted {a,b in
    let x:UInt64,y:UInt64
    switch order {
    case .name:
      let result=(labels[a.path] ?? a.name).localizedStandardCompare(labels[b.path] ?? b.name)
      if result != .orderedSame {return result==(descending ? ComparisonResult.orderedDescending : .orderedAscending)}
      x=0;y=0
    case .allocation:x=a.bytes.allocated;y=b.bytes.allocated
    case .privateSize:
      if (a.bytes.exclusive==nil) != (b.bytes.exclusive==nil) {return a.bytes.exclusive != nil}
      x=a.bytes.privateBytes;y=b.bytes.privateBytes
    case .recent:x=UInt64(clamping:a.bytes.newest);y=UInt64(clamping:b.bytes.newest)
    case .change:x=changes[a.path]?.allocatedDelta.magnitude ?? 0;y=changes[b.path]?.allocatedDelta.magnitude ?? 0
    }
    if x==y {
      if a.bytes.allocated != b.bytes.allocated {return a.bytes.allocated>b.bytes.allocated}
      return a.path < b.path
    }
    return descending ? x>y : x<y
  }
}
