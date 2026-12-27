import CoreText
import SwiftUI

// MARK: - Book
//
// The lyrics as lines in an endless wall of print. The screen is a sharp
// close-up of type in a book face, ordinary prose written for Lunalyr that
// runs on in every direction; each lyric line is set inside that prose, and
// as it is sung a highlighter swipes over its words in time with them. The
// camera is held by hand and, at each new line, whips several screens across
// the wall to where the next lyric sits. Sung lines stay highlighted.
//
// Everything here is a pure function of the song's lines (the page), and of
// the page and playback time (the camera and the strokes), so it is the
// same at any frame rate and after a seek. The page never reflows while a
// song plays.

/// The prose the lyrics are set into. Written for Lunalyr; not taken from
/// any book. Plain, quiet sentences, so the lyric is what stands out.
enum BookProse {
    /// Whole sentences that sit between lyrics.
    static let bridges: [String] = [
        "The kettle had gone quiet some time ago.",
        "Outside, a bus sighed at the corner and pulled away.",
        "Nobody had moved the chairs since the morning.",
        "The rain had thinned to almost nothing by then.",
        "We walked as far as the bridge and stopped there.",
        "There was a light on in the house across the road.",
        "I folded the map along its old creases.",
        "The station clock was four minutes fast, as it always was.",
        "Somewhere upstairs a window rattled in its frame.",
        "It was the kind of evening that forgets to end.",
        "The bakery on the corner had already pulled its shutters down.",
        "I counted the steps down to the water, then counted them again.",
        "The cat watched all of this from the top of the fridge.",
        "By the time the tea was cold, the street had emptied.",
        "A paper boat sat in the gutter, going nowhere.",
        "The last train was late, and nobody minded.",
        "We left the dishes for the morning.",
        "The radio found a station and lost it again.",
        "Snow had started on the hills, though not yet in town.",
        "The postcard was still on the shelf, face down.",
        "I opened the window to let the summer in.",
        "The ferry horn sounded twice across the harbour.",
        "Someone had left a book open on the bench.",
        "The streetlights came on one by one, as if unsure.",
        "I didn't answer straight away.",
        "For a while neither of us said anything.",
        "The corner café was warm and smelled of oranges.",
        "We sat on the steps until the stone went cold.",
        "Everything in the room was exactly where it had been.",
        "The garden gate swung open in the wind and closed again.",
        "Later, much later, I wrote it down.",
        "The car smelled of old maps and peppermints.",
        "Far off, a dog barked at nothing in particular.",
        "I kept the receipt, though I couldn't say why.",
        "The tide had gone out and left the boats leaning.",
        "The lamp on the desk hummed faintly.",
        "We took the long way round, past the allotments.",
        "There was still sand in the pockets of my coat.",
    ]

    /// Openings that run into a lyric, so a lyric that starts in lower case
    /// still reads as part of the sentence: a comma, a dash, or nothing,
    /// the way a novel runs speech or a remembered line into its sentence.
    static let leads: [String] = [
        "On the walk home it kept coming back,",
        "I remember thinking, at the time,",
        "We used to say it to each other,",
        "And then, as if it were nothing,",
        "It came to me on the stairs,",
        "Without looking up, I said,",
        "Half asleep, I heard myself say,",
        "The old song on the radio went,",
        "Somebody had written in the margin,",
        "I said it quietly, mostly to myself,",
        "Under the streetlight I said it again,",
        "The note on the fridge said only",
        "On the back of the envelope I had written",
        "The card on the table read",
        "In the end it was simple \u{2014}",
        "Every so often she would say",
        "He wrote, in pencil,",
        "All the way to the coast I kept hearing",
        "Before I could stop myself I said",
        "The message, when it came, said only",
    ]

    /// Ends a lyric's sentence unless the lyric ends one itself.
    static func closing(after lyric: String) -> String? {
        guard let last = lyric.trimmingCharacters(in: .whitespaces).last else { return nil }
        return ".,!?;:…\u{201D}\"')".contains(last) ? nil : "."
    }
}

/// A small seeded generator (SplitMix64), so a song's page is the same
/// every time it plays.
struct BookRandom {
    private var state: UInt64
    init(seed: Int) { state = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// The first number (0..<1) a seed gives.
    static func first(_ seed: Int) -> Double { var random = BookRandom(seed: seed); return random.unit() }
    mutating func int(_ bound: Int) -> Int { bound <= 1 ? 0 : Int(next() % UInt64(bound)) }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    /// A deck of 0..<count in a seeded order.
    mutating func deck(_ count: Int) -> [Int] {
        var deck = Array(0..<count)
        for i in stride(from: count - 1, to: 0, by: -1) { deck.swapAt(i, int(i + 1)) }
        return deck
    }
}

// MARK: - Measure

/// The page's type, measured in ems.
struct BookMetrics: Equatable {
    /// The book face. Iowan Old Style ships with macOS; New York if it is missing.
    var face = "IowanOldStyle-Roman"
    var italic = "IowanOldStyle-Italic"
    /// The measure, in ems: about 66 characters, as a novel sets it.
    var column = 33.0
    /// Baseline to baseline, in ems.
    var leading = 1.42
    /// A paragraph's first-line indent.
    var indent = 1.5
    /// Paper either side of the column.
    var margin = 7.0
    /// Paper above the text block and below it.
    var head = 6.0
    var foot = 8.0
    /// The language the book is written in (`BookLanguage`).
    var language = BookLanguage.english

    static let book = BookMetrics()

    /// The book in another language: its prose, and a face for its script.
    func written(in language: BookLanguage) -> BookMetrics {
        guard language != self.language else { return self }
        var metrics = self
        metrics.language = language
        metrics.face = language.face
        metrics.italic = language.italic
        // Han, kana and hangul are set with more air between the lines.
        if language.spaced == false || language == .korean { metrics.leading = max(metrics.leading, 1.62) }
        return metrics
    }

    /// The face's ascent, in ems: from the top of a text view to its baseline.
    var ascent: CGFloat {
        BookMetrics.ascentLock.lock(); defer { BookMetrics.ascentLock.unlock() }
        if let known = BookMetrics.ascents[face] { return known }
        let measured = CTFontGetAscent(font(size: 100)) / 100
        BookMetrics.ascents[face] = measured
        return measured
    }
    nonisolated(unsafe) private static var ascents: [String: CGFloat] = [:]
    private static let ascentLock = NSLock()

    /// Where the face's letters' ink reaches, in ems about the baseline (up
    /// negative): the tallest letters' tops and the descenders' feet,
    /// measured on letters of its own script. Han, kana and hangul stand
    /// taller than Latin capitals and barely go below the line.
    var ink: (top: Double, bottom: Double) {
        BookMetrics.ascentLock.lock(); defer { BookMetrics.ascentLock.unlock() }
        if let known = BookMetrics.inks[face] { return known }
        let sample = language == .korean ? "바다가보이는마을" : language.spaced ? "Hdlkfbgjpqy" : "夜明東国永歩我海"
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: sample, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font(size: 100)]))
        let bounds = CTLineGetImageBounds(line, nil)
        let measured = bounds.isEmpty || bounds.height < 30 ? (top: -0.76, bottom: 0.26)
            : (top: -Double(bounds.maxY) / 100, bottom: -Double(bounds.minY) / 100)
        BookMetrics.inks[face] = measured
        return measured
    }
    nonisolated(unsafe) private static var inks: [String: (top: Double, bottom: Double)] = [:]

    /// A highlighter's band over the face's letters, in ems about the
    /// baseline: a little over their tops, and down through a Latin
    /// descender's stem or a little under a Han character's foot, with room
    /// for the hand's wobble (`HighlighterStroke.path`).
    var band: (top: Double, bottom: Double) {
        let ink = self.ink
        return (ink.top - 0.06, max(ink.bottom - 0.03, min(ink.bottom + 0.07, 0.2)))
    }

    func font(size: CGFloat, italic: Bool = false) -> CTFont {
        let font = CTFontCreateWithName((italic ? self.italic : face) as CFString, size, nil)
        let name = CTFontCopyPostScriptName(font) as String
        if name == (italic ? self.italic : face) { return font }
        // Missing: the system serif.
        let base = NSFont.systemFont(ofSize: size)
        let serif = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        let styled = italic ? serif.withSymbolicTraits(.italic) : serif
        return (NSFont(descriptor: styled, size: size) ?? base) as CTFont
    }

    /// Text as the page sets it, at `size` points an em.
    /// (Asked for in every frame of a page: made once.)
    func swiftUIFont(size: CGFloat, italic: Bool = false) -> Font {
        let key = FontKey(face: italic ? self.italic : face, italic: italic, size: size)
        Self.fontLock.lock(); defer { Self.fontLock.unlock() }
        if let known = Self.fonts[key] { return known }
        if Self.fonts.count > 48 { Self.fonts.removeAll(keepingCapacity: true) }
        let made = Font(font(size: size, italic: italic))
        Self.fonts[key] = made
        return made
    }
    private struct FontKey: Hashable { let face: String, italic: Bool, size: CGFloat }
    private static let fontLock = NSLock()
    nonisolated(unsafe) private static var fonts: [FontKey: Font] = [:]
}

/// Measures strings in ems with the page's face, keeping what it has measured.
final class BookMeasure {
    private let font: CTFont
    private var widths: [String: Double] = [:]
    static let unit: CGFloat = 100
    private let metrics: BookMetrics
    private let isItalic: Bool

    init(metrics: BookMetrics = .book, italic: Bool = false) {
        font = metrics.font(size: Self.unit, italic: italic)
        self.metrics = metrics
        isItalic = italic
    }

    /// The same face's italic (backing vocals are set in it).
    lazy var italic: BookMeasure = isItalic ? self : BookMeasure(metrics: metrics, italic: true)

    /// A piece of a line as it is set: a backing vocal in italic.
    func width(_ text: String, lyric: BookPage.Lyric?) -> Double {
        lyric?.backing == true ? italic.width(text) : width(text)
    }

    func width(_ text: String) -> Double {
        if let known = widths[text] { return known }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil) / Double(Self.unit)
        widths[text] = width
        return width
    }

    lazy var space: Double = width(" ")
}

// MARK: - Page

/// One song set as a page of a book: prose with the lyrics inside it, typeset
/// in a justified column. Positions are in ems: x from the column's left
/// edge, y down from the top of the paper.
struct BookPage: Equatable {
    /// A lyric word (or a timed part of one) as the page holds it.
    struct Lyric: Equatable {
        /// The line of the song.
        var row: Int
        /// Its place in that line.
        var index: Int
        var start: Double
        var end: Double
        /// A backing vocal, bracketed in the line ("(oh oh)"): set in italic
        /// in a lighter ink, as a play sets its stage directions, and left
        /// out of the highlighter's swipe.
        var backing = false
    }

    /// A piece of text on one typeset line: a prose word, or a lyric word or
    /// a timed part of one.
    struct Part: Equatable {
        var text: String
        var x: Double
        var width: Double
        /// A space before it (false for the line's first part and for a
        /// syllable glued to the one before).
        var spaced: Bool
        var lyric: Lyric?
        var maxX: Double { x + width }
    }

    struct Line: Equatable {
        var parts: [Part]
        var baseline: Double
        /// Where its column's left edge is (a block of the wall's).
        var x: Double = 0
    }

    /// Where one sung line sits on the page.
    struct Place: Equatable {
        var row: Int
        /// The typeset lines it is on, in order.
        var lines: [Int]
        /// The ink it covers, in ems (`BookPage.inkTop`, `inkBottom`).
        var frame: CGRect
        var start: Double
        var end: Double
        /// When its lead words are over (its backing vocals may go on), and
        /// whether it is backing vocals alone.
        var leadEnd = 0.0
        var backing = false
    }

    var lines: [Line]
    /// When the word each timed part is of is sung (`voices(_:glue:)`).
    var voices: [Int: [ClosedRange<Double>]] = [:]
    func voice(_ lyric: Lyric) -> ClosedRange<Double> {
        voices[lyric.row].flatMap { $0.indices.contains(lyric.index) ? $0[lyric.index] : nil } ?? lyric.start...max(lyric.start, lyric.end)
    }
    func voice(row: Int, index: Int) -> ClosedRange<Double>? {
        voices[row].flatMap { $0.indices.contains(index) ? $0[index] : nil }
    }
    /// The action of the word a timed part is of, and when that whole word is
    /// sung: `actions` has it under the word's first part (`WordAccentPlan`),
    /// and all of the word acts. Moved alone, the first character of a
    /// Japanese word left the rest of it standing.
    func acting(_ lyric: Lyric, _ actions: [Int: [Int: WordAccent]]) -> (accent: WordAccent, voice: ClosedRange<Double>)? {
        guard !lyric.backing, let row = actions[lyric.row] else { return nil }
        let sung = voice(lyric)
        let found = row[lyric.index] ?? row.first { voice(row: lyric.row, index: $0.key) == sung }?.value
        return found.flatMap { $0.action?.playsInBook == true ? ($0, sung) : nil }
    }
    /// The song's title set as the chapter's, and its number.
    var title: String?
    var chapter: String?
    /// The title's baseline.
    var titleBaseline: Double = 0
    var metrics: BookMetrics
    /// The natural width of a space.
    var space: Double
    /// Sung lines, in the order they are sung.
    var places: [Place]
    /// The paper's whole height.
    var height: Double
    /// Set as an endless wall of text, not one column.
    var wall: BookWall?
    /// Ordinary prose set where each lyric will be, by typeset line: a
    /// lyric is never a blank in the page before it is sung; this prose
    /// fades into it word by word as it inks in (`BookPage.covers`).
    var covers: [Int: [Cover]] = [:]
    /// Where each line's lifted backing vocals are (`liftBacking`), by
    /// the song's line: kept in frame with the line they belong to.
    var lifts: [Int: CGRect] = [:]

    /// Prose standing in for one lyric's run on a line of type, justified
    /// to its width, in the line's own coordinates.
    struct Cover: Equatable {
        var row: Int
        var parts: [Part]
    }

    /// How fast the camera goes from line to line (`LyricTempo`).
    var tempo = 1.0
    /// Where the camera waits in the song's breaks, on prose alone.
    var rests: [Rest] = []
    /// How each sung line is marked, by line of the song.
    var marks: [Int: BookHighlight.Mark] = [:]
    /// The song's credits, set apart in the wall.
    var colophon: Colophon?
    /// The song's introduction once more, in its longest instrumental, and
    /// where the camera stops for it there (`Pause`).
    var interlude: Colophon?
    var pause: Pause?
    /// When the page's words start burning off as the song ends
    /// (`closing(at:)`), and where the song was given up for another.
    var closes: Double?
    var cut: Cut?

    /// The song's introduction, a title page (`BookTitlePage`): its cover, title, artist, album and credits.
    /// Where the camera waits before the singing starts, or, when the
    /// singing starts too soon to read it, after it ends; each part is inked
    /// in in its own time.
    struct Colophon: Equatable {
        struct Credit: Equatable {
            /// "Produced by", or nil when the credit has no role apart.
            var role: String?
            var names: String
            var start: Double
        }
        var credits: [Credit]
        /// Its middle on the wall (ems).
        var centre: Double
        var middle: Double
        /// When it starts to come in.
        var start: Double
        var title: Heading? = nil
        var artist: Heading? = nil
        var album: Heading? = nil
        /// The title's reading, under it.
        var reading: Heading? = nil
        /// The cover: when it comes in, and that there is one.
        var plate: Plate? = nil
        /// When the page's words start fading out for it, and (before the
        /// singing) when they start fading back for the first line.
        var hide = 0.0
        var back: Double? = nil
        /// Whether the song opens on it, rather than ending with it.
        var opens = false

        /// The page comes back this long into the song, however long it is
        /// before the singing (or once it has been read, with many credits),
        /// and the camera drifts on over the prose to the first line; at the
        /// end of a song it stays this long once it is all there.
        static let longest = 8.0
        static let lingers = 6.0
        /// How long it stays, all of it there, at the end of a song whose
        /// length is known: until the next one (which may come early, the
        /// player fading from one to the other).
        static let stays = 4.0
        /// A wait shorter than this for the first line isn't worth a drift.
        static let drift = 3.0
        /// Where the song opens on it, the page is bare from the start (the
        /// song before burnt its words off as it ended), and it starts to
        /// come in this long after.
        /// (Nothing of it shows for the first half second of that.)
        static let opening = 0.1

        /// The page's words burn off, and on again, as a word of a lyric
        /// comes in (`BookFading`), each place starting up to `spread`
        /// seconds after the first; all gone in `pageGone`.
        static let spread = 1.0
        static var pageGone: Double { spread + BookInk.soak }
        /// How long each part of the introduction takes to burn in, and
        /// all of it to burn off as the page comes back: it starts `after`
        /// the page's words do, which show little at first, so that one
        /// turns into the other with no bare page between (the owner, 23 Dec
        /// 2026: "so it feels less like two events").
        static let enters = 1.8, leaving = 1.4, after = 0.15
        /// Within how long every place in a part catches, of that.
        static let catching = 0.4
        /// The border catches this long before the first part.
        static let borderFirst = 0.2
        /// A credit's name, this long after what they did.
        static let nameAfter = 0.2

        /// Whether the page's words are fading or gone at `time`.
        func veiled(at time: Double) -> Bool { time > hide && (back.map { time < $0 + Self.pageGone } ?? true) }

        /// When the last part of it starts to come in.
        var last: Double {
            ([start] + [title?.start, artist?.start, album?.start, reading?.start, plate?.start].compactMap { $0 }
                + credits.map(\.start)).max() ?? start
        }

        /// The same, all of it `seconds` later.
        func later(by seconds: Double) -> Colophon {
            var moved = self
            moved.start += seconds
            moved.hide += seconds
            moved.title?.start += seconds
            moved.artist?.start += seconds
            moved.album?.start += seconds
            moved.reading?.start += seconds
            moved.plate?.start += seconds
            for index in credits.indices { moved.credits[index].start += seconds }
            return moved
        }

        struct Heading: Equatable {
            var text: String
            var start: Double
        }
        struct Plate: Equatable { var start: Double }

        /// The same for an instrumental in the song: on the bare page while
        /// the camera has stopped there, its parts coming close together.
        /// Nil where there is no time to read it.
        func during(_ pause: Pause) -> Colophon? {
            let from = pause.hide + Self.pageGone
            var again = later(by: from - start)
            if let first = again.credits.first?.start {
                let last = pause.back - Pause.read - Self.enters
                let apart = min(0.3, (last - first) / Double(max(1, credits.count - 1)))
                guard last >= first, apart >= 0.15 || credits.count == 1 else { return nil }
                for index in again.credits.indices { again.credits[index].start = first + apart * Double(index) }
            }
            guard again.last + Self.enters + Pause.read <= pause.back + 1e-6 else { return nil }
            again.hide = pause.hide
            again.back = pause.back
            again.centre = Double(pause.centre.x)
            again.middle = Double(pause.centre.y)
            again.opens = false
            return again
        }

        /// How close the camera is on it, and about how high it is (ems):
        /// all of it is in focus.
        static let zoom = 0.72
        static let height = 20.0
        /// How far over the first line (or under the last) its middle is.
        static let apart = 7.0

        /// Seconds before the first line's move the song must open with
        /// for the introduction to be read there (else it comes at the end).
        /// (The introduction coming in on the bare page and being read,
        /// going again, and the page coming back.)
        static func reading(credits: Int, headed: Bool) -> Double {
            opening + enters + 0.8 + pageGone + (headed ? 1.05 : 0.3) + 0.3 * Double(credits)
        }

        /// "Produced by: Someone" as its role and names; a credit without a
        /// colon is all names.
        static func split(_ credit: String) -> (role: String?, names: String) {
            guard let colon = credit.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
                return (nil, credit.trimmingCharacters(in: .whitespaces))
            }
            let role = credit[..<colon].trimmingCharacters(in: .whitespaces)
            let names = credit[credit.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if role.isEmpty || names.isEmpty { return (nil, credit.trimmingCharacters(in: .whitespaces)) }
            return (role, names)
        }
    }

    /// The camera's stop in the longest instrumental of a song, for its
    /// introduction (the owner, 24 Dec 2026: "the introduction can be fitted
    /// into a long instrumental bit too!"): it drifts off the last line,
    /// comes to rest as the page's words burn off, and drifts on to the next
    /// line once they are back. Settled before the page is set, as the next
    /// line is set where the camera then comes to.
    struct Pause: Equatable {
        /// The line sung next.
        var row: Int
        /// When the words start burning off, and back.
        var hide: Double
        var back: Double
        /// Where the camera stops.
        var centre = CGPoint.zero
        /// The drift off the last line, up to there.
        var drift: BookCamera.Roam? = nil

        /// The last line is left this long.
        static let after = 1.0
        /// All of it is there to be read at least this long, and it is up no
        /// longer than `longest`, however long the instrumental.
        static let read = 2.2, shortest = 6.0, longest = 9.0
        /// The page is whole again at least this long before the camera sets
        /// off for the next line.
        static let clear = 3.0
        /// Not in the first moments of a song, which may have opened on it.
        static let into = 40.0

        /// How long an instrumental must be.
        static var needs: Double { after + Colophon.pageGone + shortest + Colophon.pageGone + clear + BookCamera.lead }

        static func longest(_ song: [LyricsFetcher.Line]) -> Pause? {
            var sung = -Double.infinity
            var best: (length: Double, pause: Pause)?
            for row in song.indices where BookPage.sung(song[row]) {
                let words = BookPage.timedWords(song[row]), start = min(words.first?.start ?? song[row].start, song[row].start)
                let length = start - sung
                if sung >= into, length >= needs, length > best?.length ?? 0 {
                    let hide = sung + after, up = min(longest, length - needs + shortest)
                    best = (length, Pause(row: row, hide: hide, back: hide + Colophon.pageGone + up))
                }
                sung = max(sung, words.last?.end ?? song[row].end)
            }
            return best?.pause
        }
    }

    /// A place on the wall away from every lyric, where the camera goes in
    /// a break between lines (and before the first, and after the last).
    struct Rest: Equatable {
        /// When the camera sets off for it.
        var set: Double
        var centre: CGPoint
        /// How the camera drifts on over the prose through the break,
        /// finding nothing; nil where it comes to rest on the credits.
        var roam: BookCamera.Roam? = nil
        /// How close the camera is there, when it isn't at its usual (the
        /// introduction).
        var zoom: Double? = nil
        /// How long after a line it sets off (seconds).
        static let after = 0.3
    }

    var width: Double { metrics.column + 2 * metrics.margin }
    func place(row: Int) -> Place? { places.first { $0.row == row } }

    /// The ink of a line of type around its baseline: from the cap height to
    /// the descenders.
    static let inkTop = 0.78
    static let inkBottom = 0.26

    /// The timed words a sung line is made of: its own words when it is
    /// word-timed; otherwise its text split at spaces, the line's time shared
    /// out by characters.
    static func timedWords(_ line: LyricsFetcher.Line) -> [LyricsFetcher.Word] {
        let words = line.words.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        if line.wordTimed, !words.isEmpty { return words }
        let pieces = line.text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !pieces.isEmpty else { return [] }
        // A line timed only at its start ends where the next begins: sweep it
        // at a speaking pace instead of over the whole gap.
        let chars = pieces.reduce(0) { $0 + $1.count }
        var end = line.end
        if line.endFromNextLine == true { end = min(end, line.start + 0.6 + Double(chars) * 0.075) }
        end = max(end, line.start + 0.2)
        let share = (end - line.start) / Double(max(chars, 1))
        var at = line.start
        return pieces.map { piece in
            let word = LyricsFetcher.Word(text: piece, start: at, end: at + share * Double(piece.count))
            at = word.end
            return word
        }
    }

    /// When the whole word each timed part belongs to is sung, by line of the
    /// song: they move as one (`BookVoice`). Japanese and Chinese are often
    /// timed character by character, and an English word by its syllables; a
    /// character going up while its neighbours came down was a twitch.
    static func voices(_ song: [LyricsFetcher.Line], glue: [Int: [Bool]]) -> [Int: [ClosedRange<Double>]] {
        var out: [Int: [ClosedRange<Double>]] = [:]
        for row in song.indices where sung(song[row]) {
            let words = timedWords(song[row])
            let glued = glue[row].flatMap { $0.count == words.count ? $0 : nil } ?? LyricRuns.glue(line: song[row], words: words)
            out[row] = LyricRuns.ranges(LyricRuns.splittingWords(words, glue: glued, into: .words), count: words.count).flatMap { range in
                let from = words[range].map(\.start).min() ?? 0, to = words[range].map(\.end).max() ?? 0
                return range.map { _ in from...max(from, to) }
            }
        }
        return out
    }

    /// Whether a line of the song is set on the page.
    static func sung(_ line: LyricsFetcher.Line) -> Bool {
        !line.isInstrumental && line.credit != true && !timedWords(line).isEmpty
    }

    /// The page for a song. `glue[row]`: per word of that line, whether it
    /// continues the word before without a space (syllables). `prose` false
    /// sets only the lyrics, a verse to a paragraph.
    static func compose(_ song: [LyricsFetcher.Line], glue: [Int: [Bool]] = [:], seed: Int, title: String? = nil,
                        artist: String? = nil, prose: Bool = true, metrics: BookMetrics = .book, language: BookLanguage? = nil,
                        measure: BookMeasure? = nil, credits: [String] = [], titlePage: TitlePage = TitlePage()) -> BookPage {
        // Written in the song's own language.
        let language = language ?? BookLanguage.of(song)
        let metrics = metrics.written(in: language)
        let measure = measure ?? BookWallCache.shared.measure(metrics)
        if prose {
            var page = wall(song, glue: glue, seed: seed, metrics: metrics, measure: measure, title: title, artist: artist, credits: credits,
                            titlePage: titlePage)
            page.voices = voices(song, glue: glue)
            return page
        }
        var random = BookRandom(seed: seed)
        let proseBridges = language.bridges, proseLeads = language.leads
        let bridges = random.deck(proseBridges.count)
        let leads = random.deck(proseLeads.count)
        var bridgeAt = 0, leadAt = 0
        func bridge(_ offset: Int = 0) -> String { proseBridges[bridges[(bridgeAt + offset) % bridges.count]] }
        func lead(_ offset: Int = 0) -> String { proseLeads[leads[(leadAt + offset) % leads.count]] }

        var top = metrics.head
        var chapter: String?
        var titleBaseline = 0.0
        let heading = title.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        if heading != nil {
            chapter = roman(1 + random.int(12))
            titleBaseline = top + 2.2
            top = titleBaseline + 3.4
        }
        var setter = BookTypesetter(measure: measure, column: metrics.column, leading: metrics.leading,
                                    top: top + 1.0, language: language)

        // Verses: a paragraph each. A new one after a break in the singing,
        // and at most seven lyrics to a paragraph.
        var paragraphs: [[Int]] = []
        var lastEnd = -Double.infinity
        for row in song.indices {
            let line = song[row]
            guard sung(line) else {
                if line.isInstrumental, paragraphs.last?.isEmpty == false { paragraphs.append([]) }
                continue
            }
            if paragraphs.isEmpty || line.start - lastEnd > 4.5 || (prose && paragraphs[paragraphs.count - 1].count >= 7) {
                if paragraphs.last?.isEmpty != true { paragraphs.append([]) }
            }
            paragraphs[paragraphs.count - 1].append(row)
            lastEnd = max(lastEnd, line.end)
        }
        paragraphs.removeAll { $0.isEmpty }

        for (number, rows) in paragraphs.enumerated() {
            setter.beginParagraph(indent: number == 0 ? 0 : metrics.indent)
            if prose, number == 0 || random.unit() < 0.7 {
                setter.add(prose: bridge()); bridgeAt += 1
            }
            for row in rows {
                let words = timedWords(song[row])
                let rowGlue = glue[row].flatMap { $0.count == words.count ? $0 : nil }
                    ?? Array(repeating: false, count: words.count)
                let text = words.map(\.text).joined(separator: " ")
                let startsLower = language.needsLead(text)
                // The way into the lyric: a sentence of prose first or not,
                // and an opening that runs into it (always for a lyric in
                // lower case). Tried a few ways; the first that sets the
                // lyric on one line of type is kept.
                let wantsBridge = !setter.isEmptyParagraph && random.unit() < 0.5
                let wantsLead = startsLower || random.unit() < 0.5
                var best: (setter: BookTypesetter, lines: Int, bridges: Int, leads: Int)?
                for attempt in 0..<(prose ? 12 : 1) {
                    var trial = setter
                    var usedBridges = 0, usedLeads = 0
                    var led = false
                    if prose {
                        if attempt % 2 == 0 ? wantsBridge : !wantsBridge {
                            trial.add(prose: bridge(attempt / 4)); usedBridges = attempt / 4 + 1
                        }
                        if wantsLead || attempt >= 2 {
                            trial.add(prose: lead(attempt / 2)); usedLeads = attempt / 2 + 1
                            led = true
                        }
                    }
                    let spans = trial.add(lyric: words, glue: rowGlue, row: row)
                    if prose, let close = language.closing(after: text, led: led) { trial.attach(close) }
                    if best == nil || spans < best!.lines { best = (trial, spans, usedBridges, usedLeads) }
                    if spans <= 1 { break }
                }
                if let best {
                    setter = best.setter
                    bridgeAt += best.bridges
                    leadAt += best.leads
                }
            }
            if prose, random.unit() < 0.6 { setter.add(prose: bridge()); bridgeAt += 1 }
            setter.endParagraph()
        }

        let lines = setter.lines
        let places = Self.places(lines, song: song)
        let bottom = (lines.last?.baseline ?? top) + metrics.foot
        var page = BookPage(lines: lines, title: heading, chapter: chapter, titleBaseline: titleBaseline, metrics: metrics,
                            space: measure.space, places: places, height: bottom)
        page.marks = BookHighlight.marks(page, seed: seed, voices: BookHighlight.voices(of: song))
        page.voices = voices(song, glue: glue)
        return page
    }

    /// The song set into an endless wall of prose (`BookWall`): each sung
    /// line in a row of its own, partway along and on one line of type where
    /// it can be, read on down the wall: the next a few lines under the
    /// last, in view with it; after a break, where the camera's drift over
    /// the prose comes to an end (`BookCamera.Roam`).
    static func wall(_ song: [LyricsFetcher.Line], glue: [Int: [Bool]], seed: Int, metrics: BookMetrics,
                     measure: BookMeasure, title: String? = nil, artist: String? = nil, credits: [String] = [],
                     titlePage: TitlePage = TitlePage()) -> BookPage {
        var random = BookRandom(seed: seed)
        let language = metrics.language
        let proseLeads = language.leads
        let leads = random.deck(proseLeads.count)
        var leadAt = 0
        var wall = BookWall(seed: seed, metrics: metrics, pitch: metrics.column + (language.spaced ? measure.space : 0), rows: [:], kept: [])
        var at = BookWall.Cell(x: 0, y: 0)
        var last: Place?
        var lastSpan = (0.0, 0.0)
        var lines: [Line] = []
        var drifts: [Int: BookCamera.Roam] = [:]
        var pause = Pause.longest(song)
        // Which way across the camera goes next (1 right, -1 left), and for
        // how many lines more before it turns.
        var side = random.int(2) == 0 ? 1.0 : -1.0
        var steps = 1
        for row in song.indices where sung(song[row]) {
            let words = timedWords(song[row])
            let start = min(words.first?.start ?? song[row].start, song[row].start)
            // After a break the camera drifts on down the wall over the
            // prose; the line is set where the drift ends, as it lands.
            var drift: (roam: BookCamera.Roam, from: CGPoint, t: Double, to: CGPoint)?
            if let last, start - last.end >= restGap {
                let from = CGPoint(x: last.frame.midX, y: last.frame.midY)
                let t = start - BookCamera.lead + BookCamera.move * BookCamera.Roam.landing - (last.end + Rest.after)
                // The other way from the last move, or back towards the
                // middle of the wall from far out; it turns as it goes.
                side = abs(Double(from.x) - metrics.column / 2) > BookWall.stray ? (Double(from.x) > metrics.column / 2 ? -1 : 1) : -side
                let roam = BookCamera.Roam(down: true, tilt: 0, channel: (side > 0 ? 1 : 2) + 2 * random.int(4))
                let offset = roam.offset(t)
                drift = (roam, from, t, CGPoint(x: from.x + offset.x, y: from.y + offset.y))
                if let stop = pause, stop.row == row {
                    // It stops on the way for the introduction, and drifts on from there.
                    let landing = BookCamera.move * BookCamera.Roam.landing
                    let first = roam.offset(stop.hide + landing - (last.end + Rest.after)), centre = CGPoint(x: from.x + first.x, y: from.y + first.y)
                    let on = start - BookCamera.lead + landing - stop.back, second = roam.offset(on)
                    pause?.centre = centre
                    pause?.drift = roam
                    drift = (roam, centre, on, CGPoint(x: centre.x + second.x, y: centre.y + second.y))
                }
            }
            let rowGlue = glue[row].flatMap { $0.count == words.count ? $0 : nil }
                ?? Array(repeating: false, count: words.count)
            // Backing vocals sung within a line are lifted out of it, to the
            // line of the wall above (a line all in brackets stays whole).
            let backing = BookWall.backing(words)
            let lifts = backing.contains(true) && backing.contains(false)
            let text = words.indices.filter { !lifts || !backing[$0] }.map { words[$0].text }.joined(separator: " ")
            let startsLower = language.needsLead(text)
            let sung = BookWall.units(words, glue: rowGlue, row: row, language: language, keep: lifts ? { !backing[$0] } : nil)
            let chorus = lifts ? BookWall.units(words, glue: rowGlue, row: row, language: language, keep: { backing[$0] }, bare: true) : []
            // The lyric and its closing (a quotation closed, if a lead opened one).
            func units(led: Bool) -> [BookWall.Unit] {
                sung + (language.closing(after: text, led: led).map {
                    [BookWall.Unit(pieces: [.init(text: $0, lyric: nil)], spaced: false, hangs: true)]
                } ?? [])
            }
            // Tried a few places and ways in: the first that sets the lyric
            // on one line of type, just under the last (or where the drift
            // lands), is kept.
            // Rows it can go on, down the wall: never a lyric's or next to one.
            let free = { (y: Int) in ((lifts ? -2 : -1)...1).allSatisfy { wall.rows[y + $0] == nil } }
            // (A frame's middle sits this far above its baseline.)
            let lift = (inkTop - inkBottom) / 2
            let lands = drift.map { max(at.y + 3, Int(round((Double($0.to.y) + lift) / metrics.leading))) } ?? at.y + (lifts ? 3 : 2)
            let near: [Int] = last == nil ? [] : Array((lands...lands + 60).filter(free).prefix(drift == nil ? 3 : 1)).map { $0 - at.y }
            let follows = !near.isEmpty
            // How far across the last line's middle this one's goes, so the
            // camera moves on a slant: two to four lines one way, then the
            // other (turning at every line, it would all but stand still
            // across, as it leans towards the next line on each), and back from far out; less for a quick one.
            var across = 0.0
            if let last, drift == nil {
                let x = Double(last.frame.midX) - metrics.column / 2
                if steps <= 0 { side = -side; steps = 2 + random.int(3) }
                if abs(x) > BookWall.stray, x * side > 0 { side = -side; steps = 2 }
                steps -= 1
                // (Backing vocals alone stay under the line they are sung with.)
                across = backing.allSatisfy { $0 } ? side * 1.5 : side * (start - last.start < BookWall.follow ? 0.5 : 1) * (BookWall.slant.lowerBound
                    + random.unit() * (BookWall.slant.upperBound - BookWall.slant.lowerBound))
            }
            var best: (spec: BookWall.Row, cell: BookWall.Cell, lines: [(Int, Line)], score: Int, span: (Double, Double))?
            for attempt in 0..<24 {
                var cell = at
                if follows {
                    // The nearest rows free on down, in the chunk where the
                    // slant (or, after a break, the drift) comes to, or
                    // run on into it from the one before.
                    cell.y = at.y + near[(attempt / 4) % near.count]
                    let aim = drift.map { Double($0.to.x) } ?? last.map { Double($0.frame.midX) + across } ?? 0
                    cell.x = Int(floor(aim / wall.pitch)) + (attempt % 4 == 1 ? -1 : 0)
                }
                // A line that starts in lower case needs one; otherwise only now and then.
                let lead = startsLower || (attempt % 2 == 0 && random.int(3) == 0)
                    ? proseLeads[leads[(leadAt + attempt / 2) % leads.count]] : nil
                // Anchored a chunk before, so the lyric lands partway along.
                var spec = BookWall.Row(anchor: cell.x - (attempt % 4 == 3 ? 1 : 0), seed: Int(random.next() >> 2),
                                        skip: random.int(9), extra: attempt % 3 == 1, lead: lead, lyric: units(led: lead != nil))
                let (right, _) = BookWall.set(spec, metrics: metrics, measure: measure, right: 6, left: 0)
                let holding = right.enumerated().filter { $0.element.parts.contains { $0.lyric?.row == row } }
                var found = 0, wanted = 0
                for chunk in holding { for part in chunk.element.parts where part.lyric?.row == row { found += 1 } }
                for words in sung { for piece in words.pieces where piece.lyric != nil { wanted += 1 } }
                guard let firstChunk = holding.first?.offset, found == wanted else { continue }
                let placed = holding.map { (spec.anchor + $0.offset, $0.element) }
                // Under the last, the two together no wider than a close-up
                // shows; after a break, its middle near where the drift lands.
                let sungParts = placed[0].1.parts.filter { $0.lyric?.row == row }
                // The row is set across to put it where the slant, or the drift, has it.
                let left = wall.left(spec.anchor + firstChunk)
                let middle = left + ((sungParts.first?.x ?? 0) + (sungParts.last?.maxX ?? 0)) / 2
                // (Its opening words within reach of a camera on the last's middle.)
                let wide = (sungParts.last?.maxX ?? 0) - (sungParts.first?.x ?? 0)
                let set = last.map { last -> Double in
                    let from = Double(last.frame.midX), start = from + across - wide / 2
                    return max(from - BookWall.reachable, min(start, from + BookWall.reachable - min(wide, BookWall.opening + 2))) + wide / 2
                }
                spec.shift = (drift.map { Double($0.to.x) } ?? set ?? middle) - middle
                let span = (left + spec.shift + (sungParts.first?.x ?? 0), left + spec.shift + (sungParts.last?.maxX ?? 0))
                // (What the camera shows of it from the last: its opening words.)
                let together = max(min(span.1, span.0 + BookWall.opening), lastSpan.1) - min(span.0, lastSpan.0)
                let placedWell = drift != nil || together < max(BookWall.together, lastSpan.1 - lastSpan.0 + 7)
                // (Its full stop hanging out past the block would stand
                // against the next one's first word.)
                let hangs = placed.contains { ($0.1.parts.last?.maxX ?? 0) > metrics.column + 0.01 }
                let score = (holding.count - 1) * 20 + (placedWell ? 0 : 10) + (hangs ? 5 : 0)
                    + (!follows || drift != nil ? 0 : max(0, abs(cell.y - at.y) - 2) * 2)
                if best == nil || score < best!.score {
                    best = (spec, BookWall.Cell(x: spec.anchor + firstChunk, y: cell.y), placed, score, span)
                }
                if score == 0 { break }
            }
            guard let best else { continue }
            wall.rows[best.cell.y] = best.spec
            for (chunk, line) in best.lines {
                var line = line
                line.x = wall.left(chunk, row: best.cell.y)
                line.baseline = wall.baseline(best.cell.y)
                lines.append(line)
                wall.kept.insert(BookWall.Cell(x: chunk, y: best.cell.y))
            }
            if lifts {
                lines += liftBacking(chorus, row: row, over: best.lines, cell: best.cell, words: words, backing: backing,
                                     wall: &wall, metrics: metrics, measure: measure, random: &random)
            }
            at = best.cell
            lastSpan = best.span
            last = places(lines, song: song).first { $0.row == row }
            // The drift leans just enough to end over the line's middle.
            if var drift, let last {
                let along = BookCamera.Roam.pace * (drift.t - BookCamera.Roam.ease * (1 - exp(-drift.t / BookCamera.Roam.ease)))
                let reach = BookCamera.Roam.lean * tanh(along / BookCamera.Roam.lean)
                let sway = Double(drift.roam.offset(drift.t).x) - drift.roam.tilt * reach
                drift.roam.tilt = max(-1.5, min(1.5, (Double(last.frame.midX - drift.from.x) - sway) / max(reach, 0.001)))
                drifts[row] = drift.roam
            }
            leadAt += 1
        }
        let places = places(lines, song: song)
        var page = BookPage(lines: lines, title: nil, chapter: nil, metrics: metrics, space: measure.space,
                            places: places, height: 0, wall: wall, rests: rests(places, seed: seed, drifts: drifts, pause: pause))
        page.pause = pause.flatMap { $0.drift == nil ? nil : $0 }
        page.marks = BookHighlight.marks(page, seed: seed, voices: BookHighlight.voices(of: song))
        page.covers = covers(page.lines, language: language, measure: measure, seed: seed)
        for place in places {
            for (number, line) in lines.enumerated() where !place.lines.contains(number) {
                for part in line.parts where part.lyric?.row == place.row {
                    let rect = CGRect(x: line.x + part.x, y: line.baseline - inkTop, width: part.width, height: inkTop + inkBottom)
                    page.lifts[place.row] = page.lifts[place.row].map { $0.union(rect) } ?? rect
                }
            }
        }
        return page.introduced(credits, title: title, artist: artist, titlePage: titlePage)
    }

    /// The page with the song's introduction on it (`colophon`): apart from
    /// setting the page, which takes many times as long and need not be done
    /// over when a credit or the cover comes in after the lyrics.
    func introduced(_ credits: [String], title: String?, artist: String?, titlePage: TitlePage) -> BookPage {
        guard var wall else { return self }
        var page = self
        page.colophon = Self.colophon(credits, title: title, artist: artist, titlePage: titlePage, wall: &wall, rests: &page.rests,
                                      places: places)
        if let pause { page.interlude = page.colophon?.during(pause) }
        page.wall = wall
        return page
    }

    /// A line's backing vocals, set in the line of the wall just above it
    /// (`row`'s lead on `cell`), starting about over where they were sung
    /// in it: the prose there fades into them as they come.
    static func liftBacking(_ chorus: [BookWall.Unit], row: Int, over lead: [(Int, Line)], cell: BookWall.Cell,
                            words: [LyricsFetcher.Word], backing: [Bool], wall: inout BookWall, metrics: BookMetrics,
                            measure: BookMeasure, random: inout BookRandom) -> [Line] {
        guard !chorus.isEmpty else { return [] }
        // Over the lead word after the first backing word, or the lead's end.
        let first = backing.firstIndex(of: true) ?? 0
        var parts: [(from: Double, to: Double, index: Int)] = []
        for (chunk, line) in lead {
            let left: Double = wall.left(chunk, row: cell.y)
            for part in line.parts {
                guard let lyric = part.lyric, lyric.row == row else { continue }
                parts.append((from: left + part.x, to: left + part.maxX, index: lyric.index))
            }
        }
        var after: Double = wall.left(cell.x, row: cell.y)
        if let next = parts.first(where: { $0.index > first }) { after = next.from } else if let end = parts.last { after = end.to + measure.space }
        // Kept within the lead's width, so the camera on the lead has them too.
        var width: Double = 0
        for (place, unit) in chorus.enumerated() {
            for piece in unit.pieces { width += measure.width(piece.text, lyric: piece.lyric) }
            if place > 0, unit.spaced { width += measure.space }
        }
        // (Wider than its lead, over the lead's middle.)
        let from: Double = parts.first?.from ?? after, to: Double = parts.last?.to ?? after
        let target = width > to - from ? (from + to - width) / 2 : max(from, min(after, to - width))
        let y = cell.y - 1
        var best: (spec: BookWall.Row, lines: [(Int, Line)], score: Double)?
        for attempt in 0..<24 {
            let anchor = Int(floor(target / wall.pitch)) - (attempt % 3 == 2 ? 1 : 0)
            var spec = BookWall.Row(anchor: anchor, seed: Int(random.next() >> 2), skip: random.int(9),
                                    extra: attempt % 4 == 1, lead: nil, lyric: chorus)
            let (right, _) = BookWall.set(spec, metrics: metrics, measure: measure, right: 6, left: 0)
            let holding = right.enumerated().filter { $0.element.parts.contains { $0.lyric?.row == row } }
            guard let firstChunk = holding.first?.offset else { continue }
            let x = wall.left(spec.anchor + firstChunk) + (holding[0].element.parts.first { $0.lyric?.row == row }?.x ?? 0)
            spec.shift = target - x
            let score = Double(holding.count - 1)
            if best == nil || score < best!.score {
                best = (spec, holding.map { (spec.anchor + $0.offset, $0.element) }, score)
            }
        }
        guard let best else { return [] }
        wall.rows[y] = best.spec
        return best.lines.map { chunk, line in
            var line = line
            line.x = wall.left(chunk, row: y)
            line.baseline = wall.baseline(y)
            wall.kept.insert(BookWall.Cell(x: chunk, y: y))
            return line
        }
    }

    /// What the song's introduction shows besides its title, artist and
    /// credits: what the app's title card would (`OpeningTitle`).
    struct TitlePage: Equatable {
        /// The album, as the card names it (`OpeningTitle.albumLine`).
        var album: String? = nil
        /// The title's romanised reading.
        var reading: String? = nil
        /// Whether room is kept for the cover above the title. Known when
        /// the page is set, though the picture may come later.
        var plate = false
    }

    /// The song's introduction (`Colophon`): its title, artist and
    /// credits together, as a title page just over the first line, where
    /// the camera waits as the song opens; when the song opens too soon to
    /// read it there, just under the last line instead, where the camera
    /// comes to rest after the singing. The page's words fade out around
    /// it first, and (before the singing) back again after it.
    static func colophon(_ credits: [String], title: String? = nil, artist: String? = nil, titlePage: TitlePage = TitlePage(),
                         wall: inout BookWall, rests: inout [Rest], places: [Place]) -> Colophon? {
        let credits = credits.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let title = title.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        let artist = artist.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        let headed = title != nil || artist != nil
        // The album and the title's reading go only with a title or artist.
        let album = headed ? titlePage.album.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } : nil
        let reading = title == nil ? nil
            : titlePage.reading.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        let plated = headed && titlePage.plate
        guard headed || !credits.isEmpty, !rests.isEmpty, let first = places.first, let last = places.last else { return nil }
        let split = credits.map(Colophon.split)
        let opening = rests[0].set < 0
            && first.start - BookCamera.lead >= Colophon.reading(credits: split.count, headed: headed)
        let index = opening ? 0 : rests.count - 1
        let rest = rests[index], leading = wall.metrics.leading
        // By the first line, or the last: nothing of the page shows while it
        // is there, so it may be over anything.
        let near = opening ? first : last
        var centre = Double(near.frame.midX), middle = Double(near.frame.midY) + (opening ? -Colophon.apart : Colophon.apart)
        // Where the song opens on it the page is bare already; at its end
        // every word of the page burns off as the camera comes to rest
        // there. On the bare page the title comes in, then the artist and one
        // credit after another. Before the singing all are in and read in
        // time to fade again, and the page comes back for the first line;
        // at the end they come close together, as the track may stop soon
        // after, and stay.
        // (At the end, fading as the camera sets off for it.)
        let hide = opening ? -60 : rest.set + BookCamera.move * 0.2
        let due = first.start - BookCamera.lead - Colophon.pageGone
        let read = Colophon.reading(credits: split.count, headed: headed) - Colophon.pageGone
        let early = max(Colophon.longest, read)
        // (Long before the singing: the page comes back early, and the
        // camera drifts from here to the first line.)
        let drifts = opening && due - early >= Colophon.drift
        let arrive = opening ? Colophon.opening : hide + Colophon.pageGone
        var at = arrive
        // Where the drift has to set off from to come down on the first line.
        let way = BookCamera.Roam(down: true, tilt: 0, channel: 1 + Int(first.start * 7) % 8)
        if drifts {
            let run = way.offset(first.start - BookCamera.lead + BookCamera.move * BookCamera.Roam.landing - early)
            centre = Double(first.frame.midX - run.x)
            middle = Double(first.frame.midY - run.y)
        }
        let heading = { (text: String) -> Colophon.Heading in
            defer { at += 0.35 }
            return Colophon.Heading(text: text, start: at)
        }
        // The cover comes in with the title, its reading just after it, and
        // the album just after the artist: no later than the credits came
        // without them, so the song needs no longer an opening for them.
        let plate = plated ? Colophon.Plate(start: at) : nil
        let pencilled = reading.map { Colophon.Heading(text: $0, start: at + 0.2) }
        let titled = title.map(heading)
        let named = artist.map(heading)
        let albumAt = named.map { $0.start + 0.2 } ?? at
        let albumed = album.map { Colophon.Heading(text: $0, start: albumAt) }
        if headed, !split.isEmpty { at += 0.35 }
        let leaves = opening ? (drifts ? early : due) : nil
        let room = leaves.map { $0 - 0.8 - Colophon.enters - at } ?? 0
        let stagger = opening ? min(0.8, max(0.15, room / Double(max(1, split.count - 1)))) : 0.25
        let out = split.enumerated().map { k, credit in
            Colophon.Credit(role: credit.role, names: credit.names, start: at + (headed ? 0 : 0.2) + stagger * Double(k))
        }
        rests[index].centre = CGPoint(x: centre, y: middle)
        rests[index].zoom = Colophon.zoom
        // The camera comes to rest on it, to read it, and then drifts on.
        let after = rests[index].roam
        rests[index].roam = nil
        let back = leaves ?? (out.last?.start ?? at) + Colophon.enters + Colophon.lingers
        if drifts || !opening {
            rests.insert(Rest(set: back, centre: rests[index].centre, roam: drifts ? way : after ?? way), at: index + 1)
        }
        return Colophon(credits: out, centre: centre, middle: middle, start: arrive, title: titled, artist: named, album: albumed,
                        reading: pencilled, plate: plate, hide: hide, back: back, opens: opening)
    }

    /// A break long enough to leave the lyrics for: the app's own (between
    /// phrases, `LyricPhraseRuns.breakGap`), with time to get there, wait
    /// a moment, and come back for the next line.
    static let restGap = max(LyricPhraseRuns.breakGap, 3.2)

    /// Where the camera waits in each break: off in the prose, well clear
    /// of every lyric's line (a screen and more either way).
    static func rests(_ places: [Place], seed: Int, drifts: [Int: BookCamera.Roam] = [:], pause: Pause? = nil) -> [Rest] {
        guard let first = places.first else { return [] }
        var random = BookRandom(seed: seed &* 7 &+ 3)
        let clear = CGSize(width: 34, height: 22)
        func away(from point: CGPoint) -> CGPoint {
            var best = CGPoint(x: point.x, y: point.y + 60)
            var bestRoom = -Double.infinity
            for _ in 0..<24 {
                let angle = random.unit() * 2 * Double.pi, reach = 45 + random.unit() * 30
                let spot = CGPoint(x: point.x + cos(angle) * reach, y: point.y + sin(angle) * reach * 0.7)
                // How far the nearest lyric is outside the view around it.
                let room = places.map { place -> Double in
                    max(abs(Double(place.frame.midX - spot.x)) - Double(clear.width + place.frame.width / 2),
                        abs(Double(place.frame.midY - spot.y)) - Double(clear.height / 2))
                }.min() ?? 0
                if room > bestRoom { best = spot; bestRoom = room }
                if room > 4 { break }
            }
            return best
        }
        // The way through the break that keeps furthest from every lyric
        // (but the one just left, for its first seconds): up or down the
        // wall, leaning one way or the other.
        func roam(from origin: CGPoint, leaving: Place?, span: Double) -> BookCamera.Roam {
            var best = BookCamera.Roam(down: true, tilt: 0.2, channel: 1)
            var bestRoom = -Double.infinity
            for down in [true, false] { for tilt in [0.2, -0.2, 0.5, -0.5] { for channel in [1, 2] {
                let roam = BookCamera.Roam(down: down, tilt: tilt, channel: channel)
                var room = Double.infinity
                for t in stride(from: 0.5, through: max(0.5, min(span, 40)), by: 0.5) {
                    let offset = roam.offset(t)
                    let spot = CGPoint(x: origin.x + offset.x, y: origin.y + offset.y)
                    for place in places where !(place == leaving && t < 4) {
                        room = min(room, max(abs(Double(place.frame.midX - spot.x)) - 16 - Double(place.frame.width / 2),
                                             abs(Double(place.frame.midY - spot.y)) - 10))
                    }
                }
                if room > bestRoom { best = roam; bestRoom = room }
            } } }
            return best
        }
        func centre(_ place: Place) -> CGPoint { CGPoint(x: place.frame.midX, y: place.frame.midY) }
        var rests: [Rest] = []
        if first.start >= restGap {
            // Drifting down the wall from above, to end on the first line.
            let set = -BookCamera.move
            let roam = BookCamera.Roam(down: true, tilt: 0.15, channel: 1)
            let offset = roam.offset(first.start - BookCamera.lead + BookCamera.move * BookCamera.Roam.landing - set)
            var rest = Rest(set: set, centre: CGPoint(x: centre(first).x - offset.x, y: centre(first).y - offset.y))
            rest.roam = roam
            rests.append(rest)
        }
        for (a, b) in zip(places, places.dropFirst()) where b.start - a.end >= restGap {
            var rest = Rest(set: a.end + Rest.after, centre: away(from: centre(a)))
            rest.roam = drifts[b.row] ?? roam(from: centre(a), leaving: a, span: b.start - BookCamera.lead - rest.set)
            if let pause, pause.row == b.row, let first = pause.drift {
                let on = rest.roam
                rest.roam = first
                rests.append(rest)
                rests.append(Rest(set: pause.hide, centre: pause.centre, zoom: Colophon.zoom))
                rest = Rest(set: pause.back, centre: pause.centre, roam: on)
            }
            rests.append(rest)
        }
        if let last = places.last {
            var rest = Rest(set: last.end + 0.6, centre: away(from: centre(last)))
            rest.roam = roam(from: centre(last), leaving: last, span: 40)
            rests.append(rest)
        }
        return rests
    }

    /// Whether Book's camera drifts over the prose at `time` (a break in
    /// the singing, before it or after it), for the app to draw every
    /// frame: a slow pan stepped at a low frame rate.
    /// Ends as the page's places end: the last timed word's (a line timed
    /// only at its start is swept at a speaking pace, `timedWords`).
    static func roams(_ song: [LyricsFetcher.Line], at time: Double) -> Bool {
        // The sung lines either side of `time`, looked at alone.
        var before: LyricsFetcher.Line?, after: LyricsFetcher.Line?
        for line in song where !line.isInstrumental && line.credit != true
            && !(line.text.allSatisfy(\.isWhitespace) && line.words.allSatisfy { $0.text.allSatisfy(\.isWhitespace) }) {
            if line.start <= time { before = line } else { after = line; break }
        }
        guard let before else { return after.map { $0.start >= restGap && time < $0.start - BookCamera.lead } ?? false }
        let end = timedWords(before).last?.end ?? before.end
        guard time > end else { return false }
        guard let after else { return true }
        return after.start - end >= restGap && time < after.start
    }

    /// The stand-in prose for every lyric run on the page's lines.
    static func covers(_ lines: [Line], language: BookLanguage, measure: BookMeasure, seed: Int) -> [Int: [Cover]] {
        var covers: [Int: [Cover]] = [:]
        for (number, line) in lines.enumerated() {
            var index = 0
            while index < line.parts.count {
                guard let row = line.parts[index].lyric?.row else { index += 1; continue }
                var end = index
                while end + 1 < line.parts.count, line.parts[end + 1].lyric?.row == row { end += 1 }
                let from = line.parts[index].x, to = line.parts[end].maxX
                let parts = standIn(width: to - from, language: language, measure: measure,
                                    seed: seed &* 31 &+ row &* 7919 &+ number &* 104_729)
                covers[number, default: []].append(Cover(row: row, parts: parts.map { var part = $0; part.x += from; return part }))
                index = end + 1
            }
        }
        return covers
    }

    /// Prose words justified to `width` ems (x from 0): a run out of the
    /// book's own sentences ending where one of them ends (its stop left
    /// off: the line's own closing, or the prose after, follows it), the
    /// one of a dozen tries whose spaces come nearest a natural space;
    /// never wider than the room by more than a sliver, a lone word
    /// centred in it.
    static func standIn(width: Double, language: BookLanguage, measure: BookMeasure, seed: Int) -> [Part] {
        let bridges = language.bridges
        guard !bridges.isEmpty, width > 0.05 else { return [] }
        var random = BookRandom(seed: seed)
        let space = language.spaced ? measure.space : 0
        let stops: Set<Character> = [".", "!", "?", "。", "！", "？", "…"]
        let marks: Set<Character> = [".", ",", ";", ":", "!", "?", "。", "、", "，", "！", "？", "…", "；", "："]
        var best: (texts: [String], widths: [Double], natural: Double, score: Double)?
        // A dozen tries ending at a sentence's end; if none fits (a short
        // place), a dozen more ending at any word.
        for attempt in 0..<24 {
            if attempt == 12, best != nil { break }
            let all = language.units(bridges[random.int(bridges.count)] + " " + bridges[random.int(bridges.count)])
                .map { $0.pieces.map(\.text).joined() }
            let ends = attempt < 12 ? all.indices.filter { all[$0].last.map(stops.contains) ?? false } : Array(all.indices)
            guard let end = ends.isEmpty ? all.indices.last : ends[random.int(ends.count)] else { continue }
            // Back from the sentence's end while it fits.
            var texts: [String] = [], widths: [Double] = [], natural = 0.0
            for index in stride(from: end, through: 0, by: -1) {
                var text = all[index]
                if index == end { while let last = text.last, marks.contains(last), text.count > 1 { text.removeLast() } }
                let wide = measure.width(text)
                let added = natural + (texts.isEmpty ? 0 : space) + wide
                if !texts.isEmpty, added > width + 0.2 * max(space, 0.25) { break }
                texts.insert(text, at: 0); widths.insert(wide, at: 0); natural = added
            }
            guard natural <= width + 0.2 * max(space, 0.25) || attempt >= 12 && texts.count == 1 else { continue }
            // How far each gap is from a natural one; a lone word, how much room is left.
            let gaps = texts.count - 1
            let extra = width - natural
            let score = gaps == 0 ? extra * 2 : abs(extra) / Double(gaps) / max(space, 0.3)
            if best == nil || score < best!.score { best = (texts, widths, natural, score) }
        }
        guard let best else { return [] }
        let gaps = best.texts.count - 1
        let extra = width - best.natural
        var x = gaps == 0 ? max(0, extra / 2) : 0
        var parts: [Part] = []
        for (k, text) in best.texts.enumerated() {
            parts.append(Part(text: text, x: x, width: best.widths[k], spaced: k > 0 && language.spaced, lyric: nil))
            x += best.widths[k] + (gaps > 0 ? space + extra / Double(gaps) : 0)
        }
        return parts
    }

    /// Where each sung line landed.
    static func places(_ lines: [Line], song: [LyricsFetcher.Line]) -> [Place] {
        var found: [Int: (lines: [Int], minX: Double, maxX: Double, top: Double, bottom: Double, start: Double, end: Double, leadEnd: Double)] = [:]
        // A line with lead words is framed on them; its backing vocals
        // (lifted to the line above, `liftBacking`) count only for its time.
        let led = Set(lines.flatMap { $0.parts.compactMap { $0.lyric.flatMap { $0.backing ? nil : $0.row } } })
        for (number, line) in lines.enumerated() {
            for part in line.parts {
                guard let lyric = part.lyric else { continue }
                var entry = found[lyric.row] ?? ([], .infinity, -.infinity, .infinity, -.infinity, .infinity, -.infinity, -.infinity)
                defer { found[lyric.row] = entry }
                entry.start = min(entry.start, lyric.start)
                entry.end = max(entry.end, lyric.end)
                if !lyric.backing { entry.leadEnd = max(entry.leadEnd, lyric.end) }
                guard !(lyric.backing && led.contains(lyric.row)) else { continue }
                if entry.lines.last != number { entry.lines.append(number) }
                entry.minX = min(entry.minX, line.x + part.x)
                entry.maxX = max(entry.maxX, line.x + part.maxX)
                entry.top = min(entry.top, line.baseline - inkTop)
                entry.bottom = max(entry.bottom, line.baseline + inkBottom)
            }
        }
        return found.map { row, entry in
            Place(row: row, lines: entry.lines,
                  frame: CGRect(x: entry.minX, y: entry.top, width: entry.maxX - entry.minX, height: entry.bottom - entry.top),
                  start: song.indices.contains(row) ? min(entry.start, song[row].start) : entry.start, end: entry.end,
                  leadEnd: led.contains(row) ? entry.leadEnd : entry.end, backing: !led.contains(row))
        }
        .sorted { ($0.start, $0.row) < ($1.start, $1.row) }
    }

    static func roman(_ number: Int) -> String {
        let table: [(Int, String)] = [(10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var left = number, out = ""
        for (value, numeral) in table { while left >= value { out += numeral; left -= value } }
        return out
    }
}

/// Sets text into a justified column, line by line (greedy, no hyphens).
/// A value type, so a lyric can be tried a few ways before one is kept.
struct BookTypesetter {
    let measure: BookMeasure
    let column: Double
    let leading: Double
    private(set) var lines: [BookPage.Line] = []
    private var current: [BookPage.Part] = []
    private var cursor = 0.0
    private var baseline: Double
    /// Nothing set yet in this paragraph.
    private(set) var isEmptyParagraph = true

    /// Where words are not spaced, a justified line is spread between
    /// every character instead of at its spaces.
    let language: BookLanguage

    init(measure: BookMeasure, column: Double, leading: Double, top: Double, language: BookLanguage = .english) {
        self.measure = measure
        self.column = column
        self.leading = leading
        self.language = language
        baseline = top
    }

    mutating func beginParagraph(indent: Double) {
        if !current.isEmpty { endParagraph() }
        cursor = indent
        isEmptyParagraph = true
    }

    /// Ends the paragraph: its last line keeps its natural spacing.
    mutating func endParagraph() {
        if !current.isEmpty { breakLine(justify: false) }
        isEmptyParagraph = true
    }

    mutating func add(prose: String) {
        for unit in language.units(prose) { add(unit) }
    }

    /// Adds a lyric's words; returns how many lines of type it is set on.
    @discardableResult
    mutating func add(lyric words: [LyricsFetcher.Word], glue: [Bool], row: Int) -> Int {
        // Glued syllables make one unit, never broken at a line's end.
        var first: Int?
        for (index, unit) in BookWall.units(words, glue: glue, row: row, language: language).enumerated() {
            // The first word follows the lead with a space, or close up
            // to a quotation it opens.
            add(unit: unit.pieces.map { ($0.text, $0.lyric) }, spaced: index == 0 ? language.spaced : unit.spaced)
            if first == nil { first = lines.count }
        }
        return lines.count - (first ?? lines.count) + 1
    }

    /// Sets a unit of the wall (`BookWall.Unit`).
    mutating func add(_ unit: BookWall.Unit) {
        add(unit: unit.pieces.map { ($0.text, $0.lyric) }, spaced: unit.spaced, hangs: unit.hangs)
    }

    /// Ends the line being set, justified or not.
    mutating func finish(justify: Bool) {
        if !current.isEmpty { breakLine(justify: justify) }
    }

    /// Glues punctuation to the end of what was set last (a lyric's full stop).
    mutating func attach(_ text: String) {
        add(unit: [(text, nil)], spaced: false, hangs: true)
    }

    private mutating func add(unit: [(String, BookPage.Lyric?)], spaced: Bool, hangs: Bool = false) {
        let widths = unit.map { measure.width($0.0, lyric: $0.1) }
        let total = widths.reduce(0, +)
        let gap = current.isEmpty || !spaced ? 0 : measure.space
        if !current.isEmpty, !hangs, cursor + gap + total > column + 0.001 {
            // An opening quotation goes down with what it opens.
            var carried: BookPage.Part?
            if current.count > 1, let last = current.last, !last.spaced || !language.spaced,
               last.text.allSatisfy({ BookLanguage.opening.contains($0) }) {
                carried = current.removeLast()
            }
            breakLine(justify: true)
            if var carried {
                carried.x = 0
                carried.spaced = false
                current.append(carried)
                cursor = carried.width
            }
        }
        var spaceBefore = !current.isEmpty && spaced
        for (index, piece) in unit.enumerated() {
            // A unit wider than the column is broken between its parts.
            if index > 0, !current.isEmpty, cursor + widths[index] > column + 0.001 {
                breakLine(justify: true)
            }
            let x = cursor + (spaceBefore ? measure.space : 0)
            current.append(BookPage.Part(text: piece.0, x: x, width: widths[index], spaced: spaceBefore, lyric: piece.1))
            cursor = x + widths[index]
            spaceBefore = false
        }
        isEmptyParagraph = false
    }

    private mutating func breakLine(justify: Bool) {
        var parts = current
        // Unspaced scripts spread a line between every unit of it.
        let everywhere = !language.spaced
        let gaps = everywhere ? parts.count - 1 : parts.filter(\.spaced).count
        if justify, gaps > 0, let end = parts.last?.maxX {
            let extra = max(0, column - end) / Double(gaps)
            var shift = 0.0
            for index in parts.indices {
                if everywhere ? index > 0 : parts[index].spaced { shift += extra }
                parts[index].x += shift
            }
        }
        lines.append(BookPage.Line(parts: parts, baseline: baseline))
        baseline += leading
        current = []
        cursor = 0
    }
}

// MARK: - Highlighter

/// The highlighter's swipe over a sung line, as a pure function of time.
enum BookHighlight {
    /// How far a stroke runs past the first and last letters, in ems.
    static let overhang = 0.14
    /// A pause between words long enough that the pen lifts: the next
    /// stroke starts again a little back over the last, and the ink doubles
    /// where they overlap.
    static let lift = 0.45
    static let restart = 0.16

    /// How much of a word is swiped at `time`: as Sung sweep fills a word,
    /// at an even pace from its start to its end.
    static func progress(time: Double, start: Double, end: Double) -> Double {
        min(max((time - start) / max(end - start, 0.001), 0), 1)
    }

    /// One pass of the pen along one line of type.
    struct Stroke: Equatable {
        var row: Int
        var line: Int
        var baseline: Double
        /// Where it starts and where the pen is now, in ems.
        var from: Double
        var to: Double
        /// Whether the pen has reached its end.
        var finished: Bool
        /// Seeds its uneven edges, so they never change from frame to frame.
        var seed: Int
        var opacity: Double = 1
        /// Up to where its ink has dried (`pen`): past it, to the pen, the
        /// ink is fresh, deeper, and dries lighter. Nil for all of it dry.
        var dry: Double? = nil
    }

    /// How long fresh highlighter ink takes to dry, in seconds.
    static let drying = 0.8
    /// The hand: the pen eases from one word's pace into the next's rather
    /// than jumping, over this long either way.
    static let hand = 0.1

    /// The strokes as a hand draws them: `strokes`, the pen easing between
    /// words, and the ink laid down in the last `drying` still fresh.
    static func pen(_ page: BookPage, row: Int, at time: Double, mode: Mode = .line) -> [Stroke] {
        let now = strokes(page, row: row, at: time, mode: mode)
        guard !now.isEmpty else { return now }
        let weights: [(Double, Double)] = [(-1, 1), (-0.5, 2), (0, 3), (0.5, 2), (1, 1)]
        let samples = weights.map { (strokes(page, row: row, at: time + $0.0 * hand, mode: mode), $0.1) }
        let earlier = strokes(page, row: row, at: time - drying, mode: mode)
        return now.map { stroke in
            var stroke = stroke
            let mean = samples.reduce(0) { sum, sample in
                sum + sample.1 * (sample.0.first { $0.seed == stroke.seed }?.to ?? stroke.from)
            } / samples.reduce(0) { $0 + $1.1 }
            // (Never back past where it started.)
            stroke.to = max(stroke.from + 0.02, mean)
            let dried = earlier.first { $0.seed == stroke.seed }?.to ?? stroke.from
            stroke.dry = dried < stroke.to - 0.01 ? dried : nil
            return stroke
        }
    }

    /// How the strokes show.
    enum Mode: Equatable {
        /// Each line keeps its stroke, as a reader's highlighter would.
        case line
        /// Only the word being sung, fading as the next begins (the verse
        /// as a paragraph).
        case word
    }

    /// The strokes for `row` at `time`.
    static func strokes(_ page: BookPage, row: Int, at time: Double, mode: Mode = .line) -> [Stroke] {
        guard let place = page.place(row: row), time >= place.start else { return [] }
        var strokes: [Stroke] = []
        for number in place.lines {
            let line = page.lines[number]
            // The lead's words: backing vocals are not swiped, and the pen
            // lifts over them.
            let indices = line.parts.indices.filter { line.parts[$0].lyric?.row == row && line.parts[$0].lyric?.backing != true }
            let parts = indices.map { line.parts[$0] }
            guard !parts.isEmpty else { continue }
            if mode == .word {
                strokes += wordStrokes(parts, row: row, line: number, baseline: line.baseline, page: page, time: time)
                continue
            }
            var from = parts[0].x - overhang
            var head = from
            var segment = 0
            for (k, part) in parts.enumerated() {
                guard let lyric = part.lyric else { continue }
                let p = progress(time: time, start: lyric.start, end: lyric.end)
                if k > 0, let before = parts[k - 1].lyric, lyric.start - before.end > lift || indices[k] - indices[k - 1] > 1, p > 0 {
                    // The pen lifted: finish the stroke so far and start again,
                    // back over the end of the first however wide the space.
                    let end = parts[k - 1].maxX + overhang * 0.5
                    strokes.append(Stroke(row: row, line: number, baseline: line.baseline, from: from,
                                          to: end, finished: true, seed: seed(row, number, segment)))
                    segment += 1
                    let skipped = indices[k] - indices[k - 1] > 1
                    // Back over the end of the last stroke, unless it lifted
                    // over backing vocals, which stay clear.
                    from = part.x - restart - (part.spaced ? page.space * 0.5 : 0)
                    if !skipped { from = min(from, end - 0.12) }
                    head = from
                }
                guard p > 0 else { break }
                let segStart = k == 0 || head > parts[k - 1].maxX + 0.001 ? max(head, part.x - overhang)
                    : parts[k - 1].maxX
                let segEnd = part.maxX + (k == parts.count - 1 ? overhang : 0)
                head = segStart + p * (segEnd - segStart)
                if p < 1 { break }
            }
            if head > from + 0.001 {
                let done = parts.last.flatMap(\.lyric).map { time >= $0.end } ?? false
                strokes.append(Stroke(row: row, line: number, baseline: line.baseline, from: from, to: head,
                                      finished: done, seed: seed(row, number, segment)))
            }
        }
        return strokes
    }

    /// The verse as a paragraph: a stroke on the word being sung, which
    /// fades once the next word starts.
    private static func wordStrokes(_ parts: [BookPage.Part], row: Int, line: Int, baseline: Double,
                                    page: BookPage, time: Double) -> [Stroke] {
        var strokes: [Stroke] = []
        let all = page.lines.flatMap(\.parts).compactMap(\.lyric).sorted { ($0.start, $0.row, $0.index) < ($1.start, $1.row, $1.index) }
        for part in parts {
            guard let lyric = part.lyric, time >= lyric.start else { continue }
            let next = all.first { $0.start > lyric.start + 0.0001 }?.start ?? (lyric.end + 0.6)
            let release = max(lyric.end, next)
            let fade = 1 - Easing.smoothstep((time - release) / 0.15)
            guard fade > 0.001 else { continue }
            let p = progress(time: time, start: lyric.start, end: lyric.end)
            let from = part.x - overhang
            let to = from + p * (part.width + 2 * overhang)
            strokes.append(Stroke(row: row, line: line, baseline: baseline, from: from, to: to, finished: p >= 1,
                                  seed: seed(row, line, lyric.index), opacity: fade))
        }
        return strokes
    }

    static func seed(_ row: Int, _ line: Int, _ segment: Int) -> Int { row &* 7919 &+ line &* 131 &+ segment }

    /// Whether the app's highlighter takes a pastel from the cover (else
    /// yellow). The owner picks between them from the renders.
    /// The classic highlighter yellow, softened.
    static let yellow = OKLab(l: 0.94, chroma: 0.135, hue: 1.78)

    /// A reader's set of highlighters, softened: yellow, orange, pink,
    /// green, blue and lavender.
    static let palette: [OKLab] = [
        yellow,
        OKLab(l: 0.87, chroma: 0.12, hue: 0.95),
        OKLab(l: 0.85, chroma: 0.1, hue: 6.05),
        OKLab(l: 0.9, chroma: 0.12, hue: 2.45),
        OKLab(l: 0.87, chroma: 0.085, hue: 3.85),
        OKLab(l: 0.85, chroma: 0.085, hue: 5.15),
    ].map { Perceptual.clipped($0) }

    /// How a line is marked: its colour, and how the pen went over it.
    struct Mark: Equatable {
        enum Kind: Equatable {
            /// Over the whole height of the type.
            case band
            /// A pen line under the words.
            case underline
            /// A quick wavy pen line under them.
            case wave
        }

        /// How a line with a reading or a translation is marked: those
        /// marks differ from line to line too, or every line of a song in
        /// another language is one tall block over one stripe.
        struct Annotated: Equatable {
            var kind: Kind
            var double = false
            /// Whether the highlighter goes over the reading with its word.
            var reading = true

            /// Always the highlighter's band, over the lyric: some lines had
            /// it over the translation, with only a pen line under the
            /// lyric (the owner, 24 Dec 2026: "i keep looking at those
            /// instead of the actual line").
            static let all = [
                Annotated(kind: .band), Annotated(kind: .band, reading: false), Annotated(kind: .band, double: true),
                Annotated(kind: .band, double: true, reading: false),
            ]
        }
        /// Which of the page's highlighters (`BookLook.pastels`), by slot.
        var colour: Int
        var kind: Kind = .band
        /// Gone over twice, a little apart.
        var double = false
        /// In a duet, who sings the line: each singer keeps a highlighter of
        /// their own (`voices`), and a line they sing together is gone over
        /// in both.
        var voice: LyricsFetcher.Line.Part? = nil
        /// How it is marked in a song with readings or translations.
        var annotated = Annotated.all[0]
    }

    /// A duet's singers, by line of the song: only when the source names
    /// two (some lines `.duet`), else none.
    static func voices(of song: [LyricsFetcher.Line]) -> [Int: LyricsFetcher.Line.Part] {
        guard song.contains(where: { $0.part == .duet }) else { return [:] }
        var voices: [Int: LyricsFetcher.Line.Part] = [:]
        for row in song.indices { voices[row] = song[row].part ?? .main }
        return voices
    }

    /// The two highlighters a duet's singers take: the pair of the page's
    /// pastels furthest apart in colour, so the voices are told apart at a glance.
    static func duet(_ pastels: [OKLab]) -> (first: Int, second: Int) {
        guard pastels.count > 1 else { return (0, 0) }
        var best = (first: 0, second: 1), far = -1.0
        for a in pastels.indices { for b in pastels.indices where b > a {
            let p = pastels[a], q = pastels[b]
            let distance = p.chroma * p.chroma + q.chroma * q.chroma - 2 * p.chroma * q.chroma * cos(p.hue - q.hue)
                + 4 * (p.l - q.l) * (p.l - q.l)
            if distance > far { far = distance; best = (a, b) }
        } }
        return best
    }

    /// The colour a mark is drawn in: the highlighter's own, or for a pen
    /// underline a darker ink of the same family.
    static func ink(_ colour: OKLab, kind: Mark.Kind) -> OKLab {
        kind != .band ? Perceptual.clipped(OKLab(l: 0.52, chroma: min(0.14, colour.chroma * 1.3), hue: colour.hue)) : colour
    }

    /// Each sung line's mark: a highlighter from the set, the same for a
    /// line each time it comes back (a chorus keeps its colour), never the
    /// same as the line before; mostly a band over the whole height of the
    /// type, now and then a pen underline, or a band gone over twice.
    static func marks(_ page: BookPage, seed: Int, voices: [Int: LyricsFetcher.Line.Part] = [:]) -> [Int: Mark] {
        var marks: [Int: Mark] = [:]
        var last: Int?
        // Dealt from a pack, so each way comes round before any comes twice.
        var pack = BookRandom(seed: seed &+ 5_231), deck: [Int] = [], dealt: [String: Int] = [:], before = -1
        func annotated(_ text: String) -> Mark.Annotated {
            if let way = dealt[text], way != before { before = way; return Mark.Annotated.all[way] }
            if deck.isEmpty { deck = pack.deck(Mark.Annotated.all.count) }
            if deck[0] == before { deck.append(deck.removeFirst()) }
            if deck[0] == before { deck = pack.deck(Mark.Annotated.all.count).filter { $0 != before } }
            before = deck.removeFirst()
            if dealt[text] == nil { dealt[text] = before }
            return Mark.Annotated.all[before]
        }
        for place in page.places {
            let text = place.lines.flatMap { page.lines[$0].parts.filter { $0.lyric?.row == place.row }.map(\.text) }
                .joined(separator: " ").lowercased()
            // A duet: the colour says who sings, so every line is a band.
            if let voice = voices[place.row] {
                marks[place.row] = Mark(colour: 0, kind: .band, double: voice == .both, voice: voice,
                                        annotated: voice == .both ? Mark.Annotated.all[0] : annotated(text))
                continue
            }
            // FNV-1a: the same in every run (Swift's own hash is not).
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for unit in text.unicodeScalars { hash = (hash ^ UInt64(unit.value)) &* 0x100_0000_01b3 }
            var random = BookRandom(seed: Int(truncatingIfNeeded: hash) &+ seed)
            var colour = random.int(slots)
            if colour == last { colour = (colour + 1 + random.int(slots - 1)) % slots }
            last = colour
            let roll = random.unit()
            // (What was a swipe over the lower half is a band: a stripe
            // partway up read as the pen missing the words.)
            let kind: Mark.Kind = roll < 0.84 ? .band : .underline
            marks[place.row] = Mark(colour: colour, kind: kind, double: kind == .band && random.unit() < 0.25,
                                    annotated: annotated(text))
        }
        return marks
    }

    /// The highlighter's colour: a pastel from the album's colour, or yellow
    /// when the cover has none to speak of.
    static func colour(album: OKLab?) -> OKLab {
        guard let album, album.chroma > 0.035 else { return yellow }
        return Perceptual.clipped(OKLab(l: 0.9, chroma: min(0.11, max(0.075, album.chroma)), hue: album.hue))
    }

    /// How many highlighters a page has.
    static let slots = 6

    /// The page's highlighters, as pastels of the wallpaper's colours: its
    /// most colourful hues, each softened to a highlighter, and where the
    /// cover has fewer than six, near neighbours of them (a little either
    /// side round the colour wheel). A grey cover gets the reader's set.
    static func pastels(from wallpaper: [SIMD3<Float>]) -> [OKLab] {
        let colours = wallpaper.map { Perceptual.oklab(sRGB: SIMD3(Double($0.x), Double($0.y), Double($0.z))) }
            .filter { $0.chroma > 0.035 }
            .sorted { $0.chroma > $1.chroma }
        func apart(_ a: Double, _ b: Double) -> Double {
            let d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
            return min(d, 2 * .pi - d)
        }
        var hues: [(hue: Double, chroma: Double)] = []
        for colour in colours where hues.allSatisfy({ apart($0.hue, colour.hue) > 0.5 }) {
            hues.append((colour.hue, colour.chroma))
            if hues.count == slots { break }
        }
        guard !hues.isEmpty else { return palette }
        // Fill up with neighbours of the cover's own hues.
        let found = hues
        var step = 1
        while hues.count < slots, step < 8 {
            for base in found where hues.count < slots {
                for side in [1.0, -1.0] where hues.count < slots {
                    let hue = base.hue + side * 0.55 * Double(step)
                    if hues.allSatisfy({ apart($0.hue, hue) > 0.4 }) { hues.append((hue, base.chroma)) }
                }
            }
            step += 1
        }
        while hues.count < slots { hues.append(hues[hues.count % found.count]) }
        // Yellows and greens read lighter than blues and pinks at one
        // lightness: lift those, so every pen looks equally bright.
        return hues.map { entry in
            let warmth = (cos(entry.hue - 1.6) + 1) / 2
            return Perceptual.clipped(OKLab(l: 0.85 + 0.06 * warmth, chroma: min(0.115, max(0.075, entry.chroma * 0.9)), hue: entry.hue))
        }
    }
}

// MARK: - Ink

/// The lyric is not on the page until its line comes: each word is inked
/// into its gap in the prose well before it is sung, its ink catching and
/// spreading as fire does (`BookBurn`), in a quick wave along the line.
enum BookInk {
    /// How long a word takes to soak in, in seconds.
    static let soak = 1.0
    /// How long a word is there to be read before it is sung, at the least.
    static let ahead = 0.4
    /// How long before the line its first word begins to come in, and how
    /// long after each word the next does.
    static let early = 1.4, wave = 0.05
    /// A backing vocal, and a reading over its word, burn in as they are
    /// sung (the owner, 23 Dec 2026): over the word itself, but no quicker
    /// than can be seen, and there to be read before a long one is over.
    static let sung = 0.45...0.95, before = 0.06
    static func burning(_ start: Double, _ end: Double) -> Double { min(sung.upperBound, max(sung.lowerBound, end - start)) }

    /// 0...1: how far something that burns in with the voice has come.
    static func burnt(start: Double, end: Double, time: Double) -> Double {
        min(1, max(0, (time - (start - before)) / burning(start, end)))
    }

    /// 0...1: how far a word of the lyric has inked in at `time`. The line
    /// begins as the camera sets off for it, a word after the word before,
    /// so that it can be read before it is sung.
    static func progress(_ lyric: BookPage.Lyric, place: BookPage.Place, time: Double) -> Double {
        if lyric.backing { return burnt(start: lyric.start, end: lyric.end, time: time) }
        return min(1, max(0, (time - begins(lyric, place: place)) / soak))
    }

    /// When a word of the lyric begins to come in.
    static func begins(_ lyric: BookPage.Lyric, place: BookPage.Place) -> Double {
        if lyric.backing { return lyric.start - before }
        return min(lyric.start - soak - ahead, place.start - early + wave * Double(lyric.index))
    }

    /// 0...1: how far letter `index` of `count` of a line of small type has
    /// come in when it is `progress` of the way: one after another, each
    /// fading up over a few letters' time.
    static func letter(_ index: Int, of count: Int, progress: Double) -> Double {
        guard count > 1 else { return smooth(progress) }
        // Each letter's own fade, as a share of the whole's.
        let share = max(0.22, min(0.6, 2.4 / Double(count)))
        return smooth((progress - Double(index) / Double(count - 1) * (1 - share)) / share)
    }

    /// How strongly each word of stand-in prose still shows (0...1): it
    /// fades as the lyric words it stands over ink in, gone by the time
    /// they are well on the way.
    static func covered(_ cover: BookPage.Cover, line: BookPage.Line, inked: [Double]) -> [Double] {
        let lyric = line.parts.indices.filter { line.parts[$0].lyric?.row == cover.row }
        return cover.parts.map { part in
            let under = lyric.filter { line.parts[$0].x < part.maxX && line.parts[$0].maxX > part.x }
            let progress = (under.isEmpty ? lyric : under).map { inked[$0] }.max() ?? 1
            return 1 - min(1, progress / 0.7)
        }
    }

    private static func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}

// MARK: - The wall

/// Book as an endless wall of text: rows of type that run on for ever
/// either way, each row one unbroken run of prose cut into lines of the
/// measure ("chunks") laid end to end, so a line reads on across the frame
/// whichever way the camera goes. Each sung line is set into a row of its
/// own, partway along, and each next one is in another area of the wall:
/// the camera jumps from area to area. Only the lines with a lyric in them
/// are kept on the page; the rest are set as they come into view, the same
/// every time.
struct BookWall: Equatable {
    /// A unit of type: a word, or syllables glued into one, never broken.
    struct Unit: Equatable {
        var pieces: [Piece]
        var spaced: Bool
        /// Set even past the measure rather than starting a line (a full
        /// stop or closing quotation after a lyric hangs in the margin).
        var hangs = false
    }

    struct Piece: Equatable {
        var text: String
        var lyric: BookPage.Lyric?
    }

    /// How a row's prose runs either side of where it is anchored.
    struct Row: Equatable {
        /// The chunk whose left edge the row is anchored at.
        var anchor: Int
        var seed: Int
        /// The row's first sentence starts this many words in at the anchor
        /// (its head ends the chunk before).
        var skip: Int
        /// A whole sentence more before the lead and the lyric.
        var extra: Bool
        var lead: String?
        /// The lyric's units, and its closing.
        var lyric: [Unit]
        /// How far across the whole row is set from the wall's blocks (ems),
        /// so its lyric is just where it is wanted: the rows run on both
        /// ways and nothing shows where a block of one ends.
        var shift = 0.0
    }

    /// A line of type on the wall: its chunk across, its row down.
    struct Cell: Hashable { var x: Int; var y: Int }

    var seed: Int
    var metrics: BookMetrics
    /// One chunk's left edge to the next's: the measure and a space.
    var pitch: Double
    /// The rows with a lyric in them.
    var rows: [Int: Row]
    /// The lines kept on the page: the ones a lyric is on.
    var kept: Set<Cell>
    /// Lines left blank, around the song's credits (`BookPage.Colophon`).
    var cleared: Set<Cell> = []

    func baseline(_ row: Int) -> Double { Double(row) * metrics.leading }
    func left(_ chunk: Int) -> Double { Double(chunk) * pitch }
    /// A line's left edge on its own row.
    func left(_ chunk: Int, row: Int) -> Double { left(chunk) + (rows[row]?.shift ?? 0) }

    /// From one lyric's row to the next's, several screens away: two
    /// chunks across and up to thirty rows up or down, three across and up
    /// to twenty, or forty to seventy rows straight up or down.
    static let jumps: [(Int, Int)] = stride(from: -30, through: 30, by: 3).flatMap { [(2, $0), (-2, $0)] }
        + stride(from: -20, through: 20, by: 4).flatMap { [(3, $0), (-3, $0)] }
        + stride(from: 40, through: 70, by: 6).flatMap { [(0, $0), (0, -$0)] }
    /// How far, in ems, one lyric is from the last: two to five screens.
    static let distance: ClosedRange<Double> = 55...140
    /// Past this many chunks from the middle, jumps head back (the filler
    /// rows are set out from chunk 0).
    static let reach = 4
    /// A line starting this soon (seconds) after the last starts is set
    /// just under it (`BookPage.wall`), the two together less than
    /// `together` ems across.
    static let follow = 2.2
    static let together = 23.0
    /// How far across one line's middle is from the last's (ems), so the
    /// camera goes on at a slant, and how far out from the wall's middle it
    /// may stray before it heads back.
    static let slant = 4.6...6.4
    static let stray = 20.0
    /// How much of the next line the camera shows from the last: its
    /// opening words (`BookCamera.showing`).
    static let opening = 10.0
    /// How far either side of a line's middle the next one's opening words are.
    static let reachable = 10.6

    /// The lines of type in a rectangle of the wall, in ems.
    func cells(in rect: CGRect) -> [Cell] {
        let y0 = Int(floor((Double(rect.minY) - BookPage.inkBottom) / metrics.leading))
        let y1 = Int(ceil((Double(rect.maxY) + BookPage.inkTop) / metrics.leading))
        guard Double(rect.width) / pitch < 40, y1 - y0 < 400 else { return [] }
        var cells: [Cell] = []
        for y in y0...y1 {
            let shift: Double = rows[y]?.shift ?? 0
            let first = Int(floor((Double(rect.minX) - shift) / pitch)), last = Int(floor((Double(rect.maxX) - shift) / pitch))
            for x in first...last { cells.append(Cell(x: x, y: y)) }
        }
        return cells
    }

    /// A row: its lyric's, or prose anchored at chunk 0 partway into a sentence.
    func row(_ number: Int) -> Row {
        if let row = rows[number] { return row }
        var random = BookRandom(seed: seed &* 31 &+ number &* 7_368_787)
        return Row(anchor: 0, seed: Int(random.next() >> 2), skip: random.int(9), extra: false, lead: nil, lyric: [])
    }

    /// The line of type at a place on the wall.
    func line(_ cell: Cell) -> BookPage.Line {
        let spec = row(cell.y)
        let k = cell.x - spec.anchor
        // (The row's own seed: the same song is set again when what is on it changes.)
        let key = BookWallCache.Key(seed: seed, row: cell.y, spec: spec.seed, anchor: spec.anchor,
                                    language: metrics.language.rawValue, face: metrics.face, column: metrics.column)
        let measure = BookWallCache.shared.measure(metrics)
        var line = BookWallCache.shared.line(key, at: k) { right, left in
            Self.set(spec, metrics: metrics, measure: measure, right: right, left: left)
        }
        line.x = left(cell.x) + spec.shift
        line.baseline = baseline(cell.y)
        return line
    }

    /// A sung line as units of type: glued syllables make one unit.
    /// Where words are not spaced (Japanese, Chinese) each is a unit of
    /// its own, set close up to the one before unless the lyric had a
    /// space there, and free to break between them.
    static func units(_ words: [LyricsFetcher.Word], glue: [Bool], row: Int,
                      language: BookLanguage = .english, keep: ((Int) -> Bool)? = nil, bare: Bool = false) -> [Unit] {
        var units: [Unit] = []
        let backing = backing(words)
        var kept = 0
        for (index, word) in words.enumerated() {
            guard keep?(index) ?? true else { continue }
            // Lifted out of their line, backing words lose their brackets.
            let text = bare ? word.text.filter { !"()（）".contains($0) } : word.text
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            defer { kept += 1 }
            let piece = Piece(text: text.trimmingCharacters(in: .whitespaces),
                              lyric: BookPage.Lyric(row: row, index: index, start: word.start, end: word.end,
                                                    backing: backing[index]))
            let glued = kept > 0 && index > 0 && glue.indices.contains(index) && glue[index]
                && (keep?(index - 1) ?? true)
            if !language.spaced {
                units.append(Unit(pieces: [piece], spaced: kept > 0 && !glued))
            } else if glued, !units.isEmpty {
                units[units.count - 1].pieces.append(piece)
            } else {
                units.append(Unit(pieces: [piece], spaced: true))
            }
        }
        return units
    }

    /// Which words of a line are backing vocals: from an opening bracket
    /// to its close (`BackingVocals`). A line wholly in brackets is all
    /// backing.
    static func backing(_ words: [LyricsFetcher.Word]) -> [Bool] {
        var inside = false
        return words.map { word in
            if word.text.contains(where: { $0 == "(" || $0 == "（" }) { inside = true }
            let backing = inside
            if word.text.contains(where: { $0 == ")" || $0 == "）" }) { inside = false }
            return backing
        }
    }

    static func words(_ text: some StringProtocol) -> [Unit] {
        text.split(separator: " ").map { Unit(pieces: [Piece(text: String($0), lyric: nil)], spaced: true) }
    }

    /// A row set: `right` lines from the anchor on, and `left` lines before
    /// it, nearest first. Lines are justified to the measure, with x from
    /// their own left edge and no baseline (`line(_:)` places them).
    static func set(_ row: Row, metrics: BookMetrics, measure: BookMeasure, right: Int,
                    left: Int) -> (right: [BookPage.Line], left: [BookPage.Line]) {
        var random = BookRandom(seed: row.seed)
        let language = metrics.language
        let bridges = language.bridges
        let count = bridges.count
        let forward = random.deck(count), backward = random.deck(count)
        let first = language.units(bridges[forward[0]])
        let skip = min(row.skip, first.count - 1)

        // On from the anchor: the first sentence's tail, the lead and lyric,
        // and sentence after sentence.
        var setter = BookTypesetter(measure: measure, column: metrics.column, leading: metrics.leading, top: 0,
                                    language: language)
        setter.beginParagraph(indent: 0)
        for unit in first[skip...] { setter.add(unit) }
        var next = 1
        if row.extra { setter.add(prose: bridges[forward[next % count]]); next += 1 }
        if let lead = row.lead { setter.add(prose: lead) }
        for unit in row.lyric { setter.add(unit) }
        while setter.lines.count < right { setter.add(prose: bridges[forward[next % count]]); next += 1 }

        // Back from the anchor: the first sentence's head, and the sentences
        // before it, each line filled from its right-hand end.
        var queue = Array(first[..<skip].reversed())
        var back = 0
        var before: [BookPage.Line] = []
        while before.count < left {
            var take: [Unit] = []
            var width = 0.0
            while true {
                if queue.isEmpty {
                    queue = Array(language.units(bridges[backward[back % count]]).reversed())
                    back += 1
                }
                let unit = queue[0]
                let wide = unit.pieces.reduce(0) { $0 + measure.width($1.text, lyric: $1.lyric) } + (take.isEmpty || !unit.spaced ? 0 : measure.space)
                if !take.isEmpty, width + wide > metrics.column + 0.001 { break }
                take.append(unit)
                width += wide
                queue.removeFirst()
            }
            var line = BookTypesetter(measure: measure, column: metrics.column, leading: metrics.leading, top: 0,
                                      language: language)
            line.beginParagraph(indent: 0)
            for unit in take.reversed() { line.add(unit) }
            line.finish(justify: true)
            before += line.lines
        }
        return (Array(setter.lines.prefix(right)), before)
    }
}

/// The wall's rows as they are set, and its measures, kept between frames.
final class BookWallCache {
    static let shared = BookWallCache()
    private let lock = NSLock()
    struct Key: Hashable {
        var seed: Int, row: Int, spec: Int, anchor: Int
        var language: String, face: String, column: Double
    }
    private var rows: [Key: (right: [BookPage.Line], left: [BookPage.Line])] = [:]
    private let measureLock = NSLock()
    private var measures: [String: BookMeasure] = [:]

    /// Line `k` of a row from its anchor (negative: before it), setting
    /// more of the row when it is first reached.
    func line(_ key: Key, at k: Int,
              _ make: (Int, Int) -> (right: [BookPage.Line], left: [BookPage.Line])) -> BookPage.Line {
        lock.lock(); defer { lock.unlock() }
        var row = rows[key] ?? ([], [])
        if k >= 0 ? row.right.count <= k : row.left.count < -k {
            if rows.count > 3000 { rows.removeAll() }
            let right = k >= 0 ? max(k + 4, 2 * row.right.count, 4) : max(row.right.count, 4)
            let left = k < 0 ? max(-k + 3, 2 * row.left.count, 4) : max(row.left.count, 4)
            row = make(right, left)
            rows[key] = row
        }
        return k >= 0 ? row.right[k] : row.left[-k - 1]
    }

    /// The face's measure, shared by every row.
    func measure(_ metrics: BookMetrics) -> BookMeasure {
        measureLock.lock(); defer { measureLock.unlock() }
        if let known = measures[metrics.face] { return known }
        let made = BookMeasure(metrics: metrics)
        measures[metrics.face] = made
        return made
    }
}

// MARK: - Camera

/// Where the camera looks on the page, in ems, and how close it is.
struct BookCamera: Equatable {
    var centre: CGPoint
    /// 1 is the layout's type size; lower is further away.
    var zoom: Double
    /// A slight turn of the frame, in degrees.
    var roll: Double = 0
    /// The line in focus: the page's height (in ems) the lens is focused
    /// at. It follows the camera's moves a moment late, as a focus pull does.
    var focus: Double = 0

    /// How the page is framed.
    enum Framing: Equatable {
        /// A close-up of the line being sung.
        case closeUp
        /// The whole verse, the column across the screen.
        case paragraph

        /// The verse as a paragraph on a small stage.
        static func automatic(stage: CGSize) -> Framing {
            stage.width < 1000 || stage.height < 560 ? .paragraph : .closeUp
        }
    }

    /// Where the sung line sits on the stage, as a share of its height.
    static let focusHeight = 0.46
    /// How long before a line the camera sets off for it, and how long it
    /// takes to settle there: a quick start, a slight overshoot that lands
    /// about as the line begins, and a settle (`travel`).
    static let move = 1.6
    static let lead = 0.9
    /// How far the camera swings past a line, in ems, however far it came;
    /// then it settles back onto it without swinging again (`settle`, per
    /// second).
    static let overshoot = 6.0
    static let settle = 5.0
    /// The spring the camera moves on: its damping, its stiffness (rad/s).
    static let damping = 0.42
    static let omega = 7.0
    /// When the spring is furthest past the line, in seconds of the move.
    static var peak: Double { Double.pi / (omega * (1 - damping * damping).squareRoot()) }
    /// The focus pull onto the next line: when, before the line, and how long.
    static let pullLead = 0.35
    static let pull = 0.5

    /// The type size on screen, in points an em.
    static func typeSize(stage: CGSize, framing: Framing, scale: CGFloat = 1, column: Double = BookMetrics.book.column) -> CGFloat {
        switch framing {
        case .closeUp: return min(stage.width / 25, stage.height / 14.2) * scale
        case .paragraph: return stage.width * 0.84 / CGFloat(column) * min(scale, 1.2)
        }
    }

    /// The camera that frames `place`.
    static func target(_ place: BookPage.Place, page: BookPage, view: CGSize, framing: Framing) -> BookCamera {
        // The view in ems at zoom 1.
        let frame = place.frame
        switch framing {
        case .closeUp:
            // Onto the line; in a single column, a little drawn to its middle.
            let x = page.wall != nil ? Double(frame.midX) : Double(frame.midX) * 0.72 + page.metrics.column / 2 * 0.28
            // A long line is drawn smaller to fit, with room for the swing
            // and the hand either side; one that wraps, its lines too.
            let zoom = max(0.3, min(1, Double(view.width) * 0.76 / Double(frame.width),
                                    Double(view.height) * 0.42 / Double(frame.height)))
            return clamped(BookCamera(centre: CGPoint(x: x, y: frame.midY), zoom: zoom, focus: Double(frame.midY)),
                           page: page, view: view)
        case .paragraph:
            // The paragraph the line is in, its middle on the focus height.
            let (top, bottom) = paragraphBounds(place, page: page)
            let mid = (top + bottom) / 2
            let y = max(mid, Double(frame.midY) - Double(view.height) * 0.3)
            return clamped(BookCamera(centre: CGPoint(x: page.metrics.column / 2, y: y), zoom: 1, focus: Double(frame.midY)),
                           page: page, view: view)
        }
    }

    /// The baselines' extent of the paragraph `place` is in.
    static func paragraphBounds(_ place: BookPage.Place, page: BookPage) -> (Double, Double) {
        guard let first = place.lines.first, let last = place.lines.last else { return (0, 0) }
        var top = first, bottom = last
        // A paragraph's last line is short of the measure; a new one starts indented.
        func ends(_ number: Int) -> Bool {
            guard page.lines.indices.contains(number + 1), let end = page.lines[number].parts.last?.maxX else { return true }
            return end < page.metrics.column - 0.05
        }
        while top > 0, !ends(top - 1) { top -= 1 }
        while bottom < page.lines.count - 1, !ends(bottom) { bottom += 1 }
        return (page.lines[top].baseline - BookPage.inkTop, page.lines[bottom].baseline + BookPage.inkBottom)
    }

    /// Keeps the view on the paper.
    static func clamped(_ camera: BookCamera, page: BookPage, view: CGSize) -> BookCamera {
        // The wall has no edges.
        guard page.wall == nil else { return camera }
        var camera = camera
        let halfWidth = Double(view.width) / 2 / camera.zoom
        let above = Double(view.height) * focusHeight / camera.zoom
        let below = Double(view.height) * (1 - focusHeight) / camera.zoom
        let left = -page.metrics.margin + halfWidth, right = page.metrics.column + page.metrics.margin - halfWidth
        camera.centre.x = left <= right ? min(max(camera.centre.x, left), right) : page.metrics.column / 2
        let top = above, bottom = page.height - below
        camera.centre.y = top <= bottom ? min(max(camera.centre.y, top), bottom) : page.height / 2
        return camera
    }

    /// The camera at `time`: on each line as it is sung, setting off for
    /// the next just before it starts, and held by hand the whole time.
    /// `view` is the stage in ems at zoom 1.
    /// `roams` false (Reduce Motion) holds the camera through a break
    /// on the line it left.
    static func at(_ time: Double, page: BookPage, view: CGSize, framing: Framing = .closeUp,
                   drift: Bool = true, shake: Double = 1, roams: Bool = true, stops known: [Stop]? = nil) -> BookCamera {
        let places = page.places
        guard let first = places.first else {
            return clamped(BookCamera(centre: CGPoint(x: page.metrics.column / 2, y: 0), zoom: 1), page: page, view: view)
        }
        let stops = known ?? self.stops(page, view: view, framing: framing)
        var camera = stops.first.map { $0.camera } ?? target(first, page: page, view: view, framing: framing)
        var focus = camera.focus
        var dip = 0.0
        // Drifting on from wherever it is, the focus going along with it.
        func roam(_ roam: Roam, since set: Double) {
            let t = time - set, offset = roam.offset(t)
            camera.centre.x += offset.x
            camera.centre.y += offset.y
            camera.zoom *= 1 - Roam.pullBack * smootherstep(t / 3)
            focus += (Double(camera.centre.y) - focus) * smootherstep(t / 1.2)
        }
        if roams, let opening = stops.first, let way = opening.roam { roam(way, since: opening.set) }
        for stop in stops.dropFirst() {
            guard time > stop.set else { break }
            if let way = stop.roam {
                // No line to find: no spring, no swing, no punch.
                dip = 0
                if roams { roam(way, since: stop.set) }
                continue
            }
            let x = (time - stop.set) / stop.span
            if stop.lands, roams {
                // From the drift: eased in, no spring, no swing, no punch.
                let p = smootherstep(x)
                dip = 0
                camera = mix(camera, stop.camera, p)
                focus += (stop.camera.focus - focus) * smootherstep((time - stop.focus + pullLead) / pull)
                continue
            }
            // Across the wall on a spring: it draws back on the way, the more
            // the further it goes, swings past and settles back, the zoom
            // punching in and out with it.
            let distance = hypot(Double(stop.camera.centre.x - camera.centre.x), Double(stop.camera.centre.y - camera.centre.y))
            let p = arrival(x, distance: distance)
            dip = x < 1 ? min(0.34, 0.0028 * distance) * 4 * p * (1 - p) : 0
            camera = mix(camera, stop.camera, p)
            focus += (stop.camera.focus - focus) * smootherstep((time - stop.focus + pullLead) / pull)
        }
        camera.focus = focus
        camera.zoom *= 1 - dip
        guard drift else { return camera }
        let sway = page.sway(at: time), hand = self.hand(time, shake: shake * sway)
        camera.centre.x += hand.x
        camera.centre.y += hand.y
        camera.zoom *= hand.zoom
        camera.roll += hand.roll
        // The lens hunts a little around the line.
        camera.focus += 0.05 * page.leans(at: time) * wander(time * 0.21, 10)
        return camera
    }

    /// The zoom of the line the camera is on, or on its way to.
    static func resting(at time: Double, stops: [Stop]) -> Double {
        var zoom = stops.first { $0.roam == nil }?.camera.zoom ?? 1
        for stop in stops {
            guard time > stop.set else { break }
            if stop.roam == nil { zoom = stop.camera.zoom }
        }
        return max(zoom, 0.05)
    }

    /// Whether the camera is (about) on its way to `line`, or a word of it
    /// is coming in as it goes: from just before the earliest it sets off to
    /// where only its last slow settling is left. The rest of the time the
    /// hand moves it.
    static func travels(to line: LyricsFetcher.Line, at time: Double, tempo: Double = 1) -> Bool {
        time >= line.start - lead / min(1, tempo) - 0.1 && time <= line.start + 0.7 / min(1, tempo)
    }

    /// Where the camera goes, in order: the first line (or a rest before
    /// it), each line as it comes, and a rest in each break. `set`: when it
    /// sets off; `focus`: when the focus pulls there.
    struct Stop: Equatable {
        var set: Double
        var focus: Double
        var camera: BookCamera
        /// How long the move takes (`move`, or less for a line hard on
        /// the last's heels).
        var span: Double = BookCamera.move
        /// A break's drift over the prose, in place of a move.
        var roam: Roam? = nil
        /// Onto a line from a break's drift, which ends over the line's
        /// middle (`mid`): eased in from the drift, no spring.
        var lands = false
        var mid: CGPoint = .zero
        /// It never sets off before this, when the line before has been read.
        var earliest = -Double.infinity

        /// The move at a speed of its own, made about when the line is sung: the camera is as far on its way by then at any.
        func played(at tempo: Double) -> Stop {
            guard roam == nil, !lands, set < focus else { return self }
            let ahead = focus - set, now = max(min(ahead, ahead / tempo), min(ahead / tempo, focus - earliest))
            var stop = self
            stop.set = focus - now; stop.span = span * now / ahead
            return stop
        }
    }

    /// Lines closer than this (start to start, in seconds) leave no time
    /// for the whole move and a moment on the line: the move is quickened
    /// to half the time between them, and lands as the line starts.
    static let quick = BookWall.follow
    static let quickest = 0.45
    static let landing = 0.12
    /// How long the camera stays on a line once its highlighter has
    /// finished, and the quickest a long move may be made to wait for it.
    static let hold = 0.15
    static let shortest = 1.0
    /// How close (ems) a line must be for the quickened move.
    static let near = 16.0
    /// Seconds an em of the way onto a line from a drift, at most.
    static let landingPace = 0.35

    /// The camera on a line with the next line's place in view too, when
    /// it comes on without a break (set just under it, `BookPage.wall`):
    /// moved across, down or back just enough, with room for the hand.
    /// Of a long next line, its opening words.
    /// Likewise the line's own backing vocals, lifted over it.
    static let astray = 0.9
    static let back = 0.80
    static func showing(_ next: BookPage.Place?, on current: CGRect, from camera: BookCamera, view: CGSize) -> BookCamera {
        var camera = camera
        let frame = next.map { CGRect(x: $0.frame.minX, y: $0.frame.minY, width: min($0.frame.width, BookWall.opening),
                                      height: $0.frame.height) }.map { $0.union(current) } ?? current
        let margin = 1.6, edge = 0.06
        // Across: both in the width, the line on screen as near the middle as can be.
        let half = { (zoom: Double) in Double(view.width) * (0.5 - edge) / zoom - margin }
        let from = Double(frame.minX), to = Double(frame.maxX)
        if to - from > 2 * half(camera.zoom) {
            camera.zoom = max(0.3, min(camera.zoom, Double(view.width) * (1 - 2 * edge) / (to - from + 2 * margin)))
        }
        // The line being sung keeps to the middle: the camera goes across
        // for the next by no more than `astray`, and draws back a little
        // (to `back`) for what is still out of frame.
        let middle = Double(current.midX), reach = half(camera.zoom)
        let across = min(max(min(max(Double(camera.centre.x), to - reach), from + reach), middle - astray), middle + astray)
        camera.centre.x = CGFloat(across)
        let needed = max(to - across, across - from) + margin
        if needed * camera.zoom > Double(view.width) * (0.5 - edge) {
            camera.zoom = max(min(camera.zoom, back), min(camera.zoom, Double(view.width) * (0.5 - edge) / needed))
        }
        // Down (or up): within the frame under (or over) the focus height.
        let below = Double(frame.maxY) - Double(camera.centre.y) + margin
        let above = Double(camera.centre.y) - Double(frame.minY) + margin
        let height = Double(view.height) * (1 - 2 * edge)
        if below * camera.zoom > (1 - focusHeight) * height { camera.zoom = max(0.3, (1 - focusHeight) * height / below) }
        if above * camera.zoom > focusHeight * height { camera.zoom = max(0.3, focusHeight * height / above) }
        return camera
    }

    static func stops(_ page: BookPage, view: CGSize, framing: Framing) -> [Stop] {
        // (Never into the first line, nor out of a break: those are a drift, not a move.)
        func paced(_ stops: [Stop]) -> [Stop] { page.tempo == 1 ? stops : stops.enumerated().map { $0.offset == 0 ? $0.element : $0.element.played(at: page.tempo) } }
        var previous: BookPage.Place?
        var stopCamera: BookCamera?
        // Backing vocals never move the camera: one sung on its own by the
        // line before it is seen from there. (Nothing else in view, as where
        // only backing is sung for a while, it goes to it as to any line.)
        var places: [BookPage.Place] = []
        for place in page.places {
            if place.backing, framing == .closeUp, let by = places.last, place.start - by.end < BookPage.restGap,
               abs(Double(place.frame.midY - by.frame.midY)) < Double(view.height) * 0.4,
               abs(Double(place.frame.midX - by.frame.midX)) + Double(place.frame.width) / 2 < Double(view.width) * 0.46 { continue }
            places.append(place)
        }
        var stops = places.indices.map { index -> Stop in
            let place = places[index]
            var camera = target(place, page: page, view: view, framing: framing)
            camera.focus = Double(place.frame.midY)
            if framing == .closeUp, page.wall != nil {
                let next = index + 1 < places.count && places[index + 1].start - place.end < BookPage.restGap ? places[index + 1] : nil
                // (Backing longer than its lead is framed with it from the
                // start: over its middle, so it draws the camera no way.)
                let wide = page.lifts[place.row].flatMap { $0.width > place.frame.width ? $0.union(place.frame) : nil }
                if next != nil || wide != nil {
                    camera = showing(next, on: wide ?? place.frame, from: camera, view: view)
                }
            }
            var stop = Stop(set: place.start - lead, focus: place.start, camera: camera)
            stop.mid = CGPoint(x: place.frame.midX, y: place.frame.midY)
            // Only onto a line set close by (`BookPage.wall`): never a quick
            // dash across the wall.
            if let previous, place.start - previous.start < quick,
               let from = stopCamera, hypot(Double(camera.centre.x - from.centre.x), Double(camera.centre.y - from.centre.y)) < near {
                let span = max(quickest, min(move, (place.start - previous.start) * 0.5))
                stop.span = span
                stop.set = place.start + landing - span
            }
            // Never off a line before its highlighter has reached the end of
            // it: the move waits, and is quickened by as much as it waited
            // (down to `shortest`) so it still lands about as the line goes on.
            // (Lines sung over each other: no later than just after it starts.)
            if let previous { stop.earliest = previous.leadEnd + hold }
            if let previous, stop.set < previous.leadEnd + hold {
                let late = min(previous.leadEnd + hold, max(stop.set, place.start + 0.3)) - stop.set
                stop.set += late
                stop.span = max(stop.span < move ? quickest : shortest, stop.span - late)
            }
            previous = place
            stopCamera = camera
            return stop
        }
        guard framing == .closeUp else { return paced(stops) }
        stops += page.rests.map { rest in
            Stop(set: rest.set, focus: rest.set + 0.6,
                 camera: BookCamera(centre: rest.centre, zoom: rest.zoom ?? 1, focus: Double(rest.centre.y)), roam: rest.roam, mid: rest.centre)
        }
        stops.sort { $0.set < $1.set }
        // Landing from a drift: the drift has all but reached the line, and
        // the camera eases the rest of the way (more slowly the further it
        // has to move over to show the next line or the backing too).
        for index in stops.indices.dropFirst() where stops[index - 1].roam != nil && stops[index].roam == nil {
            let stop = stops[index]
            let over = hypot(Double(stop.camera.centre.x - stop.mid.x), Double(stop.camera.centre.y - stop.mid.y))
            stops[index].lands = true
            // Never into the next line's move.
            let next = index + 1 < stops.count ? stops[index + 1].set - stop.set : .infinity
            stops[index].span = max(move, min(next, (over + Roam.pace * move * Roam.landing) * landingPace))
        }
        return paced(stops)
    }

    /// The camera's way through a break in the singing: nothing to find,
    /// so it eases off the line it left and drifts on over the prose at a
    /// reading pace, on a slant one way and then, turning slowly, the other,
    /// always on down (or up) the wall, and drawing back a little. Never
    /// stops, never lands.
    struct Roam: Equatable {
        var down: Bool
        var tilt: Double
        /// Which way it sets off (odd right, even left), and how soon it turns.
        var channel: Int

        /// Ems a second once under way, and how long it takes to get there.
        static let pace = 4.0
        static let ease = 1.2
        /// The lean's furthest reach across, in ems.
        static let lean = 24.0
        /// How far its heading swings from straight down, either way: 70°.
        /// The wander is the path of a point going at a steady pace whose
        /// heading swings so, as its series (Bessel's J0 to J4 of 1.22).
        static let swing = (j0: 0.661, j1: 0.498, j2: 0.160, j3: 0.033, j4: 0.005)
        static let pullBack = 0.05
        /// How far into the move onto the next line (of `move`) the drift
        /// would have reached it: the line is set there, so the camera
        /// lands on it still going on its way.
        static let landing = 0.4

        /// Where it has drifted to, `t` seconds in, from where it set off.
        func offset(_ t: Double) -> CGPoint {
            guard t > 0 else { return .zero }
            let along = Self.pace * (t - Self.ease * (1 - exp(-t / Self.ease)))
            // From one turn to the next in seven to nine and a half seconds.
            let gone = along / Self.pace, turn = Double.pi / (7 + 0.8 * Double((channel - 1) / 2 % 4))
            let side = channel % 2 == 0 ? -1.0 : 1.0, from = 0.95, now = from + turn * gone
            let j = Self.swing
            let ones: Double = j.j1 * (cos(from) - cos(now)), threes: Double = j.j3 / 3 * (cos(3 * from) - cos(3 * now))
            let wander: Double = 2 * Self.pace / turn * (ones + threes)
            let twos: Double = 2 * j.j2 / 2 * (sin(2 * now) - sin(2 * from)), fours: Double = 2 * j.j4 / 4 * (sin(4 * now) - sin(4 * from))
            let on: Double = Self.pace * (j.j0 * gone + (twos + fours) / turn)
            let across = tilt * Self.lean * tanh(along / Self.lean) + side * wander
            return CGPoint(x: across, y: down ? on : -on)
        }
    }

    /// The hand holding the camera: a slow wander and a sway you see within
    /// a line, in ems and as a zoom and a roll. Applied to the whole picture
    /// at once, so the type moves as one and never swims.
    struct Hand: Equatable {
        var x = 0.0, y = 0.0, zoom = 1.0, roll = 0.0
    }

    /// The whole picture's transform: zoomed about `about`, moved by
    /// `shift`, then turned `roll` degrees about the same point.
    static func frame(zoom: CGFloat, shift: CGSize, roll: Double, about: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: -about.x, y: -about.y)
            .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
            .concatenating(CGAffineTransform(translationX: shift.width, y: shift.height))
            .concatenating(CGAffineTransform(rotationAngle: CGFloat(roll * .pi / 180)))
            .concatenating(CGAffineTransform(translationX: about.x, y: about.y))
    }

    static func hand(_ time: Double, shake: Double = 1) -> Hand {
        Hand(x: shake * (0.8 * wander(time * 0.11, 1) + 0.4 * wander(time * 0.7, 2) + 0.07 * wander(time * 1.9, 3)),
             y: shake * (0.5 * wander(time * 0.09, 4) + 0.26 * wander(time * 0.75, 5) + 0.05 * wander(time * 2.1, 6)),
             zoom: 1 + shake * 0.02 * wander(time * 0.06, 7),
             roll: shake * (0.5 * wander(time * 0.07, 8) + 0.1 * wander(time * 0.9, 9)))
    }

    /// Smooth noise in -1...1: seeded values at whole numbers, joined by
    /// Catmull-Rom curves (no corners, never periodic).
    static func wander(_ t: Double, _ channel: Int) -> Double {
        let i = Int(floor(t)), f = t - floor(t)
        func value(_ k: Int) -> Double {
            var random = BookRandom(seed: k &* 92821 &+ channel &* 6_871_263)
            return random.unit() * 2 - 1
        }
        let p0 = value(i - 1), p1 = value(i), p2 = value(i + 1), p3 = value(i + 2)
        let f2 = f * f, f3 = f2 * f
        let a: Double = 2 * p0 - 5 * p1 + 4 * p2 - p3, b: Double = 3 * p1 - p0 - 3 * p2 + p3
        let v: Double = 0.5 * (2 * p1 + (p2 - p0) * f + a * f2 + b * f3)
        return min(1, max(-1, v))
    }

    /// The camera's way to the next line, 0 to exactly 1 over 0...1: a
    /// springy, lightly damped spring (a quick start, a swing past the line
    /// and a bounce back as the line begins, then a settle), brought
    /// exactly home by the end. `arrival` sizes the swings in ems.
    static func travel(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        let tau = x * move
        let spring = { (t: Double) -> Double in
            let damped = omega * (1 - damping * damping).squareRoot()
            return 1 - exp(-damping * omega * t) * (cos(damped * t) + damping / (1 - damping * damping).squareRoot() * sin(damped * t))
        }
        return spring(tau) + (1 - spring(move)) * Easing.smoothstep(x)
    }

    /// How far along a move of `distance` ems the camera is at `x` (0...1
    /// of the move): `travel` up to its swing past the line, made a set
    /// size in ems (`overshoot`) however far it came, then a settle back
    /// with no second swing.
    static func arrival(_ x: Double, distance: Double) -> Double {
        let p = travel(x)
        guard x > 0, x < 1, distance > 0 else { return p }
        let t = x * move
        // Up to the furthest swing, the spring, eased onto `overshoot` ems.
        if t < peak {
            let past = (p - 1) * distance
            return past > 0 ? 1 + overshoot * tanh(past / overshoot) / distance : p
        }
        let top = (travel(peak / move) - 1) * distance
        guard top > 0 else { return p }
        // After it, straight back onto the line, critically damped, landing
        // exactly at the end of the move.
        let swing = overshoot * tanh(top / overshoot)
        let back = { (s: Double) in (1 + settle * s) * exp(-settle * s) }
        let rest = move - peak
        return 1 + swing * (back(t - peak) - back(rest) * smootherstep((t - peak) / rest)) / distance
    }

    static func mix(_ a: BookCamera, _ b: BookCamera, _ p: Double) -> BookCamera {
        BookCamera(centre: CGPoint(x: a.centre.x + (b.centre.x - a.centre.x) * p, y: a.centre.y + (b.centre.y - a.centre.y) * p),
                   zoom: a.zoom + (b.zoom - a.zoom) * p, roll: a.roll + (b.roll - a.roll) * p,
                   focus: a.focus + (b.focus - a.focus) * p)
    }

    /// 0 at or before 0, 1 at or after 1, with no step in speed at either end.
    static func smootherstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t * (t * (6 * t - 15) + 10)
    }
}

// MARK: - The view

/// How the page looks.
struct BookLook: Equatable {
    /// The page's highlighters (`BookHighlight.pastels`): each line takes
    /// one by its mark's slot.
    var pastels: [OKLab] = BookHighlight.palette
    /// The depth of field, as a lens has it: the blur's radius grows with
    /// distance from the line in focus, by this many ems for each em away
    /// (further up the page), a little faster on the near side (`near`),
    /// up to `softest`. 0 keeps the whole page sharp.
    var softness: Double = 0.03
    var near: Double = 1.3
    var softest: Double = 0.22
    /// Around the line in focus, in ems, that stays perfectly sharp.
    var focusBand: Double = 0.45
    /// The page leans back from the camera, in degrees.
    var tilt: Double = 12
    /// How much the hand-held camera moves: 1 as it is, 0 held still.
    var shake: Double = 1
}

/// A song as a page of a book, at one moment.
struct BookPageView: View {
    /// How far (ems) the band in focus opens out either way with the
    /// camera on the song's introduction, to hold all of it sharp: most
    /// of its height there, nothing a block away.
    static func focusOpened(by intro: BookPage.Colophon, at y: Double) -> Double {
        let near = max(0, 1 - abs(y - intro.middle) / (BookPage.Colophon.height / 2))
        return near * near * (3 - 2 * near) * BookPage.Colophon.height * 0.6
    }

    /// Action words move at this share of their strength on the page: the
    /// type is set close, and letters moving at full size run into the lines
    /// around them. One whose ink burns, freezes or runs has all of it.
    /// (Rush, which goes toward the next word, has least.)
    static func actionShare(_ action: WordAction) -> Double { action == .rush ? 0.6 : action.movesLetters ? 0.8 : 1 }
    let page: BookPage
    let time: Double
    let stageSize: CGSize
    var framing: BookCamera.Framing = .closeUp
    var look = BookLook()
    /// The user's lyric size.
    var scale: CGFloat = 1
    /// Translations, by line of the song: pencilled above the line.
    var translations: [Int: String] = [:]
    /// Romanised readings, by line of the song: pencilled under the words.
    var readings: [Int: BookReading.Line] = [:]
    /// Action words, by line of the song and word of the line (as
    /// `BookPage.timedWords` gives them): they move as they are sung.
    var actions: [Int: [Int: WordAccent]] = [:]
    /// The album cover the introduction prints above its title
    /// (`BookPage.Colophon.Plate`), and how far in a cover that came late
    /// has faded (0...1).
    var cover: NSImage? = nil
    var coverLevel = 1.0
    /// The tag with the song's title, when it is kept all song.
    var tag: BookTag.Held? = nil
    /// What of it is drawn. Of a page given up for another's, the paper
    /// lies under the new page while that comes in, and the ink over it,
    /// burning off as the new one's burns on: one sheet of paper to the eye.
    enum Layers { case all, paper, ink }
    var layers = Layers.all
    /// Only this much of its top, for the strip over the menu bar
    /// (`MenuBarPageFeed`): the same picture, cut off below.
    var strip: CGFloat? = nil
    @State private var tagPath = BookTagPath()
    @State private var glossary = BookGlossary()
    @State private var route = BookRoute()
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    @ViewBuilder
    var body: some View {
        let em = BookCamera.typeSize(stage: stageSize, framing: framing, scale: scale, column: page.metrics.column)
        let view = CGSize(width: stageSize.width / em, height: stageSize.height / em)
        // The type is set at one size and the camera's zoom, the hand and
        // the roll move the whole picture at once, so no word ever shifts
        // against its neighbours.
        let stops = route.stops(page, view: view, framing: framing)
        let camera = BookCamera.at(time, page: page, view: view, framing: framing, drift: false, roams: !reduceMotion, stops: stops)
        let sway = page.sway(at: time), leans = page.leans(at: time)
        let hand = reduceMotion || framing == .paragraph ? BookCamera.Hand() : BookCamera.hand(time, shake: look.shake * sway)
        let zoom = CGFloat(camera.zoom * hand.zoom)
        let scale = em * zoom
        // The sheet is drawn at the zoom of the line it is on, and the lens
        // does the rest: drawn at the layout's size for a line seen from
        // further back, a third of it lay off the stage, and was paid for.
        let base = CGFloat(BookCamera.resting(at: time, stops: stops)), set = em * base, pull = zoom / base
        let handShift = CGSize(width: -CGFloat(hand.x) * scale, height: -CGFloat(hand.y) * scale)
        // The camera's travel while the shutter is open, smeared along as a
        // photograph of a fast pan smears it, up to `BookLens.longest` ems.
        let before = BookCamera.at(time - BookLens.shutter, page: page, view: view, framing: framing, drift: false,
                                   roams: !reduceMotion, stops: stops)
        let travel = CGSize(width: (camera.centre.x - before.centre.x) * scale, height: (camera.centre.y - before.centre.y) * scale)
        let length = hypot(travel.width, travel.height), longest = CGFloat(BookLens.longest) * scale
        let motion = reduceMotion || framing == .paragraph || length < 0.5 ? CGSize.zero
            : CGSize(width: travel.width * min(1, longest / length), height: travel.height * min(1, longest / length))
        // (The introduction is a page of its own, seen straight on.)
        let tilt = framing == .paragraph ? 0 : look.tilt * leans
        let pivot = stageSize.height * BookCamera.focusHeight
        // The line in focus on screen: where the lean puts it, then the zoom and the hand.
        let lean = BookLean(focusY: pivot, centreX: stageSize.width / 2, tilt: tilt, distance: stageSize.height * 1.3 * base)
        let hunt = reduceMotion ? 0 : 0.05 * leans * BookCamera.wander(time * 0.21, 10)
        let unleaned = pivot + CGFloat(camera.focus + hunt - Double(camera.centre.y)) * set
        let focusY = pivot + (unleaned + lean.shift(at: unleaned) - pivot) * pull + handShift.height
        let anchor = UnitPoint(x: 0.5, y: BookCamera.focusHeight)
        // The sheet is drawn on whole pixels, every line moved by the same
        // whole number of them, and the rest of the camera's travel moves
        // the whole picture at once: each line placed on its own snapped to
        // the pixels at its own moment, and lines stepped against each
        // other as the camera slowed.
        let grid = 1 / max(displayScale, 1)
        let raw = CGPoint(x: stageSize.width / 2 - camera.centre.x * set, y: stageSize.height * BookCamera.focusHeight - camera.centre.y * set)
        let nudge = CGSize(width: raw.x - (raw.x / grid).rounded() * grid, height: raw.y - (raw.y / grid).rounded() * grid)
        // One transform for the zoom, the hand and the roll: separate
        // scale, offset and rotation effects are each snapped to whole
        // pixels, so a slow sway moved in jolts of a pixel.
        let frame = BookCamera.frame(zoom: pull, shift: CGSize(width: handShift.width + nudge.width * pull,
                                                               height: handShift.height + nudge.height * pull),
                                     roll: camera.roll + hand.roll,
                                     about: CGPoint(x: stageSize.width * anchor.x, y: stageSize.height * anchor.y))
        let glosses = glossary.glosses(translations, page: page)
        let notes = glossary.notes(readings, page: page)
        // In focus with the lyric: its readings, and its translation under it.
        let taken = (glosses.isEmpty ? 0 : 0.8) + (notes.isEmpty ? 0 : 0.2)
        // The verse as a paragraph is all in focus, and seen from above.
        let softness = framing == .paragraph ? 0 : CGFloat(look.softness)
        // On the song's introduction the focus opens out to hold all of it.
        let opened = page.intro(at: time).map { BookPageView.focusOpened(by: $0, at: Double(camera.centre.y)) } ?? 0
        let box = CGSize(width: stageSize.width, height: min(stageSize.height, strip ?? .infinity))
        let drawn = ZStack(alignment: .topLeading) {
            if layers != .ink {
                BookPaper.colour
                // The paper under the type, not through the depth of field: its
                // grain sharp only in the band in focus read as a shiny strip
                // riding along with the camera.
                BookPaper(origin: CGPoint(x: raw.x - nudge.width, y: raw.y - nudge.height),
                          scale: set, frame: frame, lean: lean, motion: motion, focusY: focusY,
                          band: CGFloat(look.focusBand + taken + opened) * scale,
                          rate: softness, softest: CGFloat(look.softest) * scale)
                    .frame(width: box.width, height: box.height)
            }
            if layers != .paper {
                BookSheet(page: page, time: time, stageSize: stageSize, em: em, camera: camera, zoom: zoom, framing: framing,
                          look: look, glosses: glosses, readings: notes, actions: actions,
                          nudge: CGSize(width: nudge.width / base, height: nudge.height / base), pixel: grid / base, cover: cover, coverLevel: coverLevel, height: box.height)
                    .transformEffect(BookCamera.frame(zoom: base, shift: .zero, roll: 0,
                                                      about: CGPoint(x: stageSize.width * anchor.x, y: stageSize.height * anchor.y)))
                    .modifier(BookLens(frame: frame, lean: lean, rows: (raw.y - nudge.height, CGFloat(page.metrics.leading) * set), stage: stageSize, pixel: grid,
                                       focusY: focusY, band: CGFloat(look.focusBand + taken + opened) * scale, rate: softness,
                                       near: CGFloat(look.near), softest: CGFloat(look.softest) * scale,
                                       motion: motion))
                    // Ink soaks into the paper: its grain shows through a
                    // highlighter as it does beside it.
                    .blendMode(.multiply)
                // Under the light and shade the page is in.
                // On the page, it moves with the hand that holds the camera.
                hangingTag(at: time, page: page, view: view, em: em)
                    .transformEffect(BookCamera.frame(zoom: CGFloat(hand.zoom), shift: handShift, roll: camera.roll + hand.roll,
                                                      about: CGPoint(x: stageSize.width * anchor.x, y: stageSize.height * anchor.y)))
            }
            if layers != .ink {
                if framing == .closeUp {
                    // (Bends of the page itself: they go with it, the hand's sway and all.)
                    BookBends(centre: CGPoint(x: camera.centre.x + CGFloat(hand.x), y: camera.centre.y + CGFloat(hand.y)), width: Double(view.width / zoom))
                        .frame(width: stageSize.width, height: stageSize.height)
                        .allowsHitTesting(false)
                }
                BookLight(stageSize: stageSize, time: reduceMotion ? 0 : time)
                    .frame(width: stageSize.width, height: stageSize.height)
                    .allowsHitTesting(false)
            }
        }
        .modifier(StageFrame(width: box.width, height: box.height))
        .clipped()
        .onAppear { BookShaders.warm() }
        if layers == .ink {
            // (Not drawn as one: it is laid on the page under it.)
            drawn
        } else {
            drawn.drawnAsOne(opaque: true)
        }
    }

    /// The tag as it hangs now: it goes, and comes back, with the page's
    /// words for the introduction.
    @ViewBuilder
    private func hangingTag(at time: Double, page: BookPage, view: CGSize, em: CGFloat) -> some View {
        let level = page.level(at: time)
        if let tag, framing == .closeUp, level > 0.001 {
            BookTagView(held: tag, cover: cover, coverLevel: coverLevel,
                        swing: reduceMotion ? .init() : tagPath.swing(at: time, page: page, view: view, em: Double(em / BookTag.scale(on: stageSize))),
                        level: level, stage: stageSize)
        }
    }
}

/// Where the camera goes over a page, worked out once: `BookCamera.stops`
/// goes through the whole song, and each frame asks for it twice.
@MainActor
final class BookRoute {
    private struct Key: Equatable {
        var page: Int
        var view: CGSize
        var framing: BookCamera.Framing
        var tempo: Double
    }
    private var known: (key: Key, places: [BookPage.Place], rests: [BookPage.Rest], stops: [BookCamera.Stop])?

    func stops(_ page: BookPage, view: CGSize, framing: BookCamera.Framing) -> [BookCamera.Stop] {
        let key = Key(page: BookGlossary.key(page), view: view, framing: framing, tempo: page.tempo)
        if let known, known.key == key, known.places == page.places, known.rests == page.rests { return known.stops }
        let stops = BookCamera.stops(page, view: view, framing: framing)
        known = (key, page.places, page.rests, stops)
        return stops
    }
}

/// The page leaning back from the camera, as a book on a table does: each
/// line of type smaller and closer to the next the further up the page it
/// is. Drawn by the lens (`wlBookLens`) on the finished sheet.
struct BookLean: Equatable {
    var focusY: CGFloat
    var centreX: CGFloat
    /// Degrees.
    var tilt: Double
    /// The camera's distance from the page, in points.
    var distance: CGFloat

    /// As the shaders take it: the height in focus, the middle across, the
    /// lean's sine over the camera's distance, and its cosine.
    var argument: Shader.Argument {
        .float4(focusY, centreX, CGFloat(sin(tilt * .pi / 180)) / max(distance, 1), CGFloat(cos(tilt * .pi / 180)))
    }

    /// How much smaller (or larger) something at screen height `y` is drawn.
    func scale(at y: CGFloat) -> CGFloat {
        let lean = CGFloat(sin(tilt * .pi / 180))
        return 1 / max(0.2, 1 + (focusY - y) * lean / max(distance, 1))
    }

    /// Where something drawn at `y` lands, measured from `y`.
    func shift(at y: CGFloat) -> CGFloat {
        focusY + (y - focusY) * CGFloat(cos(tilt * .pi / 180)) * scale(at: y) - y
    }

    /// What is drawn at `point`: where it was on the flat page.
    func flat(_ point: CGPoint) -> CGPoint {
        let slope = CGFloat(sin(tilt * .pi / 180)) / max(distance, 1), away = point.y - focusY
        let back = away / max(0.05, CGFloat(cos(tilt * .pi / 180)) + away * slope)
        return CGPoint(x: centreX + (point.x - centreX) * max(0.2, 1 - back * slope), y: focusY + back)
    }
}

/// The paper, the type and the highlighter, framed by the camera.
struct BookSheet: View {
    static let ink = Color(red: 0.13, green: 0.115, blue: 0.10)
    let page: BookPage
    let time: Double
    let stageSize: CGSize
    let em: CGFloat
    let camera: BookCamera
    /// The zoom the whole sheet is drawn at (the camera's and the hand's).
    let zoom: CGFloat
    let framing: BookCamera.Framing
    let look: BookLook
    let glosses: [BookGloss]
    let readings: [Int: [BookReading.Note]]
    let actions: [Int: [Int: WordAccent]]
    /// The part of the camera's travel the view moves the whole sheet by
    /// (less than a pixel), so the sheet itself sits on whole pixels.
    var nudge: CGSize = .zero
    /// The size of a pixel of the display on the sheet, before its zoom.
    var pixel: CGFloat = 1
    /// The introduction's printed cover, and how far a late one has faded in.
    var cover: NSImage? = nil
    var coverLevel = 1.0
    /// How much of the stage it is drawn for, from its top (`BookPageView.strip`).
    let height: CGFloat
    @Environment(\.lyricReduceMotion) private var reduceMotion

    /// A line nothing is ever done to: no word of a lyric is on it.
    private func isPrinted(_ number: Int) -> Bool {
        page.covers[number]?.isEmpty != false && !page.lines[number].parts.contains { $0.lyric != nil }
    }

    var body: some View {
        // Set at the layout's size: the view zooms the whole sheet.
        let scale = em
        let origin = CGPoint(x: stageSize.width / 2 - camera.centre.x * scale - nudge.width,
                             y: stageSize.height * BookCamera.focusHeight - camera.centre.y * scale - nudge.height)
        // Lines on screen at the zoom, with room for the lean, the hand and the roll.
        let seen = Double(scale * max(zoom, 0.05))
        let reach = Double(stageSize.height) / seen + 1.5
        let across = Double(stageSize.width) / seen * 0.62 + 1.5
        // (For a strip of the top, only the lines near it.)
        let foot = height < stageSize.height
            ? Double(camera.centre.y) + Double(height + stageSize.height * (0.25 - BookCamera.focusHeight)) / seen : .infinity
        let inView = { (line: BookPage.Line) -> Bool in
            line.baseline < foot && abs(line.baseline - camera.centre.y) < reach * 0.95
                && (page.wall == nil || (line.x < camera.centre.x + across && line.x + page.metrics.column > camera.centre.x - across))
        }
        let visible = page.lines.indices.filter { inView(page.lines[$0]) }
        // The rest of the wall around them.
        let filler: [(id: String, line: BookPage.Line)] = page.wall.map { wall in
            let rect = CGRect(x: camera.centre.x - across, y: camera.centre.y - reach, width: 2 * across, height: 2 * reach)
            return wall.cells(in: rect).filter { !wall.kept.contains($0) && !wall.cleared.contains($0) }.compactMap { cell in
                let line = wall.line(cell)
                return inView(line) ? (id: "\(cell.x):\(cell.y)", line: line) : nil
            }
        } ?? []
        let ink = Self.ink
        let font = page.metrics.swiftUIFont(size: scale)
        let italic = page.metrics.swiftUIFont(size: scale, italic: true)
        let tight = !page.metrics.language.spaced
        let mode: BookHighlight.Mode = framing == .paragraph ? .word : .line
        let rows = Set(visible.flatMap { page.lines[$0].parts.compactMap(\.lyric?.row) })
        let strokes = rows.sorted().flatMap { BookHighlight.pen(page, row: $0, at: time, mode: mode) }
        let band = page.metrics.band, annotated = !readings.isEmpty || !glosses.isEmpty
        // Every word of the page burns off for the song's introduction,
        // and back after, and off as the song ends (`BookFading`).
        let fading = page.fading(at: time)
        let bare = fading?.isGone == true
        let level = fading?.level ?? 1
        // Set a few lines at a time, unseen, before it comes back: all of it
        // in one frame took the time of two.
        let set = bare ? page.wakes(at: time) : 1
        let some = { (of: Int, share: Double) -> Int in max(0, min(of, Int((Double(of) * share).rounded(.up)))) }
        let shownFiller = Array(filler.prefix(some(filler.count, set * 2)))
        let shownLines = Array(visible.prefix(some(visible.count, set * 2 - 1)))
        // Everything is set where it is on the page, and the page moved as
        // one: from frame to frame only that move changes.
        let screenY = { (y: Double) -> CGFloat in CGFloat(y) * scale }
        // A line starts, and stands, on a whole pixel: between two, a word
        // drawn as it moves and the plain line it goes back into were each
        // set to the pixels their own way, and the word hopped.
        let pixel = max(self.pixel, 0.01)
        let whole = { (length: CGFloat) -> CGFloat in (length / pixel).rounded() * pixel }
        let stands = { (line: BookPage.Line) -> CGPoint in
            let first = CGFloat(line.parts.first?.x ?? 0) * scale
            return CGPoint(x: whole(CGFloat(line.x) * scale + first) - first, y: whole(screenY(line.baseline)) - page.metrics.ascent * scale)
        }
        let shownGlosses = glosses.filter { gloss in
            time >= gloss.start - BookCamera.lead && abs(gloss.baseline - Double(camera.centre.y)) < reach
                && gloss.x < Double(camera.centre.x) + across && gloss.x + gloss.width > Double(camera.centre.x) - across
        }
        // Prose no lyric is on, nor a translation coming in over: most of
        // what is seen, and the same from frame to frame.
        let covered = { (line: BookPage.Line) -> Bool in shownGlosses.contains { gloss in line.parts.contains { gloss.covers($0, of: line) } } }
        let still = shownFiller.filter { !covered($0.line) }.map { BookStillLines.Item(id: $0.id, line: $0.line, place: stands($0.line)) }
            + shownLines.filter { isPrinted($0) }.map { BookStillLines.Item(id: "\($0)", line: page.lines[$0], place: stands(page.lines[$0])) }
        ZStack(alignment: .topLeading) {
            if set > 0 {
            ZStack(alignment: .topLeading) {
            BookStillLines(items: still, font: font, italic: italic, scale: scale, space: page.space, tight: tight).equatable()
            if let title = page.title {
                BookTitle(title: title, chapter: page.chapter, page: page, scale: scale)
                    .foregroundStyle(ink)
                    .opacity(level)
            }
            ForEach(shownFiller.filter { covered($0.line) }, id: \.id) { item in
                // The prose gives way to a translation set there.
                let giving = shownGlosses.first { gloss in item.line.parts.contains { gloss.covers($0, of: item.line) } }
                let gone = giving.map { gloss in item.line.parts.indices.map { index in
                    gloss.covers(item.line.parts[index], of: item.line)
                        ? BookInk.staggered(gloss.cleared(at: time), index: index, seed: gloss.row) : 0
                } }
                ZStack(alignment: .topLeading) {
                    BookLineText(line: item.line, font: font, scale: scale, space: page.space, tight: tight,
                                 shown: gone.map { $0.map { $0 <= 0 } }).equatable()
                        .foregroundStyle(ink.opacity(0.94))
                    if let gone, let giving {
                        ForEach(gone.indices.filter { gone[$0] > 0 && gone[$0] < 1 }, id: \.self) { index in
                            BookBurningWord(part: item.line.parts[index], progress: gone[index], coming: false,
                                            seed: giving.row &* 31 &+ index, scale: scale,
                                            ascent: page.metrics.ascent,
                                            word: BookLineText(line: item.line, font: font, scale: scale, space: page.space, tight: tight,
                                                               shown: BookLineText.only(index, of: item.line)).equatable().foregroundStyle(ink.opacity(0.94)))
                        }
                    }
                }
                    .offset(x: stands(item.line).x, y: stands(item.line).y)
            }
            ForEach(shownLines.filter { !isPrinted($0) }, id: \.self) { number in
                let line = page.lines[number]
                let lineOrigin = CGPoint(x: CGFloat(line.x) * scale, y: 0), place = stands(line)
                // How far each word is inked in (the prose is printed).
                let inked = line.parts.map { part in
                    part.lyric.flatMap { lyric in page.place(row: lyric.row).map {
                        BookInk.progress(lyric, place: $0, time: time)
                    } } ?? 1
                }
                // Action words in motion are drawn on their own, over their
                // places: all of the word, for as long as it moves and no longer.
                let actors = line.parts.indices.compactMap { index in
                    line.parts[index].lyric.flatMap { page.acting($0, actions) }.map { (part: index, accent: $0.accent, voice: $0.voice) }
                }
                let moving = actors.filter { actor in
                    guard let action = actor.accent.action else { return false }
                    let sung = actor.voice.upperBound - actor.voice.lowerBound
                    return time > actor.voice.lowerBound && time < actor.voice.lowerBound + LivelyAction.length(action, hold: sung)
                }
                let acting = moving.map(\.part)
                let acts = Dictionary(grouping: moving) { $0.voice }.sorted { $0.value[0].part < $1.value[0].part }
                // And the word being sung, up a little under the voice: all of
                // it, however many parts it is timed in. (A backing vocal is
                // burning in then.)
                let voiced = reduceMotion ? [] : line.parts.indices.filter { index in
                    guard let lyric = line.parts[index].lyric, !lyric.backing, inked[index] >= 1,
                          !actors.contains(where: { $0.part == index }) else { return false }
                    return BookVoice.moves(page.voice(lyric), at: time)
                }
                let voices = Dictionary(grouping: voiced) { index in line.parts[index].lyric.map(page.voice) ?? 0...0 }
                    .sorted { $0.value[0] < $1.value[0] }
                ZStack(alignment: .topLeading) {
                    // The prose the lyric's place holds until it inks in,
                    // fading out word by word as the lyric's words come.
                    ForEach(Array((page.covers[number] ?? []).enumerated()), id: \.offset) { _, cover in
                        let fades = BookInk.covered(cover, line: line, inked: inked)
                        if fades.contains(where: { $0 > 0.001 }) {
                            let covering = BookPage.Line(parts: cover.parts, baseline: line.baseline, x: line.x)
                            ZStack(alignment: .topLeading) {
                                BookLineText(line: covering, font: font, scale: scale, space: page.space, tight: tight,
                                             shown: fades.map { $0 >= 0.999 }).equatable()
                                    .foregroundStyle(ink.opacity(0.94))
                                let going = fades.indices.filter { fades[$0] > 0.001 && fades[$0] < 0.999 }
                                ForEach(going, id: \.self) { index in
                                    BookBurningWord(part: cover.parts[index], progress: 1 - fades[index], coming: false,
                                                    seed: cover.row &* 53 &+ index, scale: scale,
                                                    ascent: page.metrics.ascent,
                                                    word: BookLineText(line: covering, font: font, scale: scale, space: page.space, tight: tight,
                                                                       shown: BookLineText.only(index, of: covering)).equatable().foregroundStyle(ink.opacity(0.94)))
                                }
                            }
                                .offset(x: place.x, y: place.y)
                        }
                    }
                    BookLineText(line: line, font: font, scale: scale, space: page.space, tight: tight,
                                 shown: line.parts.indices.map { inked[$0] >= 1 && !acting.contains($0) && !voiced.contains($0) }, italic: italic,
                                 exact: line.parts.contains { $0.lyric != nil }).equatable()
                        .foregroundStyle(ink.opacity(0.94))
                        .offset(x: place.x, y: place.y)
                    let coming = inked.indices.filter { inked[$0] > 0 && inked[$0] < 1 }
                    // (The same line of type as the rest is in, so it cannot
                    // stand anywhere but where it stood.)
                    ForEach(voices, id: \.value[0]) { voice, parts in
                        BookLineText(line: line, font: font, scale: scale, space: page.space, tight: tight,
                                     shown: line.parts.indices.map(parts.contains), italic: italic).equatable()
                            .foregroundStyle(ink.opacity(0.94))
                            .modifier(BookVoicedWord(voice: voice, time: time, scale: scale))
                            .offset(x: place.x, y: place.y)
                    }
                    ForEach(coming, id: \.self) { index in
                        let lyric = line.parts[index].lyric
                        BookBurningWord(part: line.parts[index], progress: inked[index], coming: true,
                                        seed: (lyric?.row ?? 0) &* 97 &+ (lyric?.index ?? index), scale: scale, ascent: page.metrics.ascent,
                                        word: BookLineText(line: line, font: font, scale: scale, space: page.space, tight: tight,
                                                           shown: BookLineText.only(index, of: line), italic: italic, exact: true).equatable().foregroundStyle(ink.opacity(0.94)))
                            .offset(x: place.x, y: place.y)
                    }
                    // (In the line's own type, as the word being sung is: set
                    // apart, it stood up to a pixel off its place and hopped
                    // back as it came to rest. Its frame is the word's.)
                    ForEach(acts, id: \.value[0].part) { voice, parts in
                        let accent = parts[0].accent, indices = parts.map(\.part)
                        let left = indices.map { line.parts[$0].x }.min() ?? 0, right = indices.map { line.parts[$0].maxX }.max() ?? 0
                        let corner = CGPoint(x: whole(place.x + CGFloat(left) * scale), y: whole(place.y))
                        if let action = accent.action {
                            BookLineText(line: line, font: font, scale: scale, space: page.space, tight: tight,
                                         shown: line.parts.indices.map(indices.contains), alone: true, exact: !action.movesLetters).equatable()
                                .foregroundStyle(ink.opacity(0.94))
                                .livelyLetters()
                                .offset(x: place.x - corner.x, y: place.y - corner.y)
                                .frame(width: CGFloat(right - left) * scale, alignment: .topLeading)
                                .modifier(WordActionEffect(action: action, elapsed: time - voice.lowerBound, size: scale, glow: ink,
                                                           hold: voice.upperBound - voice.lowerBound, gentle: accent.gentle, start: voice.lowerBound,
                                                           rightToLeft: accent.rightToLeft, share: accent.share * BookPageView.actionShare(action)))
                                .environment(\.lyricActionOnPaper, true)
                                .offset(x: corner.x, y: corner.y)
                        }
                    }
                    ForEach(Array(strokes.filter { $0.line == number }.enumerated()), id: \.offset) { _, stroke in
                        let mark = page.marks[stroke.row] ?? BookHighlight.Mark(colour: 0)
                        let pastels = look.pastels.isEmpty ? [BookHighlight.yellow] : look.pastels
                        let duet = BookHighlight.duet(pastels)
                        let slot = mark.voice.map { $0 == .duet ? duet.second : duet.first } ?? mark.colour
                        let pen = pastels[slot % pastels.count]
                        // Sung together: the second pass in the other singer's colour.
                        let second = mark.voice == .both ? Perceptual.color(pastels[duet.second % pastels.count]) : nil
                        let way = annotated ? mark.annotated : .init(kind: mark.kind, double: mark.double)
                        let kind = mode == .word ? .band : way.kind
                        let high = way.reading && readings[stroke.row]?.isEmpty == false
                        HighlighterStroke(stroke: stroke, scale: scale, origin: lineOrigin,
                                          colour: Perceptual.color(BookHighlight.ink(pen, kind: kind)),
                                          band: high ? (min(band.top, BookReading.bandTop), band.bottom) : band,
                                          kind: kind, double: way.double && (mode == .line || second != nil),
                                          second: second, place: CGPoint(x: line.x, y: 0))
                            .opacity(level)
                    }
                }
            }
            ForEach(shownGlosses, id: \.row) { gloss in
                ZStack(alignment: .topLeading) {
                    // Grey, and never marked: it is there to be looked up.
                    BookSmallType(text: gloss.text, reveal: gloss.reveal(at: time), strength: BookGloss.inked * level,
                                  font: BookMetrics.book.swiftUIFont(size: scale * CGFloat(gloss.size), italic: true))
                        .offset(x: CGFloat(gloss.x) * scale, y: screenY(gloss.baseline) - CGFloat(BookMetrics.book.ascent * gloss.size) * scale)
                }
            }
            ForEach(rows.sorted(), id: \.self) { row in
                if page.place(row: row) != nil {
                    ForEach(Array((readings[row] ?? []).enumerated()), id: \.offset) { _, note in
                        BookReadingNote(note: note, time: time, level: level, scale: scale)
                            .offset(x: CGFloat(note.x) * scale,
                                    y: screenY(note.baseline) - CGFloat(BookMetrics.book.ascent * note.size) * scale)
                    }
                }
            }
            }
            // (Moved as a picture: an offset is worked into the place of every line on it.)
            .transformEffect(CGAffineTransform(translationX: origin.x, y: origin.y))
            .modifier(StageFrame(width: stageSize.width, height: height))
            .modifier(BookVeil(fading: fading, origin: origin, scale: scale, leading: page.metrics.leading,
                               // (Pulled back, the camera shows more of the sheet than the stage.)
                               margin: SteadyEffect.stepped(max(stageSize.width, stageSize.height) * (1 / max(zoom, 0.05) - 1) / 2 + scale * 3, by: 256)))
            .opacity(bare ? 0 : 1)
            }
            if let colophon = page.intro(at: time), page.introduces(at: time) {
                // All of the stage but a margin, the camera on it.
                let seen = BookPage.Colophon.zoom, margin = min(stageSize.width, stageSize.height) / seen * 0.07
                let wide = stageSize.width / seen - margin * 2, tall = stageSize.height / seen - margin * 2
                BookTitlePage(page: page, colophon: colophon, time: time, size: CGSize(width: wide, height: tall), scale: scale,
                                metrics: page.metrics, cover: cover, coverLevel: coverLevel)
                    .offset(x: origin.x + CGFloat(colophon.centre) * scale - wide / 2, y: origin.y + screenY(colophon.middle) - tall / 2
                            + stageSize.height * (0.5 - BookCamera.focusHeight) / seen)
            }
        }
        .modifier(StageFrame(width: stageSize.width, height: height))
    }
}

/// The lines of the page that stand as they were printed, put together once
/// and not again until one more is seen. Each of forty lines looked through
/// anew in every frame, for nothing, was most of what the page cost.
private struct BookStillLines: View, Equatable {
    struct Item: Equatable, Identifiable {
        let id: String
        let line: BookPage.Line
        let place: CGPoint
    }
    let items: [Item]
    let font: Font
    let italic: Font
    let scale: CGFloat
    let space: Double
    let tight: Bool

    var body: some View {
        // (A stack of its own: compared as one, they were laid under each other.)
        ZStack(alignment: .topLeading) {
            ForEach(items) { item in
                BookLineText(line: item.line, font: font, scale: scale, space: space, tight: tight, italic: italic).equatable()
                    .foregroundStyle(BookSheet.ink.opacity(0.94))
                    .offset(x: item.place.x, y: item.place.y)
            }
        }
    }
}

private struct BookExactType: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *), on {
            content.textRenderer(BookVoiceRenderer(up: 0))
        } else {
            content
        }
    }
}

/// One line of type, justified as the page set it: one run of text whose
/// spaces are widened to the page's positions.
///
/// Compared before it is built: most of a page is prose that never changes,
/// and putting forty lines of it together from their words in every frame
/// was most of what Book cost.
private struct BookLineText: View, Equatable {
    let line: BookPage.Line
    let font: Font
    let scale: CGFloat
    let space: Double
    /// Set close up (Japanese, Chinese): the face's pair kerning between
    /// one part and the next is overridden, as the parts were measured apart.
    var tight = false
    /// Which parts are drawn (by index); the rest keep their places, unseen.
    var shown: [Bool]? = nil
    /// The face's italic, for backing vocals (`BookPage.Lyric.backing`).
    var italic: Font? = nil
    /// Only the parts drawn are an action's to move.
    var alone = false
    /// Set letter by letter as measured, as a word is while it moves
    /// (`BookVoiceRenderer`): where a point is one pixel, plain type has each
    /// letter moved to a whole one, and a word hopped as it began and ended.
    var exact = false
    /// A backing vocal's strength.
    static let backingStrength = 0.5

    /// (Where the line is on the page is not in its text: a line moves with
    /// the camera and stays as it is.)
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.scale == b.scale && a.space == b.space && a.tight == b.tight && a.shown == b.shown && a.alone == b.alone && a.exact == b.exact
            && a.line.parts == b.line.parts && a.font == b.font && a.italic == b.italic
    }

    /// `shown` for one part alone.
    static func only(_ index: Int, of line: BookPage.Line) -> [Bool] { line.parts.indices.map { $0 == index } }

    var body: some View {
        var text = Text("")
        let parts = line.parts
        for (index, part) in parts.enumerated() {
            let visible = shown?[index] ?? true
            let backing = part.lyric?.backing == true
            func styled(_ string: String, kern: CGFloat? = nil) -> Text {
                func face(_ text: Text) -> Text { backing ? text.font(italic ?? font) : text }
                let piece = face(Text(string))
                let set = kern.map { piece.kerning($0) } ?? piece
                if !visible { return alone ? set.foregroundColor(.clear).livelyStill() : set.foregroundColor(.clear) }
                return backing ? set.foregroundColor(BookSheet.ink.opacity(Self.backingStrength)) : set
            }
            // The room before the next part: a widened space, or for parts
            // set close up (syllables; Japanese and Chinese, spread to the
            // measure) kerning after this part's last character.
            let next = index + 1 < parts.count ? parts[index + 1] : nil
            let gap = next.map { $0.x - part.maxX } ?? 0
            if let next, !next.spaced, abs(gap) > 0.001 || tight, let last = part.text.last {
                // (A kerning of exactly 0 is dropped as if none were set.)
                let kern = CGFloat(gap) * scale
                text = text + styled(String(part.text.dropLast()))
                    + styled(String(last), kern: abs(kern) < 0.001 ? 0.001 : kern)
            } else {
                text = text + styled(part.text)
            }
            if let next, next.spaced {
                let gap = Text(" ").kerning(CGFloat(gap - space) * scale)
                text = text + (alone ? gap.livelyStill() : gap)
            }
        }
        return text.font(font)
            .modifier(BookExactType(on: exact))
            .fixedSize()
            .offset(x: CGFloat(line.parts.first?.x ?? 0) * scale)
    }
}

/// The page's words burning off for the song's introduction, back after it,
/// and off as the song ends: every place in its own time, as a word of a
/// lyric comes in. One shader over the lot
/// (`wlBookVeil`); set as type, a letter at a time, it made every frame of
/// the fade take twice as long.
private struct BookVeil: ViewModifier {
    let fading: BookFading?
    let origin: CGPoint
    let scale: CGFloat
    let leading: Double
    let margin: CGFloat

    func body(content: Content) -> some View {
        content
            .steadyForShader(margin: margin, film: .white)
            .colorEffect(ShaderLibrary.wlBookVeil(.float2(origin), .float(scale), .float(leading), .float(fading?.since ?? 0),
                                                  .float(fading?.spread ?? 1), .float(fading?.soak ?? 1), .float(fading?.coming == true ? 1 : 0),
                                                  BookBurn.current.shape, BookBurn.current.colour),
                         isEnabled: fading != nil)
    }
}

/// The song's title, set as a chapter opening.
private struct BookTitle: View {
    let title: String
    let chapter: String?
    let page: BookPage
    let scale: CGFloat

    var body: some View {
        let width = CGFloat(page.metrics.column) * scale
        VStack(spacing: scale * 0.5) {
            if let chapter {
                Text(chapter).font(page.metrics.swiftUIFont(size: scale * 0.8)).kerning(scale * 0.2).opacity(0.75)
            }
            Text(title).font(page.metrics.swiftUIFont(size: scale * 1.45, italic: true))
                .multilineTextAlignment(.center)
            Rectangle().frame(width: scale * 1.6, height: max(1, scale * 0.04)).opacity(0.5)
                .padding(.top, scale * 0.35)
        }
        .frame(width: width)
        .offset(y: CGFloat(page.titleBaseline - 1.9) * scale)
    }
}

/// A highlighter stroke: a chisel tip's flat band with slightly uneven
/// edges, a hand that rises or falls a little along the line, and ink that
/// pools at the edges. Drawn over the type in multiply, so the type stays
/// black and two strokes darken where they overlap.
private struct HighlighterStroke: View {
    let stroke: BookHighlight.Stroke
    let scale: CGFloat
    let origin: CGPoint
    let colour: Color
    /// The band over the face's letters (`BookMetrics.band`).
    var band: (top: Double, bottom: Double) = (-0.8, 0.22)
    var kind: BookHighlight.Mark.Kind = .band
    var double = false
    /// The second pass's colour, when it is another pen's.
    var second: Color? = nil
    /// Where the stroke's own line starts on the sheet (ems).
    var place = CGPoint.zero

    var body: some View {
        if kind == .wave {
            Self.wave(stroke, scale: scale, origin: origin)
                .stroke(colour, style: StrokeStyle(lineWidth: 0.055 * scale, lineCap: .round, lineJoin: .round))
                .opacity(0.8 * stroke.opacity)
                .blendMode(.multiply)
                .allowsHitTesting(false)
        } else if kind == .underline {
            // A pen: darker, the same colour family, thin and a little uneven.
            Self.path(stroke, scale: scale, origin: origin, top: 0.13, bottom: 0.2)
                .fill(colour)
                .opacity(0.85 * 0.9 * stroke.opacity)
                .blendMode(.multiply)
                .allowsHitTesting(false)
        } else {
            band(passes)
        }
    }

    /// A pen's wavy line under the words, no two waves quite alike.
    static func wave(_ stroke: BookHighlight.Stroke, scale: CGFloat, origin: CGPoint) -> Path {
        let phase = BookRandom.first(stroke.seed) * 40
        func point(_ x: Double) -> CGPoint {
            let u = x - stroke.from
            let swing = 0.045 * (1 + 0.35 * BookCamera.wander(u * 0.9 + phase, 11))
            let y = stroke.baseline + 0.2 + swing * sin(u * 2 * .pi / 0.46 + 0.7 * BookCamera.wander(u * 0.6 + phase, 12))
            return CGPoint(x: origin.x + CGFloat(x) * scale, y: origin.y + CGFloat(y) * scale)
        }
        var path = Path()
        path.move(to: point(stroke.from))
        for x in stride(from: stroke.from + 0.04, to: stroke.to, by: 0.04) { path.addLine(to: point(x)) }
        path.addLine(to: point(max(stroke.from + 0.01, stroke.to)))
        return path
    }

    /// One pass of the felt tip: its stroke, its ink, how strongly.
    private struct Pass { let stroke: BookHighlight.Stroke; let top: Double; let bottom: Double; let colour: Color; let strength: Double }

    private var passes: [Pass] {
        let middle = (band.top + band.bottom) / 2
        var passes = [Pass(stroke: stroke, top: band.top, bottom: second == nil ? band.bottom : middle + 0.02, colour: colour, strength: 1)]
        if let second {
            // Sung together: the top half in one singer's pen, the bottom
            // in the other's, meeting along the middle.
            passes.append(Pass(stroke: Self.again(stroke, from: stroke.from), top: middle, bottom: band.bottom, colour: second, strength: 1))
        } else if double {
            // The second pass, a touch lower and starting later.
            passes.append(Pass(stroke: Self.again(stroke), top: band.top + 0.14, bottom: band.bottom + 0.08, colour: colour, strength: 0.5))
        }
        return passes
    }

    /// Real highlighter ink on paper (`wlBookInk`): a dye that light goes
    /// through, so more of it is deeper and truer in colour, not greyer. It
    /// settles into the paper's own grain, pools at the stroke's rim and
    /// where the chisel tip came down and lifted, streaks along with the
    /// felt's fibres, and is wet and deeper just behind the pen.
    private func band(_ passes: [Pass]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(passes.enumerated()), id: \.offset) { _, pass in
                let stroke = pass.stroke
                let box = CGRect(x: origin.x + CGFloat(stroke.from - 0.3) * scale, y: origin.y + CGFloat(stroke.baseline + pass.top - 0.2) * scale,
                                 width: max(1, CGFloat(stroke.to - stroke.from + 0.6) * scale), height: CGFloat(pass.bottom - pass.top + 0.4) * scale)
                Rectangle()
                    .fill(ShaderLibrary.wlBookInk(
                        // The sheet's ems at the box's corner: the paper's grain is laid out in them.
                        .float2(stroke.from - 0.3 + place.x, stroke.baseline + pass.top - 0.2), .float(scale),
                        .float4(stroke.from + place.x, stroke.to + place.x, stroke.baseline + pass.top, stroke.baseline + pass.bottom),
                        .float4(Double(abs(stroke.seed) % 4093) * 0.37, stroke.finished ? 1 : 0, (stroke.dry ?? stroke.to) + place.x, pass.strength),
                        .color(pass.colour), .image(BookPaper.scan ?? Image(systemName: "circle")), .float(BookPaper.tile)))
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
                    .blendMode(.multiply)
            }
        }
        .opacity(stroke.opacity)
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }

    /// A second pass over `stroke`: its own wobble, starting a little later.
    static func again(_ stroke: BookHighlight.Stroke, from: Double? = nil) -> BookHighlight.Stroke {
        var again = stroke
        again.seed = stroke.seed &+ 77
        again.from = from ?? min(stroke.to, stroke.from + 0.25)
        return again
    }

    /// The pen's band from `top` to `bottom` ems about the baseline.
    /// Without `ends`, a plain band from its start to the pen (a streak).
    static func path(_ stroke: BookHighlight.Stroke, scale: CGFloat, origin: CGPoint,
                     top bandTop: Double = -0.8, bottom bandBottom: Double = 0.22, ends: Bool = true) -> Path {
        var random = BookRandom(seed: stroke.seed)
        let slope = (random.unit() - 0.5) * 0.012
        // The hand pivots at the wrist: the stroke rises a little and comes
        // down again over a long line (fixed to the page, not the length).
        let arc = (0.4 + random.unit() * 0.6) * 0.0007
        let lift = (random.unit() - 0.5) * 0.08
        let phases = (0..<4).map { _ in random.unit() * 2 * Double.pi }
        let top = stroke.baseline + bandTop + lift
        let bottom = stroke.baseline + bandBottom + lift
        let length = max(0.001, stroke.to - stroke.from)
        func edge(_ x: Double, _ side: Int) -> Double {
            let u = x - stroke.from
            return slope * u - arc * u * (14 - u)
                + 0.022 * sin(u * 1.7 + phases[side])
                + 0.012 * sin(u * 5.3 + phases[side + 2])
                // The paper's fibres take the ink up unevenly.
                + 0.006 * sin(u * 17.3 + phases[side] * 3) + 0.004 * sin(u * 41.9 + phases[side + 2] * 5)
        }
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: origin.x + CGFloat(x) * scale, y: origin.y + CGFloat(y) * scale)
        }
        // The chisel tip is cut at a slant; the start is a little rounder.
        let slant = ends ? min(0.16, length * 0.4) : 0
        let steps = max(2, Int(length * 14))
        var path = Path()
        path.move(to: point(stroke.from + slant, top + edge(stroke.from, 0)))
        for i in 1...steps {
            let x = stroke.from + slant + (length - slant) * Double(i) / Double(steps)
            path.addLine(to: point(x, top + edge(x, 0)))
        }
        let tipBottom = stroke.to - (stroke.finished ? slant * 0.3 : 0) + (stroke.finished ? 0 : -slant * 0.1)
        path.addQuadCurve(to: point(tipBottom - slant, bottom + edge(stroke.to, 1)),
                          control: point(stroke.to + 0.03, (top + bottom) / 2 + edge(stroke.to, 1)))
        for i in stride(from: steps, through: 0, by: -1) {
            let x = stroke.from + (tipBottom - slant - stroke.from) * Double(i) / Double(steps)
            path.addLine(to: point(x, bottom + edge(x, 1)))
        }
        path.addQuadCurve(to: point(stroke.from + slant, top + edge(stroke.from, 0)),
                          control: point(stroke.from - 0.05, (top + bottom) / 2))
        path.closeSubpath()
        return path
    }
}

/// Whether a Book page covers the lyric stage, handed up to the wallpaper:
/// under the paper nothing of it can be seen, so it is paused and hidden
/// until Book leaves.
struct BookCoversWallpaper: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Whether lyrics are drawn in the top of the screen, handed up to the
/// wallpaper: what covers macOS's band behind the menu bar has only the
/// wallpaper's picture in it, and must stay off them.
struct LyricsReachTop: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// The paper: warm, with the mottling, fibres and grain of a real sheet. In
/// the page's own coordinates, so it travels with the type.
struct BookPaper: View {
    let origin: CGPoint
    let scale: CGFloat
    /// How the sheet it lies under is moved on the stage. The paper itself
    /// stays put, the size of the stage, and its grain is moved in the shader:
    /// moved as a view it was a new size in every frame (`steadyForShader`).
    var frame = CGAffineTransform.identity
    /// How the page leans back from the camera: the paper with its type.
    var lean = BookLean(focusY: 0, centreX: 0, tilt: 0, distance: 1)
    /// The smear of the camera's travel (`BookLens.motion`).
    var motion: CGSize = .zero
    /// The lens the page is seen through (`BookLens`): the paper's grain goes
    /// soft with the type, but gently, so no sharp strip of it rides along.
    var focusY: CGFloat = 0
    var band: CGFloat = 0
    var rate: CGFloat = 0
    var softest: CGFloat = 0
    static let colour = Color(red: 0.957, green: 0.932, blue: 0.874)
    /// A scan of real paper (ambientCG Paper001, CC0), its grain stretched
    /// 16× about mid-grey; nil if it is missing from the bundle.
    static let scan: Image? = Bundle.main.url(forResource: "BookPaper", withExtension: "jpg")
        .flatMap(NSImage.init(contentsOf:)).map { Image(nsImage: $0) }
    /// The same, soft, softer, and the clouds of the pulp, side by side for
    /// `wlBookPaper` (made by Tools/book-paper.swift).
    static let layers: Image? = Bundle.main.url(forResource: "BookPaperLayers", withExtension: "jpg")
        .flatMap(NSImage.init(contentsOf:)).map { Image(nsImage: $0) }
    /// How many ems across the clouds are before they are mirrored.
    static let cloudTile: Float = 45
    /// One tile of the scan, in ems, and how strongly its grain shows
    /// (1/16 would be the sheet's own; a little more reads on a screen).
    static let tile: Float = 14
    static let grain: Float = 0.22

    var body: some View {
        let back = frame.inverted()
        Rectangle()
            .fill(Self.colour)
            .colorEffect(ShaderLibrary.wlBookPaper(.float2(origin), .float(scale),
                                                   .float4(back.a, back.b, back.c, back.d), .float2(back.tx, back.ty), lean.argument,
                                                   .float4(focusY, band, rate, softest), .float2(motion),
                                                   .image(Self.layers ?? Image(systemName: "circle")), .float2(Self.tile, Self.cloudTile),
                                                   .float(Self.layers == nil ? 0 : Self.grain)),
                         isEnabled: Self.layers != nil)
    }
}

/// A leaf of a book never lies flat: long shallow bends that catch the
/// light, going by with the page.
private struct BookBends: View {
    let centre: CGPoint
    /// How much of the page is in view across, in ems.
    let width: Double

    /// How the leaf stands at `x`: towards the light (over 0) or away.
    static func bend(_ x: Double) -> Double { 0.6 * sin(x * 0.17 + 0.8) + 0.4 * sin(x * 0.39 + 2.0) }

    var body: some View {
        LinearGradient(stops: (0...28).map { step -> Gradient.Stop in
            let part = Double(step) / 28
            let bend = Self.bend(Double(centre.x) + (part - 0.5) * width + Double(centre.y) * 0.16)
            let colour = bend > 0 ? Color(red: 1, green: 0.98, blue: 0.93).opacity(bend * 0.15)
                : Color(red: 0.36, green: 0.27, blue: 0.17).opacity(-bend * 0.13)
            return Gradient.Stop(color: colour, location: part)
        }, startPoint: UnitPoint(x: 0, y: 0.44), endPoint: UnitPoint(x: 1, y: 0.56))
    }
}

/// The light in the room: brighter where the lamp is, falling off to the
/// frame's edges, as a photograph of a page catches it. In the frame's own
/// coordinates; it moves only a little.
private struct BookLight: View {
    let stageSize: CGSize
    let time: Double

    var body: some View {
        let drift = 0.03 * sin(2 * Double.pi * time / 53)
        ZStack {
            RadialGradient(colors: [Color(white: 1), Color(red: 0.93, green: 0.92, blue: 0.9), Color(red: 0.74, green: 0.72, blue: 0.7)],
                           center: UnitPoint(x: 0.36 + drift, y: 0.3),
                           startRadius: 0, endRadius: max(stageSize.width, stageSize.height) * 0.95)
                .blendMode(.multiply)
            // A warm lamp.
            RadialGradient(colors: [Color(red: 1, green: 0.93, blue: 0.82).opacity(0.18), .clear],
                           center: UnitPoint(x: 0.3 + drift, y: 0.2), startRadius: 0,
                           endRadius: max(stageSize.width, stageSize.height) * 0.6)
                .blendMode(.softLight)
        }
    }
}

/// The camera, on the finished sheet (`wlBookLens`): its zoom, sway, turn
/// and the page's lean, and the depth of field, as a lens draws it: each
/// point spread over a disc that grows with its distance from the line in
/// focus.
///
/// The type is set at one size and stays so. Zoomed as type, every letter on
/// the page was cut afresh from its outline in every frame, as the hand that
/// holds the camera is never quite still: most of what Book cost.
struct BookLens: ViewModifier {
    let frame: CGAffineTransform
    let lean: BookLean
    /// The page's top, and the way from line to line, in points.
    let rows: (origin: CGFloat, leading: CGFloat)
    let stage: CGSize
    /// A pixel of the display, in points.
    let pixel: CGFloat
    let focusY: CGFloat
    let band: CGFloat
    let rate: CGFloat
    let near: CGFloat
    let softest: CGFloat
    /// The smear of the camera's travel, in points.
    var motion: CGSize = .zero
    /// How long the shutter is open: half a frame at 30 fps.
    static let shutter = 1.0 / 60
    /// The longest smear, in ems of the type on screen.
    static let longest = 2.2

    /// How far, at most, a point on the stage is from where it is on the sheet.
    static func reach(back: CGAffineTransform, lean: BookLean, stage: CGSize) -> CGSize {
        var reach = CGSize.zero
        for corner in [CGPoint.zero, CGPoint(x: stage.width, y: 0), CGPoint(x: 0, y: stage.height), CGPoint(x: stage.width, y: stage.height)] {
            let from = lean.flat(corner.applying(back))
            reach.width = max(reach.width, abs(from.x - corner.x))
            reach.height = max(reach.height, abs(from.y - corner.y))
        }
        return reach
    }

    /// How far `wlBookSettle` looks about it: a pixel and a half, and between
    /// the lens's samples along a long smear, which are 17 pixels apart at
    /// most. The same whether the camera moves or not, so that the surface
    /// under it keeps its size (`SteadyEffect`).
    static func settling(pixel: CGFloat) -> CGSize {
        let reach = max(2, (9 * pixel).rounded(.up))
        return CGSize(width: reach, height: reach)
    }

    func body(content: Content) -> some View {
        let back = frame.inverted(), away = Self.reach(back: back, lean: lean, stage: stage)
        // (In steps, so the surface under it keeps its size.)
        let reach = CGSize(width: SteadyEffect.stepped(away.width + softest + abs(motion.width) / 2 + 4),
                           height: SteadyEffect.stepped(away.height + softest + abs(motion.height) / 2 + 4))
        // Grouped, before and after: the blend the sheet is laid on the paper
        // with otherwise reaches in to every letter on it, which nearly
        // doubled what the page asked of the graphics chip.
        content.compositingGroup().steadyForShader(margin: max(reach.width, reach.height), film: BookPaper.colour)
            .layerEffect(ShaderLibrary.wlBookLens(.float(focusY), .float(band), .float(rate), .float(rate * near), .float(softest), .float2(motion),
                                                  .float4(back.a, back.b, back.c, back.d), .float3(back.tx, back.ty, pixel),
                                                  lean.argument,
                                                  .float2(rows.origin, max(rows.leading, 1)), .float2(stage)),
                         maxSampleOffset: reach)
            .layerEffect(ShaderLibrary.wlBookSettle(.float(focusY), .float(band), .float(rate), .float(rate * near), .float(softest),
                                                    .float2(motion), .float(pixel)),
                         maxSampleOffset: Self.settling(pixel: pixel), isEnabled: rate > 0)
            .compositingGroup()
    }
}
