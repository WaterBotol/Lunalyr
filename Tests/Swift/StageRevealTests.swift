import SwiftUI
import XCTest
@testable import VersoCustom

/// Reveal sung words, the next-word preview and the entrances in Mosaic,
/// Portal, Hinge and Carousel, and the voice in Spoken, Cutout and Fable.
@MainActor
final class StageRevealTests: XCTestCase {
    private static let layouts: [LyricComposition] = [.mosaic, .portal, .hinge, .carousel]
    private static let words = ["paper", "lanterns", "over", "water"].enumerated().map { k, text in
        LyricsFetcher.Word(text: text, start: 1 + Double(k) * 0.6, end: 1 + Double(k) * 0.6 + 0.55)
    }

    private func line(_ layout: LyricComposition, reveals: Bool, previews: Bool, entrance: WordArrival, at time: Double) -> (StageLyricView, [StageRun]) {
        let settings = VersoCustom.Settings(defaults: LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.StageReveal"), notifications: NotificationCenter())
        settings.lyricComposition = layout
        settings.wordRevealByStyle[layout.rawValue] = reveals; settings.nextWordPreviewByStyle[layout.rawValue] = previews
        settings.wordArrivalByStyle[layout.rawValue] = entrance.rawValue
        let glue = Self.words.map { _ in false }
        let view = StageLyricView(words: Self.words, glue: glue, time: time, stageSize: CGSize(width: 1200, height: 700), baseSize: 60,
                                  mood: .neutral, composition: layout, seed: 3, settings: settings)
        return (view, StageRun.make(Self.words, glue: glue))
    }

    func testWhatIsThereBeforeItIsSung() {
        for layout in Self.layouts {
            // "lanterns" is being sung; "over" is next, "water" after it.
            func shown(_ index: Int, reveals: Bool, previews: Bool) -> Double {
                let (view, runs) = line(layout, reveals: reveals, previews: previews, entrance: .automatic, at: 2.0)
                return view.wordShown(index, of: runs, mode: view.wordByWord(runs), waiting: 0.5, size: 80).opacity
            }
            for index in 0..<4 { XCTAssertEqual(shown(index, reveals: false, previews: true), 1, "\(layout): the whole line is there") }
            XCTAssertEqual(shown(1, reveals: true, previews: false), 1, accuracy: 0.05)
            XCTAssertEqual(shown(2, reveals: true, previews: false), 0); XCTAssertEqual(shown(3, reveals: true, previews: false), 0)
            XCTAssertGreaterThan(shown(2, reveals: true, previews: true), 0.1, "\(layout): the next word waits")
            XCTAssertLessThan(shown(2, reveals: true, previews: true), 0.3)
            XCTAssertEqual(shown(3, reveals: true, previews: true), 0, "\(layout): and only that one")
        }
    }

    func testTheChosenEntranceIsMadeThere() throws {
        guard LivelyGlyphHook.lettersCanMove else { throw XCTSkip("whole words only") }
        for layout in Self.layouts {
            for entrance in [WordArrival.domino, .orbit, .slots, .cutoutFold] {
                let (view, runs) = line(layout, reveals: true, previews: true, entrance: entrance, at: 1.7)
                let shown = view.wordShown(1, of: runs, mode: view.wordByWord(runs), waiting: 0.5, size: 80)
                XCTAssertEqual(shown.letters?.style, entrance, "\(layout)"); XCTAssertGreaterThan(shown.letters?.ghost ?? 0, 0, "from its preview")
            }
            let (view, runs) = line(layout, reveals: true, previews: false, entrance: .pop, at: 1.62)
            let shown = view.wordShown(1, of: runs, mode: view.wordByWord(runs), waiting: 0.5, size: 80)
            XCTAssertNil(shown.letters); XCTAssertNotEqual(shown.pose?.scale ?? 1, 1, "Pop is the whole word's")
            let (own, all) = line(layout, reveals: true, previews: true, entrance: .automatic, at: 1.7)
            XCTAssertNil(own.wordShown(1, of: all, mode: own.wordByWord(all), waiting: 0.5, size: 80).letters)
        }
    }

    func testFablesNextWordWaits() {
        let runs = StageRun.make(Self.words, glue: Self.words.map { _ in false })
        func ghost(_ id: Int, _ reveals: Bool, _ previews: Bool) -> Double {
            StageLyricView.fableGhost(id, runs: runs, mode: .init(reveals: reveals, previews: previews, chosen: false), at: 2.0, lineTimed: false)
        }
        XCTAssertGreaterThan(ghost(2, true, true), 0.1); XCTAssertEqual(ghost(3, true, true), 0); XCTAssertEqual(ghost(2, true, false), 0)
        XCTAssertGreaterThan(ghost(3, false, false), 0.3); XCTAssertEqual(ghost(0, false, false), 0, "sung: its own word is there")
    }

    /// The voice starts from rest, never jumps, and leaves the letters at rest.
    func testTheVoiceIsSmoothAndEnds() {
        for manner in [LetterVoice.Manner.press, .jostle, .dance] {
            for length in [0.2, 0.5, 1.6] {
                func pose(_ age: Double) -> LetterEntrance.Pose {
                    LetterVoice(manner: manner, age: age, length: length, size: 80).pose(index: 1, share: 0.4)
                }
                var last = pose(-0.2)
                for step in 0...600 {
                    let now = pose(-0.2 + Double(step) / 120)
                    XCTAssertLessThan(abs(now.dy - last.dy), 0.04); XCTAssertLessThan(abs(now.sy - last.sy), 0.05); XCTAssertLessThan(abs(now.turn - last.turn), 3.5)
                    last = now
                }
                let before = pose(-0.2), after = pose(length + 3)
                XCTAssertEqual(before.dy, after.dy, accuracy: 0.002); XCTAssertEqual(before.turn, after.turn, accuracy: 0.05); XCTAssertEqual(before.sy, after.sy, accuracy: 0.002)
            }
        }
        XCTAssertEqual(LetterVoice.knock(-1), 0); XCTAssertEqual(LetterVoice.knock(3), 0, accuracy: 0.001)
        XCTAssertNil(LetterVoice.make(.dance, text: "word", start: 1, end: 2, at: 1.5, size: 80, seed: 1, still: true), "Reduce Motion")
    }
}
