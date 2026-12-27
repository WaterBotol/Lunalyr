import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Dive: one camera over still pages (`DiveLayout`).
@MainActor
final class DiveLayoutTests: XCTestCase {
    typealias Dive = DiveLayout
    static let stage = CGSize(width: 2048, height: 1036.8), reach = CGSize(width: 256, height: 201.6)
    static func room(_ scale: Double = 1.5) -> PosterRoom { PosterRoom(stage: stage, reach: reach, unit: 117.76 * 0.8 * scale) }
    static let seven = "nobody told the river where to go", sixteen = "somewhere underneath the ordinary noise of all these mornings I still remember what you told me"

    static func line(_ text: String, from start: Double = 1, beat: Double = 0.5, seed: Int = 0, loud: Bool = false, whole: Bool = false) -> PosterLine {
        let texts = text.split(separator: " ").map(String.init)
        let words = texts.enumerated().map { i, word in LyricsFetcher.Word(text: word, start: whole ? start : start + Double(i) * beat, end: whole ? start + 3 : start + Double(i) * beat + beat * 0.94) }
        return PosterLine(runs: StageRun.make(words, glue: [Bool](repeating: false, count: words.count)), seed: seed, loud: loud)
    }
    /// Two lines and the hand-over between them, as the stage has it.
    static func pair(_ a: String, _ b: String, beat: Double = 0.5, rest: Double = 0.7, scale: Double = 1.5) -> (first: Dive.Flight, second: Dive.Flight, turn: Double) {
        let one = line(a, beat: beat), two = line(b, from: one.end + rest, beat: beat, seed: 1)
        let turn = Dive.timing.handover(.init(boundary: .init(lastOnset: one.words.last!.start, nextOnset: two.start), laterStart: two.start))
        let first = Dive.plan(one, in: room(scale)), second = Dive.plan(two, in: room(scale))
        return (Dive.Flight(first, after: second, goes: turn, exit: turn + 1), Dive.Flight(second, before: first, comes: turn, exit: two.end + 0.6), turn)
    }
    /// (To a hundredth of its width: a word is still settling as it is sung.)
    private func inStage(_ frame: CGRect, _ note: String, line: UInt = #line) {
        XCTAssertTrue(CGRect(origin: .zero, size: Self.stage).insetBy(dx: -20, dy: -4).contains(frame), "\(note) \(frame)", line: line)
    }

    /// Each word by itself is there as it is sung: upright, whole, large, in
    /// the middle, and still until the camera sets out for the next.
    func testTheWordBeingSungIsLargeAndStill() {
        for text in [Self.seven, "nothing falls the way we planned", "paper boats on a river made of glass", "夜空を 泳ぐ 紙の 舟"] {
            for loud in [false, true] {
                let line = Self.line(text, loud: loud), plan = Dive.plan(line, in: Self.room()), flight = Dive.Flight(plan, exit: line.end + 0.6)
                XCTAssertEqual(plan.stops.count, line.words.count, text)
                for word in line.words {
                    let pose = flight.pose(of: word.id, at: word.start + 0.1), later = word.id + 1 < line.words.count ? plan.stops[word.id + 1].from : word.start + 0.18
                    inStage(pose.frame, word.text)
                    XCTAssertEqual(remainder(pose.turn, 2 * .pi), 0, accuracy: 0.06, word.text); XCTAssertGreaterThan(pose.opacity, 0.99)
                    XCTAssertGreaterThan(max(pose.frame.width / Self.stage.width, pose.frame.height / (Self.stage.height * 0.8)), 0.9, word.text)
                    XCTAssertLessThan(simd_distance(pose.at, plan.room.middle), Self.stage.width * 0.05, word.text)
                    XCTAssertLessThan(simd_distance(pose.at, flight.pose(of: word.id, at: later).at), Self.stage.width * 0.05, "\(word.text) stands")
                }
            }
        }
    }

    /// Where they come fast the camera rests at a few at a time, longer, and
    /// each is whole in the picture when it is sung.
    func testWordsThatComeFastAreSeenTogether() {
        for beat in [0.12, 0.17, 0.28] {
            let line = Self.line(Self.sixteen, beat: beat), plan = Dive.plan(line, in: Self.room()), flight = Dive.Flight(plan, exit: line.end + 0.6)
            XCTAssertLessThan(plan.stops.count, line.words.count * 2 / 3)
            for (a, b) in zip(plan.stops, plan.stops.dropFirst()) { XCTAssertGreaterThan(b.from - a.from, Dive.dwell - 0.13) }
            for word in line.words { let pose = flight.pose(of: word.id, at: word.start + 0.1); XCTAssertTrue(plan.room.screen.contains(pose.frame), "\(beat) \(word.text)"); XCTAssertGreaterThan(pose.opacity, 0.75) }
            XCTAssertTrue(plan.spots.allSatisfy { $0.turn == 0 }, "nothing on end")
        }
    }

    /// The whole line is shown in the stage at its end, one word or sixteen,
    /// no word on another; only where there is time to read it.
    func testThePageIsShownWhole() throws {
        for text in ["home", "a", "oh no", Self.seven, Self.sixteen, "夜空を 泳ぐ 紙の 舟", "שלום לך עיר שלי", "moon 🌙 over the 🌊 tonight", "a b c d e f g h i j k l m n o p", "electroencephalographically speaking"] {
            for scale in [0.7, 1.5] {
                let line = Self.line(text), plan = Dive.plan(line, in: Self.room(scale)), end = line.words.last!.start + 1.3, flight = Dive.Flight(plan, exit: end)
                for i in plan.spots.indices {
                    let pose = flight.pose(of: i, at: end); inStage(pose.frame, "\(text) at \(scale)"); XCTAssertGreaterThan(pose.opacity, 0.98)
                    for j in 0..<i {
                        let a = plan.spots[i], b = plan.spots[j], apart = simd_abs(a.at - b.at) - a.half - b.half
                        XCTAssertGreaterThan(max(apart.x, apart.y), 0, "\(a.word.text) on \(b.word.text)")
                    }
                }
                XCTAssertGreaterThan(max(plan.size.x / plan.room.block.width, plan.size.y / plan.room.block.height), 0.99, "as large as there is room for")
            }
        }
        let plan = Dive.plan(Self.line(Self.seven), in: Self.room()), last = plan.line.words.last!.start
        XCTAssertNil(Dive.drawsBack(plan, before: last + 0.5)); XCTAssertNil(Dive.drawsBack(plan, before: last + 0.8)); XCTAssertNil(Dive.drawsBack(Dive.plan(Self.line("home"), in: Self.room()), before: 9))
        for time in [1.1, 3, .infinity] { let back = try XCTUnwrap(Dive.drawsBack(plan, before: last + time)); XCTAssertGreaterThanOrEqual(back, last + 0.18); XCTAssertLessThanOrEqual(back, last + 0.55) }
    }

    func testOneOrTwoStandOnEndAndNeverTheFirst() {
        var some = 0
        for text in [Self.seven, "nothing falls the way we planned", "windows turning over in the rain", "neon dreams burning slow", "morning finds us on the stairs"] {
            for loud in [false, true] {
                let standing = Dive.plan(Self.line(text, loud: loud), in: Self.room()).spots.filter { $0.turn != 0 }
                XCTAssertLessThanOrEqual(standing.count, 2); XCTAssertFalse(standing.contains { $0.word.id == 0 }); some += standing.count
            }
        }
        XCTAssertGreaterThan(some, 5)
        for line in [Self.line("夜空を 泳ぐ 紙の 舟 夜空を 泳ぐ"), Self.line("שלום לך עיר שלי שלום לך"), Self.line(Self.seven, whole: true)] { XCTAssertTrue(Dive.plan(line, in: Self.room()).spots.allSatisfy { $0.turn == 0 }) }
    }

    /// Both lines see the one dive: the later page keeps its place in the
    /// eye of the earlier one, and the earlier is gone as the later is sung.
    func testBothLinesSeeOneDive() {
        for (a, b, beat, rest) in [(Self.seven, "neon dreams burning slow", 0.5, 0.7), ("home", "gone", 0.8, 0.6), (Self.seven, Self.sixteen, 0.17, 0.12), ("this is it", "if", 0.4, 0.3)] {
            let (first, second, turn) = Self.pair(a, b, beat: beat, rest: rest), dive = second.into!
            for step in 0...80 {
                let t = turn + Double(step) / 100, near = first.camera(at: t), far = dive.outer(second.camera(at: t))
                XCTAssertEqual(near.zoom / far.zoom, 1, accuracy: 1e-6); XCTAssertEqual(near.roll, far.roll, accuracy: 1e-9)
                XCTAssertLessThan(simd_distance(near.at, far.at) * near.zoom, 0.01, "\(a) into \(b) at \(t - turn)")
                XCTAssertLessThan(simd_distance(first.lens(at: t).lean, second.lens(at: t).lean), 1e-6)
            }
            XCTAssertEqual(first.presence(at: turn), 1, accuracy: 0.01); XCTAssertEqual(first.presence(at: second.here.line.start - 0.01), 0, accuracy: 0.01)
            XCTAssertEqual(second.presence(at: second.here.line.start), 1, accuracy: 0.05)
            let word = second.pose(of: 0, at: second.here.line.start + 0.1); inStage(word.frame, b); XCTAssertGreaterThan(word.opacity, 0.99)
        }
    }

    /// The next page, all the screen of it, lies clear in the eye: no outline
    /// of the earlier page crosses it.
    func testTheNextPageLiesInTheEye() {
        for text in [Self.seven, "home", "me", "nothing falls the way we planned", "this is it", "will it stick", "口", "夜空を 泳ぐ 紙の 舟"] {
            let plan = Dive.plan(Self.line(text), in: Self.room()), screen = plan.room.screen, half = PosterPoint(screen.width, screen.height) * plan.eye.scale * 0.47
            XCTAssertGreaterThan(plan.eye.scale, 0.01, text); XCTAssertLessThan(plan.eye.scale, 0.3, text)
            let eye = CGRect(x: plan.eye.at.x - half.x, y: plan.eye.at.y - half.y, width: half.x * 2, height: half.y * 2)
            for spot in plan.spots {
                for letter in spot.type.letters { for contour in letter.outline { for (i, point) in contour.enumerated() { for step in 0..<8 {
                    let on = point + (contour[(i + 1) % contour.count] - point) * (Double(step) / 8)
                    let p = Dive.turned((on + PosterPoint(letter.x, 0) - spot.ink) * spot.size, spot.turn) + spot.at
                    XCTAssertFalse(eye.contains(CGPoint(x: p.x, y: p.y)), "\(text): \(letter.text) of \(spot.word.text), \(p) in \(eye)")
                } } } }
            }
            // Through a letter where there is one with an eye, and near the end.
            let through = plan.spots.last { abs($0.at.x - plan.eye.at.x) < $0.half.x && abs($0.at.y - plan.eye.at.y) < $0.half.y }
            if ["home", Self.seven].contains(text) { XCTAssertEqual(through?.word.id, plan.spots.count - 1, text) }
            if text == "this is it" { XCTAssertNil(through, "between two words") }
        }
    }

    /// No jump from one frame to the next, at 120 a second, along a line and
    /// through the hand-over, from either side of it.
    func testNothingJumps() {
        for (a, b, beat, rest) in [("nothing falls the way we planned", "neon dreams burning slow", 0.5, 0.7), ("nothing falls the way we planned", "take me where the night trains go", 0.36, 0.3), (Self.sixteen, "never gonna catch me now", 0.17, 0.12), ("oh no", "not now", 0.35, 0.3)] {
            let (first, second, turn) = Self.pair(a, b, beat: beat, rest: rest), screen = Self.room().screen
            for (flight, from, to) in [(first, first.here.line.start - 0.04, turn + 1), (second, turn, second.here.line.end + 0.6)] {
                for index in flight.here.spots.indices {
                    var last: Dive.Flight.Pose?, t = from
                    while t < to {
                        let now = flight.pose(of: index, at: t)
                        if let last, last.opacity > 0.01, now.opacity > 0.01 {
                            XCTAssertLessThan(abs(log(now.size / last.size)), 0.30, "\(flight.here.spots[index].word.text) at \(t)")
                            XCTAssertLessThan(abs(now.opacity - last.opacity), 0.34)
                            if last.frame.intersects(screen), now.frame.intersects(screen), last.size < screen.height, now.size < screen.height { 
                                // Beside what the zoom alone makes of it.
                                let middle = flight.here.room.middle, grown = middle + (last.at - middle) * (now.size / last.size)
                                XCTAssertLessThan(simd_distance(now.at, grown), screen.width * 0.17, "\(flight.here.spots[index].word.text) at \(t)")
                            }
                        }
                        // And no step hidden in the speed: nothing moves in no time.
                        let soon = flight.pose(of: index, at: t + 1e-8)
                        XCTAssertLessThan(simd_distance(now.at, soon.at) / max(1, now.size / 1000), 0.05, "\(flight.here.spots[index].word.text) at \(t)"); XCTAssertEqual(log(soon.size / now.size), 0, accuracy: 1e-3)
                        last = now; t += 1 / 120
                    }
                }
            }
        }
    }

    /// A short line with a dive on either side: the next line knows nothing
    /// of how this one was come to, and still takes over where it is.
    func testALineBetweenTwoDivesHandsOnWithoutAStep() {
        for (beat, rest) in [(0.5, 0.7), (0.35, 0.3), (0.2, 0.12), (0.17, 0.05)] {
            let one = Self.line("oh no", beat: beat), two = Self.line("not now", from: one.end + rest, beat: beat, seed: 1), three = Self.line("home again", from: two.end + rest, beat: beat, seed: 2)
            func turn(_ a: PosterLine, _ b: PosterLine) -> Double { Dive.timing.handover(.init(boundary: .init(lastOnset: a.words.last!.start, nextOnset: b.start), laterStart: b.start)) }
            let plans = [one, two, three].map { Dive.plan($0, in: Self.room()) }, comes = turn(one, two), goes = turn(two, three)
            let middle = Dive.Flight(plans[1], before: plans[0], after: plans[2], comes: comes, goes: goes, exit: goes + 1)
            let was = middle.lens(at: goes - 1e-7), now = middle.lens(at: goes + 1e-7)
            XCTAssertEqual(was.camera.zoom / now.camera.zoom, 1, accuracy: 2e-3, "\(beat)"); XCTAssertLessThan(simd_distance(was.camera.at, now.camera.at) * now.camera.zoom, 2, "\(beat)")
            XCTAssertLessThan(simd_distance(was.lean, now.lean) * Self.room().screen.width, 0.02, "\(beat)")
            XCTAssertEqual(middle.presence(at: goes - 1e-7), middle.presence(at: goes + 1e-7), accuracy: 0.01)
            for word in two.words { inStage(middle.pose(of: word.id, at: word.start + 0.1).frame, "\(beat) \(word.text)") }
        }
    }

    /// A line timed as one stands whole from its start to the dive.
    func testALineTimedAsOneStandsWhole() {
        let line = Self.line(Self.seven, whole: true), plan = Dive.plan(line, in: Self.room()), flight = Dive.Flight(plan, exit: 5)
        XCTAssertFalse(line.timed); XCTAssertEqual(plan.stops.count, 1)
        for t in [1.4, 2, 3.5] { XCTAssertEqual(flight.camera(at: t).zoom, 1, accuracy: 0.01); for i in plan.spots.indices { inStage(flight.pose(of: i, at: t).frame, line.words[i].text); XCTAssertEqual(flight.pose(of: i, at: t).opacity, 1, accuracy: 0.01) } }
    }

    /// Reduce Motion: the page stands, and its words light up on it.
    func testNothingMovesUnderReduceMotion() {
        let line = Self.line(Self.seven), plan = Dive.plan(line, in: Self.room()), flight = Dive.Flight(plan, exit: 9, still: true)
        for t in stride(from: 1.0, to: 6, by: 0.3) { XCTAssertEqual(flight.camera(at: t), .whole); XCTAssertEqual(flight.pose(of: 2, at: t).frame, flight.pose(of: 2, at: 1).frame) }
    }

    /// Nothing lies under the menu bar or the corner cards.
    func testWordsAreGoneAboveAndBelowTheStage() throws {
        let band = Dive.band(Self.room()), top = try XCTUnwrap(band.first), foot = try XCTUnwrap(band.last)
        XCTAssertEqual(top.there, 0); XCTAssertEqual(foot.there, 0); XCTAssertGreaterThanOrEqual(top.y, -Self.reach.height * 0.4 - 0.01); XCTAssertLessThan(foot.y, Self.stage.height + Self.reach.height * 0.6)
        XCTAssertTrue(band.filter { $0.y >= 0 && $0.y <= Self.stage.height }.allSatisfy { $0.there == 1 }); XCTAssertEqual(band.map(\.y), band.map(\.y).sorted())
        XCTAssertLessThan(Dive.band(PosterRoom(stage: Self.stage, unit: 100))[0].y, 0, "a card, with nothing around it")
    }

    // MARK: What goes with the words

    /// A line with a reading for some of its words, and voices behind it: what they sing, when, and how long each word.
    static func line(_ text: String, readings: [String], answers: [(String, Double, Double)] = [], beat: Double = 0.6) -> PosterLine {
        let plain = line(text, beat: beat)
        let groups = answers.enumerated().map { i, answer -> BackingVocals.Group in
            let words = answer.0.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: answer.1 + Double($0.offset) * answer.2, end: answer.1 + (Double($0.offset) + 0.9) * answer.2) }
            return BackingVocals.Group(id: i, text: answer.0, start: answer.1, end: words.last!.end, words: words, glue: words.map { _ in false })
        }
        let reading = zip(plain.words, readings).filter { !$0.1.isEmpty }.map { SungCaption.Word(id: $0.0.id, text: $0.1, start: $0.0.start, end: $0.0.end) }
        return PosterLine(runs: plain.words.map { word in var run = StageRun.make([LyricsFetcher.Word(text: word.text, start: word.start, end: word.end)], glue: [false])[0]; run.id = word.id; return run }, seed: 0, loud: false, reading: reading, answers: groups)
    }

    /// A reading is packed into its word's place: under the word, no wider than
    /// it, off its neighbours, and large as the camera is on it.
    func testAReadingIsPackedWithItsWord() throws {
        for line in [Self.line("夜空を 泳ぐ 紙の 舟", readings: ["yozora-o", "oyogu", "kami-no", "fune"]), Self.line("종이배 하나 띄워 건너서", readings: ["jongibae", "hana", "ttuiwo", "geonneoseo"]), Self.line("небо твоё", readings: ["nebo", "tvoyo"]),
                     // (Further off, for the answer to be seen with it.)
                     Self.line("夜空を 泳ぐ 紙の 舟", readings: ["yozora-o", "oyogu", "kami-no", "fune"], answers: [("oh oh", 2.0, 0.4)])] {
            let plan = Dive.plan(line, in: Self.room()), flight = Dive.Flight(plan, exit: line.end + 0.6)
            XCTAssertTrue(plan.spots.allSatisfy { $0.turn == 0 })
            for (i, spot) in plan.spots.enumerated() {
                let under = try XCTUnwrap(spot.under), box = under.type.box, ink = spot.path.boundingRect
                let place = CGRect(x: under.at.x + box.minX * under.size, y: under.at.y + box.minY * under.size, width: box.width * under.size, height: box.height * under.size)
                XCTAssertGreaterThan(place.minY, ink.maxY - 0.02, "\(spot.word.text): below it"); XCTAssertLessThan(place.width, spot.type.box.width * 1.001)
                XCTAssertTrue(spot.type.box.insetBy(dx: -0.01, dy: -0.01).contains(place), "\(spot.word.text): in its place")
                for time in [spot.word.start + 0.12, spot.word.start + 0.3] {
                    let read = try XCTUnwrap(flight.under(i, at: time, lens: flight.lens(at: time), presence: 1))
                    inStage(read.pose.frame, spot.word.text)
                    XCTAssertGreaterThan(read.pose.frame.height, plan.room.screen.height * 0.026, spot.word.text)
                    XCTAssertGreaterThan(read.pose.frame.minY, ink.applying(flight.pose(of: i, at: time).place).maxY - 4, "\(spot.word.text): never on it")
                }
            }
        }
    }

    /// Answers stand on end beside the page, off every word, whole in the
    /// picture while they are sung; the camera turns to one the lead leaves the time to.
    func testAnswersStandOnEndBesideThePage() throws {
        let busy = Self.line("paper boats don't sink", readings: [], answers: [("oh oh", 2.1, 0.4)]), alone = Self.line("every little light leads home", readings: [], answers: [("all the way home", 4.2, 0.35)])
        for (line, turns) in [(busy, false), (alone, true)] {
            let plan = Dive.plan(line, in: Self.room()), flight = Dive.Flight(plan, exit: line.end + 3)
            XCTAssertEqual(plan.stops.contains(where: \.answers), turns, line.answers[0].text); XCTAssertFalse(plan.replies.isEmpty)
            for reply in plan.replies {
                XCTAssertEqual(abs(reply.turn), .pi / 2, accuracy: 1e-9)
                for spot in plan.spots { let apart = simd_abs(reply.at - spot.at) - reply.half - spot.half; XCTAssertGreaterThan(max(apart.x, apart.y), 0, "\(reply.word.text) on \(spot.word.text)") }
                for time in [reply.word.start + 0.12, reply.word.end - 0.02] {
                    let pose = flight.pose(of: reply, at: time, lens: flight.lens(at: time), passed: 0, presence: flight.presence(at: time))
                    XCTAssertTrue(plan.room.screen.contains(pose.frame), "\(reply.word.text) at \(time): \(pose.frame)"); XCTAssertGreaterThan(pose.opacity, 0.9)
                }
            }
            // What the lead sings meanwhile is whole too.
            for word in line.words { XCTAssertTrue(plan.room.screen.contains(flight.pose(of: word.id, at: word.start + 0.15).frame), word.text) }
            if turns { let last = plan.replies.last!, time = last.word.start + 0.1; XCTAssertEqual(remainder(flight.camera(at: time).roll + last.turn, 2 * .pi), 0, accuracy: 0.1, "upright then") }
            // The whole page, answers and all, in its frame.
            for spot in plan.spots + plan.replies { XCTAssertLessThan(abs(spot.at.x) + spot.half.x, plan.room.block.width / 2 + 2); XCTAssertLessThan(abs(spot.at.y) + spot.half.y, plan.room.block.height / 2 + 2) }
        }
        XCTAssertTrue(Dive.plan(Self.line(Self.seven), in: Self.room()).replies.isEmpty)
    }

    // MARK: A break

    /// It sets out from where the line left the camera, goes from page to page
    /// without a step, and is through the last eye as the next line comes.
    func testABreakIsOneFlight() throws {
        let one = Self.line("paper boats on a river"), two = Self.line("made of glass", from: 60, seed: 1), before = Dive.plan(one, in: Self.room()), after = Dive.plan(two, in: Self.room()), wide = Self.room().screen.width
        for (first, next, span) in [(before, after, 1.2), (before, after, 3), (before, after, 9.4), (before, after, 58), (nil, after, 9.4), (before, nil, 20)] as [(Dive.Plan?, Dive.Plan?, Double)] {
            let takes = one.end + 0.6, voyage = Dive.Voyage(first, next, takes: takes, gives: takes + span)
            if let first {
                let left = Dive.Flight(first, exit: takes).camera(at: takes), here = voyage.camera(at: takes)
                XCTAssertEqual(here.zoom / left.zoom, 1, accuracy: 1e-6); XCTAssertLessThan(simd_distance(here.at, left.at) * left.zoom, 0.01); XCTAssertEqual(here.roll, left.roll, accuracy: 1e-6)
            }
            // The whole way, seen from one page or the next.
            var was: (index: Int, camera: Dive.Camera)?
            for f in 0..<Int(span * 120) {
                let t = takes + Double(f) / 120, index = voyage.page(at: t).index, camera = voyage.camera(at: t)
                XCTAssertTrue(camera.zoom.isFinite && camera.zoom > 0 && camera.at.x.isFinite && camera.roll.isFinite)
                if let was {
                    let before = was.index == index ? was.camera : voyage.inner(was.camera, try XCTUnwrap(voyage.way(was.index)))
                    XCTAssertLessThan(abs(log(camera.zoom / before.zoom)), span < 2 ? 0.2 : 0.09, "\(span) s, at \(t - takes)")
                    XCTAssertLessThan(simd_distance(camera.at, before.at) * min(camera.zoom, before.zoom), wide * (span < 2 ? 0.12 : 0.05), "\(span) s, at \(t - takes)"); XCTAssertLessThan(abs(camera.roll - before.roll), 0.06)
                }
                was = (index, camera)
            }
            // Nothing of the letter it went through is left in the picture.
            let last = voyage.camera(at: takes + span - 1e-6), way = try XCTUnwrap(voyage.way(voyage.pages)), past = voyage.past(voyage.pages, way)
            XCTAssertGreaterThan(last.zoom, past * 1.02)
            // But it was a moment ago: the stage is not empty before the next line.
            if span > 2 { XCTAssertLessThan(voyage.camera(at: takes + span - 0.2).zoom, past, "\(span) s") }
            XCTAssertLessThan(simd_distance(last.at, way.at) * last.zoom, wide * 0.05)
        }
        // The end of a song: on and on.
        let on = Dive.Voyage(before, nil, takes: 5, gives: .infinity)
        XCTAssertGreaterThan(on.page(at: 200).index, 10); XCTAssertTrue(on.camera(at: 200).zoom.isFinite)
        // The next line's page only towards the end of a long one.
        let long = Dive.Voyage(before, after, takes: 5, gives: 65)
        XCTAssertEqual(long.plan(0)?.line, one); XCTAssertEqual(long.plan(long.pages)?.line, two); XCTAssertEqual(Dive.Voyage(before, after, takes: 5, gives: 14).plan(1)?.line, one)
    }

    /// Characters have few eyes, their readings have: the way on leads through one of those.
    func testThereIsAWayOnFromEveryPage() {
        for line in [Self.line("paper boats on a river"), Self.line("夜空を 泳ぐ 紙の 舟", readings: ["yozora-o", "oyogu", "kami-no", "fune"])] {
            let plan = Dive.plan(line, in: Self.room())
            XCTAssertGreaterThan(plan.eyes.count, 1); XCTAssertEqual(plan.eyes.map(\.scale), plan.eyes.map(\.scale).sorted(by: >)); XCTAssertGreaterThan(plan.eyes.last?.scale ?? 0, 0.006)
        }
        XCTAssertGreaterThan(Dive.plan(Self.line("夜 川"), in: Self.room()).eye.scale, 0)
    }
}
