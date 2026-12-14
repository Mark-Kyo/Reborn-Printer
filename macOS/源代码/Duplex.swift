import Foundation

enum PrintSides: String, CaseIterable {
    case single = "one-sided"
    case long = "two-sided-long-edge"
    case short = "two-sided-short-edge"
}

struct DuplexSupport: Hashable {
    let modes: [PrintSides]
    private let option: String?
    private let values: [PrintSides:String]

    var automatic: Bool { modes.count > 1 }

    init(advertised: [String] = [], listing: String = "", queueDuplex: Bool = false) {
        var key: String?
        var choices = [PrintSides:String]()
        // Require actual binding choices. ManualDuplex and installed-accessory
        // toggles must never turn a manual printer into an automatic queue.
        for line in listing.split(whereSeparator: \.isNewline) {
            guard let colon = line.lastIndex(of: ":"),
                  let name = line[..<colon].split(separator: "/").first,
                  ["duplex","jclduplex","efduplex","efduplexing","kd03duplex"].contains(name.lowercased()) else { continue }
            for raw in line[line.index(after:colon)...].split(whereSeparator: \.isWhitespace) {
                let value = String(raw.drop(while: { $0 == "*" }))
                switch value.lowercased() {
                case "none", "off", "false", "simplex": choices[.single] = value
                case "duplexnotumble", "longedge", "longedgeflip": choices[.long] = value
                case "duplextumble", "shortedge", "shortedgeflip": choices[.short] = value
                default: break
                }
            }
            key = String(name)
            break
        }
        option = key
        values = choices
        // The queue's effective IPP settings can restrict an optional duplexer.
        modes = PrintSides.allCases.filter { mode in
            if mode == .single { return true }
            if !advertised.isEmpty { return advertised.contains(mode.rawValue) }
            if !choices.isEmpty { return choices[mode] != nil }
            return queueDuplex
        }
    }

    func resolve(_ raw: String?) throws -> PrintSides {
        guard let raw else { return .single }
        guard let mode = PrintSides(rawValue:raw), modes.contains(mode) else { throw JobFailure.sides }
        return mode
    }

    func configure(_ sides: PrintSides, in options: inout [String:String]) throws {
        guard modes.contains(sides) else { throw JobFailure.sides }
        options["sides"] = sides.rawValue
        if let option, let value = values[sides] { options[option] = value }
    }
}
