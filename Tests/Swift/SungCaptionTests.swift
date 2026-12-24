import SwiftUI
import XCTest
@testable import VersoCustom

/// The romanisation's own line, the backing vocals' row and the credits.
final class SungCaptionTests: XCTestCase {
    private func word(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Word { .init(text: text, start: start, end: end) }
    private func line(_ words: [LyricsFetcher.Word], spaced: Bool = false) -> LyricsFetcher.Line {
        .init(start: words[0].start, end: words[words.count - 1].end, text: words.map(\.text).joined(separator: spaced ? " " : ""), words: words, isInstrumental: false, wordTimed: true)
    }

    func testAReadingIsOneLineOfWholeWordsTimedByTheirLyric() {
        // 今日 is one word written in two parts: its reading is one too.
        let sung = line([word("今", 1, 1.2), word("日", 1.2, 1.5), word("は", 1.5, 1.7), word("雨", 1.8, 2.2)])
        let readings = [word("kyo", 1, 1.5), word("u", 1, 1.5), word("wa", 1.5, 1.7), word("ame", 1.8, 2.2)]
        let read = ReadingLine.words(readings, for: sung, glue: [false, true, true, true])
        XCTAssertEqual(read.map(\.text), ["kyou", "wa", "ame"])
        XCTAssertEqual(read[0].start, 1); XCTAssertEqual(read[0].end, 1.5); XCTAssertEqual(read[2].start, 1.8)
        XCTAssertEqual(read.map(\.id), [0, 1, 2])
    }
    func testLatinWordsInTheLineStayWholeAndALatinLineHasNone() {
        let mixed = line([word("ba", 1, 1.2), word("by", 1.2, 1.4), word("夢", 1.5, 2)])
        XCTAssertEqual(ReadingLine.words([word("ba", 1, 1.2), word("by", 1.2, 1.4), word("yume", 1.5, 2)], for: mixed, glue: [false, true, false]).map(\.text), ["baby", "yume"])
        let plain = line([word("hold", 1, 1.2), word("on", 1.2, 1.4)], spaced: true)
        XCTAssertTrue(ReadingLine.words(plain.words, for: plain, glue: []).isEmpty)
        XCTAssertTrue(ReadingLine.words(nil, for: plain, glue: []).isEmpty)
    }
    func testAWholeLineReadingIsSpreadOverTheLine() {
        let sung = line([word("夢ならば", 2, 4)])
        let read = ReadingLine.words([word("yume", 2, 4), word("naraba", 2, 4)], for: sung, glue: [])
        XCTAssertEqual(read.map(\.text), ["yume", "naraba"]); XCTAssertEqual(read[0].start, 2, accuracy: 0.01); XCTAssertLessThanOrEqual(read[1].end, 4.01); XCTAssertGreaterThan(read[1].start, read[0].start)
    }
    func testBackingVocalsAreNotReadWithTheLead() {
        let sung = line([word("夢", 1, 2), word("(雨)", 2, 3)]), aside = Set([sung.words[1].presentationID])
        let readings = [word("yume", 1, 2), word("(ame)", 2, 3)]
        XCTAssertEqual(ReadingLine.words(readings, for: sung, glue: [false, false], leaving: aside).map(\.text), ["yume"])
        XCTAssertEqual(ReadingLine.words(readings, for: sung, glue: [false, false]).map(\.text), ["yume", "ame"], "without brackets")
    }

    func testAWordFillsAsItIsSungAndComesBackDown() {
        let word = SungCaption.Word(id: 0, text: "yume", start: 1, end: 2)
        XCTAssertEqual(SungCaption.sung(word, at: 0.5), 0); XCTAssertEqual(SungCaption.sung(word, at: 1.5), 0.5, accuracy: 0.001); XCTAssertEqual(SungCaption.sung(word, at: 3), 1)
        XCTAssertEqual(SungCaption.lift(word, at: 0.8), 0); XCTAssertEqual(SungCaption.lift(word, at: 1.5), 1); XCTAssertEqual(SungCaption.lift(word, at: 3), 0)
    }
    func testRowsBreakWhereTheyMustAndGroupsStandApart() {
        let rows = CaptionRows.rows([40, 40, 40], parted: [false, false, true], within: 105, spacing: 5, parting: 20)
        XCTAssertEqual(rows.map { $0.items.map(\.index) }, [[0, 1], [2]]); XCTAssertEqual(rows[0].width, 85)
        XCTAssertEqual(CaptionRows.rows([40, 40, 40], parted: [false, false, true], within: 200, spacing: 5, parting: 20)[0].items.map(\.x), [0, 45, 105])
        XCTAssertEqual(CaptionRows.rows([400], parted: [false], within: 100, spacing: 5, parting: 20).count, 1)
    }

    func testBackingGroupsShareOneRowAndEachComesAsItAnswers() {
        let groups = [BackingVocals.Group(id: 0, text: "oh oh", start: 2, end: 2.6, words: [word("oh", 2, 2.3), word("oh", 2.3, 2.6)], glue: [false, false]),
                      BackingVocals.Group(id: 1, text: "yeah", start: 4, end: 4.4, words: [word("ye", 4, 4.2), word("ah", 4.2, 4.4)], glue: [false, true])]
        let row = BackingVocalLayer.words(groups)
        XCTAssertEqual(row.map(\.text), ["oh", "oh", "yeah"]); XCTAssertEqual(row.map(\.parted), [false, false, true])
        XCTAssertLessThan(row[0].appears, 2); XCTAssertEqual(row[2].appears, 4 - 0.26, accuracy: 0.001); XCTAssertEqual(row[2].end, 4.4)
    }

    func testALineThatIsAllBackingIsSetAsTheLeadWithoutItsBrackets() {
        let all = line([word("(la", 1, 1.3), word("la)", 1.3, 1.6)], spaced: true), some = line([word("stay", 2, 2.3), word("(oh)", 2.3, 2.6)], spaced: true)
        let led = BackingVocals.leading([all, some])
        XCTAssertEqual(led[0].text, "la la"); XCTAssertEqual(led[0].words.map(\.text), ["la", "la"]); XCTAssertEqual(led[1], some)
        XCTAssertEqual(BackingVocals.parting([false, true, true, true], of: [word("鳴", 0, 1), word("る", 1, 2), word("(ルル)", 2, 3), word("と", 3, 4)]), [false, true, false, false])
    }

    private func cues(_ texts: [String]) -> [LyricCreditCues.Cue] { texts.enumerated().map { .init(id: $0.offset, text: $0.element, start: 3 + 8 * Double($0.offset), end: 9 + 8 * Double($0.offset), words: []) } }

    func testCreditsAreARoleOverANameAndNobodyIsNamedTwice() {
        XCTAssertEqual(CreditTitles.title("Produced by: Juniper Hale/Otto Reed", id: 0), .init(id: 0, role: "Produced by", names: "Juniper Hale, Otto Reed"))
        XCTAssertEqual(CreditTitles.title("Written by Juniper Hale", id: 0), .init(id: 0, role: "Written by", names: "Juniper Hale"))
        XCTAssertEqual(CreditTitles.title("作词 : 某人", id: 0), .init(id: 0, role: "作词", names: "某人"))
        let titles = CreditTitles.titles(cues(["Lyrics by: Juniper Hale", "Composed by：Juniper Hale", "Mixed by: Otto Reed", "Produced by: juniper hale"]))
        XCTAssertEqual(titles, [.init(id: 0, role: "Lyrics · Music · Production", names: "Juniper Hale"), .init(id: 1, role: "Mixed by", names: "Otto Reed")])
    }
    func testCreditPagesNeverOverlapAndALongListGoesByInThrees() {
        let few = CreditTitles.pages(cues(["Lyrics by: A B", "Mixed by: C D"]))
        XCTAssertEqual(few.map(\.titles.count), [1, 1]); XCTAssertEqual(few[0].start, 3)
        let many = CreditTitles.pages(cues((0..<8).map { "Guitar: Player \($0)" }))
        XCTAssertEqual(many.map(\.titles.count), [3, 3, 2])
        for (a, b) in zip(many, many.dropFirst()) {
            let middle = (a.end + b.start) / 2 + 0.1
            XCTAssertLessThan(CreditTitles.level(of: a, place: 0, at: middle) + CreditTitles.level(of: b, place: 0, at: middle), 0.75)
        }
        XCTAssertLessThan(many.last!.end, 3 + 8 * 8 / 2)
        XCTAssertTrue(CreditTitles.pages([]).isEmpty)
    }
}
