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
    case invalid, busy, failed, missing, range, calibration, pending, stopped, color, sides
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
    }
    private var pending: Back?
    var changed: (Bool) -> Void = { _ in }
    var waiting: Bool { pending != nil }
    init(_ spool: Spooler, _ gate: PrintGate, _ printer: Printer, _ profile: Profile?) {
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
        case "inspect": return ["pages":try checkedPDF(data).pageCount]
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
            return ["ok":true]
        case "print":
            guard ["single","duplex"].contains(params["mode"] ?? ""),
                  ["top","left","long","short"].contains(params["edge"] ?? "left") else { throw JobFailure.invalid }
            let color = try printer.capabilities.resolveColor(params["color"])
            let key = UUID().uuidString
            guard gate.acquire(key) else { throw JobFailure.busy }
            defer { if pending == nil { gate.release(key) } }
            let pdf = try checkedPDF(data)
            let selection = params["range"] ?? ""
            let pages: IndexSet
            do { pages = try selectedPages(selection.isEmpty ? nil : selection, pageCount:pdf.pageCount) }
            catch { throw JobFailure.range }
            guard let first = pages.first, let page = pdf.page(at:first-1) else { throw JobFailure.range }
            let duplex = printer.capabilities.duplex
            var sides = PrintSides.single
            if params["mode"] == "duplex", pages.count > 1, duplex.automatic {
                let edge = params["edge"]
                if edge == "long" { sides = .long }
                else if edge == "short" { sides = .short }
                else if let edge { sides = (edge == "top") != isLandscape(page) ? .short : .long }
                else { sides = duplex.modes[1] }
                guard duplex.modes.contains(sides) else { throw JobFailure.sides }
            } else if params["mode"] == "duplex" && pages.count > 1 {
                guard ["top","left"].contains(params["edge"] ?? "left") else { throw JobFailure.sides }
                guard calibrated, let profile else { throw JobFailure.calibration }
                let flip = (params["edge"] == "top") != isLandscape(page)
                let plan = PrintPlan(pages: pages, reverse: profile.reverse, rotate: profile.rotateForBook != flip, reloadAll:true)
                guard let fronts = try makeBatch(from:pdf, pages:plan.fronts).dataRepresentation(),
                      let backs = try makeBatch(from:pdf, pages:plan.backs, rotate:plan.rotate).dataRepresentation()
                else { throw JobFailure.invalid }
                let front = try spool.submit(fronts, title:"Reborn Printer · Web A", copies:1, color:color, sides:.single)
                pending = Back(key:key, front:front, data:backs, reload:profile.reload, color:color)
                changed(true)
                return ["job":key]
            }
            guard let output = try makeBatch(from:pdf, pages:pages.map(BatchPage.source)).dataRepresentation() else { throw JobFailure.invalid }
            _ = try spool.submit(output, title:"Reborn Printer · Web", copies:1, color:color, sides:sides)
            return ["ok":true]
        default: throw JobFailure.missing
        }
    }
}
