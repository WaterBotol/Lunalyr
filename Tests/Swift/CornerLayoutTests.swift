import SwiftUI
import XCTest
@testable import VersoCustom

/// Corner: type on the floor and the two walls of a room, folding up as it is sung.
@MainActor
final class CornerLayoutTests: XCTestCase {
    private typealias Corner = CornerLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let short = "home", seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func stage(_ line: PosterLine, at time: Double, before: PosterLine? = nil, after: PosterLine? = nil, comes: Double? = nil, goes: Double? = nil, still: Bool = false) -> PosterStage {
        PosterStage(time: time, line: line, before: before, after: after, comes: comes, goes: goes, exitStart: goes.map { $0 + 0.9 } ?? line.end + WallpaperMotion.holdAfterSung, room: room, reduceMotion: still)
    }
    private struct Seen { var box: CGRect, pose: Corner.Pose }
    /// Every word's ink on the stage.
    private func seen(_ plan: Corner.Plan, _ stage: PosterStage, before: Corner.Plan? = nil, after: Corner.Plan? = nil) -> [Seen] {
        let now = Corner.moment(plan, before: before, after: after, on: stage), lens = Corner.Lens(now.eye)
        return plan.words.indices.map { i in
            let pose = Corner.pose(of: i, in: plan, now, on: stage), box = plan.words[i].box, size: Double = pose.place.size
            let wide: Double = Double(box.width) / 2 * size, high: Double = Double(box.height) / 2 * size
            let left = pose.place.u - wide, right = pose.place.u + wide, low = pose.place.v - high, top = pose.place.v + high
            let points = [left, min(right, max(left, 0)), right].flatMap { u in [low, min(top, max(low, 0)), top].map { lens(u, $0) } }
            let x = points.map(\.x), y = points.map(\.y)
            return Seen(box: CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!), pose: pose)
        }
    }
    private var lines: [(text: String, beat: Double, loud: Bool)] {
        [(short, 0.8, false), (seven, 0.4, false), (seven, 0.34, true), (long, 0.4, false), (long, 0.28, false), (long, 0.17, true), ("夜空を 泳ぐ 紙の 舟", 0.5, false), ("oh no", 0.35, true), ("I know", 0.35, false), ("unbelievably internationalisation", 0.5, false)]
    }

    /// The three faces are one sheet: they meet at the edges of the room.
    func testTheFacesMeetAtTheEdgesAndKeepStraightLinesStraight() {
        for yaw in [-0.12, 0, 0.09] {
            let lens = Corner.Lens(Corner.Eye(at: [yaw, 0.38, 1.12, 1500, 640, -20, 0, 0]))
            func same(_ a: CGPoint, _ b: CGPoint) { XCTAssertEqual(a.x, b.x, accuracy: 1e-6); XCTAssertEqual(a.y, b.y, accuracy: 1e-6) }
            for v in [0.0, 0.1, 0.4] { same(lens(0, v, on: .left), lens(0, v, on: .right)); XCTAssertEqual(lens(0, v).x, 640, accuracy: 1e-6, "the corner is upright") }
            for u in [-0.4, -0.1] { same(lens(u, 0, on: .left), lens(u, 0, on: .floor)) }
            for u in [0.1, 0.4] { same(lens(u, 0, on: .right), lens(u, 0, on: .floor)) }
            for (a, b) in [(PosterPoint(-0.4, 0.05), PosterPoint(-0.1, 0.3)), (PosterPoint(0.1, -0.2), PosterPoint(0.35, -0.02))] {
                let m = (a + b) / 2, p = lens(a.x, a.y), q = lens(b.x, b.y), r = lens(m.x, m.y)
                XCTAssertEqual((q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x), 0, accuracy: 1e-3)
            }
        }
    }

    /// Cut at the corner, a letter loses nothing and has nothing twice.
    func testALetterIsCutCleanly() {
        func area(_ rings: [[PosterPoint]]) -> Double { rings.reduce(0) { sum, c in sum + c.indices.reduce(0) { let a = c[$1], b = c[($1 + 1) % c.count]; return $0 + (a.x * b.y - b.x * a.y) / 2 } } }
        for word in ["GO", "BURNING", "夜空を"] {
            let type = PosterType.set(word, PosterFace.named("AvenirNextCondensed-Heavy")), ink = type.letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) } } }
            for share in [0.2, 0.37, 0.5, 0.81] {
                let at = type.box.minX + type.box.width * share, cut = Corner.Cut(ink, at: at, hair: 0)
                XCTAssertEqual(area(cut.left) + area(cut.right), area(ink), accuracy: 1e-9, word)
                XCTAssertTrue(cut.left.allSatisfy { $0.allSatisfy { $0.x <= at + 1e-9 } }); XCTAssertTrue(cut.right.allSatisfy { $0.allSatisfy { $0.x >= at - 1e-9 } })
            }
        }
    }

    /// A tenth of a second on, the word that is sung stands whole on the
    /// wall in the room, in full colour, and then does not stir until the
    /// next sets out; what waits lies whole on the floor, on the stage.
    func testTheSungWordStandsStillAndWholeInTheRoom() {
        for (text, beat, loud) in lines {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), plan = Corner.plan(line, in: room), area = (loud ? room.wide : room.block).insetBy(dx: -1.5, dy: -1.5), all = CGRect(origin: .zero, size: room.stage).insetBy(dx: -1, dy: -5)
            for i in line.words.indices {
                let start = line.words[i].start, slab = plan.words[i].slab, soon = seen(plan, stage(line, at: start + 0.1))
                XCTAssertGreaterThan(soon[i].pose.opacity * soon[i].pose.ink, 0.999, "\(text) \(i)"); XCTAssertEqual(soon[i].pose.above, 0, accuracy: 0.05, "\(text) \(i)")
                let half: Double = Double(plan.words[i].box.height) / 2 * soon[i].pose.place.size
                XCTAssertGreaterThan(soon[i].pose.place.v - half, -0.002, "\(text) \(i) is off the floor")
                XCTAssertTrue(area.contains(soon[i].box), "\(text) \(i): \(soon[i].box) in \(area)")
                let until = min(slab + 1 < plan.slabs.count ? plan.slabs[slab + 1].leaves : .infinity, plan.gathers, line.end + 0.5)
                for k in stride(from: start + 0.1, to: until, by: 1.0 / 60) {
                    let now = seen(plan, stage(line, at: k))[i].box
                    XCTAssertEqual(now.minX, soon[i].box.minX, accuracy: 1.6, "\(text) \(i) at \(k)"); XCTAssertEqual(now.maxY, soon[i].box.maxY, accuracy: 1.6, "\(text) \(i) at \(k)")
                }
                if slab + 1 < plan.slabs.count, plan.slabs[slab + 1].leaves - start > 0.2 {
                    let rests = seen(plan, stage(line, at: plan.slabs[slab + 1].leaves - 0.001))
                    for j in plan.slabs[slab + 1].words where slab > 0 || plan.slabs[1].leaves - start > 0.45 { XCTAssertTrue(all.contains(rests[j].box), "\(text): \(j) waits at \(rests[j].box)"); XCTAssertLessThan(rests[j].pose.place.v, 0) }
                }
            }
            for eye in plan.eyes + [plan.whole] { let beside = Corner.Lens(eye).squeeze; XCTAssertGreaterThan(min(beside.left, beside.right), 0.75, "\(text): letters beside the corner keep their width") }
        }
    }

    /// The whole line gathers as one block, large, in the room, no word on another.
    func testTheLineGathersInTheCorner() {
        for (text, beat, loud) in lines {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), plan = Corner.plan(line, in: room), area = loud ? room.wide : room.block
            let end = seen(plan, stage(line, at: max(line.end + 0.55, plan.gathers.isFinite ? plan.gathers + 0.55 : 0)))
            guard plan.single || PosterWhole.fits(line, from: plan.gathers, move: 0.42, leaves: line.end + WallpaperMotion.holdAfterSung, last: true) else { continue }
            let whole = end.map(\.box).reduce(end[0].box) { $0.union($1) }
            XCTAssertTrue(area.insetBy(dx: -1.5, dy: -1.5).contains(whole), "\(text): \(whole)")
            XCTAssertGreaterThan(max(whole.width / area.width, whole.height / area.height), 0.94, "\(text) fills it")
            for a in end.indices {
                XCTAssertEqual(end[a].pose.above, 0, accuracy: 1e-9)
                for b in end.indices where a < b {
                    let p = end[a].pose.place, q = end[b].pose.place, wide = (plan.words[a].box.width * p.size + plan.words[b].box.width * q.size) / 2, high = (plan.words[a].box.height * p.size + plan.words[b].box.height * q.size) / 2
                    XCTAssertTrue(abs(p.u - q.u) > wide - 1e-6 || abs(p.v - q.v) > high - 1e-6, "\(text): \(a) on \(b)")
                }
            }
        }
    }

    /// 120 frames a second through a line and into the next: nothing that is
    /// seen jumps, the room is one room for both, and the old line stays
    /// ahead of the new one.
    func testNothingJumpsThroughALineAndAHandOver() {
        for (beat, wait) in [(0.36, 1.2), (0.36, 0.35), (0.36, 0.1), (0.17, 0.12)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1)
            let a = Corner.plan(one, in: room), b = Corner.plan(two, in: room), turn = max(two.start - Corner.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06))
            var last: [Int: Seen] = [:]
            for frame in 0..<Int((two.end + 0.5 - one.start) * 120) {
                let t = one.start + Double(frame) / 120, first = stage(one, at: t, after: two, goes: turn), then = stage(two, at: t, before: one, comes: turn)
                let old = Corner.moment(a, before: nil, after: b, on: first)
                var now: [Int: Seen] = [:]
                if old.leaving < 1 { for (i, word) in seen(a, first, after: b).enumerated() { now[i] = word } }
                if t >= turn {
                    for (i, word) in seen(b, then, before: a).enumerated() { now[100 + i] = word }
                    let new = Corner.moment(b, before: a, after: nil, on: then)
                    if t < turn + Corner.turnTime(turn, two) { for k in 0..<6 { XCTAssertEqual(old.eye.at[k], new.eye.at[k], accuracy: 1e-6, "one room at \(t)") } }
                }
                let strip = Corner.strip(room), quick = beat < 0.3
                func there(_ word: Seen) -> Bool { word.pose.opacity > 0.05 && word.box.maxY > strip.lowerBound + 4 && word.box.minY < room.screen.maxY - 4 }
                for (key, word) in now where there(word) {
                    guard let was = last[key], there(was) else { continue }
                    // Coming in from under the picture it is close to the eye, and quick for it.
                    let size = max(300, min(was.box.width, word.box.width)), most = (quick ? 0.30 : 0.18) * size
                    XCTAssertLessThan(max(abs(word.box.midX - was.box.midX), abs(word.box.midY - was.box.midY)), most, "\(key) at \(t)")
                    XCTAssertLessThan(abs(word.box.width - was.box.width), most, "\(key) at \(t)")
                }
                if t > turn, old.leaving < 1 {
                    var foot = Double.infinity, top = -Double.infinity
                    for (i, word) in a.words.enumerated() { let place = now[i]!.pose.place, half: Double = Double(word.box.height) / 2 * place.size; foot = min(foot, place.v - half) }
                    for (i, word) in b.words.enumerated() { let place = now[100 + i]!.pose.place, half: Double = Double(word.box.height) / 2 * place.size; top = max(top, place.v + half) }
                    XCTAssertGreaterThan(foot, top, "at \(t)")
                }
                // What has gone up is out of sight when it is no longer drawn.
                if let gone = last[0], now[0] == nil, t > turn { XCTAssertLessThan(gone.box.maxY, strip.upperBound) }
                last = now
            }
            let there = seen(b, stage(two, at: two.start + 0.1, before: one, comes: turn), before: a)[0]
            XCTAssertGreaterThan(there.pose.opacity * there.pose.ink, 0.999); XCTAssertTrue(room.block.insetBy(dx: -1.5, dy: -1.5).contains(there.box))
        }
    }

    /// The Windows session, 28 Dec 2026: the second word of a line was in the picture from one frame to the next.
    /// It comes in from nothing, after a line, after the three dots and by itself.
    func testNoWordIsThereAtOnce() {
        let old = PosterStageTests.line("paper boats on a river", from: 7.5, beat: 0.4), dots = PosterStageTests.line(LyricRests.mark, from: 1, beat: 9)
        for beat in [0.17, 0.36, 0.9] { for (before, gap) in [(nil, 0), (dots, 0.6), (dots, 0.2), (old, 0.6), (old, 0.15)] as [(PosterLine?, Double)] {
            let line = PosterStageTests.line(seven, from: 10.5, beat: beat, seed: 1), plan = Corner.plan(line, in: room), was = before.map { Corner.plan($0, in: room) }
            let comes = before.map { _ in line.start - min(gap, Corner.timing.lead) }
            var last = [Double](repeating: 0, count: plan.words.count)
            for frame in 0..<Int((line.end + 1 - 9.6) * 120) {
                let t = 9.6 + Double(frame) / 120
                if let comes, t < comes { continue }
                let now = seen(plan, stage(line, at: t, before: before, comes: comes), before: was)
                for (i, word) in now.enumerated() {
                    // (How much there is of it to see: what slides in over the edge of the picture may be quick.)
                    let deep = Double(room.screen.maxY - word.box.minY), there = word.pose.opacity * min(1, max(0, deep / 120))
                    XCTAssertLessThan(there - last[i], 0.46, "word \(i) at \(t - line.start), a beat of \(beat)"); last[i] = there
                    // Whole by the time it is sung (the very first, with nothing before it, a moment after).
                    if t >= plan.words[i].word.start + (before == nil && i == 0 ? 0.05 : 0) { XCTAssertGreaterThan(word.pose.opacity, 0.999, "word \(i), a beat of \(beat)") }
                }
            }
        } }
    }

    /// Nothing is seen in the menu bar's strip, and a word at rest under it is seen whole.
    func testTheWallFadesUnderTheMenuBar() {
        for room in [room, PosterRoom(stage: CGSize(width: 480, height: 300), unit: 40)] {
            let strip = Corner.strip(room)
            for above in [0.0, 0.5, 1] { XCTAssertEqual(Corner.shows(strip.lowerBound, above: above, strip), 0, accuracy: 1e-9); XCTAssertEqual(Corner.shows(strip.upperBound, above: above, strip), 1, accuracy: 1e-9) }
            XCTAssertEqual(Corner.shows(0, above: 0, strip), 1, accuracy: 1e-9); XCTAssertLessThan(Corner.shows(room.stage.height * 0.02, above: 1, strip), 0.75)
            XCTAssertGreaterThanOrEqual(strip.lowerBound, -0.4 * room.reach.height - 1)
        }
    }

    /// Words that come fast go up together, so none is gone before it is read.
    func testQuickWordsShareTheWall() {
        let text = "running down the hallway with the lights all out"
        XCTAssertEqual(Corner.plan(PosterStageTests.line(text, beat: 0.4), in: room).slabs.count, 9)
        let quick = Corner.plan(PosterStageTests.line(text, beat: 0.17), in: room)
        XCTAssertLessThanOrEqual(quick.slabs.count, 4)
        for slab in quick.slabs.dropLast() { XCTAssertGreaterThan(quick.line.words[slab.words.upperBound].start - quick.line.words[slab.words.lowerBound].start, 0.33) }
        // The room swings less, and a lone letter is not left by itself.
        XCTAssertLessThanOrEqual(quick.eyes.map { abs($0.at[0]) }.max()!, 0.076)
        XCTAssertEqual(Corner.plan(PosterStageTests.line("I know", beat: 0.35), in: room).slabs.count, 1)
        XCTAssertEqual(quick.slabs.flatMap { Array($0.words) }, Array(quick.words.indices))
    }

    func testALineTimedAsOneStandsWhole() {
        let words = "paper boats on a river made of glass".split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 1, end: 4) }
        let line = PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: false), plan = Corner.plan(line, in: room)
        XCTAssertFalse(line.timed); XCTAssertTrue(plan.single)
        let early = seen(plan, stage(line, at: 1.11)), late = seen(plan, stage(line, at: 3.9))
        for i in plan.words.indices {
            XCTAssertGreaterThan(early[i].pose.opacity * early[i].pose.ink, 0.999); XCTAssertTrue(room.block.insetBy(dx: -1.5, dy: -1.5).contains(late[i].box))
            XCTAssertEqual(early[i].box.midX, late[i].box.midX, accuracy: 1); XCTAssertEqual(early[i].box.midY, late[i].box.midY, accuracy: 1)
        }
    }

    /// Reduce Motion: only where things stand, from one word to the next.
    func testReduceMotionOnlySteps() {
        let line = PosterStageTests.line(seven), plan = Corner.plan(line, in: room)
        for i in line.words.indices {
            let now = seen(plan, stage(line, at: line.words[i].start + 0.01, still: true)), moved = seen(plan, stage(line, at: line.words[i].start + 0.13))
            XCTAssertEqual(now[i].box.midX, moved[i].box.midX, accuracy: 1.5); XCTAssertEqual(now[i].box.maxY, moved[i].box.maxY, accuracy: 1.5)
            XCTAssertEqual(plan.words.indices.filter { now[$0].pose.ink == 1 }, Array(0...i))
            XCTAssertTrue(now.allSatisfy { $0.pose.opacity == 0 || $0.pose.opacity == 1 })
        }
    }

    /// Right to left the first word stands on the right; square characters stay near one size.
    func testOtherScripts() {
        let hebrew = Corner.plan(PosterStageTests.line("שלום לך עיר של אור"), in: room)
        for (a, b) in zip(hebrew.words, hebrew.words.dropFirst()) where abs(a.home.v - b.home.v) < 0.02 { XCTAssertGreaterThan(a.home.u, b.home.u) }
        let sizes = Corner.plan(PosterStageTests.line("ガラスの 川は どこへ 行く"), in: room).words.map(\.home.size)
        XCTAssertLessThanOrEqual(sizes.max()! / sizes.min()!, 1.51)
        XCTAssertTrue(Corner.plan(PosterLine(runs: [], seed: 0, loud: false), in: room).words.isEmpty)
    }

    // MARK: What goes with the words

    /// "word=reading", and in brackets what is sung behind the lead: half a beat a word, from just before the lead goes on.
    private func sung(_ text: String, from start: Double = 1, beat: Double = 0.5, seed: Int = 0) -> PosterLine {
        var words: [LyricsFetcher.Word] = [], reading: [SungCaption.Word] = [], groups: [BackingVocals.Group] = [], at = start
        for (n, part) in text.split(whereSeparator: { "()".contains($0) }).enumerated() {
            let pieces = part.split(separator: " ").map(String.init)
            // (Every other part is in brackets.)
            guard (n % 2 == 1) != text.hasPrefix("(") else {
                for piece in pieces {
                    let parts = piece.split(separator: "=").map(String.init)
                    words.append(.init(text: parts[0], start: at, end: at + beat * 0.9))
                    if parts.count > 1 { reading.append(.init(id: reading.count, text: parts[1], start: at, end: at + beat * 0.9)) }
                    at += beat
                }
                continue
            }
            let own = pieces.enumerated().map { LyricsFetcher.Word(text: $1, start: at - 0.05 + Double($0) * beat * 0.7, end: at - 0.1 + Double($0 + 1) * beat * 0.7) }
            groups.append(.init(id: groups.count, text: pieces.joined(separator: " "), start: own[0].start, end: own[own.count - 1].end, words: own, glue: own.map { _ in false }))
        }
        return PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: seed, loud: false, reading: reading, answers: groups)
    }
    private var read: [String] { ["夜空を=yozora-o 泳ぐ=oyogu 紙の=kami-no 舟=fune", "종이배=jongibae 하나=hana 띄워=ttuiwo", "心=kokoro が=ga", "오늘=oneul baby 밤=bam", "שלום=shalom לך=lakh"] }

    /// The music of a break: a beat twice a second, which comes up in a few
    /// frames as the ear has it, and something that moves through the middle.
    private func rest(_ time: Double, takes: Double = 10, gives: Double = 20, before: PosterLine?, after: PosterLine?, still: Bool = false) -> PosterRest {
        let since = (time * 2 - (time * 2).rounded(.down)) / 2, beat = (1 - exp(-since / 0.05)) * exp(-since * 6)
        return PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: room, reduceMotion: still,
                          bands: (0..<16).map { i in let x = Double(i) / 15; return min(1, max(0, beat * exp(-x * 5) + 0.6 * exp(-pow((x - 0.5 - 0.2 * sin(time)) / 0.2, 2)))) }, level: 0.4 + 0.4 * beat, beat: beat)
    }

    private func seen(_ word: Corner.Plan.Word, _ pose: Corner.Pose, _ lens: Corner.Lens) -> CGRect {
        let wide = word.box.width / 2 * pose.place.size, high = word.box.height / 2 * pose.place.size, u = pose.place.u, v = pose.place.v
        let points = [u - wide, min(u + wide, max(u - wide, 0)), u + wide].flatMap { u in [v - high, v + high].map { lens(u, $0) } }, x = points.map(\.x), y = points.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }
    /// Along the strip: from where to where a word reaches, and up it.
    private func span(_ word: Corner.Plan.Word, _ place: Corner.Place) -> CGRect {
        CGRect(x: place.u - word.box.width / 2 * place.size, y: place.v - word.box.height / 2 * place.size, width: word.box.width * place.size, height: word.box.height * place.size)
    }

    /// The word on the one wall, up to the corner, and what it is said as on
    /// the other from there on, at the height of its word.
    func testAWordGoesRoundTheCornerAsItsReading() {
        for text in read {
            let line = sung(text), plan = Corner.plan(line, in: room), count = line.words.count
            XCTAssertEqual(plan.words.count - count, line.words.filter { $0.reading != nil }.count, text)
            for (k, i) in line.words.filter({ $0.reading != nil }).map(\.id).enumerated() {
                let word = plan.words[i], said = plan.words[count + k]
                XCTAssertTrue(said.said); XCTAssertEqual(said.slab, word.slab)
                for (one, other) in [(word.at, said.at), (word.home, said.home)] {
                    let left = span(word, one), right = span(said, other)
                    XCTAssertLessThan(left.maxX, 0, text); XCTAssertGreaterThan(right.minX, 0, text); XCTAssertLessThan(right.maxX, 0.5, text)
                    XCTAssertGreaterThan(right.minY, left.minY - 0.03, text); XCTAssertLessThan(right.maxY, left.maxY + 0.03, text)
                }
                let now = stage(line, at: word.word.start + 0.12), moment = Corner.moment(plan, before: nil, after: nil, on: now), pose = Corner.pose(of: count + k, in: plan, moment, on: now), box = seen(said, pose, Corner.Lens(moment.eye))
                XCTAssertGreaterThan(pose.opacity * pose.ink, 0.99); XCTAssertGreaterThan(box.height, 0.026 * room.screen.height, text); XCTAssertTrue(room.screen.contains(box), text)
            }
            for set in [plan.words.map { span($0, $0.home) }] { for a in set.indices { for b in set.indices where a < b { XCTAssertFalse(set[a].insetBy(dx: 0.001, dy: 0.001).intersects(set[b].insetBy(dx: 0.001, dy: 0.001)), "\(text): \(a) on \(b)") } } }
        }
    }

    /// While somebody sings behind the lead the right wall is theirs: they
    /// come in along it, and nothing of the lead's is there.
    func testTheVoicesBehindTheLeadHaveAWallToThemselves() {
        for text in ["paper boats (oh oh) don't sink", "hold the line (hold it) until the morning comes (ooh ooh)", "every light (every single light that you left on for me) leads home", "夜空を=yozora-o 泳ぐ=oyogu (oh oh) 紙の=kami-no 舟=fune (hold on)"] {
            let line = sung(text), plan = Corner.plan(line, in: room)
            XCTAssertEqual(plan.answers.map(\.words.count), line.answers.map(\.words.count), text)
            for a in plan.answers.indices { for (i, word) in plan.answers[a].words.enumerated() {
                let now = stage(line, at: word.word.start + 0.12), moment = Corner.moment(plan, before: nil, after: nil, on: now), lens = Corner.Lens(moment.eye), pose = Corner.pose(of: i, answer: a, in: plan, moment, on: now), own = span(word, pose.place)
                XCTAssertGreaterThan(pose.opacity * pose.ink, 0.99, "\(text): \(word.word.text)"); XCTAssertGreaterThan(own.minX, 0, text)
                XCTAssertTrue(room.screen.contains(seen(word, pose, lens)), "\(text): \(word.word.text)")
                for j in plan.words.indices {
                    let other = Corner.pose(of: j, in: plan, moment, on: now)
                    guard other.opacity > 0.05, other.place.v > 0 else { continue }
                    XCTAssertFalse(own.insetBy(dx: 0.002, dy: 0.002).intersects(span(plan.words[j], other.place)), "\(text): \(word.word.text) on \(j)")
                }
                // It comes from the right, never over the floor.
                let sooner = stage(line, at: word.word.start - 0.2), before = Corner.pose(of: i, answer: a, in: plan, Corner.moment(plan, before: nil, after: nil, on: sooner), on: sooner)
                XCTAssertGreaterThan(before.place.u, pose.place.u); XCTAssertGreaterThan(before.place.v, 0)
            } }
        }
        // With nobody behind it the lead has both walls, as ever.
        XCTAssertFalse(Corner.plan(PosterStageTests.line(seven), in: room).slabs.contains { $0.shares })
    }

    func testInABreakTheTypeRunsOnAndIsGoneInTime() {
        let one = sung("paper boats on a river (oh oh)"), two = sung("hold the line until morning", from: 30), plan = Corner.plan(one, in: room), next = Corner.plan(two, in: room), takes = one.end + 0.6
        func letters(_ plan: Corner.Plan, _ rest: PosterRest) -> [Int: (at: CGPoint, pose: Corner.Pose)] {
            let stage = PosterStage(time: rest.time, line: plan.line, exitStart: rest.takes, room: room, reduceMotion: false, rests: true), now = Corner.moment(plan, before: nil, after: nil, on: stage), belt = Corner.Belt(plan, opens: rest.before == nil, seen: now.eye, on: rest), lens = Corner.Lens(belt.eye)
            let rows = (plan.stones.map(\.row).max() ?? 0) + 1
            var all: [Int: (at: CGPoint, pose: Corner.Pose)] = [:]
            for line in 0..<belt.lines { for (k, stone) in plan.stones.enumerated() { let pose = belt.pose(of: stone, line, rows, Corner.pose(of: stone.of, in: plan, now, on: stage), first: rest.before != nil); all[line * 1000 + k] = (lens(pose.place.u, pose.place.v), pose) } }
            return all
        }
        // It begins as the line stands, and the lines after it are not to be seen yet.
        let stands = seen(plan, PosterStage(time: takes, line: one, exitStart: takes, room: room, reduceMotion: false, rests: true)), begins = letters(plan, rest(takes, takes: takes, gives: takes + 10, before: one, after: two))
        for (k, letter) in begins {
            if k >= 1000 { XCTAssertGreaterThan(letter.at.y, room.screen.maxY - 60); continue }
            XCTAssertTrue(stands[plan.stones[k].of].box.insetBy(dx: -2, dy: -2).contains(letter.at), "\(k)")
        }
        let strip = Corner.strip(room)
        for (plan, opens, span) in [(plan, false, 10.0), (plan, false, 1.2), (plan, false, .infinity), (next, true, 10), (next, true, 1.2)] {
            var was: [Int: (at: CGPoint, pose: Corner.Pose)] = [:]
            for frame in 0...Int(min(span, 14) * 60) - 1 {
                let now = letters(plan, rest(takes + Double(frame) / 60, takes: takes, gives: takes + span, before: opens ? nil : one, after: span.isFinite ? two : nil))
                for (k, letter) in now where room.screen.contains(letter.at) {
                    guard let before = was[k] else { if frame > 0 { XCTAssertGreaterThan(letter.at.y, room.screen.maxY - 60, "\(k) comes in from under the picture, at \(frame) of \(span)") }; continue }
                    XCTAssertLessThan(hypot(letter.at.x - before.at.x, letter.at.y - before.at.y), span < 2 ? 140 : 110, "\(k) at \(frame) of \(span)")
                }
                was = now
            }
            if span.isFinite { XCTAssertTrue(was.values.allSatisfy { Corner.shows($0.at.y, above: 1, strip) < 0.3 }, "nothing is left on the walls, \(span)") } else { XCTAssertTrue(was.values.contains { $0.at.y > strip.upperBound && $0.at.y < room.stage.height }) }
        }
    }
}
