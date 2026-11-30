import Combine
import XCTest
@testable import VersoCustom

/// The Cheer pad: the emoji's motion and lane, the board, the automatic
/// cheer, its settings, and the sounds as plain numbers. Nothing here plays:
/// every player is the silent one, and the sounds are only synthesised.
@MainActor
final class KaraokeCheerTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "KaraokeCheerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    private let tv = CGSize(width: 1920, height: 1080)

    // MARK: Motion (round2e spec f)

    func testTheRiseFollowsTheSpecCurve() {
        XCTAssertEqual(KaraokeCheerMotion.rise(0), 0, accuracy: 1e-12)
        XCTAssertEqual(KaraokeCheerMotion.rise(1), 1, accuracy: 1e-12)
        XCTAssertEqual(KaraokeCheerMotion.rise(0.5), 1 - pow(0.5, 1.4), accuracy: 1e-12)
        XCTAssertEqual(KaraokeCheerMotion.rise(-1), 0, "clamped")
        XCTAssertEqual(KaraokeCheerMotion.rise(2), 1, "clamped")
        // Fast first: a third of the life covers more than a third of the path.
        XCTAssertGreaterThan(KaraokeCheerMotion.rise(1.0 / 3), 0.4)
    }

    func testAFloatPopsInRisesSwaysAndFades() throws {
        let lane = KaraokeCheerLane(layer: tv, lyricTop: nil)
        let pose = { (age: Double) in KaraokeCheerMotion.pose(age: age, seed: 0.3, lane: lane, reduceMotion: false) }
        XCTAssertNil(pose(-0.01), "not sent yet")
        XCTAssertNil(pose(3.0), "gone after 3 s")
        let start = try XCTUnwrap(pose(0))
        XCTAssertEqual(start.scale, 0.55, accuracy: 1e-9, "pops in from 55 %")
        XCTAssertEqual(start.opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(start.centre.y, lane.bottom, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(pose(0.06)).opacity, 0.5, accuracy: 1e-9, "fades in over 0.12 s")
        XCTAssertEqual(try XCTUnwrap(pose(0.12)).opacity, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(pose(0.28)).scale, 1, accuracy: 1e-9, "full size at 0.28 s")
        XCTAssertEqual(try XCTUnwrap(pose(2.4)).opacity, 1, accuracy: 1e-9, "fade-out starts 0.6 s before the end")
        XCTAssertEqual(try XCTUnwrap(pose(2.7)).opacity, 0.5, accuracy: 1e-9)
        // Half-way through its life: rise(0.5) of the path.
        let middle = try XCTUnwrap(pose(1.5))
        let expected = lane.bottom + (lane.top - lane.bottom) * CGFloat(KaraokeCheerMotion.rise(0.5))
        XCTAssertEqual(middle.centre.y, expected, accuracy: 1e-9)
        // Rises all the way, never pausing; the pop never overshoots; sway
        // and tilt stay within ±18 px (at 1080p) and ±8°.
        var lastY = CGFloat.infinity
        var lastScale: CGFloat = 0
        let base = lane.minX + (lane.maxX - lane.minX) * 0.3
        for step in 0..<300 {
            let p = try XCTUnwrap(pose(Double(step) * 0.01))
            XCTAssertLessThan(p.centre.y, lastY + 1e-9)
            XCTAssertGreaterThanOrEqual(p.scale, lastScale - 1e-12)
            XCTAssertLessThanOrEqual(p.scale, 1)
            XCTAssertLessThanOrEqual(abs(p.centre.x - base), 18 + 1e-9)
            XCTAssertLessThanOrEqual(abs(p.tilt), 8 + 1e-9)
            lastY = p.centre.y
            lastScale = p.scale
        }
        XCTAssertEqual(lane.sway, 18, accuracy: 1e-9)
    }

    func testTheSwayRunsAtAboutHalfAHertz() throws {
        let lane = KaraokeCheerLane(layer: tv, lyricTop: nil)
        let x = { (age: Double) in KaraokeCheerMotion.pose(age: age, seed: 0.1, lane: lane, reduceMotion: false)!.centre.x }
        // One period is 1 / 0.55 s: the sway repeats.
        let period = 1 / KaraokeCheerMotion.swayHz
        XCTAssertEqual(x(0.4), x(0.4 + period), accuracy: 1e-6)
        XCTAssertNotEqual(x(0.4), x(0.4 + period / 2), accuracy: 1)
    }

    func testTheMotionIsAPureFunctionOfTime() {
        let lane = KaraokeCheerLane(layer: tv, lyricTop: 700)
        for age in stride(from: 0.0, to: 3.0, by: 0.37) {
            XCTAssertEqual(KaraokeCheerMotion.pose(age: age, seed: 0.42, lane: lane, reduceMotion: false),
                           KaraokeCheerMotion.pose(age: age, seed: 0.42, lane: lane, reduceMotion: false))
        }
    }

    func testReduceMotionFadesInPlace() throws {
        let lane = KaraokeCheerLane(layer: tv, lyricTop: nil)
        let pose = { (age: Double) in KaraokeCheerMotion.pose(age: age, seed: 0.6, lane: lane, reduceMotion: true) }
        let spot = try XCTUnwrap(pose(0.5)).centre
        for age in stride(from: 0.0, to: 1.55, by: 0.05) {
            let p = try XCTUnwrap(pose(age))
            XCTAssertEqual(p.centre, spot, "it never moves")
            XCTAssertEqual(p.scale, 1)
            XCTAssertEqual(p.tilt, 0)
        }
        XCTAssertEqual(try XCTUnwrap(pose(0.09)).opacity, 0.5, accuracy: 1e-9, "180 ms fade in")
        XCTAssertEqual(try XCTUnwrap(pose(1.0)).opacity, 1, accuracy: 1e-9, "held")
        XCTAssertEqual(try XCTUnwrap(pose(1.47)).opacity, 0.5, accuracy: 1e-9, "180 ms fade out")
        XCTAssertNil(pose(1.56))
        XCTAssertTrue((lane.top...lane.bottom).contains(spot.y), "a spot in the lane")
    }

    // MARK: The lane

    func testTheLaneAtTheDesignedSize() {
        let lane = KaraokeCheerLane(layer: tv, lyricTop: nil)
        XCTAssertEqual(lane.minX, 1699.2, accuracy: 1e-6)
        XCTAssertEqual(lane.maxX, 1852.8, accuracy: 1e-6)
        XCTAssertEqual(lane.bottom, 631.8, accuracy: 1e-6)
        XCTAssertEqual(lane.top, 108, accuracy: 1e-6)
        XCTAssertEqual(lane.size, 73.44, accuracy: 1e-6)
        XCTAssertEqual(KaraokeCheerLane(layer: tv, lyricTop: nil, titleTopRight: true).top, 172.8, accuracy: 1e-6,
                       "stops at 0.16·h under a top-right title")
        XCTAssertEqual(KaraokeCheerLane(layer: tv, lyricTop: nil, topInset: 24).top, 132, accuracy: 1e-6)
    }

    func testStageWithReadingsKeepsTheDesignedStart() throws {
        // Shipped size, a song with readings: the design's 632 px start.
        let top = try XCTUnwrap(KaraokeCheerLane.lyricTop(look: .stage, height: 1080, scale: 1, spaced: true))
        XCTAssertEqual(KaraokeCheerLane(layer: tv, lyricTop: top).bottom, 632, accuracy: 12)
    }

    func testTheLaneStaysClearOfTheLyricRows() throws {
        let sizes = [CGSize(width: 1920, height: 1080), CGSize(width: 1280, height: 720), CGSize(width: 3840, height: 2160),
                     CGSize(width: 1470, height: 956)]
        for size in sizes {
            for look in KaraokeLook.allCases {
                for scale: CGFloat in [0.6, 0.8, 1, 1.2, 1.4] {
                    for spaced in [false, true] {
                        let lyricTop = KaraokeCheerLane.lyricTop(look: look, height: size.height, scale: scale, spaced: spaced)
                        if look == .stage || look == .neon {
                            // At least the top row's capitals and kanji (0.84 em) with their edge.
                            let type = KaraokeStage.typeSize(look, height: size.height, scale: scale)
                            let baseline = KaraokeStage.baselines(height: size.height, type: type, readings: spaced,
                                                                  footInset: 0)[0]
                            XCTAssertLessThanOrEqual(try XCTUnwrap(lyricTop), baseline - type * 0.84)
                        }
                        for titleTopRight in [false, true] {
                            let lane = KaraokeCheerLane(layer: size, lyricTop: lyricTop, titleTopRight: titleTopRight)
                            XCTAssertGreaterThan(lane.bottom - lane.top, size.height * 0.2, "room to rise")
                            assertClear(lane, size: size, lyricTop: lyricTop,
                                        "\(look) \(size) scale \(scale) spaced \(spaced) title \(titleTopRight)")
                        }
                    }
                }
            }
        }
    }

    func testLyricsSetVeryHighLeaveTheEmojiFadingInPlace() {
        let lane = KaraokeCheerLane(layer: tv, lyricTop: 150)
        XCTAssertEqual(lane.bottom, lane.top, "no room to rise: never crosses the words")
        let pose = KaraokeCheerMotion.pose(age: 1, seed: 0.5, lane: lane, reduceMotion: false)
        XCTAssertEqual(pose?.centre.y, lane.top)
    }

    /// Every float, at every moment, keeps its ink above `lyricTop` (with
    /// the gap), inside the layer, and under the lane's head.
    private func assertClear(_ lane: KaraokeCheerLane, size: CGSize, lyricTop: CGFloat?, _ what: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        for seed in [0, 0.25, 0.5, 0.75, 0.999] {
            for reduceMotion in [false, true] {
                for step in 0...300 {
                    guard let pose = KaraokeCheerMotion.pose(age: Double(step) * 0.01, seed: seed, lane: lane,
                                                             reduceMotion: reduceMotion) else { continue }
                    let half = lane.size * pose.scale * KaraokeCheerLane.inkHalf
                    if let lyricTop, lane.bottom > lane.top {
                        XCTAssertLessThanOrEqual(pose.centre.y + half, lyricTop - size.height * KaraokeCheerLane.gapShare + 1e-6,
                                                 what, file: file, line: line)
                    }
                    XCTAssertLessThanOrEqual(pose.centre.x + half, size.width, what, file: file, line: line)
                    XCTAssertGreaterThanOrEqual(pose.centre.y - half, 0, what, file: file, line: line)
                    XCTAssertGreaterThanOrEqual(pose.centre.y, lane.top - 1e-6, what, file: file, line: line)
                }
            }
        }
    }

    // MARK: The board

    func testTheBoardKeepsAtMost24AndDropsTheOldest() {
        let board = KaraokeCheerBoard()
        for n in 0..<30 { board.add(n.isMultiple(of: 2) ? "👏" : "🔥", at: 100 + Double(n) * 0.01) }
        XCTAssertEqual(board.floats.count, KaraokeCheerBoard.cap)
        XCTAssertEqual(board.floats.first?.id, 6, "the six oldest went")
        XCTAssertEqual(board.floats.last?.id, 29)
        XCTAssertEqual(board.alive(at: 100.5, reduceMotion: false).count, 24, "all in the air at once")
        XCTAssertEqual(board.end(reduceMotion: false) ?? 0, 100.29 + 3, accuracy: 1e-9)
    }

    func testTheBoardForgetsFinishedFloatsAndWaitsForFutureOnes() {
        let board = KaraokeCheerBoard()
        board.add("❤️", at: 10)
        board.add("😂", at: 14)
        XCTAssertEqual(board.floats.map(\.emoji), ["😂"], "the first had ended")
        board.add("👏", at: 14.5)
        XCTAssertEqual(board.alive(at: 14.2, reduceMotion: false).map(\.emoji), ["😂"], "the second isn't sent yet")
        XCTAssertEqual(board.alive(at: 15.6, reduceMotion: true).map(\.emoji), ["👏"], "Reduce Motion's shorter life")
        XCTAssertNil(KaraokeCheerBoard().end(reduceMotion: false))
    }

    func testFloatsSentInTurnTakeDifferentPlacesInTheLane() {
        let seeds = (0..<8).map(KaraokeCheerMotion.seed)
        for (index, seed) in seeds.enumerated() {
            XCTAssertTrue((0..<1).contains(seed))
            for other in seeds[(index + 1)...] { XCTAssertGreaterThan(abs(seed - other), 0.05) }
        }
    }

    // MARK: The automatic cheer

    func testTheGateFiresOncePerSongAtNinetyOrMore() {
        var gate = KaraokeAutoCheerGate()
        XCTAssertFalse(gate.observe(total: nil, enabled: true))
        XCTAssertTrue(gate.observe(total: 96, enabled: true), "the card shows 96")
        XCTAssertFalse(gate.observe(total: 96, enabled: true), "once per song")
        XCTAssertFalse(gate.observe(total: 97, enabled: true))
        XCTAssertFalse(gate.observe(total: nil, enabled: true), "the next song starts")
        XCTAssertFalse(gate.observe(total: 89, enabled: true), "under 90")
        XCTAssertFalse(gate.observe(total: 95, enabled: true), "that song already had its result")
        _ = gate.observe(total: nil, enabled: true)
        XCTAssertTrue(gate.observe(total: 90, enabled: true), "90 is enough")
        _ = gate.observe(total: nil, enabled: true)
        XCTAssertFalse(gate.observe(total: 100, enabled: false), "switched off")
        XCTAssertFalse(gate.observe(total: 100, enabled: true), "switching on after the card doesn't cheer late")
    }

    func testTheAutomaticCheerPlaysApplauseAndFloatsOnce() {
        let options = KaraokeOptions(defaults: defaults)
        options.cheerAuto = true
        options.cheerVolume = 0.4
        let player = KaraokeCheerSilentPlayer()
        var clock = 500.0
        let cheer = KaraokeCheer(options: options, now: { clock }, makePlayer: { player })
        let scores = PassthroughSubject<Int?, Never>()
        cheer.follow(scores.eraseToAnyPublisher())
        scores.send(nil)
        scores.send(96)
        XCTAssertEqual(player.played.map(\.sound), [.applause])
        XCTAssertEqual(player.played.first?.volume ?? 0, 0.4, accuracy: 1e-9)
        XCTAssertEqual(cheer.board.floats.map(\.emoji), ["👏", "🔥", "👏", "🔥"])
        for (float, born) in zip(cheer.board.floats, [500, 500.35, 500.7, 501.05]) {
            XCTAssertEqual(float.born, born, accuracy: 1e-9, "staggered in time")
        }
        scores.send(96)
        XCTAssertEqual(player.played.count, 1, "once per song")
        clock = 900
        scores.send(nil)
        scores.send(91)
        XCTAssertEqual(player.played.count, 2, "the next song's 91")
        scores.send(nil)
        scores.send(70)
        XCTAssertEqual(player.played.count, 2)
    }

    func testTheAutomaticCheerIsOffByDefaultAndSilentAtVolumeOff() {
        let options = KaraokeOptions(defaults: defaults)
        let player = KaraokeCheerSilentPlayer()
        let cheer = KaraokeCheer(options: options, now: { 10 }, makePlayer: { player })
        cheer.scored(nil)
        cheer.scored(99)
        XCTAssertTrue(player.played.isEmpty)
        XCTAssertTrue(cheer.board.floats.isEmpty, "off by default")
        options.cheerAuto = true
        cheer.scored(nil)
        cheer.scored(99)
        XCTAssertTrue(player.played.isEmpty, "Sound volume Off: no sound")
        XCTAssertEqual(cheer.board.floats.count, KaraokeCheer.autoBurst.count, "the emoji still float")
    }

    func testTilesPlayAtTheVolumeAndEmojiAreSilent() {
        let options = KaraokeOptions(defaults: defaults)
        var made = 0
        let player = KaraokeCheerSilentPlayer()
        let cheer = KaraokeCheer(options: options, now: { 42 }, makePlayer: { made += 1; return player })
        cheer.play(.wow)
        XCTAssertEqual(made, 0, "nothing is made while the volume is Off")
        options.cheerVolume = 0.65
        for sound in KaraokeCheerSound.allCases { cheer.play(sound) }
        XCTAssertEqual(made, 1, "made once, at the first sound")
        XCTAssertEqual(player.played.map(\.sound), KaraokeCheerSound.allCases)
        XCTAssertTrue(player.played.allSatisfy { abs($0.volume - 0.65) < 1e-9 })
        for item in KaraokeCheer.emoji { cheer.float(item.emoji) }
        XCTAssertEqual(player.played.count, 4, "emoji make no sound")
        XCTAssertEqual(cheer.board.floats.map(\.emoji), ["👏", "🔥", "❤️", "😂"])
        XCTAssertTrue(cheer.board.floats.allSatisfy { $0.born == 42 })
    }

    // MARK: Settings

    func testCheerSettingsDefaultToOff() {
        let options = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(options.cheerVolume, 0, "Sound volume is Off until set")
        XCTAssertFalse(options.cheerAuto, "Cheer when a score is 90 or more is off")
        XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.cheerVolume), "nothing written by reading")
        options.cheerVolume = 0.4
        options.cheerAuto = true
        let again = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(again.cheerVolume, 0.4, accuracy: 1e-9)
        XCTAssertTrue(again.cheerAuto)
        defaults.set(7.0, forKey: KaraokeOptions.Keys.cheerVolume)
        XCTAssertEqual(KaraokeOptions(defaults: defaults).cheerVolume, 1, "clamped")
        XCTAssertEqual(KaraokeOptions.Keys.cheerVolume, "custom.karaoke.cheerVolume")
        XCTAssertEqual(KaraokeOptions.Keys.cheerAuto, "custom.karaoke.cheerAuto")
        XCTAssertNotNil(SettingsCatalogue.excludedKeys[KaraokeOptions.Keys.cheerVolume])
        XCTAssertNotNil(SettingsCatalogue.excludedKeys[KaraokeOptions.Keys.cheerAuto])
    }

    func testTheTestHostNeverGetsARealPlayer() {
        XCTAssertTrue(AppRuntime.isUnitTesting)
        XCTAssertTrue(KaraokeCheer.livePlayer() is KaraokeCheerSilentPlayer, "the app's player plays nothing here")
    }

    // MARK: The recordings (read from the app bundle, never played)

    func testEveryTileHasARealRecordingOfTheRightShape() throws {
        let format = try XCTUnwrap(KaraokeCheerEnginePlayer.format)
        for sound in KaraokeCheerSound.allCases {
            let buffer = try XCTUnwrap(KaraokeCheerEnginePlayer.recording(sound, format: format),
                                       "\(sound.recording).m4a is bundled and readable")
            let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
            XCTAssertTrue((2...6).contains(seconds), "\(sound) is a short sound, not \(seconds) s")
            let samples = UnsafeBufferPointer(start: try XCTUnwrap(buffer.floatChannelData)[0], count: Int(buffer.frameLength))
            let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
            XCTAssertLessThan(peak, 0.8, "\(sound) has headroom (about −3 dBFS)")
            XCTAssertGreaterThan(peak, 0.4, "\(sound) is levelled up, not quiet")
            XCTAssertLessThan(abs(samples.last ?? 1), 0.02, "\(sound) fades out, no click at the end")
        }
    }

    // MARK: The sounds, as numbers

    func testEverySoundIsTheRightLengthLoudButNeverClipping() {
        for sound in KaraokeCheerSound.allCases {
            let samples = KaraokeCheerSynth.samples(sound)
            XCTAssertEqual(samples.count, Int(KaraokeCheerSynth.duration(sound) * 44_100), "\(sound)")
            XCTAssertTrue(samples.allSatisfy(\.isFinite), "\(sound)")
            let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
            XCTAssertEqual(peak, KaraokeCheerSynth.peak, accuracy: 1e-4, "\(sound) normalised to −3 dBFS")
            XCTAssertLessThan(peak, 1, "\(sound) never clips")
            let rms = (samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count)).squareRoot()
            XCTAssertGreaterThan(rms, 0.04, "\(sound) is not silent")
            // Not one click: the middle second holds sound too.
            let middle = samples[(samples.count / 2 - 11_025)..<(samples.count / 2 + 11_025)]
            let middleRMS = (middle.reduce(0.0) { $0 + Double($1 * $1) } / Double(middle.count)).squareRoot()
            XCTAssertGreaterThan(middleRMS, 0.03, "\(sound) sounds through its middle")
            XCTAssertLessThan(abs(samples[0]), 1e-3, "\(sound) fades in from silence")
            XCTAssertLessThan(abs(samples[samples.count - 1]), 1e-3, "\(sound) fades out to silence")
        }
    }

    func testTheSoundsAreTheSameEveryTimeAndDifferentFromEachOther() {
        let all = KaraokeCheerSound.allCases.map { KaraokeCheerSynth.samples($0) }
        XCTAssertEqual(KaraokeCheerSynth.samples(.laugh), all[2], "seeded: the same every time")
        for i in all.indices {
            for j in all.indices where j > i {
                let n = min(all[i].count, all[j].count)
                let difference = (0..<n).reduce(0.0) { $0 + Double(abs(all[i][$1] - all[j][$1])) } / Double(n)
                XCTAssertGreaterThan(difference, 0.01, "\(KaraokeCheerSound.allCases[i]) vs \(KaraokeCheerSound.allCases[j])")
            }
        }
    }

    func testTheApplauseIsMadeOfClaps() {
        // Claps are short bursts: the loudness swings from 10 ms window to
        // window far more than a steady tone's or a hiss's would.
        let samples = KaraokeCheerSynth.samples(.applause)
        let window = 441
        let levels = stride(from: 0, to: samples.count - window, by: window).map { start in
            (samples[start..<(start + window)].reduce(0.0) { $0 + Double($1 * $1) } / Double(window)).squareRoot()
        }
        let body = Array(levels[20..<200])
        let mean = body.reduce(0, +) / Double(body.count)
        let spread = (body.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(body.count)).squareRoot()
        XCTAssertGreaterThan(spread / mean, 0.15)
    }

    func testTheFiltersAndRandomNumbersBehave() {
        var a = KaraokeCheerRandom(seed: 7), b = KaraokeCheerRandom(seed: 7)
        for _ in 0..<100 {
            let x = a.unit()
            XCTAssertEqual(x, b.unit())
            XCTAssertTrue((0..<1).contains(x))
        }
        // A band-pass passes its centre at 0 dB and cuts far from it.
        func gain(_ frequency: Double) -> Double {
            var filter = KaraokeCheerFilter()
            filter.bandPass(1000, q: 2, rate: 44_100)
            var peak = 0.0
            for n in 0..<44_100 {
                let y = filter.process(sin(2 * .pi * frequency * Double(n) / 44_100))
                if n > 22_050 { peak = max(peak, abs(y)) }
            }
            return peak
        }
        XCTAssertEqual(gain(1000), 1, accuracy: 0.02)
        XCTAssertLessThan(gain(100), 0.1)
        XCTAssertLessThan(gain(10_000), 0.1)
    }

    func testTheLaneKeepsAboveDeepStacksAsTheStageSetsThem() throws {
        // Romanisation, translation and a backing line under one line lift
        // Stage's rows; the lane follows the plan the stage used.
        let deep = KaraokeStack(reading: true, translation: true, backing: true)
        let plan = KaraokeStackPlan(stacks: [0: deep], spaced: true)
        let plain = try XCTUnwrap(KaraokeCheerLane.lyricTop(look: .stage, height: 1080, scale: 1, spaced: true))
        let lifted = try XCTUnwrap(KaraokeCheerLane.lyricTop(look: .stage, height: 1080, scale: 1, spaced: true, plan: plan))
        XCTAssertLessThan(lifted, plain, "deep stacks raise the top row, so the lane's foot rises with it")
        let lane = KaraokeCheerLane(layer: CGSize(width: 1920, height: 1080), lyricTop: lifted)
        XCTAssertLessThan(lane.bottom, lifted)
    }

}
