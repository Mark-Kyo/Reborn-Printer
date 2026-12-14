import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

private final class Lifecycle: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey:"air") && !UserDefaults.standard.bool(forKey:"web")
    }
}

@main
struct RebornApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var delegate
    @StateObject private var model:PrintModel
    @StateObject private var wifi:Wireless
    @AppStorage("uiTheme") private var theme = "system"
    @AppStorage("uiLanguage") private var language = "system"
    @State private var settingsOpen = false
    init() {
        let model = PrintModel()
        _model = StateObject(wrappedValue:model)
        _wifi = StateObject(wrappedValue:Wireless(gate:model.gate,profile:model.profile))
    }
    var body: some Scene {
        Window("Reborn Printer",id:"main") {
            MainView(model:model,wifi:wifi,settingsOpen:$settingsOpen)
                .id(language)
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

private struct MainView: View {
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
                    .disabled(!model.canNavigate && !wifi.wirelessPage)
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
        .onAppear { model.selectTarget(wifi.current) }
        .onChange(of:wifi.current) { model.selectTarget($0) }
        .onChange(of:model.canNavigate) { if $0 { model.selectTarget(wifi.current) } }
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
        .onChange(of: model.customRange) { editingRange = $0 }
        .sheet(isPresented: $model.previewing) {
            if let document = model.document, !model.pages.isEmpty {
                SelectionPreview(document: document, pages: Array(model.pages), parts: model.parts, index: $previewIndex)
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
                 ? tr("已经提交到系统的打印作业会继续处理。","Jobs already sent to the printer will continue.")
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
                    if document.pageCount == 1 {
                        preview(document)
                    } else {
                        HStack(spacing:16) {
                            settings
                            preview(document)
                        }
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
        }.buttonStyle(ActionStyle()).disabled(wifi.current == nil)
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
                if let printer = wifi.current {
                    Text(printer.name).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    if printer.matches(model.profile) {
                        Label(tr("已校准","Calibrated"),systemImage:"checkmark.circle.fill").foregroundStyle(.green).fixedSize()
                    }
                } else {
                    Text(wifi.available.isEmpty ? wifi.deviceText : tr("请在无线打印中选择设备","Select a device in Wireless Printing")).foregroundStyle(.secondary)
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
                if model.plan.needsBacks { calibrate }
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
        let sheets = model.plan.sheetCount
        if !model.pending.isEmpty {
            return tr("本组 \(pages) 页 · \(sheets) 张纸 · 还有 \(model.pending.count) 份待载入","\(pages) pages · \(sheets) sheets · \(model.pending.count) files remaining")
        }
        let pageText = pages == 1 ? "1 page" : "\(pages) pages"
        let sheetText = sheets == 1 ? "1 sheet" : "\(sheets) sheets"
        return tr("共 \(pages) 页  ·  已选 \(model.pages.count) 页  ·  需要 \(sheets) 张纸","\(pageText)  ·  \(model.pages.count) selected  ·  \(sheetText)")
    }

    private var printerReady: Bool {
        guard let current = wifi.current else { return false }
        return current.id == model.target?.id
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
                Text(tr("每份另起一张纸","Start each file on a new sheet")).font(.headline)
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
            Text(stackHint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var stackHint: String {
        if !model.plan.needsBacks { return tr("本组均为单页文档，一次即可印完。","Each file has one page. Print the stack in a single pass.") }
        if model.parts.contains(where: { !$0.pages.count.isMultiple(of: 2) }) {
            return tr("整叠回纸一次。奇数页文件的末页背面会印一个小圆点，确保走纸。","Reload once. A tiny dot on each spare back keeps the sheets in order.")
        }
        return tr("先打印所有正面，再整叠放回打印背面。","Print all fronts, then reload the stack once for the backs.")
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 11) {
            if model.combined {
                stackSettings
            } else {
                HStack {
                    Text(tr("打印范围","Pages")).font(.headline)
                    Spacer()
                    Picker(tr("打印范围","Pages"), selection: $model.customRange) {
                        Text(tr("全部","All")).tag(false)
                        Text(tr("指定页码","Range")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 186)
                }
                if model.customRange {
                    TextField(tr("例如 1-3，5，8-10","e.g. 1-3, 5, 8-10"), text: $model.rangeText)
                        .focused($editingRange).onExitCommand { editingRange = false }.textFieldStyle(.roundedBorder).controlSize(.large)
                        .accessibilityLabel(tr("指定页码","Page range"))
                    if let error = model.rangeError {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).font(.callout)
                    } else if model.plan.needsBacks {
                        Text(tr("按原文顺序自动去重，所选第一页印在正面。","Duplicates are removed. The first selection starts on the front."))
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text(tr("用逗号分隔多个页码，或用短横线指定范围。","Use commas to separate pages and a hyphen for a range."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if model.plan.needsBacks {
                duplexSettings
                Spacer(minLength: 0)
                Divider()
                pageRow(tr("正面","Front"), model.plan.fronts)
                pageRow(tr("背面","Back"), model.plan.backs)
            } else {
                Spacer(minLength: 0)
                if !model.pages.isEmpty {
                    Divider()
                    pageRow(tr("打印页码","Pages to print"), model.plan.fronts)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panel()
    }

    @ViewBuilder private var duplexSettings: some View {
        Divider()
        HStack {
            Text(tr("翻页方式","Flip on")).font(.headline)
            Spacer()
            Button { moreSettings = true } label: {
                Label(tr("背面和回纸设置","Back & reload settings"), systemImage: "gearshape")
            }
            .buttonStyle(.plain).foregroundStyle(accent)
            .popover(isPresented: $moreSettings) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("背面和回纸设置","Back & reload settings")).font(.headline)
                    Picker(tr("背面页序","Back order"), selection: $model.reverse) {
                        Text(tr("升序","Ascending")).tag(false)
                        Text(tr("降序","Descending")).tag(true)
                    }.pickerStyle(.segmented)
                    Toggle(tr("竖向纸沿左边翻时，背面旋转 180°","Rotate backs 180° for portrait left-edge binding"), isOn: $model.rotate)
                    reloadPickers
                    HStack {
                        Spacer()
                        Button(tr("完成","Done")) { moreSettings = false }.keyboardShortcut(.defaultAction)
                    }
                }.padding(20).frame(width: 440)
                .onExitCommand { moreSettings = false }
            }
        }
        HStack(spacing: 10) {
            edgeButton(.left, tr("沿左边翻","Left edge"), "book")
            edgeButton(.top, tr("沿上边翻","Top edge"), "calendar")
        }
        if let last = model.plan.unpaired {
            HStack {
                Text(tr("奇数页回纸","Odd page")).font(.headline)
                Spacer()
                Picker(tr("奇数页回纸","Odd page"), selection: $model.reloadAll) {
                    Text(tr("整叠放回","Reload all")).tag(true)
                    Text(tr("取出末页","Set aside")).tag(false)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 186)
            }
            Text(model.reloadAll ? tr("第 \(last) 页背面会印一个小圆点，确保正确走纸。","A small dot on the back of page \(last) ensures it feeds.") :
                 tr("回纸前先取出第 \(last) 页所在的纸，背面完全留白。","Remove page \(last) before reloading to keep its back blank."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func edgeButton(_ edge: BindingEdge, _ title: String, _ symbol: String) -> some View {
        let selected = model.edge == edge
        return Button { model.edge = edge } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 16))
                Text(title).fontWeight(.medium)
                Image(systemName: "checkmark.circle.fill").font(.callout).opacity(selected ? 1:0).accessibilityHidden(true)
            }
            .foregroundStyle(selected ? accent : Color.secondary)
            .frame(maxWidth: .infinity).frame(height: 40)
            .background(selected ? accent.opacity(0.085) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? accent.opacity(0.6) : .primary.opacity(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                            if model.plan.needsBacks {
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
        }.padding(16).frame(width: document.pageCount == 1 ? nil : 268).panel()
    }

    private var actions: some View {
        let duplex = model.plan.needsBacks
        let action: PrintAction = duplex ? .fronts : .single
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let exported = model.exported {
                    Text(tr("已导出到「\(exported)」","Exported to “\(exported)”")).lineLimit(1).truncationMode(.middle)
                } else {
                    Text(tr("系统打印窗口选「所有页」，无需再次选页。","Select All Pages in the print dialog.")).fontWeight(.medium)
                }
                Text(duplex ? tr("1 份 · 单面 · 每张 1 页 · 正常顺序 · 两轮保持相同设置","1 copy · Single-sided · 1 page per sheet · Normal order") :
                        tr("单面打印，无需放回纸张。","Print single-sided in one pass."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: model.export) {
                Label(duplex ? tr("导出分轮 PDF","Export PDFs") : tr("导出 PDF","Export PDF"), systemImage: "square.and.arrow.up")
            }.buttonStyle(ActionStyle())
            Button { if !printBlocked { model.printBatch(front: true) } } label: {
                Label(action.title, systemImage: "printer.fill")
            }.buttonStyle(ActionStyle(primary: true)).keyboardShortcut("p").disabled(printBlocked)
                .help(printerReady ? action.title + " (⌘P)" : wifi.statusHint)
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
            Label(tr("打印任务已提交","Sent to printer"), systemImage: "checkmark.circle.fill")
                .font(.title2.weight(.semibold)).foregroundStyle(accent)
            Text(!model.plan.needsBacks ? tr("本次为单面打印，无需回纸。","Single-sided printing. No need to reload.") :
                 tr("等打印机出纸后检查第 1 张的正反面，并按正面页码整理纸张。","Check both sides of the first sheet, then sort by the front page numbers."))
            if let last = model.plan.setAside {
                Text(tr("将留白背面的第 \(last) 页放回文末。","Return page \(last) to the end with its blank back."))
            }
            if !model.pending.isEmpty {
                Text(tr("还有 \(model.pending.count) 份文档。请等本组全部出纸，取走纸张后再继续。","\(model.pending.count) files remain. Collect this stack before continuing."))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if !model.pending.isEmpty {
                    Button(tr("准备下一组","Prepare Next Stack"), action: model.nextStack)
                        .buttonStyle(ActionStyle(primary: true))
                }
                Button(action: returnHome) {
                    Label(tr("返回首页","Return Home"), systemImage: "house")
                }.buttonStyle(ActionStyle(primary: model.pending.isEmpty))
                    .keyboardShortcut(.cancelAction)
                    .help(tr("返回首页 (Esc)","Return Home (Esc)"))
                Button(model.combined ? tr("重印本组","Repeat Stack") : tr("再印一份","Print Again"),
                       action: model.printAgain).buttonStyle(ActionStyle())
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
                Text(tr("放入两张普通纸，选择以后要用的打印机和进纸盒。校准页为竖向。","Load two plain sheets and select the printer and tray you will use. Print in portrait."))
                printSettings
                Button(tr("打印校准正面…","Print Calibration Fronts…")) { model.printCalibration(front: true) }
                    .buttonStyle(ActionStyle(primary: true))
            case .reload:
                Text(tr("等两张纸出完，再放回进纸盒","Wait for both sheets, then reload the tray")).font(.title2.weight(.semibold))
                Text(tr("拿起纸之前，认准靠出纸口的一端。选好纸面和进纸方向，再把两张纸整叠放回原进纸盒。","Note the end closest to the output slot. Choose how to reload, then return both sheets to the original tray."))
                reloadPickers
                Text(tr("翻整叠纸时，别逐张调换位置。","Keep the sheets in the same order."))
                    .foregroundStyle(.secondary)
                printSettings
                Button(tr("纸已放好，打印 A、B…","Paper Reloaded, Print A and B…")) { model.printCalibration(front: false) }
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
        Text(tr("系统打印窗口选「所有页」，无需再次选页。每轮打印 1 份、正常顺序、单面、每张 1 页。两轮使用相同的打印机、进纸盒和纸张方向。","Select All Pages, 1 copy, normal order, single-sided and 1 page per sheet. Use the same printer, tray and orientation for both passes."))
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
                Text(previewTitle(index, pages: pages, parts: parts) + (pages.count > max(1, parts.count) ? " · " + sheetLabel(index, parts: parts) : ""))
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
