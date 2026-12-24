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
        XCTAssertEqual(WallpaperScene.all.count, 1 + 11 + 8); XCTAssertEqual(Set(WallpaperScene.all.map(\.id)).count, WallpaperScene.all.count)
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
        for old in ["plasma", "kaleido", "aurora", "fractal", "warp", "silk", "mirror", "rings", "vortex", "orbit", "strata", "curtains", "ribbons", "prism", "tidal", "galaxy", "clouds", "bubbles", "liquid", "voronoi", "orbs", "helix"] {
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

    /// A quiet high note shows as plainly as a loud low one, a held one
    /// settles back, and nothing leaves its range.
    func testEachBandIsHeardAgainstItself() {
        var sound = SceneSound()
        func play(_ seconds: Double, from start: Double, _ level: (Int) -> Float) {
            for i in 0..<Int(seconds * 60) {
                var now = AudioSnapshot(); now.level = 0.7
                for band in now.bands.indices { now.bands[band] = level(band) }
                sound.advance(now, clock: start + Double(i) / 60, time: start + Double(i) / 60)
            }
        }
        play(6, from: 0) { $0 == 4 ? 0.9 : $0 == 50 ? 0.05 : 0.02 }
        let held = sound.spectrum[4]
        play(0.15, from: 6) { $0 == 4 ? 0.9 : $0 == 50 ? 0.2 : 0.02 }
        XCTAssertGreaterThan(sound.spectrum[50], 0.7, "a quiet note that starts")
        XCTAssertLessThan(held, 0.6, "a loud one that only goes on")
        XCTAssertTrue(sound.spectrum.allSatisfy { (0...1.2).contains($0) })
    }

    /// The history goes back in time row by row, at one pace whatever the
    /// frame rate, and hits keep their ages.
    func testTheHistoryRunsAtOnePace() {
        func rows(_ fps: Double) -> Int { var sound = SceneSound(); for i in 0...Int(fps * 2) { sound.advance(nil, clock: 0, time: Double(i) / fps) }; return sound.row }
        XCTAssertEqual(rows(60), rows(30), accuracy: 1); XCTAssertEqual(rows(60), 80, accuracy: 1)
        var sound = SceneSound(), now = AudioSnapshot(); now.level = 0.7; now.sound.kickRing[0] = SoundOnset(time: 9.8, strength: 0.6); now.sound.snareRing[0] = SoundOnset(time: 9.5, strength: 1)
        sound.advance(now, clock: 10, time: 1)
        XCTAssertEqual(sound.newest[0].x, 0.2, accuracy: 0.001); XCTAssertEqual(sound.newest[8].x, 0.5, accuracy: 0.001); XCTAssertEqual(sound.newest[8].z, 1)
        sound.advance(now, clock: 10.02, time: 1.02, calm: true)
        XCTAssertTrue(sound.newest.dropFirst().allSatisfy { $0.y == 0 }, "calm: no beats")
    }

    /// The shader's own layout (`WLSound`, `Plate`).
    func testTheShaderReadsWhatIsWritten() {
        XCTAssertEqual(SceneSound.floats, 64 + 256 + 24 * 4 + 4 + 160 * 64); XCTAssertEqual(MemoryLayout<SceneSand.Plate>.stride, 48)
        var sound = SceneSound(); sound.advance(nil, clock: 0, time: 3)
        var written = [Float](repeating: -9, count: SceneSound.floats); written.withUnsafeMutableBufferPointer { sound.write(to: $0.baseAddress!) }
        XCTAssertFalse(written.contains(-9)); XCTAssertEqual(written[5], sound.spectrum[5]); XCTAssertEqual(written[64 + 256 + 96 + 1], Float(sound.row))
    }
}
