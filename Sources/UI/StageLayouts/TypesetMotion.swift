import simd
import SwiftUI

/// How Typeset's pages move. (The owner, 27 Dec 2026, of the first that only
/// stood there: "so bland and unanimated without flare".)
///
/// Two things move on every page. A camera is close on the words being sung,
/// goes along with them, turns where they turn, and by the last of them has the
/// whole page in view. And every page has one movement of its own, that of what
/// it looks like: a wheel, a rope, a falling beam, a stair.
///
/// All of it is a pure function of the time. A word is its ready outline, moved
/// as a whole, so none of this costs more to draw than a page that stands still.
extension TypesetLayout {
    struct Camera { var centre: PosterPoint, zoom = 1.0, turn = 0.0 }
    /// Where the camera goes, and when it sets off.
    struct Key { var time: Double, camera: Camera }

    /// What the movement needs to know of a page, worked out with it.
    struct Play {
        var onsets: [Double] = [], frames: [CGRect] = [], keys: [Key] = []
        /// Which row each word is in.
        var rows: [Int] = []
        /// How far along its line the middle of each word is, where the line runs through the page.
        var track: [Double] = []
        /// The wheel an arch is part of.
        var hub = PosterPoint(0, 0), radius = 1.0, smile = false
        /// The way a slanted line runs, and after how much it repeats itself.
        var way = PosterPoint(1, 0), repeats = 1.0
        /// The strokes of a little scene.
        var scene = Scene()
        func mid(_ i: Int) -> PosterPoint { PosterPoint(frames[i].midX, frames[i].midY) }
    }

    /// Lines longer than the page run through it, the word being sung in the middle.
    static func runs(_ form: Form) -> Bool { form == .arc || form == .wave || form == .marquee }

    /// How long before a word the move to it begins: `most`, but in quick singing not until the word before has been read.
    static func lead(_ onsets: [Double], _ i: Int, _ most: Double) -> Double { i > 0 ? min(most, max(0.04, (onsets[i] - onsets[i - 1]) * 0.42)) : most }

    // MARK: Worked out with the page

    static func play(_ here: Plan) -> Play {
        var play = here.play
        play.onsets = here.spots.enumerated().map { here.line.timed ? $1.word.start : here.line.start + 0.06 * Double($0) }
        play.frames = here.spots.map(\.box)
        var row = 0
        for (i, spot) in here.spots.enumerated() {
            if i > 0 { let last = here.spots[i - 1]; if spot.angle != last.angle || (spot.angle == 0 && abs(spot.at.y - last.at.y) > 0.5) { row += 1 } }
            play.rows.append(row)
        }
        play.keys = keys(here, play)
        return play
    }

    /// How close the camera may come.
    private static func closest(_ form: Form) -> Double {
        switch form {
        case .corner, .cross: return 2.3
        case .billboard: return 2.0
        case .stair: return 1.9
        case .split, .verse: return 1.8
        case .column: return 1.7
        case .pyramid: return 1.45
        default: return 1
        }
    }

    private static func keys(_ here: Plan, _ play: Play) -> [Key] {
        // (In quick singing it stays back: there is no time to look where it is going.)
        let n = here.spots.count, pace = n > 1 ? (play.onsets[n - 1] - play.onsets[0]) / Double(n - 1) : 1, most = 1 + (closest(here.form) - 1) * Easing.smoothstep((pace - 0.23) / 0.13), room = here.room, whole = Camera(centre: room.middle)
        guard here.line.timed, most > 1.02, n > 1 else { return [] }
        // Close on what comes before the one word; that brings the whole page.
        if here.form == .cross || here.form == .billboard {
            guard here.star > 0, play.onsets[here.star] - play.onsets[0] > 0.4 else { return [] }
            let words = here.form == .cross ? 0..<here.star : 0..<n, box = words.reduce(CGRect.null) { $0.union(play.frames[$1]) }
            let zoom = min(most, max(1, min(room.wide.width * 0.84 / max(1, box.width), room.wide.height * 0.74 / max(1, box.height))))
            return [Key(time: play.onsets[0] - 1, camera: Camera(centre: room.middle, zoom: zoom)), Key(time: play.onsets[here.star] - (here.form == .cross ? 0.26 : 0.05), camera: whole)]
        }
        // Row by row, but never on from one before there was time to look at it; along a corner's rows, a word or two at a time.
        var parts: [Range<Int>] = [], from = 0
        for i in 1..<n {
            let since = play.onsets[i] - play.onsets[from]
            if play.rows[i] != play.rows[i - 1] ? since > 0.45 : here.form == .corner && since > 0.62 { parts.append(from..<i); from = i }
        }
        parts.append(from..<n)
        guard parts.count > 1 else { return [] }
        var keys: [Key] = []
        for (k, part) in parts.enumerated() {
            let turn = here.spots[part.lowerBound].angle, last = k == parts.count - 1
            // (A pyramid is seen from its top down to where the voice is.)
            let seen = here.form == .pyramid ? 0..<part.upperBound : part, box = seen.reduce(CGRect.null) { $0.union(play.frames[$1]) }
            let wide = turn == 0 ? box.width : box.height, tall = turn == 0 ? box.height : box.width
            let zoom = min(most, max(1, min(room.wide.width * 0.90 / max(1, wide), room.wide.height * 0.70 / max(1, tall))))
            let time = play.onsets[part.lowerBound] - lead(play.onsets, part.lowerBound, 0.24)
            if last, turn == 0 { keys.append(Key(time: time, camera: whole)); break }
            keys.append(Key(time: time, camera: Camera(centre: PosterPoint(box.midX, box.midY), zoom: zoom, turn: turn)))
            // Down a side: read along it first, then stood back from.
            if last { keys.append(Key(time: max(time + 0.9, play.onsets[n - 1] + 0.12), camera: whole)) }
        }
        return keys
    }

    // MARK: At a moment

    /// The moment a page is drawn at: how far its line has run, where its camera is.
    struct Now {
        var time: Double, still: Bool
        var run = 0.0, rope: Curve? = nil, view = CGAffineTransform.identity
        /// How far the page has come on, and gone.
        var come = 1.0, go = 0.0
    }

    private static func step(_ age: Double, _ hz: Double, _ damping: Double, _ still: Bool) -> Double {
        still ? (age >= 0 ? 1 : 0) : damping < 0.999 ? StageCurve.settle(age, 2 * .pi * hz, damping: damping) : StageCurve.spring(age, 2 * .pi * hz)
    }
    /// A knock: up at once and gone in a third of a second.
    private static func knock(_ age: Double) -> Double { age <= 0 ? 0 : exp(-8 * age) * (1 - exp(-50 * age)) * 1.35 }
    /// What shakes and dies down.
    private static func shiver(_ age: Double, _ hz: Double, _ dies: Double) -> Double { age <= 0 ? 0 : exp(-dies * age) * sin(2 * .pi * hz * age) }

    static func now(_ here: Plan, _ time: Double, still: Bool, come: Double = 1, go: Double = 0, shift: PosterPoint = PosterPoint(0, 0), roll: Double = 0) -> Now {
        let play = here.play, room = here.room, H = room.wide.height
        var now = Now(time: time, still: still, come: come, go: go)
        if runs(here.form), let first = play.track.first {
            now.run = first
            for i in play.track.indices.dropFirst() { now.run += (play.track[i] - play.track[i - 1]) * step(time - play.onsets[i] + (still ? 0 : lead(play.onsets, i, 0.20)), 1.9, here.form == .arc ? 0.62 : 0.80, still) }
        }
        if here.form == .wave { now.rope = rope(here, now) }

        // The camera, from each place to the next, one move running on into another.
        var centre = room.middle, zoom = 0.0, turn = 0.0
        if let first = play.keys.first {
            if still { centre = room.middle } else {
                centre = first.camera.centre; zoom = log(first.camera.zoom); turn = first.camera.turn
                for (a, b) in zip(play.keys, play.keys.dropFirst()) {
                    let p = step(time - b.time, 1.25, 0.90, false)
                    centre += (b.camera.centre - a.camera.centre) * p; zoom += (log(b.camera.zoom) - log(a.camera.zoom)) * p; turn += (b.camera.turn - a.camera.turn) * p
                }
            }
        }
        var jolt = PosterPoint(0, 0)
        if !still {
            // Never quite still: always a little closer.
            zoom += 0.045 * min(1.3, max(0, time - here.line.start) / max(1.5, here.line.end - here.line.start))
            for (land, much) in lands(here) {
                let age = time - land
                if age > 0, age < 0.7 { jolt += PosterPoint(0.4 * shiver(age, 8.3, 10), shiver(age, 7.1, 9)) * much * H }
            }
        }
        let close = exp(zoom), to = room.middle + shift + jolt
        now.view = CGAffineTransform(translationX: -centre.x, y: -centre.y).concatenating(CGAffineTransform(rotationAngle: roll - turn))
            .concatenating(CGAffineTransform(scaleX: close, y: close)).concatenating(CGAffineTransform(translationX: to.x, y: to.y))
        return now
    }

    /// When something heavy lands, and how hard: the whole page feels it.
    private static func lands(_ here: Plan) -> [(Double, Double)] {
        let on = here.play.onsets, n = on.count
        switch here.form {
        case .pyramid: return here.spots.indices.map { (on[$0], here.play.rows[$0] == here.play.rows[n - 1] ? 0.022 : 0.009) }
        case .cross: return [(on[here.star], 0.024)]
        case .tower: return here.star == n - 1 ? [(on[n - 1] - 0.02, 0.018)] : [(on[1] + 0.10, 0.014)]
        case .bookends: return [(on[1] + 0.10, 0.012), (on[n - 1] - 0.02, 0.018)]
        case .stair: return on.map { ($0, 0.008) }
        default: return []
        }
    }

    /// The rope a wave's line is on, now: `along` 0 is its left end, off the screen. It swells slowly by itself, and
    /// every word sung sends a crest out both ways.
    private static func rope(_ here: Plan, _ now: Now) -> Curve {
        let play = here.play, room = here.room, W = room.wide.width, H = room.wide.height, span = room.screen.width * 1.5, parts = 150
        func height(_ u: Double) -> Double {
            let since: Double = now.still ? 0 : now.time - here.line.start, turn: Double = u / (W * 0.95) - since * 0.42
            let swell: Double = sin(2 * .pi * turn)
            var y: Double = 0.085 * H * swell * (1 + 1.6 * now.go)
            guard !now.still else { return y }
            for (i, on) in play.onsets.enumerated() {
                let age = now.time - on + 0.04; guard age > 0, age < 1.8 else { continue }
                let from = play.track[i] - now.run, far = age * W * 0.75, much = 0.17 * H * exp(-1.9 * age) * min(1, age / 0.07), broad = W * 0.085
                for side in [-1.0, 1] { let off = (u - from - side * far) / broad; if abs(off) < 3 { y -= much * (age < 0.09 ? 0.6 : 1) * exp(-off * off) * 0.75 } }
            }
            return y
        }
        var curve = Curve(step: span / Double(parts))
        // By its own length, from the middle outward: letters keep their widths however steep it is.
        func half(_ side: Double) -> [(PosterPoint, Double)] {
            var u = 0.0
            return (0...parts / 2).map { _ in
                let slope = (height(u + 2) - height(u - 2)) / 4, angle = atan(slope), at = PosterPoint(room.middle.x + u, room.middle.y + height(u))
                u += side * curve.step * cos(angle); return (at, angle)
            }
        }
        for one in half(-1).reversed().dropLast() + half(1) { curve.points.append(one.0); curve.angles.append(one.1) }
        return curve
    }

    // MARK: Each word

    /// A word as it is now: where a point of its outline is on the stage.
    struct Placed {
        var spot: Spot, move: CGAffineTransform
        /// How much of it is there, what of the page it is seen through, and how it waits to be sung.
        var there = 1.0, through: CGRect? = nil
        func callAsFunction(_ p: PosterPoint) -> PosterPoint { let q = spot.place(p), r = CGPoint(x: q.x, y: q.y).applying(move); return PosterPoint(r.x, r.y) }
        /// Around all of it, on the stage.
        var box: CGRect {
            let b = spot.type.box
            var points: [PosterPoint] = []
            for k in 0...6 { let x: Double = b.minX + b.width * Double(k) / 6; points += [self(PosterPoint(x, b.minY)), self(PosterPoint(x, b.maxY))] }
            let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max)
            return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
        }
    }

    /// How far off its place something sliding in from `far` is; `past`: only what it has gone too far.
    private static func slid(_ far: Double, _ age: Double, _ hz: Double, past: Bool = false) -> Double {
        let off = 1 - StageCurve.settle(age + 0.22, 2 * .pi * hz, damping: 0.72)
        // (The first time past is a knock; what little it swings back is its own.)
        return past ? far * min(0, off) : far * off
    }

    /// Moved about a point of it: turned, drawn out along its own row, leaning.
    private static func moved(_ pivot: PosterPoint, _ angle: Double, move: PosterPoint = PosterPoint(0, 0), turn: Double = 0, along: Double = 1, across: Double = 1, lean: Double = 0) -> CGAffineTransform {
        CGAffineTransform(translationX: -pivot.x, y: -pivot.y).concatenating(CGAffineTransform(rotationAngle: -angle))
            .concatenating(CGAffineTransform(scaleX: along, y: across)).concatenating(CGAffineTransform(a: 1, b: 0, c: -lean, d: 1, tx: 0, ty: 0))
            .concatenating(CGAffineTransform(rotationAngle: angle + turn)).concatenating(CGAffineTransform(translationX: pivot.x + move.x, y: pivot.y + move.y))
    }

    /// `arrives` false: as it is once it has come (a word that flies in from the page before has come already).
    static func placed(_ i: Int, _ here: Plan, _ now: Now, arrives: Bool = true) -> Placed {
        let play = here.play, spot = here.spots[i], n = here.spots.count, room = here.room, W = room.wide.width, H = room.wide.height
        let on = play.onsets[i], age = now.time - on, frame = play.frames[i], mid = play.mid(i), right = here.line.rightToLeft ? -1.0 : 1, angle = spot.angle
        var out = Placed(spot: spot, move: .identity)
        if now.still {
            // Reduce Motion: all at rest, each there as it is sung; a line that runs stands with its newest word in the middle.
            if !runs(here.form) { out.there = age >= 0 && !(alone(here.form) && i + 1 < n && now.time >= play.onsets[i + 1]) ? 1 : 0; out.move = now.view; return out }
        }
        let axis = PosterPoint(cos(angle), sin(angle)), beat = now.still ? 0 : knock(age)

        /// From `far` along its row, braking hard, its letters leaning back as they are pulled up.
        /// It runs a little into those before it, and they give (`runsOn`).
        func slides(_ far: Double, _ hz: Double = 2.2) -> CGAffineTransform {
            func at(_ t: Double) -> Double { slid(far, t, hz) }
            let speed = (at(age + 0.008) - at(age - 0.008)) / 0.016
            return moved(mid, angle, move: axis * at(age), lean: max(-0.55, min(0.55, -speed / (W * 7))))
        }
        /// How far those after it in its row have pushed it on.
        func runsOn(_ far: Double, _ hz: Double = 2.2) -> CGAffineTransform {
            var on = 0.0
            for j in i + 1..<max(i + 1, n) where play.rows[j] == play.rows[i] { on += slid(far, now.time - play.onsets[j], hz, past: true) }
            return CGAffineTransform(translationX: axis.x * on, y: axis.y * on)
        }
        /// From right in front of the eye down on to the page.
        func stamped(_ from: Double = 2.4) -> (CGAffineTransform, Double) {
            let q = min(1, max(0, (age + 0.16) / 0.16)), size = (1 + (from - 1) * (1 - q * q)) * (1 - 0.07 * shiver(age, 5.5, 11))
            return (moved(mid, angle, along: size, across: size), Easing.smoothstep(q * 1.5))
        }
        /// Large and level in the middle, until it goes to its place at `then`.
        func fronted(_ then: Double) -> CGAffineTransform {
            let box = spot.type.box, large = min(W * 0.86 / max(0.1, box.width * spot.size), H * 0.62 / max(0.1, box.height * spot.size))
            let p = StageCurve.settle(now.time - then, 2 * .pi * 1.45, damping: 0.68), q = min(1.0, max(0.0, p)), size = exp(log(large) * (1 - q))
            return moved(mid, angle, move: (room.middle - mid) * (1 - p), turn: -angle * (1 - p), along: size, across: size)
        }
        /// In from the side level, and slammed shut like a door.
        func slams() -> CGAffineTransform {
            let p = StageCurve.settle(age + 0.24, 2 * .pi * 1.8, damping: 0.66), side = mid.x > room.middle.x ? 1.0 : -1
            return moved(mid, angle, move: PosterPoint(side * W * 0.62 * (1 - p), 0), turn: -angle * (1 - p))
        }
        func fades(_ over: Double = 0.16) -> Double { Easing.smoothstep((age + 0.16) / over) }

        switch here.form {
        case .arc:
            // A great wheel. It turns on to each word, and swings a little past.
            let spin = (now.run / play.radius) + (now.still ? 0 : 1.5 * now.go * now.go - 0.9 * (1 - now.come)), turn = (play.smile ? 1.0 : -1) * spin
            let size = 1 + 0.13 * beat
            out.move = moved(mid, angle, along: size, across: size).concatenating(moved(play.hub, 0, turn: turn))
        case .wave:
            if let rope = now.rope {
                out.spot.curve = rope; out.spot.along = spot.along - now.run + rope.step * Double(rope.points.count - 1) / 2
                let mid = out.spot.place(PosterPoint(spot.type.box.midX, spot.type.box.midY)), size = 1 + 0.10 * beat
                out.move = moved(mid, 0, along: size, across: size)
            }
        case .marquee:
            // The line runs along its slant under the eye.
            let size = 1 + 0.12 * beat, far = now.still ? 0 : W * (1.3 * now.go * now.go + 0.8 * (1 - now.come))
            out.move = moved(mid, angle, move: play.way * (-now.run - far * right), along: size, across: size)
        case .corner:
            // Runs in along the row, round the corner after the camera.
            if arrives { out.move = slides(W * 0.75 * right); out.there = fades(0.10) }
            out.move = out.move.concatenating(runsOn(W * 0.75 * right))
        case .column:
            // One row from each side; more than a word to a row, each after the last. The rows feel one another arrive.
            let row = play.rows[i], alone = play.rows.filter { $0 == row }.count == 1, side = alone && row % 2 == 1 ? -right : right
            if arrives { out.move = slides(W * 0.95 * side); out.there = fades(0.08) }
            var push = 0.0
            for j in i + 1..<max(i + 1, n) where play.rows[j] != row { push -= (play.rows[j] % 2 == 1 ? -1 : 1) * 0.016 * W * shiver(now.time - play.onsets[j] + 0.05, 2.6, 6) / Double(play.rows[j] - row) }
            out.move = out.move.concatenating(CGAffineTransform(translationX: push * right, y: 0)).concatenating(runsOn(W * 0.95 * side))
        case .pyramid:
            if arrives { (out.move, out.there) = stamped(play.rows[i] == play.rows[n - 1] ? 3.4 : 2.3) }
        case .split:
            if !spot.large { if arrives { out.there = fades(0.22); out.move = moved(mid, 0, move: PosterPoint(0, 0.34 * spot.size * (1 - StageCurve.spring(age + 0.16, 2 * .pi * 2.4)))) } }
            else { if arrives { out.move = slides(W * 0.9 * right, 2.0); out.there = fades(0.08) }; out.move = out.move.concatenating(runsOn(W * 0.9 * right, 2.0)) }
        case .verse:
            if spot.large { if arrives { (out.move, out.there) = stamped(1.7) } }
            else if arrives { out.there = fades(0.20); out.move = moved(mid, 0, move: PosterPoint(0, 0.40 * spot.size * (1 - StageCurve.spring(age + 0.16, 2 * .pi * 2.4)))) }
        case .stair:
            // Tumbles down from the step before, and lands with a bounce.
            guard arrives else { break }
            let q = min(1, max(0, (age + 0.26) / 0.26)), from = i == 0 ? PosterPoint(0, -H * 0.7) : play.mid(i - 1) - mid - PosterPoint(0, frame.height * 0.7)
            let hop = age > 0 ? -0.24 * frame.height * abs(sin(.pi * age / 0.17)) * exp(-7 * age) : 0
            out.move = moved(mid, 0, move: PosterPoint(from.x * (1 - q), from.y * (1 - q * q) + hop), turn: -1.25 * right * (1 - q) + 0.06 * shiver(age, 3.4, 8))
            out.there = Easing.smoothstep(q * 3)
        case .tower:
            if i == here.star {
                if i == 0 { out.move = fronted(play.onsets[1] - lead(play.onsets, 1, 0.16)); if arrives { out.there = fades() } }
                else if arrives { out.move = slams(); out.there = fades(0.08) }
            } else { if arrives { out.move = slides(W * 0.8 * right); out.there = fades(0.08) }; out.move = out.move.concatenating(runsOn(W * 0.8 * right)) }
        case .bookends:
            if i == 0 { out.move = fronted(play.onsets[1] - lead(play.onsets, 1, 0.16)); if arrives { out.there = fades() } }
            else if i == n - 1 { if arrives { out.move = slams(); out.there = fades(0.08) } }
            else if arrives {
                // Up from under the row before it.
                let p = StageCurve.settle(age + 0.18, 2 * .pi * 2.3, damping: 0.66)
                out.move = moved(PosterPoint(mid.x, frame.maxY), 0, move: PosterPoint(0, frame.height * 0.9 * (1 - p)), across: max(0.05, p)); out.there = fades(0.12)
                if n > 3 { let shove = now.time - play.onsets[n - 1]; out.move = out.move.concatenating(CGAffineTransform(translationX: -right * W * 0.014 * shiver(shove, 2.8, 6), y: 0)) }
            }
        case .cross:
            // The beam falls through the line. What was sung is knocked aside, what follows comes out from behind it.
            let beam = play.frames[here.star], hit = now.time - play.onsets[here.star], ahead = mid.x > beam.midX ? 1.0 : -1
            if i == here.star {
                guard arrives else { break }
                let q = min(1, max(0, (age + 0.24) / 0.24)), hop = age > 0 ? -0.05 * H * abs(sin(.pi * age / 0.19)) * exp(-7 * age) : 0
                out.move = moved(mid, angle, move: PosterPoint(0, -(1 - q * q) * (frame.maxY + H * 0.3) + hop), along: 1 - 0.08 * shiver(age, 4.6, 9)); out.there = q > 0 ? 1 : 0
            } else if i < here.star {
                let before = (0..<here.star).reduce(CGRect.null) { $0.union(play.frames[$1]) }, wait = room.middle.x - before.midX, aside = StageCurve.settle(hit + 0.01, 2 * .pi * 2.2, damping: 0.42)
                out.move = CGAffineTransform(translationX: wait * (1 - aside), y: 0)
                if arrives { out.there = fades(0.20); out.move = moved(mid, 0, move: PosterPoint(0, 0.4 * spot.size * (1 - StageCurve.spring(age + 0.16, 2 * .pi * 2.4)))).concatenating(out.move) }
            } else if arrives {
                let p = StageCurve.settle(age + 0.24, 2 * .pi * 1.9, damping: 0.74), edge = ahead > 0 ? beam.maxX : beam.minX
                out.move = CGAffineTransform(translationX: (beam.midX - mid.x - ahead * frame.width * 0.6) * (1 - p), y: 0); out.there = age > -0.24 ? 1 : 0
                out.through = CGRect(x: ahead > 0 ? edge : edge - W * 2, y: -H, width: W * 2, height: H * 3)
            }
        case .route, .finder, .list, .field, .countdown, .sticker:
            if arrives { (out.move, out.there) = comes(i, here, now, mid) } else if here.form == .field { out.move = CGAffineTransform(translationX: typed(here, now).shift, y: 0) }
        case .billboard:
            let p = StageCurve.settle(age + 0.13, 2 * .pi * 2.6, damping: 0.58)
            if arrives { out.move = moved(mid, 0, turn: (i % 2 == 0 ? -0.22 : 0.22) * (1 - p), along: max(0.02, 0.35 + 0.65 * p), across: max(0.02, 0.35 + 0.65 * p)); out.there = fades(0.12) }
        }
        // A line that runs through: as its page comes and goes only what is in the middle is there, not all that is off the screen.
        if runs(here.form), !now.still, now.go > 0 || now.come < 1, abs(play.track[i] - now.run) > W * 0.42 { out.there *= Easing.smoothstep(now.come * 1.6 - 0.6) * (1 - Easing.smoothstep(now.go * 5)) }
        // A long note: the word swells for as long as it is held.
        if !now.still, spot.word.length > 0.55, here.line.timed, age > 0 {
            let held = Easing.smoothstep((age - 0.18) / 1.1) * (1 - Easing.smoothstep((age - spot.word.length) / 0.35)), size = 1 + (spot.large ? 0.09 : 0.05) * held
            let about = here.form == .wave ? out.spot.place(PosterPoint(spot.type.box.midX, spot.type.box.midY)) : mid
            out.move = moved(about, angle, along: size, across: size).concatenating(out.move)
        }
        out.move = out.move.concatenating(now.view)
        return out
    }

    /// What is faint behind, as it is now: how it is moved, and how strongly it is there.
    static func ghosted(_ ghost: Ghost, _ here: Plan, _ now: Now) -> (CGAffineTransform, Double) {
        let play = here.play, age = now.time - play.onsets[ghost.word]
        if here.form == .billboard {
            // The one word, sung, grows out of the line until it is as large as the wall.
            let spot = here.spots[ghost.word], mid = play.mid(ghost.word), box = ghost.path.boundingRect, centre = PosterPoint(box.midX, box.midY)
            let p = now.still ? (age >= 0 ? 1 : 0) : StageCurve.settle(age, 2 * .pi * 1.05, damping: 0.80), least = max(0.02, spot.size / ghost.size), size = exp(log(least) * (1 - p)) * (now.still ? 1 : 1 + 0.02 * max(0, age))
            return (moved(centre, 0, move: (mid - centre) * (1 - p), along: size, across: size).concatenating(now.view), age < 0 ? 0 : max(ghost.strength, 1 - 1.5 * p * (1 - ghost.strength)))
        }
        // Rows of the line itself: they rush by as it runs, some with it and some against it.
        let drift = now.still ? 0 : (now.time - here.line.start) * room(here) * 0.045, far = now.still ? 0 : room(here) * (1.3 * now.go * now.go + 0.8 * (1 - now.come))
        var along = (ghost.off.x - ghost.pulls * (now.run + drift * 1.0 + far)).truncatingRemainder(dividingBy: play.repeats); if along < 0 { along += play.repeats }
        let down = PosterPoint(-play.way.y, play.way.x), at = play.way * along + down * ghost.off.y
        return (CGAffineTransform(translationX: at.x, y: at.y).concatenating(now.view), now.still ? ghost.strength : ghost.strength * Easing.smoothstep((now.time - here.line.start + 0.45) / 0.35) * (1 - Easing.smoothstep(now.go * 1.3)))
    }
    private static func room(_ here: Plan) -> Double { here.room.wide.width }
}
