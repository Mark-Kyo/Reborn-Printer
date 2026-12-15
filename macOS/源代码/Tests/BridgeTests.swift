import Foundation
import PDFKit

final class Mock: Spooler {
    var output = [Data]()
    var status = 9
    var colors = [PrintColor]()
    var bindings = [PrintSides]()
    func submit(_ data:Data,title:String,copies:Int,color:PrintColor,sides:PrintSides) throws -> Int32 {
        let pdf = try checkedPDF(data)
        print("Mock received",title,pdf.pageCount,copies,color.rawValue)
        print("Binding",title,sides.rawValue)
        fflush(stdout)
        bindings.append(sides)
        colors.append(color)
        output.append(data)
        return Int32(output.count)
    }
    func state(_ job:Int32)->Int { status }
    func cancel(_ job:Int32)->Bool { true }
}

@main struct BridgeTests {
    static func main() throws {
        let color = CommandLine.arguments.contains("--color")
        let printer = color ? DuplexTests.printer : ColorTests.gray
        if CommandLine.arguments.contains("--probe") {
            let caps = PrinterCapabilities.read(queue: printer.id, queueColor: false)
            precondition(caps.duplex.modes == printer.capabilities.duplex.modes)
            precondition(caps.supportsColor == printer.capabilities.supportsColor)
            precondition(caps.defaultColor == printer.capabilities.defaultColor && caps.ppm == printer.capabilities.ppm)
            print("PASS CUPS queue query", printer.id, caps.defaultColor.rawValue)
            return
        }
        let mock = Mock(), gate = PrintGate()
        let profile = Profile(reload:Reload(),reverse:true,rotateForBook:true,printerName:ColorTests.gray.name)
        let web = WebJobs(mock,gate,ColorTests.gray,profile)
        let doc = PDFDocument()
        for i in 0..<5 {
            let page = PDFPage()
            page.setBounds(CGRect(x:0,y:0,width:500+i,height:700),for:.mediaBox)
            doc.insert(page,at:i)
        }
        let data = doc.dataRepresentation()!
        try WebCopies.run(data)
        try ColorTests.run(data)
        try DuplexTests.run(data)
        DeviceTests.run()
        let args = ["mode":"duplex","edge":"left"]
        let job = try web.action("print",data,args)["job"] as! String
        precondition(gate.busy && mock.output.count == 1 && PDFDocument(data:mock.output[0])!.pageCount == 3)
        do { _ = try web.action("print",data,args); fatalError() } catch JobFailure.busy {}
        do { _ = try web.action("back",Data(),["job":"wrong"]); fatalError() } catch JobFailure.missing {}
        mock.status = 5
        do { _ = try web.action("back",Data(),["job":job]); fatalError() } catch JobFailure.pending {}
        mock.status = 9
        _ = try web.action("back",Data(),["job":job])
        let back = PDFDocument(data:mock.output[1])!
        precondition(!gate.busy && back.pageCount == 3 && back.page(at:1)!.rotation == 180 && back.page(at:2)!.bounds(for:.mediaBox).width == 501)
        do { _ = try web.action("back",Data(),["job":job]); fatalError() } catch JobFailure.missing {}
        _ = try web.action("print",data,["mode":"single","range":"1,4-5"])
        precondition(PDFDocument(data:mock.output[2])!.pageCount == 3)
        _ = try web.action("print",data,args)
        web.reset()
        precondition(!gate.busy && !web.waiting)
        web.profile = nil
        do { _ = try web.action("print",data,args); fatalError() } catch JobFailure.calibration {}
        precondition(!gate.busy)
        web.profile = profile
        var parser = HTTPDecoder()
        var done = false
        for c in "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n".utf8 {
            done = try parser.feed(Data([c]))
        }
        precondition(done && parser.request.body == Data("abcde".utf8))
        var bad = HTTPDecoder()
        do { _ = try bad.feed(Data("POST / HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n".utf8)); fatalError() } catch HTTPError.large {}
        var urf = Data("UNIRAST\0".utf8)
        urf.append(contentsOf:[0,0,0,1, 8,0,1,4, 0,0,0,0, 0,0,0,0, 0,0,0,2, 0,0,0,2, 0,0,1,44])
        urf.append(Data(repeating:0,count:8)); urf.append(contentsOf:[1,1,200])
        let converted = try AirDocument.pdf(urf)
        precondition(PDFDocument(data:converted)?.pageCount == 1)
        print("Bridge logic, locks, HTTP framing, raster and PDF tests passed.")
        if CommandLine.arguments.contains("--serve") {
            let web = WebJobs(mock,gate,printer,color ? nil : profile)
            let bonjour = Bonjour()
            let server = try HTTPServer(lan:LocalLAN.lookup("lo0")!,interface:nil,queue:.main)
            let page = try Data(contentsOf:URL(fileURLWithPath:"Resources/index.html"))
            server.ready = { port in
                let air = AirQueue(printer,mock,gate,uuid:UUID().uuidString,root:"127.0.0.1:\(port)")
                server.handler = { req in
                    if req.target.hasPrefix("/ipp") { return air.handle(req) }
                    if req.target == "/" && req.contentType == "application/ipp" {
                        var probe = req
                        probe.target = "/ipp/print"
                        return air.handle(probe)
                    }
                    return webReply(req,secret:"TEST",html:page,jobs:web)
                }
                // The local-only interface never advertises a test queue on the LAN.
                bonjour.start(air,port:port,index:UInt32.max,queue:.main) { name,code in
                    guard code == 0 else { print("DNS-SD failed",code); exit(1) }
                    print("Bonjour registered",name)
                    fflush(stdout)
                }
                print("LOOPBACK \(port)")
                fflush(stdout)
            }
            server.failed = { print($0); exit(1) }
            server.start()
            DispatchQueue.main.asyncAfter(deadline:.now()+150) { server.stop(); exit(0) }
            dispatchMain()
        }
    }
}
