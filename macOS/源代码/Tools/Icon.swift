import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// One optical master in 1024-point coordinates. The output page carries the
// two-colour folded mark, even when Finder displays a 16-point representation.
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
let space = CGColorSpace(name:CGColorSpace.sRGB)!
func ink(_ value:Int, _ alpha:CGFloat = 1) -> CGColor {
    CGColor(colorSpace:space,components:[CGFloat(value>>16)/255,CGFloat(value>>8&255)/255,CGFloat(value&255)/255,alpha])!
}
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> CGPath {
    CGPath(roundedRect:.init(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
}
func path(_ start:CGPoint, _ draw:(CGMutablePath)->Void) -> CGPath {
    let p = CGMutablePath()
    p.move(to:start); draw(p); p.closeSubpath(); return p
}
func pt(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
func render(_ pixels:Int, tile:Bool, file:URL) throws {
    let ratio = CGFloat(pixels)/1024
    let tiny = pixels <= 32
    let g = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,space:space,
                      bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.translateBy(x:0,y:CGFloat(pixels)); g.scaleBy(x:ratio,y:-ratio)
    func inside(_ p:CGPath,_ paint:()->Void) { g.saveGState(); g.addPath(p);g.clip();paint();g.restoreGState() }
    func fill(_ p:CGPath,_ c:CGColor) { g.setFillColor(c); g.addPath(p); g.fillPath() }
    func outline(_ p:CGPath,_ c:CGColor,_ width:CGFloat) {
        g.setLineWidth(width); g.setStrokeColor(c); g.addPath(p); g.strokePath()
    }
    func shade(_ p:CGPath,_ top:CGPoint,_ bottom:CGPoint,_ stops:[CGColor],_ points:[CGFloat]? = nil) {
        inside(p) {
            let brush = CGGradient(colorsSpace:space,colors:stops as CFArray,locations:points)!
            g.drawLinearGradient(brush,start:top,end:bottom,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        }
    }
    func glow(_ x:CGFloat,_ y:CGFloat,_ radius:CGFloat,_ c:Int,_ alpha:CGFloat) {
        let brush = CGGradient(colorsSpace:space,colors:[ink(c,alpha),ink(c,0)] as CFArray,locations:nil)!
        g.drawRadialGradient(brush,startCenter:pt(x,y),startRadius:0,endCenter:pt(x,y),endRadius:radius,options:[])
    }
    func shadow(_ p:CGPath,_ dy:CGFloat,_ blur:CGFloat,_ opacity:CGFloat,_ color:Int = 0x071946) {
        g.saveGState()
        g.setShadow(offset:CGSize(width:0,height:-dy*ratio),blur:blur*ratio,color:ink(color,opacity))
        fill(p,ink(color));g.restoreGState()
    }
    if tile {
        // Continuous corners, with a narrow glass rim and a softer inner light.
        let tilePath = path(pt(388,100)) { p in
            p.addLine(to:pt(636,100))
            p.addCurve(to:pt(924,388),control1:pt(852,100),control2:pt(924,172))
            p.addLine(to:pt(924,636))
            p.addCurve(to:pt(636,924),control1:pt(924,852),control2:pt(852,924))
            p.addLine(to:pt(388,924))
            p.addCurve(to:pt(100,636),control1:pt(172,924),control2:pt(100,852))
            p.addLine(to:pt(100,388))
            p.addCurve(to:pt(388,100),control1:pt(100,172),control2:pt(172,100))
        }
        shadow(tilePath,14,26,0.29,0x101531)
        shade(tilePath,pt(410,98),pt(610,926),[ink(0x46beff),ink(0x2775f6),ink(0x1535c7),ink(0x122989)])
        inside(tilePath) {
            glow(880,231,495,0x95f7ff,0.76)
            glow(131,746,481,0x5636ff,0.72)
            glow(697,933,348,0x00afff,0.64)
            outline(tilePath,ink(0x1828ae,0.17),26)
            outline(tilePath,ink(0xffffff,0.35),11)
            outline(tilePath,ink(0xffffff,0.52),4)
        }
    } else {
        g.translateBy(x:-142,y:-147);g.scaleBy(x:1.277,y:1.277)
    }
    // Rear paper, with a reflected blue edge at the intake.
    let sheet = rect(316,197,392,280,28)
    shadow(sheet,12,24,0.25)
    shade(sheet,pt(512,195),pt(512,390),[ink(0xffffff),ink(0xf5faff),ink(0xc5dbf4),ink(0x6882ba)],[0,0.54,0.85,1])
    outline(sheet,ink(0xffffff,0.74),3)
    if !tiny {
        for (i,width) in [138,278,244].enumerated() {
            fill(rect(371,246+CGFloat(i)*36,CGFloat(width),i==0 ? 17:12,6),ink(0x507399,i==0 ? 0.40:0.24))
        }
    }
    // Deep chassis and a satin enamel top surface.
    let base = rect(180,372,664,341,89)
    shadow(base,32,49,0.49)
    shade(base,pt(180,511),pt(844,511),[ink(0x7793bc),ink(0xc0d4eb),ink(0x829aba),ink(0xa1b6d0),ink(0x526a94)],[0,0.09,0.64,0.91,1])
    let cap = rect(180,369,664,306,84)
    shadow(cap,5,9,0.31)
    shade(cap,pt(196,369),pt(240,665),[ink(0xf5faff),ink(0xffffff),ink(0xebf2fc),ink(0xb6cce8)],[0,0.19,0.67,1])
    inside(cap) {
        shade(cap,pt(180,450),pt(844,450),[ink(0x6680a5,0.35),ink(0xffffff,0.18),ink(0xffffff,0),ink(0xc5d5ea,0.23),ink(0x476798,0.34)],[0,0.085,0.35,0.915,1])
        outline(cap,ink(0xffffff,0.54),8)
    }
    // A single lit status lamp. No text or micro-details at Dock size.
    let lamp = rect(679,438,91,35,17.5)
    fill(rect(678,441,93,36,18),ink(0xffffff,0.95))
    shade(lamp,pt(726,437),pt(726,473),[ink(0x193760),ink(0x49607c)])
    let led = rect(687,445,75,20,10)
    shade(led,pt(720,445),pt(720,465),[ink(0x00b69a),ink(0x22ffcd)])
    glow(724,454,62,0x10ffd0,0.32)
    if pixels >= 128 {
        for i in 0..<3 {fill(rect(252+CGFloat(i)*21,448,10,15,5),ink(0x556b8c,0.4))}
    }
    let slot = rect(248,533,528,105,40)
    fill(rect(245,534,534,111,42),ink(0xffffff,0.72))
    shade(slot,pt(510,533),pt(510,640),[ink(0x0c162f),ink(0x1e3050),ink(0x4c6486)])
    if !tiny { fill(rect(278,563,468,35,17),ink(0x070f28,0.86)) }
    // Sheet curls out over the front lip. A folded ribbon is printed edge to edge.
    let paper = path(pt(326,579)) { p in
        p.addLine(to:pt(698,579))
        p.addCurve(to:pt(735,801),control1:pt(700,681),control2:pt(705,745))
        p.addQuadCurve(to:pt(719,828),control:pt(749,828))
        p.addLine(to:pt(305,828))
        p.addQuadCurve(to:pt(289,801),control:pt(275,828))
        p.addCurve(to:pt(326,579),control1:pt(319,745),control2:pt(324,681))
    }
    shadow(paper,19,22,0.44)
    shade(paper,pt(512,579),pt(512,828),[ink(0x7b94b7),ink(0xdceaff),ink(0xffffff),ink(0xf2f7ff)],[0,0.14,0.39,1])
    inside(paper) {
        let right = path(pt(330,856)) { p in
            p.addCurve(to:pt(757,598),control1:pt(554,868),control2:pt(563,637))
            p.addLine(to:pt(790,830));p.addLine(to:pt(596,864))
        }
        shade(right,pt(536,766),pt(720,632),[ink(0x0651ca),ink(0x00bfe2),ink(0x2eeaca)])
        let front = path(pt(239,641)) { p in
            p.addCurve(to:pt(773,736),control1:pt(453,606),control2:pt(523,913))
            p.addLine(to:pt(780,884));p.addLine(to:pt(254,881))
        }
        shadow(front,0,18,0.18)
        shade(front,pt(305,689),pt(675,827),[ink(0x56bfff),ink(0x2474ff),ink(0x4041de)])
        outline(front,ink(0xffffff,0.28),3)
        outline(paper,ink(0xffffff,0.38),7)
    }
    let destination = CGImageDestinationCreateWithURL(file as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(destination,g.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(destination))
}
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let file = dir.appendingPathComponent("icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png")
        try render(size*scale,tile:true,file:file)
    }
}
try render(512,tile:false,file:dir.appendingPathComponent("Printer.png"))
// Pack PNG representations directly so building also works without IconServices.
var chunks = Data()
func length(_ size:Int) -> Data {
    var be = UInt32(size).bigEndian
    return withUnsafeBytes(of:&be) { Data($0) }
}
for (type,filename) in [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),("ic09","512x512"),("ic10","512x512@2x")] {
    let png = try Data(contentsOf:dir.appendingPathComponent("icon_"+filename+".png"))
    chunks += Data(type.utf8) + length(png.count+8) + png
}
try (Data("icns".utf8)+length(chunks.count+8)+chunks).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
