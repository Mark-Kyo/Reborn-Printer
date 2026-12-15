import AppKit
import Network
import ServiceManagement
import SwiftUI

private struct BroadcastState: Equatable {
    var link = ""
    var advertised = ""
    var error = ""
    var waiting = false
    var network: NWInterface.InterfaceType?
    var checkedNetwork = false
    var automatic = false
}

// All state changes including connection callbacks and shutdown are ordered on worker.
private final class Bridge {
    private let worker = DispatchQueue(label:"local.rebornprinter.print",qos:.userInitiated)
    private var monitor: NWPathMonitor?
    private var lan: LocalLAN?
    private var device: NWInterface?
    private var printer: Printer?
    private var air = false, web = false
    private var profile: Profile?
    private var gate: PrintGate
    private var airServer: HTTPServer?, webServer: HTTPServer?
    private var jobs: WebJobs?
    private let bonjour = Bonjour()
    private var state = BroadcastState() {
        didSet {
            guard state != oldValue else { return }
            DispatchQueue.main.async { [state, weak self] in self?.inform(state) }
        }
    }
    var inform: (BroadcastState) -> Void = { _ in }
    init(_ gate: PrintGate) { self.gate = gate }
    func configure(_ printer:Printer?, air:Bool, web:Bool, profile:Profile?, restart:Bool = false, refreshColor:Bool = false) {
        worker.async { [self] in
            var target = printer
            if var selected = target, air || web {
                let changed = selected.id != self.printer?.id
                let starting = (air && !self.air) || (web && !self.web)
                if changed || ((restart || refreshColor || starting) && self.jobs?.waiting != true) {
                    selected.capabilities = selected.readCapabilities()
                } else if let active = self.printer {
                    selected.capabilities = active.capabilities
                }
                target = selected
            }
            if self.printer != target || restart { stopAir(); stopWeb() }
            self.printer = target; self.air = air; self.web = web; self.profile = profile
            jobs?.profile = profile
            if !air { stopAir() }
            if !web { stopWeb() }
            state.automatic = target?.capabilities.duplex.automatic == true
            if target != nil && (air || web) { launch() } else { state.error = "" }
        }
    }

    func watchNetwork() {
        let path = NWPathMonitor()
        monitor = path
        path.pathUpdateHandler = { [weak self] p in
            guard let self else { return }
            let interfaces = p.availableInterfaces.filter { $0.type == .wifi || $0.type == .wiredEthernet }
            let active = p.status == .satisfied ? interfaces.first {
                p.usesInterfaceType($0.type) && LocalLAN.lookup($0.name) != nil
            } : nil
            let next = active.flatMap { LocalLAN.lookup($0.name) }
            if next != self.lan { self.stopAir(); self.stopWeb() }
            self.device = active
            self.lan = next
            self.state.network = active?.type
            self.state.checkedNetwork = true
            if self.air || self.web { self.launch() }
        }
        path.start(queue:worker)
    }

    deinit { monitor?.cancel() }
    func discard() { worker.async { [self] in jobs?.reset() } }
    private func stopWeb() {
        webServer?.stop(); webServer = nil; jobs?.reset(); jobs = nil
        state.link = ""; state.waiting = false
    }
    private func stopAir() {
        bonjour.stop()
        airServer?.stop(); airServer = nil; state.advertised = ""
    }
    private func launch() {
        guard let printer else { return }
        guard let lan, let device else {
            state.error = tr("请连接 Wi-Fi 或以太网并确认本地网络权限。","Connect to Wi-Fi or Ethernet and allow local network access.")
            return
        }
        state.error = ""
        let spool = MacSpooler(printer:printer)
        do {
            if web && webServer == nil {
                let link = try HTTPServer(lan:lan,interface:device,queue:worker)
                guard let file = Bundle.main.url(forResource:"index",withExtension:"html") else { throw JobFailure.failed }
                let page = try Data(contentsOf:file)
                let token = UUID().uuidString.replacingOccurrences(of:"-",with:"")
                let jobs = WebJobs(spool,gate,printer,profile,worker:worker)
                self.jobs = jobs
                jobs.changed = { [weak self] b in self?.state.waiting = b }
                link.handler = { webReply($0,secret:token,html:page,jobs:jobs) }
                link.ready = { [weak self,weak link] port in
                    guard let self, let link, self.webServer === link else { return }
                    self.state.link = "http://\(lan.address):\(port)/#\(token)"
                }
                link.failed = { [weak self,weak link] message in
                    guard let self,let link,self.webServer === link else { return }
                    self.stopWeb(); self.state.error = message
                }
                webServer = link; link.start()
            }
        } catch { state.error = error.localizedDescription }
        do {
            if air && airServer == nil {
                let link = try HTTPServer(lan:lan,interface:device,queue:worker)
                link.ready = { [weak self,weak link] port in
                    guard let self,let link,self.airServer === link else { return }
                    let key = "printerUUID."+printer.id
                    let uuid = UserDefaults.standard.string(forKey:key) ?? UUID().uuidString
                    UserDefaults.standard.set(uuid,forKey:key)
                    let service = AirQueue(printer,spool,self.gate,uuid:uuid,root:"\(lan.address):\(port)")
                    link.handler = service.handle
                    self.bonjour.start(service,port:port,index:UInt32(device.index),queue:self.worker) { [weak self] name,code in
                        guard let self else { return }
                        self.state.advertised = code == 0 ? name : ""
                        if code != 0 { self.state.error = "Bonjour (\(code))" }
                    }
                }
                link.failed = { [weak self,weak link] message in
                    guard let self,let link,self.airServer === link else { return }
                    self.stopAir(); self.state.error = message
                }
                airServer = link; link.start()
            }
        } catch { state.error = error.localizedDescription }
    }

}

@MainActor
final class Wireless: ObservableObject {
    private let server: Bridge
    @Published private var state = BroadcastState()
    @Published var localLocked = false
    @Published var printers: [Printer] = []
    @Published private(set) var selected = ""
    @Published private(set) var checked = false
    @Published private(set) var checking = false
    var connected: [Printer] { printers.filter(\.connected) }
    var available: [Printer] { printers.filter { $0.status == .ready } }
    var hasNetwork: Bool { state.network != nil }
    var automatic: Bool { state.automatic }
    var networkText: String {
        if !state.checkedNetwork { return tr("正在检查网络…","Checking network…") }
        if state.network == .wifi { return "Wi-Fi" }
        if state.network == .wiredEthernet { return tr("以太网","Ethernet") }
        return tr("未连接局域网","No local network")
    }
    var deviceText: String {
        if !checked { return tr("正在检查打印机…","Checking printers…") }
        if connected.isEmpty { return tr("无已连接打印机","No printer connected") }
        return tr("已连接 \(connected.count) 台","\(connected.count) connected")
    }
    var statusHint: String {
        var hints: [String] = []
        if !checked { return deviceText }
        if current == nil {
            if !available.isEmpty { hints.append(tr("请选择要共享的打印机。","Select a printer to share.")) }
            else if !connected.isEmpty { hints.append(tr("请检查系统打印队列是否暂停。","Check the system print queue for a pause or error.")) }
            else { hints.append(tr("请连接打印机并确认已添加到 Mac。","Connect a printer and add it to your Mac.")) }
        }
        if !hasNetwork { hints.append(tr("请连接 Wi-Fi 或以太网。","Connect to Wi-Fi or Ethernet.")) }
        return hints.joined(separator:" ")
    }
    func choose(_ id: String) {
        guard !localLocked, !waiting, available.contains(where: { $0.id == id }) else { return }
        selected = id
        UserDefaults.standard.set(id,forKey:"queue")
        apply(refreshColor:true)
    }
    @Published var air = UserDefaults.standard.bool(forKey:"air") { didSet { UserDefaults.standard.set(air,forKey:"air"); apply() } }
    @Published var web = UserDefaults.standard.bool(forKey:"web") { didSet { UserDefaults.standard.set(web,forKey:"web"); apply() } }
    @Published var awake = UserDefaults.standard.bool(forKey:"awake") { didSet { UserDefaults.standard.set(awake,forKey:"awake"); managePower() } }
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var notice: String?
    @Published var wirelessPage = UserDefaults.standard.string(forKey:"startPage") == "wireless"
    var profile:Profile? { didSet { if oldValue != profile { apply() } } }
    var active: Bool { air || web }
    var waiting: Bool { state.waiting }
    var link: String { state.link }
    var advertised: String { state.advertised }
    var problem: String { state.error }
    var current: Printer? { available.first { $0.id == selected } }
    private var powerToken: NSObjectProtocol?
    private var timer: Timer?
    private var wake: NSObjectProtocol?
    init(gate:PrintGate,profile:Profile?) {
        self.profile = profile
        server = Bridge(gate)
        #if SCREEN_TEST
        let caps = PrinterCapabilities(flag:true,duplex:DuplexSupport(queueDuplex:true))
        printers = [Printer(id:"demo",name:"Example Printer",capabilities:caps,status:.ready)]
        selected = "demo"
        state.network = .wifi
        state.checkedNetwork = true
        checked = true
        wirelessPage = false
        #else
        server.inform = { [weak self] value in
            guard let self else { return }
            let changed = self.state.network != value.network || self.state.checkedNetwork != value.checkedNetwork
            let resumed = self.waiting && !value.waiting
            self.state = value
            if changed { self.refresh() }
            if resumed { self.apply() }
        }
        server.watchNetwork()
        refresh()
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refresh()
                if !self.waiting { self.apply(restart:true) }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval:10,repeats:true) { [weak self] _ in
            Task { @MainActor in
                self?.managePower()
                if self?.active == true || NSApp.isActive { self?.refresh(periodic:true) }
            }
        }
        #endif
    }
    private var rescan = false
    func refresh(periodic:Bool = false) {
        if checking { if !periodic { rescan = true }; return }
        checking = true
        let online = hasNetwork
        DispatchQueue.global(qos:.utility).async {
            let found = DeviceCheck.scan(hasLAN:online)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checking = false
                if self.rescan { self.rescan = false; self.refresh(); return }
                self.checked = true
                let previous = self.current
                if self.printers != found { self.printers = found }
                let prior = UserDefaults.standard.string(forKey:"queue") ?? ""
                let id = DeviceCheck.preferred(found,previous:prior,profile:self.profile)
                if self.selected != id { self.selected = id }
                if prior.isEmpty && !id.isEmpty { UserDefaults.standard.set(id,forKey:"queue") }
                if !self.waiting && (!periodic || self.current != previous) {
                    self.apply(refreshColor:!periodic)
                }
            }
        }
    }
    func apply(restart:Bool = false, refreshColor:Bool = false) {
        server.configure(current,air:air,web:web,profile:profile,restart:restart,refreshColor:refreshColor)
        managePower()
    }
    private func managePower() {
        let prevent = awake && active && hasNetwork && current != nil && rbOnAC() != 0
        if prevent && powerToken == nil {
            powerToken = ProcessInfo.processInfo.beginActivity(options:[.idleSystemSleepDisabled],reason:"Reborn Printer")
        } else if !prevent, let token = powerToken {
            ProcessInfo.processInfo.endActivity(token); powerToken = nil
        }
    }
    func setLogin(_ enabled:Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { notice = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
    func discard() { server.discard() }
    func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link,forType:.string)
    }
}
