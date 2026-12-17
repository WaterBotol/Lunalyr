import Foundation

// MARK: - Karaoke: the notes ahead, kept calm on the strip
//
// What the owner saw with a learned tune under Apple Music Sing: the notes
// ahead leapt up and down as they sang. The strip used to draw the whole
// tune in the octave nearest the note window, and the window follows the
// singers. So whenever their voice sat more than 8 semitones from the tune's
// middle note (a verse well under the chorus, the first voice coming in, a
// second mic) every note on the strip moved an octave, the ones already
// drawn too, and moved back when the voice did. The learned notes were
// restless as well: in the tunes kept on the owner's Mac (December 2026)
// about 43 % of the notes are under 0.15 s, most of them alone, and about
// 3 % sit an octave away from the notes round them, where the tracker heard
// the voice at half or double its pitch.
//
// Now:
//   - A learned tune is tidied each time it is used (`KaraokeTune.calmed`),
//     never on disk, so the listens kept stay as heard: a short note an
//     octave from the notes round it is moved back among them, a scrap that
//     touches a neighbour near its pitch joins it, two pieces of one note
//     split by a breath are one again, and a scrap with nothing near it goes.
//   - The strip draws the tune in one register for the song
//     (`KaraokeGuideRegister`): where it is written, until the singers have
//     clearly sung it an octave away (seconds of singing on its notes in the
//     other octave, recent singing counting most, well ahead of the octave
//     drawn), and then only from the next phrase not on the strip yet. A
//     note's octave depends on nothing but when it starts, so a note once
//     drawn never moves, after a skip back too. Never note by note.
//   - The note window takes the notes ahead into account as well as the
//     voices (`KaraokeViewFollow.step(_:dt:guide:)`), so they stay in view
//     while nobody sings, and the tune no longer has to move to the window.
//   - Pitch still folds octaves out (`KaraokeMelody.foldedCents`): whatever
//     octave someone sings in, they are judged fairly. Only the drawing keeps
//     to one register.
// Tuned on made-up singing only: real singing under Sing may want other
// thresholds.

/// Which octave the song's tune is drawn in: one for the song, moved only
/// when the singing has clearly been in another, and then only from a phrase
/// not shown yet. Pure; the model feeds it what the mics sang.
struct KaraokeGuideRegister: Equatable {
    /// A sung point counts for an octave when it is this near (semitones) to
    /// the tune's note there, moved by that octave. Anything further is off
    /// the tune and says nothing about the register.
    static let near = 1.5
    /// A sung point is set against the tune's notes this near it in time (s):
    /// singers come in a little early or late.
    static let slack = 0.12
    /// Each octave's support (seconds of singing on the tune in it) halves
    /// in this long, so recent singing counts most.
    static let halfLife = 8.0
    /// Another octave is drawn once it has this much support (s)...
    static let evidence = 3.0
    /// ...and this many times the support of the octave drawn now.
    static let lead = 3.0
    /// The tune is never drawn further than this (octaves) from where it is written.
    static let reach = 2
    /// A phrase begins after a rest this long (s) in the tune.
    static let phraseRest = 0.45
    /// With no such rest this soon after the first note not shown (s), the
    /// move comes at that note.
    static let phraseLook = 8.0

    /// From song time `from` on, notes are drawn `octave` octaves away from
    /// where they are written.
    struct Change: Equatable {
        var from: Double
        var octave: Int
    }

    /// In time order.
    private(set) var changes: [Change] = []
    /// Each octave's support (s, fading).
    private(set) var support: [Int: Double] = [:]
    /// The song time the support was last faded to.
    private var faded: Double?

    /// The octave the next notes shown are drawn in.
    var latest: Int { changes.last?.octave ?? 0 }

    /// The octave a note starting at `start` (song s) is drawn in.
    func octave(at start: Double) -> Int {
        changes.last { $0.from <= start + 1e-9 }?.octave ?? 0
    }

    /// Takes in what the mics sang (song s and MIDI), up to song time `time`,
    /// against the tune's notes as written (in time order).
    mutating func hear(_ sung: [(time: Double, midi: Double)], until time: Double, notes: [KaraokeTuneNote]) {
        if let faded, time > faded {
            // A skip ahead fades no more than a half-life of singing would;
            // a skip back fades nothing, and fading goes on from there.
            let elapsed = min(time - faded, Self.halfLife)
            let keep = pow(0.5, elapsed / Self.halfLife)
            for key in support.keys { support[key, default: 0] *= keep }
        }
        faded = time
        for point in sung {
            guard let octave = Self.octave(of: point.midi, at: point.time, notes: notes) else { continue }
            support[octave, default: 0] += KaraokePitch.hopSeconds
        }
    }

    /// The octave a sung note is in against the tune near `time`, or nil
    /// when it is near no note of the tune in any octave within `reach`.
    static func octave(of midi: Double, at time: Double, notes: [KaraokeTuneNote]) -> Int? {
        var low = 0, high = notes.count
        // The first note that could still be sounding at `time − slack`.
        while low < high {
            let mid = (low + high) / 2
            if notes[mid].start < time - slack - 30 { low = mid + 1 } else { high = mid }
        }
        var best: (octave: Int, off: Double)?
        var index = low
        while index < notes.count, notes[index].start <= time + slack {
            let note = notes[index]
            index += 1
            guard note.end >= time - slack else { continue }
            let octaves = ((midi - note.midi) / 12).rounded()
            let off = abs(midi - note.midi - 12 * octaves)
            guard off <= near, abs(octaves) <= Double(reach) else { continue }
            if best.map({ off < $0.off }) ?? true { best = (Int(octaves), off) }
        }
        return best?.octave
    }

    /// Moves the register when another octave has clearly been sung: from
    /// `from` on (the first phrase not on the strip yet). Returns whether it moved.
    @discardableResult
    mutating func settle(from: Double) -> Bool {
        let drawn = latest
        // The best supported octave; on a tie, the one nearer as written.
        var best: (key: Int, value: Double)?
        for key in support.keys.sorted(by: { (a: Int, b: Int) -> Bool in abs(a) < abs(b) || (abs(a) == abs(b) && a < b) }) {
            let value: Double = support[key] ?? 0
            if best.map({ value > $0.value }) ?? true { best = (key, value) }
        }
        let drawnSupport: Double = support[drawn] ?? 0
        guard let best, best.key != drawn, best.value >= Self.evidence, best.value >= Self.lead * drawnSupport else { return false }
        changes.removeAll { $0.from >= from }
        if octave(at: from) == best.key { return false }
        changes.append(Change(from: from, octave: best.key))
        return true
    }

    /// The same, for a guide moved `seconds` later (the lyrics' offset
    /// settling): its moves go with its notes.
    func shifted(by seconds: Double) -> KaraokeGuideRegister {
        var moved = self
        moved.changes = changes.map { Change(from: $0.from + seconds, octave: $0.octave) }
        return moved
    }

    /// Where a move may come: the start of the first phrase that begins at
    /// or after `time`, or of the first note then when no phrase begins soon.
    static func nextPhrase(in notes: [KaraokeTuneNote], from time: Double) -> Double {
        guard let first = notes.firstIndex(where: { $0.start >= time }) else { return time }
        var index = first
        while index < notes.count, notes[index].start <= notes[first].start + phraseLook {
            if index == 0 || notes[index].start - notes[index - 1].end >= phraseRest { return notes[index].start }
            index += 1
        }
        return notes[first].start
    }
}

// MARK: - A learned tune, tidied for use

extension KaraokeTune {
    /// A note this short (s) is a scrap.
    static let scrap = 0.12
    /// Octave slips: a note up to `slipLongest` s long whose pitch is at least
    /// `slipFar` semitones from the notes within `slipContext` s of it, and
    /// within `slipNear` of them once moved by whole octaves, is moved. The
    /// notes round it must last twice as long as it does.
    static let slipContext = 2.5
    static let slipFar = 9.0
    static let slipNear = 4.0
    static let slipLongest = 0.6
    /// A scrap this near (s) to a neighbour within `scrapJoins` semitones of
    /// it joins that neighbour.
    static let scrapTouches = 0.06
    static let scrapJoins = 1.5
    /// Two notes on one lane this near (s) are one note, and so are two
    /// within `nearPitch` semitones of each other up to `closeGap` s apart:
    /// a held note the gate lost a moment of.
    static let breath = 0.12
    static let closeGap = 0.25
    static let nearPitch = 0.5
    /// A scrap with no other note this near (s) is left out. On the tunes
    /// kept on the owner's Mac (December 2026) the tidying leaves out about
    /// 6 % of the notes and 1.3 % of the tune's time, and moves about 4 % of
    /// the notes back an octave; neighbours an octave or more apart fall
    /// from 1,145 to 493.
    static let scrapAlone = 0.3

    /// A learned tune as the strip and Pitch use it (`calm`); a chart as it is.
    func calmed() -> KaraokeTune {
        guard source == .learned else { return self }
        var tune = self
        tune.notes = Self.calm(notes)
        return tune
    }

    /// The notes with octave slips moved back, scraps joined to their
    /// neighbours or left out, and one note split by a breath made one.
    static func calm(_ heard: [KaraokeTuneNote]) -> [KaraokeTuneNote] {
        let notes = withoutSlips(heard.sorted { $0.start < $1.start })
        var joined: [KaraokeTuneNote] = []
        for note in notes {
            guard let last = joined.last else { joined.append(note); continue }
            let gap = note.start - last.end
            let lastLength = last.end - last.start, length = note.end - note.start
            let sameLane = gap <= breath && last.midi.rounded() == note.midi.rounded()
            if sameLane || (gap <= closeGap && abs(note.midi - last.midi) <= nearPitch) {
                let total = max(1e-9, lastLength + length)
                let midi = (last.midi * lastLength + note.midi * length) / total
                joined[joined.count - 1] = KaraokeTuneNote(start: last.start, end: max(last.end, note.end), midi: midi)
            } else if length < scrap, gap <= scrapTouches, abs(note.midi - last.midi) <= scrapJoins {
                joined[joined.count - 1].end = max(last.end, note.end)
            } else if lastLength < scrap, gap <= scrapTouches, abs(note.midi - last.midi) <= scrapJoins {
                joined[joined.count - 1] = KaraokeTuneNote(start: last.start, end: note.end, midi: note.midi)
            } else {
                joined.append(note)
            }
        }
        return joined.indices.compactMap { index -> KaraokeTuneNote? in
            let note = joined[index]
            guard note.end - note.start < scrap else { return note }
            let before = index > 0 ? note.start - joined[index - 1].end : .infinity
            let after = index + 1 < joined.count ? joined[index + 1].start - note.end : .infinity
            return min(before, after) <= scrapAlone ? note : nil
        }
    }

    // MARK: Phrases on the strip

    /// A sung word is drawn as one note when the tune covers this much of it...
    static let wordCover = 0.3
    /// ...and what was heard in it stays within this many semitones (more:
    /// a run on one syllable, drawn as heard). Parts this long (s) or more count.
    static let wordStep = 1.0
    static let wordPart = 0.08
    /// Notes of one pitch this near (s) are one bar; what is left of a note
    /// beside a word under `sliver` s goes.
    static let phraseJoin = 0.25
    static let sliver = 0.06

    /// A learned tune as the strip draws it: phrases rather than a scatter
    /// of short bars. Each sung word (`words`, from word-timed lines only)
    /// that the tune covers well enough is one note across the word at the
    /// median pitch heard in it, as UltraStar charts are written and as
    /// ROSVOT and SOME place notes on word boundaries; and notes of one pitch
    /// in a row are one bar. Worked out once for a song, over all of it, so
    /// nothing drawn ever moves (`KaraokeGuideRegister`). Only for drawing:
    /// Pitch judges by the notes as heard (`calmed`).
    static func phrased(_ heard: [KaraokeTuneNote], words: [ClosedRange<Double>]) -> [KaraokeTuneNote] {
        let notes = heard.sorted { $0.start < $1.start }
        var made: [KaraokeTuneNote] = []
        var claimed: [ClosedRange<Double>] = []
        var low = 0
        for word in words.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let length = word.upperBound - word.lowerBound
            guard length > 0 else { continue }
            if let last = claimed.last, last.upperBound > word.lowerBound { continue }
            while low < notes.count, notes[low].end <= word.lowerBound { low += 1 }
            var pieces: [(midi: Double, weight: Double)] = []
            var index = low
            while index < notes.count, notes[index].start < word.upperBound {
                let overlap = min(notes[index].end, word.upperBound) - max(notes[index].start, word.lowerBound)
                if overlap > 0 { pieces.append((notes[index].midi, overlap)) }
                index += 1
            }
            let covered = pieces.reduce(0) { $0 + $1.weight }
            guard covered >= wordCover * length, let middle = weightedMedian(pieces) else { continue }
            let parts = pieces.filter { $0.weight >= wordPart }.map(\.midi)
            if let high = parts.max(), let lowest = parts.min(), high - lowest > wordStep { continue }
            made.append(KaraokeTuneNote(start: word.lowerBound, end: word.upperBound, midi: middle))
            claimed.append(word)
        }
        // What is left of the notes outside the words drawn as notes.
        var claim = 0
        for note in notes {
            var from = note.start
            while claim < claimed.count, claimed[claim].upperBound <= note.start { claim += 1 }
            var k = claim
            while k < claimed.count, claimed[k].lowerBound < note.end {
                if claimed[k].lowerBound - from >= sliver {
                    made.append(KaraokeTuneNote(start: from, end: claimed[k].lowerBound, midi: note.midi))
                }
                from = max(from, claimed[k].upperBound)
                k += 1
            }
            if note.end - from >= sliver { made.append(KaraokeTuneNote(start: from, end: note.end, midi: note.midi)) }
        }
        made.sort { $0.start < $1.start }
        var bars: [KaraokeTuneNote] = []
        for note in made {
            if let last = bars.last, note.start - last.end <= phraseJoin, last.midi.rounded() == note.midi.rounded() {
                let lastLength = last.end - last.start, length = note.end - note.start
                let midi = (last.midi * lastLength + note.midi * length) / max(1e-9, lastLength + length)
                bars[bars.count - 1] = KaraokeTuneNote(start: last.start, end: max(last.end, note.end), midi: midi)
            } else {
                bars.append(note)
            }
        }
        return bars
    }

    /// The word-timed words of `song` (s), for `phrased`.
    static func timedWords(_ song: KaraokeScoringSong) -> [ClosedRange<Double>] {
        song.words.filter { song.lines.indices.contains($0.line) && song.lines[$0.line].wordTimed && $0.end > $0.start }
            .map { $0.start...$0.end }
    }

    /// Short notes an octave away from the notes round them moved back.
    private static func withoutSlips(_ notes: [KaraokeTuneNote]) -> [KaraokeTuneNote] {
        var moved = notes
        for index in notes.indices {
            let note = notes[index]
            let length = note.end - note.start
            guard length <= slipLongest else { continue }
            var around: [(midi: Double, weight: Double)] = []
            var other = index - 1
            while other >= 0, notes[other].start >= note.start - slipContext - 30 {
                if notes[other].end >= note.start - slipContext {
                    around.append((notes[other].midi, notes[other].end - notes[other].start))
                }
                other -= 1
            }
            other = index + 1
            while other < notes.count, notes[other].start <= note.end + slipContext {
                around.append((notes[other].midi, notes[other].end - notes[other].start))
                other += 1
            }
            let weight = around.reduce(0) { $0 + $1.weight }
            guard around.count >= 2, weight >= 2 * length, let middle = weightedMedian(around) else { continue }
            let away = note.midi - middle
            guard abs(away) >= slipFar else { continue }
            let octaves = (away / 12).rounded()
            let back = note.midi - 12 * octaves
            if octaves != 0, abs(back - middle) <= slipNear { moved[index].midi = back }
        }
        return moved
    }

    /// The pitch half the weight lies under.
    private static func weightedMedian(_ values: [(midi: Double, weight: Double)]) -> Double? {
        let sorted = values.sorted { $0.midi < $1.midi }
        let total = sorted.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return nil }
        var running = 0.0
        for value in sorted {
            running += value.weight
            if running >= total / 2 { return value.midi }
        }
        return sorted.last?.midi
    }
}
