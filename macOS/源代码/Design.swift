import SwiftUI
import CoreImage
import ServiceManagement

private func qrImage(_ link:String) -> NSImage? {
    guard let code = CIFilter(name:"CIQRCodeGenerator",parameters:["inputMessage":Data(link.utf8),"inputCorrectionLevel":"M"])?.outputImage else { return nil }
    let output = code.transformed(by:CGAffineTransform(scaleX:6,y:6))
    guard let image = CIContext().createCGImage(output,from:output.extent) else { return nil }
    return NSImage(cgImage:image,size:output.extent.size)
}

struct WirelessView: View {
    @ObservedObject var wifi:Wireless
    @State private var confirm = false
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var sharing:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                printerArt.resizable().scaledToFit().frame(width:44,height:44).accessibilityHidden(true)
                Picker(tr("打印机","Printer"),selection:Binding(get:{wifi.selected},set:wifi.choose)) {
                    if wifi.current == nil { Text(wifi.available.isEmpty ? tr("无","None") : tr("请选择打印机","Choose a printer")).tag(wifi.selected) }
                    ForEach(wifi.available) { Text($0.name).tag($0.id) }
                }.labelsHidden().disabled(wifi.waiting || wifi.localLocked).controlSize(.large)
                Button { wifi.refresh() } label: { Image(systemName:"arrow.clockwise").frame(width:30,height:30).contentShape(Circle()) }
                    .buttonStyle(.borderless).disabled(wifi.waiting).help(tr("刷新打印机","Refresh printers"))
                    .accessibilityLabel(tr("刷新打印机","Refresh printers"))
            }.padding(.bottom,13)
            Divider()
            service("dot.radiowaves.left.and.right",tr("AirPrint 隔空打印","AirPrint"),
                    airDetail,$wifi.air)
            Divider().padding(.leading,46)
            service("qrcode.viewfinder",tr("网页打印","Web Print"),
                    webDetail,$wifi.web)
                .disabled(wifi.waiting)
            if wifi.waiting {
                HStack {
                    Label(tr("等待回纸","Waiting for paper"),systemImage:"arrow.uturn.down")
                    Spacer()
                    Button(tr("放弃背面…","Discard backs…")) { confirm = true }
                }.padding(.bottom,14)
            }
        }.padding(.horizontal,19).padding(.top,13).panel()
    }
    private var pairing:some View {
        VStack(spacing:9) {
            if let image = qrImage(wifi.link) {
                Image(nsImage:image).interpolation(.none).resizable().frame(width:155,height:155)
                    .padding(18).background(.white,in:RoundedRectangle(cornerRadius:14))
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.black.opacity(0.06)))
                    .accessibilityLabel(tr("配对二维码","Pairing QR code"))
            }
            Text(tr("用手机相机扫码","Scan with your phone")).font(.headline)
            Text(wifi.link.components(separatedBy:"/#")[0]).font(.callout.monospacedDigit())
                .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.86)
            Button {
                wifi.copyLink(); copied = true
                DispatchQueue.main.asyncAfter(deadline:.now()+2) { copied = false }
            } label: {
                Label(copied ? tr("已复制","Copied") : tr("复制配对链接","Copy pairing link"),systemImage:copied ? "checkmark":"doc.on.doc")
                    .frame(minWidth:134)
            }.buttonStyle(ActionStyle()).padding(.vertical,4)
            Text(tr("连接同一局域网。链接含密钥，请勿公开分享。","Use the same network. Keep this link private. It includes your access key."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary).font(.callout)
                .fixedSize(horizontal:false,vertical:true)
        }.padding(18).frame(width:240).panel()
    }
    private var connections: some View {
        VStack(spacing:11) {
            HStack {
                Label(wifi.deviceText,systemImage:"printer")
                Spacer()
                Label(wifi.networkText,systemImage:wifi.hasNetwork ? "network" : "wifi.slash")
            }.font(.callout.weight(.medium))
            if !wifi.hasNetwork || wifi.current == nil {
                Divider()
                Text(wifi.statusHint).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(.horizontal,19).padding(.vertical,15).panel()
    }
    private var airDetail: String {
        if !wifi.hasNetwork || wifi.current == nil { return tr("等待设备和局域网就绪","Waiting for printer and network") }
        if wifi.air { return wifi.advertised.isEmpty ? tr("正在发布…","Publishing…") : wifi.advertised }
        return tr("使用 Apple 设备的系统打印菜单。","Print from the system menu on Apple devices.")
    }
    private var webDetail: String {
        if wifi.web && wifi.automatic { return tr("浏览器打印 PDF，支持自动双面。","Print PDFs with automatic duplex.") }
        return tr("在手机或电脑浏览器中打印 PDF。","Print PDFs from a phone or computer.")
    }
    var body:some View {
        let paired = wifi.web && wifi.hasNetwork && wifi.current != nil && !wifi.link.isEmpty
        return VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.top,spacing:16) {
                VStack(alignment:.leading,spacing:16) {
                    sharing
                    connections
                }
                if paired { pairing.transition(.opacity) }
            }
            if wifi.hasNetwork && wifi.current != nil && !wifi.problem.isEmpty {
                HStack {
                    Text(wifi.problem).foregroundStyle(.orange).lineLimit(2).help(wifi.problem)
                    Button(tr("重试","Retry")) { wifi.apply(restart:true) }.disabled(wifi.waiting)
                }
            }
            Label {
                Text(tr("仅在可信局域网开启。传输未加密，AirPrint 无需配对。关闭窗口后仍可打印，退出应用会停止共享。","Use a trusted local network. Traffic is unencrypted and AirPrint requires no pairing. Sharing continues after the window closes and stops when you quit."))
                    .fixedSize(horizontal:false,vertical:true).lineSpacing(2)
            } icon: { Image(systemName:"info.circle") }
            .foregroundStyle(.secondary).font(.callout).padding(.horizontal,6)
        }
        .frame(width:paired ? 726:570)
        .animation(reduced ? nil : .easeOut(duration:0.18),value:paired)
        .onAppear { wifi.refresh() }
        .confirmationDialog(tr("放弃尚未提交的背面？","Discard the unsubmitted backs?"),isPresented:$confirm) {
            Button(tr("放弃背面","Discard backs"),role:.destructive) { wifi.discard() }
        }
        .alert("Reborn Printer",isPresented:Binding(get:{wifi.notice != nil},set:{if !$0 {wifi.notice=nil}})) {
            Button(tr("好","OK")) { wifi.notice=nil }
        } message: { Text(wifi.notice ?? "") }
    }
    private func service(_ icon:String,_ name:String,_ description:String,_ binding:Binding<Bool>) -> some View {
        HStack(spacing:13) {
            Image(systemName:icon).accessibilityHidden(true).font(.system(size:22)).foregroundStyle(Color.accentColor).frame(width:33,height:33)
            VStack(alignment:.leading,spacing:3) {
                Text(name).font(.headline)
                Text(description).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Toggle(name,isOn:binding).toggleStyle(.switch).labelsHidden().disabled((wifi.current == nil || !wifi.hasNetwork) && !binding.wrappedValue)
        }.padding(.vertical,16)
    }
}

struct PrinterMenu: View {
    @ObservedObject var wifi:Wireless
    @Environment(\.openWindow) private var openWindow
    func open(_ wireless:Bool) {
        wifi.wirelessPage = wireless
        NSApp.activate(ignoringOtherApps:true)
        openWindow(id:"main")
    }
    var body:some View {
        Text(wifi.current?.name ?? tr("没有打印机","No printer"))
        Text(wifi.networkText)
        if !wifi.problem.isEmpty { Text(wifi.problem) }
        Divider()
        Toggle("AirPrint",isOn:$wifi.air).disabled(!wifi.air && (wifi.current == nil || !wifi.hasNetwork))
        Toggle(tr("网页打印","Web Print"),isOn:$wifi.web).disabled(wifi.waiting || (!wifi.web && (wifi.current == nil || !wifi.hasNetwork)))
        if wifi.current != nil && wifi.hasNetwork && !wifi.link.isEmpty {
            Button(tr("显示连接二维码","Show QR Code")) { open(true) }
        }
        Divider()
        Button(tr("打开 Reborn Printer","Open Reborn Printer")) { open(false) }
        Button(tr("退出","Quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct ConnectionIndicator: View {
    @ObservedObject var wifi: Wireless
    @Binding var details: Bool
    @State private var revision = 0
    var body: some View {
        Button { details.toggle() } label: {
            HStack(spacing:7) {
                Image(systemName:"printer")
                Text(wifi.checked ? String(wifi.connected.count) : "–").monospacedDigit()
                Divider().frame(height:13)
                Image(systemName:wifi.hasNetwork ? (wifi.networkText == "Wi-Fi" ? "wifi" : "cable.connector") : "wifi.slash")
                Circle().fill(wifi.current != nil && wifi.hasNetwork ? Color.green : Color.orange).frame(width:7,height:7)
            }.foregroundStyle(.secondary).font(.system(size:13,weight:.medium))
            .padding(.horizontal,13).frame(height:34).background { Surface(radius:17,floating:true) }
            .contentShape(Capsule())
        }.buttonStyle(.plain).help(wifi.deviceText+" · "+wifi.networkText)
            .accessibilityLabel(wifi.deviceText+" · "+wifi.networkText)
            .popover(isPresented:$details,arrowEdge:.top) {
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        Text(tr("设备与网络","Devices & Network")).font(.headline)
                        Spacer()
                        Button { revision += 1; wifi.refresh() } label: { Image(systemName:"arrow.clockwise") }
                            .disabled(wifi.checking).help(tr("重新检测","Check again"))
                    }
                    Label(wifi.networkText,systemImage:wifi.hasNetwork ? "network" : "wifi.slash")
                    Divider()
                    Text(wifi.deviceText).font(.callout).foregroundStyle(.secondary)
                    if !wifi.connected.isEmpty {
                        ScrollView {
                            VStack(spacing:10) {
                                ForEach(wifi.connected) { p in
                                    DeviceRow(printer:p, selected:p.id == wifi.selected)
                                }
                            }.id(revision)
                        }.frame(height:min(216,CGFloat(wifi.connected.count * 54 - 10)))
                    }
                    if wifi.checked && wifi.connected.count < wifi.printers.count {
                        let count = wifi.printers.count - wifi.connected.count
                        Text(tr("另有 \(count) 个已安装队列离线或无法确认连接。","\(count) other installed queue(s) are offline or unverified."))
                            .fixedSize(horizontal:false,vertical:true).font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(18).frame(width:352)
                .onAppear { wifi.refresh() }
                .onExitCommand { details = false }
            }
    }
}

private struct DeviceRow: View {
    let printer: Printer
    let selected: Bool
    @State private var capabilities: PrinterCapabilities?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "printer").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(printer.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(printer.name)
                Text(capabilities?.summary ?? tr("正在读取打印机能力…", "Checking capabilities…"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
            if printer.status == .paused { Text(tr("已暂停", "Paused")) }
            else if printer.status != .ready { Text(tr("不可用", "Unavailable")) }
            else if selected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .accessibilityLabel(tr("已选中", "Selected"))
            }
        }
        .frame(height: 44)
        .accessibilityElement(children: .combine)
        .task(id: printer) {
            // Only read visible, connected queues. Never change the shared target.
            capabilities = nil
            let result = await Task.detached(priority: .utility) { [printer] in
                printer.readCapabilities()
            }.value
            if !Task.isCancelled { capabilities = result }
        }
    }
}
