import AppKit
import CoreGraphics

// Five distinct, searchable pages. No user documents, device data or external fonts.
var media = CGRect(x:0,y:0,width:595,height:842)
let url = URL(fileURLWithPath:"Tests/Acceptance-5-pages.pdf")
let ctx = CGContext(url as CFURL,mediaBox:&media,[kCGPDFContextTitle:"Duplex test",kCGPDFContextCreator:"Reborn Printer"] as CFDictionary)!
for n in 1...5 {
    ctx.beginPDFPage(nil)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:false)
    func text(_ s:String,_ y:CGFloat,_ size:CGFloat, _ blue:Bool = false) {
        let ink = blue ? NSColor(srgbRed:0.08,green:0.35,blue:0.8,alpha:1) : .black
        let a = NSAttributedString(string:s,attributes:[.font:NSFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:ink])
        a.draw(at:CGPoint(x:(595-a.size().width)/2,y:y))
    }
    NSColor.lightGray.setStroke()
    NSBezierPath(roundedRect:media.insetBy(dx:46,dy:46),xRadius:14,yRadius:14).stroke()
    text("↑",684,54)
    text("TOP OF SHEET",663,13)
    text(String(n),345,156)
    text("Duplex test",300,25)
    text("Reborn Printer  /  Page \(n) of 5",90,13,true)
    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
}
ctx.closePDF()
