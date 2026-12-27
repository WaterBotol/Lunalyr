import AppKit
import CoreText
import ServiceManagement
import SwiftUI

/// User preferences, persisted to `UserDefaults` and read live by the
/// wallpaper. Everything defaults to `auto`, where the track's own genre and
/// cadence choose for you; each can be pinned instead.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    enum AnimationRate: Int, CaseIterable, Identifiable {
        case economical = 15, balanced = 30, smooth = 60
        var id: Int { rawValue }
        var title: String { "\(rawValue) fps" }
        var interval: Double { 1.0 / Double(rawValue) }
    }

    enum FontChoice: String, CaseIterable, Identifiable {
        case manrope, appleMusic, auto, sans, serif, slab, soft, google, installed
        var id: String { rawValue }

        /// Google Fonts and Installed font draw a family named elsewhere
        /// (`googleFontFamily`, `installedFontFamily`).
        var takesFamily: Bool { self == .google || self == .installed }

        var title: String {
            switch self {
            case .manrope: return "Manrope"
            case .appleMusic: return "Apple Music — SF Pro"
            case .auto: return "Custom Mix"
            case .sans: return "Sans — Avenir Next"
            case .serif: return "Serif — Charter"
            case .slab: return "Slab — Rockwell"
            case .soft: return "Soft — SF Rounded"
            case .google: return "Google Fonts"
            case .installed: return "Installed font"
            }
        }
    }

    /// What to fall back to when the GPU should be spared.
    enum PowerBehaviour: String, CaseIterable, Identifiable {
        case full, lightEffects, patterns, colourOnly
        var id: String { rawValue }

        var title: String {
            switch self {
            case .full: return "Keep full effects"
            case .lightEffects: return "Only inexpensive effects"
            case .patterns: return "Drop to line patterns"
            case .colourOnly: return "Colour only"
            }
        }
    }

    /// What to show once a track turns out to have no lyrics.
    enum NoLyricsBehaviour: String, CaseIterable, Identifiable {
        case notice, trackName, nothing
        var id: String { rawValue }

        var title: String {
            switch self {
            case .notice: return "Say so briefly"
            case .trackName: return "Show title and artist"
            case .nothing: return "Show nothing"
            }
        }
    }

    /// How an animated cover is fitted to the screen.
    ///
    /// Covers are square and screens are wide, so something has to give: fill
    /// crops the top and bottom away, fit shows the whole frame and pillarboxes
    /// it. The anchored variants exist because the subject of a cover is rarely
    /// dead centre -- an artist's face is usually in the upper half.
    enum MotionPlacement: String, CaseIterable, Identifiable {
        case fill, fillTop, fillBottom, fit
        var id: String { rawValue }

        var title: String {
            switch self {
            case .fill: return "Fill"
            case .fillTop: return "Fill, top"
            case .fillBottom: return "Fill, bottom"
            case .fit: return "Fit whole frame"
            }
        }

        var detail: String {
            switch self {
            case .fill: return "Crops equally top and bottom."
            case .fillTop: return "Crops from the bottom, keeping the top of the cover."
            case .fillBottom: return "Crops from the top."
            case .fit: return "Nothing cropped; the sides are left black."
            }
        }
    }

    enum BackgroundMode: String, CaseIterable, Identifiable {
        case auto, pattern, shader, colourOnly, visualizer, desktop, custom, musicVideo
        var id: String { rawValue }

        /// What "Music video" can fall back to: every other type.
        static let musicVideoFallbacks: [BackgroundMode] = allCases.filter { $0 != .musicVideo && $0 != .shader }

        var title: String {
            switch self {
            case .auto: return "Custom Mix"
            case .pattern: return "Line patterns"
            case .shader: return "Visualisers"
            case .visualizer: return "Visualisers"
            case .desktop: return "Your wallpaper"
            case .custom: return "Imported image or video"
            case .colourOnly: return "Colour only"
            case .musicVideo: return "Music video"
            }
        }
    }

    @Published var fontChoice: FontChoice { didSet { store(fontChoice.rawValue, "fontChoice") } }
    @Published var googleFontFamily: String { didSet { store(googleFontFamily, "googleFontFamily") } }
    /// The family for `.installed`, picked from the fonts on this Mac.
    @Published var installedFontFamily: String { didSet { store(installedFontFamily, Self.installedFontFamilyKey) } }
    static let installedFontFamilyKey = "custom.installedFontFamily"
    /// The saved installed family is no longer on this Mac: the lyrics are
    /// drawn in the default typeface until it returns.
    @Published private(set) var installedFontMissing = false
    @Published var backgroundMode: BackgroundMode {
        didSet {
            // Music video falls back to whatever was chosen before it.
            if backgroundMode == .musicVideo, oldValue != .musicVideo { musicVideoFallback = oldValue }
            store(backgroundMode.rawValue, "backgroundMode")
        }
    }
    /// What "Music video" shows when a song has no video, and on displays
    /// that "Heavy scenes on main display only" keeps it off. Never itself.
    @Published var musicVideoFallback: BackgroundMode {
        didSet {
            if musicVideoFallback == .musicVideo { musicVideoFallback = .auto; return }
            store(musicVideoFallback.rawValue, "custom.musicVideoFallback")
        }
    }
    /// Off by default: looking a video up online sends the song's title
    /// and artist to YouTube's search page (www.youtube.com); nothing goes
    /// to Apple or song.link. Any YouTube video shown, found or pasted,
    /// plays in YouTube's embedded player (`iframe_api` from www.youtube.com,
    /// the video from youtube-nocookie.com), with this on or off.
    @Published var musicVideoOnline: Bool { didSet { store(musicVideoOnline, "custom.musicVideoOnline") } }
    /// Each song opens on its cover, whatever the wallpaper (`MusicVideoOpening`).
    @Published var musicVideoOpening: Bool { didSet { store(musicVideoOpening, MusicVideoOpening.key) } }
    /// Or on its title (`TitleOpening`); the two as one choice are `introduction`.
    @Published var opensOnTitle: Bool { didSet { store(opensOnTitle, TitleOpening.key) } }
    /// How much the video is darkened, 0...`musicVideoDimRange` upper bound.
    @Published var musicVideoDim: Double { didSet { store(musicVideoDim, "custom.musicVideoDim") } }
    /// Blur radius in points.
    @Published var musicVideoBlur: Double { didSet { store(musicVideoBlur, "custom.musicVideoBlur") } }
    /// Which displays play the video. Follows "Heavy scenes on main display
    /// only" until the user picks; a pick overrides it for the video only.
    @Published var musicVideoDisplays: MusicVideoDisplayChoice {
        didSet { store(musicVideoDisplays.stored, MusicVideoDisplayChoice.key) }
    }
    /// How a music video sits on the screen, YouTube's and the Music
    /// library's alike: filled (a YouTube video overscanned past YouTube's
    /// overlays) or whole, fitted over a blurred backdrop. Until 27 Nov 2026
    /// library videos had a choice of their own (`LibraryVideoFramingRetirement`).
    @Published var musicVideoFraming: MusicVideoFraming {
        didSet { store(musicVideoFraming.rawValue, MusicVideoFraming.youTubeKey) }
    }
    static let musicVideoDimRange: ClosedRange<Double> = 0...0.85
    static let musicVideoBlurRange: ClosedRange<Double> = 0...24
    @Published var albumGradientWallpaper: Bool { didSet { store(albumGradientWallpaper, "custom.albumGradientWallpaper") } }
    /// `nil` means let the track pick within the mode.
    /// Stored as `ShippedDefaults.noPattern` / `.automatic`, as nothing stored
    /// is the shipped pin.
    @Published var patternStyle: BackgroundStyle? { didSet { store(patternStyle?.rawValue ?? ShippedDefaults.noPattern, "patternStyle") } }
    @Published var shaderStyle: ShaderStyle? { didSet { store(shaderStyle?.rawValue ?? ShippedDefaults.automatic, "shaderStyle") } }
    @Published var useMotionArtwork: Bool { didSet { store(useMotionArtwork, "useMotionArtwork") } }
    /// `nil` means let the track pick.
    @Published var lyricComposition: LyricComposition? {
        didSet {
            store(lyricComposition?.rawValue ?? "automatic", "lyricComposition")
            // One layout takes the place of a mix.
            if lyricComposition != nil, lyricMix != nil { lyricMix = nil }
        }
    }
    /// The layout as a person picks it: nil is Custom Mix, a new layout for each song, and ends a mix too.
    var layoutChoice: LyricComposition? {
        get { lyricComposition }
        set { if lyricMix != nil { lyricMix = nil }; if lyricComposition != newValue { lyricComposition = newValue } }
    }
    /// Custom Mix, with no mix of layouts within a song.
    var takesTurns: Bool { lyricComposition == nil && lyricMix == nil }
    /// Layouts that take turns within a song: a mix (`LyricMix.id`), or `LyricMix.automatic` for whichever
    /// suits the song. nil: none. It plays while no one layout is chosen (`playingMix`).
    @Published var lyricMix: String? { didSet { store(lyricMix ?? "", Self.lyricMixKey) } }
    static let lyricMixKey = "custom.lyricMix"
    var playingMix: String? { lyricComposition == nil ? lyricMix : nil }
    @Published var wordRevealByStyle: [String: Bool] {
        didSet { store(wordRevealByStyle, "custom.wordRevealByStyle") }
    }
    @Published var wordArrivalByStyle: [String: String] {
        didSet { store(wordArrivalByStyle, "custom.wordArrivalByStyle") }
    }
    @Published var nextWordPreviewByStyle: [String: Bool] {
        didSet { store(nextWordPreviewByStyle, "custom.nextWordPreviewByStyle") }
    }
    var wordControlsKey: String { lyricComposition?.rawValue ?? "automatic" }
    /// How fast each layout, and each mix, plays its moves (`LyricTempo`), by `layoutSpeedKey`: 1 where there is none.
    @Published var layoutSpeeds: [String: Double] { didSet { store(layoutSpeeds, Self.layoutSpeedsKey) } }
    /// The same for each word entrance, on top of its layout's, by `entranceSpeedKey`.
    @Published var entranceSpeeds: [String: Double] { didSet { store(entranceSpeeds, Self.entranceSpeedsKey) } }
    static let layoutSpeedsKey = "custom.layoutSpeed", entranceSpeedsKey = "custom.entranceSpeed"
    /// What plays by itself: a layout, or a mix, which is one too.
    var layoutSpeedKey: String { lyricComposition?.rawValue ?? lyricMix.map { "mix." + $0 } ?? "automatic" }
    func layoutSpeed(_ key: String) -> Double { layoutSpeeds.isEmpty ? 1 : LyricTempo.kept(layoutSpeeds[key]) }
    /// "Match the style" is another entrance in every layout, so it has a speed in each.
    func entranceSpeedKey(in style: LyricComposition) -> String {
        let chosen = arrival(in: style)
        return chosen == .automatic ? "automatic." + (lyricComposition == nil ? "automatic" : style.rawValue) : chosen.rawValue
    }
    func entranceSpeed(in style: LyricComposition) -> Double {
        entranceSpeeds.isEmpty || !EntranceSupport.playsEntrances(style) ? 1 : LyricTempo.kept(entranceSpeeds[entranceSpeedKey(in: style)])
    }
    @Published var nextWordPreviewLead: Double {
        didSet { store(nextWordPreviewLead, "custom.nextWordPreviewLead") }
    }

    func previewsNextWord(in style: LyricComposition) -> Bool {
        if lyricComposition == nil, let all = nextWordPreviewByStyle[wordControlsKey] { return all }
        return nextWordPreviewByStyle[style.rawValue] ?? true
    }

    func requiresWordEntrances(in style: LyricComposition) -> Bool {
        wordRevealLock(in: style) != nil
    }

    /// Why sung words must be revealed one by one in `style`, if they must --
    /// the reason the workspace gives for locking "Reveal sung words".
    enum WordRevealLock: Equatable {
        /// Spoken and Cutout build every line from the sung words.
        case layout(LyricComposition)
        /// The chosen entrance unveils each word as it is sung.
        case entrance(WordArrival)
        /// The custom mix includes such an entrance.
        case mix
    }

    /// With a layout chosen, only an entrance it shows on sung words locks
    /// it: Hinge with Ribbon moves its words its own way, so nothing
    /// needs unveiling. Custom Mix's choice is one for every layout it
    /// picks, so it locks as before.
    func wordRevealLock(in style: LyricComposition) -> WordRevealLock? {
        // Text messages grows each bubble from the sung words, as the rolling layouts build theirs.
        // The layouts of moving type show and hide words by their own idea.
        if style.arrivalOnly || style == .textMessages || style.isPoster { return .layout(style) }
        let selected = arrival(in: style)
        let chosenLayout = lyricComposition != nil
        let unveils = { (arrival: WordArrival) in
            arrival.requiresReveal && (!chosenLayout || EntranceSupport.appliesToSungWords(arrival, in: style))
        }
        if unveils(selected) { return .entrance(selected) }
        if selected == .mix, wordEntranceMix.contains(where: { WordArrival.saved($0).map(unveils) == true }) {
            return .mix
        }
        return nil
    }

    func revealsWords(in style: LyricComposition) -> Bool {
        if requiresWordEntrances(in: style) { return true }
        if lyricComposition == nil, let all = wordRevealByStyle[wordControlsKey] { return all }
        return wordRevealByStyle[style.rawValue] ?? true
    }
    @Published var wordEntranceMix: [String] {
        didSet { store(wordEntranceMix, "custom.wordEntranceMix") }
    }
    func arrival(in style: LyricComposition, for word: LyricsFetcher.Word) -> WordArrival {
        let selected = arrival(in: style)
        guard selected == .mix else { return selected.resolved(for: style) }
        let options = mixOptions
        guard !options.isEmpty else { return WordArrival.automatic.resolved(for: style) }
        let seed = word.presentationID.visualSeed, drawn = options[Int(seed % UInt64(options.count))]
        // A tile is the loudest of them: it goes to a word that means
        // something, never to a "the" or a "that" by the luck of the draw.
        guard drawn == .cutoutHighlight, options.count > 1, StagePhrases.isFunctionWord(word.text) else { return drawn }
        let others = options.filter { $0 != .cutoutHighlight }
        return others[Int(seed / UInt64(options.count) % UInt64(others.count))]
    }
    /// The mix's entrances, worked out once for a mix: every word on the
    /// stage asks in every frame.
    private var mixOptions: [WordArrival] {
        if let known = mixed, known.mix == wordEntranceMix { return known.options }
        let options = WordArrival.mixChoices.filter { mixChoice in
            wordEntranceMix.contains { WordArrival.saved($0) == mixChoice }
        }
        mixed = (wordEntranceMix, options)
        return options
    }
    private var mixed: (mix: [String], options: [WordArrival])?
    func arrival(in style: LyricComposition) -> WordArrival {
        if lyricComposition == nil, let all = wordArrivalByStyle[wordControlsKey].flatMap({ WordArrival.saved($0) }) {
            return all
        }
        return WordArrival.saved(wordArrivalByStyle[style.rawValue] ?? "") ?? .automatic
    }
    @Published var lyricOffset: Double { didSet { store(lyricOffset, "custom.lyricOffset") } }
    @Published var lyricScale: Double { didSet { store(lyricScale, "lyricScale") } }
    @Published var showInterludes: Bool { didSet { store(showInterludes, "custom.showInterludes") } }
    /// Text messages: picture cards (`MessageCard`).
    @Published var messageCards: Bool { didSet { store(messageCards, MessageCard.settingKey) } }
    /// "Word symbols": a small symbol beside a listed word as it is sung.
    @Published var wordSymbols: Bool {
        didSet { store(wordSymbols, Self.wordSymbolsKey); refreshWordAccentLists() }
    }
    /// The user's word → SF Symbol list; nil is the default list
    /// (`LyricWordIcons.defaultSymbols`).
    @Published var wordSymbolList: [String: String]? {
        didSet { store(wordSymbolList, Self.wordSymbolListKey); refreshWordAccentLists() }
    }
    /// "Action words": a short motion on a listed word as it is sung.
    @Published var actionWords: Bool {
        didSet { store(actionWords, Self.actionWordsKey); refreshWordAccentLists() }
    }
    /// The user's word → `WordAction` list; nil is the default list
    /// (`WordAction.defaults`).
    @Published var actionWordList: [String: String]? {
        didSet { store(actionWordList, Self.actionWordListKey); refreshWordAccentLists() }
    }
    static let wordSymbolsKey = "custom.wordSymbols.enabled"
    static let wordSymbolListKey = "custom.wordSymbols.words"
    /// "Action word strength": how big the motions are (Subtle, Middle, Wild).
    @Published var actionWordStrength: ActionWordStrength {
        didSet { store(actionWordStrength.rawValue, Self.actionWordStrengthKey) }
    }
    static let actionWordsKey = "custom.actionWords.enabled"
    static let actionWordListKey = "custom.actionWords.words"
    static let actionWordStrengthKey = "custom.actionWords.strength"

    /// Both lists as the renderer matches them: keys folded (`englishKey`),
    /// symbols this Mac cannot draw and unknown actions dropped, nil while
    /// a feature is off. `version` changes with them.
    struct WordAccentLists {
        var symbols: [String: String]?
        var actions: [String: WordAction]?
        var version = 0
    }
    private(set) var wordAccentLists = WordAccentLists()

    var effectiveWordSymbolList: [String: String] { wordSymbolList ?? LyricWordIcons.defaultSymbols }
    var effectiveActionWordList: [String: String] { actionWordList ?? WordAction.defaults }

    private func refreshWordAccentLists() {
        var symbols: [String: String] = [:]
        for (word, symbol) in effectiveWordSymbolList {
            let name = symbol.trimmingCharacters(in: .whitespaces)
            guard let key = LyricWordIcons.englishKey(word), LyricWordIcons.isDrawable(name) else { continue }
            symbols[key] = name
        }
        var actions: [String: WordAction] = [:]
        // Keys: phrases as `ActionPhrases.key`, English words as `englishKey`, others folded
        // (`ActionLexicon.fold`). Values by raw value, title or former name
        // (`WordAction(listValue:)`); a word whose action is no longer
        // offered is skipped, and the saved list itself is left alone.
        for (word, raw) in effectiveActionWordList {
            guard let action = WordAction(listValue: raw) else { continue }
            let key = ActionPhrases.key(word) ?? LyricWordIcons.englishKey(word) ?? ActionLexicon.fold(word)
            guard !key.isEmpty else { continue }
            actions[key] = action
        }
        Self.accentListsGeneration &+= 1
        wordAccentLists = WordAccentLists(symbols: wordSymbols ? symbols : nil, actions: actionWords ? actions : nil,
                                          version: Self.accentListsGeneration)
    }
    /// Across every instance, so a plan kept for one never answers another.
    private static var accentListsGeneration = 0
    @Published var animationRate: AnimationRate { didSet { store(animationRate.rawValue, "custom.animationRate") } }
    @Published var pauseWhenCovered: Bool { didSet { store(pauseWhenCovered, "custom.pauseWhenCovered") } }
    @Published var hasOnboarded: Bool { didSet { store(hasOnboarded, "hasOnboarded") } }
    @Published var editorialTypography: Bool {
        didSet { store(editorialTypography, "custom.editorialTypography") }
    }
    @Published var editorialAmount: Double {
        didSet { store(editorialAmount, "custom.editorialAmount") }
    }
    @Published var randomizeLyricFonts: Bool {
        didSet { store(randomizeLyricFonts, "custom.randomizeLyricFonts") }
    }
    private var systemObservers: [NSObjectProtocol] = []
    /// Power saving caps the frame rate at 30 fps; it never raises a slower
    /// choice to meet it.
    /// Wallpaper only has a rate of its own (`WallpaperOnly.frameRate`).
    var effectiveAnimationRate: AnimationRate {
        let alone = WallpaperOnly.shared
        return Self.effectiveRate(alone.isOn ? alone.frameRate : animationRate, sparingGPU: sparesGPU)
    }
    @Published var respectLowPower: Bool { didSet { store(respectLowPower, "respectLowPower") } }
    @Published var onBattery: PowerBehaviour { didSet { store(onBattery.rawValue, "onBattery") } }
    @Published var noLyrics: NoLyricsBehaviour { didSet { store(noLyrics.rawValue, "noLyrics") } }
    /// Registered with the system rather than stored by us -- macOS is the
    /// source of truth, so the toggle reflects what it actually did.
    @Published var launchAtLogin: Bool { didSet { applyLaunchAtLogin() } }
    // Advanced: fine control over how the background is drawn.
    /// Multiplies every animation clock.
    @Published var effectSpeed: Double { didSet { store(effectSpeed, "effectSpeed") } }
    @Published var audioReactiveEnabled: Bool { didSet { store(audioReactiveEnabled, "custom.audioReactiveEnabled") } }
    @Published var audioSensitivity: Double { didSet { store(audioSensitivity, "custom.audioSensitivity") } }
    @Published var audioCaptureMethod: AudioCaptureMethod { didSet { store(audioCaptureMethod.rawValue, "custom.audioCaptureMethod") } }
    @Published var customWallpaperPath: String {
        didSet { store(customWallpaperPath, "custom.wallpaperPath") }
    }
    @Published var customWallpaperName: String {
        didSet { store(customWallpaperName, "custom.wallpaperName") }
    }
    @Published var customWallpaperPlacement: MotionPlacement {
        didSet { store(customWallpaperPlacement.rawValue, "custom.wallpaperPlacement") }
    }
    @Published var audioVisualizerStyle: AudioVisualizerStyle { didSet { store(audioVisualizerStyle.rawValue, "custom.visualizerStyle") } }
    /// Strength of the line-pattern layer over the colour field.
    @Published var patternOpacity: Double { didSet { store(patternOpacity, "patternOpacity") } }
    /// How much the backdrop is darkened to keep lyrics readable, as drawn:
    /// the chosen amount, but never less than `increasedContrastScrimFloor`
    /// while Increase Contrast is on. Setting it changes the chosen amount.
    var scrimStrength: Double {
        get { Self.effectiveScrim(preferredScrimStrength, increaseContrast: increaseContrast) }
        set { preferredScrimStrength = newValue }
    }
    /// The darkening the user chose. Kept as chosen under Increase Contrast,
    /// so it comes back when that is switched off.
    @Published private(set) var preferredScrimStrength: Double { didSet { store(preferredScrimStrength, "scrimStrength") } }
    /// Mirrors Accessibility > Display > Increase Contrast.
    @Published private(set) var increaseContrast: Bool
    /// Saturation applied to colours sampled from the artwork.
    @Published var vividness: Double { didSet { store(vividness, "vividness") } }
    /// Softening applied to Apple Music animated covers.
    @Published var motionBlur: Double { didSet { store(motionBlur, "motionBlur") } }
    @Published var motionPlacement: MotionPlacement { didSet { store(motionPlacement.rawValue, "motionPlacement") } }
    /// Albums excluded from motion artwork, keyed `artist|album`, lowercased.
    @Published var motionExclusions: [String] { didSet { store(motionExclusions, "motionExclusions") } }

    /// PostScript names of the chosen Google or installed family, once
    /// available to this process.
    @Published private(set) var googleRegular: String?
    @Published private(set) var googleBold: String?
    @Published private(set) var googleStatus: String?
    /// Where the chosen family's load stands, for the Typeface section's
    /// spinner, warning or tick beside `googleStatus`.
    @Published private(set) var googleFontState: GoogleFontState = .idle
    /// Whether that family reads as sans, serif, slab or soft, so Editorial
    /// can set its second voice against it.
    @Published private(set) var googleVoice: LyricFace = .sans

    /// A typeface remembered for the playing song or artist
    /// (`StyleMemory`), drawn instead of `fontChoice` while it plays. Never
    /// saved here: the pickers and Looks keep showing the general choice.
    struct SongFont: Equatable {
        var choice: FontChoice
        /// The family, for `.google` or `.installed`.
        var family: String = ""
    }
    @Published private(set) var songFont: SongFont?
    /// The remembered family's faces once loaded (`.google` only).
    @Published private(set) var songFontRegular: String?
    @Published private(set) var songFontBold: String?
    @Published private(set) var songFontVoice: LyricFace = .sans
    private var songFontLoadID = UUID()

    /// The typeface the lyrics are drawn in now: the song's own, else the
    /// general choice.
    var effectiveFontChoice: FontChoice { songFont?.choice ?? fontChoice }

    /// The family the general choice draws, when it takes one.
    var chosenFontFamily: String? {
        switch fontChoice {
        case .google: return googleFontFamily
        case .installed: return installedFontFamily
        default: return nil
        }
    }

    /// The typeface actually drawn: an installed family that is missing (or
    /// not picked yet) falls back to the default, Manrope.
    var drawnFontChoice: FontChoice {
        let choice = effectiveFontChoice
        return choice == .installed && activeCustomFaces.regular == nil ? .manrope : choice
    }

    /// The regular and bold faces of the family in use, when it is a
    /// Google or installed family that has loaded.
    var activeCustomFaces: (regular: String?, bold: String?, voice: LyricFace) {
        guard let songFont, songFont.choice.takesFamily else { return (googleRegular, googleBold, googleVoice) }
        if songFontRegular == nil, songFont.choice == fontChoice, songFont.family == chosenFontFamily, googleRegular != nil {
            return (googleRegular, googleBold, googleVoice)
        }
        return (songFontRegular, songFontBold, songFontVoice)
    }

    /// Draws the lyrics in `font` while this song plays, or in the general
    /// choice again for nil. A Google or installed family loads as the
    /// general one does, and never inside the test host.
    func applySongFont(_ font: SongFont?) {
        var font = font
        if font?.choice.takesFamily == true, Self.normalizedFontFamily(font?.family ?? "") == nil { font = nil }
        guard font != songFont else { return }
        songFont = font
        songFontLoadID = UUID()
        songFontRegular = nil; songFontBold = nil
        // An installed family is on this Mac or not: no download to wait for.
        if let font, font.choice == .installed {
            if let installed = InstalledFontFamily.resolve(font.family) {
                songFontRegular = installed.regular
                songFontBold = installed.bold
                songFontVoice = GoogleFontsCatalog.voice(of: installed.family)
                    ?? Self.voice(ofFontNamed: installed.regular) ?? .sans
            }
            return
        }
        guard let font, font.choice == .google, !AppRuntime.isUnitTesting else { return }
        let id = songFontLoadID
        Task { await loadSongFont(family: font.family, id: id) }
    }

    private func loadSongFont(family: String, id: UUID) async {
        guard let name = Self.normalizedFontFamily(family) else { return }
        func current() -> Bool { songFontLoadID == id }
        let provider = GoogleFontsProvider.shared
        var loaded: GoogleFontsProvider.LoadedFont?
        var spelling = name
        if let cached = await provider.cachedFont(family: name) {
            loaded = cached
        } else if let installed = InstalledFontFamily.resolve(name) {
            loaded = GoogleFontsProvider.LoadedFont(regular: installed.regular, bold: installed.bold)
            spelling = installed.family
        } else if case .success(let font) = await provider.load(family: name) {
            loaded = font
            spelling = font.family ?? name
        }
        guard current(), let loaded else { return }
        songFontRegular = loaded.regular
        songFontBold = loaded.bold
        songFontVoice = GoogleFontsCatalog.voice(of: spelling) ?? Self.voice(ofFontNamed: loaded.regular) ?? .sans
    }

    private let defaults: UserDefaults
    private let loginItem: LoginItemService

    private convenience init() {
        self.init(defaults: .standard, notifications: .default)
    }

    /// Reads and writes `defaults`, and listens for power and accessibility
    /// changes on `notifications`. The app uses the shared instance; tests
    /// pass an isolated suite so they never touch real preferences.
    init(defaults d: UserDefaults, notifications: NotificationCenter,
         loginItem: LoginItemService = SMAppService.mainApp) {
        defaults = d
        self.loginItem = loginItem
        fontChoice = Stored.fontChoice(d)
        googleFontFamily = Stored.googleFontFamily(d)
        installedFontFamily = Stored.installedFontFamily(d)
        backgroundMode = Stored.backgroundMode(d)
        musicVideoFallback = Stored.musicVideoFallback(d)
        musicVideoOnline = d.bool(forKey: "custom.musicVideoOnline")
        musicVideoOpening = d.object(forKey: MusicVideoOpening.key) as? Bool ?? true
        opensOnTitle = d.bool(forKey: TitleOpening.key)
        musicVideoDim = Stored.musicVideoDim(d)
        musicVideoBlur = Stored.musicVideoBlur(d)
        musicVideoDisplays = MusicVideoDisplayChoice(stored: d.object(forKey: MusicVideoDisplayChoice.key))
        musicVideoFraming = MusicVideoFraming(stored: d.object(forKey: MusicVideoFraming.youTubeKey))
        albumGradientWallpaper = Stored.albumGradientWallpaper(d)
        patternStyle = Stored.patternStyle(d)
        shaderStyle = Stored.shaderStyle(d)
        useMotionArtwork = Stored.useMotionArtwork(d)
        lyricComposition = Stored.lyricComposition(d)
        lyricMix = Stored.lyricMix(d)
        wordRevealByStyle = Stored.wordRevealByStyle(d)
        wordArrivalByStyle = Stored.wordArrivalByStyle(d)
        nextWordPreviewByStyle = Stored.nextWordPreviewByStyle(d)
        layoutSpeeds = Stored.speeds(d, Self.layoutSpeedsKey)
        entranceSpeeds = Stored.speeds(d, Self.entranceSpeedsKey)
        lyricOffset = d.object(forKey: "custom.lyricOffset") as? Double ?? 0
        lyricScale = Stored.lyricScale(d)
        showInterludes = Stored.showInterludes(d)
        messageCards = Stored.messageCards(d)
        wordSymbols = Stored.wordSymbols(d)
        wordSymbolList = d.dictionary(forKey: Self.wordSymbolListKey) as? [String: String]
        actionWords = Stored.actionWords(d)
        actionWordList = d.dictionary(forKey: Self.actionWordListKey) as? [String: String]
        actionWordStrength = Stored.actionWordStrength(d)
        animationRate = AnimationRate(rawValue: d.object(forKey: "custom.animationRate") as? Int
            ?? ShippedDefaults.animationRate.rawValue) ?? .balanced
        pauseWhenCovered = d.object(forKey: "custom.pauseWhenCovered") as? Bool ?? true
        hasOnboarded = d.bool(forKey: "hasOnboarded")
        respectLowPower = d.object(forKey: "respectLowPower") as? Bool ?? true
        onBattery = PowerBehaviour(rawValue: d.string(forKey: "onBattery") ?? "") ?? ShippedDefaults.onBattery
        noLyrics = NoLyricsBehaviour(rawValue: d.string(forKey: "noLyrics") ?? "") ?? ShippedDefaults.noLyrics
        launchAtLogin = Self.launchesAtLogin(loginItem.status)
        effectSpeed = Stored.effectSpeed(d)
        audioReactiveEnabled = d.object(forKey: "custom.audioReactiveEnabled") as? Bool ?? ShippedDefaults.audioReactiveEnabled
        audioSensitivity = d.object(forKey: "custom.audioSensitivity") as? Double ?? ShippedDefaults.audioSensitivity
        audioCaptureMethod = AudioCaptureMethod(rawValue: d.string(forKey: "custom.audioCaptureMethod") ?? "") ?? .automatic
        audioVisualizerStyle = Stored.audioVisualizerStyle(d)
        patternOpacity = Stored.patternOpacity(d)
        preferredScrimStrength = Stored.scrimStrength(d)
        vividness = Stored.vividness(d)
        motionBlur = Stored.motionBlur(d)
        motionPlacement = Stored.motionPlacement(d)
        motionExclusions = d.stringArray(forKey: "motionExclusions") ?? []
        nextWordPreviewLead = Stored.nextWordPreviewLead(d)
        wordEntranceMix = Stored.wordEntranceMix(d)
        editorialTypography = Stored.editorialTypography(d)
        editorialAmount = Stored.editorialAmount(d)
        randomizeLyricFonts = Stored.randomizeLyricFonts(d)
        customWallpaperPath = Stored.customWallpaperPath(d)
        customWallpaperName = Stored.customWallpaperName(d)
        customWallpaperPlacement = Stored.customWallpaperPlacement(d)
        increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if launchAtLogin && loginItem.status == .requiresApproval { launchAtLoginError = Self.loginItemNeedsApproval }
        refreshWordAccentLists()

        // Every power input feeds `effectiveBackgroundMode`, so each change is
        // republished: the wallpaper redraws and audio capture reconciles at
        // once rather than on whatever next touches Settings.
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, PowerSource.didChange] {
            systemObservers.append(notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.objectWillChange.send() }
            })
        }
        systemObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            }
        })
        // A family that failed while the Mac was offline is fetched again as
        // soon as the connection returns.
        systemObservers.append(notifications.addObserver(forName: GoogleFontsProvider.networkReturned, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryGoogleFontAfterReconnect() }
        })
        // Not inside the XCTest host, as the app delegate skips Manrope there:
        // the shared settings load as the host launches, before the tests'
        // throwaway home is in place, so the family saved by a Debug run
        // would be read from the account's own font cache, or downloaded.
        if fontChoice == .google, !googleFontFamily.isEmpty, !AppRuntime.isUnitTesting {
            Task { await loadGoogleFont(family: googleFontFamily) }
        }
        resolveInstalledFont()
        // A font installed or removed while Lunalyr runs: the chosen
        // installed family is looked for again.
        for name in InstalledFontLibrary.changeNotifications {
            systemObservers.append(notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resolveInstalledFont() }
            })
        }
    }

    /// Rereads every lyric-style preference (`LyricStyleProfiles.keys`)
    /// after the floating and desktop styles swapped, with the same
    /// fallbacks as at launch.
    func reloadLyricStyle() {
        let d = defaults
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Settings, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.lyricComposition, Stored.lyricComposition(d))
        set(\.lyricMix, Stored.lyricMix(d))
        set(\.wordRevealByStyle, Stored.wordRevealByStyle(d))
        set(\.wordArrivalByStyle, Stored.wordArrivalByStyle(d))
        set(\.nextWordPreviewByStyle, Stored.nextWordPreviewByStyle(d))
        set(\.layoutSpeeds, Stored.speeds(d, Self.layoutSpeedsKey))
        set(\.entranceSpeeds, Stored.speeds(d, Self.entranceSpeedsKey))
        set(\.nextWordPreviewLead, Stored.nextWordPreviewLead(d))
        set(\.wordEntranceMix, Stored.wordEntranceMix(d))
        set(\.lyricScale, Stored.lyricScale(d))
        set(\.showInterludes, Stored.showInterludes(d))
        set(\.messageCards, Stored.messageCards(d))
        set(\.wordSymbols, Stored.wordSymbols(d))
        set(\.actionWords, Stored.actionWords(d))
        set(\.actionWordStrength, Stored.actionWordStrength(d))
        set(\.editorialTypography, Stored.editorialTypography(d))
        set(\.editorialAmount, Stored.editorialAmount(d))
        set(\.randomizeLyricFonts, Stored.randomizeLyricFonts(d))
        let choice = Stored.fontChoice(d)
        let family = Stored.googleFontFamily(d)
        let installed = Stored.installedFontFamily(d)
        let fontChanged = choice != fontChoice || family != googleFontFamily || installed != installedFontFamily
        set(\.googleFontFamily, family)
        set(\.installedFontFamily, installed)
        set(\.fontChoice, choice)
        guard fontChanged else { return }
        if choice == .installed { resolveInstalledFont(); return }
        installedFontMissing = false
        googleFontLoadID = UUID()
        // A Google or installed family loads as it does at launch; never
        // inside the test host (see `init`).
        if choice == .google, !family.isEmpty, !AppRuntime.isUnitTesting {
            Task { await loadGoogleFont(family: family) }
        }
    }

    /// Rereads every wallpaper preference a monitor's look keeps
    /// (`MonitorLookKeys.wallpaper`) after Settings moved to another
    /// monitor, with the same fallbacks as at launch.
    func reloadWallpaper() {
        let d = defaults
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Settings, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        // Read both first: entering Music video stores the type it leaves as
        // the fallback, which would overwrite the one being loaded.
        let mode = Stored.backgroundMode(d)
        let fallback = Stored.musicVideoFallback(d)
        set(\.backgroundMode, mode)
        set(\.musicVideoFallback, fallback)
        set(\.musicVideoDim, Stored.musicVideoDim(d))
        set(\.musicVideoBlur, Stored.musicVideoBlur(d))
        set(\.musicVideoFraming, MusicVideoFraming(stored: d.object(forKey: MusicVideoFraming.youTubeKey)))
        set(\.albumGradientWallpaper, Stored.albumGradientWallpaper(d))
        set(\.patternStyle, Stored.patternStyle(d))
        set(\.shaderStyle, Stored.shaderStyle(d))
        set(\.useMotionArtwork, Stored.useMotionArtwork(d))
        set(\.effectSpeed, Stored.effectSpeed(d))
        set(\.audioVisualizerStyle, Stored.audioVisualizerStyle(d))
        set(\.patternOpacity, Stored.patternOpacity(d))
        set(\.preferredScrimStrength, Stored.scrimStrength(d))
        set(\.vividness, Stored.vividness(d))
        set(\.motionBlur, Stored.motionBlur(d))
        set(\.motionPlacement, Stored.motionPlacement(d))
        set(\.customWallpaperPath, Stored.customWallpaperPath(d))
        set(\.customWallpaperName, Stored.customWallpaperName(d))
        set(\.customWallpaperPlacement, Stored.customWallpaperPlacement(d))
    }

    /// Takes on `source`'s settings that no monitor's look keeps (power,
    /// frame rate, timing, music video sources...), so a monitor's own
    /// stores answer every question as the app's do. Never stored: on a
    /// parked look's preferences these keys are not written.
    func follow(appSettingsOf source: Settings) {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Settings, T>) {
            if self[keyPath: path] != source[keyPath: path] { self[keyPath: path] = source[keyPath: path] }
        }
        set(\.respectLowPower)
        set(\.onBattery)
        set(\.animationRate)
        set(\.pauseWhenCovered)
        set(\.noLyrics)
        set(\.lyricOffset)
        set(\.motionExclusions)
        set(\.musicVideoOnline)
        set(\.musicVideoOpening)
        set(\.opensOnTitle)
        set(\.musicVideoDisplays)
        set(\.audioReactiveEnabled)
        set(\.audioSensitivity)
        set(\.audioCaptureMethod)
        set(\.wordSymbolList)
        set(\.actionWordList)
        if songFont != source.songFont { applySongFont(source.songFont) }
    }

    private func store(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    // MARK: - Resolution

    /// The face to set lyrics in, honouring an override or deferring to the
    /// track's own character.
    func face(for mood: TrackMood) -> LyricFace {
        switch effectiveFontChoice {
        case .manrope, .appleMusic, .auto, .google, .installed: return mood.face
        case .sans: return .sans
        case .serif: return .serif
        case .slab: return .slab
        case .soft: return .soft
        }
    }

    /// The voice of the face ordinary words are actually drawn in. Editorial
    /// sets its second typeface against this -- contrasting with the genre's
    /// face instead put Charter beside a chosen Charter, or a second sans
    /// beside Manrope.
    func renderedFace(for mood: TrackMood) -> LyricFace {
        let custom = activeCustomFaces
        return Self.renderedFace(choice: drawnFontChoice, moodFace: mood.face, manropeLoaded: AppFont.regular != nil,
                                 customVoice: custom.regular == nil ? nil : custom.voice)
    }

    /// - Parameters:
    ///   - manropeLoaded: Manrope is drawn only once it has registered;
    ///     until then `lyricFont` falls back to the track's face.
    ///   - customVoice: the voice of the chosen Google or installed family,
    ///     or `nil` while it is unavailable (the track's face stands in).
    static func renderedFace(choice: FontChoice, moodFace: LyricFace, manropeLoaded: Bool,
                             customVoice: LyricFace?) -> LyricFace {
        switch choice {
        // Manrope and SF Pro are both sans.
        case .manrope: return manropeLoaded ? .sans : moodFace
        case .appleMusic: return .sans
        case .google, .installed: return customVoice ?? moodFace
        case .auto: return moodFace
        case .sans: return .sans
        case .serif: return .serif
        case .slab: return .slab
        case .soft: return .soft
        }
    }

    /// The user's own typeface for the layouts of moving type: an installed
    /// family or one of Google's that has loaded. With any other choice each
    /// of them is set in the type it was made for.
    var posterOwn: PosterOwn? {
        let custom = activeCustomFaces
        guard drawnFontChoice.takesFamily, let name = custom.bold ?? custom.regular else { return nil }
        return PosterOwn.heaviest(like: name)
    }

    /// Lyric type, preferring a downloaded Google font when one is active.
    /// `text`, when given, is the word set in it: a random or contrasting
    /// face that has no glyphs for its letters (Charter has no Hangul) is
    /// passed over for the main face, so that word's script falls back to
    /// the same face and weight as every other word's.
    func lyricFont(size: CGFloat, hero: Bool, mood: TrackMood, seed: UInt64? = nil,
                   alternate: Bool = false, text: String? = nil) -> Font {
        if randomizeLyricFonts, let seed {
            let faces: [LyricFace] = [.sans, .serif, .slab, .soft]
            let face = faces[Int(seed % UInt64(faces.count))]
            if text.map(face.draws) ?? true { return face.font(size: size, hero: hero) }
        } else if alternate {
            let face = renderedFace(for: mood).contrasting
            if text.map(face.draws) ?? true { return face.font(size: size, hero: hero) }
        }
        let choice = drawnFontChoice, custom = activeCustomFaces
        // Manrope is the shipped default, fetched and registered like any
        // other Google family.
        if choice == .manrope, let regular = AppFont.regular {
            return .custom(hero ? (AppFont.bold ?? regular) : regular, fixedSize: size)
        }
        // Apple Music sets its lyrics in SF Pro, heavy and tightly tracked --
        // which is simply the macOS system face, so this needs no download and
        // no licence. Bold even when idle, heavy on the word being sung, is
        // what gives that view its weight.
        if choice == .appleMusic {
            return .system(size: size, weight: hero ? .heavy : .bold, design: .default)
        }
        if choice.takesFamily, let regular = custom.regular {
            return .custom(hero ? (custom.bold ?? regular) : regular, fixedSize: size)
        }
        return face(for: mood).font(size: size, hero: hero)
    }

    /// The face `lyricFont` sets with these same arguments, for measuring
    /// where each part of a glued run falls (`LyricRuns.boundaries`).
    func lyricMeasureFace(size: CGFloat, hero: Bool, mood: TrackMood, seed: UInt64? = nil,
                          alternate: Bool = false, text: String? = nil) -> CTFont {
        if randomizeLyricFonts, let seed {
            let faces: [LyricFace] = [.sans, .serif, .slab, .soft]
            let face = faces[Int(seed % UInt64(faces.count))]
            if text.map(face.draws) ?? true { return face.ctFont(size: size, bold: hero, hero: true) }
        } else if alternate {
            let face = renderedFace(for: mood).contrasting
            if text.map(face.draws) ?? true { return face.ctFont(size: size, bold: hero, hero: true) }
        }
        return lyricFace(size: size, hero: hero, mood: mood)
    }

    /// The face `lyricFont` (with no seed or alternate) sets, for measuring
    /// it: its cap height, ascent and widths.
    func lyricFace(size: CGFloat, hero: Bool, mood: TrackMood) -> CTFont {
        // (Asked for in every lyric frame: made once for each face and size.)
        let custom = activeCustomFaces
        let key = LyricFaceKey(choice: drawnFontChoice, regular: custom.regular ?? AppFont.regular, bold: custom.bold ?? AppFont.bold, size: size, hero: hero, face: face(for: mood))
        if let known = Self.lyricFaces[key] { return known }
        if Self.lyricFaces.count > 64 { Self.lyricFaces.removeAll(keepingCapacity: true) }
        let made = madeLyricFace(size: size, hero: hero, mood: mood)
        Self.lyricFaces[key] = made
        return made
    }

    private struct LyricFaceKey: Hashable {
        let choice: FontChoice, regular: String?, bold: String?, size: CGFloat, hero: Bool, face: LyricFace
    }
    private static var lyricFaces: [LyricFaceKey: CTFont] = [:]

    private func madeLyricFace(size: CGFloat, hero: Bool, mood: TrackMood) -> CTFont {
        let choice = drawnFontChoice, custom = activeCustomFaces
        if choice == .manrope, let regular = AppFont.regular {
            return CTFontCreateWithName((hero ? (AppFont.bold ?? regular) : regular) as CFString, size, nil)
        }
        if choice == .appleMusic { return NSFont.systemFont(ofSize: size, weight: hero ? .heavy : .bold) as CTFont }
        if choice.takesFamily, let regular = custom.regular {
            return CTFontCreateWithName((hero ? (custom.bold ?? regular) : regular) as CFString, size, nil)
        }
        return face(for: mood).ctFont(size: size, bold: hero, hero: true)
    }

    /// The face `uiFont` sets, for measuring it.
    func uiFace(size: CGFloat, bold: Bool = false, mood: TrackMood) -> CTFont {
        let choice = drawnFontChoice, custom = activeCustomFaces
        if choice == .manrope, let regular = AppFont.regular {
            return CTFontCreateWithName((bold ? (AppFont.bold ?? regular) : regular) as CFString, size, nil)
        }
        if choice == .appleMusic { return NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium) as CTFont }
        if choice.takesFamily, let regular = custom.regular {
            return CTFontCreateWithName((bold ? (custom.bold ?? regular) : regular) as CFString, size, nil)
        }
        return face(for: mood).ctFont(size: size, bold: bold, hero: false)
    }

    func uiFont(size: CGFloat, bold: Bool = false, mood: TrackMood) -> Font {
        let choice = drawnFontChoice, custom = activeCustomFaces
        if choice == .manrope, let regular = AppFont.regular {
            return .custom(bold ? (AppFont.bold ?? regular) : regular, fixedSize: size)
        }
        // Apple Music sets its lyrics in SF Pro, heavy and tightly tracked --
        // which is simply the macOS system face, so this needs no download and
        // no licence. Bold even when idle, heavy on the word being sung, is
        // what gives that view its weight.
        if choice == .appleMusic {
            return .system(size: size, weight: bold ? .bold : .medium, design: .default)
        }
        if choice.takesFamily, let regular = custom.regular {
            return .custom(bold ? (custom.bold ?? regular) : regular, fixedSize: size)
        }
        return face(for: mood).uiFont(size: size, bold: bold)
    }

    /// Which pattern to draw, if the current mode uses one.
    func resolvedPattern(for mood: TrackMood) -> BackgroundStyle {
        patternStyle ?? mood.background
    }

    /// "Change layout every song", part of a lyric style, read from this
    /// style's own preferences (the rotation itself is shared).
    var rotatesLayouts: Bool { defaults.object(forKey: LyricLayoutRotation.enabledKey) as? Bool ?? true }

    /// How to arrange a lyric line, honouring an override or letting the
    /// track choose.
    func resolvedComposition(for mood: TrackMood, seed: Int, track: String? = nil) -> LyricComposition {
        if let lyricComposition { return lyricComposition }
        if let track, rotatesLayouts {
            return LyricLayoutRotation.shared.layout(for: track, mood: mood)
        }
        return LyricComposition.matching(mood, seed: seed)
    }

    /// Which GPU effect to run, if the current mode uses one. Calmer effects
    /// are chosen for low-energy tracks so type stays readable.
    func resolvedShader(for mood: TrackMood, seed: Int) -> ShaderStyle {
        let sparing = sparesGPU

        if let shaderStyle {
            // An explicit choice is honoured, except when the machine has
            // asked for restraint and the choice is one of the expensive
            // ones -- then it falls through to a cheap substitute.
            if !sparing || shaderStyle.cost != .heavy { return shaderStyle }
        }

        // Matched, not bucketed. The old version cut the library in half at
        // `energy > 0.6` and picked at random inside the half -- which meant
        // two tracks that genuinely sound alike had no reason to look alike,
        // and a track sitting near the boundary could swing between wildly
        // different looks on a rounding error. Now the track and every effect
        // are described on the same three axes and the nearest one wins.
        var pool = ShaderStyle.allCases
        if sparing {
            let affordable = pool.filter { $0.cost != .heavy }
            if !affordable.isEmpty { pool = affordable }
        }

        return ShaderStyle.matching(mood.visualCharacter, seed: seed, from: pool)
    }

    // MARK: - Power saving

    /// Why power conditions are holding the wallpaper back.
    enum PowerConstraint: Equatable {
        /// macOS Low Power Mode, which Lunalyr is set to follow.
        case lowPowerMode
        /// Running on battery under an On battery choice other than full
        /// effects.
        case battery(PowerBehaviour)

        /// How far the constraint eases off.
        var behaviour: PowerBehaviour {
            switch self {
            // What was chosen stays, at 30 frames a second and with fewer
            // pixels. (Line patterns took its place, and more power than it.)
            case .lowPowerMode: return .lightEffects
            case .battery(let behaviour): return behaviour
            }
        }

        /// Why, phrased to open a sentence.
        var reason: String {
            switch self {
            case .lowPowerMode: return "Low Power Mode is on"
            case .battery: return "Your Mac is on battery power"
            }
        }

        /// The one-tap way out, named after the setting it changes.
        var overrideTitle: String {
            switch self {
            case .lowPowerMode: return "Stop following Low Power Mode"
            case .battery: return "Keep full effects on battery"
            }
        }
    }

    /// What power saving is doing right now, if anything.
    var powerConstraint: PowerConstraint? {
        Self.powerConstraint(
            followsLowPowerMode: respectLowPower,
            lowPowerModeOn: lowPowerModeOverride ?? ProcessInfo.processInfo.isLowPowerModeEnabled, onBattery: onBattery,
            // Only consulted when a battery rule exists, so a Mac set to keep
            // full effects never needs to watch its power source at all.
            isOnBattery: onBattery != .full && PowerSource.isOnBattery
        )
    }

    /// Stands in for macOS Low Power Mode, for tests and UI snapshots only
    /// (nil: the Mac's own state). Since "Low power visuals" was retired
    /// (27 Nov 2026, C3), Low Power Mode is how they force power saving.
    var lowPowerModeOverride: Bool?

    /// The constraint in force, if any. Low Power Mode keeps to inexpensive
    /// effects; the battery rule does what was chosen for it. When both
    /// apply, the one that eases off most wins -- so "Colour only" on
    /// battery still holds while Low Power Mode is on -- and a tie goes to
    /// Low Power Mode.
    static func powerConstraint(followsLowPowerMode: Bool, lowPowerModeOn: Bool,
                                onBattery: PowerBehaviour, isOnBattery: Bool) -> PowerConstraint? {
        var candidates: [PowerConstraint] = []
        if followsLowPowerMode && lowPowerModeOn { candidates.append(.lowPowerMode) }
        if onBattery != .full && isOnBattery { candidates.append(.battery(onBattery)) }
        var strictest: PowerConstraint?
        for candidate in candidates {
            if let current = strictest, strictness(candidate.behaviour) <= strictness(current.behaviour) { continue }
            strictest = candidate
        }
        return strictest
    }

    private static func strictness(_ behaviour: PowerBehaviour) -> Int {
        switch behaviour {
        case .full: return 0
        case .lightEffects: return 1
        case .patterns: return 2
        case .colourOnly: return 3
        }
    }

    /// Whether power conditions call for keeping the GPU load down, even
    /// where effects are still permitted at all.
    var sparesGPU: Bool { powerConstraint != nil }

    /// The effective background mode once power conditions are taken into
    /// account -- GPU shaders are the expensive layer, so they are the first
    /// thing dropped on battery or in Low Power Mode.
    var effectiveBackgroundMode: BackgroundMode {
        Self.effectiveMode(backgroundMode, under: powerConstraint)
    }

    /// Whether power rules leave a visualiser to draw: Visualisers, or
    /// Music video falling back to Visualisers for songs without a video.
    var drawsVisualiser: Bool {
        let constraint = powerConstraint
        return AudioCaptureGate.visualiserChosen(Self.effectiveMode(backgroundMode, under: constraint),
                                                 fallback: Self.effectiveMode(musicVideoFallback, under: constraint))
    }

    static func effectiveMode(_ chosen: BackgroundMode, under constraint: PowerConstraint?) -> BackgroundMode {
        // A transparent lyrics overlay needs no generated wallpaper, even
        // under power constraints. Never cover the user's desktop as a fallback.
        if chosen == .desktop { return .desktop }
        // (A video is by far the most of them all.)
        if constraint == .lowPowerMode, chosen == .musicVideo { return .colourOnly }
        switch constraint?.behaviour ?? .full {
        case .full: return chosen
        // Effects stay on; `resolvedShader` narrows them to the cheap ones.
        case .lightEffects: return chosen
        case .patterns: return chosen == .colourOnly ? .colourOnly : .pattern
        case .colourOnly: return .colourOnly
        }
    }

    /// Power saving holds animation to 30 fps at most; a slower choice stays.
    static func effectiveRate(_ chosen: AnimationRate, sparingGPU: Bool) -> AnimationRate {
        sparingGPU && chosen.rawValue > AnimationRate.balanced.rawValue ? .balanced : chosen
    }

    /// What the Wallpaper page says while power saving changes what is drawn.
    struct PowerSavingNotice: Equatable {
        let constraint: PowerConstraint
        let message: String
        /// Set when the frame rate is held down as well.
        let frameRateNote: String?
    }

    var powerSavingNotice: PowerSavingNotice? {
        guard let constraint = powerConstraint else { return nil }
        return Self.powerSavingNotice(chosen: backgroundMode, pinnedShader: shaderStyle,
                                      rate: animationRate, constraint: constraint)
    }

    static func powerSavingNotice(chosen: BackgroundMode, pinnedShader: ShaderStyle?,
                                  rate: AnimationRate, constraint: PowerConstraint?) -> PowerSavingNotice? {
        guard let constraint else { return nil }
        let effective = effectiveMode(chosen, under: constraint)
        let held = effectiveRate(rate, sparingGPU: true)
        let rateNote = held != rate ? "Animation is held at \(held.title) as well." : nil
        if effective != chosen {
            return PowerSavingNotice(constraint: constraint, message:
                "\(constraint.reason), so Lunalyr is showing \(effective.title) instead of “\(chosen.title)”.",
                frameRateNote: rateNote)
        }
        // GPU effects and Custom Mix keep running, but `resolvedShader`
        // swaps a pinned heavy effect for a cheap one -- only a swap power
        // saving causes is reported, and Custom Mix draws an effect
        // only for some tracks.
        if chosen == .shader || chosen == .auto, let pinnedShader, pinnedShader.cost == .heavy {
            return PowerSavingNotice(constraint: constraint, message: chosen == .shader
                ? "\(constraint.reason), so \(pinnedShader.title) is swapped for a lighter scene."
                : "\(constraint.reason), so when Custom Mix shows a visualiser, \(pinnedShader.title) is swapped for a lighter one.",
                frameRateNote: rateNote)
        }
        if held != rate {
            return PowerSavingNotice(constraint: constraint, message:
                "\(constraint.reason), so animation is held at \(held.title) instead of \(rate.title).",
                frameRateNote: nil)
        }
        return nil
    }

    /// Lifts `constraint` by changing the setting behind it, exactly as the
    /// Performance page would.
    func overridePowerSaving(_ constraint: PowerConstraint) {
        switch constraint {
        case .lowPowerMode: respectLowPower = false
        case .battery: onBattery = .full
        }
    }

    // MARK: - Appearance adjustments

    /// The least darkening drawn while Increase Contrast is on: half as much
    /// again as the shipped amount.
    static let increasedContrastScrimFloor = 1.5

    static func effectiveScrim(_ preferred: Double, increaseContrast: Bool) -> Double {
        increaseContrast ? max(preferred, increasedContrastScrimFloor) : preferred
    }

    /// What the Darkening slider offers. Under Increase Contrast it starts at
    /// the floor, so the slider always shows what is drawn and a drag can
    /// only store a strength that the user saw.
    static func scrimRange(increaseContrast: Bool) -> ClosedRange<Double> {
        (increaseContrast ? increasedContrastScrimFloor : 0)...2
    }

    var scrimRange: ClosedRange<Double> { Self.scrimRange(increaseContrast: increaseContrast) }

    /// The values Reset Adjustments changes, to put back with `restoreAdvanced(_:)` (Undo).
    struct AdvancedValues: Equatable {
        let effectSpeed, patternOpacity, scrimStrength, vividness, motionBlur: Double
    }

    var advancedValues: AdvancedValues {
        AdvancedValues(effectSpeed: effectSpeed, patternOpacity: patternOpacity, scrimStrength: preferredScrimStrength,
                       vividness: vividness, motionBlur: motionBlur)
    }

    func restoreAdvanced(_ values: AdvancedValues) {
        effectSpeed = values.effectSpeed
        patternOpacity = values.patternOpacity
        scrimStrength = values.scrimStrength
        vividness = values.vividness
        motionBlur = values.motionBlur
    }

    /// Restores every advanced control to its shipped value.
    func resetAdvanced() {
        effectSpeed = ShippedDefaults.effectSpeed
        patternOpacity = ShippedDefaults.patternOpacity
        scrimStrength = ShippedDefaults.scrimStrength
        vividness = ShippedDefaults.vividness
        motionBlur = ShippedDefaults.motionBlur
    }

    var advancedIsDefault: Bool {
        let speed: Bool = effectSpeed == ShippedDefaults.effectSpeed
        let opacity: Bool = patternOpacity == ShippedDefaults.patternOpacity
        let scrim: Bool = preferredScrimStrength == ShippedDefaults.scrimStrength
        let vivid: Bool = vividness == ShippedDefaults.vividness
        let blur: Bool = motionBlur == ShippedDefaults.motionBlur
        return speed && opacity && scrim && vivid && blur
    }

    /// Login items are managed by the system; if registration fails the
    /// toggle is put back so it never claims something untrue. A change that
    /// works clears the last failure's message, and one macOS holds for the
    /// user's approval (switched off in System Settings › Login Items) says
    /// where to allow it instead of looking done.
    private func applyLaunchAtLogin() {
        guard !followingLoginItem else { return }
        var failure: String?
        do {
            if launchAtLogin {
                if loginItem.status != .enabled { try loginItem.register() }
            } else if loginItem.status != .notRegistered && loginItem.status != .notFound {
                try loginItem.unregister()
            }
        } catch {
            failure = error.localizedDescription
        }
        followLoginItem(failure: failure)
    }

    /// Shows what macOS has now, without asking it to change: Settings
    /// calls this as its window comes forward, as Login Items can be
    /// changed in System Settings while Lunalyr runs.
    func refreshLaunchAtLogin() {
        followLoginItem(failure: nil)
    }

    private var followingLoginItem = false

    private func followLoginItem(failure: String?) {
        let status = loginItem.status
        let actual = Self.launchesAtLogin(status)
        followingLoginItem = true
        if actual != launchAtLogin { launchAtLogin = actual }
        followingLoginItem = false
        let message = actual && status == .requiresApproval ? Self.loginItemNeedsApproval : failure
        if launchAtLoginError != message { launchAtLoginError = message }
    }

    /// Registered counts as on, even while macOS waits for approval: the
    /// toggle then stays on beside the message saying where to allow it.
    static func launchesAtLogin(_ status: SMAppService.Status) -> Bool {
        status == .enabled || status == .requiresApproval
    }

    static let loginItemNeedsApproval = "Lunalyr is switched off in System Settings › General › Login Items. Switch it on there to open Lunalyr at login."

    /// Launch at login is waiting for the user's approval in System Settings.
    var launchAtLoginNeedsApproval: Bool { launchAtLoginError == Self.loginItemNeedsApproval }

    @Published var launchAtLoginError: String?

    /// Free for everyone. The paid tier covers our own work -- the advanced
    /// effects and controls -- not Apple's artwork.
    var motionArtworkEnabled: Bool { useMotionArtwork }

    /// Keyed on the album, because motion artwork belongs to a release rather
    /// than to a track -- excluding one song would leave the rest of the album
    /// still animating, which is not what anyone means by "not this one".
    static func exclusionKey(artist: String?, album: String?) -> String {
        "\((artist ?? "").lowercased())|\((album ?? "").lowercased())"
    }

    func excludesMotion(artist: String?, album: String?) -> Bool {
        motionExclusions.contains(Self.exclusionKey(artist: artist, album: album))
    }

    func setMotionExcluded(_ excluded: Bool, artist: String?, album: String?) {
        let key = Self.exclusionKey(artist: artist, album: album)
        guard key != "|" else { return }
        if excluded {
            if !motionExclusions.contains(key) { motionExclusions.append(key) }
        } else {
            motionExclusions.removeAll { $0 == key }
        }
    }

    // MARK: - Google and installed fonts

    private var googleFontLoadID = UUID()
    /// Set when the last attempt failed for want of a connection, so the
    /// family is fetched again once the Mac is back online.
    private var googleFontAwaitsNetwork = false

    func selectFontChoice(_ choice: FontChoice) {
        if choice == .google {
            applyGoogleFont(family: googleFontFamily.isEmpty ? "Inter" : googleFontFamily)
        } else {
            fontChoice = choice
            googleFontLoadID = UUID()
            resolveInstalledFont()
        }
    }

    /// Draws the lyrics in `family`, one of the fonts on this Mac.
    func applyInstalledFont(family: String) {
        installedFontFamily = family
        fontChoice = .installed
        googleFontLoadID = UUID()
        resolveInstalledFont()
    }

    /// Looks for the installed family on this Mac and uses its faces, or
    /// marks it missing so the default typeface stands in. The saved family
    /// is kept, so reinstalling it brings it back.
    func resolveInstalledFont() {
        guard fontChoice == .installed else { installedFontMissing = false; return }
        googleFontAwaitsNetwork = false
        guard !installedFontFamily.isEmpty else {
            installedFontMissing = false
            applyCustomFont(nil, status: nil)
            return
        }
        if let installed = InstalledFontFamily.resolve(installedFontFamily) {
            installedFontMissing = false
            // Unchanged by a font-set notification: nothing to redraw.
            guard googleRegular != installed.regular || googleBold != installed.bold || googleStatus != nil else { return }
            applyCustomFont(GoogleFontsProvider.LoadedFont(regular: installed.regular, bold: installed.bold),
                            family: installed.family, status: nil)
        } else {
            installedFontMissing = true
            applyCustomFont(nil, status: nil)
        }
    }

    func applyGoogleFont(family: String) {
        googleFontFamily = family
        fontChoice = .google
        Task { await loadGoogleFont(family: family) }
    }

    /// A typed family name, tidied: surrounding and repeated spaces go.
    /// `nil` when nothing usable is left -- empty, implausibly long, or
    /// holding characters that no family name uses and that would corrupt
    /// a font request.
    static func normalizedFontFamily(_ raw: String) -> String? {
        let name = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:;@&=?#%<>\"|*"))
        guard !name.isEmpty, name.count <= 64,
              !name.unicodeScalars.contains(where: forbidden.contains) else { return nil }
        return name
    }

    /// The voice a registered font declares in its own classification, when
    /// it declares one.
    static func voice(ofFontNamed name: String) -> LyricFace? {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        let style = CTFontGetSymbolicTraits(font).rawValue & CTFontSymbolicTraits.traitClassMask.rawValue
        switch CTFontStylisticClass(rawValue: style) {
        case .classSlabSerifs: return .slab
        // Georgia, for one, files itself as Clarendon -- a serif to readers.
        case .classOldStyleSerifs, .classTransitionalSerifs, .classModernSerifs,
             .classClarendonSerifs, .classFreeformSerifs: return .serif
        case .classSansSerif: return .sans
        default: return nil
        }
    }

    private func loadGoogleFont(family: String) async {
        guard fontChoice == .google, googleFontFamily == family else { return }
        let id = UUID()
        googleFontLoadID = id
        googleFontAwaitsNetwork = false
        guard let name = Self.normalizedFontFamily(family) else {
            applyCustomFont(nil, status: family.isEmpty ? nil : "“\(family)” isn’t a font family name.")
            return
        }
        func current() -> Bool { googleFontLoadID == id && fontChoice == .google && googleFontFamily == family }

        // A family fetched on an earlier run comes straight from the cache,
        // online or not; then fonts installed on this Mac; then a download.
        let provider = GoogleFontsProvider.shared
        if let cached = await provider.cachedFont(family: name) {
            guard current() else { return }
            applyCustomFont(cached, family: name, status: "Using \(name).")
            return
        }
        guard current() else { return }
        if let installed = InstalledFontFamily.resolve(name) {
            applyCustomFont(GoogleFontsProvider.LoadedFont(regular: installed.regular, bold: installed.bold),
                            family: installed.family, status: "Using \(installed.family), installed on this Mac.")
            return
        }
        googleStatus = "Downloading \(name) from Google Fonts…"
        googleFontState = .loading
        let result = await provider.load(family: name)
        guard current() else { return }
        switch result {
        case .success(let loaded):
            let spelling = loaded.family ?? name
            applyCustomFont(loaded, family: spelling, status: "Using \(spelling).")
            // Keep Google's spelling, so the next launch asks for it directly.
            if spelling != family { googleFontFamily = spelling }
        case .failure(.notFound):
            applyCustomFont(nil, status: "Couldn’t find “\(name)” on Google Fonts or on this Mac. Check the spelling and capitals at fonts.google.com.")
        case .failure(.offline):
            googleFontAwaitsNetwork = true
            applyCustomFont(nil, status: "Can’t reach Google Fonts to download \(name). Lunalyr will try again when you’re back online.")
        case .failure(.unusable):
            applyCustomFont(nil, status: "\(name) downloaded, but macOS couldn’t use it. Try another family.")
        case .failure(.unavailable):
            applyCustomFont(nil, status: "Google Fonts didn’t send \(name). Try again later.")
        }
    }

    private func applyCustomFont(_ font: GoogleFontsProvider.LoadedFont?, family: String = "", status: String?) {
        googleRegular = font?.regular
        googleBold = font?.bold
        if let font {
            googleVoice = GoogleFontsCatalog.voice(of: family) ?? Self.voice(ofFontNamed: font.regular) ?? .sans
        }
        googleStatus = status
        googleFontState = font != nil ? .ready : status == nil ? .idle : .failed
    }

    private func retryGoogleFontAfterReconnect() {
        guard googleFontAwaitsNetwork, fontChoice == .google, googleRegular == nil, !googleFontFamily.isEmpty else { return }
        googleFontAwaitsNetwork = false
        let family = googleFontFamily
        Task { await loadGoogleFont(family: family) }
    }
}

/// A Google or installed family's load: nothing asked for, downloading,
/// in use, or refused (the status says why).
enum GoogleFontState: Equatable {
    case idle, loading, ready, failed
}

/// Launch at login, as macOS keeps it. The app uses `SMAppService.mainApp`;
/// tests pass a stand-in, so they never add a login item.
protocol LoginItemService: AnyObject {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}
