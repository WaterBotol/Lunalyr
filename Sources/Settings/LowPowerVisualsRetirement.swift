import Foundation

/// "Low power visuals" (`custom.lowPowerVisuals`, Performance › More
/// options) was retired on 27 Nov 2026 (feature audit C3). It held every
/// wallpaper to Line patterns at no more than 30 fps, which is what
/// following macOS Low Power Mode does while Low Power Mode is on.
///
/// The stored switch is read as off (the owner, 27 Nov 2026: "give the full
/// wallpaper back"): an install that had it on gets its own wallpaper and
/// frame rate again, as chosen. Nothing else is rewritten.
///
/// Runs once at launch, before any store reads the preferences, and only
/// while the key is still stored: it removes the key, so it never runs
/// twice and needs no flag of its own.
@MainActor
enum LowPowerVisualsRetirement {
    static let key = "custom.lowPowerVisuals"

    /// Returns true when the switch was on (its wallpaper now comes back).
    @discardableResult
    static func run(_ defaults: UserDefaults) -> Bool {
        guard defaults.object(forKey: key) != nil else { return false }
        let wasOn = defaults.bool(forKey: key)
        defaults.removeObject(forKey: key)
        return wasOn
    }
}
