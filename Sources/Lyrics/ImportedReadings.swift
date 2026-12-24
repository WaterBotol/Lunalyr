import Foundation

/// A reading file (`.roma.lrc`) imported on Romanisation, laid onto the
/// lyrics it reads by time.
enum ImportedReadings {
    /// A reading file (`.roma.lrc`), timed
    /// like the lyrics. A line takes the row stamped nearest it, within
    /// 0.18 s, unless that row is an instrumental break.
    static func attachingReadings(_ text: String, to lines: [LyricsFetcher.Line], duration: Double) -> [LyricsFetcher.Line] {
        let readings = Companion(LyricsFetcher.parseLRC(text, trackDuration: duration))
        return lines.map { line in
            var result = line
            if let reading = readings.row(at: line.start), !reading.isInstrumental { result.romanization = reading.text }
            return result
        }
    }
    /// The rows of a companion file, sorted once by time, so each lyric line
    /// finds its row by binary search: a file of many thousands of rows costs
    /// a moment rather than minutes on every lookup and folder change.
    struct Companion {
        let rows: [LyricsFetcher.Line]
        init(_ rows: [LyricsFetcher.Line]) {
            // In file order where two rows share a time, as a scan would find them.
            self.rows = rows.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
        }
        /// The row stamped nearest `time`, within 0.18 s; the earlier row on a
        /// tie, and the first of rows that share a time.
        func row(at time: Double) -> LyricsFetcher.Line? {
            index(at: time).map { rows[$0] }
        }

        func index(at time: Double) -> Int? {
            let after = first(atOrAfter: time)
            var nearest = after > 0 ? first(atOrAfter: rows[after - 1].start) : nil
            if after < rows.count, nearest.map({ abs(rows[after].start - time) < abs(rows[$0].start - time) }) ?? true {
                nearest = after
            }
            guard let nearest, abs(rows[nearest].start - time) <= 0.18 else { return nil }
            return nearest
        }
        /// The index of the first row stamped at or after `time`.
        private func first(atOrAfter time: Double) -> Int {
            var low = 0, high = rows.count
            while low < high {
                let middle = (low + high) / 2
                if rows[middle].start < time { low = middle + 1 } else { high = middle }
            }
            return low
        }
    }
}
