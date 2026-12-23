import SwiftUI
import AppKit

struct SheetTitle:View {
  let title:String
  let message:String
  let icon:String
  var body:some View {
    HStack(alignment:.center,spacing:14){
      Symbol(icon,23,weight:.medium).foregroundStyle(Color.action).frame(width:44,height:44)
        .background(RoundedRectangle(cornerRadius:12).fill(Color.wash))
      VStack(alignment:.leading,spacing:4) {
        Text(title).font(.system(size:20,weight:.semibold)).lineLimit(1).truncationMode(.middle)
        Text(message).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
      }
      Spacer(minLength:0)
    }.padding(.horizontal,22).padding(.vertical,19)
  }
}

struct PlainEditor: NSViewRepresentable {
  @Binding var text:String
  let editable:Bool
  var monospace=false
  var label:String
  func makeCoordinator()->Coordinator {Coordinator(self)}
  final class Coordinator:NSObject,NSTextViewDelegate {
    var owner:PlainEditor
    init(_ owner:PlainEditor){self.owner=owner}
    func textDidChange(_ notification:Notification){
      if let text=notification.object as? NSTextView,owner.editable {owner.text=text.string}
    }
  }
  func makeNSView(context:Context)->NSScrollView {
    let view=NSTextView.scrollableTextView()
    guard let textView=view.documentView as? NSTextView else {return view}
    textView.delegate=context.coordinator
    textView.isEditable=editable
    textView.isSelectable=true
    textView.isRichText=false
    textView.drawsBackground=false
    textView.backgroundColor = .clear
    textView.usesFindPanel=true
    textView.allowsUndo=editable
    textView.isAutomaticQuoteSubstitutionEnabled=false
    textView.isAutomaticDashSubstitutionEnabled=false
    textView.isAutomaticTextReplacementEnabled=false
    textView.isAutomaticSpellingCorrectionEnabled=false
    textView.isContinuousSpellCheckingEnabled=false
    textView.isAutomaticLinkDetectionEnabled=false
    textView.textContainerInset=NSSize(width:8,height:10)
    textView.setAccessibilityLabel(label)
    textView.font=monospace ? .monospacedSystemFont(ofSize:12,weight:.regular):.systemFont(ofSize:13)
    textView.textColor=Palette.primary
    let style=NSMutableParagraphStyle()
    style.lineSpacing=2
    textView.defaultParagraphStyle=style
    textView.string=text
    view.hasHorizontalScroller=false
    view.drawsBackground=false
    view.borderType = .noBorder
    view.autohidesScrollers=true
    return view
  }
  func updateNSView(_ view:NSScrollView,context:Context) {
    context.coordinator.owner=self
    guard let editor=view.documentView as? NSTextView,editor.string != text else {return}
    editor.string=text
    editor.scrollToBeginningOfDocument(nil)
  }
}

struct PromptSheet:View {
  @ObservedObject var model:LensModel
  @State private var mode=RequestMode.review
  @State private var include=true
  @State private var review=RequestMode.review.startingText
  @State private var cleanup=RequestMode.cleanup.startingText
  @State private var fullText=false
  @State private var copyProblem=false

  var custom:Binding<String> {mode == .review ? $review:$cleanup}
  var handoff:Handoff {Handoff(picks:model.basket.picks,mode:mode,instructions:custom.wrappedValue,includeMeasurements:include,activity:model.fileUse)}
  private func remove(_ item:Pick) {
    model.remove(item.id)
    if handoff.eligibleCount==0 {mode = .review}
    if !model.hasSelection {model.modal=nil}
  }
  func copy() {
    guard model.hasSelection,!model.checkingUse else {return}
    if Clipboard.write(handoff.prompt) {
      model.modal=nil
      model.toast("Prompt copied. Paste it into Codex or Claude Code.")
    } else {copyProblem=true;fullText=true}
  }
  var body:some View {
    let basket=model.basket
    VStack(spacing:0) {
      SheetTitle(title:"Agent prompt",message:"\(model.selectedTitle) · \(Display.size(basket.summary.exclusive)) private · \(Display.size(basket.summary.allocated)) allocated",icon:"doc.on.clipboard")
      Hairline()
      HStack(spacing:0){
        VStack(alignment:.leading,spacing:0){
          HStack{
            Text("Selected paths").font(.system(size:13,weight:.semibold))
            Spacer()
            if model.checkingUse {ProgressView().controlSize(.small)}
            else {
              let checked=basket.picks.allSatisfy{model.fileUse[$0.id] != nil}
              Button(checked ? "Check again":"Check activity"){model.checkUse(basket.picks.map(\.id))}
                .buttonStyle(.link).font(.system(size:12)).help(ActivityReader.caveat)
            }
          }.padding(.horizontal,17).padding(.top,18).padding(.bottom,12)
          ScrollView{
            LazyVStack(alignment:.leading,spacing:0) {
              ForEach(basket.picks){item in
                VStack(alignment:.leading,spacing:6) {
                  HStack(spacing:7){
                    Symbol(Display.symbol(item.row),14).foregroundStyle(Color(nsColor:Palette.color(for:item.row)))
                    Text(model.displayName(item.row)).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.semibold))
                    Spacer(minLength:0)
                    IconAction("minus.circle","Remove "+Display.label(item.row)+" from prompt"){remove(item)}
                  }
                  Text(cleanLabel(shortPath(item.id))).font(.system(size:11.5)).foregroundStyle(Color.dimLabel).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                    .help(cleanLabel(item.id))
                  HStack(spacing:6){
                    let canClean=mode == .cleanup && handoff.canRequestCleanup(item)
                    StatusPill(text:canClean ? "Verify for cleanup":"Review only",icon:canClean ? "checkmark.shield":"eye",color:canClean ? .caution:.dimLabel)
                    Spacer()
                    Text(Display.size(item.row.bytes.exclusive)).font(.system(size:12,weight:.medium)).monospacedDigit()
                  }
                  if let check=model.fileUse[item.id] {UseStatus(check:check)}
                }.padding(.horizontal,16).padding(.bottom,14).padding(.top,7)
                Hairline()
              }
            }
          }
          Text("Only checked paths go into the prompt. Nothing is sent automatically.").font(.system(size:11.5))
            .lineSpacing(2).foregroundStyle(Color.dimLabel).padding(16)
        }.frame(width:265).background(Color.layer)
        Hairline(vertical:true)
        VStack(alignment:.leading,spacing:12){
          HStack {
            Picker("Agent action",selection:$mode){
              Text("Review only").tag(RequestMode.review)
              Text("Clean up").tag(RequestMode.cleanup)
            }.pickerStyle(.segmented).labelsHidden().frame(width:221)
              .disabled(handoff.eligibleCount==0 || model.checkingUse)
            Spacer()
            Button(fullText ? "Edit request":"Preview prompt"){fullText.toggle()}.controlSize(.small)
          }
          if fullText {
            PlainEditor(text:.constant(handoff.prompt),editable:false,monospace:true,label:"Prompt preview")
              .background(RoundedRectangle(cornerRadius:10).fill(Color.layer))
              .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.rule))
          } else {
            Text(handoff.eligibleCount==0 ? "These items need individual review. The prompt asks for advice without making changes." : mode == .review ? "Ask your agent for a cleanup plan. It must wait for your decision before changing files." : "The agent may remove \(handoff.eligibleCount) \(handoff.eligibleCount==1 ? "item":"items") after verifying they are idle and can be rebuilt. Other paths are for review only.")
              .lineSpacing(2).foregroundStyle(mode == .cleanup ? Color.caution:Color.dimLabel)
              .font(.system(size:12.5)).fixedSize(horizontal:false,vertical:true)
            HStack{
              Text("Your request").font(.system(size:13,weight:.semibold))
              Spacer()
              if custom.wrappedValue != mode.startingText {
                Button("Reset"){custom.wrappedValue=mode.startingText}.buttonStyle(.link).font(.system(size:12))
              }
            }.padding(.top,4)
            PlainEditor(text:custom,editable:true,label:"Your request")
              .frame(minHeight:130)
              .background(RoundedRectangle(cornerRadius:10).fill(Color.layer))
              .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.rule))
            Text("DiskLens adds your selection, the scan date and safeguards to the request.").font(.system(size:11.5)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
          }
          Toggle("Include sizes and modification times",isOn:$include).toggleStyle(.checkbox)
          if copyProblem {
            Text("Couldn’t copy. Select the prompt text and press Command-C.").font(.footnote).foregroundStyle(Color.caution)
          }
        }.padding(20)
      }
      Hairline()
      HStack{
        Text("Paste into Codex or Claude Code").font(.system(size:12)).foregroundStyle(Color.dimLabel)
        Spacer()
        Button("Cancel"){model.modal=nil}.keyboardShortcut(.cancelAction)
        Button("Copy prompt",action:copy)
          .buttonStyle(.borderedProminent).keyboardShortcut(.return,modifiers:[.command])
          .disabled(!model.hasSelection || model.checkingUse)
      }.controlSize(.large).padding(.horizontal,20).frame(height:64)
    }
    .frame(width:778,height:560).background(Color.page).foregroundStyle(Color.ink)
    .onChange(of:handoff.eligibleCount){_,n in if n==0 {mode = .review}}
  }
}

struct UseStatus:View {
  let check:FileUse
  var body:some View {
    HStack(spacing:5){
      Symbol(check.requiresReview ? "exclamationmark.circle":"clock",11)
      Text(check.title).font(.system(size:11.5,weight:.medium)).lineLimit(1).truncationMode(.tail)
    }.foregroundStyle(check.requiresReview ? Color.caution:Color.dimLabel)
    .help(check.checkedAt+" · "+check.title+"\n"+ActivityReader.caveat)
  }
}

struct DetailLine:View {
  var label:String
  var value:String
  var help:String=""
  var body:some View {
    HStack(alignment:.firstTextBaseline){
      Text(label).foregroundStyle(Color.dimLabel)
      Spacer()
      Text(value).fontWeight(.medium).monospacedDigit().textSelection(.enabled).multilineTextAlignment(.trailing)
    }.font(.system(size:13)).help(help.isEmpty ? label:help)
  }
}

struct DetailsSheet:View {
  @ObservedObject var model:LensModel
  let row:Row
  var checked:Bool {model.basket.paths.contains(row.path)}
  var body:some View {
    let bytes=row.bytes
    let guidance=row.guidance
    let guidanceColor:Color=guidance.level == .generated ? .good:guidance.level == .protected ? .caution:.action
    VStack(spacing:0) {
      SheetTitle(title:model.deviceLabels[row.path] ?? Display.label(row),message:cleanLabel(row.path),icon:Display.symbol(row))
      Hairline()
      VStack(alignment:.leading,spacing:12) {
        HStack{
          StatusPill(text:guidance.level.rawValue,icon:guidance.level.symbol,color:guidanceColor)
          Spacer()
          Text(row.kind.capitalized).font(.system(size:12)).foregroundStyle(Color.dimLabel)
        }
        Text(guidance.message).font(.system(size:13)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
        VStack(alignment:.leading,spacing:10) {
          HStack(alignment:.firstTextBaseline) {
            Text(Display.size(bytes.exclusive)).font(.system(size:23,weight:.semibold,design:.rounded))
            Text("private").font(.system(size:13)).foregroundStyle(Color.dimLabel)
            Spacer()
            Text(Display.size(bytes.allocated)+" allocated").font(.system(size:13)).foregroundStyle(Color.dimLabel)
          }
          GeometryReader{geo in
            let width=bytes.allocated>0 ? min(1,Double(bytes.exclusive ?? 0)/Double(bytes.allocated)):0
            Capsule().fill(Color.primary.opacity(0.12)).overlay(alignment:.leading){
              Capsule().fill(Color.action).frame(width:width*geo.size.width)
            }
          }.frame(height:7)
          Text("Private size excludes shared blocks and hard links. Space released can differ.").font(.system(size:11.5)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
        }.padding(14).background(RoundedRectangle(cornerRadius:12).fill(Color.layer))
        DetailLine(label:"Logical size",value:Display.size(bytes.logical),help:"Bytes reported by the files themselves.")
        DetailLine(label:"Files counted",value:bytes.files.formatted())
        if bytes.hardLinks>0 {DetailLine(label:"Hard links observed",value:bytes.hardLinks.formatted())}
        if bytes.newest>0 {DetailLine(label:"Most recent file change",value:Display.time(Date(timeIntervalSince1970:Double(bytes.newest))))}
        if bytes.omitted>0 {DetailLine(label:"Coverage",value:"\(bytes.omitted.formatted()) omissions")}
        HStack {
          if let checked=model.fileUse[row.path] {
            UseStatus(check:checked)
            if let timestamp=ISO8601DateFormatter().date(from:checked.checkedAt){
              Text(timestamp.formatted(date:.omitted,time:.shortened)).font(.system(size:11.5)).foregroundStyle(Color.dimLabel)
            }
          } else {Text("Open files").font(.system(size:13)).foregroundStyle(Color.dimLabel)}
          Spacer()
          if model.checkingUse {ProgressView().controlSize(.small)}
          Button(model.fileUse[row.path]==nil ? "Check activity":"Check again"){model.checkUse([row.path])}
            .disabled(model.checkingUse).controlSize(.small).help(ActivityReader.caveat)
        }
        if model.fileUse[row.path] != nil {
          Text(ActivityReader.caveat).font(.system(size:11.5)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
        }
        HStack{
          Button("Reveal in Finder"){model.reveal(row)}
          Button("Copy path"){model.copyPath(row)}
          Spacer()
          if row.isDirectory {
            Button("Scan folder…"){
              model.modal=nil
              DispatchQueue.main.async {model.requestFolder(row.path)}
            }.disabled(model.activity != nil)
          }
        }.controlSize(.regular)
      }.padding(20)
      Hairline()
      HStack{
        Spacer()
        Button("Done"){model.modal=nil}.keyboardShortcut(.cancelAction)
        Button(checked ? "Remove from selection":"Select for prompt"){
          model.modal=nil
          DispatchQueue.main.async {model.toggle(row)}
        }.buttonStyle(.borderedProminent).disabled({if case .covered=model.basket.state(row.path) {return true};return false}())
      }.controlSize(.large).frame(height:60).padding(.horizontal,20)
    }.frame(width:532).background(Color.page).foregroundStyle(Color.ink)
  }
}

struct CoverageSheet:View {
  @ObservedObject var model:LensModel
  @State private var page=0
  @State private var more=[Location]()
  @State private var query=""
  func explanation(_ scan:Snapshot)->String {
    switch page {
    case 1:return "Some data could not be measured. macOS protects certain folders. Offline files and other volumes are skipped. Up to 300 paths are shown."
    case 2:return "Inspect an additional folder separately. Your saved scan and selection stay intact. Some locations overlap the Mac scan or need access from macOS."
    default:
      let text=scan.elapsedSeconds.map{"Scan time "+Display.elapsed($0)+" · "} ?? ""
      return text+"Items below "+Display.size(scan.minimumBytes)+" count towards their parent folders. Some developer folders are listed separately down to 1 MB."
    }
  }
  func inspect(_ location:String) {
    model.modal=nil
    DispatchQueue.main.async {model.requestFolder(location)}
  }
  var body:some View {
    VStack(spacing:0){
      if let idx=model.index {
        let scan=idx.snapshot
        SheetTitle(title:"Scan details",message:(scan.timestamp.map(Display.time) ?? scan.date)+" · \(idx.summary.files.formatted()) files · \(scan.rows.count.formatted()) indexed paths",icon:"internaldrive")
        Hairline()
        VStack(alignment:.leading,spacing:12){
          Picker("Coverage",selection:$page) {
            Text("Locations (\(scan.roots.count))").tag(0)
            Text("Skipped (\(scan.skippedCount ?? scan.skipped.count))").tag(1)
            Text("Other folders").tag(2)
          }.pickerStyle(.segmented).labelsHidden()
            .onChange(of:page){_,p in
              query=""
              if p==2 && more.isEmpty {more=Location.unmeasured(scan.roots)}
            }
          Text(explanation(scan))
            .font(.system(size:12)).foregroundStyle(Color.dimLabel).fixedSize(horizontal:false,vertical:true)
          if scan.timedOut==true {Text("The time limit was reached. Scan smaller folders separately.").foregroundStyle(Color.caution)}
          if page != 2 {TextField("Filter paths",text:$query).textFieldStyle(.roundedBorder)}
          ScrollView{
            LazyVStack(spacing:0) {
              if page==2 {
                ForEach(more){entry in
                  HStack(spacing:12){
                    Symbol("folder",15).foregroundStyle(Color.action)
                    VStack(alignment:.leading,spacing:3){
                      Text(entry.name).font(.system(size:13,weight:.medium))
                      Text(entry.note).font(.system(size:12)).foregroundStyle(Color.dimLabel)
                    }.help(cleanLabel(entry.path))
                    Spacer()
                    Button("Scan"){inspect(entry.path)}.disabled(model.activity != nil).accessibilityLabel("Scan "+entry.name)
                  }.frame(height:55)
                  Hairline()
                }
              } else {
              let missing=page==1
              let paths=(missing ? scan.skipped:scan.roots).filter{query.isEmpty || shortPath($0).localizedCaseInsensitiveContains(query) || $0.localizedCaseInsensitiveContains(query)}
              ForEach(paths,id:\.self){p in
                let measured=idx.current[p]
                let failed=missing || measured==nil || (measured?.bytes.omitted ?? 0)>0
                HStack(spacing:9){
                  Symbol(failed ? "exclamationmark.circle":"folder",13).foregroundStyle(failed ? Color.caution:Color.dimLabel)
                  Text(cleanLabel(shortPath(p))).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(cleanLabel(p))
                  Spacer()
                  Text(missing ? scan.skippedReasons?[p] ?? "Skipped":measured.map{Display.size($0.bytes.allocated)} ?? "Unavailable")
                    .font(.system(size:12)).foregroundStyle(Color.dimLabel).lineLimit(1).fixedSize()
                }.font(.system(size:12.5)).frame(height:31)
                Hairline()
              }
              if paths.isEmpty {Text(query.isEmpty ? "No paths were skipped.":"No matching paths.").padding()}
              }
            }.padding(.horizontal,8)
          }.id(page)
        }.padding(20)
      }
      Hairline()
      HStack{
        Button("How sizes work"){model.modal = .guide}.buttonStyle(.link)
        Spacer()
        Button("Scan a folder…"){
          model.modal=nil
          DispatchQueue.main.async {model.pickFolder()}
        }.disabled(model.activity != nil)
        Button("Done"){model.modal=nil}.keyboardShortcut(.defaultAction)
      }.controlSize(.large).padding(.horizontal,20).frame(height:58)
    }.frame(width:650,height:555).foregroundStyle(Color.ink).background(Color.page)
  }
}

struct GuideSheet:View {
  @ObservedObject var model:LensModel
  var body:some View {
    VStack(alignment:.leading,spacing:0){
      SheetTitle(title:"Using DiskLens",message:"A read-only view of storage on your Mac.",icon:"chart.pie")
      Hairline()
      VStack(alignment:.leading,spacing:18) {
        section("internaldrive","Scan locations","Scan this Mac checks Projects, Downloads, app and agent data, developer tools and caches. It skips other volumes. Choose Scan a folder to inspect any accessible location separately.")
        section("circle.hexagongrid","Private and allocated size","A copied file can share storage with the original. Allocated size counts each copy. Private size leaves out shared blocks and hard links. Neither predicts exactly how much space deletion would free.")
        section("cursorarrow.click","Explore the map","The inner ring shows the current level. Click a segment to explore it, or double-click a row. Click the centre to go up. Right-click an item for details and Finder.")
        section("checkmark.square","Select and copy","Check items, review your prompt and copy it into your agent. The default request is read-only. No paths leave the app automatically.")
        section("lock","Local storage","DiskLens keeps two Mac scans on this device. Folder scans stay in memory. It reads file contents only to verify matches or identify simulators when you ask.")
      }.padding(22)
      Hairline()
      HStack{
        Button("View scan details"){model.modal = .coverage}.buttonStyle(.link).disabled(model.index==nil)
        Spacer()
        Button("Done"){model.modal=nil}.keyboardShortcut(.defaultAction)
      }.controlSize(.large).padding(.horizontal,20).frame(height:58)
    }.frame(width:550).background(Color.page).foregroundStyle(Color.ink)
  }
  private func section(_ symbol:String,_ title:String,_ message:String)->some View {
    HStack(alignment:.top,spacing:12){
      Symbol(symbol,16).frame(width:24,height:20).foregroundStyle(Color.action)
      VStack(alignment:.leading,spacing:3){
        Text(title).font(.system(size:13.5,weight:.semibold))
        Text(message).font(.system(size:12.5)).foregroundStyle(Color.dimLabel).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
      }
    }
  }
}

struct SimilarFolders:View {
  @ObservedObject var model:LensModel
  @State private var shown=25
  var body:some View {
    if model.compareGroups.isEmpty {
      EmptyState("square.on.square","No similar folders found","DiskLens looks for separate folders with the same file count and logical size."){}
    } else {
      VStack(alignment:.leading,spacing:0){
        Text(LensSection.matches.blurb).font(.system(size:12.5)).foregroundStyle(Color.dimLabel)
          .padding(.horizontal,20).padding(.vertical,12)
        Hairline()
        ScrollView {
          LazyVStack(alignment:.leading,spacing:26){
            ForEach(model.compareGroups.prefix(shown)){group in
              MatchBlock(model:model,group:group)
            }
            if shown<model.compareGroups.count {
              Button("Show more groups"){shown+=25}.frame(maxWidth:.infinity)
            }
          }.padding(20)
        }
      }
    }
  }
}
struct MatchBlock:View {
  @ObservedObject var model:LensModel
  let group:MatchGroup
  @State private var expanded=false
  var body:some View {
    let checking=model.activity == .verifying(group.id)
    let result=model.checks[group.id]
    VStack(alignment:.leading,spacing:6){
      HStack(spacing:10){
        Text(group.title).font(.system(size:15,weight:.semibold)).lineLimit(1).truncationMode(.middle)
        Text("\(group.members.count) folders · \(Display.size(group.members[0].bytes.logical)) each")
          .font(.system(size:12)).foregroundStyle(Color.dimLabel).lineLimit(1)
        Spacer()
        if let result {
          StatusPill(text:result.matching ? "Content matches":"Different files",icon:result.matching ? "checkmark.circle":"exclamationmark.circle",color:result.matching ? .good:.caution)
        }
        Button(checking ? "Stop": result == nil ? "Verify contents":"Verify again"){
          if checking {model.stop()} else {model.verify(group)}
        }.disabled(model.activity != nil && !checking).help("Read and compare regular nonempty files using SHA-256")
      }.padding(.bottom,3)
      if let message=model.checkError[group.id] {Text(message).font(.system(size:12)).foregroundStyle(Color.caution)}
      if let result,result.matching {
        Text("SHA-256 matched \(result.filesPerCopy.formatted()) nonempty files per folder. Empty files, names and links were excluded.")
          .font(.system(size:12)).foregroundStyle(Color.dimLabel)
      }
      VStack(spacing:0){
        ForEach(group.members.prefix(expanded ? group.members.count:6)){r in
          HStack(spacing:12){
            Toggle("",isOn:Binding(get:{model.basket.paths.contains(r.path)},set:{_ in model.toggle(r)}))
              .labelsHidden().toggleStyle(.checkbox).accessibilityLabel("Select "+cleanLabel(shortPath(r.path)))
            Symbol("folder.fill",15).foregroundStyle(Color.action)
            Button{model.open(r)}label:{
              Text(cleanLabel(shortPath(r.path))).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(cleanLabel(r.path))
            Text(Display.size(r.bytes.exclusive)+" private").font(.system(size:12)).foregroundStyle(Color.dimLabel).monospacedDigit()
            IconAction("info.circle","Show details"){model.inspect(r)}
          }.font(.system(size:13)).padding(.horizontal,12).frame(height:38)
          if r != group.members.last {Hairline()}
        }
        if group.members.count>6 {Button(expanded ? "Show fewer":"Show all \(group.members.count) folders"){expanded.toggle()}.buttonStyle(.link).padding(8)}
      }.background(RoundedRectangle(cornerRadius:10).fill(Color.layer))
    }
  }
}
