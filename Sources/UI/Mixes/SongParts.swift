import Foundation

/// What part of a song a line belongs to, as far as its words and their times tell.
enum SongPart: String, Equatable, Sendable {
    case verse
    /// The lines that lead up to a chorus.
    case build
    case chorus
    /// What is sung once, between two choruses late in the song.
    case bridge
}

/// Finds a song's parts from its lyrics alone: no source says which lines are
/// the chorus. The chorus is what comes back, at least two lines of it at a
/// time and a while later: a line said twice in a row is no chorus. Pauses
/// only help: going by them alone takes whole songs for one chorus.
enum SongParts {
    /// So long after it was last sung a line has come back.
    static let away = 15.0
    /// A silence this long ends a part.
    static let rest = 4.0

    /// One for each line, whatever it is: a line that is not sung has the next sung one's.
    static func of(_ lines: [LyricsFetcher.Line]) -> [SongPart] {
        let rows = lines.indices.filter { sung(lines[$0]) }
        var parts = [SongPart](repeating: .verse, count: lines.count)
        guard rows.count >= 6 else { return parts }
        let keys = rows.map { TextThread.normalised(lines[$0].text) }, visits = visits(rows.map { lines[$0].start }, keys)
        func gap(_ i: Int) -> Double { i + 1 < rows.count ? lines[rows[i + 1]].start - ended(lines[rows[i]]) : .infinity }

        // Runs of lines that come back.
        var runs: [Range<Int>] = [], from: Int?
        for i in rows.indices {
            if visits[i] >= 2 { from = from ?? i }
            guard let start = from, visits[i] < 2 || gap(i) >= rest || i == rows.count - 1 else { continue }
            runs.append(start..<(visits[i] >= 2 ? i + 1 : i)); from = nil
        }
        // One line that was changed does not break a chorus in two.
        for r in runs.indices.reversed().dropLast() where runs[r].lowerBound - runs[r - 1].upperBound == 1 && gap(runs[r - 1].upperBound - 1) < rest && gap(runs[r - 1].upperBound) < rest {
            runs[r - 1] = runs[r - 1].lowerBound..<runs[r].upperBound; runs.remove(at: r)
        }
        runs.removeAll { $0.count < 2 }
        // What leads into it may come back too, but not every time: the chorus is what is sung most often.
        var built: [Range<Int>] = []
        runs = runs.map { run in
            let most = run.map { visits[$0] }.max() ?? 0, first = run.first { visits[$0] == most } ?? run.lowerBound
            guard first > run.lowerBound, run.upperBound - first >= 2 else { return run }
            built.append(max(run.lowerBound, first - 4)..<first)
            return first..<run.upperBound
        }
        // A song that is all refrain has none.
        if runs.reduce(0, { $0 + $1.count }) * 10 > rows.count * 7 {
            let most = visits.max() ?? 0
            runs = runs.filter { run in run.contains { visits[$0] == most } }
            if runs.reduce(0, { $0 + $1.count }) * 10 > rows.count * 7 { return parts }
        }
        guard !runs.isEmpty else { return parts }

        var found = [SongPart](repeating: .verse, count: rows.count)
        for run in runs { for i in run { found[i] = .chorus } }
        for run in built { for i in run where found[i] == .verse { found[i] = .build } }
        for (r, run) in runs.enumerated() {
            let floor = r > 0 ? runs[r - 1].upperBound : 0
            // What is sung once between the second chorus and a later one.
            if r >= 2 { for i in floor..<run.lowerBound where visits[i] < 2 { found[i] = .bridge } }
            // The last two lines before a chorus lead into it, where there are lines enough before them.
            guard run.lowerBound - floor >= 4, found[run.lowerBound - 1] != .build else { continue }
            for i in stride(from: run.lowerBound - 1, through: run.lowerBound - 2, by: -1) {
                guard gap(i) < 2.5 else { break }
                found[i] = .build
            }
        }
        var next = found.last ?? .verse
        for row in lines.indices.reversed() {
            if let i = rows.firstIndex(of: row) { next = found[i] }
            parts[row] = next
        }
        return parts
    }

    /// The sung lines that begin another part than the one before. (What leads into a chorus belongs to what is before it here.)
    static func begin(_ lines: [LyricsFetcher.Line]) -> Set<Int> {
        let rows = lines.indices.filter { sung(lines[$0]) }
        var parts = of(lines)
        for (row, before) in zip(rows.dropFirst(), rows) where parts[row] == .build { parts[row] = parts[before] }
        return Set(zip(rows, rows.dropFirst()).filter { parts[$0] != parts[$1] }.map(\.1))
    }

    static func sung(_ line: LyricsFetcher.Line) -> Bool { !line.isInstrumental && line.credit != true && !line.words.isEmpty }
    /// When a line has been sung. Where the source timed only its start, its end is no more than the next
    /// line's start: then as long as so many words take.
    static func ended(_ line: LyricsFetcher.Line) -> Double {
        let end = max(line.start, line.words.last?.end ?? line.start)
        return line.wordTimed ? end : min(end, line.start + 0.6 + 0.42 * Double(line.words.count))
    }

    /// How many times each line's words are sung, a while apart.
    private static func visits(_ starts: [Double], _ keys: [String]) -> [Int] {
        var last: [String: Double] = [:], count: [String: Int] = [:]
        for (start, key) in zip(starts, keys) where !key.isEmpty {
            if let before = last[key], start - before < away { continue }
            last[key] = start; count[key, default: 0] += 1
        }
        return keys.map { count[$0] ?? 0 }
    }
}
