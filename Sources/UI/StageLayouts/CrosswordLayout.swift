import CoreText
import SwiftUI
import simd

/// Crossword: each new word swings in out of the depth on a letter it shares
/// with one already there, like a door on its hinge, across and down in turn, and
/// the camera glides along. At the line's end the whole figure is shown.
///
/// The figure is laid out once a line (`CrosswordFigure`) and is never turned:
/// every letter stands upright, and what goes down is read from the top. (It used
/// to turn with every word, which stood those before it on end, bottom up. The
/// owner, 27 Dec 2026: "a word should never be read down to up", "and reading up
/// to down on words with an apostrophe is real bad".) So a word with an apostrophe
/// always goes across: over an earlier word that goes down, or in a row of its own
/// under the last one.
///
/// What goes with the words is in the figure too. A word's reading is a leaf on
/// it, level whichever way the word goes: hinged along the foot of one that
/// lies level, on the side of a column. A voice behind the lead goes down from it:
/// each of its words small, letter under letter, through a letter it shares with
/// the word being sung (with an apostrophe: in a row). In a break the figure
/// is a mobile: it hangs together by the letters its words share, every word a
/// door on the one it hangs on; and now and then they change over, like the
/// blades of scissors: what went across goes down, and what went down across.
enum CrosswordLayout: PosterLayout {
    static let timing = LyricComposition.crossword.posterTiming!
    static let restShare = 0.125
    nonisolated static let sets: PosterSets = .all

    /// One letter, in ems from the middle of its cell.
    struct Letter {
        var text: String
        /// With its own curves; and the curves cut into straight pieces, for the swing.
        var path: Path, outline: [[PosterPoint]]
        /// Not an outline (an emoji).
        var picture: CGRect?
        /// How far its ink (a square character's cell) goes from the middle.
        var half: Double, up: Double, down: Double
        /// Stands upright in a column too; and one of those that lies along it (ー).
        var square: Bool, lies: Bool
        /// What it may be crossed on: itself, without accent and case.
        var key: Character?
        /// The space before it, as the face has it.
        var gap: Double
    }

    /// A word in the figure.
    struct Bar {
        var word: PosterLine.Word, letters: [Letter]
        /// Down, not across.
        var falls: Bool
        /// The letter it shares with the word before (none: it hangs clear of it), and with the word after.
        var mine: Int?
        /// The word it hangs on; and those of its own letters that later words cross, and which word each is.
        var on = 0, crossed: [Int: Int] = [:]
        /// The letter of that word it hangs at.
        var peg = 0
        /// All of it upright (`stood`).
        var stood: Bool
        /// It has an apostrophe, and so never goes down; and how far under the word it hangs on it has a row of its own (0: it crosses it, or is beside it).
        var level = false, under = 0.0
        /// The rest of the camera it is sung in, and when it swings in.
        var stop = 0, from = 0.0, span = 0.4
        var read: Read?
    }

    /// A word's reading, a leaf on the word. `at`: where its first letter starts
    /// on its line, in the figure; `off`: how far that is from the hinge.
    struct Read {
        var type: PosterType, size: Double, at = PosterPoint(0, 0), off = 0.0, beside: Bool
        /// When the word comes that needs its place.
        var shuts = Double.infinity
        var long: Double { type.box.width * size }
        var tall: Double { type.cap * size }

        /// A point of its type in the figure, and how far that is from the hinge.
        func map(_ p: PosterPoint) -> (at: PosterPoint, out: PosterPoint, far: Double) {
            let x = (p.x - type.box.minX) * size, y = p.y * size
            return (at + PosterPoint(x, y), beside ? PosterPoint(1, 0) : PosterPoint(0, 1), off + (beside ? x : y))
        }
    }

    /// A word of an answer: small letters one under the other, from a letter of
    /// the lead (`level`: in a row, it has an apostrophe). As the camera goes on it swings to the next word sung.
    struct Hung {
        var answer: Int, word: PosterLine.Word, letters: [Letter], level: Bool
        var stations: [Station]
        /// When it swings in, and when it goes.
        var from: Double, goes: Double
        /// Whether one of its letters is the lead's.
        var shares: Bool { stations.contains { $0.shares != nil } }
    }
    /// Where a word of an answer hangs while the camera rests, on the stage: `y` its letters' middles along it, `x` its own across.
    struct Station {
        var stop: Int, cap: Double, x: Double, y: [Double]
        /// The lead's word it hangs on and the height it swings about, the
        /// middle of a letter there; and which of its own that letter is, if any.
        var on: Int, letter: Int, hinge: Double, shares: Int?
    }

    /// Where the camera rests from `from` on: a point of the figure in the
    /// middle of the stage, and points to an em.
    struct Stop { var from: Double, span: Double, first: Int, at: PosterPoint, zoom: Double }

    struct Plan {
        var line: PosterLine, room: PosterRoom
        var bars: [Bar], stops: [Stop], whole: Stop
        /// The figure as it is, and with its words changed over: what goes across as it goes down, and what goes down as it goes across.
        var level: CrosswordFigure.Setting, changed: CrosswordFigure.Setting
        /// The words of the voices behind the lead, and each answer as a line, for its colours.
        var hung: [Hung] = [], answers: [PosterLine] = []
        /// The same about the figure as a whole, for where nothing moves.
        var hungStill: [Hung] = []
    }

    // MARK: Setting

    /// Words nearer together than this are seen together, and so are more of them.
    nonisolated static let dwell = 0.285, together = 0.50
    /// Every letter stands upright, down as well as across, as in any crossword. (The owner,
    /// 27 Dec 2026: "isnt all text in a crossword right side up??" Until then only words of
    /// a letter or two did.) Not one that is wider than a cell, an emoji among them.
    nonisolated static func stood(_ letters: [Letter]) -> Bool { letters.allSatisfy { $0.half < 0.75 } }

    /// Which words go down: every other one, and the longer ones across where there is a choice, as they are smaller on end.
    /// Never one with an apostrophe: the word after it may go down then, and two in a row go across.
    nonisolated static func falls(_ long: [Double], level: [Bool], square: Bool) -> [Bool] {
        func from(_ first: Bool) -> [Bool] {
            var all: [Bool] = []
            for i in long.indices { all.append(long.count > 1 && !level[i] && (all.last.map { !$0 } ?? first)) }
            return all
        }
        func rows(_ falls: [Bool]) -> Int { zip(falls, falls.dropFirst()).filter { !$0 && !$1 }.count }
        func upended(_ falls: [Bool]) -> Double { zip(long, falls).reduce(0) { $0 + ($1.1 ? $1.0 * $1.0 : 0) } }
        let across = from(false), down = from(true)
        if square { return across }
        return rows(across) != rows(down) ? (rows(across) < rows(down) ? across : down) : upended(across) < upended(down) * 1.4 ? across : down
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let plan = plan(line, in: room, least: 0)
        // Readings are set in ems of their words: where those are small they are set again, large enough to be read.
        let least = room.picture.height * 0.028
        var more = 0.0, small = false
        for bar in plan.bars {
            guard let read = bar.read else { continue }
            let tall: Double = read.tall, high: Double = tall * plan.stops[bar.stop].zoom
            more = max(more, least / high * tall)
            if high < least * 0.98 { small = true }
        }
        return small ? Self.plan(line, in: room, least: min(0.60, more * 1.14)) : plan
    }

    /// `least`: how tall a reading is at the least, in ems of its word.
    private static func plan(_ line: PosterLine, in room: PosterRoom, least: Double) -> Plan {
        let words = line.words.map { CrosswordType.letters($0.text.uppercased()) }, n = words.count
        let level = line.words.map { PosterLine.hasApostrophe($0.text) }
        let falls = falls(words.map { $0.reduce(0) { $0 + 2 * $1.half } }, level: level, square: words.contains { $0.contains(where: \.square) })
        // A short word is no taller than leaves the ends of the one it crosses in sight; a chorus is larger.
        let wide = room.wide.width * 0.90, tall = room.block.height * 0.95, cap = room.block.height * (n == 1 ? (line.answers.isEmpty ? 0.80 : 0.58) : line.loud ? 0.74 : 0.64)
        // How little time there is to get to each word, 0 to 1.
        let hurry = (0..<n).map { i in line.timed && i > 0 ? 1 - Easing.smoothstep((line.words[i].start - line.words[i - 1].start - 0.22) / 0.26) : 0 }
        var reads = (0..<n).map { i in line.words[i].reading.map { read($0, of: words[i], beside: falls[i], least: least) } }
        let figure = CrosswordFigure(words: words, falls: falls, shape: room.wide.width / room.block.height, reach: wide / cap, hurry: hurry,
                                     more: reads.map { read in read.map { $0.beside ? (up: beside + $0.long, down: 0) : (up: 0, down: under + $0.tall) } ?? (0, 0) })

        var bars = (0..<n).map { Bar(word: line.words[$0], letters: words[$0], falls: falls[$0], mine: figure.links[$0].mine, on: figure.links[$0].from, peg: figure.links[$0].on, stood: stood(words[$0]), level: level[$0], under: figure.links[$0].under) }
        for (i, link) in figure.links.enumerated() where i > 0 && link.mine != nil { bars[link.from].crossed[link.on] = i }
        func view(_ which: Range<Int>, width: Double = wide, height: Double) -> (at: PosterPoint, zoom: Double) {
            let boxes = figure.level.boxes[which], low = boxes.reduce(PosterPoint(repeating: .infinity)) { simd_min($0, $1.low) }, high = boxes.reduce(PosterPoint(repeating: -.infinity)) { simd_max($0, $1.high) }
            let size = high - low, thin = which.count == 1 ? min(size.x, size.y) : 0.705
            return ((low + high) / 2, min(width / size.x, height / size.y, cap / max(0.705, thin)))
        }
        let all = view(0..<n, width: n > 1 ? room.wide.width * 0.98 : wide, height: room.block.height * 0.98)
        let whole = Stop(from: 0, span: 0.46, first: n - 1, at: all.at, zoom: all.zoom)

        // Which words are seen together.
        var groups: [Range<Int>] = []
        for i in 0..<n {
            // (A word with time to itself is not added to quick ones.)
            let own = i + 1 < n ? line.words[i + 1].start - line.words[i].start : line.words[i].length
            if let last = groups.last, !line.timed || line.words[i].start - line.words[last.lowerBound].start < line.real(last.count > 1 && own < line.real(dwell) ? together : dwell) { groups[groups.count - 1] = last.lowerBound..<(i + 1) } else { groups.append(i..<(i + 1)) }
        }
        var stops: [Stop] = []
        for (g, group) in groups.enumerated() {
            let i = group.lowerBound, start = line.words[i].start
            let before = i > 0 ? start - line.words[i - 1].start : 0.7, since = g > 0 ? start - line.words[groups[g - 1].lowerBound].start : 0.7
            let until = g + 1 < groups.count ? line.words[groups[g + 1].lowerBound].start - start : 0.6
            let (span, lead) = move(min(since, until), before: before)
            var seen = view(group, height: tall)
            if i > 0 {
                // The word before stays in the picture, as it is only just being read; and as
                // many more as cost it little, so that the camera draws back rather than wanders.
                seen = view((i - 1)..<group.upperBound, height: tall)
                let most = min(seen.zoom, stops[g - 1].zoom * 1.12)
                for first in stride(from: i - 2, through: 0, by: -1) { let more = view(first..<group.upperBound, height: tall); if more.zoom >= most * 0.97 || more.zoom >= whole.zoom * 1.35 { seen = more } else { break } }
                seen.zoom = min(seen.zoom, most)
            }
            stops.append(Stop(from: start - lead, span: span, first: i, at: seen.at, zoom: seen.zoom))
            for q in group {
                let gap = q > 0 ? line.words[q].start - line.words[q - 1].start : 0.7, next = q + 1 < n ? line.words[q + 1].start - line.words[q].start : 0.6
                let own = q == i ? (span, lead) : move(min(gap, next), before: gap)
                bars[q].stop = g; bars[q].from = line.words[q].start - own.1; bars[q].span = own.0
            }
        }
        // What hangs under a line of one word is seen with it: the two of them are in the middle together.
        if n == 1 {
            for answer in line.answers {
                let deep = min(0.36, small.upperBound * 1.24 * (Double(answer.words.map { $0.text.count }.max() ?? 0) - 0.3)) * room.picture.height
                for s in hosts(answer, stops) {
                    let box = figure.level.boxes[0], half = (box.high.y - box.low.y) / 2 * stops[s].zoom, up = min(deep / 2, max(0, room.stage.height / 2 + room.reach.height * 0.15 - half))
                    stops[s].at = view(0..<1, height: tall).at + PosterPoint(0, up / stops[s].zoom)
                }
            }
        }
        // Not much nearer than the whole figure: then that is looked at from the start.
        if let near = stops.map(\.zoom).max(), whole.zoom > near * 0.85 || !line.timed {
            stops = [Stop(from: stops[0].from, span: stops[0].span, first: 0, at: whole.at, zoom: whole.zoom)]
            for i in bars.indices { bars[i].stop = 0 }
        }
        for i in 0..<n where reads[i] != nil { place(&reads[i]!, i, bars, figure) }
        for i in 0..<n { bars[i].read = reads[i] }
        var plan = Plan(line: line, room: room, bars: bars, stops: stops, whole: whole, level: figure.level, changed: figure.changed)
        hang(&plan)
        return plan
    }

    // MARK: Readings

    /// The space between a word and its reading under it, and beside it.
    nonisolated static let under = 0.12, beside = 0.17

    /// A reading as wide as its word where that makes it neither small nor as
    /// large as the word; beside a column, of one size.
    private static func read(_ text: String, of word: [Letter], beside: Bool, least: Double) -> Read {
        let type = PosterType.set(PosterLine.poster(text).uppercased(), PosterFace.display(weight: 900, width: 92), tracking: 0.01), wide = max(0.1, type.box.width)
        let long = word.reduce(0) { $0 + $1.gap + 2 * $1.half }, size = beside ? min(0.36, max(0.24, 2.7 / wide * type.cap)) : min(0.36, max(0.22, long / wide * type.cap))
        return Read(type: type, size: max(size, least) / type.cap, beside: beside)
    }

    /// Where it is in the figure, and until when. Under the middle of its word
    /// or beside the middle of its column; where other words go through there,
    /// further along it, or on its other side.
    private static func place(_ read: inout Read, _ i: Int, _ bars: [Bar], _ figure: CrosswordFigure) {
        let bar = bars[i], setting = figure.level, letters = bar.letters, middle = (setting.starts[i] + setting.ends[i]) / 2
        let head = letters.map(\.up).max() ?? 0.35, foot = letters.map(\.down).max() ?? 0.35, side = letters.map(\.half).max() ?? 0.47, beside = read.beside
        var best = (cost: Double.infinity, at: read.at, off: 0.0, shuts: Double.infinity)
        func consider(_ at: PosterPoint, _ off: Double, _ cost: Double) {
            let low = PosterPoint(at.x, at.y - read.tall) - 0.04, high = PosterPoint(at.x + read.long, at.y) + 0.04
            func lies(_ k: Int) -> Bool { bars[k].letters.indices.contains { q in let p = setting.places[k][q], l = bars[k].letters[q]; return p.x + l.half > low.x && p.x - l.half < high.x && p.y + l.down > low.y && p.y - l.up < high.y } }
            // A word that comes later may need its place: the later the better.
            let shuts = bars.indices.filter { $0 > i && lies($0) }.map { bars[$0].from }.min() ?? .infinity
            let cost = cost + (bars.indices.contains { $0 < i && lies($0) } ? 6 : 0) + (shuts.isFinite ? 3 / (1 + 2 * max(0, shuts - bar.word.start)) : 0)
            if cost < best.cost - 1e-9 { best = (cost, at, off, shuts) }
        }
        if beside {
            for j in letters.indices {
                let y = setting.places[i][j].y + read.tall / 2, x = setting.places[i][j].x, far = abs(setting.places[i][j].y - middle.y) * 0.25
                consider(PosterPoint(x + side + Self.beside, y), Self.beside, far)
                consider(PosterPoint(x - side - Self.beside - read.long, y), -Self.beside - read.long, far + 0.5)
            }
        } else {
            let reach = max(0.3, (setting.ends[i].x - setting.starts[i].x) / 2)
            for step in 0...12 {
                let along = (step % 2 == 0 ? 1.0 : -1) * Double((step + 1) / 2) / 6 * reach, x = middle.x - read.long / 2 + along
                consider(PosterPoint(x, middle.y + foot + under + read.tall), under + read.tall, abs(along) * 0.35)
                consider(PosterPoint(x, middle.y - head - under), -under, abs(along) * 0.35 + 0.5)
            }
        }
        read.at = best.at; read.off = best.off; read.shuts = best.shuts
    }

    /// How far a word's reading is open: a little after its word, and shut
    /// before another word needs its place.
    static func opened(_ i: Int, in plan: Plan, at t: Double, _ now: Moment, still: Bool) -> Double {
        let bar = plan.bars[i]
        guard let read = bar.read, now.into[i] > 0 else { return 0 }
        if still { return t >= bar.word.start && t < read.shuts + 0.1 ? 1 : 0 }
        let opens = plan.line.timed ? glide(t - bar.from - 0.30 * bar.span, bar.span * 0.95) : now.into[i]
        return opens * (1 - glide(t - read.shuts, 0.20))
    }

    // MARK: Answers

    /// How tall the letters of an answer are, of the picture's height.
    nonisolated static let small = 0.038...0.080

    /// When an answer is there, from a moment before it is sung until it has been read.
    nonisolated static func heard(_ answer: PosterLine.Answer) -> (from: Double, to: Double) { (answer.start - 0.22, answer.end + 0.50) }
    /// The rests of the camera it is seen in.
    static func hosts(_ answer: PosterLine.Answer, _ stops: [Stop]) -> [Int] {
        let (from, to) = heard(answer)
        return stops.indices.filter { s in (s == 0 || stops[s].from < to) && (s + 1 == stops.count || stops[s + 1].from > from) }
    }

    /// The answers' words, each on a letter of what is being sung.
    private static func hang(_ plan: inout Plan) {
        let line = plan.line, bars = plan.bars
        guard !line.answers.isEmpty else { return }
        plan.answers = line.answers.map { answer in var own = line; own.words = answer.words; own.answers = []; return own }
        for (a, answer) in line.answers.enumerated() {
            let letters = answer.words.map { CrosswordType.letters($0.text.uppercased()) }, level = answer.words.map { PosterLine.hasApostrophe($0.text) }, hosts = hosts(answer, plan.stops), (from, to) = heard(answer)
            // One size for as long as it is there: what the tightest place takes.
            var most = plan.room.picture.height * small.upperBound, sets: [[Station]] = []
            for _ in 0..<2 {
                sets = []
                for s in hosts { sets.append(hang(letters, level, on: bars.indices.filter { bars[$0].stop == s }, there: bars.indices.filter { bars[$0].stop <= s }, plan.stops[s], stop: s, most: most, after: sets.last, plan)) }
                most = min(most, sets.flatMap { $0 }.map(\.cap).min() ?? most)
            }
            let still = hang(letters, level, on: Array(bars.indices), there: Array(bars.indices), plan.whole, stop: -1, most: plan.room.picture.height * small.upperBound, after: nil, plan)
            for (w, word) in answer.words.enumerated() {
                let own = sets.compactMap { $0.indices.contains(w) ? $0[w] : nil }
                if !own.isEmpty { plan.hung.append(Hung(answer: a, word: word, letters: letters[w], level: level[w], stations: own, from: max(from, word.start - 0.22), goes: to)) }
                if still.indices.contains(w) { plan.hungStill.append(Hung(answer: a, word: word, letters: letters[w], level: level[w], stations: [still[w]], from: from, goes: to)) }
            }
        }
        // One makes room for the next.
        for i in plan.hung.indices {
            guard let next = plan.hung.first(where: { $0.answer == plan.hung[i].answer + 1 }) else { continue }
            plan.hung[i].goes = min(plan.hung[i].goes, max(plan.hung[i].word.start + 0.3, next.from - 0.05))
        }
    }

    /// Words hung on the letters of the words `on`, clear of all that is
    /// `there` as `stop` has it: each from a letter it shares with them, its
    /// first, or under one; from left to right as they are sung. (`level`: in a row, over the lead or under it.)
    private static func hang(_ types: [[Letter]], _ level: [Bool], on: [Int], there: [Int], _ stop: Stop, stop index: Int, most: Double, after last: [Station]?, _ plan: Plan) -> [Station] {
        let room = plan.room, eye = rest(stop, plan), setting = plan.level, whole = room.picture.height
        let field = CGRect(x: room.screen.minX + room.screen.width * 0.03, y: -room.reach.height * 0.34, width: room.screen.width * 0.94, height: room.stage.height + room.reach.height * 0.90)
        func seen(_ p: PosterPoint) -> PosterPoint { room.middle + eye.hold + (p - eye.pin) * eye.zoom }
        struct Peg { var bar: Int, letter: Int, at: PosterPoint, box: CGRect, key: Character?, own: Bool, dear = 0.0 }
        var pegs: [Peg] = [], hard: [CGRect] = []
        for i in there {
            for (j, letter) in plan.bars[i].letters.enumerated() {
                let at = seen(setting.places[i][j]), box = CGRect(x: at.x - letter.half * eye.zoom, y: at.y - letter.up * eye.zoom, width: 2 * letter.half * eye.zoom, height: (letter.up + letter.down) * eye.zoom), own = on.contains(i)
                pegs.append(.init(bar: i, letter: j, at: at, box: box, key: letter.key, own: own, dear: own ? 0 : 0.7))
                hard.append(box)
            }
            if let read = plan.bars[i].read {
                let a = seen(read.map(PosterPoint(read.type.box.minX, -read.type.cap)).at), b = seen(read.map(PosterPoint(read.type.box.maxX, 0)).at)
                hard.append(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
            }
        }
        let down = hard.sorted { $0.minY < $1.minY }, up = hard.sorted { $0.maxY > $1.maxY }
        let owned = pegs.filter(\.own), lead = owned.reduce(CGRect.null) { $0.union($1.box) }
        guard let first = owned.first, !types.isEmpty else { return [] }
        // Where the lead has too few letters, or none that is free: between them and beside them.
        for k in 0..<13 {
            let x = field.minX + field.width * (Double(k) + 0.5) / 13
            pegs.append(.init(bar: first.bar, letter: -1, at: PosterPoint(x, lead.midY), box: CGRect(x: x - 1, y: lead.minY, width: 2, height: lead.height), key: nil, own: true, dear: 0.35))
        }
        struct Spot { var peg: Int, shares: Int?, boxes: [CGRect], y: [Double], x: Double, hinge: Double, cost: Double }
        struct Try { var spots: [Spot] = [], cost = 0.0 }
        var best: (cost: Double, spots: [Spot], cap: Double) = (.infinity, [], 0)
        // Always smaller than the words it hangs on.
        let least = whole * small.lowerBound, top = max(least, min(most, whole * small.upperBound, 0.60 * CrosswordType.cap * eye.zoom))
        var cap = top
        while cap >= least * 0.999 {
            let em = cap / CrosswordType.cap, gap = cap * 0.36
            var tries = [Try()]
            for (w, letters) in types.enumerated() {
                let row = level[w], pitch = CrosswordType.pitch(letters) * em, m = letters.count, half = (letters.map(\.half).max() ?? 0.4) * em
                var ideal: Double = lead.minX + lead.width * (Double(w) + 0.5) / Double(types.count)
                if let last, last.indices.contains(w) {
                    let there = last[w], first: Double = there.y.first ?? 0, final: Double = there.y.last ?? 0
                    ideal = row ? (first + final) / 2 : there.x
                }
                var spots: [Spot] = []
                func add(_ p: Int, _ shares: Int?, _ above: Int, _ below: Int, _ cost: Double) {
                    let peg = pegs[p], x = peg.at.x
                    var top = peg.box.minY - gap, foot = peg.box.maxY + gap
                    // Past a reading or another letter that is in between.
                    if shares == nil {
                        for box in down where box.minX < x + half && box.maxX > x - half && below > 0 && box.minY < foot + pitch && box.maxY + gap > foot { foot = box.maxY + gap }
                        for box in up where box.minX < x + half && box.maxX > x - half && above > 0 && box.maxY > top - pitch && box.minY - gap < top { top = box.minY - gap }
                    }
                    var boxes: [CGRect] = [], y = [Double](repeating: peg.at.y, count: m)
                    if above > 0 {
                        boxes.append(CGRect(x: x - half, y: top - Double(above) * pitch + (pitch - cap), width: 2 * half, height: Double(above) * pitch - (pitch - cap)))
                        for k in 0..<above { y[k] = top - cap / 2 - Double(above - 1 - k) * pitch }
                    }
                    if below > 0 {
                        boxes.append(CGRect(x: x - half, y: foot, width: 2 * half, height: Double(below) * pitch - (pitch - cap)))
                        for k in 0..<below { y[m - below + k] = foot + cap / 2 + Double(k) * pitch }
                    }
                    let near = boxes.map { $0.insetBy(dx: -cap * 0.24, dy: -cap * 0.12) }
                    guard boxes.allSatisfy(field.contains), !near.contains(where: { box in hard.contains { $0.intersects(box) } }) else { return }
                    spots.append(Spot(peg: p, shares: shares, boxes: boxes, y: y, x: x, hinge: peg.at.y, cost: cost + peg.dear + 0.9 * abs(x - ideal) / room.screen.width))
                }
                // In a row, its letters as they are set.
                var along: [Double] = [], long = 0.0
                for letter in letters { long += (along.isEmpty ? 0 : letter.gap + 0.03) * em + letter.half * em; along.append(long); long += letter.half * em }
                func lay(_ p: Int, _ from: Double, _ top: Double, _ cost: Double) {
                    let box = CGRect(x: from, y: top, width: long, height: cap), near = box.insetBy(dx: -cap * 0.24, dy: -cap * 0.12)
                    guard field.contains(box), !hard.contains(where: { $0.intersects(near) }) else { return }
                    spots.append(Spot(peg: p, shares: nil, boxes: [box], y: along.map { from + $0 }, x: top + cap / 2, hinge: from, cost: cost + 0.9 * abs(box.midX - ideal) / room.screen.width))
                }
                if row {
                    for p in pegs.indices {
                        let from = min(field.maxX - long, max(field.minX, pegs[p].at.x - long / 2))
                        var top = pegs[p].box.minY - gap, foot = pegs[p].box.maxY + gap
                        for box in down where box.minX < from + long && box.maxX > from && box.minY < foot + cap && box.maxY + gap > foot { foot = box.maxY + gap }
                        for box in up where box.minX < from + long && box.maxX > from && box.maxY > top - cap && box.minY - gap < top { top = box.minY - gap }
                        lay(p, from, foot, 0.55 + pegs[p].dear); lay(p, from, top - cap, 1.0 + pegs[p].dear)
                    }
                    if spots.isEmpty { for p in pegs.indices.suffix(13) { for step in 0..<8 { lay(p, min(field.maxX - long, max(field.minX, pegs[p].at.x - long / 2)), field.minY + (field.height - cap) * Double(step) / 7, 3) } } }
                }
                for p in pegs.indices where !row {
                    // (Without its first letter a short word is none.)
                    if m > 3, let key = pegs[p].key, letters[0].key == key { add(p, 0, 0, m - 1, 0) }
                    add(p, nil, 0, m, 0.55); add(p, nil, m, 0, 1.0)
                }
                // Where there is no room under the lead or over it: by itself, wherever there is.
                if spots.isEmpty, !row {
                    for p in pegs.indices.suffix(13) { for step in 0..<6 {
                        let high = Double(m) * pitch - (pitch - cap), y = field.minY + (field.height - high) * Double(step) / 5, box = CGRect(x: pegs[p].at.x - half, y: y, width: 2 * half, height: high), near = box.insetBy(dx: -cap * 0.24, dy: -cap * 0.12)
                        guard field.contains(box), !hard.contains(where: { $0.intersects(near) }) else { continue }
                        spots.append(Spot(peg: p, shares: nil, boxes: [box], y: (0..<m).map { y + cap / 2 + Double($0) * pitch }, x: pegs[p].at.x, hinge: y, cost: 3))
                    } }
                }
                var next: [Try] = []
                for t in tries {
                    for spot in spots {
                        let near = spot.boxes.map { $0.insetBy(dx: -cap * 0.42, dy: -cap * 0.2) }
                        guard !t.spots.contains(where: { old in old.peg == spot.peg || old.boxes.contains { a in near.contains { $0.intersects(a) } } }) else { continue }
                        // From left to right, and from the same line.
                        let order = t.spots.last.map { (spot.boxes[0].midX <= $0.boxes[0].midX ? 1.6 : 0) + (abs(spot.boxes[0].minY - $0.boxes[0].minY) > cap ? 0.12 : 0) } ?? 0
                        next.append(Try(spots: t.spots + [spot], cost: t.cost + spot.cost + order))
                    }
                }
                tries = Array(next.sorted { $0.cost < $1.cost }.prefix(50))
                if tries.isEmpty { break }
            }
            if let one = tries.first, one.spots.count == types.count {
                let cost = one.cost / Double(types.count) + 2.4 * (1 - cap / top)
                if cost < best.cost { best = (cost, one.spots, cap) }
            }
            cap *= 0.90
        }
        return best.spots.map { Station(stop: index, cap: best.cap, x: $0.x, y: $0.y, on: pegs[$0.peg].bar, letter: pegs[$0.peg].letter, hinge: $0.hinge, shares: $0.shares) }
    }

    /// A word of an answer at a moment: its type in points, along its line
    /// down from the stage's top and across from its own middle; and where that is. (`level`: along the stage from its left, and down from its own middle.)
    struct Column { var type: PosterType, x: Double, hinge: Double, on: Int, open: Double, level: Bool
        /// The letter of the lead that is its own too, and how far it is that.
        var letter: Int?, shares: Double
        /// `far`: how far away the eye is.
        func map(_ p: PosterPoint, far: Double) -> PosterPoint {
            let a = (1 - open) * .pi / 2, out = p.x - hinge, near = far / (far + out * sin(a))
            let along = hinge + out * cos(a) * near, across = x + p.y * near
            return level ? PosterPoint(along, across) : PosterPoint(across, along)
        }
    }

    static func column(_ hung: Hung, in plan: Plan, at t: Double, still: Bool = false) -> Column? {
        let open = still ? 1 : glide(t - hung.from, 0.32) * (1 - glide(t - hung.goes, 0.26)), stations = hung.stations
        guard open > 0.02, let first = stations.first else { return nil }
        let n = still ? 0 : stations.lastIndex { $0.stop > 0 && t > plan.stops[$0.stop].from } ?? 0, now = stations[n], was = n > 0 ? stations[n - 1] : first
        let u = n > 0 ? glide(t - plan.stops[now.stop].from, plan.stops[now.stop].span) : 1
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * u }
        let em = mix(was.cap, now.cap) / CrosswordType.cap
        // The letter that is the lead's is left to it.
        let letters = hung.letters.indices.map { k -> PosterType.Letter in
            let letter = hung.letters[k], there = mix(was.shares == k ? 0 : 1, now.shares == k ? 0 : 1), size = em * there
            return PosterType.Letter(text: letter.text, x: mix(was.y[k], now.y[k]), advance: 0, outline: there < 0.02 ? [] : letter.outline.map { $0.map { (hung.level ? $0 : PosterPoint($0.y, $0.x)) * size } },
                                     picture: there < 0.02 ? nil : letter.picture.map { hung.level ? CGRect(x: $0.minX * size, y: $0.minY * size, width: $0.width * size, height: $0.height * size) : CGRect(x: $0.minY * size, y: $0.minX * size, width: $0.height * size, height: $0.width * size) })
        }
        return Column(type: PosterType(letters: letters, advance: 0, cap: em * CrosswordType.cap, xHeight: em / 2, box: PosterType.inked(letters)), x: mix(was.x, now.x), hinge: mix(was.hinge, now.hinge), on: u < 0.5 ? was.on : now.on, open: open, level: hung.level, letter: (u < 0.5 ? was : now).shares == nil ? nil : (u < 0.5 ? was : now).letter, shares: n > 0 && now.on != was.on ? abs(2 * u - 1) : 1)
    }

    /// How long a move takes that has `time` to itself, and how far ahead of
    /// the word it sets out: there just after the voice is, and never before
    /// the word that is sung then has been seen.
    nonisolated static func move(_ time: Double, before: Double) -> (span: Double, lead: Double) {
        let span = min(0.42, max(0.18, 0.73 * time)), lead = min(0.61 * span, before * 0.60)
        return (min(span, (lead + 0.10) / 0.80), lead)
    }

    // MARK: Moving

    /// Away quickly and softly home, and there for good after `span`: a
    /// spring's tail would keep a word stirring that is being read.
    nonisolated static func glide(_ t: Double, _ span: Double) -> Double {
        let x = pow(min(1, max(0, t / span)), 0.70)
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    nonisolated static func rotated(_ p: PosterPoint, _ a: Double) -> PosterPoint { a == 0 ? p : rotated(p, by: PosterPoint(cos(a), sin(a))) }
    @inline(__always) nonisolated static func rotated(_ p: PosterPoint, by r: PosterPoint) -> PosterPoint { PosterPoint(p.x * r.x - p.y * r.y, p.x * r.y + p.y * r.x) }

    /// The camera: the figure is held by a point of it (`pin`), `hold` from
    /// the stage's middle.
    struct Eye: Equatable { var pin: PosterPoint, hold: PosterPoint, zoom: Double }

    /// Everything a moment is drawn from.
    struct Moment {
        var eye: Eye
        /// How far each word has swung in (0: not begun).
        var into: [Double]
        /// How far the whole figure is shown, and how far the line has left.
        var shown: Double, gone: Double
        /// The figure on a door of its own (a line that comes whole), in radians.
        var door = 0.0
    }

    /// The figure as `stop` has it, held by the letter the stop's first word hangs on.
    static func rest(_ stop: Stop, _ plan: Plan) -> Eye {
        let pin = plan.level.pins[stop.first]
        return Eye(pin: pin, hold: (pin - stop.at) * stop.zoom, zoom: stop.zoom)
    }

    /// When the whole figure is drawn back to, once the last word has been
    /// read; nil where there is no time to take it in: the camera stays with
    /// that word then.
    static func drawsBack(_ plan: Plan, on stage: PosterStage) -> Double? {
        guard let last = plan.line.words.last else { return nil }
        // (An answer that hangs on the last word is heard out first.)
        let from = max(last.start + min(0.50, max(0.22, last.length * 0.42)), plan.hung.filter { $0.stations.last?.stop == plan.stops.count - 1 && plan.stops.count > 1 }.map(\.goes).max() ?? 0)
        return PosterWhole.fits(plan.line, from: from, move: plan.whole.span, leaves: stage.goes ?? stage.exitStart, last: stage.goes == nil) ? from : nil
    }

    static func moment(_ plan: Plan, on stage: PosterStage) -> Moment {
        let t = stage.time, line = plan.line, still = stage.reduceMotion
        // The first word (or a whole line) comes on by the hand-over, or by itself.
        let turn = stage.comes ?? line.start - 0.04, comes = turn + min(0.09, max(0, line.start - turn) * 0.2), first = min(0.42, max(0.15, line.start + 0.09 - comes))
        var now = Moment(eye: rest(plan.stops.count == 1 && !line.timed ? plan.whole : plan.stops[0], plan), into: [], shown: 0, gone: 0)
        now.into = plan.bars.map { bar in
            if still { return line.timed && t < bar.word.start ? 0 : 1 }
            return line.timed && bar.word.id > 0 ? CrosswordLayout.glide(t - bar.from, bar.span) : CrosswordLayout.glide(t - comes, first)
        }
        if let goes = stage.goes, t > goes { now.gone = still ? 1 : min(1, (t - goes) / min(0.36, max(0.16, (stage.after?.start ?? .infinity) - goes + 0.06))) }
        guard !still, line.timed else {
            now.eye = rest(plan.whole, plan); now.shown = 1; now.door = still ? 0 : (1 - now.into[0]) * -.pi / 2
            return now
        }

        func go(_ to: Stop, _ u: Double) {
            guard u > 0 else { return }
            // From wherever it is, about the letter the next word hangs on.
            let was = now.eye, goal = rest(to, plan), from = was.hold + (goal.pin - was.pin) * was.zoom
            now.eye = Eye(pin: goal.pin, hold: from + (goal.hold - from) * u, zoom: exp(log(was.zoom) + (log(goal.zoom) - log(was.zoom)) * u))
        }
        let back = drawsBack(plan, on: stage), end = plan.stops.count - 1
        for stop in plan.stops.dropFirst() {
            guard t > stop.from else { break }
            go(stop, CrosswordLayout.glide(t - stop.from, stop.span))
        }
        if let back, t > back { now.shown = CrosswordLayout.glide(t - back, plan.whole.span); go(plan.whole, now.shown) }
        if end == 0, plan.stops[0].zoom == plan.whole.zoom { now.shown = 1 }
        return now
    }

    /// A word at a moment.
    struct Pose {
        var eye: Eye, middle: PosterPoint
        /// How far the eye is from the stage.
        var far: Double
        /// Its hinge on the figure, the way it runs from there, and how far it is still open, in radians.
        var hinge = PosterPoint(0, 0), along = PosterPoint(1, 0), open = 0.0, door = 0.0
        /// Leaving: how much nearer, and how far out of the way.
        var near = 1.0, off = PosterPoint(0, 0)
        /// How strongly it is there, and how far it gives way at the edges of the stage.
        /// (`opens`: the letters on its door, which come out of nothing.)
        var opacity = 1.0, opens = 1.0, yields = 0.0
        private var opened = PosterPoint(1, 0), swung = PosterPoint(1, 0)

        init(eye: Eye, middle: PosterPoint, far: Double) { self.eye = eye; self.middle = middle; self.far = far }

        /// The sines and cosines, once.
        mutating func ready() {
            opened = PosterPoint(cos(open), sin(open)); swung = PosterPoint(cos(door), sin(door))
        }

        /// A point on a leaf that hangs on the word, on the stage: `far` out from its hinge the way `out` goes, open so far, 0 to 1.
        func leaf(_ point: (at: PosterPoint, out: PosterPoint, far: Double), open: Double, swings: Bool = true) -> PosterPoint {
            guard open < 1 else { return map(point.at, swings: swings) }
            let a = (1 - open) * .pi / 2
            return map(point.at + point.out * (point.far * (cos(a) - 1)), swings: swings, lift: -point.far * sin(a) * eye.zoom)
        }

        /// A point of the figure, on the stage. `swings`: it is on the word's door.
        /// (`lift`: how much nearer to us it is than the figure, in points.)
        @inline(__always) func map(_ point: PosterPoint, swings: Bool, lift: Double = 0) -> PosterPoint {
            var v = point, deep = lift
            if swings, open != 0 {
                let out = simd_dot(point - hinge, along)
                v += along * (out * (opened.x - 1)); deep += out * opened.y * eye.zoom
            }
            var p = (v - eye.pin) * eye.zoom
            if door != 0 { deep += p.x * swung.y; p.x *= swung.x }
            // (What swings towards the eye comes no nearer than makes it 1.8 times as large: the end
            // of a long word would shoot past it.)
            if deep > 0 { deep /= 1 + deep / (far * 0.45) }
            return middle + (eye.hold + p * (far / (far - deep))) * near + off
        }
    }

    static func pose(of i: Int, in plan: Plan, at now: Moment, on stage: PosterStage) -> Pose {
        let bar = plan.bars[i], t = stage.time, timed = plan.line.timed && !stage.reduceMotion
        var pose = Pose(eye: now.eye, middle: plan.room.middle, far: plan.room.screen.height * 2.3)
        guard now.into[i] > 0 else { pose.opacity = 0; return pose }
        pose.door = now.door
        if timed, now.into[i] < 1 {
            pose.hinge = plan.level.pins[i]
            // One that only hangs beside another turns on its own end where a reading lies between them.
            if bar.mine == nil, i > 0, plan.line.reads {
                let ends = (plan.level.starts[i], plan.level.ends[i])
                pose.hinge = simd_length(ends.0 - pose.hinge) < simd_length(ends.1 - pose.hinge) ? ends.0 : ends.1
            }
            pose.along = bar.falls ? PosterPoint(0, 1) : PosterPoint(1, 0)
            // The longer part of it comes from behind: as it lies in the end, or a word hung by its middle
            // would change sides half way in.
            let away = simd_dot(plan.level.pins[i] - (plan.level.starts[i] + plan.level.ends[i]) / 2, pose.along) <= 1e-6 ? -1.0 : 1
            pose.open = (1 - now.into[i]) * away * .pi / 2; pose.opens = Easing.smoothstep(now.into[i] / 0.22)
        }
        if timed, i + 1 < plan.bars.count {
            // Sung: it steps back beside the one that is, until the whole is shown.
            func over(_ q: Int) -> Double { let next = plan.bars[q].word.start, ahead = min(0.16, 0.35 * (next - plan.bars[q - 1].word.start)); return Easing.smoothstep((t - next + ahead) / (ahead + 0.04)) }
            let passed = over(i + 1), left = plan.stops.count > bar.stop + 1 ? over(plan.stops[bar.stop + 1].first) : 0
            pose.opacity *= 1 - (0.14 * passed + 0.16 * left) * (1 - now.shown); pose.yields = left
        }
        if now.gone > 0 {
            // Past the camera, each at its own depth and out of the next line's way.
            let g = pow(now.gone, 1.7), box = plan.level.boxes[i], seen = now.shown > 0.5 || plan.stops.isEmpty ? plan.whole : plan.stops[plan.stops.count - 1], out = ((box.low + box.high) / 2 - seen.at) * PosterPoint(1, 1.4), far = simd_length(out)
            let way = far > 0.3 ? out / far : PosterPoint(0, 1), deep = Double((i * 7 + 3) % 5) / 4
            pose.near = 1 + g * (1.1 + 0.9 * deep); pose.off = way * (g * plan.room.screen.width * (0.16 + 0.16 * deep))
            pose.opacity *= 1 - Easing.smoothstep(now.gone / 0.62); pose.yields = max(pose.yields, min(1, now.gone * 4))
        }
        pose.ready()
        return pose
    }

    // MARK: A break

    /// The music as something heavy follows it. The bands jump up at a beat,
    /// which words that hang on each other cannot: here they push it, and it comes and goes with its own weight.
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

    /// The figure as a mobile, at a moment of a break.
    struct Mobile {
        /// Where the first word's middle is, from the stage's; and points to an em.
        var root: PosterPoint, zoom: Double
        /// How far each word has changed over from across to down or back, 0 to 1.
        var over: [Double]
        /// How far it stands open on the letter it hangs on, in radians; and how nearly it is shut for good.
        var open: [Double], shut: [Double]
        /// All of it turned to the side and leant, in radians.
        var yaw = 0.0, pitch = 0.0
    }

    /// A letter of it: where its middle is, on the stage but for the
    /// perspective and with how much nearer it is than that; and where its two
    /// ways go from there, an em each.
    struct Hanging { var at: SIMD3<Double>, x: SIMD3<Double>, y: SIMD3<Double> }

    static func hangs(_ plan: Plan, _ mobile: Mobile) -> [[Hanging]] {
        let zoom = mobile.zoom, side = PosterPoint(cos(mobile.yaw), sin(mobile.yaw)), lean = PosterPoint(cos(mobile.pitch), sin(mobile.pitch))
        // All of it to the side, then leant.
        func swung(_ v: SIMD3<Double>) -> SIMD3<Double> {
            let q = SIMD3(v.x * side.x + v.z * side.y, v.y, v.z * side.x - v.x * side.y)
            return SIMD3(q.x, q.y * lean.x - q.z * lean.y, q.y * lean.y + q.z * lean.x)
        }
        var flat: [[SIMD3<Double>]] = [], all: [[Hanging]] = []
        for (i, bar) in plan.bars.enumerated() {
            let way = bar.falls ? PosterPoint(0, 1) : PosterPoint(1, 0), over = mobile.over[i], seen = rotated(way, (bar.falls ? -1 : 1) * over * .pi / 2)
            let pins = (plan.level.pins[i], plan.changed.pins[i])
            let hub = (i > 0 && flat[bar.on].indices.contains(bar.peg) ? flat[bar.on][bar.peg] : SIMD3(mobile.root.x, mobile.root.y, 0)) + SIMD3(0, bar.under * zoom, 0)
            let c = cos(mobile.open[i]), s = sin(mobile.open[i])
            // Letters stand upright, on the word's door.
            func on(_ v: PosterPoint) -> SIMD3<Double> { let out = simd_dot(v, seen), left = v + seen * (out * (c - 1)); return SIMD3(left.x, left.y, out * s) }
            flat.append(bar.letters.indices.map { j in
                // (Down they stand further apart than across.)
                let one = simd_dot(plan.level.places[i][j] - pins.0, way), other = simd_dot(plan.changed.places[i][j] - pins.1, way)
                return hub + on(seen * ((one + (other - one) * over) * zoom))
            })
            let x = swung(on(PosterPoint(zoom, 0))), y = swung(on(PosterPoint(0, zoom)))
            all.append(flat[i].map { Hanging(at: swung($0), x: x, y: y) })
        }
        return all
    }

    /// The figure in the middle of the stage with room to swing: where its
    /// first word's middle is, and how large it is. `over`: with its words changed over.
    private static func afar(_ plan: Plan, over: Bool) -> (root: PosterPoint, zoom: Double) {
        let set = over ? plan.changed : plan.level, low = set.boxes.reduce(set.boxes[0].low) { simd_min($0, $1.low) }, high = set.boxes.reduce(set.boxes[0].high) { simd_max($0, $1.high) }, room = plan.room
        func other(_ p: PosterPoint) -> PosterPoint { over ? PosterPoint(p.y, p.x) : p }
        let size = other(high - low), zoom = min(room.wide.width * 0.88 / max(1, size.x), room.stage.height * 0.98 / max(1, size.y), room.stage.height * 0.42)
        return (other(set.pins[0] - (low + high) / 2) * zoom, zoom)
    }

    /// How often the words have changed over `since` seconds into it, the word
    /// `along` the line: whole numbers but while they do.
    nonisolated static func overs(_ along: Double, since: Double, left: Double) -> Double {
        let first = 2.6, every = 6.4, takes = 1.6, late = 0.7
        let most = left.isFinite ? max(0, ((since + left - 2.7 - takes - late - first) / every).rounded(.down) + 1) : .infinity, k = min(most - 1, ((since - first) / every).rounded(.down))
        return k < 0 ? 0 : k + Easing.smoothstep((since - first - k * every - late * along) / takes)
    }

    /// The mobile `since` seconds into its time with `left` to go. `from`: where
    /// the line left the camera; `end`: where the next line's first word opens.
    static func mobile(_ plan: Plan, since: Double, left: Double, span: Double, from: Eye?, to end: PosterPoint, voice: (Double) -> Double) -> Mobile {
        // It gathers way slowly.
        let run = max(0, since - 1.5 * (1 - exp(-since / 1.5))), n = plan.bars.count
        // (Not where a word has an apostrophe: that would go down.)
        let changes = !plan.bars.contains(where: \.level)
        func over(_ along: Double) -> Double { guard changes else { return 0 }; let all = overs(along, since: since, left: left), k = all.rounded(.down); return k.truncatingRemainder(dividingBy: 2) == 0 ? all - k : 1 - (all - k) }
        let a = afar(plan, over: false), b = afar(plan, over: true), w = over(0.5)
        var mobile = Mobile(root: a.root + (b.root - a.root) * w, zoom: exp(log(a.zoom) + (log(b.zoom) - log(a.zoom)) * w) * (1 - 0.08 * sin(w * .pi)), over: [], open: [], shut: [])
        if let from {
            // The camera draws back from where it was.
            let u = Easing.smoothstep(since / min(2.0, 0.45 * span)), was = from.hold + (plan.level.pins[0] - from.pin) * from.zoom
            mobile.root = was + (mobile.root - was) * u; mobile.zoom = exp(log(from.zoom) + (log(mobile.zoom) - log(from.zoom)) * u)
        }
        let whole = min(2.6, 0.62 * span), each = min(0.55, 0.45 * whole)
        for i in 0..<n {
            let side = i % 2 == 0 ? 1.0 : -1, pace = [0.61, 0.47, 0.73, 0.54, 0.66][i % 5], over = over(n > 1 ? Double(i) / Double(n - 1) : 0)
            // Long words swing with the deep notes, short ones with the high; and two that change over pass one before the other.
            let slot = min(1, max(0, 1 - Double(plan.bars[i].letters.count - 1) / 8)), stirs = 0.72 * voice(slot) * Easing.smoothstep(since / min(1.5, 0.4 * span))
            let swing = side * (0.36 * sin(run * pace) + stirs * (0.6 + 0.4 * cos(run * pace * 0.7)) + 0.75 * sin(over * .pi))
            // They shut on the letters they hang on, those hung last first.
            let start = n == 1 ? each : whole - (whole - each) * Double(n - 1 - i) / Double(n - 1), shuts = left.isFinite ? glide(start - left, each) : 0
            mobile.over.append(over); mobile.shut.append(shuts)
            mobile.open.append(min(1.15, max(-1.15, swing)) * (1 - shuts) + side * .pi / 2 * shuts)
        }
        let settles = left.isFinite ? Easing.smoothstep(left / whole) : 1
        mobile.yaw = 0.28 * sin(run * 0.31) * settles; mobile.pitch = 0.13 * sin(run * 0.23) * settles
        // What is left of it in the end is where the next line's first word opens.
        mobile.root += (end - mobile.root) * (1 - settles)
        return mobile
    }

    /// How far into a break the letters on the stage change for the next line's,
    /// where there is time for that; and how long it takes.
    nonisolated static let changes = 0.48, over = 5.5

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let before = before?.bars.isEmpty == false ? before : nil, after = after?.bars.isEmpty == false ? after : nil
        guard let plan = before ?? after else { return }
        let stage = PosterStage(time: rest.takes, line: plan.line, exitStart: rest.takes, room: rest.room, reduceMotion: rest.reduceMotion, rests: true)
        if rest.reduceMotion {
            var still = stage, faint = pen
            still.exitStart = .infinity
            if before == nil { still.time = plan.line.end + 1 }
            faint.context.opacity *= (rest.gives.isFinite ? Easing.smoothstep(rest.left / 1.4) : 1) * (before == nil ? 0.5 * Easing.smoothstep(rest.since / 1.4) : 1)
            draw(plan, before: nil, after: nil, on: still, with: &faint)
            return
        }
        weight.follow(rest, hz: 0.85)
        // Where the next line's first word will open.
        let end = after.map { next in let eye = Self.rest(next.stops.count == 1 && !next.line.timed ? next.whole : next.stops[0], next); return eye.hold + (next.level.pins[0] - eye.pin) * eye.zoom } ?? PosterPoint(0, 0)
        // In a long break the old figure empties letter by letter, and the next line's fills.
        let long = before != nil && after != nil && rest.span > 15, change = long ? rest.takes + rest.span * changes : .infinity
        if let before, rest.time < change + over {
            let now = moment(before, on: stage), band = band(before.room, shown: now.shown)
            // An answer that is still sung is heard out before anything moves.
            let heard = min(max(rest.takes, before.hung.map(\.goes).max() ?? 0), rest.takes + 0.4 * rest.span), since = max(0, rest.time - heard)
            let mobile = mobile(before, since: since, left: long ? .infinity : rest.left, span: rest.gives - heard, from: now.eye, to: end, voice: weight.voice), into = Easing.smoothstep(since / min(0.9, 0.3 * rest.span))
            hang(before, mobile, band: into < 1 ? band : [], with: &pen) { i, j, place in
                // As strong as the line left them, and then all alike.
                let pose = pose(of: i, in: before, at: now, on: stage), was = pose.opacity * (1 - pose.yields * (1 - clear(place, before.bars[i].letters[j], before.room, band, shown: now.shown)))
                return (was + (1 - was) * into, pose.yields * (1 - into), long ? 1 - Easing.smoothstep((rest.time - change - (over - 0.8) * scattered(i, j)) / 0.7) : 1)
            }
            // What went with the last word is put away first.
            var late = stage; late.time = rest.time
            let leaves = beside(before, now, on: late, band), shut = 1 - glide(rest.since, 0.40)
            for var leaf in leaves { if leaf.read != nil { leaf.open *= shut }; paint(leaf, before, now, stage, time: rest.time, strong: leaf.opacity * min(1, leaf.open * 4), with: &pen) }
        }
        guard let after, before == nil || rest.time > change + over * 0.2 else { return }
        // Letter by letter, as one fills it in.
        let begins = before == nil ? rest.takes : change + over * 0.2, since = rest.time - begins, span = rest.gives - begins, fills = max(0.6, min((span - 2.6) * 0.75, 18))
        let mobile = mobile(after, since: since + (before == nil ? 0 : 3), left: rest.left, span: span, from: nil, to: end, voice: weight.voice)
        var own = PosterPen(context: pen.context, ink: pen.ink, line: after.line, time: rest.time, scale: pen.scale)
        own.dry = pen.dry
        hang(after, mobile, with: &own) { i, j, _ in (1, 0, Easing.smoothstep((since - 0.1 - fills * scattered(i, j)) / 0.7)) }
    }

    /// A letter's turn among those that come or go by themselves, 0 to 1.
    nonisolated static func scattered(_ i: Int, _ j: Int) -> Double { let x = sin(Double(i * 37 + j * 11 + 5) * 12.9898) * 43758.5453; return x - x.rounded(.down) }

    /// The mobile's letters, the farthest first. `there`: how strong a letter
    /// is, how far it still thins out at the stage's edges (`band`), and how far it is open by itself.
    private static func hang(_ plan: Plan, _ mobile: Mobile, band: [(y: Double, there: Double)] = [], with pen: inout PosterPen, _ there: (Int, Int, Place) -> (Double, Double, Double)) {
        let far = plan.room.screen.height * 2.3, hangs = hangs(plan, mobile), screen = plan.room.screen
        struct One { var word: Int, letter: Int, place: Place, deep: Double, strong: Double, thin: Double, other: Int?, shut: Double }
        var all: [One] = []
        func seen(_ v: SIMD3<Double>) -> PosterPoint { let deep = v.z > 0 ? v.z / (1 + v.z / (far * 0.45)) : v.z; return plan.room.middle + PosterPoint(v.x, v.y) * (far / (far - deep)) }
        for (i, bar) in plan.bars.enumerated() {
            for j in bar.letters.indices where j != bar.mine {
                let one = hangs[i][j], at = seen(one.at), e = 0.05
                var place = Place(at: at, x: (seen(one.at + one.x * e) - at) / e, y: (seen(one.at + one.y * e) - at) / e)
                let (strong, thin, open) = there(i, j, place), other = bar.crossed[j]
                // (A letter that two words share stands on the first one's door, in the later one's colour until that has shut.)
                guard strong * open > 0.004, mobile.shut[i] < 0.99 else { continue }
                place.x *= open
                let size = mobile.zoom
                guard screen.insetBy(dx: -size, dy: -size).contains(CGPoint(x: at.x, y: at.y)) else { continue }
                all.append(One(word: i, letter: j, place: place, deep: one.at.z, strong: strong * (1 - Easing.smoothstep((mobile.shut[i] - 0.80) / 0.18)), thin: thin, other: other, shut: other.map { Easing.smoothstep((mobile.shut[$0] - 0.5) / 0.4) } ?? 0))
            }
        }
        let colours = plan.bars.map { bar -> Color in let coat = pen.coat(bar.word, waiting: 1, steps: 0.4); return coat.sample.sweeps && coat.sung > 0.5 ? coat.sample.sung : coat.sample.rest }
        for one in all.sorted(by: { $0.deep < $1.deep }) {
            // What is behind is dimmer.
            let strong = one.strong * (1 - 0.38 * Easing.smoothstep(-one.deep / (plan.room.stage.height * 0.6))), letter = plan.bars[one.word].letters[one.letter]
            if letter.picture != nil {
                guard !pen.dry else { continue }
                var copy = pen.context
                copy.opacity *= strong
                copy.draw(Text(letter.text).font(.system(size: max(1, simd_length(one.place.x) * 0.8))), at: CGPoint(x: one.place.at.x, y: one.place.at.y))
                continue
            }
            let path = letter.path.applying(one.place.transform)
            func colour(_ i: Int) -> GraphicsContext.Shading { one.thin > 0.01 && !band.isEmpty ? thinned(colours[i], one.thin, band) : .color(colours[i]) }
            if let other = one.other, one.shut < 1 { pen.fill(path, colour(other), strong); pen.fill(path, colour(one.word), strong * one.shut) } else { pen.fill(path, colour(one.word), strong) }
        }
    }

    // MARK: Drawing

    /// Where a letter is: the way from its own ems to the stage, about its middle.
    struct Place { var at: PosterPoint, x: PosterPoint, y: PosterPoint
        var transform: CGAffineTransform { CGAffineTransform(a: x.x, b: x.y, c: y.x, d: y.y, tx: at.x, ty: at.y) }
    }

    /// Letter `j` of word `i`: its middle in the figure, how it is turned
    /// there, and whether it is on the word's door. A shared letter is the
    /// hinge, and stands.
    static func stands(_ i: Int, _ j: Int, in plan: Plan, _ pose: Pose) -> (at: PosterPoint, turn: Double, swings: Bool) {
        let bar = plan.bars[i], letter = bar.letters[j], shared = j == bar.mine || bar.crossed[j] != nil || bar.stood
        return (plan.level.places[i][j], shared || letter.square && !letter.lies || !bar.falls ? 0 : .pi / 2, j != bar.mine)
    }

    static func place(_ i: Int, _ j: Int, in plan: Plan, _ pose: Pose) -> Place {
        let (at, turn, swings) = stands(i, j, in: plan, pose), r = PosterPoint(cos(turn), sin(turn)), e = 0.05
        let middle = pose.map(at, swings: swings), x = pose.map(at + r * e, swings: swings), y = pose.map(at + PosterPoint(-r.y, r.x) * e, swings: swings)
        return Place(at: middle, x: (x - middle) / e, y: (y - middle) / e)
    }

    /// A word that has been sung is gone where the menu bar is, and where the
    /// corner cards are: it thins out towards them. (The whole figure is
    /// clear of both.)
    static func band(_ room: PosterRoom, shown: Double) -> [(y: Double, there: Double)] {
        let steps = [0, 0.25, 0.5, 0.75, 1], height = room.stage.height, inside = height * 0.10 * (1 - shown)
        let top = max(room.reach.height * 0.4, height * 0.03), foot = max(room.reach.height * 0.5, height * 0.03)
        return steps.map { ($0 * (top + inside) - top, Easing.smoothstep($0)) } + steps.map { (height - inside + $0 * (foot + inside), Easing.smoothstep(1 - $0)) }
    }

    /// And a letter that would lie across the screen's side, or that would
    /// show no more than an edge above or below, goes before it gets there.
    static func clear(_ place: Place, _ letter: Letter, _ room: PosterRoom, _ band: [(y: Double, there: Double)], shown: Double) -> Double {
        let half = PosterPoint(abs(place.x.x) * letter.half + abs(place.y.x) * letter.up, abs(place.x.y) * letter.half + abs(place.y.y) * letter.up)
        let side = max(8, room.reach.width * 0.94), over = max(side, half.x * 0.8) * (1 - shown) + side * 0.12 * shown
        let seen = (min(place.at.y + half.y, band[9].y) - max(place.at.y - half.y, band[0].y)) / max(1, 2 * half.y)
        return Easing.smoothstep((min(place.at.x, room.stage.width - place.at.x) - half.x + side) / over) * Easing.smoothstep((seen - 0.30) / 0.35)
    }

    /// The same for a reading, as a whole.
    static func clear(_ read: Read, _ pose: Pose, _ room: PosterRoom, _ band: [(y: Double, there: Double)], shown: Double) -> Double {
        let box = read.type.box, a = pose.map(read.map(PosterPoint(box.minX, -read.type.cap)).at, swings: true), b = pose.map(read.map(PosterPoint(box.maxX, 0)).at, swings: true)
        let low = simd_min(a, b), high = simd_max(a, b), tall = max(1, high.y - low.y), side = max(8, room.reach.width * 0.94), over = side * (1 - 0.88 * shown)
        return Easing.smoothstep((min(low.x, room.stage.width - high.x) + side) / over) * Easing.smoothstep(((min(high.y, band[9].y) - max(low.y, band[0].y)) / tall - 0.6) / 0.4)
    }

    /// What there is beside the words just now: an open reading, or a word of an answer.
    struct Leaf {
        var read: Int?, column: (hung: Hung, is: Column)?
        var open: Double, pose: Pose?, opacity: Double, box: CGRect
        /// The lead's word it is on.
        var on: Int
    }

    static func beside(_ here: Plan, _ now: Moment, on stage: PosterStage, _ band: [(y: Double, there: Double)]) -> [Leaf] {
        var leaves: [Leaf] = []
        func box(_ type: PosterType, _ map: (PosterPoint) -> PosterPoint) -> CGRect {
            let points = [PosterPoint(type.box.minX, type.box.minY), PosterPoint(type.box.maxX, type.box.minY), PosterPoint(type.box.maxX, type.box.maxY), PosterPoint(type.box.minX, type.box.maxY)].map(map)
            let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max)
            return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
        }
        for i in here.bars.indices {
            guard let read = here.bars[i].read else { continue }
            let open = opened(i, in: here, at: stage.time, now, still: stage.reduceMotion)
            guard open > 0.02 else { continue }
            let pose = pose(of: i, in: here, at: now, on: stage), ends = Self.clear(read, pose, here.room, band, shown: now.shown)
            leaves.append(Leaf(read: i, column: nil, open: open, pose: pose, opacity: pose.opacity * (1 - pose.yields * (1 - ends)), box: box(read.type) { pose.leaf(read.map($0), open: open) }, on: i))
        }
        // (Where nothing moves the time stands at the lead's newest word: they come with that.)
        let sung = here.line.words.last { stage.time >= $0.start }?.id ?? -1, answer = here.line.answers.lastIndex { $0.after <= sung }
        for hung in stage.reduceMotion ? here.hungStill : here.hung {
            if stage.reduceMotion { guard hung.answer == answer, sung - here.line.answers[hung.answer].after < 2 else { continue } }
            guard let column = column(hung, in: here, at: stage.time, still: stage.reduceMotion) else { continue }
            let far = here.room.screen.height * 2.3
            leaves.append(Leaf(read: nil, column: (hung, column), open: column.open, pose: nil, opacity: 1 - Easing.smoothstep(now.gone * 3), box: box(column.type) { column.map($0, far: far) }, on: column.on))
        }
        return leaves
    }

    private static func paint(_ leaf: Leaf, _ here: Plan, _ now: Moment, _ stage: PosterStage, time: Double, strong: Double, with pen: inout PosterPen) {
        if let i = leaf.read, let read = here.bars[i].read, let pose = leaf.pose { pen.word(read.type, here.bars[i].word, opacity: strong, waiting: 1) { pose.leaf(read.map($0), open: leaf.open) } }
        guard let (hung, column) = leaf.column else { return }
        let far = here.room.screen.height * 2.3
        var own = PosterPen(context: pen.context, ink: pen.ink, line: here.answers[hung.answer], time: stage.reduceMotion ? hung.word.end + 1 : time, scale: pen.scale, tiles: pen.tiles, still: pen.still)
        own.dry = pen.dry
        own.word(column.type, hung.word, opacity: strong, waiting: 0.5) { column.map($0, far: far) }
        // The letter they share is in both their colours, one after the other.
        if let j = column.letter, now.into[column.on] > 0, column.shares > 0.01 {
            let coat = own.coat(hung.word), pose = pose(of: column.on, in: here, at: now, on: stage)
            own.fill(here.bars[column.on].letters[j].path.applying(place(column.on, j, in: here, pose).transform), .color(own.tiles ? own.ink.tileText : coat.sample.sweeps && coat.sung > 0.2 ? coat.sample.sung : coat.sample.rest), strong * column.shares * column.open)
        }
    }

    /// A letter that has been sung gives way to a reading or an answer that comes to lie on it.
    static func makesRoom(_ i: Int, _ place: Place, _ letter: Letter, for leaves: [Leaf]) -> Double {
        guard !leaves.isEmpty else { return 1 }
        var there = 1.0
        for leaf in leaves where leaf.on != i {
            let half = PosterPoint(abs(place.x.x) * letter.half + abs(place.y.x) * letter.up, abs(place.x.y) * letter.half + abs(place.y.y) * letter.up)
            let low = place.at - half, high = place.at + half
            let wide: Double = min(high.x, leaf.box.maxX) - max(low.x, leaf.box.minX), tall: Double = min(high.y, leaf.box.maxY) - max(low.y, leaf.box.minY), over = min(wide, tall)
            if over > 0 { there *= 1 - leaf.open * Easing.smoothstep(over / max(2, 0.25 * min(half.x, half.y))) }
        }
        return there
    }

    private static func thinned(_ colour: Color, _ yields: Double, _ band: [(y: Double, there: Double)]) -> GraphicsContext.Shading {
        let top = band[0].y, foot = band[9].y
        return .linearGradient(Gradient(stops: band.map { .init(color: colour.opacity(1 - yields * (1 - $0.there)), location: ($0.y - top) / (foot - top)) }), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: foot))
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let now = moment(here, on: stage), fades = stage.fades
        guard now.gone < 1, fades > 0.004 else { return }
        /// A word's letters of one strength, ready to be filled.
        struct Batch { var path = Path(), opacity: Double, word: Int, behind: Bool, yields = 0.0 }
        var batches: [Batch] = [], tiles: [(path: Path, opacity: Double, yields: Double)] = [], pictures: [(text: String, place: Place, opacity: Double)] = []
        var coats: [(coat: PosterPen.Coat, shading: GraphicsContext.Shading)?] = Array(repeating: nil, count: here.bars.count)
        let screen = here.room.screen, band = band(here.room, shown: now.shown), clear = band[4].y...max(band[4].y, band[5].y)

        let beside = beside(here, now, on: stage, band)
        for i in here.bars.indices where now.into[i] > 0 {
            let bar = here.bars[i], pose = pose(of: i, in: here, at: now, on: stage), opacity = pose.opacity * fades
            guard opacity > 0.004 else { continue }
            let coat = pen.coat(bar.word, waiting: 1, steps: 0.4)
            // Along the word: what its colour crosses it by, and its tile.
            let start = here.level.starts[i], end = here.level.ends[i], way = bar.falls ? PosterPoint(0, 1) : PosterPoint(1, 0), across = PosterPoint(-way.y, way.x), long = simd_dot(end - start, way)
            let strip = PosterType(letters: [], advance: long, cap: 0.705, xHeight: 0.5, box: CGRect(x: 0, y: -0.3525, width: long, height: 0.705))
            coats[i] = (coat, pen.shading(coat, strip) { pose.map(start + way * $0.x + across * $0.y, swings: true) })
            let on: Double = !pen.tiles ? 0 : pen.still ? 1 : Easing.smoothstep((pen.time - bar.word.start + 0.10) / 0.12)

            let base = batches.count
            var tile: (from: Double, to: Double, there: Double)?
            func lay() {
                guard let piece = tile, on > 0 else { return }
                let edge = 0.42, corners = [PosterPoint(piece.from, -edge), PosterPoint(piece.to, -edge), PosterPoint(piece.to, edge), PosterPoint(piece.from, edge)].map { pose.map(start + way * $0.x + across * $0.y, swings: true) }
                var path = Path(); path.addLines(corners.map { CGPoint(x: $0.x, y: $0.y) }); path.closeSubpath()
                let strength = opacity * piece.there * on
                // Where two tiles cross they are one shape, not twice as strong.
                if let same = tiles.lastIndex(where: { abs($0.opacity - strength) < 0.01 && $0.yields == pose.yields }) { tiles[same].path.addPath(path) } else { tiles.append((path, strength, pose.yields)) }
            }
            for j in bar.letters.indices {
                let letter = bar.letters[j], place = place(i, j, in: here, pose)
                let there = (pose.yields > 0 ? 1 - pose.yields * (1 - Self.clear(place, letter, here.room, band, shown: now.shown)) : 1) * (j == bar.mine ? 1 : pose.opens) * makesRoom(i, place, letter, for: beside)
                if on > 0 {
                    let s = simd_dot(stands(i, j, in: here, pose).at - start, way), before = j > 0 ? (tile?.to ?? s) : -0.07, half = letter.square ? 0.47 : letter.half
                    let to = j + 1 < bar.letters.count ? (s + half + simd_dot(stands(i, j + 1, in: here, pose).at - start, way) - (bar.letters[j + 1].square ? 0.47 : bar.letters[j + 1].half)) / 2 : long + 0.07
                    if let was = tile, abs(was.there - there) < 0.01 { tile?.to = to } else { lay(); tile = (before, to, there) }
                }
                if let by = bar.crossed[j], now.into[by] > 0 { continue }
                guard there * opacity > 0.004 else { continue }
                let reach = max(letter.half, letter.up, letter.down) * (simd_length(place.x) + simd_length(place.y))
                guard CGRect(x: place.at.x - reach, y: place.at.y - reach, width: reach * 2, height: reach * 2).intersects(screen) else { continue }
                let yields = pose.yields > 0 && (place.at.y - reach < clear.lowerBound || place.at.y + reach > clear.upperBound) ? pose.yields : 0
                if letter.picture != nil { pictures.append((letter.text, place, opacity * there)); continue }
                // A shared letter is the later word's from the moment that comes, and is drawn once: the new
                // colour covers the old as it is taken over (one that is swept, when the voice gets to it).
                if j == bar.mine, !pen.still, coats[bar.on] != nil {
                    let over = coat.sample.sweeps ? Easing.smoothstep((coat.sung * long - simd_dot(stands(i, j, in: here, pose).at - start, way)) / 0.5) : Easing.smoothstep(now.into[i] / 0.22)
                    if over < 1 {
                        let path = letter.path.applying(place.transform)
                        batches.append(Batch(path: path, opacity: opacity * there, word: bar.on, behind: false))
                        if over > 0 { batches.append(Batch(path: path, opacity: opacity * there * over, word: i, behind: false)) }
                        continue
                    }
                }
                let swings = pose.open != 0 && j != bar.mine
                let behind = swings && simd_dot(stands(i, j, in: here, pose).at - pose.hinge, pose.along) * pose.open < 0
                var to = batches.count
                for k in base..<batches.count where batches[k].word == i && batches[k].behind == behind && batches[k].yields == yields && abs(batches[k].opacity - opacity * there) < 0.01 { to = k; break }
                if to == batches.count { batches.append(Batch(opacity: opacity * there, word: i, behind: behind, yields: yields)) }
                if swings || now.door != 0 {
                    // On the door: true perspective, point by point.
                    let (at, turn, _) = stands(i, j, in: here, pose), r = PosterPoint(cos(turn), sin(turn))
                    for contour in letter.outline {
                        batches[to].path.addLines(contour.map { let p = pose.map(at + rotated($0, by: r), swings: swings); return CGPoint(x: p.x, y: p.y) })
                        batches[to].path.closeSubpath()
                    }
                } else {
                    batches[to].path.addPath(letter.path, transform: place.transform)
                }
            }
            lay()
        }

        func thinned(_ colour: Color, _ yields: Double) -> GraphicsContext.Shading { Self.thinned(colour, yields, band) }
        for tile in tiles { pen.fill(tile.path, tile.yields > 0 ? thinned(pen.ink.tileColour, tile.yields) : .color(pen.ink.tileColour), tile.opacity) }
        for behind in [true, false] {
            for batch in batches where batch.behind == behind {
                guard let (coat, shading) = coats[batch.word] else { continue }
                let tiled = pen.tiles && pen.time > here.bars[batch.word].word.start - 0.04
                if batch.yields > 0 {
                    pen.fill(batch.path, thinned(tiled ? pen.ink.tileText : coat.sample.sweeps && coat.sung > 0.5 ? coat.sample.sung : coat.sample.rest, batch.yields), batch.opacity)
                } else { pen.fill(batch.path, tiled ? .color(pen.ink.tileText) : shading, batch.opacity) }
            }
        }
        for leaf in beside { paint(leaf, here, now, stage, time: stage.time, strong: leaf.opacity * fades * min(1, leaf.open * 4), with: &pen) }
        guard !pen.dry else { return }
        for picture in pictures {
            var copy = pen.context
            copy.opacity = picture.opacity
            copy.translateBy(x: picture.place.at.x, y: picture.place.at.y); copy.rotate(by: .radians(atan2(picture.place.x.y, picture.place.x.x)))
            copy.draw(Text(picture.text).font(.system(size: max(1, simd_length(picture.place.x) * 0.8))), at: .zero)
        }
    }
}

// MARK: - Letters

/// A word's letters, each by itself about its middle.
@MainActor
enum CrosswordType {
    private struct Key: Hashable { let face: String, glyph: CGGlyph }
    private static var cut: [Key: (path: Path, outline: [[PosterPoint]], box: CGRect)] = [:]
    nonisolated static let cap = 0.705

    /// Characters as wide as they are tall, which stand upright in a column.
    nonisolated static func isSquare(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3000...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) || (0x20000...0x3FFFF).contains($0.value) }
    }
    /// Letters that are written into each other, or carry marks above and below: such a word is one piece.
    nonisolated static func isJoined(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x600...0x8FF).contains($0.value) || (0x900...0x109F).contains($0.value) || (0x1780...0x18AF).contains($0.value) || (0xFB50...0xFEFC).contains($0.value) }
    }

    /// How far the letters of a small word that goes down are apart.
    nonisolated static func pitch(_ letters: [CrosswordLayout.Letter]) -> Double { letters.contains(where: \.square) ? 1.02 : max(cap, letters.map { $0.up + $0.down }.max() ?? cap) + 0.17 }

    static func letters(_ text: String) -> [CrosswordLayout.Letter] {
        let face = PosterFace.display(weight: 1000, width: 108)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): PosterFace.covering(text, face)]))
        let units = Array(text.utf16), joined = isJoined(text)
        struct Piece { var text: String, x: Double, path: Path, outline: [[PosterPoint]], box: CGRect, picture: Bool, advance: Double }
        var pieces: [Piece] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont, count = CTRunGetGlyphCount(run)
            let picture = CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs), name = CTFontCopyPostScriptName(font) as String
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count), advances = [CGSize](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places); CTRunGetAdvances(run, CFRange(), &advances); CTRunGetStringIndices(run, CFRange(), &indices)
            let range = CTRunGetStringRange(run)
            for i in 0..<count {
                let to = indices.filter { $0 > indices[i] }.min() ?? range.location + range.length, part = String(decoding: units[indices[i]..<max(indices[i], min(units.count, to))], as: UTF16.self)
                let x = places[i].x / 1000, advance = advances[i].width / 1000
                if picture { pieces.append(Piece(text: part, x: x, path: Path(), outline: [], box: CGRect(x: 0, y: -0.85, width: advance, height: advance), picture: true, advance: advance)); continue }
                let key = Key(face: name, glyph: glyphs[i])
                if cut[key] == nil, let glyph = CTFontCreatePathForGlyph(font, glyphs[i], nil) {
                    let path = Path(glyph).applying(CGAffineTransform(a: 0.001, b: 0, c: 0, d: -0.001, tx: 0, ty: 0))
                    cut[key] = (path, PosterType.outline(glyph, curve: 9, edge: 0), path.boundingRect)
                }
                guard let shape = cut[key], !shape.outline.isEmpty else { continue }
                // A mark over a letter, or a script that runs on: part of the piece before.
                if let last = pieces.last, joined || part.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .nonspacingMark }) {
                    let by = x - last.x, k = pieces.count - 1
                    pieces[k].path.addPath(shape.path, transform: CGAffineTransform(translationX: by, y: 0))
                    pieces[k].outline += shape.outline.map { $0.map { $0 + PosterPoint(by, 0) } }
                    pieces[k].box = last.box.union(shape.box.offsetBy(dx: by, dy: 0)); pieces[k].text = last.text + part
                    continue
                }
                pieces.append(Piece(text: part, x: x, path: shape.path, outline: shape.outline, box: shape.box, picture: false, advance: advance))
            }
        }
        // Nothing that can be drawn still has its place on the line.
        if pieces.isEmpty { return [.init(text: text, path: Path(), outline: [], half: 0.17, up: cap / 2, down: cap / 2, square: false, lies: false, gap: 0)] }
        var edge: Double?
        return pieces.map { piece in
            let square = isSquare(piece.text) || piece.picture, box = piece.box, lies = ["ー", "〜", "～", "…", "‥", "―"].contains(piece.text)
            // A square character has its place in its cell; a letter goes by its ink, on the middle of a capital.
            let middle = piece.picture ? PosterPoint(box.midX, box.midY) : square ? PosterPoint(piece.advance / 2, -0.38) : PosterPoint(box.midX, joined ? box.midY : -cap / 2)
            let half: Double = square ? 0.47 : box.width / 2, left = piece.x + middle.x - half
            defer { edge = left + 2 * half }
            let up: Double = square ? 0.47 : max(cap / 2, middle.y - box.minY), down: Double = square ? 0.47 : max(cap / 2, box.maxY - middle.y)
            let plain = piece.text.count == 1 && !joined && !piece.picture && piece.text.first.map { $0.isLetter || $0.isNumber } == true && !lies
            return .init(text: piece.text, path: piece.path.applying(CGAffineTransform(translationX: -middle.x, y: -middle.y)), outline: piece.outline.map { $0.map { $0 - middle } },
                         picture: piece.picture ? box.offsetBy(dx: -middle.x, dy: -middle.y) : nil, half: half, up: up, down: down, square: square, lies: lies,
                         key: plain ? (square ? piece.text : piece.text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)).first : nil,
                         gap: square ? 0 : edge.map { max(0.03, min(0.16, left - $0 + 0.012)) } ?? 0)
        }
    }
}

// MARK: - The figure

/// The words of a line laid across one another, each on one that is already
/// there, going down and across in turn.
struct CrosswordFigure {
    /// How a word hangs on an earlier one (`from`; the one before where it is
    /// only beside it): which letter of that it crosses or hangs from (`on`),
    /// on which of its own (none: `clear` of it, in ems along its own way;
    /// below 0 it ends there). `need`: how far the shared
    /// letter goes from its middle, whichever of the two words draws it (Й, И).
    /// `under`: a row of its own so far below that word, which goes across too; `clear` is how far in it starts then.
    struct Link { var from: Int, on: Int, mine: Int?, clear: Double, need = 0.0, under = 0.0 }
    struct Box { var low: PosterPoint, high: PosterPoint }
    /// Every letter's middle, in ems; the point each word turns on; both ends of each, and what it covers.
    struct Setting {
        var places: [[PosterPoint]], pins: [PosterPoint], starts: [PosterPoint], ends: [PosterPoint], boxes: [Box]

        func blended(_ to: Setting, _ u: Double) -> Setting {
            func mix(_ a: [PosterPoint], _ b: [PosterPoint]) -> [PosterPoint] { zip(a, b).map { $0 + ($1 - $0) * u } }
            return Setting(places: zip(places, to.places).map(mix), pins: mix(pins, to.pins), starts: mix(starts, to.starts), ends: mix(ends, to.ends),
                           boxes: zip(boxes, to.boxes).map { Box(low: $0.low + ($1.low - $0.low) * u, high: $0.high + ($1.high - $0.high) * u) })
        }
    }

    /// Between two letters, and between two words that are not joined.
    static let gap = 0.075, clear = 0.20, hung = 0.26

    var links: [Link], level: Setting, changed: Setting

    /// A word along its own line: its letters' middles, and how much further
    /// apart they stand about one that stands upright in it.
    private struct Row {
        var at: [Double], long: Double, half: [Double], need: [Double], gaps: [Double], up: Double, down: Double, keys: [Character?]
        /// Every letter of it stands (`CrosswordLayout.stood`): how much longer that makes it, up to each.
        var stands: [Double]?, side: Double
        /// What else is on it, its reading, on either side.
        var more = (up: 0.0, down: 0.0)

        /// A letter standing upright across the word.
        struct Hub { var at: Int, need: Double }

        init(_ letters: [CrosswordLayout.Letter]) {
            at = []; long = 0; half = letters.map(\.half); keys = letters.map(\.key); side = 0
            need = letters.map { $0.square ? 0.47 : max($0.half, $0.up, $0.down) }
            // Between square characters there is room in their cells.
            gaps = letters.map { $0.square ? -1 : $0.gap }
            for letter in letters { long += (at.isEmpty ? 0 : letter.gap) + letter.half; at.append(long); long += letter.half }
            up = letters.map(\.up).max() ?? 0.35; down = letters.map(\.down).max() ?? 0.35
            guard CrosswordLayout.stood(letters) else { return }
            side = half.max() ?? 0
            var more = 0.0
            stands = letters.indices.map { let (before, after) = room(Hub(at: $0, need: need[$0])); more += before; defer { more += after }; return more } + [0]
            stands![letters.count] = more
        }
        /// How much further its neighbours stand from it, on either side.
        func room(_ hub: Hub) -> (Double, Double) {
            let j = hub.at, more = hub.need - half[j]
            guard gaps[j] >= 0 else { return (max(0, more), max(0, more)) }
            return (max(0, j > 0 ? more + CrosswordFigure.gap - gaps[j] : more), max(0, j + 1 < half.count ? more + CrosswordFigure.gap - max(0, gaps[j + 1]) : more))
        }
        /// Letter `j`'s middle, with `a` and `b` standing upright across the
        /// word; `level`: the word is, so they need no more room.
        func place(_ j: Int, _ a: Hub?, _ b: Hub?) -> Double {
            if let stands { return at[j] + stands[j] }
            var x = at[j]
            if let a, j >= a.at { let (before, after) = room(a); x += before + (j > a.at ? after : 0) }
            if let b, j >= b.at { let (before, after) = room(b); x += before + (j > b.at ? after : 0) }
            return x
        }
        /// The same with all that stand across it.
        func place(_ j: Int, _ hubs: [Hub], level: Bool = false) -> Double {
            if level { return at[j] }
            if let stands { return at[j] + stands[j] }
            var x = at[j]
            for hub in hubs where j >= hub.at { let (before, after) = room(hub); x += before + (j > hub.at ? after : 0) }
            return x
        }
        func length(_ hubs: [Hub], level: Bool = false) -> Double {
            if level { return long }
            if let stands { return long + stands[at.count] }
            return hubs.reduce(long) { all, hub in let (before, after) = room(hub); return all + before + after }
        }
        func length(_ a: Hub?, _ b: Hub?) -> Double {
            if let stands { return long + stands[at.count] }
            return [a, b].reduce(long) { all, hub in hub.map { let (before, after) = room($0); return all + before + after } ?? all }
        }
    }

    /// `hurry`: by word, 0 at an easy pace to 1 where it comes so soon that there is no time to go far.
    /// `more`: what else each word has on either side of it, its reading: above
    /// one that goes across and below; to the right of one that goes down and to the left.
    init(words: [[CrosswordLayout.Letter]], falls: [Bool], shape: Double, reach: Double, hurry: [Double], more: [(up: Double, down: Double)] = []) {
        var rows = words.map(Row.init)
        for i in more.indices { rows[i].more = more[i] }
        let links = Self.search(rows, falls: falls, shape: shape, reach: reach, hurry: hurry)
        let open = Self.set(rows, falls: falls, links: links, changed: nil)
        // Closed up, two words may come too near each other: then as far as they can be.
        func closed(_ changed: Bool) -> Setting {
            let all = Self.set(rows, falls: falls, links: links, changed: changed)
            return [1, 0.75, 0.5, 0.25].lazy.map { open.blended(all, $0) }.first { !Self.touches($0, links, by: 0.14) } ?? open
        }
        self.links = links; level = closed(false); changed = closed(true)
    }

    /// `changed`: whether its words have changed over. A word that is level then needs
    /// no more room for a shared letter than any other; nil, all do.
    private static func set(_ rows: [Row], falls: [Bool], links: [Link], changed: Bool?) -> Setting {
        var out = Setting(places: [], pins: [], starts: [], ends: [], boxes: [])
        var hubs = [[Row.Hub]](repeating: [], count: links.count)
        for (i, link) in links.enumerated() { if let mine = link.mine { hubs[i].append(.init(at: mine, need: link.need)); hubs[link.from].append(.init(at: link.on, need: link.need)) } }
        for i in links.indices {
            let flat = changed.map { $0 == falls[i] } ?? false, link = links[i], way = falls[i] ? PosterPoint(0, 1) : PosterPoint(1, 0), row = rows[i], long = row.length(hubs[i], level: flat)
            var start = PosterPoint(0, 0), pin = way * (long / 2)
            if i > 0 {
                pin = out.places[link.from][link.on]
                if let mine = link.mine { start = pin - way * row.place(mine, hubs[i], level: flat) } else if link.under > 0 { start = out.starts[link.from] + PosterPoint(link.clear, link.under) } else { start = pin + way * (link.clear > 0 ? link.clear : link.clear - long) }
            }
            out.places.append(row.at.indices.map { start + way * row.place($0, hubs[i], level: flat) }); out.pins.append(pin); out.starts.append(start); out.ends.append(start + way * long)
            out.boxes.append(box(row, start, long, falls[i], level: flat))
        }
        return out
    }

    /// On end the tops of a word's letters are to the right.
    private static func box(_ row: Row, _ start: PosterPoint, _ long: Double, _ falls: Bool, level: Bool = false) -> Box {
        let side = level ? 0 : row.side
        let up = (falls ? max(row.up, side) : row.up) + row.more.up, down = (falls ? max(row.down, side) : row.down) + row.more.down
        return falls ? Box(low: start - PosterPoint(down, 0), high: start + PosterPoint(up, long)) : Box(low: start - PosterPoint(0, up), high: start + PosterPoint(long, down))
    }

    @inline(__always) private static func meet(_ a: Box, _ b: Box, _ by: Double) -> Bool { a.low.x < b.high.x + by && a.high.x > b.low.x - by && a.low.y < b.high.y + by && a.high.y > b.low.y - by }
    /// Two words that do not hang on one another lie too near.
    static func touches(_ setting: Setting, _ links: [Link], by: Double = 0.05) -> Bool {
        for i in setting.boxes.indices { for j in 0..<i where links[i].from != j && meet(setting.boxes[i], setting.boxes[j], by) { return true } }
        return false
    }

    /// The figure that can be shown largest, the words crossing wherever they
    /// can: word by word, keeping the best couple of hundred so far.
    private static func search(_ rows: [Row], falls: [Bool], shape: Double, reach: Double, hurry: [Double]) -> [Link] {
        struct Try { var boxes: [Box], links: [Link], start: PosterPoint, cost: Double, low: PosterPoint, high: PosterPoint }
        struct Next { var from: Int, link: Link, start: PosterPoint, old: PosterPoint, last: Box, box: Box, cost: Double, score: Double, all: [Box]? = nil }
        let first = box(rows[0], PosterPoint(0, 0), rows[0].length(nil, nil), falls[0]), n = rows.count
        var tries = [Try(boxes: [first], links: [Link(from: 0, on: 0, mine: nil, clear: 0)], start: PosterPoint(0, 0), cost: 0, low: first.low, high: first.high)]
        func size(_ low: PosterPoint, _ high: PosterPoint) -> Double { let size = high - low; return log(max(size.x / shape, size.y)) + 0.1 * log(size.x / shape + size.y) + 0.4 * log(size.x * size.y) }
        for i in 1..<max(1, n) {
            let was = rows[i - 1], row = rows[i], old = falls[i - 1] ? PosterPoint(0, 1) : PosterPoint(1, 0), way = falls[i] ? PosterPoint(0, 1) : PosterPoint(1, 0)
            var next: [Next] = []
            // Two that go across, one after the other: in a row of its own under the last, or clear of what goes down through that.
            if falls[i] == falls[i - 1] {
                for (index, t) in tries.enumerated() {
                    let last = t.boxes[i - 1], own = row.length(nil, nil), long = last.high.x - last.low.x, over = t.boxes[t.links[i - 1].from], held = t.links[i - 1].mine.map { Row.Hub(at: $0, need: t.links[i - 1].need) }
                    var ways = [0, (long - own) / 2, long - own]
                    if i > 1 { ways += [over.high.x + clear + 0.001 - t.start.x, over.low.x - clear - 0.001 - own - t.start.x] }
                    for shift in ways where shift < long && shift + own > 0 {
                        let first = was.down + was.more.down + hung + row.up + row.more.up
                        var under = first, box = box(row, t.start + PosterPoint(shift, under), own, false)
                        for _ in 0..<i {
                            guard let hit = (0..<(i - 1)).first(where: { meet(box, t.boxes[$0], clear) }) else { break }
                            under = max(under + 0.01, t.boxes[hit].high.y + clear + 0.001 + row.up + row.more.up - t.start.y); box = Self.box(row, t.start + PosterPoint(shift, under), own, false)
                        }
                        // (It opens on the letter over its start.)
                        let on = was.at.indices.min { abs(was.place($0, held, nil) - shift) < abs(was.place($1, held, nil) - shift) } ?? 0, cost = t.cost + 0.30 + 0.25 * (under - first)
                        next.append(Next(from: index, link: Link(from: i - 1, on: on, mine: nil, clear: shift, under: under), start: t.start + PosterPoint(shift, under), old: t.start, last: last, box: box, cost: cost,
                                         score: cost + size(simd_min(t.low, box.low), simd_max(t.high, box.high))))
                    }
                }
            } else { for (index, t) in tries.enumerated() {
                let mine = t.links[i - 1].mine, held = mine.map { Row.Hub(at: $0, need: t.links[i - 1].need) }, base = mine.map { was.place($0, held, nil) } ?? 0
                for a in was.at.indices where a != mine || was.at.count == 1 {
                    // Hung on a letter of the last word: from below or above it (beside, for one that goes across).
                    func add(_ link: Link, _ start: PosterPoint, _ long: Double, _ old: PosterPoint, _ last: Box, _ cost: Double) {
                        let box = box(row, start, long, falls[i])
                        for k in 0..<(i - 1) where meet(box, t.boxes[k], clear) { return }
                        let low = simd_min(simd_min(t.low, box.low), last.low), high = simd_max(simd_max(t.high, box.high), last.high)
                        next.append(Next(from: index, link: link, start: start, old: old, last: last, box: box, cost: cost, score: cost + size(low, high)))
                    }
                    // (A word keeps a letter to itself: one with every letter shared is lost in the whole.)
                    if a != mine, was.at.count > (mine == nil ? 1 : 2), row.at.count > 1, let key = was.keys[a] {
                        for b in row.keys.indices where row.keys[b] == key {
                            let need = max(was.need[a], row.need[b]), on = Row.Hub(at: a, need: need), own = Row.Hub(at: b, need: need), long = was.length(held, on)
                            let start = t.start + old * (base - (mine.map { was.place($0, held, on) } ?? 0)), last = box(was, start, long, falls[i - 1])
                            guard !(0..<(i - 1)).contains(where: { $0 != t.links[i - 1].from && meet(last, t.boxes[$0], clear * 0.6) }) else { continue }
                            let at = was.place(a, held, on), pin = start + old * at, mid = row.place(b, own, nil), all = row.length(own, nil)
                            let wide = long - was.length(held, nil) + all - row.length(nil, nil)
                            // (An N standing in a word on end reads as a Z; and about a narrow letter both words come apart.)
                            add(Link(from: i - 1, on: a, mine: b, clear: 0, need: need), pin - way * mid, all, start, last, t.cost + (key == "n" || key == "z" ? 0.18 : 0) + 0.25 * wide)
                        }
                    }
                    do {
                        let at = was.place(a, held, nil), pin = t.start + old * at, last = t.boxes[i - 1], out = falls[i - 1] ? (max(was.up, was.side) + was.more.up, max(was.down, was.side) + was.more.down) : (was.down + was.more.down, was.up + was.more.up)
                        for side in [1.0, -1] {
                            // Past whatever is in its way: there is always room further out.
                            var far = (side > 0 ? out.0 : out.1) + hung, extra = 0.0; let own = row.length(nil, nil)
                            for _ in 0..<i {
                                let start = pin + way * (side > 0 ? far : -far - own), box = box(row, start, own, falls[i])
                                guard let hit = (0..<(i - 1)).first(where: { meet(box, t.boxes[$0], clear) }) else { break }
                                let edge = side > 0 ? simd_dot(t.boxes[hit].high - pin, way) : simd_dot(pin - t.boxes[hit].low, way), to = max(far + 0.01, edge + clear + 0.001)
                                extra += to - far; far = to
                            }
                            add(Link(from: i - 1, on: a, mine: nil, clear: side * far), pin + way * (side > 0 ? far : -far - own), own, t.start, last, t.cost + 0.30 + 0.16 * (1 - hurry[i]) + 0.25 * extra + (side > 0 ? 0 : 0.14))
                        }
                    }
                }
            } }
            // Or across any word further back that lies the other way (the owner, 26 Dec 2026: "use any letter
            // from any existing word in that line to make the proper crossword"). It costs the way there, which
            // is little at an easy pace and dear where there is no time for it. (A word that gets another across
            // it opens a little: everything is set again, so only the best so far are tried.)
            if i > 1, row.at.count > 1, hurry[i] < 0.9 || falls[i] == falls[i - 1] {
                for (index, t) in tries.prefix(16).enumerated() {
                    let here = (t.boxes[i - 1].low + t.boxes[i - 1].high) / 2
                    for from in stride(from: i - 2, through: 0, by: -1) where falls[from] != falls[i] {
                        let old = rows[from]
                        var used = t.links.filter { $0.from == from && $0.mine != nil }.map(\.on)
                        if from > 0, let mine = t.links[from].mine { used.append(mine) }
                        guard old.at.count > used.count + 1 else { continue }
                        for a in old.at.indices where used.allSatisfy({ abs($0 - a) > 1 }) {
                            guard let key = old.keys[a] else { continue }
                            for b in row.keys.indices where row.keys[b] == key {
                                let need = max(old.need[a], row.need[b]), links = t.links + [Link(from: from, on: a, mine: b, clear: 0, need: need)], all = Self.set(rows, falls: falls, links: links, changed: nil)
                                guard !(0..<i).contains(where: { $0 != from && meet(all.boxes[i], all.boxes[$0], clear) }), !Self.touches(all, links, by: clear * 0.6) else { continue }
                                let low = all.boxes.reduce(PosterPoint(repeating: .infinity)) { simd_min($0, $1.low) }, high = all.boxes.reduce(PosterPoint(repeating: -.infinity)) { simd_max($0, $1.high) }
                                let far = simd_length((all.boxes[i].low + all.boxes[i].high) / 2 - here) / reach, cost = t.cost + (0.07 + 0.45 * hurry[i]) * far + (key == "n" || key == "z" ? 0.18 : 0)
                                next.append(Next(from: index, link: links[i], start: all.starts[i], old: t.start, last: all.boxes[i - 1], box: all.boxes[i], cost: cost, score: cost + size(low, high), all: all.boxes))
                            }
                        }
                    }
                }
            }
            let best = next.indices.sorted { next[$0].score < next[$1].score }.prefix(200)
            tries = best.map { k in
                let to = next[k]; var t = tries[to.from]
                t.links.append(to.link); t.start = to.start; t.cost = to.cost
                if let all = to.all {
                    t.boxes = all; t.low = all.reduce(all[0].low) { simd_min($0, $1.low) }; t.high = all.reduce(all[0].high) { simd_max($0, $1.high) }
                } else {
                    t.boxes[i - 1] = to.last; t.boxes.append(to.box)
                    t.low = simd_min(simd_min(t.low, to.box.low), to.last.low); t.high = simd_max(simd_max(t.high, to.box.high), to.last.high)
                }
                return t
            }
        }
        return tries[0].links
    }
}
