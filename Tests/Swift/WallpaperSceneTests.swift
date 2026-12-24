import XCTest
@testable import VersoCustom

/// The one list of visualisers: the album scenes and the sound scenes.
@MainActor
final class WallpaperSceneTests: XCTestCase {
    private func settings(_ stored: [String: Any] = [:]) -> VersoCustom.Settings {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WallpaperScene")
        for (key, value) in stored { defaults.set(value, forKey: key) }
        return VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
    }

    func testEverySceneIsListedOnceAndChoosingOneShowsIt() {
        XCTAssertEqual(WallpaperScene.all.count, 1 + 12 + 8); XCTAssertEqual(Set(WallpaperScene.all.map(\.id)).count, WallpaperScene.all.count)
        XCTAssertEqual(Set(WallpaperScene.all.map(\.title)).count, WallpaperScene.all.count, "no two of a name")
        let s = settings()
        for scene in WallpaperScene.all {
            s.scene = scene
            XCTAssertEqual(s.scene, scene); XCTAssertEqual(s.backgroundMode.listed, .visualizer); XCTAssertFalse(scene.detail.isEmpty)
        }
    }

    /// Whoever had a removed one gets its nearest, never a blank or a surprise.
    func testRemovedScenesGiveWayToTheirNearest() {
        for (old, new) in [("silk", AudioVisualizerStyle.aurora), ("wavefieldOriginal", .wavefield), ("wavecore", .tunnel), ("light3D", .wavefieldSphere), ("colourStrata", .overprint), ("starTrails", .starTrails)] {
            XCTAssertEqual(settings(["custom.visualizerStyle": old]).audioVisualizerStyle, new, old)
        }
        for old in ["plasma", "kaleido", "aurora", "fractal", "warp", "silk", "mirror", "rings", "vortex", "orbit", "strata", "curtains", "ribbons", "prism", "tidal"] {
            XCTAssertNotNil(settings(["shaderStyle": old]).shaderStyle, old)
        }
        XCTAssertNil(settings(["shaderStyle": ShippedDefaults.automatic]).shaderStyle, "a new one each song stays")
        XCTAssertEqual(settings(["shaderStyle": "nebula"]).shaderStyle, .nebula)
    }

    func testBothKindsHearTheMusic() {
        XCTAssertTrue(AudioCaptureGate.visualiserChosen(.shader, fallback: .pattern)); XCTAssertTrue(AudioCaptureGate.visualiserChosen(.visualizer, fallback: .pattern))
        XCTAssertTrue(AudioCaptureGate.visualiserChosen(.musicVideo, fallback: .shader)); XCTAssertFalse(AudioCaptureGate.visualiserChosen(.pattern, fallback: .shader))
    }

    /// The music a scene gets is held to 0...1 at any sensitivity, and its beats go when calm.
    func testTheMusicIsBoundedAndCalmTakesTheBeats() {
        typealias Music = ShaderBackgroundRenderer.Music
        XCTAssertEqual(MemoryLayout<Music>.stride, 32, "WLMusic")
        var audio = AudioSnapshot(); audio.bass = 4; audio.mid = .nan; audio.treble = 0.5; audio.level = 1
        audio.sound.kickRing[0] = SoundOnset(time: 99.95, strength: 1); audio.sound.kickOnsets = 1; audio.sound.kickTime = 99.95
        let loud = Music(audio, at: 100, sensitivity: 3, response: .init())
        for value in [loud.bass, loud.mid, loud.treble, loud.level, loud.kick, loud.hat] { XCTAssertTrue((0...1).contains(value)) }
        XCTAssertGreaterThan(loud.kick, 0.2)
        let calm = Music(audio, at: 100, sensitivity: 3, response: .init(reduceMotion: true))
        XCTAssertEqual(calm.kick, 0); XCTAssertLessThan(calm.treble, loud.treble)
        XCTAssertEqual(Music().bass, 0)
    }
}
