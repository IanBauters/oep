import SwiftUI
import OEPKit

/// How a player draws one button. The editor, the simulator and the package player all use it,
/// so a button looks the same everywhere.
struct ButtonFace: View {
    enum FaceState { case normal, focused, activated }

    struct Look {
        var fontSize: Double
        var weight: Int
        var align: String
        var normal: RGBA
        var focusedText: RGBA
        var focusedFill: RGBA
        var focusRing: RGBA
        var activatedText: RGBA
        var activatedFill: RGBA

        init(_ b: ButtonLook) {
            fontSize = b.fontSize; weight = b.weight; align = b.align; normal = b.normal; focusedText = b.focusedText
            focusedFill = b.focusedFill; focusRing = b.focusRing; activatedText = b.activatedText; activatedFill = b.activatedFill
        }

        init(_ s: NavButtonStyle) {
            fontSize = s.font.size; weight = s.font.weight; align = s.align
            normal = RGBA(hex: s.normal.color); focusedText = RGBA(hex: s.focused.color)
            focusedFill = RGBA(hex: s.focused.background ?? "#FFFFFF29"); focusRing = RGBA(hex: s.focused.outline ?? "#F2C14E")
            activatedText = RGBA(hex: s.activated.color); activatedFill = RGBA(hex: s.activated.background ?? "#FFFFFF")
        }
    }

    let label: String
    let look: Look
    let state: FaceState
    /// Points per layout unit.
    let scale: Double

    var body: some View {
        let font = Font.custom(fontName, size: look.fontSize * scale)
        ZStack(alignment: look.align == "center" ? .center : .leading) {
            RoundedRectangle(cornerRadius: 6 * scale)
                .fill(state == .focused ? Color(look.focusedFill) : state == .activated ? Color(look.activatedFill) : .clear)
            Text(label)
                .font(font)
                .foregroundStyle(Color(state == .focused ? look.focusedText : state == .activated ? look.activatedText : look.normal))
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 22 * scale)
        }
        .overlay(RoundedRectangle(cornerRadius: 6 * scale).strokeBorder(state == .focused ? Color(look.focusRing) : .clear, lineWidth: max(1.5, 4 * scale)))
        .animation(.easeOut(duration: 0.12), value: state)
    }

    private var fontName: String {
        switch look.weight {
        case ..<450: "AvenirNext-Regular"
        case ..<550: "AvenirNext-Medium"
        case ..<650: "AvenirNext-DemiBold"
        default: "AvenirNext-Bold"
        }
    }
}

/// The animated menu background drawn with the template renderer.
struct TemplateBackground: View {
    @EnvironmentObject var store: ProjectStore
    let screen: MenuScreen
    let time: Double
    var body: some View {
        let bg = store.backgroundImage(for: screen)
        let screen = self.screen, time = self.time
        Canvas { ctx, size in
            ctx.withCGContext { cg in TemplateRenderer.draw(cg, size: size, screen: screen, time: time, backgroundImage: bg) }
        }
    }
}

/// Fits a 16:9 layout canvas into the available space and hands its scale to the content.
struct LayoutCanvas<Content: View>: View {
    @ViewBuilder var content: (_ scale: Double) -> Content
    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height * 16 / 9)
            let h = w * 9 / 16
            let scale = w / OEP.canvasWidth
            content(scale)
                .frame(width: w, height: h)
                .clipped()
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}
