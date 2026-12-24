import Foundation

/// Which word entrances a layout actually shows, for the Animation page.
///
/// The stage layouts move word-timed lyrics their own way
/// (`StageLyricView`). Mosaic, Portal, Hinge, Carousel and Road show every
/// chosen entrance where they have put the word (`StageReveal`); Torque and
/// Fable every one except Soft focus (their own default). Every stage layout
/// still draws Cutout · Highlight's tiles. Lyrics timed only by the line
/// enter as a whole with any entrance, in every layout. In Torque and Fable
/// an entrance the layout ignores is marked.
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
        case .hinge, .portal, .mosaic, .carousel, .road: return true
        case .torque, .fable: return arrival != .fade
        // Book prints its words on the page and moves only its highlighter:
        // no entrance is left out, none is drawn.
        case .scattered, .echo, .spoken, .cutout, .textMessages, .book:
            return true
        }
    }

    /// The entrances the menu lists for `layout` (nil for Custom Mix): every
    /// one, the few a layout ignores marked (`menuTitle`).
    static func menuChoices(in layout: LyricComposition?, selected: WordArrival) -> [WordArrival] { WordArrival.allCases }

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
