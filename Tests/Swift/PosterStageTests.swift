import SwiftUI
import XCTest
@testable import VersoCustom

/// What the layouts of moving type share (`PosterStage`).
@MainActor
final class PosterStageTests: XCTestCase {
    static func line(_ text: String, from start: Double = 1, beat: Double = 0.4, seed: Int = 0, loud: Bool = false) -> PosterLine {
        let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: start + Double($0.offset) * beat, end: start + Double($0.offset) * beat + beat * 0.9) }
        return PosterLine(runs: StageRun.make(words, glue: [Bool](repeating: false, count: words.count)), seed: seed, loud: loud)
    }

    func testWordsAreSetWithoutWhatHangsOffABlock() {
        for (word, set) in [("glass,", "glass"), ("“Hold", "Hold"), ("I'm", "I'm"), ("why?!", "why?!"), ("9:15.", "9:15"), ("half-lit…", "half-lit"), ("(oh)", "oh"), ("'cause", "'cause"), ("夜、", "夜"), ("...", "...")] {
            XCTAssertEqual(PosterLine.poster(word), set)
        }
    }

    func testALineIsKnownByItsWordsAndTimes() {
        XCTAssertEqual(Self.line("paper boats on glass"), Self.line("paper boats on glass"))
        XCTAssertNotEqual(Self.line("paper boats on glass"), Self.line("paper boats on glass", loud: true))
        XCTAssertNotEqual(Self.line("paper boats on glass"), Self.line("paper boats on glass", from: 2))
        let line = Self.line("paper boats on glass")
        XCTAssertEqual(line.next(0), 1.4, accuracy: 1e-9); XCTAssertEqual(line.next(3), line.end + 0.35, accuracy: 1e-9)
        XCTAssertEqual(line.pace(1), 1); XCTAssertEqual(Self.line("paper boats on glass", beat: 0.1).pace(1), 3)
        XCTAssertFalse(PosterLine(runs: StageRun.make([.init(text: "paper", start: 1, end: 3), .init(text: "boats", start: 1, end: 3)], glue: [false, false]), seed: 0, loud: false).timed)
    }

    /// Any weight and width, with no jump on the way, and as wide as asked.
    func testTheTypeFlows() {
        let type = FlowType("NEON"), thin = type.at(weight: 100, width: 30), black = type.at(weight: 1000, width: 150)
        XCTAssertNil(type.plain); XCTAssertGreaterThan(black.box.width, thin.box.width * 3)
        XCTAssertEqual(thin.cap, black.cap, accuracy: 1e-9)
        var last = type.at(weight: 100, width: 30).box.width
        for step in 1...200 { let now = type.at(weight: 100 + 4.5 * Double(step), width: 30 + 0.6 * Double(step)).box.width; XCTAssertLessThan(abs(now - last), 0.06); last = now }
        for ratio in [2.0, 3, 4] { XCTAssertEqual(type.wide(weight: 700, width: type.width(for: ratio, weight: 700)), ratio, accuracy: 0.02) }
        // As CoreText sets the whole word.
        let set = PosterType.set("AVON", PosterFace.flowing(weight: 700, width: 100)), flowed = FlowType("AVON").at(weight: 700, width: 100)
        XCTAssertEqual(set.box.width, flowed.box.width, accuracy: 0.02)
        XCTAssertNotNil(FlowType("夜空").plain); XCTAssertGreaterThan(FlowType("夜空").wide(weight: 700, width: 100), 1.5)
    }

    func testEveryScriptHasOutlinesAndAnEmojiIsAPicture() {
        for word in ["WHY?", "ÉTÉ", "夜空を", "사랑해", "春天", "Привет", "שלום"] {
            let type = PosterType.set(word, PosterFace.named("AvenirNext-Heavy"))
            XCTAssertFalse(type.letters.allSatisfy(\.outline.isEmpty), word); XCTAssertGreaterThan(type.cap, 0.45, word); XCTAssertGreaterThan(type.box.width, 0.5, word)
        }
        XCTAssertNotNil(PosterType.set("🌙", PosterFace.named("AvenirNext-Heavy")).letters.first?.picture)
        XCTAssertEqual(CTFontCopyPostScriptName(PosterFace.named("NoSuchFace-Black")) as String, CTFontCopyPostScriptName(PosterFace.flowing(weight: 900, width: 80)) as String)
    }

    func testRowsComeOutEven() {
        XCTAssertEqual(PosterRows.share([5, 5, 5, 5], 2), [0..<2, 2..<4]); XCTAssertEqual(PosterRows.share([9, 1, 1, 7], 2), [0..<1, 1..<4])
        XCTAssertEqual(PosterRows.share([3], 4), [0..<1]); XCTAssertEqual(PosterRows.share([], 2), [])
        for count in 1...6 { XCTAssertEqual(PosterRows.share([2, 4, 1, 6, 3, 3, 8], count).flatMap { Array($0) }, Array(0..<7)) }
    }

    func testTheRoomFollowsTheSliderAndKeepsClearOfTheMenuBar() {
        let stage = CGSize(width: 2048, height: 1036.8), reach = CGSize(width: 256, height: 201.6)
        func room(_ scale: Double) -> PosterRoom { PosterRoom(stage: stage, reach: reach, unit: 117.76 * 0.8 * scale) }
        XCTAssertEqual(room(1.5).share, 1, accuracy: 0.01); XCTAssertEqual(room(0.7).share, 0.55, accuracy: 0.01); XCTAssertLessThan(room(1).share, room(1.2).share)
        XCTAssertGreaterThanOrEqual(room(1.5).block.minY, 0); XCTAssertGreaterThan(room(1.5).wide.minX, -reach.width); XCTAssertEqual(room(1.5).screen.width, 2560, accuracy: 0.01)
        XCTAssertLessThanOrEqual(PosterRoom(stage: stage, unit: 141, foot: 120).block.maxY, stage.height - 119)
    }

    /// A line timed as one is there from the hand-over, before it begins: the
    /// stage stood empty between two of them.
    func testALineTimedAsOneComesOnWithTheHandOver() {
        let line = LyricsFetcher.Line(start: 5, end: 8, text: "paper boats", words: [.init(text: "paper", start: 5, end: 8), .init(text: "boats", start: 5, end: 8)], isInstrumental: false, wordTimed: false)
        let early = LyricPhraseTiming(line: line, nextStart: 9, time: 4.7, heldUntil: nil, leavesBy: nil), sung = LyricPhraseTiming(line: line, nextStart: 9, time: 6, heldUntil: nil, leavesBy: nil)
        XCTAssertEqual(LyricLayer.linePresence(early, carriedIn: true), 1); XCTAssertEqual(LyricLayer.linePresence(early, carriedIn: false), 0)
        XCTAssertEqual(LyricLayer.linePresence(sung, carriedIn: true), 1); XCTAssertEqual(LyricLayer.linePresence(sung, carriedIn: false), 1, accuracy: 0.01)
    }

    /// Both lines of a hand-over find it at one moment, and it is over
    /// before the earlier one leaves the stage.
    func testTheStageIsHandedOn() throws {
        let posters: [LyricComposition] = [.swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow,
                                          .bothWays, .shear, .pour, .spill, .register, .slant, .elbowRoom, .freshPaint, .everyLine, .dynamic]
        for layout in posters {
            XCTAssertTrue(layout.carriesStage && layout.fillsStage, layout.rawValue)
            let hand = StageCarry.Hand(boundary: .init(lastOnset: 4, nextOnset: 5), laterStart: 4.98)
            let out = StageCarry(seed: 1, wordsBefore: 0, incoming: nil, outgoing: hand), into = StageCarry(seed: 1, wordsBefore: 4, incoming: hand, outgoing: nil)
            let on = try XCTUnwrap(StageCarry.comesOn(into, composition: layout)), turn = try XCTUnwrap(StageCarry.handoverStart(out, composition: layout))
            // (Shadow's next line shows its first sign early; the translations change with the turn.)
            if layout == .shadow { XCTAssertLessThan(on, turn) } else { XCTAssertEqual(on, turn) }
            XCTAssertGreaterThan(on, hand.laterStart - 1, "the layer looks a second ahead"); XCTAssertLessThan(on, 5)
            XCTAssertGreaterThan(try XCTUnwrap(StageCarry.heldUntil(out, composition: layout)), 5)
            XCTAssertEqual(LyricLayoutRotation(defaults: UserDefaults(suiteName: "PosterStageTests")!).count(for: layout), 0, "nobody's Custom Mix takes it up by itself")
            XCTAssertNil(RetiredLayouts.heir(of: layout.rawValue)); XCTAssertEqual(LyricComposition.saved(layout.rawValue), layout)
            // (What is a whole mix is found among the mixes, not the layouts.)
            XCTAssertEqual(LyricComposition.allCases.contains(layout), !LyricComposition.unfinished.contains(layout) && !layout.welds, layout.rawValue)
            if layout.welds { XCTAssertNotNil(LyricMix.named(layout.rawValue), layout.rawValue) }
        }
    }

    /// The whole line comes at its end only where the way on needs it (Dive's), and there only where it can be taken in: a quick
    /// one has to stand for most of a second, a slow one a moment.
    func testTheWholeLineNeedsTimeByItsPace() {
        let quick = Self.line("lights are out and doors are shut", beat: 0.2), slow = Self.line("lights are out and doors are shut", beat: 0.6)
        XCTAssertEqual(PosterWhole.stands(quick), 0.9, accuracy: 0.001); XCTAssertEqual(PosterWhole.stands(slow), 0.2, accuracy: 0.001)
        func shows(_ line: PosterLine, rest: Double) -> Bool { PosterWhole.fits(line, from: PosterWhole.read(line), move: 0.42, leaves: line.end + rest - 0.42, needed: true) }
        for rest in [0.3, 0.9, 1.4] { XCTAssertFalse(shows(quick, rest: rest), "\(rest) s after a quick line") }
        XCTAssertTrue(shows(quick, rest: 2.2)); XCTAssertTrue(shows(slow, rest: 0.9)); XCTAssertFalse(shows(slow, rest: 0.2))
        // Nothing hurries the last line before a break.
        XCTAssertTrue(PosterWhole.fits(quick, from: PosterWhole.read(quick), move: 0.42, leaves: quick.end + WallpaperMotion.holdAfterSung, last: true, needed: true))
        XCTAssertFalse(PosterWhole.fits(slow, from: slow.end, move: 0.1, leaves: slow.end + 60))
    }

    /// In one colour the word being sung stands out, and its neighbours are
    /// told apart; where each word has a colour of its own nothing changes.
    func testWordsOfOneColourStepBackBehindTheOneBeingSung() {
        func light(_ colour: Color) -> Double { let c = NSColor(colour).usingColorSpace(.sRGB)!; return Perceptual.oklab(sRGB: SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))).l }
        var white = LyricInk(); white.mode = .albumDrift
        XCTAssertEqual(white.sameness, 1)
        let sung = light(white.sample(slot: 0.5, back: 0, odd: false).rest), even = light(white.sample(slot: 0.5, back: 1, odd: false).rest), odd = light(white.sample(slot: 0.5, back: 1, odd: true).rest)
        XCTAssertGreaterThan(sung, even + 0.12); XCTAssertGreaterThan(even, odd + 0.10); XCTAssertGreaterThan(odd, 0.55, "still plainly read")
        var many = LyricInk(); many.mode = .albumDrift; many.stopCount = 4
        many.stops = (OKLab(l: 0.8, chroma: 0.12, hue: 0), OKLab(l: 0.8, chroma: 0.12, hue: 1.5), OKLab(l: 0.8, chroma: 0.12, hue: 3), OKLab(l: 0.8, chroma: 0.12, hue: 4.5))
        XCTAssertEqual(many.sameness, 0); XCTAssertEqual(many.sample(slot: 0.3, back: 1, odd: true), many.sample(slot: 0.3))
    }

    /// A ground is there before the first word, stays through a verse, and
    /// leaves the wallpaper alone in a break.
    func testAGroundComesAheadAndLeavesInABreak() {
        func here(_ time: Double, joins: Bool = false, joined: Bool = false) -> Double { PosterGround.here(at: time, starts: 10, leaves: 14, joins: joins, joined: joined).here }
        XCTAssertEqual(here(9), 0); XCTAssertGreaterThan(here(9.5), 0); XCTAssertLessThan(here(9.5), 1); XCTAssertEqual(here(9.9), 1); XCTAssertEqual(here(14), 1); XCTAssertEqual(here(15), 0)
        XCTAssertEqual(here(9, joins: true), 1, "up since the line before"); XCTAssertEqual(here(16, joined: true), 1, "and on to the next")
        var last = 0.0
        for frame in 0..<900 { let now = here(9 + Double(frame) / 120); XCTAssertLessThan(abs(now - last), 0.02); last = now }
    }

    /// Whatever the cover, light type reads on every ground, no two lines in
    /// a row have the same one, and none is brown, olive or brick.
    func testEveryCoverMakesPaintsThatRead() {
        let covers: [[Int]] = [[0xF4452F, 0x5A1E78, 0x14327A], [0xE8B23A], [0x7A4A2A, 0xC98A4B, 0x3A2A20], [0x9AD0E8, 0xF4A8C0, 0xFFF0C8], [0x202020, 0x888888, 0xEEEEEE], [0xB8D048, 0x506010], [], [0xFFFFFF]]
        for cover in covers {
            let paints = PosterPaints.make(cover.map { hex in Perceptual.oklab(sRGB: SIMD3(Double((hex >> 16) & 255), Double((hex >> 8) & 255), Double(hex & 255)) / 255) })
            XCTAssertEqual(paints.inks.count, 3); XCTAssertGreaterThan(Perceptual.luminance(paints.paper), 0.8)
            for line in 0..<9 {
                let paint = paints.line(line), next = paints.line(line + 1)
                XCTAssertGreaterThanOrEqual(Perceptual.contrast(Perceptual.luminance(paint.field), Perceptual.luminance(paint.type)), 4.5, "\(cover) \(line)")
                XCTAssertGreaterThan(abs(paint.field.l - next.field.l) + abs(paint.field.a - next.field.a) + abs(paint.field.b - next.field.b), 0.05, "\(cover) \(line)")
                if paint.field.chroma > 0.06 { XCTAssertFalse(LyricHighlight.isMuddy(paint.field), "\(cover) \(line)") }
            }
        }
    }

    /// Floating lyrics and a lyric card have none: the words are then in the lyric colour.
    /// The others leave the wallpaper alone.
    func testOnlyPourPaintsAGround() { XCTAssertEqual(LyricComposition.poster.filter(\.paintsGround), [.pour]) }

    /// Every one draws every line there may be: one word, many, timed as
    /// one, another script, with neighbours and without, at any moment.
    func testEveryLayoutDrawsEveryLine() throws {
        let stage = CGSize(width: 640, height: 320)
        for layout in [LyricComposition.swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow,
                                          .bothWays, .shear, .pour, .spill, .register, .slant, .elbowRoom, .freshPaint, .everyLine, .dynamic] {
            for text in ["go", "paper boats on a river made of glass", "a b c d e f g h i j k l m n o p", "夜空を 泳ぐ 紙の 舟", "שלום לך עיר"] {
                let line = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($0.element), start: 1 + Double($0.offset) * 0.3, end: 1.28 + Double($0.offset) * 0.3) }
                let hand = StageCarry.Hand(boundary: .init(lastOnset: line.last!.start, nextOnset: line.last!.end + 0.4), laterStart: line.last!.end + 0.4, line: Self.line("then the next one", from: line.last!.end + 0.4, seed: 1))
                for (timed, carry) in [(true, nil), (true, StageCarry(seed: 1, wordsBefore: 0, incoming: nil, outgoing: hand)), (false, nil)] as [(Bool, StageCarry?)] {
                    let words = timed ? line : line.map { LyricsFetcher.Word(text: $0.text, start: 1, end: 4) }
                    var inked = false
                    for time in [1.05, line.last!.start + 0.25, line.last!.end + 0.3] {
                        for still in [false, true] {
                            let view = LyricLineView(words: words, time: time, stageSize: stage, baseSize: 48, composition: layout, wordTimed: timed, lineEnd: line.last!.end, exitStart: line.last!.end + 0.9, carry: carry)
                                .environment(\.lyricReduceMotion, still).frame(width: stage.width, height: stage.height).background(.black)
                            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage), bitmap = NSBitmapImageRep(cgImage: image)
                            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 6) where !inked { for x in stride(from: 0, to: bitmap.pixelsWide, by: 6) where (bitmap.colorAt(x: x, y: y)?.brightnessComponent ?? 0) > 0.6 { inked = true; break } }
                        }
                    }
                    XCTAssertTrue(inked, "\(layout.title) shows \(text)")
                }
            }
        }
    }
}

private extension LyricComposition {
    static let poster: [LyricComposition] = [.swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow, .bothWays, .shear, .pour, .spill, .register, .slant, .elbowRoom, .freshPaint, .everyLine, .dynamic]
}
