import SwiftUI

// MARK: - Backing vocals as their own background layer
//
// Sources write backing vocals as bracketed words inside a line: "Hold me
// (oh oh) tonight". Drawn like the lead they flash past at full size, which
// reads as rushed. They are lifted out of the line here and drawn apart: small,
// dim and behind the lead, easing in, drifting a little, and staying a beat
// after they were sung. Only word-timed lines are split (a line-timed line has
// no word times to lift them by).

enum BackingVocals {
    static let settingKey = "custom.backingVocalsLayer"

    static var isOn: Bool { isOn(in: .standard) }
    /// In one lyric style's preferences (`LyricStyle`).
    static func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: settingKey) as? Bool ?? true }

    /// A run of backing words sung together: "oh oh", "ooh".
    struct Group: Identifiable, Equatable {
        var id: Int
        var text: String
        var start: Double
        var end: Double
        /// The group's words without their brackets, to animate like any lyric.
        var words: [LyricsFetcher.Word] = []
        var glue: [Bool] = []
    }

    // MARK: Which layout the backing words animate in

    static let styleKey = "custom.backingVocalStyle"
    /// The layouts a backing group can animate in: the ones that set words
    /// loose, not the two that roll a line in (Spoken and Cutout), which
    /// would take over the stage. (Constellation was one until it was
    /// merged into Scattered; a saved "constellation" reads as Scattered.)
    static let choices: [LyricComposition] = [.scattered, .echo]

    /// The saved choice, or nil to follow the lead's layout (stored as "").
    /// Nothing saved is `ShippedDefaults.backingVocalStyle`.
    static var chosenStyle: LyricComposition? { chosenStyle(in: .standard) }
    static func chosenStyle(in defaults: UserDefaults) -> LyricComposition? {
        LyricComposition.saved(defaults.string(forKey: styleKey) ?? ShippedDefaults.backingVocalStyle.rawValue)
            .flatMap { choices.contains($0) ? $0 : nil }
    }

    /// What a group animates in: the choice, else the lead's own layout,
    /// except that the rolling three become Scattered.
    static func style(forLead lead: LyricComposition, chosen: LyricComposition? = chosenStyle) -> LyricComposition {
        if let chosen { return chosen }
        return choices.contains(lead) ? lead : .scattered
    }

    struct Split {
        var main: [LyricsFetcher.Word]
        var mainGlue: [Bool]
        var backing: [Group]
    }

    private static let opens: Set<Character> = ["(", "（"]
    private static let closes: Set<Character> = [")", "）"]

    /// Separates bracketed backing words from the lead words. `glue` runs
    /// parallel to `words`. A line made only of backing words keeps them all
    /// as backing, so the lead layer is simply empty for it.
    static func split(_ words: [LyricsFetcher.Word], glue: [Bool]) -> Split {
        var main: [LyricsFetcher.Word] = [], mainGlue: [Bool] = []
        var groups: [Group] = []
        var current: [LyricsFetcher.Word] = []
        var currentGlue: [Bool] = []
        var inside = false
        var removedBefore = false

        func flush() {
            guard !current.isEmpty else { return }
            var shown: [LyricsFetcher.Word] = [], shownGlue: [Bool] = []
            for (offset, word) in current.enumerated() {
                let text = word.text.filter { !opens.contains($0) && !closes.contains($0) }
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                shown.append(LyricsFetcher.Word(text: text, start: word.start, end: word.end))
                shownGlue.append(shown.count > 1 && currentGlue[offset])
            }
            if let first = shown.first, let last = shown.last {
                let text = LyricRuns.text(shown, glue: shownGlue).trimmingCharacters(in: .whitespacesAndNewlines)
                groups.append(Group(id: groups.count, text: text, start: first.start, end: last.end,
                                    words: shown, glue: shownGlue))
            }
            current = []
            currentGlue = []
        }

        for (index, word) in words.enumerated() {
            let joins = glue.indices.contains(index) ? glue[index] : false
            let opening = word.text.contains { opens.contains($0) }
            let closing = word.text.contains { closes.contains($0) }
            if opening { inside = true }
            if inside {
                current.append(word)
                currentGlue.append(current.count > 1 && joins)
                removedBefore = true
            } else {
                main.append(word)
                // The word after a lifted group no longer follows what it was glued to.
                mainGlue.append(removedBefore ? false : joins)
                removedBefore = false
            }
            if closing && inside {
                inside = false
                flush()
            }
        }
        flush()
        return Split(main: main, mainGlue: mainGlue, backing: groups)
    }
}

/// The backing groups of one line, animated like any lyric (in the chosen
/// layout) but small, dim and behind the lead.
struct BackingVocalLayer: View {
    let groups: [BackingVocals.Group]
    let time: Double
    let stageSize: CGSize
    let baseSize: CGFloat
    let seed: Int
    let composition: LyricComposition
    let mood: TrackMood
    /// When the lead line starts to leave: a group is gone by the time the
    /// line is (`lineExit` plus its exit span), not cut off mid-fade when the
    /// line leaves the stage.
    var lineExit: Double = .infinity
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.lyricCreditBands) private var creditBands
    @SurfaceStyle private var surfaceStyle

    /// How long a group is held at least, however brief the singing was.
    private static let minimumHold = 1.1
    private static let fadeIn = 0.45
    private static let fadeOut = 0.9

    var body: some View {
        let style = BackingVocals.style(forLead: composition, chosen: surfaceStyle.backingStyle)
        let box = CGSize(width: stageSize.width * 0.6, height: stageSize.height * 0.26)
        ZStack {
            ForEach(groups) { group in
                let level = Self.level(of: group, at: time, lineExit: lineExit, exitSpan: exitSpan)
                if level > 0.004 {
                    let hold = Self.timing(of: group, lineExit: lineExit, exitSpan: exitSpan).hold
                    LyricLineView(words: group.words, time: time, stageSize: box, baseSize: baseSize * 0.5, mood: mood,
                                  composition: style, seed: seed &+ group.id, presence: 1,
                                  lineEnd: hold, exitStart: hold, glue: group.glue)
                        .frame(width: box.width, height: box.height)
                        .layerExit(.backing, progress: Self.exitProgress(of: group, at: time, lineExit: lineExit,
                                                                         exitSpan: exitSpan), size: box.height)
                        .opacity(0.62 * level)
                        .lyricShadow(0.3 * level, radius: 6)
                        .position(position(of: group))
                }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var exitSpan: Double { LyricPhraseTiming.exitSpan(for: composition) }

    /// When a group stops holding and how long it takes to fade: held at
    /// least `minimumHold` and faded over `fadeOut`, both cut short so the
    /// group has gone when its line has (never before it is sung out).
    static func timing(of group: BackingVocals.Group, lineExit: Double = .infinity,
                       exitSpan: Double = LyricPhraseTiming.exitSpan) -> (hold: Double, fade: Double) {
        var hold = max(group.end, group.start + minimumHold)
        guard lineExit.isFinite else { return (hold, fadeOut) }
        let gone = lineExit + exitSpan
        hold = min(hold, max(group.end, lineExit))
        return (hold, max(0.15, min(fadeOut, gone - hold)))
    }

    /// 0...1: eases in over the first moments, holds, then fades out slowly.
    /// The fade-in times the fade-out: when the line's exit pulls the hold
    /// in before the fade-in has finished (a short ad-lib at a line's end),
    /// the two overlap smoothly. Taken one after the other, the level
    /// dropped by up to a fifth in one frame into a fade-out already part
    /// of the way through; a product of two smooth curves has no corner.
    static func level(of group: BackingVocals.Group, at time: Double, lineExit: Double = .infinity,
                      exitSpan: Double = LyricPhraseTiming.exitSpan) -> Double {
        let start = group.start - 0.12
        let (hold, fade) = timing(of: group, lineExit: lineExit, exitSpan: exitSpan)
        if time < start { return 0 }
        let rise: Double = Easing.smoothstep((time - start) / fadeIn)
        let fall: Double = time <= hold ? 1 : 1 - Easing.smoothstep((time - hold) / fade)
        return rise * fall
    }

    /// 0 while the group is up, then 0...1 as it leaves.
    static func exitProgress(of group: BackingVocals.Group, at time: Double, lineExit: Double = .infinity,
                             exitSpan: Double = LyricPhraseTiming.exitSpan) -> Double {
        let (hold, fade) = timing(of: group, lineExit: lineExit, exitSpan: exitSpan)
        return time <= hold ? 0 : Easing.smoothstep((time - hold) / fade)
    }

    /// The band a group takes: its own, unless a credit holds that band at
    /// any time the group is up and the other band is free then. Decided
    /// for the group's whole life, so it never jumps between bands.
    static func onTop(_ group: BackingVocals.Group, preferred: Bool, credits: [LyricCreditBand]) -> Bool {
        let from = group.start - 0.12, to = max(group.end, group.start + minimumHold) + fadeOut
        func busy(_ top: Bool) -> Bool { credits.contains { $0.top == top && $0.start < to && $0.end > from } }
        return busy(preferred) && !busy(!preferred) ? !preferred : preferred
    }

    /// A steady 0...1 per group and salt, so a group keeps its place.
    private func unit(_ index: Int, _ salt: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: abs(seed) &* 2654435761 &+ index &* 40503 &+ salt &* 9973)
        value ^= value >> 13; value = value &* 0x2545F4914F6CDD1D; value ^= value >> 29
        return Double(value % 10_000) / 10_000
    }

    /// Up near the top or down near the foot, alternating, away from the centre
    /// where the lead sits, drifting slowly.
    private func position(of group: BackingVocals.Group) -> CGPoint {
        let top = Self.onTop(group, preferred: (group.id + abs(seed)).isMultiple(of: 2), credits: creditBands)
        let x = 0.30 + 0.40 * unit(group.id, 1)
        let y = top ? 0.14 + 0.08 * unit(group.id, 2) : 0.80 + 0.07 * unit(group.id, 3)
        let drift = reduceMotion ? 0 : sin(time * 0.45 + Double(group.id)) * Double(baseSize) * 0.07
        return CGPoint(x: stageSize.width * x, y: stageSize.height * y + drift)
    }
}
