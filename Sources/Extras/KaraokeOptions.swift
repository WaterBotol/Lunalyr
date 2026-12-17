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
    /// The lyric layout Text messages as karaoke: each line's whole bubble
    /// arrives ahead of its singing and is swept as it is sung.
    case textMessages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stage: return "Stage"
        case .neon: return "Neon"
        case .band: return "Band"
        case .scroll: return "Scroll"
        case .textMessages: return "Text messages"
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

/// What plays behind the karaoke lyrics.
enum KaraokeBackground: Equatable {
    /// The song's music video; while it has none, the drama compilations
    /// (`KaraokeDramas`); else the owner's wallpaper.
    case musicVideo
    /// Always the drama compilations (the owner's wallpaper when none will play).
    case dramas
    /// Videos from a folder the owner picked, muted, one after another.
    case myVideos
    /// Whatever wallpaper was chosen before.
    case wallpaper

    var key: String {
        switch self {
        case .musicVideo: return "musicVideo"
        case .dramas: return "dramas"
        case .myVideos: return "myVideos"
        case .wallpaper: return "wallpaper"
        }
    }

    init?(key: String) {
        switch key {
        case "musicVideo": self = .musicVideo
        case "dramas": self = .dramas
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
        /// Before 2.5: the scene drawn in code (city, rain, sea, aurora,
        /// highway), and "scene" as a background. The scenes were removed
        /// (the owner, 17 Dec 2026); read once to move to Music Video, then removed.
        static let legacyScene = "custom.karaoke.scene"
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
        /// Hear mics through this Mac: off by default.
        static let hearMics = "custom.karaoke.hearMics"
        /// Each pick's volume, echo, reverb and preset
        /// (`[KaraokeMicPick.id: KaraokeMicEffects]` as JSON).
        static let micEffects = "custom.karaoke.micEffects"
        // Cheer pad (`KaraokeCheer`).
        /// The Cheer pad's sound volume, 0…1: Off (0) until set.
        static let cheerVolume = "custom.karaoke.cheerVolume"
        /// Cheer when a score is 90 or more: off by default.
        static let cheerAuto = "custom.karaoke.cheerAuto"
        // Lyrics round 3 (KaraokeLyricOptions.swift).
        /// Readings › (`KaraokeReadingsMode`); absent follows Settings › Lyrics.
        static let readings = "custom.karaoke.readings"
        /// Where duet parts come from (`KaraokeDuetParts`).
        static let duetParts = "custom.karaoke.duetParts"
        /// The duet part's colour (`KaraokeRGB` as JSON); absent is coral.
        static let duetColour = "custom.karaoke.duetColour"
        /// Voice-lit lyrics while Scoring listens: on unless turned off.
        static let voiceLit = "custom.karaoke.voiceLit"
        /// Learn tunes while listening (`KaraokeTuneLearner`): on unless turned
        /// off (the owner, 3 Dec 2026). It never asks macOS for anything.
        static let learnTunes = "custom.karaoke.learnTunes"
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
    /// Hear the picked mics through this Mac's output, with their effects.
    /// Off by default; works with Scoring off too.
    @Published var hearMics: Bool { didSet { defaults.set(hearMics, forKey: Keys.hearMics) } }
    /// Each pick's monitoring settings, by `KaraokeMicPick.id`; a pick with
    /// none is at Off. Kept apart from the picks, so a slider moving doesn't
    /// look like a change of picks to scoring.
    @Published var micEffects: [String: KaraokeMicEffects] {
        didSet { Self.saveEffects(micEffects, to: defaults) }
    }
    // Cheer pad (`KaraokeCheer`): its sounds' volume (Off until set) and
    // the automatic cheer at 90 or more (off).
    @Published var cheerVolume: Double {
        didSet { defaults.set(min(max(cheerVolume, 0), 1), forKey: Keys.cheerVolume) }
    }
    @Published var cheerAuto: Bool { didSet { defaults.set(cheerAuto, forKey: Keys.cheerAuto) } }

    // MARK: Lyrics round 3: readings, duet parts, voice-lit

    /// Readings › as picked; nil follows Settings › Lyrics
    /// (`KaraokeReadingsMode.effective`).
    @Published var readings: KaraokeReadingsMode? {
        didSet { defaults.set(readings?.rawValue, forKey: Keys.readings) }
    }
    /// Where duet parts come from: the lyrics' own marks by default.
    @Published var duetParts: KaraokeDuetParts { didSet { defaults.set(duetParts.rawValue, forKey: Keys.duetParts) } }
    /// The duet part's sung colour, drawn exactly as picked; nil is coral.
    @Published var duetColour: KaraokeRGB? {
        didSet { defaults.set(duetColour.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.duetColour) }
    }
    /// The word being sung lights with the singer's voice while Scoring listens.
    @Published var voiceLit: Bool { didSet { defaults.set(voiceLit, forKey: Keys.voiceLit) } }
    /// Learn songs' tunes while they play, with Karaoke off too. Off by default.
    @Published var learnTunes: Bool { didSet { defaults.set(learnTunes, forKey: Keys.learnTunes) } }

    /// The duet colour in force.
    var duetSung: Color { (duetColour ?? .coral).color }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        look = defaults.string(forKey: Keys.look).flatMap(KaraokeLook.init(rawValue:)) ?? .stage
        title = defaults.string(forKey: Keys.title).flatMap(KaraokeTitleMode.init(rawValue:)) ?? .introThenCorner
        corner = defaults.string(forKey: Keys.titleCorner).flatMap(Corner.init(rawValue:)) ?? .topLeading
        // Never in the test host's own preferences, which are not the owner's.
        if !(AppRuntime.isUnitTesting && defaults === UserDefaults.standard) { Self.migrateScenes(defaults) }
        background = defaults.string(forKey: Keys.background).flatMap(KaraokeBackground.init(key:)) ?? .musicVideo
        videoFolder = defaults.string(forKey: Keys.videoFolder).map { URL(fileURLWithPath: $0, isDirectory: true) }
        screen = defaults.string(forKey: Keys.screen)
        screenDeclined = defaults.bool(forKey: Keys.screenDeclined)
        scoring = defaults.bool(forKey: Keys.scoring)
        // Never in the test host's own preferences, which are not the owner's.
        if !(AppRuntime.isUnitTesting && defaults === UserDefaults.standard) { Self.migrateMicrophones(defaults) }
        microphones = Self.loadMicrophones(defaults)
        usesLyricFont = defaults.bool(forKey: Keys.lyricFont)
        hearMics = defaults.bool(forKey: Keys.hearMics)
        micEffects = Self.loadEffects(defaults)
        let volume = defaults.double(forKey: Keys.cheerVolume)
        cheerVolume = volume.isFinite ? min(max(volume, 0), 1) : 0
        cheerAuto = defaults.bool(forKey: Keys.cheerAuto)
        readings = defaults.string(forKey: Keys.readings).flatMap(KaraokeReadingsMode.init(rawValue:))
        duetParts = defaults.string(forKey: Keys.duetParts).flatMap(KaraokeDuetParts.init(rawValue:)) ?? .fromLyrics
        duetColour = defaults.data(forKey: Keys.duetColour).flatMap { try? JSONDecoder().decode(KaraokeRGB.self, from: $0) }
        voiceLit = defaults.object(forKey: Keys.voiceLit) as? Bool ?? true
        learnTunes = defaults.object(forKey: Keys.learnTunes) as? Bool ?? true
    }

    // MARK: The drawn scenes, removed

    /// A stored "scene" background becomes Music Video (the default), and the
    /// scene's own key goes.
    static func migrateScenes(_ defaults: UserDefaults) {
        if defaults.string(forKey: Keys.background) == "scene" {
            defaults.set(KaraokeBackground.musicVideo.key, forKey: Keys.background)
        }
        if defaults.object(forKey: Keys.legacyScene) != nil { defaults.removeObject(forKey: Keys.legacyScene) }
    }

    // MARK: Hearing the mics

    /// A pick's monitoring settings (`fresh`, 70 %, when it has none).
    func effects(for pick: KaraokeMicPick) -> KaraokeMicEffects { micEffects[pick.id] ?? .fresh }

    func setEffects(_ effects: KaraokeMicEffects, for pick: KaraokeMicPick) {
        guard self.effects(for: pick) != effects else { return }
        // Only what differs from a fresh mic is kept, so Off is remembered.
        micEffects[pick.id] = effects == .fresh ? nil : effects
    }

    /// Adds a pick at the end (the next Mic number), unless it is picked.
    func addMicrophone(_ pick: KaraokeMicPick) {
        guard !microphones.contains(where: { $0.id == pick.id }) else { return }
        microphones.append(pick)
    }

    /// Removes a pick, and its effects with it.
    func removeMicrophone(id: String) {
        microphones.removeAll { $0.id == id }
        if micEffects[id] != nil { micEffects[id] = nil }
    }

    /// Renames a pick (blank: back to "Mic N").
    func renameMicrophone(id: String, to name: String) {
        guard let index = microphones.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let next: String? = trimmed.isEmpty ? nil : trimmed
        guard microphones[index].name != next else { return }
        microphones[index].name = next
    }

    /// The saved effects: none when nothing (or nothing readable) is saved,
    /// each field read on its own (`KaraokeMicEffects`).
    nonisolated static func loadEffects(_ defaults: UserDefaults) -> [String: KaraokeMicEffects] {
        guard let data = defaults.data(forKey: Keys.micEffects),
              let effects = try? JSONDecoder().decode([String: KaraokeMicEffects].self, from: data) else { return [:] }
        return effects
    }

    nonisolated static func saveEffects(_ effects: [String: KaraokeMicEffects], to defaults: UserDefaults) {
        if effects.isEmpty { defaults.removeObject(forKey: Keys.micEffects); return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(effects) { defaults.set(data, forKey: Keys.micEffects) }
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
