import SwiftUI

// MARK: - Backing vocals
//
// Sources write backing vocals as bracketed words inside a line: "Hold me
// (oh oh) tonight". Drawn like the lead they flash past at full size, which
// reads as rushed. They are lifted out of the line here and answer it from a
// place of their own: one row under the lead, smaller, each word faint until
// it is sung (`SungCaption`). Where the lead is silent they have the middle
// to themselves. (Until 24 Dec 2026 each group came up somewhere near the top
// or the foot, in a layout of its own.) Only word-timed lines are split (a
// line-timed line has no word times to lift them by).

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

    /// Which layout they animated in, until 24 Dec 2026. No longer read;
    /// stored choices are left as they are.
    static let styleKey = "custom.backingVocalStyle"

    /// The lines as a layout sets them: one that is all backing vocals has
    /// nothing to answer, so it is set as the lead is, without its brackets.
    static func leading(_ lines: [LyricsFetcher.Line]) -> [LyricsFetcher.Line] {
        lines.map { line in
            guard line.wordTimed, !line.isInstrumental, let first = line.words.first, first.text.contains(where: opens.contains), split(line.words, glue: []).main.isEmpty else { return line }
            var line = line
            func bare(_ text: String) -> String { text.filter { !opens.contains($0) && !closes.contains($0) } }
            line.words = line.words.map { LyricsFetcher.Word(text: bare($0.text), start: $0.start, end: $0.end) }
            line.text = bare(line.text)
            return line
        }
    }
    /// `glue` parted where a bracket opens or closes: a word written without
    /// a space before one ("鳴る(ルル") is not part of what is in it.
    static func parting(_ glue: [Bool], of words: [LyricsFetcher.Word]) -> [Bool] {
        guard glue.count == words.count else { return glue }
        return glue.indices.map { glue[$0] && !words[$0].text.contains(where: opens.contains) && !($0 > 0 && words[$0 - 1].text.contains(where: closes.contains)) }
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

/// The backing groups of one line, in one row.
struct BackingVocalLayer: View {
    let groups: [BackingVocals.Group]
    let time: Double
    let baseSize: CGFloat
    let width: CGFloat
    let font: (CGFloat) -> Font
    /// Nothing else is sung in the line.
    var alone = false
    /// When the lead line starts to leave: a group is gone by the time the
    /// line is, not cut off mid-fade when the line leaves the stage.
    var lineExit: Double = .infinity
    var exitSpan: Double = LyricPhraseTiming.exitSpan

    /// Their size against the lead's type size.
    static let share: CGFloat = 0.46, aloneShare: CGFloat = 0.78
    /// How long a group is held at least, however brief the singing was.
    private static let minimumHold = 1.1
    private static let fadeIn = 0.45
    private static let fadeOut = 0.9

    /// A row's words: each group comes as it is about to answer, in the
    /// place kept for it, so nothing already there moves over.
    static func words(_ groups: [BackingVocals.Group]) -> [SungCaption.Word] {
        var result: [SungCaption.Word] = []
        for group in groups {
            for (index, word) in group.words.enumerated() {
                let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if index > 0, group.glue.indices.contains(index), group.glue[index], !result.isEmpty {
                    result[result.count - 1].text += text
                    result[result.count - 1].end = word.end
                } else {
                    result.append(SungCaption.Word(id: result.count, text: text, start: word.start, end: word.end, appears: group.start - 0.26, parted: index == 0 && !result.isEmpty))
                }
            }
        }
        return result
    }

    var body: some View {
        let size = baseSize * (alone ? Self.aloneShare : Self.share)
        // The row goes as one, once its last group has been held.
        let last = groups.max { $0.end < $1.end }
        let gone = last.map { Self.exitProgress(of: $0, at: time, lineExit: lineExit, exitSpan: exitSpan) } ?? 0
        SungCaption(words: Self.words(groups), time: time, font: font(size), size: size, width: width, strength: alone ? 1 : 0.86, alive: true)
            .layerExit(.backing, progress: gone, size: size * 2)
            .opacity(1 - gone)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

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
}
