import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Pour: a line that stands still while paint runs down over it.
@MainActor
final class PourLayoutTests: XCTestCase {
    private typealias Pour = PourLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 720), reach: CGSize(width: 160, height: 140), unit: 88.3)
    private let short = "home", seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"
    private let covers: [[Int]] = [[0xF4452F, 0x5A1E78, 0x14327A, 0x0C5C4A], [0x1F7A5C, 0xE8B23A, 0x20404A], [0x2747B0, 0xE23A72, 0xF0C8A0], [0x7A4A2A, 0xC98A4B, 0x3A2A20], [0x9AD0E8, 0xF4A8C0, 0xFFF0C8], [0x202020, 0x888888, 0xEEEEEE], [0xC01028, 0x801018]]

    private func paints(_ cover: [Int]) -> PosterPaints {
        PosterPaints.make(cover.map { hex in Perceptual.oklab(sRGB: SIMD3(Double((hex >> 16) & 255), Double((hex >> 8) & 255), Double(hex & 255)) / 255) })
    }
    private func turn(_ one: PosterLine, _ two: PosterLine) -> Double { max(two.start - Pour.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06)) }
    /// How much of a word's box is under the paint, and of the letters' upper half in its worst column.
    private func covered(_ box: CGRect, _ edge: Pour.Edge) -> (all: Double, least: Double) {
        let parts = (0...40).map { min(1, max(0, (edge.height(at: box.minX + box.width * Double($0) / 40) - box.minY) / box.height)) }
        return (parts.reduce(0, +) / 41, parts.min()!)
    }

    /// The front is ahead of the voice: a tenth of a second on, the word is
    /// read in its new colour, and well before the next it is all under.
    func testTheSungWordIsUnderThePaintWithinATenthOfASecond() {
        for (text, beat) in [(short, 0.5), (seven, 0.4), (seven, 0.75), (long, 0.28), (long, 0.17), (seven, 0.1), ("夜空を 泳ぐ 紙の 舟", 0.5), ("oh no", 1.6)] {
            let line = PosterStageTests.line(text, beat: beat), plan = Pour.plan(line, in: room)
            for (i, word) in plan.words.enumerated() {
                let now = covered(word.box, Pour.edge(plan, at: word.word.start + 0.1)), soon = covered(word.box, Pour.edge(plan, at: word.word.start + 0.27))
                XCTAssertGreaterThan(now.all, 0.74, "\(text) at \(beat): \(i)"); XCTAssertGreaterThan(now.least, 0.30, "\(text) at \(beat): \(i)")
                XCTAssertGreaterThan(soon.all, 0.985, "\(text) at \(beat): \(i) is under"); XCTAssertGreaterThan(soon.least, 0.86, "but for its last corner, by the next word")
                // And it is not given away: the paint does not reach it long before it is sung.
                XCTAssertLessThan(covered(word.box, Pour.edge(plan, at: word.word.start - 0.26)).all, 0.10, "\(text) at \(beat): \(i) waits")
            }
        }
    }

    /// One word or sixteen: all of it in the room and as large as that lets
    /// it be, no word on another, and the edge at rest between two rows.
    func testEverythingStandsInTheRoom() {
        for (text, loud) in [(short, false), ("I", false), (seven, false), (seven, true), (long, false), ("incomprehensibilities", false), ("夜空を 泳ぐ 紙の 舟", false), ("Ça va très bien", false)] {
            let plan = Pour.plan(PosterStageTests.line(text, loud: loud), in: room), area = room.wide.insetBy(dx: -1, dy: -1), boxes = plan.words.map(\.box), whole = boxes.reduce(boxes[0]) { $0.union($1) }
            XCTAssertTrue(area.contains(whole), text)
            XCTAssertGreaterThan(max(whole.height / room.block.height, whole.width / (room.picture.width * 0.87)), 0.93, "\(text) fills it")
            for a in boxes.indices { for b in boxes.indices where a < b { XCTAssertFalse(boxes[a].insetBy(dx: 1, dy: 1).intersects(boxes[b].insetBy(dx: 1, dy: 1)), "\(text): \(a) on \(b)") } }
            for (r, fall) in plan.falls.enumerated() {
                XCTAssertGreaterThan(fall.rest.min()!, Double(plan.rows[r].box.maxY) + 2)
                if r + 1 < plan.rows.count { XCTAssertLessThan(fall.rest.max()!, Double(plan.rows[r + 1].box.minY) + 1) }
            }
            // The foot, where a translation lies, is the line's own field but for a few runs.
            XCTAssertLessThan(plan.falls.last!.rest.max()!, room.picture.maxY - room.picture.height * 0.13)
        }
    }

    /// The ground, the line's own view and the one before it have one edge
    /// for the sheet, and it is over the first word in time however late it comes.
    func testTheSheetIsOneAndInTime() {
        for (beat, wait) in [(0.4, 0.7), (0.17, 0.12), (0.4, 0.05), (0.3, 1.9)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1), turn = turn(one, two)
            let mine = Pour.plan(two, in: room), theirs = Pour.plan(two, in: room)
            var last = [Double](repeating: -.infinity, count: Pour.columns)
            for frame in 0..<80 {
                let t = turn + Double(frame) / 120, share = Pour.comes(mine, turn: turn, at: t)
                XCTAssertEqual(share, Pour.comes(theirs, turn: turn, at: t))
                let edge = Pour.sheet(mine, share)
                XCTAssertEqual(edge.y, Pour.sheet(theirs, share).y)
                for c in edge.y.indices { XCTAssertGreaterThanOrEqual(edge.y[c], last[c]) }
                last = edge.y
            }
            XCTAssertLessThan(Pour.sheet(mine, 0).high, room.picture.minY); XCTAssertGreaterThan(Pour.sheet(mine, 1).low, room.picture.maxY)
            XCTAssertGreaterThan(Pour.sheet(mine, Pour.comes(mine, turn: turn, at: two.start + 0.1)).low, mine.words[0].box.maxY, "over the first word")
            XCTAssertEqual(Pour.comes(mine, turn: turn, at: turn + 0.55), 1)
        }
    }

    /// The paint runs on to the foot only where that is then let stand:
    /// otherwise the next sheet comes down over it where it is.
    func testTheEndIsOneMoveWhereThereIsNoTimeForTwo() {
        for (beat, wait, floods) in [(0.17, 0.12, false), (0.17, 0.5, false), (0.17, 0.9, false), (0.17, 1.4, false), (0.17, 2.2, true), (0.4, 0.7, false), (0.6, 1.4, true)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("then on", from: one.end + wait, beat: beat, seed: 1), plan = Pour.plan(one, in: room), turn = turn(one, two)
            XCTAssertEqual(Pour.floods(plan, goes: turn), floods, "\(beat) \(wait)")
            // It has stood as long as it takes to read before the sheet comes.
            if floods { XCTAssertGreaterThanOrEqual(Pour.edge(plan, at: turn - PosterWhole.stands(one), flooded: true).low, room.picture.maxY) }
        }
        XCTAssertFalse(Pour.floods(Pour.plan(PosterStageTests.line(seven), in: room), goes: nil), "with nothing after it, it runs off as it stands")
    }

    /// What is left of a line that goes by itself goes under the very edge
    /// the ground runs off the foot with.
    func testALineLeavesWithItsGround() {
        let plan = Pour.plan(PosterStageTests.line(seven), in: room), exit = 5.0
        for t in stride(from: exit, to: exit + 1, by: 0.01) {
            let ground = PosterGround.here(at: t, starts: 1, leaves: exit, joins: false, joined: false)
            XCTAssertEqual(Easing.smoothstep(1 - ground.here), Pour.leaves(plan, exit: exit, at: t), accuracy: 1e-9)
        }
    }

    /// 120 frames a second: the paint only ever goes down, and never in a
    /// jump; between its moves it is the very same edge.
    func testThePaintGoesDownWithoutAJumpAndRests() {
        for (text, beat) in [(seven, 0.4), (long, 0.17), (short, 1.4), ("oh no", 0.9)] {
            let line = PosterStageTests.line(text, beat: beat), plan = Pour.plan(line, in: room)
            var last = Pour.heights(plan, at: line.start - 1), hung: [Double: Double] = [:]
            for frame in 0..<Int((line.end + 3 - line.start) * 120) {
                let t = line.start - 0.5 + Double(frame) / 120, edge = Pour.edge(plan, at: t, flooded: true)
                for c in edge.y.indices {
                    XCTAssertGreaterThanOrEqual(edge.y[c], last[c] - 0.01); XCTAssertLessThan(edge.y[c] - last[c], room.picture.height * 0.075, "\(text) at \(t)")
                }
                for run in edge.runs { XCTAssertLessThan(run.far - (hung[run.run.x] ?? 0), 6); hung[run.run.x] = run.far }
                last = edge.y
            }
            XCTAssertGreaterThan(last.min()!, room.picture.maxY)
            XCTAssertFalse(plan.stills.isEmpty)
            for still in plan.stills {
                let t = still.from.isFinite ? (still.to.isFinite ? (still.from + still.to) / 2 : still.from + 5) : still.to - 3
                XCTAssertEqual(Pour.edge(plan, at: t).region, still.edge.region)
                for (a, b) in zip(Pour.heights(plan, at: t), still.edge.y) { XCTAssertEqual(a, b, accuracy: 0.01) }
            }
        }
    }

    /// A line timed as one is there to be read before it is sung, and the
    /// paint comes down over the whole of it evenly.
    func testALineTimedAsOneIsPouredOverAtOnce() {
        let runs = "paper boats on a river made of glass".split(separator: " ").enumerated().map { StageRun(id: $0.offset, text: String($0.element), start: 1, end: 4, parts: []) }
        let line = PosterLine(runs: runs, seed: 2, loud: false), plan = Pour.plan(line, in: room), whole = plan.words.map(\.box).reduce(plan.words[0].box) { $0.union($1) }
        XCTAssertFalse(line.timed); XCTAssertEqual(plan.falls.count, 1); XCTAssertGreaterThan(plan.rows.count, 1)
        XCTAssertFalse(Pour.edge(plan, at: 0.68).touches(whole)); XCTAssertTrue(Pour.edge(plan, at: 1.42).covers(whole))
        for t in stride(from: 0.7, to: 1.5, by: 0.05) { let y = Pour.heights(plan, at: t); XCTAssertLessThan(y.max()! - y.min()!, room.picture.height * 0.34) }
        XCTAssertEqual(Pour.edge(plan, at: 3).region, Pour.edge(plan, at: 3.6).region)
    }

    /// What lies side by side is told apart, whatever the cover; the line is
    /// read ahead of the paint and through it.
    func testTheColoursAreToldApart() {
        func apart(_ a: OKLab, _ b: OKLab) -> Double { simd_length(SIMD3(a.l - b.l, a.a - b.a, a.b - b.b)) }
        for cover in covers {
            let paints = paints(cover)
            for line in 0..<8 {
                let here = Pour.coats(line, paints), next = Pour.coats(line + 1, paints)
                XCTAssertEqual(here.base, paints.line(line)); XCTAssertEqual(Pour.under(line, paints), here.base.field)
                XCTAssertGreaterThan(apart(here.base.field, here.over.field), 0.09); XCTAssertGreaterThan(apart(here.over.field, next.base.field), 0.055); XCTAssertGreaterThan(apart(here.over.field, next.over.field), 0.075)
                let ground = Perceptual.luminance(here.base.field), faint = Perceptual.contrast(Perceptual.luminance(here.waiting), ground)
                XCTAssertGreaterThan(faint, 1.6); XCTAssertLessThan(faint, 2)
                XCTAssertGreaterThan(Perceptual.contrast(Perceptual.luminance(here.over.type), Perceptual.luminance(here.over.field)), 4.5)
            }
        }
        var two = paints(covers[0]); two.all = Array(two.all.prefix(2))
        XCTAssertGreaterThan(apart(Pour.coats(0, two).over.field, Pour.coats(1, two).base.field), 0.09)
    }

    // MARK: What goes with the words, and the breaks

    /// Words with how they sound ("夜=yoru"), a beat each.
    private func reads(_ text: String, from start: Double = 1, beat: Double = 0.5, seed: Int = 0, answers: [BackingVocals.Group] = []) -> PosterLine {
        let pairs = text.split(separator: " ").map { $0.split(separator: "=").map(String.init) }
        let words = pairs.enumerated().map { LyricsFetcher.Word(text: $1[0], start: start + Double($0) * beat, end: start + Double($0) * beat + beat * 0.9) }
        let reading = pairs.enumerated().compactMap { i, pair in pair.count > 1 ? SungCaption.Word(id: i, text: pair[1], start: words[i].start, end: words[i].end) : nil }
        return PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: seed, loud: false, reading: reading, answers: answers)
    }
    /// A voice behind the lead, `each` seconds a word.
    private func behind(_ text: String, at start: Double, each: Double = 0.35, id: Int = 0) -> BackingVocals.Group {
        let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($1), start: start + Double($0) * each, end: start + Double($0) * each + each * 0.9) }
        return BackingVocals.Group(id: id, text: text, start: start, end: words.last!.end, words: words, glue: words.map { _ in false })
    }
    private let sounds = ["夜空を=yozora-o 泳ぐ=oyogu 紙の=kami-no 舟=fune", "종이배=jongibae 하나=hana 띄워=ttuiwo 보낸=bonaen 밤=bam", "Здравствуйте=zdravstvuyte дорогие=dorogiye незнакомцы=neznakomtsy", "私=watakushi 志=kokorozashi", "שלום=shalom לך=lakh"]
    /// A moment of a break, with music that moves in all its parts.
    private func rest(_ time: Double, takes: Double, gives: Double, before: PosterLine?, after: PosterLine?, painted: Bool = true) -> PosterRest {
        var rest = PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: room, reduceMotion: false, paints: painted ? EnvironmentValues().posterPaints : nil)
        rest.bands = (0..<16).map { (band: Int) -> Double in let k = Double(band), pace: Double = 1.3 + 0.21 * k; return 0.5 + 0.45 * sin(time * pace + k) }; rest.level = 0.5 + 0.4 * sin(time * 2.2); rest.beat = max(0, sin(time * 11))
        return rest
    }

    /// A reading is under its word in the space its row's paint comes to rest
    /// below: large, in nobody's way, and set down there as its word is sung.
    func testTheReadingsFloatDownUnderTheirWords() throws {
        for text in sounds { for beat in [0.5, 0.17] {
            let line = reads(text, beat: beat), plan = Pour.plan(line, in: room), boxes = plan.words.map(\.box)
            for (i, word) in plan.words.enumerated() {
                let reading = try XCTUnwrap(word.reading), box = reading.box
                XCTAssertGreaterThan(box.height, room.picture.height * 0.026, "\(text): \(i) can be sung from")
                XCTAssertTrue(room.wide.insetBy(dx: -1, dy: -1).contains(box), "\(text): \(i)"); XCTAssertGreaterThan(box.minY, word.box.maxY, "\(text): \(i) stands clear of its word")
                XCTAssertLessThan(abs(line.rightToLeft ? box.maxX - word.box.maxX : box.minX - word.box.minX), 2, "and begins where that does")
                for (k, other) in boxes.enumerated() { XCTAssertFalse(box.intersects(other), "\(text): \(i) on \(k)") }
                for other in plan.words.compactMap(\.reading) where other.at.x != reading.at.x || other.at.y != reading.at.y { XCTAssertFalse(box.intersects(other.box), "\(text): \(i) on another") }
                XCTAssertGreaterThan(reading.floor, box.maxY); XCTAssertEqual(reading.lands.count, reading.type.letters.count)
                for land in reading.lands { XCTAssertLessThan(land.at, line.words[i].start + 0.32, "\(text): \(i) is down in time") }
                XCTAssertTrue(Pour.edge(plan, at: line.words[i].start + 0.45).covers(box), "\(text): \(i) is on the paint")
                XCTAssertFalse(Pour.edge(plan, at: line.words[i].start - 0.30).covers(box))
            }
        } }
        XCTAssertNil(Pour.plan(PosterStageTests.line(seven), in: room).words[0].reading)
    }

    /// Another voice comes up under the lead, with its words on it as they are sung, and goes down again.
    func testAnotherVoiceWellsUpUnderTheLead() throws {
        for (words, at) in [("oh oh", 1.6), ("all the way home", 3.9), ("somewhere underneath the ordinary noise of all these quiet mornings", 1.4)] {
            let line = reads(seven, beat: 0.45, answers: [behind(words, at: at)]), plan = Pour.plan(line, in: room), swell = try XCTUnwrap(plan.swell), answer = try XCTUnwrap(swell.answers.first), picture = room.picture
            XCTAssertGreaterThan(swell.level - picture.height * 0.014, plan.falls.last!.rest.max()!, "\(words): below the lead's paint")
            for run in plan.runs { XCTAssertLessThan(run.top + run.length, swell.level) }
            XCTAssertGreaterThan(answer.box.minY, swell.level); XCTAssertLessThan(answer.box.maxY, picture.maxY); XCTAssertGreaterThan(answer.box.height, picture.height * 0.026)
            for (i, word) in answer.line.words.enumerated() {
                let t = word.start + 0.12, middle = answer.types[i].at.x + answer.types[i].type.box.midX * answer.size + answer.along(at: t), x = (middle - picture.minX) / picture.width
                XCTAssertTrue((0...1).contains(x), word.text); XCTAssertGreaterThan(swell.up(x, at: t), 0.75, "\(word.text) is up as it is sung")
                XCTAssertEqual(swell.now(at: t), 0)
            }
            XCTAssertNil(swell.now(at: answer.line.start - 0.5)); XCTAssertNil(swell.now(at: answer.line.end + 1.3))
            for x in [0.0, 0.5, 1] { XCTAssertGreaterThan(swell.height(x, in: picture, at: answer.line.end + 1.3), picture.maxY) }
        }
        for cover in covers { let paints = paints(cover); for line in 0..<4 {
            let own = Pour.coats(line, paints), third = Pour.third(paints, line)
            XCTAssertNotEqual(third, own.base); if paints.all.count > 3 { XCTAssertNotEqual(third, own.over) }
        } }
    }

    /// A break's sea begins as the paint lay, never jumps, and has brought the next line before that is sung.
    func testABreakIsASeaThatBeginsWhereThePaintLay() throws {
        for (text, wait) in [(seven, 12.0), (short, 6), (seven, 1.9), (long, 40)] {
            let one = PosterStageTests.line(text), takes = one.end + 0.6, two = PosterStageTests.line("then on we go", from: one.end + wait, seed: 1), gives = two.start - 0.12, a = Pour.plan(one, in: room), b = Pour.plan(two, in: room), high = room.picture.height
            func sea(_ t: Double, _ hears: Pour.Music? = nil) -> Pour.Sea? { Pour.Sea(rest(t, takes: takes, gives: gives, before: one, after: two), before: a, after: b, hears: hears) }
            let first = try XCTUnwrap(sea(takes)), lay = Pour.edge(a, at: takes)
            XCTAssertEqual(first.scene, 0); XCTAssertNil(first.now.stand); XCTAssertEqual(first.now.seed, one.seed); XCTAssertEqual(first.comes, 0)
            for (x, y) in zip(first.edge.y, lay.y) { XCTAssertEqual(x, y, accuracy: 0.05) }
            XCTAssertEqual(first.edge.runs.count, lay.runs.count)
            var was = first, music: Pour.Music?, seeds = [first.now.seed]
            for t in stride(from: takes, to: gives, by: 1.0 / 60) {
                let now = rest(t, takes: takes, gives: gives, before: one, after: two); music = music?.next(now) ?? Pour.Music(now)
                let sea = try XCTUnwrap(sea(t, music))
                if sea.scene == was.scene { for (x, y) in zip(sea.edge.y, was.edge.y) { XCTAssertLessThan(abs(x - y), high * 0.075, "\(text) at \(t)") } } else {
                    // What stood there is under the new sheet, and goes on as it was.
                    let under = try XCTUnwrap(sea.was); XCTAssertLessThan(sea.share, 0.05); seeds.append(sea.now.seed)
                    for (x, y) in zip(under.edge.y, was.edge.y) { XCTAssertLessThan(abs(x - y), high * 0.03, "\(text) at \(t)") }
                }
                XCTAssertGreaterThanOrEqual(sea.comes, was.comes); was = sea
            }
            for (x, y) in zip(seeds, seeds.dropFirst()) { XCTAssertNotEqual(paints(covers[0]).line(x), paints(covers[0]).line(y)) }
            if seeds.count > 1 { XCTAssertNotEqual(seeds.last, two.seed) }
            // The next line is there to be read before it is sung.
            XCTAssertEqual(was.comes, 1); if wait > 5 { XCTAssertEqual(try XCTUnwrap(sea(two.start - 0.9)).comes, 1) }
        }
    }

    func testABreakAtEitherEndOfASong() throws {
        let line = PosterStageTests.line(seven, from: 20), plan = Pour.plan(line, in: room)
        for t in [0.5, 6, 14, 18.5] { let sea = try XCTUnwrap(Pour.Sea(rest(t, takes: 0, gives: 19.88, before: nil, after: line), before: nil, after: plan)); XCTAssertNotNil(sea.now.stand) }
        XCTAssertNotNil(Pour.Sea(rest(23.4, takes: 23.4, gives: .infinity, before: line, after: nil), before: plan, after: nil))
        for t in [40.0, 400] { let sea = try XCTUnwrap(Pour.Sea(rest(t, takes: 23.4, gives: .infinity, before: line, after: nil), before: plan, after: nil)); XCTAssertNotNil(sea.now.stand); XCTAssertEqual(sea.comes, 0) }
        // The words that stand alone fit, are worth it, and there is always one.
        for text in [seven, long, "I", "oh no", "夜空を 泳ぐ 紙の 舟"] {
            let stands = Pour.plan(PosterStageTests.line(text), in: room).stands
            XCTAssertFalse(stands.isEmpty, text); XCTAssertLessThanOrEqual(stands.count, 8)
            for stand in stands { XCTAssertTrue(room.picture.insetBy(dx: 8, dy: 40).contains(stand.box), text); if text == seven { XCTAssertGreaterThan(stand.word.text.count, 3) } }
        }
    }

    /// Quiet music is a calm sea.
    func testTheSeaIsAsHighAsTheMusic() {
        func height(_ much: Double) -> Double {
            var now = rest(12, takes: 10, gives: 60, before: nil, after: PosterStageTests.line(seven, from: 60.2)); now.bands = [Double](repeating: much, count: 16)
            let music = Pour.Music(now), waves = (0...200).map { music.waves(Double($0) / 200, 12) }
            return waves.max()! - waves.min()!
        }
        XCTAssertLessThan(height(0), 0.06); XCTAssertGreaterThan(height(0.8), height(0) * 4); XCTAssertLessThan(height(1), 0.60)
    }
}
