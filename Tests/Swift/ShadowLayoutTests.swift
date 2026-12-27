import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Shadow: the shadow at a word's feet is the next word, and gets up as it is sung.
@MainActor
final class ShadowLayoutTests: XCTestCase {
    private typealias Shadow = ShadowLayout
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

    private func whole(_ text: String, from start: Double = 1, seed: Int = 0) -> PosterLine {
        var line = PosterStageTests.line(text, beat: 0.4, seed: seed)
        for i in line.words.indices { line.words[i].start = start; line.words[i].end = start + 3 }
        line.timed = false
        return line
    }

    private func turn(_ a: PosterLine, _ b: PosterLine) -> Double {
        Shadow.timing.handover(.init(boundary: .init(lastOnset: a.words.last!.start, nextOnset: b.start), laterStart: b.start))
    }

    private func scene(_ i: Int, _ lines: [PosterLine], _ plans: [Shadow.Plan], at time: Double, still: Bool = false) -> Shadow.Scene {
        let comes = !still && i > 0 ? turn(lines[i - 1], lines[i]) : nil, goes = !still && i + 1 < lines.count ? turn(lines[i], lines[i + 1]) : nil
        let stage = PosterStage(time: time, line: lines[i], before: nil, after: nil, comes: comes, goes: goes,
                                exitStart: goes.map { $0 + Shadow.timing.span } ?? lines[i].end + 0.6, room: room, reduceMotion: still)
        return Shadow.Scene(plans[i], before: comes == nil ? nil : plans[i - 1], after: goes == nil ? nil : plans[i + 1], on: stage)
    }

    private func corners(_ stand: Shadow.Plan.Stand) -> [PosterPoint] {
        [PosterPoint(-stand.wide / 2, 0), PosterPoint(stand.wide / 2, 0), PosterPoint(-stand.wide / 2, stand.high), PosterPoint(stand.wide / 2, stand.high)]
    }
    private func box(_ points: [PosterPoint]) -> CGRect {
        let x = points.map(\.x), y = points.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    private let texts = ["neon dreams burning slow", "take me where the night trains go", "oh no", "hold on the signal is coming through"]
    private let paces: [(beat: Double, gap: Double)] = [(0.12, 0.1), (0.17, 0.12), (0.17, 0.02), (0.3, 0.3), (0.35, 0.65), (0.5, 0.8), (0.9, 2)]

    /// However quick the line: a tenth of a second after it is sung a word
    /// stands in the light, in the room, nearly as tall as it gets.
    func testTheSungWordStandsInTheLight() {
        for (beat, gap) in paces {
            let lines = song(texts, beat: beat, gap: gap), plans = lines.map { Shadow.plan($0, in: room) }
            for i in lines.indices { for (w, word) in lines[i].words.enumerated() {
                let now = scene(i, lines, plans, at: word.start + 0.1), k = plans[i].stands.lastIndex { $0.words.contains { $0.word.id == w } }!
                guard let pose = now.pose(k) else { XCTFail("\(word.text) at \(beat) is not there"); continue }
                let seen = box(corners(plans[i].stands[k]).map(pose.place))
                XCTAssertEqual(pose.opacity, 1, accuracy: 0.01); XCTAssertGreaterThan(pose.lit, 0.85, "\(word.text) at \(beat), \(gap)")
                XCTAssertGreaterThan(seen.height, 0.80 * plans[i].stands[k].high, "\(word.text) at \(beat), \(gap)")
                XCTAssertTrue(room.screen.contains(seen))
            } }
        }
    }

    /// What stands and the shadow at its feet are a right angle all the way.
    func testAChangeIsOneTurn() {
        let lines = song(texts, beat: 0.5, gap: 0.8), plans = lines.map { Shadow.plan($0, in: room) }
        var turned = 0
        for i in lines.indices { for step in 0..<600 {
            let now = scene(i, lines, plans, at: lines[i].start - 0.04 + Double(step) / 120), poses = now.turns.indices.map { now.pose($0) }
            for (old, new) in zip(poses, poses.dropFirst()) {
                guard let old, let new, new.angle > 0, old.angle > .pi / 2 else { continue }
                XCTAssertEqual(old.angle - new.angle, .pi / 2, accuracy: 1e-6); turned += 1
            }
        } }
        XCTAssertGreaterThan(turned, 100)
    }

    /// 120 frames a second through whole lines and the changes between them,
    /// as each line's own view has it: no jump, and nothing comes or goes
    /// but from the ground line or unseen.
    func testNothingJumps() {
        for (beat, gap) in paces {
            let lines = song(texts, beat: beat, gap: gap, loud: [1]), plans = lines.map { Shadow.plan($0, in: room) }
            for i in lines.indices {
                let from = i > 0 ? turn(lines[i - 1], lines[i]) : lines[i].start - 0.04, to = i + 1 < lines.count ? turn(lines[i], lines[i + 1]) + Shadow.timing.span : lines[i].end + 1
                var last: [(points: [PosterPoint], pose: Shadow.Pose)?] = [], ground: Double?
                for frame in 0...Int((to - from) * 120) {
                    let now = scene(i, lines, plans, at: from + Double(frame) / 120)
                    if let ground { XCTAssertLessThan(abs(now.ground - ground), 16, "ground, \(beat)") }
                    ground = now.ground
                    let poses = now.turns.indices.map { k in now.pose(k).map { (points: corners(now.stand(k)).map($0.place), pose: $0) } }
                    for k in poses.indices where last.indices.contains(k) {
                        switch (last[k], poses[k]) {
                        case let (a?, b?):
                            for (p, q) in zip(a.points, b.points) { XCTAssertLessThan(simd_length(p - q), beat < 0.3 ? 75 : 48, "line \(i) stand \(k) at \(beat), \(gap)") }
                            XCTAssertLessThan(abs(a.pose.lit - b.pose.lit), 0.25); XCTAssertLessThan(abs(a.pose.opacity - b.pose.opacity), 0.25)
                        case let (nil, b?): XCTAssertTrue(b.pose.opacity < 0.2 || (b.pose.angle < 0.05 && b.pose.long < 0.15), "line \(i) stand \(k) comes at once at \(beat), \(gap)")
                        case let (a?, nil): XCTAssertLessThan(a.pose.opacity, 0.2)
                        default: break
                        }
                    }
                    last = poses
                }
            }
        }
    }

    /// Both lines of a hand-over have the same ground, the same turn, and
    /// what goes down in one meets what gets up in the other.
    func testBothLinesSeeTheSameTurn() {
        for (beat, gap) in paces {
            let lines = song(texts, beat: beat, gap: gap), plans = lines.map { Shadow.plan($0, in: room) }
            for i in lines.indices.dropLast() {
                for frame in 0...120 {
                    let time = turn(lines[i], lines[i + 1]) + Double(frame) / 120
                    let old = scene(i, lines, plans, at: time), new = scene(i + 1, lines, plans, at: time)
                    XCTAssertEqual(old.out, new.turns[0])
                    // From when the next line shows until it moves on itself.
                    if new.pose(0) != nil, new.turns.count < 2 || time < new.turns[1].start, new.out.map({ time < $0.start }) ?? true { XCTAssertEqual(old.ground, new.ground, accuracy: 0.01, "\(beat), \(gap)") }
                    if new.turns[0].from == 0, let a = old.pose(old.turns.count - 1), let b = new.pose(0), b.angle > 0, old.turns.last!.end < time { XCTAssertEqual(a.angle - b.angle, .pi / 2, accuracy: 1e-6) }
                }
            }
        }
    }

    /// All that is read is in the room at rest, standing and lying, and no
    /// word is on another.
    func testEverythingReadStaysInTheRoom() {
        let small = PosterRoom(stage: CGSize(width: 520, height: 300), unit: 30)
        for text in ["go", "incomprehensibilities", "paper boats on a river made of", "a b c d e f g h i j k l m n o p", "somewhere under the ordinary noise of all these mornings I remember what you told me then", "夜空を 泳ぐ 紙の 舟", "夜空を泳ぐ紙の舟はどこへ行く"] {
            for (room, loud) in [(room, false), (room, true), (small, false), (small, true)] { for beat in [0.17, 0.5] {
                let line = PosterStageTests.line(text, beat: beat, loud: loud), plan = Shadow.plan(line, in: room), stage = CGRect(origin: .zero, size: room.stage)
                XCTAssertEqual(plan.stands.flatMap { $0.words.map(\.word.id) }, Array(line.words.indices))
                let stands = plan.stands + (plan.whole.map { [$0] } ?? [])
                for (k, stand) in stands.enumerated() {
                    let last = k + 1 == stands.count, ground = Shadow.Scene.ground(plan, min(k, plan.stands.count), closes: plan.whole != nil, next: nil, alone: false)
                    var up = Shadow.Pose(angle: .pi / 2, long: 1, lean: 0, eye: plan.eye); up.ground = ground
                    XCTAssertTrue(stage.insetBy(dx: -room.reach.width, dy: -0.5).contains(box(corners(stand).map(up.place))), "\(text) \(k) stands")
                    guard !last else { continue }
                    let next = stands[k + 1]
                    var down = Shadow.Pose(angle: 0, long: next.long, lean: next.lean, eye: plan.eye); down.ground = ground
                    XCTAssertTrue(stage.insetBy(dx: -room.reach.width * 0.99, dy: -0.5).contains(box(corners(next).map(down.place))), "\(text) \(k + 1) lies")
                }
                for stand in stands {
                    let boxes = stand.words.map { word in let b = word.type.box; return CGRect(x: word.at.x + b.minX * word.size, y: -word.at.y + b.minY * word.size, width: b.width * word.size, height: b.height * word.size) }
                    for a in boxes.indices { for b in boxes.indices where b > a { XCTAssertFalse(boxes[a].insetBy(dx: 0.5, dy: 0.5).intersects(boxes[b].insetBy(dx: 0.5, dy: 0.5)), "\(text): \(a) on \(b)") } }
                }
            } }
        }
    }

    /// A word has the stage to itself where there is time for it; quick ones share it.
    func testQuickWordsStandTogether() {
        let slow = PosterStageTests.line("paper boats on a river", beat: 0.5), quick = PosterStageTests.line("running down the hallway with the lights all out", beat: 0.17)
        XCTAssertEqual(Shadow.groups(slow).map(\.count), [1, 1, 1, 1, 1])
        XCTAssertEqual(Shadow.groups(PosterStageTests.line("paper boats on a river", beat: 0.34)).map(\.count), [1, 1, 1, 1, 1])
        let groups = Shadow.groups(quick)
        XCTAssertLessThan(groups.count, 5); XCTAssertLessThan(groups.map(\.count).max()!, 5)
        for (a, b) in zip(groups, groups.dropFirst()) { XCTAssertEqual(a.upperBound, b.lowerBound); XCTAssertGreaterThan(quick.words[b.lowerBound].start - quick.words[a.lowerBound].start, 0.33) }
    }

    /// A line timed as one stands complete until the next gets up.
    func testALineTimedAsOneStandsWhole() {
        let lines = [whole("paper boats on a river made of glass"), whole("nothing falls the way we planned", from: 4.2, seed: 1)], plans = lines.map { Shadow.plan($0, in: room) }
        XCTAssertEqual(plans.map(\.stands.count), [1, 1]); XCTAssertNil(plans[0].whole)
        let next = scene(0, lines, plans, at: 1).out!
        for time in stride(from: 1.1, to: next.start, by: 0.05) {
            let pose = scene(0, lines, plans, at: time).pose(0)
            XCTAssertEqual(pose?.angle ?? 0, .pi / 2, accuracy: 0.35); XCTAssertEqual(pose?.lit, 1)
        }
        // And the next one lies at its feet before it does.
        XCTAssertGreaterThan(scene(1, lines, plans, at: next.start).pose(0)!.long, plans[1].stands[0].long * 0.6)
    }

    /// Reduce Motion: each stand is up or lying, never between.
    func testReduceMotionSteps() {
        let lines = song(texts, beat: 0.4), plans = lines.map { Shadow.plan($0, in: room) }
        for i in lines.indices { for word in lines[i].words {
            let now = scene(i, lines, plans, at: word.start + 0.01, still: true), angles = now.turns.indices.compactMap { now.pose($0)?.angle }
            XCTAssertEqual(angles.filter { $0 > 0 }.count, 1)
            for angle in angles { XCTAssertTrue(angle == 0 || abs(angle - .pi / 2) < 1e-9) }
        } }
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

    /// A word's reading lies on the ground at its feet: below it, large enough, in the picture, and none on another.
    func testReadingsLieAtTheirWordsFeet() {
        for text in readings { for beat in [0.2, 0.55] { for room in [room, smallest] {
            let line = said(text, beat: beat), plan = Shadow.plan(line, in: room)
            for (k, stand) in (plan.stands + (plan.whole.map { [$0] } ?? [])).enumerated() {
                XCTAssertEqual(Set(stand.casts.map(\.word.id)), Set(stand.words.filter { $0.word.reading != nil }.map(\.word.id)), text)
                let lying = Shadow.Pose(angle: 0, long: 1, lean: stand.lean * 0.5, eye: plan.eye), ground = Shadow.Scene.ground(plan, k, closes: plan.whole != nil, next: nil, alone: false)
                let boxes = stand.casts.map { cast in box([(cast.type.box.minX, -cast.type.cap), (cast.type.box.maxX, -cast.type.cap), (cast.type.box.minX, 0), (cast.type.box.maxX, 0)].map { lying(cast(PosterPoint($0.0, $0.1))) }) }
                for (cast, seen) in zip(stand.casts, boxes) {
                    XCTAssertGreaterThan(seen.minY, 0, "\(cast.word.text) is on its reading")
                    if k < plan.stands.count { XCTAssertGreaterThan(seen.height, 0.026 * room.picture.height, "\(cast.word.text) at \(beat)") }
                    XCTAssertTrue(room.screen.contains(seen.offsetBy(dx: 0, dy: ground)), "\(cast.word.text) at \(beat) \(seen) \(ground)")
                }
                // (On the ground, before they lean.)
                let flat = stand.casts.map { cast in CGRect(x: cast.x - cast.type.box.width * cast.size / 2, y: cast.from, width: cast.type.box.width * cast.size, height: cast.to - cast.from) }
                for a in flat.indices { for b in flat.indices where b > a { XCTAssertFalse(flat[a].insetBy(dx: 1, dy: 1).intersects(flat[b].insetBy(dx: 1, dy: 1)), "\(text) \(a) on \(b)") } }
            }
        } } }
        XCTAssertTrue(Shadow.plan(PosterStageTests.line("paper boats"), in: room).stands.allSatisfy(\.casts.isEmpty))
    }

    /// It is there to be read a moment after its word is sung, and gone before it has gone down.
    func testAReadingIsThereWhileItsWordStands() {
        let line = said(readings[0]), plan = Shadow.plan(line, in: room)
        for (k, stand) in plan.stands.enumerated() {
            let now = scene(0, [line], [plan], at: stand.onset + 0.14)
            XCTAssertGreaterThan(now.pose(k).map(Shadow.shines) ?? 0, 0.8)
        }
        var pose = Shadow.Pose(angle: 0, long: 1, lean: 0, eye: plan.eye)
        XCTAssertEqual(Shadow.shines(pose), 0); pose.angle = .pi / 2; XCTAssertEqual(Shadow.shines(pose), 1); pose.angle = .pi * 0.72; XCTAssertEqual(Shadow.shines(pose), 0)
    }

    /// A voice behind the lead is behind it: small, over the lead's head at every moment, each word up and lit as it is sung.
    func testAnswersStandBehindTheLead() throws {
        for (text, answers) in [("paper boats don't sink", [(1, "oh oh")]), ("hold the line until the morning", [(2, "hold it"), (5, "ooh ooh")]), ("no", [(0, "they never never sink at all")]), (readings[0], [(1, "every morning")])] {
            for seed in 0...1 {
                let line = said(text, seed: seed, answers: answers), plan = Shadow.plan(line, in: room)
                XCTAssertEqual(plan.voices.count, answers.count)
                for voice in plan.voices {
                    XCTAssertGreaterThan(voice.ground - voice.tall, room.screen.minY + room.reach.height * 0.5, "\(text) clear of the menu bar")
                    for (k, stand) in voice.stands.enumerated() {
                        let word = stand.words[0], up = try XCTUnwrap(Shadow.pose(k, of: voice, at: word.word.start + 0.14))
                        XCTAssertGreaterThan(up.lit, 0.9); XCTAssertGreaterThan(word.type.cap * word.size, 0.026 * room.picture.height, "\(text): \(word.word.text)")
                        XCTAssertLessThan(word.type.cap * word.size, 0.09 * room.picture.height)
                        XCTAssertNil(Shadow.pose(k, of: voice, at: voice.comes)); XCTAssertNil(Shadow.pose(k, of: voice, at: voice.goes + 1.5))
                        XCTAssertTrue((room.screen.minX...room.screen.maxX).contains(word.at.x + plan.eye.x) && (room.screen.minX...room.screen.maxX).contains(word.at.x + stand.wide + plan.eye.x))
                    }
                    for t in stride(from: voice.comes, to: min(voice.goes, line.end + 0.5), by: 0.02) {
                        let now = scene(0, [line], [plan], at: t)
                        for k in now.turns.indices { if let pose = now.pose(k), pose.angle > 0.2, pose.opacity > 0.1 { XCTAssertGreaterThan(box(corners(now.stand(k)).map(pose.place)).minY, voice.ground - 1, "\(text) \(k) at \(t)") } }
                    }
                }
            }
        }
        XCTAssertEqual(Shadow.plan(PosterStageTests.line("paper boats"), in: room).drop, 0)
    }

    /// The end of a break: the old shadows are in before the next word's runs out, and that lies there before anything turns.
    func testABreakClosesInOrder() {
        for span in [1.1, 2, 10, 60] {
            let start = Shadow.Close(left: span, span: span), end = Shadow.Close(left: 0, span: span)
            XCTAssertEqual(start, Shadow.Close(left: .infinity, span: .infinity)); XCTAssertEqual([end.draws, end.throwing, end.turns], [1, 1, 1])
            var last = start
            for frame in 0...Int(span * 120) {
                let now = Shadow.Close(left: span - Double(frame) / 120, span: span)
                for (a, b) in [(last.draws, now.draws), (last.throwing, now.throwing), (last.turns, now.turns)] { XCTAssertGreaterThanOrEqual(b, a); XCTAssertLessThan(b - a, 0.09) }
                if now.turns > 0 { XCTAssertGreaterThan(now.throwing, 0.95) }
                last = now
            }
        }
    }

    /// The lights go round without a jump, and the letters stand again well before the end.
    func testTheLightsGoRound() {
        for span in [1.1, 10, 60, .infinity] {
            var last = Shadow.lamps(since: 0, left: span, from: 0.4), turned = 0.0, changed = false
            XCTAssertEqual(last.count, 1); XCTAssertEqual(last[0].strong, 1, accuracy: 1e-9)
            for frame in 0...Int(min(span, 90) * 60) {
                let since = Double(frame) / 60, left = span - since, now = Shadow.lamps(since: since, left: left, from: 0.4)
                for (a, b) in zip(last, now) { XCTAssertLessThan(abs(a.lean - b.lean), 0.02); XCTAssertLessThan(abs(a.long - b.long), 0.02); XCTAssertLessThan(abs(a.strong - b.strong), 0.03) }
                let turn = Shadow.changes(0.5, since: since, left: left)
                XCTAssertTrue(abs(turn - turned) < 0.03 || turned > 0.97 && turn == 0); if left < 2.7 { XCTAssertTrue(turn == 0 || turn == 1) }
                changed = changed || turn > 0.4 && turn < 0.6; last = now; turned = turn
            }
            XCTAssertEqual(changed, span > 9)
        }
    }

    /// A beat pushes what moves in a break; it does not throw it about.
    func testTheMusicHasWeight() {
        var weight = Shadow.Weight(), last = 0.0, most = 0.0
        let quiet = [Double](repeating: 0, count: 16), loud = [Double](repeating: 1, count: 16)
        for frame in 0...240 {
            let t = 10 + Double(frame) / 60
            weight.follow(rest(t, before: nil, after: nil, bands: (10..<16).contains(frame % 60) ? loud : quiet), hz: 2.4)
            weight.follow(rest(t, before: nil, after: nil, bands: loud), hz: 2.4)
            let now = weight.voice(0.5)
            XCTAssertLessThan(abs(now - last), 0.35); XCTAssertTrue((-0.001...1.001).contains(now)); most = max(most, now); last = now
        }
        XCTAssertGreaterThan(most, 0.12, "and it is felt")
        // After a jump in the song it starts anew.
        weight.follow(rest(17, before: nil, after: nil, bands: loud), hz: 1); XCTAssertEqual(weight.voice(0.3), 1, accuracy: 0.001)
    }
}
