import SwiftUI
import XCTest
import simd
@testable import VersoCustom

/// Scattered, Spoken and Cutout set their readings, the voices behind the lead
/// and their breaks themselves (the owner, 26 Dec 2026: these are to be part
/// of each layout).
@MainActor
final class WordsRestTests: XCTestCase {
    private let layouts: [LyricComposition] = [.scattered, .spoken, .cutout]
    private func words(_ text: String, from start: Double = 1, each: Double = 0.4) -> [LyricsFetcher.Word] {
        text.split(separator: " ").enumerated().map { .init(text: String($1), start: start + Double($0) * each, end: start + Double($0) * each + each * 0.92) }
    }
    private func line(_ text: String, from start: Double) -> PosterLine {
        let words = words(text, from: start)
        return PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 1, loud: false)
    }
    private func face(_ size: CGFloat = 200) -> CTFont { NSFont.systemFont(ofSize: size, weight: .heavy) as CTFont }
    private func letters(_ text: String) -> [RestLetter] {
        var all: [RestLetter] = []
        for (index, word) in text.split(separator: " ").enumerated() { all += RestLetters.letters(LooseType.set(String(word), face()), word: index, from: all.count, colour: .white) }
        return all
    }

    func testTheySetAllThree() {
        for layout in layouts { XCTAssertEqual(layout.posterSets, [.readings, .answers], layout.title) }
        XCTAssertEqual(LyricComposition.textMessages.posterSets, []); XCTAssertEqual(LyricComposition.book.posterSets, [])
    }

    // MARK: Where the words stand

    func testAWordsPlaneIsFoundFromItsCorners() {
        // Turned, half as large and seen from below: no parallelogram.
        let corners = [CGPoint(x: 100, y: 200), CGPoint(x: 150, y: 210), CGPoint(x: 96, y: 160), CGPoint(x: 140, y: 168)], map = WordMap(corners)
        for (p, corner) in zip([PosterPoint(0, 0), PosterPoint(1, 0), PosterPoint(0, -1), PosterPoint(1, -1)], corners) {
            XCTAssertEqual(map(p).x, corner.x, accuracy: 0.001); XCTAssertEqual(map(p).y, corner.y, accuracy: 0.001)
        }
        // A straight line stays one.
        let a = map(PosterPoint(0, 0)), b = map(PosterPoint(1, -1)), m = map(PosterPoint(0.5, -0.5)), cross = (b.x - a.x) * (m.y - a.y) - (b.y - a.y) * (m.x - a.x)
        XCTAssertEqual(cross, 0, accuracy: 0.01)
    }

    func testAJoinedScriptIsNotTakenApart() {
        XCTAssertEqual(letters("boats").count, 5)
        XCTAssertEqual(letters("قارب").count, 1, "a word of joined letters goes about whole")
        XCTAssertEqual(letters("夜空を").count, 3)
        // As wide as the text it is.
        let own = LooseType.set("boats", face(80)), told = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: "boats", attributes: [.font: face(80)])), nil, nil, nil) / 80
        XCTAssertEqual(own.advance, told, accuracy: 0.001)
    }

    func testAnotherWeightOfTheSameFace() {
        let light = LooseType.weighted(CTFontCreateWithName("AvenirNext-Bold" as CFString, 40, nil), .light)
        XCTAssertEqual((light as NSFont).familyName, "Avenir Next"); XCTAssertNotEqual(CTFontCopyPostScriptName(light) as String, "AvenirNext-Bold")
        XCTAssertEqual(CTFontGetSize(light), 40)
        XCTAssertFalse((light as NSFont).fontDescriptor.symbolicTraits.contains(.italic))
    }

    // MARK: Scattered

    func testABlockIsPackedWithNothingStretched() {
        let shapes = [0.6, 0.3, 1.2, 0.5, 2.4, 0.7, 0.62, 0.28, 0.9], room = CGRect(x: 10, y: 20, width: 1200, height: 520)
        for seed in 1...12 {
            let block = Lockup(shapes, in: room, gap: 16, seed: UInt64(seed)), all = block.frames.reduce(CGRect.null) { $0.union($1) }
            XCTAssertEqual(block.frames.count, shapes.count)
            for (frame, shape) in zip(block.frames, shapes) { XCTAssertEqual(Double(frame.width / frame.height), shape, accuracy: 0.001, "a letter keeps its shape") }
            XCTAssertTrue(room.insetBy(dx: -0.5, dy: -0.5).contains(all))
            XCTAssertGreaterThan(all.width * all.height, room.width * room.height * 0.55, "it fills the stage")
            for i in shapes.indices { for j in shapes.indices where j > i { XCTAssertTrue(block.frames[i].insetBy(dx: 0.5, dy: 0.5).intersection(block.frames[j].insetBy(dx: 0.5, dy: 0.5)).isEmpty, "none lies on another") } }
            let heights = block.frames.map(\.height); XCTAssertGreaterThan(heights.max()! / heights.min()!, 1.8, "of every size")
        }
        XCTAssertTrue(Lockup([], in: room, gap: 10, seed: 1).frames.isEmpty)
        XCTAssertEqual(Lockup([0.8], in: room, gap: 10, seed: 1).frames.count, 1)
    }

    /// The letters keep their order, but over and beside one another they can come to spell something else.
    func testABlockSpellsNothingRude() {
        func row(_ n: Int, _ height: CGFloat = 100) -> CGRect { CGRect(x: CGFloat(n) * 60, y: 0, width: 50, height: height) }
        XCTAssertTrue(Lockup.isRude([row(0), row(1), row(2), row(3)], ["s", "h", "i", "t"], own: "stays where it is"))
        XCTAssertTrue(Lockup.isRude([row(0), row(1), row(2, 20), row(3), row(4)], ["s", "h", "e", "i", "t"], own: "she it"), "small letters between are read over")
        XCTAssertFalse(Lockup.isRude([row(0), row(1), row(2), row(3)], ["s", "h", "i", "p"], own: "ship"))
        XCTAssertFalse(Lockup.isRude([row(0), row(1), row(2), row(3)], ["s", "e", "x", "y"], own: "sexy"), "what the line itself says stays")
        let line = "stays where we left it", all = letters(line)
        for seed in 1...20 {
            let setting = ScatteredRest.setting(all, words: false, seed: seed, room: CGRect(x: 0, y: 0, width: 1200, height: 520), mirrored: false)
            XCTAssertFalse(Lockup.isRude(setting.block.frames, all.map(\.glyph.text), own: line))
        }
    }

    func testABreakIsSetAnewEveryFewBars() {
        XCTAssertEqual(ScatteredRest.settings(1.2), [0]); XCTAssertEqual(ScatteredRest.settings(8).count, 2)
        for span in [2.0, 8, 23, 60] {
            for times in [ScatteredRest.settings(span), CutoutRest.settings(span)] {
                XCTAssertEqual(times.first, 0)
                for (a, b) in zip(times, times.dropFirst()) { XCTAssertGreaterThan(b - a, 2); XCTAssertLessThan(b - a, 9) }
                XCTAssertLessThan(times.last!, span)
            }
        }
    }

    /// The music widens a letter at the cost of those about it: the block's edges stay, and so does its light.
    func testABlockIsPressedWithinItsEdges() {
        let shapes = [0.6, 0.3, 1.2, 0.5, 2.4, 0.7, 0.62, 0.28, 0.9], block = Lockup(shapes, in: CGRect(x: 10, y: 20, width: 1200, height: 520), gap: 16, seed: 4)
        for (a, b) in zip(block.pressed(shapes.map { _ in 1 }), block.frames) { XCTAssertEqual(a.minX, b.minX, accuracy: 0.01); XCTAssertEqual(a.maxY, b.maxY, accuracy: 0.01) }
        let one = block.pressed(shapes.indices.map { $0 == 2 ? 1.6 : 0.9 }), all = one.reduce(CGRect.null) { $0.union($1) }
        for (a, b) in [(all.minX, block.box.minX), (all.maxX, block.box.maxX), (all.minY, block.box.minY), (all.maxY, block.box.maxY)] { XCTAssertEqual(a, b, accuracy: 0.01) }
        XCTAssertGreaterThan(one[2].width / one[2].height, 1.2 * 1.3)
        for i in one.indices { for j in one.indices where j > i { XCTAssertTrue(one[i].insetBy(dx: 0.5, dy: 0.5).intersection(one[j].insetBy(dx: 0.5, dy: 0.5)).isEmpty) } }
        XCTAssertEqual(ScatteredRest.press(0.4, mean: 0.4), 1); XCTAssertLessThan(ScatteredRest.press(1, mean: 0.2), 1.9); XCTAssertLessThan(ScatteredRest.press(1, mean: 0.2, word: true), ScatteredRest.press(1, mean: 0.2))
    }

    func testTheNextLinePushesTheLastOneOut() {
        let old = CGRect(x: 100, y: 0, width: 400, height: 300), new = CGRect(x: 0, y: 20, width: 600, height: 260)
        let start = ScatteredRest.push(old, new, 0, gap: 10, mirrored: false), half = ScatteredRest.push(old, new, 0.5, gap: 10, mirrored: false), end = ScatteredRest.push(old, new, 1, gap: 10, mirrored: false)
        XCTAssertEqual(start.old, old); XCTAssertEqual(start.new.width, 0); XCTAssertEqual(end.new, new); XCTAssertEqual(end.old.width, 0)
        XCTAssertEqual(half.old.minX - half.new.maxX, 10, accuracy: 0.001); XCTAssertEqual(half.new.minX, 50); XCTAssertEqual(half.old.maxX, 550)
        XCTAssertEqual(ScatteredRest.push(old, new, 0.5, gap: 10, mirrored: true).new.maxX, 550)
    }

    // MARK: Spoken

    func testTheReelsTurnAndComeToRest() {
        for span in [2.0, 9, 24, 60] {
            let (long, count) = SpokenRest.turns(span)
            XCTAssertEqual(SpokenRest.turned(0, span: span).rows, 0); XCTAssertEqual(SpokenRest.turned(span, span: span).rows, Double(count * SpokenRest.turn), accuracy: 0.0001, "it ends on a row")
            var before = 0.0, fastest = 0.0
            for t in stride(from: 0.0, through: span, by: 1 / 60.0) {
                let now = SpokenRest.turned(t, span: span); XCTAssertGreaterThanOrEqual(now.rows, before - 1e-9, "it never turns back"); fastest = max(fastest, now.rows - before); before = now.rows
            }
            XCTAssertLessThan(fastest, 0.12)
            for k in 0..<count where k > 0 { XCTAssertEqual(SpokenRest.turned(Double(k) * long, span: span).rests, 1, accuracy: 0.001); XCTAssertEqual(SpokenRest.turned(Double(k) * long, span: span).rows, Double(k * SpokenRest.turn), accuracy: 0.001) }
        }
        XCTAssertNil(SpokenRest.stay(1, span: 3), "no time for another reel"); XCTAssertNotNil(SpokenRest.stay(1, span: 9)); XCTAssertNotNil(SpokenRest.stay(4, span: 40)); XCTAssertNotNil(SpokenRest.stay(4, span: .infinity))
    }

    func testAnAnswerComesDownStandsAndGoesOn() {
        let groups = [("oh oh", 2.0, 2.6), ("hold it", 5.0, 5.8)].enumerated().map { BackingVocals.Group(id: $0, text: $1.0, start: $1.1, end: $1.2, words: self.words($1.0, from: $1.1, each: 0.3), glue: [false, false]) }
        func roll(_ time: Double) -> Double { SpokenAnswers.roll([2.0], end: 2.6, next: 5, at: time) }
        XCTAssertEqual(roll(1.5), -1); XCTAssertEqual(roll(2.5), 0, accuracy: 0.02, "it stands while it is sung"); XCTAssertEqual(roll(4.5), 1, accuracy: 0.001)
        // Of two rows the second comes down in its turn, and the first is under it then.
        XCTAssertEqual(SpokenAnswers.roll([2.0, 3.2], end: 4, next: .infinity, at: 4), 1, accuracy: 0.02)
        XCTAssertEqual(SpokenAnswers.rows([1, 1, 1.5, 0.4], in: 2.4, space: 0.3), [0..<2, 2..<4]); XCTAssertEqual(SpokenAnswers.rows([5], in: 2, space: 0.3), [0..<1])
        XCTAssertLessThan(SpokenAnswers.row(-1, first: false).down, 0); XCTAssertGreaterThan(SpokenAnswers.row(1, first: false).down, 0); XCTAssertEqual(SpokenAnswers.row(0, first: true).shown, 1)
        let life = ScatteredAnswers.life(groups[0], next: groups[1], at: 2.4, exitStart: .infinity); XCTAssertEqual(life.come, 1); XCTAssertEqual(life.gone, 0)
        XCTAssertEqual(ScatteredAnswers.life(groups[0], next: groups[1], at: 4, exitStart: .infinity).gone, 1)
        XCTAssertEqual(ScatteredAnswers.life(groups[0], next: nil, at: 3.2, exitStart: 2.6).gone, 1, "it is gone with its line")
    }

    func testTheTwoHalvesMeetAtTheMiddle() throws {
        func half(_ width: CGFloat) -> some View { Text("x").frame(width: width, height: 20) }
        var sizes: [CGSize] = []
        let view = VStack { Spine(gap: 10) { half(80); half(30) }.background(GeometryReader { p in let _ = sizes.append(p.size); Color.clear }); Spine(gap: 10) { half(80) }.background(GeometryReader { p in let _ = sizes.append(p.size); Color.clear }) }
        let host = NSHostingView(rootView: view); host.frame = CGRect(x: 0, y: 0, width: 400, height: 200); host.layoutSubtreeIfNeeded()
        XCTAssertTrue(sizes.contains { abs($0.width - 170) < 0.5 }, "as wide on either side as the wider half"); XCTAssertTrue(sizes.contains { abs($0.width - 80) < 0.5 }, "alone, a word is in the middle")
    }

    // MARK: Cutout

    func testTheScrapsHangInRows() {
        let room = CGRect(x: 0, y: 0, width: 1200, height: 520)
        for text in ["glass", "hold the line until morning", "somewhere underneath the ordinary noise of all these mornings I remember"] {
            let all = letters(text), kept = CutoutRest.hung(all, last: true), wall = CutoutRest.wall(all, kept, in: room, more: 0, seed: 3)
            XCTAssertLessThanOrEqual(kept.count, CutoutRest.most); XCTAssertEqual(wall.count, kept.count); XCTAssertEqual(kept.last, all.count - 1, "the words sung last")
            for scrap in wall { XCTAssertTrue(room.insetBy(dx: -4, dy: -24).contains(CGRect(x: scrap.top.x - scrap.wide / 2, y: scrap.top.y, width: scrap.wide, height: scrap.high)), text) }
            for (a, b) in zip(wall, wall.dropFirst()) where abs(a.top.y - b.top.y) < a.high * 0.4 { XCTAssertGreaterThan(b.top.x - b.wide / 2, a.top.x + a.wide / 2 - 1, "in the order they are read") }
            // A word starts a row, or it is a long one.
            if text.contains(" ") { for (k, pair) in zip(wall, wall.dropFirst()).enumerated() where pair.1.top.x < pair.0.top.x { XCTAssertNotEqual(all[kept[k]].word, all[kept[k + 1]].word, text) } }
        }
        XCTAssertLessThan(CutoutRest.lift(1, 0, 0), 1.1); XCTAssertGreaterThanOrEqual(CutoutRest.lift(0, 1.2, 0.3), 0)
    }

    func testThePapersAreAsLightAsTheLabel() {
        let tones = CutoutPapers.tones(OKLab(l: 0.8, chroma: 0.12, hue: 2)), grey = CutoutPapers.tones(OKLab(l: 0.7, chroma: 0.005, hue: 1))
        XCTAssertEqual(tones.count, 3); for tone in tones { XCTAssertEqual(tone.l, 0.8, accuracy: 0.001) }
        for tone in grey { XCTAssertGreaterThan(tone.chroma, 0.05, "never only grey") }
    }

    // MARK: The readings

    func testAReadingGoesToTheWordItIsOf() {
        let sung = words("夜空を 泳ぐ 紙の 舟"), reading = [("yozora-o", 1.0), ("oyogu", 1.4), ("fune", 2.2)].enumerated().map { SungCaption.Word(id: $0, text: $1.0, start: $1.1, end: $1.1 + 0.3) }
        let beside = LyricLineView.beside(reading, sung)
        XCTAssertEqual(sung.map { beside[$0.presentationID] }, ["yozora-o", "oyogu", nil, "fune"])
    }

    /// Large enough to sing from: 2.6 % of the screen's height, with the word that is being sung.
    func testReadingsAreLargeEnough() {
        let screen = CGSize(width: 1440, height: 900), base = LyricViewportMetrics(size: screen).baseSize, sung = words("夜空を その 舟"), settings = VersoCustom.Settings.shared
        let readings = Dictionary(uniqueKeysWithValues: zip(sung.map(\.presentationID), ["yozora-o", "sono", "fune"]))
        let identity = LyricFontIdentity(settings: settings)
        let scattered = ScatteredTypography.layout(.init(words: sung, baseSize: base, style: .forLine(1), mood: .neutral, composition: .scattered, fontIdentity: identity, readings: readings), settings: settings)
        for run in scattered.runs { XCTAssertGreaterThan(CTFontGetSize(run.readingFace!), screen.height * 0.026, run.label) }
        for layout in [LyricComposition.spoken, .cutout] {
            for word in SpokenTypography.prepare(.init(words: sung, baseSize: base * layout.rollingSizeShare, mood: .neutral, composition: layout, fontIdentity: identity, readings: readings), settings: settings) {
                XCTAssertGreaterThan(CTFontGetSize(word.readingFace!), screen.height * 0.026, "\(layout.title) \(word.source.text)")
            }
        }
        XCTAssertEqual(SpokenReading.awaited(at: 4, start: 10, eligible: 3), 0, "not long before it is sung"); XCTAssertEqual(SpokenReading.awaited(at: 3.5, start: 4, eligible: 3), 1, accuracy: 0.001, "it waits before its word is there")
    }

    // MARK: A break

    private func ink(_ view: some View, _ size: CGSize = CGSize(width: 720, height: 400)) throws -> [UInt8] {
        let renderer = ImageRenderer(content: view.environment(\.lyricInk, LyricInk()).frame(width: size.width, height: size.height).background(.black)); renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage), w = Int(size.width), h = Int(size.height); var bytes = [UInt8](repeating: 0, count: w * h)
        CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(origin: .zero, size: size))
        return bytes
    }
    private func rest(_ time: Double, takes: Double = 10, gives: Double = 24, before: PosterLine?, after: PosterLine?, still: Bool = false, loud: Double = 0.5) -> PosterRest {
        PosterRest(time: time, takes: takes, gives: gives, before: before, after: after, room: PosterRoom(stage: CGSize(width: 640, height: 324), reach: CGSize(width: 40, height: 38), unit: 40), unit: 40, reduceMotion: still, bands: (0..<16).map { _ in loud }, level: loud, beat: 0.3)
    }

    /// With nothing before it, with nothing after it, short and endless: there is something there, and it is not the same all the time.
    func testEveryBreakIsDrawn() throws {
        let before = line("paper boats on a river", from: 6), after = line("made of glass", from: 24)
        for layout in layouts {
            for (name, a, b, gives) in [("between", before, after, 24.0), ("opening", nil, after, 24), ("end", before, nil, .infinity), ("one word", line("home", from: 9), line("gone", from: 24), 24)] as [(String, PosterLine?, PosterLine?, Double)] {
                let some = try [13.0, 18.0].map { try ink(layout.posterRest(rest($0, gives: gives, before: a, after: b)).frame(width: 640, height: 324)) }
                for picture in some { XCTAssertGreaterThan(picture.filter { $0 > 60 }.count, 500, "\(layout.title), \(name)") }
                XCTAssertGreaterThan(zip(some[0], some[1]).filter { abs(Int($0) - Int($1)) > 60 }.count, 200, "\(layout.title), \(name): it goes on")
            }
            // In a second and a fifth it has come and gone, and nothing has failed.
            for t in stride(from: 10.0, to: 11.2, by: 0.1) { _ = try ink(layout.posterRest(rest(t, gives: 11.2, before: before, after: after)).frame(width: 640, height: 324)) }
            // The next line's first word has the stage to itself in the end.
            let late = try ink(layout.posterRest(rest(23.97, before: before, after: after)).frame(width: 640, height: 324)), middle = try ink(layout.posterRest(rest(16, before: before, after: after)).frame(width: 640, height: 324))
            XCTAssertLessThan(late.filter { $0 > 60 }.count, middle.filter { $0 > 60 }.count / 4, layout.title)
        }
    }

    func testWithReduceMotionItStandsStill() throws {
        let before = line("paper boats on a river", from: 6), after = line("made of glass", from: 24)
        for layout in layouts {
            let one = try ink(layout.posterRest(rest(14, before: before, after: after, still: true, loud: 0.1)).frame(width: 640, height: 324))
            let other = try ink(layout.posterRest(rest(19, before: before, after: after, still: true, loud: 0.9)).frame(width: 640, height: 324))
            XCTAssertGreaterThan(one.filter { $0 > 60 }.count, 500, layout.title)
            XCTAssertLessThan(zip(one, other).filter { abs(Int($0) - Int($1)) > 8 }.count, 20, "\(layout.title): neither time nor the music moves it")
        }
    }

    /// The last frame of the line and the first of the break are the same picture.
    func testNothingJumpsWhereABreakBegins() throws {
        let music = FakeMusicApp(); music.queue = [FakeMusicApp.Song(id: "00000000000000D1", name: "Paper Harbour", artist: "Made Up", album: "Two Voices")]; music.position = 3
        let harness = PlayerHarness(music: music); harness.start()
        let model = LyricsViewModel.shared, settings = VersoCustom.Settings.shared, extras = LunalyrExtras.shared
        let saved = (model.lines, model.plainLines, model.notFound, model.isLoading, settings.lyricComposition, extras.lyricsHidden); defer { (model.lines, model.plainLines, model.notFound, model.isLoading, settings.lyricComposition, extras.lyricsHidden) = saved }
        model.plainLines = []; model.notFound = false; model.isLoading = false; extras.lyricsHidden = false
        func sung(_ text: String, _ at: Double) -> LyricsFetcher.Line { let own = words(text, from: at); return LyricsFetcher.Line(start: at, end: own.last!.end, text: text, words: own, isInstrumental: false, wordTimed: true) }
        model.lines = [sung("paper boats on a river", 1), sung("made of sand", 3.4), sung("nothing falls", 15)]
        let size = CGSize(width: 960, height: 600), m = LyricViewportMetrics(size: size), takes = model.lines[1].end + 0.12
        // (Later than any jump in a song another test has made: a stage before that is still coming up.)
        let wall = Date.timeIntervalSinceReferenceDate + 1000
        for layout in layouts {
            settings.lyricComposition = layout
            // (A quarter of the size: letters as outlines and as text differ at their very edges.)
            func picture(_ t: Double) throws -> [UInt8] {
                let view = LyricLayer(time: t, baseSize: m.baseSize, maxWidth: m.stageSize.width, maxHeight: m.stageSize.height, mood: .neutral, accent: .orange, trackSeed: 1, wall: wall, palette: [], titleMode: .none)
                    .environment(\._accessibilityReduceMotion, false).environmentObject(harness.monitor).environment(\.lyricInk, LyricInk()).frame(width: size.width, height: size.height).background(.black)
                // Twice, as a stage that is running has had a frame before this one.
                let renderer = ImageRenderer(content: view); renderer.scale = 2; _ = renderer.cgImage; renderer.content = view
                let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 240 * 150)
                let context = CGContext(data: &bytes, width: 240, height: 150, bitsPerComponent: 8, bytesPerRow: 240, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                context.interpolationQuality = .high; context.draw(image, in: CGRect(x: 0, y: 0, width: 240, height: 150))
                return bytes
            }
            for (name, at) in [("takes", takes)] {
                let a = try picture(at - 0.004), b = try picture(at + 0.004), lit = a.filter { $0 > 40 }.count
                XCTAssertGreaterThan(lit, 30, "\(layout.title) \(name): there is a word there")
                XCTAssertLessThan(zip(a, b).filter { abs(Int($0) - Int($1)) > 72 }.count, 6 + lit / 25, "\(layout.title) \(name)")
            }
        }
    }
}
