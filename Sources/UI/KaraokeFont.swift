import AppKit
import CoreText

// MARK: - Karaoke's own typeface
//
// The owner asked for a default karaoke font (29 Nov) and took the
// recommended one from the renders (work/karaoke-mode-renders/round2/fonts/):
// SF Pro Black for Latin letters with Hiragino Sans W8 for Japanese, the
// heaviest faces macOS ships, equally heavy in both scripts so the lines
// read from across a room. Romanisations and backing words are set a step
// lighter (Heavy / W6). "My Lyric Font" in the panel uses the lyric font
// instead. The faces themselves live in `KaraokeType`.

enum KaraokeFont {
    /// The Japanese faces, by weight.
    static var heavyJapanese: String { KaraokeType.face(for: .lyric).japanese }
    static var lighterJapanese: String { KaraokeType.face(for: .reading).japanese }

    /// The karaoke face at `size`: `hero` for the lyric line, otherwise the
    /// lighter face for readings and backing words.
    static func face(size: CGFloat, hero: Bool) -> CTFont {
        KaraokeType.font(hero ? .lyric : .reading, size: size)
    }
}
