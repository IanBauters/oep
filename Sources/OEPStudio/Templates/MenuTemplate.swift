import Foundation
import CoreGraphics
import CoreText
import OEPKit

enum TemplateKind: String, Codable, CaseIterable, Identifiable {
    case dusk, monolith, paperCut, inkWash, splitScreen, archiveReel, plain
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dusk: "Dusk"; case .monolith: "Monolith"; case .paperCut: "Paper Cut"; case .inkWash: "Ink Wash"
        case .splitScreen: "Split Screen"; case .archiveReel: "Archive Reel"; case .plain: "Plain"
        }
    }

    var category: String {
        switch self {
        case .dusk, .splitScreen: "Cinematic"; case .monolith, .inkWash, .plain: "Minimal"
        case .paperCut: "Kids"; case .archiveReel: "Documentary"
        }
    }

    var blurb: String {
        switch self {
        case .dusk: "Warm sky, drifting dust, slow push-in. The title fades up, buttons follow."
        case .monolith: "A dark slab with a sweep of light. Bold, centred title."
        case .paperCut: "Layered paper hills that bob gently. Friendly and bright."
        case .inkWash: "Soft ink shapes drifting on paper. Quiet and elegant."
        case .splitScreen: "Two colour fields and a moving divider."
        case .archiveReel: "A film strip running through the frame, with grain and flicker."
        case .plain: "A single colour. Bring your own background video or still."
        }
    }

    /// Starting values when this template is chosen.
    var defaults: TemplateSettings {
        var s = TemplateSettings()
        s.kind = self
        switch self {
        case .dusk:
            s.accent = RGBA(hex: "#7A3B3F"); s.secondary = RGBA(hex: "#E9A57F"); s.titleColor = RGBA(hex: "#F8E2D2"); s.titleFont = "Baskerville-SemiBold"
        case .monolith:
            s.accent = RGBA(hex: "#0F0F10"); s.secondary = RGBA(hex: "#2A2A2E"); s.titleColor = RGBA(hex: "#F2F2F2"); s.titleFont = "Futura-Bold"; s.particles = 0.15
        case .paperCut:
            s.accent = RGBA(hex: "#C95F45"); s.secondary = RGBA(hex: "#EFE7D8"); s.titleColor = RGBA(hex: "#3A2A22"); s.titleFont = "HoeflerText-Black"; s.particles = 0; s.grain = 0.1
        case .inkWash:
            s.accent = RGBA(hex: "#1C1C1C"); s.secondary = RGBA(hex: "#F4F1EA"); s.titleColor = RGBA(hex: "#1C1C1C"); s.titleFont = "Didot"; s.particles = 0; s.grain = 0.15
        case .splitScreen:
            s.accent = RGBA(hex: "#2F4B5E"); s.secondary = RGBA(hex: "#5E3F2F"); s.titleColor = RGBA(hex: "#FFFFFF"); s.titleFont = "AvenirNext-Heavy"; s.particles = 0.2
        case .archiveReel:
            s.accent = RGBA(hex: "#3A332A"); s.secondary = RGBA(hex: "#CFC6B4"); s.titleColor = RGBA(hex: "#E8DCC4"); s.titleFont = "AmericanTypewriter"; s.grain = 0.6; s.particles = 0.1
        case .plain:
            s.accent = RGBA(hex: "#16161A"); s.secondary = RGBA(hex: "#2A2A30"); s.titleColor = RGBA(hex: "#FFFFFF"); s.titleFont = "AvenirNext-DemiBold"; s.particles = 0; s.grain = 0; s.pushIn = 0
        }
        return s
    }

    /// Text colours for buttons that read well on this template.
    var buttonLook: ButtonLook {
        var b = ButtonLook()
        switch self {
        case .paperCut, .inkWash:
            b.normal = RGBA(r: 0.1, g: 0.08, b: 0.07, a: 0.75); b.focusedText = RGBA(r: 0.05, g: 0.04, b: 0.03)
            b.focusedFill = RGBA(r: 0, g: 0, b: 0, a: 0.08); b.focusRing = RGBA(hex: "#C9862A")
            b.activatedText = RGBA(hex: "#FFFFFF"); b.activatedFill = RGBA(hex: "#3A2A22")
        default: break
        }
        return b
    }
}

enum ButtonLayout: String, Codable, CaseIterable, Identifiable {
    case column, row, grid
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

struct TemplateSettings: Codable, Equatable, Hashable {
    var kind: TemplateKind = .dusk
    var accent = RGBA(hex: "#7A3B3F")
    var secondary = RGBA(hex: "#E9A57F")
    var titleColor = RGBA(hex: "#F8E2D2")
    var titleFont = "Baskerville-SemiBold"
    var titleSize: Double = 150
    var drawTitle = true
    var pushIn: Double = 0.4
    var particles: Double = 0.65
    var grain: Double = 0.2
    var layout: ButtonLayout = .column
}

/// Fonts that ship with every Mac, so menus look the same on any machine that builds them.
enum MenuFonts {
    static let title: [(name: String, display: String)] = [
        ("Baskerville-SemiBold", "Baskerville"), ("Didot", "Didot"), ("HoeflerText-Black", "Hoefler Text Black"),
        ("Futura-Bold", "Futura Bold"), ("AvenirNext-Heavy", "Avenir Next Heavy"), ("AvenirNext-DemiBold", "Avenir Next"),
        ("GillSans-SemiBold", "Gill Sans"), ("Optima-Bold", "Optima"), ("AmericanTypewriter", "American Typewriter"),
        ("Copperplate", "Copperplate"), ("Georgia-Bold", "Georgia"), ("HelveticaNeue-Bold", "Helvetica Neue")
    ]
    static func display(_ name: String) -> String { title.first { $0.name == name }?.display ?? name }
}

// MARK: - Drawing

/// Draws a menu background frame. Used live in the editor (SwiftUI Canvas), for thumbnails, and
/// frame by frame when menus are rendered to video, so what you see is what gets built.
///
/// The context must be y-down (origin top-left). Everything is drawn in 1920 × 1080 layout units.
enum TemplateRenderer {

    struct Frame {
        var time: Double
        var intro: Double
        var loop: Double
        /// 0…1 over the intro.
        var introProgress: Double { intro <= 0 ? 1 : min(1, max(0, time / intro)) }
        /// Loop phase in cycles; continuous through the intro so the loop point is seamless.
        var cycles: Double { (time - intro) / max(0.5, loop) }
    }

    static func draw(_ ctx: CGContext, size: CGSize, screen: MenuScreen, time: Double, backgroundImage: CGImage? = nil) {
        let t = screen.template
        let f = Frame(time: time, intro: screen.introLength, loop: screen.loopLength)
        ctx.saveGState()
        ctx.scaleBy(x: size.width / OEP.canvasWidth, y: size.height / OEP.canvasHeight)
        ctx.clip(to: CGRect(x: 0, y: 0, width: OEP.canvasWidth, height: OEP.canvasHeight))

        // Slow camera push-in, periodic over the loop.
        let push = 1 + t.pushIn * 0.06 * (0.5 - 0.5 * cos(2 * .pi * f.cycles))
        ctx.saveGState()
        ctx.translateBy(x: 960, y: 540); ctx.scaleBy(x: push, y: push); ctx.translateBy(x: -960, y: -540)
        if let img = backgroundImage {
            drawImageFill(ctx, img)
        } else {
            switch t.kind {
            case .dusk: dusk(ctx, t, f)
            case .monolith: monolith(ctx, t, f)
            case .paperCut: paperCut(ctx, t, f)
            case .inkWash: inkWash(ctx, t, f)
            case .splitScreen: splitScreen(ctx, t, f)
            case .archiveReel: archiveReel(ctx, t, f)
            case .plain: fill(ctx, t.accent, CGRect(x: 0, y: 0, width: 1920, height: 1080))
            }
        }
        particles(ctx, t, f)
        ctx.restoreGState()

        if t.drawTitle { title(ctx, screen, f) }
        grain(ctx, t, f)
        ctx.restoreGState()
    }

    /// A still frame as a CGImage, for thumbnails and posters.
    static func image(screen: MenuScreen, time: Double, width: Int, backgroundImage: CGImage? = nil) -> CGImage? {
        let height = Int(Double(width) * 9 / 16)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
        draw(ctx, size: CGSize(width: width, height: height), screen: screen, time: time, backgroundImage: backgroundImage)
        return ctx.makeImage()
    }

    // MARK: Templates

    private static func dusk(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        let dark = t.accent.mixed(with: RGBA(r: 0.05, g: 0.03, b: 0.05), 0.8)
        let mid = t.accent.mixed(with: RGBA(r: 0.1, g: 0.05, b: 0.08), 0.5)
        radial(c, center: CGPoint(x: 1500, y: 430), radius: 1500, colors: [t.accent, mid, dark])
        // Sun, drifting slightly.
        let sunY = 300 + 18 * sin(2 * .pi * f.cycles)
        c.setFillColor(t.secondary.withAlpha(0.88).cg)
        c.fillEllipse(in: CGRect(x: 1290, y: sunY, width: 360, height: 360))
        c.setFillColor(t.secondary.withAlpha(0.12).cg)
        c.fillEllipse(in: CGRect(x: 1200, y: sunY - 90, width: 540, height: 540))
        // Three dune layers with parallax.
        let layers: [(Double, Double, Double)] = [(0.55, 30, 0.35), (0.68, 50, 0.6), (0.8, 80, 1.0)]
        for (k, layer) in layers.enumerated() {
            let (base, amp, shade) = layer
            let color = dark.mixed(with: RGBA(r: 0.04, g: 0.02, b: 0.03), shade)
            let shift = 40 * Double(k + 1) * sin(2 * .pi * f.cycles + Double(k))
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: 1080))
            for i in 0...24 {
                let x = Double(i) * 80
                let y = 1080 * base + amp * sin((x + shift) / (180 + 60 * Double(k))) + amp * 0.6 * cos((x - shift) / 97)
                p.addLine(to: CGPoint(x: x, y: y))
            }
            p.addLine(to: CGPoint(x: 1920, y: 1080)); p.closeSubpath()
            c.addPath(p); c.setFillColor(color.cg); c.fillPath()
        }
    }

    private static func monolith(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        fill(c, t.accent, CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let slab = CGRect(x: 845, y: 0, width: 230, height: 1080)
        fill(c, t.secondary, slab)
        // A soft sweep of light crossing the slab once per loop.
        let x = -400 + 2720 * frac(f.cycles)
        c.saveGState()
        c.clip(to: slab)
        linear(c, from: CGPoint(x: x - 260, y: 0), to: CGPoint(x: x + 260, y: 0),
               colors: [RGBA(r: 1, g: 1, b: 1, a: 0), RGBA(r: 1, g: 1, b: 1, a: 0.18), RGBA(r: 1, g: 1, b: 1, a: 0)])
        c.restoreGState()
        c.setFillColor(RGBA(r: 1, g: 1, b: 1, a: 0.05).cg)
        c.fill(CGRect(x: 0, y: 1079, width: 1920, height: 1))
    }

    private static func paperCut(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        fill(c, t.secondary, CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let shades: [Double] = [0.0, 0.35, 0.6]
        for (k, s) in shades.enumerated() {
            let bob = 14 * sin(2 * .pi * f.cycles + Double(k) * 1.7)
            let color = t.accent.mixed(with: RGBA(r: 0.2, g: 0.08, b: 0.05), s)
            let cx = [520.0, 1500.0, 900.0][k], w = [1500.0, 1300.0, 1900.0][k], top = [640.0, 700.0, 820.0][k]
            c.setFillColor(color.cg)
            c.fillEllipse(in: CGRect(x: cx - w / 2, y: top + bob, width: w, height: 900))
            c.setFillColor(RGBA(r: 0, g: 0, b: 0, a: 0.08).cg)
            c.fillEllipse(in: CGRect(x: cx - w / 2 + 8, y: top + bob - 6, width: w, height: 12))
        }
    }

    private static func inkWash(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        fill(c, t.secondary, CGRect(x: 0, y: 0, width: 1920, height: 1080))
        c.saveGState()
        c.setShadow(offset: .zero, blur: 60, color: t.accent.withAlpha(0.6).cg)
        for i in 0..<7 {
            let ph = 2 * .pi * f.cycles + Double(i) * 0.9
            let x = 140 + Double(i) * 95 + 30 * sin(ph)
            let y = 380 + Double(i % 3) * 110 + 26 * cos(ph * 1.0)
            let w = 420 + 60 * sin(ph + 1), h = 300 + 50 * cos(ph + 2)
            c.setFillColor(t.accent.withAlpha(0.12 + 0.05 * Double(i % 2)).cg)
            c.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
        }
        c.restoreGState()
    }

    private static func splitScreen(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        let divider = 960 + 90 * sin(2 * .pi * f.cycles)
        fill(c, t.accent, CGRect(x: 0, y: 0, width: divider, height: 1080))
        fill(c, t.secondary, CGRect(x: divider, y: 0, width: 1920 - divider, height: 1080))
        c.setFillColor(RGBA(r: 1, g: 1, b: 1, a: 0.85).cg)
        c.fill(CGRect(x: divider - 2, y: 0, width: 4, height: 1080))
        linear(c, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: 1080),
               colors: [RGBA(r: 0, g: 0, b: 0, a: 0), RGBA(r: 0, g: 0, b: 0, a: 0.45)])
    }

    private static func archiveReel(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        fill(c, RGBA(hex: "#14110E"), CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let flicker = 0.92 + 0.08 * sin(f.time * 47) * sin(f.time * 13)
        let frameRect = CGRect(x: 260, y: 110, width: 1400, height: 860)
        fill(c, t.accent.mixed(with: RGBA(r: 0, g: 0, b: 0), 1 - flicker), frameRect)
        c.setStrokeColor(RGBA(hex: "#2B261F").cg); c.setLineWidth(18); c.stroke(frameRect)
        // Sprocket strips, running downwards; one hole spacing per cycle keeps the loop seamless.
        let spacing = 90.0
        let offset = frac(f.cycles * 4) * spacing
        for stripX in [110.0, 1700.0] {
            fill(c, RGBA(hex: "#0B0907"), CGRect(x: stripX, y: 0, width: 110, height: 1080))
            var y = -spacing + offset
            while y < 1080 {
                c.setFillColor(t.secondary.withAlpha(0.85).cg)
                c.addPath(CGPath(roundedRect: CGRect(x: stripX + 30, y: y + 20, width: 50, height: 46), cornerWidth: 8, cornerHeight: 8, transform: nil))
                c.fillPath()
                y += spacing
            }
        }
        // Scratches
        c.setStrokeColor(RGBA(r: 1, g: 1, b: 1, a: 0.08).cg); c.setLineWidth(2)
        var rng = SeededRandom(seed: UInt64(f.time * 12))
        for _ in 0..<3 {
            let x = 300 + rng.next() * 1300
            c.move(to: CGPoint(x: x, y: 110)); c.addLine(to: CGPoint(x: x + rng.next() * 20 - 10, y: 970)); c.strokePath()
        }
    }

    // MARK: Layers

    private static func particles(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        let count = Int(t.particles * 140)
        guard count > 0 else { return }
        let fade = f.introProgress
        let color = t.kind == .inkWash || t.kind == .paperCut ? t.accent : t.secondary.mixed(with: RGBA(r: 1, g: 1, b: 1), 0.5)
        for i in 0..<count {
            let hx = hash(i, 1), hy = hash(i, 2), hs = hash(i, 3)
            let speed = Double(1 + i % 2)                         // whole cycles per loop: seamless
            let y = frac(hy - speed * f.cycles) * 1180 - 50
            let x = hx * 1920 + 24 * sin(2 * .pi * (f.cycles * speed + hx))
            let r = 1.5 + hs * 3.5
            c.setFillColor(color.withAlpha((0.15 + 0.55 * hs) * fade).cg)
            c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
    }

    private static func grain(_ c: CGContext, _ t: TemplateSettings, _ f: Frame) {
        let n = Int(t.grain * 1600)
        guard n > 0 else { return }
        var rng = SeededRandom(seed: UInt64(max(0, f.time) * 30) &+ 7)
        for i in 0..<n {
            let light = i % 2 == 0
            c.setFillColor(light ? RGBA(r: 1, g: 1, b: 1, a: 0.06).cg : RGBA(r: 0, g: 0, b: 0, a: 0.08).cg)
            c.fill(CGRect(x: rng.next() * 1920, y: rng.next() * 1080, width: 2, height: 2))
        }
    }

    private static func title(_ c: CGContext, _ s: MenuScreen, _ f: Frame) {
        let t = s.template
        guard !s.titleText.isEmpty else { return }
        let p = easeOut(f.introProgress)
        let size = t.titleSize
        let (anchor, align): (CGPoint, CTTextAlignment) = {
            switch t.kind {
            case .dusk, .paperCut: return (CGPoint(x: 200, y: 200), .left)
            case .inkWash: return (CGPoint(x: 1720, y: 230), .right)
            case .archiveReel: return (CGPoint(x: 340, y: 170), .left)
            case .monolith, .splitScreen, .plain: return (CGPoint(x: 960, y: 330), .center)
            }
        }()
        let tracking = t.kind == .dusk || t.kind == .archiveReel ? size * 0.18 * (0.6 + 0.4 * p) : size * 0.04
        let shown = (t.kind == .dusk || t.kind == .monolith) ? s.titleText.uppercased() : s.titleText
        drawText(c, shown,
                 font: t.titleFont, size: size, color: t.titleColor.withAlpha(t.titleColor.a * p), kern: tracking,
                 at: CGPoint(x: anchor.x, y: anchor.y + (1 - p) * 24), align: align)
        if !s.subtitleText.isEmpty {
            drawText(c, s.subtitleText.uppercased(), font: "AvenirNext-Medium", size: 30, color: t.titleColor.withAlpha(0.7 * p),
                     kern: 30 * 0.32, at: CGPoint(x: anchor.x + (align == .left ? 6 : 0), y: anchor.y + size * 1.1 + (1 - p) * 24), align: align)
        }
    }

    // MARK: Helpers

    /// Draws one line of text whose top-left (or top-centre / top-right) is `point`, in a y-down context.
    static func drawText(_ c: CGContext, _ text: String, font: String, size: Double, color: RGBA, kern: Double, at point: CGPoint, align: CTTextAlignment) {
        let ctFont = CTFontCreateWithName(font as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cg,
            NSAttributedString.Key(kCTKernAttributeName as String): kern
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        var x = point.x
        if align == .center { x -= width / 2 } else if align == .right { x -= width }
        c.saveGState()
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        c.textPosition = CGPoint(x: x, y: point.y + ascent)
        CTLineDraw(line, c)
        c.restoreGState()
    }

    private static func drawImageFill(_ c: CGContext, _ img: CGImage) {
        let iw = Double(img.width), ih = Double(img.height)
        let scale = max(1920 / iw, 1080 / ih)
        let w = iw * scale, h = ih * scale
        c.saveGState()
        // Images draw y-up; flip locally.
        c.translateBy(x: (1920 - w) / 2, y: (1080 + h) / 2)
        c.scaleBy(x: 1, y: -1)
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.restoreGState()
    }

    private static func fill(_ c: CGContext, _ color: RGBA, _ r: CGRect) { c.setFillColor(color.cg); c.fill(r) }

    private static func radial(_ c: CGContext, center: CGPoint, radius: Double, colors: [RGBA]) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map(\.cg) as CFArray, locations: nil)!
        c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
    }

    private static func linear(_ c: CGContext, from: CGPoint, to: CGPoint, colors: [RGBA]) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map(\.cg) as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func frac(_ x: Double) -> Double { x - floor(x) }
    private static func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    private static func hash(_ i: Int, _ salt: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: i &* 0x9E3779B1 &+ salt &* 0x85EBCA77)
        h ^= h >> 33; h = h &* 0xff51afd7ed558ccd; h ^= h >> 33; h = h &* 0xc4ceb9fe1a85ec53; h ^= h >> 33
        return Double(h % 10_000) / 10_000
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 33) % 1_000_000) / 1_000_000
    }
}

extension RGBA {
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}
