import Foundation

public struct Issue: Hashable, Sendable, Identifiable {
    public enum Severity: Int, Comparable, Sendable {
        case info = 0, warning = 1, error = 2
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }
    public enum Location: Hashable, Sendable {
        case package, manifest, title(String), asset(String), screen(String), button(screen: String, button: String)
    }
    public let id = UUID()
    public var severity: Severity
    public var message: String
    public var location: Location
    public var rule: String

    public init(_ severity: Severity, _ message: String, at location: Location, rule: String) {
        self.severity = severity; self.message = message; self.location = location; self.rule = rule
    }
}

/// Checks a manifest and navigation document against OEP 0.1 (spec section 10.1).
/// The container-level checks live in `validatePackage(_:)`.
public enum Validator {

    public static func validate(manifest m: Manifest, navigation nav: NavigationDocument?) -> [Issue] {
        var issues: [Issue] = []
        func add(_ s: Issue.Severity, _ msg: String, _ loc: Issue.Location, _ rule: String) { issues.append(Issue(s, msg, at: loc, rule: rule)) }

        // Manifest
        if m.oep.split(separator: ".").first != "0" { add(.error, "Unsupported OEP version \(m.oep).", .manifest, "version") }
        if m.languages.isEmpty { add(.error, "The manifest lists no languages.", .manifest, "languages") }
        if m.edition.title.isEmpty { add(.error, "The edition has no title.", .manifest, "edition.title") }
        if m.titles.isEmpty { add(.error, "The edition has no titles to play.", .manifest, "titles") }
        if m.edition.kind == .film && !m.titles.contains(where: { $0.role == .feature }) {
            add(.error, "A film edition needs at least one feature.", .manifest, "feature")
        }
        var titleIDs = Set<String>()
        for t in m.titles {
            if !titleIDs.insert(t.id).inserted { add(.error, "Title id “\(t.id)” is used twice.", .title(t.id), "unique-id") }
            if m.assets[t.video] == nil { add(.error, "\(t.title.resolve(m.languages)): video asset “\(t.video)” is missing.", .title(t.id), "asset-ref") }
            for a in (t.audio ?? []) + (t.subtitles ?? []) where m.assets[a] == nil {
                add(.error, "\(t.title.resolve(m.languages)): track “\(a)” is missing.", .title(t.id), "asset-ref")
            }
            for v in t.versions ?? [] where m.title(v) == nil {
                add(.error, "\(t.title.resolve(m.languages)): version “\(v)” is not a title.", .title(t.id), "version-ref")
            }
            if t.title.isEmpty { add(.warning, "Title “\(t.id)” has no name.", .title(t.id), "title-name") }
        }
        for (id, a) in m.assets {
            if !ZipWriter.isValid(a.path) { add(.error, "Asset “\(id)” has an invalid path “\(a.path)”.", .asset(id), "path") }
            if a.sha256.count != 64 { add(.warning, "Asset “\(id)” has no valid SHA-256.", .asset(id), "checksum") }
        }
        let paths = m.assets.values.map(\.path)
        if Set(paths).count != paths.count { add(.error, "Two assets point to the same file.", .manifest, "unique-path") }

        // Structure
        var containerIDs = titleIDs
        if let s = m.structure {
            for g in s.galleries ?? [] {
                containerIDs.insert(g.id)
                for img in g.images where m.assets[img.asset] == nil { add(.error, "Gallery “\(g.name.resolve(m.languages))”: image “\(img.asset)” is missing.", .manifest, "asset-ref") }
            }
            for d in s.documents ?? [] {
                containerIDs.insert(d.id)
                if m.assets[d.asset] == nil { add(.error, "Document “\(d.name.resolve(m.languages))” is missing its file.", .manifest, "asset-ref") }
            }
            for g in s.extras ?? [] {
                containerIDs.insert(g.id)
            }
            for g in s.extras ?? [] {
                for item in g.items where !containerIDs.contains(item) {
                    add(.error, "Extras group “\(g.name.resolve(m.languages))” refers to “\(item)”, which does not exist.", .manifest, "group-ref")
                }
            }
            for season in s.series?.seasons ?? [] {
                for e in season.episodes where m.title(e) == nil { add(.error, "Season \(season.number): episode “\(e)” is not a title.", .manifest, "episode-ref") }
            }
        }

        guard let nav else {
            add(.info, "No navigation.json: players will show a default menu.", .manifest, "default-menu")
            return issues
        }

        // Navigation
        let screenIDs = Set(nav.screens.map(\.id))
        if nav.screens.count != screenIDs.count { add(.error, "Two screens share an id.", .manifest, "unique-id") }
        if nav.screen(nav.home) == nil { add(.error, "The home screen “\(nav.home)” does not exist.", .manifest, "home") }
        if let p = nav.popup, nav.screen(p) == nil { add(.error, "The pop-up screen “\(p)” does not exist.", .manifest, "popup") }

        var usedTitles = Set<String>()
        var gotoEdges: [String: Set<String>] = [:]

        for s in nav.screens {
            let name = s.name.resolve(m.languages)
            let buttonIDs = Set(s.buttons.map(\.id))
            if buttonIDs.count != s.buttons.count { add(.error, "\(name): two buttons share an id.", .screen(s.id), "unique-id") }
            if let a = s.background.asset, m.assets[a] == nil { add(.error, "\(name): background asset “\(a)” is missing.", .screen(s.id), "asset-ref") }
            if s.background.type == .video {
                if s.background.loop == nil { add(.warning, "\(name): video background has no loop range, it will loop whole.", .screen(s.id), "loop") }
            }
            if let au = s.audio, m.assets[au.asset] == nil { add(.error, "\(name): music asset is missing.", .screen(s.id), "asset-ref") }
            if s.buttons.isEmpty && s.id != nav.popup { add(.warning, "\(name) has no buttons.", .screen(s.id), "buttons") }
            if let f = s.defaultFocus, !buttonIDs.contains(f) { add(.error, "\(name): default focus “\(f)” is not a button here.", .screen(s.id), "default-focus") }
            if s.defaultFocus == nil && !s.buttons.isEmpty { add(.error, "\(name) has no default focus.", .screen(s.id), "default-focus") }

            for b in s.buttons {
                let label = b.label.resolve(m.languages)
                let loc = Issue.Location.button(screen: s.id, button: b.id)
                if !Rect.actionSafe.contains(b.rect) { add(.error, "\(name) › \(label): outside the action-safe area.", loc, "action-safe") }
                else if !Rect.titleSafe.contains(b.rect) { add(.warning, "\(name) › \(label): text may fall outside the title-safe area.", loc, "title-safe") }
                if b.spokenLabel?.isEmpty ?? true {
                    add(.warning, "\(name) › \(label.isEmpty ? "icon button" : label): no spoken label. Screen readers will only say “button”.", loc, "spoken-label")
                }
                for target in b.focus.all where !buttonIDs.contains(target) {
                    add(.error, "\(name) › \(label): focus points to “\(target)”, which is not on this screen.", loc, "focus-ref")
                }
                var action: Action? = b.action
                while let a = action {
                    switch a {
                    case .goto(let sid, _):
                        if !screenIDs.contains(sid) { add(.error, "\(name) › \(label): goes to a screen that does not exist.", loc, "action-ref") }
                        gotoEdges[s.id, default: []].insert(sid)
                    case .play(let t, let ch, _, _):
                        if let title = m.title(t) {
                            usedTitles.insert(t)
                            if let ch, ch >= (title.chapters?.count ?? 0) { add(.error, "\(name) › \(label): chapter \(ch + 1) does not exist.", loc, "chapter-ref") }
                        } else { add(.error, "\(name) › \(label): plays a title that does not exist.", loc, "action-ref") }
                    case .resume(let t, _), .setAudio(let t, _, _), .setSubtitles(let t, _, _):
                        if m.title(t) == nil { add(.error, "\(name) › \(label): refers to a title that does not exist.", loc, "action-ref") } else { usedTitles.insert(t) }
                    case .playAll(let g, _):
                        if let group = m.structure?.extras?.first(where: { $0.id == g }) { usedTitles.formUnion(group.items) }
                        else if let season = m.structure?.series?.seasons.first(where: { $0.id == g }) { usedTitles.formUnion(season.episodes) }
                        else { add(.error, "\(name) › \(label): plays a group that does not exist.", loc, "action-ref") }
                    case .openGallery(let g, _):
                        if m.structure?.galleries?.contains(where: { $0.id == g }) != true { add(.error, "\(name) › \(label): opens a gallery that does not exist.", loc, "action-ref") }
                    case .openDocument(let d, _):
                        if m.structure?.documents?.contains(where: { $0.id == d }) != true { add(.error, "\(name) › \(label): opens a document that does not exist.", loc, "action-ref") }
                    case .setLanguage(let l):
                        if !m.languages.contains(l) { add(.warning, "\(name) › \(label): language “\(l)” is not in the edition.", loc, "language") }
                    case .unknown(let t):
                        add(.warning, "\(name) › \(label): unknown action “\(t)”, players will disable this button.", loc, "unknown-action")
                    case .back: break
                    }
                    action = a.then
                }
                if case .setAudio(_, let track, _) = b.action, m.assets[track] == nil { add(.error, "\(name) › \(label): audio track is missing.", loc, "asset-ref") }
                if case .setSubtitles(_, let track?, _) = b.action, m.assets[track] == nil { add(.error, "\(name) › \(label): subtitle track is missing.", loc, "asset-ref") }
            }

            // Remote reachability from the default focus.
            if let start = s.defaultFocus, buttonIDs.contains(start) {
                var seen: Set<String> = [start], queue = [start]
                while let cur = queue.popLast() {
                    for n in s.button(cur)?.focus.all ?? [] where !seen.contains(n) && buttonIDs.contains(n) { seen.insert(n); queue.append(n) }
                }
                for b in s.buttons where !seen.contains(b.id) {
                    add(.error, "\(name) › \(b.label.resolve(m.languages)): can't be reached with the remote.", .button(screen: s.id, button: b.id), "reachable")
                }
            }
        }

        // Every screen reachable from home (a way in), and a way back exists through Back.
        var reach: Set<String> = [nav.home], q = [nav.home]
        while let cur = q.popLast() { for n in gotoEdges[cur] ?? [] where !reach.contains(n) { reach.insert(n); q.append(n) } }
        if let p = nav.popup { reach.insert(p) }
        for s in nav.screens where !reach.contains(s.id) {
            add(.warning, "\(s.name.resolve(m.languages)) can't be reached from \(nav.screen(nav.home)?.name.resolve(m.languages) ?? "home").", .screen(s.id), "screen-reachable")
        }
        for t in m.titles where !usedTitles.contains(t.id) && t.role != .ident {
            let inStartup = m.startup?.play?.contains(t.id) ?? false
            let isVersion = m.titles.contains { $0.versions?.contains(t.id) ?? false }
            if !inStartup && !isVersion { add(.warning, "\(t.title.resolve(m.languages)) is not used by any button.", .title(t.id), "title-used") }
        }
        return issues
    }

    /// Container rules (spec 3.1) plus manifest and navigation checks, sizes and optional checksums.
    public static func validatePackage(at url: URL, verifyChecksums: Bool = false) -> [Issue] {
        var issues: [Issue] = []
        let pkg: OEPPackage
        do { pkg = try OEPPackage(url: url) } catch {
            return [Issue(.error, error.localizedDescription, at: .package, rule: "open")]
        }
        if url.pathExtension.lowercased() != OEP.fileExtension {
            issues.append(Issue(.warning, "The file extension should be .oep.", at: .package, rule: "extension"))
        }
        if let zip = pkg.zip {
            if let first = zip.entries.first, first.name == "mimetype", first.dataOffset != 38 {
                issues.append(Issue(.error, "The mimetype entry must have no extra field.", at: .package, rule: "mimetype"))
            }
            for e in zip.entries {
                if e.method != 0 { issues.append(Issue(.error, "“\(e.name)” is compressed; every entry must be stored.", at: .package, rule: "stored")) }
                if e.flags & 0x8 != 0 { issues.append(Issue(.error, "“\(e.name)” uses a data descriptor, which OEP does not allow.", at: .package, rule: "descriptor")) }
                if !ZipWriter.isValid(e.name) && !e.name.hasSuffix("/") { issues.append(Issue(.error, "“\(e.name)” is not a valid entry name.", at: .package, rule: "names")) }
            }
        }
        let m = pkg.manifest
        let listed = Set(m.assets.values.map(\.path))
        for name in pkg.entryNames where !["mimetype", "manifest.json"].contains(name) && !name.hasSuffix("/") && !listed.contains(name) {
            issues.append(Issue(.warning, "“\(name)” is in the package but not listed in the manifest.", at: .package, rule: "unlisted"))
        }
        for (id, a) in m.assets {
            guard let size = pkg.size(ofEntry: a.path) else {
                issues.append(Issue(.error, "Asset “\(id)” (\(a.path)) is not in the package.", at: .asset(id), rule: "asset-present")); continue
            }
            if size != a.size { issues.append(Issue(.error, "Asset “\(id)” is \(size) bytes, the manifest says \(a.size).", at: .asset(id), rule: "size")) }
            if verifyChecksums, let u = try? pkg.fileURL(forAsset: id), let d = try? FileDigest.of(fileAt: u), d.sha256 != a.sha256 {
                issues.append(Issue(.error, "Asset “\(id)” is damaged: its SHA-256 does not match.", at: .asset(id), rule: "checksum"))
            }
        }
        issues += validate(manifest: m, navigation: pkg.navigation)
        if verifyChecksums { pkg.removeCache() }
        return issues
    }
}
