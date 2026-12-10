import SwiftUI
import AppKit
import OEPKit

/// The graphite, Final Cut–style palette.
enum Theme {
    static let window = Color(hex: "#161618")
    static let toolbar = Color(hex: "#232327")
    static let sidebar = Color(hex: "#1C1C1F")
    static let panel = Color(hex: "#1F1F22")
    static let viewer = Color(hex: "#111113")
    static let field = Color(hex: "#18181B")
    static let line = Color(hex: "#2C2C31")
    static let stroke = Color(hex: "#3A3A41")
    static let text = Color(hex: "#ECECEF")
    static let text2 = Color(hex: "#A1A1A8")
    static let text3 = Color(hex: "#8A8A92")
    static let selection = Color(hex: "#F2C14E")
    static let selectionFill = Color(hex: "#3A3520")
    static let accent = Color(hex: "#3D8BFF")
    static let video = Color(hex: "#2F5D9E"), videoEdge = Color(hex: "#5B8FDB")
    static let audio = Color(hex: "#245A3D"), audioEdge = Color(hex: "#58B07F")
    static let title = Color(hex: "#4A3678"), titleEdge = Color(hex: "#9B7BE0")
    static let good = Color(hex: "#58B07F")
    static let warn = Color(hex: "#F2C14E")
    static let bad = Color(hex: "#FF6B5E")
    static let playhead = Color(hex: "#FF453A")
}

extension Color {
    init(hex: String) {
        let c = RGBA(hex: hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
    init(_ c: RGBA) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }
}

extension RGBA {
    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent), a: Double(ns.alphaComponent))
    }
}

/// Uppercase section label, as in the inspector.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.text3)
    }
}

struct PanelHeader<Trailing: View>: View {
    let title: String
    var detail: String = ""
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold))
            if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.text3) }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Theme.panel)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

extension PanelHeader where Trailing == EmptyView {
    init(title: String, detail: String = "") { self.init(title: title, detail: detail) { EmptyView() } }
}

struct Pill: View {
    let text: String
    var color: Color = Theme.text2
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
    }
}

func formatTime(_ s: Double) -> String {
    let t = max(0, s)
    return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
}

func formatTimecode(_ s: Double, fps: Double = 25) -> String {
    let t = max(0, s)
    return String(format: "%02d:%02d:%02d:%02d", Int(t) / 3600, (Int(t) % 3600) / 60, Int(t) % 60, Int((t - floor(t)) * fps))
}
