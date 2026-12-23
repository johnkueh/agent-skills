import AppKit
import SwiftUI

@main
struct DiskLens {
  @MainActor static func main(){
    umask(0o077)
    let app=NSApplication.shared
    #if LENS_QA
    app.setActivationPolicy(.accessory)
    #else
    app.setActivationPolicy(.regular)
    #endif
    let owner=AppOwner()
    app.delegate=owner
    withExtendedLifetime(owner){app.run()}
  }
}

@MainActor
final class AppOwner:NSObject,NSApplicationDelegate,NSWindowDelegate,NSMenuItemValidation {
  let model=LensModel()
  var window:NSWindow!
  var ticker:Timer?

  func applicationDidFinishLaunching(_ notification:Notification) {
    NSApp.mainMenu=makeMenus()
    NSApp.appearance=nil
    let available=NSScreen.main?.visibleFrame.size ?? NSSize(width:1440,height:900)
    let size=NSSize(width:min(1280,max(974,available.width-96)),height:min(824,max(610,available.height-68)))
    let win=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
    window=win
    win.title="DiskLens"
    win.titleVisibility = .hidden
    win.titlebarAppearsTransparent=true
    win.titlebarSeparatorStyle = .none
    win.isReleasedWhenClosed=false
    win.backgroundColor=Palette.canvas
    win.contentMinSize=NSSize(width:974,height:610)
    win.collectionBehavior=[.fullScreenPrimary]
    win.tabbingMode = .disallowed
    win.isMovableByWindowBackground=false
    let view=NSHostingView(rootView:LensWindow(model:model))
    view.sizingOptions=[]
    view.safeAreaRegions=[]
    win.contentView=view
    win.delegate=self
    win.center()
    #if LENS_QA
    win.orderBack(nil)
    model.loadExisting()
    Task { @MainActor in await PreviewRunner().run(self) }
    #else
    win.setFrameAutosaveName("DiskLensStorage")
    win.makeKeyAndOrderFront(nil)
    NSApp.activate()
    model.loadExisting()
    ticker=Timer.scheduledTimer(withTimeInterval:30,repeats:true){[weak self] _ in
      Task { @MainActor in
        guard let self,self.window?.isVisible==true else {return}
        self.model.refreshCapacity()
      }
    }
    #endif
  }

  func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
    if !flag {window?.makeKeyAndOrderFront(nil)}
    return true
  }
  func applicationDidBecomeActive(_ notification:Notification){model.activate()}
  func application(_ sender:NSApplication,open urls:[URL]){
    guard urls.count==1,let selected=urls.first,selected.isFileURL else {return}
    model.openFromFinder(selected.path)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
  func applicationWillTerminate(_ notification:Notification){model.stop();ticker?.invalidate()}

  func makeMenus()->NSMenu {
    let bar=NSMenu()
    func section(_ name:String)->NSMenu {
      let menu=NSMenu(title:name)
      let item=NSMenuItem(title:name,action:nil,keyEquivalent:"")
      item.submenu=menu
      bar.addItem(item)
      return menu
    }
    func add(_ menu:NSMenu,_ name:String,_ selector:Selector,_ key:String="",_ modifiers:NSEvent.ModifierFlags=[.command],target:AnyObject?=nil,tag:Int=0){
      let item=NSMenuItem(title:name,action:selector,keyEquivalent:key)
      item.keyEquivalentModifierMask=modifiers
      item.target=target
      item.tag=tag
      menu.addItem(item)
    }
    let app=section("DiskLens")
    add(app,"About DiskLens",#selector(NSApplication.orderFrontStandardAboutPanel(_:)))
    app.addItem(.separator())
    let services=NSMenu()
    let service=NSMenuItem(title:"Services",action:nil,keyEquivalent:"")
    service.submenu=services
    app.addItem(service)
    NSApp.servicesMenu=services
    app.addItem(.separator())
    add(app,"Hide DiskLens",#selector(NSApplication.hide(_:)),"h")
    add(app,"Hide Others",#selector(NSApplication.hideOtherApplications(_:)),"h",[.command,.option])
    add(app,"Show All",#selector(NSApplication.unhideAllApplications(_:)))
    app.addItem(.separator())
    add(app,"Quit DiskLens",#selector(NSApplication.terminate(_:)),"q")
    let file=section("File")
    add(file,"Rescan",#selector(refresh),"r",target:self)
    add(file,"Scan a Folder…",#selector(openFolder),"o",target:self)
    add(file,"Stop",#selector(stop),".",target:self)
    file.addItem(.separator())
    add(file,"Show Details",#selector(info),"i",target:self)
    add(file,"Reveal in Finder",#selector(reveal),"r",[.command,.shift],target:self)
    add(file,"Review Prompt…",#selector(prompt),"\r",target:self)
    file.addItem(.separator())
    add(file,"Close",#selector(NSWindow.performClose(_:)),"w")
    let edit=section("Edit")
    add(edit,"Undo",Selector(("undo:")),"z")
    add(edit,"Redo",Selector(("redo:")),"z",[.command,.shift])
    edit.addItem(.separator())
    add(edit,"Cut",#selector(NSText.cut(_:)),"x")
    add(edit,"Copy",#selector(NSText.copy(_:)),"c")
    add(edit,"Paste",#selector(NSText.paste(_:)),"v")
    add(edit,"Select All",#selector(NSText.selectAll(_:)),"a")
    edit.addItem(.separator())
    add(edit,"Find a Path",#selector(find),"f",target:self)
    add(edit,"Clear Selection",#selector(clear),"k",[.command,.shift],target:self)
    let view=section("View")
    add(view,"Hide Sidebar",#selector(sidebar),"s",[.command,.control],target:self)
    add(view,"Show List",#selector(mapLayout),"1",target:self)
    add(view,"Scan Details",#selector(coverage),"i",[.command,.shift],target:self)
    view.addItem(.separator())
    add(view,"Enter Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.command,.control])
    let go=section("Go")
    add(go,"Back",#selector(back),"[",target:self)
    add(go,"Forward",#selector(forward),"]",target:self)
    add(go,"Enclosing Folder",#selector(up),String(UnicodeScalar(NSUpArrowFunctionKey)!),target:self)
    go.addItem(.separator())
    for (idx,page) in LensSection.allCases.enumerated() {
      let key:[LensSection:String]=[.map:"2",.review:"3",.changes:"4",.matches:"5",.selected:"0"]
      add(go,page.rawValue,#selector(navigate(_:)),key[page] ?? "",target:self,tag:idx)
    }
    let windows=section("Window")
    add(windows,"Minimize",#selector(NSWindow.performMiniaturize(_:)),"m")
    add(windows,"Zoom",#selector(NSWindow.performZoom(_:)))
    NSApp.windowsMenu=windows
    let help=section("Help")
    add(help,"DiskLens Help",#selector(guide),"?",target:self)
    NSApp.helpMenu=help
    return bar
  }

  func validateMenuItem(_ item:NSMenuItem)->Bool {
    if model.modal != nil || model.notice != nil {return false}
    switch item.action {
    case #selector(sidebar):item.title=model.showSidebar ? "Hide Sidebar":"Show Sidebar";return true
    case #selector(mapLayout):item.title=model.showChart ? "Show List":"Show Map";return model.activeSection == .map
    case #selector(refresh),#selector(openFolder):return model.activity==nil && !model.isLoading
    case #selector(stop):return model.activity != nil
    case #selector(info),#selector(reveal):return model.focused != nil && !model.blockedSelection
    case #selector(clear):return model.hasSelection
    case #selector(prompt):return model.hasSelection && model.activity?.isScan != true
    case #selector(back):return model.canGoBack
    case #selector(forward):return model.canGoForward
    case #selector(up):return model.place != .overview || model.isSearching
    case #selector(guide):return true
    case #selector(navigate(_:)):item.state=LensSection.allCases[item.tag]==model.activeSection ? .on:.off;return model.index != nil
    default:return model.index != nil
    }
  }
  @objc func refresh(){model.rescan()}
  @objc func openFolder(){model.pickFolder()}
  @objc func stop(){model.stop()}
  @objc func find(){model.requestSearch()}
  @objc func clear(){model.clearBasket()}
  @objc func prompt(){model.prompt()}
  @objc func sidebar(){model.showSidebar.toggle()}
  @objc func mapLayout(){model.showChart.toggle()}
  @objc func coverage(){model.modal = .coverage}
  @objc func guide(){model.modal = .guide}
  @objc func back(){model.back()}
  @objc func forward(){model.forward()}
  @objc func up(){model.up()}
  @objc func info(){if let p=model.focused, let item=model.index?.current[p]{model.inspect(item)}}
  @objc func reveal(){if let p=model.focused, let item=model.index?.current[p]{model.reveal(item)}}
  @objc func navigate(_ sender:NSMenuItem){model.choose(LensSection.allCases[sender.tag])}
}
