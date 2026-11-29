import AppKit
import SwiftUI
@testable import VersoCustom

// MARK: - Karaoke Controls › Cheer Pad, and its emoji on the TV
//
// The Cheer pad section on its own in a 480 × 430 pt window (to set beside
// round2/features C3), and two 1920 × 1080 karaoke frames (960 × 540 pt at
// 2x) with emoji mid-float: taps during a song (C1) and the automatic cheer
// on a 96 (C2). Every float is placed by its age, so the frames are fixed.
// Nothing plays: the Cheer pad here has the silent player.

extension UISnapshotCatalogue {
    static var karaokeCheer: [UISnapshotCase] {
        let window = UISnapshotCase.Chrome.window(styleMask: KaraokeControlsWindowController.styleMask) { window in
            KaraokeControlsWindowController.configure(window)
            window.contentMinSize = .zero
        }
        let tv = UISnapshotCase.Size.frame(CheerSnapshotFixture.tv)
        return [
            UISnapshotCase("karaoke-cheer/controls", note: "Karaoke Controls · Cheer Pad, Sound volume at 40 %",
                           chrome: window, size: .frame(CGSize(width: 480, height: 430)), looks: [.dark, .light],
                           prepare: { $0.extras.karaoke = true },
                           view: { scene in CheerSnapshotFixture.section(scene) }),
            UISnapshotCase("karaoke-cheer/tv-taps", note: "Cheer pad taps mid-song: 👏 and ❤️ rising the right edge",
                           chrome: .plain, size: tv, looks: [.dark],
                           view: { _ in CheerSnapshotFixture.taps() }),
            UISnapshotCase("karaoke-cheer/tv-auto", note: "The automatic cheer on a 96: 👏 🔥 rising beside the end card",
                           chrome: .plain, size: tv, looks: [.dark],
                           view: { _ in CheerSnapshotFixture.auto() }),
        ]
    }
}

@MainActor
enum CheerSnapshotFixture {
    /// A 1080p TV at 2x.
    static let tv = CGSize(width: 960, height: 540)

    static func section(_ scene: UISnapshotScene) -> some View {
        let options = KaraokeOptions(defaults: scene.defaults)
        options.cheerVolume = 0.4
        let cheer = KaraokeCheer(options: options, makePlayer: { KaraokeCheerSilentPlayer() })
        return ScrollView {
            KaraokeCheerSection(options: options, cheer: cheer)
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 20)
        }
        .background(Color.studio(.window))
        .themedFormControls()
    }

    private static func line(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        let tokens = text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(tokens.count)
        let words = tokens.enumerated().map { index, token in
            LyricsFetcher.Word(text: token, start: start + Double(index) * step, end: start + Double(index + 1) * step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: end + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    /// Two original lines, as in the design frames.
    static let lines = [line("I can hear the echo of the train", 10, 14),
                        line("Running through the middle of the night", 14.4, 18.4)]

    private static let font: (CGFloat) -> CTFont = { KaraokeFont.face(size: $0, hero: true) }
    private static let readingFont: (CGFloat) -> CTFont = { KaraokeFont.face(size: $0, hero: false) }

    /// Floats sent `ages` seconds before now, with the board's own seeds.
    static func floats(_ ages: [(emoji: String, age: Double)], now: Double, firstSeed: Int = 0) -> [KaraokeCheerFloat] {
        ages.enumerated().map { index, item in
            KaraokeCheerFloat(id: index, emoji: item.emoji, born: now - item.age,
                              seed: KaraokeCheerMotion.seed(firstSeed + index))
        }
    }

    static func taps() -> some View {
        let schedule = KaraokeSchedule(lines: lines)
        let time = 13.2, now = 1_000.0
        let lane = KaraokeCheerLane(layer: tv, lyricTop: KaraokeCheerLane.lyricTop(
            look: .stage, height: tv.height, scale: 1, spaced: KaraokeCheerLane.spaced(schedule, readings: [:])))
        let cache = KaraokeTextCache()
        let sent = floats([("👏", 2.55), ("👏", 2.1), ("❤️", 1.6), ("👏", 1.25), ("👏", 0.75), ("❤️", 0.3)], now: now)
        return ZStack {
            KaraokeSceneView(scene: .city, time: 40)
            KaraokeStage(lines: lines, readings: [:], schedule: schedule, time: time, look: .stage, scrollColours: nil,
                         reduceMotion: false, font: font, readingFont: readingFont, cache: cache)
            KaraokeTitle(title: "City Lights", artist: "Lunar Tides", time: time, firstAppear: schedule.entries.first?.appear,
                         mode: .cornerOnly, font: font, cache: cache)
            KaraokeCheerCanvas(floats: sent, wall: now, lane: lane)
        }
        .frame(width: tv.width, height: tv.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    static func auto() -> some View {
        let schedule = KaraokeSchedule(lines: lines)
        let cardStart = 19.0, time = cardStart + 2.4, now = 2_000.0
        let lane = KaraokeCheerLane(layer: tv, lyricTop: KaraokeCheerLane.lyricTop(
            look: .stage, height: tv.height, scale: 1, spaced: KaraokeCheerLane.spaced(schedule, readings: [:])))
        let score = KaraokeScore(presence: .init(points: 30, outOf: KaraokeScoring.presencePoints),
                                 timing: .init(points: 24, outOf: KaraokeScoring.timingPoints),
                                 steadiness: .init(points: 24, outOf: KaraokeScoring.steadinessPoints),
                                 expression: .init(points: 18, outOf: KaraokeScoring.expressionPoints))
        // The burst went up with the card: 👏 🔥 👏 🔥, 0.35 s apart.
        let burst = KaraokeCheer.autoBurst.enumerated().map { index, emoji in
            (emoji: emoji, age: 1.8 - Double(index) * KaraokeCheer.burstStep)
        }
        let cache = KaraokeTextCache()
        return ZStack {
            KaraokeSceneView(scene: .city, time: 52)
            KaraokeStage(lines: lines, readings: [:], schedule: schedule, time: time, look: .stage, scrollColours: nil,
                         reduceMotion: false, font: font, readingFont: readingFont, cache: cache)
            KaraokeScoreView(live: KaraokeLiveState(), result: score, cardStart: cardStart, time: time,
                             font: font, labelFont: readingFont, cache: cache)
            KaraokeCheerCanvas(floats: floats(burst, now: now, firstSeed: 6), wall: now, lane: lane)
        }
        .frame(width: tv.width, height: tv.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }
}
