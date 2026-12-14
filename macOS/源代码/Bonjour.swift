import Foundation

// Access on one queue. macOS advertises the IPP service and AirPrint subtype together.
final class Bonjour {
    private var record: DNSServiceRef?
    private var change: (String,Int32)->Void = { _,_ in }
    func start(_ air:AirQueue, port:UInt16, index:UInt32, queue:DispatchQueue, change:@escaping(String,Int32)->Void) {
        stop()
        self.change = change
        let txt = NetService.data(fromTXTRecord:air.txt)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var ref: DNSServiceRef?
        let result = txt.withUnsafeBytes { raw in
            DNSServiceRegister(&ref,0,index,air.display,"_ipp._tcp,_universal","local.",nil,
                               port.bigEndian,UInt16(txt.count),raw.baseAddress,{ service,_,code,name,_,_,opaque in
                guard let opaque else { return }
                let owner = Unmanaged<Bonjour>.fromOpaque(opaque).takeUnretainedValue()
                guard owner.record == service else { return }
                owner.change(name.map { String(cString:$0) } ?? "",code)
            },context)
        }
        guard result == 0, let ref else { change("",result); return }
        record = ref
        let error = DNSServiceSetDispatchQueue(ref,queue)
        if error != 0 { stop(); change("",error) }
    }
    func stop() {
        if let record { DNSServiceRefDeallocate(record); self.record = nil }
    }
    deinit { stop() }
}
