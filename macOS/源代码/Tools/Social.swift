import AppKit
import ImageIO
import UniformTypeIdentifiers
let width = 1280, height = 640
let space = CGColorSpace(name:CGColorSpace.sRGB)!
let c = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
func col(_ hex:Int) -> NSColor {
    NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
}
c.drawLinearGradient(CGGradient(colorsSpace:space,colors:[col(0xd6e9ff).cgColor,col(0xf3f7ff).cgColor,col(0xd3f6fc).cgColor] as CFArray,locations:nil)!,start:CGPoint(x:0,y:0),end:CGPoint(x:1280,y:640),options:[])
let icon = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath:"../../docs/Icon.png") as CFURL,nil)!,0,nil)!
c.interpolationQuality = .high
c.draw(icon,in:CGRect(x:63,y:114,width:412,height:412))
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:false)
func text(_ s:String,_ y:Int,_ size:CGFloat,_ weight:NSFont.Weight,_ color:Int,_ spacing:CGFloat) {
    let a = NSAttributedString(string:s,attributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:col(color),.kern:spacing])
    a.draw(at:CGPoint(x:511,y:y))
}
text("Reborn Printer",314,86,.bold,0x102340,-3)
text("New life for old printers.",255,39,.medium,0x375676,-0.7)
text("Duplex   ·   AirPrint   ·   Web Print",196,28,.regular,0x49637f,-0.1)
NSGraphicsContext.restoreGraphicsState()
let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath:"../../docs/Social.png") as CFURL,UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(output,c.makeImage()!,nil)
precondition(CGImageDestinationFinalize(output))
