import AppKit
import PDFKit
import UniformTypeIdentifiers

@main @MainActor
struct SmartPrintTests {
    static func waitForImport(_ model: PrintModel) async throws {
        for _ in 0..<10000 {
            if model.importing == nil { return }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        fatalError("File import did not finish")
    }

    static func makePDF(_ count: Int, width: Int) throws -> Data {
        let pdf = PDFDocument()
        for n in 0..<count {
            let page = PDFPage()
            page.setBounds(CGRect(x: 0, y: 0, width: width + n, height: 800), for: .mediaBox)
            pdf.insert(page, at: n)
        }
        return pdf.dataRepresentation()!
    }

    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func file(_ name: String) -> URL { dir.appendingPathComponent(name) }
        func drop(_ urls: [URL]) -> [NSItemProvider] { urls.map { NSItemProvider(object: $0 as NSURL) } }
        let sample = URL(fileURLWithPath: "Tests/Acceptance-5-pages.pdf")
        let info = NSPrintInfo(dictionary: [:])
        var submissions: [[Int]] = []
        let original = PDFDocument(url: sample)!
        let contents = (0..<5).map { original.page(at: $0)!.string ?? "" }
        precondition(Set(contents).count == 5 && !contents.contains(""))
        var verifyFivePageDocuments = false
        var cancel = false
        var wordCount = 0
        let word = try makePDF(2, width: 501)
        let model = PrintModel(defaults: UserDefaults(suiteName: UUID().uuidString)!, convertWord: { _ in
            wordCount += 1
            return word
        }, submit: { batch, _, previous, _ in
            if cancel { return nil }
            if let previous { precondition(previous === info) }
            // Round-trip the actual front and back PDFs through PDFKit.
            let sent = PDFDocument(data: batch.dataRepresentation()!)!
            if verifyFivePageDocuments {
                let expected = previous == nil ? [contents[0],contents[2],contents[4]] : [contents[1],contents[3],""]
                for index in 0..<sent.pageCount {
                    let text = sent.page(at: index)!.string ?? ""
                    precondition(text == expected[index % 3], "Incorrect PDF contents at page \(index + 1)")
                }
            }
            submissions.append((0..<sent.pageCount).map {
                Int(sent.page(at: $0)!.bounds(for: .mediaBox).width.rounded())
            })
            return info
        })
        let profile = Profile(reload: Reload(), reverse: true, rotateForBook: false, printerName: "Test")
        model.apply(profile)
        precondition(model.acceptDrop(drop([sample])))
        precondition(!model.acceptDrop(drop([sample])))
        try await waitForImport(model)
        precondition(model.document?.pageCount == 5 && model.canOpen)
        model.customRange = true
        precondition(model.printAction == nil)
        model.rangeText = "3,3"
        precondition(model.printAction == .single && !model.needsExitConfirmation)
        model.previewing = true
        precondition(model.printAction == nil)
        model.printBatch(front: true)
        model.previewing = false
        model.message = "Test alert"
        precondition(model.printAction == nil)
        model.message = nil
        model.calibrating = true
        precondition(model.printAction == nil)
        model.calibrating = false
        precondition(submissions.isEmpty)
        model.printBatch(front: true)
        precondition(model.stage == .complete && model.printAction == nil && !model.needsExitConfirmation)
        model.printBatch(front: true)
        model.printBatch(front: false)
        precondition(submissions.count == 1 && submissions[0].count == 1 && !model.gate.busy)
        model.printAgain()
        model.rangeText = "1-3,5"
        precondition(model.printAction == .fronts)
        print("PASS single selection, invalid input, modal guards and no repeated submission")
        model.exported = "previous export"
        cancel = true
        model.printBatch(front: true)
        precondition(model.stage == .ready && !model.gate.busy)
        cancel = false
        model.printBatch(front: true)
        precondition(model.stage == .reload && model.gate.busy)
        precondition(model.needsExitConfirmation && model.printAction == .backs)
        model.printBatch(front: true)
        precondition(submissions.count == 2)
        precondition(!model.acceptDrop(drop([sample])) && !model.gate.acquire("wireless"))
        model.goHome()
        model.nextStack()
        precondition(model.stage == .reload && model.document != nil)
        cancel = true
        model.printBatch(front: false)
        precondition(model.stage == .reload && model.gate.busy)
        cancel = false
        model.printBatch(front: false)
        precondition(model.stage == .complete && !model.gate.busy)
        model.printAgain()
        precondition(model.stage == .ready && model.pages.count == 4 && model.document != nil)
        model.printBatch(front: true)
        model.printBatch(front: false)
        model.goHome()
        precondition(model.document == nil && model.stage == .ready && model.canOpen)
        precondition(model.fileName.isEmpty && model.pages.isEmpty && model.rangeText.isEmpty)
        precondition(!model.customRange && model.exported == nil && model.profile?.reverse == true)
        precondition(model.acceptDrop(drop([sample])))
        try await waitForImport(model)
        precondition(model.pages.count == 5 && model.rangeError == nil)
        model.printBatch(front: true)
        model.endJob()
        precondition(!model.gate.busy && model.document == nil)
        print("PASS Smart Duplex Printing: front/back cancellation, reload lock, print again, home, re-drop and end job")

        let first = file("Document 1.pdf"), second = file("Document 2.DOCX"), third = file("Document 10.pdf")
        try makePDF(3, width: 401).write(to: first)
        try makePDF(1, width: 601).write(to: third)
        precondition(model.acceptDrop(drop([third, second, first])))
        try await waitForImport(model)
        precondition(model.combined && wordCount == 1 && model.pages.count == 6)
        precondition(model.parts.map(\.name) == [first,second,third].map(\.lastPathComponent))
        model.reloadAll = false
        precondition(model.plan.fronts == [.source(1),.source(3),.source(4),.source(6)])
        precondition(model.plan.backs == [.placeholder(backOf: 6),.source(5),.placeholder(backOf: 3),.source(2)])
        precondition(model.plan.setAside == nil && model.plan.sheetCount == 4)
        model.printBatch(front: true)
        precondition(submissions.last == [401,403,501,601])
        model.printBatch(front: false)
        precondition(submissions.last == [601,502,403,402])
        model.reverse = false
        model.printAgain()
        model.printBatch(front: true)
        model.printBatch(front: false)
        precondition(submissions.last == [402,403,502,601])
        model.goHome()
        print("PASS 3+2+1 pages: independent fronts, multiple feed marks, both back orders, simulated Word conversion")

        let single = try makePDF(1, width: 410)
        let many = (1...123).map { file("Sample \($0).pdf") }
        for url in many { try single.write(to: url) }
        submissions = []
        precondition(model.acceptDrop(drop(many.reversed())))
        var seen: [String] = []
        for count in [50,50,23] {
            try await waitForImport(model)
            precondition(model.plan.sheetCount == count && model.plan.backs.isEmpty)
            precondition(model.printAction == .single && model.needsExitConfirmation == !model.pending.isEmpty)
            seen.append(contentsOf: model.parts.map(\.name))
            if !model.pending.isEmpty {
                precondition(!model.acceptDrop(drop([sample])))
                model.goHome()
                precondition(model.document != nil && !model.pending.isEmpty)
            }
            model.printBatch(front: true)
            precondition(model.stage == .complete && !model.gate.busy)
            if !model.pending.isEmpty { model.nextStack() }
        }
        precondition(seen == many.map(\.lastPathComponent) && submissions.map(\.count) == [50,50,23])
        model.goHome()
        print("PASS 123 dragged one-page PDFs: 50 + 50 + 23 sheets, no missing files, duplicates or unnecessary backs")

        submissions = []
        verifyFivePageDocuments = true
        let multi = Array(many.prefix(101))
        let fivePages = try Data(contentsOf: sample)
        for url in multi { try fivePages.write(to: url) }
        precondition(model.acceptDrop(drop(multi.reversed())))
        seen = []
        for count in [16,16,16,16,16,16,5] {
            try await waitForImport(model)
            precondition(model.parts.count == count && model.plan.sheetCount == count * 3)
            seen.append(contentsOf: model.parts.map(\.name))
            model.printBatch(front: true)
            precondition(model.stage == .reload)
            model.nextStack()
            precondition(model.stage == .reload && model.importing == nil)
            model.printBatch(front: false)
            precondition(model.stage == .complete && !model.gate.busy)
            if !model.pending.isEmpty { model.nextStack() }
        }
        precondition(seen == multi.map(\.lastPathComponent) && submissions.count == 14)
        precondition(submissions.flatMap { $0 }.count == 606)
        model.goHome()
        print("PASS 101 dragged five-page PDFs: 505 source pages, 303 sheets, 7 stacks, 14 PDF passes")

        verifyFivePageDocuments = false
        let wide = file("a.pdf"), huge = file("b.pdf")
        try makePDF(2, width: 900).write(to: wide)
        try makePDF(103, width: 410).write(to: huge)
        try single.write(to: file("c.pdf"))
        model.open([wide, file("c.pdf")])
        try await waitForImport(model)
        precondition(model.document?.pageCount == 2 && model.pending.count == 1)
        model.endJob()
        model.open([wide, huge, file("c.pdf")])
        try await waitForImport(model)
        precondition(model.document?.pageCount == 2 && model.pending.count == 2)
        model.printBatch(front: true)
        model.printBatch(front: false)
        model.nextStack()
        try await waitForImport(model)
        precondition(model.document?.pageCount == 103 && model.pending.count == 1)
        model.endJob()
        precondition(model.document == nil && model.pending.isEmpty && model.canOpen)
        model.open([file("missing.pdf"),file("invalid.txt"),third])
        try await waitForImport(model)
        precondition(model.message?.contains("missing.pdf") == true && model.message?.contains("invalid.txt") == true)
        precondition(model.fileName == third.lastPathComponent && model.document?.pageCount == 1)
        model.goHome()
        precondition(model.acceptDrop([NSItemProvider()] + drop([third])))
        try await waitForImport(model)
        precondition(model.message != nil && model.document?.pageCount == 1)
        model.message = nil
        model.printBatch(front: true)
        precondition(model.stage == .complete && model.acceptDrop(drop([first])))
        try await waitForImport(model)
        precondition(model.stage == .ready && model.document?.pageCount == 3)
        model.goHome()
        model.open(many)
        model.cancelImport()
        try await waitForImport(model)
        precondition(model.canOpen && model.document == nil && model.pending.isEmpty)
        print("PASS large document, invalid inputs, cancel batch and return home")
    }
}
