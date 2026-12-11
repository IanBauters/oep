import Foundation
import CoreGraphics
import OEPKit

/// `OEPStudio --selftest <folder>` makes a small demo edition (with rendered test videos as the
/// film and an extra), builds it to `<folder>/Demo.oep` and validates the result. Used in CI.
/// The demo edition stays in `<folder>/Demo.oepstudio`, so it can be opened with `--open`.
enum SelfTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--selftest") else { return }
        let folder = URL(fileURLWithPath: args.count > i + 1 ? args[i + 1] : FileManager.default.temporaryDirectory.appendingPathComponent("oep-selftest").path)
        let done = DispatchSemaphore(value: 0)
        final class Result: @unchecked Sendable { var code: Int32 = 0 }
        let result = Result()
        Task.detached {
            do { try await run(in: folder) } catch { print("✗ Self-test failed: \(error.localizedDescription)"); result.code = 1 }
            done.signal()
        }
        done.wait()
        exit(result.code)
    }

    static func run(in folder: URL) async throws {
        let fm = FileManager.default
        let projectURL = folder.appendingPathComponent("Demo.oepstudio")
        try? fm.removeItem(at: projectURL)
        let media = projectURL.appendingPathComponent("media")
        try fm.createDirectory(at: media, withIntermediateDirectories: true)

        // Two short test videos stand in for the film and an extra.
        var filmLook = MenuScreen(name: "film", titleText: "Sweet")
        filmLook.template = TemplateKind.splitScreen.defaults; filmLook.introLength = 1; filmLook.loopLength = 5
        var extraLook = MenuScreen(name: "extra", titleText: "Behind the scenes")
        extraLook.template = TemplateKind.archiveReel.defaults; extraLook.template.titleSize = 90; extraLook.introLength = 1; extraLook.loopLength = 3
        print("> Rendering test media")
        try await LoopRenderer.render(screen: filmLook, backgroundImage: nil, to: media.appendingPathComponent("Sweet.mp4"), width: 1280, height: 720) { _ in }
        try await LoopRenderer.render(screen: extraLook, backgroundImage: nil, to: media.appendingPathComponent("Behind the scenes.mp4"), width: 1280, height: 720) { _ in }

        var p = StudioProject(title: "Sweet")
        p.synopsis = "A short film about a kitchen, a market and too much sugar."
        var filmItem = MediaItem(fileName: "Sweet.mp4", originalName: "Sweet.mp4", kind: .video)
        await MediaTools.probe(media.appendingPathComponent("Sweet.mp4"), into: &filmItem)
        var extraItem = MediaItem(fileName: "Behind the scenes.mp4", originalName: "Behind the scenes.mp4", kind: .video)
        await MediaTools.probe(media.appendingPathComponent("Behind the scenes.mp4"), into: &extraItem)
        p.media = [filmItem, extraItem]

        var film = StudioTitle(name: "Sweet", role: .feature, extraType: nil, videoID: filmItem.id)
        film.chapters = [StudioChapter(start: 0, name: "Opening"), StudioChapter(start: 3, name: "The kitchen")]
        let extra = StudioTitle(name: "Behind the scenes", role: .extra, videoID: extraItem.id)
        p.titles = [film, extra]
        p.groups = [StudioGroup(name: "Extras", items: [.title(extra.id)])]

        var main = MenuScreen(name: "Main", titleText: "Sweet")
        main.template = TemplateKind.dusk.defaults; main.subtitleText = "A short film"; main.introLength = 2; main.loopLength = 6
        var extras = MenuScreen(name: "Extras", titleText: "Extras")
        extras.template = TemplateKind.dusk.defaults; extras.template.titleSize = 96; extras.introLength = 1; extras.loopLength = 4

        let bBack = MenuButton(label: "Back", spokenLabel: "Back to the main menu", x: 200, y: 600, w: 560, h: 72, action: .back)
        let bBts = MenuButton(label: "Behind the scenes", spokenLabel: "Play behind the scenes", x: 200, y: 514, w: 560, h: 72, action: .play(extra.id, chapter: nil))
        extras.buttons = [bBts, bBack]
        extras.buttons[0].down = bBack.id; extras.buttons[1].up = bBts.id
        extras.defaultFocusID = bBts.id

        var bPlay = MenuButton(label: "Play film", spokenLabel: "Play the film", x: 200, y: 500, w: 560, h: 72, action: .play(film.id, chapter: nil))
        var bResume = MenuButton(label: "Resume", spokenLabel: "Resume the film", x: 200, y: 586, w: 560, h: 72, action: .resume(film.id))
        bResume.visibility = .whenResumable
        var bScene = MenuButton(label: "The kitchen", spokenLabel: "Play from the kitchen scene", x: 200, y: 672, w: 560, h: 72, action: .play(film.id, chapter: 1))
        var bExtras = MenuButton(label: "Extras", spokenLabel: "Extras", x: 200, y: 758, w: 560, h: 72, action: .goto(extras.id))
        bPlay.down = bResume.id; bResume.up = bPlay.id; bResume.down = bScene.id; bScene.up = bResume.id; bScene.down = bExtras.id; bExtras.up = bScene.id
        bPlay.up = bExtras.id; bExtras.down = bPlay.id
        main.buttons = [bPlay, bResume, bScene, bExtras]
        main.defaultFocusID = bPlay.id
        p.screens = [main, extras]
        p.homeScreenID = main.id

        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(p).write(to: projectURL.appendingPathComponent("project.json"))

        let composed = PackageComposer.compose(p, renderedMenus: [:])
        let preIssues = Validator.validate(manifest: composed.manifest, navigation: composed.navigation).filter { $0.rule != "checksum" }
        for i in preIssues { print("  [project] \(i.severity) \(i.message)") }

        print("> Building package")
        let out = folder.appendingPathComponent("Demo.oep")
        let builder = PackageBuilder(project: p, mediaFolder: media, backgroundImages: [:])
        let manifest = try await builder.build(to: out) { prog in
            if Int(prog.fraction * 100) % 25 == 0 { print("  \(prog.step) \(Int(prog.fraction * 100))%") }
        }
        let size = (try? fm.attributesOfItem(atPath: out.path)[.size] as? NSNumber)?.int64Value ?? 0
        print("> Built \(out.lastPathComponent): \(manifest.assets.count) assets, \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))")

        let issues = Validator.validatePackage(at: out, verifyChecksums: true)
        for i in issues { print("  [package] \(i.severity) [\(i.rule)] \(i.message)") }
        let errors = issues.filter { $0.severity == .error }
        if !errors.isEmpty { throw NSError(domain: "SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(errors.count) conformance errors"]) }

        // The player can walk the package.
        let pkg = try OEPPackage(url: out)
        guard let nav = pkg.navigation else { throw NSError(domain: "SelfTest", code: 2, userInfo: [NSLocalizedDescriptionKey: "no navigation"]) }
        var player = MenuPlayer(manifest: pkg.manifest, navigation: nav)
        player.move(.down); player.activate()
        guard case .playTitle(_, let start, _)? = player.request, start == 3 else {
            throw NSError(domain: "SelfTest", code: 3, userInfo: [NSLocalizedDescriptionKey: "player did not reach the kitchen chapter: \(String(describing: player.request))"])
        }
        _ = try pkg.fileURL(forAsset: pkg.manifest.titles[0].video)
        pkg.removeCache()
        print("✓ Self-test passed: built, validated with checksums, and played through the menu")
    }
}
