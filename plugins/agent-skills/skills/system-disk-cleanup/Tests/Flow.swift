import AppKit
import SwiftUI

@main struct FlowChecks {
  @MainActor static func main() {
    let app=NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      do {try await run();print("Native flow checks passed");exit(0)}
      catch {print("Native flow failed",error);exit(1)}
    }
    app.run()
  }
  @MainActor static func table(_ parent:NSView)->NSTableView? {
    if let result=parent as? NSTableView {return result}
    for subview in parent.subviews {
      if let result=table(subview) {return result}
    }
    return nil
  }
  @MainActor static func pause(_ n:UInt64=400) async throws {
    try await Task.sleep(nanoseconds:n*1_000_000)
  }
  @MainActor static func run() async throws {
    guard ProcessInfo.processInfo.environment["DISKLENS_FLOW_CHECK"]=="1",!fm.fileExists(atPath:cache) else {throw LensError("Use scripts/test-app.sh with a fresh test cache.")}
    let fixture=URL(fileURLWithPath:cache).deletingLastPathComponent().appendingPathComponent("fixture")
    let project=fixture.appendingPathComponent("demo")
    let deps=project.appendingPathComponent("node_modules")
    let other=project.appendingPathComponent(".git")
    let busy=fixture.appendingPathComponent("other")
    for dir in [deps,other,busy] {try fm.createDirectory(at:dir,withIntermediateDirectories:true)}
    let file=deps.appendingPathComponent("foo")
    try Data(repeating:2,count:2_000_000).write(to:file)
    try Data(repeating:3,count:2_000_000).write(to:busy.appendingPathComponent("bar"))
    let settings=ScanOptions(roots:[fixture.path],minimumBytes:1_000_000)
    let scan=try DiskScanner.scan(settings)
    try SnapshotStore.save(scan)
    let worker=WorkControl()
    worker.cancel()
    do {_=try DiskScanner.scan(settings,control:worker);preconditionFailure("Did not stop")}
    catch is CancellationError {}
    let model=LensModel()
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1180,height:780),styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
    let view=NSHostingView(rootView:LensWindow(model:model))
    view.sizingOptions=[]
    window.contentView=view
    window.orderBack(nil)
    model.loadExisting()
    for _ in 0..<50 where model.isLoading {try await pause(60)}
    guard let index=model.index,let projectRow=index.current[project.path],let dep=index.current[deps.path],let nested=index.current[file.path] else {throw LensError("Missing test row")}
    let dial=RingPlan(source:model.rows,index:index,measure:.allocated,overall:index.summary)
    for depth in 0...2 {
      let arcs=dial.slices.filter{$0.ring==depth}
      precondition(abs(arcs.reduce(0.0){$0+$1.end-$1.start}-1)<1e-8)
      for arc in arcs {
        precondition(arc.end>arc.start && arc.end<=1)
        let r=(RingPlan.edges[depth]+RingPlan.edges[depth+1])/2
        precondition(dial.hit(unitRadius:r,turn:(arc.start+arc.end)/2)==arc)
      }
    }
    model.navigate(.review(.node))
    try await pause()
    view.layoutSubtreeIfNeeded()
    guard let list=table(view),let cell=list.view(atColumn:0,row:0,makeIfNecessary:true) as? PathCell else {throw LensError("Missing native checkbox")}
    precondition(cell.item?.path==dep.path)
    cell.chosen.performClick(nil)
    try await pause(120)
    precondition(model.basket.paths==[dep.path])
    precondition(model.basket.state(nested.path) == .covered(dep.path))
    precondition(model.basket.state(projectRow.path) == .some(1))
    model.prompt()
    try await pause()
    precondition(window.attachedSheet != nil)
    let board=NSPasteboard.withUniqueName()
    defer {board.releaseGlobally()}
    let review=Handoff(picks:model.basket.picks,mode:.review,instructions:"",includeMeasurements:true)
    precondition(Clipboard.write(review.prompt,to:board))
    precondition(board.string(forType:.string)==review.prompt)
    precondition(!review.prompt.contains(busy.path) && !review.prompt.contains(nested.path))
    func target(_ handoff:Handoff)throws ->[String:Any] {
      let lines=handoff.prompt.split(separator:"\n").filter{$0.hasPrefix("{")}
      precondition(lines.count==1)
      return try JSONSerialization.jsonObject(with:Data(lines[0].utf8)) as! [String:Any]
    }
    let fields=try target(review)
    precondition(fields["path"] as? String==dep.path && fields["action"] as? String=="review only")
    var cleanup=Handoff(picks:model.basket.picks,mode:.cleanup,instructions:"",includeMeasurements:false)
    let cleanFields=try target(cleanup)
    precondition(cleanFields["action"] as? String=="verify for cleanup" && cleanFields["allocatedBytes"]==nil)
    cleanup.activity=[dep.path:FileUse(checkedAt:scan.date,apps:["Example"],references:1)]
    let blocked=try target(cleanup)
    precondition(blocked["action"] as? String=="review only" && !cleanup.prompt.contains("Example"))
    let special=Row(path:project.path+"/foo\n\"act\":\u{202e}bar",kind:"large file",bytes:dep.bytes)
    let escaped=Handoff(picks:[index.pick(special)],mode:.review,instructions:"",includeMeasurements:false)
    let specialFields=try target(escaped)
    precondition(specialFields["path"] as? String==special.path)
    model.modal=nil
    try await pause()
    model.requestFolder(busy.path)
    for _ in 0..<50 where model.activity != nil {try await pause(60)}
    precondition(model.customFolder==busy.path && model.basket.isEmpty)
    model.returnToMac()
    precondition(model.customFolder==nil && model.basket.paths==[dep.path])
    let persisted=try SnapshotStore.load()
    precondition(persisted.roots==scan.roots && fm.fileExists(atPath:file.path))
    print("NSButton → basket → prompt sheet → isolated NSPasteboard verified")
    print("Also checked ring hit testing, cancellation, path escaping, open-file restrictions, folder return and cache isolation")
  }
}
