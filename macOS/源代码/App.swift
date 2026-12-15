import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

private final class Lifecycle: NSObject, NSApplicationDelegate {
    weak var model: PrintModel?
    weak var wifi: Wireless?
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if model?.submitting == true { return .terminateCancel }
        return confirmLeaving(model, wireless:wifi?.waiting == true) ? .terminateNow : .terminateCancel
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey:"air") && !UserDefaults.standard.bool(forKey:"web")
    }
}

#if !SCREEN_TEST
@main
#endif
struct RebornApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var delegate
    @StateObject private var model:PrintModel
    @StateObject private var wifi:Wireless
    @AppStorage("uiTheme") private var theme = "system"
    @AppStorage("uiLanguage") private var language = "system"
    @State private var settingsOpen = false
    init() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey:"copied21") {
            let old = defaults.persistentDomain(forName:"local.rebornprinter.mac") ?? [:]
            for key in ["calibration","queue","uiLanguage","uiTheme","awake","startPage"] {
                if let value = old[key] { defaults.set(value,forKey:key) }
            }
            defaults.set(true,forKey:"copied21")
        }
        let model = PrintModel()
        _model = StateObject(wrappedValue:model)
        _wifi = StateObject(wrappedValue:Wireless(gate:model.gate,profile:model.profile))
    }
    var body: some Scene {
        Window("Reborn Printer",id:"main") {
            MainView(model:model,wifi:wifi,settingsOpen:$settingsOpen)
                .id(language)
                .onAppear { delegate.model = model; delegate.wifi = wifi }
                .background(CloseGuard(model:model))
                .preferredColorScheme(AppTheme(rawValue:theme)?.scheme)
                .sheet(isPresented:$settingsOpen) { PreferencesPage(wifi:wifi) }
                .onOpenURL { wifi.wirelessPage = false; model.open([$0]) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width:774,height:616)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing:.appSettings) {
                Button(tr("设置…","Settings…")) { settingsOpen = true }
                    .keyboardShortcut(",",modifiers:.command).disabled(!model.canNavigate)
            }
            CommandGroup(after:.newItem) {
                Button(tr("打开 PDF 或 Word…","Open PDF or Word…")) { wifi.wirelessPage = false; model.choose() }
                    .keyboardShortcut("o").disabled(!model.canOpen)
            }
        }
        MenuBarExtra("Reborn Printer",systemImage:"printer",isInserted:Binding(get:{wifi.active},set:{_ in})) {
            PrinterMenu(wifi:wifi).id(language)
        }
    }
}

struct MainView: View {
    @ObservedObject var model: PrintModel
    @ObservedObject var wifi: Wireless
    @Binding var settingsOpen: Bool
    @State private var confirmsReset = false
    @State private var confirmsBacks = false
    @State private var showsDevices = false

    @State private var targeting = false
    @State private var moreSettings = false
    @State private var showsFiles = false
    @State private var previewIndex = 0
    @FocusState private var editingRange: Bool

    private var accent: Color { .accentColor }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing:18) {
            ZStack {
                ModePicker(wireless:$wifi.wirelessPage)
                    .disabled(!model.canSwitchDevice && !wifi.wirelessPage)
                HStack {
                    ConnectionIndicator(wifi:wifi, details:$showsDevices)
                    Spacer()
                    Button { settingsOpen = true } label: {
                        Image(systemName:"gearshape").font(.system(size:16,weight:.medium))
                            .frame(width:36,height:36).background { Surface(radius:18,floating:true) }
                            .contentShape(Circle())
                    }.buttonStyle(.plain).disabled(!model.canNavigate)
                        .help(tr("设置","Settings")).accessibilityLabel(tr("设置","Settings"))
                }
            }
            Group {
                if wifi.wirelessPage {
                    WirelessView(wifi:wifi)
                } else {
                    workspace
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .transaction { $0.animation = nil }
        }
        .padding(.horizontal,24)
        .padding(.top,8).padding(.bottom,22)
        .frame(width:774,height:616)
        .background { WindowMaterial() }
        .disabled(model.submitting)
        .overlay {
            if model.submitting {
                HStack(spacing:10) {
                    ProgressView().controlSize(.small)
                    Text(tr("正在提交到打印队列…","Submitting to the print queue…"))
                }.padding(18).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
            }
        }
        .onAppear { model.selectTarget(wifi.current) }
        .onChange(of:wifi.current) { model.selectTarget($0) }
        .onChange(of:model.canSwitchDevice) { if $0 { model.selectTarget(wifi.current) } }
        .task(id: model.target?.id) {
            guard let device = model.target else { return }
            #if SCREEN_TEST
            let caps = device.capabilities
            #else
            let caps = await Task.detached(priority:.userInitiated) { device.readCapabilities() }.value
            #endif
            guard !Task.isCancelled else { return }
            model.updateCapabilities(caps, for:device.id)
        }
        .onChange(of:model.canSwitchDevice) { wifi.localLocked = !$0 }
        .onReceive(model.$profile) { wifi.profile = $0 }
        .overlay {
            if targeting && model.canOpen {
                RoundedRectangle(cornerRadius: 18).strokeBorder(accent, lineWidth: 2)
                    .background(accent.opacity(0.07)).padding(6).allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $targeting) { items in
            guard model.acceptDrop(items) else { return false }
            wifi.wirelessPage = false
            return true
        }
        .onChange(of: model.pages) { _ in previewIndex = 0 }
        .onChange(of: model.document) { _ in previewIndex = 0 }
        .onChange(of:model.copiesText) { _ in
            if model.copies == 1 { model.proof = false; model.collate = true }
            model.exported = nil
        }
        .onChange(of:model.kind) { _ in model.exported = nil }
        .onChange(of:model.proof) { _ in model.exported = nil }
        .sheet(isPresented: $model.previewing) {
            if let document = model.document, !model.pages.isEmpty {
                SelectionPreview(document: document, pages: Array(model.pages), parts: model.parts, duplex:model.plan.duplex, index: $previewIndex)
            }
        }
        .alert("Reborn Printer", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button(tr("好","OK"), role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
        .alert(tr("纸张已放回进纸盒？","Is the paper back in the tray?"), isPresented: $confirmsBacks) {
            Button(tr("打印背面…","Print Backs…")) {
                if printerReady { model.printBatch(front: false) }
            }.disabled(!printerReady)
            Button(tr("取消","Cancel"), role: .cancel) {}
        } message: {
            Text(model.reload.description)
        }
        .confirmationDialog(tr("结束这次打印？","End this print job?"), isPresented: $confirmsReset) {
            Button(tr("结束并返回首页","End and Return Home"), role: .destructive, action: model.endJob)
        } message: {
            Text(model.pending.isEmpty
                 ? tr("尚未提交的背面或剩余份数将被放弃，已提交的作业会继续处理。","Unsubmitted backs or copies will be discarded. Submitted jobs will continue.")
                 : tr("还剩 \(model.pending.count) 份文档未载入。返回首页会清空队列，已提交的任务将继续打印。","Returning home clears \(model.pending.count) queued files. Submitted jobs will continue."))
        }
    }

    @ViewBuilder private var workspace:some View {
        if let name = model.importing {
            VStack(spacing:14) {
                ProgressView()
                Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
                if let url = model.pending.first, ["doc","docx"].contains(url.pathExtension.lowercased()) {
                    Text(tr("首次使用时，请允许访问 Word 临时目录并控制 Microsoft Word。","Allow access to the Word temporary folder and Microsoft Word when prompted."))
                        .foregroundStyle(.secondary)
                }
                Button(tr("取消并返回首页","Cancel and Return Home"), action:model.cancelImport)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).panel()
        } else if model.calibrating {
            VStack(spacing:16) {
                printerStrip
                calibrationContent.padding(28).frame(maxWidth:.infinity,alignment:.leading).panel()
                Spacer()
            }
        } else if let document = model.document {
            VStack(spacing:14) {
                fileCard
                switch model.stage {
                case .ready:
                    HStack(spacing:16) {
                        settings
                        preview(document)
                    }
                    actions
                case .reload:
                    reloadContent.padding(.horizontal,26).padding(.vertical,18)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).panel()
                case .complete:
                    completeContent.padding(26).frame(maxWidth:.infinity,alignment:.leading).panel()
                    Spacer()
                }
            }
        } else {
            VStack(spacing:15) {
                welcome
                printerStrip
            }
        }
    }

    private var calibrate:some View {
        Button(action:model.startCalibration) {
            Label(tr("校准打印机","Calibrate Printer"),systemImage:"slider.horizontal.3")
        }.buttonStyle(ActionStyle()).disabled(wifi.current == nil || !model.canSwitchDevice || !model.capabilitiesReady)
    }

    private var printerStrip:some View {
        HStack(spacing:12) {
            Image(systemName:"printer").font(.system(size:19,weight:.medium))
                .foregroundStyle(.secondary).frame(width:28)
            if model.calibrating {
                Text(tr("打印机校准","Printer Calibration")).font(.headline)
                Spacer()
                Button(tr("退出校准","Exit Calibration")) {
                    if let saved = model.profile { model.apply(saved) } else { model.reload = Reload() }
                    model.gate.release("local"); model.calibrating = false
                }.buttonStyle(ActionStyle())
            } else {
                printerPicker.frame(maxWidth:300)
                if model.calibrated {
                    Label(tr("已校准","Calibrated"),systemImage:"checkmark.circle.fill").foregroundStyle(.green).fixedSize()
                }
                if !wifi.hasNetwork {
                    Label(wifi.networkText,systemImage:"wifi.slash").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                calibrate
            }
        }.padding(.horizontal,8)
    }

    private var welcome: some View {
        let shape = RoundedRectangle(cornerRadius:24,style:.continuous)
        return VStack(spacing:0) {
            printerArt.resizable().interpolation(.high).scaledToFit()
                .frame(width:156,height:156)
                .shadow(color:Color.blue.opacity(scheme == .dark ? 0.15 : 0.09),radius:14,y:7)
                .offset(y:targeting && !reduced ? -5 : 0)
                .animation(reduced ? nil : .easeOut(duration:0.18),value:targeting)
                .accessibilityHidden(true)
            Text(targeting ? tr("松开以打开文档","Release to open") : tr("拖入文档开始打印","Drop documents to print"))
                .font(.system(size:23,weight:.semibold)).padding(.top,10)
            Text(tr("PDF   ·   DOCX   ·   DOC     支持多选","PDF   ·   DOCX   ·   DOC     Multiple files supported")).font(.system(size:13,weight:.medium)).foregroundStyle(.secondary).padding(.top,8)
            Button(action:model.choose) {
                HStack(spacing:9) {
                    Image(systemName:"folder").accessibilityHidden(true)
                    Text(tr("选择文件","Choose Files"))
                    Text("⌘O").font(.system(size:12,weight:.medium)).opacity(0.85)
                }
            }
            .buttonStyle(ActionStyle(primary:true,large:true)).padding(.top,25)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background { RadialGradient(colors:[Color.blue.opacity(0.08),.clear],center:UnitPoint(x:0.5,y:0.32),startRadius:10,endRadius:234).clipShape(shape) }
        .panel(24)
        .overlay(shape.inset(by:10).strokeBorder(.secondary.opacity(0.22),style:StrokeStyle(lineWidth:1,dash:[4,5])))
    }

    private var fileCard: some View {
        let ext = (model.fileName as NSString).pathExtension.uppercased()
        let color: Color = ext == "PDF" ? .red : accent
        return HStack(spacing: 12) {
            Text(ext).font(.system(size: 11, weight: .bold, design: .rounded))
                .frame(width: 44, height: 46).foregroundStyle(color)
                .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(model.combined ? (model.fileName as NSString).deletingPathExtension : model.fileName).font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(model.fileName)
                Text(fileDetails)
                    .foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer()
            if model.stage == .ready {
                if model.plan.needsBacks && model.remaining == 0 && model.calibrated { calibrate }
                if model.canOpen {
                    Button(action: model.choose) {
                        Label(tr("更换文件","Replace"), systemImage: "arrow.triangle.2.circlepath")
                    }.buttonStyle(ActionStyle())
                }
                Button(action: returnHome) {
                    Image(systemName: "house").frame(width: 22, height: 22)
                }.buttonStyle(ActionStyle())
                    .keyboardShortcut(editingRange ? nil : .cancelAction)
                    .help(tr("返回首页 (Esc)","Return Home (Esc)")).accessibilityLabel(tr("返回首页","Return Home"))
            }
        }.padding(.horizontal,6).padding(.vertical,2)
    }

    private var fileDetails: String {
        let pages = model.document?.pageCount ?? 0
        if model.proofPending || model.proof && model.copies > 1 && model.stage == .reload && model.remaining == 0 {
            return tr("试印 1 份 · \(model.plan.sheetCount) 张纸 · 剩余 \(model.copies-1) 份","Test copy · \(model.plan.sheetCount) sheets · \(model.copies-1) remaining")
        }
        if model.remaining > 0 {
            return tr("剩余 \(model.remaining) 份 · 本轮 \(model.plan.sheetCount) 张纸","Remaining ×\(model.remaining) · \(model.plan.sheetCount) sheets")
        }
        let sheets = model.totalSheets
        let text = tr("已选 \(model.pages.count)/\(pages) 页 · \(model.copies) 份 · 共 \(sheets) 张纸","\(model.pages.count)/\(pages) pages · ×\(model.copies) · \(sheets) sheets")
        return model.pending.isEmpty ? text : text + tr(" · 待载入 \(model.pending.count) 个"," · \(model.pending.count) pending")
    }

    private var printerReady: Bool {
        guard let current = wifi.current else { return false }
        return current.id == model.target?.id && model.capabilitiesReady
    }

    private var modalOpen: Bool {
        settingsOpen || confirmsReset || confirmsBacks || model.previewing || model.message != nil
    }

    private var printBlocked: Bool {
        !printerReady || modalOpen || moreSettings || showsFiles || showsDevices || model.printAction == nil
    }

    private func printBacks() {
        guard !printBlocked, model.printAction == .backs else { return }
        // The button explicitly acknowledges reloading. A shortcut needs its own confirmation.
        if NSApp.currentEvent?.type == .leftMouseUp { model.printBatch(front: false) }
        else { confirmsBacks = true }
    }

    private func returnHome() {
        guard !modalOpen, !showsDevices, !moreSettings, !showsFiles, !model.submitting else { return }
        if model.needsExitConfirmation { confirmsReset = true }
        else { model.goHome() }
    }

    private var stackSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("每个文件另起一张","Each file starts fresh")).font(.headline)
                Spacer()
                Button {
                    showsFiles = true
                } label: {
                    Label(tr("文件顺序","File order"), systemImage: "list.number")
                }.buttonStyle(.plain).foregroundStyle(accent)
                    .popover(isPresented: $showsFiles) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(tr("本组按文件名排序","This stack, sorted by filename")).font(.headline)
                            ScrollView {
                                LazyVStack(spacing: 10) {
                                    ForEach(model.parts.indices, id: \.self) { index in
                                        let part = model.parts[index]
                                        HStack {
                                            Text("\(index + 1)").foregroundStyle(.secondary).monospacedDigit()
                                            Text(part.name).lineLimit(1).truncationMode(.middle).help(part.name)
                                            Spacer()
                                            Text(tr("\(part.pages.count) 页","\(part.pages.count) pp.")).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }.frame(height: min(280, CGFloat(model.parts.count * 30)))
                        }.padding(18).frame(width: 350)
                        .onExitCommand { showsFiles = false }
                    }
            }

        }
    }

    private var stackHint: String {
        if !model.plan.needsBacks { return tr("无需回纸。","No reload needed.") }
        if model.parts.contains(where: { !$0.pages.count.isMultiple(of: 2) }) {
            return tr("整叠回纸一次。奇数页文件的末页背面会印一个小圆点，确保走纸。","Reload once. A tiny dot on each spare back keeps the sheets in order.")
        }
        return tr("先打印所有正面，再整叠放回打印背面。","Print all fronts, then reload the stack once for the backs.")
    }

    private var printerPicker: some View {
        Picker(tr("打印机", "Printer"), selection: Binding(get: { wifi.selected }, set: { id in
            if wifi.active && id != wifi.selected {
                let alert = NSAlert()
                alert.messageText = tr("同时切换共享打印机？","Switch the shared printer too?")
                alert.informativeText = tr("旧配对链接将失效，请重新扫码。","The old pairing link will expire. Scan the new code.")
                alert.addButton(withTitle: tr("取消","Cancel"))
                alert.addButton(withTitle: tr("切换","Switch"))
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            }
            wifi.choose(id)
            model.selectTarget(wifi.current)
        })) {
            if wifi.current == nil {
                Text(wifi.available.isEmpty ? wifi.deviceText : tr("选择打印机","Choose printer")).tag(wifi.selected)
            }
            ForEach(wifi.available) { printer in
                Text(printer.name).lineLimit(1).truncationMode(.middle).tag(printer.id)
            }
        }.labelsHidden().disabled(wifi.waiting || !model.canSwitchDevice || wifi.available.isEmpty)
    }

    private var quantity: some View {
        HStack(spacing: 6) {
            Text(tr("份数","Copies")).fontWeight(.medium)
            HStack(spacing:2) {
            Button { model.copiesText = String(max(1,model.copies-1)) } label: {
                Image(systemName:"minus").frame(width:28,height:24).contentShape(Rectangle())
            }.disabled(model.copies <= 1).accessibilityLabel(tr("减少份数","Fewer copies"))
            TextField("1",text:$model.copiesText)
                .textFieldStyle(.plain).monospacedDigit().multilineTextAlignment(.center)
                .frame(width:42,height:22).background(.background,in:Capsule()).accessibilityLabel(tr("打印份数，1 到 99","Copies, 1 to 99"))
            Button { model.copiesText = String(min(99,model.copies+1)) } label: {
                Image(systemName:"plus").frame(width:28,height:24).contentShape(Rectangle())
            }.disabled(model.copies >= 99).accessibilityLabel(tr("增加份数","More copies"))
            }.buttonStyle(.borderless).padding(3).background(.secondary.opacity(0.10),in:Capsule())
            Spacer()
            if model.target?.capabilities.supportsColor == true && !model.usePanel {
                Picker(tr("颜色","Color"),selection:$model.color) {
                    Text(tr("黑白","B&W")).tag(PrintColor.monochrome)
                    Text(tr("彩色","Color")).tag(PrintColor.color)
                }.labelsHidden().pickerStyle(.segmented).frame(width:134)
            }
        }
    }

    @ViewBuilder private var pageControls: some View {
        if model.combined {
            stackSettings
        } else if (model.document?.pageCount ?? 0) > 1 {
            HStack {
                Text(tr("页码","Pages")).fontWeight(.medium)
                Spacer()
                if [.range,.from,.one,.exclude].contains(model.filter) {
                    TextField(model.filter == .from || model.filter == .one ? tr("页码","Page") : tr("如 1-3，5","e.g. 1-3, 5"), text:$model.rangeText)
                        .textFieldStyle(.roundedBorder).frame(maxWidth:142).focused($editingRange)
                        .onExitCommand { editingRange = false }
                        .accessibilityLabel(model.filter.title)
                }
                Picker(tr("打印范围","Pages"), selection: Binding(get:{model.filter},set:{filter in
                    let current = model.pages.isEmpty ? 1 : model.pages[model.pages.index(model.pages.startIndex,offsetBy:min(previewIndex,model.pages.count-1))]
                    model.rangeText = [.one,.from].contains(filter) ? String(current) : ""
                    model.filter = filter
                    editingRange = [.range,.exclude].contains(filter)
                })) {
                    ForEach(PageFilter.allCases,id:\.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width:162)
            }
            if let error = model.rangeError {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true)
            }
        }
    }

    private var moreOptions: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(tr("更多打印设置","More print settings")).font(.headline)
            if model.kind != .automatic {
                Toggle(tr("使用系统打印窗口","Use system print dialog"),isOn:$model.systemPanel)
                Text(tr("可另选纸张、纸盒和颜色。每轮保持 1 份、所有页、单面、正常顺序。","Choose paper, tray and color there. Keep 1 copy, all pages, single-sided and normal order."))
                    .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
            }
            if model.plan.needsBacks {
                Divider()
                Picker(tr("背面页序","Back order"),selection:$model.reverse) {
                    Text(tr("升序","Ascending")).tag(false)
                    Text(tr("降序","Descending")).tag(true)
                }.pickerStyle(.segmented)
                Toggle(tr("竖向纸沿左边翻时，背面旋转 180°","Rotate portrait backs 180° for left binding"),isOn:$model.rotate)
                reloadPickers
            }
            if model.plan.duplex {
                pageRow(model.plan.needsBacks ? tr("正面","Front") : tr("页序","Order"), model.plan.fronts)
                if model.plan.needsBacks { pageRow(tr("背面","Back"),model.plan.backs) }
            }
            HStack { Spacer(); Button(tr("完成","Done")) { moreSettings = false }.keyboardShortcut(.defaultAction) }
        }.padding(20).frame(width:430).onExitCommand { moreSettings = false }
    }

    @ViewBuilder private var outputControls: some View {
        if model.pages.count > max(1, model.parts.count) {
            Picker(tr("打印方式","Mode"),selection:$model.kind) {
                Text(PrintKind.single.title).tag(PrintKind.single)
                Text(PrintKind.manual.title).tag(PrintKind.manual)
                if model.target?.capabilities.duplex.automatic == true {
                    Text(PrintKind.automatic.title).tag(PrintKind.automatic)
                }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            if model.kind == .automatic {
                HStack {
                    Text(tr("翻页方式","Binding")).fontWeight(.medium)
                    Spacer()
                    Picker(tr("翻页方式","Binding"),selection:$model.autoEdge) {
                        ForEach(model.target?.capabilities.duplex.modes.filter({$0 != .single}) ?? [],id:\.self) { side in
                            Text(side == .long ? tr("长边翻转","Long edge") : tr("短边翻转","Short edge")).tag(side)
                        }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:210)
                }
            } else if model.kind == .manual {
                HStack {
                    Text(tr("翻页方式","Binding")).fontWeight(.medium)
                    Spacer()
                    Picker(tr("翻页方式","Binding"),selection:$model.edge) {
                        Label(tr("沿左边翻","Left edge"),systemImage:"book").tag(BindingEdge.left)
                        Label(tr("沿上边翻","Top edge"),systemImage:"calendar").tag(BindingEdge.top)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:210)
                }
                if model.plan.unpaired != nil && model.copies == 1 {
                    HStack {
                        Text(tr("奇数页回纸","Odd page")).fontWeight(.medium)
                        Spacer()
                        Picker(tr("奇数页回纸","Odd page"),selection:$model.reloadAll) {
                            Text(tr("整叠放回","Reload all")).tag(true)
                            Text(tr("取出末页","Set aside")).tag(false)
                        }.labelsHidden().pickerStyle(.segmented).frame(width:210)
                    }
                }
            }
        }
    }

    private var settings: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"printer").foregroundStyle(.secondary)
                printerPicker.frame(maxWidth:.infinity)
                Button { moreSettings = true } label: {
                    Image(systemName:"slider.horizontal.3").frame(width:26,height:22)
                }.help(tr("更多打印设置","More print settings")).accessibilityLabel(tr("更多打印设置","More print settings"))
                    .popover(isPresented:$moreSettings) { moreOptions }
            }
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    quantity
                    if model.copies > 1 {
                        HStack {
                            if model.plan.sheetCount > model.runCopies {
                                Toggle(tr("逐份打印","Collate"),isOn:$model.collate)
                                    .help(tr("关闭后，按每张纸重复打印。","When off, repeat each sheet together."))
                            }
                            Spacer()
                            Toggle(tr("先试印一份","Test one first"),isOn:$model.proof)
                        }
                    } else if model.copies == 0 {
                        Text(tr("请输入 1 到 99 的整数。","Enter a number from 1 to 99.")).foregroundStyle(.red)
                    }
                    pageControls
                    outputControls
                }.padding(.vertical,3).padding(.horizontal,2).frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
            if model.plan.needsBacks {
                pageRow(tr("正面","Front"),model.plan.fronts)
                pageRow(tr("背面","Back"),model.plan.backs)
            } else { pageRow(tr("打印页码","Pages"),model.plan.fronts) }
        }
        .padding(18).frame(maxWidth:.infinity,maxHeight:.infinity).panel()
        .disabled(model.remaining > 0)
    }

    private func pageRow(_ title: String, _ entries: [BatchPage]) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
            Text(pageList(entries)).monospacedDigit().lineLimit(1).truncationMode(.middle)
        }
    }

    private func preview(_ document: PDFDocument) -> some View {
        let pages = model.pages
        let index = pages.isEmpty || previewIndex >= pages.count ? 0 : previewIndex
        return VStack(spacing: 12) {
            HStack {
                Text(tr("所选页预览","Preview")).font(.headline)
                Spacer()
                Button { model.previewing = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 22, height: 20)
                }.buttonStyle(.plain).foregroundStyle(accent).disabled(pages.isEmpty)
                    .help(tr("放大预览","Enlarge preview"))
            }
            if !pages.isEmpty {
                let number = pages[pages.index(pages.startIndex, offsetBy: index)]
                Button { model.previewing = true } label: {
                    PageThumbnail(document: document, number: number).equatable()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(tr("放大预览","Enlarge preview"))
                if pages.count > 1 {
                    HStack {
                        Button { previewIndex = index - 1 } label: { Image(systemName: "chevron.left") }
                            .disabled(index == 0).help(tr("上一页","Previous page"))
                        Spacer()
                        VStack(spacing: 2) {
                            if model.combined, let part = model.parts.firstIndex(where: { $0.pages.contains(number) }) {
                                let page = number - model.parts[part].pages.lowerBound + 1
                                Text(tr("文件 \(part + 1) · 第 \(page) 页","File \(part + 1) · Page \(page)"))
                                    .fontWeight(.medium).help(model.parts[part].name)
                            } else {
                                Text(tr("第 \(number) 页","Page \(number)")).fontWeight(.medium)
                            }
                            if model.plan.duplex {
                                Text(sheetLabel(index, parts: model.parts))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        }.monospacedDigit()
                        Spacer()
                        Button { previewIndex = index + 1 } label: { Image(systemName: "chevron.right") }
                            .disabled(index + 1 >= pages.count).help(tr("下一页","Next page"))
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass").font(.largeTitle)
                    Text(tr("请输入有效页码","Enter a valid page range"))
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.padding(16).frame(width:268).panel()
    }

    private var outputSummary: String {
        if model.usePanel { return tr("系统打印窗口 · 1 份 · 所有页 · 单面","System dialog · 1 copy · All pages · Single-sided") }
        let ink = model.color == .color ? tr("彩色","Color") : tr("黑白","B&W")
        return "A4 · " + model.summaryKind.title + " · " + ink
    }

    private var outputHint: String {
        if !printerReady { return wifi.current == nil ? tr("可先预览或导出 PDF","Preview or export a PDF") : tr("正在读取打印机…","Checking printer…") }
        if model.needsCalibration { return tr("首次手动双面，请先用两张纸校准。","Calibrate with two sheets first.") }
        if model.remaining > 0 { return tr("试印已计入总份数。","Test copy included in total.") }
        if model.proof && model.copies > 1 { return tr("检查试印件后再印剩余份数。","Check the test copy before continuing.") }
        if model.plan.setAside != nil { return tr("回纸前请取出末页。","Set the last sheet aside before reloading.") }
        if model.plan.needsBacks && (model.plan.unpaired != nil || model.combined && model.parts.contains(where: { !$0.pages.count.isMultiple(of:2) })) {
            return tr("末张空白背面印小圆点，整叠回纸。","Reload all sheets. Spare backs get a small dot.")
        }
        return model.plan.needsBacks ? tr("先印正面，再整叠回纸。","Print fronts, then reload the stack.") : tr("一次提交，无需回纸。","One pass. No reload needed.")
    }

    private var commandTitle: String {
        if model.needsCalibration && printerReady { return tr("先校准","Calibrate first") }
        if model.remaining > 0 { return tr("打印剩余 \(model.remaining) 份","Print \(model.remaining) remaining") }
        if model.proof && model.copies > 1 { return tr("试印 1 份","Test one copy") }
        return model.plan.needsBacks ? PrintAction.fronts.title : PrintAction.single.title
    }

    private func beginPrint() {
        guard !printBlocked else { return }
        if model.needsCalibration { model.startCalibration(); return }
        if !model.usePanel {
            let alert = NSAlert()
            alert.messageText = commandTitle + tr("？","?")
            alert.informativeText = (model.target?.name ?? "") + "\n" + outputSummary + "\n" +
                tr("本次 \(model.runCopies) 份，共 \(model.plan.sheetCount) 张纸。","This run · ×\(model.runCopies) · \(model.plan.sheetCount) sheets.")
            alert.addButton(withTitle: commandTitle)
            alert.addButton(withTitle: tr("取消","Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn, printerReady else { return }
        }
        model.printBatch(front:true)
    }

    private var actions: some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:4) {
                Text(model.exported.map { tr("已导出到「\($0)」","Exported to “\($0)”") } ?? outputSummary)
                    .fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(outputHint).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button(action:model.export) {
                Label(tr("导出 PDF","Export PDF"),systemImage:"square.and.arrow.up")
            }.buttonStyle(ActionStyle())
            Button(action:beginPrint) {
                Label(commandTitle,systemImage:"printer.fill")
            }.buttonStyle(ActionStyle(primary:true)).keyboardShortcut("p").disabled(printBlocked)
                .help(printerReady ? commandTitle+" (⌘P)" : wifi.statusHint)
        }.disabled(model.printAction == nil)
    }

    private var reloadContent: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 28) {
                ReloadGuide(reload: model.reload)
                VStack(alignment: .leading, spacing: 13) {
                    Text(tr("等正面全部出纸，再放回纸张","Wait for all fronts before reloading"))
                        .font(.title2.weight(.semibold))
                    if model.combined {
                        Text(stackHint)
                    } else if let last = model.plan.setAside {
                        Text(tr("先取出第 \(last) 页所在的纸，打完背面后再放回文末。","Set aside page \(last). Return it to the end after printing the backs."))
                    } else if let last = model.plan.unpaired {
                        Text(tr("第 \(last) 页也一起放回，它的背面只会印一个小圆点。","Include page \(last). A small dot will print on its back."))
                    }
                    Text(tr("拿起前认准靠出纸口的一端。保持纸张顺序，按图示方向整叠放回原进纸盒。","Note the end nearest the output slot. Keep the stack in order and reload it in the same tray as shown."))
                    VStack(alignment: .leading, spacing: 7) {
                        Label(model.reload.face == .up ? tr("已印面朝上", "Printed side up") : tr("已印面朝下", "Printed side down"),
                              systemImage: model.reload.face == .up ? "doc.text" : "doc")
                        Label(model.reload.edge == .near ? tr("靠出纸口的一端先入", "Feed the blue edge first") :
                                tr("远离出纸口的一端先入", "Feed the unmarked edge first"), systemImage: "arrow.up.to.line")
                    }
                    .font(.headline).foregroundStyle(accent)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    Text(tr("背面页序  \(pageList(model.plan.backs))","Back order  \(pageList(model.plan.backs))"))
                        .lineLimit(2).truncationMode(.middle).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            printSettings
            HStack {
                Button(tr("纸已放好，打印背面…","Paper Reloaded, Print Backs…"), action: printBacks)
                    .buttonStyle(ActionStyle(primary: true)).keyboardShortcut("p").disabled(printBlocked)
                    .help(tr("打印背面 (⌘P)", "Print Backs (⌘P)"))
                Button(tr("结束本次任务…","End Job…"), action: returnHome)
                    .keyboardShortcut(.cancelAction)
                    .help(tr("结束本次任务 (Esc)", "End Job (Esc)"))
                if !printerReady {
                    Text(tr("请重新连接原打印机。","Reconnect the original printer.")).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var completeContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(model.proofPending ? tr("试印任务已提交","Test copy submitted") : tr("打印任务已提交","Sent to printer"), systemImage: "checkmark.circle.fill")
                .font(.title2.weight(.semibold)).foregroundStyle(accent)
            Text(!model.plan.needsBacks ? tr("请在打印机旁确认出纸情况，无需回纸。","Check the printed sheets. No reload needed.") :
                 tr("等打印机出纸后检查第 1 张的正反面，并按正面页码整理纸张。","Check both sides of the first sheet, then sort by the front page numbers."))
            if let last = model.plan.setAside {
                Text(tr("将留白背面的第 \(last) 页放回文末。","Return page \(last) to the end with its blank back."))
            }
            if model.proofPending {
                if !printerReady { Text(tr("请重新连接原打印机。","Reconnect the original printer.")).foregroundStyle(.orange) }
                Text(tr("请取走试印件并检查页序、方向和颜色。确认后继续打印剩余 \(model.copies-1) 份。","Check the test copy for order, orientation and color. Then print the remaining \(model.copies-1)."))
                    .font(.headline)
            } else if !model.pending.isEmpty {
                Text(tr("还有 \(model.pending.count) 份文档。请等本组全部出纸，取走纸张后再继续。","\(model.pending.count) files remain. Collect this stack before continuing."))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if model.proofPending {
                    Button(tr("继续打印剩余 \(model.copies-1) 份","Print remaining \(model.copies-1)")) {
                        model.continueProof()
                        if printerReady { model.printBatch(front:true) }
                    }.buttonStyle(ActionStyle(primary:true)).disabled(!printerReady)
                } else if !model.pending.isEmpty {
                    Button(tr("准备下一组","Prepare Next Stack"), action: model.nextStack)
                        .buttonStyle(ActionStyle(primary: true))
                }
                Button(action: returnHome) {
                    Label(tr("返回首页","Return Home"), systemImage: "house")
                }.buttonStyle(ActionStyle(primary: model.pending.isEmpty && !model.proofPending))
                    .keyboardShortcut(.cancelAction)
                    .help(tr("返回首页 (Esc)","Return Home (Esc)"))
                if model.proofPending {
                    Button(tr("调整设置","Adjust settings"),action:model.adjustAfterProof).buttonStyle(ActionStyle())
                } else {
                    Button(model.combined ? tr("重印本组","Repeat Stack") : tr("再印一份","Print Again"),
                           action:model.printAgain).buttonStyle(ActionStyle())
                }
            }
        }
    }

    private var calibrationContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing:6) {
                ForEach(0..<3,id:\.self) { step in
                    Capsule().fill(step <= (model.calibration == .front ? 0 : model.calibration == .reload ? 1 : 2) ? Color.accentColor : .secondary.opacity(0.2))
                        .frame(width:26,height:4)
                }
            }.accessibilityHidden(true)
            switch model.calibration {
            case .front:
                Text(tr("先在两张纸上打印 1 和 3","Print 1 and 3 on two sheets")).font(.title2.weight(.semibold))
                Text(tr("放入两张普通纸，使用当前打印机的默认纸盒。校准页为竖向。","Load two plain sheets and use the default tray and print in portrait."))
                printSettings
                Button(tr("打印校准正面","Print Calibration Fronts")) { model.printCalibration(front: true) }.disabled(!printerReady)
                    .buttonStyle(ActionStyle(primary: true))
            case .reload:
                Text(tr("等两张纸出完，再放回进纸盒","Wait for both sheets, then reload the tray")).font(.title2.weight(.semibold))
                Text(tr("拿起纸之前，认准靠出纸口的一端。选好纸面和进纸方向，再把两张纸整叠放回原进纸盒。","Note the end closest to the output slot. Choose how to reload, then return both sheets to the original tray."))
                reloadPickers
                Text(tr("翻整叠纸时，别逐张调换位置。","Keep the sheets in the same order."))
                    .foregroundStyle(.secondary)
                printSettings
                Button(tr("纸已放好，打印 A、B","Paper Reloaded, Print A and B")) { model.printCalibration(front: false) }.disabled(!printerReady)
                    .buttonStyle(ActionStyle(primary: true))
            case .result:
                Text(tr("查看编号 1 那张纸","Check the sheet marked 1")).font(.title2.weight(.semibold))
                Text(tr("等两张纸全部出纸，让 1 正对你且箭头朝上。像翻书一样沿左边把纸翻过去。","Hold page 1 facing you with its arrow pointing up. Flip it over the left edge like a book."))
                Picker(tr("背面字母","Letter on back"), selection: $model.backOnOne) {
                    Text("A").tag("A")
                    Text("B").tag("B")
                    Text(tr("背面空白","Blank")).tag("blank")
                }
                .pickerStyle(.segmented)
                if model.backOnOne == "blank" {
                    Text(tr("请用新纸重做，放回时改选另一种朝向。","Start again with fresh paper and change the printed side orientation."))
                    Button(tr("重新打印校准正面","Reprint Calibration Fronts"), action: model.startCalibration)
                } else {
                    Picker(tr("背面箭头","Arrow on back"), selection: $model.match) {
                        Text(tr("朝上","Up")).tag(true)
                        Text(tr("朝下","Down")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    Button(tr("保存校准","Save Calibration"), action: model.finishCalibration)
                        .buttonStyle(ActionStyle(primary: true))
                }
            }
        }
        .padding(.top, 8)
    }

    private var reloadPickers: some View {
        HStack {
            Picker(tr("纸面","Printed side"), selection: $model.reload.face) {
                ForEach(FeedFace.allCases, id: \.self) { Text($0.localized).tag($0) }
            }
            Picker(tr("进纸","Feed"), selection: $model.reload.edge) {
                ForEach(FeedEdge.allCases, id: \.self) { Text($0.localized).tag($0) }
            }
        }
    }

    private var printSettings: some View {
        Text(model.usePanel && !model.calibrating ? tr("系统打印窗口选所有页、1 份、正常顺序、单面、每张 1 页。两轮使用相同的设置。","Use all pages, 1 copy, normal order, single-sided and 1 page per sheet for both passes.") :
            (model.target?.name ?? "") + " · A4 · " + (model.calibrating ? tr("校准 · 黑白","Calibration · B&W") : tr("本轮回纸 \(model.plan.backs.count) 张","Reload \(model.plan.backs.count) sheets")))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func pageList(_ pages: [BatchPage]) -> String {
        guard !pages.isEmpty else { return tr("无","None") }
        let first = pages.prefix(6).map(\.label).joined(separator: tr("、",", "))
        guard pages.count > 6, let last = pages.last else { return first }
        return first + " … " + last.label
    }
}

private struct SelectionPreview: View {
    let document: PDFDocument
    let pages: [Int]
    let parts: [DocumentPart]
    let duplex: Bool
    @Binding var index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(tr("上一页","Previous")) { index -= 1 }
                    .disabled(index == 0)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button(tr("下一页","Next")) { index += 1 }
                    .disabled(index == pages.count - 1)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Spacer()
                Text(previewTitle(index, pages: pages, parts: parts) + (duplex ? " · " + sheetLabel(index, parts: parts) : ""))
                    .lineLimit(1).truncationMode(.middle)
                    .monospacedDigit()
                Spacer()
                Button(tr("完成","Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            PagePreview(document: document, number: pages[index])
        }
        .padding(16)
        .frame(width: 570, height: 560)
    }
}

// The compact preview needs a static page only. The enlarged sheet keeps
// the native PDFView for scrolling and zooming.
private struct PageThumbnail: View, Equatable {
    let document: PDFDocument
    let number: Int

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.document === rhs.document && lhs.number == rhs.number
    }

    var body: some View {
        if let page = document.page(at: number - 1) {
            Image(nsImage: page.thumbnail(of: CGSize(width: 472, height: 620), for: .cropBox))
                .resizable().interpolation(.high).scaledToFit()
                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
        }
    }
}

private struct PagePreview: NSViewRepresentable {
    let document: PDFDocument
    let number: Int

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.autoScales = true
        view.backgroundColor = .clear
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        // Restrict navigation to the current selection, including when scrolling or zooming.
        guard let page = document.page(at: number - 1)?.copy() as? PDFPage else {
            view.document = nil
            return
        }
        let single = PDFDocument()
        single.insert(page, at: 0)
        view.document = single
    }
}

private func previewTitle(_ index: Int, pages: [Int], parts: [DocumentPart]) -> String {
    let number = pages[index]
    if parts.count > 1, let part = parts.first(where: { $0.pages.contains(number) }) {
        let page = number - part.pages.lowerBound + 1
        return part.name + tr(" · 第 \(page) 页"," · Page \(page)")
    }
    return tr("原文第 \(number) 页","Page \(number)")
}

private func sheetLabel(_ index: Int, parts: [DocumentPart]) -> String {
    var offset = index
    var first = 1
    if parts.count > 1, let part = parts.first(where: { $0.pages.contains(index + 1) }) {
        offset = index + 1 - part.pages.lowerBound
        first = part.firstSheet
    }
    let side = offset.isMultiple(of: 2) ? tr("正面","Front") : tr("背面","Back")
    return tr("第 \(first + offset / 2) 张","Sheet \(first + offset / 2)") + " · " + side
}
