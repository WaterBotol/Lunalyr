import SwiftUI

// MARK: - The word being sung
//
// Each word of the lyric moves as it is sung (the owner, 23 Dec 2026): the
// word as a whole comes up a little under the voice, stays up for as long as
// it is held, and eases back. Its ink is the page's own throughout, and no
// letter moves on its own: they liked neither letters lifting one by one nor
// a line waiting in paler ink. Only the word being sung is drawn this way,
// so the rest of the page stays one still picture.

enum BookVoice {
    /// How far the word comes up (ems).
    static let lift = 0.06
    /// How long it takes to come up, and to ease back.
    static let rise = 0.34, settle = 0.65

    static func moves(_ lyric: BookPage.Lyric, at time: Double) -> Bool {
        time > lyric.start && time < max(lyric.end, lyric.start + rise) + settle
    }

    /// 0...1: how far up the word is.
    static func raised(start: Double, end: Double, time: Double) -> Double {
        LivelyAction.ss5((time - start) / rise) * (1 - LivelyAction.ss5((time - max(end, start + rise)) / settle))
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
        let up = CGFloat(BookVoice.lift * BookVoice.raised(start: start, end: end, time: time)) * scale
        let word = Text(text).font(font).foregroundStyle(BookSheet.ink.opacity(strength))
        if #available(macOS 15.0, *) {
            word.textRenderer(BookVoiceRenderer(up: up)).fixedSize()
        } else {
            word.fixedSize().offset(y: -up)
        }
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
