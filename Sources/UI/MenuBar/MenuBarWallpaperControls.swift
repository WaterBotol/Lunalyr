import SwiftUI

// The panel's rows: Lyric timing, the music video's rows while it is the
// wallpaper, Layout ›, Search and Queue… and Open Lyric Card…. The wallpaper
// type and the visualiser's scene are chosen in Settings › Wallpaper; the
// player and Discord are under More (`MenuBarFooter`).

/// "Timing   Earlier · 0.00 s · Later": this song’s lyrics five hundredths
/// of a second earlier or later, the per-song, per-source offset the
/// shortcuts and Timing & sources change too. It belongs to a song: shown,
/// but disabled, with nothing playing. While taps are being listened for,
/// the row that ends it.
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
                Text("Timing")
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
            // (Tap to sync is started from the Lyrics row's menu.)
            if tapSync.isListening {
                MenuPanelRow(tapSync.actionTitle) { tapSync.toggle() }
                    .help("Press any key each time a lyric line starts; Lunalyr sets this song’s timing from the taps")
            }
        }
    }
}

/// The music video's rows while it is the wallpaper, then Layout ›. The
/// wallpaper type and the visualiser's scene are chosen in Settings ›
/// Wallpaper, not here.
@MainActor
struct MenuBarWallpaperControls: View {
    @Model(\.settings) private var settings
    @ObservedObject private var musicVideo = MusicVideoController.shared
    @ObservedObject private var showing = ShowingLayout.shared

    /// Custom Mix, the ready-made mixes, then every layout. (One after the other: older compilers give up on the lists added together.)
    private var layouts: [MenuPanelMenuItem] {
        var items = [MenuPanelMenuItem(id: "custom-mix", title: "Custom Mix", checked: settings.takesTurns) { settings.layoutChoice = nil }]
        func add(_ mix: String, _ title: String) {
            items.append(MenuPanelMenuItem(id: "mix-" + mix, title: title, checked: settings.playingMix == mix) {
                settings.layoutChoice = nil; settings.lyricMix = mix
            })
        }
        add(LyricMix.automatic, LyricMix.title(LyricMix.automatic) ?? "")
        for mix in LyricMix.all { add(mix.id, mix.name) }
        for group in LyricCompositionGroup.allCases {
            for layout in group.layouts {
                items.append(MenuPanelMenuItem(id: layout.rawValue, title: layout.title, checked: settings.lyricComposition == layout) {
                    settings.layoutChoice = layout
                })
            }
        }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if settings.backgroundMode == .musicVideo {
                MenuBarMusicVideoRows(musicVideo: musicVideo)
            }
            MenuPanelSubmenuRow("Layout", value: ShowingLayout.title(chosen: settings.lyricComposition, mix: settings.lyricMix,
                                                                     showing: showing.layout(for: LyricStyles.shared.editingSlot))) {
                layouts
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
