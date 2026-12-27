import SwiftUI
import XCTest
@testable import VersoCustom

/// The Book layout: lyrics set inside prose on a book page, a highlighter
/// timed to the words, and a camera that jumps across an endless wall of
/// text from line to line.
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
              glue: [Int: [Bool]] = [:], title: String? = "Half Past Nine") -> BookPage {
        BookPage.compose(song ?? self.song, glue: glue, seed: seed, title: title, prose: prose, metrics: metrics)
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
                let line = page.lines[number]
                XCTAssertTrue(place.frame.insetBy(dx: -0.001, dy: -0.001).contains(CGPoint(x: line.x + part.x, y: line.baseline)))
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
            if !paragraphEnds {
                XCTAssertEqual(end, metrics.column, accuracy: 0.01, "line \(number) is justified")
                justified += 1
            }
        }
        XCTAssertGreaterThanOrEqual(justified, page.lines.count - 1)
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

    func testEachLineHasARowOfTheWallAndTheNextReadsOnDownIt() throws {
        let page = page()
        let wall = try XCTUnwrap(page.wall)
        XCTAssertEqual(wall.rows.count, page.places.count, "a row to each line")
        for place in page.places {
            let line = page.lines[place.lines[0]]
            let row = Int((line.baseline / metrics.leading).rounded())
            let cell = BookWall.Cell(x: Int(((line.x - wall.left(0, row: row)) / wall.pitch).rounded()), y: row)
            XCTAssertTrue(wall.kept.contains(cell))
            // The page's line is the wall's line there.
            XCTAssertEqual(wall.line(cell), line)
        }
        for (a, b) in zip(page.places, page.places.dropFirst()) {
            let rows = (b.frame.midY - a.frame.midY) / metrics.leading
            XCTAssertGreaterThan(rows, 1.5, "line \(b.row) is under the last, a line of prose between")
            if b.start - a.end < BookPage.restGap {
                XCTAssertLessThan(rows, 5.5, "line \(b.row): a few lines under the last, in view with it")
                XCTAssertLessThan(max(a.frame.maxX, b.frame.maxX) - min(a.frame.minX, b.frame.minX), BookWall.together + 4)
            }
        }
    }

    /// The owner's "ensure the next line's area is always visible from the
    /// current line": a long song with breaks, on the laptop, the monitor
    /// and at the largest lyric size: while each line is sung, it and the
    /// next line's place (its opening words, if it is long) are on screen.
    /// A long song: quick lines and slow, breaks, and backing vocals at a
    /// line's start, middle and end, wider than it, after a break, and alone.
    lazy var long: [LyricsFetcher.Line] = {
        var long: [LyricsFetcher.Line] = []
        let texts = ["the kettle hums at half past nine", "(oh) I kept your jacket by the door", "run run run",
                     "all the streetlights know my name and every one of them is calling", "so I walk (walk) a little more",
                     "paper boats along the kerb (along the kerb)", "hold on", "(ooh ooh ooh)",
                     "every one a thing you said and never meant to say out loud",
                     "say it (say it twice, say it twice and mean it)"]
        var at = 2.0
        for k in 0..<64 {
            long.append(line(texts[k % texts.count], at, step: k % 3 == 0 ? 0.14 : 0.3))
            at = long.last!.end + (k % 11 == 10 ? 9 : k % 4 == 0 ? 0.1 : 0.9)
        }
        return long
    }()

    /// The lines of the page holding `row`'s lifted backing vocals.
    func lifted(_ page: BookPage, row: Int) -> [BookPage.Line] {
        guard let place = page.place(row: row) else { return [] }
        return page.lines.enumerated().filter { number, line in
            !place.lines.contains(number) && line.parts.contains { $0.lyric?.row == row }
        }.map(\.element)
    }

    func testTheNextLinesPlaceIsInViewWhileALineIsSung() throws {
        let page = page(long, seed: 23)
        XCTAssertEqual(page.places.count, 64)
        // Lifted backing has a line of the wall to itself, just over its lead,
        // and no other two lyric lines are set next to each other.
        let wall = try XCTUnwrap(page.wall)
        XCTAssertGreaterThan(page.places.filter { !lifted(page, row: $0.row).isEmpty }.count, 15)
        for y in wall.rows.keys where wall.rows[y + 1] != nil {
            let upper = page.lines.filter { abs($0.baseline - wall.baseline(y)) < 0.01 }.flatMap(\.parts).compactMap(\.lyric)
            let lower = page.lines.filter { abs($0.baseline - wall.baseline(y + 1)) < 0.01 }.flatMap(\.parts).compactMap(\.lyric)
            XCTAssertTrue(upper.allSatisfy(\.backing), "row \(y): only backing over a lead")
            XCTAssertEqual(Set(upper.map(\.row)), Set(lower.map(\.row)), "row \(y): its own lead's")
        }
        for (a, b) in zip(page.places, page.places.dropFirst()) {
            XCTAssertGreaterThan(b.frame.midY, a.frame.midY + metrics.leading * 1.5, "line \(b.row) reads on down the wall")
        }
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)] {
            for size in [1.0, 1.5] {
                let em = BookCamera.typeSize(stage: stage, framing: .closeUp) * size
                let view = CGSize(width: stage.width / em, height: stage.height / em)
                for (a, b) in zip(page.places, page.places.dropFirst()) where b.start - a.end < BookPage.restGap {
                    let shown = CGRect(x: b.frame.minX, y: b.frame.minY, width: min(b.frame.width, BookWall.opening + 2), height: b.frame.height)
                    // Its backing, lifted over it.
                    let over = lifted(page, row: a.row).flatMap { line in line.parts.filter { $0.lyric?.row == a.row }.map {
                        CGRect(x: line.x + $0.x, y: line.baseline - BookPage.inkTop, width: $0.width, height: BookPage.inkTop + BookPage.inkBottom)
                    } }.reduce(CGRect.null) { $0.union($1) }
                    let frames = [("line \(a.row)", a.frame), ("next line \(b.row)", shown)] + (over.isNull ? [] : [("backing \(a.row)", over)])
                    for time in stride(from: a.start + 0.8, through: min(a.end, b.start - BookCamera.lead), by: 0.25) {
                        let camera = BookCamera.at(time, page: page, view: view, drift: true)
                        for (what, frame) in frames {
                            let topLeft = onStage(CGPoint(x: frame.minX, y: frame.minY), camera: camera, em: em, stage: stage)
                            let bottomRight = onStage(CGPoint(x: frame.maxX, y: frame.maxY), camera: camera, em: em, stage: stage)
                            let label = "\(stage) ×\(size) \(what) at \(time)"
                            XCTAssertGreaterThan(topLeft.x, 0, label)
                            XCTAssertLessThan(bottomRight.x, stage.width, label)
                            XCTAssertGreaterThan(topLeft.y, 0, label)
                            XCTAssertLessThan(bottomRight.y, stage.height, label)
                        }
                    }
                }
            }
        }
    }

    /// The owner's "try to keep book lines near center": while a line is sung
    /// its middle is within a little of the stage's.
    func testTheSungLineStaysNearTheMiddle() throws {
        let page = page(long, seed: 23)
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)] {
            let em = BookCamera.typeSize(stage: stage, framing: .closeUp), view = CGSize(width: stage.width / em, height: stage.height / em)
            for place in page.places where !place.backing {
                let camera = BookCamera.at(min(place.start + 0.9, place.end), page: page, view: view, drift: false)
                let middle = onStage(CGPoint(x: place.frame.midX, y: place.frame.midY), camera: camera, em: em, stage: stage)
                XCTAssertEqual(middle.x / stage.width, 0.5, accuracy: 0.07, "\(stage) line \(place.row)")
            }
        }
    }

    /// The owner's "for instrumentals just make the line after appear where
    /// the instrumentals end": after each break the camera, drifting on
    /// down the prose, comes to the next line's place as it goes back to
    /// the singing, and lands there without a jump.
    func testAfterABreakTheNextLineIsWhereTheDriftEnds() throws {
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        for (song, seed) in [(song, 7), (fast, 7), (long, 23)] {
            let page = page(song, seed: seed)
            let stops = BookCamera.stops(page, view: view, framing: .closeUp)
            for (a, b) in zip(page.places, page.places.dropFirst()) where b.start - a.end >= BookPage.restGap {
                let rest = try XCTUnwrap(stops.first { $0.roam != nil && $0.set > a.start && $0.set < b.start })
                let roam = try XCTUnwrap(rest.roam)
                let onto = try XCTUnwrap(stops.first { $0.roam == nil && $0.focus == b.start })
                // Where the drift alone would be, partway into the move back.
                let from = BookCamera.at(rest.set, page: page, view: view, drift: false).centre
                let offset = roam.offset(onto.set + BookCamera.move * BookCamera.Roam.landing - rest.set)
                let drifted = CGPoint(x: from.x + offset.x, y: from.y + offset.y)
                XCTAssertEqual(drifted.x, b.frame.midX, accuracy: 0.05, "line \(b.row) across")
                XCTAssertEqual(drifted.y, b.frame.midY, accuracy: metrics.leading / 2 + 0.05, "line \(b.row) down")
                // As the camera sets off onto it, it is all but there: a
                // landing, not a jump.
                let set = BookCamera.at(onto.set, page: page, view: view, drift: false).centre
                XCTAssertLessThan(hypot(set.x - b.frame.midX, set.y - b.frame.midY), 4, "line \(b.row)")
                // And it eases in from the drift, no faster than a quick drift.
                var fastest = 0.0
                for step in stride(from: onto.set - 0.5, through: onto.set + onto.span, by: 1.0 / 60) {
                    let p = BookCamera.at(step, page: page, view: view, drift: false).centre
                    let q = BookCamera.at(step + 1.0 / 60, page: page, view: view, drift: false).centre
                    fastest = max(fastest, hypot(q.x - p.x, q.y - p.y) * 60)
                }
                XCTAssertLessThan(fastest, BookCamera.Roam.pace * 2.5, "line \(b.row): landing")
            }
        }
    }

    /// A row's text across `chunks`, as one run.
    func run(_ wall: BookWall, row: Int, _ chunks: ClosedRange<Int>) -> String {
        chunks.map { chunk in
            let line = wall.line(.init(x: chunk, y: row))
            var text = ""
            for part in line.parts { text += (part.spaced ? " " : "") + part.text }
            return text
        }.joined(separator: " ")
    }

    func testTheWallRunsOnInEveryDirectionAndReadsOnAcrossTheLines() throws {
        let page = page()
        let wall = try XCTUnwrap(page.wall)
        for cell in wall.cells(in: CGRect(x: -80, y: -20, width: 160, height: 40)) {
            let line = wall.line(cell)
            XCTAssertEqual(line, wall.line(cell), "the same every time")
            XCTAssertEqual(line.x, wall.left(cell.x, row: cell.y), accuracy: 0.001)
            XCTAssertEqual(line.baseline, wall.baseline(cell.y), accuracy: 0.001)
            // Full to the measure, so the lines run on edge to edge.
            XCTAssertEqual(line.parts.last!.maxX, metrics.column, accuracy: 0.01, "\(cell)")
        }
        // Each row is one run of whole sentences, either side of its anchor.
        for row in [-7, 0, 3, 11] {
            let text = run(wall, row: row, -4...4)
            let whole = BookProse.bridges.filter { text.contains($0) }
            XCTAssertGreaterThanOrEqual(whole.count, 6, "row \(row): \(text)")
        }
        // And a lyric's row: its lead, lyric and closing read on whole too.
        let first = try XCTUnwrap(page.places.first)
        let cell = page.lines[first.lines[0]]
        let row = Int((cell.baseline / metrics.leading).rounded()), chunk = Int((cell.x / wall.pitch).rounded())
        let text = run(wall, row: row, (chunk - 2)...(chunk + 2))
        XCTAssertTrue(text.contains("the kettle hums at half past nine."), text)
        XCTAssertGreaterThanOrEqual(BookProse.bridges.filter { text.contains($0) }.count, 2, text)
    }

    func testReadingsSitOverTheirWordsWithoutRunningIntoEachOther() throws {
        var song = self.song
        song[1] = line("海の 見える 町", song[1].start, step: 0.45)
        let romanized: [Int: [LyricsFetcher.Word]] = [1: [.init(text: "umi no", start: 0, end: 0), .init(text: "mieru", start: 0, end: 0),
                                                          .init(text: "machi", start: 0, end: 0)]]
        let readings = BookReading.lines(song, romanized: romanized)
        XCTAssertEqual(readings[1], .words(["umi no", "mieru", "machi"]))
        let page = page(song)
        let measure = BookMeasure(metrics: .book)
        let notes = BookReading.notes(try XCTUnwrap(readings[1]), row: 1, page: page, width: { measure.width($0) })
        XCTAssertEqual(notes.map(\.text), ["umi no", "mieru", "machi"])
        let place = try XCTUnwrap(page.place(row: 1))
        let line = page.lines[place.lines[0]]
        let parts = line.parts.filter { $0.lyric?.row == 1 }
        for (note, part) in zip(notes, parts) {
            XCTAssertLessThan(note.baseline, line.baseline - 0.7, "over the word")
            // Within the highlighter's band, and clear of the line above.
            XCTAssertGreaterThan(note.baseline - note.size * 0.7, line.baseline + BookReading.bandTop - 0.02)
            XCTAssertEqual(note.start, part.lyric?.start)
            XCTAssertEqual(note.x + measure.width(note.text) * note.size / 2, line.x + part.x + part.width / 2, accuracy: 0.8, "over its middle")
        }
        for (a, b) in zip(notes, notes.dropFirst()) {
            XCTAssertGreaterThan(b.x, a.x + measure.width(a.text) * a.size, "\(a.text) and \(b.text) don't touch")
        }
    }

    /// The owner's "romanisation should just have the word burn fade in as
    /// its sung": nothing of one before its word, then all of it at once,
    /// in the word's own time.
    func testAReadingBurnsInAsItsWordIsSung() throws {
        var song = self.song
        song[1] = line("海の 見える 町", song[1].start, step: 0.45)
        let page = page(song), measure = BookMeasure(metrics: .book), place = try XCTUnwrap(page.place(row: 1))
        let notes = BookReading.notes(.words(["umi no", "mieru", "machi"]), row: 1, page: page, width: { measure.width($0) })
        // One over the whole line comes word by word too, along with the
        // words under it.
        let whole = BookReading.notes(.whole("umi no mieru machi"), row: 1, page: page, width: { measure.width($0) })
        XCTAssertEqual(whole.map(\.text), ["umi", "no", "mieru", "machi"])
        XCTAssertEqual(whole.map(\.start), whole.map(\.start).sorted()); XCTAssertEqual(whole[0].start, place.start, accuracy: 1e-9)
        XCTAssertEqual(whole.last!.end, place.end, accuracy: 0.01)
        for (a, b) in zip(whole, whole.dropFirst()) {
            XCTAssertEqual(b.x - a.x, (measure.width(a.text) + measure.width(" ")) * a.size, accuracy: 1e-9)
            XCTAssertLessThan(a.start, b.start)
        }
        for note in notes + whole {
            func burnt(_ t: Double) -> Double { BookInk.burnt(start: note.start, end: note.end, time: t) }
            XCTAssertEqual(burnt(note.start - 0.1), 0)
            XCTAssertGreaterThan(burnt(note.start + 0.05), 0); XCTAssertLessThan(burnt(note.start + 0.2), 1, "slow enough to be seen")
            XCTAssertEqual(burnt(max(note.end, note.start + BookInk.sung.lowerBound)), 1)
        }
    }

    /// The owner's "highlighting variation in non-english songs is kinda bad they all use the same thing".
    func testLinesWithReadingsAndTranslationsAreMarkedInManyWays() {
        let texts = ["古い 駅の 時計", "雨の 匂い", "窓を あけて", "君の 名前", "遠い 海の 音", "白い 息が", "窓を あけて", "靴を ぬいで", "手紙は まだ"]
        let song = texts.enumerated().map { line($1, 5 + Double($0) * 4) }
        for seed in [1, 7, 41, 977] {
            let ways = page(song, seed: seed).places.map { page(song, seed: seed).marks[$0.row]!.annotated }
            for (a, b) in zip(ways, ways.dropFirst()) { XCTAssertNotEqual(a, b, "no two lines running marked alike") }
            XCTAssertEqual(ways[2], ways[6], "a line that comes back is marked as before")
            XCTAssertEqual(Set(ways[0..<4].map { "\($0)" }).count, 4, "each way before any twice")
            XCTAssertTrue(ways.allSatisfy { $0.kind == .band }, "the highlighter is always on the lyric")
        }
    }

    func testCrowdedReadingsShareTheRoomOutEvenly() {
        // Two far too wide for their places are centred over both together.
        let spots = BookReading.spread([(0.5, 2), (1.5, 2)], gap: 0.1)
        XCTAssertEqual(spots[1], spots[0] + 2.1, accuracy: 1e-9)
        XCTAssertEqual((spots[0] + spots[1] + 2) / 2, 1, accuracy: 0.001)
        // With room, each is over its own.
        XCTAssertEqual(BookReading.spread([(1, 1), (4, 1)], gap: 0.1), [0.5, 3.5])
    }

    func testATranslationHasTheLineBelowItsLyric() throws {
        let page = page(), measure = BookMeasure(metrics: .book)
        let texts = Dictionary(uniqueKeysWithValues: page.places.map { ($0.row, "what the line means, in other words") })
        let glosses = BookGloss.set(texts, page: page, width: { measure.italic.width($0) })
        XCTAssertEqual(glosses.count, page.places.count)
        for gloss in glosses {
            let place = try XCTUnwrap(page.place(row: gloss.row))
            let line = page.lines[try XCTUnwrap(place.lines.last)]
            XCTAssertEqual(gloss.baseline, line.baseline + page.metrics.leading, accuracy: 1e-9)
            XCTAssertEqual(gloss.x + gloss.width / 2, Double(place.frame.midX), accuracy: 5)
            // Never on a row a lyric is on.
            XCTAssertFalse(page.lines.contains { abs($0.baseline - gloss.baseline) < 0.01 && $0.parts.contains { $0.lyric != nil } })
            // The prose has given way before the words come.
            XCTAssertEqual(gloss.cleared(at: gloss.start - BookCamera.lead), 0)
            XCTAssertEqual(gloss.cleared(at: gloss.start - BookCamera.lead + BookGloss.clearing), 1)
            XCTAssertEqual(gloss.reveal(at: gloss.start - BookCamera.lead + BookGloss.clearing * 0.5), 0)
        }
        // A long one is set smaller, to stay on the screen.
        let long = BookGloss.set([0: String(repeating: "a long line of words ", count: 4)], page: page, width: { measure.italic.width($0) })
        XCTAssertLessThan(try XCTUnwrap(long.first).size, BookGloss.size)
        XCTAssertLessThanOrEqual(try XCTUnwrap(long.first).width, BookGloss.widest + 0.01)
    }

    func testAReadingThatCannotBeSplitByWordGoesOverTheWholeLine() {
        let romanized: [Int: [LyricsFetcher.Word]] = [0: [.init(text: "a reading of the line", start: 0, end: 0)]]
        XCTAssertEqual(BookReading.lines(song, romanized: romanized)[0], .whole("a reading of the line"))
        // A word that reads as itself gets none.
        let same = song[0].words.map { LyricsFetcher.Word(text: $0.text, start: 0, end: 0) }
        if !same.isEmpty { XCTAssertNil(BookReading.lines(song, romanized: [0: same])[0]) }
    }

    func testEachWordInksInWellBeforeItIsSungInAWaveAlongTheLine() throws {
        let page = page()
        for place in page.places {
            let lyrics = place.lines.flatMap { page.lines[$0].parts.compactMap(\.lyric) }.filter { $0.row == place.row }
            var last = -Double.infinity
            for lyric in lyrics {
                XCTAssertEqual(BookInk.progress(lyric, place: place, time: place.start - 2), 0, "not there before the line comes")
                XCTAssertEqual(BookInk.progress(lyric, place: place, time: lyric.start - BookInk.ahead + 0.001), 1, accuracy: 1e-6, "in with time to read it before it is sung")
                // Each word starts after the one before.
                let from = stride(from: place.start - 2, to: lyric.start, by: 0.01)
                    .first { BookInk.progress(lyric, place: place, time: $0) > 0 } ?? lyric.start
                XCTAssertGreaterThanOrEqual(from, last)
                last = from
                var before = 0.0
                for t in stride(from: place.start - 2, through: lyric.start, by: 0.02) {
                    let p = BookInk.progress(lyric, place: place, time: t)
                    XCTAssertGreaterThanOrEqual(p, before, "it only darkens")
                    before = p
                }
            }
            XCTAssertLessThan(last - (place.start - 1), 1.6, "the whole line comes in quickly")
        }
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

    /// The owner: "can the highlighting feel more real in terms of look
    /// and animation". A hand eases from one word's pace into the next's,
    /// and fresh ink dries behind the pen.
    func testTheHandEasesThePenAndItsInkDries() {
        let page = page()
        let place = try! XCTUnwrap(page.place(row: 1))
        let frame = 1.0 / 60
        // (From the moment both pens are on the page.)
        let from = place.start + 0.3
        func heads(_ draw: (Double) -> [BookHighlight.Stroke]) -> [Double] {
            stride(from: from, through: place.end + 1, by: frame).map { draw($0).map(\.to).max() ?? -1 }
        }
        let sung = heads { BookHighlight.strokes(page, row: 1, at: $0) }
        let drawn = heads { BookHighlight.pen(page, row: 1, at: $0) }
        XCTAssertFalse(sung.contains(-1) || drawn.contains(-1))
        func jolt(_ heads: [Double]) -> Double {
            let speeds = zip(heads.dropFirst(), heads).map { ($0 - $1) / frame }
            return zip(speeds.dropFirst(), speeds).map { abs($0 - $1) }.max() ?? 0
        }
        XCTAssertLessThan(jolt(drawn), jolt(sung) * 0.5, "no sudden change of pace")
        // Only ever onward, never far from the singing, done when it is.
        for (k, (a, b)) in zip(drawn, sung).enumerated() {
            if k > 0 { XCTAssertGreaterThanOrEqual(a, drawn[k - 1] - 1e-9) }
            XCTAssertLessThan(abs(a - b), 0.9, "at \(from + Double(k) * frame)")
        }
        XCTAssertEqual(drawn.last!, sung.last!, accuracy: 1e-9)
        // Fresh just behind a moving pen; all dry a moment after.
        let moving = BookHighlight.pen(page, row: 1, at: (place.start + place.end) / 2)
        let fresh = try! XCTUnwrap(moving.last?.dry)
        XCTAssertLessThan(fresh, moving.last!.to)
        XCTAssertGreaterThanOrEqual(fresh, moving.last!.from)
        XCTAssertTrue(BookHighlight.pen(page, row: 1, at: place.end + BookHighlight.drying + BookHighlight.hand + 0.05)
            .allSatisfy { $0.dry == nil })
        XCTAssertEqual(BookHighlight.pen(page, row: 1, at: 4.6), BookHighlight.pen(page, row: 1, at: 4.6))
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

    func testTheSungLineIsInViewOnTheLaptopAndTheMonitor() {
        let longer = song + [line("if the morning asks for us and the evening never answers back", 21),
                             line("and if the morning asks for us again and the evening never answers back I will keep on walking past the harbour lights until the tide comes in", 26, step: 0.2)]
        let page = page(longer)
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)] {
            let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
            let view = CGSize(width: stage.width / em, height: stage.height / em)
            for place in page.places {
                // From the line's start (the camera has all but arrived) to its end.
                for time in [place.start, place.start + 0.5, place.end] {
                    let camera = BookCamera.at(time, page: page, view: view, drift: true)
                    let topLeft = onStage(CGPoint(x: place.frame.minX, y: place.frame.minY), camera: camera, em: em, stage: stage)
                    let bottomRight = onStage(CGPoint(x: place.frame.maxX, y: place.frame.maxY), camera: camera, em: em, stage: stage)
                    XCTAssertGreaterThan(topLeft.x, stage.width * 0.04, "\(stage) line \(place.row) at \(time)")
                    XCTAssertLessThan(bottomRight.x, stage.width * 0.96, "\(stage) line \(place.row) at \(time)")
                    XCTAssertGreaterThan(topLeft.y, stage.height * 0.2)
                    XCTAssertLessThan(bottomRight.y, stage.height * 0.8)
                }
            }
        }
    }

    /// A fast verse: lines a second or so apart, quick words, one line
    /// straight after another, and one not timed by the word.
    lazy var fast: [LyricsFetcher.Line] = {
        var lines = [line("the kettle hums at half past nine", 1)]
        var at = 4.0
        for (k, text) in ["run run run to the corner", "catch the bus before it goes", "jump the puddle", "grab the rail",
                          "say my name and say it twice", "never mind the rain"].enumerated() {
            lines.append(line(text, at, step: 0.13))
            at = lines.last!.end + (k == 2 ? 0.02 : 0.35)
        }
        lines.append(LyricsFetcher.Line(start: at, end: at + 1.1, text: "hold on hold on", words: [],
                                        isInstrumental: false, wordTimed: false))
        lines.append(line("and breathe again", at + 1.2, step: 0.3))
        return lines
    }()

    /// A lyric's place is never blank before it is sung: prose of the
    /// book's own fills its run on each line, no wider than the run, and
    /// fades out as the lyric's words ink in.
    func testEachLyricsPlaceHoldsProseUntilItIsSung() {
        let page = page(fast)
        for place in page.places {
            for number in place.lines {
                let line = page.lines[number]
                let lyric = line.parts.filter { $0.lyric?.row == place.row }
                guard let first = lyric.first, let last = lyric.last else { continue }
                let cover = page.covers[number]?.first { $0.row == place.row }
                XCTAssertNotNil(cover, "line \(place.row): prose stands in its place")
                guard let cover, let from = cover.parts.first?.x, let to = cover.parts.last?.maxX else { continue }
                XCTAssertTrue(cover.parts.allSatisfy { $0.lyric == nil && !$0.text.isEmpty })
                XCTAssertGreaterThan(from, first.x - 0.05, "line \(place.row): kept within the lyric's run")
                XCTAssertLessThan(to, last.maxX + 0.15, "line \(place.row): kept within the lyric's run")
                // Shown in full before the line, gone once it is sung.
                let before = line.parts.map { $0.lyric == nil ? 1.0 : 0 }
                let after = line.parts.map { _ in 1.0 }
                XCTAssertEqual(BookInk.covered(cover, line: line, inked: before).min(), 1)
                XCTAssertEqual(BookInk.covered(cover, line: line, inked: after).max(), 0)
            }
        }
    }

    /// Stand-in prose reads as the book: a run ending where one of its
    /// sentences ends, its stop left to the line (never "the." or "was..").
    func testStandInProseEndsWhereASentenceEnds() {
        let japanese = ["海の見える町で", "君の名前を呼んだ", "夜明けまで歩いた"].enumerated().map { line($0.element, 4 + Double($0.offset) * 3.5) }
        for page in [page(), page(fast), page(long, seed: 23), page(japanese)] {
            for (number, covers) in page.covers {
                for cover in covers {
                    let last = cover.parts.last?.text ?? ""
                    XCTAssertFalse(last.last.map { ".,;:!?。、，！？…".contains($0) } ?? true, "line \(number): \(cover.parts.map(\.text))")
                    // Every word of the run is the book's own.
                    let sentences = page.metrics.language.bridges.joined(separator: " ")
                    XCTAssertTrue(cover.parts.allSatisfy { sentences.contains($0.text) }, "\(cover.parts.map(\.text))")
                }
            }
        }
    }

    /// Unspaced and glued (Japanese), backing vocals in full-width brackets
    /// are lifted the same way, the lead set close up.
    func testJapaneseBackingVocalsAreLiftedToo() throws {
        var song = ["海の見える町で", "君の名前を呼んだ", "夜明けまで歩いた"].enumerated().map { line($0.element, 4 + Double($0.offset) * 3.5) }
        let words = ["君を", "（ずっと）", "待って", "た"].enumerated().map {
            LyricsFetcher.Word(text: $0.element, start: 15 + Double($0.offset) * 0.4, end: 15.35 + Double($0.offset) * 0.4)
        }
        song.append(LyricsFetcher.Line(start: 15, end: 16.6, text: words.map(\.text).joined(), words: words,
                                       isInstrumental: false, wordTimed: true))
        let page = page(song, glue: [3: [false, false, false, true]])
        XCTAssertEqual(page.metrics.language, .japanese)
        let place = try XCTUnwrap(page.place(row: 3))
        let lead = place.lines.flatMap { page.lines[$0].parts.filter { $0.lyric?.row == 3 } }
        XCTAssertEqual(lead.map(\.text), ["君を", "待って", "た"])
        XCTAssertFalse(lead.last!.spaced, "た glued to the word before it")
        let above = lifted(page, row: 3)
        XCTAssertEqual(above.flatMap { $0.parts.filter { $0.lyric?.row == 3 } }.map(\.text), ["ずっと"])
        XCTAssertEqual(above.first?.baseline ?? 0, page.lines[place.lines[0]].baseline - page.metrics.leading, accuracy: 1e-9)
    }

    func testAFastLineIsSetJustUnderTheLastOne() {
        let page = page(fast)
        XCTAssertEqual(page.places.count, 9)
        for (a, b) in zip(page.places.dropFirst(), page.places.dropFirst(2)) {
            XCTAssertLessThan(max(a.frame.maxX, b.frame.maxX) - min(a.frame.minX, b.frame.minX), BookWall.together + 4,
                              "line \(b.row) under line \(a.row), the two in view together")
            let rows = abs(b.frame.midY - a.frame.midY) / metrics.leading
            XCTAssertGreaterThan(rows, 1.5, "line \(b.row): a line of prose between")
            XCTAssertLessThan(rows, 5.5, "line \(b.row): a few lines away, in view together")
        }
    }

    func testAFastLineIsInFrameAndHeldStillWhileItIsSung() {
        let page = page(fast)
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)] {
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let stops = BookCamera.stops(page, view: view, framing: .closeUp)
        for place in page.places.dropFirst() {
            // Until the camera sets off for the next line (just under it, in view too).
            let leaves = stops.first { $0.set > place.start }?.set ?? .infinity
            // From just after the line starts to its end: the whole line in
            // frame, with room, and the camera all but still.
            // (Once it has landed: the first comes from across the wall.)
            let onto = stops.first { $0.focus == place.start }.map { max(place.start + 0.15, $0.set + $0.span) }
            var times = stride(from: onto ?? place.start + 0.15, through: place.end, by: 0.05).map { $0 }
            if times.isEmpty { times = [place.end] }
            for time in times {
                let camera = BookCamera.at(time, page: page, view: view, drift: false)
                let a = onStage(CGPoint(x: place.frame.minX, y: place.frame.minY), camera: camera, em: em, stage: stage)
                let b = onStage(CGPoint(x: place.frame.maxX, y: place.frame.maxY), camera: camera, em: em, stage: stage)
                // Once the camera sets off for the next, still on screen.
                let margin = time < leaves ? 1.0 : 0.0
                XCTAssertGreaterThan(a.x, stage.width * 0.04 * margin, "line \(place.row) at \(time)")
                XCTAssertLessThan(b.x, stage.width * (1 - 0.04 * margin), "line \(place.row) at \(time)")
                XCTAssertGreaterThan(a.y, stage.height * 0.2 * margin, "line \(place.row) at \(time)")
                XCTAssertLessThan(b.y, stage.height * (1 - 0.2 * margin), "line \(place.row) at \(time)")
                guard time < leaves else { continue }
                let before = BookCamera.at(time - 1.0 / 60, page: page, view: view, drift: false)
                // In lines of type a second, whatever the screen.
                let speed = hypot(camera.centre.x - before.centre.x, camera.centre.y - before.centre.y) * 60 * camera.zoom
                XCTAssertLessThan(speed, 6, "\(stage) line \(place.row) at \(time): the camera sweeps \(speed) ems/s")
            }
        }
        }
    }

    func testTheCameraJumpsToEachLineQuicklyAndSettlesExactly() {
        let page = page()
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        // Still on a line (but for the hand), never a cut: each move
        // is a fast travel of a second or so; in a break it drifts.
        let stops = BookCamera.stops(page, view: view, framing: .closeUp)
        var last = BookCamera.at(0, page: page, view: view, drift: false)
        for step in 1...2400 {
            let time = Double(step) / 100
            let camera = BookCamera.at(time, page: page, view: view, drift: false)
            let moved = hypot(camera.centre.x - last.centre.x, camera.centre.y - last.centre.y)
            let latest = stops.dropFirst().last { time > $0.set }
            let travelling = stops.dropFirst().contains { $0.roam == nil && time > $0.set && time < $0.set + $0.span + 0.01 }
            if travelling || latest?.roam != nil {
                XCTAssertLessThan(moved, 7, "a travel, not a cut, at \(time)")
            } else {
                XCTAssertEqual(moved, 0, accuracy: 1e-9, "held on the line at \(time)")
            }
            last = camera
        }
        // Each line is framed exactly once the camera has arrived (with the
        // next line's place, `testTheNextLinesPlaceIsInViewWhileALineIsSung`).
        for place in page.places.dropFirst() {
            let stop = try! XCTUnwrap(stops.first { $0.roam == nil && $0.focus == place.start })
            let arrived = stop.set + stop.span + 0.01
            let camera = BookCamera.at(arrived, page: page, view: view, drift: false)
            let target = stop.camera
            XCTAssertEqual(camera.centre.x, target.centre.x, accuracy: 1e-9)
            XCTAssertEqual(camera.centre.y, target.centre.y, accuracy: 1e-9)
            XCTAssertEqual(camera.zoom, target.zoom, accuracy: 1e-9)
        }
    }

    /// The owner's "the screen moves away before highlighting is done":
    /// the camera stays on each line until its highlighter has reached the
    /// end of it, slow lines, fast ones and lines straight after another.
    func testTheCameraStaysOnALineUntilItsHighlightIsDone() throws {
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        // Lines that end just before the next begins, at a slow and a quick pace.
        let close = [line("the kettle hums at half past nine", 1), line("I kept your jacket by the door", 3.4),
                     line("all the streetlights know my name", 5.6, step: 0.4), line("so I walk a little more", 8.5)]
        for song in [song, close, fast] {
            let page = page(song)
            let stops = BookCamera.stops(page, view: view, framing: .closeUp)
            for (a, b) in zip(page.places, page.places.dropFirst()) where b.start > a.end {
                // The move to the next line, or a break's drift, sets off
                // only once the stroke has finished.
                let leaves = try XCTUnwrap(stops.first { $0.focus == b.start || ($0.roam != nil && $0.set > a.start) })
                XCTAssertGreaterThanOrEqual(leaves.set, a.end + BookCamera.hold - 1e-9, "line \(a.row) left before its highlight was done")
                XCTAssertTrue(BookHighlight.strokes(page, row: a.row, at: a.end).last?.finished ?? false)
                // And it still gets onto the next line soon after it starts.
                XCTAssertLessThanOrEqual(leaves.set + leaves.span, max(b.start, a.end + BookCamera.hold) + BookCamera.shortest + 1e-9,
                                         "line \(b.row)")
                XCTAssertLessThanOrEqual(leaves.set + leaves.span, b.start + 1.1, "line \(b.row) landed on soon after it starts")
            }
        }
    }

    /// Down to the next line it hardly draws back; a long way (with
    /// Reduce Motion, across a break) it does, more the further it goes.
    func testTheCameraDrawsBackOnlyOnALongWay() throws {
        let page = page()
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let second = try XCTUnwrap(page.place(row: 1))
        let stop = try XCTUnwrap(BookCamera.stops(page, view: view, framing: .closeUp).first { $0.roam == nil && $0.focus == second.start })
        let arrived = stop.camera
        let zooms = (0...Int(stop.span * 100)).map { BookCamera.at(stop.set + Double($0) / 100, page: page, view: view, drift: false).zoom }
        let first = try XCTUnwrap(BookCamera.stops(page, view: view, framing: .closeUp).first { $0.roam == nil && $0.focus == page.places[0].start })
        XCTAssertGreaterThan(zooms.min()!, min(first.camera.zoom, arrived.zoom) * 0.97, "a glide down a few lines")
        let after = try XCTUnwrap(page.place(row: 4))
        let back = try XCTUnwrap(BookCamera.stops(page, view: view, framing: .closeUp).first { $0.roam == nil && $0.focus == after.start })
        let across = (0...Int(back.span * 100)).map {
            BookCamera.at(back.set + Double($0) / 100, page: page, view: view, drift: false, roams: false).zoom
        }
        XCTAssertLessThan(across.min()!, back.camera.zoom * 0.985, "it draws back on a long way")
        XCTAssertGreaterThan(across.min()!, back.camera.zoom * 0.6, "but not far")
        XCTAssertGreaterThan(zooms.max()!, arrived.zoom * 1.005, "and punches in a little as it lands")
        XCTAssertLessThan(zooms.max()!, arrived.zoom * 1.1)
    }

    func testEachJumpSwingsWellPastAndSettlesWithoutSwingingAgain() {
        let page = page()
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let stops = BookCamera.stops(page, view: view, framing: .closeUp)
        // From line to line (a break's drift sets off from wherever it got to).
        for (from, to) in zip(stops, stops.dropFirst()) where from.roam == nil && to.roam == nil {
            let a = from.camera.centre, b = to.camera.centre
            let length = hypot(b.x - a.x, b.y - a.y)
            // How far past the stop, along the way, through the move.
            let past = (0...160).map { step -> Double in
                let c = BookCamera.at(to.set + Double(step) / 100, page: page, view: view, drift: false).centre
                return ((c.x - a.x) * (b.x - a.x) + (c.y - a.y) * (b.y - a.y)) / length - length
            }
            let furthest = past.max()!, top = past.firstIndex(of: furthest)!
            // A line just under: a little past; across a long way, well past.
            XCTAssertGreaterThan(furthest, min(4, length * 0.1), "it swings past, at \(to.set)")
            XCTAssertLessThan(furthest, max(length * 0.6, 0.5), "in proportion to a short way, at \(to.set)")
            XCTAssertLessThan(furthest, BookCamera.overshoot + 1e-9, "by a set amount, however far it came")
            XCTAssertGreaterThan(past[top...].min()!, -0.05, "and settles back without swinging again")
            for (x, y) in zip(past[top...], past[top...].dropFirst()) { XCTAssertLessThanOrEqual(y, x + 1e-9, "straight back") }
            XCTAssertEqual(past.last!, 0, accuracy: 1e-9, "and lands on it")
        }
    }

    func testInABreakTheCameraDriftsOnOverTheProseFindingNothing() throws {
        // (No title or credits: no introduction to come to rest on at the end.)
        let page = page(title: nil)
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        func inView(_ place: BookPage.Place, _ camera: BookCamera) -> Bool {
            let a = onStage(CGPoint(x: place.frame.minX, y: place.frame.minY), camera: camera, em: em, stage: stage)
            let b = onStage(CGPoint(x: place.frame.maxX, y: place.frame.maxY), camera: camera, em: em, stage: stage)
            return b.x > 0 && a.x < stage.width && b.y > 0 && a.y < stage.height
        }
        // The test song's break: "all the streetlights" ends before 9, the next line is at 15.
        XCTAssertEqual(page.rests.count, 2, "one in the break, one after the last line")
        XCTAssertTrue(page.rests.allSatisfy { $0.roam != nil }, "no credits to come to rest on")
        let stops = BookCamera.stops(page, view: view, framing: .closeUp)
        let next = try XCTUnwrap(page.place(row: 4))
        let back = try XCTUnwrap(stops.first { $0.focus == next.start }).set
        for rest in page.rests {
            let until = rest == page.rests.last ? rest.set + 30 : back
            for time in stride(from: rest.set + 0.05, to: until, by: 0.05) {
                let camera = BookCamera.at(time, page: page, view: view, drift: false)
                // Away from the lines it read down within a few seconds, and
                // onto none but the place of the next line (and the one
                // under it) as it gets there at the end.
                let ahead = page.places.filter { $0.start > rest.set }.prefix(2)
                for place in page.places where inView(place, camera) {
                    if ahead.contains(place) {
                        XCTAssertGreaterThan(time, back - 5, "line \(place.row) in view only as the drift ends, at \(time)")
                    } else {
                        XCTAssertLessThan(time, rest.set + 5.5, "line \(place.row) still in view at \(time)")
                        XCTAssertLessThan(place.end, rest.set, "came on line \(place.row) at \(time)")
                    }
                }
                // Never still and never fast: easing off, then a steady drift.
                let before = BookCamera.at(time - 0.05, page: page, view: view, drift: false)
                let speed = hypot(camera.centre.x - before.centre.x, camera.centre.y - before.centre.y) / 0.05
                XCTAssertLessThan(speed, BookCamera.Roam.pace * 1.6, "at \(time)")
                if time > rest.set + 1.5 { XCTAssertGreaterThan(speed, BookCamera.Roam.pace * 0.6, "still drifting at \(time)") }
                // The focus goes along with it.
                if time > rest.set + 1.5 { XCTAssertEqual(camera.focus, Double(camera.centre.y), accuracy: 0.6) }
            }
        }
        // Back on the next line as it is sung.
        let onto = try XCTUnwrap(stops.first { $0.focus == next.start }).camera.centre
        let camera = BookCamera.at(next.start + 0.4, page: page, view: view, drift: false)
        XCTAssertLessThan(hypot(camera.centre.x - onto.x, camera.centre.y - onto.y), BookCamera.overshoot)
        // A short gap between lines is not a break.
        XCTAssertFalse(page.rests.contains { $0.set > 2 && $0.set < 7 })
        // With Reduce Motion it holds on the line it left.
        let left = BookCamera.at(page.rests[0].set, page: page, view: view, drift: false, roams: false)
        for time in [11.0, 12.5] {
            XCTAssertEqual(BookCamera.at(time, page: page, view: view, drift: false, roams: false), left)
        }
        // The app draws the drift at full rate, from where the page's lines end.
        XCTAssertTrue(BookPage.roams(song, at: 11))
        var timed = song
        timed[2] = LyricsFetcher.Line(start: 7, end: 15, endFromNextLine: true, text: "all the streetlights know my name",
                                      words: [], isInstrumental: false)
        timed.remove(at: 3)
        XCTAssertTrue(BookPage.roams(timed, at: 11), "a line timed at its start ends at a speaking pace")
        XCTAssertFalse(BookPage.roams(timed, at: 8))
        XCTAssertFalse(BookPage.roams(song, at: 5))
        XCTAssertTrue(BookPage.roams(song, at: 30))
    }

    func testCreditsAreStillCameToRestOn() {
        let page = BookPage.compose(song.map { var l = $0; l.start += 8; l.end += 8
                                               l.words = l.words.map { .init(text: $0.text, start: $0.start + 8, end: $0.end + 8) }; return l },
                                    seed: 7, title: "Half Past Nine", metrics: metrics, credits: ["Written by: A. Person"])
        XCTAssertNotNil(page.colophon)
        XCTAssertNil(page.rests[0].roam, "the camera comes to rest on the credits")
        XCTAssertNotNil(page.rests[1].roam)
    }

    func testTheCameraOvershootsALittleAndSettlesExactly() {
        XCTAssertEqual(BookCamera.travel(0), 0)
        XCTAssertEqual(BookCamera.travel(1), 1)
        let samples = (0...1000).map { BookCamera.travel(Double($0) / 1000) }
        let peak = samples.max()!
        XCTAssertGreaterThan(peak, 1.15, "it is springy")
        XCTAssertLessThan(peak, 1.3)
        // It has all but arrived when the line begins.
        XCTAssertEqual(BookCamera.travel(BookCamera.lead / BookCamera.move), 1, accuracy: 0.12)
        for (a, b) in zip(samples, samples.dropFirst()) { XCTAssertLessThan(abs(b - a), 0.01, "no step") }
    }

    func testTheHandHeldCameraMovesVisiblyOnALine() throws {
        let page = page()
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let second = try XCTUnwrap(page.place(row: 1)), third = try XCTUnwrap(page.place(row: 2))
        let still = BookCamera.target(second, page: page, view: view, framing: .closeUp)
        let stops = BookCamera.stops(page, view: view, framing: .closeUp)
        let onto = try XCTUnwrap(stops.first { $0.focus == second.start }), off = try XCTUnwrap(stops.first { $0.focus == third.start })
        let held = stride(from: onto.set + onto.span, to: off.set, by: 0.02)
            .map { BookCamera.at($0, page: page, view: view).centre }
        let xs = held.map { $0.x - still.centre.x }, ys = held.map { $0.y - still.centre.y }
        XCTAssertGreaterThan(max(xs.max()! - xs.min()!, ys.max()! - ys.min()!), 0.1, "it moves about while on the line")
        XCTAssertLessThan(xs.map(abs).max()!, 1.6, "but keeps the line in view")
        XCTAssertLessThan(ys.map(abs).max()!, 1.0)
        // And quicker than a slow drift: it shakes a little within each second.
        let wobble = zip(held, held.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }.reduce(0, +) / Double(held.count) / 0.02
        XCTAssertGreaterThan(wobble, 0.2, "ems a second")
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
        XCTAssertEqual(before.focus, Double(first.frame.midY), accuracy: 0.001, "still on the line before")
        let after = BookCamera.at(second.start - BookCamera.pullLead + BookCamera.pull + 0.01, page: page, view: view, drift: false)
        XCTAssertEqual(after.focus, Double(second.frame.midY), accuracy: 0.001, "on the new line as it is sung")
    }

    func testTheParagraphFramingShowsTheWholeColumn() {
        let stage = CGSize(width: 800, height: 500)
        XCTAssertEqual(BookCamera.Framing.automatic(stage: stage), .paragraph)
        XCTAssertEqual(BookCamera.Framing.automatic(stage: CGSize(width: 1728, height: 1117)), .closeUp)
        let em = BookCamera.typeSize(stage: stage, framing: .paragraph)
        XCTAssertLessThan(CGFloat(metrics.column) * em, stage.width)
    }

    // MARK: Highlighters and prose

    /// The owner's "sometimes doesnt do the full height": the band is
    /// measured on each face's letters, so it covers Latin, Han, kana and
    /// hangul alike, whatever their size.
    func testTheHighlighterCoversTheFullHeightOfEachFace() {
        for language in [BookLanguage.english, .japanese, .simplifiedChinese, .korean] {
            let metrics = BookMetrics.book.written(in: language)
            let ink = metrics.ink, band = metrics.band
            XCTAssertLessThan(band.top, ink.top, "\(language): over the tallest letters")
            XCTAssertGreaterThan(ink.top - band.top, 0.02)
            XCTAssertLessThan(ink.top - band.top, 0.08, "\(language): not far over them")
            XCTAssertGreaterThan(band.bottom, 0.1, "\(language): down to the baseline and a little under")
            XCTAssertGreaterThan(band.bottom - band.top, 0.9, "\(language): the type's whole height")
        }
        // Han, kana and hangul stand taller than Latin: their band goes higher.
        XCTAssertLessThan(BookMetrics.book.written(in: .japanese).band.top, BookMetrics.book.band.top - 0.04)
        // Latin as it was.
        XCTAssertEqual(BookMetrics.book.band.top, -0.8, accuracy: 0.03)
        XCTAssertEqual(BookMetrics.book.band.bottom, 0.22, accuracy: 0.03)
    }

    func testHighlightsVaryFromLineToLineAndAChorusKeepsItsOwn() {
        let words = ["paper boats along the kerb", "every one a thing you said", "I kept your jacket by the door",
                     "all the streetlights know my name", "lights on the river", "half past nine and counting"]
        var song: [LyricsFetcher.Line] = []
        for k in 0..<24 {
            let text = k % 4 == 3 ? "and still the chorus comes around" : words[(k * 5) % words.count] + " \(k)"
            song.append(line(text, 4 + Double(k) * 3))
        }
        let page = page(song)
        let marks = page.places.map { page.marks[$0.row]! }
        XCTAssertEqual(marks.count, 24)
        for (a, b) in zip(marks, marks.dropFirst()) { XCTAssertNotEqual(a.colour, b.colour, "no two lines running in one colour") }
        XCTAssertGreaterThanOrEqual(Set(marks.map { "\($0.colour)" }).count, 4, "a set of colours")
        XCTAssertEqual(Set(marks.map(\.kind)), [.band, .underline], "full-height bands and underlines, never a stripe partway up")
        XCTAssertTrue(marks.contains { $0.double }, "now and then a band gone over twice")
        // The chorus line keeps its mark wherever the line before allows it.
        let chorus = page.places.filter { song[$0.row].text.hasPrefix("and still") }.map { page.marks[$0.row]! }
        XCTAssertGreaterThanOrEqual(Dictionary(grouping: chorus, by: { "\($0.colour)" }).values.map(\.count).max()!, 4)
        // The same page every time.
        XCTAssertEqual(self.page(song).marks, page.marks)
    }

    func testTheProseLeadsIntoALineWithoutAColon() {
        for lead in BookProse.leads { XCTAssertFalse(lead.contains(":"), lead) }
        let parts = reading(page())
        for (index, part) in parts.enumerated() where part.lyric?.index == 0 && index > 0 {
            XCTAssertFalse(parts[index - 1].text.hasSuffix(":"), "no colon before \(part.text)")
        }
    }

    // MARK: A book in the song's language

    func testTheBookIsWrittenInTheSongsLanguage() {
        func of(_ texts: [String]) -> BookLanguage { BookLanguage.of(texts.enumerated().map { line($0.element, Double($0.offset) * 3) }) }
        XCTAssertEqual(of(["I kept your jacket by the door", "all the streetlights know my name"]), .english)
        XCTAssertEqual(of(["海の見える町で", "君の名前を呼んだ", "夜明けまで歩いた"]), .japanese)
        XCTAssertEqual(of(["我在海边等你", "风吹过这座城市", "灯一盏一盏亮起来"]), .simplifiedChinese)
        XCTAssertEqual(of(["바다가 보이는 마을에서", "너의 이름을 불렀어", "새벽까지 걸었어"]), .korean)
        XCTAssertEqual(of(["caminaba sola por la playa", "y el viento me decía tu nombre", "hasta que llegó la mañana"]), .spanish)
        // An English song with one line in Japanese stays English.
        XCTAssertEqual(of(["I kept your jacket by the door", "all the streetlights know my name", "paper boats along the kerb",
                           "every one a thing you said", "and still the chorus comes around", "海の見える町"]), .english)
        XCTAssertEqual(page().metrics.language, .english)
    }

    func testEachLanguageHasItsOwnQuietProseWithoutColons() {
        for language in BookLanguage.allCases {
            XCTAssertGreaterThanOrEqual(language.bridges.count, 30, "\(language)")
            XCTAssertGreaterThanOrEqual(language.leads.count, 6, "\(language)")
            XCTAssertEqual(Set(language.bridges).count, language.bridges.count, "\(language) repeats itself")
            for lead in language.leads {
                XCTAssertFalse(lead.contains(":") || lead.contains("："), "\(language): \(lead)")
            }
            if language != .english { XCTAssertNotEqual(language.bridges, BookProse.bridges, "\(language)") }
        }
        // Traditional Chinese is its own, in corner brackets.
        XCTAssertTrue(BookLanguage.traditionalChinese.bridges.contains { $0.contains("車站") })
        XCTAssertTrue(BookLanguage.traditionalChinese.leads.allSatisfy { $0.hasSuffix("「") })
    }

    func testAJapaneseSongIsSetInJapaneseWithoutSpacesAndWithKinsoku() {
        let song = ["海の見える町で", "君の名前を呼んだ", "夜明けまで歩いた", "誰もいない駅で", "また明日って言った"]
            .enumerated().map { line($0.element, 4 + Double($0.offset) * 3.5) }
        let page = page(song)
        XCTAssertEqual(page.metrics.language, .japanese)
        XCTAssertEqual(page.metrics.face, "HiraMinProN-W3")
        XCTAssertEqual(page.places.count, 5)
        var lines = page.lines
        // And the prose around them, from the wall.
        if let wall = page.wall {
            for place in page.places { for k in -3...3 { lines.append(wall.line(BookWall.Cell(x: k, y: Int(round(place.frame.midY / page.metrics.leading)) + 2))) } }
        }
        var prose = 0
        for line in lines {
            let text = line.parts.map(\.text).joined()
            XCTAssertFalse(line.parts.contains { $0.spaced && $0.lyric == nil }, "no spaces in Japanese prose: \(text)")
            if let first = line.parts.first?.text.first { XCTAssertFalse(BookLanguage.closingMarks.contains(first), "starts with \(first): \(text)") }
            if let last = line.parts.last?.text.last { XCTAssertFalse(BookLanguage.opening.contains(last), "ends with \(last): \(text)") }
            prose += line.parts.filter { $0.lyric == nil }.count
            // Justified to the measure, give or take a hanging stop.
            if let end = line.parts.last?.maxX, line.parts.count > 4 { XCTAssertLessThan(end, page.metrics.column + 1.05) }
        }
        XCTAssertGreaterThan(prose, 100)
        // A lyric a lead runs into is quoted, and the quotation closed.
        let parts = page.lines.flatMap(\.parts)
        for place in page.places {
            guard let first = parts.firstIndex(where: { $0.lyric?.row == place.row }),
                  let last = parts.lastIndex(where: { $0.lyric?.row == place.row }) else { return XCTFail() }
            let opened = first > 0 && parts[first - 1].text.hasSuffix("「")
            if opened { XCTAssertEqual(parts[last + 1].text, "」") }
            else if last + 1 < parts.count { XCTAssertEqual(parts[last + 1].text, "。") }
        }
        XCTAssertGreaterThan(page.metrics.ascent, 0.8)
        XCTAssertLessThan(page.metrics.ascent, 0.95)
    }

    func testJapaneseProseRunsOnAcrossTheWallWithoutGaps() throws {
        let song = ["夜明け まで 歩いた", "君の 名前を 呼んだ", "海の 見える 町で", "また 明日って 言った", "誰も いない 駅で",
                    "ひとり 傘を さした", "窓の 外は 雨", "あの 歌を 覚えてる"].enumerated().map { line($0.element, 4 + Double($0.offset) * 3) }
        let glue = Dictionary(uniqueKeysWithValues: song.indices.map { ($0, song[$0].words.indices.map { $0 > 0 }) })
        let page = BookPage.compose(song, glue: glue, seed: 41, prose: true, metrics: metrics)
        let wall = try XCTUnwrap(page.wall)
        let rows = page.lines.map { Int(round($0.baseline / page.metrics.leading)) }
        for y in (rows.min()! - 30)...(rows.max()! + 30) {
            for x in -7...7 {
                let line = wall.line(BookWall.Cell(x: x, y: y))
                let text = line.parts.map(\.text).joined()
                guard let first = line.parts.first, let last = line.parts.last else { XCTFail("row \(y) chunk \(x) empty"); continue }
                // Each line of type fills its chunk, and the next chunk starts where it ends.
                XCTAssertEqual(first.x, 0, accuracy: 0.01, "row \(y) chunk \(x) starts late: \(text)")
                XCTAssertGreaterThan(last.maxX, page.metrics.column - 0.01, "row \(y) chunk \(x) ends short: \(text)")
                XCTAssertEqual(wall.left(x + 1) - wall.left(x), page.metrics.column, accuracy: 0.001)
                // Spread evenly: no gap much wider than the rest.
                let gaps = zip(line.parts, line.parts.dropFirst()).map { $1.x - $0.maxX }
                if let widest = gaps.max(), let least = gaps.min() {
                    XCTAssertLessThan(widest - least, 0.3, "row \(y) chunk \(x) has a gap: \(text)")
                }
            }
        }
    }

    func testProseGivesWayAWordAtATime() {
        // Prose giving way together goes a word at a time, all of it in the end.
        for index in 0..<9 {
            XCTAssertEqual(BookInk.staggered(0, index: index, seed: 3), 0)
            XCTAssertEqual(BookInk.staggered(1, index: index, seed: 3), 1)
        }
        XCTAssertGreaterThan(Set((0..<9).map { BookInk.staggered(0.5, index: $0, seed: 3) }).count, 5)
    }

    func testEachWordInksInALetterAtATime() {
        for count in [1, 2, 5, 12] {
            for index in 0..<count {
                XCTAssertEqual(BookInk.letter(index, of: count, progress: 0), 0, accuracy: 1e-9)
                XCTAssertEqual(BookInk.letter(index, of: count, progress: 1), 1, accuracy: 1e-9)
                var last = 0.0
                for step in 0...50 {
                    let value = BookInk.letter(index, of: count, progress: Double(step) / 50)
                    XCTAssertGreaterThanOrEqual(value, last - 1e-9, "fades up, never back")
                    last = value
                }
            }
        }
        // Along the word: the first letter is in while the last is still coming.
        XCTAssertGreaterThan(BookInk.letter(0, of: 8, progress: 0.4), 0.9)
        XCTAssertLessThan(BookInk.letter(7, of: 8, progress: 0.4), 0.05)
        // And they come one after another, not all at once.
        let mid = (0..<8).map { BookInk.letter($0, of: 8, progress: 0.5) }
        XCTAssertEqual(mid, mid.sorted(by: >))
        XCTAssertGreaterThanOrEqual(Set(mid.map { ($0 * 10).rounded() }).count, 4)
    }

    func testTheHighlightersArePastelsOfTheWallpaper() {
        // A teal and coral cover, with greys.
        let cover: [SIMD3<Float>] = [SIMD3(0.1, 0.55, 0.6), SIMD3(0.95, 0.45, 0.35), SIMD3(0.5, 0.5, 0.5),
                                     SIMD3(0.12, 0.5, 0.58), SIMD3(0.2, 0.2, 0.2)]
        let pens = BookHighlight.pastels(from: cover)
        XCTAssertEqual(pens.count, BookHighlight.slots)
        let teal = Perceptual.oklab(sRGB: SIMD3(0.1, 0.55, 0.6)).hue, coral = Perceptual.oklab(sRGB: SIMD3(0.95, 0.45, 0.35)).hue
        func apart(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi); return min(d, 2 * .pi - d) }
        XCTAssertTrue(pens.contains { apart($0.hue, teal) < 0.05 }, "the cover's teal")
        XCTAssertTrue(pens.contains { apart($0.hue, coral) < 0.05 }, "and its coral")
        for pen in pens {
            XCTAssertGreaterThan(pen.l, 0.83, "light, as a highlighter")
            XCTAssertLessThanOrEqual(pen.chroma, 0.116)
            // Kin of the cover's colours, not the whole wheel.
            XCTAssertLessThan(min(apart(pen.hue, teal), apart(pen.hue, coral)), 1.7)
        }
        for (a, pen) in pens.enumerated() { for other in pens[(a + 1)...] { XCTAssertGreaterThan(apart(pen.hue, other.hue), 0.35) } }
        // A grey cover gets the reader's set.
        XCTAssertEqual(BookHighlight.pastels(from: [SIMD3(0.5, 0.5, 0.5), SIMD3(0.1, 0.1, 0.1)]), BookHighlight.palette)
        XCTAssertEqual(BookHighlight.pastels(from: []), BookHighlight.palette)
    }

    // MARK: Backing vocals, duets and credits

    /// "background vocals ... should just have the word burn fade in as its
    /// sung" (the owner, 23 Dec 2026): nothing of one until its own word is
    /// sung, and all of it there by the end of a word of any length.
    func testABackingVocalBurnsInAsItIsSung() throws {
        for step in [0.2, 0.7, 2.5] {
            var song = self.song
            song[1] = line("hold me tonight (hold me)", 4, step: step)
            let page = BookPage.compose(song, seed: 7, metrics: metrics)
            let place = try XCTUnwrap(page.place(row: 1))
            let backing = page.lines.flatMap(\.parts).compactMap(\.lyric).filter { $0.row == 1 && $0.backing }
            XCTAssertEqual(backing.count, 2)
            for lyric in backing {
                func shown(_ t: Double) -> Double { BookInk.progress(lyric, place: place, time: t) }
                XCTAssertEqual(shown(lyric.start - 0.07), 0, "nothing while the word before it is sung")
                XCTAssertGreaterThan(shown(lyric.start + 0.1), 0.1); XCTAssertLessThan(shown(lyric.start + 0.2), 0.7)
                XCTAssertEqual(shown(max(lyric.end, lyric.start + 0.45)), 1, "\(step)")
                XCTAssertEqual(shown(lyric.start + 1), 1, "a long one can be read while it is held")
            }
        }
    }

    /// The owner's "twitching words in other languages": a word timed character by
    /// character, or by its syllables, moves as one.
    func testAWordTimedInPartsMovesAsOne() {
        func timed(_ parts: [String], _ text: String) -> LyricsFetcher.Line {
            let words = parts.enumerated().map { LyricsFetcher.Word(text: $1, start: 4 + Double($0) * 0.2, end: 4.18 + Double($0) * 0.2) }
            return .init(start: 4, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
        }
        let japanese = timed("窓辺に座って海を見ていた".map(String.init), "窓辺に座って海を見ていた")
        let voices = BookPage.voices([japanese, timed(["to", "mor", "row", "I", "go"], "tomorrow I go")], glue: [:])
        let words = Dictionary(grouping: voices[0]!.indices) { voices[0]![$0] }.sorted { $0.value[0] < $1.value[0] }
            .map { $0.value.map { String(Array("窓辺に座って海を見ていた")[$0]) }.joined() }
        XCTAssertEqual(words, ["窓辺に", "座って", "海を", "見ていた"])
        XCTAssertEqual(voices[1]!.map(\.lowerBound), [4, 4, 4, 4.6, 4.8])
        for (index, voice) in voices[0]!.enumerated() { XCTAssertTrue(voice.contains(japanese.words[index].start)) }
    }

    // MARK: The word being sung

    /// "each word should still animate as sung in book" (the owner, 23 Dec
    /// 2026), but neither letter by letter nor out of a paler ink: the whole
    /// word comes up a little, and eases back without a jump.
    func testEachWordComesUpAsItIsSungAndEasesBack() {
        for (start, end) in [(10.0, 10.12), (10, 10.4), (10, 13)] {
            let lyric = BookPage.Lyric(row: 0, index: 0, start: start, end: end)
            let times = Array(stride(from: start - 0.5, to: end + 2, by: 1.0 / 240))
            func up(_ t: Double) -> Double { BookVoice.raised(start: start, end: end, time: t) }
            XCTAssertGreaterThan(times.map(up).max()!, 0.99, "all the way up, however quick")
            for (a, b) in zip(times, times.dropFirst()) { XCTAssertLessThan(abs(up(b) - up(a)), 0.03) }
            for t in times where !BookVoice.moves(lyric.start...lyric.end, at: t) { XCTAssertLessThan(up(t), 0.001, "at \(t)") }
        }
        XCTAssertEqual(BookVoice.raised(start: 10, end: 13, time: 12.5), 1, accuracy: 1e-9, "a held word stays up")
    }

    /// The owner's "ensure backing vocals do the same thing just not
    /// highlighted and fades the words above the current line": sung within
    /// a line, they are lifted to the line of prose just above it, the
    /// prose there fading into them; in italic, never swiped.
    func testBackingVocalsAreLiftedToTheLineAboveInItalicAndLeftOutOfTheHighlighter() throws {
        var song = self.song
        song[1] = line("hold me (oh oh) tonight", 4, step: 0.4)
        let page = BookPage.compose(song, seed: 7, metrics: metrics)
        let lead = page.lines.filter { $0.parts.contains { $0.lyric?.row == 1 && !$0.lyric!.backing } }
        let above = page.lines.filter { $0.parts.contains { $0.lyric?.row == 1 && $0.lyric!.backing } }
        XCTAssertEqual(lead.count, 1)
        XCTAssertEqual(above.count, 1)
        XCTAssertEqual(lead[0].parts.filter { $0.lyric?.row == 1 }.map(\.text), ["hold", "me", "tonight"])
        let ohs = above[0].parts.filter { $0.lyric?.row == 1 }
        XCTAssertEqual(ohs.map(\.text), ["oh", "oh"], "without their brackets")
        XCTAssertEqual(ohs.map { $0.lyric!.index }, [2, 3], "each word keeps its place in the line's timing")
        XCTAssertTrue(ohs.allSatisfy { $0.lyric!.backing })
        XCTAssertEqual(above[0].baseline, lead[0].baseline - metrics.leading, accuracy: 1e-9, "the line of the wall just above")
        // Over about where they were sung: after "me".
        let me = lead[0].x + lead[0].parts.first { $0.text == "me" }!.maxX
        XCTAssertLessThan(abs(above[0].x + ohs[0].x - me), 8)
        // Measured in the italic, so the justified line lands where it is drawn.
        let italic = BookMeasure(metrics: metrics, italic: true)
        XCTAssertEqual(ohs[0].width, italic.width("oh"), accuracy: 0.0001)
        // Prose stands in their place until they are sung.
        let number = try XCTUnwrap(page.lines.firstIndex(of: above[0]))
        XCTAssertNotNil(page.covers[number]?.first { $0.row == 1 })
        // The camera frames the lead; the line lasts until the backing is sung.
        let place = try XCTUnwrap(page.place(row: 1))
        XCTAssertEqual(place.frame.minY, lead[0].baseline - BookPage.inkTop, accuracy: 1e-9)
        XCTAssertEqual(place.end, song[1].words.map(\.end).max()!, accuracy: 1e-9)
        // Nothing else of the wall is set right above or below the two.
        let wall = try XCTUnwrap(page.wall)
        let y = Int((above[0].baseline / metrics.leading).rounded())
        XCTAssertNil(wall.rows[y - 1])
        XCTAssertNil(wall.rows[y + 2])
        // Sung through: the pen goes over the lead only, never the backing line.
        let strokes = BookHighlight.strokes(page, row: 1, at: 10)
        XCTAssertFalse(strokes.isEmpty)
        XCTAssertTrue(strokes.allSatisfy { page.lines[$0.line] == lead[0] })
        // Sung at the end of a line, over its end, never past it.
        song[4] = line("paper boats along the kerb (along the kerb)", 15, step: 0.3)
        let end = BookPage.compose(song, seed: 7, metrics: metrics)
        let echo = try XCTUnwrap(end.lines.first { $0.parts.contains { $0.lyric?.row == 4 && $0.lyric!.backing } })
        let lifted = echo.parts.filter { $0.lyric?.row == 4 }
        let boats = try XCTUnwrap(end.place(row: 4))
        XCTAssertLessThanOrEqual(echo.x + lifted.last!.maxX, boats.frame.maxX + 0.5)
        XCTAssertGreaterThanOrEqual(echo.x + lifted[0].x, boats.frame.minX - 0.5)
        // A line all in brackets is all backing: it takes the place of a
        // sung line, and is never swiped.
        song[2] = line("(ooh ooh ooh)", 7)
        let all = BookPage.compose(song, seed: 7, metrics: metrics)
        XCTAssertTrue(all.lines.flatMap(\.parts).filter { $0.lyric?.row == 2 }.allSatisfy { $0.lyric!.backing })
        XCTAssertNotNil(all.place(row: 2))
        XCTAssertTrue(BookHighlight.strokes(all, row: 2, at: 12).isEmpty)
    }

    func testADuetsSingersEachKeepTheirOwnHighlighter() {
        var song = self.song
        song[0].part = .main
        song[1].part = .duet
        song[2].part = .both
        song[4].part = .main
        song[5].part = .duet
        let page = BookPage.compose(song, seed: 7, metrics: metrics)
        XCTAssertEqual(page.marks[0]?.voice, .main)
        XCTAssertEqual(page.marks[1]?.voice, .duet)
        XCTAssertEqual(page.marks[2]?.voice, .both)
        XCTAssertEqual(page.marks[2]?.double, true, "sung together: gone over in both pens")
        XCTAssertTrue([0, 1, 2, 4, 5].allSatisfy { page.marks[$0]?.kind == .band }, "the colour alone tells the voices apart")
        // The two pens are the page's furthest apart.
        let pastels = BookHighlight.palette
        let pair = BookHighlight.duet(pastels)
        XCTAssertNotEqual(pair.first, pair.second)
        XCTAssertGreaterThan(abs(pastels[pair.first].hue - pastels[pair.second].hue), 1.2)
        // A song with one singer marks as before.
        XCTAssertTrue(BookPage.compose(self.song, seed: 7, metrics: metrics).marks.values.allSatisfy { $0.voice == nil })
    }

    /// The owner, 24 Dec 2026: "it feels laggy when skipping songs": with
    /// several songs' pages giving way to each other, none is set twice.
    @MainActor func testSkippingQuicklySetsEachPageOnce() async throws {
        let cache = LyricLayerCache()
        func page(_ n: Int) -> BookPage {
            cache.bookPage([line("the kettle hums at half past nine", 9 + Double(n)), line("paper boats along the kerb", 14)],
                           fingerprint: n, title: "Song \(n)", prose: true) { [:] }
        }
        let first = (0..<5).map(page)
        XCTAssertEqual(cache.bookPagesSet, 5)
        for _ in 0..<10 { XCTAssertEqual((0..<5).map(page), first) }
        XCTAssertEqual(cache.bookPagesSet, 5, "never again while they are on the stage")
        // As one song gives way to the next, the next page is set aside: bare
        // until it is there, and the same page then.
        cache.bookSetsAside = true
        let waiting = page(7)
        XCTAssertTrue(waiting.places.isEmpty); XCTAssertTrue(waiting.bare(at: 0))
        let deadline = Date().addingTimeInterval(5)
        while cache.bookPagesSet < 6, Date() < deadline { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(page(7).places.count, 2)
        XCTAssertEqual(page(7), LyricLayerCache().bookPage([line("the kettle hums at half past nine", 16), line("paper boats along the kerb", 14)],
                                                           fingerprint: 7, title: "Song 7", prose: true) { [:] })
    }

    /// The owner, 24 Dec 2026: "the introduction can be fitted into a long
    /// instrumental bit too!" -- fading in and out like the others, and gone
    /// well before the singing is back.
    func testALongInstrumentalHasTheIntroductionToo() throws {
        let phrases = ["the kettle hums at a quarter to", "I kept your jacket by the door", "all the streetlights know my name", "so I walk a little more"]
        // Sung from `first` seconds, with one break after the `rows`th line.
        func made(first: Double, rows: Int, gap: Double, credits: [String] = ["Written by: Ada Fenwick", "Produced by: Tom Hale"]) -> (BookPage, Double, Double) {
            var lines: [LyricsFetcher.Line] = [], at = first
            for k in 0..<(rows + 6) {
                if k == rows { at += gap - 1.2 }
                lines.append(line(phrases[k % phrases.count], at)); at = lines.last!.end + 1.2
            }
            return (BookPage.compose(lines, seed: 11, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics, credits: credits),
                    lines[rows - 1].end, lines[rows].start)
        }
        let stage = CGSize(width: 1728, height: 1117), em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        for first in [4.0, 20] { for gap in [18.0, 26, 60] {
            let (page, over, next) = made(first: first, rows: 16, gap: gap)
            let intro = try XCTUnwrap(page.interlude, "\(gap)"), back = try XCTUnwrap(intro.back)
            XCTAssertEqual(intro.title?.text, "Half Past Nine"); XCTAssertEqual(intro.credits.count, 2)
            XCTAssertGreaterThan(intro.hide, over + 0.5, "the last line is left a moment")
            XCTAssertLessThan(back + BookPage.Colophon.pageGone, next - 3, "gone well before the singing")
            XCTAssertFalse(page.introduces(at: over)); XCTAssertFalse(page.introduces(at: next - 3))
            XCTAssertEqual(page.level(at: over), 1); XCTAssertEqual(page.level(at: next - 3), 1)
            let read = back - (intro.last + BookPage.Colophon.enters)
            XCTAssertGreaterThanOrEqual(read, BookPage.Pause.read - 1e-6)
            XCTAssertLessThan(back - intro.start, BookPage.Pause.longest + 0.01, "it does not outstay itself")
            for part in [intro.start, intro.last] { XCTAssertTrue(page.introduction(from: part, at: back).isWhole) }
            // The camera stops on it, and is never thrown about on its way.
            let stops = BookCamera.stops(page, view: view, framing: .closeUp)
            func camera(_ time: Double) -> BookCamera { BookCamera.at(time, page: page, view: view, drift: false, stops: stops) }
            let up = camera(back - 0.5)
            XCTAssertEqual(Double(up.centre.x), intro.centre, accuracy: 0.05); XCTAssertEqual(Double(up.centre.y), intro.middle, accuracy: 0.05)
            XCTAssertEqual(up.zoom, BookPage.Colophon.zoom, accuracy: 0.01)
            var fastest = 0.0
            for tick in 0...Int((next - 0.9 - over) * 60) {
                let a = camera(over + Double(tick) / 60).centre, b = camera(over + Double(tick + 1) / 60).centre
                fastest = max(fastest, Double(hypot(b.x - a.x, b.y - a.y)) * 60)
            }
            XCTAssertLessThan(fastest, 7, "a drift, not a dash (ems a second), \(first) \(gap)")
            let landed = camera(next + 1.2), place = try XCTUnwrap(page.place(row: 16))
            XCTAssertLessThan(abs(Double(landed.centre.x - place.frame.midX)), 6); XCTAssertLessThan(abs(Double(landed.centre.y - place.frame.midY)), 3)
            let still = BookCamera.at(back - 0.5, page: page, view: view, drift: false, roams: false, stops: stops)
            XCTAssertEqual(Double(still.centre.x), intro.centre, accuracy: 0.05, "Reduce Motion")
            // Given up for another song while it is up, it goes as the others do.
            var cut = page; cut.cut = .init(at: back - 0.5, age: 0.6)
            XCTAssertFalse(cut.introduction(from: intro.start, at: back - 0.5).isWhole)
            cut.cut?.age = BookPage.Cut.gone
            XCTAssertFalse(cut.introduces(at: back - 0.5))
        } }
        // Too short a break, or one in the first moments of the song: none,
        // and the camera drifts through it as it did.
        XCTAssertNil(made(first: 20, rows: 16, gap: 13).0.pause)
        XCTAssertNil(made(first: 4, rows: 3, gap: 26).0.interlude)
        // More credits than can be read there.
        XCTAssertNil(made(first: 20, rows: 16, gap: 18, credits: (0..<40).map { "Player \($0): Tom Hale" }).0.interlude)
    }

    /// The owner's "for the credits bit also change that to the
    /// introduction of the song with title artist and credits all there.
    /// if a song has too short an introduction move it to the end".
    func testTheSongOpensWithItsTitleArtistAndCreditsOrEndsWithThem() throws {
        let later = song.map { line -> LyricsFetcher.Line in
            var line = line
            line.start += 9; line.end += 9
            line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + 9, end: $0.end + 9) }
            return line
        }
        let credits = ["Written by: Ada Fenwick", "Produced by: Tom Hale"]
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let page = BookPage.compose(later, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                    credits: credits)
        let intro = try XCTUnwrap(page.colophon)
        XCTAssertEqual(intro.title?.text, "Half Past Nine")
        XCTAssertEqual(intro.artist?.text, "The Harbour Lights")
        XCTAssertEqual(intro.credits.map(\.names), ["Ada Fenwick", "Tom Hale"])
        // Title, artist, credits: inked in that order.
        let starts = [intro.title!.start, intro.artist!.start] + intro.credits.map(\.start)
        XCTAssertEqual(starts, starts.sorted())
        XCTAssertLessThan(intro.credits.last!.start + BookPage.Colophon.enters, page.places[0].start - BookCamera.lead)
        // Over the first line: the camera waits on it, all of it in focus,
        // then reads on down to the first line.
        let first = page.places[0]
        XCTAssertEqual(intro.middle, Double(first.frame.midY) - BookPage.Colophon.apart, accuracy: 1e-9)
        XCTAssertNil(page.rests[0].roam, "the camera comes to rest on it")
        let camera = BookCamera.at(2, page: page, view: view, drift: false)
        XCTAssertEqual(Double(camera.centre.y), intro.middle, accuracy: 0.01)
        XCTAssertEqual(camera.zoom, BookPage.Colophon.zoom, accuracy: 0.01)
        let opened = BookPageView.focusOpened(by: intro, at: Double(camera.centre.y))
        XCTAssertGreaterThan(opened + BookLook().focusBand, BookPage.Colophon.height / 2)
        XCTAssertLessThan(BookPageView.focusOpened(by: intro, at: Double(first.frame.midY)), 3)
        // The song before burnt its words off as it ended, so this one opens
        // on a bare page; the introduction burns in on it, and turns into the
        // page, which comes back for the first line.
        let back = try XCTUnwrap(intro.back)
        let gone = BookPage.Colophon.pageGone, lag = BookPage.Colophon.after, leaving = BookPage.Colophon.leaving, enters = BookPage.Colophon.enters
        XCTAssertTrue(page.bare(at: 0)); XCTAssertTrue(page.bare(at: back - 0.01))
        XCTAssertLessThan(page.introduction(from: intro.start - BookPage.Colophon.borderFirst, at: 0).level, 0.1, "from next to nothing")
        let title = intro.title!.start
        XCTAssertTrue(page.introduction(from: title, at: title).isGone)
        XCTAssertFalse(page.introduction(from: title, at: title + enters - 0.05).isWhole)
        XCTAssertTrue(page.introduction(from: title, at: title + enters + 0.001).isWhole)
        XCTAssertTrue(page.introduction(from: title, at: back + lag).isWhole)
        XCTAssertFalse(page.introduction(from: title, at: back + lag + 0.1).coming)
        XCTAssertTrue(page.introduction(from: title, at: back + lag + leaving + 0.001).isGone)
        XCTAssertFalse(page.introduces(at: back + lag + leaving + 0.001))
        XCTAssertLessThan(intro.credits.last!.start + enters, back - 0.5, "read before it goes")
        // One event, not two: as much of the page is there as has gone of the
        // introduction, near enough, and never neither.
        for time in stride(from: back, to: back + gone, by: 0.05) {
            let both = page.introduction(from: title, at: time).level + page.level(at: time)
            XCTAssertGreaterThan(both, 0.6, "\(time)"); XCTAssertLessThan(both, 1.2, "\(time)")
        }
        XCTAssertEqual(page.level(at: back + gone / 2), 0.5, accuracy: 0.01)
        XCTAssertEqual(page.level(at: back + gone), 1, "the page back")
        XCTAssertNil(page.fading(at: back + gone))
        XCTAssertLessThanOrEqual(back + gone, page.places[0].start - BookCamera.lead + 0.001, "back before the first line")
        // Held by hand while it is up too, only steadier than on the page
        // (the owner: "add back introduction camera shake just reduce it").
        XCTAssertEqual(page.leans(at: 2), 0, "seen straight on")
        var least = CGPoint(x: Double.infinity, y: .infinity), most = CGPoint(x: -Double.infinity, y: -.infinity)
        for time in stride(from: 0.0, to: back, by: 0.1) {
            XCTAssertEqual(page.sway(at: time), BookPage.introductionSway, accuracy: 1e-9)
            let at = BookCamera.at(time, page: page, view: view).centre
            least = CGPoint(x: min(least.x, at.x), y: min(least.y, at.y)); most = CGPoint(x: max(most.x, at.x), y: max(most.y, at.y))
        }
        XCTAssertGreaterThan(most.x - least.x, 0.02); XCTAssertGreaterThan(most.y - least.y, 0.02)
        XCTAssertLessThan(most.x - least.x, 0.8); XCTAssertLessThan(most.y - least.y, 0.8)
        XCTAssertEqual(page.sway(at: back + gone), 1)
        // Its lyrics found late, it starts to come in as the page does, and
        // is still read before it goes.
        for late in [0.5, 1.5, 2.5] {
            let moved = try XCTUnwrap(page.arriving(late: late).colophon)
            XCTAssertGreaterThan(moved.start, intro.start); XCTAssertLessThanOrEqual(moved.start, intro.start + late + 1e-9)
            XCTAssertLessThan(moved.last + enters, back + lag)
            XCTAssertEqual(moved.back, intro.back); XCTAssertEqual(moved.hide, intro.hide)
        }
        XCTAssertEqual(page.arriving(late: 0), page); XCTAssertEqual(page.arriving(late: 30), page, "somewhere in the song: as it was")
        // A song that opens too soon to read it: just under the last line,
        // where the camera comes to rest after the singing.
        let soon = BookPage.compose(song, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                    credits: credits)
        let end = try XCTUnwrap(soon.colophon)
        let last = soon.places.last!
        XCTAssertGreaterThan(end.title!.start, last.end)
        XCTAssertEqual(end.middle, Double(last.frame.midY) + BookPage.Colophon.apart, accuracy: 1e-9)
        XCTAssertNil(soon.rests.last { $0.zoom != nil }?.roam, "the camera comes to rest on it")
        // At the end it stays a while, once it is all there, and then the
        // page comes back and the camera drifts on.
        let over = try XCTUnwrap(end.back)
        XCTAssertGreaterThan(over, end.credits.last!.start + BookPage.Colophon.lingers)
        XCTAssertLessThan(over, last.end + 16)
        XCTAssertNotNil(soon.rests.last { $0.set == over }?.roam)
        XCTAssertFalse(end.opens)
        XCTAssertEqual(soon.level(at: last.end), 1, "the tag is there all song before it")
        XCTAssertGreaterThan(end.hide, last.end)
        XCTAssertTrue(soon.bare(at: over - 1))
        let after = BookCamera.at(last.end + 4, page: soon, view: view, drift: false)
        XCTAssertLessThan(abs(Double(after.centre.y) - end.middle), 2, "the camera on it")
        // Just long enough an opening, or not.
        let reading = BookPage.Colophon.reading(credits: credits.count, headed: true)
        for (shift, opens) in [(reading + BookCamera.lead + 0.2, true), (reading + BookCamera.lead - 0.6, false)] {
            let moved = song.filter { !$0.isInstrumental }.map { line -> LyricsFetcher.Line in
                var line = line
                line.start += shift - 1; line.end += shift - 1
                line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + shift - 1, end: $0.end + shift - 1) }
                return line
            }
            let paged = BookPage.compose(moved, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                         credits: credits)
            let at = try XCTUnwrap(paged.colophon)
            XCTAssertEqual(at.start < paged.places[0].start, opens, "first line at \(paged.places[0].start)")
        }
        // Nothing to introduce: none.
        XCTAssertNil(BookPage.compose(song, seed: 7, metrics: metrics).colophon)
    }

    /// The owner's "when a song ends, fade out the words the same as how the
    /// intro fades them so the next intro gets a nice animation in": they
    /// are gone just before the song is over, never while it still sings,
    /// and go too when it is given up part of the way through.
    func testThePagesWordsBurnOffAsTheSongEnds() throws {
        let later = song.map { line -> LyricsFetcher.Line in
            var line = line
            line.start += 9; line.end += 9
            line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + 9, end: $0.end + 9) }
            return line
        }
        let gone = BookPage.farewell.length
        let page = BookPage.compose(later, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics)
        let sung = page.places.map(\.end).max()!, length = sung + 20
        let closes = try XCTUnwrap(page.closing(duration: length))
        XCTAssertEqual(closes + gone, length - BookPage.bareBefore, accuracy: 1e-9)
        let ending = page.closing(at: closes)
        XCTAssertNil(ending.fading(at: closes - 0.01), "all there until then")
        XCTAssertEqual(ending.level(at: closes + gone / 2), 0.5, accuracy: 0.01)
        XCTAssertTrue(ending.bare(at: length - BookPage.bareBefore + 0.001), "bare for the next song")
        XCTAssertFalse(ending.introduces(at: length - 0.1))
        // Sung to the very end: not before the last word is over.
        XCTAssertGreaterThan(try XCTUnwrap(page.closing(duration: sung + 0.2)), sung)
        XCTAssertGreaterThan(try XCTUnwrap(page.closing(duration: 5)), sung, "nor by a length that is wrong")
        XCTAssertNil(page.closing(duration: 0), "not known: never")
        XCTAssertEqual(page.closing(at: nil).fading(at: 1e5), nil)

        // An introduction at the end comes at the very end, and is still up
        // when the song is over, to burn off as the next one's burns on (the
        // owner: "introduction at end should appear at very end and should
        // fade into next introduction").
        let soon = BookPage.compose(song, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics)
        let end = try XCTUnwrap(soon.colophon), last = try XCTUnwrap(soon.places.map(\.end).max())
        XCTAssertFalse(end.opens)
        for extra in [12.0, 30, 90] {
            let over = last + extra, late = soon.ending(duration: over)
            let moved = try XCTUnwrap(late.colophon, "\(extra)")
            XCTAssertNil(moved.back); XCTAssertNil(late.closes)
            XCTAssertGreaterThan(moved.hide, last)
            XCTAssertEqual(moved.last - moved.hide, end.last - end.hide, accuracy: 1e-9, "the same, only later")
            XCTAssertGreaterThanOrEqual(moved.hide, end.hide)
            if extra > 20 {
                XCTAssertEqual(moved.last + BookPage.Colophon.enters + BookPage.Colophon.stays, over, accuracy: 0.01)
                XCTAssertNil(late.fading(at: moved.hide - 0.01), "the page there until then")
            }
            XCTAssertTrue(late.introduction(from: moved.title!.start, at: over).isWhole)
            XCTAssertTrue(late.introduces(at: over + 5), "whenever the next song comes")
            // The camera is on it, wherever it had drifted to.
            let camera = BookCamera.at(over, page: late, view: CGSize(width: 28, height: 18), drift: false)
            XCTAssertEqual(Double(camera.centre.x), moved.centre, accuracy: 0.05); XCTAssertEqual(Double(camera.centre.y), moved.middle, accuracy: 0.05)
            // And comes to it without a jump.
            var before = BookCamera.at(last, page: late, view: CGSize(width: 28, height: 18), drift: false).centre
            for time in stride(from: last, to: over, by: 1.0 / 60) {
                let at = BookCamera.at(time, page: late, view: CGSize(width: 28, height: 18), drift: false).centre
                XCTAssertLessThan(hypot(at.x - before.x, at.y - before.y), 0.35, "\(extra) at \(time)")
                before = at
            }
        }
        let hurried = soon.ending(duration: last + 2)
        XCTAssertNil(hurried.colophon, "no time to read it: not shown")
        XCTAssertNotNil(hurried.closes)
        XCTAssertEqual(soon.ending(duration: 0), soon, "not known: as it was")
        XCTAssertEqual(page.ending(duration: length), ending, "one that opened on it burns off")
        let short = soon.ending(duration: last + 14), up = try XCTUnwrap(short.colophon)

        // Given up for another song, wherever it is: from just as it was,
        // and all gone in a moment.
        for (whole, times) in [(ending, [0.5, 1.4, 5, 7.5, 9, sung, closes + 1]), (short, [last, up.hide + 0.5, up.start + 0.4, last + 14])] {
            for time in times {
                var page = whole
                let level = page.level(at: time), title = page.colophon.map { page.introduction(from: $0.start, at: time).level }
                page.cut = .init(at: time, age: 0)
                XCTAssertEqual(page.level(at: time), level, accuracy: 1e-6, "\(time)")
                XCTAssertEqual(page.colophon.map { page.introduction(from: $0.start, at: time).level } ?? 0, title ?? 0, accuracy: 1e-6, "\(time)")
                var before = level
                for step in 1...20 {
                    page.cut = .init(at: time, age: Double(step) / 20 * BookPage.Cut.gone + 1e-6)
                    let now = page.level(at: time)
                    XCTAssertLessThanOrEqual(now, before + 1e-9); XCTAssertGreaterThan(now, before - 0.06)
                    before = now
                }
                XCTAssertTrue(page.bare(at: time)); XCTAssertFalse(page.introduces(at: time))
            }
        }
        // An introduction still up as the next song's comes in goes in step
        // with it, each part under the other's: never a bare page between.
        var old = short
        let begins = up.start, at = last + 14
        XCTAssertTrue(old.introduction(from: begins, at: at).isWhole)
        for since in stride(from: -0.1, through: 4, by: 0.05) {
            old.cut = .init(at: at, age: since + 0.1, next: since)
            for part in [0, 0.35, 1.05] {
                let coming = BookFading(since: since - part, spread: BookPage.Colophon.catching,
                                        soak: BookPage.Colophon.enters - BookPage.Colophon.catching, coming: true)
                XCTAssertEqual(old.introduction(from: begins + part, at: at).level + coming.level, 1, accuracy: 1e-6, "\(since) \(part)")
                if part <= up.last - begins, !old.introduction(from: begins + part, at: at).isGone { XCTAssertTrue(old.introduces(at: at), "drawn until its last part has gone") }
            }
        }
        // Credits that came closer together wait for the next one's.
        var credited = BookPage.compose(song, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                        credits: ["Written by: Ada Fenwick", "Produced by: Tom Hale", "Mixed by: Jo Marsh"]).ending(duration: last + 30)
        let shown = try XCTUnwrap(credited.colophon), theirs = [1.05, 1.85]
        for since in stride(from: 0, through: 4, by: 0.1) {
            credited.cut = .init(at: last + 30, age: since, next: since, credits: theirs)
            for index in shown.credits.indices {
                XCTAssertEqual(credited.introduction(from: shown.credits[index].start, at: last + 30).since, since - theirs[min(index, 1)], accuracy: 1e-6)
            }
            XCTAssertEqual(credited.introduction(from: shown.start, at: last + 30).since, since, accuracy: 1e-6)
        }
        // While the next one is being looked for it stays up, a while.
        old.cut = .init(at: at, age: 2, held: 2)
        XCTAssertTrue(old.introduction(from: begins, at: at).level > 0.999)
        old.cut = .init(at: at, age: BookPage.Cut.holds + BookPage.Cut.gone + 0.01, held: BookPage.Cut.holds)
        XCTAssertFalse(old.introduces(at: at))
    }

    /// From one song's page to the next's: the new one's paper comes in at
    /// once under the old one's words as they burn off. While its lyrics are
    /// looked for the old paper waits, bare.
    @MainActor
    func testOnePageGivesWayToTheNext() {
        typealias Fade = LyricSceneMemory.Fade
        func content(_ layout: LyricComposition) -> LyricSceneContent {
            var content = LyricSceneContent(lines: song)
            content.layout = layout
            return content
        }
        func key(_ track: Int, _ kind: LyricSceneKey.Kind = .synced) -> LyricSceneKey { .init(kind: kind, track: track, fingerprint: track) }
        for (kind, from, to, turns, page) in [(LyricSceneKey.Kind.synced, LyricComposition.book, LyricComposition.book, true, true),
                                              (.loading, .book, .book, true, true), (.synced, .book, .torque, true, false),
                                              (.synced, .torque, .book, true, false), (.synced, .book, .book, false, false), (.idle, .book, .book, true, false)] {
            let memory = LyricSceneMemory()
            _ = memory.observe(key: key(1), content: content(from), time: 20, wall: 100, jump: nil, turnsPages: turns)
            _ = memory.observe(key: key(1), content: content(from), time: 24, wall: 104, jump: nil, turnsPages: turns)
            func then(_ kind: LyricSceneKey.Kind, _ layout: LyricComposition, _ age: Double) -> LyricSceneMemory.Transition {
                memory.observe(key: key(2, kind), content: content(layout), time: age, wall: 104.01 + age, jump: nil, turnsPages: turns)
            }
            let first = then(kind, to, 0)
            XCTAssertEqual(first.outgoing?.fade, page ? .page : .song, "\(kind) \(from) \(to)")
            guard page else { continue }
            XCTAssertEqual(first.incomingPresence, 0); XCTAssertEqual(first.outgoingPresence, 1)
            guard kind == .loading else {
                let coming = then(.synced, .book, Fade.pageIn / 2)
                XCTAssertEqual(coming.incomingPresence, 0.5, accuracy: 0.01); XCTAssertEqual(coming.outgoingPresence, 1, "never through to the wallpaper")
                XCTAssertEqual(then(.synced, .book, Fade.pageIn + 0.01).incomingPresence, 1)
                XCTAssertTrue(coming.outgoing!.burns(at: 104.01 + BookPage.Cut.gone))
                XCTAssertTrue(coming.outgoing!.burns(at: 104 + Fade.inkStays), "part by part, as the next one's comes in")
                XCTAssertFalse(coming.outgoing!.burns(at: 104.02 + Fade.inkStays))
                XCTAssertEqual(LyricLayer.cut(coming.outgoing!, wall: 105.01, next: (0.9, []))?.next ?? 0, 0.9, accuracy: 1e-6, "in step with it")
                XCTAssertEqual(LyricLayer.cut(coming.outgoing!, wall: 104.01 + 6, next: (0.3, []))?.next ?? 0, 4, accuracy: 1e-6, "paused: it still goes")
                XCTAssertTrue(then(.synced, .book, Fade.inkStays + 0.1).leaving.isEmpty)
                continue
            }
            // Its paper waits, and then the next page comes in over it.
            for age in stride(from: 0.2, through: 3, by: 0.2) { XCTAssertEqual(then(.loading, .book, age).outgoingPresence, 1, "\(age)") }
            let found = then(.synced, .book, 3.2)
            XCTAssertEqual(found.incomingPresence, 0); XCTAssertEqual(found.leaving.map(\.scene.key.track), [1], "no notice of the looking among them")
            XCTAssertEqual(then(.synced, .book, 3.2 + Fade.pageIn / 2).outgoingPresence, 1)
            XCTAssertNil(LyricLayer.cut(found.outgoing!, wall: 108.5, next: (0.9, []))?.next, "it had gone by itself")
            let done = then(.synced, .book, 3.21 + Fade.pageIn)
            XCTAssertEqual(done.incomingPresence, 1); XCTAssertTrue(then(.synced, .book, 3.3 + Fade.inkStays).leaving.isEmpty)
        }
        // Not for ever; and not where no page comes after it.
        for after in [LyricSceneKey.Kind.loading, .missing] {
            let memory = LyricSceneMemory()
            _ = memory.observe(key: key(1), content: content(.book), time: 24, wall: 100, jump: nil, turnsPages: true)
            _ = memory.observe(key: key(1), content: content(.book), time: 24, wall: 104, jump: nil, turnsPages: true)
            for age in stride(from: 0.01, to: 2, by: 0.1) {
                _ = memory.observe(key: key(2, .loading), content: content(.book), time: age, wall: 104 + age, jump: nil, turnsPages: true)
            }
            var last = 1.0
            for age in stride(from: 2.0, to: 8, by: 0.1) {
                last = memory.observe(key: key(2, after), content: content(.book), time: age, wall: 104 + age, jump: nil, turnsPages: true).outgoingPresence
                XCTAssertEqual(last > 0.99, age < (after == .loading ? Fade.pageWaits : 2 + Fade.pageStays) + 0.05, "\(after) \(age)")
            }
            XCTAssertEqual(last, 0)
        }
    }

    /// The owner's "add the stuff the card should have a rework
    /// specifically for book layout": the introduction shows what the
    /// usual title card does (the cover, the title's reading, the album),
    /// set as a book's title page, and stands in for the card in Book.
    func testTheIntroductionShowsWhatTheTitleCardWould() throws {
        let later = song.map { line -> LyricsFetcher.Line in
            var line = line
            line.start += 9; line.end += 9
            line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + 9, end: $0.end + 9) }
            return line
        }
        let credits = ["Written by: Ada Fenwick", "Produced by: Tom Hale"]
        let full = BookPage.TitlePage(album: "Lanterns", reading: "Hāfu Pāsuto", plate: true)
        let page = BookPage.compose(later, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                    credits: credits, titlePage: full)
        let plain = BookPage.compose(later, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                     credits: credits)
        let intro = try XCTUnwrap(page.colophon)
        let before = try XCTUnwrap(plain.colophon)
        let plate = try XCTUnwrap(intro.plate)
        XCTAssertEqual(intro.album?.text, "Lanterns")
        XCTAssertEqual(intro.reading?.text, "Hāfu Pāsuto")
        // The cover comes with the title, the reading and album just after:
        // the credits come no later than without them, so the same songs
        // open with it.
        XCTAssertEqual(plate.start, intro.title!.start)
        XCTAssertLessThan(intro.reading!.start, intro.artist!.start)
        XCTAssertLessThan(intro.album!.start, intro.credits[0].start)
        XCTAssertEqual(intro.credits.map(\.start), before.credits.map(\.start))
        XCTAssertEqual(intro.back, before.back)
        XCTAssertLessThan(intro.credits.last!.start + BookPage.Colophon.enters, try XCTUnwrap(intro.back))
        // The lyrics are set where they were.
        XCTAssertEqual(page.places, plain.places)
        // Without a title or artist there is nothing to name: no cover,
        // reading or album over the credits alone.
        let bare = BookPage.compose(later, seed: 7, metrics: metrics, credits: credits, titlePage: full)
        XCTAssertNil(bare.colophon?.plate)
        XCTAssertNil(bare.colophon?.album)
        XCTAssertNil(bare.colophon?.reading)
        // At the end of a song that opens too soon, the same.
        let soon = BookPage.compose(song, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                    credits: credits, titlePage: full)
        let end = try XCTUnwrap(soon.colophon)
        XCTAssertFalse(end.opens)
        XCTAssertEqual(end.plate?.start, end.title?.start)
        // In Book the introduction stands in for the usual card on the
        // desktop; floating lyrics and the title's own window keep it.
        XCTAssertTrue(LyricLayer.bookHoldsCard(book: true, framing: .closeUp, titleMode: .inline, floating: false))
        XCTAssertFalse(LyricLayer.bookHoldsCard(book: false, framing: .closeUp, titleMode: .inline, floating: false))
        XCTAssertFalse(LyricLayer.bookHoldsCard(book: true, framing: .closeUp, titleMode: .only, floating: false))
        XCTAssertFalse(LyricLayer.bookHoldsCard(book: true, framing: .closeUp, titleMode: .inline, floating: true))
        // A small stage's paragraph has no introduction: the card stays.
        XCTAssertFalse(LyricLayer.bookHoldsCard(book: true, framing: .paragraph, titleMode: .inline, floating: false))
    }

    /// The title kept for the whole song is on a tag at the end of the
    /// book's cord: it goes with the page's words for the introduction, never
    /// covers the line being sung, and however it swings stays on the page.
    func testTheTagHangsClearOfTheSungLine() throws {
        let later = song.map { line -> LyricsFetcher.Line in
            var line = line
            line.start += 9; line.end += 9
            line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + 9, end: $0.end + 9) }
            return line
        }
        let page = BookPage.compose(later, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics)
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440), CGSize(width: 1280, height: 800), CGSize(width: 1080, height: 1920)] {
            let scale = BookTag.scale(on: stage), eyelet = BookTag.rest(.lowerRight, on: stage)
            let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
            // The line in focus and all its translation under it.
            XCTAssertGreaterThan(eyelet.y - (BookTag.eyelet + CGFloat(BookTagPath.most.y)) * scale,
                                 stage.height * BookCamera.focusHeight + em * CGFloat(metrics.leading + 0.5), "\(stage)")
            XCTAssertLessThan(eyelet.y + (BookTag.size.height - BookTag.eyelet + CGFloat(BookTagPath.most.y)) * scale, stage.height)
            // Its foot swings the furthest.
            for place in [BookTag.Place.lowerRight, .upperRight, .upperLeft] {
                let x = BookTag.rest(place, on: stage).x, reach = (BookTag.size.width / 2 + CGFloat(BookTagPath.most.foot)) * scale
                XCTAssertGreaterThan(x - reach, 0); XCTAssertLessThan(x + reach, stage.width)
            }
        }
        let intro = try XCTUnwrap(page.colophon), back = try XCTUnwrap(intro.back)
        XCTAssertEqual(page.level(at: 0), 0, "not over the introduction")
        XCTAssertEqual(page.level(at: back), 0)
        XCTAssertEqual(page.level(at: back + BookPage.Colophon.pageGone), 1)
    }

    /// The tag answers to the camera's speeding up and slowing down: left
    /// behind as a move sets off, thrown past where it hangs as it brakes,
    /// then back and forth, less each time, until it is still.
    @MainActor
    func testThePageSwingsTheTagAndItSettles() throws {
        let page = BookPage.compose(song, seed: 7, title: nil, metrics: metrics)
        let stage = CGSize(width: 1728, height: 1117), em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let path = BookTagPath()
        func swing(_ time: Double) -> BookTagPath.Swing { path.swing(at: time, page: page, view: view, em: Double(em)) }
        XCTAssertTrue(swing(page.places[0].start - 1).isStill, "at rest before anything moves")
        let stops = BookCamera.stops(page, view: view, framing: .closeUp).filter { $0.roam == nil }
        var tried = 0
        for (last, stop) in zip(stops, stops.dropFirst()) {
            // Eased onto a line out of a break's drift, there is little to feel.
            guard !stop.lands else {
                let most = stride(from: stop.set, to: stop.set + 1.8, by: 0.02).map { abs(swing($0).foot) }.max()
                XCTAssertLessThan(try XCTUnwrap(most), 40, "hardly stirred")
                continue
            }
            let push = abs((stop.camera.centre.x - last.camera.centre.x) + 0.35 * (stop.camera.centre.y - last.camera.centre.y))
            guard push > 3 else { continue }
            tried += 1
            let moving = stride(from: stop.set, to: stop.set + 1.8, by: 0.02).map(swing)
            XCTAssertGreaterThan(try XCTUnwrap(moving.map { abs($0.foot) }.max()), 20, "it swings")
            XCTAssertGreaterThan(try XCTUnwrap(moving.map(\.x).max()), 4, "one way")
            XCTAssertLessThan(try XCTUnwrap(moving.map(\.x).min()), -4, "and the other")
            for swing in moving {
                XCTAssertLessThan(abs(swing.foot), BookTagPath.most.foot); XCTAssertLessThan(abs(swing.x), BookTagPath.most.foot)
                XCTAssertLessThan(abs(swing.y), BookTagPath.most.y)
            }
            for (a, b) in zip(moving, moving.dropFirst()) {
                XCTAssertLessThan(abs(a.x - b.x), 10, "smoothly"); XCTAssertLessThan(abs(a.turn - b.turn), 3)
            }
        }
        XCTAssertGreaterThan(tried, 0)
        let second = page.places[1]
        XCTAssertEqual(BookTagPath().swing(at: second.start, page: page, view: view, em: Double(em)), swing(second.start), "the same however it is reached")
        XCTAssertTrue(BookTagPath().swing(at: page.places.last!.end + 1, page: page, view: view, em: Double(em)).x.isFinite)
    }

    func testTheTagTakesTheCoversColour() {
        let blue = BookTag.colour(from: [SIMD3(0.2, 0.3, 0.8), SIMD3(0.5, 0.5, 0.5)])
        XCTAssertGreaterThan(blue.z, blue.x)
        let grey = BookTag.colour(from: [SIMD3(0.5, 0.5, 0.5), SIMD3(0.1, 0.1, 0.1)])
        XCTAssertGreaterThan(grey.x, grey.y * 1.4)
        for colour in [blue, grey] { XCTAssertLessThan(max(colour.x, colour.y, colour.z), 0.55, "deep enough for the gold") }
    }

    /// The owner's "the introduction should have a time limit for how long
    /// it lasts too": before a long wait for the singing the page comes back,
    /// and the camera drifts over the prose down onto the first line.
    func testALongOpeningLeavesItsIntroductionAndDriftsToTheFirstLine() throws {
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        for wait in [13.0, 18, 31, 47] {
            let later = song.map { line -> LyricsFetcher.Line in
                var line = line
                line.start += wait; line.end += wait
                line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + wait, end: $0.end + wait) }
                return line
            }
            let page = BookPage.compose(later, seed: 7, title: "Half Past Nine", artist: "The Harbour Lights", metrics: metrics,
                                        credits: ["Written by: Ada Fenwick", "Produced by: Tom Hale"])
            let intro = try XCTUnwrap(page.colophon), back = try XCTUnwrap(intro.back), first = page.places[0]
            XCTAssertEqual(back, BookPage.Colophon.longest, accuracy: 0.5, "\(wait)")
            XCTAssertLessThan(intro.credits.last!.start + BookPage.Colophon.enters, back - 0.5, "read before it goes")
            let resting = BookCamera.at(back - 1, page: page, view: view, drift: false).centre
            XCTAssertEqual(Double(resting.y), intro.middle, accuracy: 0.1, "on the introduction")
            // Moving on all the way, no faster than a drift, and down on the line in time.
            var last = BookCamera.at(back + 1.5, page: page, view: view, drift: false).centre
            for time in stride(from: back + 1.6, to: first.start - BookCamera.lead, by: 0.1) {
                let now = BookCamera.at(time, page: page, view: view, drift: false).centre
                let speed = hypot(now.x - last.x, now.y - last.y) * 10
                XCTAssertGreaterThan(speed, 1.5, "still at \(time) of \(wait)")
                XCTAssertLessThan(speed, BookCamera.Roam.pace * 1.6)
                last = now
            }
            let on = BookCamera.at(first.start - BookCamera.lead, page: page, view: view, drift: false).centre
            XCTAssertLessThan(hypot(on.x - first.frame.midX, on.y - first.frame.midY), 5, "all but there as it sets off, \(wait)")
        }
    }

    /// The owner's "backup vocals shouldnt shift the camera".
    func testBackingVocalsNeverMoveTheCamera() throws {
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        func stops(_ page: BookPage) -> [BookCamera.Stop] { BookCamera.stops(page, view: view, framing: .closeUp).filter { $0.roam == nil } }
        // In a line's brackets: framed, and left, as the line is without them.
        let plain = [line("the kettle hums at half past nine", 1, step: 0.3), line("I kept your jacket", 4.2, step: 0.3),
                     line("all the streetlights know my name", 7.4, step: 0.3)]
        var sung = plain
        sung[1] = line("I kept your jacket (kept it by the door)", 4.2, step: 0.3)
        let with = stops(BookPage.compose(sung, seed: 7, metrics: metrics)), without = stops(BookPage.compose(plain, seed: 7, metrics: metrics))
        XCTAssertEqual(with.count, without.count)
        XCTAssertEqual(with[2].set, without[2].set, accuracy: 1e-9, "off to the next line when the lead is done")
        // Alone in a line of its own, between two lines: no stop for it, and
        // on screen from where the camera is.
        let alone = [plain[0], line("(ooh ooh ooh)", 3.8, step: 0.3), line("I kept your jacket by the door", 5.4, step: 0.3), plain[2]]
        let page = BookPage.compose(alone, seed: 7, metrics: metrics)
        XCTAssertEqual(page.places.map(\.backing), [false, true, false, false])
        XCTAssertEqual(stops(page).map(\.focus), [1, 5.4, 7.4])
        let ooh = page.places[1], camera = BookCamera.at(4.2, page: page, view: view, drift: false)
        for x in [ooh.frame.minX, ooh.frame.maxX] {
            let point = onStage(CGPoint(x: x, y: ooh.frame.midY), camera: camera, em: em, stage: stage)
            XCTAssertTrue(point.x > 0 && point.x < stage.width && point.y > 0 && point.y < stage.height, "\(point)")
        }
        let still = BookCamera.at(3.6, page: page, view: view, drift: false).centre
        XCTAssertLessThan(hypot(still.x - camera.centre.x, still.y - camera.centre.y), 0.3, "not moved by it")
    }

    /// The owner's "can camera movement between lines be more horizontal so
    /// its like often diagonal and in instrumentals directions should alter".
    func testTheCameraGoesOnAtASlantAndTurnsInABreak() throws {
        let sung = song.filter { !$0.isInstrumental }
        let long = (0..<6).flatMap { verse in sung.map { line -> LyricsFetcher.Line in
            let by = Double(verse) * (sung.last!.end + 1)
            var line = line
            line.start += by; line.end += by
            line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + by, end: $0.end + by) }
            return line
        } }
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        var slanted = 0, moves = 0, rights = 0
        for seed in [3, 7, 41] {
            let page = BookPage.compose(long, seed: seed, title: nil, metrics: metrics)
            var steps: [Double] = []
            for (a, b) in zip(page.places, page.places.dropFirst()) where b.start - a.end < BookPage.restGap {
                let one = BookCamera.at(a.end, page: page, view: view, drift: false).centre
                let next = BookCamera.at(b.start + 1.2, page: page, view: view, drift: false).centre
                let across = Double(next.x - one.x), down = Double(next.y - one.y)
                moves += 1
                if abs(across) > abs(down) * 0.6 { slanted += 1 }
                if across > 0 { rights += 1 }
                steps.append(across)
                XCTAssertGreaterThan(down, 0, "still reads on down")
            }
            // Back and forth, never off one way across the wall.
            let turns = zip(steps, steps.dropFirst()).filter { $0 * $1 < 0 }.count
            XCTAssertGreaterThan(turns, steps.count / 5)
            for place in page.places { XCTAssertLessThan(abs(Double(place.frame.midX) - metrics.column / 2), 45) }
        }
        XCTAssertGreaterThan(Double(slanted) / Double(moves), 0.75, "most moves on a slant")
        XCTAssertGreaterThan(rights, moves / 4)
        XCTAssertLessThan(rights, moves * 3 / 4)
        // In a break: across one way, then the other, always on down, at a steady pace.
        for channel in 1...8 {
            let roam = BookCamera.Roam(down: true, tilt: 0, channel: channel)
            let ways = stride(from: 1.0, to: 24, by: 0.25).map { t -> CGPoint in
                let a = roam.offset(t), b = roam.offset(t + 0.25)
                return CGPoint(x: (b.x - a.x) * 4, y: (b.y - a.y) * 4)
            }
            XCTAssertEqual(ways[0].x > 0, channel % 2 == 1)
            XCTAssertGreaterThan(ways.map(\.x).max()!, 2.5)
            XCTAssertLessThan(ways.map(\.x).min()!, -2.5)
            XCTAssertGreaterThan(ways.map(\.y).min()!, 0.5)
            for way in ways.dropFirst(16) { XCTAssertEqual(hypot(way.x, way.y), BookCamera.Roam.pace, accuracy: 0.6) }
        }
    }

    func testCreditsAreSetAsAColophonWhereTheCameraWaitsBeforeTheSinging() throws {
        var song = self.song.map { line -> LyricsFetcher.Line in
            var line = line
            line.start += 12
            line.end += 12
            line.words = line.words.map { LyricsFetcher.Word(text: $0.text, start: $0.start + 12, end: $0.end + 12) }
            return line
        }
        song.removeAll { $0.isInstrumental }
        let credits = ["Written by: Ada Fenwick", "Produced by: Tom Hale & Iris Moor", "Strings by the Harbour Quartet"]
        let page = BookPage.compose(song, seed: 7, metrics: metrics, credits: credits)
        let colophon = try XCTUnwrap(page.colophon)
        XCTAssertEqual(colophon.credits.map(\.role), ["Written by", "Produced by", nil])
        XCTAssertEqual(colophon.credits.map(\.names), ["Ada Fenwick", "Tom Hale & Iris Moor", "Strings by the Harbour Quartet"])
        // Inked one after another as the song opens, before the first line.
        XCTAssertEqual(colophon.credits.map(\.start), colophon.credits.map(\.start).sorted())
        XCTAssertLessThan(colophon.credits.last!.start, page.places[0].start - BookCamera.lead)
        // The camera waits on it (the page fading around it, not cut away).
        let rest = try XCTUnwrap(page.rests.first)
        XCTAssertLessThan(rest.set, 0)
        XCTAssertEqual(Double(rest.centre.x), colophon.centre, accuracy: 0.001)
        XCTAssertTrue(try XCTUnwrap(page.wall).cleared.isEmpty)
        // Singing from the start: the colophon comes at the end instead.
        let atOnce = BookPage.compose(self.song, seed: 7, metrics: metrics, credits: credits)
        let late = try XCTUnwrap(atOnce.colophon)
        XCTAssertGreaterThan(late.start, atOnce.places.last!.end)
        // Inked close together there, all in within a few seconds of the
        // last line (after the page has faded away for it, 1.5 s).
        XCTAssertLessThan(late.credits.last!.start + BookPage.Colophon.enters - atOnce.places.last!.end, 3.5 + BookPage.Colophon.pageGone)
        // No credits, no colophon.
        XCTAssertNil(BookPage.compose(song, seed: 7, metrics: metrics).colophon)
        XCTAssertEqual(BookPage.Colophon.split("作词：林夕").role, "作词")
    }

    // MARK: What the page asks of the graphics chip

    /// The paper is read from four pictures in one (Tools/book-paper.swift): the scan first, exactly as it is by itself.
    func testThePaperIsReadyMade() throws {
        XCTAssertNotNil(BookPaper.layers)
        func picture(_ name: String) throws -> NSBitmapImageRep {
            try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "jpg")))))
        }
        let scan = try picture("BookPaper"), layers = try picture("BookPaperLayers")
        XCTAssertEqual(layers.pixelsWide, 2 * scan.pixelsWide); XCTAssertEqual(layers.pixelsHigh, 2 * scan.pixelsHigh)
        func grey(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Double { Double(rep.colorAt(x: x, y: y)?.redComponent ?? -1) }
        var off = 0.0, spread = [0.0, 0.0, 0.0], count = 0.0
        for y in stride(from: 5, to: scan.pixelsHigh - 5, by: 37) { for x in stride(from: 5, to: scan.pixelsWide - 5, by: 41) {
            let own = grey(scan, x, y); off += abs(own - grey(layers, x, y)); count += 1
            for (n, place) in [(0, 0), (1, 0), (0, 1)].enumerated() { spread[n] += abs(grey(layers, x + place.0 * scan.pixelsWide, y + place.1 * scan.pixelsHigh) - 0.5) }
        } }
        XCTAssertLessThan(off / count, 0.012, "the scan is as it was")
        XCTAssertLessThan(spread[1], spread[0] * 0.8, "softer"); XCTAssertLessThan(spread[2], spread[1] * 0.8, "softer still")
    }

    /// The last step of the lens looks no further than its surface reaches.
    func testTheLensSettlesWithinItsReach() {
        for pixel in [0.5, 1.0] as [CGFloat] {
            let reach = BookLens.settling(pixel: pixel).height
            // (As `wlBookLens` and `wlBookSettle` count: `wlBookFill` between two of the lens's samples.)
            for smear in stride(from: 27.0, through: 780, by: 9) {
                let taps = min(48, max(8, (0.3 * smear / 5).rounded(.down)))
                XCTAssertLessThanOrEqual(2 * smear / taps / 5 + 1, Double(reach / pixel), "\(smear) pixels")
            }
        }
    }

    /// The thread is drawn in a box that holds all of it, its shadow too, however it is flung.
    func testTheThreadIsWholeInItsBox() {
        for scale in [0.4, 1, 1.29] as [CGFloat] { for bow in [-40, -3, 0, 26] as [CGFloat] { for side in [-180, 0, 95] as [CGFloat] {
            let top = CGPoint(x: 1200, y: -60 * scale), end = CGPoint(x: 1200 + side, y: 620 * scale)
            let box = BookTagView.box(from: top, to: end, bow: bow, scale: scale), middle = CGPoint(x: (top.x + end.x) / 2 + bow, y: (top.y + end.y) / 2)
            for step in 0...40 {
                let t = CGFloat(step) / 40, u = 1 - t
                let x = u * u * top.x + 2 * u * t * middle.x + t * t * end.x, y = u * u * top.y + 2 * u * t * middle.y + t * t * end.y
                XCTAssertTrue(box.contains(CGRect(x: x - 1.5 * scale, y: y - 1.5 * scale, width: 3 * scale, height: 3 * scale)))
                XCTAssertTrue(box.contains(CGRect(x: x + 1.5 * scale, y: y + 3.5 * scale, width: 7 * scale, height: 7 * scale)), "its shadow")
            }
            XCTAssertLessThan(box.width, abs(side) + abs(bow) + 40, "and no more than it needs")
        } } }
    }

    /// The card is drawn once, sharper than it is shown, and never while its cover is coming in.
    @MainActor
    func testTheTagsCardIsAPicture() async throws {
        let cover = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true }
        let held = BookTag.Held(title: "Half Past Nine", artist: "The Harbour Lights", colour: SIMD3(0.3, 0.4, 0.5)), pictures = BookTagPictures()
        let picture = try XCTUnwrap(BookTagPictures.draw(held, cover: cover, scale: 2))
        XCTAssertEqual(picture.width, Int(BookTag.size.width * 2 * BookTagPictures.over)); XCTAssertEqual(picture.height, Int(BookTag.size.height * 2 * BookTagPictures.over))
        XCTAssertNil(pictures.picture(held, cover: cover, coverLevel: 0.5, scale: 2))
        XCTAssertNil(pictures.picture(held, cover: cover, coverLevel: 1, scale: 2), "not in the frame that asks")
        let until = Date().addingTimeInterval(5)
        // (Two screens ask by turns, each at a size of its own.)
        while [1.29, 2].contains(where: { pictures.picture(held, cover: cover, coverLevel: 1, scale: $0) == nil }), Date() < until { try await Task.sleep(nanoseconds: 50_000_000) }
        let made = try XCTUnwrap(pictures.picture(held, cover: cover, coverLevel: 1, scale: 2))
        XCTAssertTrue(made === pictures.picture(held, cover: cover, coverLevel: 1, scale: 2), "the same one from then on")
        XCTAssertNil(pictures.picture(held, cover: nil, coverLevel: 1, scale: 2), "another cover, another card")
    }
}
