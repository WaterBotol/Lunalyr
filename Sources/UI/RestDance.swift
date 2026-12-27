import simd
import SwiftUI

/// How a break's three dots move while they wait (`LyricRests`): each layout's own way, taken from what its words do.
///
/// The owner, 28 Dec 2026: "and change the three dots animation based on the layout?". It is always the same three dots: none is
/// ever repeated round them ("maybe slant doesnt need a billion dots lol"). Every one goes from rest to rest, a whole number of
/// times in a break, so that the layout brings the dots on and takes them away standing still.
enum RestDance: String, CaseIterable, Sendable {
    /// Each fills out in turn; grows tall between pressed ones; is lifted and let fall; comes past the eye; hops.
    case swell, squeeze, drop, past, hop
    /// The row goes round a corner; from across to down; turns end for end; is wound round.
    case fold, across, turn, wind
    /// Each blinks; flattens to a line; sways as under a lamp; is cut and slid; runs; tips out; is set in dots of a print.
    case blink, line, sway, cut, drip, tip, print
    /// The row moves up by one; is typed; turns over like paper; floats apart; goes round a drum.
    case belt, type, flip, float, drum

    /// Nil for those that set the dots as words of their own (`LyricRests.words`).
    static func of(_ layout: LyricComposition, seed: Int = 0) -> RestDance? {
        switch layout {
        case .swell: .swell
        case .squeeze: .squeeze
        case .heavy: .drop
        case .dive: .past
        case .rise: .hop
        case .corner: .fold
        case .crossword: .across
        case .bothWays: .turn
        case .strobe: .blink
        case .finePrint: .line
        case .shadow: .sway
        case .shear: .cut
        case .pour: .drip
        case .spill: .tip
        case .register: .print
        case .slant: .belt
        case .typeset: .type
        // (Another in each break, as its pages are another for each line.)
        case .dynamic: [.type, .turn, .squeeze, .float, .belt, .flip, .drum, .swell, .wind][abs(seed) % 9]
        default: nil
        }
    }

    /// One of the dots: how far it is from its place, along the row and down from it, in its own widths, and what becomes of it.
    struct Dot: Equatable {
        var x = 0.0, y = 0.0, wide = 1.0, tall = 1.0, there = 1.0
        /// Its upper half that far along, its lower half as far back; and how much longer it hangs.
        var cut = 0.0, drip = 0.0
        static let still = Dot()
    }

    /// About how long one round takes. (Slow: it is to wait with, not to be looked at.)
    static let round = 2.2
    /// They stand while the layout brings them on, and again before it takes them off.
    static let after = 0.7, before = 0.6

    /// The rounds of a break from `start` to `end`: none where it is too short for one.
    static func rounds(_ start: Double, _ end: Double) -> (from: Double, each: Double, count: Int) {
        let from = start + after, long = end - before - from
        guard long >= 1.5 else { return (from, round, 0) }
        let count = max(1, Int((long / round).rounded()))
        return (from, long / Double(count), count)
    }

    /// The three as they are at `time`; nil while they stand. `pitch`: from one to the next, in widths.
    func dots(at time: Double, from start: Double, to end: Double, pitch: Double) -> [Dot]? {
        let (from, each, count) = Self.rounds(start, end), at = (time - from) / each
        guard count > 0, at > 0, at < Double(count) else { return nil }
        let u = at - at.rounded(.down), odd = Int(at) % 2 == 1
        return (0..<3).map { dot($0, u, odd, pitch) }
    }

    /// For a row moved as one, by the layout itself: up and down again (`hop`), or along and back past its place (`fold`).
    func whole(at time: Double, from start: Double, to end: Double) -> Double {
        let (from, each, count) = Self.rounds(start, end), at = (time - from) / each
        guard count > 0, at > 0, at < Double(count) else { return 0 }
        let u = at - at.rounded(.down)
        return self == .hop ? pow(sin(.pi * u), 2) : sin(2 * .pi * u) * pow(sin(.pi * u), 0.5)
    }

    private static func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * t * (t * (t * 6 - 15) + 10) }
    /// 0 to 1 and back, dot after dot, over `takes` of a round.
    private static func hump(_ i: Int, _ u: Double, takes: Double = 0.42, step: Double = 0.16, from: Double = 0.04) -> Double {
        let x = (u - from - Double(i) * step) / takes
        return x > 0 && x < 1 ? pow(sin(.pi * x), 2) : 0
    }

    /// `u`: how far the round is, 0 to 1; at both ends the dot is as it was set. `odd`: every other round.
    private func dot(_ i: Int, _ u: Double, _ odd: Bool, _ pitch: Double) -> Dot {
        var d = Dot()
        let c = Double(i - 1), h = Self.hump(i, u)
        /// Turned about a point of the row, `about` dots from its middle.
        func turned(_ angle: Double, about: Double = 0) {
            let r = (c - about) * pitch
            d.x += r * (cos(angle) - 1); d.y += r * sin(angle)
        }
        /// There, away, and back.
        func away(_ out: Double, _ back: Double, takes: Double) -> Double { Self.ease((u - out) / takes) - Self.ease((u - back) / takes) }
        switch self {
        case .swell: d.wide = 1 + 0.55 * h; d.tall = d.wide
        case .squeeze:
            let others = (0..<3).filter { $0 != i }.map { Self.hump($0, u) }.max() ?? 0
            d.tall = 1 + 1.1 * h - 0.35 * others * (1 - h); d.wide = 1 - 0.25 * h + 0.15 * others * (1 - h)
        case .drop:
            // Up slowly, down at once, and flat for a moment where it lands.
            let x = (u - 0.04 - Double(i) * 0.17) / 0.46
            guard x > 0, x < 1 else { break }
            if x < 0.62 { d.y = -1.25 * Self.ease(x / 0.62) } else if x < 0.76 { d.y = -1.25 * (1 - pow((x - 0.62) / 0.14, 2)) } else {
                let flat = sin(.pi * (x - 0.76) / 0.24); d.wide = 1 + 0.30 * flat; d.tall = 1 - 0.32 * flat; d.y = 0.16 * flat
            }
        case .past:
            // It comes up to the eye and is past it, and the next one is there behind it.
            let x = (u - 0.04 - Double(i) * 0.18) / 0.5
            guard x > 0, x < 1 else { break }
            if x < 0.5 { let k = x / 0.5; d.wide = 1 + 1.5 * k * k; d.there = 1 - Self.ease((k - 0.35) / 0.65) } else { let k = Self.ease((x - 0.5) / 0.5); d.wide = 0.2 + 0.8 * k; d.there = k }
            d.tall = d.wide
        // (Rise and Corner have it from `whole`: there a dot is made of several faces.)
        case .hop, .fold: break
        case .across: turned(.pi / 2 * away(0.08, 0.58, takes: 0.32))
        case .turn: turned(.pi * Self.ease((u - 0.18) / 0.64) * (odd ? -1 : 1))
        case .wind:
            // Against the way it will go, then round, and a little too far.
            let k = Self.ease((u - 0.2) / 0.55)
            turned(-0.35 * pow(sin(.pi * min(1, u / 0.36)), 2) + 2 * .pi * k + 0.22 * pow(sin(.pi * min(1, max(0, (u - 0.66) / 0.34))), 2))
        case .blink: d.there = 1 - 0.85 * (Self.ease((u - 0.08 - 0.2 * Double(i)) / 0.06) - Self.ease((u - 0.24 - 0.2 * Double(i)) / 0.10))
        case .line: d.tall = 1 - 0.80 * h; d.wide = 1 + 0.45 * h
        case .sway:
            let a = sin(2 * .pi * (u - 0.05 * Double(i))) * pow(sin(.pi * u), 0.8)
            d.x = 0.60 * a; d.y = 0.10 * abs(a)
        case .cut: d.cut = 0.42 * h * (i == 1 ? -1 : 1)
        case .drip: let x = Self.hump(i, u, takes: 0.55); d.drip = 1.0 * x; d.wide = 1 - 0.10 * x
        case .tip:
            // Off the edge, and the next is set down in its place.
            let x = (u - 0.05 - Double(2 - i) * 0.15) / 0.55
            guard x > 0, x < 1 else { break }
            if x < 0.5 { let k = x / 0.5; d.x = 0.5 * k; d.y = 2.3 * k * k; d.there = 1 - Self.ease((k - 0.45) / 0.55) } else { let k = Self.ease((x - 0.5) / 0.5); d.y = -1.1 * (1 - k); d.there = k }
        case .print: d.wide = 1 - 0.42 * sin(2 * .pi * (u - Double(i) / 3) + .pi / 2) * sin(.pi * u); d.tall = d.wide
        case .belt:
            let k = Self.ease((u - 0.2) / 0.6)
            // (The last goes off the end, and comes on again as the first.)
            if i < 2 { d.x = pitch * k } else if k < 0.5 { d.x = pitch * k; d.there = 1 - Self.ease(k / 0.42) } else { d.x = pitch * (k - 3); d.there = Self.ease((k - 0.58) / 0.42) }
        case .type:
            // Taken back together, then set again one at a time.
            let set = Self.ease((u - 0.34 - 0.17 * Double(i)) / 0.05)
            d.there = max(1 - Self.ease((u - 0.10) / 0.12), set); d.y = u > 0.3 ? -0.22 * (1 - Self.ease((u - 0.34 - 0.17 * Double(i)) / 0.10)) : 0
        case .flip: let x = (u - 0.08 - 0.17 * Double(i)) / 0.42; d.wide = x > 0 && x < 1 ? max(0.06, abs(cos(.pi * Self.ease(x)))) : 1
        case .float:
            let a = pow(sin(.pi * u), 2)
            d.x = [-0.55, 0.12, 0.60][i] * a; d.y = [-0.50, 0.62, -0.28][i] * a; d.wide = 1 + [0.15, -0.18, 0.28][i] * a; d.tall = d.wide
        case .drum:
            // Round behind and to the front again. (At rest they are in a row: they come off it on to the drum, and back.)
            let on = Self.ease(u / 0.22) - Self.ease((u - 0.78) / 0.22), a = 2 * .pi * (u + [0.42, 0.25, 0.08][i])
            d.x = pitch * (1.15 * cos(a) - c) * on; d.y = 0.32 * sin(a) * on
            d.wide = 1 + 0.30 * sin(a) * on; d.tall = d.wide; d.there = 1 - 0.45 * on * (0.5 - 0.5 * sin(a))
        }
        return d
    }

    // MARK: On an outline

    /// The outline of a row of three dots as it is now: each of them, and how strongly it is there. Nil: it is no such row.
    static func row(_ path: Path, _ dance: RestDance, at time: Double, from start: Double, to end: Double) -> [(path: Path, there: Double)]? {
        var rings: [[PosterPoint]] = []
        path.forEach { element in
            switch element {
            case .move(let p): rings.append([PosterPoint(p.x, p.y)])
            case .line(let p), .quadCurve(let p, _), .curve(let p, _, _): if !rings.isEmpty { rings[rings.count - 1].append(PosterPoint(p.x, p.y)) }
            case .closeSubpath: break
            }
        }
        guard rings.count == 3, rings.allSatisfy({ $0.count > 4 }) else { return nil }
        func middle(_ ring: [PosterPoint]) -> PosterPoint { let low = ring.reduce(ring[0]) { simd_min($0, $1) }, high = ring.reduce(ring[0]) { simd_max($0, $1) }; return (low + high) / 2 }
        let middles = rings.map(middle), run = middles[2] - middles[0], long = simd_length(run)
        guard long > 0.01 else { return nil }
        let along = run / long, down = PosterPoint(-along.y, along.x)
        func reach(_ ring: [PosterPoint], _ mid: PosterPoint, _ way: PosterPoint) -> Double { max(0.001, ring.reduce(0) { max($0, abs(simd_dot($1 - mid, way))) }) }
        let half = reach(rings[1], middles[1], along), high = reach(rings[1], middles[1], down)
        guard let dots = dance.dots(at: time, from: start, to: end, pitch: long / 2 / (2 * half)) else { return nil }
        return rings.indices.map { i in
            let dot = dots[i], mid = middles[i]
            var out = Path()
            out.addLines(rings[i].map { p in
                var a = simd_dot(p - mid, along) * dot.wide, b = simd_dot(p - mid, down) * dot.tall
                if dot.cut != 0 { a += dot.cut * half * min(1, max(-1, -b / (0.10 * high))) }
                if dot.drip != 0, b > 0 { let low = b / high; b += dot.drip * 2 * high * low * low; a *= 1 - 0.45 * min(1, dot.drip) * low * low }
                let q = mid + along * (a + dot.x * 2 * half) + down * (b + dot.y * 2 * high)
                return CGPoint(x: q.x, y: q.y)
            })
            out.closeSubpath()
            return (out, dot.there)
        }
    }
}
