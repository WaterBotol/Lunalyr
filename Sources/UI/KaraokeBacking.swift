import CoreText
import SwiftUI

// MARK: - Backing vocals on their own line
//
// The owner picked "A · Own line under the lead" from the renders
// (work/karaoke-mode-renders/round2/backing/backing.png). Backing words a
// source writes in brackets ("calling (calling) out my name") are lifted out
// of the line: the lead is set and wiped without them, and each run of
// backing words is set small under the lead word it follows, wiped on its own
// times, light grey turning aqua. A line made only of backing words is set
// where its lead would go, at the backing size.

/// One line's backing words, lifted out of it.
struct KaraokeBacking: Equatable {
    /// A run of backing words sung together.
    struct Group: Equatable {
        /// The lead word it is set under: the one it follows, or the first
        /// when it comes before them all.
        var anchor: Int
        /// Its words without their brackets.
        var words: [LyricsFetcher.Word]
        var text: String
        var start: Double { words.first?.start ?? 0 }
        var end: Double { words.last?.end ?? 0 }
    }

    /// The line without its backing words: its text, words and start are
    /// the lead's (empty for a line made only of backing words).
    var lead: LyricsFetcher.Line
    var groups: [Group]

    var start: Double { groups.map(\.start).min() ?? 0 }
    var end: Double { groups.map(\.end).max() ?? 0 }

    private static let opens: Set<Character> = ["(", "（"]
    private static let closes: Set<Character> = [")", "）"]

    /// `line`'s backing words lifted out, or nil when it has none. Only
    /// word-timed lines are split (as `BackingVocals` does).
    static func lift(_ line: LyricsFetcher.Line) -> KaraokeBacking? {
        guard line.wordTimed, line.words.contains(where: { $0.text.contains(where: opens.contains) }) else { return nil }
        let split = BackingVocals.split(line.words, glue: LyricRuns.glue(line.words, in: line.text))
        guard !split.backing.isEmpty else { return nil }
        // Each run's anchor: how many lead words came before it, less one.
        // The same walk as `BackingVocals.split`, which drops runs with no
        // letters, so this does too.
        var anchors: [Int] = []
        var inside = false, leadWords = 0, anchor = 0, letters = false
        for word in line.words {
            let opening = word.text.contains(where: opens.contains)
            let closing = word.text.contains(where: closes.contains)
            if opening, !inside { anchor = max(0, leadWords - 1); letters = false }
            if opening { inside = true }
            if inside {
                let bare = word.text.filter { !opens.contains($0) && !closes.contains($0) }
                if !bare.trimmingCharacters(in: .whitespaces).isEmpty { letters = true }
            } else {
                leadWords += 1
            }
            if closing, inside {
                inside = false
                if letters { anchors.append(anchor) }
            }
        }
        if inside, letters { anchors.append(anchor) }
        let groups = split.backing.enumerated().map { index, group in
            Group(anchor: anchors.indices.contains(index) ? anchors[index] : 0, words: group.words, text: group.text)
        }
        var lead = line
        lead.words = split.main
        lead.text = LyricRuns.text(split.main, glue: split.mainGlue)
        if let first = split.main.first { lead.start = first.start }
        return KaraokeBacking(lead: lead, groups: groups)
    }
}

extension KaraokeColours {
    /// Backing words: light grey, sung aqua (edge colours only with an outline, `KaraokeType.edge`).
    static let backingAqua = Color(red: 0.15, green: 0.82, blue: 0.85)
    static let backing = KaraokeColours(unsung: Color(white: 0.86), unsungEdge: Color(red: 0.03, green: 0.04, blue: 0.10),
                                        sung: backingAqua, sungEdge: .white)
}

extension KaraokeStage {
    /// Backing type against the lead's.
    static var backingShare: CGFloat { KaraokeType.Share.backing }

    /// How far under the lead's baseline its backing line sits: 0.66 type,
    /// or under the romanisation when there is one.
    static func backingDrop(type: CGFloat, reading: Bool) -> CGFloat {
        reading ? type * 0.62 + type * readingShare * 1.1 : type * 0.66
    }

    enum Align { case leading, centre, trailing }

    /// `entry`'s backing groups, each under its anchor word of `lead` (set
    /// at `origin`, scaled by `fit`), `below` under its baseline, kept
    /// inside `margin`. With no lead, the backing goes where it would,
    /// aligned as it would be. Neon draws them in its tubes, lit aqua.
    func drawBacking(_ entry: KaraokeSchedule.Entry, lead: KaraokeText, at origin: CGPoint, fit: CGFloat,
                     type: CGFloat, below: CGFloat, margin: CGFloat, align: Align, opacity: Double,
                     lineScale: CGFloat = 1, in context: GraphicsContext, width: CGFloat) {
        guard opacity > 0.002, let backing = schedule.backing[entry.line] else { return }
        let size = (type * Self.backingShare).rounded()
        let texts = backing.groups.map { group in
            cache.text(group.text, words: group.words, start: group.start, end: group.end, size: size, font: font)
        }
        let room = width - 2 * margin
        // With no lead, the groups go one after another where the lead would.
        let alone = backing.lead.words.isEmpty
        let gap = size * 0.35
        let total = texts.reduce(0) { $0 + $1.width } + gap * CGFloat(max(0, texts.count - 1))
        let aloneScale = min(lineScale, room / max(total, 1))
        var cursor: CGFloat
        switch align {
        case .leading: cursor = margin
        case .centre: cursor = (width - total * aloneScale) / 2
        case .trailing: cursor = width - margin - total * aloneScale
        }
        for (group, text) in zip(backing.groups, texts) {
            let at: CGPoint
            let scale: CGFloat
            if alone {
                scale = aloneScale
                at = CGPoint(x: cursor, y: origin.y)
                cursor += (text.width + gap) * scale
            } else {
                scale = min(lineScale, room / max(text.width, 1))
                let anchor = lead.words.indices.contains(group.anchor) ? lead.words[group.anchor].x0 * fit : 0
                at = CGPoint(x: min(max(origin.x + anchor, margin), width - margin - text.width * scale), y: origin.y + below)
            }
            let wipe = text.wipe(at: time)
            if look == .neon {
                KaraokePainter.drawNeon(text, at: at, scale: scale, opacity: opacity, wipe: wipe,
                                        glow: KaraokeColours.backingAqua, in: context)
            } else {
                KaraokePainter.draw(text, at: at, scale: scale, opacity: opacity, wipe: wipe, colours: .backing,
                                    in: context)
            }
        }
    }
}
