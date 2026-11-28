import CoreText
import XCTest
@testable import VersoCustom

/// Karaoke mode (`KaraokeStage`): when lines show, where the wipe is, and
/// the switch.
final class KaraokeStageTests: XCTestCase {
    private func line(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        let tokens = text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(tokens.count)
        let words = tokens.enumerated().map { index, token in
            LyricsFetcher.Word(text: token, start: start + Double(index) * step,
                               end: start + Double(index + 1) * step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: end + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    private var song: [LyricsFetcher.Line] {
        [line("one two three", 4, 6.6), line("four five six", 7, 9.6), line("seven eight nine", 10, 12.6),
         line("ten eleven twelve", 13, 15.6),
         LyricsFetcher.Line(start: 15.9, end: 21, text: "", words: [], isInstrumental: true),
         line("again we go", 21, 23.6), line("and on", 24, 26.6)]
    }

    // MARK: Schedule

    func testRowsAlternateAndEachVerseStartsAtTheTop() {
        let schedule = KaraokeSchedule(lines: song)
        XCTAssertEqual(schedule.entries.map(\.line), [0, 1, 2, 3, 5, 6], "the break is skipped")
        XCTAssertEqual(schedule.entries.map(\.row), [0, 1, 0, 1, 0, 1])
    }

    func testAVersesFirstTwoLinesComeInTogetherWithACountdown() throws {
        let entries = KaraokeSchedule(lines: song).entries
        XCTAssertEqual(entries[0].appear, 4 - KaraokeSchedule.verseLead, accuracy: 1e-9)
        XCTAssertEqual(entries[1].appear, entries[0].appear, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(entries[0].countdown), 4 - 3, accuracy: 1e-9)
        XCTAssertNil(entries[1].countdown)
        // After the 5 s break, verse two counts in again.
        XCTAssertEqual(try XCTUnwrap(entries[4].countdown), 18, accuracy: 1e-9)
        XCTAssertEqual(entries[4].appear, 21 - KaraokeSchedule.verseLead, accuracy: 1e-9)
    }

    func testALineComesInAsItsRowFreesAndTheOldLineHasLingered() {
        let entries = KaraokeSchedule(lines: song).entries
        // The third line (start 10) shares the first one's row. The first
        // is sung by 6.58 and lingers until 7.58; 1.9 s ahead of 10 is 8.1,
        // the later of the two. So the first fades out after its linger and
        // the row stays empty for half a second, as on DAM.
        XCTAssertEqual(entries[2].appear, 8.1, accuracy: 1e-9)
        XCTAssertFalse(entries[0].replaced)
        XCTAssertEqual(entries[0].leave, entries[0].end + KaraokeSchedule.linger, accuracy: 1e-9)
        // The verse's last lines fade out a second after they are sung.
        XCTAssertFalse(entries[3].replaced)
        XCTAssertEqual(entries[3].leave, entries[3].end + KaraokeSchedule.linger, accuracy: 1e-9)
    }

    func testAFastLineNeverComesInOnTopOfTheLineBeforeItInItsRow() {
        // Lines a second apart: the third can't wait for a linger.
        let fast = [line("a b", 1, 2.0), line("c d", 2.0, 3.0), line("e f", 3.0, 4.0)]
        let entries = KaraokeSchedule(lines: fast).entries
        XCTAssertGreaterThanOrEqual(entries[2].appear, entries[0].end + KaraokeSchedule.swap - 1e-9)
        XCTAssertLessThanOrEqual(entries[2].appear, 3.0 - KaraokeSchedule.shortestLead + 1e-9)
        // It takes the first line's row before its linger is over: a quick swap.
        XCTAssertTrue(entries[0].replaced)
        XCTAssertEqual(entries[0].leave, entries[2].appear, accuracy: 1e-9)
    }

    func testASongThatStartsSingingAtOnceHasNoCountdown() {
        let entries = KaraokeSchedule(lines: [line("right away", 0.5, 2), line("next", 2.2, 3)]).entries
        XCTAssertNil(entries[0].countdown)
    }

    func testCreditsAndEmptyLinesAreNotSung() {
        var credit = line("Produced by Someone", 0, 1)
        credit.credit = true
        let blank = LyricsFetcher.Line(start: 1, end: 2, text: "  ", words: [], isInstrumental: false)
        XCTAssertEqual(KaraokeSchedule.sung([credit, blank, line("sing", 3, 4)]), [2])
    }

    func testTheStageMovesOnlyWhileSomethingChanges() {
        let schedule = KaraokeSchedule(lines: song)
        XCTAssertTrue(schedule.moves(at: 5), "a wipe")
        XCTAssertTrue(schedule.moves(at: 2.5), "the countdown")
        XCTAssertTrue(schedule.moves(at: 8.1 - 0.1), "just before a line comes in")
        XCTAssertFalse(schedule.moves(at: 17.5), "the empty break, before the count in")
    }

    func testLineTimedLinesWipeToTheirEstimatedEnd() {
        let plain = LyricsFetcher.makeLine(text: "no word times here", start: 10, end: 14)
        XCTAssertFalse(plain.wordTimed)
        let end = KaraokeSchedule.sungEnd(plain)
        XCTAssertGreaterThan(end, 10)
        XCTAssertLessThanOrEqual(end, 14)
    }

    // MARK: Wipe

    private let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 40, nil)

    func testTheWipeRunsThroughEachWordAndRestsBetweenThem() {
        let words = [LyricsFetcher.Word(text: "Hold", start: 1, end: 2), LyricsFetcher.Word(text: "me", start: 3, end: 4)]
        let text = KaraokeText(text: "Hold me", words: words, start: 1, end: 4, font: font)
        XCTAssertEqual(text.words.count, 2)
        XCTAssertLessThan(text.wipe(at: 0.5), text.x0 - text.size / 2, "nothing sung, edges included")
        XCTAssertEqual(text.wipe(at: 1.5), (text.words[0].x0 + text.words[0].x1) / 2, accuracy: 0.01)
        XCTAssertEqual(text.wipe(at: 2.5), text.words[0].x1, accuracy: 0.01, "rests at the word's end")
        // The space has no letters to wipe: the wipe steps over it as the next word starts.
        XCTAssertLessThan(text.words[0].x1, text.words[1].x0)
        XCTAssertEqual(text.wipe(at: 3), text.words[1].x0, accuracy: 0.01)
        XCTAssertGreaterThan(text.wipe(at: 5), text.x1, "all sung, edges included")
    }

    func testWordsNotFoundInTheTextWipeTheWholeLine() {
        let text = KaraokeText(text: "Hello", words: [LyricsFetcher.Word(text: "zzz", start: 1, end: 2)],
                               start: 5, end: 7, font: font)
        XCTAssertEqual(text.words.count, 1)
        XCTAssertEqual(text.words[0].start, 5)
        XCTAssertEqual(text.wipe(at: 6), (text.x0 + text.x1) / 2, accuracy: 0.01)
    }

    func testJapaneseTokensAreFoundWithoutSpaces() {
        let tokens = ["夜空", "に", "光る"]
        let words = tokens.enumerated().map { LyricsFetcher.Word(text: $1, start: Double($0), end: Double($0) + 0.9) }
        let text = KaraokeText(text: "夜空に光る", words: words, start: 0, end: 3, font: font)
        XCTAssertEqual(text.words.count, 3)
        XCTAssertFalse(text.words[0].path.isEmpty, "kana and kanji drawn in a fallback face")
        XCTAssertLessThan(text.words[0].x1, text.words[2].x1)
    }

    func testTheCacheReusesALineAndSetsItAgainAtANewSize() {
        let cache = KaraokeTextCache()
        let words = [LyricsFetcher.Word(text: "la", start: 0, end: 1)]
        let make: (CGFloat) -> CTFont = { CTFontCreateWithName("Helvetica-Bold" as CFString, $0, nil) }
        let a = cache.text("la", words: words, start: 0, end: 1, size: 30, font: make)
        XCTAssertTrue(a === cache.text("la", words: words, start: 0, end: 1, size: 30, font: make))
        XCTAssertFalse(a === cache.text("la", words: words, start: 0, end: 1, size: 40, font: make))
    }

    // MARK: Placement and readings

    func testTheRowsSitInTheLowerThirdAboveATitleCard() {
        let rows = KaraokeStage.baselines(height: 1080, type: 92, readings: false, footInset: 0)
        XCTAssertGreaterThan(rows[0], 1080 * 2 / 3)
        XCTAssertLessThan(rows[1], 1080)
        let lifted = KaraokeStage.baselines(height: 1080, type: 92, readings: false, footInset: 100)
        XCTAssertEqual(lifted[1], rows[1] - 100, accuracy: 1e-9)
        XCTAssertEqual(KaraokeStage.typeSize(height: 1080, scale: 1), 92)
    }

    func testReadingsGoUnderTheLineOrInPlaceOfIt() {
        let lines = [line("夜空", 1, 2)]
        let reading = [LyricsFetcher.Word(text: "yozora", start: 1, end: 1.98)]
        let below = LyricLayer.karaokeLines(lines, romanized: [0: reading], display: .below)
        XCTAssertEqual(below.lines[0].text, "夜空")
        XCTAssertEqual(below.readings[0], reading)
        let replaced = LyricLayer.karaokeLines(lines, romanized: [0: reading], display: .replace)
        XCTAssertEqual(replaced.lines[0].text, "yozora")
        XCTAssertEqual(replaced.lines[0].words, reading)
        XCTAssertTrue(replaced.readings.isEmpty)
        XCTAssertTrue(LyricLayer.karaokeLines(lines, romanized: [0: reading], display: .off).readings.isEmpty)
    }

    func testTheLyricSizeScalesTheTypeWithinReason() {
        XCTAssertEqual(LyricLayer.karaokeScale(ShippedDefaults.lyricScale), 1, accuracy: 1e-9)
        XCTAssertEqual(LyricLayer.karaokeScale(10), 1.4, accuracy: 1e-9)
        XCTAssertEqual(LyricLayer.karaokeScale(0.1), 0.6, accuracy: 1e-9)
    }

    // MARK: The switch

    @MainActor
    func testTheSwitchIsOffAtFirstAndRemembered() throws {
        let suite = "karaoke-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let extras = LunalyrExtras(defaults: defaults)
        XCTAssertFalse(extras.karaoke)
        extras.toggleKaraoke()
        XCTAssertTrue(defaults.bool(forKey: LunalyrExtras.Keys.karaoke))
        XCTAssertTrue(LunalyrExtras(defaults: defaults).karaoke)
    }
}
