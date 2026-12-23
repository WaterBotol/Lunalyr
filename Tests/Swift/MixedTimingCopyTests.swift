import XCTest
@testable import VersoCustom

final class MixedTimingCopyTests: XCTestCase {
    private func lineTimed(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        var line = LyricsFetcher.makeLine(text: text, start: start, end: end)
        line.endFromNextLine = true
        return line
    }

    private func wordTimed(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        let pieces = text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(pieces.count)
        let words = pieces.enumerated().map { LyricsFetcher.Word(text: $1, start: start + Double($0) * step, end: start + Double($0 + 1) * step) }
        return LyricsFetcher.Line(start: start, end: end, text: text, words: words, isInstrumental: false, wordTimed: true)
    }

    func testANearCopyJustAheadOfTheWordTimedLineIsDropped() {
        // The line-timed version differs by a comma and sits 1.2 s early, so
        // the whole line used to sweep past before the real one played.
        let lines = [lineTimed("Dear Slim, I wrote you, but you still ain't callin'", 48.94, 50.10),
                     wordTimed("Dear Slim, I wrote you but you still ain't callin'", 50.10, 52.4),
                     lineTimed("Different line altogether here", 52.4, 55)]
        let shown = LyricLineIndex.removingMixedTimingCopies(lines)
        XCTAssertEqual(shown.map(\.text), ["Dear Slim, I wrote you but you still ain't callin'", "Different line altogether here"])
        XCTAssertTrue(shown[0].wordTimed)
    }

    func testAHalfLineCopyDuringTheWordTimedLineIsDropped() {
        // Stan: the line-timed file splits a line in two; the word-timed one
        // keeps it whole, so the second half used to flash up while the line
        // was being sung (and again after it).
        let lines = [wordTimed("the morning rain clouds up my window and I can't see at all", 8.34, 14.28),
                     lineTimed("And I can't see at all", 10.96, 13.28),
                     wordTimed("And even if I could it'd all be grey", 14.28, 20.16)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(lines + [lineTimed("A different closing line", 20.2, 24)]).map(\.text),
                       ["the morning rain clouds up my window and I can't see at all",
                        "And even if I could it'd all be grey", "A different closing line"])
    }

    func testARepeatAfterTheWordTimedLineHasEndedStays() {
        let lines = [wordTimed("Say it again", 87.65, 90.0), lineTimed("Say it again", 91.64, 94.01)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(lines).count, 2)
    }

    func testASplitPhraseCountsAsACopy() {
        let lines = [lineTimed("Give me yo, give me yo,", 4.64, 5.60), wordTimed("give me yo", 5.71, 6.4)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(lines).count, 1)
    }

    func testARealRepeatFurtherAwayStays() {
        let lines = [lineTimed("Say it again", 91.0, 94.01), wordTimed("Say it again", 94.01, 96)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(lines).count, 2)
    }

    func testADifferentLineStays() {
        let lines = [lineTimed("Hey baby, even though I hate ya", 11.07, 12.75), wordTimed("I wanna love ya", 12.93, 14)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(lines).count, 2)
    }

    func testSectionLabelsAreNotLyrics() {
        for label in ["[Verse 1]", "[ Chorus ]", "Verse 3]", "[Pre-Chorus]", "(Bridge)", "[Chorus: Yot Club]"] {
            XCTAssertTrue(LyricCredits.isSectionLabel(label), label)
        }
        for lyric in ["Chorus", "Verse of a love song", "[oh oh oh]", "Bridge over troubled water", "(Intro) and then we go",
                      // Sung lines that start with a section word and end with
                      // an ad-lib (Iggy Azalea's "Fancy", the owner, 30 Nov 2026).
                      "Drop it low and pick it up just like this (Yeah)",
                      "Drop this and let the whole world feel it (Let 'em feel it)",
                      "Hook me up (uh)", "Solo dolo（yeah）", "Bridge to nowhere [ooh]"] {
            XCTAssertFalse(LyricCredits.isSectionLabel(lyric), lyric)
        }
        let shown = LyricCredits.flagging([wordTimed("[Verse 1]", 1, 2), wordTimed("Hold on", 3, 4)])
        XCTAssertTrue(shown[0].isInstrumental)
        XCTAssertEqual(shown[0].text, "")
        XCTAssertFalse(shown[1].isInstrumental)
        let sung = LyricCredits.flagging([wordTimed("You should want a bad bitch like this (Huh?)", 17.94, 20.08),
                                          wordTimed("Drop it low and pick it up just like this (Yeah)", 20.11, 22.63)],
                                         title: "Fancy (feat. Charli XCX)", artist: "Iggy Azalea")
        XCTAssertFalse(sung[1].isInstrumental)
        XCTAssertEqual(sung[1].text, "Drop it low and pick it up just like this (Yeah)")
    }

    /// A line timed only by the line, with an end its source gave.
    private func ended(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        var line = LyricsFetcher.makeLine(text: text, start: start, end: end)
        line.endFromNextLine = nil; line.wordTimed = false
        return line
    }

    /// Two files put together line by line without pairing them: neither
    /// copy is timed by the word (a choice saved on 5 Nov 2026).
    @MainActor func testASavedLineFromTwoFilesShowsOnce() {
        let saved = [ended("Kettle on the window sill", 10.43, 13.76), lineTimed("Kettle on the window sill", 10.81, 13.79),
                     ended("Lanterns down the lane", 13.79, 17.42), lineTimed("Lanterns down the lane", 14.23, 17.51),
                     wordTimed("Nobody told the tide", 17.51, 20.75), lineTimed("Kettle on the window sill", 40.2, 40.5),
                     ended("Kettle on the window sill", 40.25, 43)]
        let shown = LyricLineIndex.removingMixedTimingCopies(saved)
        XCTAssertEqual(shown.map(\.text), ["Kettle on the window sill", "Lanterns down the lane", "Nobody told the tide", "Kettle on the window sill"])
        XCTAssertEqual(shown.map(\.start), [10.43, 13.79, 17.51, 40.25])
        // As a saved choice is shown.
        let loaded = LyricsViewModel.presentation(of: .synced(saved, .init(precision: "mixed", source: "Lyrimuse local files")), repairingGaps: true)
        XCTAssertEqual(loaded.lines.filter { !$0.isInstrumental }.map(\.text), shown.map(\.text))
    }

    func testRepeatsAndEchoesWithoutWordTimingStay() {
        // Sung twice in a row, one after the other.
        let repeated = [ended("Round and round again", 10, 12), lineTimed("Round and round again", 12, 14), wordTimed("Home", 15, 16)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(repeated).count, 3)
        // Lines that only just touch.
        let touching = [ended("Round and round again", 10, 12.2), lineTimed("Round and round again", 12, 14)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(touching).count, 2)
        // A second singer's echo over the line, in one source.
        let echo = [ended("Round and round again", 10, 14), ended("Round and round again", 11, 14.5), wordTimed("Home", 15, 16)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(echo).count, 3)
        let sung = [wordTimed("Round and round again", 10, 14), wordTimed("Round and round again", 11, 14.5)]
        XCTAssertEqual(LyricLineIndex.removingMixedTimingCopies(sung).count, 2)
    }

    /// Lyrimuse's two files, one a steady 0.6 s behind the other, and a line
    /// sung twice in a row: every line once, nothing left over.
    func testTwoFilesALittleApartArePairedLineByLine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lyrimuse-pairs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let song: [(String, Double)] = [("Kettle on the window sill", 10), ("Lanterns down the lane", 14), ("Nobody told the tide", 18),
                                        ("Call it off", 22), ("Call it off", 23.6), ("Paper boats and harbour lights", 26), ("Leave the door ajar", 30)]
        func stamp(_ t: Double) -> String { String(format: "[%02d:%05.2f]", Int(t) / 60, t.truncatingRemainder(dividingBy: 60)) }
        let lrc = "[ti:Harbour Song]\n[ar:The Lanterns]\n" + song.map { stamp($0.1 + 1) + $0.0 }.joined(separator: "\n")
        let yrc = song.map { text, start -> String in
            let words = text.split(separator: " "), step = 1400 / words.count, from = Int(start * 1000)
            return "[\(from),1400]" + words.enumerated().map { "(\(from + $0 * step),\(step),0)\($1) " }.joined()
        }.joined(separator: "\n")
        try lrc.write(to: folder.appendingPathComponent("The Lanterns - Harbour Song.lrc"), atomically: true, encoding: .utf8)
        try yrc.write(to: folder.appendingPathComponent("The Lanterns - Harbour Song.yrc"), atomically: true, encoding: .utf8)
        let found = try XCTUnwrap(LocalLyricBridge.candidate(LyricQuery(title: "Harbour Song", artist: "The Lanterns", album: nil, duration: 40), folder: folder.path))
        guard case .synced(let lines, _) = found.result else { return XCTFail("synced") }
        XCTAssertEqual(lines.filter { !$0.isInstrumental }.map(\.text), song.map(\.0))
        XCTAssertTrue(lines.filter { !$0.isInstrumental }.allSatisfy(\.wordTimed))
    }
}
