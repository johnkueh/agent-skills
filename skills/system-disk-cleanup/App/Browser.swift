import SwiftUI
import AppKit

struct NavEntry: View {
  let section: LensSection
  @ObservedObject var model:LensModel
  var compact:Bool
  @State private var hovered=false
  var selected:Bool {model.activeSection==section}
  var body:some View {
    Button {model.choose(section)} label:{
      HStack(spacing:10) {
        Symbol(section.symbol,15,weight:selected ? .semibold:.regular)
          .frame(width:19,height:20).foregroundStyle(Color.action)
        Text(section.rawValue)
          .font(.system(size:13.5,weight:selected ? .semibold:.regular))
          .foregroundStyle(Color.ink).lineLimit(1)
        Spacer(minLength:4)
        if section == .selected && model.hasSelection {
          Text(model.basket.count.formatted()).font(.system(size:11,weight:.semibold)).monospacedDigit()
            .padding(.horizontal,6).frame(minWidth:18,minHeight:18)
            .background(Capsule().fill(Color.action))
            .foregroundStyle(Color.page)
        }
      }
      .padding(.horizontal,10).frame(height:compact ? 28:33)
      .background(RoundedRectangle(cornerRadius:8).fill(selected ? Color.action.opacity(0.135):hovered ? Color.primary.opacity(0.055):Color.clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover{hovered=$0}
    .accessibilityAddTraits(selected ? [.isSelected]:[])
    .disabled(model.index==nil)
    .accessibilityLabel(section.rawValue)
  }
}

struct Sidebar:View {
  @ObservedObject var model:LensModel
  var compact:Bool
  @Environment(\.colorScheme) var appearance
  let browse:[LensSection]=[.map,.review,.changes,.matches,.large]
  let tools:[LensSection]=[.worktrees,.dependencies,.builds,.agents,.caches,.tooling]
  func caption(_ value:String)->some View {
    Text(value).font(.system(size:11.5,weight:.semibold))
      .foregroundStyle(Color.dimLabel).padding(.horizontal,10).padding(.bottom,4)
  }
  var body:some View {
    VStack(alignment:.leading,spacing:0) {
      HStack {
        Spacer()
        IconAction("sidebar.left","Hide sidebar","⌃⌘S"){model.showSidebar=false}
      }.frame(height:48)
        .background(WindowHandle())
        .padding(.horizontal,10)
      VStack(alignment:.leading,spacing:9) {
        HStack(spacing:8){
          Symbol("internaldrive",15)
          Text(model.volumeName).font(.system(size:13.5,weight:.semibold)).lineLimit(1).truncationMode(.middle)
        }
        GeometryReader {geo in
          let used = model.capacity==0 ? 0 : min(1, max(0, 1 - Double(model.freeNow)/Double(model.capacity)))
          Capsule().fill(Color.secondary.opacity(0.17))
            .overlay(alignment:.leading) {Capsule().fill(Color.action.opacity(0.88)).frame(width:geo.size.width*used)}
        }
        .frame(height:6)
        .accessibilityHidden(true)
        Text(model.capacity==0 ? "Free space unknown":"\(Display.size(model.freeNow,precision:1)) free of \(Display.size(model.capacity,precision:1))")
          .font(.system(size:11.8)).foregroundStyle(Color.dimLabel).lineLimit(1).minimumScaleFactor(0.82)
          .monospacedDigit()
      }.padding(.horizontal,20).padding(.top,compact ? 1:8).padding(.bottom,compact ? 12:22)
        .accessibilityElement(children:.combine)
        .help("Current free space on this volume")
      ScrollView{
        VStack(alignment:.leading,spacing:2) {
          caption("Explore")
          ForEach(browse){page in NavEntry(section:page,model:model,compact:compact)}
          caption("Collections").padding(.top,compact ? 8:15)
          ForEach(tools){page in NavEntry(section:page,model:model,compact:compact)}
        }.padding(.horizontal,10).frame(maxWidth:.infinity,alignment:.leading)
      }.scrollIndicators(.never)
      VStack(alignment:.leading,spacing:6){
        NavEntry(section:.selected,model:model,compact:compact)
        Divider().padding(.horizontal,8)
        if let s=model.index {
          Button{model.modal = .coverage}label:{
            HStack(spacing:8) {
              Symbol(s.snapshot.isPartial ? "exclamationmark.circle":"checkmark.circle",14)
                .foregroundStyle(s.snapshot.isPartial ? Color.caution:Color.good)
              VStack(alignment:.leading,spacing:3){
                Text(s.snapshot.isPartial ? "Partial scan":"Last scan").font(.system(size:12,weight:.medium)).foregroundStyle(Color.ink)
                Text(model.scannedAt.map(Display.time) ?? s.snapshot.date).font(.system(size:11.5)).foregroundStyle(Color.dimLabel)
              }
              Spacer()
              Symbol("chevron.right",10).foregroundStyle(Color.mutedLabel)
            }.padding(.vertical,6).padding(.horizontal,9)
          }.buttonStyle(SubtleButton()).help("See scanned locations and skipped paths")
        } else {
          Button("How DiskLens works"){model.modal = .guide}
            .buttonStyle(.link).padding(.leading,9).padding(.vertical,7)
        }
      }.padding(.horizontal,10).padding(.top,6).padding(.bottom,10)
    }
    .frame(width:217)
    .background(SideMaterial().overlay(appearance == .dark ? Color.black.opacity(0.05):Color.white.opacity(0.18)))
  }
}

struct ToolBar:View {
  @ObservedObject var model:LensModel
  @FocusState var searchFocus:Bool
  var narrow:Bool
  var secondLine:String {
    if model.isSearching {return "\(model.rows.count.formatted()) matching paths"}
    if model.index==nil {return "Read-only storage browser"}
    if model.reviewOverview {return "\(model.index?.reviewGroups.count ?? 0) groups across scanned locations"}
    if model.activeSection == .matches {return "\(model.compareGroups.count) groups"}
    if model.activeSection == .map && model.place.folder == nil && model.customFolder==nil {
      return "\(model.rows.count) locations · \(model.index?.summary.files.formatted() ?? "0") files"
    }
    if model.activeSection == .map {
      return "\(model.currentTotals.files.formatted()) files · \(Display.size(model.currentTotals.allocated)) allocated"
    }
    if model.activeSection == .review || model.activeSection == .selected {
      return "\(model.rows.count.formatted()) \(model.rows.count==1 ? "item":"items") · \(Display.size(model.currentTotals.exclusive)) private · \(Display.size(model.currentTotals.allocated)) allocated"
    }
    return "\(model.rows.count.formatted()) \(model.rows.count==1 ? "item":"items")"
  }
  var body:some View {
    HStack(spacing:10){
      if !model.showSidebar {
        Spacer().frame(width:72)
        IconAction("sidebar.left","Show sidebar","⌃⌘S"){model.showSidebar=true}
      }
      if model.index != nil {
        HStack(spacing:0){
          IconAction("chevron.left","Back","⌘["){model.back()}.disabled(!model.canGoBack)
          IconAction("chevron.right","Forward","⌘]"){model.forward()}.disabled(!model.canGoForward)
        }
      }
      VStack(alignment:.leading,spacing:3){
        Text(model.index == nil ? "DiskLens":model.title).font(.system(size:17,weight:.semibold)).lineLimit(1).truncationMode(.middle)
        Text(secondLine).font(.system(size:11.5)).foregroundStyle(Color.dimLabel).lineLimit(1).truncationMode(.tail)
      }.allowsHitTesting(false)
      Spacer(minLength:6)
      if model.index != nil {
        HStack(spacing:6) {
          Symbol("magnifyingglass",13).foregroundStyle(Color.dimLabel)
          TextField("Search paths",text:$model.query)
            .textFieldStyle(.plain).font(.system(size:13)).focused($searchFocus)
            .onSubmit{model.tableFocus+=1}
            .onExitCommand {searchFocus=false;model.exitSearch()}
            .accessibilityLabel("Search all scanned paths")
          if !model.query.isEmpty {
            Button{model.query=""} label:{Symbol("xmark.circle.fill",13).foregroundStyle(Color.dimLabel)}
              .buttonStyle(.plain).accessibilityLabel("Clear search")
          } else if !searchFocus {
            Text("⌘F").font(.system(size:11)).foregroundStyle(Color.mutedLabel)
          }
        }
        .padding(.horizontal,10).frame(width:narrow ? 160:216,height:30)
        .background(Capsule().fill(Color.layer))
        .overlay(Capsule().stroke(searchFocus ? Color.accentColor:Color.rule,lineWidth:searchFocus ? 2:0.7))
        .onChange(of:model.requestFocus){_,_ in searchFocus=true}
        if model.activeSection == .map {
          IconAction(model.showChart ? "list.bullet":"chart.pie",model.showChart ? "Show list":"Show storage map","⌘1") {model.showChart.toggle()}
        }
      }
      HStack(spacing:0){
        Button {model.rescan()}label:{
          HStack(spacing:6){
            Symbol("arrow.clockwise",13,weight:.semibold)
            if !narrow {Text(model.index==nil ? "Scan":"Rescan").font(.system(size:13,weight:.medium))}
          }.padding(.horizontal,10).frame(height:30)
        }.buttonStyle(SubtleButton()).help("Scan again  ⌘R").accessibilityLabel("Rescan")
        Divider().frame(height:15)
        Menu {
          Button(model.customFolder==nil ? "Scan this Mac":"Return to Mac scan"){if model.customFolder != nil {model.returnToMac()} else {model.startScan()}}
          Button("Scan a folder…",action:model.pickFolder)
          Divider()
          Button("View scan details"){model.modal = .coverage}.disabled(model.index==nil)
          Button("How DiskLens works"){model.modal = .guide}
        } label: {Symbol("chevron.down",10,weight:.semibold).frame(width:26,height:29)}
          .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:28)
          .accessibilityLabel("Scan options")
      }
      .padding(.horizontal,2)
      .background(Capsule().fill(Color.layer))
      .overlay(Capsule().stroke(Color.rule,lineWidth:0.7))
      .disabled(model.activity != nil || model.isLoading)
    }
    .padding(.leading,12).padding(.trailing,17).frame(height:61)
    .background(WindowHandle())
  }
}

struct Crumbs:View {
  @ObservedObject var model:LensModel
  var body:some View {
    HStack(spacing:7){
      if model.customFolder != nil {
        Button{model.returnToMac()}label:{Label("Return to Mac",systemImage:"arrow.turn.up.left")}.buttonStyle(.link).disabled(model.activity != nil)
        Divider().frame(height:16).padding(.horizontal,3)
      }
      if let folder=model.currentFolder,!model.isSearching,let index=model.index {
        let parents=index.ancestors(of:folder.path).filter{$0.path != model.customFolder}
        Button(model.customFolder==nil ? "All locations":"Folder scan"){model.navigate(.overview)}.buttonStyle(.link)
        if parents.count>2 {
          Symbol("chevron.right",9)
          Menu {
            ForEach(parents.dropLast(2)){row in
              Button(Display.label(row)){model.navigate(.browse(row.path))}
            }
          } label: {Symbol("ellipsis",13).frame(width:20,height:22)}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:20).accessibilityLabel("Other parent folders")
        }
        ForEach(parents.suffix(2)){row in
          Symbol("chevron.right",9)
          Button(Display.label(row)){model.navigate(.browse(row.path))}.buttonStyle(.link).lineLimit(1).truncationMode(.middle)
        }
        Symbol("chevron.right",9)
        Text(Display.label(folder)).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
        Spacer(minLength:8)
        IconAction("info.circle","Show folder details"){model.inspect(folder)}
        Button{
          model.toggle(folder)
        }label:{
          let chosen=model.basket.paths.contains(folder.path)
          Label(chosen ? "Selected":"Select folder",systemImage:chosen ? "checkmark.circle.fill":"plus.circle")
        }.controlSize(.small)
      } else if let selected=model.customFolder {
        Text("Folder scan · "+cleanLabel(shortPath(selected))).lineLimit(1).truncationMode(.middle)
        Spacer()
      }
    }
    .foregroundStyle(Color.dimLabel)
    .font(.system(size:12))
    .padding(.horizontal,20).frame(height:38)
  }
}

struct BottomBar:View {
  @ObservedObject var model:LensModel
  var body:some View {
    HStack(spacing:10) {
      if model.hasSelection {
        Button{model.choose(.selected)}label:{
          HStack(spacing:9){
            Symbol("checkmark.circle.fill",17).foregroundStyle(Color.action)
            Text(model.selectedTitle).font(.system(size:13,weight:.semibold)).foregroundStyle(Color.ink)
          }.padding(.horizontal,4).frame(height:28)
        }.buttonStyle(SubtleButton()).help("See selected items")
        let stats=model.basket.summary
        Text("\(Display.size(stats.exclusive)) private · \(Display.size(stats.allocated)) allocated")
          .font(.system(size:12)).monospacedDigit().foregroundStyle(Color.dimLabel).lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength:4)
        Button("Clear",action:model.clearBasket).buttonStyle(.plain).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).padding(.trailing,5).help("Clear selection")
      } else {
        Symbol("checkmark.square",15).foregroundStyle(Color.dimLabel)
        Text("Check items to create a prompt for your agent.").foregroundStyle(Color.dimLabel).font(.system(size:12.5)).lineLimit(1)
        Spacer(minLength:4)
      }
      Button{model.prompt()}label:{
        HStack(spacing:6){Symbol("doc.on.clipboard",13);Text("Review prompt").fontWeight(.medium)}.padding(.horizontal,2)
      }.buttonStyle(.borderedProminent).controlSize(.large)
        .disabled(!model.hasSelection || model.activity?.isScan==true)
        .help("Review and copy a prompt  ⌘↩")
    }
    .padding(.horizontal,20).frame(height:62)
  }
}

struct MapAndList:View {
  @ObservedObject var model:LensModel
  let index:LibraryIndex
  let width:CGFloat
  @State private var dialHover:RingSlice?
  @State private var hoverPath:String?
  @State private var plan:RingPlan?

  private func regenerate(){
    dialHover=nil
    hoverPath=nil
    plan=RingPlan(source:model.rows,index:index,measure:model.measure,overall:model.currentTotals)
  }
  var body:some View {
    HStack(spacing:0){
      if let plan {
        StorageMap(model:model,plan:plan,total:model.currentTotals,pointed:$dialHover,tablePath:hoverPath)
          .frame(width:min(max(width * 0.448,310),max(310,width-430)))
        Hairline(vertical:true)
        ListArea(model:model,colors:plan.colors,extra:false,highlight:dialHover?.root,point:$hoverPath)
      }
    }
    .onAppear(perform:regenerate)
    .onChange(of:model.rowRevision){_,_ in regenerate()}
    .onChange(of:model.measure){_,_ in regenerate()}
  }
}

struct ChangeHeader:View {
  @ObservedObject var model:LensModel
  let comparison:Comparison
  var body:some View {
    VStack(alignment:.leading,spacing:10){
      HStack(spacing:10) {
        Symbol("chart.xyaxis.line",20).foregroundStyle(Color.action)
        VStack(alignment:.leading,spacing:4){
          Text(Display.size(comparison.freeDelta.magnitude)+(comparison.freeDelta>=0 ? " more free":" less free"))
            .font(.system(size:18,weight:.semibold)).monospacedDigit()
          if let date=model.index?.previous?.timestamp {
            Text("Since "+Display.time(date)+(comparison.partial ? " · Partial scans":"")).font(.system(size:12)).foregroundStyle(Color.dimLabel)
          }
        }
        Spacer()
        Picker("Change",selection:Binding(get:{model.changeMode},set:model.setChangeMode)){
          ForEach(ChangeMode.allCases){mode in Text(mode.rawValue).tag(mode)}
        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:380)
      }
      Text(model.changeMode == .entered || model.changeMode == .left ? "Paths can cross the size threshold or move between scans. Presence alone doesn’t prove creation or deletion." : "Measured changes of 1 MB or more. A parent appears once when several smaller changes contribute.")
        .foregroundStyle(Color.dimLabel).font(.system(size:12))
    }.padding(.vertical,14).padding(.horizontal,20)
  }
}

struct MainArea:View {
  @ObservedObject var model:LensModel
  let index:LibraryIndex
  let width:CGFloat
  @State private var tablePoint:String?
  var body:some View {
    VStack(spacing:0) {
      if (model.currentFolder != nil && !model.isSearching) || model.customFolder != nil {
        Crumbs(model:model)
        Hairline()
      }
      if model.reviewOverview {
        ReviewOverview(model:model,index:index,width:width)
      } else if model.activeSection == .matches {
        SimilarFolders(model:model)
      } else if model.inChanges && index.comparison==nil {
        EmptyState("chart.xyaxis.line","See what changed","Run a second scan of the same locations to see which folders grew or shrank."){
          Button("Scan again",action:model.rescan).disabled(model.activity != nil)
        }
      } else {
        if model.inChanges,let diff=index.comparison {
          ChangeHeader(model:model,comparison:diff)
          Hairline()
        } else if model.allowsAge {
          FilterBar(model:model)
          Hairline()
        } else if let section=model.activeSection,section != .map {
          HStack(spacing:10) {
            Text(section.blurb).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
            Spacer()
          }.padding(.horizontal,20).padding(.vertical,12)
          Hairline()
        }
        if model.rows.isEmpty {
          emptyContent
        } else if model.mapVisible && width>=740 {
          MapAndList(model:model,index:index,width:width)
        } else {
          ListArea(model:model,extra:width>780,point:$tablePoint)
        }
      }
    }
  }
  @ViewBuilder private var emptyContent:some View {
    if model.allowsAge && model.fileAge != .all {
      EmptyState("calendar","Nothing matches this date","Choose another time range or show all files and folders."){
        Button("Show all"){model.setFileAge(.all)}
      }
    } else if model.isSearching {
      EmptyState("magnifyingglass","No matching paths","Try part of a file or folder name, or scan a specific folder to include smaller items."){
        Button("Clear search",action:model.exitSearch)
      }
    } else if model.activeSection == .selected {
      EmptyState("checkmark.square","Nothing selected yet","Check files or folders in any view to include them in your agent prompt."){
        Button("Explore storage"){model.choose(.map)}
      }
    } else if model.inChanges {
      EmptyState("chart.xyaxis.line","No changes in this view","Try another filter. Incomplete folders and changes below the size threshold may be omitted."){}
    } else {
      EmptyState("folder","No items in this view","Some folders may be below the size threshold or outside the scan."){
        Button("Scan a folder…",action:model.pickFolder).disabled(model.activity != nil)
      }
    }
  }
}

struct Entrance:View {
  @ObservedObject var model:LensModel
  var body:some View {
    VStack(spacing:16) {
      if model.isLoading {
        ProgressView().controlSize(.large)
        Text("Opening your last scan…").foregroundStyle(Color.dimLabel)
      } else {
        Image(nsImage:NSApplication.shared.applicationIconImage).resizable().frame(width:108,height:108)
        Text(model.activity==nil ? "Explore your Mac":"Scanning your Mac")
          .font(.system(size:26,weight:.semibold))
        Text(model.loadingError ?? "See what takes up space and how much of it is shared. Choose paths to discuss with your agent. DiskLens can’t delete files.")
          .font(.system(size:14)).foregroundStyle(Color.dimLabel).lineSpacing(3)
          .frame(maxWidth:394).multilineTextAlignment(.center)
        if model.activity==nil {
          HStack(spacing:12){
            Button("Scan a folder…",action:model.pickFolder)
            Button("Scan this Mac"){model.startScan()}.buttonStyle(.borderedProminent)
          }.controlSize(.large).padding(.top,6)
          Button("What gets scanned?"){model.modal = .guide}.buttonStyle(.link)
        }
      }
    }.frame(maxWidth:.infinity,maxHeight:.infinity)
  }
}

struct LensWindow:View {
  @ObservedObject var model:LensModel
  @State private var drop=false
  @Environment(\.accessibilityReduceMotion) var reduce
  var body:some View {
    GeometryReader {geo in
      let side=model.showSidebar && geo.size.width>=940
      let width=geo.size.width-(side ? 217:0)
      HStack(spacing:0) {
        if side {
          Sidebar(model:model,compact:geo.size.height<730)
          Hairline(vertical:true)
        }
        VStack(spacing:0){
          ToolBar(model:model,narrow:width<865)
          Hairline()
          if let activity=model.activity {
            ProgressStrip(model:model,activity:activity)
            Hairline()
          }
          if let index=model.index {
            MainArea(model:model,index:index,width:width)
              .frame(maxWidth:.infinity,maxHeight:.infinity)
            Hairline()
            BottomBar(model:model)
          } else {Entrance(model:model)}
        }
        .background(Color.page)
        .overlay(alignment:.bottom){
          if let status=model.status {
            HStack(spacing:7) {
              Symbol(status.icon,14)
              Text(status.message).font(.system(size:12.5,weight:.medium))
            }
            .padding(.horizontal,14).padding(.vertical,9)
            .background(.regularMaterial,in:Capsule())
            .shadow(color:.black.opacity(0.1),radius:8,y:2)
            .padding(.bottom,model.index==nil ? 24:72)
            .transition(.opacity)
            .allowsHitTesting(false)
          }
        }
      }
      .foregroundStyle(Color.ink)
      .frame(width:geo.size.width,height:geo.size.height)
      .overlay{
        if drop && model.activity==nil {
          RoundedRectangle(cornerRadius:22).stroke(Color.action,style:.init(lineWidth:3,dash:[8,6])).padding(10).allowsHitTesting(false)
        }
      }
      .dropDestination(for:URL.self){urls,_ in
        guard model.activity==nil,let folder=urls.first,urls.count==1,folder.isFileURL else {return false}
        model.requestFolder(folder.path)
        return true
      } isTargeted: {drop=$0}
    }
    .ignoresSafeArea()
    .animation(reduce ? nil:.easeInOut(duration:0.16),value:model.status)
    .sheet(item:$model.modal){sheet in
      switch sheet {
      case .item(let r):DetailsSheet(model:model,row:r)
      case .handoff:PromptSheet(model:model)
      case .coverage:CoverageSheet(model:model)
      case .guide,.settings:GuideSheet(model:model)
      }
    }
    .alert(item:$model.notice){notice in
      switch notice {
      case .message(let title,let explanation):return Alert(title:Text(title),message:Text(explanation))
      case .replace(let item,let n):
        return Alert(title:Text("Select the whole folder?"),message:Text("This replaces \(n) checked \(n==1 ? "item":"items") with \(Display.label(item.row)) in your prompt."),primaryButton:.default(Text("Select folder")){model.replace(with:item)},secondaryButton:.cancel())
      case .discard(let p):
        return Alert(title:Text("Leave this folder scan?"),message:Text("The current folder selection will be cleared. Your Mac scan and its selection are saved."),primaryButton:.default(Text("Continue")){if p.isEmpty {model.returnToMac(confirmed:true)} else {model.startScan(folder:p)}},secondaryButton:.cancel())
      }
    }
  }
}
