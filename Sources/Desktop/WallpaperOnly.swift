import Combine
import Foundation

// MARK: - Wallpaper only
//
// Lunalyr as a wallpaper app and nothing more (the owner, 25 Dec 2026: "i want
// the app to be able to be a standalone free wallpaper app too"): no lyrics, no
// player followed, no song looked up. It hears what the Mac plays, as the
// visualisers do otherwise (`hearsMusic`; on since 26 Dec 2026, "that setting
// should be default on anyways"), and that is all macOS asks about.
//
// It overrules; it never rewrites. Every setting stays as it was chosen, and
// each place that follows music, listens or draws words asks here first, so
// turning it off brings all of it back exactly. What it asks of them:
//
//   NowPlayingServices.live   follows no player and not the system's Now Playing
//   AudioCapturePreferences   listens only with `hearsMusic`
//   LunalyrExtras             hides the lyrics; no menu-bar line, Discord or listen-along
//   HoverState                no player under the pointer
//   Settings                  `frameRate`, in place of the chosen one
//   NowPlayingView            colours from `colours`, there being no cover
//
@MainActor
final class WallpaperOnly: ObservableObject {
    /// (The test host keeps its own, never the preferences of a Lunalyr on this Mac.)
    static let shared = WallpaperOnly(defaults: AppRuntime.isUnitTesting ? UserDefaults(suiteName: "LunalyrWallpaperOnlyTests") ?? .standard : .standard)

    enum Keys {
        static let on = "custom.wallpaperOnly"
        static let hears = "custom.wallpaperOnly.hearsMusic"
        static let rate = "custom.wallpaperOnly.frameRate"
        static let colours = "custom.wallpaperOnly.colours"
        static let skipped = "custom.wallpaperOnly.skippedLyrics"
        static let all = [on, hears, rate, colours]
    }

    /// Off until chosen: at the first launch, or in Settings › App.
    @Published var isOn: Bool { didSet { if isOn != oldValue { defaults.set(isOn, forKey: Keys.on) } } }
    /// Backgrounds move to whatever the Mac is playing, unless switched off.
    /// macOS asks the first time.
    @Published var hearsMusic: Bool { didSet { if hearsMusic != oldValue { defaults.set(hearsMusic, forKey: Keys.hears) } } }
    /// 30 a second to begin with: a slow wallpaper looks the same, for half the power.
    @Published var frameRate: Settings.AnimationRate { didSet { if frameRate != oldValue { defaults.set(frameRate.rawValue, forKey: Keys.rate) } } }
    @Published var colours: WallpaperColours { didSet { if colours != oldValue { defaults.set(colours.rawValue, forKey: Keys.colours) } } }

    /// Chosen in the first welcome, whose pages about lyrics were never shown.
    var skippedLyrics: Bool {
        get { defaults.bool(forKey: Keys.skipped) }
        set { if newValue { defaults.set(true, forKey: Keys.skipped) } else { defaults.removeObject(forKey: Keys.skipped) } }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: Keys.on)
        hearsMusic = defaults.object(forKey: Keys.hears) as? Bool ?? true
        frameRate = (defaults.object(forKey: Keys.rate) as? Int).flatMap(Settings.AnimationRate.init(rawValue:)) ?? .balanced
        colours = defaults.string(forKey: Keys.colours).flatMap(WallpaperColours.init(rawValue:)) ?? .day
    }

    /// `players`, or none while this is on.
    func gate<Value: Equatable>(_ choice: AnyPublisher<Value, Never>, off value: Value) -> AnyPublisher<Value, Never> {
        choice.combineLatest($isOn).map { $1 ? value : $0 }.removeDuplicates().eraseToAnyPublisher()
    }
}

/// The colours a wallpaper has with no album cover to take them from: nine of
/// each, laid out as a cover's are (`ColorExtractor`: three rows of three).
enum WallpaperColours: String, CaseIterable, Identifiable {
    /// A set for the time of day, passing slowly from one to the next.
    case day
    case dusk, ocean, forest, ember, orchid, sand, aurora, slate

    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "Follow the day"
        case .dusk: return "Dusk"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .ember: return "Ember"
        case .orchid: return "Orchid"
        case .sand: return "Sand"
        case .aurora: return "Aurora"
        case .slate: return "Slate"
        }
    }

    /// Hue, saturation, brightness, as covers' are kept.
    private var own: [(Double, Double, Double)] {
        switch self {
        case .day: return []
        case .dusk: return [(0.72, 0.62, 0.42), (0.80, 0.55, 0.62), (0.94, 0.56, 0.86), (0.69, 0.66, 0.36), (0.90, 0.58, 0.74), (0.03, 0.58, 0.96), (0.66, 0.70, 0.28), (0.76, 0.58, 0.52), (0.07, 0.50, 0.98)]
        case .ocean: return [(0.60, 0.78, 0.44), (0.55, 0.74, 0.70), (0.50, 0.56, 0.86), (0.62, 0.80, 0.34), (0.53, 0.70, 0.80), (0.47, 0.42, 0.92), (0.64, 0.82, 0.26), (0.57, 0.76, 0.58), (0.45, 0.34, 0.95)]
        case .forest: return [(0.40, 0.62, 0.34), (0.33, 0.56, 0.52), (0.22, 0.52, 0.76), (0.44, 0.66, 0.26), (0.28, 0.54, 0.60), (0.16, 0.48, 0.86), (0.47, 0.64, 0.22), (0.36, 0.58, 0.44), (0.13, 0.42, 0.92)]
        case .ember: return [(0.98, 0.74, 0.44), (0.02, 0.78, 0.78), (0.08, 0.74, 0.96), (0.94, 0.68, 0.32), (0.04, 0.80, 0.88), (0.12, 0.60, 0.98), (0.90, 0.60, 0.24), (0.00, 0.76, 0.60), (0.14, 0.44, 0.98)]
        case .orchid: return [(0.78, 0.58, 0.48), (0.86, 0.54, 0.74), (0.92, 0.40, 0.92), (0.74, 0.62, 0.36), (0.82, 0.52, 0.80), (0.97, 0.34, 0.96), (0.70, 0.60, 0.28), (0.84, 0.56, 0.60), (0.58, 0.40, 0.88)]
        case .sand: return [(0.08, 0.42, 0.50), (0.09, 0.40, 0.72), (0.11, 0.30, 0.92), (0.06, 0.46, 0.40), (0.10, 0.36, 0.82), (0.12, 0.22, 0.96), (0.02, 0.44, 0.32), (0.08, 0.42, 0.60), (0.54, 0.24, 0.78)]
        case .aurora: return [(0.66, 0.70, 0.34), (0.48, 0.66, 0.66), (0.40, 0.60, 0.86), (0.72, 0.64, 0.42), (0.44, 0.62, 0.78), (0.35, 0.48, 0.92), (0.69, 0.74, 0.24), (0.80, 0.56, 0.62), (0.52, 0.58, 0.82)]
        case .slate: return [(0.60, 0.26, 0.32), (0.58, 0.22, 0.50), (0.56, 0.16, 0.74), (0.62, 0.28, 0.24), (0.57, 0.20, 0.62), (0.55, 0.10, 0.86), (0.64, 0.30, 0.18), (0.59, 0.24, 0.42), (0.10, 0.16, 0.84)]
        }
    }

    /// The sets the day goes through, and the hour each is whole at.
    static let hours: [(hour: Double, colours: WallpaperColours)] = [(1, .slate), (6.5, .orchid), (9.5, .sand), (13, .ocean), (16, .forest), (18.5, .ember), (20, .dusk), (22.5, .aurora)]

    /// The colours at `date`. Following the day, each set passes evenly into
    /// the next: never a moment when it can be seen to change.
    func grid(at date: Date = Date(), calendar: Calendar = .current) -> [SIMD3<Double>] {
        guard self == .day else { return own.map { SIMD3($0.0, $0.1, $0.2) } }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
        let next = Self.hours.firstIndex { $0.hour > hour } ?? 0, last = (next + Self.hours.count - 1) % Self.hours.count
        let from = Self.hours[last], to = Self.hours[next]
        let span = (to.hour - from.hour + 24).truncatingRemainder(dividingBy: 24), gone = (hour - from.hour + 24).truncatingRemainder(dividingBy: 24)
        let eased = min(1, max(0, gone / max(0.01, span)))
        return zip(from.colours.grid(), to.colours.grid()).map { a, b in Self.between(a, b, eased) }
    }

    /// When following the day, how often to look at the clock.
    static let step: TimeInterval = 300

    /// The shorter way round the colours.
    private static func between(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> {
        var turn = b.x - a.x
        if turn > 0.5 { turn -= 1 } else if turn < -0.5 { turn += 1 }
        let hue = (a.x + turn * t + 1).truncatingRemainder(dividingBy: 1)
        return SIMD3(hue, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
    }
}
