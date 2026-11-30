import XCTest
@testable import VersoCustom

/// Backing vocals on their own lane with their own countdown (Stage, Neon):
/// the owner's pick, "B · own lane", 1 Dec 2026.
final class KaraokeBackingLaneTests: XCTestCase {
    static func line(_ start: Double, _ tokens: [String], backing: [String] = [], gap: Double = 0.2) -> LyricsFetcher.Line {
        var words: [LyricsFetcher.Word] = []
        var t = start
        for token in tokens { words.append(.init(text: token, start: t, end: t + 0.4)); t += 0.4 }
        t += gap
        for (index, token) in backing.enumerated() {
            var text = token
            if index == 0 { text = "(" + text }
            if index == backing.count - 1 { text += ")" }
            words.append(.init(text: text, start: t, end: t + 0.5)); t += 0.5
        }
        let text = words.map(\.text).joined(separator: " ")
        return LyricsFetcher.Line(start: start, end: t + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    func testBackingWordsGoToTheLaneWithTheirOwnCountdown() throws {
        let lines = [Self.line(10, ["Calling", "out", "your", "name"], backing: ["calling", "out"]),
                     Self.line(15, ["Every", "night", "the", "same"])]
        let schedule = KaraokeSchedule(lines: lines)
        let item = try XCTUnwrap(schedule.lane.items.first)
        XCTAssertEqual(schedule.lane.items.count, 1)
        XCTAssertEqual(item.line, 0)
        XCTAssertEqual(item.text, "calling out")
        XCTAssertEqual(item.start, 11.8, accuracy: 1e-9, "after the lead's four words and the gap")
        XCTAssertEqual(item.appear, item.start - KaraokeBackingLane.lead, accuracy: 1e-9)
        XCTAssertEqual(KaraokeBackingLane.presence(item, at: item.appear - 0.1), 0)
        XCTAssertEqual(KaraokeBackingLane.presence(item, at: item.start), 1)
        XCTAssertEqual(KaraokeBackingLane.count(item, at: item.start - 2.5)?.number, 3)
        XCTAssertEqual(KaraokeBackingLane.count(item, at: item.start - 1.5)?.number, 2)
        XCTAssertEqual(KaraokeBackingLane.count(item, at: item.start - 0.5)?.number, 1)
        XCTAssertNil(KaraokeBackingLane.count(item, at: item.start + 0.5), "gone once it starts")
        XCTAssertTrue(schedule.moves(at: item.start - 2.5, look: .stage), "the count ticks at every frame")
        XCTAssertTrue(schedule.moves(at: item.appear, look: .neon))
    }

    func testALineOfOnlyBackingWordsStaysInItsRow() {
        let lines = [Self.line(10, ["Calling", "out"]), Self.line(13, [], backing: ["ooh", "ooh"], gap: 0)]
        let schedule = KaraokeSchedule(lines: lines)
        XCTAssertTrue(schedule.lane.items.isEmpty)
        XCTAssertEqual(schedule.entries.count, 2, "still a line of its own in the rows")
    }

    func testOneBackingLineAtATimeTheNextWaitsForTheOneBefore() throws {
        let lines = [Self.line(10, ["One"], backing: ["a", "b"]), Self.line(11.6, ["Two"], backing: ["c"])]
        let lane = KaraokeSchedule(lines: lines).lane
        XCTAssertEqual(lane.items.count, 2)
        let first = lane.items[0], second = lane.items[1]
        XCTAssertGreaterThanOrEqual(second.appear, first.end + KaraokeBackingLane.swap - 1e-9,
                                    "never over the line before while it is sung")
        XCTAssertTrue(first.replaced)
        XCTAssertEqual(first.leave, second.appear, accuracy: 1e-9)
        // Under a second's notice: no countdown, the line just comes in.
        XCTAssertLessThan(second.start - second.appear, 1)
        XCTAssertNil(KaraokeBackingLane.count(second, at: second.start - 0.3))
    }

    func testScrollAndTextMessagesKeepTheirBackingUnderTheLine() {
        XCTAssertTrue(KaraokeLook.stage.hasBackingLane)
        XCTAssertTrue(KaraokeLook.neon.hasBackingLane)
        XCTAssertTrue(KaraokeLook.band.hasBackingLane, "the owner's look")
        XCTAssertGreaterThan(KaraokeBackingLane.rise(.band), KaraokeBackingLane.rise(.stage),
                             "above Band's centred verse badge")
        XCTAssertFalse(KaraokeLook.scroll.hasBackingLane)
        XCTAssertFalse(KaraokeLook.textMessages.hasBackingLane)
    }
}
