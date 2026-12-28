import SwiftUI
import simd

/// Both Ways: every letter is a solid cut to be read two ways, from the front
/// a letter of the word being sung, from the side a letter of the next. They
/// turn a quarter and the word has changed. Read, they are flat type; only the
/// turn shows what they are carved from. Where there is time for it the whole
/// line stands together at its end.
///
/// The solid is the front letter pushed through in depth, met with the side
/// letter pushed through across: at any height the one's spans in x times the
/// other's in depth, so all its walls are ruled straight across and seen from
/// afar they are plain quads. While it turns, the eye stays between the same
/// three sides of it; so which wall hides which is the same from the first
/// degree to the last, and is worked out once, in the plan (`Solid`). A frame
/// only moves the points, leaves out what is turned away, and fills.
///
/// What goes with the words is cut from the same block. The words turn about
/// an upright axis; their readings, along the foot of the block and as wide as
/// it is, roll over a level one. A voice behind the lead is on the block's
/// side, as a title is on a spine, and never reads from the foot up. In a break
/// every letter is cut as itself both ways, and turns and turns.
enum BothWaysLayout: PosterLayout {
    static let timing = LyricComposition.bothWays.posterTiming!
    nonisolated static let sets: PosterSets = .all

    /// How far a letter tips toward the reader half way round, so that its top is seen.
    nonisolated static let tip = 0.62
    /// How much smaller it is there: it takes more room than a flat one.
    nonisolated static let shrink = 0.10
    /// Half the thickness of a letter that has no other to turn into, in capitals' heights.
    nonisolated static let leaf = 0.02
    /// How much of a turn the last letter sets out after the first.
    nonisolated static let lag = 0.24
    /// How long the whole line takes to come together.
    nonisolated static let gathers = 0.55

    // MARK: The plan

    struct Letter {
        /// The word it is of, its place in it, and the row it stands in.
        var word: Int, index: Int, row: Int
        /// The middle of its ink on the stage; points to a capital's height; how tall its ink is.
        var at: PosterPoint, size: Double, tall: Double
        /// Its outline about that middle, in points; and which way round it is drawn.
        var path: Path, outline: [[PosterPoint]], wound: Double
        var cut: Cut
        /// How far along its word it is, 0 to 1, for the colour that crosses it.
        var along: Double
        var picture: (text: String, size: Double)?
    }
    struct Spot { var word: PosterLine.Word, type: PosterType, at: PosterPoint, size: Double, path: Path, box: CGRect, tile: CGRect }
    /// What stands together: a word, a few quick ones, or the whole line.
    struct Card { var spots: [Spot], letters: [Letter], box: CGRect
        /// The words' readings along the feet of its rows.
        var reads: [Reading] = []
    }
    /// A word's reading: one side of a level bar that rolls over from reading
    /// to reading. `middle`: the height of the bar's axis; `half`: how thick it is, from there.
    struct Reading { var word: PosterLine.Word, type: PosterType, at: PosterPoint, size: Double, path: Path, letters: [Letter], middle: Double, half: Double, row: Int, box: CGRect }
    /// A voice behind the lead, on the side of the block: its words from the
    /// top down on the right of it, or from the foot up on the left.
    struct Voice {
        struct Spoken { var word: PosterLine.Word, type: PosterType, at: PosterPoint, size: Double, letters: [Letter], box: CGRect }
        /// The lead's word it comes after; its words as a line, for their colours.
        var after: Int, line: PosterLine, spoken: [Spoken], right: Bool, goes: Double
        /// Its type is turned clockwise, so that it reads down; what is written from right to left does so turned the other way.
        var clockwise: Bool { !line.rightToLeft }
        /// A point of a word's type on the stage.
        static func place(_ p: PosterPoint, _ clockwise: Bool) -> PosterPoint { clockwise ? PosterPoint(-p.y, p.x) : PosterPoint(p.y, -p.x) }
        func map(_ k: Int, _ p: PosterPoint) -> PosterPoint { spoken[k].at + Self.place(p, clockwise) * spoken[k].size }
    }
    /// A letter of one card and the one it turns into; either may be missing.
    struct Slot {
        var from: Int?, to: Int?, solid: Solid?
        /// Its row, and how far along that it is, 0 to 1: the rows turn together, each from where it is read.
        var row = 0, along = 0.0
    }
    struct Plan {
        var line: PosterLine, room: PosterRoom
        var cards: [Card]
        /// How each card comes out of the one before it (none for the first).
        var turns: [[Slot]]
        /// The line as a whole, where that is not the only card.
        var whole: Card?
        /// The voices behind the lead.
        var voices: [Voice] = []
    }

    /// Which words stand together. One by one, unless they come so fast that
    /// the stage would turn over more than three times a second: then a few
    /// stand together for half a second or so.
    nonisolated static func cards(_ line: PosterLine) -> [Range<Int>] {
        guard line.timed else { return line.words.isEmpty ? [] : [0..<line.words.count] }
        var all: [Range<Int>] = [], from = 0
        while from < line.words.count {
            var to = from + 1
            func lasts() -> Double { line.words[to].start - line.words[from].start }
            if to < line.words.count, lasts() < line.real(0.31) {
                while to < line.words.count, to - from < 5, lasts() < line.real(0.44) { to += 1 }
            }
            all.append(from..<to); from = to
        }
        return all
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let face = PosterFace.named("HelveticaNeue-CondensedBlack")
        let square = line.words.contains { LyricScript.keepsSyllables($0.text) }
        let types = line.words.map { PosterType.set($0.text.uppercased(), face, tracking: square ? 0.03 : 0.012, curve: 7) }
        // A word by itself wants more of the screen's width than a block does.
        let wide = room.wide, spare = line.loud ? wide.width * 0.02 : (wide.width - room.block.width) / 4
        // (Round letters go a hair past a row's own height.)
        var area = wide.insetBy(dx: spare, dy: wide.height * 0.015), one = wide.insetBy(dx: spare, dy: wide.height * 0.06)
        // The side of the block needs its room too, for as long as the line lasts.
        let screen = room.screen, right = !line.rightToLeft && line.seed % 2 == 0, side = screen.width * 0.135
        if !line.answers.isEmpty {
            func beside(_ box: CGRect) -> CGRect { let cut = max(0, side - (screen.maxX - box.maxX)); return CGRect(x: box.minX + (right ? 0 : cut), y: box.minY, width: box.width - cut, height: box.height) }
            area = beside(area); one = beside(one)
        }
        // (Wider letters than the words': they are to be as wide as those and not as tall.)
        let wider = PosterFace.named("HelveticaNeue-Bold")
        let reads = line.words.map { $0.reading.map { PosterType.set(PosterLine.poster($0).uppercased(), wider, tracking: 0, curve: 7) } }
        func card(_ words: Range<Int>, in area: CGRect, sung: Bool = true) -> Card { set(words.map { (line.words[$0], types[$0]) }, reads: words.map { reads[$0] }, most: room.picture.height * 0.125, least: sung ? room.picture.height * 0.028 : 0, in: area, square: square, rightToLeft: line.rightToLeft) }
        let stands = cards(line)
        let all = stands.map { card($0, in: line.timed ? one : area) }
        let turns = all.indices.map { i in i == 0 ? [] : slots(all[i - 1], all[i], way: way(line, i)) }
        var plan = Plan(line: line, room: room, cards: all, turns: turns, whole: line.timed && stands.count > 1 ? card(line.words.indices, in: area, sung: false) : nil)
        // (A long one may go on above and below the block, clear of the menu bar.)
        let long = room.stage.height + min(room.reach.height * 0.8, room.stage.height * 0.1)
        let strip = CGRect(x: right ? one.maxX + screen.width * 0.022 : one.minX - side + screen.width * 0.028, y: room.block.midY - long / 2, width: side - screen.width * 0.050, height: long)
        plan.voices = line.answers.map { voice($0, line, face, room, in: strip, right: right) }
        for i in plan.voices.indices.dropLast() { plan.voices[i].goes = min(plan.voices[i].goes, max((line.answers[i].words.last?.start ?? 0) + 0.2, line.answers[i + 1].start - 0.42)) }
        return plan
    }

    /// An answer down the strip beside the block, in as many lines as it is largest in.
    private static func voice(_ answer: PosterLine.Answer, _ line: PosterLine, _ face: CTFont, _ room: PosterRoom, in strip: CGRect, right: Bool) -> Voice {
        let types = answer.words.map { PosterType.set($0.text.uppercased(), face, tracking: LyricScript.keepsSyllables($0.text) ? 0.03 : 0.016, curve: 7) }
        let boxes = types.map(\.box), gap = 0.26, cap = max(0.5, types.map { -$0.box.minY }.max() ?? 0.7), lead = 1.34 * cap
        var best: (size: Double, rows: [Range<Int>]) = (0, [])
        for count in 1...min(3, max(1, types.count)) {
            let rows = PosterRows.share(boxes.map { $0.width + gap }, count), long = rows.map { $0.reduce(-gap) { $0 + boxes[$1].width + gap } }.max() ?? 1
            let size = min(strip.height / long, strip.width / (cap + lead * Double(count - 1)), room.picture.height * 0.095 / cap)
            if size > best.size * 1.08 { best = (size, rows) }
        }
        var own = line, spoken: [Voice.Spoken] = []
        own.words = answer.words; own.answers = []
        let size = best.size, turned = !line.rightToLeft
        // Where the feet of the line nearest to them stand: at the block, or, to its left, as far off as all the lines are deep.
        let deep: Double = (cap + lead * Double(best.rows.count - 1)) * size, feet: Double = right ? strip.minX : turned ? strip.maxX - deep : strip.maxX
        for (r, row) in best.rows.enumerated() {
            let long = row.reduce(-gap) { $0 + boxes[$1].width + gap } * size
            // It reads down, and its lines from right to left (the other way round in a script that is written so).
            let foot = Double(best.rows.count - 1 - r) * lead * size
            var x = -long / 2
            for i in line.rightToLeft ? row.reversed() : Array(row) {
                let base = PosterPoint(x - boxes[i].minX * size, -foot), middle = PosterPoint(feet, strip.midY), at = middle + Voice.place(base, turned)
                let letters = types[i].letters.enumerated().compactMap { n, letter -> Letter? in
                    var own = letter
                    own.x = 0; own.outline = letter.outline.map { $0.map { Voice.place($0, turned) } }
                    return made(own, of: answer.words[i].id, n, row: 0, type: types[i], at: at + Voice.place(PosterPoint(letter.x, 0), turned) * size, em: size)
                }
                let a = at + Voice.place(PosterPoint(boxes[i].minX, boxes[i].minY), turned) * size, b = at + Voice.place(PosterPoint(boxes[i].maxX, boxes[i].maxY), turned) * size
                spoken.append(.init(word: answer.words[i], type: types[i], at: at, size: size, letters: letters, box: CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))))
                x += (boxes[i].width + gap) * size
            }
        }
        spoken.sort { $0.word.id < $1.word.id }
        for k in spoken.indices { let n = Double(max(1, spoken[k].letters.count - 1)); for i in spoken[k].letters.indices { spoken[k].letters[i].along = Double(i) / n } }
        return Voice(after: answer.after, line: own, spoken: spoken, right: right, goes: answer.end + 0.35)
    }

    /// The turns go one way and the other by turns, and on through the song.
    nonisolated static func way(_ line: PosterLine, _ card: Int) -> Double { (card + line.seed) % 2 == 0 ? 1 : -1 }

    /// The shorter word's letters shared out along the longer; those left over have none to turn into. Rows likewise, so that no letter goes from one to another further than it must.
    static func slots(_ a: Card, _ b: Card, way: Double, solid: ((Cut, Cut) -> Solid)? = nil) -> [Slot] {
        func share(_ n: Int, over m: Int) -> [Int?] {
            var out = [Int?](repeating: nil, count: m)
            for j in 0..<n { out[n == m ? j : min(m - 1, Int((Double(j) + 0.5) * Double(m) / Double(n)))] = j }
            return out
        }
        func rows(_ card: Card) -> [[Int]] { (0...(card.letters.last?.row ?? 0)).map { row in card.letters.indices.filter { card.letters[$0].row == row } } }
        let one = rows(a), two = rows(b), count = max(one.count, two.count)
        var slots: [Slot] = []
        for (row, (i, j)) in zip(share(one.count, over: count), share(two.count, over: count)).enumerated() {
            let from = i.map { one[$0] } ?? [], to = j.map { two[$0] } ?? [], m = max(from.count, to.count)
            for (n, (p, q)) in zip(share(from.count, over: m), share(to.count, over: m)).enumerated() where p != nil || q != nil {
                var slot = Slot(from: p.map { from[$0] }, to: q.map { to[$0] }, row: row, along: Double(n) / Double(max(1, m - 1)))
                if let p = slot.from, let q = slot.to, a.letters[p].picture == nil, b.letters[q].picture == nil {
                    let front = a.letters[p].cut, side = b.letters[q].cut
                    slot.solid = solid?(front, side) ?? Solid(front: front, side: side, way: way)
                }
                slots.append(slot)
            }
        }
        return slots
    }

    /// Words in rows as wide as `area`, as many rows as give the largest type, about its middle.
    /// `reads`: their readings, no taller than `most` and no smaller than `least`.
    /// (`share`, `slim`: how tall they are, in ems of the words, and how tall one is that must be fitted to its word.)
    private static func set(_ words: [(word: PosterLine.Word, type: PosterType)], reads: [PosterType?] = [], most: Double = 0, least: Double = 0, share: Double? = nil, slim: Double = 0.25, in area: CGRect, square: Bool, rightToLeft: Bool) -> Card {
        guard !words.isEmpty else { return Card(spots: [], letters: [], box: .zero) }
        // A reading's height and the space above it, in ems of the row it is under.
        let read = share ?? 0.34, above = 0.105
        func foot(_ row: Range<Int>) -> Double { row.contains { reads.indices.contains($0) && reads[$0] != nil } ? read + above : 0 }
        let gap = square ? 0.18 : 0.24
        // A word has the room its reading needs to be read.
        let inks = words.indices.map { i in max(words[i].type.box.width, words.count > 1 && reads.indices.contains(i) ? reads[i].map { $0.box.width / $0.cap * slim } ?? 0 : 0) }
        // Round letters go a hair past a capital; only what goes well past it needs more room.
        let heads = words.map { -$0.type.box.minY - $0.type.cap < 0.04 ? $0.type.cap : -$0.type.box.minY }, feet = words.map { $0.type.box.maxY > 0.04 ? $0.type.box.maxY : 0 }
        var best: (score: Double, rows: [Range<Int>], ems: [Double], space: Double) = (-1, [], [], 0)
        for count in 1...min(8, words.count) {
            let rows = PosterRows.share(inks.map { $0 + gap }, count)
            let widths = rows.map { row in row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1) }
            let least = area.width / (widths.max() ?? 1)
            // No row out of all proportion to the others.
            var ems = widths.map { min(area.width / $0, least * (square ? 1.4 : 2.4)) }
            var talls = zip(rows, ems).map { row, em in ((row.map { heads[$0] }.max() ?? 0.7) + (row.map { feet[$0] }.max() ?? 0) + foot(row)) * em }
            var space = max(0.10 * talls.reduce(0, +) / Double(rows.count), 0.05 * (ems.max() ?? 0))
            let fit = min(1, area.height / (talls.reduce(0, +) + space * Double(rows.count - 1)))
            ems = ems.map { $0 * fit }; talls = talls.map { $0 * fit }; space *= fit
            let ink = zip(zip(widths, ems), talls).reduce(0) { $0 + $1.0.0 * $1.0.1 * $1.1 }
            let score = ink / pow(max(1, (ems.max() ?? 1) / (ems.min() ?? 1) / 1.8), 0.8)
            if score > best.score { best = (score, rows, ems, space) }
        }
        // Large type does not want its reading as much larger: then there is more room for the word.
        if share == nil, let em = best.ems.max(), best.rows.contains(where: { foot($0) > 0 }), read * em > most * 1.02 {
            return set(words, reads: reads, most: most, least: least, share: max(0.12, most / em), slim: min(slim, most / em), in: area, square: square, rightToLeft: rightToLeft)
        }
        // And with small type it wants it larger, or it could not be read.
        if words.count > 1, let em = best.ems.min(), best.rows.contains(where: { foot($0) > 0 }), slim < 0.55, slim * em < least * 0.98 {
            let more = min(0.56, least / em * 1.12)
            return set(words, reads: reads, most: most, least: least, share: max(read, more), slim: more, in: area, square: square, rightToLeft: rightToLeft)
        }
        let talls = zip(best.rows, best.ems).map { row, em in (head: (row.map { heads[$0] }.max() ?? 0.7) * em, foot: ((row.map { feet[$0] }.max() ?? 0) + foot(row)) * em) }
        var y = area.midY - (talls.reduce(0) { $0 + $1.head + $1.foot } + best.space * Double(best.rows.count - 1)) / 2
        var spots: [Spot] = [], letters: [Letter] = [], under: [Reading] = []
        for (r, row) in best.rows.enumerated() {
            let em = best.ems[r], full = (row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1)) * em
            var x = area.midX - full / 2
            y += talls[r].head
            for i in rightToLeft ? row.reversed() : Array(row) {
                let (word, type) = words[i], at = PosterPoint(x + ((inks[i] - type.box.width) / 2 - type.box.minX) * em, y)
                var path = Path()
                for (n, letter) in type.letters.enumerated() {
                    guard let made = made(letter, of: word.id, n, row: r, type: type, at: at, em: em) else { continue }
                    path.addPath(made.path, transform: CGAffineTransform(translationX: made.at.x, y: made.at.y))
                    letters.append(made)
                }
                let box = CGRect(x: at.x + type.box.minX * em, y: at.y + type.box.minY * em, width: type.box.width * em, height: type.box.height * em)
                let margin = min(0.07 * em, best.rows.count > 1 ? best.space * 0.42 : .infinity)
                spots.append(Spot(word: word, type: type, at: at, size: em, path: path, box: box, tile: box.insetBy(dx: -margin, dy: -margin)))
                if reads.indices.contains(i), let type = reads[i] {
                    let top = y + ((row.map { feet[$0] }.max() ?? 0) + above) * em
                    under.append(reading(type, of: word, tall: read * em, wide: words.count == 1 ? max(box.width, area.width * 0.30) : inks[i] * em, middle: box.midX, top: top, row: r))
                }
                x += (inks[i] + gap) * em
            }
            y += talls[r].foot + best.space
        }
        return Card(spots: spots.sorted { $0.word.id < $1.word.id }, letters: letters, box: spots.reduce(CGRect.null) { $0.union($1.box) }, reads: under.sorted { $0.word.id < $1.word.id })
    }

    /// A reading as wide as its word: spaced out to its edges, unless that would leave the letters standing alone.
    private static func reading(_ type: PosterType, of word: PosterLine.Word, tall: Double, wide: Double, middle: Double, top: Double, row: Int) -> Reading {
        var type = type
        let size = min(tall / type.cap, wide / type.box.width), n = type.letters.count, spare = wide / size - type.box.width
        if n > 1, spare > 0 {
            let each = min(spare / Double(n - 1), 0.14)
            for i in type.letters.indices { type.letters[i].x += each * Double(i) }
            type.advance += each * Double(n - 1); type.box = PosterType.inked(type.letters)
        }
        let at = PosterPoint(middle - type.box.midX * size, top + type.cap * size)
        var path = Path(), letters: [Letter] = []
        for (k, letter) in type.letters.enumerated() {
            guard let made = made(letter, of: word.id, k, row: row, type: type, at: at, em: size) else { continue }
            path.addPath(made.path, transform: CGAffineTransform(translationX: made.at.x, y: made.at.y)); letters.append(made)
        }
        let cap = type.cap * size
        return Reading(word: word, type: type, at: at, size: size, path: path, letters: letters, middle: at.y - cap / 2, half: cap * 0.66, row: row,
                       box: CGRect(x: at.x + type.box.minX * size, y: at.y + type.box.minY * size, width: type.box.width * size, height: type.box.height * size))
    }

    private static func made(_ letter: PosterType.Letter, of word: Int, _ index: Int, row: Int, type: PosterType, at: PosterPoint, em: Double) -> Letter? {
        var one = letter; one.x = 0
        let ink = PosterType.inked([one]), middle = PosterPoint(ink.midX, ink.midY)
        guard !letter.outline.isEmpty || letter.picture != nil else { return nil }
        let outline = letter.outline.map { $0.map { ($0 - middle) * em } }
        var path = Path(), area = 0.0
        for contour in outline {
            path.addLines(contour.map { CGPoint(x: $0.x, y: $0.y) }); path.closeSubpath()
            var own = 0.0
            for i in contour.indices { let a = contour[i], b = contour[(i + 1) % contour.count]; own += a.x * b.y - b.x * a.y }
            if abs(own) > abs(area) { area = own }
        }
        return Letter(word: word, index: index, row: row, at: at + (middle + PosterPoint(letter.x, 0)) * em, size: em * type.cap, tall: ink.height * em, path: path, outline: outline, wound: area < 0 ? -1 : 1,
                      cut: Cut.of(letter, ink: ink, unit: type.cap), along: min(1, max(0, (letter.x + middle.x - type.box.minX) / type.box.width)),
                      picture: letter.picture.map { (letter.text, $0.width * em * 0.9) })
    }

    // MARK: The show

    /// Away quickly, softly home, and home for good: a spring's tail would keep a word stirring while it is read.
    nonisolated static func glide(_ x: Double) -> Double {
        let t = pow(min(1, max(0, x)), 0.70)
        return t * t * t * (t * (6 * t - 15) + 10)
    }
    /// For a letter that turns away to nothing: ever quicker, so that it does not linger edge on as a thread.
    nonisolated static func away(_ x: Double) -> Double { let t = min(1, max(0, x / 0.72)); return t * t * (1.6 - 0.6 * t) }

    /// A card coming on: from when, and how long its turn takes.
    struct Coming { var start: Double, move: Double; var there: Double { start + move } }

    /// When card `i` of a line comes. `from`: when the stage is handed over; with none a line is first drawn a moment before it is sung.
    static func coming(_ i: Int, of plan: Plan, from: Double?) -> Coming {
        let line = plan.line
        func onset(_ i: Int) -> Double { line.timed ? plan.cards[i].spots[0].word.start : line.start }
        let sung = onset(i), after = i + 1 < plan.cards.count ? onset(i + 1) - sung : 0.6, before = i > 0 ? sung - onset(i - 1) : 0.7
        guard i > 0 || from != nil else { return Coming(start: line.start - 0.04, move: 0.18) }
        // As long as there is time for, and there a moment after the word begins.
        let room = min(after, before), move = min(0.40, max(0.20, 0.68 * room), 0.9 * room), start = sung + min(0.34 * move, 0.085) - move
        guard i == 0, let from, from > start else { return Coming(start: start, move: move) }
        return Coming(start: from, move: min(move, max(0.12, sung + 0.085 - from)))
    }

    /// A line's cards in time. The line before and the line after work the hand-over out of the same two plans.
    struct Show {
        var comes: [Coming]
        /// When the whole line comes together; nil where there is no time to take it in (`PosterWhole`).
        var whole: Coming?
        /// The next line's first card, or nil: this one goes by itself, from `ends`.
        var next: Coming?
        var ends: Double

        @MainActor init(_ plan: Plan, after: Plan?, comes from: Double?, goes: Double?, exit: Double) {
            comes = plan.cards.indices.map { BothWaysLayout.coming($0, of: plan, from: from) }
            if let goes, let after, !after.cards.isEmpty { next = BothWaysLayout.coming(0, of: after, from: goes) }
            ends = next?.start ?? goes ?? exit
            guard plan.whole != nil, let last = comes.last else { return }
            let start = max(PosterWhole.read(plan.line), last.there + 0.12)
            if PosterWhole.fits(plan.line, from: start, move: BothWaysLayout.gathers, leaves: ends, last: next == nil) { whole = Coming(start: start, move: BothWaysLayout.gathers) }
        }
        /// Whether a whole line stands at the end: its letters have none to turn into, and turn away.
        func endsWhole(_ plan: Plan) -> Bool { whole != nil || !plan.line.timed }
    }

    /// A letter in a turn, 0 to 1. `along`: how far down the line of those that set out one after the other.
    nonisolated static func turned(_ along: Double, _ coming: Coming, at t: Double, out: Bool = false) -> Double {
        let x = (t - coming.start - lag * coming.move * along) / ((1 - lag) * coming.move)
        return out ? away(x) : glide(x)
    }

    /// Where a letter is on its way from one place to the next, and how it is turned.
    struct Pose: Equatable { var at: PosterPoint, size: Double, tall: Double, turn: Double, tip: Double }

    nonisolated static func pose(_ a: Letter?, _ b: Letter?, _ u: Double, hurry: Double = 1) -> Pose {
        guard let p = a ?? b, let q = b ?? a else { return Pose(at: .zero, size: 0, tall: 0, turn: 0, tip: 0) }
        let swell = 1 - shrink * sin(u * .pi)
        return Pose(at: p.at + (q.at - p.at) * u, size: (p.size + (q.size - p.size) * u) * swell, tall: (p.tall + (q.tall - p.tall) * u) * swell, turn: u * .pi / 2, tip: tip * hurry * sin(u * .pi))
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.cards.isEmpty else { return }
        let t = stage.time, show = Show(here, after: after, comes: stage.comes, goes: stage.goes, exit: stage.exitStart), paint = Paint(pen)
        spoken(here, at: t, ends: show.ends, still: stage.reduceMotion, opacity: stage.fades, with: &pen)
        if stage.reduceMotion {
            // Each word stands from its onset; nothing turns.
            if let i = here.cards.indices.last(where: { t >= (here.line.timed ? here.cards[$0].spots[0].word.start : here.line.start) - 0.001 }) { stand(here.cards[i], paint, 1, &pen) }
            return
        }
        guard let first = show.comes.first, t >= first.start else { return }
        let whole = show.whole.flatMap { t >= $0.start ? $0 : nil }, i = show.comes.lastIndex { t >= $0.start } ?? 0, card = whole != nil ? here.whole! : here.cards[i]
        if t >= show.ends {
            if let next = show.next {
                // The next line's first word turns out of this one's last, and is drawn by its own line; a whole line turns away by itself.
                if t < next.there { roll(card.reads, [], next, t, &pen) }
                if show.endsWhole(here), t < next.there { leave(card, next, t, paint, stage.fades, &pen) }
            } else { leave(card, Coming(start: show.ends, move: 0.42), t, paint, stage.fades, &pen); roll(card.reads, [], Coming(start: show.ends, move: 0.42), t, opacity: stage.fades, &pen) }
            return
        }
        if let whole {
            if t < whole.there { gather(here.cards[i], card, whole, t, paint, &pen); roll(here.cards[i].reads, card.reads, whole, t, &pen) } else { stand(card, paint, 1, &pen) }
            return
        }
        guard t < show.comes[i].there else { stand(card, paint, 1, &pen); return }
        if i > 0 { turn(here.cards[i - 1], card, here.turns[i], way(here.line, i), show.comes[i], t, paint, paint, &pen); roll(here.cards[i - 1].reads, card.reads, show.comes[i], t, &pen); return }
        guard let before, let comes = stage.comes, let line = stage.before, let last = before.cards.last,
              !Show(before, after: here, comes: nil, goes: comes, exit: comes).endsWhole(before) else { arrive(card, first, t, paint, &pen); roll([], card.reads, first, t, &pen); return }
        // Across the line change: the old word in its own line's colours.
        var old = PosterPen(context: pen.context, ink: pen.ink, line: line, time: t, scale: pen.scale)
        old.dry = pen.dry
        let way = way(here.line, 0)
        turn(last, card, Crossing.slots(last, card, way: way), way, first, t, Paint(old), paint, &pen)
        roll([], card.reads, first, t, &pen)
    }

    /// The bars under the words rolling over a quarter, each letter's part of
    /// them after the one before: the old readings go up over the top as the
    /// new ones come from below. Where there is another to come the bar is on
    /// its way from the one's place to the other's. (Tiles are the words' only.)
    private static func roll(_ a: [Reading], _ b: [Reading], _ coming: Coming, _ t: Double, opacity: Double = 1, _ pen: inout PosterPen) {
        guard !a.isEmpty || !b.isEmpty else { return }
        var bare = pen; bare.tiles = false
        let paint = Paint(bare)
        let all = glide((t - coming.start) / coming.move), right = pen.line.rightToLeft
        for (reads, others, comes) in [(a, b, false), (b, a, true)] {
            for read in reads {
                let other = others.isEmpty ? nil : others.min { abs($0.row - read.row) < abs($1.row - read.row) }, far = comes ? 1 - all : all
                let middle = read.middle + ((other?.middle ?? read.middle) - read.middle) * far, half = read.half * (1 + ((other?.half ?? read.half) / read.half - 1) * far)
                for letter in read.letters {
                    let u = turned(right ? 1 - letter.along : letter.along, coming, at: t), seen = comes ? sin(u * .pi / 2) : cos(u * .pi / 2), off = comes ? cos(u * .pi / 2) : -sin(u * .pi / 2)
                    guard seen > 0.02 else { continue }
                    // It faces down as it comes, and up as it goes: out of the light, and into it.
                    let colour = paint.shade(paint.colour(letter, gone: comes ? 0 : u))(comes ? 0.2 + 0.8 * seen : 0.75 + 0.25 * seen, 1)
                    pen.fill(letter.path.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: seen, tx: letter.at.x, ty: middle + (letter.at.y - read.middle) * seen + half * off)), .color(colour), opacity)
                }
            }
        }
    }

    /// The voices behind the lead: every word turns out of the block's side as
    /// it is sung, and all of them back into it when they have been heard.
    private static func spoken(_ plan: Plan, at t: Double, ends: Double, still: Bool, opacity: Double, with pen: inout PosterPen) {
        guard !plan.voices.isEmpty else { return }
        let sung = plan.line.words.last { t >= $0.start }?.id ?? -1, now = plan.voices.last { $0.after <= sung }
        for voice in plan.voices {
            // (Where nothing moves the time stands at the lead's newest word: they come with that.)
            if still { guard voice.after == now?.after, sung - voice.after < 2 else { continue } }
            var own = PosterPen(context: pen.context, ink: pen.ink, line: voice.line, time: still ? max(t, voice.goes) : t, scale: pen.scale, still: still)
            own.dry = pen.dry
            let out = Coming(start: max(min(voice.goes, ends), (voice.spoken.last?.word.start ?? 0) + 0.15), move: 0.34), paint = Paint(own)
            for k in voice.spoken.indices {
                let one = voice.spoken[k], into = into(voice, k)
                guard still || t > into.start && t < out.there else { continue }
                if still || t >= into.there && t < out.start { own.word(one.type, one.word, opacity: opacity) { voice.map(k, $0) }; continue }
                let card = Card(spots: [], letters: one.letters, box: one.box), leaving = t >= out.start
                leaves(card, paint, &own, opacity: opacity, skip: []) { n in (turned(one.letters[n].along, leaving ? out : into, at: t, out: leaving), !leaving) }
            }
        }
    }
    /// When a word of an answer turns into sight.
    nonisolated static func into(_ voice: Voice, _ k: Int) -> Coming {
        let word = voice.spoken[k].word, before = k > 0 ? word.start - voice.spoken[k - 1].word.start : 0.5, move = min(0.32, max(0.16, 0.8 * before))
        return Coming(start: word.start + 0.06 - move, move: move)
    }

    // MARK: A break

    /// The music as something heavy follows it. The bands jump up at a beat,
    /// which a block of letters cannot: here they push it, and it comes and goes with its own weight.
    struct Weight {
        private(set) var bands = [Double](repeating: 0, count: PosterRest.bandCount)
        private var speeds = [Double](repeating: 0, count: PosterRest.bandCount), at = -Double.infinity, takes = Double.nan

        /// `hz`: how quickly it answers. The same moment twice changes nothing.
        mutating func follow(_ rest: PosterRest, hz: Double) {
            let dt = rest.time - at, goals = bands.indices.map { rest.voice(Double($0) / Double(PosterRest.bandCount - 1)) }
            // (After a jump in the song it starts anew.)
            guard rest.takes == takes, dt > -0.1, dt < 0.6 else { bands = goals; speeds = speeds.map { _ in 0 }; at = rest.time; takes = rest.takes; return }
            guard dt > 0 else { return }
            let w = 2 * .pi * hz, fade = exp(-w * dt)
            for i in bands.indices {
                let off = bands[i] - goals[i], push = speeds[i] + w * off
                bands[i] = goals[i] + (off + push * dt) * fade; speeds[i] = (speeds[i] - w * push * dt) * fade
            }
            at = rest.time
        }
        /// As `PosterRest.voice`.
        func voice(_ slot: Double) -> Double {
            let at = min(1, max(0, slot)) * Double(bands.count - 1), i = min(bands.count - 2, Int(at)), u = at - Double(i)
            return bands[i] * (1 - u) + bands[i + 1] * u
        }
    }
    private static var weight = Weight()

    /// How far a letter `along` its row has turned `since` seconds into a break
    /// that has `left` to go, in quarters: again and again one, slowly, and flat
    /// between. The letters go one after the other: from the one side, from the
    /// other, from the middle outwards, from both ends to the middle.
    nonisolated static func quarters(_ along: Double, since: Double, left: Double) -> Double {
        let every = 5.6, turns = 3.0, late = 1.9, first = 0.9
        // (Those that would not be done before the letters leave are left out.)
        let most = left.isFinite ? max(0, ((since + left - 2.9 - first - turns - late) / every).rounded(.down) + 1) : .infinity
        let t = since - first
        guard t > 0 else { return 0 }
        func one(_ n: Double) -> Double {
            let along = [along, 1 - along, abs(2 * along - 1), 1 - abs(2 * along - 1)][Int(n) % 4], x = min(1, max(0, (t - n * every - late * along) / turns))
            return x * x * (3 - 2 * x)
        }
        let n = min(most - 1, (t / every).rounded(.down))
        return n < 0 ? 0 : n + one(n)
    }
    /// When the letter `along` leaves, before the end of a break: the first of
    /// them nearly `leaving` before it, the last just in time, and how long it takes.
    nonisolated static func leaves(_ along: Double, span: Double) -> Coming {
        let move = min(0.46, 0.4 * span), over = min(2.3, 0.75 * span) - move
        return Coming(start: -move - over * (1 - along), move: move)
    }
    /// How far it has turned in all, in quarters: the slow turns, and the letter
    /// opening on its own part of the music.
    /// (`read`: how far along it is as they leave; `from`: when it starts.)
    nonisolated static func turned(_ along: Double, read: Double, voice: Double, on rest: PosterRest, from: Double = 0) -> Double {
        let leaving = rest.gives.isFinite ? Easing.smoothstep((rest.left + leaves(read, span: rest.span).start) / 0.7) : 1
        let opens = min(0.46, 0.62 * voice) * Easing.smoothstep((rest.since - from) / min(0.8, 0.3 * rest.span)) * leaving, slow = quarters(along, since: rest.since, left: rest.left)
        // (Between two quarters both ways are open to it: less of the one leaves room for the other.)
        return slow + opens * (1 - 0.55 * sin((slow - slow.rounded(.down)) * .pi))
    }

    /// A letter that reads the same from both sides, as it is cut for the breaks.
    private static var twins: [ObjectIdentifier: (cut: Cut, solid: Solid)] = [:]
    private static func twin(_ cut: Cut) -> Solid {
        if let known = twins[ObjectIdentifier(cut)] { return known.solid }
        if twins.count > 80 { twins.removeAll(keepingCapacity: true) }
        let solid = Solid(front: cut, side: cut, way: 1)
        twins[ObjectIdentifier(cut)] = (cut, solid)
        return solid
    }

    /// The letters of the line before stand where they stood, and turn: each is
    /// cut as itself both ways, so whichever way it has gone round it can be
    /// read. In the end they turn away one after the other. Before the first
    /// line there are those of its first word.
    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let t = rest.time, line = before ?? after
        guard let line, let last = before != nil ? line.cards.last : line.cards.first else { return }
        let paint = Paint(pen)
        var card = last
        if let before {
            let show = Show(before, after: nil, comes: nil, goes: nil, exit: rest.takes)
            // (Where nothing moves the line does not come together either.)
            if show.whole != nil, !rest.reduceMotion, let whole = before.whole { card = whole }
            spoken(before, at: t, ends: rest.gives - 0.6, still: rest.reduceMotion, opacity: rest.reduceMotion && rest.gives.isFinite ? Easing.smoothstep(rest.left / 1.4) : 1, with: &pen)
        }
        if rest.reduceMotion {
            var there = rest.gives.isFinite ? Easing.smoothstep(rest.left / 1.4) : 1
            if before == nil { there *= Easing.smoothstep(rest.since / 1.4); card.reads = [] }
            stand(card, paint, there, &pen)
            return
        }
        roll(before == nil ? [] : card.reads, [], Coming(start: rest.takes, move: min(0.6, 0.35 * rest.span)), t, &pen)
        weight.follow(rest, hz: 1.3)
        // The music goes over them from one side to the other, the deep notes to the left; they leave as they are read.
        let right = line.line.rightToLeft, rows = Double((card.letters.last?.row ?? 0) + 1), count = Double(max(1, card.letters.count - 1))
        var turns: [(row: Int, turn: Double)] = [], comes: [Double] = []
        for (n, letter) in card.letters.enumerated() {
            let read = Double(right ? card.letters.count - 1 - n : n) / count, leaves = leaves(read, span: rest.span)
            let gone = rest.gives.isFinite ? away((-rest.left - leaves.start) / leaves.move) : 0, come = before == nil ? glide((rest.since - 0.15 - 0.45 * read) / 0.6) : 1
            let turn = come < 1 ? 0 : turned(slot(letter, card, rows), read: read, voice: weight.voice(slot(letter, card, rows)), on: rest, from: before == nil ? 1.2 : 0)
            turns.append((letter.row, gone > 0 ? gone : turn - turn.rounded(.down))); comes.append(gone > 0 ? -1 : come)
        }
        for n in order(turns, 1) {
            let letter = card.letters[n], u = turns[n].turn, colour = paint.colour(letter), shade = paint.shade(colour)
            if comes[n] < 1 {
                var leaf = Leaves(); let going = comes[n] < 0, pose = pose(going ? letter : nil, going ? nil : letter, going ? u : comes[n])
                leaf.add(letter, pose, 1, comes: !going); leaf.fill(shade, &pen)
                picture(letter, pose.at, pose.size, going ? cos(pose.turn) : sin(pose.turn), pen)
            } else if letter.picture != nil { picture(letter, letter.at, letter.size, 1, pen) }
            else if u > 0.002, u < 0.998 { twin(letter.cut).fill(pose(letter, letter, u), 1, shade, shade, &pen) }
            else { pen.fill(letter.path.applying(CGAffineTransform(translationX: letter.at.x, y: letter.at.y)), .color(Paint.plain(colour))) }
        }
    }
    /// Where a letter is among the notes: from side to side, the lower rows a little on.
    private static func slot(_ letter: Letter, _ card: Card, _ rows: Double) -> Double {
        min(1, max(0, (letter.at.x - card.box.minX) / max(1, card.box.width))) * (rows > 1 ? 0.86 : 1) + (rows > 1 ? 0.14 * Double(letter.row) / (rows - 1) : 0)
    }

    /// Read: the plain outline, one fill a word.
    private static func stand(_ card: Card, _ paint: Paint, _ opacity: Double, _ pen: inout PosterPen) {
        for spot in card.spots {
            if pen.tiles { pen.fill(Path(spot.tile), .color(pen.ink.tileColour), opacity); pen.fill(spot.path, .color(pen.ink.tileText), opacity) }
            else { pen.fill(spot.path, pen.shading(pen.coat(spot.word, waiting: 1), spot.type) { spot.at + $0 * spot.size }, opacity) }
        }
        for letter in card.letters where letter.picture != nil { picture(letter, letter.at, letter.size, opacity, pen) }
        for read in card.reads { pen.fill(read.path, pen.shading(pen.coat(read.word, waiting: 1), read.type) { read.at + $0 * read.size }, opacity) }
    }

    private static func picture(_ letter: Letter, _ at: PosterPoint, _ size: Double, _ opacity: Double, _ pen: PosterPen) {
        guard let picture = letter.picture, !pen.dry, opacity > 0.01 else { return }
        var copy = pen.context
        copy.opacity *= opacity
        copy.draw(Text(picture.text).font(.system(size: max(1, picture.size * size / letter.size))), at: CGPoint(x: at.x, y: at.y))
    }

    /// One card turning into the next.
    private static func turn(_ a: Card, _ b: Card, _ slots: [Slot], _ way: Double, _ coming: Coming, _ t: Double, _ old: Paint, _ new: Paint, _ pen: inout PosterPen) {
        let hurry = min(1, max(0.35, coming.move / 0.30)), back = pen.line.rightToLeft
        func u(_ n: Int) -> Double { let s = slots[n]; return turned(back ? 1 - s.along : s.along, coming, at: t, out: s.to == nil) }
        if pen.tiles { tiles(a, b, glide((t - coming.start) / coming.move), &pen) }
        for n in order(slots.indices.map { (slots[$0].row, u($0)) }, way) {
            let slot = slots[n], from = slot.from.map { a.letters[$0] }, to = slot.to.map { b.letters[$0] }, u = u(n), pose = pose(from, to, u, hurry: hurry)
            let front = from.map { old.colour($0, gone: u) }, side = to.map { new.colour($0) }
            if let solid = slot.solid, let front, let side, u > 0.002, u < 0.998 {
                solid.fill(pose, way, old.shade(front), new.shade(side), &pen)
            } else if let letter = from == nil ? to : to == nil ? from : u < 0.5 ? from : to, let colour = from == nil ? side : to == nil ? front : u < 0.5 ? front : side {
                // Read, or with no other to turn into.
                let alone = from == nil || to == nil, paint = from == nil ? new : old
                if !alone { pen.fill(letter.path.applying(CGAffineTransform(translationX: letter.at.x, y: letter.at.y)), .color(Paint.plain(colour))); continue }
                var leaves = Leaves(); leaves.add(letter, pose, way, comes: from == nil)
                leaves.fill(paint.shade(colour), &pen); picture(letter, pose.at, pose.size, from == nil ? sin(pose.turn) : cos(pose.turn), pen)
            }
        }
    }

    /// From the farthest to the nearest: the lowest row first, for the feet of those above come nearer than its heads. Two neighbours turned less than half way: the one the new side comes in from is nearer; past that, the other.
    nonisolated static func order(_ turns: [(row: Int, turn: Double)], _ way: Double) -> [Int] {
        var rows: [[Int]] = [], out: [Int] = [], held: [Int] = []
        for n in turns.indices {
            held.append(n)
            let goesOn = n + 1 < turns.count && turns[n + 1].row == turns[n].row
            if !(goesOn && (turns[n].turn + turns[n + 1].turn < 1) == (way > 0)) { out += held.reversed(); held = [] }
            if !goesOn { rows.append(out); out = [] }
        }
        return Array(rows.reversed().joined())
    }

    /// Letters with none before them, turning in from edge on.
    private static func arrive(_ card: Card, _ coming: Coming, _ t: Double, _ paint: Paint, _ pen: inout PosterPen) {
        if pen.tiles { for spot in card.spots { pen.fill(Path(spot.tile), .color(pen.ink.tileColour), glide((t - coming.start) / coming.move)) } }
        let right = pen.line.rightToLeft
        leaves(card, paint, &pen, skip: []) { n in (turned(n, of: card, coming, t, right: right), true) }
    }
    /// Read from the right, they set out from the right.
    private static func turned(_ n: Int, of card: Card, _ coming: Coming, _ t: Double, right: Bool, out: Bool = false) -> Double {
        let along = Double(n) / Double(max(1, card.letters.count - 1))
        return turned(right ? 1 - along : along, coming, at: t, out: out)
    }

    /// Letters with none after them, turning away.
    private static func leave(_ card: Card, _ next: Coming, _ t: Double, _ paint: Paint, _ opacity: Double, _ pen: inout PosterPen) {
        if pen.tiles { for spot in card.spots { pen.fill(Path(spot.tile), .color(pen.ink.tileColour), opacity * (1 - away((t - next.start) / next.move))) } }
        let right = pen.line.rightToLeft
        leaves(card, paint, &pen, opacity: opacity, skip: []) { n in (turned(n, of: card, next, t, right: right, out: true), false) }
    }

    /// The last word goes to its place in the line, and the others turn in about it.
    private static func gather(_ last: Card, _ whole: Card, _ coming: Coming, _ t: Double, _ paint: Paint, _ pen: inout PosterPen) {
        let own = Swift.Set(last.spots.map(\.word.id)), right = pen.line.rightToLeft, u = { (n: Int) in turned(n, of: whole, coming, t, right: right) }
        if pen.tiles { for spot in whole.spots where !own.contains(spot.word.id) { pen.fill(Path(spot.tile), .color(pen.ink.tileColour), glide((t - coming.start) / coming.move)) } }
        leaves(whole, paint, &pen, skip: own) { n in (u(n), true) }
        for spot in whole.spots where own.contains(spot.word.id) {
            guard let was = last.spots.first(where: { $0.word.id == spot.word.id }) else { continue }
            if pen.tiles { pen.fill(Path(between(was.tile, spot.tile, glide((t - coming.start) / coming.move))), .color(pen.ink.tileColour)) }
            var path = Path(), box = CGRect.null
            for (n, letter) in whole.letters.enumerated() where letter.word == spot.word.id {
                guard let from = last.letters.first(where: { $0.word == letter.word && $0.index == letter.index }) else { continue }
                let u = u(n), at = from.at + (letter.at - from.at) * u, k = 1 + (from.size / letter.size - 1) * (1 - u)
                path.addPath(letter.path, transform: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: at.x, ty: at.y))
                box = box.union(CGRect(x: at.x, y: at.y, width: 0, height: 0).insetBy(dx: -letter.size * k / 3, dy: -letter.tall * k / 2))
                picture(letter, at, letter.size * k, 1, pen)
            }
            let type = spot.type.box
            pen.fill(path, pen.tiles ? .color(pen.ink.tileText) : pen.shading(pen.coat(spot.word, waiting: 1), spot.type) { p in
                PosterPoint(box.minX + (p.x - type.minX) / type.width * box.width, box.minY + (p.y - type.minY) / type.height * box.height) })
        }
    }

    /// Letters that are leaves, a word at a time: their edges in one fill, their faces in the next.
    private static func leaves(_ card: Card, _ paint: Paint, _ pen: inout PosterPen, opacity: Double = 1, skip: Swift.Set<Int>, _ turn: (Int) -> (Double, comes: Bool)) {
        var n = 0
        while n < card.letters.count {
            let word = card.letters[n].word
            var leaves = Leaves(), colours: (sum: SIMD3<Double>, count: Double) = (.zero, 0), pictures: [(Letter, Pose, Double)] = []
            while n < card.letters.count, card.letters[n].word == word {
                let letter = card.letters[n], (u, comes) = turn(n)
                n += 1
                guard !skip.contains(word) else { continue }
                let pose = pose(comes ? nil : letter, comes ? letter : nil, u)
                leaves.add(letter, pose, 1, comes: comes)
                colours.sum += paint.colour(letter, gone: comes ? 0 : u); colours.count += 1
                if letter.picture != nil { pictures.append((letter, pose, comes ? sin(pose.turn) : cos(pose.turn))) }
            }
            guard colours.count > 0 else { continue }
            leaves.fill(paint.shade(colours.sum / colours.count), &pen, opacity)
            for (letter, pose, there) in pictures { picture(letter, pose.at, pose.size, there * opacity, pen) }
        }
    }

    private static func between(_ a: CGRect, _ b: CGRect, _ u: Double) -> CGRect {
        CGRect(x: a.minX + (b.minX - a.minX) * u, y: a.minY + (b.minY - a.minY) * u, width: a.width + (b.width - a.width) * u, height: a.height + (b.height - a.height) * u)
    }
    private static func tiles(_ a: Card, _ b: Card, _ u: Double, _ pen: inout PosterPen) {
        // Each of the new ones comes out of the old one nearest it; the old ones are under them all the way.
        for i in 0..<max(a.spots.count, b.spots.count) {
            pen.fill(Path(between(a.spots[min(i, a.spots.count - 1)].tile, b.spots[min(i, b.spots.count - 1)].tile, u)), .color(pen.ink.tileColour))
        }
    }

    // MARK: Light

    /// A line's words' colours at a moment.
    struct Paint {
        private var coats: [(rest: SIMD3<Double>, sung: SIMD3<Double>, sweeps: Bool, far: Double)] = []
        private var dark: Double, tiled: Bool, right: Bool

        @MainActor init(_ pen: PosterPen) {
            dark = pen.tiles ? 1 : pen.ink.dark; tiled = pen.tiles; right = pen.line.rightToLeft
            func plain(_ colour: Color) -> SIMD3<Double> { let c = colour.resolve(in: pen.context.environment); return SIMD3(Double(c.red), Double(c.green), Double(c.blue)) }
            if tiled { let c = plain(pen.ink.tileText); coats = pen.line.words.map { _ in (c, c, false, 1) }; return }
            coats = pen.line.words.map { word in
                let coat = pen.coat(word, waiting: 1), rest = plain(coat.sample.rest)
                return (rest, coat.sample.sweeps ? plain(coat.sample.sung) : rest, coat.sample.sweeps, coat.sung)
            }
        }
        /// A letter's colour. Turned away before it has been sung to its end, the colour runs on through it (`gone`).
        func colour(_ letter: Letter, gone: Double = 0) -> SIMD3<Double> {
            guard coats.indices.contains(letter.word) else { return SIMD3(1, 1, 1) }
            let coat = coats[letter.word]
            guard coat.sweeps else { return coat.rest }
            let far = coat.far + (1 - coat.far) * gone
            if far <= 0 { return coat.rest }
            let share = min(1, max(0, (-0.06 + 1.12 * far + 0.06 - (right ? 1 - letter.along : letter.along)) / 0.12))
            return coat.rest + (coat.sung - coat.rest) * share
        }
        /// How a colour is in the light: from what is turned away from it to its full self. Deeper as it darkens, as a painted thing is in the shade; dark type on a light wallpaper, paler.
        func shade(_ colour: SIMD3<Double>) -> Shade {
            let c = pointwiseMin(SIMD3(repeating: 1), pointwiseMax(SIMD3(), colour))
            let deep = SIMD3(pow(c.x, 1.9), pow(c.y, 1.9), pow(c.z, 1.9)) * 0.36, pale = c + (1 - c) * 0.5
            return Shade(full: c, least: deep * (1 - dark) + pale * dark)
        }
        static func plain(_ c: SIMD3<Double>) -> Color { Color(.sRGB, red: c.x, green: c.y, blue: c.z) }
    }
    struct Shade {
        var full: SIMD3<Double>, least: SIMD3<Double>
        /// `light` 0 to 1; `much`: how much the light tells at all, nothing where the letter is flat to be read.
        func callAsFunction(_ light: Double, _ much: Double) -> Color { let k = (1 - light) * much; return Paint.plain(full + (least - full) * k) }
    }

    /// From the upper left, a little before the stage.
    nonisolated static let sun = simd_normalize(SIMD3(-0.55, -0.75, 0.62))
    /// How much of it falls on a wall. `n`: the way it faces, across its letter and down; `across`: the sun's share across.
    nonisolated static func light(_ n: PosterPoint, _ across: Double) -> Double { min(1, 0.36 + 0.76 * max(0, n.x * across + n.y * sun.y)) }
    /// The sun as the front letter's walls and as the side letter's have it.
    nonisolated static func across(_ turn: Double, _ way: Double) -> (front: Double, side: Double) { (sun.x * cos(turn) - way * sun.z * sin(turn), sun.x * sin(turn) + way * sun.z * cos(turn)) }
    nonisolated static func much(_ turn: Double) -> Double { min(1, max(0, 1.6 * sin(2 * turn))) }

    /// The three ways of a turned letter as they are seen: across the front letter, across the side one, and down.
    struct Lens {
        var x: PosterPoint, u: PosterPoint, y: PosterPoint, top: PosterPoint
        init(_ pose: Pose, _ way: Double) {
            let s = sin(pose.turn), c = cos(pose.turn), tipped = sin(pose.tip)
            x = PosterPoint(c, -way * s * tipped) * pose.size; u = PosterPoint(s, way * c * tipped) * pose.size; y = PosterPoint(0, pose.tall * cos(pose.tip))
            top = pose.at - y / 2
        }
    }

    /// Letters with no other in them: plates.
    private struct Leaves {
        var edges = Path(), faces = Path(), light = 0.0, rim = 0.0, turn = 0.0, count = 0.0

        mutating func add(_ letter: Letter, _ pose: Pose, _ way: Double, comes: Bool) {
            // As thick as a plate, and nothing at all once it stands edge on. One that comes is a side letter without a front.
            let lens = Lens(pose, way), wide = comes ? lens.u : lens.x
            guard (comes ? sin(pose.turn) : cos(pose.turn)) > 0.02 else { return }
            let deep = comes ? lens.x : lens.u, thick = BothWaysLayout.leaf * (comes ? sin(pose.turn) : cos(pose.turn)), near = deep * thick * (comes ? -way : way), down = lens.y / letter.tall, over = wide / letter.size
            faces.addPath(letter.path, transform: CGAffineTransform(a: over.x, b: over.y, c: down.x, d: down.y, tx: pose.at.x + near.x, ty: pose.at.y + near.y))
            let long = simd_length(near)
            if long > 0.25 {
                // The edge from the back to the front, and a hair on beneath the face.
                let back = pose.at - near, on = pose.at + near * (1 + min(1, 0.7 / long)), side = (over.x * down.y - over.y * down.x) * letter.wound
                func at(_ p: PosterPoint, _ from: PosterPoint) -> CGPoint { let q = from + over * p.x + down * p.y; return CGPoint(x: q.x, y: q.y) }
                for ring in letter.outline {
                    let n = ring.count
                    func seen(_ i: Int) -> Bool { let d = ring[(i + 1) % n] - ring[i % n], e = over * d.x + down * d.y; return (e.x * near.y - e.y * near.x) * side > 0 }
                    guard let start = (0..<n).first(where: { seen($0) && !seen($0 + n - 1) }) else { continue }
                    var run: [Int] = []
                    func close() { if run.count > 1 { edges.addLines(run.map { at(ring[$0], back) } + run.reversed().map { at(ring[$0], on) }); edges.closeSubpath() }; run = [] }
                    for i in start..<start + n { if seen(i) { if run.isEmpty { run.append(i % n) }; run.append((i + 1) % n) } else { close() } }
                    close()
                }
            }
            let sun = BothWaysLayout.across(pose.turn, way)
            light += BothWaysLayout.light(PosterPoint(comes ? -way : way, 0), comes ? sun.front : sun.side); rim += BothWaysLayout.light(PosterPoint(comes ? way : -way, -0.5), comes ? sun.side : sun.front)
            turn += BothWaysLayout.much(pose.turn); count += 1
        }

        func fill(_ shade: Shade, _ pen: inout PosterPen, _ opacity: Double = 1) {
            guard count > 0 else { return }
            pen.fill(edges, .color(shade(rim / count, turn / count)), opacity)
            pen.fill(faces, .color(shade(light / count, turn / count)), opacity)
        }
    }

    /// Solids from one line's last word to the next one's first: neither line's plan knows the other, so they are made as they are first needed.
    @MainActor private enum Crossing {
        private struct Key: Hashable { let front: ObjectIdentifier, side: ObjectIdentifier, way: Double }
        /// (With the two letters themselves: they are known by where they lie in memory, and one that had been let go could
        /// leave its place, and so this solid, to another letter.)
        private static var known: [Key: (front: Cut, side: Cut, solid: Solid)] = [:]
        static func slots(_ a: Card, _ b: Card, way: Double, solid: ((Cut, Cut) -> Solid)? = nil) -> [Slot] {
            if known.count > 40 { known.removeAll(keepingCapacity: true) }
            return BothWaysLayout.slots(a, b, way: way) { front, side in
                let key = Key(front: ObjectIdentifier(front), side: ObjectIdentifier(side), way: way)
                if let made = known[key] { return made.solid }
                let solid = Solid(front: front, side: side, way: way)
                known[key] = (front, side, solid)
                return solid
            }
        }
    }
}

extension BothWaysLayout {
    // MARK: A letter cut

    /// A letter as a carver marks it: cut into level runs, each with a left and a
    /// right edge, for being seen from the upper left or from the upper right.
    final class Cut {
        /// Each letter is cut once, whatever word it is in.
        @MainActor private static var known: [Int: Cut] = [:]
        @MainActor static func of(_ letter: PosterType.Letter, ink: CGRect, unit: Double) -> Cut {
            var hasher = Hasher(); hasher.combine(letter.text); hasher.combine(letter.outline.count); hasher.combine(ink.width); hasher.combine(ink.minY); hasher.combine(unit)
            let key = hasher.finalize()
            if let cut = known[key] { return cut }
            if known.count > 600 { known.removeAll(keepingCapacity: true) }
            let cut = Cut(letter.outline, box: ink, unit: unit)
            known[key] = cut
            return cut
        }

        /// `s` from the letter's own top (0) to its foot (1). The ways its two
        /// edges face, for the piece that comes down to here and the one that goes on.
        struct Rung { var s: Double, low: Double, high: Double, lowDown: PosterPoint, lowUp: PosterPoint, highDown: PosterPoint, highUp: PosterPoint }
        struct Run {
            var rungs: [Rung], layer: Int, thin: Bool
            /// Where it touches a run drawn after it: it goes on a hair beneath that one.
            var seams: [(a: SIMD3<Double>, b: SIMD3<Double>)] = [] // s, low, high
            /// The same for its own two walls, where they go on past its end.
            var lowUp: End? = nil, lowDown: End? = nil, highUp: End? = nil, highDown: End? = nil
            func at(_ s: Double) -> (low: Double, high: Double) {
                var i = 0; while i + 2 < rungs.count, rungs[i + 1].s <= s { i += 1 }
                let a = rungs[i], b = rungs[i + 1], t = (s - a.s) / max(1e-9, b.s - a.s)
                return (a.low + (b.low - a.low) * t, a.high + (b.high - a.high) * t)
            }
            var top: Double { rungs[0].s }; var foot: Double { rungs[rungs.count - 1].s }
        }
        struct End { var s: Double, x: Double, n: PosterPoint }
        struct Cap { var s: Double, low: Double, high: Double, layer: Int }
        struct Side { var runs: [Run], caps: [Cap], layers: Int }
        /// Seen from the upper left, and from the upper right.
        private(set) var left = Side(runs: [], caps: [], layers: 0), right = Side(runs: [], caps: [], layers: 0)

        private struct Span { var low0: Double, low1: Double, high0: Double, high1: Double, nl0: PosterPoint, nl1: PosterPoint, nh0: PosterPoint, nh1: PosterPoint, thin = false }

        /// `outline`: closed contours, y down. `unit`: what x is measured by, from the ink's middle.
        init(_ outline: [[PosterPoint]], box: CGRect, unit: Double) {
            struct Line { var a: PosterPoint, b: PosterPoint, na: PosterPoint, nb: PosterPoint, way: Int, own: Double }
            var lines: [Line] = [], levels: [Double] = []
            let tall = max(1e-6, box.height)
            for contour in outline {
                // Points that make no difference are left out.
                var ring: [PosterPoint] = []
                for i in contour.indices {
                    let p = contour[i], q = contour[(i + 1) % contour.count]
                    if let last = ring.last {
                        let d = q - last, l = simd_length(d)
                        if simd_length(p - last) < 1e-5 { continue }
                        if l > 1e-6, abs(d.x * (p.y - last.y) - d.y * (p.x - last.x)) / l < 0.0007 * unit, simd_dot(p - last, d) > 0, simd_dot(q - p, d) > 0 { continue }
                    }
                    ring.append(p)
                }
                guard ring.count > 2 else { continue }
                let c = ring.map { PosterPoint(($0.x - box.midX) / unit, ($0.y - box.minY) / unit) }, n = c.count
                let normals = c.indices.map { i -> PosterPoint in let d = c[(i + 1) % n] - c[i]; let l = max(1e-9, simd_length(d)); return PosterPoint(d.y, -d.x) / l }
                for i in c.indices {
                    let own = normals[i], last = normals[(i + n - 1) % n], next = normals[(i + 1) % n]
                    func soft(_ o: PosterPoint) -> PosterPoint { simd_dot(own, o) > 0.86 ? simd_normalize(own + o) : own }
                    let a = c[i], b = c[(i + 1) % n]
                    levels.append(a.y * unit / tall)
                    guard abs(a.y - b.y) > 1e-9 else { continue }
                    lines.append(a.y < b.y ? Line(a: a, b: b, na: soft(last), nb: soft(next), way: 1, own: own.x) : Line(a: b, b: a, na: soft(next), nb: soft(last), way: -1, own: own.x))
                }
            }
            guard !lines.isEmpty else { return }
            levels.sort()
            var cuts: [Double] = []
            for s in levels { if let l = cuts.last, s - l < 0.0008 { continue }; cuts.append(s) }
            if cuts[cuts.count - 1] < 0.9999 { if cuts.count > 1, 1 - cuts[cuts.count - 1] < 0.0008 { cuts[cuts.count - 1] = 1 } else { cuts.append(1) } }
            cuts[0] = 0
            // Tall bands are parted, for the layers' sake; what turns out needless goes again.
            var fine: [Double] = [0]
            for s in cuts.dropFirst() { let from = fine[fine.count - 1], parts = max(1, Int(((s - from) / 0.06).rounded(.up))); for k in 1...parts { fine.append(from + (s - from) * Double(k) / Double(parts)) } }
            let high = tall / unit
            var bands: [[Span]] = []
            for (s0, s1) in zip(fine, fine.dropFirst()) {
                let y0 = s0 * high, y1 = s1 * high, middle = (y0 + y1) / 2
                var hits: [(x: Double, line: Int)] = []
                for (i, l) in lines.enumerated() where l.a.y <= middle && l.b.y > middle { hits.append((l.a.x + (l.b.x - l.a.x) * (middle - l.a.y) / (l.b.y - l.a.y), i)) }
                hits.sort { $0.x < $1.x }
                func at(_ i: Int, _ y: Double) -> (Double, PosterPoint) { let l = lines[i], t = min(1, max(0, (y - l.a.y) / (l.b.y - l.a.y))); return (l.a.x + (l.b.x - l.a.x) * t, simd_normalize(l.na + (l.nb - l.na) * t)) }
                var spans: [Span] = [], wind = 0, from = 0
                for hit in hits {
                    let was = wind; wind += lines[hit.line].way
                    if was == 0 { from = hit.line } else if wind == 0 {
                        let a = at(from, y0), b = at(from, y1), c = at(hit.line, y0), d = at(hit.line, y1)
                        // Outwards, whichever way the face winds its letters.
                        func out(_ n: PosterPoint, _ line: Int, _ w: Double) -> PosterPoint { lines[line].own * w < 0 ? -n : n }
                        let span = Span(low0: a.0, low1: b.0, high0: max(a.0, c.0), high1: max(b.0, d.0), nl0: out(a.1, from, -1), nl1: out(b.1, from, -1), nh0: out(c.1, hit.line, 1), nh1: out(d.1, hit.line, 1))
                        if max(span.high0 - span.low0, span.high1 - span.low1) > 0.002 { spans.append(span) }
                    }
                }
                bands.append(spans)
            }
            // Where there is nothing at a height (the gap in an i), a leaf holds it together.
            for k in bands.indices where bands[k].isEmpty {
                let above = bands[..<k].last { !$0.isEmpty }?.last, below = bands[(k + 1)...].first { !$0.isEmpty }?.first
                let x = [above.map { ($0.low1 + $0.high1) / 2 }, below.map { ($0.low0 + $0.high0) / 2 }].compactMap { $0 }, m = x.reduce(0, +) / Double(max(1, x.count))
                bands[k] = [Span(low0: m, low1: m, high0: m, high1: m, nl0: [-1, 0], nl1: [-1, 0], nh0: [1, 0], nh1: [1, 0], thin: true)]
            }
            left = Self.side(bands, fine, high: high, flip: false)
            right = Self.side(bands, fine, high: high, flip: true)
        }

        /// How often a sight line that leaves a run toward an eye at the upper left (`flip`: upper right) comes to the letter again.
        private static func layers(_ bands: [[Span]], _ s: [Double], high: Double, flip: Bool) -> [[Int]] {
            var out = bands.map { [Int](repeating: 0, count: $0.count) }
            var low = Double.infinity, top = -Double.infinity
            for b in bands { for p in b { low = min(low, p.low0, p.low1); top = max(top, p.high0, p.high1) } }
            if flip { (low, top) = (-top, -low) }
            let step = 0.02, rates = [0.0, 0.15, 0.4, 0.85, 1.7, 3.6]
            var rays = rates.map { r in [(need: Int8, inside: Bool)](repeating: (-1, false), count: Int((top - low + r * high) / step) + 3) }
            for k in bands.indices {
                let order = flip ? Array(bands[k].indices.reversed()) : Array(bands[k].indices)
                // At its head and at its foot: under an overhang a sight line is out and in again within one band.
                for foot in [false, true] {
                    let y = (foot ? s[k + 1] - 1e-5 : s[k] + 1e-5) * high
                    let places = bands[k].map { p -> (Double, Double) in let t = p.thin ? 0.02 : 0, a = (foot ? p.low1 : p.low0) - t, b = (foot ? p.high1 : p.high0) + t; return flip ? (-b, -a) : (a, b) }
                    func bins(_ r: Int, _ p: (Double, Double)) -> Range<Int> {
                        let from = low - rates[r] * high, shift = rates[r] * y
                        let a = max(0, Int(((p.0 - shift - from) / step).rounded(.up))), b = Int(((p.1 - shift - from) / step).rounded(.down))
                        return a..<max(a, min(rays[r].count, b + 1))
                    }
                    var last = -1
                    for i in order {
                        var need = max(out[k][i], last + 1)
                        for r in rates.indices { for w in bins(r, places[i]) { let ray = rays[r][w]; need = max(need, Int(ray.need) + (ray.inside ? 0 : 1)) } }
                        out[k][i] = need; last = need
                    }
                    for r in rates.indices {
                        var at = 0
                        func gap(_ to: Int) { while at < min(to, rays[r].count) { rays[r][at].inside = false; at += 1 } }
                        for i in order { let b = bins(r, places[i]); gap(b.lowerBound); for w in b { rays[r][w] = (Int8(out[k][i]), true) }; at = max(at, b.upperBound) }
                        gap(rays[r].count)
                    }
                }
            }
            return out
        }

        private static func side(_ bands: [[Span]], _ s: [Double], high: Double, flip: Bool) -> Side {
            let layer = layers(bands, s, high: high, flip: flip)
            var side = Side(runs: [], caps: [], layers: (layer.flatMap { $0 }.max() ?? 0) + 1), own: [[Int]] = []
            let hair = 0.006, close = 0.002
            func rung(_ p: Span, _ s: Double, foot: Bool) -> Rung { foot ? Rung(s: s, low: p.low1, high: p.high1, lowDown: p.nl1, lowUp: p.nl1, highDown: p.nh1, highUp: p.nh1) : Rung(s: s, low: p.low0, high: p.high0, lowDown: p.nl0, lowUp: p.nl0, highDown: p.nh0, highUp: p.nh0) }
            for k in bands.indices {
                var here: [Int] = []
                let above = k > 0 ? bands[k - 1] : []
                func meets(_ a: Span, _ b: Span) -> Bool { min(a.high1, b.high0) - max(a.low1, b.low0) > 1e-4 || (a.thin && b.thin) }
                for (i, p) in bands[k].enumerated() {
                    let over = above.indices.filter { meets(above[$0], p) }
                    var run = -1
                    if over.count == 1, bands[k].filter({ meets(above[over[0]], $0) }).count == 1 {
                        let a = above[over[0]], id = own[k - 1][over[0]]
                        if a.thin == p.thin, abs(a.low1 - p.low0) < close, abs(a.high1 - p.high0) < close {
                            if side.runs[id].layer == layer[k][i] {
                                run = id
                                let n = side.runs[id].rungs.count - 1
                                side.runs[id].rungs[n].lowDown = p.nl0; side.runs[id].rungs[n].highDown = p.nh0
                                side.runs[id].rungs.append(rung(p, s[k + 1], foot: true))
                            }
                        }
                    }
                    if run < 0 { side.runs.append(Run(rungs: [rung(p, s[k], foot: false), rung(p, s[k + 1], foot: true)], layer: layer[k][i], thin: p.thin)); run = side.runs.count - 1 }
                    here.append(run)
                    for j in over where own[k - 1][j] != run && !p.thin && !above[j].thin {
                        // (Clear of the outline: two soft edges on one another there would show as a speck.)
                        let a = above[j], id = own[k - 1][j], both = max(a.low1, p.low0), end = min(a.high1, p.high0), clear = min(0.004, (end - both) / 4), low = both + clear, top = end - clear
                        // Whichever is drawn first goes on under the other.
                        let on = abs(a.low1 - p.low0) < close, over = abs(a.high1 - p.high0) < close
                        if layer[k][i] >= side.runs[id].layer {
                            let u = min(1, hair / max(1e-6, s[k] - s[k - 1]))
                            if on { side.runs[run].lowUp = End(s: s[k] - hair, x: a.low1 + (a.low0 - a.low1) * u, n: a.nl1) }
                            if over { side.runs[run].highUp = End(s: s[k] - hair, x: a.high1 + (a.high0 - a.high1) * u, n: a.nh1) }
                            side.runs[run].seams.append(([s[k], low, top], [s[k] - hair, max(low, a.low1 + (a.low0 - a.low1) * u), min(top, a.high1 + (a.high0 - a.high1) * u)]))
                        } else {
                            let t = min(1, hair / max(1e-6, s[k + 1] - s[k]))
                            if on { side.runs[id].lowDown = End(s: s[k] + hair, x: p.low0 + (p.low1 - p.low0) * t, n: p.nl0) }
                            if over { side.runs[id].highDown = End(s: s[k] + hair, x: p.high0 + (p.high1 - p.high0) * t, n: p.nh0) }
                            side.runs[id].seams.append(([s[k], low, top], [s[k] + hair, max(low, p.low0 + (p.low1 - p.low0) * t), min(top, p.high0 + (p.high1 - p.high0) * t)]))
                        }
                    }
                    // What of its top nothing stands on.
                    var at = p.low0
                    if !p.thin {
                        for a in above where !a.thin && a.high1 > p.low0 && a.low1 < p.high0 { if a.low1 - at > 0.0015 { side.caps.append(Cap(s: s[k], low: at, high: a.low1, layer: layer[k][i])) }; at = max(at, a.high1) }
                        if p.high0 - at > 0.0015 { side.caps.append(Cap(s: s[k], low: at, high: p.high0, layer: layer[k][i])) }
                    }
                }
                own.append(here)
            }
            // Rungs on a straight way are left out.
            for r in side.runs.indices {
                var kept: [Rung] = []; let all = side.runs[r].rungs
                for i in all.indices {
                    if i > 0, i + 1 < all.count, let a = kept.last {
                        let b = all[i + 1], t = (all[i].s - a.s) / (b.s - a.s)
                        if abs(a.low + (b.low - a.low) * t - all[i].low) < 0.0006, abs(a.high + (b.high - a.high) * t - all[i].high) < 0.0006, simd_dot(a.lowDown, all[i].lowDown) > 0.9995, simd_dot(a.highDown, all[i].highDown) > 0.9995 { continue }
                    }
                    kept.append(all[i])
                }
                side.runs[r].rungs = kept
            }
            return side
        }
    }

    // MARK: A solid

    /// Two letters in one piece of stone: from the front the one, from the side the other.
    struct Solid {
        struct Strip { var rungs: Range<Int32>, thinWall: Int8, thinRule: Bool }
        /// A place on a round wall: where on its letter, how high, and the way it faces above and below it.
        struct Mark { var w: Float, s: Float, up: SIMD2<Float>, down: SIMD2<Float> }
        /// What is filled at once. `front`: it shows the front letter (and is the side letter's wall).
        struct Fill {
            var front: Bool, turned: Double, cap = false
            var strips: [Strip] = []
            /// The way it faces, all of it; or for a round wall, the wall itself.
            var normal: PosterPoint
            var wall: [Mark] = []
            /// The farthest of the inner letter's layers in it.
            var depth = 0
        }
        private(set) var fills: [Fill] = []
        /// A wall is ruled straight across. Each rule: where it is on its own letter, at which height, and from where to where it runs along the other.
        private(set) var rungs: ContiguousArray<SIMD4<Float>> = []
        private let way: Double

        /// `way` 1: the side letter comes in from the left.
        init(front: Cut, side: Cut, way: Double) {
            self.way = way
            let A = way > 0 ? front.left : front.right, B = way > 0 ? side.right : side.left
            lay(A, B, front: true)
            let one = (fills, rungs); fills = []; rungs = []
            lay(B, A, front: false)
            if one.0.count <= fills.count { (fills, rungs) = one }
        }

        /// `A`'s limbs from the farthest, and on each what is cut of `B`; `front`: `A` is the front letter.
        private mutating func lay(_ A: Cut.Side, _ B: Cut.Side, front: Bool) {
            for la in stride(from: A.layers - 1, through: 0, by: -1) {
                let own = A.runs.filter { $0.layer == la }
                for lb in stride(from: B.layers - 1, through: 0, by: -1) {
                    for c in B.caps where c.layer == lb { cap(c, along: own, front: front, depth: lb) }
                    for b in B.runs where b.layer == lb { walls(of: b, along: own, front: front, depth: lb) }
                }
                for a in own { walls(of: a, along: B.runs, front: !front, depth: 0) }
                for c in A.caps where c.layer == la { cap(c, along: B.runs, front: !front, depth: 0) }
            }
        }

        private mutating func add(_ w: Double, _ s: Double, _ from: Double, _ to: Double) { rungs.append(SIMD4(Float(w), Float(s), Float(from), Float(to))) }

        private mutating func into(front: Bool, turned: Double, cap: Bool, normal: PosterPoint, depth: Int) -> Int {
            // Joins the last ones laid down, back to where the colour changes.
            for i in fills.indices.reversed() {
                guard fills[i].front == front else { break }
                if fills[i].wall.isEmpty, fills[i].turned == turned, fills[i].cap == cap, simd_dot(fills[i].normal, normal) > 0.996 { return i }
                if fills[i].depth > depth { break }
            }
            fills.append(Fill(front: front, turned: turned, cap: cap, normal: normal, depth: depth)); return fills.count - 1
        }

        private mutating func walls(of run: Cut.Run, along others: [Cut.Run], front: Bool, depth: Int) {
            for low in [true, false] {
                // Which way round it is seen from outside.
                let turned = (low ? 1.0 : -1) * (front ? -way : way)
                let r = run.rungs
                // The wall turned from the eye is seen only where it looks up.
                var pieces = (0..<r.count - 1).filter { i in turned > 0 || (low ? r[i].lowDown.y + r[i + 1].lowUp.y : r[i].highDown.y + r[i + 1].highUp.y) < -0.02 }
                while !pieces.isEmpty {
                    var end = 1; while end < pieces.count, pieces[end] == pieces[end - 1] + 1 { end += 1 }
                    let first = pieces[0], last = pieces[end - 1]; pieces.removeFirst(end)
                    var wall = (first...last + 1).map { i in (w: low ? r[i].low : r[i].high, s: r[i].s, up: low ? r[i].lowUp : r[i].highUp, down: low ? r[i].lowDown : r[i].highDown) }
                    let normal = wall[0].down
                    let straight = !wall.contains { (abs(simd_dot($0.up, normal)) < 0.996 && $0.s > wall[0].s) || (simd_dot($0.down, normal) < 0.996 && $0.s < wall[wall.count - 1].s) }
                    if first == 0, let on = low ? run.lowUp : run.highUp { wall.insert((on.x, on.s, on.n, on.n), at: 0) }
                    if last == r.count - 2, let on = low ? run.lowDown : run.highDown { wall.append((on.x, on.s, on.n, on.n)) }
                    var strips: [Strip] = []
                    for other in others {
                        let top = max(wall[0].s, other.top), foot = min(wall[wall.count - 1].s, other.foot)
                        if foot - top > 1e-6 {
                            let from = Int32(rungs.count)
                            var i = 0, j = 0, s = top
                            while true {
                                while i + 2 < wall.count, wall[i + 1].s <= s + 1e-9 { i += 1 }
                                while j + 2 < other.rungs.count, other.rungs[j + 1].s <= s + 1e-9 { j += 1 }
                                let a = wall[i], b = wall[i + 1], t = min(1, (s - a.s) / max(1e-9, b.s - a.s)), c = other.rungs[j], d = other.rungs[j + 1], u = min(1, (s - c.s) / max(1e-9, d.s - c.s))
                                add(a.w + (b.w - a.w) * t, s, c.low + (d.low - c.low) * u, c.high + (d.high - c.high) * u)
                                if s >= foot - 1e-9 { break }
                                s = min(foot, b.s > s + 1e-9 ? b.s : foot, d.s > s + 1e-9 ? d.s : foot)
                            }
                            strips.append(Strip(rungs: from..<Int32(rungs.count), thinWall: run.thin ? (low ? -1 : 1) : 0, thinRule: other.thin))
                        }
                        for seam in other.seams where !run.thin && min(seam.a.x, seam.b.x) >= wall[0].s - 1e-9 && max(seam.a.x, seam.b.x) <= wall[wall.count - 1].s + 1e-9 {
                            func at(_ s: Double) -> Double { var i = 0; while i + 2 < wall.count, wall[i + 1].s <= s { i += 1 }; return wall[i].w + (wall[i + 1].w - wall[i].w) * (s - wall[i].s) / max(1e-9, wall[i + 1].s - wall[i].s) }
                            let (a, b) = seam.a.x < seam.b.x ? (seam.a, seam.b) : (seam.b, seam.a), from = Int32(rungs.count)
                            add(at(a.x), a.x, a.y, a.z); add(at(b.x), b.x, b.y, b.z)
                            strips.append(Strip(rungs: from..<from + 2, thinWall: 0, thinRule: false))
                        }
                    }
                    guard !strips.isEmpty else { continue }
                    if straight || run.thin { fills[into(front: front, turned: turned, cap: false, normal: normal, depth: depth)].strips += strips }
                    else { fills.append(Fill(front: front, turned: turned, strips: strips, normal: normal, wall: wall.map { Mark(w: Float($0.w), s: Float($0.s), up: SIMD2<Float>($0.up), down: SIMD2<Float>($0.down)) }, depth: depth)) }
                }
            }
        }

        private mutating func cap(_ cap: Cut.Cap, along others: [Cut.Run], front: Bool, depth: Int) {
            var strips: [Strip] = []
            for other in others where other.top <= cap.s + 1e-6 && other.foot > cap.s + 1e-6 {
                let at = other.at(cap.s), from = Int32(rungs.count)
                add(cap.low, cap.s, at.low, at.high); add(cap.high, cap.s, at.low, at.high)
                strips.append(Strip(rungs: from..<from + 2, thinWall: 0, thinRule: other.thin))
            }
            guard !strips.isEmpty else { return }
            fills[into(front: front, turned: front ? way : -way, cap: true, normal: [0, -1], depth: depth)].strips += strips
        }

        // MARK: Filling

        /// What is seen of it, the farthest first: each piece whole, those nearer over it.
        func seen(_ pose: Pose, _ way: Double) -> [(fill: Int, path: Path)] {
            let lens = Lens(pose, way), thinX = BothWaysLayout.leaf * sin(pose.turn), thinU = BothWaysLayout.leaf * cos(pose.turn)
            var shown: [(fill: Int, path: Path)] = [], points: [CGPoint] = [], back: [CGPoint] = []
            points.reserveCapacity(128); back.reserveCapacity(64); shown.reserveCapacity(fills.count)
            for (index, fill) in fills.enumerated() {
                if fill.cap, pose.tip < 0.002 { continue }
                let across = fill.front ? lens.u : lens.x, rule = fill.front ? lens.x : lens.u, thinWall = fill.front ? thinU : thinX, thinRule = fill.front ? thinX : thinU
                var path = Path(), any = false
                for strip in fill.strips {
                    let shift = lens.top + across * (Double(strip.thinWall) * thinWall), reach = strip.thinRule ? thinRule : 0
                    func add(_ g: SIMD4<Float>) {
                        let wall = shift + across * Double(g.x) + lens.y * Double(g.y), p = wall + rule * (Double(g.z) - reach), q = wall + rule * (Double(g.w) + reach)
                        points.append(CGPoint(x: p.x, y: p.y)); back.append(CGPoint(x: q.x, y: q.y))
                    }
                    // Always the same way round, so that pieces that touch or overlap in one fill are one.
                    func close() {
                        guard points.count > 1 else { return }
                        if fill.turned > 0 { points.append(contentsOf: back.reversed()); path.addLines(points) } else { back.append(contentsOf: points.reversed()); path.addLines(back) }
                        path.closeSubpath(); any = true
                        points.removeAll(keepingCapacity: true); back.removeAll(keepingCapacity: true)
                    }
                    for i in Int(strip.rungs.lowerBound)..<Int(strip.rungs.upperBound) - 1 {
                        let a = rungs[i], b = rungs[i + 1]
                        guard Self.faces(across * Double(b.x - a.x) + lens.y * Double(b.y - a.y), rule, fill.turned) else { close(); continue }
                        if points.isEmpty { add(a) }
                        add(b)
                    }
                    close()
                }
                if any { shown.append((index, path)) }
            }
            return shown
        }

        /// Whether a wall that goes down by `down` is turned to the reader.
        private static func faces(_ down: PosterPoint, _ rule: PosterPoint, _ turned: Double) -> Bool { (rule.x * down.y - rule.y * down.x) * turned > 1e-9 }

        /// Fills it, over one fill of its whole outline, so that no light comes between two of its pieces.
        @MainActor func fill(_ pose: Pose, _ way: Double, _ front: Shade, _ side: Shade, _ pen: inout PosterPen) {
            let lens = Lens(pose, way), sun = BothWaysLayout.across(pose.turn, way), much = BothWaysLayout.much(pose.turn), shown = seen(pose, way)
            var under = Path()
            for one in shown { under.addPath(one.path) }
            pen.fill(under, .color(pose.turn < .pi / 4 ? front(0.4, much) : side(0.4, much)))
            for one in shown {
                let fill = fills[one.fill]
                pen.fill(one.path, shading(fill, lens, share: fill.front ? sun.side : sun.front, shade: fill.front ? front : side, much: much))
            }
        }

        /// A flat wall has one light. On a round one it changes straight across its rules and nowhere else: one gradient is all of it.
        private func shading(_ fill: Fill, _ lens: Lens, share: Double, shade: Shade, much: Double) -> GraphicsContext.Shading {
            let across = fill.front ? lens.u : lens.x, rule = fill.front ? lens.x : lens.u
            func light(_ n: PosterPoint) -> Double { BothWaysLayout.light(n, share) }
            guard !fill.wall.isEmpty else { return .color(shade(light(fill.normal), much)) }
            let way = PosterPoint(-rule.y, rule.x) / max(1e-9, simd_length(rule))
            let places = fill.wall.map { across * Double($0.w) + lens.y * Double($0.s) }
            var stops: [(at: Double, light: Double)] = []
            for i in 0..<fill.wall.count - 1 where Self.faces(places[i + 1] - places[i], rule, fill.turned) {
                stops.append((simd_dot(places[i], way), light(PosterPoint(fill.wall[i].down)))); stops.append((simd_dot(places[i + 1], way), light(PosterPoint(fill.wall[i + 1].up))))
            }
            if fill.turned < 0 { stops.reverse() }
            guard let first = stops.first, let last = stops.last, last.at - first.at > 0.05 else { return .color(shade(stops.first?.light ?? light(fill.normal), much)) }
            var kept: [Gradient.Stop] = [], was = 9.0, place = 0.0
            for (i, stop) in stops.enumerated() where i == stops.count - 1 || abs(stop.light - was) > 0.03 {
                // The light of a stretch left out ends where the next begins to change.
                if i > 0, i < stops.count - 1, abs(stops[i - 1].light - was) > 0.004 { place = max(place, (stops[i - 1].at - first.at) / (last.at - first.at)); kept.append(.init(color: shade(stops[i - 1].light, much), location: min(1, place))) }
                place = max(place, (stop.at - first.at) / (last.at - first.at)); was = stop.light
                kept.append(.init(color: shade(stop.light, much), location: min(1, place)))
            }
            let start = lens.top + way * (first.at), end = lens.top + way * (last.at)
            return .linearGradient(Gradient(stops: kept), startPoint: CGPoint(x: start.x, y: start.y), endPoint: CGPoint(x: end.x, y: end.y))
        }
    }
}
