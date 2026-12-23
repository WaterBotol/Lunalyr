import SwiftUI

// MARK: - Readings and translations, as a book prints them
//
// A reading is ruby: small type over its word, in the page's own face, taken
// in by the highlighter with the word. A translation has the line of the wall
// below its lyric: the prose there gives way to it, and the pen that swipes
// the lyric underlines it as it is sung.

/// Romanised readings of the lyrics, printed small over their words.
enum BookReading {
    /// A sung line's readings as Book sets its words: one per word (empty
    /// where there is none, or where a phrase's reading sits on its first
    /// word), or one for the whole line when it cannot be split by word.
    enum Line: Equatable {
        case words([String])
        case whole(String)
    }

    /// Its size against the type, and the least it is set at where the
    /// readings are longer than their words.
    static let size = 0.37
    static let least = 0.27
    /// How far over the type it is, and the top of the highlighter's band
    /// where it takes the readings in with the words (ems over the baseline).
    static let gap = 0.05
    static let bandTop = -1.2

    /// Its baseline over the lyric's, in ems.
    static func lift(_ metrics: BookMetrics) -> Double { min(-0.76, metrics.ink.top + 0.02) - gap }

    /// The readings by line of the song, from the romaniser's (one per word
    /// of `line.words`, or one spanning the line).
    static func lines(_ song: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]]) -> [Int: Line] {
        var out: [Int: Line] = [:]
        for (row, readings) in romanized where song.indices.contains(row) {
            let texts = readings.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard texts.contains(where: { !$0.isEmpty }) else { continue }
            let line = song[row]
            let book = BookPage.timedWords(line).map(\.text)
            let kept = line.words.indices.filter { !line.words[$0].text.trimmingCharacters(in: .whitespaces).isEmpty }
            if texts.count == line.words.count, kept.count == book.count {
                // A word that reads as itself (English in a Japanese line) gets none.
                let words = zip(kept, book).map { index, word in
                    texts[index].caseInsensitiveCompare(word.trimmingCharacters(in: .whitespaces)) == .orderedSame ? "" : texts[index]
                }
                if words.contains(where: { !$0.isEmpty }) { out[row] = .words(words) }
            } else {
                out[row] = .whole(texts.filter { !$0.isEmpty }.joined(separator: " "))
            }
        }
        return out
    }

    /// A reading on the page: where its baseline starts, in ems, its size
    /// against the type, and when its word is sung.
    struct Note: Equatable {
        var text: String
        var x: Double
        var baseline: Double
        var size: Double
        var start: Double
        var end: Double
        /// When the word before it on its line is sung, if there is one.
        var after: Double? = nil
        /// One reading for a whole line: when each word under it is sung,
        /// and how far along the line that word ends (0...1).
        var beats: [Beat] = []

        struct Beat: Equatable { var start: Double, end: Double, to: Double }

        /// Its strength once sung, and the share of it the faint preview
        /// shows, as the other layouts' next word (`vc_word_visibility`).
        static let inked = 0.94, ghost = 0.25

        /// 0...1: how far its faint preview has come up, over the last
        /// `lead` seconds before it is sung, once it is the next word.
        func preview(at time: Double, lead: Double?) -> Double {
            guard let lead, lead > 0 else { return 0 }
            let from = max(after ?? -.infinity, start - lead)
            return Easing.smoothstep((time - from) / max(0.05, (start - from) * 0.8))
        }

        /// 0...1: how far along it the voice is.
        func voice(at time: Double) -> Double {
            guard !beats.isEmpty else { return min(1, max(0, (time - start) / max(0.12, end - start))) }
            var from = 0.0
            for beat in beats {
                guard time < beat.end else { from = beat.to; continue }
                return from + (beat.to - from) * min(1, max(0, (time - beat.start) / max(0.05, beat.end - beat.start)))
            }
            return 1
        }
    }

    /// Where a line's readings go: each over the middle of its word. Where
    /// they would run into each other they share the room out evenly, and
    /// are set a little smaller when there is not enough of it.
    static func notes(_ reading: Line, row: Int, page: BookPage, width: (String) -> Double) -> [Note] {
        guard let place = page.place(row: row) else { return [] }
        let parts = place.lines.flatMap { number in
            page.lines[number].parts.compactMap { part in part.lyric?.row == row ? (page.lines[number], part) : nil }
        }
        guard let first = parts.first else { return [] }
        let lift = lift(page.metrics)
        switch reading {
        case .whole(let text):
            let whole = parts.reduce(0) { $0 + $1.1.width }
            var along = 0.0
            let beats = parts.compactMap { _, part -> Note.Beat? in
                along += part.width
                return part.lyric.map { .init(start: $0.start, end: $0.end, to: along / max(whole, 0.001)) }
            }
            return [Note(text: text, x: first.0.x + first.1.x, baseline: first.0.baseline + lift, size: size, start: place.start, end: place.end, beats: beats)]
        case .words(let texts):
            var notes: [Note] = []
            for number in place.lines {
                let line = page.lines[number]
                // (A word of glued syllables is read once, over its first.)
                let read = line.parts.compactMap { part -> (part: BookPage.Part, lyric: BookPage.Lyric, text: String)? in
                    guard let lyric = part.lyric, lyric.row == row, texts.indices.contains(lyric.index), !texts[lyric.index].isEmpty else { return nil }
                    return (part, lyric, texts[lyric.index])
                }
                guard let from = read.first, let to = read.last else { continue }
                let space = 0.3
                let needed = read.reduce(-space) { $0 + width($1.text) + space } * size
                let room = to.part.maxX - from.part.x + 0.7
                let set = max(least, size * min(1, room / max(needed, 0.001)))
                let spots = spread(read.map { ($0.part.x + $0.part.width / 2, width($0.text) * set) }, gap: space * set)
                for (item, x) in zip(read, spots) {
                    notes.append(Note(text: item.text, x: line.x + x, baseline: line.baseline + lift, size: set,
                                      start: item.lyric.start, end: item.lyric.end,
                                      after: page.sung(before: item.lyric, in: place)))
                }
            }
            return notes
        }
    }

    /// Where boxes of these middles and widths start so that none overlaps
    /// the next, each as near its middle as can be: a run that is too tight
    /// is centred over its words as one.
    static func spread(_ boxes: [(middle: Double, width: Double)], gap: Double) -> [Double] {
        var runs: [(sum: Double, count: Int)] = []
        var offsets: [Double] = []
        var offset = 0.0
        for box in boxes {
            offsets.append(offset)
            runs.append((box.middle - box.width / 2 - offset, 1))
            offset += box.width + gap
            while runs.count > 1, runs[runs.count - 2].sum / Double(runs[runs.count - 2].count) > runs[runs.count - 1].sum / Double(runs[runs.count - 1].count) {
                let last = runs.removeLast()
                runs[runs.count - 1].sum += last.sum
                runs[runs.count - 1].count += last.count
            }
        }
        let starts = runs.flatMap { Array(repeating: $0.sum / Double($0.count), count: $0.count) }
        return zip(starts, offsets).map { $0 + $1 }
    }
}

/// Translations, each on the line below its lyric.
struct BookGloss: Equatable {
    var row: Int
    var text: String
    /// Where it starts, its baseline and its width (ems), and its size
    /// against the type.
    var x: Double
    var baseline: Double
    var width: Double
    var size: Double
    var start: Double
    var end: Double
    /// Whether it has a line of the wall to itself, the prose there giving
    /// way to it; else it sits in the gap under the lyric.
    var clears: Bool

    /// Its size, the least it is set at to fit, and the widest it goes.
    static let size = 0.74
    static let least = 0.44
    static let widest = 21.0
    /// The room kept clear either side of it.
    static let room = 0.22
    /// In the gap between two lines (the verse as a paragraph).
    static let small = 0.32

    /// How long the prose takes to give way, and the seconds before the
    /// camera leaves for the line that it starts.
    static let clearing = 0.55

    /// The translations, set under their lyrics.
    static func set(_ translations: [Int: String], page: BookPage, width: (String) -> Double) -> [BookGloss] {
        translations.keys.sorted().compactMap { row in
            let text = translations[row]!.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let place = page.place(row: row), let number = place.lines.last else { return nil }
            let line = page.lines[number], wide = width(text)
            let sung = line.parts.filter { $0.lyric?.row == row }
            guard let first = sung.first else { return nil }
            guard page.wall != nil else {
                return BookGloss(row: row, text: text, x: line.x + first.x, baseline: line.baseline + 0.52, width: wide * small, size: small,
                                 start: place.start, end: place.leadEnd, clears: false)
            }
            // Over the whole lyric's middle (its frame, where it runs over a block).
            let size = max(least, min(Self.size, widest / max(wide, 0.001)))
            var gloss = BookGloss(row: row, text: text, x: Double(place.frame.midX) - wide * size / 2, baseline: line.baseline + page.metrics.leading,
                                  width: wide * size, size: size, start: place.start, end: place.leadEnd, clears: true)
            // Where the words it takes the place of leave the least room
            // over, near the lyric's middle, and in the middle of that room.
            let words = page.wall.map { wall in
                wall.cells(in: CGRect(x: gloss.x - 8, y: gloss.baseline - 0.1, width: gloss.width + 16, height: 0.05))
                    .map(wall.line).filter { abs($0.baseline - gloss.baseline) < 0.01 }
                    .flatMap { line in line.parts.map { (from: line.x + $0.x, to: line.x + $0.maxX) } }.sorted { $0.from < $1.from }
            } ?? []
            let middle = gloss.x
            var least = Double.infinity
            for shift in stride(from: -3.0, through: 3.0, by: 0.1) {
                let x = middle + shift
                guard let left = words.last(where: { $0.to <= x - room }), let right = words.first(where: { $0.from >= x + gloss.width + room }) else { continue }
                let cost = right.from - left.to - gloss.width + abs(shift) * 0.5
                if cost < least { least = cost; gloss.x = (left.to + right.from - gloss.width) / 2 }
            }
            return gloss
        }
    }

    /// How far the prose under it has given way, and how far it has itself
    /// been set in after (0...1).
    func cleared(at time: Double) -> Double {
        Easing.smoothstep((time - (start - BookCamera.lead)) / Self.clearing)
    }
    func reveal(at time: Double) -> Double {
        min(1, max(0, (time - (start - BookCamera.lead + Self.clearing * 0.55)) / (BookInk.soak * 1.5)))
    }
    /// How far the pen has underlined it: with the lyric, start to end.
    func underlined(at time: Double) -> Double { BookHighlight.progress(time: time, start: start, end: max(end, start + 0.4)) }

    /// Which words of a prose line are in its way.
    func covers(_ part: BookPage.Part, of line: BookPage.Line) -> Bool {
        clears && abs(line.baseline - baseline) < 0.01 && line.x + part.maxX > x - Self.room && line.x + part.x < x + width + Self.room
    }
}

/// What a page's readings and translations measure, kept from frame to
/// frame.
@MainActor
final class BookGlossary {
    private let book = BookMeasure(metrics: .book)
    private var glossed: (key: Int, translations: [Int: String], value: [BookGloss])?
    private var read: [Int: (reading: BookReading.Line, key: Int, notes: [BookReading.Note])] = [:]

    static func key(_ page: BookPage) -> Int {
        var hash = Hasher()
        hash.combine(page.wall?.seed); hash.combine(page.places.count); hash.combine(page.lines.count)
        hash.combine(page.places.first?.start); hash.combine(page.metrics.face); hash.combine(page.metrics.column)
        return hash.finalize()
    }

    func glosses(_ translations: [Int: String], page: BookPage) -> [BookGloss] {
        guard !translations.isEmpty else { return [] }
        let key = Self.key(page)
        if let glossed, glossed.key == key, glossed.translations == translations { return glossed.value }
        let value = BookGloss.set(translations, page: page, width: { self.book.italic.width($0) })
        glossed = (key, translations, value)
        return value
    }

    private var song: (key: Int, readings: [Int: BookReading.Line], notes: [Int: [BookReading.Note]])?

    /// Every line's, kept while the song's readings are the same ones.
    func notes(_ readings: [Int: BookReading.Line], page: BookPage) -> [Int: [BookReading.Note]] {
        guard !readings.isEmpty else { return [:] }
        let key = Self.key(page)
        if let song, song.key == key, song.readings == readings { return song.notes }
        let notes = Dictionary(uniqueKeysWithValues: readings.map { ($0.key, self.notes($0.value, row: $0.key, page: page)) })
        song = (key, readings, notes)
        return notes
    }

    func notes(_ reading: BookReading.Line, row: Int, page: BookPage) -> [BookReading.Note] {
        let key = Self.key(page)
        if let known = read[row], known.key == key, known.reading == reading { return known.notes }
        let notes = BookReading.notes(reading, row: row, page: page, width: { self.book.width($0) })
        read[row] = (reading, key, notes)
        return notes
    }
}

/// A line of small type inked in a letter at a time.
struct BookSmallType: View {
    let text: String
    let reveal: Double
    let strength: Double
    let font: Font

    var body: some View {
        written.font(font).fixedSize()
    }

    private var written: Text {
        guard reveal < 1 else { return Text(text).foregroundColor(BookSheet.ink.opacity(strength)) }
        let count = text.count
        var run = Text("")
        for (index, letter) in text.enumerated() {
            run = run + Text(String(letter)).foregroundColor(BookSheet.ink.opacity(strength * BookInk.letter(index, of: count, progress: reveal)))
        }
        return run
    }
}

/// A reading at one moment. It comes onto the page as Book's own words do
/// (the owner, 23 Dec 2026): once its word is next, a faint print of it burns
/// in; and as it is sung a small fire runs along it with the voice, leaving
/// it fully inked behind.
struct BookReadingNote: View {
    let note: BookReading.Note
    let time: Double
    /// How long before its word the preview shows; nil with it off.
    let lead: Double?
    let level: Double
    let scale: CGFloat

    /// Its fire: finer than the lyric's, as the type is smaller, and hotter
    /// at the edge, to be seen at that size.
    static let burn = BookBurn(glow: 1, edge: 0.13, ragged: 0.5, apart: 0.8, uneven: 0.45)

    var body: some View {
        let voice = note.voice(at: time), preview = note.preview(at: time, lead: lead)
        if voice > 0 || preview > 0.004 {
            let writing = (voice > 0 && voice < 1) || (voice <= 0 && preview < 1)
            let size = scale * CGFloat(note.size)
            let type = Text(note.text).font(BookMetrics.book.swiftUIFont(size: size)).fixedSize()
            // (Set in one ink for all of it while it is written, and as it then stays.)
            let ink = BookSheet.ink.opacity(BookReading.Note.inked * (writing || voice >= 1 ? 1 : BookReading.Note.ghost) * level)
            if writing {
                type.foregroundStyle(ink)
                    .visualEffect { [preview, seed, burn = Self.burn] type, place in
                        type.colorEffect(ShaderLibrary.wlBookWrite(
                            .float(size), .float4(voice, preview, seed, BookMetrics.book.ascent),
                            .float2(place.size.width / max(1, size), BookReading.Note.ghost), burn.shape, burn.colour))
                    }
            } else {
                type.foregroundStyle(ink)
            }
        }
    }

    private var seed: Double { Double((note.text.utf8.reduce(7) { ($0 &* 31 &+ Int($1)) & 0xffff }) % 997) * 0.71 }
}
