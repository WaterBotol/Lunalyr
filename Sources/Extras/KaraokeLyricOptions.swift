import AppKit
import SwiftUI

// MARK: - Karaoke's lyric choices: readings and duet parts
//
// The owner said yes to these from the features renders (work/karaoke-mode-
// renders/round2/features/README.md §1–2, round2e §1): Readings › in the
// karaoke panel (Off / Romanisation / Translation / Both), and duet parts
// coloured by the lyrics' own singer marks, with Alternate Lines for lyrics
// that have none. Stored in `KaraokeOptions`.

/// What is set under each karaoke line.
enum KaraokeReadingsMode: String, CaseIterable, Identifiable {
    case off, romanisation, translation, both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .romanisation: return "Romanisation"
        case .translation: return "Translation"
        case .both: return "Both"
        }
    }

    /// The romanisation is set under the line, wiped with it.
    var romanises: Bool { self == .romanisation || self == .both }
    /// The translation is set under that, smaller and never wiped.
    var translates: Bool { self == .translation || self == .both }

    /// The choice in force: the one picked, or, with none picked,
    /// Romanisation when Settings › Lyrics shows readings, otherwise Off.
    static func effective(_ picked: KaraokeReadingsMode?, settings: RomanizationOptions.Display) -> KaraokeReadingsMode {
        picked ?? (settings == .off ? .off : .romanisation)
    }

    /// How karaoke asks for readings: Settings' "In place of the line"
    /// keeps replacing the line, as it does today; otherwise under the line
    /// when the romanisation is on, else none.
    static func display(_ mode: KaraokeReadingsMode, settings: RomanizationOptions.Display) -> RomanizationOptions.Display {
        if settings == .replace { return .replace }
        return mode.romanises ? .below : .off
    }

    /// The menu's footnote: the romanisation's language is Settings'.
    static let footnote = "Romanisation uses Settings › Advanced › Readings and translation"
}

/// Where a duet's parts come from.
enum KaraokeDuetParts: String, CaseIterable, Identifiable {
    /// The lyrics' own singer marks (Apple's TTML, Lyrics+); lyrics without
    /// them are sung in one colour.
    case fromLyrics
    /// Lines take turns: the top row's lines are the main part, the bottom
    /// row's the duet part (each verse starts on the top row).
    case alternateLines
    /// One colour throughout.
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fromLyrics: return "From the Lyrics"
        case .alternateLines: return "Alternate Lines"
        case .off: return "Off"
        }
    }
}

/// A colour kept as sRGB components, drawn exactly as picked.
struct KaraokeRGB: Codable, Equatable {
    var red: Double, green: Double, blue: Double

    /// Coral, round 2's part-2 colour: the default duet colour.
    static let coral = KaraokeRGB(red: 1.0, green: 0.43, blue: 0.36)

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// `color` in sRGB, as picked (nil for one with no sRGB form).
    init?(_ color: Color) {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent))
    }
}

/// Duet colours by line.
enum KaraokeDuet {
    /// Each line that sings in the duet colour, by its index in `lines`:
    /// duet lines and lines both sing (the owner chose plain duet colour
    /// for those, round2e E1a), or, with Alternate Lines, the bottom row's
    /// lines. Main lines are absent: they keep the look's own sung colour.
    static func colours(_ lines: [LyricsFetcher.Line], schedule: KaraokeSchedule, parts: KaraokeDuetParts,
                        duet: Color) -> [Int: Color] {
        var out: [Int: Color] = [:]
        switch parts {
        case .off:
            break
        case .fromLyrics:
            for (index, line) in lines.enumerated() where line.part == .duet || line.part == .both {
                out[index] = duet
            }
        case .alternateLines:
            for entry in schedule.entries where entry.row == 1 { out[entry.line] = duet }
        }
        return out
    }
}
