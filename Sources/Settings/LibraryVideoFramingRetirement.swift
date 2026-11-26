import Foundation

/// Wallpaper › Music video had two Framing menus with the same three
/// choices, "YouTube videos" (`custom.musicVideoFraming`) and "Library
/// videos" (`custom.libraryVideoFraming`). Since 27 Nov 2026 (feature audit
/// C7) one choice, kept under the YouTube key, frames both.
///
/// Where the library choice was stored, it is carried over: if the YouTube
/// key was never stored (so YouTube videos used the default, Fill), the
/// library choice becomes the one choice; if both were stored, YouTube's
/// wins, as most videos come from YouTube, and a different library choice is
/// the one thing lost. This happens for the edited monitor and in every
/// monitor's kept look (`MonitorLookSlots`), then the library key is
/// removed, so it runs once and needs no flag of its own.
enum LibraryVideoFramingRetirement {
    static let key = "custom.libraryVideoFraming"
    static let framingKey = "custom.musicVideoFraming"

    /// Returns true when anything was stored under the retired key.
    @discardableResult
    static func run(_ defaults: UserDefaults) -> Bool {
        var found = false
        if let library = defaults.object(forKey: key) {
            found = true
            if defaults.object(forKey: framingKey) == nil { defaults.set(library, forKey: framingKey) }
            defaults.removeObject(forKey: key)
        }
        let slots = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix("custom.look.") && $0.hasSuffix(".desktop")
        }
        for slot in slots.sorted() {
            guard var values = defaults.dictionary(forKey: slot), let library = values[key] else { continue }
            found = true
            if values[framingKey] == nil { values[framingKey] = library }
            values[key] = nil
            defaults.set(values, forKey: slot)
        }
        return found
    }
}
