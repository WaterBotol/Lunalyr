import Foundation

// MARK: - Karaoke scoring, Tier 1: a performance score from the mic alone
//
// Lunalyr has the song's words and their times, never its melody, so this
// scores how the singer performed, not whether they sang the right notes
// (research: work/karaoke-mode-renders/round2/research-scoring.md,
// "Recommended model / Tier 1"). Out of 100:
//   Presence    20  voiced share of the lyric words' time; singing in the
//                   breaks between lines costs nothing
//   Timing      20  onsets against word starts, after the song's own median
//                   offset is taken out (a steady delay costs nothing)
//   Steadiness  15  pitch spread on held words with vibrato removed, and a
//                   bonus for clean 4–8 Hz vibrato
//   Expression  15  loudness contrast between lines, and the pitch range used
//   Pitch       30  each held note against the song's own vocal where a
//                   confident reference covers it (KaraokeMelody, or a tune
//                   known ahead); a note where the melody isn't known is left
//                   out. In a song with no melody known at all, against the
//                   song's chord and key (Key fit: KaraokeHarmony,
//                   KaraokeKeyFit.swift), heard from the Mac's own audio.
//                   With nothing to judge by, it is left out and the other
//                   four are scaled up to 100.
// It can claim: you sang the lines, on time, held notes steadily, used
// dynamics and vibrato, and held the song's notes (where its vocal was
// heard) or notes of its harmony (where only the band was).
//
// Duets: one channel carrying two voices gives a pitch track that jumps
// between them, so Steadiness, vibrato and the pitch range are unreliable
// there; Presence, Timing and loudness still mean something. Nothing here
// tells a duet apart; the UI should say so if the owner sings with someone.

/// One analysed frame on the song's clock: `time` is the song position (s)
/// of the frame's centre, `hz` its smoothed pitch (nil = unvoiced) and `rms`
/// its level (0…1 of full scale).
struct KaraokeFrame: Equatable {
    var time: Double
    var hz: Double?
    var rms: Double
}

/// A singing technique noticed live.
enum KaraokeTechnique: String, Equatable {
    /// A note held steady for `KaraokeScoring.longToneSeconds`.
    case longTone
    /// A regular 4–8 Hz pitch undulation on a held note.
    case vibrato

    var title: String { self == .longTone ? "Long tone" : "Vibrato" }
}

struct KaraokeTechniqueEvent: Equatable {
    var kind: KaraokeTechnique
    /// When it was noticed (song seconds), and when the held note began.
    var time: Double
    var noteStart: Double
    /// For vibrato: its rate (Hz) and extent (± cents).
    var rate: Double?
    var extent: Double?
}

/// What the score shows while the song plays.
struct KaraokeLiveState: Equatable {
    struct Point: Equatable {
        var time: Double
        /// Cents from the singer's own median pitch; nil while unvoiced.
        var cents: Double?
        /// The absolute note, as a fractional MIDI number (69 = A4 = 440 Hz,
        /// `KaraokePitch.midi`); nil while unvoiced. What the note lanes draw.
        var midi: Double? = nil
    }

    var time: Double = 0
    var voiced = false
    /// The newest frame's loudness (RMS, 0…1): the mic's level meter.
    var level: Double = 0
    /// The newest pitch, in cents from the singer's median.
    var cents: Double?
    /// The newest pitch as a fractional MIDI note (nil while unvoiced).
    var midi: Double?
    /// The singer's median pitch so far (Hz), the trail's zero line.
    var reference: Double?
    /// The last `KaraokeScoring.trailSeconds` of pitch (and the start of a
    /// phrase reaching into them), oldest first.
    var trail: [Point] = []
    /// Every technique noticed so far, oldest first.
    var events: [KaraokeTechniqueEvent] = []
}

/// The end-of-song breakdown.
struct KaraokeScore: Equatable {
    struct Item: Equatable {
        var points: Double
        var outOf: Double
        var share: Double { outOf > 0 ? points / outOf : 0 }
        /// Rounded for display.
        var shown: Int { Int(points.rounded()) }
    }

    /// The honest label to show with it.
    static let label = "Performance score (no melody data)"

    var presence: Item
    var timing: Item
    var steadiness: Item
    var expression: Item
    /// Out of `KaraokeScoring.pitchPoints` when judged; 0 of 0 when it was
    /// left out (`pitchDetail.unavailable`), the other four then scaled to 100.
    var pitch = Item(points: 0, outOf: KaraokeScoring.pitchPoints)
    var pitchDetail = Pitch()
    /// The harmony heard (key, chords) and the held notes Key fit judged,
    /// whether or not Pitch used them.
    var keyFitDetail = KeyFit()
    var total: Int { items.reduce(0) { $0 + $1.item.shown } }
    /// The parts that count, in card order: Pitch only when it was judged.
    var items: [(name: String, item: Item)] {
        [("Presence", presence), ("Timing", timing), ("Steadiness", steadiness), ("Expression", expression)]
            + (pitchDetail.available ? [("Pitch", pitch)] : [])
    }
    /// The label to show: "no melody data" unless some of Pitch came from
    /// the song's own vocal.
    var shownLabel: String {
        pitchDetail.available && pitchDetail.melodyShare > 0 ? Self.melodyLabel : Self.label
    }
    static let melodyLabel = "Performance score (melody estimated from the song)"

    /// Pitch's breakdown: why it was left out, or each judged note, what
    /// judged it, and how much came from each source.
    struct Pitch: Equatable {
        enum Source: String, Equatable {
            /// The song's own vocal (`KaraokeMelody`).
            case melody
            /// The song's chord and key (Key fit).
            case keyFit = "key fit"
        }

        struct Note: Equatable {
            var start: Double
            var end: Double
            /// The singer's median pitch (fractional MIDI).
            var midi: Double
            var source: Source
            /// 0…1, the in-tune factor included.
            var score: Double
            /// Melody: the median octave-folded cents from the reference;
            /// Key fit: cents from the nearest semitone.
            var cents: Double
            var inTune: Double
            /// Its weight: seconds compared.
            var seconds: Double
        }

        /// Nil when judged.
        var unavailable: KeyFit.Unavailable?
        var available: Bool { unavailable == nil }
        var notes: [Note] = []
        /// Shares of the judged time scored by the melody and by Key fit.
        var melodyShare = 0.0
        var keyFitShare = 0.0
        /// Whether a reference melody was tracked at all, and the share of
        /// the sung span it covered with confidence.
        var melodyTracked = false
        var referenceCoverage = 0.0
    }

    /// Key fit's breakdown, for a later UI: why it was left out, or each
    /// judged note and what it fitted.
    struct KeyFit: Equatable {
        enum Unavailable: String, Equatable {
            /// System audio wasn't available: never allowed on this Mac,
            /// Scoring started it before macOS was asked, capture failed, or
            /// no source was wired.
            case noSystemAudio
            /// The capture ran but heard (almost) nothing: the music plays on
            /// another device, or the permission was withdrawn.
            case noMusicHeard
            /// Sound, but too little of it had a clear chord (speech, drums),
            /// or no held note met a clear chord.
            case unclearHarmony
            /// Pitch: held notes, but neither the song's vocal nor its chords
            /// were clear under any of them.
            case nothingToJudge

            var reason: String {
                switch self {
                case .noSystemAudio: return "System audio wasn’t available"
                case .noMusicHeard: return "The music wasn’t heard on this Mac"
                case .unclearHarmony: return "The song’s chords weren’t clear enough"
                case .nothingToJudge: return "Neither the song’s vocal nor its chords were clear under the held notes"
                }
            }
        }

        /// One held note, judged.
        struct Note: Equatable {
            var start: Double
            var end: Double
            /// Its median pitch as a fractional MIDI note, on the song's tuning.
            var midi: Double
            var pitchClass: Int
            /// Cents from the nearest semitone (−50…50), and the factor it gave.
            var cents: Double
            var inTune: Double
            /// The mean of 1 (chord tone), 0.7 (scale tone), 0.2 (outside)
            /// over the confident moments under it.
            var fit: Double
            /// Seconds of confident harmony under it (its weight).
            var seconds: Double
            /// The chord heard most under it.
            var chord: KaraokeChord?
        }

        /// Nil when judged.
        var unavailable: Unavailable?
        var available: Bool { unavailable == nil }
        var notes: [Note] = []
        /// Shares of the judged time (0…1) on chord tones, other scale tones
        /// and outside notes, and the time-weighted in-tune factor.
        var chordToneShare = 0.0
        var scaleToneShare = 0.0
        var outsideShare = 0.0
        var inTune = 0.0
        /// The song's key (whole song), its correlation, and its tuning
        /// (cents from A440).
        var key: KaraokeKey?
        var keyConfidence = 0.0
        var tuning = 0.0
        /// Shares of the sung span with sound, and with a clear chord.
        var audibleShare = 0.0
        var harmonyShare = 0.0
    }

    /// What was measured, for a "why" line or a log.
    struct Details: Equatable {
        /// Share of the lyric words' time with voiced singing (0…1).
        var voicedShare: Double = 0
        /// Share of the instrumental gaps with voiced singing (0…1).
        var gapShare: Double = 0
        /// The singer's steady lag behind the lyric times (s, + = late).
        var offset: Double = 0
        /// Share of matched onsets inside the tolerance window.
        var onTimeShare: Double = 0
        var onsetsMatched = 0
        var onsetsExpected = 0
        /// True when every sung line had word timing; false when some were
        /// line-timed and scored on line starts only.
        var wordTimed = true
        /// Median spread of the held notes (cents), and how many were measured.
        var heldSpread: Double = 0
        var heldMeasured = 0
        var heldExpected = 0
        var vibratoNotes = 0
        var longTones = 0
        /// Loudness range across lines (dB) and pitch range (semitones).
        var loudnessRange: Double = 0
        var pitchRange: Double = 0
        var linesSung = 0
    }

    var details = Details()

    static let zero = KaraokeScore(presence: Item(points: 0, outOf: KaraokeScoring.presencePoints),
                                   timing: Item(points: 0, outOf: KaraokeScoring.timingPoints),
                                   steadiness: Item(points: 0, outOf: KaraokeScoring.steadinessPoints),
                                   expression: Item(points: 0, outOf: KaraokeScoring.expressionPoints))

    /// Leaves Pitch out: the other four parts' points and maxima are scaled
    /// by 100 / (100 − Pitch's), so they add up to 100 again.
    mutating func leaveOutPitch(_ reason: KeyFit.Unavailable) {
        let scale = 100 / (100 - KaraokeScoring.pitchPoints)
        for keyPath in [\KaraokeScore.presence, \.timing, \.steadiness, \.expression] {
            self[keyPath: keyPath].points *= scale
            self[keyPath: keyPath].outOf *= scale
        }
        pitch = Item(points: 0, outOf: 0)
        pitchDetail.unavailable = reason
    }
}

/// Every weight and threshold of the score, named. Written up for the
/// Windows port in work/karaoke-mode-renders/round2/build-notes/scoring.md.
enum KaraokeScoring {
    // Weights (sum 100). Without Pitch the other four are scaled by
    // 100/70 (`KaraokeScore.leaveOutPitch`).
    static let presencePoints = 20.0
    static let timingPoints = 20.0
    static let steadinessPoints = 15.0
    static let expressionPoints = 15.0
    static let pitchPoints = 30.0

    // Activity: a frame counts as singing when it is pitched and no more
    // than this far (dB) under the singer's median voiced level (so pitched
    // room bleed between lines doesn't count), and above `activeFloorRMS`.
    static let activeBelowMedianDB = 24.0
    static let activeFloorRMS = 0.003

    // Presence.
    /// Voiced share of word time that earns all the points: consonants,
    /// breaths and word ends are unvoiced even in good singing.
    static let presenceFull = 0.75
    /// Each word's window runs on this long past its end (a sung word's
    /// tail outlasts its lyric time).
    static let presenceTail = 0.15
    /// Gaps: breaks of at least `gapMinimum` between lines, with `gapMargin`
    /// trimmed off each side. How much of them was sung is measured for the
    /// log (`Details.gapShare`) and costs nothing: no melody is known there
    /// (ad-libs, backing lines, a part the lyrics leave out), and the owner
    /// asked, December 2026, that singing where no melody is detected isn't
    /// punished. It used to cost up to 0.3 of the item past a fifth of them.
    static let gapMinimum = 2.0
    static let gapMargin = 0.5

    // Timing.
    /// Tolerance on an onset after the median offset is removed: words,
    /// and line starts of line-timed lyrics (their word times are guesses).
    static let wordTolerance = 0.15
    static let lineTolerance = 0.30
    /// Credit falls from 1 at the tolerance to 0 at twice it.
    /// Search windows: the first pass (finding the offset) and the second
    /// (around each start moved by the offset).
    static let offsetSearch = 0.8
    static let matchSearch = 0.45
    /// The largest steady offset taken out.
    static let maxOffset = 0.8
    /// Matching this share of the expected onsets with full credit earns
    /// all the points: legato singing joins words with no onset to find.
    static let matchExpected = 0.6
    /// Onset detection: voicing after at least `onsetGap` of silence; a level
    /// rise of `onsetRiseDB` within `onsetRiseWindow`; or a pitch step of
    /// `onsetStepCents` that holds for `onsetHold`. Onsets at least
    /// `onsetSpacing` apart.
    static let onsetGap = 0.03
    static let onsetRiseDB = 6.0
    static let onsetRiseWindow = 0.08
    static let onsetStepCents = 80.0
    static let onsetHold = 0.04
    static let onsetSpacing = 0.12

    // Steadiness.
    /// A word at least this long is a held note; with fewer than
    /// `minimumHeldWords` of them (or line-timed lyrics) the singer's own
    /// held runs of this length inside the lines are measured instead.
    static let heldWord = 0.6
    static let minimumHeldWords = 3
    /// The note's first `heldOnsetSkip` is left out (the scoop into it).
    static let heldOnsetSkip = 0.08
    /// A held note is measured when at least this share of it is voiced.
    static let heldVoicedShare = 0.6
    /// A pitch step this large (cents, frame to frame) ends a held run.
    static let runBreakCents = 80.0
    /// Spread is the RMS of per-window standard deviations over windows of
    /// `spreadWindow`, `spreadHop` apart, after vibrato is removed by a moving
    /// average one vibrato period long (`jitterSmoothing` when there is none).
    static let spreadWindow = 0.4
    static let spreadHop = 0.1
    static let jitterSmoothing = 0.05
    /// Spread (cents) at or under `steadyGood` earns full credit, at or over
    /// `steadyBad` none, linear between.
    static let steadyGood = 8.0
    static let steadyBad = 45.0
    /// Measuring this share of the expected held notes gives full coverage.
    static let heldCoverage = 0.5
    /// Clean vibrato on `vibratoShareFull` of the measured notes adds
    /// `vibratoBonus` of the item (capped at the item's points).
    static let vibratoBonus = 0.12
    static let vibratoShareFull = 0.25

    // Vibrato (research [19][20]: about 5–7 Hz in classical singing, pop
    // narrower; a wider band is used).
    static let vibratoLowHz = 4.0
    static let vibratoHighHz = 8.0
    /// Extent, as ± cents of the undulation.
    static let vibratoMinExtent = 15.0
    static let vibratoMaxExtent = 150.0
    /// The undulation's autocorrelation at its period, and at the half
    /// period (which a regular wave swings negative for).
    static let vibratoMinStrength = 0.45
    static let vibratoMaxTrough = -0.2
    /// The window it is looked for in, and the high-pass taken first (a
    /// centred moving average this long is subtracted).
    static let vibratoWindow = 0.8
    static let vibratoHighPass = 0.25

    // Live events.
    /// A long tone: voiced this long, its last `longToneSeconds` spreading no
    /// more than `longToneSpread` cents once vibrato is removed.
    static let longToneSeconds = 1.0
    static let longToneSpread = 25.0
    /// Gaps of up to this long don't break a held note's voicing.
    static let voicingBridge = 0.03
    /// How much pitch the live trail keeps.
    static let trailSeconds = 4.0
    /// The trail is cut only where the voice paused, up to this much (s)
    /// further back: the strip finds its held notes from a phrase's first
    /// point on, so a phrase cut in the middle would split anew, and its
    /// notes jump, as each point left.
    static let trailPhrase = 8.0

    // Expression.
    /// A line's loudness is the median dB of its active frames, if at least
    /// `lineVoicedShare` of it is voiced. The spread is the 90th minus 10th
    /// percentile over lines; `dynamicsFull` dB earns all of its part.
    static let lineVoicedShare = 0.3
    static let dynamicsFull = 6.0
    /// The pitch range used: 95th minus 5th percentile of active pitch,
    /// from `rangeNone` semitones (nothing) to `rangeFull` (all).
    static let rangeNone = 3.0
    static let rangeFull = 12.0
    /// Shares of the item: dynamics and range.
    static let dynamicsWeight = 0.6
    static let rangeWeight = 0.4
    /// At least this many measured lines; under `lineCoverage` of the sung
    /// lines measured the item scales down.
    static let minimumLines = 3
    static let lineCoverage = 0.5

    // Key fit (KaraokeKeyFit.swift; the harmony's own constants are in
    // `KaraokeHarmony`).
    /// What a held note earns at each confident moment: a tone of the chord,
    /// another tone of the key's scale, or neither.
    static let keyFitChordTone = 1.0
    static let keyFitScaleTone = 0.7
    static let keyFitOutside = 0.2
    /// The in-tune factor: 1 within ±`keyFitInTuneCents` of the nearest
    /// semitone (on the song's tuning), falling linearly to
    /// `keyFitOutOfTuneFactor` at ±`keyFitOutOfTuneCents`.
    static let keyFitInTuneCents = 25.0
    static let keyFitOutOfTuneCents = 50.0
    static let keyFitOutOfTuneFactor = 0.5
    /// Moments whose chord confidence is under this, or with no chord, are
    /// skipped.
    static let keyFitMinimumConfidence = 0.5
    /// Fewer judged notes than this scale the item down (n / this).
    static let keyFitMinimumNotes = 3
    /// Key fit is left out when less than `keyFitAudibleShare` of the sung
    /// span had sound (`noMusicHeard`), or less than `keyFitHarmonyShare`
    /// had a confident chord (`unclearHarmony`).
    static let keyFitAudibleShare = 0.25
    static let keyFitHarmonyShare = 0.2

    // Pitch against the reference melody (KaraokeMelody; its gate's own
    // constants are there).
    /// A mic frame is compared with the confident reference frames within
    /// ±`melodySlack` s of it (after the singer's steady offset is taken
    /// out), taking the closest in pitch.
    static let melodySlack = 0.15
    /// Credit for the octave-folded difference: 1 within ±`melodyFullCents`,
    /// falling linearly to 0 at ±`melodyZeroCents`.
    static let melodyFullCents = 50.0
    static let melodyZeroCents = 300.0
    /// A held note is scored on the melody when at least this share of its
    /// frames met a confident reference; otherwise on Key fit.
    static let melodyCoverage = 0.5
    /// Fewer judged notes than this scale Pitch down (n / this).
    static let pitchMinimumNotes = 3
}

// MARK: - The song, as the score sees it

/// The song's sung lines and their words, with estimated word times for
/// line-timed lyrics (`LyricsFetcher.distributeWords`, as the lyric layer
/// draws them; ends from `KaraokeSchedule.sungEnd`).
struct KaraokeScoringSong: Equatable {
    struct Word: Equatable {
        var start: Double
        var end: Double
        var line: Int
    }

    struct Line: Equatable {
        var start: Double
        var end: Double
        var wordTimed: Bool
        var words: Range<Int>
    }

    var lines: [Line] = []
    var words: [Word] = []

    init(lines source: [LyricsFetcher.Line]) {
        for index in KaraokeSchedule.sung(source) {
            let line = source[index]
            let end = KaraokeSchedule.sungEnd(line)
            var words = line.words.filter { $0.end > $0.start || line.wordTimed }
            if words.isEmpty { words = LyricsFetcher.distributeWords(in: line.text, from: line.start, to: end) }
            let first = self.words.count
            for word in words {
                self.words.append(Word(start: word.start, end: max(word.end, word.start + 0.05), line: lines.count))
            }
            lines.append(Line(start: line.start, end: end, wordTimed: line.wordTimed, words: first..<self.words.count))
        }
    }

    /// Breaks between lines long enough to be instrumental, trimmed.
    func gaps(offset: Double) -> [ClosedRange<Double>] {
        var gaps: [ClosedRange<Double>] = []
        for index in lines.indices.dropLast() {
            let from = lines[index].end + KaraokeScoring.presenceTail
            let to = lines[index + 1].start
            guard to - from >= KaraokeScoring.gapMinimum else { continue }
            gaps.append((from + offset + KaraokeScoring.gapMargin)...(to + offset - KaraokeScoring.gapMargin))
        }
        return gaps
    }
}

// MARK: - The scorer

/// Fed analysed frames in time order (`add`); gives the live state as it
/// goes and the breakdown at any point (`score()`, normally at the end).
/// Deterministic. Not thread-safe: feed it from one queue.
final class KaraokeScorer {
    let song: KaraokeScoringSong
    private(set) var frames: [KaraokeFrame] = []
    /// Frames from after a step back not reached again yet, in song order.
    private var unsung: [KaraokeFrame] = []
    /// A gap in song time longer than this (s) is a skip ahead.
    private static let skipAhead = 0.3
    private(set) var live = KaraokeLiveState()

    // The running median pitch: a histogram of 10-cent bins above `binBase`.
    private static let binBase = 40.0
    private static let binCents = 10.0
    private static let binCount = 840
    private var bins = [Int](repeating: 0, count: KaraokeScorer.binCount)
    private var binTotal = 0

    // The held note being sung (live).
    private var runStart: Double?
    private var runLastVoiced = -Double.infinity
    private var runEvents: Set<KaraokeTechnique> = []
    private var framesSinceVibratoCheck = 0

    init(lines: [LyricsFetcher.Line]) {
        song = KaraokeScoringSong(lines: lines)
    }

    func reset() {
        frames.removeAll()
        unsung.removeAll()
        live = KaraokeLiveState()
        bins = [Int](repeating: 0, count: Self.binCount)
        binTotal = 0
        runStart = nil
        runLastVoiced = -.infinity
        runEvents = []
        framesSinceVibratoCheck = 0
    }

    // MARK: Live

    func add(_ frame: KaraokeFrame) {
        stepped(to: frame.time)
        var frame = frame
        if let hz = frame.hz, !(hz.isFinite && hz > 0) { frame.hz = nil }
        if !frame.rms.isFinite || frame.rms < 0 { frame.rms = 0 }
        frames.append(frame)

        if let hz = frame.hz, frame.rms >= KaraokeScoring.activeFloorRMS {
            let bin = Int((KaraokePitch.cents(hz, from: Self.binBase) / Self.binCents).rounded(.down))
            if bin >= 0 && bin < Self.binCount { bins[bin] += 1; binTotal += 1 }
        }
        let reference = medianHz()
        let voiced = frame.hz != nil && frame.rms >= KaraokeScoring.activeFloorRMS
        let cents = voiced ? reference.flatMap { ref in frame.hz.map { KaraokePitch.cents($0, from: ref) } } : nil
        live.time = frame.time
        live.voiced = voiced
        live.level = frame.rms
        let midi = voiced ? frame.hz.map(KaraokePitch.midi) : nil
        live.cents = cents
        live.midi = midi
        live.reference = reference
        live.trail.append(.init(time: frame.time, cents: cents, midi: midi))
        let cutoff = frame.time - KaraokeScoring.trailSeconds
        if var keep = live.trail.firstIndex(where: { $0.time >= cutoff }), keep > 0 {
            while keep > 0, live.trail[keep - 1].midi != nil, live.trail[keep - 1].time >= cutoff - KaraokeScoring.trailPhrase {
                keep -= 1
            }
            live.trail.removeFirst(keep)
        }
        noticeTechniques(frame, voiced: voiced)
    }

    /// Keeps `frames` and the trail in song order. After a step back the
    /// part sung again takes the place of what was sung there before, frame
    /// by frame as it comes; what was sung after it, and is not sung again,
    /// still counts (`unsung`).
    private func stepped(to time: Double) {
        if let last = frames.last?.time {
            if time <= last {
                let keep = frames.lastIndex { $0.time < time }.map { $0 + 1 } ?? 0
                unsung = Array(frames[keep...]) + unsung
                frames.removeSubrange(keep...)
                live.trail.removeAll { $0.time >= time }
                live.events.removeAll { $0.time >= time }
                runStart = nil
                runLastVoiced = -.infinity
            } else if time - last > Self.skipAhead {
                // Skipped ahead over a part sung before: that part stands.
                let passed = unsung.firstIndex { $0.time >= time } ?? unsung.count
                frames += unsung[..<passed]
                unsung.removeFirst(passed)
                live.trail.append(.init(time: last + KaraokePitch.hopSeconds, cents: nil, midi: nil))
                runStart = nil
            }
        }
        let sung = unsung.firstIndex { $0.time > time } ?? unsung.count
        if sung > 0 { unsung.removeFirst(sung) }
    }

    private func medianHz() -> Double? {
        guard binTotal > 0 else { return nil }
        let half = (binTotal + 1) / 2
        var seen = 0
        for (index, count) in bins.enumerated() {
            seen += count
            if seen >= half {
                return Self.binBase * pow(2, (Double(index) + 0.5) * Self.binCents / 1200)
            }
        }
        return nil
    }

    private func noticeTechniques(_ frame: KaraokeFrame, voiced: Bool) {
        if voiced {
            if runStart == nil || frame.time - runLastVoiced > KaraokeScoring.voicingBridge + 0.011 {
                runStart = frame.time
                runEvents = []
                framesSinceVibratoCheck = 0
            } else if let previous = lastVoicedHz(before: frames.count - 1), let hz = frame.hz,
                      abs(KaraokePitch.cents(hz, from: previous)) > KaraokeScoring.runBreakCents {
                // A new note.
                runStart = frame.time
                runEvents = []
                framesSinceVibratoCheck = 0
            }
            runLastVoiced = frame.time
        } else if frame.time - runLastVoiced > KaraokeScoring.voicingBridge + 0.011 {
            runStart = nil
        }
        guard voiced, let start = runStart else { return }
        let held = frame.time - start
        framesSinceVibratoCheck += 1

        if !runEvents.contains(.vibrato), held >= KaraokeScoring.vibratoWindow, framesSinceVibratoCheck >= 5 {
            framesSinceVibratoCheck = 0
            let window = recentCents(seconds: KaraokeScoring.vibratoWindow)
            if let found = Self.vibrato(window.cents, fps: window.fps) {
                runEvents.insert(.vibrato)
                live.events.append(KaraokeTechniqueEvent(kind: .vibrato, time: frame.time, noteStart: start,
                                                         rate: found.rate, extent: found.extent))
            }
        }
        if !runEvents.contains(.longTone), held >= KaraokeScoring.longToneSeconds {
            let window = recentCents(seconds: KaraokeScoring.longToneSeconds)
            let rate = Self.vibrato(window.cents, fps: window.fps)?.rate
            if Self.spread(window.cents, fps: window.fps, vibratoRate: rate) <= KaraokeScoring.longToneSpread {
                runEvents.insert(.longTone)
                live.events.append(KaraokeTechniqueEvent(kind: .longTone, time: frame.time, noteStart: start))
            }
        }
    }

    private func lastVoicedHz(before index: Int) -> Double? {
        var i = index - 1
        while i >= 0 && i >= index - 4 {
            if let hz = frames[i].hz { return hz }
            i -= 1
        }
        return nil
    }

    /// The last `seconds` of voiced pitch, in cents from its first frame,
    /// and the frame rate.
    private func recentCents(seconds: Double) -> (cents: [Double], fps: Double) {
        guard let last = frames.last else { return ([], 100) }
        var hz: [Double] = []
        var i = frames.count - 1
        while i >= 0 && frames[i].time >= last.time - seconds {
            if let value = frames[i].hz { hz.append(value) }
            i -= 1
        }
        hz.reverse()
        let fps = 1 / KaraokePitch.hopSeconds
        guard let first = hz.first else { return ([], fps) }
        return (hz.map { KaraokePitch.cents($0, from: first) }, fps)
    }

    // MARK: The breakdown

    /// The breakdown. `harmony` and `reference` are the song's harmony and
    /// vocal melody from the Mac's own audio (`KaraokeHarmonyFeed`); with
    /// neither, Pitch is left out (`noSystemAudio`) and the other four are
    /// scaled up to 100.
    func score(harmony: KaraokeHarmony.Track? = nil, reference: KaraokeMelody.Reference? = nil) -> KaraokeScore {
        var notes: [HeldNote] = []
        var offset = 0.0
        var result = measure(notes: &notes, offset: &offset)
        let span = song.lines.first.flatMap { first in
            song.lines.last.map { (first.start + offset)...($0.end + offset + KaraokeScoring.presenceTail) }
        }
        let pitch = Self.pitch(notes: notes, harmony: harmony, reference: reference, span: span, offset: offset)
        result.keyFitDetail = pitch.keyFit
        result.pitchDetail = pitch.detail
        if let reason = pitch.detail.unavailable {
            result.leaveOutPitch(reason)
        } else {
            result.pitch.points = KaraokeScoring.pitchPoints * pitch.share
            if !result.pitch.points.isFinite { result.pitch.points = 0 }
        }
        return result
    }

    /// The four mic-only parts, at their own weights; `notes` gets the held
    /// notes Steadiness measured, `offset` the singer's steady offset.
    private func measure(notes heldNotes: inout [HeldNote], offset: inout Double) -> KaraokeScore {
        var result = KaraokeScore.zero
        let frames = (self.frames + unsung).sorted { $0.time < $1.time }
        guard frames.count >= 2, !song.words.isEmpty else { return result }
        let hop = Self.median(zip(frames.dropFirst(), frames).map { $0.time - $1.time }.filter { $0 > 0 }) ?? KaraokePitch.hopSeconds
        let active = Self.activity(frames)
        guard active.contains(true) else { return result }

        // Timing first: its offset moves every other window.
        let timing = Self.timing(song: song, frames: frames, active: active)
        result.details.offset = timing.offset
        result.details.onTimeShare = timing.onTimeShare
        result.details.onsetsMatched = timing.matched
        result.details.onsetsExpected = timing.expected
        result.details.wordTimed = song.lines.allSatisfy(\.wordTimed)
        result.timing.points = KaraokeScoring.timingPoints * timing.share
        offset = timing.offset

        // Presence.
        let windows = song.words.map { ($0.start + timing.offset)...($0.end + timing.offset + KaraokeScoring.presenceTail) }
        let merged = Self.merge(windows)
        let wordTime = merged.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        let voicedTime = Self.activeTime(in: merged, frames: frames, active: active, hop: hop)
        let voicedShare = wordTime > 0 ? min(1, voicedTime / wordTime) : 0
        let gaps = song.gaps(offset: timing.offset).filter { $0.upperBound > $0.lowerBound }
        let gapTime = gaps.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        let gapShare = gapTime > 0 ? min(1, Self.activeTime(in: gaps, frames: frames, active: active, hop: hop) / gapTime) : 0
        let presence = min(1, voicedShare / KaraokeScoring.presenceFull)
        result.presence.points = KaraokeScoring.presencePoints * Self.clamp(presence)
        result.details.voicedShare = voicedShare
        result.details.gapShare = gapShare

        // Steadiness.
        let held = Self.heldNotes(song: song, frames: frames, active: active, offset: timing.offset)
        heldNotes = held.notes
        let steady = Self.steadiness(held)
        result.steadiness.points = KaraokeScoring.steadinessPoints * steady.share
        result.details.heldSpread = steady.spread
        result.details.heldMeasured = steady.measured
        result.details.heldExpected = steady.expected
        result.details.vibratoNotes = steady.vibrato
        result.details.longTones = live.events.filter { $0.kind == .longTone }.count

        // Expression.
        let expression = Self.expression(song: song, frames: frames, active: active, offset: timing.offset, hop: hop)
        result.expression.points = KaraokeScoring.expressionPoints * expression.share
        result.details.loudnessRange = expression.loudness
        result.details.pitchRange = expression.range
        result.details.linesSung = expression.lines

        for keyPath in [\KaraokeScore.presence, \.timing, \.steadiness, \.expression] where !result[keyPath: keyPath].points.isFinite {
            result[keyPath: keyPath].points = 0
        }
        return result
    }

    /// Which frames are singing (`KaraokeScoring.activeBelowMedianDB`).
    static func activity(_ frames: [KaraokeFrame]) -> [Bool] {
        let voicedLevels = frames.compactMap { $0.hz != nil && $0.rms >= KaraokeScoring.activeFloorRMS ? $0.rms : nil }
        guard let median = median(voicedLevels) else { return frames.map { _ in false } }
        let floor = max(KaraokeScoring.activeFloorRMS, median * pow(10, -KaraokeScoring.activeBelowMedianDB / 20))
        return frames.map { $0.hz != nil && $0.rms >= floor }
    }

    // MARK: Timing

    struct TimingResult {
        var share = 0.0
        var offset = 0.0
        var onTimeShare = 0.0
        var matched = 0
        var expected = 0
    }

    /// The song's expected onsets: every word's start in a word-timed line,
    /// the first word's in a line-timed one; with each one's tolerance.
    static func expectedOnsets(_ song: KaraokeScoringSong) -> [(time: Double, tolerance: Double)] {
        var targets: [(time: Double, tolerance: Double)] = []
        for line in song.lines where !line.words.isEmpty {
            if line.wordTimed {
                var previous = -Double.infinity
                for word in song.words[line.words] where word.start - previous >= KaraokeScoring.onsetSpacing {
                    targets.append((word.start, KaraokeScoring.wordTolerance))
                    previous = word.start
                }
            } else {
                targets.append((song.words[line.words.lowerBound].start, KaraokeScoring.lineTolerance))
            }
        }
        return targets
    }

    /// Vocal onsets (`KaraokeScoring.onset…`), in time order.
    static func onsets(_ frames: [KaraokeFrame], active: [Bool]) -> [Double] {
        var onsets: [Double] = []
        var lastActive = -Double.infinity
        func add(_ time: Double) {
            if let last = onsets.last, time - last < KaraokeScoring.onsetSpacing { return }
            onsets.append(time)
        }
        for index in frames.indices {
            let frame = frames[index]
            guard active[index] else { continue }
            defer { lastActive = frame.time }
            // Voicing after silence.
            if frame.time - lastActive >= KaraokeScoring.onsetGap + 0.005 { add(frame.time); continue }
            // A level rise.
            let level = decibels(frame.rms)
            var lowest = level
            var back = index - 1
            while back >= 0 && frames[back].time >= frame.time - KaraokeScoring.onsetRiseWindow {
                lowest = min(lowest, decibels(frames[back].rms))
                back -= 1
            }
            if level - lowest >= KaraokeScoring.onsetRiseDB {
                // At the start of the rise: the first frame 3 dB over the low.
                var rise = index
                while rise - 1 > back && decibels(frames[rise - 1].rms) - lowest >= KaraokeScoring.onsetRiseDB / 2 { rise -= 1 }
                add(frames[rise].time)
                continue
            }
            // A held pitch step (legato into a new note).
            if let hz = frame.hz, index >= 1, active[index - 1], let before = frames[index - 1].hz,
               abs(KaraokePitch.cents(hz, from: before)) >= KaraokeScoring.onsetStepCents {
                var holds = true
                var ahead = index + 1
                while ahead < frames.count && frames[ahead].time <= frame.time + KaraokeScoring.onsetHold {
                    if !active[ahead] || frames[ahead].hz.map({ abs(KaraokePitch.cents($0, from: hz)) > KaraokeScoring.onsetStepCents / 2 }) ?? true {
                        holds = false
                        break
                    }
                    ahead += 1
                }
                if holds { add(frame.time) }
            }
        }
        return onsets
    }

    static func timing(song: KaraokeScoringSong, frames: [KaraokeFrame], active: [Bool]) -> TimingResult {
        var result = TimingResult()
        let targets = expectedOnsets(song)
        result.expected = targets.count
        let onsets = Self.onsets(frames, active: active)
        guard !targets.isEmpty, !onsets.isEmpty else { return result }

        func nearest(to time: Double, within: Double, excluding used: [Bool]) -> Int? {
            // Binary search for the first onset at or after time − within.
            var low = 0, high = onsets.count
            while low < high {
                let mid = (low + high) / 2
                if onsets[mid] < time - within { low = mid + 1 } else { high = mid }
            }
            var best: Int?
            var index = low
            while index < onsets.count && onsets[index] <= time + within {
                if !used[index], best == nil || abs(onsets[index] - time) < abs(onsets[best!] - time) { best = index }
                index += 1
            }
            return best
        }

        // Pass 1: the steady offset, the median of the nearest onsets' errors.
        let none = [Bool](repeating: false, count: onsets.count)
        let errors = targets.compactMap { target in
            nearest(to: target.time, within: KaraokeScoring.offsetSearch, excluding: none).map { onsets[$0] - target.time }
        }
        let offset = max(-KaraokeScoring.maxOffset, min(KaraokeScoring.maxOffset, median(errors) ?? 0))
        result.offset = offset

        // Pass 2: each start moved by the offset, matched once each.
        var used = none
        var credit = 0.0
        var onTime = 0
        for target in targets {
            guard let match = nearest(to: target.time + offset, within: KaraokeScoring.matchSearch, excluding: used) else { continue }
            used[match] = true
            result.matched += 1
            let error = abs(onsets[match] - (target.time + offset))
            if error <= target.tolerance { onTime += 1; credit += 1 }
            else { credit += max(0, 1 - (error - target.tolerance) / target.tolerance) }
        }
        result.onTimeShare = result.matched > 0 ? Double(onTime) / Double(result.matched) : 0
        let needed = max(Double(result.matched), Double(targets.count) * KaraokeScoring.matchExpected)
        result.share = clamp(credit / max(needed, 1))
        return result
    }

    // MARK: Steadiness

    struct SteadinessResult {
        var share = 0.0
        var spread = 0.0
        var measured = 0
        var expected = 0
        var vibrato = 0
    }

    /// A held note: its voiced frames' song times and pitches (Hz), its
    /// scoop already left out.
    struct HeldNote: Equatable {
        var times: [Double]
        var hz: [Double]
    }

    /// The held notes Steadiness and Key fit measure: long words of
    /// word-timed lines, or (line-timed lyrics, or too few long words) the
    /// singer's own held runs inside the lines; and how many were expected.
    static func heldNotes(song: KaraokeScoringSong, frames: [KaraokeFrame], active: [Bool],
                          offset: Double) -> (notes: [HeldNote], expected: Int) {
        let fps = 1 / KaraokePitch.hopSeconds
        var notes: [HeldNote] = []
        var expected = 0
        let heldWords = song.words.filter { song.lines[$0.line].wordTimed && $0.end - $0.start >= KaraokeScoring.heldWord }
        let useWords = heldWords.count >= KaraokeScoring.minimumHeldWords
        if useWords {
            expected = heldWords.count
            for word in heldWords {
                let from = word.start + offset + KaraokeScoring.heldOnsetSkip, to = word.end + offset
                let slice = framesIn(from...to, frames)
                guard !slice.isEmpty else { continue }
                let voiced = slice.filter { active[$0] && frames[$0].hz != nil }
                let span = max(to - from, KaraokePitch.hopSeconds)
                guard Double(voiced.count) * KaraokePitch.hopSeconds >= KaraokeScoring.heldVoicedShare * span,
                      !voiced.isEmpty else { continue }
                notes.append(HeldNote(times: voiced.map { frames[$0].time }, hz: voiced.compactMap { frames[$0].hz }))
            }
        } else {
            // Line-timed lyrics, or too few long words: the singer's own held
            // runs inside the lines. Expected: one per line.
            expected = song.lines.count
            for line in song.lines {
                let slice = framesIn((line.start + offset)...(line.end + offset + KaraokeScoring.presenceTail), frames)
                var run = HeldNote(times: [], hz: [])
                var lastTime = -Double.infinity
                func close() {
                    if Double(run.hz.count) * KaraokePitch.hopSeconds >= KaraokeScoring.heldWord - KaraokeScoring.heldOnsetSkip,
                       !run.hz.isEmpty {
                        notes.append(run)
                    }
                    run = HeldNote(times: [], hz: [])
                }
                for index in slice {
                    guard active[index], let hz = frames[index].hz else { continue }
                    let breaks = frames[index].time - lastTime > KaraokeScoring.voicingBridge + 0.011
                        || run.hz.last.map { abs(KaraokePitch.cents(hz, from: $0)) > KaraokeScoring.runBreakCents } ?? false
                    if breaks { close() }
                    run.times.append(frames[index].time)
                    run.hz.append(hz)
                    lastTime = frames[index].time
                }
                close()
            }
            // Skip each run's scoop, as for words.
            let skip = Int((KaraokeScoring.heldOnsetSkip * fps).rounded())
            notes = notes.map { note in
                let drop = min(skip, note.hz.count / 4)
                return HeldNote(times: Array(note.times.dropFirst(drop)), hz: Array(note.hz.dropFirst(drop)))
            }
        }
        return (notes, expected)
    }

    static func steadiness(song: KaraokeScoringSong, frames: [KaraokeFrame], active: [Bool],
                           offset: Double) -> SteadinessResult {
        steadiness(heldNotes(song: song, frames: frames, active: active, offset: offset))
    }

    /// Steadiness of the held notes (cents from each note's first frame).
    static func steadiness(_ held: (notes: [HeldNote], expected: Int)) -> SteadinessResult {
        var result = SteadinessResult()
        let fps = 1 / KaraokePitch.hopSeconds
        let expected = held.expected
        let notes: [[Double]] = held.notes.compactMap { note in
            note.hz.first.map { first in note.hz.map { KaraokePitch.cents($0, from: first) } }
        }
        result.expected = expected
        guard !notes.isEmpty else { return result }

        var qualities: [Double] = []
        var spreads: [Double] = []
        for cents in notes {
            let found = vibrato(cents, fps: fps)
            if found != nil { result.vibrato += 1 }
            let s = spread(cents, fps: fps, vibratoRate: found?.rate)
            spreads.append(s)
            qualities.append(clamp((KaraokeScoring.steadyBad - s) / (KaraokeScoring.steadyBad - KaraokeScoring.steadyGood)))
        }
        result.measured = notes.count
        result.spread = median(spreads) ?? 0
        let mean = qualities.reduce(0, +) / Double(qualities.count)
        let coverage = min(1, Double(notes.count) / max(1, Double(expected) * KaraokeScoring.heldCoverage))
        let vibratoShare = min(1, Double(result.vibrato) / max(1, Double(notes.count) * KaraokeScoring.vibratoShareFull))
        result.share = clamp((mean + KaraokeScoring.vibratoBonus * vibratoShare) * coverage)
        return result
    }

    /// How unsteady a held note is (cents): vibrato removed with a moving
    /// average one period long (or `jitterSmoothing`), then the RMS of the
    /// standard deviations over `spreadWindow` windows.
    static func spread(_ cents: [Double], fps: Double, vibratoRate: Double? = nil) -> Double {
        guard cents.count >= 3 else { return 0 }
        let smoothing = vibratoRate.map { 1 / $0 } ?? KaraokeScoring.jitterSmoothing
        let carrier = movingAverage(cents, length: max(1, Int((smoothing * fps).rounded())))
        let window = max(3, Int((KaraokeScoring.spreadWindow * fps).rounded()))
        let hop = max(1, Int((KaraokeScoring.spreadHop * fps).rounded()))
        guard carrier.count > window else { return standardDeviation(carrier) }
        var variances: [Double] = []
        var start = 0
        while start + window <= carrier.count {
            let sd = standardDeviation(Array(carrier[start..<(start + window)]))
            variances.append(sd * sd)
            start += hop
        }
        return sqrt(variances.reduce(0, +) / Double(variances.count))
    }

    /// A regular 4–8 Hz undulation in `cents` (a pitch track at `fps`):
    /// its rate (Hz) and extent (± cents), or nil.
    static func vibrato(_ cents: [Double], fps: Double) -> (rate: Double, extent: Double)? {
        let lagMin = Int((fps / KaraokeScoring.vibratoHighHz).rounded(.down))
        let lagMax = Int((fps / KaraokeScoring.vibratoLowHz).rounded(.up))
        guard lagMin >= 2, cents.count >= lagMax * 3 else { return nil }
        // High-pass: take off a centred moving average, which drift and slow
        // wobble mostly live in.
        let trend = movingAverage(cents, length: max(3, Int((KaraokeScoring.vibratoHighPass * fps).rounded())))
        let wave = zip(cents, trend).map { $0 - $1 }
        let n = wave.count
        let energy = wave.reduce(0) { $0 + $1 * $1 }
        guard energy > 0 else { return nil }
        // Normalised autocorrelation, corrected for the shrinking overlap.
        func r(_ lag: Int) -> Double {
            var sum = 0.0
            for index in 0..<(n - lag) { sum += wave[index] * wave[index + lag] }
            return (sum / Double(n - lag)) / (energy / Double(n))
        }
        let correlations = (0...lagMax + 1).map { $0 < n ? r($0) : 0 }
        var best: Int?
        for lag in lagMin...lagMax where lag >= 1 && lag + 1 < correlations.count {
            let value = correlations[lag]
            guard value >= correlations[lag - 1], value >= correlations[lag + 1] else { continue }
            if best == nil || value > correlations[best!] { best = lag }
        }
        guard let lag = best, correlations[lag] >= KaraokeScoring.vibratoMinStrength else { return nil }
        let trough = correlations[1..<lag].min() ?? 0
        guard trough <= KaraokeScoring.vibratoMaxTrough else { return nil }
        var period = Double(lag)
        let a = correlations[lag - 1], b = correlations[lag], c = correlations[lag + 1]
        let curve = a - 2 * b + c
        if curve < -1e-12 { period += max(-0.5, min(0.5, 0.5 * (a - c) / curve)) }
        let rate = fps / period
        let extent = sqrt(2 * energy / Double(n))
        guard rate >= KaraokeScoring.vibratoLowHz * 0.95, rate <= KaraokeScoring.vibratoHighHz * 1.05,
              extent >= KaraokeScoring.vibratoMinExtent, extent <= KaraokeScoring.vibratoMaxExtent else { return nil }
        return (rate, extent)
    }

    // MARK: Expression

    static func expression(song: KaraokeScoringSong, frames: [KaraokeFrame], active: [Bool], offset: Double,
                           hop: Double) -> (share: Double, loudness: Double, range: Double, lines: Int) {
        var levels: [Double] = []
        var pitches: [Double] = []
        for line in song.lines {
            let from = line.start + offset, to = line.end + offset + KaraokeScoring.presenceTail
            let slice = framesIn(from...to, frames).filter { active[$0] }
            pitches += slice.compactMap { frames[$0].hz }
            guard Double(slice.count) * hop >= KaraokeScoring.lineVoicedShare * max(to - from, hop),
                  let level = median(slice.map { decibels(frames[$0].rms) }) else { continue }
            levels.append(level)
        }
        guard levels.count >= KaraokeScoring.minimumLines, let reference = pitches.first else {
            return (0, 0, 0, levels.count)
        }
        let loudness = percentile(levels, 0.9) - percentile(levels, 0.1)
        let cents = pitches.map { KaraokePitch.cents($0, from: reference) }
        let range = (percentile(cents, 0.95) - percentile(cents, 0.05)) / 100
        let dynamics = clamp(loudness / KaraokeScoring.dynamicsFull)
        let used = clamp((range - KaraokeScoring.rangeNone) / (KaraokeScoring.rangeFull - KaraokeScoring.rangeNone))
        let coverage = min(1, Double(levels.count) / max(1, Double(song.lines.count) * KaraokeScoring.lineCoverage))
        let share = clamp((KaraokeScoring.dynamicsWeight * dynamics + KaraokeScoring.rangeWeight * used) * coverage)
        return (share, loudness, range, levels.count)
    }

    // MARK: Helpers

    static func clamp(_ value: Double) -> Double { value.isFinite ? max(0, min(1, value)) : 0 }

    static func decibels(_ rms: Double) -> Double { 20 * log10(max(rms, 1e-6)) }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return KaraokePitchSmoother.median(values)
    }

    /// Linear-interpolated percentile `p` (0…1).
    static func percentile(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        guard let first = sorted.first else { return 0 }
        guard sorted.count > 1 else { return first }
        let position = p * Double(sorted.count - 1)
        let low = Int(position.rounded(.down)), high = min(low + 1, sorted.count - 1)
        return sorted[low] + (sorted[high] - sorted[low]) * (position - Double(low))
    }

    static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return sqrt(values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count))
    }

    /// A centred moving average `length` samples long (shorter at the ends).
    static func movingAverage(_ values: [Double], length: Int) -> [Double] {
        guard length > 1, values.count > 1 else { return values }
        var sums = [Double](repeating: 0, count: values.count + 1)
        for index in values.indices { sums[index + 1] = sums[index] + values[index] }
        let half = length / 2
        return values.indices.map { index in
            let from = max(0, index - half), to = min(values.count, index - half + length)
            return (sums[to] - sums[from]) / Double(max(1, to - from))
        }
    }

    /// Overlapping windows joined, in time order.
    static func merge(_ windows: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        var merged: [ClosedRange<Double>] = []
        for window in windows.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, window.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, window.upperBound)
            } else {
                merged.append(window)
            }
        }
        return merged
    }

    /// Indices of the frames inside `range` (frames sorted by time).
    static func framesIn(_ range: ClosedRange<Double>, _ frames: [KaraokeFrame]) -> Range<Int> {
        var low = 0, high = frames.count
        while low < high {
            let mid = (low + high) / 2
            if frames[mid].time < range.lowerBound { low = mid + 1 } else { high = mid }
        }
        var end = low
        while end < frames.count && frames[end].time <= range.upperBound { end += 1 }
        return low..<end
    }

    /// Seconds of singing inside `windows` (merged, in order), each active
    /// frame standing for one hop.
    static func activeTime(in windows: [ClosedRange<Double>], frames: [KaraokeFrame], active: [Bool], hop: Double) -> Double {
        windows.reduce(0) { total, window in
            total + Double(framesIn(window, frames).filter { active[$0] }.count) * hop
        }
    }
}
