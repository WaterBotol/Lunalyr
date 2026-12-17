import Accelerate
import AVFoundation
import Metal
import XCTest
@testable import VersoCustom

/// Learning a tune, measured against a known answer: a synthetic singer
/// (a buzz through moving vowel formants, with scoops, glides between notes,
/// quick runs on one syllable, a wide vibrato on held notes, breath, short
/// consonants between words, a doubled line in the chorus and a little
/// room) sings a made-up tune over a synthetic band (kick, snare, hats,
/// bass, a chord pad, and a synth lead in the intro and the break, where
/// nobody sings). Everything is made here in code: nothing is downloaded and
/// nothing is played. It goes through the app's own path for learning
/// (`KaraokeTuneFeed`: SCNet where the model runs, the tracker and its gates,
/// then `KaraokeTune.learned`), with YIN through the strict gate (before
/// December 2026) and through the stem's (`KaraokeMelody.Gates.stem`), and
/// with SwiftF0 (`KaraokeStemPitch`, the way now), and prints:
///   - frames: the share of sung time (10 ms frames the singer was voiced)
///     with a confident frame, and with one within 50 cents of the sung
///     pitch then; and the share of confident frames that are right;
///   - notes: the share of sung time under a learned note, and under one
///     within 50 cents of the note being sung;
///   - strip: the same for the notes as the strip draws them (`phrased`);
///   - false: confident frames on the band-only stretches (synth lead included).
/// A synthetic singer ranks the gates; it doesn't predict real songs.
final class KaraokeMelodyTrialTests: XCTestCase {
    static let rate = KaraokeSongVoice.rate

    // MARK: The made-up song

    struct SungNote { var start: Double; var end: Double; var midi: Double }
    struct Word { var start: Double; var end: Double; var notes: [SungNote]; var vowel: Int }
    struct Song {
        var words: [Word]
        var lines: [LyricsFetcher.Line]
        /// Stretches with no singing at all (s).
        var bandOnly: [ClosedRange<Double>]
        /// The synth lead's notes (in the band-only stretches).
        var lead: [SungNote]
        var chorus: ClosedRange<Double>
        var seconds: Double
    }

    struct Seeded {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
        mutating func signed() -> Double { next() * 2 - 1 }
        mutating func pick(_ low: Double, _ high: Double) -> Double { low + (high - low) * next() }
    }

    static let scale: [Double] = [0, 2, 4, 5, 7, 9, 11]

    /// Verse and chorus lines of words; a word holds one note, or a quick
    /// run of two to four.
    static func song(seed: UInt64 = 7) -> Song {
        var random = Seeded(state: seed)
        var words: [Word] = [], lines: [LyricsFetcher.Line] = []
        func degree(_ midi: Double) -> Int {
            let octave = Int((midi / 12).rounded(.down))
            let pc = midi - Double(octave * 12)
            let index = scale.firstIndex { abs($0 - pc) < 0.5 } ?? 0
            return octave * 7 + index
        }
        func midi(_ degree: Int) -> Double {
            let octave = Int((Double(degree) / 7).rounded(.down))
            return Double(octave * 12) + scale[degree - octave * 7]
        }
        func sing(from start: Double, lineCount: Int, around centre: Double) -> Double {
            var t = start
            var step = degree(centre)
            for _ in 0..<lineCount {
                let lineStart = t
                var lineWords: [LyricsFetcher.Word] = []
                let count = 5 + Int(random.next() * 3)
                for w in 0..<count {
                    let last = w == count - 1
                    let length = last ? random.pick(0.8, 1.3) : random.pick(0.24, 0.6)
                    var notes: [SungNote] = []
                    let run = !last && length > 0.4 && random.next() < 0.3
                    if run {
                        // A quick run on one syllable: 70–150 ms a note.
                        var at = t
                        let parts = 2 + Int(random.next() * 3)
                        let each = length / Double(parts)
                        for _ in 0..<parts {
                            step += random.next() < 0.5 ? 1 : -1
                            notes.append(SungNote(start: at, end: at + each, midi: midi(step)))
                            at += each
                        }
                    } else {
                        let move = Int((random.signed() * 2.6).rounded())
                        step = max(degree(centre) - 5, min(degree(centre) + 5, step + move))
                        notes.append(SungNote(start: t, end: t + length, midi: midi(step)))
                    }
                    words.append(Word(start: t, end: t + length, notes: notes, vowel: Int(random.next() * 5)))
                    lineWords.append(LyricsFetcher.Word(text: "la", start: t, end: t + length))
                    // A consonant between words; now and then a breath.
                    t += length + (random.next() < 0.15 ? random.pick(0.12, 0.2) : random.pick(0.03, 0.06))
                }
                lines.append(LyricsFetcher.Line(start: lineStart, end: t, text: lineWords.map(\.text).joined(separator: " "),
                                                words: lineWords, isInstrumental: false, wordTimed: true))
                t += random.pick(0.7, 1.1)
            }
            return t
        }
        var lead: [SungNote] = []
        func play(from start: Double, to end: Double) {
            var t = start, step = degree(72)
            while t < end - 0.3 {
                let length = random.pick(0.2, 0.5)
                step += Int((random.signed() * 2).rounded())
                lead.append(SungNote(start: t, end: min(end, t + length), midi: midi(step)))
                t += length + 0.03
            }
        }
        play(from: 1.0, to: 5.5)
        let verseEnd = sing(from: 6.0, lineCount: 3, around: 62)
        let breakStart = verseEnd + 0.3, breakEnd = breakStart + 6
        play(from: breakStart + 0.5, to: breakEnd - 0.5)
        let chorusStart = breakEnd + 0.5
        let chorusEnd = sing(from: chorusStart, lineCount: 3, around: 69)
        let seconds = chorusEnd + 4
        // Band-only from a second after the last word: the room's tail is the singer's.
        let bandOnly: [ClosedRange<Double>] = [0.3...5.7, (verseEnd + 1)...(breakEnd - 0.1), (chorusEnd + 1)...(seconds - 0.3)]
        return Song(words: words, lines: lines, bandOnly: bandOnly,
                    lead: lead, chorus: chorusStart...chorusEnd, seconds: seconds)
    }

    // MARK: The singer

    /// Formants (Hz) and bandwidths of a, e, i, o, u.
    static let vowels: [[(f: Double, bw: Double)]] = [
        [(730, 90), (1090, 110), (2440, 170)], [(530, 70), (1840, 100), (2480, 160)],
        [(290, 60), (2250, 100), (2890, 170)], [(570, 80), (840, 100), (2410, 170)],
        [(300, 60), (870, 90), (2240, 170)],
    ]

    /// The singer's pitch at each sample (MIDI, nil when unvoiced), and the
    /// note being sung.
    struct Voice { var samples: [Float]; var f0: [Double?]; var target: [Double?] }

    /// `rough`: a breathier voice (aspiration about 12 dB under the buzz,
    /// pulsed with each cycle), 0.8 % jitter, and a bigger room, 35 % wet.
    /// `third`: a diatonic third over the tune (a harmony line).
    static func voice(_ song: Song, detune: Double = 0, delay: Double = 0, only: ClosedRange<Double>? = nil,
                      rough: Bool = false, third: Bool = false, seed: UInt64 = 11) -> Voice {
        let rate = Self.rate
        let count = Int(song.seconds * rate)
        var out = [Float](repeating: 0, count: count)
        var f0 = [Double?](repeating: nil, count: count)
        var target = [Double?](repeating: nil, count: count)
        var random = Seeded(state: seed)
        var drift = 0.0
        var phase = 0.0
        var noise = Seeded(state: seed &+ 99)
        var cycle = 0.0, jitter = 1.0
        func up(_ midi: Double) -> Double {
            let pc = Int(midi.rounded()) % 12
            return midi + ([0, 5, 7].contains(pc) ? 4 : 3)
        }
        for word in song.words {
            if let only, !only.contains(word.start) { continue }
            let from = Int((word.start + delay) * rate), to = min(count, Int((word.end + delay) * rate))
            guard to > from else { continue }
            let scoop = random.next() < 0.5 ? random.pick(60, 110) : 0
            let vibratoDepth = random.pick(50, 80), vibratoRate = random.pick(5.0, 6.2)
            var source = [Float](repeating: 0, count: to - from)
            for i in from..<to {
                let t = Double(i) / rate - delay
                let index = word.notes.lastIndex { $0.start <= t + 1e-9 } ?? 0
                let note = word.notes[index]
                let written = third ? up(note.midi) : note.midi
                var midi = written
                // A glide from the note before over 40 ms.
                if index > 0, t - note.start < 0.04 {
                    let a = (t - note.start) / 0.04
                    let before = third ? up(word.notes[index - 1].midi) : word.notes[index - 1].midi
                    midi = before + (written - before) * (0.5 - 0.5 * cos(Double.pi * a))
                }
                let age = t - word.start
                var cents = -scoop * max(0, 1 - age / 0.07)
                if note.end - note.start > 0.35, t - note.start > 0.2 {
                    let into = t - note.start - 0.2
                    cents += vibratoDepth * min(1, into / 0.2) * sin(2 * Double.pi * vibratoRate * into)
                }
                if i % 441 == 0 { drift = 0.9 * drift + 0.1 * 8 * random.signed() }
                cents += drift + detune
                let sung = midi + cents / 100
                f0[i] = sung
                target[i] = note.midi
                let hz = KaraokePitch.hz(midi: sung) * jitter
                phase += 2 * Double.pi * hz / rate
                if phase > 2 * Double.pi * 1000 { phase -= 2 * Double.pi * 1000 }
                if rough, (phase / (2 * Double.pi)).rounded(.down) != cycle {
                    // A new glottal cycle: its own length, ±0.8 % or so.
                    cycle = (phase / (2 * Double.pi)).rounded(.down)
                    let wobble: Double = random.signed() + random.signed()
                    jitter = 1 + 0.0068 * wobble
                }
                var value = 0.0
                let harmonics = min(40, Int(5_000 / hz))
                for h in 1...max(1, harmonics) { value += sin(Double(h) * phase) / pow(Double(h), 1.1) }
                let attack = min(1, age / 0.015, (word.end - word.start - age) / 0.02)
                let shimmer = 1 + 0.05 * sin(2 * Double.pi * 3.1 * t + Double(word.vowel))
                let breath = rough ? 0.17 * (0.55 + 0.45 * cos(phase)) : 0.04
                source[i - from] = Float((0.32 * value + breath * noise.signed()) * max(0, attack) * shimmer)
            }
            // Through the word's vowel: three resonators in a row.
            var shaped = source
            for formant in vowels[word.vowel] {
                let c = -exp(-2 * Double.pi * formant.bw / rate)
                let b = 2 * exp(-Double.pi * formant.bw / rate) * cos(2 * Double.pi * formant.f / rate)
                let a = 1 - b - c
                var y1 = 0.0, y2 = 0.0
                for k in shaped.indices {
                    let y = a * Double(shaped[k]) + b * y1 + c * y2
                    y2 = y1
                    y1 = y
                    shaped[k] = Float(y)
                }
            }
            for k in shaped.indices { out[from + k] += shaped[k] }
            // A consonant just after the word (before the next one).
            let hiss = min(count, to + Int(0.03 * rate))
            var last = 0.0
            for i in to..<hiss {
                let white = noise.signed()
                out[i] += Float(0.05 * (white - last))
                last = white
            }
        }
        // A room: three combs, 12 % wet (35 % and longer for `rough`).
        var wet = [Float](repeating: 0, count: count)
        let combs: [(Double, Double)] = rough ? [(49.7, 0.84), (61.3, 0.82), (71.1, 0.8)] : [(29.7, 0.72), (37.1, 0.7), (41.1, 0.68)]
        for (delayMs, gain) in combs {
            let d = Int(delayMs / 1000 * rate)
            var comb = [Float](repeating: 0, count: count)
            for i in 0..<count { comb[i] = out[i] + (i >= d ? Float(gain) * comb[i - d] : 0) }
            for i in 0..<count { wet[i] += comb[i] }
        }
        let level = rms(out) / max(1e-9, rms(wet))
        let mix: Float = rough ? 0.35 : 0.12
        for i in 0..<count { out[i] += mix * level * wet[i] }
        return Voice(samples: out, f0: f0, target: target)
    }

    // MARK: The band

    /// Left and right: drums, bass and a pad under all of it, the synth lead
    /// where nobody sings.
    static func band(_ song: Song, seed: UInt64 = 5) -> (left: [Float], right: [Float], lead: [Float]) {
        let rate = Self.rate
        let count = Int(song.seconds * rate)
        var left = [Float](repeating: 0, count: count), right = left, lead = left
        var noise = Seeded(state: seed)
        let roots: [Double] = [48, 45, 41, 43]  // C, A, F, G
        let thirds: [[Double]] = [[0, 4, 7], [0, 3, 7], [0, 4, 7], [0, 4, 7]]
        var lowpass = (bass: 0.0, padL: 0.0, padR: 0.0, hat: 0.0)
        for i in 0..<count {
            let t = Double(i) / rate
            let bar = Int(t / 2) % 4, beat = t.truncatingRemainder(dividingBy: 0.5), eighth = t.truncatingRemainder(dividingBy: 0.25)
            let beatIndex = Int(t / 0.5) % 4
            var kick = 0.0, snare = 0.0, hat = 0.0
            if beatIndex % 2 == 0, beat < 0.25 {
                let hz = 50 + 90 * exp(-beat / 0.03)
                kick = 0.9 * sin(2 * Double.pi * hz * beat) * exp(-beat / 0.09)
            }
            if beatIndex % 2 == 1, beat < 0.2 {
                let rattle: Double = 0.5 * noise.signed()
                let body: Double = 0.3 * sin(2 * Double.pi * 190 * beat)
                snare = (rattle + body) * exp(-beat / 0.05)
            }
            if eighth < 0.05 {
                let white = noise.signed()
                lowpass.hat = 0.5 * lowpass.hat + 0.5 * white
                hat = 0.18 * (white - lowpass.hat) * exp(-eighth / 0.015)
            }
            // Bass: the bar's root in eighths, a soft saw.
            let bassHz = KaraokePitch.hz(midi: roots[bar] - 12)
            let saw = 2 * (bassHz * t - (bassHz * t).rounded(.down)) - 1
            lowpass.bass += 0.03 * (saw - lowpass.bass)
            let bass = 0.6 * lowpass.bass * (eighth < 0.22 ? 1 : 0.3)
            // Pad: the bar's triad an octave and a half up, two slightly
            // detuned saws a side.
            var padL = 0.0, padR = 0.0
            for (k, interval) in thirds[bar].enumerated() {
                let hz = KaraokePitch.hz(midi: roots[bar] + 12 + interval)
                for (side, detune) in [(0, 0.997), (1, 1.003)] {
                    let f = hz * detune * (1 + 0.001 * Double(k))
                    let s = 2 * (f * t - (f * t).rounded(.down)) - 1
                    if side == 0 { padL += s } else { padR += s }
                }
            }
            lowpass.padL += 0.06 * (padL - lowpass.padL)
            lowpass.padR += 0.06 * (padR - lowpass.padR)
            let drums = kick + snare
            left[i] = Float(drums + bass + 0.12 * lowpass.padL + 0.8 * hat)
            right[i] = Float(drums + bass + 0.12 * lowpass.padR + 1.2 * hat)
        }
        // The synth lead: a bright square-ish wave with vibrato.
        var phase = 0.0
        for note in song.lead {
            let from = Int(note.start * rate), to = min(count, Int(note.end * rate))
            for i in from..<to {
                let age = Double(i) / rate - note.start
                let hz = KaraokePitch.hz(midi: note.midi + 0.3 * sin(2 * Double.pi * 5.5 * age))
                phase += 2 * Double.pi * hz / rate
                var value = 0.0
                for h in stride(from: 1, through: 15, by: 2) where hz * Double(h) < 8_000 { value += sin(Double(h) * phase) / Double(h) }
                let envelope = min(1, age / 0.01, (note.end - note.start - age) / 0.02)
                lead[i] = Float(0.35 * value * max(0, envelope))
            }
        }
        return (left, right, lead)
    }

    static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var value: Float = 0
        vDSP_rmsqv(samples, 1, &value, vDSP_Length(samples.count))
        return value
    }

    // MARK: Through the app's path

    /// Hands back what it is given: a clean voice, "separated".
    final class Whole: KaraokeVocalModel {
        func vocal(left: [Float], right: [Float]) throws -> [Float] { vDSP.multiply(0.5, vDSP.add(left, right)) }
    }

    /// SCNet once per mix: its pieces again, in order, for the other gate.
    final class Replay: KaraokeVocalModel {
        let model: KaraokeVocalModel
        var made: [[Float]] = []
        var next = 0
        init(_ model: KaraokeVocalModel) { self.model = model }
        func vocal(left: [Float], right: [Float]) throws -> [Float] {
            defer { next += 1 }
            if next < made.count { return made[next] }
            let voice = try model.vocal(left: left, right: right)
            made.append(voice)
            return voice
        }
    }

    static func learn(left: [Float], right: [Float], stemPitch: KaraokeTuneFeed.StemPitch,
                      model: @escaping () -> KaraokeVocalModel?) async -> [KaraokeMelody.Frame] {
        // Never leave the feed given up for the tests after.
        KaraokeTuneFeed.tryAgain()
        defer { KaraokeTuneFeed.tryAgain() }
        let feed = KaraokeTuneFeed(songTime: { $0 }, makeSeparator: { _ in nil }, makeModel: model, stemPitch: stemPitch)
        let chunk = 4_410
        var offset = 0
        while offset < left.count {
            let count = min(chunk, left.count - offset)
            let l = Array(left[offset..<(offset + count)]), r = Array(right[offset..<(offset + count)])
            l.withUnsafeBufferPointer { lp in
                r.withUnsafeBufferPointer { rp in
                    feed.push(left: lp.baseAddress!, right: rp.baseAddress!, count: count, rate: rate, host: Double(offset) / rate)
                }
            }
            offset += count
        }
        return await feed.finished()?.frames ?? []
    }

    struct Result {
        var frameCover = 0.0, frameRight = 0.0, precision = 0.0
        var noteCover = 0.0, noteRight = 0.0
        var stripCover = 0.0, stripRight = 0.0
        /// Confident frames where only the synth lead plays with the band,
        /// and where the band plays alone; note-seconds learned in either.
        var falseLead = 0.0, falseBand = 0.0, falseNotes = 0.0
        /// Confident frames inside the lines' windows where nobody sings
        /// (between words and lines, the room's tail), and sung time under a
        /// note there (s): what the windows don't keep out.
        var falseInLines = 0.0, falseInLinesNotes = 0.0
        var notes = 0, stripNotes = 0
        var saved = false
        var diagnosis = ""
    }

    /// The figures for one listen's frames against the singer.
    static func measure(_ frames: [KaraokeMelody.Frame], voice: Voice, song: Song) -> Result {
        var result = Result()
        let hop = KaraokePitch.hopSeconds
        var byTime: [Int: KaraokeMelody.Frame] = [:]
        for frame in frames { byTime[Int((frame.time / hop).rounded())] = frame }
        func f0(at time: Double) -> Double? {
            let i = Int(time * rate)
            return voice.f0.indices.contains(i) ? voice.f0[i] : nil
        }
        func target(at time: Double) -> Double? {
            let i = Int(time * rate)
            return voice.target.indices.contains(i) ? voice.target[i] : nil
        }
        let timed = KaraokeScoringSong(lines: song.lines)
        let learned = KaraokeTune.learned(title: "Trial", artist: "Made Up", duration: song.seconds, frames: frames, song: timed,
                                          shift: 0, framesShift: 0)
        let notes = KaraokeTune.notes(KaraokeTune.inLines(frames, song: timed, shift: 0, framesShift: 0))
        let strip = KaraokeTune.phrased(KaraokeTune.calm(notes), words: KaraokeTune.timedWords(timed))
        result.saved = learned.tune != nil
        result.notes = notes.count
        result.stripNotes = strip.count
        result.diagnosis = KaraokeTune.Diagnosis(frames, song: timed, shift: 0, framesShift: 0).text ?? "-"
        func note(at time: Double, in notes: [KaraokeTuneNote]) -> KaraokeTuneNote? {
            notes.first { $0.start <= time && time < $0.end }
        }
        var sung = 0, covered = 0, right = 0, confident = 0, confidentRight = 0
        var noteCovered = 0, noteRight = 0, stripCovered = 0, stripRight = 0
        let frameCount = Int(song.seconds / hop)
        for k in 0..<frameCount {
            let time = Double(k) * hop
            guard f0(at: time) != nil, let goal = target(at: time) else { continue }
            sung += 1
            if let frame = byTime[k], frame.confident, let midi = frame.midi {
                covered += 1
                confident += 1
                let near = stride(from: -0.02, through: 0.02, by: 0.005).compactMap { f0(at: time + $0) }
                if near.contains(where: { abs(midi - $0) <= 0.5 }) { right += 1; confidentRight += 1 }
            }
            if let n = note(at: time, in: notes) {
                noteCovered += 1
                if abs(n.midi - goal) <= 0.5 { noteRight += 1 }
            }
            if let n = note(at: time, in: strip) {
                stripCovered += 1
                if abs(n.midi - goal) <= 0.5 { stripRight += 1 }
            }
        }
        var lead = (all: 0, wrong: 0), band = (all: 0, wrong: 0)
        for frame in frames where song.bandOnly.contains(where: { $0.contains(frame.time) }) {
            let led = song.lead.contains { frame.time >= $0.start - 0.05 && frame.time <= $0.end + 0.3 }
            if led { lead.all += 1; if frame.confident { lead.wrong += 1 } } else { band.all += 1; if frame.confident { band.wrong += 1 } }
        }
        let windows = timed.lines.map { KaraokeTune.window($0.start, $0.end, shift: 0) }
        func unsung(_ time: Double) -> Bool {
            stride(from: -0.06, through: 0.06, by: 0.01).allSatisfy { f0(at: time + $0) == nil }
        }
        var inside = (all: 0, wrong: 0)
        for frame in frames where windows.contains(where: { $0.contains(frame.time) }) && unsung(frame.time) {
            inside.all += 1
            if frame.confident { inside.wrong += 1 }
        }
        result.falseInLines = inside.all > 0 ? Double(inside.wrong) / Double(inside.all) : 0
        for k in 0..<Int(song.seconds / KaraokePitch.hopSeconds) {
            let time = Double(k) * KaraokePitch.hopSeconds
            if unsung(time), windows.contains(where: { $0.contains(time) }), notes.contains(where: { $0.start <= time && time < $0.end }) {
                result.falseInLinesNotes += KaraokePitch.hopSeconds
            }
        }
        for note in learned.tune?.notes ?? [] {
            for stretch in song.bandOnly { result.falseNotes += max(0, min(note.end, stretch.upperBound) - max(note.start, stretch.lowerBound)) }
        }
        let s = Double(max(1, sung))
        result.frameCover = Double(covered) / s
        result.frameRight = Double(right) / s
        result.precision = confident > 0 ? Double(confidentRight) / Double(confident) : 0
        result.noteCover = Double(noteCovered) / s
        result.noteRight = Double(noteRight) / s
        result.stripCover = Double(stripCovered) / s
        result.stripRight = Double(stripRight) / s
        result.falseLead = lead.all > 0 ? Double(lead.wrong) / Double(lead.all) : 0
        result.falseBand = band.all > 0 ? Double(band.wrong) / Double(band.all) : 0
        return result
    }

    static func row(_ name: String, _ r: Result) -> String {
        func p(_ value: Double) -> String { String(format: "%5.1f", value * 100) }
        return "\(name) | \(p(r.frameCover)) \(p(r.frameRight)) \(p(r.precision)) | \(p(r.noteCover)) \(p(r.noteRight)) | "
            + "\(p(r.stripCover)) \(p(r.stripRight)) | \(p(r.falseLead)) \(p(r.falseBand)) \(String(format: "%.1f s", r.falseNotes)) | "
            + "\(p(r.falseInLines)) \(String(format: "%.1f s", r.falseInLinesNotes)) | "
            + "\(r.notes) / \(r.stripNotes) | \(r.saved ? "kept" : "not kept")\n"
            + "    \(r.diagnosis)"
    }

    // MARK: The trial

    func testLearningAKnownTuneBeforeAndAfter() async throws {
        // SCNet only on a real Apple GPU (a CI runner's virtual one isn't
        // what it is measured on): the clean rows run anywhere.
        let gpu = MTLCreateSystemDefaultDevice()?.name ?? ""
        let scnet = gpu.isEmpty || gpu.contains("Paravirtual") ? nil : KaraokeSCNet()
        var table: [String] = []
        // The seed the stem's gates were tuned on, then two held out.
        for seed in [UInt64(7), 19, 42] {
            table += try await trial(seed: seed, scnet: scnet, full: seed == 7)
        }
        if scnet == nil { table.append("SCNet doesn't run here: no rows under the band") }
        print(table.joined(separator: "\n"))
    }

    /// One made-up song: the plain and the rough singer alone and over the
    /// band (`full`), or the rough one alone and at 0 dB.
    func trial(seed: UInt64, scnet: KaraokeVocalModel?, full: Bool) async throws -> [String] {
        let song = Self.song(seed: seed)
        var table = ["Learning a known tune (song seed \(seed)\(full ? ", the one tuned on" : ", held out"); synthetic singer, \(Int(song.seconds)) s, \(song.words.count) words). Columns: "
            + "frames cover / right / precision | notes cover / right | strip cover / right | "
            + "false frames: synth lead, band alone; note-seconds there | false frames unsung inside lines; note-seconds there | notes / strip bars"]
        let gates: [(String, KaraokeTuneFeed.StemPitch)] = [("strict", .yin(.strict)), ("stem", .yin(.stem)), ("SwiftF0", .swiftF0)]
        let band = Self.band(song)
        let bandLevel = Self.rms(vDSP.add(band.left, band.right)) / 2
        for rough in full ? [false, true] : [true] {
            let lead = Self.voice(song, rough: rough)
            // The chorus doubled; the rough one also with a harmony over it.
            var samples = vDSP.add(lead.samples, vDSP.multiply(0.45, Self.voice(song, detune: 9, delay: 0.018, only: song.chorus,
                                                                                 rough: rough, seed: 23).samples))
            if rough {
                samples = vDSP.add(samples, vDSP.multiply(0.4, Self.voice(song, delay: 0.01, only: song.chorus, rough: true,
                                                                          third: true, seed: 31).samples))
            }
            let voice = Voice(samples: samples, f0: lead.f0, target: lead.target)
            let kind = rough ? "breathy voice, room, harmony" : "plain voice"
            // The voice alone, as if separated perfectly.
            var clean: [String: Result] = [:]
            for (name, gate) in gates {
                let frames = await Self.learn(left: voice.samples, right: voice.samples, stemPitch: gate) { Whole() }
                let r = Self.measure(frames, voice: voice, song: song)
                clean[name] = r
                table.append(Self.row("\(kind) alone, \(name)", r))
            }
            let before = try XCTUnwrap(clean["strict"]), after = try XCTUnwrap(clean["stem"])
            XCTAssertGreaterThan(after.frameCover, before.frameCover, "the stem's gates keep more of a clean voice (\(kind))")
            XCTAssertGreaterThanOrEqual(after.noteRight, before.noteRight, kind)
            XCTAssertGreaterThanOrEqual(after.precision, before.precision - 0.05, "and stay nearly as right where they keep it (\(kind))")
            XCTAssertLessThan(after.falseBand, 0.01, kind)
            // SwiftF0 hears more of a clean voice than YIN, as right.
            let swift = try XCTUnwrap(clean["SwiftF0"])
            XCTAssertGreaterThan(swift.frameRight, after.frameRight, "SwiftF0 keeps more right frames (\(kind))")
            XCTAssertGreaterThanOrEqual(swift.precision, 0.95, kind)
            XCTAssertLessThan(swift.falseBand, 0.01, kind)
            // Under the band, through SCNet.
            guard let scnet else { continue }
            let voicedCount = Double(voice.f0.lazy.filter { $0 != nil }.count)
            let sounding = Float((voicedCount / Double(voice.f0.count)).squareRoot())
            let voiceLevel = Self.rms(voice.samples) / max(1e-6, sounding)
            for db in full ? [0.0, -6.0] : [0.0] {
                let gain = Float(pow(10, db / 20)) * bandLevel / voiceLevel
                let sung = vDSP.multiply(gain, voice.samples)
                let left = vDSP.add(vDSP.add(sung, band.left), band.lead), right = vDSP.add(vDSP.add(sung, band.right), band.lead)
                let replay = Replay(scnet)
                for (name, gate) in gates {
                    replay.next = 0
                    let frames = await Self.learn(left: left, right: right, stemPitch: gate) { replay }
                    table.append(Self.row(String(format: "%@ %+.0f dB over the band, SCNet, %@", kind, db, name),
                                          Self.measure(frames, voice: voice, song: song)))
                }
                if db == 0 {
                    // How well SCNet takes this singer out of the band.
                    let separator = KaraokeSongVoice(model: replay)
                    replay.next = 0
                    var stem: [Float] = []
                    stem += try separator.push(left: left, right: right) { _ in true }.flatMap(\.voice)
                    stem += try separator.flush { _ in true }?.voice ?? []
                    let n = min(stem.count, sung.count)
                    let error = vDSP.subtract(Array(sung.prefix(n)), Array(stem.prefix(n)))
                    let sdr = 20 * log10(Double(Self.rms(Array(sung.prefix(n)))) / max(1e-9, Double(Self.rms(error))))
                    let quiet = song.bandOnly[1]
                    let range = Int(quiet.lowerBound * Self.rate)..<min(n, Int(quiet.upperBound * Self.rate))
                    let mix = vDSP.multiply(0.5, vDSP.add(Array(left[range]), Array(right[range])))
                    let leak = 20 * log10(Double(Self.rms(Array(stem[range]))) / max(1e-9, Double(Self.rms(mix))))
                    table.append(String(format: "    SCNet on this at 0 dB: vocal SDR %.1f dB; in the break (synth lead, no voice) the stem is %.1f dB against the mix",
                                        sdr, leak))
                }
            }
        }
        return table
    }

    // MARK: Real songs

    /// Real songs, when a folder of them is given (`LUNALYR_REAL_CLIPS`, or
    /// `TEST_RUNNER_LUNALYR_REAL_CLIPS` to xcodebuild; nothing is fetched or
    /// played here): SCNet once per clip, then YIN through the stem's gates
    /// and SwiftF0 on the same stem, and SwiftF0 again with the song 20 dB
    /// quieter. No answer is known for a real song, so it prints how much
    /// each way keeps and how far they agree where both hear a pitch. Clips
    /// are named by number only, in the order of their file names.
    func testRealClips() async throws {
        guard let folder = ProcessInfo.processInfo.environment["LUNALYR_REAL_CLIPS"] else { throw XCTSkip("no clips given") }
        let scnet = try XCTUnwrap(KaraokeSCNet())
        let files = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".m4a") }.sorted()
        var table = ["Real clips through SCNet; frames kept of all 10 ms frames; where both ways hear a pitch within 20 ms: "
            + "within 50 cents, an octave off; heard by one way only; SwiftF0 at -20 dB: kept, and the same as at 0 dB; "
            + "seconds of notes; s of CPU per way (SCNet's pieces replayed).",
                     "clip | s | kept YIN / SwiftF0 | both | agree | octave | YIN only / SwiftF0 only | -20 dB kept / same | notes YIN / SwiftF0 | time YIN / SwiftF0"]
        for (index, file) in files.enumerated() {
            let sound = try Self.read(URL(fileURLWithPath: folder).appendingPathComponent(file))
            let replay = Replay(scnet)
            _ = await Self.learn(left: sound.left, right: sound.right, stemPitch: .yin(.stem)) { replay }
            let pieces = replay.next
            replay.next = 0
            let yinStart = ProcessInfo.processInfo.systemUptime
            let yin = await Self.learn(left: sound.left, right: sound.right, stemPitch: .yin(.stem)) { replay }
            replay.next = 0
            let swiftStart = ProcessInfo.processInfo.systemUptime
            let swift = await Self.learn(left: sound.left, right: sound.right, stemPitch: .swiftF0) { replay }
            let swiftEnd = ProcessInfo.processInfo.systemUptime
            XCTAssertEqual(replay.next, pieces)
            replay.next = 0
            let quiet = await Self.learn(left: vDSP.multiply(0.1, sound.left), right: vDSP.multiply(0.1, sound.right),
                                         stemPitch: .swiftF0) { replay }
            XCTAssertEqual(replay.next, pieces, "the same pieces at -20 dB")
            table.append(Self.compare(index + 1, seconds: Double(sound.left.count) / Self.rate, yin: yin, swift: swift, quiet: quiet,
                                      times: (swiftStart - yinStart, swiftEnd - swiftStart)))
        }
        print(table.joined(separator: "\n"))
    }

    static func read(_ url: URL) throws -> (left: [Float], right: [Float]) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let data = try XCTUnwrap(buffer.floatChannelData)
        let count = Int(buffer.frameLength)
        let left = Array(UnsafeBufferPointer(start: data[0], count: count))
        let right = format.channelCount > 1 ? Array(UnsafeBufferPointer(start: data[1], count: count)) : left
        guard format.sampleRate != rate else { return (left, right) }
        return try XCTUnwrap(KaraokeStereoResampler(rate: format.sampleRate)).push(left: left, right: right)
    }

    static func compare(_ clip: Int, seconds: Double, yin: [KaraokeMelody.Frame], swift: [KaraokeMelody.Frame],
                        quiet: [KaraokeMelody.Frame], times: (Double, Double)) -> String {
        let yinSure = yin.filter { $0.confident && $0.midi != nil }, swiftSure = swift.filter { $0.confident && $0.midi != nil }
        func near(_ time: Double, in frames: [KaraokeMelody.Frame]) -> [Double] {
            var low = 0, high = frames.count
            while low < high {
                let middle = (low + high) / 2
                if frames[middle].time < time - 0.02 { low = middle + 1 } else { high = middle }
            }
            var found: [Double] = []
            while low < frames.count, frames[low].time <= time + 0.02 {
                if let midi = frames[low].midi { found.append(midi) }
                low += 1
            }
            return found
        }
        var both = 0, agree = 0, octave = 0, swiftOnly = 0
        for frame in swiftSure {
            guard let midi = frame.midi else { continue }
            let others = near(frame.time, in: yinSure)
            guard !others.isEmpty else { swiftOnly += 1; continue }
            both += 1
            if others.contains(where: { abs($0 - midi) <= 0.5 }) {
                agree += 1
            } else if others.contains(where: { abs(KaraokeMelody.foldedCents(midi, from: $0)) <= 50 }) {
                octave += 1
            }
        }
        let yinOnly = yinSure.filter { near($0.time, in: swiftSure).isEmpty }.count
        var byTime: [Int: KaraokeMelody.Frame] = [:]
        for frame in quiet where frame.confident { byTime[Int((frame.time * 100).rounded())] = frame }
        let same = swiftSure.filter { frame in
            guard let other = byTime[Int((frame.time * 100).rounded())], let a = other.midi, let b = frame.midi else { return false }
            return abs(a - b) <= 0.5
        }.count
        func share(_ count: Int, of total: Int) -> String { total > 0 ? String(format: "%.1f", 100 * Double(count) / Double(total)) : "-" }
        let notes = (KaraokeTune.notes(yin).reduce(0) { $0 + $1.end - $1.start }, KaraokeTune.notes(swift).reduce(0) { $0 + $1.end - $1.start })
        return "\(clip) | \(Int(seconds.rounded())) | \(share(yinSure.count, of: yin.count)) / \(share(swiftSure.count, of: swift.count)) | "
            + "\(share(both, of: swift.count)) | \(share(agree, of: both)) | \(share(octave, of: both)) | "
            + "\(share(yinOnly, of: yin.count)) / \(share(swiftOnly, of: swift.count)) | "
            + "\(share(quiet.filter(\.confident).count, of: quiet.count)) / \(share(same, of: swiftSure.count)) | "
            + String(format: "%.1f / %.1f | %.2f / %.2f", notes.0, notes.1, times.0, times.1)
    }
}
