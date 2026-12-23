import AppKit
import CoreGraphics
import Foundation

let rgb=CGColorSpace(name:CGColorSpace.sRGB)!

func color(_ value:UInt32,_ alpha:CGFloat=1)->CGColor {
  CGColor(colorSpace:rgb,components:[CGFloat(value>>16&255)/255,CGFloat(value>>8&255)/255,CGFloat(value&255)/255,alpha])!
}
func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x,y:y)}
func surface(_ px:Int)->CGContext {
  CGContext(data:nil,width:px,height:px,bitsPerComponent:8,bytesPerRow:px*4,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
}

struct Icon {
  let c:CGContext
  let px:Int
  var tiny:Bool {px<=32}
  var small:Bool {px<96}
  let center=point(464,458)
  func fill(_ path:CGPath,_ shade:CGColor) {
    c.setFillColor(shade)
    c.addPath(path)
    c.fillPath()
  }
  func stroke(_ path:CGPath,_ shade:CGColor,_ width:CGFloat) {
    c.setLineWidth(width)
    c.setStrokeColor(shade)
    c.addPath(path)
    c.strokePath()
  }
  func clip(_ path:CGPath,_ block:()->Void) {
    c.saveGState()
    c.addPath(path)
    c.clip()
    block()
    c.restoreGState()
  }
  func ramp(_ tones:[CGColor],_ stops:[CGFloat]?=nil)->CGGradient {
    CGGradient(colorsSpace:rgb,colors:tones as CFArray,locations:stops)!
  }
  func gradient(_ path:CGPath,_ tones:[CGColor],_ a:CGPoint,_ b:CGPoint,stops:[CGFloat]?=nil) {
    clip(path) {
      c.drawLinearGradient(ramp(tones,stops),start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
  }
  func glow(_ path:CGPath,_ tones:[CGColor],_ p:CGPoint,_ radius:CGFloat) {
    clip(path) {
      c.drawRadialGradient(ramp(tones),startCenter:p,startRadius:0,endCenter:p,endRadius:radius,options:.drawsAfterEndLocation)
    }
  }
  func disk(_ radius:CGFloat)->CGPath {
    CGPath(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2),transform:nil)
  }
  func shadow(_ path:CGPath,_ y:CGFloat,_ blur:CGFloat,_ tone:CGColor) {
    c.saveGState()
    let scale=CGFloat(c.width)/1024
    c.setShadow(offset:CGSize(width:0,height:-y*scale),blur:blur*scale,color:tone)
    fill(path,tone)
    c.restoreGState()
  }
  func square(_ n:CGFloat)->CGPath {
    let m=1024-n,d=m-n
    let shoulder=d*0.34,near=d*0.212,far=d*0.12,k=d*0.061
    let p=CGMutablePath()
    p.move(to:point(n+shoulder,n))
    p.addLine(to:point(m-shoulder,n))
    p.addCurve(to:point(m-k,n+k),control1:point(m-near,n),control2:point(m-far,n))
    p.addCurve(to:point(m,n+shoulder),control1:point(m,n+far),control2:point(m,n+near))
    p.addLine(to:point(m,m-shoulder))
    p.addCurve(to:point(m-k,m-k),control1:point(m,m-near),control2:point(m,m-far))
    p.addCurve(to:point(m-shoulder,m),control1:point(m-far,m),control2:point(m-near,m))
    p.addLine(to:point(n+shoulder,m))
    p.addCurve(to:point(n+k,m-k),control1:point(n+near,m),control2:point(n+far,m))
    p.addCurve(to:point(n,m-shoulder),control1:point(n,m-far),control2:point(n,m-near))
    p.addLine(to:point(n,n+shoulder))
    p.addCurve(to:point(n+k,n+k),control1:point(n,n+near),control2:point(n,n+far))
    p.addCurve(to:point(n+shoulder,n),control1:point(n+far,n),control2:point(n+near,n))
    p.closeSubpath()
    return p
  }
  func slice(_ ri:CGFloat,_ ro:CGFloat,_ a:CGFloat,_ b:CGFloat,_ gap:CGFloat)->CGPath {
    let start=a*CGFloat.pi/180,end=b*CGFloat.pi/180
    let corner:CGFloat=small ? 3:6
    let p=CGMutablePath()
    func at(_ angle:CGFloat,_ r:CGFloat)->CGPoint {point(center.x+cos(angle)*r,center.y+sin(angle)*r)}
    p.move(to:at(start+(gap+corner)/ro,ro))
    p.addArc(center:center,radius:ro,startAngle:start+(gap+corner)/ro,endAngle:end-(gap+corner)/ro,clockwise:false)
    p.addQuadCurve(to:at(end-gap/ro,ro-corner),control:at(end-gap/ro,ro))
    p.addLine(to:at(end-gap/ri,ri+corner))
    p.addQuadCurve(to:at(end-(gap+corner)/ri,ri),control:at(end-gap/ri,ri))
    p.addArc(center:center,radius:ri,startAngle:end-(gap+corner)/ri,endAngle:start+(gap+corner)/ri,clockwise:true)
    p.addQuadCurve(to:at(start+gap/ri,ri+corner),control:at(start+gap/ri,ri))
    p.addLine(to:at(start+gap/ro,ro-corner))
    p.addQuadCurve(to:at(start+(gap+corner)/ro,ro),control:at(start+gap/ro,ro))
    p.closeSubpath()
    return p
  }
  func handle(){
    c.saveGState()
    c.translateBy(x:center.x,y:center.y)
    c.rotate(by:.pi/4)
    let w:CGFloat=small ? 123:101
    let rail=CGPath(roundedRect:CGRect(x:235,y:-w*0.33,width:159,height:w*0.66),cornerWidth:28,cornerHeight:28,transform:nil)
    let grip=CGPath(roundedRect:CGRect(x:317,y:-w/2,width:227,height:w),cornerWidth:w/2,cornerHeight:w/2,transform:nil)
    shadow(grip,22,26,color(0x031a59,0.61))
    gradient(rail,[color(0x576997),color(0xe9f7ff),color(0x7e92bc),color(0xbdd6ff)],point(0,-35),point(0,35))
    gradient(grip,[color(0xffffff),color(0xe8f6ff),color(0xc1dcff),color(0x738dc4),color(0xb4cdff)],point(0,-w/2),point(0,w/2),stops:[0,0.25,0.53,0.91,1])
    if !small {
      glow(grip,[color(0xffffff,0.75),color(0xffffff,0)],point(521,-22),52)
      stroke(grip,color(0xffffff,0.52),3.5)
      let shine=CGPath(roundedRect:CGRect(x:346,y:-36,width:170,height:8),cornerWidth:4,cornerHeight:4,transform:nil)
      fill(shine,color(0xffffff,0.81))
    }
    c.restoreGState()
  }
  func draw(){
    c.scaleBy(x:CGFloat(c.width)/1024,y:CGFloat(c.height)/1024)
    c.translateBy(x:0,y:1024)
    c.scaleBy(x:1,y:-1)
    let inset:CGFloat=tiny ? 65:100
    let base=square(inset)
    shadow(base,14,24,color(0x021746,0.29))
    gradient(base,[color(0x5bc5ff),color(0x246ff7),color(0x2849ce),color(0x172a92)],point(310,76),point(662,960))
    glow(base,[color(0x72ffff,0.54),color(0x40cfff,0)],point(204,118),548)
    glow(base,[color(0x7b51ff,0.58),color(0x5b3ddc,0)],point(868,690),514)
    if !small {
      let edge=square(inset+2)
      stroke(edge,color(0x132670,0.17),4)
      clip(base) {
        c.translateBy(x:0,y:7)
        stroke(square(inset+1),color(0xffffff,0.27),6)
      }
    }
    handle()
    let r:CGFloat=tiny ? 307:286
    shadow(disk(r),24,35,color(0x00194e,0.66))
    gradient(disk(r),[color(0xffffff),color(0xdeeeff),color(0x81a0de),color(0x617fc4),color(0xaacefc)],point(411,172),point(550,745))
    fill(disk(r-12),color(0x263f85,0.45))
    gradient(disk(r-8),[color(0xffffff),color(0xbad6ff),color(0xf8fdff),color(0xc0d7fc)],point(336,206),point(606,716))
    if !small {
      stroke(disk(r-10),color(0xffffff,0.85),3.5)
      stroke(disk(r-35),color(0x294675,0.42),6)
      stroke(disk(r-42),color(0xfffffe,0.85),7)
    }
    let glass=disk(r-(tiny ? 50:41))
    gradient(glass,[color(0x071039),color(0x0a235d),color(0x102871),color(0x032467)],point(310,257),point(718,698))
    glow(glass,[color(0x3483fb,0.36),color(0x0e3b9a,0)],point(458,422),221)
    let palettes:[(UInt32,UInt32,UInt32)]=[
      (0x6de8ff,0x178bff,0x0740da),(0x80fff2,0x10d4b2,0x0a9ea4),
      (0xffed86,0xffaa4b,0xf0664c),(0xff93d6,0xf24493,0xb92591),
      (0xdab7ff,0x926dff,0x6440e9)
    ]
    let bounds:[CGFloat]=[-90,33,107,154,201,270]
    for j in 0..<5 {
      let a=bounds[j],b=bounds[j+1]
      let t=palettes[j]
      let seg=slice(tiny ? 91:87,small ? 216:151,a,b,small ? 10:5)
      glow(seg,[color(t.0),color(t.1),color(t.2)],center,small ? 273:181)
      if !small {
        stroke(seg,color(0xffffff,0.18),2)
        let cuts:[[CGFloat]]=[[-90,-45,-15,33],[33,59,107],[107,154],[154,201],[201,234,270]]
        for (n,pair) in zip(cuts[j],cuts[j].dropFirst()).enumerated() {
          let outer=slice(162,218,pair.0,pair.1,5)
          gradient(outer,[color(t.0),color(t.1)],point(303,311),point(570,620))
          if n%2==1 {fill(outer,color(0xffffff,0.22))}
          stroke(outer,color(0xffffff,0.22),2)
        }
      }
    }
    if !small {
      clip(glass){
        let reflection=CGMutablePath()
        reflection.move(to:point(157,111))
        reflection.addLine(to:point(809,111))
        reflection.addCurve(to:point(193,566),control1:point(657,440),control2:point(343,373))
        reflection.closeSubpath()
        gradient(reflection,[color(0xffffff,0.42),color(0x9dcaff,0.04)],point(393,202),point(461,461))
        glow(glass,[color(0xffffff,0.38),color(0xdfeeff,0)],point(323,240),166)
      }
      stroke(glass,color(0x12236c,0.6),3.5)
      stroke(disk(r-45),color(0xb9eeff,0.34),3.5)
    }
  }
}

let dest=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
  for scale in [1,2] {
    let px=n*scale
    let large=surface(max(1024,px*2))
    Icon(c:large,px:px).draw()
    let result=surface(px)
    result.interpolationQuality = .high
    result.draw(large.makeImage()!,in:CGRect(x:0,y:0,width:px,height:px))
    let file="icon_\(n)x\(n)"+(scale==1 ? "":"@2x")+".png"
    let data=NSBitmapImageRep(cgImage:result.makeImage()!).representation(using:.png,properties:[:])!
    try data.write(to:dest.appendingPathComponent(file))
  }
}
