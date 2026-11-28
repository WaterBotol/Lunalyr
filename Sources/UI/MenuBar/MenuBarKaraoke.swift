import AppKit
import SwiftUI

// MARK: - The menu-bar panel's karaoke rows
//
// Karaoke on: the middle of the panel turns into karaoke settings
// (work/karaoke-mode-renders/round2/README.md §2): the switch, Layout ›,
// Title ›, Background ›, Full screen › and How to Sing Along…; then Lyric
// timing, the video's rows while a music video is the background, Pause,
// Hide lyrics and Floating, and Player ›. Hidden meanwhile: Discord, Search
// and Queue, Open Lyric Card, Listen along and the usual Layout list.

/// The Karaoke switch, as the normal panel shows it.
@MainActor
struct MenuBarKaraokeSwitch: View {
    @Model(\.extras) private var extras

    var body: some View {
        // Lyrics set as karaoke rooms set them, in place of the layout.
        QuickToggle("Karaoke", isOn: extras.karaoke, accessibilityTitle: "Karaoke mode",
                    state: "Karaoke mode on") {
            extras.toggleKaraoke()
        }
        .accessibilityHint(extras.karaoke ? "Returns the lyrics to their layout and the player you had"
                           : "Shows the lyrics as karaoke, two lines at the foot, and follows AirPlay")
        .help(extras.karaoke ? "" : "Player switches to AirPlay while Karaoke is on")
    }
}

/// The karaoke settings at the top of the karaoke panel.
@MainActor
struct MenuBarKaraokeSection: View {
    @ObservedObject private var options = KaraokeOptions.shared
    @ObservedObject private var screen = KaraokeScreen.shared

    var body: some View {
        let displays = KaraokeScreen.displays()
        VStack(alignment: .leading, spacing: 0) {
            MenuBarKaraokeSwitch()
            MenuPanelSubmenuRow("Layout", value: options.look.title) {
                KaraokeLook.allCases.map { look in
                    MenuPanelMenuItem(id: look.rawValue, title: look.title, checked: options.look == look) {
                        options.look = look
                    }
                }
            }
            .help("How the karaoke lyrics are set")
            MenuPanelSubmenuRow("Font", value: options.usesLyricFont ? "My Lyric Font" : "Karaoke") {
                [MenuPanelMenuItem(id: "karaoke", title: "Karaoke (Heavy)", checked: !options.usesLyricFont,
                                   help: "SF Pro Black, with Hiragino Sans W8 for Japanese") {
                    options.usesLyricFont = false
                },
                 MenuPanelMenuItem(id: "lyric", title: "My Lyric Font", checked: options.usesLyricFont) {
                    options.usesLyricFont = true
                }]
            }
            MenuPanelSubmenuRow("Title", value: options.title.title) {
                KaraokeTitleMode.allCases.map { mode in
                    MenuPanelMenuItem(id: mode.rawValue, title: mode.title, checked: options.title == mode) {
                        options.title = mode
                    }
                } + [.separator("corner")] + KaraokeOptions.Corner.allCases.map { corner in
                    MenuPanelMenuItem(id: corner.rawValue, title: "Corner: \(corner.title)", checked: options.corner == corner,
                                      enabled: options.title.corner) {
                        options.corner = corner
                    }
                }
            }
            .help("Where the song’s title goes: a card through the intro, then small in a corner")
            MenuPanelSubmenuRow("Background", value: Self.backgroundValue(options)) {
                backgroundItems()
            }
            .help("What plays behind the karaoke lyrics")
            MenuPanelSubmenuRow("Full screen", value: screen.raised == nil ? "Off" : (screen.chosenName(in: displays) ?? "Off")) {
                [MenuPanelMenuItem(id: "off", title: "Off", checked: options.screen == nil) {
                    KaraokeScreen.shared.choose(nil)
                }, .separator("displays")] + displays.map { display in
                    MenuPanelMenuItem(id: display.uuid, title: display.name, checked: options.screen == display.uuid) {
                        KaraokeScreen.shared.choose(display)
                    }
                }
            }
            .help("Covers a display, menu bar and Dock too, with the karaoke screen")
            if screen.raised != nil {
                MenuPanelCaption("Covers the whole screen, menu bar and Dock too. Click it and press Esc, or turn it off here.")
            }
            MenuPanelRow(KaraokeGuideCopy.reopen) { KaraokeGuideWindowController.shared.show() }
        }
    }

    static func backgroundValue(_ options: KaraokeOptions) -> String {
        switch options.background {
        case .musicVideo: return "Music Video"
        case .scene: return options.scene.title
        case .myVideos: return options.videoFolder?.lastPathComponent ?? "My Videos"
        case .wallpaper: return "My Wallpaper"
        }
    }

    private func backgroundItems() -> [MenuPanelMenuItem] {
        var items: [MenuPanelMenuItem] = [
            MenuPanelMenuItem(id: "musicVideo", title: "Music Video, Else a Scene", checked: options.background == .musicVideo,
                              help: "The song’s music video; the scene below while it has none") {
                options.background = .musicVideo
            },
            MenuPanelMenuItem(id: "scene", title: "Scene Only", checked: options.background == .scene) {
                options.background = .scene
            },
            MenuPanelMenuItem(id: "myVideos", title: "My Videos", checked: options.background == .myVideos,
                              help: "Videos from a folder you choose, muted, one after another") {
                if KaraokeVideoFolder.isUsable(options.videoFolder) {
                    options.background = .myVideos
                } else if let folder = KaraokeVideoFolder.pick() {
                    options.videoFolder = folder
                    options.background = .myVideos
                }
            },
            MenuPanelMenuItem(id: "wallpaper", title: "My Wallpaper", checked: options.background == .wallpaper,
                              help: "The wallpaper you chose, as without Karaoke") {
                options.background = .wallpaper
            },
            .separator("scenes"),
        ]
        items += KaraokeScene.allCases.map { scene in
            MenuPanelMenuItem(id: "scene.\(scene.rawValue)", title: scene.title, checked: options.scene == scene) {
                options.scene = scene
            }
        }
        items += [.separator("folder"), MenuPanelMenuItem(id: "folder", title: "Choose Video Folder…") {
            if let folder = KaraokeVideoFolder.pick() {
                options.videoFolder = folder
                options.background = .myVideos
            }
        }]
        return items
    }
}

/// The karaoke panel's middle: settings, timing, the video's rows, the
/// switches that still apply, and Player ›.
@MainActor
struct MenuBarKaraokePanel: View {
    @ObservedObject private var options = KaraokeOptions.shared
    @ObservedObject private var musicVideo = MusicVideoController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuBarKaraokeSection()
                .focusSection()
            MenuPanelSeparator()
            VStack(alignment: .leading, spacing: 0) {
                MenuBarLyricTiming()
                if options.background == .musicVideo {
                    MenuBarMusicVideoRows(musicVideo: musicVideo)
                }
                MenuBarPlayerChoiceRow()
            }
            .focusSection()
            MenuPanelSeparator()
            MenuBarToggles(karaokePanel: true)
                .focusSection()
        }
    }
}
