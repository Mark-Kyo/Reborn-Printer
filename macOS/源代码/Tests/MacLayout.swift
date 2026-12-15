import AppKit
import SwiftUI
import PDFKit

// Build only with --screens. No printer discovery, network, or system print calls.
@main @MainActor struct MacLayout {
    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let appearance = NSAppearance(named: .aqua)
        NSApp.appearance = appearance
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        let settings = UserDefaults(suiteName: UUID().uuidString)!
        let model = PrintModel(defaults:settings,submit:{ _,_,_,_ in NSPrintInfo(dictionary:[:]) })
        let wifi = Wireless(gate:model.gate,profile:nil)
        let printer = wifi.current!
        model.selectTarget(printer)
        model.updateCapabilities(printer.capabilities,for:printer.id)
        model.saveProfile(Profile(reload: Reload(),reverse:true,rotateForBook:false,printerName:printer.id),for:printer)
        let sample = URL(fileURLWithPath:"Tests/Acceptance-5-pages.pdf")
        let view = NSHostingView(rootView:MainView(model:model,wifi:wifi,settingsOpen:.constant(false)).environment(\.colorScheme,.light))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:774,height:616),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        view.appearance = appearance
        window.contentView = view
        window.display()
        func save(_ name:String) async throws {
            try await Task.sleep(nanoseconds:260_000_000)
            view.layoutSubtreeIfNeeded()
            guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { fatalError() }
            window.displayIfNeeded()
            view.cacheDisplay(in:view.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
            print(name,view.bounds)
        }
        try await save("home")
        model.open([sample])
        while model.importing != nil { try await Task.sleep(nanoseconds:20_000_000) }
        try await save("default")
        model.copiesText = "3"
        model.proof = true
        model.filter = .exclude
        model.rangeText = "2,4"
        try await save("multiple")
        model.printBatch(front:true)
        try await save("reload")
        model.printBatch(front:false)
        try await save("proof")
        model.continueProof()
        model.printBatch(front:true)
        model.printBatch(front:false)
        model.printAgain()
        model.kind = .automatic
        model.copiesText = "2"
        try await save("auto")
        model.kind = .single
        model.rangeText = "2-5"
        try await save("single")
        model.open([sample,sample,sample])
        while model.importing != nil { try await Task.sleep(nanoseconds:20_000_000) }
        model.kind = .manual
        model.copiesText = "3"
        try await save("stack")
        window.close()
    }
}
