import SwiftUI

// The output tray's face orientation is unknown. Use the printed face as a
// reference, with the output-slot edge marked, and show the required end pose.
struct ReloadGuide: View {
    let reload: Reload
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start = Date()
    @State private var finished = false

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: reduced || finished)) { tick in
                let elapsed = reduced || finished ? 3 : tick.date.timeIntervalSince(start)
                illustration(elapsed)
            }
            .frame(width: 210, height: 224)
            .background(Color.blue.opacity(0.065), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityHidden(true)
            HStack(spacing: 6) {
                Capsule().fill(.blue).frame(width: 16, height: 5)
                Text(tr("蓝线标示靠出纸口的一端", "Blue marks the output-slot end"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !reduced {
                Button {
                    finished = false
                    start = Date()
                } label: {
                    Label(tr("重播演示", "Replay"), systemImage: "arrow.counterclockwise")
                }.buttonStyle(.borderless)
            }
        }
        .frame(width: 210, height: 282)
        .task(id: start) {
            do { try await Task.sleep(nanoseconds: 2_900_000_000) } catch { return }
            finished = true
        }
    }

    private func illustration(_ elapsed: TimeInterval) -> some View {
        func ease(_ start: Double, _ length: Double) -> Double {
            let t = min(1, max(0, (elapsed - start) / length))
            return t * t * (3 - 2 * t)
        }
        let turn = ease(0.45, 1.25)
        let feed = ease(1.90, 0.85)
        let down = reload.face == .down
        let far = reload.edge == .far
        let axis: (x: CGFloat, y: CGFloat, z: CGFloat) = down ? (far ? (1,0,0) : (0,1,0)) : (0,0,1)
        let lift = sin(.pi * turn)
        return ZStack {
            VStack(spacing: 7) {
                Text(tr("进纸盒", "Input tray")).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Capsule().fill(Color.secondary.opacity(0.45)).frame(width: 156, height: 6)
            }.offset(y: -87)
            ForEach([-1.0, 1.0], id: \.self) { sign in
                Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.blue).offset(x: sign * 79, y: -12 - feed * 24)
                    .opacity(0.3 + 0.7 * feed)
            }
            sheet(printed: !down || turn < 0.5)
                .rotation3DEffect(.degrees((down || far) ? 180 * turn : 0), axis: axis, perspective: 0.42)
                .scaleEffect(1 + 0.045 * lift)
                .offset(y: 26 - 29 * feed - 8 * lift)
        }
    }

    private func sheet(printed: Bool) -> some View {
        let paper = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return ZStack {
            paper.fill(Color(white: 0.83)).offset(y: 5)
            paper.fill(Color(white: 0.94)).offset(y: 2.5)
            paper.fill(.white)
            if printed {
                VStack(alignment: .leading, spacing: 7) {
                    Capsule().fill(Color(red: 0.36, green: 0.47, blue: 0.60)).frame(width: 44, height: 6).padding(.bottom, 3)
                    ForEach([74, 68, 72, 50], id: \.self) { length in
                        Capsule().fill(Color(red: 0.69, green: 0.75, blue: 0.83)).frame(width: CGFloat(length), height: 4)
                    }
                }.offset(y: -7)
            }
            VStack {
                Capsule().fill(.blue).frame(width: 84, height: 5).padding(.top, 6)
                Spacer()
            }
        }
        .frame(width: 102, height: 140)
        .compositingGroup()
        .shadow(color: .black.opacity(0.12), radius: 6, y: 4)
    }
}
