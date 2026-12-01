import AppKit
import CoreText
import NaturalLanguage

// MARK: - Karaoke type, in one place
//
// Every text style karaoke mode draws comes from these tokens: the faces
// (`Role`, cascaded by the song's script), the sizes (shares of the layer's
// height, or of a line's size), and the finish every karaoke line is painted
// with. A later type pass swaps the treatment here and nowhere else.
//
// The owner picked option A, "Rounded, soft shadow" (work/karaoke-mode-
// renders/round2/round2f/README.md, 30 Nov 2026), over today's outlined SF
// Pro Black: no outline at all, the letters lifted by a soft drop shadow
// alone.
// - Faces: SF Pro Rounded Heavy for the lines, Rounded Bold for the
//   romanisation, Rounded Semibold for the translation. Japanese in
//   Hiragino Maru Gothic ProN W4, which ships at one weight only, thickened
//   up to 0.075 em by unioning each glyph with a stroke of itself (advances
//   and the wipe are untouched), less for a dense kanji (`emboldenShare`). Korean in Apple SD Gothic Neo, Chinese in
//   PingFang SC or TC, each first in the cascade for a song in that
//   language, so shared Han characters take that language's forms.
// - Finish: no edge; a shadow-only drop shadow, black 65 %, blur 0.07 em,
//   0.04 em down (no dark letter under the fill, which would read as a
//   hairline); sung letters filled out by 0.012 em; tracking +0.01 em.
// - Known weakness the owner accepted: white unsung letters over a very
//   bright picture read poorly with a shadow alone.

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

    /// The script a song is written in, which decides which East Asian face
    /// comes first in the cascade.
    enum Script: Equatable {
        case latin, japanese, korean, simplifiedChinese, traditionalChinese
    }

    /// A face: the rounded system font's weight for Latin letters, and the
    /// East Asian faces cascaded after it (PostScript names), Japanese,
    /// Korean and Chinese, in that order for a Japanese song.
    struct Face: Equatable {
        var weight: NSFont.Weight
        var japanese: String
        var korean: String
        var chinese: (simplified: String, traditional: String)

        static func == (a: Face, b: Face) -> Bool {
            a.weight == b.weight && a.japanese == b.japanese && a.korean == b.korean
                && a.chinese.simplified == b.chinese.simplified && a.chinese.traditional == b.chinese.traditional
        }
    }

    static func face(for role: Role) -> Face {
        switch role {
        case .lyric:
            return Face(weight: .heavy, japanese: "HiraMaruProN-W4", korean: "AppleSDGothicNeo-Heavy",
                        chinese: ("PingFangSC-Semibold", "PingFangTC-Semibold"))
        case .reading:
            return Face(weight: .bold, japanese: "HiraMaruProN-W4", korean: "AppleSDGothicNeo-Bold",
                        chinese: ("PingFangSC-Medium", "PingFangTC-Medium"))
        case .translation:
            return Face(weight: .semibold, japanese: "HiraMaruProN-W4", korean: "AppleSDGothicNeo-Bold",
                        chinese: ("PingFangSC-Medium", "PingFangTC-Medium"))
        }
    }

    /// The cascade's East Asian faces for `role`, the song's own language first.
    static func cascade(_ role: Role, script: Script) -> [String] {
        let face = face(for: role)
        switch script {
        case .latin, .japanese: return [face.japanese, face.korean, face.chinese.simplified]
        case .korean: return [face.korean, face.japanese, face.chinese.simplified]
        case .simplifiedChinese: return [face.chinese.simplified, face.japanese, face.korean]
        case .traditionalChinese: return [face.chinese.traditional, face.japanese, face.korean]
        }
    }

    /// `role`'s face at `size`, for a song in `script`.
    static func font(_ role: Role, size: CGFloat, script: Script = .japanese) -> CTFont {
        let face = face(for: role)
        let system = NSFont.systemFont(ofSize: size, weight: face.weight)
        let base = system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        let list = cascade(role, script: script).map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, size) }
        let attributes = CTFontDescriptorCreateWithAttributes([kCTFontCascadeListAttribute: list] as CFDictionary)
        return CTFontCreateCopyWithAttributes(base as CTFont, size, nil, attributes)
    }

    /// Faces thickened as they are set (em of their size), so a light East
    /// Asian weight meets the heavy Latin one.
    static let embolden: [String: CGFloat] = [
        "HiraMaruProN-W4": 0.075, "PingFangSC-Semibold": 0.03, "PingFangTC-Semibold": 0.03,
    ]

    /// How much of `embolden` a glyph takes, by its `density` (outline
    /// length per em): all of it up to a kana's or a simple kanji's (5.5),
    /// down to a quarter for a dense one (10 and over: 舞, 愛, 鬱). The
    /// whole 0.075 em ran the strokes of dense kanji together into blobs
    /// at karaoke sizes (Test Build 192: "ya cant even tell what the
    /// characters are"); heavy Japanese faces thin their dense glyphs too.
    static func emboldenShare(density: CGFloat) -> CGFloat {
        let light: CGFloat = 5.5, dense: CGFloat = 10, least: CGFloat = 0.25
        let into = min(1, max(0, (density - light) / (dense - light)))
        return 1 - into * (1 - least)
    }

    /// A glyph's outline length per em of `size`: how much stroke edge it
    /// has, which grows with its strokes (kana about 3–6, dense kanji 9–15).
    static func density(_ outline: CGPath, size: CGFloat) -> CGFloat {
        guard size > 0 else { return 0 }
        var length: CGFloat = 0, last = CGPoint.zero, start = CGPoint.zero
        outline.applyWithBlock { element in
            let e = element.pointee
            func to(_ p: CGPoint) { length += hypot(p.x - last.x, p.y - last.y); last = p }
            switch e.type {
            case .moveToPoint: last = e.points[0]; start = last
            case .addLineToPoint: to(e.points[0])
            case .addQuadCurveToPoint: to(e.points[1])
            case .addCurveToPoint: to(e.points[2])
            case .closeSubpath: to(start)
            @unknown default: break
            }
        }
        return length / size
    }

    /// Letter spacing, as a share of the size.
    static let tracking: CGFloat = 0.01

    /// The script of a song's lines: Japanese with any kana, Korean with
    /// Hangul, Chinese (simplified or traditional, as the language
    /// recogniser reads it) with Han alone, else Latin.
    static func script(of lines: [String]) -> Script {
        var kana = 0, hangul = 0, han = 0
        for line in lines {
            for scalar in line.unicodeScalars {
                switch scalar.value {
                case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: kana += 1
                case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: hangul += 1
                case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF: han += 1
                default: break
                }
            }
        }
        if kana > 0 { return .japanese }
        if hangul > 0, hangul >= han { return .korean }
        guard han > 0 else { return .latin }
        let recogniser = NLLanguageRecognizer()
        recogniser.languageConstraints = [.simplifiedChinese, .traditionalChinese]
        recogniser.processString(String(lines.joined(separator: "\n").prefix(2000)))
        return recogniser.dominantLanguage == .traditionalChinese ? .traditionalChinese : .simplifiedChinese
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

    /// Where sub-lines sit under Stage's and Neon's lines (type sizes),
    /// set for these faces' descenders (round 2e F1).
    enum Drop {
        /// The romanisation's baseline under the line's.
        static let reading: CGFloat = 0.64
        /// The translation's below the romanisation's.
        static let translationGap: CGFloat = 0.48
    }

    // MARK: Finish

    /// The edge around each letter, on each side, as a share of the type
    /// size: none (option A). Above 0 the painter strokes an outline in the
    /// colours' edge colours, as before round 3 (0.085).
    static let edge: CGFloat = 0
    /// The drop shadow under the letters: its opacity, and its blur and
    /// drop as shares of the size. Shadow-only when there is no edge.
    static let shadowOpacity: Double = 0.65
    static let shadowRadius: CGFloat = 0.07
    static let shadowDrop: CGFloat = 0.04
    /// Sung letters are filled out by a stroke this wide (em) in their own
    /// colour, inside the same outlines, so the wipe never tears.
    static let sungWeight: CGFloat = 0.012
}
