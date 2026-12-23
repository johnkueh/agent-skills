import AppKit
import SwiftUI

extension NSColor {
  static func tint(_ normal: UInt32, _ dark: UInt32) -> NSColor {
    func make(_ v:UInt32) -> NSColor {
      NSColor(srgbRed:CGFloat((v >> 16) & 255)/255,green:CGFloat((v >> 8) & 255)/255,blue:CGFloat(v & 255)/255,alpha:1)
    }
    let day=make(normal),night=make(dark)
    return NSColor(name:nil) {a in a.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? night:day}
  }
}

enum Palette {
  static let canvas = NSColor.tint(0xffffff,0x1c1e23)
  static let soft = NSColor.tint(0xf4f6f9,0x282b31)
  static let divider = NSColor.tint(0xe4e7eb,0x363940)
  static let primary = NSColor.tint(0x1c2230,0xf4f5f8)
  static let dim = NSColor.tint(0x586375,0xb3bac7)
  static let muted = NSColor.tint(0x69707c,0xa1aab9)
  static let accent = NSColor.tint(0x155ece,0x77b3ff)
  static let mint = NSColor.tint(0x007466,0x61d6ba)
  static let warn = NSColor.tint(0x9b5002,0xffba65)
  static let selection = NSColor.tint(0xe6f0ff,0x263e5d)
  static let tint = NSColor.tint(0xeaf1fb,0x29374a)

  static let wheel:[NSColor] = [
    .tint(0x3479ed,0x4184f8),.tint(0x0ca99b,0x14bcad),.tint(0x8961df,0x9d78f1),
    .tint(0xf09a37,0xffad4a),.tint(0xe66382,0xf37895),.tint(0x209ac9,0x35b3e4),
    .tint(0x56ae65,0x65c973),.tint(0x5f69d9,0x7785f5),.tint(0xe37753,0xf98e68),
    .tint(0x9c5cb6,0xbc74d4),.tint(0x4e999f,0x63b9bf),.tint(0x75839a,0x9eacc0)
  ]
  static func color(for r:Row)->NSColor {
    switch r.kind {
    case "dependencies": return wheel[2]
    case "repository","linked checkout":return wheel[0]
    case "cache review":return wheel[1]
    case "toolchain","simulator":return wheel[3]
    case "preserve":return wheel[11]
    case "large file":return wheel[5]
    case "build":return wheel[7]
    default:return .systemBlue
    }
  }
}

extension Color {
  static let page = Color(nsColor:Palette.canvas)
  static let layer = Color(nsColor:Palette.soft)
  static let rule = Color(nsColor:Palette.divider)
  static let ink = Color(nsColor:Palette.primary)
  static let dimLabel = Color(nsColor:Palette.dim)
  static let mutedLabel = Color(nsColor:Palette.muted)
  static let action = Color(nsColor:Palette.accent)
  static let good = Color(nsColor:Palette.mint)
  static let caution = Color(nsColor:Palette.warn)
  static let wash = Color(nsColor:Palette.tint)
}

struct Symbol:View {
  let name:String
  var size:CGFloat
  var weight:Font.Weight
  init(_ name:String,_ size:CGFloat=14,weight:Font.Weight = .medium){self.name=name;self.size=size;self.weight=weight}
  var body:some View {
    Image(systemName:name).font(.system(size:size,weight:weight)).accessibilityHidden(true)
  }
}

struct SideMaterial: NSViewRepresentable {
  func makeNSView(context:Context) -> NSVisualEffectView {
    let v=NSVisualEffectView()
    v.material = .sidebar
    v.blendingMode = .behindWindow
    v.state = .followsWindowActiveState
    return v
  }
  func updateNSView(_ nsView:NSVisualEffectView,context:Context) {}
}

struct WindowHandle: NSViewRepresentable {
  class DragRegion:NSView {
    override var mouseDownCanMoveWindow:Bool {true}
    override func mouseDown(with event:NSEvent) {
      if event.clickCount==2 {window?.performZoom(nil)}
      else {window?.performDrag(with:event)}
    }
  }
  func makeNSView(context:Context) -> DragRegion {DragRegion()}
  func updateNSView(_ nsView:DragRegion,context:Context){}
}

struct Hairline: View {
  var vertical=false
  @Environment(\.displayScale) var scale
  var body:some View {
    Rectangle().fill(Color.rule).frame(width:vertical ? max(1/scale,0.5):nil,height:vertical ? nil:max(1/scale,0.5))
  }
}

struct SubtleButton:ButtonStyle {
  var active=false
  @Environment(\.isEnabled) private var enabled
  @State private var hovering=false
  func makeBody(configuration:Configuration) -> some View {
    configuration.label
      .foregroundStyle(active ? Color.action:Color.ink)
      .contentShape(RoundedRectangle(cornerRadius:7))
      .background(RoundedRectangle(cornerRadius:7).fill(active ? Color.wash:Color.primary.opacity(configuration.isPressed ? 0.13 : hovering && enabled ? 0.065:0)))
      .opacity(enabled ? 1:0.33)
      .onHover{hovering=$0}
  }
}

struct IconAction:View {
  let icon:String
  let label:String
  var shortcut:String
  var active:Bool
  var action:()->Void
  init(_ icon:String,_ label:String,_ shortcut:String="",active:Bool=false,action:@escaping()->Void) {
    self.icon=icon;self.label=label;self.shortcut=shortcut;self.active=active;self.action=action
  }
  var body:some View {
    Button(action:action){Symbol(icon,14).frame(width:29,height:29)}
      .buttonStyle(SubtleButton(active:active)).help(label+(shortcut.isEmpty ? "":"  "+shortcut))
      .accessibilityLabel(label)
  }
}

struct StatusPill: View {
  var text:String
  var icon:String?
  var color:Color = .dimLabel
  var body:some View {
    HStack(spacing:4) {
      if let icon {Symbol(icon,10)}
      Text(text).lineLimit(1)
    }.font(.system(size:11,weight:.medium))
      .foregroundStyle(color)
      .padding(.horizontal,8).padding(.vertical,4)
      .background(Capsule().fill(color.opacity(0.095)))
      .accessibilityElement(children:.combine)
  }
}

struct EmptyState<Actions:View>:View {
  let icon:String
  let headline:String
  let message:String
  var actions:Actions
  init(_ icon:String,_ headline:String,_ message:String,@ViewBuilder actions:()->Actions) {
    self.icon=icon;self.headline=headline;self.message=message;self.actions=actions()
  }
  var body:some View {
    VStack(spacing:12){
      Symbol(icon,34,weight:.regular).foregroundStyle(Color.mutedLabel).padding(.bottom,2)
      Text(headline).font(.system(size:19,weight:.semibold)).foregroundStyle(Color.ink)
      Text(message).font(.system(size:13)).lineSpacing(3).foregroundStyle(Color.dimLabel)
        .frame(maxWidth:400).fixedSize(horizontal:false,vertical:true)
      actions.padding(.top,5)
    }.multilineTextAlignment(.center).padding(26).frame(maxWidth:.infinity,maxHeight:.infinity)
  }
}

extension EmptyState where Actions == EmptyView {
  init(_ icon:String,_ headline:String,_ message:String) {self.init(icon,headline,message){EmptyView()}}
}

struct ProgressStrip: View {
  @ObservedObject var model:LensModel
  let activity:Activity
  var body: some View {
    let reading=model.progress
    HStack(spacing:12) {
      ProgressView().controlSize(.small)
      VStack(alignment:.leading,spacing:3){
        Text(model.isCancelling ? "Stopping…" : activity.isScan ? "Scanning folders" : "Comparing contents with SHA-256").font(.system(size:12,weight:.semibold))
        Text(reading.path.isEmpty ? "Preparing…" : cleanLabel(shortPath(reading.path)))
          .font(.system(size:11)).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.dimLabel)
      }
      Spacer(minLength:12)
      Text("\(reading.files.formatted()) files · \(Display.size(reading.bytes)) · \(Display.elapsed(reading.elapsed))")
        .font(.system(size:12).monospacedDigit()).foregroundStyle(Color.dimLabel).lineLimit(1)
      Button("Stop",action:model.stop).disabled(model.isCancelling).controlSize(.regular)
    }
    .padding(.horizontal,19).frame(height:53)
    .background(Color.wash)
  }
}
