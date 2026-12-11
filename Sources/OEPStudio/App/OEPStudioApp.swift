import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OEPKit

@main
struct OEPStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ProjectStore()

    init() { SelfTest.runIfRequested() }

    var body: some Scene {
        WindowGroup("OEP Studio", id: "studio") {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1280, minHeight: 800)
                .onAppear { appDelegate.store = store }
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { StudioCommands(store: store) }

        WindowGroup("Package Player", id: "player", for: URL.self) { $url in
            if let url { PackagePlayerWindow(url: url).preferredColorScheme(.dark) }
        }
        .defaultSize(width: 1280, height: 800)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: ProjectStore?
    var pendingOpen: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.pathExtension == ProjectStore.projectExtension {
                Task { @MainActor in self.store?.open(url) }
            } else if url.pathExtension == OEP.fileExtension {
                Task { @MainActor in PlayerWindowOpener.shared.open?(url) }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { store?.saveNow() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Lets AppKit callbacks open a SwiftUI player window.
@MainActor
final class PlayerWindowOpener {
    static let shared = PlayerWindowOpener()
    var open: ((URL) -> Void)?
}

struct StudioCommands: Commands {
    @ObservedObject var store: ProjectStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Edition…") { Panels.newProject(store) }.keyboardShortcut("n")
            Button("Open Edition…") { Panels.openProject(store) }.keyboardShortcut("o")
            Button("Open Package to Play…") { Panels.openPackage() }.keyboardShortcut("o", modifiers: [.command, .shift])
            Divider()
            Button("Close Edition") { store.close() }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(store.project == nil)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { store.undo() }.keyboardShortcut("z").disabled(!store.canUndo)
            Button("Redo") { store.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!store.canRedo)
        }
        CommandGroup(after: .importExport) {
            Button("Import Media…") { Panels.importMedia(store) }.keyboardShortcut("i").disabled(store.project == nil)
            Button("Build Package…") { store.showBuild = true }.keyboardShortcut("e").disabled(store.project == nil)
        }
        CommandMenu("Menu") {
            Button("New Screen") { store.addScreen(name: "New screen", template: store.selectedScreen?.template.kind ?? .dusk) }
                .keyboardShortcut("n", modifiers: [.command, .option]).disabled(store.project == nil)
            Button("New Button") { store.addButton(to: store.selectedScreenID, label: "New button", action: .none) }
                .keyboardShortcut("b", modifiers: [.command, .option]).disabled(store.selectedScreen == nil)
            Divider()
            Button("Arrange Buttons") { store.arrangeButtons(store.selectedScreenID, layout: store.selectedScreen?.template.layout ?? .column) }
                .disabled(store.selectedScreen == nil)
            Button("Set Remote Focus Automatically") { store.autoFocus(store.selectedScreenID) }
                .keyboardShortcut("f", modifiers: [.command, .option]).disabled(store.selectedScreen == nil)
            Divider()
            Button(store.isPlayingPreview ? "Pause Preview" : "Play Preview") { store.togglePreview() }
                .keyboardShortcut("p", modifiers: [.command, .option]).disabled(store.project == nil)
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(WorkspaceMode.allCases.enumerated()), id: \.element) { i, m in
                Button(m.rawValue) { store.mode = m }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
            Divider()
        }
    }
}

@MainActor
enum Panels {
    static func newProject(_ store: ProjectStore) {
        let panel = NSSavePanel()
        panel.title = "New Edition"
        panel.message = "Choose where to keep the edition. Media you import is copied into it."
        panel.nameFieldStringValue = "Untitled.\(ProjectStore.projectExtension)"
        panel.allowedContentTypes = [UTType(filenameExtension: ProjectStore.projectExtension) ?? .folder]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let title = url.deletingPathExtension().lastPathComponent
        store.newProject(title: title, at: url)
    }

    static func openProject(_ store: ProjectStore) {
        let panel = NSOpenPanel()
        panel.title = "Open Edition"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: ProjectStore.projectExtension) ?? .folder, .folder]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.open(url)
    }

    static func openPackage() {
        let panel = NSOpenPanel()
        panel.title = "Open Package to Play"
        panel.allowedContentTypes = [UTType(filenameExtension: OEP.fileExtension) ?? .zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        PlayerWindowOpener.shared.open?(url)
    }

    static func importMedia(_ store: ProjectStore) {
        let panel = NSOpenPanel()
        panel.title = "Import Media"
        panel.message = "Video, audio, stills, subtitles (SRT, WebVTT) and PDFs"
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.movie, .audio, .image, .pdf, UTType(filenameExtension: "srt") ?? .text,
                                     UTType(filenameExtension: "vtt") ?? .text, .font]
        guard panel.runModal() == .OK else { return }
        store.importMedia(panel.urls)
    }
}
