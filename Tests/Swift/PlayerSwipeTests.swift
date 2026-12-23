import AppKit
import XCTest
@testable import VersoCustom

/// Two fingers up or down on the desktop player change the song.
@MainActor
final class PlayerSwipeTests: XCTestCase {
    private func read(_ moves: [(up: CGFloat, across: CGFloat)], with reader: inout PlayerSwipeReader) -> [PlayerSwipeReader.Step] {
        [reader.read(up: 0, across: 0, began: true, ended: false, rolling: false)]
            + moves.map { reader.read(up: $0.up, across: $0.across, began: false, ended: false, rolling: false) }
            + [reader.read(up: 0, across: 0, began: false, ended: true, rolling: false)]
    }
    private func skips(_ steps: [PlayerSwipeReader.Step]) -> [Bool] {
        steps.compactMap { if case .skip(let forward) = $0 { return forward } else { return nil } }
    }

    func testUpIsTheNextSongAndDownTheLast() {
        var reader = PlayerSwipeReader()
        XCTAssertEqual(skips(read(Array(repeating: (12, 1), count: 6), with: &reader)), [true])
        XCTAssertEqual(skips(read(Array(repeating: (-12, 1), count: 6), with: &reader)), [false])
    }

    func testOneSwipeIsOneSong() {
        var reader = PlayerSwipeReader()
        XCTAssertEqual(skips(read(Array(repeating: (30, 0), count: 40), with: &reader)), [true])
        // What it rolls on with afterwards is nothing.
        for _ in 0..<60 { XCTAssertEqual(reader.read(up: 40, across: 0, began: false, ended: false, rolling: true), .ignored) }
        XCTAssertEqual(reader.read(up: 90, across: 0, began: false, ended: false, rolling: false), .ignored, "no swipe has begun")
    }

    func testABrushOrASidewaysSwipeChangesNothing() {
        var reader = PlayerSwipeReader()
        XCTAssertEqual(skips(read([(20, 0), (20, 0), (-30, 0)], with: &reader)), [])
        XCTAssertEqual(skips(read(Array(repeating: (12, 40), count: 10), with: &reader)), [])
    }

    func testTheCardGivesALittle() {
        XCTAssertEqual(PlayerSwipe.give(0), 0)
        XCTAssertLessThan(PlayerSwipe.give(500), 16)
        XCTAssertEqual(PlayerSwipe.give(-30), -PlayerSwipe.give(30))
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
                + (try (0..<8).map { _ in PlayerSwipe.shared.take(try event(y, phase: 2), on: display) })
                + [PlayerSwipe.shared.take(try event(0, phase: 4), on: display)]
        }
        XCTAssertTrue(try swipe(12).allSatisfy { $0 })
        XCTAssertTrue(try swipe(-12).allSatisfy { $0 })
        XCTAssertEqual(skipped.count, 2)
        XCTAssertNotEqual(skipped.first, skipped.last, "one each way")
        XCTAssertEqual(PlayerSwipe.shared.lean, 0, "the card is back in its place")
        takes = false
        XCTAssertFalse(try swipe(12).contains(true), "a list scrolls as ever")
        XCTAssertFalse(PlayerSwipe.shared.take(try event(3, phase: 0), on: display), "a mouse's wheel is no swipe")
        XCTAssertEqual(skipped.count, 2)
    }
}
