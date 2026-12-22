import AppKit
import SwiftUI

/// A read of a track's "vibe", used to pick typography, the generative
/// background, and how fast everything moves -- calm, drifting visuals for a
/// ballad; fast, angular ones for a club track.
///
/// Stable style selection uses metadata, lyric cadence and cover colours.
/// Live spectrum analysis belongs to the dedicated visualisers. Lyric motion
/// follows vocal timestamps; ambient wallpaper clocks stay continuous.
/// The Lyric Speaker switches between four faces of Morisawa's Role
/// super-family depending on the music. Role itself is a commercial licence
/// and cannot be shipped here, so each role is carried by a real named
/// typeface rather than the system default:
///
/// - Role Sans  -> Avenir Next Condensed. Geometric and condensed, which is
///   what gives the display its poster weight.
/// - Role Serif -> Charter, drawn by Matthew Carter -- the same designer who
///   worked on Role with Morisawa, so it is the closest relative available.
/// - Role Slab  -> Rockwell, a genuine slab rather than a serif standing in
///   for one.
/// - Role Soft  -> SF Rounded. No named rounded family ships with macOS, so
///   this is the one role still served by a system face.
enum LyricFace: Equatable {
    case sans, serif, slab, soft

    /// Lyric type. `hero` picks the heavy cut used for emphasised words.
    func font(size: CGFloat, hero: Bool) -> Font {
        switch self {
        case .sans:
            return .custom(hero ? "AvenirNextCondensed-Heavy" : "AvenirNextCondensed-Medium", fixedSize: size)
        case .serif:
            return .custom(hero ? "Charter-Black" : "Charter-Roman", fixedSize: size)
        case .slab:
            return .custom(hero ? "Rockwell-Bold" : "Rockwell-Regular", fixedSize: size)
        case .soft:
            return .system(size: size, weight: hero ? .heavy : .medium, design: .rounded)
        }
    }

    /// Whether the face can set `text` as itself: false when it has
    /// Hangul it has no glyphs for. None of the four faces has Hangul, and
    /// the system draws Hangul set in Charter or Rockwell in AppleMyungjo,
    /// in its one thin weight, whatever weight was asked for -- a different
    /// face beside the Hangul of the lyric's own face, which falls back
    /// matched to its weight (Apple SD Gothic Neo Bold under Poppins Bold).
    /// Kana and Han fall back to Songti or PingFang in a matching weight,
    /// a real contrast, so only Hangul is checked.
    func draws(_ text: String) -> Bool {
        let covered = Self.coverage[self] ?? CFCharacterSetGetPredefined(.letter)
        return text.unicodeScalars.allSatisfy { scalar in
            !Self.hangul.contains { $0.contains(scalar.value) } || CFCharacterSetIsLongCharacterMember(covered, scalar.value)
        }
    }

    /// Jamo, compatibility jamo, extended jamo and syllables.
    private static let hangul: [ClosedRange<UInt32>] = [0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF]

    private static let coverage: [LyricFace: CFCharacterSet] = {
        func characters(_ font: CTFont) -> CFCharacterSet { CTFontCopyCharacterSet(font) }
        let rounded = NSFont.systemFont(ofSize: 12, weight: .medium).fontDescriptor.withDesign(.rounded)
            .flatMap { NSFont(descriptor: $0, size: 12) } ?? NSFont.systemFont(ofSize: 12, weight: .medium)
        return [
            .sans: characters(CTFontCreateWithName("AvenirNextCondensed-Medium" as CFString, 12, nil)),
            .serif: characters(CTFontCreateWithName("Charter-Roman" as CFString, 12, nil)),
            .slab: characters(CTFontCreateWithName("Rockwell-Regular" as CFString, 12, nil)),
            .soft: characters(rounded as CTFont),
        ]
    }()

    /// The face's opposite number, for compositions that deliberately set
    /// two voices against each other in a single line.
    var contrasting: LyricFace {
        switch self {
        case .sans: return .serif
        case .serif: return .sans
        case .slab: return .soft
        case .soft: return .slab
        }
    }

    /// The face `font` (`hero`: true, heavy when `bold`) or `uiFont`
    /// (`hero`: false) sets, as a CoreText font for measuring.
    func ctFont(size: CGFloat, bold: Bool, hero: Bool) -> CTFont {
        let name: String
        switch self {
        case .sans: name = hero ? (bold ? "AvenirNextCondensed-Heavy" : "AvenirNextCondensed-Medium")
                                : (bold ? "AvenirNextCondensed-Bold" : "AvenirNextCondensed-Medium")
        case .serif: name = hero ? (bold ? "Charter-Black" : "Charter-Roman") : (bold ? "Charter-Bold" : "Charter-Roman")
        case .slab: name = bold ? "Rockwell-Bold" : "Rockwell-Regular"
        case .soft:
            let base = NSFont.systemFont(ofSize: size, weight: bold ? (hero ? .heavy : .bold) : .medium)
            return (base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base) as CTFont
        }
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    /// Interface text -- track title, timings, status.
    func uiFont(size: CGFloat, bold: Bool = false) -> Font {
        switch self {
        case .sans:
            return .custom(bold ? "AvenirNextCondensed-Bold" : "AvenirNextCondensed-Medium", fixedSize: size)
        case .serif:
            return .custom(bold ? "Charter-Bold" : "Charter-Roman", fixedSize: size)
        case .slab:
            return .custom(bold ? "Rockwell-Bold" : "Rockwell-Regular", fixedSize: size)
        case .soft:
            return .system(size: size, weight: bold ? .bold : .medium, design: .rounded)
        }
    }

    /// The Lyric Speaker's own genre mapping: slab for rock and powerful
    /// acoustic, serif for emotional and classical, soft for gentle and
    /// upbeat, sans as the default.
    static func forGenre(_ genre: String?) -> LyricFace {
        GenreFamily.of(genre, asking: [.rock, .classical, .acoustic, .pop, .soul])?.face ?? .sans
    }
}

/// A kind of music, read from a genre's name ("Alternative Rock", "K-Pop").
private enum GenreFamily: CaseIterable {
    case electronic, rock, hipHop, pop, soul, classical, acoustic

    private var names: [String] {
        switch self {
        case .electronic: return ["electronic", "dance", "house", "techno", "edm", "drum", "dubstep", "trance"]
        case .rock: return ["rock", "metal", "punk", "grunge", "alternative"]
        case .hipHop: return ["hip", "rap", "trap", "grime", "drill"]
        case .pop: return ["pop"]
        case .soul: return ["r&b", "soul", "funk", "disco"]
        case .classical: return ["jazz", "blues", "classical", "opera", "orchestral"]
        case .acoustic: return ["ambient", "chill", "acoustic", "folk", "country", "singer"]
        }
    }

    /// The first of `families` that `genre` names.
    static func of(_ genre: String?, asking families: [GenreFamily] = allCases) -> GenreFamily? {
        guard let genre = genre?.lowercased() else { return nil }
        return families.first { family in family.names.contains { genre.contains($0) } }
    }

    /// How lively it is, 0...1.
    var energy: Double {
        switch self {
        case .electronic: return 0.90
        case .rock: return 0.85
        case .hipHop: return 0.80
        case .pop: return 0.65
        case .soul: return 0.55
        case .classical: return 0.20
        case .acoustic: return 0.25
        }
    }

    /// How played by hand it is, 0...1: sequenced low, orchestral high.
    var organic: Double {
        switch self {
        case .electronic: return 0.12
        case .rock: return 0.45
        case .hipHop: return 0.30
        case .pop: return 0.52
        case .soul: return 0.68
        case .classical: return 0.88
        case .acoustic: return 0.92
        }
    }

    var face: LyricFace {
        switch self {
        case .rock: return .slab
        case .classical, .acoustic: return .serif
        case .pop, .soul: return .soft
        case .electronic, .hipHop: return .sans
        }
    }
}

struct TrackMood: Equatable {
    /// 0 = still, 1 = frantic.
    var energy: Double
    var face: LyricFace
    var background: BackgroundStyle
    /// Multiplier on background animation speed.
    var motionRate: Double
    /// Multiplier on rotation and wave amplitude in the lyric layout.
    var intensity: Double
    /// 0 = machine-made and geometric, 1 = played and organic. Energy alone
    /// cannot tell a techno track from a bluegrass one at the same tempo;
    /// this is the axis that can.
    var organic: Double = 0.5

    static func seed(title: String, artist: String) -> Int {
        var value: UInt64 = 1469598103934665603
        for byte in (title + artist).utf8 {
            value = (value ^ UInt64(byte)) &* 1099511628211
        }
        return Int(value % 100_000)
    }

    static let neutral = TrackMood(
        energy: 0.5, face: .sans, background: .constellation,
        motionRate: 1.0, intensity: 1.0, organic: 0.5
    )

    /// The track expressed on the same three axes the effects declare, so
    /// the two can be compared directly.
    var visualCharacter: ShaderStyle.Character {
        // Density is not read off the music -- it is a readability budget.
        // A busy effect under a fast lyric is unreadable, so the allowance
        // grows with energy but never reaches the top of the scale.
        ShaderStyle.Character(
            energy: energy,
            density: 0.25 + energy * 0.45,
            organic: organic
        )
    }

    static func derive(
        genre: String?,
        wordsPerSecond: Double,
        artworkSaturation: Double,
        seed: Int
    ) -> TrackMood {
        let family = GenreFamily.of(genre)
        // Words a second as 0...1: about 0.8 is a ballad, 3.4 a fast rap
        // verse. The nearest thing to a tempo without the audio.
        let cadence = wordsPerSecond > 0 ? clamped((wordsPerSecond - 0.8) / 2.6) : nil

        // No usable genre: the cover's colours and the words decide, so such
        // songs don't all land in the same middle. A vivid cover is livelier.
        let base = family?.energy
            ?? min(max(0.5 + (artworkSaturation - 0.5) * 0.5 + (cadence.map { $0 - 0.5 } ?? 0) * 0.3, 0.12), 0.92)
        let energy = clamped(base * 0.55 + (cadence ?? base) * 0.45)

        // The seed picks among the patterns that suit it, so each song keeps its own.
        let patterns = BackgroundStyle.suiting(energy: energy)
        return TrackMood(
            energy: energy,
            face: LyricFace.forGenre(genre),
            background: patterns[abs(seed) % patterns.count],
            motionRate: 0.45 + energy * 1.25,
            intensity: 0.25 + energy * 1.30 + artworkSaturation * 0.20,
            // A vivid cover reads a little more played, a washed-out one more made.
            organic: clamped((family?.organic ?? 0.5) + (artworkSaturation - 0.5) * 0.16)
        )
    }

    private static func clamped(_ value: Double) -> Double { min(max(value, 0), 1) }
}
