import SwiftUI
import OEPKit

/// The viewer: a live, editable menu. Drag buttons to move them, drag a corner to resize,
/// and see the remote's focus paths drawn as arrows.
struct ViewerView: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                Theme.viewer
                if let screen = store.selectedScreen {
                    LayoutCanvas { scale in
                        if let start = store.playStart {
                            TimelineView(.animation) { tl in
                                MenuEditSurface(screen: screen, scale: scale, time: store.previewTime(at: tl.date, from: start))
                            }
                        } else {
                            MenuEditSurface(screen: screen, scale: scale, time: store.previewTime)
                        }
                    }
                    .padding(18)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.on.rectangle").font(.system(size: 30)).foregroundStyle(Theme.text3)
                        Text("Select a menu screen, or make one with ⌥⌘N.").foregroundStyle(Theme.text2)
                    }
                }
            }
            footer
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            Text(store.selectedScreen?.name ?? "Viewer").font(.system(size: 12, weight: .semibold))
            Text("· Landscape 1920 × 1080").font(.system(size: 12)).foregroundStyle(Theme.text3)
            Spacer()
            Toggle("Focus map", isOn: $store.showFocusMap).toggleStyle(.button).controlSize(.small)
            Toggle("Safe areas", isOn: $store.showSafeAreas).toggleStyle(.button).controlSize(.small)
            SwiftUI.Button { store.addButton(to: store.selectedScreenID, label: "New button", action: .none) } label: { Label("Button", systemImage: "plus") }
                .controlSize(.small).disabled(store.selectedScreen == nil)
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(Theme.viewer)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    var footer: some View {
        HStack(spacing: 14) {
            if let start = store.playStart {
                TimelineView(.periodic(from: .now, by: 0.1)) { tl in
                    Text(formatTimecode(store.previewTime(at: tl.date, from: start))).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.text3)
                }
            } else {
                Text(formatTimecode(store.previewTime)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.text3)
            }
            SwiftUI.Button { store.seek(0) } label: { Image(systemName: "backward.end.fill") }.buttonStyle(.borderless)
            SwiftUI.Button { store.togglePreview() } label: { Image(systemName: store.isPlayingPreview ? "pause.fill" : "play.fill").font(.system(size: 15)) }
                .buttonStyle(.borderless)
            if let s = store.selectedScreen {
                Text("Intro \(String(format: "%.1f", s.introLength)) s → loop \(String(format: "%.0f", s.loopLength)) s").font(.system(size: 11)).foregroundStyle(Theme.text3)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 36)
        .background(Theme.viewer)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct MenuEditSurface: View {
    @EnvironmentObject var store: ProjectStore
    let screen: MenuScreen
    let scale: Double
    let time: Double

    @State private var dragStart: [UUID: CGPoint] = [:]

    var body: some View {
        ZStack(alignment: .topLeading) {
            TemplateBackground(screen: screen, time: time)
                .contentShape(Rectangle())
                .onTapGesture { store.selectedButtonID = nil }

            if store.showSafeAreas {
                safeRect(.actionSafe, Color.white.opacity(0.28))
                safeRect(.titleSafe, Theme.selection.opacity(0.35))
            }

            let appeared = time >= screen.buttonsAppearAt
            ForEach(screen.buttons) { b in
                let selected = store.selectedButtonID == b.id
                ButtonFace(label: b.label, look: ButtonFace.Look(screen.buttonStyle),
                           state: selected ? .focused : .normal, scale: scale)
                    .opacity(appeared ? 1 : 0.35)
                    .frame(width: b.w * scale, height: b.h * scale)
                    .overlay { if selected { SelectionHandles(scale: scale) } }
                    .overlay(alignment: .bottomTrailing) {
                        if selected { ResizeHandle().gesture(resize(b)) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if b.visibility != .always {
                            Image(systemName: "eye.slash").font(.system(size: 9)).foregroundStyle(Theme.selection).padding(3)
                                .help(b.visibility.label)
                        }
                    }
                    .position(x: (b.x + b.w / 2) * scale, y: (b.y + b.h / 2) * scale)
                    .gesture(move(b))
                    .simultaneousGesture(TapGesture().onEnded { store.selectedButtonID = b.id; store.sidebar = .screen(screen.id) })
                    .help(b.spokenLabel.isEmpty ? "No spoken label yet" : "Spoken: \(b.spokenLabel)")
            }

            if store.showFocusMap { FocusArrows(screen: screen, scale: scale).allowsHitTesting(false) }
        }
    }

    func safeRect(_ r: OEPKit.Rect, _ color: Color) -> some View {
        Rectangle().strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(width: r.w * scale, height: r.h * scale)
            .offset(x: r.x * scale, y: r.y * scale)
            .allowsHitTesting(false)
    }

    func move(_ b: MenuButton) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                store.selectedButtonID = b.id
                let origin = dragStart[b.id] ?? CGPoint(x: b.x, y: b.y)
                if dragStart[b.id] == nil { dragStart[b.id] = origin }
                var nx = origin.x + v.translation.width / scale
                var ny = origin.y + v.translation.height / scale
                // Snap to 8-unit grid and to other buttons' left edges.
                nx = (nx / 8).rounded() * 8; ny = (ny / 8).rounded() * 8
                for o in screen.buttons where o.id != b.id && abs(o.x - nx) < 12 { nx = o.x }
                nx = min(max(0, nx), OEP.canvasWidth - b.w); ny = min(max(0, ny), OEP.canvasHeight - b.h)
                store.updateButton(screen: screen.id, button: b.id, coalesce: "move-\(b.id)") { $0.x = nx; $0.y = ny }
            }
            .onEnded { _ in dragStart[b.id] = nil }
    }

    func resize(_ b: MenuButton) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { v in
                let origin = dragStart[b.id] ?? CGPoint(x: b.w, y: b.h)
                if dragStart[b.id] == nil { dragStart[b.id] = origin }
                let w = max(80, ((origin.x + v.translation.width / scale) / 8).rounded() * 8)
                let h = max(40, ((origin.y + v.translation.height / scale) / 8).rounded() * 8)
                store.updateButton(screen: screen.id, button: b.id, coalesce: "size-\(b.id)") { $0.w = w; $0.h = h }
            }
            .onEnded { _ in dragStart[b.id] = nil }
    }
}

struct SelectionHandles: View {
    let scale: Double
    var body: some View {
        GeometryReader { g in
            let s: CGFloat = 7
            ForEach(0..<4, id: \.self) { i in
                Rectangle().fill(Theme.selection).frame(width: s, height: s)
                    .position(x: i % 2 == 0 ? -2 : g.size.width + 2, y: i < 2 ? -2 : g.size.height + 2)
            }
        }
        .allowsHitTesting(false)
    }
}

struct ResizeHandle: View {
    var body: some View {
        Rectangle().fill(Theme.selection).frame(width: 11, height: 11).offset(x: 5, y: 5)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
    }
}

/// Draws each button's remote neighbours as arrows, like DVD Studio Pro's button routing.
struct FocusArrows: View {
    let screen: MenuScreen
    let scale: Double
    var body: some View {
        Canvas { ctx, _ in
            let gold = Theme.selection
            for b in screen.buttons {
                for d in Direction.allCases {
                    guard let tid = b.link(d), let t = screen.button(tid) else { continue }
                    if d == .up, t.down == b.id { continue }
                    if d == .left, t.right == b.id { continue }
                    let (from, to, bend) = endpoints(b, t, d)
                    var path = Path()
                    path.move(to: from)
                    path.addQuadCurve(to: to, control: bend)
                    let wraps = (d == .down && t.y < b.y) || (d == .up && t.y > b.y) || (d == .right && t.x < b.x) || (d == .left && t.x > b.x)
                    ctx.stroke(path, with: .color(gold.opacity(d == .down || d == .right ? 0.9 : 0.45)),
                               style: StrokeStyle(lineWidth: 1.4, dash: wraps ? [4, 3] : []))
                    // Arrowhead
                    let angle = atan2(to.y - bend.y, to.x - bend.x)
                    var head = Path()
                    head.move(to: to)
                    head.addLine(to: CGPoint(x: to.x - 7 * cos(angle - 0.45), y: to.y - 7 * sin(angle - 0.45)))
                    head.addLine(to: CGPoint(x: to.x - 7 * cos(angle + 0.45), y: to.y - 7 * sin(angle + 0.45)))
                    head.closeSubpath()
                    ctx.fill(head, with: .color(gold.opacity(d == .down || d == .right ? 0.9 : 0.45)))
                }
            }
        }
    }

    func endpoints(_ a: MenuButton, _ b: MenuButton, _ d: Direction) -> (CGPoint, CGPoint, CGPoint) {
        let s = scale
        switch d {
        case .down, .up:
            let side = d == .down ? 1.0 : -1.0
            let x1 = (a.x + a.w) * s + 10 + (d == .up ? 10 : 0), x2 = (b.x + b.w) * s + 10 + (d == .up ? 10 : 0)
            let y1 = a.midY * s, y2 = b.midY * s
            let bulge = max(x1, x2) + 18 + abs(y2 - y1) * 0.08
            return (CGPoint(x: x1, y: y1 + side * 4), CGPoint(x: x2, y: y2 - side * 4), CGPoint(x: bulge, y: (y1 + y2) / 2))
        case .left, .right:
            let side = d == .right ? 1.0 : -1.0
            let y1 = a.y * s - 8 - (d == .left ? 8 : 0), y2 = b.y * s - 8 - (d == .left ? 8 : 0)
            let x1 = a.midX * s, x2 = b.midX * s
            let lift = min(y1, y2) - 16 - abs(x2 - x1) * 0.05
            return (CGPoint(x: x1 + side * 4, y: y1), CGPoint(x: x2 - side * 4, y: y2), CGPoint(x: (x1 + x2) / 2, y: lift))
        }
    }
}

private extension MenuButton {
    var midX: Double { x + w / 2 }
    var midY: Double { y + h / 2 }
}
