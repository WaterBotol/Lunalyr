import SwiftUI

// MARK: - The panel, with the wallpaper alone
//
// Wallpaper only (`WallpaperOnly`): the background and its colours, the switch
// for moving to the music, Pause, and the way back to lyrics.

@MainActor
struct MenuBarWallpaperOnly: View {
    @ObservedObject var alone: WallpaperOnly
    @Model(\.settings) private var settings
    @Model(\.extras) private var extras
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the panel offers: every scene, then the still ones that need no song.
    static let choices: [BackgroundChoice] = BackgroundChoice.aloneScenes + BackgroundChoice.alonePlain

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                WallpaperOnlyPicture(choice: .chosen(in: settings), colours: alone.colours)
                    .frame(width: 104, height: 65)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(BackgroundChoice.chosen(in: settings).aloneTitle)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.studio(.ink)).lineLimit(1)
                    Text(extras.wallpaperPaused ? "Paused" : alone.colours.title)
                        .font(.system(size: 12)).foregroundStyle(Color.menuPanel(.secondary)).lineLimit(1)
                    Button("Next background") { next() }
                        .buttonStyle(.menuPanelMini)
                        .padding(.top, 4)
                        .help("Goes to the next background in the list")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, MenuPanel.inset)
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            MenuPanelSeparator()
            MenuPanelSubmenuRow("Background", value: BackgroundChoice.chosen(in: settings).aloneTitle) {
                Self.choices.map { choice in
                    MenuPanelMenuItem(id: choice.id, title: choice.aloneTitle, checked: choice.isChosen(in: settings)) { choice.choose(in: settings) }
                }
            }
            MenuPanelSubmenuRow("Colours", value: alone.colours.title) {
                WallpaperColours.allCases.map { colours in
                    MenuPanelMenuItem(id: "colours." + colours.rawValue, title: colours.title, checked: alone.colours == colours) { alone.colours = colours }
                }
            }
            row("Move to the music", isOn: $alone.hearsMusic)
                .help("Backgrounds move to whatever your Mac is playing. macOS asks the first time.")
            row("Pause the wallpaper", isOn: Binding(get: { extras.wallpaperPaused }, set: { on in if on != extras.wallpaperPaused { extras.toggleWallpaperPause() } }))
            MenuPanelSeparator()
            MenuPanelRow("Show lyrics too") { alone.isOn = false }
                .help("Turns Wallpaper only off: lyrics, the player and your music come back as you had them")
        }
    }

    private func row(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(MenuPanel.rowFont).foregroundStyle(Color.studio(.ink)).accessibilityHidden(true)
            Spacer(minLength: 6)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(Color.studio(.accent))
        }
        .padding(.horizontal, MenuPanel.inset)
        .frame(height: 28)
    }

    private func next() {
        let scenes = BackgroundChoice.aloneScenes, now = scenes.firstIndex { $0.isChosen(in: settings) } ?? scenes.count - 1
        scenes[(now + 1) % scenes.count].choose(in: settings)
    }
}

extension BackgroundChoice {
    /// The scenes, but for the one that is a different scene for each song.
    static let aloneScenes: [BackgroundChoice] = WallpaperScene.all.filter { $0 != .perSong }.map(BackgroundChoice.scene)
    /// What needs neither a song nor its video.
    static let alonePlain: [BackgroundChoice] = [.mode(.colourOnly), .mode(.pattern), .mode(.custom)]

    /// "Album colours" with no album.
    var aloneTitle: String { self == .mode(.colourOnly) ? "Plain colours" : title }

    /// Makes it the background.
    @MainActor func choose(in settings: Settings) {
        switch self {
        case .mode(let mode): settings.backgroundMode = mode
        case .scene(let scene): settings.scene = scene
        }
    }
}

/// A background's picture: a scene's own still, or the colours chosen.
@MainActor
struct WallpaperOnlyPicture: View {
    let choice: BackgroundChoice
    let colours: WallpaperColours
    var body: some View {
        if case .scene(let scene) = choice, let still = SceneStill.image(scene) {
            OnboardingStillView(image: still)
        } else {
            WallpaperColourSwatch(colours: colours)
        }
    }
}

/// The nine colours of a set, run together.
@MainActor
struct WallpaperColourSwatch: View {
    let colours: WallpaperColours
    var body: some View {
        // Following the day: the whole day at a glance.
        let grids = colours == .day ? WallpaperColours.hours.map { $0.colours.grid() } : [colours.grid()]
        let stops = colours == .day ? grids.map { $0[4] } : [0, 3, 1, 4, 5, 8].map { grids[0][$0] }
        LinearGradient(colors: stops.map { Color(hue: $0.x, saturation: $0.y, brightness: $0.z) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
