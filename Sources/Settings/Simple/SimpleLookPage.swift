import AppKit
import SwiftUI

// MARK: - Look
//
// The desktop as it is, large; under it what to choose from, as pictures
// (`LookTab`); beside it the few settings that go with that choice.

@MainActor
struct SimpleLookPage: View {
    @Binding var tab: LookTab
    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    let open: (SettingsPage) -> Void
    @ObservedObject private var store = LookStore.shared
    @ObservedObject private var styles = LyricStyles.shared
    @StateObject private var importer = WallpaperImporter()
    @Model(\.settings) private var settings
    @Model(\.nowPlaying) private var playing
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lookFloatingOptions) private var floatingOverride
    @State private var naming: LookNaming?
    /// Just the wallpaper (`WallpaperOnly`): backgrounds and their colours, nothing of lyrics.
    @ObservedObject private var alone = WallpaperOnly.shared
    /// What is being chosen: only backgrounds with the wallpaper alone.
    private var shown: LookTab { alone.isOn ? .background : tab }

    private var floating: FloatingLyricsOptions { floatingOverride ?? .shared }

    static let inspectorWidth: CGFloat = 268
    static let padding: CGFloat = 22
    static let columns = 4

    var body: some View {
        HStack(spacing: 0) {
            canvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.studio(.window))
                .focusSection()
            inspector
                .frame(width: Self.inspectorWidth)
                .frame(maxHeight: .infinity)
                .background(Color.studio(.sidebar))
                .focusSection()
        }
        .sheet(item: $naming) { request in
            LookNameSheet(request: request, taken: Set(store.looks.filter { $0.id != request.lookID }.map { $0.name.lowercased() })) { name in
                if let id = request.lookID { store.rename(id, to: name) } else { store.saveCurrent(as: name) }
            }
        }
        // The picture is the picked monitor's shape.
        .onAppear { previewDisplay.show(display: styles.editingDisplay) }
        .onChange(of: styles.editingDisplay) { _, display in previewDisplay.show(display: display) }
    }

    /// The picture's size: as wide as there is room for, leaving the tiles
    /// at least a row and a half.
    static func pictureSize(canvas: CGSize, aspect: CGFloat) -> CGSize {
        let width = max(1, canvas.width - padding * 2), room = max(120, canvas.height - 330)
        let height = min(width / max(0.2, aspect), room)
        return CGSize(width: (height * aspect).rounded(.down), height: height.rounded(.down))
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let size = previewDisplay.size, picture = Self.pictureSize(canvas: proxy.size, aspect: size.width / max(1, size.height))
            VStack(spacing: 0) {
                // On two rows where a monitor's name, both kinds of lyrics
                // and the buttons are too long for one.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { SimpleMonitorMenu(floating: floating); Spacer(minLength: 8); lookButtons }
                        .frame(height: 30)
                    VStack(alignment: .leading, spacing: 6) {
                        SimpleMonitorMenu(floating: floating).frame(height: 30)
                        HStack(spacing: 8) { lookButtons }.frame(height: 30)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 14)
                .padding(.bottom, 12)
                LookPicture(object: shown.object, select: { if !alone.isOn { tab = LookTab($0) } }, previewDisplay: previewDisplay, floating: floating)
                    .frame(width: picture.width, height: picture.height)
                    .overlay(alignment: .topLeading) { LookStateChip() }
                if alone.isOn {
                    WallpaperColourTiles(alone: alone).padding(.vertical, 14)
                } else {
                    CanvasSegments(title: "Choose", selection: $tab, options: LookTab.allCases.map { ($0, $0.title) })
                        .frame(height: 54)
                }
                if !alone.isOn, AutomationStatusBanner.content(for: playing) != nil {
                    AutomationStatusBanner().padding(.bottom, 12)
                }
                let width = max(1, proxy.size.width - Self.padding * 2 - 8)
                ScrollViewReader { reader in
                    ScrollView {
                        tiles(width: width)
                            .frame(width: width, alignment: .leading)
                            .padding(4)
                            .padding(.bottom, 18)
                            .id(shown)
                            .transition(.opacity)
                    }
                    .scrollIndicators(.automatic)
                    .frame(maxHeight: .infinity)
                    // The one in use shows first, however far down it is.
                    .onAppear { if let chosen { reader.scrollTo(chosen, anchor: .center) } }
                    .onChange(of: tab) { _, _ in if let chosen { DispatchQueue.main.async { reader.scrollTo(chosen, anchor: .center) } } }
                }
            }
            .padding(.horizontal, Self.padding)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: tab)
    }

    @ViewBuilder private var lookButtons: some View {
        if !alone.isOn {
            Button { store.surprise(undoManager: undoManager) } label: { Label("Surprise me", systemImage: "shuffle") }
                .buttonStyle(SimpleButtonStyle())
                .help("A layout, a background and a font at random. Edit › Undo brings yours back.")
            Button { naming = LookNaming(kind: .save, name: LooksSection.defaultName(for: store.currentLook, in: store.looks)) } label: { Label("Save look", systemImage: "plus") }
                .buttonStyle(SimpleButtonStyle(main: true))
                .help("Keep this layout, background and font as a look of your own")
        }
    }

    /// The tile of what is in use, by the id its grid gives it.
    private var chosen: String? {
        switch shown {
        case .ready: return store.current
        case .lyrics: return settings.lyricComposition?.rawValue ?? "mix"
        case .background: return BackgroundChoice.chosen(in: settings).id
        case .text: return nil
        }
    }

    @ViewBuilder private func tiles(width: CGFloat) -> some View {
        switch shown {
        case .ready: ReadyLookTiles(width: width, store: store, naming: $naming)
        case .lyrics: SimpleLayoutTiles(width: width)
        case .background: BackgroundTiles(width: width, importer: importer, desktopPicture: previewDisplay.desktopPicture)
        case .text: TypefaceTiles(columns: Self.columns, tileHeight: 62, width: width)
        }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let notice = settings.powerSavingNotice { SimplePowerNote(notice: notice, open: { open(.performance) }) }
                    switch shown {
                    case .ready: ReadyControls()
                    case .lyrics: LyricControls()
                    case .background: BackgroundControls(importer: importer)
                    case .text: TextControls()
                    }
                }
                .toggleStyle(SimpleToggleStyle())
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 16)
                .holdsColumnWidth()
                .id(shown)
            }
            .scrollIndicators(.never)
            MoreInAdvanced { open(shown.object.page) }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
        }
    }
}

/// A label with its switch at the end of the line, as wide as the column.
struct SimpleToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.label
                .font(LunalyrDesign.Studio.TypeScale.row).foregroundStyle(Color.studio(.ink))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Color.studio(.accent))
        }
        .frame(minHeight: 24)
    }
}

/// A heading in the column beside the picture.
private struct ControlsTitle: View {
    let title: String
    var first = false
    init(_ title: String, first: Bool = false) { self.title = title; self.first = first }
    var body: some View {
        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.ink)).padding(.top, first ? 0 : 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Over the picture: the wallpaper is paused, or mirroring hides the lyrics.
struct LookStateChip: View {
    @Model(\.extras) private var extras
    var body: some View {
        if WallpaperStateNote.state(paused: extras.wallpaperPaused, hiddenByMirroring: extras.hiddenByMirroring) != nil {
            WallpaperStateNote()
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(Color.studio(.popover)))
                .overlay(Capsule().strokeBorder(Color.studio(.separator)))
                .padding(10)
        }
    }
}

/// What power saving is showing instead, in a line.
private struct SimplePowerNote: View {
    let notice: Settings.PowerSavingNotice
    let open: () -> Void
    @Model(\.settings) private var settings
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label { Text(notice.message) } icon: { Image(systemName: "leaf.fill").foregroundStyle(Color.studio(.success)) }
                .labelStyle(CaptionLabelStyle())
            HStack(spacing: 8) {
                Button(notice.constraint.overrideTitle) { settings.overridePowerSaving(notice.constraint) }
                Button("Battery…", action: open)
            }
            .controlSize(.small)
        }
        .padding(.bottom, 6)
    }
}

// MARK: - Which monitor

/// Which monitor the page is about, and, when it shows lyrics both on the
/// desktop and over windows, which of the two.
@MainActor
struct SimpleMonitorMenu: View {
    @ObservedObject var floating: FloatingLyricsOptions
    @ObservedObject private var styles = LyricStyles.shared
    @State private var screens = FloatingDisplayChoice.connected()
    @Environment(\.undoManager) private var undoManager

    private var editing: String { styles.editingDisplay }
    static let every = "All monitors"

    var body: some View {
        HStack(spacing: 8) {
            if screens.count > 1 {
                Menu {
                    Picker("Monitor", selection: Binding(get: { styles.sameEverywhere ? "" : editing }, set: pick)) {
                        Text(Self.every).tag("")
                        ForEach(screens, id: \.key) { Text($0.name).tag($0.key) }
                    }
                    .pickerStyle(.inline)
                } label: { ThemedPopUpLabel(styles.sameEverywhere ? Self.every : MonitorBar.name(of: editing, among: screens)) }
                    .menuStyle(.button).buttonStyle(ThemedPopUpButtonStyle()).menuIndicator(.hidden)
                    // (A monitor's long name is cut short before it runs under the settings.)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("One look for every monitor, or a look of its own for each")
                    .accessibilityLabel("Monitor")
                    .accessibilityValue(styles.sameEverywhere ? Self.every : MonitorBar.name(of: editing, among: screens))
            }
            if floating.choice(for: editing) == .both {
                CanvasSegments(title: "Lyrics to change", selection: $floating.surface, options: [(.desktop, "Desktop"), (.floating, "Floating")], small: true)
                    .help("The lyrics on the desktop and the ones over your windows each have a look of their own")
            }
        }
        .onAppear(perform: follow)
        .onChange(of: floating.choice(for: editing)) { _, _ in follow() }
        .onChange(of: editing) { _, _ in follow() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in screens = FloatingDisplayChoice.connected() }
    }

    /// A monitor that shows one kind of lyrics has only that one to change.
    private func follow() {
        if let implied = MonitorBar.impliedStyle(floating.choice(for: editing)), floating.surface != implied { floating.surface = implied }
    }
    /// (Undo steps for the monitor left would change this one's look.)
    private func pick(_ key: String) {
        undoManager?.removeAllActions()
        if key.isEmpty { styles.setSameEverywhere(true); return }
        if styles.sameEverywhere { styles.setSameEverywhere(false) }
        if key != editing { styles.edit(display: key) }
    }
}

// MARK: - Tiles

/// The looks to start from, then the person's own. Each is its layout, as
/// it was recorded.
@MainActor
struct ReadyLookTiles: View {
    let width: CGFloat
    @ObservedObject var store: LookStore
    @Binding var naming: LookNaming?
    @Environment(\.undoManager) private var undoManager
    @State private var message: String?
    @State private var addingCode = false
    @State private var deleting: Look?

    /// Its own, the ready-made ones, and an older ready-made one while it is
    /// the look in use.
    private var looks: [Look] { Look.ready + store.looks.filter { look in !Look.ready.contains { $0.id == look.id } && (!look.isBuiltIn || look.id == store.current) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SimpleTileGrid(items: looks, width: width) { look, size in
                ChoiceTile(name: look.name, chosen: store.current == look.id, size: size, radius: 9, nameFont: 12, hint: look.summary,
                           spokenName: store.current == look.id ? store.displayName : look.name, action: { store.apply(look, undoManager: undoManager) }) {
                    LookTilePicture(look: look)
                }
                .contextMenu {
                    if !look.isBuiltIn {
                        Button("Rename…") { naming = LookNaming(kind: .rename, name: look.name, lookID: look.id) }
                        Button("Delete…") { deleting = look }
                        Divider()
                    }
                    LookShareMenuItems(look: look, store: store, addCode: { addingCode = true }) { message = $0 }
                }
            }
            .modifier(LookDropTarget(store: store) { message = $0 })
            LookShareCaption(message: $message)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ready-made looks")
        .sheet(isPresented: $addingCode) { LookCodeSheet { message = LookSharing.importCode($0, into: store) } }
        .confirmationDialog("Delete the look “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let look = deleting { store.delete(look.id) }; deleting = nil }
        } message: { Text("Your settings stay as they are.") }
    }
}

/// Four to a row, however many rows.
struct SimpleTileGrid<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    let width: CGFloat
    var ratio: CGFloat = 0.6
    @ViewBuilder let tile: (Item, CGSize) -> Tile
    var body: some View {
        let size = ChoiceGridMetrics.tile(count: SimpleLookPage.columns, ratio: ratio, width: width, gap: 14)
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(ChoiceGridMetrics.rows(items, count: SimpleLookPage.columns).enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 14) { ForEach(row) { item in tile(item, size).id(item.id) } }
            }
        }
    }
}

private struct SimpleLayoutTiles: View {
    struct Layout: Identifiable { let layout: LyricComposition?; var id: String { layout?.rawValue ?? "mix" } }
    let width: CGFloat
    @Model(\.settings) private var settings
    var body: some View {
        SimpleTileGrid(items: LookChoices.layouts.map(Layout.init), width: width) { item, size in
            ChoiceTile(name: item.layout?.title ?? "A mix", chosen: settings.lyricComposition == item.layout && (item.layout != nil || settings.takesTurns), size: size, radius: 9, nameFont: 12,
                       hint: item.layout?.detail ?? WorkspaceCopy.automaticLayoutDetail, action: { settings.layoutChoice = item.layout }) {
                if let layout = item.layout { LayoutPictureTile(composition: layout) } else { MixPicture() }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Layout")
    }
}

/// Everything that can be behind the lyrics, in one list: what a person
/// would call it, and every visualiser by its own picture.
enum BackgroundChoice: Hashable, Identifiable {
    case mode(Settings.BackgroundMode)
    case scene(WallpaperScene)

    static let plain: [BackgroundChoice] = [.mode(.colourOnly), .mode(.musicVideo), .mode(.custom), .mode(.desktop)]
    static let others: [BackgroundChoice] = [.mode(.pattern), .mode(.auto)]
    static let scenes: [BackgroundChoice] = WallpaperScene.all.map(BackgroundChoice.scene)

    var id: String {
        switch self {
        case .mode(let mode): return "mode." + mode.rawValue
        case .scene(let scene): return scene.id
        }
    }
    var title: String {
        switch self {
        case .mode(.colourOnly): return "Album colours"
        case .mode(.custom): return "My picture or video"
        case .mode(.desktop): return "My Mac’s wallpaper"
        case .mode(.pattern): return "Moving lines"
        case .mode(.auto): return "A mix"
        case .mode(let mode): return mode.title
        case .scene(let scene): return scene.title
        }
    }
    var detail: String {
        switch self {
        case .mode(let mode): return mode.summary
        case .scene(let scene): return scene.detail
        }
    }
    @MainActor func isChosen(in settings: Settings) -> Bool {
        switch self {
        case .mode(let mode): return settings.backgroundMode == mode
        case .scene(let scene): return settings.backgroundMode.listed == .visualizer && settings.scene == scene
        }
    }
    @MainActor static func chosen(in settings: Settings) -> BackgroundChoice {
        settings.backgroundMode.listed == .visualizer ? .scene(settings.scene) : .mode(settings.backgroundMode)
    }
}

/// A visualiser's recorded still (320 x 200), `Scene-<name>.jpg`.
@MainActor
enum SceneStill {
    private static var cache: [String: NSImage?] = [:]
    static func image(_ scene: WallpaperScene) -> NSImage? {
        switch scene {
        case .perSong: return nil
        case .album(let style): return image(style.rawValue)
        case .sound(let style): return image(style.rawValue)
        }
    }
    static func image(_ name: String) -> NSImage? {
        if let known = cache[name] { return known }
        let url = Bundle.main.url(forResource: "Scene-" + name, withExtension: "jpg") ?? Bundle.main.url(forResource: "Scene-" + name, withExtension: "jpg", subdirectory: "Scenes")
        let image = url.flatMap(NSImage.init(contentsOf:)); cache[name] = image; return image
    }
}

struct ScenePicture: View {
    let scene: WallpaperScene
    private static let mixed: [ShaderStyle] = [.lightTrails, .jellyfish, .blocks, .nebula]
    var body: some View {
        if let still = SceneStill.image(scene) {
            OnboardingStillView(image: still)
        } else {
            GeometryReader { proxy in
                VStack(spacing: 1) { ForEach(0..<2, id: \.self) { row in HStack(spacing: 1) { ForEach(0..<2, id: \.self) { column in
                    if let still = SceneStill.image(Self.mixed[row * 2 + column].rawValue) { OnboardingStillView(image: still).frame(width: (proxy.size.width - 1) / 2, height: (proxy.size.height - 1) / 2).clipped() }
                } } } }
            }
            .background(Color.black)
        }
    }
}

@MainActor
private struct BackgroundTiles: View {
    let width: CGFloat
    @ObservedObject var importer: WallpaperImporter
    let desktopPicture: NSImage?
    @Model(\.settings) private var settings
    @Model(\.nowPlaying) private var playing
    @State private var palette = ArtworkPalette.neutral
    @ObservedObject private var alone = WallpaperOnly.shared

    @ViewBuilder var body: some View {
        if alone.isOn {
            // Nothing here needs a song.
            VStack(alignment: .leading, spacing: 16) { grid(BackgroundChoice.aloneScenes); grid(BackgroundChoice.alonePlain) }
                .accessibilityElement(children: .contain).accessibilityLabel("Background")
        } else { all }
    }

    private var all: some View {
        VStack(alignment: .leading, spacing: 16) {
            grid(BackgroundChoice.plain)
            Text("Moves with the music").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
            grid(BackgroundChoice.scenes)
            Text("Others").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
            grid(BackgroundChoice.others)
        }
        .task(id: playing.currentTrackArtwork.map(ObjectIdentifier.init)) { palette = ArtworkPalette.of(playing.currentTrackArtwork) }
        .accessibilityElement(children: .contain).accessibilityLabel("Background")
    }

    private func grid(_ choices: [BackgroundChoice]) -> some View {
        SimpleTileGrid(items: choices, width: width) { choice, size in
            ChoiceTile(name: alone.isOn ? choice.aloneTitle : choice.title, chosen: choice.isChosen(in: settings), size: size, radius: 9, nameFont: 12, hint: choice.detail, action: { choose(choice) }) {
                switch choice {
                case .mode(.colourOnly) where alone.isOn: WallpaperColourSwatch(colours: alone.colours)
                case .mode(let mode):
                    WallpaperTypePicture(mode: mode, palette: playing.current == nil ? ChoicePalette.sample : palette, cover: playing.currentTrackArtwork, desktopPicture: desktopPicture)
                case .scene(let scene): ScenePicture(scene: scene)
                }
            }
        }
    }
    private func choose(_ choice: BackgroundChoice) {
        switch choice {
        case .mode(let mode): WallpaperTypeChoices.choose(mode, settings: settings, chooseImport: { importer.choose(into: settings) })
        case .scene(let scene): settings.scene = scene
        }
    }
}

// MARK: - Beside the picture

/// The layout the word controls are kept for (`Settings.wordControlsKey`).
@MainActor private func wordStyle(_ s: Settings) -> LyricComposition { s.lyricComposition ?? .scattered }

@MainActor
private struct EntranceMenu: View {
    @Model(\.settings) private var s
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let style = wordStyle(s)
        ChoiceMenu("Word entrance", selection: Binding(get: { s.arrival(in: style) }, set: { s.wordArrivalByStyle[s.wordControlsKey] = $0.rawValue }), selectedTitle: \.title) {
            ForEach(EntranceSupport.groups(EntranceSupport.menuChoices(in: s.lyricComposition, selected: s.arrival(in: style))), id: \.title) { group in
                Section(group.title) { ForEach(group.choices) { Text(EntranceSupport.menuTitle($0, in: s.lyricComposition)).tag($0) } }
            }
        }
        if reduceMotion { InspectorCaption(WorkspaceCopy.reduceMotionEntrances) }
    }
}

private struct SizeSlider: View {
    @Model(\.settings) private var s
    @Environment(\.lookFloatingOptions) private var floatingOverride
    var body: some View { SizeSliderRow(floating: floatingOverride ?? .shared) }
}
/// The size of the lyrics being changed: a share on the desktop, points in
/// the floating window.
private struct SizeSliderRow: View {
    @ObservedObject var floating: FloatingLyricsOptions
    @Model(\.settings) private var s
    var body: some View {
        if floating.isFloating {
            ValueSlider("Lyric size", value: $floating.textSize, in: FloatingLyricsOptions.textSizeRange, step: 1, format: { "\(Int($0.rounded())) pt" })
        } else {
            ValueSlider("Lyric size", value: $s.lyricScale, in: LyricSizeDrag.range, step: 0.01, format: SettingsFormat.percent)
        }
    }
}
private struct DarknessSlider: View {
    @Model(\.settings) private var s
    var body: some View { ValueSlider("Background darkness", value: $s.scrimStrength, in: s.scrimRange, step: 0.01, format: SettingsFormat.percent) }
}

/// Ready-made: the look taken apart, and who it is kept for.
@MainActor
private struct ReadyControls: View {
    @Model(\.settings) private var s
    @AppStorage(LyricLayoutRotation.enabledKey) private var rotates = true

    var body: some View {
        ControlsTitle("Change this look", first: true)
        ChoiceMenu("Layout", selection: $s.layoutChoice, selectedTitle: { $0?.title ?? LyricMix.title(s.lyricMix) ?? "A mix" }) {
            Text("A mix").tag(LyricComposition?.none)
            LyricCompositionOptions()
        }
        ChoiceMenu("Background", selection: Binding(get: { BackgroundChoice.chosen(in: s) }, set: { choice in
            switch choice { case .mode(let mode): s.backgroundMode = mode; case .scene(let scene): s.scene = scene }
        }), selectedTitle: \.title) {
            ForEach(BackgroundChoice.plain.filter { $0 != .mode(.custom) || CustomWallpaperStore.isAvailable(s.customWallpaperPath) }) { Text($0.title).tag($0) }
            Section("Moves with the music") { ForEach(BackgroundChoice.scenes) { Text($0.title).tag($0) } }
            Section("Others") { ForEach(BackgroundChoice.others) { Text($0.title).tag($0) } }
        }
        ChoiceMenu("Font", selection: Binding(get: { s.fontChoice }, set: { s.selectFontChoice($0) }), selectedTitle: { LookChoices.shortName($0) }) {
            ForEach(LookChoices.typefaces.filter { !$0.takesFamily || $0 == s.fontChoice }, id: \.self) { Text(LookChoices.shortName($0)).tag($0) }
        }
        EntranceMenu()
        SizeSlider()
        DarknessSlider()
        KeepLook()
        Toggle("New look every song", isOn: Binding(get: { s.takesTurns && s.backgroundMode == .auto && rotates }, set: { on in
            if on { s.layoutChoice = nil; s.backgroundMode = .auto; rotates = true } else {
                // What shows now stays.
                s.lyricComposition = ShowingLayout.shared.layout(for: LyricStyles.shared.editingSlot) ?? .scattered
                s.scene = .perSong
            }
        }))
        .help("Each song takes the next layout, and a background to go with it")
    }
}

/// "Keep it for": this look for the song or the artist playing.
@MainActor
struct KeepLook: View {
    var titled = true
    @Model(\.styleMemory) private var memory
    @Model(\.settings) private var settings
    @Model(\.colours) private var colours
    @Model(\.nowPlaying) private var playing

    var body: some View {
        if titled { ControlsTitle("Keep it for") }
        let track = playing.current, kept = track.flatMap { memory.remembered(for: $0)?.scope }
        HStack(spacing: 8) {
            scope("This song", .song, kept, track, disabled: track == nil)
            scope("This artist", .artist, kept, track, disabled: track?.artist.isEmpty ?? true)
        }
        if track == nil { InspectorCaption("Play a song to keep a layout, colour and font for it.") }
        else if kept != nil { InspectorCaption("It shows whenever \(kept == .song ? "this song" : "this artist") plays. Press again to stop.") }
    }
    private func scope(_ title: String, _ scope: StyleMemory.Scope, _ kept: StyleMemory.Scope?, _ track: NowPlayingMonitor.Track?, disabled: Bool) -> some View {
        let on = kept == scope
        return Button { if let track { Self.toggle(scope, on: on, track: track, memory: memory, settings: settings, colours: colours) } } label: {
            HStack(spacing: 5) { if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }; Text(title) }
        }
        .buttonStyle(SimpleButtonStyle(main: on)).disabled(disabled).accessibilityAddTraits(on ? .isSelected : [])
    }
    static func toggle(_ scope: StyleMemory.Scope, on: Bool, track: NowPlayingMonitor.Track, memory: StyleMemory, settings: Settings, colours: LyricColourOptions) {
        if on { memory.forget(for: track, scope: scope); return }
        if !memory.enabled { memory.enabled = true }
        memory.remember(.init(composition: settings.lyricComposition?.rawValue ?? "automatic", colour: colours.mode.rawValue, font: settings.fontChoice.rawValue, fontFamily: settings.chosenFontFamily), for: track, scope: scope)
    }
}

/// Lyrics: how the words move, and what else shows.
@MainActor
private struct LyricControls: View {
    @Model(\.settings) private var s
    @AppStorage(LyricLayoutRotation.enabledKey) private var rotates = true
    @AppStorage(BackingVocals.settingKey) private var backing = true
    @AppStorage(LyricCreditCues.settingKey) private var credits = true

    var body: some View {
        let style = wordStyle(s)
        ControlsTitle("How words move", first: true)
        EntranceMenu()
        Toggle("Action words", isOn: $s.actionWords).help("Words like spin, fall and burn move the way they sound")
        if s.actionWords {
            ChoiceMenu("How strongly", selection: $s.actionWordStrength, selectedTitle: { (strength: ActionWordStrength) -> String in strength.title }) {
                ForEach(ActionWordStrength.allCases) { Text($0.title).tag($0) }
            }
        }
        Toggle("Little symbols", isOn: $s.wordSymbols).help("A small symbol beside words like rain, heart and fire")
        if style != .book {
            Toggle("Show next word faintly", isOn: Binding(get: { s.previewsNextWord(in: style) }, set: { s.nextWordPreviewByStyle[s.wordControlsKey] = $0 }))
        }
        if s.lyricComposition == .textMessages {
            Toggle("Picture cards", isOn: $s.messageCards).help("Lines about a place, the rain or a call arrive with a picture")
        }
        RememberedStyleNote(aspect: .layout)
        SongTitleControls()
        ControlsTitle("Shown with the lyrics")
        Toggle("Backing vocals", isOn: $backing)
        Toggle("Credits", isOn: $credits)
        Toggle("New layout every song", isOn: Binding(get: { s.takesTurns && rotates }, set: { on in
            if on { s.layoutChoice = nil; rotates = true } else { s.lyricComposition = ShowingLayout.shared.layout(for: LyricStyles.shared.editingSlot) ?? .scattered }
        }))
    }
}

/// The song's title: whether it shows, and which card, on the monitor being edited.
@MainActor
struct SongTitleControls: View {
    var first = false
    @AppStorage(OpeningTitle.settingKey) private var showsTitle = true
    @AppStorage(OpeningTitle.alwaysKey) private var keepsTitle = ShippedDefaults.openingTitleAlways

    var body: some View {
        ControlsTitle("Song title", first: first)
        Picker("Show it", selection: Binding(get: { SongTitleShowing(shows: showsTitle, keeps: keepsTitle) }, set: { choice in
            showsTitle = choice != .off; if choice != .off { keepsTitle = choice == .wholeSong }
        })) { ForEach(SongTitleShowing.allCases) { Text($0.title).tag($0) } }
            .pickerStyle(.segmented).labelsHidden().accessibilityLabel("Song title")
        if showsTitle { TitleCardPicker() }
    }
}

/// Background: what goes with the one chosen.
@MainActor
private struct BackgroundControls: View {
    @ObservedObject var importer: WallpaperImporter
    @Model(\.settings) private var s
    @Environment(\.lunalyrModels) private var models
    @ObservedObject private var video = MusicVideoController.shared
    @ObservedObject private var alone = WallpaperOnly.shared

    var body: some View {
        let choice = BackgroundChoice.chosen(in: s)
        ControlsTitle(alone.isOn ? choice.aloneTitle : choice.title, first: true)
        InspectorCaption(choice.detail).environment(\.captionFollowsControl, false)
        switch s.backgroundMode {
        case .musicVideo:
            Toggle("Find videos for me", isOn: $s.musicVideoOnline).help(MusicVideoSection.privacyCaption)
            ChoiceMenu("If there’s no video", selection: $s.musicVideoFallback, selectedTitle: \.title) {
                ForEach(Settings.BackgroundMode.musicVideoFallbacks) { Text($0.title).tag($0) }
            }
            if let note = MusicVideoController.note(for: video.status, online: s.musicVideoOnline, fallback: s.musicVideoFallback.title) { InspectorCaption(note) }
            ValueSlider("Blur", value: $s.musicVideoBlur, in: Settings.musicVideoBlurRange, step: 0.5, format: { $0 == 0 ? "Off" : "\(Int($0.rounded()))" })
        case .custom:
            Button(importer.importing ? "Importing…" : "Choose another…") { importer.choose(into: s) }.buttonStyle(SimpleButtonStyle()).disabled(importer.importing)
            InspectorCaption(WorkspaceCopy.importedFileLabel(name: s.customWallpaperName, path: s.customWallpaperPath))
        case .colourOnly where !alone.isOn:
            Toggle("Blend the album’s colours", isOn: $s.albumGradientWallpaper)
        default: EmptyView()
        }
        if let message = importer.message { WarningCaption(message) }
        // (It is there for the lyrics.)
        if !alone.isOn { DarknessSlider() }
        if s.backgroundMode != .custom, s.backgroundMode != .musicVideo, s.backgroundMode != .desktop {
            ValueSlider("Speed", value: $s.effectSpeed, in: 0.2...2, step: 0.05, format: SettingsFormat.multiplier)
            ValueSlider("Colour", value: $s.vividness, in: 0.4...1.8, step: 0.01, format: SettingsFormat.percent)
        }
        if alone.isOn {
            ControlsTitle("Moves with the music")
            Toggle("Listen to my Mac’s sound", isOn: Binding(get: { alone.hearsMusic }, set: { $0 ? models.resolved.audio.start() : models.resolved.audio.stop() }))
                .help("macOS asks once. Nothing is recorded or sent.")
            if alone.hearsMusic { AudioCaptureStatus() }
        } else {
        ControlsTitle("Start each song with")
        IntroductionPicker(titled: false)
        ControlsTitle("Album cover")
        Toggle("Use moving covers", isOn: $s.useMotionArtwork).help("Some albums on Apple Music have a moving cover")
        }
        if !alone.isOn, AudioCaptureGate.visualiserChosen(s.backgroundMode, fallback: s.musicVideoFallback) {
            ControlsTitle("Moves with the music")
            Toggle("Listen to my Mac’s sound", isOn: Binding(get: { s.audioReactiveEnabled }, set: { $0 ? models.resolved.audio.start() : models.resolved.audio.stop() }))
                .help("macOS asks once. Nothing is recorded or sent.")
            if s.audioReactiveEnabled {
                AudioCaptureStatus()
                ValueSlider("How strongly", value: $s.audioSensitivity, in: 0.3...3, step: 0.05, minimumLabel: "Gently", maximumLabel: "Wildly", format: SettingsFormat.multiplier)
            }
        }
    }
}

/// Text: its size and colours, and staying readable.
@MainActor
private struct TextControls: View {
    @Model(\.settings) private var s
    @Model(\.colours) private var colours
    @Model(\.highlightColours) private var highlight
    @Model(\.desktop) private var desktop

    var body: some View {
        ControlsTitle(LookChoices.shortName(s.fontChoice), first: true)
        SizeSlider()
        RememberedStyleNote(aspect: .font)
        ControlsTitle("Colour")
        ChoiceMenu("Words", selection: $colours.mode, selectedTitle: \.title) { ForEach(LyricColourMode.choices) { Text($0.title).tag($0) } }
        LyricColourSwatch()
        ChoiceMenu("Highlights", selection: $highlight.mode, selectedTitle: \.title) { ForEach(LyricHighlightMode.allCases) { Text($0.title).tag($0) } }
        ControlsTitle("Easy to read")
        Toggle("Shadow when it’s needed", isOn: $desktop.automaticTextBacking).help("A soft shadow behind the words on light backgrounds")
        Toggle("Shade under the menu bar", isOn: $desktop.shadesMenuBar)
        DarknessSlider()
    }
}

/// The colours of a wallpaper with no album to take them from.
@MainActor
private struct WallpaperColourTiles: View {
    @ObservedObject var alone: WallpaperOnly
    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(WallpaperColours.allCases) { colours in
                    ChoiceTile(name: colours.title, chosen: alone.colours == colours, size: CGSize(width: 82, height: 42), radius: 8, nameFont: 11, action: { alone.colours = colours }) {
                        WallpaperColourSwatch(colours: colours)
                    }
                }
            }
            .padding(4)
        }
        .scrollIndicators(.never)
        .accessibilityElement(children: .contain).accessibilityLabel("Colours")
    }
}
