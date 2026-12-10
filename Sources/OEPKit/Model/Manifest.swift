import Foundation

/// `manifest.json`: the edition and every asset in the package (spec section 4).
public struct Manifest: Codable, Hashable, Sendable {
    public var oep: String = OEP.version
    public var profile: Profile
    public var id: String
    public var edition: Edition
    public var languages: [String]
    public var titles: [Title]
    public var structure: Structure?
    public var assets: [String: Asset]
    public var navigation: String?
    public var startup: Startup?
    public var extensions: [String: JSONValue]?

    public init(profile: Profile, id: String, edition: Edition, languages: [String], titles: [Title],
                structure: Structure? = nil, assets: [String: Asset], navigation: String? = nil,
                startup: Startup? = nil, extensions: [String: JSONValue]? = nil) {
        self.profile = profile; self.id = id; self.edition = edition; self.languages = languages
        self.titles = titles; self.structure = structure; self.assets = assets
        self.navigation = navigation; self.startup = startup; self.extensions = extensions
    }

    public func title(_ id: String) -> Title? { titles.first { $0.id == id } }
    public var mainFeature: Title? { titles.first { $0.role == .feature } ?? titles.first { $0.role == .episode } }
}

public enum OEP {
    public static let version = "0.1"
    public static let mediaType = "application/vnd.oep+zip"
    public static let fileExtension = "oep"
    /// Layout reference canvas (spec 8.1).
    public static let canvasWidth: Double = 1920
    public static let canvasHeight: Double = 1080
}

public enum Profile: String, Codable, CaseIterable, Sendable {
    case baseline, enhanced
}

public struct Edition: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case film, series, collection, mixed }
    public var kind: Kind
    public var title: LocalizedText
    public var originalTitle: String?
    public var year: Int?
    public var synopsis: LocalizedText?
    public var credits: [Credit]?
    public var poster: String?
    public var rating: Rating?
    public var publisher: String?
    public var copyright: String?

    public init(kind: Kind, title: LocalizedText, originalTitle: String? = nil, year: Int? = nil,
                synopsis: LocalizedText? = nil, credits: [Credit]? = nil, poster: String? = nil,
                rating: Rating? = nil, publisher: String? = nil, copyright: String? = nil) {
        self.kind = kind; self.title = title; self.originalTitle = originalTitle; self.year = year
        self.synopsis = synopsis; self.credits = credits; self.poster = poster; self.rating = rating
        self.publisher = publisher; self.copyright = copyright
    }
}

public struct Credit: Codable, Hashable, Sendable {
    public var role: String
    public var name: String
    public init(role: String, name: String) { self.role = role; self.name = name }
}

public struct Rating: Codable, Hashable, Sendable {
    public var system: String
    public var value: String
    public init(system: String, value: String) { self.system = system; self.value = value }
}

public struct Title: Codable, Hashable, Sendable, Identifiable {
    public enum Role: String, Codable, CaseIterable, Sendable { case feature, episode, extra, ident, trailer }

    public var id: String
    public var role: Role
    public var extraType: ExtraType?
    public var title: LocalizedText
    public var video: String
    public var audio: [String]?
    public var subtitles: [String]?
    public var chapters: [Chapter]?
    public var thumbnail: String?
    public var duration: Double?
    public var synopsis: LocalizedText?
    /// For a feature: other cuts of the same film, by title id (spec 5.2).
    public var versions: [String]?
    /// A Baseline copy for Enhanced packages (spec 7).
    public var fallback: String?

    public init(id: String, role: Role, extraType: ExtraType? = nil, title: LocalizedText, video: String,
                audio: [String]? = nil, subtitles: [String]? = nil, chapters: [Chapter]? = nil,
                thumbnail: String? = nil, duration: Double? = nil, synopsis: LocalizedText? = nil,
                versions: [String]? = nil, fallback: String? = nil) {
        self.id = id; self.role = role; self.extraType = extraType; self.title = title; self.video = video
        self.audio = audio; self.subtitles = subtitles; self.chapters = chapters; self.thumbnail = thumbnail
        self.duration = duration; self.synopsis = synopsis; self.versions = versions; self.fallback = fallback
    }
}

/// Extra types: a fixed vocabulary, unknown values are kept and ignored (spec 5.3, 9).
public struct ExtraType: RawRepresentable, Codable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let behindTheScenes = ExtraType(rawValue: "behind-the-scenes")
    public static let featurette = ExtraType(rawValue: "featurette")
    public static let interview = ExtraType(rawValue: "interview")
    public static let deletedScene = ExtraType(rawValue: "deleted-scene")
    public static let alternateEnding = ExtraType(rawValue: "alternate-ending")
    public static let gagReel = ExtraType(rawValue: "gag-reel")
    public static let musicVideo = ExtraType(rawValue: "music-video")
    public static let shortFilm = ExtraType(rawValue: "short-film")
    public static let storyboard = ExtraType(rawValue: "storyboard")
    public static let testFootage = ExtraType(rawValue: "test-footage")
    public static let promo = ExtraType(rawValue: "promo")
    public static let other = ExtraType(rawValue: "other")

    public static let all: [ExtraType] = [.behindTheScenes, .featurette, .interview, .deletedScene, .alternateEnding,
                                          .gagReel, .musicVideo, .shortFilm, .storyboard, .testFootage, .promo, .other]

    public var displayName: String {
        rawValue.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }
}

public struct Chapter: Codable, Hashable, Sendable {
    public var start: String
    public var title: LocalizedText?
    public var thumbnail: String?
    public init(start: Double, title: LocalizedText?, thumbnail: String? = nil) {
        self.start = Timecode.string(start); self.title = title; self.thumbnail = thumbnail
    }
    public var startSeconds: Double { Timecode.seconds(start) ?? 0 }
}

public struct Asset: Codable, Hashable, Sendable {
    public var path: String
    public var type: String
    public var size: UInt64
    public var sha256: String
    public var lang: String?
    public var role: String?
    public var label: LocalizedText?
    public var immersive: Immersive?
    public var spatial: Spatial?

    public init(path: String, type: String, size: UInt64, sha256: String, lang: String? = nil,
                role: String? = nil, label: LocalizedText? = nil, immersive: Immersive? = nil, spatial: Spatial? = nil) {
        self.path = path; self.type = type; self.size = size; self.sha256 = sha256; self.lang = lang
        self.role = role; self.label = label; self.immersive = immersive; self.spatial = spatial
    }
}

/// Immersive video metadata (spec 7.1).
public struct Immersive: Codable, Hashable, Sendable {
    public var projection: String      // "equirectangular-360", "equirectangular-180", "cubemap", "fisheye", open list
    public var stereo: String?         // "mono", "top-bottom", "side-by-side", "multiview"
    public var fov: Double?
    public var yaw: Double?
    public var pitch: Double?
    public var roll: Double?
    public init(projection: String, stereo: String? = nil, fov: Double? = nil, yaw: Double? = nil, pitch: Double? = nil, roll: Double? = nil) {
        self.projection = projection; self.stereo = stereo; self.fov = fov; self.yaw = yaw; self.pitch = pitch; self.roll = roll
    }
}

public struct Spatial: Codable, Hashable, Sendable {
    public var format: String   // "ambix"
    public var order: Int
    public init(format: String, order: Int) { self.format = format; self.order = order }
}

public struct Structure: Codable, Hashable, Sendable {
    public var series: Series?
    public var extras: [ExtrasGroup]?
    public var galleries: [Gallery]?
    public var documents: [Document]?
    public init(series: Series? = nil, extras: [ExtrasGroup]? = nil, galleries: [Gallery]? = nil, documents: [Document]? = nil) {
        self.series = series; self.extras = extras; self.galleries = galleries; self.documents = documents
    }
}

public struct Series: Codable, Hashable, Sendable {
    public var seasons: [Season]
    public init(seasons: [Season]) { self.seasons = seasons }
}

public struct Season: Codable, Hashable, Sendable {
    public var id: String
    public var number: Int
    public var title: LocalizedText?
    public var poster: String?
    public var episodes: [String]
    public var playAll: Bool?
    public init(id: String, number: Int, title: LocalizedText?, poster: String? = nil, episodes: [String], playAll: Bool? = true) {
        self.id = id; self.number = number; self.title = title; self.poster = poster; self.episodes = episodes; self.playAll = playAll
    }
}

public struct ExtrasGroup: Codable, Hashable, Sendable {
    public var id: String
    public var name: LocalizedText
    /// Title, gallery or document ids, in order.
    public var items: [String]
    public var playAll: Bool?
    /// What the group belongs to: nil = the edition, or a title / season id.
    public var attachedTo: String?
    public init(id: String, name: LocalizedText, items: [String], playAll: Bool? = nil, attachedTo: String? = nil) {
        self.id = id; self.name = name; self.items = items; self.playAll = playAll; self.attachedTo = attachedTo
    }
}

public struct Gallery: Codable, Hashable, Sendable {
    public var id: String
    public var name: LocalizedText
    public var images: [GalleryImage]
    public var music: String?
    public init(id: String, name: LocalizedText, images: [GalleryImage], music: String? = nil) {
        self.id = id; self.name = name; self.images = images; self.music = music
    }
}

public struct GalleryImage: Codable, Hashable, Sendable {
    public var asset: String
    public var caption: LocalizedText?
    public init(asset: String, caption: LocalizedText? = nil) { self.asset = asset; self.caption = caption }
}

public struct Document: Codable, Hashable, Sendable {
    public var id: String
    public var name: LocalizedText
    public var asset: String
    public init(id: String, name: LocalizedText, asset: String) { self.id = id; self.name = name; self.asset = asset }
}

public struct Startup: Codable, Hashable, Sendable {
    /// Titles played before the home screen, e.g. a studio ident. Skippable.
    public var play: [String]?
    public var then: String?   // screen id; nil = home
    public init(play: [String]?, then: String? = nil) { self.play = play; self.then = then }
}
