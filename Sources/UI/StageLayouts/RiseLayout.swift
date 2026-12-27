import CoreText
import SwiftUI
import simd

/// Rise: a page of type lying flat, seen from the air. The word being sung
/// comes up out of it as solid blocks, their sides in shade, and goes down
/// again when the next one rises; the camera swings a little to each, so
/// that the depth is seen. Between two lines it flies on to the next page.
///
/// The blocks are drawn with flat fills, so what hides what is settled by
/// geometry. Walls stand upright on the page, and the eye is above all of
/// them: which of two walls is in front is therefore a question about the
/// page alone, asked from the point under the eye. Each letter's walls are
/// kept as a tree cut by their own lines, which gives them from the farthest
/// to the nearest for any place of the eye, those turned away left out.
/// Under them the word's whole outline is filled once in the colour of its
/// shade, so that no seam between two walls can let the wallpaper through.
/// A block is never see-through: a word is given its full ink while it still
/// lies flat, and only then stands up.
///
/// What goes with the words is said in height too. A word's reading is the
/// step in front of it: it comes up with its word, less high. The voices
/// behind the lead are under the page: set small into the row where they are
/// sung, two lines of them as tall as one of the lead's, and where the lead
/// comes up they go down, cut into the page letter by letter. Where nobody
/// sings the page is a town: every letter stands as high as its part of the
/// music, and the eye goes down among them (`Town`).
enum RiseLayout: PosterLayout {
    static let timing = LyricComposition.rise.posterTiming!
    static let restShare = 0.13
    nonisolated static let sets: PosterSets = .all

    /// How wide a full row is on the page; everything on it is in these units.
    static let measure = 1.62
    /// Where the light comes from, on the page: the upper left.
    nonisolated static let sun = simd_normalize(PosterPoint(-0.55, -0.83))
    /// How many shades the walls have between them.
    nonisolated static let shades = 28
    /// How strongly a word still to come is printed.
    nonisolated static let waiting = 0.46

    // MARK: The plan

    struct Plan {
        struct Word {
            var word: PosterLine.Word
            var type: PosterType
            /// Its baseline's start on the page, and an em there.
            var at: PosterPoint, size: Double
            var row: Int
            var block: Block
            /// The same for the tile it may wear.
            var tile: Block
            /// How high it stands while it is sung, at the end of a held
            /// note, and once it has been.
            var full = 0.0, held = 0.0, rest = 0.0
            /// How much of that it may have on its tile, which is larger.
            var tiled = 1.0
            /// (Of a reading.) The words it is for.
            var over: Range<Int> = 0..<0
            var middle: PosterPoint { PosterPoint(block.box.midX, block.box.midY) }
        }
        /// Voices behind the lead: their words, and as a line of their own, for the pen.
        struct Answer { var line: PosterLine, words: [Word] }
        var line: PosterLine
        var words: [Word]
        /// The readings: in the rows after the words' own rows (`rows`).
        var sounds: [Word] = []
        var answers: [Answer] = []
        /// The page letter by letter, for a break.
        var stones: [Stone] = []
        /// Where the eye goes for each word, and when it sets out.
        var eyes: [Eye]
        var leaves: [(at: Double, hz: Double)]
        var height: Double
        /// From where to where each row reaches down the page: the words', then the readings'.
        var rows: [ClosedRange<Double>]

        /// How far it reaches to either side of its middle.
        var across: Double {
            var all: [Word] = words + sounds
            for answer in answers { all += answer.words }
            return all.map { (word: Word) -> Double in max(abs(word.block.box.minX), abs(word.block.box.maxX)) }.max() ?? 1
        }

        /// The words, then the readings.
        func printed(_ i: Int) -> Word { i < words.count ? words[i] : sounds[i - words.count] }

        /// The eye over this page alone.
        func eye(on stage: PosterStage) -> Eye {
            var eye = eyes[0]
            for i in eyes.indices.dropFirst() {
                let there = stage.spring(from: leaves[i].at, leaves[i].hz)
                if there <= 0 { break }
                eye.at += (eyes[i].at - eyes[i - 1].at) * there
            }
            return eye
        }
    }

    /// Where a line may be: a page seen at a slant needs more of the
    /// screen's width than type that faces the reader, and a chorus nearly
    /// all of it.
    static func field(_ line: PosterLine, in room: PosterRoom) -> CGRect {
        let wide = room.wide, spare = line.loud ? wide.width * 0.025 : (wide.width - room.block.width) / 4
        return wide.insetBy(dx: spare, dy: 0)
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let face = PosterFace.named("Futura-CondensedExtraBold")
        let written = line.words.contains { LyricScript.keepsSyllables($0.text) }
        let types = line.words.map { capped(PosterType.set($0.text.uppercased(), face, tracking: written ? 0.03 : 0.02, curve: written ? 5 : 12)) }
        let rect = field(line, in: room)
        guard !line.words.isEmpty else { return Plan(line: line, words: [], eyes: [Eye(at: [0, 0, 0, 0.42, 2, rect.midX, rect.midY, 2 * room.block.width / measure])], leaves: [], height: 0, rows: []) }
        let sounds = HeavyLayout.readings(line).map { sound in (words: sound.words, type: PosterType.set(sound.text.uppercased(), face, tracking: 0.05, curve: 6)) }
        let insets = line.answers.map { Inset($0, face: PosterFace.named("Futura-Bold")) }
        let spots = set(types, sounds, insets, gap: written ? 0.20 : 0.34, in: rect.size, rightToLeft: line.rightToLeft)
        func printed(_ word: PosterLine.Word, _ type: PosterType, _ spot: Spot) -> Plan.Word {
            let tile = type.box.insetBy(dx: -0.07, dy: -0.07)
            let corners = [PosterPoint(tile.minX, tile.minY), PosterPoint(tile.maxX, tile.minY), PosterPoint(tile.maxX, tile.maxY), PosterPoint(tile.minX, tile.maxY)]
            return .init(word: word, type: type, at: spot.at, size: spot.size, row: spot.row,
                         block: Block(type.letters.map { letter in letter.outline.map { $0.map { spot.at + ($0 + PosterPoint(letter.x, 0)) * spot.size } } }),
                         tile: Block([[corners.map { spot.at + $0 * spot.size }]]))
        }
        var words = line.words.indices.map { printed(line.words[$0], types[$0], spots.words[$0]) }
        let said = sounds.indices.map { k -> Plan.Word in
            // Lit from its first word to its last.
            let part = sounds[k].words, first = line.words[part.lowerBound]
            var word = first
            word.end = max(first.end, line.words[part.upperBound - 1].end)
            var sound = printed(word, spread(sounds[k].type, spots.sounds[k].wide), spots.sounds[k].spot)
            sound.over = part
            return sound
        }
        let answers = insets.indices.map { a -> Plan.Answer in
            var own = line
            own.words = line.answers[a].words; own.answers = []; own.timed = true
            return .init(line: own, words: insets[a].words.indices.map { printed(own.words[$0], insets[a].words[$0].type, spots.insets[a][$0]) })
        }
        for i in words.indices {
            let tall = words[i].block.box.height, pace = line.pace(i)
            guard line.timed else { words[i].full = min(0.10, tall * 0.26); words[i].held = words[i].full; words[i].rest = words[i].full; continue }
            // Quick words rise less, a chorus more: it stays standing.
            words[i].full = min(0.34, tall * (line.loud ? 0.95 : 0.82)) * (1 - 0.22 * (pace - 1))
            words[i].held = words[i].full * (1 + 0.2 * min(1, max(0, (words[i].word.length - 0.7) / 0.6)))
            words[i].rest = min(words[i].full * 0.9, line.loud ? tall * 0.42 : min(0.035, tall * 0.13))
        }
        let across = max(0.4, words.map { abs($0.middle.x) }.max() ?? 1), down = max(0.001, spots.height / 2)
        let focal = 2.0 * room.block.width / measure
        func eyes() -> [Eye] {
            let lying = said.map(\.block.box) + answers.flatMap { $0.words.map(\.block.box) }
            guard line.timed else { return [Eye.over(words, lying, sung: nil, yaw: -0.05, tilt: 0.42, focal: focal, in: rect)] }
            return words.indices.map { i in
                let middle = words[i].middle, calm = pow(line.pace(i), -1.2)
                return Eye.over(words, lying, sung: i, yaw: (line.loud ? 0.17 : 0.11) * calm * middle.x / across,
                                tilt: (line.loud ? 0.52 : 0.44) + 0.06 * calm * middle.y / down, focal: focal, in: rect)
            }
        }
        // No word may stand so high that its top hides another's, or what
        // is said with another.
        let others = said.map { (over: $0.over, box: $0.block.box) } + answers.flatMap { $0.words.map { (over: 0..<0, box: $0.block.box) } }
        var over = eyes()
        for i in words.indices where line.timed {
            let limit = headroom(of: i, among: words, others, from: over[i], \.block)
            words[i].held = min(words[i].held, limit); words[i].full = min(words[i].full, words[i].held)
            words[i].rest = min(words[i].rest, words[i].full * 0.9)
        }
        over = eyes()
        for i in words.indices where line.timed { words[i].tiled = min(1, headroom(of: i, among: words, others, from: over[i], \.tile) / max(0.001, words[i].held)) }
        let leaves = line.words.indices.map { i in (at: line.words[i].start - 0.16, hz: 2.2 * pow(line.pace(i), 0.3)) }
        let all = words + said, rows = (0...(all.map(\.row).max() ?? 0)).map { r in let boxes = all.filter { $0.row == r }.map(\.block.box); return Double(boxes.map(\.minY).min() ?? 0)...Double(boxes.map(\.maxY).max() ?? 0) }
        return Plan(line: line, words: words, sounds: said, answers: answers, stones: stones(words, said), eyes: over, leaves: leaves, height: spots.height, rows: rows)
    }

    /// Voices behind the lead as they are set into a row, in ems of the row's
    /// type: small and wide, in one line or more that are a little taller
    /// than a capital of the lead together.
    private struct Inset {
        var after: Int
        /// Each word's type, its size and where its baseline starts, from
        /// the inset's left and the row's baseline.
        var words: [(type: PosterType, at: PosterPoint, size: Double)] = []
        var width = 0.0
        /// How tall it is, in capitals of the lead.
        var tall = 1.0

        @MainActor init(_ answer: PosterLine.Answer, face: CTFont) {
            after = answer.after
            let types = answer.words.map { PosterType.set($0.text.uppercased(), face, tracking: 0.03, curve: 7) }
            let boxes = types.map(\.box), gap = 0.36, whole = boxes.reduce(0) { $0 + $1.width + gap }
            let count = types.count == 1 ? 1 : min(types.count, whole > 17 ? 3 : 2)
            let rows = PosterRows.share(boxes.map { $0.width + gap }, count), share = [0.56, 0.53, 0.42][count - 1], lead = 0.14
            if count > 1 { tall = share * Double(count) + lead * Double(count - 1) }
            for (r, row) in rows.enumerated() {
                var x = 0.0
                for i in row {
                    // (A capital of the lead is about 0.72 of its em.)
                    let size = 0.72 * share / max(0.3, types[i].cap)
                    words.append((types[i], PosterPoint(x - boxes[i].minX * size, -0.72 * ((1 + tall) / 2 - share - Double(r) * (share + lead))), size))
                    x += (boxes[i].width + gap) * size
                    width = max(width, x - gap * size)
                }
            }
        }
    }
    /// Where something is on the page: its baseline's start, an em there, and its row.
    private struct Spot { var at: PosterPoint, size: Double, row: Int }

    /// A reading set as wide as what it is under, as far as a little space
    /// between its letters goes.
    private static func spread(_ type: PosterType, _ wide: Double) -> PosterType {
        guard type.letters.count > 1 else { return type }
        var type = type
        let more = min(0.16, max(0, (wide - type.box.width) / Double(type.letters.count - 1)))
        for i in type.letters.indices { type.letters[i].x += more * Double(i) }
        type.box = PosterType.inked(type.letters)
        return type
    }

    /// An emoji has no outline to stand on: it is printed on a square key.
    private static func capped(_ type: PosterType) -> PosterType {
        var type = type
        for i in type.letters.indices {
            guard let box = type.letters[i].picture?.insetBy(dx: -0.06, dy: -0.06) else { continue }
            let r = box.width * 0.2, inner = box.insetBy(dx: r, dy: r)
            type.letters[i].outline = [[(inner.maxX, inner.minY, -Double.pi / 2), (inner.maxX, inner.maxY, 0), (inner.minX, inner.maxY, Double.pi / 2), (inner.minX, inner.minY, Double.pi)].flatMap { x, y, turn in
                (0...5).map { let a = turn + Double($0) / 5 * .pi / 2; return PosterPoint(x + r * cos(a), y + r * sin(a)) }
            }]
        }
        type.box = PosterType.inked(type.letters)
        return type
    }

    /// Every row as wide as the page, as many rows as give the largest type.
    /// A reading lies under its word, which is given as much of the row as
    /// that needs; voices behind the lead go into the row after theirs.
    private static func set(_ types: [PosterType], _ sounds: [(words: Range<Int>, type: PosterType)], _ insets: [Inset], gap: Double, in size: CGSize, rightToLeft: Bool)
        -> (words: [Spot], sounds: [(spot: Spot, wide: Double)], insets: [[Spot]], height: Double) {
        let boxes = types.map(\.box), tallest = measure * size.height / size.width / 0.94, small = 0.42, close = 0.7 * gap
        // What each word takes of its row, and with what is set before and after it.
        var slots = boxes.map { Double($0.width) }
        for sound in sounds {
            let need = sound.type.box.width * small, has = sound.words.reduce(0) { $0 + slots[$1] } + gap * Double(sound.words.count - 1)
            if need > has { for i in sound.words { slots[i] += (need - has) / Double(sound.words.count) } }
        }
        let before = types.indices.map { i in i == 0 ? insets.indices.filter { insets[$0].after < 0 } : [] }, after = types.indices.map { i in insets.indices.filter { insets[$0].after == i } }
        func beside(_ list: [Int]) -> Double { list.reduce(0) { $0 + insets[$1].width + close } }
        let widths = types.indices.map { slots[$0] + beside(before[$0]) + beside(after[$0]) }
        var best: (score: Double, rows: [Range<Int>], sizes: [Double], lead: Double, height: Double)?
        func aside(_ row: Range<Int>) -> Double { insets.filter { row.contains(max(0, $0.after)) }.map { 0.36 * ($0.tall - 1) }.max() ?? 0 }
        func top(_ row: Range<Int>) -> Double { max(0.3, row.map { -boxes[$0].minY }.max() ?? 0.7, aside(row) + (aside(row) > 0 ? 0.72 : 0)) }
        func foot(_ row: Range<Int>) -> Double { max(aside(row), row.map { boxes[$0].maxY }.max() ?? 0) }
        func step(_ row: Range<Int>) -> Double { sounds.filter { row.overlaps($0.words) }.map { ($0.type.cap + 0.17) * small + 0.10 }.max() ?? 0 }
        for count in 1...max(1, min(8, types.count)) {
            let rows = PosterRows.share(widths.map { $0 + gap }, count)
            func high(_ row: Range<Int>) -> Double { top(row) + foot(row) + step(row) }
            var sizes = rows.map { row in min(0.52 * tallest / (top(row) + foot(row)), measure / (row.reduce(0) { $0 + widths[$1] } + gap * Double(row.count - 1))) }
            let ink = zip(rows, sizes).reduce(0) { $0 + high($1.0) * $1.1 }
            var lead = min(0.22, 0.56 * ink / Double(rows.count)), height = ink + lead * Double(rows.count - 1)
            let shrink = min(1, tallest / height)
            sizes = sizes.map { $0 * shrink }; lead *= shrink; height *= shrink
            let score = 0.5 * (sizes.min() ?? 0) + 0.5 * sizes.reduce(0, +) / Double(sizes.count)
            if best == nil || score > best!.score * 1.02 { best = (score, rows, sizes, lead, height) }
        }
        guard let best else { return ([], [], [], 0) }
        var words = [Spot](repeating: Spot(at: .zero, size: 1, row: 0), count: types.count), lefts = [Double](repeating: 0, count: types.count), y = -best.height / 2
        var said = sounds.map { _ in (spot: Spot(at: .zero, size: 1, row: 0), wide: 0.0) }, set = insets.map { $0.words.map { _ in Spot(at: .zero, size: 1, row: 0) } }
        for (r, row) in best.rows.enumerated() {
            let size = best.sizes[r]
            y += top(row) * size
            var x = -(row.reduce(0) { $0 + widths[$1] } + gap * Double(row.count - 1)) * size / 2
            func lay(_ k: Int) {
                for w in insets[k].words.indices { let word = insets[k].words[w]; set[k][w] = Spot(at: PosterPoint(x, y) + word.at * size, size: word.size * size, row: r) }
                x += insets[k].width * size
            }
            for i in rightToLeft ? row.reversed() : Array(row) {
                for k in rightToLeft ? after[i].reversed() : before[i] { lay(k); x += close * size }
                lefts[i] = x
                words[i] = Spot(at: PosterPoint(x + ((slots[i] - boxes[i].width) / 2 - boxes[i].minX) * size, y), size: size, row: r)
                x += slots[i] * size
                for k in rightToLeft ? before[i].reversed() : after[i] { x += close * size; lay(k) }
                x += gap * size
            }
            for k in sounds.indices where row.contains(sounds[k].words.lowerBound) {
                let part = sounds[k].words.clamped(to: row), left = part.map { lefts[$0] }.min() ?? 0, right = part.map { lefts[$0] + slots[$0] * size }.max() ?? 0
                let type = sounds[k].type, own = min(size * small, (right - left) / type.box.width), wide = (right - left) / own, set = spread(type, wide)
                said[k] = (Spot(at: PosterPoint((left + right - set.box.width * own) / 2 - set.box.minX * own, y + (foot(row) + 0.10 + (type.cap + 0.17) * small) * size), size: own, row: best.rows.count + r), wide)
            }
            y += (foot(row) + step(row)) * size + best.lead
        }
        return (words, said, set, best.height)
    }

    /// How high a word may stand, seen from `eye`, before its top hides part
    /// of another's. Seen from above, a top at height h lies on the page
    /// where its foot does, drawn out from the point under the eye by
    /// H / (H - h).
    private static func headroom(of i: Int, among words: [Plan.Word], _ others: [(over: Range<Int>, box: CGRect)], from eye: Eye, _ part: KeyPath<Plan.Word, Block>) -> Double {
        let lens = Lens(eye), foot = lens.foot, own = words[i][keyPath: part].box, margin = part == \.tile ? 0.004 : 0.03
        var most = lens.height / (lens.height - words[i].held)
        var rest: [(box: CGRect, high: Double)] = []
        for k in words.indices where k != i { rest.append((box: words[k][keyPath: part].box, high: k < i ? words[k].rest : 0)) }
        for other in others where !other.over.contains(i) { rest.append((box: other.box, high: 0)) }
        for (box, high) in rest {
            let still = lens.height / (lens.height - high)
            func scaled(_ v: Double, _ from: Double, _ by: Double) -> Double { from + (v - from) * by }
            // The drawing out that brings each pair of facing sides together;
            // the last of the four to be passed is the one that matters.
            var meets = 0.0
            for (mine, theirs, at, way) in [(own.minX, box.maxX, foot.x, -1.0), (own.maxX, box.minX, foot.x, 1), (own.minY, box.maxY, foot.y, -1), (own.maxY, box.minY, foot.y, 1)] {
                let wall = scaled(theirs, at, still) - way * margin, apart = (wall - mine) * way
                guard apart > 0 else { continue }
                // Drawn away from it, or not at all: they never meet.
                meets = max(meets, (mine - at) * way <= 0 ? .infinity : (wall - at) / (mine - at))
            }
            if meets > 0 { most = min(most, meets) }
        }
        return max(0.012, lens.height * (1 - 1 / max(1, most)))
    }

    // MARK: A solid

    /// A word's outline on the page and the walls that stand under it.
    struct Block {
        struct Wall {
            var a: Int32, b: Int32, shade: Int32, along: Bool
            /// The sides of the outline that go on from its two ends (-1:
            /// it goes on itself, cut here).
            var last: Int32, next: Int32
        }
        /// One line of the page with the walls that lie on it, and what is
        /// before and behind it.
        struct Cut { var normal: PosterPoint, reach: Double, walls: Range<Int32>, front: Int32, back: Int32 }
        /// The contours' points, then those where a wall was cut in two.
        var points: [PosterPoint] = []
        var contours: [Range<Int>] = []
        var walls: [Wall] = [], cuts: [Cut] = []
        /// Every side of the outline: which way it faces, and its line.
        var sides: [(normal: PosterPoint, reach: Double)] = []
        /// Each letter's tree, and the line between it and the next letter.
        var roots: [Int32] = [], partings: [(normal: PosterPoint, reach: Double)] = []
        /// Runs of the outline that face away from the light: the shadow is
        /// drawn out from these.
        var lee: [[Int32]] = []
        var box = CGRect.zero

        /// `letters`: closed outlines on the page.
        init(_ letters: [[[PosterPoint]]]) {
            var spans: [Range<Int>] = []
            for letter in letters {
                // Faces wind their letters either way; here the outside is
                // always on the same hand.
                func area(_ c: [PosterPoint]) -> Double { c.indices.reduce(0) { let a = c[$1], b = c[($1 + 1) % c.count]; return $0 + a.x * b.y - b.x * a.y } }
                let turned = (letter.map(area).max { abs($0) < abs($1) } ?? 0) < 0, from = points.count
                var edges: [Edge] = []
                for contour in letter {
                    var ring: [PosterPoint] = []
                    for p in turned ? contour.reversed() : contour where ring.last.map({ simd_length_squared($0 - p) > 1e-12 }) ?? true { ring.append(p) }
                    while ring.count > 1, simd_length_squared(ring[0] - ring[ring.count - 1]) < 1e-12 { ring.removeLast() }
                    guard ring.count > 2 else { continue }
                    let first = points.count, side = Int32(sides.count), count = Int32(ring.count)
                    points += ring; contours.append(first..<points.count)
                    for i in ring.indices {
                        let a = first + i, b = first + (i + 1) % ring.count, way = simd_normalize(points[b] - points[a]), normal = PosterPoint(way.y, -way.x)
                        sides.append((normal, simd_dot(points[a], normal)))
                        edges.append(Edge(a: Int32(a), b: Int32(b), normal: normal, shade: RiseLayout.shade(normal), last: side + (Int32(i) + count - 1) % count, next: side + (Int32(i) + 1) % count))
                    }
                    addLee(first..<points.count)
                }
                guard points.count > from else { continue }
                spans.append(from..<points.count)
                roots.append(grow(edges))
            }
            for (left, right) in zip(spans, spans.dropFirst()) { partings.append(Self.parting(points[left], points[right])) }
            var low = PosterPoint(repeating: .infinity), high = -low
            for p in points { low = simd_min(low, p); high = simd_max(high, p) }
            if low.x <= high.x { box = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y) }
        }

        private struct Edge { var a: Int32, b: Int32, normal: PosterPoint, shade: Int32, last: Int32, next: Int32 }

        /// The walls as a tree: a wall's own line parts the rest into those
        /// before it and those behind it.
        private mutating func grow(_ edges: [Edge]) -> Int32 {
            guard !edges.isEmpty else { return -1 }
            let tiny = 1e-7
            func side(_ p: Int32, _ n: PosterPoint, _ reach: Double) -> Double { let d = simd_dot(points[Int(p)], n) - reach; return abs(d) < tiny ? 0 : d }
            var best = 0, least = Int.max
            for k in 0..<min(7, edges.count) {
                let i = k * edges.count / min(7, edges.count), n = edges[i].normal, reach = simd_dot(points[Int(edges[i].a)], n)
                var before = 0, behind = 0, split = 0
                for e in edges { let a = side(e.a, n, reach), b = side(e.b, n, reach); if a * b < 0 { split += 1 } else if a + b > 0 { before += 1 } else if a + b < 0 { behind += 1 } }
                let cost = split * 4 + abs(before - behind)
                if cost < least { least = cost; best = i }
            }
            let n = edges[best].normal, reach = simd_dot(points[Int(edges[best].a)], n)
            var before: [Edge] = [], behind: [Edge] = []
            let from = Int32(walls.count)
            for e in edges {
                let a = side(e.a, n, reach), b = side(e.b, n, reach)
                if a == 0, b == 0 { walls.append(Wall(a: e.a, b: e.b, shade: e.shade, along: simd_dot(e.normal, n) > 0, last: e.last, next: e.next)) }
                else if a * b < 0 {
                    let p = points[Int(e.a)], q = points[Int(e.b)]
                    points.append(p + (q - p) * (a / (a - b)))
                    var one = e, two = e
                    one.b = Int32(points.count - 1); two.a = one.b; one.next = -1; two.last = -1
                    if a > 0 { before.append(one); behind.append(two) } else { behind.append(one); before.append(two) }
                } else if a + b > 0 { before.append(e) } else { behind.append(e) }
            }
            let own = cuts.count
            cuts.append(Cut(normal: n, reach: reach, walls: from..<Int32(walls.count), front: -1, back: -1))
            let front = grow(before), back = grow(behind)
            cuts[own].front = front; cuts[own].back = back
            return Int32(own)
        }

        private mutating func addLee(_ ring: Range<Int>) {
            let n = ring.count
            func leeward(_ i: Int) -> Bool { let d = points[ring.lowerBound + (i + 1) % n] - points[ring.lowerBound + i % n]; return simd_dot(PosterPoint(d.y, -d.x), RiseLayout.sun) < 0 }
            guard let start = (0..<n).first(where: { leeward($0) && !leeward($0 + n - 1) }) else { return }
            var run: [Int32] = []
            for i in start..<start + n {
                if leeward(i) { if run.isEmpty { run.append(Int32(ring.lowerBound + i % n)) }; run.append(Int32(ring.lowerBound + (i + 1) % n)) }
                else if !run.isEmpty { lee.append(run); run = [] }
            }
            if !run.isEmpty { lee.append(run) }
        }

        /// The straight line that parts two neighbouring letters best (A and
        /// V stand into each other's column).
        private static func parting(_ left: ArraySlice<PosterPoint>, _ right: ArraySlice<PosterPoint>) -> (normal: PosterPoint, reach: Double) {
            var best = (normal: PosterPoint(1, 0), reach: 0.0), widest = -Double.infinity
            for step in -6...6 {
                let n = PosterPoint(cos(Double(step) * 0.11), sin(Double(step) * 0.11))
                var a = -Double.infinity, b = Double.infinity
                for p in left { a = max(a, simd_dot(p, n)) }
                for p in right { b = min(b, simd_dot(p, n)) }
                if b - a > widest { widest = b - a; best = (n, (a + b) / 2) }
            }
            return best
        }

        /// The walls that face an eye above `foot`, the farthest first.
        func facing(_ foot: PosterPoint, _ each: (Wall) -> Void) {
            func walk(_ at: Int32) {
                guard at >= 0 else { return }
                let cut = cuts[Int(at)], before = simd_dot(cut.normal, foot) > cut.reach
                walk(before ? cut.back : cut.front)
                for i in cut.walls where walls[Int(i)].along == before { each(walls[Int(i)]) }
                walk(before ? cut.front : cut.back)
            }
            func letters(_ low: Int, _ high: Int) {
                guard low < high else { walk(roots[low]); return }
                let middle = (low + high) / 2, line = partings[middle], beyond = simd_dot(line.normal, foot) > line.reach
                if beyond { letters(low, middle); letters(middle + 1, high) } else { letters(middle + 1, high); letters(low, middle) }
            }
            if !roots.isEmpty { letters(0, roots.count - 1) }
        }
    }

    /// Which shade a wall wears: 0 turned from the light, the last full in it.
    nonisolated static func shade(_ normal: PosterPoint) -> Int32 { Int32(((simd_dot(normal, sun) * 0.5 + 0.5) * Double(shades - 1)).rounded()) }

    // MARK: The eye

    /// Where the page is seen from: the point looked at, the turn and the
    /// slant, how far off, and where on the stage the point looked at is.
    struct Eye: Equatable {
        /// x, y, turn, slant, distance, stage x, stage y, focal length.
        var at: SIMD8<Double>
        static func between(_ a: Eye, _ b: Eye, _ t: Double) -> Eye { Eye(at: a.at + (b.at - a.at) * t) }

        /// All of the page in `rect` with `sung` standing, those before it
        /// down again, and as near to the middle as there is room for.
        /// `lying`: what else is on the page.
        static func over(_ words: [Plan.Word], _ lying: [CGRect], sung: Int?, yaw: Double, tilt: Double, focal: Double, in rect: CGRect) -> Eye {
            var corners: [(PosterPoint, Double)] = []
            for (j, word) in words.enumerated() {
                let box = word.block.box, high = sung.map { j == $0 ? word.held : j < $0 ? word.rest : 0 } ?? word.full
                for z in high > 0 ? [0, high] : [0] { for p in [PosterPoint(box.minX, box.minY), PosterPoint(box.maxX, box.minY), PosterPoint(box.maxX, box.maxY), PosterPoint(box.minX, box.maxY)] { corners.append((p, z)) } }
            }
            for box in lying { for p in [PosterPoint(box.minX, box.minY), PosterPoint(box.maxX, box.maxY), PosterPoint(box.minX, box.maxY), PosterPoint(box.maxX, box.minY)] { corners.append((p, 0)) } }
            let middle = sung.map { words[$0].middle } ?? .zero
            var eye = Eye(at: [middle.x * 0.3, middle.y * 0.25, yaw, tilt, 2, 0, 0, focal])
            var low = PosterPoint.zero, high = PosterPoint.zero
            func look() { let lens = Lens(eye); low = PosterPoint(repeating: .infinity); high = -low; for (p, z) in corners { let q = lens(p, z), v = PosterPoint(q.x, q.y); low = simd_min(low, v); high = simd_max(high, v) } }
            for _ in 0..<7 { look(); eye.at[4] *= max((high.x - low.x) / rect.width, (high.y - low.y) / rect.height) }
            look()
            let centre = PosterPoint(rect.midX, rect.midY), aim = Lens(eye)(middle, 0)
            for axis in 0...1 {
                let least = (axis == 0 ? rect.minX : rect.minY) - low[axis], most = (axis == 0 ? rect.maxX : rect.maxY) - high[axis]
                let even = (least + most) / 2, near = centre[axis] - (axis == 0 ? aim.x : aim.y)
                eye.at[5 + axis] = least <= most ? min(most, max(least, even + (near - even) * (axis == 0 ? 0.35 : 0.12))) : even
            }
            return eye
        }
    }

    /// An eye made ready to look through.
    struct Lens {
        let x, y, cosTurn, sinTurn, cosTilt, sinTilt, far, focal, midX, midY: Double
        init(_ eye: Eye) {
            x = eye.at[0]; y = eye.at[1]; cosTurn = cos(eye.at[2]); sinTurn = sin(eye.at[2]); cosTilt = cos(eye.at[3]); sinTilt = sin(eye.at[3])
            far = eye.at[4]; midX = eye.at[5]; midY = eye.at[6]; focal = eye.at[7]
        }
        /// A point of the page, `z` above it, on the stage.
        func callAsFunction(_ p: PosterPoint, _ z: Double) -> CGPoint {
            let dx = p.x - x, dy = p.y - y, u = dx * cosTurn - dy * sinTurn, v = dx * sinTurn + dy * cosTurn
            let m = focal / max(0.05, far - v * sinTilt - z * cosTilt)
            return CGPoint(x: midX + u * m, y: midY + (v * cosTilt - z * sinTilt) * m)
        }
        /// The point of the page the eye is straight above, and how high.
        var foot: PosterPoint { PosterPoint(x + sinTurn * far * sinTilt, y + cosTurn * far * sinTilt) }
        var height: Double { far * cosTilt }
    }

    /// How far apart two pages lie: the one is off the screen when the eye
    /// is over the other.
    static func gap(_ a: Plan, _ b: Plan) -> Double { max(1.3, (a.height + b.height) / 2 + 0.7) }

    /// 0 to 1: the eye on its way from one page to the next, there for good
    /// a set time later, so that the next move starts from rest. Where the
    /// next word is close it goes as much quicker.
    static func turn(on stage: PosterStage, from start: Double, to onset: Double) -> Double {
        let hz = min(5, max(1.75, 0.78 / max(0.05, onset + 0.1 - start))), end = 1.15 / hz
        let there = stage.spring(from: start, hz, 0.94)
        return there + (1 - there) * stage.ease(from: start + end * 0.6, over: end * 0.4)
    }

    /// Where the eye is over `here`'s page. The two lines of a hand-over
    /// have the same answer, each from its own page.
    static func eye(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage) -> Eye {
        var eye = here.eye(on: stage)
        func pass(_ a: Eye, _ b: Eye, _ t: Double) -> Eye { var e = Eye.between(a, b, t); e.at[4] += 0.9 * t * max(0, 1 - t); return e }
        if let comes = stage.comes, let before {
            let t = turn(on: stage, from: comes, to: here.line.start)
            if t < 1 { var old = before.eye(on: stage); old.at[1] -= gap(before, here); eye = pass(old, eye, t) }
        } else {
            // On its own: it settles into place from a little farther off.
            let away = 1 - stage.come(1.75, lead: timing.lead)
            eye.at[4] *= 1 + 0.08 * away; eye.at[3] -= 0.08 * away
        }
        if let goes = stage.goes, let after {
            let t = turn(on: stage, from: goes, to: after.line.start)
            if t > 0 { var next = after.eye(on: stage); next.at[1] += gap(here, after); eye = pass(eye, next, t) }
        }
        return eye
    }

    // MARK: A word at a moment

    /// How high a word stands, and how far it has come from its quiet print
    /// to its full ink.
    struct Pose { var height: Double, ink: Double }

    static func pose(of i: Int, in plan: Plan, on stage: PosterStage) -> Pose {
        let word = plan.words[i], line = plan.line, pace = line.pace(i)
        // Its ink first, flat; then it stands up. The first word of a line
        // that comes on by itself is not drawn earlier than its onset.
        let wakes = word.word.start - (stage.comes == nil && word.word.start < line.start + 0.05 ? 0.04 : 0.11)
        let ink = stage.ease(from: wakes, over: 0.05)
        let up = stage.spring(from: wakes + 0.05, 3.9 * pace, 0.66)
        guard up > 0 else { return Pose(height: 0, ink: ink) }
        let next = line.next(i)
        let down = next.isFinite ? stage.spring(from: next - 0.09, 3.3 * sqrt(pace), 0.94) : 0
        let held = word.held > word.full ? stage.ease(from: word.word.start + 0.25, over: max(0.4, word.word.length - 0.2)) : 0
        // Leaving, it goes flat before it fades. (A break takes it as it stands.)
        let gone = stage.goes.map { stage.spring(from: $0, 4.5) } ?? (stage.rests ? 0 : stage.ease(from: stage.exitStart - 0.16, over: 0.16))
        let high = up * (word.full + (word.held - word.full) * held) * (1 - down) + word.rest * down
        return Pose(height: max(0, high * (1 - gone)), ink: ink)
    }

    /// A reading: the step in front of its words, up with the one of them that stands highest.
    nonisolated static let step = 0.36
    static func pose(ofSound k: Int, in plan: Plan, on stage: PosterStage) -> Pose {
        plan.sounds[k].over.reduce(into: Pose(height: 0, ink: 0)) { most, i in
            let own = pose(of: i, in: plan, on: stage)
            most.height = max(most.height, own.height * step); most.ink = max(most.ink, own.ink)
        }
    }

    /// How far a word behind the lead has gone down into the page (0 to 1),
    /// and its ink: it stays there, less deep, as the lead's stays up.
    static func pose(of i: Int, answer: Plan.Answer, on stage: PosterStage) -> Pose {
        let word = answer.words[i].word
        if stage.reduceMotion {
            // The time stands at the newest word: it is there with the word it follows.
            let newest = stage.line.words.last { stage.time >= $0.start }?.id ?? -1, follows = stage.line.words.last { $0.start <= answer.line.start }?.id ?? 0
            return stage.time >= word.start || newest >= follows ? Pose(height: 1, ink: 1) : Pose(height: 0, ink: 0)
        }
        let ink = stage.ease(from: word.start - 0.07, over: 0.06), down = stage.spring(from: word.start - 0.03, 3.4, 0.7), back = stage.ease(from: word.end + 0.15, over: 0.5)
        let gone = stage.goes.map { stage.spring(from: $0, 4.5) } ?? 0
        return Pose(height: max(0, down * (1 - 0.45 * back) * (1 - gone)), ink: ink)
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.words.isEmpty else { return }
        let lens = Lens(eye(here, before: before, after: after, on: stage)), screen = stage.room.screen
        let arrives = stage.comes == nil ? stage.ease(from: here.line.start - 0.05, over: 0.16) : 1
        // (The dots of a break are seen from far off, and so the page before them stays in sight: it is let go on the way.)
        let left = after?.line.rest == true ? stage.goes.map { 1 - stage.ease(from: $0 + 0.08, over: 0.24) } ?? 1 : 1
        // The page that is left goes under the strip at the top a row at a time.
        let strip = stage.room.reach.height
        let rows = here.rows.map { row -> Double in
            guard stage.goes != nil, strip > 0 else { return 1 }
            let top = min(lens(PosterPoint(-measure / 2, row.lowerBound), 0).y, lens(PosterPoint(measure / 2, row.lowerBound), 0).y)
            return Easing.smoothstep((top + strip * 0.5) / (strip * 0.4))
        }
        var standing: [(index: Int, height: Double)] = [], shadows = Shadows()
        let dances = pen.dance == .hop, rests = pen.rests
        if dances { pen.dance = nil }
        func inSight(_ word: Plan.Word, _ height: Double) -> Bool {
            // Nothing to draw off the screen.
            let box = word.block.box, corners = [PosterPoint(box.minX, box.minY), PosterPoint(box.maxX, box.minY), PosterPoint(box.maxX, box.maxY), PosterPoint(box.minX, box.maxY)]
            let seen = corners.map { lens($0, 0) } + corners.map { lens($0, height) }
            guard let top = seen.map(\.y).min(), let foot = seen.map(\.y).max(), let left = seen.map(\.x).min(), let right = seen.map(\.x).max() else { return false }
            return foot > screen.minY && top < screen.maxY && right > screen.minX && left < screen.maxX
        }
        for i in 0..<here.words.count + here.sounds.count {
            let word = here.printed(i), sound = i >= here.words.count
            var pose = sound ? pose(ofSound: i - here.words.count, in: here, on: stage) : pose(of: i, in: here, on: stage)
            if pen.tiles { pose.height *= sound ? 0 : word.tiled }
            // (A break's dots grow out of the page and sink back.)
            if dances { pose.height *= 1 + 1.8 * rests }
            guard inSight(word, pose.height) else { continue }
            var there = stage.fades * left * rows[word.row] * max(arrives, pose.ink)
            // Nothing see-through ever stands: it goes flat, then fades.
            pose.height *= Easing.smoothstep((there - 0.75) / 0.25)
            there = min(1, there / 0.75)
            guard there > 0.004 else { continue }
            if pose.height > 0.0008, pose.ink >= 1 {
                standing.append((i, pose.height))
                shadows.add(pen.tiles ? word.tile : word.block, pose.height, lens)
            } else { flat(word, ink: pose.ink, opacity: there, lens, &pen, tile: !sound) }
        }
        for answer in here.answers {
            var own = PosterPen(context: pen.context, ink: pen.ink, line: answer.line, time: pen.time, scale: pen.scale, still: pen.still, dry: pen.dry)
            for (i, word) in answer.words.enumerated() where inSight(word, 0) {
                let pose = pose(of: i, answer: answer, on: stage)
                sunk(word, pose, opacity: stage.fades * rows[word.row] * arrives, lens, &own)
            }
        }
        guard !standing.isEmpty else { return }
        shadows.cast(&pen)
        for item in inOrder(standing, of: here, from: lens.foot) { stand(here.printed(item.index), item.height, lens, &pen, tile: item.index < here.words.count) }
    }

    /// Rows, then the words of a row, from the farthest to the nearest.
    static func inOrder(_ standing: [(index: Int, height: Double)], of plan: Plan, from foot: PosterPoint) -> [(index: Int, height: Double)] {
        standing.map { ($0, far(plan.printed($0.index).block.box, plan.rows[plan.printed($0.index).row], from: foot)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }
    private static func far(_ box: CGRect, _ row: ClosedRange<Double>, from foot: PosterPoint) -> (Double, Double) {
        (max(row.lowerBound - foot.y, foot.y - row.upperBound, 0), max(box.minX - foot.x, foot.x - box.maxX, 0))
    }

    /// The outline of a block at a height.
    static func outline(_ block: Block, _ height: Double, _ lens: Lens) -> Path {
        var path = Path()
        for ring in block.contours { path.addLines(block.points[ring].map { lens($0, height) }); path.closeSubpath() }
        return path
    }

    /// A word lying on the page.
    private static func flat(_ word: Plan.Word, ink: Double, opacity: Double, _ lens: Lens, _ pen: inout PosterPen, waiting: Double = waiting, tile: Bool = true) {
        if pen.tiles, tile, ink > 0 { pen.fill(outline(word.tile, 0, lens), .color(pen.ink.tileColour), opacity * ink) }
        let shade = pen.tiles && tile && ink > 0.5 ? GraphicsContext.Shading.color(pen.ink.tileText) : top(word, 0, lens, pen)
        pen.fill(outline(word.block, 0, lens), shade, opacity * (waiting + (1 - waiting) * ink))
        pictures(word, 0, opacity * (waiting + (1 - waiting) * ink), lens, &pen)
    }

    private static func top(_ word: Plan.Word, _ height: Double, _ lens: Lens, _ pen: PosterPen) -> GraphicsContext.Shading {
        pen.shading(pen.coat(word.word), word.type) { let p = lens(word.at + $0 * word.size, height); return PosterPoint(p.x, p.y) }
    }

    private static func pictures(_ word: Plan.Word, _ height: Double, _ opacity: Double, _ lens: Lens, _ pen: inout PosterPen) {
        for letter in word.type.letters {
            guard let box = letter.picture, !pen.dry else { continue }
            let low = lens(word.at + PosterPoint(letter.x + box.minX, box.minY) * word.size, height), high = lens(word.at + PosterPoint(letter.x + box.maxX, box.maxY) * word.size, height)
            var copy = pen.context
            copy.opacity = opacity
            copy.draw(Text(letter.text).font(.system(size: max(1, hypot(high.x - low.x, high.y - low.y) / 2.squareRoot() * 0.82))), at: CGPoint(x: (low.x + high.x) / 2, y: (low.y + high.y) / 2))
        }
    }

    /// A word standing on the page: its walls, then its top over them.
    private static func stand(_ word: Plan.Word, _ height: Double, _ lens: Lens, _ pen: inout PosterPen, tile: Bool = true, plain: Bool = false) {
        let tiles = pen.tiles && tile, block = tiles ? word.tile : word.block
        let sides = Sides(word, height, lens, pen, tiles: tiles)
        let above = outline(block, height, lens)
        var under = above
        let batches = walls(block, height, lens, &under, plain: plain)
        pen.fill(under, sides.shading(Int(shade(PosterPoint(0, 1)))))
        for batch in batches { pen.fill(batch.path, sides.shading(batch.shade)) }
        if tiles {
            pen.fill(above, .color(pen.ink.tileColour))
            pen.fill(outline(word.block, height, lens), .color(pen.ink.tileText))
        } else { pen.fill(above, top(word, height, lens, pen)) }
        pictures(word, height, 1, lens, &pen)
    }

    /// A word cut into the page: its floor lies deeper, and of the walls about
    /// it those on the far side are seen, inside its own outline.
    private static func sunk(_ word: Plan.Word, _ pose: Pose, opacity: Double, _ lens: Lens, _ pen: inout PosterPen) {
        let deep = pose.height * 0.19 * word.size
        guard pose.ink >= 1, opacity > 0.996, deep > 0.001 else { flat(word, ink: pose.ink, opacity: opacity, lens, &pen, waiting: 0.30); return }
        let block = word.block, sides = Sides(word, 0, lens, pen), rim = outline(block, 0, lens), foot = lens.foot
        var walls: [Int: Path] = [:]
        for wall in block.walls {
            let side = block.points[Int(wall.b)] - block.points[Int(wall.a)], normal = PosterPoint(side.y, -side.x)
            guard simd_dot(normal, foot - block.points[Int(wall.a)]) < 0 else { continue }
            let own = Int(shade(-simd_normalize(normal))) / 5 * 5 + 2, a = block.points[Int(wall.a)], b = block.points[Int(wall.b)]
            walls[own, default: Path()].addLines([lens(a, 0), lens(b, 0), lens(b, -deep), lens(a, -deep)]); walls[own]!.closeSubpath()
        }
        guard !pen.dry else { return }
        let was = pen.context
        pen.context.clip(to: rim)
        pen.fill(rim, sides.shading(4))
        for own in walls.keys.sorted() { pen.fill(walls[own]!, sides.shading(own)) }
        pen.fill(outline(block, -deep, lens), top(word, -deep, lens, pen))
        pen.context = was
        pictures(word, 0, 1, lens, &pen)
    }

    /// A wall as it is seen: foot, foot, top, top.
    struct Face {
        var p: PosterPoint, q: PosterPoint, r: PosterPoint, s: PosterPoint
        var low: PosterPoint, high: PosterPoint
        init(_ p: PosterPoint, _ q: PosterPoint, _ r: PosterPoint, _ s: PosterPoint) {
            self.p = p; self.q = q; self.r = r; self.s = s
            low = simd_min(simd_min(p, q), simd_min(r, s)); high = simd_max(simd_max(p, q), simd_max(r, s))
        }
        /// Whether it lies over `other` by more than the hair by which walls
        /// that meet reach under each other.
        func covers(_ other: Face) -> Bool {
            let hair = 1.4
            if low.x > other.high.x - hair || low.y > other.high.y - hair || other.low.x > high.x - hair || other.low.y > high.y - hair { return false }
            return !apart(other, hair) && !other.apart(self, hair)
        }
        /// Whether a line along one of its sides parts it from `other`.
        private func apart(_ other: Face, _ hair: Double) -> Bool {
            func parts(_ a: PosterPoint, _ b: PosterPoint, _ c: PosterPoint) -> Bool {
                var n = PosterPoint(b.y - a.y, a.x - b.x)
                let long = simd_length(n)
                guard long > 1e-6 else { return false }
                n /= long
                let at = simd_dot(a, n)
                if simd_dot(c, n) > at { n = -n }
                // Outwards of this side, less the hair.
                let edge = simd_dot(a, n) - hair
                return simd_dot(other.p, n) >= edge && simd_dot(other.q, n) >= edge && simd_dot(other.r, n) >= edge && simd_dot(other.s, n) >= edge
            }
            return parts(p, q, r) || parts(q, r, p) || parts(r, s, p) || parts(s, p, q)
        }
    }

    /// Walls of one shade that may be filled together.
    struct Batch { var shade: Int, path = Path(), faces: [Face] = [] }

    /// The walls seen, in the order they are to be filled, as few fills as
    /// that takes: a wall joins an earlier fill of its shade unless it lies
    /// over one filled since. `under` is given them all. `plain`: in few shades.
    static func walls(_ block: Block, _ height: Double, _ lens: Lens, _ under: inout Path, plain: Bool = false) -> [Batch] {
        var batches: [Batch] = [], all = Path()
        func point(_ p: PosterPoint, _ z: Double) -> PosterPoint { let q = lens(p, z); return PosterPoint(q.x, q.y) }
        let feet = block.points.map { point($0, 0) }, tops = block.points.map { point($0, height) }, foot = lens.foot
        // A wall reaches a hair under the one it meets, so that no light
        // comes between them.
        func seen(_ side: Int32) -> Bool { side < 0 || simd_dot(block.sides[Int(side)].normal, foot) > block.sides[Int(side)].reach }
        func beyond(_ a: PosterPoint, _ b: PosterPoint) -> PosterPoint { b + (b - a) * (0.6 / max(0.001, simd_length(b - a))) }
        func add(_ f: Face, to path: inout Path) {
            path.move(to: CGPoint(x: f.p.x, y: f.p.y)); path.addLine(to: CGPoint(x: f.q.x, y: f.q.y)); path.addLine(to: CGPoint(x: f.r.x, y: f.r.y)); path.addLine(to: CGPoint(x: f.s.x, y: f.s.y)); path.closeSubpath()
        }
        // On a low plate a few shades do: nobody sees the steps on its rim.
        let middle = PosterPoint(block.box.midX, block.box.midY), low = plain || simd_distance(point(middle, 0), point(middle, height)) < 14
        block.facing(foot) { wall in
            let a = Int(wall.a), b = Int(wall.b), shade = low ? Int(wall.shade) / 5 * 5 + 2 : Int(wall.shade)
            var p = feet[a], q = feet[b], r = tops[b], s = tops[a]
            add(Face(p, q, r, s), to: &all)
            let last = seen(wall.last), next = seen(wall.next)
            if last { (p, s) = (beyond(q, p), beyond(r, s)) }
            if next { (q, r) = (beyond(p, q), beyond(s, r)) }
            let face = Face(p, q, r, s)
            var into = -1
            search: for i in batches.indices.reversed() {
                if batches[i].shade == shade { into = i; break }
                for other in batches[i].faces where face.covers(other) { break search }
            }
            if into < 0 { batches.append(Batch(shade: shade)); into = batches.count - 1 }
            batches[into].faces.append(face)
            add(face, to: &batches[into].path)
        }
        under.addPath(all)
        return batches
    }

    /// The colours of a word's sides: its own, darker the more a wall turns
    /// from the light; under dark type on a light wallpaper, lighter.
    private struct Sides {
        var rest: SIMD3<Double>, sung: SIMD3<Double>, dark: Double
        /// While the colour crosses the word: from where to where, and how far.
        var sweep: (from: CGPoint, to: CGPoint, at: Double)?

        init(_ word: Plan.Word, _ height: Double, _ lens: Lens, _ pen: PosterPen, tiles: Bool = false) {
            func plain(_ colour: Color) -> SIMD3<Double> { let c = colour.resolve(in: pen.context.environment); return SIMD3(Double(c.red), Double(c.green), Double(c.blue)) }
            dark = pen.ink.dark
            guard !tiles else { rest = plain(pen.ink.tileColour); sung = rest; return }
            let coat = pen.coat(word.word)
            rest = plain(coat.sample.rest); sung = coat.sample.sweeps ? plain(coat.sample.sung) : rest
            guard coat.sample.sweeps, coat.sung > 0 else { return }
            if coat.sung >= 1 { rest = sung; return }
            let box = word.type.box, right = pen.line.rightToLeft
            func edge(_ x: Double) -> CGPoint { lens(word.at + PosterPoint(x, box.midY) * word.size, height * 0.7) }
            sweep = (edge(right ? box.maxX : box.minX), edge(right ? box.minX : box.maxX), -0.06 + 1.12 * coat.sung)
        }

        func shading(_ shade: Int) -> GraphicsContext.Shading {
            let lit = Double(shade) / Double(shades - 1), off = 0.55 - 0.33 * lit, pale = 0.16 + 0.26 * lit
            func colour(_ c: SIMD3<Double>) -> Color {
                // Deeper as it darkens, as a painted thing is in the shade.
                let light: SIMD3<Double> = pointwiseMin(SIMD3(repeating: 1), pointwiseMax(SIMD3(), c)), power: Double = 1 + off
                let deep = SIMD3<Double>(pow(light.x, power), pow(light.y, power), pow(light.z, power)), shaded: SIMD3<Double> = deep * (1 - off)
                let rest: SIMD3<Double> = 1 - light, paler: SIMD3<Double> = light + rest * pale
                let one: SIMD3<Double> = shaded * (1 - dark), other: SIMD3<Double> = paler * dark, mixed: SIMD3<Double> = one + other
                return Color(.sRGB, red: mixed.x, green: mixed.y, blue: mixed.z)
            }
            guard let sweep else { return .color(colour(rest)) }
            return .linearGradient(Gradient(stops: [.init(color: colour(sung), location: max(0, sweep.at - 0.06)), .init(color: colour(rest), location: min(1, sweep.at + 0.06))]), startPoint: sweep.from, endPoint: sweep.to)
        }
    }

    /// What the standing words cast on the page: flat fills, each reaching
    /// a little less far, so that the shadow is darkest at the foot and its
    /// far edge soft.
    private struct Shadows {
        static let reaches: [(length: Double, turn: Double, strength: Double)] = [(0.60, 0, 0.09), (0.54, 0.06, 0.09), (0.54, -0.06, 0.09), (0.47, 0, 0.10), (0.13, 0, 0.26)]
        var paths = [Path](repeating: Path(), count: reaches.count)

        mutating func add(_ block: Block, _ height: Double, _ lens: Lens) {
            for (k, reach) in Self.reaches.enumerated() {
                let way = PosterPoint(-sun.x * cos(reach.turn) + sun.y * sin(reach.turn), -sun.x * sin(reach.turn) - sun.y * cos(reach.turn)) * height * reach.length
                // Only what lies beyond the foot: the block hides the rest.
                for run in block.lee {
                    paths[k].addLines(run.map { lens(block.points[Int($0)] + way, 0) } + run.reversed().map { lens(block.points[Int($0)], 0) }); paths[k].closeSubpath()
                }
            }
        }

        func cast(_ pen: inout PosterPen) {
            let deep = 1 - 0.45 * pen.ink.dark
            for (path, reach) in zip(paths, Self.reaches) { pen.fill(path, .color(.black), reach.strength * deep) }
        }
    }

    // MARK: A break

    /// One letter of the page, or of the readings on it.
    struct Stone {
        /// It, set as a word of its own, and which of the page's it is of (`Plan.printed`).
        var letter: Plan.Word, of: Int
        /// 0 to 1: from the page's left to its right, in the order they are read, and from its middle outwards.
        var across: Double, order: Double, ring: Double
        /// How high it may stand.
        var tall: Double
    }
    private static func stones(_ words: [Plan.Word], _ sounds: [Plan.Word]) -> [Stone] {
        let all = words + sounds
        var stones: [Stone] = []
        for (i, word) in all.enumerated() {
            let sound = i >= words.count
            for letter in word.type.letters where !letter.outline.isEmpty {
                var own = word
                own.type.letters = [letter]; own.type.box = PosterType.inked([letter])
                own.block = Block([letter.outline.map { $0.map { word.at + ($0 + PosterPoint(letter.x, 0)) * word.size } }]); own.tile = own.block
                stones.append(.init(letter: own, of: i, across: 0, order: 0, ring: 0, tall: min(0.30, (sound ? 0.9 : 1.4) * word.type.cap * word.size)))
            }
        }
        // (As they are read: a reading right after its word.)
        func place(_ stone: Stone) -> (Int, Double) { (stone.of < words.count ? stone.of * 2 : sounds[stone.of - words.count].over.lowerBound * 2 + 1, words.first?.word.text.isEmpty == false && LyricScript.isRightToLeft(words[0].word.text) ? -stone.letter.middle.x : stone.letter.middle.x) }
        let read = stones.indices.sorted { place(stones[$0]) < place(stones[$1]) }, far = stones.map { simd_length($0.letter.middle) }.max() ?? 1
        for (n, k) in read.enumerated() {
            stones[k].order = Double(n) / Double(max(1, stones.count - 1))
            stones[k].across = min(1, max(0, stones[k].letter.middle.x / measure + 0.5)); stones[k].ring = simd_length(stones[k].letter.middle) / max(0.001, far)
        }
        return stones
    }

    /// The page in a break: a town of its letters. It is left as the line
    /// left it; then every letter goes up and down with its own part of the
    /// music, and the eye comes down from over the page and goes about it.
    /// Before the singing comes back they go down again one after another, as
    /// they are read, and the eye goes on to where the next page will be.
    @MainActor struct Town {
        var eye: Eye
        /// Of every stone: how high it stands, and how strongly it is printed.
        var heights: [Double], prints: [Double]
        /// The same of what lies under the page: how deep the music has it, whether it
        /// is still down there (1) or level with the page, and how strongly printed.
        var depth = 0.55, lies = 1.0, print = 1.0

        /// A word behind the lead. What is sung after the lead's last word is
        /// often sung into the break: it goes down when it is, as it would
        /// have, and only then has the music hold of it.
        func answered(_ i: Int, _ answer: Plan.Answer, in plan: Plan, on rest: PosterRest, opens: Bool) -> Pose {
            guard !opens else { return Pose(height: depth * lies * Easing.smoothstep(rest.since / 1.2), ink: 1) }
            let stage = PosterStage(time: rest.time, line: plan.line, exitStart: .infinity, room: rest.room, reduceMotion: rest.reduceMotion, rests: true)
            let own = RiseLayout.pose(of: i, answer: answer, on: stage)
            guard !rest.reduceMotion else { return own }
            let over = Easing.smoothstep((rest.time - max(rest.takes, answer.words[i].word.end + 0.5)) / 1.0)
            return Pose(height: (own.height + (depth - own.height) * over) * lies, ink: own.ink)
        }

        init(_ plan: Plan, opens: Bool, on rest: PosterRest) {
            let t = rest.time, u = rest.since, brisk = min(1, rest.span / 5)
            // The line's own last moment, going on.
            let stage = PosterStage(time: t, line: plan.line, exitStart: .infinity, room: rest.room, reduceMotion: rest.reduceMotion, rests: true)
            eye = RiseLayout.eye(plan, before: nil, after: nil, on: stage)
            let stood = (0..<plan.words.count + plan.sounds.count).map { i in opens ? 0 : i < plan.words.count ? pose(of: i, in: plan, on: stage).height : pose(ofSound: i - plan.words.count, in: plan, on: stage).height }
            guard !rest.reduceMotion else {
                // It lies there, and is only faded.
                let there = (opens ? Easing.smoothstep(u / min(0.8, 0.3 * rest.span)) : 1) * (rest.gives.isFinite ? Easing.smoothstep((rest.left - 0.02) / min(0.8, 0.3 * rest.span)) : 1)
                heights = plan.stones.map { there > 0.99 ? stood[$0.of] : 0 }; prints = plan.stones.map { _ in there }; print = there
                return
            }
            // When they go down: from the first to the last, and then the eye leaves.
            let leaves = opens ? 0.10 : 0.72 * min(1, rest.span / 2.4), falls = rest.gives - leaves - 2.3 * brisk, each = 0.42 * brisk, last = rest.gives - leaves - each - (opens ? 0.24 * brisk : 0)
            func falling(_ order: Double) -> Double { rest.gives.isFinite ? falls + (last - falls) * order : .infinity }

            // Which letter has which part of the music: as they are read at
            // first, then from side to side, then from the middle outwards.
            let turn = max(0, u - 4) / 9, part = turn - turn.rounded(.down), into = Easing.smoothstep((part - 0.72) / 0.28), now = Int(turn) % 3
            func slot(_ stone: Stone) -> Double {
                let ways = [stone.order, stone.across, stone.ring]
                return ways[now] + (ways[(now + 1) % 3] - ways[now]) * into
            }
            let grows = 0.45 + 0.55 * Easing.smoothstep(u / (7 * brisk)), crest = rest.hears ? 0.22 : 0.42
            heights = plan.stones.map { stone in
                let order = stone.order, up = Easing.smoothstep((u - 0.05 - (opens ? 0.9 : 0.35) * brisk * order) / (0.9 * brisk)), down = Easing.smoothstep((t - falling(order)) / each)
                // A swell goes over the page every few seconds, whatever is heard.
                let on = (0.7 * stone.across + 0.3 * order + 0.25) / 1.5, at = (u / 5.2) - (u / 5.2).rounded(.down), swell = crest * exp(-pow((at - on) / 0.13, 2))
                // (The highest notes come and go the fastest: they move the least.)
                let slot = slot(stone), high = stone.tall * min(1, (0.05 + 0.95 * pow(rest.voice(slot), 1.25)) * grows * (1 - 0.6 * slot * slot) + swell)
                return (stood[stone.of] * (1 - up) + high * up) * (1 - down)
            }
            prints = plan.stones.map { stone in
                guard opens else { return 1 }
                return Easing.smoothstep((u - 0.6 * brisk * stone.order) / (0.22 * brisk)) * (1 - Easing.smoothstep((t - falling(stone.order) - each) / (0.22 * brisk)))
            }
            for k in heights.indices where prints[k] < 0.999 { heights[k] = 0 }
            depth = 0.25 + 0.75 * rest.voice(0.7); lies = 1 - Easing.smoothstep((t - falling(0.6)) / each)
            print = prints.reduce(0, +) / Double(max(1, prints.count))

            // The eye.
            let away = Easing.smoothstep((u - 0.1) / (3.2 * brisk)) * (rest.gives.isFinite ? 1 - Easing.smoothstep((t - falls + 0.5 * brisk) / max(0.05, rest.gives - leaves - falls + 0.4 * brisk)) : 1)
            if away > 0 {
                let about = RiseLayout.about(plan, at: u, in: rest.room, focal: eye.at[7])
                // (A short one has no time to go down there.)
                eye = Eye.between(eye, about, away * min(1, 0.35 + rest.span / 12))
            }
            if rest.gives.isFinite, !opens {
                let on = min(1, max(0, 1 - rest.left / leaves))
                eye.at[1] += (plan.height / 2 + 0.80) * pow(on, 1.8); eye.at[4] += 0.5 * on * on
            }
        }
    }

    /// The eye among the letters, `u` seconds into a break: low over the
    /// page, going round it a little and back, and from time to time near.
    private static func about(_ plan: Plan, at u: Double, in room: PosterRoom, focal: Double) -> Eye {
        let near = 0.5 - 0.5 * cos(max(0, u - 3) * 0.27), rect = room.wide.insetBy(dx: -0.05 * room.wide.width, dy: 0)
        var eye = Eye(at: [0, 0, 0.42 * sin(0.24 * u + 0.2), 0.88 + 0.14 * sin(0.17 * u - 0.4) - 0.08 * near, 2.4, 0, 0, focal])
        let half = plan.across, down = plan.height / 2, corners = [(-half, -down), (half, -down), (half, down), (-half, down)].flatMap { x, y in [(PosterPoint(x, y), 0.0), (PosterPoint(x, y), 0.16)] }
        var low = CGPoint.zero, high = CGPoint.zero
        func look() { let lens = Lens(eye), seen = corners.map { lens($0.0, $0.1) }; low = CGPoint(x: seen.map(\.x).min()!, y: seen.map(\.y).min()!); high = CGPoint(x: seen.map(\.x).max()!, y: seen.map(\.y).max()!) }
        for _ in 0..<6 { look(); eye.at[4] *= max((high.x - low.x) / rect.width, (high.y - low.y) / rect.height) }
        look()
        eye.at[5] = rect.midX - (low.x + high.x) / 2; eye.at[6] = rect.midY - (low.y + high.y) / 2
        // Nearer, it looks at one place after another.
        eye.at[0] += near * 0.34 * half * sin(0.19 * u); eye.at[1] += near * 0.4 * down * sin(0.13 * u + 1)
        eye.at[4] *= 1 - 0.24 * near
        return eye
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let plan = before ?? after, !plan.words.isEmpty else { return }
        let town = Town(plan, opens: before == nil, on: rest), lens = Lens(town.eye), strip = rest.room.reach.height
        // Under the strip at the top a row at a time, as between two lines.
        let going = rest.left < 1
        let rows = plan.rows.map { row -> Double in
            guard going, strip > 0 else { return 1 }
            let top = min(lens(PosterPoint(-measure / 2, row.lowerBound), 0).y, lens(PosterPoint(measure / 2, row.lowerBound), 0).y)
            return Easing.smoothstep((top + strip * 0.5) / (strip * 0.4))
        }
        for answer in plan.answers {
            var own = PosterPen(context: pen.context, ink: pen.ink, line: answer.line, time: pen.time, scale: pen.scale, still: pen.still, dry: pen.dry)
            for (i, word) in answer.words.enumerated() { sunk(word, town.answered(i, answer, in: plan, on: rest, opens: before == nil), opacity: town.print * rows[word.row], lens, &own) }
        }
        var standing: [Int] = [], shadows = Shadows()
        for (k, stone) in plan.stones.enumerated() {
            let there = town.prints[k] * rows[stone.letter.row]
            if town.heights[k] > 0.0008, there > 0.996 { standing.append(k); shadows.add(stone.letter.block, town.heights[k], lens) }
            else { flat(stone.letter, ink: 1, opacity: there, lens, &pen, tile: false) }
        }
        guard !standing.isEmpty else { return }
        shadows.cast(&pen)
        for k in standing.map({ ($0, far(plan.stones[$0].letter.block.box, plan.rows[plan.stones[$0].letter.row], from: lens.foot)) }).sorted(by: { $0.1 > $1.1 }).map(\.0) {
            stand(plan.stones[k].letter, town.heights[k], lens, &pen, tile: false, plain: true)
        }
    }
}
