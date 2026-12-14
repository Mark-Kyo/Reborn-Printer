import SwiftUI
import ServiceManagement

enum AppTheme: String {
    case system, light, dark
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct PreferencesPage: View {
    @ObservedObject var wifi: Wireless
    @AppStorage("uiTheme") private var theme = "system"
    @AppStorage("uiLanguage") private var language = "system"
    @AppStorage("startPage") private var start = "smart"
    @Environment(\.dismiss) private var dismiss
    @State private var showingNotices = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleShortVersionString"] as? String ?? "2.1") + " (" + (info?["CFBundleVersion"] as? String ?? "") + ")"
    }
    private func setting<Content:View>(_ icon:String,_ title:String,@ViewBuilder content:()->Content) -> some View {
        HStack(spacing:10) {
            Image(systemName:icon).foregroundStyle(.secondary).frame(width:22).accessibilityHidden(true)
            Text(title).fontWeight(.medium)
            Spacer(minLength:8)
            content().labelsHidden().accessibilityLabel(title)
        }.frame(minHeight:31)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(tr("设置","Settings")).font(.title2.weight(.semibold))
                Spacer()
                Button(tr("完成","Done")){ dismiss() }.keyboardShortcut(.defaultAction)
            }
            VStack(spacing:10) {
                setting("circle.lefthalf.filled",tr("外观","Appearance")) {
                    Picker("",selection:$theme) {
                        Text(tr("跟随系统","System")).tag("system")
                        Text(tr("浅色","Light")).tag("light")
                        Text(tr("深色","Dark")).tag("dark")
                    }.pickerStyle(.segmented).frame(width:232)
                }
                Divider()
                setting("globe",tr("语言","Language")) {
                    Picker("",selection:$language) {
                        Text(tr("跟随系统","System")).tag("system")
                        Text("简体中文").tag("zh")
                        Text("English").tag("en")
                    }.frame(width:184)
                }
                Divider()
                setting("macwindow",tr("启动页","Open at launch")) {
                    Picker("",selection:$start) {
                        Text(tr("智能双面打印","Smart Duplex Printing")).tag("smart")
                        Text(tr("无线打印","Wireless Printing")).tag("wireless")
                    }.frame(width:184)
                }
            }.padding(16).panel(16)
            VStack(spacing:9) {
                setting("power",tr("登录时自动启动","Open at login")) {
                    Toggle("",isOn:Binding(get:{wifi.login},set:wifi.setLogin))
                }
                Divider()
                setting("moon",tr("共享期间接通电源时防止自动休眠","Stay awake while sharing on AC power")) {
                    Toggle("",isOn:$wifi.awake)
                }
            }.toggleStyle(.switch).padding(16).panel(16)
            Text(tr("关于","About")).font(.headline).foregroundStyle(.secondary)
            HStack(spacing:12) {
                printerArt.resizable().scaledToFit().frame(width:50,height:50)
                VStack(alignment:.leading,spacing:4) {
                    Text("Reborn Printer  \(version)").font(.headline)
                    Link("© 2026 Mark-Kyo",destination:URL(string:"https://github.com/Mark-Kyo")!).font(.callout)
                }
                Spacer()
                Button(tr("MIT 与第三方声明","MIT & Credits")) { showingNotices = true }
                    .buttonStyle(ActionStyle())
            }
        }
        .padding(24).frame(width:524)
        .background { WindowMaterial() }
        .preferredColorScheme(AppTheme(rawValue:theme)?.scheme)
        .onAppear { wifi.login = SMAppService.mainApp.status == .enabled }
        .onExitCommand { if !showingNotices && wifi.notice == nil { dismiss() } }
        .sheet(isPresented:$showingNotices) { NoticesPage() }
        .alert("Reborn Printer",isPresented:Binding(get:{wifi.notice != nil},set:{if !$0 {wifi.notice=nil}})) {
            Button(tr("好","OK")) { wifi.notice = nil }
        } message: { Text(wifi.notice ?? "") }
    }
}

private struct NoticesPage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected = "LICENSE"
    private let entries = ["LICENSE","THIRD_PARTY_NOTICES.md","Notices/CUPS.txt","Notices/DNS-SD.txt"]
    private var contents: String {
        guard let file = Bundle.main.resourceURL?.appendingPathComponent(selected),
              let text = try? String(contentsOf:file,encoding:.utf8) else { return tr("找不到声明文件。","Notice unavailable.") }
        return text
    }
    var body:some View {
        VStack(spacing:16) {
            Picker("",selection:$selected) {
                Text("MIT").tag(entries[0])
                Text(tr("致谢","Credits")).tag(entries[1])
                Text("CUPS").tag(entries[2])
                Text("DNS-SD").tag(entries[3])
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView { Text(verbatim:contents).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(16) }
                .id(selected).panel()
            Button(tr("完成","Done")) { dismiss() }.keyboardShortcut(.defaultAction)
        }.padding(20).frame(width:560,height:480)
        .onExitCommand { dismiss() }
    }
}
