import Foundation

// MARK: - What a new install starts with

/// The values a setting takes while nothing is stored for it, where they
/// changed to the owner's own look: in November 2026 (the visualiser's Star
/// Trails, SF Pro, sung-sweep colour and so on), and again on 26 Dec 2026, as
/// it was on their laptop's screen ("it seems the best basic setup"). Left
/// out: what is personal, and what a person has to agree to (Discord,
/// microphones, looking for videos online) or that costs power. Every
/// reader's fallback points here, so the Settings stores, the parked lyric
/// style, the Settings pages' `@AppStorage` and `reloadLyricStyle` agree.
///
/// An install from before then keeps the defaults it had: on its first
/// launch of this version `DefaultsMigration` writes the old ones (its
/// `legacy` table) for every key here the user never set.
enum ShippedDefaults {
    // Wallpaper
    static let backgroundMode = Settings.BackgroundMode.visualizer
    static let visualizerStyle = AudioVisualizerStyle.starTrails
    /// Hex Grid, pinned within Custom Mix's patterns.
    static let patternStyle = BackgroundStyle.hexGrid
    static let shaderStyle = ShaderStyle.flock
    static let scrimStrength = 0.77
    static let motionPlacement = Settings.MotionPlacement.fit
    static let useMotionArtwork = false
    /// The top of Beat punch's 0-2 range, as the owner has it.
    static let visualizerPunch = 2.0
    static let heavyScenesOnMainDisplayOnly = true
    /// Captures only after macOS's own permission prompt is answered.
    static let audioReactiveEnabled = true
    static let audioSensitivity = 3.0
    // Music videos, for whoever turns them on: darkened and softened a little,
    // the song's scene behind one that is missing.
    static let musicVideoFallback = Settings.BackgroundMode.shader
    static let musicVideoDim = 0.14
    static let musicVideoBlur = 6.0
    static let musicVideoFraming = MusicVideoFraming.ambient
    // The wallpaper's adjustments: Reset Adjustments' values too.
    static let effectSpeed = 0.95
    static let patternOpacity = 0.85
    static let vividness = 1.0
    static let motionBlur = 5.0

    // Behaviour
    static let noLyrics = Settings.NoLyricsBehaviour.trackName
    /// The wallpaper stays, and everything moves at 30 frames a second (the
    /// owner, 26 Dec 2026: "30fps is chill"). Colour only in its place saves
    /// nothing that can be measured while lyrics show; the lyrics are nearly
    /// all of the power, and half the frames are about a third less of it.
    static let onBattery = Settings.PowerBehaviour.lightEffects
    static let animationRate = Settings.AnimationRate.smooth
    static let playerStyle = PlayerStyle.framed
    /// The menu bar lies under the wallpaper while no window is open.
    static let hidesMenuBar = true
    static let showsMenuBarLine = true
    static let menuBarLength = 64.0
    /// Apple's Translation, on this Mac only: lyrics are never sent anywhere.
    static let machineTranslation = true

    // Readability
    static let automaticTextBacking = false
    static let textBacking = 0.0
    static let floatingBackdrop = 0.0
    static let floatingTextSize = 52.0

    // The song's opening title
    static let openingTitleAlways = true
    static let openingTitleStrength = 1.0
    static let openingTitleLeft = 0.06243578529434372
    static let openingTitleLift = 0.08067447569994231
    static let openingTitleScale = 0.8931764417736521

    // Lyric cards
    static let lyricCardAspect = CardAspect.landscape
    static let lyricCardFormats: Set<CardFormat> = [.gif]
    static let lyricCardTextScale = 1.1
    static let lyricCardComposition = LyricComposition.torque

    /// Songs in a row per layout in the rotation; a layout missing gets 1.
    /// Spoken has Cascade's song and Scattered Constellation's, since they
    /// were merged (27 Nov 2026). Road is out of the rotation (0) until the
    /// owner has seen it (5 Dec 2026), and so is Carousel (24 Dec 2026).
    static let rotateLayoutCounts: [String: Int] = [
        "cutout": 1, "spoken": 3, "torque": 2, "hinge": 1, "scattered": 2, "road": 0, "carousel": 0,
        "swell": 0, "squeeze": 0, "heavy": 0, "dive": 0, "rise": 0,
        "corner": 0, "strobe": 0, "crossword": 0, "finePrint": 0, "shadow": 0,
        "bothWays": 0, "shear": 0, "pour": 0, "spill": 0, "register": 0, "slant": 0,
        "elbowRoom": 0, "freshPaint": 0, "everyLine": 0, "dynamic": 0,
    ]

    // MARK: The lyric style (the Desktop style's values)

    /// SF Pro: the system face, so no download, and heavy where it is sung.
    static let fontChoice = Settings.FontChoice.appleMusic
    /// Book (the owner, 25 Dec 2026: "default to book"). Until then a new
    /// install started on Custom Mix, a layout chosen per song, and stored
    /// nothing for it: `DefaultsMigration.keepMix` writes that down for
    /// everyone who had it, so only a new install starts on Book.
    static let lyricComposition: LyricComposition? = .book
    static let lyricScale = 1.5
    static let backingVocalStyle = LyricComposition.scattered
    static let lyricColourMode = LyricColourMode.sungSweep
    static let lyricColourSpeed = 0.8259117625584113
    static let lyricColourStrength = 2.0
    static let lyricColourPastel = false
    static let lyricHighlightMode = LyricHighlightMode.album
    static let wordEntranceMix = ["satinRibbon", "domino", "drop"]
    static let nextWordPreviewLead = 0.25
    /// Per layout, by stored name. Entries for the layouts cut in 2.2
    /// (Broadside, Editorial, Constellation + Editorial), which nothing
    /// read, were dropped on 27 Nov 2026.
    static let wordArrivalByStyle: [String: String] = [
        "cutout": "cutoutSlide", "automatic": "automatic",
        "torque": "mix", "scattered": "mix", "spoken": "mix", "carousel": "automatic",
    ]
    static let wordRevealByStyle: [String: Bool] = ["scattered": true]
    static let nextWordPreviewByStyle: [String: Bool] = ["cutout": true, "scattered": true]

    /// The Floating style a new install starts with, kept under
    /// `LyricStyleProfiles.storeKey(.floating)`: Hinge, at its own size,
    /// with pastel colour and Editorial type.
    static let floatingStyle: [String: Any] = [
        "custom.showTranslations": true,
        "lyricScale": 1.0,
        "custom.nextWordPreviewLead": 0.45,
        "custom.lyricColourSpeed": 2.0,
        "custom.backingVocalStyle": "scattered",
        "custom.lyricColourMode": "sungSweep",
        "custom.editorialAmount": 1.0,
        "custom.romanizationDisplay": "below",
        "custom.wordArrivalByStyle": [
            "cutout": "cutoutSlide", "scattered": "mix", "spoken": "mix",
        ],
        "lyricComposition": "hinge",
        "custom.wordRevealByStyle": wordRevealByStyle,
        "custom.lyricHighlightMode": "album",
        "custom.lyricColourPastel": true,
        "custom.editorialTypography": true,
        "custom.showInterludes": true,
        "custom.messageCards": true,
        "custom.wordEntranceMix": ["cutoutHighlight", "orbit", "lift", "fade"],
        "custom.lyricColourStrength": 2.0,
        "custom.randomizeLyricFonts": false,
        "custom.nextWordPreviewByStyle": nextWordPreviewByStyle,
    ]

    // MARK: Stored forms for "none"

    /// `patternStyle` stored for "let the track pick", now that a missing
    /// key means Hex Grid.
    static let noPattern = -1
    /// `shaderStyle` and `custom.lyricCardComposition` stored for "let the
    /// track pick" / "follow the lyrics".
    static let automatic = "automatic"
}

// MARK: - Keeping an existing install's defaults

/// Runs once, before any store reads the preferences. An install from
/// before the new defaults (it finished or started the welcome, or stored
/// any setting) gets the old default written for each changed key it never
/// set, so nothing it shows changes; a new install gets the new defaults,
/// and the owner's Floating style as its own.
@MainActor
enum DefaultsMigration {
    static let doneKey = "custom.defaults.ownerDefaults2026"
    /// Set once an install knows which layout it started with (`keepMix`).
    static let bookKey = "custom.defaults.bookDefault2026"

    /// Set once an install knows whether it started with the owner's look of 26 Dec 2026 (`keepEarlier`).
    static let lookKey = "custom.defaults.ownersLook2026"

    /// What the keys changed on 26 Dec 2026 defaulted to until then, as stored.
    static let earlier: [String: Any] = [
        "shaderStyle": "lightTrails",
        VisualizerPreferences.Key.punch: 1.0,
        "effectSpeed": 1.0,
        "custom.musicVideoFallback": "auto",
        "custom.musicVideoDim": 0.35,
        "custom.musicVideoBlur": 0.0,
        MusicVideoFraming.youTubeKey: "fill",
        // By the layout under it.
        DesktopOptions.Keys.playerStyle: "",
        DesktopOptions.Keys.hidesMenuBar: false,
        LunalyrExtras.Keys.menuBarLine: false,
        LunalyrExtras.Keys.menuBarLength: 36.0,
        LunalyrExtras.Keys.lyricCardComposition: "scattered",
        FloatingLyricsOptions.Keys.textSize: 93.0,
        OpeningTitle.Placement.leftKey: 0.03317977241847826,
        OpeningTitle.Placement.liftKey: 0.045021890096618396,
        "custom.nextWordPreviewLead": 0.45,
        "custom.wordEntranceMix": ["cutoutHighlight", "orbit", "lift", "fade"],
        "custom.wordArrivalByStyle": ["cutout": "cutoutSlide", "automatic": "automatic", "torque": "mix", "scattered": "mix", "spoken": "fade"],
    ]

    /// What each changed key defaulted to before, as stored.
    static let legacy: [String: Any] = [
        "backgroundMode": "auto",
        "custom.visualizerStyle": "silk",
        "patternStyle": ShippedDefaults.noPattern,
        "shaderStyle": ShippedDefaults.automatic,
        "scrimStrength": 1.0,
        "motionPlacement": "fill",
        "useMotionArtwork": true,
        VisualizerPreferences.Key.punch: 1.0,
        VisualizerPreferences.Key.heavyScenesOnMainDisplay: false,
        "custom.audioReactiveEnabled": false,
        "custom.audioSensitivity": 1.0,
        "noLyrics": "notice",
        "onBattery": "lightEffects",
        "custom.animationRate": 30,
        MachineTranslationOptions.Keys.enabled: false,
        DesktopOptions.Keys.automaticTextBacking: true,
        DesktopOptions.Keys.textBacking: 0.35,
        FloatingLyricsOptions.Keys.backdrop: 0.6,
        FloatingLyricsOptions.Keys.textSize: 44.0,
        OpeningTitle.alwaysKey: false,
        OpeningTitle.strengthKey: OpeningTitle.restOpacity,
        // The place worked out from the screen, low on the left.
        OpeningTitle.Placement.leftKey: OpeningTitle.Placement.computedPlace,
        OpeningTitle.Placement.liftKey: OpeningTitle.Placement.computedPlace,
        OpeningTitle.Placement.scaleKey: 1.0,
        LyricCardPopoutModel.Keys.aspect: "portrait",
        LyricCardPopoutModel.Keys.formats: ["mp4", "png"],
        LyricCardPopoutModel.Keys.textScale: 0.85,
        LunalyrExtras.Keys.lyricCardComposition: ShippedDefaults.automatic,
        LyricLayoutRotation.countsKey: [String: Int](),
    ].merging(legacyStyle) { general, _ in general }

    /// The changed keys that belong to a lyric style (`LyricStyleProfiles.keys`).
    static let legacyStyle: [String: Any] = [
        "fontChoice": "manrope",
        // Constellation, merged into Scattered since: `LayoutCutMigration`,
        // which runs after this, moves it there with the entrance it had.
        "lyricComposition": "constellation",
        "lyricScale": 1.0,
        // Follows the lead's layout.
        BackingVocals.styleKey: "",
        LyricColourOptions.Keys.mode: "albumDrift",
        LyricColourOptions.Keys.speed: 1.0,
        LyricColourOptions.Keys.strength: 1.0,
        LyricColourOptions.Keys.pastel: true,
        LyricHighlightOptions.Keys.mode: "complement",
        "custom.wordEntranceMix": ["fade", "lift", "cutoutFold"],
        "custom.wordArrivalByStyle": [String: String](),
        "custom.wordRevealByStyle": [String: Bool](),
        "custom.nextWordPreviewByStyle": [String: Bool](),
    ]

    /// Keys whose presence shows Lunalyr ran here before.
    static var installMarkers: [String] {
        ["hasOnboarded", FloatingLyricsOptions.Keys.surface, FloatingLyricsOptions.Keys.displays,
         LyricStyleProfiles.storeKey(.desktop), LyricStyleProfiles.storeKey(.floating),
         "custom.settingsPage", SettingsPlace.key, SettingsVisualStyle.key, SettingsVisualStyle.chosenKey]
            + LyricStyleProfiles.keys + Array(legacy.keys)
            // Retired with a layout, but still a sign of an old install.
            + RetiredLayouts.merged.flatMap(\.retiredKeys)
    }

    static func isExistingInstall(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: "hasOnboarded") || installMarkers.contains { defaults.object(forKey: $0) != nil }
    }

    /// Once per install. Returns true when the old defaults were written.
    @discardableResult
    static func run(_ defaults: UserDefaults) -> Bool {
        let ranBefore = defaults.object(forKey: doneKey) != nil, wasHere = ranBefore || isExistingInstall(defaults)
        defer {
            if defaults.object(forKey: lookKey) == nil {
                if wasHere { keepEarlier(defaults) }
                defaults.set(wasHere ? "kept" : "new", forKey: lookKey)
            }
            if defaults.object(forKey: bookKey) == nil {
                if ranBefore { keepMix(defaults) }
                defaults.set(ranBefore ? "kept" : "started", forKey: bookKey)
            }
        }
        guard !ranBefore else { return false }
        let existing = isExistingInstall(defaults)
        if existing {
            keepLegacyDefaults(defaults)
        } else if defaults.object(forKey: LyricStyleProfiles.storeKey(.floating)) == nil {
            defaults.set(ShippedDefaults.floatingStyle, forKey: LyricStyleProfiles.storeKey(.floating))
        }
        defaults.set(existing ? "kept" : "new", forKey: doneKey)
        return existing
    }

    /// Whoever had Lunalyr before 26 Dec 2026 keeps the look they have: what
    /// they never set is written down as it was, at the top level, in both
    /// kept styles and in every monitor's.
    private static func keepEarlier(_ defaults: UserDefaults) {
        for (key, value) in earlier where defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        let monitors = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("custom.look.") }.sorted()
        for storeKey in LyricsSurface.allCases.map(LyricStyleProfiles.storeKey) + monitors {
            guard var style = defaults.dictionary(forKey: storeKey) else { continue }
            let holds = Set(monitors.contains(storeKey) && storeKey.hasSuffix(LyricsSurface.desktop.rawValue) ? MonitorLookKeys.all : MonitorLookKeys.style)
            for (key, value) in earlier where holds.contains(key) && style[key] == nil { style[key] = value }
            defaults.set(style, forKey: storeKey)
        }
    }

    /// An install from between November and Christmas 2026 that never chose a
    /// layout shows Custom Mix because nothing is stored: that is written
    /// down, for the style being edited, both kept styles and each monitor's,
    /// so nothing it shows changes. (An older one has its own old default,
    /// `legacy`.)
    private static func keepMix(_ defaults: UserDefaults) {
        let key = "lyricComposition"
        if defaults.object(forKey: key) == nil { defaults.set(ShippedDefaults.automatic, forKey: key) }
        let kept = LyricsSurface.allCases.map(LyricStyleProfiles.storeKey)
            + defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("custom.look.") }.sorted()
        for storeKey in kept {
            guard var style = defaults.dictionary(forKey: storeKey), style[key] == nil else { continue }
            style[key] = ShippedDefaults.automatic
            defaults.set(style, forKey: storeKey)
        }
    }

    /// Writes the old default of every changed key not set, at the top level
    /// (the style being edited, and every other setting) and in each kept
    /// style, whose missing keys would read the new defaults.
    private static func keepLegacyDefaults(_ defaults: UserDefaults) {
        for (key, value) in legacy where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        for surface in LyricsSurface.allCases {
            let storeKey = LyricStyleProfiles.storeKey(surface)
            guard var style = defaults.dictionary(forKey: storeKey) else { continue }
            var changed = false
            for (key, value) in legacyStyle where style[key] == nil {
                style[key] = value
                changed = true
            }
            if changed { defaults.set(style, forKey: storeKey) }
        }
    }
}
