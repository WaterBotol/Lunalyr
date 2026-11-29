import AppKit
import CoreText

// MARK: - Karaoke type, in one place
//
// Every text style karaoke mode draws comes from these tokens: the faces
// (`Role`), the sizes (shares of the layer's height, or of a line's size)
// and the edge and shadow every edged line is painted with. The owner is
// choosing a new type treatment separately (round 2e, F0–F4); that pass
// swaps the values here and nowhere else. These are today's values exactly
// (F0): SF Pro Black with Hiragino Sans W8 for the lyric line, a step
// lighter for readings, SF Pro Bold for translations, a 0.085 em edge.

enum KaraokeType {
    /// What a piece of text is, which decides its face.
    enum Role: CaseIterable {
        /// The line being sung (and its backing words, the countdown's
        /// numbers and the title, which take the lyric face too).
        case lyric
        /// A romanisation under its line.
        case reading
        /// A translation under its line (and its reading).
        case translation
    }

    /// A face: the system font's weight for Latin letters, and the
    /// Hiragino Sans weight cascaded for Japanese.
    struct Face: Equatable {
        var weight: NSFont.Weight
        var japanese: String
    }

    static func face(for role: Role) -> Face {
        switch role {
        case .lyric: return Face(weight: .black, japanese: "HiraginoSans-W8")
        case .reading: return Face(weight: .heavy, japanese: "HiraginoSans-W6")
        case .translation: return Face(weight: .bold, japanese: "HiraginoSans-W6")
        }
    }

    /// `role`'s face at `size`.
    static func font(_ role: Role, size: CGFloat) -> CTFont {
        let face = face(for: role)
        let base = NSFont.systemFont(ofSize: size, weight: face.weight) as CTFont
        let japanese = CTFontDescriptorCreateWithNameAndSize(face.japanese as CFString, size)
        let cascade = CTFontDescriptorCreateWithAttributes([kCTFontCascadeListAttribute: [japanese]] as CFDictionary)
        return CTFontCreateCopyWithAttributes(base, size, nil, cascade)
    }

    // MARK: Sizes

    /// Line sizes as a share of the layer's height (the machines use about
    /// 10 % on a TV, research [3]; a desk is closer).
    enum Size {
        /// Stage's and Neon's lines.
        static let stage: CGFloat = 0.085
        /// Band's lines.
        static let band: CGFloat = 0.07
        /// Scroll's line in focus.
        static let scroll: CGFloat = 0.075
        /// The title card's title and artist, and the corner title.
        static let title: CGFloat = 0.085
        static let artist: CGFloat = 0.045
        static let corner: CGFloat = 0.032
    }

    /// Sub-lines' sizes against their line's.
    enum Share {
        /// A romanisation (DAM ruby 0.45×, JOYSOUND 0.51×).
        static let reading: CGFloat = 0.5
        /// A translation, under the line (features README §1).
        static let translation: CGFloat = 0.4
        /// Backing words on their own line.
        static let backing: CGFloat = 0.6
    }

    // MARK: Edge

    /// The edge around each letter, on each side, as a share of the type
    /// size (0.17 em in all; the re-creator in research [3] uses 0.19 em).
    static let edge: CGFloat = 0.085
    /// The light shadow under edged letters, to part them from a busy
    /// picture: its opacity, and its blur and drop as shares of the size.
    static let shadowOpacity: Double = 0.35
    static let shadowRadius: CGFloat = 0.08
    static let shadowDrop: CGFloat = 0.02
}
