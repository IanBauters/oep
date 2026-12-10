import Foundation
import SwiftUI
import AppKit
import OEPKit

enum WorkspaceMode: String, CaseIterable, Identifiable {
    case edit = "Edit", map = "Map", templates = "Templates", simulate = "Simulate"
    var id: String { rawValue }
}

enum SidebarItem: Hashable {
    case edition, title(UUID), group(UUID), gallery(UUID), document(UUID), screen(UUID), media(MediaKind?), checks
}

/// Owns the open project: loading, saving, undo, media import and the editor's selection.
@MainActor
final class ProjectStore: ObservableObject {
    @Published var project: StudioProject? { didSet { if project != nil && project != oldValue { scheduleSave() } } }
    @Published private(set) var folderURL: URL?
    @Published var mode: WorkspaceMode = .edit
    @Published var sidebar: SidebarItem? = .edition
    @Published var selectedScreenID: UUID?
    @Published var selectedButtonID: UUID?
    @Published var previewTime: Double = 6
    /// When the preview is playing: the wall-clock start and the preview time it started from.
    @Published private(set) var playStart: Date?
    private(set) var playStartTime: Double = 0
    var isPlayingPreview: Bool { playStart != nil }
    @Published var showBuild = false
    @Published var showFocusMap = true
    @Published var showSafeAreas = true
    @Published var errorMessage: String?
    @Published var busyMessage: String?
    @Published private(set) var thumbnails: [UUID: CGImage] = [:]
    @Published private(set) var issues: [Issue] = []

    private var undoStack: [StudioProject] = []
    private var redoStack: [StudioProject] = []
    private var lastCoalesceKey: String?
    private var lastCoalesceTime = Date.distantPast
    private var saveTask: Task<Void, Never>?
    private var validateTask: Task<Void, Never>?

    var mediaFolder: URL? { folderURL?.appendingPathComponent("media", isDirectory: true) }
    func url(for item: MediaItem) -> URL? { mediaFolder?.appendingPathComponent(item.fileName) }

    // MARK: - Opening and saving

    static let projectExtension = "oepstudio"

    func newProject(title: String, at url: URL) {
        do {
            let folder = url.pathExtension == Self.projectExtension ? url : url.appendingPathExtension(Self.projectExtension)
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("media"), withIntermediateDirectories: true)
            var p = StudioProject(title: title)
            p.year = Calendar.current.component(.year, from: Date())
            folderURL = folder
            undoStack = []; redoStack = []
            project = p
            ensureDefaultMenus()
            saveNow()
            remember(folder)
            sidebar = .edition
        } catch { errorMessage = error.localizedDescription }
    }

    func open(_ url: URL) {
        do {
            let data = try Data(contentsOf: url.appendingPathComponent("project.json"))
            let p = try JSONDecoder().decode(StudioProject.self, from: data)
            folderURL = url
            undoStack = []; redoStack = []
            thumbnails = [:]
            project = p
            selectedScreenID = p.homeScreenID ?? p.screens.first?.id
            remember(url)
            Task { await refreshThumbnails() }
        } catch {
            errorMessage = "“\(url.lastPathComponent)” could not be opened: \(error.localizedDescription)"
        }
    }

    func close() {
        saveNow()
        project = nil; folderURL = nil; thumbnails = [:]
    }

    func saveNow() {
        guard let project, let folderURL else { return }
        do {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(project).write(to: folderURL.appendingPathComponent("project.json"), options: .atomic)
        } catch { errorMessage = "Saving failed: \(error.localizedDescription)" }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
        validateTask?.cancel()
        validateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            self?.revalidate()
        }
    }

    var recentProjects: [URL] {
        (UserDefaults.standard.stringArray(forKey: "recentProjects") ?? []).map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("project.json").path) }
    }

    private func remember(_ url: URL) {
        var list = UserDefaults.standard.stringArray(forKey: "recentProjects") ?? []
        list.removeAll { $0 == url.path }
        list.insert(url.path, at: 0)
        UserDefaults.standard.set(Array(list.prefix(8)), forKey: "recentProjects")
    }

    // MARK: - Changes and undo

    /// Every edit goes through here so it can be undone. Edits with the same `coalesce` key
    /// within a second (a drag, a slider) become one undo step.
    func update(coalesce key: String? = nil, _ change: (inout StudioProject) -> Void) {
        guard var p = project else { return }
        let now = Date()
        if key == nil || key != lastCoalesceKey || now.timeIntervalSince(lastCoalesceTime) > 1 {
            undoStack.append(p)
            if undoStack.count > 200 { undoStack.removeFirst() }
            redoStack.removeAll()
        }
        lastCoalesceKey = key; lastCoalesceTime = now
        change(&p)
        project = p
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let prev = undoStack.popLast(), let cur = project else { return }
        redoStack.append(cur); project = prev; lastCoalesceKey = nil
    }

    func redo() {
        guard let next = redoStack.popLast(), let cur = project else { return }
        undoStack.append(cur); project = next; lastCoalesceKey = nil
    }

    // MARK: - Preview clock

    func togglePreview() {
        if let start = playStart {
            previewTime = previewTime(at: Date(), from: start)
            playStart = nil
        } else {
            playStartTime = previewTime
            playStart = Date()
        }
    }

    func stopPreview() { if playStart != nil { togglePreview() } }

    /// Preview time for a moment while playing: runs the intro once, then repeats the loop.
    func previewTime(at date: Date, from start: Date? = nil) -> Double {
        guard let start = start ?? playStart, let s = selectedScreen else { return previewTime }
        let t = playStartTime + date.timeIntervalSince(start)
        if t <= s.totalLength { return t }
        return s.introLength + (t - s.introLength).truncatingRemainder(dividingBy: max(0.5, s.loopLength))
    }

    func seek(_ t: Double) {
        let total = selectedScreen?.totalLength ?? 24
        previewTime = min(max(0, t), total)
        if playStart != nil { playStartTime = previewTime; playStart = Date() }
    }

    // MARK: - Media

    func importMedia(_ urls: [URL]) {
        guard let mediaFolder else { return }
        Task {
            busyMessage = "Importing \(urls.count) file\(urls.count == 1 ? "" : "s")…"
            defer { busyMessage = nil }
            var added: [MediaItem] = []
            for url in urls {
                guard let kind = MediaKind.of(url) else { continue }
                let name = uniqueName(for: url.lastPathComponent, in: mediaFolder)
                let dest = mediaFolder.appendingPathComponent(name)
                do {
                    try await Task.detached { try FileManager.default.copyItem(at: url, to: dest) }.value
                } catch { errorMessage = "“\(url.lastPathComponent)” could not be copied: \(error.localizedDescription)"; continue }
                var item = MediaItem(fileName: name, originalName: url.lastPathComponent, kind: kind)
                await MediaTools.probe(dest, into: &item)
                added.append(item)
            }
            guard !added.isEmpty else { return }
            update { p in
                p.media.append(contentsOf: added)
                for item in added where item.kind == .video {
                    let isFirstFeature = !p.titles.contains { $0.role == .feature }
                    var t = StudioTitle(name: item.displayName)
                    t.videoID = item.id
                    if isFirstFeature {
                        t.role = .feature; t.extraType = nil; t.name = p.title
                        t.chapters = [StudioChapter(start: 0, name: "Opening")]
                    }
                    p.titles.append(t)
                }
                if p.posterMediaID == nil, let img = added.first(where: { $0.kind == .image }) { p.posterMediaID = img.id }
            }
            ensureDefaultMenus()
            await refreshThumbnails()
        }
    }

    private func uniqueName(for name: String, in folder: URL) -> String {
        let base = (name as NSString).deletingPathExtension.replacingOccurrences(of: "/", with: "-")
        let ext = (name as NSString).pathExtension.lowercased()
        var candidate = "\(base).\(ext)", i = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) { candidate = "\(base) \(i).\(ext)"; i += 1 }
        return candidate
    }

    func refreshThumbnails() async {
        guard let project else { return }
        for item in project.media where thumbnails[item.id] == nil {
            guard let u = url(for: item) else { continue }
            let at = min(10, (item.duration ?? 2) * 0.3)
            if let img = await MediaTools.thumbnail(for: u, kind: item.kind, at: at) { thumbnails[item.id] = img }
        }
    }

    func backgroundImage(for screen: MenuScreen) -> CGImage? {
        guard let id = screen.backgroundMediaID else { return nil }
        return thumbnails[id]
    }

    // MARK: - Menus

    var selectedScreen: MenuScreen? { project?.screen(selectedScreenID) }
    var selectedButton: MenuButton? { selectedScreen?.button(selectedButtonID) }

    func updateScreen(_ id: UUID?, coalesce: String? = nil, _ change: (inout MenuScreen) -> Void) {
        guard let id else { return }
        update(coalesce: coalesce) { p in
            if let i = p.screens.firstIndex(where: { $0.id == id }) { change(&p.screens[i]) }
        }
    }

    func updateButton(screen: UUID?, button: UUID?, coalesce: String? = nil, _ change: (inout MenuButton) -> Void) {
        guard let button else { return }
        updateScreen(screen, coalesce: coalesce) { s in
            if let i = s.buttons.firstIndex(where: { $0.id == button }) { change(&s.buttons[i]) }
        }
    }

    @discardableResult
    func addScreen(name: String, template: TemplateKind = .dusk, title: String? = nil) -> UUID {
        var s = MenuScreen(name: name, titleText: title ?? project?.title ?? name)
        s.template = template.defaults
        s.buttonStyle = template.buttonLook
        if name != "Main" { s.template.titleSize = 96; s.titleText = name }
        let id = s.id
        update { p in
            p.screens.append(s)
            if p.homeScreenID == nil { p.homeScreenID = id }
        }
        selectedScreenID = id
        selectedButtonID = nil
        return id
    }

    func deleteScreen(_ id: UUID) {
        update { p in
            p.screens.removeAll { $0.id == id }
            for i in p.screens.indices {
                for j in p.screens[i].buttons.indices where p.screens[i].buttons[j].action == .goto(id) { p.screens[i].buttons[j].action = .back }
            }
            if p.homeScreenID == id { p.homeScreenID = p.screens.first?.id }
            if p.popupScreenID == id { p.popupScreenID = nil }
        }
        if selectedScreenID == id { selectedScreenID = project?.homeScreenID }
    }

    @discardableResult
    func addButton(to screenID: UUID?, label: String, action: ButtonAction) -> UUID? {
        guard let screenID, let s = project?.screen(screenID) else { return nil }
        let lowest = s.buttons.map { $0.y + $0.h }.max() ?? 486
        let x = s.buttons.first?.x ?? 200
        var b = MenuButton(label: label, x: x, y: min(900, lowest + 14), w: s.buttons.first?.w ?? 560, h: s.buttons.first?.h ?? 72)
        b.spokenLabel = label
        b.action = action
        let id = b.id
        updateScreen(screenID) { sc in
            sc.buttons.append(b)
            if sc.defaultFocusID == nil { sc.defaultFocusID = id }
        }
        autoFocus(screenID)
        selectedButtonID = id
        return id
    }

    func deleteButton(_ id: UUID, from screenID: UUID?) {
        updateScreen(screenID) { s in
            s.buttons.removeAll { $0.id == id }
            for i in s.buttons.indices { for d in Direction.allCases where s.buttons[i].link(d) == id { s.buttons[i].setLink(d, nil) } }
            if s.defaultFocusID == id { s.defaultFocusID = s.buttons.first?.id }
        }
        if selectedButtonID == id { selectedButtonID = nil }
    }

    /// Lays buttons out in the title-safe area as a column, row or grid.
    func arrangeButtons(_ screenID: UUID?, layout: ButtonLayout) {
        updateScreen(screenID, coalesce: "arrange") { s in
            let n = s.buttons.count
            guard n > 0 else { return }
            let safe = OEPKit.Rect.titleSafe
            switch layout {
            case .column:
                let h = 72.0, gap = 14.0
                let top = min(safe.maxY - Double(n) * (h + gap), s.template.kind == .dusk || s.template.kind == .paperCut ? 500 : 600)
                let x: Double = s.template.kind == .inkWash ? safe.maxX - 560 : (s.template.kind == .monolith || s.template.kind == .splitScreen ? 960 - 280 : 200)
                for i in 0..<n { s.buttons[i].x = x; s.buttons[i].y = top + Double(i) * (h + gap); s.buttons[i].w = 560; s.buttons[i].h = h }
            case .row:
                let gap = 24.0
                let w = min(380, (safe.w - Double(n - 1) * gap) / Double(n))
                let total = Double(n) * w + Double(n - 1) * gap
                for i in 0..<n { s.buttons[i].x = 960 - total / 2 + Double(i) * (w + gap); s.buttons[i].y = safe.maxY - 110; s.buttons[i].w = w; s.buttons[i].h = 72 }
            case .grid:
                let cols = 3, gap = 28.0
                let w = (safe.w - Double(cols - 1) * gap) / Double(cols), h = 200.0
                for i in 0..<n {
                    s.buttons[i].x = safe.x + Double(i % cols) * (w + gap)
                    s.buttons[i].y = 330 + Double(i / cols) * (h + gap)
                    s.buttons[i].w = w; s.buttons[i].h = h
                }
            }
        }
    }

    /// Sets each button's up/down/left/right to its nearest neighbour in that direction.
    func autoFocus(_ screenID: UUID?) {
        updateScreen(screenID, coalesce: "autofocus") { s in
            let bs = s.buttons
            for i in bs.indices {
                let a = bs[i]
                for d in Direction.allCases {
                    var best: (UUID, Double)? = nil
                    for b in bs where b.id != a.id {
                        let dx = b.rect.midX - a.rect.midX, dy = b.rect.midY - a.rect.midY
                        let (along, across): (Double, Double) = {
                            switch d { case .up: (-dy, abs(dx)); case .down: (dy, abs(dx)); case .left: (-dx, abs(dy)); case .right: (dx, abs(dy)) }
                        }()
                        guard along > 4 else { continue }
                        let score = along + across * 2.5
                        if best == nil || score < best!.1 { best = (b.id, score) }
                    }
                    s.buttons[i].setLink(d, best?.0)
                }
            }
            // A single column wraps top to bottom, as most players expect.
            let col = s.buttons.sorted { $0.y < $1.y }
            if col.count > 2, Set(col.map { Int($0.x) }).count == 1 {
                if let first = col.first, let last = col.last,
                   let fi = s.buttons.firstIndex(where: { $0.id == first.id }), let li = s.buttons.firstIndex(where: { $0.id == last.id }) {
                    s.buttons[fi].up = last.id; s.buttons[li].down = first.id
                }
            }
            if s.defaultFocusID == nil || s.button(s.defaultFocusID) == nil { s.defaultFocusID = col.first?.id }
        }
    }

    /// Makes Main (and Extras, Audio and subtitles) screens from what the project holds,
    /// so a new edition is playable straight away. Only adds what is missing.
    func ensureDefaultMenus() {
        guard let p = project else { return }
        if p.screens.isEmpty {
            let main = addScreen(name: "Main", template: .dusk, title: p.title)
            updateScreen(main) { $0.subtitleText = p.kind == .series ? "The complete series" : "A film" }
        }
        guard let p2 = project, let mainID = p2.homeScreenID, let main = p2.screen(mainID) else { return }
        var addedToMain = false
        if let feature = p2.features.first, !main.buttons.contains(where: { if case .play = $0.action { return true }; return false }) {
            addButton(to: mainID, label: "Play film", action: .play(feature.id, chapter: nil))
            addedToMain = true
            if let resume = addButton(to: mainID, label: "Resume", action: .resume(feature.id)) {
                updateButton(screen: mainID, button: resume) { $0.visibility = .whenResumable; $0.spokenLabel = "Resume the film" }
            }
            if let b = project?.screen(mainID)?.buttons.first { updateButton(screen: mainID, button: b.id) { $0.spokenLabel = "Play the film" } }
        }
        if !p2.extras.isEmpty, !p2.screens.contains(where: { $0.name == "Extras" }) {
            let extrasID = addScreen(name: "Extras", template: main.template.kind)
            updateScreen(extrasID) { s in
                s.template = main.template; s.template.titleSize = 96; s.titleText = "Extras"; s.subtitleText = ""
                s.buttonStyle = main.buttonStyle
            }
            for t in p2.extras { addButton(to: extrasID, label: t.name, action: .play(t.id, chapter: nil)) }
            addButton(to: extrasID, label: "Back", action: .back)
            addButton(to: mainID, label: "Extras", action: .goto(extrasID))
            addedToMain = true
            arrangeButtons(extrasID, layout: .column); autoFocus(extrasID)
            selectedScreenID = mainID
        }
        if let f = project?.features.first, f.audioIDs.count + f.subtitleIDs.count > 0,
           !(project?.screens.contains { $0.name == "Audio and subtitles" } ?? true) {
            let audioID = addScreen(name: "Audio and subtitles", template: main.template.kind)
            updateScreen(audioID) { s in s.template = main.template; s.template.titleSize = 96; s.titleText = "Audio and subtitles"; s.subtitleText = ""; s.buttonStyle = main.buttonStyle }
            for a in f.audioIDs { if let m = project?.mediaItem(a) { addButton(to: audioID, label: m.displayName, action: .setAudio(title: f.id, track: a)) } }
            for st in f.subtitleIDs { if let m = project?.mediaItem(st) { addButton(to: audioID, label: "\(m.displayName) subtitles", action: .setSubtitles(title: f.id, track: st)) } }
            addButton(to: audioID, label: "Subtitles off", action: .setSubtitles(title: f.id, track: nil))
            addButton(to: audioID, label: "Back", action: .back)
            addButton(to: mainID, label: "Audio and subtitles", action: .goto(audioID))
            addedToMain = true
            arrangeButtons(audioID, layout: .column); autoFocus(audioID)
            selectedScreenID = mainID
        }
        if addedToMain {
            arrangeButtons(mainID, layout: project?.screen(mainID)?.template.layout ?? .column)
            autoFocus(mainID)
        }
    }

    // MARK: - Validation

    func revalidate() {
        guard let project else { issues = []; return }
        let composed = PackageComposer.compose(project, renderedMenus: [:])
        var all = Validator.validate(manifest: composed.manifest, navigation: composed.navigation)
        // Asset-level rules can't be checked before building; drop those.
        all.removeAll { $0.rule == "checksum" }
        all = all.map { issue in
            var i = issue
            if i.rule == "unknown-action", i.message.contains("“none”") {
                i.message = i.message.replacingOccurrences(of: "unknown action “none”, players will disable this button.", with: "does nothing yet. Choose an action in the inspector.")
            }
            return i
        }
        for item in project.media where composed.usedMediaIDs.contains(item.id) && !MediaTools.fits(item, profile: project.profile) {
            all.append(Issue(.info, "\(item.displayName) will be converted to \(project.profile == .baseline ? "Baseline" : "Enhanced") formats when you build.", at: .package, rule: "convert"))
        }
        issues = all
    }

    func issues(forScreen id: UUID) -> [Issue] {
        let key = PackageComposer.screenKey(id)
        return issues.filter {
            switch $0.location {
            case .screen(let s): s == key
            case .button(let s, _): s == key
            default: false
            }
        }
    }
}
