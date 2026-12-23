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

    static func moves(_ voice: ClosedRange<Double>, at time: Double) -> Bool {
        time > voice.lowerBound && time < max(voice.upperBound, voice.lowerBound + rise) + settle
    }

    /// 0...1: how far up the word is.
    static func raised(start: Double, end: Double, time: Double) -> Double {
        LivelyAction.ss5((time - start) / rise) * (1 - LivelyAction.ss5((time - max(end, start + rise)) / settle))
    }
}

/// A word of the lyric while it is being sung (its line of type, with only
/// that word shown).
struct BookVoicedWord: ViewModifier {
    let voice: ClosedRange<Double>
    let time: Double
    let scale: CGFloat

    func body(content: Content) -> some View {
        let up = CGFloat(BookVoice.lift * BookVoice.raised(start: voice.lowerBound, end: voice.upperBound, time: time)) * scale
        if #available(macOS 15.0, *) {
            content.textRenderer(BookVoiceRenderer(up: up))
        } else {
            content.offset(y: -up)
        }
    }
}

/// The word as it is, moved by less than a pixel at a time.
@available(macOS 15.0, *)
struct BookVoiceRenderer: TextRenderer {
    let up: CGFloat

    // (Room for what stands out of its line: a tall accent, an italic's end.)
    var displayPadding: EdgeInsets { EdgeInsets(top: up + 12, leading: 12, bottom: 12, trailing: 12) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        context.translateBy(x: 0, y: -up)
        for line in layout { context.draw(line, options: .disablesSubpixelQuantization) }
    }
}
