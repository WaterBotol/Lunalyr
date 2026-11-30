import SwiftUI

// MARK: - The typefaces the look step offers

/// The typefaces the welcome offers: the faces on every Mac, so choosing
/// one downloads nothing, and Manrope (a Google font) only once it has
/// already loaded for the app's own type. Match, Google Fonts and Installed
/// font stay in Settings › Look › Text.
@MainActor
enum OnboardingTypefaces {
    static func offered(manropeLoaded: Bool? = nil) -> [Settings.FontChoice] {
        let manrope = manropeLoaded ?? (AppFont.regular != nil)
        return [.appleMusic] + (manrope ? [.manrope] : []) + [.sans, .serif, .slab, .soft]
    }

    /// The tile's name: the one under the same tile in Settings › Text.
    static func name(_ choice: Settings.FontChoice) -> String {
        LookChoices.shortName(choice)
    }

    /// The sung word's face, as the lyrics draw it (`Settings.lyricFont`, hero).
    static func font(_ choice: Settings.FontChoice, size: CGFloat) -> Font {
        switch choice {
        case .appleMusic: return .system(size: size, weight: .heavy)
        case .manrope:
            if let name = AppFont.bold ?? AppFont.regular { return .custom(name, fixedSize: size) }
            return .system(size: size, weight: .heavy)
        case .sans: return LyricFace.sans.font(size: size, hero: true)
        case .serif: return LyricFace.serif.font(size: size, hero: true)
        case .slab: return LyricFace.slab.font(size: size, hero: true)
        case .soft: return LyricFace.soft.font(size: size, hero: true)
        case .auto, .google, .installed: return .system(size: size, weight: .heavy)
        }
    }
}
