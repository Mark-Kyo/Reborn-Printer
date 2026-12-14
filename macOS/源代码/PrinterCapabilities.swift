import Foundation

enum PrintColor: String {
    case monochrome, color
}

// Some older drivers use a PPD option as well as the standard IPP keyword.
// Only use choices actually listed for a known color control on this queue.
struct DriverColorOption: Hashable {
    let key: String
    let mono: String
    let color: String
    let selected: PrintColor?

    static func parse(_ listing: String) -> Self? {
        let keys = ["colormodel", "colormode", "brmonocolor", "hpcolormode", "selectcolor", "outputmode", "cncolormode"]
        let mono = ["gray", "grey", "grayscale", "greyscale", "monochrome", "mono", "black", "blackonly", "bw", "k"]
        let color = ["rgb", "srgb", "color", "colour", "fullcolor", "cmyk", "cmy", "adobergb", "auto"]
        for line in listing.split(whereSeparator: \.isNewline) {
            guard let colon = line.lastIndex(of: ":"),
                  let raw = line[..<colon].split(separator: "/").first,
                  keys.contains(raw.lowercased()) else { continue }
            let choices = line[line.index(after: colon)...].split(whereSeparator: \.isWhitespace)
            let values = choices.map { String($0.drop(while: { $0 == "*" })) }
            func match(_ names: [String]) -> String? {
                for name in names {
                    if let found = values.first(where: { $0.lowercased() == name }) { return found }
                }
                return nil
            }
            guard let gray = match(mono), let rgb = match(color) else { continue }
            let active = choices.first(where: { $0.hasPrefix("*") })?.dropFirst().lowercased() ?? ""
            return Self(key: String(raw), mono: gray, color: rgb,
                        selected: mono.contains(active) ? .monochrome : color.contains(active) ? .color : nil)
        }
        return nil
    }
}

struct PrinterCapabilities: Hashable {
    let duplex: DuplexSupport
    let supportsColor: Bool
    let ppm: Int?
    let colorPPM: Int?
    let defaultColor: PrintColor
    let driver: DriverColorOption?

    init(modes: [String] = [], flag: Bool? = nil, queueColor: Bool = false,
         preferred: String? = nil, driver: DriverColorOption? = nil,
         ppm: Int? = nil, colorPPM: Int? = nil, duplex: DuplexSupport = DuplexSupport()) {
        self.duplex = duplex
        self.ppm = ppm
        self.colorPPM = colorPPM
        // Explicit queue restrictions take precedence over model/PPD hints.
        let onlyGray = !modes.isEmpty && modes.allSatisfy { ["monochrome", "bi-level", "process-monochrome"].contains($0) }
        supportsColor = flag != false && !onlyGray && (modes.contains("color") || flag == true || queueColor || driver != nil)
        self.driver = supportsColor ? driver : nil
        let fallback = driver?.selected ?? .color
        defaultColor = supportsColor ? (preferred.flatMap(PrintColor.init(rawValue:)) ?? fallback) : .monochrome
    }

    func resolveColor(_ raw: String?) throws -> PrintColor {
        guard let raw, raw != "auto" else { return defaultColor }
        guard let mode = PrintColor(rawValue: raw), mode == .monochrome || supportsColor else { throw JobFailure.color }
        return mode
    }

    var summary: String {
        let color = supportsColor ? tr("彩色", "Color") : tr("黑白", "Black & White")
        let sides = duplex.automatic ? tr("自动双面", "Automatic duplex") : tr("手动双面", "Manual duplex")
        return color + " · " + sides
    }

    // Read the effective Mac queue off the main thread. This never changes jobs
    // or preferences. Never infer color from paper types or model names.
    static func read(queue: String, queueColor: Bool, queueDuplex: Bool = false) -> Self {
        let attrs = rbPrinterAttributes(queue)
        defer { if let attrs { ippDelete(attrs) } }
        func keywords(_ key: String) -> [String] {
            guard let attrs, let item = ippFindAttribute(attrs, key, IPP_TAG_KEYWORD) else { return [] }
            return (0..<ippGetCount(item)).compactMap { i in
                ippGetString(item, i, nil).map { String(cString: $0) }
            }
        }
        func speed(_ key: String) -> Int? {
            guard let attrs, let item = ippFindAttribute(attrs, key, IPP_TAG_INTEGER) else { return nil }
            let value = Int(ippGetInteger(item, 0))
            return value >= 0 ? value : nil
        }
        let flag = attrs.flatMap { ippFindAttribute($0, "color-supported", IPP_TAG_BOOLEAN) }.map { ippGetBoolean($0, 0) != 0 }
        let modes = keywords("print-color-mode-supported")
        let preferred = keywords("print-color-mode-default").first
        let sides = keywords("sides-supported")
        let listing = (flag != false || sides.isEmpty || sides.count > 1) ? driverListing(queue: queue) : ""
        let driver = DriverColorOption.parse(listing)
        let duplex = DuplexSupport(advertised: sides, listing: listing, queueDuplex: queueDuplex)
        return Self(modes: modes, flag: flag, queueColor: queueColor, preferred: preferred, driver: driver,
                    ppm: speed("pages-per-minute"), colorPPM: speed("pages-per-minute-color"), duplex: duplex)
    }

    private static func driverListing(queue: String) -> String {
        let command = Process(), pipe = Pipe()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/lpoptions")
        command.arguments = ["-p", queue, "-l"]
        command.standardOutput = pipe
        command.standardError = FileHandle.nullDevice
        do { try command.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
