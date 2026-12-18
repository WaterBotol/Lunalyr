import Accelerate
import Metal
import XCTest
@testable import VersoCustom

/// Taking the vocal out of a song in pieces, with stand-ins for the model:
/// the spectrum and back, the cross-fade, what is passed over, the song's
/// clock, and Apple's isolation when the model fails. The model itself is
/// measured offline (work/melody-trial).
final class KaraokeSongVoiceTests: XCTestCase {
    /// Calls the whole mix the vocal.
    final class Whole: KaraokeVocalModel {
        var pieces = 0
        func vocal(left: [Float], right: [Float]) throws -> [Float] {
            XCTAssertEqual(left.count, KaraokeSongVoice.segment)
            XCTAssertEqual(right.count, left.count)
            pieces += 1
            return vDSP.multiply(0.5, vDSP.add(left, right))
        }
    }
    final class Failing: KaraokeVocalModel {
        func vocal(left: [Float], right: [Float]) throws -> [Float] { throw KaraokeSCNet.Failure.output }
    }

    private static func noise(_ count: Int, seed: UInt64 = 3) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(Double(state >> 33) / Double(UInt32.max >> 1) - 0.5) * 0.2
        }
    }
    private static func tone(_ hz: Double, _ seconds: Double, rate: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { Float(0.2 * sin(2 * .pi * hz * Double($0) / rate)) }
    }
    /// A held note with five harmonics, as a voice has: SwiftF0 is trained
    /// on voices and instruments and is unsure of a bare sine (0.84 at G4).
    static func sung(_ hz: Double, _ seconds: Double, rate: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { i -> Float in
            var s = 0.0
            for h in 1...5 { s += sin(2 * .pi * hz * Double(h) * Double(i) / rate) / Double(h) }
            return Float(0.12 * s)
        }
    }
    private func worst(_ a: ArraySlice<Float>, _ b: ArraySlice<Float>) -> Float {
        zip(a, b).map { abs($0 - $1) }.max() ?? .infinity
    }

    func testTheSpectrumAndBack() throws {
        let transform = try XCTUnwrap(KaraokeSCNet.STFT())
        let x = Self.noise(KaraokeSongVoice.segment)
        let spectrum = transform.forward(x)
        let back = transform.inverse(real: spectrum.real, imaginary: spectrum.imaginary)
        XCTAssertEqual(back.count, KaraokeSCNet.padded)
        XCTAssertLessThan(worst(back[..<x.count], x[...]), 1e-4)
        // A cosine in the middle of bin 100: half its 4,096 samples, over 64.
        let cosine = (0..<KaraokeSongVoice.segment).map { Float(cos(2 * .pi * 100 * Double($0) / 4_096)) }
        let found = transform.forward(cosine)
        let at = 100 * KaraokeSCNet.frames + 200
        XCTAssertEqual(hypot(found.real[at], found.imaginary[at]), 32, accuracy: 0.05)
        XCTAssertEqual(hypot(found.real[at + KaraokeSCNet.frames], found.imaginary[at + KaraokeSCNet.frames]), 0, accuracy: 0.05)
    }

    func testPiecesJoinIntoTheSameSound() throws {
        let model = Whole(), voice = KaraokeSongVoice(model: model)
        let l = Self.noise(1_200_000), r = Self.noise(1_200_000, seed: 9)
        var pieces: [KaraokeSongVoice.Piece] = []
        for at in stride(from: 0, to: l.count, by: 4_410) {
            let end = min(l.count, at + 4_410)
            pieces += try voice.push(left: Array(l[at..<end]), right: Array(r[at..<end])) { _ in true }
        }
        pieces += try voice.flush { _ in true }.map { [$0] } ?? []
        let mix = vDSP.multiply(0.5, vDSP.add(l, r))
        let made = pieces.flatMap(\.voice), kept = pieces.flatMap(\.mix)
        XCTAssertEqual(made.count, l.count)
        XCTAssertEqual(kept, mix)
        XCTAssertLessThan(worst(made[...], mix[...]), 1e-4)
        XCTAssertEqual(model.pieces, 3)
        XCTAssertNil(try voice.flush { _ in true })
    }

    func testPiecesWithNoSingingOrNoSoundArePassedOver() throws {
        let model = Whole(), voice = KaraokeSongVoice(model: model)
        let x = Self.noise(KaraokeSongVoice.segment * 3)
        // Sung only from sample 900,000: the pieces that reach it are made.
        var pieces = try voice.push(left: x, right: x) { $0.upperBound > 900_000 }
        pieces += try voice.flush { $0.upperBound > 900_000 }.map { [$0] } ?? []
        let made = pieces.flatMap(\.voice)
        XCTAssertEqual(made.count, x.count)
        XCTAssertTrue(made[..<KaraokeSongVoice.stride].allSatisfy { $0 == 0 })
        XCTAssertLessThan(worst(made[900_000...], x[900_000...]), 1e-4)
        let before = model.pieces
        let quiet = [Float](repeating: 0, count: KaraokeSongVoice.segment)
        XCTAssertEqual(try voice.push(left: quiet, right: quiet) { _ in true }.count, 1)
        XCTAssertEqual(model.pieces, before)
    }

    func testOtherRatesArriveInTimeAndInTune() throws {
        for rate in [44_100.0, 48_000, 96_000] {
            let resampler = try XCTUnwrap(KaraokeStereoResampler(rate: rate))
            let x = Self.tone(1_000, 2, rate: rate)
            var made: [Float] = [], other: [Float] = []
            for at in stride(from: 0, to: x.count, by: 512) {
                let part = Array(x[at..<min(x.count, at + 512)])
                let out = resampler.push(left: part, right: vDSP.multiply(-1, part))
                made += out.left
                other += out.right
            }
            let want = Self.tone(1_000, 2, rate: KaraokeSongVoice.rate)
            XCTAssertGreaterThan(made.count, want.count - 2_000, "\(rate)")
            XCTAssertLessThan(worst(made[4_410..<80_000], want[4_410..<80_000]), 0.005, "\(rate): not shifted")
            XCTAssertEqual(other, vDSP.multiply(-1, made))
        }
    }

    // MARK: The feed

    private func heard(_ model: KaraokeVocalModel?, sung: [ClosedRange<Double>]? = nil, latency: Double = 0,
                       stemPitch: KaraokeTuneFeed.StemPitch = .swiftF0) async throws -> KaraokeTuneFeed.Heard {
        // 15 s of G4 from song second 30, 600 s paused, then 15 s of A4.
        let clock = KaraokeSongClock(), rate = 48_000.0
        let feed = KaraokeTuneFeed(songTime: { clock.songTime(atHost: $0) }, makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) },
                                   makeModel: model.map { model in { model } }, stemPitch: stemPitch)
        feed.setSung(sung)
        feed.setLatency(latency)
        for (host, song, hz) in [(1_000.0, 30.0, 392.0), (1_615, 45, 440)] {
            clock.set(song: song, host: host, playing: true)
            let x = Self.sung(hz, 15, rate: rate)
            for at in stride(from: 0, to: x.count, by: 4_800) {
                x[at..<(at + 4_800)].withUnsafeBufferPointer {
                    feed.push(left: $0.baseAddress!, right: nil, count: 4_800, rate: rate, host: host + Double(at) / rate)
                }
            }
            clock.set(song: song + 15, host: host + 15, playing: false)
        }
        let found = await feed.finished()
        return try XCTUnwrap(found)
    }

    private func check(_ heard: KaraokeTuneFeed.Heard, _ range: ClosedRange<Double>, _ midi: Double, line: UInt = #line) {
        let frames = heard.frames.filter { range.contains($0.time) }
        XCTAssertGreaterThan(Double(frames.filter(\.confident).count) / 100, 0.9 * (range.upperBound - range.lowerBound), line: line)
        for frame in frames where frame.confident { XCTAssertEqual(frame.midi ?? 0, midi, accuracy: 0.1, line: line) }
    }

    func testTheSongsTimeIsTakenAsItComes() async throws {
        try XCTSkipUnless(KaraokeTuneFeed.usable)
        for latency in [0.0, 0.25] {
            let found = try await heard(Whole(), latency: latency)
            XCTAssertEqual(found.hearing, KaraokeTune.stemHearing)
            check(found, 30.4...44.8, 67)
            check(found, 45.4...59.8, 69)
            XCTAssertEqual(found.frames.first?.time ?? 0, 30 + latency, accuracy: 0.1)
            XCTAssertEqual(found.frames.last?.time ?? 0, 60 + latency, accuracy: 0.1)
        }
        let model = Whole()
        let some = try await heard(model, sung: [52...55])
        XCTAssertTrue(some.frames.filter { $0.confident }.allSatisfy { $0.time > 44.9 })
        check(some, 52...55, 69)
        let byApple = try await heard(nil)
        XCTAssertEqual(byApple.hearing, 0)
        check(byApple, 30.4...44.8, 67)
        check(byApple, 45.4...59.8, 69)
    }

    /// SCNet's vocal by SwiftF0 by default, by YIN only where asked (the
    /// trial), and Apple's isolation by YIN whatever is asked; each listen
    /// says which, and SwiftF0's frames are on the same 10 ms grid.
    func testWhichWayTheVocalIsHeard() async throws {
        try XCTSkipUnless(KaraokeTuneFeed.usable)
        for (way, hearing) in [(KaraokeTuneFeed.StemPitch.swiftF0, KaraokeTune.stemHearing), (.yin(.stem), KaraokeTune.yinStemHearing),
                               (.yin(.strict), 1)] {
            let found = try await heard(Whole(), stemPitch: way)
            XCTAssertEqual(found.hearing, hearing, "\(way)")
            check(found, 30.4...44.8, 67)
            check(found, 45.4...59.8, 69)
            let steps = zip(found.frames.dropFirst(), found.frames).map { $0.time - $1.time }.filter { $0 < 1 }
            XCTAssertEqual(steps.min() ?? 0, 0.01, accuracy: 0.001, "\(way)")
            // Every way lands on the 10 ms grid; YIN may leave a few frames
            // out at a piece's seam (as it always has), SwiftF0 leaves none.
            XCTAssertTrue(steps.allSatisfy { abs($0 / 0.01 - ($0 / 0.01).rounded()) < 0.1 }, "\(way)")
            if way == .swiftF0 { XCTAssertEqual(steps.max() ?? 0, 0.01, accuracy: 0.001) }
            // SwiftF0 has no steadiness gate.
            if way == .swiftF0 { XCTAssertFalse(found.frames.contains { $0.rejected == .unsteady }) }
        }
        for way in [KaraokeTuneFeed.StemPitch.swiftF0, .yin(.stem)] {
            let byApple = try await heard(nil, stemPitch: way)
            XCTAssertEqual(byApple.hearing, 0)
            check(byApple, 45.4...59.8, 69)
        }
    }

    /// A skip noticed 2 s late, through the model: the last of the old
    /// stretch goes, a replayed part is there once, and what was passed over
    /// as not sung still counts as heard.
    func testASkipCutsTheStretch() async throws {
        try XCTSkipUnless(KaraokeTuneFeed.usable)
        let clock = KaraokeSongClock(), rate = 48_000.0
        let feed = KaraokeTuneFeed(songTime: { clock.songTime(atHost: $0) }, makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) },
                                   makeModel: { Whole() })
        feed.setSung([0...22, 45...50])
        func play(_ hz: Double, _ seconds: Double, host: Double) {
            let x = Self.sung(hz, seconds, rate: rate)
            for at in stride(from: 0, to: x.count, by: 4_800) {
                x[at..<(at + 4_800)].withUnsafeBufferPointer {
                    feed.push(left: $0.baseAddress!, right: nil, count: 4_800, rate: rate, host: host + Double(at) / rate)
                }
            }
        }
        // 0…20 in G4, then 2 s of A4 told as 20…22 that is really from 10 on.
        clock.set(song: 0, host: 1_000, playing: true)
        play(392, 20, host: 1_000)
        play(440, 2, host: 1_020)
        clock.set(song: 12, host: 1_022, playing: true)
        feed.cut(after: 1_019.5)
        play(440, 38, host: 1_022)
        let found = await feed.finished(at: 1_060)
        let heard = try XCTUnwrap(found)
        XCTAssertEqual(heard.hearing, KaraokeTune.stemHearing)
        check(heard, 0.5...11.5, 67)
        check(heard, 12.5...21.5, 69)
        check(heard, 45.5...49.5, 69)
        XCTAssertEqual(heard.frames.map(\.time), heard.frames.map(\.time).sorted())
        XCTAssertLessThan(Double(heard.frames.count), 5_100, "each part once")
        let parts = KaraokeTune.stretches(heard.frames.map(\.time))
        XCTAssertEqual(parts.reduce(0) { $0 + $1.upperBound - $1.lowerBound }, 50, accuracy: 1, "\(parts)")
    }

    /// A failing model leaves the listen to Apple's, and later ones too.
    func testAModelThatFails() async throws {
        try XCTSkipUnless(KaraokeTuneFeed.usable)
        defer { KaraokeTuneFeed.tryAgain() }
        let found = try await heard(Failing())
        XCTAssertEqual(found.hearing, 0)
        check(found, 45.4...59.8, 69)
        XCTAssertFalse(KaraokeTuneFeed.usable)
        let model = Whole()
        let next = try await heard(model)
        XCTAssertEqual(next.hearing, 0)
        XCTAssertEqual(model.pieces, 0)
        check(next, 30.4...44.8, 67)
    }

    func testTheModelIsInTheApp() {
        XCTAssertNotNil(Bundle.main.url(forResource: "SCNet", withExtension: "mlmodelc"))
    }

    /// The real model on this Mac's GPU: held after a piece, it kept about
    /// 900 MB (Test Build 200's footprint); let go, the app is back near where
    /// it was. Twice, so the second load from the first's cache is measured.
    func testTheModelLetsGoOfItsMemoryBetweenPieces() throws {
        #if arch(arm64)
        // A CI runner's virtual GPU isn't what the model is measured on.
        guard let gpu = MTLCreateSystemDefaultDevice()?.name, !gpu.contains("Paravirtual") else {
            throw XCTSkip("SCNet's memory is measured on a real Apple GPU")
        }
        guard let model = KaraokeSCNet() else { throw XCTSkip("no GPU model on \(gpu)") }
        let left = Self.noise(KaraokeSongVoice.segment, seed: 5), right = Self.noise(KaraokeSongVoice.segment, seed: 7)
        let before = Self.footprint()
        for _ in 0..<2 {
            let voice = try model.vocal(left: left, right: right)
            XCTAssertEqual(voice.count, KaraokeSongVoice.segment)
            // The GPU's buffers go a moment after the model.
            var after = Self.footprint()
            for _ in 0..<40 where after - before > 250 {
                Thread.sleep(forTimeInterval: 0.1)
                after = Self.footprint()
            }
            XCTAssertLessThan(after - before, 250, "MB still held after a piece")
        }
        #else
        throw XCTSkip("Apple silicon only")
        #endif
    }

    /// This process's footprint (MB), as Activity Monitor's Memory shows it.
    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : .nan
    }
}
