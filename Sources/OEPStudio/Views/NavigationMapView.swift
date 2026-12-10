import SwiftUI
import OEPKit

/// DVD Studio Pro's Graphical View, redone: every screen as a card listing its buttons, with a
/// line from each button to what it does. Laid out automatically by distance from Home.
struct NavigationMapView: View {
    @EnvironmentObject var store: ProjectStore

    struct Card: Identifiable {
        enum Kind { case firstPlay, screen(UUID), title(UUID), gallery(UUID), document(UUID), group(UUID) }
        let id: String
        let kind: Kind
        let title: String
        let subtitle: String
        let rows: [Row]
        var frame: CGRect
        var tint: Color
    }

    struct Row: Identifiable {
        let id: String
        let label: String
        let detail: String
        let target: String?        // card id
        let color: Color
        let buttonID: UUID?
        let dashed: Bool
        let warning: Bool
    }

    static let cardWidth: CGFloat = 232, header: CGFloat = 34, rowH: CGFloat = 24

    var body: some View {
        let layout = makeLayout()
        VStack(spacing: 0) {
            PanelHeader(title: "Navigation map", detail: "· \(store.project?.screens.count ?? 0) screens") {
                legend
            }
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    edges(layout.cards).allowsHitTesting(false)
                    ForEach(layout.cards) { card in cardView(card).offset(x: card.frame.minX, y: card.frame.minY) }
                }
                .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                .padding(24)
            }
            .background(
                Canvas { ctx, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        var x: CGFloat = 0
                        while x < size.width { ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)), with: .color(Color(hex: "#2A2A30"))); x += 20 }
                        y += 20
                    }
                }
            )
            .background(Color(hex: "#141416"))
            .overlay(alignment: .bottomLeading) { validationBox.padding(16) }
        }
    }

    var legend: some View {
        HStack(spacing: 12) {
            legendItem(Color(hex: "#D9D9DE"), "Go to")
            legendItem(Theme.videoEdge, "Play")
            legendItem(Theme.audioEdge, "Sets track")
            legendItem(Theme.titleEdge, "Gallery, document")
        }
    }

    func legendItem(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { Rectangle().fill(c).frame(width: 16, height: 2); Text(t).font(.system(size: 11)).foregroundStyle(Theme.text2) }
    }

    var validationBox: some View {
        let issues = store.issues.filter { $0.severity >= .warning }.sorted { $0.severity > $1.severity }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: issues.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill").foregroundStyle(issues.isEmpty ? Theme.good : Theme.warn)
                Text(issues.isEmpty ? "Every button reachable, every screen leads home" : "\(issues.count) thing\(issues.count == 1 ? "" : "s") to look at").font(.system(size: 12, weight: .semibold))
            }
            ForEach(issues.prefix(4)) { IssueRow(issue: $0) }
        }
        .padding(12)
        .frame(maxWidth: 380, alignment: .leading)
        .background(Color(hex: "#1D1D21"), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.line))
    }

    // MARK: Cards

    func cardView(_ c: Card) -> some View {
        let selectedScreen: Bool = { if case .screen(let id) = c.kind { return id == store.selectedScreenID }; return false }()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(c.tint).frame(width: 26, height: 15)
                Text(c.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(c.subtitle).font(.system(size: 10, weight: .semibold)).foregroundStyle(c.subtitle == "HOME" ? Theme.selection : Theme.text3).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: Self.header)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            VStack(spacing: 0) {
                ForEach(c.rows) { r in
                    HStack(spacing: 6) {
                        if r.warning { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(Theme.warn) }
                        Text(r.label).font(.system(size: 11.5)).lineLimit(1).foregroundStyle(r.dashed ? Theme.text3 : Theme.text)
                        Spacer(minLength: 4)
                        Text(r.detail).font(.system(size: 10)).foregroundStyle(Theme.text3).lineLimit(1)
                        if r.target != nil { Circle().fill(r.color).frame(width: 8, height: 8).offset(x: 14) }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: Self.rowH)
                    .background(r.buttonID != nil && r.buttonID == store.selectedButtonID ? Theme.selectionFill : .clear)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if case .screen(let sid) = c.kind { store.selectedScreenID = sid; store.selectedButtonID = r.buttonID }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .frame(width: c.frame.width, height: c.frame.height, alignment: .top)
        .background(Color(hex: "#232328"), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(selectedScreen ? Theme.selection : Color(hex: "#3D3D45"), lineWidth: selectedScreen ? 2 : 1))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
        .onTapGesture(count: 2) { if case .screen(let id) = c.kind { store.selectedScreenID = id; store.mode = .edit } }
        .onTapGesture { if case .screen(let id) = c.kind { store.selectedScreenID = id; store.selectedButtonID = nil } }
    }

    // MARK: Edges

    func edges(_ cards: [Card]) -> some View {
        Canvas { ctx, _ in
            let byID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            var lane = 0
            for c in cards {
                for (i, r) in c.rows.enumerated() {
                    guard let t = r.target, let target = byID[t] else { continue }
                    let y1 = c.frame.minY + Self.header + 4 + Self.rowH * (CGFloat(i) + 0.5)
                    let x1 = c.frame.maxX
                    let tx = target.frame.minX, ty = target.frame.minY + Self.header / 2
                    var p = Path()
                    p.move(to: CGPoint(x: x1, y: y1))
                    if tx > x1 + 20 {
                        let bus = x1 + 16 + CGFloat(lane % 6) * 6
                        p.addLine(to: CGPoint(x: bus, y: y1))
                        p.addLine(to: CGPoint(x: bus, y: ty))
                        p.addLine(to: CGPoint(x: tx - 2, y: ty))
                    } else {
                        // Backwards or same column: loop around above the cards.
                        let top = min(c.frame.minY, target.frame.minY) - 14 - CGFloat(lane % 4) * 5
                        p.addLine(to: CGPoint(x: x1 + 14, y: y1))
                        p.addLine(to: CGPoint(x: x1 + 14, y: top))
                        p.addLine(to: CGPoint(x: tx - 14, y: top))
                        p.addLine(to: CGPoint(x: tx - 14, y: ty))
                        p.addLine(to: CGPoint(x: tx - 2, y: ty))
                    }
                    let selected = r.buttonID != nil && r.buttonID == store.selectedButtonID
                    let color = selected ? Theme.selection : r.color
                    ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: selected ? 2.4 : 1.5, lineJoin: .round, dash: r.dashed ? [4, 4] : []))
                    var head = Path()
                    head.move(to: CGPoint(x: tx, y: ty)); head.addLine(to: CGPoint(x: tx - 8, y: ty - 4.5)); head.addLine(to: CGPoint(x: tx - 8, y: ty + 4.5)); head.closeSubpath()
                    ctx.fill(head, with: .color(color))
                    lane += 1
                }
            }
        }
    }

    // MARK: Layout

    func makeLayout() -> (cards: [Card], size: CGSize) {
        guard let p = store.project else { return ([], .zero) }
        let issues = store.issues
        // Depth of each screen from Home, following “go to” buttons.
        var depth: [UUID: Int] = [:]
        if let h = p.homeScreenID {
            depth[h] = 0
            var queue = [h]
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                for b in p.screen(cur)?.buttons ?? [] {
                    if case .goto(let n) = b.action, depth[n] == nil { depth[n] = depth[cur]! + 1; queue.append(n) }
                }
            }
        }
        let maxDepth = depth.values.max() ?? 0
        var columns: [[MenuScreen]] = Array(repeating: [], count: maxDepth + 2)
        for s in p.screens { columns[depth[s.id] ?? maxDepth + 1].append(s) }

        var cards: [Card] = []
        let colGap: CGFloat = 310
        var maxY: CGFloat = 0

        if let fp = p.titleItem(p.firstPlayTitleID) {
            cards.append(Card(id: "firstplay", kind: .firstPlay, title: "First play", subtitle: "", rows: [
                Row(id: "fp", label: fp.name, detail: "then Home", target: p.homeScreenID.map { "s-\($0)" }, color: Color(hex: "#D9D9DE"), buttonID: nil, dashed: false, warning: false)
            ], frame: CGRect(x: 0, y: 0, width: Self.cardWidth, height: Self.header + 8 + Self.rowH), tint: Color(hex: "#2B2B31")))
        }

        var referenced: [String: Card] = [:]
        func addRef(_ id: String, _ kind: Card.Kind, _ title: String, _ sub: String, _ tint: Color) {
            if referenced[id] == nil {
                referenced[id] = Card(id: id, kind: kind, title: title, subtitle: sub, rows: [], frame: .zero, tint: tint.opacity(0.5))
            }
        }
        func targetCard(for a: ButtonAction) -> (String?, Color, String) {
            switch a {
            case .goto(let id): return ("s-\(id)", Color(hex: "#D9D9DE"), "")
            case .back: return (nil, Theme.text3, "← back")
            case .play(let t, let ch):
                addRef("t-\(t)", .title(t), p.titleItem(t)?.name ?? "Missing", p.titleItem(t)?.role.rawValue.uppercased() ?? "", Theme.videoEdge)
                return ("t-\(t)", Theme.videoEdge, ch.map { "ch \($0 + 1)" } ?? "")
            case .resume(let t):
                addRef("t-\(t)", .title(t), p.titleItem(t)?.name ?? "Missing", p.titleItem(t)?.role.rawValue.uppercased() ?? "", Theme.videoEdge)
                return ("t-\(t)", Theme.videoEdge, "resume")
            case .playAll(let g):
                addRef("g-\(g)", .group(g), p.group(g)?.name ?? p.seasons.first { $0.id == g }?.name ?? "Group", "PLAY ALL", Theme.videoEdge)
                return ("g-\(g)", Theme.videoEdge, "all")
            case .setAudio(_, let tr): return (nil, Theme.audioEdge, "audio: \(p.mediaItem(tr)?.displayName ?? "?")")
            case .setSubtitles(_, let tr): return (nil, Theme.audioEdge, "subs: \(tr.flatMap { p.mediaItem($0)?.displayName } ?? "off")")
            case .openGallery(let g):
                addRef("p-\(g)", .gallery(g), p.gallery(g)?.name ?? "Gallery", "GALLERY", Theme.titleEdge)
                return ("p-\(g)", Theme.titleEdge, "")
            case .openDocument(let d):
                addRef("d-\(d)", .document(d), p.mediaItem(d)?.displayName ?? "Document", "PDF", Theme.titleEdge)
                return ("d-\(d)", Theme.titleEdge, "")
            case .none: return (nil, Theme.text3, "no action")
            }
        }

        let yStart: CGFloat = cards.isEmpty ? 0 : Self.header + 8 + Self.rowH + 40
        for (ci, col) in columns.enumerated() where !col.isEmpty {
            var y: CGFloat = ci == 0 ? yStart : 0
            for s in col {
                let screenIssues = Set(store.issues(forScreen: s.id).compactMap { i -> String? in if case .button(_, let b) = i.location { return b }; return nil })
                let rows = s.buttons.map { b -> Row in
                    let (target, color, detail) = targetCard(for: b.action)
                    return Row(id: b.id.uuidString, label: b.label, detail: detail, target: target, color: color, buttonID: b.id,
                               dashed: b.action == .back, warning: screenIssues.contains(PackageComposer.buttonKey(b.id)))
                }
                let h = Self.header + 8 + Self.rowH * CGFloat(max(1, rows.count))
                let isHome = s.id == p.homeScreenID
                let subtitle = isHome ? "HOME" : s.id == p.popupScreenID ? "POP-UP" : (depth[s.id] == nil ? "UNREACHED" : "")
                cards.append(Card(id: "s-\(s.id)", kind: .screen(s.id), title: s.name, subtitle: subtitle, rows: rows,
                                  frame: CGRect(x: CGFloat(ci) * colGap, y: y, width: Self.cardWidth, height: h),
                                  tint: Color(s.template.accent)))
                y += h + 36
                maxY = max(maxY, y)
            }
        }
        _ = issues

        // Titles and other content in a final column.
        let lastCol = CGFloat(columns.lastIndex { !$0.isEmpty } ?? 0) + 1
        var y: CGFloat = 0
        for id in referenced.keys.sorted() {
            var c = referenced[id]!
            c.frame = CGRect(x: lastCol * colGap + 40, y: y, width: Self.cardWidth, height: Self.header + 8)
            cards.append(c)
            y += Self.header + 8 + 16
        }
        maxY = max(maxY, y)
        let width = (lastCol + 1) * colGap + 80
        return (cards, CGSize(width: width, height: maxY + 160))
    }
}
