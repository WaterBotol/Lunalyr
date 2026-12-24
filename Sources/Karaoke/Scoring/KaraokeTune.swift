import CryptoKit
import Foundation

// MARK: - Karaoke: a song's tune known ahead of time
//
// Two sources, one form (`KaraokeTune`: notes, never sound), kept on this
// Mac in Application Support/Lunalyr/Melodies:
//   - learned: what was heard of the song's own vocal (`KaraokeMelody`),
//     while scoring or just listening (`KaraokeTuneLearner`), used from the
//     next play on, also with the vocal turned down. Its notes are in the
//     player's time, and are what its listens agree on (`merged`).
//   - chart: an UltraStar .txt the owner adds (`KaraokeUltraStar`). Its
//     notes are in the chart's own time, for some recording of the song, so
//     they are placed by the lyrics' timing (`KaraokeChartFit`) and left out
//     when they don't fit this version.
// A chart that fits is used before a learned tune. The notes ahead are drawn
// on the strip, and Pitch is judged by them.

/// One note: seconds, and a fractional MIDI number. Saved as three whole
/// numbers (milliseconds, milliseconds, cents), about a quarter of the room
/// its fields took by name, which is still read.
struct KaraokeTuneNote: Codable, Equatable {
    var start: Double
    var end: Double
    var midi: Double

    init(start: Double, end: Double, midi: Double) {
        self.start = start
        self.end = end
        self.midi = midi
    }

    private enum Keys: String, CodingKey { case start, end, midi }

    init(from decoder: Decoder) throws {
        if var row = try? decoder.unkeyedContainer() {
            start = try row.decode(Double.self) / 1000
            end = try row.decode(Double.self) / 1000
            midi = try row.decode(Double.self) / 100
        } else {
            let named = try decoder.container(keyedBy: Keys.self)
            start = try named.decode(Double.self, forKey: .start)
            end = try named.decode(Double.self, forKey: .end)
            midi = try named.decode(Double.self, forKey: .midi)
        }
    }

    func encode(to encoder: Encoder) throws {
        var row = encoder.unkeyedContainer()
        try row.encode(Self.whole(start, 1000))
        try row.encode(Self.whole(end, 1000))
        try row.encode(Self.whole(midi, 100))
    }

    private static func whole(_ value: Double, _ scale: Double) -> Int { Int(exactly: (value * scale).rounded()) ?? 0 }
}

struct KaraokeTune: Codable, Equatable {
    enum Source: String, Codable { case learned, chart }

    var source: Source
    var title: String
    var artist: String
    /// The recording's length (s); nil for a chart, which doesn't say.
    var duration: Double?
    /// In time order.
    var notes: [KaraokeTuneNote]
    /// Where the chart's phrases begin (s), for placing it. Empty for learned.
    var phrases: [Double] = []
    /// Every syllable's start, also those with no note (rap, freestyle).
    var syllables: [Double] = []
    /// A learned tune's listens, oldest first; nil in a chart, and in a tune
    /// learned before they were kept (its notes are then the one listen).
    var takes: [[KaraokeTuneNote]]?
    /// How a learned tune's vocal was taken out of the song and heard: 3 by
    /// SCNet (`KaraokeSongVoice`) and SwiftF0 (`KaraokeStemPitch`, December
    /// 2026), 2 by SCNet and YIN through the stem's own gates
    /// (`KaraokeMelody.Gates.stem`), 1 by SCNet through the strict gate, nil
    /// or 0 by Apple's isolation, which hears far less of it. Different ways aren't merged: a better one is learned again
    /// (`newer`) and replaces the tune once it holds more of it.
    var hearing: Int?
    /// The parts of the song each of `takes` heard (s, from, to, from, to…):
    /// a skip leaves a hole. Empty, or nil in all, where that wasn't kept:
    /// then it is from a listen's first note to its last. In one listen's
    /// tune, its own alone.
    var heard: [[Double]]?
    /// Listens heard a better way than this tune's (`newerHearing`), kept
    /// apart until together they hold more of the song than it does: an old
    /// tune is never thrown away for a thinner one. Nil when there are none.
    var newer: [[KaraokeTuneNote]]?
    var newerHeard: [[Double]]?
    var newerHearing: Int?
    /// How many listens in a row, heard this tune's way, added under
    /// `slightGain` s of tune to it. Nil in a tune kept before this was
    /// counted, taken as none.
    var unchanged: Int?

    /// The way the app hears a song now, where SCNet runs: SwiftF0.
    static let stemHearing = 3
    /// SCNet's vocal by YIN and the stem's gates, where SwiftF0 can't load.
    static let yinStemHearing = 2

    /// Seconds of tune.
    var seconds: Double { notes.reduce(0) { $0 + max(0, $1.end - $1.start) } }

    /// The middle note (by count).
    var median: Double? {
        guard !notes.isEmpty else { return nil }
        return notes.map(\.midi).sorted()[notes.count / 2]
    }

    /// Moved `by` seconds.
    func shifted(by seconds: Double) -> KaraokeTune {
        var moved = self
        moved.notes = notes.map { .init(start: $0.start + seconds, end: $0.end + seconds, midi: $0.midi) }
        moved.phrases = phrases.map { $0 + seconds }
        moved.syllables = syllables.map { $0 + seconds }
        return moved
    }

    // MARK: Learning

    /// The pitch is averaged over this long (s, about one vibrato period),
    /// and a note ends where that moves `step` semitones off it, or where
    /// nothing was heard for `gap` s. A note lasts at least `shortest`.
    static let smoothing = 0.18
    static let step = 0.7
    static let gap = 0.12
    static let shortest = 0.08

    /// The notes in a heard reference, confident frames only. `shift` is
    /// what the frames' time is ahead of the notes'.
    static func notes(_ frames: [KaraokeMelody.Frame], shift: Double = 0) -> [KaraokeTuneNote] {
        var dropped = 0
        return notes(frames, shift: shift, dropped: &dropped)
    }

    /// The same, counting the confident frames left out in pieces under `shortest`.
    static func notes(_ frames: [KaraokeMelody.Frame], shift: Double = 0, dropped: inout Int) -> [KaraokeTuneNote] {
        let heard = frames.compactMap { f in f.confident ? f.midi.map { (time: f.time, midi: $0) } : nil }
        var notes: [KaraokeTuneNote] = []
        var lost = 0
        var i = 0
        while i < heard.count {
            // One breath: no gap, no leap between neighbours.
            var end = i
            while end + 1 < heard.count, heard[end + 1].time - heard[end].time <= gap,
                  abs(heard[end + 1].midi - heard[end].midi) <= KaraokeSteadyTrail.leap { end += 1 }
            let run = heard[i...end]
            var low = i, high = i, sum = 0.0
            let smooth = run.indices.map { k -> Double in
                while high <= end, heard[high].time <= heard[k].time + smoothing / 2 { sum += heard[high].midi; high += 1 }
                while heard[low].time < heard[k].time - smoothing / 2 { sum -= heard[low].midi; low += 1 }
                return sum / Double(high - low)
            }
            var first = 0
            func close(_ last: Int) {
                let from = heard[i + first].time, to = heard[i + last].time + KaraokePitch.hopSeconds
                guard to - from >= shortest - 1e-6 else { lost += last - first + 1; return }
                let pitches = heard[(i + first)...(i + last)].map(\.midi).sorted()
                notes.append(.init(start: from - shift, end: to - shift, midi: pitches[pitches.count / 2]))
            }
            var mean = smooth[0], count = 1.0
            for k in smooth.indices.dropFirst() {
                if abs(smooth[k] - mean) > step {
                    close(k - 1)
                    first = k
                    mean = smooth[k]
                    count = 1
                } else {
                    count += 1
                    mean += (smooth[k] - mean) / count
                }
            }
            close(smooth.count - 1)
            i = end + 1
        }
        dropped += lost
        return notes
    }

    /// A learned tune is only taken from this long (s) before a line to this
    /// long after it: a synth lead in a break is not the singer.
    static let lineLead = 0.4
    static let lineTail = 0.6
    /// Where a line from…to may be sung, in the player's time.
    static func window(_ from: Double, _ to: Double, shift: Double) -> ClosedRange<Double> {
        (from - shift - lineLead)...max(from - shift, to - shift + lineTail)
    }

    /// A listen is kept with this much of the song's singing heard, and
    /// notes for this much of what it heard: scraps of a tune would only
    /// mislead next time.
    static let leastShare = 0.25
    /// A listen too thin to keep alone, with the song heard and at least this
    /// much tune (s), is kept aside (`KaraokeTuneStore.keepPartial`): a
    /// song whose singing is hard to hear gets there over several listens.
    static let leastPartial = 5.0
    /// Listens kept aside become the tune once at least two of them heard a
    /// note for this long (s) and most of them agree on this share of it:
    /// the same recording heard alike twice is the tune, not chance.
    static let partialShared = 8.0
    static let partialAgreement = 0.7

    /// The stretches of song these frames (in time order) cover.
    static func stretches(_ times: [Double], shift: Double = 0) -> [ClosedRange<Double>] {
        var found: [ClosedRange<Double>] = []
        for time in times.lazy.map({ $0 - shift }) {
            if let last = found.last, time - last.upperBound <= 0.5 {
                found[found.count - 1] = last.lowerBound...max(last.upperBound, time)
            } else {
                found.append(time...time)
            }
        }
        return found
    }

    private static func flat(_ ranges: [ClosedRange<Double>]) -> [Double] {
        func hundredths(_ value: Double) -> Double { (value * 100).rounded() / 100 }
        var ends: [Double] = []
        for range in ranges where range.upperBound > range.lowerBound {
            ends.append(hundredths(range.lowerBound)); ends.append(hundredths(range.upperBound))
        }
        return ends
    }

    /// The parts of the song one listen heard (`heard`).
    fileprivate static func heard(_ take: [KaraokeTuneNote], _ kept: [Double]) -> [ClosedRange<Double>] {
        let pairs = stride(from: 0, to: kept.count - 1, by: 2).compactMap { kept[$0] <= kept[$0 + 1] ? kept[$0]...kept[$0 + 1] : nil }
        if !pairs.isEmpty { return pairs }
        guard let first = take.first?.start, let last = take.map(\.end).max(), last >= first else { return [] }
        return [first...last]
    }

    /// The listens and what each heard, the kept ones first.
    var listens: [(notes: [KaraokeTuneNote], heard: [Double])] {
        let takes = takes ?? [notes]
        let kept = heard?.count == takes.count ? heard ?? [] : Array(repeating: [], count: takes.count)
        return zip(takes, kept).map { ($0, $1) }
    }

    /// The listens heard a better way, kept apart (`newer`).
    var newerListens: [(notes: [KaraokeTuneNote], heard: [Double])] {
        let takes = newer ?? []
        let kept = newerHeard?.count == takes.count ? newerHeard ?? [] : Array(repeating: [], count: takes.count)
        return zip(takes, kept).map { ($0, $1) }
    }

    /// Where at least two listens heard the song.
    static func heardTwice(_ listens: [(notes: [KaraokeTuneNote], heard: [Double])]) -> [ClosedRange<Double>] {
        var edges: [(at: Double, step: Int)] = []
        for range in listens.flatMap({ heard($0.notes, $0.heard) }) { edges += [(range.lowerBound, 1), (range.upperBound, -1)] }
        edges.sort { $0.at == $1.at ? $0.step > $1.step : $0.at < $1.at }
        var found: [ClosedRange<Double>] = [], depth = 0, from = 0.0
        for edge in edges {
            let before = depth
            depth += edge.step
            if before < 2, depth >= 2 { from = edge.at }
            if before >= 2, depth < 2, edge.at > from { found.append(from...edge.at) }
        }
        return found
    }

    static func overlap(_ a: ClosedRange<Double>, _ ranges: [ClosedRange<Double>]) -> Double {
        ranges.reduce(0) { $0 + max(0, min(a.upperBound, $1.upperBound) - max(a.lowerBound, $1.lowerBound)) }
    }

    /// One listen's tune, or nil when too little of the singing was heard.
    /// `shift` is what the lyrics' time is ahead of the player's, and
    /// `framesShift` what the frames' is.
    static func learned(title: String, artist: String, duration: Double, frames: [KaraokeMelody.Frame],
                        song: KaraokeScoringSong, shift: Double, framesShift: Double)
        -> (tune: KaraokeTune?, heard: Double, sung: Double) {
        let found = judged(title: title, artist: artist, duration: duration, frames: frames, song: song, shift: shift,
                           framesShift: framesShift)
        return (found.tune, found.heard, found.sung)
    }

    /// One listen judged: its tune when enough was heard (`learned`), else,
    /// with the song heard but too little tune for it alone, the tune to keep
    /// aside (`partial`, `leastPartial`).
    static func judged(title: String, artist: String, duration: Double, frames: [KaraokeMelody.Frame],
                       song: KaraokeScoringSong, shift: Double, framesShift: Double)
        -> (tune: KaraokeTune?, partial: KaraokeTune?, heard: Double, sung: Double) {
        let sungFrames = inLines(frames, song: song, shift: shift, framesShift: framesShift)
        let parts = stretches(frames.map(\.time), shift: framesShift)
        let tune = KaraokeTune(source: .learned, title: title, artist: artist, duration: duration,
                               notes: notes(sungFrames, shift: framesShift), heard: [flat(parts)])
        let sung = song.words.reduce(0) { $0 + $1.end - $1.start }
        let there = song.words.reduce(0) { sum, word in
            sum + overlap((word.start - shift)...max(word.start - shift, word.end - shift), parts)
        }
        let songHeard = sung > 0 && !tune.notes.isEmpty && there >= leastShare * sung
        let enough = songHeard && tune.seconds >= leastShare * there
        let partial = songHeard && !enough && tune.seconds >= leastPartial
        return (enough ? tune : nil, partial ? tune : nil, tune.seconds, sung)
    }

    /// The frames (in time order) within reach of a line (`window`).
    static func inLines(_ frames: [KaraokeMelody.Frame], song: KaraokeScoringSong, shift: Double,
                        framesShift: Double) -> [KaraokeMelody.Frame] {
        let lines = song.lines.map { window($0.start, $0.end, shift: shift) }
        var next = 0
        return frames.filter { frame in
            let time = frame.time - framesShift
            // Frames are in time order; a line may start before the last one ended.
            while next < lines.count, lines[next].upperBound < time { next += 1 }
            return lines[next...].prefix(4).contains { $0.contains(time) }
        }
    }

    /// Where a listen's frames went, within reach of the lines only (a break
    /// or a skipped piece would swamp the rest): kept in a note, or why not.
    /// For the per-listen log, so a real song tells which gate costs most.
    struct Diagnosis: Equatable {
        var frames = 0
        /// Confident frames in a note.
        var kept = 0
        /// Confident frames in a piece too short to be a note (`shortest`).
        var short = 0
        var rejected: [KaraokeMelody.Rejection: Int] = [:]

        init() {}

        init(_ frames: [KaraokeMelody.Frame], song: KaraokeScoringSong, shift: Double, framesShift: Double) {
            let sung = KaraokeTune.inLines(frames, song: song, shift: shift, framesShift: framesShift)
            self.frames = sung.count
            var short = 0
            _ = KaraokeTune.notes(sung, shift: framesShift, dropped: &short)
            self.short = short
            kept = sung.filter(\.confident).count - short
            for frame in sung where !frame.confident {
                rejected[frame.rejected ?? .unpitched, default: 0] += 1
            }
        }

        /// "62 % kept; unpitched 20 %, clarity 9 %, …", or nil with no frames.
        var text: String? {
            guard frames > 0 else { return nil }
            func share(_ count: Int) -> String { "\(Int((Double(count) / Double(frames) * 100).rounded())) %" }
            var parts = KaraokeMelody.Rejection.allCases.map { "\($0.rawValue) \(share(rejected[$0] ?? 0))" }
            parts.append("too short \(share(short))")
            return "\(frames) frames by the lines, \(share(kept)) in notes; " + parts.joined(separator: ", ")
        }
    }

    // MARK: Several listens

    /// How many listens are kept; with that many, only what fewer than two
    /// of them heard is listened to again.
    static let mostTakes = 4
    /// How many listens are kept at most: past `mostTakes`, a song whose
    /// tune is thin is still listened to (`stillAfter`), and what each
    /// further listen found has room to stay.
    static let mostKept = 6
    /// A song is known once this much of its sung time was heard twice. What
    /// is left is too little for a listen to it alone (`leastShare`).
    static let knownShare = 0.75
    /// Heard twice or not, a song is listened to again where its tune is
    /// thin until `stillAfter` listens in a row added under `slightGain` s
    /// of tune: four listens of a song whose singing is hard to hear may
    /// hold a fifth of its tune, and each new one can still add some.
    static let slightGain = 1.5
    static let stillAfter = 2
    /// Two listens agree on a moment when their notes are this near (semitones).
    static let agreement = 0.6
    /// A listen is moved by at most this (s) to line up with the others (the
    /// outputs' delays differ).
    static let mostNudge = 0.3

    /// What several listens agree on: each moment's note is the one most of
    /// them heard. Where only one of them heard a note it is kept (the
    /// others heard nothing there to say otherwise: the same recording gives
    /// the same misses, so asking two to agree only threw notes away), and
    /// nothing is kept where they disagree and none has the most.
    static func merged(_ takes: [[KaraokeTuneNote]]) -> [KaraokeTuneNote] { merged(listens: takes.map { ($0, []) }) }

    static func merged(listens: [(notes: [KaraokeTuneNote], heard: [Double])]) -> [KaraokeTuneNote] {
        let listens = listens.filter { !$0.notes.isEmpty }, takes = listens.map(\.notes)
        guard takes.count > 1 else { return takes.first ?? [] }
        guard let lined = aligned(takes) else { return takes[0] }
        let (lanes, shifts, length) = lined
        let hop = KaraokePitch.hopSeconds
        var frames: [KaraokeMelody.Frame] = []
        for k in 0..<length {
            let pitches = Self.pitches(at: k, lanes: lanes, shifts: shifts)
            guard !pitches.isEmpty else { continue }
            let groups = pitches.map { centre in pitches.filter { abs($0 - centre) <= agreement } }
            let best = groups.max { $0.count < $1.count }!
            // Agreement settles conflicts only; a tie between two different
            // notes settles nothing.
            let rivals = pitches.count - best.count
            guard best.count > rivals else { continue }
            frames.append(.init(time: Double(k) * hop, midi: best.reduce(0, +) / Double(best.count), confidence: 1,
                                confident: true, margin: -120))
        }
        return notes(frames)
    }

    /// How far listens agree: how long (s) at least two of them heard a note,
    /// and the share of that time on which most of those agree.
    static func agreement(_ takes: [[KaraokeTuneNote]]) -> (shared: Double, share: Double) {
        let takes = takes.filter { !$0.isEmpty }
        guard takes.count > 1, let lined = aligned(takes) else { return (0, 0) }
        let (lanes, shifts, length) = lined
        var shared = 0, agreed = 0
        for k in 0..<length {
            let pitches = Self.pitches(at: k, lanes: lanes, shifts: shifts)
            guard pitches.count >= 2 else { continue }
            shared += 1
            let best = pitches.map { centre in pitches.filter { abs($0 - centre) <= agreement }.count }.max() ?? 0
            if best >= 2, best > pitches.count - best { agreed += 1 }
        }
        return (Double(shared) * KaraokePitch.hopSeconds, shared > 0 ? Double(agreed) / Double(shared) : 0)
    }

    /// The pitches the listens heard at frame `k`, each on the others' time.
    private static func pitches(at k: Int, lanes: [[Double?]], shifts: [Int]) -> [Double] {
        var pitches: [Double] = []
        for index in lanes.indices {
            let at = k + shifts[index]
            guard lanes[index].indices.contains(at) else { continue }
            if let midi = lanes[index][at] { pitches.append(midi) }
        }
        return pitches
    }

    /// The listens as a pitch a frame each (`lanes`), and how far (frames)
    /// each is to be read ahead to line up with the others (`shifts`): each
    /// is lined up with the fullest, then all onto the middle one's time.
    private static func aligned(_ takes: [[KaraokeTuneNote]]) -> (lanes: [[Double?]], shifts: [Int], length: Int)? {
        let hop = KaraokePitch.hopSeconds
        let length = Int(((takes.joined().map(\.end).max() ?? 0) + mostNudge) / hop) + 2
        guard length > 2, length < 2_000_000 else { return nil }
        func lane(_ notes: [KaraokeTuneNote]) -> [Double?] {
            var lane = [Double?](repeating: nil, count: length)
            for note in notes {
                let from = max(0, Int((note.start / hop).rounded())), to = min(length, Int((note.end / hop).rounded()))
                if from < to { for k in from..<to { lane[k] = note.midi } }
            }
            return lane
        }
        let lanes = takes.map(lane)
        func count(_ lane: [Double?]) -> Int { lane.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }
        let fullest = lanes.indices.max { count(lanes[$0]) < count(lanes[$1]) } ?? 0
        let reach = Int((mostNudge / hop).rounded())
        // How far each listen is behind the fullest one.
        let nudges = lanes.indices.map { index -> Int in
            guard index != fullest else { return 0 }
            var best = (matches: 0, nudge: 0)
            for nudge in (-reach...reach).sorted(by: { abs($0) < abs($1) }) {
                var matches = 0
                // Every 4th frame is plenty to line two listens up by.
                for k in stride(from: max(0, -nudge), to: min(length, length - nudge), by: 4) {
                    if let a = lanes[fullest][k], let b = lanes[index][k + nudge], abs(a - b) <= agreement { matches += 1 }
                }
                if matches > best.matches { best = (matches, nudge) }
            }
            return best.nudge
        }
        // Onto the middle one's time, not whichever heard most.
        let middle = nudges.sorted()[nudges.count / 2]
        return (lanes, nudges.map { $0 - middle }, length)
    }

    // MARK: Judging

    /// The guide as the reference Pitch judges by: a frame each 10 ms.
    var frames: [KaraokeMelody.Frame] {
        notes.flatMap { note -> [KaraokeMelody.Frame] in
            let count = max(1, Int(((note.end - note.start) / KaraokePitch.hopSeconds).rounded()))
            return (0..<count).map {
                .init(time: note.start + Double($0) * KaraokePitch.hopSeconds, midi: note.midi, confidence: 1, confident: true,
                      margin: -120)
            }
        }
    }

    /// What Pitch judges a play by: a chart on its own; else what was heard
    /// this time, with the learned notes where nothing confident was.
    func reference(heard: KaraokeMelody.Reference?) -> KaraokeMelody.Reference {
        guard source == .learned, let heard else { return KaraokeMelody.Reference(frames: frames) }
        let confident = KaraokeMelody.Reference(frames: heard.frames.filter(\.confident))
        let missing = frames.filter { confident.frames(in: ($0.time - 0.05)...($0.time + 0.05)).isEmpty }
        return KaraokeMelody.Reference(frames: heard.frames + missing)
    }
}

// MARK: - UltraStar charts

/// Reads UltraStar .txt charts: `#TAG:value` lines, then notes as
/// `: startBeat length pitch syllable` (pitch 0 is C4), phrase breaks as
/// `- beat`, and `E`. https://usdx.eu/format
enum KaraokeUltraStar {
    enum Failure: LocalizedError, Equatable {
        case notAChart, noTiming, changesSpeed, noNotes, notSaved

        var errorDescription: String? {
            switch self {
            case .notSaved: return "couldn’t be saved"
            case .notAChart: return "isn’t an UltraStar chart"
            case .noTiming: return "has no tempo (#BPM)"
            case .changesSpeed: return "changes tempo part-way, which Lunalyr can’t read"
            case .noNotes: return "has no notes"
            }
        }
    }

    /// The largest file read: charts are tens of kilobytes.
    static let maximumBytes = 2_000_000
    /// The longest beat count taken as real.
    private static let maximumBeat = 10_000_000.0

    static func chart(_ data: Data) throws -> KaraokeTune { try chart(text(data)) }

    /// UTF-8 (with or without a mark) or UTF-16 with one, else the encoding
    /// old Windows charts are in.
    static func text(_ data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let wide = String(data: data, encoding: .utf16) { return wide }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8.hasPrefix("\u{FEFF}") ? String(utf8.dropFirst()) : utf8
        }
        guard let old = String(data: data, encoding: .windowsCP1252) else { throw Failure.notAChart }
        return old
    }

    static func chart(_ text: String) throws -> KaraokeTune {
        var tags: [String: String] = [:]
        var notes: [KaraokeTuneNote] = [], phrases: [Double] = [], syllables: [Double] = []
        var beatSeconds = 0.0, gap = 0.0, offset = 0.0
        var relative = false, started = false, newPhrase = true
        func seconds(_ beat: Double) -> Double { gap + beat * beatSeconds }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.drop { $0 == " " || $0 == "\t" }
            guard let kind = line.first else { continue }
            if kind == "#" {
                guard !started, let colon = line.firstIndex(of: ":") else { continue }
                let name = line[line.index(after: line.startIndex)..<colon].trimmingCharacters(in: .whitespaces).uppercased()
                tags[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                continue
            }
            if !started {
                guard ":*FRG-PB".contains(kind) else { continue }
                guard tags["TITLE"] != nil || tags["BPM"] != nil else { throw Failure.notAChart }
                guard let bpm = number(tags["BPM"]), bpm > 0, bpm < 100_000 else { throw Failure.noTiming }
                // The chart's BPM counts quarters of its beats.
                beatSeconds = 60 / (bpm * 4)
                gap = (number(tags["GAP"]) ?? 0) / 1000
                relative = tags["RELATIVE"]?.uppercased() == "YES"
                started = true
            }
            let parts = line.dropFirst().split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            switch kind {
            case ":", "*", "F", "R", "G":
                guard parts.count >= 3, let start = Double(parts[0]), let length = Double(parts[1]), let pitch = Double(parts[2]),
                      abs(start) < maximumBeat, length >= 0, length < maximumBeat, abs(pitch) < 100 else { continue }
                let from = seconds(start + offset), to = seconds(start + offset + length)
                if newPhrase { phrases.append(from); newPhrase = false }
                // "~" holds the syllable before it on another note.
                if !(parts.count > 3 && parts[3].trimmingCharacters(in: .whitespaces) == "~") { syllables.append(from) }
                if kind == ":" || kind == "*", to > from { notes.append(.init(start: from, end: to, midi: 60 + pitch)) }
            case "-":
                newPhrase = true
                if relative, let shift = parts.count > 1 ? Double(parts[1]) : parts.first.flatMap({ Double($0) }),
                   abs(shift) < maximumBeat { offset += shift }
            case "P":
                // A duet's other singer, from the top.
                offset = 0
                newPhrase = true
            case "B": throw Failure.changesSpeed
            default: break
            }
            if kind == "E" { break }
        }
        guard started else { throw Failure.notAChart }
        guard !notes.isEmpty else { throw Failure.noNotes }
        return KaraokeTune(source: .chart, title: tags["TITLE"] ?? "", artist: tags["ARTIST"] ?? "", duration: nil,
                            notes: notes.sorted { $0.start < $1.start }, phrases: phrases.sorted(), syllables: syllables.sorted())
    }

    /// Tags write decimals with a point or a comma.
    private static func number(_ text: String?) -> Double? {
        text.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }.flatMap { $0.isFinite ? $0 : nil }
    }
}

// MARK: - Placing a chart on this recording

/// A chart is timed to whatever file its author had; its notes are slid to
/// where the lyrics' lines and words begin. Timing alone, no text: charts
/// spell Japanese in romaji, and lyrics may be in kana. Pure.
enum KaraokeChartFit {
    /// Looked for this far either way (s), in `coarse` steps, then `fine`.
    static let reach = 30.0
    static let coarse = 0.04
    static let fine = 0.01
    /// How near a start counts: e-folding widths (s) for words and lines.
    static let wordWidth = 0.07
    static let lineWidth = 0.15
    /// The least fit taken (0…1), and how much better than the best place
    /// over `apart` s away it must be: a wrong song fits nowhere well, and
    /// a repeating one almost as well a bar along.
    static let minimum = 0.55
    static let margin = 1.12
    static let apart = 0.3
    /// Fewer lyric lines than this say too little.
    static let minimumLines = 6

    struct Fit: Equatable {
        /// Seconds to add to the chart's times.
        var offset: Double
        var score: Double
        /// The best score over `apart` s away.
        var rival: Double
        var accepted: Bool { score >= KaraokeChartFit.minimum && score >= rival * KaraokeChartFit.margin }
    }

    /// The best place for `chart` on `song`'s lines, accepted or not.
    static func best(_ chart: KaraokeTune, on song: KaraokeScoringSong) -> Fit? {
        guard song.lines.count >= minimumLines, chart.phrases.count >= minimumLines else { return nil }
        let lines = song.lines.map(\.start)
        // Word times of line-timed lyrics are guesses: their lines only.
        let words = song.words.filter { song.lines[$0.line].wordTimed }.map(\.start)
        func score(_ offset: Double) -> Double {
            let byLine = near(lines, chart.phrases, offset: offset, width: lineWidth)
            return words.isEmpty ? byLine : 0.5 * byLine + 0.5 * near(words, chart.syllables, offset: offset, width: wordWidth)
        }
        let count = Int((reach / coarse).rounded())
        let scores = (-count...count).map { (offset: Double($0) * coarse, score: score(Double($0) * coarse)) }
        guard let peak = scores.max(by: { $0.score < $1.score }) else { return nil }
        var best = peak
        for k in -Int(coarse / fine)...Int(coarse / fine) {
            let offset = peak.offset + Double(k) * fine, value = score(offset)
            if value > best.score { best = (offset, value) }
        }
        let rival = scores.filter { abs($0.offset - best.offset) > apart }.map(\.score).max() ?? 0
        return Fit(offset: best.offset, score: best.score, rival: rival)
    }

    /// The mean nearness of each of `targets` to the nearest of `starts`
    /// moved by `offset`. Both in time order.
    private static func near(_ targets: [Double], _ starts: [Double], offset: Double, width: Double) -> Double {
        guard !targets.isEmpty, !starts.isEmpty else { return 0 }
        var k = 0, sum = 0.0
        for target in targets {
            while k + 1 < starts.count, abs(starts[k + 1] + offset - target) <= abs(starts[k] + offset - target) { k += 1 }
            let d = (starts[k] + offset - target) / width
            if abs(d) < 4 { sum += exp(-d * d) }
        }
        return sum / Double(targets.count)
    }
}

// MARK: - Kept on this Mac

/// The guides kept on this Mac, as JSON files in one folder.
@MainActor
final class KaraokeTuneStore: ObservableObject {
    /// The app's own; in the test host a folder of its own, never the owner's.
    static let shared = KaraokeTuneStore(folder: AppRuntime.isUnitTesting
        ? FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeMelodies-\(UUID().uuidString)", isDirectory: true)
        : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lunalyr/Melodies", isDirectory: true))

    /// How many songs' tunes were learned, and how many charts were added.
    @Published private(set) var learnedCount = 0
    @Published private(set) var chartCount = 0

    let folder: URL
    /// The charts, read at the first look-up (there are few, and their names
    /// are compared loosely).
    private var charts: [URL: KaraokeTune]?

    /// A learned tune is this recording's when their lengths are this near (s).
    nonisolated static let sameLength = 2.0

    init(folder: URL) {
        self.folder = folder
        count()
    }

    // MARK: Finding

    /// The tune learned from this very recording, if any.
    func learned(title: String, artist: String, duration: Double) -> KaraokeTune? {
        learnedFile(title: title, artist: artist, duration: duration)?.tune
    }

    /// The learned tune of this length and the file it is in: one file a
    /// recording (another version of the song has its own), and the one
    /// Test Build 194 kept for every version.
    private func learnedFile(title: String, artist: String, duration: Double, aside: Bool = false) -> (url: URL, tune: KaraokeTune)? {
        guard duration.isFinite, duration > 0, duration < 1_000_000 else { return nil }
        let reach = Int(Self.sameLength)
        let lengths = (-reach...reach).sorted { abs($0) < abs($1) }.map { Int(duration.rounded()) + $0 as Int? }
        for length in lengths + (aside ? [] : [nil]) {
            let url = aside ? file(Self.asidePrefix, title: title, artist: artist, length: length)
                : file(.learned, title: title, artist: artist, length: length)
            if let tune = read(url), let kept = tune.duration, abs(kept - duration) <= Self.sameLength { return (url, tune) }
        }
        return nil
    }

    /// The charts whose names match the song's, best match first.
    func charts(title: String, artist: String) -> [KaraokeTune] {
        if charts == nil {
            var read: [URL: KaraokeTune] = [:]
            for url in files(.chart) { read[url] = self.read(url) }
            charts = read
        }
        struct Match { let guide: KaraokeTune; let score: Double; let seconds: Double }
        var matches: [Match] = []
        for guide in (charts ?? [:]).values {
            let byTitle: Double = LyricQuery.similarity(guide.title, title)
            let byArtist: Double = LyricQuery.similarity(guide.artist, artist)
            guard byTitle >= 0.95, byArtist >= 0.85 else { continue }
            matches.append(Match(guide: guide, score: byTitle + byArtist, seconds: guide.seconds))
        }
        matches.sort { ($0.score, $0.seconds) > ($1.score, $1.seconds) }
        return matches.map(\.guide)
    }

    // MARK: Keeping

    /// Keeps one listen of a recording and merges it with those kept before.
    /// Past `mostKept`, one is dropped: the rest still heard as much of the
    /// song twice, and have the most of its tune in common. Listens heard a
    /// worse way (`hearing`) than the tune kept change nothing. Listens heard
    /// a better way are kept apart (`newer`) and merged among themselves; they
    /// replace the tune once they hold at least as much of it, so an old tune
    /// is never lost to a thinner one.
    /// Returns whether a tune of the recording is kept.
    @discardableResult
    func keepLearned(_ guide: KaraokeTune) -> Bool {
        guard guide.source == .learned, let duration = guide.duration, !guide.notes.isEmpty else { return false }
        let found = learnedFile(title: guide.title, artist: guide.artist, duration: duration)
        let own = (notes: guide.notes, heard: guide.heard?.first ?? [])
        let hearing = guide.hearing ?? 0
        var merged = guide
        merged.duration = found?.tune.duration ?? duration
        merged.newer = nil
        merged.newerHeard = nil
        merged.newerHearing = nil
        if let old = found?.tune, (old.hearing ?? 0) != hearing {
            if (old.hearing ?? 0) > hearing { return true }
            let before = old.newerHearing == hearing ? old.newerListens : []
            let (listens, notes) = Self.merge(before + [own], own: own)
            guard notes.reduce(0, { $0 + $1.end - $1.start }) >= old.seconds else {
                var kept = old
                kept.newer = listens.map(\.notes)
                kept.newerHeard = listens.map(\.heard)
                kept.newerHearing = hearing
                return write(kept, to: found?.url)
            }
            merged.notes = notes
            merged.takes = listens.map(\.notes)
            merged.heard = listens.map(\.heard)
            merged.unchanged = 0
            return write(merged, to: found?.url)
        }
        let (listens, notes) = Self.merge((found?.tune.listens ?? []) + [own], own: own)
        merged.notes = notes
        merged.takes = listens.map(\.notes)
        merged.heard = listens.map(\.heard)
        if let old = found?.tune {
            merged.unchanged = merged.seconds - old.seconds < KaraokeTune.slightGain ? (old.unchanged ?? 0) + 1 : 0
        } else {
            merged.unchanged = 0
        }
        // Listens a better way still being tried stay.
        merged.newer = found?.tune.newer
        merged.newerHeard = found?.tune.newerHeard
        merged.newerHearing = found?.tune.newerHearing
        return write(merged, to: found?.url)
    }

    typealias Listen = (notes: [KaraokeTuneNote], heard: [Double])

    /// What became of a listen kept aside (`keepPartial`).
    enum Aside: Equatable {
        /// Kept aside: this many listens so far, not yet agreeing.
        case waiting(Int)
        /// The listens aside agreed: they are the recording's tune now.
        case agreed(Int)
        /// A tune of the recording was kept already: merged into it.
        case added
        case failed
    }

    /// Keeps a judged listen (`KaraokeTune.judged`): its tune, else its tune
    /// kept aside. Whether a tune of the recording is kept, and what became
    /// of one kept aside.
    func keep(_ found: (tune: KaraokeTune?, partial: KaraokeTune?, heard: Double, sung: Double)) -> (saved: Bool, aside: Aside?) {
        if let tune = found.tune { return (keepLearned(tune), nil) }
        guard let partial = found.partial else { return (false, nil) }
        let aside = keepPartial(partial)
        switch aside {
        case .added, .agreed: return (true, aside)
        case .waiting, .failed: return (false, aside)
        }
    }

    /// Listens too thin to keep alone are kept apart, in files of their own.
    static let asidePrefix = "aside"

    /// Keeps a listen too thin on its own (`KaraokeTune.leastPartial`):
    /// merged into the recording's tune if one is kept, else set aside
    /// with the listens before it, heard the same way. Once at least two of
    /// them heard a note for `partialShared` s and agree on
    /// `partialAgreement` of it, they become the tune, merged as any
    /// listens are; up to `mostTakes` stay aside, the newest.
    @discardableResult
    func keepPartial(_ guide: KaraokeTune) -> Aside {
        guard guide.source == .learned, let duration = guide.duration, !guide.notes.isEmpty else { return .failed }
        if learnedFile(title: guide.title, artist: guide.artist, duration: duration) != nil {
            return keepLearned(guide) ? .added : .failed
        }
        let found = learnedFile(title: guide.title, artist: guide.artist, duration: duration, aside: true)
        let own = (notes: guide.notes, heard: guide.heard?.first ?? [])
        var listens: [Listen] = found.map { ($0.tune.hearing ?? 0) == (guide.hearing ?? 0) ? $0.tune.listens : [] } ?? []
        listens.append(own)
        if listens.count > KaraokeTune.mostTakes { listens.removeFirst(listens.count - KaraokeTune.mostTakes) }
        var kept = guide
        kept.duration = found?.tune.duration ?? duration
        kept.takes = listens.map(\.notes)
        kept.heard = listens.map(\.heard)
        let agreement = KaraokeTune.agreement(listens.map(\.notes))
        if listens.count > 1, agreement.shared >= KaraokeTune.partialShared, agreement.share >= KaraokeTune.partialAgreement {
            kept.notes = KaraokeTune.merged(listens: listens)
            guard !kept.notes.isEmpty, write(kept) else { return .failed }
            if let url = found?.url { try? FileManager.default.removeItem(at: url) }
            return .agreed(listens.count)
        }
        return write(kept, to: found?.url ?? file(Self.asidePrefix, title: guide.title, artist: guide.artist,
                                                  length: Int(duration.rounded()))) ? .waiting(listens.count) : .failed
    }

    /// At most `mostKept` listens and what they agree on. Past it, the merge
    /// without each: the one whose absence leaves most goes, among those
    /// whose absence leaves as much of the song heard twice (give or take
    /// `slack` s: listens begin and end apart). Listens that agree on
    /// nothing: `own` stands alone.
    private static func merge(_ given: [Listen], own: Listen) -> (listens: [Listen], notes: [KaraokeTuneNote]) {
        var listens = given
        if listens.count > KaraokeTune.mostKept {
            let slack = 10.0
            let without = listens.indices.map { index -> (twice: Double, tune: Double) in
                var rest = listens
                rest.remove(at: index)
                return (KaraokeTune.heardTwice(rest).reduce(0) { $0 + $1.upperBound - $1.lowerBound },
                        KaraokeTune.merged(listens: rest).reduce(0) { $0 + $1.end - $1.start })
            }
            let most = without.map(\.twice).max() ?? 0
            let fine = without.indices.filter { without[$0].twice >= most - slack }
            listens.remove(at: fine.max { without[$0].tune < without[$1].tune } ?? 0)
        }
        let notes = KaraokeTune.merged(listens: listens)
        if notes.isEmpty { return ([own], own.notes) }
        return (listens, notes)
    }

    /// The sung stretches of this recording still worth hearing: all of them
    /// until `mostTakes` listens are kept (heard as well as `hearing` or
    /// better), then those fewer than two of them heard; once most was heard
    /// twice (`knownShare`), those where the tune is thin, until listens stop
    /// adding to it (`stillAfter`), then none. A tune heard a worse way is heard again
    /// until listens the new way replace it, or `mostTakes` of them couldn't
    /// (it then stays: it holds more).
    func wanting(title: String, artist: String, duration: Double, hearing: Int = 0, sung: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        guard let tune = learned(title: title, artist: artist, duration: duration) else { return sung }
        guard (tune.hearing ?? 0) >= hearing else {
            // Only listens that heard most of the song count as tries: a few
            // partial plays don't keep the old tune for good.
            let all = sung.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
            let full = (tune.newerHearing ?? 0) >= hearing ? tune.newerListens.filter { listen in
                let parts = KaraokeTune.heard(listen.notes, listen.heard)
                return sung.reduce(0) { $0 + KaraokeTune.overlap($1, parts) } >= KaraokeTune.knownShare * all
            }.count : 0
            return full >= KaraokeTune.mostTakes ? [] : sung
        }
        guard tune.listens.count >= KaraokeTune.mostTakes else { return sung }
        let twice = KaraokeTune.heardTwice(tune.listens)
        let parts = sung.map { (range: $0, length: $0.upperBound - $0.lowerBound, heard: KaraokeTune.overlap($0, twice)) }
        let all = parts.reduce(0) { $0 + $1.length }
        guard parts.reduce(0, { $0 + $1.heard }) < KaraokeTune.knownShare * all else {
            // Heard enough twice; while listens still add to the tune, where it is thin.
            guard (tune.unchanged ?? 0) < KaraokeTune.stillAfter else { return [] }
            return sung.filter { range in
                tune.notes.reduce(0) { $0 + KaraokeTune.overlap($1.start...max($1.start, $1.end), [range]) }
                    < 0.5 * (range.upperBound - range.lowerBound)
            }
        }
        return parts.filter { $0.heard < 0.5 * $0.length }.map(\.range)
    }

    /// Adds a chart, under another song's name if given (a chart whose title
    /// is spelled another way). It replaces one of the same name.
    func add(chart: KaraokeTune, as song: (title: String, artist: String)? = nil) -> Bool {
        var chart = chart
        if let song { chart.title = song.title; chart.artist = song.artist }
        guard chart.source == .chart else { return false }
        charts = nil
        return write(chart)
    }

    /// Adds the chart whose text was copied (USDB shows a chart as text) for
    /// `song`. Returns it under the name its text gives.
    func addChart(text: String, as song: (title: String, artist: String)) -> Result<KaraokeTune, KaraokeUltraStar.Failure> {
        do {
            guard text.utf8.count <= KaraokeUltraStar.maximumBytes else { throw KaraokeUltraStar.Failure.notAChart }
            let chart = try KaraokeUltraStar.chart(text)
            return add(chart: chart, as: song) ? .success(chart) : .failure(.notSaved)
        } catch { return .failure(error as? KaraokeUltraStar.Failure ?? .notAChart) }
    }

    /// The most files one Add reads (a wrong folder chosen, such as Home).
    static let maximumCharts = 5_000

    /// Reads and adds the .txt files at `urls`; a folder adds those in it and
    /// in the folders inside it. Returns how many were added and why the others weren't.
    func addCharts(_ urls: [URL], as song: (title: String, artist: String)? = nil) -> (added: Int, problems: [String]) {
        var files: [URL] = []
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                // UltraStar libraries keep a folder per song.
                let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                            options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while files.count < Self.maximumCharts, let file = inside?.nextObject() as? URL {
                    if file.pathExtension.lowercased() == "txt" { files.append(file) }
                }
            } else {
                files.append(url)
            }
        }
        var added = 0, problems: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            do {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= KaraokeUltraStar.maximumBytes else { throw KaraokeUltraStar.Failure.notAChart }
                let chart = try KaraokeUltraStar.chart(Data(contentsOf: file))
                guard song != nil || (!chart.title.isEmpty && !chart.artist.isEmpty) else {
                    problems.append("\(file.lastPathComponent) doesn’t name its song: use Add for This Song while it plays")
                    continue
                }
                if add(chart: chart, as: song) { added += 1 } else { problems.append("\(file.lastPathComponent) couldn’t be saved") }
            } catch let failure as KaraokeUltraStar.Failure {
                problems.append("\(file.lastPathComponent) \(failure.localizedDescription)")
            } catch {
                problems.append("\(file.lastPathComponent) couldn’t be read")
            }
        }
        if files.isEmpty { problems.append("No .txt charts there") }
        return (added, problems)
    }

    /// Forgets every tune and chart kept.
    func clear() {
        for url in files(.learned) + files(.chart) + files(Self.asidePrefix) { try? FileManager.default.removeItem(at: url) }
        charts = nil
        count()
    }

    // MARK: Files

    private func file(_ source: KaraokeTune.Source, title: String, artist: String, length: Int? = nil) -> URL {
        file(source.rawValue, title: title, artist: artist, length: length)
    }

    private func file(_ prefix: String, title: String, artist: String, length: Int? = nil) -> URL {
        // Symbols-only names have nothing left once normalised.
        func plain(_ text: String) -> String {
            let normal = LyricQuery.normalize(text)
            return normal.isEmpty ? text : normal
        }
        let hash = SHA256.hash(data: Data("\(plain(artist))\n\(plain(title))".utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(prefix)-\(hash)\(length.map { "-\($0)" } ?? "").json")
    }

    private func files(_ source: KaraokeTune.Source) -> [URL] { files(source.rawValue) }

    private func files(_ prefix: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix + "-") && $0.pathExtension == "json" }
    }

    private func read(_ url: URL) -> KaraokeTune? {
        guard let data = try? Data(contentsOf: url), data.count <= 8_000_000 else { return nil }
        return try? JSONDecoder().decode(KaraokeTune.self, from: data)
    }

    private func write(_ guide: KaraokeTune, to url: URL? = nil) -> Bool {
        let url = url ?? file(guide.source, title: guide.title, artist: guide.artist,
                              length: guide.source == .learned ? guide.duration.map { Int($0.rounded()) } : nil)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(guide).write(to: url, options: .atomic)
        } catch { return false }
        count()
        return true
    }

    private func count() {
        learnedCount = files(.learned).count
        chartCount = files(.chart).count
    }
}
