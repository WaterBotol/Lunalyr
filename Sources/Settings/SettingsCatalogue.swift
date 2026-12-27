import Foundation

/// One user-facing setting or action in the Settings window: where it lives,
/// what it is called there, what stores it and the words that find it.
///
/// The catalogue is the redesign's safety net: `SettingsReachabilityTests`
/// checks that every stored `custom.*` key is either here or deliberately
/// left out (`SettingsCatalogue.excludedKeys`), that every entry's page is in
/// the sidebar, and that searching an entry's label finds it.
struct SettingsCatalogueEntry: Hashable, Identifiable {
    enum Kind: String, CaseIterable {
        case toggle, slider, choice, action, textField
    }

    /// The page it is on.
    let page: SettingsPage
    /// The section (or card) it sits in, as titled on the page.
    let section: String
    /// Its label as shown (or, for a control without visible text, as
    /// VoiceOver reads it).
    let label: String
    let kind: Kind
    /// The `UserDefaults` keys it reads or writes; empty for an action that
    /// stores nothing.
    let keys: [String]
    /// The store property, when the value isn't a plain key
    /// (`"Settings.launchAtLogin"`, kept by macOS).
    let store: String?
    /// Other words a person might type for it.
    let keywords: [String]
    /// The label is a name (a lyric source, an entrance), not a sentence.
    let labelIsName: Bool

    var id: String { page.rawValue + "|" + label }

    init(_ page: SettingsPage, _ section: String, _ label: String, _ kind: Kind,
         keys: [String] = [], store: String? = nil, keywords: [String] = [],
         name: Bool = false) {
        self.page = page
        self.section = section
        self.label = label
        self.kind = kind
        self.keys = keys
        self.store = store
        self.keywords = keywords
        self.labelIsName = name
        let parts: [String] = [label, section] + keywords
        self.searchText = SettingsCatalogue.fold(parts.joined(separator: " "))
    }

    /// Label, section and keywords, folded for search.
    let searchText: String

    /// Whether every one of `words` (already folded) is in this entry.
    func matches(words: [String]) -> Bool {
        guard !words.isEmpty else { return true }
        let text = searchText
        return words.allSatisfy { text.contains($0) }
    }
}

/// Every user-facing setting and action in the Settings window, page by
/// page in the order the pages show them.
///
/// Deliberately left out:
/// - Status banners' one-off fixes that only appear while something is
///   wrong (power saving's override and "Performance Settings…", "Open Login
///   Items…" while launch at login waits, "Use Custom Mix" on Animated
///   covers): each repeats a setting that is catalogued.
/// - Read-only rows (Lyrics from, Timing, Connection, Sharing status, the
///   audio meters, version text) and captions.
/// - The Settings window's own chrome: the toolbar's Larger/Smaller Preview
///   and Show/Hide Preview (`custom.settingsLargePreview`,
///   `custom.settingsShowsPreview`), Advanced's search field, the place
///   remembered (`custom.settingsPlace`) and the window frame.
/// - The lyric card window's own controls (shape, formats, background, text
///   size), reached through "Open Lyric Card…".
/// - Menu-bar-panel-only actions: Quit Lunalyr, Join with code, Video
///   earlier / later for a music video, the listen-along banners.
/// - Keys that store state rather than a choice; see `excludedKeys`.
enum SettingsCatalogue {
    static let all: [SettingsCatalogueEntry] = {
        let pages: [[SettingsCatalogueEntry]] = [
            wallpaper, text, animation, covers, timing, readings, general, share, performance,
        ]
        return pages.flatMap { $0 }
    }()

    /// The entries on `page`.
    static func entries(on page: SettingsPage) -> [SettingsCatalogueEntry] {
        byPage[page] ?? []
    }

    private static let byPage: [SettingsPage: [SettingsCatalogueEntry]] = Dictionary(grouping: all, by: \.page)

    /// Every key some entry stores.
    static var keys: Set<String> { Set(all.flatMap(\.keys)) }

    /// The entries `query` (several words allowed) finds, those whose label
    /// matches first.
    static func search(_ query: String) -> [SettingsCatalogueEntry] {
        let words = searchWords(query)
        guard !words.isEmpty else { return [] }
        let found = all.filter { $0.matches(words: words) }
        let labelled = found.filter { entry in
            let label = fold(entry.label)
            return words.allSatisfy { label.contains($0) }
        }
        let others = found.filter { entry in !labelled.contains(entry) }
        return labelled + others
    }

    /// A query's words, folded as entries are.
    static func searchWords(_ query: String) -> [String] {
        fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// Lowercased, accents and curly quotes evened out, so "colour" finds
    /// "Colour" and "im" or "i'm" finds "I’m".
    static func fold(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.replacingOccurrences(of: "\u{2019}", with: "'")
    }

    /// Keys the app stores that no setting in the window shows, and why. A
    /// prefix ending in "." stands for every key under it.
    static let excludedKeys: [String: String] = [
        "hasOnboarded": "Whether the welcome was seen; Show Welcome Again… replays it.",
        "custom.looks.saved": "The user's saved Looks, kept by LookStore; each Look's settings are catalogued on their own.",
        "custom.looks.current": "Which Look was last applied, kept by LookStore.",
        "custom.whatsNew.seen": "The release whose What's new card was closed or skipped (WhatsNew.swift).",
        "custom.whatsNew.announced": "The release whose What's new note under the menu bar was shown (WhatsNew.swift).",
        "custom.audioCaptureConfirmed": "Remembers that system audio capture worked once.",
        "custom.karaoke.guideHidden": "Don't show this again, ticked in the Karaoke how-to; How to Sing Along… still shows it.",
        "custom.karaoke.playerBefore": "The player chosen before Karaoke switched to AirPlay, put back when it goes off (KaraokeGuide.swift).",
        "custom.karaoke.look": "Karaoke's layout (Stage, Neon, Band, Scroll), chosen in the menu-bar panel while Karaoke is on.",
        "custom.karaoke.title": "Where Karaoke puts the song's title, chosen in the menu-bar panel while Karaoke is on.",
        "custom.karaoke.titleCorner": "Which top corner Karaoke's small title sits in, chosen in the menu-bar panel.",
        "custom.karaoke.background": "What plays behind the karaoke lyrics, chosen in the menu-bar panel while Karaoke is on.",
        "custom.karaoke.scene": "The scene once drawn behind the karaoke lyrics (removed); read once at launch and removed, a stored Scene background becoming Music Video.",
        "custom.karaoke.videoFolder": "The folder of the owner's own videos for Karaoke's My Videos, chosen in the menu-bar panel.",
        "custom.karaoke.screen": "The display Karaoke covers in full screen, chosen in the menu-bar panel (Full screen ›).",
        "custom.karaoke.screenDeclined": "Full screen was turned off on purpose, so Karaoke picks no display by itself again.",
        "custom.karaoke.scoring": "Karaoke scoring, switched in the menu-bar panel while Karaoke is on.",
        "custom.karaoke.microphone": "The one microphone Karaoke scoring listened to before several could be picked; read once to migrate to custom.karaoke.microphones, then removed.",
        "custom.karaoke.microphones": "The microphones Karaoke scoring listens to and Hear mics plays, each with its name, picked in the menu-bar panel (Microphones ›) or Karaoke Controls.",
        "custom.karaoke.ranking": "Karaoke's top scores of the last 30 days (score, song, who sang, date), kept by KaraokeRanking and emptied by Clear Ranking.",
        "custom.karaoke.lyricFont": "Karaoke set in the lyric font instead of its own, chosen in the menu-bar panel (Font ›).",
        "custom.karaoke.learnTunes": "Learn songs' tunes while listening, switched in Karaoke Controls and the welcome (on by default).",
        "custom.karaoke.hearMics": "Hear mics through this Mac, switched in Karaoke Controls (off by default).",
        "custom.karaoke.micEffects": "Each picked microphone's volume, echo, reverb and preset for Hear mics, set in Karaoke Controls.",
        "custom.karaoke.cheerVolume": "The Cheer pad's sound volume, set in Karaoke Controls › Cheer Pad (Off until set).",
        "custom.karaoke.cheerAuto": "Cheer when a score is 90 or more, switched in Karaoke Controls › Cheer Pad (off by default).",
        "custom.screenAudioPermissionDeclined": "Remembers a declined Screen Recording prompt.",
        "custom.defaults.ownerDefaults2026": "One-time migration that kept an existing install's old defaults.",
        "custom.defaults.ownersLook2026": "One-time migration that kept an install's own look when the owner's became the default.",
        "custom.defaults.bookDefault2026": "One-time migration that kept Custom Mix for whoever had it when Book became the default.",
        "custom.defaults.layoutCuts": "One-time migration that moved each cut layout's settings to the layout it became.",
        "echoStrength": "Retired with the Echo layout; removed at launch.",
        "constellationSpread": "Retired with the Constellation layout; removed at launch.",
        "constellationLinkOpacity": "Retired with the Constellation layout; removed at launch.",
        "custom.desktopPlayer.pendingQueuePlaylistIDs": "Desktop player's queue state.",
        "custom.desktopPlayer.player": "Desktop player's last-used player.",
        "custom.desktopPlayer.queuePlaylistID": "Desktop player's queue state.",
        "custom.desktopPlayer.timeMode": "Desktop player's elapsed/remaining toggle, set on the player itself.",
        "custom.lyricCardAspect": "Set in the lyric card window.",
        "custom.lyricCardBackgroundPath": "Set in the lyric card window.",
        "custom.lyricCardFormats": "Set in the lyric card window.",
        "custom.lyricCardTextScale": "Set in the lyric card window.",
        "custom.lyricCardUseSong": "Set in the lyric card window.",
        "custom.wallpaperPaused": "Where Pause was kept before it lasted one session; removed at launch.",
        "custom.lowPowerVisuals": "Retired Low power visuals (27 Nov 2026); removed once at launch, read as off, so every wallpaper stays as chosen.",
        "custom.lyricCardLinesBefore": "Retired lyric card line count; removed at launch.",
        "custom.lyricCardLinesAfter": "Retired lyric card line count; removed at launch.",
        "custom.lyricSourcesSeen": "One-time migration that offers lyric sources added later.",
        "custom.lyricSourcesSeenAMLL": "One-time migration that offered AMLL.",
        "custom.lyricSourcesSeenMusixmatch": "One-time migration that offered Musixmatch.",
        "custom.lyricStyle.": "The Desktop and Floating styles from before each monitor had its own; read once to migrate, for one release.",
        "custom.floatingTitleCentre": "Where the floating title row used to sit; read once to place the title card.",
        "custom.floatingTitleEdge": "Where the floating title row used to sit; read once to place the title card.",
        "custom.floatingTitleScale": "Where the floating title row used to sit; read once to place the title card.",
        "custom.floating.display": "Where the one floating window went before each display had a choice; read once to migrate.",
        "custom.musicVideoAutoOffsets": "Retired; read once to migrate.",
        "custom.libraryVideoFraming": "Retired library-video framing (27 Nov 2026); read once at launch into the one Framing, then removed.",
        "custom.musicVideoCache": "Cache of each song's video.",
        "custom.musicVideoStill": "Cache of videos found to be still pictures.",
        "custom.preferWordTimedLRCLIB": "Retired; removed at launch.",
        "custom.preferWordTiming": "Retired; removed at launch.",
        "custom.rotateLayoutsCursor": "Where the layout rotation has got to.",
        "custom.settingsLargePreview": "Settings toolbar: Larger Preview.",
        "custom.settingsShowsPreview": "Settings toolbar: Show/Hide Preview.",
        "custom.settingsPage": "The page Settings last showed before it had simple places; a sign of an earlier install.",
        "custom.settingsPlace": "The place Settings last showed.",
        "custom.wallpaperOnly.skippedLyrics": "The first welcome was for just wallpapers, so its pages about lyrics are still to be shown if they are ever wanted.",
        "custom.artistStyles": "Styles found for artists whose genre says nothing (`SongGenres`): remembered, not chosen.",
        "custom.titlePerMonitor": "Whether the title card's settings have been given to each monitor (`TitlePerMonitor`).",
        "custom.songGenres": "Genres found for songs whose player names none (`SongGenres`): remembered, not chosen.",
        "custom.settingsLookTab": "What Look last offered: ready-made looks, lyrics, background or text.",
        "custom.settingsStyleChosen": "Whether a look was picked in the welcome.",
        "custom.settingsWindow": "The Settings window's frame.",
        "custom.karaokeControlsWindow": "The Karaoke Controls window's frame.",
        "custom.updates.adoptedDailyChecks": "One-time migration to daily update checks.",
    ]

    // MARK: Look

    private static let wallpaper: [SettingsCatalogueEntry] = [
        .init(.wallpaper, "Monitor", "Monitor", .choice, keys: ["custom.lookMonitor"],
              keywords: ["display", "screen", "monitors", "each monitor", "per monitor", "separate settings",
                         "second display", "external display"]),
        .init(.wallpaper, "Monitor", "This monitor shows", .choice, keys: ["custom.displayLyrics"],
              keywords: ["display", "screen", "floating", "desktop", "both", "none", "wallpaper only"]),
        .init(.wallpaper, "Monitor", "Copy to All Monitors…", .action, keys: ["custom.look."],
              keywords: ["display", "screen", "every monitor", "same look", "copy look"]),
        .init(.wallpaper, "Monitor", "Same on every monitor", .toggle, keys: ["custom.lookSameEverywhere"],
              keywords: ["display", "screen", "all monitors", "one look", "mirror look"]),
        .init(.wallpaper, "Picture", "Wallpaper type", .choice, keys: ["backgroundMode"],
              keywords: ["background", "mode", "custom mix", "match the music", "gpu effects", "line patterns", "visualiser",
                         "visualizer", "colour only", "your wallpaper", "image or video", "music video"]),
        .init(.wallpaper, "Picture", "Start each song with", .choice, keys: ["custom.musicVideoOpening", TitleOpening.key],
              keywords: ["music video", "opening", "intro", "introduction", "transition", "song change", "album cover", "song title", "glow", "title card"]),
        .init(.wallpaper, "Custom Mix", "Visualiser", .choice, keys: ["shaderStyle"],
              keywords: ["shader", "gpu effects", "scene", "nebula", "light trails"]),
        .init(.wallpaper, "Custom Mix", "Pattern", .choice, keys: ["patternStyle"],
              keywords: ["line patterns", "lines"]),
        .init(.wallpaper, "Colour only", "Album gradient", .toggle, keys: ["custom.albumGradientWallpaper"],
              keywords: ["colour only", "color", "cover colours"]),
        .init(.wallpaper, "Visualiser", "Scene", .choice, keys: ["custom.visualizerStyle"],
              keywords: ["visualiser", "visualizer", "gpu effects", "shader", "nebula", "light trails", "galaxy", "clouds", "wavefield", "star trails", "aurora"]),
        .init(.wallpaper, "Visualiser", "Colours", .choice, keys: ["custom.starTrailsColours"],
              keywords: ["colors", "album cover", "original", "visualiser", "scene colours"]),
        .init(.wallpaper, "Visualiser", "Beat punch", .slider, keys: ["custom.visualizerPunch"],
              keywords: ["flash", "beat", "visualiser"]),
        .init(.wallpaper, "Music video", "Main display only by default", .toggle,
              keys: ["custom.visualizerHeavyScenesOnMainDisplay"],
              keywords: ["displays", "monitors", "music video", "heavy scenes", "performance"]),
        .init(.wallpaper, "Image or video", "File", .action, keys: ["custom.wallpaperPath", "custom.wallpaperName"],
              keywords: ["choose", "import", "picture", "photo", "image", "video", "movie", "custom wallpaper"]),
        .init(.wallpaper, "Image or video", "Placement", .choice, keys: ["custom.wallpaperPlacement"],
              keywords: ["fill", "fit", "image", "video"]),
        .init(.wallpaper, "Music video", "Search YouTube for videos", .toggle, keys: ["custom.musicVideoOnline"],
              keywords: ["music video", "online", "youtube"]),
        .init(.wallpaper, "Music video", "Without a video", .choice, keys: ["custom.musicVideoFallback"],
              keywords: ["music video", "fallback"]),
        .init(.wallpaper, "Music video", "YouTube link", .textField, keys: ["custom.musicVideoLinks"],
              keywords: ["music video", "paste", "url", "use", "clear"]),
        .init(.wallpaper, "Music video", "Search YouTube…", .action,
              keywords: ["music video", "find video", "pick video"]),
        .init(.wallpaper, "Music video", "Open video on YouTube", .action,
              keywords: ["music video", "browser"]),
        .init(.wallpaper, "Music video", "Video timing", .action,
              keys: ["custom.musicVideoOffsets", "custom.musicVideoOffsetVideos"],
              keywords: ["music video", "offset", "nudge", "earlier", "later", "intro", "reset", "sync"]),
        .init(.wallpaper, "Music video", "Tap to sync", .action,
              keys: ["custom.musicVideoOffsets", "custom.musicVideoOffsetVideos"],
              keywords: ["music video", "video timing", "tap now", "tap again"]),
        .init(.wallpaper, "Music video", "Show the video on", .choice, keys: ["custom.musicVideoDisplays"],
              keywords: ["music video", "displays", "monitors", "screens"]),
        .init(.wallpaper, "Music video", "Framing", .choice, keys: ["custom.musicVideoFraming"],
              keywords: ["music video", "youtube videos", "library videos", "fill the screen", "show the whole video",
                         "ambient glow", "crop"]),
        .init(.wallpaper, "Music video", "Video dimming", .slider, keys: ["custom.musicVideoDim"],
              keywords: ["music video", "darken", "dim"]),
        .init(.wallpaper, "Music video", "Video blur", .slider, keys: ["custom.musicVideoBlur"],
              keywords: ["music video", "soften"]),
        .init(.wallpaper, "Music response", "System audio", .toggle, keys: ["custom.audioReactiveEnabled"],
              keywords: ["music response", "audio reactive", "visualiser", "listen"]),
        .init(.wallpaper, "Music response", "Sensitivity", .slider, keys: ["custom.audioSensitivity"],
              keywords: ["music response", "audio", "visualiser"]),
        .init(.wallpaper, "Music response", "Capture method", .choice, keys: ["custom.audioCaptureMethod"],
              keywords: ["audio setup", "diagnostics", "system audio", "screen recording", "tap"]),
        // The adjustments sit in the section of the type showing (the
        // visualiser's, Custom Mix's, Line patterns'…).
        .init(.wallpaper, "Visualiser", "Motion speed", .slider, keys: ["effectSpeed"],
              keywords: ["effect speed", "animation speed", "adjustments"]),
        .init(.wallpaper, "Visualiser", "Colour richness", .slider, keys: ["vividness"],
              keywords: ["color", "vividness", "saturation", "adjustments"]),
        .init(.wallpaper, "Visualiser", "Darkening", .slider, keys: ["scrimStrength"],
              keywords: ["scrim", "dim", "darken", "adjustments"]),
        .init(.wallpaper, "Line patterns", "Pattern visibility", .slider, keys: ["patternOpacity"],
              keywords: ["opacity", "line patterns", "adjustments"]),
        .init(.wallpaper, "Visualiser", "Reset Adjustments", .action,
              keys: ["effectSpeed", "vividness", "scrimStrength", "patternOpacity", "motionBlur"],
              keywords: ["defaults", "restore", "adjustments"]),
    ]

    private static let text: [SettingsCatalogueEntry] = [
        .init(.typography, "Picture", "Editing", .choice, keys: ["custom.lyricsSurface"],
              keywords: ["floating style", "desktop style", "style", "edit"]),
        .init(.typography, "Displays", "This display", .choice, keys: ["custom.displayLyrics"],
              keywords: ["floating", "desktop", "over apps", "show lyrics", "monitor", "screen", "both", "none",
                         "wallpaper only", "surface", "window"]),
        .init(.typography, "Picture", "Layout", .choice, keys: ["lyricComposition"],
              keywords: ["composition", "custom mix", "match the music", "scattered", "cascade", "editorial",
                         "constellation", "spoken", "cutout"]),
        .init(.typography, "Picture", "Mix", .choice, keys: ["custom.lyricMix"],
              keywords: ["mixes", "layouts within a song", "genre", "matched to the song", "chorus", "verse", "ready-made"]),
        .init(.typography, "Picture", "Change layout every song", .toggle, keys: ["custom.rotateLayouts"],
              keywords: ["rotate", "rotation", "next layout"]),
        .init(.typography, "Style", "Layouts in the rotation", .slider, keys: ["custom.rotateLayoutCounts"],
              keywords: ["rotate", "songs in a row", "never"]),
        .init(.typography, "Style", "Use remembered styles", .toggle, keys: ["custom.styleMemory.enabled"],
              keywords: ["style memory", "per song", "per artist", "remembered styles"]),
        .init(.typography, "Style", "Remember for This Song", .action, keys: ["custom.styleMemory.songs"],
              keywords: ["style memory", "save style", "remembered styles"]),
        .init(.typography, "Style", "Remember for Artist", .action, keys: ["custom.styleMemory.artists"],
              keywords: ["style memory", "save style", "remembered styles"]),
        .init(.typography, "Style", "Update with the Choices Above", .action,
              keys: ["custom.styleMemory.songs", "custom.styleMemory.artists"], keywords: ["style memory"]),
        .init(.typography, "Style", "Update", .action,
              keys: ["custom.styleMemory.songs", "custom.styleMemory.artists"],
              keywords: ["style memory", "remembered layout", "remembered colour"]),
        .init(.typography, "Style", "Forget", .action,
              keys: ["custom.styleMemory.songs", "custom.styleMemory.artists"],
              keywords: ["style memory", "remembered style"]),
        .init(.typography, "Style", "Forget All", .action,
              keys: ["custom.styleMemory.songs", "custom.styleMemory.artists"],
              keywords: ["style memory", "remembered styles", "clear"]),
        .init(.typography, "Size and place", "Lyric size", .slider, keys: ["lyricScale"],
              keywords: ["text size", "scale", "bigger", "smaller"]),
        .init(.typography, "Size and place", "Size", .choice, keys: ["custom.floating.textSize"],
              keywords: ["floating", "small", "medium", "large"]),
        .init(.typography, "Size and place", "Text size", .slider, keys: ["custom.floating.textSize"],
              keywords: ["floating", "points", "font size"]),
        .init(.typography, "Size and place", "Place", .choice, keys: ["custom.floating.placement"],
              keywords: ["floating", "position", "placement", "corner", "custom"]),
        .init(.typography, "Size and place", "Edit position…", .action,
              keys: ["custom.floating.frames", "custom.floating.placements"],
              keywords: ["floating", "move", "drag", "resize", "done"]),
        .init(.typography, "Size and place", "Reset size", .action,
              keys: ["custom.floating.frames", "custom.floating.sizes"], keywords: ["floating", "forget size"]),
        .init(.typography, "Typeface", "Typeface", .choice, keys: ["fontChoice"],
              keywords: ["font", "manrope", "google fonts", "installed font"]),
        // One menu for the Randomise and Editorial switches and the
        // Editorial amount slider (C4); it writes all three keys.
        .init(.typography, "Typeface", "Font variety", .choice,
              keys: ["custom.randomizeLyricFonts", "custom.editorialTypography", "custom.editorialAmount"],
              keywords: ["randomise lyric fonts", "randomize", "random", "mix", "typefaces", "font",
                         "editorial typography", "editorial amount", "editorial", "magazine", "second typeface"]),
        .init(.typography, "Typeface", "Google Fonts family", .choice, keys: ["googleFontFamily"],
              keywords: ["font", "typeface", "family"]),
        .init(.typography, "Typeface", "Any family", .textField, keys: ["googleFontFamily"],
              keywords: ["font", "installed", "google fonts", "use"]),
        .init(.typography, "Typeface", "Installed family", .choice, keys: ["custom.installedFontFamily"],
              keywords: ["font", "installed", "font book", "this mac", "search fonts"]),
        .init(.typography, "Typeface", "Find new fonts", .action, keys: ["custom.installedFontFamily"],
              keywords: ["refresh fonts", "newly installed", "font book"]),
        .init(.typography, "Colour", "Colour", .choice, keys: ["custom.lyricColourMode"],
              keywords: ["color", "text colour", "pastel", "album", "gradient", "sung sweep"]),
        .init(.typography, "Colour", "Highlight colour", .choice, keys: ["custom.lyricHighlightMode"],
              keywords: ["color", "cutout", "tiles", "accent"]),
        .init(.typography, "Colour", "Colour strength", .slider, keys: ["custom.lyricColourStrength"],
              keywords: ["color", "vivid", "neutral"]),
        .init(.typography, "Colour", "Colour speed", .slider, keys: ["custom.lyricColourSpeed"],
              keywords: ["color", "drift", "lively", "slow"]),
        .init(.typography, "Colour", "Colour 1", .choice, keys: ["custom.lyricColourCustom"],
              keywords: ["color", "custom gradient", "colour picker", "remove colour"]),
        .init(.typography, "Colour", "Add Colour", .action, keys: ["custom.lyricColourCustom"],
              keywords: ["color", "custom gradient", "fourth colour"]),
        .init(.typography, "Colour", "Make the colours pastel", .toggle, keys: ["custom.lyricColourPastel"],
              keywords: ["color", "pastel", "custom gradient", "exact colours", "saturated", "vivid"]),
        .init(.typography, "Colour", "Your highlight colour", .choice, keys: ["custom.lyricHighlightCustom"],
              keywords: ["color", "custom", "highlight"]),
        .init(.typography, "Readability", "Automatic text backing", .toggle, keys: ["custom.textBackingAutomatic"],
              keywords: ["shadow", "readable", "legibility", "contrast"]),
        .init(.typography, "Readability", "Shade under the menu bar", .toggle, keys: ["custom.menuBarShade"],
              keywords: ["menu bar", "bright", "washed out"]),
        .init(.typography, "Readability", "Text backing", .slider, keys: ["custom.textBacking"],
              keywords: ["shadow", "readable", "legibility", "contrast"]),
        .init(.typography, "Readability", "Shade behind lyrics", .slider, keys: ["custom.floating.backdrop"],
              keywords: ["floating", "backdrop", "shadow", "readable", "over apps"]),
        .init(.typography, "Readability", "Fade when the pointer is over them", .toggle,
              keys: ["custom.floating.fadeUnderPointer"], keywords: ["floating", "mouse", "cursor", "hover"]),
        .init(.typography, "Shown with the lyrics", "Song title", .choice, keys: ["custom.openingTitle", "custom.openingTitleAlways"],
              keywords: ["opening title", "artist", "intro", "at the start", "now playing", "whole song", "always",
                         "keep on screen"]),
        .init(.typography, "Shown with the lyrics", "Title card", .choice, keys: ["custom.openingTitleStyle"],
              keywords: ["song title", "classic", "player", "big cover", "headline", "film", "one line", "small", "progress", "now playing"]),
        .init(.typography, "Shown with the lyrics", "Title strength", .slider, keys: ["custom.openingTitleStrength"],
              keywords: ["opening title", "song title", "opacity", "fade", "dim", "solid", "kept"]),
        .init(.typography, "Shown with the lyrics", "Reset title position", .action,
              keys: ["custom.openingTitleLeft", "custom.openingTitleLift", "custom.openingTitleScale",
                     "custom.floating.titleFrames", "custom.floating.titleStart"],
              keywords: ["opening title", "move", "resize", "position", "size", "drag", "title card"]),
        .init(.typography, "Shown with the lyrics", "Show the floating lyrics", .toggle, keys: ["custom.floating.showsLyrics"],
              keywords: ["floating", "title only", "hide lyrics", "song title", "title card", "off"]),
        .init(.typography, "Shown with the lyrics", "Show the song title card", .toggle, keys: ["custom.floating.titleCard"],
              keywords: ["floating", "song title", "title card", "separate", "window", "now playing"]),
        .init(.typography, "Shown with the lyrics", "Show the album cover", .toggle, keys: ["custom.openingTitleCover"],
              keywords: ["opening title", "artwork", "cover"]),
        .init(.typography, "Shown with the lyrics", "Use my own title colours", .toggle, keys: ["custom.openingTitleCustomColours"],
              keywords: ["title colour", "title color", "song title", "title card", "glow", "white"]),
        .init(.typography, "Shown with the lyrics", "Title, artist and album colours", .choice,
              keys: ["custom.openingTitleTitleColour", "custom.openingTitleArtistColour", "custom.openingTitleAlbumColour"],
              keywords: ["title colour", "artist colour", "album colour", "title card", "glow"]),
        .init(.typography, "Shown with the lyrics", "Show credits", .toggle, keys: ["custom.creditsLayer"],
              keywords: ["credits", "produced by", "writers"]),
        .init(.typography, "Shown with the lyrics", "Set backing vocals apart", .toggle, keys: ["custom.backingVocalsLayer"],
              keywords: ["backing vocals", "brackets", "harmony"]),
    ]

    private static let animation: [SettingsCatalogueEntry] = {
        let mix: [SettingsCatalogueEntry] = WordArrival.mixChoices.map { arrival in
            SettingsCatalogueEntry(.animation, "Word entrances", arrival.title, .toggle, keys: ["custom.wordEntranceMix"],
                                   keywords: ["mixed entrances", "custom mix", "mix", "entrance", "animation"], name: true)
        }
        let entrances: [SettingsCatalogueEntry] = [
            .init(.animation, "Speed", "Layout speed", .slider, keys: [Settings.layoutSpeedsKey],
                  keywords: ["animation speed", "faster", "slower", "slow", "fast", "tempo", "motion"]),
            .init(.animation, "Word entrances", "Entrance", .choice, keys: ["custom.wordArrivalByStyle"],
                  keywords: ["word arrival", "animation", "mixed entrances", "custom mix", "mix", "fade", "pop"]),
            .init(.animation, "Word entrances", "Entrance speed", .slider, keys: [Settings.entranceSpeedsKey],
                  keywords: ["animation speed", "faster", "slower", "slow", "fast", "word speed", "motion"]),
            .init(.animation, "Word entrances", "Reveal sung words", .toggle, keys: ["custom.wordRevealByStyle"],
                  keywords: ["word by word", "animation", "reveal"]),
        ]
        let rest: [SettingsCatalogueEntry] = [
            .init(.animation, "Word entrances", "Faint next-word preview", .toggle, keys: ["custom.nextWordPreviewByStyle"],
                  keywords: ["preview", "upcoming word", "ghost"]),
            .init(.animation, "Word entrances", "Preview lead", .slider, keys: ["custom.nextWordPreviewLead"],
                  keywords: ["preview", "seconds", "before the next word"]),
            .init(.animation, "Instrumental breaks", "Show typing dots during instrumental breaks", .toggle,
                  keys: ["custom.showInterludes"], keywords: ["interlude", "dots", "instrumental"]),
            .init(.animation, "Text messages", "Picture cards", .toggle, keys: [MessageCard.settingKey],
                  keywords: ["card", "picture", "map", "maps", "place", "rain", "moon", "call", "link preview"]),
            .init(.animation, "Word symbols and actions", "Show symbols beside listed words", .toggle,
                  keys: ["custom.wordSymbols.enabled"], keywords: ["emoji", "symbol", "icon", "word symbols"]),
            .init(.animation, "Word symbols and actions", "Animate listed action words", .toggle,
                  keys: ["custom.actionWords.enabled"], keywords: ["action", "animation", "spin", "motion"]),
            .init(.animation, "Word symbols and actions", "Action word strength", .choice,
                  keys: ["custom.actionWords.strength"], keywords: ["action", "strength", "subtle", "wild", "intensity"]),
            .init(.animation, "Word symbols and actions", "Word symbol list", .textField,
                  keys: ["custom.wordSymbols.words"], keywords: ["emoji", "symbol", "icon", "word list"]),
            .init(.animation, "Word symbols and actions", "Action word list", .textField,
                  keys: ["custom.actionWords.words"], keywords: ["action", "animation", "spin", "word list"]),
        ]
        return entrances + mix + rest
    }()

    private static let covers: [SettingsCatalogueEntry] = [
        .init(.covers, "Animated covers", "Use animated covers", .toggle, keys: ["useMotionArtwork"],
              keywords: ["motion artwork", "album art", "apple music"]),
        .init(.covers, "Picture", "Placement", .choice, keys: ["motionPlacement"],
              keywords: ["framing", "fill", "fit"]),
        .init(.covers, "Framing", "Softening", .slider, keys: ["motionBlur"],
              keywords: ["blur", "soften"]),
        .init(.covers, "Framing", "Exclude this album", .toggle, keys: ["motionExclusions"],
              keywords: ["exclude", "skip", "album"]),
        .init(.covers, "Framing", "Allow", .action, keys: ["motionExclusions"],
              keywords: ["excluded albums", "include again"]),
    ]

    // MARK: Words

    private static let timing: [SettingsCatalogueEntry] = {
        let sourceRows: [SettingsCatalogueEntry] = LyricSourceID.allCases.map { source in
            SettingsCatalogueEntry(.lyrics, "Sources", source.title, .toggle, keys: ["custom.lyricSources"],
                                   keywords: ["lyric source", "service", "provider"], name: true)
        }
        let thisSong: [SettingsCatalogueEntry] = [
            .init(.lyrics, "Lyric timing", "Lyric timing", .action, keys: ["custom.songOffsets"],
                  keywords: ["earlier", "later", "nudge", "reset song offset"]),
            // `LyricTapSyncController.menuTitle`, main-actor isolated; the tests
            // check the two agree.
            .init(.lyrics, "Lyric timing", "Tap to sync lyrics…", .action, keys: ["custom.songOffsets"],
                  keywords: ["tap to sync", "timing", "keys"]),
            .init(.lyrics, "Lyric timing", "Undo tap to sync", .action, keys: ["custom.songOffsets"],
                  keywords: ["tap to sync", "undo"]),
            .init(.lyrics, "Lyric timing", "Song offset", .slider, keys: ["custom.songOffsets"],
                  keywords: ["timing", "offset", "earlier", "later", "this song"]),
            .init(.lyrics, "Lyrics", "Back to automatic", .action,
                  keywords: ["saved choice", "pinned", "automatic selection"]),
            .init(.lyrics, "Find lyrics", "Song title", .textField, keywords: ["search", "title"]),
            .init(.lyrics, "Find lyrics", "Artist", .textField, keywords: ["search"]),
            .init(.lyrics, "Find lyrics", "Search", .action, keywords: ["find lyrics", "every source"]),
            .init(.lyrics, "Find lyrics", "Use playing song", .action, keywords: ["find lyrics", "fill"]),
            .init(.lyrics, "Find lyrics", "Import LRC or TTML…", .action, keywords: ["file", "own lyrics", "import"]),
            .init(.lyrics, "Find lyrics", "Use for this song", .action,
                  keywords: ["candidate", "match", "close matches", "choose lyrics"]),
            .init(.lyrics, "Sources", "When none are found", .choice, keys: ["noLyrics"],
                  keywords: ["no lyrics", "missing lyrics", "notice"]),
            .init(.lyrics, "Sources", "Choose by", .choice, keys: ["custom.lyricMatchMode"],
                  keywords: ["match mode", "smart", "priority", "selection"]),
            .init(.lyrics, "Sources", "Restore recommended order", .action,
                  keys: ["custom.lyricSourceOrder", "custom.lyricMatchMode"],
                  keywords: ["source order", "reset", "defaults"]),
        ]
        let rest: [SettingsCatalogueEntry] = [
            .init(.lyrics, "Sources", "Priority order", .action, keys: ["custom.lyricSourceOrder"],
                  keywords: ["raise", "lower", "move up", "move down", "source order"]),
            .init(.lyrics, "Sources", "Search under other names", .toggle, keys: ["custom.artistAliases"],
                  keywords: ["artist aliases", "musicbrainz", "japanese", "other names"]),
            .init(.lyrics, "Advanced timing", "Global offset", .slider, keys: ["custom.lyricOffset"],
                  keywords: ["every song", "timing", "offset", "earlier", "later"]),
            .init(.lyrics, "Advanced timing", "Treat long pauses as instrumental", .toggle, keys: ["custom.repairQQGaps"],
                  keywords: ["qq music", "gaps", "instrumental", "pauses"]),
        ]
        return thisSong + sourceRows + rest
    }()

    private static let readings: [SettingsCatalogueEntry] = [
        .init(.readings, "Romanisation", "Display", .choice, keys: ["custom.romanizationDisplay"],
              keywords: ["romanization", "readings", "below", "above", "furigana"]),
        .init(.readings, "Romanisation", "Language", .choice, keys: ["custom.romanizationLanguage"],
              keywords: ["romanization", "japanese", "korean", "chinese", "cantonese", "mandarin"]),
        .init(.readings, "Romanisation", "Keep tone marks and accents", .toggle, keys: ["custom.romanizationTones"],
              keywords: ["pinyin", "tones", "accents"]),
        .init(.readings, "Romanisation", "Prefer saved readings", .toggle, keys: ["custom.romanizationSaved"],
              keywords: ["saved readings", "source readings"]),
        .init(.readings, "Romanisation", "Import Readings from LRC…", .action,
              keywords: ["readings", "file", "pronunciation"]),
        .init(.readings, "Translation", "Show translations", .toggle, keys: ["custom.showTranslations"],
              keywords: ["translation", "bilingual"]),
        .init(.readings, "Translation", "Translation sits", .choice, keys: ["custom.translationPlacement"],
              keywords: ["translation", "position", "place", "above", "below", "top", "bottom"]),
        .init(.readings, "Translation", MachineTranslationCopy.toggle, .toggle, keys: ["custom.machineTranslation"],
              keywords: ["machine translation", "apple translation", "translate"]),
        .init(.readings, "Translation", "Translate into", .choice, keys: ["custom.machineTranslationTarget"],
              keywords: ["target language", "translation", "system language"]),
        .init(.readings, "Translation", "Download Languages…", .action,
              keywords: ["translation", "languages"]),
        .init(.readings, "Translation", "Try Again", .action,
              keywords: ["translation", "retry", "failed"]),
    ]

    // MARK: App

    /// "Follow VLC, Swinsian and VOX", as Music players names them all.
    private static var localPlayersTitle: String {
        let names = PlayerKind.localPlayers.map(\.displayName)
        guard names.count > 1, let last = names.last else { return "Follow " + (names.first ?? "") }
        let head = names.dropLast().joined(separator: ", ")
        return "Follow " + head + " and " + last
    }

    private static let general: [SettingsCatalogueEntry] = {
        // One row per shortcut (`GlobalHotkeys.shortcuts`, main-actor
        // isolated; the tests check the two agree).
        let shortcuts: [SettingsCatalogueEntry] = GlobalHotkeys.Action.allCases.map { action in
            SettingsCatalogueEntry(.general, "Shortcuts", action.title, .toggle,
                                   keys: ["custom.globalShortcutsOff", "custom.globalShortcutsOn"],
                                   keywords: ["shortcut", "hotkey", "keyboard"])
        }
        let players: [SettingsCatalogueEntry] = [
            .init(.general, "Music players", "Player", .choice, keys: ["custom.player"],
                  keywords: ["automatic", "spotify", "apple music", "music app", "follow"]),
            .init(.general, "Music players", "Follow web players in browsers", .toggle, keys: ["custom.player.webPlayers"],
                  keywords: ["browser", "youtube music", "soundcloud", "amazon music", "safari", "chrome", "web"]),
            .init(.general, "Music players", MusicPlayersSection.systemTitle, .toggle, keys: ["custom.player.systemNowPlaying"],
                  keywords: ["airplay", "iphone", "ipad", "now playing", "control center", "other apps", "sing"]),
            .init(.general, "Music players", localPlayersTitle, .toggle, keys: ["custom.player.localPlayers"],
                  keywords: ["local players", "local files", "vlc", "swinsian", "vox"]),
            .init(.general, "Music players", "Allow Access…", .action,
                  keywords: ["automation", "permission", "access"]),
            .init(.general, "Music players", "Open Privacy Settings", .action,
                  keywords: ["automation", "permission", "privacy & security"]),
            .init(.general, "Music players", "Look ahead in the queue", .toggle, keys: ["custom.player.lookAhead"],
                  keywords: ["up next", "prefetch", "preload", "next song", "queue"]),
        ]
        let onScreen: [SettingsCatalogueEntry] = [
            .init(.general, "On screen", "Hide lyrics", .toggle, keys: ["custom.lyricsHidden"],
                  keywords: ["show lyrics", "hidden"]),
            .init(.general, "On screen", "Wallpaper only", .toggle, keys: WallpaperOnly.Keys.all,
                  keywords: ["just the wallpaper", "no lyrics", "live wallpaper", "low power", "colours", "frame rate"]),
            .init(.general, "On screen", "Karaoke", .toggle, keys: ["custom.karaoke"],
                  keywords: ["karaoke", "sing along", "sing-along", "wipe", "countdown", "noraebang", "ktv"]),
            .init(.general, "On screen", KaraokeGuideCopy.reopen, .action,
                  keywords: ["karaoke", "sing", "vocals", "airplay", "iphone", "how to", "instrumental"]),
            // Pause lasts this session only: nothing is stored
            // (`custom.wallpaperPaused` is only ever removed, at launch).
            .init(.general, "On screen", "Pause wallpaper", .toggle, store: "LunalyrExtras.wallpaperPaused (this session only, not stored)",
                  keywords: ["freeze", "resume", "pause"]),
            .init(.general, "On screen", "Show the current line in the menu bar", .toggle, keys: ["custom.menuBarLyric"],
                  keywords: ["menu bar lyric", "status bar"]),
            .init(.general, "On screen", "Hide lyrics while a display is mirrored", .toggle,
                  keys: ["custom.hideLyricsWhileMirroring"], keywords: ["mirroring", "presenting", "projector", "tv"]),
            .init(.general, "On screen", LunalyrExtras.Titles.showLyricsAnyway, .action,
                  keywords: ["mirroring", "show anyway"]),
            .init(.general, "On screen", "Longest line", .slider, keys: ["custom.menuBarLyricLength"],
                  keywords: ["menu bar", "characters", "length"]),
            .init(.general, "On screen", "Show player on hover", .toggle, keys: ["custom.showControlsOnHover"],
                  keywords: ["desktop player", "controls", "hover", "pointer", "desktop"]),
            .init(.general, "On screen", DesktopInteractionRows.playerStyleTitle, .choice, keys: ["custom.playerStyle"],
                  keywords: ["desktop player", "desktop card", "book", "standard", "framed", "automatic", "cover", "hover", "look"]),
            .init(.general, "On screen", DesktopInteractionRows.hideMenuBarTitle, .toggle,
                  keys: ["custom.menuBarHiddenOnBareDesktop"],
                  keywords: ["menu bar", "menubar", "auto-hide", "autohide", "cover", "bare desktop", "full screen", "top edge"]),
            .init(.general, "On screen", DesktopInteractionRows.edgeLightTitle, .toggle, keys: ["custom.edgeLight"],
                  keywords: ["edge", "border", "glow", "ambient", "light", "over windows", "colours", "colors"]),
            .init(.general, "Shortcuts", "Use global shortcuts", .toggle, keys: ["custom.globalShortcuts"],
                  keywords: ["hotkeys", "keyboard"]),
            .init(.general, "Shortcuts", "Keys", .choice, keys: ["custom.globalShortcutModifiers"],
                  keywords: ["modifiers", "control option command", "control shift command", "shortcut"]),
        ]
        let app: [SettingsCatalogueEntry] = [
            .init(.general, "App", "Launch at login", .toggle, store: "Settings.launchAtLogin",
                  keywords: ["startup", "login items", "open at login"]),
            .init(.general, "App", "Check for updates automatically", .toggle, store: "AppUpdates.automaticallyChecks",
                  keywords: ["updates", "daily", "automatic"]),
            .init(.general, "App", "Window style", .choice, keys: ["custom.settingsStyle"],
                  keywords: ["calm", "bold", "standard", "look", "theme", "appearance", "style", "windows"]),
            .init(.general, "App", "Check for Updates…", .action,
                  keywords: ["updates", "update", "version"]),
            .init(.general, "App", "Lunalyr Guide…", .action,
                  keywords: ["guide", "help", "manual", "how to", "faq", "troubleshooting", "documentation"]),
            .init(.general, "App", "Show Welcome Again…", .action,
                  keywords: ["welcome", "onboarding", "setup"]),
            .init(.general, "App", "About Lunalyr…", .action,
                  keywords: ["about", "version", "credits"]),
            .init(.general, "App", "Project & Downloads", .action,
                  keywords: ["website", "github", "download", "about"]),
            .init(.general, "App", "View Bundled Licences", .action,
                  keywords: ["licenses", "credits", "open source", "about"]),
        ]
        return players + onScreen + shortcuts + app
    }()

    private static let share: [SettingsCatalogueEntry] = [
        .init(.share, "Discord", "Show what I'm listening to on Discord", .toggle, keys: ["custom.discordPresence"],
              keywords: ["rich presence", "status"]),
        .init(.share, "Discord", "Status shows", .choice, keys: ["custom.discordStatusText", "custom.discordLyric"],
              keywords: ["discord status", "song", "artist", "lyric", "show the current lyric", "line"]),
        .init(.share, "Discord", "Show the album cover", .toggle, keys: ["custom.discordCover"],
              keywords: ["discord", "artwork"]),
        .init(.share, "Discord", "Show the progress bar", .toggle, keys: ["custom.discordProgress"],
              keywords: ["discord", "time"]),
        .init(.share, "Discord", "Show a Play this song button", .toggle, keys: ["custom.discordSongButton"],
              keywords: ["discord", "song.link"]),
        .init(.share, "Discord", "Show a Get Lunalyr button", .toggle, keys: ["custom.discordButton"],
              keywords: ["discord", "download"]),
        .init(.share, "Discord", "Keep showing while paused", .toggle, keys: ["custom.discordPaused"],
              keywords: ["discord", "pause"]),
        .init(.share, "Discord", "Lyric lead", .slider, keys: ["custom.discordLyricLead"],
              keywords: ["discord", "earlier", "ahead"]),
        .init(.share, "Listen along", "Let friends listen along", .toggle, keys: ["custom.listenSharing"],
              keywords: ["listen along", "share", "friends", "relay"]),
        .init(.share, "Listen along", "Copy link", .action,
              keywords: ["listen along", "share link"]),
        .init(.share, "Listen along", "Share lyrics with listeners", .toggle, keys: ["custom.listenSharesLyrics"],
              keywords: ["listen along", "lyrics"]),
        .init(.share, "Listen along", "Show a Join button on Discord", .toggle, keys: ["custom.discordJoinParty"],
              keywords: ["listen along", "join"]),
        .init(.share, "Listen along", "Relay", .textField, keys: ["custom.listenRelayURL"],
              keywords: ["listen along", "listen-along relay", "relay", "url", "cloudflare worker", "server"]),
        .init(.share, "Listen along", "Set Up Relay…", .action,
              keywords: ["listen along", "relay", "cloudflare", "server", "friends", "update relay"]),
        .init(.share, "Lyric card", "Card layout", .choice, keys: ["custom.lyricCardComposition"],
              keywords: ["lyric card", "follow wallpaper", "layout"]),
        .init(.share, "Lyric card", "Open Lyric Card…", .action,
              keywords: ["lyric card", "gif", "mp4", "png", "share", "copy"]),
    ]

    private static let performance: [SettingsCatalogueEntry] = [
        .init(.performance, "Power", "Frame rate", .choice, keys: ["custom.animationRate"],
              keywords: ["fps", "animation rate", "smooth", "rendering"]),
        .init(.performance, "Power", "On battery", .choice, keys: ["onBattery"],
              keywords: ["power", "battery", "light effects"]),
        // Also found as "Low power visuals", the switch it replaced (C3).
        .init(.performance, "Power", "Follow macOS Low Power Mode", .toggle, keys: ["respectLowPower"],
              keywords: ["battery", "energy", "low power", "low power visuals", "30 fps"]),
        .init(.performance, "Power", "Pause fully covered wallpapers", .toggle,
              keys: ["custom.pauseWhenCovered"], keywords: ["covered", "windows", "full screen", "occluded"]),
        .init(.performance, "Troubleshooting", "Open Privacy Settings…", .action,
              keywords: ["audio", "permission", "system audio recording"]),
        .init(.performance, "Troubleshooting", "Copy Audio Diagnostics", .action,
              keywords: ["audio setup", "bug report", "diagnostics"]),
        .init(.performance, "Troubleshooting", "Reconnect", .action,
              keywords: ["system audio", "needs attention"]),
        .init(.performance, "Troubleshooting", "Try Compatibility Capture", .action,
              keywords: ["system audio", "screen recording", "needs attention"]),
    ]
}
