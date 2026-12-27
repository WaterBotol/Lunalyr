import SwiftUI
import XCTest
@testable import VersoCustom

/// Strobe: words swing in on arcs, leave themselves behind at even angles,
/// and are caught up with as they land.
@MainActor
final class StrobeLayoutTests: XCTestCase {
    private typealias Strobe = StrobeLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let short = "home", seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func show(_ line: PosterLine, after: PosterLine? = nil, comes: Double? = nil, goes: Double? = nil, still: Bool = false) -> Strobe.Show {
        Strobe.Show(Strobe.plan(line, in: room), after: after.map { Strobe.plan($0, in: room) }, comes: comes, goes: goes, exit: goes.map { $0 + Strobe.timing.span } ?? line.end + WallpaperMotion.holdAfterSung, still: still)
    }
    private func turn(_ one: PosterLine, _ two: PosterLine) -> Double { max(two.start - Strobe.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06)) }
    /// Every word on the stage at `t`: the stop it stands in, itself, its box and how it is seen.
    private func words(_ show: Strobe.Show, at t: Double) -> [(act: Int, id: Int, box: CGRect, pose: Strobe.Pose)] {
        show.acts.enumerated().flatMap { a, act in act.stop.comes.indices.flatMap { p -> [(act: Int, id: Int, box: CGRect, pose: Strobe.Pose)] in
            guard let pose = show.pose(of: p, in: act, at: t) else { return [] }
            return act.stop.spots[act.stop.comes[p].spots].map { (a, $0.word.id, $0.box.applying(pose.place), pose) }
        } }
    }
    private func copies(_ show: Strobe.Show, at t: Double) -> [[Strobe.Pose]] {
        show.acts.flatMap { act in (show.shows(act, at: t) ? [show.left(goingOut: act, at: t)] : []) + act.stop.comes.indices.map { show.shows(act, at: t) ? show.left(by: $0, in: act, at: t) : [] } }
    }

    /// A tenth of a second on, the sung word is home: whole, in its full
    /// colour, still, inside the room and clear of the others that stand.
    func testTheSungWordStandsWholeWithinATenthOfASecond() {
        for (text, beat, loud) in [(short, 0.4, false), (seven, 0.4, false), (seven, 0.33, true), (long, 0.28, false), (long, 0.17, false), (seven, 0.1, false), ("夜空を 泳ぐ 紙の 舟", 0.5, false), ("incomprehensibilities I", 0.6, false)] {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), show = show(line), area = (loud ? room.wide : room.wide.insetBy(dx: (room.wide.width - room.block.width) / 4, dy: 0)).insetBy(dx: -1, dy: -1)
            for word in line.words {
                let now = words(show, at: word.start + min(0.1, beat * 0.55)).filter { $0.pose.past < 0.5 }
                guard let sung = now.first(where: { $0.id == word.id }) else { XCTFail("\(text): \(word.id) is not there"); continue }
                let spot = show.acts[sung.act].stop.spots.first { $0.word.id == word.id }!
                XCTAssertEqual(sung.pose.opacity, 1); XCTAssertEqual(sung.pose.past, 0, accuracy: 0.01)
                // At ten words a second it has only half that time, and is as good as there.
                if beat > 0.15 { XCTAssertEqual(sung.pose.place, .identity, "\(text) \(word.id) stands") } else { XCTAssertLessThan(hypot(sung.box.midX - spot.box.midX, sung.box.midY - spot.box.midY), 14) }
                let stands = now.filter { $0.act == sung.act && $0.pose.place == .identity }
                for a in stands { XCTAssertTrue(area.contains(a.box), "\(text): \(a.id) is in the room") }
                for a in stands { for b in stands where a.id < b.id { XCTAssertFalse(a.box.insetBy(dx: 1, dy: 1).intersects(b.box.insetBy(dx: 1, dy: 1)), "\(text): \(a.id) on \(b.id)") } }
            }
            for act in show.acts {
                let box = act.stop.goes.box
                XCTAssertGreaterThan(max(box.width / area.width, box.height / area.height), 0.9, "\(text) fills the room")
            }
        }
    }

    /// The copies stand at even angles whatever the frames, darker the
    /// older, never more than a few; they are home before the next word.
    func testCopiesAreFewEvenAndGoneInTime() {
        for (text, beat) in [(seven, 0.4), (seven, 0.33), (long, 0.17), (long, 0.28), (long, 0.4)] {
            let line = PosterStageTests.line(text, beat: beat), show = show(line)
            for t in stride(from: line.start - 0.05, to: line.end + 1, by: 1.0 / 120) {
                let fans = copies(show, at: t)
                XCTAssertLessThanOrEqual(fans.reduce(0) { $0 + $1.count }, 17, "\(text) at \(t)")
                for fan in fans { for (a, b) in zip(fan, fan.dropFirst()) { XCTAssertGreaterThan(a.age, b.age, "the older lies below") } }
            }
            // All but the whole line, whose rows have the time they need.
            for act in show.acts.dropLast(line.words.count == show.acts.last!.stop.spots.count ? 1 : 0) { for (p, piece) in act.stop.comes.enumerated() {
                let comes = act.comes[p], next = act.stop.spots[piece.spots.upperBound - 1].word.id + 1
                if next < line.words.count { XCTAssertLessThanOrEqual(comes.gathered, line.words[next].start + 1e-9, "\(text) at \(beat): \(next - 1)") }
                // Just before they are gathered they are where they were left, an even turn apart.
                let left = show.left(by: p, in: act, at: comes.gathers), turns = left.map { atan2($0.place.b, $0.place.a) }
                for (a, b) in zip(turns, turns.dropFirst()) { XCTAssertEqual(abs(a - b), piece.step, accuracy: 1e-6) }
                if comes.angle > piece.step * 2 { XCTAssertGreaterThan(left.count, 0) }
            } }
        }
        let light = SIMD3(1.0, 0.8, 0.5)
        for age in [0.0, 0.5, 1] { for c in 0..<3 {
            XCTAssertLessThan(Strobe.shade(light, age, dark: 0)[c], light[c] * 0.7); XCTAssertGreaterThan(Strobe.shade(light * 0.1, age, dark: 1)[c], 0.4)
            if age > 0 { XCTAssertLessThan(Strobe.shade(light, age, dark: 0)[c], Strobe.shade(light, age - 0.5, dark: 0)[c]) }
        } }
    }

    /// The stage never turns over more than about three times a second, and
    /// quick words come on shorter arcs with fewer copies.
    func testQuickWordsStandTogether() {
        for beat in [0.08, 0.12, 0.17, 0.2, 0.25, 0.28, 0.31] {
            let line = PosterStageTests.line(long, beat: beat), stops = Strobe.stops(line)
            XCTAssertEqual(stops.flatMap { Array($0) }, Array(line.words.indices))
            for (a, b) in zip(stops, stops.dropFirst()) { XCTAssertGreaterThanOrEqual(line.words[b.lowerBound].start - line.words[a.lowerBound].start, 0.32 - 1e-9, "at \(beat)") }
        }
        XCTAssertTrue(Strobe.stops(PosterStageTests.line(long, beat: 0.35)).allSatisfy { $0.count == 1 })
        XCTAssertTrue(Strobe.stops(PosterStageTests.line(long, beat: 0.33)).dropLast().allSatisfy { $0.count == 2 }, "three a second is too many")
        XCTAssertEqual(Strobe.stops(PosterStageTests.line(long, beat: 0.17))[0].count, 4)
        let quick = show(PosterStageTests.line(seven, beat: 0.17)), slow = show(PosterStageTests.line(seven, beat: 0.5)), out = room.screen.width / 2
        func far(_ show: Strobe.Show, _ act: Int, _ p: Int) -> Double { let c = show.acts[act].stop.comes[p]; return abs(c.box.applying(c.arc.place(-show.acts[act].comes[p].angle, about: c.centre)).midX - c.box.midX) }
        XCTAssertLessThan(far(quick, 0, 1), out * 0.4); XCTAssertGreaterThan(far(slow, 1, 0), out)
        XCTAssertLessThan(quick.acts[0].stop.comes[1].copies, slow.acts[1].stop.comes[0].copies)
    }

    /// 120 frames a second through a line and into the next, seen from
    /// both: nothing that is there jumps, and both turn at one moment.
    func testNothingJumpsThroughALineAndAHandOver() {
        for (beat, wait) in [(0.36, 1.4), (0.36, 0.1), (0.17, 0.12), (0.33, 0.7)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1), turn = turn(one, two)
            let a = show(one, after: two, goes: turn), b = show(two, comes: turn)
            XCTAssertEqual(a.acts.last!.goes!.start, b.acts[0].comes[0].start, accuracy: 1e-9); XCTAssertGreaterThanOrEqual(b.acts[0].comes[0].start, turn - 1e-9)
            var last: [Int: (CGRect, Strobe.Pose)] = [:]
            // What is not faded out by the place it is in.
            let picture = CGRect(x: room.screen.minX, y: Strobe.band(room)[0].y, width: room.screen.width, height: Strobe.band(room)[9].y - Strobe.band(room)[0].y)
            for frame in 0..<Int((two.end + 0.5 - one.start) * 120) {
                let t = one.start + 0.1 + Double(frame) / 120
                var seen: [Int: (CGRect, Strobe.Pose)] = [:]
                for (offset, show) in [(0, a), (1000, b)] {
                    for word in words(show, at: t) where word.pose.opacity > 0.02 {
                        let key = offset + word.act * 100 + word.id
                        seen[key] = (word.box, word.pose)
                        guard frame > 0, picture.intersects(word.box) else { continue }
                        guard let was = last[key] else {
                            XCTAssertLessThan(word.pose.opacity, 0.7, "\(key) is suddenly there at \(t)")
                            continue
                        }
                        XCTAssertLessThan(max(abs(word.box.midX - was.0.midX), abs(word.box.midY - was.0.midY)), 190, "\(key) at \(t)")
                        XCTAssertLessThan(abs(atan2(word.pose.place.b, word.pose.place.a) - atan2(was.1.place.b, was.1.place.a)), 0.16, "\(key) at \(t)")
                        XCTAssertEqual(hypot(word.pose.place.a, word.pose.place.b) / hypot(was.1.place.a, was.1.place.b), 1, accuracy: 0.06, "\(key) at \(t)")
                        XCTAssertLessThan(abs(word.pose.past - was.1.past), 0.5); XCTAssertLessThan(abs(word.pose.leaves - was.1.leaves), 0.5)
                    }
                }
                for (key, was) in last where seen[key] == nil && was.1.opacity > 0.02 { XCTAssertFalse(picture.intersects(was.0), "\(key) is suddenly gone at \(t)") }
                last = seen
            }
            // The line before is out of the way as the new word is read.
            XCTAssertTrue(words(a, at: two.start + 0.12).allSatisfy { $0.pose.past == 1 })
        }
    }

    /// Four corners in turn, and never out where the next line comes in.
    func testTheArcsTakeTurns() {
        func corner(_ stop: Strobe.Plan.Stop) -> Int { (stop.goes.arc.over ? 0 : 1) + (stop.goes.arc.way > 0 ? 0 : 2) }
        for seed in 0..<4 { for count in 1...7 {
            let text = seven.split(separator: " ").prefix(count).joined(separator: " "), plan = Strobe.plan(PosterStageTests.line(text, seed: seed), in: room), next = Strobe.plan(PosterStageTests.line(text, seed: seed + 1), in: room)
            let corners = (plan.stops + (plan.whole.map { [$0] } ?? [])).map(corner)
            for (a, b) in zip(corners, corners.dropFirst()) { XCTAssertNotEqual(a, b) }
            // Hung from the upper left it goes out at the upper right, which is where the third comes in.
            XCTAssertNotEqual((corners.last! + 2) % 4, corner(next.stops[0]), "\(count) words, line \(seed)")
        } }
    }

    func testALineTimedAsOneStandsWhole() {
        let words = "paper boats on a river made of glass".split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 1, end: 4) }
        let line = PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: false), show = show(line)
        XCTAssertFalse(line.timed); XCTAssertEqual(show.acts.count, 1)
        for t in [1.1, 2, 3.9] {
            let now = self.words(show, at: t)
            XCTAssertEqual(now.map(\.id).sorted(), Array(line.words.indices))
            for word in now { XCTAssertEqual(word.pose.place, .identity); XCTAssertEqual(word.pose.opacity, 1); XCTAssertTrue(room.wide.contains(word.box)) }
        }
    }

    /// Reduce Motion: only where things stand, from one word to the next.
    func testReduceMotionOnlySteps() {
        for beat in [0.4, 0.17] {
            let line = PosterStageTests.line(seven, beat: beat), show = show(line, still: true), stops = Strobe.stops(line)
            for word in line.words {
                let t = word.start + 0.01, now = words(show, at: t)
                XCTAssertEqual(now.map(\.id), Array(stops.first { $0.contains(word.id) }!.lowerBound...word.id))
                XCTAssertTrue(now.allSatisfy { $0.pose.place == .identity && $0.pose.opacity == 1 }); XCTAssertTrue(copies(show, at: t).allSatisfy(\.isEmpty))
            }
        }
    }

    /// Nothing is left in the menu bar or in the corners, and right to left
    /// the first word stands on the right.
    func testThePlaceFadesAndOtherScripts() {
        let band = Strobe.band(room)
        XCTAssertEqual(band.count, 10); XCTAssertEqual(band[0].there, 0); XCTAssertEqual(band[9].there, 0); XCTAssertEqual(band[4].there, 1); XCTAssertEqual(band[4].y, 0); XCTAssertEqual(band[5].y, 648)
        XCTAssertGreaterThanOrEqual(band[0].y, -room.reach.height * 0.4 - 1e-9)
        for (a, b) in zip(band, band.dropFirst()) { XCTAssertLessThan(a.y, b.y) }
        let hebrew = Strobe.plan(PosterStageTests.line("שלום לך עיר של אור"), in: room).whole!, row = hebrew.spots.filter { $0.row == 0 }
        if row.count > 1 { XCTAssertGreaterThan(row[0].box.midX, row[1].box.midX) }
        let ems = Strobe.plan(PosterStageTests.line("ガラスの 川は どこへ 行く"), in: room).whole!.spots.map(\.size)
        XCTAssertLessThanOrEqual(ems.max()! / ems.min()!, 1.41)
    }

    // MARK: What goes with the words

    /// A line with a reading for some of its words, and voices behind it: what they sing, when, and how long each word.
    private func line(_ text: String, readings: [String], answers: [(String, Double, Double)] = [], beat: Double = 0.5) -> PosterLine {
        let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: 1 + Double($0.offset) * beat, end: 1 + (Double($0.offset) + 0.9) * beat) }
        let groups = answers.enumerated().map { i, answer -> BackingVocals.Group in
            let words = answer.0.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: answer.1 + Double($0.offset) * answer.2, end: answer.1 + (Double($0.offset) + 0.9) * answer.2) }
            return BackingVocals.Group(id: i, text: answer.0, start: answer.1, end: words.last!.end, words: words, glue: words.map { _ in false })
        }
        let reading = zip(words.indices, readings).filter { !$0.1.isEmpty }.map { SungCaption.Word(id: $0.0, text: $0.1, start: words[$0.0].start, end: words[$0.0].end) }
        return PosterLine(runs: words.enumerated().map { i, word in var run = StageRun.make([word], glue: [false])[0]; run.id = i; return run }, seed: 0, loud: false, reading: reading, answers: groups)
    }

    /// A reading lies clear under its word and no wider than it, comes from
    /// the other side, and is there with it: large, whole and still.
    func testAReadingMeetsItsWord() throws {
        for line in [line("夜空を 泳ぐ 紙の 舟", readings: ["yozora-o", "oyogu", "kami-no", "fune"]), line("종이배 하나 띄워 건너서", readings: ["jongibae", "hana", "ttuiwo", "geonneoseo"]), line("私 志 毎", readings: ["watashi", "kokorozashi", "mai"], beat: 0.3)] {
            let plan = Strobe.plan(line, in: room), show = show(line)
            for stop in plan.stops + (plan.whole.map { [$0] } ?? []) {
                for spot in stop.spots {
                    let under = try XCTUnwrap(spot.under, spot.word.text)
                    XCTAssertGreaterThan(under.box.minY, spot.box.maxY, spot.word.text); XCTAssertLessThan(under.box.width, spot.box.width * 1.02); XCTAssertLessThan(under.box.height, spot.box.height * 0.7, "second to it")
                    XCTAssertTrue(room.wide.contains(under.box), "\(spot.word.text): \(under.box)")
                    for other in stop.spots where other.word.id != spot.word.id { XCTAssertFalse(under.box.intersects(other.box)); XCTAssertFalse(under.box.intersects(other.under?.box ?? .null)) }
                }
            }
            for word in line.words {
                let t = word.start + 0.2
                let act = try XCTUnwrap(show.acts.first { act in act.stop.spots.contains { $0.word.id == word.id } }), p = try XCTUnwrap(act.stop.comes.firstIndex { $0.part == .readings && act.stop.spots[$0.spots].contains { $0.word.id == word.id } })
                let pose = try XCTUnwrap(show.pose(of: p, in: act, at: min(t, act.goes?.start ?? t))), piece = act.stop.comes[p]
                XCTAssertEqual(pose.place, .identity, word.text); XCTAssertGreaterThan(piece.box.height, room.screen.height * 0.026, word.text)
                XCTAssertNotEqual(piece.arc.over, act.stop.comes[p - 1].arc.over); XCTAssertEqual(piece.arc.way, -act.stop.comes[p - 1].arc.way)
                XCTAssertGreaterThanOrEqual(act.comes[p].lands, act.comes[p - 1].lands)
            }
        }
        XCTAssertTrue(Strobe.plan(PosterStageTests.line(seven), in: room).stops.allSatisfy { $0.comes.allSatisfy { $0.part == .all } })
    }

    /// An answer stands clear of the lead's words, with what it has left
    /// behind; it comes as it is sung and goes for the next one.
    func testAnAnswerKeepsItsEchoes() throws {
        for line in [line("paper boats don't sink", readings: [], answers: [("oh oh", 1.9, 0.4)]), line("hold the line until the morning", readings: [], answers: [("hold it", 2.4, 0.3), ("ooh ooh", 4.0, 0.4)]), line("夜空を 泳ぐ 紙の 舟", readings: ["yozora-o", "oyogu", "kami-no", "fune"], answers: [("every morning", 2.9, 0.4)])] {
            let plan = Strobe.plan(line, in: room)
            for still in [false, true] {
                let show = Strobe.Show(plan, after: nil, comes: nil, goes: nil, exit: line.end + 3, still: still)
                for (r, reply) in plan.replies.enumerated() {
                    XCTAssertEqual(reply.line.words.map(\.text), reply.spots.map(\.word.text)); XCTAssertTrue(room.screen.contains(reply.piece.box))
                    if !still { XCTAssertNil(show.poses(of: reply, at: reply.comes.start - 0.02).own); XCTAssertLessThanOrEqual(reply.comes.lands, reply.line.start + 0.1) }
                    for t in stride(from: reply.line.start + 0.03, to: min(reply.leaves, line.end + 3) - 0.01, by: 0.05) {
                        guard let own = show.poses(of: reply, at: t).own else { if !still { XCTFail("\(reply.line.words[0].text) is away at \(t)") }; continue }
                        XCTAssertEqual(own.place, .identity)
                        if !still { XCTAssertGreaterThan(show.poses(of: reply, at: t).left.count, 2, "its echoes stay") }
                        // Whatever of the lead stands then is off it.
                        for act in show.acts where show.shows(act, at: t) { for p in act.stop.comes.indices {
                            guard let pose = show.pose(of: p, in: act, at: t), pose.place == .identity else { continue }
                            XCTAssertFalse(act.stop.comes[p].box.intersects(reply.piece.box), "\(reply.line.words[0].text) on the lead at \(t)")
                        } }
                    }
                    if r + 1 < plan.replies.count { XCTAssertLessThan(reply.leaves, plan.replies[r + 1].comes.start + 0.05) }
                }
            }
        }
    }

    // MARK: A break

    /// Let go together and together again at the end, however long it is; no letter goes too fast to be followed.
    func testThePendulumsComeBackInStep() {
        for count in [7, 13] {
            for (span, stands) in [(2.7, true), (5, true), (9.4, true), (30, true), (58, true), (9.4, false)] {
                let all = Strobe.Pendulums(count: count, from: 10, until: 10 + span, stands: stands, together: true)
                XCTAssertGreaterThan(all.ends, all.starts); XCTAssertLessThan(all.ends, all.until)
                for i in 0..<count {
                    XCTAssertEqual(sin(all.phase(i, at: all.starts)), 0, accuracy: 1e-6); XCTAssertEqual(sin(all.phase(i, at: all.ends)), 0, accuracy: 1e-6, "\(count) over \(span)")
                    XCTAssertEqual(cos(all.phase(i, at: all.ends)), all.way, accuracy: 1e-6)
                    XCTAssertEqual(all.wide(1, at: all.starts), 0); XCTAssertEqual(all.wide(0.1, at: all.ends), all.wide(0.9, at: all.ends), accuracy: 1e-6, "all alike as they leave")
                    for f in 1..<Int((all.ends - all.starts) * 60) {
                        let t = all.starts + Double(f) / 60, step = all.phase(i, at: t) - all.phase(i, at: t - 1.0 / 60)
                        XCTAssertGreaterThan(step, 0, "never back"); XCTAssertLessThan(step * 60 / (2 * .pi), 1.0, "\(count) over \(span)")
                    }
                }
            }
        }
        // They do drift apart where there is time: half of them up as the others are down.
        let long = Strobe.Pendulums(count: 13, from: 0, until: 58, stands: true, together: true)
        XCTAssertGreaterThan(long.apart(at: 57), 2 * .pi - 0.2); XCTAssertEqual(long.apart(at: (long.starts + long.ends) / 2), .pi, accuracy: 0.2)
        let on = Strobe.Pendulums(count: 13, from: 0, until: .infinity, stands: true, together: true)
        XCTAssertTrue(on.phase(12, at: 500).isFinite); XCTAssertGreaterThan(on.phase(12, at: 500), 0)
    }

    /// The letters set out from where they stand, into a row as wide as the picture, clear of one another.
    func testTheLettersMakeARow() {
        for text in [short, seven, long, "oh no", "夜空を 泳ぐ 紙の 舟", "שלום לך עיר", "moon 🌙 over the 🌊"] {
            let plan = Strobe.plan(PosterStageTests.line(text), in: room)
            for (stop, dance) in [(plan.whole ?? plan.stops[0], plan.dance(whole: true)), (plan.stops[plan.stops.count - 1], plan.dance(whole: false))] {
                let letters = dance.letters
                XCTAssertGreaterThan(letters.count, 4, text); XCTAssertLessThanOrEqual(letters.count, 14, text)
                for (a, b) in zip(letters, letters.dropFirst()) { XCTAssertGreaterThan(b.at.x, a.at.x, text) }
                for letter in letters {
                    XCTAssertTrue(room.screen.insetBy(dx: 0, dy: room.screen.height * 0.25).contains(CGPoint(x: letter.at.x, y: letter.at.y)), text)
                    if letter.stood { XCTAssertTrue(stop.goes.box.insetBy(dx: -2, dy: -2).contains(CGPoint(x: letter.from.x, y: letter.from.y)), text) }
                }
                XCTAssertGreaterThan(letters.last!.at.x - letters[0].at.x, room.screen.width * 0.5, text)
                XCTAssertEqual(dance.others != nil, stop.spots.contains { spot in !letters.contains { $0.word == spot.word.id } }, text)
            }
        }
    }
}
