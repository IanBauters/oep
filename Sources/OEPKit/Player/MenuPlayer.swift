import Foundation

/// The behaviour every conforming player shares: screens, remote focus, actions and states
/// (spec 6.2 – 6.4). It knows nothing about drawing or media playback; a front end observes
/// `state` and acts on `request`.
public struct MenuPlayer: Sendable {
    public enum Request: Hashable, Sendable {
        case playTitle(id: String, start: Double, chapterIndex: Int?)
        case playList([String])
        case gallery(String)
        case document(String)
    }

    /// Kept per package and per user (spec 6.4).
    public struct Memory: Codable, Hashable, Sendable {
        public var lastPosition: [String: Double] = [:]
        public var watched: Set<String> = []
        public var audio: [String: String] = [:]
        public var subtitles: [String: String] = [:]   // title → track id, "off" for none
        public var language: String?
        public init() {}
    }

    public let manifest: Manifest
    public let navigation: NavigationDocument
    public private(set) var screenID: String
    public private(set) var focusID: String?
    public private(set) var activatedID: String?
    public private(set) var history: [(screen: String, focus: String?)] = []
    public private(set) var request: Request?
    public private(set) var pendingThen: Action?
    public private(set) var log: [String] = []
    public var memory: Memory
    public var preferredLanguages: [String]

    public init(manifest: Manifest, navigation: NavigationDocument, memory: Memory = Memory(), preferredLanguages: [String] = ["en"]) {
        self.manifest = manifest
        self.navigation = navigation
        self.memory = memory
        self.preferredLanguages = preferredLanguages
        screenID = navigation.home
        focusID = nil
        focusID = defaultFocus(on: navigation.home)
        if let idents = manifest.startup?.play, !idents.isEmpty {
            note("First play: " + idents.compactMap { manifest.title($0)?.title.resolve(languages) }.joined(separator: ", "))
        }
        note("Show \(screenName(screenID))")
    }

    public var languages: [String] { [memory.language].compactMap { $0 } + preferredLanguages }
    public var screen: Screen? { navigation.screen(screenID) }
    public func text(_ t: LocalizedText?) -> String { t?.resolve(languages, fallback: manifest.languages) ?? "" }
    public func screenName(_ id: String) -> String { text(navigation.screen(id)?.name) }

    /// Buttons on the current screen whose `visibleWhen` holds.
    public func visibleButtons(on screenID: String? = nil) -> [NavButton] {
        guard let s = navigation.screen(screenID ?? self.screenID) else { return [] }
        return s.buttons.filter { isVisible($0) }
    }

    public func isVisible(_ b: NavButton) -> Bool {
        guard let c = b.visibleWhen else { return true }
        let holds: Bool
        switch c.state {
        case .lastPosition: holds = (memory.lastPosition[c.title] ?? 0) > 1
        case .watched: holds = memory.watched.contains(c.title)
        }
        return holds == c.exists
    }

    public func isEnabled(_ b: NavButton) -> Bool {
        if case .unknown = b.action { return false }
        return true
    }

    // MARK: - Remote

    public mutating func move(_ d: Direction) {
        guard request == nil, let s = screen, let f = focusID, var target = s.button(f)?.focus[d] else { return }
        // Skip hidden buttons by continuing in the same direction.
        var guardCount = 0
        while let b = s.button(target), !isVisible(b), let next = b.focus[d], guardCount < s.buttons.count {
            target = next; guardCount += 1
        }
        guard let b = s.button(target), isVisible(b) else { return }
        focusID = b.id
        activatedID = nil
        note("Focus → \(text(b.label))")
    }

    /// Pointer hover: focus a button without activating it (spec 6.2: pointer and touch use `rect`).
    public mutating func focus(buttonID: String) {
        guard request == nil, let s = screen, let b = s.button(buttonID), isVisible(b), focusID != b.id else { return }
        focusID = b.id
        activatedID = nil
    }

    public mutating func select(buttonID: String) {
        guard let s = screen, let b = s.button(buttonID), isVisible(b) else { return }
        focusID = b.id
        activate()
    }

    public mutating func activate() {
        guard request == nil, let s = screen, let f = focusID, let b = s.button(f) else { return }
        guard isEnabled(b) else { note("Button disabled: unknown action"); return }
        activatedID = b.id
        perform(b.action)
    }

    public mutating func back() {
        if request != nil { finishPlayback(at: nil); return }
        if let last = history.popLast() {
            screenID = last.screen
            focusID = last.focus ?? defaultFocus(on: last.screen)
            note("Back to \(screenName(screenID))")
        } else if screenID != navigation.home {
            goHome()
        }
    }

    public mutating func goHome() {
        request = nil; pendingThen = nil; history.removeAll()
        screenID = navigation.home
        focusID = defaultFocus(on: screenID)
        note("Menu → \(screenName(screenID))")
    }

    public mutating func showPopup() {
        guard let p = navigation.popup else { return }
        history.append((screenID, focusID))
        screenID = p; focusID = defaultFocus(on: p)
        note("Pop-up menu")
    }

    /// Call when playback ends or is stopped. `position` is saved for `resume`.
    public mutating func finishPlayback(at position: Double?) {
        guard let r = request else { return }
        if case .playTitle(let id, _, _) = r {
            if let position { memory.lastPosition[id] = position }
            memory.watched.insert(id)
        }
        if case .playList(let ids) = r { memory.watched.formUnion(ids) }
        request = nil
        note("Stop · back to \(screenName(screenID))")
        if let then = pendingThen { pendingThen = nil; perform(then) }
    }

    // MARK: - Actions

    public mutating func perform(_ action: Action) {
        switch action {
        case .goto(let sid, let then):
            guard navigation.screen(sid) != nil else { return }
            history.append((screenID, focusID))
            screenID = sid
            focusID = defaultFocus(on: sid)
            activatedID = nil
            note("Go to \(screenName(sid))")
            if let then { perform(then) }
        case .back:
            back()
        case .play(let t, let ch, let version, let then):
            let id = version ?? t
            guard let title = manifest.title(id) else { return }
            var start = 0.0
            if let ch, let c = title.chapters, ch < c.count { start = c[ch].startSeconds }
            request = .playTitle(id: id, start: start, chapterIndex: ch)
            pendingThen = then
            note("Play \(text(title.title))" + (ch.map { " from chapter \($0 + 1)" } ?? ""))
        case .resume(let t, let then):
            let pos = memory.lastPosition[t] ?? 0
            request = .playTitle(id: t, start: pos, chapterIndex: nil)
            pendingThen = then
            note(pos > 1 ? "Resume \(text(manifest.title(t)?.title)) at \(Timecode.string(pos).dropLast(4))" : "Resume: nothing saved, play from the start")
        case .playAll(let g, let then):
            let items = manifest.structure?.extras?.first(where: { $0.id == g })?.items
                ?? manifest.structure?.series?.seasons.first(where: { $0.id == g })?.episodes ?? []
            let playable = items.filter { manifest.title($0) != nil }
            guard !playable.isEmpty else { return }
            request = .playList(playable)
            pendingThen = then
            note("Play all · \(playable.count) titles")
        case .setAudio(let t, let track, let then):
            memory.audio[t] = track
            note("Set audio: \(text(manifest.assets[track]?.label).ifEmpty(track))")
            if let then { perform(then) }
        case .setSubtitles(let t, let track, let then):
            memory.subtitles[t] = track ?? "off"
            note("Set subtitles: " + (track.map { text(manifest.assets[$0]?.label).ifEmpty($0) } ?? "off"))
            if let then { perform(then) }
        case .setLanguage(let l):
            memory.language = l
            note("Menu language: \(l)")
        case .openGallery(let g, let then):
            request = .gallery(g); pendingThen = then
            note("Open gallery \(text(manifest.structure?.galleries?.first { $0.id == g }?.name))")
        case .openDocument(let d, let then):
            request = .document(d); pendingThen = then
            note("Open document \(text(manifest.structure?.documents?.first { $0.id == d }?.name))")
        case .unknown:
            break
        }
    }

    // MARK: - Helpers

    public func defaultFocus(on screenID: String) -> String? {
        guard let s = navigation.screen(screenID) else { return nil }
        if let f = s.defaultFocus, let b = s.button(f), isVisible(b) { return f }
        return s.buttons.first(where: isVisible)?.id
    }

    public func audioLabel(for title: String) -> String {
        if let t = memory.audio[title] { return text(manifest.assets[t]?.label).ifEmpty(t) }
        if let first = manifest.title(title)?.audio?.first { return text(manifest.assets[first]?.label).ifEmpty("Main audio") }
        return "Main audio"
    }

    public func subtitleLabel(for title: String) -> String {
        guard let t = memory.subtitles[title], t != "off" else { return "Off" }
        return text(manifest.assets[t]?.label).ifEmpty(t)
    }

    private mutating func note(_ s: String) {
        log.insert(s, at: 0)
        if log.count > 60 { log.removeLast() }
    }
}

extension String {
    func ifEmpty(_ other: @autoclosure () -> String) -> String { isEmpty ? other() : self }
}
