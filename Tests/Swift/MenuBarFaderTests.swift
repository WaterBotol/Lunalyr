import XCTest
@testable import VersoCustom

/// Fading macOS's own menu bar on one display. A stand-in for the window
/// server: no test touches the real menu bar.
@MainActor
final class MenuBarFaderTests: XCTestCase {
    private var spaces: [CGDirectDisplayID: UInt64] = [1: 10, 2: 20]
    /// What the window server was last told of each Space; nil once handed back.
    private var told: [UInt64: Double] = [:]
    private var calls = 0

    private func fader() -> MenuBarFader {
        MenuBarFader(MenuBarStrength(space: { self.spaces[$0] }, set: { space, value in self.told[space] = value; self.calls += 1 }))
    }

    func testOneDisplaysBarGoesAndTheOtherStays() throws {
        let fader = fader()
        fader.hide([2], reduceMotion: false, now: 100)
        XCTAssertEqual(told, [20: 1], "it starts from where it is")
        fader.step(now: 100 + MenuBarCoverMotion.cover / 2)
        XCTAssertEqual(try XCTUnwrap(told[20]), 0.5, accuracy: 0.001)
        fader.step(now: 101)
        XCTAssertEqual(told, [20: 0], "the other display was never touched")
        XCTAssertEqual(fader.displays, [2])
    }

    func testItComesBackFromWhereItWasAndIsHandedBack() throws {
        let fader = fader()
        var returned = 0
        fader.returned = { returned += 1 }
        fader.hide([1], reduceMotion: false, now: 0)
        fader.hide([], reduceMotion: false, now: MenuBarCoverMotion.cover / 2)
        XCTAssertEqual(try XCTUnwrap(told[10]), 0.5, accuracy: 0.001, "no jump")
        fader.step(now: MenuBarCoverMotion.cover / 2 + MenuBarCoverMotion.reveal / 2)
        XCTAssertGreaterThan(try XCTUnwrap(told[10]), 0.75, "back at once")
        XCTAssertEqual(returned, 0); XCTAssertEqual(fader.displays, [1], "still on its way")
        fader.step(now: 1)
        XCTAssertNil(told[10], "macOS has it back"); XCTAssertEqual(returned, 1); XCTAssertEqual(fader.displays, [])
        let before = calls
        fader.step(now: 2); fader.hide([], reduceMotion: false, now: 3)
        XCTAssertEqual(calls, before, "nothing more to say")
    }

    func testItFollowsADisplayToAnotherSpace() {
        let fader = fader()
        fader.hide([1], reduceMotion: false, now: 0)
        fader.step(now: 1)
        spaces[1] = 11
        fader.hide([1], reduceMotion: false, now: 2)
        XCTAssertEqual(told, [11: 1], "the Space left behind has its menu bar back")
        fader.step(now: 3)
        XCTAssertEqual(told, [11: 0])
    }

    func testADisplayWithNoSpaceIsLeftAlone() {
        let fader = fader()
        fader.hide([7], reduceMotion: false, now: 0)
        XCTAssertEqual(calls, 0); XCTAssertEqual(fader.displays, [])
    }

    func testReduceMotionIsShorter() {
        let fader = fader()
        fader.hide([1], reduceMotion: true, now: 0)
        fader.step(now: MenuBarCoverMotion.reduced)
        XCTAssertEqual(told, [10: 0])
    }

    func testEachWayRunsOneWay() {
        for hiding in [true, false] {
            let fade = MenuBarFade(from: hiding ? 1 : 0, hiding: hiding, start: 0, duration: 0.4)
            let values = stride(from: 0.0, through: 0.5, by: 0.01).map { fade.value(at: $0) }
            for (a, b) in zip(values, values.dropFirst()) { XCTAssertTrue(hiding ? b <= a : b >= a) }
            XCTAssertEqual(values.last, hiding ? 0 : 1)
        }
    }
}
