import SwiftUI
import XCTest
@testable import VersoCustom

/// Into a break in the singing and out of it, in the whole lyric layer as the app draws it, frame by frame. (The owner, 27 Dec
/// 2026: "transitioning into the instrumentals and out of the instrumentals can be choppy sometimes ... and into the next line
/// its preview is wrong"; an hour later: "I dont like any of the instrumental bits cause they take up too much of the screen".)
@MainActor
final class BreakHandoverTests: XCTestCase {
    private static func song(_ rows: [String], pause: Double, after row: Int, translated: Bool = false, timed: Bool = true) -> [LyricsFetcher.Line] {
        var now = 1.0
        return rows.enumerated().map { n, text in
            let words = text.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($1), start: now + Double($0) * 0.42, end: now + Double($0 + 1) * 0.42) }
            // (A source that times only lines gives every word its line's start.)
            let sung = timed ? words : words.map { LyricsFetcher.Word(text: $0.text, start: now, end: words.last!.end) }
            var line = LyricsFetcher.Line(start: now, end: words.last!.end, text: text, words: sung, isInstrumental: false, wordTimed: timed)
            if translated { line.translation = "alle Laternen gehen langsam nach Hause" }
            now = line.end + (n == row ? pause : 0.5)
            return line
        }
    }

    private struct Stage {
        /// The frames that change far more than those about them (a camera setting out changes each a little more than the last),
        /// and how much light there is at least: means over the picture, of the grey scale's 255.
        var leaps: (_ from: Double, _ to: Double) throws -> (all: [String], lit: Double)
        var show: (_ lines: [LyricsFetcher.Line], _ mix: String, _ card: Bool) -> Void
        /// In one layout, without a card.
        var set: (_ lines: [LyricsFetcher.Line], _ layout: LyricComposition) -> Void
        /// Which of the picture's points have something on them, with Reduce Motion on.
        var still: (_ time: Double) throws -> [Bool]
    }
    private static let rows = (LyricMixTests.verseOne + "/" + LyricMixTests.chorus).split(separator: "/").map(String.init)

    /// The app's own layer at the owner's settings; everything is put back after.
    private func onStage(_ work: (Stage) throws -> Void) throws {
        let size = CGSize(width: 960, height: 540), m = LyricViewportMetrics(size: size)
        let music = FakeMusicApp(); music.queue = [FakeMusicApp.Song(id: "00000000000000B1", name: "Paper Harbour", artist: "Made Up", album: "Two Voices", duration: 90)]; music.position = 12
        let harness = PlayerHarness(music: music); harness.start()
        let model = LyricsViewModel.shared, settings = VersoCustom.Settings.shared, extras = LunalyrExtras.shared, defaults = UserDefaults.standard, keys = [OpeningTitle.settingKey, OpeningTitle.alwaysKey]
        let saved = (model.lines, settings.lyricComposition, settings.lyricMix, settings.lyricScale, settings.showInterludes, extras.lyricsHidden, extras.showsTranslations, extras.translationPlacement), cards = keys.map { defaults.object(forKey: $0) }
        defer {
            (model.lines, settings.lyricComposition, settings.lyricMix, settings.lyricScale, settings.showInterludes, extras.lyricsHidden, extras.showsTranslations, extras.translationPlacement) = saved
            for (key, value) in zip(keys, cards) { defaults.set(value, forKey: key) }
        }
        model.plainLines = []; model.notFound = false; model.isLoading = false; extras.lyricsHidden = false; extras.showsTranslations = true; extras.translationPlacement = .below
        settings.lyricScale = 1.5; settings.showInterludes = true; settings.lyricComposition = nil
        func view(_ time: Double, still: Bool = false) -> some View {
            LyricLayer(time: time, baseSize: m.baseSize, maxWidth: m.stageSize.width, maxHeight: m.stageSize.height, mood: .neutral, accent: .orange, trackSeed: 1, wall: 800_000_000 + time, measuredBackdrop: 0.03)
                .environment(\.lyricReduceMotion, still).environment(\.lyricStageReach, CGSize(width: (size.width - m.stageSize.width) / 2, height: (size.height - m.stageSize.height) / 2))
                .environmentObject(harness.monitor).environment(\.lyricInk, LyricInk()).frame(width: size.width, height: size.height).background(.black)
        }
        func leaps(_ from: Double, _ to: Double) throws -> (all: [String], lit: Double) {
            let renderer = ImageRenderer(content: view(from - 0.3)); renderer.scale = 0.25; _ = renderer.cgImage
            var last: [UInt8]?, steps: [(at: Double, by: Double)] = [], lit = Double.infinity
            for time in stride(from: from, to: to, by: 1.0 / 60) {
                renderer.content = view(time)
                let image = try XCTUnwrap(renderer.cgImage); var now = [UInt8](repeating: 0, count: 240 * 135)
                CGContext(data: &now, width: 240, height: 135, bitsPerComponent: 8, bytesPerRow: 240, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 240, height: 135))
                if let last { steps.append((time - from, Double(zip(last, now).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(now.count))) }
                lit = min(lit, Double(now.reduce(0) { $0 + Int($1) }) / Double(now.count)); last = now
            }
            let all = steps.indices.dropFirst(2).dropLast(2).filter { i in steps[i].by > 2 && steps[i].by > 2 * max(steps[i - 2].by, steps[i - 1].by, steps[i + 1].by, steps[i + 2].by) }
            return (all.map { String(format: "%.1f after %.2f s", steps[$0].by, steps[$0].at) }, lit)
        }
        try work(Stage(leaps: leaps, show: { lines, mix, card in
            for key in keys { defaults.set(card, forKey: key) }
            settings.lyricComposition = nil; settings.lyricMix = mix; model.lines = lines
        }, set: { lines, layout in
            for key in keys { defaults.set(false, forKey: key) }
            settings.lyricMix = nil; settings.lyricComposition = layout; model.lines = lines
        }, still: { time in
            let renderer = ImageRenderer(content: view(time, still: true)); renderer.scale = 0.5; _ = renderer.cgImage; renderer.content = view(time, still: true)
            let image = try XCTUnwrap(renderer.cgImage); var now = [UInt8](repeating: 0, count: 480 * 270)
            CGContext(data: &now, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 480, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 480, height: 270))
            return now.map { $0 > 60 }
        }))
    }

    /// Into it the line fades where it stands, and out of it the next one's first word comes up where it is sung.
    func testNothingLeapsIntoABreakOrOutOfIt() throws {
        try onStage { stage in
            for (mix, translated, card, pause, timed) in [("headliner", false, true, 9.0, true), ("headliner", true, true, 9, true), ("block", true, false, 3.4, true), ("printShop", true, true, 6, true), ("headliner", false, true, 9, false), ("afterHours", true, false, 4, false)] {
                let lines = Self.song(Self.rows, pause: pause, after: 5, translated: translated, timed: timed), over = lines[5].end, next = lines[6].start
                let note = "\(mix), \(pause) s\(translated ? ", translated" : "")\(card ? ", over a title card" : "")\(timed ? "" : ", timed by lines")", layouts = LyricMixPlan.make(try XCTUnwrap(LyricMix.named(mix)), lines: lines, seed: 1).layouts
                stage.show(lines, mix, card)
                XCTAssertEqual(try stage.leaps(over, over + 0.35).all, [], "into it, from \(layouts[5]): \(note)")
                let out = try stage.leaps(next - 0.95, next + 0.10); XCTAssertEqual(out.all, [], "out of it, to \(layouts[6]): \(note)")
                XCTAssertGreaterThan(try stage.leaps(next - 0.40, next - 0.20).lit, 1.5, "its first word is there ahead of the voice: \(note)")
            }
        }
    }

    /// "they take up too much of the screen": in the middle of one there is little to see, whatever the layout.
    func testABreakIsSmall() throws {
        try onStage { stage in
            let lines = Self.song(Self.rows, pause: 8, after: 5), middle = lines[5].end + 3
            // (Pour's paint stays up behind them; Cutout's are on their slip of paper.)
            for layout in LyricComposition.allCases where ![.book, .textMessages, .pour].contains(layout) {
                stage.set(lines, layout)
                for later in [0, 2.6] { XCTAssertLessThan(try stage.leaps(middle + later, middle + later + 0.1).lit, layout == .cutout ? 1.5 : 0.8, "\(layout), \(3 + later) s in") }
            }
        }
    }

    /// With Reduce Motion the dots stand, in every layout that moves them its own way.
    func testTheDotsStandStillWithReduceMotion() throws {
        try onStage { stage in
            let lines = Self.song(Self.rows, pause: 8, after: 5), middle = lines[5].end + 2.6
            for layout in LyricComposition.allCases where RestDance.of(layout) != nil && layout != .pour {
                stage.set(lines, layout)
                let first = try stage.still(middle); XCTAssertGreaterThan(first.filter { $0 }.count, 20, "\(layout)")
                for later in [0.5, 1.1, 1.7] { XCTAssertLessThan(zip(first, try stage.still(middle + later)).filter { $0 != $1 }.count, 12, "\(layout), \(later) s on") }
            }
        }
    }

    /// From one layout to the next there is always something on the stage, whether a song is timed by its words or its lines.
    func testTheStageIsNeverEmptyBetweenTwoLayouts() throws {
        try onStage { stage in
            for (mix, timed) in [("headliner", true), ("headliner", false), ("daydream", true), ("daydream", false)] {
                let lines = Self.song(Self.rows, pause: 0.5, after: 5, timed: timed), plan = LyricMixPlan.make(try XCTUnwrap(LyricMix.named(mix)), lines: lines, seed: 1); stage.show(lines, mix, false)
                XCTAssertGreaterThanOrEqual(plan.seams.count, 3)
                for (row, seam) in plan.seams { XCTAssertGreaterThan(try stage.leaps(lines[row].start - 0.55, lines[row].start + 0.15).lit, 2, "\(mix), \(timed ? "words" : "lines"), \(plan.layouts[row - 1]) to \(plan.layouts[row]) by \(seam)") }
            }
        }
    }
}
