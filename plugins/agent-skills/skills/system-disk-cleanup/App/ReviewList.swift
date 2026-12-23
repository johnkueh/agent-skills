import SwiftUI

extension ReviewType {
  var symbol:String {
    switch self {
    case .xcode:return "hammer.fill"
    case .products:return "app.dashed"
    case .builds:return "hammer"
    case .pods:return "shippingbox.fill"
    case .node:return "hexagon.fill"
    case .python:return "chevron.left.forwardslash.chevron.right"
    case .web:return "globe"
    case .environments:return "shippingbox"
    case .simulators:return "iphone.gen3"
    case .android:return "wrench.and.screwdriver.fill"
    case .rust:return "gearshape.fill"
    case .tools:return "terminal"
    case .downloads:return "arrow.down.circle.fill"
    case .jobs:return "tray.full.fill"
    case .models:return "cpu"
    case .packages:return "cube.box.fill"
    case .appCaches:return "archivebox.fill"
    case .history:return "clock.arrow.circlepath"
    case .virtualDisks:return "externaldrive.fill"
    case .git:return "arrow.triangle.branch"
    case .sources:return "swift"
    case .vaults:return "lock.fill"
    }
  }

  var color:Color {
    let n:Int
    switch self {
    case .xcode,.products,.appCaches,.python:return .action
    case .builds,.tools,.rust:n=7
    case .pods,.node,.environments,.web:n=2
    case .simulators,.android:n=1
    case .models,.downloads,.jobs:n=8
    default:return .dimLabel
    }
    return Color(nsColor:Palette.wheel[n])
  }
}

enum ReviewFilter:String,CaseIterable,Identifiable {
  case all="All groups"
  case generated="Rebuildable"
  case keep="Keep"
  var id:String {rawValue}
}

struct ReviewOverview:View {
  @ObservedObject var model:LensModel
  let index:LibraryIndex
  let width:CGFloat
  @State private var help=false

  var body:some View {
    let check=index.reviewGroups.filter{$0.type.level != .protected && (model.reviewFilter == .all || model.reviewFilter == .generated && $0.type.level == .generated)}
    let keep=index.reviewGroups.filter{$0.type.level == .protected && model.reviewFilter != .generated}
    let tight=width<885
    let share:CGFloat=width>1060 ? 174:width>880 ? 130:105
    VStack(alignment:.leading,spacing:0) {
      HStack(spacing:14) {
        Picker("Items to review",selection:$model.reviewFilter) {
          ForEach(ReviewFilter.allCases){f in Text(f.rawValue).tag(f)}
        }.pickerStyle(.segmented).labelsHidden().frame(width:280)
        Spacer(minLength:0)
        Button{help.toggle()}label:{
          HStack(spacing:6) {
            Text("How to read these sizes")
            Symbol("questionmark.circle",13)
          }.foregroundStyle(Color.action).font(.system(size:12.5))
        }.buttonStyle(.plain).popover(isPresented:$help){
          VStack(alignment:.leading,spacing:11){
            Text("Private share").font(.headline)
            Text("The bar shows the percentage of each group’s allocated size that belongs to individual files. A short bar often means many copies share the same space.")
            Text("Each path appears only once in this view. It covers recognised patterns in your scan. Open the storage map to see everything measured.")
            Text("Actual space recovered can differ. Check active use and backups before asking your agent to change files.")
          }.lineSpacing(2).font(.system(size:13)).frame(width:290).padding(18).fixedSize(horizontal:false,vertical:true)
        }
      }.padding(.horizontal,20).padding(.vertical,14)
      Hairline()
      HStack(spacing:0) {
        Text("Group").frame(maxWidth:.infinity,alignment:.leading)
        Text("Items").frame(width:58,alignment:.trailing)
        Text("Private share").frame(width:share+24,alignment:.trailing)
        Text("Allocated").frame(width:Column.value,alignment:.trailing)
        Text("Private").frame(width:Column.value,alignment:.trailing)
        Symbol("chevron.down",9,weight:.bold).frame(width:17,alignment:.trailing)
      }
      .font(.system(size:12,weight:.semibold)).foregroundStyle(Color.dimLabel)
      .padding(.leading,23).padding(.trailing,25).frame(height:40)
      Hairline()
      if check.isEmpty && keep.isEmpty {
        EmptyState("checklist","No groups in this view","Try another filter or explore the map for files outside the recognised groups."){
          if model.reviewFilter != .all {Button("All groups"){model.reviewFilter = .all}}
          else {Button("Explore storage"){model.choose(.map)}}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
      } else {
        ScrollView {
          LazyVStack(alignment:.leading,spacing:0){
            if !check.isEmpty {
              section(model.reviewFilter == .all ? "Review before cleanup":"Rebuildable caches","Check which items are still in use.",icon:"checklist",groups:check,bar:share,tight:tight)
            }
            if !keep.isEmpty {
              section("Keep by default","Use the owning app to review these items.",icon:"lock",groups:keep,bar:share,tight:tight)
            }
          }.padding(.bottom,12)
        }.id(model.reviewFilter)
      }
    }
  }

  @ViewBuilder func section(_ title:String,_ message:String,icon:String,groups:[ReviewGroup],bar:CGFloat,tight:Bool)->some View {
    HStack(spacing:8){
      Symbol(icon,13)
      Text(title).font(.system(size:12.5,weight:.semibold))
      Text(message).foregroundStyle(Color.dimLabel).font(.system(size:12))
    }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).frame(height:37).background(Color.layer)
    ForEach(groups){group in
      ReviewRow(model:model,group:group,bar:bar,tight:tight)
    }
  }
}

struct ReviewRow:View {
  @ObservedObject var model:LensModel
  let group:ReviewGroup
  let bar:CGFloat
  let tight:Bool
  @State private var hovering=false
  var body:some View {
    let t=group.type
    let size=group.total
    let ratio=size.exclusive.map{min(1,Double($0)/Double(max(size.allocated,1)))}
    let portion=ratio.map{r in
      if r>0 && r<0.01 {return "<1%"}
      if r>0.99 && r<1 {return ">99%"}
      return r.formatted(.percent.precision(.fractionLength(0)))
    } ?? "—"
    let marked = model.basket.isEmpty ? false : group.members.contains{model.basket.state($0.path) != .none}
    Button{model.navigate(.review(t))}label:{
      HStack(spacing:0){
        HStack(spacing:tight ? 9:13){
          Symbol(t.symbol,17).frame(width:33,height:33).foregroundStyle(t.color)
            .background(RoundedRectangle(cornerRadius:9).fill(t.color.opacity(0.09)))
          VStack(alignment:.leading,spacing:4){
            HStack(spacing:6){
              Text(t.label).font(.system(size:13.5,weight:.semibold)).lineLimit(1)
              if size.omitted>0 {Symbol("exclamationmark.circle",12).foregroundStyle(Color.caution).help("Partial scan")}
              if marked {Symbol("checkmark.circle.fill",12).foregroundStyle(Color.action).help("Includes selected items")}
            }
            Text(t.hint).font(.system(size:12)).foregroundStyle(Color.dimLabel)
              .lineLimit(2).fixedSize(horizontal:false,vertical:true).multilineTextAlignment(.leading)
          }
        }.frame(maxWidth:.infinity,alignment:.leading)
        Text(group.members.count.formatted()).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).frame(width:58,alignment:.trailing)
        HStack(spacing:7){
          GeometryReader{geo in
            Capsule().fill(Color.secondary.opacity(0.16))
              .overlay(alignment:.leading){
                if let ratio,ratio>0 {
                  Capsule().fill(t.level == .protected ? Color.dimLabel:Color.action.opacity(0.88))
                    .frame(width:max(2,geo.size.width*ratio))
                }
              }
          }.frame(height:7)
          Text(portion).font(.system(size:11.5,weight:.medium)).foregroundStyle(Color.dimLabel)
            .frame(width:41,alignment:.trailing)
        }.frame(width:bar).padding(.leading,24)
        Text(Display.size(size.allocated)).font(.system(size:12.5)).foregroundStyle(Color.dimLabel)
          .frame(width:Column.value,alignment:.trailing)
        Text(Display.size(size.exclusive)).font(.system(size:12.8,weight:.semibold))
          .frame(width:Column.value,alignment:.trailing)
        Symbol("chevron.right",10).foregroundStyle(Color.mutedLabel).frame(width:27,alignment:.trailing)
      }.monospacedDigit().padding(.leading,22).padding(.trailing,15).frame(height:tight ? 78:70)
        .contentShape(Rectangle()).background(hovering ? Color.wash:Color.clear)
        .overlay(alignment:.bottom){Hairline().padding(.leading,68).padding(.trailing,16)}
    }.buttonStyle(.plain).onHover{hovering=$0}
      .accessibilityLabel("\(t.label), \(group.members.count) items, \(Display.size(size.allocated)) allocated, \(Display.size(size.exclusive)) private. \(t.hint)")
      .accessibilityHint("Choose individual items to include in the prompt")
  }
}

struct FilterBar:View {
  @ObservedObject var model:LensModel
  var body:some View {
    HStack(spacing:13){
      if model.isSearching {
        Text("Results include nested folders. Their sizes overlap.")
          .font(.system(size:12.5)).foregroundStyle(Color.dimLabel)
      } else if let group=model.currentGroup {
        Button{model.choose(.review)}label:{
          HStack(spacing:5){Symbol("chevron.left",10);Text("Groups")}
        }.buttonStyle(.link)
        Divider().frame(height:16)
        Text(group.type.hint).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
      } else if let section=model.activeSection {
        Text(section.blurb).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
      }
      Spacer(minLength:0)
      if model.hasDevices {
        Button(model.deviceLabels.isEmpty ? "Identify devices":"Refresh names"){model.lookupDevices()}
          .controlSize(.small).disabled(model.lookingUpDevices)
          .help("Read names and runtime versions from local simulator metadata. Check live state in Xcode.")
      }
      Menu{
        Picker("Last file change",selection:Binding(get:{model.fileAge},set:model.setFileAge)){
          ForEach(FileAge.allCases){age in Text(age.label).tag(age)}
        }
      }label:{
        HStack(spacing:6){
          Symbol("calendar",13)
          Text(model.fileAge == .all ? "Last change":model.fileAge.label)
          Symbol("chevron.down",9)
        }.font(.system(size:12,weight:.medium)).foregroundStyle(model.fileAge == .all ? Color.dimLabel:Color.action)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Filter by the newest file modification at the time of the scan. Age alone doesn’t show whether a file is in use.")
    }.padding(.horizontal,20).padding(.vertical,12)
  }
}
