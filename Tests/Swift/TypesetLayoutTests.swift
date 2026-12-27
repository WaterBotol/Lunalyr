import simd
import SwiftUI
import XCTest
@testable import VersoCustom

/// The pages that hold a mix together (`TypesetLayout`). Every lyric here is invented.
@MainActor
final class TypesetLayoutTests: XCTestCase {
    private typealias Layout = TypesetLayout
    private let types = LyricMix.all.map(\.type)
    private func room(_ wide: Double = 1200, _ tall: Double = 640, reach: Double = 100, _ type: MixType? = nil) -> PosterRoom {
        PosterRoom(stage: CGSize(width: wide, height: tall), reach: CGSize(width: reach, height: 60), unit: 90, type: type ?? types[0])
    }
    private func plan(_ line: PosterLine, _ room: PosterRoom, _ form: Layout.Form) -> Layout.Plan { PosterFace.with(room.own) { Layout.set(line, in: room, as: form, star: Layout.star(line)) } }
    private let lines = ["home", "hold on", "somebody is walking to the harbour", "marble engines follow every river", "tiny compasses are turning north", "nobody has counted all of the bridges yet", "carry it home again",
                         "I would have told you if you had only asked me to stay a little longer than that", "incomprehensibilities everywhere", "夜空を 泳ぐ 紙の 舟", "종이배 하나 띄워 보낸 밤", "قارب من ورق في النهر", "to the of a", "oh oh oh oh"]

    /// Every arrangement that is picked for a line has all its words on it, on the screen, none over another.
    func testEveryPageFits() {
        for (n, size) in [(1200.0, 640.0, 100.0), (900, 640, 60), (2200, 620, 300), (520, 1000, 30)].enumerated() { for type in n == 0 ? types : [types[0]] {
            let room = room(size.0, size.1, reach: size.2, type), screen = room.screen.insetBy(dx: -1, dy: -1)
            for text in lines { for loud in [false, true] {
                let line = PosterStageTests.line(text, beat: 0.4, loud: loud), star = Layout.star(line)
                for form in Layout.Form.allCases where Layout.suits(form, line, star) {
                    let plan = plan(line, room, form), note = "\(text) as \(form) in \(type.large) on \(size)"
                    XCTAssertEqual(plan.spots.map(\.word.id), line.words.map(\.id), note)
                    for (i, spot) in plan.spots.enumerated() {
                        if !Layout.runs(form) { XCTAssertTrue(screen.contains(spot.box), "\(note): \(spot.word.text) at \(spot.box)") }
                        XCTAssertGreaterThan(min(spot.box.width, spot.box.height), 1.5, note)
                        // (Of words on a curve or a slant the boxes say little.)
                        for other in plan.spots.dropFirst(i + 1) where ![.arc, .wave, .marquee, .countdown, .sticker].contains(form) {
                            let both = spot.box.intersection(other.box)
                            XCTAssertTrue(both.isNull || both.width * both.height < 0.16 * min(spot.box.width * spot.box.height, other.box.width * other.box.height), "\(note): \(spot.word.text) on \(other.word.text)")
                        }
                    }
                }
            } }
        } }
    }

    /// Wherever the camera is and whatever the page does: a word is there and all of it on the screen while it is sung, in slow songs and quick ones.
    func testEveryWordIsSeenWhileItIsSung() {
        for (n, size) in [(1200.0, 640.0, 100.0), (2200, 620, 300), (520, 1000, 30)].enumerated() { let room = room(size.0, size.1, reach: size.2, types[n]), screen = room.screen.insetBy(dx: -2, dy: -2)
            for text in lines { for beat in [0.22, 0.42, 0.9] { for seed in [0, 6] {
                let line = PosterStageTests.line(text, beat: beat, seed: seed, loud: seed == 0), star = Layout.star(line)
                for form in Layout.Form.allCases where Layout.suits(form, line, star) {
                    let plan = plan(line, room, form)
                    for (i, spot) in plan.spots.enumerated() {
                        let t = spot.word.start + min(0.26, beat * 0.9), word = Layout.placed(i, plan, Layout.now(plan, t, still: false)), box = word.box, seen = box.intersection(screen)
                        XCTAssertGreaterThan(word.there, 0.95, "\(text) as \(form), \(beat): \(spot.word.text)")
                        XCTAssertGreaterThan(seen.isNull ? 0 : seen.width * seen.height / (box.width * box.height), 0.80, "\(text) as \(form), \(beat), on \(size): \(spot.word.text) at \(box)")
                    }
                }
            } } }
        }
    }

    /// Nothing leaps: from one frame to the next no word goes further than something thrown would.
    func testNothingLeaps() {
        let room = room()
        for text in [lines[2], lines[3], lines[5]] { for form in Layout.Form.allCases {
            let line = PosterStageTests.line(text, beat: 0.4, seed: 3, loud: true), star = Layout.star(line); guard Layout.suits(form, line, star) else { continue }
            let plan = plan(line, room, form); var last: [PosterPoint?] = Array(repeating: nil, count: plan.spots.count)
            for k in 0..<Int((line.end - line.start + 1) * 120) {
                let now = Layout.now(plan, line.start - 0.3 + Double(k) / 120, still: false)
                for i in plan.spots.indices {
                    let word = Layout.placed(i, plan, now), box = word.box, at = PosterPoint(box.midX, box.midY)
                    if word.there > 0.05, let was = last[i], box.intersects(room.screen) { XCTAssertLessThan(simd_length(at - was), 150, "\(text) as \(form): \(plan.spots[i].word.text) at \(now.time - line.start)") }
                    last[i] = word.there > 0.05 ? at : nil
                }
            }
        } }
    }

    /// An action word moves on every page, in close rows only as far as its place, and an emoji is drawn with its word.
    func testActionWordsAndEmoji() throws {
        XCTAssertTrue(LyricComposition.typeset.posterActs.isSuperset(of: [.shake, .hop, .wave, .spin, .heavy]))
        XCTAssertTrue(Layout.plays(.hop, .stair)); XCTAssertFalse(Layout.plays(.hop, .pyramid)); XCTAssertTrue(Layout.plays(.shake, .pyramid))
        let room = room()
        func picture(_ form: Layout.Form, _ text: String, _ acts: Bool) throws -> [UInt8] {
            let line = PosterStageTests.line(text, beat: 0.5, loud: true), plan = plan(line, room, form), t = line.words[1].start + 0.24
            let act = PosterAct(action: .shake, start: line.words[1].start, hold: 0.45, amount: 1, steady: 1, seed: 3, rightToLeft: false)
            let stage = PosterStage(time: t, line: line, exitStart: line.end + 2, room: room, reduceMotion: false, acts: acts ? [1: act] : [:])
            let renderer = ImageRenderer(content: Canvas { context, _ in context.translateBy(x: 100, y: 60); var pen = PosterPen(context: context, ink: LyricInk(), line: line, time: t, scale: 1, acts: stage.acts); Layout.draw(plan, before: nil, after: nil, on: stage, with: &pen) }.frame(width: 1400, height: 760).background(.black))
            let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 700 * 380)
            CGContext(data: &bytes, width: 700, height: 380, bitsPerComponent: 8, bytesPerRow: 700, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 700, height: 380))
            return bytes
        }
        for form in Layout.Form.allCases {
            let text = "marble shaking engines follow rivers", line = PosterStageTests.line(text, beat: 0.5, loud: true); guard Layout.suits(form, line, Layout.star(line)) else { continue }
            let still = try picture(form, text, false), moved = try picture(form, text, true)
            XCTAssertGreaterThan(zip(still, moved).filter { abs(Int($0) - Int($1)) > 40 }.count, 60, "\(form): the word shakes")
        }
        for form in [Layout.Form.column, .marquee, .stair] {
            let with = try picture(form, "marble 🔥 engines", false), without = try picture(form, "marble engines", false)
            XCTAssertGreaterThan(with.filter { $0 > 40 }.count, 200, "\(form)"); XCTAssertNotEqual(with, without)
        }
    }

    /// A break in the singing: the camera begins and ends straight in front of a page, never leaps, and in between keeps its distance.
    func testTheBreaksCamera() {
        for span in [1.4, 3, 5, 9, 14, 31, 70] { for seed in 0..<3 {
            let begins = Layout.over(0, span, seed: seed), ends = Layout.over(span, span, seed: seed), land = Layout.landing(span, seed: seed).at
            XCTAssertEqual(simd_length(begins.at), 0, accuracy: 0.001); XCTAssertEqual(begins.near, 1, accuracy: 0.001); XCTAssertEqual(ends.near, 1, accuracy: 0.0001, "\(span)"); XCTAssertEqual(ends.roll, 0, accuracy: 0.0001)
            if span > 2.2 { XCTAssertEqual(simd_length(ends.at - land), 0, accuracy: 0.0001, "\(span)") }
            var last = begins
            for k in 1...Int(span * 60) { let now = Layout.over(Double(k) / 60, span, seed: seed); XCTAssertLessThan(simd_length(now.at - last.at), 0.09, "\(span) at \(Double(k) / 60)"); XCTAssertLessThan(abs(now.near - last.near), 0.05); last = now }
            // Back from the wall once, and near to it again only for the next line.
            if span > 6 { for k in Int(2.4 * 60)...Int((span - 1.2) * 60) { XCTAssertLessThan(Layout.over(Double(k) / 60, span, seed: seed).near, 0.56, "\(span) at \(Double(k) / 60)") } }
        } }
        XCTAssertGreaterThan(Layout.walk(.infinity, seed: 1).count, 50)
    }

    /// The wall is the song: it begins as the line stood, moves without any music, has other lines on it, and ends in the
    /// next line's page just as that stands when it is sung.
    func testTheBreakIsAWallOfTheSong() throws {
        let room = room(), line = PosterStageTests.line(lines[3], from: 40, beat: 0.4, seed: 2), next = PosterStageTests.line(lines[4], from: line.end + 12, beat: 0.4, seed: 1), before = plan(line, room, .stair)
        let song = [2, 5, 6, 0, 1].enumerated().map { PosterStageTests.line(lines[$1], from: 1 + Double($0) * 5, beat: 0.4, seed: $0) } + [PosterStageTests.line(lines[2], from: 80, beat: 0.4, seed: 9)]
        func picture(_ time: Double, _ after: Layout.Plan?, still: Bool = false, stood: Bool = false, song: [PosterLine] = [], waits coming: PosterLine? = nil) throws -> [UInt8] {
            let rest = PosterRest(time: time, takes: line.end + 0.12, gives: next.start - 0.12, before: line, after: after?.line, song: song, next: coming, room: room, reduceMotion: still)
            let renderer = ImageRenderer(content: Canvas { context, _ in context.translateBy(x: 100, y: 60)
                let later = time > line.end + 2, own = later && after != nil ? next : line; var pen = PosterPen(context: context, ink: LyricInk(), line: stood ? own : line, time: time, scale: 1, still: still)
                if stood { Layout.draw(later ? after! : before, before: nil, after: nil, on: PosterStage(time: time, line: own, exitStart: 1e6, room: room, reduceMotion: false, fromRest: later), with: &pen) }
                else { Layout.rest(before, after, on: rest, with: &pen) } }.frame(width: 1400, height: 760).background(.black))
            // (Pages are worked out two to a frame.)
            for _ in 0..<8 { _ = renderer.cgImage; renderer.scale += 0.0001 }; renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 350 * 190)
            CGContext(data: &bytes, width: 350, height: 190, bitsPerComponent: 8, bytesPerRow: 350, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 350, height: 190))
            return bytes
        }
        func lit(_ p: [UInt8]) -> Int { p.filter { $0 > 40 }.count }; func apart(_ a: [UInt8], _ b: [UInt8], _ by: Int = 60) -> Int { zip(a, b).filter { abs(Int($0) - Int($1)) > by }.count }
        let takes = line.end + 0.12, gives = next.start - 0.12, column = plan(next, room, .column), stood = try picture(takes, column, stood: true)
        XCTAssertGreaterThan(lit(stood), 500); XCTAssertLessThan(apart(stood, try picture(takes, column, song: song)), lit(stood) / 12, "it begins as the line stood")
        var last = try picture(takes + 1.4, column, song: song)
        for t in [2.2, 3.0, 5.0, 6.0, 8.0] { let now = try picture(takes + t, column, song: song); XCTAssertGreaterThan(lit(now), 300, "\(t)"); XCTAssertGreaterThan(apart(now, last), 150, "it moves: \(t)"); last = now }
        XCTAssertGreaterThan(apart(try picture(takes + 2.4, column, song: song), try picture(takes + 2.4, column)), 300, "other lines are on it")
        // Whatever page the next line is on, it waits there and is taken over where it stands.
        for form in Layout.Form.allCases where Layout.suits(form, next, Layout.star(next)) {
            let after = plan(next, room, form), waits = try picture(gives - 0.5, after, song: song), ends = try picture(gives - 0.004, after, song: song), begins = try picture(gives - 0.004, after, stood: true)
            XCTAssertGreaterThan(waits.filter { $0 > 24 }.count, 150, "\(form) waits"); XCTAssertLessThan(apart(ends, begins, 40), 60 + lit(begins) / 40, "\(form) is taken over")
        }
        XCTAssertLessThan(lit(try picture(gives - 0.004, nil, song: song, waits: next)), 20, "another layout follows")
        XCTAssertGreaterThan(try picture(gives - 0.5, nil, song: song, waits: next).filter { $0 > 24 }.count, 150, "and has its line waiting here")
        let calm = try picture(takes + 4, column, still: true, song: song); XCTAssertGreaterThan(lit(calm), 300); XCTAssertEqual(apart(calm, try picture(takes + 6, column, still: true, song: song)), 0, "Reduce Motion")
    }

    /// Reduce Motion: nothing turns, falls or runs, and each word is there once it is sung.
    func testReduceMotionStandsStill() {
        let room = room(), line = PosterStageTests.line(lines[3], beat: 0.4, loud: true), star = Layout.star(line)
        for form in Layout.Form.allCases where Layout.suits(form, line, star) && !Layout.runs(form) {
            let plan = plan(line, room, form), now = Layout.now(plan, line.words[2].start + 0.01, still: true)
            XCTAssertEqual(plan.spots.indices.map { Layout.placed($0, plan, now).there }, plan.spots.indices.map { $0 == 2 || $0 < 2 && !Layout.alone(form) ? 1 : 0 }, "\(form)")
            for i in 0...2 { let a = Layout.placed(i, plan, now).box, b = plan.spots[i].box; XCTAssertEqual(a.midX, b.midX, accuracy: 0.01, "\(form)"); XCTAssertEqual(a.midY, b.midY, accuracy: 0.01, "\(form)") }
        }
    }

    /// A page is read from its top left, as it is sung: no word stands before one sung earlier.
    func testAPageReadsInItsOwnOrder() {
        let room = room()
        for text in lines where !LyricScript.isRightToLeft(text) { for loud in [false, true] {
            let line = PosterStageTests.line(text, beat: 0.4, loud: loud), star = Layout.star(line)
            for form in [Layout.Form.split, .stair, .verse, .pyramid, .column, .billboard, .finder, .list, .field] where Layout.suits(form, line, star) {
                for (a, b) in zip(plan(line, room, form).spots, plan(line, room, form).spots.dropFirst()) {
                    XCTAssertTrue(b.at.y > a.at.y + 1 || abs(b.at.y - a.at.y) < max(a.box.height, b.box.height) && b.box.minX > a.box.minX, "\(text) as \(form): \(b.word.text) after \(a.word.text)")
                }
            }
        } }
    }

    /// Along a curve, on their sides and upright by turns: still from left to right, but for what stands alone at an edge.
    func testTurnedPagesReadInTheirOwnOrder() {
        let room = room()
        for text in lines where !LyricScript.isRightToLeft(text) { for seed in [0, 5, 7] {
            let line = PosterStageTests.line(text, beat: 0.4, seed: seed), star = Layout.star(line)
            for form in [Layout.Form.arc, .wave, .cross, .marquee] where Layout.suits(form, line, star) {
                let spots = plan(line, room, form).spots
                for (a, b) in zip(spots, spots.dropFirst()) {
                    // (On a curve a word begins where the one before has ended.)
                    if a.curve != nil { XCTAssertGreaterThan(b.along, a.along + a.type.advance * a.size, "\(text) as \(form): \(b.word.text) on \(a.word.text)") }
                    if !Layout.runs(form) || a.curve == nil { XCTAssertGreaterThan(b.box.midX, a.box.midX, "\(text) as \(form): \(b.word.text) after \(a.word.text)") }
                }
            }
        } }
        let faint = plan(PosterStageTests.line("marble engines follow every river"), room, .billboard); XCTAssertEqual(faint.ghosts.count, 1); XCTAssertEqual(faint.ghosts[0].word, faint.star)
    }

    /// A mix of little scenes goes to another with every line, and what is drawn with one belongs to its words.
    func testLittleScenes() throws {
        let mix = try XCTUnwrap(LyricMix.named("cutaways")), room = room(1200, 640, reach: 100, mix.type); XCTAssertTrue(mix.type.scenes)
        var seen: Set<Layout.Form> = []
        for seed in 0..<6 { let line = PosterStageTests.line("marble engines follow every river", beat: 0.4, seed: seed), form = PosterFace.with(room.own) { Layout.plan(line, in: room).form }; XCTAssertTrue(Layout.Form.scenes.contains(form)); seen.insert(form) }
        XCTAssertEqual(seen, Set(Layout.Form.scenes)); XCTAssertFalse(Layout.Form.scenes.contains(Layout.form(PosterStageTests.line("marble engines follow every river"), 0)))
        let line = PosterStageTests.line("marble engines follow every river", beat: 0.4)
        let route = plan(line, room, .route); XCTAssertEqual(route.play.scene.stops.count, 5); XCTAssertEqual(route.play.scene.rail.count, 10)
        for (spot, stop) in zip(route.spots, route.play.scene.stops) { XCTAssertEqual(spot.box.midX, stop.x, accuracy: spot.size * 0.2); XCTAssertFalse(spot.box.contains(CGPoint(x: stop.x, y: stop.y))) }
        let list = plan(line, room, .list); XCTAssertEqual(list.play.scene.marks.flatMap { Array($0.words) }, Array(0..<5)); for mark in list.play.scene.marks { for i in mark.words { XCTAssertFalse(mark.box.intersects(list.spots[i].box)) } }
        let finder = plan(line, room, .finder); for (i, spot) in finder.spots.enumerated() { XCTAssertTrue(Layout.found(finder, Layout.now(finder, spot.word.start + 0.30, still: false)).insetBy(dx: -2, dy: -2).contains(finder.play.frames[i]), spot.word.text) }
        let field = plan(line, room, .field), half = Layout.typed(field, Layout.now(field, field.spots[2].word.start + 0.3, still: false)); XCTAssertEqual(half.to, field.play.frames[2].maxX, accuracy: 1); XCTAssertGreaterThan(half.shift, 10)
    }

    /// The largest word is one that matters, and a held one before a short one.
    func testTheStarIsAWordThatMatters() {
        for (text, star) in [("somebody is walking to the harbour", ["somebody", "harbour", "walking"]), ("carry it home again", ["carry", "again", "home"]), ("all the lanterns", ["lanterns"]), ("I am the river", ["river"])] {
            let line = PosterStageTests.line(text); XCTAssertTrue(star.contains(line.words[Layout.star(line)].text), "\(text): \(line.words[Layout.star(line)].text)")
        }
        let words = [("stay", 1.0, 1.3), ("lanterns", 1.3, 1.6), ("low", 1.6, 4.0)].map { LyricsFetcher.Word(text: $0.0, start: $0.1, end: $0.2) }
        let held = PosterLine(runs: StageRun.make(words, glue: [false, false, false]), seed: 0, loud: false)
        XCTAssertEqual(held.words[Layout.star(held)].text, "low")
    }

    /// Lines one after another are not all set alike, and a verse is not set as a chorus.
    func testPagesChange() {
        for loud in [false, true] {
            let forms = (0..<8).map { seed -> Layout.Form in let line = PosterStageTests.line(lines[3], seed: seed, loud: loud); return Layout.form(line, Layout.star(line)) }
            XCTAssertGreaterThanOrEqual(Set(forms).count, 3); XCTAssertTrue(forms.allSatisfy((loud ? Layout.Form.loud : Layout.Form.quiet).contains))
            for (a, b) in zip(forms, forms.dropFirst()) { XCTAssertNotEqual(a, b) }
            // Nor are different lines, most of the time.
            let song = (0..<60).map { seed -> Layout.Form in let line = PosterStageTests.line([lines[2], lines[3], lines[4], lines[5], lines[6]][(seed * seed + 1) % 5], seed: seed, loud: loud); return Layout.form(line, Layout.star(line)) }
            XCTAssertLessThan(zip(song, song.dropFirst()).filter { $0 == $1 }.count, 7, "\(song)")
            XCTAssertGreaterThanOrEqual(Set(song).count, 5)
        }
    }

    /// A word or two, and more words than most pages hold, have pages of their own, not always the same.
    func testShortAndLongLinesHavePagesToo() {
        for (text, pool) in [("oh", Layout.Form.few), ("oh well", Layout.Form.few), (lines[7], Layout.Form.many), ("nobody has ever counted all of the bridges down here yet", Layout.Form.many)] { for loud in [false, true] {
            let forms = (0..<6).map { seed -> Layout.Form in let line = PosterStageTests.line(text, seed: seed, loud: loud); return Layout.form(line, Layout.star(line)) }
            XCTAssertTrue(forms.allSatisfy { pool.contains($0) }, "\(text): \(forms)"); XCTAssertTrue(Set(forms).count > 1 || text.split(separator: " ").count > 16, "\(text): \(forms)")
        } }
    }

    /// A word both pages have goes from the one to the other; small words do not.
    func testAWordBothPagesHaveFliesAcross() {
        let room = room(), one = PosterStageTests.line("carry the lantern over the water", loud: true), two = PosterStageTests.line("carry it over the wall", from: 5, seed: 1, loud: true)
        let a = plan(one, room, .pyramid), b = plan(two, room, .column), shared = Layout.shared(b, a)
        XCTAssertEqual(shared.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }.map { [$0.0, $0.1] }, [[0, 0], [2, 3]]); XCTAssertEqual(Layout.shared(b, nil), [:])
    }

    /// The user's own typeface goes before both of the mix's.
    func testTheUsersOwnTypefaceIsUsed() {
        let own = PosterOwn(name: "Rockwell-Bold"), room = PosterRoom(stage: CGSize(width: 1200, height: 640), unit: 90, own: own, type: types[0])
        XCTAssertEqual(room.own, own); XCTAssertEqual(room.type?.large, "Rockwell-Bold"); XCTAssertEqual(room.type?.small, "Rockwell-Bold")
        XCTAssertNil(PosterRoom(stage: CGSize(width: 1200, height: 640), unit: 90).own)
    }
}
