import XCTest
@testable import VersoCustom

/// "Wrong lyrics?": the lyrics found for the song, the ones showing marked,
/// close matches with their reason. Pure values; the lyric view model is
/// never written.
@MainActor
final class LyricChoicesTests: XCTestCase {
    private func candidate(_ source: LyricSourceID, words: Bool, title: String = "Golden Hour Static",
                           duration: Double? = 214) -> LyricCandidate {
        let word = LyricsFetcher.Word(text: "gold", start: 1, end: 1.5)
        let line = LyricsFetcher.Line(start: 1, end: 3, text: "gold", words: words ? [word] : [], isInstrumental: false,
                                      wordTimed: words)
        let result = LyricsFetcher.Result.synced([line], .init(precision: words ? "Word by word" : "Line by line",
                                                               source: source.title))
        return LyricCandidate(source: source, result: result, title: title, artist: "Lunar Tides", duration: duration, score: 1)
    }

    func testTheShowingLyricsAreMarkedAndTheOthersOffered() {
        let found = [candidate(.lrclib, words: true), candidate(.netEase, words: false)]
        let choices = LyricChoices.make(candidates: found, nearMisses: [], showing: LyricSourceID.lrclib.title,
                                        pinned: false, searching: false)
        XCTAssertEqual(choices.choices.map(\.isCurrent), [true, false])
        XCTAssertEqual(choices.otherCount, 1)
        XCTAssertEqual(choices.choices[1].id, LyricSourceID.netEase.rawValue)
        XCTAssertTrue(choices.choices[1].title.hasPrefix(LyricSourceID.netEase.title + " · "))
        XCTAssertEqual(choices.choices[0].detail, "Golden Hour Static · Lunar Tides · 3:34")
    }

    func testCloseMatchesKeepTheirReasonAndAreNeverCurrent() {
        let miss = LyricRejection(candidate: candidate(.lrclib, words: true, title: "Golden Hour"), reason: "A different length")
        let choices = LyricChoices.make(candidates: [], nearMisses: [miss], showing: LyricSourceID.lrclib.title,
                                        pinned: true, searching: false)
        XCTAssertEqual(choices.closeMatches.first?.reason, "A different length")
        XCTAssertEqual(choices.closeMatches.first?.isCurrent, false)
        XCTAssertTrue(choices.pinned)
        XCTAssertEqual(choices.otherCount, 1)
    }

    func testNothingPlayingOffersNothing() {
        let scene = UISnapshotScene(player: .idle)
        defer { scene.tearDown() }
        XCTAssertEqual(LyricChoices.live(scene.models), .none)
    }
}
