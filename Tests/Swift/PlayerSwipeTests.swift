import AppKit
import XCTest
@testable import VersoCustom

/// Two fingers up or down on the desktop player change the song.
@MainActor
final class PlayerSwipeTests: XCTestCase {
    /// A swipe of these moves, one every 120th of a second, let go after `held`.
    private func swipe(_ moves: [(up: CGFloat, across: CGFloat)], held: Double = 0.008) -> PlayerSwipeReader.Step {
        var reader = PlayerSwipeReader(), time = 10.0
        XCTAssertEqual(reader.read(up: 0, across: 0, at: time, began: true), .ignored)
        for move in moves {
            time += 1.0 / 120
            _ = reader.read(up: move.up, across: move.across, at: time)
        }
        let end = reader.read(up: 0, across: 0, at: time + held, ended: true)
        // What it rolls on with afterwards is nothing, nor what has no beginning.
        XCTAssertEqual(reader.read(up: 40, across: 0, at: time + 0.1, rolling: true), .ignored)
        XCTAssertEqual(reader.read(up: 90, across: 0, at: time + 0.2), .ignored)
        return end
    }
    private func way(_ step: PlayerSwipeReader.Step) -> Bool? {
        if case .thrown(let pace?) = step { return pace > 0 } else { return nil }
    }

    func testUpIsTheNextSongAndDownTheLast() {
        XCTAssertEqual(way(swipe(Array(repeating: (12, 1), count: 10))), true)
        XCTAssertEqual(way(swipe(Array(repeating: (-12, 1), count: 10))), false)
    }

    /// As in the app switcher: a short flick goes, a card carried far goes
    /// however slowly, one held a little way up goes back, and so does one
    /// brought back down before letting go.
    func testLettingGoSettlesIt() {
        XCTAssertEqual(way(swipe(Array(repeating: (9, 0), count: 5))), true, "a flick")
        XCTAssertEqual(way(swipe(Array(repeating: (2, 0), count: 60), held: 0.4)), true, "carried")
        XCTAssertEqual(swipe(Array(repeating: (9, 0), count: 5), held: 0.4), .thrown(nil), "held, then let go")
        XCTAssertEqual(swipe(Array(repeating: (10, 0), count: 14) + Array(repeating: (-9, 0), count: 8)), .thrown(nil), "brought back")
        XCTAssertEqual(swipe([(4, 0), (4, 0), (3, 0)]), .thrown(nil), "a brush")
        XCTAssertEqual(swipe(Array(repeating: (12, 40), count: 10)), .thrown(nil), "sideways")
    }

    func testTheCardGoesWithTheFingers() {
        XCTAssertEqual(PlayerSwipe.held(0), .init())
        XCTAssertEqual(PlayerSwipe.held(140), .init(y: -140), "up, a point for a point")
        let back = PlayerSwipe.held(-400)
        XCTAssertEqual(back.y, 0)
        XCTAssertGreaterThan(back.behind, 0.7, "down, it draws back among the songs to come"); XCTAssertLessThan(back.behind, 1)
    }

    /// Real scroll events, as a trackpad sends them, through to the player.
    func testScrollEventsReachThePlayer() throws {
        let display: CGDirectDisplayID = 987_654
        var skipped: [Bool] = [], takes = true
        PlayerKeyboard.shared.register(.init(
            scrub: ScrubController(displayID: display), playPause: {}, track: { skipped.append($0) }, focusSearch: {}, clearSearch: { false },
            hasResults: { false }, moveSelection: { _ in }, playSelection: {}, takesSwipes: { takes }), for: display)
        defer { PlayerKeyboard.shared.unregister(display) }
        func event(_ y: Int32, phase: Int64) throws -> NSEvent {
            let scroll = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: 0, wheel3: 0))
            scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            return try XCTUnwrap(NSEvent(cgEvent: scroll))
        }
        func swipe(_ y: Int32) throws -> [Bool] {
            [PlayerSwipe.shared.take(try event(0, phase: 1), on: display)]
                + (try (0..<12).map { _ in PlayerSwipe.shared.take(try event(y, phase: 2), on: display) })
                + [PlayerSwipe.shared.take(try event(0, phase: 4), on: display)]
        }
        XCTAssertTrue(try swipe(12).allSatisfy { $0 })
        XCTAssertTrue(try swipe(-12).allSatisfy { $0 })
        XCTAssertEqual(skipped.count, 2)
        XCTAssertNotEqual(skipped.first, skipped.last, "one each way")
        XCTAssertEqual(PlayerSwipe.shared.pose.behind, 1, "out of the way of the song before")
        XCTAssertTrue(PlayerSwipe.shared.holdsSleeves)
        // The song changes, and it comes in on the card.
        PlayerSwipe.shared.songChanged(on: display)
        let home = expectation(description: "home")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            home.fulfill()
        }
        wait(for: [home], timeout: 5)
        XCTAssertEqual(PlayerSwipe.shared.pose, .init(), "the card is back in its place")
        XCTAssertFalse(PlayerSwipe.shared.holdsSleeves)
        takes = false
        XCTAssertFalse(try swipe(12).contains(true), "a list scrolls as ever")
        XCTAssertFalse(PlayerSwipe.shared.take(try event(3, phase: 0), on: display), "a mouse's wheel is no swipe")
        XCTAssertEqual(skipped.count, 2)
    }
}
