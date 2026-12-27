import SwiftUI
import XCTest
@testable import VersoCustom

/// Register: three plates cross, fall into register as the word is sung, and
/// make one deep word that is drawn once.
@MainActor
final class RegisterLayoutTests: XCTestCase {
    private typealias Register = RegisterLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3)
    private let short = "home", seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"
    private let covers: [[Int]] = [[0xF4452F, 0x5A1E78, 0x14327A, 0x0C5C4A], [0x1F7A5C, 0xE8B23A, 0x20404A], [0xE8B23A], [0x7A4A2A, 0xC98A4B, 0x3A2A20], [0x9AD0E8, 0xF4A8C0, 0xFFF0C8], [0x202020, 0x888888, 0xEEEEEE], [0xC01028, 0x801018], [0xB8D048, 0x506010], []]

    private func show(_ line: PosterLine, before: PosterLine? = nil, after: PosterLine? = nil, comes: Double? = nil, goes: Double? = nil, early: Bool = true, still: Bool = false) -> Register.Show {
        Register.Show(Register.plan(line, in: room), before: before.map { Register.plan($0, in: room) }, after: after.map { Register.plan($0, in: room) }, comes: comes, goes: goes,
                      exit: goes.map { $0 + Register.timing.span } ?? line.end + 0.6, early: early, still: still)
    }
    /// `one` as the line after it has it, from the hand-over on.
    private func handed(_ one: PosterLine, _ two: PosterLine, goes: Double) -> Register.Show { Register.Show(Register.plan(one, in: room), after: Register.plan(two, in: room), comes: nil, goes: goes, exit: goes) }
    private func turn(_ one: PosterLine, _ two: PosterLine) -> Double { max(two.start - Register.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06)) }
    private func paints(_ cover: [Int]) -> PosterPaints {
        PosterPaints.make(cover.map { hex in Perceptual.oklab(sRGB: SIMD3(Double((hex >> 16) & 255), Double((hex >> 8) & 255), Double(hex & 255)) / 255) })
    }

    /// Whatever the cover, a word in all three inks has 7 to 1 on the paper
    /// and one in any two of them 3 to 1.
    func testTheInksReadOnThePaper() {
        let hues = stride(from: 0.0, to: 360, by: 20).map { hue -> [Int] in
            let c = Perceptual.sRGB(Perceptual.clipped(OKLab(l: 0.55, chroma: 0.14, hue: hue * .pi / 180))) * 255
            return [Int(c.x) << 16 | Int(c.y) << 8 | Int(c.z)]
        }
        for cover in covers + hues {
            let paints = paints(cover), inks = Register.inks(paints), paper = Perceptual.luminance(paints.paper)
            func contrast(_ plates: Register.Plates) -> Double { Perceptual.contrast(paper, Perceptual.luminance(sRGB: Register.mix(plates, inks))) }
            XCTAssertGreaterThanOrEqual(contrast(Register.all), 7, "\(cover)")
            for pair in [3, 5, 6] as [Register.Plates] { XCTAssertGreaterThanOrEqual(contrast(pair), 3, "\(cover) \(pair)") }
            XCTAssertEqual(Register.under(4, paints), paints.paper)
        }
    }

    /// Without paper the three are lights that add up to the word's colour,
    /// white too, or for dark letters inks that multiply to it.
    func testThePartsMakeTheColour() {
        for colour in [SIMD3(1.0, 1, 1), SIMD3(1, 0.62, 0.52), SIMD3(0.74, 0.76, 1), SIMD3(0.24, 0.15, 0.12)] {
            var light = SIMD3<Double>(), ink = SIMD3<Double>(repeating: 1)
            for plate in 0..<3 {
                light += Register.part(plate, of: colour, dark: false); ink *= Register.part(plate, of: colour, dark: true)
                XCTAssertLessThanOrEqual(Register.part(plate, of: colour, dark: false, off: 1).max(), 1)
            }
            for c in 0..<3 { XCTAssertEqual(light[c], colour[c], accuracy: 1e-9); XCTAssertEqual(ink[c], colour[c], accuracy: 1e-9) }
        }
    }

    /// A tenth of a second on, the sung word is in register: home, drawn
    /// once, inside the room and on nothing else that stands.
    func testTheSungWordIsInRegisterWithinATenthOfASecond() {
        for (text, beat, loud) in [(short, 0.4, false), (seven, 0.4, false), (seven, 0.33, true), (seven, 0.6, false), (long, 0.28, false), (long, 0.17, false), ("夜空を 泳ぐ 紙の 舟", 0.5, false), ("incomprehensibilities I", 0.6, false)] {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), area = room.wide.insetBy(dx: -1, dy: -1)
            for early in [true, false] {
                let show = show(line, early: early)
                for word in line.words {
                    let t = word.start + 0.1
                    guard let act = show.acts.first(where: { act in show.shows(act, at: t) && act.stop.spots.contains { $0.word.id == word.id } }) else { XCTFail("\(text): \(word.id) is not there"); continue }
                    let i = act.stop.spots.firstIndex { $0.word.id == word.id }!, own = show.prints(act, at: t, each: true).filter { $0.spot == i }
                    XCTAssertEqual(own.count, 1, "\(text) at \(beat), \(word.id): the three are one"); XCTAssertEqual(own.first?.place, .identity); XCTAssertEqual(own.first?.opacity, 1)
                    XCTAssertTrue(area.contains(act.stop.spots[i].box), "\(text): \(word.id) is in the room")
                }
            }
            let plan = Register.plan(line, in: room)
            for stop in plan.stops + (plan.whole.map { [$0] } ?? []) {
                XCTAssertGreaterThan(max(stop.box.width / room.block.width, stop.box.height / room.block.height), 0.9, "\(text) fills the room")
                for a in stop.spots { for b in stop.spots where a.word.id != b.word.id && a.box.intersects(b.box) {
                    // Rows close up between one another's letters, and never touch.
                    for letter in a.type.letters { for contour in letter.outline { for point in contour {
                        XCTAssertFalse(b.path.contains(CGPoint(x: a.at.x + (point.x + letter.x) * a.size, y: a.at.y + point.y * a.size)), "\(a.word.text) on \(b.word.text)")
                    } } }
                } }
            }
        }
    }

    /// Few fills: one to a word that stands, four at most to a whole line, and
    /// three plates to each of two words while the stage turns.
    func testAWordThatStandsIsDrawnOnce() {
        let line = PosterStageTests.line(seven, beat: 0.6), show = show(line)
        for t in stride(from: line.start, to: line.end + 1.8, by: 1.0 / 60) { XCTAssertLessThanOrEqual(show.acts.reduce(0) { $0 + show.prints($1, at: t, each: false).count }, 6, "at \(t)") }
        for word in line.words { XCTAssertEqual(show.acts.flatMap { show.prints($0, at: word.start + 0.1, each: false) }.map(\.plates), [Register.all]) }
        let whole = Register.plan(line, in: room).whole!
        XCTAssertLessThanOrEqual(whole.rests.count, 4); XCTAssertEqual(whole.spots.last?.plates, Register.all)
        XCTAssertTrue(whole.spots.dropLast().allSatisfy { $0.plates.nonzeroBitCount == 2 })
        for (a, b) in zip(whole.spots, whole.spots.dropFirst()) { XCTAssertNotEqual(a.plates, b.plates) }
    }

    /// Letters cross the picture one word in a second or so; a line that is
    /// quick all through comes as one and stands.
    func testQuickWordsOnlySlip() {
        for beat in [0.25, 0.28, 0.33, 0.36, 0.45, 0.6] {
            let line = PosterStageTests.line(long, beat: beat), plan = Register.plan(line, in: room), show = show(line)
            XCTAssertEqual(Register.stops(line).flatMap { Array($0) }, Array(line.words.indices))
            let far = plan.stops.indices.filter { show.acts[$0].comes.from > Register.slips + 1e-9 }.map { plan.stops[$0].spots[0].word.start }
            XCTAssertGreaterThan(far.count, 1)
            for (a, b) in zip(far, far.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 1.2 - 1e-9, "at \(beat)") }
            if beat < 0.345 { for (a, b) in zip(plan.stops, plan.stops.dropFirst()) { XCTAssertGreaterThanOrEqual(b.spots[0].word.start - a.spots[0].word.start, 0.49, "at \(beat)") } }
        }
        // They are in register together, and nothing in them moves again word by word (the owner, 27 Dec 2026).
        let quick = Register.plan(PosterStageTests.line(long, beat: 0.17), in: room), show = show(quick.line), act = show.acts[0]
        XCTAssertEqual(quick.stops.count, 1); XCTAssertNil(quick.whole); XCTAssertGreaterThan(quick.stops[0].spots.count, 4)
        XCTAssertLessThan(act.comes.ends, quick.line.words[1].start)
        for t in stride(from: act.comes.ends, to: quick.line.words.last!.start, by: 1.0 / 60) {
            let words = show.prints(act, at: t, each: true)
            XCTAssertEqual(words.compactMap(\.spot), Array(quick.stops[0].spots.indices), "each once, at \(t)")
            XCTAssertTrue(words.allSatisfy { $0.place.isIdentity && $0.plates == Register.all }, "in register at \(t)")
            XCTAssertTrue(show.prints(act, at: t, each: false).allSatisfy(\.place.isIdentity))
        }
    }

    /// 120 frames a second through a line and into the next, which prints both
    /// from the hand-over on: nothing jumps, and nothing is suddenly there or
    /// gone but out of the picture or too pale to see.
    func testNothingJumpsThroughALineAndAHandOver() {
        for (beat, wait) in [(0.36, 2.6), (0.36, 0.6), (0.17, 0.12), (0.7, 0.7), (0.33, 0.1)] {
            let one = PosterStageTests.line(seven, beat: beat), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1), goes = turn(one, two)
            let a = show(one, after: two, goes: goes), old = handed(one, two, goes: goes), b = show(two, before: one, comes: goes)
            func there(_ one: (box: CGRect, ink: Double)) -> Bool { one.ink > 0.12 && one.box.insetBy(dx: 6, dy: 6).intersects(room.screen) }
            var last: [String: (box: CGRect, ink: Double)] = [:]
            for frame in 0..<Int((two.end + 1.2 - one.start) * 120) {
                let t = one.start + 0.12 + Double(frame) / 120
                var seen: [String: (box: CGRect, ink: Double)] = [:]
                for (name, show) in t < goes ? [("a", a)] : [("a", old), ("b", b)] {
                    for (index, act) in show.acts.enumerated() { for print in show.prints(act, at: t, each: true) {
                        for plate in 0..<3 where print.plates.nonzeroBitCount > 1 || print.plates == 1 << plate { seen["\(name)\(index) \(print.spot!) \(plate)"] = (print.box.applying(print.place), print.opacity) }
                    } }
                }
                for (key, now) in seen {
                    guard let was = last[key] else { if frame > 0 { XCTAssertFalse(there(now), "\(key) is suddenly there at \(t)") }; continue }
                    guard there(now) || there(was) else { continue }
                    XCTAssertLessThan(max(abs(now.box.midX - was.box.midX), abs(now.box.midY - was.box.midY)), 150, "\(key) at \(t)")
                    XCTAssertLessThan(abs(now.ink - was.ink), 0.3, "\(key) at \(t)"); XCTAssertEqual(now.box.width / was.box.width, 1, accuracy: 0.06, "\(key) at \(t)")
                }
                for (key, was) in last where seen[key] == nil { XCTAssertFalse(there(was), "\(key) is suddenly gone at \(t)") }
                last = seen
            }
        }
    }

    func testALineTimedAsOneStandsWhole() {
        let words = "paper boats on a river made of glass".split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 1, end: 4) }
        let line = PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: false), show = show(line)
        XCTAssertFalse(line.timed); XCTAssertEqual(show.acts.count, 1)
        for t in [1.1, 2, 3.9] {
            let now = show.prints(show.acts[0], at: t, each: true)
            XCTAssertEqual(now.compactMap(\.spot), Array(line.words.indices)); XCTAssertTrue(now.allSatisfy { $0.place == .identity && $0.opacity == 1 && room.wide.contains($0.box) })
        }
    }

    /// Reduce Motion: only where things stand, from one word to the next.
    func testReduceMotionOnlySteps() {
        for beat in [0.4, 0.17] {
            let line = PosterStageTests.line(seven, beat: beat), show = show(line, still: true)
            for word in line.words {
                let t = word.start + 0.01, shown = show.acts.filter { show.shows($0, at: t) }
                XCTAssertEqual(shown.count, 1); XCTAssertTrue(shown[0].stop.spots.contains { $0.word.id == word.id })
                for print in show.prints(shown[0], at: t, each: true) {
                    XCTAssertEqual(print.place, .identity); XCTAssertEqual(print.opacity, 1)
                }
            }
        }
    }

    /// The paper comes up from the foot, covers all of the screen while it is
    /// there, and goes on out at the top; a line nothing hands the stage to has
    /// its plates on it no earlier than the ground can draw them.
    func testThePaperIsASheet() {
        let picture = room.picture
        XCTAssertEqual(Register.sheet(1, leaving: false, picture), picture); XCTAssertEqual(Register.sheet(1, leaving: true, picture), picture)
        XCTAssertEqual(Register.sheet(0, leaving: false, picture).height, 0); XCTAssertEqual(Register.sheet(0, leaving: true, picture).height, 0)
        var last = 0.0
        for frame in 0...90 {
            let here = Double(frame) / 90, comes = Register.sheet(here, leaving: false, picture), goes = Register.sheet(here, leaving: true, picture)
            XCTAssertEqual(comes.maxY, picture.maxY, accuracy: 1e-9); XCTAssertEqual(goes.minY, picture.minY, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(comes.height, last); XCTAssertLessThan(comes.height - last, picture.height * 0.02); last = comes.height
        }
        let plan = Register.plan(PosterStageTests.line(seven, from: 10), in: room), alone = Register.turn(plan, 0, comes: nil, last: nil, early: true)
        XCTAssertGreaterThanOrEqual(alone.start, 10 - 0.30); XCTAssertGreaterThan(alone.from, 0.5)
        // Without a ground nothing is drawn before a moment ahead of the word: it comes up a little way off.
        let bare = Register.turn(plan, 0, comes: nil, last: nil, early: false)
        XCTAssertGreaterThanOrEqual(bare.start, 10 - 0.04 - 1e-9); XCTAssertEqual(bare.from, Register.slips, accuracy: 1e-9)
    }

    func testOtherScripts() {
        let hebrew = Register.plan(PosterStageTests.line("שלום לך עיר של אור"), in: room).whole!, row = hebrew.spots.filter { $0.row == 0 }
        if row.count > 1 { XCTAssertGreaterThan(row[0].box.midX, row[1].box.midX) }
        let ems = Register.plan(PosterStageTests.line("ガラスの 川は どこへ 行く"), in: room).whole!.spots.map(\.size)
        XCTAssertLessThanOrEqual(ems.max()! / ems.min()!, 1.41)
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

    /// A reading is printed with its word: right under it, clear of every letter
    /// of it, and large enough to sing from.
    func testAReadingIsClosedUpToItsWord() {
        for text in Self.read { for loud in [false, true] {
            let line = voices(text, loud: loud), plan = Register.plan(line, in: room), area = room.wide.insetBy(dx: -1, dy: -1)
            for (stop, whole) in plan.stops.map({ ($0, false) }) + (plan.whole.map { [($0, true)] } ?? []) { for spot in stop.spots {
                guard let reading = spot.reading else { XCTFail(spot.word.text); continue }
                let own = spot.path.boundingRect, box = reading.boundingRect
                XCTAssertTrue(area.contains(box)); XCTAssertGreaterThan(box.midY, own.maxY - 0.1 * own.height); XCTAssertEqual(box.midX, own.midX, accuracy: 3); XCTAssertLessThan(box.height, 0.75 * own.height)
                if !whole { XCTAssertGreaterThan(box.height, 0.026 * room.screen.height, "\(spot.word.text) can be sung from") }
                for letter in spot.type.letters[spot.said...] { for contour in letter.outline { for point in contour {
                    let p = CGPoint(x: spot.at.x + (point.x + letter.x) * spot.size, y: spot.at.y + point.y * spot.size)
                    XCTAssertFalse(spot.path.contains(p), "\(spot.word.text): its reading is on it")
                    for other in stop.spots where other.word.id != spot.word.id && other.box.contains(p) { XCTAssertFalse(other.path.contains(p) || other.reading?.contains(p) == true, "\(spot.word.text) on \(other.word.text)") }
                } } }
            } }
        } }
    }

    /// The other voice comes on two plates from both sides, never on the lead,
    /// closes as it is sung but for a hair, and goes on out of the picture.
    func testAnAnswerIsTwoPlatesThatMeet() {
        for text in Self.answered {
            let line = voices(text), plan = Register.plan(line, in: room)
            XCTAssertEqual(plan.answers.count, line.answers.count)
            for one in plan.answers {
                func prints(_ t: Double) -> [Register.Print] { Register.prints(one, of: plan, at: t, until: .infinity, paper: false, still: false) }
                for stop in plan.stops + (plan.whole.map { [$0] } ?? []) { for spot in stop.spots {
                    XCTAssertFalse(spot.box.insetBy(dx: 1, dy: 1).intersects(one.box), "\(text): on \(spot.word.text)")
                    if stop.spots.count == 1 { XCTAssertGreaterThan(spot.path.boundingRect.height, one.box.height * 1.4, "it is not the lead") }
                } }
                XCTAssertTrue(room.wide.insetBy(dx: -1, dy: -1).contains(one.box)); XCTAssertGreaterThan(one.box.height, 0.026 * room.screen.height)
                XCTAssertTrue(prints(one.answer.start - 0.4).isEmpty)
                let early = prints(one.answer.start - 0.33)
                XCTAssertTrue(early.contains { $0.box.applying($0.place).maxX < room.screen.midX } && early.contains { $0.box.applying($0.place).minX > room.screen.midX }, "from both sides")
                for (i, spot) in one.spots.enumerated() {
                    let sung = prints(spot.word.start + 0.12).filter { $0.spot == i }
                    XCTAssertEqual(sung.count, 2); XCTAssertEqual(sung.reduce(0) { $0 | $1.plates }, Register.all); XCTAssertTrue(sung.allSatisfy { $0.place.ty == 0 })
                    for print in sung where spot.word.start + 0.12 > one.answer.start - 0.36 + Register.meets { XCTAssertEqual(abs(print.place.tx), Register.astray * one.slip, accuracy: 0.5) }
                }
                for print in prints(one.answer.end + 0.32 + Register.meets - 0.005) { XCTAssertFalse(print.box.applying(print.place).intersects(room.screen), "out") }
                XCTAssertTrue(prints(one.answer.end + 0.32 + Register.meets).isEmpty)
            }
        }
    }

    /// A break starts with the plates in register on what stood, never jumps, and
    /// has them all off the picture as the next line comes; with nothing before it
    /// or after it too.
    func testABreakTakesThePlatesApart() {
        for (name, before, after, takes, gives) in breaks() {
            let mine = before.map { Register.plan($0, in: Self.break_) }, next = after.map { Register.plan($0, in: Self.break_) }, screen = Self.break_.screen
            func show(_ t: Double) -> Register.Interlude { Register.Interlude(mine, next, rest(before, after, at: t, takes: takes, gives: gives)) }
            /// What of a leaf's letters is in the picture, each where it is.
            func boxes(_ leaf: Register.Interlude.Leaf, _ show: Register.Interlude) -> [Int: CGRect] {
                Dictionary(uniqueKeysWithValues: show.sheets[leaf.sheet].stop.letters.enumerated().filter { leaf.only == nil || leaf.only == $0.offset }.map { ($0.offset, $0.element.box.applying(leaf.place($0.element.box))) }.filter { $0.1.intersects(screen) })
            }
            let first = show(takes), leaves = first.leaves()
            if mine != nil {
                XCTAssertEqual(leaves.map(\.plate), [0, 1, 2])
                for leaf in leaves { XCTAssertEqual(leaf.there, 1); XCTAssertEqual(leaf.spread, 1); XCTAssertLessThan(abs(leaf.place.a - 1) + abs(leaf.place.tx) + abs(leaf.place.ty), 0.01, name); XCTAssertEqual(first.sheets[leaf.sheet].plan.line, before) }
            } else { XCTAssertTrue(leaves.isEmpty) }
            var last: [Int: (boxes: [Int: CGRect], there: Double)] = [:], most = 0
            let end = min(gives, takes + 45)
            for frame in 0..<Int((end - takes) * 120) {
                let show = show(takes + Double(frame) / 120)
                var now: [Int: (boxes: [Int: CGRect], there: Double)] = [:]
                for leaf in show.leaves() where leaf.there > 0.02 {
                    let own = boxes(leaf, show), key = leaf.plate * 10 + leaf.sheet
                    most = max(most, own.count)
                    XCTAssertTrue(own.values.allSatisfy { $0.origin.x.isFinite && $0.width.isFinite }, name); XCTAssertTrue(leaf.there <= 1.0001)
                    now[key] = (own.merging(now[key]?.boxes ?? [:]) { one, _ in one }, leaf.there)
                    guard let was = last[key], leaf.there > 0.1 else { continue }
                    for (i, box) in own { if let old = was.boxes[i] { XCTAssertLessThan(hypot(box.midX - old.midX, box.midY - old.midY), 0.09 * screen.width, "\(name): plate \(leaf.plate) at \(Double(frame) / 120)") } }
                }
                last = now
            }
            XCTAssertGreaterThan(most, 0, name)
            if gives.isFinite { let last = show(gives - 0.001); XCTAssertTrue(last.leaves().allSatisfy { $0.there < 0.02 || boxes($0, last).isEmpty }, "\(name): the stage is empty") }
        }
    }

    func testABreakUnderReduceMotionOnlyPales() {
        let one = voices("paper boats made of glass", seed: 1), plan = Register.plan(one, in: Self.break_), takes = one.end + 0.6
        func leaves(_ t: Double) -> [Register.Interlude.Leaf] { Register.Interlude(plan, nil, rest(one, nil, at: t, takes: takes, gives: takes + 10, still: true)).leaves() }
        for t in [0.0, 1, 5, 9.5] { XCTAssertTrue(leaves(takes + t).allSatisfy { $0.place.isIdentity && $0.spread == 1 }) }
        XCTAssertEqual(leaves(takes)[0].there, 1, accuracy: 0.01); XCTAssertLessThan(leaves(takes + 5)[0].there, 0.6); XCTAssertLessThan(leaves(takes + 9.99)[0].there, 0.02)
    }
}
