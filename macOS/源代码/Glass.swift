import SwiftUI

// NSGlassEffectView is part of AppKit on macOS 26+. The ObjC factory uses
// public selectors so a binary built with an older SDK can adopt it too.
private struct MaterialView: NSViewRepresentable {
    let window: Bool
    let radius: CGFloat
    func makeNSView(context: Context) -> NSView {
        if !window, #available(macOS 26.0, *), let glass = RBGlassSurface(radius) {
            return glass
        }
        let view = NSVisualEffectView()
        view.material = window ? .underWindowBackground : .popover
        view.blendingMode = window ? .behindWindow : .withinWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ nsView:NSView,context:Context) {}
}

struct WindowMaterial: View {
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack {
            if solid || contrast == .increased {
                Color(nsColor:.windowBackgroundColor)
            } else {
                MaterialView(window:true,radius:0)
                let light = scheme == .light
                (light ? Color(red:0.945,green:0.962,blue:0.99) : Color(red:0.096,green:0.105,blue:0.135))
                    .opacity(light ? 0.72 : 0.81)
                RadialGradient(colors:[Color.cyan.opacity(light ? 0.12 : 0.10),.clear],center:.topTrailing,startRadius:0,endRadius:510)
                RadialGradient(colors:[Color.blue.opacity(light ? 0.10 : 0.12),.clear],center:.topLeading,startRadius:0,endRadius:480)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

struct Surface: View {
    let radius: CGFloat
    var floating = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let edge = RoundedRectangle(cornerRadius:radius, style:.continuous)
        let dark = scheme == .dark
        let opaque = solid || contrast == .increased
        ZStack {
            if opaque {
                edge.fill(Color(nsColor:.controlBackgroundColor))
            } else if floating {
                MaterialView(window:false,radius:radius).clipShape(edge)
            } else {
                edge.fill(dark ? Color.white.opacity(0.066) : Color.white.opacity(0.76))
            }
            if !opaque {
                edge.strokeBorder(LinearGradient(colors:[.white.opacity(dark ? 0.17:0.92), .white.opacity(dark ? 0.03:0.45)],startPoint:.top,endPoint:.bottom),lineWidth:1)
            }
            edge.stroke(.primary.opacity(contrast == .increased ? 0.52 : (dark ? 0.05:0.06)),lineWidth:0.6)
        }
        .shadow(color:Color.black.opacity(opaque ? 0 : (dark ? 0.13 : 0.045)),radius:floating ? 4:9,y:floating ? 2:4)
        .allowsHitTesting(false)
    }
}

extension View {
    func panel(_ radius: CGFloat = 18) -> some View {
        background { Surface(radius:radius) }
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false
    var large = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    func makeBody(configuration: Configuration) -> some View {
        let height:CGFloat = large ? 42 : 34
        configuration.label
            .font(.system(size:large ? 15 : 13,weight:.medium))
            .foregroundStyle(primary ? Color.white : .primary)
            .padding(.horizontal,large ? 22:15).frame(height:height)
            .background {
                if primary {
                    Capsule().fill(Color(red:0.03,green:0.37,blue:0.87))
                        .overlay(Capsule().fill(LinearGradient(colors:[.white.opacity(0.11),.clear],startPoint:.top,endPoint:.bottom)))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.24),lineWidth:1))
                        .shadow(color:Color.blue.opacity(contrast == .increased ? 0:0.21),radius:5,y:3)
                } else {
                    Surface(radius:height/2,floating:true)
                }
            }
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.77 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduced ? 0.975 : 1)
            .animation(reduced ? nil : .easeOut(duration:0.12),value:configuration.isPressed)
    }
}

struct ModePicker: View {
    @Binding var wireless:Bool
    @Namespace private var capsule
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    private func tab(_ remote:Bool,_ title:String,_ icon:String) -> some View {
        let selected = remote == wireless
        return Button {
            guard !selected else { return }
            withAnimation(reduced ? nil : .interactiveSpring(response:0.26,dampingFraction:0.95)) { wireless = remote }
        } label: {
            HStack(spacing:7) {
                Image(systemName:icon).font(.system(size:13,weight:.medium)).accessibilityHidden(true)
                Text(title).font(.system(size:13,weight:.semibold))
            }.lineLimit(1).fixedSize(horizontal:true,vertical:false)
                .padding(.horizontal,16).frame(minWidth:164,minHeight:32)
                .foregroundStyle(selected ? Color.primary : .secondary)
                .background {
                    if selected {
                        Capsule().fill(scheme == .light ? Color.white : Color(white:0.32))
                            .overlay(Capsule().strokeBorder(.primary.opacity(0.06),lineWidth:0.6))
                            .shadow(color:.black.opacity(0.12),radius:2,y:1)
                            .matchedGeometryEffect(id:"tab",in:capsule)
                    }
                }.contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
    var body:some View {
        HStack(spacing:0) {
            tab(false,tr("智能双面打印","Smart Duplex Printing"),"doc.on.doc")
                .keyboardShortcut(wireless ? .cancelAction : nil)
            tab(true,tr("无线打印","Wireless Printing"),"wifi")
        }
        .padding(4).background { Surface(radius:20,floating:true) }
        .opacity(enabled ? 1:0.65)
    }
}

// A loose PNG in the bundle is also available when built without an asset catalog.
let printerArt: Image = {
    if let url = Bundle.main.url(forResource:"Printer",withExtension:"png"),
       let picture = NSImage(contentsOf:url) {
        return Image(nsImage:picture)
    }
    return Image(systemName:"printer.fill")
}()
