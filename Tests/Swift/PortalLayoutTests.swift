import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// Portal: its pill and burst, no static ornaments, and fast songs.
///
/// `testWritePortalFastVideoFrames` writes review frames of two fast lines
/// only when LUNALYR_PORTAL_FAST_DIR is set (pass it as
/// TEST_RUNNER_LUNALYR_PORTAL_FAST_DIR), into
/// `<dir>/<size>/portal/<line>/frames/NNNN.png`, reusing
/// `StageLayoutVideoTests`' drawing; encode them with ffmpeg afterwards.
@MainActor
final class PortalLayoutTests: XCTestCase {
    typealias Word = LyricsFetcher.Word

    // MARK: Fast lines

    /// Twelve words in 2.16 s (one every 0.18 s).
    static var fastWords: [Word] {
        let texts = "we run it back and turn it up til the lights go".split(separator: " ").map(String.init)
        return texts.enumerated().map { i, text in
            Word(text: text, start: 1 + Double(i) * 0.18, end: 1 + Double(i) * 0.18 + 0.16)
        }
    }

    /// A steadier line with three words arriving within 0.15 s ("we go now").
    static var tripleWords: [Word] {
        let timing: [(String, Double, Double)] = [
            ("hold", 1.00, 1.40), ("on", 1.45, 1.90), ("we", 2.00, 2.06), ("go", 2.07, 2.13), ("now", 2.14, 2.60),
            ("into", 2.70, 3.00), ("the", 3.05, 3.20), ("night", 3.25, 4.00),
        ]
        return timing.map { Word(text: $0.0, start: $0.1, end: $0.2) }
    }

    /// Syllable-timed words, glued: beau·ti·ful, run·ning, un·for·get·ta·ble.
    static var syllableWords: (words: [Word], glue: [Bool]) {
        let timing: [(String, Double, Bool)] = [
            ("so", 0.80, false), ("beau", 1.00, false), ("ti", 1.20, true), ("ful", 1.40, true), ("run", 1.90, false),
            ("ning", 2.10, true), ("un", 2.60, false), ("for", 2.75, true), ("get", 2.90, true), ("ta", 3.05, true),
            ("ble", 3.20, true), ("night", 3.60, false),
        ]
        let words = timing.map { Word(text: $0.0, start: $0.1, end: $0.1 + 0.14) }
        return (words, timing.map(\.2))
    }

    /// A line with words that have a picture: call, home, love, city, lights.
    static var iconWords: [Word] {
        StagePhrasesTests.even("call me home my love the city lights are burning bright", step: 0.45)
    }

    /// Japanese glued as the app glues an unspaced line: one run of tokens.
    static var japaneseAppGlue: [Bool] {
        StageReadingTests.japanese.words.indices.map { $0 > 0 }
    }

    static var fastClips: [StageLayoutVideoTests.Clip] {
        typealias V = StageLayoutVideoTests
        let fast = V.line(fastWords)
        let fastNext = V.line(V.follower(["down", "we", "go", "again", "and", "again"], after: fast, step: 0.18))
        let triple = V.line(tripleWords)
        let tripleNext = V.line(V.follower(["hold", "me", "close", "tonight"], after: triple, step: 0.3))
        let syllables = V.line(syllableWords.words)
        let syllablesNext = V.line(V.follower(["hold", "me", "close", "tonight"], after: syllables, step: 0.3))
        let icons = V.line(iconWords)
        let iconsNext = V.line(V.follower(["ring", "the", "phone", "tonight"], after: icons, step: 0.4))
        let japanese = StageReadingTests.japanese
        let jp = V.line(japanese.words)
        let jpNext = V.line(V.follower(["\u{661F}", "\u{304C}", "\u{5149}", "\u{308B}"], after: jp, step: 0.3))
        func flat(_ line: LyricsFetcher.Line) -> [Bool] { [Bool](repeating: false, count: line.words.count) }
        return [
            V.Clip(name: "syllables", line: syllables, glue: syllableWords.glue, readings: [:], next: syllablesNext,
                   nextGlue: flat(syllablesNext), nextReadings: [:], hue: 0.12),
            V.Clip(name: "icons", line: icons, glue: flat(icons), readings: [:], next: iconsNext, nextGlue: flat(iconsNext),
                   nextReadings: [:], hue: 0.66),
            V.Clip(name: "japanese-glued", line: jp, glue: japaneseAppGlue, readings: japanese.readings, next: jpNext,
                   nextGlue: [false, true, true, true], nextReadings: [:], hue: 0.03),
            V.Clip(name: "fast", line: fast, glue: flat(fast), readings: [:], next: fastNext, nextGlue: flat(fastNext),
                   nextReadings: [:], hue: 0.9),
            V.Clip(name: "triple", line: triple, glue: flat(triple), readings: [:], next: tripleNext,
                   nextGlue: flat(tripleNext), nextReadings: [:], hue: 0.45),
        ]
    }

    func testWritePortalFastVideoFrames() throws {
        typealias V = StageLayoutVideoTests
        guard let dir = ProcessInfo.processInfo.environment["LUNALYR_PORTAL_FAST_DIR"], !dir.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_LUNALYR_PORTAL_FAST_DIR to write Portal's fast-line frames")
        }
        let fileManager = FileManager.default
        for size in V.sizes {
            let shrink = min(1, 460 / size.stage.width)
            let cell = CGSize(width: (size.stage.width * shrink).rounded(), height: (size.stage.height * shrink).rounded())
            for clip in Self.fastClips {
                let folder = "\(dir)/\(size.name)/portal/\(clip.name)"
                let frames = folder + "/frames"
                try? fileManager.removeItem(atPath: frames)
                try fileManager.createDirectory(atPath: frames, withIntermediateDirectories: true)
                let painter = V.Painter(size: size.stage, renderer: .window)
                defer { painter.close() }
                let span = V.span(of: clip)
                let count = Int(((span.upperBound - span.lowerBound) * V.fps).rounded(.up))
                let momentFrames = V.moments(of: clip).map { Int((($0 - span.lowerBound) * V.fps).rounded()) }
                var picked: [Int: NSBitmapImageRep] = [:]
                for index in 0...count {
                    try autoreleasepool {
                        let time = span.lowerBound + Double(index) / V.fps
                        let rep = try painter.draw(V.frame(clip, composition: .portal, size: size, time: time))
                        try V.writePNG(rep, to: frames + String(format: "/%04d.png", index))
                        if momentFrames.contains(index) { picked[index] = rep }
                    }
                }
                let row = momentFrames.compactMap { picked[$0] }
                try V.writePNG(try V.sheet([row], cell: cell), to: "\(dir)/\(size.name)/portal/\(clip.name)-sheet.png")
            }
        }
    }

    // MARK: Words and syllables

    // MARK: Icons, ornaments, shapes

    static let plainLine = "drifting slowly across empty fields beneath gentle grey willows whispering softly together"
        .split(separator: " ").map(String.init)

    // MARK: Fast songs

    /// The line's pace, as `StageLyricView.lineSpeed` works it out.
    static func speed(_ runs: [StageRun]) -> Double {
        let starts = runs.map(\.start).sorted()
        let gaps = zip(starts, starts.dropFirst()).map { $1 - $0 }.filter { $0 > 0.02 }.sorted()
        guard !gaps.isEmpty else { return 1 }
        return min(3, max(1, 0.5 / max(gaps[gaps.count / 2], 0.1)))
    }

    // MARK: Smoothness

    // MARK: The strip and the window

    /// Every word is in the window while it is sung, however fast the line.
    func testTheWordBeingSungIsInTheWindow() {
        for words in [Self.fastWords, Self.tripleWords, Self.iconWords] {
            let runs = StageRun.make(words, glue: words.map { _ in false }), widths = runs.map { CGFloat($0.text.count) * 60 }
            for (k, run) in runs.enumerated() where run.end - run.start > 0.12 {
                let strip = StageLyricView.portalStrip(runs, widths: widths, gap: 100, backwards: false, at: (run.start + run.end) / 2)
                XCTAssertEqual(strip.place, Double(k), accuracy: 0.45, run.text)
            }
            let end = StageLyricView.portalStrip(runs, widths: widths, gap: 100, backwards: false, at: runs.last!.end + 1)
            XCTAssertEqual(end.along(end.middles), end.middles.last!, accuracy: 1)
            XCTAssertEqual(end.along(end.widths), widths.last!, accuracy: 1)
            let back = StageLyricView.portalStrip(runs, widths: widths, gap: 100, backwards: true, at: runs.last!.end + 1)
            XCTAssertEqual(back.middles, end.middles.map { -$0 }, "right to left, the other way")
        }
    }

    /// Exactly one of two lines draws the window, whenever the later comes.
    func testTheWindowPassesFromLineToLine() {
        for last in [3.8, 4.7, 4.95] {
            let hand = StageCarry.Hand(boundary: .init(lastOnset: last, nextOnset: 5), laterStart: 5)
            XCTAssertGreaterThan(StageMotion.portalHandover(hand), last, "the last word has been sung")
            XCTAssertLessThan(StageMotion.portalHandover(hand), 5)
            let carry = StageCarry(seed: 1, wordsBefore: 0, incoming: nil, outgoing: hand), next = StageCarry(seed: 1, wordsBefore: 3, incoming: hand, outgoing: nil)
            XCTAssertEqual(StageCarry.comesOn(next, composition: .portal), StageMotion.portalHandover(hand), "the later line is there to draw it")
            XCTAssertEqual(StageCarry.comesOn(next, composition: .hinge), StageMotion.hingeHandover(hand))
            XCTAssertNil(StageCarry.comesOn(next, composition: .torque)); XCTAssertNil(StageCarry.comesOn(carry, composition: .portal))
            XCTAssertGreaterThan(StageCarry.heldUntil(carry, composition: .portal)!, StageMotion.portalHandover(hand))
        }
    }

    /// Three ways to meet the window, never the same twice running.
    func testNeighbouringLinesMeetTheWindowDifferently() {
        for seed in -20..<40 { XCTAssertNotEqual(PortalWay.forLine(seed), PortalWay.forLine(seed + 1), "\(seed)") }
        XCTAssertEqual(Set((0..<6).map(PortalWay.forLine)).count, 3)
    }

    /// White type reads on every colour the window takes, whatever the album's.
    func testTheWindowsColoursCarryWhiteType() {
        for hue in stride(from: 0.0, to: 6.28, by: 0.3) {
            let palette = [OKLab(l: 0.8, chroma: 0.2, hue: hue), OKLab(l: 0.95, chroma: 0.05, hue: hue + 1), OKLab(l: 0.2, chroma: 0.1, hue: hue + 2)]
            var last = StageLyricView.portalColour(palette, 0)
            for step in 1...120 {
                let now = StageLyricView.portalColour(palette, Double(step) / 20), c = NSColor(Perceptual.color(now)).usingColorSpace(.sRGB)!
                let light = ArtworkPalette.RGB(c.redComponent, c.greenComponent, c.blueComponent).luminance
                XCTAssertGreaterThan(1.05 / (light + 0.05), 4.5); XCTAssertLessThan(abs(now.l - last.l), 0.05, "runs from one to the next"); last = now
            }
        }
    }

    // MARK: Drawing

    /// Portal draws every kind of line without trouble, its icons included.
    func testPortalDrawsIconsShapesAndGluedWords() throws {
        let settings = Settings(defaults: LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.Portal"), notifications: NotificationCenter())
        let lines: [([Word], [Bool])] = [
            (Self.iconWords, [Bool](repeating: false, count: Self.iconWords.count)),
            (Self.syllableWords.words, Self.syllableWords.glue),
            (Self.fastWords, [Bool](repeating: false, count: Self.fastWords.count)),
            (StageReadingTests.japanese.words, Self.japaneseAppGlue),
        ]
        for (words, glue) in lines {
            for time in stride(from: 0.9, through: 4.5, by: 0.37) {
                let view = StageLyricView(words: words, glue: glue, time: time, stageSize: CGSize(width: 900, height: 400), baseSize: 50,
                                          mood: .neutral, composition: .portal, seed: 3, settings: settings)
                    .environment(\.lyricInk, LyricInk())
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                XCTAssertNotNil(renderer.nsImage)
            }
        }
    }
}

