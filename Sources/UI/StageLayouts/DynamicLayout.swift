import SwiftUI
import simd

/// Dynamic: another arrangement for every line, sixty of them (and three that no part has), chosen by the part of the song the line is in. Some verses
/// are one long path that the view rides along; other verses keep to one side of the screen by turns; what leads into a chorus is
/// set in the middle; a chorus has the whole screen. The wallpaper is always in sight.
/// (The owner, 27 Dec 2026, of the first, which was built like Typeset: "wow dynamics so smooth but ion like it";
/// they wanted "flair and emotion added on top" and "you should match timings to chorus/areas of the song".)
///
/// What makes it feel as it does, measured on a real song: a word is not seen until a tenth of a second before it is sung and is
/// whole just after; it stays at full strength; a page is gone in a sixth of a second, and for a moment there is nothing; and it
/// is the view that moves, not the words. (The arrangements: `DynamicPages`. The path: `DynamicPath`. The movement: `DynamicMotion`.)
enum DynamicLayout: PosterLayout {
    static let timing = LyricComposition.dynamic.posterTiming!
    static let restShare = 0.21
    nonisolated static let sets: PosterSets = .rests
    /// It has five typefaces of its own (`Face`), where the user has not chosen one.
    nonisolated static let type = MixType(large: "", small: "")

    enum Form: String, CaseIterable, Hashable, Sendable {
        // Set down, and lit up a word at a time.
        case stack, hero, scatter, diagonal, centre, flow, stair, column, split, grid, zigzag, cross, frame, tower, chaos, arc, pyramid, initial, caps
        case climb, wave, sandwich, billboard, spiral, corner, echo, mirror, quote, typewriter, headline, pillars, banners, fan, ransom, tilt, bookends, diamond, ring
        // Like the titles of a film: every word comes up within its own place.
        case reveal, slam, giant, boxed, steps, editorial, halves, band, typing, marquee, crescendo, sides, marker, chapter, cut
        // Stretches of the path (`rides`).
        case along, down, descent, upright, swell, growing, ascent, stamps, bow, wheel

        var isPath: Bool { Self.paths.contains(self) }
        var isTitle: Bool { Self.titles.contains(self) }
        static let paths: Set<Form> = [.along, .down, .descent, .upright, .swell, .growing, .ascent, .stamps, .bow, .wheel]
        static let titles: Set<Form> = [.reveal, .slam, .giant, .boxed, .steps, .editorial, .halves, .band, .typing, .marquee, .crescendo, .sides, .marker, .chapter, .cut]
        /// The path goes down in these, on to the side in the others.
        var falls: Bool { self == .down || self == .upright || self == .stamps }
    }

    /// What is settled about a line for the whole song at once (`deal`).
    struct Cue: Hashable, Sendable {
        var form: Form
        /// How often the song has sung these words before: they look a little different each time.
        var again = 0
        /// The view is close on this line and goes along with its words.
        var close = false
        /// On the path: which stretch of path of the song it is, and whether the line goes on in the shape of the one before.
        var run = 0, goesOn = false
        /// How its words come on: never as those of the line before did.
        var entrance: Entrance?
        /// Words the song sings again: none of them is an outline.
        var solid = false
    }

    // MARK: Which arrangement

    /// Those of a part of the song, in the order they are gone through. A verse has ones that are easy to read, what leads into a
    /// chorus ones that build up, a chorus the large ones, a bridge the calm ones. (`scatter`, `chaos` and `pillars` are in none.)
    nonisolated static func pool(_ part: SongPart) -> [Form] {
        switch part {
        case .verse: return [.flow, .stair, .split, .column, .grid, .caps, .initial, .climb, .sandwich, .typewriter, .quote, .corner, .tilt, .reveal, .editorial, .marker, .steps, .halves, .chapter, .sides]
        case .build: return [.centre, .stack, .zigzag, .flow, .arc, .pyramid, .climb, .wave, .echo, .fan, .diamond, .crescendo, .slam, .boxed]
        case .chorus: return [.hero, .stack, .diagonal, .cross, .frame, .tower, .flow, .arc, .pyramid, .billboard, .wave, .headline, .banners, .ransom, .bookends, .slam, .band, .marquee, .boxed, .editorial, .giant]
        case .bridge: return [.centre, .hero, .flow, .column, .arc, .initial, .billboard, .mirror, .quote, .ring, .spiral, .typing, .marker, .reveal]
        }
    }
    /// How many words an arrangement is for. Those that are not named here take any number.
    nonisolated static func takes(_ form: Form) -> ClosedRange<Int> {
        switch form {
        case .stair, .column: return 1...7
        case .grid, .scatter: return 1...9
        case .zigzag: return 2...6
        case .cross, .pyramid, .pillars, .ransom, .tilt, .halves: return 3...10
        case .frame: return 4...10
        case .tower, .bookends, .editorial, .band: return 3...9
        case .arc, .chapter: return 3...8
        case .initial, .reveal: return 2...12
        case .caps, .climb, .wave, .banners: return 3...7
        case .sandwich, .marker: return 3...12
        case .billboard, .slam, .chaos: return 2...9
        case .spiral, .fan, .steps: return 3...5
        case .corner, .headline: return 2...10
        case .echo, .boxed: return 2...7
        case .mirror: return 2...8
        case .quote: return 3...14
        case .typewriter: return 2...16
        case .diamond: return 4...12
        case .ring: return 4...7
        case .giant: return 1...2
        case .typing: return 2...14
        case .marquee: return 4...9
        case .crescendo, .sides: return 3...6
        case .cut: return 2...99
        default: return 1...99
        }
    }

    /// Whether a word may stand on end: always read from the top down, and never with an apostrophe in it, nor in a script whose
    /// characters would lie on their sides. (The owner, 27 Dec 2026.)
    nonisolated static func stands(_ text: String) -> Bool { !PosterLine.hasApostrophe(text) && !LyricRuns.writtenWithoutSpaces(text) && !LyricScript.isRightToLeft(text) }

    /// Whether an arrangement is for a line of this many words, in this script: what the lists are gone through by.
    nonisolated static func fits(_ form: Form, _ line: PosterLine) -> Bool {
        let words = line.words, n = words.count
        guard n > 0, takes(form).contains(n) else { return false }
        // (The titles come up in a slot, which cuts a script whose letters hang into one another.)
        if form.isTitle, line.rightToLeft { return [.reveal, .marker, .cut, .steps].contains(form) }
        switch form {
        case .initial: return !line.rightToLeft && !LyricRuns.writtenWithoutSpaces(words[0].text) && words[0].text.first.map { $0.isLetter || $0.isNumber } == true
        case .typing: return !words.contains { LyricRuns.writtenWithoutSpaces($0.text) }
        case .chapter: return (line.place?.rows ?? 0) > 1
        default: return true
        }
    }
    /// Whether it can be read so, by the rule for words on end (`stands`); and whether there is anything between two bookends, say.
    nonisolated static func reads(_ form: Form, _ line: PosterLine) -> Bool {
        let words = line.words, n = words.count, upright = { (ids: [Int]) in ids.allSatisfy { stands(words[$0].text) } }
        switch form {
        case .zigzag: return upright(Array(stride(from: 1, to: n, by: 2)))
        case .cross, .tower: return upright([longest(line)])
        case .frame: let key = longest(line), sides = around(n, key).map { without(key, $0) }; return upright(sides[1]) && upright(sides[3])
        case .corner: return upright(Array(n / 2..<n))
        case .pillars, .banners, .spiral, .fan: return upright(Array(0..<n))
        case .bookends: return upright([0, n - 1])
        case .down, .descent, .ascent, .growing, .swell, .stamps, .along: return line.timed
        case .upright: return line.timed && upright(Array(0..<n))
        case .bow: return line.timed && (2...14).contains(n)
        case .wheel: return line.timed && (3...12).contains(n) && !line.rightToLeft
        default: return true
        }
    }
    nonisolated static func suits(_ form: Form, _ line: PosterLine) -> Bool { fits(form, line) && reads(form, line) }
    /// What goes round the one word of a frame: over it, down its right, under it, down its left.
    nonisolated static func around(_ n: Int, _ key: Int) -> [Range<Int>] {
        let rest = n - 1, each = rest / 4, over = rest % 4
        var at = 0
        return (0..<4).map { side in let many = each + (side < over ? 1 : 0); defer { at += many }; return at..<at + many }
    }
    /// The words `ranges` of what is left when `key` is taken out are.
    nonisolated static func without(_ key: Int, _ range: Range<Int>) -> [Int] { range.map { $0 < key ? $0 : $0 + 1 } }

    /// The words that carry little: small in a paragraph, and never what a line is about. (Fewer than Typeset's, which has
    /// "like" and the question words too.)
    nonisolated static let slight: Set<String> = TypesetLayout.slight.subtracting(["like", "all", "out", "will", "would", "every", "some", "what", "when", "where", "who", "how", "there", "there's", "that's", "you're", "don't", "can't"])
    nonisolated static func matters(_ word: PosterLine.Word) -> Bool { !slight.contains(TypesetLayout.key(word.text)) }
    private nonisolated static func most(_ line: PosterLine, less: Double) -> Int {
        var best = 0, most = -Double.infinity
        for (i, word) in line.words.enumerated() {
            let worth = Double(word.text.filter { $0.isLetter || $0.isNumber }.count) - (matters(word) ? 0 : less)
            if worth > most { most = worth; best = i }
        }
        return best
    }
    /// The word a line is about: its longest, those that carry little counting for six letters fewer; the first of several.
    /// (So the large one is seldom the last of all, with next to nothing on the screen until it comes.)
    nonisolated static func key(_ line: PosterLine) -> Int { most(line, less: 6) }
    /// Simply its longest: what stands alone in the middle, or on end, and what is large on the path.
    nonisolated static func longest(_ line: PosterLine) -> Int { most(line, less: 0) }

    // MARK: The parts of a song, as it hears them

    /// A silence between the beginnings of two lines that ends a part; and how soon the next has to follow where one leads into it.
    nonisolated static let parts = (apart: 3.6, soon: 7.0)
    /// Where in the song each line is, by its lines and the pauses between them alone: a stretch at least half of which is sung
    /// again is a chorus; one of those that runs straight on into another leads into it, as a few lines before a chorus do; what
    /// comes last of the rest, after two choruses and past the middle, is a bridge; all else are verses. (Not `SongParts`: that
    /// looks for what is one chorus by ear, across its pauses. Here every breath counts, and that is what it moves by.)
    nonisolated static func heard(_ lines: [LyricsFetcher.Line]) -> [PosterPlace] {
        var places = [PosterPlace](repeating: PosterPlace(), count: lines.count)
        let rows = lines.indices.filter { SongParts.sung(lines[$0]) }
        guard !rows.isEmpty else { return places }
        let texts = rows.map { TextThread.normalised(lines[$0].text) }, sung = Dictionary(texts.map { ($0, 1) }, uniquingKeysWith: +)
        let again = rows.indices.map { lines[rows[$0]].words.count >= 2 && !texts[$0].isEmpty && sung[texts[$0], default: 0] > 1 }
        var blocks: [Range<Int>] = [], from = 0
        for r in rows.indices {
            let ends = r + 1 == rows.count || lines[rows[r + 1]].start - lines[rows[r]].start > parts.apart || (rows[r] + 1..<rows[r + 1]).contains { lines[$0].isInstrumental && lines[$0].credit != true }
            if ends { blocks.append(from..<r + 1); from = r + 1 }
        }
        func starts(_ b: Int) -> Double { lines[rows[blocks[b].lowerBound]].start }
        func ends(_ b: Int) -> Double { lines[rows[blocks[b].upperBound - 1]].start }
        let returns = blocks.map { block in 2 * block.filter { again[$0] }.count >= block.count }
        var kinds: [SongPart] = returns.map { $0 ? .chorus : .verse }
        for b in blocks.indices.dropLast() where returns[b] && blocks[b].count <= 4 && returns[b + 1] && starts(b + 1) - ends(b) <= parts.soon { kinds[b] = .build }
        for b in blocks.indices.dropLast().dropFirst() where !returns[b] && blocks[b].count <= 3 && kinds[b + 1] == .chorus { kinds[b] = .build }
        let half = (lines[rows[0]].start + lines[rows[rows.count - 1]].start) / 2
        if let last = kinds.indices.last(where: { kinds[$0] != .chorus }), kinds[..<last].filter({ $0 == .chorus }).count >= 2, starts(last) > half { kinds[last] = .bridge }
        var visits: [SongPart: Int] = [:]
        for (b, block) in blocks.enumerated() {
            for r in block { places[rows[r]] = PosterPlace(part: kinds[b], row: r - block.lowerBound, rows: block.count, visit: visits[kinds[b], default: 0], section: b, last: b > 0 ? kinds[b - 1] : nil, next: b + 1 < blocks.count ? kinds[b + 1] : nil) }
            visits[kinds[b], default: 0] += 1
        }
        return places
    }

    // MARK: Going through the lists

    /// How the words of each part come on.
    nonisolated static func entrances(_ part: SongPart) -> [Entrance] {
        switch part {
        case .verse: return [.fade, .rise, .wipe, .slam, .skew, .fly]
        case .build: return [.zoom, .stretch, .pop, .iris]
        case .chorus: return [.collide, .slam, .gravity, .zoom, .flip, .split]
        case .bridge: return [.fade, .iris, .ripple, .cascade, .orbit]
        }
    }

    /// The arrangements of a whole song.
    ///
    /// Outside a chorus the list is gone through a step a line, two further on for every such part there has been, and one for
    /// every time the words have been sung; a chorus line has the one its words come to, three further on each time it comes
    /// back. Never the one before again. Lines set down take turns with titles: never two of those running, nor three of the
    /// others where a title will do. Two verses in five are a path instead. `turn`: the song's own.
    nonisolated static func deal(_ given: [PosterPlace], _ lines: [LyricsFetcher.Line], turn: Int) -> [PosterPlace] {
        guard given.count == lines.count else { return given }
        var places = heard(lines), last: Form?, free = 0, wasClose = false, sung: [String: Int] = [:], run = 0, came: Entrance?
        var shape: Form?, left = 0, wheeled = 99, stamped = 99, bowed = 99, row = -1
        let rows = lines.indices.filter { SongParts.sung(lines[$0]) }
        // (Words that are sung again are never outlines: a refrain is the heaviest there is. Unless nearly all of the song is one.)
        let texts = rows.map { TextThread.normalised(lines[$0].text) }, refrains = Dictionary(texts.map { ($0, 1) }, uniquingKeysWith: +).filter { $0.value > 1 && !$0.key.isEmpty }
        let solid = Double(refrains.values.reduce(0, +)) <= 0.75 * Double(rows.count) ? refrains.mapValues { _ in true } : [:]
        for (r, i) in rows.enumerated() {
            let words = lines[i].words, line = PosterLine(runs: StageRun.make(words, glue: LyricRuns.glue(line: lines[i], words: words)), seed: i, loud: false, place: places[i])
            guard !line.words.isEmpty else { places[i].cue = last.map { Cue(form: $0) }; continue }
            let place = places[i], n = line.words.count, text = TextThread.normalised(lines[i].text), again = sung[text, default: 0], lasts = r + 1 < rows.count ? lines[rows[r + 1]].start - lines[i].start : 5
            sung[text] = again + 1
            // (After a break it begins afresh.)
            if r > 0, i - rows[r - 1] > 1 { last = nil; free = 0 }
            var dice = Dice(text, turn &* 31 &+ again)
            var cue = Cue(form: .flow, again: again, solid: solid[text] ?? false)
            // How its words come on: a chorus line's by its words, five on for every time it has been sung.
            let ways = entrances(place.part), first = place.part == .chorus ? Int(dice.seed % 89) + 5 * again : Int(dice.roll() * Double(ways.count))
            cue.entrance = ways.indices.map { ways[(first + $0) % ways.count] }.first { $0 != came }; came = cue.entrance

            var verse = Dice("verse \(place.visit)", turn)
            if place.part == .verse, line.timed, verse.chance(0.4) {
                // On the path, as long as verses of that kind follow one another and nothing comes between.
                if row != r - 1 || i - rows[max(0, r - 1)] > 1 || shape == nil || lines[i].start - lines[rows[max(0, r - 1)]].start > 9 { shape = nil; run += 1 }
                wheeled += 1; stamped += 1; bowed += 1
                if let shape, left > 0, reads(shape, line) { cue.form = shape; cue.goesOn = true; left -= 1 } else {
                    let fresh = shape == nil, leads = r + 1 < rows.count && places[rows[r + 1]].part == .chorus
                    var among: [Form] = fresh ? [.along, .along, .descent, .down] : leads && dice.chance(0.7) ? [.growing, .ascent] : [.along, .down, .descent, .upright, .swell, .growing, .ascent, .stamps, .bow, .wheel]
                    among = among.filter { form in
                        guard form != shape, reads(form, line) else { return false }
                        switch form { case .wheel: return wheeled > 10 && shape != .upright; case .stamps: return stamped > 6 && n <= 4; case .bow: return bowed > 5; case .down, .upright: return n <= 8; default: return true }
                    }
                    let next = among.isEmpty ? (shape == .along ? .descent : .along) : dice.pick(among)
                    shape = next; cue.form = next
                    switch next { case .wheel: wheeled = 0; left = 0; case .bow: bowed = 0; left = 0; case .stamps: stamped = 0; left = dice.chance(0.5) ? 1 : 0; default: left = fresh ? (dice.chance(0.5) ? 2 : 1) : Int(dice.roll() * 3) }
                }
                cue.run = run; row = r; last = cue.form; free += 1; wasClose = false
                places[i].cue = cue; continue
            }
            shape = nil
            let titled = last?.isTitle == true
            if n <= 2 { cue.form = titled ? .hero : free >= 2 || dice.chance(0.5) ? .giant : .hero; if !fits(cue.form, line) { cue.form = .hero } }
            else if lasts < 1.5, n >= 4 { cue.form = titled ? (n <= 6 ? .centre : .flow) : .cut }
            else {
                let suited = pool(place.part).filter { fits($0, line) }
                let wanted = titled ? suited.filter { !$0.isTitle } : free >= 2 ? suited.filter(\.isTitle) : suited, among = wanted.isEmpty ? suited : wanted
                let from = place.part == .chorus ? Int(dice.seed % 89) + 3 * again : place.row + 2 * (place.visit + 1) + again
                // (On from there past the one before, and past any whose words could not be read as they would stand.)
                cue.form = among.indices.lazy.map { among[(from + $0) % among.count] }.first { $0 != last && reads($0, line) } ?? .flow
            }
            let share = [SongPart.verse: 0.25, .build: 0.40, .chorus: 0.60, .bridge: 0.30][place.part] ?? 0.35
            cue.close = !cue.form.isTitle && n >= 4 && lasts >= 2 && line.timed && (!wasClose || place.part == .chorus) && dice.chance(share)
            wasClose = cue.close; last = cue.form; free = cue.form.isTitle ? 0 : free + 1
            places[i].cue = cue
        }
        // (What is not sung stays with the line before it.)
        var now = rows.first.map { places[$0] }
        for i in places.indices { if places[i].cue != nil { now = places[i] } else if let now { places[i] = now } }
        return places
    }

    /// What this line has. (By itself, or where it is set otherwise than when the song was dealt: the first of its part that suits.)
    static func cue(_ line: PosterLine) -> Cue {
        // (A break's dots: nothing behind them and nothing round them.)
        if line.rest { return Cue(form: .hero) }
        if let cue = line.place?.cue, suits(cue.form, line) { return cue }
        if line.words.count <= 2 { return Cue(form: .hero) }
        let pool = pool(line.place?.part ?? (line.loud ? .chorus : .verse)), from = abs(line.seed) % pool.count
        return Cue(form: pool.indices.lazy.map { pool[(from + $0) % pool.count] }.first { suits($0, line) } ?? .flow)
    }

    // MARK: The plan

    struct Plan {
        var line: PosterLine, room: PosterRoom, cue: Cue
        var page = Page()
        /// The same line on a page of its own, where nothing may move or all of it is to be seen at once: a path has no such place.
        var whole: Page?
        /// How far down the times of its movements are pressed: a short line has quick ones.
        var quick = 1.0
        var form: Form { cue.form }
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let cue = cue(line)
        var plan = Plan(line: line, room: room, cue: cue)
        guard !line.words.isEmpty else { return plan }
        plan.quick = line.timed ? min(1, max(0.28, (line.end - line.start) / 2.4)) : 1
        plan.page = Setter.page(line, room, cue)
        if cue.form.isPath { plan.whole = Setter.page(line, room, Cue(form: line.words.count > 5 ? .flow : .stack, again: cue.again)) }
        return plan
    }

    /// How long a pause may be in which a page simply stays up; in a longer one it fades and the dots come (`BreakFades`).
    nonisolated static let staysUp = 4.5
    /// The page is gone this long before the next line's first word. That does not wait there faint, as it does in the other
    /// layouts: it comes with the voice, as any word does.
    nonisolated static let ahead = 0.5
    /// The page that is up in a pause, and where it is seen from: where the line left it. (One on the path that steps back is
    /// set as a page of its own, for all of it to be seen.)
    static func rests(_ before: Plan, _ rest: PosterRest) -> (page: Page, view: CGAffineTransform) {
        if rest.reduceMotion || before.form.isPath && !rest.stays { return (before.whole ?? before.page, .identity) }
        if before.form.isPath { return (before.page, view(before.page.keys, rest.time)?.transform ?? .identity) }
        return (before.page, sways(home(before.page.area), before, rest.time).transform)
    }
    /// A pause: the line just sung, as it was, or small.
    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let before else { return }
        let (page, view) = rests(before, rest), rides = before.form.isPath && rest.stays && !rest.reduceMotion
        for i in page.cuts.indices { lay(i, page, before, Moment(time: before.line.end + 60, still: true), view, round(i, page, rest.time, view, rides), &pen) }
        for mark in page.marks { stroke(mark, page, before, Moment(time: before.line.end + 60, still: true), view, 1, &pen) }
    }
}

/// Throws that come out the same for the same words.
struct Dice {
    let seed: UInt64
    private var state: UInt64
    init(_ text: String, _ salt: Int) {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        hash = (hash ^ UInt64(bitPattern: Int64(salt))) &* 0x9E37_79B9_7F4A_7C15
        seed = hash ^ (hash >> 31); state = seed
    }
    mutating func roll() -> Double {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(UInt64(1) << 53)
    }
    mutating func chance(_ share: Double) -> Bool { roll() < share }
    mutating func pick<T>(_ all: [T]) -> T { all[min(all.count - 1, Int(roll() * Double(all.count)))] }
}
