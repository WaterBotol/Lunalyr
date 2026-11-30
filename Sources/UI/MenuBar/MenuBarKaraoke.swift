import AppKit
import SwiftUI

// MARK: - The menu-bar panel's karaoke rows
//
// Karaoke on: the middle of the panel turns into karaoke settings
// (work/karaoke-mode-renders/round2/README.md §2): the switch, Layout ›,
// Title ›, Background ›, Full screen › and How to Sing Along…; then Lyric
// timing, the video's rows while a music video is the background, Pause
// and Floating (no Hide lyrics: Karaoke keeps its lyrics on), and Player ›. Hidden meanwhile: Discord, Search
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

/// Karaoke's own settings for the views below: the app's, or isolated ones
/// in snapshots and tests.
private struct KaraokeOptionsKey: EnvironmentKey {
    /// nil reads as `KaraokeOptions.shared` (a default can't name a
    /// main-actor store).
    static let defaultValue: KaraokeOptions? = nil
}

extension EnvironmentValues {
    var karaokeOptions: KaraokeOptions? {
        get { self[KaraokeOptionsKey.self] }
        set { self[KaraokeOptionsKey.self] = newValue }
    }
}

/// The karaoke settings at the top of the karaoke panel.
@MainActor
struct MenuBarKaraokeSection: View {
    @Environment(\.karaokeOptions) private var injected

    var body: some View {
        MenuBarKaraokeRows(options: injected ?? .shared)
    }
}

@MainActor
private struct MenuBarKaraokeRows: View {
    @ObservedObject var options: KaraokeOptions
    @ObservedObject private var screen = KaraokeScreen.shared
    /// Scoring's status alone: the model also publishes its live trail
    /// many times a second, which must not redraw the panel.
    @State private var scoringStatus = KaraokeScoringModel.shared.status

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
                [MenuPanelMenuItem(id: "karaoke", title: "Karaoke (Rounded)", checked: !options.usesLyricFont,
                                   help: "SF Pro Rounded, with Hiragino Maru Gothic for Japanese") {
                    options.usesLyricFont = false
                },
                 MenuPanelMenuItem(id: "lyric", title: "My Lyric Font", checked: options.usesLyricFont) {
                    options.usesLyricFont = true
                }]
            }
            // Lyrics round 3: what is set under each line (KaraokeLyricOptions.swift).
            MenuBarKaraokeSection.readingsRow(options)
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
            MenuPanelSubmenuRow("Background", value: MenuBarKaraokeSection.backgroundValue(options)) {
                MenuBarKaraokeSection.backgroundItems(options)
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
            // Scoring listens to the microphone, so it waits to be switched
            // on; macOS asks for the microphone the first time.
            QuickToggle("Scoring", isOn: options.scoring, accessibilityTitle: "Karaoke scoring", state: "Scoring on") {
                options.scoring.toggle()
            }
            .help("Scores your singing from the microphone: on the lines, on time, steady and expressive (there is no melody to check the notes against)")
            if options.scoring || options.hearMics {
                MenuPanelSubmenuRow("Microphones", value: MenuBarKaraokeSection.microphonesValue(options.microphones)) {
                    // Read when the menu opens: it only lists the devices.
                    let options = options
                    return KaraokeMicMenu.menuItems(KaraokeMicMenu.entries(devices: KaraokeMicrophone.inputDevices(),
                                                                           picks: options.microphones, mode: .toggle)) {
                        KaraokeMicMenu.choose($0, options: options)
                    }
                }
                .help("Pick each microphone to score or hear; use mics alone, such as a mixer's AUX send into a USB interface")
                if options.scoring, let caption = scoringStatus.caption { MenuPanelCaption(caption) }
                MenuPanelCaption(MenuBarKaraokeSection.privacyLine)
            }
            MenuPanelRow(KaraokeControlsWindowController.title + "…") { KaraokeControlsWindowController.shared.show() }
                .help("Names, levels and effects for each mic, the karaoke settings and the top scores, in a window")
            MenuPanelRow(KaraokeGuideCopy.reopen) { KaraokeGuideWindowController.shared.show() }
        }
        .onReceive(KaraokeScoringModel.shared.$status.removeDuplicates()) { scoringStatus = $0 }
    }
}

extension MenuBarKaraokeSection {
    /// Readings › Off / Romanisation / Translation / Both, the choice in
    /// force checked; the romanisation's language is Settings'.
    static func readingsRow(_ options: KaraokeOptions) -> some View {
        let shown = KaraokeReadingsMode.effective(options.readings, settings: RomanizationOptions.shared.display)
        return MenuPanelSubmenuRow("Readings", value: shown.title) {
            KaraokeReadingsMode.allCases.map { mode in
                MenuPanelMenuItem(id: mode.rawValue, title: mode.title, checked: shown == mode) {
                    options.readings = mode
                }
            } + [.separator("readings"), .header(KaraokeReadingsMode.footnote, id: "readings")]
        }
        .help("Romanisation and translation under each karaoke line")
    }

    /// Under the Microphones row: when the mics listen, and that nothing is
    /// kept. Hearing the mics plays them through this Mac's own output.
    static let privacyLine = "Listens only while Scoring or Hear mics is on. Nothing is recorded or leaves this Mac."

    /// "None", the one pick's name (its own, or its device's), or "N Mics".
    static func microphonesValue(_ picks: [KaraokeMicPick]) -> String {
        let picks = KaraokeMicPick.unique(picks)
        switch picks.count {
        case 0: return "None"
        case 1:
            let name = picks[0].name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !name.isEmpty { return name }
            return picks[0].device == nil ? picks[0].displayName(index: 0) : picks[0].sourceName()
        default: return "\(picks.count) Mics"
        }
    }

    static func backgroundValue(_ options: KaraokeOptions) -> String {
        switch options.background {
        case .musicVideo: return "Music Video"
        case .dramas: return "Dramas"
        case .scene: return options.scene.title
        case .myVideos: return options.videoFolder?.lastPathComponent ?? "My Videos"
        case .wallpaper: return "My Wallpaper"
        }
    }

    static func backgroundItems(_ options: KaraokeOptions) -> [MenuPanelMenuItem] {
        var items: [MenuPanelMenuItem] = [
            MenuPanelMenuItem(id: "musicVideo", title: "Music Video, Else Dramas", checked: options.background == .musicVideo,
                              help: "The song’s music video; while it has none, K-drama clips from YouTube, muted; else the scene below") {
                options.background = .musicVideo
            },
            MenuPanelMenuItem(id: "dramas", title: "Dramas", checked: options.background == .dramas,
                              help: "Random parts of long K-drama compilations, streamed muted from YouTube, a new cut every 20–30 seconds") {
                options.background = .dramas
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
