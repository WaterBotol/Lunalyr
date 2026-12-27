import Metal
import simd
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
        XCTAssertEqual(WallpaperScene.all.count, 1 + 35 + 8); XCTAssertEqual(Set(WallpaperScene.all.map(\.id)).count, WallpaperScene.all.count)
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
        func hear(calm: Bool) -> (top: Music, sound: SceneSound) {
            var sound = SceneSound(), top = Music()
            for i in 0..<240 {
                let time = 100 + Double(i) / 60; var now = AudioSnapshot(); now.level = 4
                for band in now.bands.indices { now.bands[band] = band == 9 ? .nan : 0.5 + 0.5 * Float(sin(time * 5 + Double(band))) }
                now.sound.kickRing[0] = SoundOnset(time: 100 + Double(i / 30) * 0.5, strength: 1)
                sound.advance(now, clock: time, time: time, sensitivity: 3, calm: calm)
                let music = Music(sound)
                for value in [music.bass, music.mid, music.treble, music.level, music.kick, music.hat] { XCTAssertTrue((0...1).contains(value), "\(value)") }
                top.kick = max(top.kick, music.kick); top.treble += music.treble / 240
            }
            return (top, sound)
        }
        let loud = hear(calm: false), calm = hear(calm: true)
        XCTAssertGreaterThan(loud.top.kick, 0.5); XCTAssertEqual(calm.top.kick, 0); XCTAssertLessThan(calm.top.treble, loud.top.treble); XCTAssertLessThan(calm.sound.run, loud.sound.run)
        XCTAssertEqual(Music().bass, 0)
    }

    private func play(_ sound: inout SceneSound, _ seconds: Double, from start: Double, _ level: (Int, Double) -> Float) -> [[Float]] {
        (0..<Int(seconds * 60)).map { i in
            let time = start + Double(i) / 60; var now = AudioSnapshot(); now.level = 0.7
            for band in now.bands.indices { now.bands[band] = level(band, time) }
            sound.advance(now, clock: time, time: time); return sound.spectrum
        }
    }
    /// A finished record is loud all the time: each band only moves a little,
    /// near the top. It is seen to move all the same.
    func testADenseSongStillMovesEveryBand() {
        var sound = SceneSound(); _ = play(&sound, 6, from: 0) { band, t in 0.74 + 0.07 * Float(sin(t * 5 + Double(band / 8))) }
        let seen = play(&sound, 3, from: 6) { band, t in 0.74 + 0.07 * Float(sin(t * 5 + Double(band / 8))) }
        for band in stride(from: 4, to: 64, by: 8) { let row = seen.map { $0[band] }.sorted(); XCTAssertGreaterThan(row[row.count * 9 / 10] - row[row.count / 10], 0.3, "band \(band)") }
        XCTAssertTrue(seen.joined().allSatisfy { (0...1.2).contains($0) })
    }
    /// (The owner, 25 Dec 2026: "jerky and fast which isnt the goal".) A level
    /// that is switched on and off, and hits, move things as weights move:
    /// no frame is far from the one before, and none turns round at once.
    func testNothingJumps() {
        var sound = SceneSound(), last: [Float]?, before: [Float]?
        for i in 0..<600 {
            let time = Double(i) / 60, on = Int(time * 4) % 2 == 0; var now = AudioSnapshot(); now.level = 0.7
            for band in now.bands.indices { now.bands[band] = on ? 0.9 : 0.1 }
            for k in 0..<4 { now.sound.kickRing[k] = SoundOnset(time: Double(Int(time * 2) - k) / 2, strength: 1); now.sound.hatRing[k] = SoundOnset(time: Double(Int(time * 8) - k) / 8, strength: 1) }
            sound.advance(now, clock: time, time: time)
            let v = sound.voices, all = sound.spectrum + [v.kick, v.snare, v.hat, v.bass, v.vocal, v.pad, v.pitch, sound.lift]
            if let last { for k in all.indices { XCTAssertLessThan(abs(all[k] - last[k]), k < 64 ? 0.12 : 0.30, "\(k)") } }
            if let last, let before { for k in 0..<64 { XCTAssertLessThan(abs(all[k] - 2 * last[k] + before[k]), 0.07) } }
            for hit in sound.newest where hit.x < 0.012 { XCTAssertLessThan(hit.y, 0.12, "a hit comes up, it is not there at once") }
            before = last; last = all
        }
        XCTAssertGreaterThan(sound.voices.kick + sound.voices.hat, 0)
    }
    /// It goes with the song: a quiet opening moves it little and slowly, a
    /// chorus far and fast.
    func testAQuietPassageIsQuietAndAChorusIsNot() {
        var sound = SceneSound()
        func swing(_ rows: [[Float]]) -> Float { let r = rows.map { $0[30] }; return r.max()! - r.min()! }
        _ = play(&sound, 6, from: 0) { band, t in band > 24 && band < 40 ? 0.35 + 0.15 * Float(sin(t * 7)) : 0.02 }
        var from = sound.run; let quiet = play(&sound, 4, from: 6) { band, t in band > 24 && band < 40 ? 0.35 + 0.15 * Float(sin(t * 7)) : 0.02 }, slow = sound.run - from
        _ = play(&sound, 6, from: 10) { _, t in 0.72 + 0.15 * Float(sin(t * 7)) }
        from = sound.run; let full = play(&sound, 4, from: 16) { _, t in 0.72 + 0.15 * Float(sin(t * 7)) }, fast = sound.run - from
        XCTAssertGreaterThan(fast, 2.5 * slow); XCTAssertGreaterThan(swing(full), 1.5 * swing(quiet)); XCTAssertGreaterThan(sound.lift, 0.9)
    }
    /// "actually seeing the music through the screen" (the owner, 27 Dec 2026): what comes in stands up, what
    /// is held lies low again, a quiet passage moves less than a chorus, and nothing hops.
    func testWhatComesInStandsUpAndWhatIsHeldLiesLow() {
        var sound = SceneSound(); _ = play(&sound, 6, from: 0) { band, _ in band < 14 ? 0.8 : 0.02 }
        XCTAssertLessThan(sound.standing[6], 0.15, "a steady sound")
        var top: Float = 0
        for i in 0..<24 { _ = play(&sound, 1 / 60, from: 6 + Double(i) / 60) { band, _ in band < 14 || (46...54).contains(band) ? 0.8 : 0.02 }; top = max(top, sound.standing[50]) }
        XCTAssertGreaterThan(top, 0.55, "a note that comes in"); _ = play(&sound, 4, from: 6.4) { band, _ in band < 14 || (46...54).contains(band) ? 0.8 : 0.02 }
        XCTAssertLessThan(sound.standing[50], 0.15, "the same note, held")
        func swing(_ level: @escaping (Int, Double) -> Float) -> (Float, Float) {
            var sound = SceneSound(), low: Float = 1, high: Float = 0, hop: Float = 0, last: Float?
            for i in 0..<600 { _ = play(&sound, 1 / 60, from: Double(i) / 60, level); let v = sound.standing[30]; if i > 300 { low = min(low, v); high = max(high, v); if let last { hop = max(hop, abs(v - last)) } }; last = v }
            return (high - low, hop)
        }
        let quiet = swing { band, t in band > 24 && band < 40 ? 0.35 + 0.15 * Float(sin(t * 7)) : 0.02 }, full = swing { _, t in 0.72 + 0.15 * Float(sin(t * 7)) }, beaten = swing { _, t in Int(t * 4) % 2 == 0 ? 0.9 : 0.1 }
        XCTAssertGreaterThan(full.0, 1.5 * quiet.0, "quiet \(quiet.0), full \(full.0)"); XCTAssertLessThan(beaten.1, 0.20, "no frame is far from the one before")
    }
    /// The lead and the low end are heard note by note: each is up while one of its own sounds and down between them, less in
    /// a quiet passage, still when the music has stopped, and neither hops.
    func testTheLeadAndTheLowEndAreHeardNoteByNote() {
        func hear(_ level: @escaping (Int, Double) -> Float) -> (sung: [Float], low: [Float]) {
            var sound = SceneSound(), sung: [Float] = [], low: [Float] = []
            for i in 0..<720 { _ = play(&sound, 1 / 60, from: Double(i) / 60, level); if i > 360 { sung.append(sound.sung); low.append(sound.low) } }
            return (sung, low)
        }
        func on(_ t: Double) -> Bool { Int(t * 2.5) % 2 == 0 }
        // One note of a tune over a bed that never stops; a bass line below, the other way about.
        let song = hear { band, t in band == 33 || band == 34 ? (on(t) ? 0.95 : 0.35) : band > 5 && band < 14 ? (on(t) ? 0.3 : 0.9) : 0.35 }
        XCTAssertGreaterThan(song.sung.max()!, 0.5); XCTAssertLessThan(song.sung.min()!, 0.12); XCTAssertGreaterThan(song.low.max()!, 0.4); XCTAssertLessThan(song.low.min()!, 0.12)
        for part in [song.sung, song.low] { for (a, b) in zip(part, part.dropFirst()) { XCTAssertLessThan(abs(b - a), 0.30) }; XCTAssertTrue(part.allSatisfy { (0...1.15).contains($0) }) }
        var sound = SceneSound(); for i in 0..<300 { _ = play(&sound, 1 / 60, from: Double(i) / 60) { _, t in on(t) ? 0.9 : 0.3 } }
        for i in 0..<150 { let t = 5 + Double(i) / 60; sound.advance(AudioSnapshot(), clock: t, time: t) }
        XCTAssertLessThan(sound.sung + sound.low, 0.12, "the music has stopped")
    }
    /// More than three large flashes in a second can set off a seizure: however fast the kicks come, no more are let through.
    func testNoMoreThanThreeFlashesInASecond() {
        for each in [0.12, 0.2, 0.3, 0.35, 0.5] {
            var sound = SceneSound(), began: [Double] = [], last: Float = 60
            for i in 0..<900 {
                let time = Double(i) / 60, n = Int(time / each); var now = AudioSnapshot(); now.level = 0.8
                for band in now.bands.indices { now.bands[band] = 0.6 }
                for k in 0..<4 { now.sound.kickRing[k] = SoundOnset(time: Double(n - k) * each + 0.0001, strength: 1) }
                sound.advance(now, clock: time, time: time)
                if sound.flash.x < last - 0.001 { began.append(time) }; last = sound.flash.x
            }
            for (k, start) in began.enumerated() { XCTAssertLessThanOrEqual(began[k...].prefix { $0 < start + 1 }.count, 3, "a kick every \(each) s") }
            XCTAssertGreaterThan(began.count, 22, "and they do come: a kick every \(each) s"); XCTAssertGreaterThan(sound.flash.y, 0.3)
        }
    }
    /// The same at any frame rate.
    func testTheSpringsAreTheSameAtFifteenFramesAsAtSixty() {
        func run(_ fps: Double) -> Float { var spring = SceneSound.Spring(); spring.strike(1, quick: 11); var top: Float = 0; for _ in 0..<Int(fps * 0.4) { spring.pull(to: 0.3, quick: 11, Float(1 / fps)); top = max(top, spring.at) }; return spring.at }
        XCTAssertEqual(run(15), run(60), accuracy: 0.01); XCTAssertEqual(run(30), run(120), accuracy: 0.01)
    }
    func testAQuietNoteThatStartsShowsPlainlyAndSilenceIsStill() {
        var sound = SceneSound(); _ = play(&sound, 5, from: 0) { band, _ in band < 14 ? 0.8 : 0.02 }
        _ = play(&sound, 0.4, from: 5) { band, _ in band < 14 ? 0.8 : (48...52).contains(band) ? 0.3 : 0.02 }
        XCTAssertGreaterThan(sound.spectrum[50], 0.5)
        var quiet = SceneSound(); _ = play(&quiet, 4, from: 0) { band, t in 0.004 + 0.003 * Float(sin(t * 20 + Double(band))) }
        XCTAssertLessThan(quiet.spectrum.max() ?? 1, 0.12, "a hiss is not music")
    }
    /// With no snare or hat from the detector, a burst across their bands is one.
    func testHitsAreFoundUnderAWallOfSound() {
        var sound = SceneSound(), snares = 0, hats = 0, last: [Float] = [60, 60]
        for i in 0..<480 {
            let time = Double(i) / 60, beat = time.truncatingRemainder(dividingBy: 0.5); var now = AudioSnapshot(); now.level = 0.8
            for band in now.bands.indices { now.bands[band] = 0.7 + 0.02 * Float(sin(time * 31 + Double(band) * 2.1)) + (band > 23 && Int(time * 2) % 2 == 1 && beat < 0.08 ? 0.2 : 0) + (band > 49 && Int(time * 2) % 2 == 0 && beat < 0.05 ? 0.2 : 0) }
            sound.advance(now, clock: time, time: time)
            if time > 4 { if sound.newest[8].x < last[0] { snares += 1 }; if sound.newest[16].x < last[1] { hats += 1 } }
            last = [sound.newest[8].x, sound.newest[16].x]
        }
        XCTAssertEqual(snares, 4, accuracy: 1); XCTAssertGreaterThanOrEqual(hats, 4)
        XCTAssertGreaterThan(sound.voices.snare + sound.voices.hat, 0)
    }
    /// The jellyfish are where the last kicks have carried them: each kick is
    /// there from when it is struck, whoever hears it, and none turns up later.
    func testNoHitTurnsUpLateWhenTheDetectorFallsSilentOrBeginsAgain() {
        var sound = SceneSound(), seen = 0, last = [Float]()
        for i in 0..<900 {
            let time = Double(i) / 60, beat = time.truncatingRemainder(dividingBy: 0.5); var now = AudioSnapshot(); now.level = 0.8
            for band in now.bands.indices {
                let shake: Double = sin(time * 31 + Double(band) * 2.1), kick: Float = band < 12 && beat < 0.08 ? 0.35 : 0
                now.bands[band] = 0.6 + 0.02 * Float(shake) + kick
            }
            // The detector hears the kicks of the first five seconds and of the last four.
            var told: [Double] = []
            for half in (0...Int(time * 2)).reversed() { let at = Double(half) / 2; if at < 5 || at >= 11 { told.append(at) } }
            for k in 0..<min(8, told.count) { now.sound.kickRing[k] = SoundOnset(time: told[k], strength: 1) }
            sound.advance(now, clock: time, time: time)
            let ages = sound.newest[0..<8].map(\.x).filter { $0 < 3 }
            XCTAssertEqual(ages, ages.sorted())
            for age in ages where !last.contains(where: { abs($0 + 1 / 60 - age) < 0.004 }) && i > 0 { XCTAssertLessThan(age, 0.15, "at \(time)"); if time > 7.6, time < 10.9 { seen += 1 } }
            last = ages
        }
        XCTAssertGreaterThan(seen, 3, "found here, with the detector silent")
    }
    /// The tune goes up with the note, and is kept.
    func testTheTuneFollowsTheNote() {
        func pitch(_ centre: Int) -> Float { var sound = SceneSound(); _ = play(&sound, 2, from: 0) { band, _ in max(0.05, 0.8 - 0.25 * Float(abs(band - centre))) }; return sound.voices.pitch }
        XCTAssertLessThan(pitch(22), pitch(30)); XCTAssertLessThan(pitch(30), pitch(40)); XCTAssertTrue((0...1).contains(pitch(40)))
        var sound = SceneSound(); _ = play(&sound, 2, from: 0) { band, _ in max(0.05, 0.8 - 0.25 * Float(abs(band - 40))) }
        XCTAssertEqual(sound.melody[sound.row].x, sound.voices.pitch, accuracy: 0.05)
    }
    /// A cover that is all one hue still makes a scene of several; one with
    /// several, or none, is left as it is; and no step between two songs.
    func testAOneHueCoverIsFannedOutAndOthersAreLeftAlone() {
        func stops(_ rgb: [SIMD3<Float>]) -> [SIMD4<Float>] { rgb.map(ShaderBackgroundRenderer.oklab) }
        func hues(_ stops: [SIMD4<Float>]) -> Float { let a = stops.map { atan2($0.z, $0.y) }; return a.flatMap { x in a.map { abs(remainder(x - $0, 2 * .pi)) } }.max()! }
        let blue = stops([[0.12, 0.3, 0.7], [0.5, 0.72, 0.95], [0.2, 0.4, 0.75], [0.05, 0.1, 0.3], [0.3, 0.5, 0.85]]), red = stops([[0.75, 0.12, 0.1], [0.95, 0.5, 0.45], [0.55, 0.08, 0.08], [0.2, 0.04, 0.04], [0.85, 0.25, 0.2]])
        for one in [blue, red] { XCTAssertLessThan(hues(one), 0.6); XCTAssertGreaterThan(hues(SceneColours.fanned(one)), 1.2); XCTAssertEqual(SceneColours.fanned(one).map(\.x), one.map(\.x), "as light as they were") }
        let many = stops([[0.93, 0.45, 0.62], [0.95, 0.82, 0.3], [0.2, 0.35, 0.85], [0.25, 0.5, 0.3], [0.3, 0.65, 0.8]]), grey = stops([[0.2, 0.2, 0.2], [0.8, 0.8, 0.8], [0.5, 0.5, 0.5], [0.08, 0.08, 0.08], [0.35, 0.35, 0.35]])
        for own in [many, grey] { for (a, b) in zip(SceneColours.fanned(own), own) { XCTAssertLessThan(simd_distance(a, b), 0.01) } }
        var last = SceneColours.fanned(blue)
        for i in 1...200 { let now = SceneColours.fanned(zip(blue, red).map { simd_mix($0, $1, SIMD4(repeating: Float(i) / 200)) }); for (a, b) in zip(last, now) { XCTAssertLessThan(simd_distance(a, b), 0.03) }; last = now }
    }

    /// A scene does not keep one look for a whole song: its colours move, never
    /// in a jump, stay as strong as they were, and a grey cover stays grey.
    func testTheColoursMoveThroughASong() {
        let cover: [SIMD4<Float>] = [[0.93, 0.45, 0.62], [0.95, 0.82, 0.3], [0.2, 0.35, 0.85], [0.25, 0.5, 0.3], [0.3, 0.65, 0.8]].map(ShaderBackgroundRenderer.oklab)
        func at(_ time: Double, _ drive: Double = 0) -> [SIMD4<Float>] { SceneColours.moved(cover, time: 700_000 + time, drive: drive) }
        func apart(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>]) -> Float { zip(a, b).map { simd_distance($0, $1) }.reduce(0, +) / 5 }
        for start in stride(from: 0.0, to: 180, by: 20) { XCTAssertGreaterThan(apart(at(start), at(start + 30)), 0.05, "\(start)") }
        for i in 0..<9_000 { let time = Double(i) / 30; XCTAssertLessThan(apart(at(time), at(time + 1 / 30.0)), 0.004) }
        XCTAssertLessThan(apart(at(5, 32_767.999), at(5, 0)), 0.01, "the sound that has gone by starts again at 32,768")
        let strength = { (stops: [SIMD4<Float>]) in stops.map { hypot($0.y, $0.z) }.reduce(0, +) / 5 }
        for time in stride(from: 0.0, to: 260, by: 3) { XCTAssertGreaterThan(strength(at(time)), strength(cover) * 0.75) }
        let grey = [Float(0.2), 0.8, 0.5, 0.1, 0.35].map { ShaderBackgroundRenderer.oklab(SIMD3(repeating: $0)) }
        for time in stride(from: 0.0, to: 260, by: 9) { XCTAssertLessThan(strength(SceneColours.moved(grey, time: time, drive: 0)), 0.002) }
    }

    /// The city gives a black and white cover a very light blue, and leaves every other as it is.
    @MainActor func testABlackAndWhiteCoverIsLightBlueInTheCity() {
        let grey = [Float(0.2), 0.8, 0.5, 0.1, 0.35].map { ShaderBackgroundRenderer.oklab(SIMD3(repeating: $0)) }, iced = SceneColours.iced(grey)
        for (was, now) in zip(grey, iced) { XCTAssertEqual(was.x, now.x, accuracy: 1e-6, "as light as it was"); XCTAssertEqual(hypot(now.y, now.z), 0.07, accuracy: 0.03); XCTAssertLessThan(now.z, -0.03, "blue") }
        let red = [SIMD3<Float>(0.8, 0.2, 0.15), SIMD3(0.5, 0.1, 0.1), SIMD3(0.9, 0.8, 0.8), SIMD3(0.2, 0.05, 0.05), SIMD3(0.7, 0.4, 0.3)].map { ShaderBackgroundRenderer.oklab($0) }
        XCTAssertEqual(SceneColours.iced(red), red)
    }

    /// Light Trails' photograph is in the app, and its windows are told apart.
    @MainActor func testTheCityHasItsPictures() throws {
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice()), library = try XCTUnwrap(gpu.makeDefaultLibrary())
        let city = try SceneProgram(.lightTrails, device: gpu, library: library); XCTAssertEqual(city.pictures.count, 4)
        XCTAssertGreaterThan(city.pictures[0].mipmapLevelCount, 6); XCTAssertEqual(Double(city.pictures[0].width) / Double(city.pictures[0].height), 1.5, accuracy: 0.01); XCTAssertEqual(city.pictures[1].mipmapLevelCount, 1, "window numbers are never blended")
        for style in ShaderStyle.allCases where ![.lightTrails, .flock, .wetWindow, .wetCrossing, .promenade, .moonlitSea, .mistyLake, .northernLights, .soapBubble, .speakers, .balloonNight, .valves, .lanterns, .tape, .piano, .ferrisWheel, .thunderstorm, .campfire, .phoneBox, .musicBox, .projector].contains(style) { XCTAssertTrue(style.pictures.isEmpty) }
    }
    /// Every picture a scene is made from is in the app, and is read as it should be.
    @MainActor func testEverySceneHasAllItsPictures() throws {
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice()), library = try XCTUnwrap(gpu.makeDefaultLibrary())
        for style in ShaderStyle.allCases where !style.pictures.isEmpty {
            let program = try SceneProgram(style, device: gpu, library: library); XCTAssertEqual(program.pictures.count, style.pictures.count, style.title)
            for (picture, wanted) in zip(program.pictures, style.pictures) { XCTAssertEqual(picture.mipmapLevelCount > 1, wanted.softens, wanted.name); // (The receiver on its cord is a small thing in a large picture, and is kept at the size it is drawn.)
                XCTAssertGreaterThan(picture.width, wanted.name == "BoxReceiver" ? 40 : 100, wanted.name) }
        }
    }
    /// Flock's lake is in the app: its sky, and the trees and reeds before it, in the shape the shader counts on.
    @MainActor func testTheLakeHasItsPictures() throws {
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice()), library = try XCTUnwrap(gpu.makeDefaultLibrary())
        let lake = try SceneProgram(.flock, device: gpu, library: library); XCTAssertEqual(lake.pictures.count, 2)
        XCTAssertEqual(Double(lake.pictures[1].width) / Double(lake.pictures[1].height), 1.5, accuracy: 0.01)
        XCTAssertEqual(Double(lake.pictures[0].width) / Double(lake.pictures[0].height), 1.5 / 0.5835, accuracy: 0.02, "the sky ends at the bank")
        XCTAssertGreaterThan(lake.pictures[1].mipmapLevelCount, 6)
    }
    /// Wet Window's photograph is in the app, with what is behind the glass, and its lights are numbered.
    @MainActor func testTheWindowHasItsPictures() throws {
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice()), library = try XCTUnwrap(gpu.makeDefaultLibrary())
        let window = try SceneProgram(.wetWindow, device: gpu, library: library); XCTAssertEqual(window.pictures.count, 3); XCTAssertNotNil(window.step); XCTAssertEqual(window.bodies, .wetWindow)
        for picture in window.pictures { XCTAssertEqual(Double(picture.width) / Double(picture.height), 16.0 / 9, accuracy: 0.01) }
        XCTAssertGreaterThan(window.pictures[0].mipmapLevelCount, 6); XCTAssertEqual(window.pictures[2].mipmapLevelCount, 1, "numbers cannot be blended")
        let lamps = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "RainLamps", withExtension: "png")))))
        var lit: [Int: Int] = [:]
        for y in stride(from: 0, to: lamps.pixelsHigh, by: 3) { for x in stride(from: 0, to: lamps.pixelsWide, by: 3) { var p = [Int](repeating: 0, count: 4); lamps.getPixel(&p, atX: x, y: y); if p[1] > 128 { lit[p[0], default: 0] += 1 } } }
        XCTAssertNil(lit[0], "what is nobody's is not lit"); XCTAssertGreaterThan(lit.count, 40, "many lights, each a sound of its own")
        XCTAssertLessThan(try XCTUnwrap(lit.values.max()), lit.values.reduce(0, +) / 3, "and none of them most of the picture")
    }
    /// The older eight are given how full the music is, and run by it.
    func testTheOlderScenesRunFasterInAChorus() {
        func pace(_ level: Float) -> Double {
            var smoother = VisualizerSmoother(), sound = AudioSnapshot()
            for i in 0..<600 { let loud = i < 300 ? 0.75 : level; sound.level = loud; for k in sound.bands.indices { sound.bands[k] = loud }; _ = smoother.frame(sound, at: Double(i) / 60) }
            XCTAssertLessThanOrEqual(smoother.fullness.pace(calm: true), 1); return smoother.fullness.pace(calm: false)
        }
        XCTAssertGreaterThan(pace(0.75), 1.2); XCTAssertLessThan(pace(0.22), 0.75)
    }

    /// The history goes back in time row by row, at one pace whatever the
    /// frame rate, and hits keep their ages.
    func testTheHistoryRunsAtOnePace() {
        func rows(_ fps: Double) -> Int { var sound = SceneSound(); for i in 0...Int(fps * 2) { sound.advance(nil, clock: 0, time: Double(i) / fps) }; return sound.row }
        XCTAssertEqual(rows(60), rows(30), accuracy: 1); XCTAssertEqual(Double(rows(60)), 2 * SceneSound.rate, accuracy: 1)
        var sound = SceneSound(), now = AudioSnapshot(); now.level = 0.7; now.sound.kickRing[0] = SoundOnset(time: 9.8, strength: 0.6); now.sound.snareRing[0] = SoundOnset(time: 9.5, strength: 1)
        sound.advance(now, clock: 10, time: 1)
        XCTAssertEqual(sound.newest[0].x, 0.2, accuracy: 0.001); XCTAssertEqual(sound.newest[8].x, 0.5, accuracy: 0.001); XCTAssertEqual(sound.newest[8].z, 1)
        sound.advance(now, clock: 10.02, time: 1.02, calm: true)
        XCTAssertTrue(sound.newest.dropFirst().allSatisfy { $0.y == 0 }, "calm: no beats")
    }

    /// Blocks starts flat (the owner, 25 Dec 2026) and goes flat again: just before the music, and
    /// as it stops, the scene knows it is silent; not when nothing is listened to, nor once it has
    /// been silent for a while, when it moves slowly by itself (the owner, 26 Dec 2026).
    func testAScenesSoundKnowsSilence() {
        var sound = SceneSound(), loud = AudioSnapshot(), time = 0.0; loud.level = 0.6; loud.bands = [Float](repeating: 0.6, count: AudioSnapshot.bandCount)
        func hear(_ snapshot: AudioSnapshot?, _ seconds: Double) -> Float { for _ in 0..<Int(seconds * 60) { time += 1 / 60; sound.advance(snapshot, clock: time, time: time) }; return sound.hushed }
        XCTAssertGreaterThan(hear(AudioSnapshot(), 2), 0.9, "before a song"); XCTAssertLessThan(hear(loud, 2), 0.02, "as it plays")
        XCTAssertGreaterThan(hear(AudioSnapshot(), 3.8), 0.95, "after it"); XCTAssertLessThan(hear(AudioSnapshot(), 14), 0.05, "a pause: it goes on by itself"); XCTAssertGreaterThan(sound.lift, 0.2); XCTAssertLessThan(hear(nil, 4), 0.02, "with nothing listened to, it moves by itself")
    }

    /// The music drives the road: each part of the sound its own stream, a beat pushes it on at once, louder is
    /// faster, and whatever is heard nothing goes back.
    func testTheRoadRunsAsTheMusicDoesAndNeverBack() {
        func drive(_ make: @escaping (Double) -> AudioSnapshot?, seconds: Double = 8) -> (pace: [SIMD3<Float>], gone: SIMD3<Double>) {
            var sound = SceneSound(), paces: [SIMD3<Float>] = [], gone = sound.road.gone
            for i in 0..<Int(seconds * 60) { let time = Double(i) / 60; sound.advance(make(time), clock: time, time: time)
                for k in 0..<3 { XCTAssertGreaterThan(sound.road.gone[k], gone[k], "always on") }; gone = sound.road.gone; paces.append(sound.road.pace) }
            return (paces, gone)
        }
        func beat(_ set: WritableKeyPath<SoundTypeFeatures, SoundOnsetRing>) -> (Double) -> AudioSnapshot? { { time in var now = AudioSnapshot(); now.level = 0.7; for band in now.bands.indices { now.bands[band] = 0.4 }
            for k in 0..<8 where Int(time) - k >= 0 { now.sound[keyPath: set][k] = SoundOnset(time: Double(Int(time) - k), strength: 1) }; return now } }
        for (stream, ring) in [\SoundTypeFeatures.kickRing, \.snareRing, \.hatRing].enumerated() {
            let paces = drive(beat(ring)).pace, on = paces[6 * 60 + 5], before = paces[6 * 60 - 3], after = paces[6 * 60 + 45]
            XCTAssertGreaterThan(on[stream], before[stream] + 12, "a beat pushes its stream within a tenth of a second"); XCTAssertLessThan(after[stream], on[stream] - 10, "and it eases off")
            for other in 0..<3 where other != stream { XCTAssertLessThan(abs(on[other] - before[other]), 3, "and not the others") }
        }
        let silent = drive { _ in AudioSnapshot() }.gone, none = drive { _ in nil }.pace, loud = drive(beat(\.kickRing)).gone
        XCTAssertGreaterThan(loud.x, silent.x + 15); for k in 0..<3 { XCTAssertEqual(none[6 * 60][k], SceneSound.Road.rolls, accuracy: 0.1, "with nothing playing it only rolls") }
    }

    /// The shader's own layout (`WLSound`, `Plate`).
    func testTheShaderReadsWhatIsWritten() {
        XCTAssertEqual(SceneSound.floats, 64 + 24 * 4 + 4 + 8 + 160 * 2 + 160 * 64 + 4 + 8 + 64 + 4); XCTAssertEqual(MemoryLayout<SceneBodies.Plate>.stride, 16)
        var sound = SceneSound(); sound.advance(nil, clock: 0, time: 3)
        var written = [Float](repeating: -9, count: SceneSound.floats); written.withUnsafeMutableBufferPointer { sound.write(to: $0.baseAddress!) }
        XCTAssertEqual(written[SceneSound.floats - 80], sound.hushed); XCTAssertEqual(written[SceneSound.floats - 76], Float(sound.road.gone.x)); XCTAssertEqual(written[SceneSound.floats - 72], sound.road.pace.x); XCTAssertEqual(written[SceneSound.floats - 5], sound.standing[63]); XCTAssertEqual(written[SceneSound.floats - 4], sound.flash.x)
        XCTAssertFalse(written.contains(-9)); XCTAssertEqual(written[5], sound.spectrum[5]); XCTAssertEqual(written[64 + 256 + 96 + 1], Float(sound.row))
    }
}
