import AppKit
import SwiftUI

// MARK: - The guide's pages
//
// Lunalyr's user guide: every feature, page by page, in the app instead of
// the README. It never opens by itself; it opens from the menu-bar panel
// (Lunalyr Guide), the Help menu, Settings › General and the welcome's last
// step (`LunalyrNavigation.openGuide`).
//
// Pages are data: a picture, a lede and blocks. Wherever the app already
// knows the answer (the layouts, the keyboard shortcuts, the Shortcuts
// actions, the lyric sources, the typefaces, the karaoke looks), the block
// reads it from the app, so the guide can't drift from it. Each page is
// built by its own explicitly typed function: one large literal is slow to
// type-check on CI's Xcode 16.4.

/// The guide's sections, as the sidebar groups them.
enum GuideSection: String, CaseIterable, Identifiable {
    case start, desktop, karaoke, around, music, help

    var id: String { rawValue }

    var title: String {
        switch self {
        case .start: return "Start here"
        case .desktop: return "On your desktop"
        case .karaoke: return "Karaoke"
        case .around: return "Around your Mac"
        case .music: return "Lyrics and players"
        case .help: return "Help"
        }
    }

    var topics: [GuideTopic] { GuideTopic.allCases.filter { $0.section == self } }
}

/// One page of the guide.
enum GuideTopic: String, CaseIterable, Identifiable {
    case welcome, install
    case layouts, textMessages, words, openingTitles, backgrounds, readings
    case karaoke, karaokeNight, singFromPhone
    case menuBar, floating, desktopPlayer, lyricCards, discord, shortcuts
    case sources, players
    case accessibility, permissions, updating, faq

    var id: String { rawValue }

    var title: String {
        switch self {
        case .welcome: return "Welcome to Lunalyr"
        case .install: return "Install and first launch"
        case .layouts: return "Layouts"
        case .textMessages: return "Text messages"
        case .words: return "How the words move"
        case .openingTitles: return "Opening titles"
        case .backgrounds: return "Backgrounds"
        case .readings: return "Readings and translation"
        case .karaoke: return "Karaoke mode"
        case .karaokeNight: return "Scoring and Karaoke Controls"
        case .singFromPhone: return "Sing from your iPhone"
        case .menuBar: return "The menu-bar panel"
        case .floating: return "Floating lyrics"
        case .desktopPlayer: return "The desktop player"
        case .lyricCards: return "Lyric cards"
        case .discord: return "Discord and listening along"
        case .shortcuts: return "Keyboard shortcuts"
        case .sources: return "Where lyrics come from"
        case .players: return "Music apps"
        case .accessibility: return "Accessibility"
        case .permissions: return "Permissions and privacy"
        case .updating: return "Updating and uninstalling"
        case .faq: return "FAQ and troubleshooting"
        }
    }

    /// The sidebar's shorter name, where the title is long.
    var shortTitle: String {
        switch self {
        case .welcome: return "Welcome"
        case .karaokeNight: return "Scoring and controls"
        case .discord: return "Discord and listen along"
        case .shortcuts: return "Shortcuts"
        case .permissions: return "Permissions and privacy"
        case .faq: return "FAQ and troubleshooting"
        default: return title
        }
    }

    var section: GuideSection {
        switch self {
        case .welcome, .install: return .start
        case .layouts, .textMessages, .words, .openingTitles, .backgrounds, .readings: return .desktop
        case .karaoke, .karaokeNight, .singFromPhone: return .karaoke
        case .menuBar, .floating, .desktopPlayer, .lyricCards, .discord, .shortcuts: return .around
        case .sources, .players: return .music
        case .accessibility, .permissions, .updating, .faq: return .help
        }
    }

    var next: GuideTopic? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    var page: GuidePage { GuideBook.page(self) }
}

// MARK: - What a page is made of

/// A picture of Lunalyr itself: a recording, a still, a layout's still, the
/// app's icon or the Discord status recording. Never drawn mock-ups.
enum GuidePicture: Hashable {
    /// One of onboarding's recordings, played muted while the page shows.
    case clip(OnboardingClip)
    /// A still bundled in Sources/Resources/Guide or .../Onboarding.
    case still(String)
    /// A layout's still (onboarding's).
    case layout(LyricComposition)
    case appIcon
    case discord

    /// The stills the guide adds (Sources/Resources/Guide), each a render
    /// or recording of the app with test data.
    static let guideStills = ["GuideChatScreen", "GuideKaraokeControls", "GuideLyricCard", "GuideMenuKaraoke",
                              "GuidePlayer"]
}

/// Where a setting lives, and where the guide can take the person.
enum GuideLink: Hashable {
    case settings(SettingsDestination)
    case system(SystemSettingsPane)
    case karaokeControls
    case releases
    case bugReport

    static let releasesURL = URL(string: "https://github.com/WaterBotol/Lunalyr/releases/latest")!
    static let bugReportURL = URL(string: "https://github.com/WaterBotol/Lunalyr/issues/new/choose")!

    var title: String {
        switch self {
        case .settings: return "Open in Settings"
        case .system: return "Open System Settings"
        case .karaokeControls: return "Open Karaoke Controls"
        case .releases: return "Open the releases page"
        case .bugReport: return "Report a bug"
        }
    }
}

/// A short title and its text.
struct GuideNote: Hashable {
    let title: String
    let text: String

    init(_ title: String, _ text: String) {
        self.title = title
        self.text = text
    }
}

/// A question and its answer, folded until opened.
struct GuideQuestion: Hashable, Identifiable {
    let question: String
    let answer: [GuideBlock]
    var id: String { question }

    init(_ question: String, _ answer: [GuideBlock]) {
        self.question = question
        self.answer = answer
    }
}

/// One permission: what it's for and the pane that changes it.
struct GuidePermission: Hashable {
    let name: String
    let symbol: String
    let need: String
    let text: String
    let pane: SystemSettingsPane?
}

indirect enum GuideBlock: Hashable {
    /// A paragraph.
    case text(String)
    /// A small upper-case heading over what follows.
    case label(String)
    /// Facts in two columns.
    case notes([GuideNote])
    /// A picture across the page, with a caption under it.
    case picture(GuidePicture, aspect: CGFloat, caption: String?)
    /// A tall picture (a panel, a window) beside its notes.
    case beside(GuidePicture, size: CGSize, notes: [GuideNote])
    /// Numbered steps.
    case steps([String])
    /// A Terminal command, selectable, with Copy.
    case code(String)
    /// "Settings › Look › Text", with a button that goes there.
    case place(String, GuideLink?)
    /// Names in a row of soft chips.
    case chips([String])
    /// A tip on the grouped fill.
    case tip(String)
    // Read from the app:
    /// Every lyric layout as a still with its name and what it does.
    case layouts
    /// The typefaces the welcome offers, set in their own faces.
    case typefaces
    /// Karaoke's looks, each named and described.
    case karaokeLooks
    /// The global keyboard shortcuts, with the keys in use.
    case keyboardShortcuts
    /// The Shortcuts app's actions.
    case intents
    /// The lyric sources in their recommended order, with their timing.
    case sources
    /// What Lunalyr may be allowed, with the pane for each.
    case permissions([GuidePermission])
    /// Questions, folded.
    case faq([GuideQuestion])
}

struct GuidePage {
    let topic: GuideTopic
    /// Edge to edge at the top; nil for a page that starts with its title.
    let hero: GuidePicture?
    let lede: String
    let blocks: [GuideBlock]

    /// Every word on the page, lower-cased, for the sidebar's search.
    @MainActor var searchText: String {
        ([topic.title, topic.section.title, lede] + blocks.flatMap(\.words)).joined(separator: " ").lowercased()
    }
}

extension GuideBlock {
    /// The words this block shows, for search.
    @MainActor var words: [String] {
        switch self {
        case .text(let text), .label(let text), .code(let text), .tip(let text): return [text]
        case .notes(let notes), .beside(_, _, let notes): return notes.flatMap { [$0.title, $0.text] }
        case .picture(_, _, let caption): return caption.map { [$0] } ?? []
        case .steps(let steps), .chips(let steps): return steps
        case .place(let path, _): return [path]
        case .layouts: return LyricComposition.allCases.flatMap { [$0.title, $0.detail] } + ["Custom Mix"]
        case .typefaces: return ["typeface", "font"] + OnboardingTypefaces.offered().map(OnboardingTypefaces.name)
        case .karaokeLooks: return KaraokeLook.allCases.map(\.title)
        case .keyboardShortcuts: return GlobalHotkeys.Action.allCases.map(\.title) + ["hot keys", "keys"]
        case .intents: return GuideBook.intentTitles + ["Shortcuts app", "Siri", "automation"]
        case .sources: return LyricSourceOptions.recommendedOrder.map(\.title)
        case .permissions(let rows): return rows.flatMap { [$0.name, $0.need, $0.text] }
        case .faq(let questions): return questions.flatMap { [$0.question] + $0.answer.flatMap(\.words) }
        }
    }
}

// MARK: - The pages

enum GuideBook {
    static func page(_ topic: GuideTopic) -> GuidePage {
        switch topic {
        case .welcome: return welcome()
        case .install: return install()
        case .layouts: return layouts()
        case .textMessages: return textMessages()
        case .words: return words()
        case .openingTitles: return openingTitles()
        case .backgrounds: return backgrounds()
        case .readings: return readings()
        case .karaoke: return karaoke()
        case .karaokeNight: return karaokeNight()
        case .singFromPhone: return singFromPhone()
        case .menuBar: return menuBar()
        case .floating: return floating()
        case .desktopPlayer: return desktopPlayer()
        case .lyricCards: return lyricCards()
        case .discord: return discord()
        case .shortcuts: return shortcuts()
        case .sources: return sources()
        case .players: return players()
        case .accessibility: return accessibility()
        case .permissions: return permissions()
        case .updating: return updating()
        case .faq: return faq()
        }
    }

    /// The Shortcuts app's actions, by their own titles.
    static var intentTitles: [String] {
        [ToggleLyricsIntent.title, LyricsEarlierIntent.title, LyricsLaterIntent.title, NextLayoutIntent.title,
         LyricCardIntent.title, PauseWallpaperIntent.title, ToggleFloatingLyricsIntent.title,
         OpenLunalyrSettingsIntent.title].map { String(localized: $0) }
    }

    // MARK: Start here

    private static func welcome() -> GuidePage {
        let notes: [GuideNote] = [
            GuideNote("It lives in the menu bar",
                      "Look for the crescent near the clock. There’s no Dock icon unless a window is open."),
            GuideNote("It draws under your icons",
                      "The lyrics are your wallpaper, so there’s no window to move out of the way."),
            GuideNote("It follows what you play",
                      "Music, Spotify, other players, web players in your browser and AirPlay from an iPhone."),
            GuideNote("Free and open source",
                      "Lunalyr began as a fork of Verso by AkkiCode06. No accounts, no tracking, no ads."),
        ]
        let blocks: [GuideBlock] = [
            .notes(notes),
            .label("Using this guide"),
            .text("Pick a page on the left or search for a word. The guide never opens by itself: open it again from Lunalyr Guide in the menu-bar panel (⌘? while it’s open), from Help › Lunalyr Guide, or from Settings › App."),
            .tip("Want the short tour instead? Settings › Advanced › General and shortcuts › Show Welcome Again… walks you through the basics in a few steps."),
        ]
        return GuidePage(topic: .welcome, hero: .clip(.welcome),
                         lede: "Play a song and Lunalyr puts its lyrics on your desktop, lighting each word as it is sung. Turn on Karaoke and the same Mac runs a sing-along night on your TV.",
                         blocks: blocks)
    }

    private static func install() -> GuidePage {
        let blocks: [GuideBlock] = [
            .label("Install"),
            .steps([
                "Download Lunalyr-<version>.zip from the latest release on GitHub.",
                "Unzip it in Finder and move Lunalyr.app to your Applications folder before you open it, so updates can install later.",
                "Open Lunalyr from Applications.",
            ]),
            .place("github.com/WaterBotol/Lunalyr/releases", .releases),
            .label("The first time you open it"),
            .text("Lunalyr is made by one person without a paid Apple developer account, so it isn’t notarised and macOS warns you once. The app is open source; these steps just tell macOS you trust it."),
            .notes([
                GuideNote("macOS 15 Sequoia or later",
                          "Open Lunalyr and click Done. In System Settings › Privacy & Security, scroll to Security and click Open Anyway next to Lunalyr. Confirm, then click Open Anyway again."),
                GuideNote("macOS 14 Sonoma",
                          "Control-click Lunalyr.app in Finder, choose Open, then click Open in the dialog."),
            ]),
            .text("If you prefer Terminal, this removes the download quarantine from a copy you got from the releases page:"),
            .code("xattr -dr com.apple.quarantine /Applications/Lunalyr.app"),
            .label("Getting started"),
            .text("The first time, a short welcome walks you through your music player, permissions, a look, Karaoke and the rest. After an update that changes the welcome, it shows once more."),
            .place("Settings › Advanced › General and shortcuts › Show Welcome Again…", .settings(.about)),
        ]
        return GuidePage(topic: .install, hero: .appIcon,
                         lede: "Lunalyr runs on macOS 14 Sonoma or later. Installing takes a minute; the first launch needs one extra click.",
                         blocks: blocks)
    }

    // MARK: Lyrics on your desktop

    private static func layouts() -> GuidePage {
        let blocks: [GuideBlock] = [
            .layouts,
            .notes([
                GuideNote("Custom Mix", "Lets Lunalyr choose a layout to suit each song."),
                GuideNote("Change layout every song", "Rotates through the layouts you tick."),
                GuideNote("Every monitor its own", "Each display can have its own layout and background."),
                GuideNote("Remembered styles", "Keep a style for one song or one artist."),
            ]),
            .place("Settings › Look › Lyrics", .settings(.layout)),
        ]
        let count = LyricComposition.allCases.count
        return GuidePage(topic: .layouts, hero: nil,
                         lede: "\(count) ways to set the words, from calm to playful. Every layout works with every background.",
                         blocks: blocks)
    }

    private static func textMessages() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Bubbles typed as they’re sung", "Each line arrives as a grey bubble, word by word."),
                GuideNote("Sides that take turns", "The singer changes sides each verse; backing vocals, credits and duet lines reply from the other side."),
                GuideNote("Translations reply", "A line’s translation answers it in its own bubble from the other side."),
                GuideNote("Typing dots in the gaps", "The dots fill instrumental breaks until the next line."),
                GuideNote("Reactions", "Word symbols become one emoji reaction on a bubble."),
                GuideNote("Picture cards", "A line about a place, the rain, a call, a time and more arrives as a card with a moving picture."),
            ]),
            .label("The chat screen"),
            .text("With Text messages on a display, the whole wallpaper becomes a chat app. The song sits in the header with a seek bar and controls, and Up next runs down the side as conversations you can search."),
            .picture(.layout(.textMessages), aspect: 1.6, caption: "Text messages as a layout, over the song’s colours."),
            .place("Settings › Look › Lyrics › Text messages", .settings(.layout)),
        ]
        return GuidePage(topic: .textMessages, hero: .still("GuideChatScreen"),
                         lede: "Text messages turns the lyrics into a chat thread, with typing dots and emoji reactions.",
                         blocks: blocks)
    }

    private static func words() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Sung sweep",
                          "The default colour: words wait in grey, then fill with two soft colours from the album cover and lift a little as they’re sung. Colours you pick are drawn exactly as picked."),
                GuideNote("Action words",
                          "Words act out what they mean: burn glows like hot iron, frozen grows frost, rain ripples, broken snaps, tear rips, lock clicks shut, free blows away. They play in Book too, in ink; only dark stays still there. Phrases like fall apart play as one, paced to how long they’re sung."),
                GuideNote("Word symbols",
                          "A small symbol beside words such as heart, rain or fire."),
                GuideNote("Instrumental breaks",
                          "Three typing dots that move with the music fill the gap until the next line."),
            ]),
            .place("Settings › Look › Text › Colour", .settings(.lyricStyle)),
            .place("Settings › Look › Lyrics › Action words", .settings(.layout)),
            .label("Typefaces"),
            .typefaces,
            .text("Also any font installed on your Mac, or Google Fonts. Font variety mixes faces within a line."),
            .place("Settings › Look › Text", .settings(.lyricStyle)),
        ]
        return GuidePage(topic: .words, hero: .layout(.fable),
                         lede: "Every word is timed. How it arrives, what colour it turns and how it moves are yours to choose.",
                         blocks: blocks)
    }

    private static func openingTitles() -> GuidePage {
        let blocks: [GuideBlock] = [
            .label("Song title"),
            .chips(SongTitleShowing.allCases.map(\.title)),
            .notes([
                GuideNote(SongTitleShowing.atStart.title,
                          "The title and artist appear low on the left as the song begins, in the lyrics’ typeface, and leave a second before the first line."),
                GuideNote(SongTitleShowing.wholeSong.title,
                          "The title stays, quieter once the singing starts, so you always know what’s playing. With floating lyrics it gets a title card window of its own."),
                GuideNote("The album cover", "Shown beside the title unless you turn it off."),
                GuideNote("Your own colours", "The title is white unless you pick colours for the title, artist and album."),
            ]),
            .text("When no lyrics are found, the title stays for the whole song. In Karaoke, the Title menu sets its own intro card and corner title."),
            .place("Settings › Look › Lyrics › Shown with the lyrics", .settings(.layout)),
        ]
        return GuidePage(topic: .openingTitles, hero: nil,
                         lede: "A new song opens like a music video: its title, artist and cover, set on the wallpaper before the first line.",
                         blocks: blocks)
    }

    private static func backgrounds() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Music video", "The song’s official video, muted. Videos in your Music library come first; Search YouTube for videos finds the rest. Timing comes from its captions when it can."),
                GuideNote("Visualisers", "Scenes that move with the sound of your Mac, such as Nebula, Light Trails and Star Trails."),
                GuideNote("Line patterns", "Calm patterns drawn on your Mac."),
                GuideNote("Colour only", "A moving gradient in the album’s colours."),
                GuideNote("Your wallpaper", "Lyrics only, over the desktop picture you already have."),
                GuideNote("Image or video", "Import a picture, GIF or video of your own."),
            ]),
            .label("Looks"),
            .text("Custom Mix picks a background to suit each song. Looks save a whole wallpaper and lyric style at once; share one as a file or a short code."),
            .tip("Visualisers need Listen to my Mac’s sound (Settings › Look › Background) so Lunalyr can hear what your Mac plays. It’s analysed on your Mac and never recorded."),
            .place("Settings › Look › Background", .settings(.wallpaper)),
        ]
        return GuidePage(topic: .backgrounds, hero: .clip(.karaokeStage),
                         lede: "Choose what sits behind the lyrics, separately for each monitor.",
                         blocks: blocks)
    }

    private static func readings() -> GuidePage {
        let blocks: [GuideBlock] = [
            .chips(["Japanese · romaji", "Mandarin · pinyin", "Cantonese · jyutping", "Korean · revised romanisation"]),
            .notes([
                GuideNote("Under the line or in place of it", "Show the reading under the original, syllable by syllable as it’s sung, or instead of it."),
                GuideNote("Tone marks and accents", "Keep them, or leave them out for a plainer reading."),
                GuideNote("Translations", "From the lyric source when it has one, or made on your Mac by Apple’s translation engine (macOS 15 or later)."),
                GuideNote("Nothing leaves your Mac", "Lyrics are never sent anywhere to be translated."),
            ]),
            .place("Settings › Advanced › Readings and translation", .settings(.readings)),
        ]
        return GuidePage(topic: .readings, hero: .clip(.readings),
                         lede: "Lyrics in Japanese, Chinese or Korean can show how they’re read, and any song can show a translation.",
                         blocks: blocks)
    }

    // MARK: Karaoke

    private static func karaoke() -> GuidePage {
        let blocks: [GuideBlock] = [
            .text("Switch on Karaoke in the menu-bar panel. The panel becomes the karaoke settings, and the lyrics go full screen on the display you choose (a TV, say), covering its menu bar and Dock while you keep using the Mac’s own screen. Esc leaves full screen."),
            .label("The looks"),
            .karaokeLooks,
            .beside(.still("GuideMenuKaraoke"), size: CGSize(width: 240, height: 348), notes: [
                GuideNote("Backing vocals and duets", "In Stage, Neon and Band, backing vocals get a lane of their own with an aqua 3-2-1 before they come in. Duets colour the second singer’s lines."),
                GuideNote("Readings", "Readings › adds romanisation, a translation, or both."),
                GuideNote("Backgrounds", "The song’s music video; without one, muted K-drama clips, else your wallpaper. Or always the clips, a folder of your videos, or your wallpaper."),
                GuideNote("Between songs", "Karaoke pauses at the end of each song so the next singer can get ready."),
            ]),
        ]
        return GuidePage(topic: .karaoke, hero: .clip(.karaokeStage),
                         lede: "Lunalyr turns into a karaoke machine for a TV or second display, with a countdown into every verse.",
                         blocks: blocks)
    }

    private static func karaokeNight() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Scoring", "Off until you turn it on. Each microphone is scored out of 100 from how you sing against the lyrics’ timing and, while the Mac hears the song, its melody and key."),
                GuideNote("Microphones by name", "Pick each mic; an audio interface’s inputs count separately. The word you’re on glows with your voice."),
                GuideNote("Hear mics through this Mac", "Each mic through the Mac’s speakers with volume, echo, reverb and a Hall, Room or Stadium effect. Use headphones or speakers away from the mics."),
                GuideNote("Cheer Pad", "Applause, Cheer, Laugh and Wow sounds, and emoji that float up the TV."),
                GuideNote("End cards and ranking", "When a song ends, the score counts up beside the top scores of the last thirty days. Night stats show between songs."),
                GuideNote("Pitch strip", "Every singer’s notes, live, at the side of the screen."),
            ]),
            .picture(.still("GuideKaraokeControls"), aspect: 960.0 / 720.0,
                     caption: "Karaoke Controls: Now Playing, Scoring, microphones, the Cheer Pad and the ranking in one window."),
            .place("Window › Karaoke Controls…, or Karaoke Controls… in the menu-bar panel", .karaokeControls),
        ]
        return GuidePage(topic: .karaokeNight, hero: .clip(.karaokeNeon),
                         lede: "Score each singer, hear the mics through the Mac and keep the night in one window.",
                         blocks: blocks)
    }

    private static func singFromPhone() -> GuidePage {
        let blocks: [GuideBlock] = [
            .steps([
                "On the Mac, switch on Karaoke in the menu-bar panel.",
                "On your iPhone or iPad, open Music, play a song and turn on Sing.",
                "Open Control Center or the AirPlay menu and choose your Mac.",
                "Lunalyr follows the song AirPlayed to the Mac and puts its lyrics on the TV.",
            ]),
            .tip("How to Sing Along… in the karaoke panel walks you through it. Following AirPlay needs no permission. iPhone Mirroring carries no song details, so it can’t be followed."),
            .notes([
                GuideNote("More › Automatic", "Follows whichever player is playing, AirPlay included."),
                GuideNote("Karaoke videos in a browser", "A karaoke video playing in a browser is read as the song it names."),
            ]),
        ]
        return GuidePage(topic: .singFromPhone, hero: nil,
                         lede: "Karaoke follows AirPlay, so anyone can queue songs from Music on their phone.",
                         blocks: blocks)
    }

    // MARK: Around your Mac

    private static func menuBar() -> GuidePage {
        let blocks: [GuideBlock] = [
            .beside(.still(OnboardingStill.menuPanelName), size: CGSize(width: 260, height: 292), notes: [
                GuideNote("The song and the line", "Controls, progress, and the line being sung. Open the lyric sheet to see every line; click one to play from there."),
                GuideNote("Four buttons", "Lyrics, Wallpaper, Karaoke and Floating, on when lit."),
                GuideNote("Layout and Lyrics", "The layout, and where the lyrics came from: pick another result, search every source again, or tap to sync."),
                GuideNote("Timing", "Earlier and Later move the lyrics in 0.05-second steps, remembered for that recording."),
                GuideNote("More", "Which player to follow, your Discord status and Check for Updates…."),
            ]),
            .tip("Turn on Lyrics in the menu bar (Settings › App) to see the lyric beside the crescent."),
            .text("The menu bar can also hide on each display with no app windows open, so the wallpaper runs to the top edge. Move the pointer up there to bring it back. The microphone, camera and screen recording dots are hidden with it. Over music videos, the web visualisers and Karaoke’s backgrounds the top is black, fading into the picture. Off until you turn it on; Your wallpaper keeps the menu bar."),
            .place("Settings › App › \(AppPage.Name.hideMenuBar)", .settings(.menuBarAndShortcuts)),
        ]
        return GuidePage(topic: .menuBar, hero: nil,
                         lede: "Click the crescent in the menu bar. Everything you change often is one click away.",
                         blocks: blocks)
    }

    private static func floating() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Desktop, Floating or Both", "Choose per display: lyrics on the desktop, floating over your apps, or both. With Both, the floating lyrics show while a window is open on that display, and leave when only the desktop is."),
                GuideNote("The switch", "Floating in the menu-bar panel turns it on and off. The Shortcuts action Float Lyrics Over Apps does too."),
                GuideNote("Size and place", "Small, medium or large, and Edit position… to drag the lyrics where you want them."),
                GuideNote("The title card", "With Song title › Whole song, the title floats in a card window of its own."),
            ]),
            .text("Clicks go through floating lyrics to the app under them, except while you edit their position. Under Reduce Transparency they sit on a solid panel instead of a shade."),
            .place("Settings › App › \(AppPage.Name.place)", .settings(.general)),
        ]
        return GuidePage(topic: .floating, hero: nil,
                         lede: "Show the lyrics over your apps instead of on the desktop, for when your windows cover the wallpaper.",
                         blocks: blocks)
    }

    private static func desktopPlayer() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Rest the pointer", "On an uncovered part of the desktop to see what’s playing, with its controls."),
                GuideNote("Swipe for another song", "Two fingers up throw the card away for the next song; two fingers down bring back the one before."),
                GuideNote("The real Up Next", "Music’s own queue: what played earlier and what’s next."),
                GuideNote("Search", "Find a song and play it next."),
                GuideNote("What’s next", "The next two songs’ covers stand behind the card when their order is known."),
                GuideNote("Over Book", "The page closes into its book on a desk, and the shut book is the player. The album's colours choose the desk. Move away and it opens again. For the usual player there, choose Standard for Player over Book."),
                GuideNote("From anywhere", "Search and Queue… in the menu-bar panel, or ⌃⌥⌘S once you switch that shortcut on."),
            ]),
            .place("Settings › App › \(AppPage.Name.player)", .settings(.menuBarAndShortcuts)),
        ]
        return GuidePage(topic: .desktopPlayer, hero: .still("GuidePlayer"),
                         lede: "A player on your desktop, under your windows, with search and the queue.",
                         blocks: blocks)
    }

    private static func lyricCards() -> GuidePage {
        let blocks: [GuideBlock] = [
            .beside(.still("GuideLyricCard"), size: CGSize(width: 300, height: 303), notes: [
                GuideNote("Pick the lines", "The current line is chosen; click more lines, or Whole song."),
                GuideNote("Picture or clip", "Save or copy a picture, or a short MP4 clip that plays the lines as they were sung."),
                GuideNote("Its look", "Follow the wallpaper’s layout or pick one; album colours or your own picture, GIF or video behind it."),
                GuideNote("Sound", "A clip can carry the song, or audio or a video’s sound you add."),
            ]),
            .place("Open Lyric Card… in the menu-bar panel, or ⌃⌥⌘C with shortcuts on", nil),
        ]
        return GuidePage(topic: .lyricCards, hero: nil,
                         lede: "Turn the line you’re hearing into a picture or a short clip in the song’s colours, ready to share.",
                         blocks: blocks)
    }

    private static func discord() -> GuidePage {
        let blocks: [GuideBlock] = [
            .label("Discord status"),
            .chips(DiscordStatusChoice.allCases.map(\.title)),
            .text("Your Discord status shows the line being sung, the song and line, the song, or the artist. It needs the Discord desktop app, and it’s off until you turn it on."),
            .notes([
                GuideNote("Buttons", "Play this song and Get Lunalyr buttons on your profile, or Join for listening along."),
                GuideNote("While paused", "Keep showing while paused, or clear the status when the music stops."),
            ]),
            .label("Listen along"),
            .text("Let friends follow your song in their own player: they open your link or paste its code into Join in their menu-bar panel. Listen along needs a relay you run; leave it empty to keep listen-along off."),
            .place("Settings › Advanced › Discord and sharing", nil),
        ]
        return GuidePage(topic: .discord, hero: .discord,
                         lede: "Show friends what you’re singing, and let them listen with you.",
                         blocks: blocks)
    }

    private static func shortcuts() -> GuidePage {
        let blocks: [GuideBlock] = [
            .text("System-wide keys, off until you turn them on. They need no Accessibility permission: only these exact combinations reach Lunalyr. Switch any one off on its own, or use ⌃⇧⌘ instead of ⌃⌥⌘."),
            .keyboardShortcuts,
            .place("Settings › App › \(AppPage.Name.shortcuts)", .settings(.menuBarAndShortcuts)),
            .label("In the Shortcuts app"),
            .text("Lunalyr’s actions work in Shortcuts, Spotlight and Siri, and in automations of your own:"),
            .intents,
        ]
        return GuidePage(topic: .shortcuts, hero: nil,
                         lede: "Show or hide the lyrics, nudge the timing and switch layouts without opening anything.",
                         blocks: blocks)
    }

    // MARK: Lyrics and players

    private static func sources() -> GuidePage {
        let blocks: [GuideBlock] = [
            .text("Lunalyr asks the lyric services you have turned on and keeps the best-timed result: word-by-word timing beats line timing, whatever the source. The source’s place in the list only breaks a tie."),
            .sources,
            .notes([
                GuideNote("Wrong lyrics?", "In the menu-bar panel: pick another result for this song, or search every source again."),
                GuideNote("Your own files", "Import an LRC or TTML file for the song that is playing."),
                GuideNote("Reorder or turn off", "Drag sources into your own order, or switch any off."),
                GuideNote("Look ahead in the queue", "Fetches the next songs’ lyrics early, so they’re ready when the song changes."),
            ]),
            .place("Settings › This song", .settings(.timing)),
        ]
        return GuidePage(topic: .sources, hero: nil,
                         lede: "\(LyricSourceID.allCases.count) lyric services, asked together. The best-timed lyrics win.",
                         blocks: blocks)
    }

    private static func players() -> GuidePage {
        let blocks: [GuideBlock] = [
            .label("Apps"),
            .chips(["Music", "Spotify", "VLC", "Swinsian", "VOX"]),
            .text("Music and Spotify work straight away; turn on VLC, Swinsian and VOX if you use them."),
            .label("In your browser"),
            .chips(["YouTube Music", "SoundCloud", "Amazon Music"]),
            .text("In Safari, Chrome, Arc, Brave or Edge, once you turn on web players. Each browser also needs Allow JavaScript from Apple Events."),
            .label("AirPlay and everything else"),
            .text("Songs AirPlayed to the Mac from an iPhone or iPad, and apps that show what they play in Control Center."),
            .notes([
                GuideNote("More › Automatic", "Follows whichever is playing. Choosing one means Lunalyr never sends the others anything."),
                GuideNote("Lyric timing per recording", "Nudges you make are remembered for that recording, in whichever player."),
            ]),
            .place("Settings › Advanced › General and shortcuts › Music players", .settings(.players)),
        ]
        return GuidePage(topic: .players, hero: nil,
                         lede: "Lunalyr follows the apps you already use.",
                         blocks: blocks)
    }

    // MARK: Help

    private static func accessibility() -> GuidePage {
        let blocks: [GuideBlock] = [
            .notes([
                GuideNote("Reduce Motion", "Words fade instead of moving, and recordings in the guide and welcome hold still."),
                GuideNote("Increase Contrast", "Stronger edges and text throughout Settings, the panel and the guide."),
                GuideNote("Reduce Transparency", "Solid panels instead of glass and shades."),
                GuideNote("VoiceOver and the keyboard", "Settings, the welcome and this guide work with VoiceOver and keyboard navigation."),
                GuideNote("Flashes", "Visualisers flash at most three times a second."),
                GuideNote("Lyric size", "Make the lyrics larger in Settings › Look › Text › Lyric size."),
            ]),
            .place("System Settings › Accessibility › Display", .system(.displayAccessibility)),
        ]
        return GuidePage(topic: .accessibility, hero: nil,
                         lede: "Lunalyr follows the accessibility settings you already have.",
                         blocks: blocks)
    }

    private static func permissions() -> GuidePage {
        let rows: [GuidePermission] = [
            GuidePermission(name: "Automation", symbol: "music.note", need: "Needed",
                            text: "To read the playing song and its position from your player, and to make its buttons work. macOS asks once per player.",
                            pane: .automation),
            GuidePermission(name: "System Audio Recording", symbol: "waveform", need: "For visualisers and karaoke",
                            text: "So visualisers, the beat in instrumental breaks and Karaoke’s pitch score can hear what the Mac plays. Analysed on your Mac, never recorded.",
                            pane: .systemAudioRecording),
            GuidePermission(name: "Microphone", symbol: "mic", need: "For karaoke scoring",
                            text: "Only for Karaoke scoring and Hear mics, and only the microphones you pick.",
                            pane: .microphone),
            GuidePermission(name: "Screen Recording", symbol: "rectangle.dashed", need: "Rarely",
                            text: "Only for the older Screen recording compatibility capture, before macOS 14.2.",
                            pane: .screenRecording),
        ]
        let blocks: [GuideBlock] = [
            .permissions(rows),
            .text("macOS asks for each only when it’s needed. Following AirPlay needs no permission."),
            .label("Privacy"),
            .notes([
                GuideNote("No accounts, no tracking", "No analytics and no ads."),
                GuideNote("Sound stays on your Mac", "System audio and microphones are reduced to numbers and dropped; nothing is recorded or uploaded."),
                GuideNote("To find lyrics", "The song’s title, artist, album and length go to the lyric services you’ve turned on."),
                GuideNote("Off until you turn them on", "Discord status, YouTube search, listen along, web players, Karaoke scoring and Hear mics."),
            ]),
            .text("The karaoke ranking stays on your Mac for thirty days. Updates ask GitHub once a day whether a new version is out, sending nothing about your Mac. The full detail, service by service, is in PRIVACY.md in the project."),
        ]
        return GuidePage(topic: .permissions, hero: nil,
                         lede: "What Lunalyr may ask for, why, and what never leaves your Mac.",
                         blocks: blocks)
    }

    private static func updating() -> GuidePage {
        let blocks: [GuideBlock] = [
            .label("Updates"),
            .text("Once a day Lunalyr checks quietly for a new release. When there is one, the crescent turns into a violet circle with a down arrow: click it and choose Update… to see what’s new and install it, or Later. Nothing downloads or installs until you choose."),
            .notes([
                GuideNote("Check for Updates…", "Under More in the menu-bar panel, and in Settings › Advanced › General and shortcuts."),
                GuideNote("What’s new", "After an update, a card in the menu-bar panel lists what changed."),
            ]),
            .place("Settings › Advanced › General and shortcuts › Check for updates automatically", .settings(.about)),
            .label("Uninstall"),
            .text("Quit Lunalyr and move it to the Bin. To remove its data too, delete these folders and reset its preferences. Lunalyr’s files still use its original project name, Verso Custom, so these are Lunalyr’s own:"),
            .code("~/Library/Application Support/Verso Custom/Lyrics\n~/Library/Application Support/Verso/Fonts\n~/Library/Application Support/Lunalyr/Wallpapers"),
            .code("defaults delete local.verso.custom"),
        ]
        return GuidePage(topic: .updating, hero: nil,
                         lede: "Lunalyr updates itself when you say so, and leaves nothing behind when you remove it.",
                         blocks: blocks)
    }

    private static func faq() -> GuidePage {
        let questions: [GuideQuestion] = [
            GuideQuestion("No lyrics appear", [
                .text("Make sure a song is playing in a player Lunalyr follows, and that the player is on in Settings › Advanced › General and shortcuts › Music players."),
                .text("Check that Lunalyr may control your player in System Settings › Privacy & Security › Automation. If you declined and Lunalyr isn’t listed, run this and open Lunalyr again to be asked once more:"),
                .code("tccutil reset AppleEvents local.verso.custom"),
                .text("The menu-bar panel’s Lyrics row shows where lyrics came from. If no source had them, choose Search Every Source Again in its menu, turn on more sources in Settings › Advanced › Timing and sources, or import an LRC or TTML file in Settings › This song."),
            ]),
            GuideQuestion("The wrong lyrics, or lyrics early or late", [
                .text("Choose Wrong lyrics? in the menu-bar panel to pick another result. For timing, use Earlier and Later, or Tap to sync in the Lyrics row’s menu; it’s saved for that recording. For a music video out of step, use Video earlier and Video later, or let it time itself from the video’s captions."),
            ]),
            GuideQuestion("The visualiser or Karaoke’s pitch score doesn’t hear the music", [
                .text("Turn on Listen to my Mac’s sound in Settings › Look › Background and look for Receiving audio."),
                .text("Check that Lunalyr is allowed under System Settings › Privacy & Security › Screen & System Audio Recording. Because releases aren’t signed with a paid certificate, macOS can forget this, and Automation, after an update: turn Lunalyr off and on again there, then choose Reconnect."),
                .text("Reporting a bug? Include Copy Audio Diagnostics from Settings › Advanced › Performance."),
            ]),
            GuideQuestion("I can’t find the menu-bar icon", [
                .text("Lunalyr has no Dock icon while its windows are closed. On a MacBook with a notch, icons can hide behind it when the menu bar is crowded: quit a few menu-bar apps or use a menu-bar manager. Opening Lunalyr again from Applications or Spotlight opens Settings."),
            ]),
            GuideQuestion("macOS says Lunalyr can’t be opened, or is damaged", [
                .text("Releases aren’t notarised, so follow Install and first launch in this guide. If macOS says the app is damaged, unzip the download again with Finder, since some unarchivers break the signature, then clear the quarantine flag:"),
                .code("xattr -dr com.apple.quarantine /Applications/Lunalyr.app"),
            ]),
            GuideQuestion("Check for Updates doesn’t work", [
                .text("Make sure Lunalyr is in Applications and was opened from there: an app opened from Downloads runs from a temporary, read-only copy the updater can’t replace. Move it, open it again and check once more, or download the latest release by hand."),
            ]),
            GuideQuestion("Lunalyr uses a lot of CPU, GPU or battery", [
                .text("In Settings › Advanced › Performance, choose 30 fps, keep Follow macOS Low Power Mode on, set what happens On battery, and consider Pause fully covered wallpapers. Visualisers, music videos and animated effects cost more than Line patterns, Colour only or Your wallpaper. Close Settings when you’re not using it: its live preview renders too."),
            ]),
            GuideQuestion("Is there a Windows version?", [
                .text("Yes: Lunalyr-Windows.exe is on the same release page. It has the lyric engine, layouts, backgrounds, music videos, readings, floating lyrics, the desktop player, lyric cards and Discord status; Karaoke, Text messages, AirPlay and on-device translation are Mac-only for now. Windows SmartScreen warns the first time: click More info, then Run anyway."),
            ]),
        ]
        let blocks: [GuideBlock] = [
            .faq(questions),
            .place("Still stuck? Open a bug report on GitHub.", .bugReport),
        ]
        return GuidePage(topic: .faq, hero: nil,
                         lede: "Answers to what people ask most. Click a question to open it.",
                         blocks: blocks)
    }
}
