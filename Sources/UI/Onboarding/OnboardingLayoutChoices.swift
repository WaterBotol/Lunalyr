import AppKit
import SwiftUI

// MARK: Lyric layouts

/// The layouts the look step shows after Custom Mix, each as a still: a
/// few of the reworked ones and Text messages, the one in use always among
/// them.
enum LayoutChoices {
    static let featured: [LyricComposition] = [.portal, .mosaic, .torque, .textMessages]

    /// The featured layouts, or, when another is in use, that one first in
    /// place of the last reworked one (Text messages always stays).
    static func shown(current: LyricComposition?) -> [LyricComposition] {
        guard let current, !featured.contains(current) else { return featured }
        var rest = featured
        rest.remove(at: rest.count - 2)
        return [current] + rest
    }

    /// How many more Settings › Look offers than `shown`.
    static func more(shown: [LyricComposition]) -> Int {
        let all = LyricCompositionGroup.allCases.flatMap(\.layouts)
        return all.filter { !shown.contains($0) }.count
    }
}

/// One layout setting the sample line over the sample wallpaper, scaled
/// down from a stage the size of a small desktop.
struct LayoutThumbnail: View {
    let composition: LyricComposition
    /// Plays the line (a few times, then holds) rather than holding it.
    var plays = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunalyrRendersLiveContent) private var live
    @Environment(\.controlActiveState) private var activeState
    @State private var started = Date()

    static let words: [LyricsFetcher.Word] = {
        let texts = SampleLyric.lines.flatMap { $0 }
        return texts.enumerated().map { index, text in
            LyricsFetcher.Word(text: text, start: 1 + Double(index) * beat, end: 1 + Double(index) * beat + beat * 0.9)
        }
    }()
    static let beat = 0.42
    static let lineEnd = 1 + Double(words.count) * beat
    static let exitStart = lineEnd + 1.2
    /// One play, with a breath before the next.
    static let cycle = exitStart + 1.4
    static let plays = 3
    /// Where a still picture holds: the line just sung in full.
    static let held = lineEnd + 0.9

    /// The time in the line `elapsed` seconds after it started playing.
    static func time(after elapsed: TimeInterval) -> TimeInterval {
        guard elapsed < Double(plays) * cycle else { return held }
        return elapsed.truncatingRemainder(dividingBy: cycle)
    }

    var body: some View {
        let size = LunalyrDesign.Onboarding.layoutThumb
        ZStack {
            SampleWallpaper()
            if plays && live && !reduceMotion && activeState != .inactive {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    line(at: Self.time(after: context.date.timeIntervalSince(started)))
                }
            } else {
                line(at: Self.held)
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
        .onChange(of: plays) { _, playing in
            if playing { started = Date() }
        }
        .accessibilityHidden(true)
    }

    private func line(at time: TimeInterval) -> some View {
        let stage = LunalyrDesign.Onboarding.layoutStage
        let size = LunalyrDesign.Onboarding.layoutThumb
        let plain = [Bool](repeating: false, count: Self.words.count)
        let glue = plain
        return LyricLineView(words: Self.words, time: time, stageSize: stage, baseSize: 56, composition: composition,
                             seed: 3, lineEnd: Self.lineEnd, exitStart: Self.exitStart, glue: glue,
                             liftsBackingVocals: false)
            .modifier(FittedLyricStage(available: CGSize(width: stage.width * 0.9, height: stage.height * 0.86)))
            .frame(width: stage.width, height: stage.height)
            .environment(\.lyricInk, LyricInk())
            .scaleEffect(size.width / stage.width)
            .frame(width: size.width, height: size.height)
    }
}
