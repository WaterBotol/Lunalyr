import AppKit
import Combine

// MARK: - The welcome: its steps and what moving between them does
//
// Five short steps in one window (`OnboardingWindowController`). The flow is
// a plain model, so the order of things, and above all when macOS may ask
// about something, can be tested without a window:
//
//     let flow = OnboardingFlow(models: models, firstRun: true) { ending in … }
//     flow.advance()      // Welcome → Permissions: starts following the players, silently
//     flow.advance()      // Permissions → Look: macOS asks about music apps it hasn't yet
//     flow.advance()      // Look → Discord
//     flow.advance()      // Discord → Menu bar
//     flow.finish(.done)
//
// The flow walks its own list of steps (`steps`), not the enum. A step can
// be put first, and what comes after it can be swapped with `follow(_:)`.
//
// Nothing here asks a permission on its own: following the players starts
// without prompts, macOS's prompts come only from the permissions page (from
// a row's Allow…, and from Continue for the music apps, which it says), and
// System Settings opens only from Open Privacy Settings.

/// How the welcome ended.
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
    enum Step: String, CaseIterable, Identifiable {
        case welcome, purpose, permissions, look, discord, wallpaper, menuBar

        var id: String { rawValue }

        /// The step's title, on the page and to VoiceOver.
        var title: String {
            switch self {
            case .welcome: return "Welcome to Lunalyr"
            case .purpose: return "What would you like on your desktop?"
            case .permissions: return "What macOS will ask you"
            case .look: return "Pick a look"
            case .discord: return "Show your song on Discord"
            case .wallpaper: return "Pick a background"
            case .menuBar: return "Find Lunalyr in the menu bar"
            }
        }
    }

    /// Everyone's steps, in order.
    static let usual: [Step] = [.welcome, .permissions, .look, .discord, .menuBar]
    /// A new install's: asked first whether it is lyrics they came for.
    static let new: [Step] = [.welcome, .purpose] + usual.dropFirst()
    /// What is left of a new install's once it is just wallpapers.
    static let wallpapers: [Step] = [.wallpaper, .menuBar]
    /// For someone who began with just wallpapers and now wants lyrics: what they were never shown.
    static let lyricsAfterAll: [Step] = [.permissions, .look, .discord, .menuBar]

    /// The steps of this welcome, in order.
    @Published private(set) var steps: [Step]
    @Published private(set) var step: Step
    /// First run: finishing can open Settings. Shown again from Settings,
    /// the same steps run and finishing just closes.
    let firstRun: Bool
    let models: LunalyrModels
    /// System audio (the models' unless given).
    let soundAccess: SoundAccess
    /// The microphone, for Karaoke: asked only from its own row.
    let microphone: MicrophoneAccess
    /// Whether it is just the wallpaper (`WallpaperOnly`).
    let alone: WallpaperOnly
    /// The looks to pick from: the app's own store with the app's settings,
    /// one over the same settings otherwise.
    let looks: LookStore
    /// Puts back the look the welcome opened with.
    private let lookBefore: @MainActor () -> Void
    /// Closes the window, saying how it ended.
    var onFinish: (OnboardingEnding) -> Void

    init(models: LunalyrModels, firstRun: Bool, steps: [Step] = OnboardingFlow.usual, step: Step? = nil,
         soundAccess: SoundAccess? = nil, microphone: MicrophoneAccess? = nil, alone: WallpaperOnly? = nil, defaults: UserDefaults = .standard,
         onFinish: @escaping (OnboardingEnding) -> Void = { _ in }) {
        self.models = models
        self.soundAccess = soundAccess ?? models.soundAccess
        self.microphone = microphone ?? (AppRuntime.isUnitTesting ? .fixed() : .live)
        self.firstRun = firstRun
        self.alone = alone ?? .shared
        self.steps = steps
        self.step = step ?? steps[0]
        looks = models.settings === Settings.shared ? .shared
            : LookStore(defaults: defaults, settings: models.settings, highlights: models.highlightColours)
        lookBefore = looks.wayBack()
        openedOn = Self.tile(in: models.settings, looks: looks)
        self.onFinish = onFinish
    }

    // MARK: Moving

    private var index: Int { steps.firstIndex(of: step) ?? 0 }
    var previous: Step? { index > 0 ? steps[index - 1] : nil }
    var next: Step? { index + 1 < steps.count ? steps[index + 1] : nil }
    var isFirstStep: Bool { previous == nil }
    /// The last step finishes: Done, and on the first run Open Settings.
    var isLastStep: Bool { next == nil }
    /// How far along: "Step 2 of 5", to VoiceOver.
    var position: String { "Step \(index + 1) of \(steps.count)" }

    /// What comes after the step on screen from now on, in place of what did.
    func follow(_ rest: [Step]) {
        steps = steps.prefix(index + 1) + rest.filter { !steps.prefix(index + 1).contains($0) }
    }

    /// Lyrics, or just wallpapers: the rest of the welcome is about that one.
    /// With wallpapers alone nothing is followed or heard, so macOS has
    /// nothing to ask, and there is no page about it.
    func choose(justWallpapers: Bool) {
        if alone.isOn != justWallpapers { alone.isOn = justWallpapers }
        follow(justWallpapers ? Self.wallpapers : Array(Self.new.dropFirst(2)))
        objectWillChange.send()
    }

    /// Continue. Leaving the permissions lets macOS ask about every running
    /// music app it hasn't asked about yet, one after another, as the page
    /// says it will; never about anything optional.
    func advance() {
        guard let next else { return }
        if step == .permissions { askAboutUndecidedPlayers() }
        go(to: next)
    }

    func back() {
        if let previous { go(to: previous) }
    }

    func finish(_ ending: OnboardingEnding) {
        // The quiet tap that had macOS ask about system audio stops with
        // the welcome (macOS's answer stands).
        soundAccess.stopAsking()
        onFinish(firstRun ? ending : (ending == .openSettings ? .done : ending))
    }

    private func go(to target: Step) {
        // The permissions need the running players the monitor finds, so
        // Allow… and Continue can reach them. Starting asks nothing.
        if target == .permissions { startFollowingPlayers() }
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

    // MARK: The look

    /// What there is to pick. Book first, which a new install starts on; a
    /// layout for each song; then the first ready-made ones. Whatever the
    /// welcome opened on, or shows now, is always among them.
    enum LookTile: Hashable, Identifiable {
        case book, mix, look(Look)
        /// A layout of their own choosing that no look has.
        case own(LyricComposition)

        var id: String {
            switch self {
            case .book: return "book"
            case .mix: return "mix"
            case .look(let look): return look.id
            case .own: return "own"
            }
        }
    }

    /// What was on the desktop when the welcome opened.
    private let openedOn: LookTile

    static func tile(in settings: Settings, looks: LookStore) -> LookTile {
        // A look counts while its layout and its kind of background are still the ones showing.
        if let look = looks.currentLook, look.isMix ? look.values.mix == settings.playingMix : look.layout == settings.lyricComposition && look.wallpaper == settings.backgroundMode { return .look(look) }
        switch settings.lyricComposition {
        case nil: return .mix
        case .book?: return .book
        case let layout?: return .own(layout)
        }
    }

    var chosenTile: LookTile { Self.tile(in: models.settings, looks: looks) }

    var offeredTiles: [LookTile] {
        var tiles: [LookTile] = [.book, .mix] + Look.ready.prefix(4).map(LookTile.look)
        for tile in [openedOn, chosenTile] where !tiles.contains(tile) { tiles[tiles.count - 1] = tile }
        return tiles
    }

    /// Book and A mix keep the background and type there were before any
    /// look was tried; what the welcome opened on puts everything back.
    func choose(_ tile: LookTile) {
        guard tile != chosenTile else { return }
        if tile == openedOn { lookBefore(); return }
        switch tile {
        case .look(let look): looks.apply(look)
        case .book, .mix, .own:
            lookBefore()
            var layout: LyricComposition?
            if tile == .book { layout = .book }
            if case .own(let own) = tile { layout = own }
            models.settings.layoutChoice = layout
        }
    }
}

/// What the welcome says, kept apart from the views so tests can pin the
/// promises in it. A step is a title (`Step.title`) and a sentence or two.
enum OnboardingCopy {
    // 1. Welcome
    static let welcome = "Play a song, and its lyrics show up on your desktop. Each word lights up as it’s sung."

    // Lyrics, or just wallpapers
    static let purpose = "You can change your mind any time in Settings."
    static let lyrics = "Lyrics"
    static let lyricsNote = "The words of your music, over a moving background"
    static let wallpapers = "Just wallpapers"
    static let wallpapersNote = "Moving backgrounds, no music app needed"
    static let wallpaper = "Click one to try it. They move with what your Mac is playing: macOS asks once if that’s all right."
    static let wallpaperMenuBar = "Click the moon to change the background or its colours. Can’t see it? The notch may be hiding it. Open Lunalyr again from Applications."

    // 2. Permissions
    static let permissions = "macOS checks with you before Lunalyr can see or hear anything. You can change any of these later in System Settings."
    static let needed = "Needed"
    static let optional = "Optional"
    static let playerUse = "To see which song is playing and how far along it is"
    static let browserUse = "To see the song in its tab"
    static let soundUse = "So backgrounds move with the music, and karaoke learns its tunes"
    static let microphoneUse = "Only for a karaoke score"
    static let browser = "I play music in a browser"
    static let browserNote = list(WebService.allCases.map(\.displayName))

    /// Under the players, naming the ones macOS will ask about.
    static func asksOnContinue(_ players: [PlayerKind]) -> String {
        "macOS asks about \(list(players.map(\.displayName))) when you click Continue."
    }

    // 3. Look
    static let look = "Click one to try it. You can change it any time in Settings."
    static let book = "Book"
    static let mix = "A mix"
    static let mixNote = "A different layout for each song"
    static let own = "Yours now"

    // 4. Discord
    static let discord = "Friends see the line being sung under your name, and the song with its cover on your profile. It’s off until you turn it on."
    static let discordSwitch = "Show my music on Discord"
    static let discordNeeds = "Needs the Discord app open on this Mac"
    static let discordWaiting = "Discord isn’t open yet. Open its app and Lunalyr connects."
    static let discordHelp = "Nothing showing? In Discord’s settings, turn on sharing your activity, under Activity Privacy."
    static let listenAlong = "Listen along with friends"
    static let listenAlongNote = "They hear what you play, in time. It needs a small server of yours, set up once."
    static let listenAlongReady = "Ready. Turn it on in the menu bar."

    // 5. The menu bar
    static let menuBar = "Click the moon for your song, karaoke, Settings and the guide. Can’t see it? The notch may be hiding it. Open Lunalyr again from Applications."
    static let openAtLogin = "Open when I log in"

    /// "A", "A and B", "A, B and C".
    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}
