import SwiftUI
import OEPKit

struct RootView: View {
    @EnvironmentObject var store: ProjectStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if store.project != nil {
                WorkspaceView()
            } else {
                WelcomeView()
            }
        }
        .background(Theme.window)
        .onAppear {
            PlayerWindowOpener.shared.open = { url in openWindow(id: "player", value: url) }
            // `--open <edition> [--mode Map]` (used for screenshots in CI)
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--open"), args.count > i + 1 {
                store.open(URL(fileURLWithPath: args[i + 1]))
                if let m = args.firstIndex(of: "--mode"), args.count > m + 1, let mode = WorkspaceMode(rawValue: args[m + 1]) { store.mode = mode }
                if args.contains("--select-button"), let s = store.selectedScreen { store.selectedButtonID = s.buttons.first?.id }
                return
            }
            if store.project == nil, let last = store.recentProjects.first, UserDefaults.standard.bool(forKey: "reopenLast") {
                store.open(last)
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            SwiftUI.Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}

struct WelcomeView: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [Color(hex: "#7A3B3F"), Color(hex: "#2A1A21")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 84, height: 84)
                    Image(systemName: "film.stack").font(.system(size: 36, weight: .medium)).foregroundStyle(Color(hex: "#F8E2D2"))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("OEP Studio").font(.system(size: 34, weight: .bold))
                    Text("Make Open Edition Packages: a film or series with its extras and menus, in one file that plays anywhere.")
                        .font(.system(size: 14)).foregroundStyle(Theme.text2).frame(maxWidth: 420, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 10) {
                    SwiftUI.Button { Panels.newProject(store) } label: { Label("New Edition…", systemImage: "plus") }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    SwiftUI.Button { Panels.openProject(store) } label: { Label("Open Edition…", systemImage: "folder") }
                        .controlSize(.large)
                    SwiftUI.Button { Panels.openPackage() } label: { Label("Play an .oep Package…", systemImage: "play.rectangle") }
                        .controlSize(.large)
                }
                Spacer()
                Text("OEP \(OEP.version) · open format, Apache-2.0").font(.system(size: 11)).foregroundStyle(Theme.text3)
            }
            .padding(48)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Recent editions").padding(.bottom, 10)
                if store.recentProjects.isEmpty {
                    Text("Editions you open appear here.").font(.system(size: 12)).foregroundStyle(Theme.text3)
                }
                ForEach(store.recentProjects, id: \.self) { url in
                    SwiftUI.Button { store.open(url) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "film").foregroundStyle(Theme.selection)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 13, weight: .semibold))
                                Text(url.deletingLastPathComponent().path).font(.system(size: 11)).foregroundStyle(Theme.text3).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8).padding(.horizontal, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.panel))
                    .padding(.bottom, 6)
                }
                Spacer()
            }
            .padding(32)
            .frame(width: 380)
            .background(Theme.sidebar)
        }
    }
}
