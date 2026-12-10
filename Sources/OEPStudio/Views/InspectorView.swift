import SwiftUI
import OEPKit

struct InspectorView: View {
    @EnvironmentObject var store: ProjectStore
    enum Tab: String, CaseIterable { case button = "Button", screen = "Screen", edition = "Edition" }
    @State private var tab: Tab = .screen

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 10).frame(height: 34)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            ScrollView {
                Group {
                    switch tab {
                    case .button: ButtonInspector()
                    case .screen: ScreenInspector()
                    case .edition: EditionInspector()
                    }
                }
                .padding(14)
            }
        }
        .background(Theme.panel)
        .onChange(of: store.selectedButtonID) { _, new in tab = new == nil ? (tab == .button ? .screen : tab) : .button }
    }
}

/// A label/value row, inspector style.
struct InspectorRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.text2).frame(width: 92, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Button

struct ButtonInspector: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        if let p = store.project, let s = store.selectedScreen, let b = store.selectedButton {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.label).font(.system(size: 15, weight: .semibold))
                    Text("Button · \(s.name)\(s.defaultFocusID == b.id ? " · default focus" : "")").font(.system(size: 11.5)).foregroundStyle(Theme.text3)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Text")
                    InspectorRow(label: "Label") { TextField("", text: bind(\.label)) }
                    InspectorRow(label: "Spoken label") { TextField("For screen readers", text: bind(\.spokenLabel)) }
                    if b.spokenLabel.isEmpty {
                        SwiftUI.Button("Use the label") { mutate { $0.spokenLabel = $0.label } }.controlSize(.small)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Action")
                    ActionEditor(action: bind(\.action), project: p)
                    InspectorRow(label: "Then") {
                        Picker("", selection: Binding(get: { b.then.isNone ? 0 : 1 }, set: { v in mutate { $0.then = v == 0 ? .none : .goto(p.homeScreenID ?? s.id) } })) {
                            Text("Back to this screen").tag(0); Text("Go to…").tag(1)
                        }.labelsHidden()
                    }
                    if !b.then.isNone { ActionEditor(action: bind(\.then), project: p, onlyNavigation: true) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack { SectionLabel("Remote focus"); Spacer(); SwiftUI.Button("Auto") { store.autoFocus(s.id) }.controlSize(.small) }
                    Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                        GridRow { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]); focusPicker(.up, s, b); Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                        GridRow {
                            focusPicker(.left, s, b)
                            Text(b.label).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.selection).lineLimit(1)
                                .frame(maxWidth: .infinity).padding(.vertical, 5).background(Theme.selectionFill, in: RoundedRectangle(cornerRadius: 5))
                            focusPicker(.right, s, b)
                        }
                        GridRow { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]); focusPicker(.down, s, b); Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                    }
                    SwiftUI.Button(s.defaultFocusID == b.id ? "Is the default focus" : "Make default focus") {
                        store.updateScreen(s.id) { $0.defaultFocusID = b.id }
                    }.controlSize(.small).disabled(s.defaultFocusID == b.id)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Visibility and layout")
                    InspectorRow(label: "Visible") {
                        Picker("", selection: bind(\.visibility)) { ForEach(MenuButton.Visibility.allCases, id: \.self) { Text($0.label).tag($0) } }.labelsHidden()
                    }
                    InspectorRow(label: "Position") {
                        HStack(spacing: 4) { num(\.x, "X"); num(\.y, "Y") }
                    }
                    InspectorRow(label: "Size") {
                        HStack(spacing: 4) { num(\.w, "W"); num(\.h, "H") }
                    }
                    let inside = OEPKit.Rect.titleSafe.contains(b.rect)
                    Label(inside ? "Inside the title-safe area" : "Outside the title-safe area", systemImage: inside ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(.system(size: 11)).foregroundStyle(inside ? Theme.good : Theme.warn)
                }
                SwiftUI.Button("Delete Button", role: .destructive) { store.deleteButton(b.id, from: s.id) }.controlSize(.small)
            }
        } else {
            Text("Select a button in the viewer.").font(.system(size: 12)).foregroundStyle(Theme.text3).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func mutate(_ f: (inout MenuButton) -> Void) {
        store.updateButton(screen: store.selectedScreenID, button: store.selectedButtonID, coalesce: "btn-\(store.selectedButtonID?.uuidString ?? "")", f)
    }

    func bind<V>(_ kp: WritableKeyPath<MenuButton, V>) -> Binding<V> {
        Binding(get: { store.selectedButton![keyPath: kp] }, set: { v in mutate { $0[keyPath: kp] = v } })
    }

    func num(_ kp: WritableKeyPath<MenuButton, Double>, _ hint: String) -> some View {
        TextField(hint, value: bind(kp), format: .number.precision(.fractionLength(0))).frame(width: 58).font(.system(size: 12).monospacedDigit())
    }

    func focusPicker(_ d: Direction, _ s: MenuScreen, _ b: MenuButton) -> some View {
        Picker("", selection: Binding(get: { b.link(d) }, set: { v in mutate { $0.setLink(d, v) } })) {
            Text("\(arrow(d)) none").tag(UUID?.none)
            ForEach(s.buttons.filter { $0.id != b.id }) { o in Text("\(arrow(d)) \(o.label)").tag(Optional(o.id)) }
        }
        .labelsHidden().controlSize(.small)
    }

    func arrow(_ d: Direction) -> String { switch d { case .up: "↑"; case .down: "↓"; case .left: "←"; case .right: "→" } }
}

/// Picks an action and its target.
struct ActionEditor: View {
    @Binding var action: ButtonAction
    let project: StudioProject
    var onlyNavigation = false

    var body: some View {
        let kinds: [ButtonAction.Kind] = onlyNavigation ? [.goto, .back] : ButtonAction.Kind.allCases
        VStack(alignment: .leading, spacing: 8) {
            InspectorRow(label: onlyNavigation ? "Screen" : "Do") {
                Picker("", selection: Binding(get: { action.kind }, set: { k in action = defaultAction(for: k) })) {
                    ForEach(kinds) { Text($0.rawValue).tag($0) }
                }.labelsHidden()
            }
            switch action {
            case .goto(let id):
                InspectorRow(label: "Screen") { screenPicker(id) { action = .goto($0) } }
            case .play(let t, let ch):
                InspectorRow(label: "Title") { titlePicker(t) { action = .play($0, chapter: nil) } }
                if let title = project.titleItem(t), !title.chapters.isEmpty {
                    InspectorRow(label: "Start at") {
                        Picker("", selection: Binding(get: { ch }, set: { action = .play(t, chapter: $0) })) {
                            Text("Beginning").tag(Int?.none)
                            ForEach(Array(title.chapters.sorted { $0.start < $1.start }.enumerated()), id: \.offset) { i, c in Text("\(i + 1) · \(c.name)").tag(Optional(i)) }
                        }.labelsHidden()
                    }
                }
            case .resume(let t):
                InspectorRow(label: "Title") { titlePicker(t) { action = .resume($0) } }
            case .playAll(let g):
                InspectorRow(label: "Group") {
                    Picker("", selection: Binding(get: { g }, set: { action = .playAll($0) })) {
                        ForEach(project.groups) { Text($0.name).tag($0.id) }
                        ForEach(project.seasons) { Text($0.name).tag($0.id) }
                    }.labelsHidden()
                }
            case .setAudio(let t, let tr):
                InspectorRow(label: "Title") { titlePicker(t) { action = .setAudio(title: $0, track: tr) } }
                InspectorRow(label: "Track") {
                    Picker("", selection: Binding(get: { tr }, set: { action = .setAudio(title: t, track: $0) })) {
                        ForEach(project.titleItem(t)?.audioIDs ?? [], id: \.self) { Text(project.mediaItem($0)?.displayName ?? "?").tag($0) }
                    }.labelsHidden()
                }
            case .setSubtitles(let t, let tr):
                InspectorRow(label: "Title") { titlePicker(t) { action = .setSubtitles(title: $0, track: tr) } }
                InspectorRow(label: "Track") {
                    Picker("", selection: Binding(get: { tr }, set: { action = .setSubtitles(title: t, track: $0) })) {
                        Text("Off").tag(UUID?.none)
                        ForEach(project.titleItem(t)?.subtitleIDs ?? [], id: \.self) { Text(project.mediaItem($0)?.displayName ?? "?").tag(Optional($0)) }
                    }.labelsHidden()
                }
            case .openGallery(let g):
                InspectorRow(label: "Gallery") {
                    Picker("", selection: Binding(get: { g }, set: { action = .openGallery($0) })) { ForEach(project.galleries) { Text($0.name).tag($0.id) } }.labelsHidden()
                }
            case .openDocument(let d):
                InspectorRow(label: "Document") {
                    Picker("", selection: Binding(get: { d }, set: { action = .openDocument($0) })) { ForEach(project.documents) { Text($0.displayName).tag($0.id) } }.labelsHidden()
                }
            case .none, .back:
                EmptyView()
            }
        }
    }

    func screenPicker(_ id: UUID, set: @escaping (UUID) -> Void) -> some View {
        Picker("", selection: Binding(get: { id }, set: set)) { ForEach(project.screens) { Text($0.name).tag($0.id) } }.labelsHidden()
    }

    func titlePicker(_ id: UUID, set: @escaping (UUID) -> Void) -> some View {
        Picker("", selection: Binding(get: { id }, set: set)) { ForEach(project.titles) { Text($0.name).tag($0.id) } }.labelsHidden()
    }

    func defaultAction(for k: ButtonAction.Kind) -> ButtonAction {
        let t = project.features.first?.id ?? project.titles.first?.id
        switch k {
        case .none: return .none
        case .back: return .back
        case .goto: return project.screens.first.map { .goto($0.id) } ?? .none
        case .play: return t.map { .play($0, chapter: nil) } ?? .none
        case .resume: return t.map { .resume($0) } ?? .none
        case .playAll: return (project.groups.first?.id ?? project.seasons.first?.id).map { .playAll($0) } ?? .none
        case .setAudio:
            if let f = project.titles.first(where: { !$0.audioIDs.isEmpty }) { return .setAudio(title: f.id, track: f.audioIDs[0]) }
            return .none
        case .setSubtitles: return t.map { .setSubtitles(title: $0, track: project.titleItem($0)?.subtitleIDs.first) } ?? .none
        case .openGallery: return project.galleries.first.map { .openGallery($0.id) } ?? .none
        case .openDocument: return project.documents.first.map { .openDocument($0.id) } ?? .none
        }
    }
}

// MARK: - Screen

struct ScreenInspector: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        if let p = store.project, let s = store.selectedScreen {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    TextField("", text: bind(\.name)).font(.system(size: 15, weight: .semibold)).textFieldStyle(.plain)
                    Text("Screen · \(s.buttons.count) buttons\(s.id == p.homeScreenID ? " · home" : "")").font(.system(size: 11.5)).foregroundStyle(Theme.text3)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Look")
                    InspectorRow(label: "Template") {
                        Picker("", selection: Binding(get: { s.template.kind }, set: { k in
                            store.updateScreen(s.id) { sc in
                                var t = k.defaults; t.titleSize = sc.template.titleSize; t.layout = sc.template.layout
                                sc.template = t; sc.buttonStyle = k.buttonLook
                            }
                        })) { ForEach(TemplateKind.allCases) { Text($0.displayName).tag($0) } }.labelsHidden()
                    }
                    InspectorRow(label: "Title") { TextField("", text: bind(\.titleText)) }
                    InspectorRow(label: "Subtitle") { TextField("", text: bind(\.subtitleText)) }
                    InspectorRow(label: "Title font") {
                        Picker("", selection: bind(\.template.titleFont)) { ForEach(MenuFonts.title, id: \.name) { Text($0.display).tag($0.name) } }.labelsHidden()
                    }
                    InspectorRow(label: "Title size") { Slider(value: bind(\.template.titleSize), in: 48...220) }
                    InspectorRow(label: "Colours") {
                        HStack {
                            ColorPicker("", selection: color(\.template.accent)).labelsHidden()
                            ColorPicker("", selection: color(\.template.secondary)).labelsHidden()
                            ColorPicker("", selection: color(\.template.titleColor)).labelsHidden()
                        }
                    }
                    InspectorRow(label: "Push-in") { Slider(value: bind(\.template.pushIn), in: 0...1) }
                    InspectorRow(label: "Particles") { Slider(value: bind(\.template.particles), in: 0...1) }
                    InspectorRow(label: "Film grain") { Slider(value: bind(\.template.grain), in: 0...1) }
                    InspectorRow(label: "Background") {
                        Picker("", selection: bind(\.backgroundMediaID)) {
                            Text("Template").tag(UUID?.none)
                            ForEach(p.media.filter { $0.kind == .video || $0.kind == .image }) { Text($0.displayName).tag(Optional($0.id)) }
                        }.labelsHidden()
                    }
                    Toggle("Draw the title over the background", isOn: bind(\.template.drawTitle)).font(.system(size: 12))
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Buttons")
                    InspectorRow(label: "Layout") {
                        Picker("", selection: Binding(get: { s.template.layout }, set: { l in
                            store.updateScreen(s.id) { $0.template.layout = l }; store.arrangeButtons(s.id, layout: l); store.autoFocus(s.id)
                        })) { ForEach(ButtonLayout.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                    }
                    InspectorRow(label: "Text size") { Slider(value: bind(\.buttonStyle.fontSize), in: 24...72) }
                    InspectorRow(label: "Weight") {
                        Picker("", selection: bind(\.buttonStyle.weight)) { Text("Regular").tag(400); Text("Medium").tag(500); Text("Semibold").tag(600); Text("Bold").tag(700) }.labelsHidden()
                    }
                    InspectorRow(label: "States") {
                        HStack(spacing: 6) {
                            statePreview(s, .normal, "Normal"); statePreview(s, .focused, "Focused"); statePreview(s, .activated, "Activated")
                        }
                    }
                    InspectorRow(label: "Colours") {
                        HStack {
                            ColorPicker("", selection: color(\.buttonStyle.normal)).labelsHidden().help("Normal text")
                            ColorPicker("", selection: color(\.buttonStyle.focusedText)).labelsHidden().help("Focused text")
                            ColorPicker("", selection: color(\.buttonStyle.focusedFill)).labelsHidden().help("Focused fill")
                            ColorPicker("", selection: color(\.buttonStyle.focusRing)).labelsHidden().help("Focus ring")
                        }
                    }
                    InspectorRow(label: "Default focus") {
                        Picker("", selection: bind(\.defaultFocusID)) {
                            Text("First button").tag(UUID?.none)
                            ForEach(s.buttons) { Text($0.label).tag(Optional($0.id)) }
                        }.labelsHidden()
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Motion and sound")
                    InspectorRow(label: "Intro") { Stepper(value: bind(\.introLength), in: 0...15, step: 0.5) { Text("\(s.introLength, specifier: "%.1f") s").monospacedDigit() } }
                    InspectorRow(label: "Loop") { Stepper(value: bind(\.loopLength), in: 4...60, step: 1) { Text("\(s.loopLength, specifier: "%.0f") s").monospacedDigit() } }
                    InspectorRow(label: "Buttons at") { Stepper(value: bind(\.buttonsAppearAt), in: 0...15, step: 0.5) { Text("\(s.buttonsAppearAt, specifier: "%.1f") s").monospacedDigit() } }
                    InspectorRow(label: "Music") {
                        Picker("", selection: bind(\.musicID)) {
                            Text("None").tag(UUID?.none)
                            ForEach(p.media.filter { $0.kind == .audio }) { Text($0.displayName).tag(Optional($0.id)) }
                        }.labelsHidden()
                    }
                    InspectorRow(label: "Transition in") {
                        Picker("", selection: bind(\.transition)) { ForEach(NavTransition.Kind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.labelsHidden()
                    }
                }
                let issues = store.issues(forScreen: s.id)
                if !issues.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel("Checks")
                        ForEach(issues) { IssueRow(issue: $0) }
                    }
                }
                HStack {
                    if s.id != p.homeScreenID { SwiftUI.Button("Make Home") { store.update { $0.homeScreenID = s.id } }.controlSize(.small) }
                    SwiftUI.Button("Delete Screen", role: .destructive) { store.deleteScreen(s.id) }.controlSize(.small)
                }
            }
        } else {
            Text("Select a menu screen.").font(.system(size: 12)).foregroundStyle(Theme.text3)
        }
    }

    func bind<V>(_ kp: WritableKeyPath<MenuScreen, V>) -> Binding<V> {
        Binding(get: { store.selectedScreen![keyPath: kp] },
                set: { v in store.updateScreen(store.selectedScreenID, coalesce: "screen-\(kp.hashValue)") { $0[keyPath: kp] = v } })
    }

    func color(_ kp: WritableKeyPath<MenuScreen, RGBA>) -> Binding<Color> {
        Binding(get: { Color(store.selectedScreen![keyPath: kp]) },
                set: { v in store.updateScreen(store.selectedScreenID, coalesce: "colour-\(kp.hashValue)") { $0[keyPath: kp] = RGBA(v) } })
    }

    func statePreview(_ s: MenuScreen, _ st: ButtonFace.FaceState, _ name: String) -> some View {
        VStack(spacing: 3) {
            ZStack {
                TemplateBackground(screen: s, time: s.totalLength).opacity(0.9)
                ButtonFace(label: "Play", look: ButtonFace.Look(s.buttonStyle), state: st, scale: 0.42).padding(4)
            }
            .frame(height: 34).clipShape(RoundedRectangle(cornerRadius: 5))
            Text(name).font(.system(size: 10)).foregroundStyle(Theme.text3)
        }
    }
}

// MARK: - Edition

struct EditionInspector: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        if let p = store.project {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Edition")
                    InspectorRow(label: "Title") { TextField("", text: bind(\.title)) }
                    InspectorRow(label: "Kind") {
                        Picker("", selection: bind(\.kind)) { ForEach(Edition.Kind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.labelsHidden()
                    }
                    InspectorRow(label: "Year") {
                        TextField("", value: Binding(get: { p.year ?? 0 }, set: { v in store.update(coalesce: "year") { $0.year = v == 0 ? nil : v } }), format: .number.grouping(.never)).frame(width: 70)
                    }
                    InspectorRow(label: "Language") {
                        Picker("", selection: bind(\.language)) {
                            Text("English").tag("en"); Text("Nederlands").tag("nl"); Text("Français").tag("fr"); Text("Deutsch").tag("de")
                        }.labelsHidden()
                    }
                    InspectorRow(label: "Poster") {
                        Picker("", selection: bind(\.posterMediaID)) {
                            Text("None").tag(UUID?.none)
                            ForEach(p.media.filter { $0.kind == .image }) { Text($0.displayName).tag(Optional($0.id)) }
                        }.labelsHidden()
                    }
                    InspectorRow(label: "First play") {
                        Picker("", selection: bind(\.firstPlayTitleID)) {
                            Text("Straight to the menu").tag(UUID?.none)
                            ForEach(p.titles) { Text($0.name).tag(Optional($0.id)) }
                        }.labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Synopsis").font(.system(size: 12)).foregroundStyle(Theme.text2)
                        TextEditor(text: bind(\.synopsis)).font(.system(size: 12)).frame(height: 80).scrollContentBackground(.hidden).background(Theme.field)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Profile")
                    Picker("", selection: bind(\.profile)) {
                        Text("Baseline: plays everywhere").tag(Profile.baseline)
                        Text("Enhanced: 4K, HDR, AV1, 360°").tag(Profile.enhanced)
                    }
                    .pickerStyle(.radioGroup).labelsHidden()
                }
            }
        }
    }

    func bind<V>(_ kp: WritableKeyPath<StudioProject, V>) -> Binding<V> {
        Binding(get: { store.project![keyPath: kp] }, set: { v in store.update(coalesce: "edition-\(kp.hashValue)") { $0[keyPath: kp] = v } })
    }
}
