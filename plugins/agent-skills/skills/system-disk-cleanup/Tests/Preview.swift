import AppKit
import SwiftUI

@MainActor
final class PreviewRunner {
  var directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DISKLENS_PREVIEWS"]!)
  func pause(_ seconds:Double = 0.4) async {
    try? await Task.sleep(nanoseconds:UInt64(seconds*1e9))
  }
  func capture(_ window:NSWindow,_ name:String,frame:Bool=false) {
    guard let content=window.contentView else {return}
    let view=frame ? content.superview ?? content : content
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    let bounds=view.bounds
    guard let output=view.bitmapImageRepForCachingDisplay(in:bounds) else {return}
    view.cacheDisplay(in:bounds,to:output)
    guard let data=output.representation(using:.png,properties:[:]) else {return}
    try? data.write(to:directory.appendingPathComponent(name+".png"))
    print(name,output.pixelsWide,output.pixelsHigh)
  }
  func run(_ owner:AppOwner) async {
    let model=owner.model
    let win=owner.window!
    win.appearance=NSAppearance(named:.aqua)
    for _ in 0..<100 where model.isLoading {await pause(0.1)}
    await pause(1)
    capture(win,"map")
    capture(win,"frame",frame:true)
    model.modal = .coverage
    await pause()
    if let sheet=win.attachedSheet {capture(sheet,"coverage")}
    model.modal=nil
    await pause()
    win.appearance=NSAppearance(named:.darkAqua)
    await pause()
    capture(win,"dark")
    win.appearance=NSAppearance(named:.aqua)
    model.choose(.review)
    await pause()
    capture(win,"review")
    model.navigate(.review(.node))
    await pause()
    capture(win,"node")
    model.setFileAge(.month)
    await pause()
    capture(win,"aged")
    model.navigate(.review(.simulators))
    model.lookupDevices()
    await pause()
    capture(win,"devices")
    model.choose(.changes)
    await pause()
    capture(win,"changes")
    model.choose(.matches)
    await pause()
    capture(win,"matches")
    model.choose(.map)
    if let row=model.rows.first(where:{$0.name=="Projects"}) {model.open(row)}
    await pause()
    capture(win,"projects")
    model.choose(.dependencies)
    await pause()
    if let entry=model.rows.first(where:{$0.name=="node_modules" && model.index?.pick($0).eligible==true}) {model.toggle(entry)}
    if let entry=model.rows.first(where:{$0.name=="Pods"}) {model.toggle(entry)}
    await pause()
    capture(win,"dependencies")
    model.prompt()
    model.checkUse(model.basket.picks.map(\.id))
    for _ in 0..<80 where model.checkingUse {await pause(0.1)}
    await pause(0.8)
    if let sheet=win.attachedSheet {capture(sheet,"prompt")}
    model.modal=nil
    await pause()
    if let row=model.basket.picks.first?.row {
      model.inspect(row)
      await pause()
      if let sheet=win.attachedSheet {capture(sheet,"details")}
      model.modal=nil
      await pause()
    }
    model.choose(.map)
    win.setContentSize(.init(width:977,height:635))
    await pause()
    capture(win,"small")
    model.choose(.review)
    await pause()
    capture(win,"compact-review")
    model.navigate(.review(.node))
    await pause()
    capture(win,"compact-node")
    NSApp.terminate(nil)
  }
}
