import SwiftUI
import OEPKit

struct SidebarView: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        let p = store.project ?? StudioProject(title: "")
        List(selection: $store.sidebar) {
            HStack(spacing: 8) {
                Image(systemName: "film.stack").foregroundStyle(Theme.selection)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title).font(.system(size: 13, weight: .semibold))
                    Text("Edition · \(p.kind.rawValue)\(p.year.map { " · \($0)" } ?? "")").font(.system(size: 11)).foregroundStyle(Theme.text3)
                }
            }
            .tag(SidebarItem.edition)
            .padding(.vertical, 2)

            Section("Features") {
                ForEach(p.titles.filter { $0.role == .feature }) { t in titleRow(t, p) }
                if p.features.isEmpty { hint("Import a film to start") }
            }
            if !p.seasons.isEmpty || p.kind == .series {
                Section("Episodes") {
                    ForEach(p.titles.filter { $0.role == .episode }) { t in titleRow(t, p) }
                }
            }
            Section("Extras") {
                ForEach(p.titles.filter { $0.role == .extra || $0.role == .trailer || $0.role == .ident }) { t in titleRow(t, p) }
                ForEach(p.groups) { g in
                    Label { HStack { Text(g.name); Spacer(); count(g.items.count) } } icon: { Image(systemName: "square.stack") }
                        .tag(SidebarItem.group(g.id))
                        .contextMenu { SwiftUI.Button("Delete Group", role: .destructive) { store.update { $0.groups.removeAll { $0.id == g.id } } } }
                }
                ForEach(p.galleries) { g in
                    Label { HStack { Text(g.name); Spacer(); count(g.imageIDs.count) } } icon: { Image(systemName: "photo.on.rectangle") }
                        .tag(SidebarItem.gallery(g.id))
                        .contextMenu { SwiftUI.Button("Delete Gallery", role: .destructive) { store.update { $0.galleries.removeAll { $0.id == g.id } } } }
                }
                ForEach(p.documents) { d in
                    Label(d.displayName, systemImage: "doc.richtext").tag(SidebarItem.document(d.id))
                }
                Menu {
                    SwiftUI.Button("New Extras Group") {
                        let g = StudioGroup(name: "Behind the scenes", items: p.extras.map { .title($0.id) })
                        store.update { $0.groups.append(g) }; store.sidebar = .group(g.id)
                    }
                    SwiftUI.Button("New Gallery from Imported Stills") {
                        let g = StudioGallery(name: "Stills gallery", imageIDs: p.media.filter { $0.kind == .image && $0.id != p.posterMediaID }.map(\.id))
                        store.update { $0.galleries.append(g) }; store.sidebar = .gallery(g.id)
                    }
                } label: { Label("Add…", systemImage: "plus") }
                .menuStyle(.borderlessButton).foregroundStyle(Theme.text2)
            }
            Section("Menus") {
                ForEach(p.screens) { s in
                    HStack {
                        Label(s.name, systemImage: s.id == p.popupScreenID ? "rectangle.bottomhalf.inset.filled" : "rectangle.on.rectangle")
                        Spacer()
                        if s.id == p.homeScreenID { Pill(text: "HOME", color: Theme.selection) }
                        let n = store.issues(forScreen: s.id).filter { $0.severity >= .warning }.count
                        if n > 0 { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(Theme.warn) }
                    }
                    .tag(SidebarItem.screen(s.id))
                    .contextMenu {
                        SwiftUI.Button("Set as Home Screen") { store.update { $0.homeScreenID = s.id } }
                        SwiftUI.Button(p.popupScreenID == s.id ? "Stop Using as Pop-up Menu" : "Use as Pop-up Menu") {
                            store.update { $0.popupScreenID = $0.popupScreenID == s.id ? nil : s.id }
                        }
                        SwiftUI.Button("Duplicate") {
                            var copy = s; copy.id = UUID(); copy.name += " copy"
                            var map: [UUID: UUID] = [:]
                            for i in copy.buttons.indices { let n = UUID(); map[copy.buttons[i].id] = n; copy.buttons[i].id = n }
                            for i in copy.buttons.indices {
                                for d in Direction.allCases { copy.buttons[i].setLink(d, copy.buttons[i].link(d).flatMap { map[$0] }) }
                            }
                            copy.defaultFocusID = copy.defaultFocusID.flatMap { map[$0] }
                            store.update { $0.screens.append(copy) }
                        }
                        Divider()
                        SwiftUI.Button("Delete Screen", role: .destructive) { store.deleteScreen(s.id) }
                    }
                }
            }
            Section("Library") {
                Label { HStack { Text("All media"); Spacer(); count(p.media.count) } } icon: { Image(systemName: "photo.stack") }.tag(SidebarItem.media(nil))
                Label { HStack { Text("Checks"); Spacer(); checksBadge } } icon: { Image(systemName: "checkmark.seal") }.tag(SidebarItem.checks)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Theme.sidebar)
        .onChange(of: store.sidebar) { _, new in
            if case .screen(let id) = new { store.selectedScreenID = id; store.selectedButtonID = nil }
        }
    }

    @ViewBuilder func titleRow(_ t: StudioTitle, _ p: StudioProject) -> some View {
        HStack {
            Label(t.name, systemImage: t.role == .feature ? "film" : t.role == .ident ? "sparkles.tv" : "play.rectangle")
            Spacer()
            if t.videoID == nil { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(Theme.warn) }
            else if let d = p.mediaItem(t.videoID)?.duration { Text(formatTime(d)).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.text3) }
        }
        .tag(SidebarItem.title(t.id))
        .contextMenu {
            Picker("Role", selection: Binding(get: { t.role }, set: { r in store.update { p in if let i = p.titles.firstIndex(where: { $0.id == t.id }) { p.titles[i].role = r } } })) {
                Text("Feature").tag(Title.Role.feature); Text("Episode").tag(Title.Role.episode); Text("Extra").tag(Title.Role.extra)
                Text("Trailer").tag(Title.Role.trailer); Text("Studio ident").tag(Title.Role.ident)
            }
            SwiftUI.Button(p.firstPlayTitleID == t.id ? "Don't Play at Start-up" : "Play at Start-up (First Play)") {
                store.update { $0.firstPlayTitleID = $0.firstPlayTitleID == t.id ? nil : t.id }
            }
            Divider()
            SwiftUI.Button("Delete Title", role: .destructive) {
                store.update { p in
                    p.titles.removeAll { $0.id == t.id }
                    for i in p.groups.indices { p.groups[i].items.removeAll { $0 == .title(t.id) } }
                }
            }
        }
    }

    func count(_ n: Int) -> some View { Text("\(n)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.text3) }
    func hint(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(Theme.text3) }

    var checksBadge: some View {
        let e = store.issues.filter { $0.severity == .error }.count
        let w = store.issues.filter { $0.severity == .warning }.count
        return Text(e > 0 ? "\(e)" : w > 0 ? "\(w)" : "✓").font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(e > 0 ? Theme.bad : w > 0 ? Theme.warn : Theme.good)
    }
}
