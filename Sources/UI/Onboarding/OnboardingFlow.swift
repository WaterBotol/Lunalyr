import AppKit
import Combine

// MARK: - Onboarding: the steps and what moving between them does
//
// Seven steps, one window (`OnboardingWindowController`), dark and
// cinematic, each opening on a recording of the app (OnboardingStage.swift).
// The flow is a plain model,
// so the order of things -- and above all when macOS may ask about a player
// -- can be tested without a window:
//
//     let flow = OnboardingFlow(models: models, firstRun: true) { ending in … }
//     flow.advance()      // Welcome → Your music: starts following the players, silently
//     flow.advance()      // Your music → Sound: macOS asks about players it hasn't yet
//     flow.advance()      // Sound → Look: macOS asks about the microphone, then system audio
//     flow.finish(.openSettings)   // from the last step, Encore
//
// Nothing here asks a permission on its own: following the players starts
// without prompts, macOS's prompts come only from Continue on the music and
// Sound steps (which say so) or from Allow Access…, and System Settings
// opens only from Open Privacy Settings.

/// How onboarding ended.
enum OnboardingEnding: Equatable {
    /// Open Settings: finish, then show Settings (first run only).
    case openSettings
    /// Done.
    case done
    /// The window's close button (or ⌘W) before the end.
    case closed
}

@MainActor
final class OnboardingFlow: ObservableObject {
    enum Step: Int, CaseIterable, Identifiable, Comparable {
        case welcome, music, sound, look, lyrics, karaoke, extras

        var id: Int { rawValue }

        /// The step's name, for VoiceOver and the snapshot index. (Each
        /// page's large title is its own line: `OnboardingCopy`.)
        var title: String {
            switch self {
            case .welcome: return "Welcome"
            case .music: return "Your music"
            case .sound: return "Sound & microphone"
            case .look: return "Look"
            case .lyrics: return "Lyrics"
            case .karaoke: return "Karaoke"
            case .extras: return "Extras & menu bar"
            }
        }

        /// "Step 2 of 7": the progress rule, to VoiceOver.
        var position: String { "Step \(rawValue + 1) of \(Self.allCases.count)" }

        /// "02 / 07", beside the progress rule.
        var counter: String { String(format: "%02d / %02d", rawValue + 1, Self.allCases.count) }

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// The look step's four parts: the wallpaper, the lyrics' layout, their
    /// typeface, and music videos.
    enum LookPart: String, CaseIterable, Identifiable {
        case wallpaper, layout, typeface, video
        var id: String { rawValue }
        var title: String {
            switch self {
            case .wallpaper: return "Wallpaper"
            case .layout: return "Layout"
            case .typeface: return "Typeface"
            case .video: return "Video"
            }
        }
    }

    @Published private(set) var step: Step
    /// Which part of the look step is showing; kept here so Back returns to it.
    @Published var lookPart: LookPart = .wallpaper
    /// The karaoke look whose recording the karaoke step shows (a picture
    /// only: choosing it sets nothing).
    @Published var karaokeLook: KaraokeLook = .stage
    /// First run: finishing can open Settings. Shown again from Settings ›
    /// General, the same steps run and finishing just closes.
    let firstRun: Bool
    let models: LunalyrModels
    /// The microphone and system audio (the models' unless given).
    let soundAccess: SoundAccess
    /// Closes the window, saying how it ended.
    var onFinish: (OnboardingEnding) -> Void

    /// Floating lyrics (the menu bar's Floating switch) and translating on
    /// this Mac: kept outside `LunalyrModels`, in the app's own preferences.
    /// The snapshot harness and tests swap in `OnboardingSwitch.fixed`.
    var floatingLyrics: OnboardingSwitch = .floatingLyrics
    var machineTranslation: OnboardingSwitch = .machineTranslation
    var learnTunes: OnboardingSwitch = .learnTunes

    /// Where the lyric styles are kept, for the typeface choice; the app's
    /// preferences, or a test's suite.
    private let styleDefaults: UserDefaults
    /// Rereads the style not being edited after the typeface choice wrote it.
    private let reloadStyles: @MainActor () -> Void

    init(models: LunalyrModels, firstRun: Bool, step: Step = .welcome, soundAccess: SoundAccess? = nil,
         styleDefaults: UserDefaults = .standard,
         reloadStyles: @escaping @MainActor () -> Void = { LyricStyles.shared.reloadParked() },
         onFinish: @escaping (OnboardingEnding) -> Void = { _ in }) {
        self.models = models
        self.soundAccess = soundAccess ?? models.soundAccess
        self.firstRun = firstRun
        self.step = step
        self.styleDefaults = styleDefaults
        self.reloadStyles = reloadStyles
        self.onFinish = onFinish
    }

    // MARK: Typeface

    /// The look step's typeface choice: both lyric styles, Desktop and
    /// Floating, take it (`LyricStyleProfiles.setTypeface`).
    func chooseTypeface(_ choice: Settings.FontChoice) {
        LyricStyleProfiles.setTypeface(choice, settings: models.settings, defaults: styleDefaults)
        reloadStyles()
    }

    var canGoBack: Bool { step != .welcome }
    /// The last step finishes: Done, and on the first run Open Settings.
    var isLastStep: Bool { step == Step.allCases.last }

    /// Continue. Leaving the music step lets macOS ask about every running
    /// player it hasn't asked about yet, and leaving the Sound step about
    /// the microphone and system audio, as each step says it will.
    func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        if step == .music { askAboutUndecidedPlayers() }
        if step == .sound { soundAccess.askUndecided() }
        go(to: next)
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        go(to: previous)
    }

    func finish(_ ending: OnboardingEnding) {
        // The quiet tap that had macOS ask about system audio stops with
        // onboarding (macOS's answer stands).
        soundAccess.stopAsking()
        onFinish(firstRun ? ending : (ending == .openSettings ? .done : ending))
    }

    private func go(to target: Step) {
        // The access step needs the running players the monitor finds, so
        // Allow Access… and Continue can reach them. Starting asks nothing.
        if target == .music { startFollowingPlayers() }
        step = target
    }

    // MARK: Players

    /// Starts following Music and Spotify without prompts. Start-once, so
    /// calling it again (or after the app delegate did) does nothing.
    func startFollowingPlayers() {
        models.nowPlaying.start()
    }

    /// Running players Lunalyr follows that macOS hasn't decided about, or
    /// whose answer isn't known yet: Continue asks about each. macOS shows
    /// its prompt only where it hasn't asked; a player already allowed or
    /// refused just answers.
    var playersToAsk: [PlayerKind] {
        let monitor = models.nowPlaying
        let followed = models.players.followedPlayers
        return models.installedPlayers.filter { kind in
            followed.contains(kind) && monitor.runningPlayers.contains(kind)
                && monitor.automation[kind] != .granted && monitor.automation[kind] != .denied
        }
    }

    /// The players macOS is known to be waiting to ask about: the step says
    /// it will ask about these when you continue.
    var playersMacOSWillAsk: [PlayerKind] {
        playersToAsk.filter { models.nowPlaying.automation[$0] == .needsConsent }
    }

    private func askAboutUndecidedPlayers() {
        for kind in playersToAsk {
            models.nowPlaying.requestAutomationAccess(for: kind)
        }
    }
}

/// A switch whose setting lives outside `LunalyrModels` (the app's own
/// preferences): the live ones read and write it, `fixed` only remembers,
/// so drawing onboarding in a test never touches the app's preferences.
@MainActor
final class OnboardingSwitch: ObservableObject {
    private let read: @MainActor () -> Bool
    private let write: @MainActor (Bool) -> Void

    init(read: @escaping @MainActor () -> Bool, write: @escaping @MainActor (Bool) -> Void) {
        self.read = read
        self.write = write
    }

    var isOn: Bool {
        get { read() }
        set {
            guard newValue != read() else { return }
            objectWillChange.send()
            write(newValue)
        }
    }

    /// Floating lyrics, on the display whose menu bar is in use: the menu
    /// bar's Floating switch (`FloatingLyricsController.toggleFloating`).
    static var floatingLyrics: OnboardingSwitch {
        OnboardingSwitch(read: { FloatingLyricsController.shared.floatsAnywhere },
                         write: { _ in FloatingLyricsController.shared.toggleFloating() })
    }

    /// Translate lyrics on this Mac (Settings › Romanisation & translation).
    static var machineTranslation: OnboardingSwitch {
        OnboardingSwitch(read: { MachineTranslationOptions.shared.enabled },
                         write: { MachineTranslationOptions.shared.enabled = $0 })
    }

    /// Learn tunes while I listen (Karaoke Controls › Song Melodies).
    static var learnTunes: OnboardingSwitch {
        OnboardingSwitch(read: { KaraokeOptions.shared.learnTunes }, write: { KaraokeOptions.shared.learnTunes = $0 })
    }

    /// Remembers its value and nothing else.
    static func fixed(_ value: Bool) -> OnboardingSwitch {
        var stored = value
        return OnboardingSwitch(read: { stored }, write: { stored = $0 })
    }
}

/// What onboarding says, kept apart from the views so tests can pin the
/// promises in it. Each page has one title, one short paragraph, and
/// captions only where a control needs one.
enum OnboardingCopy {
    /// The window's own title (VoiceOver and the Window menu).
    static let welcomeTitle = "Welcome to Lunalyr"

    // 1. Welcome
    static let welcomeKicker = "Lunalyr"
    static let welcomeHeadline = "Every word, right on time."
    static let welcome = "Lyrics timed word by word on your desktop, over your wallpaper, a visualiser or the music video. With Sung sweep, each word fills with the cover’s colours as it’s sung."

    // 2. Your music
    static let musicHeadline = "Let it see what’s playing"
    /// What macOS is about to ask and what to answer (inventory B7). Names
    /// only the players installed on this Mac.
    static func permissionNote(installed: [PlayerKind]) -> String {
        let apps = PlayerKind.musicApps.filter(installed.contains)
        let followed = list((apps.isEmpty ? [.appleMusic] : apps).map(\.displayName))
        return "Lunalyr follows \(followed). The first time it reads one, macOS asks whether Lunalyr may control it: allow it."
    }

    /// What Lunalyr does with the access, and what else it can follow once
    /// turned on in Settings: VLC, Swinsian and VOX (only those installed),
    /// and web players.
    static func permissionDetail(installed: [PlayerKind]) -> String {
        "\(permissionPromise) \(otherPlayers(installed: installed))"
    }

    /// What Lunalyr does with the access: beside the title.
    static let permissionPromise = "It only reads the song and its position, and controls playback only when you use its buttons."

    /// Under the list: what else it follows once turned on in Settings.
    static func otherPlayers(installed: [PlayerKind]) -> String {
        let local = PlayerKind.localPlayers.filter(installed.contains)
        let web = list(WebService.allCases.map(\.displayName))
        return local.isEmpty
            ? "Once you turn web players on in Settings › General, it also follows \(web) in your browser."
            : "Once you turn them on in Settings › General, it also follows \(list(local.map(\.displayName))), and \(web) in your browser."
    }

    static let airPlayTitle = "From iPhone or iPad"
    /// Songs AirPlayed to the Mac, and apps in Control Center, are followed
    /// under Player › Automatic (`PlayerOptions.followsSystem`).
    static let airPlay = "Songs AirPlayed to this Mac, and apps in Control Center, get lyrics too while Player is Automatic."
    static let otherPlayersTitle = "Other players"

    /// "A", "A and B", "A, B and C".
    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
    static let followCaption = "Choosing one means Lunalyr never sends the other anything."
    static let followHelp = "Automatic follows whichever player is playing."

    /// Under the access list, naming the players macOS will ask about.
    static func asksOnContinue(_ players: [PlayerKind]) -> String {
        "macOS asks about \(players.map(\.displayName).joined(separator: " and ")) when you continue."
    }

    // 3. Sound & microphone
    static let soundHeadline = "Let it hear the music"
    static let sound = "Two more things macOS asks about, both for features you can leave off. Audio stays on this Mac and is never recorded or uploaded."
    static let systemAudioPurpose = "What this Mac plays, for the visualisers and Karaoke’s Pitch score."
    static let microphonePurpose = "For Karaoke: scoring your singing, and Hear mics."
    /// Under the rows, naming what Continue will ask about.
    static func soundAsksOnContinue(microphone: Bool, systemAudio: Bool) -> String? {
        let names = (microphone ? ["the microphone"] : []) + (systemAudio ? ["system audio"] : [])
        guard !names.isEmpty else { return nil }
        return "macOS asks about \(list(names)) when you continue."
    }
    static let soundDetail = "System audio is heard only for a visualiser wallpaper, Karaoke’s Pitch score, and learning tunes from your music app, which the Karaoke page can turn off. The microphone is heard only while Karaoke scores or Hear mics is on."

    // 4. Look
    static let lookHeadline = "Your look"
    static let lookLater = "All of it stays in Settings › Look."
    /// Under the layouts: what the chosen one does, or Custom Mix's promise.
    static func layoutCaption(_ layout: LyricComposition?) -> String {
        layout?.detail ?? "Custom Mix picks a layout to suit each song."
    }
    /// How many more layouts Settings has than the look step lists.
    static func moreLayouts(_ count: Int) -> String { "\(count) more in Settings" }
    static let typefaceCaption = "The lyrics are set in it on the desktop and in the floating lyrics."
    static let videoWallpaper = "Play music videos as the wallpaper"
    static let videoWallpaperCaption = "Muted, behind the lyrics. Videos in your Music library come first and need nothing sent. Songs without one show the look you picked."
    static let searchYouTube = "Search YouTube for videos"
    /// The same facts as Settings › Wallpaper › Music video.
    static let youTubePrivacy = MusicVideoSection.privacyCaption

    // 5. Lyrics
    static let lyricsHeadline = "Read along"
    static let lyrics = "Synced for each song, with readings and translations under the line."
    static let sourcesTitle = "Where they come from"
    static let sources = "From Music’s own lyrics on this Mac and services such as LRCLIB, which receive only the song’s title, artist, album and length."
    static let timingTitle = "Early or late?"
    static func timing(earlier: String, later: String) -> String {
        "Nudge them from the menu bar, or press \(earlier) and \(later) once shortcuts are on. Each song keeps its timing."
    }
    static let readingsTitle = "Readings"
    static let readings = "How Japanese, Korean and Chinese lyrics sound, under the line or in its place."
    static let translationsTitle = "Translations"
    static let showTranslations = "Show translations"
    static let translations = "When the lyrics include one, as bilingual LRC files do. Lyrics are never sent anywhere to be translated."
    /// Settings › Romanisation & translation's own switch.
    static let translateOnMac = MachineTranslationCopy.toggle
    static let translateOnMacCaption = "With Apple’s Translation, on this Mac."

    // 6. Karaoke
    static let karaokeHeadline = "Karaoke night"
    static let karaoke = "Switch Karaoke on in the menu bar and the lyrics go full screen on your TV or second display. Pick your mics to be scored; Hear mics and the Cheer pad are in \(karaokeControls)."
    /// The looks with a recording here, and the rest, named.
    static let karaokeRecorded: [KaraokeLook] = [.stage, .neon]
    static let karaokeOtherLooks = "Also " + list(KaraokeLook.allCases.filter { !karaokeRecorded.contains($0) }.map(\.title)) + ", in the karaoke panel."
    /// `KaraokeControlsWindowController.title` (a test pins them together).
    static let karaokeControls = "Karaoke Controls"
    static let learnTunesCaption = "So Karaoke can show a song’s notes ahead. It hears only your music app and keeps notes, never sound: about 50 MB for a thousand songs."
    static let karaokeAirPlay = "From iPhone or iPad? Turn on Sing in Apple Music and AirPlay the song to this Mac."

    // 7. Extras & menu bar
    static let extrasHeadline = "Encore"
    /// Where the app lives and the way back (inventory B10).
    static let menuBarNote = "Lunalyr lives in the menu bar, with no Dock icon. If the notch hides it, open Lunalyr from Applications."
    static let playerTitle = "Desktop player"
    static let player = "Appears when the pointer rests on the desktop."
    static let floatingTitle = "Floating lyrics"
    /// The same switch as the menu-bar panel's Floating.
    static let floating = "Lyrics over your apps: the menu bar’s Floating."
    static let shortcutsTitle = "Global shortcuts"
    static let shortcuts = "Off by default. The keys are in Settings › General."
    static let cardsTitle = "Lyric cards"
    static let cards = "\(cardRow) in the menu bar makes a picture of the line to share."
    /// `LunalyrExtras.Titles.copyCard` (a test pins them together).
    static let cardRow = "Open Lyric Card…"
    static let discordTitle = "Discord status"
    static let discordOff = "Off"
    /// What the choice sends, and to whom (DiscordPresence: a local socket to
    /// the Discord app; the cover from Apple's public search; cleared on stop).
    static let discordPrivacyShort = "Talks only to the Discord app on this Mac."
    static let discordPrivacy = "Off by default. Talks only to the Discord app on this Mac (covers come from Apple’s search) and clears when playback stops."
    static let menuBarLine = "Line in menu bar"
    static let menuBarLineCaption = "The line being sung, beside Lunalyr’s icon."
    static let launchAtLogin = "Launch at login"
    static let launchAtLoginCaption = "Starts quietly in the menu bar."
    /// The last step's way into the guide, which never opens by itself.
    static let guideNote = "Every feature:"
    static let guideButton = "Lunalyr Guide"
    static let guideHint = "Opens the guide beside the welcome. It’s in the menu-bar panel any time."
    static let doneFirstRun = "Open Settings for the rest: lyric style, timing, shortcuts and more."
    static let doneAgain = "You can change all of this in Settings."
}
