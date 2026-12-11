import Foundation
import OEPKit

/// The editable project, saved as `project.json` inside a `.oepstudio` folder next to its media.
/// It is richer than the package (template settings, timing), and becomes manifest.json +
/// navigation.json + rendered media when you build.
struct StudioProject: Codable, Equatable {
    var formatVersion = 1
    var id = UUID()
    var title: String
    var kind: Edition.Kind = .film
    var year: Int? = Calendar.current.component(.year, from: Date())
    var synopsis = ""
    var language = "en"
    var profile: Profile = .baseline
    var posterMediaID: UUID?
    var firstPlayTitleID: UUID?

    var media: [MediaItem] = []
    var titles: [StudioTitle] = []
    var groups: [StudioGroup] = []
    var galleries: [StudioGallery] = []
    var seasons: [StudioSeason] = []
    var screens: [MenuScreen] = []
    var homeScreenID: UUID?
    var popupScreenID: UUID?

    init(title: String) { self.title = title }

    // MARK: Lookups
    func mediaItem(_ id: UUID?) -> MediaItem? { id.flatMap { i in media.first { $0.id == i } } }
    func titleItem(_ id: UUID?) -> StudioTitle? { id.flatMap { i in titles.first { $0.id == i } } }
    func screen(_ id: UUID?) -> MenuScreen? { id.flatMap { i in screens.first { $0.id == i } } }
    func group(_ id: UUID?) -> StudioGroup? { id.flatMap { i in groups.first { $0.id == i } } }
    func gallery(_ id: UUID?) -> StudioGallery? { id.flatMap { i in galleries.first { $0.id == i } } }

    var features: [StudioTitle] { titles.filter { $0.role == .feature } }
    var extras: [StudioTitle] { titles.filter { $0.role == .extra || $0.role == .trailer } }
    var documents: [MediaItem] { media.filter { $0.kind == .document } }

    /// Anything a button can point at, with a display name.
    func displayName(of ref: ItemRef) -> String {
        switch ref {
        case .title(let id): titleItem(id)?.name ?? "Missing title"
        case .gallery(let id): gallery(id)?.name ?? "Missing gallery"
        case .document(let id): mediaItem(id)?.displayName ?? "Missing document"
        }
    }
}

enum MediaKind: String, Codable, CaseIterable {
    case video, audio, image, subtitle, document, font

    static func of(_ url: URL) -> MediaKind? {
        switch url.pathExtension.lowercased() {
        case "mp4", "m4v", "mov", "mkv", "webm", "avi", "mxf": .video
        case "m4a", "aac", "wav", "aif", "aiff", "mp3", "flac", "opus", "ec3", "ac3": .audio
        case "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "avif", "webp": .image
        case "srt", "vtt", "ttml", "xml": .subtitle
        case "pdf": .document
        case "ttf", "otf": .font
        default: nil
        }
    }
}

struct MediaItem: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var fileName: String            // inside the project's media/ folder
    var originalName: String
    var kind: MediaKind
    var duration: Double?
    var width: Int?
    var height: Int?
    var videoCodec: String?
    var audioCodec: String?
    var audioChannels: Int?
    var byteSize: UInt64 = 0
    var language: String?
    var role: String?               // "commentary", "audio-description", "sdh", "forced"
    var label: String?
    var immersive: String?          // projection when the file carries 360° metadata

    var displayName: String { label?.isEmpty == false ? label! : (originalName as NSString).deletingPathExtension }
}

struct StudioChapter: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var start: Double
    var name: String
}

struct StudioTitle: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var role: Title.Role = .extra
    var extraType: String? = ExtraType.behindTheScenes.rawValue
    var videoID: UUID?
    var audioIDs: [UUID] = []
    var subtitleIDs: [UUID] = []
    var chapters: [StudioChapter] = []
    var synopsis = ""
    /// A director's cut etc.: the feature this title is a version of.
    var versionOf: UUID?
}

enum ItemRef: Codable, Hashable {
    case title(UUID), gallery(UUID), document(UUID)
}

struct StudioGroup: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var items: [ItemRef] = []
    var playAll = true
}

struct StudioGallery: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var imageIDs: [UUID] = []
    var musicID: UUID?
}

struct StudioSeason: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var number: Int
    var name: String
    var episodeIDs: [UUID] = []
}

// MARK: - Menus

struct MenuScreen: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var template = TemplateSettings()
    var titleText: String
    var subtitleText = ""
    /// A video or still to use instead of the template's drawing.
    var backgroundMediaID: UUID?
    var musicID: UUID?
    var introLength: Double = 4
    var loopLength: Double = 20
    var buttonsAppearAt: Double = 2.5
    var buttons: [MenuButton] = []
    var defaultFocusID: UUID?
    var transition: NavTransition.Kind = .fade
    var transitionDuration: Double = 0.5
    var buttonStyle = ButtonLook()

    var totalLength: Double { introLength + loopLength }
    func button(_ id: UUID?) -> MenuButton? { id.flatMap { i in buttons.first { $0.id == i } } }
}

struct ButtonLook: Codable, Equatable, Hashable {
    var fontSize: Double = 44
    var weight: Int = 500
    var normal = RGBA(r: 1, g: 1, b: 1, a: 0.78)
    var focusedText = RGBA(r: 1, g: 1, b: 1, a: 1)
    var focusedFill = RGBA(r: 1, g: 1, b: 1, a: 0.16)
    var focusRing = RGBA(r: 0.949, g: 0.757, b: 0.306, a: 1)
    var activatedText = RGBA(r: 0.1, g: 0.06, b: 0.08, a: 1)
    var activatedFill = RGBA(r: 0.97, g: 0.89, b: 0.82, a: 1)
    var align: String = "leading"
}

struct MenuButton: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var label: String
    var spokenLabel: String = ""
    var x: Double, y: Double, w: Double, h: Double
    var action: ButtonAction = .none
    var then: ButtonAction = .none
    var up: UUID?, down: UUID?, left: UUID?, right: UUID?
    var visibility: Visibility = .always

    var rect: OEPKit.Rect { OEPKit.Rect(x: x, y: y, w: w, h: h) }

    enum Visibility: String, Codable, CaseIterable {
        case always, whenResumable, whenNotStarted
        var label: String {
            switch self { case .always: "Always"; case .whenResumable: "When there is a place to resume"; case .whenNotStarted: "Only before the first viewing" }
        }
    }

    func link(_ d: Direction) -> UUID? {
        switch d { case .up: up; case .down: down; case .left: left; case .right: right }
    }
    mutating func setLink(_ d: Direction, _ v: UUID?) {
        switch d { case .up: up = v; case .down: down = v; case .left: left = v; case .right: right = v }
    }
}

enum ButtonAction: Codable, Hashable {
    case none
    case goto(UUID)
    case back
    case play(UUID, chapter: Int?)
    case playAll(UUID)                 // group or season
    case resume(UUID)
    case setAudio(title: UUID, track: UUID)
    case setSubtitles(title: UUID, track: UUID?)
    case openGallery(UUID)
    case openDocument(UUID)

    enum Kind: String, CaseIterable, Identifiable {
        case none = "Nothing", goto = "Go to screen", back = "Back", play = "Play title", playAll = "Play all in group",
             resume = "Resume title", setAudio = "Choose audio", setSubtitles = "Choose subtitles",
             openGallery = "Open gallery", openDocument = "Open document"
        var id: String { rawValue }
    }

    var kind: Kind {
        switch self {
        case .none: .none; case .goto: .goto; case .back: .back; case .play: .play; case .playAll: .playAll
        case .resume: .resume; case .setAudio: .setAudio; case .setSubtitles: .setSubtitles
        case .openGallery: .openGallery; case .openDocument: .openDocument
        }
    }

    var isNone: Bool { if case .none = self { return true }; return false }
}

/// A colour with alpha, stored as 0…1 components.
struct RGBA: Codable, Equatable, Hashable {
    var r: Double, g: Double, b: Double, a: Double = 1

    init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0
        if s.count == 8 {
            r = Double((v >> 24) & 0xFF) / 255; g = Double((v >> 16) & 0xFF) / 255; b = Double((v >> 8) & 0xFF) / 255; a = Double(v & 0xFF) / 255
        } else {
            r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255; b = Double(v & 0xFF) / 255; a = 1
        }
    }

    var hex: String {
        func c(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return a >= 0.999 ? String(format: "#%02X%02X%02X", c(r), c(g), c(b)) : String(format: "#%02X%02X%02X%02X", c(r), c(g), c(b), c(a))
    }

    func mixed(with o: RGBA, _ t: Double) -> RGBA {
        RGBA(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t, a: a + (o.a - a) * t)
    }
    func withAlpha(_ v: Double) -> RGBA { RGBA(r: r, g: g, b: b, a: v) }
}

extension MenuScreen {
    /// Lays buttons out in the title-safe area as a column, row or grid, clear of the template's title.
    mutating func arrangeButtons(_ layout: ButtonLayout) {
        let n = buttons.count
        guard n > 0 else { return }
        let safe = OEPKit.Rect.titleSafe
        switch layout {
        case .column:
            let h = 72.0, gap = 14.0
            let preferredTop: Double
            switch template.kind {
            case .dusk, .paperCut: preferredTop = 500
            case .archiveReel: preferredTop = 430
            default: preferredTop = 600
            }
            let top = max(safe.y, min(safe.maxY - Double(n) * (h + gap), preferredTop))
            let x: Double
            switch template.kind {
            case .inkWash: x = safe.maxX - 560
            case .monolith, .splitScreen, .plain: x = 960 - 280
            case .archiveReel: x = 340
            default: x = 200
            }
            for i in 0..<n { buttons[i].x = x; buttons[i].y = top + Double(i) * (h + gap); buttons[i].w = 560; buttons[i].h = h }
        case .row:
            let gap = 24.0
            let w = min(380, (safe.w - Double(n - 1) * gap) / Double(n))
            let total = Double(n) * w + Double(n - 1) * gap
            for i in 0..<n { buttons[i].x = 960 - total / 2 + Double(i) * (w + gap); buttons[i].y = safe.maxY - 110; buttons[i].w = w; buttons[i].h = 72 }
        case .grid:
            let cols = 3, gap = 28.0
            let w = (safe.w - Double(cols - 1) * gap) / Double(cols), h = 200.0
            for i in 0..<n {
                buttons[i].x = safe.x + Double(i % cols) * (w + gap)
                buttons[i].y = 330 + Double(i / cols) * (h + gap)
                buttons[i].w = w; buttons[i].h = h
            }
        }
    }
}
