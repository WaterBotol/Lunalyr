import SwiftUI
import XCTest
@testable import VersoCustom

/// Squeeze: the word being sung opens and presses the others flat, and the
/// lines change over without a jump, worked out alike from both sides.
@MainActor
final class SqueezeLayoutTests: XCTestCase {
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88)

    private func line(_ text: String, from start: Double = 1, beat: Double = 0.4, loud: Bool = false, seed: Int = 0, together: Bool = false) -> PosterLine {
        PosterLine(runs: text.split(separator: " ").enumerated().map { i, word in
            let at = together ? start : start + Double(i) * beat
            return StageRun(id: i, text: String(word), start: at, end: together ? start + 3 : at + beat * 0.94, parts: [])
        }, seed: seed, loud: loud)
    }

    private func stage(_ line: PosterLine, at time: Double, before: PosterLine? = nil, after: PosterLine? = nil, still: Bool = false) -> PosterStage {
        func hand(_ a: PosterLine, _ b: PosterLine) -> Double {
            SqueezeLayout.timing.handover(.init(boundary: .init(lastOnset: a.words.last!.start, nextOnset: b.start), laterStart: b.start))
        }
        return PosterStage(time: time, line: line, before: before, after: after, comes: before.map { hand($0, line) }, goes: after.map { hand(line, $0) },
                           exitStart: line.end + 0.6, room: room, reduceMotion: still)
    }

    private func poses(_ line: PosterLine, at time: Double, before: PosterLine? = nil, after: PosterLine? = nil, still: Bool = false) -> [SqueezeLayout.Pose] {
        func plan(_ line: PosterLine) -> SqueezeLayout.Plan { PosterPlans.plan(SqueezeLayout.self, line, in: room) }
        return SqueezeLayout.pose(of: plan(line), before: before.map(plan), after: after.map(plan), on: stage(line, at: time, before: before, after: after, still: still))
    }

    func testTheSungWordIsOpenAsItIsSungAndPressesTheOthersFlat() {
        for (text, beat) in [("nothing falls the way we planned", 0.5), ("running down the hallway with the lights all out", 0.17), ("take me where the night trains go", 0.35)] {
            let line = line(text, beat: beat, loud: text.hasPrefix("take")), letters = line.words.map { Double($0.text.count) }
            for word in line.words {
                // A tenth of a second in, and still there as the next is about
                // to be sung (the last one lets go a little before it ends).
                for time in [word.start + min(0.1, beat * 0.5), word.start + min(0.2, beat * 0.55 - 0.001)] {
                    let all = poses(line, at: time), sung = all[word.id]
                    XCTAssertEqual(sung.opacity, 1)
                    for other in all where other.index != word.id {
                        XCTAssertLessThan(other.box.width / letters[other.index], sung.box.width / letters[word.id] * 0.62, "\(word.text) at \(beat)")
                        XCTAssertLessThanOrEqual(other.box.height, sung.box.height + 0.01)
                    }
                    let row = all.filter { $0.box.minY == sung.box.minY }.map(\.box.width).reduce(0, +)
                    XCTAssertGreaterThan(sung.box.width, row * 0.42, "\(word.text) at \(beat)")
                }
            }
        }
    }

    func testNothingJumpsThroughALineAndAHandOverSeenFromBothLines() {
        for (a, b, beat, gap) in [("nothing falls the way we planned", "neon dreams burning slow", 0.45, 0.6), ("I was half awake and you were halfway home", "tell me when", 0.17, 0.12),
                                  ("夜空を 泳ぐ 紙の 舟", "home", 0.5, 0.5), ("oh", "nothing falls the way we planned", 0.3, 0.2)] {
            let first = line(a, beat: beat), second = line(b, from: 1 + Double(first.words.count) * beat + gap, beat: beat, seed: 1)
            var last: [Int: CGRect] = [:]
            // At four times a screen's rate, where a jump would be as large
            // as ever and a quick move is a quarter of one.
            for frame in 0..<Int((second.end + 0.5) * 480) {
                let time = 0.96 + Double(frame) / 480
                let one = poses(first, at: time, after: second), two = time >= stage(second, at: 0, before: first).comes! ? poses(second, at: time, before: first) : []
                var now: [Int: CGRect] = [:]
                for (offset, all) in [(0, one), (100, two)] {
                    for pose in all where pose.opacity > 0.02 {
                        now[offset + pose.index] = pose.box
                        XCTAssertTrue(room.wide.insetBy(dx: -0.5, dy: -0.5).contains(pose.box), "\(pose.box)")
                    }
                }
                for (key, box) in now {
                    guard let was = last[key] else { continue }
                    let step = max(abs(box.minX - was.minX), abs(box.maxX - was.maxX), abs(box.minY - was.minY), abs(box.maxY - was.maxY))
                    XCTAssertLessThan(step, room.wide.width * 0.03, "\(key) of \(a) / \(b) at \(time)")
                }
                // Side by side, from whichever view each is drawn in.
                let boxes = now.values.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
                for (left, right) in zip(boxes, boxes.dropFirst()) where left.minY == right.minY { XCTAssertLessThanOrEqual(left.maxX, right.minX + 0.01) }
                last = now
            }
        }
    }

    /// The line before knows nothing of the one after next: it must be gone
    /// by the time that one comes.
    func testAShortLineIsWholeBetweenTwoOthers() {
        let one = line("nothing falls the way", beat: 0.2), two = line("go", from: 1.85, beat: 0.2, seed: 1), three = line("and it stays", from: 2.1, beat: 0.3, seed: 2)
        let turns = stage(two, at: 0, before: one, after: three)
        XCTAssertGreaterThan(turns.goes!, turns.comes!)
        XCTAssertTrue(poses(one, at: turns.goes!, after: two).isEmpty)
        XCTAssertEqual(poses(two, at: turns.goes! - 0.0001, before: one, after: three)[0].box.width, poses(two, at: turns.goes! + 0.0001, before: one, after: three)[0].box.width, accuracy: 2)
        XCTAssertEqual(poses(two, at: two.start + 0.09, before: one, after: three)[0].opacity, 1)
    }

    func testEverythingReadStaysInTheRoom() {
        let long = "somewhere underneath the ordinary noise of all these mornings I still remember what you told me"
        for text in ["home", "I", "ÉTÉ À NOËL GARÇON", "nothing falls the way we planned it", long, "밤하늘을 헤엄치는 종이 배", "เรือ กระดาษ ลอย บน แม่น้ำ", "قوارب ورقية على نهر"] {
            for loud in [false, true] {
                let line = line(text, loud: loud), plan = SqueezeLayout.plan(line, in: room)
                XCTAssertEqual(plan.rows.map(\.count).reduce(0, +), line.words.count)
                for time in line.words.flatMap({ [$0.start, $0.start + 0.15] }) + [line.end + 0.5] {
                    for pose in poses(line, at: time) {
                        let ink = PosterType.inked(SqueezeLayout.set(plan.cells[pose.index], in: pose.box, stands: pose.stands, plan: plan).letters)
                        XCTAssertTrue(room.wide.insetBy(dx: -4, dy: -4).contains(ink), "\(text): \(ink)")
                        XCTAssertTrue(pose.box.insetBy(dx: -4, dy: -4).contains(ink), "\(text): \(ink) in \(pose.box)")
                    }
                }
            }
        }
        XCTAssertEqual(SqueezeLayout.plan(line("nothing falls the way we planned"), in: room).rows.count, 1)
        XCTAssertEqual(SqueezeLayout.plan(line("nothing falls the way we planned", loud: true), in: room).rows.count, 2)
        XCTAssertEqual(SqueezeLayout.plan(line(long), in: room).rows.count, 3)
    }

    func testAShortWordIsNoSlab() {
        let line = line("I am a bird"), high = room.wide.height
        XCTAssertLessThan(poses(line, at: line.words[0].start + 0.15)[0].box.width, high * 0.32)
        XCTAssertLessThan(poses(line, at: line.words[2].start + 0.15)[2].box.width, high)
        // What it leaves, the others have.
        XCTAssertGreaterThan(poses(line, at: line.words[0].start + 0.15)[3].box.width, high * 0.5)
        XCTAssertEqual(SqueezeLayout.fill([1, 1, 2], most: [10, 100, 100], in: 100), [10, 30, 60])
        XCTAssertEqual(SqueezeLayout.fill([1, 1], most: [10, 20], in: 100), [10, 20])
    }

    func testALineTimedAsOneStandsWhole() {
        let line = line("paper boats on a river made of glass", together: true)
        XCTAssertFalse(line.timed)
        let all = poses(line, at: line.start)
        XCTAssertEqual(all, poses(line, at: line.start + 2.9))
        XCTAssertTrue(all.allSatisfy { $0.opacity == 1 && $0.open == 0 })
    }

    func testSquareCharactersStandInAColumnWhileAnotherWordIsSung() {
        let line = line("夜空を 泳ぐ 紙の 舟", beat: 0.6), sung = poses(line, at: line.words[1].start + 0.25)
        XCTAssertGreaterThan(sung[0].stands, 0.95); XCTAssertLessThan(sung[1].stands, 0.05)
        XCTAssertGreaterThan(sung[0].box.height, sung[0].box.width * 2)
        XCTAssertEqual(sung[0].box.minY, sung[1].box.minY)
    }

    /// It ends as it was sung: the last word keeps the room, and the line is not shown once more.
    func testTheLastWordKeepsTheRoom() {
        let line = line("nothing falls the way we planned", beat: 0.5), sung = poses(line, at: line.end - 0.05), after = poses(line, at: line.end + 0.9)
        XCTAssertEqual(after.last!.box.width, after.map(\.box.width).max()!); XCTAssertGreaterThan(after.last!.box.width, sung.last!.box.width * 0.9)
    }

    /// The stage stands at the newest word's onset, however close the words.
    func testReduceMotionStepsFromWordToWord() {
        for beat in [0.4, 0.17, 0.09] {
            let line = line("nothing falls the way", beat: beat)
            for word in line.words {
                let all = poses(line, at: word.start + 0.01, still: true)
                XCTAssertEqual(all.map(\.open), line.words.map { $0.id == word.id ? 1 : 0 }, "\(word.text) at \(beat)")
                XCTAssertEqual(all, poses(line, at: word.start + beat - 0.01, still: true))
            }
        }
    }

    /// A held word goes on opening, but too slowly to be seen to move.
    func testAWordStandsStillWhileItIsRead() {
        for (beat, loud) in [(1.7, true), (1.7, false), (0.8, false)] {
            let line = line("neon dreams burning slow", beat: beat, loud: loud), word = line.words[2]
            var last: CGRect?
            for time in stride(from: word.start + 0.28, to: word.start + beat - 0.15, by: 1.0 / 120) {
                let box = poses(line, at: time)[2].box
                if let last { XCTAssertLessThan(max(abs(box.minX - last.minX), abs(box.maxX - last.maxX), abs(box.minY - last.minY), abs(box.maxY - last.maxY)), 1, "\(time)") }
                last = box
            }
        }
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

    /// In the foot of its word's cell, from side to side of it, and large while it is sung.
    func testAReadingIsPressedDownByItsWordAndOpensWithIt() {
        for line in read {
            let plan = SqueezeLayout.plan(line, in: room)
            for word in line.words {
                let all = poses(line, at: word.start + 0.2), parts = SqueezeLayout.parted(all, in: plan)
                for (pose, part) in zip(all, parts) {
                    guard let reading = part.reading else { XCTFail("\(line.words[pose.index].text) has a reading"); continue }
                    XCTAssertTrue(pose.box.insetBy(dx: -0.01, dy: -0.01).contains(reading)); XCTAssertLessThan(part.word.maxY, reading.minY + 0.01)
                    XCTAssertEqual(reading.width, pose.box.width, accuracy: 0.01); XCTAssertGreaterThan(part.word.height, pose.box.height * 0.4)
                }
                let sung = zip(all, parts).first { $0.0.index == word.id }!
                XCTAssertGreaterThan(sung.1.reading!.height, room.screen.height * 0.05, word.text)
                // Wide enough to be read, where the pressed ones are stripes.
                XCTAssertGreaterThan(sung.1.reading!.width / Double(word.reading!.count), room.wide.width * 0.02, word.text)
            }
        }
    }

    /// The other voice comes in over the lead, goes right across and presses it down; then the lead has it all again.
    func testAVoicePressesTheLeadDown() {
        let line = voiced([("paper", nil), ("boats", nil), ("don't", nil), ("sink", nil)], answer: ("oh oh", 1.8)), plan = SqueezeLayout.plan(line, in: room), strip = plan.strips[0]
        XCTAssertLessThan(strip.height, room.wide.height * 0.3)
        for time in stride(from: 1.2, to: 3.6, by: 0.05) {
            let stage = stage(line, at: time), taken = SqueezeLayout.taken(plan, at: stage), high = strip.height * SqueezeLayout.given(strip, at: stage)
            for pose in poses(line, at: time) {
                XCTAssertGreaterThanOrEqual(pose.box.minY, room.wide.minY + high - 0.01, "never on it"); XCTAssertEqual(pose.box.maxY, room.wide.maxY, accuracy: 0.5)
                XCTAssertEqual(pose.box.height, room.wide.height - taken, accuracy: 0.5)
            }
        }
        XCTAssertEqual(SqueezeLayout.given(strip, at: stage(line, at: 1.5)), 0); XCTAssertGreaterThan(SqueezeLayout.given(strip, at: stage(line, at: 1.95)), 0.9); XCTAssertLessThan(SqueezeLayout.given(strip, at: stage(line, at: 3.7)), 0.02)
        let boxes = SqueezeLayout.boxes(strip, in: CGRect(x: 0, y: 0, width: 1000, height: strip.height), at: stage(line, at: 2.0))
        XCTAssertGreaterThanOrEqual(boxes[0].width, boxes[1].width); XCTAssertLessThan(boxes[0].maxX, boxes[1].minX); XCTAssertLessThanOrEqual(boxes[1].maxX, 1000.01)
    }

    func testABreakTakesTheLineAsItStoodAndEndsShut() {
        for (one, two) in [(line("hold the line until morning"), line("made of glass", from: 20.12, seed: 1)), (read[0], read[1]), (read[3], read[3])] {
            let a = SqueezeLayout.plan(one, in: room), b = SqueezeLayout.plan(two, in: room), takes = one.end + 0.6
            let stood = poses(one, at: takes)
            var last: [Int: CGRect] = [:]
            for frame in 0...Int((20 - takes) * 120) {
                let time = takes + Double(frame) / 120, falls = SqueezeLayout.falls(a, b, on: rest(time, one, two, takes: takes), voice: music(time))
                var now: [Int: CGRect] = [:]
                for fall in falls { now[fall.id] = fall.box }
                if frame == 0 {
                    XCTAssertEqual(falls.map(\.box.minX).min()!, stood.map(\.box.minX).min()!, accuracy: 12); XCTAssertEqual(falls.map(\.box.maxX).max()!, stood.map(\.box.maxX).max()!, accuracy: 12)
                }
                for (id, box) in now {
                    XCTAssertTrue(room.wide.insetBy(dx: -4, dy: -4).contains(box), "\(box) at \(time)")
                    guard let was = last[id] else { continue }
                    XCTAssertLessThan(max(abs(box.minX - was.minX), abs(box.maxX - was.maxX), abs(box.minY - was.minY), abs(box.maxY - was.maxY)), room.wide.width * 0.03, "\(id) at \(time)")
                }
                last = now
            }
            let edge = two.rightToLeft ? room.wide.maxX : room.wide.minX
            XCTAssertTrue(SqueezeLayout.falls(a, b, on: rest(19.9999, one, two, takes: takes), voice: music(19.9999)).allSatisfy { abs($0.box.midX - edge) < 1 }, "shut against the edge the next line is pulled open from")
        }
    }

    /// The opening of a song, its end, and hardly a break at all.
    func testABreakWithNothingBeforeOrAfterIt() {
        let one = line("made of glass"), two = line("paper boats", from: 20.12, seed: 1), a = SqueezeLayout.plan(one, in: room), b = SqueezeLayout.plan(two, in: room)
        XCTAssertGreaterThan(SqueezeLayout.falls(nil, b, on: rest(14, nil, two), voice: music(14)).map(\.box.maxX).max()!, room.wide.midX); XCTAssertEqual(SqueezeLayout.shut(rest(10, nil, two)), 1, "it is opened first")
        for time in [10.0, 14, 70, 600] {
            let row = SqueezeLayout.falls(a, nil, on: rest(time, one, nil, gives: .infinity), voice: music(time))
            XCTAssertFalse(row.isEmpty, "\(time)"); XCTAssertEqual(row.map(\.box.maxX).max()!, room.wide.maxX, accuracy: 12)
        }
        for time in stride(from: 10.0, to: 11.2, by: 0.05) { XCTAssertTrue(SqueezeLayout.falls(a, b, on: rest(time, one, two, gives: 11.2), voice: music(time)).allSatisfy { $0.box.width.isFinite && $0.box.height.isFinite }) }
        XCTAssertTrue(SqueezeLayout.falls(a, b, on: rest(12, one, two), voice: music(12)).allSatisfy { !$0.later }); XCTAssertTrue(SqueezeLayout.falls(a, b, on: rest(17.5, one, two), voice: music(17.5)).contains { $0.later })
    }
}
