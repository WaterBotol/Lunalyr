import XCTest
@testable import VersoCustom

final class WordActionRoomTests: XCTestCase {
    private func room(_ action: WordAction, amount: Double = 1, backwards: Bool = false, symbol: Bool = false) -> LivelyRoom {
        LivelyRoom.measure(action, count: 5, hold: 0.9, amount: amount, rightToLeft: backwards, symbol: symbol)
    }

    /// The words beside an action word are clear of it.
    func testRoomIsLeftForWhatAnActionTakes() {
        for action in WordAction.allCases {
            let kept = room(action)
            for side in [kept.before, kept.after] {
                XCTAssertGreaterThanOrEqual(side, 0, action.rawValue)
                XCTAssertLessThanOrEqual(side, CGFloat(LivelyRoom.most), action.rawValue)
            }
        }
        for action in [WordAction.grow, .stretch, .wave] {
            XCTAssertGreaterThan(room(action).before, room(.dark).before + 0.05, action.rawValue)
            XCTAssertGreaterThan(room(action).before, room(action, amount: 0.2).before, "less at a lower strength")
        }
        XCTAssertGreaterThan(room(.grow, symbol: true).before, room(.grow).before, "its symbol grows with it")
        XCTAssertEqual(room(.free), .none); XCTAssertEqual(room(.hide), .none)
        // Rush dashes the way the line reads.
        XCTAssertGreaterThan(room(.rush).after, room(.rush).before)
        XCTAssertGreaterThan(room(.rush, backwards: true).before, room(.rush, backwards: true).after)
    }

    /// Hide is out of sight for a moment only, Free is whole again soon.
    func testHideAndFreeCanBeRead() {
        for hold in [0.3, 0.9, 1.6, 2.5] {
            let D = LivelyAction.duration(.hide, hold: hold)
            let depths = stride(from: 0, to: D, by: 1.0 / 60).map { LivelyAction.hideDepth($0, duration: D, intensity: 1) }
            XCTAssertLessThan(Double(depths.filter { $0 > 0.8 }.count) / 60, 0.6, "hold \(hold)")
            XCTAssertGreaterThan(depths.max()!, 1.3, "it does hide")
            let F = LivelyAction.duration(.free, hold: hold)
            let letters = (0..<6).map { LetterPlace(x: Double($0) - 2.5, width: 1, along: Double($0) / 5, index: $0) }
            let poses = LivelyLetters.poses(.free, t: 1.85, duration: F, intensity: 1, hold: hold, steady: 1, letters: letters, seed: 7, rightToLeft: false)
            XCTAssertTrue(poses.allSatisfy { $0.opacity > 0.95 }, "hold \(hold)")
        }
    }
}
