import SwiftUI
import XCTest
@testable import VersoCustom

/// Heavy: a tower of type that hops for each row driven in under it.
@MainActor
final class HeavyLayoutTests: XCTestCase {
    private typealias Heavy = HeavyLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let short = "home", seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func stage(_ line: PosterLine, at time: Double, before: PosterLine? = nil, after: PosterLine? = nil, comes: Double? = nil, goes: Double? = nil, still: Bool = false) -> PosterStage {
        PosterStage(time: time, line: line, before: before, after: after, comes: comes, goes: goes, exitStart: goes.map { $0 + 0.8 } ?? line.end + 0.6, room: room, reduceMotion: still)
    }
    private func poses(_ plan: Heavy.Plan, _ stage: PosterStage, before: Heavy.Plan? = nil, after: Heavy.Plan? = nil) -> [Heavy.Pose] {
        let now = Heavy.moment(plan, before: before, after: after, on: stage)
        return plan.words.indices.map { Heavy.pose(of: $0, in: plan, now) }
    }
    /// The word's ink on the stage.
    private func box(_ pose: Heavy.Pose, _ word: Heavy.Plan.Word) -> CGRect {
        let ink = word.type.box, corners = [ink.minY, ink.midY, ink.maxY].flatMap { y in [ink.minX, ink.maxX].map { pose(PosterPoint($0, y)) } }
        let x = corners.map(\.x), y = corners.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    /// However many rows, at every word: what has been sung rests in the
    /// room, and a tenth of a second on the new word is there, whole, and
    /// as large as it will stand.
    func testTheTowerStaysInItsRoomAndTheSungWordIsReadable() {
        for (text, beat, loud) in [(short, 0.4, false), (seven, 0.4, false), (seven, 0.34, true), (long, 0.4, false), (long, 0.17, false), ("夜空を 泳ぐ 紙の 舟", 0.5, false), ("oh no", 0.35, true), ("I know", 0.35, false)] {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), plan = Heavy.plan(line, in: room), area = (loud ? room.wide : room.block).insetBy(dx: -1, dy: -1)
            for i in line.words.indices {
                let start = line.words[i].start, soon = poses(plan, stage(line, at: start + 0.1)), rests = poses(plan, stage(line, at: start + 0.01, still: true))
                XCTAssertGreaterThan(soon[i].opacity, 0.999, "\(text) \(i)")
                XCTAssertEqual(box(soon[i], plan.words[i]).width / box(rests[i], plan.words[i]).width, 1, accuracy: 0.16, "\(text) \(i)")
                for j in 0...i {
                    XCTAssertTrue(area.contains(box(rests[j], plan.words[j])), "\(text): \(j) at \(i) rests in the room")
                    // Still giving under a knock it may spread past the block, never off the screen.
                    XCTAssertTrue(room.screen.contains(box(soon[j], plan.words[j])), "\(text): \(j) at \(i) is cut")
                }
            }
            let end = poses(plan, stage(line, at: line.end + 0.3)), all = plan.words.indices.map { box(end[$0], plan.words[$0]) }
            let whole = all.reduce(all[0]) { $0.union($1) }
            XCTAssertTrue(area.contains(whole), text)
            XCTAssertGreaterThan(max(whole.height / area.height, whole.width / area.width), 0.85, "\(text) fills it")
            for a in all.indices { for b in all.indices where a < b { XCTAssertFalse(all[a].insetBy(dx: 1, dy: 1).intersects(all[b].insetBy(dx: 1, dy: 1)), "\(text): \(a) on \(b)") } }
        }
    }

    /// Under the load a row is wider by as much as it is flatter, by an
    /// eighth at most, and is itself again before it has been read.
    func testARowGivesUnderTheLoadAndSpringsBack() throws {
        let line = PosterStageTests.line(seven, beat: 0.5), plan = Heavy.plan(line, in: room), row = 1, first = plan.rows[row].words.lowerBound, start = line.words[first].start
        var flattest = 1.0, above = 1.0
        for frame in 0..<60 {
            let now = Heavy.moment(plan, before: nil, after: nil, on: stage(line, at: start + Double(frame) / 120)), pose = Heavy.pose(of: first, in: plan, now)
            if now.presses[row] < flattest { flattest = now.presses[row] }
            above = min(above, now.presses[0])
            XCTAssertEqual((1 + pose.swell) * now.presses[row], 1, accuracy: 1e-9)
            if frame >= 30 { XCTAssertEqual(now.presses[row], 1, accuracy: 0.012) }
        }
        XCTAssertLessThan(flattest, 0.93); XCTAssertGreaterThanOrEqual(flattest, 0.87)
        XCTAssertLessThan(above, 0.95, "the knock runs up"); XCTAssertGreaterThan(above, flattest)
        // The tower is off the row while that is driven in, and down on it by its onset.
        let hop = Heavy.moment(plan, before: nil, after: nil, on: stage(line, at: start - 0.08))
        XCTAssertGreaterThan(hop.floors[0], plan.rows[1].height + plan.rows[1].space)
    }

    /// Quick words come several to a row and the tower hardly leaves the floor.
    func testQuickLinesKnockRatherThanJump() {
        let text = "running down the hallway with the lights all out", quick = Heavy.plan(PosterStageTests.line(text, beat: 0.17), in: room), slow = Heavy.plan(PosterStageTests.line(text, beat: 0.45), in: room)
        XCTAssertLessThan(quick.rows.count, slow.rows.count)
        XCTAssertLessThan(quick.rows.map(\.hop).max()!, 0.02); XCTAssertGreaterThan(slow.rows.map(\.hop).max()!, 0.05)
        XCTAssertLessThan(quick.rows.map(\.give).max()!, slow.rows.map(\.give).max()!)
    }

    /// 120 frames a second through a line and into the next: nothing that
    /// is there jumps, and the two lines never lie on each other.
    func testNothingJumpsThroughALineAndAHandOver() {
        for (beat, wait) in [(0.36, 0.7), (0.36, 0.1), (0.17, 0.12)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1)
            let a = Heavy.plan(one, in: room), b = Heavy.plan(two, in: room), turn = max(two.start - Heavy.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06))
            var last: [Int: CGRect] = [:]
            for frame in 0..<Int((two.end + 0.5 - one.start) * 120) {
                let t = one.start + 0.1 + Double(frame) / 120
                let old = t < turn + Heavy.timing.span + 0.5 ? poses(a, stage(one, at: t, after: two, goes: turn), after: b) : [], new = t >= turn ? poses(b, stage(two, at: t, before: one, comes: turn), before: a) : []
                var seen: [Int: CGRect] = [:]
                for (offset, poses, plan) in [(0, old, a), (100, new, b)] {
                    for i in poses.indices where poses[i].opacity > 0.02 {
                        let now = box(poses[i], plan.words[i]); seen[offset + i] = now
                        guard let was = last[offset + i] else { continue }
                        // Being driven in or thrown it is quick; standing, a word only gives way.
                        let quick = t < plan.words[i].word.start + 0.02 || (offset == 0 && t > turn)
                        XCTAssertLessThan(max(abs(now.midX - was.midX), abs(now.midY - was.midY)), quick ? 250 : 46, "\(offset + i) at \(t)")
                        XCTAssertLessThan(abs(now.width - was.width) / was.width, 0.09, "\(offset + i) at \(t)")
                    }
                }
                // The tower is ahead of what knocked it off.
                if let floor = seen.filter({ $0.key < 100 }).map(\.value.maxY).max(), let top = seen.filter({ $0.key >= 100 }).map(\.value.minY).min(), t > turn { XCTAssertLessThan(floor, top + 14, "at \(t)") }
                last = seen
            }
            let there = box(poses(b, stage(two, at: two.start + 0.1, before: one, comes: turn), before: a)[0], b.words[0])
            XCTAssertTrue(room.screen.contains(there))
            XCTAssertTrue(poses(a, stage(one, at: two.start + 0.1, after: two, goes: turn), after: b).allSatisfy { $0.opacity < 0.02 || $0(PosterPoint(0, 0)).y < 0 }, "the old line is gone")
        }
    }

    func testALineTimedAsOneStandsWhole() {
        let words = "paper boats on a river made of glass".split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 1, end: 4) }
        let line = PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: false), plan = Heavy.plan(line, in: room)
        XCTAssertFalse(line.timed); XCTAssertEqual(plan.frames.count, 1)
        let early = poses(plan, stage(line, at: 1.3)), late = poses(plan, stage(line, at: 3.8))
        for i in plan.words.indices {
            XCTAssertEqual(early[i].opacity, 1); XCTAssertTrue(room.block.contains(box(late[i], plan.words[i])))
            XCTAssertEqual(box(early[i], plan.words[i]).midX, box(late[i], plan.words[i]).midX, accuracy: 6)
        }
    }

    /// Reduce Motion: only where things stand, from one word to the next.
    func testReduceMotionOnlySteps() {
        let line = PosterStageTests.line(seven), plan = Heavy.plan(line, in: room)
        for i in line.words.indices {
            let now = Heavy.moment(plan, before: nil, after: nil, on: stage(line, at: line.words[i].start + 0.01, still: true)), frame = plan.frames[i]
            XCTAssertEqual(now.frame.zoom, frame.zoom, accuracy: 0.01); XCTAssertEqual(now.frame.y, frame.y, accuracy: 1e-6)
            XCTAssertTrue(now.presses.allSatisfy { $0 == 1 }); XCTAssertEqual(now.lift, 0); XCTAssertEqual(now.lean, 0)
            XCTAssertEqual(plan.words.indices.filter { Heavy.pose(of: $0, in: plan, now).opacity == 1 }, Array(0...i))
        }
    }

    /// Right to left the first word stands on the right, and square
    /// characters stay near one size.
    func testOtherScripts() {
        let arabic = Heavy.plan(PosterStageTests.line("שלום לך עיר של אור"), in: room), row = arabic.rows[0].words
        if row.count > 1 { XCTAssertGreaterThan(arabic.words[row.lowerBound].x, arabic.words[row.lowerBound + 1].x) }
        let ems = Heavy.plan(PosterStageTests.line("ガラスの 川は どこへ 行く"), in: room).words.map(\.em)
        XCTAssertLessThanOrEqual(ems.max()! / ems.min()!, 1.51)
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

    private func ink(_ type: PosterType, _ pose: Heavy.Pose) -> CGRect {
        let box = type.box, corners = [box.minY, box.midY, box.maxY].flatMap { y in [box.minX, box.maxX].map { pose(PosterPoint($0, y)) } }
        let x = corners.map(\.x), y = corners.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    /// A reading is a course of the tower: under its word and no wider,
    /// clear of everything, large enough to sing from.
    func testAWordStandsOnItsReading() {
        for text in read {
            let line = sung(text), plan = Heavy.plan(line, in: room)
            XCTAssertEqual(plan.words.filter { $0.sound != nil }.count, line.words.filter { $0.reading != nil }.count, text)
            for i in line.words.indices {
                let now = Heavy.moment(plan, before: nil, after: nil, on: stage(line, at: line.words[i].start + 0.01, still: true))
                var all: [CGRect] = []
                for j in 0...i {
                    let word = box(Heavy.pose(of: j, in: plan, now), plan.words[j]); all.append(word)
                    guard let sound = plan.words[j].sound else { continue }
                    let said = ink(sound.type, Heavy.pose(of: j, in: plan, now, sound: true)); all.append(said)
                    XCTAssertGreaterThan(said.minY, word.maxY, "\(text) \(j)")
                    XCTAssertGreaterThan(said.minX, word.minX - 2, "\(text) \(j)"); XCTAssertLessThan(said.maxX, word.maxX + 2, "\(text) \(j)")
                    if j == i { XCTAssertGreaterThan(said.height, 0.026 * room.screen.height, "\(text) \(j)") }
                    XCTAssertTrue(room.screen.contains(said))
                }
                for a in all.indices { for b in all.indices where a < b { XCTAssertFalse(all[a].insetBy(dx: 1, dy: 1).intersects(all[b].insetBy(dx: 1, dy: 1)), "\(text): \(a) on \(b) at \(i)") } }
            }
        }
    }

    /// Who answers lies on the top of the tower, thin, from its one side to
    /// the other, and never on what the lead sings.
    func testTheVoicesBehindTheLeadLieOnTheTower() {
        for text in ["paper boats (oh oh) don't sink", "(ooh) paper boats", "every light (every single light that you left on for me) leads home", "夜空を=yozora-o 泳ぐ=oyogu (oh oh) 紙の=kami-no 舟=fune (hold on)"] {
            let line = sung(text), plan = Heavy.plan(line, in: room)
            XCTAssertEqual(plan.answers.map(\.words.count), line.answers.map(\.words.count), text)
            for answer in plan.answers {
                XCTAssertEqual(answer.words.map(\.x).min()!, 0, accuracy: 0.03); XCTAssertLessThan(answer.cap, plan.rows.map(\.height).max()!)
                for (i, word) in answer.words.enumerated() where word.word.start > line.start + 0.2 {
                    let now = Heavy.moment(plan, before: nil, after: nil, on: stage(line, at: word.word.start + 0.12)), pose = Heavy.pose(of: i, answer: answer, in: plan, now)
                    XCTAssertGreaterThan(pose.opacity, 0.9, "\(text): \(word.word.text)")
                    let own = ink(word.type, pose)
                    XCTAssertTrue(room.screen.contains(own), "\(text): \(word.word.text) at \(own)")
                    for j in plan.words.indices where Heavy.pose(of: j, in: plan, now).opacity > 0.05 { XCTAssertFalse(own.insetBy(dx: 1, dy: 1).intersects(box(Heavy.pose(of: j, in: plan, now), plan.words[j])), "\(text): \(word.word.text) on \(j)") }
                }
                let after = Heavy.moment(plan, before: nil, after: nil, on: stage(line, at: answer.leaves + answer.quits + 0.1))
                XCTAssertLessThan(answer.words.indices.map { Heavy.pose(of: $0, answer: answer, in: plan, after).opacity }.max()!, 0.02, "it is gone again")
            }
            // One has gone before the next is there.
            for (one, two) in zip(plan.answers, plan.answers.dropFirst()) { XCTAssertLessThan(one.leaves, two.line.start) }
        }
    }

    /// Every letter's middle in a break, those that are not there left out.
    private func letters(_ plan: Heavy.Plan, opens: Bool, _ rest: PosterRest) -> [Int: CGPoint] {
        let loose = Heavy.Loose(plan, opens: opens, on: rest)
        return Dictionary(uniqueKeysWithValues: plan.stones.indices.compactMap { k in
            let stone = plan.stones[k], word = plan.words[stone.word], type = stone.sound ? word.sound!.type : word.type, pose = loose.pose(of: k, in: plan)
            guard pose.opacity > 0.02 else { return nil }
            return (k, loose.seen(PosterPoint(type.letters[stone.letter].x, -type.cap / 2), of: k, pose, in: plan))
        })
    }

    func testABreakGoesOnFromTheTowerAndClearsTheStage() {
        let one = sung("paper boats on a river"), two = sung("hold the line until morning", from: 30), plan = Heavy.plan(one, in: room), next = Heavy.plan(two, in: room), takes = one.end + 0.6
        let stands = poses(plan, PosterStage(time: takes, line: one, exitStart: takes, room: room, reduceMotion: false, rests: true)), begins = letters(plan, opens: false, rest(takes, takes: takes, gives: takes + 10, before: one, after: two))
        XCTAssertEqual(begins.count, plan.stones.count)
        for (k, at) in begins {
            let stone = plan.stones[k], was = stands[stone.word](PosterPoint(plan.words[stone.word].type.letters[stone.letter].x, -plan.words[stone.word].type.cap / 2))
            XCTAssertEqual(at.x, was.x, accuracy: 1.5); XCTAssertEqual(at.y, was.y, accuracy: 1.5)
        }
        for (plan, opens, span) in [(plan, false, 10.0), (plan, false, 1.2), (plan, false, .infinity), (next, true, 10), (next, true, 1.2)] {
            var last: [Int: CGPoint] = [:]
            for frame in 0...Int(min(span, 14) * 60) - 1 {
                let now = letters(plan, opens: opens, rest(takes + Double(frame) / 60, takes: takes, gives: takes + span, before: opens ? nil : one, after: span.isFinite ? two : nil))
                // On the screen a letter is thrown and driven, never put somewhere else.
                for (k, at) in now { if let was = last[k], room.screen.contains(was), room.screen.contains(at) { XCTAssertLessThan(hypot(at.x - was.x, at.y - was.y), 250, "\(k) at \(frame), \(span)") } }
                last = now
            }
            if span.isFinite { XCTAssertTrue(last.values.allSatisfy { !room.screen.insetBy(dx: 40, dy: 0).contains($0) }, "the stage is clear, \(span)") } else { XCTAssertGreaterThan(last.count, plan.stones.count / 2) }
        }
        // Who still answers then does so as before, on the top of the tower.
        let late = sung("paper boats on a river (oh oh)"), tower = Heavy.plan(late, in: room), answer = tower.answers[0]
        for t in [answer.words[1].word.start - 0.2, answer.words[1].word.start + 0.2] {
            let loose = Heavy.Loose(tower, opens: false, on: rest(t, takes: t, gives: t + 10, before: late, after: two)), line = Heavy.moment(tower, before: nil, after: nil, on: PosterStage(time: t, line: late, exitStart: t, room: room, reduceMotion: false, rests: true))
            for i in answer.words.indices {
                let one = Heavy.pose(of: i, answer: answer, in: tower, loose.now), other = Heavy.pose(of: i, answer: answer, in: tower, line), from = one(PosterPoint(0, 0)), to = other(PosterPoint(0, 0))
                XCTAssertEqual(one.opacity, other.opacity, accuracy: 0.01); XCTAssertEqual(from.x, to.x, accuracy: 1.5); XCTAssertEqual(from.y, to.y, accuracy: 1.5)
            }
        }
        // Reduce Motion: it stands.
        XCTAssertEqual(letters(plan, opens: false, rest(takes + 3, takes: takes, gives: takes + 10, before: one, after: two, still: true)), letters(plan, opens: false, rest(takes + 5, takes: takes, gives: takes + 10, before: one, after: two, still: true)))
    }
}
