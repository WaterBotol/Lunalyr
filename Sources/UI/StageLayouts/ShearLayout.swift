import SwiftUI
import simd

/// Shear: every word is cut across into bands. They run past one another and
/// agree only on the word being sung: for that moment the halves meet and it
/// can be read. (It was two bands but in a chorus; the owner, 26 Dec 2026: "i
/// liked it with more layers".) Once the last word has been read the whole
/// line stands, where there is time to take it in.
///
/// What else there is runs through the cut. In a line with a reading the cut
/// through the middle stands open, and how the line sounds runs along it, one
/// tape from side to side of the screen (`Tape`). Another voice opens it for
/// as long as it is sung, comes along it the other way, and the halves meet
/// again behind it (`Voice`). In a break each band is played by its part of
/// the music (`Play`): it runs off and draws the letters tall as that is loud,
/// and where the music is quiet the halves meet.
///
/// Until 26 Dec 2026 it painted the bands over the whole wallpaper; now it is
/// letters alone, in the lyric colour.
enum ShearLayout: PosterLayout {
    static let timing = LyricComposition.shear.posterTiming!
    static let restShare = 0.19
    nonisolated static let sets: PosterSets = .all

    // MARK: The bands

    nonisolated static let bands = 6
    /// What comes along the even ones comes from the right, along the odd ones from the left.
    nonisolated static func way(_ band: Int) -> Double { band % 2 == 0 ? 1 : -1 }
    /// Where it paints the bands themselves (a mix that paints), the even ones are light and the odd ones deep.
    nonisolated static func light(_ band: Int) -> Bool { band % 2 == 0 }
    /// How far a band is moved where the cut through the middle stands open by `slit`: the upper half up and the lower down.
    nonisolated static func part(_ band: Int, _ slit: Double) -> Double { band < bands / 2 ? -slit / 2 : slit / 2 }

    /// Away quickly, softly home, and home for good.
    nonisolated static func glide(_ x: Double) -> Double {
        let t = pow(min(1, max(0, x)), 0.70)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    /// One run of the bands, from what stands to what comes next.
    struct Move: Equatable {
        var start: Double, span: Double
        /// How much later each band leaves than the one above it.
        var late = 0.0

        /// How far along it a band is, 0 to 1. (No span: Reduce Motion.)
        func run(_ band: Int, _ time: Double) -> Double {
            span > 0 ? ShearLayout.glide((time - start - late * Double(band)) / span) : time >= start ? 1 : 0
        }
        var ends: Double { start + span + late * Double(ShearLayout.bands - 1) }
    }

    // MARK: The plan

    struct Plan {
        struct Spot {
            var word: PosterLine.Word, type: PosterType
            /// Its baseline's start, and an em.
            var at: PosterPoint, size: Double
            var box: CGRect, path: Path
            /// Its slice in each band.
            var cuts: [Path]
        }
        /// What stands together: a word, a few quick ones, or the whole line.
        /// All of it is as it would be with the cut through the middle closed.
        struct Stop {
            var spots: [Spot], box: CGRect
            /// Where the bands begin and end while it stands: seven, on whole points of the canvas.
            var edges: [Double]
            /// How far apart its halves stand for the reading between them.
            var slit = 0.0
            var start: Double { spots.first?.word.start ?? 0 }
        }
        var line: PosterLine, room: PosterRoom
        var stops: [Stop]
        /// The line as a whole, where that is not the only stop. Its bands are the last word's.
        var whole: Stop?
        var tape: Tape?
        var voice: Voice?
    }

    /// Where things go in a room. The cut through the middle is the
    /// picture's own, so it stays where it is while something answers from
    /// the foot.
    struct Frame {
        var top: Double, foot: Double, middle: Double, tall: Double
        /// How deep the bands may be: the last begins above the translation.
        var deepest: Double

        /// `slit`: how far the cut through the middle may open; `strip`: room to keep over the words.
        init(_ room: PosterRoom, slit: Double = 0, strip: Double = 0) {
            let picture = room.picture
            func whole(_ y: Double) -> Double { (y - picture.minY).rounded() + picture.minY }
            top = picture.minY; foot = whole(picture.maxY.rounded(.up))
            middle = whole(min(picture.midY, room.stage.height * 0.62))
            // (Round letters go a hair past a flat one.)
            tall = 1.92 * min(room.wide.height / 2, middle, room.stage.height - middle) - slit
            var deepest = min(picture.height * 0.18, (min(room.stage.height, foot - picture.height * 0.14) - middle) / 2)
            if strip > 0 { deepest = min(deepest, (middle - slit / 2 - top - room.reach.height * 0.6 - strip * 1.36) / 2.08) }
            self.deepest = max(8, deepest).rounded(.down)
            if strip > 0 { tall = min(tall, self.deepest * 4.15) }
        }
        func edges(_ deep: Double) -> [Double] {
            [top, middle - 2 * deep, middle - deep, middle, middle + deep, middle + 2 * deep, foot]
        }
        /// As the word asks: its top and foot fall in the middle of a band, never along an edge.
        func depth(_ height: Double) -> Double {
            let picture = foot - top
            return min(deepest, height > picture * 0.47 ? height / 4.6 : height > picture * 0.21 ? height / 2.7 : max(height / 1.5, picture * 0.104)).rounded()
        }
    }

    /// Which words stand together. One by one, unless they come so fast that
    /// the bands would run more than three times a second, which some eyes
    /// cannot take: then a few at a time, home together (nothing in them moves
    /// again word by word; the owner, 27 Dec 2026: "we dont need it").
    static func stops(_ line: PosterLine) -> [Range<Int>] {
        guard line.timed else { return line.words.isEmpty ? [] : [0..<line.words.count] }
        var all: [Range<Int>] = [], from = 0
        while from < line.words.count {
            var to = from + 1
            func lasts() -> Double { line.words[to].start - line.words[from].start }
            if to < line.words.count, lasts() < line.real(0.40) { while to < line.words.count, to - from < 5, lasts() < line.real(0.52) { to += 1 } }
            // A short word left over at the end goes with those before it.
            if to == line.words.count, to - from == 1, let before = all.last, before.count > 1, before.count < 5, line.words[from].length < line.real(0.35) {
                all[all.count - 1] = before.lowerBound..<to
            } else { all.append(from..<to) }
            from = to
        }
        return all
    }

    /// The face, and narrower ones for a row so long that it would be low.
    private static let face = 66.0, narrow = 48.0, narrowest = 36.0
    private static func types(_ words: ArraySlice<PosterLine.Word>, _ width: Double, square: Bool) -> [PosterType] {
        let face = PosterFace.display(weight: 1000, width: width), press = square ? 1 : PosterFace.press(to: width)
        return words.map { PosterType.set($0.text.uppercased(), face, tracking: square ? 0.02 : -0.01, curve: square ? 8 : 16).pressed(press) }
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let square = line.words.contains { LyricScript.keepsSyllables($0.text) }
        let plain = types(line.words[...], face, square: square), high = room.picture.height, reads = line.reads, answered = !line.answers.isEmpty
        // The cut is the reading's, or the other voice's; that has a strip over the words where the reading is in it.
        let frame = Frame(room, slit: (reads ? Tape.tall * Tape.room : answered ? Voice.deep : 0) * high, strip: reads && answered ? Voice.over * high : 0)
        func stop(_ words: Range<Int>, whole: Bool, deep: Double? = nil) -> Plan.Stop {
            let share = whole ? 0.95 : 0.925
            // Nothing is so tall that it would need deeper bands than there are.
            let tall = words.count == 1 ? min(frame.tall, frame.deepest * 3.4) : frame.tall
            func set(_ types: [PosterType]) -> Block {
                Block(types, width: room.wide.width * share, height: tall, square: square, rightToLeft: line.rightToLeft, few: !whole && words.count > 1, parts: reads || answered)
            }
            var types = Array(plain[words]), block = set(types)
            func low() -> Bool { !square && !whole && block.height < 0.32 * (frame.foot - frame.top) }
            if low() { types = Self.types(line.words[words], narrow, square: false); block = set(types) }
            if low() { types = Self.types(line.words[words], narrowest, square: false); block = set(types) }
            let edges = place(&block, types: types, deep: deep, square: square, parts: reads || answered, frame)
            let spots = zip(words, zip(block.places, types)).map { i, set -> Plan.Spot in
                let (place, type) = set
                let at = PosterPoint(room.stage.width / 2 + place.x, frame.middle + place.y), size = place.size
                let outlines = type.letters.flatMap { letter in letter.outline.map { $0.map { at + PosterPoint($0.x + letter.x, $0.y) * size } } }
                let box = CGRect(x: at.x + type.box.minX * size, y: at.y + type.box.minY * size, width: type.box.width * size, height: type.box.height * size)
                return .init(word: line.words[i], type: type, at: at, size: size, box: box, path: path(outlines),
                             cuts: (0..<bands).map { b in edges[b] < box.maxY && edges[b + 1] > box.minY ? path(slice(outlines, edges[b], edges[b + 1])) : Path() })
            }
            return Plan.Stop(spots: spots, box: spots.reduce(.null) { $0.union($1.box) }, edges: edges)
        }
        let stands = Self.stops(line)
        var stops = stands.map { stop($0, whole: !line.timed) }
        let deep = stops.last.map { $0.edges[4] - $0.edges[3] }
        var whole = line.timed && stands.count > 1 ? stop(0..<line.words.count, whole: true, deep: deep) : nil, tape: Tape?
        if reads {
            let own = Tape(line, stands: stands, stops: stops + (whole.map { [$0] } ?? []), room)
            for s in stops.indices { stops[s].slit = own.places[s].slit }
            whole?.slit = own.places[own.places.count - 1].slit
            tape = own
        }
        let voice = answered ? Voice(line, through: !reads, middle: frame.middle, under: (stops + (whole.map { [$0] } ?? [])).map { min($0.edges[1], $0.box.minY) - $0.slit / 2 }.min() ?? frame.middle, room) : nil
        return Plan(line: line, room: room, stops: stops, whole: whole, tape: tape, voice: voice)
    }


    /// Words in rows of one width, as many rows as give the largest type,
    /// about the middle of the block.
    struct Block {
        var places: [(x: Double, y: Double, size: Double, row: Int)] = []
        var rows: [(top: Double, foot: Double)] = []
        var height: Double { (rows.last?.foot ?? 0) - (rows.first?.top ?? 0) }

        /// A little smaller, its rows `spread` further apart, and `shift` lower.
        func moved(_ scale: Double, _ spread: Double, _ shift: Double) -> Block {
            var block = self
            func by(_ row: Int) -> Double { shift + spread * (Double(row) - Double(rows.count - 1) / 2) }
            for r in rows.indices { block.rows[r] = (rows[r].top * scale + by(r), rows[r].foot * scale + by(r)) }
            for i in places.indices { block.places[i] = (places[i].x * scale, places[i].y * scale + by(places[i].row), places[i].size * scale, places[i].row) }
            return block
        }

        init(_ types: [PosterType], width: Double, height: Double, square: Bool, rightToLeft: Bool, few: Bool, parts: Bool = false) {
            guard !types.isEmpty else { return }
            let gap = square ? 0.18 : 0.22, inks = types.map(\.box.width)
            // Round letters go a hair past a capital; only what goes well past it needs more room.
            let heads = types.map { !square && -$0.box.minY - $0.cap < 0.04 ? $0.cap : -$0.box.minY }, feet = types.map { square || $0.box.maxY > 0.04 ? $0.box.maxY : 0 }
            var best: (score: Double, rows: [Range<Int>], sizes: [Double], space: Double) = (-1, [], [], 0)
            // (What runs through the cut of several rows runs between two of them.)
            for count in 1...min(7, types.count) where !parts || count == 1 || count % 2 == 0 {
                let rows = PosterRows.share(inks.map { $0 + gap }, count)
                let widths = rows.map { row in row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1) }, least = width / (widths.max() ?? 1)
                var sizes = widths.map { min(width / $0, least * (square ? 1.4 : 2.6)) }
                let talls = zip(rows, sizes).map { row, size in ((row.map { heads[$0] }.max() ?? 0.7) + (row.map { feet[$0] }.max() ?? 0)) * size }
                var space = max(0.017 * width, 0.07 * (talls.max() ?? 0))
                let fit = min(1, height / (talls.reduce(0, +) + space * Double(count - 1)))
                sizes = sizes.map { $0 * fit }; space *= fit
                let ink = zip(widths, zip(sizes, talls)).reduce(0) { $0 + $1.0 * $1.1.0 * $1.1.1 * fit }
                let score = ink / pow(max(1, (sizes.max() ?? 1) / (sizes.min() ?? 1) / 2.6), 1.2)
                if score > best.score { best = (score, rows, sizes, space) }
                // A few quick words are one row, cut through the middle like a
                // word by itself: less of the screen changes with each run.
                if few, sizes[0] * types[0].cap > 0.05 * width { break }
            }
            places = Array(repeating: (0, 0, 0, 0), count: types.count)
            var y = 0.0
            for (r, (row, size)) in zip(best.rows, best.sizes).enumerated() {
                let head = (row.map { heads[$0] }.max() ?? 0.7) * size, foot = (row.map { feet[$0] }.max() ?? 0) * size
                var x = -(row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1)) * size / 2
                for i in rightToLeft ? row.reversed() : Array(row) {
                    places[i] = (x - types[i].box.minX * size, y + head, size, r)
                    x += (inks[i] + gap) * size
                }
                rows.append((y, y + head + foot)); y += head + foot + best.space
            }
            let middle = (y - best.space) / 2
            for i in places.indices { places[i].y -= middle }
            for r in rows.indices { rows[r].top -= middle; rows[r].foot -= middle }
        }
    }

    /// The bands for a block, and the block where it lies best on them: a
    /// little smaller, its rows further apart, higher or lower, where a cut
    /// would otherwise run along the top or the foot of a row, or through
    /// the length of a whole character's stroke.
    private static func place(_ block: inout Block, types: [PosterType], deep: Double?, square: Bool, parts: Bool, _ frame: Frame) -> [Double] {
        let one = block.rows.count == 1, picture = frame.foot - frame.top, own = frame.depth(block.height)
        if one, !square, deep == nil { return frame.edges(own) }
        let depths: [Double] = deep.map { [$0] } ?? (one ? [own] : [0.11, 0.125, 0.14, 0.16, 0.18].map { min(frame.deepest, picture * $0).rounded() })
        // Ink along each height of a line of whole characters.
        let ink = square && one ? Ink(block, types) : nil
        var best = (cost: Double.infinity, depth: depths[0], scale: 1.0, spread: 0.0, shift: 0.0)
        for depth in depths {
            let cuts = frame.edges(depth)[1...5].filter { $0 > frame.top && $0 < frame.foot }.map { $0 - frame.middle }
            for scale in square ? [1, 0.95, 0.90, 0.85, 0.80, 0.75] : [1, 0.95, 0.90, 0.85] { for spread in one ? [0] : [0, 0.008, 0.016, 0.026].map({ $0 * picture }) {
                let rows = block.moved(scale, spread, 0).rows, tall = rows[rows.count - 1].foot - rows[0].top
                let gaps = zip(rows, rows.dropFirst()).map { ($0.foot + $1.top) / 2 }
                for shift in (-8...8).map({ Double($0) * 0.012 * picture }) + gaps.map({ -$0 }) {
                    guard scale == 1 && shift == 0 && spread == 0 || tall / 2 + abs(shift) <= frame.tall / 2 else { continue }
                    var cost = (1 - scale) * 2 + abs(shift) / picture * 4 + spread / picture * 4
                    for (r, row) in rows.enumerated() {
                        let top = row.top + shift, foot = row.foot + shift, margin = min(0.28 * (foot - top), 0.065 * picture)
                        for cut in cuts {
                            // Right between two rows it is clean, though it cuts nothing.
                            if r < gaps.count, abs(gaps[r] + shift - cut) < 1 { cost += 0.08; continue }
                            if r > 0, abs(gaps[r - 1] + shift - cut) < 1 { continue }
                            let near = 1 - min(abs(top - cut), abs(foot - cut)) / margin
                            if near > 0 { cost += 1.4 * near * near }
                        }
                        cost += 0.5 * Double(max(0, cuts.filter { $0 > top && $0 < foot }.count - 1))
                    }
                    if parts, !one, !gaps.contains(where: { abs($0 + shift) < 1 }) { cost += 3 }
                    if let ink { for cut in cuts { cost += 2.2 * max(0, ink.at((cut - shift) / scale) - 1.05) } }
                    // (A character that is one stroke is cut all the same.)
                    if one, !cuts.contains(where: { abs($0 - shift) < tall / 2 }) { cost += 9 }
                    if cost < best.cost { best = (cost, depth, scale, spread, shift) }
                }
            } }
        }
        block = block.moved(best.scale, best.spread, best.shift)
        return frame.edges(best.depth)
    }

    /// How much ink a cut at some height would run along, 1 the usual.
    private struct Ink {
        var top: Double, step: Double, along: [Double]
        init(_ block: Block, _ types: [PosterType]) {
            top = block.rows.first?.top ?? 0; step = max(0.001, block.height / 120)
            var along = [Double](repeating: 0, count: 121)
            for (type, place) in zip(types, block.places) { for letter in type.letters {
                for k in along.indices {
                    let y = (top + step * Double(k) - place.y) / place.size
                    guard y > type.box.minY, y < type.box.maxY else { continue }
                    var crossings: [Double] = []
                    for contour in letter.outline { var last = contour[contour.count - 1]
                        for point in contour { if (last.y < y) != (point.y < y) { crossings.append(last.x + (point.x - last.x) * (y - last.y) / (point.y - last.y)) }; last = point } }
                    crossings.sort()
                    for i in stride(from: 0, to: crossings.count - 1, by: 2) { along[k] += (crossings[i + 1] - crossings[i]) * place.size }
                }
            } }
            let usual = along.reduce(0, +) / Double(along.count)
            self.along = along.map { $0 / max(0.001, usual) }
        }
        /// (Or close by: along the very edge of a stroke is no better.)
        func at(_ y: Double) -> Double { let k = Int(((y - top) / step).rounded()); return (k - 4...k + 4).reduce(0) { along.indices.contains($1) ? max($0, along[$1]) : $0 } }
    }

    private nonisolated static func path(_ outlines: [[PosterPoint]]) -> Path {
        var path = Path()
        for contour in outlines { path.addLines(contour.map { CGPoint(x: $0.x, y: $0.y) }); path.closeSubpath() }
        return path
    }

    /// What of closed outlines lies between two heights. Where a contour is
    /// cut it is closed along the cut, which covers nothing.
    nonisolated static func slice(_ outlines: [[PosterPoint]], _ low: Double, _ high: Double) -> [[PosterPoint]] {
        func cut(_ contour: [PosterPoint], _ y: Double, _ side: Double) -> [PosterPoint] {
            guard var last = contour.last else { return [] }
            var out: [PosterPoint] = [], was = (last.y - y) * side >= 0
            for point in contour {
                let now = (point.y - y) * side >= 0
                if now != was { out.append(PosterPoint(last.x + (point.x - last.x) * (y - last.y) / (point.y - last.y), y)) }
                if now { out.append(point) }
                last = point; was = now
            }
            return out
        }
        return outlines.compactMap { let kept = cut(cut($0, low, 1), high, -1); return kept.count > 2 ? kept : nil }
    }

    // MARK: The reading

    /// How a line sounds, all of it in one row like a tape, along the open cut
    /// through its words: it runs on by one reading as the bands run on by one
    /// word, so the one being sung is between the halves of its word, and what
    /// was and what comes lies paler on either side, out to the screen's edges.
    struct Tape {
        struct Piece {
            var word: PosterLine.Word, type: PosterType
            /// In heights of a capital, from the tape's start and the middle of its height: its baseline's start, an em, and its ends.
            var at: PosterPoint, em: Double
            var low: Double, high: Double
        }
        /// Where a stop of the line has it: what of the tape is in the middle of the screen, and how high a capital is.
        struct Place: Equatable {
            var at: Double, size: Double
            var slit: Double { (size * Tape.room).rounded() }
        }
        var pieces: [Piece] = []
        var places: [Place] = []
        /// The screen it runs across.
        var edge: CGRect
        /// How high a capital is at the most and at the least, of the picture's height.
        static let tall = 0.086, least = 0.044
        /// How far the cut opens for it, and how much there is between two readings, in capitals.
        static let room = 1.58, gap = 1.35
        /// The band it runs with: from the right, as it is read.
        static let band = 2

        @MainActor init(_ line: PosterLine, stands: [Range<Int>], stops: [Plan.Stop], _ room: PosterRoom) {
            let face = PosterFace.display(weight: 860, width: 88), press = PosterFace.press(to: 88), high = room.picture.height
            edge = room.screen
            var x = 0.0
            for word in line.words {
                guard let reading = word.reading else { continue }
                let type = PosterType.set(PosterLine.poster(reading).uppercased(), face, tracking: 0.015, curve: 8).pressed(press), em = 1 / max(0.3, type.cap)
                pieces.append(.init(word: word, type: type, at: PosterPoint(x - type.box.minX * em, 0.5), em: em, low: x, high: x + type.box.width * em))
                x += type.box.width * em + Tape.gap
            }
            for (s, stop) in stops.enumerated() {
                let words = s < stands.count ? stands[s] : line.words.indices, own = pieces.filter { words.contains($0.word.id) }
                // (A word whose reading is written with the one before it leaves the tape where it is.)
                guard let first = own.first, let last = own.last else { places.append(places.last ?? Place(at: pieces[0].low, size: Tape.least * high)); continue }
                // Second to what it goes through: the row it parts, or the rows on either side, are well over twice as high.
                let middle = stop.edges[ShearLayout.bands / 2], parted = stop.spots.filter { $0.box.minY < middle && $0.box.maxY > middle }, row = (parted.isEmpty ? stop.spots : parted).map { Double($0.box.height) }.max() ?? .infinity
                let most = max(Tape.least, min(Tape.tall, 0.38 * row / high)) * high, wide = room.screen.width * 0.90 / max(1, last.high - first.low)
                // (More than goes across: the end of it is what was just sung.)
                places.append(wide >= Tape.least * high ? Place(at: (first.low + last.high) / 2, size: min(most, wide)) : Place(at: (last.low + last.high) / 2, size: Tape.least * high))
            }
        }
    }

    /// Where the tape is as `show` has the line: what of it is in the middle, how large, and how far off that is.
    nonisolated static func tape(_ tape: Tape, _ show: Show, at time: Double) -> (at: Double, size: Double, away: Double) {
        guard var now = tape.places.first else { return (0, 1, 0) }
        // (The whole line's place is the last there is, whether that stop comes or not.)
        for a in show.acts.indices.dropFirst() where time >= show.acts[a].move.start {
            let to = tape.places[min(a, tape.places.count - 1)], run = show.acts[a].move.run(Tape.band, time)
            now = Tape.Place(at: now.at + (to.at - now.at) * run, size: now.size + (to.size - now.size) * run)
        }
        let comes = show.acts.first.map { (1 - $0.move.run(Tape.band, time)) * show.steps[0] } ?? 0, goes = show.leaves.run(Tape.band, time) * (show.steps.last ?? 0)
        return (now.at, now.size, (comes - goes) * way(Tape.band))
    }

    // MARK: Another voice

    /// The voices behind the lead. The cut through the lead's word opens for
    /// them and they pass through it from the left, wide and low, against the
    /// way the reading and the next word come, and never quite still; behind
    /// them the halves meet again. Where the reading is in that cut, they are
    /// over the words and cut through themselves: the upper halves come from
    /// the left and the lower ones from the right, and each word's meet as it
    /// is sung.
    struct Voice {
        struct Answer {
            var line: PosterLine
            var types: [(type: PosterType, at: PosterPoint)], size: Double, box: CGRect
            /// When it sets out from the left, and when to the right.
            var comes: Double, goes: Double
            /// How much longer it is than the room there is for it.
            var over = 0.0
            /// Too long for the screen, it runs along with the voice: how far it is from its middle.
            func along(at time: Double) -> Double {
                guard over > 0, let first = types.first else { return 0 }
                func middle(_ i: Int) -> Double { types[i].at.x + types[i].type.box.midX * size - box.midX }
                let k = line.words.lastIndex { $0.start <= time } ?? 0, from = line.words[k].start, until = k + 1 < types.count ? line.words[k + 1].start : from
                let sung = time <= from || until <= from ? middle(k) : middle(k) + (middle(min(k + 1, types.count - 1)) - middle(k)) * min(1, (time - from) / (until - from))
                return first.type.letters.isEmpty ? 0 : min(over / 2, max(-over / 2, -sung))
            }
        }
        var answers: [Answer] = []
        /// When there is room for one: answers close on one another share it.
        var spans: [(from: Double, to: Double)] = []
        /// It is in the cut through the words, not over them.
        var through: Bool
        var top: Double, foot: Double
        /// The screen's width.
        var wide: Double
        /// How deep its room is, of the picture, how long it takes to come and to go, and how far it goes on in a second, of the screen.
        static let deep = 0.108, over = 0.124, move = 0.42, drifts = 0.030

        @MainActor init(_ line: PosterLine, through: Bool, middle: Double, under edge: Double, _ room: PosterRoom) {
            let picture = room.picture, high = ((through ? Voice.deep : Voice.over) * picture.height).rounded(), clear = picture.minY + room.reach.height * 0.6
            // (Over the words: in the middle of what is left there.)
            top = through ? middle - high / 2 : (max(clear, (clear + edge - high) / 2) - picture.minY).rounded() + picture.minY
            foot = top + high; wide = picture.width; self.through = through
            let face = PosterFace.display(weight: 900, width: 128), press = PosterFace.press(to: 128)
            for (k, answer) in line.answers.enumerated() {
                var own = line
                own.words = answer.words; own.answers = []; own.timed = true
                let types = answer.words.map { PosterType.set($0.text.uppercased(), face, tracking: 0.01, curve: 8).pressed(press) }, cap = max(0.3, types.map(\.cap).max() ?? 0.7), inks = types.reduce(0) { $0 + Double($1.box.width) }
                // (Its words stand well apart, where there is room for it.)
                let gap = min(1.3, max(0.42, (room.screen.width * 0.56 * cap / (0.64 * high) - inks) / Double(max(1, types.count - 1))))
                let wide = inks + gap * Double(types.count - 1), size = min(0.64 * high / cap, max(0.42 * high / cap, room.screen.width * 0.80 / max(0.1, wide)))
                var x = room.screen.midX - wide * size / 2, set: [(type: PosterType, at: PosterPoint)] = []
                for i in line.rightToLeft ? types.indices.reversed() : Array(types.indices) { set.append((types[i], PosterPoint(x - types[i].box.minX * size, (top + foot) / 2 + cap * size / 2))); x += (types[i].box.width + gap) * size }
                if line.rightToLeft { set.reverse() }
                // It makes way for the next of them.
                let next = k + 1 < line.answers.count ? line.answers[k + 1].start - 0.26 : .infinity
                answers.append(.init(line: own, types: set, size: size, box: CGRect(x: room.screen.midX - wide * size / 2, y: (top + foot) / 2 - cap * size / 2, width: wide * size, height: cap * size),
                                     comes: answer.start - 0.30, goes: min(answer.end + 0.30, max(next, answer.start + 0.2)), over: max(0, wide * size - room.screen.width * 0.86)))
            }
            for answer in answers {
                if let last = spans.last, answer.comes < last.to + Voice.move + 0.1 { spans[spans.count - 1].to = max(last.to, answer.goes) } else { spans.append((answer.comes, answer.goes)) }
            }
        }

        /// How far the cut is open for it. `until`: when the line has to be off.
        func open(at time: Double, until: Double = .infinity) -> Double {
            guard through else { return 0 }
            return spans.reduce(0) { most, span in
                guard time > span.from, span.from < until else { return most }
                // (It opens just ahead of what comes along it, and closes behind it.)
                return max(most, ShearLayout.glide((time - span.from) / (Voice.move * 0.8)) - ShearLayout.glide((time - min(span.to, until) - Voice.move * 0.25) / (Voice.move * 0.9)))
            } * (foot - top)
        }
        /// Under Reduce Motion: which answer is there.
        func now(at time: Double) -> Int? {
            answers.indices.last { k in time >= answers[k].line.start - 0.05 && time < min(answers[k].line.end + 0.5, k + 1 < answers.count ? answers[k + 1].line.start - 0.05 : .infinity) }
        }
        /// How far along an answer is, of the screen, from its place in the middle; nil where it is not there.
        func away(_ k: Int, at time: Double, until: Double = .infinity) -> Double? {
            let own = answers[k], goes = min(own.goes, until), come = ShearLayout.glide((time - own.comes) / Voice.move), gone = ShearLayout.glide((time - goes) / Voice.move)
            guard come > 0, gone < 1 else { return nil }
            return come - 1 + gone + (own.over > 0 ? own.along(at: time) / wide : !through ? 0 : Voice.drifts * (time - (own.comes + goes) / 2))
        }
    }

    // MARK: When

    /// (The bands set out for the second word well ahead of it: the first waited torn.)
    static func stands(_ plan: Plan, _ line: PosterLine) -> Double {
        let settled = PosterWaits.settled(line), moves = moves(plan, from: nil, still: false)
        return line.timed && moves.count > 1 ? max(line.start + 0.10, min(settled, moves[1].start)) : settled
    }

    /// The bands' run to each stop of a line. `from`: when the stage turns to
    /// the line. The word is home a moment after its onset at the latest.
    nonisolated static func moves(_ plan: Plan, from: Double?, still: Bool) -> [Move] {
        let line = plan.line, stops = plan.stops
        return stops.indices.map { i in
            let onset = stops[i].start
            if still { return Move(start: onset, span: 0) }
            let gap = i + 1 < stops.count ? stops[i + 1].start - onset : 0.6, before = i > 0 ? onset - stops[i - 1].start : 0.7
            let span = line.timed ? min(0.40, max(0.20, 0.68 * min(gap, before))) : 0.50
            let late = min(0.010, span * 0.025), all = late * Double(bands - 1)
            let start = max(i == 0 ? from ?? onset - 0.30 : -.infinity, onset - 0.66 * span - all)
            return Move(start: start, span: min(span, max(0.12, (onset + 0.10 - start - all) / 0.85)), late: late)
        }
    }

    /// The run to the whole line, once the last word has been read; nil
    /// where it could not then be taken in (`PosterWhole`): the last word
    /// stays until the next line's first. `leaves`: when the line does,
    /// handed on or (`last`) by itself; for the line before, when this one comes.
    nonisolated static func gathers(_ plan: Plan, leaves: Double, last: Bool) -> Move? {
        guard plan.whole != nil else { return nil }
        let start = PosterWhole.read(plan.line), move = Move(start: start, span: 0.50, late: 0.010)
        return PosterWhole.fits(plan.line, from: start, move: move.ends - start, leaves: leaves, last: last) ? move : nil
    }

    /// Where the bands begin and end: at rest as the stop asks, and between
    /// two stops on the way from the one's to the other's. On whole points
    /// there too: two slices that meet in half a pixel leave a line between them.
    nonisolated static func edges(_ stops: [(edges: [Double], move: Move)], before: [Double]?, at time: Double) -> [Double] {
        guard let i = stops.lastIndex(where: { time >= $0.move.start }) else { return before ?? stops.first?.edges ?? [] }
        let to = stops[i].edges, from = i > 0 ? stops[i - 1].edges : before ?? to
        guard from != to else { return to }
        let move = stops[i].move, along = move.span > 0 ? glide((time - move.start) / move.span) : 1
        return along >= 1 ? to : zip(from, to).map { $0 + (($1 - $0) * along).rounded() }
    }

    // MARK: The show

    /// A line's stops in time, as its own view has them.
    struct Show {
        struct Act { var stop: Plan.Stop, move: Move }
        var acts: [Act]
        /// The run that takes the last of them away, and what for (nil: it leaves by itself).
        var leaves: Move, next: Plan.Stop?
        /// How far apart along a band the stops lie: to each from the one before, and on to the next.
        var steps: [Double]
        /// The bands of what stood there before, and how far that was open.
        var before: [Double]?, was: Double?
        /// The other voices that may have the cut open, and until when they can.
        var voices: [(voice: Voice, until: Double)]
        var room: PosterRoom

        /// `stays`: a break follows that takes the line as it stands (`Play`).
        init(_ plan: Plan, before: Plan?, after: Plan?, comes: Double?, goes: Double?, exit: Double, still: Bool, stays: Bool = false) {
            var acts = zip(plan.stops, ShearLayout.moves(plan, from: comes, still: still)).map { Act(stop: $0, move: $1) }
            let next = goes == nil ? nil : after?.stops.first
            // By itself: a moment before it has to be gone.
            var leaves = Move(start: goes ?? (still ? exit : exit - 0.06), span: still ? 0 : 0.42)
            if stays { leaves.start = .infinity }
            if let goes, let after, let first = ShearLayout.moves(after, from: goes, still: still).first { leaves = first }
            if !still, let whole = plan.whole, let move = ShearLayout.gathers(plan, leaves: goes ?? exit, last: goes == nil) { acts.append(Act(stop: whole, move: move)) }
            // What the line before ended on, as its own view has it.
            var last = before?.stops.last
            if !still, let before, let comes, ShearLayout.gathers(before, leaves: comes, last: false) != nil { last = before.whole }
            // (With none before or after, as if it were as wide.)
            let own: [Double] = acts.map { Double($0.stop.box.width) }
            var wide: [Double] = own
            wide.insert(last.map { Double($0.box.width) } ?? own.first ?? 0, at: 0)
            wide.append(next.map { Double($0.box.width) } ?? own.last ?? 0)
            steps = zip(wide, wide.dropFirst()).map { ShearLayout.step($0, $1, plan.room) }
            self.acts = acts; self.leaves = leaves; self.next = next; self.before = last?.edges; was = last?.slit; room = plan.room
            let mine: Double = goes.map { $0 + 0.45 } ?? .infinity, theirs: Double = comes.map { $0 + 0.45 } ?? .infinity
            voices = []
            if let voice = plan.voice, voice.through { voices.append((voice, mine)) }
            if let voice = before?.voice, voice.through { voices.append((voice, theirs)) }
            if let voice = after?.voice, voice.through { voices.append((voice, .infinity)) }
        }

        func edges(at time: Double) -> [Double] {
            var stops: [(edges: [Double], move: Move)] = acts.map { ($0.stop.edges, $0.move) }
            if let next { stops.append((next.edges, leaves)) }
            return ShearLayout.edges(stops, before: before, at: time)
        }
        /// How far the cut through the middle is open: as far as the readings
        /// need, on the way from one stop's to the next's, or as another voice has it.
        func slit(at time: Double, still: Bool = false) -> Double {
            var stops: [(slit: Double, move: Move)] = acts.map { ($0.stop.slit, $0.move) }, open = was ?? acts.first?.stop.slit ?? 0
            if let next { stops.append((next.slit, leaves)) }
            if let i = stops.lastIndex(where: { time >= $0.move.start }) {
                let to = stops[i].slit, from = i > 0 ? stops[i - 1].slit : was ?? to
                open = from + (to - from) * stops[i].move.run(0, time)
            }
            for (voice, until) in voices { open = max(open, still ? voice.now(at: time) == nil ? 0 : voice.foot - voice.top : voice.open(at: time, until: until)) }
            // (Both halves by whole points.)
            return (open / 2).rounded() * 2
        }
        /// How far from home a stop's slice in a band is; nil before it comes and once it is gone.
        func away(_ act: Int, _ band: Int, at time: Double) -> Double? {
            let goes = act + 1 < acts.count ? acts[act + 1].move : leaves
            guard time >= acts[act].move.start, time < goes.ends else { return nil }
            return ((1 - acts[act].move.run(band, time)) * steps[act] - goes.run(band, time) * steps[act + 1]) * ShearLayout.way(band)
        }
    }

    /// From one stop's middle to the next's: a screen's width and more, and never closer than a gap.
    nonisolated static func step(_ one: Double, _ two: Double, _ room: PosterRoom) -> Double {
        let screen = room.screen.width
        return max((one + two) / 2 + screen * 0.04, screen / 2 + max(one, two) / 2 + screen * 0.005)
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let still = stage.reduceMotion, t = stage.time, screen = here.room.screen
        // The break has it from here on, as it stands.
        if stage.rests, t >= stage.exitStart { return }
        let show = Show(here, before: before, after: after, comes: stage.comes, goes: stage.goes, exit: stage.exitStart, still: still, stays: stage.rests)
        let edges = show.edges(at: t), slit = show.slit(at: t, still: still)
        // On its own ground: dark on the light bands, light on the deep ones.
        let paint = stage.paints?.line(stage.line.seed)
        // Not carried in: its view is first drawn when it is all but here.
        let there = stage.comes == nil && !still ? Easing.smoothstep((t - here.line.start + 0.05) / 0.07) : 1
        guard there > 0.004 else { return }

        for (a, act) in show.acts.enumerated() {
            let stop = act.stop, cut = edges == stop.edges
            let away = (0..<bands).map { edges[$0 + 1] - edges[$0] > 0.01 ? show.away(a, $0, at: t) : nil }
            guard away.contains(where: { $0 != nil }) else { continue }
            let few = here.line.timed && !still && a < here.stops.count && stop.spots.count > 1, home = away.allSatisfy { $0 == nil || $0 == 0 }
            for spot in stop.spots {
                let acted = pen.acts.isEmpty ? nil : pen.acted(spot.type, spot.word) { spot.at + $0 * spot.size }
                let coat = pen.coat(spot.word, waiting: few ? 0.5 : 1), map = { (p: PosterPoint) in spot.at + p * spot.size }
                let shading = stage.tiles ? .color(pen.ink.tileText) : pen.shading(coat, spot.type, map), seen = stage.tiles ? 1 : coat.waiting
                let tile = stage.tiles && paint == nil ? pen.tile(spot.type, map) : Path()
                /// The word, `x` along; `band`: only what is in it, where that is.
                func put(_ x: Double, _ band: Int?) {
                    guard !pen.dry else { return }
                    let shading = paint.map { .color((light(band ?? 1) ? $0.field : $0.type).colour) } ?? shading, seen = paint == nil ? seen : 1
                    func fill(_ path: Path, _ shading: GraphicsContext.Shading, _ opacity: Double = 1, clipped: Bool = true) {
                        guard !path.isEmpty else { return }
                        var copy = pen.context
                        if let band { if clipped { copy.clip(to: strip(band, edges, slit, screen)) }; copy.translateBy(x: x, y: part(band, slit)) }
                        copy.opacity *= opacity * there
                        pen.fill(path, shading, in: copy)
                    }
                    fill(tile, .color(pen.ink.tileColour))
                    if let acted {
                        fill(acted.path, shading, seen)
                        for letter in acted.loose { fill(letter.path, shading, seen * letter.opacity) }
                    } else if let band, cut { fill(spot.cuts[band], shading, seen, clipped: false) } else { fill(spot.path, shading, seen) }
                    pictures(spot, seen * there, x, band.map { ($0, edges, slit) }, screen, pen)
                }
                if home, slit == 0, paint == nil || still { put(0, nil); continue }
                for b in 0..<bands {
                    guard let x = away[b], acted != nil || (edges[b] < spot.box.maxY + 40 && edges[b + 1] > spot.box.minY - 40), spot.box.maxX + x + 100 > screen.minX, spot.box.minX + x - 100 < screen.maxX else { continue }
                    put(x, b)
                }
            }
        }
        let middle = edges[bands / 2]
        if let tape = here.tape, let act = show.acts.lastIndex(where: { t >= $0.move.start }) {
            let now = Self.tape(tape, show, at: t), run = act > 0 ? show.acts[act].move.run(Tape.band, t) : 1
            func has(_ a: Int, _ word: Int) -> Double { a >= 0 && show.acts[a].stop.spots.contains { $0.word.id == word } ? 1 : 0 }
            read(tape, now, middle, slit, there, still: still, &pen) { word in
                // The one being sung is as strong as its word; under the whole line all of them are.
                let here = has(act - 1, word.id) * (1 - run) + has(act, word.id) * run
                return still && here == 0 ? nil : here * (still ? (t >= word.start ? 1 : 0) : Easing.smoothstep((t - word.start + 0.05) / 0.10))
            }
        }
        if let voice = here.voice { answer(voice, at: middle, slit, until: stage.goes.map { $0 + 0.45 } ?? .infinity, still, &pen) }
    }

    // MARK: The ground

    /// A piece of a band in one paint.
    struct Piece: Equatable { var band: Int, box: CGRect, earlier: Bool }

    /// Where each paint lies, over the whole picture once the ground is all there.
    static func pieces(_ here: Plan, before: Plan?, on ground: PosterGround) -> (edges: [Double], pieces: [Piece]) {
        // (Where a reading or another voice opens the cut through the middle, the bands part there, and the
        // wallpaper is what it is written on.)
        let slit = Show(here, before: before, after: nil, comes: ground.comes, goes: ground.goes, exit: ground.exitStart, still: false).slit(at: ground.time)
        let moves = moves(here, from: ground.turns, still: false), picture = ground.room.picture
        let edges = edges(zip(here.stops, moves).map { ($0.edges, $1) }, before: before?.stops.last?.edges, at: ground.time)
        var pieces: [Piece] = []
        for b in 0..<bands where edges[b + 1] - edges[b] > 0.01 {
            var low = picture.minX - 1, high = picture.maxX + 1
            if ground.here < 1 {
                // A band comes on the way it runs, and goes on the same way.
                let late = 0.05 * Double(b)
                let there = glide((ground.leaving ? 1 - ground.here : ground.here) * (1 + 0.05 * Double(bands)) - late), part = picture.width * there + 1
                if way(b) > 0 { if ground.leaving { high = picture.maxX - part } else { low = picture.maxX - part } } else { if ground.leaving { low = picture.minX + part } else { high = picture.minX + part } }
            }
            guard high > low else { continue }
            func add(_ from: Double, _ to: Double, _ earlier: Bool) { if to > from { pieces.append(Piece(band: b, box: CGRect(x: from, y: edges[b] + part(b, slit), width: to - from, height: edges[b + 1] - edges[b]), earlier: earlier)) } }
            // The new line's paint comes along the band just ahead of its first word.
            let run = before == nil ? 1 : moves.first?.run(b, ground.time) ?? 1
            if run >= 1 { add(low, high, false); continue }
            let front = min(high, max(low, picture.midX + way(b) * (picture.width / 2 + 1) * (1 - 2 * run)))
            if way(b) > 0 { add(low, front, true); add(front, high, false) } else { add(low, front, false); add(front, high, true) }
        }
        return (edges, pieces)
    }

    static func ground(_ here: Plan, before: Plan?, on ground: PosterGround, in context: inout GraphicsContext) {
        guard !ground.reduceMotion else {
            let turned = before == nil ? 1 : Easing.smoothstep((ground.time - ground.turns) / 0.4)
            context.fill(Path(ground.room.picture.insetBy(dx: -1, dy: -1)), with: .color(Perceptual.mix(ground.paintBefore.field, ground.paint.field, turned).colour.opacity(ground.here)))
            return
        }
        let pieces = pieces(here, before: before, on: ground).pieces
        // Each paint once, side by side. What is laid first goes on a point
        // under what is laid over it, so that nothing shows between them
        // wherever the cut falls: the deep under the light, the old line's under the new one's.
        let under = ground.here < 1 ? 0.0 : 1
        for (isLight, earlier) in [(false, true), (false, false), (true, true), (true, false)] {
            var path = Path()
            for piece in pieces where light(piece.band) == isLight && piece.earlier == earlier { path.addRect(piece.box.insetBy(dx: earlier ? -1 : 0, dy: isLight ? 0 : -under)) }
            guard !path.isEmpty else { continue }
            let paint = earlier ? ground.paintBefore : ground.paint
            context.fill(path, with: .color((isLight ? paint.type : paint.field).colour))
        }
    }

    /// Where a band is on the screen, with the cut through the middle open by `slit`.
    private static func strip(_ band: Int, _ edges: [Double], _ slit: Double, _ screen: CGRect) -> Path {
        Path(CGRect(x: screen.minX - 2, y: edges[band] + part(band, slit), width: screen.width + 4, height: edges[band + 1] - edges[band]))
    }

    /// The letters that are pictures (emoji), whole or what of them is in a band.
    private static func pictures(_ spot: Plan.Spot, _ opacity: Double, _ x: Double, _ cut: (band: Int, edges: [Double], slit: Double)?, _ screen: CGRect, _ pen: PosterPen) {
        for letter in spot.type.letters {
            guard let box = letter.picture, !pen.dry else { continue }
            var copy = pen.context, y = 0.0
            if let cut { copy.clip(to: strip(cut.band, cut.edges, cut.slit, screen)); y = part(cut.band, cut.slit) }
            copy.opacity *= opacity
            copy.draw(Text(letter.text).font(.system(size: max(1, box.width * spot.size * 0.9))),
                      at: CGPoint(x: spot.at.x + (letter.x + box.midX) * spot.size + x, y: spot.at.y + box.midY * spot.size + y))
        }
    }

    /// The tape in the cut at `middle`, no more of it than that is open.
    /// `lit`: how strong a word's is, 0 to 1; nil where it is not there.
    private static func read(_ tape: Tape, _ now: (at: Double, size: Double, away: Double), _ middle: Double, _ slit: Double, _ opacity: Double, still: Bool, _ pen: inout PosterPen, _ lit: (PosterLine.Word) -> Double?) {
        let screen = CGRect(x: tape.edge.minX, y: middle - slit / 2, width: tape.edge.width, height: slit), from = screen.midX + now.away
        guard slit > 1 else { return }
        var own = pen
        own.acts = [:]
        if slit < now.size * 1.36 { own.context.clip(to: Path(screen)) }
        for piece in tape.pieces {
            guard from + (piece.high - now.at) * now.size > screen.minX, from + (piece.low - now.at) * now.size < screen.maxX, let lit = lit(piece.word) else { continue }
            own.word(piece.type, piece.word, opacity: opacity * (0.36 + 0.64 * lit), waiting: 1) { p in PosterPoint(from + (piece.at.x + p.x * piece.em - now.at) * now.size, middle + (piece.at.y + p.y * piece.em) * now.size) }
        }
    }

    /// The other voice, a word at a time as it is sung: in the cut at `middle` as far as that is open, or over the words.
    private static func answer(_ voice: Voice, at middle: Double, _ slit: Double, until: Double, _ still: Bool, _ pen: inout PosterPen) {
        let t = pen.time, down = voice.through ? middle - (voice.top + voice.foot) / 2 : 0
        for (k, own) in voice.answers.enumerated() {
            let away: Double
            if still { guard voice.now(at: t) == k else { continue }; away = own.along(at: t) }
            else { guard let now = voice.away(k, at: t, until: until) else { continue }; away = now * voice.wide }
            // (Words of its own: the pen takes a word's colour from the line it is on.)
            var other = PosterPen(context: pen.context, ink: pen.ink, line: own.line, time: pen.time, scale: pen.scale, tiles: pen.tiles, still: pen.still, dry: pen.dry)
            if voice.through { other.context.clip(to: Path(CGRect(x: own.box.midX - voice.wide, y: middle - slit / 2, width: voice.wide * 2, height: slit))) }
            for (word, set) in zip(own.line.words, own.types) {
                func put(_ x: Double, _ pen: inout PosterPen) { pen.word(set.type, word, waiting: 0.42) { p in PosterPoint(set.at.x + x + p.x * own.size, set.at.y + down + p.y * own.size) } }
                let along = own.over > 0 ? own.along(at: t) : 0, apart = still || voice.through ? 0 : 0.30 * own.size * (1 - glide((t - word.start + 0.10) / 0.22)), runs = away - along
                if voice.through || (apart == 0 && runs == 0) { put(away, &other); continue }
                for upper in [true, false] {
                    var half = other
                    half.context.clip(to: Path(CGRect(x: own.box.midX - voice.wide, y: upper ? voice.top - voice.foot + own.box.midY.rounded() : own.box.midY.rounded(), width: voice.wide * 2, height: voice.foot - voice.top)))
                    put(along + (runs - apart) * (upper ? 1 : -1), &half)
                }
            }
        }
    }

    // MARK: The break

    /// The bands with nobody singing. Each is played by its part of the music,
    /// the lowest at the foot: it draws its slice of the word as tall as that
    /// is loud, and runs off with it to its own side, so that a loud moment
    /// pulls the word apart and a quiet one lets the halves meet. Every few
    /// seconds the bands run on to another word of the line. Before the
    /// singing returns they bring the line that is to come, whole and paler,
    /// for it to be read; they fall still on it, are drawn back a little
    /// against their own way, and let go.
    struct Play {
        /// `ahead`: it is what is to be sung next.
        struct Act { var stop: Plan.Stop, move: Move, step: Double, ahead = false }
        var acts: [Act]
        /// The run that takes the first of them away, and the last.
        var first: Move, leaves: Move, off: Double
        /// Where the bands are now, how far along its own way each has been pulled, and how far open the cut is.
        var edges: [Double], pulled: [Double], slit = 0.0
        var time: Double, room: PosterRoom

        /// A run of the bands from word to word: at leisure, one after another
        /// down the picture, and the longer the break lasts the later each after the one above it.
        static let span = 0.95, late = 0.075, every = 4.2

        /// `hears`: the music as the bands follow it; without, as it is at that moment. `pixel`: how many there are to a point.
        init?(_ rest: PosterRest, before: Plan?, after: Plan?, hears: Music? = nil, pixel: Double = 1) {
            guard let plan = before ?? after, let last = plan.stops.last else { return nil }
            let t = rest.time, takes = rest.takes, picture = rest.room.picture, screen = rest.room.screen.width, finite = rest.gives.isFinite
            // (Off the screen just as the next line's own view begins.)
            let ends = rest.gives - 0.42, settles = min(2.3, 0.45 * (ends - takes))
            // What stands there: what the line before ended on.
            var acts: [Act] = []
            let whole = before != nil && ShearLayout.gathers(plan, leaves: takes, last: true) != nil && plan.whole != nil
            if before != nil { acts.append(Act(stop: whole ? plan.whole! : last, move: Move(start: -.infinity, span: 0.4), step: 0)) }
            // The words it runs on to, and what it ends on.
            // (Where there is little time the next line comes sooner, for it to be read at all.)
            let from = before == nil ? takes + 0.25 : takes + min(1.9, max(0.8, ends - settles - Play.span - takes)), room = ends - settles - Play.span - from
            // (Not a word too small to be worth a look, unless there is no other.)
            let long = plan.stops.filter { stop in stop.spots.contains { $0.word.text.count > 2 || LyricScript.keepsSyllables($0.word.text) } }, words = (long.isEmpty ? plan.stops : long) + (plan.whole.map { [$0] } ?? [])
            let many = finite ? (room >= 0 ? 1 + Int(room / (Play.every * 0.8)) : before == nil ? 1 : 0) : Int.max, every = finite && many > 1 ? room / Double(many - 1) : Play.every
            // (With time for one of them only, that is the last.)
            let start = many == 1 && before != nil ? from + room : from
            func move(_ k: Int) -> Move { Move(start: start + Double(k) * every, span: many == 1 && before == nil ? min(Play.span, 0.3 * rest.span) : Play.span, late: k == many - 1 ? Play.late : Play.late + 0.022 * Double(min(k, 5))) }
            var k = max(0, min(many, Int(((t - start) / every).rounded(.down)) + 1) - 3)
            while k < many, move(k).start <= t {
                let final = k == many - 1, next = final ? after?.whole : nil
                acts.append(Act(stop: next ?? (final && (many > 1 || whole || before == nil) ? last : words[k % words.count]), move: move(k), step: 0, ahead: next != nil)); k += 1
            }
            guard !acts.isEmpty else { return nil }
            for i in acts.indices { acts[i].step = ShearLayout.step(i > 0 ? acts[i - 1].stop.box.width : acts[i].stop.box.width, acts[i].stop.box.width, rest.room) }
            self.acts = acts; time = t; self.room = rest.room
            leaves = Move(start: rest.reduceMotion ? .infinity : ends, span: 0.40, late: 0.010)
            first = many > 0 ? move(0) : leaves
            self.off = ShearLayout.step(acts[acts.count - 1].stop.box.width, after?.stops.first.map { Double($0.box.width) } ?? 0, rest.room)

            // The cut stands open for the reading of the line before until that has run off along it, and for the next one's as it comes.
            let act = acts[acts.count - 1], along = ShearLayout.glide((t - act.move.start) / (act.move.ends - act.move.start))
            if before != nil {
                slit = acts[0].stop.slit * (1 - ShearLayout.glide((t - first.start - first.span * 0.25) / first.span))
                if let voice = plan.voice { slit = max(slit, voice.open(at: t)) }
            }
            if act.ahead { slit = max(slit, act.stop.slit * along) }
            slit = (slit / 2).rounded() * 2

            // How much of the music there is in it: it comes in, and falls still ahead of the singing.
            let come = Easing.smoothstep((t - takes) / min(1.4, 0.4 * rest.span)), calm = finite ? Easing.smoothstep((t - (ends - settles)) / min(1.1, settles * 0.6)) : 0, builds = 0.75 + 0.40 * Easing.smoothstep((t - takes) / (finite ? min(24, 0.6 * rest.span) : 24)), amount = come * (1 - calm) * builds
            // Where the cuts are by themselves, on their way from word to word.
            var own = act.stop.edges
            if acts.count > 1, along < 1 { own = zip(acts[acts.count - 2].stop.edges, own).map { $0 + ($1 - $0) * along } }
            let music = hears ?? Music(rest)
            if amount > 0 {
                let deep = (1...4).map { own[$0 + 1] - own[$0] }, all = deep.reduce(0, +), room = picture.height * 0.86 - slit, spare = max(0, room / all - 1), voices = music.slow, mean = voices.reduce(0, +) / 4
                var tall = zip(deep, voices).map { $0 * (1 + amount * (spare * (0.25 + 1.25 * mean) + 1.2 * ($1 - mean))) }
                let sum = tall.reduce(0, +), fit = min(1, room / sum), half = (sum * fit + slit) / 2
                tall = tall.map { max(4, $0 * fit) }
                let centre = min(picture.maxY - picture.height * 0.05 - half, max(picture.minY + picture.height * 0.05 + half, (own[1] + own[5]) / 2))
                own[1] = centre - tall.reduce(0, +) / 2
                for b in 1...4 { own[b + 1] = own[b] + tall[b - 1] }
            }
            // (On whole pixels, as everywhere, but no coarser: they move slowly here.)
            let fine = max(1, pixel.rounded())
            edges = own.enumerated().map { $0 == 0 || $0 == 6 ? $1 : (($1 - own[0]) * fine).rounded() / fine + own[0] }
            // Drawn back like a bow over the last second and a half, and let go.
            let draws = min(1.5, settles * 0.65), back = finite ? pow(min(1, max(0, (t - (ends - draws)) / draws)), 3) * (act.ahead ? 0.030 : 0.045) : 0
            pulled = (0..<ShearLayout.bands).map { b in screen * (amount * music.quick[min(3, max(0, b - 1))] * 0.045 + back) }
        }

        /// How far from home an act's slice in a band is; nil where it is not there.
        func away(_ a: Int, _ band: Int) -> Double? {
            let next = a + 1 < acts.count ? acts[a + 1].move : leaves, step = a + 1 < acts.count ? acts[a + 1].step : off
            guard time >= acts[a].move.start, time < next.ends else { return nil }
            return ((1 - acts[a].move.run(band, time)) * acts[a].step - next.run(band, time) * step + pulled[band]) * ShearLayout.way(band)
        }
    }

    /// The music as the four bands with letters on them follow it, the top one
    /// first: how deep each is, slowly, and how far it is pulled, sooner. Things
    /// this large that followed every stroke would flicker.
    struct Music {
        var time: Double, takes: Double, slow: [Double], quick: [Double]
        /// What the two are on their way to: they have weight, and set out softly at a stroke.
        private var to: (slow: [Double], quick: [Double])
        init(_ rest: PosterRest) {
            time = rest.time; takes = rest.takes
            slow = (1...4).map { b in let v = min(1, max(0, (rest.voice(1 - (Double(b) - 0.5) / 4) - 0.10) / 0.80)); return v * v * (3 - 2 * v) * 0.6 + v * 0.4 }
            quick = slow.map { $0 * (0.35 + 0.80 * rest.level) }
            to = (slow, quick)
        }
        func next(_ rest: PosterRest) -> Music {
            var now = Music(rest)
            let dt = rest.time - time
            guard abs(dt) < 0.25, rest.takes == takes else { return now }
            // (Two screens are not quite at one time.)
            guard dt > 0 else { var same = self; same.time = rest.time; return same }
            func ease(_ a: Double, _ b: Double, _ up: Double, _ down: Double) -> Double { a + (b - a) * (1 - exp(-dt / (b > a ? up : down))) }
            now.to = (zip(to.slow, now.slow).map { ease($0, $1, 0.10, 0.45) }, zip(to.quick, now.quick).map { ease($0, $1, 0.05, 0.20) })
            now.slow = zip(slow, now.to.slow).map { ease($0, $1, 0.16, 0.35) }; now.quick = zip(quick, now.to.quick).map { ease($0, $1, 0.075, 0.20) }
            return now
        }
    }
    /// (Twice in one frame, for two pictures of it, it is the same.)
    private static var heard: Music?
    private static func hears(_ rest: PosterRest) -> Music {
        if let heard, heard.time == rest.time, heard.takes == rest.takes { return heard }
        let now = heard?.next(rest) ?? Music(rest)
        heard = now
        return now
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let t = rest.time, screen = rest.room.screen
        guard let play = Play(rest, before: before, after: after, hears: hears(rest), pixel: pen.scale) else { return }
        // (Words of the next line's own: the pen takes a word's colour from the line it is on.)
        var next = pen
        if let after, before != nil { next = PosterPen(context: pen.context, ink: pen.ink, line: after.line, time: pen.time, scale: pen.scale, still: pen.still, dry: pen.dry) }
        if rest.reduceMotion {
            // It stands as it stood (under Reduce Motion a line ends on its last word), and goes slowly.
            guard let stop = before != nil ? before?.stops.last : after?.stops.first else { return }
            let leaves = rest.gives.isFinite ? 1 - Easing.smoothstep((t - rest.gives + 0.9) / 0.8) : 1, comes = before == nil ? Easing.smoothstep(rest.since / 1.5) * 0.6 : 1, slit = stop.slit
            for spot in stop.spots { for b in 0..<bands where !spot.cuts[b].isEmpty { pen.fill(spot.cuts[b].offsetBy(dx: 0, dy: part(b, slit)), .color(ink(spot.word, sung: before != nil, pen)), leaves * comes) } }
            if let tape = (before ?? after)?.tape, let place = tape.places.indices.contains((before?.stops.count ?? 1) - 1) ? tape.places[(before?.stops.count ?? 1) - 1] : tape.places.last {
                read(tape, (place.at, place.size, 0), stop.edges[bands / 2], slit, leaves * comes, still: true, &pen) { word in stop.spots.contains { $0.word.id == word.id } ? 1 : nil }
            }
            return
        }
        // Off a ground that goes as the break begins: from its paints into the lyric's own colours, not at once.
        let turned = Easing.smoothstep((rest.since - 0.05) / 0.45), dye = turned < 1 ? before.flatMap { line in rest.sungIn.map { $0.line(line.line.seed) } } : nil
        for (a, act) in play.acts.enumerated() {
            let from = act.stop.edges, own = before == nil || act.ahead ? next : pen, colours = act.stop.spots.map { ink($0.word, sung: before != nil && !act.ahead, own) }, seen = act.ahead ? waiting : 1
            for b in 0..<bands where play.edges[b + 1] - play.edges[b] > 0.5 {
                guard let x = play.away(a, b), act.stop.box.maxX + x > screen.minX, act.stop.box.minX + x < screen.maxX, !pen.dry else { continue }
                var copy = pen.context
                copy.opacity *= seen
                copy.translateBy(x: x, y: play.edges[b] + part(b, play.slit)); copy.scaleBy(x: 1, y: (play.edges[b + 1] - play.edges[b]) / (from[b + 1] - from[b])); copy.translateBy(x: 0, y: -from[b])
                for (spot, colour) in zip(act.stop.spots, colours) {
                    if !spot.cuts[b].isEmpty {
                        if let dye, !act.ahead { copy.fill(spot.cuts[b], with: .color((light(b) ? dye.field : dye.type).colour)); copy.fill(spot.cuts[b], with: .color(colour.opacity(turned))) } else { copy.fill(spot.cuts[b], with: .color(colour)) }
                    }
                    if spot.type.letters.contains(where: { $0.picture != nil }) { var shown = pen; shown.context = copy; pictures(spot, 1, 0, (b, from, 0), screen.insetBy(dx: -abs(x), dy: 0), shown) }
                }
            }
        }
        let middle = play.edges[bands / 2]
        if let before, let tape = before.tape {
            // The line's reading goes slowly on along the cut, and off with the first run.
            let place = stood(tape, play, before), whole = play.acts[0].stop.spots
            let away = -screen.width * (0.012 * pow(min(2.5, rest.since), 2) + 1.05 * play.first.run(Tape.band, t))
            if away > -screen.width { read(tape, (place.at, place.size, away), middle, play.slit, 1, still: false, &pen) { word in whole.contains { $0.word.id == word.id } ? 1 : 0 } }
        }
        if let after, let tape = after.tape, let act = play.acts.last, act.ahead, let place = tape.places.last {
            let away = screen.width * 1.05 * (1 - act.move.run(Tape.band, t) - play.leaves.run(Tape.band, t))
            read(tape, (place.at, place.size, away), middle, play.slit, waiting, still: false, &next) { _ in 1 }
        }
        if let voice = before?.voice { answer(voice, at: middle, play.slit, until: .infinity, false, &pen) }
    }
    /// How strongly the line that is to come is seen ahead of the singing.
    static let waiting = 0.55
    /// Where the reading of the line before stands as the break begins.
    private static func stood(_ tape: Tape, _ play: Play, _ before: Plan?) -> Tape.Place {
        let stops = before?.stops.count ?? 1
        return tape.places[min(tape.places.count - 1, play.acts[0].stop.spots.count == before?.whole?.spots.count ? stops : stops - 1)]
    }
    /// A word's lyric colour in a break: as its line left it, or as it will be sung.
    private static func ink(_ word: PosterLine.Word, sung: Bool, _ pen: PosterPen) -> Color {
        let count = pen.line.words.count
        let sample = sung ? pen.coat(word).sample : pen.ink.sample(slot: count > 1 ? Double(word.id) / Double(count - 1) : 0.5, seed: UInt64(abs(pen.line.seed &+ word.id)), back: 0, odd: word.id % 2 == 1)
        return sample.sweeps ? sample.sung : sample.rest
    }
}
