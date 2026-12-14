import CoreGraphics
import Foundation
import ImageIO

enum AirDocument {
    // Convert Apple Raster and JPEG to PDF before handing the job to the legacy driver.
    static func pdf(_ input:Data) throws -> Data {
        if input.starts(with:"%PDF-".utf8) {
            _ = try checkedPDF(input)
            return input
        }
        let result = NSMutableData()
        var media = CGRect(x:0, y:0, width:595.28, height:841.89)
        guard let sink = CGDataConsumer(data:result), let ctx = CGContext(consumer:sink,mediaBox:&media,nil)
        else { throw JobFailure.invalid }
        func draw(_ image:CGImage) {
            ctx.beginPDFPage(nil)
            let scale = min(media.width/CGFloat(image.width),media.height/CGFloat(image.height))
            let w = CGFloat(image.width)*scale, h = CGFloat(image.height)*scale
            ctx.draw(image,in:CGRect(x:(media.width-w)/2,y:(media.height-h)/2,width:w,height:h))
            ctx.endPDFPage()
        }
        if input.starts(with:[0xff,0xd8,0xff]) {
            guard let source = CGImageSourceCreateWithData(input as CFData,nil),
                  let pic = CGImageSourceCreateThumbnailAtIndex(source,0,[
                    kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:4000
                  ] as CFDictionary) else { throw JobFailure.invalid }
            draw(pic)
        } else {
            guard input.starts(with:Data("UNIRAST\0".utf8)), input.count >= 44 else { throw JobFailure.invalid }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try input.write(to:file,options:.withoutOverwriting)
            defer { try? FileManager.default.removeItem(at:file) }
            let handle = try FileHandle(forReadingFrom:file)
            defer { try? handle.close() }
            guard let raster = cupsRasterOpen(handle.fileDescriptor,CUPS_RASTER_READ) else { throw JobFailure.invalid }
            defer { cupsRasterClose(raster) }
            var header = cups_page_header2_t(), count = 0, total = 0
            while cupsRasterReadHeader2(raster,&header) != 0 {
                let w = Int(header.cupsWidth), h = Int(header.cupsHeight)
                let stride = Int(header.cupsBytesPerLine), bits = Int(header.cupsBitsPerPixel)
                count += 1
                guard count <= 300, (1...10000).contains(w), (1...10000).contains(h),
                      header.cupsBitsPerColor == 8, bits == 8 || bits == 24, stride == w * (bits/8),
                      stride*h <= 80000000, total + stride*h <= 600000000 else { throw JobFailure.invalid }
                total += stride*h
                try autoreleasepool {
                    var pixels = Data(count:stride*h)
                    let read = pixels.withUnsafeMutableBytes { ptr in
                        cupsRasterReadPixels(raster,ptr.bindMemory(to:UInt8.self).baseAddress,UInt32(stride*h))
                    }
                    let space = bits == 8 ? CGColorSpaceCreateDeviceGray() : (CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
                    guard read == stride*h, let provider = CGDataProvider(data:pixels as CFData),
                          let image = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:bits,
                            bytesPerRow:stride,space:space,bitmapInfo:[],provider:provider,decode:nil,
                            shouldInterpolate:true,intent:.defaultIntent) else { throw JobFailure.invalid }
                    draw(image)
                }
            }
            let expected = input[8..<12].reduce(0) { ($0 << 8) + Int($1) }
            guard count > 0, expected == 0 || expected == count else { throw JobFailure.invalid }
        }
        ctx.closePDF()
        return result as Data
    }
}
