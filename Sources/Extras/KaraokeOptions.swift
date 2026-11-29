import AppKit
import Combine
import SwiftUI

// MARK: - Karaoke mode's own settings
//
// What the menu-bar panel offers while Karaoke is on (work/karaoke-mode-
// renders/round2/README.md): the layout, the title, the background, the
// full-screen display and scoring. Kept app-wide, like the Karaoke switch.

/// How the karaoke lyrics are set.
enum KaraokeLook: String, CaseIterable, Identifiable {
    /// Two rows in the lower third, staggered (karaoke rooms).
    case stage
    /// Two centred rows of white outlined letters that light up with a glow.
    case neon
    /// The line being sung centred on a dark band along the foot, the next
    /// one smaller under it (sing-along players).
    case band
    /// The line being sung large on the left, the one before above and the
    /// next two below, rolling up.
    case scroll

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stage: return "Stage"
        case .neon: return "Neon"
        case .band: return "Band"
        case .scroll: return "Scroll"
        }
    }
}

/// Where the song's title goes in Karaoke mode.
enum KaraokeTitleMode: String, CaseIterable, Identifiable {
    case introThenCorner
    case introOnly
    case cornerOnly
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .introThenCorner: return "Intro, then corner"
        case .introOnly: return "Intro only"
        case .cornerOnly: return "Corner only"
        case .off: return "Off"
        }
    }

    var intro: Bool { self == .introThenCorner || self == .introOnly }
    var corner: Bool { self == .introThenCorner || self == .cornerOnly }
}

/// A scene drawn in code, for a song with no music video. Nothing licensed:
/// stock footage may not be passed on inside a wallpaper app (research,
/// round2/research-fullscreen-footage.md).
enum KaraokeScene: String, CaseIterable, Identifiable {
    case city, rain, sea, aurora, highway

    var id: String { rawValue }

    var title: String {
        switch self {
        case .city: return "City at Night"
        case .rain: return "Rain on Glass"
        case .sea: return "Sunset Sea"
        case .aurora: return "Aurora"
        case .highway: return "Highway"
        }
    }
}

/// What plays behind the karaoke lyrics.
enum KaraokeBackground: Equatable {
    /// The song's music video; a scene while it has none.
    case musicVideo
    /// Always the scene.
    case scene
    /// Videos from a folder the owner picked, muted, one after another.
    case myVideos
    /// Whatever wallpaper was chosen before.
    case wallpaper

    var key: String {
        switch self {
        case .musicVideo: return "musicVideo"
        case .scene: return "scene"
        case .myVideos: return "myVideos"
        case .wallpaper: return "wallpaper"
        }
    }

    init?(key: String) {
        switch key {
        case "musicVideo": self = .musicVideo
        case "scene": self = .scene
        case "myVideos": self = .myVideos
        case "wallpaper": self = .wallpaper
        default: return nil
        }
    }
}

@MainActor
final class KaraokeOptions: ObservableObject {
    static let shared = KaraokeOptions()

    enum Keys {
        static let look = "custom.karaoke.look"
        static let title = "custom.karaoke.title"
        static let titleCorner = "custom.karaoke.titleCorner"
        static let background = "custom.karaoke.background"
        static let scene = "custom.karaoke.scene"
        static let videoFolder = "custom.karaoke.videoFolder"
        /// The display the karaoke screen covers (its UUID), or none.
        static let screen = "custom.karaoke.screen"
        /// The owner turned the karaoke screen off on purpose: no display
        /// is covered by itself again until Karaoke is next turned on.
        static let screenDeclined = "custom.karaoke.screenDeclined"
        static let scoring = "custom.karaoke.scoring"
        /// The picked microphones (`[KaraokeMicPick]` as JSON).
        static let microphones = "custom.karaoke.microphones"
        /// Before round 3: one input device's UID, absent for the system
        /// input. Read once to migrate to `microphones`, then removed.
        static let legacyMicrophone = "custom.karaoke.microphone"
        /// The karaoke typeface (`KaraokeFont`), or the lyric font.
        static let lyricFont = "custom.karaoke.lyricFont"
    }

    enum Corner: String, CaseIterable, Identifiable {
        case topLeading, topTrailing
        var id: String { rawValue }
        var title: String { self == .topLeading ? "Top Left" : "Top Right" }
    }

    private let defaults: UserDefaults

    @Published var look: KaraokeLook { didSet { defaults.set(look.rawValue, forKey: Keys.look) } }
    @Published var title: KaraokeTitleMode { didSet { defaults.set(title.rawValue, forKey: Keys.title) } }
    @Published var corner: Corner { didSet { defaults.set(corner.rawValue, forKey: Keys.titleCorner) } }
    @Published var background: KaraokeBackground { didSet { defaults.set(background.key, forKey: Keys.background) } }
    @Published var scene: KaraokeScene { didSet { defaults.set(scene.rawValue, forKey: Keys.scene) } }
    /// A security-scoped bookmark is not needed (not sandboxed): the path.
    @Published var videoFolder: URL? {
        didSet { defaults.set(videoFolder?.path, forKey: Keys.videoFolder) }
    }
    /// The display the karaoke screen covers while a music video is on
    /// (`CGDisplayCreateUUIDFromDisplayID`), or nil for none.
    @Published var screen: String? {
        didSet { defaults.set(screen, forKey: Keys.screen) }
    }
    @Published var screenDeclined: Bool { didSet { defaults.set(screenDeclined, forKey: Keys.screenDeclined) } }
    @Published var scoring: Bool { didSet { defaults.set(scoring, forKey: Keys.scoring) } }
    /// The lyric font in place of karaoke's own (`KaraokeFont`).
    @Published var usesLyricFont: Bool { didSet { defaults.set(usesLyricFont, forKey: Keys.lyricFont) } }
    /// The microphones scoring listens to, each picked beforehand, in Mic
    /// order (Mic 1 first). None picked: scoring doesn't listen.
    @Published var microphones: [KaraokeMicPick] {
        didSet { Self.save(microphones, to: defaults) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        look = defaults.string(forKey: Keys.look).flatMap(KaraokeLook.init(rawValue:)) ?? .stage
        title = defaults.string(forKey: Keys.title).flatMap(KaraokeTitleMode.init(rawValue:)) ?? .introThenCorner
        corner = defaults.string(forKey: Keys.titleCorner).flatMap(Corner.init(rawValue:)) ?? .topLeading
        background = defaults.string(forKey: Keys.background).flatMap(KaraokeBackground.init(key:)) ?? .musicVideo
        scene = defaults.string(forKey: Keys.scene).flatMap(KaraokeScene.init(rawValue:)) ?? .city
        videoFolder = defaults.string(forKey: Keys.videoFolder).map { URL(fileURLWithPath: $0, isDirectory: true) }
        screen = defaults.string(forKey: Keys.screen)
        screenDeclined = defaults.bool(forKey: Keys.screenDeclined)
        scoring = defaults.bool(forKey: Keys.scoring)
        // Never in the test host's own preferences, which are not the owner's.
        if !(AppRuntime.isUnitTesting && defaults === UserDefaults.standard) { Self.migrateMicrophones(defaults) }
        microphones = Self.loadMicrophones(defaults)
        usesLyricFont = defaults.bool(forKey: Keys.lyricFont)
    }

    // MARK: Microphones

    /// The saved picks: none when nothing (or nothing readable) is saved.
    nonisolated static func loadMicrophones(_ defaults: UserDefaults) -> [KaraokeMicPick] {
        guard let data = defaults.data(forKey: Keys.microphones),
              let picks = try? JSONDecoder().decode([KaraokeMicPick].self, from: data) else { return [] }
        return KaraokeMicPick.unique(picks)
    }

    nonisolated static func save(_ picks: [KaraokeMicPick], to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(picks) { defaults.set(data, forKey: Keys.microphones) }
    }

    /// Once: the single microphone of before becomes the first pick. A UID
    /// becomes `[KaraokeMicPick(uid: uid)]` (the whole device); none (the
    /// system input, which is gone) becomes no pick, so scoring asks for one.
    /// Picks already saved are kept. The old key is removed.
    nonisolated static func migrateMicrophones(_ defaults: UserDefaults) {
        guard defaults.object(forKey: Keys.legacyMicrophone) != nil else { return }
        if defaults.object(forKey: Keys.microphones) == nil {
            let uid = defaults.string(forKey: Keys.legacyMicrophone).flatMap { $0.isEmpty ? nil : $0 }
            save(uid.map { [KaraokeMicPick(uid: $0)] } ?? [], to: defaults)
        }
        defaults.removeObject(forKey: Keys.legacyMicrophone)
    }
}
