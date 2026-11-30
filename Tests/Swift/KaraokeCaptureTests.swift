import XCTest
@testable import VersoCustom

/// Karaoke scoring, round 3: what the capture does with a device's buffers,
/// through the same frame cutter and channel split the real capture uses.
/// No microphone is opened: `KaraokeMicrophone` and `KaraokeDeviceCapture`
/// are never made here; buffers come from `SampleInput`, a fake.
final class KaraokeCaptureTests: XCTestCase {
    /// A fake device input fed synthetic buffers, as a tap would deliver
    /// them: split for its pick by `KaraokeChannelSplit`, cut and analysed by
    /// `KaraokeFrameCutter`, then handed on like the real input's frames.
    final class SampleInput: KaraokeAudioInput {
        private var onFrame: ((KaraokeInputFrame) -> Void)?
        private var cutter = KaraokeFrameCutter()
        private(set) var pick: KaraokeMicPick?
        var isRunning: Bool { onFrame != nil }
        func authorize(_ done: @escaping (Bool) -> Void) { done(true) }
        func start(pick: KaraokeMicPick, onFrame: @escaping (KaraokeInputFrame) -> Void) throws {
            self.pick = pick
            self.onFrame = onFrame
            cutter.reset()
        }
        func stop() { onFrame = nil }

        /// One buffer of non-interleaved `channels`, starting at host time `host`.
        func feed(_ channels: [[Float]], rate: Double, at host: Double) {
            guard let onFrame, let pick else { return }
            guard let samples = KaraokeCaptureTests.split(channels, channel: pick.channel) else { return }
            for frame in cutter.push(samples, rate: rate, at: host) { onFrame(frame) }
        }

        /// A whole signal, in 1024-sample buffers from host time `host`.
        func play(_ channels: [[Float]], rate: Double, from host: Double, buffer: Int = 1024) {
            let count = channels.map(\.count).min() ?? 0
            var start = 0
            while start < count {
                let end = min(count, start + buffer)
                feed(channels.map { Array($0[start..<end]) }, rate: rate, at: host + Double(start) / rate)
                start = end
            }
        }
    }

    /// `KaraokeChannelSplit.samples` over Swift arrays.
    static func split(_ channels: [[Float]], channel: Int?) -> [Float]? {
        let count = channels.map(\.count).min() ?? 0
        let pointers = channels.map { samples -> UnsafeMutablePointer<Float> in
            let pointer = UnsafeMutablePointer<Float>.allocate(capacity: max(1, samples.count))
            pointer.initialize(from: samples, count: samples.count)
            return pointer
        }
        defer { pointers.forEach { $0.deallocate() } }
        return pointers.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return nil }
            return KaraokeChannelSplit.samples(base, width: channels.count, count: count, channel: channel)
        }
    }

    // MARK: Splitting a device's buffer

    func testEachPickReadsItsOwnChannelAndOnlyTheWholeDeviceIsMixed() {
        let channels: [[Float]] = [[1, 1, 1], [0, 2, 4], [-1, -1, -1]]
        XCTAssertEqual(Self.split(channels, channel: 1), [0, 2, 4])
        XCTAssertEqual(Self.split(channels, channel: 2), [-1, -1, -1])
        XCTAssertEqual(Self.split(channels, channel: nil), [0, 2.0 / 3, 4.0 / 3] as [Float])
        XCTAssertNil(Self.split(channels, channel: 3), "no Input 4 on this device")
        XCTAssertNil(Self.split(channels, channel: -1))
        XCTAssertEqual(Self.split([[0.5, 0.25]] as [[Float]], channel: nil), [0.5, 0.25] as [Float], "one channel is not scaled")
    }

    // MARK: Cutting frames

    func testFramesEveryTenMillisecondsStampedAtTheirCentre() throws {
        var cutter = KaraokeFrameCutter()
        let rate = 44_100.0
        let tone = KaraokeScoringTests.sine(220, sampleRate: rate, count: 44_100)
        var frames: [KaraokeInputFrame] = []
        var start = 0
        while start < tone.count {
            let end = min(tone.count, start + 1024)
            frames += cutter.push(Array(tone[start..<end]), rate: rate, at: 500 + Double(start) / rate)
            start = end
        }
        // (44 100 − 2048) / 441 + 1 frames.
        XCTAssertEqual(frames.count, (44_100 - 2048) / 441 + 1)
        XCTAssertEqual(frames[0].hostTime, 500 + 1024 / rate, accuracy: 1e-9)
        XCTAssertEqual(frames[1].hostTime - frames[0].hostTime, 0.01, accuracy: 1e-9)
        for frame in frames { XCTAssertEqual(try XCTUnwrap(frame.reading.hz), 220, accuracy: 2.2) }
    }

    func testHighRatesAreDecimated() throws {
        XCTAssertEqual(KaraokeFrameCutter.decimation(for: 44_100), 1)
        XCTAssertEqual(KaraokeFrameCutter.decimation(for: 96_000), 2)
        XCTAssertEqual(KaraokeFrameCutter.decimation(for: 192_000), 4)
        var cutter = KaraokeFrameCutter()
        let frames = cutter.push(KaraokeScoringTests.sine(440, sampleRate: 96_000, count: 9_600), rate: 96_000, at: 0)
        XCTAssertEqual(cutter.sampleRate, 48_000)
        XCTAssertFalse(frames.isEmpty)
        XCTAssertEqual(try XCTUnwrap(frames.first?.reading.hz), 440, accuracy: 4.4)
    }

    func testAGapInTheStreamStartsTheFramesOver() {
        var cutter = KaraokeFrameCutter()
        let rate = 48_000.0
        let piece = KaraokeScoringTests.sine(330, sampleRate: rate, count: 1500)
        XCTAssertEqual(cutter.push(piece, rate: rate, at: 10).count, 0, "1500 samples: no frame yet")
        // The next buffer arrives 2 s later (the device reopened): the 1500
        // samples waiting don't join it, so its frames are stamped from it.
        let frames = cutter.push(KaraokeScoringTests.sine(330, sampleRate: rate, count: 2048), rate: rate, at: 12)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].hostTime, 12 + 1024 / rate, accuracy: 1e-9)
    }

    // MARK: Two picks on one device, each scored on its own

    func testTwoInputsOfOneDeviceGoToTheirOwnSessions() throws {
        let rate = 48_000.0
        let count = Int(rate * 1.0)
        // Input 1 sings A3, Input 2 sings E4; nothing else on the device.
        let device: [[Float]] = [KaraokeScoringTests.tone(220, sampleRate: rate, count: count),
                                 KaraokeScoringTests.tone(329.63, sampleRate: rate, count: count)]
        var sessions: [KaraokeScoringSession] = []
        var inputs: [SampleInput] = []
        for channel in 0..<2 {
            let input = SampleInput()
            let session = KaraokeScoringSession(lines: KaraokeScoringTests.song, input: input,
                                                songTime: { $0 - 100 }, onLive: { _ in })
            try session.start(pick: KaraokeMicPick(uid: "interface", channel: channel))
            sessions.append(session)
            inputs.append(input)
        }
        for input in inputs { input.play(device, rate: rate, from: 100) }
        for (session, expected) in zip(sessions, [57.0, 64.0]) {
            session.drain()
            let notes = session.live.trail.compactMap(\.midi)
            XCTAssertGreaterThan(notes.count, 40)
            for note in notes { XCTAssertEqual(note, expected, accuracy: 0.5) }
        }
    }

    // MARK: Octave leaps and glides, from samples, through the real smoother

    /// A phase-continuous sine following `hz(t)`, at a steady level.
    static func sweep(seconds: Double, rate: Double, amplitude: Double = 0.3, hz: (Double) -> Double) -> [Float] {
        var phase = 0.0
        return (0..<Int(seconds * rate)).map { index in
            phase += 2 * .pi * hz(Double(index) / rate) / rate
            return Float(amplitude * sin(phase))
        }
    }

    /// Plays `signal` through a fake input into the real session (smoother
    /// and scorer) and returns the trail: (song time, MIDI) of voiced points.
    static func trail(of signal: [Float], rate: Double) throws -> [(time: Double, midi: Double)] {
        let input = SampleInput()
        let session = KaraokeScoringSession(lines: KaraokeScoringTests.song, input: input,
                                            songTime: { $0 - 100 }, onLive: { _ in })
        try session.start(pick: KaraokeMicPick(uid: "fake"))
        input.play([signal], rate: rate, from: 100)
        session.drain()
        XCTAssertLessThan(Double(signal.count) / rate, KaraokeScoring.trailSeconds, "the whole signal is in the trail")
        return session.live.trail.compactMap { point in point.midi.map { (point.time, $0) } }
    }

    /// The settle window after a leap (s): the 2048-sample analysis frame
    /// straddles the leap for about ±23 ms, then the smoother takes 3 frames
    /// to accept the new octave and its 5-frame median moves over. Points
    /// from 30 ms before to 100 ms after a leap are not checked.
    static let settleBefore = 0.03
    static let settleAfter = 0.10

    /// A legato octave leap up and back down (A3 → A4 → A3, no gap, no dip):
    /// the trail follows within ±50 cents of the true note outside the
    /// settle window. Before round 3 the smoother folded the A4 back to A3
    /// for as long as it was held.
    func testALegatoOctaveLeapIsFollowed() throws {
        for rate in [44_100.0, 48_000.0] {
            let leaps = [0.6, 1.2]
            let truth: (Double) -> Double = { t in t >= leaps[0] && t < leaps[1] ? 69 : 57 }
            let signal = Self.sweep(seconds: 1.8, rate: rate) { KaraokePitch.hz(midi: truth($0)) }
            let points = try Self.trail(of: signal, rate: rate)
            var checked = 0, high = 0
            for point in points {
                guard !leaps.contains(where: { point.time > $0 - Self.settleBefore && point.time < $0 + Self.settleAfter })
                else { continue }
                XCTAssertEqual(point.midi, truth(point.time), accuracy: 0.5, "at \(point.time) s, \(rate) Hz")
                checked += 1
                if truth(point.time) == 69 { high += 1 }
            }
            XCTAssertGreaterThan(checked, 130, "\(rate) Hz")
            XCTAssertGreaterThan(high, 45, "the held A4 is in the trail, \(rate) Hz")
        }
    }

    /// A glide over two octaves (A2 to A4 in 2.4 s, 10 cents a frame), held
    /// at each end: the trail follows within ±50 cents all the way.
    func testATwoOctaveGlideIsFollowed() throws {
        let rate = 44_100.0
        let truth: (Double) -> Double = { t in 45 + 24 * min(1, max(0, (t - 0.3) / 2.4)) }
        let signal = Self.sweep(seconds: 3.0, rate: rate) { KaraokePitch.hz(midi: truth($0)) }
        let points = try Self.trail(of: signal, rate: rate)
        XCTAssertGreaterThan(points.count, 270)
        for point in points {
            XCTAssertEqual(point.midi, truth(point.time), accuracy: 0.5, "at \(point.time) s")
        }
        XCTAssertEqual(points.last?.midi ?? 0, 69, accuracy: 0.1)
        XCTAssertEqual(points.first?.midi ?? 0, 45, accuracy: 0.1)
    }
}
