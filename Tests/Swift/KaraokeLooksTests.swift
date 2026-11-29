import AppKit
import CoreText
import SwiftUI
import XCTest
@testable import VersoCustom

/// Karaoke mode's other looks (Neon, Band, Scroll): the verse and focus
/// times they roll by, when they move, Reduce Motion, and that each draws.
final class KaraokeLooksTests: XCTestCase {
    private func line(_ text: String, _ start: Double, _ end: Double, tokens: [String]? = nil) -> LyricsFetcher.Line {
        let tokens = tokens ?? text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(tokens.count)
        let words = tokens.enumerated().map { index, token in
            LyricsFetcher.Word(text: token, start: start + Double(index) * step,
                               end: start + Double(index + 1) * step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: end + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    /// Four English lines, a 5 s break, two Japanese lines with romaji.
    private var song: [LyricsFetcher.Line] {
        [line("City lights are calling", 4, 6.6), line("Every window burning gold", 7, 9.6),
         line("I can hear the train", 10, 12.6), line("Running through the night", 13, 15.6),
         LyricsFetcher.Line(start: 15.9, end: 21, text: "", words: [], isInstrumental: true),
         line("夜空に光る星", 21, 23.6, tokens: ["夜空", "に", "光る", "星"]),
         line("君の名前", 24, 26.6, tokens: ["君", "の", "名前"])]
    }

    private var readings: [Int: [LyricsFetcher.Word]] {
        func romaji(_ index: Int, _ texts: [String]) -> [LyricsFetcher.Word] {
            zip(song[index].words, texts).map { LyricsFetcher.Word(text: $1, start: $0.start, end: $0.end) }
        }
        return [5: romaji(5, ["yozora", "ni", "hikaru", "hoshi"]), 6: romaji(6, ["kimi", "no", "namae"])]
    }

    // MARK: Schedule extras

    func testEachLineKnowsWhenItsVerseComesInAndHasGone() {
        let entries = KaraokeSchedule(lines: song).entries
        for ordinal in 0..<4 {
            XCTAssertEqual(entries[ordinal].verseAppear, entries[0].appear, accuracy: 1e-9)
            XCTAssertEqual(entries[ordinal].verseLeave, entries[3].end + KaraokeSchedule.linger, accuracy: 1e-9)
        }
        for ordinal in 4..<6 {
            XCTAssertEqual(entries[ordinal].verseAppear, 21 - KaraokeSchedule.verseLead, accuracy: 1e-9)
            XCTAssertEqual(entries[ordinal].verseLeave, entries[5].end + KaraokeSchedule.linger, accuracy: 1e-9)
        }
    }

    func testTheExtrasLeaveStagesTimesAlone() {
        // The same fields Stage reads, as KaraokeStageTests pins them.
        let entries = KaraokeSchedule(lines: song).entries
        XCTAssertEqual(entries.map(\.row), [0, 1, 0, 1, 0, 1])
        XCTAssertEqual(entries[2].appear, 8.1, accuracy: 1e-9)
        XCTAssertEqual(entries[3].leave, entries[3].end + KaraokeSchedule.linger, accuracy: 1e-9)
    }

    func testTheFocusMovesOnJustBeforeEachLineOnceTheOneBeforeIsSung() throws {
        let schedule = KaraokeSchedule(lines: song)
        let entries = schedule.entries
        XCTAssertNil(KaraokeSchedule(lines: []).focus(at: 3))
        XCTAssertEqual(schedule.focus(at: 0), 0, "the first line is in focus before it is sung")
        // Line one is sung by 6.58; line two takes over 0.35 s before 7.
        XCTAssertEqual(KaraokeSchedule.takesFocus(entries[1], previous: entries[0]), 6.65, accuracy: 1e-9)
        XCTAssertEqual(schedule.focus(at: 6.6), 0)
        XCTAssertEqual(schedule.focus(at: 6.7), 1)
        // Through the break the last line keeps it; verse two's first line
        // takes it as its verse comes in, in place.
        XCTAssertEqual(schedule.focus(at: 18.0), 3)
        XCTAssertTrue(KaraokeSchedule.arrivesInPlace(entries[4], previous: entries[3]))
        XCTAssertEqual(KaraokeSchedule.takesFocus(entries[4], previous: entries[3]), 18.5, accuracy: 1e-9)
        XCTAssertEqual(schedule.focus(at: 18.6), 4)
    }

    func testAFastLineWaitsForTheOneBeforeToBeSung() {
        // Line one is sung by 1.78: line two takes over then, not at 1.65.
        let fast = KaraokeSchedule(lines: [line("a b", 1, 1.8), line("c d", 2.0, 3.0)])
        XCTAssertEqual(KaraokeSchedule.takesFocus(fast.entries[1], previous: fast.entries[0]), 1.78, accuracy: 1e-9)
        // Sung right up to it: line two still takes over 0.05 s before it starts.
        let tight = KaraokeSchedule(lines: [line("a b", 1, 2.0), line("c d", 2.0, 3.0)])
        XCTAssertEqual(KaraokeSchedule.takesFocus(tight.entries[1], previous: tight.entries[0]), 1.95, accuracy: 1e-9)
    }

    func testTheRollRunsOverItsDurationAndAVersesFirstLineArrivesInPlace() {
        let schedule = KaraokeSchedule(lines: song)
        let band = KaraokeSchedule.rollDuration(.band), scroll = KaraokeSchedule.rollDuration(.scroll)
        XCTAssertEqual(band, 0.38)
        XCTAssertEqual(scroll, 0.45)
        XCTAssertEqual(schedule.roll(onto: 1, at: 6.65, duration: band), 0, accuracy: 1e-9)
        XCTAssertEqual(schedule.roll(onto: 1, at: 6.65 + band / 2, duration: band), 0.5, accuracy: 1e-9)
        XCTAssertEqual(schedule.roll(onto: 1, at: 6.65 + band, duration: band), 1, accuracy: 1e-9)
        XCTAssertEqual(schedule.roll(onto: 0, at: 1, duration: band), 1, "the song's first line")
        XCTAssertEqual(schedule.roll(onto: 4, at: 18.5, duration: band), 1, "after the break")
    }

    func testAVerseFadesInAndOut() {
        let entry = KaraokeSchedule(lines: song).entries[0]
        XCTAssertEqual(KaraokeSchedule.versePresence(entry, at: entry.verseAppear - 0.01), 0)
        XCTAssertEqual(KaraokeSchedule.versePresence(entry, at: 8), 1)
        XCTAssertEqual(KaraokeSchedule.versePresence(entry, at: entry.verseLeave + KaraokeSchedule.verseFadeOut), 0)
    }

    // MARK: Pace

    func testRollsCountAsMovement() {
        let schedule = KaraokeSchedule(lines: song)
        // Between line one's wipe and line two's: Stage is still, Band and Scroll roll.
        XCTAssertFalse(schedule.moves(at: 6.7))
        XCTAssertFalse(schedule.moves(at: 6.7, look: .stage))
        XCTAssertFalse(schedule.moves(at: 6.7, look: .neon))
        XCTAssertTrue(schedule.moves(at: 6.7, look: .band))
        XCTAssertTrue(schedule.moves(at: 6.7, look: .scroll))
        // A verse fading out after its linger.
        XCTAssertTrue(schedule.moves(at: schedule.entries[3].verseLeave + 0.2, look: .band))
        // Scroll's last word still rising just after the wipe ends; Band is still.
        XCTAssertTrue(schedule.moves(at: schedule.entries[3].end + 0.15, look: .scroll))
        XCTAssertFalse(schedule.moves(at: schedule.entries[3].end + 0.15, look: .band))
        // The empty break, and the old call unchanged for Stage and Neon.
        for look in KaraokeLook.allCases {
            // Text messages' typing dots move through the break.
            XCTAssertEqual(schedule.moves(at: 17.5, look: look), look == .textMessages, "\(look) in the break")
            XCTAssertTrue(schedule.moves(at: 5, look: look), "\(look) wiping")
            XCTAssertTrue(schedule.moves(at: 19.5, look: look), "\(look) counting in")
        }
        for time in stride(from: 0.0, through: 28, by: 0.05) {
            XCTAssertEqual(schedule.moves(at: time, look: .stage), schedule.moves(at: time))
            XCTAssertEqual(schedule.moves(at: time, look: .neon), schedule.moves(at: time))
        }
    }

    // MARK: Drawing

    private static let font: (CGFloat) -> CTFont = { CTFontCreateWithName("Helvetica-Bold" as CFString, $0, nil) }
    private static let readingFont: (CGFloat) -> CTFont = { CTFontCreateWithName("Helvetica" as CFString, $0, nil) }
    private static let size = CGSize(width: 960, height: 540)

    @MainActor
    private func stage(_ look: KaraokeLook, at time: Double, lines: [LyricsFetcher.Line]? = nil,
                       reduceMotion: Bool = false, colours: (rest: Color, sung: Color)? = nil) -> KaraokeStage {
        let lines = lines ?? song
        return KaraokeStage(lines: lines, readings: lines.count == song.count ? readings : [:],
                            schedule: KaraokeSchedule(lines: lines), time: time, look: look, scrollColours: colours,
                            reduceMotion: reduceMotion, font: Self.font, readingFont: Self.readingFont,
                            cache: KaraokeTextCache())
    }

    @MainActor
    private func render(_ stage: KaraokeStage) throws -> NSBitmapImageRep {
        let view = stage.frame(width: Self.size.width, height: Self.size.height).background(Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw XCTSkip("no render") }
        return NSBitmapImageRep(cgImage: image)
    }

    /// Pixels brighter than half, and the topmost row holding one.
    private func bright(_ bitmap: NSBitmapImageRep) -> (count: Int, top: Int?) {
        var count = 0, top: Int?
        for y in 0..<bitmap.pixelsHigh {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      max(p.redComponent, p.greenComponent, p.blueComponent) > 0.5 else { continue }
                count += 1
                if top == nil { top = y }
            }
        }
        return (count, top)
    }

    /// The looks KaraokeStage draws on its canvas; the lyric layer draws
    /// Text messages' thread itself (TextMessagesLayoutTests).
    private static let canvasLooks = KaraokeLook.allCases.filter { $0 != .textMessages }

    @MainActor
    func testEveryLookDrawsAnEnglishAndAJapaneseLineWithRomaji() throws {
        for look in Self.canvasLooks {
            for time in [2.2, 6.8, 8.9, 19.4, 22.4] {
                XCTAssertGreaterThan(bright(try render(stage(look, at: time))).count, 200, "\(look) at \(time)")
            }
            // Mid roll with Reduce Motion: drawn, cross-faded.
            XCTAssertGreaterThan(bright(try render(stage(look, at: 6.8, reduceMotion: true))).count, 100, "\(look)")
            XCTAssertEqual(bright(try render(stage(look, at: 17.5))).count, 0, "\(look) in the break")
            XCTAssertEqual(bright(try render(stage(look, at: 5, lines: []))).count, 0, "\(look) with no lines")
        }
    }

    @MainActor
    func testReduceMotionCrossFadesTheRoll() {
        let still = stage(.band, at: 6.65 + 0.19, reduceMotion: true)
        let rolls = still.arrangements(1, look: .band)
        XCTAssertEqual(rolls.count, 2)
        XCTAssertEqual(rolls.map { $0.focus }, [0, 1])
        XCTAssertEqual(rolls.map { $0.roll }, [1, 1], "nothing moves: both at rest")
        XCTAssertEqual(rolls[0].weight + rolls[1].weight, 1, accuracy: 1e-9)
        XCTAssertEqual(rolls[1].weight, 0.5, accuracy: 1e-9)
        let moving = stage(.band, at: 6.65 + 0.19).arrangements(1, look: .band)
        XCTAssertEqual(moving.count, 1)
        XCTAssertEqual(moving[0].roll, 0.5, accuracy: 1e-9)
        // After the roll, one arrangement either way.
        XCTAssertEqual(stage(.scroll, at: 8, reduceMotion: true).arrangements(1, look: .scroll).count, 1)
    }

    @MainActor
    func testReduceMotionKeepsScrollsWordsFromRising() throws {
        // Line one half sung: its first words have risen, unless Reduce Motion.
        let lifted = try XCTUnwrap(bright(try render(stage(.scroll, at: 5.3))).top)
        let level = try XCTUnwrap(bright(try render(stage(.scroll, at: 5.3, reduceMotion: true))).top)
        XCTAssertLessThan(lifted, level)
    }

    /// `colour` as the renderer draws a plain swatch of it, in sRGB.
    @MainActor
    private func swatch(_ colour: Color) throws -> NSColor {
        let renderer = ImageRenderer(content: Rectangle().fill(colour).frame(width: 8, height: 8))
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw XCTSkip("no render") }
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB))
    }

    @MainActor
    func testScrollDrawsTheGivenColoursAsPicked() throws {
        let rest = Color(.sRGB, red: 0.85, green: 0.2, blue: 0.25), sung = Color(.sRGB, red: 0.2, green: 0.8, blue: 0.4)
        let bitmap = try render(stage(.scroll, at: 5.3, colours: (rest: rest, sung: sung)))
        // Whole letters' insides in exactly the swatch's colour: not darkened.
        func count(_ reference: NSColor) -> Int {
            var found = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if abs(p.redComponent - reference.redComponent) < 0.004,
                       abs(p.greenComponent - reference.greenComponent) < 0.004,
                       abs(p.blueComponent - reference.blueComponent) < 0.004 { found += 1 }
                }
            }
            return found
        }
        XCTAssertGreaterThan(count(try swatch(rest)), 100, "the rest colour, as picked")
        XCTAssertGreaterThan(count(try swatch(sung)), 100, "the sung colour, as picked")
    }

    func testScrollsDefaultIsTheSungSweepsGreyAndWhite() throws {
        let rest = try XCTUnwrap(NSColor(KaraokeColours.scrollDefault.rest).usingColorSpace(.sRGB))
        let lab = Perceptual.oklab(sRGB: SIMD3(Double(rest.redComponent), Double(rest.greenComponent),
                                               Double(rest.blueComponent)))
        XCTAssertEqual(lab.l, LyricInk.sweepGrey, accuracy: 0.01)
        XCTAssertEqual(lab.chroma, 0, accuracy: 0.01)
    }

    func testEachLookSetsItsOwnTypeSize() {
        XCTAssertEqual(KaraokeStage.typeSize(.stage, height: 1080, scale: 1), KaraokeStage.typeSize(height: 1080, scale: 1))
        XCTAssertEqual(KaraokeStage.typeSize(.neon, height: 1080, scale: 1), 92)
        XCTAssertEqual(KaraokeStage.typeSize(.band, height: 1080, scale: 1), 76)
        XCTAssertEqual(KaraokeStage.typeSize(.scroll, height: 1080, scale: 1), 81)
    }

    // MARK: Countdown

    func testTheCountdownShowsThreeTwoOneIntoAVerse() throws {
        let schedule = KaraokeSchedule(lines: song)
        XCTAssertNil(schedule.count(0, at: 0.9), "more than three seconds out")
        let three = try XCTUnwrap(schedule.count(0, at: 1.0))
        XCTAssertEqual(three.number, 3)
        XCTAssertEqual(three.scale, 1.18, accuracy: 1e-9, "it pops in")
        XCTAssertEqual(try XCTUnwrap(schedule.count(0, at: 1.5)).scale, 1, accuracy: 1e-9, "and settles")
        XCTAssertEqual(schedule.count(0, at: 2.5)?.number, 2)
        XCTAssertEqual(schedule.count(0, at: 3.5)?.number, 1)
        XCTAssertEqual(schedule.count(0, at: 3.5)?.opacity, 1)
        // After the line starts, the 1 fades over 0.15 s.
        let fading = try XCTUnwrap(schedule.count(0, at: 4.07))
        XCTAssertEqual(fading.number, 1)
        XCTAssertLessThan(fading.opacity, 1)
        XCTAssertGreaterThan(fading.opacity, 0)
        XCTAssertNil(schedule.count(0, at: 4.2))
        XCTAssertNil(schedule.count(1, at: 6.5), "only a verse's first line counts in")
        XCTAssertEqual(schedule.count(4, at: 18.2)?.number, 3, "after the break")
    }

    func testWithLessRoomTheCountStartsFromTheLargestNumberThatFits() {
        // The song starts singing at 2.6 s: no room for the 3.
        let schedule = KaraokeSchedule(lines: [line("a b", 2.6, 4)])
        XCTAssertNotNil(schedule.entries[0].countdown)
        XCTAssertNil(schedule.count(0, at: 0.0))
        XCTAssertEqual(schedule.count(0, at: 0.7)?.number, 2)
        XCTAssertEqual(schedule.count(0, at: 1.7)?.number, 1)
    }

    func testTheCountdownSecondsCountAsMovement() {
        let schedule = KaraokeSchedule(lines: song)
        for look in KaraokeLook.allCases {
            for time in [18.1, 18.9, 19.5, 20.5, 21.1] {
                XCTAssertTrue(schedule.moves(at: time, look: look), "\(look) at \(time)")
            }
        }
    }

    // MARK: Backing vocals

    func testBackingWordsAreLiftedOutOfTheLead() throws {
        let lifted = try XCTUnwrap(KaraokeBacking.lift(line("City lights are calling (calling) out my name", 4, 6.6)))
        XCTAssertEqual(lifted.lead.text, "City lights are calling out my name")
        XCTAssertEqual(lifted.lead.words.map(\.text), ["City", "lights", "are", "calling", "out", "my", "name"])
        XCTAssertEqual(lifted.groups.count, 1)
        XCTAssertEqual(lifted.groups[0].text, "calling")
        XCTAssertEqual(lifted.groups[0].anchor, 3, "under the lead word it follows")
        XCTAssertNil(KaraokeBacking.lift(line("no backing here", 1, 2)))
        XCTAssertNil(KaraokeBacking.lift(LyricsFetcher.makeLine(text: "line timed (oh)", start: 1, end: 3)),
                     "a line-timed line has no word times to lift them by")
    }

    func testEachRunIsAnchoredToTheWordBeforeItOrTheFirst() throws {
        let first = try XCTUnwrap(KaraokeBacking.lift(line("(oh) hold me", 1, 3)))
        XCTAssertEqual(first.groups.map(\.anchor), [0])
        XCTAssertEqual(first.lead.text, "hold me")
        XCTAssertEqual(first.lead.start, first.lead.words[0].start, accuracy: 1e-9, "the lead starts with its words")
        let two = try XCTUnwrap(KaraokeBacking.lift(line("run (oh, oh) through the night (yeah)", 1, 4)))
        XCTAssertEqual(two.groups.map(\.text), ["oh, oh", "yeah"])
        XCTAssertEqual(two.groups.map(\.anchor), [0, 3])
        let wide = try XCTUnwrap(KaraokeBacking.lift(line("君の（名前）", 1, 3, tokens: ["君", "の", "（名前）"])))
        XCTAssertEqual(wide.groups.map(\.text), ["名前"])
        XCTAssertEqual(wide.groups.map(\.anchor), [1])
        XCTAssertEqual(wide.lead.text, "君の")
    }

    func testALineOfOnlyBackingWordsHasAnEmptyLead() throws {
        let only = try XCTUnwrap(KaraokeBacking.lift(line("(ooh ooh)", 5, 6)))
        XCTAssertTrue(only.lead.words.isEmpty)
        XCTAssertEqual(only.groups.map(\.text), ["ooh ooh"])
        let schedule = KaraokeSchedule(lines: [line("sing it", 1, 2), line("(ooh ooh)", 2.5, 3.5)])
        let entry = schedule.entries[1]
        XCTAssertEqual(entry.start, 2.5, accuracy: 1e-9)
        XCTAssertEqual(entry.end, only.groups[0].end - 5 + 2.5, accuracy: 1e-6, "its singing is the backing's")
    }

    func testTheLeadIsTimedByItsOwnWordsAndLingersAfterItsBacking() throws {
        // The lead is sung 1-3, its backing 3.5-4.5 (overlapping nothing).
        var held = line("hold me", 1, 3)
        held.text = "hold me (oh oh)"
        held.words += [LyricsFetcher.Word(text: "(oh", start: 3.5, end: 4.0), LyricsFetcher.Word(text: "oh)", start: 4.0, end: 4.5)]
        let entry = try XCTUnwrap(KaraokeSchedule(lines: [held]).entries.first)
        XCTAssertEqual(entry.end, held.words[1].end, accuracy: 1e-9, "the lead's wipe ends with its words")
        XCTAssertEqual(entry.sungUntil, 4.5, accuracy: 1e-9)
        XCTAssertEqual(entry.leave, 4.5 + KaraokeSchedule.linger, accuracy: 1e-9)
        let schedule = KaraokeSchedule(lines: [held])
        for look in KaraokeLook.allCases {
            XCTAssertTrue(schedule.moves(at: 4.1, look: look), "\(look): the backing's wipe")
        }
        // Backing sung over the lead keeps its own times.
        var over = line("hold me", 1, 3)
        over.text = "hold (hold) me"
        over.words.insert(LyricsFetcher.Word(text: "(hold)", start: 1.1, end: 1.8), at: 1)
        let overlap = try XCTUnwrap(KaraokeBacking.lift(over))
        XCTAssertEqual(overlap.groups[0].start, 1.1, accuracy: 1e-9)
        XCTAssertEqual(overlap.lead.words.map(\.text), ["hold", "me"])
        XCTAssertEqual(KaraokeSchedule(lines: [over]).entries[0].end, over.words[2].end, accuracy: 1e-9)
    }

    /// Pixels within 0.01 of `colour` in each channel.
    private func count(_ colour: NSColor, in bitmap: NSBitmapImageRep) -> Int {
        var found = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if abs(p.redComponent - colour.redComponent) < 0.01, abs(p.greenComponent - colour.greenComponent) < 0.01,
                   abs(p.blueComponent - colour.blueComponent) < 0.01 { found += 1 }
            }
        }
        return found
    }

    @MainActor
    func testTheCountdownsNumberFadesWithItsBadge() throws {
        // 0.1 s after the line starts the badge is fading: no pure white ring or numeral left
        // (Band: the sung line is gold).
        let white = try swatch(.white)
        XCTAssertGreaterThan(count(white, in: try render(stage(.band, at: 3.5, lines: [line("go", 4, 5)]))), 20)
        XCTAssertEqual(count(white, in: try render(stage(.band, at: 4.1, lines: [line("go", 4.0, 4.05)]))), 0)
    }

    @MainActor
    func testEveryLookDrawsTheBackingLineAndTheCountdown() throws {
        let backed = [line("City lights are calling (calling) out my name", 4, 6.6),
                      line("Every window burning gold (gold)", 7, 9.6)]
        let aqua = try swatch(KaraokeColours.backingAqua)
        for look in Self.canvasLooks {
            // The backing "calling" is sung by 6.0.
            XCTAssertGreaterThan(count(aqua, in: try render(stage(look, at: 6.0, lines: backed))), 20,
                                 "\(look): the sung backing in aqua")
            // A line of only backing words, in focus and partly sung.
            let alone = [line("sing it now", 4, 6), line("(ooh ooh)", 6.5, 8)]
            XCTAssertGreaterThan(count(aqua, in: try render(stage(look, at: 7.6, lines: alone))), 20,
                                 "\(look): a line of only backing words")
            // ...and before it, as the next line, it is up too (unsung grey).
            XCTAssertGreaterThan(bright(try render(stage(look, at: 5.0, lines: alone))).count,
                                 bright(try render(stage(look, at: 5.0, lines: [alone[0]]))).count + 50,
                                 "\(look): the backing line waits like any other")
            // 1.2 s: the 3 is up, before any line has come in.
            XCTAssertGreaterThan(bright(try render(stage(look, at: 1.2))).count, 100, "\(look): the countdown")
        }
    }
}
