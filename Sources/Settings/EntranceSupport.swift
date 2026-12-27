import Foundation

/// Which word entrances a layout actually shows, for the Animation page.
///
/// The stage layouts move word-timed lyrics their own way
/// (`StageLyricView`). Hinge and Carousel show every chosen entrance where
/// they have put the word (`StageReveal`); Torque every one except Soft focus
/// (its own default); Road and the layouts of moving type (`PosterLayout`) none. Every stage layout still draws Cutout ·
/// Highlight's tiles. Lyrics timed only by the line enter as a whole with any
/// entrance, in every layout. In Torque the entrance it ignores is marked;
/// Road, which ignores all but three, lists only those three (and whatever is
/// chosen already, marked).
enum EntranceSupport {
    /// Whether `layout` shows `arrival` on lyrics timed word by word.
    static func appliesToSungWords(_ arrival: WordArrival, in layout: LyricComposition) -> Bool {
        switch arrival {
        // Match the style is the layout's own; a custom mix is judged by
        // its parts; every layout tiles the sung words.
        case .automatic, .mix, .cutoutHighlight: return true
        default: break
        }
        switch layout {
        case .road, .swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow, .bothWays, .shear, .pour, .spill, .register, .slant, .typeset, .elbowRoom, .freshPaint, .everyLine, .dynamic: return false
        case .hinge, .carousel: return true
        case .torque: return arrival != .fade
        // Book prints its words on the page and moves only its highlighter:
        // no entrance is left out, none is drawn.
        case .scattered, .spoken, .cutout, .textMessages, .book:
            return true
        }
    }

    /// Whether `layout` moves every sung word its own way, so its menu
    /// leaves out the entrances that would play only on lines timed by the
    /// line (all but three; until 27 Nov 2026 they were listed and marked).
    static func hidesWholeLineEntrances(_ layout: LyricComposition) -> Bool {
        switch layout {
        case .road, .swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow, .bothWays, .shear, .pour, .spill, .register, .slant, .typeset, .elbowRoom, .freshPaint, .everyLine, .dynamic: return true
        default: return false
        }
    }

    /// Whether `layout` plays the entrance chosen for it on words as they are sung, so that how fast it plays is worth setting.
    /// (Book moves only its highlighter.)
    static func playsEntrances(_ layout: LyricComposition) -> Bool { layout != .book && !hidesWholeLineEntrances(layout) }

    /// The entrances the menu lists for `layout` (nil for Custom Mix, which
    /// lists every one). A hidden entrance that is already chosen stays
    /// listed, marked, so the menu always shows the choice in use; the
    /// stored choice is never changed.
    static func menuChoices(in layout: LyricComposition?, selected: WordArrival) -> [WordArrival] {
        guard let layout, hidesWholeLineEntrances(layout) else { return WordArrival.allCases }
        return WordArrival.allCases.filter { $0 == selected || appliesToSungWords($0, in: layout) }
    }

    /// `choices` under a heading each: what the style or a mix picks, the
    /// smooth ones, those with an idea of their own, and the tile.
    static func groups(_ choices: [WordArrival]) -> [(title: String, choices: [WordArrival])] {
        [("Automatic", [.automatic, .mix]), ("Smooth", WordArrival.smooth), ("Lively", WordArrival.lively), ("Tile", [.cutoutHighlight])]
            .map { ($0.0, $0.1.filter(choices.contains)) }.filter { !$0.1.isEmpty }
    }

    /// The entrance as the menu lists it. `layout` is nil for Match the
    /// music, which marks nothing: its own picks show every entrance.
    static func menuTitle(_ arrival: WordArrival, in layout: LyricComposition?) -> String {
        guard let layout, !appliesToSungWords(arrival, in: layout) else { return arrival.title }
        return "\(arrival.title) (whole lines only)"
    }

    /// The entrances in `mix` that `layout` leaves out for word-timed lyrics.
    static func ignored(in mix: [WordArrival], layout: LyricComposition) -> [WordArrival] {
        mix.filter { !appliesToSungWords($0, in: layout) }
    }

    /// Under the entrance menu: why the chosen entrance, or part of the
    /// custom mix, doesn't show on word-timed lyrics in this layout.
    static func note(selected: WordArrival, layout: LyricComposition?, mix: [WordArrival]) -> String? {
        guard let layout else { return nil }
        let left = selected == .mix ? ignored(in: mix, layout: layout) : ignored(in: [selected], layout: layout)
        guard !left.isEmpty else { return nil }
        let names = list(left.map(\.title))
        let verb = left.count == 1 ? "plays" : "play"
        return "\(layout.title) moves each sung word its own way, so \(names) \(verb) only on lyrics timed by the line."
    }

    /// "A", "A and B", "A, B and C".
    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}
