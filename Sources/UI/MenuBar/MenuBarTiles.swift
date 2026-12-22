import SwiftUI

// MARK: - The panel's four buttons
//
// What is switched most, as round buttons in a row, like Control Center's:
// the lyrics, the wallpaper, Karaoke and the floating lyrics. Lit means on.
// The same row in the same place with Karaoke on or off.

/// One of them: a round button over its name.
struct MenuPanelTile: View {
    let title: String
    let symbol: String
    let isOn: Bool
    /// The shortcut while one is registered.
    var shortcut: String?
    /// What a click does ("Pause Wallpaper"), for the tooltip and VoiceOver.
    let action: String
    /// Spoken as the value, on or off ("Lyrics hidden").
    let state: String
    let press: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let disc: CGFloat = 40

    var body: some View {
        Button(action: press) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(Color.studio(.ink)))
                    .frame(width: Self.disc, height: Self.disc)
                    .background(Circle().fill(isOn ? AnyShapeStyle(Color.studio(.accent)) : AnyShapeStyle(Color.menuPanel(.fill))))
                    .overlay {
                        if contrast == .increased { Circle().strokeBorder(Color.studio(.ink).opacity(0.25), lineWidth: 1) }
                    }
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.studio(.ink))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: isOn)
        .help(QuickToggle.help(title: action, shortcut: shortcut))
        .accessibilityLabel(action)
        .accessibilityValue(state)
        .accessibilityAddTraits(.isToggle)
    }

    private struct TilePressStyle: ButtonStyle {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
                .animation(configuration.isPressed ? LunalyrDesign.Motion.press : LunalyrDesign.Motion.release, value: configuration.isPressed)
        }
    }
}

/// Lyrics, Wallpaper, Karaoke and Floating; a note while the wallpaper is
/// paused, and Edit position… while the lyrics float.
@MainActor
struct MenuBarTiles: View {
    @Model(\.extras) private var extras
    @Model(\.hotkeys) private var hotkeys
    @ObservedObject private var floating = FloatingLyricsOptions.shared
    @ObservedObject private var floatingState = FloatingLyricsController.shared.state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let symbols = ["quote.bubble.fill", "photo.fill", "pause.fill", "music.mic", "macwindow.on.rectangle"]
    static let pausedNote = "Your desktop is frozen until you switch the wallpaper on again. The music keeps playing."

    var body: some View {
        // Lyrics over the apps, on this display or wherever they float.
        let floats = FloatingLyricsController.shared.floatsAnywhere
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Karaoke's screen is the lyrics, so they stay on with it.
                MenuPanelTile(title: "Lyrics", symbol: "quote.bubble.fill", isOn: extras.karaoke || extras.lyricsVisible,
                              shortcut: shortcut(.toggleLyrics), action: extras.lyricsActionTitle,
                              state: extras.karaoke || extras.lyricsVisible ? "On"
                                  : extras.hiddenByMirroring ? "Lyrics hidden while mirroring" : "Lyrics hidden") { extras.toggleLyrics() }
                    .disabled(extras.karaoke)
                MenuPanelTile(title: extras.wallpaperPaused ? "Paused" : "Wallpaper", symbol: extras.wallpaperPaused ? "pause.fill" : "photo.fill",
                              isOn: !extras.wallpaperPaused, shortcut: shortcut(.pauseWallpaper), action: extras.pauseActionTitle,
                              state: extras.wallpaperPaused ? "Wallpaper paused" : "On") { extras.toggleWallpaperPause() }
                    .accessibilityHint(extras.wallpaperPaused ? "Lets the wallpaper move again"
                                       : "Freezes the wallpaper, lyrics included. The music keeps playing.")
                MenuPanelTile(title: "Karaoke", symbol: "music.mic", isOn: extras.karaoke, action: "Karaoke mode",
                              state: extras.karaoke ? "Karaoke mode on" : "Off") { extras.toggleKaraoke() }
                    .accessibilityHint(extras.karaoke ? "Returns the lyrics to their layout and the player you had"
                                       : "Shows the lyrics as karaoke, two lines at the foot, and follows AirPlay")
                MenuPanelTile(title: "Floating", symbol: "macwindow.on.rectangle", isOn: floats, action: "Floating lyrics",
                              state: floats ? "Lyrics floating over apps" : "Off") { FloatingLyricsController.shared.toggleFloating() }
                    .accessibilityHint(floats ? "Turns the floating lyrics off on every display"
                                       : "Shows the lyrics over every app on this display")
            }
            .padding(.horizontal, MenuPanel.inset - 6)
            .padding(.vertical, 6)
            if extras.wallpaperPaused {
                MenuPanelCaption(Self.pausedNote)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
            if floats {
                MenuPanelRow(floatingState.editing ? "Done placing lyrics" : "Move the floating lyrics…") {
                    FloatingLyricsController.shared.toggleEditing()
                }
                .help(floatingState.editing ? "Locks the floating lyrics in place"
                      : "Drag the floating lyrics to move them, or their corner to resize")
                .transition(.opacity)
            }
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion),
                   value: [extras.wallpaperPaused, floats])
    }

    private func shortcut(_ action: GlobalHotkeys.Action) -> String? {
        extras.shortcutsEnabled ? hotkeys.activeLabel(for: action) : nil
    }
}
