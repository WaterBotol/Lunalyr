import AppKit
import CoreText

// MARK: - Karaoke's own typeface
//
// The owner asked for a default karaoke font (29 Nov) and took SF Pro Black
// with Hiragino Sans W8 from the renders; on 30 Nov they picked option A of
// round 2f instead: SF Pro Rounded Heavy with Hiragino Maru Gothic, with no
// outline. The faces live in `KaraokeType`; this forwards to it. "My Lyric
// Font" in the panel uses the lyric font instead.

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
