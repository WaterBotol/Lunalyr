import Foundation

/// Whether Star Trails' sky takes the album cover's colours or keeps its own.
enum VisualizerSceneColours: String, CaseIterable, Identifiable {
    case album, original
    var id: Self { self }
}

/// The visualiser engine's own preferences. Keys are prefixed `custom.` like
/// the rest of Lunalyr's additions; defaults are `ShippedDefaults`.
@MainActor
final class VisualizerPreferences: ObservableObject {
    static let shared = VisualizerPreferences()
    nonisolated static let punchRange: ClosedRange<Double> = 0...2

    enum Key {
        static let punch = "custom.visualizerPunch"
        static let starTrailsColours = "custom.starTrailsColours"
        static let heavyScenesOnMainDisplay = "custom.visualizerHeavyScenesOnMainDisplay"
    }

    private let defaults: UserDefaults

    /// Transient strength: 1 is the shipped beat response, 0 removes it.
    /// Reduce Motion and Dim Flashing Lights override it with 0. Readers
    /// clamp it too (see `VisualizerResponse`), so only the stored value is
    /// normalised here.
    @Published var punch: Double {
        didSet { defaults.set(Self.clampedPunch(punch), forKey: Key.punch) }
    }
    /// Star Trails' sky: the album cover's colours, or the original violet nebula.
    @Published var starTrailsColours: VisualizerSceneColours {
        didSet { defaults.set(starTrailsColours.rawValue, forKey: Key.starTrailsColours) }
    }
    /// Music videos play on the main display only; other displays show what
    /// stands in without a video.
    @Published var heavyScenesOnMainDisplayOnly: Bool {
        didSet { defaults.set(heavyScenesOnMainDisplayOnly, forKey: Key.heavyScenesOnMainDisplay) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        punch = Self.clampedPunch(defaults.object(forKey: Key.punch) as? Double ?? ShippedDefaults.visualizerPunch)
        starTrailsColours = VisualizerSceneColours(rawValue: defaults.string(forKey: Key.starTrailsColours) ?? "") ?? .album
        heavyScenesOnMainDisplayOnly = defaults.object(forKey: Key.heavyScenesOnMainDisplay) as? Bool
            ?? ShippedDefaults.heavyScenesOnMainDisplayOnly
    }

    /// Takes on the app's choices that no monitor keeps for itself.
    func follow(appPreferencesOf source: VisualizerPreferences) {
        if punch != source.punch { punch = source.punch }
        if starTrailsColours != source.starTrailsColours { starTrailsColours = source.starTrailsColours }
        if heavyScenesOnMainDisplayOnly != source.heavyScenesOnMainDisplayOnly {
            heavyScenesOnMainDisplayOnly = source.heavyScenesOnMainDisplayOnly
        }
    }

    nonisolated static func clampedPunch(_ value: Double) -> Double {
        value.isFinite ? min(punchRange.upperBound, max(punchRange.lowerBound, value)) : 1
    }
}
