import Foundation
import Combine
import AppKit

enum Modal: Identifiable {
  case handoff
  case item(Row)
  case coverage
  case guide
  case settings
  var id:String {
    switch self {
    case .handoff:return "handoff"
    case .item(let r):return "info:"+r.path
    case .coverage:return "locations"
    case .guide:return "help"
    case .settings:return "settings"
    }
  }
}

enum Notice:Identifiable {
  case message(String,String)
  case replace(Pick,Int)
  case discard(String)
  var id:String {
    switch self {
    case .message(let title,_):return title
    case .replace(let pick,_):return pick.id
    case .discard(let path):return path
    }
  }
}

struct Status:Equatable {
  let message:String
  let icon:String
}

enum Activity:Equatable {
  case scanning(String?)
  case verifying(String)
  var isScan:Bool {if case .scanning = self {return true};return false}
}

@MainActor
final class LensModel:ObservableObject {
  @Published private(set) var index:LibraryIndex?
  @Published private(set) var place=Place.overview
  @Published private(set) var rows=[Row]()
  @Published private(set) var rowRevision=0
  @Published private(set) var basket=Basket()
  @Published private(set) var order=Order.privateSize
  @Published private(set) var descending=true
  @Published private(set) var measure=Measure.exclusive
  @Published private(set) var changeMode=ChangeMode.growth
  @Published private(set) var fileAge=FileAge.all
  @Published var reviewFilter=ReviewFilter.all
  @Published private(set) var isLoading=true
  @Published private(set) var loadingError:String?
  @Published private(set) var activity:Activity?
  @Published private(set) var isCancelling=false
  @Published private(set) var progress=ProgressReading()
  @Published private(set) var status:Status?
  @Published private(set) var checks=[String:CheckResult]()
  @Published private(set) var fileUse=[String:FileUse]()
  @Published private(set) var checkingUse=false
  private var useID=UUID()
  @Published private(set) var checkError=[String:String]()
  @Published private(set) var customFolder:String?
  @Published private(set) var freeNow:UInt64=0
  @Published private(set) var capacity:UInt64=0
  @Published private(set) var volumeName="Macintosh HD"
  @Published private(set) var deviceLabels=[String:String]()
  @Published private(set) var lookingUpDevices=false
  @Published var query="" {didSet{if query != oldValue {searchChanged()}}}
  @Published var modal:Modal?
  @Published var notice:Notice?
  @Published var showSidebar=true
  @Published var showChart=true
  @Published var requestFocus=0
  @Published var tableFocus=0
  @Published var focused:String?
  @Published var scrollTo:String?
  @Published private(set) var compareGroups=[MatchGroup]()
  @Published private(set) var scannedAt:Date?

  private var history=[Place]()
  private var future=[Place]()
  private var primary:LibraryIndex?
  private var primaryBasket=Basket()
  private var controller:WorkControl?
  private var activeID=UUID()
  private var statusTask:Task<Void,Never>?
  private var searchTask:Task<Void,Never>?
  private var fileDate:Date?
  private var updatingQuery=false
  private var loadedOnce=false
  private var pendingFolder:String?
  private var restoring=false

  var hasSelection:Bool {!basket.isEmpty}
  var isSearching:Bool {!query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
  var canGoBack:Bool {isSearching || !history.isEmpty}
  var canGoForward:Bool {!future.isEmpty && !isSearching}
  var activeSection:LensSection? {isSearching ? nil:place.section}
  var mapVisible:Bool {place.section == .map && !isSearching && showChart}
  var inChanges:Bool {activeSection == .changes}
  var reviewOverview:Bool {activeSection == .review && place.group == nil}
  var currentGroup:ReviewGroup? {index?.reviewGroups.first{$0.type==place.group}}
  var allowsAge:Bool {
    if isSearching {return true}
    if reviewOverview {return false}
    return ![.map,.changes,.matches,.selected].contains(place.section)
  }
  var blockedSelection:Bool {inChanges && changeMode == .left}
  var currentFolder:Row? {place.folder.flatMap{index?.current[$0]}}
  var selectedTitle:String {basket.count==1 ? "1 selected":"\(basket.count) selected"}
  var title:String {
    if isSearching {return "Search results"}
    if let folder=currentFolder {return Display.label(folder)}
    if let group=place.group {return group.label}
    if let customFolder,place.section == .map {return cleanLabel(fileName(customFolder))}
    return place.section.rawValue
  }
  var currentTotals:Bytes {
    if place.section == .map && !isSearching {return currentFolder?.bytes ?? index?.summary ?? Bytes()}
    return rows.reduce(into:Bytes()){$0.add($1.bytes)}
  }

  init(){refreshCapacity()}

  func refreshCapacity(){
    let directory=customFolder ?? "/System/Volumes/Data"
    if let volume=volumeCapacity(directory) {
      if volume.free != freeNow {freeNow=volume.free}
      if volume.total != capacity {capacity=volume.total}
      let location=URL(fileURLWithPath:customFolder ?? "/")
      let name=(try? location.resourceValues(forKeys:[.volumeNameKey]))?.volumeName ?? "Macintosh HD"
      if volumeName != name {volumeName=cleanLabel(name)}
    } else {
      capacity=0
      freeNow=0
      volumeName="Volume unavailable"
    }
  }

  func activate() {
    refreshCapacity()
    guard loadedOnce,!isLoading,!restoring,activity==nil,customFolder==nil,modal==nil,
      let date=try? fm.attributesOfItem(atPath:SnapshotStore.url("latest").path)[.modificationDate] as? Date,
      date != fileDate else {return}
    loadExisting()
  }

  func loadExisting() {
    guard !restoring,activity==nil else {return}
    restoring=true
    let modification=try? fm.attributesOfItem(atPath:SnapshotStore.url("latest").path)[.modificationDate] as? Date
    if primary==nil {isLoading=true}
    Task {
      let result=await Task.detached(priority:.userInitiated) { () -> Result<LibraryIndex,Error> in
        Result {
          let scan=try SnapshotStore.load()
          return LibraryIndex(scan,previous:try? SnapshotStore.load("previous"))
        }
      }.value
      restoring=false
      loadedOnce=true
      isLoading=false
      guard activity==nil else {return}
      fileDate=modification
      switch result {
      case .success(let new):
        let hadOne=primary != nil
        primary=new
        if customFolder==nil {applyIndex(new,reset:!hadOne)}
        if hadOne {toast("Loaded the latest scan",icon:"arrow.clockwise")}
      case .failure(let error):
        if modification != nil {loadingError=error.localizedDescription}
      }
      if let destination=pendingFolder {
        pendingFolder=nil
        requestFolder(destination)
      }
    }
  }

  private func applyIndex(_ new:LibraryIndex,reset:Bool) {
    index=new
    scannedAt=new.snapshot.timestamp
    loadingError=nil
    checks=[:]
    useID=UUID()
    checkingUse=false
    fileUse=[:]
    deviceLabels=[:]
    lookingUpDevices=false
    checkError=[:]
    if new.summary.unknownFiles>0 && new.summary.privateBytes==0 {measure = .allocated}
    if reset {
      fileAge = .all
      history=[];future=[];place = .overview
      clearQuery()
      order=measure == .exclusive ? .privateSize:.allocation
      descending=true
    } else {
      if let folder=place.folder, new.current[folder]==nil {place = .overview}
      if let group=place.group, !new.reviewGroups.contains(where:{$0.type==group}) {place = Place(section:.review)}
      history.removeAll{$0.folder.map{new.current[$0]==nil} ?? false}
      future.removeAll{$0.folder.map{new.current[$0]==nil} ?? false}
    }
    let missing=basket.reconcile(new)
    rebuild()
    if missing>0 {toast("Dropped \(missing) missing picks from this scan",icon:"info.circle")}
  }

  func toast(_ message:String,icon:String="checkmark.circle.fill"){
    statusTask?.cancel()
    status=Status(message:message,icon:icon)
    statusTask=Task {
      try? await Task.sleep(nanoseconds:3_800_000_000)
      if !Task.isCancelled {status=nil}
    }
  }
  func requestSearch(){requestFocus+=1}
  func highlight(_ path:String){
    guard rows.contains(where:{$0.path==path}) else {return}
    focused=path
    scrollTo=path
    tableFocus+=1
  }
  func clearQuery(){
    updatingQuery=true;query="";updatingQuery=false
    searchTask?.cancel()
  }
  func exitSearch(){
    clearQuery();fileAge = .all;rebuild();tableFocus+=1
  }
  private func searchChanged() {
    guard !updatingQuery else {return}
    searchTask?.cancel()
    fileAge = .all
    if !isSearching {rebuild();return}
    searchTask=Task {
      try? await Task.sleep(nanoseconds:85_000_000)
      if !Task.isCancelled {rebuild()}
    }
  }
  func navigate(_ destination:Place){
    guard destination != place || isSearching else {return}
    if destination != place {history.append(place)}
    future=[]
    show(destination)
  }
  func choose(_ section:LensSection){navigate(Place(section:section))}
  private func show(_ destination:Place){
    clearQuery()
    fileAge = .all
    place=destination
    order=destination.section == .changes ? .change : (measure == .exclusive ? .privateSize:.allocation)
    descending=true
    rebuild()
  }
  func back(){
    if isSearching {exitSearch();return}
    guard let to=history.popLast() else {return}
    let leaving=place
    future.append(place)
    show(to)
    if let folder=leaving.folder,rows.contains(where:{$0.path==folder}) {
      focused=folder;scrollTo=folder
    }
  }
  func forward(){
    guard let to=future.popLast() else {return}
    history.append(place)
    show(to)
  }
  func up(){
    if isSearching {exitSearch();return}
    if place.group != nil {choose(.review);return}
    if let p=place.folder {
      if let directory=index?.parent[p],directory != customFolder {navigate(.browse(directory))}
      else {navigate(.overview)}
    } else if place != .overview {navigate(.overview)}
  }
  func open(_ item:Row) {
    guard !blockedSelection else {return}
    if item.isDirectory,item.path != customFolder,let index,!(index.children[item.path] ?? []).isEmpty {
      navigate(.browse(item.path))
    } else {modal = .item(item)}
  }
  func inspect(_ row:Row) {
    guard !blockedSelection else {return}
    modal = .item(row)
  }
  func reveal(_ row:Row){
    guard fm.fileExists(atPath:row.path) else {notice = .message("Path unavailable","This item has moved or is no longer accessible. Try a fresh scan.");return}
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:row.path)])
  }
  func copyPath(_ row:Row){
    if Clipboard.write(row.path) {toast("Path copied")} else {toast("Couldn’t copy this path",icon:"exclamationmark.triangle")}
  }
  func setOrder(_ value:Order, reverse:Bool?=nil) {
    let sortDescending = reverse ?? (value==order ? !descending : value != .name)
    order=value
    descending=sortDescending
    if value == .allocation {measure = .allocated}
    if value == .privateSize {measure = .exclusive}
    rebuild()
  }
  func setMeasure(_ value:Measure) {
    measure=value
    setOrder(value == .allocated ? .allocation:.privateSize,reverse:true)
  }
  func setChangeMode(_ mode:ChangeMode) {
    changeMode=mode
    order = .change;descending=true
    rebuild()
  }
  func setFileAge(_ age:FileAge) {fileAge=age;rebuild()}
  func displayName(_ r:Row)->String {
    deviceLabels[r.path] ?? index?.contextualLabel(r,section:activeSection,group:activeSection == .review ? place.group:nil) ?? Display.label(r)
  }
  var hasDevices:Bool {
    (activeSection == .tooling || activeSection == .review && place.group == .simulators)
     && rows.contains{$0.kind=="simulator"}
  }
  func lookupDevices(){
    guard let index,!lookingUpDevices else {return}
    let devices=(index.sections[.tooling] ?? []).filter{$0.kind=="simulator"}.map(\.path)
    guard !devices.isEmpty else {return}
    lookingUpDevices=true
    Task {
      let names=await Task.detached(priority:.utility) {
        var names=[String:String]()
        for p in devices {names[p]=DeviceLookup.label(for:p)}
        return names
      }.value
      guard self.index === index else {return}
      lookingUpDevices=false
      deviceLabels=names
      if devices.count>names.count {toast("Identified \(names.count) of \(devices.count) simulators",icon:"info.circle")}
      rebuild()
    }
  }
  func rebuild(reset:Bool=true) {
    guard let index else {return}
    let source:[Row]
    if isSearching {
      var found=index.search(query)
      for (p,name) in deviceLabels where name.localizedCaseInsensitiveContains(query) {
        if let row=index.current[p],!found.contains(row) {found.append(row)}
      }
      source=found
    } else if let folder=place.folder {
      source=index.children[folder] ?? []
    } else {
      switch place.section {
      case .review:source=currentGroup?.members ?? []
      case .selected:source=basket.picks.map(\.row)
      case .changes:source=index.changeRows(changeMode)
      case .matches:source=[]
      case .map:
        if let customFolder {source=index.children[customFolder] ?? index.roots}
        else {source=index.roots}
      default:source=index.sections[place.section] ?? []
      }
    }
    let time=scannedAt ?? Date()
    let filtered=allowsAge && fileAge != .all ? source.filter{fileAge.includes($0,at:time)}:source
    let labels:[String:String]=order == .name ? Dictionary(uniqueKeysWithValues:filtered.map{($0.path,displayName($0))}):[:]
    rows=sortedRows(filtered,by:order,descending:descending,changes:index.changes,labels:labels)
    compareGroups=index.groups
    if reset {focused=nil;scrollTo=nil;rowRevision+=1}
  }

  func toggle(_ target:Row) {
    guard let index,!blockedSelection,let row=index.current[target.path],row.isDirectory==target.isDirectory else {return}
    let pick=index.pick(row)
    switch basket.state(row.path) {
    case .checked:basket.remove(row.path)
    case .none:basket.include(pick)
    case .covered(let parent):
      toast("Included with "+cleanLabel(fileName(parent)),icon:"folder")
    case .some(let n): notice = .replace(pick,n)
    }
    if activeSection == .selected {rebuild(reset:false)}
  }
  func replace(with pick:Pick){basket.include(pick);if activeSection == .selected {rebuild(reset:false)}}
  func remove(_ p:String){basket.remove(p);if activeSection == .selected {rebuild(reset:false)}}
  func clearBasket(){basket.clear();if activeSection == .selected {rebuild()}}
  func prompt(){if hasSelection && modal==nil && activity?.isScan != true {modal = .handoff}}

  func checkUse(_ paths:[String]) {
    guard !checkingUse,!paths.isEmpty else {return}
    checkingUse=true
    let id=UUID()
    useID=id
    Task {
      let result=await Task.detached(priority:.utility) { ()-> [String:FileUse] in
        do {return try ActivityReader.read(paths)}
        catch {
          let now=ISO8601DateFormatter().string(from:Date())
          return Dictionary(uniqueKeysWithValues:Set(paths).map{($0,FileUse(checkedAt:now,issue:"Check unavailable"))})
        }
      }.value
      guard id==useID else {return}
      fileUse.merge(result){_,latest in latest}
      checkingUse=false
    }
  }

  func pickFolder(){
    guard activity==nil else {return}
    let dialog=NSOpenPanel()
    dialog.canChooseFiles=false
    dialog.canChooseDirectories=true
    dialog.resolvesAliases=true
    dialog.allowsMultipleSelection=false
    dialog.showsHiddenFiles=true
    dialog.prompt="Scan folder"
    dialog.message="Inspect a folder without replacing your Mac scan."
    guard dialog.runModal() == .OK, let url=dialog.url else {return}
    requestFolder(url.path)
  }
  func openFromFinder(_ folder:String){
    if !loadedOnce || isLoading || restoring {pendingFolder=folder;return}
    if activity != nil || modal != nil || notice != nil {
      toast("Finish the current task before opening another folder.",icon:"info.circle")
      return
    }
    requestFolder(folder)
  }
  func requestFolder(_ folder:String) {
    let canonical=path(folder)
    var info=stat()
    guard lstat(canonical,&info)==0,info.st_mode & S_IFMT == S_IFDIR else {
      notice = .message("Choose a local folder","DiskLens needs an accessible folder. Files, aliases and missing folders can’t be scanned directly.")
      return
    }
    if customFolder != nil && canonical != customFolder && hasSelection {notice = .discard(canonical)}
    else {startScan(folder:canonical)}
  }
  func returnToMac(confirmed:Bool=false){
    guard customFolder != nil,activity==nil else {return}
    if !confirmed && hasSelection {notice = .discard("");return}
    customFolder=nil
    refreshCapacity()
    basket=primaryBasket
    primaryBasket=Basket()
    if let primary {applyIndex(primary,reset:true)}
    else {index=nil;place = .overview;clearQuery();rows=[];scannedAt=nil}
  }
  func rescan(){startScan(folder:customFolder)}
  private func startActivity(_ new:Activity)->(UUID,WorkControl) {
    let token=UUID()
    activeID=token
    activity=new
    isCancelling=false
    progress=ProgressReading()
    let worker=WorkControl {[weak self] reading in
      Task { @MainActor [weak self] in
        if let self,self.activeID==token,self.activity != nil {self.progress=reading}
      }
    }
    controller=worker
    return (token,worker)
  }
  private func endActivity(){
    controller=nil
    isCancelling=false
    activity=nil
    activeID=UUID()
  }
  func stop(){
    guard let controller else {return}
    isCancelling=true
    controller.cancel()
  }

  func startScan(folder:String?=nil) {
    guard activity==nil,!isLoading else {return}
    let (token,worker)=startActivity(.scanning(folder))
    let previous=folder == nil ? primary?.snapshot : (folder==customFolder ? index?.snapshot:nil)
    loadingError=nil
    Task {
      let result=await Task.detached(priority:.userInitiated) { () -> Result<LibraryIndex,Error> in
        Result {
          let options:ScanOptions
          if let folder {
            options=ScanOptions(roots:[folder],minimumBytes:1_000_000,includeTopFiles:true)
          } else {
            options=ScanOptions(roots:defaultRoots())
          }
          let scan=try DiskScanner.scan(options,control:worker)
          try worker.check()
          let view=LibraryIndex(scan,previous:previous)
          try worker.check()
          if folder==nil {try SnapshotStore.save(scan)}
          return view
        }
      }.value
      guard token==activeID else {return}
      endActivity()
      switch result {
      case .success(let data):
        let changed=customFolder != folder
        if changed {
          if folder != nil && customFolder == nil {primaryBasket=basket}
          basket=folder==nil ? primaryBasket:Basket()
        }
        customFolder=folder
        if folder==nil {
          primary=data
          fileDate=try? fm.attributesOfItem(atPath:SnapshotStore.url("latest").path)[.modificationDate] as? Date
        }
        refreshCapacity()
        toast("Scanned \(data.summary.files.formatted()) files in \(Display.elapsed(data.snapshot.elapsedSeconds ?? 0))")
        applyIndex(data,reset:changed || index==nil)
      case .failure(let e) where e is CancellationError:
        toast("Scan stopped. Your last scan is unchanged.",icon:"stop.circle")
      case .failure(let e):
        if index==nil {loadingError=e.localizedDescription}
        else {notice = .message("Couldn’t finish the scan",e.localizedDescription)}
      }
    }
  }

  func verify(_ group:MatchGroup) {
    guard activity==nil else {return}
    let (token,worker)=startActivity(.verifying(group.id))
    checkError[group.id]=nil
    checks[group.id]=nil
    Task {
      let result=await Task.detached(priority:.utility) { () -> Result<CheckResult,Error> in
        Result { try verifyContents(group.members,control:worker) }
      }.value
      guard token==activeID else {return}
      endActivity()
      switch result {
      case .success(let check):checks[group.id]=check
      case .failure(let error) where error is CancellationError:toast("Verification stopped",icon:"stop.circle")
      case .failure(let error):checkError[group.id]=error.localizedDescription
      }
    }
  }
}

enum Clipboard {
  @MainActor
  static func write(_ value:String, to board:NSPasteboard = .general) -> Bool {
    board.clearContents()
    return board.setString(value,forType:.string)
  }
}
