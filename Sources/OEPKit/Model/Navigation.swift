import Foundation

/// `navigation.json`: menus as pure data (spec section 6). No code, ever.
public struct NavigationDocument: Codable, Hashable, Sendable {
    public var oep: String = OEP.version
    public var home: String
    public var popup: String?
    public var screens: [Screen]
    public var extensions: [String: JSONValue]?

    public init(home: String, popup: String? = nil, screens: [Screen], extensions: [String: JSONValue]? = nil) {
        self.home = home; self.popup = popup; self.screens = screens; self.extensions = extensions
    }

    public func screen(_ id: String) -> Screen? { screens.first { $0.id == id } }
}

public struct Screen: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: LocalizedText
    public var layout: String = "landscape"
    public var background: Background
    public var audio: BackgroundAudio?
    public var artwork: [Artwork]?
    public var text: [TextLayer]?
    public var buttonStyle: NavButtonStyle
    public var buttons: [NavButton]
    public var defaultFocus: String?
    /// NavTransition used when this screen is shown (spec 6.5).
    public var transition: NavTransition?
    /// Seconds into the background after which buttons may be focused.
    public var buttonsAppearAt: Double?

    public init(id: String, name: LocalizedText, background: Background, audio: BackgroundAudio? = nil,
                artwork: [Artwork]? = nil, text: [TextLayer]? = nil, buttonStyle: NavButtonStyle, buttons: [NavButton],
                defaultFocus: String?, transition: NavTransition? = nil, buttonsAppearAt: Double? = nil) {
        self.id = id; self.name = name; self.background = background; self.audio = audio; self.artwork = artwork
        self.text = text; self.buttonStyle = buttonStyle; self.buttons = buttons; self.defaultFocus = defaultFocus
        self.transition = transition; self.buttonsAppearAt = buttonsAppearAt
    }

    public func button(_ id: String) -> NavButton? { buttons.first { $0.id == id } }
}

/// A still image or a video with an intro segment played once and a loop segment that repeats.
public struct Background: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case image, video, color }
    public var type: Kind
    public var asset: String?
    public var color: String?
    public var intro: TimeRange?
    public var loop: TimeRange?
    /// Optional 360° still or video shown around a virtual screen in a headset (spec 8.4).
    public var environment: String?

    public init(type: Kind, asset: String? = nil, color: String? = nil, intro: TimeRange? = nil, loop: TimeRange? = nil, environment: String? = nil) {
        self.type = type; self.asset = asset; self.color = color; self.intro = intro; self.loop = loop; self.environment = environment
    }
}

public struct BackgroundAudio: Codable, Hashable, Sendable {
    public var asset: String
    public var intro: TimeRange?
    public var loop: TimeRange?
    public init(asset: String, intro: TimeRange? = nil, loop: TimeRange? = nil) { self.asset = asset; self.intro = intro; self.loop = loop }
}

public struct Artwork: Codable, Hashable, Sendable {
    public var asset: String
    public var rect: Rect
    public init(asset: String, rect: Rect) { self.asset = asset; self.rect = rect }
}

public struct TextLayer: Codable, Hashable, Sendable {
    public var text: LocalizedText
    public var rect: Rect
    public var font: FontSpec
    public var color: String
    public init(text: LocalizedText, rect: Rect, font: FontSpec, color: String) { self.text = text; self.rect = rect; self.font = font; self.color = color }
}

/// Position and size in layout units (1920 × 1080). Encodes as `[x, y, w, h]`.
public struct Rect: Codable, Hashable, Sendable {
    public var x: Double, y: Double, w: Double, h: Double
    public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }

    public var midX: Double { x + w / 2 }
    public var midY: Double { y + h / 2 }
    public var maxX: Double { x + w }
    public var maxY: Double { y + h }

    public func inset(by fraction: Double) -> Rect {
        let dx = OEP.canvasWidth * fraction, dy = OEP.canvasHeight * fraction
        return Rect(x: x + dx, y: y + dy, w: w - 2 * dx, h: h - 2 * dy)
    }
    public func contains(_ r: Rect) -> Bool { r.x >= x - 0.5 && r.y >= y - 0.5 && r.maxX <= maxX + 0.5 && r.maxY <= maxY + 0.5 }

    public static let canvas = Rect(x: 0, y: 0, w: OEP.canvasWidth, h: OEP.canvasHeight)
    /// 5% from each edge (spec 8.1).
    public static let actionSafe = canvas.inset(by: 0.05)
    /// 10% from each edge.
    public static let titleSafe = canvas.inset(by: 0.10)

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        x = try c.decode(Double.self); y = try c.decode(Double.self); w = try c.decode(Double.self); h = try c.decode(Double.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x); try c.encode(y); try c.encode(w); try c.encode(h)
    }
}

public struct FontSpec: Codable, Hashable, Sendable {
    public var family: String
    public var weight: Int
    public var size: Double
    /// Optional font file in the package; without it players use the family or their system font.
    public var asset: String?
    public init(family: String, weight: Int, size: Double, asset: String? = nil) { self.family = family; self.weight = weight; self.size = size; self.asset = asset }
}

public struct NavButtonStyle: Codable, Hashable, Sendable {
    public struct State: Codable, Hashable, Sendable {
        public var color: String
        public var background: String?
        public var outline: String?
        public var artwork: String?
        public init(color: String, background: String? = nil, outline: String? = nil, artwork: String? = nil) {
            self.color = color; self.background = background; self.outline = outline; self.artwork = artwork
        }
    }
    public var font: FontSpec
    public var align: String   // "leading", "center"
    public var normal: State
    public var focused: State
    public var activated: State
    public var disabled: State?
    public init(font: FontSpec, align: String, normal: State, focused: State, activated: State, disabled: State? = nil) {
        self.font = font; self.align = align; self.normal = normal; self.focused = focused; self.activated = activated; self.disabled = disabled
    }
}

public struct NavButton: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var label: LocalizedText
    /// Required for screen readers, even when artwork carries the words (spec 6.2).
    public var spokenLabel: LocalizedText?
    public var rect: Rect
    public var focus: Focus
    public var action: Action
    public var visibleWhen: Condition?

    public init(id: String, label: LocalizedText, spokenLabel: LocalizedText?, rect: Rect, focus: Focus, action: Action, visibleWhen: Condition? = nil) {
        self.id = id; self.label = label; self.spokenLabel = spokenLabel; self.rect = rect; self.focus = focus; self.action = action; self.visibleWhen = visibleWhen
    }
}

public struct Focus: Codable, Hashable, Sendable {
    public var up: String?, down: String?, left: String?, right: String?
    public init(up: String? = nil, down: String? = nil, left: String? = nil, right: String? = nil) { self.up = up; self.down = down; self.left = left; self.right = right }

    public subscript(_ d: Direction) -> String? {
        get { switch d { case .up: up; case .down: down; case .left: left; case .right: right } }
        set { switch d { case .up: up = newValue; case .down: down = newValue; case .left: left = newValue; case .right: right = newValue } }
    }
    public var all: [String] { [up, down, left, right].compactMap { $0 } }
}

public enum Direction: String, CaseIterable, Sendable { case up, down, left, right }

/// The only conditional logic in the format (spec 6.4).
public struct Condition: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable { case lastPosition, watched }
    public var state: State
    public var title: String
    public var exists: Bool
    public init(state: State, title: String, exists: Bool = true) { self.state = state; self.title = title; self.exists = exists }
}

public struct NavTransition: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case cut, fade, crossfade, slide, zoom }
    public var type: Kind
    public var duration: Double
    public var direction: String?
    public init(type: Kind, duration: Double, direction: String? = nil) { self.type = type; self.duration = min(2, max(0, duration)); self.direction = direction }
}

/// What a button does, from a fixed list (spec 6.3). `then` is a second action run when the first ends.
public indirect enum Action: Codable, Hashable, Sendable {
    case goto(screen: String, then: Action?)
    case back
    case play(title: String, chapter: Int?, version: String?, then: Action?)
    case playAll(group: String, then: Action?)
    case resume(title: String, then: Action?)
    case setAudio(title: String, track: String, then: Action?)
    case setSubtitles(title: String, track: String?, then: Action?)
    case setLanguage(lang: String)
    case openGallery(gallery: String, then: Action?)
    case openDocument(document: String, then: Action?)
    /// An action type this player does not know. The button is disabled (spec 9).
    case unknown(type: String)

    enum Keys: String, CodingKey { case type, screen, title, chapter, version, group, track, lang, gallery, document, then }

    public var typeName: String {
        switch self {
        case .goto: "goto"; case .back: "back"; case .play: "play"; case .playAll: "playAll"; case .resume: "resume"
        case .setAudio: "setAudio"; case .setSubtitles: "setSubtitles"; case .setLanguage: "setLanguage"
        case .openGallery: "openGallery"; case .openDocument: "openDocument"; case .unknown(let t): t
        }
    }

    public var then: Action? {
        switch self {
        case .goto(_, let t), .play(_, _, _, let t), .playAll(_, let t), .resume(_, let t), .setAudio(_, _, let t),
             .setSubtitles(_, _, let t), .openGallery(_, let t), .openDocument(_, let t): return t
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let type = try c.decode(String.self, forKey: .type)
        let then = try c.decodeIfPresent(Action.self, forKey: .then)
        switch type {
        case "goto": self = .goto(screen: try c.decode(String.self, forKey: .screen), then: then)
        case "back": self = .back
        case "play": self = .play(title: try c.decode(String.self, forKey: .title), chapter: try c.decodeIfPresent(Int.self, forKey: .chapter),
                                  version: try c.decodeIfPresent(String.self, forKey: .version), then: then)
        case "playAll": self = .playAll(group: try c.decode(String.self, forKey: .group), then: then)
        case "resume": self = .resume(title: try c.decode(String.self, forKey: .title), then: then)
        case "setAudio": self = .setAudio(title: try c.decode(String.self, forKey: .title), track: try c.decode(String.self, forKey: .track), then: then)
        case "setSubtitles":
            let t = try c.decode(String.self, forKey: .track)
            self = .setSubtitles(title: try c.decode(String.self, forKey: .title), track: t == "off" ? nil : t, then: then)
        case "setLanguage": self = .setLanguage(lang: try c.decode(String.self, forKey: .lang))
        case "openGallery": self = .openGallery(gallery: try c.decode(String.self, forKey: .gallery), then: then)
        case "openDocument": self = .openDocument(document: try c.decode(String.self, forKey: .document), then: then)
        default: self = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(typeName, forKey: .type)
        switch self {
        case .goto(let s, _): try c.encode(s, forKey: .screen)
        case .back, .unknown: break
        case .play(let t, let ch, let v, _):
            try c.encode(t, forKey: .title); try c.encodeIfPresent(ch, forKey: .chapter); try c.encodeIfPresent(v, forKey: .version)
        case .playAll(let g, _): try c.encode(g, forKey: .group)
        case .resume(let t, _): try c.encode(t, forKey: .title)
        case .setAudio(let t, let tr, _): try c.encode(t, forKey: .title); try c.encode(tr, forKey: .track)
        case .setSubtitles(let t, let tr, _): try c.encode(t, forKey: .title); try c.encode(tr ?? "off", forKey: .track)
        case .setLanguage(let l): try c.encode(l, forKey: .lang)
        case .openGallery(let g, _): try c.encode(g, forKey: .gallery)
        case .openDocument(let d, _): try c.encode(d, forKey: .document)
        }
        try c.encodeIfPresent(then, forKey: .then)
    }
}
