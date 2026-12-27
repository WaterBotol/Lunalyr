import SwiftUI
import simd

/// Strobe: a swing caught by a strobe light. Each word comes in on a long
/// arc and leaves itself behind at every flash, darker the longer ago; as it
/// lands the copies rush up into it and it stands alone. When there is time
/// the whole line swings in at its end, row by row.
///
/// Nothing here blinks: a copy, once left, stands until it is gathered up.
/// Copies are the word's own outline, kept, under a plain transform: one
/// opaque fill each. Where they stand is a matter of angles and not of
/// frames, so it is one picture at 60 and at 120 a second.
///
/// A word's reading is its echo in letters that can be read: as wide as the
/// word, in the tone of its first copy, it swings in from the other side and
/// the two meet. A voice behind the lead is all echo: where the lead's copies
/// rush up into it and it stands clean, an answer keeps every one it has
/// left, down over the edge of the picture. And in a break the line's letters
/// are pendulums (`rest`).
enum StrobeLayout: PosterLayout {
    static let timing = LyricComposition.strobe.posterTiming!
    static let restShare = 0.12
    nonisolated static let sets: PosterSets = .all

    // MARK: The swing

    /// A swing about a point far above or below the picture. Angles are in
    /// radians along it: 0 is home, less is before, more is beyond.
    struct Arc {
        /// Hung from above, as a pendulum, or going over the top of a hill.
        var over: Bool
        /// 1 from left to right, -1 the other way.
        var way: Double
        var radius: Double

        /// Where what rests about `centre` is at `angle`: turned with the
        /// swing, and a little smaller the further out.
        func place(_ angle: Double, about centre: PosterPoint) -> CGAffineTransform {
            guard angle != 0 else { return .identity }
            let turn = (over ? -1 : 1) * way * angle, size = max(0.3, 1 - 0.26 * abs(angle)), c = cos(turn), s = sin(turn), side = over ? -1.0 : 1.0
            let x = centre.x + side * radius * s, y = centre.y + side * radius * (1 - c)
            return CGAffineTransform(a: size * c, b: size * s, c: -size * s, d: size * c,
                                     tx: x - size * (c * centre.x - s * centre.y), ty: y - size * (s * centre.x + c * centre.y))
        }
    }

    /// Away quickly, softly home, and home for good: a spring's tail would
    /// keep a word stirring while it is read.
    nonisolated static func glide(_ x: Double) -> Double {
        let t = pow(min(1, max(0, x)), 0.70)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    // MARK: The plan

    struct Plan {
        struct Spot {
            var word: PosterLine.Word, type: PosterType
            /// Its baseline's start, and an em.
            var at: PosterPoint, size: Double
            var row: Int
            /// Its outline and its tile's where it rests, on the stage.
            var path: Path, tile: Path, box: CGRect
            /// Its reading there.
            var under: Under? = nil
            struct Under { var type: PosterType, at: PosterPoint, size: Double, path: Path, box: CGRect }
        }
        /// What of its words is in a piece.
        enum Part { case all, words, readings }
        /// What swings as one.
        struct Piece {
            var part = Part.all
            var spots: Range<Int>
            var path: Path, tile: Path, box: CGRect
            var arc: Arc
            /// The angle at which it is off the picture, and between two flashes.
            var clears: Double, step: Double
            /// At most so many copies of it, and as far out as it ever starts.
            var copies: Int, reach = Double.infinity
            var centre: PosterPoint { PosterPoint(box.midX, box.midY) }
        }
        /// What stands on the stage together: a word, a few quick ones, or
        /// at the end the whole line.
        struct Stop {
            var spots: [Spot]
            /// How it comes, and how it goes: all of it as one.
            var comes: [Piece], goes: Piece
        }
        var line: PosterLine, room: PosterRoom
        var stops: [Stop]
        /// The line as a whole, where that is not the only stop.
        var whole: Stop?
        var replies: [Reply] = []
        /// Its letters in a break, which begins from what stands at its end: the whole line, or its last words alone.
        @MainActor func dance(whole all: Bool) -> Dance {
            guard let last = stops.last else { return Dance() }
            return all ? together { StrobeLayout.dance(whole ?? last, of: whole ?? last, line, room) } : alone { StrobeLayout.dance(last, of: whole ?? last, line, room) }
        }
        private let together = Later<Dance>(), alone = Later<Dance>()
    }

    /// A voice behind the lead: its words as one piece, below the lead or over
    /// it, when it comes and is let go of, and the line it is, for its colours.
    struct Reply {
        var spots: [Plan.Spot], piece: Plan.Piece, line: PosterLine
        var comes: Coming, leaves: Double
    }

    /// Which words stand together. One by one, unless they come so fast that
    /// the stage would turn over more than three times a second, which some
    /// eyes cannot take: then a few stand together for half a second or more.
    static func stops(_ line: PosterLine) -> [Range<Int>] {
        guard line.timed else { return line.words.isEmpty ? [] : [0..<line.words.count] }
        var all: [Range<Int>] = [], from = 0
        while from < line.words.count {
            var to = from + 1
            func lasts() -> Double { line.words[to].start - line.words[from].start }
            if to < line.words.count, lasts() < line.real(0.345) {
                let least = line.real(lasts() < line.real(0.24) ? 0.6 : 0.46)
                while to < line.words.count, to - from < 5, lasts() < least { to += 1 }
            }
            all.append(from..<to); from = to
        }
        return all
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let face = PosterFace.named("Futura-CondensedExtraBold")
        let written = line.words.contains { LyricScript.keepsSyllables($0.text) }
        let types = line.words.map { PosterType.set($0.text.uppercased(), face, tracking: written ? 0.02 : 0, curve: written ? 8 : 14) }
        let unders = line.words.indices.map { reading(line.words[$0], as: types[$0]) }
        // A word by itself wants more of the screen's width than a block does.
        let wide = room.wide, spare = line.loud ? wide.width * 0.02 : (wide.width - room.block.width) / 4
        let area = wide.insetBy(dx: spare, dy: wide.height * 0.025)
        let stands = stops(line)
        var stops: [Plan.Stop] = []
        // While another voice is heard the lead keeps to the upper part, and that has the lower.
        let answers = line.answers.indices.map { i -> (from: Double, until: Double) in
            let own = line.answers[i], next = i + 1 < line.answers.count ? line.answers[i + 1].start - 0.30 : .infinity
            return (own.start - 0.26, max(own.start + 0.3, min(max(own.end + 0.25, own.start + 0.9), next)))
        }
        let upper = CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height * 0.70), lower = CGRect(x: area.minX, y: area.minY + area.height * 0.77, width: area.width, height: area.height * 0.23)
        func space(from: Double, until: Double) -> CGRect { answers.contains { $0.from < until - 0.05 && $0.until + 0.15 > from } ? upper : area }
        // The four corners take turns, a line beginning one on from the line
        // before; and a line never goes out where the next one comes in.
        let first = abs(line.seed) % 4, count = stands.count + (stands.count > 1 ? 1 : 0)
        func side(_ stop: Int) -> Int { (first + stop - (stop == count - 1 && stop % 4 == 3 ? 2 : 0)) % 4 }
        for (index, words) in stands.enumerated() {
            let spots = set(words.map { (line.words[$0], types[$0], unders[$0]) }, in: !line.timed ? answers.isEmpty ? area : upper : space(from: line.words[words.lowerBound].start - 0.2, until: words.upperBound < line.words.count ? line.words[words.upperBound].start : .infinity), square: written, rightToLeft: line.rightToLeft)
            stops.append(line.timed ? stop(spots, side: side(index), room: room, rightToLeft: line.rightToLeft) : rows(spots, side: side(index), room: room))
        }
        var whole: Plan.Stop?
        if line.timed, stands.count > 1 {
            whole = rows(set(line.words.indices.map { (line.words[$0], types[$0], unders[$0]) }, in: closing(answers, line, area, upper), square: written, rightToLeft: line.rightToLeft), side: side(count - 1), room: room)
        }
        let replies = line.answers.indices.map { i in reply(line, i, answers[i], in: lower, side: side(max(0, stops.lastIndex { $0.spots[0].word.start <= line.answers[i].start } ?? 0)), room: room) }
        return Plan(line: line, room: room, stops: stops, whole: whole, replies: replies)
    }

    /// Where the whole line stands at its end: over an answer that is still to be heard then.
    private static func closing(_ answers: [(from: Double, until: Double)], _ line: PosterLine, _ area: CGRect, _ upper: CGRect) -> CGRect {
        answers.contains { $0.until > (line.words.last?.start ?? 0) + 0.3 } ? upper : area
    }

    // MARK: What goes with the words

    /// A word's reading, in the cut whose letters come nearest to filling the word's width: its em against the word's.
    private static func reading(_ word: PosterLine.Word, as type: PosterType) -> (type: PosterType, em: Double)? {
        guard let text = word.reading?.uppercased() else { return nil }
        let slim = PosterType.set(text, PosterFace.named("Futura-CondensedExtraBold"), tracking: 0.01, curve: 9), wide = type.box.width
        if wide / slim.box.width < 0.62 || PosterFace.own != nil { return (slim, min(0.62, wide / slim.box.width)) }
        let broad = PosterType.set(text, PosterFace.named("Futura-Bold"), tracking: 0.01, curve: 9)
        return (broad, min(0.58, wide / broad.box.width))
    }

    /// An answer: over a hill, so that what it leaves behind goes down out of the lead's way.
    private static func reply(_ line: PosterLine, _ i: Int, _ time: (from: Double, until: Double), in area: CGRect, side: Int, room: PosterRoom) -> Reply {
        let answer = line.answers[i], face = PosterFace.named("Futura-CondensedExtraBold"), way = side % 4 < 2 ? -1.0 : 1
        let words = answer.words.map { word in (word, PosterType.set(word.text.uppercased(), face, tracking: 0.01, curve: 10), nil as (type: PosterType, em: Double)?) }
        // To the side it is on its way to: its echoes have the other.
        let narrow = CGRect(x: area.midX - 0.36 * area.width + way * 0.10 * area.width, y: area.minY, width: 0.72 * area.width, height: area.height)
        let spots = set(words, in: narrow, square: false, rightToLeft: line.rightToLeft)
        var piece = piece(spots, spots.indices, Arc(over: false, way: way, radius: 0.92 * room.screen.width), step: 0.055, copies: 9, room)
        piece.reach = min(piece.clears + 0.2, 0.9)
        var own = line
        own.words = answer.words; own.answers = []; own.timed = true; own.seed = line.seed &+ answer.after + 2
        return Reply(spots: spots, piece: piece, line: own, comes: swing(piece, time.from, answer.start + 0.02, room), leaves: time.until)
    }

    private static func arc(_ side: Int, _ room: PosterRoom) -> Arc {
        let over = side % 2 == 0
        return Arc(over: over, way: side % 4 < 2 ? 1 : -1, radius: (over ? 0.87 : 0.72) * room.screen.width)
    }

    private static func piece(_ spots: [Plan.Spot], _ range: Range<Int>, _ arc: Arc, step: Double, copies: Int, reach: Double = .infinity, _ room: PosterRoom, part: Plan.Part = .all) -> Plan.Piece {
        var path = Path(), tile = Path(), box = CGRect.null
        for spot in spots[range] {
            if part != .readings { path.addPath(spot.path); tile.addPath(spot.tile); box = box.union(spot.box) }
            if part != .words, let under = spot.under { path.addPath(under.path); box = box.union(under.box); if part == .readings { tile.addPath(under.path) } }
        }
        var piece = Plan.Piece(part: part, spots: range, path: path, tile: tile, box: box, arc: arc, clears: 0, step: step, copies: copies, reach: reach)
        let seen = CGRect(x: room.screen.minX, y: band(room)[0].y, width: room.screen.width, height: band(room)[9].y - band(room)[0].y)
        while piece.clears < 1.5, box.applying(arc.place(-piece.clears, about: piece.centre)).intersects(seen) { piece.clears += 0.05 }
        return piece
    }

    /// Words sung one after the other: each comes by itself, all go as one.
    private static func stop(_ spots: [Plan.Spot], side: Int, room: PosterRoom, rightToLeft: Bool) -> Plan.Stop {
        let long = arc(side, room), rows = (spots.map(\.row).max() ?? 0) + 1, right = rightToLeft ? -1.0 : 1.0
        let comes = spots.indices.flatMap { i -> [Plan.Piece] in
            guard spots[i].under != nil else { return [word(i, .all)] }
            // Its reading comes to meet it, the other way round.
            var own = word(i, .words)
            let arc = Arc(over: !own.arc.over, way: -own.arc.way, radius: 0.5 * room.screen.width)
            own.part = .words
            return [own, piece(spots, i..<i + 1, arc, step: 0.09, copies: 4, reach: 0.42, room, part: .readings)]
        }
        func word(_ i: Int, _ part: Plan.Part) -> Plan.Piece {
            if i == 0 { return piece(spots, 0..<1, long, step: 0.14, copies: 7, room, part: part) }
            // From the side where nothing stands yet, on a short arc.
            let follows = spots[i - 1].row == spots[i].row, upper = rows == 1 ? i % 2 == 0 : Double(spots[i].row) < Double(rows - 1) / 2
            return piece(spots, i..<i + 1, Arc(over: upper, way: follows ? -right : right, radius: 0.5 * room.screen.width), step: 0.10, copies: 3, reach: 0.38, room, part: part)
        }
        return Plan.Stop(spots: spots, comes: comes, goes: piece(spots, spots.indices, long, step: spots.count > 1 ? 0.22 : 0.16, copies: spots.count > 1 ? 3 : 5, room))
    }

    /// A whole line: its rows come together from either side, the upper ones
    /// from above and the lower from below, so that none crosses another.
    private static func rows(_ spots: [Plan.Spot], side: Int, room: PosterRoom) -> Plan.Stop {
        let count = (spots.map(\.row).max() ?? 0) + 1, long = arc(side, room)
        let comes = (0..<count).map { r -> Plan.Piece in
            let own = spots.firstIndex { $0.row == r }!..<spots.lastIndex { $0.row == r }! + 1
            let over = count == 1 ? long.over : Double(r) < Double(count - 1) / 2 || (2 * r == count - 1 && long.over)
            return piece(spots, own, Arc(over: over, way: r % 2 == 0 ? long.way : -long.way, radius: 1.5 * room.screen.width), step: 0.07, copies: max(2, min(6, 12 / count)), room)
        }
        return Plan.Stop(spots: spots, comes: comes, goes: piece(spots, spots.indices, long, step: 0.19, copies: 4, room))
    }

    /// Words in rows as wide as `area`, as many rows as give the largest
    /// type, about its middle.
    static func set(_ words: [(word: PosterLine.Word, type: PosterType, under: (type: PosterType, em: Double)?)], in area: CGRect, square: Bool, rightToLeft: Bool) -> [Plan.Spot] {
        guard !words.isEmpty else { return [] }
        let gap = square ? 0.18 : 0.24, inks = words.map { $0.type.box.width }
        // Round letters go a hair past a capital; only what goes well past it needs more room.
        let heads = words.map { -$0.type.box.minY - $0.type.cap < 0.04 ? $0.type.cap : -$0.type.box.minY }, lows = words.map { $0.type.box.maxY > 0.04 ? $0.type.box.maxY : 0 }
        // (A reading stands under its word, its own height below it.)
        let feet = zip(words, lows).map { word, low in word.under.map { low + 0.11 + ($0.type.box.maxY > 0.04 ? $0.type.box.height : $0.type.cap) * $0.em } ?? low }
        var best: (score: Double, rows: [Range<Int>], ems: [Double], space: Double) = (-1, [], [], 0)
        for count in 1...min(8, words.count) {
            let rows = PosterRows.share(inks.map { $0 + gap }, count)
            let widths = rows.map { row in row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1) }
            let least = area.width / (widths.max() ?? 1)
            // No row out of all proportion to the others.
            var ems = widths.map { min(area.width / $0, least * (square ? 1.4 : 2.6)) }
            var talls = zip(rows, ems).map { row, em in ((row.map { heads[$0] }.max() ?? 0.7) + (row.map { feet[$0] }.max() ?? 0)) * em }
            var space = max(0.10 * talls.reduce(0, +) / Double(rows.count), 0.11 * (ems.max() ?? 0))
            let fit = min(1, area.height / (talls.reduce(0, +) + space * Double(rows.count - 1)))
            ems = ems.map { $0 * fit }; talls = talls.map { $0 * fit }; space *= fit
            let ink = zip(zip(widths, ems), talls).reduce(0) { $0 + $1.0.0 * $1.0.1 * $1.1 }
            let score = ink / pow(max(1, (ems.max() ?? 1) / (ems.min() ?? 1) / 1.8), 0.8)
            if score > best.score { best = (score, rows, ems, space) }
        }
        let talls = zip(best.rows, best.ems).map { row, em in (head: (row.map { heads[$0] }.max() ?? 0.7) * em, foot: (row.map { feet[$0] }.max() ?? 0) * em) }
        var y = area.midY - (talls.reduce(0) { $0 + $1.head + $1.foot } + best.space * Double(best.rows.count - 1)) / 2
        var spots: [Plan.Spot] = []
        for (r, row) in best.rows.enumerated() {
            let em = best.ems[r], full = (row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1)) * em
            var x = area.midX - full / 2
            y += talls[r].head
            for i in rightToLeft ? row.reversed() : Array(row) {
                let type = words[i].type, at = PosterPoint(x - type.box.minX * em, y)
                let path = outline(type, at: at, em)
                let box = CGRect(x: at.x + type.box.minX * em, y: at.y + type.box.minY * em, width: type.box.width * em, height: type.box.height * em)
                // Never onto a neighbour's: rows here stand close.
                let margin = min(0.07 * em, best.rows.count > 1 ? best.space * 0.42 : .infinity)
                spots.append(.init(word: words[i].word, type: type, at: at, size: em, row: r, path: path, tile: Path(box.insetBy(dx: -margin, dy: -margin)), box: box))
                if let under = words[i].under {
                    let size = under.em * em, head = under.type.box.maxY > 0.04 ? -under.type.box.minY : under.type.cap
                    let at = PosterPoint(rightToLeft ? box.maxX - under.type.box.maxX * size : x - under.type.box.minX * size, y + (lows[i] + 0.11) * em + head * size)
                    spots[spots.count - 1].under = .init(type: under.type, at: at, size: size, path: outline(under.type, at: at, size), box: CGRect(x: at.x + under.type.box.minX * size, y: at.y + under.type.box.minY * size, width: under.type.box.width * size, height: under.type.box.height * size))
                }
                x += (inks[i] + gap) * em
            }
            y += talls[r].foot + best.space
        }
        return spots.sorted { $0.word.id < $1.word.id }
    }

    private static func outline(_ type: PosterType, at: PosterPoint, _ em: Double) -> Path {
        var path = Path()
        for letter in type.letters {
            for contour in letter.outline {
                path.addLines(contour.map { CGPoint(x: at.x + ($0.x + letter.x) * em, y: at.y + $0.y * em) }); path.closeSubpath()
            }
        }
        return path
    }

    // MARK: The show

    /// One piece's way home.
    struct Coming {
        var start: Double, lands: Double
        /// How far out it starts, and whether that is on the picture
        /// already: then it comes up out of nothing there.
        var angle: Double, fades: Bool
        /// When the copies set out after it, and when they are all home.
        var gathers: Double, gathered: Double
    }
    /// The stage turning to what comes next: all that stands swings on and out.
    struct Going { var start: Double, span: Double }
    /// Something drawn: where it is, and for a copy how long ago it was left (0 to 1).
    struct Pose {
        var place: CGAffineTransform, age: Double, opacity: Double
        /// A word on its way out is on its way to being a copy: how far (0
        /// to 1); and one still far out has yet to come out of being one.
        var past = 0.0
        /// How far on its way out it is, for the colour that is still crossing it.
        var leaves = 0.0
    }

    /// A line's stops in time. The line before and the line after work the
    /// hand-over out of the same two plans.
    struct Show {
        struct Act { var stop: Plan.Stop, comes: [Coming], goes: Going? }
        var acts: [Act]
        /// Leaving with nothing after it.
        var ends: Double?
        /// When the answers leave at the latest.
        var clears = Double.infinity
        var still: Bool

        init(_ plan: Plan, after: Plan?, comes: Double?, goes: Double?, exit: Double, still: Bool) {
            self.still = still
            let line = plan.line
            acts = plan.stops.map { stop in Act(stop: stop, comes: stop.comes.map { StrobeLayout.coming($0, stop, line, room: plan.room, from: comes, still: still) }, goes: nil) }
            for i in acts.indices.dropFirst() { acts[i - 1].goes = Show.going(acts[i].comes[0]) }
            guard !acts.isEmpty else { return }
            let next = goes.flatMap { goes in after.flatMap { after in after.stops.first.map { StrobeLayout.coming($0.comes[0], $0, after.line, room: after.room, from: goes, still: still) } } }
            let turn = next?.start ?? goes ?? exit
            clears = next == nil && goes == nil ? .infinity : turn
            if let whole = plan.whole, !still, let last = line.words.last {
                // Once the last word has been read, or better sung, if the
                // line can then still be read itself.
                let lead = 0.30, read = PosterWhole.read(line), start = max(read, min(last.end - 0.1, turn - lead - 0.65))
                if PosterWhole.fits(line, from: read, move: lead + 0.10, leaves: turn, last: next == nil && goes == nil) {
                    let coming = whole.comes.map { StrobeLayout.swing($0, start, start + lead, plan.room) }
                    acts[acts.count - 1].goes = Show.going(coming[0])
                    acts.append(Act(stop: whole, comes: coming, goes: nil))
                }
            }
            if let next { acts[acts.count - 1].goes = Show.going(next) } else if let goes { acts[acts.count - 1].goes = Going(start: goes, span: 0.3) } else { ends = exit }
        }
        fileprivate static func going(_ next: Coming) -> Going { Going(start: next.start, span: max(0.24, (next.lands - next.start) / 0.66)) }

        /// How far on its way out a stop is, in radians.
        func out(_ act: Act, at t: Double) -> Double {
            if let goes = act.goes {
                if still { return t >= goes.start ? 9 : 0 }
                return t <= goes.start ? 0 : (act.stop.goes.clears + 0.2) * StrobeLayout.glide((t - goes.start) / max(0.12, goes.span * 0.8))
            }
            guard let ends, t > ends, !still else { return 0 }
            return 0.5 * pow(t - ends, 2) / 0.1
        }
        func shows(_ act: Act, at t: Double) -> Bool { t >= act.comes[0].start && (act.goes.map { t < $0.start + $0.span } ?? true) }

        /// The words of piece `p` themselves; nil before they come and once they are gone.
        func pose(of p: Int, in act: Act, at t: Double) -> Pose? {
            let piece = act.stop.comes[p], comes = act.comes[p]
            guard t >= comes.start, shows(act, at: t) else { return nil }
            let out = out(act, at: t)
            guard out < act.stop.goes.clears + 0.19 else { return nil }
            var place = act.stop.goes.arc.place(out, about: act.stop.goes.centre)
            let past = Easing.smoothstep(out / 0.25)
            guard !still, t < comes.lands else { return Pose(place: place, age: 0, opacity: 1, past: past, leaves: past) }
            let far = comes.angle * (1 - StrobeLayout.glide((t - comes.start) / (comes.lands - comes.start)))
            place = piece.arc.place(-far, about: piece.centre).concatenating(place)
            return Pose(place: place, age: 0, opacity: comes.fades ? Easing.smoothstep((t - comes.start + 0.008) / (0.3 * (comes.lands - comes.start))) : 1,
                        // Out by the edge it is not yet at its full light, so that little flares up there; it is long before it lands.
                        past: piece.reach < .infinity ? past : max(past, 0.7 * Easing.smoothstep((far - 0.05) / 0.4)), leaves: past)
        }
        /// What piece `p` has left behind coming in, the oldest first.
        func left(by p: Int, in act: Act, at t: Double) -> [Pose] {
            let piece = act.stop.comes[p], comes = act.comes[p]
            guard !still, t > comes.start, t < comes.gathered else { return [] }
            let lead = -comes.angle * (1 - StrobeLayout.glide((t - comes.start) / (comes.lands - comes.start)))
            let home = 1 - StrobeLayout.glide((t - comes.gathers) / (comes.gathered - comes.gathers))
            let on = act.stop.goes.arc.place(out(act, at: t), about: act.stop.goes.centre)
            let count = min(piece.copies, Int((comes.fades ? comes.angle * 0.74 : piece.clears) / piece.step))
            guard count > 0 else { return [] }
            return stride(from: count, through: 1, by: -1).compactMap { k in
                let stands = -Double(k) * piece.step
                guard stands < lead else { return nil }
                return Pose(place: piece.arc.place(stands * home, about: piece.centre).concatenating(on), age: count > 1 ? Double(k - 1) / Double(count - 1) : 0, opacity: 1)
            }
        }
        /// A voice behind the lead: itself, once it comes, and what it has left behind, the oldest first; all of that stays until it leaves.
        func poses(of reply: Reply, at t: Double) -> (own: Pose?, left: [Pose]) {
            let piece = reply.piece, comes = reply.comes, leaves = min(reply.leaves, clears)
            if still {
                let from = acts.flatMap { $0.stop.spots }.last { $0.word.start <= reply.comes.lands }?.word.start ?? comes.lands
                return (t >= from && t < reply.leaves + 0.1 ? Pose(place: .identity, age: 0, opacity: 1) : nil, [])
            }
            guard t >= comes.start, comes.start < clears - 0.05, t < leaves + 0.5 else { return (nil, []) }
            let lead = -comes.angle * (1 - StrobeLayout.glide((t - comes.start) / (comes.lands - comes.start)))
            // It goes on the way it came, and all of them after it.
            let off = t > leaves ? (piece.clears + 0.3) * pow((t - leaves) / 0.42, 2) : 0
            let own = Pose(place: piece.arc.place(lead + off, about: piece.centre), age: 0, opacity: comes.fades ? Easing.smoothstep((t - comes.start) / 0.08) : 1, past: Easing.smoothstep(off / 0.25))
            let left = stride(from: piece.copies, through: 1, by: -1).compactMap { k -> Pose? in
                let stands = -Double(k) * piece.step
                guard stands < lead, -stands < comes.angle else { return nil }
                return Pose(place: piece.arc.place(stands + off * (1 + 0.05 * Double(k)), about: piece.centre), age: Double(k - 1) / Double(max(1, piece.copies - 1)), opacity: 1)
            }
            return (own, left)
        }
        /// What a stop leaves behind going out: one where it stood, and on.
        func left(goingOut act: Act, at t: Double) -> [Pose] {
            guard !still, let goes = act.goes, t > goes.start, t < goes.start + goes.span else { return [] }
            let piece = act.stop.goes, lead = out(act, at: t), far = piece.clears + 0.2, off = StrobeLayout.glide((t - goes.start - 0.30 * goes.span) / (0.62 * goes.span))
            return (0..<piece.copies).compactMap { k in
                let stands = Double(k) * piece.step
                guard lead > stands + 0.01, off < 0.98 else { return nil }
                return Pose(place: piece.arc.place(stands + (far - stands) * off, about: piece.centre), age: 1 - 0.75 * Double(k) / Double(max(1, piece.copies - 1)), opacity: 1)
            }
        }
    }

    /// How piece `piece` of a line's stop comes home: just as its first word
    /// is sung. `from`: when the stage is handed over; with none, the line is
    /// first drawn a moment before it is sung.
    nonisolated static func coming(_ piece: Plan.Piece, _ stop: Plan.Stop, _ line: PosterLine, room: PosterRoom, from: Double?, still: Bool) -> Coming {
        let word = stop.spots[piece.spots.lowerBound].word, i = word.id, onset = word.start
        if piece.part == .readings, !still {
            // Just after its word, and there with it.
            var own = piece
            own.part = .words; own.reach = .infinity
            let with = coming(own, stop, line, room: room, from: from, still: still), next = i + 1 < line.words.count && line.timed ? line.words[i + 1].start - onset : 0.6, lands = with.lands + min(0.09, 0.2 * next)
            return swing(piece, max(with.start + 0.02, lands - 0.24), lands, room)
        }
        if still { return Coming(start: onset, lands: onset, angle: 0, fades: false, gathers: onset, gathered: onset) }
        var lead = 0.30, lands = onset - 0.02
        if line.timed {
            let gap = i + 1 < line.words.count ? line.words[i + 1].start - onset : 0.6, before = i > 0 ? onset - line.words[i - 1].start : 0.7
            // (0.66 of it until 27 Dec 2026: a word is there sooner now, from less far, and stands longer.)
            lead = max(0.115, 0.46 * min(0.40, 0.68 * min(gap, before)))
            // Quick words land on the voice and not before it, so that what
            // they turn out has been read; one that joins others turns out
            // nothing and may take its time.
            let quick = min(gap, before)
            lands += min(0.08, quick / 2) * (1 - Easing.smoothstep((quick - 0.20) / 0.13))
            if word.id != stop.spots[0].word.id { lead = min(0.19, max(0.10, 1.1 * quick)) }
        }
        // However fast they come, the word before has had half its time.
        let start = max(from ?? line.start - 0.04, lands - lead, word.id == stop.spots[0].word.id && i > 0 ? onset - (onset - line.words[i - 1].start) / 2 : -.infinity)
        return swing(piece, start, max(lands, start + (i == 0 || !line.timed ? 0.115 : 0.08)), room)
    }
    nonisolated static func swing(_ piece: Plan.Piece, _ start: Double, _ lands: Double, _ room: PosterRoom) -> Coming {
        // As far out as there is time for at one speed.
        let lead = lands - start, reach = 5.2 * room.screen.width * lead / piece.arc.radius, far = min(piece.reach, piece.clears + 0.2), angle = min(far, reach)
        return Coming(start: start, lands: lands, angle: angle, fades: angle < piece.clears, gathers: start + 0.60 * lead, gathered: start + 1.32 * lead)
    }

    // MARK: Drawing

    /// Gone where the menu bar is and where the corner cards are.
    nonisolated static func band(_ room: PosterRoom) -> [(y: Double, there: Double)] {
        let steps = [0, 0.25, 0.5, 0.75, 1], top = max(room.reach.height * 0.4, room.stage.height * 0.04), foot = max(room.reach.height * 0.55, room.stage.height * 0.04)
        return steps.map { (-top * (1 - $0), Easing.smoothstep($0)) } + steps.map { (room.stage.height + foot * $0, Easing.smoothstep(1 - $0)) }
    }

    /// A copy's colour: the word's, darker and deeper with its age (0 to 1);
    /// under dark type on a light wallpaper, paler.
    nonisolated static func shade(_ colour: SIMD3<Double>, _ age: Double, dark: Double) -> SIMD3<Double> {
        let light = pointwiseMin(SIMD3(repeating: 1), pointwiseMax(SIMD3(), colour)), power = 1.8 + 0.7 * age, strength = 0.63 - 0.35 * age, pale = 0.40 + 0.38 * age
        let deep = SIMD3(pow(light.x, power), pow(light.y, power), pow(light.z, power)) * strength
        return deep * (1 - dark) + (light + (1 - light) * pale) * dark
    }

    /// How far a reading's colour is on its way to that of its word's first copy: second to the word, and well over what answers it.
    /// (0.26 until 27 Dec 2026: "a slight increase in visual clarity on some of the busier" layouts.)
    nonisolated static let echoes = 0.15

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        draw(Show(here, after: after, comes: stage.comes, goes: stage.goes, exit: stage.exitStart, still: stage.reduceMotion), of: here, at: stage.time, fades: stage.fades, tiles: stage.tiles, with: &pen)
    }

    /// A line's words as they are in `show` at `t`.
    private static func draw(_ show: Show, of here: Plan, at t: Double, fades: Double, tiles: Bool, with pen: inout PosterPen) {
        let screen = here.room.screen, band = band(here.room)
        guard fades > 0.004 else { return }

        /// `crossing`: the shading of a word the colour is still crossing.
        func fill(_ path: Path, _ box: CGRect, _ pose: Pose, _ colour: Color, crossing: GraphicsContext.Shading? = nil) {
            let frame = box.applying(pose.place)
            guard frame.intersects(screen) else { return }
            var shading = crossing ?? .color(colour), copy = pen.context
            if frame.minY < band[4].y || frame.maxY > band[5].y, pose.place != .identity {
                if crossing != nil {
                    // One shading is all a word can have: for the few frames it goes out half in colour it is cut there instead.
                    copy.clip(to: Path(CGRect(x: screen.minX, y: band[2].y, width: screen.width, height: band[7].y - band[2].y)))
                } else {
                    // By place: upright on the stage, whatever way it is turned.
                    let back = pose.place.inverted(), top = band[0].y, foot = band[9].y
                    shading = .linearGradient(Gradient(stops: band.map { .init(color: colour.opacity($0.there), location: ($0.y - top) / (foot - top)) }),
                                              startPoint: CGPoint(x: screen.midX, y: top).applying(back), endPoint: CGPoint(x: screen.midX, y: foot).applying(back))
                }
            }
            copy.concatenate(pose.place); copy.opacity *= pose.opacity * fades
            pen.fill(path, shading, in: copy)
        }
        func plain(_ colour: Color) -> SIMD3<Double> { let c = colour.resolve(in: pen.context.environment); return SIMD3(Double(c.red), Double(c.green), Double(c.blue)) }
        /// A word's colour, gone the way of its copies as it goes out.
        func gone(_ colour: Color, _ pose: Pose, _ dark: Double) -> Color {
            guard pose.past > 0 else { return colour }
            let own = plain(colour), c = own + (shade(own, 0.1, dark: dark) - own) * pose.past
            return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
        }
        func copies(_ poses: [Pose], of piece: Plan.Piece, _ stop: Plan.Stop) {
            guard !poses.isEmpty else { return }
            let sample = pen.coat(stop.spots[(piece.spots.lowerBound + piece.spots.upperBound - 1) / 2].word).sample, own = plain(tiles ? pen.ink.tileColour : sample.sung)
            // A word still grey, waiting for its colour, needs them darker to stand out.
            let deep = sample.sweeps && !tiles ? 1 - 0.18 * (1 - pen.ink.dark) : 1
            for pose in poses {
                let c = shade(own, pose.age, dark: tiles ? 0 : pen.ink.dark) * deep
                fill(tiles ? piece.tile : piece.path, piece.box, pose, Color(.sRGB, red: c.x, green: c.y, blue: c.z))
            }
        }

        /// How a reading, and an answer's word before it is sung, stand back: a third of the way to being a copy.
        func echo(_ colour: Color, _ part: Double) -> Color {
            let own = plain(colour), c = own + (shade(own, 0, dark: pen.ink.dark) - own) * part
            return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
        }

        // Under the lead's words, whatever they do.
        for (i, reply) in here.replies.enumerated() {
            let (own, left) = show.poses(of: reply, at: t)
            // (With Reduce Motion one steps out for the next where they have one time.)
            if show.still, i + 1 < here.replies.count, show.poses(of: here.replies[i + 1], at: t).own != nil { continue }
            guard let own, let last = reply.spots.last else { continue }
            let voice = PosterPen(context: pen.context, ink: pen.ink, line: reply.line, time: show.still ? reply.line.end + 1 : t, scale: pen.scale, still: show.still, dry: pen.dry), light = plain(voice.coat(last.word).sample.sung)
            for pose in left { let c = shade(light, 0.15 + 0.85 * pose.age, dark: pen.ink.dark); fill(reply.piece.path, reply.piece.box, pose, Color(.sRGB, red: c.x, green: c.y, blue: c.z)) }
            for spot in reply.spots {
                // Each lights up as it is sung.
                let colour = voice.coat(spot.word).sample.sung, on = show.still ? 1 : Easing.smoothstep((t - spot.word.start + 0.05) / 0.12)
                fill(spot.path, spot.box, own, gone(echo(colour, 0.85 * (1 - on)), own, pen.ink.dark))
            }
        }
        for act in show.acts where show.shows(act, at: t) {
            copies(show.left(goingOut: act, at: t), of: act.stop.goes, act.stop)
            for p in act.stop.comes.indices { copies(show.left(by: p, in: act, at: t), of: act.stop.comes[p], act.stop) }
            for p in act.stop.comes.indices {
                guard let pose = show.pose(of: p, in: act, at: t) else { continue }
                let part = act.stop.comes[p].part
                for spot in act.stop.spots[act.stop.comes[p].spots] {
                    if part != .words, let under = spot.under {
                        var coat = pen.coat(spot.word, waiting: 1)
                        coat.sung += (1 - coat.sung) * pose.leaves
                        coat.sample.rest = gone(echo(coat.sample.rest, echoes), pose, pen.ink.dark); coat.sample.sung = gone(echo(coat.sample.sung, echoes), pose, pen.ink.dark)
                        fill(under.path, under.box, pose, coat.sung > 0 ? coat.sample.sung : coat.sample.rest,
                             crossing: coat.sample.sweeps && coat.sung > 0 && coat.sung < 1 ? pen.shading(coat, under.type) { under.at + $0 * under.size } : nil)
                    }
                    guard part != .readings else { continue }
                    if tiles {
                        fill(spot.tile, spot.box, pose, gone(pen.ink.tileColour, pose, 0))
                        fill(spot.path, spot.box, pose, pen.ink.tileText)
                    } else {
                        var coat = pen.coat(spot.word, waiting: 1)
                        // Turned out before it has been sung to its end, the colour runs on through it.
                        coat.sung += (1 - coat.sung) * pose.leaves
                        coat.sample.rest = gone(coat.sample.rest, pose, pen.ink.dark); coat.sample.sung = gone(coat.sample.sung, pose, pen.ink.dark)
                        fill(spot.path, spot.box, pose, coat.sung > 0 ? coat.sample.sung : coat.sample.rest,
                             crossing: coat.sample.sweeps && coat.sung > 0 && coat.sung < 1 ? pen.shading(coat, spot.type) { spot.at + $0 * spot.size } : nil)
                    }
                    for letter in spot.type.letters {
                        guard let box = letter.picture, !pen.dry else { continue }
                        var copy = pen.context
                        copy.concatenate(pose.place); copy.opacity *= pose.opacity * fades
                        copy.draw(Text(letter.text).font(.system(size: max(1, box.width * spot.size * 0.9))), at: CGPoint(x: spot.at.x + (letter.x + box.midX) * spot.size, y: spot.at.y + box.midY * spot.size))
                    }
                }
            }
        }
    }

    // MARK: A break

    /// The letters that swing in a break, in one row from side to side of the
    /// picture: the line's last words. What else stood there swings out first.
    struct Dance {
        struct Letter {
            var word: Int
            /// About its own middle, in ems; an emoji is drawn as text.
            var path: Path, picture: (text: String, size: Double)? = nil
            /// Its middle and its em where it stood, if it did, and on the row.
            var stood: Bool, from: PosterPoint, em: Double, at: PosterPoint
        }
        var letters: [Letter] = [], em = 0.0
        /// The rest as one, and what it is made of: words, and readings in their paler tone.
        var others: Plan.Piece? = nil, parts: [(path: Path, word: Int, echo: Bool)] = []
        var pictures: [(text: String, size: Double, at: PosterPoint)] = []
    }

    static func dance(_ stop: Plan.Stop, of all: Plan.Stop, _ line: PosterLine, _ room: PosterRoom) -> Dance {
        // The last words, as many as make a row of large letters; a short line again and again.
        var words: [Plan.Spot] = [], count = 0
        for spot in all.spots.reversed() {
            if count > 0, count + spot.type.letters.count > 14 { break }
            words.insert(stop.spots.first { $0.word.id == spot.word.id } ?? spot, at: 0); count += spot.type.letters.count
        }
        // (Letters that are written joined stay together.)
        let screen = room.screen, joined = line.rightToLeft && words.contains { $0.word.text.unicodeScalars.contains { !(0x590...0x5FF).contains($0.value) && LyricScript.isRightToLeft(String($0)) } }
        let times = !joined && count > 0 && count < 7 ? min(4, (8 + count) / count) : 1
        var letters: [Dance.Letter] = [], x = 0.0, places: [PosterPoint] = []
        for _ in 0..<times {
            for spot in line.rightToLeft ? words.reversed() : words {
                let type = spot.type, whole = joined ? [Array(type.letters.indices)] : type.letters.indices.sorted { type.letters[$0].x < type.letters[$1].x }.map { [$0] }
                for some in whole {
                    let ink = PosterType.inked(some.map { type.letters[$0] }), middle = PosterPoint(ink.midX, ink.midY)
                    var path = Path()
                    for i in some { for contour in type.letters[i].outline { path.addLines(contour.map { CGPoint(x: $0.x + type.letters[i].x - middle.x, y: $0.y - middle.y) }); path.closeSubpath() } }
                    letters.append(.init(word: spot.word.id, path: path, picture: some.count == 1 && type.letters[some[0]].picture != nil ? (type.letters[some[0]].text, ink.width * 0.9) : nil, stood: stop.spots.contains { $0.word.id == spot.word.id }, from: spot.at + middle * spot.size, em: spot.size, at: .zero))
                    places.append(PosterPoint(x + middle.x - type.box.minX, middle.y))
                }
                x += type.box.width + 0.26
            }
        }
        guard !letters.isEmpty else { return Dance() }
        let wide = x - 0.26, tall = words.map { max($0.type.cap, 0.5) }.max() ?? 0.75, em = min(0.92 * screen.width / wide, 0.25 * screen.height / tall)
        // Where so few letters leave room at the sides they stand further apart.
        let apart = letters.count > 1 ? min(0.45 * em, (0.90 * screen.width - wide * em) / Double(letters.count - 1)) : 0, long = wide * em + apart * Double(letters.count - 1)
        for i in letters.indices { letters[i].at = PosterPoint(screen.midX - long / 2 + places[i].x * em + apart * Double(i), screen.midY + (places[i].y + tall / 2) * em) }

        // All the rest: the words before those, and what is written with them.
        let rest = stop.spots.filter { spot in !words.contains { $0.word.id == spot.word.id } }
        var path = Path(), box = CGRect.null
        var dance = Dance(letters: letters, em: em)
        for spot in rest { path.addPath(spot.path); box = box.union(spot.box); dance.parts.append((spot.path, spot.word.id, false)) }
        for spot in rest { for letter in spot.type.letters { if let own = letter.picture { dance.pictures.append((letter.text, own.width * spot.size * 0.9, spot.at + PosterPoint(letter.x + own.midX, own.midY) * spot.size)) } } }
        for spot in stop.spots { if let under = spot.under { path.addPath(under.path); box = box.union(under.box); dance.parts.append((under.path, spot.word.id, true)) } }
        if !box.isNull {
            var piece = Plan.Piece(spots: rest.isEmpty ? stop.spots.indices.suffix(1) : 0..<rest.count, path: path, tile: Path(), box: box, arc: stop.goes.arc, clears: 0, step: 0.16, copies: 4)
            while piece.clears < 1.5, box.applying(piece.arc.place(-piece.clears, about: piece.centre)).intersects(screen) { piece.clears += 0.05 }
            dance.others = piece
        }
        return dance
    }

    /// Pendulums, a letter each, all of one length but for a little: let go
    /// together, those of the high notes gain on those of the low, so that one
    /// line of them turns into a wave, the wave into more and shorter ones, and
    /// these into none; and it is measured so that they are together again when
    /// the singing comes back. How far each swings is its part of the music.
    struct Pendulums {
        var count: Int, from: Double, until: Double
        /// They were there, as the line before, and are drawn out into their row first.
        var stands: Bool
        /// They leave together, on one swing; or one after the other for the next ones.
        var together: Bool

        /// How long they take into their row; when they start to swing, and when they are let go of.
        var draws: Double { stands ? min(1.7, 0.30 * (until - from)) : 0 }
        var starts: Double { from + (stands ? 0.62 * draws : 0.35) }
        var ends: Double { until - (together ? 0.46 : 0) }
        /// So many half swings, which take them back to the row at `ends`.
        var halves: Double { ends.isFinite ? max(1, (2 * 0.36 * (ends - starts)).rounded()) : .infinity }
        var pace: Double { ends.isFinite ? .pi * halves / max(0.2, ends - starts) : 2 * .pi * 0.36 }
        /// The side they are on their way to as they come back to the row for good.
        var way: Double { ends.isFinite && Int(halves) % 2 == 1 ? -1 : 1 }

        /// How far apart in their swing two neighbours are.
        func apart(at t: Double) -> Double {
            let t = max(0, t - starts), most = 0.55 * pace / max(1, Double(count - 1) / 2), soft = t - 2.5 * (1 - exp(-t / 2.5))
            guard ends.isFinite else { return min(most, 2 * .pi / 40) * soft }
            let span = max(0.2, ends - starts), turns = (0.8 * most * span / (2 * .pi)).rounded(.down), x = min(1, t / span)
            // All the way round, or as far as there is time for and back.
            if turns >= 1 { return 2 * .pi * turns * (x - sin(2 * .pi * x) / (2 * .pi) * 0.8) }
            return min(.pi, most * span / .pi) * (1 - cos(2 * .pi * x)) / 2
        }
        func phase(_ i: Int, at t: Double) -> Double { pace * (min(t, ends) - starts) + (Double(i) - Double(count - 1) / 2) * apart(at: t) }
        /// How much of its swing each has: from nothing, and at the end all the same.
        func wide(_ loud: Double, at t: Double) -> Double {
            let alike = Easing.smoothstep((t - ends + 2.6) / 1.8)
            return Easing.smoothstep((t - starts) / 1.6) * ((0.30 + 0.70 * loud) * (1 - alike) + 0.72 * alike)
        }
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let t = rest.time
        guard !rest.reduceMotion else { stands(before, after, on: rest, with: &pen); return }
        guard let before, let line = rest.before else {
            if let after, let next = rest.after { swing(after.dance(whole: true), next, Pendulums(count: after.dance(whole: true).letters.count, from: rest.takes, until: rest.gives, stands: false, together: true), on: rest, with: &pen) }
            return
        }
        // As the line left it: what is still on its way home gets there, and who still answers is heard.
        var show = Show(before, after: nil, comes: nil, goes: nil, exit: rest.takes, still: false)
        guard let act = show.acts.last else { return }
        show.ends = nil
        let settled = act.comes.map(\.gathered).max() ?? rest.takes, answered = before.replies.map { $0.leaves + 0.3 }.max() ?? rest.takes
        let from = min(max(rest.takes, settled + 0.02, answered), rest.takes + 0.45 * rest.span)
        if rest.gives - from < 2.6 {
            // No time for more: the whole line, if only its last word stands and it can be read, and out as the next one is due.
            if let whole = before.whole, act.stop.spots.count < whole.spots.count, rest.gives - from > 1.2 {
                let comes = whole.comes.map { swing($0, from, from + 0.32, before.room) }
                show.acts[show.acts.count - 1].goes = Show.going(comes[0])
                show.acts.append(.init(stop: whole, comes: comes, goes: nil))
            }
            show.acts[show.acts.count - 1].goes = Going(start: rest.gives - 0.44, span: 0.44); show.clears = rest.gives - 0.44
            draw(show, of: before, at: t, fades: 1, tiles: false, with: &pen)
            return
        }
        guard t >= from else { draw(show, of: before, at: t, fades: 1, tiles: false, with: &pen); return }
        let turn = after != nil && rest.gives.isFinite && rest.gives - from > 20 ? from + 0.55 * (rest.gives - from) : rest.gives
        let dance = before.dance(whole: act.stop.spots.count > (before.stops.last?.spots.count ?? 0))
        if t < turn + 3 { swing(dance, line, Pendulums(count: dance.letters.count, from: from, until: turn, stands: true, together: turn == rest.gives), on: rest, with: &pen) }
        if turn < rest.gives, t > turn, let after, let next = rest.after {
            swing(after.dance(whole: true), next, Pendulums(count: after.dance(whole: true).letters.count, from: turn + 0.25, until: rest.gives, stands: false, together: true), on: rest, with: &pen)
        }
    }

    private static func swing(_ dance: Dance, _ line: PosterLine, _ all: Pendulums, on rest: PosterRest, with pen: inout PosterPen) {
        let t = rest.time, screen = dance.letters.isEmpty ? .zero : rest.room.screen, radius = 0.90 * screen.width, most = 0.32 * screen.height / radius
        let sung = PosterPen(context: pen.context, ink: pen.ink, line: line, time: line.end + 60, scale: pen.scale, dry: pen.dry)
        func plain(_ colour: Color) -> SIMD3<Double> { let c = colour.resolve(in: pen.context.environment); return SIMD3(Double(c.red), Double(c.green), Double(c.blue)) }
        var tones: [Int: SIMD3<Double>] = [:]
        for word in line.words { tones[word.id] = plain(sung.coat(word).sample.sung) }
        func paint(_ path: Path, _ place: CGAffineTransform, _ c: SIMD3<Double>, picture: (text: String, size: Double)? = nil) {
            guard !pen.dry else { return }
            var copy = pen.context
            copy.concatenate(place)
            // (A font has no such size as a hundredth of a point.)
            if let picture { copy.scaleBy(x: 0.01, y: 0.01); copy.draw(Text(picture.text).font(.system(size: 100 * picture.size)), at: .zero); return }
            copy.fill(path, with: .color(Color(.sRGB, red: c.x, green: c.y, blue: c.z)))
        }
        // What has no part in it swings out, as a stage turns.
        if all.stands, let piece = dance.others {
            let x = (t - all.from) / 1.25, lead = (piece.clears + 0.2) * glide(x / 0.85), own = tones[line.words.last?.id ?? 0] ?? .one
            if x < 1 {
                for k in 0..<piece.copies {
                    let stands = Double(k) * piece.step, off = glide((x - 0.30) / 0.62)
                    if lead > stands + 0.01, off < 0.98 { paint(piece.path, piece.arc.place(stands + (piece.clears + 0.2 - stands) * off, about: piece.centre), shade(own, 1 - 0.75 * Double(k) / 3, dark: pen.ink.dark)) }
                }
                for part in dance.parts {
                    let own = tones[part.word] ?? .one, light = own + (shade(own, 0, dark: pen.ink.dark) - own) * (part.echo ? echoes : 0)
                    paint(part.path, piece.arc.place(lead, about: piece.centre), light + (shade(own, 0.1, dark: pen.ink.dark) - light) * Easing.smoothstep(lead / 0.25))
                }
                for picture in dance.pictures { paint(Path(), CGAffineTransform(translationX: picture.at.x, y: picture.at.y).concatenating(piece.arc.place(lead, about: piece.centre)), .one, picture: (picture.text, picture.size)) }
            }
        }

        /// A letter on its swing: `angle` up from its place on the row, about a point far to its right.
        func hung(_ letter: Dance.Letter, _ angle: Double) -> CGAffineTransform {
            let c = cos(angle) * dance.em, s = sin(angle) * dance.em
            return CGAffineTransform(a: c, b: s, c: -s, d: c, tx: letter.at.x + radius * (1 - cos(angle)), ty: letter.at.y - radius * sin(angle))
        }
        /// On its way from where it stood into the row, `u` of it: round on an arc of its own.
        func drawn(_ letter: Dance.Letter, _ u: Double, _ angle: Double) -> CGAffineTransform {
            let to = hung(letter, angle), way = letter.at - letter.from, bow = sin(.pi * u) * 0.16, at = letter.from + way * u + PosterPoint(-way.y, way.x) * bow
            let turn = angle * u + 0.45 * sin(.pi * u) * (letter.from.y < letter.at.y ? -1 : 1), em = exp(log(letter.em) * (1 - u) + log(dance.em) * u), c = cos(turn) * em, s = sin(turn) * em
            return CGAffineTransform(a: c, b: s, c: -s, d: c, tx: at.x + (to.tx - letter.at.x) * u, ty: at.y + (to.ty - letter.at.y) * u)
        }
        struct Pose { var letter: Int, place: CGAffineTransform, age: Double }
        var left: [Pose] = [], heads: [Pose] = []
        let copies = 5, count = Double(dance.letters.count)
        for (i, letter) in dance.letters.enumerated() {
            let loud = 0.25 * rest.level + 0.75 * rest.voice((Double(i) + 0.5) / count), wide = most * all.wide(loud, at: t), phase = all.phase(i, at: t)
            // Coming from below one after the other; and leaving over the top, or as the last swing has them.
            let stood = all.stands && letter.stood, comes = stood ? 9.0 : (t - all.from - 0.07 * Double(i) - (all.stands ? 0.25 : 0)) / 0.62, goes = t - all.ends - (all.together ? 0.006 : 0.07) * Double(i)
            guard comes > 0, goes < 0.7 else { continue }
            let out = goes > 0 ? 0.72 * most * all.pace * goes + 2.6 * goes * goes : 0, way = all.together ? all.way : 1
            let angle = wide * sin(phase) * (goes > 0 && all.together ? 0 : 1) + way * out - 0.85 * (1 - glide(comes))
            let x = stood ? min(1, max(0, (t - all.from - 0.30 * all.draws * Double(i) / count) / (0.70 * max(0.1, all.draws)))) : 1

            if x < 1 {
                // Out of the block: a copy at every fifth of the way, till it is there.
                let u = glide(x), home = glide((x - 0.62) / 0.38)
                for k in 0..<copies where Double(k) / 5 < u - 0.02 && home < 0.98 { left.append(Pose(letter: i, place: drawn(letter, Double(k) / 5 + (u - Double(k) / 5) * home, angle), age: 1 - Double(k) / 4)) }
                heads.append(Pose(letter: i, place: drawn(letter, u, angle), age: 0))
                continue
            }
            if goes > 0 || comes < 1.4 {
                // A copy at even angles behind it, on its way in or out.
                let step = 0.075, gone = glide((goes - 0.12) / 0.34), home = glide((comes - 0.7) / 0.6)
                for k in stride(from: copies, through: 1, by: -1) {
                    if goes > 0 { let stands = Double(k - 1) * step; if stands < out, gone < 0.98 { left.append(Pose(letter: i, place: hung(letter, angle + way * (stands + (0.9 - stands) * gone - out)), age: 1 - 0.8 * Double(k - 1) / 4)) } }
                    else if home < 0.98, comes > 0.2 { left.append(Pose(letter: i, place: hung(letter, angle - Double(k) * step * (1 - home)), age: Double(k - 1) / 4)) }
                }
            } else {
                // From one end of its swing to the other it leaves itself behind, and is caught up with there.
                let half = ((phase + .pi / 2) / .pi).rounded(.down), u = (phase + .pi / 2) / .pi - half, side = Int(half) % 2 == 0 ? 1.0 : -1, lead = -cos(.pi * u), home = glide((u - 0.56) / 0.44)
                for k in 0..<copies {
                    let stands = -1 + 2 * Double(k) / Double(copies)
                    guard stands < lead - 0.03, home < 0.99 else { continue }
                    left.append(Pose(letter: i, place: hung(letter, wide * side * (stands + (lead - stands) * home)), age: 1 - Double(k) / Double(copies - 1)))
                }
            }
            heads.append(Pose(letter: i, place: hung(letter, angle), age: 0))
        }
        // The oldest lowest, and no letter under another's copy.
        for pose in left.sorted(by: { $0.age > $1.age }) { let letter = dance.letters[pose.letter]; if letter.picture == nil { paint(letter.path, pose.place, shade(tones[letter.word] ?? .one, pose.age, dark: pen.ink.dark)) } }
        for pose in heads { let letter = dance.letters[pose.letter]; paint(letter.path, pose.place, tones[letter.word] ?? .one, picture: letter.picture) }
    }

    /// Reduce Motion: the words stand, and step back slowly.
    private static func stands(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let plan = before ?? after else { return }
        // (Then the line has stood as its last words do; before the first of a song it is there whole.)
        var show = Show(plan, after: nil, comes: nil, goes: nil, exit: plan.line.end + 90, still: true)
        if before == nil, let whole = plan.whole { show.acts = [Show.Act(stop: whole, comes: whole.comes.map { _ in Coming(start: 0, lands: 0, angle: 0, fades: false, gathers: 0, gathered: 0) }, goes: nil)] }
        let there = before != nil ? 1 - 0.55 * Easing.smoothstep(rest.since / 3) : 0.45 * Easing.smoothstep(rest.since / min(1.5, 0.4 * rest.span))
        var still = PosterPen(context: pen.context, ink: pen.ink, line: plan.line, time: plan.line.end + 60, scale: pen.scale, still: true, dry: pen.dry)
        still.context.opacity *= there * Easing.smoothstep(rest.left / min(1.2, 0.4 * rest.span))
        if still.context.opacity > 0.004 { draw(show, of: plan, at: plan.line.end + 60, fades: 1, tiles: false, with: &still) }
    }
}

/// What only a break needs of a line's plan: made for the first one there is beside it, and kept.
private final class Later<Value> {
    private var made: Value?
    func callAsFunction(_ make: () -> Value) -> Value {
        if let made { return made }
        let value = make()
        made = value
        return value
    }
}
