import Foundation

/// Text › Typeface › Font variety (27 Nov 2026, feature audit C4): one menu
/// in place of "Randomise lyric fonts", "Add Editorial typography" and the
/// "Editorial amount" slider, which all fed the same per-word face code.
///
/// It reads and writes the three keys those controls stored
/// (`custom.randomizeLyricFonts`, `custom.editorialTypography`,
/// `custom.editorialAmount`), which every monitor's kept styles and the
/// parked Desktop/Floating styles also hold, so nothing stored is rewritten
/// and no key changes meaning:
///
/// | Stored | Reads as |
/// |---|---|
/// | random on (editorial either way) | Random (random always won when drawing) |
/// | editorial on, amount above 0 | Editorial |
/// | editorial on at 0 %, or both off | Off (0 % drew no second face) |
///
/// Picking Editorial sets the amount to 100 %, the shipped value; an amount
/// below 100 % stored before keeps drawing as it was until another choice is
/// picked, but can no longer be set.
enum FontVariety: String, CaseIterable, Identifiable {
    case off, editorial, random

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .editorial: return "Editorial"
        case .random: return "Random"
        }
    }

    /// What the choice does, under the menu.
    var caption: String {
        switch self {
        case .off: return "Every word in the typeface above."
        case .editorial: return "About a third of the words take a contrasting face, as a magazine sets them."
        case .random: return "Each word takes one of the built-in typefaces."
        }
    }

    /// The choice the three stored values make.
    static func reading(randomize: Bool, editorial: Bool, amount: Double) -> FontVariety {
        if randomize { return .random }
        return editorial && amount > 0 ? .editorial : .off
    }
}

extension Settings {
    /// Font variety, from and to the three settings it replaced.
    var fontVariety: FontVariety {
        get {
            FontVariety.reading(randomize: randomizeLyricFonts, editorial: editorialTypography, amount: editorialAmount)
        }
        set {
            switch newValue {
            case .off:
                randomizeLyricFonts = false
                editorialTypography = false
            case .editorial:
                randomizeLyricFonts = false
                editorialTypography = true
                editorialAmount = 1
            case .random:
                randomizeLyricFonts = true
                editorialTypography = false
            }
        }
    }
}
