import SwiftUI

// MARK: - The word being sung
//
// Each word of the lyric moves as it is sung (the owner, 23 Dec 2026): its
// letters lift off the page as the voice crosses them, first to last, their
// ink fresh and heavy, and settle back into it, dry. A held word stays up
// for as long as it is held. Only the word being sung is drawn this way, so
// the rest of the page stays one still picture.

enum BookVoice {
    /// How far a letter lifts (ems), how much larger it is up there, and how
    /// much heavier its strokes are (ems).
    static let lift = 0.085, swell = 0.05, wet = 0.011
    /// How long a letter takes to come up, and to settle back.
    static let rise = 0.17, settle = 0.52

    /// How long the voice takes to cross a word: a quick one is not hurried
    /// past, a held one's letters are all up well before its end.
    static func crossing(start: Double, end: Double) -> Double { min(0.55, max(0.12, (end - start) * 0.65)) }

    static func moves(_ lyric: BookPage.Lyric, at time: Double) -> Bool {
        time > lyric.start - 0.04
            && time < max(lyric.end, lyric.start + rise + crossing(start: lyric.start, end: lyric.end)) + settle
    }

    /// 0...1: how far off the page the letter `along` the word (0 its first,
    /// 1 its last) is.
    static func raised(_ along: Double, start: Double, end: Double, time: Double) -> Double {
        let cross = crossing(start: start, end: end)
        let up = Easing.smoothstep((time - (start - 0.04) - along * cross) / rise)
        // Let go of in the same order, the last as the word ends.
        let down = max(start + rise + along * cross, end - (1 - along) * min(0.18, cross))
        return up * (1 - LivelyAction.ss5((time - down) / settle))
    }
}

/// A word of the lyric while it is being sung.
struct BookVoicedWord: View {
    let text: String
    let font: Font
    let scale: CGFloat
    let start: Double
    let end: Double
    let time: Double
    let strength: Double

    var body: some View {
        let word = Text(text).font(font).foregroundStyle(BookSheet.ink.opacity(strength))
        if #available(macOS 15.0, *), LyricScript.allowsGlyphMotion(text) {
            word.textRenderer(BookVoiceRenderer(start: start, end: end, time: time, scale: scale)).fixedSize()
        } else {
            let up = BookVoice.raised(0.5, start: start, end: end, time: time)
            word.fixedSize()
                .scaleEffect(1 + BookVoice.swell * up, anchor: .bottom)
                .offset(y: -CGFloat(BookVoice.lift * up) * scale)
        }
    }
}

@available(macOS 15.0, *)
struct BookVoiceRenderer: TextRenderer {
    let start: Double
    let end: Double
    let time: Double
    let scale: CGFloat

    var displayPadding: EdgeInsets {
        EdgeInsets(top: scale * 0.3, leading: scale * 0.2, bottom: scale * 0.2, trailing: scale * 0.2)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let letters = layout.flatMap { line in line.flatMap { run in Array(run) } }
        let bounds = letters.map(\.typographicBounds.rect)
        guard let from = bounds.map(\.minX).min(), let to = bounds.map(\.maxX).max(), to > from else { return }
        for (letter, rect) in zip(letters, bounds) {
            let along = letters.count > 1 ? Double((rect.midX - from) / (to - from)) : 0
            let up = BookVoice.raised(along, start: start, end: end, time: time)
            guard up > 0.001 else {
                context.draw(letter)
                continue
            }
            var c = context
            let foot = letter.typographicBounds.origin.y, grown = 1 + CGFloat(BookVoice.swell * up)
            c.translateBy(x: rect.midX, y: foot - CGFloat(BookVoice.lift * up) * scale)
            c.scaleBy(x: grown, y: grown)
            c.translateBy(x: -rect.midX, y: -foot)
            // Fresh ink: the strokes a hair heavier.
            let wet = CGFloat(BookVoice.wet * up) * scale
            c.draw(letter, options: .disablesSubpixelQuantization)
            for side in [-wet, wet] {
                var heavy = c
                heavy.translateBy(x: side, y: 0)
                heavy.draw(letter, options: .disablesSubpixelQuantization)
            }
        }
    }
}
