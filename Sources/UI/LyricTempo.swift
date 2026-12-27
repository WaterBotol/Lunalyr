import Foundation
import os
import SwiftUI

/// How fast a layout's moves play, set for each layout and for each word entrance under Advanced (the owner, 28 Dec 2026).
///
/// A layout is drawn from nothing but the times of its words and the song's own time. So it is given both multiplied by its
/// speed: at 2 it sees a song half as quick, and that is played to it twice as fast. Every spring, hand-over and page goes
/// at that speed, all of them together, and a word still lands exactly as it is sung.
enum LyricTempo {
    static let range = 0.5...2.0, step = 0.05
    /// A stored speed as it is used: within `range`, and 1 for anything that is not a number.
    static func kept(_ speed: Double?) -> Double {
        guard let speed, speed.isFinite else { return 1 }
        let held = min(range.upperBound, max(range.lowerBound, speed))
        return abs(held - 1) < 0.001 ? 1 : held
    }

    /// The time an entrance is at, for a word that began at `onset`: as the song's until then, and at its own speed from there.
    static func entering(_ time: Double, from onset: Double, speed: Double) -> Double {
        speed == 1 || time <= onset ? time : onset + (time - onset) * speed
    }

    // A word's colour, side and entrance are drawn by lot from when it is sung (`TimedWordKey.visualSeed`): they must be the
    // same at every speed, or the whole screen would be dealt anew with every step of the slider. So a time that has been
    // multiplied is marked as one, in digits far below a millionth of a second, and what it was is kept.
    private static let digits: UInt64 = 0xFFF, mark: UInt64 = 0xB5A
    /// What a song's times were, by what they are now: kept as long as the song is (`Song`).
    fileprivate final class Table: Sendable {
        let were: [UInt64: UInt64], speed: Double
        init(_ were: [UInt64: UInt64], speed: Double) { self.were = were; self.speed = speed }
    }
    private struct Known { weak var table: Table? }
    private static let known = OSAllocatedUnfairLock(uncheckedState: [Known]())

    static func scaled(_ time: Double, by speed: Double) -> Double {
        guard speed != 1, time.isFinite, time != 0 else { return time }
        return Double(bitPattern: ((time * speed).bitPattern & ~digits) | mark)
    }

    /// The time in the song that `time` is of: itself, but for one that was multiplied.
    static func original(_ time: Double) -> Double {
        let bits = time.bitPattern
        guard bits & digits == mark else { return time }
        return known.withLockUnchecked { known in known.lazy.compactMap { $0.table?.were[bits] }.first }.map { Double(bitPattern: $0) } ?? time
    }

    /// What the times of a song were multiplied by, told by one of them.
    static func speed(of time: Double?) -> Double {
        guard let bits = time?.bitPattern, bits & digits == mark else { return 1 }
        return known.withLockUnchecked { known in known.lazy.compactMap { $0.table }.first { $0.were[bits] != nil }?.speed } ?? 1
    }

    /// A song as a layout has it that plays at `speed`.
    struct Song {
        let lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]]
        let speed: Double
        private let table: Table?
        private let of: (lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]])

        init(_ lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]], speed: Double) {
            of = (lines, romanized)
            self.speed = speed
            guard speed != 1 else { table = nil; self.lines = lines; self.romanized = romanized; return }
            var were: [UInt64: UInt64] = [:]
            func set(_ time: inout Double) {
                let now = LyricTempo.scaled(time, by: speed)
                were[now.bitPattern] = time.bitPattern
                time = now
            }
            func set(_ words: inout [LyricsFetcher.Word]) {
                for i in words.indices { set(&words[i].start); set(&words[i].end) }
            }
            var lines = lines, romanized = romanized
            for i in lines.indices { set(&lines[i].start); set(&lines[i].end); set(&lines[i].words) }
            for row in Array(romanized.keys) { set(&romanized[row]!) }
            self.lines = lines; self.romanized = romanized
            let table = Table(were, speed: speed)
            self.table = table
            LyricTempo.known.withLockUnchecked { known in known.removeAll { $0.table == nil }; known.insert(Known(table: table), at: 0) }
        }

        func isOf(_ lines: [LyricsFetcher.Line], _ romanized: [Int: [LyricsFetcher.Word]], _ speed: Double) -> Bool {
            self.speed == speed && of.lines == lines && of.romanized == romanized
        }
    }
}

private struct LyricTempoKey: EnvironmentKey { static let defaultValue = 1.0 }
extension EnvironmentValues {
    /// The speed of the clock the words are drawn by: what is told in real seconds is multiplied by it.
    var lyricTempo: Double {
        get { self[LyricTempoKey.self] }
        set { self[LyricTempoKey.self] = newValue }
    }
}
