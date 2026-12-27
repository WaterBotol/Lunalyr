import Combine
import SwiftUI
@testable import VersoCustom

/// The menu-bar panel in each state it shows. Owned by the menu-bar
/// builder; see UISnapshotTests.swift for how to add a case. Every case is
/// also held under the panel's height budget by
/// `MenuBarTests.testEveryPanelStateFitsTheHeightBudget`.
@MainActor
extension UISnapshotCatalogue {
    static var menuBar: [UISnapshotCase] {
        let contrast: [UISnapshotRenderer.Look] = [.lightContrast, .darkContrast]
        return [
            // The states gui/spec.md §9 asks for.
            UISnapshotCase("menu-bar/karaoke", note: "Karaoke on: its own settings in the middle of the panel",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.extras.karaoke = true
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/karaoke-scoring", note: "Karaoke with Scoring on and two microphones picked",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.extras.karaoke = true
                           }, view: { scene in
                               menuBarPanel(scene).environment(\.karaokeOptions, KaraokeControlsFixture.options(scene, scoring: true))
                           }),
            UISnapshotCase("menu-bar/wallpaper-only", note: "Wallpaper only: the background, its colours and the way back to lyrics",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .notRunning,
                           prepare: { scene in WallpaperOnly.shared.isOn = true; scene.extras.setWallpaperOnly(true); scene.settings.scene = .album(.flock) }, view: menuBarPanel),
            UISnapshotCase("menu-bar/idle", note: "Music open, nothing playing (SPEC 7: menu-panel-nothing-playing)",
                           chrome: .menuBarPanel, size: .menuBarPanel,
                           prepare: { chooseMatched($0) }, view: menuBarPanel),
            UISnapshotCase("menu-bar/not-running", note: "no player open", chrome: .menuBarPanel, size: .menuBarPanel,
                           player: .notRunning, view: menuBarPanel),
            UISnapshotCase("menu-bar/spec", note: "a song playing, Matched chosen (SPEC 7: menu-panel)",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/playing", note: "a song playing, a line being sung, the song 0.25 s earlier",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.setSongOffset(0.25)
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/paused", note: "music and wallpaper paused", chrome: .menuBarPanel, size: .menuBarPanel,
                           player: .paused,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.extras.wallpaperPaused = true
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/airplay", note: "an iPhone AirPlaying to the Mac while Music is paused: the source named, the transport off",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .paused,
                           prepare: { scene in
                               scene.harness.monitor.receiveSystem(SystemNowPlaying(
                                   title: "Encore", artist: "YOASOBI", album: "THE BOOK", duration: 271.44, elapsed: 63,
                                   timestamp: Date().timeIntervalSince1970, rate: 1, playing: true,
                                   client: SystemNowPlaying.airPlayReceiver, parent: nil, name: "Music",
                                   identifier: "776", artworkKey: nil), artwork: nil)
                               scene.lyricNow = menuBarSinging
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/denied", note: "Music refused in Automation", chrome: .menuBarPanel, size: .menuBarPanel,
                           player: .denied, view: menuBarPanel),
            UISnapshotCase("menu-bar/needs-consent", note: "macOS hasn't asked about Music yet", chrome: .menuBarPanel,
                           size: .menuBarPanel, player: .needsConsent, view: menuBarPanel),
            UISnapshotCase("menu-bar/visualiser-audio", note: "Visualisers with System audio on: the scene picker",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.settings.backgroundMode = .visualizer
                               scene.settings.audioVisualizerStyle = .starTrails
                               scene.settings.audioReactiveEnabled = true
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/audio-attention", note: "System audio failing: the warning and its fixes",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.audioNeedsAttention()
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/mirroring", note: "lyrics hidden while mirroring, asked the first time",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.hideLyricsForMirroring()
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/power-saving", note: "Low Power Mode drawing Line patterns instead of GPU effects",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.settings.backgroundMode = .shader
                               scene.settings.lowPowerModeOverride = true; scene.settings.respectLowPower = true
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/contrast", note: "Increase Contrast, a song playing", chrome: .menuBarPanel,
                           size: .menuBarPanel, looks: contrast, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.setSongOffset(0.25)
                           }, view: menuBarPanel),

            // Further states the panel draws.
            UISnapshotCase("menu-bar/contrast-statuses", note: "Increase Contrast, Music refused and power saving",
                           chrome: .menuBarPanel, size: .menuBarPanel, looks: contrast, player: .denied,
                           prepare: { scene in
                               scene.settings.backgroundMode = .visualizer
                               scene.settings.lowPowerModeOverride = true; scene.settings.respectLowPower = true
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/mirroring-answered", note: "lyrics hidden while mirroring, after the question",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.hideLyricsForMirroring(asked: true)
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/lyrics-hidden", note: "lyrics hidden by the person: the panel doesn't quote them",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.extras.lyricsHidden = true
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/shortcuts", note: "global shortcuts on: each tile shows its keys",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.extras.shortcutsEnabled = true
                               scene.hotkeys.setEnabled(true)
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/looking-for-lyrics", note: "a new song, lyrics being looked up",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { $0.lyricNow = LyricNow(isLoading: true) }, view: menuBarPanel),
            UISnapshotCase("menu-bar/no-synced-lyrics", note: "the lookup found no timed lyrics",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { $0.lyricNow = LyricNow(notFound: true) }, view: menuBarPanel),
            UISnapshotCase("menu-bar/between-lines", note: "an instrumental break: a note between lines",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { $0.lyricNow = LyricNow(next: "We were never meant to stay", source: "LRCLIB",
                                                             precision: "Word by word") }, view: menuBarPanel),
            UISnapshotCase("menu-bar/two-statuses", note: "four statuses raised: the panel shows the first two",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .denied,
                           prepare: { scene in
                               scene.settings.backgroundMode = .shader
                               scene.settings.lowPowerModeOverride = true; scene.settings.respectLowPower = true
                               scene.hideLyricsForMirroring()
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/update-available", note: "the daily check found an update: the row at the top",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               scene.lyricNow = menuBarSinging
                               scene.updates.receive(.found(version: "2.1.0", userInitiated: false, sparkleShowsIt: false))
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/update-and-statuses", note: "an update waiting, with two statuses raised",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .denied,
                           prepare: { scene in
                               scene.settings.backgroundMode = .shader
                               scene.settings.lowPowerModeOverride = true; scene.settings.respectLowPower = true
                               scene.updates.receive(.found(version: "2.1.0", userInitiated: false, sparkleShowsIt: false))
                           }, view: menuBarPanel),
            UISnapshotCase("menu-bar/busiest", note: "the tallest: two statuses, the scene picker, a paused wallpaper",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .needsConsent,
                           prepare: { scene in
                               scene.audioNeedsAttention()
                               scene.settings.audioVisualizerStyle = .wavefieldSphere
                               scene.extras.wallpaperPaused = true
                               scene.hideLyricsForMirroring()
                           }, view: menuBarPanel),
        ]
    }

    /// The line being sung in the playing states.
    static let menuBarSinging = LyricNow(line: "Static on the radio, gold across the bay", next: "We were never meant to stay",
                                  source: "LRCLIB", precision: "Word by word")

    static func menuBarPanel(_ scene: UISnapshotScene) -> some View {
        MenuBarView()
    }

    /// The scene's Looks, over its own settings and suite.
    /// The scene is kept with its store, so its address is never reused.
    private static var sceneLooks: [ObjectIdentifier: (scene: UISnapshotScene, store: LookStore)] = [:]

    static func looks(for scene: UISnapshotScene) -> LookStore {
        let key = ObjectIdentifier(scene)
        if let entry = sceneLooks[key] { return entry.store }
        let store = LookStore(defaults: scene.defaults, settings: scene.settings, highlights: scene.models.highlightColours)
        sceneLooks[key] = (scene, store)
        return store
    }

    /// Matched chosen, as the final mock-ups show it.
    static func chooseMatched(_ scene: UISnapshotScene) {
        looks(for: scene).apply(Look.builtIns[0])
    }
}

// MARK: - Karaoke Controls

/// The Karaoke Controls window (Sources/UI/Karaoke), drawn from isolated
/// options, ranking, levels and devices: nothing real is listed or opened.
@MainActor
extension UISnapshotCatalogue {
    static var karaokeControls: [UISnapshotCase] {
        let window = UISnapshotCase.Chrome.window(styleMask: KaraokeControlsWindowController.styleMask,
                                                   configure: KaraokeControlsWindowController.configure)
        let size = UISnapshotCase.Size.frame(KaraokeControlsWindowController.contentSize)
        return [
            UISnapshotCase("karaoke-controls/effects", note: "Hear mics and learning tunes on: Lead with Hall, Alto at the defaults; the month's top five",
                           chrome: window, size: size, looks: [.dark, .light], player: .playing,
                           prepare: { $0.extras.karaoke = true },
                           view: { scene in KaraokeControlsView(sources: KaraokeControlsFixture.sources(scene, hearMics: true)) }),
            UISnapshotCase("karaoke-controls/effects-off", note: "Hear mics off (the default): the effects dimmed",
                           chrome: window, size: size, looks: [.dark], player: .playing,
                           prepare: { $0.extras.karaoke = true },
                           view: { scene in KaraokeControlsView(sources: KaraokeControlsFixture.sources(scene, hearMics: false)) }),
            UISnapshotCase("karaoke-controls/finding-chart", note: "Find Chart on USDB clicked: waiting for the chart's text",
                           chrome: window, size: size, looks: [.dark, .light], player: .playing,
                           prepare: { $0.extras.karaoke = true },
                           view: { scene in
                               KaraokeControlsView(sources: KaraokeControlsFixture.sources(
                                   scene, hearMics: false, finding: .init(title: "City Lights", artist: "Lunar Tides")))
                           }),
            UISnapshotCase("karaoke-controls/empty", note: "No microphone picked, no scores yet",
                           chrome: window, size: size, looks: [.dark, .light], player: .playing,
                           prepare: { $0.extras.karaoke = true },
                           view: { scene in
                               KaraokeControlsView(sources: KaraokeControlsFixture.sources(scene, hearMics: false, picks: false))
                           }),
        ]
    }
}

/// Made-up mics, devices, displays and scores for the Karaoke cases.
@MainActor
enum KaraokeControlsFixture {
    static let lead = KaraokeMicPick(uid: "fixture-usb-mic", name: "Lead", device: "Shure MV7")
    static let alto = KaraokeMicPick(uid: "fixture-interface", channel: 1, name: "Alto", device: "Scarlett 4i4")
    static let devices = [KaraokeInputDevice(uid: "fixture-usb-mic", name: "Shure MV7", channels: 1, transport: .usb),
                          KaraokeInputDevice(uid: "fixture-built-in", name: "MacBook Air Microphone", channels: 1,
                                             transport: .builtIn),
                          KaraokeInputDevice(uid: "fixture-interface", name: "Scarlett 4i4", channels: 4, transport: .usb)]
    static let displays = [KaraokeScreen.Display(uuid: "fixture-laptop", id: 1, name: "Built-in Retina Display", builtIn: true),
                           KaraokeScreen.Display(uuid: "fixture-tv", id: 2, name: "LG TV", builtIn: false)]
    /// Sat 28 Nov 2026, 9 pm in London.
    static let now = Date(timeIntervalSince1970: 1_795_900_000)

    static func options(_ scene: UISnapshotScene, scoring: Bool = true, hearMics: Bool = false,
                        picks: Bool = true) -> KaraokeOptions {
        let options = KaraokeOptions(defaults: scene.defaults)
        options.scoring = scoring
        options.screen = "fixture-tv"
        options.learnTunes = hearMics
        if picks {
            options.microphones = [lead, alto]
            options.hearMics = hearMics
            if hearMics {
                options.setEffects(KaraokeMicEffects(volume: 0.7, echo: 0.2, reverb: 0.35, preset: .hall), for: lead)
            }
        }
        return options
    }

    static func sources(_ scene: UISnapshotScene, hearMics: Bool, picks: Bool = true,
                        finding: KaraokeControlsSources.Song? = nil) -> KaraokeControlsSources {
        let options = options(scene, hearMics: hearMics, picks: picks)
        var clock = now
        let ranking = KaraokeRanking(defaults: nil, now: { clock })
        var newest: UUID?
        if picks {
            @discardableResult
            func add(_ score: Int, _ title: String, _ singers: [String], hoursAgo: Double) -> KaraokeRankingEntry {
                ranking.add(score: score, title: title, artist: "Lunar Tides", singers: singers,
                            date: now.addingTimeInterval(-hoursAgo * 3600))
            }
            add(98, "Neon Harbour", ["Alto"], hoursAgo: 7 * 24)
            add(97, "Midnight Ferry", ["Lead", "Alto"], hoursAgo: 7 * 24 - 1)
            add(91, "Static Bloom", ["Alto"], hoursAgo: 20 * 24)
            add(88, "Harbour Lights", ["Bass"], hoursAgo: 12 * 24)
            clock = now.addingTimeInterval(-3 * 3600)
            ranking.startTonight()
            clock = now
            add(94, "Paper Moon Radio", ["Lead", "Alto"], hoursAgo: 1)
            newest = add(96, "City Lights", ["Lead", "Alto"], hoursAgo: 0.1).id
        }
        let levels = KaraokeMicLevels(levels: picks ? [lead.id: 0.072, alto.id: 0.0133] : [:])
        let monitor = KaraokeMonitor(hearMics: { false }, karaoke: { false }, picks: { [] }, effects: { [:] },
                                     makeChain: { _ in KaraokeSilentChain() })
        return KaraokeControlsSources(options: options, ranking: ranking, monitor: monitor, levels: levels,
                                      initialStatus: picks ? .listening : .noMicrophone,
                                      status: Empty().eraseToAnyPublisher(),
                                      newest: Just(newest).eraseToAnyPublisher(),
                                      devices: { devices }, displays: { displays }, chooseDisplay: { _ in },
                                      learning: Just(hearMics ? .listening : .off).eraseToAnyPublisher(),
                                      finding: finding,
                                      now: { now }, locale: Locale(identifier: "en_GB"),
                                      timeZone: TimeZone(identifier: "Europe/London") ?? .gmt)
    }
}
