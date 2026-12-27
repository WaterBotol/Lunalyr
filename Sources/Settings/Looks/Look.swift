import Foundation

/// The settings a Look stores, read and written through the same stores the
/// Settings window uses.
///
/// A Look covers exactly these preferences, and nothing else:
///
/// | Field | Store | UserDefaults key |
/// |---|---|---|
/// | `wallpaper` | `Settings.backgroundMode` | `backgroundMode` |
/// | `layout` | `Settings.lyricComposition` (nil = Custom Mix) | `lyricComposition` |
/// | `mix` | `Settings.lyricMix`, only when `layout` is nil | `custom.lyricMix` |
/// | `typeface` | `Settings.fontChoice`, via `selectFontChoice(_:)` / `applyGoogleFont(family:)` | `fontChoice` |
/// | `fontFamily` | `Settings.googleFontFamily` when `typeface == .google`; `Settings.installedFontFamily` when `.installed` | `googleFontFamily`, `custom.installedFontFamily` |
/// | `entrance` | `Settings.wordArrivalByStyle[layout key]` -- the entry `arrival(in:)` reads for the Look's layout (`"automatic"` for Custom Mix) | `custom.wordArrivalByStyle` |
/// | `entranceMix` | `Settings.wordEntranceMix`, only when `entrance == .mix` | `custom.wordEntranceMix` |
/// | `highlight` | `LyricHighlightOptions.mode` (the colour treatment) | `custom.lyricHighlightMode` |
/// | `highlightCustomHex` | `LyricHighlightOptions.customHex`, only when `highlight == .custom` | `custom.lyricHighlightCustom` |
///
/// Deliberately left out:
/// - Lyric size (`lyricScale`) and colour strength (`vividness`,
///   `scrimStrength`, `LyricColourOptions.strength`): they are readability
///   and per-display choices, so picking a Look never makes text smaller or
///   fainter than the user set it.
/// - The text colour mode (`LyricColourOptions.mode`): the designer's
///   "Colour" column names highlight treatments ("Album accent",
///   "Complement lyrics" are `LyricHighlightMode` titles), and the text
///   colour stays the user's.
/// - Pinned shader / pattern / visualiser styles, the imported wallpaper
///   file, effect speed, editorial typography: the Look's wallpaper type is
///   chosen, and within it the track (or the user's pin) still picks.
///
/// Every key above belongs to a monitor's look (`MonitorLookKeys`): a Look
/// changes the monitor and style Settings is editing (the wallpaper type
/// that monitor's wallpaper), and each style remembers which Look it last
/// took (`LookStore.Keys.current`).
struct LookValues: Equatable, Hashable {
    var wallpaper: Settings.BackgroundMode
    /// nil is Custom Mix, or `mix`.
    var layout: LyricComposition?
    /// Layouts taking turns within a song (`Settings.lyricMix`), with no one `layout`.
    var mix: String?
    var typeface: Settings.FontChoice
    /// The family, when `typeface` is `.google` or `.installed`.
    var fontFamily: String?
    /// The entrance for the Look's layout. nil only in a user Look saved
    /// while Custom Mix had no entrance of its own (each layout used
    /// its own pick); applying it clears that entry again.
    var entrance: WordArrival?
    /// The custom mix's entrances (raw values), when `entrance` is `.mix`.
    var entranceMix: [String]?
    var highlight: LyricHighlightMode
    /// `#RRGGBB`, when `highlight` is `.custom`.
    var highlightCustomHex: String?

    init(wallpaper: Settings.BackgroundMode, layout: LyricComposition?, mix: String? = nil, typeface: Settings.FontChoice,
         fontFamily: String? = nil, entrance: WordArrival?, entranceMix: [String]? = nil,
         highlight: LyricHighlightMode, highlightCustomHex: String? = nil) {
        self.wallpaper = wallpaper
        self.layout = layout
        self.mix = layout == nil ? mix : nil
        self.typeface = typeface
        self.fontFamily = typeface.takesFamily ? fontFamily : nil
        self.entrance = entrance
        self.entranceMix = entrance == .mix ? entranceMix : nil
        self.highlight = highlight
        self.highlightCustomHex = highlight == .custom ? highlightCustomHex?.uppercased() : nil
    }

    /// The `wordArrivalByStyle` entry the entrance lives in -- the one
    /// `Settings.arrival(in:)` reads once `layout` is chosen.
    var entranceKey: String { layout?.rawValue ?? "automatic" }

    /// The typeface as a short name: "SF Pro Display", "Avenir Next".
    var typefaceName: String { Self.typefaceName(typeface, family: fontFamily) }

    static func typefaceName(_ choice: Settings.FontChoice, family: String?) -> String {
        switch choice {
        case .manrope: return "Manrope"
        case .appleMusic: return "SF Pro Display"
        case .auto: return "Custom Mix"
        case .sans: return "Avenir Next"
        case .serif: return "Charter"
        case .slab: return "Rockwell"
        case .soft: return "SF Rounded"
        case .google, .installed:
            let name = family?.trimmingCharacters(in: .whitespaces) ?? ""
            return name.isEmpty ? "Custom font" : name
        }
    }

    var layoutTitle: String { layout?.title ?? LyricMix.title(mix) ?? "Custom Mix" }

    /// "Visualisers · Spoken · Avenir Next". Repeats collapse, so
    /// Custom Mix for both wallpaper and layout reads once.
    var summary: String {
        var parts: [String] = []
        for part in [wallpaper.title, layoutTitle, typefaceName] where parts.last != part {
            parts.append(part)
        }
        return parts.joined(separator: " · ")
    }
}

/// A named bundle of `LookValues`, chosen together.
struct Look: Identifiable, Equatable, Hashable {
    let id: String
    var name: String
    let isBuiltIn: Bool
    var values: LookValues

    var summary: String { mixDetail ?? values.summary }
    /// A ready-made mix of layouts. It changes the layouts and nothing else: the wallpaper, the typeface and
    /// the colours stay what they were.
    var isMix: Bool { isBuiltIn && values.mix != nil }
    private var mixDetail: String? {
        guard isMix else { return nil }
        return LyricMix.named(values.mix)?.detail ?? "A mix chosen for each song, by its genre."
    }
    // For drawing a picture of the Look.
    var wallpaper: Settings.BackgroundMode { values.wallpaper }
    var layout: LyricComposition? { values.layout }
    var typeface: Settings.FontChoice { values.typeface }
    var entrance: WordArrival? { values.entrance }
    /// The palette treatment: where highlight tiles take their colour.
    var palette: LyricHighlightMode { values.highlight }
}

// MARK: - Built-ins

extension Look {
    /// The designer's six, in order. Typefaces that are not built-in
    /// choices take the nearest one: Futura → Manrope (geometric sans),
    /// New York → Charter (Serif). SF Pro Display is the Apple Music
    /// choice; Avenir Next is Sans.
    static let builtIns: [Look] = earlier + single + ready

    /// The ones Look › Ready-made offers: layouts that take turns within a song (the owner, 27 Dec 2026:
    /// "replace the ready made looks with those mix layouts"). First whichever suits the song. The welcome
    /// offers the first four.
    static let ready: [Look] = [mixed(LyricMix.automatic, "Matched to the song")] + LyricMix.all.map { mixed($0.id, $0.name) }
    private static func mixed(_ mix: String, _ name: String) -> Look {
        Look(id: "builtin.mix." + mix, name: name, isBuiltIn: true,
             values: LookValues(wallpaper: .auto, layout: nil, mix: mix, typeface: .appleMusic, entrance: .automatic, highlight: .album))
    }

    /// The ones it offered before that, each round one layout: kept for whoever uses one.
    static let single: [Look] = [
        made("rolling", "Rolling", .shader, .hinge, .manrope, .automatic, .complement),
        made("crossword", "Crossword", .shader, .crossword, .appleMusic, .automatic, .album),
        made("loud", "Loud", .visualizer, .spoken, .sans, .elastic, .album),
        // (On plain colour, where a shadow is seen best.)
        made("shadowPlay", "Shadow play", .colourOnly, .shadow, .appleMusic, .automatic, .album),
        made("tower", "Tower", .visualizer, .heavy, .appleMusic, .automatic, .album),
        made("coverCut", "Cover cut", .colourOnly, .cutout, .manrope, .automatic, .album),
        made("carousel", "Carousel", .shader, .carousel, .appleMusic, .automatic, .album),
        made("novel", "Novel", .visualizer, .book, .appleMusic, .automatic, .album),
    ]
    private static func made(_ id: String, _ name: String, _ wallpaper: Settings.BackgroundMode, _ layout: LyricComposition,
                             _ typeface: Settings.FontChoice, _ entrance: WordArrival, _ highlight: LyricHighlightMode) -> Look {
        Look(id: "builtin." + id, name: name, isBuiltIn: true,
             values: LookValues(wallpaper: wallpaper, layout: layout, typeface: typeface, entrance: entrance, highlight: highlight))
    }

    /// The six there were before, kept for whoever uses one (Advanced lists
    /// them all).
    static let earlier: [Look] = [
        Look(id: "builtin.matched", name: "Matched", isBuiltIn: true,
             values: LookValues(wallpaper: .auto, layout: nil, typeface: .appleMusic,
                                entrance: .automatic, highlight: .album)),
        Look(id: "builtin.quiet", name: "Quiet", isBuiltIn: true,
             values: LookValues(wallpaper: .desktop, layout: .spoken, typeface: .appleMusic,
                                entrance: .fade, highlight: .complement)),
        Look(id: "builtin.nightDrive", name: "Night drive", isBuiltIn: true,
             values: LookValues(wallpaper: .visualizer, layout: .spoken, typeface: .sans,
                                entrance: .glide, highlight: .album)),
        // Match the style: Hinge lists only the entrances it shows on sung
        // words, and Pop wasn't one of them (27 Nov 2026).
        Look(id: "builtin.poster", name: "Poster", isBuiltIn: true,
             values: LookValues(wallpaper: .colourOnly, layout: .hinge, typeface: .manrope,
                                entrance: .automatic, highlight: .complement)),
        Look(id: "builtin.starChart", name: "Star chart", isBuiltIn: true,
             values: LookValues(wallpaper: .pattern, layout: .scattered, typeface: .serif,
                                entrance: .lift, highlight: .complement)),
        Look(id: "builtin.collage", name: "Collage", isBuiltIn: true,
             values: LookValues(wallpaper: .shader, layout: .cutout, typeface: .manrope,
                                entrance: .cutoutHighlight, highlight: .album)),
    ]
}

// MARK: - Storage

/// A user Look as kept under `custom.looks.saved`: raw values, so an option
/// a later version drops loses only that Look, never the list.
struct StoredLook: Codable, Equatable {
    var id: String
    var name: String
    var wallpaper: String
    var layout: String?
    var mix: String?
    var typeface: String
    var fontFamily: String?
    var entrance: String?
    var entranceMix: [String]?
    var highlight: String
    var highlightCustomHex: String?

    init(_ look: Look) {
        id = look.id
        name = look.name
        wallpaper = look.values.wallpaper.rawValue
        layout = look.values.layout?.rawValue
        mix = look.values.mix
        typeface = look.values.typeface.rawValue
        fontFamily = look.values.fontFamily
        entrance = look.values.entrance?.rawValue
        entranceMix = look.values.entranceMix
        highlight = look.values.highlight.rawValue
        highlightCustomHex = look.values.highlightCustomHex
    }

    /// nil when the stored wallpaper, typeface, layout or highlight is no
    /// longer a real one. The entrance never drops the Look: a retired one
    /// comes back as its replacement (`WordArrival.saved`), and one this
    /// version doesn't know as Match the style.
    var look: Look? {
        guard let wallpaper = Settings.BackgroundMode(rawValue: wallpaper),
              let typeface = Settings.FontChoice(rawValue: typeface),
              let highlight = LyricHighlightMode(rawValue: highlight) else { return nil }
        var chosenLayout: LyricComposition?
        if let layout {
            guard let parsed = LyricComposition.saved(layout) else { return nil }
            chosenLayout = parsed
        }
        let chosenEntrance = entrance.map { WordArrival.saved($0) ?? .automatic }
        // (A mix this version does not know plays as Custom Mix.)
        let values = LookValues(wallpaper: wallpaper, layout: chosenLayout, mix: LyricMix.title(mix) == nil ? nil : mix, typeface: typeface,
                                fontFamily: fontFamily, entrance: chosenEntrance,
                                entranceMix: entranceMix.map { WordArrival.savedMix($0) },
                                highlight: highlight, highlightCustomHex: highlightCustomHex)
        return Look(id: id, name: name, isBuiltIn: false, values: values)
    }
}
