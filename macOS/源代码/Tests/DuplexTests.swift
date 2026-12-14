import Foundation
import PDFKit

enum DuplexTests {
    static let driver = "Duplex/Double-Sided: *None DuplexNoTumble DuplexTumble"
    static var printer: Printer {
        var p = ColorTests.rgb
        p.capabilities = PrinterCapabilities(flag: true, ppm: 20, colorPPM: 12,
            duplex: DuplexSupport(advertised: PrintSides.allCases.map(\.rawValue), listing: driver))
        return p
    }

    static func run(_ pdf: Data) throws {
        let p = printer, mock = Mock(), gate = PrintGate()
        let web = WebJobs(mock,gate,p,nil)
        let info = try web.action("info",Data(),[:])
        precondition(info["calibrated"] as? Bool == false)
        precondition(info["sides"] as? [String] == PrintSides.allCases.map(\.rawValue))
        let air = AirQueue(p,mock,gate,uuid:UUID().uuidString,root:"127.0.0.1")
        precondition(air.txt["Duplex"] == Data("T".utf8))
        precondition(String(decoding:air.txt["URF"]!,as:UTF8.self).contains("DM1"))
        let manual = AirQueue(ColorTests.gray,mock,gate,uuid:UUID().uuidString,root:"127.0.0.1")
        precondition(manual.txt["Duplex"] == Data("F".utf8))
        let spool = MacSpooler(printer:p)
        for (edge, side, value) in [("long", PrintSides.long, "DuplexNoTumble"), ("short", .short, "DuplexTumble")] {
            let args = ["mode":"duplex","edge":edge,"range":"1,3-4","color":"color"]
            let before = mock.output.count
            let res = try web.action("print",pdf,args)
            precondition(res["ok"] as? Bool == true && res["job"] == nil)
            precondition(mock.output.count == before + 1 && mock.bindings.last == side && mock.colors.last == .color)
            let doc = PDFDocument(data:mock.output.last!)!
            precondition(doc.pageCount == 3 && doc.page(at:1)!.bounds(for:.mediaBox).width == 502)
            precondition(!gate.busy && !web.waiting)
            let options = try spool.options(copies:1,color:.monochrome,sides:side)
            precondition(options["sides"] == side.rawValue && options["Duplex"] == value)
        }
        _ = try web.action("print",pdf,["mode":"single"])
        _ = try web.action("print",pdf,["mode":"duplex","range":"2"])
        precondition(Array(mock.bindings.suffix(2)) == [.single,.single])
        let fallback = DuplexSupport(listing:driver)
        precondition(fallback.modes == PrintSides.allCases)
        precondition(!DuplexSupport(listing:"ManualDuplex/Manual: Off On").automatic)
        precondition(!DuplexSupport(advertised:["one-sided"],listing:driver,queueDuplex:true).automatic)
        let limited = DuplexSupport(advertised:["one-sided","two-sided-short-edge"])
        do { _ = try limited.resolve(PrintSides.long.rawValue); fatalError() } catch JobFailure.sides {}
        print("PASS native duplex, single job, page selection, PPD mapping, limited binding and manual fallback")
    }
}
