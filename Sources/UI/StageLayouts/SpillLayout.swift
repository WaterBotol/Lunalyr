import CoreText
import SwiftUI
import simd

/// Spill: each word drops in and knocks the last one off. Its letters tumble
/// down and pile up at the foot, real weight on real weight. Where the line is
/// over and there is time to read it whole, the heap jumps up and is the line;
/// where there is not, the last word stays above it. Either way the next
/// line's first word knocks it off, and the old letters fall out of the stage.
///
/// The fall is worked out once, in the plan (`SpillFall`), and only played
/// back: the same for both neighbours of the line. No letter of the heap
/// stirs once it lies, so each word's part of it is one path, built with it.
///
/// A reading is what its word lands on: a row of letters as wide as the word,
/// down a hair before it, that gives under the blow. It is knocked off with the
/// word, and its letters are the small ones in the heap. The voices behind the
/// lead come from the other side: up from below, letter by letter, against the
/// floor the heap lies on, so that the heap hops; they stand under it, wide
/// apart, while they are sung, and drop away. In a break nothing holds anything
/// up: the line comes down, and the floor is a skin the music beats (`SpillPit`).
enum SpillLayout: PosterLayout {
    static let timing = LyricComposition.spill.posterTiming!
    static let restShare = 0.092
    nonisolated static let sets: PosterSets = .all

    /// How long the heap takes to jump up and be the line, the last letter in.
    nonisolated static let jump = 0.66
    /// How long a word takes to drop in, how far ahead of the voice it is
    /// down, and how long before that it has knocked the last one off.
    nonisolated static let drop = 0.13, early = 0.02, knock = 0.035
    /// What pulls the letters down. (3000 until 27 Dec 2026: they are down in seven eighths of the time now, and then the word stands over a heap that lies.)
    nonisolated static let weight = 3900.0
    /// How far something has come down `since` it was let go: faster and faster up to a speed at which it is out of sight before one sees that it no longer gains.
    nonisolated static func down(_ since: Double, from speed: Double, gaining: Double) -> Double {
        let most = 5200.0, t = min(since, max(0, (most - speed) / (2 * gaining)))
        return (speed + gaining * t) * t + most * max(0, since - t)
    }

    /// When the heap jumps up into the full line, or nil where that could not
    /// be let stand (`PosterWhole`): then the last word stays above the heap.
    /// `goes`: when the stage goes to the next line; `exit`: when this one goes by itself.
    nonisolated static func gathers(_ line: PosterLine, goes: Double?, exit: Double) -> Double? {
        guard line.timed, stops(line).count > 1 else { return nil }
        let start = PosterWhole.read(line)
        return PosterWhole.fits(line, from: start, move: jump, leaves: goes ?? exit, last: goes == nil) ? start : nil
    }

    /// Which words stand together. One by one, unless they come so fast that
    /// a word would knock off another more than three times a second, which is
    /// frantic, and more than some eyes can take: then a few stand together,
    /// each still dropping in as it is sung, and are knocked off as one.
    nonisolated static func stops(_ line: PosterLine) -> [Range<Int>] {
        guard line.timed else { return line.words.isEmpty ? [] : [0..<line.words.count] }
        var all: [Range<Int>] = [], from = 0
        while from < line.words.count {
            var to = from + 1
            func lasts() -> Double { line.words[to].start - line.words[from].start }
            if to < line.words.count, lasts() < line.real(1.0 / 3) {
                let least = line.real(lasts() < line.real(0.24) ? 0.5 : 1.0 / 3)
                while to < line.words.count, to - from < 5, lasts() < least { to += 1 }
            }
            all.append(from..<to); from = to
        }
        return all
    }

    // MARK: The plan

    struct Plan {
        /// What falls as one: a letter, with whatever sits on it.
        struct Piece {
            var word: Int
            var outline: [[PosterPoint]], pictures: [PosterType.Letter]
            var solid: SpillSolid
            /// Its centre of mass in the word as it is sung, and in the full line, in points.
            var stands: PosterPoint, home: PosterPoint
            /// It is of the word's reading.
            var reads = false
            /// Its way down, a sixtieth of a second at a time, in points; none in the last word.
            var way: [SpillFall.Step] = []
            /// How long after its word is knocked off it first touches anything.
            var lands = 0.0
        }
        struct Word {
            var word: PosterLine.Word, type: PosterType, pieces: Range<Int>
            /// The word while it is sung and in the full line: its baseline's start and an em, in points.
            var at: PosterPoint, size: Double, home: PosterPoint, homeSize: Double
            /// Its place among those that stand together.
            var stop: Int
            /// When it starts to come down and from how far up, is down, and is knocked off itself (never: the last).
            var begins: Double, above = 0.0, lands: Double, falls: Double
            /// When all of it lies still.
            var rests: Double
            /// How much a knock moves it: less where words come fast.
            var calm: Double
            var sung = Path(), rest = Path(), whole = Path()
            /// The same of its reading, whose pieces come after the word's own.
            var read: (sung: Path, rest: Path, whole: Path)?
            func box(_ at: PosterPoint, _ size: Double) -> CGRect { CGRect(x: at.x + type.box.minX * size, y: at.y + type.box.minY * size, width: type.box.width * size, height: type.box.height * size) }
            var sungBox: CGRect { box(at, size) }
            var homeBox: CGRect { box(home, homeSize) }
        }
        var line: PosterLine
        var words: [Word], pieces: [Piece]
        /// An em of the letters in the heap, in points, and what the heap may reach up to.
        var small: Double, limit: Double
        var rect: CGRect
        /// Far out on both sides: the heap ends before it gets there.
        var walls: ClosedRange<Double>
        /// How tall a screen this is, against the sketch's: speeds and falls go by it.
        var scale: Double
        var answers: [Answer] = []
    }

    /// A voice behind the lead, under the floor.
    struct Answer {
        struct Letter { var word: Int, path: Path, at: PosterPoint, half: PosterPoint, picture: (text: String, size: Double)? }
        struct Word { var word: PosterLine.Word, type: PosterType, at: PosterPoint, box: CGRect }
        var answer: PosterLine.Answer
        var words: [Word], letters: [Letter]
        var size: Double, box: CGRect
        /// How far below its place is out of the picture.
        var deep: Double
        /// When it lets go, unless the stage turns first.
        var leaves: Double
    }

    /// Where a line may be: the block; for a chorus nearly the whole width.
    static func field(_ line: PosterLine, in room: PosterRoom) -> CGRect { line.loud ? room.wide.insetBy(dx: room.wide.width * 0.02, dy: 0) : room.block }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let face = PosterFace.named("AvenirNextCondensed-Heavy")
        let own = line.words.map { PosterType.set($0.text.uppercased(), face, curve: 10) }, blocks = blocks(line, own, face), types = blocks.map(\.type)
        // One that is answered has its floor higher: the other voice is under it.
        var rect = field(line, in: room)
        let foot = rect
        if !line.answers.isEmpty { rect.size.height *= 1 - under }
        let scale = room.whole.height / 0.72 / 1116
        var plan = Plan(line: line, words: [], pieces: [], small: 1, limit: rect.maxY, rect: rect, walls: room.wide.minX...room.wide.maxX, scale: scale)
        guard !line.words.isEmpty else { return plan }
        let apart = line.reads ? 0.17 : LyricRuns.writtenWithoutSpaces(line.words[0].text) ? 0.12 : 0.26, homes = set(types, apart: apart, in: rect, rightToLeft: line.rightToLeft)
        let stops = stops(line), last = stops[stops.count - 1].lowerBound

        // In a long line the readings fall in bits of two or three letters: more bodies would take too long to work out.
        let script = blocks.reduce(0) { $0 + $1.said }, said = blocks.reduce(0) { $0 + $1.type.letters.count - $1.said }, bits = said == 0 ? 1 : max(1, Int((Double(said) / Double(max(16, 60 - script))).rounded(.up)))
        for (stop, words) in stops.enumerated() { for i in words {
            let from = plan.pieces.count
            plan.pieces += pieces(Array(types[i].letters[..<blocks[i].said]), word: i, reads: false) + pieces(Array(types[i].letters[blocks[i].said...]), word: i, reads: true, bits: bits)
            let word = line.words[i], gap = i > 0 ? word.start - line.words[i - 1].start : 1, long = min(drop, max(0.06, gap * 0.5)), lands = word.start - early * min(1, gap / 0.3)
            plan.words.append(.init(word: word, type: types[i], pieces: from..<plan.pieces.count, at: .zero, size: 1, home: homes[i].at, homeSize: homes[i].size, stop: stop,
                                    begins: lands - long, lands: lands, falls: .infinity, rests: .infinity, calm: 1 / line.pace(i)))
        } }
        // When each is knocked off, on the fall's own sixtieths.
        for (words, next) in zip(stops, stops.dropFirst()) {
            let by = plan.words[next.lowerBound], hit = max(plan.words[words.upperBound - 1].lands + 0.02, by.lands - knock * min(1, by.calm * 1.4))
            for i in words { plan.words[i].falls = line.start + ((hit - line.start) * 60).rounded() / 60 }
        }

        // The heap's letters: as large as lets them all lie below the word being sung.
        let falls = last > 0, heap = falls ? plan.words[last].pieces.lowerBound : 0
        let tall = own.map { Double($0.box.height) }.max() ?? 0.7
        let ink = plan.pieces[0..<heap].reduce(0) { $0 + $1.solid.mass }
        var small = 0.235 * rect.height / tall, deep = 0.0
        plan.small = small
        if falls {
            // How closely they lie: many small ones less so than a few.
            let dense = 0.65 - 0.0012 * Double(min(100, max(0, heap - 30)))
            func depth(_ size: Double) -> Double { 0.75 * tall * size + ink * size * size / (dense * rect.width) }
            while depth(small) > 0.42 * rect.height { small *= 0.97 }
            deep = max(0.24 * rect.height, depth(small))
        }
        let sky = rect.height - (falls ? deep + 0.05 * rect.height : 0)
        plan.limit = rect.minY + sky + 0.03 * rect.height
        let stage = CGRect(x: rect.minX + rect.width * 0.015, y: rect.minY + sky * 0.02, width: rect.width * 0.97, height: sky * 0.96)
        for words in stops {
            // By itself in the middle; a few together in their order; all there are, as the full line.
            let spots = falls || words.count == 1 ? set(Array(types[words]), apart: apart, in: stage, rightToLeft: line.rightToLeft) : homes
            for (i, spot) in zip(words, spots) {
                plan.words[i].at = spot.at; plan.words[i].size = spot.size
                // One that joins others in a row below them does not come down across those.
                let joins = i > words.lowerBound && plan.words[i].sungBox.minY > plan.words[words.lowerBound].sungBox.midY
                plan.words[i].above = joins ? 0.5 * plan.words[i].sungBox.height : sky + room.reach.height
                for p in plan.words[i].pieces {
                    plan.pieces[p].stands = spot.at + plan.pieces[p].solid.centre * spot.size
                    plan.pieces[p].home = plan.words[i].home + plan.pieces[p].solid.centre * plan.words[i].homeSize
                }
            }
        }
        if falls {
            // They get smaller as they fall, whatever size they were sung in.
            small = min(small, 0.74 * (plan.words[..<last].map(\.size).min() ?? small))
            // One that comes too high falls again, smaller.
            for _ in 0..<6 {
                let top = fall(&plan, heap, small: small)
                plan.small = small
                if top >= plan.limit { break }
                small *= max(0.8, min(0.95, (rect.maxY - plan.limit) / (rect.maxY - top)))
            }
            small = plan.small
        }
        for i in plan.words.indices {
            let word = plan.words[i], steps = word.pieces.map { plan.pieces[$0].way.count }.max() ?? 0
            func paths(_ reads: Bool) -> (sung: Path, rest: Path, whole: Path) {
                let pieces = plan.pieces[word.pieces].filter { $0.reads == reads }[...]
                return (Self.path(pieces) { Pose(at: $0.stands, size: word.size) }, steps > 0 ? Self.path(pieces) { Pose(at: $0.way.last!.at, turn: $0.way.last!.turn, size: small) } : Path(), Self.path(pieces) { Pose(at: $0.home, size: word.homeSize) })
            }
            (plan.words[i].sung, plan.words[i].rest, plan.words[i].whole) = paths(false)
            if word.word.reading != nil { plan.words[i].read = paths(true) }
            if steps > 0 { plan.words[i].rests = word.falls + Double(steps) / 60 }
        }
        plan.answers = line.answers.enumerated().map { i, one in
            var set = answer(one, face, in: CGRect(x: foot.minX, y: rect.maxY, width: foot.width, height: foot.maxY - rect.maxY), rightToLeft: line.rightToLeft, down: room.screen.maxY)
            // (The next one needs the place.)
            if i + 1 < line.answers.count { set.leaves = min(set.leaves, max(one.end, line.answers[i + 1].start - 0.16)) }
            return set
        }
        return plan
    }

    // MARK: Readings and answers

    /// How much of the stage's height is under the floor of a line that is answered.
    nonisolated static let under = 0.17

    /// Each word with its reading under it, as one block of type: letters from `said` on are the reading's.
    /// All of a line's are on one line; each is as wide as its word, drawn apart if need be.
    private static func blocks(_ line: PosterLine, _ own: [PosterType], _ face: CTFont) -> [(type: PosterType, said: Int)] {
        let tall = own.map { Double($0.box.height) }.max() ?? 0.7, foot = own.map { Double($0.box.maxY) }.max() ?? 0
        return zip(line.words, own).map { word, own in
            guard let reading = word.reading else { return (own, own.letters.count) }
            let said = PosterType.set(reading.uppercased(), face, curve: 8), fits = min(0.42 * tall / said.cap, max(0.29 * tall / said.cap, Double(own.box.width / said.box.width)))
            // (Of a few sizes only: a letter's body is worked out once for each.)
            let size = max(1, (fits / 0.03).rounded(.down)) * 0.03
            let apart = said.letters.count > 1 ? min(0.30 * size, max(0, Double(own.box.width) - Double(said.box.width) * size) / Double(said.letters.count - 1)) : 0
            let wide = Double(said.box.width) * size + apart * Double(said.letters.count - 1)
            let left = Double(own.box.midX) - wide / 2 - Double(said.box.minX) * size, base = foot + 0.075 * tall - Double(said.box.minY) * size
            var type = own
            type.letters += said.letters.enumerated().map { k, letter in
                var letter = letter
                letter.x = letter.x * size + left + apart * Double(k); letter.advance *= size
                letter.outline = letter.outline.map { $0.map { PosterPoint($0.x * size, $0.y * size + base) } }
                letter.picture = letter.picture.map { CGRect(x: $0.minX * size, y: $0.minY * size + base, width: $0.width * size, height: $0.height * size) }
                return letter
            }
            type.box = PosterType.inked(type.letters)
            return (type, own.letters.count)
        }
    }

    /// An answer in one row, its letters wide apart: the lead's stand close.
    private static func answer(_ one: PosterLine.Answer, _ face: CTFont, in strip: CGRect, rightToLeft: Bool, down: Double) -> Answer {
        let texts = one.words.map { $0.text.uppercased() }, joined = texts.contains { $0.unicodeScalars.contains { (0x600...0xDFF).contains($0.value) } }
        let close = texts.map { PosterType.set($0, face) }, top = close.map { Double($0.box.minY) }.min() ?? -0.7, foot = max(0, close.map { Double($0.box.maxY) }.max() ?? 0)
        let gaps = Double(close.reduce(0) { $0 + max(0, $1.letters.count - 1) }), ink = close.reduce(0) { $0 + Double($1.box.width) }, words = Double(one.words.count - 1)
        var size = 0.68 * strip.height / (foot - top)
        // As far apart as there is room for, up to more than half an em.
        let most = joined ? 0 : 0.55, apart = gaps + 2 * words > 0 ? min(most, max(joined ? 0 : 0.05, (0.94 * strip.width / size - ink - 0.35 * words) / (gaps + 2 * words))) : 0, space = 0.35 + 2 * apart
        size = min(size, 0.94 * strip.width / (ink + gaps * apart + words * space))
        let types = apart > 0 ? texts.map { PosterType.set($0, face, tracking: apart, curve: 10) } : close
        var x = strip.midX - (ink + gaps * apart + words * space) * size / 2, set = Answer(answer: one, words: [], letters: [], size: size, box: .null, deep: 0, leaves: one.end + 0.22)
        let base = strip.maxY - foot * size - 0.02 * strip.height
        var at = [PosterPoint](repeating: .zero, count: types.count)
        for i in rightToLeft ? types.indices.reversed() : Array(types.indices) { at[i] = PosterPoint(x - types[i].box.minX * size, base); x += (types[i].box.width + space) * size }
        for (i, type) in types.enumerated() {
            let box = type.box
            set.words.append(.init(word: one.words[i], type: type, at: at[i], box: CGRect(x: at[i].x + box.minX * size, y: at[i].y + box.minY * size, width: box.width * size, height: box.height * size)))
            set.box = set.box.union(set.words[i].box)
            for piece in pieces(type.letters, word: i, reads: false) {
                let centre = piece.solid.centre
                set.letters.append(.init(word: i, path: path([piece]) { _ in Pose(at: .zero, size: size) }, at: at[i] + centre * size, half: piece.solid.half * size, picture: piece.pictures.first.flatMap { letter in letter.picture.map { (letter.text, $0.width * size) } }))
            }
        }
        set.deep = down - set.box.minY + 0.1 * strip.height
        return set
    }

    /// How long an answer's letter takes up from below, and when it is there.
    nonisolated static let rises = 0.17
    static func hits(_ one: Answer, _ k: Int) -> Double {
        let word = one.letters[k].word, first = one.letters.firstIndex { $0.word == word } ?? k, count = one.letters.filter { $0.word == word }.count
        return one.words[word].word.start - 0.03 + Double(k - first) * min(0.028, 0.10 / Double(max(1, count)))
    }
    /// How far below its place an answer's letter is, how far it is turned, and whether
    /// it is there. Thrown up, it is slower the higher it comes; let go, it drops.
    static func rise(_ one: Answer, _ k: Int, at t: Double, until: Double) -> (down: Double, turn: Double, there: Bool) {
        let hit = hits(one, k), leaves = min(one.leaves, until), begins = hit - rises
        guard t > begins, begins < leaves else { return (one.deep, 0, false) }
        var chance = SpillChance(one.answer.id &* 77 &+ k &* 13 &+ one.letters.count)
        let left = 1 - min(1, (t - begins) / rises)
        var down = one.deep * left * left, turn = chance.next(-0.5, 0.5) * left
        // Against the floor, and a little back from it.
        down += 0.10 * one.size * ring(t - hit, 3.6, 0.6)
        let since = t - leaves - chance.next(0, 0.05)
        if since > 0 { down += (0.25 + 7.2 * since) * since * one.deep; turn += chance.next(-3, 3) * since }
        return (down, turn, down < one.deep * 1.001 || since <= 0)
    }
    /// The heap hops where an answer strikes the floor from below: how far up a letter that lies at `x` is.
    static func hop(_ plan: Plan, _ x: Double, from: Double, at t: Double) -> Double {
        var up = 0.0
        for one in plan.answers { for word in one.words {
            let hit = word.word.start, since = (t - hit) / 0.30
            guard hit > from, since > 0, since < 1 else { continue }
            let off = max(0, abs(x - word.box.midX) - word.box.width / 2) / (0.16 * plan.rect.width)
            up = max(up, 30 * plan.scale * 4 * since * (1 - since) * exp(-off * off))
        } }
        return up
    }
    static func hops(_ plan: Plan, at t: Double) -> Bool { plan.answers.contains { $0.words.contains { t > $0.word.start && t < $0.word.start + 0.30 } } }

    /// Lets the letters fall, `small` points to their em. How high the heap comes.
    private static func fall(_ plan: inout Plan, _ heap: Int, small: Double) -> Double {
        let rect = plan.rect, left = rect.minX / small, wide = rect.width / small, unit = plan.scale / small
        var chance = SpillChance(plan.line.seed), drops: [SpillFall.Drop] = []
        // Each letter makes for where the heap is low near it, so that it
        // comes out broad and not one steep pile in the middle.
        var heights = [Double](repeating: 0, count: 32)
        let bin = wide / 32, half = 0.5
        for p in 0..<heap {
            let piece = plan.pieces[p], word = plan.words[piece.word], from = piece.stands / small, size = piece.solid.half
            let reach = max(1, Int((size.x + size.y) / 2 / bin + 0.5)), x = from.x - left
            var best = (cost: Double.infinity, bin: 16, high: 0.0)
            for b in 0..<32 {
                let middle = (Double(b) + 0.5) * bin
                guard middle > size.y + 0.05, middle < wide - size.y - 0.05 else { continue }
                let high = heights[max(0, b - reach)...min(31, b + reach)].max()!, off = middle / wide * 2 - 1
                let cost = high + 0.45 * abs(middle - x) + 1.6 * off * off
                if cost < best.cost { best = (cost, b, high) }
            }
            let goal = left + (Double(best.bin) + 0.5) * bin
            for b in max(0, best.bin - reach)...min(31, best.bin + reach) { heights[b] = best.high + piece.solid.mass / (Double(2 * reach + 1) * bin * 0.62) }
            let down = chance.next(350, 900) * unit, deep = rect.maxY / small - from.y - best.high, g = weight * unit
            let time = max(0.1, ((down * down + 2 * g * max(0.2, deep)).squareRoot() - down) / g)
            let aside = min(420 * unit, max(-420 * unit, (goal - from.x) / time)) + chance.next(-60, 60) * unit
            drops.append(.init(solid: p, at: from, velocity: PosterPoint(aside, down), spin: chance.next(-5, 5) * (0.5 + 0.5 * word.calm), from: Int(((word.falls - plan.line.start) * 60).rounded())))
        }
        let fall = SpillFall(drops, plan.pieces[0..<heap].map(\.solid), floor: rect.maxY / small, sides: left + half...left + wide - half, walls: plan.walls.lowerBound / small...plan.walls.upperBound / small, gravity: weight * unit)
        var top = rect.maxY
        for p in 0..<heap {
            plan.pieces[p].way = fall.ways[p].map { .init(at: $0.at * small, turn: $0.turn) }
            plan.pieces[p].lands = Double(max(1, fall.lands[p])) / 60
            let lies = plan.pieces[p].way.last!, c = cos(lies.turn), s = sin(lies.turn)
            for corner in plan.pieces[p].solid.corners { top = min(top, lies.at.y + (corner.x * s + corner.y * c) * small) }
        }
        return top
    }

    /// What falls as one. Letters joined in writing, or stacked, stay together, and so do `bits` of a reading.
    private static func pieces(_ letters: [PosterType.Letter], word: Int, reads: Bool, bits: Int = 1) -> [Plan.Piece] {
        let joined = letters.contains { $0.text.unicodeScalars.contains { (0x600...0xDFF).contains($0.value) || (0xFB50...0xFEFF).contains($0.value) } }
        var groups: [[PosterType.Letter]] = []
        for letter in letters where !letter.outline.isEmpty || letter.picture != nil {
            // An accent of its own has no width: it goes with its letter.
            if let last = groups.last, joined || letter.advance < 0.02 || last.count < bits { groups[groups.count - 1].append(letter) } else { groups.append([letter]) }
        }
        return groups.map { letters in
            let outline = letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) } } }
            return .init(word: word, outline: outline, pictures: letters.filter { $0.picture != nil }, solid: solid(letters, reads: reads), stands: .zero, home: .zero, reads: reads)
        }
    }

    /// Letters' bodies, by their outline: a letter is measured once.
    private static var known: [[[PosterPoint]]: SpillSolid] = [:]
    private static func solid(_ letters: [PosterType.Letter], reads: Bool) -> SpillSolid {
        var from = PosterPoint(letters[0].x, 0)
        var outline = letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x - from.x, 0) } } }
        // A reading's, wherever under its word it is.
        if reads, let high = outline.joined().map(\.y).min() { from.y = high; outline = outline.map { $0.map { p in ((p - PosterPoint(0, high)) * 4096).rounded(.toNearestOrAwayFromZero) / 4096 } } }
        for letter in letters { if let box = letter.picture {
            // An emoji is as good as a disc.
            outline.append((0..<14).map { let a = Double($0) / 14 * 2 * .pi; return PosterPoint(box.midX + letter.x - from.x + cos(a) * box.width * 0.46, box.midY + sin(a) * box.height * 0.46) })
        } }
        var solid: SpillSolid
        if let made = known[outline] { solid = made } else {
            solid = SpillSolid(outline)
            if known.count > 600 { known.removeAll() }
            known[outline] = solid
        }
        solid.centre += from
        return solid
    }

    /// The line in rows of one width, as large as the room holds it.
    private static func set(_ types: [PosterType], apart: Double, in rect: CGRect, rightToLeft: Bool) -> [(at: PosterPoint, size: Double)] {
        let boxes = types.map(\.box), tall = boxes.map { Double($0.height) }.max() ?? 0.7, space = apart * tall, across = Double(rect.width), high = Double(rect.height)
        var best: (score: Double, rows: [Range<Int>], sizes: [Double], lead: Double)?
        for count in 1...max(1, min(8, types.count)) {
            let rows = PosterRows.share(boxes.map { $0.width + space }, count)
            var sizes = rows.map { row -> Double in across / (row.reduce(0) { $0 + boxes[$1].width } + space * Double(row.count - 1)) }
            var lead = 0.018 * across
            let shrink = min(1, high / (sizes.reduce(0) { $0 + $1 * tall } + lead * Double(count - 1)))
            sizes = sizes.map { $0 * shrink }; lead *= shrink
            var area = 0.0
            for (row, size) in zip(rows, sizes) { area += row.reduce(0) { $0 + boxes[$1].width } * tall * size * size }
            let score = area / pow(max(1, sizes.max()! / sizes.min()! / 2.2), 1.2)
            if best == nil || score > best!.score { best = (score, rows, sizes, lead) }
        }
        guard let best else { return [] }
        var out = [(at: PosterPoint, size: Double)](repeating: (.zero, 1), count: types.count)
        var y = rect.midY - (best.sizes.reduce(0) { $0 + $1 * tall } + best.lead * Double(best.rows.count - 1)) / 2
        for (row, size) in zip(best.rows, best.sizes) {
            // On one baseline; the row's ink in the middle of its height.
            let top = row.map { boxes[$0].minY }.min()!, foot = row.map { boxes[$0].maxY }.max()!
            let base = y + size * tall / 2 - (top + foot) / 2 * size
            var x = rect.midX - (row.reduce(0) { $0 + boxes[$1].width } + space * Double(row.count - 1)) * size / 2
            for i in rightToLeft ? row.reversed() : Array(row) {
                out[i] = (PosterPoint(x - boxes[i].minX * size, base), size)
                x += (boxes[i].width + space) * size
            }
            y += size * tall + best.lead
        }
        return out
    }

    // MARK: A moment

    /// Where a piece is: its centre of mass, how far it is turned, its em, and
    /// how far it has gone from the sung word's colour (0) to the heap's (1).
    struct Pose: Equatable {
        var at: PosterPoint, turn = 0.0, size: Double, quiet = 0.0
        func map(_ p: PosterPoint, _ c: Double, _ s: Double) -> CGPoint { CGPoint(x: at.x + (p.x * c - p.y * s) * size, y: at.y + (p.x * s + p.y * c) * size) }
    }

    /// The moments of a line that hang on its neighbours, the same for both.
    struct Cue: Equatable {
        /// The first word (of a line timed as one, all of it) coming down.
        var begins: Double, lands: Double
        /// When the heap jumps up, where there is time to read what it makes.
        var gathers: Double?
        /// When the next line's first word knocks off what stands, or it falls by itself.
        var ends: Double

        init(_ here: PosterLine, after: PosterLine?, comes: Double?, goes: Double?, exit: Double) {
            (begins, lands) = Self.down(here, comes)
            ends = exit
            if let after, goes != nil { let next = Self.down(after, goes); ends = max(next.begins + 0.01, next.lands - SpillLayout.knock) }
            // (The three dots of a break are too light to knock a word over, and would lie on it: it has fallen as they come.)
            if let after, after.rest, goes != nil { ends = max((here.words.last?.start ?? here.start) + 0.18, after.start - 0.36) }
            gathers = SpillLayout.gathers(here, goes: goes, exit: exit)
        }

        /// A line's first word down on the stage, by the hand-over or by itself.
        static func down(_ line: PosterLine, _ comes: Double?) -> (begins: Double, lands: Double) {
            let from = max(comes ?? line.start - 0.04, line.start - SpillLayout.early - SpillLayout.drop)
            return (from, max(line.start - SpillLayout.early, from + 0.09))
        }
    }

    /// 0, out to 1, back and still: a knock taken.
    nonisolated static func ring(_ t: Double, _ hz: Double, _ z: Double) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * .pi * hz, d = w * (1 - z * z).squareRoot(), top = atan2(d, z * w) / d
        return exp(-z * w * (t - top)) * sin(d * t) / sin(d * top)
    }

    /// How far off its place a word is as it comes down and lands, and how
    /// strongly it is seen: it comes out of nothing on its way past the menu bar.
    /// `reads`: its reading is, which is down first and has the word come down on it.
    static func offset(_ plan: Plan, _ i: Int, at t: Double, _ cue: Cue, reads: Bool = false) -> (y: Double, seen: Double) {
        let begins = i == 0 ? cue.begins : plan.words[i].begins, struck = i == 0 ? cue.lands : plan.words[i].lands, lands = reads ? struck - 0.36 * (struck - begins) : struck
        if t >= lands {
            let since = t - struck
            if reads { return (since > 0.7 ? 0 : 34 * plan.scale * plan.words[i].calm * ring(since, 3.4, 0.58), 1) }
            return (since > 0.5 ? 0 : 20 * plan.scale * plan.words[i].calm * ring(since, 4.4, 0.66), 1)
        }
        let done = max(0, (t - begins) / (lands - begins)), left = 1 - done * done
        return (-left * plan.words[i].above, Easing.smoothstep((1 - left) / 0.75))
    }

    /// When a word is off its place: knocked off, or gathered in with the rest.
    static func leaves(_ plan: Plan, _ i: Int, _ cue: Cue) -> Double { min(plan.words[i].falls, cue.gathers ?? .infinity, cue.ends) }

    /// How long a letter takes to come down to the heap's size.
    private static func shrinks(_ word: Plan.Word) -> Double { 0.26 * pow(word.calm, 1.5) }

    /// Where a piece is at `t`. `whole`: it is of a line that stood complete from the first.
    static func pose(_ p: Int, in plan: Plan, at t: Double, _ cue: Cue) -> Pose {
        let piece = plan.pieces[p], word = plan.words[piece.word], whole = !plan.line.timed, dip = offset(plan, whole ? 0 : piece.word, at: t, cue, reads: piece.reads)
        var pose = whole ? Pose(at: piece.home, size: word.homeSize) : Pose(at: piece.stands, size: word.size)
        let falls = min(word.falls, cue.gathers == nil ? cue.ends : .infinity)
        // What is left of the knock it took itself goes as it is knocked off.
        pose.at.y += dip.y * (t < falls ? 1 : 1 - Easing.smoothstep((t - falls) / 0.08))
        if t > word.falls, !piece.way.isEmpty {
            let since = t - word.falls, x = since * 60, i = min(piece.way.count - 1, Int(x)), j = min(piece.way.count - 1, i + 1), f = min(1, x - Double(i))
            // (Its body may have set out from a little higher, clear of the word before.)
            let first = (piece.way[0].at - piece.stands) * (1 - Easing.smoothstep(since / 0.16))
            pose.at += piece.way[i].at + (piece.way[j].at - piece.way[i].at) * f - piece.stands - first
            pose.turn = piece.way[i].turn + (piece.way[j].turn - piece.way[i].turn) * f
            // Down to the heap's size before it touches it; sooner where words come fast.
            pose.size += (plan.small - word.size) * Easing.smoothstep(since / min(shrinks(word), piece.lands))
            pose.quiet = Easing.smoothstep(since / 0.10)
            if !plan.answers.isEmpty, since > piece.lands { pose.at.y -= hop(plan, pose.at.x, from: word.falls + piece.lands, at: min(t, cue.gathers ?? t)) }
        }
        if let gathers = cue.gathers, t > gathers {
            let since = t - gathers - Double((p * 7) % plan.pieces.count) / Double(plan.pieces.count) * 0.10
            let u = since > 1 ? 1 : StageCurve.settle(since, 2 * .pi * 1.9, damping: 0.80), way = piece.home - pose.at, far = max(1, simd_length(way)), bow = min(1, max(0, u))
            // Bowed a little to its own side of the line; upright before it is there.
            let side = piece.home.x < plan.rect.midX ? 1.0 : -1
            let sideways: Double = side * abs(way.y) / far * 0.34 * bow * (1 - bow), across = PosterPoint(way.y, -way.x)
            let moved: PosterPoint = way * u
            pose.at += moved + across * sideways
            pose.turn = pose.turn.remainder(dividingBy: 2 * .pi) * (1 - Easing.smoothstep(since / 0.42))
            pose.size += (word.homeSize - pose.size) * u
            pose.quiet *= 1 - Easing.smoothstep(since / 0.29)
        }
        guard t > cue.ends else { return pose }
        var chance = SpillChance(plan.line.seed &* 31 &+ p &* 13 &+ 7)
        let late = chance.next(0, 0.036), aside = chance.next(-230, 230), spin = chance.next(-5, 5), hit = chance.next(350, 900)
        if whole || cue.gathers != nil {
            // The full line, knocked away in one.
            let since = max(0, t - cue.ends - late), out = (pose.at.x - plan.rect.midX) / plan.rect.width
            pose.at += PosterPoint((out * 420 + aside) * since, down(since, from: 700, gaining: 6600)) * plan.scale
            pose.turn += spin * since
        } else if piece.way.isEmpty {
            // The last word goes as every word before it; but there is no floor any more.
            let since = t - cue.ends
            pose.at += PosterPoint(aside * 0.6 * since, down(since, from: 0.55 * hit, gaining: 5400)) * plan.scale
            pose.turn += spin * since
            pose.size += (min(plan.small, 0.74 * word.size) - word.size) * Easing.smoothstep(since / shrinks(word))
            pose.quiet = Easing.smoothstep(since / 0.10)
        } else {
            // The heap drops out through the floor as the new word lands, ahead of what comes down after it.
            // What lies lowest goes first, so that none falls into another.
            let since = max(0, t - cue.ends - knock - 0.05 * max(0, plan.rect.maxY - pose.at.y) / max(1, plan.rect.maxY - plan.limit))
            pose.at.y += down(since, from: 160, gaining: 5600) * plan.scale
            pose.turn += spin * 0.08 * since
        }
        return pose
    }

    /// The heap's colour: a word's own, a little darker and deeper, so that
    /// the word being sung stands out; under dark type, paler. The more so the
    /// faster the words come (`calm` below 1): what falls past must not flicker.
    /// Solid, as what has weight is.
    nonisolated static func shade(_ colour: SIMD3<Double>, _ quiet: Double, calm: Double, dark: Double) -> SIMD3<Double> {
        let own = pointwiseMin(SIMD3(repeating: 1), pointwiseMax(SIMD3(), colour))
        let deep = SIMD3(pow(own.x, 1.2), pow(own.y, 1.2), pow(own.z, 1.2)) * (0.24 + 0.34 * calm), pale = own + (1 - own) * (0.66 - 0.30 * calm)
        return own + (deep * (1 - dark) + pale * dark - own) * quiet
    }

    /// One outline of all the pieces of a word.
    static func path(_ pieces: ArraySlice<Plan.Piece>, _ pose: (Plan.Piece) -> Pose) -> Path {
        var path = Path()
        for piece in pieces { add(piece, pose(piece), to: &path) }
        return path
    }
    private static func add(_ piece: Plan.Piece, _ pose: Pose, to path: inout Path) {
        let c = cos(pose.turn), s = sin(pose.turn), centre = piece.solid.centre
        for ring in piece.outline { path.addLines(ring.map { pose.map($0 - centre, c, s) }); path.closeSubpath() }
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.words.isEmpty else { return }
        let t = stage.time, last = here.words.count - 1
        if stage.reduceMotion {
            // Each word in the place of the one before; with the last of them the line, where it can be read. (The stage's time stands at the newest word.)
            guard let now = here.line.timed ? here.words.lastIndex(where: { t >= $0.word.start }) : last else { return }
            let whole = !here.line.timed || now == last && PosterWhole.fits(here.line, from: here.words[last].word.start, move: 0, leaves: stage.goes ?? stage.exitStart, last: stage.goes == nil)
            for i in here.words.indices where whole || i <= now && here.words[i].stop == here.words[now].stop { stand(here, i, home: whole, at: t, pen: &pen) }
            // (The time stands at the lead's newest word: an answer is there with that, until another.)
            if let one = here.answers.last(where: { $0.answer.after <= now }) { answer(one, here, at: .infinity, until: .infinity, opacity: 1, pen: &pen) }
            return
        }
        let cue = Cue(here.line, after: after?.line, comes: stage.comes, goes: stage.goes, exit: stage.exitStart), fades = stage.fades
        guard fades > 0.004 else { return }
        // (Where the next line leaves them their place too they are sung to their end.)
        answer(here, at: t, until: after?.answers.isEmpty == false ? cue.ends + 0.5 : cue.ends, opacity: fades, pen: &pen)
        let tiles = worn(stage)
        for i in here.words.indices {
            if here.line.timed {
                guard t >= (i == 0 ? cue.begins : here.words[i].begins) else { break }
                if t < leaves(here, i, cue) { stand(here, i, home: false, at: t, cue: cue, tiles: tiles, opacity: fades, pen: &pen) } else { move(here, i, at: t, cue, tiles: tiles, opacity: fades, pen: &pen) }
            } else if t >= cue.begins {
                if t < cue.ends { stand(here, i, home: true, at: t, cue: cue, tiles: tiles, opacity: fades, pen: &pen) } else { move(here, i, at: t, cue, tiles: tiles, opacity: fades, pen: &pen) }
            }
        }
    }

    /// How much of a word's tile is there: it comes off just before a break, whose letters wear none.
    private static func worn(_ stage: PosterStage) -> Double { !stage.tiles ? 0 : stage.rests && !stage.reduceMotion ? 1 - Easing.smoothstep((stage.time - stage.exitStart + 0.32) / 0.28) : 1 }

    /// A word where it is sung, or in the full line: one path that was built with the plan, and one for its reading.
    private static func stand(_ plan: Plan, _ i: Int, home: Bool, at t: Double, cue: Cue? = nil, tiles: Double = 1, opacity: Double = 1, pen: inout PosterPen) {
        let word = plan.words[i], coat = pen.coat(word.word, waiting: 1), at = home ? word.home : word.at, size = home ? word.homeSize : word.size, was = pen.context
        func map(_ p: PosterPoint) -> PosterPoint { at + p * size }
        func off(_ reads: Bool) -> (y: Double, seen: Double) { cue.map { offset(plan, plan.line.timed ? i : 0, at: t, $0, reads: reads) } ?? (0, 1) }
        let on: Double = !pen.tiles ? 0 : pen.still ? 1 : tiles * Easing.smoothstep((t - word.word.start + 0.05) / 0.12), shade = on > 0.5 ? .color(pen.ink.tileText) : pen.shading(coat, word.type, map), own = off(false)
        if own.y != 0 { pen.context.translateBy(x: 0, y: own.y) }
        if on > 0 { pen.fill(pen.tile(word.type, map), .color(pen.ink.tileColour), opacity * own.seen * on) }
        pen.fill(home ? word.whole : word.sung, shade, opacity * own.seen)
        if let read = word.read {
            // Solid as the word is, and of its colour, only quieter.
            var quieter = coat
            quieter.sample.sung = tone(coat.sample.sung, second, word, pen); quieter.sample.rest = tone(coat.sample.rest, second, word, pen)
            let off = off(true)
            pen.context.translateBy(x: 0, y: off.y - own.y)
            pen.fill(home ? read.whole : read.sung, on > 0.5 ? shade : pen.shading(quieter, word.type, map), opacity * off.seen)
            pen.context.translateBy(x: 0, y: own.y - off.y)
        }
        pictures(plan, i, opacity * own.seen, &pen) { Pose(at: home ? $0.home : $0.stands, size: size) }
        pen.context = was
    }
    /// How far a reading's colour is from its word's to the heap's.
    nonisolated static let second = 0.8
    fileprivate static func tone(_ colour: Color, _ quiet: Double, _ word: Plan.Word, _ pen: PosterPen) -> Color {
        guard quiet > 0 else { return colour }
        let plain = colour.resolve(in: pen.context.environment), c = shade(SIMD3(Double(plain.red), Double(plain.green), Double(plain.blue)), quiet, calm: word.calm, dark: pen.ink.dark)
        return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
    }

    /// The voices behind the lead.
    static func answer(_ plan: Plan, at t: Double, until: Double, opacity: Double, pen: inout PosterPen) {
        for one in plan.answers where t < min(one.leaves, until) + 0.6 { answer(one, plan, at: t, until: until, opacity: opacity, pen: &pen) }
    }
    private static func answer(_ one: Answer, _ plan: Plan, at t: Double, until: Double, opacity: Double, pen: inout PosterPen) {
        // (A voice of its own: its words have the lyric's colours as a line's have.)
        var line = plan.line
        line.words = one.answer.words; line.timed = true
        let theirs = PosterPen(context: pen.context, ink: pen.ink, line: line, time: t, scale: pen.scale, still: t == .infinity)
        for (i, word) in one.words.enumerated() {
            var path = Path()
            for (k, letter) in one.letters.enumerated() where letter.word == i {
                let rise = t == .infinity ? (0, 0, true) : rise(one, k, at: t, until: until)
                guard rise.2 else { continue }
                let c = cos(rise.1), s = sin(rise.1), at = CGPoint(x: letter.at.x, y: letter.at.y + rise.0)
                path.addPath(letter.path, transform: CGAffineTransform(a: c, b: s, c: -s, d: c, tx: at.x, ty: at.y))
                if let picture = letter.picture, !pen.dry { var copy = pen.context; copy.opacity *= opacity; copy.draw(Text(picture.text).font(.system(size: max(1, picture.size * 0.9))), at: at) }
            }
            guard !path.isEmpty else { continue }
            pen.fill(path, theirs.shading(theirs.coat(word.word, waiting: 1), word.type) { word.at + $0 * one.size }, opacity)
        }
    }

    /// A word that is off its place: falling, lying in the heap, gathered or going.
    private static func move(_ plan: Plan, _ i: Int, at t: Double, _ cue: Cue, tiles: Double = 1, opacity: Double, pen: inout PosterPen) {
        let word = plan.words[i], coat = pen.coat(word.word, waiting: 1), gathering = cue.gathers.map { t > $0 } ?? false, there = !plan.line.timed || gathering
        // Its tile it wears only while it stands.
        var worn = 0.0
        if pen.tiles {
            let at = there ? word.home : word.at, size = there ? word.homeSize : word.size
            worn = tiles * (1 - Easing.smoothstep((t - (there ? cue.ends : leaves(plan, i, cue))) / 0.08))
            if gathering, let gathers = cue.gathers { worn *= Easing.smoothstep((t - gathers - 0.42) / 0.16) }
            if worn > 0 { pen.fill(pen.tile(word.type) { at + $0 * size }, .color(pen.ink.tileColour), opacity * worn) }
        }
        let own = coat.sample.sweeps ? coat.sample.sung : coat.sample.rest
        func colour(_ quiet: Double) -> GraphicsContext.Shading { .color(worn > 0.5 ? pen.ink.tileText : tone(own, quiet, word, pen)) }
        if t < cue.ends, let gathers = cue.gathers, t >= gathers + 1.1 {
            pen.fill(word.whole, colour(0), opacity)
            if let read = word.read { pen.fill(read.whole, colour(second), opacity) }
            pictures(plan, i, opacity, &pen) { Pose(at: $0.home, size: word.homeSize) }
            return
        }
        if t < cue.ends, !gathering, t >= word.rests, !hops(plan, at: t) {
            pen.fill(word.rest, colour(1), opacity)
            if let read = word.read { pen.fill(read.rest, colour(1), opacity) }
            pictures(plan, i, opacity * 0.8, &pen) { Pose(at: $0.way.last!.at, turn: $0.way.last!.turn, size: plan.small) }
            return
        }
        let foot = plan.rect.maxY + plan.rect.height + plan.small
        var path = Path(), read = Path(), quiet = 1.0
        for p in word.pieces {
            let pose = pose(p, in: plan, at: t, cue)
            quiet = min(quiet, pose.quiet)
            guard pose.at.y < foot else { continue }
            if plan.pieces[p].reads { add(plan.pieces[p], pose, to: &read) } else { add(plan.pieces[p], pose, to: &path) }
            picture(plan.pieces[p], pose, opacity * (1 - 0.2 * pose.quiet), &pen)
        }
        if !path.isEmpty { pen.fill(path, colour(quiet), opacity) }
        if !read.isEmpty { pen.fill(read, colour(max(quiet, second)), opacity) }
    }

    // MARK: The break

    /// Nothing holds anything up now: what stood comes down on the skin the music
    /// beats (`SpillPit`). It lets go as the break begins, or when the last answer is over.
    nonisolated static func lets(_ before: Plan?, _ rest: PosterRest) -> Double {
        guard let before, let last = before.answers.map({ $0.leaves }).max(), last > rest.takes else { return rest.takes }
        return min(last, rest.takes + 0.35 * min(rest.span, 8))
    }
    /// The line before as it goes on until then.
    static func cue(_ before: Plan, _ rest: PosterRest) -> Cue {
        var cue = Cue(before.line, after: nil, comes: nil, goes: nil, exit: rest.takes)
        cue.ends = .infinity
        return cue
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let t = rest.time
        if rest.reduceMotion {
            let ends = rest.gives.isFinite ? Easing.smoothstep(rest.left / min(1.6, 0.4 * rest.span)) : 1
            // What stood pales, and goes; ahead of a song the heap its first line will make lies there a while.
            if let before {
                pen.context.opacity = (1 - 0.55 * Easing.smoothstep(rest.since / 2.5)) * ends
                var stage = PosterStage(time: rest.takes - 0.001, line: before.line, exitStart: rest.takes, room: rest.room, reduceMotion: true)
                if before.line.timed { stage.time = min(stage.time, (before.line.words.last?.start ?? 0) + 0.01) }
                draw(before, before: nil, after: nil, on: stage, with: &pen)
            } else if let after {
                pen.context.opacity = 0.5 * Easing.smoothstep(rest.since / 2.5) * ends
                for word in after.words where word.rests < .infinity {
                    let sample = pen.coat(word.word, waiting: 1).sample
                    pen.fill(word.rest, .color(sample.rest)); if let read = word.read { pen.fill(read.rest, .color(sample.rest)) }
                }
            }
            return
        }
        let lets = lets(before, rest)
        if let before {
            answer(before, at: t, until: lets, opacity: 1, pen: &pen)
            if t < lets { let cue = cue(before, rest); for i in before.words.indices { move(before, i, at: t, cue, opacity: 1, pen: &pen) }; return }
        }
        let pit = SpillPit.of(before, after, rest)
        pit.run(rest)
        pit.draw(before, after, rest, with: &pen)
    }

    private static func pictures(_ plan: Plan, _ i: Int, _ opacity: Double, _ pen: inout PosterPen, _ pose: (Plan.Piece) -> Pose) {
        for piece in plan.pieces[plan.words[i].pieces] where !piece.pictures.isEmpty { picture(piece, pose(piece), opacity, &pen) }
    }

    /// An emoji, turned as its body is.
    fileprivate static func picture(_ piece: Plan.Piece, _ pose: Pose, _ opacity: Double, _ pen: inout PosterPen) {
        guard !pen.dry, !piece.pictures.isEmpty else { return }
        for letter in piece.pictures {
            guard let box = letter.picture else { continue }
            var copy = pen.context
            copy.opacity = pen.context.opacity * opacity
            copy.translateBy(x: pose.at.x, y: pose.at.y); copy.rotate(by: .radians(pose.turn))
            let middle = (PosterPoint(letter.x + box.midX, box.midY) - piece.solid.centre) * pose.size
            copy.draw(Text(letter.text).font(.system(size: max(1, box.width * pose.size * 0.9))), at: CGPoint(x: middle.x, y: middle.y))
        }
    }
}

// MARK: - The skin

/// A break's letters as bodies on a skin that hangs a little in its middle and
/// that the music beats from below: the lows in the middle, the highs at the
/// sides. The heap hops as hard as it is hit, and lies still when nothing does.
///
/// It goes on for as long as the break: one letter after another swells to a
/// giant among the others and shrinks again, and in a long one they get fewer and
/// all of them larger; later those of the next line drop
/// in, one by one, and as many of the old ones drop through at the foot. Before the singing
/// comes back the whole heap is tossed twice, higher and higher, and thrown out
/// at the top, from where the next word comes down.
///
/// Worked out as it goes, a step every 120th of a second, for the music is not
/// known ahead. One for each place it is drawn in.
@MainActor
final class SpillPit {
    struct Letter {
        /// Of the line before (0) or the next (1), and which of its pieces.
        var line: Int, piece: Int, word: Int
        var at: PosterPoint, turn: Double, size: Double
        var speed = PosterPoint.zero, spin = 0.0
        /// The same a step ago.
        var was: (at: PosterPoint, turn: Double, size: Double)
        /// How far its colour is the heap's.
        var quiet = 0.0
        /// About its centre of mass, an em being 1.
        fileprivate var path = Path(), solid = SpillSolid([])
        fileprivate var corners = 0, field = 0, world = 0
        fileprivate var light = 0.0, easy = 0.0, cosine = 1.0, sine = 0.0, moved = PosterPoint.zero, turned = 0.0, touching = false
        fileprivate var low = PosterPoint.zero, high = PosterPoint.zero
        /// It has dropped through the skin; and is out of the picture.
        fileprivate(set) var out = false, gone = false

        @inline(__always) fileprivate func passing(_ r: PosterPoint) -> PosterPoint { PosterPoint(speed.x - spin * r.y, speed.y + spin * r.x) }
        @inline(__always) fileprivate func shifted(_ r: PosterPoint) -> PosterPoint { PosterPoint(moved.x - turned * r.y, moved.y + turned * r.x) }
        @inline(__always) fileprivate mutating func take(_ p: PosterPoint, _ r: PosterPoint) { speed += p * light; spin += (r.x * p.y - r.y * p.x) * easy }
    }
    private struct Contact {
        var a = 0, b = -1, key = 0
        var n = PosterPoint.zero, ra = PosterPoint.zero, rb = PosterPoint.zero, ground = PosterPoint.zero
        var apart = 0.0, push = 0.0, drag = 0.0, pushMass = 0.0, dragMass = 0.0
    }

    static let step = 1.0 / 120
    /// The most letters of the next line that come in.
    static let most = 34

    private(set) var letters: [Letter] = []
    private(set) var time: Double
    private let takes: Double, gives: Double, stage: CGRect, screen: CGRect, walls: ClosedRange<Double>, scale: Double, gravity: Double, unit: Double, seed: Int
    private var corners: [PosterPoint] = [], fields: [Float] = [], world: [PosterPoint] = []
    private var contacts: [Contact] = []
    /// The letters that are swelling, or have: which, since when, and by how much.
    private var giants: [(letter: Int, from: Double, much: Double)] = [], swollen = 0
    /// The skin, from the left to the right: how far up it is, and how fast.
    private var skin = [Double](repeating: 0, count: SpillPit.pads), beats = [Double](repeating: 0, count: SpillPit.pads)
    private static let pads = 19
    private var tossed = 0, thrown = false, waits: [(at: Double, piece: Int)] = [], leaves: [Double] = []

    // MARK: One for a break

    private struct Key: Hashable { var before: Int?, after: Int?, takes: Double, room: PosterRoom }
    private static var known: [(key: Key, pit: SpillPit)] = []
    static func of(_ before: SpillLayout.Plan?, _ after: SpillLayout.Plan?, _ rest: PosterRest) -> SpillPit {
        let key = Key(before: before?.line.id, after: after?.line.id, takes: rest.takes, room: rest.room)
        if let i = known.firstIndex(where: { $0.key == key }) {
            // (Back in the song: it is let go again. A step or two back is only the clock's.)
            if rest.time > known[i].pit.time - 0.25 { return known[i].pit }
            known.remove(at: i)
        }
        if known.count > 3 { known.removeFirst() }
        let pit = SpillPit(before, after, rest)
        known.append((key, pit))
        return pit
    }

    init(_ before: SpillLayout.Plan?, _ after: SpillLayout.Plan?, _ rest: PosterRest) {
        let room = rest.room
        takes = rest.takes; gives = rest.gives; stage = room.block; screen = room.screen; walls = room.wide.minX...room.wide.maxX
        scale = room.whole.height / 0.72 / 1116; gravity = 3000 * scale; unit = 0.2 * room.block.height
        seed = (rest.before ?? rest.after)?.seed ?? 0
        time = SpillLayout.lets(before, rest)
        if let before {
            let cue = SpillLayout.cue(before, rest)
            for p in before.pieces.indices {
                // As they are there, and as fast.
                let now = SpillLayout.pose(p, in: before, at: time, cue), then = SpillLayout.pose(p, in: before, at: time - 0.004, cue)
                add(before, p, line: 0, at: now.at, turn: now.turn.remainder(dividingBy: 2 * .pi), size: now.size)
                letters[letters.count - 1].speed = (now.at - then.at) / 0.004; letters[letters.count - 1].spin = (now.turn - then.turn).remainder(dividingBy: 2 * .pi) / 0.004
                letters[letters.count - 1].quiet = now.quiet
            }
        }
        let span = gives - takes, old = letters.count
        // A long break: the heap gets fewer, the lowest dropping through one by one, and those that are left larger.
        var early: [Double] = []
        for k in 0..<max(0, old - 9) {
            let at: Double = time + 5 + 1.5 * Double(k)
            if at < gives - 5 { early.append(at) }
        }
        if let after, before == nil || span > 9 {
            // (Each of them in the line's order, on their own way in.)
            let count = min(Self.most, after.pieces.count), from: Double = before == nil ? 0.15 : 0.36 * span, most: Double = before == nil ? 0.55 * span : 0.42 * span
            let over: Double = max(0.3, min(most, span - from - 3.4, 0.42 * Double(count)))
            waits = (0..<count).map { (k: Int) -> (at: Double, piece: Int) in
                let at: Double = time + from + over * Double(k) / Double(max(1, count))
                return (at: at, piece: k)
            }
            if before != nil {
                early = early.filter { $0 < time + from }
                let rest = old - early.count
                for k in 0..<rest {
                    let at: Double = time + from + 0.5 + over * Double(k) / Double(rest)
                    early.append(at)
                }
            }
        }
        leaves = early
    }

    private func add(_ plan: SpillLayout.Plan, _ p: Int, line: Int, at: PosterPoint, turn: Double, size: Double) {
        let piece = plan.pieces[p]
        var letter = Letter(line: line, piece: p, word: piece.word, at: at, turn: turn, size: size, was: (at, turn, size))
        letter.solid = piece.solid
        for ring in piece.outline { letter.path.addLines(ring.map { CGPoint(x: $0.x - piece.solid.centre.x, y: $0.y - piece.solid.centre.y) }); letter.path.closeSubpath() }
        letter.corners = corners.count; letter.world = world.count; letter.field = fields.count
        corners += piece.solid.corners; fields += piece.solid.field; world += [PosterPoint](repeating: .zero, count: piece.solid.corners.count)
        letters.append(letter)
    }

    // MARK: Going on

    func run(_ rest: PosterRest) {
        // Into the middle of it, or back after a while unseen: only the last moment is gone through.
        time = max(time, rest.time - 1.5)
        while time < rest.time { step(rest) }
    }

    /// How large each letter is to be: all together fill a good part of the stage, whatever they are;
    /// one after another is a giant for a while.
    private func sizes() -> [Double] {
        var shares = [Double](repeating: 1, count: letters.count)
        for giant in giants { shares[giant.letter] *= 1 + giant.much * Easing.smoothstep((time - giant.from) / 1.3) * (1 - Easing.smoothstep((time - giant.from - 5.2) / 1.9)) }
        let ink = zip(letters, shares).reduce(0) { $0 + ($1.0.out ? 0 : $1.0.solid.mass * $1.1 * $1.1) }
        guard ink > 0 else { return shares }
        let size = min(0.95 * stage.height, (0.30 * stage.width * stage.height / max(ink, 0.35)).squareRoot())
        // (None taller than half the stage.)
        return zip(letters, shares).map { letter, share in min(size * share, 0.50 * stage.height / max(0.2, letter.solid.radius * 1.5)) }
    }

    /// The skin at `x`: its height, its slope, and how fast it goes.
    private func floor(_ x: Double) -> (y: Double, slope: Double, speed: Double) {
        let wide = screen.width / Double(Self.pads - 1), at = min(Double(Self.pads) - 1.001, max(0, (x - screen.minX) / wide)), i = Int(at), u = at - Double(i)
        func high(_ i: Int) -> Double { let side = Double(i) / Double(Self.pads - 1) * 2 - 1; return skin[i] + 0.075 * stage.height * side * side }
        let a = high(i), b = high(i + 1)
        return (stage.maxY - a - (b - a) * u, -(b - a) / wide, -(beats[i] + (beats[i + 1] - beats[i]) * u))
    }

    private func step(_ rest: PosterRest) {
        let dt = Self.step, parts = 3, h = dt / Double(parts), left = gives - time, span = gives - takes
        time += dt
        for i in letters.indices { letters[i].was = (letters[i].at, letters[i].turn, letters[i].size) }
        // The next one in.
        if let next = waits.first, time >= next.at, let after = rest.after, let plan = Optional(PosterPlans.plan(SpillLayout.self, after, in: rest.room)), plan.pieces.indices.contains(next.piece) {
            waits.removeFirst()
            var chance = SpillChance(seed &* 7 &+ next.piece &* 31)
            let size = sizes().max() ?? unit, x = stage.midX + chance.next(-0.36, 0.36) * stage.width
            add(plan, next.piece, line: 1, at: PosterPoint(x, screen.minY - 0.5 * size), turn: chance.next(-0.5, 0.5), size: 0.8 * size)
            letters[letters.count - 1].speed = PosterPoint(chance.next(-60, 60) * scale, chance.next(200, 600) * scale); letters[letters.count - 1].spin = chance.next(-2, 2)
        }
        // One of the old ones out, the lowest.
        if let next = leaves.first, time >= next {
            leaves.removeFirst()
            if let i = letters.indices.filter({ letters[$0].line == 0 && !letters[$0].out }).max(by: { letters[$0].at.y < letters[$1].at.y }) { letters[i].out = true }
        }
        while time > takes + 1.4 + 1.9 * Double(swollen) {
            var chance = SpillChance(seed &* 101 &+ swollen &* 7 &+ 3)
            let there = letters.indices.filter { i in !letters[i].out && letters[i].at.y > stage.minY && !giants.contains { $0.letter == i } }, from = takes + 1.4 + 1.9 * Double(swollen), much = chance.next(0.7, 1.6)
            if !there.isEmpty, time - from < 7 { giants.append((there[min(there.count - 1, Int(chance.next(0, Double(there.count))))], from, much)) }
            swollen += 1; giants.removeAll { time - $0.from > 7.2 }
        }
        // What the music does to the skin; less and less of it as the singing comes near.
        let much = Easing.smoothstep((time - takes) / 0.8) * (thrown ? 0 : left.isFinite ? Easing.smoothstep((left - 0.7) / 1.6) : 1)
        for i in skin.indices {
            let side = abs(Double(i) / Double(Self.pads - 1) * 2 - 1), to = 0.13 * stage.height * much * rest.voice(min(1, side * 1.1)), off = to - skin[i]
            beats[i] = off > 0 ? min(1000 * scale, off / 0.030) : max(-520 * scale, off / 0.12)
            skin[i] += beats[i] * dt
        }
        // Tossed twice, all of it, and out.
        let tosses: [(left: Double, high: Double)] = span > 5 ? [(2.36, 0.17), (1.60, 0.33)] : []
        if tossed < tosses.count, left <= tosses[tossed].left {
            if left > tosses[tossed].left - 0.4 { toss((2 * gravity * tosses[tossed].high * stage.height).squareRoot()) }
            tossed += 1
        }
        if !thrown, left <= min(0.52, 0.45 * span) { throwOut(within: max(0.12, left - 0.02)) }

        let sizes = thrown ? letters.map(\.size) : sizes(), soon = 1 - exp(-dt / 0.30)
        for i in letters.indices {
            if !letters[i].out { letters[i].size += (sizes[i] - letters[i].size) * soon } else if letters[i].at.y - letters[i].size > screen.maxY { letters[i].gone = true }
            letters[i].quiet *= 1 - dt / 0.5
        }
        if thrown {
            for i in letters.indices { letters[i].speed.y += gravity * dt; letters[i].at += letters[i].speed * dt; letters[i].turn += letters[i].spin * dt }
            return
        }
        meet(dt)
        solve(h, parts)
        for i in letters.indices {
            letters[i].at += letters[i].moved; letters[i].turn += letters[i].turned
            letters[i].speed *= letters[i].touching ? 0.995 : 1; letters[i].spin *= letters[i].touching ? 0.975 : 0.998
            // At rest it is at rest.
            if letters[i].touching, simd_length(letters[i].speed) + abs(letters[i].spin) * letters[i].size * 0.4 < 0.05 * unit { letters[i].speed *= 0.80; letters[i].spin *= 0.80 }
        }
    }

    private func toss(_ speed: Double) {
        for i in letters.indices where letters[i].touching {
            var chance = SpillChance(seed &* 3 &+ i &* 17 &+ tossed)
            letters[i].speed.y = min(letters[i].speed.y, 0) * 0.2 - speed * chance.next(0.90, 1.10); letters[i].spin += chance.next(-1.2, 1.2)
        }
    }
    /// Up, all as one, so that they are above the picture and all but at their highest when the time is over.
    private func throwOut(within time: Double) {
        thrown = true
        let far = letters.reduce(0) { $1.out ? $0 : max($0, $1.at.y + $1.solid.radius * $1.size - screen.minY + 4) }
        for i in letters.indices where !letters[i].out {
            var chance = SpillChance(seed &* 5 &+ i &* 23)
            letters[i].speed = PosterPoint((letters[i].at.x - stage.midX) * 0.10, -(far / time + gravity * time / 2)); letters[i].spin = chance.next(-0.9, 0.9)
        }
    }

    // MARK: Bodies

    /// Puts every letter's corners where they are, and finds what touches what.
    private func meet(_ dt: Double) {
        let hair = 0.010 * unit, old = contacts
        var found: [Contact] = []
        found.reserveCapacity(old.count + 64)
        letters.withUnsafeMutableBufferPointer { letters in corners.withUnsafeBufferPointer { corners in world.withUnsafeMutableBufferPointer { world in fields.withUnsafeBufferPointer { fields in
            for i in letters.indices where !letters[i].gone {
                let body = letters[i], c = cos(body.turn), s = sin(body.turn), mass = max(0.02, body.solid.mass) * body.size * body.size / (unit * unit)
                var low = PosterPoint(repeating: .infinity), high = -low
                for k in 0..<body.solid.corners.count {
                    let q = corners[body.corners + k] * body.size, p = PosterPoint(body.at.x + q.x * c - q.y * s, body.at.y + q.x * s + q.y * c)
                    world[body.world + k] = p; low = simd_min(low, p); high = simd_max(high, p)
                }
                letters[i].cosine = c; letters[i].sine = s; letters[i].low = low; letters[i].high = high
                letters[i].light = 1 / mass; letters[i].easy = 1 / (mass * max(1e-4, body.solid.inertia / max(0.02, body.solid.mass)) * body.size * body.size)
                letters[i].moved = .zero; letters[i].turned = 0; letters[i].touching = false
            }
            /// The corners of `a` that are near `b`. `turned`: they push `b`.
            func touch(_ a: Int, _ b: Int, _ near: Double, key: Int, turned: Bool) {
                let on = letters[b], off = letters[a], low = on.low - near, high = on.high + near, per = 1 / (SpillSolid.cell * on.size), wide = on.solid.across, down = on.solid.down, c = on.cosine, s = on.sine
                for i in 0..<off.solid.corners.count {
                    let p = world[off.world + i]
                    guard p.x > low.x, p.y > low.y, p.x < high.x, p.y < high.y else { continue }
                    let d = p - on.at, q = PosterPoint(d.x * c + d.y * s, d.y * c - d.x * s) * per - on.solid.low / SpillSolid.cell
                    guard q.x > 0, q.y > 0 else { continue }
                    let x = Int(q.x), y = Int(q.y)
                    guard x < wide - 1, y < down - 1 else { continue }
                    let k = on.field + y * wide + x, u = q.x - Double(x), v = q.y - Double(y)
                    let v00 = Double(fields[k]), v10 = Double(fields[k + 1]), v01 = Double(fields[k + wide]), v11 = Double(fields[k + wide + 1])
                    let top = v00 + (v10 - v00) * u, foot = v01 + (v11 - v01) * u, far = (top + (foot - top) * v) * on.size
                    guard far < near else { continue }
                    let out = PosterPoint((v10 - v00) * (1 - v) + (v11 - v01) * v, foot - top), long = simd_length(out)
                    guard long > 1e-9 else { continue }
                    var n = PosterPoint(out.x * c - out.y * s, out.x * s + out.y * c) / long
                    // (Sunk in this far the nearest edge may be the wrong one: out is away from the other's middle.)
                    if far < -0.03 * unit { let away = off.at - on.at; n = away / max(1e-6, simd_length(away)) }
                    found.append(turned ? Contact(a: b, b: a, key: key | i, n: -n, ra: d, rb: p - off.at, apart: far) : Contact(a: a, b: b, key: key | i, n: n, ra: p - off.at, rb: d, apart: far))
                }
            }
            for a in letters.indices where !letters[a].gone {
                let body = letters[a], quick = simd_length(body.speed) + abs(body.spin) * body.solid.radius * body.size
                if body.out { continue }
                for b in letters.indices where b > a && !letters[b].gone && !letters[b].out {
                    let other = letters[b], gap = hair + simd_length(body.speed - other.speed) * dt + (abs(body.spin) * body.solid.radius * body.size + abs(other.spin) * other.solid.radius * other.size) * dt
                    guard other.high.x > body.low.x - gap, other.low.x < body.high.x + gap, other.high.y > body.low.y - gap, other.low.y < body.high.y + gap else { continue }
                    touch(a, b, gap, key: a << 40 | b << 16, turned: false)
                    touch(b, a, gap, key: a << 40 | b << 16 | 1 << 15, turned: true)
                }
                let near = hair + (quick + 1000 * scale) * dt
                for i in 0..<body.solid.corners.count {
                    let p = world[body.world + i], under = floor(p.x), n = simd_normalize(PosterPoint(under.slope, -1)), apart = (under.y - p.y) * -n.y
                    if apart < near { found.append(Contact(a: a, key: a << 40 | 0xFFFF << 16 | i, n: n, ra: p - body.at, ground: PosterPoint(0, under.speed), apart: apart)) }
                }
                for (side, wall) in [(1.0, walls.lowerBound), (-1, walls.upperBound)] where (side > 0 ? body.low.x - wall : wall - body.high.x) < near {
                    for i in 0..<body.solid.corners.count {
                        let p = world[body.world + i], apart = (p.x - wall) * side
                        if apart < near { found.append(Contact(a: a, key: a << 40 | 0xFFFF << 16 | (side > 0 ? 1 : 2) << 12 | i, n: PosterPoint(side, 0), ra: p - body.at, apart: apart)) }
                    }
                }
            }
        } } } }
        contacts = found
        // What held a step ago holds now: both lists are in one order.
        var at = 0
        for i in contacts.indices {
            while at < old.count, old[at].key < contacts[i].key { at += 1 }
            guard at < old.count, old[at].key == contacts[i].key else { continue }
            contacts[i].push = old[at].push; contacts[i].drag = old[at].drag
            // In the tip of a letter the nearest edge is soon the far one: it goes out the way it came in.
            if contacts[i].b >= 0, contacts[i].apart < 0.002 * unit, old[at].apart > -0.08 * unit, simd_dot(contacts[i].n, old[at].n) < 0.85 { contacts[i].n = old[at].n; contacts[i].apart = old[at].apart }
        }
    }

    /// Small steps, a push out of what is sunk that adds no speed: as `SpillFall`.
    private func solve(_ h: Double, _ parts: Int) {
        let stiff = 2 * Double.pi * 50, damp = 10.0, a1 = 2 * damp + h * stiff, a2 = h * stiff * a1, a3 = 1 / (1 + a2), bias = stiff / a1, softMass = a2 * a3, softPush = a3
        let slack = 0.0015 * unit, rub = 0.45, quickest = 2.5 * unit, gravity = gravity
        letters.withUnsafeMutableBufferPointer { letters in contacts.withUnsafeMutableBufferPointer { contacts in
            guard let bodies = letters.baseAddress else { return }
            let count = letters.count
            @inline(__always) func meeting(_ c: Contact) -> PosterPoint { bodies[c.a].passing(c.ra) - (c.b >= 0 ? bodies[c.b].passing(c.rb) : c.ground) }
            @inline(__always) func give(_ c: Contact, _ p: PosterPoint) { bodies[c.a].take(p, c.ra); if c.b >= 0 { bodies[c.b].take(-p, c.rb) } }
            for i in contacts.indices {
                let c = contacts[i], n = c.n, t = PosterPoint(-n.y, n.x), an = c.ra.x * n.y - c.ra.y * n.x, at = c.ra.x * t.y - c.ra.y * t.x
                var push = bodies[c.a].light + bodies[c.a].easy * an * an, drag = bodies[c.a].light + bodies[c.a].easy * at * at
                if c.b >= 0 { let bn = c.rb.x * n.y - c.rb.y * n.x, bt = c.rb.x * t.y - c.rb.y * t.x; push += bodies[c.b].light + bodies[c.b].easy * bn * bn; drag += bodies[c.b].light + bodies[c.b].easy * bt * bt }
                contacts[i].pushMass = 1 / push; contacts[i].dragMass = 1 / drag
            }
            var gone = 0.0
            func pass(soft: Bool) {
                for i in contacts.indices {
                    let c = contacts[i], n = c.n, t = PosterPoint(-n.y, n.x), shift = bodies[c.a].shifted(c.ra) - (c.b >= 0 ? bodies[c.b].shifted(c.rb) : c.ground * gone), apart = c.apart + simd_dot(shift, n)
                    var push = 0.0, mass = 1.0, less = 0.0
                    if apart > 0 { push = apart / h } else if soft { push = max(bias * min(0, apart + slack), -quickest); mass = softMass; less = softPush }
                    let more = max(0, c.push - c.pushMass * mass * (simd_dot(meeting(c), n) + push) - less * c.push)
                    guard more > 0 || c.push > 0 else { continue }
                    give(c, n * (more - c.push)); contacts[i].push = more
                    bodies[c.a].touching = true; if c.b >= 0 { bodies[c.b].touching = true }
                    let hold = rub * more, drag = min(hold, max(-hold, c.drag - c.dragMass * simd_dot(meeting(c), t)))
                    give(c, t * (drag - c.drag)); contacts[i].drag = drag
                }
            }
            for _ in 0..<parts {
                for a in 0..<count where !bodies[a].gone { bodies[a].speed.y += gravity * h }
                for i in contacts.indices where contacts[i].push > 0 { let c = contacts[i]; give(c, c.n * c.push + PosterPoint(-c.n.y, c.n.x) * c.drag) }
                pass(soft: true)
                for a in 0..<count { bodies[a].moved += bodies[a].speed * h; bodies[a].turned += bodies[a].spin * h }
                gone += h
                pass(soft: false)
            }
            for i in contacts.indices { let c = contacts[i]; contacts[i].apart += simd_dot(bodies[c.a].shifted(c.ra) - (c.b >= 0 ? bodies[c.b].shifted(c.rb) : c.ground * gone), c.n) }
        } }
    }

    // MARK: Seen

    /// Where the letters are at `t`, between the last two steps.
    func poses(at t: Double) -> [(letter: Letter, at: PosterPoint, turn: Double, size: Double)] {
        let f = min(1, max(0, 1 - (time - t) / Self.step))
        return letters.filter { !$0.gone }.map { ($0, $0.was.at + ($0.at - $0.was.at) * f, $0.was.turn + ($0.turn - $0.was.turn) * f, $0.was.size + ($0.size - $0.was.size) * f) }
    }

    func draw(_ before: SpillLayout.Plan?, _ after: SpillLayout.Plan?, _ rest: PosterRest, with pen: inout PosterPen) {
        let lines = [before, after], top = -0.55 * rest.room.reach.height, clear = 0.05 * stage.height
        let pens = lines.enumerated().map { i, plan in plan.map { PosterPen(context: pen.context, ink: pen.ink, line: $0.line, time: i == 0 ? rest.time : .infinity, scale: pen.scale) } }
        // The letters of a word are one path.
        var paths: [(line: Int, word: Int, quiet: Double, high: Double, path: Path)] = []
        for (letter, at, turn, size) in poses(at: rest.time) {
            guard let plan = lines[letter.line], at.y + size > screen.minY, at.y - size < screen.maxY else { continue }
            let c = cos(turn) * size, s = sin(turn) * size, reads = plan.pieces[letter.piece].reads, quiet = max(letter.quiet, reads ? SpillLayout.second * 0.6 : 0), high = at.y - letter.solid.radius * size
            let i = paths.lastIndex { $0.line == letter.line && $0.word == letter.word && abs($0.quiet - quiet) < 0.02 } ?? { paths.append((letter.line, letter.word, quiet, .infinity, Path())); return paths.count - 1 }()
            paths[i].path.addPath(letter.path, transform: CGAffineTransform(a: c, b: s, c: -s, d: c, tx: at.x, ty: at.y)); paths[i].high = min(paths[i].high, high)
            SpillLayout.picture(plan.pieces[letter.piece], .init(at: at, turn: turn, size: size), 1, &pen)
        }
        for own in paths {
            guard let plan = lines[own.line], let theirs = pens[own.line] else { continue }
            let word = plan.words[own.word], sample = theirs.coat(word.word, waiting: 1).sample, colour = SpillLayout.tone(sample.sweeps ? sample.sung : sample.rest, own.quiet, word, pen)
            // Out of nothing at the menu bar, as words come.
            guard own.high < clear else { pen.fill(own.path, .color(colour)); continue }
            pen.fill(own.path, .linearGradient(Gradient(stops: [0, 0.25, 0.5, 0.75, 1].map { .init(color: colour.opacity(Easing.smoothstep($0)), location: $0) }), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: clear)))
        }
    }
}

/// Even chances from a seed.
struct SpillChance {
    private var state: UInt64
    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next(_ low: Double, _ high: Double) -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; z ^= z >> 31
        return low + (high - low) * Double(z >> 11) / Double(1 << 53)
    }
}

// MARK: - The fall

/// A letter as a body: its outline cut down to its corners, and how far any
/// place near it is from its edge. In ems, from its centre of mass.
struct SpillSolid {
    var corners: [PosterPoint] = []
    /// Below 0 inside; what an O or an A closes in counts as inside.
    var field: [Float] = []
    var low = PosterPoint.zero, across = 0, down = 0
    /// Where its centre of mass is on the letter as set.
    var centre = PosterPoint.zero
    var mass = 1.0, inertia = 1.0, radius = 0.5
    /// Half its ink's width and height.
    var half = PosterPoint(0.25, 0.35)

    static let cell = 0.026, around = 0.24

    init(_ outline: [[PosterPoint]]) {
        func area(_ c: [PosterPoint]) -> Double { c.indices.reduce(0) { let a = c[$1], b = c[($1 + 1) % c.count]; return $0 + a.x * b.y - b.x * a.y } / 2 }
        let areas = outline.map(area), way = (areas.max { abs($0) < abs($1) } ?? 0) < 0 ? -1.0 : 1
        var rings = zip(outline, areas).filter { $1 * way > 0 }.map { ring, _ in Self.cornered(way < 0 ? ring.reversed() : ring) }.filter { $0.count > 2 }
        // A character of many strokes is as good as a block; its gaps would only catch corners.
        if rings.count > 2 || rings.reduce(0, { $0 + $1.count }) > 64 { rings = [Self.cornered(Self.hull(rings.flatMap { $0 }))] }
        guard !rings.isEmpty else { return }
        var whole = 0.0, first = PosterPoint.zero, second = 0.0
        for ring in rings { for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count], cross = a.x * b.y - b.x * a.y
            whole += cross / 2; first += (a + b) * (cross / 6); second += cross * (simd_dot(a, a) + simd_dot(a, b) + simd_dot(b, b)) / 12
        } }
        centre = first / whole; mass = whole; inertia = max(1e-4, second - whole * simd_dot(centre, centre))
        rings = rings.map { $0.map { $0 - centre } }
        // A long side has points on it as well: two bars laid across each other have no corner inside the other.
        corners = rings.flatMap { ring in ring.indices.flatMap { i -> [PosterPoint] in
            let from = ring[i], along = ring[(i + 1) % ring.count] - from, parts = max(1, Int((simd_length(along) / 0.17).rounded(.up)))
            return (0..<parts).map { from + along * (Double($0) / Double(parts)) }
        } }
        var a = PosterPoint(repeating: .infinity), b = -a
        radius = 0
        for p in corners { a = simd_min(a, p); b = simd_max(b, p); radius = max(radius, simd_length(p)) }
        half = (b - a) / 2
        low = a - Self.around
        across = Int((b.x - low.x + Self.around) / Self.cell) + 2; down = Int((b.y - low.y + Self.around) / Self.cell) + 2
        field = [Float](repeating: 0, count: across * down)
        struct Side { var from: PosterPoint, along: PosterPoint, over: Double }
        let sides = rings.flatMap { ring in ring.indices.map { i -> Side in let d = ring[(i + 1) % ring.count] - ring[i]; return Side(from: ring[i], along: d, over: 1 / max(1e-12, simd_dot(d, d))) } }
        let across = across, down = down, low = low
        field.withUnsafeMutableBufferPointer { field in sides.withUnsafeBufferPointer { sides in
            for y in 0..<down { for x in 0..<across {
                let p = low + PosterPoint(Double(x), Double(y)) * Self.cell
                var near = Double.infinity, turns = 0
                for side in sides {
                    let q = p - side.from, along = side.along
                    let off = q - along * min(1, max(0, simd_dot(q, along) * side.over))
                    near = min(near, simd_dot(off, off))
                    let end = q.y - along.y
                    if q.y >= 0, end < 0 { if along.x * q.y - along.y * q.x < 0 { turns += 1 } } else if q.y < 0, end >= 0, along.x * q.y - along.y * q.x > 0 { turns -= 1 }
                }
                field[y * across + x] = Float(turns != 0 ? -near.squareRoot() : near.squareRoot())
            } }
        } }
    }

    /// The ring with every point left out that lies all but on the line
    /// between its neighbours.
    static func cornered(_ ring: [PosterPoint], within slack: Double = 0.004) -> [PosterPoint] {
        var points: [PosterPoint] = []
        for p in ring where points.last.map({ simd_length_squared($0 - p) > 1e-10 }) ?? true { points.append(p) }
        while points.count > 1, simd_length_squared(points[0] - points[points.count - 1]) < 1e-10 { points.removeLast() }
        guard points.count > 4 else { return points }
        let first = points.indices.max { simd_length_squared(points[$0] - points[0]) < simd_length_squared(points[$1] - points[0]) }!
        var keep = [Bool](repeating: false, count: points.count + 1), spans = [(0, first), (first, points.count)]
        keep[0] = true; keep[first] = true
        while let (a, b) = spans.popLast() {
            let from = points[a], to = points[b % points.count], d = to - from, long = max(1e-9, simd_length(d))
            var most = slack, at = -1
            for i in a + 1..<max(a + 1, b) { let off = points[i] - from, far = abs(d.x * off.y - d.y * off.x) / long; if far > most { most = far; at = i } }
            if at > 0 { keep[at] = true; spans.append((a, at)); spans.append((at, b)) }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    static func hull(_ points: [PosterPoint]) -> [PosterPoint] {
        let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func side(_ all: [PosterPoint]) -> [PosterPoint] {
            var out: [PosterPoint] = []
            for p in all {
                while out.count > 1 {
                    let a = out[out.count - 2], b = out[out.count - 1]
                    if (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) > 0 { break }
                    out.removeLast()
                }
                out.append(p)
            }
            return Array(out.dropLast())
        }
        return side(sorted) + side(sorted.reversed())
    }
}

/// Letters falling on one another until all lie still, worked out ahead: the
/// same for the same letters, to the last bit. Lengths are the letters' own
/// ems, y down; one step is a sixtieth of a second.
///
/// Rigid bodies with contacts solved a few times a step, softly (the way of
/// Box2D's third version: small steps, a push out of what is sunk that adds
/// no speed). A letter that has come to rest is part of the ground from then
/// on, so the heap never stirs and only what is falling costs anything.
struct SpillFall {
    struct Drop { var solid: Int, at: PosterPoint, velocity: PosterPoint, spin: Double, from: Int }
    struct Step: Equatable { var at: PosterPoint, turn: Double }
    /// Every letter's way, a step at a time from its first; it lies where the last has it.
    var ways: [[Step]] = []
    /// The step in which each first touches something, from its own first.
    var lands: [Int] = []

    static let step = 1.0 / 60

    private struct Contact {
        var a = 0, b = 0, key = 0
        var n = PosterPoint.zero, ra = PosterPoint.zero, rb = PosterPoint.zero
        var apart = 0.0, push = 0.0, drag = 0.0, most = 0.0, pushMass = 0.0, dragMass = 0.0, came = 0.0
    }

    /// A letter on its way, or lying (`light` and `easy` 0: nothing moves it).
    private struct Body {
        var at = PosterPoint.zero, speed = PosterPoint.zero, moved = PosterPoint.zero
        var turn = 0.0, spin = 0.0, turned = 0.0, cosine = 1.0, sine = 0.0
        /// One over its mass and its inertia.
        var light = 0.0, easy = 0.0
        var low = PosterPoint.zero, high = PosterPoint.zero
        var radius = 0.0, deep = 0.0, calm = 0, age = 0, swung = 0.0, swings = 0.0, touching = false, lies = false
        /// Its corners, on it and in the world, and its field.
        var corners = 0, count = 0, world = 0, field = 0, fieldLow = PosterPoint.zero, across = 0, down = 0

        @inline(__always) func passing(_ r: PosterPoint) -> PosterPoint { PosterPoint(speed.x - spin * r.y, speed.y + spin * r.x) }
        @inline(__always) func shifted(_ r: PosterPoint) -> PosterPoint { PosterPoint(moved.x - turned * r.y, moved.y + turned * r.x) }
        @inline(__always) mutating func take(_ p: PosterPoint, _ r: PosterPoint) { speed += p * light; spin += (r.x * p.y - r.y * p.x) * easy }
    }

    /// `drops` in the order they set out. `sides`: where the heap is to end; `walls`: where it must.
    init(_ drops: [Drop], _ solids: [SpillSolid], floor: Double, sides: ClosedRange<Double>, walls: ClosedRange<Double>, gravity: Double) {
        let count = drops.count, beats = 2, dt = Self.step / Double(beats), parts = 3, h = dt / Double(parts)
        ways = [[Step]](repeating: [], count: count); lands = [Int](repeating: -1, count: count)
        guard count > 0 else { return }
        // Everything in flat memory, by hand: this runs on the main thread.
        let ground = count, bodies = UnsafeMutablePointer<Body>.allocate(capacity: count + 1)
        bodies.initialize(repeating: Body(), count: count + 1)
        var cornersOf: [Int] = [], fieldOf: [Int] = [], cornerCount = 0, fieldCount = 0, worldCount = 0
        for solid in solids { cornersOf.append(cornerCount); fieldOf.append(fieldCount); cornerCount += solid.corners.count; fieldCount += solid.field.count }
        let corners = UnsafeMutablePointer<PosterPoint>.allocate(capacity: max(1, cornerCount)), field = UnsafeMutablePointer<Float>.allocate(capacity: max(1, fieldCount))
        for (i, solid) in solids.enumerated() {
            solid.corners.withUnsafeBufferPointer { if let from = $0.baseAddress { (corners + cornersOf[i]).initialize(from: from, count: $0.count) } }
            solid.field.withUnsafeBufferPointer { if let from = $0.baseAddress { (field + fieldOf[i]).initialize(from: from, count: $0.count) } }
        }
        for (i, drop) in drops.enumerated() {
            let solid = solids[drop.solid]
            bodies[i].at = drop.at; bodies[i].speed = drop.velocity; bodies[i].spin = drop.spin; bodies[i].radius = solid.radius
            bodies[i].corners = cornersOf[drop.solid]; bodies[i].count = solid.corners.count; bodies[i].world = worldCount; worldCount += solid.corners.count
            bodies[i].field = fieldOf[drop.solid]; bodies[i].fieldLow = solid.low; bodies[i].across = solid.across; bodies[i].down = solid.down
            ways[i].reserveCapacity(96)
        }
        let world = UnsafeMutablePointer<PosterPoint>.allocate(capacity: max(1, worldCount))
        world.initialize(repeating: .zero, count: max(1, worldCount))
        defer { bodies.deallocate(); corners.deallocate(); field.deallocate(); world.deallocate() }

        var contacts = [Contact](), before = [Contact](); contacts.reserveCapacity(512); before.reserveCapacity(512)
        var falling: [Int] = [], next = 0, now = drops[0].from * beats
        // Stiff enough to hold a heap, over-damped so that nothing springs.
        let stiff = 2 * Double.pi * 60, damp = 10.0, a1 = 2 * damp + h * stiff, a2 = h * stiff * a1, a3 = 1 / (1 + a2)
        let bias = stiff / a1, softMass = a2 * a3, softPush = a3
        let slack = 0.0015, rub = 0.55, per = 1 / SpillSolid.cell

        /// Puts a letter's corners where it is.
        func place(_ a: Int) {
            let body = bodies[a], from = corners + body.corners, to = world + body.world
            var low = PosterPoint(repeating: .infinity), high = -low
            for i in 0..<body.count {
                let q = from[i], p = PosterPoint(body.at.x + q.x * body.cosine - q.y * body.sine, body.at.y + q.x * body.sine + q.y * body.cosine)
                to[i] = p; low = simd_min(low, p); high = simd_max(high, p)
            }
            bodies[a].low = low; bodies[a].high = high
        }
        /// The corners of `a` that are nearer than `near` to `b`. `turned`: they push `a`'s partner, not `a`.
        @inline(__always) func meet(_ a: Int, _ b: Int, _ near: Double, key: Int, turned: Bool) {
            let on = bodies + b, off = bodies + a, low = on.pointee.low - near, high = on.pointee.high + near
            let points = world + off.pointee.world, values = field + on.pointee.field, wide = on.pointee.across, down = on.pointee.down
            let c = on.pointee.cosine, s = on.pointee.sine, middle = on.pointee.at, from = on.pointee.fieldLow
            for i in 0..<off.pointee.count {
                let p = points[i]
                guard p.x > low.x, p.y > low.y, p.x < high.x, p.y < high.y else { continue }
                let d = p - middle, q = (PosterPoint(d.x * c + d.y * s, d.y * c - d.x * s) - from) * per
                guard q.x > 0, q.y > 0 else { continue }
                let x = Int(q.x), y = Int(q.y)
                guard x < wide - 1, y < down - 1 else { continue }
                let k = y * wide + x, u = q.x - Double(x), v = q.y - Double(y)
                let v00 = Double(values[k]), v10 = Double(values[k + 1]), v01 = Double(values[k + wide]), v11 = Double(values[k + wide + 1])
                let top = v00 + (v10 - v00) * u, foot = v01 + (v11 - v01) * u, far = top + (foot - top) * v
                guard far < near else { continue }
                let out = PosterPoint((v10 - v00) * (1 - v) + (v11 - v01) * v, foot - top), long = simd_length(out)
                guard long > 1e-9 else { continue }
                var n = PosterPoint(out.x * c - out.y * s, out.x * s + out.y * c) / long
                // Sunk in this far the nearest edge may be the wrong one, against the floor: out is away from the other's middle.
                if far < -0.025 { let away = off.pointee.at - middle; n = away / max(1e-6, simd_length(away)) }
                contacts.append(turned ? Contact(a: b, b: a, key: key | i, n: -n, ra: d, rb: p - off.pointee.at, apart: far) : Contact(a: a, b: b, key: key | i, n: n, ra: p - off.pointee.at, rb: d, apart: far))
            }
        }

        /// Whether what a letter touches bears it: from below on both sides of
        /// its middle, or on one with something beside or upon it that holds it there.
        func stands(_ a: Int) -> Bool {
            var low = Double.infinity, high = -Double.infinity, left = false, right = false, loads = (low: Double.infinity, high: -Double.infinity)
            for c in contacts where c.most > 0 && (c.a == a || c.b == a) {
                let n = c.a == a ? c.n : -c.n, x = c.a == a ? c.ra.x : c.rb.x
                if n.y < -0.25 { low = min(low, x); high = max(high, x) } else if n.y > 0.25 { loads = (min(loads.low, x), max(loads.high, x)) }
                if n.x > 0.15 { left = true }; if n.x < -0.15 { right = true }
            }
            guard low <= high else { return left && right }
            return (low < 0.02 || left || loads.high > low) && (high > -0.02 || right || loads.low < high)
        }

        while next < count || !falling.isEmpty {
            if falling.isEmpty { now = max(now, drops[next].from * beats) }
            while next < count, drops[next].from * beats <= now {
                // Words that come fast: it starts clear of those still on their way just below it.
                for b in falling where drops[b].from < drops[next].from {
                    let reach = 0.92 * (bodies[next].radius + bodies[b].radius), aside = bodies[b].at.x - bodies[next].at.x
                    if abs(aside) < reach { bodies[next].at.y = min(bodies[next].at.y, max(bodies[next].at.y - 1.2, bodies[b].at.y - (reach * reach - aside * aside).squareRoot())) }
                }
                bodies[next].light = 1 / solids[drops[next].solid].mass; bodies[next].easy = 1 / solids[drops[next].solid].inertia
                falling.append(next); ways[next].append(Step(at: bodies[next].at, turn: 0)); next += 1
            }
            swap(&contacts, &before); contacts.removeAll(keepingCapacity: true)
            for a in falling { place(a); bodies[a].touching = false; bodies[a].deep = 0; bodies[a].moved = .zero; bodies[a].turned = 0 }
            // What is near what: the floor, the walls, then the letters in order.
            for a in falling {
                let body = bodies[a], quick = simd_length(body.speed) + abs(body.spin) * body.radius, near = 0.012 + quick * dt * 1.1, points = world + body.world
                if body.high.y > floor - near { for i in 0..<body.count where floor - points[i].y < near {
                    contacts.append(Contact(a: a, b: ground, key: a << 24 | i, n: PosterPoint(0, -1), ra: points[i] - body.at, apart: floor - points[i].y))
                } }
                if body.low.x < walls.lowerBound + near { for i in 0..<body.count where points[i].x - walls.lowerBound < near {
                    contacts.append(Contact(a: a, b: ground, key: a << 24 | 1 << 12 | i, n: PosterPoint(1, 0), ra: points[i] - body.at, apart: points[i].x - walls.lowerBound))
                } }
                if body.high.x > walls.upperBound - near { for i in 0..<body.count where walls.upperBound - points[i].x < near {
                    contacts.append(Contact(a: a, b: ground, key: a << 24 | 2 << 12 | i, n: PosterPoint(-1, 0), ra: points[i] - body.at, apart: walls.upperBound - points[i].x))
                } }
                let low = body.low - near, high = body.high + near
                for b in 0..<next where b != a {
                    let other = bodies + b
                    guard other.pointee.lies || b > a else { continue }
                    var gap = near
                    if other.pointee.lies { guard other.pointee.high.x > low.x, other.pointee.low.x < high.x, other.pointee.high.y > low.y, other.pointee.low.y < high.y else { continue } }
                    else {
                        gap = 0.012 + simd_length(body.speed - other.pointee.speed) * dt * 1.1 + (abs(body.spin) * body.radius + abs(other.pointee.spin) * other.pointee.radius) * dt
                        guard other.pointee.high.x > body.low.x - gap, other.pointee.low.x < body.high.x + gap, other.pointee.high.y > body.low.y - gap, other.pointee.low.y < body.high.y + gap else { continue }
                    }
                    meet(a, b, gap, key: a << 24 | (b + 3) << 12, turned: false)
                    meet(b, a, gap, key: a << 24 | (b + 3) << 12 | 1 << 11, turned: true)
                }
            }
            // What held a step ago holds now: both lists are in one order.
            var old = 0
            contacts.withUnsafeMutableBufferPointer { all in
                guard let contacts = all.baseAddress else { return }
                let these = 0..<all.count
                for i in these {
                    let c = contacts + i, a = bodies + c.pointee.a, b = bodies + c.pointee.b
                    while old < before.count, before[old].key < c.pointee.key { old += 1 }
                    if old < before.count, before[old].key == c.pointee.key {
                        c.pointee.push = before[old].push; c.pointee.drag = before[old].drag
                        // In the tip of a letter the nearest edge is soon the far one (all capitals are of one height:
                        // they meet corner on corner). As long as it is in there it counts how far it has come in.
                        if c.pointee.apart < 0.002, before[old].apart > -0.08, (c.pointee.apart - before[old].apart > 0.004 || simd_dot(c.pointee.n, before[old].n) < 0.85) { c.pointee.n = before[old].n; c.pointee.apart = before[old].apart }
                    }
                    let n = c.pointee.n, t = PosterPoint(-n.y, n.x), ra = c.pointee.ra, rb = c.pointee.rb
                    let an = ra.x * n.y - ra.y * n.x, bn = rb.x * n.y - rb.y * n.x, at = ra.x * t.y - ra.y * t.x, bt = rb.x * t.y - rb.y * t.x, both = a.pointee.light + b.pointee.light
                    c.pointee.pushMass = 1 / (both + a.pointee.easy * an * an + b.pointee.easy * bn * bn)
                    c.pointee.dragMass = 1 / (both + a.pointee.easy * at * at + b.pointee.easy * bt * bt)
                    c.pointee.came = simd_dot(a.pointee.passing(ra) - b.pointee.passing(rb), n)
                }
                func solve(soft: Bool) {
                    for i in these {
                        let c = contacts + i, n = c.pointee.n, t = PosterPoint(-n.y, n.x), ra = c.pointee.ra, rb = c.pointee.rb, a = bodies + c.pointee.a, b = bodies + c.pointee.b
                        let apart = c.pointee.apart + simd_dot(a.pointee.shifted(ra) - b.pointee.shifted(rb), n), was = c.pointee.push, had = c.pointee.drag
                        var push = 0.0, mass = 1.0, less = 0.0
                        if apart > 0 { push = apart / h } else if soft { push = max(bias * min(0, apart + slack), -2.5); mass = softMass; less = softPush }
                        let more = max(0, was - c.pointee.pushMass * mass * (simd_dot(a.pointee.passing(ra) - b.pointee.passing(rb), n) + push) - less * was)
                        if more > 0 || was > 0 {
                            c.pointee.push = more; c.pointee.most = max(c.pointee.most, more)
                            let p = n * (more - was)
                            a.pointee.take(p, ra); b.pointee.take(-p, rb)
                            let hold = rub * more, drag = min(hold, max(-hold, had - c.pointee.dragMass * simd_dot(a.pointee.passing(ra) - b.pointee.passing(rb), t))), q = t * (drag - had)
                            c.pointee.drag = drag
                            a.pointee.take(q, ra); b.pointee.take(-q, rb)
                        }
                    }
                }
                for _ in 0..<parts {
                    for a in falling { bodies[a].speed.y += gravity * h }
                    for i in these where contacts[i].push > 0 {
                        let c = contacts[i], p = c.n * c.push + PosterPoint(-c.n.y, c.n.x) * c.drag
                        bodies[c.a].take(p, c.ra); bodies[c.b].take(-p, c.rb)
                    }
                    solve(soft: true)
                    for a in falling { bodies[a].moved += bodies[a].speed * h; bodies[a].turned += bodies[a].spin * h }
                    solve(soft: false)
                }
                for i in these {
                    let c = contacts[i], a = bodies + c.a, b = bodies + c.b, apart = c.apart + simd_dot(a.pointee.shifted(c.ra) - b.pointee.shifted(c.rb), c.n)
                    contacts[i].apart = apart
                    guard c.most > 0 else { continue }
                    a.pointee.touching = true; b.pointee.touching = true
                    // A letter that comes down hard gives a little back.
                    if c.came < -1.2 {
                        let more = max(-c.push, -c.pushMass * (simd_dot(a.pointee.passing(c.ra) - b.pointee.passing(c.rb), c.n) + 0.16 * c.came))
                        contacts[i].push += more; a.pointee.take(c.n * more, c.ra); b.pointee.take(c.n * -more, c.rb)
                    }
                    a.pointee.deep = min(a.pointee.deep, apart); b.pointee.deep = min(b.pointee.deep, apart)
                }
            }
            var still = false
            for a in falling {
                let body = bodies + a
                body.pointee.at += body.pointee.moved; body.pointee.turn += body.pointee.turned
                body.pointee.cosine = cos(body.pointee.turn); body.pointee.sine = sin(body.pointee.turn)
                if now % beats == beats - 1 { ways[a].append(Step(at: body.pointee.at, turn: body.pointee.turn)) }
                if body.pointee.touching {
                    if lands[a] < 0 { lands[a] = max(1, ways[a].count - 1) }
                    body.pointee.age += 1
                    // What rocks loses more each time it swings back; what topples or rolls is let go on, and only slowed.
                    if body.pointee.spin * body.pointee.swung < 0 { body.pointee.swings += 1 }
                    if body.pointee.spin != 0 { body.pointee.swung = body.pointee.spin }
                    let rock = min(6, body.pointee.swings), brake = (0.5 + 1.5 * rock) * dt, spin = body.pointee.spin * (0.992 - 0.006 * rock)
                    body.pointee.spin = (abs(spin) < brake ? 0 : spin - (spin > 0 ? brake : -brake))
                    body.pointee.speed.x *= 0.99
                }
                // Nothing goes far beyond the heap's own ends.
                let x = body.pointee.at.x
                if x < sides.lowerBound && body.pointee.speed.x < 0 || x > sides.upperBound && body.pointee.speed.x > 0 { body.pointee.speed.x *= 0.82; if body.pointee.touching { body.pointee.spin *= 0.88 } }
                body.pointee.calm = body.pointee.touching && simd_length(body.pointee.speed) + abs(body.pointee.spin) * body.pointee.radius < 0.10 ? body.pointee.calm + 1 : 0
                if body.pointee.calm >= 7 * beats || body.pointee.age > 150 * beats { still = true }
            }
            // At rest: slow for a tenth of a second, not sunk in, and nothing that bears it still on its way.
            if still {
                var stops = falling.filter { bodies[$0].calm >= (bodies[$0].deep > -0.006 ? 7 : 16) * beats || bodies[$0].age > 150 * beats }
                // One that is still without falling, for a moment, is let fall.
                for a in stops where bodies[a].age < 200 * beats && !stands(a) { stops.removeAll { $0 == a }; bodies[a].calm = 0; bodies[a].swings = 0 }
                var waits = !stops.isEmpty
                while waits {
                    waits = false
                    for c in contacts where c.most > 0 && c.b != ground && !bodies[c.b].lies && abs(c.n.y) > 0.25 {
                        let above = c.n.y < 0 ? c.a : c.b, below = c.n.y < 0 ? c.b : c.a
                        if stops.contains(above), !stops.contains(below) { stops.removeAll { $0 == above }; waits = true }
                    }
                }
                for a in falling where bodies[a].age > 200 * beats && !stops.contains(a) { stops.append(a) }
                for a in stops { bodies[a].lies = true; bodies[a].light = 0; bodies[a].easy = 0; bodies[a].speed = .zero; bodies[a].spin = 0; bodies[a].moved = .zero; bodies[a].turned = 0; place(a) }
                if !stops.isEmpty { falling.removeAll { bodies[$0].lies } }
            }
            now += 1
        }
        for a in 0..<count { ways[a].append(Step(at: bodies[a].at, turn: bodies[a].turn)) }
    }
}
