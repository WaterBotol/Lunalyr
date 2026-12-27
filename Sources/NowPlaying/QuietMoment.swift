import Foundation
import os

/// A moment with nothing travelling across the screen, for work on the
/// graphics chip that can wait for one.
///
/// Learning a song's tune takes its voice out of eight seconds of it at a
/// time, on the chip that draws: a third of a second on a fast Mac, and frames
/// came late meanwhile (measured 26 Dec 2026: five times as many). Nothing
/// needs a piece before the song is over, so it is done in a break of the
/// singing, where a late frame shows on nothing.
final class QuietMoment: @unchecked Sendable {
    static let shared = QuietMoment()

    /// Nothing has moved for this long (s).
    static let still = 0.15
    /// How long a piece waits for such a moment before it is done anyway (s).
    static let patience = 45.0

    private let moved = OSAllocatedUnfairLock(initialState: -Double.infinity)

    /// Told with every lyric frame in which something comes, goes or is sung.
    func moves(at time: Double = ProcessInfo.processInfo.systemUptime) { moved.withLock { $0 = max($0, time) } }

    func isQuiet(at time: Double = ProcessInfo.processInfo.systemUptime) -> Bool { time - moved.withLock { $0 } > Self.still }

    /// Holds the calling thread (never the main one) until then.
    func wait(upTo patience: Double = QuietMoment.patience) {
        let end = ProcessInfo.processInfo.systemUptime + patience
        while !isQuiet(), ProcessInfo.processInfo.systemUptime < end { Thread.sleep(forTimeInterval: 0.1) }
    }
}
