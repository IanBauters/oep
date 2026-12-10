import SwiftUI
import OEPKit

/// The menu's motion timeline: intro, loop region, when buttons appear, music and exits.
/// Drag the yellow edges to change the intro and loop; click or drag the ruler to scrub.
struct MotionTimelineView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var zoom: Double = 40          // points per second
    @State private var dragOrigin: Double?

    let labelWidth: Double = 150
    let lanes: [(String, Double)] = [("Buttons", 44), ("Title", 44), ("Background", 60), ("Music", 44), ("Exits", 44)]

    var body: some View {
        VStack(spacing: 0) {
            header
            if let s = store.selectedScreen, let p = store.project {
                GeometryReader { geo in
                    let fit = (geo.size.width - labelWidth - 30) / max(10, s.totalLength + 2)
                    let pps = max(8, min(zoom, fit * 2))
                    ScrollView(.horizontal) {
                        ZStack(alignment: .topLeading) {
                            lanesView(s, p, pps: pps)
                            ruler(s, pps: pps)
                            playhead(s, pps: pps, height: geo.size.height)
                        }
                        .frame(width: labelWidth + (s.totalLength + 4) * pps, height: geo.size.height, alignment: .topLeading)
                    }
                    .onAppear { zoom = max(12, fit) }
                }
            } else {
                Text("Select a menu screen to see its motion timeline.").font(.system(size: 12)).foregroundStyle(Theme.text3).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.sidebar)
    }

    var header: some View {
        HStack(spacing: 10) {
            Text(store.selectedScreen?.name ?? "Timeline").font(.system(size: 12, weight: .semibold))
            if let s = store.selectedScreen {
                Text("motion timeline · \(formatTime(s.totalLength)) · intro \(String(format: "%.1f", s.introLength)) s, loop \(Int(s.loopLength)) s")
                    .font(.system(size: 12)).foregroundStyle(Theme.text3)
            }
            Spacer()
            Image(systemName: "minus.magnifyingglass").foregroundStyle(Theme.text3)
            Slider(value: $zoom, in: 8...160).frame(width: 120).controlSize(.small)
            Image(systemName: "plus.magnifyingglass").foregroundStyle(Theme.text3)
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(Theme.panel)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    func x(_ t: Double, _ pps: Double) -> Double { labelWidth + t * pps }

    func ruler(_ s: MenuScreen, pps: Double) -> some View {
        let step: Double = pps > 60 ? 1 : pps > 25 ? 2 : 5
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(hex: "#202024")).frame(height: 28)
            ForEach(Array(stride(from: 0.0, through: s.totalLength + 3, by: step)), id: \.self) { t in
                Rectangle().fill(Theme.stroke).frame(width: 1, height: 28).offset(x: x(t, pps))
                Text(formatTime(t)).font(.system(size: 10).monospacedDigit()).foregroundStyle(Theme.text3).offset(x: x(t, pps) + 4, y: 4)
            }
            // Loop region bracket
            Rectangle().fill(Theme.selection.opacity(0.35)).frame(width: s.loopLength * pps, height: 6)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.selection).frame(width: 2) }
                .overlay(alignment: .trailing) { Rectangle().fill(Theme.selection).frame(width: 2) }
                .offset(x: x(s.introLength, pps), y: 22)
            Rectangle().fill(Color.clear).frame(width: labelWidth, height: 28)
                .background(Theme.sidebar)
        }
        .frame(height: 28)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in store.seek((v.location.x - labelWidth) / pps) })
    }

    func playhead(_ s: MenuScreen, pps: Double, height: Double) -> some View {
        Group {
            if let start = store.playStart {
                TimelineView(.animation) { tl in head(store.previewTime(at: tl.date, from: start), pps, height) }
            } else {
                head(store.previewTime, pps, height)
            }
        }
        .allowsHitTesting(false)
    }

    func head(_ t: Double, _ pps: Double, _ height: Double) -> some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Theme.playhead).frame(width: 1, height: height)
            Triangle().fill(Theme.playhead).frame(width: 12, height: 9)
        }
        .offset(x: x(t, pps) - 6)
    }

    func lanesView(_ s: MenuScreen, _ p: StudioProject, pps: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 28)
            // Buttons
            lane("Buttons", 44) {
                clip("Buttons · \(s.buttons.count) · fade in", color: Theme.title, edge: Theme.titleEdge,
                     from: s.buttonsAppearAt, to: s.totalLength, pps: pps,
                     leading: AnyView(EdgeHandle().gesture(timeDrag(pps) { v in store.updateScreen(s.id, coalesce: "appear") { $0.buttonsAppearAt = min(max(0, v), $0.totalLength) } } origin: { s.buttonsAppearAt })))
            }
            // Title
            lane("Title", 44) {
                if s.template.drawTitle && !s.titleText.isEmpty {
                    clip("\(s.titleText) · reveal", color: Theme.title, edge: Theme.titleEdge, from: 0, to: s.introLength, pps: pps)
                    clip("\(s.titleText) · hold", color: Color(hex: "#3C2D61"), edge: Color(hex: "#7E66B8"), from: s.introLength, to: s.totalLength, pps: pps)
                }
            }
            // Background
            lane("Background", 60, bold: true) {
                let name = p.mediaItem(s.backgroundMediaID)?.displayName ?? "\(s.template.kind.displayName) template"
                clip("Intro\n\(name)", color: Color(hex: "#24497D"), edge: Theme.videoEdge, from: 0, to: s.introLength, pps: pps, height: 52,
                     trailing: AnyView(EdgeHandle().gesture(timeDrag(pps) { v in store.updateScreen(s.id, coalesce: "intro") { $0.introLength = (min(max(0, v), 15) * 2).rounded() / 2 } } origin: { s.introLength })))
                clip("Loop · \(Int(s.loopLength)) s · \(name)  ↻", color: Theme.video, edge: Theme.selection, from: s.introLength, to: s.totalLength, pps: pps, height: 52,
                     trailing: AnyView(EdgeHandle().gesture(timeDrag(pps) { v in store.updateScreen(s.id, coalesce: "loop") { $0.loopLength = min(max(4, (v - $0.introLength).rounded()), 60) } } origin: { s.totalLength })))
            }
            // Music
            lane("Music", 44) {
                if let m = p.mediaItem(s.musicID) {
                    clip("\(m.displayName) · loops", color: Theme.audio, edge: Theme.audioEdge, from: 0, to: s.totalLength, pps: pps)
                }
            }
            // Exits: transitions into screens this screen's buttons lead to
            lane("Exits", 44) {
                let targets = s.buttons.compactMap { b -> MenuScreen? in if case .goto(let id) = b.action { return p.screen(id) }; return nil }
                ForEach(Array(targets.enumerated()), id: \.offset) { i, t in
                    clip("→ \(t.name) · \(t.transition.rawValue) \(String(format: "%.1f", t.transitionDuration)) s", color: Color(hex: "#3A3A41"), edge: Color(hex: "#6B6B72"),
                         from: s.introLength + Double(i) * max(2.5, t.transitionDuration + 2), to: s.introLength + Double(i) * max(2.5, t.transitionDuration + 2) + max(2.2, t.transitionDuration + 1.6), pps: pps)
                }
            }
        }
    }

    func lane<C: View>(_ name: String, _ h: Double, bold: Bool = false, @ViewBuilder content: () -> C) -> some View {
        ZStack(alignment: .topLeading) {
            content()
            Text(name).font(.system(size: 11.5, weight: bold ? .semibold : .regular)).foregroundStyle(bold ? Theme.text : Theme.text2)
                .frame(width: labelWidth - 14, height: h, alignment: .leading).padding(.leading, 14)
                .background(Color(hex: "#1D1D21"))
        }
        .frame(height: h, alignment: .topLeading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
    }

    func clip(_ text: String, color: Color, edge: Color, from: Double, to: Double, pps: Double, height: Double = 34,
              leading: AnyView? = nil, trailing: AnyView? = nil) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(2)
            .padding(.horizontal, 8)
            .frame(width: max(8, (to - from) * pps), height: height, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(edge, lineWidth: 1))
            .overlay(alignment: .leading) { leading }
            .overlay(alignment: .trailing) { trailing }
            .offset(x: x(from, pps), y: 4)
    }

    func timeDrag(_ pps: Double, set: @escaping (Double) -> Void, origin: @escaping () -> Double) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { v in
                if dragOrigin == nil { dragOrigin = origin() }
                set((dragOrigin ?? 0) + v.translation.width / pps)
            }
            .onEnded { _ in dragOrigin = nil }
    }
}

struct EdgeHandle: View {
    var body: some View {
        Rectangle().fill(Theme.selection).frame(width: 5).padding(.vertical, 4)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath()
        return p
    }
}
