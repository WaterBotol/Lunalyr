import XCTest
@testable import VersoCustom

/// A quickly sung action word plays the same motion faster (`LivelyAction.pace`).
final class ActionPaceTests: XCTestCase {
    func testHeldWordsKeepTheirPace() {
        for action in WordAction.allCases {
            for hold in [1.1, 1.2, 1.6, 2.5, 4.0] {
                XCTAssertEqual(LivelyAction.pace(action, hold: hold), 1, "\(action) held \(hold) s")
            }
        }
    }

    func testQuickWordsFitTheirTime() {
        for action in WordAction.allCases {
            let pace = LivelyAction.pace(action, hold: 0.25)
            XCTAssertGreaterThanOrEqual(pace, 1)
            let run = LivelyAction.duration(action, hold: 0.25) / pace
            // At most the longest floor over its cap (Bleed 2.4 s / 2.2).
            XCTAssertLessThanOrEqual(run, 1.2, "\(action) runs \(run) s for a 0.25 s word")
        }
        XCTAssertEqual(LivelyAction.duration(.dissolve, hold: 0.25) / LivelyAction.pace(.dissolve, hold: 0.25), 2.3 / 2.2, accuracy: 1e-9)
        XCTAssertEqual(LivelyAction.duration(.hop, hold: 0.25) / LivelyAction.pace(.hop, hold: 0.25), 0.75, accuracy: 1e-9)
    }

    func testRatesThatWouldStrobeAreCapped() {
        XCTAssertEqual(LivelyAction.pace(.spin, hold: 0.2), 1.5, accuracy: 1e-9)
        XCTAssertEqual(LivelyAction.pace(.flicker, hold: 0.2), 1.4, accuracy: 1e-9)
        XCTAssertEqual(LivelyAction.pace(.shatter, hold: 0.2), 1.2, accuracy: 1e-9)
        for action in [WordAction.shake, .pulse, .glitch] {
            XCTAssertEqual(LivelyAction.pace(action, hold: 0.2), 1, "\(action)")
        }
    }

    /// Never slower than today and never past its cap, at any hold. (Spin's
    /// two-turn version, from 0.9 s, may start a touch faster than the
    /// one-turn version just below it.)
    func testPaceStaysWithinItsCap() {
        let quickest = Dictionary(uniqueKeysWithValues: WordAction.allCases.map { ($0, LivelyAction.pace($0, hold: 0.2)) })
        for action in WordAction.allCases {
            for step in 0...120 {
                let pace = LivelyAction.pace(action, hold: Double(step) * 0.02)
                XCTAssertGreaterThanOrEqual(pace, 1, "\(action)")
                XCTAssertLessThanOrEqual(pace, max(quickest[action]!, 1.2) + 1e-9, "\(action)")
            }
        }
    }

    /// The motion still starts at rest and ends at rest: the clock is only scaled.
    func testSpedUpMotionEndsAtRest() {
        for action in WordAction.allCases where action != .hide {
            let hold = 0.25
            let run = LivelyAction.duration(action, hold: hold) / LivelyAction.pace(action, hold: hold)
            let d = LivelyAction.duration(action, hold: hold)
            let a = LivelyAction.intensity(amount: 1, hold: hold)
            let end = LivelyPose.make(action, t: (run - 0.001) * LivelyAction.pace(action, hold: hold), duration: d,
                                      intensity: a, hold: hold)
            XCTAssertEqual(end.dx, 0, accuracy: 0.02, "\(action)")
            XCTAssertEqual(end.dy, 0, accuracy: 0.02, "\(action)")
        }
    }
}
