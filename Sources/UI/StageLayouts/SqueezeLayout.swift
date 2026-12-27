import SwiftUI
import simd

/// Squeeze: the whole line from side to side of the screen, in letters as
/// tall as the stage. The word being sung opens like an accordion and presses
/// the others flat against the edges, to a few stripes a letter; at the end
/// of the line they all breathe out and share the room. The next line opens
/// from the far edge and presses this one away.
///
/// Whatever comes in presses something flat here, so what goes with the words
/// does too. A reading is a second bellows in the foot of its word's cell: the
/// word presses it down as far as it needs, and it opens and shuts with it. A
/// voice behind the lead comes in from above, low, wide and thin where the lead
/// is tall and black, and presses the lead down. In a break every letter is a
/// fold by itself (`rest`), and the bellows is shut at its end: the next line
/// pulls it open.
enum SqueezeLayout: PosterLayout {
    static let timing = LyricComposition.squeeze.posterTiming!
    nonisolated static let sets: PosterSets = .all

    /// How a word gives way.
    enum Form {
        /// Letters that go as narrow as they must, their stems lengthened.
        case letters
        /// Square characters: side by side, or where the word is pressed one
        /// under the other, in a column.
        case squares
        /// A script that can be neither pressed nor taken apart: it steps
        /// back in size.
        case whole
    }

    struct Cell {
        var word: PosterLine.Word
        var type: FlowType
        var form: Form
        /// Its length, in letters of middling width.
        var size: Double
        /// The same as it counts while another word is open.
        var pressed: Double
        /// The widest it is ever set, for a row 1 tall; and that of square
        /// characters standing in a column.
        var widest: Double, column = Double.infinity
        /// Letter by letter, for `letters`.
        var bends: [Bend] = []
        /// Not `letters`: what of its type fills the row's height.
        var frame = CGRect.zero
        /// Its romanisation: as much of its row's height as the word leaves it.
        var reading: Reading? = nil
        /// When it opens and when it closes, and how quickly each.
        var opens = 0.0, closes = Double.infinity, quick = 3.5, shuts = 3.5
    }

    struct Reading { var type: FlowType, size: Double, bends: [Bend] }

    /// A voice behind the lead, over the whole width.
    struct Strip {
        struct Word { var word: PosterLine.Word, type: FlowType, size: Double }
        /// The voice as a line, for its colours.
        var line: PosterLine
        var words: [Word]
        /// How tall it stands, in points, and between when.
        var height: Double, opens: Double, shuts: Double
    }

    struct Plan {
        var strips: [Strip] = []
        /// For a break: the letters of each row, and under them those of its readings.
        var folds: [[Fold]] = []
        var line: PosterLine
        var room: CGRect
        var cells: [Cell]
        var rows: [Range<Int>]
        /// When the line breathes out.
        var rests: Double
        /// What a letter is given while another word is open, against 1 at rest.
        var flat: Double
        /// 1, or less for words that come fast: how far they swing.
        var swing: Double
        /// A point of the sketch's screen, 1660 wide inside its margins.
        var unit: Double { room.width / 1660 }
    }

    /// Where a word is at a moment.
    struct Pose: Equatable {
        var index: Int
        var box: CGRect
        var opacity: Double
        /// 0 pressed or at rest, 1 open.
        var open: Double
        /// Square characters: 0 side by side, 1 one under the other.
        var stands: Double
    }

    // MARK: The line set

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let wide = CGRect(x: room.wide.minX, y: room.wide.minY, width: max(1, room.wide.width), height: max(1, room.wide.height))
        var cells = line.words.map { cell($0) }
        // Words set whole share one line height, so they stand on one line.
        let tall = cells.filter { $0.form == .whole }.reduce(CGRect.null) { $0.union(CGRect(x: 0, y: $1.frame.minY, width: 1, height: $1.frame.height)) }
        for i in cells.indices where cells[i].form == .whole {
            cells[i].frame.origin.y = tall.minY; cells[i].frame.size.height = tall.height
            let ratio = cells[i].frame.width / tall.height
            cells[i].size = max(0.45, ratio / 0.6); cells[i].pressed = max(4, cells[i].size * 4); cells[i].widest = ratio * 1.25
        }
        let rows = rows(cells, loud: line.loud, in: wide)

        let gaps = zip(line.words, line.words.dropFirst()).map { $1.start - $0.start }.sorted()
        let usual = line.timed ? gaps.isEmpty ? 1 : gaps[gaps.count / 2] : 1
        for i in cells.indices where line.timed {
            let last = i + 1 == cells.count, word = cells[i].word
            let gap = last ? min(0.6, max(0.2, word.length)) : line.words[i + 1].start - word.start
            cells[i].quick = 3.5 * min(1.5, max(1, 0.46 / max(0.08, gap)))
            // Ahead of its onset, so it is open as it is sung; less where the
            // word before needs the time.
            cells[i].opens = word.start - (i == 0 ? 0.11 : min(0.11, max(0, word.start - line.words[i - 1].start) * 0.45))
            // The last one lets go a little before it ends, once it has stood.
            if last { cells[i].closes = max(word.start + 0.20, word.end - min(0.35, word.length * 0.35) - 0.11) }
        }
        for i in cells.indices.dropLast() where line.timed { cells[i].shuts = cells[i + 1].quick; cells[i].closes = cells[i + 1].opens }

        // A pressed letter keeps enough points to be stripes and not noise.
        let fullest = rows.map { row in cells[row].reduce(0) { $0 + $1.pressed } }.max() ?? 1, least = 9.0
        let flat = min(0.5, max(0.16, 17 * least / max(1, wide.width * 0.94 - least * fullest)))
        var plan = Plan(line: line, room: wide, cells: cells, rows: rows, rests: (cells.last?.closes ?? 0) + 0.06, flat: flat,
                        swing: 0.3 + 0.7 * min(1, max(0, (usual - 0.13) / 0.17)))
        plan.strips = line.answers.map { strip($0, of: line, in: wide) }
        plan.folds = folds(plan)
        return plan
    }

    /// Low enough to go right across the screen in letters as wide as the
    /// face has them, and no lower than is read at a glance.
    private static func strip(_ answer: PosterLine.Answer, of line: PosterLine, in room: CGRect) -> Strip {
        var voice = line
        voice.words = answer.words; voice.answers = []
        voice.timed = answer.words.count < 2 || answer.words.contains { $0.start > answer.start + 0.01 }
        let words = answer.words.map { word -> Strip.Word in
            let type = FlowType(word.text.uppercased())
            return .init(word: word, type: type, size: type.wide(weight: stripWeights.sung, width: 138))
        }
        // By itself, once the lead has sung its last word, it has more of the room.
        let alone = answer.start >= (line.words.last?.end ?? 0) - 0.05, long = words.reduce(0) { $0 + $1.size + stripSpace } - stripSpace
        return Strip(line: voice, words: words, height: min(room.height * (alone ? 0.38 : 0.29), max(room.height * 0.105, room.width / long)), opens: answer.start - 0.22, shuts: answer.end + 0.28)
    }
    private static let stripWeights = (waiting: 200.0, sung: 480.0), stripSpace = 0.55
    /// The part of a row a reading has at the least and at the most.
    static let least = 0.27, most = 0.58

    private static func cell(_ word: PosterLine.Word) -> Cell {
        var cell = bare(word)
        guard let text = word.reading else { return cell }
        let type = FlowType(text.uppercased())
        cell.reading = Reading(type: type, size: max(0.45, type.wide(weight: 850, width: 60) / 0.69), bends: type.plain == nil ? type.text.map { Bend($0) } : [])
        // The word has less than the whole height, and the reading is to have its width.
        cell.widest = max(cell.widest * (1 - least), min(type.wide(weight: 800, width: 100) * least, cell.widest)); cell.column *= 1 - least
        cell.pressed = max(cell.pressed, 0.8 * cell.reading!.size)
        return cell
    }

    private static func bare(_ word: PosterLine.Word) -> Cell {
        let type = FlowType(word.text.uppercased())
        guard let plain = type.plain else {
            // An I or an A may not fill the screen: a letter is at most as
            // wide as the face itself draws it, and a lone one less.
            let size = max(0.45, type.wide(weight: 850, width: 60) / 0.69)
            let widest = type.text.count == 1 ? min(type.wide(weight: 1000, width: 84), 0.95) : type.wide(weight: 1000, width: 112)
            return Cell(word: word, type: type, form: .letters, size: size, pressed: size, widest: widest, bends: type.text.map { Bend($0) })
        }
        let squares = plain.letters.filter { isSquare($0.text) }.count
        if squares * 2 > plain.letters.count {
            let count = Double(plain.letters.count)
            return Cell(word: word, type: type, form: .squares, size: count, pressed: max(count, 7), widest: count * 1.12, column: min(0.42, 1.1 / count))
        }
        return Cell(word: word, type: type, form: .whole, size: 1, pressed: 1, widest: 1, frame: plain.box)
    }

    /// Enough rows that a pressed word is a few clean stripes; for characters
    /// of a fixed shape, as many as fill the stage. A chorus has two.
    static func rows(_ cells: [Cell], loud: Bool, in room: CGRect) -> [Range<Int>] {
        guard !cells.isEmpty else { return [] }
        func length(_ cells: [Cell]) -> Double { cells.reduce(0) { $0 + $1.size } }
        let letters = cells.reduce(0) { $0 + $1.size }, shaped = cells.filter { $0.form != .letters }
        var count = max(Int((Double(cells.count) / 7).rounded(.up)), Int((letters / 30).rounded(.up)))
        // (With readings under them characters are pressed like letters: the reading fills what they leave of the height.)
        if cells.contains(where: { $0.reading != nil }) { count = max(count, Int((length(shaped) / 13).rounded(.up))) } else if shaped.count * 2 > cells.count {
            let length = cells.reduce(0) { $0 + ($1.form == .letters ? $1.size * 0.6 : $1.widest / 1.15) + 0.3 }
            count = max(count, Int((length * room.height / room.width).squareRoot().rounded()))
        }
        if loud, letters >= 8 { count = max(2, count) }
        return PosterRows.share(cells.map { $0.size + 0.7 }, min(4, count, cells.count))
    }

    private static func isSquare(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF, 0x3040...0x30FF, 0x31F0...0x31FF, 0x3005, 0x3007, 0x303B,
                 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF: return true
            default: return false
            }
        }
    }

    // MARK: Where it is

    /// How far each word is open, and how far the line has breathed out.
    /// `leaves`: when the next line takes over (none: nothing hurries it).
    static func life(_ plan: Plan, leaves: Double?, at stage: PosterStage) -> (open: [Double], out: Double) {
        guard plan.line.timed else { return (plan.cells.map { _ in 0 }, 1) }
        // Under Reduce Motion a word steps in as it is sung, not ahead of it,
        // and stands till the next one does.
        if stage.reduceMotion {
            let newest = plan.cells.last { stage.time >= $0.word.start }?.word.id
            return (plan.cells.map { $0.word.id == newest ? 1 : 0 }, 0)
        }
        // With no time to share the room out and be read, the last word keeps it.
        let rests = leaves.map { PosterWhole.fits(plan.line, from: plan.rests, move: 0.35, leaves: $0) } ?? false
        let open = plan.cells.map { cell -> Double in
            let stays = !rests && cell.word.id == plan.cells.last?.word.id
            let up = stage.spring(from: cell.opens, cell.quick, 0.78), down = stays ? 0 : stage.spring(from: cell.closes, cell.shuts, 0.90)
            guard up > 0, down < 1 else { return 0 }
            // A long note goes on opening, slowly, while it is held.
            let long = min(1, max(0, (cell.word.length - 0.55) / 0.5))
            let held = long * min(1, max(0, (stage.time - cell.word.start - 0.2) / max(0.3, cell.word.length)))
            return max(0, up * (1 + 0.25 * held) * (1 - down))
        }
        return (open, rests ? stage.spring(from: plan.rests, 1.7, 0.9) : 0)
    }

    /// 0 to 1: `next` taking the stage from `began`. Exactly 1 before that
    /// line can itself be taken over from, for the line before it does not
    /// know when that is.
    static func turn(from began: Double, to next: PosterLine, at stage: PosterStage) -> Double {
        if stage.reduceMotion { return stage.time >= began ? 1 : 0 }
        let ahead = max(0, next.start - began), t = stage.time - began
        let lands = max(0.12, min(timing.span, (next.words.last?.start ?? next.start) - began + 0.09))
        guard t > 0 else { return 0 }
        guard t < lands else { return 1 }
        let sprung = min(1, stage.spring(from: began, max(2, 0.75 / (ahead + 0.08)), 0.92))
        return 1 - (1 - sprung) * (1 - Easing.smoothstep((t / lands - 0.4) / 0.6))
    }

    /// Where the words of `plan` are at the stage's time; of its neighbours
    /// only what they take of the room.
    static func pose(of plan: Plan, before: Plan?, after: Plan?, on stage: PosterStage) -> [Pose] {
        if let after, let goes = stage.goes, stage.time > goes {
            let turn = turn(from: goes, to: after.line, at: stage)
            return turn >= 1 ? [] : share(plan, after, turn, began: goes, at: stage).earlier
        }
        if let before, let comes = stage.comes {
            let turn = turn(from: comes, to: plan.line, at: stage)
            if turn < 1 { return share(before, plan, turn, began: comes, leaves: stage.goes, at: stage).later }
        }
        return share(nil, plan, 1, leaves: stage.goes, at: stage).later
    }

    private struct Ask { var late: Bool, index: Int, size: Double, weight: Double, most: Double, seen: Double, open: Double, stands: Double }

    /// The room between a line and the one that takes over from it, `turn` of
    /// the way: rows first, then each row among the words of both.
    static func share(_ earlier: Plan?, _ later: Plan, _ turn: Double, began: Double? = nil, leaves: Double? = nil, at stage: PosterStage) -> (earlier: [Pose], later: [Pose]) {
        var room = later.room
        // (A break's dots have a small one: it closes in on them with the turn, and opens out from them again.)
        if let before = earlier?.room, before != room {
            func way(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * turn }
            room = CGRect(x: way(before.minX, room.minX), y: way(before.minY, room.minY), width: way(before.width, room.width), height: way(before.height, room.height))
        }
        let unit = later.unit, pressed = taken(earlier, at: stage) + taken(later, at: stage)
        room.origin.y += pressed; room.size.height -= pressed
        let lines = [(earlier, 1 - turn, false), (later, turn, true)].compactMap { plan, part, late in plan.map { (plan: $0, part: part, late: late, life: life($0, leaves: late ? leaves : began, at: stage)) } }.filter { $0.part > 0 }
        // The row being sung on is the tall one.
        var heights = [Double](repeating: 0, count: lines.map { $0.plan.rows.count }.max() ?? 0)
        for line in lines {
            for (r, row) in line.plan.rows.enumerated() {
                guard line.plan.rows.count > 1 else { heights[r] += line.part; continue }
                let open: Double = min(1.1, line.life.open[row].max() ?? 0)
                heights[r] += line.part * (1 + 2.3 * line.plan.swing * open)
            }
        }
        let there = heights.map { min(1, $0 / 0.2) }, whole = heights.reduce(0, +)
        let between = zip(there, there.dropFirst()).map { 18 * unit * min($0, $1) } + [0], height = room.height - between.reduce(0, +)
        var poses: (earlier: [Pose], later: [Pose]) = ([], []), y = room.minY
        for r in heights.indices {
            let tall = height * heights[r] / whole
            defer { y += tall + between[r] }
            // A word has a widest for its row's height; a row of letters on
            // its way in or out goes flat, not small.
            let high = max(tall, room.height * 0.28)
            let sharing = lines.filter { $0.plan.rows.indices.contains(r) }, parts = sharing.reduce(0) { $0 + $1.part }
            var asks: [Ask] = []
            for line in sharing {
                let plan = line.plan, row = plan.rows[r], open = line.life.open, out = line.life.out
                let most = row.map { open[$0] }.max() ?? 0
                // An earlier line goes flat before it goes; the next one is there at once.
                let seen = min(1, line.part / (line.late ? 0.25 : 0.06)) * there[r]
                var own = row.map { i -> Ask in
                    let cell = plan.cells[i], n = cell.size
                    let rest = (plan.flat + (1 - plan.flat) * out) * (n + (cell.pressed - n) * min(1, most) * (1 - out))
                    let sung = 17 * plan.swing * open[i] * (0.75 + 0.05 * n) * min(1, 0.05 + 0.48 * n)
                    // Characters stand while another word is open.
                    let stands = cell.form == .squares ? min(1, row.map { $0 == i ? 0 : open[$0] }.max() ?? 0) * (1 - min(1, open[i])) : 0
                    let widest = stands > 0 ? cell.widest + (min(cell.widest, cell.column) - cell.widest) * stands : cell.widest
                    return Ask(late: line.late, index: i, size: n, weight: (rest + sung) * line.part, most: widest * (cell.form == .letters ? high : tall) * line.part / parts, seen: seen, open: open[i], stands: stands)
                }
                if plan.line.rightToLeft { own.reverse() }
                // The line that comes on does so from its own far edge.
                asks = later.line.rightToLeft && line.late ? own + asks : asks + own
            }
            guard !asks.isEmpty else { continue }
            // Words stand as far apart as the narrower one's letters are wide:
            // stripes close together, words at rest clearly apart. An edge of
            // the row takes none of it.
            let weights = asks.map(\.weight), most = asks.map(\.most)
            let first = fill(weights, most: most, in: room.width * 0.92)
            let gaps = asks.indices.dropFirst().map { i -> Double in
                let each = min(first[i - 1] / asks[i - 1].size, first[i] / asks[i].size)
                return min(58 * unit, 8 * unit + 0.9 * each) * min(asks[i - 1].seen, asks[i].seen)
            }
            let taken = gaps.reduce(0, +), widths = fill(weights, most: most, in: max(1, room.width - taken))
            var x = room.midX - (widths.reduce(0, +) + taken) / 2
            for (i, ask) in asks.enumerated() {
                let width = widths[i]
                let pose = Pose(index: ask.index, box: CGRect(x: x, y: y, width: width, height: tall), opacity: ask.seen, open: ask.open, stands: ask.stands)
                if ask.late { poses.later.append(pose) } else { poses.earlier.append(pose) }
                x += width + (i < gaps.count ? gaps[i] : 0)
            }
        }
        return poses
    }

    /// `width` shared by weight, nobody given more than `most`: what one
    /// cannot take, the others have.
    static func fill(_ weights: [Double], most: [Double], in width: Double) -> [Double] {
        guard most.reduce(0, +) > width else { return most }
        var full = Set<Int>()
        while true {
            let left = width - full.reduce(0) { $0 + most[$1] }, sum = weights.indices.reduce(0) { full.contains($1) ? $0 : $0 + weights[$1] }
            guard sum > 0 else { return weights.indices.map { full.contains($0) ? most[$0] : 0 } }
            let over = weights.indices.filter { !full.contains($0) && weights[$0] * left / sum > most[$0] }
            if over.isEmpty { return weights.indices.map { full.contains($0) ? most[$0] : weights[$0] * left / sum } }
            full.formUnion(over)
        }
    }

    // MARK: The letters

    /// How a letter grows taller: its stems are lengthened, not its strokes
    /// thickened.
    enum Bend {
        /// All of it alike: letters of diagonals.
        case slanted
        /// Between its points: how much of the added height is under each.
        /// By contour, then point; a letter's cuts all have the same points,
        /// so no point ever changes its place between two frames.
        case stems([[Double]])

        @MainActor
        init(_ character: Character) {
            let base = String(character).decomposedStringWithCanonicalMapping.unicodeScalars.first.map(Character.init) ?? character
            var joints = [0.225...0.335, 0.63...0.775], round = false
            // In a typeface of the user's the strokes run where they like: it is parted where they all stand upright.
            if PosterFace.own != nil, character.isLetter || character.isNumber {
                let type = FlowType(String(character)).at(weight: 1000, width: 60), joints = Self.uprights(type)
                self = joints.isEmpty ? Self.leaning(type) : .stems(type.letters.flatMap(\.outline).map { contour in
                    let ups = contour.map { -$0.y / type.cap }, sides = joints.map { Self.above($0, contour, ups) }
                    return contour.indices.map { k in sides.reduce(0) { $0 + ($1[k] ? 1 : 0) } / Double(joints.count) }
                })
                return
            }
            switch base {
            case "A", "V", "W", "N", "M", "K", "X", "Y", "4", "/", "&", "%", "#", "@", "$", "€", "£", "¥",
                 "А", "И", "К", "М", "У", "Х", "Ж", "Л", "Д", "Α", "Δ", "Κ", "Λ", "Μ", "Ν", "Υ", "Χ": self = .slanted; return
            // An apostrophe hangs from the top; a hyphen stays in the middle.
            case "'", "’", "‘", "\"", "”", "“", "°", "*": joints = [-2 ... -1]
            case "-", "–", "—", "+", "=", "~", "·": joints = [-2 ... -1, 8...9]
            // Nothing across the middle: they grow at the waist.
            case "O", "C", "Q", "U", "J", "D", "I", "L", "T", "0", "!", "О", "С", "Г", "Т", "Ц", "Ш", "Щ", "П", "Ο", "Γ", "Ι", "Π", "Τ": joints = [0.36...0.64]
            case "?": joints = [0.60...0.775]
            case "G": round = true
            default: break
            }
            let type = FlowType(String(character)).at(weight: 1000, width: 60), left = type.advance * 0.42
            self = .stems(type.letters.flatMap(\.outline).map { contour in
                let ups = contour.map { -$0.y / type.cap }, sides = joints.map { Self.above($0, contour, ups) }
                return contour.indices.map { k in
                    // G is round on the left and has its bar on the right.
                    round && contour[k].x < left ? (ups[k] > 0.5 ? 1 : 0) : sides.reduce(0) { $0 + ($1[k] ? 1 : 0) } / Double(joints.count)
                }
            })
        }

        /// The heights at which every stroke of a letter stands upright, one in its lower half and one in its upper; none in a letter that leans.
        private static func uprights(_ type: PosterType) -> [ClosedRange<Double>] {
            let contours = type.letters.flatMap(\.outline)
            /// How far the strokes lean about a height, the worst of them, and how much of the letter is ink there: a bar is not to be thickened.
            func leans(_ height: Double) -> (much: Double, edges: Int) {
                var worst = 0.0, crossings: [Double] = []
                for contour in contours {
                    for (a, b) in zip(contour, contour.dropFirst() + contour.prefix(1)) {
                        let low = min(-a.y, -b.y) / type.cap, high = max(-a.y, -b.y) / type.cap
                        guard low < height + 0.035, high > height - 0.035 else { continue }
                        if (-a.y / type.cap <= height) != (-b.y / type.cap <= height) { crossings.append(a.x + (b.x - a.x) * (height * type.cap + a.y) / (a.y - b.y)) }
                        worst = max(worst, high - low > 1e-6 ? abs(b.x - a.x) / type.cap / (high - low) : abs(b.x - a.x) > 0.004 ? .infinity : 0)
                    }
                }
                crossings.sort()
                guard worst < 0.25 else { return (.infinity, crossings.count) }
                var ink = 0.0
                for k in stride(from: 1, to: crossings.count, by: 2) { ink = ink + crossings[k] - crossings[k - 1] }
                let wide: Double = max(0.1, type.box.width), off: Double = abs(height - 0.5)
                return (worst + ink / wide + off * 0.02, crossings.count)
            }
            let steps: [Double] = Array(stride(from: 0.14, through: 0.87, by: 0.03))
            let lower: [Double] = steps.filter { $0 < 0.5 }, upper: [Double] = steps.filter { $0 >= 0.5 }
            var halves: [(height: Double, at: (much: Double, edges: Int))] = []
            for half in [lower, upper] {
                let tried: [(height: Double, at: (much: Double, edges: Int))] = half.map { ($0, leans($0)) }
                if let best = tried.min(by: { $0.at.much < $1.at.much }), best.at.much < .infinity { halves.append(best) }
            }
            // Not through a picture some free typefaces have inside a letter, where the other half has plain strokes.
            let fewest = halves.map(\.at.edges).min() ?? 0
            return halves.filter { $0.at.edges < 6 || fewest >= 6 }.map { ($0.height - 0.035)...($0.height + 0.035) }
        }

        /// A letter of diagonals grows between its feet and its head, where it stands on slabs.
        private static func leaning(_ type: PosterType) -> Bend {
            let contours = type.letters.flatMap(\.outline)
            var low = 0.0, high = 1.0
            for contour in contours {
                for (a, b) in zip(contour, contour.dropFirst() + contour.prefix(1)) where abs(a.y - b.y) < 0.01 * type.cap && abs(a.x - b.x) > 0.05 * type.cap {
                    let up = -a.y / type.cap
                    if up > 0.02, up < 0.2 { low = max(low, up) }
                    if up > 0.8, up < 0.98 { high = min(high, up) }
                }
            }
            guard low > 0 || high < 1 else { return .slanted }
            return .stems(contours.map { $0.map { min(1, max(0, (-$0.y / type.cap - low) / (high - low))) } })
        }

        /// Which points of a contour go up with what is above `joint`, a
        /// stretch of the letter's height. Where the outline passes through,
        /// it is parted at its steepest piece in there, so the added length is
        /// upright; what only looks in from one side (the end of an S) stays
        /// with that side.
        static func above(_ joint: ClosedRange<Double>, _ contour: [PosterPoint], _ ups: [Double]) -> [Bool] {
            let count = contour.count, height = (joint.lowerBound + joint.upperBound) / 2
            guard let start = ups.firstIndex(where: { !joint.contains($0) }) else { return ups.map { _ in ups.reduce(0, +) / Double(max(1, count)) > height } }
            var sides = ups.map { $0 > height }, at = start
            while at < start + count {
                // From one point outside to the next one outside.
                var end = at + 1
                while joint.contains(ups[end % count]) { end += 1 }
                let from = sides[at % count], to = ups[end % count] > height
                var parted = end
                if from != to {
                    var best = Double.infinity
                    for k in at..<end {
                        let step = contour[(k + 1) % count] - contour[k % count], middle = (ups[k % count] + ups[(k + 1) % count]) / 2
                        let slope = abs(step.x) / max(1e-6, abs(step.y)) + abs(middle - height) * 0.05
                        if slope < best { best = slope; parted = k + 1 }
                    }
                }
                for k in (at + 1)..<max(at + 1, end) { sides[k % count] = k < parted ? from : to }
                at = end
            }
            return sides
        }
    }

    /// The word's letters where they go: `box` filled from edge to edge, in
    /// points of the stage.
    static func set(_ cell: Cell, in box: CGRect, stands: Double, plan: Plan) -> PosterType {
        switch cell.form {
        case .letters: return pressed(cell.type, cell.bends, size: cell.size, in: box, plan: plan)
        case .squares: return stacked(cell, in: box, stands: stands)
        case .whole:
            guard var type = cell.type.plain else { return pressed(cell.type, cell.bends, size: cell.size, in: box, plan: plan) }
            // At most a quarter out of its own proportions.
            let size = min(box.width / cell.frame.width, box.height / cell.frame.height), wide = min(box.width / cell.frame.width, size * 1.25), tall = min(box.height / cell.frame.height, size * 1.25)
            let middle = PosterPoint(cell.frame.midX, cell.frame.midY), at = PosterPoint(box.midX, box.midY), scale = PosterPoint(wide, tall)
            place(&type) { _, p in at + (p - middle) * scale }
            return type
        }
    }

    /// How heavy letters are that have `each` points of width, in letters of middling width.
    private static func weight(_ each: Double, _ plan: Plan) -> Double { 620 + 380 * min(1, max(0, (each / plan.unit - 14) / 90)) }

    /// (`each`, `weight`: as the word has them that a letter by itself is of.)
    private static func pressed(_ letters: FlowType, _ bends: [Bend], size: Double, in box: CGRect, plan: Plan, each: Double? = nil, weight: Double? = nil) -> PosterType {
        let each = each ?? box.width / size, heavy = weight ?? Self.weight(each, plan)
        // A row's height less what round letters go past it, the same for all its words.
        let over = box.height * 0.012, base = min(box.height - 2 * over, max(plan.room.height * 0.145, each * 1.55))
        var type = letters.at(weight: heavy, width: letters.width(for: box.width / base, weight: heavy))
        let ink = type.box, wide = box.width / ink.width, cap = type.cap, foot = box.maxY - over, height = box.height - 2 * over
        for i in type.letters.indices {
            let left = type.letters[i].x - ink.minX, bend = bends.indices.contains(i) ? bends[i] : .slanted
            // An accent or a tail has its room taken out of the letter.
            var top = 0.0, low = 0.0
            for contour in type.letters[i].outline { for p in contour { top = max(top, -p.y / cap - 1); low = max(low, p.y / cap) } }
            top *= Easing.smoothstep((top - 0.02) / 0.04); low *= Easing.smoothstep((low - 0.02) / 0.04)
            let size = min(base, height / (1 + top + low)), more = height - size * (1 + top + low), floor = foot - low * size
            for c in type.letters[i].outline.indices {
                var rises: [Double] = []
                if case .stems(let all) = bend, all.indices.contains(c), all[c].count == type.letters[i].outline[c].count { rises = all[c] }
                type.letters[i].outline[c].withUnsafeMutableBufferPointer { points in
                    for k in points.indices {
                        let p = points[k], v = -p.y / cap
                        points[k] = PosterPoint(box.minX + (left + p.x) * wide, floor - v * size - more * (rises.isEmpty ? min(1, max(0, v)) : rises[k]))
                    }
                }
            }
            type.letters[i].x = 0
        }
        type.box = box
        return type
    }

    /// Square characters side by side, or one under the other where the word
    /// `stands`, and swinging from the one to the other on the way.
    private static func stacked(_ cell: Cell, in box: CGRect, stands: Double) -> PosterType {
        guard var type = cell.type.plain, !type.letters.isEmpty else { return PosterType(letters: [], advance: 0, cap: 1, xHeight: 1, box: box) }
        let count = Double(type.letters.count - 1), angle = (1 - min(1, max(0, stands))) * .pi / 2
        let along = PosterPoint(sin(angle), cos(angle))
        // The ink of a character is 0.92 of its square.
        let cellSize = min(box.width / (1 + count * along.x - 0.08), box.height / (1 + count * along.y - 0.08))
        let wide = min(box.width / (1 + count * along.x - 0.08), cellSize * 1.2), tall = min(box.height / (1 + count * along.y - 0.08), cellSize * 1.2)
        let first = PosterPoint(box.midX - count * along.x * wide / 2, box.midY - count * along.y * tall / 2)
        for i in type.letters.indices {
            let letter = type.letters[i], middle = PosterPoint(letter.advance / 2, -0.38), at = first + PosterPoint(along.x * wide, along.y * tall) * Double(i)
            // A long-vowel stroke stands up in a column.
            let turned = ["ー", "〜", "～", "–", "—"].contains(letter.text) ? min(1, max(0, stands)) * .pi / 2 : 0, c = cos(turned), s = sin(turned)
            for k in letter.outline.indices {
                for q in letter.outline[k].indices {
                    let p = letter.outline[k][q] - middle
                    type.letters[i].outline[k][q] = at + PosterPoint((p.x * c - p.y * s) * wide, (p.x * s + p.y * c) * tall)
                }
            }
            if let picture = letter.picture { type.letters[i].picture = CGRect(x: at.x - picture.width * cellSize / 2, y: at.y - picture.height * cellSize / 2, width: picture.width * cellSize, height: picture.height * cellSize) }
            type.letters[i].x = 0
        }
        type.box = box
        return type
    }

    private static func place(_ type: inout PosterType, _ map: (Int, PosterPoint) -> PosterPoint) {
        for i in type.letters.indices {
            let from = PosterPoint(type.letters[i].x, 0)
            for c in type.letters[i].outline.indices { for k in type.letters[i].outline[c].indices { type.letters[i].outline[c][k] = map(i, type.letters[i].outline[c][k] + from) } }
            if let box = type.letters[i].picture {
                let low = map(i, PosterPoint(box.minX, box.minY) + from), high = map(i, PosterPoint(box.maxX, box.maxY) + from)
                type.letters[i].picture = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
            }
            type.letters[i].x = 0
        }
        type.box = PosterType.inked(type.letters)
    }

    // MARK: A frame

    /// A word's box in two: itself, and at its foot its reading. A row has one
    /// line between the two for all its words, as high as the open one needs.
    static func parted(_ poses: [Pose], in plan: Plan) -> [(word: CGRect, reading: CGRect?)] {
        var parts: [(word: CGRect, reading: CGRect?)] = poses.map { ($0.box, nil) }
        guard plan.line.reads else { return parts }
        for row in plan.rows {
            let mine = poses.indices.filter { row.contains(poses[$0].index) }
            guard mine.contains(where: { plan.cells[poses[$0].index].reading != nil }) else { continue }
            var sum = 0.0, all = 0.0
            for k in mine {
                let cell = plan.cells[poses[k].index], box = poses[k].box
                // What characters as wide as their cell leave of the height; letters fill any.
                let needs = cell.form == .letters ? 0.70 : box.width / max(0.1, cell.form == .squares ? cell.size : cell.frame.width / cell.frame.height) / max(1, box.height)
                let left = min(most, max(least, 0.96 - needs)), counts = 0.02 + max(0, poses[k].open) + 0.98 * max(0, 1 - mine.reduce(0) { $0 + poses[$1].open }) / Double(mine.count)
                sum += left * counts; all += counts
            }
            let part = sum / all
            for k in mine where plan.cells[poses[k].index].reading != nil {
                let box = poses[k].box, foot = box.height * part, gap = min(box.height * 0.035, 14 * plan.unit)
                parts[k] = (CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height - foot), CGRect(x: box.minX, y: box.maxY - foot + gap, width: box.width, height: foot - gap))
            }
        }
        return parts
    }

    /// Where a line that comes on by itself is pulled open to: from the edge it begins at.
    private static func opened(_ box: CGRect, _ here: Plan, _ open: Double) -> CGRect {
        let edge = here.line.rightToLeft ? here.room.maxX : here.room.minX
        return open >= 1 ? box : CGRect(x: edge + (box.minX - edge) * open, y: box.minY, width: box.width * open, height: box.height)
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        // With no line before it, it is pulled open as its first word is: a break ends shut.
        let open = stage.comes == nil ? stage.ease(from: here.line.start - 0.12, over: 0.21) : 1, there = stage.fades
        guard there > 0.004, open > 0.002 else { return }
        let poses = pose(of: here, before: before, after: after, on: stage), parts = parted(poses, in: here)
        for (pose, part) in zip(poses, parts) where pose.box.width * open > 0.8 && pose.box.height > 2 {
            let cell = here.cells[pose.index], box = opened(part.word, here, open)
            // On a tile, the letters stand clear of its edge.
            let clear = pen.tiles ? min(box.width * 0.07, box.height * 0.06) : 0
            var type = set(cell, in: box.insetBy(dx: clear, dy: clear), stands: pose.stands, plan: here)
            if pen.tiles { type.box = box }
            pen.word(type, cell.word, opacity: there * pose.opacity, waiting: 0.5, em: type.box.height / max(0.1, type.cap), foot: type.box.maxY) { $0 }
            guard let reading = cell.reading, let under = part.reading else { continue }
            let tiles = pen.tiles
            pen.tiles = false
            pen.word(read(reading, in: opened(under, here, open), plan: here), cell.word, opacity: there * pose.opacity, waiting: 0.5) { $0 }
            pen.tiles = tiles
        }
        strips(here, from: taken(before, at: stage), at: stage, with: &pen)
    }

    /// A reading in its box: letters pressed as a word's are, a little lighter.
    private static func read(_ reading: Reading, in box: CGRect, plan: Plan) -> PosterType {
        guard var type = reading.type.plain else { return pressed(reading.type, reading.bends, size: reading.size, in: box, plan: plan, weight: 0.72 * weight(box.width / reading.size, plan)) }
        let ink = type.box, wide = min(box.width / ink.width, box.height / ink.height * 1.25), tall = min(box.height / ink.height, box.width / ink.width * 1.25)
        place(&type) { _, p in PosterPoint(box.midX + (p.x - ink.midX) * wide, box.midY + (p.y - ink.midY) * tall) }
        return type
    }

    // MARK: The voices behind the lead

    static func given(_ strip: Strip, at stage: PosterStage) -> Double {
        min(1, max(0, stage.spring(from: strip.opens, 2.8, 0.92) * (1 - stage.spring(from: strip.shuts, 2.6))))
    }
    /// How far the voices over it press the lead down, in points.
    static func taken(_ plan: Plan?, at stage: PosterStage) -> Double {
        plan?.strips.reduce(0) { $0 + ($1.height + 16 * plan!.unit) * given($1, at: stage) } ?? 0
    }

    /// The strip's words side by side from edge to edge, the one being sung the widest.
    static func boxes(_ strip: Strip, in frame: CGRect, at stage: PosterStage) -> [CGRect] {
        let last = strip.words.count - 1, space = stripSpace * strip.height
        let shares = strip.words.enumerated().map { index, word -> Double in
            let up = strip.line.timed ? stage.spring(from: word.word.start - 0.10, 3.2, 0.84) : 0
            let down = index < last && strip.line.timed ? stage.spring(from: strip.words[index + 1].word.start - 0.10, 3.2, 0.9) : 0
            return max(0.55, word.size) * (1 + 0.75 * max(0, up - down))
        }
        // No wider than its letters can be drawn out; what is then left goes between the words.
        let most = strip.words.map { (1.22 * $0.type.wide(weight: stripWeights.sung, width: 150) + 0.30 * Double(max(0, ($0.type.plain?.letters.count ?? $0.type.text.count) - 1))) * strip.height }
        let widths = fill(shares, most: most, in: frame.width - space * Double(last)), left = max(0, frame.width - space * Double(last) - widths.reduce(0, +))
        var x = frame.minX + (last == 0 ? left / 2 : 0)
        let boxes = widths.map { width -> CGRect in
            defer { x += width + space + (last > 0 ? left / Double(last) : 0) }
            return CGRect(x: x, y: frame.minY, width: width, height: frame.height)
        }
        return strip.line.rightToLeft ? boxes.map { CGRect(x: frame.minX + frame.maxX - $0.maxX, y: $0.minY, width: $0.width, height: $0.height) } : boxes
    }

    private static func strips(_ here: Plan, from top: Double, at stage: PosterStage, with pen: inout PosterPen) {
        var y = here.room.minY + top
        for strip in here.strips {
            let given = given(strip, at: stage), high = strip.height * given
            defer { y += high + 16 * here.unit * given }
            guard given > 0.01, high > 1.5 else { continue }
            var voice = PosterPen(context: pen.context, ink: pen.ink, line: strip.line, time: pen.time, scale: pen.scale, still: pen.still)
            voice.dry = pen.dry
            for (word, box) in zip(strip.words, boxes(strip, in: CGRect(x: here.room.minX, y: y, width: here.room.width, height: high), at: stage)) {
                let sung = stage.ease(from: word.word.start - 0.05, over: 0.14), weight = stripWeights.waiting + (stripWeights.sung - stripWeights.waiting) * sung
                let ratio = box.width / strip.height, cap = word.type.cap
                // Drawn out: as wide as the face goes, and what is then left of the room between the letters.
                var type = word.type.at(weight: weight, width: word.type.width(for: ratio, weight: weight))
                let joined = word.type.plain.map { !$0.letters.allSatisfy { isSquare($0.text) } } ?? false, count = Double(type.letters.count)
                let ink = type.box, size = joined || word.type.plain != nil ? min(1.3 * strip.height / ink.height, box.width / ink.width) : strip.height / cap
                let drawn = joined ? 1 : min(1.22, max(1, box.width / (ink.width * size)))
                let over = max(0, box.width - ink.width * size * drawn), apart = joined || count < 2 ? 0 : min(over / (count - 1), 0.4 * strip.height)
                for i in type.letters.indices { type.letters[i].x += Double(i) * apart / (size * drawn) }
                let wide = ink.width * size * drawn + apart * max(0, count - 1), narrow = drawn * min(1, box.width / max(1, wide))
                let left = box.midX - wide * narrow / drawn / 2 - ink.minX * size * narrow, plain = word.type.plain != nil
                let foot = plain ? box.maxY - ink.maxY * high / ink.height : box.maxY, down = plain ? high / ink.height : high / cap
                type.box.size.width = wide / (size * drawn)
                voice.word(type, word.word, opacity: stage.fades, waiting: 0.45) { PosterPoint(left + $0.x * size * narrow, foot + $0.y * down) }
            }
        }
    }

    // MARK: A break

    /// One letter by itself, or a word that cannot be taken apart.
    struct Fold {
        var word: PosterLine.Word, type: FlowType, form: Form, size: Double, widest: Double, bends: [Bend]
        /// Its own part of the music, 0 low to 1 high, and whether a word begins with it.
        var band: Double, begins: Bool
    }

    private static func folds(_ plan: Plan) -> [[Fold]] {
        var rows: [[Fold]] = []
        for row in plan.rows {
            for reads in [false, true] {
                var folds: [Fold] = []
                for index in row {
                    let cell = plan.cells[index]
                    guard let type = reads ? cell.reading?.type : cell.type else { continue }
                    let form = reads ? (type.plain == nil ? .letters : .whole) : cell.form
                    var texts = form == .letters ? type.text.map { String($0) } : form == .squares ? type.plain!.letters.map(\.text) : [type.text]
                    // (Set from the right, letters that are read from the left begin with their last.)
                    if plan.line.rightToLeft { texts.reverse() }
                    for (k, text) in texts.enumerated() {
                        let one = form == .whole ? type : letter(text), wide = one.wide(weight: 1000, width: 84)
                        folds.append(Fold(word: cell.word, type: one, form: form, size: form == .letters ? max(0.45, one.wide(weight: 850, width: 60) / 0.69) : form == .squares ? 1 : max(1, Double(text.count) * 0.7),
                                          widest: form == .letters ? min(wide, 1.0) : form == .squares ? 1.12 : 1.25 * (one.plain.map { $0.box.width / $0.box.height } ?? 1), bends: form == .letters ? bend(text) : [],
                                          band: (0.31 + 0.618034 * Double(index * 5 + folds.count)).truncatingRemainder(dividingBy: 1), begins: k == 0))
                    }
                }
                if !folds.isEmpty { rows.append(folds) }
            }
        }
        return rows
    }

    /// Letters by themselves, made once whatever word they are in.
    private static var letters: [String: (type: FlowType, bends: [Bend])] = [:]
    private static func known(_ text: String) -> (type: FlowType, bends: [Bend]) {
        let name = (PosterFace.own.map { CTFontCopyPostScriptName($0) as String } ?? "") + " " + text
        if let known = letters[name] { return known }
        let type = FlowType(text), made = (type: type, bends: type.plain == nil ? type.text.map { Bend($0) } : [])
        letters[name] = made
        return made
    }
    private static func letter(_ text: String) -> FlowType { known(text).type }
    private static func bend(_ text: String) -> [Bend] { known(text).bends }

    private static var mass = SwellLayout.Mass()

    /// A letter of a break where it is at the moment. `id`: the same one from frame to frame.
    struct Fall { var id: Int, fold: Fold, box: CGRect, each: Double, weight: Double, opacity: Double, later: Bool }

    /// A row of a break: its letters in order, each with the time it comes in
    /// at the far edge and the time it is pressed flat at the near one. `back`:
    /// it runs the other way, and its letters are in order from its far edge.
    struct Bellows { var folds: [(fold: Fold, later: Bool, comes: Double, leaves: Double, at: Int)], stands: Bool, back: Bool }

    static func bellows(_ before: Plan?, _ after: Plan?, on rest: PosterRest) -> [Bellows] {
        let old = before?.folds ?? after?.folds ?? [], new = after?.folds.flatMap { $0 } ?? []
        guard !old.isEmpty else { return [] }
        let all = old.flatMap { $0 }, known = rest.gives.isFinite, ends = known ? rest.gives - min(2.4, 0.5 * rest.span) : rest.time + 1
        /// Where the word `number` of `folds` begins.
        func word(_ number: Int, _ folds: [Fold]) -> Int { let all = folds.indices.filter { folds[$0].begins }; return all.isEmpty ? 0 : all[number % all.count] }
        // The rows of the line, and up to two more that come and go.
        return (0..<(old.count + max(0, min(2, 4 - old.count)))).map { number in
            let own = number < old.count, back = number == old.count, sings = own ? old[number] : all, first = own ? 0 : word(1 + number, sings), stands = own ? sings.count : min(all.count, 9)
            func sung(_ k: Int) -> Fold { sings[(back ? first + 9_000 * sings.count - 1 - k : first + k) % sings.count] }
            // One in, one out, once there are enough to fill it.
            let each = 0.62 + 0.16 * Double(number % 3), from = rest.takes + 0.8 + 0.2 * Double(number), more = max(0, (sings[0].form == .letters ? 10 : 7) - stands)
            func comings(_ until: Double) -> Int { max(0, Int((until - from) / each) + 1) }
            // Towards the end the next line's letters are the ones that come, from the end of a word on.
            var turns = Int.max
            if known, before != nil, !new.isEmpty {
                turns = comings(ends) - min(new.count, (comings(ends) + 1) / 2)
                while turns < comings(ends), back ? !sung(stands + turns - 1).begins : !sung(stands + turns).begins { turns += 1 }
            }
            let enters = new.isEmpty ? 0 : back ? new.count - 1 : word(own ? number : number + 1, new)
            // (Those long pressed flat are not set again.)
            let gone = max(0, Int((rest.time - 1.2 - from) / each) - more), count = stands + comings(min(ends, rest.time + 1))
            let folds = (min(gone, count)..<count).map { at -> (fold: Fold, later: Bool, comes: Double, leaves: Double, at: Int) in
                let k = at - stands, leaves = at + more < count - stands ? from + Double(at + more) * each : .infinity
                guard k >= 0 else { return (sung(at), before == nil, -.infinity, leaves, at) }
                let fold = k >= turns ? new[(back ? enters + 9_000 * new.count - (k - turns) : enters + k - turns) % new.count] : sung(stands + k)
                return (fold, k >= turns || before == nil, from + Double(k) * each, leaves, at)
            }
            return Bellows(folds: folds, stands: own && before != nil, back: back)
        }
    }

    /// How much of the height row `number` asks for: the line's own rows all
    /// of it, then a second one with them and a third, and after that one of
    /// the two is out now and then.
    private static func asks(_ number: Int, of own: Int, since: Double, span: Double) -> Double {
        guard number >= own else { return 1 }
        let second = number == own, from = second ? 3.2 : 12.0, stays = second ? 22.0 : 17.0, round = 34.0
        guard since > from, span - from > 5 else { return 0 }
        let at = (since - from).truncatingRemainder(dividingBy: round)
        return Easing.smoothstep(at / 1.8) * (1 - Easing.smoothstep((at - stays) / 1.8))
    }

    /// How far the bellows is shut, 0 to 1.
    static func shut(_ rest: PosterRest) -> Double {
        // (With no line before, it is opened first.)
        let opens = rest.before == nil ? 1 - Easing.smoothstep(rest.since / min(1.8, 0.4 * rest.span)) : 0
        guard rest.gives.isFinite else { return opens }
        let x = 1 - min(1, rest.left / min(2.4, 0.55 * rest.span))
        return max(opens, x * x * (0.35 + 0.65 * x))
    }

    /// Every letter of a break; `voice`: the music, low to high.
    static func falls(_ before: Plan?, _ after: Plan?, on rest: PosterRest, voice: (Double) -> Double) -> [Fall] {
        guard let near = before ?? after else { return [] }
        let rows = bellows(before, after, on: rest), own = near.folds.count, begins = Easing.smoothstep(rest.since / min(1.5, 0.6 * rest.span)), down = shut(rest), unit = near.unit
        let stood = before != nil && begins < 1 ? stood(before!, rest) : []
        var room = near.room
        if let before { let given = taken(before, at: still(before, rest)); room.origin.y += given; room.size.height -= given }
        let there = rows.indices.map { asks($0, of: own, since: rest.since, span: rest.span) }
        /// How much of itself a letter has: opening as it comes in, pressed flat as it goes.
        func part(_ comes: Double, _ leaves: Double) -> Double { (comes == -.infinity ? 1 : Easing.smoothstep((rest.time - comes) / 1.1)) * (1 - Easing.smoothstep((rest.time - leaves) / 1.1)) }
        let asked = rows.indices.map { number -> Double in
            // Letters fill any height, characters only as much as they are wide: a row of both is between the two.
            let parts = rows[number].folds.map { (part($0.comes, $0.leaves), $0.fold.form == .letters) }, all = parts.reduce(0) { $0 + $1.0 }
            let letters = all > 0 ? parts.reduce(0) { $0 + ($1.1 ? $1.0 : 0) } / all : 1
            return there[number] * (0.62 + letters * (0.38 + 1.3 * voice(1 - (Double(number) + 0.5) / Double(max(1, rows.count)))))
        }
        let all = asked.reduce(0, +), gaps = SwellLayout.gaps(there).map { $0 * 18 * unit }, height = room.height - gaps.reduce(0, +)
        // The edge it shuts against is the one the next line is pulled open from.
        let right = (after ?? near).line.rightToLeft, edge = right ? room.maxX : room.minX
        var falls: [Fall] = [], y = room.minY
        for (number, row) in rows.enumerated() {
            let tall = height * asked[number] / max(0.001, all)
            y += gaps[number]
            defer { y += tall }
            guard tall > 2 else { continue }
            var here: [(fold: Fold, later: Bool, there: Double, open: Double, at: Int)] = []
            for one in row.folds {
                let there = part(one.comes, one.leaves)
                guard there > 0.004 else { continue }
                here.append((one.fold, one.later, there, 0, one.at))
            }
            guard !here.isEmpty else { continue }
            // A hand goes slowly to and fro along the row and opens what it is at; the music opens each letter besides.
            let hand = 0.5 + 0.40 * sin(rest.since * 0.55 + Double(number) * 2.1 - 0.9)
            var over = 0.0
            let total = here.reduce(0) { $0 + $1.there }
            for k in here.indices {
                let u = (over + here[k].there / 2) / total; over += here[k].there
                here[k].open = 0.42 * exp(-pow((u - hand) / 0.12, 2)) + 1.3 * pow(max(0, voice(here[k].fold.band) - 0.08), 1.2)
            }
            // (Of many letters the flat ones keep enough to be stripes.)
            let flat = 0.07 * max(1, total / 11), weights = here.map { $0.there * $0.fold.size * (flat + $0.open) }
            let most = here.map { $0.there * $0.fold.widest * ($0.fold.form == .letters ? max(tall, 0.3 * room.height) : tall) }
            let first = fill(weights, most: most, in: room.width * 0.9)
            let spaces = here.indices.dropFirst().map { k -> Double in
                let each = min(first[k - 1] / here[k - 1].fold.size, first[k] / here[k].fold.size)
                return ((row.back ? here[k - 1] : here[k]).fold.begins ? min(58 * unit, 18 * unit + 0.9 * each) : min(20 * unit, 3 * unit + 0.13 * each)) * min(here[k - 1].there, here[k].there)
            }
            let taken = spaces.reduce(0, +), widths = fill(weights, most: most, in: max(1, room.width - taken))
            var x = room.midX - (widths.reduce(0, +) + taken) / 2
            for k in here.indices {
                let fold = here[k].fold
                var box = CGRect(x: x, y: y, width: widths[k], height: tall)
                x += widths[k] + (k < spaces.count ? spaces[k] : 0)
                if near.line.rightToLeft != row.back { box.origin.x = room.minX + room.maxX - box.maxX }
                if fold.form != .letters {
                    // A character is as large as its fold lets it be.
                    let ratio = fold.form == .squares ? 1 : fold.widest / 1.25, high = min(box.height, box.width / ratio * 1.2), wide = min(box.width, high * ratio * 1.2)
                    box = CGRect(x: box.midX - wide / 2, y: box.midY - high / 2, width: wide, height: high)
                }
                var each = box.width / fold.size, heavy = weight(each, near)
                if row.stands, number < stood.count, stood[number].indices.contains(here[k].at) {
                    let from = stood[number][here[k].at]
                    box = CGRect(x: from.box.minX + (box.minX - from.box.minX) * begins, y: from.box.minY + (box.minY - from.box.minY) * begins,
                                 width: from.box.width + (box.width - from.box.width) * begins, height: from.box.height + (box.height - from.box.height) * begins)
                    each = from.each + (each - from.each) * begins; heavy = from.weight + (heavy - from.weight) * begins
                }
                box.origin.x = edge + (box.minX - edge) * (1 - down); box.size.width *= 1 - down
                let lit = 0.70 + 0.30 * min(1, here[k].open * 1.6)
                falls.append(Fall(id: number * 10_000 + here[k].at, fold: fold, box: box, each: each * (1 - 0.8 * down), weight: heavy, opacity: (here[k].later ? lit : 1 + (lit - 1) * begins) * min(1, here[k].there * 5) * min(1, asked[number] * 6), later: here[k].later))
            }
        }
        return falls
    }

    /// The line before as its own view has it, for as long as the break lasts.
    private static func still(_ plan: Plan, _ rest: PosterRest) -> PosterStage {
        PosterStage(time: rest.time, line: plan.line, before: nil, after: nil, comes: nil, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: rest.reduceMotion)
    }

    /// The letters of the line before where its words have them, row by row as `folds` are.
    private static func stood(_ plan: Plan, _ rest: PosterRest) -> [[(box: CGRect, each: Double, weight: Double)]] {
        let poses = pose(of: plan, before: nil, after: nil, on: still(plan, rest)), parts = parted(poses, in: plan)
        var rows: [[(box: CGRect, each: Double, weight: Double)]] = []
        for row in plan.rows {
            for reads in [false, true] {
                var out: [(box: CGRect, each: Double, weight: Double)] = []
                for index in row {
                    guard let at = poses.firstIndex(where: { $0.index == index }) else { continue }
                    let cell = plan.cells[index], box = reads ? parts[at].reading ?? .zero : parts[at].word
                    if reads, cell.reading == nil { continue }
                    let size = reads ? cell.reading!.size : cell.size, each = box.width / size, heavy = weight(each, plan) * (reads ? 0.72 : 1)
                    let type = reads ? read(cell.reading!, in: box, plan: plan) : set(cell, in: box, stands: poses[at].stands, plan: plan)
                    if reads ? cell.reading!.type.plain != nil : cell.form == .whole { out.append((PosterType.inked(type.letters), each, heavy)); continue }
                    for letter in plan.line.rightToLeft ? type.letters.reversed() : type.letters {
                        let ink = PosterType.inked([letter])
                        // (Letters fill the row; characters have their own ink.)
                        out.append((!reads && cell.form == .squares ? ink : CGRect(x: ink.minX, y: box.minY, width: ink.width, height: box.height), each, heavy))
                    }
                }
                if !out.isEmpty { rows.append(out) }
            }
        }
        return rows
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        if rest.reduceMotion {
            guard let still = SwellLayout.stands(rest), let plan = before ?? after else { return }
            var quiet = PosterPen(context: pen.context, ink: pen.ink, line: still.line, time: still.time, scale: pen.scale, still: true)
            quiet.context.opacity *= still.opacity; quiet.dry = pen.dry
            return draw(plan, before: nil, after: nil, on: PosterStage(time: still.time, line: still.line, before: nil, after: nil, comes: still.time - 1, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: true), with: &quiet)
        }
        mass.follow(rest, 2.2)
        let mass = mass
        if let before { strips(before, from: 0, at: still(before, rest), with: &pen) }
        guard let near = before ?? after else { return }
        var next = pen
        if let after = rest.after { next = PosterPen(context: pen.context, ink: pen.ink, line: after, time: pen.time, scale: pen.scale, still: pen.still); next.dry = pen.dry }
        for fall in falls(before, after, on: rest, voice: { mass.voice($0) }) where fall.box.width > 0.25 && fall.box.height > 1.5 {
            let coat = fall.later ? next.coat(fall.fold.word, waiting: 1) : pen.coat(fall.fold.word, waiting: 1)
            var type: PosterType
            if let plain = fall.fold.type.plain {
                type = plain
                let ink = plain.box, box = fall.box
                place(&type) { _, p in PosterPoint(box.minX + (p.x - ink.minX) / ink.width * box.width, box.minY + (p.y - ink.minY) / ink.height * box.height) }
            } else { type = pressed(fall.fold.type, fall.fold.bends, size: fall.fold.size, in: fall.box, plan: near, each: fall.each, weight: fall.weight) }
            pen.fill(pen.path(type) { $0 }, .color(fall.later ? coat.sample.rest : coat.sample.sung), fall.opacity)
        }
    }
}
