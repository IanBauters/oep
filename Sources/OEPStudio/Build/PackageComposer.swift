import Foundation
import OEPKit

/// Turns the studio project into the package's manifest.json and navigation.json.
/// The simulator plays exactly this output, and the builder writes it, so what you test is what ships.
enum PackageComposer {

    enum SourcePlan {
        case media(MediaItem, convert: Bool)
        case renderedMenu(UUID)
    }

    struct Result {
        var manifest: Manifest
        var navigation: NavigationDocument
        var sources: [String: SourcePlan]
        var usedMediaIDs: Set<UUID>
    }

    static func key(_ prefix: String, _ id: UUID) -> String { prefix + "-" + id.uuidString.prefix(8).lowercased() }
    static func titleKey(_ id: UUID) -> String { key("t", id) }
    static func screenKey(_ id: UUID) -> String { key("s", id) }
    static func buttonKey(_ id: UUID) -> String { key("b", id) }
    static func assetKey(_ id: UUID) -> String { key("a", id) }
    static func groupKey(_ id: UUID) -> String { key("g", id) }
    static func galleryKey(_ id: UUID) -> String { key("p", id) }
    static func documentKey(_ id: UUID) -> String { key("d", id) }
    static func seasonKey(_ id: UUID) -> String { key("season", id) }
    static func menuAssetKey(_ id: UUID) -> String { "menu-" + screenKey(id) }

    static func finalExtension(_ item: MediaItem, profile: Profile) -> String {
        let ext = (item.fileName as NSString).pathExtension.lowercased()
        if MediaTools.fits(item, profile: profile) { return ext }
        switch item.kind {
        case .video: return "mp4"
        case .audio: return "m4a"
        case .subtitle: return "vtt"
        case .image: return "png"
        default: return ext
        }
    }

    static func slug(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let parts = s.lowercased().unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let joined = String(parts).split(separator: "-").joined(separator: "-")
        return String(joined.prefix(40)).ifEmptyString("file")
    }

    static func compose(_ p: StudioProject, renderedMenus: [UUID: URL]) -> Result {
        let langs = [p.language]
        func lt(_ s: String) -> LocalizedText { LocalizedText(s, lang: p.language) }

        var assets: [String: Asset] = [:]
        var sources: [String: SourcePlan] = [:]
        var used = Set<UUID>()

        func useMedia(_ id: UUID?) -> String? {
            guard let id, let item = p.mediaItem(id) else { return nil }
            let k = assetKey(id)
            if assets[k] == nil {
                let ext = finalExtension(item, profile: p.profile)
                let folder: String = {
                    switch item.kind {
                    case .video, .audio: "media"; case .image: "images"; case .subtitle: "subtitles"
                    case .document: "documents"; case .font: "fonts"
                    }
                }()
                var a = Asset(path: "\(folder)/\(slug(item.displayName))-\(k.dropFirst(2)).\(ext)",
                              type: MediaTools.mimeType(forExtension: ext), size: item.byteSize, sha256: "")
                a.lang = item.language
                a.role = item.role
                a.label = lt(item.displayName)
                if let proj = item.immersive { a.immersive = Immersive(projection: proj, stereo: "mono") }
                assets[k] = a
                sources[k] = .media(item, convert: !MediaTools.fits(item, profile: p.profile))
                used.insert(id)
            }
            return k
        }

        // Titles
        var titles: [Title] = []
        for t in p.titles {
            let video = useMedia(t.videoID) ?? "missing-video"
            let dur = p.mediaItem(t.videoID)?.duration
            var title = Title(id: titleKey(t.id), role: t.role,
                              extraType: t.role == .extra ? ExtraType(rawValue: t.extraType ?? "other") : nil,
                              title: lt(t.name), video: video,
                              audio: t.audioIDs.compactMap { useMedia($0) }.nilIfEmpty,
                              subtitles: t.subtitleIDs.compactMap { useMedia($0) }.nilIfEmpty,
                              chapters: t.chapters.sorted { $0.start < $1.start }.map { Chapter(start: $0.start, title: lt($0.name)) }.nilIfEmpty,
                              duration: dur, synopsis: t.synopsis.isEmpty ? nil : lt(t.synopsis))
            if t.role == .feature {
                title.versions = p.titles.filter { $0.versionOf == t.id }.map { titleKey($0.id) }.nilIfEmpty
            }
            titles.append(title)
        }

        // Structure
        let galleries = p.galleries.map { g in
            Gallery(id: galleryKey(g.id), name: lt(g.name), images: g.imageIDs.compactMap { useMedia($0) }.map { GalleryImage(asset: $0) }, music: useMedia(g.musicID))
        }
        let documents = p.documents.compactMap { d -> Document? in
            guard let k = useMedia(d.id) else { return nil }
            return Document(id: documentKey(d.id), name: lt(d.displayName), asset: k)
        }
        func refKey(_ r: ItemRef) -> String {
            switch r { case .title(let id): titleKey(id); case .gallery(let id): galleryKey(id); case .document(let id): documentKey(id) }
        }
        let groups = p.groups.map { ExtrasGroup(id: groupKey($0.id), name: lt($0.name), items: $0.items.map(refKey), playAll: $0.playAll) }
        let series: Series? = p.seasons.isEmpty ? nil : Series(seasons: p.seasons.map {
            Season(id: seasonKey($0.id), number: $0.number, title: lt($0.name), episodes: $0.episodeIDs.map(titleKey))
        })
        let structure = Structure(series: series, extras: groups.nilIfEmpty, galleries: galleries.nilIfEmpty, documents: documents.nilIfEmpty)

        // Navigation
        var screens: [Screen] = []
        for s in p.screens {
            var bg: Background
            if let mid = s.backgroundMediaID, let item = p.mediaItem(mid), let k = useMedia(mid) {
                if item.kind == .image { bg = Background(type: .image, asset: k) }
                else { bg = Background(type: .video, asset: k, intro: nil, loop: TimeRange(start: 0, end: item.duration ?? s.totalLength)) }
            } else {
                let k = menuAssetKey(s.id)
                assets[k] = Asset(path: "menus/\(slug(s.name))-\(screenKey(s.id).dropFirst(2)).mp4", type: "video/mp4", size: 0, sha256: "",
                                  label: lt("\(s.name) menu background"))
                sources[k] = .renderedMenu(s.id)
                bg = Background(type: .video, asset: k, intro: TimeRange(start: 0, end: s.introLength),
                                loop: TimeRange(start: s.introLength, end: s.totalLength))
            }
            let audio = useMedia(s.musicID).map { k in
                BackgroundAudio(asset: k, intro: nil, loop: TimeRange(start: 0, end: p.mediaItem(s.musicID)?.duration ?? s.totalLength))
            }
            let look = s.buttonStyle
            let style = NavButtonStyle(
                font: FontSpec(family: "Avenir Next", weight: look.weight, size: look.fontSize),
                align: look.align,
                normal: .init(color: look.normal.hex),
                focused: .init(color: look.focusedText.hex, background: look.focusedFill.hex, outline: look.focusRing.hex),
                activated: .init(color: look.activatedText.hex, background: look.activatedFill.hex))
            let buttons = s.buttons.map { b in
                NavButton(id: buttonKey(b.id), label: lt(b.label), spokenLabel: b.spokenLabel.isEmpty ? nil : lt(b.spokenLabel),
                          rect: b.rect,
                          focus: Focus(up: b.up.map(buttonKey), down: b.down.map(buttonKey), left: b.left.map(buttonKey), right: b.right.map(buttonKey)),
                          action: navAction(b.action, then: b.then, p),
                          visibleWhen: condition(b, p))
            }
            screens.append(Screen(id: screenKey(s.id), name: lt(s.name), background: bg, audio: audio, buttonStyle: style, buttons: buttons,
                                  defaultFocus: (s.defaultFocusID ?? s.buttons.first?.id).map(buttonKey),
                                  transition: NavTransition(type: s.transition, duration: s.transitionDuration),
                                  buttonsAppearAt: s.buttonsAppearAt))
        }
        let home = p.homeScreenID.map(screenKey) ?? screens.first?.id ?? "none"
        let nav = NavigationDocument(home: home, popup: p.popupScreenID.map(screenKey), screens: screens)
        assets["navigation"] = Asset(path: "navigation.json", type: "application/json", size: 0, sha256: "")

        let poster = useMedia(p.posterMediaID)
        let edition = Edition(kind: p.kind, title: lt(p.title), year: p.year, synopsis: p.synopsis.isEmpty ? nil : lt(p.synopsis), poster: poster)
        let startup = p.firstPlayTitleID.map { Startup(play: [titleKey($0)]) }
        let manifest = Manifest(profile: p.profile, id: p.id.uuidString.lowercased(), edition: edition, languages: langs, titles: titles,
                                structure: structure, assets: assets, navigation: "navigation", startup: startup,
                                extensions: ["be.ianbauters.oepstudio": .object(["version": .string(OEP.version)])])
        return Result(manifest: manifest, navigation: nav, sources: sources, usedMediaIDs: used)
    }

    static func navAction(_ a: ButtonAction, then: ButtonAction, _ p: StudioProject) -> Action {
        let next: Action? = then.isNone ? nil : navAction(then, then: .none, p)
        switch a {
        case .none: return .unknown(type: "none")
        case .goto(let s): return .goto(screen: screenKey(s), then: next)
        case .back: return .back
        case .play(let t, let ch): return .play(title: titleKey(t), chapter: ch, version: nil, then: next)
        case .playAll(let g):
            return .playAll(group: p.seasons.contains { $0.id == g } ? seasonKey(g) : groupKey(g), then: next)
        case .resume(let t): return .resume(title: titleKey(t), then: next)
        case .setAudio(let t, let tr): return .setAudio(title: titleKey(t), track: assetKey(tr), then: next)
        case .setSubtitles(let t, let tr): return .setSubtitles(title: titleKey(t), track: tr.map(assetKey), then: next)
        case .openGallery(let g): return .openGallery(gallery: galleryKey(g), then: next)
        case .openDocument(let d): return .openDocument(document: documentKey(d), then: next)
        }
    }

    static func condition(_ b: MenuButton, _ p: StudioProject) -> Condition? {
        var target: UUID? = p.features.first?.id
        switch b.action {
        case .resume(let t), .play(let t, _): target = t
        default: break
        }
        guard let target else { return nil }
        switch b.visibility {
        case .always: return nil
        case .whenResumable: return Condition(state: .lastPosition, title: titleKey(target), exists: true)
        case .whenNotStarted: return Condition(state: .watched, title: titleKey(target), exists: false)
        }
    }
}

extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

extension String {
    func ifEmptyString(_ s: String) -> String { isEmpty ? s : self }
}
