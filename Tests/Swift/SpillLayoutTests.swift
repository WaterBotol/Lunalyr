import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Spill: words knock each other down into a heap of letters that lie on one
/// another, and the heap jumps up as the line where there is time for it.
@MainActor
final class SpillLayoutTests: XCTestCase {
    private typealias Spill = SpillLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func plan(_ text: String, beat: Double = 0.4, loud: Bool = false, seed: Int = 0, in room: PosterRoom? = nil) -> Spill.Plan { Spill.plan(PosterStageTests.line(text, beat: beat, seed: seed, loud: loud), in: room ?? self.room) }
    private func cue(_ plan: Spill.Plan, after: PosterLine? = nil, comes: Double? = nil, goes: Double? = nil) -> Spill.Cue {
        Spill.Cue(plan.line, after: after, comes: comes, goes: goes, exit: goes.map { $0 + Spill.timing.span } ?? plan.line.end + 0.6)
    }
    private func turn(_ one: PosterLine, _ two: PosterLine) -> Double { max(two.start - Spill.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06)) }
    /// A letter's true outline where it has come to rest.
    private func lies(_ piece: Spill.Plan.Piece, _ plan: Spill.Plan) -> [[PosterPoint]] {
        let end = piece.way.last!, c = cos(end.turn), s = sin(end.turn)
        return piece.outline.map { ring in ring.map { let p = $0 - piece.solid.centre; return end.at + PosterPoint(p.x * c - p.y * s, p.x * s + p.y * c) * plan.small } }
    }
    /// How far `p` is from the outline's edge, below 0 inside its ink.
    private func reach(_ p: PosterPoint, _ rings: [[PosterPoint]]) -> Double {
        var near = Double.infinity, turns = 0
        for ring in rings { for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count], d = b - a
            near = min(near, simd_length(p - a - d * min(1, max(0, simd_dot(p - a, d) / max(1e-12, simd_dot(d, d))))))
            if (a.y <= p.y) != (b.y <= p.y), a.x + (p.y - a.y) / (b.y - a.y) * d.x > p.x { turns += a.y <= p.y ? 1 : -1 }
        } }
        return turns != 0 ? -near : near
    }

    /// Both neighbours of a line work out its fall for themselves.
    func testTwoBuildsAreTheSameToTheLastBit() {
        for (text, loud) in [(seven, false), (seven, true), ("夜空を 泳ぐ 紙の 舟", false)] {
            let one = plan(text, loud: loud), two = plan(text, loud: loud)
            XCTAssertEqual(one.small.bitPattern, two.small.bitPattern); XCTAssertEqual(one.pieces.count, two.pieces.count)
            for (a, b) in zip(one.pieces, two.pieces) {
                XCTAssertEqual(a.way, b.way, text); XCTAssertEqual(a.home, b.home); XCTAssertEqual(a.stands, b.stands)
                XCTAssertTrue(a.way.allSatisfy { $0.at.x.isFinite && $0.at.y.isFinite && $0.turn.isFinite })
            }
            XCTAssertEqual(one.words.map(\.rest), two.words.map(\.rest))
        }
        XCTAssertNotEqual(plan(seven).pieces[0].way, plan(seven, seed: 1).pieces[0].way, "no two lines fall alike")
    }

    /// Nothing sunk into anything by more than a hair, nothing in the air,
    /// nothing below the floor, and nothing that stirs once it lies.
    func testTheLettersLieOnOneAnother() {
        // (A character of many strokes lies as the block it fills: its ink may end a little inside that.)
        for (text, beat, hair) in [(seven, 0.4, 0.02), ("it's only paper boats we made", 0.25, 0.02), ("夜空を 泳ぐ 紙の 舟", 0.5, 0.07)] {
            let plan = plan(text, beat: beat), fallen = plan.pieces.filter { !$0.way.isEmpty }, shapes = fallen.map { lies($0, plan) }
XCTAssertEqual(fallen.count, plan.words.filter { $0.falls < .infinity }.reduce(0) { $0 + $1.pieces.count })
            for (i, shape) in shapes.enumerated() {
                let points = shape.flatMap { $0 }, foot = points.map(\.y).max()!
                XCTAssertLessThan(foot, plan.rect.maxY + 1.5, text)
                XCTAssertGreaterThan(points.map(\.x).min()!, room.wide.minX - 1.5); XCTAssertLessThan(points.map(\.x).max()!, room.wide.maxX + 1.5)
                var bears = plan.rect.maxY - foot
                for (j, other) in shapes.enumerated() where i != j && simd_length(fallen[i].way.last!.at - fallen[j].way.last!.at) < (fallen[i].solid.radius + fallen[j].solid.radius + 0.05) * plan.small {
                    let near = points.map { reach($0, other) }.min()!, back = other.flatMap { $0 }.map { reach($0, shape) }.min()!
                    XCTAssertGreaterThan(min(near, back), -0.02 * plan.small, "\(text): \(i) in \(j)")
                    bears = min(bears, near, back)
                }
                XCTAssertLessThan(bears, hair * plan.small, "\(text): \(i) hangs in the air")
            }
            var cue = cue(plan); cue.gathers = nil; cue.ends = .infinity
            for word in plan.words where word.rests < .infinity {
                // Most lie within two seconds; the last is stopped 200 steps after it touched down.
                XCTAssertLessThan(word.rests - word.falls, 4.2)
                for p in word.pieces { for t in [0, 0.01, 0.4, 9] { XCTAssertEqual(Spill.pose(p, in: plan, at: word.rests + t, cue), Spill.pose(p, in: plan, at: word.rests + 1, cue)) } }
            }
        }
    }

    /// However long the line: the heap below, the word above, all of it in the stage.
    func testTheHeapNeverReachesTheWordBeingSung() {
        let card = PosterRoom(stage: CGSize(width: 640, height: 320), unit: 40, foot: 30)
        for (text, beat, loud, room) in [("oh no", 0.4, false, room), (seven, 0.4, true, room), (long, 0.4, false, room), (long, 0.17, false, room), (long + " " + long, 0.35, false, room), (seven, 0.4, false, card), ("home", 0.4, false, room)] {
            let plan = plan(text, beat: beat, loud: loud, in: room), area = plan.rect.insetBy(dx: -1, dy: -1)
            let top = plan.pieces.filter { !$0.way.isEmpty }.flatMap { lies($0, plan).flatMap { $0 } }.map(\.y).min() ?? .infinity
            XCTAssertLessThanOrEqual(plan.rect.maxY, room.stage.height + 1e-9); XCTAssertGreaterThanOrEqual(plan.rect.minY, -1e-9)
            for word in plan.words {
                XCTAssertTrue(area.contains(word.sungBox), "\(text): \(word.word.text)"); XCTAssertTrue(area.contains(word.homeBox), "\(text): \(word.word.text)")
                XCTAssertGreaterThan(top, word.sungBox.maxY + 2, "\(text): the heap is at \(word.word.text)")
                XCTAssertGreaterThan(word.sungBox.height, plan.rect.height * (beat < 0.3 ? 0.1 : 0.14))
                if word.rests < .infinity { XCTAssertLessThan(plan.small, word.size) }
            }
            for a in plan.words { for b in plan.words where a.word.id < b.word.id {
                XCTAssertFalse(a.homeBox.insetBy(dx: 1, dy: 1).intersects(b.homeBox.insetBy(dx: 1, dy: 1)))
                if a.stop == b.stop { XCTAssertFalse(a.sungBox.insetBy(dx: 1, dy: 1).intersects(b.sungBox.insetBy(dx: 1, dy: 1))) }
            } }
        }
    }

    /// Down before the voice, whole, and still until the next one knocks it off.
    func testTheSungWordStandsInTime() {
        for beat in [0.17, 0.28, 0.4, 0.8] {
            let plan = plan(seven, beat: beat), cue = cue(plan)
            for (i, word) in plan.words.enumerated() {
                let now = Spill.offset(plan, i, at: word.word.start + 0.1, cue)
                XCTAssertEqual(now.seen, 1); XCTAssertLessThan(abs(now.y), 20 * plan.scale)
                XCTAssertGreaterThan(Spill.leaves(plan, i, cue), word.word.start + min(0.1, beat * 0.5), "still there")
                XCTAssertLessThan(abs(Spill.offset(plan, i, at: word.word.start + 0.3, cue).y), 1.5, "it does not shake")
            }
            // The next one is there as it goes.
            for (stop, next) in zip(Spill.stops(plan.line), Spill.stops(plan.line).dropFirst()) {
                XCTAssertEqual(plan.words[stop.lowerBound].falls, plan.words[next.lowerBound].lands, accuracy: 0.06)
            }
        }
    }

    /// Never more than about three knocks a second; at an easy pace one word at a time.
    func testQuickWordsStandTogether() {
        for beat in [0.08, 0.12, 0.17, 0.22, 0.28, 0.32] {
            let line = PosterStageTests.line(long, beat: beat), stops = Spill.stops(line)
            XCTAssertEqual(stops.flatMap { Array($0) }, Array(line.words.indices))
            for (a, b) in zip(stops, stops.dropFirst()) { XCTAssertGreaterThanOrEqual(line.words[b.lowerBound].start - line.words[a.lowerBound].start, 1.0 / 3 - 1e-9, "at \(beat)") }
        }
        XCTAssertTrue(Spill.stops(PosterStageTests.line(long, beat: 0.35)).allSatisfy { $0.count == 1 })
        XCTAssertEqual(Spill.stops(PosterStageTests.line(long, beat: 0.17))[0].count, 3)
    }

    /// 120 frames a second, through the knocks, the heap, the jump and the end.
    func testNothingJumps() {
        for (beat, wait) in [(0.4, 2.4), (0.4, 0.3), (0.17, 0.12)] {
            let plan = plan(seven, beat: beat), next = PosterStageTests.line("then on", from: plan.line.end + wait, beat: beat, seed: 1), goes = turn(plan.line, next), cue = cue(plan, after: next, goes: goes)
            for p in plan.pieces.indices {
                let word = plan.pieces[p].word, starts = word == 0 ? cue.lands : plan.words[word].lands
                var last: Spill.Pose?
                for frame in 0..<Int((goes + 1 - starts) * 120) {
                    let pose = Spill.pose(p, in: plan, at: starts + Double(frame) / 120, cue)
                    if let last {
                        XCTAssertLessThan(simd_length(pose.at - last.at), 60 * plan.scale, "\(beat) \(p) at \(starts + Double(frame) / 120)")
                        XCTAssertLessThan(abs((pose.turn - last.turn).remainder(dividingBy: 2 * .pi)), 0.35); XCTAssertLessThan(abs(pose.size - last.size), max(last.size, pose.size) * 0.18)
                    }
                    last = pose
                }
            }
        }
    }

    /// A line timed as one stands complete from the hand-over on and only falls away at its end.
    func testALineTimedAsOneStandsWhole() {
        let line = PosterLine(runs: StageRun.make(seven.split(separator: " ").map { .init(text: String($0), start: 2, end: 6) }, glue: [Bool](repeating: false, count: 7)), seed: 0, loud: false)
        let plan = Spill.plan(line, in: room), cue = Spill.Cue(line, after: nil, comes: 1.7, goes: nil, exit: 6.6)
        XCTAssertFalse(line.timed); XCTAssertNil(cue.gathers); XCTAssertTrue(plan.pieces.allSatisfy { $0.way.isEmpty })
        for p in plan.pieces.indices {
            for t in [2.5, 4, 6.59] { XCTAssertEqual(Spill.pose(p, in: plan, at: t, cue), Spill.Pose(at: plan.pieces[p].home, size: plan.words[plan.pieces[p].word].homeSize)) }
            XCTAssertGreaterThan(Spill.pose(p, in: plan, at: 6.9, cue).at.y, plan.pieces[p].home.y + 100)
        }
        XCTAssertLessThanOrEqual(cue.lands, 2)
    }

    // MARK: What goes with the words, and the breaks

    /// "word=reading" gives a word its reading, "(oh oh)" is sung behind the lead from the word before it on.
    private func voices(_ text: String, from start: Double = 1, beat: Double = 0.5, seed: Int = 0, loud: Bool = false) -> PosterLine {
        var words: [LyricsFetcher.Word] = [], readings: [SungCaption.Word] = [], groups: [BackingVocals.Group] = [], behind: [String]?
        var at = start
        for piece in text.split(separator: " ").map(String.init) {
            if piece.hasPrefix("(") { behind = [] }
            if behind != nil {
                behind!.append(piece.filter { !"()".contains($0) })
                guard piece.hasSuffix(")"), let sung = behind else { continue }
                let own = sung.enumerated().map { LyricsFetcher.Word(text: $0.element, start: at + Double($0.offset) * 0.35, end: at + Double($0.offset) * 0.35 + 0.32) }
                groups.append(BackingVocals.Group(id: groups.count, text: sung.joined(separator: " "), start: own[0].start, end: own.last!.end, words: own, glue: [Bool](repeating: false, count: own.count))); behind = nil
                continue
            }
            let parts = piece.split(separator: "=").map(String.init)
            words.append(LyricsFetcher.Word(text: parts[0], start: at, end: at + beat * 0.9))
            if parts.count > 1 { readings.append(SungCaption.Word(id: readings.count, text: parts[1], start: at, end: at + beat * 0.9)) }
            at += beat
        }
        return PosterLine(runs: StageRun.make(words, glue: [Bool](repeating: false, count: words.count)), seed: seed, loud: loud, reading: readings, answers: groups)
    }
    private static let read = ["夜空を=yozora-o 泳ぐ=oyogu 紙の=kami-no 舟=fune", "종이배=jongibae 하나=hana 띄워=ttuiwo 보낸=bonaen 밤=bam", "私=watashi が=ga",
                               "静かな=shizukana 夜の=yoru-no 港で=minato-de 紙の=kami-no 舟を=fune-o ひとつ=hitotsu ふたり=futari で=de 流した=nagashita あの=ano 夏の=natsu-no 日=hi"]
    private static let answered = ["paper boats (oh oh) don't sink", "every little light leads home (all the way home)", "夜空を=yozora-o 泳ぐ=oyogu (oh oh) 紙の=kami-no 舟=fune", "hold (hold it) on (ooh)", "שלום לך (כן כן) עיר שלי"]
    /// A frame of a break, with a made-up music.
    private func rest(_ before: PosterLine?, _ after: PosterLine?, at time: Double, takes: Double, gives: Double, still: Bool = false, heard: Bool = true) -> PosterRest {
        var rest = PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: Self.break_, reduceMotion: still)
        guard heard else { return rest }
        let kick = exp(-5 * (time * 1.8 - (time * 1.8).rounded(.down)))
        rest.bands = (0..<PosterRest.bandCount).map { i in let x = Double(i) / 15; return min(1, max(0, kick * exp(-x * x * 20) + 0.35 + 0.35 * sin(time * 3 + x * 9))) }
        rest.level = 0.4 + 0.4 * kick; rest.beat = kick
        return rest
    }
    private static let break_ = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    /// Breaks between two lines, before the first and after the last, long and as short as they come.
    private func breaks() -> [(name: String, before: PosterLine?, after: PosterLine?, takes: Double, gives: Double)] {
        let one = voices("paper boats made of glass", seed: 1), two = voices("hold the line until morning", from: 40, seed: 2), read = voices(Self.read[0], seed: 3), takes = one.end + 0.6
        func next(_ start: Double) -> PosterLine { voices("hold the line until morning", from: start, seed: 2) }
        return [("ten seconds", one, next(takes + 10.12), takes, takes + 10), ("half a minute", one, two, takes, 39.88), ("read", read, next(read.end + 9.72), read.end + 0.6, read.end + 9.6),
                ("a moment", one, next(takes + 1.32), takes, takes + 1.2), ("an opening", nil, next(8), 0, 7.88), ("the end", one, nil, takes, .infinity), ("another layout next", one, nil, takes, takes + 5)]
    }

    /// A piece's true outline where `pose` has it.
    private func ink(_ piece: Spill.Plan.Piece, _ pose: Spill.Pose) -> CGRect {
        let c = cos(pose.turn), s = sin(pose.turn), points = piece.outline.flatMap { $0 }.map { pose.map($0 - piece.solid.centre, c, s) }
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// A reading is right under its word, as wide or nearly, clear of it and of
    /// every other, and large enough to sing from; and falls with it.
    func testAReadingIsWhatItsWordStandsOn() {
        for text in Self.read { for loud in [false, true] {
            let plan = Spill.plan(voices(text, loud: loud), in: room), area = plan.rect.insetBy(dx: -1, dy: -1)
            for word in plan.words {
                for home in [false, true] {
                    func box(_ reads: Bool) -> CGRect { plan.pieces[word.pieces].filter { $0.reads == reads }.reduce(CGRect.null) { $0.union(ink($1, Spill.Pose(at: home ? $1.home : $1.stands, size: home ? word.homeSize : word.size))) } }
                    let own = box(false), reading = box(true)
                    XCTAssertFalse(reading.isNull, word.word.text); XCTAssertTrue(area.contains(reading))
                    XCTAssertGreaterThan(reading.minY, own.maxY + 1, "\(word.word.text): clear of its word"); XCTAssertLessThan(reading.minY - own.maxY, 0.35 * own.height, "and close to it")
                    XCTAssertEqual(reading.midX, own.midX, accuracy: 2); XCTAssertLessThan(reading.height, own.height * 0.62, "second to it")
                    if !home { XCTAssertGreaterThan(reading.height, 0.026 * room.screen.height, "\(word.word.text) can be sung from") }
                    for other in plan.words where other.word.id != word.word.id && home { XCTAssertFalse(other.homeBox.insetBy(dx: 1, dy: 1).intersects(reading), "\(word.word.text) and \(other.word.text)") }
                }
                // It is there first, the word comes down on it, and neither goes through the other.
                let cue = cue(plan), gap = 0.075 * 0.6 * word.size, lands = word.word.id == 0 ? cue.lands : word.lands
                XCTAssertLessThan(abs(Spill.offset(plan, word.word.id, at: lands - 0.005, cue, reads: true).y), 3)
                for t in stride(from: lands - 0.2, to: lands + 0.8, by: 0.005) { XCTAssertGreaterThan(Spill.offset(plan, word.word.id, at: t, cue, reads: true).y - Spill.offset(plan, word.word.id, at: t, cue).y, -gap, "\(word.word.text)") }
            }
            XCTAssertTrue(plan.pieces.filter { $0.word + 1 < plan.words.count }.allSatisfy { !$0.way.isEmpty }, "its letters are in the heap too")
        } }
    }

    /// The other voice is under the floor: below the heap and every word of the
    /// lead, there when it is sung, still, and gone when it is over.
    func testAnAnswerStandsUnderTheHeap() {
        for text in Self.answered {
            let line = voices(text), plan = Spill.plan(line, in: room), stage = Spill.field(line, in: room)
            XCTAssertEqual(plan.answers.count, line.answers.count)
            for one in plan.answers {
                XCTAssertGreaterThan(one.box.minY, plan.rect.maxY + 2, text); XCTAssertLessThanOrEqual(one.box.maxY, stage.maxY + 1); XCTAssertGreaterThan(one.box.minX, stage.minX - 1); XCTAssertLessThan(one.box.maxX, stage.maxX + 1)
                XCTAssertGreaterThan(one.box.height, 0.026 * room.screen.height, "it can be read")
                for word in plan.words { XCTAssertFalse(word.sungBox.intersects(one.box)); XCTAssertFalse(word.homeBox.intersects(one.box)); XCTAssertGreaterThan(word.sungBox.height, one.box.height * 1.3, "it is not the lead") }
                for (k, letter) in one.letters.enumerated() {
                    let word = one.words[letter.word].word
                    XCTAssertFalse(Spill.rise(one, k, at: word.start - 0.3, until: .infinity).there); XCTAssertLessThan(abs(Spill.rise(one, k, at: word.start + 0.12, until: .infinity).down), 0.12 * one.size)
                    XCTAssertLessThan(abs(Spill.rise(one, k, at: one.leaves - 0.01, until: .infinity).down), 0.12 * one.size)
                    for until in [one.leaves, word.start + 0.2] { XCTAssertGreaterThan(letter.at.y + Spill.rise(one, k, at: until + 0.55, until: until).down, room.screen.maxY) }
                }
            }
            // The heap hops where it strikes the floor, and comes back to where it lay.
            for word in plan.answers.flatMap(\.words) { XCTAssertGreaterThan(Spill.hop(plan, word.box.midX, from: 0, at: word.word.start + 0.15), 5) }
            let last = plan.answers.flatMap(\.words).map(\.word.start).max()!
            XCTAssertEqual(Spill.hop(plan, plan.rect.midX, from: 0, at: last + 0.31), 0); XCTAssertFalse(Spill.hops(plan, at: last + 0.31))
        }
        XCTAssertTrue(Spill.plan(voices("paper boats"), in: room).answers.isEmpty)
    }

    /// A break starts with every letter where the line had it, never jumps, and
    /// has thrown all of them out at the top as the next line comes; with nothing
    /// before it or after it too.
    func testABreakIsTheLinesOwnLetters() {
        for (name, before, after, takes, gives) in breaks() {
            let mine = before.map { PosterPlans.plan(Spill.self, $0, in: Self.break_) }, next = after.map { PosterPlans.plan(Spill.self, $0, in: Self.break_) }
            let first = rest(before, after, at: takes, takes: takes, gives: gives), pit = SpillPit(mine, next, first)
            pit.run(first)
            if let mine, let before {
                let cue = Spill.Cue(before, after: nil, comes: nil, goes: nil, exit: takes)
                XCTAssertEqual(pit.poses(at: takes).count, mine.pieces.count)
                for own in pit.poses(at: takes) { let pose = Spill.pose(own.letter.piece, in: mine, at: takes, cue); XCTAssertLessThan(simd_length(own.at - pose.at), 0.5, name); XCTAssertEqual(own.size, pose.size, accuracy: 0.01) }
            } else { XCTAssertTrue(pit.poses(at: takes).isEmpty) }
            var last: [Int: PosterPoint] = [:], most = 0
            let end = min(gives, takes + 45), scale = Self.break_.whole.height / 0.72 / 1116
            for frame in 1..<Int((end - takes) * 60) {
                let now = rest(before, after, at: takes + Double(frame) / 60, takes: takes, gives: gives)
                pit.run(now)
                let poses = pit.poses(at: now.time)
                most = max(most, poses.count)
                for own in poses {
                    XCTAssertTrue(own.at.x.isFinite && own.at.y.isFinite && own.turn.isFinite && own.size.isFinite, name)
                    let key = own.letter.line * 1000 + own.letter.piece
                    if let was = last[key] { XCTAssertLessThan(simd_length(own.at - was), 110 * scale, "\(name): \(key) at \(now.time - takes)") }
                    last[key] = own.at
                }
            }
            XCTAssertGreaterThan(most, 0, name)
            if gives.isFinite { for own in pit.poses(at: end) { XCTAssertTrue(own.at.y < Self.break_.screen.minY || own.at.y > Self.break_.screen.maxY, "\(name): \(own.letter.piece) is out") } }
        }
    }

    /// The same music, the same show; and what the last answer still sings is sung before anything falls.
    func testABreakWaitsForTheLastAnswer() {
        let line = voices(Self.answered[1]), plan = PosterPlans.plan(Spill.self, line, in: Self.break_), takes = line.end + 0.6
        XCTAssertGreaterThan(plan.answers[0].leaves, takes)
        XCTAssertEqual(Spill.lets(plan, rest(line, nil, at: takes, takes: takes, gives: takes + 12)), plan.answers[0].leaves)
        XCTAssertLessThan(Spill.lets(plan, rest(line, nil, at: takes, takes: takes, gives: takes + 1.2)), takes + 0.5)
        func run() -> [PosterPoint] {
            let pit = SpillPit(plan, nil, rest(line, nil, at: takes, takes: takes, gives: takes + 12))
            for frame in 0..<300 { pit.run(rest(line, nil, at: takes + Double(frame) / 60, takes: takes, gives: takes + 12)) }
            return pit.poses(at: takes + 299.0 / 60).map(\.at)
        }
        XCTAssertEqual(run(), run())
    }
}
