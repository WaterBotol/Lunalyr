import XCTest
@testable import VersoCustom

final class BackingVocalsTests: XCTestCase {
    private func words(_ pieces: [(String, Double)]) -> [LyricsFetcher.Word] {
        pieces.map { LyricsFetcher.Word(text: $0.0, start: $0.1, end: $0.1 + 0.3) }
    }

    func testBracketedWordsAreLiftedOutOfTheLead() {
        let line = words([("Hold", 1), ("me", 1.3), ("(oh", 1.6), ("oh)", 1.9), ("tonight", 2.2)])
        let split = BackingVocals.split(line, glue: [false, false, false, false, false])
        XCTAssertEqual(split.main.map(\.text), ["Hold", "me", "tonight"])
        XCTAssertEqual(split.backing.map(\.text), ["oh oh"])
        XCTAssertEqual(split.backing[0].start, 1.6, accuracy: 0.001)
        XCTAssertEqual(split.backing[0].end, 2.2, accuracy: 0.001)
        XCTAssertEqual(split.mainGlue.count, split.main.count)
    }

    func testASingleBracketedWordAndSeveralGroups() {
        let line = words([("(ooh)", 0), ("Stay", 0.4), ("(yeah)", 0.8), ("here", 1.2), ("(ha", 1.6), ("ha)", 1.9)])
        let split = BackingVocals.split(line, glue: Array(repeating: false, count: 6))
        XCTAssertEqual(split.main.map(\.text), ["Stay", "here"])
        XCTAssertEqual(split.backing.map(\.text), ["ooh", "yeah", "ha ha"])
    }

    func testALineWithNoBracketsIsUntouched() {
        let line = words([("Plain", 0), ("words", 0.4)])
        let split = BackingVocals.split(line, glue: [false, true])
        XCTAssertEqual(split.main, line)
        XCTAssertEqual(split.mainGlue, [false, true])
        XCTAssertTrue(split.backing.isEmpty)
    }

    func testAWordAfterALiftedGroupIsNotGluedToIt() {
        let line = words([("Go", 0), ("(oh)", 0.4), ("now", 0.8)])
        let split = BackingVocals.split(line, glue: [false, false, true])
        XCTAssertEqual(split.main.map(\.text), ["Go", "now"])
        XCTAssertEqual(split.mainGlue, [false, false])
    }

    func testAnUnclosedBracketTakesTheRestOfTheLine() {
        let line = words([("Stay", 0), ("(oh", 0.4), ("oh", 0.8)])
        let split = BackingVocals.split(line, glue: [false, false, false])
        XCTAssertEqual(split.main.map(\.text), ["Stay"])
        XCTAssertEqual(split.backing.map(\.text), ["oh oh"])
    }

    func testTheLayerEasesInHoldsAndLingersAfterAQuickSung() {
        let group = BackingVocals.Group(id: 0, text: "oh", start: 10, end: 10.2)
        XCTAssertEqual(BackingVocalLayer.level(of: group, at: 9.5), 0)
        XCTAssertGreaterThan(BackingVocalLayer.level(of: group, at: 10.2), 0)
        XCTAssertLessThan(BackingVocalLayer.level(of: group, at: 9.95), 1)
        XCTAssertEqual(BackingVocalLayer.level(of: group, at: 11.0), 1, "held past the 0.2 s it was sung")
        XCTAssertGreaterThan(BackingVocalLayer.level(of: group, at: 11.5), 0)
        XCTAssertEqual(BackingVocalLayer.level(of: group, at: 13), 0)
    }

    /// An ad-lib near a line's end is gone by the time its line is, never
    /// cut off at full strength as the line leaves the stage.
    func testAGroupNearTheLinesEndFadesWithTheLine() {
        let group = BackingVocals.Group(id: 0, text: "oh", start: 10, end: 10.2)
        let exit = 10.4, span = LyricPhraseTiming.exitSpan
        let timing = BackingVocalLayer.timing(of: group, lineExit: exit, exitSpan: span)
        XCTAssertLessThanOrEqual(timing.hold + timing.fade, exit + span + 1e-9)
        XCTAssertGreaterThanOrEqual(timing.hold, group.end, "never before it is sung out")
        XCTAssertEqual(BackingVocalLayer.level(of: group, at: exit + span, lineExit: exit, exitSpan: span), 0, accuracy: 1e-9)
        // With the line staying, the old linger stands.
        XCTAssertEqual(BackingVocalLayer.timing(of: group).fade, 0.9)
    }

    /// A short ad-lib whose line leaves before its fade-in is over: the
    /// level used to drop by up to a fifth in one frame, from the end of
    /// the fade-in into a fade-out already part-way through.
    func testAShortAdLibAtALinesEndNeverDropsInOneFrame() {
        for (end, exit) in [(10.2, 10.1), (10.15, 10.05), (10.6, 10.3), (12.0, Double.infinity)] {
            let group = BackingVocals.Group(id: 1, text: "(oh)", start: 10, end: end)
            let dt = 1.0 / 960
            var previous = BackingVocalLayer.level(of: group, at: 9.7, lineExit: exit, exitSpan: 0.7)
            var previousSpeed = 0.0
            for step in 1...2_400 {
                let time = 9.7 + Double(step) * dt
                let level = BackingVocalLayer.level(of: group, at: time, lineExit: exit, exitSpan: 0.7)
                XCTAssertLessThan(abs(level - previous), 0.012, "stepped at \(time) (ad-lib to \(end), exit \(exit))")
                let speed = (level - previous) / dt
                XCTAssertLessThan(abs(speed - previousSpeed), 1, "speed stepped at \(time) (ad-lib to \(end))")
                previous = level
                previousSpeed = speed
            }
        }
    }

    func testGroupsKeepTheirWordsWithoutBrackets() {
        let split = BackingVocals.split(words([("Go", 0), ("(oh", 0.4), ("oh)", 0.7), ("now", 1)]), glue: [false, false, false, false])
        XCTAssertEqual(split.backing[0].words.map(\.text), ["oh", "oh"])
        XCTAssertEqual(split.backing[0].words[1].start, 0.7, accuracy: 0.001)
        XCTAssertEqual(split.backing[0].glue.count, 2)
    }

    func testBackingWordsNeverAnimateInTheRollingLayouts() {
        for lead in [LyricComposition.spoken, .cascade, .cutout] {
            XCTAssertEqual(BackingVocals.style(forLead: lead, chosen: nil), .scattered, "\(lead)")
        }
        for lead in BackingVocals.choices {
            XCTAssertEqual(BackingVocals.style(forLead: lead, chosen: nil), lead)
        }
        XCTAssertEqual(BackingVocals.style(forLead: .cutout, chosen: .echo), .echo)
        XCTAssertFalse(BackingVocals.choices.contains { $0.arrivalOnly })
    }
}
