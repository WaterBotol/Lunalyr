import Combine
import simd
import SwiftUI
import XCTest
@testable import VersoCustom

/// Lunalyr as just a wallpaper (`WallpaperOnly`): it overrules, never
/// rewrites, and has nothing to do with the music unless told to.
@MainActor
final class WallpaperOnlyTests: XCTestCase {
    private func store() -> (UserDefaults, () -> Void) {
        let name = "LunalyrWallpaperOnly-\(UUID().uuidString)", defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    override func tearDown() { WallpaperOnly.shared.isOn = false; WallpaperOnly.shared.hearsMusic = false; WallpaperOnly.shared.frameRate = .balanced; super.tearDown() }

    func testItIsOffUntilChosenAndKeepsItsOwnChoices() {
        let (defaults, done) = store(); defer { done() }
        let first = WallpaperOnly(defaults: defaults)
        XCTAssertFalse(first.isOn); XCTAssertTrue(first.hearsMusic); XCTAssertEqual(first.frameRate, .balanced); XCTAssertEqual(first.colours, .day)
        XCTAssertTrue(WallpaperOnly.Keys.all.allSatisfy { defaults.object(forKey: $0) == nil }, "looking writes nothing")
        first.isOn = true; first.frameRate = .economical; first.colours = .ember; first.hearsMusic = false
        let again = WallpaperOnly(defaults: defaults)
        XCTAssertFalse(again.hearsMusic, "switched off, it stays off")
        XCTAssertTrue(again.isOn); XCTAssertEqual(again.frameRate, .economical); XCTAssertEqual(again.colours, .ember)
    }

    /// On and off again: not one other setting is different.
    func testNothingElseIsRewritten() throws {
        let scene = UISnapshotScene(player: .playing); defer { scene.tearDown() }
        let s = scene.settings, extras = scene.extras
        s.audioReactiveEnabled = true; s.animationRate = .smooth; s.lyricComposition = .book; s.backgroundMode = .musicVideo
        extras.showsMenuBarLine = true; extras.lyricsHidden = false
        let before = NSDictionary(dictionary: scene.defaults.dictionaryRepresentation())
        WallpaperOnly.shared.isOn = true; extras.setWallpaperOnly(true)
        XCTAssertFalse(extras.lyricsVisible); XCTAssertFalse(extras.lyricsVisibleInPreview)
        XCTAssertEqual(s.effectiveAnimationRate, .balanced)
        WallpaperOnly.shared.frameRate = .smooth
        XCTAssertEqual(s.effectiveAnimationRate, .smooth)
        WallpaperOnly.shared.isOn = false; extras.setWallpaperOnly(false)
        XCTAssertTrue(extras.lyricsVisible); XCTAssertEqual(s.effectiveAnimationRate, .smooth)
        XCTAssertEqual(NSDictionary(dictionary: scene.defaults.dictionaryRepresentation()), before)
    }

    /// Players open, play, change songs and say so: nothing is sent to them,
    /// macOS is asked nothing, and no song is known. Off, the song is back.
    func testNoPlayerIsAskedAnything() {
        let (defaults, done) = store(); defer { done() }
        let alone = WallpaperOnly(defaults: defaults), players = PlayerOptions(defaults: defaults)
        alone.isOn = true
        var services = NowPlayingServices.offline
        services.followedPlayers = alone.gate(players.playersPublisher, off: [])
        services.followsSystem = alone.gate(players.systemPublisher, off: false)
        let song = FakeMusicApp.Song(id: "1", name: "Paper Lanterns"), music = FakeMusicApp(); music.queue = [song]
        let harness = PlayerHarness(music: music, running: ["com.apple.Music", "com.spotify.client"], services: services)
        harness.permission.statuses["com.apple.Music"] = OSStatus(AppleEventCode.wouldRequireConsent)
        harness.start(promptsExplained: true)
        harness.postMusic(song, "Playing"); harness.scheduler.drain()
        harness.monitor.tick(); harness.monitor.refresh(); harness.scheduler.drain()
        XCTAssertNil(harness.monitor.current); XCTAssertNil(harness.monitor.resyncInterval); XCTAssertFalse(harness.monitor.followsSystem)
        XCTAssertTrue(harness.permission.requests.isEmpty, "macOS is not even asked what it would say")
        XCTAssertTrue(harness.players.sent.isEmpty)
        harness.permission.statuses["com.apple.Music"] = noErr
        alone.isOn = false; harness.scheduler.drain()
        harness.postMusic(song, "Playing"); harness.scheduler.drain()
        XCTAssertNotNil(harness.monitor.current, "turned off, the music is followed as before")
    }

    /// It listens as its own switch says (on to begin with), whatever the other says.
    func testItListensByItsOwnSwitch() {
        let scene = UISnapshotScene(player: .playing); defer { scene.tearDown() }
        let (defaults, done) = store(); defer { done() }
        let alone = WallpaperOnly(defaults: defaults), s = scene.settings
        func hears() -> Bool { AudioCapturePreferences.current(s, extras: scene.extras, alone: alone).enabled }
        s.audioReactiveEnabled = true
        XCTAssertTrue(hears()); alone.isOn = true; XCTAssertTrue(hears())
        alone.hearsMusic = false; XCTAssertFalse(hears()); alone.hearsMusic = true
        s.audioReactiveEnabled = false; XCTAssertTrue(hears()); alone.isOn = false; XCTAssertFalse(hears())
    }

    /// Every set has a cover's nine colours, not grey; following the day
    /// they never jump, and midnight is like any other minute.
    func testTheColours() {
        for colours in WallpaperColours.allCases where colours != .day {
            let grid = colours.grid(); XCTAssertEqual(grid.count, 9, colours.title)
            XCTAssertGreaterThan(grid.map(\.z).max()! - grid.map(\.z).min()!, 0.35, "\(colours.title): deep and light")
            for c in grid { XCTAssertTrue((0...1).contains(c.x) && (0...1).contains(c.y) && (0...1).contains(c.z)) }
        }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25))!
        func rgb(_ minute: Int) -> [SIMD3<Float>] { AlbumWallpaperPalette(grid: WallpaperColours.day.grid(at: start.addingTimeInterval(Double(minute) * 60), calendar: calendar)).artworkStops }
        for minute in stride(from: 0, to: 1440, by: 5) {
            let apart = zip(rgb(minute), rgb(minute + 5)).map { a, b in abs(a - b).max() }.max()!
            XCTAssertLessThan(apart, 0.09, "at \(minute / 60):\(minute % 60)")
        }
        XCTAssertNotEqual(rgb(9 * 60 + 30), rgb(20 * 60))
    }

    /// No song, no step about one: Settings leaves out This song.
    func testSettingsLeavesOutTheSong() {
        XCTAssertEqual(SettingsPlace.rows(alone: true).map(\.title), ["Look", "App", "Advanced"])
        XCTAssertEqual(SettingsPlace.rows(alone: false), SettingsPlace.rows)
        XCTAssertFalse(BackgroundChoice.aloneScenes.contains(.scene(.perSong)))
        XCTAssertFalse(BackgroundChoice.alonePlain.contains(.mode(.musicVideo)))
    }

    /// The first welcome asks which. Just wallpapers: a background and the
    /// moon, no page about music, no player looked at, nothing asked; and the
    /// other answer brings the whole of it back.
    func testTheFirstWelcomeAsksWhich() {
        let (defaults, done) = store(); defer { done() }
        let alone = WallpaperOnly(defaults: defaults), rig = OnboardingRig(); defer { rig.tearDown() }
        let flow = OnboardingFlow(models: rig.models, firstRun: true, steps: OnboardingFlow.new, alone: alone, defaults: rig.defaults)
        flow.advance()
        XCTAssertEqual(flow.step, .purpose); XCTAssertEqual(flow.steps, [.welcome, .purpose, .permissions, .look, .discord, .menuBar])
        flow.choose(justWallpapers: true)
        XCTAssertTrue(alone.isOn); XCTAssertEqual(flow.steps, [.welcome, .purpose, .wallpaper, .menuBar])
        flow.choose(justWallpapers: false)
        XCTAssertFalse(alone.isOn); XCTAssertEqual(flow.steps, OnboardingFlow.new)
        flow.choose(justWallpapers: true)
        while !flow.isLastStep { flow.advance() }
        rig.harness.scheduler.drain()
        XCTAssertTrue(rig.harness.permission.requests.isEmpty); XCTAssertTrue(rig.harness.players.sent.isEmpty)
        XCTAssertTrue(rig.harness.monitor.runningPlayers.isEmpty, "no player was even looked for")
    }

    /// Everyone else keeps the welcome there was: no such question, and nothing turned on.
    func testNobodyElseIsAsked() {
        XCTAssertFalse(OnboardingFlow.usual.contains(.purpose)); XCTAssertEqual(OnboardingRevision.current, 3)
        XCTAssertEqual(OnboardingFlow.lyricsAfterAll, [.permissions, .look, .discord, .menuBar])
        let (defaults, done) = store(); defer { done() }
        XCTAssertFalse(WallpaperOnly(defaults: defaults).skippedLyrics)
    }
}
