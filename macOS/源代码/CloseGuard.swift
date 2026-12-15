import SwiftUI
import AppKit

@MainActor func confirmLeaving(_ model: PrintModel?, wireless: Bool) -> Bool {
    guard model?.hasWork == true || wireless else { return true }
    let alert = NSAlert()
    alert.messageText = tr("还有未完成的打印任务","Unfinished print job")
    alert.informativeText = tr("继续将放弃尚未提交的背面、试印后的剩余份数或后续文件。已提交的作业仍会打印。","Unsubmitted backs, remaining copies or pending files will be discarded. Submitted jobs will still print.")
    alert.addButton(withTitle:tr("继续处理","Keep working"))
    alert.addButton(withTitle:tr("放弃并关闭","Discard and close"))
    return alert.runModal() == .alertSecondButtonReturn
}

// SwiftUI owns the window delegate. Forward all other delegate callbacks untouched.
struct CloseGuard: NSViewRepresentable {
    let model: PrintModel
    final class Coordinator: NSObject, NSWindowDelegate {
        weak var original: NSWindowDelegate?
        weak var window: NSWindow?
        weak var model: PrintModel?
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to:selector) == true
        }
        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to:selector) == true ? original : super.forwardingTarget(for:selector)
        }
        func windowShouldClose(_ sender:NSWindow) -> Bool {
            guard model?.submitting != true, original?.windowShouldClose?(sender) != false,
                  confirmLeaving(model,wireless:false) else { return false }
            model?.cancelImport()
            model?.calibrating = false
            model?.endJob()
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context:Context) -> NSView { NSView() }
    func updateNSView(_ view:NSView, context:Context) {
        let proxy = context.coordinator
        proxy.model = model
        DispatchQueue.main.async { [weak view, weak proxy] in
            guard let window = view?.window, let proxy, window.delegate !== proxy else { return }
            proxy.window = window
            proxy.original = window.delegate
            window.delegate = proxy
        }
    }
    static func dismantleNSView(_ nsView:NSView, coordinator:Coordinator) {
        if let window = coordinator.window, window.delegate === coordinator { window.delegate = coordinator.original }
    }
}
