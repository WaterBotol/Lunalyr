import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Fine Print: the big word is made of the line in small type, which never moves.
@MainActor
final class FinePrintLayoutTests: XCTestCase {
    private typealias Fine = FinePrintLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func stage(_ line: PosterLine, at time: Double, before: PosterLine? = nil, after: PosterLine? = nil, still: Bool = false) -> PosterStage {
        func turn(_ a: PosterLine, _ b: PosterLine) -> Double { Fine.timing.handover(.init(boundary: .init(lastOnset: a.words.last!.start, nextOnset: b.start), laterStart: b.start)) }
        let goes = after.map { turn(line, $0) }
        return PosterStage(time: time, line: line, before: before, after: after, comes: before.map { turn($0, line) }, goes: goes, exitStart: goes.map { $0 + Fine.timing.span } ?? line.end + 0.6, room: room, reduceMotion: still)
    }
    /// Every word that is there: its ink on the stage, and its stop.
    private func seen(_ plan: Fine.Plan, _ stage: PosterStage, after: Fine.Plan? = nil) -> [(id: Int, stop: Int, box: CGRect)] {
        let way = Fine.way(plan, after: after, on: stage)
        return way.stops.indices.flatMap { index -> [(id: Int, stop: Int, box: CGRect)] in
            let pose = Fine.pose(of: index, way, in: plan, on: stage)
            return pose.opacity < 0.99 ? [] : way.stops[index].words.map { ($0.word.id, index, $0.box.offsetBy(dx: pose.off.x, dy: pose.off.y)) }
        }
    }
    private var lines: [(text: String, beat: Double)] {
        [("home", 0.6), ("I", 0.4), (seven, 0.4), (seven, 0.33), (seven, 0.17), (long, 0.4), (long, 0.28), (long, 0.17), ("夜空を 泳ぐ 紙の 舟", 0.5), ("Ça était élégant", 0.5), ("antidisestablishmentarianism again", 0.6)]
    }

    /// A tenth of a second in, the word is home, whole and large; it stands
    /// still until near the next.
    func testTheSungWordIsReadableAndStandsStill() {
        for (text, beat) in lines {
            let line = PosterStageTests.line(text, beat: beat), plan = Fine.plan(line, in: room), area = CGRect(x: room.wide.minX, y: room.stage.height / 2 - 340, width: room.wide.width, height: 680)
            for word in line.words {
                func there(_ time: Double) -> CGRect? { seen(plan, stage(line, at: word.start + time)).first { $0.id == word.id }?.box }
                guard let soon = there(0.1) else { XCTFail("\(text): \(word.text) is not there"); continue }
                XCTAssertTrue(area.contains(soon), "\(text): \(word.text) \(soon)")
                XCTAssertGreaterThan(max(soon.width / area.width, soon.height / room.stage.height), 0.3, "\(text): \(word.text)")
                guard beat >= 0.3, let later = there(beat * 0.42) else { continue }
                XCTAssertEqual(soon.midX, later.midX, accuracy: 4, "\(text): \(word.text)"); XCTAssertEqual(soon.midY, later.midY, accuracy: 4, "\(text): \(word.text)")
            }
        }
    }

    /// Whole rows of small type from the foot of a word to its top, and no word on another.
    func testBlocksStandOnTheSmallRowsAndInTheRoom() {
        for (text, beat) in lines {
            let plan = Fine.plan(PosterStageTests.line(text, beat: beat), in: room), pitch = plan.sheet.pitch
            for stop in plan.stops + [plan.whole] {
                XCTAssertTrue(room.wide.insetBy(dx: -1, dy: -pitch).contains(stop.box), "\(text) \(stop.box)")
                for (i, word) in stop.words.enumerated() {
                    let rows = (word.at.y - room.screen.minY) / pitch
                    XCTAssertEqual(rows, rows.rounded(), accuracy: 0.001, text)
                    for other in stop.words[(i + 1)...] { XCTAssertFalse(word.box.insetBy(dx: 1, dy: 2).intersects(other.box.insetBy(dx: 1, dy: 2)), "\(text): \(word.word.text) on \(other.word.text)") }
                }
            }
            XCTAssertGreaterThan(max(plan.whole.box.width / room.wide.width, plan.whole.box.height / room.stage.height), 0.85, text); XCTAssertEqual(pitch, pitch.rounded())
        }
    }

    /// Quick words share the sheet rather than fly past; at an easy pace each has it alone.
    func testQuickWordsShareTheSheet() {
        for (beat, least, most) in [(0.4, 1, 1), (0.33, 1, 1), (0.17, 2, 3), (0.1, 3, 4)] {
            let line = PosterStageTests.line(long, beat: beat), groups = Fine.shared(line)
            XCTAssertEqual(groups.flatMap(Array.init), Array(line.words.indices))
            XCTAssertGreaterThanOrEqual(groups.dropLast().map(\.count).min()!, least, "\(beat)"); XCTAssertLessThanOrEqual(groups.map(\.count).max()!, most, "\(beat)")
            for (a, b) in zip(groups, groups.dropFirst()) { XCTAssertGreaterThan(line.words[b.lowerBound].start - line.words[a.lowerBound].start, 0.29) }
        }
    }

    /// 120 frames a second through a line and into the next: no word jumps,
    /// and the two lines' words and sheets move as one.
    func testNothingJumpsThroughALineAndAHandOver() {
        for (beat, wait) in [(0.4, 1.0), (0.33, 0.1), (0.17, 0.12), (0.17, 0.02)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1)
            let a = Fine.plan(one, in: room), b = Fine.plan(two, in: room), comes = stage(two, at: 0, before: one).comes!
            var last: [Int: CGRect] = [:]
            for frame in 0..<Int((two.end - one.start) * 120) {
                let t = one.start + 0.12 + Double(frame) / 120, old = stage(one, at: t, after: two), new = stage(two, at: t, before: one)
                var now: [Int: CGRect] = [:]
                for word in seen(a, old, after: b) { now[word.stop * 100 + word.id] = word.box }
                if t >= comes { for word in seen(b, new) { now[10_000 + word.stop * 100 + word.id] = word.box } }
                for (id, box) in now {
                    guard let was = last[id] else { continue }
                    XCTAssertLessThan(max(abs(box.midX - was.midX), abs(box.midY - was.midY)), 260, "\(id) at \(t)")
                    XCTAssertEqual(box.width, was.width, accuracy: 0.001)
                }
                last = now
                guard t >= comes else { continue }
                let from = Fine.way(a, after: b, on: old), into = Fine.way(b, after: nil, on: new), left = Fine.share(from, in: a, on: old), right = Fine.share(into, in: b, on: new)
                XCTAssertEqual(from.away, into.into)
                if left.high > left.low, right.high > right.low { XCTAssertEqual(left.high, right.low, accuracy: 0.001, "the sheets meet") }
                let off = Fine.pose(of: from.stops.count - 1, from, in: a, on: old), on = Fine.pose(of: 0, into, in: b, on: new)
                if off.opacity > 0, on.opacity > 0, t < two.start { XCTAssertEqual(on.off.x - off.off.x, room.screen.width * Fine.apart, accuracy: 0.001) }
            }
            XCTAssertEqual(Set(seen(b, stage(two, at: two.start + 0.1, before: one)).map(\.stop)), [0], "home \(beat) \(wait)")
            XCTAssertEqual(Fine.pose(of: 0, Fine.way(b, after: nil, on: stage(two, at: two.start + 0.15, before: one)), in: b, on: stage(two, at: two.start + 0.15, before: one)).off.y, 0, accuracy: beat > 0.3 ? 0.001 : 60)
        }
    }

    func testALineTimedAsOneStandsWhole() {
        let words = "paper boats on a river made of glass".split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 1, end: 4) }
        let line = PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: false), plan = Fine.plan(line, in: room)
        XCTAssertFalse(line.timed); XCTAssertEqual(plan.stops.count, 1)
        let early = seen(plan, stage(line, at: 1.12)), late = seen(plan, stage(line, at: 3.9))
        XCTAssertEqual(early.map(\.id), Array(0..<8)); XCTAssertEqual(early.map(\.box), late.map(\.box))
    }

    /// Reduce Motion: the whole line from the start, and nothing is ever off its place.
    func testReduceMotionStandsStill() {
        let line = PosterStageTests.line(seven), plan = Fine.plan(line, in: room)
        for word in line.words {
            let words = seen(plan, stage(line, at: word.start + 0.01, still: true))
            XCTAssertEqual(words.map(\.id), Array(0..<7)); XCTAssertEqual(words.map(\.box), plan.whole.words.map(\.box))
        }
        XCTAssertTrue(seen(plan, stage(line, at: line.start - 1, still: true)).isEmpty)
    }

    /// Both weights on one tile of whole pixels, no larger than it need be, and made once.
    func testTheSheetIsOneSmallTile() {
        for text in ["I", seven, long, "夜空を 泳ぐ 紙の 舟", "🌙", "שלום לך"] {
            for scale in [1.0, 2.0] {
                let sheet = Fine.plan(PosterStageTests.line(text), in: room).sheet, tile = sheet.pictures(scale: scale).size, made = Fine.Sheet.drawn
                XCTAssertEqual(tile.width * scale, (tile.width * scale).rounded()); XCTAssertEqual(tile.height, sheet.pitch * 13)
                XCTAssertGreaterThan(tile.width, 700); XCTAssertLessThan(tile.width * tile.height * scale * scale, 1_800_000, text)
                _ = sheet.pictures(scale: scale)
                XCTAssertEqual(Fine.Sheet.drawn, made)
            }
        }
    }

    /// Right to left the first word stands on the right, and new lines come from the left.
    func testRightToLeft() {
        let plan = Fine.plan(PosterStageTests.line("שלום לך עיר של אור"), in: room), first = plan.whole.words[0], second = plan.whole.words[1]
        if abs(first.at.y - second.at.y) < 1 { XCTAssertGreaterThan(first.box.minX, second.box.maxX) }
        XCTAssertGreaterThan(plan.stops[0].turn.way.x, 0)
    }

    // MARK: What goes with the words, and the breaks

    /// Words with their readings, and a voice behind them.
    private func voiced(_ words: [(String, String?)], from start: Double = 1, beat: Double = 0.5, answer: (text: String, at: Double)? = nil, seed: Int = 0) -> PosterLine {
        let sung = words.enumerated().map { LyricsFetcher.Word(text: $0.element.0, start: start + Double($0.offset) * beat, end: start + Double($0.offset) * beat + beat * 0.9) }
        let reading = words.enumerated().compactMap { index, word in word.1.map { SungCaption.Word(id: index, text: $0, start: sung[index].start, end: sung[index].end) } }
        let voices = answer.map { answer -> [BackingVocals.Group] in
            let words = answer.text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: answer.at + Double($0.offset) * 0.4, end: answer.at + Double($0.offset) * 0.4 + 0.36) }
            return [BackingVocals.Group(id: 0, text: answer.text, start: answer.at, end: words.last!.end, words: words, glue: words.map { _ in false })]
        } ?? []
        return PosterLine(runs: StageRun.make(sung, glue: sung.map { _ in false }), seed: seed, loud: false, reading: reading, answers: voices)
    }
    private var read: [PosterLine] {
        [voiced([("夜空を", "yozora-o"), ("泳ぐ", "oyogu"), ("紙の", "kami-no"), ("舟", "fune")]), voiced([("종이배", "jongibae"), ("하나", "hana"), ("띄워", "ttuiwo"), ("보낸", "bonaen"), ("밤", "bam")]),
         voiced([("เรือ", "ruea"), ("ลอย", "loi")]), voiced([("שלום", "shalom"), ("לך", "lekha"), ("עיר", "ir")])]
    }
    private func rest(_ time: Double, _ before: PosterLine?, _ after: PosterLine?, takes: Double = 10, gives: Double = 20) -> PosterRest {
        PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: room, reduceMotion: false)
    }
    /// Music that moves, as eased as what a layout hears.
    private func music(_ time: Double) -> (Double) -> Double { { slot in 0.4 + 0.35 * sin(time * 7 + slot * 9) } }

    /// Under its word and as wide, on the small rows, in the room, and large.
    func testAReadingIsAsWideAsItsWord() {
        for line in read {
            let plan = Fine.plan(line, in: room), pitch = plan.sheet.pitch
            for stop in plan.stops + [plan.whole] {
                XCTAssertEqual(stop.readings.map(\.word.id), stop.words.map(\.word.id))
                for (word, reading) in zip(stop.words, stop.readings) {
                    XCTAssertGreaterThan(reading.box.minY, word.at.y); XCTAssertGreaterThanOrEqual(reading.box.minX, word.box.minX - 1); XCTAssertLessThanOrEqual(reading.box.maxX, word.box.maxX + 1)
                    XCTAssertGreaterThan(reading.box.height, room.screen.height * 0.026, reading.word.text)
                    XCTAssertTrue(room.wide.insetBy(dx: -1, dy: -pitch).contains(reading.box), "\(reading.box)")
                    let rows = (reading.at.y - room.screen.minY) / pitch
                    XCTAssertEqual(rows, rows.rounded(), accuracy: 0.001)
                    for other in stop.words { XCTAssertFalse(reading.box.insetBy(dx: 1, dy: 2).intersects(other.box.insetBy(dx: 1, dy: 2)), "\(reading.word.text) on \(other.word.text)") }
                }
            }
            for stop in plan.stops where stop.words.count == 1 { XCTAssertGreaterThan(stop.readings[0].box.height, room.screen.height * 0.06, stop.words[0].word.text) }
        }
    }

    /// It comes the other way, and is home when its word is.
    func testAReadingComesTheOtherWay() {
        let line = read[0], plan = Fine.plan(line, in: room)
        for (index, word) in line.words.enumerated() {
            let turn = plan.stops[index].turn, middle = stage(line, at: turn.start + turn.span * 0.4), home = stage(line, at: word.start + 0.12)
            let on = Fine.pose(of: index, Fine.way(plan, after: nil, on: middle), in: plan, on: middle), there = Fine.pose(of: index, Fine.way(plan, after: nil, on: home), in: plan, on: home)
            XCTAssertNotEqual(on.read.x, 0); XCTAssertEqual(on.read.y, 0); XCTAssertLessThanOrEqual(on.read.x * on.off.x, 0, "\(word.text)")
            XCTAssertEqual(there.read.x, 0, accuracy: 4); XCTAssertEqual(there.off.x, 0, accuracy: 4)
        }
    }

    /// Rows of the sheet from side to side, their letters in them, and the lead clear of them while they are there.
    func testAVoiceIsLeftBlankInTheSheet() {
        for text in ["oh oh", "ooh", "all the way back home again"] {
            let line = voiced([("paper", nil), ("boats", nil), ("don't", nil), ("sink", nil)], answer: (text, 2.0)), plan = Fine.plan(line, in: room), band = plan.bands[0], pitch = plan.sheet.pitch
            XCTAssertEqual(band.frame.width, room.screen.width); XCTAssertGreaterThan(band.words[0].box.height, room.screen.height * 0.026, text)
            let rows = (band.frame.minY - room.screen.minY) / pitch
            XCTAssertEqual(rows, rows.rounded(), accuracy: 0.001)
            for word in band.words { XCTAssertTrue(band.frame.contains(word.box), text); XCTAssertGreaterThanOrEqual(word.box.minX, room.screen.minX) }
            for (a, b) in zip(band.words, band.words.dropFirst()) { XCTAssertLessThan(a.box.maxX, b.box.minX) }
            XCTAssertTrue(Fine.printed(band, at: stage(line, at: 1.7)).isEmpty); XCTAssertEqual(Fine.printed(band, at: stage(line, at: 2.1)), band.frame); XCTAssertTrue(Fine.printed(band, at: stage(line, at: band.shuts + 0.4)).isEmpty)
            for time in stride(from: 2.0, to: line.end, by: 0.05) where !Fine.printed(band, at: stage(line, at: time)).isEmpty {
                let now = stage(line, at: time), way = Fine.way(plan, after: nil, on: now)
                for (index, stop) in way.stops.enumerated() {
                    let pose = Fine.pose(of: index, way, in: plan, on: now)
                    if pose.opacity > 0, simd_length(pose.off) < 1 { XCTAssertLessThan(stop.box.maxY, band.frame.minY, "\(text) at \(time)") }
                }
            }
            XCTAssertLessThan(plan.still.box.maxY, band.frame.minY)
        }
    }

    /// It begins with the line where it stood, goes into it without a jump, and is out at the side at its end.
    func testABreakGoesIntoTheLineAndOutAtItsSide() {
        let one = PosterStageTests.line("hold the line until morning"), two = PosterStageTests.line("made of glass", from: 30.12, seed: 1), a = Fine.plan(one, in: room), b = Fine.plan(two, in: room), takes = one.end + 0.6
        func rest(_ time: Double) -> PosterRest { self.rest(time, one, two, takes: takes, gives: 30) }
        let stop = Fine.left(a, rest(takes)), first = Fine.eye(stop, in: room, since: 0, depth: Fine.depth(rest(takes)))
        for corner in [PosterPoint(0, 0), PosterPoint(400, 300)] { XCTAssertEqual(simd_length(first.place(corner) - corner), 0, accuracy: 0.001) }
        XCTAssertEqual(Fine.out(rest(takes)), 0); XCTAssertEqual(Fine.out(rest(29.999)), 1, accuracy: 0.01); XCTAssertLessThan(Fine.depth(rest(29.9)), 0.02)
        let views = Fine.views(a, b, on: rest(12))
        XCTAssertTrue(views.last!.next); XCTAssertTrue(zip(views, views.dropFirst()).allSatisfy { $0.comes < $1.comes })
        for view in views {
            var last: Fine.Eye?
            for frame in 0..<1200 {
                let eye = Fine.eye(view.stop, in: room, since: Double(frame) / 120, depth: Fine.depth(rest(takes + Double(frame) / 120)))
                if let last { XCTAssertLessThan(simd_length(eye.place(last.at) - last.place(last.at)), room.screen.width * 0.012, "\(frame)"); XCTAssertEqual(eye.scale / last.scale, 1, accuracy: 0.03) }
                last = eye
            }
            XCTAssertGreaterThan(last!.scale * view.stop.tall, room.screen.height * 0.6, "a letter as large as the screen")
        }
    }

    /// The opening of a song, its end, and hardly a break at all.
    func testABreakWithNothingBeforeOrAfterIt() {
        let one = PosterStageTests.line("made of glass"), two = PosterStageTests.line("paper boats", from: 20.12, seed: 1), a = Fine.plan(one, in: room), b = Fine.plan(two, in: room)
        XCTAssertEqual(Fine.views(nil, b, on: rest(14, nil, two)).map(\.stands), [false]); XCTAssertTrue(Fine.views(a, nil, on: rest(14, one, nil, gives: .infinity)).allSatisfy(\.stands))
        for time in [10.0, 70, 600] { XCTAssertTrue(Fine.depth(rest(time, one, nil, gives: .infinity)).isFinite); XCTAssertEqual(Fine.out(rest(time, one, nil, gives: .infinity)), 0) }
        XCTAssertLessThan(Fine.depth(rest(10.6, one, two, gives: 11.2)), 0.02, "no time to go in"); XCTAssertEqual(Fine.views(a, b, on: rest(10.6, one, two, gives: 11.2)).count, 1)
        for row in Fine.rows(70, voice: music(3)) { XCTAssertTrue((0...1).contains(row)) }
    }

    /// Every other small row is the reading, and the tile still fits together.
    func testTheSheetHasTheReadingToo() {
        for line in read {
            let sheet = Fine.plan(line, in: room).sheet, tile = sheet.pictures(scale: 1).size
            XCTAssertEqual(sheet.readings.count, line.words.count); XCTAssertEqual(tile.height, sheet.pitch * 26); XCTAssertGreaterThan(tile.width, 700)
        }
    }
}
