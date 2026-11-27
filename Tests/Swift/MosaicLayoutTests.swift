import XCTest
@testable import VersoCustom

/// Mosaic's colour bar card: its pale panel waits for the word before it.
final class MosaicLayoutTests: XCTestCase {
    typealias Word = LyricsFetcher.Word

    /// A line at `step` a word, its sung times a little under the step.
    private func line(_ texts: [String], step: Double) -> [StageRun] {
        let words: [Word] = texts.enumerated().map { (index: Int, text: String) -> Word in
            let start: Double = 1 + Double(index) * step
            return Word(text: text, start: start, end: start + step * 0.85)
        }
        return StageRun.make(words, glue: [Bool](repeating: false, count: words.count))
    }

    private func previousSettle(_ runs: [StageRun], index: Int, at time: Double, speed: Double) -> Double {
        let ranks = StageLyricView.ranks(runs, at: time, speed: speed, seed: 3, reduceMotion: false)
        return StageLyricView.glide(min(ranks[index - 1], 1.2) / 1.2)
    }

    /// The pale panel is not laid over the word before while that word is
    /// still big where the card goes (it read as white text on a light grey
    /// card), and is in full by the time the bar has wiped across, at an
    /// ordinary pace and a fast one.
    func testBarPanelWaitsForTheWordBefore() {
        for speed in [1.0, 1.5, 2.0, 3.0] {
            let step: Double = 0.62 / speed
            let runs = line(["we", "keep", "dreaming", "under"], step: step)
            let run = runs[1]
            let barStart: Double = run.start - StageMotion.lead
            let wipeEnd: Double = barStart + 0.32 / speed
            var t: Double = barStart - 0.05
            while t <= wipeEnd + 0.3 {
                let settle = previousSettle(runs, index: 1, at: t, speed: speed)
                let panel = StageMotion.mosaicBarPanelOpacity(at: t, barStart: barStart, previousSettle: settle)
                if settle <= StageMotion.mosaicBarPanelClear.lowerBound {
                    XCTAssertEqual(panel, 0, accuracy: 1e-9, "pace \(speed), t \(t): the word before is still in place")
                }
                if t >= wipeEnd + 0.08 {
                    XCTAssertGreaterThan(panel, 0.99, "pace \(speed), t \(t): in full once the bar is across")
                }
                t += 1.0 / 240
            }
        }
    }

    /// A line's first word has no word before it: its panel arrives with
    /// the bar, as before.
    func testFirstBarPanelIsNotHeld() {
        let barStart = 1.0
        for t in stride(from: 0.9, through: 1.4, by: 0.01) {
            let own = StageLyricView.glide((t - barStart) / StageMotion.mosaicBarPanel)
            XCTAssertEqual(StageMotion.mosaicBarPanelOpacity(at: t, barStart: barStart, previousSettle: nil), own, accuracy: 1e-12)
        }
        XCTAssertEqual(StageMotion.mosaicBarPanelOpacity(at: 2, barStart: barStart, previousSettle: 1), 1, accuracy: 1e-12)
    }
}
