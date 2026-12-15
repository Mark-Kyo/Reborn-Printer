import Foundation
import Network

struct HTTPReply {
    var status: Int
    var type: String
    var body: Data
    init(_ status: Int, _ type: String = "text/plain", _ body: Data = Data()) {
        self.status = status; self.type = type; self.body = body
    }
    static func json(_ object: [String:Any], status: Int = 200) -> HTTPReply {
        HTTPReply(status,"application/json",(try? JSONSerialization.data(withJSONObject:object)) ?? Data())
    }
    var wire: Data {
        let phrase = HTTPURLResponse.localizedString(forStatusCode: status).filter { $0.isASCII && !$0.isNewline }
        let headers = [
            "HTTP/1.1 \(status) \(phrase)", "Content-Length: \(body.count)", "Content-Type: \(type)",
            "Connection: close", "Cache-Control: no-store", "Referrer-Policy: no-referrer",
            "X-Content-Type-Options: nosniff", "X-Frame-Options: DENY",
            "Content-Security-Policy: default-src 'none'; connect-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'", "", ""
        ]
        return Data(headers.joined(separator:"\r\n").utf8) + body
    }
}

struct HTTPRequest {
    var method = ""
    var target = ""
    var headers = [String:String]()
    var body = Data()
    var contentType: String { headers["content-type"]?.lowercased().components(separatedBy:";").first ?? "" }
}

enum HTTPError: Error { case bad, large }
struct HTTPDecoder {
    static let maximum = 32 * 1024 * 1024
    private var buffer = Data()
    private var length = 0
    private var chunked = false
    private var chunkSize: Int?
    private var chunks = 0
    private(set) var request = HTTPRequest()
    mutating func feed(_ incoming: Data) throws -> Bool {
        buffer.append(incoming)
        if request.method.isEmpty {
            guard let end = buffer.range(of:Data("\r\n\r\n".utf8)) else {
                if buffer.count > 16384 { throw HTTPError.large }
                return false
            }
            guard end.lowerBound <= 16384, let text = String(data:buffer[..<end.lowerBound], encoding:.utf8) else { throw HTTPError.bad }
            buffer.removeSubrange(..<end.upperBound)
            let lines = text.components(separatedBy:"\r\n")
            let words = lines[0].split(separator:" ")
            guard words.count == 3, words[1].first == "/", ["GET","POST","HEAD"].contains(words[0]) else { throw HTTPError.bad }
            request.method = String(words[0]); request.target = String(words[1])
            for line in lines.dropFirst() {
                guard let pos = line.firstIndex(of:":") else { throw HTTPError.bad }
                let key = line[..<pos].lowercased()
                guard request.headers[key] == nil else { throw HTTPError.bad }
                request.headers[key] = line[line.index(after:pos)...].trimmingCharacters(in:.whitespaces)
            }
            if let transfer = request.headers["transfer-encoding"] {
                guard transfer.lowercased() == "chunked", request.headers["content-length"] == nil else { throw HTTPError.bad }
                chunked = true
            } else {
                guard let size = Int(request.headers["content-length"] ?? "0"), size >= 0 else { throw HTTPError.bad }
                guard size <= Self.maximum else { throw HTTPError.large }
                length = size
            }
        }
        if !chunked {
            guard buffer.count >= length else { return false }
            request.body = Data(buffer.prefix(length))
            return true
        }
        let newline = Data([13,10])
        while true {
            if chunkSize == nil {
                guard let r = buffer.range(of:newline) else {
                    if buffer.count > 256 { throw HTTPError.bad }
                    return false
                }
                let line = String(decoding:buffer[..<r.lowerBound],as:UTF8.self)
                guard let size = Int(line.components(separatedBy:";")[0],radix:16),size >= 0 else { throw HTTPError.bad }
                chunks += 1
                guard size <= Self.maximum - request.body.count, chunks <= 100000 else { throw HTTPError.large }
                chunkSize = size
                buffer.removeFirst(r.upperBound-buffer.startIndex)
            }
            guard let size = chunkSize, buffer.count >= size+2 else { return false }
            guard buffer.dropFirst(size).starts(with:newline) else { throw HTTPError.bad }
            request.body.append(buffer.prefix(size))
            buffer.removeFirst(size+2)
            if size == 0 { return true }
            chunkSize = nil
        }
    }
}

struct LocalLAN: Equatable {
    let name: String
    let address: String
    let mask: UInt32
    func includes(_ host: NWEndpoint.Host) -> Bool {
        guard case .ipv4(let ip) = host else { return false }
        let value = ip.rawValue.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return (value & mask) == (inet_addr(address) & mask)
    }
    static func lookup(_ name: String) -> LocalLAN? {
        var start: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&start) == 0, let first = start else { return nil }
        defer { freeifaddrs(first) }
        for p in sequence(first:first,next:{$0.pointee.ifa_next}) {
            let x = p.pointee
            guard String(cString:x.ifa_name) == name, let addr = x.ifa_addr, addr.pointee.sa_family == AF_INET,
                  let mask = x.ifa_netmask else { continue }
            let raw = UnsafeRawPointer(addr).assumingMemoryBound(to:sockaddr_in.self).pointee.sin_addr
            let bits = UnsafeRawPointer(mask).assumingMemoryBound(to:sockaddr_in.self).pointee.sin_addr.s_addr
            let flags = Int32(x.ifa_flags)
            let ipValue = UInt32(bigEndian:raw.s_addr)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0,
                  ipValue != 0, ipValue >> 16 != 0xa9fe, bits != 0 else { continue }
            var ip = raw, buffer = [CChar](repeating:0,count:Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &ip, &buffer, socklen_t(buffer.count)) != nil else { continue }
            return LocalLAN(name:name,address:String(cString:buffer),mask:bits)
        }
        return nil
    }
}

// The listener, client state and application handlers all run on one serial queue.
final class HTTPServer {
    let listener: NWListener
    let queue: DispatchQueue
    let lan: LocalLAN
    private var clients = [ObjectIdentifier:NWConnection]()
    var handler: (HTTPRequest) -> HTTPReply = { _ in HTTPReply(503) }
    var ready: (UInt16) -> Void = { _ in }
    var failed: (String) -> Void = { _ in }
    init(lan:LocalLAN, interface:NWInterface?, queue:DispatchQueue) throws {
        self.lan = lan; self.queue = queue
        let network = NWParameters.tcp
        network.requiredInterface = interface
        network.requiredLocalEndpoint = .hostPort(host:NWEndpoint.Host(lan.address),port:.any)
        listener = try NWListener(using:network)
    }
    func start() {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: if let port = self.listener.port { self.ready(port.rawValue) }
            case .failed(let e): self.failed(e.localizedDescription)
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            guard let self, self.clients.count < 6,
                  case .hostPort(let host,_) = conn.endpoint, self.lan.includes(host)
            else { conn.cancel(); return }
            let id = ObjectIdentifier(conn)
            self.clients[id] = conn
            conn.start(queue:self.queue)
            self.queue.asyncAfter(deadline:.now()+90) { [weak self, weak conn] in
                if let conn { self?.close(conn) }
            }
            self.read(conn,Reader())
        }
        listener.start(queue:queue)
    }
    private final class Reader { var parser = HTTPDecoder(); var continued = false }
    private func read(_ conn:NWConnection, _ reader:Reader) {
        conn.receive(minimumIncompleteLength:1,maximumLength:65536) { [weak self] data,_,done,error in
            guard let self, self.clients[ObjectIdentifier(conn)] != nil else { return }
            guard let data, error == nil else { self.close(conn); return }
            let response: HTTPReply
            do {
                if try !reader.parser.feed(data) {
                    if done { self.close(conn); return }
                    if !reader.continued && reader.parser.request.headers["expect"]?.lowercased() == "100-continue" {
                        reader.continued = true
                        conn.send(content:Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),completion:.idempotent)
                    }
                    self.read(conn,reader)
                    return
                }
                response = autoreleasepool { self.handler(reader.parser.request) }
            } catch HTTPError.large { response = HTTPReply(413) }
              catch { response = HTTPReply(400) }
            conn.send(content:response.wire, isComplete:true, completion:.contentProcessed { [weak self] _ in self?.close(conn) })
        }
    }
    private func close(_ conn:NWConnection) {
        clients.removeValue(forKey:ObjectIdentifier(conn))
        conn.cancel()
    }
    func stop() {
        listener.cancel()
        for conn in clients.values { conn.cancel() }
        clients.removeAll()
    }
}

func webReply(_ request:HTTPRequest, secret:String, html:Data, jobs:WebJobs) -> HTTPReply {
    if request.method == "GET", request.target == "/" { return HTTPReply(200,"text/html; charset=utf-8",html) }
    guard request.method == "POST", request.headers["authorization"] == "Bearer " + secret else { return .json(["error":"auth"],status:403) }
    guard request.target.hasPrefix("/api/"), let url = URLComponents(string:request.target.replacingOccurrences(of:"+",with:"%20")) else { return HTTPReply(400) }
    let route = String(url.path.dropFirst(5))
    if ["inspect","print"].contains(route) && request.contentType != "application/pdf" { return .json(["error":"invalid"],status:415) }
    var args = [String:String]()
    for item in url.queryItems ?? [] { args[item.name] = item.value }
    do { return .json(try jobs.action(route,request.body,args)) }
    catch { return .json(["error":(error as? JobFailure ?? .failed).rawValue],status:409) }
}
