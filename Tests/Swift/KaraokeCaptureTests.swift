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
        XCTAssertEqual(Self.split(channels, channel: nil), [0, 2.0 / 3, 4.0 / 3])
        XCTAssertNil(Self.split(channels, channel: 3), "no Input 4 on this device")
        XCTAssertNil(Self.split(channels, channel: -1))
        XCTAssertEqual(Self.split([[0.5, 0.25]], channel: nil), [0.5, 0.25], "one channel is not scaled")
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
}
