import PDFKit

enum WebCopies {
    static func run(_ pdf: Data) throws {
        let printer = DuplexTests.printer, sink = Mock(), gate = PrintGate()
        let profile = Profile(reload:Reload(), reverse:true, rotateForBook:false, printerName:printer.id)
        let web = WebJobs(sink,gate,printer,profile)
        func inspect() throws -> String { try web.action("inspect",pdf,[:])["file"] as! String }
        func widths(_ index: Int) -> [Int] {
            let document = PDFDocument(data:sink.output[index])!
            return (0..<document.pageCount).map { Int(document.page(at:$0)!.bounds(for:.mediaBox).width) - 499 }
        }
        for value in ["","-1","0","100","2.3"," 5","1e2"] {
            do { _ = try web.action("print",pdf,["copies":value,"mode":"single"]); fatalError() }
            catch JobFailure.copies {}
        }
        precondition(sink.output.isEmpty && !gate.busy)
        let id = try inspect()
        let trial = try web.action("print",Data(),["file":id,"mode":"manual","color":"color","copies":"3","proof":"1"])
        let key = trial["job"] as! String
        precondition(widths(0) == [1,3,5] && trial["resume"] == nil)
        let confirmed = try web.action("back",Data(),["job":key])
        let resume = confirmed["resume"] as! String
        precondition(confirmed["remaining"] as? Int == 2 && widths(1) == [5,4,2])
        let second = try web.action("continue",Data(),["resume":resume,"copies":"99","color":"monochrome"])
        _ = try web.action("back",Data(),["job":second["job"] as! String])
        precondition(widths(2) == [1,3,5,1,3,5] && widths(3) == [5,4,2,5,4,2])
        precondition(!gate.busy && sink.colors == Array(repeating:.color,count:4))
        do { _ = try web.action("continue",Data(),["resume":resume]); fatalError() } catch JobFailure.expired {}
        do { _ = try web.action("print",Data(),["mode":"single","file":id]); fatalError() } catch JobFailure.expired {}
        _ = try web.action("print",pdf,["mode":"duplex","edge":"long","copies":"2","filter":"exclude","range":"2,4"])
        precondition(widths(4) == [1,3,5,5,1,3,5] && sink.bindings.last == .long)
        _ = try web.action("print",pdf,["mode":"single","copies":"3","filter":"even","collate":"0"])
        precondition(widths(5) == [2,2,2,4,4,4])
        let direct = try web.action("print",pdf,["mode":"single","copies":"2","proof":"1","filter":"one","range":"5"])
        _ = try web.action("continue",Data(),["resume":direct["resume"] as! String])
        precondition(widths(6) == [5] && widths(7) == [5] && !gate.busy)
        let oldest = try inspect()
        _ = try inspect()
        _ = try inspect()
        do { _ = try web.action("print",Data(),["file":oldest,"mode":"single"]); fatalError() } catch JobFailure.expired {}
        print("PASS web upload reuse, copy bounds, manual proof, one-shot remainder, odd auto padding, cache eviction")
    }
}
