import SwiftUI

// MARK: - A line of words that lights up as it is sung
//
// What goes with the lyric rather than being it: its romanisation, and the
// voices behind the lead. Both used to be set in pieces: a small label under
// each word, swinging and tilting with it, and backing words wherever at the
// top or the foot there was room. (The owner, 24 Dec 2026: "Completely
// rework how romanisations and background vocals/credits work in non-book
// layouts".) Now each is one steady row in one place, faint until it is
// sung, and each word lifts a little as the voice comes to it.

struct SungCaption: View {
    struct Word: Identifiable, Equatable {
        var id: Int
        var text: String
        var start: Double
        var end: Double
        /// Not there before this (a backing group that has yet to answer).
        var appears = -Double.infinity
        /// A wider space before it: another group starts here.
        var parted = false
    }

    let words: [Word]
    let time: Double
    let font: Font
    let size: CGFloat
    let width: CGFloat
    /// False for a line timed only as a whole: it is lit from its start.
    var sweeps = true
    var strength = 1.0
    /// Letters of a held word move with the voice.
    var alive = false
    var leading = false
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricReduceMotion) private var reduceMotion

    /// How strongly a word still to come is there.
    static let waiting = 0.44

    /// How far a word is sung, 0...1.
    static func sung(_ word: Word, at time: Double) -> Double {
        min(1, max(0, (time - word.start) / max(0.09, word.end - word.start)))
    }
    /// Up as it is sung, and back down after.
    static func lift(_ word: Word, at time: Double) -> Double {
        Easing.smoothstep((time - word.start + 0.05) / 0.16) * (1 - Easing.smoothstep((time - word.end) / 0.45))
    }

    var body: some View {
        CaptionRows(spacing: size * 0.32, parting: size * 0.95, rowSpacing: size * 0.10, leading: leading) {
            ForEach(words) { word in
                self.word(word).layoutValue(key: CaptionRows.Parted.self, value: word.parted)
            }
        }
        .frame(maxWidth: width, alignment: leading ? .leading : .center)
        .lyricShadow(0.35, radius: size * 0.16, y: size * 0.04)
    }

    @ViewBuilder private func word(_ word: Word) -> some View {
        let sung = sweeps ? Self.sung(word, at: time) : 1, colour = ink.base.sweeps ? ink.base.sung : ink.base.rest
        let there = word.appears.isFinite ? Easing.smoothstep((time - word.appears) / 0.32) : 1
        let up = sweeps && !reduceMotion ? Self.lift(word, at: time) : 0
        let voice = alive && word.end - word.start > 0.45
            ? LetterVoice.make(.press, text: word.text, start: word.start, end: word.end, at: time, size: size, seed: UInt64(word.id + 7), still: reduceMotion) : nil
        ZStack {
            if sung < 1 { text(word).foregroundStyle(colour.opacity(Self.waiting)) }
            if sung >= 1 { text(word).foregroundStyle(colour) } else if sung > 0 {
                text(word).foregroundStyle(colour).mask(LyricSweepMask(progress: sung, rightToLeft: LyricScript.isRightToLeft(word.text), feather: 0.3))
            }
        }
        .environment(\.lyricVoice, voice)
        .offset(y: -size * 0.055 * up + (reduceMotion ? 0 : size * 0.30 * (1 - there)))
        .opacity(there * strength)
    }

    private func text(_ word: Word) -> some View {
        Text(word.text).font(font).livelyLetters(particles: false).lineLimit(1).fixedSize()
    }
}

/// Words in rows, each row in the middle (or from the left), scaled down
/// only when one word alone is too wide.
struct CaptionRows: Layout {
    var spacing: CGFloat
    /// The space before a word that starts another group.
    var parting: CGFloat
    var rowSpacing: CGFloat
    var leading = false

    struct Parted: LayoutValueKey { static let defaultValue = false }

    /// The words of each row and how far across it each one starts.
    static func rows(_ widths: [CGFloat], parted: [Bool], within: CGFloat, spacing: CGFloat, parting: CGFloat) -> [(items: [(index: Int, x: CGFloat)], width: CGFloat)] {
        var rows: [(items: [(index: Int, x: CGFloat)], width: CGFloat)] = []
        for (index, width) in widths.enumerated() {
            let gap = parted[index] ? parting : spacing
            if let last = rows.last, last.width + gap + width <= within + 0.5 {
                rows[rows.count - 1].items.append((index, last.width + gap))
                rows[rows.count - 1].width = last.width + gap + width
            } else {
                rows.append(([(index, 0)], width))
            }
        }
        return rows
    }

    private func arrange(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (rows: [(items: [(index: Int, x: CGFloat)], width: CGFloat)], sizes: [CGSize], heights: [CGFloat]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let within = proposal.width.map { $0.isFinite && $0 > 0 ? $0 : .greatestFiniteMagnitude } ?? .greatestFiniteMagnitude
        let rows = Self.rows(sizes.map(\.width), parted: subviews.map { $0[Parted.self] }, within: within, spacing: spacing, parting: parting)
        return (rows, sizes, rows.map { row in row.items.map { sizes[$0.index].height }.max() ?? 0 })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (rows, _, heights) = arrange(proposal, subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: heights.reduce(0, +) + rowSpacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (rows, sizes, heights) = arrange(ProposedViewSize(width: max(bounds.width, proposal.width ?? 0), height: nil), subviews)
        var y = bounds.minY
        for (row, height) in zip(rows, heights) {
            let left = leading ? bounds.minX : bounds.midX - row.width / 2
            for (index, x) in row.items {
                subviews[index].place(at: CGPoint(x: left + x, y: y + height / 2), anchor: .leading, proposal: ProposedViewSize(sizes[index]))
            }
            y += height + rowSpacing
        }
    }
}

// MARK: - The romanisation of a line

enum ReadingLine {
    /// Its size against the type size of the stage.
    static let share: CGFloat = 0.42

    /// The reading of `line` as words of its own, each timed by the lyric it
    /// reads; none where there is nothing to read (a line in Latin script).
    /// `glue` says which words the line writes together. Words in
    /// `leaving` (backing vocals set apart) are left out.
    static func words(_ readings: [LyricsFetcher.Word]?, for line: LyricsFetcher.Line, glue: [Bool], leaving: Set<TimedWordKey> = []) -> [SungCaption.Word] {
        guard let readings, !readings.isEmpty else { return [] }
        func clean(_ text: String) -> String { text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "()（）"))) }
        guard readings.count == line.words.count else {
            // One reading for the whole line: spread over it by length.
            let whole = readings.map(\.text).joined(separator: " ")
            guard LyricReadingPairs.isDistinct(whole, from: line.text) else { return [] }
            let start = line.words.first?.start ?? line.start, end = line.words.last?.end ?? line.end
            return LyricsFetcher.distributeWords(in: clean(whole), from: start, to: max(end, start + 0.1)).enumerated()
                .map { SungCaption.Word(id: $0.offset, text: $0.element.text, start: $0.element.start, end: $0.element.end) }
        }
        guard zip(readings, line.words).contains(where: { LyricReadingPairs.isDistinct($0.text, from: $1.text) }) else { return [] }
        var result: [SungCaption.Word] = []
        var phrase: (start: Double, end: Double)?, before: LyricsFetcher.Word?
        for (index, token) in line.words.enumerated() where !leaving.contains(token.presentationID) {
            defer { before = token }
            let reading = readings[index], piece = clean(reading.text)
            // A phrase written across several words gives them all its time.
            let goesOn = phrase.map { $0.start == reading.start && $0.end == reading.end } ?? false
            phrase = (reading.start, reading.end)
            guard !piece.isEmpty else {
                if goesOn, !result.isEmpty { result[result.count - 1].end = max(result[result.count - 1].end, token.end) }
                continue
            }
            let unspaced = LyricRuns.writtenWithoutSpaces(token.text) || before.map { LyricRuns.writtenWithoutSpaces($0.text) } == true
            let joined = !result.isEmpty && (goesOn || (glue.indices.contains(index) && glue[index] && !unspaced))
            if joined {
                result[result.count - 1].text += piece
                result[result.count - 1].end = max(result[result.count - 1].end, token.end)
            } else {
                result.append(SungCaption.Word(id: result.count, text: piece, start: token.start, end: token.end))
            }
        }
        return result
    }
}
