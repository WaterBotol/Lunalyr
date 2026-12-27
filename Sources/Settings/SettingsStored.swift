import Foundation

// MARK: - Reading a stored value, once

extension Settings {
    /// One reader per value a lyric style or a monitor's look keeps: what
    /// is stored, or its fallback (`ShippedDefaults` where it changed in
    /// November 2026). `init` and the reloads (`reloadLyricStyle`,
    /// `reloadWallpaper`) both read through these, so a value never stored
    /// reads the same at launch as after Settings moved to another monitor
    /// or style, and the fallbacks cannot drift apart again.
    @MainActor
    enum Stored {
        // MARK: The wallpaper (`MonitorLookKeys.wallpaper`)

        static func backgroundMode(_ d: UserDefaults) -> BackgroundMode {
            BackgroundMode(rawValue: d.string(forKey: "backgroundMode") ?? "") ?? ShippedDefaults.backgroundMode
        }

        /// Never Music video itself.
        static func musicVideoFallback(_ d: UserDefaults) -> BackgroundMode {
            let stored: BackgroundMode = BackgroundMode(rawValue: d.string(forKey: "custom.musicVideoFallback") ?? "") ?? ShippedDefaults.musicVideoFallback
            return stored == .musicVideo ? .auto : stored
        }

        static func musicVideoDim(_ d: UserDefaults) -> Double {
            let stored: Double = d.object(forKey: "custom.musicVideoDim") as? Double ?? ShippedDefaults.musicVideoDim
            return min(Settings.musicVideoDimRange.upperBound, max(0, stored))
        }

        static func musicVideoBlur(_ d: UserDefaults) -> Double {
            let stored: Double = d.object(forKey: "custom.musicVideoBlur") as? Double ?? ShippedDefaults.musicVideoBlur
            return min(Settings.musicVideoBlurRange.upperBound, max(0, stored))
        }

        static func albumGradientWallpaper(_ d: UserDefaults) -> Bool {
            d.object(forKey: "custom.albumGradientWallpaper") as? Bool ?? true
        }

        /// Missing: the shipped pattern; stored but not a pattern
        /// (`ShippedDefaults.noPattern`): none, the track picks.
        static func patternStyle(_ d: UserDefaults) -> BackgroundStyle? {
            guard let stored = d.object(forKey: "patternStyle") as? Int else { return ShippedDefaults.patternStyle }
            return BackgroundStyle(rawValue: stored)
        }

        /// Missing: the shipped shader; stored but not a shader
        /// (`ShippedDefaults.automatic`): none, the track picks.
        static func shaderStyle(_ d: UserDefaults) -> ShaderStyle? {
            guard let stored = d.string(forKey: "shaderStyle") else { return ShippedDefaults.shaderStyle }
            return ShaderStyle(rawValue: stored) ?? .replacing(stored)
        }

        static func useMotionArtwork(_ d: UserDefaults) -> Bool {
            d.object(forKey: "useMotionArtwork") as? Bool ?? ShippedDefaults.useMotionArtwork
        }

        static func effectSpeed(_ d: UserDefaults) -> Double {
            d.object(forKey: "effectSpeed") as? Double ?? ShippedDefaults.effectSpeed
        }

        static func audioVisualizerStyle(_ d: UserDefaults) -> AudioVisualizerStyle {
            let stored = d.string(forKey: "custom.visualizerStyle") ?? ""
            return AudioVisualizerStyle(rawValue: stored) ?? .replacing(stored) ?? ShippedDefaults.visualizerStyle
        }

        static func patternOpacity(_ d: UserDefaults) -> Double {
            d.object(forKey: "patternOpacity") as? Double ?? ShippedDefaults.patternOpacity
        }

        /// The darkening chosen (`preferredScrimStrength`).
        static func scrimStrength(_ d: UserDefaults) -> Double {
            d.object(forKey: "scrimStrength") as? Double ?? ShippedDefaults.scrimStrength
        }

        static func vividness(_ d: UserDefaults) -> Double {
            d.object(forKey: "vividness") as? Double ?? ShippedDefaults.vividness
        }

        static func motionBlur(_ d: UserDefaults) -> Double {
            d.object(forKey: "motionBlur") as? Double ?? ShippedDefaults.motionBlur
        }

        static func motionPlacement(_ d: UserDefaults) -> MotionPlacement {
            MotionPlacement(rawValue: d.string(forKey: "motionPlacement") ?? "") ?? ShippedDefaults.motionPlacement
        }

        static func customWallpaperPath(_ d: UserDefaults) -> String {
            d.string(forKey: "custom.wallpaperPath") ?? ""
        }

        static func customWallpaperName(_ d: UserDefaults) -> String {
            d.string(forKey: "custom.wallpaperName") ?? ""
        }

        static func customWallpaperPlacement(_ d: UserDefaults) -> MotionPlacement {
            MotionPlacement(rawValue: d.string(forKey: "custom.wallpaperPlacement") ?? "") ?? .fill
        }

        // MARK: The lyric style (`LyricStyleProfiles.keys`)

        static func fontChoice(_ d: UserDefaults) -> FontChoice {
            FontChoice(rawValue: d.string(forKey: "fontChoice") ?? "") ?? ShippedDefaults.fontChoice
        }

        static func googleFontFamily(_ d: UserDefaults) -> String {
            d.string(forKey: "googleFontFamily") ?? ""
        }

        static func installedFontFamily(_ d: UserDefaults) -> String {
            d.string(forKey: Settings.installedFontFamilyKey) ?? ""
        }

        /// nil: Custom Mix, stored as `automatic`.
        static func lyricComposition(_ d: UserDefaults) -> LyricComposition? {
            let saved: String? = d.string(forKey: "lyricComposition")
            if saved == "automatic" { return nil }
            return saved.flatMap(LyricComposition.saved) ?? ShippedDefaults.lyricComposition
        }

        static func lyricMix(_ d: UserDefaults) -> String? {
            let saved = d.string(forKey: Settings.lyricMixKey) ?? ""
            return saved == LyricMix.automatic || LyricMix.named(saved) != nil ? saved : nil
        }

        static func wordRevealByStyle(_ d: UserDefaults) -> [String: Bool] {
            d.dictionary(forKey: "custom.wordRevealByStyle") as? [String: Bool] ?? ShippedDefaults.wordRevealByStyle
        }

        /// A retired entrance reads as its replacement (`WordArrival.saved`).
        static func wordArrivalByStyle(_ d: UserDefaults) -> [String: String] {
            let stored = d.dictionary(forKey: "custom.wordArrivalByStyle") as? [String: String] ?? ShippedDefaults.wordArrivalByStyle
            return stored.mapValues { WordArrival.savedRaw($0) }
        }

        static func nextWordPreviewByStyle(_ d: UserDefaults) -> [String: Bool] {
            d.dictionary(forKey: "custom.nextWordPreviewByStyle") as? [String: Bool] ?? ShippedDefaults.nextWordPreviewByStyle
        }

        /// How fast each layout or entrance plays (`LyricTempo`).
        static func speeds(_ d: UserDefaults, _ key: String) -> [String: Double] {
            (d.dictionary(forKey: key) as? [String: Double] ?? [:]).mapValues { LyricTempo.kept($0) }.filter { $0.value != 1 }
        }

        static func nextWordPreviewLead(_ d: UserDefaults) -> Double {
            d.object(forKey: "custom.nextWordPreviewLead") as? Double ?? ShippedDefaults.nextWordPreviewLead
        }

        /// A retired entrance reads as its replacement (`WordArrival.savedMix`).
        static func wordEntranceMix(_ d: UserDefaults) -> [String] {
            WordArrival.savedMix(d.stringArray(forKey: "custom.wordEntranceMix") ?? ShippedDefaults.wordEntranceMix)
        }

        static func lyricScale(_ d: UserDefaults) -> Double {
            d.object(forKey: "lyricScale") as? Double ?? ShippedDefaults.lyricScale
        }

        static func showInterludes(_ d: UserDefaults) -> Bool {
            d.object(forKey: "custom.showInterludes") as? Bool ?? true
        }

        static func messageCards(_ d: UserDefaults) -> Bool {
            d.object(forKey: MessageCard.settingKey) as? Bool ?? true
        }

        static func wordSymbols(_ d: UserDefaults) -> Bool {
            d.object(forKey: Settings.wordSymbolsKey) as? Bool ?? true
        }

        static func actionWords(_ d: UserDefaults) -> Bool {
            d.object(forKey: Settings.actionWordsKey) as? Bool ?? true
        }

        static func actionWordStrength(_ d: UserDefaults) -> ActionWordStrength {
            ActionWordStrength(rawValue: d.string(forKey: Settings.actionWordStrengthKey) ?? "") ?? .wild
        }

        static func editorialTypography(_ d: UserDefaults) -> Bool {
            d.bool(forKey: "custom.editorialTypography")
        }

        static func editorialAmount(_ d: UserDefaults) -> Double {
            d.object(forKey: "custom.editorialAmount") as? Double ?? 1
        }

        static func randomizeLyricFonts(_ d: UserDefaults) -> Bool {
            d.bool(forKey: "custom.randomizeLyricFonts")
        }
    }
}
