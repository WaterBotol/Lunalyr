import SwiftUI
import XCTest
@testable import VersoCustom

/// Hinge, Torque, Road and Carousel: what goes with the words, and their
/// breaks. Pure functions first, then the stage itself, drawn.
@MainActor
final class BoldRestTests: XCTestCase {
    static let layouts: [LyricComposition] = [.hinge, .torque, .road, .carousel]
    static let screen = CGSize(width: 1280, height: 800)

    func testTheFourSetThemAllThemselves() {
        for layout in Self.layouts { XCTAssertEqual(layout.posterSets, [.readings, .answers], layout.title) }
        for layout in [LyricComposition.scattered, .spoken, .cutout, .book, .textMessages] { XCTAssertEqual(layout.stageSets, []) }
        XCTAssertEqual(LyricComposition.swell.posterSets, [.readings, .answers], "no layout draws a break of its own")
    }

    // MARK: Hinge

    /// The reading's face is joined to its phrase's along the edge, and to the next phrase's.
    func testTheReadingLiesOnTheNextFaceOfTheWheel() {
        var wheel = HingeWheel(height: 180); wheel.sill = 110
        for open in [1.0, 1.8] {
            wheel.open = open
            let foot = wheel.project(x: 300, y: 90, off: 0, raised: 0), head = wheel.project(x: 300, y: -55, off: 0, raised: 0, reads: true)
            XCTAssertEqual(foot.x, head.x, accuracy: 0.001); XCTAssertEqual(foot.y, head.y, accuracy: 0.001)
            let under = wheel.project(x: 300, y: 55, off: 0, raised: 0, reads: true), next = wheel.project(x: 300, y: -90, off: 1, raised: 0)
            XCTAssertEqual(under.x, next.x, accuracy: 0.001); XCTAssertEqual(under.y, next.y, accuracy: 0.001)
            XCTAssertEqual(wheel.project(x: 300, y: 40, off: 0, raised: 0).x, 300, accuracy: 0.001, "the phrase itself stays flat to the eye")
        }
        XCTAssertEqual(HingeWheel(height: 180).pitch, HingeWheel.step, accuracy: 1e-9, "without readings the wheel is as it was")
    }

    func testTheWheelTurnsFromTheLastFaceToTheNextLinesFirst() {
        for span in [1.2, 3, 8, 40] {
            let turn = HingeRest.Turn(from: 2, takes: 10, gives: 10 + span)
            XCTAssertEqual(turn.place(10), 2); XCTAssertEqual(turn.place(10 + span - 0.05), turn.to, accuracy: 0.02)
            XCTAssertGreaterThanOrEqual(turn.to, 3); XCTAssertEqual(turn.to, turn.to.rounded())
            smooth(from: 10, for: span, most: 0.09) { turn.place($0) }
        }
        let open = HingeRest.Turn(from: 0, takes: 0, gives: .infinity)
        XCTAssertGreaterThan(open.place(60), 20)
        smooth(from: 0, for: 20, most: 0.05) { open.place($0) }
    }

    /// An answer's column rolls against the wheel, a face for each few words, and is gone after.
    func testAnAnswerRollsTheOtherWay() {
        func word(_ text: String, _ start: Double) -> StageAsideWord { StageAsideWord(run: 0, text: text, start: start, end: start + 0.3, type: StageGlyphs()) }
        let column = HingeSetting.Column(chunks: [[word("all", 5), word("the", 5.35)], [word("way", 5.7), word("home", 6.05)]], beside: 0...0, room: 100, size: 40, width: 90)
        let place = { HingeRest.columnPlace(column, leaves: .infinity, at: $0) }
        XCTAssertEqual(place(4), -1); XCTAssertEqual(place(5.4), 0, accuracy: 0.05); XCTAssertEqual(place(6.3), 1, accuracy: 0.03)
        XCTAssertEqual(place(8), 2, accuracy: 0.01, "past its last face")
        smooth(from: 4, for: 4, most: 0.12, place)
        XCTAssertEqual(HingeRest.goes(column, leaves: 6.4), 6.4, accuracy: 1e-9, "no longer than its line")
    }

    // MARK: Carousel

    /// The thread of readings has each one in front with its word, and never jumps between.
    func testTheReadingsAreGearedToTheirWords() {
        let words = [100.0, 420, 700, 1200], readings = [60.0, 150, 420, 480]
        for (word, reading) in zip(words, readings) { XCTAssertEqual(CarouselRest.geared(word, words: words, readings: readings), reading, accuracy: 1e-9) }
        XCTAssertEqual(CarouselRest.geared(40, words: words, readings: readings), 0, accuracy: 1e-9)
        XCTAssertEqual(CarouselRest.geared(1300, words: words, readings: readings), 580, accuracy: 1e-9)
        var last = CarouselRest.geared(0, words: words, readings: readings)
        for step in 1...1400 { let now = CarouselRest.geared(Double(step), words: words, readings: readings); XCTAssertGreaterThan(now, last); XCTAssertLessThan(now - last, 1.3); last = now }
    }

    func testAnAnswersRingTurnsBack() {
        let ring = { CarouselRest.ring(start: 5, end: 6, leaves: .infinity, at: $0) }
        XCTAssertLessThan(ring(4.5), -2, "from the left"); XCTAssertLessThan(abs(ring(5.3)), 0.2, "in front as it is sung"); XCTAssertLessThan(abs(ring(6)), 0.2)
        XCTAssertGreaterThan(ring(8), 2, "and out on the right")
        smooth(from: 4, for: 5, most: 0.25, ring)
    }

    func testTheDrumTurnsToTheNextLinesFirstWord() {
        let turn = CarouselRest.Turn(from: 900, to: 5200, starts: 3, ends: 13, speed: 400)
        XCTAssertEqual(turn.place(2), 900); XCTAssertEqual(turn.place(13), 5200, accuracy: 1e-6); XCTAssertEqual(turn.place(14), 5200, accuracy: 1e-6)
        smooth(from: 2.5, for: 11, most: 10) { turn.place($0) }
    }

    // MARK: Road

    /// An answer comes nearer all the while it is there, and goes past.
    /// Whatever the music makes of their girths, the drum's rings are seen as far apart as they are wound.
    func testTheRingsOfTheDrumDoNotRunIntoEachOther() {
        let radius = 500.0, eye = 1300.0
        for tilt in [-0.11, 0, 0.11] {
            func seen(_ y: Double, _ girth: Double) -> Double {
                let deep = girth * 0.86, high = CarouselRest.laid(y, girth: girth, radius: radius, eye: eye, tilt: tilt), z = deep * cos(tilt) - high * sin(tilt) - radius
                return (high * cos(tilt) + (deep - radius * 0.55) * sin(tilt)) * eye / (eye - z)
            }
            for y in [-400.0, -100, 0, 300] { XCTAssertEqual(seen(y + 150, 380) - seen(y, 640), 150, accuracy: 0.01) }
        }
        XCTAssertEqual(CarouselRest.laid(220, girth: radius, radius: radius, eye: eye, tilt: 0), 220 * (1 + 0.14 * radius / eye), accuracy: 0.01)
    }

    /// A word comes down on its reading and never through it, and after a break the first one is there.
    func testAWordIsSetDownOnItsReading() {
        let line = Self.line("yama kawa sora", 4), read = line.words.enumerated().map { SungCaption.Word(id: $0.offset, text: $0.element.text, start: $0.element.start, end: $0.element.end) }
        var seen = 0
        for layout in [LyricComposition.hinge, .carousel] { for step in -30...30 {
            let time = line.words[1].start + Double(step) / 60
            let view = StageLyricView(words: line.words, glue: line.words.map { _ in false }, time: time, stageSize: Self.screen, baseSize: 40, mood: .neutral, composition: layout, seed: 5, reading: read)
            let runs = StageRun.make(view.words, glue: view.glue), mode = view.readWordByWord(runs)
            guard mode.reveals, !mode.chosen else { continue }
            seen += 1
            let shown = view.shownOverReading(1, of: runs, mode: mode, waiting: 0.6, size: 100)
            XCTAssertNil(shown.letters); XCTAssertLessThanOrEqual(shown.pose?.offset.height ?? 0, 0)
            if time < runs[1].start - StageMotion.lead { XCTAssertEqual(shown.opacity, 0) }
            XCTAssertEqual(view.waits(runs, waiting: 0.6), [StageLyricView.ready, 0, 0])
        } }
        XCTAssertEqual(seen, 122, "the layouts show their words as they are sung")
    }

    func testAnAnswerIsOncomingTraffic() {
        let z = { RoadGeometry.oncoming(start: 5, end: 6, leaves: .infinity, at: $0) }
        XCTAssertGreaterThan(z(4.6), 8); XCTAssertLessThan(z(5.2), 3.2); XCTAssertGreaterThan(z(5.9), 1.9); XCTAssertLessThan(z(7.6), 0.4)
        var last = z(4)
        for step in 1...240 { let now = z(4 + Double(step) / 60); XCTAssertLessThanOrEqual(now, last + 1e-9); last = now }
    }

    /// The reading lies on the road at its word's feet: nearer than the word, wider towards you, tall enough to read.
    func testAReadingIsPaintedOnTheRoad() {
        let stage = LyricViewportMetrics(size: Self.screen).stageSize, frame = RoadGeometry.Frame(stage: stage)
        let road = RoadRest.Paint(frame: frame, z: 1, middle: 0, size: 90, cap: 65, clear: 45)
        let foot = road(0, 0), head = road(0, 65)
        XCTAssertGreaterThan(head.y, frame.front); XCTAssertGreaterThan(foot.y, head.y)
        XCTAssertGreaterThan((foot.y - head.y) / Self.screen.height, 0.026)
        XCTAssertLessThan(foot.y + (Self.screen.height - stage.height) / 2, Self.screen.height * 0.97, "on the screen")
        XCTAssertGreaterThan(road(200, 0).x - road(-200, 0).x, road(200, 65).x - road(-200, 65).x)
    }

    // MARK: Torque

    /// Every storey has made whole quarters before the one that brings the next line round.
    func testTheStoreysTurnByWholeQuarters() throws {
        for span in [5.2, 9, 24, 61] {
            let quarters = TorqueRest.Quarters(span: span, since: 0), last = try XCTUnwrap(quarters.last)
            for storey in -5...5 { let y = Double(storey) / 5
                XCTAssertEqual(quarters.turned(storey, y: y, since: 0).quarters, 0)
                let turned = quarters.turned(storey, y: y, since: last - 0.02)
                XCTAssertEqual(turned.quarters, Double(turned.whole), accuracy: 0.01, "span \(span)")
                XCTAssertEqual(quarters.brings(y, since: span - 0.9), 1, accuracy: 0.02)
            }
        }
        XCTAssertNil(TorqueRest.Quarters(span: 3, since: 0).last)
    }

    /// At a song's end, where only the turns under way are reckoned, the storeys stand as if all were.
    func testTheTowerGoesOnWhereItWasAtASongsEnd() {
        for storey in -3...3 { smooth(from: 1, for: 70, most: 0.05) { TorqueRest.Quarters(span: .infinity, since: $0).turned(storey, y: Double(storey) / 3, since: $0).quarters } }
    }

    /// A reading is wrung out from where it waits, and back.
    func testAReadingIsWrungFromWhereItWaits() {
        XCTAssertEqual(TorqueRest.wrings(-0.1), 0); XCTAssertEqual(TorqueRest.wrings(0), 0); XCTAssertEqual(TorqueRest.wrings(0.32), 1, accuracy: 1e-9); XCTAssertEqual(TorqueRest.wrings(1), 0)
    }

    /// Rows with readings between them are apart by just that room.
    func testAFaceMakesRoomForItsReadings() {
        let sizes = [CGSize](repeating: CGSize(width: 200, height: 100), count: 2), inks = [TorqueFaceLayout.Ink](repeating: .init(up: 60, down: 10), count: 2)
        let laid = TorqueFaceLayout.arrange(sizes, baselines: [80, 80], rows: [[0], [1]], trailing: false, rightToLeft: false, wordGap: 10, rowGap: -5, under: [50, 40], least: 260, inks: inks)
        XCTAssertEqual(laid.size.width, 260); XCTAssertEqual(laid.size.height, 70 + 50 + 70 + 40)
        XCTAssertEqual(laid.frames[1].minY + 80, laid.frames[0].minY + 80 + 70 + 50, "baseline to baseline")
    }

    // MARK: Shared

    func testThingsInARowStayApartAndNearTheirPlaces() {
        let places = StageSpread.places([0, 10, 400], widths: [100, 100, 100], gap: 20)
        XCTAssertEqual(places[1] - places[0], 120, accuracy: 1e-9); XCTAssertEqual((places[0] + places[1]) / 2, 5, accuracy: 1e-9); XCTAssertEqual(places[2], 400, accuracy: 1e-9)
        XCTAssertEqual(StageSpread.places([5], widths: [10], gap: 1), [5]); XCTAssertEqual(StageSpread.places([], widths: [], gap: 1), [])
    }

    // MARK: Drawn

    private static func line(_ text: String, _ start: Double) -> LyricsFetcher.Line {
        let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: start + Double($0.offset) * 0.4, end: start + Double($0.offset) * 0.4 + 0.36) }
        return LyricsFetcher.Line(start: start, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
    }
    private func layer(at time: Double, still: Bool = false, _ harness: PlayerHarness) -> NSBitmapImageRep? {
        let m = LyricViewportMetrics(size: Self.screen)
        let view = LyricLayer(time: time, baseSize: m.baseSize, maxWidth: m.stageSize.width, maxHeight: m.stageSize.height, mood: .neutral, accent: .orange, trackSeed: 1, wall: 1000 + time, palette: [])
            .environmentObject(harness.monitor).environment(\._accessibilityReduceMotion, still).frame(width: Self.screen.width, height: Self.screen.height).background(Color.black)
        let renderer = ImageRenderer(content: view); renderer.scale = 0.5
        return renderer.cgImage.map(NSBitmapImageRep.init(cgImage:))
    }
    /// The share of points that differ by more than a tenth, and of those that are lit.
    private func compare(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (differ: Double, lit: Double) {
        var differ = 0, lit = 0, all = 0
        for y in stride(from: 0, to: a.pixelsHigh, by: 3) { for x in stride(from: 0, to: a.pixelsWide, by: 3) {
            let p = a.colorAt(x: x, y: y)!.brightnessComponent, q = b.colorAt(x: x, y: y)!.brightnessComponent
            all += 1; if abs(p - q) > 0.1 { differ += 1 }; if q > 0.2 { lit += 1 }
        } }
        return (Double(differ) / Double(all), Double(lit) / Double(all))
    }

    /// The break takes over the very picture the line left, draws the stage, and
    /// hands over to the next line; between them three small dots.
    func testABreakBeginsAndEndsWithoutAJump() throws {
        let music = FakeMusicApp(); music.queue = [FakeMusicApp.Song(id: "00000000000000D1", name: "Paper Harbour", artist: "Made Up", album: "Two Voices")]; music.position = 12
        let harness = PlayerHarness(music: music); harness.start()
        let model = LyricsViewModel.shared, settings = Settings.shared, extras = LunalyrExtras.shared
        let saved = (model.lines, model.plainLines, model.notFound, model.isLoading, settings.lyricComposition, extras.lyricsHidden)
        defer { (model.lines, model.plainLines, model.notFound, model.isLoading, settings.lyricComposition, extras.lyricsHidden) = saved }
        model.plainLines = []; model.notFound = false; model.isLoading = false; extras.lyricsHidden = false
        model.lines = [Self.line("paper boats on a river made of glass", 4), Self.line("hold the line until the morning", 20)]
        let last = model.lines[0], takes = min(LyricLayer.stageHeldUntil(last), LyricPhraseTiming.exitStart(of: last, nextStart: LyricPhraseTiming.handOver(after: 0, in: model.lines))), gives = 20.0, frame = 1 / 60.0
        for layout in Self.layouts {
            settings.lyricComposition = layout
            _ = layer(at: 5, harness)
            func shot(_ time: Double, still: Bool = false) throws -> NSBitmapImageRep { try XCTUnwrap(layer(at: time, still: still, harness)) }
            let ends = compare(try shot(takes - frame / 2), try shot(takes + frame / 2)), into = compare(try shot(takes + 0.10), try shot(takes + 0.10 + frame))
            XCTAssertLessThan(ends.differ, 0.004, "\(layout.title): the line stood where the break begins"); XCTAssertGreaterThan(ends.lit, 0.005)
            XCTAssertLessThan(into.differ, 0.03, "\(layout.title): and fades from there (`BreakFades`)")
            let mid = compare(try shot(12), try shot(12.5))
            XCTAssertGreaterThan(mid.lit, 0.0001, "\(layout.title): the dots are there"); XCTAssertLessThan(mid.lit, 0.006, "\(layout.title): and nothing else")
            XCTAssertLessThan(compare(try shot(gives - frame / 2), try shot(gives + frame / 2)).differ, 0.06, "\(layout.title): the next line goes on from it")
        }
    }

    private func smooth(from start: Double, for span: Double, most: Double, _ value: (Double) -> Double, file: StaticString = #filePath, line: UInt = #line) {
        var last = value(start)
        for step in 1...Int(span * 120) { let now = value(start + Double(step) / 120); XCTAssertLessThan(abs(now - last), most, "at \(start + Double(step) / 120)", file: file, line: line); last = now }
    }
}
