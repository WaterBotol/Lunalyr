import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Rise: the sung word stands up out of a page of type.
@MainActor
final class RiseLayoutTests: XCTestCase {
    private typealias Rise = RiseLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88)

    /// A song of these lines, each a moment after the one before.
    private func song(_ texts: [String], beat: Double = 0.4, gap: Double = 0.5, loud: Set<Int> = []) -> [PosterLine] {
        var at = 1.0
        return texts.enumerated().map { i, text in
            let line = PosterStageTests.line(text, from: at, beat: beat, seed: i, loud: loud.contains(i))
            at = line.end + gap
            return line
        }
    }

    private func whole(_ text: String) -> PosterLine {
        var line = PosterStageTests.line(text, beat: 0.4)
        for i in line.words.indices { line.words[i].start = 1; line.words[i].end = 4 }
        line.timed = false
        return line
    }

    private func turn(_ a: PosterLine, _ b: PosterLine) -> Double {
        Rise.timing.handover(.init(boundary: .init(lastOnset: a.words.last!.start, nextOnset: b.start), laterStart: b.start))
    }

    private func stage(_ i: Int, of lines: [PosterLine], at time: Double, still: Bool = false) -> PosterStage {
        let comes = i > 0 ? turn(lines[i - 1], lines[i]) : nil, goes = i + 1 < lines.count ? turn(lines[i], lines[i + 1]) : nil
        return PosterStage(time: time, line: lines[i], before: i > 0 ? lines[i - 1] : nil, after: i + 1 < lines.count ? lines[i + 1] : nil,
                           comes: comes, goes: goes, exitStart: goes.map { $0 + 1 } ?? lines[i].end + 0.6, room: room, reduceMotion: still)
    }

    private func lens(_ i: Int, _ plans: [Rise.Plan], _ stage: PosterStage) -> Rise.Lens {
        Rise.Lens(Rise.eye(plans[i], before: i > 0 ? plans[i - 1] : nil, after: i + 1 < plans.count ? plans[i + 1] : nil, on: stage))
    }

    private func corners(_ box: CGRect) -> [PosterPoint] {
        [PosterPoint(box.minX, box.minY), PosterPoint(box.maxX, box.minY), PosterPoint(box.maxX, box.maxY), PosterPoint(box.minX, box.maxY)]
    }

    func testTheSungWordStandsAndTheRestLie() {
        let lines = song(["paper boats on a river", "made of glass"]), plan = Rise.plan(lines[0], in: room)
        for (i, word) in lines[0].words.enumerated() {
            let soon = Rise.pose(of: i, in: plan, on: stage(0, of: lines, at: word.start + 0.1))
            XCTAssertEqual(soon.ink, 1); XCTAssertGreaterThan(soon.height, plan.words[i].full * (i == 0 ? 0.75 : 0.85))
            let now = stage(0, of: lines, at: word.start + 0.28)
            XCTAssertEqual(Rise.pose(of: i, in: plan, on: now).height, plan.words[i].full, accuracy: plan.words[i].full * 0.06)
            for j in lines[0].words.indices where j != i {
                let other = Rise.pose(of: j, in: plan, on: now)
                if j > i { XCTAssertEqual(other.height, 0); XCTAssertEqual(other.ink, 0) } else { XCTAssertLessThan(other.height, plan.words[j].rest + plan.words[j].full * 0.1); XCTAssertEqual(other.ink, 1) }
            }
            // Its top is nearer the eye, and so larger than its print was.
            let lens = lens(0, [plan, Rise.plan(lines[1], in: room)], now), box = plan.words[i].block.box
            XCTAssertGreaterThan(lens(PosterPoint(box.maxX, box.maxY), plan.words[i].full).x - lens(PosterPoint(box.minX, box.maxY), plan.words[i].full).x,
                                 1.04 * (lens(PosterPoint(box.maxX, box.maxY), 0).x - lens(PosterPoint(box.minX, box.maxY), 0).x))
        }
    }

    /// However close one line follows another, a word is whole on the screen
    /// a tenth of a second after it is sung, the first of a line too.
    func testAWordIsThereWhenItIsSung() {
        for (beat, gap) in [(0.17, 0.12), (0.17, 0.02), (0.3, 0.3), (0.5, 0.8)] {
            let lines = song(["running down the hallway", "never gonna catch me now", "oh no", "I was half awake"], beat: beat, gap: gap), plans = lines.map { Rise.plan($0, in: room) }
            for i in lines.indices { for (w, word) in lines[i].words.enumerated() {
                let now = stage(i, of: lines, at: word.start + 0.1), lens = lens(i, plans, now), pose = Rise.pose(of: w, in: plans[i], on: now)
                XCTAssertEqual(pose.ink, 1)
                for p in corners(plans[i].words[w].block.box) { for z in [0, pose.height] { XCTAssertTrue(room.screen.contains(lens(p, z)), "\(word.text) at \(beat), \(gap): \(lens(p, z))") } }
            } }
        }
    }

    /// A word has its full ink before it leaves the page, however quick the
    /// line: a block is never seen through.
    func testNothingSeeThroughStands() {
        for beat in [0.12, 0.17, 0.4] {
            let lines = song(["running down the hallway", "with the lights out"], beat: beat, gap: 0.12), plan = Rise.plan(lines[0], in: room)
            for step in 0..<400 {
                let now = stage(0, of: lines, at: 0.9 + Double(step) / 120)
                for i in plan.words.indices { let pose = Rise.pose(of: i, in: plan, on: now); XCTAssertTrue(pose.height < 1e-9 || pose.ink == 1) }
            }
        }
    }

    /// 120 frames a second, through three lines and the flights between
    /// them, as either line's own view has it: no jump and no knock.
    func testNothingJumps() {
        for (beat, gap, loud) in [(0.4, 0.6, []), (0.17, 0.12, []), (0.35, 0.4, [1])] as [(Double, Double, Set<Int>)] {
            let lines = song(["nothing falls the way we planned", "neon dreams burning slow", "oh no"], beat: beat, gap: gap, loud: loud), plans = lines.map { Rise.plan($0, in: room) }
            for i in lines.indices {
                let from = i > 0 ? turn(lines[i - 1], lines[i]) : lines[i].start - 0.04, to = i + 1 < lines.count ? turn(lines[i], lines[i + 1]) + 1 : lines[i].end + 1
                var last: [CGPoint] = [], step: [CGVector] = [], most = 0.0
                for frame in 0...Int((to - from) * 120) {
                    let now = stage(i, of: lines, at: from + Double(frame) / 120), lens = lens(i, plans, now)
                    let points = plans[i].words.indices.flatMap { w in corners(plans[i].words[w].block.box).map { lens($0, Rise.pose(of: w, in: plans[i], on: now).height) } }
                    // Only what can be seen: the page flies far off the screen.
                    if !last.isEmpty {
                        let moved = zip(points, last).map { CGVector(dx: $0.x - $1.x, dy: $0.y - $1.y) }
                        for (k, m) in moved.enumerated() where room.screen.insetBy(dx: -100, dy: -100).contains(points[k]) && !step.isEmpty { most = max(most, hypot(m.dx - step[k].dx, m.dy - step[k].dy)) }
                        step = moved
                    }
                    last = points
                }
                XCTAssertLessThan(most, beat < 0.2 ? 46 : 20, "line \(i) at \(beat)")
            }
        }
    }

    /// Both lines of a hand-over see one page fly off and the other come.
    func testBothLinesSeeTheSameFlight() {
        for (beat, gap) in [(0.4, 0.6), (0.2, 0.3)] {
            let lines = song(["nothing falls the way we planned", "neon dreams burning slow"], beat: beat, gap: gap, loud: [1]), plans = lines.map { Rise.plan($0, in: room) }
            let turn = turn(lines[0], lines[1]), apart = Rise.gap(plans[0], plans[1])
            for frame in 0...110 {
                let time = turn + Double(frame) / 100, old = lens(0, plans, stage(0, of: lines, at: time)), new = lens(1, plans, stage(1, of: lines, at: time))
                for p in corners(plans[1].words[0].block.box) {
                    let a = old(p + PosterPoint(0, apart), 0), b = new(p, 0)
                    XCTAssertEqual(a.x, b.x, accuracy: 0.5); XCTAssertEqual(a.y, b.y, accuracy: 0.5)
                }
            }
            // The page that is left is out of sight by the end.
            let now = stage(0, of: lines, at: turn + 1), lens = lens(0, plans, now)
            XCTAssertLessThan(corners(plans[0].words.last!.block.box).map { lens($0, 0).y }.max()!, 0)
        }
    }

    /// All of a line is in the room whichever word stands, and no top hides
    /// part of another's.
    func testEverythingReadStaysInTheRoom() {
        for text in ["go", "paper boats on a river made of", "somewhere under the ordinary noise of all these mornings I remember what you told me then", "a b c d e f g h i j k l m n o p", "夜空を 泳ぐ 紙の 舟"] {
            for loud in [false, true] {
                let line = PosterStageTests.line(text, beat: 0.5, loud: loud), plan = Rise.plan(line, in: room), rect = Rise.field(line, in: room)
                XCTAssertEqual(plan.eyes.count, line.words.count)
                XCTAssertTrue(room.wide.insetBy(dx: -0.01, dy: -0.01).contains(rect))
                for i in line.words.indices {
                    let lens = Rise.Lens(plan.eyes[i])
                    func top(_ j: Int) -> CGRect {
                        let word = plan.words[j], high = j == i ? word.held : j < i ? word.rest : 0, g = lens.height / (lens.height - high), b = word.block.box, f = lens.foot
                        return CGRect(x: f.x + (b.minX - f.x) * g, y: f.y + (b.minY - f.y) * g, width: b.width * g, height: b.height * g)
                    }
                    for j in line.words.indices {
                        for p in corners(plan.words[j].block.box) { for z in [0, j == i ? plan.words[j].held : j < i ? plan.words[j].rest : 0] { XCTAssertTrue(rect.insetBy(dx: -1.5, dy: -1.5).contains(lens(p, z)), "\(text) \(j) while \(i)") } }
                        if j != i { let over = top(i).insetBy(dx: 0.004, dy: 0.004).intersection(top(j)); XCTAssertTrue(over.isNull || over.width * over.height < 1e-6, "\(line.words[i].text) hides \(line.words[j].text)") }
                    }
                    XCTAssertGreaterThan(plan.words[i].full, plan.words[i].block.box.height * 0.1)
                }
                // Large: it reaches one pair of the room's sides.
                let lens = Rise.Lens(plan.eyes[0]), all = plan.words.flatMap { word in corners(word.block.box).map { lens($0, 0) } }
                let wide = all.map(\.x).max()! - all.map(\.x).min()!, high = all.map(\.y).max()! - all.map(\.y).min()!
                XCTAssertGreaterThan(max(wide / rect.width, high / rect.height), 0.55, text)
            }
        }
    }

    func testALineTimedAsOneStandsWhole() {
        let lines = [whole("paper boats on a river made of glass")], plan = Rise.plan(lines[0], in: room)
        XCTAssertEqual(plan.eyes.count, 1)
        let times = [1.3, 2, 3.5], stages = times.map { stage(0, of: lines, at: $0) }
        for i in plan.words.indices {
            let poses = stages.map { Rise.pose(of: i, in: plan, on: $0) }
            for pose in poses { XCTAssertEqual(pose.ink, 1); XCTAssertEqual(pose.height, plan.words[i].full, accuracy: plan.words[i].full * 0.03) }
        }
        let a = lens(0, [plan], stages[1])(.zero, 0), b = lens(0, [plan], stages[2])(.zero, 0)
        XCTAssertEqual(a.x, b.x, accuracy: 0.2); XCTAssertEqual(a.y, b.y, accuracy: 0.2)
    }

    /// Reduce Motion: a word is flat or up, and the eye steps.
    func testReduceMotionSteps() {
        let line = PosterStageTests.line("paper boats on glass", beat: 0.5), plan = Rise.plan(line, in: room)
        for i in line.words.indices {
            let now = stage(0, of: [line], at: line.words[i].start + 0.01, still: true)
            XCTAssertEqual(Rise.pose(of: i, in: plan, on: now).height, plan.words[i].held, accuracy: 1e-9)
            let eye = plan.eye(on: now); for k in 0..<8 { XCTAssertEqual(eye.at[k], plan.eyes[i].at[k], accuracy: 1e-9) }
        }
    }

    /// What is filled last at any point is what a ray from the eye meets
    /// first: a top, or the right wall, or nothing.
    func testTheBlocksAreSolid() {
        for (text, loud) in [("NMWKPO", true), ("RAVEN'S QUAY", false), ("夜空を 紙の", true), ("שלום", false)] {
            let line = PosterStageTests.line(text, beat: 0.5, loud: loud), plan = Rise.plan(line, in: room)
            for i in line.words.indices {
                let block = plan.words[i].block, high = plan.words[i].held, lens = Rise.Lens(plan.eyes[i]), foot = lens.foot
                XCTAssertFalse(block.walls.isEmpty)
                var under = Path()
                let batches = Rise.walls(block, high, lens, &under), top = Rise.outline(block, high, lens)
                XCTAssertLessThan(batches.count, 80, "few enough fills")
                func inside(_ q: PosterPoint) -> Bool {
                    var wind = 0
                    for ring in block.contours { for k in ring {
                        let a = block.points[k], b = block.points[k + 1 < ring.upperBound ? k + 1 : ring.lowerBound]
                        if (a.y <= q.y) != (b.y <= q.y), a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x) > q.x { wind += b.y > a.y ? 1 : -1 }
                    } }
                    return wind != 0
                }
                /// -1 the page, 99 a top, else the wall's shade.
                func met(_ q: CGPoint) -> Int {
                    let u = (q.x - lens.midX) / lens.focal, v = (q.y - lens.midY) / lens.focal
                    let y = v * lens.far / (lens.cosTilt + v * lens.sinTilt), x = u * (lens.far - y * lens.sinTilt)
                    let way = PosterPoint(lens.x + x * lens.cosTurn + y * lens.sinTurn, lens.y - x * lens.sinTurn + y * lens.cosTurn) - foot
                    let above = 1 - high / lens.height
                    if inside(foot + way * above) { return 99 }
                    var first = Double.infinity, hit = -1
                    for ring in block.contours { for k in ring {
                        let a = block.points[k], w = block.points[k + 1 < ring.upperBound ? k + 1 : ring.lowerBound] - a, turn = way.x * w.y - way.y * w.x, r = a - foot
                        guard abs(turn) > 1e-12 else { continue }
                        let far = (r.x * w.y - r.y * w.x) / turn, along = (r.x * way.y - r.y * way.x) / turn
                        if along >= 0, along <= 1, far >= above, far <= 1, far < first { first = far; let n = simd_normalize(w); hit = Int(Rise.shade(PosterPoint(n.y, -n.x))) }
                    } }
                    return hit
                }
                func painted(_ q: CGPoint) -> Int { top.contains(q) ? 99 : batches.last { $0.path.contains(q) }?.shade ?? -1 }
                var walls = 0, wrong = 0
                for a in 0..<34 { for b in 0..<22 { for z in [0, high] {
                    let q = lens(PosterPoint(block.box.minX + block.box.width * (Double(a) + 0.37) / 34, block.box.minY + block.box.height * (Double(b) + 0.41) / 22), z), ray = met(q)
                    if ray >= 0, ray < 99 { walls += 1 }
                    // An edge may be a hair off: walls reach under each other.
                    if painted(q) != ray, !(0..<16).contains(where: { let t = Double($0) * .pi / 4, r = $0 < 8 ? 0.6 : 1.3; return met(CGPoint(x: q.x + r * cos(t), y: q.y + r * sin(t))) == painted(q) }) { wrong += 1 }
                } } }
                XCTAssertGreaterThan(walls, 100, text); XCTAssertLessThanOrEqual(wrong, 3, "\(text): of 1,496 points")
            }
        }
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

    private func seen(_ box: CGRect, _ height: Double, _ lens: Rise.Lens) -> CGRect {
        let p = corners(box).map { lens($0, height) }, x = p.map(\.x), y = p.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    /// A reading is the step in front of its word: it comes up with it, less
    /// high, is as wide at most, and lies clear of every other word.
    func testAReadingIsTheStepInFrontOfItsWord() {
        for text in read {
            let line = sung(text), plan = Rise.plan(line, in: room)
            XCTAssertEqual(plan.sounds.map(\.over.lowerBound), line.words.filter { $0.reading != nil }.map(\.id), text)
            for (k, sound) in plan.sounds.enumerated() {
                let word = plan.words[sound.over.lowerBound]
                XCTAssertGreaterThan(sound.block.box.minY, word.block.box.maxY, text)
                for i in plan.words.indices { XCTAssertFalse(sound.block.box.intersects(plan.words[i].block.box), "\(text): \(k) on \(i)") }
                for j in plan.sounds.indices where j != k { XCTAssertFalse(sound.block.box.intersects(plan.sounds[j].block.box), "\(text): \(k) on \(j)") }
                let now = stage(0, of: [line], at: word.word.start + 0.3), own = Rise.pose(ofSound: k, in: plan, on: now), its = Rise.pose(of: word.word.id, in: plan, on: now), lens = lens(0, [plan], now)
                XCTAssertEqual(own.ink, 1); XCTAssertGreaterThan(own.height, 0); XCTAssertLessThan(own.height, its.height * 0.5)
                let face = seen(sound.block.box, own.height, lens)
                XCTAssertTrue(room.screen.contains(face), text); XCTAssertGreaterThan(face.height, 0.026 * room.screen.height, "\(text) \(k)")
                // No word that stands hides it.
                for (i, other) in plan.words.enumerated() where !sound.over.contains(i) { XCTAssertFalse(seen(other.block.box, Rise.pose(of: i, in: plan, on: now).height, lens).insetBy(dx: 2, dy: 2).intersects(face.insetBy(dx: 2, dy: 2)), "\(text): \(i) over \(k)") }
            }
        }
    }

    /// The voices behind the lead lie in the row where they are sung, smaller
    /// than the lead, and go down into the page as they are.
    func testTheVoicesBehindTheLeadGoDown() {
        for text in ["paper boats (oh oh) don't sink", "(ooh) paper boats", "every light (every single light that you left on for me) leads home", "夜空を=yozora-o 泳ぐ=oyogu (oh oh) 紙の=kami-no 舟=fune (hold on)"] {
            let line = sung(text), plan = Rise.plan(line, in: room), all = (plan.words + plan.sounds).map(\.block.box)
            XCTAssertEqual(plan.answers.map(\.words.count), line.answers.map(\.words.count), text)
            for (a, answer) in plan.answers.enumerated() { for (i, word) in answer.words.enumerated() {
                XCTAssertEqual(word.row, plan.words[max(0, line.answers[a].after)].row, text)
                XCTAssertLessThan(word.type.cap * word.size, 0.7 * plan.words[max(0, line.answers[a].after)].block.box.height, text)
                for box in all { XCTAssertFalse(word.block.box.intersects(box), "\(text): \(word.word.text)") }
                XCTAssertLessThan(Rise.pose(of: i, answer: answer, on: stage(0, of: [line], at: word.word.start - 0.2)).ink, 0.01)
                let now = Rise.pose(of: i, answer: answer, on: stage(0, of: [line], at: word.word.start + 0.2))
                XCTAssertEqual(now.ink, 1); XCTAssertGreaterThan(now.height, 0.8)
                XCTAssertTrue(room.screen.contains(seen(word.block.box, 0, lens(0, [plan], stage(0, of: [line], at: word.word.start + 0.2)))), text)
            } }
        }
    }

    func testABreakIsATownThatRisesFromThePageAndGoesDownAgain() {
        let one = sung("paper boats on a river (oh oh)"), two = sung("hold the line until morning", from: 30), plan = Rise.plan(one, in: room), next = Rise.plan(two, in: room), takes = one.end + 0.6
        // It begins as the line stands, seen from where that is seen.
        let last = PosterStage(time: takes, line: one, exitStart: takes, room: room, reduceMotion: false, rests: true), first = Rise.Town(plan, opens: false, on: rest(takes, takes: takes, gives: takes + 10, before: one, after: two))
        XCTAssertEqual(first.eye, Rise.eye(plan, before: nil, after: nil, on: last))
        for (k, stone) in plan.stones.enumerated() where stone.of < plan.words.count { XCTAssertEqual(first.heights[k], Rise.pose(of: stone.of, in: plan, on: last).height, accuracy: 1e-6); XCTAssertEqual(first.prints[k], 1) }

        // What is sung behind the lead into the break is lit when it is sung, there as before it.
        let answer = plan.answers[0], early = answer.words[1].word.start - 0.25, soon = rest(early, takes: early - 0.1, gives: early + 10, before: one, after: two), town = Rise.Town(plan, opens: false, on: soon)
        for i in answer.words.indices {
            let own = town.answered(i, answer, in: plan, on: soon, opens: false), line = Rise.pose(of: i, answer: answer, on: PosterStage(time: early, line: one, exitStart: .infinity, room: room, reduceMotion: false, rests: true))
            XCTAssertEqual(own.ink, line.ink, accuracy: 1e-6); XCTAssertEqual(own.height, line.height, accuracy: 1e-6)
        }
        XCTAssertLessThan(town.answered(1, answer, in: plan, on: soon, opens: false).ink, 0.01, "not sung yet")
        let late = rest(early + 0.45, takes: early - 0.1, gives: early + 10, before: one, after: two)
        XCTAssertEqual(Rise.Town(plan, opens: false, on: late).answered(1, answer, in: plan, on: late, opens: false).ink, 1)

        for (plan, opens, span) in [(plan, false, 10.0), (plan, false, 1.2), (plan, false, .infinity), (next, true, 10), (next, true, 1.2)] {
            var was: [(CGPoint, Double)] = [], most = 0.0
            for frame in 0...Int(min(span, 14) * 60) - 1 {
                let rest = rest(takes + Double(frame) / 60, takes: takes, gives: takes + span, before: opens ? nil : one, after: span.isFinite ? two : nil), town = Rise.Town(plan, opens: opens, on: rest), lens = Rise.Lens(town.eye)
                let now = plan.stones.indices.map { (lens(plan.stones[$0].letter.middle, town.heights[$0]), town.prints[$0]) }
                for (a, b) in zip(was, now) where a.1 > 0.05 && b.1 > 0.05 && room.screen.contains(a.0) { XCTAssertLessThan(hypot(b.0.x - a.0.x, b.0.y - a.0.y), 60, "\(frame) of \(span)") }
                for k in plan.stones.indices where town.prints[k] < 0.99 { XCTAssertEqual(town.heights[k], 0, "nothing see-through stands") }
                was = now; most = max(most, town.heights.max()!)
            }
            XCTAssertGreaterThan(most, span < 2 ? 0.01 : 0.12)
            if span.isFinite { XCTAssertTrue(was.allSatisfy { $0.1 < 0.05 || $0.0.y < 0 }, "the stage is clear, \(span)") } else { XCTAssertTrue(was.contains { room.screen.contains($0.0) }) }
        }
        let still = [3.0, 5].map { Rise.Town(plan, opens: false, on: rest(takes + $0, takes: takes, gives: takes + 10, before: one, after: two, still: true)) }
        XCTAssertEqual(still[0].eye, still[1].eye); XCTAssertEqual(still[0].heights, still[1].heights)
    }
}
