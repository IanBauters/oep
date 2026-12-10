import SwiftUI
import AVKit
import PDFKit
import OEPKit

/// Wraps the format's `MenuPlayer` for SwiftUI, plus a way to find each asset's file.
@MainActor
final class PlayerSession: ObservableObject {
    @Published private(set) var player: MenuPlayer
    @Published private(set) var screenShownAt = Date()
    let resolve: (String) -> URL?

    init(manifest: Manifest, navigation: NavigationDocument, resolve: @escaping (String) -> URL?) {
        player = MenuPlayer(manifest: manifest, navigation: navigation)
        self.resolve = resolve
    }

    func send(_ change: (inout MenuPlayer) -> Void) {
        let before = player.screenID
        change(&player)
        if player.screenID != before { screenShownAt = Date() }
    }

    var manifest: Manifest { player.manifest }
}

/// Draws a player screen's buttons over whatever background the caller provides.
struct PlayerButtonsLayer: View {
    @ObservedObject var session: PlayerSession
    let scale: Double
    let elapsed: Double

    var body: some View {
        if let screen = session.player.screen {
            let look = ButtonFace.Look(screen.buttonStyle)
            let appeared = elapsed >= (screen.buttonsAppearAt ?? 0)
            ZStack(alignment: .topLeading) {
                ForEach(session.player.visibleButtons()) { b in
                    let state: ButtonFace.FaceState = b.id == session.player.activatedID ? .activated : b.id == session.player.focusID ? .focused : .normal
                    ButtonFace(label: session.player.text(b.label), look: look, state: state, scale: scale)
                        .frame(width: b.rect.w * scale, height: b.rect.h * scale)
                        .position(x: b.rect.midX * scale, y: b.rect.midY * scale)
                        .opacity(appeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.5), value: appeared)
                        .onTapGesture { session.send { $0.select(buttonID: b.id) } }
                        .onHover { inside in if inside && appeared { session.send { $0.focus(buttonID: b.id) } } }
                        .accessibilityLabel(session.player.text(b.spokenLabel ?? b.label))
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

/// Plays titles (one, or a play-all list) and reports where it stopped.
struct TitlePlaybackView: View {
    let urls: [URL]
    let start: Double
    let caption: String
    let onEnd: (Double?) -> Void

    @State private var player: AVQueuePlayer?
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            if let player { VideoPlayer(player: player) } else {
                VStack(spacing: 8) {
                    Image(systemName: "film").font(.system(size: 34)).foregroundStyle(.white.opacity(0.5))
                    Text("No video file for this title yet.").foregroundStyle(.white.opacity(0.7))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                SwiftUI.Button { stop() } label: { Label("Back to menu", systemImage: "chevron.left") }.buttonStyle(.borderedProminent).tint(.black.opacity(0.6))
                Text(caption).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).padding(6).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
            }
            .padding(12)
        }
        .onAppear(perform: setUp)
        .onDisappear { player?.pause(); if let o = endObserver { NotificationCenter.default.removeObserver(o) } }
    }

    func setUp() {
        guard !urls.isEmpty else { return }
        let items = urls.map { AVPlayerItem(url: $0) }
        let p = AVQueuePlayer(items: items)
        if start > 0 { p.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: items.last, queue: .main) { _ in
            Task { @MainActor in onEnd(nil) }
        }
        player = p
        p.play()
    }

    func stop() {
        let pos = player?.currentTime().seconds
        player?.pause()
        onEnd(pos.flatMap { $0.isFinite ? $0 : nil })
    }
}

struct GalleryView: View {
    let images: [URL]
    let onClose: () -> Void
    @State private var index = 0
    var body: some View {
        ZStack {
            Color.black
            if images.indices.contains(index), let img = NSImage(contentsOf: images[index]) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
            }
            VStack {
                HStack { SwiftUI.Button("Back to menu", action: onClose).buttonStyle(.borderedProminent).tint(.black.opacity(0.6)); Spacer()
                    Text("\(index + 1) / \(images.count)").foregroundStyle(.white.opacity(0.8)) }.padding(12)
                Spacer()
                HStack(spacing: 30) {
                    SwiftUI.Button { index = max(0, index - 1) } label: { Image(systemName: "chevron.left.circle.fill").font(.system(size: 30)) }.buttonStyle(.plain)
                    SwiftUI.Button { index = min(images.count - 1, index + 1) } label: { Image(systemName: "chevron.right.circle.fill").font(.system(size: 30)) }.buttonStyle(.plain)
                }.foregroundStyle(.white.opacity(0.8)).padding(16)
            }
        }
        .focusable()
        .onKeyPress(.leftArrow) { index = max(0, index - 1); return .handled }
        .onKeyPress(.rightArrow) { index = min(images.count - 1, index + 1); return .handled }
    }
}

struct PDFDocumentView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView(); v.autoScales = true; v.document = PDFKit.PDFDocument(url: url); v.backgroundColor = .black
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {}
}

/// Shows whatever the player asked for (a title, a list, a gallery or a document) over the menu.
struct PlayerRequestOverlay: View {
    @ObservedObject var session: PlayerSession

    var body: some View {
        if let r = session.player.request {
            let m = session.manifest
            switch r {
            case .playTitle(let id, let start, _):
                let t = m.title(id)
                TitlePlaybackView(urls: [t.flatMap { session.resolve($0.video) }].compactMap { $0 }, start: start,
                                  caption: "\(session.player.text(t?.title)) · audio \(session.player.audioLabel(for: id)) · subtitles \(session.player.subtitleLabel(for: id))") { pos in
                    session.send { $0.finishPlayback(at: pos) }
                }
                .id("\(id)-\(start)")
            case .playList(let ids):
                TitlePlaybackView(urls: ids.compactMap { m.title($0).flatMap { session.resolve($0.video) } }, start: 0, caption: "Play all · \(ids.count) titles") { _ in
                    session.send { $0.finishPlayback(at: nil) }
                }
            case .gallery(let gid):
                let g = m.structure?.galleries?.first { $0.id == gid }
                GalleryView(images: (g?.images ?? []).compactMap { session.resolve($0.asset) }) { session.send { $0.finishPlayback(at: nil) } }
            case .document(let did):
                let d = m.structure?.documents?.first { $0.id == did }
                ZStack(alignment: .topLeading) {
                    if let d, let u = session.resolve(d.asset) { PDFDocumentView(url: u) } else { Color.black }
                    SwiftUI.Button("Back to menu") { session.send { $0.finishPlayback(at: nil) } }.buttonStyle(.borderedProminent).padding(12)
                }
            }
        }
    }
}
