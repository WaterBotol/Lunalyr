import SwiftUI
import XCTest
@testable import VersoCustom

/// Karaoke scoring, Tier 1: the pitch detector and the performance score,
/// on synthetic signals and synthetic singers only. Nothing here opens a
/// microphone: `KaraokeMicrophone` is never made, and the session is driven
/// through a fake input.
final class KaraokeScoringTests: XCTestCase {
    // MARK: Synthesis

    /// A seeded generator (SplitMix64), so every run is the same.
    struct Seeded {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        /// Uniform in −1…1.
        mutating func signed() -> Double { Double(next() >> 11) / Double(1 << 53) * 2 - 1 }
    }

    /// A voice-like tone: a fundamental and two quieter harmonics.
    static func tone(_ hz: Double, sampleRate: Double, count: Int, amplitude: Double = 0.3) -> [Float] {
        (0..<count).map { index in
            let phase = 2 * Double.pi * hz * Double(index) / sampleRate
            return Float(amplitude * (sin(phase) + 0.4 * sin(2 * phase) + 0.2 * sin(3 * phase)) / 1.6)
        }
    }

    static func sine(_ hz: Double, sampleRate: Double, count: Int, amplitude: Double = 0.3) -> [Float] {
        (0..<count).map { Float(amplitude * sin(2 * Double.pi * hz * Double($0) / sampleRate)) }
    }

    // MARK: Pitch

    func testSinesWithinOnePercent() {
        for rate in [44_100.0, 48_000.0] {
            for hz in [110.0, 220.0, 440.0] {
                for signal in [Self.sine(hz, sampleRate: rate, count: KaraokePitch.frameLength),
                               Self.tone(hz, sampleRate: rate, count: KaraokePitch.frameLength)] {
                    let reading = KaraokePitch.analyse(signal, sampleRate: rate)
                    let found = try? XCTUnwrap(reading.hz, "\(hz) Hz at \(rate)")
                    XCTAssertEqual(found ?? 0, hz, accuracy: hz * 0.01, "\(hz) Hz at \(rate)")
                    XCTAssertGreaterThan(reading.clarity, 0.85)
                }
            }
        }
    }

    func testSinesThroughNoise() {
        var random = Seeded(state: 7)
        for hz in [110.0, 220.0, 440.0] {
            // About 12 dB signal-to-noise.
            let signal = Self.tone(hz, sampleRate: 44_100, count: KaraokePitch.frameLength, amplitude: 0.3)
                .map { $0 + Float(0.09 * random.signed()) }
            let reading = KaraokePitch.analyse(signal, sampleRate: 44_100)
            XCTAssertEqual(reading.hz ?? 0, hz, accuracy: hz * 0.01, "\(hz) Hz in noise")
        }
    }

    func testSilenceAndNoiseAreUnvoiced() {
        let silence = [Float](repeating: 0, count: KaraokePitch.frameLength)
        XCTAssertNil(KaraokePitch.analyse(silence, sampleRate: 44_100).hz)
        XCTAssertEqual(KaraokePitch.analyse(silence, sampleRate: 44_100).rms, 0)
        var random = Seeded(state: 11)
        for _ in 0..<20 {
            let noise = (0..<KaraokePitch.frameLength).map { _ in Float(0.2 * random.signed()) }
            XCTAssertNil(KaraokePitch.analyse(noise, sampleRate: 44_100).hz)
        }
        // A tone too quiet to be singing.
        XCTAssertNil(KaraokePitch.analyse(Self.sine(220, sampleRate: 44_100, count: 2048, amplitude: 0.001),
                                          sampleRate: 44_100).hz)
    }

    /// 2 s of a 220 Hz voice with a 5.5 Hz ±50-cent vibrato, tracked every
    /// 10 ms: the vibrato is found at its rate.
    func testVibratoIsDetected() throws {
        let rate = 44_100.0
        let count = Int(2.0 * rate)
        var phase = 0.0
        let signal: [Float] = (0..<count).map { index in
            let t = Double(index) / rate
            let hz = 220 * pow(2, 50 * sin(2 * .pi * 5.5 * t) / 1200)
            phase += 2 * .pi * hz / rate
            return Float(0.3 * (sin(phase) + 0.4 * sin(2 * phase)) / 1.4)
        }
        let cents = Self.track(signal, sampleRate: rate).compactMap { $0 }.map { KaraokePitch.cents($0, from: 220) }
        XCTAssertGreaterThan(cents.count, 150)
        let found = try XCTUnwrap(KaraokeScorer.vibrato(cents, fps: 100))
        XCTAssertEqual(found.rate, 5.5, accuracy: 0.4)
        XCTAssertGreaterThan(found.extent, 25)
        // A plain held note has none, and a slow irregular wobble isn't vibrato.
        XCTAssertNil(KaraokeScorer.vibrato([Double](repeating: 0, count: 120), fps: 100))
        let wobble: [Double] = (0..<120).map { (i: Int) -> Double in
            let slow: Double = 40 * sin(Double(i) * 0.05 + 0.3), slower: Double = 25 * sin(Double(i) * 0.13)
            return slow + slower
        }
        XCTAssertNil(KaraokeScorer.vibrato(wobble, fps: 100))
    }

    /// Smoothed pitch every 10 ms over `signal`.
    static func track(_ signal: [Float], sampleRate: Double) -> [Double?] {
        var smoother = KaraokePitchSmoother()
        let hop = Int((KaraokePitch.hopSeconds * sampleRate).rounded())
        return stride(from: 0, through: signal.count - KaraokePitch.frameLength, by: hop).map { start in
            smoother.push(KaraokePitch.analyse(Array(signal[start..<(start + KaraokePitch.frameLength)]),
                                               sampleRate: sampleRate)).hz
        }
    }

    /// A reading whose frame could be any of `periods` (Hz: d′); YIN's own
    /// pick is `first`.
    private static func reading(_ first: Double, _ periods: [(Double, Double)]) -> KaraokePitchReading {
        KaraokePitchReading(hz: first, clarity: 0.9, rms: 0.1,
                            candidates: periods.map { KaraokePitchCandidate(hz: $0.0, aperiodicity: $0.1) })
    }

    /// YIN's pick slips to a half or double for longer than the octave fold
    /// waits, while the true period is still there: the note doesn't move.
    func testALongOctaveSlipDoesNotMoveTheNote() {
        // Down: twice the period is a little clearer (a creaky voice). Up:
        // half the period gets under YIN's threshold, so it is picked first,
        // but the whole one is clearer (it always is).
        for (slip, whole, slipped) in [(110.0, 0.12, 0.08), (440, 0.03, 0.13)] {
            var smoother = KaraokePitchSmoother()
            var out: [Double?] = []
            for frame in 0..<40 {
                let slipping = (15..<23).contains(frame)
                out.append(smoother.push(Self.reading(slipping ? slip : 220, slipping ? [(220, whole), (slip, slipped)]
                                                      : [(220, 0.03), (110, 0.05)])).hz)
            }
            for value in out.dropFirst() { XCTAssertEqual(value ?? 0, 220, accuracy: 0.5, "slip to \(slip)") }
        }
    }

    /// Half the true period, under YIN's threshold but less clear than the
    /// whole one, for a whole second: never taken, at a note's start or in it.
    func testAClearerWholePeriodIsKept() {
        for lead in [0, 20] {
            var smoother = KaraokePitchSmoother()
            for _ in 0..<lead { _ = smoother.push(Self.reading(220, [(220, 0.03)])) }
            for frame in 0..<100 {
                let hz = smoother.push(Self.reading(440, [(440, 0.10), (220, 0.03)])).hz
                if frame > 0 { XCTAssertEqual(hz ?? 0, 220, accuracy: 0.5, "frame \(frame) after \(lead)") }
            }
        }
    }

    /// A note sung an octave up (its half is as clear as itself) and one a
    /// fifth up are both reached within 0.12 s.
    func testASungLeapIsFollowed() {
        for target in [440.0, 330] {
            var smoother = KaraokePitchSmoother()
            var arrived: Int?
            for frame in 0..<60 {
                let after = frame >= 20
                let reading = after ? Self.reading(target, [(target, 0.02), (target / 2, 0.02)])
                    : Self.reading(220, [(220, 0.02), (110, 0.02)])
                if after, arrived == nil, let hz = smoother.push(reading).hz {
                    if abs(hz - target) < 1 { arrived = frame - 20 }
                } else if !after || arrived != nil {
                    let hz = smoother.push(reading).hz
                    if arrived != nil { XCTAssertEqual(hz ?? 0, target, accuracy: 1) }
                }
            }
            XCTAssertLessThanOrEqual(arrived ?? 99, 12, "to \(target)")
        }
    }

    func testSmootherFoldsOctaveSlips() {
        var smoother = KaraokePitchSmoother()
        var out: [Double?] = []
        for hz in [220.0, 220, 220, 220, 440, 220, 220] {
            out.append(smoother.push(KaraokePitchReading(hz: hz, clarity: 0.9, rms: 0.1)).hz)
        }
        XCTAssertNil(out[0], "one voiced frame alone isn't singing yet")
        for value in out.dropFirst() { XCTAssertEqual(value ?? 0, 220, accuracy: 0.01) }
    }

    /// One or two frames an octave off are slips and folded; a third in a
    /// row is a sung octave, and the smoother moves to it.
    func testSmootherFoldsSlipsButTakesALastingOctave() {
        func run(_ pitches: [Double]) -> [Double?] {
            var smoother = KaraokePitchSmoother()
            return pitches.map { smoother.push(KaraokePitchReading(hz: $0, clarity: 0.9, rms: 0.1)).hz }
        }
        let twoSlips = run([220, 220, 220, 220, 440, 440, 220, 220])
        for value in twoSlips.dropFirst() { XCTAssertEqual(value ?? 0, 220, accuracy: 0.01) }
        let down = run([220, 220, 220, 220, 110, 110, 220])
        for value in down.dropFirst() { XCTAssertEqual(value ?? 0, 220, accuracy: 0.01) }
        let leap = run([220, 220, 220, 220, 440, 440, 440, 440, 440])
        XCTAssertEqual(leap[5] ?? 0, 220, accuracy: 0.01, "two frames: still folded")
        XCTAssertEqual(leap[6] ?? 0, 440, accuracy: 0.01, "the third: taken, the folded two unfolded")
        XCTAssertEqual(leap[8] ?? 0, 440, accuracy: 0.01)
        let dive = run([440, 440, 440, 440, 220, 220, 220, 220])
        XCTAssertEqual(dive[6] ?? 0, 220, accuracy: 0.01, "and down")
        XCTAssertEqual(KaraokePitchSmoother.octaveAccept, 3)
    }

    // MARK: A song and synthetic singers

    /// Eight word-timed lines: three short words then a held one (1.2 s),
    /// with a 6 s instrumental break after the fourth.
    static let song: [LyricsFetcher.Line] = {
        var lines: [LyricsFetcher.Line] = []
        var start = 2.0
        for index in 0..<8 {
            if index == 4 {
                lines.append(LyricsFetcher.Line(start: start, end: start + 6, text: "", words: [], isInstrumental: true))
                start += 6
            }
            var words: [LyricsFetcher.Word] = []
            var cursor = start
            for (n, text) in ["we", "sing", "the", "night"].enumerated() {
                let length = n == 3 ? 1.2 : 0.4
                words.append(LyricsFetcher.Word(text: text, start: cursor, end: cursor + length))
                cursor += length + 0.1
            }
            lines.append(LyricsFetcher.Line(start: start, end: cursor + 0.2, text: "we sing the night", words: words,
                                            isInstrumental: false, wordTimed: true))
            start = cursor + 0.6
        }
        return lines
    }()

    struct Singer {
        var offset = 0.0
        /// Each onset moved by up to ± this (s).
        var jitter = 0.0
        var silent = false
        /// Words run into each other with no gap.
        var legato = false
        /// Irregular wobble on held words (± cents).
        var wobble = 0.0
        /// Vibrato on held words: rate (Hz), extent (± cents).
        var vibrato: (rate: Double, extent: Double)?
        var seed: UInt64 = 1
    }

    /// The melody: a different note on each word, over an octave and a third.
    static let melody = [0.0, 4, 7, 12, 9, 5, 2, 14, 11, 7, 4, 0]

    /// Frames every 10 ms from 0 to the song's end + 2 s, as `singer` sings
    /// `lines` (their words, estimated for line-timed lines).
    static func perform(_ lines: [LyricsFetcher.Line], _ singer: Singer) -> [KaraokeFrame] {
        let song = KaraokeScoringSong(lines: lines)
        var random = Seeded(state: singer.seed)
        struct Note { var on: Double; var off: Double; var hz: Double; var level: Double; var held: Bool; var phase: Double }
        var notes: [Note] = []
        for (index, word) in song.words.enumerated() {
            let on = word.start + singer.offset + singer.jitter * random.signed()
            let nextStart = index + 1 < song.words.count ? song.words[index + 1].start + singer.offset : .infinity
            let off = singer.legato && song.words.indices.contains(index + 1) && song.words[index + 1].line == word.line
                ? nextStart : word.end + singer.offset - 0.03
            let hz = 196 * pow(2, melody[index % melody.count] / 12)
            let level = song.words[index].line % 2 == 0 ? 0.08 : 0.16
            notes.append(Note(on: on, off: max(off, on + 0.08), hz: hz, level: level,
                              held: word.end - word.start >= 1.0, phase: 6 * random.signed()))
        }
        let end = (song.lines.last?.end ?? 0) + 2
        var frames: [KaraokeFrame] = []
        var t = 0.0
        var noteIndex = 0
        while t <= end {
            while noteIndex < notes.count && notes[noteIndex].off <= t { noteIndex += 1 }
            // The latest note that has begun and not ended (onsets may cross).
            var sounding: Note?
            for note in notes[max(0, noteIndex - 2)..<min(notes.count, noteIndex + 3)] where note.on <= t && t < note.off {
                sounding = note
            }
            if !singer.silent, let note = sounding {
                let age = t - note.on
                var cents = 3 * random.signed()
                if note.held {
                    if singer.wobble > 0 {
                        cents += singer.wobble * (0.6 * sin(2 * .pi * 1.3 * age + note.phase) + 0.4 * sin(2 * .pi * 2.3 * age + 2 * note.phase))
                    }
                    if let v = singer.vibrato, age > 0.2 { cents += v.extent * sin(2 * .pi * v.rate * age) }
                }
                frames.append(KaraokeFrame(time: t, hz: note.hz * pow(2, cents / 1200),
                                           rms: note.level * (1 + 0.05 * random.signed())))
            } else {
                frames.append(KaraokeFrame(time: t, hz: nil, rms: 0.0005))
            }
            t = (t * 100 + 1).rounded() / 100
        }
        return frames
    }

    static func score(_ lines: [LyricsFetcher.Line], _ singer: Singer) -> (KaraokeScore, KaraokeScorer) {
        let scorer = KaraokeScorer(lines: lines)
        for frame in perform(lines, singer) { scorer.add(frame) }
        return (scorer.score(), scorer)
    }

    static func assertFinite(_ score: KaraokeScore, file: StaticString = #filePath, line: UInt = #line) {
        for (name, item) in score.items {
            XCTAssertTrue(item.points.isFinite, name, file: file, line: line)
            XCTAssertGreaterThanOrEqual(item.points, 0, name, file: file, line: line)
            XCTAssertLessThanOrEqual(item.points, item.outOf + 1e-9, name, file: file, line: line)
        }
    }

    // MARK: Scores

    func testWeightsAddToHundred() {
        XCTAssertEqual(KaraokeScoring.presencePoints + KaraokeScoring.timingPoints + KaraokeScoring.steadinessPoints
                       + KaraokeScoring.expressionPoints + KaraokeScoring.pitchPoints, 100)
        XCTAssertEqual(KaraokeScore.label, "Performance score (no melody data)")
    }

    func testOnTimeSteadySingerScoresHigh() {
        let (score, scorer) = Self.score(Self.song, Singer())
        Self.assertFinite(score)
        XCTAssertGreaterThanOrEqual(score.total, 90, "\(score)")
        XCTAssertGreaterThan(score.presence.share, 28 / 30.0)
        XCTAssertGreaterThan(score.timing.share, 24 / 25.0)
        XCTAssertGreaterThan(score.steadiness.share, 23 / 25.0)
        XCTAssertGreaterThan(score.expression.share, 17 / 20.0)
        XCTAssertEqual(score.details.offset, 0, accuracy: 0.02)
        XCTAssertEqual(score.details.heldMeasured, 8)
        // Every held word was a long tone.
        XCTAssertEqual(scorer.live.events.filter { $0.kind == .longTone }.count, 8)
        XCTAssertTrue(scorer.live.events.allSatisfy { $0.kind != .vibrato })
    }

    func testSilentSingerScoresNothing() {
        let (score, scorer) = Self.score(Self.song, Singer(silent: true))
        Self.assertFinite(score)
        XCTAssertEqual(score.presence.points, 0)
        XCTAssertEqual(score.total, 0)
        XCTAssertNil(scorer.live.reference)
        XCTAssertTrue(scorer.live.events.isEmpty)
        // And with no frames at all.
        let empty = KaraokeScorer(lines: Self.song).score()
        Self.assertFinite(empty)
        XCTAssertEqual(empty.total, 0)
    }

    func testSteadyDelayCostsNothing() {
        let onTime = Self.score(Self.song, Singer()).0
        let late = Self.score(Self.song, Singer(offset: 0.15)).0
        XCTAssertEqual(late.details.offset, 0.15, accuracy: 0.02)
        XCTAssertGreaterThan(late.timing.share, 24 / 25.0)
        XCTAssertGreaterThan(late.presence.share, 28 / 30.0)
        XCTAssertLessThanOrEqual(abs(late.total - onTime.total), 1)
    }

    func testJitteryTimingLosesPoints() {
        let onTime = Self.score(Self.song, Singer()).0
        let jittery = Self.score(Self.song, Singer(jitter: 0.3, seed: 5)).0
        Self.assertFinite(jittery)
        XCTAssertLessThan(jittery.timing.share, onTime.timing.share - 5 / 25.0, "\(jittery.details)")
        XCTAssertLessThan(jittery.details.onTimeShare, 0.8)
    }

    func testWobblyLongTonesLoseSteadiness() {
        let steady = Self.score(Self.song, Singer()).0
        let (wobbly, scorer) = Self.score(Self.song, Singer(wobble: 60, seed: 3))
        Self.assertFinite(wobbly)
        XCTAssertLessThan(wobbly.steadiness.share, steady.steadiness.share - 8 / 25.0, "\(wobbly.details)")
        XCTAssertGreaterThan(wobbly.details.heldSpread, 20)
        XCTAssertLessThan(scorer.live.events.filter { $0.kind == .longTone }.count, 8)
    }

    func testCleanVibratoKeepsSteadinessAndIsNoticed() {
        let (score, scorer) = Self.score(Self.song, Singer(vibrato: (5.5, 40)))
        XCTAssertGreaterThan(score.steadiness.share, 23 / 25.0, "\(score.details)")
        XCTAssertGreaterThanOrEqual(score.details.vibratoNotes, 6)
        let vibrato = scorer.live.events.filter { $0.kind == .vibrato }
        XCTAssertGreaterThanOrEqual(vibrato.count, 6)
        for event in vibrato { XCTAssertEqual(event.rate ?? 0, 5.5, accuracy: 0.5) }
    }

    func testLegatoSingingStillTimes() {
        let (score, _) = Self.score(Self.song, Singer(legato: true))
        XCTAssertGreaterThan(score.timing.share, 20 / 25.0, "\(score.details)")
        XCTAssertGreaterThan(score.presence.share, 28 / 30.0)
    }

    /// Line-timed lyrics: words are estimated, so only line starts are timed
    /// (with the wider tolerance) and held runs stand in for long words.
    func testLineTimedSong() {
        let lines = Self.song.map { line -> LyricsFetcher.Line in
            line.isInstrumental ? line : LyricsFetcher.makeLine(text: line.text, start: line.start, end: line.end)
        }
        XCTAssertTrue(lines.allSatisfy { !$0.wordTimed })
        let (score, _) = Self.score(lines, Singer())
        Self.assertFinite(score)
        XCTAssertFalse(score.details.wordTimed)
        XCTAssertEqual(score.details.onsetsExpected, 8)
        XCTAssertGreaterThan(score.timing.share, 20 / 25.0, "\(score.details)")
        XCTAssertGreaterThan(score.presence.share, 25 / 30.0)
        XCTAssertGreaterThan(score.total, 60)
    }

    /// Humming through the instrumental break, where no melody is known,
    /// costs nothing (the owner, December 2026): every part scores as it
    /// does with the break left quiet, Pitch too, judged by a melody known
    /// on the lines and the song's chords heard all through. Low or in the
    /// singer's own range, at their level or far louder.
    func testInstrumentalBreakSingingCostsNothing() {
        let quiet = Self.perform(Self.song, Singer())
        let breakLine = Self.song.first { $0.isInstrumental }!
        // The song's melody known where its lines are sung, as the test
        // singer sings them; nothing in the break.
        let song = KaraokeScoringSong(lines: Self.song)
        var known: [KaraokeMelody.Frame] = []
        for (index, word) in song.words.enumerated() {
            let midi: Double = 55 + Self.melody[index % Self.melody.count]
            for time in stride(from: word.start, to: word.end, by: KaraokePitch.hopSeconds) {
                known.append(KaraokeMelody.Frame(time: time, midi: midi, confidence: 0.9, confident: true, margin: -3))
            }
        }
        let reference = KaraokeMelody.Reference(frames: known)
        func score(_ frames: [KaraokeFrame]) -> KaraokeScore {
            let scorer = KaraokeScorer(lines: Self.song)
            for frame in frames { scorer.add(frame) }
            return scorer.score(harmony: KaraokeKeyFitTests.gUnderTheSong, reference: reference)
        }
        let silent = score(quiet)
        XCTAssertEqual(silent.details.gapShare, 0)
        XCTAssertNil(silent.pitchDetail.unavailable)
        let hums: [(hz: Double, rms: Double)] = [(180, 0.1), (280, 0.1), (280, 0.6)]
        for hum in hums {
            var humming = quiet
            for index in humming.indices
            where humming[index].time > breakLine.start - 0.55 && humming[index].time < breakLine.end - 0.1 {
                humming[index].hz = hum.hz
                humming[index].rms = hum.rms
            }
            let sung = score(humming)
            XCTAssertGreaterThan(sung.details.gapShare, 0.9, "\(hum)")
            XCTAssertEqual(sung.presence, silent.presence, "\(hum)")
            XCTAssertEqual(sung.timing, silent.timing, "\(hum)")
            XCTAssertEqual(sung.steadiness, silent.steadiness, "\(hum)")
            XCTAssertEqual(sung.expression, silent.expression, "\(hum)")
            XCTAssertEqual(sung.pitch, silent.pitch, "\(hum)")
            XCTAssertEqual(sung.total, silent.total, "\(hum)")
        }
    }

    func testDeterministic() {
        let a = Self.score(Self.song, Singer(jitter: 0.2, wobble: 30, seed: 9))
        let b = Self.score(Self.song, Singer(jitter: 0.2, wobble: 30, seed: 9))
        XCTAssertEqual(a.0, b.0)
        XCTAssertEqual(a.1.live, b.1.live)
        XCTAssertEqual(a.1.score(), a.0, "scoring twice gives the same result")
    }

    func testLiveTrailIsRelativeToTheSingersMedian() {
        let scorer = KaraokeScorer(lines: Self.song)
        let frames = Self.perform(Self.song, Singer())
        for frame in frames where frame.time < 4.0 { scorer.add(frame) }
        let live = scorer.live
        XCTAssertLessThanOrEqual((live.trail.last?.time ?? 0) - (live.trail.first?.time ?? 0), KaraokeScoring.trailSeconds + 0.011)
        XCTAssertNotNil(live.reference)
        let voiced = live.trail.compactMap(\.cents)
        XCTAssertFalse(voiced.isEmpty)
        // The median sits inside what was sung.
        XCTAssertLessThanOrEqual(voiced.min() ?? 1, 10)
        XCTAssertGreaterThanOrEqual(voiced.max() ?? -1, -10)
    }

    // MARK: End to end, from samples

    /// Audio of the first two lines sung as tones, through the detector, the
    /// smoother and the scorer.
    func testFromSamples() {
        let lines = Array(Self.song.prefix(2))
        let frames = Self.perform(lines, Singer())
        let rate = 44_100.0
        let hop = Int(KaraokePitch.hopSeconds * rate)
        var signal = [Float](repeating: 0, count: Int((frames.last!.time + 0.1) * rate) + KaraokePitch.frameLength)
        var phase = 0.0
        for index in signal.indices {
            let t = Double(index) / rate
            let frame = frames[min(frames.count - 1, Int(t * 100))]
            guard let hz = frame.hz else { continue }
            phase += 2 * .pi * hz / rate
            signal[index] = Float(frame.rms * 2 * (sin(phase) + 0.4 * sin(2 * phase)) / 1.4)
        }
        let scorer = KaraokeScorer(lines: lines)
        var smoother = KaraokePitchSmoother()
        var start = 0
        while start + KaraokePitch.frameLength <= signal.count {
            let reading = smoother.push(KaraokePitch.analyse(Array(signal[start..<(start + KaraokePitch.frameLength)]),
                                                             sampleRate: rate))
            let centre = (Double(start) + Double(KaraokePitch.frameLength) / 2) / rate
            scorer.add(KaraokeFrame(time: centre, hz: reading.hz, rms: reading.rms))
            start += hop
        }
        let score = scorer.score()
        Self.assertFinite(score)
        XCTAssertGreaterThan(score.presence.share, 25 / 30.0, "\(score.details)")
        XCTAssertGreaterThan(score.timing.share, 20 / 25.0, "\(score.details)")
        XCTAssertGreaterThan(score.steadiness.share, 20 / 25.0, "\(score.details)")
    }

    // MARK: The session, through a fake input

    final class FakeInput: KaraokeAudioInput {
        var onFrame: ((KaraokeInputFrame) -> Void)?
        var isRunning: Bool { onFrame != nil }
        var startedWith: KaraokeMicPick?
        var granted = true
        var asked = 0
        /// Thrown by `start` (an unplugged device).
        var startError: Error?
        func authorize(_ done: @escaping (Bool) -> Void) { asked += 1; done(granted) }
        func start(pick: KaraokeMicPick, onFrame: @escaping (KaraokeInputFrame) -> Void) throws {
            if let startError { throw startError }
            startedWith = pick
            self.onFrame = onFrame
        }
        func stop() { onFrame = nil }
    }

    func testSessionFeedsTheScorer() throws {
        let input = FakeInput()
        // Host time 100 s is the song's start; nothing before it counts.
        let session = KaraokeScoringSession(lines: Self.song, input: input,
                                            songTime: { $0 >= 100 ? $0 - 100 : nil }, onLive: { _ in })
        XCTAssertFalse(input.isRunning)
        try session.start(pick: KaraokeMicPick(uid: "test-device", channel: 1))
        XCTAssertEqual(input.startedWith, KaraokeMicPick(uid: "test-device", channel: 1))
        input.onFrame?(KaraokeInputFrame(hostTime: 50, reading: KaraokePitchReading(hz: 200, clarity: 1, rms: 0.1)))
        for frame in Self.perform(Self.song, Singer()) {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 100,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
        session.drain()
        let score = session.stop()
        XCTAssertFalse(input.isRunning)
        XCTAssertGreaterThanOrEqual(score.total, 85, "\(score)")
    }
}

/// The app's scoring model, driven with a fake input and a fake host clock:
/// when it opens the input, when it closes it, and the end-of-song result.
@MainActor
final class KaraokeScoringModelTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput

    /// Host seconds = song seconds + 1000 while playing.
    var host = 0.0
    var enabled = true
    var inputs: [Fake] = []

    func model() -> KaraokeScoringModel {
        KaraokeScoringModel(enabled: { [unowned self] in self.enabled }, picks: { [KaraokeMicPick(uid: "mixer-aux")] },
                            makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                            hostNow: { [unowned self] in self.host })
    }

    func play(_ model: KaraokeScoringModel, at time: Double, playing: Bool = true, song: String = "a",
              lines: [LyricsFetcher.Line] = KaraokeScoringTests.song) {
        host = time + 1000
        model.update(song: song, lines: lines, time: time, playing: playing)
    }

    func testStaysClosedWhileScoringIsOff() {
        enabled = false
        let model = model()
        play(model, at: 3)
        XCTAssertTrue(inputs.isEmpty)
        XCTAssertEqual(model.status, .off)
    }

    func testOpensOnlyWhileATimedSongPlays() throws {
        let model = model()
        play(model, at: 1, playing: false)
        XCTAssertTrue(inputs.isEmpty, "paused: nothing opened")
        play(model, at: 1)
        let input = try XCTUnwrap(inputs.first)
        XCTAssertEqual(input.asked, 1)
        XCTAssertEqual(input.startedWith, KaraokeMicPick(uid: "mixer-aux"))
        XCTAssertTrue(input.isRunning)
        XCTAssertEqual(model.status, .listening)
        play(model, at: 2, playing: false)
        XCTAssertFalse(input.isRunning, "pausing closes the mic")
        play(model, at: 2)
        XCTAssertTrue(input.isRunning, "and playing opens it again")
        XCTAssertEqual(inputs.count, 1, "the same song keeps its scorer")
        enabled = false
        model.refresh()
        XCTAssertFalse(input.isRunning)
        XCTAssertEqual(model.status, .off)
    }

    func testUntimedOrMissingLyricsNeverOpen() {
        let model = model()
        play(model, at: 3, lines: [])
        play(model, at: 3, lines: [LyricsFetcher.Line(start: 0, end: 9, text: "", words: [], isInstrumental: true)])
        XCTAssertTrue(inputs.isEmpty)
        XCTAssertEqual(model.status, .waiting)
    }

    func testDeniedAccessNeverOpens() {
        let model = KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mic")] },
                                        makeInput: { _ in let fake = Fake(); fake.granted = false; return fake },
                                        hostNow: { 0 })
        model.update(song: "a", lines: KaraokeScoringTests.song, time: 3, playing: true)
        XCTAssertEqual(model.status, .denied)
        model.update(song: "a", lines: KaraokeScoringTests.song, time: 3.1, playing: true)
        XCTAssertEqual(model.status, .denied)
    }

    func testANewSongStartsOver() throws {
        let model = model()
        play(model, at: 3)
        let first = try XCTUnwrap(inputs.first)
        play(model, at: 0.5, song: "b")
        XCTAssertFalse(first.isRunning)
        XCTAssertEqual(inputs.count, 2)
        XCTAssertTrue(inputs[1].isRunning)
        XCTAssertNil(model.result)
        XCTAssertEqual(model.live.first, KaraokeLiveState())
    }

    func testTheCardComesAfterTheLastLine() throws {
        let model = model()
        play(model, at: 0.5)
        let input = try XCTUnwrap(inputs.first)
        // No player to pause the song at its end: the card comes as the
        // last line goes, and only then is its time set.
        let card = KaraokeScoringTests.lastLineGone
        XCTAssertNil(model.cardStart, "not set before the singing is over")
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
        play(model, at: card - 0.5)
        XCTAssertNil(model.result)
        play(model, at: card + 0.1)
        XCTAssertEqual(try XCTUnwrap(model.cardStart), card, accuracy: 1e-9)
        let result = try XCTUnwrap(model.result)
        XCTAssertGreaterThanOrEqual(result.total, 85)
        XCTAssertFalse(input.isRunning, "the mic closes once the singing is over")
        play(model, at: card + 1)
        XCTAssertFalse(input.isRunning)
    }

    func testNoCardWhenNothingWasSung() throws {
        let model = model()
        play(model, at: 0.5)
        play(model, at: KaraokeScoringTests.lastLineGone + 0.1)
        XCTAssertNil(model.result, "no result, so no card is drawn")
    }

    func testARomanisationArrivingKeepsTheScore() throws {
        let model = model()
        play(model, at: 3)
        var romanised = KaraokeScoringTests.song
        romanised[0].romanization = "wi shingu za naito"
        romanised[1].translation = "nous chantons la nuit"
        play(model, at: 3.5, lines: romanised)
        XCTAssertEqual(inputs.count, 1)
        XCTAssertTrue(try XCTUnwrap(inputs.first).isRunning)
        // New timing is a new song.
        var moved = KaraokeScoringTests.song
        moved[0].start += 0.5
        play(model, at: 4, lines: moved)
        XCTAssertEqual(inputs.count, 2)
    }

    func testPlayingAgainScoresAgain() throws {
        let model = model()
        play(model, at: 0.5)
        let first = try XCTUnwrap(inputs.first)
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) {
            first.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
        play(model, at: KaraokeScoringTests.lastLineGone + 0.1)
        XCTAssertNotNil(model.result)
        play(model, at: 0.2)
        XCTAssertNil(model.result, "back at the start: a fresh score")
        XCTAssertEqual(inputs.count, 2)
        XCTAssertTrue(inputs[1].isRunning)
    }

    func testAnInputThatStopsIsReopenedThenGivenUp() throws {
        let model = model()
        play(model, at: 3)
        let input = try XCTUnwrap(inputs.first)
        for attempt in 1...KaraokeScoringModel.maximumRestarts {
            input.stop()   // the device went away
            play(model, at: 3 + Double(attempt) * 0.1)
            XCTAssertTrue(input.isRunning, "reopened, attempt \(attempt)")
            XCTAssertEqual(model.status, .listening)
        }
        input.stop()
        play(model, at: 4)
        XCTAssertFalse(input.isRunning)
        if case .failed = model.status {} else { XCTFail("\(model.status)") }
    }

    // MARK: The view

    func testViewTiming() {
        // The end card's scrim (KaraokeScoreViewTests covers the rest).
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: 29, cardStart: 30, hasResult: true), 0)
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: 31, cardStart: 30, hasResult: true), 1)
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: 31, cardStart: 30, hasResult: false), 0)
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: 30 + KaraokeCardTimeline.exitAt + KaraokeExit.clear, cardStart: 30,
                                                    hasResult: true), 0, accuracy: 1e-9)
    }

    func testViewDraws() throws {
        let (score, scorer) = KaraokeScoringTests.score(KaraokeScoringTests.song, .init(vibrato: (5.5, 40)))
        let face: (CGFloat) -> CTFont = { CTFontCreateWithName("Helvetica-Bold" as CFString, $0, nil) }
        let mic = KaraokeSongResult.Mic(id: "a", index: 0, name: "Lead", score: score)
        let result = try XCTUnwrap(KaraokeSongResult(mics: [mic]))
        var board = KaraokeLiveBoard()
        board.mics = [KaraokeMicLive(id: "a", index: 0, name: "Lead", state: scorer.live)]
        let card = KaraokeEndCard.make(result: result, entry: nil, entries: [], now: Date(), tonightSince: nil)
        for age in [0.5, 3.0] {
            let view = KaraokeScoreView(strip: KaraokeStripState(board: board, time: scorer.live.time),
                                        card: KaraokeCardState(card: card, motion: KaraokeMotion(age: age)),
                                        font: face, cache: KaraokeTextCache())
                .frame(width: 640, height: 360)
            let renderer = ImageRenderer(content: view)
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 640)
        }
    }
}

extension KaraokeScoringTests {
    /// When the song's last line has gone: the singing is over, the mics
    /// close and the song is scored (with no end pause to wait for, the
    /// card comes in then too).
    static var lastLineGone: Double {
        KaraokeSchedule(lines: song).entries.last!.leave + KaraokeSchedule.fadeOut
    }
}
