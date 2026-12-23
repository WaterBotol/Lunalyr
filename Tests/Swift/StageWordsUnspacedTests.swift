import XCTest
@testable import VersoCustom

/// Stage layouts set an unspaced line (Japanese, Chinese) by its real
/// words, and Hinge opens it over several pages as it does English.
@MainActor
final class StageWordsUnspacedTests: XCTestCase {
    private func timed(_ pieces: [String], step: Double = 0.2) -> [LyricsFetcher.Word] {
        pieces.enumerated().map { LyricsFetcher.Word(text: $1, start: 1 + Double($0) * step, end: 1 + Double($0) * step + step * 0.9) }
    }

    private func runs(_ text: String) -> [StageRun] {
        let words = timed(Array(text).map(String.init))
        return StageRun.make(words, glue: LyricRuns.glue(words, in: text))
    }

    func testJapaneseRunsAreWordsNotThreeCharacterPieces() {
        let made = runs("思い描いた未来の自分にはなれなかった").map(\.text)
        XCTAssertEqual(made.joined(), "思い描いた未来の自分にはなれなかった")
        // No word cut in half: 未来 and 自分 each sit inside one run.
        XCTAssertTrue(made.contains { $0.contains("未来") })
        XCTAssertTrue(made.contains { $0.contains("自分") })
        XCTAssertTrue(made.allSatisfy { $0.count <= StageRun.unspacedWordLimit })
    }

    func testChineseRunsKeepTheirWords() {
        let made = runs("我想要和你一起看星星直到天亮").map(\.text)
        XCTAssertTrue(made.contains { $0.contains("星星") })
        XCTAssertTrue(made.contains { $0.contains("天亮") })
    }

    func testHingeOpensAnUnspacedLineOverSeveralPages() {
        for line in ["思い描いた未来の自分にはなれなかった", "我想要和你一起看星星直到天亮"] {
            let phrasing = StagePhrases.phrasing(runs(line))
            XCTAssertGreaterThanOrEqual(StageLyricView.hingePages(phrasing).count, 2, line)
            XCTAssertTrue(phrasing.phrases.allSatisfy { $0.runs.count <= StagePhrases.unspacedMaxRuns }, line)
        }
    }

    func testEnglishPhrasingIsUnchanged() {
        let text = "I can see the future that I pictured in my head"
        let words = timed(text.split(separator: " ").map { String($0) + " " }, step: 0.3)
        let phrasing = StagePhrases.phrasing(StageRun.make(words, glue: LyricRuns.glue(words, in: text)))
        XCTAssertEqual(phrasing.phrases.map(\.runs.count), [3, 4, 4])
    }

    /// The word an action belongs to plays it, in every layout that parts a
    /// line into runs of its own: planned on the unparted line, its first
    /// word did (the owner, 24 Dec 2026).
    func testTheActionWordItselfActsInALineWithoutSpaces() {
        let actions = ActionWordsPreviewTests.actionList
        for (text, wanted) in [("君と踊りたい夜の駅", "踊"), ("窓の外で星が踊る夜を見ていた", "踊"), ("我想和你一起跳舞直到天亮", "跳舞")] {
            let words = timed(Array(text).map(String.init))
            let line = LyricsFetcher.Line(start: 1, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
            let drawn = StageRun.make(words, glue: LyricLayer.GlueParting.none.glue(line: line, words: words))
            for composition in LyricComposition.allCases where composition.fillsStage {
                let plan = WordAccentPlan.make(words: words, glue: LyricLayer.GlueParting(marking: composition).glue(line: line, words: words),
                                               symbols: nil, actions: actions)
                let acting = drawn.filter { plan[$0.parts.first?.source]?.action != nil }
                XCTAssertEqual(acting.count, 1, "\(composition) \(text)")
                XCTAssertTrue(acting.first?.text.contains(wanted) == true, "\(composition) \(text): \(acting.map(\.text))")
            }
            // Scattered and Echo mark the runs they draw, as before.
            for composition in [LyricComposition.scattered, .echo] {
                XCTAssertEqual(LyricLayer.GlueParting(marking: composition), .longRuns)
                let plan = WordAccentPlan.make(words: words, glue: LyricLayer.GlueParting(marking: composition).glue(line: line, words: words),
                                               symbols: nil, actions: actions)
                let ranges = LyricRuns.ranges(LyricLayer.GlueParting(composition).glue(line: line, words: words), count: words.count)
                let acting = ranges.filter { plan[words[$0.lowerBound].presentationID]?.action != nil }
                XCTAssertEqual(acting.count, 1, "\(composition) \(text)")
                XCTAssertTrue(acting.first.map { words[$0].map(\.text).joined() }?.contains(wanted) == true, "\(composition) \(text)")
            }
        }
        XCTAssertEqual(LyricLayer.GlueParting(marking: .textMessages), LyricLayer.GlueParting.none)
    }

    /// English lines are marked as they always were.
    func testSpacedLinesAreMarkedByTheSameRuns() {
        let text = "Paper boats are dancing in the rain"
        let words = timed(text.split(separator: " ").map(String.init))
        let line = LyricsFetcher.Line(start: 1, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
        XCTAssertEqual(LyricLayer.GlueParting(marking: .hinge).glue(line: line, words: words), LyricLayer.GlueParting.none.glue(line: line, words: words))
    }
}
