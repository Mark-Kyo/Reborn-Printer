import AppKit
import PDFKit

struct Printer: Hashable, Identifiable {
    var id: String
    var name: String
    var isDefault = false
    var queueColor = false
    var queueDuplex = false
    var capabilities = PrinterCapabilities()
    enum Status { case ready, paused, offline, unavailable, unknown }
    var status: Status = .unknown
    var connected: Bool { status == .ready || status == .paused || status == .unavailable }
    func readCapabilities() -> PrinterCapabilities {
        PrinterCapabilities.read(queue: id, queueColor: queueColor, queueDuplex: queueDuplex)
    }
    func matches(_ profile: Profile?) -> Bool {
        profile?.printerName == name || profile?.printerName == id
    }
}

enum JobFailure: String, Error {
    case invalid, busy, failed, missing, range, calibration, pending, stopped, color, sides, copies, expired
}

protocol Spooler {
    func submit(_ data: Data, title: String, copies: Int, color: PrintColor, sides: PrintSides) throws -> Int32
    func state(_ job: Int32) -> Int
    func cancel(_ job: Int32) -> Bool
}

struct MacSpooler: Spooler {
    let printer: Printer
    func options(copies: Int, color: PrintColor, sides: PrintSides = .single) throws -> [String: String] {
        let mode = try printer.capabilities.resolveColor(color.rawValue)
        var result = ["media": "A4", "outputorder": "normal",
                      "number-up": "1", "fit-to-page": "true", "copies": String(copies),
                      "print-color-mode": mode.rawValue]
        try printer.capabilities.duplex.configure(sides, in: &result)
        if let driver = printer.capabilities.driver {
            result[driver.key] = mode == .color ? driver.color : driver.mono
        }
        return result
    }

    func submit(_ data: Data, title: String, copies: Int, color: PrintColor, sides: PrintSides) throws -> Int32 {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent("job.pdf")
        try data.write(to: file, options: .atomic)
        var opts: UnsafeMutablePointer<cups_option_t>?
        var count: Int32 = 0
        defer { cupsFreeOptions(count, opts) }
        for (key, value) in try options(copies: copies, color: color, sides: sides) {
            count = cupsAddOption(key, value, count, &opts)
        }
        let id = cupsPrintFile(printer.id, file.path, title, count, opts)
        guard id > 0 else { throw JobFailure.failed }
        return id
    }
    func state(_ job: Int32) -> Int { Int(rbJobState(printer.id, job)) }
    func cancel(_ job: Int32) -> Bool { cupsCancelJob2(nil, printer.id, job, 0).rawValue == 0 }
}

// One reservation across desktop printing, calibration, AirPrint and the mobile page.
// Hold no lock during modal panels, PDF rendering or CUPS calls.
final class PrintGate {
    private let lock = NSLock()
    private var owner: String?
    var busy: Bool { lock.withLock { owner != nil } }
    func acquire(_ key: String) -> Bool {
        lock.withLock {
            guard owner == nil else { return false }
            owner = key
            return true
        }
    }
    func release(_ key: String) {
        lock.withLock { if owner == key { owner = nil } }
    }
}

func checkedPDF(_ data: Data) throws -> PDFDocument {
    guard data.starts(with: "%PDF-".utf8), let pdf = PDFDocument(data: data),
          !pdf.isLocked, pdf.allowsPrinting, (1...300).contains(pdf.pageCount) else { throw JobFailure.invalid }
    for i in 0..<pdf.pageCount {
        guard let p = pdf.page(at: i) else { throw JobFailure.invalid }
        let size = p.bounds(for: .mediaBox).size
        guard (1...14400).contains(size.width), (1...14400).contains(size.height) else { throw JobFailure.invalid }
    }
    return pdf
}

// Access exclusively on the serial print worker.
final class WebJobs {
    let spool: Spooler
    let gate: PrintGate
    let printer: Printer
    var profile: Profile?
    private struct Back {
        let key: String
        let front: Int32
        let data: Data
        let reload: Reload
        let color: PrintColor
        let trial: Cached?
    }

    // References never leave the paired session. Keep at most two PDFs in RAM.
    private struct Cached {
        let pdf: Data
        let remaining: [String:String]?
        let calibration: Profile?
    }
    private var store = [String:Cached]()
    private var order = [String]()
    private let worker: DispatchQueue?
    private func forget(_ id: String) {
        store[id] = nil
        order.removeAll { $0 == id }
    }
    private func cache(_ source:Cached) -> String {
        while order.count >= 2 { forget(order[0]) }
        let id = UUID().uuidString
        order.append(id)
        store[id] = source
        worker?.asyncAfter(deadline:.now()+1800) { [weak self] in self?.forget(id) }
        return id
    }
    private func completed(_ trial:Cached?) -> [String:Any] {
        guard let trial, let rest = trial.remaining else { return ["ok":true] }
        return ["resume":cache(trial),"remaining":Int(rest["copies"] ?? "") ?? 0]
    }
    private var pending: Back?
    var changed: (Bool) -> Void = { _ in }
    var waiting: Bool { pending != nil }
    init(_ spool: Spooler, _ gate: PrintGate, _ printer: Printer, _ profile: Profile?, worker: DispatchQueue? = nil) {
        self.worker = worker
        self.spool = spool
        self.gate = gate
        self.printer = printer
        self.profile = profile
    }
    func reset() {
        if let back = pending {
            pending = nil
            gate.release(back.key)
            changed(false)
        }
    }
    func action(_ route: String, _ data: Data, _ params: [String: String]) throws -> [String: Any] {
        let calibrated = printer.matches(profile)
        switch route {
        case "info":
            return ["printer":printer.name, "calibrated":calibrated, "waiting":waiting,
                    "sides":printer.capabilities.duplex.modes.map(\.rawValue),
                    "colorSupported":printer.capabilities.supportsColor, "colorDefault":printer.capabilities.defaultColor.rawValue]
        case "inspect":
            let count = try checkedPDF(data).pageCount
            let id = cache(Cached(pdf:data, remaining:nil, calibration:nil))
            return ["pages": count, "file": id]
        case "release":
            if let id = params["file"] { forget(id) }
            return ["ok":true]
        case "continue":
            guard let id = params["resume"], let item = store[id], let rest = item.remaining else { throw JobFailure.expired }
            if rest["mode"] == "manual" && item.calibration != profile { throw JobFailure.calibration }
            let result = try action("print", item.pdf, rest)
            forget(id)
            return result
        case "status", "back", "cancel":
            guard let back = pending, params["job"] == back.key else { throw JobFailure.missing }
            if route == "cancel" { reset(); return ["ok":true] }
            let state = spool.state(back.front)
            if route == "status" {
                return ["state":state, "up":back.reload.face == .up, "near":back.reload.edge == .near]
            }
            guard state == 9 || state == 0 else {
                throw (state == 7 || state == 8) ? JobFailure.stopped : JobFailure.pending
            }
            _ = try spool.submit(back.data, title:"Reborn Printer · Web B", copies:1, color:back.color, sides:.single)
            reset()
            return completed(back.trial)
        case "print":
            let mode = params["mode"] ?? ""
            guard ["single","duplex","manual","automatic"].contains(mode),
                  ["top","left","long","short"].contains(params["edge"] ?? "left") else { throw JobFailure.invalid }
            let digits = params["copies"] ?? "1"
            guard digits.count <= 2, digits.allSatisfy({ ("0"..."9").contains($0) }),
                  let copies = Int(digits), (1...99).contains(copies),
                  ["0","1"].contains(params["proof"] ?? "0"),
                  ["0","1"].contains(params["collate"] ?? "1") else { throw JobFailure.copies }
            let source: Data
            if let id = params["file"] {
                guard let item = store[id], item.remaining == nil else { throw JobFailure.expired }
                source = item.pdf
            } else { source = data }
            let color = try printer.capabilities.resolveColor(params["color"])
            let key = UUID().uuidString
            guard gate.acquire(key) else { throw JobFailure.busy }
            defer { if pending == nil { gate.release(key) } }
            let pdf = try checkedPDF(source)
            let selection = params["range"] ?? ""
            let pages: IndexSet
            guard let filter = PageFilter(rawValue:params["filter"] ?? (selection.isEmpty ? "all" : "range")) else { throw JobFailure.range }
            do { pages = try filter.select(selection, count:pdf.pageCount) }
            catch { throw JobFailure.range }
            guard let first = pages.first, let page = pdf.page(at:first-1) else { throw JobFailure.range }
            let duplex = printer.capabilities.duplex
            var kind = PrintKind.single
            var sides = PrintSides.single
            let edge = params["edge"]
            if pages.count > 1 && mode != "single" {
                if mode == "automatic" || (mode == "duplex" && duplex.automatic) {
                    guard duplex.automatic else { throw JobFailure.sides }
                    kind = .automatic
                    if edge == "long" { sides = .long }
                    else if edge == "short" { sides = .short }
                    else if let edge { sides = (edge == "top") != isLandscape(page) ? .short : .long }
                    else { sides = duplex.modes[1] }
                    guard duplex.modes.contains(sides) else { throw JobFailure.sides }
                } else {
                    guard ["top","left"].contains(edge ?? "left") else { throw JobFailure.sides }
                    guard calibrated else { throw JobFailure.calibration }
                    kind = .manual
                }
            }
            var trial: Cached?
            if params["proof"] == "1" && copies > 1 {
                var rest = params
                rest["proof"] = "0"
                rest["copies"] = String(copies-1)
                rest["file"] = nil
                rest["mode"] = kind.rawValue
                rest["color"] = color.rawValue
                trial = Cached(pdf:source,remaining:rest,calibration:profile)
            }
            let flip = (edge == "top") != isLandscape(page)
            let plan = PrintPlan(pages:pages, reverse:profile?.reverse ?? false,
                                 rotate:(profile?.rotateForBook ?? false) != flip, reloadAll:true,
                                 kind:kind, copies:trial == nil ? copies : 1, collate:params["collate"] != "0")
            guard let output = try makeBatch(from:pdf,pages:plan.fronts,markBlanks:kind != .automatic).dataRepresentation()
            else { throw JobFailure.invalid }
            let result: [String:Any]
            if plan.needsBacks, let profile {
                guard let backs = try makeBatch(from:pdf, pages:plan.backs, rotate:plan.rotate).dataRepresentation()
                else { throw JobFailure.invalid }
                let front = try spool.submit(output,title:"Reborn Printer · Web A",copies:1,color:color,sides:.single)
                pending = Back(key:key,front:front,data:backs,reload:profile.reload,color:color,trial:trial)
                changed(true)
                result = ["job":key]
            } else {
                _ = try spool.submit(output, title:"Reborn Printer · Web", copies:1, color:color, sides:sides)
                if let id = params["file"] { forget(id) }
                return completed(trial)
            }
            if let id = params["file"] { forget(id) }
            return result
        default: throw JobFailure.missing
        }
    }
}
