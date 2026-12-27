import simd
import SwiftUI
import XCTest
@testable import VersoCustom

/// Dynamic: another arrangement for every line, by the part of the song it is in. Every lyric here is invented.
@MainActor
final class DynamicLayoutTests: XCTestCase {
    private typealias Layout = DynamicLayout
    private static let screens = [(1512.0, 850.0), (2560, 720), (900, 1440)]
    private func room(_ wide: Double = 1512, _ tall: Double = 850, size: Double = 1.5) -> PosterRoom {
        PosterRoom(stage: CGSize(width: wide * 0.8, height: tall * 0.72), reach: CGSize(width: wide * 0.1, height: tall * 0.14), unit: 117.76 * 0.8 * size, type: Layout.type)
    }
    private static let texts = ["throw the windows open tonight", "marble engines follow every river home", "carry the lantern", "nobody counted all of the bridges we were leaving behind", "I can't believe we're leaving it's over",
                                "go", "paper boats", "a little higher", "夜空を 泳ぐ 紙の 舟", "שלום לך עיר של אור", "incomprehensibilities everywhere tonight", "oh oh oh oh oh oh oh", "we built a kingdom out of paper and it never rained again until november"]
    private func line(_ text: String, _ form: Layout.Form, _ part: SongPart = .chorus, again: Int = 0, close: Bool = false, from: Double = 1, beat: Double = 0.4, seed: Int = 0) -> PosterLine {
        var line = PosterStageTests.line(text, from: from, beat: beat, seed: seed); line.place = PosterPlace(part: part, row: 1, rows: 5, visit: again % 2)
        line.place?.cue = Layout.Cue(form: form, again: again, close: close, run: 1); return line
    }
    private func plan(_ line: PosterLine, _ room: PosterRoom) -> Layout.Plan { PosterFace.with(room) { Layout.plan(line, in: room) } }
    private func stage(_ line: PosterLine, _ room: PosterRoom, at time: Double, comes: Double? = nil, goes: Double? = nil) -> PosterStage {
        PosterStage(time: time, line: line, comes: comes, goes: goes, exitStart: line.end + 1, room: room, reduceMotion: false)
    }
    /// Every page there is: every arrangement, for every line that suits it, in every shape of screen.
    private func each(_ screens: [(Double, Double)] = screens, _ run: (Layout.Plan, String) -> Void) {
        for (wide, tall) in screens { let room = room(wide, tall); for form in Layout.Form.allCases { for (k, text) in Self.texts.enumerated() { for again in 0..<3 {
            let part = [SongPart.chorus, .verse, .build, .bridge][(k + again) % 4], line = line(text, form, part, again: again, close: again == 1)
            guard Layout.suits(form, line) else { continue }
            run(plan(line, room), "\(form), line \(k), \(part) \(again), \(Int(wide)) wide")
        } } } }
    }

    /// Any mix can take any one of the arrangements by itself: a line in it is that page, in the mix's own typeface.
    func testAMixCanTakeOneArrangementByItself() throws {
        XCTAssertTrue(EveryLineLayout.one)
        for form in Layout.Form.allCases {
            guard let text = Self.texts.first(where: { Layout.suits(form, line($0, form, .verse)) }) else { XCTFail("no line for \(form)"); continue }
            var line = PosterStageTests.line(text); line.place = PosterPlace(part: .chorus, row: 1, rows: 4).with(form)
            let welded = EveryLineLayout.plan(line, in: room()), plan = try XCTUnwrap(welded.plan as? Layout.Plan, "\(form)")
            XCTAssertEqual(welded.kind, .dynamic); XCTAssertEqual(plan.form, form)
            for page in [plan.page, plan.whole].compactMap({ $0 }) {
                XCTAssertFalse(page.cuts.isEmpty, "\(form)")
                XCTAssertTrue(page.form.isPath || plan.room.screen.insetBy(dx: -1, dy: -1).contains(page.frame), "\(form): \(page.frame)")
            }
        }
    }

    // MARK: Which arrangement

    /// It hears the parts of a song by the breaths in it: a stretch that is mostly sung again is a chorus, a short one that leads
    /// into a chorus a build, the last other one after two choruses a bridge.
    func testItHearsThePartsByTheBreathsBetween() {
        let verse = LyricMixTests.verseOne, chorus = LyricMixTests.chorus
        let song = LyricMixTests.song([verse, chorus, LyricMixTests.verseTwo, chorus, LyricMixTests.bridge, chorus].joined(separator: "/|/")), places = Layout.heard(song)
        XCTAssertEqual(places.map(\.part), [SongPart](repeating: .verse, count: 6) + [SongPart](repeating: .chorus, count: 4) + [SongPart](repeating: .verse, count: 6) + [SongPart](repeating: .chorus, count: 4) + [SongPart](repeating: .bridge, count: 4) + [SongPart](repeating: .chorus, count: 4))
        XCTAssertEqual([places[0], places[6], places[10], places[16], places[24]].map(\.visit), [0, 0, 1, 1, 2]); XCTAssertEqual(places[6..<10].map(\.row), [0, 1, 2, 3]); XCTAssertEqual(places[9].rows, 4)
        XCTAssertEqual(places[6].last, .verse); XCTAssertEqual(places[9].next, .verse); XCTAssertNil(places[27].next)
        // Two lines before a chorus build up to it; and so does the first half of a refrain that is sung in two breaths.
        let short = Layout.heard(LyricMixTests.song(verse + "/|/copper kettles hum/winter packs its cases/|/" + chorus))
        XCTAssertEqual(short[6].part, .verse, "nothing is sung again here, so nothing is a chorus")
        let halves = Layout.heard(LyricMixTests.song("carry the lantern home/louder than thunder/|/carry it over the water/carry it home again/|/" + verse + "/|/carry the lantern home/louder than thunder/|/carry it over the water/carry it home again", pause: 3.5))
        XCTAssertEqual(halves.map(\.part), [.build, .build, .chorus, .chorus] + [SongPart](repeating: .verse, count: 6) + [.build, .build, .chorus, .chorus])
        XCTAssertTrue(Layout.heard([]).isEmpty)
    }

    func testThePartOfTheSongSaysWhichArrangement() throws {
        let lines = LyricMixTests.song(LyricMixTests.whole, rest: 0.6), mix = try XCTUnwrap(LyricMix.named("dynamic"))
        XCTAssertFalse(mix.paints); XCTAssertFalse(Weld.based(.dynamic)); XCTAssertFalse(LyricComposition.dynamic.paintsGround)
        var paths = 0, verses = 0, seen: Set<Layout.Form> = []
        for seed in 0..<60 {
            let places = LyricMixPlan.make(mix, lines: lines, seed: seed).places, cues = places.compactMap(\.cue)
            XCTAssertEqual(cues.count, lines.count); XCTAssertEqual(places, LyricMixPlan.make(mix, lines: lines, seed: seed).places, "the same every time")
            for (i, cue) in cues.enumerated() {
                let note = "seed \(seed), line \(i)", part = places[i].part
                seen.insert(cue.form)
                if cue.form.isPath { XCTAssertEqual(part, .verse, note) } else if ![.cut, .hero, .giant].contains(cue.form) { XCTAssertTrue(Layout.pool(part).contains(cue.form), "\(note): \(cue.form) in a \(part)") }
                guard i > 0 else { continue }
                let last = cues[i - 1]
                if cue.goesOn { XCTAssertEqual(cue.form, last.form, note); XCTAssertEqual(cue.run, last.run, note) } else { XCTAssertNotEqual(cue.form, last.form, note) }
                XCTAssertFalse(cue.form.isTitle && last.form.isTitle, "\(note): two titles running")
            }
            // Of three lines set down one after another one is a title, where any of them could be.
            for i in lines.indices.dropFirst(2) where places[i].section == places[i - 2].section && !places[i].cue!.form.isPath { XCTAssertTrue((i - 2...i).contains { cues[$0].form.isTitle } || !(i - 2...i).contains { k in Layout.pool(places[k].part).contains { $0.isTitle && Layout.fits($0, PosterStageTests.line(lines[k].text)) } }, "seed \(seed), line \(i)") }
            // A chorus line that comes back is not the very same picture again, nor does it come on in the same way.
            for (i, line) in lines.enumerated() { for j in lines.indices where j > i && lines[j].text == line.text && places[i].part == .chorus && places[j].part == .chorus { XCTAssertTrue(cues[i].form != cues[j].form || cues[i].entrance != cues[j].entrance, "seed \(seed), lines \(i) and \(j)") } }
            for (a, b) in zip(cues, cues.dropFirst()) { XCTAssertNotEqual(a.entrance, b.entrance, "seed \(seed)") }
        }
        // Two verses in five are a path, each by itself; words that come back are never outlines.
        let slow = LyricMixTests.song(LyricMixTests.whole, rest: 3.7)
        for seed in 0..<600 {
            let places = LyricMixPlan.make(mix, lines: slow, seed: seed).places
            for (i, place) in places.enumerated() {
                XCTAssertEqual(place.cue!.solid, slow.filter { $0.text == slow[i].text }.count > 1, "line \(i)")
                if place.part == .verse, place.row == 0 { verses += 1; if place.cue!.form.isPath { paths += 1 } }
            }
        }
        XCTAssertGreaterThan(verses, 600); XCTAssertEqual(Double(paths) / Double(verses), 0.4, accuracy: 0.05, "two in five")
        XCTAssertGreaterThan(seen.count, 22, "many of them in one song")
        // Sixty of them come up somewhere, as the mix says of itself.
        let used = [SongPart.verse, .build, .chorus, .bridge].reduce(into: Layout.Form.paths.union([.hero, .giant, .cut, .centre, .flow])) { $0.formUnion(Layout.pool($1)) }
        XCTAssertEqual(used, Set(Layout.Form.allCases).subtracting([.chaos, .pillars, .scatter])); XCTAssertEqual(used.count, 60); XCTAssertTrue(mix.detail.contains("sixty"))
        for part in [SongPart.verse, .build, .chorus, .bridge] { XCTAssertTrue(Set(Layout.pool(part)).isDisjoint(with: [.chaos, .pillars, .scatter])); XCTAssertEqual(Set(Layout.pool(part)).count, Layout.pool(part).count) }
    }

    /// Whatever a line is like, there is an arrangement for it, whole or timed as one.
    func testEveryLineIsSuited() {
        for part in [SongPart.verse, .build, .chorus, .bridge] { for count in 1...24 { for beat in [0.12, 0.4] {
            var line = PosterStageTests.line((0..<count).map { ["paper", "of", "lanterns", "incomprehensibilities"][$0 % 4] }.joined(separator: " "), beat: beat)
            line.place = PosterPlace(part: part, row: 0, rows: 4)
            XCTAssertTrue(count <= 2 || Layout.pool(part).contains { Layout.suits($0, line) }, "\(count) words in a \(part)")
            XCTAssertTrue(Layout.suits(Layout.cue(line).form, line))
        } } }
    }

    /// The large word is the longest that says something, the first of several.
    func testTheLargeWordIsTheLongest() {
        for (text, word) in [("will you carry the lantern to me", 4), ("everything between us", 0), ("oh paper boats", 1), ("I", 0)] {
            XCTAssertEqual(Layout.key(PosterStageTests.line(text)), word, "\(word)")
        }
    }

    // MARK: Pages

    /// The owner, 27 Dec 2026: "a word should never be read down to up and reading up to down on words with an apostrophe is
    /// real bad".
    func testNothingIsReadUpwards() {
        each { plan, note in
            for page in [plan.page, plan.whole].compactMap({ $0 }) where page.hub == nil { for cut in page.cuts {
                XCTAssertGreaterThan(sin(cut.angle), -0.70, "\(note): word \(cut.word.id) is read upwards")
                XCTAssertGreaterThan(cos(cut.angle), -0.45, "\(note): word \(cut.word.id) stands on its head")
                if abs(sin(cut.angle)) > 0.75 { XCTAssertTrue(Layout.stands(cut.word.text), "\(note): word \(cut.word.id) stands on end") }
            } }
        }
        // A wheel takes its words with it: each is gone before it is read upwards, and does not come back when all has gone round.
        for text in ["paper boats lean on glass", "seven amber lanterns wander over the quiet copper harbour before winter comes"] {
            let hub = plan(line(text, .wheel, .verse), room(1512, 850)), words = hub.line.words
            XCTAssertNotNil(hub.page.hub)
            for t in stride(from: words[0].start, through: words.last!.start + 3, by: 0.05) {
                guard let view = Layout.view(hub.page.keys, t)?.transform else { XCTFail("no view"); break }
                for cut in hub.page.cuts where cut.word.start - 0.12 <= t {
                    let seen = Layout.round(hub.page.cuts.firstIndex { $0.word.id == cut.word.id }!, hub.page, t, view, true), turn = cut.angle + atan2(view.b, view.a)
                    if seen > 0.02 { XCTAssertGreaterThan(sin(turn), -0.75, "\(text), \(t): word \(cut.word.id)"); XCTAssertGreaterThan(cos(turn), -0.3, "\(text), \(t): word \(cut.word.id)") }
                }
            }
        }
        for k in -40...40 { let turn = Layout.Setter.legible(Double(k) * 0.1); XCTAssertGreaterThan(sin(turn), -0.70); XCTAssertGreaterThan(cos(turn), -0.45) }
        XCTAssertFalse(Layout.stands("don't")); XCTAssertFalse(Layout.stands("夜空")); XCTAssertTrue(Layout.stands("lantern"))
    }

    /// Every word of the line is on its page once, in the order it is sung, within the screen, and no letter lies in another word.
    func testAPageHasAllItsWordsInTheirPlaces() {
        each { plan, note in
            let page = plan.whole ?? plan.page, ids = page.cuts.map(\.word.id).filter { _ in true }
            if page.form == .initial { XCTAssertEqual(Set(ids).count, plan.line.words.count, note) } else { XCTAssertEqual(ids.sorted(), Array(plan.line.words.indices), note) }
            XCTAssertTrue(plan.room.screen.insetBy(dx: -1, dy: -1).contains(page.frame), "\(note): \(page.frame) on \(plan.room.screen)")
            for (i, a) in plan.page.cuts.enumerated() { for b in plan.page.cuts[(i + 1)...] where a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame) {
                XCTAssertFalse(a.path.cgPath.intersects(b.path.cgPath), "\(note): words \(a.word.id) and \(b.word.id)")
            } }
        }
    }

    /// Letters are large enough to be read from across the room, and an outline is only for large ones.
    func testNothingIsTooSmallToBeRead() {
        each { plan, note in
            guard plan.line.words.count <= 10 else { return }
            for cut in plan.page.cuts where cut.look != .small && cut.type.cap > 0 {
                let tall = cut.size * cut.type.cap / min(plan.room.screen.height, plan.room.screen.width)
                XCTAssertGreaterThan(tall, 0.018, "\(note): word \(cut.word.id)")
            }
        }
    }

    /// The word being sung is on the screen, wherever the view has got to, and is larger where the view is close.
    func testTheWordBeingSungIsSeen() {
        var close = 0
        each { plan, note in
            let screen = plan.room.screen, page = plan.page
            for cut in page.cuts where !(page.form == .initial && cut.block == 0) {
                for late in [0.12, 0.3] {
                    let t = cut.word.start + late, stage = stage(plan.line, plan.room, at: t), box = cut.path.applying(Layout.seen(plan, nil, nil, stage)).boundingRect, part = box.intersection(screen)
                    let share = part.isNull ? 0 : part.width * part.height / max(1, box.width * box.height)
                    XCTAssertGreaterThan(share, late < 0.2 ? 0.5 : 0.9, "\(note): word \(cut.word.id) after \(late) s")
                }
            }
            if page.shot != .none { close += 1; XCTAssertGreaterThanOrEqual(page.zoom, 1.3, note) }
        }
        XCTAssertGreaterThan(close, 40)
    }

    /// Words along the edges of the screen are not left cut in two: with the last one all of the page is seen.
    func testAFrameIsSeenWholeAtItsEnd() {
        var close = 0
        for form in [Layout.Form.frame, .ring] { for text in Self.texts { for again in 0..<6 {
            let line = line(text, form, again: again, close: true)
            guard Layout.suits(form, line) else { continue }
            let plan = plan(line, room()), last = line.words.last!.start; if plan.page.shot != .none { close += 1 }
            for cut in plan.page.cuts {
                let box = cut.path.applying(Layout.seen(plan, nil, nil, stage(line, plan.room, at: last + 0.6))).boundingRect
                XCTAssertTrue(plan.room.screen.insetBy(dx: -4, dy: -4).contains(box), "\(form) \(again): word \(cut.word.id)")
            }
        } } }
        XCTAssertGreaterThan(close, 6)
    }

    /// In a short pause the page stays where the line left it, on the path as well; a long one shows all of a line of the path.
    func testAPageStaysUpInAShortPause() {
        each([Self.screens[0]]) { plan, note in
            let t = plan.line.end + 1.6, seen = Layout.seen(plan, nil, nil, stage(plan.line, plan.room, at: t))
            var rest = PosterRest(time: t, takes: t, gives: .infinity, before: plan.line, after: nil, room: plan.room, reduceMotion: false); rest.stays = true
            let short = Layout.rests(plan, rest)
            for at in [CGPoint(x: 0, y: 0), CGPoint(x: 1512, y: 850)] {
                let a = at.applying(seen), b = at.applying(short.view)
                XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 6, note)
            }
            XCTAssertEqual(short.page.cuts.count, plan.page.cuts.count, note)
            rest.stays = false
            if plan.form.isPath { let long = Layout.rests(plan, rest); XCTAssertTrue(long.view.isIdentity, note); for cut in long.page.cuts { XCTAssertTrue(plan.room.screen.insetBy(dx: -4, dy: -4).contains(cut.path.boundingRect), note) } }
        }
    }

    // MARK: Movement

    /// No word is there before it is sung (but for two that rush at each other), and each is all there just after.
    func testAWordComesWithTheVoice() {
        each([Self.screens[0]]) { plan, note in
            for cut in plan.page.cuts where plan.page.entrance != .collide {
                XCTAssertEqual(Layout.there(cut, plan.page, plan, .init(time: cut.word.start - Layout.seen(plan.page) - 0.001)), 0, note)
                XCTAssertEqual(Layout.there(cut, plan.page, plan, .init(time: cut.word.start + 0.031)), 1, accuracy: 0.001, note)
                // (With Reduce Motion it is simply there from its onset.)
                XCTAssertEqual(Layout.there(cut, plan.page, plan, .init(time: cut.word.start - 0.01, still: true)), 0); XCTAssertEqual(Layout.there(cut, plan.page, plan, .init(time: cut.word.start, still: true)), 1)
            }
        }
    }

    /// What is left of its way on when a word shows is a settle, not a flight; every way on ends where the word stands; and
    /// nothing moves with Reduce Motion, nor the first word of a line that was there before it is sung.
    func testAWordSettlesInItsPlace() {
        let room = room(), line = line("marble engines follow every river home", .stack, beat: 0.6)
        for style in Layout.Entrance.allCases {
            var plan = plan(line, room); plan.page.entrance = style
            for cut in plan.page.cuts {
                func off(_ t: Double) -> Double { let p = CGPoint(x: cut.mid.x, y: cut.mid.y), q = p.applying(Layout.comes(cut, plan.page, plan, .init(time: t)).move); return hypot(q.x - p.x, q.y - p.y) }
                XCTAssertEqual(off(cut.word.start + 1.2), 0, accuracy: 0.01, "\(style)")
                if style != .collide { XCTAssertLessThan(off(cut.word.start + 0.02), 0.13 * room.screen.width, "\(style)") }
                XCTAssertNil(Layout.comes(cut, plan.page, plan, .init(time: cut.word.start + 1.2)).through, "\(style)")
                XCTAssertTrue(Layout.comes(cut, plan.page, plan, .init(time: cut.word.start, still: true)).move.isIdentity)
            }
            var waits = Layout.Moment(time: line.start); waits.waits = true
            let first = plan.page.cuts[0], come = Layout.comes(first, plan.page, plan, waits)
            XCTAssertTrue(come.move.isIdentity && come.through == nil, "\(style)"); XCTAssertEqual(Layout.there(first, plan.page, plan, waits), 1)
        }
    }

    /// One page is gone before the next one's first word shows.
    func testAPageIsGoneBeforeTheNextOneBegins() {
        let room = room(), a = line("throw the windows open tonight", .stack), b = line("carry the lantern", .hero, from: a.end + 0.4), one = plan(a, room), comes = a.end
        XCTAssertEqual(Layout.stays(one, nil, stage(a, room, at: comes, goes: comes)), 1)
        XCTAssertLessThan(Layout.stays(one, nil, stage(a, room, at: comes + 0.12, goes: comes)), 0.2)
        XCTAssertEqual(Layout.stays(one, nil, stage(a, room, at: comes + Layout.clears, goes: comes)), 0)
        let two = plan(b, room); var now = Layout.Moment(time: comes + Layout.clears - 0.04); now.held = comes + Layout.clears - 0.04
        XCTAssertEqual(Layout.there(two.page.cuts[0], two.page, two, now), 0)
    }

    /// Two lines on a path are seen from the very same place all through, so that neither leaps; and the view never leaps itself.
    func testThePathIsOnePlace() {
        let room = room(), shapes = Layout.Form.allCases.filter(\.isPath), t0 = 1.0
        for a in shapes { for b in shapes {
            let one = line("paper boats lean on glass", a, .verse, from: t0, beat: 0.4), goes = one.end + 0.1
            var two = line("tiny harbours rattle again", b, .verse, from: goes + 0.35, beat: 0.4); two.place?.cue?.goesOn = a == b
            guard Layout.suits(a, one), Layout.suits(b, two) else { continue }
            let first = plan(one, room), second = plan(two, room), link = Layout.link(first, second)
            XCTAssertTrue(Layout.linked(first, second))
            var last: (CGPoint, CGPoint)?
            for k in 0...360 {
                let t = one.words[0].start + Double(k) / 120
                let view = Layout.seen(first, nil, second, stage(one, room, at: t, goes: goes))
                // (A spot by the word being sung, in each line's own view.)
                let spot = t < goes ? first.page.cuts.last { $0.word.start <= t }?.mid ?? first.page.cuts[0].mid : second.page.cuts[0].mid + link
                let p = CGPoint(x: spot.x, y: spot.y).applying(view)
                if t > goes {
                    let q = CGPoint(x: spot.x - link.x, y: spot.y - link.y).applying(Layout.seen(second, first, nil, stage(two, room, at: t, comes: goes)))
                    XCTAssertEqual(p.x, q.x, accuracy: 0.5, "\(a) to \(b)"); XCTAssertEqual(p.y, q.y, accuracy: 0.5, "\(a) to \(b)")
                }
                let still = CGPoint(x: first.page.cuts[0].mid.x, y: first.page.cuts[0].mid.y).applying(view)
                if let last, Layout.stays(first, second, stage(one, room, at: t, goes: goes)) > 0.05 { XCTAssertLessThan(hypot(still.x - last.1.x, still.y - last.1.y), 110, "\(a) to \(b) leaps at \(t)") }
                last = (p, still)
            }
            // The next line's words stand clear of the ones left behind.
            for x in first.page.cuts { for y in second.page.cuts where x.word.id > first.page.cuts.count - 3 && y.word.id < 2 {
                let moved = y.path.applying(CGAffineTransform(translationX: link.x, y: link.y))
                XCTAssertFalse(x.path.cgPath.intersects(moved.cgPath), "\(a) to \(b): words \(x.word.id) and \(y.word.id)")
            } }
        } }
    }

    /// A verse's older line is quieter while the next one is sung, and gone by that one's last word.
    func testALineLeftBehindIsQuieter() {
        let room = room(), a = line("paper boats lean on glass", .descent, .verse), goes = a.end, b = line("tiny harbours rattle", .along, .verse, from: goes + 0.4), one = plan(a, room), two = plan(b, room)
        XCTAssertEqual(Layout.stays(one, two, stage(a, room, at: b.words.last!.start + 0.17, goes: goes)), 0)
        XCTAssertEqual(Layout.stays(one, two, stage(a, room, at: goes + 0.36, goes: goes)), 0.60, accuracy: 0.02)
        let hub = plan(self.line("paper boats lean on glass", .wheel, .verse), room)
        XCTAssertEqual(Layout.stays(hub, two, stage(a, room, at: goes + Layout.clears, goes: goes)), 0, "a wheel would swing it across the screen")
        XCTAssertEqual(Layout.stays(one, two, stage(a, room, at: goes + Layout.timing.span, goes: goes)), 0)
    }

    /// Setting a line is quick enough to be done between two frames.
    func testALineIsSetQuickly() {
        let room = room(); _ = plan(line("marble engines follow every river home", .flow), room)
        var worst = 0.0
        for form in Layout.Form.allCases {
            let line = line("nobody counted all the bridges we left", form, again: 5); guard Layout.suits(form, line) else { continue }
            var best = Double.infinity
            for _ in 0..<3 { let began = CACurrentMediaTime(); _ = plan(line, room); best = min(best, CACurrentMediaTime() - began) }
            worst = max(worst, best)
        }
        XCTAssertLessThan(worst, 0.030)
    }
}
