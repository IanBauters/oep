import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OEPKit

struct BuildSheet: View {
    @EnvironmentObject var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var building = false
    @State private var step = ""
    @State private var fraction = 0.0
    @State private var result: URL?
    @State private var failure: String?
    @State private var task: Task<Void, Never>?
    @State private var work: Task<Manifest, Error>?

    var body: some View {
        let p = store.project ?? StudioProject(title: "")
        let composed = PackageComposer.compose(p, renderedMenus: [:])
        let errors = store.issues.filter { $0.severity == .error }
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Build Open Edition Package").font(.system(size: 16, weight: .semibold))
                    Text("Checks the edition against OEP \(OEP.version), renders menus, converts media, then writes one .oep file").font(.system(size: 12)).foregroundStyle(Theme.text3)
                }
                Spacer()
            }
            .padding(20)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                summary(p, composed).frame(width: 300).padding(20)
                Divider()
                options(p).frame(width: 330).padding(20)
                Divider()
                checks(composed).frame(minWidth: 380).padding(20)
            }
            Divider()
            HStack(spacing: 12) {
                if building {
                    ProgressView(value: fraction).frame(width: 220)
                    Text(step).font(.system(size: 12)).foregroundStyle(Theme.text2).lineLimit(1)
                } else if let result {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                    Text("Built \(result.lastPathComponent)").font(.system(size: 12))
                    SwiftUI.Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) }.controlSize(.small)
                    SwiftUI.Button("Play It") { openWindow(id: "player", value: result) }.controlSize(.small)
                } else if let failure {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.bad)
                    Text(failure).font(.system(size: 12)).lineLimit(2)
                } else {
                    Text(errors.isEmpty ? "Ready to build." : "Fix the errors on the right first.").font(.system(size: 12)).foregroundStyle(errors.isEmpty ? Theme.text2 : Theme.bad)
                }
                Spacer()
                SwiftUI.Button(building ? "Stop" : "Close") { if building { work?.cancel(); task?.cancel() } else { dismiss() } }.keyboardShortcut(.cancelAction)
                SwiftUI.Button("Simulate First") { dismiss(); store.mode = .simulate }.disabled(building)
                SwiftUI.Button("Build…") { chooseAndBuild() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(building || !errors.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 1080, height: 640)
        .background(Theme.panel)
    }

    func summary(_ p: StudioProject, _ c: PackageComposer.Result) -> some View {
        let bytes = c.usedMediaIDs.compactMap { p.mediaItem($0)?.byteSize }.reduce(0, +)
        let menuBytes = UInt64(p.screens.filter { $0.backgroundMediaID == nil }.reduce(0.0) { $0 + $1.totalLength } * 10_000_000 / 8)
        return VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Theme.field)
                if let id = p.posterMediaID, let img = store.thumbnails[id] { Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill) }
                else if let s = p.screen(p.homeScreenID) { ScreenThumbnail(screen: s).aspectRatio(contentMode: .fill) }
            }
            .frame(width: 150, height: 225).clipShape(RoundedRectangle(cornerRadius: 6)).shadow(radius: 12, y: 8)
            .frame(maxWidth: .infinity)
            VStack(spacing: 2) {
                Text("\(p.title).oep").font(.system(size: 15, weight: .semibold))
                Text("\(p.kind.rawValue.capitalized) · \(p.titles.count) titles · \(p.screens.count) menus").font(.system(size: 12)).foregroundStyle(Theme.text3)
            }.frame(maxWidth: .infinity)
            HStack {
                SectionLabel("Estimated size"); Spacer()
                Text(ByteCountFormatter.string(fromByteCount: Int64(bytes + menuBytes), countStyle: .file)).font(.system(size: 12, weight: .semibold))
            }
            Text(p.profile == .baseline ? "Plays on any OEP player: H.264, AAC, WebVTT, PNG and PDF." : "Needs a player that supports the Enhanced profile.")
                .font(.system(size: 12)).foregroundStyle(Theme.text2).padding(10).background(Theme.field, in: RoundedRectangle(cornerRadius: 7))
        }
    }

    func options(_ p: StudioProject) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionLabel("Profile")
            Picker("", selection: Binding(get: { p.profile }, set: { v in store.update { $0.profile = v } })) {
                Text("Baseline · up to 1080p SDR, plays everywhere").tag(Profile.baseline)
                Text("Enhanced · 4K, HDR, AV1, 360°, spatial audio").tag(Profile.enhanced)
            }.pickerStyle(.radioGroup).labelsHidden()
            SectionLabel("What happens")
            VStack(alignment: .leading, spacing: 8) {
                bullet("Menu loops are rendered from their templates at 1920 × 1080, H.264.")
                bullet("Media that doesn't fit the profile is converted (H.264/AAC, WebVTT, PNG).")
                bullet("Every asset gets a SHA-256 checksum in the manifest.")
                bullet("Entries are stored uncompressed and aligned to 4 KB, so players can stream straight from the file.")
                bullet("ZIP64 is used automatically above 4 GB.")
            }
        }
    }

    func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 6) { Text("•").foregroundStyle(Theme.text3); Text(s).font(.system(size: 12)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true) }
    }

    func checks(_ c: PackageComposer.Result) -> some View {
        let issues = store.issues.sorted { $0.severity > $1.severity }
        return VStack(alignment: .leading, spacing: 10) {
            HStack { SectionLabel("Conformance · OEP \(OEP.version)"); Spacer()
                let e = issues.filter { $0.severity == .error }.count, w = issues.filter { $0.severity == .warning }.count
                Text(e > 0 ? "\(e) errors" : w > 0 ? "\(w) warnings" : "all passed").font(.system(size: 12)).foregroundStyle(e > 0 ? Theme.bad : w > 0 ? Theme.warn : Theme.good)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if issues.isEmpty {
                        Label("Every title, screen and button checks out.", systemImage: "checkmark.circle").foregroundStyle(Theme.good).font(.system(size: 12))
                    }
                    ForEach(issues) { IssueRow(issue: $0) }
                }
            }
            Divider()
            SectionLabel("Package contents")
            VStack(alignment: .leading, spacing: 3) {
                let folders = Dictionary(grouping: c.manifest.assets.values, by: { $0.path.split(separator: "/").first.map(String.init) ?? "" })
                Text("\(store.project?.title ?? "").oep")
                Text("├─ mimetype").foregroundStyle(Theme.text2)
                Text("├─ manifest.json  \(c.manifest.titles.count) titles · \(c.manifest.assets.count) assets").foregroundStyle(Theme.text2)
                ForEach(folders.keys.sorted(), id: \.self) { f in
                    Text("├─ \(f)\(f.hasSuffix(".json") ? "" : "/")  \(folders[f]?.count ?? 0)").foregroundStyle(Theme.text2)
                }
            }
            .font(.system(size: 11.5, design: .monospaced))
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 7))
        }
    }

    func chooseAndBuild() {
        guard let p = store.project, let media = store.mediaFolder else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(p.title).oep"
        panel.allowedContentTypes = [UTType(filenameExtension: OEP.fileExtension) ?? .data]
        guard panel.runModal() == .OK, let out = panel.url else { return }
        store.saveNow()
        building = true; result = nil; failure = nil; fraction = 0; step = "Starting"
        let builder = PackageBuilder(project: p, mediaFolder: media, backgroundImages: [:])
        let job = Task.detached(priority: .userInitiated) {
            try await builder.build(to: out) { prog in
                Task { @MainActor in step = prog.step; fraction = prog.fraction }
            }
        }
        work = job
        task = Task {
            do {
                _ = try await job.value
                result = out
            } catch is CancellationError {
                failure = "Stopped."
            } catch {
                failure = error.localizedDescription
            }
            building = false
        }
    }
}
