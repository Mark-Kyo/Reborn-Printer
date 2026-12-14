import Foundation
import PDFKit

enum ColorTests {
    static let gray = Printer(id: "Mock", name: "Sample Mono", capabilities: PrinterCapabilities(flag: false, ppm: 14))
    static let rgb = Printer(id: "Mock_Color", name: "Mock Color", capabilities: PrinterCapabilities(
        modes: ["color", "monochrome"], flag: true, preferred: "color",
        driver: DriverColorOption.parse("ColorModel/Color Mode: Gray *RGB"), ppm: 20, colorPPM: 12))

    static func run(_ pdf: Data) throws {
        let paper = "MediaType/Media Type: Bond Color Envelope Labels *Plain"
        precondition(DriverColorOption.parse(paper) == nil)
        let legacy = DriverColorOption.parse(paper + "\nBRMonoColor/Color or Mono: *Mono Color Auto")!
        precondition(legacy.mono == "Mono" && legacy.color == "Color" && legacy.selected == .monochrome)
        let old = PrinterCapabilities(driver: legacy)
        precondition(old.supportsColor && old.defaultColor == .monochrome)
        precondition(!PrinterCapabilities().supportsColor)
        precondition(PrinterCapabilities(queueColor: true).supportsColor)
        precondition(PrinterCapabilities(modes: ["color","monochrome"]).supportsColor)
        precondition(!PrinterCapabilities(modes: ["monochrome"], queueColor: true, driver: legacy).supportsColor)
        precondition(!PrinterCapabilities(flag: false, queueColor: true, driver: legacy).supportsColor)
        let bwDefault = PrinterCapabilities(flag: true, preferred: "monochrome", driver: rgb.capabilities.driver)
        precondition(bwDefault.supportsColor && bwDefault.defaultColor == .monochrome)
        let spool = MacSpooler(printer: rgb)
        let mono = try spool.options(copies: 1, color: .monochrome)
        let full = try spool.options(copies: 2, color: .color)
        precondition(mono["ColorModel"] == "Gray" && mono["print-color-mode"] == "monochrome")
        precondition(full["ColorModel"] == "RGB" && full["print-color-mode"] == "color" && full["copies"] == "2")
        do { _ = try MacSpooler(printer: gray).options(copies: 1, color: .color); fatalError() }
        catch JobFailure.color {}
        for printer in [gray, rgb] {
            let mock = Mock(), gate = PrintGate(), color = printer.capabilities.supportsColor
            let air = AirQueue(printer, mock, gate, uuid: UUID().uuidString, root: "127.0.0.1")
            let txt = air.txt.mapValues { String(decoding: $0, as: UTF8.self) }
            precondition(txt["Color"] == (color ? "T" : "F"))
            precondition(txt["URF"]!.contains("SRGB24") == color && txt["URF"]!.contains("W8"))
            let profile = Profile(reload: Reload(), reverse: false, rotateForBook: false, printerName: printer.name)
            let web = WebJobs(mock, gate, printer, profile)
            let info = try web.action("info", Data(), [:])
            precondition(info["colorSupported"] as? Bool == color)
            precondition(info["colorDefault"] as? String == printer.capabilities.defaultColor.rawValue)
            _ = try web.action("print", pdf, ["mode":"single"])
            precondition(mock.colors == [printer.capabilities.defaultColor])
            for invalid in color ? ["unknown"] : ["unknown", "color"] {
                do { _ = try web.action("print", pdf, ["mode":"single","color":invalid]); fatalError() }
                catch JobFailure.color {}
                precondition(!gate.busy && mock.output.count == 1)
            }
            for choice: PrintColor in color ? [.color, .monochrome] : [.monochrome] {
                let args = ["mode":"duplex", "color":choice.rawValue]
                let job = try web.action("print", pdf, args)["job"] as! String
                // A second request cannot change the color of the pending back pass.
                _ = try web.action("back", Data(), ["job":job, "color":choice == .color ? "monochrome" : "color"])
                precondition(!gate.busy && Array(mock.colors.suffix(2)) == [choice,choice])
            }
        }
        try testRGB()
        print("PASS color capability detection, Bonjour, CUPS options, Web Print defaults and duplex color lock, RGB raster")
    }

    static func testRGB() throws {
        // A two-by-two red sRGB raster. Verify pixel content after conversion.
        var urf = Data("UNIRAST\0".utf8)
        urf.append(contentsOf:[0,0,0,1, 24,1,1,4, 0,0,0,0, 0,0,0,0, 0,0,0,2, 0,0,0,2, 0,0,1,44])
        urf.append(Data(repeating:0,count:8))
        urf.append(contentsOf:[1,1,255,0,0])
        let pdf = try AirDocument.pdf(urf)
        let page = PDFDocument(data:pdf)!.page(at:0)!
        let rect = page.bounds(for: .mediaBox)
        let ctx = CGContext(data:nil,width:16,height:16,bitsPerComponent:8,bytesPerRow:64,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x:16/rect.width,y:16/rect.height)
        page.draw(with:.mediaBox,to:ctx)
        let pixel = ctx.data!.assumingMemoryBound(to:UInt8.self).advanced(by:8*64+8*4)
        precondition(pixel[0] > 200 && pixel[1] < 50 && pixel[2] < 50)
    }
}
