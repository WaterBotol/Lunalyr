import XCTest
@testable import VersoCustom

/// The breaks of a song as lines of it (`LyricRests`), and how each layout moves their dots (`RestDance`). The owner, 28 Dec 2026:
/// "i still want the instrumentals to be nicely integrated within a layout and treated as a lyric basically", "change the three
/// dots animation based on the layout?", "slant doesnt need a billion dots lol".
final class LyricRestsTests: XCTestCase {
    private func line(_ text: String, _ start: Double) -> LyricsFetcher.Line {
        let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($1), start: start + Double($0) * 0.4, end: start + Double($0) * 0.4 + 0.36) }
        return .init(start: start, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
    }
    private func windows(_ lines: [LyricsFetcher.Line]) -> [VCVocalWindow] { lines.map { VCVocalWindow(start: $0.start, end: $0.end) } }

    func testABreakIsALineBetweenTheOthers() {
        let lines = [line("carry the lantern home", 12), line("the river knows the way", 15), line("open every window", 34)]
        let song = LyricRests.woven(lines, windows: windows(lines), duration: 60)
        XCTAssertEqual(song.lines.map(\.isRest), [true, false, false, true, false, true]); XCTAssertEqual(song.rows, [0, 0, 1, 1, 2, 2])
        XCTAssertEqual(song.lines.filter { !$0.isRest }, lines, "the sung ones are as they were")
        let rest = song.lines[3]
        XCTAssertEqual(rest.start, lines[1].end + LyricRests.after, accuracy: 0.001); XCTAssertEqual(rest.end, lines[2].start - LyricRests.ahead, accuracy: 0.001)
        XCTAssertEqual(rest.words.map(\.text), [LyricRests.mark])
        XCTAssertEqual(song.moved([1: "x"]), [2: "x"], "what a line had, it still has"); XCTAssertEqual(song.moved(Set([2])), [4])
    }

    func testNoBreakNoLine() {
        let lines = [line("carry the lantern home", 1), line("the river knows the way", 3.4)]
        XCTAssertEqual(LyricRests.woven(lines, windows: windows(lines), duration: 6), .plain(lines))
        XCTAssertEqual(LyricRests.woven(lines, windows: [], duration: 200), .plain(lines), "nothing is known of the voice")
    }

    /// Three dots, however a layout sets them.
    func testThereAreThreeOfThem() {
        let lines = [line("carry the lantern home", 1), line("open every window", 24)]
        for layout in LyricComposition.allCases {
            let song = LyricRests.woven(lines, windows: windows(lines), duration: 30).set { _ in layout }
            for rest in song.lines where rest.isRest {
                XCTAssertEqual(rest.words.map(\.text).joined().filter { $0 == "•" }.count, 3, "\(layout)")
                XCTAssertEqual(rest.words.first?.start ?? 0, rest.start, accuracy: 0.001); XCTAssertEqual(rest.words.last?.end ?? 0, rest.end, accuracy: 0.001)
            }
        }
        for dance in RestDance.allCases { XCTAssertEqual(dance.dots(at: 5, from: 0, to: 12, pitch: 1.6)?.count, 3, "\(dance)") }
    }

    /// The layout brings them on and takes them off standing still, and nothing jumps in between.
    func testEveryDanceGoesFromRestToRest() {
        for dance in RestDance.allCases {
            XCTAssertNil(dance.dots(at: 0.6, from: 0, to: 12, pitch: 1.6), "\(dance)"); XCTAssertNil(dance.dots(at: 11.5, from: 0, to: 12, pitch: 1.6), "\(dance)")
            XCTAssertNil(dance.dots(at: 1, from: 0, to: 2.4, pitch: 1.6), "\(dance): too short to begin")
            let (from, each, count) = RestDance.rounds(0, 12)
            for edge in [from + 0.001, from + each * Double(count) - 0.001] {
                for dot in dance.dots(at: edge, from: 0, to: 12, pitch: 1.6) ?? [] where dot.there > 0.5 {
                    XCTAssertEqual(dot.y, 0, accuracy: 0.03, "\(dance)"); XCTAssertEqual(dot.wide, 1, accuracy: 0.05, "\(dance)"); XCTAssertEqual(dot.tall, 1, accuracy: 0.05, "\(dance)")
                }
            }
            var last = dance.dots(at: from + 0.001, from: 0, to: 12, pitch: 1.6)!
            for t in stride(from: from + 1 / 120, to: from + each, by: 1.0 / 120) {
                guard let now = dance.dots(at: t, from: 0, to: 12, pitch: 1.6) else { continue }
                for (a, b) in zip(last, now) where a.there > 0.1 && b.there > 0.1 { XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 0.25, "\(dance) at \(t)") }
                last = now
            }
        }
    }

    /// Each layout of moving type has a way of its own.
    func testEachLayoutHasItsOwn() {
        let own = LyricComposition.allCases.filter { $0 != .dynamic }.compactMap { RestDance.of($0) }
        XCTAssertEqual(Set(own).count, own.count); XCTAssertGreaterThan(own.count, 14)
    }
}

/// From one line to the next (the owner, 28 Dec 2026: "some of the layouts uh transitioning between two lines is a bit basic").
@MainActor
final class LineChangeTests: XCTestCase {
    /// The column starts to turn before the voice is there, and is nearly round as it comes in.
    func testTorqueTurnsAheadOfTheVoice() {
        let hand = StageCarry.Hand(boundary: .init(lastOnset: 10, nextOnset: 12), laterStart: 11.96), from = StageMotion.torqueHandover(hand)
        XCTAssertEqual(from, 12 - StageMotion.lead - StageMotion.torqueLineLead, accuracy: 0.001)
        XCTAssertGreaterThan(StageLyricView.torqueHandoverTurn(hand, at: 12), 0.6); XCTAssertEqual(StageLyricView.torqueHandoverTurn(hand, at: from), 0)
        XCTAssertGreaterThan(StageLyricView.torqueHandoverTurn(hand, at: 12.02), StageLyricView.torqueHandoverTurn(hand, at: 12.02 - StageMotion.torqueRowLag) + 0.05, "each row after the one over it")
        // It waits for a word that has only just been sung.
        XCTAssertGreaterThanOrEqual(StageMotion.torqueHandover(.init(boundary: .init(lastOnset: 11.7, nextOnset: 12), laterStart: 11.96)), 11.9)
        XCTAssertGreaterThan(StageMotion.torqueHandoverSpan, StageMotion.torqueLineUnits * StageMotion.torqueUnit + 2 * StageMotion.torqueRowLag, "the last row lands too")
    }

    /// A turned row keeps to the face it is on.
    func testARowTurnsAsItsFaceDid() {
        let size = CGSize(width: 600, height: 200)
        XCTAssertEqual(TorqueTurn.transform(angle: 0, size: size, available: nil, swings: true), .identity)
        XCTAssertEqual(TorqueTurn.transform(angle: 50, size: size, available: nil, swings: true), TorqueTurn.transform(angle: 50, size: size, available: CGSize(width: 600, height: 200)))
    }
}
