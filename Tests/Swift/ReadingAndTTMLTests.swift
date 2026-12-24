import XCTest
@testable import VersoCustom

final class ReadingAndTTMLTests: XCTestCase {
    func testTTMLLeafSpansKeepWordTimes() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="00:01.000" end="00:03.000"><span begin="1s" end="1.4s">Hold </span><span begin="1.5s" end="3s">on</span></p>
        </div></body></tt>
        """
        let lines = TTMLLyricParser.parse(xml, duration: 10)
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].wordTimed)
        XCTAssertEqual(lines[0].words.map(\.text), ["Hold", "on"])
        XCTAssertEqual(lines[0].words[1].start, 1.5, accuracy: 0.001)
        XCTAssertEqual(lines[0].words[1].end, 3, accuracy: 0.001)
    }
    func testPartialTTMLWordCoverageUsesEstimatedTiming() {
        let xml = "<tt><body><p begin='1s' end='4s'>Keep <span begin='2s' end='3s'>moving</span> now</p></body></tt>"
        let line = TTMLLyricParser.parse(xml, duration: 10).first
        XCTAssertNotNil(line)
        XCTAssertFalse(line?.wordTimed ?? true)
        XCTAssertEqual(line?.text, "Keep moving now")
    }
    func testTTMLDoesNotRenderTranslationSpansAsLyrics() {
        let xml = """
        <tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><p begin="1s" end="3s"><span begin="1s" end="3s">Hello</span><span ttm:role="x-translation">Translation</span></p></body></tt>
        """
        let line = TTMLLyricParser.parse(xml, duration: 10).first
        XCTAssertEqual(line?.text, "Hello")
        XCTAssertTrue(line?.wordTimed ?? false)
    }
    func testTTMLRejectsEntitiesAndInvalidTimes() {
        let xml = "<!DOCTYPE tt [<!ENTITY secret SYSTEM 'file:///etc/passwd'>]><tt><p begin='1s' end='2s'>&secret;</p></tt>"
        XCTAssertTrue(TTMLLyricParser.parse(xml, duration: 10).isEmpty)
        XCTAssertNil(TTMLLyricParser.seconds("nan"))
        XCTAssertNil(TTMLLyricParser.seconds("-1s"))
        XCTAssertEqual(TTMLLyricParser.seconds("1250ms"), 1.25)
    }
    func testReadingsAttachByTimestampRatherThanLineIndex() {
        let lines = LyricsFetcher.parseLRC("[00:01]one\n[00:03]two\n[00:05]three", trackDuration: 8)
        let attached = ImportedReadings.attachingReadings("[00:03.10]second reading\n[00:05]third reading", to: lines, duration: 8)
        XCTAssertNil(attached[0].romanization)
        XCTAssertEqual(attached[1].romanization, "second reading")
        XCTAssertEqual(attached[2].romanization, "third reading")
    }
    func testCompanionRowsAreFoundByTimeInLongFiles() {
        // A long lyric file and a reading or translation file beside it, its
        // rows on time, a little early or late, too far off, or halfway
        // between two lines.
        let count = 20_000, offsets = [0, 0.1, -0.1, 0.17, 0.25, -0.3, 0.06]
        func stamp(_ seconds: Double) -> String {
            String(format: "[%02d:%05.2f]", Int(seconds) / 60, seconds.truncatingRemainder(dividingBy: 60))
        }
        let lines = (0..<count).map { LyricsFetcher.makeLine(text: "line \($0)", start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.5) }
        let companion = (0..<count).map { stamp(Double($0) * 0.5 + offsets[$0 % offsets.count]) + "row \($0)" }
            .joined(separator: "\n")
        let rows = LyricsFetcher.parseLRC(companion, trackDuration: 0)
        XCTAssertEqual(rows.count, count)
        let started = Date()
        let read = ImportedReadings.attachingReadings(companion, to: lines, duration: 0)
        // Comparing every line with every row took about half a minute here;
        // now reading the file takes most of the time.
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
        // Each line gets the row a scan of every row finds.
        for index in stride(from: 0, to: count, by: 233) {
            let start = lines[index].start
            let nearest = rows.min { abs($0.start - start) < abs($1.start - start) }
            let expected = nearest.flatMap { abs($0.start - start) <= 0.18 ? $0.text : nil }
            XCTAssertEqual(read[index].romanization, expected, lines[index].text)
        }
        XCTAssertGreaterThan(read.filter { $0.romanization != nil }.count, count / 2)
        // Halfway between two rows, the earlier one is taken, as a scan takes it.
        let between = LyricsFetcher.parseLRC("[00:01.00]A\n[00:02.00]B\n[00:03.00]C", trackDuration: 4)
        let halves = ImportedReadings.attachingReadings("[00:01.90]early\n[00:02.10]late\n[00:03.30]far", to: between, duration: 4)
        XCTAssertEqual(halves.map(\.romanization), [nil, "early", nil])
        XCTAssertNil(ImportedReadings.Companion([]).row(at: 1))
    }
    func testPinyinKeepsOriginalWordTimes() {
        let line = LyricsFetcher.Line(start: 1, end: 3, text: "你好", words: [.init(text: "你好", start: 1.2, end: 2.7)], isInstrumental: false, wordTimed: true)
        let result = LyricRomanizer.readings([line], options: .init(display: .below, language: .mandarin, toneMarks: false, preferSaved: false))
        XCTAssertEqual(result[0]?.first?.text.lowercased(), "ni hao")
        XCTAssertEqual(result[0]?.first?.start, 1.2)
        XCTAssertEqual(result[0]?.first?.end, 2.7)
    }
    func testSavedJyutpingIsUsedInsteadOfGeneratingPinyin() {
        let line = LyricsFetcher.Line(start: 1, end: 3, text: "你好", words: [.init(text: "你好", start: 1, end: 3)], isInstrumental: false, wordTimed: true, romanization: "nei5 hou2")
        let result = LyricRomanizer.readings([line], options: .init(display: .below, language: .automatic, toneMarks: true, preferSaved: true))
        XCTAssertEqual(LyricReadingPairs.match(result[0], to: line.words)[line.words[0].presentationID], "nei5 hou2")
    }
    func testSavedReadingsReplaceWordsWithoutMovingTheirTiming() {
        let words: [LyricsFetcher.Word] = [
            .init(text: "你", start: 1.2, end: 1.5),
            .init(text: "好", start: 2.1, end: 2.9),
        ]
        let line = LyricsFetcher.Line(start: 1, end: 3, text: "你好", words: words,
            isInstrumental: false, wordTimed: true, romanization: "nei5 hou2")
        let result = LyricRomanizer.readings([line], options: .init(
            display: .replace, language: .automatic, toneMarks: true, preferSaved: true))[0]
        XCTAssertEqual(result?.map(\.text), ["nei5", "hou2"])
        XCTAssertEqual(result?.map(\.start), words.map(\.start))
        XCTAssertEqual(result?.map(\.end), words.map(\.end))
    }
    func testJapaneseKanaDoesNotFallBackToMandarin() {
        let reading = LyricRomanizer.romanize("ありがとう", language: .japanese, toneMarks: false)
        XCTAssertTrue(reading.lowercased().contains("arigat"))
    }
}
