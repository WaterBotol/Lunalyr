import CoreText
import SwiftUI
import simd

/// The two typefaces a mix is set in, whichever layout has the stage: one for
/// everything large and one beside it for everything small. (The owner, 27 Dec
/// 2026: "the mixes dont seem very visually cohesive so far": every layout
/// brought a typeface of its own.)
struct MixType: Hashable, Sendable {
    /// PostScript names.
    var large: String, small: String
    /// Capitals, for what is large.
    var capitals = true
    /// What is small is set in capitals too, well apart.
    var spaced = false
    /// Its pages are little scenes (`TypesetLayout.Form.scenes`).
    var scenes = false
}

/// Typeset: what holds a mix together. Every line is a page set in one of a few
/// arrangements, all of them in the same two typefaces: along a curve, on its
/// side, in rows as wide as one another. The pages lie side by side on one great
/// sheet; the camera goes from each to the next, and a word that both have flies
/// from its place in the one to its place in the other. A verse is set small,
/// with room about it; a chorus fills the screen.
///
/// Only mixes use it. The arrangements are the kinds the owner likes best;
/// the type, the sheet and the movement are its own.
enum TypesetLayout: PosterLayout {
    static let timing = LyricComposition.typeset.posterTiming!
    static let restShare = 0.14

    /// (Which: the owner, 27 Dec 2026, liked most, but not those in
    /// the first three films. Those had a headline between small rows, words in a margin, plain rows,
    /// a sandwich and an aside: all out. So are two whose words hung and swung, from the top edge or from their row:
    /// "makes them dangle likr a bat is too hard to read so get rid of it".)
    enum Form: String, CaseIterable {
        /// The first half small at the upper left, the second large at the lower right.
        case split
        /// Each word a step down, a step along and larger.
        case stair
        /// The first or the last word on its side, as tall as the page.
        case tower
        /// Rows of the small typeface, with the one word in the large.
        case verse
        /// Along an arch, or along a smile.
        case arc
        /// Along one long swell.
        case wave
        /// The one word upright through the middle, the rest small along the line it crosses.
        case cross
        /// Along the top, and down the side.
        case corner
        /// The first and the last on their sides at the two edges, the rest between them.
        case bookends
        /// Rows that grow shorter and larger towards the last word.
        case pyramid
        /// Rows as wide as one another, each as large as that makes it: one word to a row, or a few. Takes any line.
        case column
        /// The one word huge and faint behind, the line small upon it.
        case billboard
        /// The line on a slant, with itself above and below, faint, sliding past.
        case marquee
        /// Six little scenes (`TypesetScenes`): each a line's words and a few strokes that belong to them.
        /// The words are the stops of a metro line, which is drawn on from each to the next.
        case route
        /// A viewfinder snaps from word to word.
        case finder
        /// A list, ticked off as it is sung.
        case list
        /// Typed into a search field, which grows with it.
        case field
        /// One word at a time in the ring of a film's countdown, a hand going round.
        case countdown
        /// The one word as large as the page, the others stuck on it.
        case sticker
        static let scenes: [Form] = [.route, .finder, .sticker, .field, .list, .countdown]
        static let quiet: [Form] = [.arc, .billboard, .corner, .wave, .column, .cross, .split, .stair]
        static let loud: [Form] = [.marquee, .pyramid, .stair, .bookends, .column, .billboard, .tower]
        /// For a word or two, and for more than most pages hold.
        static let few: [Form] = [.marquee, .column, .arc, .billboard], many: [Form] = [.verse, .column, .billboard, .split]
    }

    // MARK: The plan

    /// What words lie along where a page has no straight rows: points of it at even steps of its own length, so
    /// letters keep their widths however steep it is.
    struct Curve {
        var step: Double
        var points: [PosterPoint] = []
        var angles: [Double] = []
        func at(_ s: Double) -> (point: PosterPoint, angle: Double) {
            let k = min(Double(points.count - 1), max(0, s / step)), i = min(points.count - 2, Int(k)), part = k - Double(i)
            let angle = angles[i] + (angles[i + 1] - angles[i]) * part, over = s - k * step
            return (points[i] + (points[i + 1] - points[i]) * part + PosterPoint(cos(angle), sin(angle)) * over, angle)
        }
    }
    struct Spot {
        var word: PosterLine.Word, type: PosterType
        /// Its baseline's start, and an em.
        var at: PosterPoint, size: Double
        var large: Bool
        /// How far it is turned, clockwise: a quarter reads from the top down.
        var angle = 0.0
        /// The curve it lies on, and how far along it begins.
        var curve: Curve? = nil
        var along = 0.0
        /// Its outline where it rests on the page: moving the page, or the word on it, moves that.
        var path = Path()
        /// Some of it is a picture (an emoji), and is drawn letter by letter.
        var pictured = false

        func place(_ p: PosterPoint) -> PosterPoint {
            if let curve { let on = curve.at(along + p.x * size); return on.point + PosterPoint(-sin(on.angle), cos(on.angle)) * p.y * size }
            guard angle != 0 else { return at + p * size }
            let c = cos(angle), s = sin(angle)
            return at + PosterPoint(p.x * c - p.y * s, p.x * s + p.y * c) * size
        }
        var box: CGRect {
            let b = type.box, across = curve == nil ? [b.minX, b.maxX] : (0...6).map { b.minX + b.width * Double($0) / 6 }
            let all = across.flatMap { [PosterPoint($0, b.minY), PosterPoint($0, b.maxY)] }.map(place)
            let low = all.reduce(all[0], simd_min), high = all.reduce(all[0], simd_max)
            return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
        }
    }
    /// Something faint behind the words, in the colour of one of them (`TypesetLayout.ghosted`).
    struct Ghost {
        var path: Path, word: Int, strength: Double
        /// An em of it. How far along its slant and across it lies; how fast it goes against the line, or with it.
        var size = 1.0, off = PosterPoint(0, 0), pulls = 0.0
    }
    struct Plan {
        var line: PosterLine, room: PosterRoom
        var form: Form, spots: [Spot], star: Int
        var ghosts: [Ghost] = []
        var play = Play()
    }

    /// Words that carry little by themselves: never the largest.
    nonisolated static let slight: Set<String> = ["a", "an", "the", "and", "or", "but", "so", "to", "of", "in", "on", "at", "by", "for", "from", "with", "as", "is", "it", "its", "it's", "i", "i'm", "im", "you", "your", "he", "she", "we",
                                      "they", "me", "my", "be", "am", "are", "was", "were", "been", "do", "did", "does", "that", "this", "than", "then", "if", "no", "not", "just", "like", "i'll", "i've", "you're", "don't", "can't",
                                      "into", "all", "up", "out", "oh", "ooh", "yeah", "will", "would", "have", "has", "had", "his", "her", "our", "their", "every", "some", "what", "when", "where", "who", "how", "there", "there's", "that's"]
    nonisolated static func key(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }.replacingOccurrences(of: "’", with: "'") }
    nonisolated static func matters(_ word: PosterLine.Word) -> Bool { !slight.contains(key(word.text)) }

    /// The word a line is about, as far as its length and the time it is held for say.
    nonisolated static func star(_ line: PosterLine) -> Int {
        var best = 0, most = -1.0
        for (i, word) in line.words.enumerated() {
            let letters = Double(min(9, word.text.count)), held = line.timed ? min(1.4, line.sung(word.length)) : 0
            let worth = (matters(word) ? 3 : 0) + letters * 0.45 + held * 2.2 + (i == line.words.count - 1 ? 0.8 : 0)
            if worth > most { most = worth; best = i }
        }
        return best
    }

    /// Whether a line can be set so, and still be read in its own order.
    static func suits(_ form: Form, _ line: PosterLine, _ star: Int) -> Bool {
        let n = line.words.count, long = line.words[star].text.count, longest = line.words.map(\.text.count).max() ?? 0
        switch form {
        case .split: return (4...14).contains(n)
        case .stair: return (3...6).contains(n)
        case .tower: return (3...9).contains(n) && long >= 4 && (star == 0 || star == n - 1)
        case .verse: return (3...16).contains(n)
        case .arc: return (2...9).contains(n) && longest <= 11
        case .wave: return (4...10).contains(n) && longest <= 11
        case .cross: return (3...9).contains(n) && long >= 4 && star > 0 && star < n - 1
        case .corner: return (4...10).contains(n)
        case .bookends: return (4...12).contains(n) && matters(line.words[0]) && matters(line.words[n - 1])
        case .pyramid: return (3...12).contains(n)
        case .column: return true
        case .billboard: return (2...14).contains(n) && (4...10).contains(long)
        case .marquee: return (1...8).contains(n)
        case .route: return (3...8).contains(n) && longest <= 11
        case .finder: return (3...14).contains(n)
        case .list: return (3...12).contains(n)
        case .field: return (2...7).contains(n) && line.words.reduce(0) { $0 + $1.text.count } <= 36 && !line.rightToLeft
        case .countdown: return (2...8).contains(n) && longest <= 12
        case .sticker: return (2...8).contains(n) && (3...9).contains(long)
        }
    }
    static func form(_ line: PosterLine, _ star: Int, scenes: Bool = false) -> Form {
        // (A break's dots: nothing behind them and nothing round them.)
        if line.rest { return .column }
        if scenes {
            let pool = Form.scenes, from = abs(line.seed) % pool.count
            return pool.indices.lazy.map { pool[(from + $0) % pool.count] }.first { suits($0, line, star) } ?? .column
        }
        // The next of its pool, line by line; where that does not suit, one well past it, not the one the next line will have.
        let n = line.words.count, pool = n <= 2 ? Form.few : n > 10 ? Form.many : line.loud ? Form.loud : Form.quiet, from = abs(line.seed) % pool.count
        return pool.indices.lazy.map { pool[(from + $0 * 3) % pool.count] }.first { suits($0, line, star) } ?? .column
    }

    /// Every word of a line in one typeface, and the room between two of them, in ems.
    private struct Kind {
        var types: [PosterType], gap: Double
        /// How tall: a capital, or whatever stands taller (Arabic does).
        var cap: Double { types.map { TypesetLayout.up($0) }.max() ?? 0.7 }
        /// How far anything hangs under its baseline.
        func foot(_ ids: Range<Int>) -> Double { max(0, ids.map { types[$0].box.maxY }.max() ?? 0) }
        var foot: Double { foot(types.indices) }
        subscript(_ i: Int) -> PosterType { types[i] }
    }

    /// How far a word stands over its baseline, and hangs under it, in ems.
    nonisolated static func up(_ type: PosterType) -> Double { max(type.cap, -type.box.minY) }
    nonisolated static func down(_ type: PosterType) -> Double { max(0, type.box.maxY) }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        guard !line.words.isEmpty else { return Plan(line: line, room: room, form: .column, spots: [], star: 0) }
        let star = star(line)
        return set(line, in: room, as: form(line, star, scenes: room.type?.scenes == true), star: star)
    }

    static func set(_ line: PosterLine, in room: PosterRoom, as form: Form, star: Int) -> Plan {
        let style = room.type ?? MixType(large: "AvenirNext-Heavy", small: "Georgia-Italic"), words = line.words, n = words.count, right = line.rightToLeft
        let heavy = PosterFace.named(style.large), light = PosterFace.beside(style.small)
        let square = words.contains { LyricRuns.writtenWithoutSpaces($0.text) }
        let largeTypes = words.map { PosterType.set(style.capitals ? $0.text.uppercased() : $0.text.lowercased(), heavy, tracking: square ? 0.01 : -0.012, curve: 14) }
        let smallTypes = words.map { PosterType.set(style.spaced ? $0.text.uppercased() : $0.text, light, tracking: style.spaced ? 0.14 : 0, curve: 8) }
        let large = Kind(types: largeTypes, gap: 0.24), small = Kind(types: smallTypes, gap: style.spaced ? 0.46 : 0.30)
        let page = line.loud ? room.wide.insetBy(dx: room.wide.width * 0.03, dy: 0) : room.block, W = page.width, H = page.height, X = page.minX, Y = page.minY
        var spots = [Spot?](repeating: nil, count: n), ghosts: [Ghost] = [], play = Play()

        func wide(_ ids: Range<Int>, _ kind: Kind) -> Double { ids.reduce(0) { $0 + kind.types[$1].advance } + kind.gap * Double(max(0, ids.count - 1)) }
        /// A row, from `x` (`lean` 0: its left edge there, 1: its right, 0.5: its middle).
        func row(_ ids: Range<Int>, _ kind: Kind, _ size: Double, _ x: Double, _ base: Double, _ lean: Double, large isLarge: Bool) {
            var at = x - wide(ids, kind) * size * lean
            for i in right ? Array(ids.reversed()) : Array(ids) {
                spots[i] = Spot(word: words[i], type: kind[i], at: PosterPoint(at, base), size: size, large: isLarge)
                at += (kind[i].advance + kind.gap) * size
            }
        }
        /// As many rows as it takes, none wider than `most`: smaller, where one word is wider than that by itself.
        func fitted(_ ids: Range<Int>, _ kind: Kind, _ size: Double, _ most: Double) -> (rows: [Range<Int>], size: Double) {
            let own = min(size, most / max(0.1, ids.map { kind[$0].advance }.max() ?? 0.1))
            return (wrapped(ids, kind, own, most), own)
        }
        /// As many rows as it takes, none wider than `most`.
        /// All the words, one after another along a curve.
        func lay(on curve: Curve, _ size: Double, _ gap: Double) {
            var along = 0.0, middles = [Double](repeating: 0, count: n)
            for i in right ? Array((0..<n).reversed()) : Array(0..<n) {
                spots[i] = Spot(word: words[i], type: large[i], at: curve.at(along).point, size: size, large: true, angle: curve.at(along + large[i].advance * size / 2).angle, curve: curve, along: along)
                middles[i] = along + large[i].advance * size / 2
                along += (large[i].advance + gap) * size
            }
            play.track = middles
        }
        func wrapped(_ ids: Range<Int>, _ kind: Kind, _ size: Double, _ most: Double) -> [Range<Int>] {
            guard !ids.isEmpty else { return [] }
            for count in 1...ids.count {
                let rows = PosterRows.share(ids.map { kind[$0].advance + kind.gap }, count).map { ids.lowerBound + $0.lowerBound..<ids.lowerBound + $0.upperBound }
                if rows.allSatisfy({ wide($0, kind) * size <= most }) || count == ids.count { return rows }
            }
            return [ids]
        }
        /// Rows one under another from `top`; the foot of the last.
        @discardableResult func rows(_ sets: [Range<Int>], _ kind: Kind, _ size: Double, _ x: Double, _ top: Double, _ lean: Double, large isLarge: Bool, lead: Double = 1.24) -> Double {
            let cap = kind.cap, lead = max(lead, kind.cap + kind.foot * 0.9 + 0.06)
            for (k, ids) in sets.enumerated() { row(ids, kind, size, x, top + cap * size + Double(k) * size * lead, lean, large: isLarge) }
            return top + cap * size + Double(max(0, sets.count - 1)) * size * lead
        }
        func high(_ count: Int, _ kind: Kind, _ size: Double, lead: Double = 1.24) -> Double { count == 0 ? 0 : kind.cap * size + Double(count - 1) * size * max(lead, kind.cap + kind.foot * 0.9 + 0.06) }
        /// Rows as wide as one another, one on another, between `x` and as far on as `room`: as many as fill it best, none of them
        /// more than about three times another's size.
        func block(_ ids: Range<Int>, _ most: Double, _ deep: Double, _ x: Double, _ room: Double, _ lean: Double) {
            let gap = 0.034 * H
            func ink(_ ids: Range<Int>) -> Double { max(0.1, wide(ids, large)) }
            func tall(_ ids: Range<Int>) -> Double { ids.reduce(0) { max($0, up(large[$1])) } + ids.reduce(0) { max($0, down(large[$1])) } * 0.8 }
            var best: (sets: [Range<Int>], across: Double, worth: Double) = ([ids], 0, -1)
            for count in 1...min(6, ids.count) {
                let sets = PosterRows.share(ids.map { large[$0].advance + 0.24 }, count).map { ids.lowerBound + $0.lowerBound..<ids.lowerBound + $0.upperBound }, all = sets.reduce(0) { $0 + tall($1) / ink($1) }
                let across = min(most, (deep - gap * Double(count - 1)) / all), widths = sets.map(ink), odd = widths.max()! / widths.min()!
                let worth = across * all * across / (odd > 3.2 ? odd : 1)
                if worth > best.worth { best = (sets, across, worth) }
            }
            var y = Y + (H - best.sets.reduce(0) { $0 + tall($1) / ink($1) } * best.across - gap * Double(best.sets.count - 1)) / 2
            for ids in best.sets {
                let own = best.across / ink(ids), over = ids.reduce(0) { max($0, up(large[$1])) }
                row(ids, large, own, x + (room - best.across) * lean, y + over * own, 0, large: true); y += tall(ids) * own + gap
            }
        }
        /// The size of a line that runs through the page: as large as it can be, and no larger than it can still be read at as it goes by.
        func running(_ tall: Double, _ long: Double) -> Double {
            let time = max(0.3, line.sung(words[n - 1].start - words[0].start))
            let widest: Double = large.types.map(\.advance).max() ?? 1, high: Double = H * tall / large.cap, wide: Double = room.wide.width * 0.74 / widest
            guard n > 1, line.timed else { return min(high, wide) }
            let far: Double = long * Double(n - 1) / Double(n)
            return min(high, wide, room.wide.width * 1.15 * time / far)
        }
        /// Which edge the page keeps to: it changes from line to line.
        let side = right ? 1.0 : [0, 1, 0, 0.5][abs(line.seed / 3) % 4], edge = X + W * side
        let note = min(H * 0.118, W * 0.085)

        switch form {
        case .split:
            // Where the singer takes the longest breath, near the middle.
            var mid = n / 2, longest = -Double.infinity
            for k in max(1, n / 2 - 1)...min(n - 1, n / 2 + 1) {
                let breath: Double = line.sung(words[k].start - words[k - 1].end), off: Double = abs(Double(k) - Double(n) / 2)
                if breath - 0.05 * off > longest { longest = breath - 0.05 * off; mid = k }
            }
            func fit(_ ids: Range<Int>, _ kind: Kind, _ most: Double, _ tall: Double) -> (rows: [Range<Int>], size: Double) {
                let one = min(most / wide(ids, kind), tall / kind.cap)
                guard ids.count > 3, one * kind.cap < tall * 0.62 else { return ([ids], one) }
                let two = PosterRows.share(ids.map { kind[$0].advance }, 2).map { ids.lowerBound + $0.lowerBound..<ids.lowerBound + $0.upperBound }
                return (two, min(most / (two.map { wide($0, kind) }.max() ?? 1), tall * 0.56 / (kind.cap + kind.foot * 0.5)))
            }
            let first = fit(0..<mid, small, W * 0.70, H * 0.17), second = fit(mid..<n, large, W * 0.80, H * 0.26)
            rows(first.rows, small, first.size, right ? X + W : X, Y + H * 0.14, right ? 1 : 0, large: false)
            let step = max(0.98, large.cap * 1.17 + large.foot * 0.8), tall = high(second.rows.count, large, second.size, lead: step)
            rows(second.rows, large, second.size, right ? X : X + W, Y + H * 0.88 - tall, right ? 0 : 1, large: true, lead: step)
        case .stair:
            let grows = (0..<n).map { 0.52 + 0.48 * Double($0) / Double(n - 1) }, cap = large.cap
            let step = cap * 1.34 + (style.capitals ? 0 : large.foot * 0.6), tall = grows.reduce(0) { $0 + step * $1 }, size = min(H * 0.92 / tall, (0..<n).map { W * 0.62 / max(0.1, large[$0].advance * grows[$0]) }.min() ?? 1)
            var y = Y + (H - tall * size) / 2
            for i in 0..<n {
                let own = size * grows[i], free = W - large[i].advance * own, along = Double(i) / Double(n - 1)
                y += step * own
                spots[i] = Spot(word: words[i], type: large[i], at: PosterPoint(X + free * (right ? 1 - along : along), y - (step - cap) * own * 0.5), size: own, large: true)
            }
        case .tower:
            let one = large[star], across = one.box.height, size = min(H * 0.98 / max(0.1, one.box.width), W * 0.24 / across), last = star == n - 1, atRight = last != right
            let x = atRight ? X + W + one.box.minY * size : X + max(0, one.box.maxY) * size
            spots[star] = Spot(word: words[star], type: one, at: PosterPoint(x, Y + (H - one.box.width * size) / 2 - one.box.minX * size), size: size, large: true, angle: .pi / 2)
            let ids = last ? 0..<n - 1 : 1..<n, most = W - across * size - W * 0.07
            block(ids, most, H * 0.94, atRight ? X : X + W - most, most, atRight ? 0 : 1)
        case .verse:
            // (The one word in the large typeface, as tall as the small letters about it stand.)
            var types = small.types; types[star] = large[star].scaled(1.14 * small[star].cap / large[star].cap)
            func across(_ ids: Range<Int>) -> Double { ids.reduce(0) { $0 + types[$1].advance } + 0.32 * Double(max(0, ids.count - 1)) }
            var best: (sets: [Range<Int>], size: Double) = ([0..<n], 0)
            for count in 1...min(4, n) {
                let sets = PosterRows.share(types.map { $0.advance + 0.32 }, count), own = min(W * 0.86 / (sets.map(across).max() ?? 1), H * 0.62 / (0.72 * (1 + Double(count - 1) * 1.7)))
                if own > best.size * 1.04 { best = (sets, own) }
            }
            let size = best.size, tall = 0.72 * size * (1 + Double(best.sets.count - 1) * 1.7)
            for (k, ids) in best.sets.enumerated() {
                var x = edge - across(ids) * size * side
                for i in right ? Array(ids.reversed()) : Array(ids) {
                    spots[i] = Spot(word: words[i], type: types[i], at: PosterPoint(x, Y + (H - tall) / 2 + 0.72 * size * (1 + Double(k) * 1.7)), size: size, large: i == star)
                    x += (types[i].advance + 0.32) * size
                }
            }
        case .arc:
            // (The straight of each word on the curve: a long line lies on a wide one.)
            // Part of a great wheel, larger than the screen (`TypesetMotion`): the first word is at its top, or in the hollow of a smile.
            // (On a smile their heads lean together: more room between them.)
            let smile = abs(line.seed / 5) % 2 == 1, gap = smile ? 0.40 : 0.28, long = wide(0..<n, large) + (gap - large.gap) * Double(n - 1)
            let size = running(0.36, long), radius = max(room.wide.width * 0.60, long * size / 4.4), bent = long * size / radius
            let foot = PosterPoint(room.middle.x, room.middle.y + large.cap * size / 2 + (smile ? H * 0.10 : -H * 0.02))
            let hub = foot + PosterPoint(0, smile ? -radius : radius)
            var curve = Curve(step: long * size / 240)
            for k in 0...240 {
                let turn = Double(k) / 240 * bent
                curve.points.append(hub + PosterPoint(sin(turn), smile ? cos(turn) : -cos(turn)) * radius); curve.angles.append(smile ? -turn : turn)
            }
            lay(on: curve, size, gap)
            play.hub = hub; play.radius = radius; play.smile = smile
        case .wave:
            // Straight here; the rope it is on moves (`TypesetMotion`).
            let gap = 0.30, long = wide(0..<n, large) + (gap - large.gap) * Double(n - 1), size = running(0.34, long), foot = room.middle.y + large.cap * size / 2
            lay(on: Curve(step: long * size, points: [PosterPoint(room.middle.x, foot), PosterPoint(room.middle.x + long * size, foot)], angles: [0, 0]), size, gap)
        case .cross:
            let one = large[star], size = min(H * 0.98 / max(0.1, one.box.width), W * 0.20 / one.box.height), beam = one.box.height * size, air = H * 0.05
            let left = right ? star + 1..<n : 0..<star, after = right ? 0..<star : star + 1..<n, own = min(H * 0.135, (W - beam - 2 * air) / (wide(left, small) + wide(after, small)))
            let all = wide(left, small) * own + wide(after, small) * own + beam + 2 * air, from = X + (W - all) / 2, base = Y + H / 2 + small.cap * own / 2
            row(left, small, own, from, base, 0, large: false)
            let x = from + wide(left, small) * own + air
            spots[star] = Spot(word: words[star], type: one, at: PosterPoint(x + max(0, one.box.maxY) * size, Y + (H - one.box.width * size) / 2 - one.box.minX * size), size: size, large: true, angle: .pi / 2)
            row(after, small, own, x + beam + air, base, 0, large: false)
        case .corner:
            var cut = 1, even = Double.infinity
            for k in 1..<n { let off = abs(wide(0..<k, large) - wide(k..<n, large) * W / H * 0.85); if off < even { even = off; cut = k } }
            // (The row as wide as the page, and what goes down its edge as tall as what is left: each its own size.)
            let deep = large.cap + large.foot, tall = wide(cut..<n, large)
            let size = min(W / wide(0..<cut, large), H * 0.30 / large.cap), side = min((H - deep * 1.25 * size) / tall, size * 1.15, W * 0.24 / large.cap)
            row(0..<cut, large, size, right ? X + W : X, Y + large.cap * size, right ? 1 : 0, large: true)
            // (Down the edge the row runs to, the row's end over it.)
            let edge = right ? X + W - wide(0..<cut, large) * size : X + wide(0..<cut, large) * size
            var y = Y + deep * 1.25 * size
            for i in cut..<n {
                spots[i] = Spot(word: words[i], type: large[i], at: PosterPoint(right ? edge + large.foot * side : edge - large.cap * side, y - large[i].box.minX * side), size: side, large: true, angle: .pi / 2)
                y += (large[i].advance + large.gap) * side
            }
        case .bookends:
            let ends = [0, n - 1], deep = ends.map { large[$0].box.height }.max() ?? 0.7, size = min(H * 0.98 / (ends.map { large[$0].box.width }.max() ?? 1), W * 0.20 / deep), mid = 1..<n - 1, room_ = W - 2 * deep * size - W * 0.10
            for (k, i) in ends.enumerated() {
                let one = large[i], atLeft = (k == 0) != right
                spots[i] = Spot(word: words[i], type: one, at: PosterPoint(atLeft ? X + max(0, one.box.maxY) * size : X + W + one.box.minY * size, Y + (H - one.box.width * size) / 2 - one.box.minX * size), size: size, large: true, angle: .pi / 2)
            }
            let lead = large.cap * 1.17 + (style.capitals ? 0 : large.foot * 0.8)
            var best: (sets: [Range<Int>], size: Double) = ([mid], 0)
            for count in 1...min(4, mid.count) {
                let sets = PosterRows.share(mid.map { large[$0].advance + 0.24 }, count).map { 1 + $0.lowerBound..<1 + $0.upperBound }
                let own = min(room_ / (sets.map { wide($0, large) }.max() ?? 1), H * 0.74 / (large.cap + Double(count - 1) * lead))
                if own > best.size * 1.04 { best = (sets, own) }
            }
            let own = min(best.size, size * 0.86)
            rows(best.sets, large, own, X + W / 2, Y + (H - high(best.sets.count, large, own, lead: lead)) / 2, 0.5, large: true, lead: lead)
        case .pyramid:
            // Fewer words to a row, the last by itself.
            let sets: [Range<Int>] = n <= 3 ? [0..<n - 1, n - 1..<n] : { let rest = n - 1, first = (rest * 3 + 4) / 5; return [0..<first, first..<rest, rest..<n].filter { !$0.isEmpty } }()
            let deep = large.cap + large.foot * (style.capitals ? 0.3 : 0.8), shares = sets.count == 2 ? [0.30, 0.50] : [0.18, 0.25, 0.40], widths = sets.count == 2 ? [0.96, 0.92] : [0.96, 0.84, 0.80]
            let sizes = sets.indices.map { min(W * widths[$0] / wide(sets[$0], large), H * shares[$0] / deep) }, air = H * 0.045
            var y = Y + (H - sizes.reduce(0) { $0 + $1 * deep } - air * Double(sets.count - 1)) / 2
            for (k, ids) in sets.enumerated() { row(ids, large, sizes[k], X + W / 2, y + large.cap * sizes[k], 0.5, large: true); y += deep * sizes[k] + air }
        case .column:
            block(0..<n, W * (line.loud ? 0.98 : 0.70), H * (n == 1 ? 0.62 : 0.98), X, W, right ? 1 : [0, 1, 0.5][abs(line.seed / 3) % 3])
        case .billboard:
            let one = large[star], back = min(W * 1.02 / max(0.1, one.box.width), H * 0.92 / one.box.height), note = min(H * 0.175, W * 0.095)
            ghosts.append(Ghost(path: outline(one, at: PosterPoint(X + W / 2 - one.box.midX * back, Y + H / 2 - one.box.midY * back), size: back), word: star, strength: 0.17, size: back))
            let set = fitted(0..<n, large, note, W * 0.56), lead = large.cap * 1.24 + large.foot * 0.8
            rows(set.rows, large, set.size, X + W / 2, Y + (H - high(set.rows.count, large, set.size, lead: lead)) / 2, 0.5, large: true, lead: lead)
        case .marquee:
            // The line on a slant, larger than the screen, running through it; itself over and over above and below.
            let gap = 0.34, long = wide(0..<n, large) + (gap - large.gap) * Double(n - 1) + 0.6, slant = -0.115 * (abs(line.seed / 7) % 2 == 0 ? 1.0 : -1), screen = room.screen
            let size = running(0.36, long), way = PosterPoint(cos(slant), sin(slant)), down = PosterPoint(-way.y, way.x)
            let base = room.middle + down * (large.cap * size / 2), pitch = (large.cap * 1.20 + large.foot * 0.7) * size, order = right ? Array((0..<n).reversed()) : Array(0..<n)
            var x = 0.0, middles = [Double](repeating: 0, count: n)
            for i in order { spots[i] = Spot(word: words[i], type: large[i], at: base + way * x, size: size, large: true, angle: slant); middles[i] = x + large[i].advance * size / 2; x += (large[i].advance + gap) * size }
            play.track = middles; play.way = way; play.repeats = long * size
            // One row, laid down many times. (Its curves in far fewer pieces: nobody sees them so faint, and every row of it is filled in every frame.)
            let plain = words.map { PosterType.set(style.capitals ? $0.text.uppercased() : $0.text.lowercased(), heavy, tracking: square ? 0.01 : -0.012, curve: 4) }
            let many = max(1, min(4, Int(ceil((screen.height / 2 + abs(way.y) * screen.width / 2) / pitch)))), reach = hypot(screen.width, screen.height * 0.3) / 2 * 1.08
            var path = Path()
            for c in -Int(ceil(reach / (long * size)) + 1)...Int(ceil(reach / (long * size))) {
                var at = Double(c) * long * size
                for i in order {
                    let own = plain[i].advance * size
                    if at + own > -reach - long * size, at < reach { path.addPath(outline(plain[i], at: base + way * at, size: size, angle: slant)) }
                    at += (plain[i].advance + gap) * size
                }
            }
            for k in 1...many { for side in [-1.0, 1] {
                ghosts.append(Ghost(path: path, word: (k * 2 + (side > 0 ? 1 : 0)) % n, strength: 0.36 / Double(k + 1), size: size, off: PosterPoint(Double(k) * 0.31 * long * size, Double(k) * side * pitch), pulls: (k % 2 == 0 ? 1 : -1) * (0.75 + 0.2 * Double(k))))
            } }
        case .route:
            // Up and down by turns, what stands over the line where it runs high and what hangs under it where it runs low.
            let order = right ? Array((0..<n).reversed()) : Array(0..<n), side = W * 0.115, gap = (W - 2 * side) / Double(n - 1), rise = H * 0.055, off = H * 0.075
            // (Every other one is on the same side: a word may reach nearly over the next stop.)
            var size = H * 0.22 / large.cap
            for (k, i) in order.enumerated() { let toEdge: Double = Double(min(k, n - 1 - k)) * gap + side + W * 0.02; size = min(size, 2 * min(gap * 0.90, toEdge) / large[i].advance) }
            var stops = [PosterPoint](repeating: PosterPoint(0, 0), count: n), rail: [PosterPoint] = []
            for (k, i) in order.enumerated() {
                let over = k % 2 == 0, stop = PosterPoint(X + side + Double(k) * gap, room.middle.y + (over ? -rise : rise)), flat = min(gap * 0.30, max(gap * 0.05, gap / 2 - rise))
                stops[i] = stop; rail += [stop - PosterPoint(flat, 0), stop + PosterPoint(flat, 0)]
                spots[i] = Spot(word: words[i], type: large[i], at: PosterPoint(stop.x - large[i].advance * size / 2, over ? stop.y - off : stop.y + off + large.cap * size), size: size, large: true)
            }
            play.scene.stops = stops; play.scene.rail = right ? rail.reversed() : rail
        case .finder, .list:
            // Rows of one size: in the middle, or flush with room for a box before each.
            let listed = form == .list, face = listed ? large : Kind(types: large.types, gap: 0.62)
            let lead: Double = face.cap * (listed ? 1.72 : 1.60) + face.foot * 0.8
            let indent: Double = listed ? face.cap + 0.40 : 0
            var best: (sets: [Range<Int>], size: Double) = ([0..<n], 0)
            for count in (listed ? min(n, 3) : 1)...min(listed ? 5 : 4, n) {
                let sets = PosterRows.share(words.indices.map { face[$0].advance + face.gap }, count)
                let across: Double = sets.map { wide($0, face) }.max() ?? 1, down: Double = face.cap + Double(count - 1) * lead
                let byWidth: Double = W * (listed ? 0.86 : 0.80) / (indent + across), byHeight: Double = H * (listed ? 0.92 : 0.66) / down
                let own = min(byWidth, byHeight, H * 0.26 / face.cap)
                if own > best.size * 1.04 { best = (sets, own) }
            }
            let size = best.size, across = (best.sets.map { wide($0, face) }.max() ?? 1) * size, top = Y + (H - high(best.sets.count, face, size, lead: lead)) / 2
            let from = X + (W - across - indent * size) / 2, x = listed ? (right ? from + across : from + indent * size) : X + W / 2
            rows(best.sets, face, size, x, top, listed ? (right ? 1 : 0) : 0.5, large: true, lead: lead)
            if listed {
                let side = face.cap * size * 1.02
                let left: Double = right ? from + across + 0.40 * size : from, step: Double = max(lead, face.cap + face.foot * 0.9 + 0.06)
                play.scene.marks = []
                for (k, ids) in best.sets.enumerated() {
                    let high: Double = top + Double(k) * size * step - side * 0.01
                    play.scene.marks.append((box: CGRect(x: left, y: high, width: side, height: side), words: ids))
                }
            }
        case .field:
            let size = min(H * 0.18 / small.cap, W * 0.80 / (wide(0..<n, small) + 2.6))
            row(0..<n, small, size, room.middle.x, room.middle.y + small.cap * size / 2, 0.5, large: false)
            play.scene.tall = small.cap * size * 2.7
        case .countdown:
            for i in 0..<n {
                let one = large[i], size = min(min(W, H * 1.55) * 0.92 / max(0.1, one.box.width), H * 0.34 / max(0.1, large.cap))
                spots[i] = Spot(word: words[i], type: one, at: PosterPoint(room.middle.x - one.box.midX * size, room.middle.y + large.cap * size / 2), size: size, large: true)
            }
            play.scene.tall = H * 0.94
        case .sticker:
            let one = large[star], back = min(W * 0.99 / max(0.1, one.box.width), H * 0.66 / one.box.height), deep = one.box.height * back, before = 0..<star, after = star + 1..<n
            spots[star] = Spot(word: words[star], type: one, at: PosterPoint(room.middle.x - one.box.midX * back, room.middle.y - one.box.midY * back), size: back, large: true)
            var own: Double = H * 0.150 / large.cap
            for ids in [before, after] where !ids.isEmpty { let across: Double = wide(ids, large) + 0.5 * Double(ids.count); own = min(own, W * 0.80 / across) }
            for (ids, over) in [(before, true), (after, false)] where !ids.isEmpty {
                let off: Double = over ? -deep / 2 + large.cap * own * 0.12 : deep / 2 + large.cap * own * 0.88, base: Double = room.middle.y + off
                let all = wide(ids, large) * own + 0.42 * own * Double(ids.count - 1), first = over != right
                var x = first ? X + W * 0.05 : X + W * 0.95 - all
                for i in right ? Array(ids.reversed()) : Array(ids) {
                    let tilt = [-0.050, 0.034, -0.022, 0.056][abs(line.seed &+ i) % 4]
                    spots[i] = Spot(word: words[i], type: large[i], at: PosterPoint(x, base - sin(tilt) * large[i].advance * own / 2), size: own, large: true, angle: tilt)
                    x += (large[i].advance + large.gap + 0.42) * own
                }
            }
        }
        var plan = Plan(line: line, room: room, form: form, spots: spots.compactMap { $0 }.map { spot in
            var spot = spot
            spot.pictured = spot.type.letters.contains { $0.picture != nil }
            if spot.curve == nil { spot.path = outline(spot.type, at: spot.at, size: spot.size, angle: spot.angle) } else {
                for letter in spot.type.letters { for contour in letter.outline {
                    spot.path.addLines(contour.map { let p = spot.place($0 + PosterPoint(letter.x, 0)); return CGPoint(x: p.x, y: p.y) }); spot.path.closeSubpath()
                } }
            }
            return spot
        }, star: star, ghosts: ghosts, play: play)
        plan.play = Self.play(plan)
        return plan
    }

    private static func outline(_ type: PosterType, at: PosterPoint, size: Double, angle: Double = 0) -> Path {
        var path = Path()
        let c = cos(angle) * size, s = sin(angle) * size
        for letter in type.letters { for contour in letter.outline {
            path.addLines(contour.map { let x = $0.x + letter.x; return CGPoint(x: at.x + x * c - $0.y * s, y: at.y + x * s + $0.y * c) }); path.closeSubpath()
        } }
        return path
    }

    // MARK: The sheet

    /// The way from the line before to this one's page.
    nonisolated static func way(_ line: PosterLine, _ room: PosterRoom) -> PosterPoint {
        let screen = room.screen, wide = screen.width * 1.04, tall = screen.height * 1.04
        switch abs(line.seed) % 4 {
        case 0: return PosterPoint(wide, 0)
        case 1: return PosterPoint(0, tall)
        case 2: return PosterPoint(-wide, 0)
        default: return PosterPoint(0, tall)
        }
    }

    /// The words of `here` that `before` has too: each flies to its new place.
    static func shared(_ here: Plan, _ before: Plan?) -> [Int: Int] {
        guard let before, here.line.timed else { return [:] }
        var found: [Int: Int] = [:], taken: Set<Int> = []
        for (i, spot) in here.spots.enumerated() where matters(spot.word) && spot.word.text.count >= 3 {
            guard let j = before.spots.indices.first(where: { !taken.contains($0) && key(before.spots[$0].word.text) == key(spot.word.text) }) else { continue }
            found[i] = j; taken.insert(j)
        }
        return found
    }

    /// How far the camera has gone from one page to the next.
    private static func gone(_ stage: PosterStage, _ from: Double?) -> Double { from.map { stage.spring(from: $0, 1.75) } ?? 0 }

    // MARK: Drawing

    /// Where rows lie close, a word's action keeps to its place; where there is room all round it may leave that.
    static func plays(_ action: WordAction, _ form: Form) -> Bool { ![.column, .pyramid, .tower, .bookends, .billboard, .finder, .list, .field, .route].contains(form) || LyricComposition.closeActs.contains(action) }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let t = stage.time, line = here.line, room = here.room, still = stage.reduceMotion, fades = stage.fades
        guard fades > 0.004, !here.spots.isEmpty else { return }
        let come = stage.comes == nil ? 1 : gone(stage, stage.comes), go = stage.goes == nil ? 0 : gone(stage, stage.goes)
        // From page to page over the sheet, rolling a little on the way.
        var shift = way(line, room) * (1 - come), roll = 0.0
        func rolls(_ seed: Int, _ p: Double) -> Double { still ? 0 : (abs(seed) % 2 == 0 ? 0.07 : -0.07) * sin(.pi * min(1, max(0, p))) }
        if stage.comes != nil { roll += rolls(line.seed, come) }
        if go > 0, let after { shift -= way(after.line, room) * go; roll += rolls(after.line.seed, go) }
        var now = Self.now(here, t, still: still, come: come, go: go, shift: shift, roll: roll)
        if stage.seenWhole { now.view = .identity }

        if !stage.seenWhole || here.form != .marquee { for ghost in here.ghosts { behind(ghost, here, now, fades, &pen) } }

        if stage.fromRest { prints(here, now, fades, &pen) }
        scenery(here, now, fades, over: false, waits: stage.fromRest, &pen)
        let flown = still ? [:] : shared(here, stage.comes == nil ? nil : before), leaves = go > 0 && after != nil && !still ? Set(shared(after!, here).values) : []
        // What the page before looks like by now, for what flies out of it.
        let last = flown.isEmpty ? nil : before.map { Self.now($0, t, still: false) }
        // (What is stuck on the one word lies on it.)
        let order = here.form == .sticker ? [here.star] + here.spots.indices.filter { $0 != here.star } : Array(here.spots.indices)
        for i in order where !leaves.contains(i) {
            if let j = flown[i], let before, let last, let comes = stage.comes {
                guard t >= comes else { continue }
                fly(placed(j, before, last), placed(i, here, now, arrives: false), StageCurve.settle(t - comes - 0.02, 2 * .pi * 1.7, damping: 0.80), fades, &pen); continue
            }
            // (On a wall a line that runs through its page is not cut off at the edges: its words are gone before them.)
            let far = stage.seenWhole && runs(here.form) ? abs(here.play.track[i] - now.run) / room.wide.width : 0
            lay(i, here, now, fades * (1 - Easing.smoothstep((far - 0.34) / 0.14)), &pen)
        }
        scenery(here, now, fades, over: true, waits: stage.fromRest, &pen)
    }

    /// The line as it waits on its page for the voice, out of a break: faint, every word where it will come to stand, and gone
    /// from there as it comes. (A line that runs through its page waits as it is.)
    static func prints(_ here: Plan, _ now: Now, _ strength: Double, _ pen: inout PosterPen) {
        // (An empty field waits as it is, and what has the page one word at a time waits with its first.)
        guard !runs(here.form), here.form != .field, here.line.timed, let first = here.play.onsets.first else { return }
        // Where words do not go straight to their places they would lie across what waits there.
        let clears = [.tower, .bookends, .cross].contains(here.form) ? 1 - Easing.smoothstep((now.time - first + 0.40) / 0.34) : 1
        for (i, spot) in here.spots.enumerated() where i == 0 || !alone(here.form) {
            let left = clears * (now.still ? (now.time < here.play.onsets[i] ? 1 : 0) : 1 - Easing.smoothstep((now.time - here.play.onsets[i] + 0.12) / 0.14))
            guard left * strength > 0.004, spot.box.applying(now.view).intersects(here.room.screen) else { continue }
            var own = pen
            own.context.concatenate(now.view)
            own.fill(spot.path, .color(pen.coat(spot.word, steps: 0).sample.rest), 0.30 * left * strength)
        }
    }

    static func behind(_ ghost: Ghost, _ here: Plan, _ now: Now, _ fades: Double, _ pen: inout PosterPen) {
        let (move, there) = ghosted(ghost, here, now)
        guard there * fades > 0.004 else { return }
        var own = pen
        own.context.concatenate(move)
        own.fill(ghost.path, .color(pen.coat(here.line.words[ghost.word], waiting: 1, steps: 0).sample.sung), fades * there)
    }

    /// One word as it is now. `steps`: as in `PosterPen.coat`.
    static func lay(_ i: Int, _ here: Plan, _ now: Now, _ fades: Double, steps: Double = 1, _ pen: inout PosterPen) {
        let spot = here.spots[i], word = placed(i, here, now)
        guard word.there > 0.004, word.box.intersects(here.room.screen.insetBy(dx: -8, dy: -8)) else { return }
        var own = pen
        own.turnsPictures = true
        if let act = own.acts[spot.word.id], !plays(act.action, here.form) { own.acts[spot.word.id] = nil }
        if let through = word.through { own.context.clip(to: Path(through).applying(now.view)) }
        if here.form == .sticker, i != here.star { return sticks(word, fades, &own) }
        guard !spot.pictured, !pen.tiles, own.acts[spot.word.id] == nil else { return own.word(spot.type, spot.word, opacity: fades * word.there) { word($0) } }
        let coat = pen.coat(spot.word, steps: steps), shade = pen.shading(coat, spot.type) { word.spot.place($0) }, path = here.form == .wave ? pen.path(spot.type) { word.spot.place($0) } : spot.path
        own.context.concatenate(word.move)
        own.fill(path, shade, fades * word.there * coat.waiting)
    }

    /// A word on its way from its place on one page to its place on the next. Where the two are not in the
    /// same typeface it turns from the one into the other as it goes.
    private static func fly(_ was: Placed, _ now: Placed, _ k: Double, _ fades: Double, _ pen: inout PosterPen) {
        /// Its middle, the way it runs, and an em of it.
        func stands(_ word: Placed) -> (mid: PosterPoint, angle: Double, em: Double) {
            let box = word.spot.type.box, mid = PosterPoint(box.midX, box.midY), a = word(mid - PosterPoint(0.05, 0)), b = word(mid + PosterPoint(0.05, 0))
            return (word(mid), atan2(b.y - a.y, b.x - a.x), max(0.1, simd_length(b - a) / 0.1))
        }
        let a = stands(was), b = stands(now), turned = min(1, max(0, k)), at = a.mid + (b.mid - a.mid) * k
        let from = was.spot.type.cap * a.em, to = now.spot.type.cap * b.em, high = exp(log(from) + (log(to) - log(from)) * turned)
        // (The short way round.)
        let angle = a.angle + atan2(sin(b.angle - a.angle), cos(b.angle - a.angle)) * k, c = cos(angle), s = sin(angle)
        func put(_ word: Placed, _ much: Double, lands: Bool) {
            guard much > 0.01 else { return }
            let size = high / word.spot.type.cap, box = word.spot.type.box, mid = PosterPoint(box.midX, box.midY)
            // (On to a curve it goes stiff, and bends as it comes to lie on it.)
            let bends = lands ? Easing.smoothstep((turned - 0.55) / 0.45) : 0
            pen.word(word.spot.type, now.spot.word, opacity: fades * much, waiting: 0.55) {
                let p = ($0 - mid) * size, stiff = at + PosterPoint(p.x * c - p.y * s, p.x * s + p.y * c)
                return bends > 0 ? stiff + (now($0) - stiff) * bends : stiff
            }
        }
        if was.spot.large == now.spot.large { put(now, 1, lands: true) } else {
            put(was, 1 - Easing.smoothstep((turned - 0.25) / 0.35), lands: false); put(now, Easing.smoothstep((turned - 0.25) / 0.35), lands: true)
        }
    }
}
