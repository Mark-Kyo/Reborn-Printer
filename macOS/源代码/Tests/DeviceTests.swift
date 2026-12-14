import Foundation

enum DeviceTests {
    static func run() {
        for color in [true, false] {
            for automatic in [true, false] {
                let caps = PrinterCapabilities(flag: color, duplex: DuplexSupport(queueDuplex: automatic))
                let tone = color ? tr("\u{5f69}\u{8272}", "Color") : tr("\u{9ed1}\u{767d}", "Black & White")
                let mode = automatic ? tr("\u{81ea}\u{52a8}\u{53cc}\u{9762}", "Automatic duplex") :
                    tr("\u{624b}\u{52a8}\u{53cc}\u{9762}", "Manual duplex")
                precondition(caps.summary == tone + " · " + mode)
            }
        }
        print("PASS four printer capability summaries")
        let uri = "usb://Sample/USB%20Printer?serial=demo"
        let device = DeviceCheck.USB(uri)!
        let other = DeviceCheck.USB("usb://Sample/USB%20Printer?serial=other")!
        func usb(_ devices: [DeviceCheck.USB]?, paused: Bool = false) -> Printer.Status {
            DeviceCheck.status(uri:uri,usb:devices,network:nil,paused:paused,unavailable:false)
        }
        precondition(usb(nil) == .unknown && usb([]) == .offline && usb([other]) == .offline)
        precondition(usb([device]) == .ready && usb([device],paused:true) == .paused)
        precondition(DeviceCheck.endpoint("dnssd://Sample%20Printer._ipp._tcp.local./") != nil)
        let remote = "ipp://printer.example/ipp/print"
        precondition(DeviceCheck.endpoint(remote) != nil)
        precondition(DeviceCheck.status(uri:remote,usb:nil,network:false,paused:false,unavailable:false) == .offline)
        precondition(DeviceCheck.status(uri:remote,usb:nil,network:true,paused:false,unavailable:false) == .ready)
        let old = Printer(id:"old",name:"Previous",isDefault:true,status:.offline)
        let live = Printer(id:"live",name:"Available",status:.ready)
        precondition(DeviceCheck.preferred([old],previous:"old",profile:nil).isEmpty)
        precondition(DeviceCheck.preferred([old,live],previous:"old",profile:nil).isEmpty)
        precondition(DeviceCheck.preferred([old,live],previous:"",profile:nil) == live.id)
        print("PASS USB identity, offline/paused, network endpoints and no silent rerouting")
    }
}
