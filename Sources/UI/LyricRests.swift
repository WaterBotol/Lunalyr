import Foundation

/// The breaks of a song as lines of it: three dots, sung through the whole of the break like one held note.
///
/// The owner, 28 Dec 2026: "go back to the three dots… They're supposed to be unobtrusive and not hinder visual clarity", and later
/// that day "i still want the instrumentals to be nicely integrated within a layout and treated as a lyric basically". So no layout
/// has a break to draw: it gets one more line, brings it on, fills it with the song's colour and goes on to the next line as it does
/// with any other. Only its size is its own (`PosterRoom.forRest`, `restSize(_:)`).
enum LyricRests {
    /// One word, for the layouts of moving type (`PosterLayout`), so that no layout sets the dots under one another or shows one of them alone.
    static let mark = "•••"
    /// The layouts that set word after word as text, each its own way (Road's rush up it, Torque's are wrung into place, the wheel
    /// and the drum turn to theirs), get a word for each: one arrives with every third of the break, as words do.
    static let dot = "•"
    static func words(from start: Double, to end: Double, apart: Bool) -> [LyricsFetcher.Word] {
        guard apart else { return [LyricsFetcher.Word(text: mark, start: start, end: end)] }
        let each = (end - start) / 3
        return (0..<3).map { LyricsFetcher.Word(text: dot, start: start + each * Double($0), end: start + each * Double($0 + 1)) }
    }
    /// After the voice has gone, and before it is back: the line before is read to its end, the next one has its own way in.
    static let after = 0.5, ahead = 0.5
    /// How long the last one lasts where the song's length is not known.
    static let unknown = 6.0
    /// The share of a line's size it has, in the layouts that size theirs by the type.
    static func restSize(_ layout: LyricComposition) -> CGFloat {
        switch layout {
        case .scattered: 0.95
        case .spoken: 0.68
        default: 0.42
        }
    }

    /// A song with its breaks in it, and where each of its lines was: a break has the line's before it (the first, the one's after it).
    struct Song: Equatable {
        var lines: [LyricsFetcher.Line]
        var rows: [Int]
        /// `lines` as they are given.
        static func plain(_ lines: [LyricsFetcher.Line]) -> Song { Song(lines: lines, rows: Array(lines.indices)) }
        func isRest(_ row: Int) -> Bool { lines.indices.contains(row) && lines[row].isRest }
        /// What was kept by a line's number, by its new one.
        func moved<Value>(_ kept: [Int: Value]) -> [Int: Value] {
            guard !kept.isEmpty else { return kept }
            var result: [Int: Value] = [:]
            for (row, old) in rows.enumerated() where !lines[row].isRest { result[row] = kept[old] }
            return result
        }
        /// With the dots of each break as the layout it is in has them.
        func set(_ layout: (Int) -> LyricComposition) -> Song {
            var song = self
            for row in lines.indices where lines[row].isRest { song.lines[row].words = LyricRests.words(from: lines[row].start, to: lines[row].end, apart: !layout(row).isPoster) }
            return song
        }
        func moved(_ kept: Set<Int>) -> Set<Int> { kept.isEmpty ? kept : Set(rows.indices.filter { !lines[$0].isRest && kept.contains(rows[$0]) }) }
    }

    /// `windows`: when singing is heard (`LyricsViewModel.vocalWindows`). `duration`: the song's, 0 where it is not known.
    static func woven(_ lines: [LyricsFetcher.Line], windows: [VCVocalWindow], duration: Double) -> Song {
        var gaps: [(from: Double, to: Double?)] = [], heard = 0.0
        for window in windows {
            if window.start - heard >= LyricPhraseRuns.breakGap { gaps.append((heard, window.start)) }
            heard = max(heard, window.end)
        }
        if !windows.isEmpty, duration <= 0 || duration - heard >= LyricPhraseRuns.breakGap { gaps.append((heard, nil)) }
        guard !gaps.isEmpty else { return .plain(lines) }
        var song = Song(lines: [], rows: []), gap = 0
        func sung(_ line: LyricsFetcher.Line) -> Bool { !line.isInstrumental && line.credit != true && !line.words.isEmpty }
        func rest(_ gap: (from: Double, to: Double?), beside row: Int) {
            let start = gap.from + after, end = gap.to.map { $0 - ahead } ?? (duration > 0 ? duration - ahead : start + unknown)
            guard end > start + 0.4 else { return }
            var line = LyricsFetcher.Line(start: start, end: end, text: mark, words: words(from: start, to: end, apart: false), isInstrumental: false, wordTimed: lines[row].wordTimed)
            line.part = lines[row].part
            song.lines.append(line); song.rows.append(row)
        }
        var last: Int?
        for (row, line) in lines.enumerated() {
            if sung(line) {
                let onset = line.wordTimed ? line.words.map(\.start).min() ?? line.start : line.start
                while gap < gaps.count, let to = gaps[gap].to, to <= onset + 0.001 { rest(gaps[gap], beside: last ?? row); gap += 1 }
                last = row
            } else if line.credit != true, gaps.contains(where: { line.start >= $0.from - 0.05 && line.start < $0.to ?? .infinity }) {
                // (A mark for a break has no words to show, and stood between the dots and the line they hand over to.)
                continue
            }
            song.lines.append(line); song.rows.append(row)
        }
        if gap < gaps.count, let last { rest(gaps[gaps.count - 1], beside: last) }
        return song
    }
}

extension LyricsFetcher.Line {
    /// It is a break, not sung (`LyricRests`).
    var isRest: Bool { text == LyricRests.mark }
}

extension LyricMixPlan {
    /// The same plan for the song with its breaks in it: a break is in the layout of the line before it.
    func woven(_ song: LyricRests.Song) -> LyricMixPlan {
        func moved<Value>(_ kept: [Value]) -> [Value] { kept.isEmpty ? kept : song.rows.map { kept[min($0, kept.count - 1)] } }
        var plan = LyricMixPlan(mix: mix, type: type, paints: paints, layouts: moved(layouts), parts: moved(parts), seams: song.moved(seams), turn: turn)
        plan.places = moved(places)
        return plan
    }
}
