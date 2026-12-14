import Foundation

// IPP/1.1 and 2.0 binary attributes. Parse only fields used by this single A4 queue.
private extension Data {
    mutating func short(_ n:Int) { append(UInt8(truncatingIfNeeded:n>>8)); append(UInt8(truncatingIfNeeded:n)) }
    mutating func integer(_ n:Int) { short(n>>16); short(n) }
    mutating func attribute(_ tag:UInt8,_ name:String,_ value:Data) {
        append(tag); short(name.utf8.count); append(contentsOf:name.utf8)
        short(value.count); append(value)
    }
    mutating func text(_ tag:UInt8,_ name:String,_ values:String...) {
        for (i,s) in values.enumerated() { attribute(tag,i == 0 ? name : "",Data(s.utf8)) }
    }
    mutating func number(_ name:String,_ n:Int,_ tag:UInt8 = 0x21) {
        var bytes = Data(); bytes.integer(n); attribute(tag,name,bytes)
    }
    mutating func flag(_ name:String,_ value:Bool) { attribute(0x22,name,Data([value ? 1 : 0])) }
    mutating func member(_ name:String) { text(0x4a,"",name) }
    mutating func mediaCollection(_ key:String) {
        attribute(0x34,key,Data()); member("media-size"); attribute(0x34,"",Data())
        member("x-dimension"); number("",21000); member("y-dimension"); number("",29700)
        attribute(0x37,"",Data())
        member("media-size-name"); text(0x44,"","iso_a4_210x297mm")
        member("media-type"); text(0x44,"","stationery")
        for edge in ["top","bottom","left","right"] { member("media-\(edge)-margin"); number("", 500) }
        attribute(0x37,"",Data())
    }
    // Keep subsequent values and collection members with their parent attribute.
    func selecting(_ names:Set<String>) -> Data {
        if names.isEmpty || !names.isDisjoint(with:["all","printer-description","printer-attributes","job-template","job-description"]) { return self }
        var result = Data(prefix(1)), offset = 1, include = false
        while offset+5 <= count {
            let n = self[offset+1..<offset+3].intValue
            let pos = offset+3+n
            if n > 0 { include = names.contains(String(decoding:self[offset+3..<pos],as:UTF8.self)) }
            let next = pos+2+self[pos..<pos+2].intValue
            if include { result.append(self[offset..<next]) }
            offset = next
        }
        return result
    }
    var intValue: Int { prefix(4).reduce(0) { ($0<<8) + Int($1) } }
}

private struct IPPRequest {
    let version:Data
    let op:Int
    let id:Data
    let payload:Data
    var ordered = [String]()
    var requested = Set<String>()
    var fields = [String:Data]()
    func string(_ name:String) -> String { String(decoding:fields[name] ?? Data(),as:UTF8.self) }
    var jobID: Int? { fields["job-id"]?.intValue ?? Int(string("job-uri").components(separatedBy:"/").last ?? "") }
    init?(_ data:Data) {
        guard data.count >= 9, data.startIndex == 0 else { return nil }
        version = data.prefix(2); op = data[2..<4].intValue; id = data[4..<8]
        var i = 8, depth = 0
        func stringBytes() -> Data? {
            guard i+2 <= data.count else { return nil }
            let len = data[i..<i+2].intValue; i += 2
            guard i+len <= data.count else { return nil }
            defer { i += len }
            return Data(data[i..<i+len])
        }
        while i < data.count && i < 131072 {
            let tag = data[i]; i += 1
            if tag == 3 && depth == 0 { payload = Data(data[i...]); return }
            if tag < 16 { continue }
            guard let raw = stringBytes(), let value = stringBytes() else { return nil }
            if depth == 0 {
                if !raw.isEmpty {
                    let name = String(decoding:raw,as:UTF8.self)
                    ordered.append(name); fields[name] = value
                }
                if ordered.last == "requested-attributes" { requested.insert(String(decoding:value,as:UTF8.self)) }
            }
            if tag == 0x34 { depth += 1 }
            if tag == 0x37 { depth -= 1 }
            guard (0...12).contains(depth) else { return nil }
        }
        return nil
    }
    func reply(_ code:Int = 0,_ attrs:Data = Data()) -> HTTPReply {
        var result = version
        result.short(code); result.append(id); result.append(1)
        result.text(0x47,"attributes-charset","utf-8")
        result.text(0x48,"attributes-natural-language","en")
        result.append(attrs); result.append(3)
        return HTTPReply(200,"application/ipp",result)
    }
}

final class AirQueue {
    let printer: Printer
    let spool: Spooler
    let gate: PrintGate
    let uuid: String
    let root: String
    var uri: String { "ipp://"+root+"/ipp/print" }
    var display: String {
        var label = String(printer.name.prefix(42))
        while label.utf8.count > 43 { label.removeLast() }
        return label + " · Reborn Printer"
    }
    private let started = Date()
    private var uptime: Int { max(1,Int(Date().timeIntervalSince(started))) }
    private struct Job {
        var copies:Int
        let color:PrintColor
        let sides:PrintSides
        var submitted:Int32?
        var canceled = false
        var created:Int
    }
    private var jobs = [Int:Job]()
    private var current = Int.random(in:1...1000000)
    init(_ printer:Printer, _ spool:Spooler, _ gate:PrintGate, uuid:String, root:String) {
        self.printer = printer; self.spool = spool; self.gate = gate; self.uuid = uuid; self.root = root
    }
    private var urf: [String] {
        var formats = ["V1.4","CP1","W8","RS300","MT1","OB10"]
        if printer.capabilities.supportsColor { formats.append("SRGB24") }
        if printer.capabilities.duplex.automatic { formats.append("DM1") }
        return formats
    }

    var txt: [String:Data] {
        ["txtvers":"1","qtotal":"1","rp":"ipp/print","ty":display,"product":"(Reborn Printer)",
         "note":"Reborn Printer","priority":"0","pdl":"application/pdf,image/urf,image/jpeg",
         "URF":urf.joined(separator:","),"Color":printer.capabilities.supportsColor ? "T" : "F","Duplex":printer.capabilities.duplex.automatic ? "T" : "F","PaperMax":"legal-A4",
         "UUID":uuid,"kind":"document","air":"none"].mapValues { Data($0.utf8) }
    }
    private func capabilities() -> Data {
        var d = Data([4])
        d.text(0x45,"printer-uri-supported",uri)
        d.text(0x44,"uri-authentication-supported","none"); d.text(0x44,"uri-security-supported","none")
        d.text(0x42,"printer-name",display); d.text(0x41,"printer-info",display)
        d.text(0x41,"printer-location","Reborn Printer"); d.text(0x41,"printer-make-and-model",printer.name)
        d.text(0x45,"printer-more-info","http://"+root+"/"); d.text(0x45,"printer-uuid","urn:uuid:"+uuid)
        d.text(0x44,"ipp-versions-supported","1.1","2.0")
        for op in [2,4,5,6,8,9,10,11] { d.number(op == 2 ? "operations-supported" : "",op,0x23) }
        d.text(0x47,"charset-configured","utf-8"); d.text(0x47,"charset-supported","utf-8","us-ascii")
        d.text(0x48,"natural-language-configured","en"); d.text(0x48,"generated-natural-language-supported","en")
        d.text(0x49,"document-format-default","application/octet-stream")
        d.text(0x49,"document-format-supported","application/pdf","image/urf","image/jpeg","application/octet-stream")
        for (i, value) in urf.enumerated() {
            d.text(0x44, i == 0 ? "urf-supported" : "", value)
        }
        d.text(0x44,"compression-supported","none")
        d.number("printer-state",gate.busy ? 4 : 3,0x23); d.text(0x44,"printer-state-reasons","none")
        d.flag("printer-is-accepting-jobs",!gate.busy); d.number("printer-up-time",uptime)
        d.number("printer-config-change-time",1); d.number("printer-state-change-time",1)
        if let speed = printer.capabilities.ppm { d.number("pages-per-minute",speed) }
        if printer.capabilities.supportsColor, let speed = printer.capabilities.colorPPM {
            d.number("pages-per-minute-color",speed)
        }
        d.number("queued-job-count",0)
        d.flag("color-supported",printer.capabilities.supportsColor)
        d.text(0x44,"print-color-mode-supported","monochrome")
        if printer.capabilities.supportsColor { d.text(0x44,"","color") }
        d.text(0x44,"print-color-mode-default",printer.capabilities.defaultColor.rawValue)
        for (i, mode) in printer.capabilities.duplex.modes.enumerated() {
            d.text(0x44, i == 0 ? "sides-supported" : "", mode.rawValue)
        }
        d.text(0x44,"sides-default","one-sided")
        d.number("print-quality-supported",4,0x23); d.number("print-quality-default",4,0x23)
        d.text(0x44,"pdl-override-supported","not-attempted")
        d.number("finishings-default",3,0x23); d.number("finishings-supported",3,0x23)
        d.number("orientation-requested-default",3,0x23); d.number("orientation-requested-supported",3,0x23)
        d.text(0x44,"output-bin-default","face-down"); d.text(0x44,"output-bin-supported","face-down")
        d.attribute(0x34,"media-size-supported",Data()); d.member("x-dimension"); d.number("",21000); d.member("y-dimension"); d.number("",29700)
        d.attribute(0x37,"",Data())
        d.number("copies-default",1)
        var range = Data(); range.integer(1); range.integer(9); d.attribute(0x33,"copies-supported",range)
        d.number("number-up-supported",1); d.number("number-up-default",1)
        d.flag("page-ranges-supported",false); d.flag("multiple-document-jobs-supported",false)
        d.text(0x44,"job-creation-attributes-supported","copies","media","sides","print-quality","print-color-mode","printer-resolution")
        d.number("multiple-operation-time-out",120); d.text(0x44,"multiple-operation-time-out-action","abort-job")
        for s in ["default","supported","ready"] {
            d.text(0x44,"media-"+s,"iso_a4_210x297mm"); d.text(0x44,"media-type-"+s,"stationery")
            d.mediaCollection("media-col-"+(s == "supported" ? "database" : s))
        }
        d.text(0x44,"media-col-supported","media-size","media-size-name","media-type","media-top-margin","media-left-margin","media-bottom-margin","media-right-margin")
        for edge in ["top","bottom","left","right"] { d.number("media-\(edge)-margin-supported",500) }
        var res = Data(); res.integer(300); res.integer(300); res.append(3)
        d.attribute(0x32,"printer-resolution-supported",res); d.attribute(0x32,"printer-resolution-default",res)
        return d
    }
    private func state(of job:Job) -> Int {
        if job.canceled { return 7 }
        if let id = job.submitted {
            let s = spool.state(id)
            return s == 0 ? 9 : s
        }
        return uptime - job.created > 120 ? 8 : 4
    }
    private func jobGroup(_ id:Int,_ job:Job,_ state:Int) -> Data {
        var d = Data([2])
        d.number("job-id",id); d.text(0x45,"job-uri",uri+"/\(id)")
        d.text(0x45,"job-printer-uri",uri); d.number("job-state",state,0x23)
        d.text(0x44,"job-state-reasons",[4:"job-incoming",7:"job-canceled-by-user",8:"aborted-by-system",9:"job-completed-successfully"][state] ?? "none")
        d.text(0x44,"print-color-mode",job.color.rawValue)
        d.text(0x44,"sides",job.sides.rawValue)
        d.text(0x42,"job-name","AirPrint"); d.text(0x42,"job-originating-user-name","guest")
        d.attribute(0x13,"time-at-processing",Data()); d.attribute(0x13,"time-at-completed",Data())
        d.number("time-at-creation",job.created); d.number("job-printer-up-time",uptime)
        return d
    }
    func handle(_ req:HTTPRequest) -> HTTPReply {
        if req.method == "GET" && req.target == "/" { return HTTPReply(200,"text/plain; charset=utf-8",Data(display.utf8)) }
        guard req.method == "POST", req.target.hasPrefix("/ipp/print"),
              req.contentType == "application/ipp", let r = IPPRequest(req.body) else { return HTTPReply(400) }
        guard r.version.first == 1 || r.version.first == 2 else { return r.reply(0x503) }
        guard (1...Int(Int32.max)).contains(r.id.intValue),
              r.ordered.starts(with:["attributes-charset","attributes-natural-language"]),
              r.fields["printer-uri"] != nil || r.fields["job-uri"] != nil else { return r.reply(0x400) }
        switch r.op {
        case 11: return r.reply(0,capabilities().selecting(r.requested))
        case 10:
            var all = Data()
            for (id,job) in jobs.sorted(by:{$0.key > $1.key}) {
                let s = state(of:job)
                if (s >= 7) == (r.string("which-jobs") == "completed") { all.append(jobGroup(id,job,s).selecting(r.requested.isEmpty ? ["job-id","job-uri"] : r.requested)) }
            }
            return r.reply(0,all)
        case 8,9:
            guard let id = r.jobID, var job = jobs[id] else { return r.reply(0x406) }
            if r.op == 8 {
                guard state(of:job) < 7 else { return r.reply(0x404) }
                if let task = job.submitted, !spool.cancel(task) { return r.reply(0x404) }
                job.canceled = true; jobs[id] = job
                return r.reply()
            }
            return r.reply(0,jobGroup(id,job,state(of:job)).selecting(r.requested))
        case 2,4,5,6:
            guard !gate.busy else { return r.reply(0x507) }
            guard ["","application/pdf","application/octet-stream","image/urf","image/jpeg"].contains(r.string("document-format")) else { return r.reply(0x40a) }
            guard ["","none"].contains(r.string("compression")) else { return r.reply(0x40f) }
            let copies = r.fields["copies"]?.intValue ?? 1
            guard (1...9).contains(copies) else { return r.reply(0x40b) }
            let requested = r.fields["print-color-mode"].map { String(decoding:$0,as:UTF8.self) }
            let edge = r.fields["sides"].map { String(decoding:$0,as:UTF8.self) }
            func reject(_ name:String, _ value:String?) -> HTTPReply {
                var unsupported = Data([5])
                unsupported.text(0x44,name,value ?? "")
                return r.reply(0x40b,unsupported)
            }
            guard let color = try? printer.capabilities.resolveColor(requested) else { return reject("print-color-mode",requested) }
            guard let sides = try? printer.capabilities.duplex.resolve(edge) else { return reject("sides",edge) }
            if r.op == 4 { return r.reply() }
            let id:Int
            var job:Job
            if r.op == 6 {
                guard let key = r.jobID, let existing = jobs[key], existing.submitted == nil, state(of:existing) == 4 else { return r.reply(0x406) }
                guard let last = r.fields["last-document"]?.first else { return r.reply(0x400) }
                guard last != 0 else { return r.reply(0x509) }
                // Send-Document must retain the choice made at Create-Job.
                guard requested == nil || color == existing.color else { return reject("print-color-mode",requested) }
                guard edge == nil || sides == existing.sides else { return reject("sides",edge) }
                id = key; job = existing
            } else {
                current += 1; id = current
                job = Job(copies:copies,color:color,sides:sides,created:uptime)
            }
            if r.op != 5 {
                guard gate.acquire("air") else { return r.reply(0x507) }
                defer { gate.release("air") }
                do {
                    let pdf = try AirDocument.pdf(r.payload)
                    job.submitted = try spool.submit(pdf,title:"Reborn Printer · AirPrint",copies:job.copies,color:job.color,sides:job.sides)
                } catch JobFailure.invalid { return r.reply(0x411) }
                  catch { return r.reply(0x502) }
            }
            if jobs.count >= 32, let first = jobs.keys.min() { jobs[first] = nil }
            jobs[id] = job
            return r.reply(0,jobGroup(id,job,job.submitted == nil ? 4 : 3))
        default: return r.reply(0x501)
        }
    }
}
