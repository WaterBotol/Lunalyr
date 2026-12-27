import SwiftUI

// MARK: - The guide's pages
//
// How to do things, and what to do when something is wrong: a few sentences
// or steps each. What Settings already says next to a setting is left to
// Settings. The guide never opens by itself; it opens from the menu bar
// (Guide), the Help menu and Settings › App (`LunalyrNavigation.openGuide`).
//
// Pages are data. In their text, **bold** marks words that are on the
// screen (without the … some end in); a test checks every "Settings › …" path. The keyboard shortcuts
// and each browser's steps are read from the app.

/// The groups of pages in the sidebar.
enum GuideSection: String, CaseIterable, Identifiable {
    case howTo, fixes, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .howTo: return "How to"
        case .fixes: return "If something’s wrong"
        case .about: return "About Lunalyr"
        }
    }

    var topics: [GuideTopic] { GuideTopic.allCases.filter { $0.section == self } }
}

/// One page of the guide.
enum GuideTopic: String, CaseIterable, Identifiable {
    case look, timing, wrongLyrics, overWindows, musicVideos, translate, player, karaoke, card, discord, wallpaperOnly, shortcuts, battery
    case noLyrics, stillBackground, noIcon
    case privacy, updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .look: return "Change the look"
        case .timing: return "Fix early or late lyrics"
        case .wrongLyrics: return "Fix wrong lyrics"
        case .overWindows: return "Show lyrics over your windows"
        case .musicVideos: return "Play the music video"
        case .translate: return "Translate lyrics"
        case .player: return "Use the player on the desktop"
        case .karaoke: return "Sing karaoke"
        case .card: return "Share a line as a picture"
        case .discord: return "Show your song on Discord"
        case .wallpaperOnly: return "Use just the wallpaper"
        case .shortcuts: return "Use keyboard shortcuts"
        case .battery: return "Use less battery"
        case .noLyrics: return "No lyrics show up"
        case .stillBackground: return "The background won’t move"
        case .noIcon: return "The menu bar icon is missing"
        case .privacy: return "Permissions and privacy"
        case .updates: return "Update or remove Lunalyr"
        }
    }

    var section: GuideSection {
        switch self {
        case .look, .timing, .wrongLyrics, .overWindows, .musicVideos, .translate, .player, .karaoke, .card, .discord, .wallpaperOnly, .shortcuts, .battery:
            return .howTo
        case .noLyrics, .stillBackground, .noIcon: return .fixes
        case .privacy, .updates: return .about
        }
    }

    var page: GuidePage { GuideBook.page(self) }
}

// MARK: - What a page is made of

/// Where a page's button goes.
enum GuideLink: Hashable {
    case settings(SettingsDestination)
    case system(SystemSettingsPane)
    case karaokeControls
    case help
    case bugReport
    /// Setting up listening along: the relay's window (`RelaySetup`).
    case listenAlong
    /// How to make a relay, step by step.
    case relay

    static let helpURL = URL(string: "https://github.com/WaterBotol/Lunalyr/blob/main/docs/HELP.md")!
    static let relayURL = URL(string: "https://github.com/WaterBotol/Lunalyr/blob/main/relay/README.md#deploy-your-own-relay")!
    static let bugReportURL = URL(string: "https://github.com/WaterBotol/Lunalyr/issues/new/choose")!

    var title: String {
        switch self {
        case .settings: return "Open in Settings"
        case .system: return "Open System Settings"
        case .karaokeControls: return "Open Karaoke Controls"
        case .help: return "More help online"
        case .bugReport: return "Report a problem"
        case .listenAlong: return "Set up…"
        case .relay: return "Do it by hand instead"
        }
    }
}

/// One permission: what it's for and the pane that changes it.
struct GuidePermission: Hashable {
    let name: String
    let text: String
    let pane: SystemSettingsPane
}

enum GuideBlock: Hashable {
    /// A paragraph.
    case text(String)
    /// A small heading over what follows.
    case heading(String)
    /// Numbered steps.
    case steps([String])
    /// A Terminal command, selectable, with Copy.
    case code(String)
    /// A button.
    case link(GuideLink)
    /// The keyboard shortcuts, with the keys in use.
    case shortcuts
    /// How each browser on this Mac lets Lunalyr read its pages.
    case browsers
    /// What Lunalyr may be allowed, with the pane for each.
    case permissions([GuidePermission])

    /// The words in it, as shown, without the marks for bold.
    @MainActor var words: [String] {
        let words: [String]
        switch self {
        case .text(let text), .heading(let text), .code(let text): words = [text]
        case .steps(let steps): words = steps
        case .link(let link): words = [link.title]
        case .shortcuts: words = GlobalHotkeys.Action.allCases.map(\.title)
        case .browsers: words = Self.steps(for: PlayerKind.browsers)
        case .permissions(let rows): words = rows.flatMap { [$0.name, $0.text] }
        }
        return words.map { $0.replacingOccurrences(of: "**", with: "") }
    }

    /// Each browser's own steps (`WebScriptingNotice`), those that go the
    /// same way in one sentence: "In Chrome, Arc and Brave, choose View › …".
    static func steps(for browsers: [PlayerKind]) -> [String] {
        var ways: [(names: [String], how: String)] = []
        for browser in browsers {
            let parts = WebScriptingNotice.steps(for: browser).components(separatedBy: ", ")
            guard parts.count > 1, parts[0].hasPrefix("In ") else { continue }
            let name = String(parts[0].dropFirst(3)), how = parts.dropFirst().joined(separator: ", ")
            if let known = ways.firstIndex(where: { $0.how == how }) { ways[known].names.append(name) } else { ways.append(([name], how)) }
        }
        return ways.map { "In \(OnboardingCopy.list($0.names)), \($0.how)" }
    }
}

struct GuidePage {
    let topic: GuideTopic
    /// The film, or a still picture, over the words.
    var clip: AppClip?
    let blocks: [GuideBlock]
    /// Its clip, once there is one to show.
    var shownClip: AppClip? { clip.flatMap { $0.exists ? $0 : nil } }
}

// MARK: - The pages

enum GuideBook {
    static func page(_ topic: GuideTopic) -> GuidePage {
        switch topic {
        case .look: return GuidePage(topic: topic, clip: .look, blocks: look)
        case .timing: return GuidePage(topic: topic, clip: .timing, blocks: timing)
        case .wrongLyrics: return GuidePage(topic: topic, blocks: wrongLyrics)
        case .overWindows: return GuidePage(topic: topic, clip: .windows, blocks: overWindows)
        case .musicVideos: return GuidePage(topic: topic, blocks: musicVideos)
        case .translate: return GuidePage(topic: topic, clip: .translate, blocks: translate)
        case .player: return GuidePage(topic: topic, clip: .player, blocks: player)
        case .karaoke: return GuidePage(topic: topic, clip: .karaoke, blocks: karaoke)
        case .card: return GuidePage(topic: topic, blocks: card)
        case .discord: return GuidePage(topic: topic, clip: .discord, blocks: discord)
        case .wallpaperOnly: return GuidePage(topic: topic, blocks: wallpaperOnly)
        case .shortcuts: return GuidePage(topic: topic, blocks: shortcuts)
        case .battery: return GuidePage(topic: topic, blocks: battery)
        case .noLyrics: return GuidePage(topic: topic, blocks: noLyrics)
        case .stillBackground: return GuidePage(topic: topic, blocks: stillBackground)
        case .noIcon: return GuidePage(topic: topic, blocks: noIcon)
        case .privacy: return GuidePage(topic: topic, blocks: privacy)
        case .updates: return GuidePage(topic: topic, blocks: updates)
        }
    }

    // MARK: How to

    private static let look: [GuideBlock] = [
        .text("Open **Settings › Look** and click a picture. Your desktop changes straight away. If you don’t like it, choose **Edit › Undo**."),
        .text("**Ready-made** has mixes: layouts that take turns within a song. **Lyrics**, **Background** and **Text** change one thing each."),
        .text("To keep a look for one song or artist, play the song and click **This song** or **This artist**."),
        .link(.settings(.layout)),
    ]

    private static let timing: [GuideBlock] = [
        .steps([
            "Play the song and open **Settings › This song**.",
            "Click **They’re late** or **They’re early** until the words match the singing.",
            "If they’re a long way out, click **Tap along to fix it**. Then press any key each time a new line starts.",
        ]),
        .text("Lunalyr remembers it for that song. You can also use **Earlier** and **Later** in the menu bar."),
        .link(.settings(.timing)),
    ]

    private static let wrongLyrics: [GuideBlock] = [
        .steps([
            "Play the song and open **Settings › This song**.",
            "Next to **Wrong lyrics?**, click **Choose** and pick another version.",
            "If none of them are right, change the song or artist name there and click **Search**.",
        ]),
        .text("Have the lyrics as an LRC or TTML file? Click **Import** on the same page."),
        .text("Lunalyr remembers what you picked for that song."),
        .link(.settings(.timing)),
    ]

    private static let overWindows: [GuideBlock] = [
        .text("Open **Settings › App** and choose **Over my windows** or **Both**. With **Both**, they float only while a window is open."),
        .text("To move them, click the moon in the menu bar, then **Move the floating lyrics**. Drag a corner to change the size."),
        .text("You can click straight through them to whatever is underneath."),
        .link(.settings(.general)),
    ]

    private static let musicVideos: [GuideBlock] = [
        .steps([
            "Open **Settings › Look › Background** and choose **Music video**.",
            "Turn on **Find videos for me**. Lunalyr then looks on YouTube, which gets the song’s title and artist.",
        ]),
        .text("With that off, you only see videos from your own Music library. The video never plays sound."),
        .text("If the video is out of step, click the moon in the menu bar and use **Earlier** and **Later** next to **Video timing**. If it’s the wrong video, choose **Search YouTube** there."),
        .link(.settings(.wallpaper)),
    ]

    private static let translate: [GuideBlock] = [
        .text("Open **Settings › This song** and turn on **Translation**. For Japanese, Korean and Chinese songs, **Romaji and other readings** shows how the words sound."),
        .text("If a song has no translation, your Mac makes one. That needs macOS 15 or later, and you may have to download the language first in **Settings › Advanced › Readings and translation**."),
        .link(.settings(.timing)),
    ]

    private static let player: [GuideBlock] = [
        .text("Rest the pointer on an empty part of the desktop and the player comes up."),
        .text("Swipe up on it with two fingers for the next song, or down for the last one. The two small buttons at the bottom open search and the queue."),
        .text("You can change how it looks, or turn it off, in **Settings › App › Player on the desktop**."),
        .link(.settings(.general)),
    ]

    private static let karaoke: [GuideBlock] = [
        .steps([
            "Click the moon in the menu bar, then **Karaoke**.",
            "To use a TV or second screen, pick it under **Full screen**. Press Esc to leave full screen.",
            "Want a score? Turn on **Scoring** and pick your microphone. macOS asks if Lunalyr can use it.",
        ]),
        .text("To play songs from an iPhone, open Music, turn on Sing, and AirPlay the song to this Mac. The lyrics follow it."),
        .text("Echo, cheering and top scores are in **Karaoke Controls**."),
        .link(.karaokeControls),
    ]

    private static let card: [GuideBlock] = [
        .steps([
            "Click the moon in the menu bar, then **Open Lyric Card**.",
            "Click the lines you want.",
            "Click **Copy** to paste it somewhere, or **Save** to keep it.",
        ]),
        .text("It can also save a short video of the lines."),
    ]

    private static let discord: [GuideBlock] = [
        .steps([
            "Open the Discord app on this Mac. Discord in a browser can’t show it.",
            "Turn on **Show my music on Discord** in **Settings › App**.",
            "If nothing shows, open Discord’s own settings and turn on sharing your activity, under Activity Privacy.",
        ]),
        .text("Friends see the line being sung under your name. Your profile has the song, its cover and how far along it is. It clears when you pause."),
        .text("To show the song or the artist instead of the line, go to **Settings › Advanced › Discord and sharing**."),
        .link(.settings(.sharing)),
        .heading("Listen along with friends"),
        .text("Friends hear what you play, in time, in their own Music or Spotify. Without Lunalyr, they can follow it on a web page."),
        .text("It needs a relay: a small server of your own that tells their Lunalyr which song you’re on and how far along it is. No sound goes through it. Anyone with your link can see the song while you share."),
        .steps([
            "Make a free Cloudflare account. It asks for no card.",
            "Click **Set up…** below. It opens Cloudflare for a key; paste the key, and Lunalyr puts the relay there for you.",
            "In **Discord and sharing**, turn on **Let friends listen along** and send them the link.",
        ]),
        .link(.listenAlong),
        .link(.relay),
    ]

    private static let wallpaperOnly: [GuideBlock] = [
        .text("Turn on **Wallpaper only** in **Settings › App**. The lyrics go, and Lunalyr leaves your music app alone."),
        .text("Pick a background and its colours in **Settings › Look**, or click the moon. **Follow the day** changes the colours slowly from morning to night."),
        .text("Backgrounds move with whatever your Mac is playing; macOS asks once whether Lunalyr may hear it. Turn **Move to the music** off and they drift by themselves."),
        .text("It draws 30 frames a second to save power. **Smoothness** has more and fewer."),
        .text("Turn **Wallpaper only** off and your lyrics are back as you had them."),
        .link(.settings(.general)),
    ]

    private static let shortcuts: [GuideBlock] = [
        .text("Turn on **Keyboard shortcuts** in **Settings › App**. They work in any app."),
        .shortcuts,
        .text("You can turn each one on or off in **Settings › Advanced › General and shortcuts**. Lunalyr is in Apple’s Shortcuts app too."),
        .link(.settings(.menuBarAndShortcuts)),
    ]

    private static let battery: [GuideBlock] = [
        .text("On battery, your wallpaper and lyrics stay, and everything moves at 30 frames a second. That is **Save battery when unplugged** in **Settings › App**: turn it off to have them just as when plugged in."),
        .text("To save more, go to **Settings › Advanced › Performance** and change **On battery**."),
        .text("To hold everything still right now, click the moon in the menu bar, then **Wallpaper**. Click it again to start."),
        .link(.settings(.performance)),
    ]

    // MARK: If something's wrong

    private static let noLyrics: [GuideBlock] = [
        .text("Check that a song is playing. Then click the moon in the menu bar and check that **Lyrics** is lit."),
        .heading("Lunalyr isn’t allowed to see your music"),
        .text("In **System Settings › Privacy & Security › Automation**, turn on your music player under Lunalyr."),
        .link(.system(.automation)),
        .text("If Lunalyr isn’t in that list, paste this into Terminal, then open Lunalyr again. macOS will ask you again."),
        .code("tccutil reset AppleEvents local.verso.custom"),
        .heading("You play music in a browser"),
        .text("Turn on **Follow web players** in **Settings › App**. The browser has to allow it as well:"),
        .browsers,
        .heading("You use VLC, Swinsian or VOX"),
        .text("Turn them on in **Settings › Advanced › General and shortcuts › Music players**."),
        .heading("It’s only this song"),
        .text("Its lyrics may not be online yet. You can add your own file in **Settings › This song**."),
        .link(.settings(.timing)),
    ]

    private static let stillBackground: [GuideBlock] = [
        .text("On battery, it may be plain or slow on purpose, if you chose that. You can change it in **Settings › Advanced › Performance**."),
        .text("With the **Book** layout, the page covers the background. Pick another layout in **Settings › Look › Lyrics** to see it."),
        .text("Plugged in? Click the moon in the menu bar and check that **Wallpaper** is lit."),
        .heading("It moves, but not with the music"),
        .steps([
            "In **Settings › Look › Background**, pick one under **Moves with the music**.",
            "Turn on **Listen to my Mac’s sound**. This needs macOS 14.2 or later.",
            "In **System Settings › Privacy & Security › Screen & System Audio Recording**, check that Lunalyr is on. If it is, turn it off and on again. macOS sometimes forgets it after an update.",
        ]),
        .link(.system(.systemAudioRecording)),
    ]

    private static let noIcon: [GuideBlock] = [
        .text("On a MacBook with a notch, icons hide behind it when the menu bar is full. Quit an app or two up there and the moon comes back."),
        .text("You can also open Lunalyr again from Applications. That opens Settings."),
    ]

    // MARK: About Lunalyr

    private static let privacy: [GuideBlock] = [
        .permissions([
            GuidePermission(name: "Automation", text: "Needed, to see which song is playing. Also for browsers, if you play music there.", pane: .automation),
            GuidePermission(name: "System audio", text: "Optional. For backgrounds that move with the music, and karaoke’s tunes.", pane: .systemAudioRecording),
            GuidePermission(name: "Microphone", text: "Optional. Only for karaoke, and only the microphones you pick.", pane: .microphone),
        ]),
        .text("The welcome asks about all of them on one page. To see it again, click **Show Welcome Again** in **Settings › Advanced › General and shortcuts**."),
        .text("You don’t need an account, and Lunalyr doesn’t track you. It never uploads sound, and records some only when you save a lyric card with the song in it."),
        .text("To find lyrics, it sends the song’s title, artist, album and length to lyric services. You can turn each one off in **Settings › Advanced › Timing and sources**."),
        .text("Once a day it asks GitHub if there’s a new version."),
    ]

    private static let updates: [GuideBlock] = [
        .text("When there’s a new version, the moon turns into a violet circle with an arrow. Click it, then **Update**."),
        .text("If the update won’t install, move Lunalyr to your Applications folder and open it from there."),
        .text("Afterwards, macOS may ask for the same permissions again. That’s normal."),
        .heading("Remove Lunalyr"),
        .text("Quit it and move it to the Bin. To remove its files as well, delete these folders:"),
        .code("~/Library/Application Support/Lunalyr\n~/Library/Application Support/Verso Custom\n~/Library/Application Support/Verso/Fonts"),
        .text("Then paste this into Terminal to clear its settings:"),
        .code("defaults delete local.verso.custom"),
    ]
}
