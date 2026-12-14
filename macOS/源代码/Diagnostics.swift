import Foundation
import Network

// Device addresses and USB identifiers exist only inside a check. They are
// never stored in preferences, advertised, shown in the UI or logged.
enum DeviceCheck {
    struct USB: Equatable {
        let model: String
        let serial: String?
        init?(_ uri: String) {
            guard uri.lowercased().hasPrefix("usb://") else { return nil }
            let parts = uri.components(separatedBy:"?")
            model = (parts[0].removingPercentEncoding ?? parts[0]).lowercased()
            serial = URLComponents(string:uri)?.queryItems?.first { $0.name.lowercased() == "serial" }?.value
        }
        func matches(_ connected: USB) -> Bool {
            model == connected.model && (serial == nil || serial == connected.serial)
        }
    }

    static func usbDevices() -> [USB]? {
        // No arguments invokes the system backend's discovery mode.
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/usr/libexec/cups/backend/usb")
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline:.now() + 4) { [weak process] in
            if let process, process.isRunning { process.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding:data,as:UTF8.self).split(whereSeparator:\.isNewline).compactMap { line in
            let fields = line.split(separator:" ",maxSplits:2)
            guard fields.count > 1, fields[0] == "direct" else { return nil }
            return USB(String(fields[1]))
        }
    }

    static func endpoint(_ uri: String) -> NWEndpoint? {
        guard let url = URLComponents(string:uri), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "dnssd" || scheme == "mdns" {
            let domain = String(uri.dropFirst(scheme.count + 3).prefix { !"/?#".contains($0) })
            let service = domain.removingPercentEncoding ?? domain
            for type in ["_ipp._tcp","_ipps._tcp","_printer._tcp","_pdl-datastream._tcp"] {
                if let range = service.range(of:"."+type+".",options:.caseInsensitive) {
                    let name = String(service[..<range.lowerBound])
                    guard !name.contains("· Reborn Printer") else { return nil }
                    return .service(name:name,type:type,domain:String(service[range.upperBound...]),interface:nil)
                }
            }
        }
        let ports = ["ipp":631,"ipps":631,"socket":9100,"lpd":515,"smb":445]
        guard let host = url.host, !host.isEmpty, let fallback = ports[scheme],
              let n = UInt16(exactly:url.port ?? fallback), n > 0, let port = NWEndpoint.Port(rawValue:n) else { return nil }
        return .hostPort(host:NWEndpoint.Host(host),port:port)
    }

    // Only check the endpoint already configured by the user in macOS.
    // Open no print jobs and send no application data.
    private static func reachable(_ endpoints: [String:NWEndpoint]) -> Set<String> {
        guard !endpoints.isEmpty else { return [] }
        let queue = DispatchQueue(label:"local.rebornprinter.status")
        let group = DispatchGroup()
        final class Results { var finished = Set<String>(); var ready = Set<String>() }
        let result = Results()
        var checks: [NWConnection] = []
        for (id, address) in endpoints {
            group.enter()
            let connection = NWConnection(to:address,using:.tcp)
            checks.append(connection)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready, .failed, .cancelled:
                    if result.finished.insert(id).inserted {
                        if case .ready = state { result.ready.insert(id) }
                        group.leave()
                    }
                default: break
                }
            }
            connection.start(queue:queue)
        }
        _ = group.wait(timeout:.now() + 2)
        return queue.sync {
            for item in checks { item.cancel() }
            return result.ready
        }
    }

    static func status(uri:String, usb:[USB]?, network:Bool?, paused:Bool, unavailable:Bool) -> Printer.Status {
        let up: Bool?
        if let device = USB(uri) {
            up = usb?.contains(where:device.matches)
        } else { up = network }
        guard let up else { return .unknown }
        if !up { return .offline }
        if paused { return .paused }
        return unavailable ? .unavailable : .ready
    }

    static func scan(hasLAN: Bool) -> [Printer] {
        var dests: UnsafeMutablePointer<cups_dest_t>?
        let count = cupsGetDests(&dests)
        guard let dests else { return [] }
        defer { cupsFreeDests(count, dests) }
        var endpoints = [String:NWEndpoint]()
        var queues: [(Printer,String,Bool,Bool)] = []
        for index in 0..<Int(count) {
            let d = dests[index]
            guard d.instance == nil, let ptr = d.name else { continue }
            func option(_ key:String) -> String {
                cupsGetOption(key,d.num_options,d.options).map { String(cString:$0) } ?? ""
            }
            let id = String(cString:ptr), name = option("printer-info"), uri = option("device-uri")
            guard !name.contains("· Reborn Printer") else { continue }
            let flags = UInt32(option("printer-type")) ?? 0
            let p = Printer(id:id,name:name.isEmpty ? id : name,isDefault:d.is_default != 0,
                            queueColor:flags & CUPS_PRINTER_COLOR.rawValue != 0,
                            queueDuplex:flags & CUPS_PRINTER_DUPLEX.rawValue != 0)
            let reasons = option("printer-state-reasons")
            let paused = option("printer-state") == "5" || option("printer-is-accepting-jobs") == "false"
            let blocked = ["offline", "connecting-to-device","printer-unreachable","shutdown"].contains { reasons.contains($0) }
            queues.append((p,uri,paused,blocked))
            endpoints[id] = endpoint(uri)
        }
        let devices = queues.contains { USB($0.1) != nil } ? usbDevices() : nil
        let ready = hasLAN ? reachable(endpoints) : []
        return queues.map { printer, uri, paused, blocked in
            var result = printer
            let network:Bool? = endpoints[printer.id] != nil ? ready.contains(printer.id) : nil
            result.status = status(uri:uri,usb:devices,network:network,paused:paused,unavailable:blocked)
            return result
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func preferred(_ printers: [Printer], previous:String, profile:Profile?) -> String {
        let online = printers.filter { $0.status == .ready }
        if !previous.isEmpty { return online.contains { $0.id == previous } ? previous : "" }
        return (online.first { $0.matches(profile) } ?? online.first { $0.isDefault } ?? online.first)?.id ?? ""
    }
}
