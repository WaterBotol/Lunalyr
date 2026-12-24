import Accelerate
import XCTest
@testable import VersoCustom

/// Five notes in full and three at two fifths, of thirty points.
private let fiveRightThreeNear: Double = 30.0 * (5.0 + 1.2) / 8.0

/// Melody: the reference tracked from a synthetic song (a lead tone line
/// over a band), the gate, scoring against a known reference, the fallback
/// to Key fit, the log lines, and the cost of Apple's isolation plus YIN,
/// run offline. Nothing here plays sound or opens a device.
final class KaraokeMelodyTests: XCTestCase {
    static let rate = 48_000.0

    // MARK: A synthetic song

    /// The lead's notes: (MIDI, start, end) in seconds, with a short breath
    /// between notes.
    static let leadNotes: [(midi: Double, start: Double, end: Double)] = {
        let tune: [Double] = [67, 69, 71, 72, 74, 72, 71, 69, 67, 64, 65, 67, 62, 64, 67, 72]
        var notes: [(Double, Double, Double)] = []
        var t = 0.5
        for (index, midi) in tune.enumerated() {
            let length = index % 4 == 3 ? 1.2 : 0.55
            notes.append((midi, t, t + length))
            t += length + 0.08
        }
        return notes
    }()
    static var seconds: Double { (leadNotes.last?.end ?? 10) + 0.5 }

    /// A sung-like tone line: 10 harmonics with a 5.5 Hz ±20-cent vibrato
    /// and 20 ms ramps, at RMS 1 while sounding (before scaling).
    static func lead(rate: Double = rate) -> [Float] {
        let count = Int(seconds * rate)
        var out = [Float](repeating: 0, count: count)
        for note in leadNotes {
            let from = Int(note.start * rate), to = min(count, Int(note.end * rate))
            var phase = 0.0
            for i in from..<to {
                let t = Double(i) / rate - note.start
                let cents = 20 * sin(2 * .pi * 5.5 * t)
                let hz = 440 * pow(2, (note.midi - 69 + cents / 100) / 12)
                phase += 2 * .pi * hz / rate
                var value = 0.0
                for h in 1...10 where hz * Double(h) < rate / 2 { value += sin(Double(h) * phase) / Double(h) }
                let ramp = min(1, t / 0.02, (note.end - note.start - t) / 0.02)
                out[i] = Float(value * ramp)
            }
        }
        return out
    }

    /// The band: a chord pad under the tune (G C D G, 2 s each), and a bass.
    static func band(rate: Double = rate) -> [Float] {
        let chords = ["G", "C", "D", "G", "Em", "C", "D", "G"].map { (KaraokeKeyFitTests.chord($0), 2.0) }
        let pad = KaraokeKeyFitTests.music(chords, rate: rate, amplitude: 0.03)
        let count = Int(seconds * rate)
        return (0..<count).map { $0 < pad.count ? pad[$0] : 0 }
    }

    static func rms(_ samples: [Float]) -> Float {
        var value: Float = 0
        vDSP_rmsqv(samples, 1, &value, vDSP_Length(samples.count))
        return value
    }

    /// The lead scaled to `db` against the band (nil: no lead), the stems,
    /// and their mix.
    static func song(leadDB db: Double?) -> (lead: [Float], band: [Float], mix: [Float]) {
        let band = band()
        let raw = lead()
        // Compare levels while the lead sounds.
        let sounding = leadNotes.reduce(0.0) { $0 + $1.end - $1.start } / seconds
        let leadRMS = rms(raw) / Float(sounding.squareRoot())
        let gain = db.map { Float(pow(10, $0 / 20)) * rms(band) / leadRMS } ?? 0
        let lead = raw.map { $0 * gain }
        return (lead, band, vDSP.add(lead, band))
    }

    /// The lead's note at `time`, away from its edges (nil: none, or an edge).
    static func trueMidi(at time: Double, edge: Double = 0.06) -> Double? {
        leadNotes.first { time >= $0.start + edge && time <= $0.end - edge }?.midi
    }

    // MARK: Separators

    /// A stand-in for a good isolator: the lead stem, plus the band leaking
    /// through `leakDB` down, `lag` samples late, in 1024-sample blocks.
    final class OracleSeparator: KaraokeVoiceSeparator {
        let sampleRate: Double
        let latency: Double
        private let voice: [Float]
        private var made = 0, pushed = 0
        private let lag: Int

        init(lead: [Float], band: [Float], leakDB: Double, rate: Double, lag: Int = 2_700) {
            sampleRate = rate
            self.lag = lag
            latency = Double(lag) / rate
            let leak = Float(pow(10, leakDB / 20))
            voice = vDSP.add(lead, band.map { $0 * leak })
        }
        func process(_ input: [Float]) -> [Float] {
            pushed += input.count
            var out: [Float] = []
            while pushed - made >= 1_024 {
                for k in made..<(made + 1_024) {
                    let i = k - lag
                    out.append(i >= 0 && i < voice.count ? voice[i] : 0)
                }
                made += 1_024
            }
            return out
        }
        func reset() { made = 0; pushed = 0 }
    }

    /// Passes the mix through unchanged (as if the isolator kept everything).
    final class PassThrough: KaraokeVoiceSeparator {
        let sampleRate: Double
        let latency = 0.0
        init(rate: Double) { sampleRate = rate }
        func process(_ input: [Float]) -> [Float] { input }
        func reset() {}
    }

    /// Runs `mix` through a tracker in 480-sample chunks stamped from host 0.
    static func track(_ mix: [Float], separator: @escaping (Double) -> KaraokeVoiceSeparator?) -> [KaraokeMelody.Frame] {
        let tracker = KaraokeMelody.Tracker(makeSeparator: separator)
        var frames: [KaraokeMelody.Frame] = []
        var offset = 0
        while offset < mix.count {
            let count = min(480, mix.count - offset)
            frames += tracker.push(Array(mix[offset..<(offset + count)]), rate: rate, host: Double(offset) / rate)
            offset += count
        }
        return frames + tracker.flush()
    }

    struct Measure {
        var coverage: Double
        var accuracy: Double?
        var falseRate: Double
        /// Accuracy with octaves folded out (as Pitch scores).
        var folded: Double? = nil
    }

    /// Coverage: confident frames over frames inside a lead note; accuracy:
    /// confident frames within 50 cents of the true note (not folded);
    /// false rate: confident frames with no lead note within 60 ms (a
    /// 2048-sample window reaches 21 ms each side, and the smoother 20 ms).
    static func measure(_ frames: [KaraokeMelody.Frame]) -> Measure {
        var inside = 0, covered = 0, right = 0, outside = 0, falseFrames = 0, foldedRight = 0
        for frame in frames {
            let truth = trueMidi(at: frame.time)
            let sounding = leadNotes.contains { frame.time >= $0.start - 0.06 && frame.time <= $0.end + 0.06 }
            if let truth {
                inside += 1
                if frame.confident, let midi = frame.midi {
                    covered += 1
                    if abs(midi - truth) * 100 <= 50 { right += 1 }
                    if abs(KaraokeMelody.foldedCents(midi, from: truth)) <= 50 { foldedRight += 1 }
                }
            } else if !sounding {
                outside += 1
                if frame.confident { falseFrames += 1 }
            }
        }
        return Measure(coverage: inside > 0 ? Double(covered) / Double(inside) : 0,
                       accuracy: covered > 0 ? Double(right) / Double(covered) : nil,
                       falseRate: outside > 0 ? Double(falseFrames) / Double(outside) : 0,
                       folded: covered > 0 ? Double(foldedRight) / Double(covered) : nil)
    }

    static func percent(_ value: Double?) -> String { value.map { String(format: "%5.1f %%", $0 * 100) } ?? "    -  " }

    // MARK: The reference, through a good isolator

    func testTheReferenceAtEachLeadLevel() {
        var table = ["Melody test (stand-in isolator, band leaking 28 dB down): lead vs band | coverage | accuracy where confident | false reference"]
        for db in [12.0, 6.0, 0.0] {
            let song = Self.song(leadDB: db)
            let frames = Self.track(song.mix) { OracleSeparator(lead: song.lead, band: song.band, leakDB: -28, rate: $0) }
            let m = Self.measure(frames)
            table.append(String(format: "%+5.0f dB", db) + " | \(Self.percent(m.coverage)) | \(Self.percent(m.accuracy)) | \(Self.percent(m.falseRate))")
            XCTAssertGreaterThan(m.coverage, 0.7, "\(db) dB")
            XCTAssertGreaterThanOrEqual(m.accuracy ?? 0, 0.97, "\(db) dB")
            XCTAssertLessThan(m.falseRate, 0.05, "\(db) dB")
        }
        let song = Self.song(leadDB: nil)
        let frames = Self.track(song.mix) { OracleSeparator(lead: song.lead, band: song.band, leakDB: -28, rate: $0) }
        let none = Double(frames.filter(\.confident).count) / Double(frames.count)
        table.append("  no lead | false reference \(Self.percent(none)) of all frames")
        XCTAssertLessThan(none, 0.05)
        // An isolator that kept the band too (no isolation at all) would let
        // YIN's "voiced" band through: the margin gate is what stops it.
        let open = Self.track(song.mix) { PassThrough(rate: $0) }
        let openFalse = Double(open.filter(\.confident).count) / Double(open.count)
        table.append("  no lead, nothing isolated (the raw mix) | false reference \(Self.percent(openFalse))")
        // Reported only: a quieter lead, and a poor isolator (band 10 dB down).
        for (db, leak) in [(-6.0, -28.0), (6.0, -10.0), (0.0, -10.0), (-6.0, -10.0)] {
            let song = Self.song(leadDB: db)
            let frames = Self.track(song.mix) { OracleSeparator(lead: song.lead, band: song.band, leakDB: leak, rate: $0) }
            let m = Self.measure(frames)
            table.append(String(format: "%+5.0f dB, band leaking %.0f dB down", db, -leak)
                         + " | \(Self.percent(m.coverage)) | \(Self.percent(m.accuracy)) | \(Self.percent(m.falseRate))"
                         + " | folded \(Self.percent(m.folded))")
        }
        let poor = Self.track(song.mix) { OracleSeparator(lead: song.lead, band: song.band, leakDB: -10, rate: $0) }
        table.append("  no lead, band leaking 10 dB down | false reference \(Self.percent(Double(poor.filter(\.confident).count) / Double(poor.count)))")
        print(table.joined(separator: "\n"))
    }

    func testTheGateNeedsAStablePitch() {
        // A steady tone passes after 80 ms; a pitch that jumps every 50 ms never does.
        let steady = (0..<Int(0.5 * Self.rate)).map { Float(0.2 * sin(2 * .pi * 330 * Double($0) / Self.rate)) }
        let frames = Self.track(steady) { PassThrough(rate: $0) }
        XCTAssertGreaterThan(frames.filter(\.confident).count, 10)
        var jumpy = [Float]()
        var phase = 0.0
        for i in 0..<Int(1.0 * Self.rate) {
            let hz = (i / Int(0.05 * Self.rate)) % 2 == 0 ? 330.0 : 440.0
            phase += 2 * .pi * hz / Self.rate
            jumpy.append(Float(0.2 * sin(phase)))
        }
        let jumped = Self.track(jumpy) { PassThrough(rate: $0) }
        XCTAssertEqual(jumped.filter(\.confident).count, 0, "no 80 ms of stable pitch")
        // Confident frames come with a confidence; the rest with none.
        XCTAssertTrue(frames.filter(\.confident).allSatisfy { $0.confidence > 0 && $0.confidence <= 1 })
        XCTAssertTrue(frames.filter { !$0.confident }.allSatisfy { $0.confidence == 0 })
    }

    /// SCNet's stem has gates of its own: a glide wider than the strict
    /// gate's box, a wide vibrato, and a 40 ms dropout inside a held note no
    /// longer start the run over; a pitch that jumps every 50 ms still never
    /// counts; frames still come in time order, each failing one with why.
    func testTheStemsGatesHoldThroughAGlideAVibratoAndADropout() {
        func track(_ x: [Float], _ gates: KaraokeMelody.Gates) -> [KaraokeMelody.Frame] {
            let tracker = KaraokeMelody.Tracker(gates: gates) { PassThrough(rate: $0) }
            var frames: [KaraokeMelody.Frame] = []
            for at in stride(from: 0, to: x.count, by: 480) {
                frames += tracker.push(Array(x[at..<min(x.count, at + 480)]), rate: Self.rate, host: Double(at) / Self.rate)
            }
            return frames + tracker.flush()
        }
        // 1.6 s: A3 with ±70-cent vibrato, a glide up a fourth over 120 ms
        // at 0.6 s, D4, a 40 ms hole at 1.2 s.
        var phase = 0.0
        let sung = (0..<Int(1.6 * Self.rate)).map { i -> Float in
            let t = Double(i) / Self.rate
            let glide = max(0, min(1, (t - 0.6) / 0.12))
            let midi = 57 + 5 * glide + 0.7 * sin(2 * .pi * 5.5 * t)
            phase += 2 * .pi * KaraokePitch.hz(midi: midi) / Self.rate
            let hole = t >= 1.2 && t < 1.24
            return hole ? 0 : Float(0.2 * (sin(phase) + 0.5 * sin(2 * phase) + 0.25 * sin(3 * phase)))
        }
        let strict = track(sung, .strict), stem = track(sung, .stem)
        let strictKept = strict.filter(\.confident).count, stemKept = stem.filter(\.confident).count
        XCTAssertGreaterThan(stemKept, strictKept + 10, "strict \(strictKept), stem \(stemKept)")
        XCTAssertGreaterThan(Double(stemKept) / Double(stem.count), 0.75)
        XCTAssertEqual(stem.map(\.time), stem.map(\.time).sorted(), "in time order")
        XCTAssertTrue(stem.filter(\.confident).allSatisfy { $0.rejected == nil && $0.confidence > 0 })
        XCTAssertTrue(stem.filter { !$0.confident }.allSatisfy { $0.rejected != nil && $0.confidence == 0 })
        XCTAssertTrue(strict.contains { $0.rejected == .unsteady }, "the strict gate's runs broke on the vibrato")
        // Still nothing from a pitch that never holds.
        var jumpy = [Float]()
        phase = 0
        for i in 0..<Int(1.0 * Self.rate) {
            let hz = (i / Int(0.05 * Self.rate)) % 2 == 0 ? 330.0 : 440.0
            phase += 2 * .pi * hz / Self.rate
            jumpy.append(Float(0.2 * sin(phase)))
        }
        XCTAssertEqual(track(jumpy, .stem).filter(\.confident).count, 0)
        // Apple's isolation keeps the strict gate.
        XCTAssertEqual(KaraokeMelody.Tracker { PassThrough(rate: $0) }.gates, .strict)
    }

    func testOctaveFolding() {
        XCTAssertEqual(KaraokeMelody.foldedCents(55, from: 67), 0, accuracy: 1e-9)
        XCTAssertEqual(KaraokeMelody.foldedCents(79.3, from: 67), 30, accuracy: 1e-6)
        XCTAssertEqual(KaraokeMelody.foldedCents(66, from: 67), -100, accuracy: 1e-9)
        XCTAssertEqual(KaraokeMelody.foldedCents(61, from: 67), -600, accuracy: 1e-9)
        XCTAssertEqual(KaraokeMelody.foldedCents(74, from: 67), -500, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScorer.melodyCredit(cents: 50), 1)
        XCTAssertEqual(KaraokeScorer.melodyCredit(cents: -175), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScorer.melodyCredit(cents: 300), 0)
        XCTAssertEqual(KaraokeScorer.melodyCredit(cents: 500), 0)
    }

    // MARK: Scoring against a known reference

    /// A confident reference on MIDI `midi` from `from` to `to` s.
    static func reference(_ midi: Double, from: Double = 0, to: Double = 16) -> KaraokeMelody.Reference {
        KaraokeMelody.Reference(frames: stride(from: from, to: to, by: 0.01).map {
            KaraokeMelody.Frame(time: $0, midi: midi, confidence: 0.8, confident: true, margin: -3)
        })
    }

    /// Three held notes of `midi` at 0.5, 6.5 and 8.5 s (1 s each).
    static func notes(_ midi: Double, lag: Double = 0) -> [KaraokeScorer.HeldNote] {
        KaraokeKeyFitTests.notes(KaraokeKeyFitTests.hz(midi)).map { note in
            KaraokeScorer.HeldNote(times: note.times.map { $0 + lag }, hz: note.hz)
        }
    }

    func testMelodyScoring() {
        let span = 0.0...16.0
        let g4 = Self.reference(67)
        func pitch(_ notes: [KaraokeScorer.HeldNote], reference: KaraokeMelody.Reference? = g4,
                   harmony: KaraokeHarmony.Track? = nil, offset: Double = 0) -> (share: Double, detail: KaraokeScore.Pitch) {
            let result = KaraokeScorer.pitch(notes: notes, harmony: harmony, reference: reference, span: span, offset: offset)
            return (result.share, result.detail)
        }
        XCTAssertEqual(pitch(Self.notes(67)).share, 1, accuracy: 1e-9, "on the note")
        XCTAssertEqual(pitch(Self.notes(55)).share, 1, accuracy: 1e-9, "an octave down is on the note")
        XCTAssertEqual(pitch(Self.notes(79)).share, 1, accuracy: 1e-9, "an octave up too")
        XCTAssertEqual(pitch(Self.notes(68)).share, 0.8, accuracy: 1e-9, "a semitone off: 100 cents")
        XCTAssertEqual(pitch(Self.notes(70)).share, 0, accuracy: 1e-9, "three semitones off")
        XCTAssertEqual(pitch(Self.notes(67.375)).share, 0.75, accuracy: 1e-6, "37.5 cents sharp: on, but out of tune")
        let detail = pitch(Self.notes(67)).detail
        XCTAssertEqual(detail.melodyShare, 1)
        XCTAssertEqual(detail.keyFitShare, 0)
        XCTAssertEqual(detail.notes.map(\.source), [.melody, .melody, .melody])
        XCTAssertTrue(detail.melodyTracked)
        XCTAssertEqual(detail.referenceCoverage, 1, accuracy: 0.01)
        // A steady 0.3 s lag behind the lyrics (and the record) is taken out.
        XCTAssertEqual(pitch(Self.notes(67, lag: 0.3), offset: 0.3).share, 1, accuracy: 1e-9)
        // One note only: a third.
        XCTAssertEqual(pitch(Array(Self.notes(67).prefix(1))).share, 1.0 / 3, accuracy: 1e-9)
    }

    /// Held notes of `midi` (1 s each) starting at `starts`.
    static func held(_ midi: Double, at starts: [Double]) -> [KaraokeScorer.HeldNote] {
        starts.map { (start: Double) -> KaraokeScorer.HeldNote in
            let times: [Double] = stride(from: start, to: start + 1, by: 0.01).map { $0 }
            return KaraokeScorer.HeldNote(times: times, hz: times.map { _ in KaraokeKeyFitTests.hz(midi) })
        }
    }

    func testWhereTheMelodyIsntKnownNothingIsJudgedAndKeyFitOnlyWithoutAnyMelody() {
        let span = 0.0...16.0
        // Five E4s (on the reference where it is, and a tone of C); the
        // reference covers the first three (0–6 s), the C major harmony all.
        // The melody is known in this song, so the two later notes, where it
        // isn't, are left out: not judged by Key fit.
        let notes = Self.held(64, at: [0.5, 2.5, 4.5, 6.5, 8.5])
        let known = Self.reference(64, from: 0, to: 6)
        let mixed = KaraokeScorer.pitch(notes: notes, harmony: KaraokeKeyFitTests.cMajor, reference: known, span: span, offset: 0)
        XCTAssertNil(mixed.detail.unavailable)
        XCTAssertEqual(mixed.detail.notes.map(\.source), [.melody, .melody, .melody])
        XCTAssertEqual(mixed.detail.melodyShare, 1)
        XCTAssertEqual(mixed.detail.keyFitShare, 0)
        XCTAssertEqual(mixed.share, 1, accuracy: 1e-9)
        // Without the harmony: the same.
        let melodyOnly = KaraokeScorer.pitch(notes: notes, harmony: nil, reference: known, span: span, offset: 0)
        XCTAssertEqual(melodyOnly.detail.notes.count, 3)
        XCTAssertEqual(melodyOnly.share, 1, accuracy: 1e-9)
        // The melody known under one note of three: too little to stand for
        // the rest, so Pitch is left out (the other four scaled to 100), not
        // judged by that one note nor the others by Key fit.
        let early = Self.reference(64, from: 0, to: 2)
        for harmony in [nil, KaraokeKeyFitTests.cMajor] {
            let thin = KaraokeScorer.pitch(notes: Self.notes(64), harmony: harmony, reference: early, span: span, offset: 0)
            XCTAssertEqual(thin.detail.unavailable, .nothingToJudge)
        }
        // Eight notes, the melody known under the first only and that one
        // sung a semitone and a half off: left out, not 0 of 30.
        var eight = Self.held(64, at: [0.5, 2.5, 4.5, 6.5, 8.5, 10.5, 12.5, 14.5])
        eight[0] = Self.held(65.5, at: [0.5])[0]
        let one = KaraokeScorer.pitch(notes: eight, harmony: KaraokeKeyFitTests.cMajor, reference: early, span: span, offset: 0)
        XCTAssertEqual(one.detail.unavailable, .nothingToJudge)
        // No melody known anywhere: Key fit judges every note, as before.
        let chordsOnly = KaraokeScorer.pitch(notes: Self.notes(64), harmony: KaraokeKeyFitTests.cMajor, reference: nil,
                                             span: span, offset: 0)
        XCTAssertEqual(chordsOnly.detail.notes.map(\.source), [.keyFit, .keyFit, .keyFit])
        XCTAssertEqual(chordsOnly.detail.keyFitShare, 1)
        // Neither source: Pitch is left out, saying why.
        let nothing = KaraokeScorer.pitch(notes: Self.notes(64), harmony: nil, reference: nil, span: span, offset: 0)
        XCTAssertEqual(nothing.detail.unavailable, .noSystemAudio)
        // A reference that never met a held note: nothing to judge, with or
        // without the harmony.
        for harmony in [nil, KaraokeKeyFitTests.cMajor] {
            let elsewhere = KaraokeScorer.pitch(notes: Self.notes(64), harmony: harmony, reference: Self.reference(64, from: 12, to: 16),
                                                span: span, offset: 0)
            XCTAssertEqual(elsewhere.detail.unavailable, .nothingToJudge)
        }
        // A reference, but no held notes: judged, at nothing.
        let silent = KaraokeScorer.pitch(notes: [], harmony: nil, reference: early, span: span, offset: 0)
        XCTAssertNil(silent.detail.unavailable)
        XCTAssertEqual(silent.share, 0)
    }

    /// The owner's "dont penalise people for singing in places where no
    /// melody is detected": the melody known under the first three notes,
    /// the later two sung way off (F♯, outside C major, and 40 cents flat)
    /// score exactly what they score sung right on, and what leaving them
    /// unsung scores.
    func testSingingBadlyWhereNoMelodyIsKnownCostsNothing() {
        let span = 0.0...16.0
        let known = Self.reference(64, from: 0, to: 6)
        let right = Self.held(64, at: [0.5, 2.5, 4.5, 6.5, 8.5])
        let wrong = Array(right.prefix(3)) + Self.held(65.6, at: [6.5, 8.5])
        let unsung = Array(right.prefix(3))
        for harmony in [nil, KaraokeKeyFitTests.cMajor] {
            let a = KaraokeScorer.pitch(notes: right, harmony: harmony, reference: known, span: span, offset: 0)
            let b = KaraokeScorer.pitch(notes: wrong, harmony: harmony, reference: known, span: span, offset: 0)
            let c = KaraokeScorer.pitch(notes: unsung, harmony: harmony, reference: known, span: span, offset: 0)
            XCTAssertEqual(a.share, b.share, accuracy: 1e-12)
            XCTAssertEqual(b.share, c.share, accuracy: 1e-12)
            XCTAssertEqual(b.share, 1, accuracy: 1e-9)
            XCTAssertEqual(a.detail.notes, b.detail.notes)
        }
    }

    func testTheSingerAgainstTheSongsMelody() {
        // The test singer's held notes are G4 and A4; the reference holds G4
        // across the whole song: the G notes score 1, the A notes 0.4.
        let scorer = KaraokeScorer(lines: KaraokeScoringTests.song)
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) { scorer.add(frame) }
        let score = scorer.score(harmony: nil, reference: Self.reference(67, from: 0, to: 50))
        XCTAssertNil(score.pitchDetail.unavailable)
        XCTAssertEqual(score.pitchDetail.melodyShare, 1)
        XCTAssertEqual(score.pitch.outOf, 30)
        XCTAssertEqual(score.pitch.points, fiveRightThreeNear, accuracy: 0.6)
        XCTAssertEqual(score.shownLabel, KaraokeScore.melodyLabel)
        XCTAssertEqual(score.items.map { Int($0.item.outOf.rounded()) }, [20, 20, 15, 15, 30])
    }

    // MARK: The log

    func testTheLogLines() {
        let line = KaraokeLog.Line(index: 2, confidentShare: 0.634, medianConfidence: 0.71, medianMargin: -4.25,
                                   scoredBy: "melody + key fit")
        XCTAssertEqual(KaraokeLog.lineText(line),
                       "line 3: reference 63 %, confidence 0.71, voice margin -4.2 dB, pitch by melody + key fit")
        var score = KaraokeScore.zero
        score.pitch.points = 24
        score.pitchDetail.melodyShare = 0.75
        score.pitchDetail.keyFitShare = 0.25
        score.pitchDetail.referenceCoverage = 0.5
        XCTAssertEqual(KaraokeLog.summaryText(title: "Song", total: 80, score: score, referenceNote: "voice isolation ran"),
                       "song \"Song\": 80/100, pitch 24/30: melody 75 %, key fit 25 %; reference over 50 % of the singing; voice isolation ran")
        score.leaveOutPitch(.noSystemAudio)
        XCTAssertTrue(KaraokeLog.summaryText(title: "Song", total: 80, score: score, referenceNote: "-")
            .contains("pitch left out (System audio wasn’t available)"))
        // Per line, from a reference and a judged score.
        let scorer = KaraokeScorer(lines: KaraokeScoringTests.song)
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) { scorer.add(frame) }
        let reference = Self.reference(67, from: 0, to: 20)
        let judged = scorer.score(harmony: nil, reference: reference)
        let lines = KaraokeLog.lines(song: scorer.song, reference: reference, score: judged)
        XCTAssertEqual(lines.count, 8)
        XCTAssertEqual(lines.first?.scoredBy, "melody")
        XCTAssertEqual(lines.first?.confidentShare ?? 0, 1, accuracy: 0.01)
        XCTAssertEqual(lines.last?.scoredBy, "none", "the reference ends at 20 s")
        // A listen: where the frames by the lines went, and the merge.
        var diagnosis = KaraokeTune.Diagnosis()
        diagnosis.frames = 1_000
        diagnosis.kept = 400
        diagnosis.short = 50
        diagnosis.rejected = [.unpitched: 300, .clarity: 150, .unsteady: 100]
        let own = KaraokeTune(source: .learned, title: "Song", artist: "Band", duration: 200,
                              notes: [.init(start: 10, end: 40, midi: 60)], hearing: 2)
        var kept = own
        kept.notes = [.init(start: 10, end: 60, midi: 60)]
        kept.takes = [own.notes, kept.notes]
        XCTAssertEqual(KaraokeLog.tuneText((own, 30, 120), saved: true, while: "listening (SCNet)", diagnosis: diagnosis, kept: kept),
                       "tune heard while listening (SCNet): 1 notes, 30 s of 120 s of singing; saved; "
                       + "1000 frames by the lines, 40 % in notes; unpitched 30 %, clarity 15 %, quiet 0 %, margin 0 %, unsteady 10 %, "
                       + "too short 5 %; merged with 1 listens: 50 s of tune (this listen 30 s)")
        kept.hearing = 1
        kept.newer = [own.notes]
        XCTAssertTrue(KaraokeLog.tuneText((own, 30, 120), saved: true, while: "x", kept: kept)
            .hasSuffix("; heard the new way 1 times: 30 s of tune, the old one kept (50 s)"))
        XCTAssertEqual(KaraokeLog.tuneText((nil, 3, 120), saved: false, while: "x"),
                       "tune heard while x: 0 notes, 3 s of 120 s of singing; too little, not saved")
    }

    // MARK: Apple's isolation, offline

    /// AUSoundIsolation plus YIN on the synthetic song, offline (no device):
    /// the cost per second of audio, and what it keeps of a synthetic lead.
    /// A buzzy tone is not a voice; only the band-only false rate is asserted.
    func testAppleIsolationOfflineCostAndFalseReference() throws {
        guard let probe = KaraokeSoundIsolation(sampleRate: Self.rate) else {
            throw XCTSkip("AUSoundIsolation isn't available here.")
        }
        var table = [String(format: "Melody test (AUSoundIsolation %@, latency %.1f ms, offline): lead vs band | coverage | accuracy where confident | false reference | median margin",
                            probe.highQuality ? "HighQualityVoice" : "Voice", probe.latency * 1000)]
        var cpu = 0.0, audio = 0.0
        for db in [12.0, 6.0, 0.0, nil] as [Double?] {
            let song = Self.song(leadDB: db)
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let before = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
                + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
            let frames = Self.track(song.mix) { KaraokeSoundIsolation(sampleRate: $0) }
            getrusage(RUSAGE_SELF, &usage)
            let after = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
                + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
            cpu += after - before
            audio += Double(song.mix.count) / Self.rate
            let m = Self.measure(frames)
            let margin = KaraokeScorer.median(frames.map(\.margin).filter { $0 > -120 }) ?? -120
            let falseAll = Double(frames.filter(\.confident).count) / Double(max(1, frames.count))
            let label = db.map { String(format: "%+5.0f dB", $0) } ?? "  no lead"
            table.append("\(label) | \(Self.percent(db == nil ? nil : m.coverage)) | \(Self.percent(m.accuracy)) | \(Self.percent(db == nil ? falseAll : m.falseRate)) | \(String(format: "%.1f dB", margin))")
            if db == nil { XCTAssertLessThan(falseAll, 0.05, "band only") }
        }
        table.append(String(format: "CPU: %.1f ms per second of audio (isolation + YIN + gate, Debug build), %.2f %% of one core",
                            cpu / audio * 1000, cpu / audio * 100))
        print(table.joined(separator: "\n"))
        XCTAssertLessThan(cpu / audio, 0.25, "well under real time")
    }
}

// MARK: - The model: the live reference and the log's note

@MainActor
final class KaraokeMelodyModelTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput
    var host = 0.0
    var inputs: [Fake] = []
    let music = FakeMusicSource()

    func testTheReferenceGoesOutLiveAndScoresTheSong() throws {
        music.permitted = true
        let model = KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mixer-aux")] },
                                        makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                                        hostNow: { [unowned self] in self.host }, music: music,
                                        makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) })
        host = 1000.5
        model.update(song: "a", lines: KaraokeScoringTests.song, time: 0.5, playing: true)
        XCTAssertTrue(music.listening)
        // The record's vocal: G4 held through the song (song s = host s − 1000).
        let seconds = (KaraokeScoringTests.song.last?.end ?? 40) + 2
        let rate = 48_000.0
        let tone = (0..<Int(seconds * rate)).map { Float(0.2 * sin(2 * .pi * 392 * Double($0) / rate)) }
        let half = tone.count / 2
        music.play(Array(tone[..<half]), rate: rate, host: 1000)
        let input = try XCTUnwrap(inputs.first)
        // Half the song, then a look at the live board.
        let frames = KaraokeScoringTests.perform(KaraokeScoringTests.song, .init())
        let sung = frames.filter { $0.time < Double(half) / rate - 0.5 }
        for frame in sung {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
        model.drain()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let live = model.live.reference
        XCTAssertFalse(live.isEmpty, "the recent reference is on the live board")
        XCTAssertEqual(live.last?.midi ?? 0, 67, accuracy: 0.1)
        XCTAssertLessThanOrEqual((live.last?.time ?? 0) - (live.first?.time ?? 0), KaraokeScoring.trailSeconds + 0.01)
        music.play(Array(tone[half...]), rate: rate, host: 1000 + Double(half) / rate)
        for frame in frames.suffix(from: sung.count) {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
        model.drain()
        let card = KaraokeScoringTests.lastLineGone
        host = card + 1000.1
        model.update(song: "a", lines: KaraokeScoringTests.song, time: card + 0.1, playing: true)
        let score = try XCTUnwrap(model.result?.mics.first?.score)
        XCTAssertNil(score.pitchDetail.unavailable)
        XCTAssertEqual(score.pitchDetail.melodyShare, 1, "a pure tone has no chords: melody only")
        XCTAssertEqual(score.pitch.points, fiveRightThreeNear, accuracy: 1)
        XCTAssertTrue(model.referenceNote().hasPrefix("voice isolation ran"), model.referenceNote())
    }

    func testTheLogSaysWhyThereWasNoReference() {
        music.permitted = false
        let model = KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mixer-aux")] },
                                        makeInput: { _ in Fake() }, hostNow: { 1000.5 }, music: music,
                                        makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) })
        model.update(song: "a", lines: KaraokeScoringTests.song, time: 0.5, playing: true)
        XCTAssertTrue(model.referenceNote().contains("not yet known to be allowed"), model.referenceNote())
        let none = KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mixer-aux")] },
                                       makeInput: { _ in Fake() }, hostNow: { 0 })
        XCTAssertEqual(none.referenceNote(), "no system-audio source")
    }
}
