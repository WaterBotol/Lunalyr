import SwiftUI
import XCTest
@testable import VersoCustom

/// Reveal sung words, the next-word preview and the entrances in Hinge and
/// Carousel, and the voice in Spoken and Cutout.
@MainActor
final class StageRevealTests: XCTestCase {
    private static let layouts: [LyricComposition] = [.hinge, .carousel]
    private static let words = ["paper", "lanterns", "over", "water"].enumerated().map { k, text in
        LyricsFetcher.Word(text: text, start: 1 + Double(k) * 0.6, end: 1 + Double(k) * 0.6 + 0.55)
    }

    private func line(_ layout: LyricComposition, reveals: Bool, previews: Bool, entrance: WordArrival, at time: Double) -> (StageLyricView, [StageRun]) {
        let settings = VersoCustom.Settings(defaults: LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.StageReveal"), notifications: NotificationCenter())
        settings.lyricComposition = layout
        settings.wordRevealByStyle[layout.rawValue] = reveals; settings.nextWordPreviewByStyle[layout.rawValue] = previews
        settings.wordArrivalByStyle[layout.rawValue] = entrance.rawValue
        settings.nextWordPreviewLead = 0.45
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
                XCTAssertEqual(shown.letters?.style, entrance, "\(layout)"); XCTAssertEqual(shown.letters?.previewed, true, "from its preview")
                let (early, all) = line(layout, reveals: true, previews: true, entrance: entrance, at: 1.4), waits = early.wordShown(1, of: all, mode: early.wordByWord(all), waiting: 0.5, size: 80)
                XCTAssertEqual(waits.letters?.style, entrance, "it waits as it will begin"); XCTAssertLessThan(waits.opacity, 0.3)
            }
            let (view, runs) = line(layout, reveals: true, previews: false, entrance: .pop, at: 1.62)
            let shown = view.wordShown(1, of: runs, mode: view.wordByWord(runs), waiting: 0.5, size: 80)
            XCTAssertNil(shown.letters); XCTAssertNotEqual(shown.pose?.scale ?? 1, 1, "Pop is the whole word's")
            let (own, all) = line(layout, reveals: true, previews: true, entrance: .automatic, at: 1.7)
            XCTAssertEqual(own.wordShown(1, of: all, mode: own.wordByWord(all), waiting: 0.5, size: 80).letters?.style, .lift)
        }
    }

    /// A waiting word stands ready, away from its final place, and sets off
    /// from exactly there, without a jump.
    func testAWaitingWordSetsOffFromWhereItWaits() {
        for style in WordArrival.allCases where style.movesLetters {
            func pose(_ age: Double, _ index: Int) -> LetterEntrance.Pose {
                let e = LetterEntrance(style: style, age: age, size: 80, previewed: true), along = Double(index) * 0.5 - 1
                return LetterEntrance.pose(style, index: index, count: 5, u: e.clock(age, index: index, count: 5, along: along), along: along, before: 0.5, seed: 7)
            }
            var away = 0.0
            for index in 0..<5 {
                let waits = pose(-0.5, index), begins = pose(0.0001, index), ends = pose(4, index)
                XCTAssertEqual(waits, pose(-0.01, index), "\(style): it stands still while it waits")
                XCTAssertEqual(waits.dx, begins.dx, accuracy: 0.03, "\(style)"); XCTAssertEqual(waits.dy, begins.dy, accuracy: 0.03, "\(style)"); XCTAssertEqual(waits.turn, begins.turn, accuracy: 3, "\(style)")
                XCTAssertEqual(ends.dx, 0, accuracy: 0.01); XCTAssertEqual(ends.turn, 0, accuracy: 0.1)
                away += abs(waits.dx) + abs(waits.dy) + abs(waits.turn) / 45 + abs(waits.sx - 1) + abs(waits.sy - 1)
            }
            if style != .slots { XCTAssertGreaterThan(away, 0.5, "\(style) shows its final place") }
        }
    }

    /// Nothing sways while a note is held (the owner, 25 Dec 2026: the words
    /// "keep moving around and jiggling so much"): each letter comes up once
    /// and goes back once, by a little.
    func testAHeldWordDoesNotJiggle() {
        for manner in [LetterVoice.Manner.press, .jostle] {
            func pose(_ age: Double) -> LetterEntrance.Pose { LetterVoice(manner: manner, age: age, length: 4, size: 80).pose(index: 1, share: 0.4) }
            let start = pose(-0.2), path = stride(from: -0.2, to: 6, by: 1.0 / 60).map(pose)
            for value in [\LetterEntrance.Pose.dy, \.turn, \.sy] {
                let steps = zip(path, path.dropFirst()).map { $1[keyPath: value] - $0[keyPath: value] }.filter { abs($0) > 1e-5 }
                XCTAssertLessThanOrEqual(zip(steps, steps.dropFirst()).filter { $0 * $1 < 0 }.count, 1, "\(manner) goes up once and back once")
            }
            XCTAssertLessThan(path.map { abs($0.dy - start.dy) }.max()!, 0.06); XCTAssertLessThan(path.map { abs($0.turn - start.turn) }.max()!, 2)
            XCTAssertLessThan(path.map { abs($0.sy - start.sy) }.max()!, 0.07)
        }
        XCTAssertEqual(OrganicMotion.idleAmplitude(composition: .scattered, mood: .neutral, reduceMotion: false), 0, "settled words are still")
    }

    /// The voice starts from rest, never jumps, and leaves the letters at rest.
    func testTheVoiceIsSmoothAndEnds() {
        for manner in [LetterVoice.Manner.press, .jostle] {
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
        XCTAssertNil(LetterVoice.make(.press, text: "word", start: 1, end: 2, at: 1.5, size: 80, seed: 1, still: true), "Reduce Motion")
    }
}
