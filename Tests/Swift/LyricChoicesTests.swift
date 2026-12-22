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

    /// "it shows no sources until searched": a song heard before shows its
    /// saved lyrics with no source asked, so there was nothing to list, and
    /// for lyrics chosen for the song the row said "None found" under them.
    func testSavedLyricsAreNamedAndTheOtherSourcesAskedOnce() {
        let saved = LyricChoices.make(candidates: [], nearMisses: [], showing: LyricSourceID.lrclib.title, precision: "Word by word",
                                      pinned: true, searching: false)
        XCTAssertEqual(MenuBarLyricSource.source(saved), LyricSourceID.lrclib.title + " · Word by word")
        let listed = LyricChoices.make(candidates: [candidate(.lrclib, words: true)], nearMisses: [], showing: LyricSourceID.lrclib.title,
                                       precision: "Word by word", pinned: true, searching: false)
        XCTAssertNil(listed.showing, "in the list, so not named twice")
        XCTAssertTrue(LyricsViewModel.hasUnaskedSources(LyricLookupReport(result: nil, pinned: true, cached: true)))
        XCTAssertTrue(LyricsViewModel.hasUnaskedSources(LyricLookupReport(result: nil, cached: true)))
        XCTAssertFalse(LyricsViewModel.hasUnaskedSources(LyricLookupReport(result: nil)), "a fresh lookup asked them all")
        XCTAssertFalse(LyricsViewModel.hasUnaskedSources(LyricLookupReport(result: nil, cached: true, isComplete: false)))
        XCTAssertFalse(LyricsViewModel.hasUnaskedSources(nil))
    }

    /// Listing asks every source and leaves what is saved for the song alone.
    func testListingAsksEverySourceAndSavesNothing() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("listing-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let mine = candidate(.lrclib, words: true), other = candidate(.netEase, words: false)
        let fetcher = LyricsFetcher(cacheFolder: folder, isOnline: { true }, fetch: { id, _, _ in
            id == .lrclib ? mine : id == .netEase ? other : nil
        })
        let query = LyricQuery(title: "Golden Hour Static", artist: "Lunar Tides", album: "", duration: 214)
        let options = LyricSourceOptions.Snapshot(enabled: [.lrclib, .netEase], mode: .smart, localFolder: "", localVersion: "")
        let found = await fetcher.lookup(query, listing: true, options: options)
        XCTAssertEqual(Set(found.candidates.map(\.source)), [.lrclib, .netEase])
        XCTAssertNil(SavedLyrics.readCandidate(query.recordingKey + "|" + options.fingerprint, in: folder), "nothing saved")
    }

    func testNothingPlayingOffersNothing() {
        let scene = UISnapshotScene(player: .idle)
        defer { scene.tearDown() }
        XCTAssertEqual(LyricChoices.live(scene.models), .none)
    }
}
