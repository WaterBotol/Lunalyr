import Accelerate
import AudioToolbox
import CoreAudio
import XCTest
@testable import VersoCustom

/// Key fit: the harmony analysis on synthetic chords (sums of sines with
/// harmonics), the fit of held notes, Key fit left out, the feed, the
/// model's use of the Mac's audio, and the analysis's CPU cost. Nothing
/// here plays sound or opens a capture.
final class KaraokeKeyFitTests: XCTestCase {
    // MARK: Synthetic music

    /// A chord voiced as a bass root (octave 2), the triad from octave 3 and
    /// the root again in octave 4, each note with six harmonics at 1/h.
    static func voicing(_ chord: KaraokeChord) -> [Double] {
        let third = chord.minor ? 3.0 : 4.0
        let root = Double(chord.root)
        return [36 + root, 48 + root, 48 + root + third, 48 + root + 7, 60 + root]
    }

    /// `chords` (each with its length in seconds) at `rate`, mono, tuned
    /// `tuning` cents from A440, with white noise of RMS `noise`.
    static func music(_ chords: [(KaraokeChord, Double)], rate: Double = KaraokeHarmony.analysisRate,
                      tuning: Double = 0, amplitude: Double = 0.03, noise: Double = 0, seed: UInt64 = 1) -> [Float] {
        var samples: [Double] = []
        for (chord, seconds) in chords {
            let count = Int(seconds * rate)
            var segment = [Double](repeating: 0, count: count)
            for midi in voicing(chord) {
                let hz = 440 * pow(2, (midi - 69 + tuning / 100) / 12)
                for h in 1...6 where hz * Double(h) < rate * 0.45 {
                    let phases = vDSP.ramp(withInitialValue: 0, increment: 2 * .pi * hz * Double(h) / rate, count: count)
                    segment = vDSP.add(multiplication: (vForce.sin(phases), amplitude / Double(h)), segment)
                }
            }
            samples += segment
        }
        if noise > 0 {
            var random = KaraokeScoringTests.Seeded(state: seed)
            for i in samples.indices { samples[i] += noise * 1.732 * random.signed() }
        }
        return samples.map(Float.init)
    }

    static func chord(_ name: String) -> KaraokeChord {
        KaraokeChord.all.first { $0.name == name }!
    }

    static func progression(_ names: [String], seconds: Double = 2) -> [(KaraokeChord, Double)] {
        names.map { (chord($0), seconds) }
    }

    static func track(_ chords: [(KaraokeChord, Double)], tuning: Double = 0, noise: Double = 0) -> KaraokeHarmony.Track {
        KaraokeHarmony.Track(frames: KaraokeHarmony.Analyser().frames(music(chords, tuning: tuning, noise: noise)))
    }

    /// The share of moments whose chord is the one playing, leaving out
    /// `margin` either side of each change (the window straddles it).
    static func accuracy(_ track: KaraokeHarmony.Track, _ chords: [(KaraokeChord, Double)], margin: Double = 0.4) -> Double {
        var bounds: [(start: Double, end: Double, chord: KaraokeChord)] = []
        var t = 0.0
        for (chord, seconds) in chords { bounds.append((t, t + seconds, chord)); t += seconds }
        var right = 0, judged = 0
        for moment in track.moments {
            guard let span = bounds.first(where: { moment.time >= $0.start + margin && moment.time <= $0.end - margin })
            else { continue }
            judged += 1
            if moment.chord == span.chord { right += 1 }
        }
        return judged > 0 ? Double(right) / Double(judged) : 0
    }

    // MARK: Chroma, key, chords

    func testChromaPeaksOnTheChordTones() {
        let analyser = KaraokeHarmony.Analyser()
        for name in ["C", "Am", "F#", "Ebm", "B", "Gm"] {
            let chord = Self.chord(name)
            let frames = analyser.frames(Self.music([(chord, 1.5)]))
            let chroma = frames.map { KaraokeHarmony.chroma($0, tuning: 0) }
            let mean = (0..<12).map { p in chroma.reduce(0) { $0 + $1[p] } / Double(chroma.count) }
            let top = Set(mean.indices.sorted { mean[$0] > mean[$1] }.prefix(3))
            XCTAssertEqual(top, chord.tones, "\(name): \(mean.map { String(format: "%.2f", $0) })")
        }
    }

    func testEveryTriadIsFound() {
        let chords = KaraokeChord.all.map { ($0, 1.5) }
        let track = Self.track(chords)
        let accuracy = Self.accuracy(track, chords)
        print("Key fit test: all 24 triads, chord accuracy \(String(format: "%.1f", accuracy * 100)) %")
        XCTAssertGreaterThanOrEqual(accuracy, 0.95)
    }

    func testAProgressionsChordsAreFound() {
        let chords = Self.progression(["G", "C", "D", "G", "Em", "C", "D", "G"])
        let track = Self.track(chords + chords)
        let accuracy = Self.accuracy(track, chords + chords)
        print("Key fit test: G C D G Em C D G, chord accuracy \(String(format: "%.1f", accuracy * 100)) %")
        XCTAssertGreaterThanOrEqual(accuracy, 0.97)
        let confident = track.moments.filter { $0.chordConfidence >= KaraokeScoring.keyFitMinimumConfidence }
        XCTAssertGreaterThan(Double(confident.count) / Double(track.moments.count), 0.85)
    }

    func testChordsThroughNoise() {
        // About 10 dB under the music.
        let chords = Self.progression(["A", "D", "E", "A", "F#m", "D", "E", "A"])
        let track = Self.track(chords, noise: 0.025)
        let accuracy = Self.accuracy(track, chords)
        print("Key fit test: noisy progression, chord accuracy \(String(format: "%.1f", accuracy * 100)) %")
        XCTAssertGreaterThanOrEqual(accuracy, 0.9)
        XCTAssertEqual(track.key, KaraokeKey(tonic: 9, minor: false))
    }

    func testEveryKeyIsFound() {
        // I–IV–V–I in each major key, i–iv–V–i in each minor (harmonic V).
        var right = 0
        for tonic in 0..<12 {
            let major = [0, 5, 7, 0].map { (KaraokeChord(root: (tonic + $0) % 12, minor: false), 2.0) }
            let minor = [(0, true), (5, true), (7, false), (0, true)].map { (KaraokeChord(root: (tonic + $0.0) % 12, minor: $0.1), 2.0) }
            let majorKey = Self.track(major).key, minorKey = Self.track(minor).key
            XCTAssertEqual(majorKey, KaraokeKey(tonic: tonic, minor: false))
            XCTAssertEqual(minorKey, KaraokeKey(tonic: tonic, minor: true))
            right += (majorKey == KaraokeKey(tonic: tonic, minor: false) ? 1 : 0) + (minorKey == KaraokeKey(tonic: tonic, minor: true) ? 1 : 0)
        }
        print("Key fit test: keys found \(right)/24")
    }

    func testTheKeyFollowsTheSongOverTime() {
        // 40 s in G major, then 40 s in E-flat major: the windowed key moves.
        let g = Self.progression(["G", "C", "D", "G"], seconds: 2.5)
        let eb = Self.progression(["Eb", "Ab", "Bb", "Eb"], seconds: 2.5)
        let track = Self.track(Array(repeating: g, count: 4).flatMap { $0 } + Array(repeating: eb, count: 4).flatMap { $0 })
        let early = track.moments.filter { $0.time > 5 && $0.time < 20 }
        let late = track.moments.filter { $0.time > 60 && $0.time < 75 }
        XCTAssertTrue(early.allSatisfy { $0.key == KaraokeKey(tonic: 7, minor: false) },
                      "\(Set(early.compactMap { $0.key?.name }))")
        XCTAssertTrue(late.allSatisfy { $0.key == KaraokeKey(tonic: 3, minor: false) },
                      "\(Set(late.compactMap { $0.key?.name }))")
        XCTAssertGreaterThan(early.map(\.keyConfidence).min() ?? 0, 0.5)
    }

    func testTheSongsOwnTuningIsFollowed() {
        // A = 432 Hz: about 32 cents flat.
        let chords = Self.progression(["D", "G", "A", "D", "Bm", "G", "A", "D"])
        let track = Self.track(chords, tuning: -31.8)
        XCTAssertEqual(track.tuning, -31.8, accuracy: 4)
        XCTAssertGreaterThanOrEqual(Self.accuracy(track, chords), 0.95)
        XCTAssertEqual(Self.track(chords).tuning, 0, accuracy: 4)
    }

    func testSilenceAndNoiseHaveNoChord() {
        let analyser = KaraokeHarmony.Analyser()
        let silent = KaraokeHarmony.Track(frames: analyser.frames([Float](repeating: 0, count: 11025 * 3)))
        XCTAssertTrue(silent.moments.allSatisfy { $0.silent && $0.chord == nil })
        var random = KaraokeScoringTests.Seeded(state: 7)
        let noise = (0..<(11025 * 5)).map { _ in Float(0.05 * random.signed()) }
        let hiss = KaraokeHarmony.Track(frames: analyser.frames(noise))
        let chordless = hiss.moments.filter { $0.chord == nil || $0.chordConfidence < KaraokeScoring.keyFitMinimumConfidence }
        XCTAssertGreaterThan(Double(chordless.count) / Double(hiss.moments.count), 0.9)
    }

    // MARK: The live stream

    func testTheStreamResamplesAndStampsOnTheHostClock() {
        for rate in [48_000.0, 44_100.0] {
            let chords = Self.progression(["C", "F", "G", "C"])
            let stereo = Self.music(chords, rate: rate)
            let stream = KaraokeHarmony.Stream()
            var frames: [KaraokeHarmony.Frame] = []
            let chunk = 512
            stereo.withUnsafeBufferPointer { buffer in
                var offset = 0
                while offset < buffer.count {
                    let count = min(chunk, buffer.count - offset)
                    frames += stream.push(left: buffer.baseAddress! + offset, right: buffer.baseAddress! + offset, count: count,
                                          rate: rate, start: 100 + Double(offset) / rate)
                    offset += count
                }
            }
            let first = try? XCTUnwrap(frames.first)
            XCTAssertEqual(first?.time ?? 0, 100 + Double(KaraokeHarmony.windowLength) / 2 / KaraokeHarmony.analysisRate, accuracy: 0.002)
            let expectedCount = (8 * KaraokeHarmony.analysisRate - Double(KaraokeHarmony.windowLength)) / Double(KaraokeHarmony.hopLength) + 1
            XCTAssertEqual(Double(frames.count), expectedCount.rounded(.down), accuracy: 2)
            let shifted = frames.map { frame -> KaraokeHarmony.Frame in var f = frame; f.time -= 100; return f }
            let track = KaraokeHarmony.Track(frames: shifted)
            XCTAssertGreaterThanOrEqual(Self.accuracy(track, chords), 0.95, "\(rate) Hz")
            // A gap in the stamps starts the windows over.
            let restarted = stereo.withUnsafeBufferPointer {
                stream.push(left: $0.baseAddress!, right: nil, count: 4_800, rate: rate, start: 500)
            }
            XCTAssertTrue(restarted.isEmpty, "a new window needs 4096 fresh samples")
        }
    }

    /// The analysis of a minute of 48 kHz stereo: resampling, windows, FFTs,
    /// then the song's key and chords. It must be far under real time.
    func testAnalysisCostIsFarBelowRealTime() {
        let chords = Self.progression(["G", "C", "D", "G", "Em", "C", "D", "G"], seconds: 2.5)
        let minute = Array(repeating: chords, count: 3).flatMap { $0 }
        let stereo = Self.music(minute, rate: 48_000)
        XCTAssertEqual(Double(stereo.count) / 48_000, 60, accuracy: 0.01)
        let stream = KaraokeHarmony.Stream()
        let began = Date()
        var frames: [KaraokeHarmony.Frame] = []
        stereo.withUnsafeBufferPointer { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = min(800, buffer.count - offset)
                frames += stream.push(left: buffer.baseAddress! + offset, right: buffer.baseAddress! + offset, count: count,
                                      rate: 48_000, start: Double(offset) / 48_000)
                offset += count
            }
        }
        let streamed = Date().timeIntervalSince(began)
        let track = KaraokeHarmony.Track(frames: frames)
        let total = Date().timeIntervalSince(began)
        print(String(format: "Key fit test: 60 s of 48 kHz stereo analysed in %.3f s (stream %.3f s, song %.3f s), %.2f %% of real time; %d frames",
                     total, streamed, total - streamed, total / 60 * 100, frames.count))
        XCTAssertGreaterThan(track.moments.count, 500)
        XCTAssertLessThan(total, 3, "at most 5 % of real time, even in a Debug build")
    }

    // MARK: Fit

    /// C F G C, twice (16 s): the harmony the fit tests sing over.
    static let cMajor: KaraokeHarmony.Track = track(progression(["C", "F", "G", "C", "C", "F", "G", "C"]))

    /// Three held notes of `hz` under the C chords (at 0.5, 6.5 and 8.5 s).
    static func notes(_ hz: Double) -> [KaraokeScorer.HeldNote] {
        [0.5, 6.5, 8.5].map { start in
            let times = stride(from: start, to: start + 1, by: 0.01).map { $0 }
            return KaraokeScorer.HeldNote(times: times, hz: times.map { _ in hz })
        }
    }

    static func hz(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }

    func testFitForChordScaleAndOutsideNotes() throws {
        XCTAssertEqual(Self.cMajor.key, KaraokeKey(tonic: 0, minor: false))
        let span = 0.0...16.0
        // E4 over C: a chord tone.
        let chord = KaraokeScorer.keyFit(notes: Self.notes(Self.hz(64)), harmony: Self.cMajor, span: span)
        XCTAssertNil(chord.detail.unavailable)
        XCTAssertEqual(chord.share, 1, accuracy: 0.02)
        XCTAssertEqual(chord.detail.chordToneShare, 1, accuracy: 0.02)
        XCTAssertEqual(chord.detail.notes.count, 3)
        XCTAssertEqual(chord.detail.notes.first?.pitchClass, 4)
        XCTAssertEqual(chord.detail.notes.first?.chord, Self.chord("C"))
        // D4 over C, in C major: a scale tone.
        let scale = KaraokeScorer.keyFit(notes: Self.notes(Self.hz(62)), harmony: Self.cMajor, span: span)
        XCTAssertEqual(scale.share, 0.7, accuracy: 0.02)
        XCTAssertEqual(scale.detail.scaleToneShare, 1, accuracy: 0.02)
        // F#4: neither.
        let outside = KaraokeScorer.keyFit(notes: Self.notes(Self.hz(66)), harmony: Self.cMajor, span: span)
        XCTAssertEqual(outside.share, 0.2, accuracy: 0.02)
        XCTAssertEqual(outside.detail.outsideShare, 1, accuracy: 0.02)
        // E4 37.5 cents sharp: a chord tone, at 0.75 for its tuning.
        let detuned = KaraokeScorer.keyFit(notes: Self.notes(Self.hz(64.375)), harmony: Self.cMajor, span: span)
        XCTAssertEqual(detuned.share, 0.75, accuracy: 0.03)
        XCTAssertEqual(detuned.detail.notes.first?.cents ?? 0, 37.5, accuracy: 2)
        XCTAssertEqual(detuned.detail.notes.first?.pitchClass, 4)
        // 30 cents flat of G4 (folds to G, the C chord's fifth), at 0.9.
        let flat = KaraokeScorer.keyFit(notes: Self.notes(Self.hz(66.7)), harmony: Self.cMajor, span: span)
        XCTAssertEqual(flat.share, 0.9, accuracy: 0.03)
        // One judged note only: a third of the item.
        let one = KaraokeScorer.keyFit(notes: Array(Self.notes(Self.hz(64)).prefix(1)), harmony: Self.cMajor, span: span)
        XCTAssertEqual(one.share, 1.0 / 3, accuracy: 0.02)
    }

    func testTheInTuneFactor() {
        XCTAssertEqual(KaraokeScorer.inTune(cents: 0), 1)
        XCTAssertEqual(KaraokeScorer.inTune(cents: 25), 1)
        XCTAssertEqual(KaraokeScorer.inTune(cents: -25), 1)
        XCTAssertEqual(KaraokeScorer.inTune(cents: 37.5), 0.75, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScorer.inTune(cents: -50), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScorer.inTune(cents: 50), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScorer.fit(pitchClass: 4, chord: Self.chord("C"), key: KaraokeKey(tonic: 0, minor: false)), 1)
        XCTAssertEqual(KaraokeScorer.fit(pitchClass: 2, chord: Self.chord("C"), key: KaraokeKey(tonic: 0, minor: false)), 0.7)
        XCTAssertEqual(KaraokeScorer.fit(pitchClass: 6, chord: Self.chord("C"), key: KaraokeKey(tonic: 0, minor: false)), 0.2)
        XCTAssertEqual(KaraokeScorer.fit(pitchClass: 6, chord: Self.chord("C"), key: KaraokeKey(tonic: 7, minor: false)), 0.7)
    }

    func testFitFollowsTheChordUnderEachNote() {
        // A held A4: a chord tone of F (2–4 s), a scale tone over C and G.
        let span = 0.0...16.0
        let overF = KaraokeScorer.keyFit(notes: [KaraokeScorer.HeldNote(times: stride(from: 2.5, to: 3.5, by: 0.01).map { $0 },
                                                                       hz: Array(repeating: Self.hz(69), count: 100))],
                                         harmony: Self.cMajor, span: span)
        XCTAssertEqual(overF.detail.notes.first?.fit ?? 0, 1, accuracy: 0.02)
        let overG = KaraokeScorer.keyFit(notes: [KaraokeScorer.HeldNote(times: stride(from: 4.5, to: 5.5, by: 0.01).map { $0 },
                                                                       hz: Array(repeating: Self.hz(69), count: 100))],
                                         harmony: Self.cMajor, span: span)
        XCTAssertEqual(overG.detail.notes.first?.fit ?? 0, 0.7, accuracy: 0.02)
    }

    func testKeyFitIsLeftOutWhenTheMusicIsntThere() {
        let span = 0.0...16.0
        let notes = Self.notes(Self.hz(64))
        XCTAssertEqual(KaraokeScorer.keyFit(notes: notes, harmony: nil, span: span).detail.unavailable, .noSystemAudio)
        let analyser = KaraokeHarmony.Analyser()
        let silent = KaraokeHarmony.Track(frames: analyser.frames([Float](repeating: 0, count: 11025 * 16)))
        XCTAssertEqual(KaraokeScorer.keyFit(notes: notes, harmony: silent, span: span).detail.unavailable, .noMusicHeard)
        var random = KaraokeScoringTests.Seeded(state: 3)
        let hiss = KaraokeHarmony.Track(frames: analyser.frames((0..<(11025 * 16)).map { _ in Float(0.05 * random.signed()) }))
        XCTAssertEqual(KaraokeScorer.keyFit(notes: notes, harmony: hiss, span: span).detail.unavailable, .unclearHarmony)
        // Music for only the first 2 s of a 16 s span: not heard enough.
        let brief = Self.track(Self.progression(["C"]))
        XCTAssertEqual(KaraokeScorer.keyFit(notes: notes, harmony: brief, span: span).detail.unavailable, .noMusicHeard)
        // Held notes, none under the music: nothing to judge them by.
        let late = notes.map { note in
            KaraokeScorer.HeldNote(times: note.times.map { $0 + 100 }, hz: note.hz)
        }
        XCTAssertEqual(KaraokeScorer.keyFit(notes: late, harmony: Self.cMajor, span: span).detail.unavailable, .unclearHarmony)
        // Clear music but no held notes: judged, at nothing.
        let none = KaraokeScorer.keyFit(notes: [], harmony: Self.cMajor, span: span)
        XCTAssertNil(none.detail.unavailable)
        XCTAssertEqual(none.share, 0)
    }

    // MARK: The score

    func testWithoutPitchTheOtherFourMakeAHundred() {
        let (score, _) = KaraokeScoringTests.score(KaraokeScoringTests.song, .init())
        XCTAssertEqual(score.pitchDetail.unavailable, .noSystemAudio)
        XCTAssertEqual(score.keyFitDetail.unavailable, .noSystemAudio)
        XCTAssertEqual(score.items.map(\.name), ["Presence", "Timing", "Steadiness", "Expression"])
        XCTAssertEqual(score.items.reduce(0) { $0 + $1.item.outOf }, 100, accuracy: 1e-9)
        XCTAssertEqual(score.presence.outOf, 20.0 * 100 / 70, accuracy: 1e-9)
        XCTAssertEqual(score.expression.outOf, 15.0 * 100 / 70, accuracy: 1e-9)
        XCTAssertEqual(score.pitch.outOf, 0)
        XCTAssertEqual(score.shownLabel, KaraokeScore.label)
        XCTAssertGreaterThanOrEqual(score.total, 90)
        // Full marks are 100 either way, rounded as the card shows them.
        var full = KaraokeScore.zero
        for keyPath in [\KaraokeScore.presence, \.timing, \.steadiness, \.expression, \.pitch] {
            full[keyPath: keyPath].points = full[keyPath: keyPath].outOf
        }
        XCTAssertEqual(full.total, 100)
        XCTAssertEqual(full.items.count, 5)
        XCTAssertEqual(full.items.map(\.name), ["Presence", "Timing", "Steadiness", "Expression", "Pitch"])
        full.leaveOutPitch(.noMusicHeard)
        XCTAssertEqual(full.total, 100)
        XCTAssertEqual(full.items.map { Int($0.item.outOf.rounded()) }.reduce(0, +), 100)
        XCTAssertEqual(full.pitchDetail.unavailable?.reason, "The music wasn’t heard on this Mac")
        XCTAssertEqual(full.items.map { Int($0.item.outOf.rounded()) }, [29, 29, 21, 21])
    }

    /// A G major chord under the whole test song (song seconds).
    static let gUnderTheSong: KaraokeHarmony.Track = track([(chord("G"), (KaraokeScoringTests.song.last?.end ?? 40) + 2)])

    func testASingerInTheKeyFitsAndOneOutOfItDoesnt() {
        // The test singer holds G and A (G major's tonic and second).
        let (inKey, _) = Self.sing(transpose: 0)
        XCTAssertNil(inKey.pitchDetail.unavailable)
        XCTAssertEqual(inKey.items.count, 5)
        XCTAssertEqual(inKey.keyFitDetail.notes.count, 8)
        XCTAssertEqual(inKey.pitchDetail.keyFitShare, 1, "no reference melody: all Key fit")
        XCTAssertGreaterThan(inKey.pitch.points, 24, "\(inKey.keyFitDetail)")
        XCTAssertEqual(inKey.presence.outOf, 20)
        XCTAssertGreaterThanOrEqual(inKey.total, 85)
        // A semitone sharp (G# and A#): outside G major.
        let (outOfKey, _) = Self.sing(transpose: 1)
        XCTAssertLessThan(outOfKey.pitch.points, 9, "\(outOfKey.keyFitDetail)")
        XCTAssertLessThan(outOfKey.total, inKey.total - 10)
        // Everything else is the same singing.
        XCTAssertEqual(outOfKey.presence, inKey.presence)
        XCTAssertEqual(outOfKey.timing, inKey.timing)
    }

    static func sing(transpose: Double) -> (KaraokeScore, KaraokeScorer) {
        let scorer = KaraokeScorer(lines: KaraokeScoringTests.song)
        for var frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) {
            frame.hz = frame.hz.map { $0 * pow(2, transpose / 12) }
            scorer.add(frame)
        }
        return (scorer.score(harmony: gUnderTheSong), scorer)
    }

    // MARK: The feed and the fan-out

    func testTheFeedStampsFramesOnTheSongClockAfterTheOutputLatency() throws {
        // Song second 0 is host second 1000; nothing counts while paused (< 1002).
        let feed = KaraokeHarmonyFeed(songTime: { $0 >= 1002 ? $0 - 1000 : nil })
        feed.setLatency(0.25)
        let music = Self.music(Self.progression(["E", "A", "B", "E"]), rate: 48_000)
        music.withUnsafeBufferPointer { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = min(480, buffer.count - offset)
                feed.push(left: buffer.baseAddress! + offset, right: nil, count: count, rate: 48_000,
                          host: 1000 + Double(offset) / 48_000)
                offset += count
            }
        }
        feed.drain()
        XCTAssertNil(feed.track(), "never connected: Key fit is left out")
        feed.markConnected()
        let track = try XCTUnwrap(feed.track())
        let first = try XCTUnwrap(track.moments.first)
        XCTAssertGreaterThanOrEqual(first.time, 2)
        // Frames are 100 ms apart, each heard 0.25 s after the tap had it.
        let expected = 0.25 + Double(KaraokeHarmony.windowLength) / 2 / KaraokeHarmony.analysisRate
        let offset = (first.time - expected) / KaraokeHarmony.hopSeconds
        XCTAssertEqual(offset, offset.rounded(), accuracy: 0.05)
        let moment = try XCTUnwrap(track.moments.first { abs($0.time - 3) < 0.06 })
        XCTAssertEqual(moment.chord, Self.chord("A"), "song second 3 is the second chord, A")
    }

    func testTheProcessorHandsDecodedAudioToListeners() {
        let listeners = SystemAudioSamples()
        let processor = AudioPCMProcessor(target: VisualizerAudio(), deliveryQueue: nil, listeners: listeners,
                                          hostNow: { 500 }) { _ in }
        let format = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1,
            mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var samples = [Float](repeating: 0, count: 2048)
        for i in 0..<1024 { samples[2 * i] = 0.25; samples[2 * i + 1] = -0.25 }
        func feed() {
            samples.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2,
                    mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
                processor.process(&list, format: format)
            }
        }
        feed()
        processor.drain(now: 1)
        var got: [(count: Int, rate: Double, host: Double, left: Float, right: Float?)] = []
        let id = listeners.add { left, right, count, rate, host in got.append((count, rate, host, left[0], right?[0])) }
        feed()
        processor.drain(now: 2)
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got.first?.count, 1024)
        XCTAssertEqual(got.first?.rate, 48_000)
        XCTAssertEqual(got.first?.host ?? 0, 500 - 1024.0 / 48_000, accuracy: 1e-9, "stamped back from the drain")
        XCTAssertEqual(got.first?.left, 0.25)
        XCTAssertEqual(got.first?.right, -0.25)
        listeners.remove(id)
        feed()
        processor.drain(now: 3)
        XCTAssertEqual(got.count, 1, "no listeners, nothing handed on")
    }
}

// MARK: - The model's use of the Mac's audio

/// A pretend source of the Mac's audio.
@MainActor
final class FakeMusicSource: KaraokeMusicSource {
    var permitted = false
    var outputLatency = 0.0
    private(set) var starts = 0, stops = 0
    private(set) var deliver: KaraokeMusicSink?
    var listening: Bool { deliver != nil }
    nonisolated init() {}
    func start(deliver: @escaping KaraokeMusicSink) { starts += 1; self.deliver = deliver }
    func stop() { stops += 1; deliver = nil }

    /// `samples` at `rate`, starting at host `host`, in 1102-sample chunks.
    func play(_ samples: [Float], rate: Double, host: Double) {
        guard let deliver else { return }
        samples.withUnsafeBufferPointer { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = min(1_102, buffer.count - offset)
                deliver(buffer.baseAddress! + offset, nil, count, rate, host + Double(offset) / rate)
                offset += count
            }
        }
    }
}

@MainActor
final class KaraokeKeyFitModelTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput
    var host = 0.0
    var inputs: [Fake] = []
    let music = FakeMusicSource()

    func model() -> KaraokeScoringModel {
        KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mixer-aux")] },
                            makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                            hostNow: { [unowned self] in self.host }, music: music)
    }

    func play(_ model: KaraokeScoringModel, at time: Double, playing: Bool = true) {
        host = time + 1000
        model.update(song: "a", lines: KaraokeScoringTests.song, time: time, playing: playing)
    }

    func sing(_ input: Fake) {
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
    }

    func testWithoutPermissionTheMusicIsNeverAskedForAndKeyFitIsLeftOut() throws {
        music.permitted = false
        let model = model()
        play(model, at: 0.5)
        XCTAssertEqual(music.starts, 0)
        let input = try XCTUnwrap(inputs.first)
        sing(input)
        model.drain()
        let card = try XCTUnwrap(model.cardStart)
        play(model, at: card + 0.1)
        let score = try XCTUnwrap(model.result?.mics.first?.score)
        XCTAssertEqual(score.pitchDetail.unavailable, .noSystemAudio)
        XCTAssertEqual(score.items.count, 4)
        XCTAssertGreaterThanOrEqual(model.result?.total ?? 0, 85)
        XCTAssertEqual(music.starts, 0)
    }

    func testTheMusicIsHeardOnlyWhileTheSongPlaysAndJudgesTheSinging() throws {
        music.permitted = true
        let model = model()
        play(model, at: 0.5, playing: false)
        XCTAssertEqual(music.starts, 0, "paused: not listened to")
        play(model, at: 0.5)
        XCTAssertEqual(music.starts, 1)
        XCTAssertTrue(music.listening)
        play(model, at: 0.6, playing: false)
        XCTAssertFalse(music.listening, "pausing stops listening")
        play(model, at: 0.6)
        XCTAssertEqual(music.starts, 2)
        // The song's music: G major under the whole song, on the host clock.
        let seconds = (KaraokeScoringTests.song.last?.end ?? 40) + 2
        music.play(KaraokeKeyFitTests.music([(KaraokeKeyFitTests.chord("G"), seconds)]), rate: KaraokeHarmony.analysisRate,
                   host: 1000)
        sing(try XCTUnwrap(inputs.first))
        model.drain()
        let card = try XCTUnwrap(model.cardStart)
        play(model, at: card + 0.1)
        XCTAssertFalse(music.listening, "the singing is over: no more listening")
        let score = try XCTUnwrap(model.result?.mics.first?.score)
        XCTAssertNil(score.pitchDetail.unavailable, "\(score.keyFitDetail)")
        XCTAssertEqual(score.items.count, 5)
        XCTAssertGreaterThan(score.pitch.points, 24)
        XCTAssertEqual(score.keyFitDetail.key.map { $0.scale.contains(7) }, true)
        model.stop()
        XCTAssertFalse(music.listening)
    }

    func testWhileHearMicsPlaysTheSingersTheMusicIsNotListenedTo() throws {
        music.permitted = true
        var hearing = true
        let model = KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mixer-aux")] },
                                        makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                                        hostNow: { [unowned self] in self.host }, music: music, micsAudible: { hearing })
        play(model, at: 0.5)
        XCTAssertEqual(music.starts, 0, "the Mac's audio would carry the singer's own voice")
        XCTAssertTrue(model.referenceNote().contains("Hear mics"))
        hearing = false
        play(model, at: 0.6)
        XCTAssertEqual(music.starts, 1, "Hear mics off: the song is listened to again")
        hearing = true
        play(model, at: 0.7)
        XCTAssertFalse(music.listening, "Hear mics on again: listening stops")
    }

    func testANewSongListensAfresh() throws {
        music.permitted = true
        let model = model()
        play(model, at: 0.5)
        XCTAssertEqual(music.starts, 1)
        host = 1000.5
        model.update(song: "b", lines: KaraokeScoringTests.song, time: 0.5, playing: true)
        XCTAssertEqual(music.stops, 1)
        XCTAssertEqual(music.starts, 2)
    }
}
