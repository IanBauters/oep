import SwiftUI
import AVKit
import OEPKit

/// A reference player for finished `.oep` files: reads the package in place, plays its menus,
/// titles, galleries and documents, and shows the conformance report.
struct PackagePlayerWindow: View {
    let url: URL
    @State private var package: OEPPackage?
    @State private var session: PlayerSession?
    @State private var error: String?
    @State private var issues: [Issue] = []
    @State private var showReport = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black
            if let session, let pkg = package {
                LayoutCanvas { scale in
                    ZStack(alignment: .topLeading) {
                        PackageBackground(package: pkg, screen: session.player.screen)
                            .id(session.player.screenID)
                        TimelineView(.periodic(from: .now, by: 0.25)) { tl in
                            PlayerButtonsLayer(session: session, scale: scale, elapsed: tl.date.timeIntervalSince(session.screenShownAt))
                        }
                        PlayerRequestOverlay(session: session)
                    }
                }
                .focusable().focused($focused).focusEffectDisabled()
                .onKeyPress(.upArrow) { session.send { $0.move(.up) }; return .handled }
                .onKeyPress(.downArrow) { session.send { $0.move(.down) }; return .handled }
                .onKeyPress(.leftArrow) { session.send { $0.move(.left) }; return .handled }
                .onKeyPress(.rightArrow) { session.send { $0.move(.right) }; return .handled }
                .onKeyPress(.return) { session.send { $0.activate() }; return .handled }
                .onKeyPress(.escape) { session.send { $0.back() }; return .handled }
                .onAppear { focused = true }
            } else if let error {
                VStack(spacing: 10) {
                    Image(systemName: "xmark.octagon").font(.system(size: 34)).foregroundStyle(Theme.bad)
                    Text(error).foregroundStyle(.white).multilineTextAlignment(.center).frame(maxWidth: 420)
                }
            } else {
                ProgressView("Opening \(url.lastPathComponent)…")
            }
        }
        .navigationTitle(package.map { $0.manifest.edition.title.resolve($0.manifest.languages) } ?? url.lastPathComponent)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                let errors = issues.filter { $0.severity == .error }.count
                SwiftUI.Button { showReport.toggle() } label: {
                    Label(errors == 0 ? "Conforms to OEP \(OEP.version)" : "\(errors) error\(errors == 1 ? "" : "s")", systemImage: errors == 0 ? "checkmark.seal" : "xmark.octagon")
                        .foregroundStyle(errors == 0 ? Theme.good : Theme.bad)
                }
                .labelStyle(.titleAndIcon)
                .popover(isPresented: $showReport) {
                    List(issues.sorted { $0.severity > $1.severity }) { i in
                        Label(i.message, systemImage: i.severity == .error ? "xmark.octagon" : i.severity == .warning ? "exclamationmark.triangle" : "info.circle")
                    }
                    .frame(width: 460, height: 320)
                }
            }
        }
        .task { await load() }
        .onDisappear { package?.removeCache() }
    }

    func load() async {
        do {
            let pkg = try OEPPackage(url: url)
            package = pkg
            if let nav = pkg.navigation {
                session = PlayerSession(manifest: pkg.manifest, navigation: nav) { try? pkg.fileURL(forAsset: $0) }
            } else {
                // No menus: a default menu with the titles (spec 6.6).
                session = PlayerSession(manifest: pkg.manifest, navigation: DefaultMenu.make(for: pkg.manifest)) { try? pkg.fileURL(forAsset: $0) }
            }
            let u = url
            issues = await Task.detached { Validator.validatePackage(at: u) }.value
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Plays a screen's background from the package: a video with an intro and a repeating loop,
/// a still, or a colour.
struct PackageBackground: View {
    let package: OEPPackage
    let screen: Screen?

    var body: some View {
        if let s = screen {
            switch s.background.type {
            case .video:
                if let id = s.background.asset, let u = try? package.fileURL(forAsset: id) {
                    LoopingVideo(url: u, loop: s.background.loop)
                } else { Color.black }
            case .image:
                if let id = s.background.asset, let u = try? package.fileURL(forAsset: id), let img = NSImage(contentsOf: u) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else { Color.black }
            case .color:
                Color(RGBA(hex: s.background.color ?? "#000000"))
            }
        } else { Color.black }
    }
}

/// AVPlayer that plays the intro once and then repeats the loop range seamlessly.
struct LoopingVideo: NSViewRepresentable {
    let url: URL
    let loop: TimeRange?

    final class Coordinator { var observer: Any?; var player: AVPlayer? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .none
        v.videoGravity = .resizeAspectFill
        let p = AVPlayer(url: url)
        p.isMuted = true
        p.actionAtItemEnd = .none
        let end = CMTime(seconds: loop?.end ?? 0, preferredTimescale: 600)
        let start = CMTime(seconds: loop?.start ?? 0, preferredTimescale: 600)
        if let loop, loop.end > loop.start {
            context.coordinator.observer = p.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) { [weak p] in
                p?.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak p] _ in
            p?.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero); p?.play()
        }
        v.player = p
        context.coordinator.player = p
        p.play()
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ v: AVPlayerView, coordinator: Coordinator) {
        if let o = coordinator.observer { coordinator.player?.removeTimeObserver(o) }
        coordinator.player?.pause()
    }
}

/// The fallback menu every player must offer when a package has no navigation (spec 6.6).
enum DefaultMenu {
    static func make(for m: Manifest) -> NavigationDocument {
        var buttons: [NavButton] = []
        let playable = m.titles.filter { $0.role != .ident }
        for (i, t) in playable.prefix(8).enumerated() {
            buttons.append(NavButton(id: "b\(i)", label: t.title, spokenLabel: t.title,
                                     rect: OEPKit.Rect(x: 240, y: 300 + Double(i) * 80, w: 900, h: 68),
                                     focus: Focus(up: i > 0 ? "b\(i - 1)" : nil, down: i < min(8, playable.count) - 1 ? "b\(i + 1)" : nil),
                                     action: .play(title: t.id, chapter: nil, version: nil, then: nil)))
        }
        let style = NavButtonStyle(font: FontSpec(family: "Avenir Next", weight: 500, size: 40), align: "leading",
                                   normal: .init(color: "#FFFFFFB0"), focused: .init(color: "#FFFFFF", background: "#FFFFFF22", outline: "#F2C14E"),
                                   activated: .init(color: "#000000", background: "#FFFFFF"))
        let screen = Screen(id: "default", name: m.edition.title, background: Background(type: .color, color: "#111114"),
                            buttonStyle: style, buttons: buttons, defaultFocus: buttons.first?.id)
        return NavigationDocument(home: "default", screens: [screen])
    }
}
