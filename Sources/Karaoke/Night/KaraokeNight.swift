import Foundation

// MARK: - Karaoke night: held notes, tonight's ranges, the night stats
//
// What the screen shows between songs (N1 · Columns, work/karaoke-mode-
// renders/round2/round2e/README.md §4): per singer, over the last 30 days,
// the best song score (and whether tonight beat it), the average and the
// number of songs, from the ranking's entries; and tonight's range on one
// shared scale, from the notes each mic held tonight. The ranges are kept
// in memory only, a few numbers per singer, and start over each night
// (when Karaoke is turned on). No audio is kept.

/// Note names: "C4" is MIDI 60, sharps as "♯".
enum KaraokeNoteName {
    static let letters = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    static func pitchClass(_ note: Int) -> Int { ((note % 12) + 12) % 12 }
    static func octave(_ note: Int) -> Int { Int((Double(note) / 12).rounded(.down)) - 1 }
    static func isSharp(_ note: Int) -> Bool { [1, 3, 6, 8, 10].contains(pitchClass(note)) }

    /// "G3", "C♯5".
    static func name(_ note: Int) -> String { letters[pitchClass(note)] + "\(octave(note))" }
    /// The nearest note's name for a fractional MIDI number.
    static func name(midi: Double) -> String { name(Int(midi.rounded())) }
}

// MARK: - Held notes

/// The notes a voice held: runs of voiced frames at least `minimum` long,
/// every frame within ±`band` semitones of the run's median, and not
/// wobbling (vibrato or a trill: the pitch turning back `wobbleTurns` times
/// by `wobbleCents` within `wobbleWindow`). A glide only goes one way, so it
/// never wobbles. The strip draws each as a bar on its note's lane; the
/// night keeps their lowest and highest note. Pure.
enum KaraokeHeldNotes {
    static let minimum = 0.12
    /// A bar keeps the lane it was first put on (once `minimum` long) until
    /// its median is this far (semitones) from it: a note held between two
    /// semitones doesn't flip from one to the other as it goes on.
    static let laneHold = 0.65
    static let band = 0.40
    static let wobbleWindow = 0.25
    static let wobbleCents = 15.0
    static let wobbleTurns = 2

    struct Bar: Equatable {
        var start: Double
        var end: Double
        /// The note it sits on (the run's median, rounded).
        var lane: Int
        /// Its first and last point in the trail it came from.
        var first: Int
        var last: Int
    }

    /// The held notes in a trail (oldest first).
    static func bars(_ trail: [KaraokeLiveState.Point]) -> [Bar] {
        let count = trail.count
        guard count > 1 else { return [] }
        let wobble = wobbling(trail)
        var bars: [Bar] = []
        var i = 0
        while i < count {
            guard let first = trail[i].midi, !wobble[i] else { i += 1; continue }
            var sorted = [first]
            var low = first, high = first
            var lane: Int?
            var j = i
            while j + 1 < count, let next = trail[j + 1].midi, !wobble[j + 1] {
                var candidate = sorted
                candidate.insert(next, at: candidate.firstIndex { $0 > next } ?? candidate.count)
                let median = candidate[candidate.count / 2]
                let lo = min(low, next), hi = max(high, next)
                guard hi - median <= band, median - lo <= band else { break }
                sorted = candidate
                low = lo
                high = hi
                j += 1
                if trail[j].time - trail[i].time >= minimum, lane.map({ abs(median - Double($0)) > laneHold }) ?? true {
                    lane = Int(median.rounded())
                }
            }
            if trail[j].time - trail[i].time >= minimum {
                bars.append(Bar(start: trail[i].time, end: trail[j].time, lane: lane ?? Int(sorted[sorted.count / 2].rounded()),
                                first: i, last: j))
                i = j + 1
            } else {
                i += 1
            }
        }
        return bars
    }

    /// Per point: whether the pitch is wobbling there.
    static func wobbling(_ trail: [KaraokeLiveState.Point]) -> [Bool] {
        let step = wobbleCents / 100
        var result = [Bool](repeating: false, count: trail.count)
        for k in trail.indices {
            guard trail[k].midi != nil else { continue }
            var from = k
            while from > 0, trail[from - 1].midi != nil, trail[k].time - trail[from - 1].time <= wobbleWindow { from -= 1 }
            var turns = 0, direction = 0
            var extreme = trail[from].midi ?? 0
            for point in trail[from...k] {
                guard let v = point.midi else { continue }
                switch direction {
                case 0:
                    if v - extreme >= step { direction = 1; extreme = v } else if extreme - v >= step { direction = -1; extreme = v }
                case 1:
                    if v > extreme { extreme = v } else if extreme - v >= step { turns += 1; direction = -1; extreme = v }
                default:
                    if v < extreme { extreme = v } else if v - extreme >= step { turns += 1; direction = 1; extreme = v }
                }
            }
            result[k] = turns >= wobbleTurns
        }
        return result
    }
}

// MARK: - Ranges

/// A singer's range: the lowest and highest note held.
struct KaraokeNoteRange: Equatable {
    var low: Int
    var high: Int

    init(low: Int, high: Int) {
        self.low = min(low, high)
        self.high = max(low, high)
    }

    init?(lanes: [Int]) {
        guard let low = lanes.min(), let high = lanes.max() else { return nil }
        self.init(low: low, high: high)
    }

    func union(_ other: KaraokeNoteRange?) -> KaraokeNoteRange {
        guard let other else { return self }
        return KaraokeNoteRange(low: min(low, other.low), high: max(high, other.high))
    }

    /// "C3–D4".
    var text: String { "\(KaraokeNoteName.name(low))–\(KaraokeNoteName.name(high))" }

    /// One scale for everyone: whole octaves (C to C) round every range,
    /// at least one octave; C3–C6 when nobody has a range.
    static func scale(_ ranges: [KaraokeNoteRange]) -> KaraokeNoteRange {
        guard let low = ranges.map(\.low).min(), let high = ranges.map(\.high).max() else {
            return KaraokeNoteRange(low: 48, high: 84)
        }
        let from = Int((Double(low) / 12).rounded(.down)) * 12
        var to = Int((Double(high) / 12).rounded(.up)) * 12
        if to <= from { to = from + 12 }
        return KaraokeNoteRange(low: from, high: to)
    }
}

/// Tonight's ranges: each mic's held notes this song (by `KaraokeMicPick.id`),
/// and, once a song's result says who sang, each singer's range tonight (by
/// name, as the ranking keeps them) and the mic they last sang on (their
/// colour). Pure, a few numbers per singer.
struct KaraokeNightRanges: Equatable {
    private(set) var song: [String: KaraokeNoteRange] = [:]
    private(set) var tonight: [String: KaraokeNoteRange] = [:]
    private(set) var micIndex: [String: Int] = [:]

    /// Takes the held notes in every mic's trail (each trail is the last
    /// few seconds, so seeing the same note twice changes nothing).
    mutating func observe(_ board: KaraokeLiveBoard) {
        for mic in board.mics {
            guard let held = KaraokeNoteRange(lanes: KaraokeHeldNotes.bars(mic.state.trail).map(\.lane)) else { continue }
            song[mic.id] = held.union(song[mic.id])
        }
    }

    /// The song's result: each mic that sang adds this song's range to its
    /// singer's. Committing the same result again changes nothing.
    mutating func commit(_ result: KaraokeSongResult) {
        for mic in result.singers {
            micIndex[mic.name] = mic.index
            if let held = song[mic.id] { tonight[mic.name] = held.union(tonight[mic.name]) }
        }
    }

    /// A new song: its mics start with no notes.
    mutating func beginSong() { song = [:] }

    /// A new night: everything starts over.
    mutating func startNight() { self = KaraokeNightRanges() }
}

// MARK: - The night stats

/// One singer's column.
struct KaraokeSingerNight: Equatable {
    var name: String
    /// The mic they sang on (its colour, `KaraokeMicSwatch`).
    var colourIndex: Int
    /// Songs they sang in the last 30 days, and tonight.
    var songs: Int
    var tonight: Int
    /// Their best song score of the 30 days, and when it was set.
    var best: Int
    var bestDate: Date
    /// Set tonight.
    var bestTonight: Bool
    /// Tonight beat their best from before tonight: that best.
    var upFrom: Int?
    /// The rounded mean of their song scores.
    var average: Int
    /// Tonight's range (nil: no held notes seen).
    var range: KaraokeNoteRange?
}

/// The night stats (N1 · Columns): what the screen shows between songs.
struct KaraokeNightStats: Equatable {
    /// Up to this many singers get a column.
    static let maxSingers = 4

    var date: Date
    var songsTonight: Int
    var singers: [KaraokeSingerNight]
    /// "Neon Harbour": the next song, when it is known.
    var upNext: String?
    /// The shared scale of everyone's range.
    var scale: KaraokeNoteRange

    /// The stats at `now`, or nil before the night's second song: from the
    /// ranking's entries (one per song, its one score and who sang) and
    /// tonight's ranges.
    static func make(entries: [KaraokeRankingEntry], now: Date, tonightSince: Date?, ranges: KaraokeNightRanges,
                     upNext: String?) -> KaraokeNightStats? {
        let kept = KaraokeRanking.ranked(KaraokeRanking.kept(entries, now: now))
        let tonight = kept.filter { KaraokeRanking.isTonight($0, since: tonightSince) }
        guard tonight.count > 1 else { return nil }
        // Tonight's singers, by the mic they sang on, then by first song.
        var names: [String] = []
        for entry in tonight.sorted(by: { $0.date < $1.date }) {
            for name in entry.singers where !name.isEmpty && !names.contains(name) { names.append(name) }
        }
        let order = names.enumerated().sorted { a, b in
            let ia = ranges.micIndex[a.element] ?? Int.max, ib = ranges.micIndex[b.element] ?? Int.max
            return ia != ib ? ia < ib : a.offset < b.offset
        }.map(\.element)
        // Each singer in their mic's colour; one not seen on a mic takes the
        // next colour no one else has.
        var used = Set(order.prefix(maxSingers).compactMap { ranges.micIndex[$0] })
        let singers = order.prefix(maxSingers).compactMap { name -> KaraokeSingerNight? in
            var colour = ranges.micIndex[name]
            if colour == nil {
                var next = 0
                while used.contains(next) { next += 1 }
                used.insert(next)
                colour = next
            }
            return singer(name, entries: kept, tonightSince: tonightSince, range: ranges.tonight[name],
                          colourIndex: colour ?? 0)
        }
        let trimmed = upNext?.trimmingCharacters(in: .whitespacesAndNewlines)
        return KaraokeNightStats(date: now, songsTonight: tonight.count, singers: singers,
                                 upNext: trimmed?.isEmpty == false ? trimmed : nil,
                                 scale: KaraokeNoteRange.scale(singers.compactMap(\.range)))
    }

    /// One singer's figures from `entries` (kept, best first).
    static func singer(_ name: String, entries: [KaraokeRankingEntry], tonightSince: Date?, range: KaraokeNoteRange?,
                       colourIndex: Int) -> KaraokeSingerNight? {
        let theirs = entries.filter { $0.singers.contains(name) }
        guard let best = theirs.first else { return nil }
        let tonight = theirs.filter { KaraokeRanking.isTonight($0, since: tonightSince) }
        let before = theirs.filter { !KaraokeRanking.isTonight($0, since: tonightSince) }
        let bestTonight = KaraokeRanking.isTonight(best, since: tonightSince)
        var upFrom: Int?
        if bestTonight, let earlier = before.map(\.score).max(), best.score > earlier { upFrom = earlier }
        let mean = Double(theirs.map(\.score).reduce(0, +)) / Double(theirs.count)
        return KaraokeSingerNight(name: name, colourIndex: colourIndex, songs: theirs.count, tonight: tonight.count,
                                  best: best.score, bestDate: best.date,
                                  bestTonight: bestTonight && (before.isEmpty || upFrom != nil),
                                  upFrom: upFrom, average: Int(mean.rounded(.toNearestOrAwayFromZero)), range: range)
    }

    // MARK: Words

    /// "Sunday 30 November".
    static func day(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter.string(from: date)
    }

    /// "Sat 22 Nov", as the ranking's rows date theirs.
    static func shortDay(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formatter.string(from: date)
    }

    /// "seven songs so far" (numbers spelled out to twenty).
    static func soFar(_ count: Int, locale: Locale = Locale(identifier: "en_GB")) -> String {
        let words: String
        if count <= 20 {
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .spellOut
            words = formatter.string(from: NSNumber(value: count)) ?? "\(count)"
        } else {
            words = "\(count)"
        }
        return "\(words) \(count == 1 ? "song" : "songs") so far"
    }

    /// "3 songs tonight".
    static func tonightLine(_ count: Int) -> String { "\(count) \(count == 1 ? "song" : "songs") tonight" }
}

// MARK: - The app's night

/// Tonight's ranges for the app: fed the live board and each song's result
/// by the karaoke layer, started over when a new night starts (Karaoke
/// turned on). In memory only.
@MainActor
final class KaraokeNight {
    static let shared = KaraokeNight()

    /// The live board is looked at this often (song s): each mic's trail
    /// holds 4 s, so nothing held is missed.
    static let observeEvery = 0.5

    private(set) var ranges = KaraokeNightRanges()
    private var since: Date?
    private var observedAt: Double?
    private var committed: KaraokeSongResult?

    func sync(tonightSince: Date?) {
        guard tonightSince != since else { return }
        since = tonightSince
        ranges.startNight()
        observedAt = nil
        committed = nil
    }

    func beginSong() {
        ranges.beginSong()
        observedAt = nil
        committed = nil
    }

    func observe(_ board: KaraokeLiveBoard) {
        let now = board.time
        if let last = observedAt, now >= last, now - last < Self.observeEvery { return }
        observedAt = now
        ranges.observe(board)
    }

    /// The song's result, with the board as it stood at the end (its last
    /// held notes count too).
    func commit(_ result: KaraokeSongResult?, board: KaraokeLiveBoard) {
        guard let result, result != committed else { return }
        committed = result
        ranges.observe(board)
        ranges.commit(result)
    }
}
