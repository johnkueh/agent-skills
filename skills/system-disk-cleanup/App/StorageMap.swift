import SwiftUI

struct RingSlice:Identifiable,Equatable {
  let item:Row?
  let root:String?
  let slot:Int
  let ring:Int
  let start:Double
  let end:Double
  let shade:Int
  let remainder:Bool
  var part:UInt64?
  var folded=0
  var firstHidden:String?
  var isGroup:Bool {part != nil}
  var id:String { "\(ring):\(start)" }
}

struct RingPlan {
  let value:UInt64
  let slices:[RingSlice]
  let colors:[String:Int]
  let roots:[Row]
  static let edges:[Double]=[0.435,0.675,0.855,1]
  init(source:[Row],index:LibraryIndex,measure:Measure,overall:Bytes) {
    let rows=sortedRows(source,by:measure == .allocated ? .allocation : .privateSize,descending:true)
    roots=rows
    let sum=rows.reduce(0 as UInt64){$0 &+ measure.value($1)}
    let sample=measure == .allocated ? overall.allocated:overall.privateBytes
    let total=max(sample,sum)
    value=total
    var output=[RingSlice]()
    var colorIndex=[String:Int]()
    for (i,row) in rows.enumerated() {colorIndex[row.path]=min(i,11)}
    if total>0 {
      func group(_ items:[Row],_ scale:UInt64,_ lo:Double,_ hi:Double,_ ring:Int,_ root:String?,_ color:Int,_ parent:Row?){
        guard scale>0,hi>lo else {return}
        let cutoff=[0.008,0.004,0.003][ring]
        var pos=lo
        var shown=0
        var rest=scale
        for (order,item) in items.enumerated(){
          let v=measure.value(item)
          let frac=(hi-lo)*Double(v)/Double(scale)
          if frac<cutoff || (ring==0 && order>=11) {break}
          let to=min(hi,pos+frac)
          guard to>pos else {break}
          let pick=root ?? item.path
          let hue=ring==0 ? order : color
          output.append(RingSlice(item:item,root:pick,slot:hue,ring:ring,start:pos,end:to,shade:order%4,remainder:false))
          if ring<2 {
            let children=index.children[item.path] ?? []
            let nested=sortedRows(children,by:measure == .allocated ? .allocation:.privateSize,descending:true)
            if !children.isEmpty {group(nested,v,pos,to,ring+1,pick,hue,item)}
            else {
              for depth in (ring+1)...2 {
                output.append(RingSlice(item:item,root:pick,slot:hue,ring:depth,start:pos,end:to,shade:order%4,remainder:true))
              }
            }
          }
          pos=to
          rest -= min(rest,v)
          shown += 1
        }
        if hi-pos>cutoff*0.4 {
          let hidden=items.dropFirst(shown)
          for depth in ring...2 {
            output.append(RingSlice(item:parent,root:root,slot:ring==0 ? 11:color,ring:depth,start:pos,end:hi,shade:3,remainder:true,part:rest,folded:hidden.count,firstHidden:hidden.first?.path))
          }
        }
      }
      group(rows,total,0,1,0,nil,11,nil)
    }
    colors=colorIndex
    slices=output
  }

  func hit(unitRadius:Double,turn:Double)->RingSlice? {
    guard let idx=(0..<3).first(where:{Self.edges[$0] <= unitRadius && unitRadius<Self.edges[$0+1]}) else {return nil}
    return slices.first{$0.ring==idx && $0.start<=turn && turn<$0.end}
  }
}

private func sector(_ slice:RingSlice, radius r:Double, center c:CGPoint)->Path {
  let tau=Double.pi*2
  let offset=Double.pi/2
  let inner=r*RingPlan.edges[slice.ring]+1.1,outer=r*RingPlan.edges[slice.ring+1]-1.1
  let start=slice.start*tau-offset,end=slice.end*tau-offset
  let gap=min((end-start)*inner*0.17,slice.ring==0 ? 1.45:0.94)
  let round=min(2.8,(outer-inner)*0.1,max(0,((end-start)*inner-2*gap)*0.18))
  func point(_ a:Double,_ radius:Double)->CGPoint {CGPoint(x:c.x+cos(a)*radius,y:c.y+sin(a)*radius)}
  var p=Path()
  p.move(to:point(start+(gap+round)/outer,outer))
  p.addArc(center:c,radius:outer,startAngle:.radians(start+(gap+round)/outer),endAngle:.radians(end-(gap+round)/outer),clockwise:false)
  p.addQuadCurve(to:point(end-gap/outer,outer-round),control:point(end-gap/outer,outer))
  p.addLine(to:point(end-gap/inner,inner+round))
  p.addQuadCurve(to:point(end-(gap+round)/inner,inner),control:point(end-gap/inner,inner))
  p.addArc(center:c,radius:inner,startAngle:.radians(end-(gap+round)/inner),endAngle:.radians(start+(gap+round)/inner),clockwise:true)
  p.addQuadCurve(to:point(start+gap/inner,inner+round),control:point(start+gap/inner,inner))
  p.addLine(to:point(start+gap/outer,outer-round))
  p.addQuadCurve(to:point(start+(gap+round)/outer,outer),control:point(start+gap/outer,outer))
  p.closeSubpath()
  return p
}

struct MapDial:View {
  let plan:RingPlan
  let measure:Measure
  let overall:Bytes
  let active:Row?
  let activeRoot:String?
  let pointed:RingSlice?
  let levelUp:Bool
  let hover:(RingSlice?)->Void
  let open:(Row)->Void
  let highlight:(String)->Void
  let up:()->Void
  @Environment(\.colorScheme) var appearance
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var overCenter=false

  func focus(_ location:CGPoint,side:CGFloat) -> (center:Bool,slice:RingSlice?) {
    let dx=location.x-side/2,dy=location.y-side/2
    let radius=hypot(dx,dy)/(side/2)
    var turn=(atan2(dy,dx)+Double.pi/2)/(2*Double.pi)
    if turn<0 {turn+=1}
    return (radius < RingPlan.edges[0],plan.hit(unitRadius:radius,turn:turn))
  }

  var body:some View {
    GeometryReader {geo in
      let side=min(geo.size.width,geo.size.height)
      let chosen=pointed?.part ?? active.flatMap{measure.optional($0)}
      let unknown=chosen==nil && active != nil
      let rest=pointed?.isGroup == true
      let size=Display.parts(chosen ?? plan.value,precision:chosen==nil ? 1:nil)
      ZStack {
        Canvas {ctx,size in
          let center=CGPoint(x:side/2,y:side/2)
          let radius=side/2
          guard plan.value>0 else {
            for i in 0..<3 {
              let r=RingPlan.edges[i]
              let w=RingPlan.edges[i+1]-r
              let outer=(r+w/2)*radius
              ctx.stroke(Path(ellipseIn:CGRect(x:center.x-outer,y:center.y-outer,width:2*outer,height:2*outer)),with:.color(Color.secondary.opacity(0.15)),lineWidth:max(1,radius*w-2))
            }
            return
          }
          for slice in plan.slices {
            let base=Color(nsColor:Palette.wheel[slice.slot])
            let isDim=pointed?.isGroup == true && pointed?.root==nil ? slice.root != nil : activeRoot != nil && slice.root != activeRoot
            let variant:Double = [0,0.135,0.05,0.205][slice.shade]
            let opacity:Double
            if slice.ring==0 {opacity=slice.remainder ? 0.72:1}
            else if slice.remainder {opacity=slice.ring==1 ? 0.43:0.24}
            else {opacity=(slice.ring==1 ? 0.9:0.68)-variant}
            let d=sector(slice,radius:radius,center:center)
            ctx.fill(d,with:.color(base.opacity(opacity*(isDim ? 0.35:1))))
            if (rest && pointed?.id==slice.id) || (!rest && active != nil && active?.path==slice.item?.path && !slice.remainder) {
              ctx.stroke(d,with:.color(Color.ink.opacity(0.23)),lineWidth:1.25)
            }
          }
        }
        .frame(width:side,height:side)
        .accessibilityHidden(true)
        VStack(spacing:3) {
          if levelUp && overCenter {
            Symbol("arrow.up",21)
            Text("Go up").font(.callout.weight(.medium))
          } else {
            Text(rest ? "Smaller items":active.map{Display.label($0)} ?? (measure==Measure.exclusive ? "Private size":"Allocated"))
              .lineLimit(1).truncationMode(.middle).font(.system(size:max(11,side*0.034),weight:.medium))
              .foregroundStyle(Color.dimLabel)
            HStack(alignment:.firstTextBaseline,spacing:3){
              Text(unknown ? "Unknown":size.0).font(.system(size:max(21,side*0.084),weight:.semibold,design:.rounded))
                .tracking(-0.9).monospacedDigit()
              if !unknown {Text(size.1).font(.system(size:max(11,side*0.035),weight:.semibold))}
            }.lineLimit(1).minimumScaleFactor(0.6)
            if let chosen,plan.value>0 {
              Text((Double(chosen)/Double(plan.value)).formatted(.percent.precision(.fractionLength(1)))+" of view")
                .font(.system(size:max(10,side*0.028),weight:.medium)).monospacedDigit().foregroundStyle(Color.dimLabel)
            } else {
              Text((active?.bytes.files ?? overall.files).formatted(.number.notation(.compactName))+" files")
                .font(.system(size:max(10,side*0.029))).foregroundStyle(Color.dimLabel)
            }
          }
        }
        .frame(width:side*0.367)
        .foregroundStyle(Color.ink)
        .allowsHitTesting(false)
      }
      .frame(width:side,height:side)
      .contentShape(Circle())
      .onContinuousHover{state in
        if case .active(let p)=state {
          let hit=focus(p,side:side)
          overCenter=hit.center
          hover(hit.slice)
        } else {overCenter=false;hover(nil)}
      }
      .onTapGesture(coordinateSpace:.local){p in
        let result=focus(p,side:side)
        if result.center && levelUp {up()}
        else if let row=result.slice?.item {open(row)}
        else if let path=result.slice?.firstHidden {highlight(path)}
      }
      .accessibilityElement(children:.ignore)
      .accessibilityLabel("Storage map. \(Display.size(plan.value)) \(measure.rawValue.lowercased()). Explore the adjacent list for details.")
      .frame(width:geo.size.width,height:geo.size.height)
    }.aspectRatio(1,contentMode:.fit)
  }
}

struct StorageMap:View {
  @ObservedObject var model:LensModel
  let plan:RingPlan
  let total:Bytes
  @Binding var pointed:RingSlice?
  let tablePath:String?
  @State private var help=false
  @Environment(\.accessibilityReduceMotion) var reduce
  var activePath:String? {pointed != nil ? pointed?.root : tablePath ?? model.focused}
  var active:Row? {pointed?.item ?? activePath.flatMap{model.index?.current[$0]}}
  var body:some View {
    VStack(spacing:0) {
      HStack(spacing:6) {
        Picker("Map size",selection:Binding(get:{model.measure},set:{model.setMeasure($0)})){
          Text("Private").tag(Measure.exclusive).disabled(total.exclusive==nil)
          Text("Allocated").tag(Measure.allocated)
        }.labelsHidden().pickerStyle(.segmented).frame(width:176)
        Button{help.toggle()}label:{Symbol("questionmark.circle",14).foregroundStyle(Color.dimLabel).frame(width:23,height:24)}
          .buttonStyle(.plain).accessibilityLabel("How sizes are calculated").help("How sizes are calculated")
          .popover(isPresented:$help,arrowEdge:.bottom){SizeGuide().frame(width:306)}
      }.padding(.vertical,12)
      Spacer(minLength:8)
      MapDial(plan:plan,measure:model.measure,overall:total,active:active,activeRoot:activePath,pointed:pointed,levelUp:model.place.folder != nil,hover:{slice in
        if pointed?.id != slice?.id {pointed=slice}
      },open:model.open,highlight:model.highlight,up:model.up)
        .frame(maxWidth:520,maxHeight:520)
        .id(model.place)
        .transition(.opacity.combined(with:reduce ? .identity : .scale(scale:0.985)))
      Spacer(minLength:12)
      VStack(spacing:9) {
        if let slice=pointed,let size=slice.part {
          let name=slice.item.map{Display.label($0)} ?? model.currentFolder.map{Display.label($0)}
          Text(name.map{"Smaller items in "+$0} ?? "Other locations")
            .font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
          Text(Display.size(size)+" "+model.measure.rawValue.lowercased()+" · "+(slice.folded==0 ? "Below the scan threshold":"\(slice.folded) more in the list"))
            .font(.system(size:12)).foregroundStyle(Color.dimLabel).monospacedDigit()
        } else if let active {
          Text(cleanLabel(shortPath(active.path))).font(.system(size:13,weight:.medium))
            .lineLimit(1).truncationMode(.middle)
            .foregroundStyle(Color.ink)
          Text("\(Display.size(active.bytes.allocated)) allocated · \(Display.size(active.bytes.exclusive)) private")
            .font(.system(size:12)).foregroundStyle(Color.dimLabel).monospacedDigit()
        } else {
          Text(model.place.folder == nil && model.customFolder==nil ? "Across scanned locations":"In this folder")
            .font(.system(size:13,weight:.medium))
          Text("\(Display.size(total.allocated)) allocated · \(Display.size(total.exclusive)) private")
            .font(.system(size:12)).foregroundStyle(Color.dimLabel).monospacedDigit()
        }
      }.frame(height:48)
      Text(dialHint)
        .font(.system(size:11.5)).foregroundStyle(Color.mutedLabel).padding(.top,8).padding(.bottom,22)
    }
    .padding(.horizontal,20)
    .animation(reduce ? nil:.easeInOut(duration:0.18),value:model.place)
  }
  var dialHint:String {
    if let slice=pointed,slice.isGroup {
      if slice.item != nil {return "Click to explore the parent folder"}
      if slice.firstHidden != nil {return "Click to see the smaller items in the list"}
      return "Scan this folder separately for more detail"
    }
    if total.exclusive==nil {return "Private size is unavailable for some files"}
    return model.place.folder == nil ? "Choose a segment to explore":"Choose the centre to go up"
  }
}

struct SizeGuide:View {
  var body:some View {
    VStack(alignment:.leading,spacing:12) {
      Text("Reading the map").font(.headline)
      Text("Each ring goes one level deeper. The list shows the innermost ring. Pale sections include smaller items and parts without a breakdown.")
      Text("Allocated").fontWeight(.semibold)
      Text("Space reported for a path. APFS can share blocks between copies.")
      Text("Private").fontWeight(.semibold)
      Text("Storage exclusive to individual files. DiskLens leaves hard links out. Removing a folder may free a different amount.")
    }.font(.system(size:13)).lineSpacing(2).padding(18).fixedSize(horizontal:false,vertical:true)
  }
}
