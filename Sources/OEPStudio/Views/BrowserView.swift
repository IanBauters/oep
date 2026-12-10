import SwiftUI
import OEPKit

struct BrowserView: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        VStack(spacing: 0) {
            switch store.sidebar {
            case .title(let id): TitleDetail(titleID: id)
            case .group(let id): GroupDetail(groupID: id)
            case .gallery(let id): GalleryDetail(galleryID: id)
            case .document(let id): DocumentDetail(mediaID: id)
            case .media: MediaGrid()
            case .checks: ChecksList()
            case .edition: EditionOverview()
            default: ScreensGrid()
            }
        }
        .background(Theme.panel)
    }
}

// MARK: - Screens

struct ScreensGrid: View {
    @EnvironmentObject var store: ProjectStore
    var body: some View {
        let screens = store.project?.screens ?? []
        PanelHeader(title: "Menus", detail: "· \(screens.count) screen\(screens.count == 1 ? "" : "s")") {
            SwiftUI.Button { store.addScreen(name: "New screen", template: store.selectedScreen?.template.kind ?? .dusk) } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless).help("New screen")
        }
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 14) {
                ForEach(screens) { s in
                    VStack(alignment: .leading, spacing: 5) {
                        ScreenThumbnail(screen: s)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(store.selectedScreenID == s.id ? Theme.selection : Theme.stroke, lineWidth: store.selectedScreenID == s.id ? 2 : 1))
                        HStack(spacing: 4) {
                            Text(s.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                            if s.id == store.project?.homeScreenID { Text("· home").font(.system(size: 11)).foregroundStyle(Theme.selection) }
                        }
                        Text(s.backgroundMediaID == nil ? "\(s.template.kind.displayName) · loop \(Int(s.loopLength)) s" : "Own background")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.text3)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { store.selectedScreenID = s.id; store.selectedButtonID = nil; store.sidebar = .screen(s.id) }
                }
            }
            .padding(12)
        }
    }
}

struct ScreenThumbnail: View {
    @EnvironmentObject var store: ProjectStore
    let screen: MenuScreen
    var time: Double? = nil
    var body: some View {
        let bg = store.backgroundImage(for: screen)
        let screen = self.screen, time = self.time
        Canvas { ctx, size in
            ctx.withCGContext { cg in
                TemplateRenderer.draw(cg, size: size, screen: screen, time: time ?? screen.introLength + 2, backgroundImage: bg)
            }
            // Buttons, as simple bars, so screens can be told apart.
            let sx = size.width / OEP.canvasWidth, sy = size.height / OEP.canvasHeight
            for b in screen.buttons {
                let r = CGRect(x: b.x * sx, y: (b.y + b.h * 0.35) * sy, width: min(b.w * sx * 0.6, Double(b.label.count) * 22 * sx + 4), height: max(2, b.h * sy * 0.3))
                ctx.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(Color(screen.buttonStyle.normal).opacity(0.9)))
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Media

struct MediaGrid: View {
    @EnvironmentObject var store: ProjectStore
    @State private var filter: MediaKind? = nil

    var body: some View {
        let p = store.project ?? StudioProject(title: "")
        let items = p.media.filter { filter == nil || $0.kind == filter }
        PanelHeader(title: "Media", detail: "· \(items.count)") {
            Picker("", selection: $filter) {
                Text("All").tag(MediaKind?.none)
                ForEach(MediaKind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) }
            }
            .labelsHidden().frame(width: 110)
            SwiftUI.Button { Panels.importMedia(store) } label: { Image(systemName: "square.and.arrow.down") }.buttonStyle(.borderless)
        }
        if p.media.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 30)).foregroundStyle(Theme.text3)
                Text("Drop your film, extras, music, stills, subtitles and PDFs here, or press ⌘I.").font(.system(size: 12)).foregroundStyle(Theme.text2)
                    .multilineTextAlignment(.center).frame(maxWidth: 240)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 14) {
                    ForEach(items) { m in MediaCell(item: m) }
                }
                .padding(12)
            }
        }
    }
}

struct MediaCell: View {
    @EnvironmentObject var store: ProjectStore
    let item: MediaItem

    var body: some View {
        let p = store.project!
        let fits = MediaTools.fits(item, profile: p.profile)
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(Theme.field)
                if let img = store.thumbnails[item.id] {
                    Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Theme.text3)
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(alignment: .bottomTrailing) {
                if let d = item.duration { Text(formatTime(d)).font(.system(size: 10).monospacedDigit()).padding(3).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3)).padding(4) }
            }
            Text(item.displayName).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
            HStack(spacing: 4) {
                Text(detail).font(.system(size: 10.5)).foregroundStyle(Theme.text3).lineLimit(1)
                Spacer()
                if !fits { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9)).foregroundStyle(Theme.warn).help("Will be converted when you build") }
            }
        }
        .contextMenu { menu(p) }
    }

    var icon: String {
        switch item.kind { case .video: "film"; case .audio: "waveform"; case .image: "photo"; case .subtitle: "captions.bubble"; case .document: "doc.richtext"; case .font: "textformat" }
    }

    var detail: String {
        var parts: [String] = []
        if let w = item.width, let h = item.height { parts.append("\(w)×\(h)") }
        if let v = item.videoCodec { parts.append(v) }
        if let a = item.audioCodec { parts.append(a + (item.audioChannels.map { $0 > 2 ? " \($0)ch" : "" } ?? "")) }
        if parts.isEmpty { parts.append(item.kind.rawValue) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder func menu(_ p: StudioProject) -> some View {
        switch item.kind {
        case .video:
            SwiftUI.Button("Make a Title from This") { store.update { $0.titles.append(StudioTitle(name: item.displayName, videoID: item.id)) } }
            SwiftUI.Button("Use as Menu Background (selected screen)") { store.updateScreen(store.selectedScreenID) { $0.backgroundMediaID = item.id } }
        case .audio:
            if let f = p.features.first {
                SwiftUI.Button("Add as Audio Track to \(f.name)") { addTrack(to: f.id, audio: true) }
                SwiftUI.Button("Add as Commentary to \(f.name)") { addTrack(to: f.id, audio: true); setRole("commentary") }
            }
            SwiftUI.Button("Use as Menu Music (selected screen)") { store.updateScreen(store.selectedScreenID) { $0.musicID = item.id } }
        case .subtitle:
            if let f = p.features.first { SwiftUI.Button("Add as Subtitles to \(f.name)") { addTrack(to: f.id, audio: false) } }
        case .image:
            SwiftUI.Button("Use as Poster") { store.update { $0.posterMediaID = item.id } }
            SwiftUI.Button("Use as Menu Background (selected screen)") { store.updateScreen(store.selectedScreenID) { $0.backgroundMediaID = item.id } }
        default: EmptyView()
        }
        Menu("Language") {
            ForEach(["en", "nl", "fr", "de", "es", "it"], id: \.self) { l in
                SwiftUI.Button(l) { store.update { p in if let i = p.media.firstIndex(where: { $0.id == item.id }) { p.media[i].language = l } } }
            }
        }
        Divider()
        SwiftUI.Button("Remove from Edition", role: .destructive) {
            store.update { p in
                p.media.removeAll { $0.id == item.id }
                for i in p.titles.indices {
                    if p.titles[i].videoID == item.id { p.titles[i].videoID = nil }
                    p.titles[i].audioIDs.removeAll { $0 == item.id }; p.titles[i].subtitleIDs.removeAll { $0 == item.id }
                }
                for i in p.screens.indices {
                    if p.screens[i].backgroundMediaID == item.id { p.screens[i].backgroundMediaID = nil }
                    if p.screens[i].musicID == item.id { p.screens[i].musicID = nil }
                }
                for i in p.galleries.indices { p.galleries[i].imageIDs.removeAll { $0 == item.id } }
                if p.posterMediaID == item.id { p.posterMediaID = nil }
            }
        }
    }

    func addTrack(to title: UUID, audio: Bool) {
        store.update { p in
            guard let i = p.titles.firstIndex(where: { $0.id == title }) else { return }
            if audio { if !p.titles[i].audioIDs.contains(item.id) { p.titles[i].audioIDs.append(item.id) } }
            else if !p.titles[i].subtitleIDs.contains(item.id) { p.titles[i].subtitleIDs.append(item.id) }
        }
        store.ensureDefaultMenus()
    }

    func setRole(_ r: String) {
        store.update { p in if let i = p.media.firstIndex(where: { $0.id == item.id }) { p.media[i].role = r; p.media[i].label = "Director's commentary" } }
    }
}

// MARK: - Title

struct TitleDetail: View {
    @EnvironmentObject var store: ProjectStore
    let titleID: UUID

    var body: some View {
        if let p = store.project, let t = p.titleItem(titleID) {
            PanelHeader(title: t.name, detail: "· \(t.role.rawValue)")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let v = p.mediaItem(t.videoID), let img = store.thumbnails[v.id] {
                        Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow { label("Name"); TextField("", text: bind(\.name)) }
                        GridRow { label("Role")
                            Picker("", selection: bind(\.role)) {
                                Text("Feature").tag(Title.Role.feature); Text("Episode").tag(Title.Role.episode); Text("Extra").tag(Title.Role.extra)
                                Text("Trailer").tag(Title.Role.trailer); Text("Studio ident").tag(Title.Role.ident)
                            }.labelsHidden()
                        }
                        if t.role == .extra {
                            GridRow { label("Kind")
                                Picker("", selection: Binding(get: { t.extraType ?? "other" }, set: { v in mutate { $0.extraType = v } })) {
                                    ForEach(ExtraType.all, id: \.rawValue) { Text($0.displayName).tag($0.rawValue) }
                                }.labelsHidden()
                            }
                        }
                        GridRow { label("Video")
                            Picker("", selection: bind(\.videoID)) {
                                Text("None").tag(UUID?.none)
                                ForEach(p.media.filter { $0.kind == .video }) { Text($0.displayName).tag(Optional($0.id)) }
                            }.labelsHidden()
                        }
                        if t.role != .feature && !p.features.isEmpty {
                            GridRow { label("Version of")
                                Picker("", selection: bind(\.versionOf)) {
                                    Text("Not a version").tag(UUID?.none)
                                    ForEach(p.features) { Text($0.name).tag(Optional($0.id)) }
                                }.labelsHidden()
                            }
                        }
                    }
                    trackList("Audio tracks", ids: t.audioIDs, kind: .audio, keyPath: \.audioIDs, p)
                    trackList("Subtitles", ids: t.subtitleIDs, kind: .subtitle, keyPath: \.subtitleIDs, p)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack { SectionLabel("Chapters · \(t.chapters.count)"); Spacer()
                            SwiftUI.Button { mutate { $0.chapters.append(StudioChapter(start: ($0.chapters.map(\.start).max() ?? -60) + 60, name: "Chapter \($0.chapters.count + 1)")) } } label: { Image(systemName: "plus") }.buttonStyle(.borderless)
                        }
                        ForEach(Array(t.chapters.sorted { $0.start < $1.start }.enumerated()), id: \.element.id) { i, ch in
                            HStack(spacing: 6) {
                                Text("\(i + 1)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.text3).frame(width: 18)
                                TextField("m:ss", text: Binding(get: { formatTime(ch.start) }, set: { s in
                                    let parts = s.split(separator: ":").compactMap { Double($0) }
                                    let v = parts.count == 2 ? parts[0] * 60 + parts[1] : parts.first ?? ch.start
                                    mutate { t in if let j = t.chapters.firstIndex(where: { $0.id == ch.id }) { t.chapters[j].start = v } }
                                })).frame(width: 52).font(.system(size: 12).monospacedDigit())
                                TextField("Name", text: Binding(get: { ch.name }, set: { v in mutate { t in if let j = t.chapters.firstIndex(where: { $0.id == ch.id }) { t.chapters[j].name = v } } }))
                                SwiftUI.Button { mutate { $0.chapters.removeAll { $0.id == ch.id } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            }
                        }
                        if !t.chapters.isEmpty {
                            SwiftUI.Button("Make a Scene Selection Menu") { makeScenesMenu(t) }.controlSize(.small)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel("Synopsis")
                        TextEditor(text: bind(\.synopsis)).font(.system(size: 12)).frame(height: 70).scrollContentBackground(.hidden).background(Theme.field)
                    }
                }
                .padding(14)
            }
        }
    }

    func label(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Theme.text2) }

    func mutate(_ f: (inout StudioTitle) -> Void) {
        store.update(coalesce: "title-\(titleID)") { p in if let i = p.titles.firstIndex(where: { $0.id == titleID }) { f(&p.titles[i]) } }
    }

    func bind<V>(_ kp: WritableKeyPath<StudioTitle, V>) -> Binding<V> {
        Binding(get: { store.project!.titleItem(titleID)![keyPath: kp] }, set: { v in mutate { $0[keyPath: kp] = v } })
    }

    @ViewBuilder func trackList(_ title: String, ids: [UUID], kind: MediaKind, keyPath: WritableKeyPath<StudioTitle, [UUID]>, _ p: StudioProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel("\(title) · \(ids.count)"); Spacer()
                Menu {
                    ForEach(p.media.filter { $0.kind == kind && !ids.contains($0.id) }) { m in
                        SwiftUI.Button(m.displayName) { mutate { $0[keyPath: keyPath].append(m.id) }; store.ensureDefaultMenus() }
                    }
                } label: { Image(systemName: "plus") }.menuStyle(.borderlessButton).frame(width: 30)
            }
            ForEach(ids, id: \.self) { id in
                HStack {
                    Text(p.mediaItem(id)?.displayName ?? "Missing").font(.system(size: 12))
                    if let l = p.mediaItem(id)?.language { Pill(text: l.uppercased()) }
                    if let r = p.mediaItem(id)?.role { Pill(text: r, color: Theme.titleEdge) }
                    Spacer()
                    SwiftUI.Button { mutate { $0[keyPath: keyPath].removeAll { $0 == id } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                }
            }
            if ids.isEmpty { Text(kind == .audio ? "The video's own sound is used." : "None").font(.system(size: 11)).foregroundStyle(Theme.text3) }
        }
    }

    func makeScenesMenu(_ t: StudioTitle) {
        guard let home = store.project?.homeScreenID, let main = store.project?.screen(home) else { return }
        let chapters = t.chapters.sorted { $0.start < $1.start }
        let pages = stride(from: 0, to: chapters.count, by: 6).map { Array(chapters[$0..<min($0 + 6, chapters.count)]) }
        var firstPage: UUID?
        var previous: UUID?
        for (pi, page) in pages.enumerated() {
            let start = pi * 6 + 1
            let id = store.addScreen(name: "Scenes \(start)–\(start + page.count - 1)", template: main.template.kind)
            store.updateScreen(id) { s in s.template = main.template; s.template.titleSize = 80; s.titleText = "Scenes"; s.subtitleText = ""; s.buttonStyle = main.buttonStyle; s.template.layout = .grid }
            for (ci, ch) in page.enumerated() { store.addButton(to: id, label: "\(start + ci) · \(ch.name)", action: .play(t.id, chapter: chapters.firstIndex(of: ch) ?? 0)) }
            store.arrangeButtons(id, layout: .grid)
            if let prev = previous {
                store.addButton(to: prev, label: "Next", action: .goto(id))
                store.addButton(to: id, label: "Previous", action: .back)
            }
            store.addButton(to: id, label: "Back to menu", action: .goto(home))
            store.updateScreen(id) { s in
                let n = s.buttons.count
                for i in s.buttons.indices where s.buttons[i].label == "Next" || s.buttons[i].label == "Previous" || s.buttons[i].label == "Back to menu" {
                    s.buttons[i].h = 64; s.buttons[i].w = 340; s.buttons[i].y = 860
                    s.buttons[i].x = s.buttons[i].label == "Back to menu" ? 200 : (s.buttons[i].label == "Next" ? 1380 : 790)
                }
                _ = n
            }
            store.autoFocus(id)
            if firstPage == nil { firstPage = id }
            previous = id
        }
        if let prev = previous, pages.count > 1 { store.autoFocus(prev) }
        if let first = firstPage, !main.buttons.contains(where: { $0.label == "Scenes" }) {
            store.addButton(to: home, label: "Scenes", action: .goto(first))
            store.arrangeButtons(home, layout: main.template.layout); store.autoFocus(home)
        }
        store.selectedScreenID = firstPage
        store.sidebar = firstPage.map { SidebarItem.screen($0) }
    }
}

// MARK: - Group, gallery, document, edition, checks

struct GroupDetail: View {
    @EnvironmentObject var store: ProjectStore
    let groupID: UUID
    var body: some View {
        if let p = store.project, let g = p.group(groupID) {
            PanelHeader(title: g.name, detail: "· group")
            Form {
                TextField("Name", text: Binding(get: { g.name }, set: { v in mutate { $0.name = v } }))
                Toggle("Offer “Play all”", isOn: Binding(get: { g.playAll }, set: { v in mutate { $0.playAll = v } }))
                Section("Items, in order") {
                    List {
                        ForEach(g.items, id: \.self) { r in Text(p.displayName(of: r)) }
                            .onMove { from, to in mutate { $0.items.move(fromOffsets: from, toOffset: to) } }
                            .onDelete { idx in mutate { $0.items.remove(atOffsets: idx) } }
                    }
                    .frame(minHeight: 160)
                    Menu("Add") {
                        ForEach(p.titles.filter { !g.items.contains(.title($0.id)) }) { t in SwiftUI.Button(t.name) { mutate { $0.items.append(.title(t.id)) } } }
                        Divider()
                        ForEach(p.galleries) { gal in SwiftUI.Button(gal.name) { mutate { $0.items.append(.gallery(gal.id)) } } }
                        ForEach(p.documents) { d in SwiftUI.Button(d.displayName) { mutate { $0.items.append(.document(d.id)) } } }
                    }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
        }
    }
    func mutate(_ f: (inout StudioGroup) -> Void) { store.update(coalesce: "group-\(groupID)") { p in if let i = p.groups.firstIndex(where: { $0.id == groupID }) { f(&p.groups[i]) } } }
}

struct GalleryDetail: View {
    @EnvironmentObject var store: ProjectStore
    let galleryID: UUID
    var body: some View {
        if let p = store.project, let g = p.gallery(galleryID) {
            PanelHeader(title: g.name, detail: "· \(g.imageIDs.count) images") {
                Menu { ForEach(p.media.filter { $0.kind == .image && !g.imageIDs.contains($0.id) }) { m in SwiftUI.Button(m.displayName) { mutate { $0.imageIDs.append(m.id) } } } } label: {
                    Image(systemName: "plus")
                }.menuStyle(.borderlessButton).frame(width: 30)
            }
            Form {
                TextField("Name", text: Binding(get: { g.name }, set: { v in mutate { $0.name = v } }))
                Picker("Music", selection: Binding(get: { g.musicID }, set: { v in mutate { $0.musicID = v } })) {
                    Text("None").tag(UUID?.none)
                    ForEach(p.media.filter { $0.kind == .audio }) { Text($0.displayName).tag(Optional($0.id)) }
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).frame(height: 120)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    ForEach(g.imageIDs, id: \.self) { id in
                        ZStack { Theme.field; if let img = store.thumbnails[id] { Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill) } }
                            .aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 4))
                            .contextMenu { SwiftUI.Button("Remove") { mutate { $0.imageIDs.removeAll { $0 == id } } } }
                    }
                }.padding(12)
            }
        }
    }
    func mutate(_ f: (inout StudioGallery) -> Void) { store.update(coalesce: "gallery-\(galleryID)") { p in if let i = p.galleries.firstIndex(where: { $0.id == galleryID }) { f(&p.galleries[i]) } } }
}

struct DocumentDetail: View {
    @EnvironmentObject var store: ProjectStore
    let mediaID: UUID
    var body: some View {
        if let p = store.project, let d = p.mediaItem(mediaID) {
            PanelHeader(title: d.displayName, detail: "· PDF")
            VStack(alignment: .leading, spacing: 12) {
                if let img = store.thumbnails[d.id] { Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fit).frame(maxHeight: 260).shadow(radius: 8) }
                TextField("Name shown in menus", text: Binding(get: { d.label ?? d.displayName }, set: { v in
                    store.update(coalesce: "doc") { p in if let i = p.media.firstIndex(where: { $0.id == mediaID }) { p.media[i].label = v } }
                }))
                Text("Add it to an extras group to show it in a menu.").font(.system(size: 11)).foregroundStyle(Theme.text3)
                Spacer()
            }.padding(14)
        }
    }
}

struct EditionOverview: View {
    @EnvironmentObject var store: ProjectStore
    var body: some View {
        let p = store.project ?? StudioProject(title: "")
        PanelHeader(title: "Edition")
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).fill(Theme.field)
                        if let id = p.posterMediaID, let img = store.thumbnails[id] { Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill) }
                        else if let s = p.screen(p.homeScreenID) { ScreenThumbnail(screen: s).aspectRatio(contentMode: .fill) }
                    }
                    .frame(width: 110, height: 165).clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(p.title).font(.system(size: 17, weight: .semibold))
                        Text("\(p.features.count) feature\(p.features.count == 1 ? "" : "s") · \(p.extras.count) extras · \(p.screens.count) menus").font(.system(size: 12)).foregroundStyle(Theme.text2)
                        Text("\(p.media.count) media files · \(ByteCountFormatter.string(fromByteCount: Int64(p.media.reduce(0) { $0 + $1.byteSize }), countStyle: .file))")
                            .font(.system(size: 12)).foregroundStyle(Theme.text3)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Getting started")
                    step(done: !p.features.isEmpty, "Import your film", "Drop it anywhere in the window. The first video becomes the feature.")
                    step(done: !p.extras.isEmpty, "Import extras", "Every other video becomes an extra; menus are made for you.")
                    step(done: p.screens.contains { $0.buttons.count > 1 }, "Design the menus", "Pick a template, drag buttons in the viewer, set the motion timing.")
                    step(done: !store.issues.contains { $0.severity == .error }, "Simulate", "Try every button with the remote before you build.")
                    step(done: false, "Build the .oep", "One file with the film, extras and menus. ⌘E")
                }
                SwiftUI.Button("Make Missing Menus") { store.ensureDefaultMenus() }.controlSize(.small)
            }
            .padding(14)
        }
    }
    func step(done: Bool, _ t: String, _ d: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Theme.good : Theme.text3)
            VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 12.5, weight: .medium)); Text(d).font(.system(size: 11)).foregroundStyle(Theme.text3) }
        }
    }
}

struct ChecksList: View {
    @EnvironmentObject var store: ProjectStore
    var body: some View {
        PanelHeader(title: "Checks", detail: "· OEP \(OEP.version)")
        if store.issues.isEmpty {
            VStack(spacing: 8) { Spacer(); Image(systemName: "checkmark.seal.fill").font(.system(size: 30)).foregroundStyle(Theme.good); Text("Everything conforms.").foregroundStyle(Theme.text2); Spacer() }.frame(maxWidth: .infinity)
        } else {
            List(store.issues.sorted { $0.severity > $1.severity }) { i in IssueRow(issue: i) }
                .scrollContentBackground(.hidden)
        }
    }
}

struct IssueRow: View {
    @EnvironmentObject var store: ProjectStore
    let issue: Issue
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : issue.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(issue.severity == .error ? Theme.bad : issue.severity == .warning ? Theme.warn : Theme.text3)
            Text(issue.message).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
        .onTapGesture { reveal() }
    }
    func reveal() {
        guard let p = store.project else { return }
        switch issue.location {
        case .screen(let key):
            if let s = p.screens.first(where: { PackageComposer.screenKey($0.id) == key }) { store.mode = .edit; store.selectedScreenID = s.id; store.selectedButtonID = nil }
        case .button(let sk, let bk):
            if let s = p.screens.first(where: { PackageComposer.screenKey($0.id) == sk }) {
                store.mode = .edit; store.selectedScreenID = s.id
                store.selectedButtonID = s.buttons.first { PackageComposer.buttonKey($0.id) == bk }?.id
            }
        case .title(let key):
            if let t = p.titles.first(where: { PackageComposer.titleKey($0.id) == key }) { store.mode = .edit; store.sidebar = .title(t.id) }
        default: break
        }
    }
}
