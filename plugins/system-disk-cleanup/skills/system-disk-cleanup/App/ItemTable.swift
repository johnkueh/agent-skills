import AppKit
import SwiftUI

enum Column {
  static let value:CGFloat = 86
  static let date:CGFloat = 112
  static let end:CGFloat = 42
  static let start:CGFloat = 18
}

struct TableHeader:View {
  @ObservedObject var model:LensModel
  let extra:Bool
  private func sorter(_ title:String,_ key:Order,align:Alignment = .trailing)->some View {
    Button{model.setOrder(key)}label:{
      HStack(spacing:5){
        if align == .trailing {Spacer(minLength:0)}
        Text(title).lineLimit(1).minimumScaleFactor(0.88)
        if model.order==key {Symbol(model.descending ? "chevron.down":"chevron.up",9,weight:.bold)}
        if align == .leading {Spacer(minLength:0)}
      }
      .frame(maxWidth:.infinity,minHeight:28,alignment:align)
      .contentShape(Rectangle())
      .foregroundStyle(model.order==key ? Color.ink:Color.dimLabel)
    }
    .buttonStyle(.plain).accessibilityLabel("Sort by "+title)
    .accessibilityValue(model.order==key ? (model.descending ? "Descending":"Ascending"):"")
  }
  var body:some View {
    HStack(spacing:0) {
      sorter("Name",.name,align:.leading).padding(.leading,Column.start+29)
      if extra {sorter("Modified",.recent).frame(width:Column.date)}
      if model.inChanges {
        sorter("Allocated",.allocation).frame(width:Column.value)
        sorter("Change",.change).frame(width:Column.value)
      } else {
        sorter("Allocated",.allocation).frame(width:Column.value)
        sorter("Private",.privateSize).frame(width:Column.value)
      }
    }
    .font(.system(size:12,weight:.semibold))
    .frame(height:44)
    .padding(.trailing,Column.end)
    .background(Color.page)
  }
}

final class LensTable: NSTableView {
  var onKey:((NSEvent)->Bool)?
  var onPoint:((Int)->Void)?
  var onContext:((Int)->NSMenu?)?
  private var area:NSTrackingArea?
  override func updateTrackingAreas(){
    super.updateTrackingAreas()
    if let area {removeTrackingArea(area)}
    let next=NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.inVisibleRect,.activeInKeyWindow],owner:self,userInfo:nil)
    area=next
    addTrackingArea(next)
  }
  override func mouseMoved(with event:NSEvent){
    onPoint?(row(at:convert(event.locationInWindow,from:nil)))
    super.mouseMoved(with:event)
  }
  override func mouseExited(with event:NSEvent){onPoint?(-1);super.mouseExited(with:event)}
  override func keyDown(with event:NSEvent){
    if onKey?(event)==true {return}
    super.keyDown(with:event)
  }
  override func menu(for event:NSEvent)->NSMenu? {
    let i=row(at:convert(event.locationInWindow,from:nil))
    return onContext?(i)
  }
  override func scrollWheel(with event:NSEvent){
    super.scrollWheel(with:event)
    onPoint?(row(at:convert(event.locationInWindow,from:nil)))
  }
}

final class EntryBackground:NSTableRowView {
  var highlighted=false {didSet{if highlighted != oldValue {needsDisplay=true}}}
  override func drawBackground(in dirtyRect:NSRect){
    if highlighted && !isSelected {
      Palette.soft.setFill()
      NSBezierPath(roundedRect:bounds.insetBy(dx:6,dy:1),xRadius:8,yRadius:8).fill()
    }
    if !isSelected {
      Palette.divider.setFill()
      NSRect(x:Column.start+28,y:bounds.height-0.5,width:max(0,bounds.width-Column.start-42),height:0.5).fill()
    }
  }
  override func drawSelection(in dirtyRect:NSRect){
    Palette.selection.setFill()
    NSBezierPath(roundedRect:bounds.insetBy(dx:6,dy:1),xRadius:8,yRadius:8).fill()
  }
  override var interiorBackgroundStyle:NSView.BackgroundStyle {.normal}
}

final class PathCell:NSView {
  var chosen=NSButton(checkboxWithTitle:"",target:nil,action:nil)
  var icon=NSImageView()
  var title=NSTextField(labelWithString:"")
  var subtitle=NSTextField(labelWithString:"")
  var date=NSTextField(labelWithString:"")
  var first=NSTextField(labelWithString:"")
  var second=NSTextField(labelWithString:"")
  var enter=NSButton()
  var item:Row?
  var onPick:((Row)->Void)?
  var onEnter:((Row)->Void)?
  var showDate=false
  override var isFlipped:Bool {true}

  static let modified:DateFormatter = {
    let formatter=DateFormatter()
    formatter.dateFormat="d MMM yyyy"
    return formatter
  }()

  override init(frame frameRect:NSRect) {
    super.init(frame:frameRect)
    chosen.target=self
    chosen.action=#selector(check)
    chosen.controlSize = .regular
    chosen.allowsMixedState=true
    enter.isBordered=false
    enter.target=self
    enter.action=#selector(openItem)
    enter.bezelStyle = .inline
    enter.imagePosition = .imageOnly
    for text in [title,subtitle,date,first,second] {
      text.lineBreakMode = .byTruncatingMiddle
      text.maximumNumberOfLines=1
      text.cell?.usesSingleLineMode=true
    }
    title.font = .systemFont(ofSize:13.5,weight:.medium)
    subtitle.font = .systemFont(ofSize:11.5)
    subtitle.textColor=Palette.dim
    title.textColor=Palette.primary
    date.font = .systemFont(ofSize:12)
    date.textColor=Palette.dim
    date.alignment = .right
    for label in [first,second] {label.alignment = .right}
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.setAccessibilityElement(false)
    [chosen,icon,title,subtitle,date,first,second,enter].forEach{addSubview($0)}
  }
  required init?(coder:NSCoder){nil}

  @objc func check() {if let item {onPick?(item)}}
  @objc func openItem(){if let item {onEnter?(item)}}

  func updatePick(_ state:Basket.State,removed:Bool) {
    guard let item else {return}
    chosen.isEnabled = !removed
    let name=cleanLabel(shortPath(item.path))
    chosen.setAccessibilityLabel("Include "+name+" in prompt")
    switch state {
    case .checked: chosen.state = .on;chosen.toolTip="Remove from selection"
    case .none:chosen.state = .off;chosen.toolTip="Select for agent prompt"
    case .some(let n):
      chosen.state = .mixed
      chosen.toolTip="\(n) selections inside. Choose the entire folder instead."
    case .covered(let p):
      chosen.state = .on
      chosen.isEnabled=false
      chosen.toolTip="Included with "+cleanLabel(shortPath(p))
    }
    if removed {chosen.toolTip="No longer in the scan"}
  }
  func configure(row r:Row,name:String,order:Order,valueColor:NSColor,canOpen:Bool,hasDate:Bool,delta:Change?,historic:Bool,pick:Basket.State) {
    item=r
    showDate=hasDate
    updatePick(pick,removed:historic)
    let full=cleanLabel(shortPath(r.path))
    let hint=r.bytes.omitted>0 ? "Partial · ":""
    title.stringValue=name
    title.toolTip=full
    subtitle.stringValue=hint+full
    subtitle.toolTip=full
    icon.image=NSImage(systemSymbolName:Display.symbol(r),accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:17,weight:.regular))
    icon.contentTintColor=valueColor
    date.isHidden = !hasDate
    if hasDate {
      date.stringValue=r.bytes.newest>0 ? Self.modified.string(from:Date(timeIntervalSince1970:Double(r.bytes.newest))):"—"
    }
    let boldFont=NSFont.monospacedDigitSystemFont(ofSize:12.8,weight:.semibold)
    let normalFont=NSFont.monospacedDigitSystemFont(ofSize:12.5,weight:.regular)
    first.font=order == .allocation ? boldFont:normalFont
    first.textColor=order == .allocation ? Palette.primary:Palette.dim
    first.stringValue=Display.size(r.bytes.allocated)
    first.toolTip="Allocated · \(r.bytes.allocated.formatted()) bytes"
    first.setAccessibilityLabel("Allocated "+first.stringValue)
    second.font=order == .privateSize || delta != nil ? boldFont:normalFont
    if let delta {
      second.stringValue=delta.measured ? Display.change(delta.allocatedDelta) : historic ? "Left scan":"New"
      second.textColor=delta.allocatedDelta>0 ? Palette.warn:Palette.mint
      second.toolTip="Change in allocated size"
      second.setAccessibilityLabel("Change "+second.stringValue)
    } else {
      second.stringValue=Display.size(r.bytes.exclusive)
      second.textColor=order == .privateSize ? Palette.primary:Palette.dim
      second.toolTip=r.bytes.exclusive.map{"Private · "+$0.formatted()+" bytes"} ?? "Private size unavailable for some files"
      second.setAccessibilityLabel("Private "+second.stringValue)
    }
    let symbol=canOpen ? "chevron.right":"info.circle"
    enter.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:canOpen ? 11:13,weight:.medium))
    enter.contentTintColor=Palette.muted
    enter.toolTip=(canOpen ? "Explore ":"Show details for ")+name
    enter.setAccessibilityLabel(enter.toolTip ?? name)
    enter.isHidden=historic
    needsLayout=true
  }

  override func layout(){
    super.layout()
    let mid=bounds.height/2, right=bounds.width-Column.end
    chosen.frame=NSRect(x:Column.start-1,y:mid-9,width:19,height:19)
    icon.frame=NSRect(x:Column.start+25,y:mid-11,width:22,height:22)
    let origin=Column.start+56
    let labelWidth=max(0,right-2*Column.value-(showDate ? Column.date:0)-origin-8)
    title.frame=NSRect(x:origin,y:mid-18,width:labelWidth,height:19)
    subtitle.frame=NSRect(x:origin,y:mid+2,width:labelWidth,height:17)
    date.frame=NSRect(x:right-Column.value*2-Column.date,y:mid-9,width:Column.date,height:18)
    first.frame=NSRect(x:right-Column.value*2+2,y:mid-9,width:Column.value-2,height:19)
    second.frame=NSRect(x:right-Column.value+2,y:mid-9,width:Column.value-2,height:19)
    enter.frame=NSRect(x:right+6,y:mid-13,width:27,height:26)
  }
}

struct ItemTable:NSViewRepresentable {
  @ObservedObject var model:LensModel
  let colorKeys:[String:Int]
  let extra:Bool
  let highlight:String?
  @Binding var point:String?

  func makeCoordinator()->Coordinator {Coordinator(self)}
  func makeNSView(context:Context)->NSScrollView {
    let scroll=NSScrollView()
    let table=LensTable()
    let col=NSTableColumn(identifier:.init("storage"))
    col.resizingMask = .autoresizingMask
    col.minWidth=150
    table.addTableColumn(col)
    table.headerView=nil
    table.style = .plain
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    table.intercellSpacing = .zero
    table.rowHeight=56
    table.rowSizeStyle = .custom
    table.backgroundColor = .clear
    table.focusRingType = .none
    table.allowsMultipleSelection=false
    table.allowsEmptySelection=true
    table.usesAlternatingRowBackgroundColors=false
    table.usesAutomaticRowHeights=false
    table.setAccessibilityLabel("Storage paths. Space selects for your prompt. Return opens the highlighted item.")
    let coordinator=context.coordinator
    coordinator.table=table
    table.dataSource=coordinator
    table.delegate=coordinator
    table.target=coordinator
    table.doubleAction=#selector(Coordinator.openSelected)
    table.onKey={ [weak coordinator] event in coordinator?.key(event) ?? false}
    table.onPoint={ [weak coordinator] row in coordinator?.hover(row)}
    table.onContext={ [weak coordinator] row in coordinator?.menu(row)}
    scroll.documentView=table
    scroll.hasVerticalScroller=true
    scroll.hasHorizontalScroller=false
    scroll.drawsBackground=false
    scroll.autohidesScrollers=true
    scroll.automaticallyAdjustsContentInsets=false
    scroll.contentInsets = NSEdgeInsets()
    return scroll
  }
  func updateNSView(_ view:NSScrollView,context:Context) {
    context.coordinator.update(self)
  }

  @MainActor final class Coordinator:NSObject,NSTableViewDelegate,NSTableViewDataSource {
    var owner:ItemTable
    weak var table:LensTable?
    var rows=[Row]()
    var revision = -1
    var focus = 0
    var selection=Basket()
    var lastHover = -1
    var currentHighlight:String?
    var rendering=false
    var model:LensModel {owner.model}
    init(_ owner:ItemTable){self.owner=owner}
    func update(_ view:ItemTable) {
      guard let table else {return}
      let needsReset=revision != view.model.rowRevision
      let needsRender=needsReset || owner.extra != view.extra || rows.count != view.model.rows.count || owner.colorKeys != view.colorKeys
      let refresh=selection != view.model.basket
      owner=view
      selection=model.basket
      rendering=true
      defer {rendering=false}
      if needsRender {
        revision=model.rowRevision
        lastHover = -1
        rows=model.rows
        table.reloadData()
        if let selected=model.focused, let idx=rows.firstIndex(where:{$0.path==selected}){
          table.selectRowIndexes(IndexSet(integer:idx),byExtendingSelection:false)
          table.scrollRowToVisible(idx)
        } else {
          table.deselectAll(nil)
          if needsReset && !rows.isEmpty {table.scrollRowToVisible(0)}
        }
      } else if refresh {
        let visible=table.rows(in:table.visibleRect)
        if visible.location != NSNotFound {
          for i in visible.location..<NSMaxRange(visible) where rows.indices.contains(i) {
            let cell=table.view(atColumn:0,row:i,makeIfNecessary:false) as? PathCell
            cell?.updatePick(selection.state(rows[i].path),removed:model.blockedSelection)
          }
        }
      }
      if currentHighlight != owner.highlight || needsRender {
        currentHighlight=owner.highlight
        styleRows()
      }
      if focus != model.tableFocus {
        focus=model.tableFocus
        let target=model.scrollTo.flatMap{p in rows.firstIndex{$0.path==p}}
        DispatchQueue.main.async { [weak table] in
          guard let table,let window=table.window else {return}
          window.makeFirstResponder(table)
          if let target,target<table.numberOfRows {
            table.selectRowIndexes(IndexSet(integer:target),byExtendingSelection:false)
            table.scrollRowToVisible(target)
          } else if table.selectedRow<0 && table.numberOfRows>0 {table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)}
        }
      }
    }
    func numberOfRows(in tableView:NSTableView)->Int {rows.count}
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int)->NSTableRowView? {
      let id=NSUserInterfaceItemIdentifier("DiskLens.row")
      let view=tableView.makeView(withIdentifier:id,owner:self) as? EntryBackground ?? EntryBackground()
      view.identifier=id
      view.highlighted=row==lastHover || rows[row].path==currentHighlight
      return view
    }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row index:Int)->NSView? {
      let id=NSUserInterfaceItemIdentifier("DiskLens.cell")
      let view=tableView.makeView(withIdentifier:id,owner:self) as? PathCell ?? PathCell()
      view.identifier=id
      let r=rows[index]
      let color=owner.colorKeys[r.path].map{Palette.wheel[$0]} ?? Palette.color(for:r)
      let hasChildren = !(model.index?.children[r.path] ?? []).isEmpty
      view.configure(row:r,name:model.displayName(r),order:model.order,valueColor:color,canOpen:hasChildren,hasDate:owner.extra,
        delta:model.inChanges ? model.index?.changes[r.path]:nil,historic:model.blockedSelection,pick:selection.state(r.path))
      view.onPick={ [weak self,weak view] row in
        guard let self else {return}
        self.model.toggle(row)
        view?.updatePick(self.model.basket.state(row.path),removed:self.model.blockedSelection)
      }
      view.onEnter={ [weak self] row in self?.model.open(row)}
      return view
    }
    func tableViewSelectionDidChange(_ notification:Notification) {
      guard !rendering,let table else {return}
      let i=table.selectedRow
      model.focused=rows.indices.contains(i) ? rows[i].path:nil
    }
    func hover(_ i:Int){
      if lastHover==i {return}
      lastHover=i
      owner.point=rows.indices.contains(i) ? rows[i].path:nil
      styleRows()
    }
    func styleRows() {
      guard let table else {return}
      table.enumerateAvailableRowViews { v,i in
        guard let bg=v as? EntryBackground, self.rows.indices.contains(i) else {return}
        bg.highlighted=self.lastHover==i || self.rows[i].path==self.currentHighlight
      }
    }
    @objc func openSelected(){
      guard let table else {return}
      let i=table.clickedRow
      if rows.indices.contains(i) {model.open(rows[i])}
    }
    func key(_ event:NSEvent)->Bool {
      guard let table else {return false}
      if event.modifierFlags.contains(.command) && event.keyCode==126 {model.up();return true}
      if event.keyCode==123 && !event.modifierFlags.contains(.command) {model.back();return true}
      let i=table.selectedRow
      guard rows.indices.contains(i) else {return false}
      switch event.keyCode {
      case 49:model.toggle(rows[i]);return true
      case 36,76,124:model.open(rows[i]);return true
      case 125 where event.modifierFlags.contains(.command):model.open(rows[i]);return true
      case 34 where event.modifierFlags.contains(.command):model.inspect(rows[i]);return true
      default:return false
      }
    }
    func menu(_ i:Int)->NSMenu? {
      guard rows.indices.contains(i),!model.blockedSelection else {return nil}
      let row=rows[i]
      let menu=NSMenu()
      func item(_ label:String,_ symbol:String,_ action:Selector) {
        let option=NSMenuItem(title:label,action:action,keyEquivalent:"")
        option.target=self
        option.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
        option.representedObject=row
        menu.addItem(option)
      }
      if row.isDirectory {
        if !(model.index?.children[row.path] ?? []).isEmpty {item("Explore folder","folder",#selector(enter))}
        if model.activity==nil {item("Scan this folder…","arrow.clockwise",#selector(rescan))}
      }
      item("Show details","info.circle",#selector(details))
      item("Reveal in Finder","magnifyingglass",#selector(reveal))
      item("Copy path","doc.on.doc",#selector(copyPath))
      menu.addItem(.separator())
      item(selection.state(row.path) == .checked ? "Remove from selection":"Select for prompt","checkmark.circle",#selector(toggle))
      return menu
    }
    @objc func enter(_ item:NSMenuItem){if let row=item.representedObject as? Row {model.open(row)}}
    @objc func rescan(_ item:NSMenuItem){if let row=item.representedObject as? Row {model.requestFolder(row.path)}}
    @objc func details(_ item:NSMenuItem){if let row=item.representedObject as? Row {model.inspect(row)}}
    @objc func reveal(_ item:NSMenuItem){if let row=item.representedObject as? Row {model.reveal(row)}}
    @objc func copyPath(_ item:NSMenuItem){if let row=item.representedObject as? Row {model.copyPath(row)}}
    @objc func toggle(_ item:NSMenuItem){if let row=item.representedObject as? Row {model.toggle(row)}}
  }
}

struct ListArea:View {
  @ObservedObject var model:LensModel
  var colors:[String:Int]=[:]
  var extra=false
  var highlight:String?
  @Binding var point:String?
  var body:some View {
    VStack(spacing:0) {
      TableHeader(model:model,extra:extra)
      Hairline()
      ItemTable(model:model,colorKeys:colors,extra:extra,highlight:highlight,point:$point)
    }
  }
}
