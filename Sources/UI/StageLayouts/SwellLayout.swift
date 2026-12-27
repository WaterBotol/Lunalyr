import SwiftUI
import simd

/// Swell: the line is one block of type that keeps its outer size. The word
/// being sung takes the room, tall and black, and the others give it up,
/// going flat, wide and thin; from line to line the old rows are pressed out
/// at the top as the new ones open below them.
///
/// What goes with the words gives and takes room by the same rule. A reading
/// flows to fill what its word leaves of the row, beside it, and lies under it
/// while a tall row has no room there. A voice behind the lead is the same
/// block turned a quarter: the lead gives it a strip of its width, and it runs
/// down the side. In a break every letter gives and takes (`rest`).
enum SwellLayout: PosterLayout {
    static let timing = LyricComposition.swell.posterTiming!
    static let restShare = 0.09
    nonisolated static let sets: PosterSets = .all

    // MARK: The line as set

    struct Plan {
        /// How a word may give way. SF Pro flows to any width; the characters
        /// of Chinese, Japanese and Korean stay square and move apart; joined
        /// or stacked writing keeps together as one piece.
        enum Kind { case flows, square, whole }
        struct Word {
            var word: PosterLine.Word, type: FlowType, kind: Kind
            /// Set in the user's own typeface (`PosterOwn`), which has one cut and is stretched.
            var own = false
            /// Pieces that may move apart, and the ink's width in ems at a
            /// middle cut: what it asks of its row at rest.
            var pieces: Int, base: Double
            /// When it starts to take the room and to give it up again, both
            /// a little ahead of the voice, and how quick its springs are.
            var takes: Double, yields: Double, pace: Double
            /// How much further it grows while it is held.
            var held: Double
            /// What each letter is to be moved, in ems, at the narrowest and
            /// at the widest cut: `FlowType` keeps the kerning of its middle
            /// one, with which TA and WA run into each other when narrow.
            var narrow: [Double], wide: [Double]
            /// Its romanisation, which flows to any width whatever the word does.
            var reading: Reading? = nil
            /// In a break, where every letter is a word: how many of its row's spaces lie before it.
            var spaces = 1.0
        }
        /// Capitals in one row, with how far they reach over and under the
        /// baseline and their width in ems at a middle cut.
        struct Reading { var type: FlowType, tops: SIMD2<Double>, base: Double, narrow: [Double], wide: [Double] }
        struct Row {
            var words: Range<Int>
            /// How many rows' height it gains with a word of it being sung.
            var swell: Double
            /// Ems from the baseline to the top and the foot of what is
            /// inked, accents and tails too, for each kind.
            var tops: [Kind: SIMD2<Double>]
            /// Between two words, as a part of the block's width.
            var space: Double, pieces: Int
            /// While the row is tall its readings lie under their words:
            /// beside them there is no room without making the words small.
            var under = false
        }
        /// A voice behind the lead: a block of its own, as long as the lead's
        /// is tall and a strip of its width deep, laid on its side.
        struct Side { var line: PosterLine, words: [Word], rows: [Row], block: CGRect, opens: Double, shuts: Double }
        /// Letters in a row of a break, each of them moved as a word is in a
        /// line; `of`: the line's word each belongs to, `band`: its own part of
        /// the music, 0 low to 1 high.
        struct Bar { var letters: [Word], of: [Int], band: [Double], row: Row }
        var words: [Word], rows: [Row]
        var sides: [Side] = []
        /// For a break: the rows as they stand, and the line word by word.
        var stands: [Bar] = [], bars: [Bar] = []
        var block: CGRect
        var timed: Bool, rightToLeft: Bool
        /// How much wider the sung word is than its own share of the row.
        var room: Double
        /// Its first word, and the soonest the line after it can come on.
        var start: Double, soonest: Double
    }

    /// Between two rows, as a part of the block's height.
    nonisolated static let gap = 0.024
    /// Between the lead and a voice beside it.
    nonisolated static let aside = 0.040
    /// What a reading takes of a tall row's height, and what of that is the gap over it.
    nonisolated static let below = 0.27, clear = 0.05
    private static let waitingWeight = 270.0, sungWeight = 560.0, fullWeight = 1000.0, wholeLineWeight = 720.0

    /// The narrowest and the widest a word may be inked, in ems.
    private static func limits(_ word: Plan.Word, _ weight: Double) -> (low: Double, high: Double) {
        switch word.kind {
        case .flows: return (0.62 * word.type.cap * word.type.wide(weight: weight, width: 30), 1.85 * word.type.cap * word.type.wide(weight: weight, width: 150))
        case .square: return (0.78 * word.base, word.base)
        // (The user's own typeface is stretched further, or its rows would be mostly gaps.)
        case .whole: return word.own ? (0.66 * word.base, 1.75 * word.base) : (0.80 * word.base, 1.25 * word.base)
        }
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        var plan = set(line, in: line.loud ? room.wide : room.block, reading: true)
        plan.stands = plan.rows.map { bar(plan, $0.words, as: $0) }
        plan.bars = bars(plan)
        for answer in line.answers {
            // On its own once the lead has sung its last word, it is given more.
            var voice = line
            voice.words = answer.words; voice.answers = []
            voice.timed = answer.words.count < 2 || answer.words.contains { $0.start > answer.start + 0.01 }
            let alone = answer.start >= (line.words.last?.end ?? 0) - 0.05, deep = plan.block.width * (alone ? 0.27 : 0.19)
            let side = set(voice, in: CGRect(x: 0, y: 0, width: plan.block.height, height: deep), reading: false)
            plan.sides.append(.init(line: voice, words: side.words, rows: side.rows, block: CGRect(x: 0, y: 0, width: plan.block.height, height: side.block.height),
                                    opens: answer.start - 0.24, shuts: answer.end + 0.30))
        }
        return plan
    }

    private static func set(_ line: PosterLine, in area: CGRect, reading: Bool) -> Plan {
        let last = line.words.count - 1
        var words = line.words.enumerated().map { index, word -> Plan.Word in
            let type = FlowType(word.text.uppercased(), tracking: -0.01), pieces = type.plain?.letters.count ?? type.text.count
            let square = type.plain.map { $0.letters.allSatisfy { letter in letter.picture != nil || letter.text.unicodeScalars.allSatisfy(isSquare) } } ?? false
            return Plan.Word(word: word, type: type, kind: type.plain == nil ? .flows : square ? .square : .whole, own: PosterFace.own != nil, pieces: type.plain == nil || square ? max(1, pieces) : 1,
                             base: type.plain.map { Double($0.box.width) } ?? type.cap * type.wide(weight: sungWeight, width: 100),
                             takes: word.start - 0.10 / line.pace(index), yields: index < last ? line.words[index + 1].start - 0.10 / line.pace(index + 1) : line.end + 0.25, pace: line.pace(index),
                             held: 0.22 * min(1, max(0, (word.length - 0.6) / 0.5)), narrow: kerning(type, width: 30), wide: kerning(type, width: 150),
                             reading: reading ? word.reading.map(Self.reading) : nil)
        }
        if !line.timed { for index in words.indices { words[index].held = 0; words[index].yields = .infinity } }
        // Words that come fast move less, or the block would never be still.
        let beat = line.timed && last > 0 ? (line.words[last].start - line.start) / Double(last) : 1
        let calm = 0.6 + 0.4 * min(1, max(0, (beat - 0.14) / 0.16))
        let set = rows(words, timed: line.timed, calm: calm, in: area)
        return Plan(words: words, rows: set.rows, block: set.block, timed: line.timed, rightToLeft: line.rightToLeft, room: 0.95 * calm, start: line.start,
                    soonest: max(line.end - timing.lead, min((line.words.last?.start ?? 0) + 0.18, line.end - 0.06)))
    }

    private static func reading(_ text: String) -> Plan.Reading {
        let type = FlowType(text.uppercased(), tracking: 0.004)
        return .init(type: type, tops: extent(type), base: type.plain.map { Double($0.box.width) } ?? type.cap * type.wide(weight: 400, width: 100),
                     narrow: kerning(type, width: 30), wide: kerning(type, width: 150))
    }
    /// The narrowest and the widest a reading is inked, in ems.
    private static func limits(_ reading: Plan.Reading) -> (low: Double, high: Double) {
        reading.type.plain == nil ? (0.85 * reading.type.cap * reading.type.wide(weight: 420, width: 30), 1.9 * reading.type.cap * reading.type.wide(weight: 420, width: 150))
            : (0.7 * reading.base, 1.4 * reading.base)
    }

    private static func kerning(_ type: FlowType, width: Double) -> [Double] {
        guard type.plain == nil, PosterFace.own == nil else { return [] }
        let ours = type.at(weight: 700, width: width).letters, set = PosterType.set(type.text, PosterFace.flowing(weight: 700, width: width), tracking: -0.01).letters
        guard ours.count == set.count, let first = ours.first, let start = set.first else { return [] }
        let moves = zip(ours, set).map { ($1.x - start.x) - ($0.x - first.x) }
        return moves.contains { abs($0) > 0.002 } ? moves : []
    }

    private static func isSquare(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF, 0x2E80...0x9FFF, 0xA960...0xA97F, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x3FFFF: return true
        default: return false
        }
    }

    /// The words broken into rows. What counts is how the letters come out:
    /// not too narrow in the row that has the room, not too wide in those
    /// that have given it up, and as much between the two as there can be.
    private static func rows(_ words: [Plan.Word], timed: Bool, calm: Double, in room: CGRect) -> (rows: [Plan.Row], block: CGRect) {
        let sizes = words.map { $0.base + 0.25 }, rigid = words.contains { $0.kind != .flows }, reaches = words.map(extent), restWeight = timed ? sungWeight : wholeLineWeight
        var best = (cost: Double.infinity, rows: [Plan.Row](), block: room)
        for count in 1...max(1, min(words.count, 9)) {
            let ranges = PosterRows.share(sizes, count), open = 1 - gap * Double(count - 1)
            var rows = ranges.map { range -> Plan.Row in
                var tops: [Plan.Kind: SIMD2<Double>] = [:]
                for index in range { tops[words[index].kind] = simd_max(tops[words[index].kind] ?? .zero, reaches[index]) }
                let pieces = words[range].reduce(0) { $0 + $1.pieces }, letters = words[range].reduce(0) { $0 + ($1.own && $1.kind == .whole ? $1.type.text.count : $1.pieces) }
                return Plan.Row(words: range, swell: 0, tops: tops, space: max(0.02, 0.42 / Double(max(1, letters))), pieces: pieces)
            }
            // For a row 1 tall: how wide its words are at their narrowest,
            // with one of them sung and with none, and at their widest.
            let fits = rows.indices.map { at -> (sung: Double, rest: Double, wide: Double, rigid: Bool) in
                let row = rows[at]
                @MainActor func narrowest(_ index: Int, _ weight: Double) -> Double { limits(words[index], weight).low / row.tops[words[index].kind]!.sum() }
                let rest = row.words.reduce(0) { $0 + narrowest($1, restWeight) }
                var sung = row.words.map { rest - narrowest($0, restWeight) + narrowest($0, fullWeight) }.max() ?? rest, flat = rest
                var wide = row.words.reduce(0) { $0 + limits(words[$1], waitingWeight).high / row.tops[words[$1].kind]!.sum() }, rigid = words[row.words].contains { $0.kind != .flows }
                let readings = words[row.words].compactMap(\.reading)
                if !readings.isEmpty {
                    let narrow = readings.reduce(0) { $0 + limits($1).low / $1.tops.sum() }
                    // Beside its word, unless that is the smaller for it: a row is never more than about two thirds of the block.
                    let beside = sung + 1.25 * narrow, most = 0.62 * room.height
                    rows[at].under = min(most * (1 - below), room.width / sung) > 1.04 * min(most, room.width / beside)
                    sung = rows[at].under ? sung * (1 - below) : beside; flat += narrow
                    wide += readings.reduce(0) { $0 + limits($1).high / $1.tops.sum() }; rigid = false
                }
                return (sung, flat, wide, rigid)
            }
            let width = rows.map { room.width * (1 - $0.space * Double($0.words.count - 1)) }
            // A row whose words cannot be sung even as tall as at rest makes the block lower.
            var height = room.height
            for index in rows.indices { height = min(height, Double(count) / open * width[index] / (timed ? fits[index].sung : fits[index].rest)) }
            for swell in timed && count > 1 ? [3.1, 2.7, 2.3, 1.9, 1.5, 1.1, 0.8] : [0] {
                let gain = swell * calm, tall = open * height * (1 + gain) / (Double(count) + gain), flat = open * height / (Double(count) + gain)
                var cost = 0.0
                for index in rows.indices {
                    let fit = fits[index], most = min(tall, width[index] / fit.sung), narrow = width[index] / (tall * fit.sung), spread = width[index] / (flat * fit.wide)
                    cost += pow(log(narrow / (timed || fit.rigid ? 1.25 : 2.6)), 2) + 2 * pow(log(max(1, spread / (fit.rigid ? 3 : 0.85))), 2)
                    let part = most / (open * height)
                    rows[index].swell = count == 1 ? 0 : max(0, min(gain, (Double(count) * part - 1) / max(0.05, 1 - part)))
                }
                // Fewer rows are taller ones, the better read ahead.
                cost = cost / Double(count) + pow(1 - height / room.height, 2) + 0.05 * Double(count - 1)
                if timed {
                    // How much of the swell the rows have room for. In one row words can only grow in width, and those that do not flow not at all.
                    let shown = rows.reduce(0) { $0 + $1.swell } / Double(count) / (3.1 * calm)
                    cost += count > 1 ? (rigid ? 1.2 : 0.6) * pow(1 - shown, 2) : words.count > 1 ? (rigid ? 0.8 : 0.12) : 0
                }
                if cost < best.cost { best = (cost, rows, CGRect(x: room.minX, y: room.midY - height / 2, width: room.width, height: height)) }
            }
        }
        return (best.rows, best.block)
    }

    /// From the baseline to the top and to the foot of a word, in ems: a
    /// capital's height, more where it wears an accent or has a tail.
    private static func extent(_ word: Plan.Word) -> SIMD2<Double> {
        guard word.kind == .square, let box = word.type.plain?.box else { return extent(word.type) }
        return SIMD2(max(0.80, -box.minY), max(0.08, box.maxY))
    }
    private static func extent(_ type: FlowType) -> SIMD2<Double> {
        if let box = type.plain?.box { return SIMD2(max(0.5, -box.minY), max(0, box.maxY)) }
        let cap = type.cap
        var reach = SIMD2(cap, 0.0)
        for (weight, width) in [(waitingWeight, 150.0), (fullWeight, 40), (700, 100)] {
            let box = type.at(weight: weight, width: width).box
            // A round letter's overshoot stays outside, as in any type.
            if -box.minY > cap + 0.03 { reach.x = max(reach.x, -box.minY) }
            if box.maxY > 0.03 { reach.y = max(reach.y, box.maxY) }
        }
        return reach
    }

    // MARK: The line at a moment

    /// Where one word is: the row's height, as wide as its ink.
    struct Pose: Equatable {
        var cell: CGRect
        var weight: Double
        /// Points put between its pieces; it is inked `cell.width` less these wide.
        var apart: Double
        var opacity: Double
        /// 0 giving way, 1 having the room.
        var want: Double
        /// Its reading, beside it and under it: while a row grows tall or
        /// goes flat again, the one gives up its room to the other.
        var beside: CGRect? = nil, under: CGRect? = nil
        var readingWeight = 0.0
    }

    /// How much of the room each word asks for. `goes`: when its line does.
    static func wants(_ plan: Plan, goes: Double?, on stage: PosterStage) -> [Double] {
        guard plan.timed else { return [Double](repeating: 0, count: plan.words.count) }
        return wants(plan.words, goes: goes, on: stage)
    }
    private static func wants(_ words: [Plan.Word], goes: Double?, on stage: PosterStage) -> [Double] {
        words.enumerated().map { index, word in
            let yields = index == words.count - 1 ? min(word.yields, goes ?? .infinity) : word.yields
            let grown = word.held > 0 && !stage.reduceMotion ? 1 + word.held * Easing.smoothstep((stage.time - word.word.start) / max(0.5, word.word.length)) : 1
            return stage.spring(from: word.takes, 3.7 * word.pace, 0.74) * grown * (1 - stage.spring(from: yields, 3.5 * word.pace, 0.92))
        }
    }

    /// The rows' heights, a row at rest being 1. A row stays as tall while
    /// one word of it takes over from another.
    static func heights(_ plan: Plan, _ wants: [Double]) -> [Double] { heights(plan.rows, wants) }
    private static func heights(_ rows: [Plan.Row], _ wants: [Double]) -> [Double] {
        rows.map { row in
            let all = wants[row.words].reduce(0, +), most = wants[row.words].max() ?? 0
            return 1 + row.swell * max(0, min(max(1, most), all))
        }
    }
    /// 0 flat to 1 tall, for a row whose readings go under its words.
    private static func tall(_ row: Plan.Row, _ height: Double) -> Double { row.swell < 0.05 ? 1 : Easing.smoothstep(((height - 1) / row.swell - 0.12) / 0.66) }

    /// How much of its strip the lead has given to `side`, 0 to 1.
    static func given(_ side: Plan.Side, on stage: PosterStage) -> Double {
        min(1, max(0, stage.spring(from: side.opens, 2.9, 0.92) * (1 - stage.spring(from: side.shuts, 2.7))))
    }
    /// What the voices beside the lead take of the block's width.
    static func taken(_ plan: Plan?, on stage: PosterStage) -> Double {
        plan?.sides.reduce(0) { $0 + ($1.block.height + aside * plan!.block.height) * given($1, on: stage) } ?? 0
    }

    /// The turn from one line to the next, which both lines' views work out
    /// from the same two plans: how far it is, and where in the block (0 its
    /// top, 1 its foot) the older line ends and the newer begins.
    struct Turn { var done: Double, ends: Double, begins: Double, gapsOlder: Double, gapsNewer: Double }

    static func turn(_ older: Plan, _ newer: Plan, at moment: Double, on stage: PosterStage) -> Turn {
        // Late, or with hardly a line before the next one, it is quicker.
        let hertz = max(1.9, 0.5 / max(0.12, newer.start + 0.1 - moment), 1.06 / max(0.2, newer.soonest - moment))
        let done = stage.spring(from: moment, hertz)
        let gapsOlder = min(1, 2 * (1 - done)), gapsNewer = min(1, 2 * done)
        let old = gap * Double(older.rows.count - 1) * gapsOlder, new = gap * Double(newer.rows.count - 1) * gapsNewer, between = gap * min(gapsOlder, gapsNewer)
        let a = (1 - done) * heights(older, wants(older, goes: moment, on: stage)).reduce(0, +), b = done * heights(newer, wants(newer, goes: nil, on: stage)).reduce(0, +)
        let ends = (1 - old - new - between) * a / max(1e-9, a + b) + old
        return Turn(done: done, ends: ends, begins: ends + between, gapsOlder: gapsOlder, gapsNewer: gapsNewer)
    }

    /// The block with the voices beside the lead, between two lines the one on its way to the other's.
    private static func whole(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage) -> CGRect {
        var block = here.block
        if let before, let comes = stage.comes { block = blend(before.block, here.block, turn(before, here, at: comes, on: stage).done) }
        if let after, let goes = stage.goes { block = blend(block, after.block, turn(here, after, at: goes, on: stage).done) }
        // With no line before it, it rises from its foot, a moment ahead of its first word (a break ends down there).
        if stage.comes == nil {
            let up = stage.ease(from: here.start - 0.12, over: 0.21)
            block = CGRect(x: block.minX, y: block.maxY - block.height * up, width: block.width, height: block.height * up)
        }
        return block
    }

    /// Every word of `here` at the stage's moment.
    static func poses(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage) -> [Pose] {
        let wants = wants(here, goes: stage.goes, on: stage), heights = heights(here, wants), all = heights.reduce(0, +), joints = Double(here.rows.count - 1)
        var block = whole(here, before: before, after: after, on: stage), from = 0.0, to = 1.0, gaps = 1.0, part = 1.0
        if let before, let comes = stage.comes {
            let turn = turn(before, here, at: comes, on: stage)
            from = turn.begins; gaps = turn.gapsNewer; part = turn.done
        } else if stage.comes == nil { part = stage.ease(from: here.start - 0.12, over: 0.04) }
        if let after, let goes = stage.goes {
            let turn = turn(here, after, at: goes, on: stage)
            to = max(from, turn.ends); gaps = min(gaps, turn.gapsOlder); part *= 1 - turn.done
        }
        // (A line from the right begins there: the other voice is at its left.)
        let given = min(block.width * 0.6, taken(before, on: stage) + taken(here, on: stage) + taken(after, on: stage))
        if here.rightToLeft { block.origin.x += given }
        block.size.width -= given
        let gap = min(Self.gap * gaps, joints > 0 ? (to - from) / joints * 0.5 : 0), free = to - from - gap * joints
        let own = (1 - Self.gap * joints) * here.block.height / all, margin = stage.tiles ? 0.08 : 0.0
        let opacity = Easing.smoothstep(part / 0.5) * stage.fades
        var poses = [Pose](repeating: Pose(cell: .zero, weight: 0, apart: 0, opacity: 0, want: 0), count: here.words.count), top = from
        for (row, height) in zip(here.rows, heights) {
            let tall = free * height / all * block.height, y = block.minY + top * block.height
            top += free * height / all + gap
            // On its own the row's type keeps to what the face can do; being pressed out, it is pressed flat.
            let resting = max(tall, own * height)
            place(row, of: here.words, timed: here.timed, turned: here.rightToLeft, room: here.room, wants, in: CGRect(x: block.minX, y: y, width: block.width, height: tall), resting: resting, tall: Self.tall(row, height), margin: margin, opacity: opacity, stage, &poses)
        }
        return poses
    }

    /// The words of the voice `side` as they stand in its own block, which lies
    /// on its side at `at`: the row nearest the lead is its last one.
    static func poses(_ side: Plan.Side, on stage: PosterStage) -> [Pose] {
        let timed = side.line.timed, wants = timed ? wants(side.words, goes: nil, on: stage) : [Double](repeating: 0, count: side.words.count)
        let heights = heights(side.rows, wants), all = heights.reduce(0, +), joints = Double(side.rows.count - 1), free = side.block.height - gap * 2 * side.block.height * joints
        var poses = [Pose](repeating: Pose(cell: .zero, weight: 0, apart: 0, opacity: 0, want: 0), count: side.words.count), y = side.block.minY
        for (row, height) in zip(side.rows, heights) {
            let tall = free * height / all
            place(row, of: side.words, timed: timed, turned: false, room: 0.7, wants, in: CGRect(x: 0, y: y, width: side.block.width, height: tall), resting: tall, tall: 0, margin: 0, opacity: 1, stage, &poses)
            y += tall + gap * 2 * side.block.height
        }
        return poses
    }

    /// One row's words side by side, filling it from edge to edge: each as
    /// wide as its share, within what its letters can take, and what is then
    /// left over goes evenly between the letters, as far as that is read well.
    /// `tall`: how far a row whose readings go under its words has them there.
    private static func place(_ row: Plan.Row, of words: [Plan.Word], timed: Bool, turned: Bool, room: Double, _ wants: [Double], in frame: CGRect, resting: Double, tall: Double, margin: Double, opacity: Double, _ stage: PosterStage, _ poses: inout [Pose]) {
        let below = row.under ? tall : 0, between = 0.6 * row.space * frame.width * (1 - below)
        /// The part of the row's height a word is left with.
        func part(_ word: Plan.Word) -> Double { word.reading == nil ? 1 : 1 - Self.below * below }
        var lows: [Double] = [], highs: [Double] = [], shares: [Double] = [], weights: [Double] = [], spaces = 0.0
        var own: [Double] = [], reads: [(low: Double, high: Double, share: Double)] = []
        for index in row.words {
            let word = words[index], want = min(1, max(0, wants[index])), tall = (row.tops[word.kind]!.sum() + 2 * margin) / part(word)
            let sung = stage.ease(from: word.word.start - 0.05, over: 0.09)
            let past = waitingWeight + (sungWeight - waitingWeight) * sung * (1 - want), weight = timed ? past + (fullWeight - past) * want : wholeLineWeight
            var limit = limits(word, weight)
            // A letter by itself is no bar across the block.
            if row.pieces == 1, word.kind == .flows, word.reading == nil { limit.high = word.type.cap * word.type.wide(weight: weight, width: 100) }
            let unit = frame.height / tall, open = word.kind == .flows ? resting / tall : unit
            weights.append(weight); shares.append((word.base + 0.06) * (1 + room * wants[index]))
            lows.append((limit.low + 2 * margin) * unit); highs.append((limit.high + 2 * margin) * open)
            own.append(highs[highs.count - 1])
            var read = (low: 0.0, high: 0.0, share: 0.0)
            if let reading = word.reading, below < 1 {
                let limit = limits(reading), size = (1 - below) / reading.tops.sum()
                read = (limit.low * size * frame.height + between, limit.high * size * resting + between, (1 - below) * reading.base * 0.9)
                lows[lows.count - 1] += read.low; highs[highs.count - 1] += read.high; shares[shares.count - 1] += read.share
            }
            reads.append(read)
            if index > row.words.lowerBound { spaces += space(words, index, row, frame.width, unit, tiled: margin > 0) }
        }
        let free = frame.width - spaces
        var widths = highs, apart = 0.0, x = 0.0
        let least = lows.reduce(0, +), most = highs.reduce(0, +)
        if most <= free {
            // Further apart than this, characters are read down the block,
            // not along it: the row stands in the middle instead.
            if row.pieces > 1 { apart = min((free - most) / Double(row.pieces - 1), (row.tops[.whole] == nil ? 0.75 : words[row.words.lowerBound].own ? 0.05 : 0.35) * most / Double(row.pieces)) }
            x = (free - most - apart * Double(row.pieces - 1)) / 2
        }
        else if least >= free { widths = lows.map { $0 * free / least } }
        else {
            // As near their shares as their limits let them be.
            var low = 0.0, high = highs.indices.map { highs[$0] / shares[$0] }.max() ?? 0
            for _ in 0..<40 { let middle = (low + high) / 2; if shares.indices.reduce(0, { $0 + min(highs[$1], max(lows[$1], middle * shares[$1])) }) < free { low = middle } else { high = middle } }
            widths = shares.indices.map { min(highs[$0], max(lows[$0], high * shares[$0])) }
        }
        for (place, index) in row.words.enumerated() {
            let word = words[index], read = reads[place]
            if place > 0 { x += space(words, index, row, frame.width, frame.height / ((row.tops[word.kind]!.sum() + 2 * margin) / part(word)), tiled: margin > 0) + apart }
            // Characters have what they can fill, and their reading the rest; letters share.
            var beside = 0.0
            if read.high > 0 {
                let mine = word.kind == .flows ? widths[place] * (shares[place] - read.share) / max(1e-9, shares[place]) : own[place]
                beside = min(widths[place] - max(1, lows[place] - read.low) * min(1, widths[place] / lows[place]), min(read.high, max(read.low * min(1, widths[place] / lows[place]), widths[place] - mine)))
            }
            let width = widths[place] - beside + apart * Double(word.pieces - 1), whole = width + beside
            func across(_ from: Double, _ wide: Double) -> Double { turned ? frame.maxX - from - wide : frame.minX + from }
            var pose = Pose(cell: CGRect(x: across(x, width), y: frame.minY, width: width, height: frame.height * part(word)), weight: weights[place], apart: apart, opacity: opacity, want: wants[index])
            if word.reading != nil {
                let gap = min(between, beside * 0.5), high = frame.height * (Self.below - clear) * below
                if beside > 0 { pose.beside = CGRect(x: across(x + width + gap, beside - gap), y: frame.minY, width: beside - gap, height: frame.height) }
                if high > 0 { pose.under = CGRect(x: across(x, whole), y: frame.maxY - high, width: whole, height: high) }
                pose.readingWeight = timed ? weights[place] * 0.62 + 90 : 430
            }
            poses[index] = pose
            x += whole
        }
    }

    /// Between the word at `index` and the one before it. Where a script has
    /// no spaces there is only what lies between two characters; tiles stand
    /// as close side by side as above each other.
    private static func space(_ words: [Plan.Word], _ index: Int, _ row: Plan.Row, _ width: Double, _ unit: Double, tiled: Bool) -> Double {
        let pair = words[(index - 1)...index]
        return pair.allSatisfy({ $0.kind == .square && $0.reading == nil && LyricRuns.writtenWithoutSpaces($0.word.text) }) ? 0.10 * unit : tiled ? 0.017 * width : row.space * words[index].spaces * width
    }

    private static func blend(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
        CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t, width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
    }

    /// The letters of `type` that fill `inked` by `height` (`tops`: how far they
    /// reach over and under the baseline), and how much they are then still
    /// stretched, across and down.
    private static func fitted(_ type: FlowType, _ narrow: [Double], _ wide: [Double], weight: Double, inked: Double, height: Double, tops: SIMD2<Double>, margin: Double = 0) -> (type: PosterType, x: Double, y: Double) {
        let y = height / (tops.sum() + 2 * margin), width = type.plain == nil ? type.width(for: (inked / y - 2 * margin) / type.cap, weight: weight) : 100
        var set = type.at(weight: weight, width: width)
        let kerns = width < 100 ? narrow : wide, share = width < 100 ? (100 - width) / 70 : (width - 100) / 50
        if kerns.count == set.letters.count {
            for letter in kerns.indices { set.letters[letter].x += kerns[letter] * share }
            set.box = PosterType.inked(set.letters)
        }
        return (set, inked / (set.box.width + 2 * margin), y)
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let margin = stage.tiles ? 0.08 : 0.0
        let poses = poses(here, before: before, after: after, on: stage)
        for row in here.rows {
            for index in row.words {
                let pose = poses[index], word = here.words[index], reach = row.tops[word.kind]!, inked = pose.cell.width - pose.apart * Double(word.pieces - 1)
                guard pose.opacity > 0.004, pose.cell.height > 1.5, inked > 1 else { continue }
                let waiting = word.kind == .flows && here.timed ? 0.62 : 0.42
                var (type, x, y) = fitted(word.type, word.narrow, word.wide, weight: pose.weight, inked: inked, height: pose.cell.height, tops: reach, margin: margin)
                let foot = pose.cell.maxY - (reach.y + margin) * y
                if pose.apart > 0, word.pieces > 1 {
                    for letter in type.letters.indices { type.letters[letter].x += Double(letter) * pose.apart / x }
                    type.box.size.width += Double(word.pieces - 1) * pose.apart / x
                }
                let left = pose.cell.minX + margin * x - type.box.minX * x
                pen.word(type, word.word, opacity: pose.opacity, waiting: waiting) { PosterPoint(left + $0.x * x, foot + $0.y * y) }
                guard let reading = word.reading else { continue }
                let there = simd_clamp((pose.beside?.width ?? 0) / max(1, 0.5 * pose.cell.height), 0, 1)
                for (cell, seen) in [(pose.beside, row.under ? Easing.smoothstep(there) : 1), (pose.under, 1)] {
                    guard let cell, cell.height > 1.5, cell.width > 2 else { continue }
                    let (type, x, y) = fitted(reading.type, reading.narrow, reading.wide, weight: pose.readingWeight, inked: cell.width, height: cell.height, tops: reading.tops, margin: margin)
                    let foot = cell.maxY - (reading.tops.y + margin) * y, left = cell.minX + margin * x - type.box.minX * x
                    pen.word(type, word.word, opacity: pose.opacity * seen, waiting: 0.62) { PosterPoint(left + $0.x * x, foot + $0.y * y) }
                }
            }
        }
        sides(here, before: before, after: after, on: stage, with: &pen)
    }

    /// The voices beside the lead, each a block on its side that reads down.
    private static func sides(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.sides.isEmpty else { return }
        let block = whole(here, before: before, after: after, on: stage), margin = pen.tiles ? 0.08 : 0.0
        var across = here.rightToLeft ? block.minX : block.maxX
        // The newest is nearest the lead.
        for side in here.sides {
            let given = given(side, on: stage), deep = side.block.height * given, space = aside * here.block.height * given
            defer { across += here.rightToLeft ? deep + space : -(deep + space) }
            guard given > 0.01 else { continue }
            let left = here.rightToLeft ? across : across - deep, long = block.height / side.block.width, high = deep / side.block.height
            var voice = PosterPen(context: pen.context, ink: pen.ink, line: side.line, time: pen.time, scale: pen.scale, tiles: pen.tiles, still: pen.still)
            voice.dry = pen.dry
            for (index, pose) in poses(side, on: stage).enumerated() {
                let word = side.words[index], reach = side.rows.first { $0.words.contains(index) }!.tops[word.kind]!, inked = pose.cell.width - pose.apart * Double(word.pieces - 1)
                guard inked > 1 else { continue }
                var (type, x, y) = fitted(word.type, word.narrow, word.wide, weight: pose.weight, inked: inked, height: pose.cell.height, tops: reach, margin: margin)
                if pose.apart > 0, word.pieces > 1 {
                    for letter in type.letters.indices { type.letters[letter].x += Double(letter) * pose.apart / x }
                    type.box.size.width += Double(word.pieces - 1) * pose.apart / x
                }
                let from = pose.cell.minX + margin * x - type.box.minX * x, foot = pose.cell.maxY - (reach.y + margin) * y
                voice.word(type, word.word, opacity: stage.fades, waiting: 0.42) { point in
                    // A quarter turned: along the row is down the block, and up is away from the lead.
                    PosterPoint(left + (side.block.height - (foot + point.y * y)) * high, block.minY + (from + point.x * x) * long)
                }
            }
        }
    }

    // MARK: A break

    /// The letters of `words` in one row, their readings' among them, set out
    /// as the row stands (`as`), or as close as a word of the break is.
    private static func bar(_ plan: Plan, _ words: Range<Int>, as stands: Plan.Row? = nil) -> Plan.Bar {
        var letters: [Plan.Word] = [], of: [Int] = [], band: [Double] = []
        func add(_ type: FlowType, _ kind: Plan.Kind, _ owner: Plan.Word, _ spaces: Double) {
            var texts = kind == .whole ? [type.text] : type.plain?.letters.map(\.text) ?? type.text.map { String($0) }
            // (Set from the right, letters that are read from the left begin with their last.)
            if plan.rightToLeft { texts.reverse() }
            for (index, text) in texts.enumerated() {
                let one = kind == .whole ? type : letter(text)
                letters.append(Plan.Word(word: owner.word, type: one, kind: kind, own: owner.own, pieces: 1, base: one.plain.map { Double($0.box.width) } ?? one.cap * one.wide(weight: sungWeight, width: 100),
                                         takes: 0, yields: .infinity, pace: 1, held: 0, narrow: [], wide: [], spaces: index == 0 ? spaces : 1))
                of.append(owner.word.id)
                // Every letter has a band of its own, its neighbours' far from it.
                band.append((0.31 + 0.618034 * Double(owner.word.id * 5 + band.count)).truncatingRemainder(dividingBy: 1))
            }
        }
        let close = 0.010
        for index in words {
            let word = plan.words[index], apart = stands.map { max(1, $0.space / close) } ?? 5
            add(word.type, word.kind, word, index == words.lowerBound ? 1 : apart)
            if let reading = word.reading { add(reading.type, reading.type.plain == nil ? .flows : .whole, word, stands == nil ? 4 : 0.6 * apart) }
        }
        var tops: [Plan.Kind: SIMD2<Double>] = [:]
        for letter in letters { tops[letter.kind] = simd_max(tops[letter.kind] ?? .zero, extent(letter)) }
        return Plan.Bar(letters: letters, of: of, band: band, row: Plan.Row(words: letters.indices, swell: 0, tops: tops, space: close, pieces: letters.count))
    }

    /// The line word by word, a short one with the next.
    private static func bars(_ plan: Plan) -> [Plan.Bar] {
        var bars: [Plan.Bar] = [], from = 0
        func size(_ words: Range<Int>) -> Int { plan.words[words].reduce(0) { $0 + ($1.kind == .flows ? $1.type.text.count : 2 * $1.pieces) } }
        for end in plan.words.indices.map({ $0 + 1 }) where size(from..<end) >= 4 || end == plan.words.count {
            if end == plan.words.count, size(from..<end) < 3, let last = bars.popLast() { from = last.of.min() ?? from }
            bars.append(bar(plan, from..<end)); from = end
        }
        return bars
    }

    /// A letter by itself, made once whatever word it is in.
    private static func letter(_ text: String) -> FlowType {
        let name = (PosterFace.own.map { CTFontCopyPostScriptName($0) as String } ?? "") + " " + text
        if let known = letters[name] { return known }
        let made = FlowType(text)
        letters[name] = made
        return made
    }
    private static var letters: [String: FlowType] = [:]

    /// The music with a weight on it: each band moves a mass on a spring, so
    /// that a block of type as large as the stage swings with a beat and does
    /// not twitch at it. After a jump in the song it begins anew.
    struct Mass {
        private var place = [Double](repeating: 0, count: PosterRest.bandCount), speed = [Double](repeating: 0, count: PosterRest.bandCount)
        private var time = -Double.infinity, takes = 0.0

        /// `hertz`: how light the masses are. The same moment twice changes
        /// nothing, nor does one just past: a second display draws a little behind the first.
        mutating func follow(_ rest: PosterRest, _ hertz: Double) {
            let step = rest.time - time
            guard step > 0 || step < -0.1 || takes != rest.takes else { return }
            let last = Double(place.count - 1), sprung = step > 0 && step < 0.25 && takes == rest.takes, w = 2 * .pi * hertz, fade = exp(-w * step)
            for i in place.indices {
                let goal = rest.voice(Double(i) / last)
                guard sprung else { place[i] = goal; speed[i] = 0; continue }
                let off = place[i] - goal, push = speed[i] + w * off
                place[i] = goal + (off + push * step) * fade
                speed[i] = (speed[i] - w * push * step) * fade
            }
            time = rest.time; takes = rest.takes
        }
        func voice(_ slot: Double) -> Double {
            let at = min(1, max(0, slot)) * Double(place.count - 1), i = min(place.count - 2, Int(at))
            return place[i] + (place[i + 1] - place[i]) * (at - Double(i))
        }
    }
    private static var mass = Mass()

    /// A row on its way through a break: it opens at the block's foot at
    /// `comes` and is pressed out at its top from `leaves`.
    struct Rolling { var bar: Plan.Bar, later: Bool, comes: Double, leaves: Double, stands: Int? }

    /// The rows of a break, from the first to the last: those of the line
    /// before as they stand, its words one after another, and towards the end
    /// the next line's.
    static func belt(_ before: Plan?, _ after: Plan?, on rest: PosterRest) -> [Rolling] {
        var rows = (before?.stands ?? []).enumerated().map { Rolling(bar: $1, later: false, comes: -.infinity, leaves: .infinity, stands: $0) }
        let old = before?.bars ?? after?.bars ?? [], new = after?.bars ?? []
        guard !old.isEmpty else { return rows }
        // One after another, never quite as long; the last has time to open before the block goes down.
        let first = rest.takes + (rows.isEmpty ? 0 : 0.5), last = rest.gives - max(2.6, 0.3 * min(12, rest.span)), waits = [2.3, 2.9, 2.0, 2.6, 3.2]
        var comes: [Double] = [], at = first
        // (Only as many as there have been by now, where the end is not known.)
        while at < min(last, rest.gives.isFinite ? .infinity : rest.time + 1), comes.count < 4000 { comes.append(at); at += rows.isEmpty && comes.count < 3 ? 0.45 : waits[(comes.count - 1) % waits.count] }
        if comes.isEmpty, rows.isEmpty { comes = [first] }
        let later = before == nil || !rest.gives.isFinite ? 0 : min(new.count, Int((Double(comes.count) * 0.5).rounded(.up))), stood = rows.count
        for (index, time) in comes.enumerated() {
            let from = index - (comes.count - later)
            rows.append(Rolling(bar: from >= 0 ? new[from] : old[index % old.count], later: from >= 0 || before == nil, comes: time, leaves: .infinity, stands: nil))
        }
        // How many stand at a time goes up and down over the minutes.
        let many = [3, 4, 4, 5, 4, 3, 3, 4, 5, 5, 4, 3, 2, 3]
        var left = 0
        for index in comes.indices {
            let now = stood + index, room = many[index % many.count]
            while now + 1 - left > max(room, stood - index) { rows[left].leaves = comes[index]; left += 1 }
        }
        return rows
    }

    /// One letter of a break, where it is at the moment. `id`: the same one from frame to frame.
    struct Fold { var id: Int, letter: Plan.Word, reach: SIMD2<Double>, cell: CGRect, weight: Double, opacity: Double, later: Bool }

    /// How far the block of a break is pressed down to its foot, from where the next line rises.
    static func pressed(_ rest: PosterRest) -> Double {
        guard rest.gives.isFinite else { return 0 }
        let x = 1 - min(1, rest.left / min(2.4, 0.55 * rest.span))
        return x * x * (0.35 + 0.65 * x)
    }

    /// Every letter of a break; `voice`: the music, low to high.
    static func folds(_ before: Plan?, _ after: Plan?, on rest: PosterRest, voice: (Double) -> Double) -> [Fold] {
        guard let near = before ?? after else { return [] }
        let belt = belt(before, after, on: rest), since = rest.since, down = pressed(rest)
        let wide = rest.room.block, starts = before?.block ?? CGRect(x: wide.minX, y: wide.maxY, width: wide.width, height: 0)
        // From the line's own block to the whole room's, and to the next line's.
        var block = blend(starts, wide, Easing.smoothstep(since / min(1.8, 0.5 * rest.span)))
        if let after, rest.gives.isFinite { block = blend(block, after.block, Easing.smoothstep(1 - rest.left / min(2.8, 0.6 * rest.span))) }
        // (A voice that was still beside the lead goes as it would have gone.)
        if let before, !before.sides.isEmpty {
            let given = taken(before, on: still(before, rest))
            if before.rightToLeft { block.origin.x += given }
            block.size.width -= given
        }
        let opens = 1.5, begins = Easing.smoothstep(since / min(1.6, 0.6 * rest.span))
        // How much of itself each row has, and what it takes for being new and for what is played.
        var heights: [Double] = [], there: [Double] = [], stood: [Double] = []
        let stage = before.map { still($0, rest) }, poses = before.map { Self.poses($0, before: nil, after: nil, on: stage!) }
        if let before, let stage { stood = Self.heights(before, wants(before, goes: nil, on: stage)) }
        for row in belt {
            let come = row.stands != nil ? 1 : Easing.smoothstep((rest.time - row.comes) / opens), go = 1 - Easing.smoothstep((rest.time - row.leaves) / opens)
            there.append(come * go)
        }
        let shown = belt.indices.filter { there[$0] > 0.0005 }
        let standing = there.reduce(0, +)
        var over = 0.0
        for index in belt.indices {
            guard there[index] > 0.0005 else { heights.append(0); continue }
            let row = belt[index], age = rest.time - (row.stands != nil ? rest.takes : row.comes)
            // Low at the foot, high at the top: a row goes through the music as it rises.
            let up = (over + there[index] / 2) / max(0.001, standing); over += there[index]
            let new = row.stands != nil ? 0 : 1 - Easing.smoothstep((age - 1.2) / 2.6), plays = voice(0.95 * (1 - up))
            heights.append(there[index] * mix(row.stands.map { stood[$0] } ?? 1, 1 + 1.4 * new + 2.1 * plays, begins))
        }
        let all = heights.reduce(0, +), gaps = Self.gaps(there).map { $0 * Self.gap * block.height }, free = block.height - gaps.reduce(0, +)
        var folds: [Fold] = [], y = 0.0
        for index in shown {
            let row = belt[index], tall = free * heights[index] / max(0.001, all), bar = row.bar
            y += gaps[index]
            let wants = bar.band.map { band in begins * min(1.25, max(0, (voice(band) - 0.12) * 1.55)) }
            var set = [Pose](repeating: Pose(cell: .zero, weight: 0, apart: 0, opacity: 0, want: 0), count: bar.letters.count)
            let stage = still(near, rest, played: true)
            place(bar.row, of: bar.letters, timed: true, turned: near.rightToLeft, room: 2.6, wants, in: CGRect(x: block.minX, y: block.minY + y, width: block.width, height: tall), resting: max(tall, 0.10 * block.height), tall: 0, margin: 0, opacity: 1, stage, &set)
            let from = row.stands.flatMap { at in begins < 1 ? before.map { inks($0, at, poses!) } : nil }
            for (place, pose) in set.enumerated() {
                var cell = pose.cell, weight = pose.weight
                if let from, from.indices.contains(place) { cell = blend(from[place].cell, cell, begins); weight = mix(from[place].weight, weight, begins); cell.origin.y = block.minY + y; cell.size.height = tall }
                // Pressed down, everything keeps its place in the block.
                cell.origin.y = block.maxY - (block.maxY - cell.minY) * (1 - down); cell.size.height *= 1 - down
                let lit = 0.70 + 0.30 * min(1, wants[place])
                folds.append(Fold(id: index * 1000 + place, letter: bar.letters[place], reach: bar.row.tops[bar.letters[place].kind]!, cell: cell, weight: weight, opacity: (row.later ? lit : mix(1, lit, begins)) * min(1, there[index] * 6), later: row.later))
            }
            y += tall
        }
        return folds
    }

    /// The gap over each of some rows of which so much is there, 0 to 1, as
    /// parts of a whole one: none over the first, and none about one that is gone.
    static func gaps(_ there: [Double]) -> [Double] {
        var over = 0.0
        return there.map { part in defer { over += part }; return min(1, over, part) }
    }

    /// The line before as its own view has it, for as long as the break lasts.
    private static func still(_ plan: Plan, _ rest: PosterRest, played: Bool = false) -> PosterStage {
        // (Its letters are thin where nothing plays them, as those of words still to come are.)
        return PosterStage(time: played ? -1e6 : rest.time, line: rest.before ?? rest.after!, before: nil, after: nil, comes: nil, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: rest.reduceMotion)
    }

    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    /// The letters of a row as its words have them.
    private static func inks(_ plan: Plan, _ row: Int, _ poses: [Pose]) -> [(cell: CGRect, weight: Double)] {
        var out: [(cell: CGRect, weight: Double)] = []
        for index in plan.rows[row].words {
            let word = plan.words[index], pose = poses[index], inked = pose.cell.width - pose.apart * Double(word.pieces - 1)
            func add(_ type: PosterType, _ x: Double, _ cell: CGRect, _ weight: Double, apart: Double, whole: Bool) {
                if whole { out.append((cell, weight)); return }
                let letters = Array(type.letters.enumerated())
                for (place, letter) in plan.rightToLeft ? letters.reversed() : letters {
                    let box = PosterType.inked([letter]), left = cell.minX + (box.minX - type.box.minX) * x + Double(place) * apart
                    out.append((CGRect(x: left, y: cell.minY, width: box.width * x, height: cell.height), weight))
                }
            }
            let (type, x, _) = fitted(word.type, word.narrow, word.wide, weight: pose.weight, inked: max(1, inked), height: max(1, pose.cell.height), tops: plan.rows[row].tops[word.kind]!)
            add(type, x, pose.cell, pose.weight, apart: pose.apart, whole: word.kind == .whole)
            if let reading = word.reading {
                let cell = pose.beside ?? CGRect(x: pose.cell.maxX, y: pose.cell.minY, width: 1, height: pose.cell.height)
                let (type, x, _) = fitted(reading.type, reading.narrow, reading.wide, weight: pose.readingWeight, inked: cell.width, height: cell.height, tops: reading.tops)
                add(type, x, cell, pose.readingWeight, apart: 0, whole: reading.type.plain != nil)
            }
        }
        return out
    }

    /// Under Reduce Motion the line before stands as it stood, goes back to half
    /// its strength and is gone when the next one comes; with none before it, the next one waits.
    static func stands(_ rest: PosterRest) -> (line: PosterLine, time: Double, opacity: Double)? {
        guard let line = rest.before ?? rest.after else { return nil }
        let goes = rest.gives.isFinite ? Easing.smoothstep(rest.left / min(1.4, 0.5 * rest.span)) : 1, since = Easing.smoothstep(rest.since / 2.4)
        let time = rest.before == nil ? line.start - 1 : line.timed ? (line.words.last?.start ?? 0) + 0.01 : max(rest.time, line.start + 1)
        // (A line of words has its own view fade away meanwhile; one timed as one is gone at once.)
        let there = line.timed ? Easing.smoothstep(rest.since / WallpaperMotion.lineExit) : 1
        return (line, time, goes * (rest.before == nil ? 0.5 * since : (1 - 0.5 * since) * there))
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        if rest.reduceMotion {
            guard let still = stands(rest), let plan = before ?? after else { return }
            var quiet = PosterPen(context: pen.context, ink: pen.ink, line: still.line, time: still.time, scale: pen.scale, still: true)
            quiet.context.opacity *= still.opacity; quiet.dry = pen.dry
            return draw(plan, before: nil, after: nil, on: PosterStage(time: still.time, line: still.line, before: nil, after: nil, comes: still.time - 1, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: true), with: &quiet)
        }
        mass.follow(rest, 2.4)
        let mass = mass
        var next = pen
        if let before { sides(before, before: nil, after: nil, on: still(before, rest), with: &pen) }
        if let after = rest.after { next = PosterPen(context: pen.context, ink: pen.ink, line: after, time: pen.time, scale: pen.scale, still: pen.still); next.dry = pen.dry }
        for fold in folds(before, after, on: rest, voice: { mass.voice($0) }) {
            guard fold.cell.height > 1.2, fold.cell.width > 0.8 else { continue }
            let (type, x, y) = fitted(fold.letter.type, [], [], weight: fold.weight, inked: fold.cell.width, height: fold.cell.height, tops: fold.reach)
            let foot = fold.cell.maxY - fold.reach.y * y, left = fold.cell.minX - type.box.minX * x
            let coat = fold.later ? next.coat(fold.letter.word, waiting: 1) : pen.coat(fold.letter.word, waiting: 1)
            func put(_ p: PosterPoint) -> PosterPoint { PosterPoint(left + p.x * x, foot + p.y * y) }
            pen.fill(pen.path(type, put), .color(fold.later ? coat.sample.rest : coat.sample.sung), fold.opacity)
        }
    }
}
