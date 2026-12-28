import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Both Ways: a letter of one word and a letter of the next are one solid,
/// which turns a quarter; read, it is flat type.
@MainActor
final class BothWaysLayoutTests: XCTestCase {
    private typealias Both = BothWaysLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func letter(_ text: String) -> Both.Letter {
        Both.plan(PosterStageTests.line(text), in: room).cards[0].letters[0]
    }
    private func handover(_ one: PosterLine, _ two: PosterLine) -> Double { max(two.start - Both.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06)) }

    /// The truth, asked along a sight line: which letter's face is met first, or none (0), 1 the front letter's, 2 the side's, 3 an edge of both.
    private func met(_ a: Both.Cut, _ b: Both.Cut, _ x: Double, _ y: Double, turn: Double, tip: Double, way: Double) -> Int {
        func inside(_ cut: Both.Cut, _ x: Double, _ s: Double) -> Bool { cut.left.runs.contains { !$0.thin && s >= $0.top && s < $0.foot && x > $0.at(s).low && x < $0.at(s).high } }
        let st = sin(turn), ct = cos(turn), sp = sin(tip), cp = cos(tip)
        var z = 1.1, wasA = false, wasB = false
        while z > -1.1 {
            let far = y * sp + z * cp, s = y * cp - z * sp + 0.5
            let inA = s >= 0 && s < 1 && inside(a, x * ct - way * far * st, s), inB = s >= 0 && s < 1 && inside(b, x * st + way * far * ct, s)
            if inA, inB { return wasA && !wasB ? 1 : wasB && !wasA ? 2 : 3 }
            wasA = inA; wasB = inB; z -= 0.007
        }
        return 0
    }

    /// Letters with holes, limbs one behind another and round walls, at several turns either way: what is drawn last at a place is what is really in front there.
    func testWhatIsDrawnIsWhatIsInFront() {
        for pair in ["HO", "MW", "8B", "GS", "RE"] {
            let a = letter(String(pair.first!)), b = letter(String(pair.last!))
            for way in [1.0, -1] {
                let solid = Both.Solid(front: a.cut, side: b.cut, way: way)
                for turn in way > 0 ? [0.3, 0.8, 1.3] : [0.6, 1.1] {
                    let tip = Both.tip * sin(turn * 2), pose = Both.Pose(at: .zero, size: 100, tall: 100, turn: turn, tip: tip), seen = solid.seen(pose, way)
                    var wrong = 0
                    for x in stride(from: -0.70, through: 0.70, by: 0.1) { for y in stride(from: -0.75, through: 0.75, by: 0.1) {
                        let top = seen.last { $0.path.contains(CGPoint(x: x * 100, y: y * 100)) }, drawn = top.map { solid.fills[$0.fill].front ? 1 : 2 } ?? 0
                        func truth(_ dx: Double, _ dy: Double) -> Int { met(a.cut, b.cut, x + dx, y + dy, turn: turn, tip: tip, way: way) }
                        // Only where a hair to any side changes nothing: edges are for the eye.
                        let real = truth(0, 0)
                        if real != drawn, real != 3, [(0.015, 0), (-0.015, 0), (0, 0.015), (0, -0.015)].allSatisfy({ truth($0.0, $0.1) == real }) { wrong += 1 }
                    } }
                    XCTAssertLessThanOrEqual(wrong, 1, "\(pair) at \(turn), \(way)")
                }
            }
        }
    }

    /// A hair into the turn it covers what the front letter covers, a hair before its end the side letter: nothing jumps as the flat type takes over.
    func testAtEitherEndItIsTheLetter() {
        for pair in ["SG", "QE", "!A", "I?", "二人", "夜空"] {
            let letters = Both.plan(PosterStageTests.line(pair.map(String.init).joined(separator: " ")), in: room).cards.map { $0.letters[0] }, a = letters[0], b = letters[1]
            for way in [1.0, -1] {
                let solid = Both.Solid(front: a.cut, side: b.cut, way: way)
                for (u, letter) in [(0.003, a), (0.997, b)] {
                    let pose = Both.pose(a, b, u), seen = solid.seen(pose, way), flat = letter.path.applying(CGAffineTransform(translationX: letter.at.x, y: letter.at.y)), box = flat.boundingRect.insetBy(dx: -12, dy: -12)
                    var wrong = 0, asked = 0
                    // (Off the middle, where a strut, seen on edge, holds the two strokes of 二 together.)
                    for x in stride(from: box.minX + 5, to: box.maxX, by: box.width / 40) { for y in stride(from: box.minY, to: box.maxY, by: box.height / 40) {
                        let p = CGPoint(x: x, y: y), there = flat.contains(p)
                        // (Not at its edge.)
                        guard [(4.0, 0.0), (-4, 0), (0, 4), (0, -4)].allSatisfy({ flat.contains(CGPoint(x: x + $0.0, y: y + $0.1)) == there }) else { continue }
                        asked += 1
                        if seen.contains(where: { $0.path.contains(p) }) != there { wrong += 1 }
                    } }
                    XCTAssertGreaterThan(asked, 400); XCTAssertLessThanOrEqual(wrong, 3, "\(pair) at \(u), \(way)")
                }
            }
        }
    }

    /// Whichever way a letter turns, its walls are looked for in the same order, and the nearer of two neighbours is drawn last.
    func testNeighboursLieInOrder() {
        XCTAssertEqual(Both.order([(0, 0.4), (0, 0.2), (0, 0)], 1), [2, 1, 0]); XCTAssertEqual(Both.order([(0, 1), (0, 0.9), (0, 0.7)], 1), [0, 1, 2])
        XCTAssertEqual(Both.order([(0, 0.4), (0, 0.2), (0, 0)], -1), [0, 1, 2]); XCTAssertEqual(Both.order([(0, 1), (0, 0.4), (0, 0.1)], 1), [0, 2, 1])
        XCTAssertEqual(Both.order([(0, 0.4), (0, 0.2), (1, 0.4), (1, 0.2)], 1), [3, 2, 1, 0], "the row below first")
    }

    /// A tenth of a second on the sung word stands flat, large, inside the room and clear of the others.
    func testTheSungWordStandsWithinATenthOfASecond() {
        for (text, beat, loud) in [("home", 0.4, false), (seven, 0.4, false), (seven, 0.33, true), (long, 0.28, false), (long, 0.17, false), (seven, 0.1, false), ("夜空を 泳ぐ 紙の 舟", 0.5, false), ("incomprehensibilities I", 0.6, false)] {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), plan = Both.plan(line, in: room), area = room.wide.insetBy(dx: -1, dy: -1)
            XCTAssertEqual(plan.cards.flatMap { $0.spots.map(\.word.id) }, Array(line.words.indices))
            for from in [nil, line.start - 0.42, line.start - 0.06] as [Double?] {
                let comes = plan.cards.indices.map { Both.coming($0, of: plan, from: from) }
                for (i, card) in plan.cards.enumerated() {
                    XCTAssertGreaterThanOrEqual(comes[i].start, from ?? line.start - 0.041)
                    // (Coming on out of nothing it is as good as there: it is not drawn any sooner.)
                    let there = Both.turned(1, comes[i], at: card.spots[0].word.start + 0.1)
                    XCTAssertGreaterThan(there, i == 0 && from == nil ? 0.9 : 0.999, "\(text) \(i) from \(String(describing: from))")
                    if i > 0 { XCTAssertGreaterThanOrEqual(comes[i].start, comes[i - 1].there - 1e-6, "\(text) at \(beat): one turn at a time") }
                }
            }
            for card in plan.cards + [plan.whole].compactMap({ $0 }) {
                XCTAssertGreaterThan(max(card.box.width / room.block.width, card.box.height / room.block.height), 0.85, "\(text) is large")
                for spot in card.spots {
                    XCTAssertTrue(area.contains(spot.box), "\(text): \(spot.word.text) is in the room")
                    for other in card.spots where other.word.id > spot.word.id { XCTAssertFalse(spot.box.insetBy(dx: 1, dy: 1).intersects(other.box.insetBy(dx: 1, dy: 1)), "\(text): \(spot.word.text) on \(other.word.text)") }
                }
            }
        }
    }

    /// Words too quick to be turned one by one stand together, and the stage never turns over more than about three times a second.
    func testQuickWordsStandTogether() {
        for beat in [0.08, 0.12, 0.17, 0.2, 0.25, 0.28] {
            let line = PosterStageTests.line(long, beat: beat), cards = Both.cards(line)
            XCTAssertEqual(cards.flatMap { Array($0) }, Array(line.words.indices))
            for (a, b) in zip(cards, cards.dropFirst()) { XCTAssertGreaterThanOrEqual(line.words[b.lowerBound].start - line.words[a.lowerBound].start, 0.31 - 1e-9, "at \(beat)") }
        }
        XCTAssertTrue(Both.cards(PosterStageTests.line(long, beat: 0.33)).allSatisfy { $0.count == 1 })
    }

    /// The letters shared out: every one of either card once, in order, row to row.
    func testEveryLetterHasItsPlace() {
        for (one, two, beat) in [("take", "me", 0.5), ("me", "incomprehensibilities", 0.5), ("running down the hallway with the lights", "out", 0.17), ("I", "I", 0.5)] {
            let a = Both.plan(PosterStageTests.line(one, beat: beat), in: room).cards[0], b = Both.plan(PosterStageTests.line(two, beat: beat), in: room).cards[0], slots = Both.slots(a, b, way: 1)
            XCTAssertEqual(slots.compactMap(\.from).sorted(), Array(a.letters.indices)); XCTAssertEqual(slots.compactMap(\.to).sorted(), Array(b.letters.indices))
            XCTAssertTrue(slots.allSatisfy { ($0.solid != nil) == ($0.from != nil && $0.to != nil) })
            for (p, q) in zip(slots, slots.dropFirst()) where p.row == q.row { XCTAssertGreaterThan(q.along, p.along) }
        }
    }

    /// 120 frames a second through every turn: a letter goes from its own place to the other's without a jump, and is at rest at both ends.
    func testNothingJumps() {
        for beat in [0.17, 0.33, 0.5] {
            let plan = Both.plan(PosterStageTests.line(seven, beat: beat), in: room)
            for i in plan.cards.indices.dropFirst() {
                let coming = Both.coming(i, of: plan, from: nil), a = plan.cards[i - 1], b = plan.cards[i]
                for slot in plan.turns[i] {
                    let from = slot.from.map { a.letters[$0] }, to = slot.to.map { b.letters[$0] }
                    func pose(_ t: Double) -> Both.Pose { Both.pose(from, to, Both.turned(slot.along, coming, at: t, out: to == nil)) }
                    let first = pose(coming.start), last = pose(coming.there)
                    if let from { XCTAssertEqual(simd_distance(first.at, from.at), 0, accuracy: 1e-6); XCTAssertEqual(first.size, from.size, accuracy: 1e-6) }
                    if let to { XCTAssertEqual(simd_distance(last.at, to.at), 0, accuracy: 1e-6); XCTAssertEqual(last.size, to.size, accuracy: 1e-6) }
                    XCTAssertEqual(first.turn, 0); XCTAssertEqual(last.turn, .pi / 2, accuracy: 1e-9); XCTAssertEqual(last.tip, 0, accuracy: 1e-9)
                    var was = first
                    for t in stride(from: coming.start, through: coming.there, by: 1.0 / 120) {
                        let now = pose(t)
                        XCTAssertGreaterThanOrEqual(now.turn, was.turn - 1e-9)
                        XCTAssertLessThan(now.turn - was.turn, 0.36, "at \(beat)"); XCTAssertLessThan(abs(now.tip - was.tip), 0.30)
                        XCTAssertLessThan(simd_distance(now.at, was.at), room.stage.width * 0.09)
                        was = now
                    }
                }
            }
        }
    }

    /// A line timed as one stands whole from its start, and turns away whole.
    func testALineTimedAsOneStandsWhole() {
        let words = seven.split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 2, end: 5) }
        let line = PosterLine(runs: StageRun.make(words, glue: [Bool](repeating: false, count: words.count)), seed: 0, loud: false), plan = Both.plan(line, in: room)
        XCTAssertFalse(line.timed); XCTAssertEqual(plan.cards.count, 1); XCTAssertEqual(plan.cards[0].spots.count, 7); XCTAssertNil(plan.whole)
        let show = Both.Show(plan, after: nil, comes: nil, goes: nil, exit: 5.6)
        XCTAssertTrue(show.endsWhole(plan)); XCTAssertLessThan(show.comes[0].there, 2.17)
    }

    /// The same every time, and quickly.
    func testThePlanIsAPureFunction() {
        let line = PosterStageTests.line(seven), a = Both.plan(line, in: room), b = Both.plan(line, in: room)
        XCTAssertEqual(a.cards.map { $0.letters.map(\.at) }, b.cards.map { $0.letters.map(\.at) })
        for (p, q) in zip(a.turns.joined(), b.turns.joined()) { XCTAssertEqual(p.solid?.rungs, q.solid?.rungs); XCTAssertEqual(p.solid?.fills.count, q.solid?.fills.count) }
    }

    // MARK: What goes with the words

    /// Words a beat apart, each with its reading ("夜空を=yozora-o"), and answers by the word they come after.
    private func said(_ text: String, beat: Double = 0.55, seed: Int = 0, answers: [(after: Int, text: String)] = []) -> PosterLine {
        var words: [LyricsFetcher.Word] = [], reading: [SungCaption.Word] = []
        for (i, piece) in text.split(separator: " ").enumerated() {
            let parts = piece.split(separator: "="), start = 1 + Double(i) * beat
            words.append(.init(text: String(parts[0]), start: start, end: start + beat * 0.94))
            if parts.count > 1 { reading.append(.init(id: i, text: String(parts[1]), start: start, end: start + beat * 0.94)) }
        }
        // (One run a word, as written here: `make` parts a Japanese line at words of its own.)
        let runs = words.compactMap { StageRun.make([$0], glue: [false]).first }.enumerated().map { (i, run) in var run = run; run.id = i; return run }
        let groups = answers.enumerated().map { k, answer -> BackingVocals.Group in
            let start = 1 + (Double(answer.after) + 0.7) * beat
            let sung = answer.text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: start + Double($0.offset) * 0.35, end: start + Double($0.offset) * 0.35 + 0.32) }
            return .init(id: k, text: answer.text, start: sung[0].start, end: sung[sung.count - 1].end, words: sung, glue: sung.map { _ in false })
        }
        return PosterLine(runs: runs, seed: seed, loud: false, reading: reading, answers: groups)
    }
    /// The same screen with the lyrics at their smallest.
    private var smallest: PosterRoom { PosterRoom(stage: room.stage, reach: room.reach, unit: 36) }
    private let readings = ["夜空を=yozora-o 泳ぐ=oyogu 紙の=kami-no 舟=fune", "종이배=jongibae 하나=hana 띄워=ttuiwo 보낸=bonaen 밤=bam", "привет=privet мой=moy старый=staryy город=gorod", "君の=kimi-no love 忘れない=wasurenaide forever"]
    private func rest(_ time: Double, before: PosterLine?, after: PosterLine?, takes: Double = 10, gives: Double = 20, bands: [Double] = []) -> PosterRest {
        PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: room, reduceMotion: false, bands: bands)
    }

    /// Every reading runs along the foot of its own word, large enough, in the picture and on nothing else.
    func testReadingsRunAlongTheFeetOfTheirWords() throws {
        for text in readings { for beat in [0.2, 0.55] { for room in [room, smallest] {
            let plan = Both.plan(said(text, beat: beat), in: room)
            for (c, card) in (plan.cards + (plan.whole.map { [$0] } ?? [])).enumerated() {
                XCTAssertEqual(card.reads.map(\.word.id), card.spots.filter { $0.word.reading != nil }.map(\.word.id), text)
                for read in card.reads {
                    let own = try XCTUnwrap(card.spots.first { $0.word.id == read.word.id }), cap = read.type.cap * read.size
                    XCTAssertGreaterThan(read.box.minY, own.box.maxY, "\(read.word.text)"); XCTAssertLessThan(read.box.minY - own.box.maxY, own.box.height, "it is its word's")
                    XCTAssertEqual(read.box.midX, own.box.midX, accuracy: 1); XCTAssertTrue(room.screen.contains(read.box), read.word.text)
                    if c < plan.cards.count { XCTAssertGreaterThan(cap, 0.026 * room.picture.height, "\(read.word.text) at \(beat)") }
                    for spot in card.spots { XCTAssertFalse(spot.box.insetBy(dx: 1, dy: 1).intersects(read.box.insetBy(dx: 1, dy: 1)), "\(read.word.text) on \(spot.word.text)") }
                    for other in card.reads where other.word.id != read.word.id { XCTAssertFalse(other.box.insetBy(dx: 1, dy: 1).intersects(read.box.insetBy(dx: 1, dy: 1))) }
                }
            }
        } } }
        XCTAssertTrue(Both.plan(PosterStageTests.line(seven), in: room).cards.allSatisfy(\.reads.isEmpty))
    }

    /// An answer is on the side of the block, on its end, and never on any card of the line.
    func testAnswersAreOnTheSide() throws {
        for (text, answers) in [("paper boats don't sink", [(1, "oh oh")]), ("hold the line until the morning", [(2, "hold it"), (5, "ooh ooh")]), ("no", [(0, "they never never sink at all")]), (readings[0], [(1, "every morning")])] {
            for seed in 0...1 {
                let line = said(text, seed: seed, answers: answers), plan = Both.plan(line, in: room), cards = plan.cards + (plan.whole.map { [$0] } ?? [])
                XCTAssertEqual(plan.voices.count, answers.count)
                for (voice, answer) in zip(plan.voices, line.answers) {
                    XCTAssertEqual(voice.spoken.map(\.word.text), answer.words.map(\.text)); XCTAssertEqual(voice.right, seed == 0)
                    for (k, word) in voice.spoken.enumerated() {
                        XCTAssertTrue(room.screen.contains(word.box), "\(text): \(word.word.text) \(word.box)"); XCTAssertGreaterThan(word.type.cap * word.size, 0.026 * room.picture.height, word.word.text)
                        for card in cards { XCTAssertFalse(card.box.intersects(word.box), "\(text): \(word.word.text)"); for read in card.reads { XCTAssertFalse(read.box.intersects(word.box)) } }
                        // Turned into sight as it is sung, and not before the last one.
                        let into = Both.into(voice, k)
                        XCTAssertLessThan(into.there, word.word.start + 0.1); XCTAssertGreaterThan(into.start, word.word.start - 0.4); XCTAssertGreaterThan(voice.goes, word.word.start + 0.15)
                        XCTAssertFalse(word.letters.isEmpty)
                    }
                    // (Its type is on its end, and along its line is down on either side: nothing is read from the foot up.)
                    XCTAssertEqual(voice.map(0, PosterPoint(1, 0)).y - voice.map(0, PosterPoint(0, 0)).y, voice.spoken[0].size, accuracy: 0.001)
                    for (a, b) in zip(voice.spoken, voice.spoken.dropFirst()) where abs(a.at.x - b.at.x) < 1 { XCTAssertLessThan(a.box.midY, b.box.midY, "\(text): \(a.word.text), \(b.word.text)") }
                }
            }
        }
    }

    /// In a break every letter starts flat, turns without a jump, is flat again as it leaves, and all are gone in the end.
    func testABreakTurnsAndLeaves() {
        for span in [1.1, 2, 10, 60, .infinity] { for along in [0.0, 0.3, 1] {
            let gives = 10 + span, leaves = Both.leaves(along, span: span.isFinite ? span : 60)
            XCTAssertGreaterThanOrEqual(leaves.start, -span); XCTAssertLessThanOrEqual(leaves.there, 1e-9); if along == 1 { XCTAssertEqual(leaves.there, 0, accuracy: 1e-9) }
            func turned(_ t: Double) -> Double { Both.turned(along, read: along, voice: 0.6, on: rest(t, before: nil, after: nil, gives: gives)) }
            XCTAssertEqual(turned(10), 0, accuracy: 1e-9)
            var last = 0.0, most = 0.0
            for frame in 0...Int(min(span, 70) * 60) {
                let t = 10 + Double(frame) / 60, now = turned(t)
                XCTAssertLessThan(abs(now - last), 0.045, "\(span) at \(t)"); last = now; most = max(most, now)
                if span.isFinite, t >= gives + leaves.start { XCTAssertEqual(now, now.rounded(), accuracy: 0.001, "flat as it leaves") }
            }
            XCTAssertGreaterThan(most, span > 9 ? 0.99 : 0.01)
        } }
    }

    /// A beat pushes what moves in a break; it does not throw it about.
    func testTheMusicHasWeight() {
        var weight = Both.Weight(), last = 0.0, most = 0.0
        let quiet = [Double](repeating: 0, count: 16), loud = [Double](repeating: 1, count: 16)
        for frame in 0...240 {
            let t = 10 + Double(frame) / 60
            weight.follow(rest(t, before: nil, after: nil, bands: (10..<16).contains(frame % 60) ? loud : quiet), hz: 1.3)
            weight.follow(rest(t, before: nil, after: nil, bands: loud), hz: 1.3)
            let now = weight.voice(0.5)
            XCTAssertLessThan(abs(now - last), 0.2); XCTAssertTrue((-0.001...1.001).contains(now)); most = max(most, now); last = now
        }
        XCTAssertGreaterThan(most, 0.12, "and it is felt")
        // After a jump in the song it starts anew.
        weight.follow(rest(17, before: nil, after: nil, bands: loud), hz: 1); XCTAssertEqual(weight.voice(0.3), 1, accuracy: 0.001)
    }
}
