import SwiftUI
import XCTest
@testable import VersoCustom

/// Swell: a block of type that keeps its size while the sung word takes the room in it.
@MainActor
final class SwellLayoutTests: XCTestCase {
    private typealias Plan = SwellLayout.Plan
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 86.4)
    private let sixteen = "somewhere under the ordinary noise of all these mornings I still remember what you told me"

    private func line(_ text: String, from start: Double = 1, beat: Double = 0.4, seed: Int = 0, loud: Bool = false) -> PosterLine {
        PosterStageTests.line(text, from: start, beat: beat, seed: seed, loud: loud)
    }

    /// Lines one after another as the stage has them: each one's view at a moment.
    @MainActor private struct Song {
        let lines: [PosterLine], room: PosterRoom
        func hand(_ index: Int) -> Double? {
            guard lines.indices.contains(index), lines.indices.contains(index + 1) else { return nil }
            return SwellLayout.timing.handover(.init(boundary: .init(lastOnset: lines[index].words.last!.start, nextOnset: lines[index + 1].start), laterStart: lines[index + 1].start))
        }
        func stage(_ index: Int, at time: Double, tiles: Bool = false, still: Bool = false) -> PosterStage {
            let comes = hand(index - 1), goes = hand(index)
            return PosterStage(time: time, line: lines[index], before: comes.map { _ in lines[index - 1] }, after: goes.map { _ in lines[index + 1] }, comes: comes, goes: goes,
                               exitStart: goes.map { $0 + SwellLayout.timing.span } ?? lines[index].end + 0.6, room: room, reduceMotion: still, tiles: tiles)
        }
        func poses(_ index: Int, at time: Double, tiles: Bool = false, still: Bool = false) -> [SwellLayout.Pose] {
            let stage = stage(index, at: time, tiles: tiles, still: still)
            func plan(_ line: PosterLine) -> SwellLayout.Plan { PosterPlans.plan(SwellLayout.self, line, in: room) }
            return SwellLayout.poses(plan(lines[index]), before: stage.before.map(plan), after: stage.after.map(plan), on: stage)
        }
    }

    /// The word being sung is there, whole, taller than every other row and
    /// wider than at rest, from a tenth of a second after its onset.
    func testTheSungWordHasTheRoom() {
        for beat in [0.17, 0.4] {
            let song = Song(lines: [line("nothing falls the way we planned", beat: beat), line("paper boats on a river made of glass", from: 1 + 6 * beat + 0.12, beat: beat, seed: 1)], room: room)
            for (index, line) in song.lines.enumerated() {
                let plan = SwellLayout.plan(line, in: room)
                for word in line.words {
                    let poses = song.poses(index, at: word.start + 0.1), row = plan.rows.first { $0.words.contains(word.id) }!
                    XCTAssertGreaterThan(poses[word.id].opacity, 0.95, word.text)
                    XCTAssertGreaterThan(poses[word.id].cell.height, 90, word.text)
                    for other in line.words.indices where !row.words.contains(other) { XCTAssertGreaterThan(poses[word.id].cell.height, poses[other].cell.height * 1.3, "\(word.text) over \(line.words[other].text)") }
                    XCTAssertGreaterThan(poses[word.id].weight, 800); XCTAssertTrue(line.words.indices.allSatisfy { $0 == word.id || poses[$0].weight < poses[word.id].weight })
                }
            }
        }
    }

    /// One block: its rows fill it from top to foot and from edge to edge at
    /// any moment of the line, however the room in it is shared out.
    func testTheBlockKeepsItsSize() {
        for text in ["go", "why? oh no!", "every street light knows your name again", sixteen] {
            let song = Song(lines: [line(text)], room: room), block = SwellLayout.plan(song.lines[0], in: room).block
            for time in stride(from: 1.1, to: song.lines[0].end + 0.5, by: 0.05) {
                let poses = song.poses(0, at: time), all = poses.dropFirst().reduce(poses[0].cell) { $0.union($1.cell) }
                XCTAssertEqual(all.minY, block.minY, accuracy: 0.01); XCTAssertEqual(all.maxY, block.maxY, accuracy: 0.01)
                XCTAssertEqual(all.minX, block.minX, accuracy: 0.01); XCTAssertEqual(all.maxX, block.maxX, accuracy: 0.01)
                XCTAssertTrue(CGRect(origin: .zero, size: room.stage).contains(all), text)
                for (index, pose) in poses.enumerated() { for other in poses[(index + 1)...] { XCTAssertFalse(pose.cell.insetBy(dx: 0.01, dy: 0.01).intersects(other.cell), "\(text) at \(time)") } }
            }
        }
    }

    /// Both views of a turn have the block from one plan of it: the old rows
    /// end where the new ones begin, frame by frame, and nothing jumps.
    func testTheTurnIsOneMoveAndNothingJumps() {
        let song = Song(lines: [line("nothing falls the way we planned"), line("neon dreams burning slow", from: 3.8, seed: 1, loud: true), line("oh no", from: 5.7, seed: 2)], room: room)
        for (step, most) in [(1.0 / 120, 0.065), (1.0 / 2000, 0.005)] {
            for index in song.lines.indices {
                let from = song.hand(index - 1) ?? 0.97, to = song.hand(index).map { $0 + SwellLayout.timing.span } ?? 7
                var last: [SwellLayout.Pose]?
                for time in stride(from: from, to: to, by: step) {
                    let now = song.poses(index, at: time)
                    if let last { for (a, b) in zip(last, now) {
                        XCTAssertLessThan(max(abs(a.cell.minY - b.cell.minY), abs(a.cell.maxY - b.cell.maxY)), room.stage.height * most, "at \(time)")
                        XCTAssertLessThan(max(abs(a.cell.minX - b.cell.minX), abs(a.cell.maxX - b.cell.maxX)), room.stage.width * most, "at \(time)")
                        XCTAssertLessThan(abs(a.weight - b.weight), 1000 * most * 2.5); XCTAssertLessThan(abs(a.opacity - b.opacity), most * 4)
                    } }
                    last = now
                }
            }
        }
        for index in 0...1 {
            let turn = song.hand(index)!
            for time in stride(from: turn, to: turn + 0.9, by: 1.0 / 120) {
                let old = song.poses(index, at: time), new = song.poses(index + 1, at: time)
                let foot = old.map(\.cell.maxY).max()!, top = new.map(\.cell.minY).min()!
                XCTAssertGreaterThanOrEqual(top, foot - 0.01); XCTAssertLessThan(top - foot, 17, "at \(time)")
            }
        }
    }

    /// A word of a third of a second between two lines: three lines are up,
    /// and none is over another while it can be seen.
    func testAQuickWordBetweenTwoLines() {
        let song = Song(lines: [line("nothing falls the way"), line("go", from: 2.7, beat: 0.3, seed: 1), line("paper boats on glass", from: 3.0, seed: 2)], room: room)
        for time in stride(from: song.hand(1)!, to: 4, by: 1.0 / 120) {
            let views = song.lines.indices.map { song.poses($0, at: time) }
            for (upper, lower) in [(0, 1), (1, 2), (0, 2)] {
                guard views[upper].contains(where: { $0.opacity > 0.05 }), views[lower].contains(where: { $0.opacity > 0.05 }) else { continue }
                XCTAssertLessThan(views[upper].map(\.cell.maxY).max()! - views[lower].map(\.cell.minY).min()!, 6, "lines \(upper) and \(lower) at \(time)")
            }
        }
        XCTAssertGreaterThan(song.poses(1, at: 2.8)[0].cell.height, room.stage.height * 0.6); XCTAssertGreaterThan(song.poses(1, at: 2.8)[0].opacity, 0.95)
    }

    /// A line timed as one stands whole: rows as tall as each other, all in one weight, and still.
    func testALineTimedAsOneStandsWhole() {
        let runs = StageRun.make("paper boats on a river made of glass".split(separator: " ").map { .init(text: String($0), start: 1, end: 4) }, glue: [Bool](repeating: false, count: 8))
        let song = Song(lines: [PosterLine(runs: runs, seed: 0, loud: false)], room: room), first = song.poses(0, at: 1.1)
        XCTAssertGreaterThan(SwellLayout.plan(song.lines[0], in: room).rows.count, 1)
        XCTAssertTrue(first.allSatisfy { $0.opacity > 0.99 && abs($0.cell.height - first[0].cell.height) < 0.01 && $0.weight == first[0].weight })
        for time in stride(from: 1.1, to: 4.5, by: 0.2) { XCTAssertEqual(song.poses(0, at: time), first) }
    }

    /// Long lines get more rows, a word alone gets one, and accents and tails have room of their own.
    func testRowsSuitTheLine() {
        func rows(_ text: String) -> Int { SwellLayout.plan(line(text), in: room).rows.count }
        XCTAssertEqual(rows("home"), 1); XCTAssertEqual(rows("nothing falls the way we planned"), 3); XCTAssertGreaterThan(rows(sixteen), 4)
        XCTAssertGreaterThan(SwellLayout.plan(line("neon dreams burning slow", loud: true), in: room).block.width, SwellLayout.plan(line("neon dreams burning slow"), in: room).block.width)
        let plain = SwellLayout.plan(line("ete"), in: room).rows[0].tops[.flows]!, accented = SwellLayout.plan(line("été"), in: room).rows[0].tops[.flows]!
        XCTAssertGreaterThan(accented.x, plain.x + 0.1); XCTAssertGreaterThan(SwellLayout.plan(line("ça"), in: room).rows[0].tops[.flows]!.y, 0.1)
    }

    /// Characters stay square to a quarter and are never spread so far that they read downwards; Arabic is not taken apart, and runs from the right.
    func testOtherScriptsKeepTheirShape() {
        let song = Song(lines: [line("夜空を 泳ぐ 紙の 舟", beat: 0.5)], room: room), plan = SwellLayout.plan(song.lines[0], in: room)
        for time in stride(from: 1.1, to: 3.4, by: 0.05) {
            for (word, pose) in zip(plan.words, song.poses(0, at: time)) {
                let tall = pose.cell.height / plan.rows.first { $0.words.contains(word.word.id) }!.tops[.square]!.sum(), wide = (pose.cell.width - pose.apart * Double(word.pieces - 1)) / word.base
                XCTAssertGreaterThan(wide / tall, 0.74); XCTAssertLessThan(wide / tall, 1.01); XCTAssertLessThan(pose.apart, tall)
            }
        }
        let right = Song(lines: [line("שלום לך עיר של אור")], room: room), set = SwellLayout.plan(right.lines[0], in: room), poses = right.poses(0, at: 1.5)
        XCTAssertTrue(set.words.allSatisfy { $0.pieces == 1 })
        for row in set.rows { for index in row.words.dropFirst() { XCTAssertLessThan(poses[index].cell.maxX, poses[index - 1].cell.minX) } }
    }

    /// Reduce Motion: each step is a finished picture.
    func testReduceMotionSteps() {
        let song = Song(lines: [line("nothing falls the way we planned")], room: room)
        XCTAssertEqual(song.poses(0, at: 1.41, still: true), song.poses(0, at: 1.65, still: true))
        XCTAssertNotEqual(song.poses(0, at: 1.41, still: true), song.poses(0, at: 1.81, still: true))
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

    /// Beside its word or under it, clear of every word, in the block, and large while it is sung.
    func testAReadingHasWhatItsWordLeavesOfTheRow() {
        for line in read {
            let plan = SwellLayout.plan(line, in: room), song = Song(lines: [line], room: room)
            for word in line.words {
                for time in [word.start + 0.15, word.start + 0.40] {
                    let poses = song.poses(0, at: time), cells = poses.compactMap { [$0.beside, $0.under].compactMap { $0 }.max { $0.height * $0.width < $1.height * $1.width } }
                    XCTAssertEqual(cells.count, line.words.count, word.text)
                    XCTAssertGreaterThan(cells[word.id].height, room.screen.height * 0.026, "\(word.text) at \(time)")
                    for (index, cell) in cells.enumerated() {
                        XCTAssertTrue(plan.block.insetBy(dx: -1, dy: -1).contains(cell), "\(line.words[index].text) \(cell)")
                        for pose in poses { XCTAssertFalse(pose.cell.insetBy(dx: 0.5, dy: 0.5).intersects(cell.insetBy(dx: 0.5, dy: 0.5)), "\(line.words[index].text) at \(time)") }
                    }
                }
            }
        }
    }

    /// The other voice has a strip of the block while it is sung, and the lead has the rest of it.
    func testAVoiceBesideTheLead() {
        let line = voiced([("paper", nil), ("boats", nil), ("don't", nil), ("sink", nil)], answer: ("oh oh", 1.8)), plan = SwellLayout.plan(line, in: room), song = Song(lines: [line], room: room)
        XCTAssertEqual(plan.sides.count, 1)
        func given(_ time: Double) -> Double { SwellLayout.given(plan.sides[0], on: song.stage(0, at: time)) }
        XCTAssertEqual(given(1.5), 0); XCTAssertGreaterThan(given(1.95), 0.9); XCTAssertGreaterThan(given(2.6), 0.95); XCTAssertLessThan(given(3.6), 0.03)
        for time in stride(from: 1.6, to: 3.6, by: 0.05) {
            let taken = SwellLayout.taken(plan, on: song.stage(0, at: time))
            for pose in song.poses(0, at: time) { XCTAssertLessThanOrEqual(pose.cell.maxX, plan.block.maxX - taken + 0.5) }
        }
        // As long as the lead is tall, and narrower; its sung word has the room in it.
        XCTAssertEqual(plan.sides[0].block.width, plan.block.height, accuracy: 0.01); XCTAssertLessThan(plan.sides[0].block.height, plan.block.width * 0.3)
        for word in plan.sides[0].words {
            let poses = SwellLayout.poses(plan.sides[0], on: song.stage(0, at: word.word.start + 0.2)), sung = poses[word.word.id]
            XCTAssertGreaterThan(sung.cell.width * sung.cell.height, poses.filter { $0 != sung }.map { $0.cell.width * $0.cell.height }.max() ?? 0)
        }
    }

    func testABreakTakesTheLineAsItStoodAndEndsPressedDown() {
        for (one, two) in [(line("hold the line until morning"), line("made of glass", from: 20.12, seed: 1)), (read[0], read[1]), (read[3], line("home", from: 20.12, seed: 1))] {
            let a = SwellLayout.plan(one, in: room), b = SwellLayout.plan(two, in: room), takes = one.end + 0.6
            let stood = Song(lines: [one], room: room).poses(0, at: takes), all = stood.dropFirst().reduce(stood[0].cell) { $0.union($1.cell).union($1.beside ?? $1.cell) }.union(stood[0].beside ?? stood[0].cell)
            var last: [Int: CGRect] = [:]
            for frame in 0...Int((20 - takes) * 120) {
                let time = takes + Double(frame) / 120, folds = SwellLayout.folds(a, b, on: rest(time, one, two, takes: takes), voice: music(time))
                var now: [Int: CGRect] = [:]
                for fold in folds { now[fold.id] = fold.cell }
                if frame == 0 {
                    let there = folds.dropFirst().reduce(folds[0].cell) { $0.union($1.cell) }
                    XCTAssertEqual(there.minX, all.minX, accuracy: 2); XCTAssertEqual(there.maxX, all.maxX, accuracy: 2); XCTAssertEqual(there.minY, all.minY, accuracy: 2); XCTAssertEqual(there.maxY, all.maxY, accuracy: 2)
                }
                for (id, cell) in now {
                    XCTAssertTrue(room.screen.contains(cell), "\(cell) at \(time)")
                    guard let was = last[id] else { continue }
                    XCTAssertLessThan(max(abs(cell.minX - was.minX), abs(cell.maxX - was.maxX), abs(cell.minY - was.minY), abs(cell.maxY - was.maxY)), room.block.width * 0.03, "\(id) at \(time)")
                }
                last = now
            }
            XCTAssertTrue(SwellLayout.folds(a, b, on: rest(19.9999, one, two, takes: takes), voice: music(19.9999)).allSatisfy { $0.cell.height < 1 && abs($0.cell.maxY - b.block.maxY) < 1 }, "flat at the foot the next line rises from")
        }
    }

    /// The opening of a song, its end, and hardly a break at all.
    func testABreakWithNothingBeforeOrAfterIt() {
        let one = line("made of glass"), two = line("paper boats", from: 20.12, seed: 1), a = SwellLayout.plan(one, in: room), b = SwellLayout.plan(two, in: room)
        XCTAssertFalse(SwellLayout.folds(nil, b, on: rest(14, nil, two), voice: music(14)).isEmpty)
        for time in [10.0, 14, 70, 600] { XCTAssertFalse(SwellLayout.folds(a, nil, on: rest(time, one, nil, gives: .infinity), voice: music(time)).isEmpty, "\(time)") }
        for time in stride(from: 10.0, to: 11.2, by: 0.05) { XCTAssertTrue(SwellLayout.folds(a, b, on: rest(time, one, two, gives: 11.2), voice: music(time)).allSatisfy { $0.cell.width.isFinite && $0.cell.height.isFinite && !$0.later }) }
        // Towards the end of a long one the next line's words come.
        XCTAssertTrue(SwellLayout.folds(a, b, on: rest(12, one, two), voice: music(12)).allSatisfy { !$0.later }); XCTAssertTrue(SwellLayout.folds(a, b, on: rest(18.5, one, two), voice: music(18.5)).contains { $0.later })
    }

    /// The music moves the letters with a weight on them, and a jump in the song does not send them flying.
    func testTheMusicHasAWeightOnIt() {
        var mass = SwellLayout.Mass()
        func rest(_ time: Double, _ level: Double) -> PosterRest { PosterRest(time: time, takes: 0, gives: 100, before: nil, after: nil, room: room, reduceMotion: false, bands: [Double](repeating: level, count: PosterRest.bandCount)) }
        mass.follow(rest(1, 0), 2.4)
        var last = mass.voice(0.5)
        for frame in 1...60 { mass.follow(rest(1 + Double(frame) / 60, 1), 2.4); let now = mass.voice(0.5); XCTAssertLessThan(now - last, 0.12); XCTAssertGreaterThanOrEqual(now, last); last = now }
        XCTAssertGreaterThan(last, 0.98); XCTAssertLessThanOrEqual(last, 1.001)
        for time in [2, 1.99] { mass.follow(rest(time, 0), 2.4); XCTAssertEqual(mass.voice(0.5), last, "the same moment twice, or on a display a little behind") }
        mass.follow(rest(40, 0.3), 2.4); XCTAssertEqual(mass.voice(0.5), 0.3, accuracy: 0.001)
    }
}
