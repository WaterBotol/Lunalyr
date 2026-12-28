import SwiftUI
import simd

/// Corner: a room made of nothing but type. The words lie on the floor,
/// slide to the wall as their time comes and fold up it, bent round the
/// corner where the two walls meet; what has been sung goes on up the wall.
/// At its end the line gathers in the corner as one block, and the next one
/// pushes it up and out.
///
/// The corner parts what goes with the words. A reading is what its word
/// turns into on the way round: the word stands on the one wall up to the
/// edge, and goes on from there on the other as it is said. The voices
/// behind the lead have a wall to themselves: for as long as they sing the
/// lead keeps to the left one, and they come in on the right, along the wall
/// and not up from the floor, in thin type. Where nobody sings the type runs
/// on by itself, in over the floor and up the walls (`Belt`).
///
/// The type lies on one long strip: `u` along it, from the corner (left is
/// less), `v` up it from the foot of the walls; what is below 0 lies on the
/// floor. Its measure is 1 wide. Each face of the room is flat, so a straight
/// edge stays straight on it: an outline is cut where it crosses an edge of
/// the room, and beyond that only its points are moved.
enum CornerLayout: PosterLayout {
    static let timing = LyricComposition.corner.posterTiming!
    nonisolated static let sets: PosterSets = .all

    /// How far each wall turns away from the reader. No more than this, or
    /// the letters beside the corner are squeezed.
    nonisolated static let angle = 0.60
    /// How far a word stands over the foot of the walls, how far one that
    /// waits lies before it, and the space between two on the wall.
    nonisolated static let foot = 0.026, before = 0.020, gap = 0.034
    /// How far out over the floor a slab starts, to come in from under the picture.
    nonisolated static let reachOut = 0.34
    /// How much longer type is on the floor than on the wall, as a word
    /// painted on a road is, to be read at a slant.
    nonisolated static let drawn = 1.5
    /// How strongly a word still to come is seen: it is quiet by its shade
    /// more than by letting a busy wallpaper through.
    static let waiting = 0.84
    /// How far each face is out of the light, and with a word still to come on it.
    nonisolated static func shade(_ face: Face) -> (sung: Double, waits: Double) {
        switch face { case .left: return (0, 0.27); case .right: return (0.17, 0.36); case .floor: return (0.28, 0.35) }
    }

    // MARK: The plan

    /// Where a word is on the strip: its ink's middle, and one em of it.
    struct Place: Equatable {
        var u: Double, v: Double, size: Double
        static func between(_ a: Place, _ b: Place, _ t: Double, _ up: Double) -> Place { Place(u: a.u + (b.u - a.u) * t, v: a.v + (b.v - a.v) * up, size: a.size + (b.size - a.size) * t) }
    }

    struct Plan {
        struct Word {
            var word: PosterLine.Word, type: PosterType
            /// Its outlines from its ink's middle, all letters together, and that ink.
            var ink: [[PosterPoint]], middle: PosterPoint, box: CGRect
            var slab: Int
            /// In its slab, from the slab's foot; and in the whole line, from the foot of the walls.
            var at: Place, home: Place
            /// Cut at the corner for each place it rests in.
            var cuts: [Cut] = []
            /// The reading of a word, not one itself.
            var said = false

            init(_ word: PosterLine.Word, _ type: PosterType, at: Place, home: Place, slab: Int = 0, said: Bool = false) {
                let ink = type.box
                self.word = word; self.type = type; self.at = at; self.home = home; self.slab = slab; self.said = said
                let middle = PosterPoint(ink.midX, ink.midY)
                self.middle = middle; box = ink.offsetBy(dx: -middle.x, dy: -middle.y)
                self.ink = type.letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) - middle } } }
            }
        }
        /// What goes up the wall together: a word, or a few where they come fast.
        struct Slab {
            var words: Range<Int>, width: Double, height: Double
            /// How it lies on the floor: how far to the side, and how large.
            var side = 0.0, small = 0.76
            /// It keeps to the left wall, because somebody sings on the right one.
            var shares = false
            /// When it sets out for the wall, and how long that takes.
            var leaves = 0.0, takes = 0.4
        }
        /// Voices behind the lead: their words on the right wall, how tall
        /// they are together, and the slab that stands beside them last.
        struct Answer {
            /// As a line of its own, for the pen.
            var line: PosterLine
            var words: [Word], height: Double, beside: Int
        }
        var line: PosterLine
        var room: PosterRoom
        /// The line's words, and after them their readings.
        var words: [Word] = []
        var slabs: [Slab] = []
        var answers: [Answer] = []
        /// The line letter by letter, for a break, and as it runs there: its height, and how the room is seen.
        var stones: [Stone] = [], tall = 0.3, open = Eye(at: .zero)
        /// How the room is seen as each slab stands, and with the whole line in it.
        var eyes: [Eye], whole: Eye
        /// When the line has been read and gathers.
        var gathers = Double.infinity

        /// The line stands whole from the first: there is nothing to gather.
        var single: Bool { slabs.count < 2 }
        /// 0 to 1, side to side and up and down: the line gathering, if there
        /// is time to see it before it has to go.
        func gathered(at stage: PosterStage, until leaving: Double) -> (across: Double, up: Double, eye: Double) {
            guard !single, !stage.reduceMotion, PosterWhole.fits(line, from: gathers, move: 0.42, leaves: leaving, last: stage.goes == nil && leaving == stage.exitStart) else { return (0, 0, 0) }
            let t = stage.time - gathers
            return (CornerLayout.glide(t, 0.36), CornerLayout.glide(t - 0.07, 0.45), CornerLayout.glide(t, 0.50))
        }
        /// Where a word lies while its slab waits on the floor.
        func lying(_ i: Int) -> Place {
            let at = words[i].at, slab = slabs[words[i].slab]
            return Place(u: slab.side + at.u * slab.small, v: -before - (slab.height - at.v) * slab.small, size: at.size * slab.small)
        }
        /// How far slab `i` is on its way from the floor to the wall.
        func up(_ i: Int, at stage: PosterStage) -> Double {
            stage.reduceMotion ? (stage.time >= words[slabs[i].words.lowerBound].word.start ? 1 : 0) : CornerLayout.glide(stage.time - slabs[i].leaves, slabs[i].takes)
        }
        func eye(at stage: PosterStage, until leaving: Double) -> Eye {
            var eye = eyes[0]
            for i in eyes.indices.dropFirst() { let there = up(i, at: stage); if there <= 0 { break }; eye.at += (eyes[i].at - eye.at) * there }
            let whole = gathered(at: stage, until: leaving).eye
            return whole > 0 ? .between(eye, self.whole, whole) : eye
        }
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        // Round letters go a little past a row's height.
        let area = (line.loud ? room.wide : room.block).insetBy(dx: 0, dy: room.stage.height * 0.018)
        let square = line.words.contains { LyricScript.keepsSyllables($0.text) }
        let face = PosterFace.named("AvenirNextCondensed-Heavy"), many = line.words.reduce(0) { $0 + $1.text.count }
        let types = line.words.map { PosterType.set($0.text.uppercased(), face, curve: square ? 7 : many > 48 ? 11 : 16) }
        let second = PosterFace.named("AvenirNextCondensed-Bold")
        let said = HeavyLayout.readings(line).map { (words: $0.words, type: PosterType.set($0.text.uppercased(), second, tracking: 0.015, curve: 8)) }
        var plan = Plan(line: line, room: room, eyes: [], whole: Eye(at: .zero))
        guard !line.words.isEmpty else { return plan }
        let groups = line.timed ? slabs(line, square: square) : [0..<line.words.count]
        let swing = (line.loud ? 0.105 : 0.075) * (square ? 0.7 : 1)

        // Beside whom each of the voices behind the lead sings.
        let starts = groups.map { line.words[$0.lowerBound].start }
        let beside = line.answers.map { answer in groups.indices.filter { !line.timed || starts[$0] < answer.end + 0.15 && ($0 + 1 == groups.count || starts[$0 + 1] > answer.start - 0.30) } }
        let shares = groups.indices.map { s in beside.contains { $0.contains(s) } }, last = shares[groups.count - 1]

        // The whole line as a block, in the rows that make it largest in the room.
        func whole(shares: Bool) -> (block: Block, eye: Eye) {
            var block = compose(0..<types.count, types, said, shares: shares, square: square, high: 0.62, rows: 8, rightToLeft: line.rightToLeft), most = 0.0, best = Eye.over(width: 1, height: block.height, in: area, yaw: 0)
            for step in 0..<9 {
                let high = 0.62 * pow(0.86, Double(step)), next = compose(0..<types.count, types, said, shares: shares, square: square, high: high, rows: 8, rightToLeft: line.rightToLeft)
                let eye = Eye.over(width: next.width, height: next.height, in: area, yaw: 0), size = next.score * pow(eye.at[3], 2)
                if size > most * 1.03 { most = size; block = next; best = eye }
            }
            return (block, best)
        }
        let (block, seen) = whole(shares: last)
        plan.whole = seen
        func up(_ place: Place) -> Place { Place(u: place.u, v: place.v + foot, size: place.size) }
        plan.words = types.indices.map { .init(line.words[$0], types[$0], at: block.places[$0], home: up(block.places[$0])) }
        plan.words += said.indices.map { k in
            // Lit from its first word to its last.
            var word = line.words[said[k].words.lowerBound]
            word.end = max(word.end, line.words[said[k].words.upperBound - 1].end)
            return .init(word, said[k].type, at: block.said[k], home: up(block.said[k]), said: true)
        }
        if groups.count == 1 {
            plan.whole = Eye.over(width: block.width, height: block.height, in: area, yaw: line.timed ? (line.seed % 2 == 0 ? -0.6 : 0.6) * swing : 0)
            plan.slabs = [.init(words: 0..<types.count, width: block.width, height: block.height, shares: last)]
            plan.eyes = [plan.whole]
        } else {
            let (eye, high) = Eye.standing(in: area, swing: swing)
            for (s, words) in groups.enumerated() {
                let set = compose(words, types, said, shares: shares[s], square: square, high: high, rows: 2, rightToLeft: line.rightToLeft)
                for i in words { plan.words[i].slab = s; plan.words[i].at = set.places[i] }
                for k in said.indices where words.contains(said[k].words.lowerBound) { plan.words[types.count + k].slab = s; plan.words[types.count + k].at = set.said[k] }
                plan.slabs.append(.init(words: words, width: set.width, height: set.height, shares: shares[s]))
            }
            // The room swings a little to each, less the quicker they come.
            func onset(_ s: Int) -> Double { line.words[groups[s].lowerBound].start }
            for s in groups.indices {
                let from = s > 0 ? onset(s) - onset(s - 1) : 0.7, to = s + 1 < groups.count ? onset(s + 1) - onset(s) : 0.6, calm = min(1, max(0.15, (min(from, to) - 0.1) / 0.3))
                var own = eye; own.at[0] = (s % 2 == 0 ? -1 : 1) * swing * calm
                plan.eyes.append(own)
                // It sets out once the last word on the wall has been read, and is home within a tenth of a second of its own.
                let sung = s > 0 ? line.words[groups[s].lowerBound - 1].start : onset(s) - 1, room = onset(s) - sung
                let takes = min(0.40, max(0.12, min(0.68 * min(from, to), room + 0.10 - min(0.10, room * 0.5))))
                plan.slabs[s].takes = takes; plan.slabs[s].leaves = max(onset(s) - 0.68 * takes, sung + min(0.10, room * 0.5))
            }
            for s in plan.slabs.indices { lay(&plan.slabs[s], seen: plan.eyes[max(0, s - 1)], side: s % 2 == 0 ? -1 : 1, in: room) }
            // Nothing lies before the last: it stands nearer the middle.
            let lowest = Lens(eye), under = area.maxY - [-0.5, 0.5].map { lowest($0 * plan.slabs[groups.count - 1].width, foot).y }.max()!
            plan.eyes[groups.count - 1].at[5] += under * 0.5
            let last = line.words[line.words.count - 1]
            plan.gathers = max(last.start, onset(groups.count - 1)) + max(0.22, min(0.55, last.length * 0.46))
        }
        plan.answers = line.answers.indices.map { a in answer(line, a, beside: beside[a].last ?? groups.count - 1) }
        // For a break it is set over both walls, two words to a row and as
        // tall as that gives: it runs through the room, and need not fit in it.
        plan.open = Eye.standing(in: area, swing: 0).0
        var belt = compose(0..<types.count, types, said, shares: false, square: square, high: 6, rows: min(6, (types.count + 1) / 2), rightToLeft: line.rightToLeft)
        // (Letters that are pulled apart want a little air between the rows.)
        for i in belt.places.indices { belt.places[i].v *= 1.07 }
        for k in belt.said.indices { belt.said[k].v *= 1.07 }
        plan.tall = belt.height * 1.07
        plan.stones = stones(plan, belt, rightToLeft: line.rightToLeft)
        // An outline is cut once for each place where it rests.
        for i in plan.words.indices {
            let word = plan.words[i]
            for place in [word.at, word.home, plan.lying(i)] {
                let at = -place.u / place.size
                if at > word.box.minX, at < word.box.maxX, !plan.words[i].cuts.contains(where: { abs($0.at - at) < 1e-9 }) { plan.words[i].cuts.append(Cut(word.ink, at: at, hair: hair / place.size)) }
            }
        }
        return plan
    }

    /// Words set over the walls, and their readings: every word of the line
    /// has a place here, those left out an empty one.
    struct Block { var places: [Place], said: [Place], width: Double, height: Double, score: Double }

    /// How wide a wall is of what it bears, and how near that comes to the corner.
    nonisolated static let wall = 0.475, edge = 0.020

    /// Some of a line's words as a block on the walls: round the corner as
    /// one strip; with readings, the words on the left wall and what they
    /// are said as on the right one, row by row; and while somebody sings on
    /// the right wall all of it on the left.
    private static func compose(_ words: Range<Int>, _ types: [PosterType], _ said: [(words: Range<Int>, type: PosterType)], shares: Bool, square: Bool, high: Double, rows most: Int, rightToLeft: Bool) -> Block {
        var block = Block(places: [Place](repeating: Place(u: 0, v: 0, size: 1), count: types.count), said: said.map { _ in Place(u: 0, v: 0, size: 1) }, width: 1, height: high, score: 0)
        let own = said.indices.filter { words.contains(said[$0].words.lowerBound) }, some = Array(types[words])
        guard !own.isEmpty else {
            let part = shares ? wall : 1, set = set(some, square: square, high: high / part, rows: most, rightToLeft: rightToLeft)
            for (k, i) in words.enumerated() { let place = set.places[k]; block.places[i] = Place(u: shares ? (place.u - 0.5) * part - edge : place.u, v: place.v * part, size: place.size * part) }
            block.width = shares ? 1 : set.width; block.height = set.height * part; block.score = set.score * part * part
            return block
        }
        let inks = types.map { Double($0.box.width) }, space = square ? 0.16 : 0.24, apart = 0.30, small = 0.40
        let heads = types.map { type in let top = -type.box.minY; return top - type.cap < 0.035 && top > type.cap - 0.1 ? type.cap : top }, feet = types.map { $0.box.maxY > 0.035 ? Double($0.box.maxY) : 0 }
        // On one wall a reading is under its word, which is given the width it needs.
        var slots = inks
        if shares { for k in own {
            let part = said[k].words.clamped(to: words), has = part.reduce(0) { $0 + inks[$1] } + space * Double(part.count - 1), need = said[k].type.box.width * small
            if need > has { for i in part { slots[i] += (need - has) / Double(part.count) } }
        } }
        struct Row { var words: Range<Int>, said: [Int], em: Double, own: Double, head: Double, foot: Double, wide: Double, step = 0.0 }
        var best: (score: Double, rows: [Row], gap: Double, height: Double)?
        for count in 1...max(1, min(most, words.count)) {
            var rows = PosterRows.share(words.map { slots[$0] + space }, count).map { range -> Row in
                let row = range.lowerBound + words.lowerBound..<range.upperBound + words.lowerBound, with = own.filter { row.contains(said[$0].words.lowerBound) }
                let wide = row.reduce(0) { $0 + slots[$1] } + space * Double(row.count - 1), head = row.map { heads[$0] }.max() ?? 0.7
                // (Words with no reading among them go round the corner.)
                return Row(words: row, said: with, em: (with.isEmpty && !shares ? 1 : wall) / wide, own: 0, head: head, foot: row.map { feet[$0] }.max() ?? 0, wide: wide)
            }
            let least = rows.map(\.em).min() ?? 1
            for r in rows.indices {
                rows[r].em = min(rows[r].em, least * (square ? 1.7 : 2.4))
                let cap = rows[r].said.map { said[$0].type.cap }.max() ?? 0.7
                if shares { rows[r].own = small * rows[r].em; rows[r].step = rows[r].said.isEmpty ? 0 : (0.07 + cap * small) * rows[r].em }
                else {
                    let wide = rows[r].said.reduce(0) { $0 + said[$1].type.box.width } + apart * Double(max(0, rows[r].said.count - 1))
                    rows[r].own = min(wall / max(0.1, wide), 0.86 * rows[r].em * rows[r].head / cap)
                }
            }
            let ink = rows.reduce(0) { $0 + ($1.head + $1.foot) * $1.em + $1.step }
            var gap = max(0.014, (shares ? 0.14 : 0.10) * ink / Double(count)), height = ink + gap * Double(count - 1)
            let shrink = min(1, high / height)
            for r in rows.indices { rows[r].em *= shrink; rows[r].own *= shrink; rows[r].step *= shrink }
            gap *= shrink; height *= shrink
            let score = rows.reduce(0) { sum, row in sum + row.words.reduce(0) { $0 + inks[$1] * heads[$1] } * row.em * row.em + row.said.reduce(0) { $0 + said[$1].type.box.width * said[$1].type.cap } * row.own * row.own }
            if score > (best?.score ?? 0) * 1.02 { best = (score, rows, gap, height) }
        }
        guard let best else { return block }
        var v = best.height
        for row in best.rows {
            let base = v - row.head * row.em, floor = base - row.foot * row.em
            var u = row.said.isEmpty && !shares ? -row.wide * row.em / 2 : -edge - row.wide * row.em
            for i in rightToLeft ? row.words.reversed() : Array(row.words) {
                block.places[i] = Place(u: u + slots[i] * row.em / 2, v: base - types[i].box.midY * row.em, size: row.em)
                u += (slots[i] + space) * row.em
            }
            u = edge
            for k in row.said {
                let type = said[k].type, part = said[k].words.clamped(to: row.words)
                if shares {
                    let ends = part.map { (block.places[$0].u - slots[$0] * row.em / 2, block.places[$0].u + slots[$0] * row.em / 2) }
                    block.said[k] = Place(u: ((ends.map(\.0).min() ?? 0) + (ends.map(\.1).max() ?? 0)) / 2, v: floor - row.step - type.box.midY * row.own, size: row.own)
                } else {
                    block.said[k] = Place(u: u + type.box.width * row.own / 2, v: floor - type.box.midY * row.own, size: row.own)
                    u += (type.box.width + apart) * row.own
                }
            }
            v = floor - row.step - best.gap
        }
        block.height = best.height; block.score = best.score
        return block
    }

    /// The voices behind the lead on the right wall: thin, and no taller than it needs to be read.
    private static func answer(_ line: PosterLine, _ a: Int, beside: Int) -> Plan.Answer {
        var own = line
        own.words = line.answers[a].words; own.answers = []; own.timed = true
        let face = PosterFace.named("AvenirNextCondensed-Medium"), square = own.words.contains { LyricScript.keepsSyllables($0.text) }
        let types = own.words.map { PosterType.set($0.text.uppercased(), face, tracking: 0.02, curve: 8) }, right = LyricScript.isRightToLeft(own.words.first?.text ?? "")
        var set = set(types, square: square, high: 0.125 / wall, rows: 1, rightToLeft: right)
        if set.height * wall < 0.075, types.count > 1 { set = Self.set(types, square: square, high: 0.27 / wall, rows: 3, rightToLeft: right) }
        return .init(line: own, words: types.indices.map { i in
            let place = Place(u: edge + 0.012 + (set.places[i].u + set.width / 2) * wall, v: set.places[i].v * wall, size: set.places[i].size * wall)
            return .init(own.words[i], types[i], at: place, home: place)
        }, height: set.height * wall, beside: beside)
    }

    /// The line's words in slabs. A word has the wall to itself where there is
    /// time to see it there; words that come faster than that share it, and a
    /// lone letter goes with its neighbour.
    static func slabs(_ line: PosterLine, square: Bool) -> [Range<Int>] {
        let words = line.words, n = words.count
        guard n > 1 else { return [0..<n] }
        var best = [Double](repeating: .infinity, count: n + 1), cut = [Int](repeating: 0, count: n + 1)
        best[0] = 0
        for j in 1...n {
            for i in stride(from: j - 1, through: max(0, j - 5), by: -1) {
                let stands = (j < n ? words[j].start : line.next(n - 1)) - words[i].start, least = i == j - 1 ? 0.36 : 0.48, short = max(0, least - stands) / least
                let letters = Double(words[i..<j].reduce(0) { $0 + $1.text.count }) * (square ? 2 : 1)
                let cost = best[i] + 12 * short * short + 0.35 * Double(j - i - 1) + 0.03 * max(0, letters - 15) + (letters < 2 ? 0.5 : 0)
                if cost < best[j] { best[j] = cost; cut[j] = i }
            }
        }
        var ranges: [Range<Int>] = [], end = n
        while end > 0 { ranges.insert(cut[end]..<end, at: 0); end = cut[end] }
        return ranges
    }

    /// Words in rows as wide as the strip, as many rows as fill it best up to
    /// `high`. Each word's place is from the block's foot.
    static func set(_ types: [PosterType], square: Bool, high: Double, rows most: Int, rightToLeft: Bool) -> (places: [Place], width: Double, height: Double, score: Double) {
        let inks = types.map { Double($0.box.width) }, space = square ? 0.10 : 0.24
        // Letters reach a capital's height; only what goes well past it needs more.
        let heads = types.map { type in let top = -type.box.minY; return top - type.cap < 0.035 && top > type.cap - 0.1 ? type.cap : top }, feet = types.map { $0.box.maxY > 0.035 ? Double($0.box.maxY) : 0 }
        var best: (score: Double, rows: [Range<Int>], ems: [Double], gap: Double, height: Double)?
        for count in 1...max(1, min(most, types.count)) {
            let rows = PosterRows.share(inks.map { $0 + space }, count)
            func tall(_ row: Range<Int>) -> Double { (row.map { heads[$0] }.max() ?? 0.7) + (row.map { feet[$0] }.max() ?? 0) }
            var ems = rows.map { row in 1 / (row.reduce(0) { $0 + inks[$1] } + space * Double(row.count - 1)) }
            // An "I" on a row of its own is not a storey high.
            let least = ems.min() ?? 1
            ems = ems.map { min($0, least * (square ? 1.5 : 2.4)) }
            let heights = zip(rows, ems).map { tall($0) * $1 }, ink = heights.reduce(0, +)
            var gap = max(0.014, 0.085 * ink / Double(count)), height = ink + gap * Double(count - 1)
            let shrink = min(1, high / height)
            ems = ems.map { $0 * shrink }; gap *= shrink; height *= shrink
            let area = zip(rows, ems).reduce(0) { sum, row in sum + row.0.reduce(0) { $0 + inks[$1] * heads[$1] } * row.1 * row.1 }, uneven = (ems.max() ?? 1) / (ems.min() ?? 1)
            let score = area / pow(max(1, uneven / 1.8), 1.2)
            if score > (best?.score ?? 0) * 1.02 { best = (score, rows, ems, gap, height) }
        }
        guard let best else { return ([], 1, 0.3, 0) }
        var places = [Place](repeating: Place(u: 0, v: 0, size: 1), count: types.count), v = best.height, width = 0.0
        for (r, row) in best.rows.enumerated() {
            let em = best.ems[r], wide = (row.reduce(0) { $0 + inks[$1] } + space * Double(row.count - 1)) * em
            let base = v - (row.map { heads[$0] }.max() ?? 0.7) * em
            var u = -wide / 2
            for i in rightToLeft ? row.reversed() : Array(row) {
                places[i] = Place(u: u + inks[i] * em / 2, v: base - types[i].box.midY * em, size: em)
                u += (inks[i] + space) * em
            }
            v = base - (row.map { feet[$0] }.max() ?? 0) * em - best.gap; width = max(width, wide)
        }
        return (places, width, best.height, best.score)
    }

    /// Where a slab waits on the floor: off to one side, as large as may be
    /// with all of it on the stage.
    private static func lay(_ slab: inout Plan.Slab, seen eye: Eye, side: Double, in room: PosterRoom) {
        let lens = Lens(eye), stage = room.stage
        for _ in 0..<16 {
            let wide = slab.width * slab.small / 2
            slab.side = slab.shares ? 0.10 * slab.small : side * min(0.15, max(0, 0.47 - wide))
            let ends = [slab.side - wide, 0, slab.side + wide].map { lens($0, -before - slab.height * slab.small) }
            let inside = ends.allSatisfy { $0.x > 0 && $0.x < stage.width && $0.y < stage.height }
            if inside { return }
            slab.small *= 0.94
        }
    }

    // MARK: The room

    /// Where the room is seen from.
    struct Eye: Equatable {
        /// Its turn about the corner, the eye's height over the floor, how
        /// far it is from the corner, the focal length, and where on the
        /// stage the corner and the horizon are.
        var at: SIMD8<Double>
        static func between(_ a: Eye, _ b: Eye, _ t: Double) -> Eye { Eye(at: a.at + (b.at - a.at) * t) }

        /// On the stage: how far to the side, up and down these reach.
        private func reach(_ boxes: [(u: Double, low: Double, high: Double)]) -> (side: Double, top: Double, foot: Double) {
            let lens = Lens(self)
            var side = 0.0, top = Double.infinity, foot = -Double.infinity
            for box in boxes { for u in [-box.u, 0, box.u] { for v in [box.low, box.high] { let p = lens(u, v); side = max(side, abs(p.x - at[4])); top = min(top, p.y); foot = max(foot, p.y) } } }
            return (side, top, foot)
        }

        /// A block of this size as large as `area` holds it.
        static func over(width: Double, height: Double, in area: CGRect, yaw: Double) -> Eye {
            var eye = Eye(at: [yaw, max(0.27, CornerLayout.foot + 0.84 * height), 1.24, 1, 0, 0, 0, 0])
            let seen = eye.reach([(width / 2, CornerLayout.foot, CornerLayout.foot + height)])
            let focal = min(area.width / (2 * seen.side), area.height / (seen.foot - seen.top))
            eye.at[3] = focal; eye.at[4] = area.midX; eye.at[5] = area.midY - (seen.top + seen.foot) / 2 * focal
            return eye
        }

        /// The room with one slab standing and the next lying before it, and
        /// how tall a slab may be for both to be in `area`.
        static func standing(in area: CGRect, swing: Double) -> (Eye, high: Double) {
            func look(_ high: Double) -> (Eye, top: Double, foot: Double) {
                var eye = Eye(at: [swing, 1.02 * (CornerLayout.foot + high), 1.12, 1, 0, 0, 0, 0])
                let stands = (0.5, CornerLayout.foot, CornerLayout.foot + high)
                eye.at[3] = area.width / (2 * eye.reach([stands]).side)
                let seen = eye.reach([stands, (0.30, -CornerLayout.before - 0.40 * high, 0)])
                return (eye, seen.top, seen.foot)
            }
            var low = 0.08, high = 0.62
            for _ in 0..<16 { let middle = (low + high) / 2, seen = look(middle); if seen.foot - seen.top < area.height { low = middle } else { high = middle } }
            var (eye, top, foot) = look(low)
            eye.at[4] = area.midX; eye.at[5] = area.midY - (top + foot) / 2
            return (eye, low)
        }
    }

    enum Face { case floor, right, left }

    /// An eye made ready to look through.
    struct Lens {
        /// By face: what a step along the strip, and one out over the floor, is across and towards the eye.
        private var along: (left: PosterPoint, right: PosterPoint), out: PosterPoint
        private let height, far, focal, x, y: Double
        init(_ eye: Eye) {
            let c = cos(eye.at[0]), s = sin(eye.at[0]), a = cos(CornerLayout.angle), b = sin(CornerLayout.angle)
            // (across, towards) turned about the corner.
            along = (PosterPoint(a * c + b * s, a * s - b * c), PosterPoint(a * c - b * s, a * s + b * c))
            out = PosterPoint(-s, c) * CornerLayout.drawn
            height = eye.at[1]; far = eye.at[2]; focal = eye.at[3]; x = eye.at[4]; y = eye.at[5]
        }
        private func seen(_ p: PosterPoint, _ up: Double) -> CGPoint {
            let m = focal / max(0.2, far - p.y)
            return CGPoint(x: x + p.x * m, y: y + (height - up) * m)
        }
        /// A point of the strip as `face` goes on, even past its edges.
        func callAsFunction(_ u: Double, _ v: Double, on face: Face) -> CGPoint {
            switch face {
            case .left: return seen(along.left * u, v)
            case .right: return seen(along.right * u, v)
            case .floor: return seen((u < 0 ? along.left : along.right) * u - out * v, 0)
            }
        }
        func callAsFunction(_ u: Double, _ v: Double) -> CGPoint { self(u, v, on: v < 0 ? .floor : u < 0 ? .left : .right) }
        /// How high on the wall, at the corner, a line across the stage is.
        func height(at line: Double) -> Double { height - (line - y) * far / focal }
        /// How wide a letter beside the corner is for its height, against how it is drawn: left, right.
        var squeeze: (left: Double, right: Double) { (along.left.x, along.right.x) }
    }

    // MARK: Cutting

    /// How far a face reaches under the next, so that no light comes between.
    nonisolated static let hair = 0.0006

    /// A word's outlines parted at the corner.
    struct Cut {
        var at: Double, left: [[PosterPoint]], right: [[PosterPoint]]
        init(_ ink: [[PosterPoint]], at x: Double, hair: Double) {
            at = x
            left = ink.compactMap { CornerLayout.part($0, 0, below: true, x) }
            right = ink.compactMap { CornerLayout.part($0, 0, below: false, x - hair) }
        }
    }

    /// What of a closed outline lies on one side of a line across an axis.
    nonisolated static func part(_ ring: [PosterPoint], _ axis: Int, below: Bool, _ line: Double) -> [PosterPoint]? {
        let way = below ? -1.0 : 1.0
        var some = false, all = true
        for p in ring { if (p[axis] - line) * way >= 0 { some = true } else { all = false } }
        if all { return ring }
        guard some, var last = ring.last else { return nil }
        var kept: [PosterPoint] = [], was = (last[axis] - line) * way
        kept.reserveCapacity(ring.count + 4)
        for p in ring {
            let now = (p[axis] - line) * way
            if (was < 0) != (now < 0) { var q = last + (p - last) * (was / (was - now)); q[axis] = line; kept.append(q) }
            if now >= 0 { kept.append(p) }
            last = p; was = now
        }
        return kept.count > 2 ? kept : nil
    }

    // MARK: Moving

    /// Away quickly and softly home, and home for good after `span`: a
    /// spring's tail would keep the word stirring while it is read.
    nonisolated static func glide(_ t: Double, _ span: Double) -> Double {
        guard t > 0 else { return 0 }
        guard t < span else { return 1 }
        let x = pow(t / span, 0.70)
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    /// The room at a moment: what all of a line's words share.
    struct Moment {
        var eye: Eye
        /// By slab: how far it is on the wall, how far in from under the
        /// picture, and how far up the wall its foot has been pushed.
        var ups: [Double], ins: [Double], feet: [Double]
        /// By answer: how far up its foot has been pushed.
        var answers: [Double] = []
        var across = 0.0, up = 0.0
        /// The next line pushing this one out, 0 to 1.
        var leaving = 0.0
        /// How far out from under the picture the first slab starts, and how it shows.
        var there = 1.0, far = 0.0
    }

    /// 0 to 1: a line's first slab going up the wall and the line before it
    /// going out, from `began`. The two lines have the same answer.
    static func turn(on stage: PosterStage, from began: Double, to next: PosterLine) -> Double {
        stage.reduceMotion ? (stage.time >= began ? 1 : 0) : glide(stage.time - began, turnTime(began, next))
    }
    static func turnTime(_ began: Double, _ next: PosterLine) -> Double { min(0.52, max(0.13, next.start + 0.10 - began)) }

    static func moment(_ plan: Plan, before: Plan?, after: Plan?, on stage: PosterStage) -> Moment {
        let line = plan.line, leaves = stage.goes ?? stage.exitStart, t = stage.time
        let gathered = plan.gathered(at: stage, until: leaves)
        var now = Moment(eye: plan.eye(at: stage, until: leaves), ups: plan.slabs.indices.map { plan.up($0, at: stage) }, ins: [], feet: [], across: gathered.across, up: gathered.up)
        // The first slab comes with the hand-over; or, with no line before
        // it, it is seen first as its word begins, and is most of the way up.
        if let comes = stage.comes, let before {
            let turn = turn(on: stage, from: comes, to: line), time = turnTime(comes, line)
            now.ups[0] = turn
            if turn < 1 { now.eye = .between(before.eye(at: stage, until: comes), now.eye, turn) }
            now.far = min(1, max(0, (time - 0.16) / 0.20))
            now.there = now.far >= 1 ? 1 : stage.ease(from: comes, over: 0.07)
        } else if stage.reduceMotion {
            now.ups[0] = t >= line.start ? 1 : 0; now.there = now.ups[0]
        } else {
            now.ups[0] = 0.62 + 0.38 * glide(t - line.start + 0.04, 0.14)
            now.there = Easing.smoothstep((t - line.start + 0.04) / 0.08)
        }
        // Each comes in over the floor as the one before it goes up.
        now.ins = plan.slabs.indices.map { i in
            if i == 0 { return now.ups[0] }
            let last = plan.slabs[i - 1]
            if i == 1 || stage.reduceMotion { return i == 1 && !stage.reduceMotion ? glide(t - max(last.leaves, stage.comes ?? line.start - 0.04) - 0.03, 0.40) : now.ups[i - 1] }
            return glide(t - last.leaves - 0.02, last.takes)
        }
        // What stands is pushed up by what comes in under it: each wall by
        // its own, and what goes round the corner by the taller of the two.
        var left = 0.0, right = 0.0
        now.feet = [Double](repeating: 0, count: plan.slabs.count); now.answers = [Double](repeating: 0, count: plan.answers.count)
        for i in plan.slabs.indices.reversed() {
            for a in plan.answers.indices.reversed() where plan.answers[a].beside == i {
                now.answers[a] = right; right += (plan.answers[a].height + gap) * (stage.reduceMotion ? (t >= plan.answers[a].line.start ? 1 : 0) : glide(t - plan.answers[a].line.start + 0.42, 0.34))
            }
            let slab = plan.slabs[i]
            if slab.shares { now.feet[i] = left; left += (slab.height + gap) * now.ups[i] }
            else { now.feet[i] = max(left, right); left = now.feet[i] + (slab.height + gap) * now.ups[i]; right = left }
        }
        if let goes = stage.goes, let after {
            now.leaving = turn(on: stage, from: goes, to: after.line)
            if now.leaving > 0 {
                now.eye = .between(now.eye, after.eyes[0], now.leaving)
                // Its foot is past the strip at the top when the next stands.
                let out = max(after.slabs[0].height + 2 * gap, Lens(after.eyes[0]).height(at: strip(plan.room).lowerBound)) * now.leaving
                now.feet = now.feet.map { $0 + out }; now.answers = now.answers.map { $0 + out }
            }
        } else if stage.goes == nil, !stage.rests, t > stage.exitStart {
            // Nothing comes after it: it only goes up a little as it fades.
            let out = 0.10 * Easing.smoothstep((t - stage.exitStart) / 0.5)
            now.feet = now.feet.map { $0 + out }; now.answers = now.answers.map { $0 + out }
        }
        return now
    }

    /// Where the wall fades: from full, a little way down the stage, to
    /// nothing at the menu bar's strip.
    nonisolated static func strip(_ room: PosterRoom) -> ClosedRange<Double> { (-0.4 * room.reach.height - 1)...(0.17 * room.stage.height - 0.4 * room.reach.height) }
    /// How much of a word is seen at a height on the stage. Over the stage's
    /// own top edge everything fades; below it, only what is on its way out.
    nonisolated static func shows(_ y: Double, above: Double, _ strip: ClosedRange<Double>) -> Double {
        Easing.smoothstep((y - strip.lowerBound) / -strip.lowerBound) * (1 - above * (1 - Easing.smoothstep((y - strip.lowerBound) / (strip.upperBound - strip.lowerBound))))
    }

    struct Pose {
        var place: Place
        var opacity: Double
        /// From quiet, as it lies waiting, to its full colour.
        var ink: Double
        /// How far it is on its way up and out: the more, the more it fades
        /// where the wall does.
        var above: Double
    }

    static func pose(of i: Int, in plan: Plan, _ now: Moment, on stage: PosterStage) -> Pose {
        let word = plan.words[i], up = now.ups[word.slab]
        let start = word.word.start, wakes: Double
        if stage.reduceMotion { wakes = stage.time >= start || !plan.line.timed ? 1 : 0 }
        else if !plan.line.timed { wakes = 1 } else { wakes = Easing.smoothstep((stage.time - start + 0.12) / 0.10) }
        var pose = Pose(place: word.at, opacity: 1, ink: wakes, above: 0)
        // On the floor it is smaller, being nearer: on the screen it keeps its size.
        let stands = Place(u: word.at.u, v: word.at.v + foot, size: word.at.size)
        if up < 1 {
            var lies = plan.lying(i)
            let first = word.slab == 0, away = 1 - now.ins[word.slab]
            lies.v -= away * reachOut * (first ? now.far : 1)
            pose.place = .between(lies, stands, up, up)
            // (It sets out from a little way into the picture: there from nothing, as it comes.)
            pose.opacity = first ? now.there : Easing.smoothstep(now.ins[word.slab] / 0.45)
        } else { pose.place = stands; if word.slab == 0 { pose.opacity = now.there } }
        pose.place.v += now.feet[word.slab]
        if word.slab + 1 < plan.slabs.count { pose.above = now.ups[word.slab + 1] }
        if now.across > 0 {
            var home = word.home
            if now.leaving > 0 { home.v += now.feet[plan.slabs.count - 1] }
            pose.place = .between(pose.place, home, now.across, now.up)
            pose.above *= 1 - Easing.smoothstep(now.up / 0.9)
            // A reading that has to change walls is not seen crossing its word.
            if word.said, word.at.u * word.home.u < 0 { pose.opacity *= max(1 - Easing.smoothstep(now.across / 0.3), Easing.smoothstep((now.across - 0.7) / 0.3)) }
        }
        if now.leaving > 0 { pose.above = max(pose.above, min(1, now.leaving * 3)) }
        return pose
    }

    /// A word of who answers: it runs in along the right wall as it is sung,
    /// and stands there until the lead has that wall again.
    static func pose(of i: Int, answer a: Int, in plan: Plan, _ now: Moment, on stage: PosterStage) -> Pose {
        let answer = plan.answers[a], word = answer.words[i], start = word.word.start, last = answer.beside + 1 >= plan.slabs.count
        var pose = Pose(place: word.at, opacity: 1, ink: 1, above: last ? 0 : now.ups[answer.beside + 1])
        pose.place.v += foot + now.answers[a]
        if stage.reduceMotion {
            // The time stands at the newest word: it is there with the word it follows.
            let newest = plan.line.words.last { stage.time >= $0.start }?.id ?? -1, follows = plan.line.words.last { $0.start <= answer.line.start }?.id ?? 0
            pose.opacity = stage.time >= start || newest >= follows ? 1 : 0
        } else {
            let on = glide(stage.time - start + 0.32, 0.42)
            pose.place.u += 0.95 * (1 - on)
            pose.opacity = on > 0 ? 1 : 0
            pose.ink = Easing.smoothstep((stage.time - start + 0.12) / 0.10)
        }
        // The line gathers over both walls: it is on its way out by then.
        if !last { pose.opacity *= 1 - Easing.smoothstep(now.across / 0.4) }
        if now.leaving > 0 { pose.above = max(pose.above, min(1, now.leaving * 3)) }
        return pose
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.words.isEmpty else { return }
        let now = moment(here, before: before, after: after, on: stage)
        guard now.leaving < 1 else { return }
        let lens = Lens(now.eye), fades = stage.fades
        answers(here, now, on: stage, fades, lens, &pen)
        // (A break's dots go round the corner, one after the other, and back.)
        let round = pen.dance == .fold ? pen.rests : 0
        if pen.dance == .fold { pen.dance = nil }
        for i in here.words.indices {
            var pose = pose(of: i, in: here, now, on: stage)
            pose.place.u += 0.42 * round * here.words[i].box.width * pose.place.size
            put(here.words[i], pose, fades, lens, here.room, &pen)
        }
    }

    /// `above`: how far they are on their way out at the least.
    private static func answers(_ plan: Plan, _ now: Moment, on stage: PosterStage, _ fades: Double, _ lens: Lens, _ pen: inout PosterPen, above: Double = 0, pulls: (Double) -> Double = { _ in 0 }) {
        for a in plan.answers.indices {
            var own = PosterPen(context: pen.context, ink: pen.ink, line: plan.answers[a].line, time: pen.time, scale: pen.scale, still: pen.still, dry: pen.dry)
            for i in plan.answers[a].words.indices {
                var pose = pose(of: i, answer: a, in: plan, now, on: stage)
                pose.above = max(pose.above, above); pose.place.v += pulls(pose.place.u)
                put(plan.answers[a].words[i], pose, fades, lens, plan.room, &own)
            }
        }
    }

    /// One word, or one letter, where it is.
    private static func put(_ word: Plan.Word, _ pose: Pose, _ fades: Double, _ lens: Lens, _ room: PosterRoom, _ pen: inout PosterPen) {
        var place = pose.place
        let on: Double = !pen.tiles || word.said ? 0 : pen.still ? (pen.time >= word.word.start ? 1 : 0) : Easing.smoothstep((pen.time - word.word.start + 0.12) / 0.12)
        // On a tile, the letters stand clear of its edge.
        if on > 0 { place.size *= 1 - on * 0.13 / (0.13 + word.box.height) }
        var paint = Paint(word, place, lens, pose, pen: pen, in: room)
        guard paint.seen else { return }
        let opacity = pose.opacity * fades
        if on > 0 { paint.colour(pen.ink.tileColour, pen); paint.fill(tile(word.box), cuts: [], opacity * on, &pen) }
        if on > 0.5 { paint.flat(pen.ink.tileText, pen) } else { paint.sing(pen.coat(word.word), pose.ink, pen) }
        let strength = on > 0.5 ? 1 : waiting + (1 - waiting) * pose.ink
        paint.fill(word.ink, cuts: word.cuts, opacity * strength, &pen)
        paint.pictures(word, opacity * strength, &pen)
    }

    private static func tile(_ box: CGRect) -> [[PosterPoint]] {
        let box = box.insetBy(dx: -0.065, dy: -0.065)
        return [[PosterPoint(box.minX, box.minY), PosterPoint(box.maxX, box.minY), PosterPoint(box.maxX, box.maxY), PosterPoint(box.minX, box.maxY)]]
    }

    /// One word being put down: where it is, on which faces, in what light.
    private struct Paint {
        let place: Place, lens: Lens, box: CGRect, above: Double, strip: ClosedRange<Double>
        /// The highest and lowest of it on the strip.
        let high: Double, low: Double
        private(set) var seen = true
        private var rest = SIMD3<Double>(), sung: SIMD3<Double>?, edge = 0.0, right = false, lit = true, dark = 0.0, ink = 1.0
        private var fading = false

        init(_ word: Plan.Word, _ place: Place, _ lens: Lens, _ pose: Pose, pen: PosterPen, in room: PosterRoom) {
            self.place = place; self.lens = lens; box = word.box; above = pose.above; strip = CornerLayout.strip(room)
            high = place.v + word.box.height / 2 * place.size; low = place.v - word.box.height / 2 * place.size
            right = pen.line.rightToLeft; dark = pen.ink.dark
            let ends = [place.u - word.box.width / 2 * place.size, place.u + word.box.width / 2 * place.size, 0]
            let top = ends.map { lens($0, high).y }.min() ?? 0, foot = ends.map { lens($0, low).y }.max() ?? 0
            fading = top < (above > 0.002 ? strip.upperBound : -0.5)
            seen = pose.opacity > 0.004 && top < room.screen.maxY && foot > strip.lowerBound
        }

        private func plain(_ colour: Color, _ pen: PosterPen) -> SIMD3<Double> { let c = colour.resolve(in: pen.context.environment); return pointwiseMin(SIMD3(repeating: 1), pointwiseMax(SIMD3(), SIMD3(Double(c.red), Double(c.green), Double(c.blue)))) }
        mutating func colour(_ colour: Color, _ pen: PosterPen) { rest = plain(colour, pen); sung = nil; lit = true; ink = 1 }
        /// A colour no light falls on: the letters on a tile.
        mutating func flat(_ colour: Color, _ pen: PosterPen) { rest = plain(colour, pen); sung = nil; lit = false }
        /// The word's own colour, or both while the one crosses the other.
        mutating func sing(_ coat: PosterPen.Coat, _ ink: Double, _ pen: PosterPen) {
            lit = true; sung = nil; self.ink = ink
            rest = plain(coat.sample.sweeps && coat.sung >= 1 ? coat.sample.sung : coat.sample.rest, pen)
            guard coat.sample.sweeps, coat.sung > 0, coat.sung < 1 else { return }
            sung = plain(coat.sample.sung, pen)
            let at = -0.03 + 1.06 * coat.sung, x = (right ? 0.5 - at : at - 0.5) * box.width
            edge = lens(place.u + x * place.size, place.v).x
        }

        /// The light on a face: the left wall has it all; under dark type on
        /// a light wallpaper the others are paler instead.
        private func shade(_ c: SIMD3<Double>, _ face: Face, _ alpha: Double = 1) -> Color {
            let light = CornerLayout.shade(face), off = lit ? light.waits + (light.sung - light.waits) * ink : 0
            // Deeper as it darkens, as a painted thing is in the shade.
            let deep = SIMD3(pow(c.x, 1 + off), pow(c.y, 1 + off), pow(c.z, 1 + off)) * (1 - off), pale = c + (1 - c) * (off * 1.2), mixed = deep * (1 - dark) + pale * dark
            return Color(.sRGB, red: mixed.x, green: mixed.y, blue: mixed.z, opacity: alpha)
        }
        /// `c` on a face, fading towards the strip at the top.
        private func fade(_ c: SIMD3<Double>, _ face: Face) -> GraphicsContext.Shading {
            guard fading else { return .color(shade(c, face)) }
            let low = strip.lowerBound, high = strip.upperBound
            let stops = [low, low / 2, 0, high / 3, high * 2 / 3, high].map { y in Gradient.Stop(color: shade(c, face, CornerLayout.shows(y, above: above, strip)), location: (y - low) / (high - low)) }
            return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: 0, y: strip.lowerBound), endPoint: CGPoint(x: 0, y: strip.upperBound))
        }

        private func lay(_ path: Path, _ face: Face, _ opacity: Double, _ pen: inout PosterPen) {
            guard !path.isEmpty else { return }
            guard let sung else { pen.fill(path, fade(rest, face), opacity); return }
            let soft = max(1, box.width * place.size * 24)
            guard fading else {
                let from = CGPoint(x: edge - soft, y: 0), to = CGPoint(x: edge + soft, y: 0)
                pen.fill(path, .linearGradient(Gradient(colors: [shade(right ? rest : sung, face), shade(right ? sung : rest, face)]), startPoint: from, endPoint: to), opacity)
                return
            }
            // Both at once cannot be said in one gradient: a side each.
            guard !pen.dry else { return }
            let whole = pen.context
            for (colour, near) in [(sung, !right), (rest, right)] {
                pen.context.clip(to: Path(CGRect(x: near ? edge - 20_000 : edge, y: -10_000, width: 20_000, height: 20_000)))
                pen.fill(path, fade(colour, face), opacity)
                pen.context = whole
            }
        }

        /// Outlines given from the ink's middle: what lies on the floor, then
        /// what is on the right wall and on the left, each reaching a hair
        /// under the next (which, where the wallpaper shows through, it
        /// may not: there they only meet).
        func fill(_ ink: [[PosterPoint]], cuts: [Cut], _ opacity: Double, _ pen: inout PosterPen) {
            guard opacity > 0.004 else { return }
            let x = -place.u / place.size, y = place.v / place.size, solid = opacity > 0.99 && !fading, reach = CornerLayout.hair / place.size
            let onFloor = low < -1e-9, onWall = high > 1e-9
            if onFloor, onWall {
                var floor = Path()
                let down = ink.compactMap { CornerLayout.part($0, 1, below: false, solid ? y - reach : y) }, up = ink.compactMap { CornerLayout.part($0, 1, below: true, y) }
                let near = Cut(down, at: x, hair: 0), stands = Cut(up, at: x, hair: reach)
                trace(near.left, .left, floor: true, false, &floor); trace(near.right, .right, floor: true, false, &floor)
                lay(floor, .floor, opacity, &pen)
                walls(stands, solid, opacity, &pen)
                return
            }
            let cut = cuts.first { abs($0.at - x) < 1e-7 } ?? Cut(ink, at: x, hair: reach)
            if onWall { walls(cut, solid, opacity, &pen); return }
            var floor = Path()
            trace(cut.left, .left, floor: true, true, &floor); trace(cut.right, .right, floor: true, true, &floor)
            lay(floor, .floor, opacity, &pen)
        }

        private func walls(_ cut: Cut, _ solid: Bool, _ opacity: Double, _ pen: inout PosterPen) {
            var right = Path(), left = Path()
            trace(cut.right, .right, floor: false, !solid, &right); trace(cut.left, .left, floor: false, false, &left)
            lay(right, .right, opacity, &pen); lay(left, .left, opacity, &pen)
        }

        /// The points moved on to a face. `meets`: nothing of it goes past the corner.
        private func trace(_ rings: [[PosterPoint]], _ side: Face, floor: Bool, _ meets: Bool, _ path: inout Path) {
            let face = floor ? Face.floor : side
            for ring in rings {
                path.addLines(ring.map { p in
                    var u = place.u + p.x * place.size
                    if meets { u = side == .right ? max(0, u) : min(0, u) }
                    return lens(u, place.v - p.y * place.size, on: face)
                })
                path.closeSubpath()
            }
        }

        /// What has no outline (an emoji) is put flat on the face its middle is on.
        func pictures(_ word: Plan.Word, _ opacity: Double, _ pen: inout PosterPen) {
            guard !pen.dry, opacity > 0.004 else { return }
            for letter in word.type.letters {
                guard let picture = letter.picture else { continue }
                let u = place.u + (picture.midX + letter.x - word.middle.x) * place.size, v = place.v - (picture.midY - word.middle.y) * place.size, step = 0.02
                let at = lens(u, v), across = lens(u + (u < 0 ? -step : step), v), up = lens(u, v < 0 ? v - step : v + step), way = u < 0 ? -1.0 : 1.0, rise = v < 0 ? 1.0 : -1.0
                var copy = pen.context
                copy.opacity = opacity * CornerLayout.shows(at.y, above: above, strip)
                copy.concatenate(CGAffineTransform(a: (across.x - at.x) / step * way * place.size / 100, b: (across.y - at.y) / step * way * place.size / 100,
                                                   c: (up.x - at.x) / step * rise * place.size / 100, d: (up.y - at.y) / step * rise * place.size / 100, tx: at.x, ty: at.y))
                copy.draw(Text(letter.text).font(.system(size: picture.width * 88)), at: .zero)
            }
        }
    }

    // MARK: A break

    /// One letter of the line, or of its readings.
    struct Stone {
        /// It, set as a word of its own, which of the plan's words it is of, and where it is in that, in ems from its middle.
        var letter: Plan.Word, of: Int, off: PosterPoint
        /// The row it runs in, and where in the line as that is set over both walls.
        var row: Int, home: Place
    }
    private static func stones(_ plan: Plan, _ block: Block, rightToLeft: Bool) -> [Stone] {
        var stones: [Stone] = [], row = 0, rows: [Int] = []
        let lead = block.places.count
        for i in plan.words.indices {
            let word = plan.words[i], home = i < lead ? block.places[i] : block.said[i - lead]
            if i < lead {
                if i > 0, (block.places[i].u < block.places[i - 1].u) != rightToLeft { row += 1 }
                rows.append(row)
            }
            // (A reading runs with the word it starts at.)
            let own = i < lead ? row : rows[plan.line.words.firstIndex { $0.id == word.word.id } ?? 0]
            for letter in word.type.letters where !letter.outline.isEmpty || letter.picture != nil {
                var type = word.type
                type.letters = [letter]; type.box = PosterType.inked([letter])
                let off = PosterPoint(type.box.midX, type.box.midY) - word.middle
                stones.append(.init(letter: .init(word.word, type, at: home, home: home, said: true), of: i, off: off, row: own, home: Place(u: home.u + off.x * home.size, v: home.v + foot - off.y * home.size, size: home.size)))
            }
        }
        return stones
    }

    /// The type in a break: it runs on by itself, line under line of the
    /// same words, in over the floor, over its edge and up the walls. Where
    /// it crosses the room each part of the music pulls at it, up the wall
    /// and back over the edge; after a while the rows run against each other
    /// round the corner too. Before the singing comes back nothing follows
    /// any more, and the last of it goes up and out ever quicker.
    struct Belt {
        var eye: Eye
        /// How far it has run, and from one line to the next.
        var run = 0.0, every: Double
        /// How many lines of it there are, and how far those behind the first have come in from under the picture.
        var lines = 1, inward = 1.0
        /// With no line before it, it starts on the floor.
        var under = 0.0
        /// How far the music pulls, and how far the rows go to the side.
        var pull = 0.0, side = 0.0
        private let rest: PosterRest

        @MainActor init(_ plan: Plan, opens: Bool, seen eye: Eye, on rest: PosterRest) {
            self.rest = rest
            let u = rest.since, brisk = min(1, max(0.45, rest.span / 5)), pace = 0.10, foot = CornerLayout.foot, stage = rest.room
            every = plan.tall + 0.032
            under = opens ? plan.tall + foot + before : 0
            /// Off from rest, then evenly. (A short opening sees less of it.)
            func ran(_ u: Double) -> Double { pace * (max(0, u) - 1.2 * (1 - exp(-max(0, u) / 1.2))) + (opens ? (plan.tall + foot + before) * min(1, rest.span / 3) * CornerLayout.glide(u, 2.4 * brisk) : 0) }
            run = ran(u)
            inward = CornerLayout.glide(u - 0.1, 1.7 * brisk)
            var about = plan.open
            about.at[0] = 0.21 * sin(0.27 * u)
            // The eye goes up and down; where the walls stand stays where it is.
            let high = about.at[1] * (1 + 0.20 * sin(0.21 * u))
            about.at[5] -= (high - about.at[1]) * about.at[3] / about.at[2]; about.at[1] = high
            self.eye = opens ? about : .between(eye, about, Easing.smoothstep(u / (2.6 * brisk)))
            // How far down the floor is seen; and how far a line has to be up it to be the last that comes.
            let floor = 0.46, late = 0.30 * min(1, rest.span / 4)
            var on = 1.0
            if rest.gives.isFinite {
                let takes = min(2.4, 0.46 * rest.span), from = rest.span - takes, x = min(1, max(0, (u - from) / (takes - 0.03)))
                lines = max(1, Int(((foot + plan.tall - under + ran(from) + late) / every).rounded(.down)) + 1)
                let strip = CornerLayout.strip(stage), top = Lens(about).height(at: 0.7 * strip.lowerBound + 0.3 * strip.upperBound)
                run = min(run, ran(from)) + max(0, top + Double(lines - 1) * every + under - foot - ran(from)) * x * x * (0.45 + 0.55 * x)
                on = 1 - Easing.smoothstep(x / 0.5)
            } else { lines = Int(((foot + plan.tall - under + run + floor) / every).rounded(.down)) + 1 }
            pull = 0.13 * Easing.smoothstep((u - 0.2) / (2.2 * brisk)) * on
            side = 0.17 * sin(0.33 * max(0, u - 3.5)) * Easing.smoothstep((u - 3.5) / 3) * on
        }

        /// Where a letter is in one of the lines. The first of them is the
        /// line itself as it was left (`stood`: its word there).
        func pose(of stone: Stone, _ line: Int, _ rows: Int, _ stood: Pose, first: Bool) -> Pose {
            var pose = Pose(place: stone.home, opacity: 1, ink: 1, above: 1)
            if line == 0, first {
                pose = stood
                pose.place.u += stone.off.x * stood.place.size; pose.place.v -= stone.off.y * stood.place.size
                pose.above = max(stood.above, min(1, run / 0.12)); pose.ink = 1
            } else { pose.place.v -= Double(line) * every + under + (1 - inward) * 0.46 }
            pose.place.u += (stone.row + line * rows) % 2 == 0 ? side : -side
            pose.place.v += run + pulls(pose.place.u)
            return pose
        }

        /// How far the music has pulled what is at `u` along the strip.
        func pulls(_ u: Double) -> Double {
            guard pull > 0 else { return 0 }
            // (Evenly from one letter to the next: rows that part there would run into each other.)
            let slot = min(1, max(0, u + 0.5)), v = [-0.12, -0.06, 0, 0.06, 0.12].reduce(0) { $0 + rest.voice(slot + $1) } / 5
            // (The lowest beats all the time, and moves whole letters in and out of the light: less of it.)
            return pull * (0.62 + 0.38 * Easing.smoothstep(slot / 0.45)) * (v - 0.12)
        }
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let plan = before ?? after, !plan.words.isEmpty else { return }
        let opens = before == nil
        // The line's own last moment, going on.
        var stage = PosterStage(time: rest.time, line: plan.line, exitStart: rest.takes, room: rest.room, reduceMotion: rest.reduceMotion, rests: true)
        if rest.reduceMotion {
            // It stands there, and is only faded.
            if opens { stage.time = plan.line.end + 1 }
            let there = (opens ? Easing.smoothstep(rest.since / min(0.8, 0.3 * rest.span)) : 1) * (rest.gives.isFinite ? Easing.smoothstep((rest.left - 0.02) / min(0.8, 0.3 * rest.span)) : 1)
            let now = moment(plan, before: nil, after: nil, on: stage), lens = Lens(now.eye)
            for i in plan.words.indices { put(plan.words[i], pose(of: i, in: plan, now, on: stage), there, lens, plan.room, &pen) }
            if !opens { answers(plan, now, on: stage, there, lens, &pen) }
            return
        }
        let now = moment(plan, before: nil, after: nil, on: stage), belt = Belt(plan, opens: opens, seen: now.eye, on: rest), lens = Lens(belt.eye), rows = (plan.stones.map(\.row).max() ?? 0) + 1
        if !opens {
            var gone = now
            gone.answers = now.answers.map { $0 + belt.run }
            answers(plan, gone, on: stage, 1, lens, &pen, above: min(1, belt.run / 0.12), pulls: belt.pulls)
        }
        let stood = plan.words.indices.map { pose(of: $0, in: plan, now, on: stage) }
        for line in 0..<belt.lines {
            for stone in plan.stones {
                let pose = belt.pose(of: stone, line, rows, stood[stone.of], first: !opens)
                // What still lies on the floor is fainter: the rows on the walls are the ones to read.
                put(stone.letter, pose, 0.36 + 0.64 * Easing.smoothstep((pose.place.v + 0.10) / 0.16), lens, plan.room, &pen)
            }
        }
    }
}
