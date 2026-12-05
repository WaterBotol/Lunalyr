import XCTest
@testable import VersoCustom

/// The Book layout: lyrics set inside prose on a book page, a highlighter
/// timed to the words, and a camera that reads down the page.
final class BookLayoutTests: XCTestCase {
    /// Pinned to Iowan Old Style, whatever the host's stored font.
    let metrics = BookMetrics.book

    /// An invented line, each word `step` seconds.
    func line(_ text: String, _ start: Double, step: Double = 0.3, gaps: [Int: Double] = [:]) -> LyricsFetcher.Line {
        var at = start
        let words = text.split(separator: " ").enumerated().map { index, part -> LyricsFetcher.Word in
            at += gaps[index] ?? 0
            defer { at += step }
            return LyricsFetcher.Word(text: String(part), start: at, end: at + step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: words.last?.end ?? start, text: text, words: words,
                                  isInstrumental: false, wordTimed: true)
    }

    lazy var song: [LyricsFetcher.Line] = [
        line("the kettle hums at half past nine", 1),
        line("I kept your jacket by the door", 4),
        line("all the streetlights know my name", 7),
        LyricsFetcher.Line(start: 9.5, end: 15, text: "", words: [], isInstrumental: true),
        line("paper boats along the kerb", 15),
        line("every one a thing you said", 18),
    ]

    func page(_ song: [LyricsFetcher.Line]? = nil, seed: Int = 7, prose: Bool = true,
              glue: [Int: [Bool]] = [:]) -> BookPage {
        BookPage.compose(song ?? self.song, glue: glue, seed: seed, title: "Half Past Nine", prose: prose, metrics: metrics)
    }

    /// The page's parts in reading order.
    func reading(_ page: BookPage) -> [BookPage.Part] { page.lines.flatMap(\.parts) }

    // MARK: Placing the lyric in the prose

    func testEachLyricIsSetWholeAndInOrderInsideTheProse() {
        let page = page()
        let parts = reading(page)
        XCTAssertGreaterThan(parts.filter { $0.lyric == nil }.count, 20, "prose around the lyrics")
        for row in [0, 1, 2, 4, 5] {
            let indices = parts.indices.filter { parts[$0].lyric?.row == row }
            XCTAssertFalse(indices.isEmpty, "line \(row) is on the page")
            // Contiguous: no prose inside a lyric.
            XCTAssertEqual(indices.last! - indices.first! + 1, indices.count, "line \(row) is unbroken")
            XCTAssertEqual(indices.map { parts[$0].text }.joined(separator: " "), song[row].text)
            XCTAssertEqual(indices.map { parts[$0].lyric!.index }, Array(0..<indices.count))
        }
        // The instrumental is not set, and the lines come in the order sung.
        XCTAssertNil(page.place(row: 3))
        XCTAssertEqual(page.places.map(\.row), [0, 1, 2, 4, 5])
        let firsts = page.places.map { row in parts.firstIndex { $0.lyric?.row == row.row }! }
        XCTAssertEqual(firsts, firsts.sorted())
    }

    func testTheSamePageForTheSameSongEveryTime() {
        XCTAssertEqual(page(seed: 7), page(seed: 7))
        XCTAssertNotEqual(reading(page(seed: 7)).map(\.text), reading(page(seed: 8)).map(\.text),
                          "another song reads differently")
    }

    func testShortLyricsSitOnOneLineOfType() {
        for seed in 0..<12 {
            for place in page(seed: seed).places {
                XCTAssertEqual(place.lines.count, 1, "seed \(seed), line \(place.row)")
            }
        }
    }

    func testALyricLongerThanTheMeasureWrapsAndItsFrameCoversEveryLine() {
        let long = Array(repeating: "and the long road ran down to the sea", count: 6).joined(separator: " ")
        let page = page([line(long, 1, step: 0.1)])
        let place = try! XCTUnwrap(page.place(row: 0))
        XCTAssertGreaterThanOrEqual(place.lines.count, 2)
        for number in place.lines {
            for part in page.lines[number].parts where part.lyric != nil {
                XCTAssertTrue(place.frame.insetBy(dx: -0.001, dy: -0.001).contains(CGPoint(x: part.x, y: page.lines[number].baseline)))
            }
        }
    }

    func testLinesAreJustifiedToTheMeasureExceptAParagraphsLast() {
        let page = page()
        var justified = 0
        for (number, line) in page.lines.enumerated() {
            let end = line.parts.last!.maxX
            XCTAssertLessThanOrEqual(end, metrics.column + 0.01, "line \(number) stays in the column")
            let next = page.lines.indices.contains(number + 1) ? page.lines[number + 1] : nil
            let paragraphEnds = next == nil || next!.parts.first!.x > 0.5
            // Over a page break a chapter may begin.
            if !paragraphEnds, next!.page == line.page {
                XCTAssertEqual(end, metrics.column, accuracy: 0.01, "line \(number) is justified")
                justified += 1
            }
        }
        XCTAssertGreaterThan(justified, 5)
    }

    func testGluedSyllablesStayTogetherWithNoSpace() {
        let song = [line("beau ti ful morning", 1)]
        let page = page(song, glue: [0: [false, true, true, false]])
        let parts = reading(page).filter { $0.lyric?.row == 0 }
        XCTAssertEqual(parts.map(\.spaced).dropFirst(), [false, false, true])
        XCTAssertEqual(parts[1].x, parts[0].maxX, accuracy: 0.001)
        XCTAssertEqual(parts[2].x, parts[1].maxX, accuracy: 0.001)
    }

    func testALineTimedLineSharesItsTimeAcrossItsWords() {
        let line = LyricsFetcher.Line(start: 10, end: 13, text: "carry me out to the sea", words: [], isInstrumental: false)
        let words = BookPage.timedWords(line)
        XCTAssertEqual(words.map(\.text), ["carry", "me", "out", "to", "the", "sea"])
        XCTAssertEqual(words.first!.start, 10, accuracy: 0.0001)
        XCTAssertEqual(words.last!.end, 13, accuracy: 0.0001)
        XCTAssertEqual(zip(words, words.dropFirst()).filter { $0.end > $1.start + 0.0001 }.count, 0)
        // Timed only at its start: swept at a speaking pace, not across the whole gap.
        var open = line
        open.end = 40
        open.endFromNextLine = true
        XCTAssertLessThan(BookPage.timedWords(open).last!.end, 13)
    }

    func testTheVerseAsAParagraphHasNoProse() {
        let page = page(prose: false)
        XCTAssertTrue(reading(page).allSatisfy { $0.lyric != nil })
        XCTAssertEqual(page.places.count, 5)
    }

    // MARK: Timing the highlight

    func testTheStrokeFollowsTheWordsAsTheyAreSung() throws {
        let page = page()
        let parts = reading(page).filter { $0.lyric?.row == 1 }
        let first = try XCTUnwrap(parts.first?.lyric), last = try XCTUnwrap(parts.last?.lyric)
        XCTAssertTrue(BookHighlight.strokes(page, row: 1, at: first.start - 0.01).isEmpty, "nothing before the line")

        let midFirst = BookHighlight.strokes(page, row: 1, at: (first.start + first.end) / 2)
        XCTAssertEqual(midFirst.count, 1)
        XCTAssertGreaterThan(midFirst[0].to, parts[0].x)
        XCTAssertLessThan(midFirst[0].to, parts[0].maxX)
        XCTAssertFalse(midFirst[0].finished)

        // Each word is covered once it has been sung, and not before.
        for (k, part) in parts.enumerated() {
            let lyric = part.lyric!
            let after = BookHighlight.strokes(page, row: 1, at: lyric.end + 0.001)
            XCTAssertGreaterThanOrEqual(after.map(\.to).max()!, part.maxX, "word \(k) covered")
            if k + 1 < parts.count {
                XCTAssertLessThan(after.map(\.to).max()!, parts[k + 1].maxX, "word \(k + 1) not yet")
            }
        }
        let done = BookHighlight.strokes(page, row: 1, at: last.end + 5)
        XCTAssertTrue(done.allSatisfy(\.finished), "it stays on the page, finished")
        XCTAssertGreaterThan(done.map(\.to).max()!, parts.last!.maxX)
    }

    func testTheStrokeOnlyGrowsAndIsAPureFunctionOfTime() {
        let page = page()
        var reach = -Double.infinity
        for step in 0...400 {
            let time = 3.9 + Double(step) * 0.01
            let strokes = BookHighlight.strokes(page, row: 1, at: time)
            let to = strokes.map(\.to).max() ?? -.infinity
            XCTAssertGreaterThanOrEqual(to, reach - 1e-9, "at \(time)")
            reach = to
            XCTAssertEqual(strokes, BookHighlight.strokes(page, row: 1, at: time))
        }
    }

    func testThePenLiftsAtALongPauseAndTheStrokesOverlap() {
        let song = [line("hold the line and hold your breath", 1, gaps: [4: 0.8])]
        let page = page(song)
        let strokes = BookHighlight.strokes(page, row: 0, at: 10)
        XCTAssertEqual(strokes.count, 2)
        XCTAssertLessThan(strokes[1].from, strokes[0].to, "the second starts back over the first")
        XCTAssertNotEqual(strokes[0].seed, strokes[1].seed)
    }

    func testInTheParagraphOnlyTheWordBeingSungIsHighlighted() {
        let page = page(prose: false)
        let parts = reading(page).filter { $0.lyric?.row == 0 }
        let third = parts[2].lyric!
        let strokes = BookHighlight.strokes(page, row: 0, at: (third.start + third.end) / 2, mode: .word)
        let shown = strokes.filter { $0.opacity > 0.5 }
        XCTAssertEqual(shown.count, 1)
        XCTAssertGreaterThan(shown[0].to, parts[2].x)
        XCTAssertLessThan(shown[0].from, parts[2].x)
        // Long after, nothing stays.
        XCTAssertTrue(BookHighlight.strokes(page, row: 0, at: 30, mode: .word).isEmpty)
    }

    func testTheHighlighterIsAPastelOfTheCoverOrYellow() {
        XCTAssertEqual(BookHighlight.colour(album: nil), BookHighlight.yellow)
        XCTAssertEqual(BookHighlight.colour(album: OKLab(l: 0.5, chroma: 0.01, hue: 1)), BookHighlight.yellow)
        let pastel = BookHighlight.colour(album: OKLab(l: 0.45, chroma: 0.2, hue: 4.2))
        XCTAssertGreaterThan(pastel.l, 0.85)
        XCTAssertLessThanOrEqual(pastel.chroma, 0.111)
        // The same hue, however the angle is written.
        XCTAssertEqual(cos(pastel.hue), cos(4.2), accuracy: 0.05)
        XCTAssertEqual(sin(pastel.hue), sin(4.2), accuracy: 0.05)
    }

    // MARK: The camera

    /// Where a point of the page lands on the stage (no tilt or roll).
    func onStage(_ point: CGPoint, camera: BookCamera, em: CGFloat, stage: CGSize) -> CGPoint {
        let scale = em * CGFloat(camera.zoom)
        return CGPoint(x: stage.width / 2 + (point.x - camera.centre.x) * scale,
                       y: stage.height * BookCamera.focusHeight + (point.y - camera.centre.y) * scale)
    }

    /// A song long enough to fill a few pages.
    lazy var longSong: [LyricsFetcher.Line] = {
        let words = ["the kettle hums at half past nine", "I kept your jacket by the door",
                     "all the streetlights know my name", "so I walk a little more", "paper boats along the kerb",
                     "every one a thing you said", "tell me when the river turns", "I'll be waiting up ahead"]
        return (0..<44).map { line(words[$0 % words.count], 1 + Double($0) * 2.6) }
    }()

    func view(_ stage: CGSize) -> (em: CGFloat, view: CGSize) {
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        return (em, CGSize(width: stage.width / em, height: stage.height / em))
    }

    func testTheChapterIsSetInPagesThatOpenInSpreads() {
        let page = page(longSong)
        XCTAssertTrue(page.bound)
        XCTAssertGreaterThanOrEqual(page.pageCount, 4, "the long song runs over a spread")
        // Page 0 is the end of the chapter before: prose only.
        XCTAssertTrue(page.lines.filter { $0.page == 0 }.allSatisfy { $0.parts.allSatisfy { $0.lyric == nil } })
        XCTAssertFalse(page.lines.filter { $0.page == 0 }.isEmpty)
        XCTAssertEqual(page.places.first?.page, 1, "the chapter opens on a right-hand page")
        for number in 0..<page.pageCount {
            let lines = page.lines.filter { $0.page == number }
            XCTAssertLessThanOrEqual(lines.count, metrics.linesPerPage + 1, "page \(number)")
            for line in lines {
                XCTAssertGreaterThanOrEqual(line.baseline, metrics.firstBaseline - 0.001)
                XCTAssertLessThanOrEqual(line.baseline, metrics.lastBaseline + metrics.leading + 0.001)
            }
        }
        for place in page.places {
            XCTAssertTrue(place.lines.allSatisfy { page.lines[$0].page == place.page }, "line \(place.row) is on one page")
        }
        // Left pages to the left of the spine, right pages to its right.
        XCTAssertLessThan(page.origin(page: 2).x + metrics.column, 0)
        XCTAssertGreaterThan(page.origin(page: 3).x, 0)
        XCTAssertEqual(page.folio(1) % 2, 1, "a right-hand page has an odd number")
        XCTAssertFalse(self.page(prose: false).bound, "the verse as a paragraph is a loose sheet")
    }

    func testTheSungLineIsInViewOnTheLaptopAndTheMonitor() {
        let longer = song + [line("if the morning asks for us and the evening never answers back", 21)]
        for page in [page(longer), page(longSong)] {
            for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)] {
                let (em, view) = view(stage)
                for place in page.places {
                    let frame = page.spreadFrame(place)
                    // Until the dissolve to the next page may begin.
                    for time in [place.start, place.start + 0.5, place.end - 0.15] {
                        let camera = BookCamera.at(time, page: page, view: view, drift: true)
                        let topLeft = onStage(CGPoint(x: frame.minX, y: frame.minY), camera: camera, em: em, stage: stage)
                        let bottomRight = onStage(CGPoint(x: frame.maxX, y: frame.maxY), camera: camera, em: em, stage: stage)
                        XCTAssertGreaterThan(topLeft.x, stage.width * 0.02, "\(stage) line \(place.row) at \(time)")
                        XCTAssertLessThan(bottomRight.x, stage.width * 0.98, "\(stage) line \(place.row) at \(time)")
                        XCTAssertGreaterThan(topLeft.y, stage.height * 0.2, "\(stage) line \(place.row) at \(time)")
                        XCTAssertLessThan(bottomRight.y, stage.height * 0.8, "\(stage) line \(place.row) at \(time)")
                    }
                }
            }
        }
    }

    func testTheCameraGlidesWithoutAJumpAndDissolvesToTheNextPage() {
        let page = page(longSong)
        let (_, view) = view(CGSize(width: 1728, height: 1117))
        var last = BookCamera.shots(0, page: page, view: view)
        var dissolves = 0
        for step in 1...12000 {
            let time = Double(step) / 100
            let shots = BookCamera.shots(time, page: page, view: view)
            if shots.count == 2 {
                dissolves += 1
                XCTAssertEqual(shots[1].page, shots[0].page + 1, "on to the next page")
            }
            if let now = shots.last, let before = last.last, now.page == before.page {
                let moved = hypot(now.camera.centre.x - before.camera.centre.x, now.camera.centre.y - before.camera.centre.y)
                XCTAssertLessThan(moved, 0.3, "no jump at \(time)")
            }
            last = shots
        }
        XCTAssertGreaterThan(dissolves, 0, "the long song turns a page")
        // Never away from a page while its last line is sung.
        for (a, b) in zip(page.places, page.places.dropFirst()) where a.page != b.page {
            let (start, length) = BookCamera.dissolve(after: a, into: b)
            XCTAssertGreaterThanOrEqual(start, a.end - 0.1)
            XCTAssertLessThanOrEqual(start + length, max(b.start + 0.2, start + 0.3) + 0.001)
            XCTAssertEqual(BookCamera.shots(a.end - 0.15, page: page, view: view).last?.page, a.page)
            XCTAssertEqual(BookCamera.shots(b.start + 0.21, page: page, view: view), BookCamera.shots(b.start + 0.21, page: page, view: view).filter { $0.page == b.page })
        }
    }

    func testTheCameraReadsDownThePageAndKeepsAcrossToItsColumn() {
        let page = page(longSong)
        let (_, view) = view(CGSize(width: 1728, height: 1117))
        for (a, b) in zip(page.places, page.places.dropFirst()) where a.page == b.page {
            var lastY = -Double.infinity
            let x = BookCamera.across(page: a.page, page: page, view: view)
            for step in 0...40 {
                let time = BookCamera.key(a) + (BookCamera.key(b) - BookCamera.key(a)) * Double(step) / 40
                let camera = BookCamera.at(time, page: page, view: view, drift: false)
                XCTAssertEqual(Double(camera.centre.x), x, accuracy: 0.001, "no sideways lurch for line \(b.row)")
                XCTAssertGreaterThanOrEqual(Double(camera.centre.y), lastY - 0.0001, "never back up the page")
                lastY = Double(camera.centre.y)
            }
        }
        // The page in view whole, spine to outer edge.
        let x = BookCamera.across(page: 1, page: page, view: view)
        XCTAssertLessThan(x - Double(view.width) / 2, 0, "the spine's side in view")
        XCTAssertGreaterThan(x + Double(view.width) / 2, metrics.pageWidth, "the outer edge in view")
    }

    func testTheGlideNeverOvershootsAKey() {
        let keys: [(Double, Double)] = [(0, 0), (1, 1.4), (1.2, 1.4), (4, 3), (4.5, 10)]
        var last = -1.0
        for step in 0...500 {
            let value = BookCamera.glide(keys, at: Double(step) / 100)
            XCTAssertGreaterThanOrEqual(value, last - 1e-9)
            XCTAssertLessThanOrEqual(value, 10 + 1e-9)
            if (1...1.2).contains(Double(step) / 100) { XCTAssertEqual(value, 1.4, accuracy: 1e-9, "held between equal keys") }
            last = value
        }
        for key in keys { XCTAssertEqual(BookCamera.glide(keys, at: key.0), key.1, accuracy: 1e-9) }
    }

    func testTheHandHeldDriftIsBoundedContinuousAndNotPeriodic() {
        var last = BookCamera.wander(0, 1)
        var values: [Double] = []
        for step in 1...6000 {
            let value = BookCamera.wander(Double(step) / 100, 1)
            XCTAssertLessThanOrEqual(abs(value), 1)
            XCTAssertLessThan(abs(value - last), 0.05, "no jump at \(step)")
            last = value
            values.append(value)
        }
        XCTAssertNotEqual(BookCamera.wander(3.3, 1), BookCamera.wander(3.3, 2), "each axis wanders its own way")
        XCTAssertGreaterThan(values.max()! - values.min()!, 0.8, "it does wander")
    }

    func testTheFocusPullsOntoEachLineAsItBegins() throws {
        let page = page()
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let first = try XCTUnwrap(page.place(row: 0)), second = try XCTUnwrap(page.place(row: 1))
        let before = BookCamera.at(second.start - BookCamera.pullLead - 0.01, page: page, view: view, drift: false)
        XCTAssertEqual(before.focus, Double(page.spreadFrame(first).midY), accuracy: 0.001, "still on the line before")
        let after = BookCamera.at(second.start - BookCamera.pullLead + BookCamera.pull + 0.01, page: page, view: view, drift: false)
        XCTAssertEqual(after.focus, Double(page.spreadFrame(second).midY), accuracy: 0.001, "on the new line as it is sung")
    }

    func testTheParagraphFramingShowsTheWholeColumn() {
        let stage = CGSize(width: 800, height: 500)
        XCTAssertEqual(BookCamera.Framing.automatic(stage: stage), .paragraph)
        XCTAssertEqual(BookCamera.Framing.automatic(stage: CGSize(width: 1728, height: 1117)), .closeUp)
        let em = BookCamera.typeSize(stage: stage, framing: .paragraph)
        XCTAssertLessThan(CGFloat(metrics.column) * em, stage.width)
    }
}
