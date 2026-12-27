import SwiftUI
import XCTest
@testable import VersoCustom

/// Shear: bands run past one another and agree on the word being sung. Two
/// lines handed over are drawn by different views and must be cut as one.
@MainActor
final class ShearLayoutTests: XCTestCase {
    private typealias Shear = ShearLayout
    private let room = PosterRoom(stage: CGSize(width: 1382.4, height: 804.24), reach: CGSize(width: 172.8, height: 156.38), unit: 95.4)
    private let seven = "take me where the night trains go", long = "somewhere underneath the ordinary noise of all these quiet mornings I remember what you told me"

    private func plan(_ line: PosterLine, in room: PosterRoom? = nil) -> Shear.Plan { PosterPlans.plan(Shear.self, line, in: room ?? self.room) }
    private func show(_ line: PosterLine, before: PosterLine? = nil, after: PosterLine? = nil, comes: Double? = nil, goes: Double? = nil, exit: Double? = nil, still: Bool = false) -> Shear.Show {
        Shear.Show(plan(line), before: before.map { plan($0) }, after: after.map { plan($0) }, comes: comes, goes: goes, exit: exit ?? goes.map { $0 + Shear.timing.span } ?? line.end + 0.6, still: still)
    }
    private func turn(_ one: PosterLine, _ two: PosterLine) -> Double { max(two.start - Shear.timing.lead, min(one.words.last!.start + 0.18, two.start - 0.06)) }
    /// Each stop's slices on the picture: the act, the band, and where it lies.
    private func slices(_ show: Shear.Show, at t: Double) -> [(act: Int, band: Int, box: CGRect, away: Double)] {
        let edges = show.edges(at: t)
        return show.acts.indices.flatMap { a in (0..<Shear.bands).compactMap { b -> (act: Int, band: Int, box: CGRect, away: Double)? in
            guard edges[b + 1] > edges[b], let away = show.away(a, b, at: t) else { return nil }
            let box = show.acts[a].stop.box, low = max(box.minY, edges[b]), high = min(box.maxY, edges[b + 1])
            guard high > low else { return nil }
            return (a, b, CGRect(x: box.minX + away, y: low + Shear.part(b, show.slit(at: t)), width: box.width, height: high - low), away)
        } }
    }

    /// The bands go from the picture's top to its foot, on whole points of
    /// the canvas, and the last of them lies under the translation.
    func testTheBandsLieOnWholePoints() {
        for room in [room, PosterRoom(stage: CGSize(width: 2048, height: 1036.8), reach: CGSize(width: 256, height: 201.6), unit: 141, foot: 160), PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 40)] {
            for loud in [false, true] { for text in [seven, long, "go", "oh no", "夜空を 泳ぐ 紙の 舟"] {
                let plan = plan(PosterStageTests.line(text, loud: loud), in: room), picture = room.picture
                for stop in plan.stops + (plan.whole.map { [$0] } ?? []) {
                    XCTAssertEqual(stop.edges.count, 7); XCTAssertEqual(stop.edges, stop.edges.sorted())
                    XCTAssertEqual(stop.edges[0], picture.minY); XCTAssertGreaterThanOrEqual(stop.edges[6], picture.maxY)
                    for edge in stop.edges { let y = edge - picture.minY; XCTAssertEqual(y, y.rounded(), accuracy: 1e-6) }
                    XCTAssertEqual(stop.edges.filter { $0 > picture.minY && $0 < picture.maxY }.count, 5, "six bands in every line")
                    let foot = (0..<Shear.bands).last { stop.edges[$0 + 1] > stop.edges[$0] }!
                    XCTAssertLessThanOrEqual(stop.edges[foot], picture.maxY - picture.height * 0.14 + 1, text)
                }
                // The whole line is cut as its last word was.
                if let whole = plan.whole { XCTAssertEqual(whole.edges, plan.stops.last!.edges) }
            } }
        }
    }

    /// A tenth of a second on, the halves of the sung word have met; it is
    /// large, in the room, and stands still until the next.
    func testTheSungWordStandsWhole() {
        for (text, beat, loud) in [("home", 0.4, false), (seven, 0.4, false), (seven, 0.36, true), (long, 0.28, false), (long, 0.17, true), ("夜空を 泳ぐ 紙の 舟", 0.5, false), ("incomprehensibilities I", 0.6, true)] {
            let line = PosterStageTests.line(text, beat: beat, loud: loud), show = show(line), area = room.wide.insetBy(dx: -1, dy: -1), stops = Shear.stops(line)
            for (s, words) in stops.enumerated() {
                let onset = line.words[words.lowerBound].start, next = s + 1 < show.acts.count ? show.acts[s + 1].move.start : onset + 0.35
                for t in [onset + 0.1, max(onset + 0.1, next - 0.01)] {
                    let now = slices(show, at: t).filter { $0.box.intersection(room.screen).width > room.screen.width * 0.03 }
                    XCTAssertTrue(now.allSatisfy { $0.act == s }, "\(text): only \(words) at \(t)")
                    XCTAssertFalse(now.isEmpty)
                    for slice in now { XCTAssertLessThan(abs(slice.away), room.screen.width * 0.012, "\(text) \(words)") }
                }
                XCTAssertTrue(area.contains(show.acts[s].stop.box), "\(text) \(words)")
                XCTAssertTrue(max(show.acts[s].stop.box.width / area.width, show.acts[s].stop.box.height / area.height) > 0.6, "\(text) \(words) is large")
            }
        }
    }

    /// 120 frames a second through a line and into the next: both lines' words
    /// are cut at the same heights, and nothing jumps.
    func testBothLinesAreCutAsOne() {
        for (beat, wait, loud, then) in [(0.4, 0.5, false, false), (0.36, 0.1, true, false), (0.4, 2.4, false, true), (0.17, 0.12, true, true), (0.28, 0.6, false, false)] {
            let one = PosterStageTests.line(seven, beat: beat, loud: loud), two = PosterStageTests.line("all the colours lean to you", from: one.end + wait, beat: beat, seed: 1, loud: then), turn = turn(one, two)
            let a = show(one, after: two, goes: turn), b = show(two, before: one, comes: turn)
            XCTAssertEqual(a.leaves, b.acts[0].move)
            var last: [Int: CGRect] = [:], were: [Double]?
            let screen = room.screen
            for frame in 0..<Int((two.end + 0.3 - one.start) * 120) {
                let t = one.start + 0.12 + Double(frame) / 120, turned = t >= turn, edges = turned ? b.edges(at: t) : a.edges(at: t)
                if turned, t < b.acts[0].move.ends { XCTAssertEqual(a.edges(at: t), b.edges(at: t), "\(t)"); XCTAssertEqual(a.slit(at: t), b.slit(at: t), "\(t)") }
                if let were { for (x, y) in zip(were, edges) { XCTAssertLessThan(abs(x - y), room.picture.height * 0.11, "an edge at \(t)") } }
                were = edges
                var seen: [Int: CGRect] = [:]
                for (line, show) in [(0, a), (1, b)] where line == 0 || turned { for slice in slices(show, at: t) { seen[line * 1000 + slice.act * 10 + slice.band] = slice.box } }
                for (key, box) in seen { if let was = last[key] { XCTAssertLessThan(abs(box.midX - was.midX), screen.width * 0.13, "\(key) at \(t)") } else if frame > 0, key % 10 == 2 || key % 10 == 3 { XCTAssertLessThan(box.intersection(screen).width, screen.width * 0.13, "\(key) is suddenly there at \(t)") } }
                for (key, box) in last where seen[key] == nil && (key % 10 == 2 || key % 10 == 3) { XCTAssertLessThan(box.intersection(screen).width, screen.width * 0.13, "\(key) is suddenly gone at \(t)") }
                last = seen
            }
        }
    }

    /// Two stops never lie over each other in a band.
    func testWordsKeepAGapAsTheyPass() {
        let line = PosterStageTests.line("go somewhere I a underneath", beat: 0.4, loud: true), show = show(line)
        for t in stride(from: line.start, to: line.end, by: 1.0 / 120) { for b in 0..<Shear.bands {
            let boxes = slices(show, at: t).filter { $0.band == b }.map(\.box).sorted { $0.minX < $1.minX }
            for (x, y) in zip(boxes, boxes.dropFirst()) { XCTAssertGreaterThan(y.minX - x.maxX, room.screen.width * 0.039, "\(t)") }
        } }
    }

    /// A line handed to nobody has slid off by the time its view is gone.
    func testALineLeavingByItselfIsGone() {
        let one = PosterStageTests.line("oh no"), exit = one.end + 0.95, a = show(one, exit: exit)
        XCTAssertFalse(slices(a, at: exit - 0.1).isEmpty); XCTAssertTrue(slices(a, at: exit + 0.45).isEmpty)
    }

    /// Slices are the whole word again: each in its band, none lost, none twice.
    func testSlicesMakeUpTheWord() {
        func area(_ outlines: [[PosterPoint]]) -> Double {
            var sum = 0.0
            for contour in outlines { var last = contour[contour.count - 1]; for point in contour { sum += (last.x * point.y - point.x * last.y) / 2; last = point } }
            return sum
        }
        let type = PosterType.set("BURNING&%", PosterFace.flowing(weight: 1000, width: 66)), outlines = type.letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) } } }
        let cuts = [-2.0, -0.6, -0.45, -0.3, -0.12, 1], parts = zip(cuts, cuts.dropFirst()).map { Shear.slice(outlines, $0, $1) }
        XCTAssertEqual(parts.reduce(0) { $0 + area($1) }, area(outlines), accuracy: 1e-9)
        for (k, part) in parts.enumerated() { for contour in part { for point in contour { XCTAssertGreaterThanOrEqual(point.y, cuts[k] - 1e-12); XCTAssertLessThanOrEqual(point.y, cuts[k + 1] + 1e-12) } } }
        XCTAssertTrue(Shear.slice(outlines, 2, 3).isEmpty)
    }

    /// Never more than about three runs a second, whatever the pace.
    func testQuickWordsStandTogether() {
        for beat in [0.08, 0.12, 0.17, 0.2, 0.25, 0.28, 0.31, 0.34] {
            let line = PosterStageTests.line(long, beat: beat), stops = Shear.stops(line)
            XCTAssertEqual(stops.flatMap { Array($0) }, Array(line.words.indices)); XCTAssertLessThanOrEqual(stops.map(\.count).max()!, 6)
            for (a, b) in zip(stops, stops.dropFirst()) { XCTAssertGreaterThanOrEqual(line.words[b.lowerBound].start - line.words[a.lowerBound].start, min(0.46, beat * 5) - 1e-9, "at \(beat)") }
        }
        XCTAssertTrue(Shear.stops(PosterStageTests.line(long, beat: 0.41)).allSatisfy { $0.count == 1 })
    }

    func testALineTimedAsOneStandsWhole() {
        let words = long.split(separator: " ").map { LyricsFetcher.Word(text: String($0), start: 1, end: 4) }
        for loud in [false, true] {
            let line = PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: loud), show = show(line)
            XCTAssertFalse(line.timed); XCTAssertEqual(show.acts.count, 1); XCTAssertEqual(show.acts[0].stop.spots.count, words.count)
            for t in [1.25, 2, 3.9] { for slice in slices(show, at: t) { XCTAssertEqual(slice.away, 0, accuracy: 1e-9) } }
            let boxes = show.acts[0].stop.spots.map(\.box)
            for (i, box) in boxes.enumerated() { XCTAssertTrue(room.wide.contains(box)); for other in boxes[(i + 1)...] { XCTAssertFalse(box.insetBy(dx: 0.5, dy: 0.5).intersects(other)) } }
        }
    }

    /// Reduce Motion: words that are there or not.
    func testReduceMotionOnlySteps() {
        for beat in [0.4, 0.17] {
            let line = PosterStageTests.line(seven, beat: beat), show = show(line, still: true), stops = Shear.stops(line)
            for word in line.words { let now = slices(show, at: word.start + 0.01); XCTAssertEqual(Set(now.map(\.act)), [stops.firstIndex { $0.contains(word.id) }!]); XCTAssertTrue(now.allSatisfy { $0.away == 0 }) }
        }
    }

    /// Through a whole character the cut avoids a long stroke; right to left the first word stands on the right.
    func testOtherScripts() {
        for text in ["舟", "王 三", "言葉"] {
            for spot in plan(PosterStageTests.line(text, beat: 0.6)).stops.flatMap(\.spots) {
                let middle = Shear.Frame(room).middle
                func along(_ y: Double) -> Double {
                    let at = (y - spot.at.y) / spot.size
                    var ink = 0.0
                    for letter in spot.type.letters {
                        var crossings: [Double] = []
                        for contour in letter.outline {
                            for k in contour.indices {
                                let p: PosterPoint = contour[k], q: PosterPoint = contour[(k + 1) % contour.count]
                                guard (p.y < at) != (q.y < at) else { continue }
                                let share: Double = (at - p.y) / (q.y - p.y)
                                crossings.append(p.x + (q.x - p.x) * share)
                            }
                        }
                        crossings.sort()
                        for k in stride(from: 0, to: crossings.count - 1, by: 2) { ink += crossings[k + 1] - crossings[k] }
                    }
                    return ink * spot.size
                }
                // (Five cuts go through it: one of them may meet a part of a stroke, never the length of it.)
                XCTAssertLessThan(along(middle), spot.box.width * 0.72, spot.word.text)
            }
        }
        let hebrew = plan(PosterStageTests.line("שלום לך עיר", beat: 0.2)).stops[0].spots
        XCTAssertGreaterThan(hebrew[0].box.midX, hebrew[1].box.midX)
    }

    /// How far apart two shapes are at the most, in points; no end where they are not made of the same pieces.
    private func apart(_ a: Path, _ b: Path) -> Double {
        func pieces(_ path: Path) -> (kinds: [Int], points: [CGPoint]) {
            var kinds: [Int] = [], points: [CGPoint] = []
            path.forEach { piece in
                switch piece {
                case .move(let to): kinds.append(0); points.append(to)
                case .line(let to): kinds.append(1); points.append(to)
                case .quadCurve(let to, let control): kinds.append(2); points += [control, to]
                case .curve(let to, let one, let two): kinds.append(3); points += [one, two, to]
                case .closeSubpath: kinds.append(4)
                }
            }
            return (kinds, points)
        }
        let one = pieces(a), two = pieces(b)
        guard one.kinds == two.kinds else { return .infinity }
        return zip(one.points, two.points).reduce(0.0) { max($0, abs($1.0.x - $1.1.x), abs($1.0.y - $1.1.y)) }
    }
    /// To a thousandth of a point: on macOS 15.8 two plans of one line are not
    /// the same to the last digit. (Said as one number: the shapes themselves,
    /// written out, are more than a log can hold.)
    func testAPlanIsTheSameEveryTime() throws {
        let line = PosterStageTests.line(long, loud: true), first = Shear.plan(line, in: room), again = Shear.plan(line, in: room)
        let one = first.stops.flatMap(\.spots), two = again.stops.flatMap(\.spots)
        XCTAssertEqual(first.stops.map(\.edges), again.stops.map(\.edges)); XCTAssertEqual(one.count, two.count); XCTAssertFalse(one.isEmpty)
        for (a, b) in zip(one, two) { XCTAssertLessThan(apart(a.path, b.path), 0.001, a.word.text) }
        let whole = try XCTUnwrap(first.whole), other = try XCTUnwrap(again.whole)
        XCTAssertEqual(whole.edges, other.edges); XCTAssertEqual(whole.spots.count, other.spots.count)
        for (a, b) in zip(whole.spots, other.spots) {
            XCTAssertLessThan(apart(a.path, b.path), 0.001, a.word.text); XCTAssertEqual(a.cuts.count, b.cuts.count)
            for (c, d) in zip(a.cuts, b.cuts) {
                XCTAssertEqual(c.isEmpty, d.isEmpty); let c = c.boundingRect, d = d.boundingRect
                if !c.isNull, !d.isNull { XCTAssertLessThan(max(abs(c.minX - d.minX), abs(c.maxX - d.maxX), abs(c.minY - d.minY), abs(c.maxY - d.maxY)), 0.001, a.word.text) }
            }
        }
        // (And it does tell one shape from another.)
        XCTAssertGreaterThan(apart(one[0].path, one[0].path.offsetBy(dx: 0.01, dy: 0)), 0.001); XCTAssertGreaterThan(apart(one[0].path, one[1].path), 0.001)
    }

    // MARK: What goes with the words, and the breaks

    /// Words with how they sound ("夜=yoru"), a beat each.
    private func reads(_ text: String, from start: Double = 1, beat: Double = 0.5, seed: Int = 0, answers: [BackingVocals.Group] = []) -> PosterLine {
        let pairs = text.split(separator: " ").map { $0.split(separator: "=").map(String.init) }
        let words = pairs.enumerated().map { LyricsFetcher.Word(text: $1[0], start: start + Double($0) * beat, end: start + Double($0) * beat + beat * 0.9) }
        let reading = pairs.enumerated().compactMap { i, pair in pair.count > 1 ? SungCaption.Word(id: i, text: pair[1], start: words[i].start, end: words[i].end) : nil }
        return PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: seed, loud: false, reading: reading, answers: answers)
    }
    /// A voice behind the lead, `each` seconds a word.
    private func behind(_ text: String, at start: Double, each: Double = 0.35, id: Int = 0) -> BackingVocals.Group {
        let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($1), start: start + Double($0) * each, end: start + Double($0) * each + each * 0.9) }
        return BackingVocals.Group(id: id, text: text, start: start, end: words.last!.end, words: words, glue: words.map { _ in false })
    }
    private let sounds = ["夜空を=yozora-o 泳ぐ=oyogu 紙の=kami-no 舟=fune", "종이배=jongibae 하나=hana 띄워=ttuiwo 보낸=bonaen 밤=bam", "Здравствуйте=zdravstvuyte дорогие=dorogiye незнакомцы=neznakomtsy", "私=watakushi 志=kokorozashi", "שלום=shalom לך=lakh"]
    /// A moment of a break, with music that moves in all its parts.
    private func rest(_ time: Double, takes: Double, gives: Double, before: PosterLine?, after: PosterLine?) -> PosterRest {
        var rest = PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: room, reduceMotion: false)
        rest.bands = (0..<16).map { (band: Int) -> Double in let k = Double(band), pace: Double = 1.3 + 0.21 * k; return 0.5 + 0.45 * sin(time * pace + k) }; rest.level = 0.5 + 0.4 * sin(time * 2.2); rest.beat = max(0, sin(time * 11))
        return rest
    }

    /// A reading runs along the open cut through its word: large, clear of both
    /// halves, inside the picture, in the middle while its word is sung, and
    /// the next one already to be seen beside it.
    func testTheReadingRunsThroughTheCut() {
        let picture = room.picture
        for text in sounds { for beat in [0.5, 0.17] {
            let line = reads(text, beat: beat), plan = plan(line), show = show(line)
            guard let tape = plan.tape else { XCTFail(text); continue }
            XCTAssertEqual(tape.pieces.count, line.words.count); XCTAssertEqual(tape.places.count, plan.stops.count + (plan.whole == nil ? 0 : 1))
            for (stop, place) in zip(plan.stops + (plan.whole.map { [$0] } ?? []), tape.places) {
                XCTAssertEqual(stop.slit, place.slit); XCTAssertGreaterThan(stop.slit, place.size * 1.3, "\(text): clear of both halves")
                XCTAssertTrue(room.wide.insetBy(dx: -1, dy: -1).contains(stop.box.insetBy(dx: 0, dy: -stop.slit / 2)), "\(text): both halves are in the room")
                // Second to its word: less than half as high as what it goes through or between.
                XCTAssertLessThan(place.size, max(stop.spots.map { Double($0.box.height) }.max()! * 0.5, picture.height * Shear.Tape.least + 0.01), text)
                // Rows are not cut where there is a space between two of them for it.
                if Set(stop.spots.map(\.at.y)).count > 1 { for spot in stop.spots { XCTAssertFalse(spot.box.minY < stop.edges[3] - 1 && spot.box.maxY > stop.edges[3] + 1, "\(text): \(spot.word.text)") } }
            }
            for (a, b) in zip(tape.pieces, tape.pieces.dropFirst()) { XCTAssertGreaterThan(b.low, a.high + 0.5, "apart on the tape") }
            for (s, words) in Shear.stops(line).enumerated() {
                let first = line.words[words.lowerBound], t = first.start + 0.1, now = Shear.tape(tape, show, at: t)
                XCTAssertGreaterThan(now.size, picture.height * 0.026, "\(text) at \(beat) can be sung from")
                for piece in tape.pieces where words.contains(piece.word.id) {
                    let low = room.screen.midX + now.away + (piece.low - now.at) * now.size, high = room.screen.midX + now.away + (piece.high - now.at) * now.size
                    XCTAssertGreaterThan(low, picture.minX - 1, "\(text) \(s)"); XCTAssertLessThan(high, picture.maxX + 1, "\(text) \(s)")
                }
            }
            // It never jumps, and neither does the cut.
            var last: (at: Double, size: Double, away: Double)?, open: Double?
            for frame in 0..<Int((line.end - line.start) * 120) {
                let t = line.start + 0.12 + Double(frame) / 120, now = Shear.tape(tape, show, at: t), slit = show.slit(at: t)
                if let last { XCTAssertLessThan(abs(now.at * now.size - last.at * last.size) + abs(now.away - last.away), picture.width * 0.12) }
                if let open { XCTAssertLessThan(abs(slit - open), picture.height * 0.02) }
                last = now; open = slit
            }
        } }
        let plain = PosterStageTests.line(seven)
        XCTAssertNil(plan(plain).tape); XCTAssertEqual(show(plain).slit(at: plain.start + 0.5), 0)
    }

    /// Another voice opens the cut and passes through it as it is sung, never
    /// still, and the halves meet again behind it. Where the reading has the
    /// cut it passes over the words.
    func testAnotherVoicePassesThroughTheCut() throws {
        for (words, at) in [("oh oh", 1.6), ("all the way home", 3.9), ("somewhere underneath the ordinary noise of all these quiet mornings", 1.4)] { for read in [false, true] {
            let line = read ? reads(sounds[0], answers: [behind(words, at: at)]) : reads(seven, beat: 0.45, answers: [behind(words, at: at)]), plan = plan(line), show = show(line), voice = try XCTUnwrap(plan.voice), answer = try XCTUnwrap(voice.answers.first)
            XCTAssertEqual(voice.through, !read)
            XCTAssertGreaterThanOrEqual(voice.top, room.picture.minY + room.reach.height * 0.6 - 0.5, "clear of the menu bar")
            for stop in plan.stops + (plan.whole.map { [$0] } ?? []) {
                if read { XCTAssertGreaterThanOrEqual(stop.box.minY - stop.slit / 2, voice.foot, words) }
                else { XCTAssertEqual((voice.top + voice.foot) / 2, stop.edges[3], accuracy: 1); XCTAssertTrue(room.wide.insetBy(dx: -1, dy: -1).contains(stop.box.insetBy(dx: 0, dy: -(voice.foot - voice.top) / 2)), "\(words): both halves are in the room") }
            }
            XCTAssertGreaterThan(answer.box.height, room.picture.height * 0.03); XCTAssertLessThan(answer.box.height, plan.stops[0].box.height * 0.6, "plainly not the lead")
            XCTAssertGreaterThan(answer.box.minY, voice.top); XCTAssertLessThan(answer.box.maxY, voice.foot)
            var last = -Double.infinity
            for (i, word) in answer.line.words.enumerated() {
                let t = word.start + 0.12, away = try XCTUnwrap(voice.away(0, at: t)) * voice.wide, set = answer.types[i], middle = set.at.x + set.type.box.midX * answer.size + away
                XCTAssertTrue((room.picture.minX...room.picture.maxX).contains(middle), "\(word.text) is on the screen as it is sung")
                if !read { XCTAssertGreaterThan(show.slit(at: t), answer.box.height * 1.3, "\(word.text): the cut is open for it") }
                if answer.over == 0, !read { XCTAssertGreaterThan(away, last, "it never stands"); last = away }
            }
            if !read { XCTAssertEqual(show.slit(at: answer.line.start - 0.4), 0); XCTAssertEqual(show.slit(at: answer.line.end + 0.95), 0) }
            XCTAssertNil(voice.away(0, at: answer.line.end + 0.95))
            // Handed on, it is out of the next line's way.
            XCTAssertEqual(voice.open(at: at + 0.9, until: at + 0.1), 0)
        } }
        // One after another in one opening of it.
        let close = plan(reads(seven, answers: [behind("oh", at: 1.5), behind("oh", at: 2.2, id: 1), behind("oh", at: 4.4, id: 2)]))
        XCTAssertEqual(close.voice?.spans.count, 2)
    }

    /// A break takes the bands as the line left them, never jumps, brings the
    /// next line for it to be read, and has left the stage as that is sung.
    func testABreakBeginsAndEndsOnTheLinesOwnBands() throws {
        for (one, wait) in [(PosterStageTests.line(seven), 12.0), (PosterStageTests.line("home"), 6), (PosterStageTests.line(seven), 1.9), (PosterStageTests.line(long), 40), (reads(sounds[0]), 9), (reads(seven, answers: [behind("oh oh", at: 4.2)]), 9)] {
            let takes = one.end + 0.6, two = PosterStageTests.line("then on we go", from: one.end + wait, seed: 1), gives = two.start - 0.12, text = one.words.map(\.text).joined(separator: " ")
            let last = show(one, exit: takes), stood = last.acts.last!.stop, high = room.picture.height, wide = room.screen.width
            func play(_ t: Double, _ hears: Shear.Music? = nil) -> Shear.Play? { Shear.Play(rest(t, takes: takes, gives: gives, before: one, after: two), before: plan(one), after: plan(two), hears: hears) }
            let first = try XCTUnwrap(play(takes))
            XCTAssertEqual(first.acts.count, 1); XCTAssertEqual(first.edges, stood.edges); XCTAssertEqual(first.acts[0].stop.spots.map(\.path), stood.spots.map(\.path)); XCTAssertEqual(first.slit, last.slit(at: takes), text)
            for b in 0..<Shear.bands { XCTAssertEqual(try XCTUnwrap(first.away(0, b)), 0, accuracy: 0.01) }
            var was = first, music: Shear.Music?, words = Set<String>()
            for t in stride(from: takes, to: gives, by: 1.0 / 60) {
                let now = rest(t, takes: takes, gives: gives, before: one, after: two); music = music?.next(now) ?? Shear.Music(now)
                let play = try XCTUnwrap(play(t, music))
                XCTAssertEqual(play.edges, play.edges.sorted()); XCTAssertEqual(play.edges.first, was.edges.first); XCTAssertEqual(play.edges.last, was.edges.last)
                for (x, y) in zip(play.edges, was.edges) { XCTAssertLessThan(abs(x - y), high * 0.05, "\(text) at \(t)") }
                XCTAssertLessThan(abs(play.slit - was.slit), high * 0.02, "\(text) at \(t)")
                if play.acts.last!.move == was.acts.last!.move { for b in 0..<Shear.bands { if let x = play.away(play.acts.count - 1, b), let y = was.away(was.acts.count - 1, b) { XCTAssertLessThan(abs(x - y), wide * 0.13, "\(text), band \(b) at \(t)") } } }
                words.insert(play.acts.last!.stop.spots.map(\.word.text).joined()); was = play
            }
            if wait > 10 { XCTAssertGreaterThan(words.count, 2, "it goes on to other words") }
            // What is to be sung stands there to be read, all of it and still, and then goes.
            if wait > 5 {
                let shown = try XCTUnwrap(play(gives - 1.5, music)); XCTAssertTrue(shown.acts.last!.ahead); XCTAssertEqual(shown.acts.last!.stop.spots.map(\.word.text), two.words.map(\.text)); XCTAssertEqual(shown.edges, plan(two).whole!.edges)
                for b in 0..<Shear.bands { XCTAssertLessThan(abs(try XCTUnwrap(shown.away(shown.acts.count - 1, b))), wide * 0.01) }
            }
            let end = try XCTUnwrap(play(gives - 0.005, music))
            for b in 0..<Shear.bands { if let away = end.away(end.acts.count - 1, b) { XCTAssertGreaterThan(abs(away), wide / 2 + end.acts.last!.stop.box.width / 2 - wide * 0.02, "\(text): gone") } }
        }
    }

    /// With nothing before it, or nothing after it, there is a break all the same, however short.
    func testABreakAtEitherEndOfASong() throws {
        let line = PosterStageTests.line(seven, from: 20)
        for t in [0.5, 6, 14, 18.5] { XCTAssertNotNil(Shear.Play(rest(t, takes: 0, gives: 19.88, before: nil, after: line), before: nil, after: plan(line))) }
        for t in [18.8, 19.0, 19.5, 19.8] { XCTAssertNotNil(Shear.Play(rest(t, takes: 18.68, gives: 19.88, before: line, after: line), before: plan(line), after: plan(line))) }
        for t in [23.5, 40, 400] {
            let play = try XCTUnwrap(Shear.Play(rest(t, takes: 23.4, gives: .infinity, before: line, after: nil), before: plan(line), after: nil))
            XCTAssertTrue((0..<Shear.bands).contains { play.away(play.acts.count - 1, $0) != nil }, "\(t)")
        }
    }

    /// The music it follows: up and down in its own time, the same twice in one frame, and with two screens a little apart.
    func testTheBandsFollowTheMusicSmoothly() {
        func loud(_ t: Double, _ much: Double) -> PosterRest { var now = rest(t, takes: 0, gives: 60, before: nil, after: PosterStageTests.line(seven, from: 60.2)); now.bands = [Double](repeating: much, count: 16); now.level = much; return now }
        var music = Shear.Music(loud(1, 0))
        XCTAssertEqual(music.slow, [0, 0, 0, 0])
        music = music.next(loud(1 + 1.0 / 60, 1)); XCTAssertLessThan(music.slow[0], 0.05); XCTAssertGreaterThan(music.quick[0], music.slow[0])
        let same = music.next(loud(1 + 1.0 / 60, 0)); XCTAssertEqual(same.slow, music.slow); XCTAssertEqual(music.next(loud(1.01, 0)).slow, music.slow)
        for f in 2...90 { music = music.next(loud(1 + Double(f) / 60, 1)) }
        XCTAssertGreaterThan(music.slow[0], 0.95)
    }
}
