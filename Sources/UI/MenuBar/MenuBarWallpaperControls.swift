import SwiftUI

// The panel's rows under the Look switcher (SPEC.md section 7, items 4-6):
// Lyric timing and Tap to sync…, the music video's rows while it is the
// wallpaper, the Player submenu, the Pause / Hide lyrics / Floating
// switches, the Discord status switch, and Open Lyric Card…. The wallpaper
// type and the visualiser's scene are chosen in Settings › Wallpaper.

/// "Lyric timing   Earlier · 0.00 s · Later": this song’s lyrics five hundredths
/// of a second earlier or later, the per-song, per-source offset the
/// shortcuts and Timing & sources change too; then Tap to sync…. Both
/// belong to a song: shown, but disabled, with nothing playing.
struct MenuBarLyricTiming: View {
    @ObservedObject private var tapSync = LyricTapSyncController.shared
    @Model(\.offsets) private var offsets
    @Model(\.nowPlaying) private var playing
    @Environment(\.lunalyrModels) private var models
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let models = models.resolved
        let hasSong = playing.current != nil
        let offset = models.songOffset
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Lyric timing")
                    .font(MenuPanel.rowFont)
                    .foregroundStyle(Color.studio(.ink).opacity(hasSong ? 1 : 0.4))
                    .accessibilityHidden(true)
                Spacer(minLength: 6)
                if offset != 0 {
                    Button {
                        models.resetSongOffset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.menuPanelMini)
                    .help("Back to the lyrics’ own timing")
                    .accessibilityLabel("Reset song offset")
                }
                Button("Earlier") { models.nudgeSongOffset(by: SongOffsets.step) }
                    .buttonStyle(.menuPanelMini)
                    .help("Show lyrics five hundredths of a second earlier for this song")
                    .accessibilityLabel("Lyrics earlier")
                    .accessibilityHint("Shows lyrics five hundredths of a second earlier for this song")
                SongOffsetField(offset: offset) { models.setSongOffset($0) }
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(Color.studio(.ink).opacity(hasSong ? 1 : 0.4))
                    .frame(width: 58)
                Button("Later") { models.nudgeSongOffset(by: -SongOffsets.step) }
                    .buttonStyle(.menuPanelMini)
                    .help("Show lyrics five hundredths of a second later for this song")
                    .accessibilityLabel("Lyrics later")
                    .accessibilityHint("Shows lyrics five hundredths of a second later for this song")
            }
            .padding(.horizontal, MenuPanel.inset)
            .frame(height: 28)
            .disabled(!hasSong)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Lyric timing for this song")
            .accessibilityValue(TimingNudge.spoken(offset))
            // Tap to sync: a key pressed as each line starts sets the timing.
            MenuPanelRow(tapSync.actionTitle) { tapSync.toggle() }
                .help("Press any key each time a lyric line starts; Lunalyr sets this song’s timing from the taps")
                .disabled(!hasSong && !tapSync.isListening)
            if tapSync.canUndo {
                MenuPanelRow("Undo tap to sync") { tapSync.undo() }
                    .help("Back to the timing from before the last tap to sync")
            }
        }
    }
}

/// The music video's rows while it is the wallpaper, then Player ›. The
/// wallpaper type and the visualiser's scene are chosen in Settings ›
/// Wallpaper, not here.
@MainActor
struct MenuBarWallpaperControls: View {
    @Model(\.settings) private var settings
    @Model(\.players) private var options
    @Environment(\.lunalyrModels) private var models
    @ObservedObject private var musicVideo = MusicVideoController.shared
    @ObservedObject private var showing = ShowingLayout.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if settings.backgroundMode == .musicVideo {
                MenuBarMusicVideoRows(musicVideo: musicVideo)
            }
            MenuPanelSubmenuRow("Player", value: options.choice.title) {
                PlayerOptions.Choice.offered(installed: Set(models.resolved.installedPlayers), current: options.choice,
                                             webPlayers: options.followsWebPlayers,
                                             localPlayers: options.followsLocalPlayers).map { choice in
                    MenuPanelMenuItem(id: "\(choice)", title: choice.title, checked: options.choice == choice) {
                        options.choice = choice
                    }
                }
            }
            .help("Which music player Lunalyr follows")
            MenuPanelSubmenuRow("Layout", value: ShowingLayout.title(chosen: settings.lyricComposition,
                                                                     showing: showing.layout(for: LyricStyles.shared.editingSlot))) {
                [MenuPanelMenuItem(id: "custom-mix", title: "Custom Mix", checked: settings.lyricComposition == nil) {
                    settings.lyricComposition = nil
                }] + LyricCompositionGroup.allCases.flatMap(\.layouts).map { layout in
                    MenuPanelMenuItem(id: layout.rawValue, title: layout.title,
                                      checked: settings.lyricComposition == layout) {
                        settings.lyricComposition = layout
                    }
                }
            }
            .help("The layout the lyrics are in now; under Custom Mix, the one this song took")
        }
    }
}

/// The music video's rows while it is the wallpaper: its timing against the
/// song (Video earlier / later, a quarter second a click), Tap to sync,
/// Search YouTube… and Open video on YouTube.
struct MenuBarMusicVideoRows: View {
    @ObservedObject var musicVideo: MusicVideoController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if musicVideo.canTapSync {
                HStack(spacing: 6) {
                    Text("Video timing")
                        .font(MenuPanel.rowFont)
                        .foregroundStyle(Color.studio(.ink))
                        .accessibilityHidden(true)
                    Spacer(minLength: 6)
                    // A quarter second at a time, kept for this song's video.
                    Button("Earlier") { musicVideo.videoEarlier() }
                        .buttonStyle(.menuPanelMini)
                        .help("The video lags the music: show it a quarter second sooner (kept for this video)")
                        .accessibilityLabel("Video earlier")
                    Text(MusicVideoTiming.format(musicVideo.currentOffset))
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(Color.studio(.ink))
                        .frame(minWidth: 50)
                        .accessibilityHidden(true)
                    Button("Later") { musicVideo.videoLater() }
                        .buttonStyle(.menuPanelMini)
                        .help("The video runs ahead of the music: show it a quarter second later (kept for this video)")
                        .accessibilityLabel("Video later")
                }
                .padding(.horizontal, MenuPanel.inset)
                .frame(height: 28)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Video timing")
                .accessibilityValue(MusicVideoTiming.format(musicVideo.currentOffset))
                MenuPanelRow(MusicVideoTapSync.buttonTitle(musicVideo.tapState)) { musicVideo.tapSyncButton() }
                    .help("Click, then press any key the moment the singing starts in the video")
                if let note = MusicVideoTapSync.note(musicVideo.tapState) {
                    MenuPanelCaption(note)
                }
            }
            if musicVideo.hasSong {
                // Wrong upload? Pick another from YouTube's results.
                MenuPanelRow("Search YouTube…") { MusicVideoSearchWindowController.shared.show() }
                    .help("Search YouTube for this song and pick the video to use")
                if musicVideo.showingYouTubeID != nil {
                    MenuPanelRow("Open video on YouTube") { musicVideo.openOnYouTube() }
                        .help("Opens the video in your browser at the song’s position")
                }
            }
        }
    }
}

/// Pause, Hide lyrics and Floating as switch rows (each says what it acts
/// on to VoiceOver, "Pause Wallpaper", so it can't be taken for pausing the
/// music, and shows its global shortcut while one is registered); Edit
/// position… beneath Floating while the lyrics float; a note while the
/// wallpaper is paused.
@MainActor
struct MenuBarToggles: View {
    @Model(\.extras) private var extras
    @Model(\.hotkeys) private var hotkeys
    @ObservedObject private var floating = FloatingLyricsOptions.shared
    @ObservedObject private var floatingState = FloatingLyricsController.shared.state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuickToggle("Pause", isOn: extras.wallpaperPaused, detail: shortcut(.pauseWallpaper),
                        accessibilityTitle: extras.pauseActionTitle, state: "Wallpaper paused") {
                extras.toggleWallpaperPause()
            }
            .accessibilityHint(extras.wallpaperPaused ? "Lets the wallpaper move again"
                               : "Freezes the wallpaper, lyrics included. The music keeps playing.")
            if extras.wallpaperPaused {
                MenuPanelCaption(Self.pausedNote)
                    .transition(.opacity)
            }
            QuickToggle("Hide lyrics", isOn: !extras.lyricsVisible, detail: shortcut(.toggleLyrics),
                        accessibilityTitle: extras.lyricsActionTitle,
                        state: extras.hiddenByMirroring ? "Lyrics hidden while mirroring" : "Lyrics hidden") {
                extras.toggleLyrics()
            }
            .accessibilityHint(extras.lyricsVisible ? "Hides the lyrics on every wallpaper"
                               : extras.hiddenByMirroring ? "Shows the lyrics on every display until mirroring ends"
                               : "Shows the lyrics again")
            // Lyrics set as karaoke rooms set them, in place of the layout.
            QuickToggle("Karaoke", isOn: extras.karaoke, accessibilityTitle: "Karaoke mode",
                        state: "Karaoke mode on") {
                extras.toggleKaraoke()
            }
            .accessibilityHint(extras.karaoke ? "Returns the lyrics to their layout and the player you had"
                               : "Shows the lyrics as karaoke, two lines at the foot, and follows AirPlay")
            .help(extras.karaoke ? "" : "Player switches to AirPlay while Karaoke is on")
            if extras.karaoke {
                MenuPanelRow(KaraokeGuideCopy.reopen) { KaraokeGuideWindowController.shared.show() }
            }
            // Lyrics over the apps, on this display or wherever they float.
            let floats = FloatingLyricsController.shared.floatsAnywhere
            QuickToggle("Floating", isOn: floats, accessibilityTitle: "Floating lyrics",
                        state: "Lyrics floating over apps") {
                FloatingLyricsController.shared.toggleFloating()
            }
            .accessibilityHint(floats ? "Turns the floating lyrics off on every display"
                               : "Shows the lyrics over every app on this display")
            if floats {
                MenuPanelRow(floatingState.editing ? "Done placing lyrics" : "Edit position…") {
                    FloatingLyricsController.shared.toggleEditing()
                }
                .help(floatingState.editing ? "Locks the floating lyrics in place"
                      : "Drag the floating lyrics to move them, or their corner to resize")
                .transition(.opacity)
            }
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion),
                   value: extras.wallpaperPaused)
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion),
                   value: FloatingLyricsController.shared.floatsAnywhere)
    }

    static let pausedNote = "Paused: your desktop is frozen until you resume it."

    private func shortcut(_ action: GlobalHotkeys.Action) -> String? {
        extras.shortcutsEnabled ? hotkeys.activeLabel(for: action) : nil
    }
}

/// Search and Queue…: opens the desktop player on the display with the
/// pointer, its search ready to type in, so it can be used without hovering
/// (the keyboard, VoiceOver). Hidden with the hover player switched off.
@MainActor
struct MenuBarPlayerRow: View {
    @Model(\.extras) private var extras
    @Model(\.hotkeys) private var hotkeys
    @ObservedObject private var desktop = DesktopOptions.shared

    static let title = "Search and Queue…"

    var body: some View {
        if desktop.showsControlsOnHover {
            MenuPanelRow(Self.title, value: extras.shortcutsEnabled ? hotkeys.activeLabel(for: .showPlayer) : nil) {
                // After the menu has closed, so the player's panel keeps the keyboard.
                DispatchQueue.main.async { DesktopPlayerModel.shared.openFromKeyboard() }
            }
            .help("Open the desktop player's search and queue without hovering")
        }
    }
}

/// Open Lyric Card…: an action, not a toggle -- it opens the lyric-card
/// window for the line playing (the same name in Settings, the menu-bar
/// line's menu and the shortcut). Disabled with nothing playing.
@MainActor
struct MenuBarLyricCardRow: View {
    @Model(\.extras) private var extras
    @Model(\.hotkeys) private var hotkeys
    @Model(\.nowPlaying) private var playing
    /// Nil: `LunalyrExtras.copyLyricCard()`, which opens the window.
    var action: (() -> Void)?

    static let title = LunalyrExtras.Titles.copyCard

    static func isEnabled(hasTrack: Bool) -> Bool { hasTrack }

    /// What a click does: opens the window while a song plays; nothing
    /// otherwise (the row is disabled then too). True when it opened.
    @discardableResult
    static func press(hasTrack: Bool, open: () -> Void) -> Bool {
        guard isEnabled(hasTrack: hasTrack) else { return false }
        open()
        return true
    }

    var body: some View {
        let enabled = Self.isEnabled(hasTrack: playing.current != nil)
        MenuPanelRow(Self.title, value: extras.shortcutsEnabled ? hotkeys.activeLabel(for: .copyCard) : nil) {
            Self.press(hasTrack: playing.current != nil, open: action ?? { extras.copyLyricCard() })
        }
        .disabled(!enabled)
        .accessibilityHint(enabled ? "Opens the lyric card window for the line playing" : "Available while a song plays")
    }
}

/// Shows what's playing as the Discord status, as the switch in Settings ›
/// Share does.
@MainActor
struct MenuBarDiscordToggle: View {
    @Model(\.extras) private var extras

    static let title = "Discord status"

    var body: some View {
        QuickToggle(Self.title, isOn: extras.showsDiscordPresence, accessibilityTitle: "Show what’s playing on Discord",
                    state: "Showing on Discord") {
            extras.showsDiscordPresence.toggle()
        }
        .accessibilityHint(extras.showsDiscordPresence ? "Stops showing the song on Discord"
                           : "Shows the song playing as your Discord status")
    }
}
