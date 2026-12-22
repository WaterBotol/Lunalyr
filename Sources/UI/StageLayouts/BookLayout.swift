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
    func swiftUIFont(size: CGFloat, italic: Bool = false) -> Font { Font(font(size: size, italic: italic)) }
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
        /// A word of the song's title kept in the prose (`KeptTitle`), not
        /// of a line: the title's own words are `backing` for the italic.
        var kept: Bool { row < 0 }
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
    }

    var lines: [Line]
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
    /// Where the title comes in the prose, in order (`Lyric.row` -1, -2 …).
    var keptTitles: [KeptTitle] = []
    /// Where each line's lifted backing vocals are (`liftBacking`), by
    /// the song's line: kept in frame with the line they belong to.
    var lifts: [Int: CGRect] = [:]

    /// Prose standing in for one lyric's run on a line of type, justified
    /// to its width, in the line's own coordinates.
    struct Cover: Equatable {
        var row: Int
        var parts: [Part]
    }

    /// Where the camera waits in the song's breaks, on prose alone.
    var rests: [Rest] = []
    /// How each sung line is marked, by line of the song.
    var marks: [Int: BookHighlight.Mark] = [:]
    /// The song's credits, set apart in the wall.
    var colophon: Colophon?

    /// The song's credits as a book sets its colophon: a block of its own
    /// in the prose, centred under an asterism, each credit's role in small
    /// capitals over the names. Where the camera waits before the singing
    /// starts, or, when the singing starts at once, after it ends; each
    /// credit is inked in as the camera gets there.
    struct Colophon: Equatable {
        struct Credit: Equatable {
            /// "Produced by", or nil when the credit has no role apart.
            var role: String?
            var names: String
            /// Its role's baseline and its names'.
            var roleBaseline: Double
            var baseline: Double
            var start: Double
        }
        var credits: [Credit]
        /// The block's middle across, and the asterism's baseline.
        var centre: Double
        var top: Double
        var width: Double
        /// When the asterism is inked.
        var start: Double
        /// The song's introduction: its title (in the italic, at a size
        /// that fits the column) and artist over the credits, a rule
        /// between; without either, an asterism heads the credits alone.
        var title: Heading? = nil
        var artist: Heading? = nil
        var rule: Heading? = nil
        /// What the app's title card shows besides, set as a book's title
        /// page sets it: the album under the artist, in the italic; the
        /// title's reading pencilled under it; the cover printed above the
        /// title (`Plate`).
        var album: Heading? = nil
        var reading: Heading? = nil
        var plate: Plate? = nil
        /// Its height, top to the last line's foot (ems).
        var height = 0.0
        /// When the page's words start fading out for it, and (before the
        /// singing) when they start fading back for the first line.
        var hide = 0.0
        var back: Double? = nil

        /// Each word of the page fades as a word of a lyric inks in
        /// (`BookInk.letter`, in a way of its own), starting up to
        /// `spread` seconds after the first; all gone in `pageGone`.
        static let spread = 0.8
        static var pageGone: Double { spread + BookInk.soak }
        /// The introduction fades out this long before the page comes back.
        static let leaving = 0.5

        /// Whether the page's words are fading or gone at `time`.
        func veiled(at time: Double) -> Bool { time > hide && (back.map { time < $0 + Self.pageGone } ?? true) }
        /// Whether the page is bare at `time` but for the introduction.
        func bare(at time: Double) -> Bool { time >= hide + Self.pageGone && (back.map { time < $0 } ?? true) }

        /// How strongly letter `index` of `count` of the page's word `word`
        /// (any number that tells it apart) shows at `time`.
        func shown(_ index: Int, of count: Int, word: Int, at time: Double) -> Double {
            let mixed = UInt64(bitPattern: Int64(word)) &* 0x9E37_79B9_7F4A_7C15
            let jitter = Double((mixed >> 33) % 1000) / 1000
            let fades = BookInk.Fade.allCases.filter { !$0.vertical }
            let fade = fades[Int((mixed >> 17) % UInt64(fades.count))]
            if let back, time >= back {
                return BookInk.letter(index, of: count, progress: (time - back - jitter * Self.spread) / BookInk.soak, fade: fade)
            }
            return 1 - BookInk.letter(index, of: count, progress: (time - hide - jitter * Self.spread) / BookInk.soak, fade: fade)
        }

        /// How much of the page shows at `time`, all told (0...1), for what
        /// is not drawn a letter at a time (highlighters, pencil notes).
        func level(at time: Double) -> Double {
            if let back, time >= back { return min(1, max(0, (time - back) / Self.pageGone)) }
            return 1 - min(1, max(0, (time - hide) / Self.pageGone))
        }

        /// How far the introduction's own words have come in, as the page
        /// comes back: fading out again, last letters first.
        func leaving(at time: Double) -> Double {
            guard let back else { return 1 }
            return 1 - min(1, max(0, (time - back + Self.leaving) / Self.leaving))
        }

        struct Heading: Equatable {
            var text: String
            var baseline: Double
            var start: Double
            var size = 1.0
        }

        /// The album cover, printed on the page above the title: a square
        /// `side` ems across from `top`, coming in with the title.
        struct Plate: Equatable {
            var top: Double
            var side: Double
            var start: Double
        }

        /// The cover's side and the room under it (ems).
        static let plateSide = 3.8
        static let plateGap = 1.1
        /// The album, in the italic, a little smaller than the artist.
        static let albumSize = 0.72
        /// The title's reading, pencilled (`BookReading.size` of the type).
        static let readingSize = 0.42

        /// The title's size, and the most of the column it may take.
        static let titleSize = 1.45
        static let titleWidth = 0.86
        /// The artist, in letter-spaced small capitals.
        static let artistSize = 0.74

        /// Seconds before the first line's move the song must open with
        /// for the introduction to be read there (else it comes at the end).
        /// (The page fading out, the introduction coming in and being
        /// read, fading again, and the page coming back.)
        static func reading(credits: Int, headed: Bool) -> Double {
            0.3 + 2 * pageGone + BookInk.soak * 1.6 + 1.0 + leaving + (headed ? 1.35 : 0.3) + 0.3 * Double(credits)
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

        /// Lines of type each credit takes: its role over its names.
        static let roleGap = 1.0
        static let creditGap = 2.3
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
        /// The size (ems) the camera frames whole there (the introduction).
        var fit: CGSize? = nil
        /// How long after a line it sets off (seconds).
        static let after = 0.3
    }

    var width: Double { metrics.column + 2 * metrics.margin }
    func place(row: Int) -> Place? { places.first { $0.row == row } }
    func keptTitle(_ word: Lyric) -> KeptTitle? {
        word.kept && keptTitles.indices.contains(-word.row - 1) ? keptTitles[-word.row - 1] : nil
    }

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
            return wall(song, glue: glue, seed: seed, metrics: metrics, measure: measure, title: title, artist: artist, credits: credits,
                        titlePage: titlePage)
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
                across = side * (start - last.start < BookWall.follow ? 0.5 : 1) * (BookWall.slant.lowerBound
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
                guard let firstChunk = holding.first?.offset,
                      holding.flatMap({ $0.element.parts }).filter({ $0.lyric?.row == row }).count
                        == sung.reduce(0, { $0 + $1.pieces.filter { $0.lyric != nil }.count }) else { continue }
                let placed = holding.map { (spec.anchor + $0.offset, $0.element) }
                // Under the last, the two together no wider than a close-up
                // shows; after a break, its middle near where the drift lands.
                let sungParts = placed[0].1.parts.filter { $0.lyric?.row == row }
                // The row is set across to put it where the slant, or the drift, has it.
                let left = wall.left(spec.anchor + firstChunk)
                let middle = left + ((sungParts.first?.x ?? 0) + (sungParts.last?.maxX ?? 0)) / 2
                spec.shift = (drift.map { Double($0.to.x) } ?? last.map { Double($0.frame.midX) + across } ?? middle) - middle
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
        var rests = rests(places, seed: seed, drifts: drifts)
        let colophon = Self.colophon(credits, title: title, artist: artist, titlePage: titlePage, wall: &wall, rests: &rests,
                                     places: places)
        var page = BookPage(lines: lines, title: nil, chapter: nil, metrics: metrics, space: measure.space,
                            places: places, height: 0, wall: wall, rests: rests)
        page.colophon = colophon
        page.marks = BookHighlight.marks(page, seed: seed, voices: BookHighlight.voices(of: song))
        if titlePage.kept, let title {
            keepTitle(title, artist: artist, on: &page, seed: seed, language: language, measure: measure)
        }
        page.covers = covers(page.lines, language: language, measure: measure, seed: seed)
        for place in places {
            for (number, line) in lines.enumerated() where !place.lines.contains(number) {
                for part in line.parts where part.lyric?.row == place.row {
                    let rect = CGRect(x: line.x + part.x, y: line.baseline - inkTop, width: part.width, height: inkTop + inkBottom)
                    page.lifts[place.row] = page.lifts[place.row].map { $0.union(rect) } ?? rect
                }
            }
        }
        return page
    }

    /// The title's words, and its artist's, as units of type, and what
    /// closes the sentence; the artist left off, then the title cut short,
    /// to fit `KeptTitle.width`.
    static func keptUnits(title: String, artist: String?, row: Int, language: BookLanguage, measure: BookMeasure) -> [BookWall.Unit] {
        let space = measure.space
        func split(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
        var name = split(title)
        let ends: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]
        func wide(_ words: [String], italic: Bool) -> Double {
            words.reduce(0) { $0 + (italic ? measure.italic.width($1) : measure.width($1)) + space }
        }
        while wide(name, italic: true) > KeptTitle.width, name.count > 1 {
            name.removeLast()
            name[name.count - 1] = name[name.count - 1].trimmingCharacters(in: .punctuationCharacters) + "…"
        }
        while wide(name, italic: true) > KeptTitle.width, let only = name.first, only.count > 2 { name = [String(only.dropLast(2)) + "…"] }
        guard !name.isEmpty else { return [] }
        var by = split(artist ?? "")
        if !by.isEmpty, language == .english { by.insert("by", at: 0) }
        if wide(name, italic: true) + wide(by, italic: false) > KeptTitle.width { by = [] }
        if !by.isEmpty, let last = name.last?.last, !ends.contains(last) { name[name.count - 1] += language.spaced ? "," : "、" }
        var words = name.map { ($0, true) } + by.map { ($0, false) }
        // Its stop closes the prose it comes in over, too.
        var stop = language.spaced ? "." : "。"
        if let last = words.last?.0.last, ends.contains(last), words[words.count - 1].0.count > 1 {
            stop = String(last)
            words[words.count - 1].0.removeLast()
        }
        return words.enumerated().map { index, word in
            BookWall.Unit(pieces: [.init(text: word.0, lyric: Lyric(row: row, index: index, start: 0, end: 0, backing: word.1))], spaced: true)
        } + [BookWall.Unit(pieces: [.init(text: stop, lyric: nil)], spaced: false, hangs: true)]
    }

    /// Sets the title into the prose wherever the camera will be all song
    /// (`KeptTitle`): on a row free of lyrics just under the line, there
    /// until the camera is `KeptTitle.rows` away; through a break, on the
    /// rows the drift comes to, so one is always passing.
    static func keepTitle(_ title: String, artist: String?, on page: inout BookPage, seed: Int, language: BookLanguage, measure: BookMeasure) {
        guard var wall = page.wall, !page.places.isEmpty else { return }
        let metrics = page.metrics, leading = metrics.leading
        let stage = CGSize(width: 1728, height: 1117)
        let em = BookCamera.typeSize(stage: stage, framing: .closeUp)
        let view = CGSize(width: stage.width / em, height: stage.height / em)
        let lift = (inkTop - inkBottom) / 2
        // Where the camera is going, and when it sets off.
        var ways: [(t: Double, to: CGPoint, drifts: Bool)] = page.places.map {
            ($0.start - BookCamera.lead, BookCamera.at(max($0.start + 0.4, min($0.end, $0.start + 1.5)), page: page, view: view, drift: false).centre, false)
        }
        for rest in page.rests where rest.roam != nil {
            let next = page.places.first { $0.start > rest.set }?.start ?? rest.set + 30
            for t in stride(from: max(0, rest.set), to: next - BookCamera.lead - 0.4, by: 0.4) {
                ways.append((t, BookCamera.at(t, page: page, view: view, drift: false).centre, true))
            }
        }
        ways.sort { $0.t < $1.t }
        var random = BookRandom(seed: seed &* 17 &+ 5)
        var spot: (row: Int, from: Double, to: Double)?
        for way in ways {
            // Not while the introduction has the page.
            if page.colophon?.bare(at: way.t + 1) == true { continue }
            let row = (Double(way.to.y) + lift) / leading, x = Double(way.to.x)
            if let spot {
                let off = Double(spot.row) - row
                let inside = spot.from > x - KeptTitle.reach && spot.to < x + KeptTitle.reach
                if way.drifts ? off > -4 : abs(off) <= KeptTitle.rows && inside { continue }
            }
            let id = -(page.keptTitles.count + 1)
            let units = keptUnits(title: title, artist: artist, row: id, language: language, measure: measure)
            guard !units.isEmpty else { return }
            let near = Int(row.rounded())
            let rows = (way.drifts ? [5, 6, 4, 7] : [1, -1, 2, -2, 3]).map { near + $0 }.filter { wall.rows[$0] == nil }
            var best: (row: Int, spec: BookWall.Row, lines: [(chunk: Int, line: Line)], score: Double, from: Double, to: Double)?
            for (order, y) in rows.enumerated() {
                for attempt in 0..<48 {
                    var spec = BookWall.Row(anchor: Int(floor(x / wall.pitch)) - attempt % 2, seed: Int(random.next() >> 2),
                                            skip: random.int(9), extra: attempt % 3 == 1, lead: nil, lyric: units)
                    let (right, _) = BookWall.set(spec, metrics: metrics, measure: measure, right: 3, left: 0)
                    let holding = right.enumerated().filter { $0.element.parts.contains { $0.lyric?.row == id } }
                    let own = holding.flatMap { offset, line in
                        line.parts.filter { $0.lyric?.row == id }.map { (from: wall.left(spec.anchor + offset) + $0.x,
                                                                         to: wall.left(spec.anchor + offset) + $0.maxX) }
                    }
                    guard own.count == units.count - 1, var from = own.first?.from, var to = own.last?.to else { continue }
                    // About under the line, a little either way.
                    spec.shift = x + (random.unit() - 0.5) * 3 - (from + to) / 2
                    from += spec.shift; to += spec.shift
                    let hangs = holding.contains { ($0.element.parts.last?.maxX ?? 0) > metrics.column + 0.01 }
                    let score = Double(order) * 3 + (holding.count > 1 ? 2 : 0) + (hangs ? 2.5 : 0)
                    guard from > x - KeptTitle.reach, to < x + KeptTitle.reach, score < best?.score ?? .infinity else { continue }
                    best = (y, spec, holding.map { (spec.anchor + $0.offset, $0.element) }, score, from, to)
                    if score < 2 { break }
                }
                if let best, best.score < Double(order + 1) * 3 { break }
            }
            // (Nowhere by this line: it stays where it was.)
            guard let best else { continue }
            wall.rows[best.row] = best.spec
            if !page.keptTitles.isEmpty { page.keptTitles[page.keptTitles.count - 1].end = way.t }
            page.keptTitles.append(KeptTitle(lines: best.lines.indices.map { page.lines.count + $0 }, start: way.t, end: .infinity))
            for (chunk, line) in best.lines {
                var line = line
                line.x = wall.left(chunk, row: best.row)
                line.baseline = wall.baseline(best.row)
                page.lines.append(line)
                wall.kept.insert(BookWall.Cell(x: chunk, y: best.row))
            }
            spot = (best.row, best.from, best.to)
        }
        page.wall = wall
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
        let parts = lead.flatMap { chunk, line in line.parts.map { (wall.left(chunk, row: cell.y) + $0.x, $0.maxX + wall.left(chunk, row: cell.y), $0.lyric) } }
            .filter { $0.2?.row == row }
        let after = parts.first { ($0.2?.index ?? 0) > first }?.0 ?? (parts.last.map { $0.1 + measure.space } ?? wall.left(cell.x, row: cell.y))
        // Kept within the lead's width, so the camera on the lead has them too.
        let width = chorus.enumerated().reduce(0.0) { sum, unit in
            sum + unit.element.pieces.reduce(0) { $0 + measure.width($1.text, lyric: $1.lyric) } + (unit.offset > 0 && unit.element.spaced ? measure.space : 0)
        }
        let target = max(parts.first?.0 ?? after, min(after, (parts.last?.1 ?? after) - width))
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

    /// The song's title in the book's own prose while the camera is by it:
    /// "Half Past Nine, by The Harbour Lights.", the title in the italic
    /// and underlined in pencil. Its words ink into the prose as a lyric's
    /// do, and turn back into it as the title comes in nearer the next line,
    /// so there is only ever the one.
    struct KeptTitle: Equatable {
        /// The typeset lines it is on: one, or two where it runs across
        /// from one block of the wall to the next.
        var lines: [Int]
        var start: Double
        var end: Double

        /// How far word `index` of it has inked in at `time`.
        func progress(_ index: Int, at time: Double) -> Double {
            let come = (time - start - 0.06 * Double(index)) / BookInk.soak
            let gone = (time - end - 0.03 * Double(index)) / BookInk.soak
            return min(1, max(0, min(come, 1 - gone)))
        }

        /// The rows either side of the camera's a title is read in: past
        /// them it comes in again, nearer.
        static let rows = 2.4
        /// The most of a close-up it may take across, in ems, and how far
        /// its ends may be from the middle.
        static let width = 17.0
        static let reach = 11.5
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
        /// The title stays all song (Song title › Whole song): in the
        /// prose by each line (`KeptTitle`).
        var kept = false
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
        let rest = rests[index]
        let leading = wall.metrics.leading
        let column = wall.metrics.column
        // The title at a size that fits the column.
        let titleSize = title.map { title in
            let wide = BookMeasure(metrics: wall.metrics, italic: true).width(title)
            return min(Colophon.titleSize, column * Colophon.titleWidth / max(wide, 0.01))
        } ?? Colophon.titleSize
        // Laid out from its top (0), then moved into place.
        var y = 0.0
        var titleBaseline: Double?, artistBaseline: Double?, ruleY: Double?
        var readingBaseline: Double?, albumBaseline: Double?
        // The cover first, then the title under it.
        if plated { y = Colophon.plateSide + Colophon.plateGap }
        if title != nil { titleBaseline = y + titleSize * 0.95; y = titleBaseline! + 0.4 }
        if reading != nil, let below = titleBaseline { readingBaseline = below + 0.72; y = readingBaseline! + 0.3 }
        if artist != nil { artistBaseline = y + (title == nil ? 0.8 : 1.0); y = artistBaseline! }
        if album != nil { albumBaseline = y + (artist == nil ? 1.0 : 0.95); y = albumBaseline! }
        if headed, !split.isEmpty { ruleY = y + 1.0; y += 2.2 } else if !headed { y = 1.6 }
        var credited: [(role: String?, names: String, roleBaseline: Double, baseline: Double)] = []
        for credit in split {
            let roleBaseline = y
            if credit.role != nil { y += Colophon.roleGap }
            credited.append((credit.role, credit.names, roleBaseline, y))
            y += Colophon.creditGap
        }
        let height = (split.isEmpty ? y : y - Colophon.creditGap) + 0.5
        let rows = Int(ceil(height / leading)) + 1
        // Over the first line, or under the last, its column the one across from it.
        let near = opening ? first : last
        let chunk = Int(floor(Double(near.frame.midX) / wall.pitch))
        let firstRow = Int(round(Double(first.frame.maxY) / leading)), lastRow = Int(round(Double(last.frame.maxY) / leading))
        var top = opening ? firstRow - 4 - rows : lastRow + 3
        var cells: [BookWall.Cell] { (top - 1...top + rows + 1).map { BookWall.Cell(x: chunk, y: $0) } }
        // Over no lyric (they fade with the page, but it reads clearer
        // there): moved on up (or down) the wall clear of them.
        var tries = 0
        while !cells.allSatisfy({ !wall.kept.contains($0) }) {
            guard tries < 80 else { return nil }
            top += opening ? -1 : 1; tries += 1
        }
        let origin = wall.baseline(top)
        // As the camera comes to rest there, every word of the page fades
        // out; on the bare page the title comes in, then the artist and one
        // credit after another. Before the singing all are in and read in
        // time to fade again, and the page comes back for the first line;
        // at the end they come close together, as the track may stop soon
        // after, and stay.
        // (At the end, fading as the camera sets off for it.)
        let hide = opening ? 0.3 : rest.set + BookCamera.move * 0.2
        let back = opening ? first.start - BookCamera.lead - Colophon.pageGone : nil
        let arrive = hide + Colophon.pageGone
        var at = arrive
        let heading = { (text: String, baseline: Double?, size: Double) -> Colophon.Heading? in
            guard let baseline else { return nil }
            defer { at += opening ? 0.45 : 0.35 }
            return Colophon.Heading(text: text, baseline: origin + baseline, start: at, size: size)
        }
        // The cover comes in with the title, its reading just after it, and
        // the album just after the artist: no later than the credits came
        // without them, so the song needs no longer an opening for them.
        let plate = plated ? Colophon.Plate(top: origin, side: Colophon.plateSide, start: at) : nil
        let read = reading.flatMap { text in readingBaseline.map {
            Colophon.Heading(text: text, baseline: origin + $0, start: at + 0.2, size: Colophon.readingSize) } }
        let titled = title.flatMap { heading($0, titleBaseline, titleSize) }
        let named = artist.flatMap { heading($0, artistBaseline, Colophon.artistSize) }
        let albumAt = named.map { $0.start + 0.2 } ?? at
        let albumed = album.flatMap { text in albumBaseline.map {
            Colophon.Heading(text: text, baseline: origin + $0, start: albumAt, size: Colophon.albumSize) } }
        let ruled = heading("", ruleY, 1)
        let room = back.map { $0 - Colophon.leaving - 1.0 - BookInk.soak * 1.6 - at } ?? 0
        let stagger = opening ? min(0.8, max(0.15, room / Double(max(1, split.count - 1)))) : 0.25
        let out = credited.enumerated().map { k, credit in
            Colophon.Credit(role: credit.role, names: credit.names, roleBaseline: origin + credit.roleBaseline,
                            baseline: origin + credit.baseline, start: at + (headed ? 0 : 0.2) + stagger * Double(k))
        }
        let centre = wall.left(chunk) + column / 2
        rests[index].centre = CGPoint(x: centre, y: origin + height / 2 - BookPage.inkTop / 2)
        rests[index].fit = CGSize(width: column, height: height + 1)
        // The camera comes to rest on it, to read it.
        rests[index].roam = nil
        return Colophon(credits: out, centre: centre, top: origin, width: column, start: arrive,
                        title: titled, artist: named, rule: ruled, album: albumed, reading: read, plate: plate,
                        height: height, hide: hide, back: back)
    }

    /// A break long enough to leave the lyrics for: the app's own (between
    /// phrases, `LyricPhraseRuns.breakGap`), with time to get there, wait
    /// a moment, and come back for the next line.
    static let restGap = max(LyricPhraseRuns.breakGap, 3.2)

    /// Where the camera waits in each break: off in the prose, well clear
    /// of every lyric's line (a screen and more either way).
    static func rests(_ places: [Place], seed: Int, drifts: [Int: BookCamera.Roam] = [:]) -> [Rest] {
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
        var found: [Int: (lines: [Int], minX: Double, maxX: Double, top: Double, bottom: Double, start: Double, end: Double)] = [:]
        // A line with lead words is framed on them; its backing vocals
        // (lifted to the line above, `liftBacking`) count only for its time.
        let led = Set(lines.flatMap { $0.parts.compactMap { $0.lyric.flatMap { $0.backing ? nil : $0.row } } })
        for (number, line) in lines.enumerated() {
            for part in line.parts {
                guard let lyric = part.lyric else { continue }
                var entry = found[lyric.row] ?? ([], .infinity, -.infinity, .infinity, -.infinity, .infinity, -.infinity)
                defer { found[lyric.row] = entry }
                entry.start = min(entry.start, lyric.start)
                entry.end = max(entry.end, lyric.end)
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
                  start: song.indices.contains(row) ? min(entry.start, song[row].start) : entry.start, end: entry.end)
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
        kind == .underline ? Perceptual.clipped(OKLab(l: 0.52, chroma: min(0.14, colour.chroma * 1.3), hue: colour.hue)) : colour
    }

    /// Each sung line's mark: a highlighter from the set, the same for a
    /// line each time it comes back (a chorus keeps its colour), never the
    /// same as the line before; mostly a band over the whole height of the
    /// type, now and then a pen underline, or a band gone over twice.
    static func marks(_ page: BookPage, seed: Int, voices: [Int: LyricsFetcher.Line.Part] = [:]) -> [Int: Mark] {
        var marks: [Int: Mark] = [:]
        var last: Int?
        for place in page.places {
            // A duet: the colour says who sings, so every line is a band.
            if let voice = voices[place.row] {
                marks[place.row] = Mark(colour: 0, kind: .band, double: voice == .both, voice: voice)
                continue
            }
            let text = place.lines.flatMap { page.lines[$0].parts.filter { $0.lyric?.row == place.row }.map(\.text) }
                .joined(separator: " ").lowercased()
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
            marks[place.row] = Mark(colour: colour, kind: kind, double: kind == .band && random.unit() < 0.25)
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
/// into its gap in the prose just ahead of being sung, a letter at a time,
/// in a quick wave along the line. The pencilled translation and readings
/// are written in the same way.
enum BookInk {
    /// How long a word takes to soak in, in seconds.
    static let soak = 0.7

    /// 0...1: how far a word of the lyric has inked in at `time`. The line
    /// starts a little before it is sung, a word after the word before; a
    /// word is always fully in by the time it is sung.
    static func progress(_ lyric: BookPage.Lyric, place: BookPage.Place, time: Double) -> Double {
        let from = min(lyric.start - soak - 0.05, place.start - 0.4 + 0.07 * Double(lyric.index))
        return min(1, max(0, (time - from) / soak))
    }

    /// Where a word's ink comes in from. Each word of a sung line takes its
    /// own (`fade(row:index:)`), no two side by side the same.
    enum Fade: CaseIterable {
        case fromLeft, fromRight, fromMiddle, fromEnds, scattered, fromTop, fromBottom
        /// Whether it comes in across the word's height, not letter by letter.
        var vertical: Bool { self == .fromTop || self == .fromBottom }
    }

    static func fade(row: Int, index: Int) -> Fade {
        let all = Fade.allCases
        // Three steps on round seven: never the same as the word before.
        return all[(abs(row) * 5 + index * 3) % all.count]
    }

    /// 0...1: how far letter `index` of `count` has come in when its word is
    /// `progress` of the way in: one after another in the order its `fade`
    /// gives, each fading up over a few letters' time. Across the height,
    /// every letter at once (the word's mask does the rest).
    static func letter(_ index: Int, of count: Int, progress: Double, fade: Fade = .fromLeft) -> Double {
        if fade.vertical { return smooth(progress / 0.12) }
        guard count > 1 else { return smooth(progress) }
        // Each letter's own fade, as a share of the word's.
        let share = max(0.22, min(0.6, 2.4 / Double(count)))
        let along = Double(index) / Double(count - 1)
        let order: Double
        switch fade {
        case .fromLeft, .fromTop, .fromBottom: order = along
        case .fromRight: order = 1 - along
        case .fromMiddle: order = abs(along - 0.5) * 2
        case .fromEnds: order = 1 - abs(along - 0.5) * 2
        case .scattered:
            // A fixed shuffle of the letters.
            let ranks = (0..<count).sorted { (($0 * 7919 + 13) % 101, $0) < (($1 * 7919 + 13) % 101, $1) }
            order = Double(ranks.firstIndex(of: index) ?? index) / Double(count - 1)
        }
        return smooth((progress - order * (1 - share)) / share)
    }

    /// How strongly each word of stand-in prose still shows (0...1): it
    /// fades as the lyric words it stands over ink in, gone by the time
    /// they are a little over half in.
    static func covered(_ cover: BookPage.Cover, line: BookPage.Line, inked: [Double]) -> [Double] {
        let lyric = line.parts.indices.filter { line.parts[$0].lyric?.row == cover.row }
        return cover.parts.map { part in
            let under = lyric.filter { line.parts[$0].x < part.maxX && line.parts[$0].maxX > part.x }
            let progress = (under.isEmpty ? lyric : under).map { inked[$0] }.max() ?? 1
            return 1 - smooth(progress / 0.55)
        }
    }

    /// How far down (from the top) or up (from the bottom) a word coming in
    /// across its height shows, as the stops of its mask.
    static func sweep(_ progress: Double) -> (solid: Double, clear: Double) {
        let soft = 0.35
        let edge = progress * (1 + soft) - soft
        return (max(0, edge), min(1, max(0, edge + soft)))
    }

    private static func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}

// MARK: - Readings

/// Romanised readings of the lyrics, pencilled small under the words as
/// a reader would write them into a book: each word's under that word,
/// written in just before the line is sung.
enum BookReading {
    /// A sung line's readings as Book sets its words: one per word (empty
    /// where there is none, or where a phrase's reading sits on its first
    /// word), or one for the whole line when it cannot be split by word.
    enum Line: Equatable {
        case words([String])
        case whole(String)
    }

    /// The pencil, and its size against the type.
    static let face = "Noteworthy-Light"
    static let size = 0.4
    /// Its baseline under the lyric's, in ems: in the gap between the lines.
    static let drop = 0.58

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

    /// A reading on the page: where its baseline starts, in ems, and when
    /// it is written in.
    struct Note: Equatable {
        var text: String
        var x: Double
        var baseline: Double
        var start: Double
    }

    /// Where a line's readings go: each under the middle of its word, moved
    /// right where it would run into the one before.
    static func notes(_ reading: Line, row: Int, page: BookPage, width: (String) -> Double) -> [Note] {
        guard let place = page.place(row: row) else { return [] }
        let parts = place.lines.flatMap { number in
            page.lines[number].parts.compactMap { part in part.lyric?.row == row ? (page.lines[number], part) : nil }
        }
        guard let first = parts.first else { return [] }
        let gap = page.space * 0.6
        switch reading {
        case .whole(let text):
            return [Note(text: text, x: first.0.x + first.1.x, baseline: first.0.baseline + drop, start: place.start)]
        case .words(let texts):
            var notes: [Note] = []
            var end = -Double.infinity
            var lastBaseline = Double.nan
            for (line, part) in parts {
                guard let lyric = part.lyric, texts.indices.contains(lyric.index) else { continue }
                // A word of glued syllables is read once, under its first.
                let text = texts[lyric.index]
                guard !text.isEmpty else { continue }
                if line.baseline != lastBaseline { end = -Double.infinity; lastBaseline = line.baseline }
                let wide = width(text)
                let x = max(line.x + part.x + part.width / 2 - wide / 2, end + gap)
                notes.append(Note(text: text, x: x, baseline: line.baseline + drop, start: lyric.start))
                end = x + wide
            }
            return notes
        }
    }

    /// A reading's width in ems of the type.
    static func width(_ text: String) -> Double {
        let font = CTFontCreateWithName(face as CFString, 100, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CTLineGetTypographicBounds(line, nil, nil, nil) / 100 * size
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
    static let slant = 6.5...9.0
    static let stray = 20.0
    /// How much of the next line the camera shows from the last: its
    /// opening words (`BookCamera.showing`).
    static let opening = 10.0

    /// The lines of type in a rectangle of the wall, in ems.
    func cells(in rect: CGRect) -> [Cell] {
        let y0 = Int(floor((Double(rect.minY) - BookPage.inkBottom) / metrics.leading))
        let y1 = Int(ceil((Double(rect.maxY) + BookPage.inkTop) / metrics.leading))
        guard Double(rect.width) / pitch < 40, y1 - y0 < 400 else { return [] }
        return (y0...y1).flatMap { y in
            let shift = rows[y]?.shift ?? 0
            return (Int(floor((Double(rect.minX) - shift) / pitch))...Int(floor((Double(rect.maxX) - shift) / pitch))).map { Cell(x: $0, y: y) }
        }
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
        let key = "\(seed):\(cell.y):\(spec.seed):\(spec.anchor):\(metrics.language.rawValue):\(metrics.face):\(metrics.column)"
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
    private var rows: [String: (right: [BookPage.Line], left: [BookPage.Line])] = [:]
    private let measureLock = NSLock()
    private var measures: [String: BookMeasure] = [:]

    /// Line `k` of a row from its anchor (negative: before it), setting
    /// more of the row when it is first reached.
    func line(_ key: String, at k: Int,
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
                   drift: Bool = true, shake: Double = 1, roams: Bool = true) -> BookCamera {
        let places = page.places
        guard let first = places.first else {
            return clamped(BookCamera(centre: CGPoint(x: page.metrics.column / 2, y: 0), zoom: 1), page: page, view: view)
        }
        let stops = self.stops(page, view: view, framing: framing)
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
        let hand = self.hand(time, shake: shake)
        camera.centre.x += hand.x
        camera.centre.y += hand.y
        camera.zoom *= hand.zoom
        camera.roll += hand.roll
        // The lens hunts a little around the line.
        camera.focus += 0.05 * wander(time * 0.21, 10)
        return camera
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
        let reach = half(camera.zoom)
        camera.centre.x = CGFloat(min(max(Double(camera.centre.x), to - reach), from + reach))
        // Down (or up): within the frame under (or over) the focus height.
        let below = Double(frame.maxY) - Double(camera.centre.y) + margin
        let above = Double(camera.centre.y) - Double(frame.minY) + margin
        let height = Double(view.height) * (1 - 2 * edge)
        if below * camera.zoom > (1 - focusHeight) * height { camera.zoom = max(0.3, (1 - focusHeight) * height / below) }
        if above * camera.zoom > focusHeight * height { camera.zoom = max(0.3, focusHeight * height / above) }
        return camera
    }

    static func stops(_ page: BookPage, view: CGSize, framing: Framing) -> [Stop] {
        var previous: BookPage.Place?
        var stopCamera: BookCamera?
        let places = page.places
        var stops = places.indices.map { index -> Stop in
            let place = places[index]
            var camera = target(place, page: page, view: view, framing: framing)
            camera.focus = Double(place.frame.midY)
            if framing == .closeUp, page.wall != nil {
                let next = index + 1 < places.count && places[index + 1].start - place.end < BookPage.restGap ? places[index + 1] : nil
                let lifted = page.lifts[place.row]
                if next != nil || lifted != nil {
                    camera = showing(next, on: lifted.map { $0.union(place.frame) } ?? place.frame, from: camera, view: view)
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
            if let previous, stop.set < previous.end + hold {
                let late = min(previous.end + hold, max(stop.set, place.start + 0.3)) - stop.set
                stop.set += late
                stop.span = max(stop.span < move ? quickest : shortest, stop.span - late)
            }
            previous = place
            stopCamera = camera
            return stop
        }
        guard framing == .closeUp else { return stops }
        stops += page.rests.map { rest in
            Stop(set: rest.set, focus: rest.set + 0.6,
                 camera: BookCamera(centre: rest.centre, zoom: rest.fit.map {
                     min(1, Double(view.width) * 0.86 / Double($0.width), Double(view.height) * 0.78 / Double($0.height))
                 } ?? 1, focus: Double(rest.centre.y)), roam: rest.roam)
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
        return stops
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
            let wander = 2 * Self.pace / turn * (j.j1 * (cos(from) - cos(now)) + j.j3 / 3 * (cos(3 * from) - cos(3 * now)))
            let on = Self.pace * (j.j0 * gone + (2 * j.j2 / 2 * (sin(2 * now) - sin(2 * from)) + 2 * j.j4 / 4 * (sin(4 * now) - sin(4 * from))) / turn)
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
        let v = 0.5 * (2 * p1 + (p2 - p0) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f2 + (3 * p1 - p0 - 3 * p2 + p3) * f3)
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
        let near = max(0, 1 - abs(y - (intro.top + intro.height / 2)) / max(intro.height, 1))
        return near * near * (3 - 2 * near) * intro.height * 0.6
    }

    /// Action words move at this share of their strength on the page: the
    /// type is set close, and a word at full size runs into its neighbours.
    static let actionShare = 0.6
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
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let em = BookCamera.typeSize(stage: stageSize, framing: framing, scale: scale, column: page.metrics.column)
        let view = CGSize(width: stageSize.width / em, height: stageSize.height / em)
        // The type is set at one size and the camera's zoom, the hand and
        // the roll move the whole picture at once, so no word ever shifts
        // against its neighbours.
        let camera = BookCamera.at(time, page: page, view: view, framing: framing, drift: false, roams: !reduceMotion)
        let hand = reduceMotion || framing == .paragraph ? BookCamera.Hand() : BookCamera.hand(time, shake: look.shake)
        let zoom = CGFloat(camera.zoom * hand.zoom)
        let scale = em * zoom
        let handShift = CGSize(width: -CGFloat(hand.x) * scale, height: -CGFloat(hand.y) * scale)
        // The camera's travel while the shutter is open, smeared along as a
        // photograph of a fast pan smears it, up to `BookLens.longest` ems.
        let before = BookCamera.at(time - BookLens.shutter, page: page, view: view, framing: framing, drift: false,
                                   roams: !reduceMotion)
        let travel = CGSize(width: (camera.centre.x - before.centre.x) * scale, height: (camera.centre.y - before.centre.y) * scale)
        let length = hypot(travel.width, travel.height), longest = CGFloat(BookLens.longest) * scale
        let motion = reduceMotion || framing == .paragraph || length < 0.5 ? CGSize.zero
            : CGSize(width: travel.width * min(1, longest / length), height: travel.height * min(1, longest / length))
        let tilt = framing == .paragraph ? 0 : look.tilt
        let pivot = stageSize.height * BookCamera.focusHeight
        // The line in focus on screen: where the lean puts it, then the zoom and the hand.
        let lean = BookLean(focusY: pivot, centreX: stageSize.width / 2, tilt: tilt, distance: stageSize.height * 1.3)
        let hunt = reduceMotion ? 0 : 0.05 * BookCamera.wander(time * 0.21, 10)
        let unleaned = pivot + CGFloat(camera.focus + hunt - Double(camera.centre.y)) * em
        let focusY = pivot + (unleaned + lean.shift(at: unleaned) - pivot) * zoom + handShift.height
        let anchor = UnitPoint(x: 0.5, y: BookCamera.focusHeight)
        // The sheet is drawn on whole pixels, every line moved by the same
        // whole number of them, and the rest of the camera's travel moves
        // the whole picture at once: each line placed on its own snapped to
        // the pixels at its own moment, and lines stepped against each
        // other as the camera slowed.
        let grid = 1 / max(displayScale, 1)
        let raw = CGPoint(x: stageSize.width / 2 - camera.centre.x * em, y: stageSize.height * BookCamera.focusHeight - camera.centre.y * em)
        let nudge = CGSize(width: raw.x - (raw.x / grid).rounded() * grid, height: raw.y - (raw.y / grid).rounded() * grid)
        // One transform for the zoom, the hand and the roll: separate
        // scale, offset and rotation effects are each snapped to whole
        // pixels, so a slow sway moved in jolts of a pixel.
        let frame = BookCamera.frame(zoom: zoom, shift: CGSize(width: handShift.width + nudge.width * zoom,
                                                               height: handShift.height + nudge.height * zoom),
                                     roll: camera.roll + hand.roll,
                                     about: CGPoint(x: stageSize.width * anchor.x, y: stageSize.height * anchor.y))
        ZStack {
            BookPaper.colour
            // The paper under the type, not through the depth of field: its
            // grain sharp only in the band in focus read as a shiny strip
            // riding along with the camera.
            ZStack(alignment: .topLeading) {
                BookPaper(origin: CGPoint(x: stageSize.width / 2 - camera.centre.x * em - nudge.width,
                                          y: stageSize.height * BookCamera.focusHeight - camera.centre.y * em - nudge.height),
                          scale: em, cover: max(stageSize.width, stageSize.height) * (1 / max(zoom, 0.05) - 1) / 2 + em * 3)
            }
            .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
            .transformEffect(frame)
            // The verse as a paragraph is all in focus, and seen from above.
            let softness = framing == .paragraph ? 0 : look.softness
            // On the song's introduction the focus opens out to hold all of it.
            let opened = page.colophon.map { BookPageView.focusOpened(by: $0, at: Double(camera.centre.y)) } ?? 0
            BookSheet(page: page, time: time, stageSize: stageSize, em: em, camera: camera, zoom: zoom, framing: framing,
                      look: look, translations: translations, readings: readings, actions: actions, tilt: tilt, nudge: nudge,
                      paper: false, cover: cover, coverLevel: coverLevel)
                .transformEffect(frame)
                .compositingGroup()
                .modifier(BookLens(focusY: focusY, band: CGFloat(look.focusBand + opened) * scale, rate: CGFloat(softness),
                                   near: CGFloat(look.near), softest: CGFloat(look.softest) * scale,
                                   motion: motion, still: softness <= 0 && motion == .zero))
            BookLight(stageSize: stageSize, time: reduceMotion ? 0 : time)
                .allowsHitTesting(false)
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .clipped()
    }
}

/// The page leaning back from the camera, as a book on a table does: each
/// line of type smaller and closer to the next the further up the page it
/// is. Drawn line by line (no 3D transform), so it is the same in the app
/// and in a still.
struct BookLean: Equatable {
    var focusY: CGFloat
    var centreX: CGFloat
    /// Degrees.
    var tilt: Double
    /// The camera's distance from the page, in points.
    var distance: CGFloat

    /// How much smaller (or larger) something at screen height `y` is drawn.
    func scale(at y: CGFloat) -> CGFloat {
        let lean = CGFloat(sin(tilt * .pi / 180))
        return 1 / max(0.2, 1 + (focusY - y) * lean / max(distance, 1))
    }

    /// Where something drawn at `y` lands, measured from `y`.
    func shift(at y: CGFloat) -> CGFloat {
        focusY + (y - focusY) * CGFloat(cos(tilt * .pi / 180)) * scale(at: y) - y
    }
}

private struct Leaning: ViewModifier {
    let lean: BookLean
    let y: CGFloat
    let stage: CGSize

    func body(content: Content) -> some View {
        content
            .frame(width: stage.width, height: stage.height, alignment: .topLeading)
            .scaleEffect(lean.scale(at: y), anchor: UnitPoint(x: lean.centreX / max(stage.width, 1), y: y / max(stage.height, 1)))
            .offset(y: lean.shift(at: y))
    }
}

/// The paper, the type and the highlighter, framed by the camera.
private struct BookSheet: View {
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
    let translations: [Int: String]
    let readings: [Int: BookReading.Line]
    let actions: [Int: [Int: WordAccent]]
    let tilt: Double
    /// The part of the camera's travel the view moves the whole sheet by
    /// (less than a pixel), so the sheet itself sits on whole pixels.
    var nudge: CGSize = .zero
    /// Whether the sheet draws its own paper under the type.
    var paper = true
    /// The introduction's printed cover, and how far a late one has faded in.
    var cover: NSImage? = nil
    var coverLevel = 1.0

    var body: some View {
        // Set at the layout's size: the view zooms the whole sheet.
        let scale = em
        let origin = CGPoint(x: stageSize.width / 2 - camera.centre.x * scale - nudge.width,
                             y: stageSize.height * BookCamera.focusHeight - camera.centre.y * scale - nudge.height)
        let lean = BookLean(focusY: stageSize.height * BookCamera.focusHeight, centreX: stageSize.width / 2,
                            tilt: tilt, distance: stageSize.height * 1.3)
        // Lines on screen at the zoom, with room for the lean, the hand and the roll.
        let seen = Double(scale * max(zoom, 0.05))
        let reach = Double(stageSize.height) / seen + 1.5
        let across = Double(stageSize.width) / seen * 0.62 + 1.5
        let inView = { (line: BookPage.Line) -> Bool in
            abs(line.baseline - camera.centre.y) < reach * 0.95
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
        let band = page.metrics.band
        // The song's introduction: every word of the page fading out a
        // letter at a time for it, gone while it is read, and back after.
        let intro = page.colophon.flatMap { $0.veiled(at: time) ? $0 : nil }
        let bare = intro?.bare(at: time) == true
        let level = intro?.level(at: time) ?? 1
        let veil = { (line: BookPage.Line) -> ((Int, Int, Int) -> Double)? in
            guard let intro else { return nil }
            let row = Int((line.baseline * 4).rounded())
            return { part, letter, count in
                let x = Int(((line.x + (line.parts.indices.contains(part) ? line.parts[part].x : 0)) * 4).rounded())
                return intro.shown(letter, of: count, word: row &* 1_000_003 &+ x, at: time)
            }
        }
        let screenY = { (y: Double) -> CGFloat in origin.y + CGFloat(y) * scale }
        ZStack(alignment: .topLeading) {
            if paper {
                BookPaper(origin: origin, scale: scale,
                          cover: max(stageSize.width, stageSize.height) * (1 / max(zoom, 0.05) - 1) / 2 + scale * 3)
            }
            if !bare {
            if let title = page.title {
                BookTitle(title: title, chapter: page.chapter, page: page, scale: scale)
                    .foregroundStyle(ink)
                    .opacity(level)
                    .offset(x: origin.x, y: origin.y)
                    .modifier(Leaning(lean: lean, y: screenY(page.titleBaseline), stage: stageSize))
            }
            ForEach(filler, id: \.id) { item in
                BookLineText(line: item.line, font: font, scale: scale, space: page.space, tight: tight, veil: veil(item.line))
                    .foregroundStyle(ink.opacity(0.94))
                    .offset(x: origin.x + CGFloat(item.line.x) * scale,
                            y: screenY(item.line.baseline) - page.metrics.ascent * scale)
                    .modifier(Leaning(lean: lean, y: screenY(item.line.baseline), stage: stageSize))
            }
            ForEach(visible, id: \.self) { number in
                let line = page.lines[number]
                let lineOrigin = CGPoint(x: origin.x + CGFloat(line.x) * scale, y: origin.y)
                // How far each word is inked in (the prose is printed).
                let inked = line.parts.map { part in
                    part.lyric.flatMap { lyric in
                        lyric.kept ? page.keptTitle(lyric)?.progress(lyric.index, at: time)
                            : page.place(row: lyric.row).map { BookInk.progress(lyric, place: $0, time: time) }
                    } ?? 1
                }
                // Action words in motion are drawn on their own, over their places.
                let acting = line.parts.indices.filter { index in
                    guard let lyric = line.parts[index].lyric, !lyric.backing, actions[lyric.row]?[lyric.index]?.action != nil else { return false }
                    return time >= lyric.start - 0.05 && time <= lyric.start + LyricLayer.actionWordSpan
                }
                ZStack(alignment: .topLeading) {
                    // The prose the lyric's place holds until it inks in,
                    // fading out word by word as the lyric's words come.
                    ForEach(Array((page.covers[number] ?? []).enumerated()), id: \.offset) { _, cover in
                        let fades = BookInk.covered(cover, line: line, inked: inked)
                        if fades.contains(where: { $0 > 0.001 }) {
                            let covering = BookPage.Line(parts: cover.parts, baseline: line.baseline, x: line.x)
                            BookLineText(line: covering, font: font,
                                         scale: scale, space: page.space, tight: tight, ink: ink, strengths: { fades[$0] },
                                         veil: veil(covering))
                                .offset(x: lineOrigin.x, y: screenY(line.baseline) - page.metrics.ascent * scale)
                        }
                    }
                    BookLineText(line: line, font: font, scale: scale, space: page.space, tight: tight,
                                 shown: { inked[$0] >= 1 && !acting.contains($0) }, italic: italic, veil: veil(line))
                        .foregroundStyle(ink.opacity(0.94))
                        .offset(x: lineOrigin.x, y: screenY(line.baseline) - page.metrics.ascent * scale)
                    ForEach(inked.indices.filter { inked[$0] > 0 && inked[$0] < 1 }, id: \.self) { index in
                        let count = line.parts[index].text.count
                        let lyric = line.parts[index].lyric
                        let fade = lyric.map { BookInk.fade(row: $0.row, index: $0.index) } ?? .fromLeft
                        let stops = BookInk.sweep(inked[index])
                        BookLineText(line: line, font: font, scale: scale, space: page.space, tight: tight,
                                     letters: { BookInk.letter($0, of: count, progress: inked[index], fade: fade) }, ink: ink,
                                     shown: { $0 == index }, italic: italic, veil: veil(line))
                            .mask {
                                if fade.vertical {
                                    LinearGradient(stops: [.init(color: .white, location: stops.solid),
                                                           .init(color: .white.opacity(0), location: max(stops.clear, stops.solid + 0.001))],
                                                   startPoint: fade == .fromTop ? .top : .bottom,
                                                   endPoint: fade == .fromTop ? .bottom : .top)
                                } else {
                                    Color.white
                                }
                            }
                            .offset(x: lineOrigin.x, y: screenY(line.baseline) - page.metrics.ascent * scale)
                    }
                    if let underline = keptUnderline(line) {
                        PencilLine().trim(from: 0, to: underline.drawn)
                            .stroke(PencilNote.pencil.opacity(0.6 * underline.level * level),
                                    style: StrokeStyle(lineWidth: max(1, scale * 0.05), lineCap: .round))
                            .frame(width: CGFloat(underline.width) * scale, height: scale * 0.12)
                            .offset(x: lineOrigin.x + CGFloat(underline.x) * scale, y: screenY(line.baseline) + scale * 0.15)
                    }
                    ForEach(acting, id: \.self) { index in
                        let part = line.parts[index]
                        if let lyric = part.lyric, let accent = actions[lyric.row]?[lyric.index], let action = accent.action {
                            Text(part.text).font(font).fixedSize()
                                .foregroundStyle(ink.opacity(0.94))
                                .modifier(WordActionEffect(action: action, elapsed: time - lyric.start, size: scale, glow: ink,
                                                           hold: lyric.end - lyric.start, gentle: accent.gentle, start: lyric.start,
                                                           rightToLeft: accent.rightToLeft, share: accent.share * BookPageView.actionShare))
                                .opacity(level)
                                .offset(x: lineOrigin.x + CGFloat(part.x) * scale,
                                        y: screenY(line.baseline) - page.metrics.ascent * scale)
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
                        HighlighterStroke(stroke: stroke, scale: scale, origin: lineOrigin,
                                          colour: Perceptual.color(BookHighlight.ink(pen, kind: mode == .word ? .band : mark.kind)),
                                          band: band,
                                          kind: mode == .word ? .band : mark.kind, double: mark.double && (mode == .line || second != nil),
                                          second: second)
                            .opacity(level)
                    }
                }
                .modifier(Leaning(lean: lean, y: screenY(line.baseline), stage: stageSize))
            }
            ForEach(translationNotes(visible: Set(visible)), id: \.row) { note in
                PencilNote(text: note.text, reveal: note.reveal * level, scale: scale)
                    .offset(x: origin.x + CGFloat(note.x) * scale, y: screenY(note.y))
                    .modifier(Leaning(lean: lean, y: screenY(note.y), stage: stageSize))
            }
            ForEach(Array(readingNotes(rows: rows).enumerated()), id: \.offset) { _, note in
                PencilNote(text: note.text, reveal: note.reveal * level, scale: scale, size: BookReading.size, slant: -0.5)
                    .offset(x: origin.x + CGFloat(note.x) * scale, y: screenY(note.y))
                    .modifier(Leaning(lean: lean, y: screenY(note.y), stage: stageSize))
            }
            }
            if let colophon = page.colophon, abs(colophon.top + colophon.height / 2 - Double(camera.centre.y)) < reach + 20 + colophon.height / 2 {
                if let plate = colophon.plate, let cover {
                    let reveal = colophonReveal(colophon, from: plate.start) * coverLevel
                    if reveal > 0.001 {
                        BookPlate(cover: cover, side: CGFloat(plate.side) * scale, reveal: reveal)
                            .offset(x: origin.x + CGFloat(colophon.centre - plate.side / 2) * scale, y: screenY(plate.top))
                            .modifier(Leaning(lean: lean, y: screenY(plate.top + plate.side / 2), stage: stageSize))
                    }
                }
                if let reading = colophon.reading {
                    let reveal = colophonReveal(colophon, from: reading.start)
                    if reveal > 0 {
                        PencilNote(text: reading.text, reveal: reveal, scale: scale, size: reading.size, slant: -0.5)
                            .frame(width: CGFloat(colophon.width) * scale)
                            .offset(x: origin.x + CGFloat(colophon.centre - colophon.width / 2) * scale,
                                    y: screenY(reading.baseline) - scale * CGFloat(reading.size) * 0.8)
                            .modifier(Leaning(lean: lean, y: screenY(reading.baseline), stage: stageSize))
                    }
                }
                ForEach(Array(colophonLines(colophon).enumerated()), id: \.offset) { _, item in
                    ColophonLine(text: item.text, kind: item.kind, size: item.size, reveal: item.reveal, metrics: page.metrics, scale: scale)
                        .frame(width: CGFloat(colophon.width) * scale)
                        .offset(x: origin.x + CGFloat(colophon.centre - colophon.width / 2) * scale,
                                y: screenY(item.baseline) - (item.kind == .rule ? 0 : page.metrics.ascent * scale * CGFloat(item.size)))
                        .modifier(Leaning(lean: lean, y: screenY(item.baseline), stage: stageSize))
                }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }

    /// The pencil under a title kept in the prose (`BookPage.KeptTitle`):
    /// under its name, not the artist's, drawn along once it is inked in.
    private func keptUnderline(_ line: BookPage.Line) -> (x: Double, width: Double, drawn: CGFloat, level: Double)? {
        let name = line.parts.filter { $0.lyric?.kept == true && $0.lyric?.backing == true }
        guard let first = name.first, let last = name.last, let kept = first.lyric.flatMap(page.keptTitle) else { return nil }
        let drawn = Easing.smoothstep((time - kept.start - BookInk.soak) / 0.5)
        let level = 1 - Easing.smoothstep((time - kept.end) / 0.4)
        guard drawn > 0, level > 0.001 else { return nil }
        // (On into the next block, where the title runs across.)
        let runs = kept.lines.count > 1 && last == line.parts.last && page.lines[kept.lines[0]] == line
        return (first.x, last.maxX - first.x + (runs ? page.space : 0), CGFloat(drawn), level)
    }

    private struct Note { let row: Int; let text: String; let x: Double; let y: Double; let reveal: Double }

    /// How far a part of the introduction that starts at `start` has come
    /// in: a letter at a time, and before the page comes back, out again.
    private func colophonReveal(_ colophon: BookPage.Colophon, from start: Double) -> Double {
        min(colophon.leaving(at: time), min(1, max(0, (time - start) / (BookInk.soak * 1.6))))
    }

    /// The introduction's lines: the title, the artist in small capitals
    /// and a rule (or, without them, an asterism), then each role in small
    /// capitals and its names, each inked in from its time.
    private func colophonLines(_ colophon: BookPage.Colophon)
        -> [(text: String, kind: ColophonLine.Kind, size: Double, baseline: Double, reveal: Double)] {
        func reveal(_ start: Double) -> Double { colophonReveal(colophon, from: start) }
        var lines: [(text: String, kind: ColophonLine.Kind, size: Double, baseline: Double, reveal: Double)] = []
        if let title = colophon.title { lines.append((title.text, .title, title.size, title.baseline, reveal(title.start))) }
        if let artist = colophon.artist { lines.append((artist.text, .artist, artist.size, artist.baseline, reveal(artist.start))) }
        if let album = colophon.album { lines.append((album.text, .album, album.size, album.baseline, reveal(album.start))) }
        if let rule = colophon.rule { lines.append(("", .rule, 1, rule.baseline, reveal(rule.start))) }
        if colophon.title == nil, colophon.artist == nil {
            lines.append(("⁂", .names, 1, colophon.top + 0.3, reveal(colophon.start)))
        }
        for credit in colophon.credits {
            if let role = credit.role { lines.append((role, .role, Double(ColophonLine.roleSize), credit.roleBaseline, reveal(credit.start))) }
            lines.append((credit.names, .names, 1, credit.baseline, reveal(credit.start + (credit.role == nil ? 0 : 0.25))))
        }
        return lines.filter { $0.reveal > 0 }
    }

    /// The readings of the lyrics in view, written in word by word as the
    /// camera arrives, a little ahead of the singing.
    private func readingNotes(rows: Set<Int>) -> [Note] {
        rows.sorted().flatMap { row -> [Note] in
            guard let reading = readings[row], let place = page.place(row: row), time >= place.start - BookCamera.lead else { return [] }
            let notes = BookReading.notes(reading, row: row, page: page, width: BookReading.width)
            return notes.enumerated().map { index, note in
                let from = place.start - BookCamera.lead + 0.2 + 0.08 * Double(index)
                let reveal = min(1, max(0, (time - from) / BookInk.soak))
                // The text view's top: the pencil's ascent above its baseline.
                return Note(row: row, text: note.text, x: note.x, y: note.baseline - BookReading.size * 1.28, reveal: reveal)
            }.filter { $0.reveal > 0 }
        }
    }

    /// Each translation, pencilled small between the lines above its lyric,
    /// soaking in as the line begins.
    private func translationNotes(visible: Set<Int>) -> [Note] {
        translations.compactMap { row, text in
            guard let place = page.place(row: row), let first = place.lines.first, visible.contains(first),
                  time >= place.start - 0.2 else { return nil }
            let x = page.lines[first].x + (page.lines[first].parts.first { $0.lyric?.row == row }?.x ?? 0)
            let reveal = min(1, max(0, (time - place.start + 0.2) / (BookInk.soak * 1.5)))
            return Note(row: row, text: text, x: x + 0.1, y: page.lines[first].baseline - 1.36, reveal: reveal)
        }
    }
}

/// One line of type, justified as the page set it: one run of text whose
/// spaces are widened to the page's positions.
private struct BookLineText: View {
    let line: BookPage.Line
    let font: Font
    let scale: CGFloat
    let space: Double
    /// Set close up (Japanese, Chinese): the face's pair kerning between
    /// one part and the next is overridden, as the parts were measured apart.
    var tight = false
    /// The strength of each letter of the shown part (0...1), as it inks
    /// in, and the ink.
    var letters: ((Int) -> Double)? = nil
    var ink: Color? = nil
    /// Which parts are drawn (by index); the rest keep their places, unseen.
    var shown: ((Int) -> Bool)? = nil
    /// The face's italic, for backing vocals (`BookPage.Lyric.backing`).
    var italic: Font? = nil
    /// Each part's strength (0...1) on top of its ink's, as stand-in prose
    /// fades out (`BookPage.Cover`).
    var strengths: ((Int) -> Double)? = nil
    /// As the page fades for the song's introduction: the strength of
    /// letter (second) of `count` (third) of part (first), on top of all.
    var veil: ((Int, Int, Int) -> Double)? = nil

    /// The ink's strength, and a backing vocal's.
    static let strength = 0.94
    static let backingStrength = 0.5
    var body: some View {
        var text = Text("")
        let parts = line.parts
        for (index, part) in parts.enumerated() {
            let visible = shown.map { $0(index) } ?? true
            let backing = part.lyric?.backing == true
            func styled(_ string: String, kern: CGFloat? = nil, from: Int = 0) -> Text {
                let strength = backing && part.lyric?.kept != true ? Self.backingStrength : Self.strength
                func face(_ text: Text) -> Text { backing ? text.font(italic ?? font) : text }
                let count = part.text.count
                let veiled = veil.map { veil in (0..<string.count).map { veil(index, from + $0, count) } }
                // Inking in: a letter at a time, each in its own strength.
                if visible, let letters, let ink {
                    var run = Text("")
                    for (offset, letter) in string.enumerated() {
                        run = run + face(Text(String(letter)))
                            .foregroundColor(ink.opacity(strength * letters(from + offset) * (veiled?[offset] ?? 1)))
                    }
                    return kern.map { run.kerning($0) } ?? run
                }
                let piece = face(Text(string))
                let set = kern.map { piece.kerning($0) } ?? piece
                if !visible || veiled?.allSatisfy({ $0 < 0.002 }) == true { return set.foregroundColor(.clear) }
                // Fading for the introduction: a letter at a time.
                if let veiled, veiled.contains(where: { $0 < 0.998 }) {
                    let base = (ink ?? BookSheet.ink).opacity(strength * (strengths?(index) ?? 1))
                    var run = Text("")
                    for (offset, letter) in string.enumerated() {
                        run = run + face(Text(String(letter))).foregroundColor(base.opacity(veiled[offset]))
                    }
                    return kern.map { run.kerning($0) } ?? run
                }
                if let strengths { return set.foregroundColor((ink ?? BookSheet.ink).opacity(strength * strengths(index))) }
                return backing ? set.foregroundColor((ink ?? BookSheet.ink).opacity(strength)) : set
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
                    + styled(String(last), kern: abs(kern) < 0.001 ? 0.001 : kern, from: part.text.count - 1)
            } else {
                text = text + styled(part.text)
            }
            if let next, next.spaced {
                text = text + Text(" ").kerning(CGFloat(gap - space) * scale)
            }
        }
        return text.font(font)
            .fixedSize()
            .offset(x: CGFloat(line.parts.first?.x ?? 0) * scale)
    }
}

/// A line of the colophon, centred: a role in letter-spaced small
/// capitals, or names in the book's face; inked in a letter at a time.
private struct ColophonLine: View {
    enum Kind { case title, artist, album, rule, role, names }
    let text: String
    let kind: Kind
    /// Of the type size.
    let size: Double
    let reveal: Double
    let metrics: BookMetrics
    let scale: CGFloat
    static let roleSize: CGFloat = 0.62

    var body: some View {
        if kind == .rule {
            // A short rule under the title and artist, drawn out from its middle.
            Rectangle().fill(BookSheet.ink.opacity(0.45))
                .frame(width: scale * 1.6 * CGFloat(Easing.smoothstep(reveal)), height: max(1, scale * 0.04))
                .offset(y: -max(1, scale * 0.04) / 2)
        } else {
            letters
        }
    }

    private var letters: some View {
        let small = kind == .role || kind == .artist
        let shown = small && metrics.language.spaced ? text.uppercased() : text
        let count = shown.count
        let strength = kind == .role || kind == .album ? 0.62 : kind == .artist ? 0.72 : 0.9
        var run = Text("")
        for (index, letter) in shown.enumerated() {
            run = run + Text(String(letter))
                .foregroundColor(BookSheet.ink.opacity(strength * BookInk.letter(index, of: count, progress: reveal)))
        }
        return run
            .font(metrics.swiftUIFont(size: scale * CGFloat(size), italic: kind == .title || kind == .album))
            .kerning(small ? scale * CGFloat(size) * 0.2 : 0)
            .fixedSize()
    }
}

/// The album cover printed on the introduction's page: the paper's tone
/// in its whites, a printed picture's softer contrast, square, and
/// coming up as the ink does.
private struct BookPlate: View {
    let cover: NSImage
    let side: CGFloat
    let reveal: Double

    var body: some View {
        Image(nsImage: cover)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: side, height: side)
            .clipped()
            .saturation(0.9)
            .contrast(0.92)
            .colorMultiply(BookPaper.colour)
            .opacity(0.94 * Easing.smoothstep(reveal))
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

    var body: some View {
        if kind == .underline {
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

    /// Real highlighter ink on paper: see-through (it multiplies with the
    /// paper and type), laid unevenly by the felt, with faint streaks along
    /// the stroke, deeper where the tip came down and lifted and along the
    /// edges where the ink bleeds, fresh and deeper just behind a moving
    /// pen, and soft at its edges where the fibres take it up.
    private func band(_ passes: [Pass]) -> some View {
        let paths = passes.map { Self.path($0.stroke, scale: scale, origin: origin, top: $0.top, bottom: $0.bottom) }
        let box = paths.reduce(CGRect.null) { $0.union($1.boundingRect) }.insetBy(dx: -scale * 0.2, dy: -scale * 0.2)
        let scale = self.scale, origin = self.origin
        return Canvas { context, _ in
            context.translateBy(x: -box.minX, y: -box.minY)
            for (n, pass) in passes.enumerated() {
                let path = paths[n]
                let stroke = pass.stroke
                func x(_ em: Double) -> CGFloat { origin.x + CGFloat(em) * scale }
                let rect = path.boundingRect
                // Another pass goes over the ink already there: deeper.
                context.blendMode = n == 0 ? .normal : .multiply
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: scale * 0.01))
                    layer.fill(path, with: .color(pass.colour.opacity(pass.strength)))
                    layer.clip(to: path)
                    var random = BookRandom(seed: stroke.seed &+ 991)
                    // The felt's pressure: lighter and heavier along the
                    // stroke, fixed to the page so it does not slide as the
                    // pen goes on.
                    let span = 24.0
                    let stops = (0...24).map { k in
                        Gradient.Stop(color: .white.opacity(random.unit() * 0.16), location: Double(k) / 24)
                    }
                    layer.fill(Path(rect), with: .linearGradient(Gradient(stops: stops),
                                                                 startPoint: CGPoint(x: x(stroke.from), y: rect.midY),
                                                                 endPoint: CGPoint(x: x(stroke.from + span), y: rect.midY)))
                    // The felt's streaks, lighter, along the stroke, coming
                    // and going as the tip's fibres catch; following the
                    // band's wander.
                    let height = pass.bottom - pass.top
                    for _ in 0..<6 {
                        let at = 0.1 + random.unit() * 0.8
                        let thickness = 0.012 + random.unit() * 0.03
                        let streak = Self.path(stroke, scale: scale, origin: origin,
                                               top: pass.top + height * at, bottom: pass.top + height * at + thickness, ends: false)
                        let strength = 0.12 + random.unit() * 0.16
                        let comes = (0...16).map { k in
                            Gradient.Stop(color: .white.opacity(strength * max(0, random.unit() * 1.6 - 0.4)), location: Double(k) / 16)
                        }
                        layer.fill(streak, with: .linearGradient(Gradient(stops: comes),
                                                                 startPoint: CGPoint(x: x(stroke.from), y: rect.midY),
                                                                 endPoint: CGPoint(x: x(stroke.from + span), y: rect.midY)))
                    }
                    // More ink: the same ink again, multiplied.
                    layer.blendMode = .multiply
                    let ink = pass.colour
                    // Pooled where the tip came down, and where it lifted.
                    layer.fill(Path(rect), with: .linearGradient(
                        Gradient(colors: [ink.opacity(0.55), ink.opacity(0)]),
                        startPoint: CGPoint(x: x(stroke.from), y: rect.midY), endPoint: CGPoint(x: x(stroke.from + 0.28), y: rect.midY)))
                    if stroke.finished {
                        layer.fill(Path(rect), with: .linearGradient(
                            Gradient(colors: [ink.opacity(0), ink.opacity(0.45)]),
                            startPoint: CGPoint(x: x(stroke.to - 0.24), y: rect.midY), endPoint: CGPoint(x: x(stroke.to), y: rect.midY)))
                    }
                    // Fresh behind the pen: deeper, drying lighter.
                    if let dry = stroke.dry {
                        layer.fill(Path(rect), with: .linearGradient(
                            Gradient(stops: [.init(color: ink.opacity(0), location: 0), .init(color: ink.opacity(0.35), location: 0.75),
                                             .init(color: ink.opacity(0.6), location: 1)]),
                            startPoint: CGPoint(x: x(dry), y: rect.midY), endPoint: CGPoint(x: x(stroke.to), y: rect.midY)))
                    }
                    // The ink bleeds a little into the paper along its edges.
                    layer.drawLayer { edge in
                        edge.addFilter(.blur(radius: scale * 0.025))
                        edge.stroke(path, with: .color(ink.opacity(0.4)), lineWidth: max(1, scale * 0.07))
                    }
                }
            }
        }
        .frame(width: max(1, box.width), height: max(1, box.height))
        .offset(x: box.minX, y: box.minY)
        .opacity(0.9 * stroke.opacity)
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
    /// Without `ends`, a plain ribbon from its start to the pen (a streak).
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

/// A translation pencilled between the lines.
private struct PencilLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for step in 0...24 {
            let u = Double(step) / 24
            let point = CGPoint(x: rect.minX + rect.width * CGFloat(u),
                                y: rect.midY + rect.height * CGFloat(0.25 * sin(u * 5.1 + 0.6) + 0.09 * sin(u * 13) - 0.25 * u))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

private struct PencilNote: View {
    let text: String
    let reveal: Double
    let scale: CGFloat
    /// Its size against the type's, and its slant in degrees.
    var size: Double = 0.38
    var slant: Double = -1.2

    static let pencil = Color(red: 0.33, green: 0.33, blue: 0.36)

    var body: some View {
        written
            .font(.custom(BookReading.face, size: scale * CGFloat(size)))
            .foregroundStyle(Self.pencil.opacity(0.78))
            .fixedSize()
            .rotationEffect(.degrees(slant), anchor: .leading)
    }

    /// Written in a letter at a time (`BookInk.letter`).
    private var written: Text {
        guard reveal < 1 else { return Text(text) }
        let count = text.count
        var run = Text("")
        for (index, letter) in text.enumerated() {
            run = run + Text(String(letter)).foregroundColor(Self.pencil.opacity(0.78 * BookInk.letter(index, of: count, progress: reveal)))
        }
        return run
    }
}

/// The paper: warm, with the mottling, fibres and grain of a real sheet. In
/// Whether a Book page covers the lyric stage, handed up to the wallpaper:
/// under the paper nothing of it can be seen, so it is paused and hidden
/// until Book leaves.
struct BookCoversWallpaper: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// the page's own coordinates, so it travels with the type.
struct BookPaper: View {
    let origin: CGPoint
    let scale: CGFloat
    /// How far past the frame it reaches, in points.
    var cover: CGFloat = 0
    static let colour = Color(red: 0.957, green: 0.932, blue: 0.874)
    /// A scan of real paper (ambientCG Paper001, CC0), its grain stretched
    /// 16× about mid-grey; nil if it is missing from the bundle.
    static let scan: Image? = Bundle.main.url(forResource: "BookPaper", withExtension: "jpg")
        .flatMap(NSImage.init(contentsOf:)).map { Image(nsImage: $0) }
    /// One tile of the scan, in ems, and how strongly its grain shows
    /// (1/16 would be the sheet's own; a little more reads on a screen).
    static let tile: Float = 14
    static let grain: Float = 0.22

    var body: some View {
        // Reaches past the frame, for the tilt, the roll and the zoom.
        let pad = scale * 4 + cover
        Rectangle()
            .fill(Self.colour)
            .colorEffect(ShaderLibrary.wlBookPaper(.float2(CGPoint(x: origin.x + pad, y: origin.y + pad)), .float(scale),
                                                   .image(Self.scan ?? Image(systemName: "circle")), .float(Self.tile),
                                                   .float(Self.scan == nil ? 0 : Self.grain)))
            .padding(-pad)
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

/// The depth of field, as a lens draws it (`wlBookLens`): each point
/// spread over a disc that grows with its distance from the line in focus.
private struct BookLens: ViewModifier {
    let focusY: CGFloat
    let band: CGFloat
    let rate: CGFloat
    let near: CGFloat
    let softest: CGFloat
    /// The smear of the camera's travel, in points.
    var motion: CGSize = .zero
    let still: Bool
    /// How long the shutter is open: half a frame at 30 fps.
    static let shutter = 1.0 / 60
    /// The longest smear, in ems of the type on screen.
    static let longest = 2.2

    func body(content: Content) -> some View {
        let reach = CGSize(width: softest + abs(motion.width) / 2, height: softest + abs(motion.height) / 2)
        content.layerEffect(ShaderLibrary.wlBookLens(.float(focusY), .float(band), .float(rate), .float(rate * near),
                                                     .float(softest), .float2(motion)),
                            maxSampleOffset: reach, isEnabled: !still)
    }
}
