import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum Stage {
    case ready, reload, complete
}

enum PrintAction {
    case single, fronts, backs

    var title: String {
        switch self {
        case .single: return tr("打印", "Print")
        case .fronts: return tr("打印正面", "Print Fronts")
        case .backs: return tr("打印背面", "Print Backs")
        }
    }
}

enum Calibration {
    case front, reload, result
}

@MainActor
final class PrintModel: ObservableObject {
    @Published var stage: Stage = .ready
    @Published var document: PDFDocument?
    @Published var fileName = ""
    @Published var importing: String?
    @Published var previewing = false
    @Published var customRange = false { didSet { updateSelection() } }
    @Published var rangeText = "" { didSet { updateSelection() } }
    @Published private(set) var pages = IndexSet()
    @Published private(set) var rangeError: String?
    @Published var edge: BindingEdge = .left
    @Published var reverse = false
    @Published var rotate = false
    @Published var reloadAll = true
    let gate = PrintGate()
    @Published var profile: Profile?
    @Published var calibrating = false
    @Published var calibration: Calibration = .front
    @Published var reload = Reload()
    @Published var backOnOne = "A"
    @Published var match = true
    @Published var message: String?
    @Published var exported: String?

    private var frontInfo: NSPrintInfo?
    private var calibrationFrontInfo: NSPrintInfo?

    @Published private(set) var parts: [DocumentPart] = []
    @Published private(set) var pending: ArraySlice<URL> = []
    @Published private(set) var submitting = false
    private var buffered: PDFDocument?
    private var importTask: Task<Void, Never>?
    private let convertWord: (URL) async throws -> Data
    private let defaults: UserDefaults
    typealias Submitter = (PDFDocument, String, NSPrintInfo?, String?) throws -> NSPrintInfo?
    private let submit: Submitter

    init(defaults: UserDefaults = .standard, convertWord: @escaping (URL) async throws -> Data = WordImporter.convert,
         submit: Submitter? = nil) {
        self.defaults = defaults
        self.convertWord = convertWord
        self.submit = submit ?? PrintModel.systemSubmit
        if defaults === UserDefaults.standard, defaults.data(forKey:"calibration") == nil,
           let old = defaults.persistentDomain(forName:"local.duplexassistant.mac")?["calibration"] as? Data,
           (try? JSONDecoder().decode(Profile.self,from:old)) != nil { defaults.set(old,forKey:"calibration") }
        if let data = defaults.data(forKey: "calibration"),
           let saved = try? JSONDecoder().decode(Profile.self, from: data) {
            apply(saved)
        }
    }

    var combined: Bool { parts.count > 1 }
    var canNavigate: Bool { stage != .reload && !calibrating && importing == nil && !previewing && !submitting }
    var canOpen: Bool { canNavigate && pending.isEmpty }

    var printAction: PrintAction? {
        guard document != nil, !pages.isEmpty, !calibrating, !previewing,
              !submitting, importing == nil, message == nil else { return nil }
        switch stage {
        case .ready: return plan.needsBacks ? .fronts : .single
        case .reload: return .backs
        case .complete: return nil
        }
    }

    var needsExitConfirmation: Bool { stage == .reload || !pending.isEmpty }

    private func updateSelection() {
        exported = nil
        do {
            pages = try selectedPages(customRange && !combined ? rangeText : nil, pageCount: document?.pageCount ?? 0)
            rangeError = nil
        } catch {
            pages = []
            rangeError = error.localizedDescription
        }
    }

    var plan: PrintPlan {
        let landscape = pages.first.flatMap { document?.page(at: $0 - 1) }.map(isLandscape) ?? false
        let flipOppositeEdge = (edge == .top) != landscape
        return PrintPlan(pages: pages, reverse: reverse,
                         rotate: rotate != flipOppositeEdge, reloadAll: reloadAll,
                         fileEnds: combined ? IndexSet(parts.map { $0.pages.upperBound }) : [])
    }

    func choose() {
        guard canOpen else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf] + ["docx", "doc"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { open(panel.urls) }
    }

    @discardableResult
    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard canOpen, !providers.isEmpty else { return false }
        importing = tr("正在读取文件…", "Reading files…")
        importTask = Task {
            var files: [URL] = []
            for provider in providers {
                if let url = await provider.droppedFile() { files.append(url) }
                if Task.isCancelled { break }
            }
            await prepare(files, unreadable: providers.count - files.count)
        }
        return true
    }

    func open(_ urls: [URL]) {
        guard canOpen else {
            message = tr("请先完成当前任务或返回首页。","Finish the current task or return home first.")
            return
        }
        guard !urls.isEmpty else { return }
        importing = tr("正在读取文件…", "Reading files…")
        importTask = Task { await prepare(urls) }
    }

    private func prepare(_ urls: [URL], unreadable: Int = 0) async {
        pending = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }[...]
        await loadStack(unreadable: unreadable)
    }

    func nextStack() {
        guard stage == .complete, !pending.isEmpty, canNavigate else { return }
        importing = tr("正在准备下一组…", "Preparing next stack…")
        importTask = Task { await loadStack() }
    }

    func cancelImport() {
        importTask?.cancel()
    }

    // Only the current stack and at most one look-ahead PDF are opened. The
    // remaining files stay as URLs, including Word files awaiting conversion.
    private func loadStack(unreadable: Int = 0) async {
        defer { importing = nil; importTask = nil }
        var stack = DocumentStack()
        var failures: [String] = []
        if unreadable > 0 {
            failures.append(tr("有 \(unreadable) 个文件无法读取，请用「选择文件」打开。","Could not read \(unreadable) dropped file(s). Try Choose Files."))
        }
        while !stack.isFull, let url = pending.first, !Task.isCancelled {
            let name = url.lastPathComponent
            importing = tr("正在准备「\(name)」","Preparing “\(name)”")
            await Task.yield()
            if Task.isCancelled { break }
            do {
                let pdf: PDFDocument
                if let buffered { pdf = buffered; self.buffered = nil }
                else { pdf = try await readDocument(url) }
                if try !stack.append(pdf, name: name) {
                    buffered = pdf
                    break
                }
            } catch {
                failures.append("“\(name)”  " + error.localizedDescription)
            }
            pending = pending.dropFirst()
        }
        if Task.isCancelled {
            clearJob()
            return
        }
        if let pdf = stack.document {
            resetPass()
            parts = stack.parts
            document = pdf
            fileName = combined ? tr("合并打印 · \(parts.count) 份文档","Combined · \(parts.count) files") + ".pdf" : parts[0].name
            customRange = false
            rangeText = ""
        } else if stage == .complete {
            clearJob()
        }
        if !failures.isEmpty {
            let summary = failures.prefix(3).joined(separator: "\n")
            let more = failures.count > 3 ? tr("\n另有 \(failures.count - 3) 项。","\nPlus \(failures.count - 3) more.") : ""
            message = tr("以下文件未加入打印，请核对文件后再打印。","These files were skipped. Check the selection before printing.") + "\n" + summary + more
        }
    }

    private func readDocument(_ url: URL) async throws -> PDFDocument {
        let pdf: PDFDocument?
        switch url.isFileURL ? url.pathExtension.lowercased() : "" {
        case "pdf":
            pdf = PDFDocument(url: url)
        case "doc", "docx":
            pdf = PDFDocument(data: try await convertWord(url))
        default:
            throw ImportFailure(reason: tr("请选择 PDF、DOCX 或 DOC 文件。","Choose a PDF, DOCX or DOC file."))
        }
        guard let pdf else { throw PrintProblem.invalidPDF }
        if pdf.isLocked {
            let alert = NSAlert()
            alert.messageText = tr("此 PDF 需要密码","This PDF requires a password")
            alert.informativeText = url.lastPathComponent
            alert.addButton(withTitle: tr("解锁","Unlock"))
            alert.addButton(withTitle: tr("跳过","Skip"))
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 26))
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else {
                throw ImportFailure(reason: tr("已跳过加密文件。","Skipped encrypted file."))
            }
            guard pdf.unlock(withPassword: field.stringValue) else {
                throw ImportFailure(reason: tr("PDF 密码不正确。","Incorrect PDF password."))
            }
        }
        guard pdf.pageCount > 0 else { throw PrintProblem.invalidPDF }
        guard pdf.allowsPrinting else { throw PrintProblem.printingRestricted }
        return pdf
    }

    private struct ImportFailure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    private func resetPass() {
        gate.release("local")
        stage = .ready
        frontInfo = nil
    }

    func printAgain() {
        guard stage == .complete, canNavigate else { return }
        resetPass()
    }

    func goHome() {
        guard canOpen else { return }
        clearJob()
    }

    func endJob() {
        guard !calibrating, !previewing, !submitting, importing == nil else { return }
        clearJob()
    }

    private func clearJob() {
        resetPass()
        document = nil
        fileName = ""
        parts = []
        pending = []
        buffered = nil
        customRange = false
        rangeText = ""
        message = nil
    }

    private(set) var target: Printer?
    func selectTarget(_ next: Printer?) {
        guard canNavigate, target?.id != next?.id else { return }
        target = next
        if let profile, next?.matches(profile) == true { apply(profile) }
        else { reload = Reload(); reverse = false; rotate = false }
    }
    func apply(_ saved: Profile) {
        profile = saved
        reload = saved.reload
        reverse = saved.reverse
        rotate = saved.rotateForBook
    }

    func startCalibration() {
        guard calibrating || (canNavigate && gate.acquire("local")) else { message = busyMessage; return }
        calibration = .front
        calibrationFrontInfo = nil
        calibrating = true
    }

    func printCalibration(front: Bool) {
        do {
            let document = try makeCalibration(front: front)
            let settings = try submit(document, front ? tr("校准 · 正面","Calibration · Front") : tr("校准 · 背面","Calibration · Back"),
                                      front ? nil : calibrationFrontInfo, target?.name)
            guard let settings else { return }
            if front {
                calibrationFrontInfo = settings
                calibration = .reload
            } else {
                backOnOne = "A"
                match = true
                calibration = .result
            }
        } catch { message = error.localizedDescription }
    }

    func finishCalibration() {
        let saved = Profile(reload: reload, reverse: backOnOne == "B", rotateForBook: !match,
                            printerName: calibrationFrontInfo?.printer.name ?? "")
        if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: "calibration")
        }
        apply(saved)
        calibrating = false
        gate.release("local")
    }

    var busyMessage:String { tr("请先完成无线打印或回纸。","Finish the wireless job or reload the paper first.") }

    func printBatch(front: Bool) {
        guard let document, let action = printAction, front == (action != .backs) else { return }
        let plan = self.plan
        guard !front || gate.acquire("local") else { message = busyMessage; return }
        submitting = true
        defer { submitting = false; if stage != .reload { gate.release("local") } }
        do {
            let pages = front ? plan.fronts : plan.backs
            let part = try makeBatch(from: document, pages: pages, rotate: !front && plan.rotate)
            let name = action == .single ? fileName : fileName + (front ? tr(" · 正面"," · Front") : tr(" · 背面"," · Back"))
            guard let settings = try submit(part, name, front ? nil : frontInfo, target?.name) else { return }
            if front { frontInfo = settings }
            stage = action == .fronts ? .reload : .complete
        } catch { message = error.localizedDescription }
    }

    private static func systemSubmit(_ batch: PDFDocument, name: String, previous: NSPrintInfo?,
                                     preferredPrinter: String?) throws -> NSPrintInfo? {
        let info = (previous ?? NSPrintInfo.shared).copy() as! NSPrintInfo
        if previous == nil, let preferredPrinter, !preferredPrinter.isEmpty,
           let printer = NSPrinter(name: preferredPrinter) {
            info.printer = printer
        }
        if previous == nil, let first = batch.page(at: 0) {
            info.orientation = isLandscape(first) ? .landscape : .portrait
        }
        info.jobDisposition = .spool
        info.dictionary()[NSPrintInfo.AttributeKey.allPages] = true
        guard let operation = batch.printOperation(for: info, scalingMode: .pageScaleDownToFit,
                                                   autoRotate: true) else {
            throw PrintProblem.printSetupFailed
        }
        operation.jobTitle = name
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        guard operation.run(), operation.printInfo.jobDisposition == .spool else { return nil }
        return operation.printInfo.copy() as? NSPrintInfo
    }

    func export() {
        let plan = self.plan
        guard let document, !plan.pages.isEmpty, importing == nil, stage == .ready else { return }
        let panel = NSSavePanel()
        if !plan.needsBacks {
            panel.title = tr("导出 PDF","Export PDF")
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = (fileName as NSString).deletingPathExtension + tr(" - 已选页.pdf"," - Selection.pdf")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                let pdf = try makeBatch(from: document, pages: plan.fronts)
                guard let data = pdf.dataRepresentation() else { throw PrintProblem.saveFailed(url.lastPathComponent) }
                try data.write(to: url, options: .atomic)
                exported = url.lastPathComponent
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch { message = error.localizedDescription }
            return
        }
        panel.title = tr("导出分轮 PDF","Export PDFs")
        panel.nameFieldStringValue = (fileName as NSString).deletingPathExtension + tr(" - 双面打印"," - Duplex")
        panel.message = tr("将创建一个文件夹，存放正面和背面的 PDF。","A new folder will contain the front and back PDFs.")
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        do {
            let fronts = try makeBatch(from: document, pages: plan.fronts)
            let backs = try makeBatch(from: document, pages: plan.backs, rotate: plan.rotate)
            let temporary = folder.deletingLastPathComponent()
                .appendingPathComponent(tr(".双面打印-",".Duplex-") + UUID().uuidString, isDirectory: true)
            let files = FileManager.default
            try files.createDirectory(at: temporary, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: temporary) }
            try write(fronts, as: tr("1 - 正面.pdf","1 - Front.pdf"), in: temporary)
            try write(backs, as: tr("2 - 背面.pdf","2 - Back.pdf"), in: temporary)
            try files.moveItem(at: temporary, to: folder)
            exported = folder.lastPathComponent
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } catch { message = error.localizedDescription }
    }

    private func write(_ document: PDFDocument, as name: String, in folder: URL) throws {
        guard let data = document.dataRepresentation() else { throw PrintProblem.saveFailed(name) }
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }
}
