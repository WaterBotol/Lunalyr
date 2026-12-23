import SwiftUI

// MARK: - The word being sung
//
// Each word of the lyric changes as it is sung (the owner, 23 Dec 2026; its
// letters first lifted off the page one by one, which they did not like). A
// line waits in a paler ink, as its reading does, and the ink of each word
// deepens as the voice crosses it, a soft edge with no letter moving on its
// own; the word as a whole comes up a very little under the voice and eases
// back. Only the word being sung is drawn this way, so the rest of the page
// stays one still picture.

enum BookVoice {
    /// How strong the ink is before a word is sung, and after.
    static let waiting = 0.52, sung = 0.94
    /// How far the word comes up (ems), and how wide the soft edge of its
    /// deepening ink is (ems).
    static let lift = 0.04, edge = 0.9
    /// How long it takes to come up, and to ease back.
    static let rise = 0.32, settle = 0.6

    /// How long the voice takes to cross a word: as long as it is sung for,
    /// a quick one not hurried past.
    static func crossing(start: Double, end: Double) -> Double { max(0.2, end - start) }

    static func moves(_ lyric: BookPage.Lyric, at time: Double) -> Bool {
        time > lyric.start && time < max(lyric.end, lyric.start + rise) + settle
    }

    /// Whether a word still waits to be sung. (A backing vocal comes in only
    /// as it is sung: it never waits.)
    static func waits(_ lyric: BookPage.Lyric, at time: Double) -> Bool { !lyric.backing && time <= lyric.start }

    /// 0...1: how far across the word the voice is.
    static func crossed(start: Double, end: Double, time: Double) -> Double {
        min(1, max(0, (time - start) / crossing(start: start, end: end)))
    }

    /// 0...1: how deep the ink is `along` the word (0 its start, 1 its end),
    /// `width` ems long.
    static func soaked(_ along: Double, width: Double, crossed: Double) -> Double {
        // (At least half the word: a long one sung quickly must not snap.)
        let soft = max(0.5, edge / max(0.2, width))
        return Easing.smoothstep((crossed * (1 + soft) - along) / soft)
    }

    /// 0...1: how far up the word is.
    static func raised(start: Double, end: Double, time: Double) -> Double {
        LivelyAction.ss5((time - start) / rise) * (1 - LivelyAction.ss5((time - max(end, start + rise)) / settle))
    }

    /// The whole word's ink at once: Reduce Motion, and a word that plays an action.
    static func deepened(start: Double, time: Double) -> Double {
        waiting + (sung - waiting) * Easing.smoothstep((time - start) / 0.25)
    }
}

/// A word of the lyric while it is being sung.
struct BookVoicedWord: View {
    let text: String
    let font: Font
    let scale: CGFloat
    /// The word's width (ems).
    let width: Double
    let start: Double
    let end: Double
    let time: Double
    /// A backing vocal's one strength; nil for the lead, whose ink deepens.
    let strength: Double?
    let rightToLeft: Bool
    let reduceMotion: Bool

    var body: some View {
        let up = reduceMotion ? 0 : CGFloat(BookVoice.lift * BookVoice.raised(start: start, end: end, time: time)) * scale
        let word = Text(text).font(font).foregroundStyle(ink)
        if #available(macOS 15.0, *) {
            word.textRenderer(BookVoiceRenderer(up: up)).fixedSize()
        } else {
            word.fixedSize().offset(y: -up)
        }
    }

    private var ink: AnyShapeStyle {
        if let strength { return AnyShapeStyle(BookSheet.ink.opacity(strength)) }
        if reduceMotion { return AnyShapeStyle(BookSheet.ink.opacity(BookVoice.deepened(start: start, time: time))) }
        let crossed = BookVoice.crossed(start: start, end: end, time: time)
        guard crossed < 1 else { return AnyShapeStyle(BookSheet.ink.opacity(BookVoice.sung)) }
        let stops = (0...12).map { step -> Gradient.Stop in
            let along = Double(step) / 12
            let deep = BookVoice.soaked(along, width: width, crossed: crossed)
            return .init(color: BookSheet.ink.opacity(BookVoice.waiting + (BookVoice.sung - BookVoice.waiting) * deep), location: along)
        }
        return AnyShapeStyle(LinearGradient(stops: stops, startPoint: rightToLeft ? .trailing : .leading,
                                            endPoint: rightToLeft ? .leading : .trailing))
    }
}

/// The word as it is, moved by less than a pixel at a time.
@available(macOS 15.0, *)
struct BookVoiceRenderer: TextRenderer {
    let up: CGFloat

    var displayPadding: EdgeInsets { EdgeInsets(top: up + 1, leading: 0, bottom: 0, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        context.translateBy(x: 0, y: -up)
        for line in layout { context.draw(line, options: .disablesSubpixelQuantization) }
    }
}
