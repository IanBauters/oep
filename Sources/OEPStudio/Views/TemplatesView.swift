import SwiftUI
import OEPKit

/// Motion templates and effects, like Final Cut's Titles and Generators browser.
/// Hover a template to play its loop; pick one to apply it to the selected screen.
struct TemplatesView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var category: String? = nil
    @State private var hovered: TemplateKind?
    @State private var chosen: TemplateKind = .dusk

    var categories: [String] { Array(Set(TemplateKind.allCases.map(\.category))).sorted() }

    var body: some View {
        HSplitView {
            List(selection: $category) {
                Section("Menu templates") {
                    Text("All").tag(String?.none)
                    ForEach(categories, id: \.self) { c in
                        HStack { Text(c); Spacer(); Text("\(TemplateKind.allCases.filter { $0.category == c }.count)").foregroundStyle(Theme.text3) }.tag(Optional(c))
                    }
                }
                Section("Effects (on every template)") {
                    Label("Particles", systemImage: "sparkles"); Label("Camera push-in", systemImage: "arrow.up.left.and.arrow.down.right")
                    Label("Film grain", systemImage: "circle.dotted"); Label("Title reveal", systemImage: "textformat")
                }
            }
            .listStyle(.sidebar).scrollContentBackground(.hidden).background(Theme.sidebar)
            .frame(minWidth: 200, idealWidth: 220, maxWidth: 260)

            VStack(spacing: 0) {
                PanelHeader(title: category ?? "All menu templates", detail: "· hover to preview, double-click to apply")
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 18)], spacing: 22) {
                        ForEach(TemplateKind.allCases.filter { category == nil || $0.category == category }) { k in
                            VStack(alignment: .leading, spacing: 6) {
                                preview(k)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(chosen == k ? Theme.selection : Theme.stroke, lineWidth: chosen == k ? 2 : 1))
                                    .onHover { hovered = $0 ? k : (hovered == k ? nil : hovered) }
                                HStack {
                                    Text(k.displayName).font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Text(k.category).font(.system(size: 11)).foregroundStyle(Theme.text3)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { chosen = k; apply(k, toAll: false) }
                            .onTapGesture { chosen = k }
                        }
                    }
                    .padding(20)
                }
            }
            .background(Theme.panel)
            .frame(minWidth: 500, maxWidth: .infinity)

            settings.frame(minWidth: 320, idealWidth: 370, maxWidth: 420)
        }
        .onAppear { chosen = store.selectedScreen?.template.kind ?? .dusk }
    }

    func sampleScreen(_ k: TemplateKind) -> MenuScreen {
        var s = store.selectedScreen ?? MenuScreen(name: "Main", titleText: store.project?.title ?? "Title")
        if s.template.kind != k {
            let keep = s.template
            s.template = k.defaults
            s.template.titleSize = keep.titleSize
            s.buttonStyle = k.buttonLook
            s.arrangeButtons(keep.layout)
        }
        return s
    }

    @ViewBuilder func preview(_ k: TemplateKind) -> some View {
        let s = sampleScreen(k)
        Group {
            if hovered == k {
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: s.totalLength)
                    stage(s, time: t)
                }
            } else {
                stage(s, time: s.introLength + 1)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    func stage(_ s: MenuScreen, time: Double) -> some View {
        GeometryReader { g in
            let scale = g.size.width / OEP.canvasWidth
            ZStack(alignment: .topLeading) {
                TemplateBackground(screen: s, time: time)
                ForEach(Array(s.buttons.prefix(4).enumerated()), id: \.element.id) { i, b in
                    ButtonFace(label: b.label, look: ButtonFace.Look(s.buttonStyle), state: i == 0 ? .focused : .normal, scale: scale)
                        .frame(width: b.w * scale, height: b.h * scale)
                        .position(x: (b.x + b.w / 2) * scale, y: (b.y + b.h / 2) * scale)
                        .opacity(time >= s.buttonsAppearAt ? 1 : 0)
                }
            }
        }
    }

    var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            preview(chosen).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 3) {
                Text(chosen.displayName).font(.system(size: 16, weight: .semibold))
                Text(chosen.blurb).font(.system(size: 12)).foregroundStyle(Theme.text2)
            }
            if let s = store.selectedScreen, s.template.kind == chosen {
                SectionLabel("Published parameters · \(s.name)")
                ScreenParameters()
            } else {
                Text("Apply it to see and change its parameters.").font(.system(size: 12)).foregroundStyle(Theme.text3)
            }
            Text("Effects are rendered into the background video when you build. Players only play a loop and draw the buttons, so menus keep working on any future player.")
                .font(.system(size: 11.5)).foregroundStyle(Theme.text2)
                .padding(10).background(Theme.field, in: RoundedRectangle(cornerRadius: 7))
            Spacer()
            HStack {
                SwiftUI.Button("Apply to All Menus") { apply(chosen, toAll: true) }.frame(maxWidth: .infinity)
                SwiftUI.Button("Apply to \(store.selectedScreen?.name ?? "Screen")") { apply(chosen, toAll: false) }
                    .buttonStyle(.borderedProminent).frame(maxWidth: .infinity).disabled(store.selectedScreen == nil)
            }
        }
        .padding(16)
        .background(Theme.panel)
    }

    func apply(_ k: TemplateKind, toAll: Bool) {
        let ids = toAll ? (store.project?.screens.map(\.id) ?? []) : [store.selectedScreenID].compactMap { $0 }
        store.update { p in
            for i in p.screens.indices where ids.contains(p.screens[i].id) {
                var t = k.defaults
                t.titleSize = p.screens[i].template.titleSize
                t.layout = p.screens[i].template.layout
                p.screens[i].template = t
                p.screens[i].buttonStyle = k.buttonLook
                p.screens[i].backgroundMediaID = nil
            }
        }
        for id in ids { store.arrangeButtons(id, layout: store.project?.screen(id)?.template.layout ?? .column) }
    }
}

/// The template's adjustable parameters for the selected screen.
struct ScreenParameters: View {
    @EnvironmentObject var store: ProjectStore
    var body: some View {
        if let s = store.selectedScreen {
            VStack(alignment: .leading, spacing: 8) {
                InspectorRow(label: "Colours") {
                    HStack {
                        ColorPicker("", selection: color(\.template.accent)).labelsHidden()
                        ColorPicker("", selection: color(\.template.secondary)).labelsHidden()
                        ColorPicker("", selection: color(\.template.titleColor)).labelsHidden()
                    }
                }
                InspectorRow(label: "Title font") {
                    Picker("", selection: bind(\.template.titleFont)) { ForEach(MenuFonts.title, id: \.name) { Text($0.display).tag($0.name) } }.labelsHidden()
                }
                InspectorRow(label: "Push-in") { Slider(value: bind(\.template.pushIn), in: 0...1) }
                InspectorRow(label: "Particles") { Slider(value: bind(\.template.particles), in: 0...1) }
                InspectorRow(label: "Film grain") { Slider(value: bind(\.template.grain), in: 0...1) }
                InspectorRow(label: "Loop length") {
                    Picker("", selection: bind(\.loopLength)) { ForEach(Array(Set([6.0, 12, 20, 30, s.loopLength])).sorted(), id: \.self) { Text("\(Int($0)) s").tag($0) } }.pickerStyle(.segmented).labelsHidden()
                }
                InspectorRow(label: "Buttons") {
                    Picker("", selection: Binding(get: { s.template.layout }, set: { l in
                        store.updateScreen(s.id) { $0.template.layout = l }; store.arrangeButtons(s.id, layout: l); store.autoFocus(s.id)
                    })) { ForEach(ButtonLayout.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                }
                InspectorRow(label: "Footage") {
                    Picker("", selection: bind(\.backgroundMediaID)) {
                        Text("Template drawing").tag(UUID?.none)
                        ForEach((store.project?.media ?? []).filter { $0.kind == .video || $0.kind == .image }) { Text($0.displayName).tag(Optional($0.id)) }
                    }.labelsHidden()
                }
            }
        }
    }

    func bind<V>(_ kp: WritableKeyPath<MenuScreen, V>) -> Binding<V> {
        Binding(get: { store.selectedScreen![keyPath: kp] }, set: { v in store.updateScreen(store.selectedScreenID, coalesce: "tpl-\(kp.hashValue)") { $0[keyPath: kp] = v } })
    }
    func color(_ kp: WritableKeyPath<MenuScreen, RGBA>) -> Binding<Color> {
        Binding(get: { Color(store.selectedScreen![keyPath: kp]) }, set: { v in store.updateScreen(store.selectedScreenID, coalesce: "tplc-\(kp.hashValue)") { $0[keyPath: kp] = RGBA(v) } })
    }
}
