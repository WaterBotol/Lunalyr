import Foundation

/// "Low power visuals" (`custom.lowPowerVisuals`, Performance › More
/// options) was retired on 27 Nov 2026 (feature audit C3). It held every
/// wallpaper to Line patterns at no more than 30 fps, which is exactly what
/// following macOS Low Power Mode does while Low Power Mode is on.
///
/// An install that had it on keeps what it showed, through the settings
/// that replace it: each wallpaper type power saving would have swapped
/// (on the edited monitor and every monitor's kept look) becomes Line
/// patterns, Colour only and Your wallpaper stay as they are, and the frame
/// rate is capped at 30 fps. What it does not keep: the old wallpaper type
/// coming back with one switch (pick it again on the Wallpaper page), and
/// the lighter gradient budget and 15 fps Settings preview that power
/// saving also used.
///
/// Runs once at launch, before any store reads the preferences, and only
/// while the key is still stored: it removes the key, so it never runs
/// twice and needs no flag of its own.
@MainActor
enum LowPowerVisualsRetirement {
    static let key = "custom.lowPowerVisuals"
    static let backgroundModeKey = "backgroundMode"
    static let animationRateKey = "custom.animationRate"

    /// Returns true when the switch was on and its look was carried over.
    @discardableResult
    static func run(_ defaults: UserDefaults) -> Bool {
        guard defaults.object(forKey: key) != nil else { return false }
        let wasOn = defaults.bool(forKey: key)
        defaults.removeObject(forKey: key)
        guard wasOn else { return false }

        // The edited monitor's wallpaper, then every monitor's kept one
        // (kept with its Desktop slot, `MonitorLookSlots`).
        defaults.set(held(defaults.string(forKey: backgroundModeKey)), forKey: backgroundModeKey)
        let slots = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix("custom.look.") && $0.hasSuffix(".desktop")
        }
        for slot in slots.sorted() {
            guard var values = defaults.dictionary(forKey: slot) else { continue }
            values[backgroundModeKey] = held(values[backgroundModeKey] as? String)
            defaults.set(values, forKey: slot)
        }

        // Power saving never raised a slower rate.
        let stored = defaults.object(forKey: animationRateKey) as? Int ?? ShippedDefaults.animationRate.rawValue
        defaults.set(min(stored, Settings.AnimationRate.balanced.rawValue), forKey: animationRateKey)
        return true
    }

    /// The wallpaper type the switch drew in place of `stored` (a missing or
    /// unknown value is the shipped default, as `Settings` reads it).
    static func held(_ stored: String?) -> String {
        let chosen = Settings.BackgroundMode(rawValue: stored ?? "") ?? ShippedDefaults.backgroundMode
        return Settings.effectiveMode(chosen, under: .lowPowerMode).rawValue
    }
}
