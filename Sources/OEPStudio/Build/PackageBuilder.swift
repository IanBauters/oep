import Foundation
import CoreGraphics
import OEPKit

/// Builds a `.oep`: renders menu loops, converts media to the profile's formats, then writes
/// the package with checksums. Runs off the main thread; reports progress as it goes.
struct PackageBuilder {
    let project: StudioProject
    let mediaFolder: URL
    let backgroundImages: [UUID: CGImage]

    struct Progress: Sendable {
        var step: String
        var fraction: Double
    }

    func build(to output: URL, progress: @escaping @Sendable (Progress) -> Void) async throws -> Manifest {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("OEPBuild-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let composed = PackageComposer.compose(project, renderedMenus: [:])
        var files: [String: PackageWriter.Source] = [:]
        let plans = composed.sources.sorted { $0.key < $1.key }
        let steps = Double(plans.count + 1)

        for (n, (key, plan)) in plans.enumerated() {
            try Task.checkCancellation()
            let base = Double(n) / steps
            switch plan {
            case .renderedMenu(let screenID):
                guard let screen = project.screen(screenID) else { continue }
                let out = work.appendingPathComponent("\(key).mp4")
                try await LoopRenderer.render(screen: screen, backgroundImage: nil, to: out) { f in
                    progress(Progress(step: "Rendering menu “\(screen.name)”", fraction: base + f / steps))
                }
                files[key] = .file(out)

            case .media(let item, let convert):
                let src = mediaFolder.appendingPathComponent(item.fileName)
                guard convert else { files[key] = .file(src); continue }
                progress(Progress(step: "Converting \(item.displayName)", fraction: base))
                switch item.kind {
                case .video, .audio:
                    let out = work.appendingPathComponent("\(key).\(item.kind == .audio ? "m4a" : "mp4")")
                    try await MediaTools.convertToBaseline(src, kind: item.kind, to: out) { f in
                        progress(Progress(step: "Converting \(item.displayName)", fraction: base + f / steps))
                    }
                    files[key] = .file(out)
                case .subtitle:
                    let text = (try? String(contentsOf: src, encoding: .utf8)) ?? (try? String(contentsOf: src, encoding: .isoLatin1)) ?? ""
                    files[key] = .data(Data(MediaTools.srtToVTT(text).utf8))
                case .image:
                    guard let png = MediaTools.pngData(from: src) else { throw BuildError.cannotConvert(item.displayName) }
                    files[key] = .data(png)
                default:
                    files[key] = .file(src)
                }
            }
        }

        var manifest = composed.manifest
        // Fill in real durations of rendered menus.
        for s in project.screens where manifest.assets[PackageComposer.menuAssetKey(s.id)] != nil {
            manifest.assets[PackageComposer.menuAssetKey(s.id)]?.label = LocalizedText("\(s.name) menu background", lang: project.language)
        }

        let tmpOut = work.appendingPathComponent("package.oep")
        let writer = PackageWriter(manifest: manifest, navigation: composed.navigation, sources: files)
        let base = Double(plans.count) / steps
        let written = try writer.write(to: tmpOut) { p in
            progress(Progress(step: p.phase, fraction: base + p.fraction / steps))
        }
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: tmpOut, to: output)
        progress(Progress(step: "Done", fraction: 1))
        return written
    }

    enum BuildError: Error, LocalizedError {
        case cannotConvert(String)
        var errorDescription: String? {
            switch self { case .cannotConvert(let n): "\(n) could not be converted." }
        }
    }
}
