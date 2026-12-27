import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Crossword: each word swings in on a letter it shares with the last one (`CrosswordLayout`).
@MainActor
final class CrosswordLayoutTests: XCTestCase {
    typealias Layout = CrosswordLayout
    private let room = PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88)
    private let seven = "nobody told the river where to go", sixteen = "somewhere underneath the ordinary noise of all these mornings I still remember what you told me"

    /// Words sung one after the other; one with a `_` is three times as quick, with a `~` three times as long.
    private func line(_ text: String, from start: Double = 1, beat: Double = 0.5, seed: Int = 0, loud: Bool = false, asOne: Double? = nil) -> PosterLine {
        var at = start
        let words = text.split(separator: " ").map { word -> LyricsFetcher.Word in
            let long = word.hasSuffix("_") ? beat / 3 : word.hasSuffix("~") ? beat * 3 : beat; defer { at += long }
            return LyricsFetcher.Word(text: word.filter { $0 != "_" && $0 != "~" }, start: asOne == nil ? at : start, end: asOne.map { start + $0 } ?? at + long * 0.94)
        }
        // One run a word, as written here: `make` parts a Japanese line at words of its own.
        let runs = words.compactMap { StageRun.make([$0], glue: [false]).first }.enumerated().map { (i, run) in var run = run; run.id = i; return run }
        return PosterLine(runs: runs, seed: seed, loud: loud)
    }

    private func turn(_ a: PosterLine, _ b: PosterLine) -> Double { Layout.timing.handover(.init(boundary: .init(lastOnset: a.words.last!.start, nextOnset: b.start), laterStart: b.start)) }
    private func stage(_ line: PosterLine, _ time: Double, before: PosterLine? = nil, after: PosterLine? = nil, still: Bool = false) -> PosterStage {
        PosterStage(time: time, line: line, before: before, after: after, comes: before.map { turn($0, line) }, goes: after.map { turn(line, $0) },
                    exitStart: line.end + 0.6, room: room, reduceMotion: still)
    }

    /// A word as it is seen: its letters' places, the frame of its ink, how it lies, and how much of it is there (edge on, nothing).
    private struct Seen { var places: [Layout.Place], frame: CGRect, tilt: Double, size: Double, opacity: Double }
    private func seen(_ i: Int, _ plan: Layout.Plan, _ stage: PosterStage) -> Seen {
        let now = Layout.moment(plan, on: stage), pose = Layout.pose(of: i, in: plan, at: now, on: stage), letters = plan.bars[i].letters
        let places = letters.indices.map { Layout.place(i, $0, in: plan, pose) }
        var low = PosterPoint(repeating: .infinity), high = -low
        for (place, letter) in zip(places, letters) {
            for corner in [PosterPoint(-letter.half, -letter.up), PosterPoint(letter.half, -letter.up), PosterPoint(letter.half, letter.down), PosterPoint(-letter.half, letter.down)] {
                let p = place.at + place.x * corner.x + place.y * corner.y; low = simd_min(low, p); high = simd_max(high, p)
            }
        }
        let way = places[places.count - 1].at - places[0].at
        return Seen(places: places, frame: CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y), tilt: letters.count > 1 ? atan2(way.y, way.x) : 0,
                    size: max(simd_length(places[0].x), simd_length(places[0].y)), opacity: pose.opacity * pose.opens * cos(pose.open))
    }
    /// The stage, to a hundredth of its width: a word is still settling as it is sung.
    private func inStage(_ frame: CGRect, _ note: String, line: UInt = #line) {
        XCTAssertTrue(CGRect(x: -room.reach.width, y: 0, width: room.screen.width, height: room.stage.height).insetBy(dx: 0, dy: -6).contains(frame), "\(note) \(frame)", line: line)
    }

    // MARK: The figure

    /// Two words that cross have one letter between them, and only that; and
    /// no two words touch otherwise, also with the words changed over.
    func testWordsCrossOnALetterTheyShare() throws {
        for (text, beat) in [(seven, 0.5), (sixteen, 0.5), (sixteen, 0.2), ("take me where the night trains go", 0.5), ("hold on hold on the signal's coming through", 0.4), ("it is a long way to go and I am not sure that we will be there", 0.5)] {
            let plan = Layout.plan(line(text, beat: beat), in: room)
            var crossed = 0
            for setting in [plan.level, plan.changed] where setting.places == plan.level.places || !plan.bars.contains(where: \.level) {
                XCTAssertFalse(CrosswordFigure.touches(setting, plan.bars.map { .init(from: $0.on, on: 0, mine: $0.mine, clear: 0) }), text)
                for i in plan.bars.indices.dropFirst() {
                    let bar = plan.bars[i], was = plan.bars[bar.on]
                    XCTAssertLessThan(bar.on, i)
                    if bar.under > 0 { XCTAssertFalse(was.falls || bar.falls); XCTAssertGreaterThan(setting.boxes[i].low.y, setting.boxes[bar.on].high.y); continue }
                    XCTAssertNotEqual(was.falls, bar.falls)
                    guard let mine = bar.mine else {
                        // Hung clear of it.
                        let a = setting.boxes[i - 1], b = setting.boxes[i], x = max(a.low.x, b.low.x) - min(a.high.x, b.high.x), y = max(a.low.y, b.low.y) - min(a.high.y, b.high.y)
                        XCTAssertEqual(bar.on, i - 1); XCTAssertGreaterThan(max(x, y), 0.14, "\(text): \(bar.word.text)"); continue
                    }
                    let theirs = try XCTUnwrap(was.crossed.first { $0.value == i }?.key)
                    crossed += 1
                    XCTAssertEqual(bar.letters[mine].key, was.letters[theirs].key); XCTAssertNotNil(bar.letters[mine].key)
                    XCTAssertLessThan(simd_distance(setting.places[i][mine], setting.places[bar.on][theirs]), 1e-9, text)
                    XCTAssertNotEqual(was.mine, theirs, "no letter is shared by three")
                }
            }
            XCTAssertGreaterThan(crossed, plan.bars.contains(where: \.level) ? 1 : 3, text)
        }
    }

    /// A word may cross any that is there already, not only the last one; on a
    /// quick line it stays near.
    func testAWordMayCrossAnyThatIsThere() {
        func far(_ beat: Double) -> (earlier: Int, crossing: Int) {
            var earlier = 0, crossing = 0
            for text in ["take me where the night trains go", "nobody told the river where to go", "hold the line until the morning comes around", "all the colours lean towards the sea", "somewhere underneath the ordinary noise of all these mornings"] {
                for bar in Layout.plan(line(text, beat: beat), in: room).bars.dropFirst() where bar.mine != nil { crossing += 1; if bar.on < bar.word.id - 1 { earlier += 1 } }
            }
            return (earlier, crossing)
        }
        let easy = far(0.5), quick = far(0.2)
        XCTAssertGreaterThan(easy.earlier, 5); XCTAssertGreaterThan(easy.crossing, 18, "more than half of them cross"); XCTAssertLessThan(quick.earlier, easy.earlier)
    }

    func testLettersAreComparedWithoutAccentsAndCase() {
        for text in ["été Everest", "Ñandú nada"] { XCTAssertNotNil(Layout.plan(line(text), in: room).bars[1].mine, text) }
        XCTAssertEqual(CrosswordType.letters("ÜBER")[0].key, CrosswordType.letters("uns")[0].key)
        XCTAssertNil(Layout.plan(line("why not"), in: room).bars[1].mine)
        // A word of one letter is never lost in another; nor one of two with both of them shared.
        XCTAssertNil(Layout.plan(line("I sing"), in: room).bars[1].mine); XCTAssertNil(Layout.plan(line("sing I"), in: room).bars[1].mine)
        for text in ["way we planned", "go to town", "on no one"] { let bars = Layout.plan(line(text), in: room).bars; XCTAssertFalse(bars[1].mine != nil && !bars[1].crossed.isEmpty, text) }
        // が is not か.
        XCTAssertNil(Layout.plan(line("かた がま"), in: room).bars[1].mine); XCTAssertNotNil(Layout.plan(line("空は 夜空"), in: room).bars[1].mine)
    }

    /// Words that have no letters to cross on: they hang, whole.
    func testOtherScripts() {
        for text in ["שלום עולם שלי", "مرحبا يا عالم", "🌙 over 🌊 water", "1999 was 9:15", "สวัสดี ชาวโลก", "안녕 나의 사랑", "привет мой мир", "夜空を LOVE 紙の メロディー", "…", "— a", "so \u{200D} it goes", "\u{FE0F}"] {
            for beat in [0.5, 0.18] {
                let line = line(text, beat: beat), plan = Layout.plan(line, in: room)
                XCTAssertEqual(plan.bars.count, line.words.count); XCTAssertTrue(plan.whole.zoom.isFinite && plan.whole.zoom > 0, text)
                for word in line.words where !plan.bars[word.id].letters.isEmpty { inStage(seen(word.id, plan, stage(line, word.start + 0.1)).frame, "\(text): \(word.text)") }
            }
        }
    }

    // MARK: The word being sung

    /// Whole, large and in the picture within a tenth of a second, across or down but never up, and still until the camera goes on.
    func testTheSungWordIsWholeLargeAndStill() {
        for (text, beat) in [(seven, 0.5), ("nothing falls the way we planned", 0.5), ("home", 0.5), ("take me where the night trains go", 0.5), (sixteen, 0.5), (seven, 0.34), (sixteen, 0.34), (sixteen, 0.17), (sixteen, 0.1), ("static on_ the_ radio gold_ across the bay", 0.894), ("so then_ I_ said~ take me_ home_ again_ to the river", 0.55)] {
            for loud in [false, true] {
                let line = line(text, beat: beat, loud: loud), plan = Layout.plan(line, in: room)
                for word in line.words {
                    let now = seen(word.id, plan, stage(line, word.start + 0.1)), note = "\(beat) \(word.text)"
                    if line.next(word.id) - word.start > 0.3 || beat < 0.3 { inStage(now.frame, note) }
                    XCTAssertEqual(now.tilt, plan.bars[word.id].falls && now.places.count > 1 ? .pi / 2 : 0, accuracy: 0.03, note); XCTAssertGreaterThan(now.opacity, 0.75, note)
                    XCTAssertGreaterThan(now.size * 0.705, room.stage.height * (beat > 0.3 ? 0.075 : 0.06), note)
                    guard word.id + 1 < line.words.count, line.words[word.id + 1].start - word.start > 0.4 else { continue }
                    let until = plan.stops.map(\.from).first { $0 > word.start } ?? word.end, later = seen(word.id, plan, stage(line, until))
                    if until > word.start + 0.1 { XCTAssertLessThan(simd_distance(now.places[0].at, later.places[0].at), room.stage.width * 0.03, "\(note) stands") }
                }
                for (a, b) in zip(plan.stops, plan.stops.dropFirst()) { XCTAssertGreaterThanOrEqual(b.from + 1e-9, a.from + a.span * 0.9) }
            }
        }
    }

    /// "a word should never be read down to up" (the owner, 27 Dec 2026): not while it is sung, not after, and not in a break.
    func testNoWordIsReadFromTheBottomUp() {
        for (text, beat) in [(seven, 0.5), (sixteen, 0.5), (sixteen, 0.2), ("take me where the night trains go", 0.7), ("we'll never know why you're so far away", 0.5)] {
            let line = line(text, beat: beat), plan = Layout.plan(line, in: room)
            for t in stride(from: line.start, to: line.end + 0.5, by: 0.04) {
                for i in plan.bars.indices where Layout.moment(plan, on: stage(line, t)).into[i] > 0.5 {
                    let now = seen(i, plan, stage(line, t))
                    // (On its door the one end is nearer than the other, and so a little aside.)
                    for (a, b) in zip(now.places, now.places.dropFirst()) { let on = b.at - a.at, falls = plan.bars[i].falls; XCTAssertTrue((falls ? on.y : on.x) > -0.5 && abs(falls ? on.x : on.y) < now.size * 0.5, "\(line.words[i].text) at \(t)") }
                }
            }
            for since in stride(from: 0.0, to: 40, by: 0.25) {
                let hangs = Layout.hangs(plan, Layout.mobile(plan, since: since, left: 40 - since, span: 40, from: nil, to: PosterPoint(0, 0)) { _ in 0.4 })
                for (i, word) in hangs.enumerated() { for (a, b) in zip(word, word.dropFirst()) { XCTAssertTrue(b.at.x - a.at.x > -plan.whole.zoom * 0.25 && b.at.y - a.at.y > -plan.whole.zoom * 0.35, "\(line.words[i].text) \(since) into a break") } }
            }
        }
    }

    /// "reading up to down on words with an apostrophe is real bad" (the owner, 27 Dec 2026): they go across, in a break too, and so do an answer's.
    func testAWordWithAnApostropheGoesAcross() {
        for text in ["I'm not sure what you're saying", "don't can't won't", "it isn’t what we said it's", "hold on hold on the signal's coming through", "we'll we'll we'll never know"] { for beat in [0.2, 0.5] {
            let line = line(text, beat: beat), plan = Layout.plan(line, in: room)
            XCTAssertFalse(CrosswordFigure.touches(plan.level, plan.bars.map { .init(from: $0.on, on: 0, mine: $0.mine, clear: 0) }), text)
            for (i, bar) in plan.bars.enumerated() {
                if PosterLine.hasApostrophe(bar.word.text) { XCTAssertFalse(bar.falls, bar.word.text) }
                if i > 0 { XCTAssertFalse(bar.falls && plan.bars[i - 1].falls, text) }
                inStage(seen(i, plan, stage(line, bar.word.start + 0.12)).frame, "\(text): \(bar.word.text)")
            }
            XCTAssertTrue(plan.bars.contains(where: \.falls) || line.words.allSatisfy { PosterLine.hasApostrophe($0.text) }, text)
            for since in [3.5, 5, 10, 22] { XCTAssertTrue(Layout.mobile(plan, since: since, left: 40, span: 60, from: nil, to: PosterPoint(0, 0)) { _ in 0.4 }.over.allSatisfy { $0 == 0 }) }
        } }
        let plan = Layout.plan(said("every little light leads home", answers: [(1, "don't go"), (3, "we're here")]), in: room)
        XCTAssertEqual(plan.hung.map(\.level), [true, false, true, false]); XCTAssertEqual(plan.hung.count, 4)
        for hung in plan.hung where hung.level { for station in hung.stations {
            guard let column = Layout.column(hung, in: plan, at: hung.word.start + 0.25) else { XCTFail("no column"); continue }
            let type = column.type.box, corners: [PosterPoint] = [PosterPoint(type.minX, type.minY), PosterPoint(type.maxX, type.maxY)]
            let seen: CGRect = box(corners.map { column.map($0, far: 2000) })
            XCTAssertGreaterThan(seen.width, station.cap * 1.5); XCTAssertLessThan(seen.height, station.cap * 1.5)
        } }
    }

    /// Square characters go down as a column, each upright.
    func testSquareCharactersStandInColumns() {
        let line = line("夜空を 泳ぐ 紙の 舟"), plan = Layout.plan(line, in: room)
        XCTAssertEqual(plan.bars.map(\.falls), [false, true, false, true])
        for word in line.words {
            let now = seen(word.id, plan, stage(line, word.start + 0.12))
            inStage(now.frame, word.text)
            for place in now.places { XCTAssertGreaterThan(place.x.x, 0); XCTAssertEqual(place.x.y / place.x.x, 0, accuracy: 0.02, "upright") }
            for (a, b) in zip(now.places, now.places.dropFirst()) { XCTAssertGreaterThan(plan.bars[word.id].falls ? b.at.y - a.at.y : b.at.x - a.at.x, now.size * 0.8) }
        }
    }

    /// A letter two words share is in one place for both, upright all the while the second one swings in.
    func testTheSharedLetterStandsWhileAWordSwingsIn() throws {
        let line = line("take me where the night trains go"), plan = Layout.plan(line, in: room)
        let i = try XCTUnwrap(plan.bars.indices.dropFirst().first { plan.bars[$0].mine != nil }), mine = try XCTUnwrap(plan.bars[i].mine), theirs = try XCTUnwrap(plan.bars[plan.bars[i].on].crossed.first { $0.value == i }?.key)
        for step in 0...40 {
            let stage = stage(line, plan.bars[i].from + plan.bars[i].span * Double(step) / 40), now = Layout.moment(plan, on: stage)
            guard now.into[i] > 0 else { continue }
            let new = Layout.place(i, mine, in: plan, Layout.pose(of: i, in: plan, at: now, on: stage)), old = Layout.place(plan.bars[i].on, theirs, in: plan, Layout.pose(of: plan.bars[i].on, in: plan, at: now, on: stage))
            XCTAssertLessThan(simd_distance(new.at, old.at), 0.01); XCTAssertEqual(new.x.y / new.x.x, 0, accuracy: 1e-6); XCTAssertGreaterThan(new.x.x, 0)
        }
    }

    // MARK: The whole

    /// With a short rest the camera stays with the last word: it is not sung
    /// in a figure seen from far off, nor is that thrown on for a moment.
    func testWithNoTimeForItTheLastWordStays() {
        let one = line(seven, beat: 0.2), two = line("never gonna catch me now", from: one.end + 0.9, seed: 1), plan = Layout.plan(one, in: room), last = one.words.last!
        let sung = Layout.moment(plan, on: stage(one, last.start + 0.3, after: two)), end = Layout.moment(plan, on: stage(one, turn(one, two) - 0.01, after: two))
        XCTAssertEqual(sung.eye.zoom, end.eye.zoom, accuracy: sung.eye.zoom * 0.01); XCTAssertEqual(end.shown, 0); XCTAssertGreaterThan(end.eye.zoom, plan.whole.zoom)
    }

    func testALineTimedAsOneStandsWhole() {
        let line = line(seven, asOne: 3), plan = Layout.plan(line, in: room)
        XCTAssertFalse(line.timed)
        for t in [1.1, 2, 3.5] { for i in plan.bars.indices { let now = seen(i, plan, stage(line, t)); inStage(now.frame, line.words[i].text); XCTAssertEqual(now.opacity, 1, accuracy: 0.01) } }
        XCTAssertLessThan(simd_distance(seen(2, plan, stage(line, 1.3)).places[0].at, seen(2, plan, stage(line, 3)).places[0].at), 0.01)
    }

    /// "isnt all text in a crossword right side up??" (the owner, 27 Dec 2026): down words too.
    func testEveryLetterStandsUpright() {
        for text in ["nothing falls the way we planned", "hold on hold on the signal's coming through", "running down the hallway"] {
            let line = line(text, from: 1, beat: 0.5, seed: 0), plan = Layout.plan(line, in: room)
            for t in stride(from: line.start, to: line.end + 1, by: 0.05) {
                let stage = stage(line, t), now = Layout.moment(plan, on: stage)
                for i in plan.bars.indices where now.into[i] >= 1 {
                    let pose = Layout.pose(of: i, in: plan, at: now, on: stage)
                    for j in plan.bars[i].letters.indices { XCTAssertEqual(Layout.stands(i, j, in: plan, pose).turn, 0, accuracy: 0.001, "\(line.words[i].text) at \(t)") }
                }
            }
        }
    }

    // MARK: Moving

    /// No jump from one frame to the next at 120 a second, nor a step hidden
    /// in the speed, through whole lines and the hand-overs between them.
    func testNothingJumps() {
        let songs: [([String], Double, Double)] = [(["nothing falls the way we planned", "neon dreams burning slow", "home"], 0.5, 0.7), (["take me where the night trains go", "hold on hold on"], 0.34, 0.3),
                                                   ([sixteen, "never gonna catch me now"], 0.17, 0.12), (["oh no", "not now", "I know"], 0.35, 0.05), (["夜空を 泳ぐ 紙の 舟", "また 朝が 来る"], 0.5, 0.3),
                                                   (["so then_ I_ said~ take me_ home_ again_ to the river", "all_ of_ it_ now~", "and_ then"], 0.55, 0.2)]
        for (texts, beat, rest) in songs {
            var lines: [PosterLine] = []
            for (i, text) in texts.enumerated() { lines.append(line(text, from: lines.last.map { $0.end + rest } ?? 1, beat: beat, seed: i)) }
            for (n, line) in lines.enumerated() {
                let before = n > 0 ? lines[n - 1] : nil, after = n + 1 < lines.count ? lines[n + 1] : nil, plan = Layout.plan(line, in: room)
                let from = before.map { turn($0, line) } ?? line.start - 0.04, to = after.map { turn(line, $0) + 0.5 } ?? line.end + 0.5
                var last: [Seen?] = Array(repeating: nil, count: plan.bars.count)
                for step in 0...Int((to - from) * 120) {
                    let t = from + Double(step) / 120, now = stage(line, t, before: before, after: after), soon = stage(line, t + 1e-7, before: before, after: after)
                    for i in plan.bars.indices {
                        let a = seen(i, plan, now), b = seen(i, plan, soon)
                        defer { last[i] = a }
                        guard a.opacity > 0.02, b.opacity > 0.02, a.frame.intersects(room.screen) else { continue }
                        let note = "\(line.words[i].text) at \(t - line.start)"
                        for (p, q) in zip(a.places, b.places) { XCTAssertLessThan(simd_distance(p.at, q.at), 0.05, note); XCTAssertLessThan(simd_distance(p.x, q.x), 0.05, note) }
                        guard let was = last[i], was.opacity > 0.02 else { continue }
                        XCTAssertLessThan(abs(a.opacity - was.opacity), 0.34, note)
                        // (What is on its way past the camera, or far out, may be quick.)
                        guard t < to - 0.5 else { continue }
                        XCTAssertLessThan(abs(log(a.size / was.size)), 0.30, note)
                        for (p, q) in zip(a.places, was.places) where room.screen.contains(CGPoint(x: p.at.x, y: p.at.y)) { XCTAssertLessThan(simd_distance(p.at, q.at), room.screen.width * 0.12, note) }
                    }
                }
            }
        }
    }

    /// The next line's first word is there as it is sung, however little time
    /// it has, and the line before is out of its way.
    func testTheHandOver() {
        for (a, b, beat, rest) in [(seven, "neon dreams burning slow", 0.5, 0.7), ("home", "gone", 0.8, 0.6), (seven, sixteen, 0.17, 0.05), ("this is it", "if", 0.4, 0.3)] {
            let one = line(a, beat: beat), two = line(b, from: one.end + rest, beat: beat, seed: 1), old = Layout.plan(one, in: room), new = Layout.plan(two, in: room)
            let word = seen(0, new, stage(two, two.start + 0.1, before: one)); inStage(word.frame, b); XCTAssertGreaterThan(word.opacity, 0.99); XCTAssertEqual(word.tilt, 0, accuracy: 0.02)
            XCTAssertLessThan(abs(word.frame.width / seen(0, new, stage(two, new.bars.count > 1 ? new.bars[1].from : two.start + 0.3, before: one)).frame.width - 1), 0.05)
            for i in old.bars.indices { XCTAssertLessThan(seen(i, old, stage(one, two.start + 0.1, after: two)).opacity, 0.02, "\(a) \(i)") }
        }
    }

    func testReduceMotionOnlySteps() {
        let line = line(seven), plan = Layout.plan(line, in: room)
        for word in line.words {
            let now = stage(line, word.start + 0.01, still: true), moment = Layout.moment(plan, on: now)
            XCTAssertEqual(moment.eye, Layout.rest(plan.whole, plan)); XCTAssertEqual(moment.into, line.words.map { $0.id <= word.id ? 1 : 0 })
            inStage(seen(word.id, plan, now).frame, word.text); XCTAssertEqual(seen(word.id, plan, now).opacity, 1)
        }
    }

    /// Nothing sung lies under the menu bar or the corner cards; the whole figure is as strong as ever at the stage's edges.
    func testWordsAreGoneAboveAndBelowTheStage() {
        for shown in [0.0, 0.5, 1] {
            let band = Layout.band(room, shown: shown)
            XCTAssertEqual(band[0].there, 0); XCTAssertEqual(band[9].there, 0); XCTAssertGreaterThanOrEqual(band[0].y, -room.reach.height * 0.4 - 0.01); XCTAssertLessThan(band[9].y, room.stage.height + room.reach.height * 0.6)
            XCTAssertEqual(band.map(\.y), band.map(\.y).sorted())
        }
        XCTAssertEqual(Layout.band(room, shown: 1)[4].y, 0, accuracy: 1e-9); XCTAssertEqual(Layout.band(room, shown: 1)[5].y, room.stage.height, accuracy: 1e-9)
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

    private func box(_ points: [PosterPoint]) -> CGRect {
        let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max)
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }
    /// Where a word's letters are with the camera at rest, and where its reading is.
    private func letters(_ i: Int, _ plan: Layout.Plan, _ stop: Layout.Stop) -> [CGRect] {
        let eye = Layout.rest(stop, plan)
        return zip(plan.level.places[i], plan.bars[i].letters).map { at, letter in
            let p = plan.room.middle + eye.hold + (at - eye.pin) * eye.zoom
            return CGRect(x: p.x - letter.half * eye.zoom, y: p.y - letter.up * eye.zoom, width: 2 * letter.half * eye.zoom, height: (letter.up + letter.down) * eye.zoom)
        }
    }
    private func reading(_ read: Layout.Read, _ plan: Layout.Plan, _ stop: Layout.Stop) -> CGRect {
        let eye = Layout.rest(stop, plan)
        return box([PosterPoint(read.type.box.minX, -read.type.cap), PosterPoint(read.type.box.maxX, 0)].map { plan.room.middle + eye.hold + (read.map($0).at - eye.pin) * eye.zoom })
    }

    /// A word's reading is level and beside it while it is sung: along one that lies level, at the side of a column; on none of the words there are.
    func testReadingsAreLevelOnTheirWords() throws {
        for text in readings { for beat in [0.2, 0.55] { for room in [room, smallest] {
            let plan = Layout.plan(said(text, beat: beat), in: room)
            for (i, bar) in plan.bars.enumerated() {
                XCTAssertEqual(bar.read == nil, bar.word.reading == nil)
                guard let read = bar.read else { continue }
                let stop = plan.stops[bar.stop], seen = reading(read, plan, stop), own = letters(i, plan, stop).reduce(CGRect.null) { $0.union($1) }
                XCTAssertGreaterThan(seen.width, seen.height, bar.word.text); XCTAssertGreaterThan(seen.height, 0.026 * room.picture.height, "\(bar.word.text) at \(beat)")
                XCTAssertTrue(room.screen.insetBy(dx: 0, dy: -1).contains(seen), "\(bar.word.text) at \(beat) \(seen)")
                if read.beside { XCTAssertTrue(seen.minX > own.maxX || seen.maxX < own.minX); XCTAssertTrue((own.minY...own.maxY).contains(seen.midY)) }
                else { XCTAssertTrue(seen.minY > own.maxY || seen.maxY < own.minY); XCTAssertTrue((own.minX...own.maxX).contains(seen.midX)) }
                // Nor may those yet to come lie there, until it shuts.
                do { for k in plan.bars.indices where k < i || k > i && plan.bars[k].from < read.shuts { for letter in letters(k, plan, stop) { XCTAssertFalse(letter.insetBy(dx: 1, dy: 1).intersects(seen), "\(plan.bars[k].word.text) on \(bar.word.text)'s") } } }
                var stage = stage(plan.line, bar.word.start + 0.16)
                stage.room = room
                XCTAssertGreaterThan(Layout.opened(i, in: plan, at: stage.time, Layout.moment(plan, on: stage), still: false), 0.8, "\(bar.word.text) at \(beat)")
            }
        } } }
        XCTAssertTrue(Layout.plan(line(seven), in: room).bars.allSatisfy { $0.read == nil })
    }

    /// An answer goes down from the lead: smaller, its letters one under the other, clear of the word that is sung but for the letter they share.
    func testAnswersGoDownFromTheLead() throws {
        for (text, answers) in [("every little light leads home", [(2, "light")]), ("paper boats don't sink", [(1, "oh oh")]), ("hold the line until the morning", [(2, "hold it"), (5, "ooh ooh")]), ("no", [(0, "they never never sink at all")]), (readings[0], [(1, "every morning")])] {
            let line = said(text, answers: answers), plan = Layout.plan(line, in: room)
            XCTAssertEqual(plan.hung.map(\.word.text), line.answers.flatMap(\.words).map(\.text), text); XCTAssertEqual(plan.hungStill.count, plan.hung.count)
            for hung in plan.hung where !hung.level {
                let own = hung.letters.map { $0.half }.max() ?? 0
                XCTAssertFalse(hung.stations.isEmpty)
                for station in hung.stations {
                    let em = station.cap / CrosswordType.cap, stop = plan.stops[station.stop], lead = plan.bars.indices.filter { plan.bars[$0].stop == station.stop }
                    XCTAssertGreaterThan(station.cap, 0.026 * room.picture.height); XCTAssertLessThan(station.cap, 0.62 * CrosswordType.cap * stop.zoom)
                    XCTAssertEqual(station.y, station.y.sorted(), "from the top down")
                    if let share = station.shares { XCTAssertEqual(share, 0); XCTAssertEqual(plan.bars[station.on].letters[station.letter].key, hung.letters[share].key) }
                    for (k, y) in station.y.enumerated() where k != station.shares {
                        let small = CGRect(x: station.x - own * em, y: y - station.cap / 2, width: 2 * own * em, height: station.cap)
                        XCTAssertTrue(room.screen.contains(small), "\(hung.word.text) \(small)")
                        for i in lead { for letter in letters(i, plan, stop) { XCTAssertFalse(letter.insetBy(dx: 1, dy: 1).intersects(small), "\(hung.word.text) on \(plan.bars[i].word.text)") } }
                    }
                }
                XCTAssertNil(Layout.column(hung, in: plan, at: hung.from)); XCTAssertNil(Layout.column(hung, in: plan, at: hung.goes + 0.4))
                XCTAssertGreaterThan(try XCTUnwrap(Layout.column(hung, in: plan, at: hung.word.start + 0.1)).open, 0.8); XCTAssertGreaterThan(hung.goes, hung.word.start + 0.28)
            }
        }
        // It crosses the lead where they have a letter in common.
        XCTAssertTrue(Layout.plan(said("every little light leads home", answers: [(2, "light")]), in: room).hung.contains(where: \.shares))
    }

    /// A break starts with every letter where the line left it, moves without a jump, keeps the words on their letters, and ends shut.
    func testABreakIsTheFigureSwinging() {
        for text in [seven, "made of glass", readings[0], "home"] { for span in [1.1, 3, 10, 60] {
            let line = text == readings[0] ? said(text) : line(text), plan = Layout.plan(line, in: room), stage = stage(line, line.end + 0.6), now = Layout.moment(plan, on: stage)
            func places(_ since: Double) -> [[SIMD3<Double>]] {
                Layout.hangs(plan, Layout.mobile(plan, since: since, left: span - since, span: span, from: now.eye, to: PosterPoint(12, 5)) { 0.3 + 0.3 * sin(since * 2 + $0) }).map { $0.map(\.at) }
            }
            var last = places(0)
            for i in plan.bars.indices {
                let pose = Layout.pose(of: i, in: plan, at: now, on: stage)
                for j in plan.bars[i].letters.indices { let at = pose.map(Layout.stands(i, j, in: plan, pose).at, swings: true) - room.middle; XCTAssertLessThan(simd_length(PosterPoint(last[i][j].x, last[i][j].y) - at), 0.6, "\(line.words[i].text) \(j)"); XCTAssertEqual(last[i][j].z, 0, accuracy: 0.01) }
            }
            for frame in 1...Int(span * 120) {
                let next = places(Double(frame) / 120)
                for i in plan.bars.indices {
                    for (a, b) in zip(last[i], next[i]) { XCTAssertLessThan(simd_length(a - b), span < 2 ? 110 : 60, "\(line.words[i].text) at \(frame)") }
                    if let mine = plan.bars[i].mine { XCTAssertLessThan(simd_length(next[i][mine] - next[plan.bars[i].on][plan.bars[i].peg]), 0.01, "it hangs on its letter") }
                }
                last = next
            }
            let end = Layout.mobile(plan, since: span, left: 0, span: span, from: now.eye, to: PosterPoint(12, 5)) { _ in 0.5 }
            XCTAssertTrue(end.shut.allSatisfy { $0 > 0.999 }); XCTAssertEqual(end.root.x, 12, accuracy: 0.01); XCTAssertEqual(end.root.y, 5, accuracy: 0.01)
        } }
    }

    /// The words change over whole, and are at rest while they leave.
    func testWordsChangeOver() {
        for span in [1.1, 10, 60, .infinity] { for along in [0.0, 0.5, 1] {
            var last = 0.0
            for frame in 0...Int(min(span, 70) * 60) {
                let since = Double(frame) / 60, now = Layout.overs(along, since: since, left: span - since)
                XCTAssertGreaterThanOrEqual(now, last - 1e-9); XCTAssertLessThan(now - last, 0.02); last = now
                if span - since < 2.6 { XCTAssertEqual(now, now.rounded(), accuracy: 1e-9) }
            }
            XCTAssertEqual(last > 0.9, span > 9)
        } }
    }

    /// A beat pushes what moves in a break; it does not throw it about.
    func testTheMusicHasWeight() {
        var weight = Layout.Weight(), last = 0.0, most = 0.0
        let quiet = [Double](repeating: 0, count: 16), loud = [Double](repeating: 1, count: 16)
        for frame in 0...240 {
            let t = 10 + Double(frame) / 60
            weight.follow(rest(t, before: nil, after: nil, bands: (10..<16).contains(frame % 60) ? loud : quiet), hz: 1.0)
            weight.follow(rest(t, before: nil, after: nil, bands: loud), hz: 1.0)
            let now = weight.voice(0.5)
            XCTAssertLessThan(abs(now - last), 0.2); XCTAssertTrue((-0.001...1.001).contains(now)); most = max(most, now); last = now
        }
        XCTAssertGreaterThan(most, 0.12, "and it is felt")
        // After a jump in the song it starts anew.
        weight.follow(rest(17, before: nil, after: nil, bands: loud), hz: 1); XCTAssertEqual(weight.voice(0.3), 1, accuracy: 0.001)
    }
}
