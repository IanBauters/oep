import Foundation

/// A human-readable string in one or more languages, keyed by BCP 47 tag.
/// Encodes as a plain JSON object: `{ "en": "Play film", "nl": "Film afspelen" }` (spec 8.3).
public struct LocalizedText: Codable, Hashable, Sendable {
    public var values: [String: String]

    public init(_ values: [String: String]) { self.values = values }
    public init(_ text: String, lang: String = "en") { self.values = [lang: text] }

    /// The best string for the given language preference, falling back to the first listed language.
    public func resolve(_ preferred: [String], fallback: [String] = []) -> String {
        for lang in preferred + fallback {
            if let v = values[lang] { return v }
            // "nl-BE" also matches "nl"
            if let base = lang.split(separator: "-").first, let v = values[String(base)] { return v }
        }
        return values.sorted { $0.key < $1.key }.first?.value ?? ""
    }

    public var isEmpty: Bool { values.values.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { values = ["en": s] } else { values = try c.decode([String: String].self) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(values)
    }
}

/// A time range inside an asset, in seconds.
public struct TimeRange: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double
    public init(start: Double, end: Double) { self.start = start; self.end = end }
    public var duration: Double { max(0, end - start) }
}

/// Formats seconds as the spec's `HH:MM:SS.mmm`.
public enum Timecode {
    public static func string(_ seconds: Double) -> String {
        let total = max(0, seconds)
        let h = Int(total) / 3600, m = (Int(total) % 3600) / 60, s = Int(total) % 60
        let ms = Int(((total - floor(total)) * 1000).rounded()) % 1000
        return String(format: "%02d:%02d:%02d.%03d", h, m, s, ms)
    }

    public static func seconds(_ string: String) -> Double? {
        let parts = string.split(separator: ":")
        guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]) else { return nil }
        return h * 3600 + m * 60 + s
    }
}
