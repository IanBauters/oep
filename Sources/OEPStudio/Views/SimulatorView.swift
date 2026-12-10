import SwiftUI
import OEPKit

/// Plays the edition exactly as a conforming player would: it runs the composed
/// manifest.json + navigation.json through OEPKit's MenuPlayer.
struct SimulatorView: View {
    @EnvironmentObject var store: ProjectStore
    @StateObject private var holder = SessionHolder()
    @State private var device: Device = .tv
    @FocusState private var stageFocused: Bool

    enum Device: String, CaseIterable { case tv = "TV", mac = "Mac", headset = "Headset" }

    @MainActor final class SessionHolder: ObservableObject {
        @Published var session: PlayerSession?
        var screens: [String: MenuScreen] = [:]
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("Simulator").font(.system(size: 12, weight: .semibold))
                    Text("· runs navigation.json exactly as players will").font(.system(size: 12)).foregroundStyle(Theme.text3)
                    Spacer()
                    Picker("Device", selection: $device) { ForEach(Device.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).frame(width: 220)
                    SwiftUI.Button("Reset state") { start() }.controlSize(.small)
                }
                .padding(.horizontal, 12).frame(height: 34)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
                stage
            }
            Rectangle().fill(Color.black).frame(width: 1)
            sidePanel.frame(width: 340)
        }
        .onAppear(perform: start)
    }

    func start() {
        guard let p = store.project else { return }
        let composed = PackageComposer.compose(p, renderedMenus: [:])
        var screens: [String: MenuScreen] = [:]
        for s in p.screens { screens[PackageComposer.screenKey(s.id)] = s }
        holder.screens = screens
        let sources = composed.sources
        let folder = store.mediaFolder
        holder.session = PlayerSession(manifest: composed.manifest, navigation: composed.navigation) { key in
            if case .media(let item, _)? = sources[key] { return folder?.appendingPathComponent(item.fileName) }
            return nil
        }
        stageFocused = true
    }

    // MARK: Stage

    var stage: some View {
        ZStack {
            stageBackground
            if let session = holder.session {
                VStack(spacing: 0) {
                    if device == .mac {
                        HStack(spacing: 7) {
                            ForEach([Color(hex: "#FF5F57"), Color(hex: "#FEBC2E"), Color(hex: "#28C840")], id: \.self) { Circle().fill($0).frame(width: 11, height: 11) }
                            Spacer()
                            Text("\(store.project?.title ?? "").oep").font(.system(size: 12)).foregroundStyle(Theme.text2)
                            Spacer()
                        }
                        .padding(.horizontal, 12).frame(height: 28).background(Color(hex: "#2A2A2F"))
                    }
                    LayoutCanvas { scale in screenContent(session, scale: scale) }
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(Color.black)
                        .overlay(deviceBezel)
                    if device == .tv {
                        Rectangle().fill(Color(hex: "#232327")).frame(width: 150, height: 26)
                            .clipShape(Trapezoid())
                    }
                }
                .frame(maxWidth: 980)
                .rotation3DEffect(.degrees(device == .headset ? -10 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .scaleEffect(device == .headset ? 0.86 : 1)
                .shadow(color: .black.opacity(0.6), radius: 30, y: 20)
                .padding(40)
                .focusable()
                .focused($stageFocused)
                .focusEffectDisabled()
                .onKeyPress(.upArrow) { session.send { $0.move(.up) }; return .handled }
                .onKeyPress(.downArrow) { session.send { $0.move(.down) }; return .handled }
                .onKeyPress(.leftArrow) { session.send { $0.move(.left) }; return .handled }
                .onKeyPress(.rightArrow) { session.send { $0.move(.right) }; return .handled }
                .onKeyPress(.return) { session.send { $0.activate() }; return .handled }
                .onKeyPress(.escape) { session.send { $0.back() }; return .handled }
            }
            VStack {
                Spacer()
                if let s = holder.session {
                    Text("Screen: \(s.player.screenName(s.player.screenID)) · Focus: \(s.player.focusID.flatMap { s.player.screen?.button($0) }.map { s.player.text($0.label) } ?? "–") · arrow keys, Return and Esc work too")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.text2).padding(10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    @ViewBuilder var stageBackground: some View {
        if device == .headset {
            LinearGradient(stops: [.init(color: Color(hex: "#3B1F2A"), location: 0), .init(color: Color(hex: "#7A3B3F"), location: 0.4),
                                   .init(color: Color(hex: "#E9A57F"), location: 0.56), .init(color: Color(hex: "#1B2433"), location: 0.57),
                                   .init(color: Color(hex: "#0B0F16"), location: 1)], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .topLeading) {
                    Text("Headset · menu on a virtual screen · 360° environment").font(.system(size: 11)).foregroundStyle(Color(hex: "#9FB3CF"))
                        .padding(6).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 5)).padding(16)
                }
        } else {
            Color(hex: "#0B0B0D")
        }
    }

    var deviceBezel: some View {
        Group {
            if device == .tv { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "#0A0A0B"), lineWidth: 12).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2F"))) }
            else if device == .headset { RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.2)) }
        }
        .allowsHitTesting(false)
    }

    func screenContent(_ session: PlayerSession, scale: Double) -> some View {
        TimelineView(.animation) { tl in
            let elapsed = tl.date.timeIntervalSince(session.screenShownAt)
            ZStack(alignment: .topLeading) {
                if let ms = holder.screens[session.player.screenID] {
                    let t = elapsed <= ms.totalLength ? elapsed : ms.introLength + (elapsed - ms.introLength).truncatingRemainder(dividingBy: max(0.5, ms.loopLength))
                    TemplateBackground(screen: ms, time: t)
                }
                PlayerButtonsLayer(session: session, scale: scale, elapsed: elapsed)
                PlayerRequestOverlay(session: session)
            }
        }
    }

    // MARK: Side panel

    var sidePanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionLabel("Remote")
            if let session = holder.session {
                RemoteControl(session: session).frame(maxWidth: .infinity)
                stateBox(session)
                logBox(session)
            }
            Spacer()
        }
        .padding(18)
        .background(Theme.panel)
    }

    func stateBox(_ s: PlayerSession) -> some View {
        let feature = s.manifest.mainFeature?.id ?? ""
        return VStack(alignment: .leading, spacing: 7) {
            SectionLabel("Player state · kept per package")
            row("audio", s.player.audioLabel(for: feature))
            row("subtitles", s.player.subtitleLabel(for: feature))
            row("lastPosition", s.player.memory.lastPosition[feature].map { formatTime($0) } ?? "none yet")
            row("watched", s.player.memory.watched.isEmpty ? "none yet" : "\(s.player.memory.watched.count) titles")
        }
        .font(.system(size: 12))
    }

    func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(Theme.text2); Spacer(); Text(v).lineLimit(1) }
    }

    func logBox(_ s: PlayerSession) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel("Event log")
            ForEach(Array(s.player.log.prefix(12).enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 6) {
                    Text("›").foregroundStyle(Theme.text3)
                    Text(line).foregroundStyle(Theme.text2)
                }
                .font(.system(size: 11, design: .monospaced))
            }
        }
    }
}

struct RemoteControl: View {
    @ObservedObject var session: PlayerSession
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color(hex: "#26262B")).overlay(Circle().stroke(Theme.stroke))
                key("chevron.up") { $0.move(.up) }.offset(y: -64)
                key("chevron.down") { $0.move(.down) }.offset(y: 64)
                key("chevron.left") { $0.move(.left) }.offset(x: -64)
                key("chevron.right") { $0.move(.right) }.offset(x: 64)
                SwiftUI.Button { session.send { $0.activate() } } label: {
                    Text("OK").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: "#1A1A1A"))
                        .frame(width: 62, height: 62).background(Theme.selection, in: Circle())
                }.buttonStyle(.plain)
            }
            .frame(width: 180, height: 180)
            HStack(spacing: 10) {
                pill("Back") { $0.back() }
                pill("Menu") { $0.goHome() }
                if session.player.navigation.popup != nil { pill("Pop-up") { $0.showPopup() } }
            }
        }
    }

    func key(_ icon: String, _ f: @escaping (inout MenuPlayer) -> Void) -> some View {
        SwiftUI.Button { session.send(f) } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 44, height: 44)
                .background(Color(hex: "#2C2C31"), in: Circle()).overlay(Circle().stroke(Color(hex: "#3D3D45")))
        }.buttonStyle(.plain)
    }

    func pill(_ t: String, _ f: @escaping (inout MenuPlayer) -> Void) -> some View {
        SwiftUI.Button { session.send(f) } label: {
            Text(t).font(.system(size: 12)).padding(.horizontal, 16).frame(height: 36)
                .background(Color(hex: "#2C2C31"), in: Capsule()).overlay(Capsule().stroke(Color(hex: "#3D3D45")))
        }.buttonStyle(.plain)
    }
}

struct Trapezoid: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.2, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - r.width * 0.2, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        return p
    }
}
