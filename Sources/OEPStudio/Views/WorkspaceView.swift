import SwiftUI
import OEPKit

struct WorkspaceView: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        Group {
            switch store.mode {
            case .edit:
                VSplitView {
                    HSplitView {
                        SidebarView().frame(minWidth: 200, idealWidth: 232, maxWidth: 320)
                        BrowserView().frame(minWidth: 240, idealWidth: 320, maxWidth: 520)
                        ViewerView().frame(minWidth: 480, maxWidth: .infinity)
                        InspectorView().frame(minWidth: 280, idealWidth: 318, maxWidth: 400)
                    }
                    .frame(minHeight: 420, idealHeight: 560)
                    MotionTimelineView().frame(minHeight: 190, idealHeight: 250, maxHeight: 420)
                }
            case .map:
                HSplitView {
                    NavigationMapView().frame(minWidth: 600, maxWidth: .infinity)
                    InspectorView().frame(minWidth: 280, idealWidth: 318, maxWidth: 400)
                }
            case .templates:
                TemplatesView()
            case .simulate:
                SimulatorView()
            }
        }
        .background(Theme.window)
        .toolbar { toolbarContent }
        .navigationTitle(store.project?.title ?? "OEP Studio")
        .sheet(isPresented: $store.showBuild) { BuildSheet().environmentObject(store) }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            Task {
                var urls: [URL] = []
                for p in providers {
                    let item = try? await p.loadItem(forTypeIdentifier: "public.file-url")
                    if let d = item as? Data, let url = URL(dataRepresentation: d, relativeTo: nil) { urls.append(url) }
                    else if let url = item as? URL { urls.append(url) }
                }
                await MainActor.run { store.importMedia(urls) }
            }
            return true
        }
    }

    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            SwiftUI.Button { Panels.importMedia(store) } label: { Label("Import", systemImage: "square.and.arrow.down") }
                .help("Import video, audio, stills, subtitles and PDFs (⌘I)")
            SwiftUI.Button { store.addScreen(name: "New screen", template: store.selectedScreen?.template.kind ?? .dusk); store.mode = .edit } label: {
                Label("New Screen", systemImage: "rectangle.badge.plus")
            }
            .help("Add a menu screen")
        }
        ToolbarItem(placement: .principal) {
            Picker("Mode", selection: $store.mode) {
                ForEach(WorkspaceMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 330)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let busy = store.busyMessage {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(busy).font(.system(size: 11)).foregroundStyle(Theme.text2) }
            }
            let errors = store.issues.filter { $0.severity == .error }.count
            let warnings = store.issues.filter { $0.severity == .warning }.count
            SwiftUI.Button { store.mode = .map } label: {
                Label(errors > 0 ? "\(errors) error\(errors == 1 ? "" : "s")" : warnings > 0 ? "\(warnings) warning\(warnings == 1 ? "" : "s")" : "All checks pass",
                      systemImage: errors > 0 ? "xmark.octagon" : warnings > 0 ? "exclamationmark.triangle" : "checkmark.seal")
                    .foregroundStyle(errors > 0 ? Theme.bad : warnings > 0 ? Theme.warn : Theme.good)
            }
            .labelStyle(.titleAndIcon)
            .help("Live validation against OEP \(OEP.version)")
            SwiftUI.Button { store.showBuild = true } label: { Label("Build .oep", systemImage: "shippingbox") }
                .help("Validate, render menus and write the package (⌘E)")
        }
    }
}
