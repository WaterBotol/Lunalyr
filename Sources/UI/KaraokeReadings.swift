import CoreText
import SwiftUI

// MARK: - Readings under a karaoke line, and the rows' spacing
//
// The owner said yes to these from the features renders (work/karaoke-mode-
// renders/round2/features/README.md §1, R1–R6 and R4b–c; motion in
// round2e/README.md §5e):
//
// - The romanisation sits under its line at half size and is wiped with it.
//   The translation sits under that, 0.4 of the line's size, white with the
//   dark edge, and is never wiped: it says what the line means, not when.
// - A backing line under a romanised line ran into the next row's capitals,
//   and the reading row repeated the backing words' readings. Now Stage and
//   Neon part their rows by the deepest stack hung under any line of the
//   song, worked out once per song (so they never jump while it plays), and
//   Band moves its line up to keep its next line clear; the backing words'
//   readings belong to the backing line only.
// - The romanisation comes in 60 ms after its line and the translation
//   120 ms after, each rising 0.08 of the type size as it fades in over the
//   line's 180 ms; they leave with the line. Reduce Motion: no rise, no
//   stagger.

/// What hangs under a line, in type sizes below its baseline.
struct KaraokeStack: Equatable {
    /// Each sub-line's baseline under the line's.
    var reading: CGFloat
    var translation: CGFloat = 0
    var backing: CGFloat = KaraokeStack.backingAlone
    /// The lowest sub-line's baseline (0 for none).
    var deepest: CGFloat = 0
    /// Where the stack's lowest ink ends, descenders and edges in.
    var depth: CGFloat = KaraokeStack.leadDepth

    /// The romanisation's baseline (Stage, Neon; Band's is 0.6), set for
    /// the karaoke faces (`KaraokeType.Drop`; 0.62 before round 3).
    static var readingDrop: CGFloat { KaraokeType.Drop.reading }
    /// The translation's, below the romanisation's (0.46 in the features
    /// renders), or under the line alone.
    static var translationGap: CGFloat { KaraokeType.Drop.translationGap }
    static let translationAlone: CGFloat = 0.58
    /// The backing line's, below the romanisation's, below the
    /// translation's, or under the line alone.
    static let backingAfterReading: CGFloat = 0.55
    static let backingAfterTranslation: CGFloat = 0.58
    static let backingAlone: CGFloat = 0.66
    /// How far each one's ink reaches below its baseline.
    static let leadDepth: CGFloat = 0.22
    static let readingInk: CGFloat = 0.12
    static let translationInk: CGFloat = 0.10
    static let backingInk: CGFloat = 0.17
    /// From a stack's lowest ink to the next row's baseline: its capitals
    /// and edge (kana and kanji reach about 0.84) and a gap.
    static let clearance: CGFloat = 0.90

    init(reading: Bool, translation: Bool, backing: Bool, readingDrop: CGFloat = KaraokeStack.readingDrop,
         translationGap: CGFloat = KaraokeStack.translationGap) {
        self.reading = readingDrop
        var y: CGFloat = 0
        if reading {
            y = readingDrop
            depth = y + Self.readingInk
        }
        if translation {
            y = reading ? y + translationGap : Self.translationAlone
            self.translation = y
            depth = y + Self.translationInk
        }
        if backing {
            y = reading || translation ? y + (translation ? Self.backingAfterTranslation : Self.backingAfterReading)
                : Self.backingAlone
            self.backing = y
            depth = y + Self.backingInk
        }
        deepest = y
    }
}

/// The rows' spacing for a whole song: the deepest stack any line hangs
/// under itself.
struct KaraokeStackPlan: Equatable {
    /// Each sung line's stack, by its index in the song's lines.
    var stacks: [Int: KaraokeStack] = [:]
    /// Some line has a reading, a translation or backing words.
    var spaced = false
    var depth: CGFloat = KaraokeStack.leadDepth
    var deepest: CGFloat = 0

    /// Rows part by this many type sizes: 1.85 with sub-lines (1.42
    /// without), or more when a stack would reach the next row's capitals.
    var pitch: CGFloat { max(spaced ? 1.85 : 1.42, depth + KaraokeStack.clearance) }
    /// The bottom row is lifted by this many type sizes for its stack.
    var bottomDrop: CGFloat { max(spaced ? KaraokeStack.readingDrop : 0, deepest) }

    init(stacks: [Int: KaraokeStack], spaced: Bool) {
        self.stacks = stacks
        self.spaced = spaced
        depth = stacks.values.map(\.depth).max() ?? KaraokeStack.leadDepth
        deepest = stacks.values.map(\.deepest).max() ?? 0
    }
}

extension KaraokeStage {
    /// Where each row's baseline sits for a song spaced by `plan`.
    static func baselines(height: CGFloat, type: CGFloat, plan: KaraokeStackPlan, footInset: CGFloat) -> [CGFloat] {
        let bottom = height - height * 0.085 - type * plan.bottomDrop - footInset
        return [bottom - type * plan.pitch, bottom]
    }

    /// The romanisation `entry` shows, joined, and its words: none when it
    /// reads the same as the line. Backing words' readings are left out;
    /// they belong to the backing line, which is set on its own.
    func readingWords(_ entry: KaraokeSchedule.Entry, line: LyricsFetcher.Line) -> (text: String, words: [LyricsFetcher.Word])? {
        guard let all = readings[entry.line], !all.isEmpty else { return nil }
        let words = Self.leadReadings(all, backing: schedule.backing[entry.line])
        let joined = words.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " ")
        return LyricReadingPairs.isDistinct(joined, from: line.text) ? (joined, words) : nil
    }

    /// `readings` without the ones inside a backing word's time (a word's
    /// reading keeps its word's times, `LyricRomanizer`).
    static func leadReadings(_ readings: [LyricsFetcher.Word], backing: KaraokeBacking?) -> [LyricsFetcher.Word] {
        guard let backing else { return readings }
        let spans = backing.groups.flatMap(\.words)
        return readings.filter { reading in
            !spans.contains { reading.start >= $0.start - 0.001 && reading.end <= $0.end + 0.001 }
        }
    }

    /// The translation `entry` shows, or none.
    func translation(_ entry: KaraokeSchedule.Entry) -> String? {
        guard let text = translations[entry.line]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        return text
    }

    /// The song's stacks, worked out once per song (and again only when
    /// its readings or translations arrive). Band sets its reading at
    /// `readingDrop` 0.6 and shows no translation.
    func stackPlan(readingDrop: CGFloat = KaraokeStack.readingDrop, translated: Bool = true) -> KaraokeStackPlan {
        var hasher = Hasher()
        hasher.combine(schedule.entries.count)
        hasher.combine(schedule.entries.first?.start)
        hasher.combine(schedule.entries.last?.end)
        hasher.combine(readingDrop)
        hasher.combine(translated)
        hasher.combine(look.hasBackingLane)
        for entry in schedule.entries {
            hasher.combine(readings[entry.line]?.count ?? -1)
            hasher.combine(readings[entry.line]?.first?.text)
            if translated { hasher.combine(translations[entry.line]?.isEmpty == false) }
            hasher.combine(schedule.backing[entry.line] != nil)
        }
        let key = hasher.finalize()
        return cache.stackPlan(key) {
            var stacks: [Int: KaraokeStack] = [:]
            var spaced = false
            for entry in schedule.entries {
                let line = schedule.lead(entry, in: lines)
                let reading = readingWords(entry, line: line) != nil
                let hasTranslation = translated && translation(entry) != nil
                // On the lane (Stage, Neon), backing words hang under no line.
                let backing = backingUnderLine(entry)
                spaced = spaced || reading || hasTranslation || backing
                stacks[entry.line] = KaraokeStack(reading: reading, translation: hasTranslation, backing: backing,
                                                  readingDrop: readingDrop)
            }
            return KaraokeStackPlan(stacks: stacks, spaced: spaced)
        }
    }

    // MARK: Sub-lines coming in (round2e motion e)

    /// The romanisation comes in this long after its line, the translation twice that.
    static let subStagger = 0.06
    /// Each rises this share of the type size to its baseline as it fades in.
    static let subRise: CGFloat = 0.08

    /// How present sub-line `order` (1 the romanisation, 2 the translation)
    /// of `entry` is: its line's presence, its arrival `order` staggers
    /// later. With Reduce Motion, the line's own.
    func subPresence(_ entry: KaraokeSchedule.Entry, order: Int) -> Double {
        guard !reduceMotion else { return KaraokeSchedule.presence(entry, at: time) }
        let arrive = Easing.smoothstep((time - entry.appear - Self.subStagger * Double(order)) / KaraokeSchedule.fadeIn)
        let leave = 1 - Easing.smoothstep((time - entry.leave)
                                          / (entry.replaced ? KaraokeSchedule.swapOut : KaraokeSchedule.fadeOut))
        return arrive * leave
    }

    /// How far below its baseline sub-line `order` still is as it comes in.
    func subDrop(_ entry: KaraokeSchedule.Entry, order: Int, type: CGFloat) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let arrive = Easing.smoothstep((time - entry.appear - Self.subStagger * Double(order)) / KaraokeSchedule.fadeIn)
        return CGFloat(1 - arrive) * Self.subRise * type
    }

    /// `entry`'s translation set at `type`'s translation size, in the
    /// translation's face.
    func translationText(_ words: String, type: CGFloat) -> KaraokeText {
        let size = (type * KaraokeType.Share.translation).rounded()
        return cache.text(words, words: [], start: 0, end: 0, size: size, font: translationFont ?? readingFont)
    }
}
