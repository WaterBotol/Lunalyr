import SwiftUI

// MARK: - Action words that move their letters
//
// The type itself does what the word says: letters fall out of line, ride a
// swell, go round like a carousel. Nothing is drawn beside them but the
// letters and, where they leave the page, their own shadow on it. Each is a
// pure function of time (`LivelyLetters.poses`), in ems, so the draw
// (`LivelyGlyphRenderer`) only places what it is given.

/// One letter at one moment, against its own place in the word.
struct LetterPose: Equatable {
    /// Ems; y is down.
    var dx = 0.0, dy = 0.0
    /// About the letter's foot (or its middle, `middle`). Negative `sx`: seen from behind.
    var sx = 1.0, sy = 1.0
    /// Degrees, in the plane, clockwise.
    var turn = 0.0
    var opacity = 1.0
    /// How far off the page it is, in ems: it casts a shadow back onto it.
    var height = 0.0
    /// How far it shakes while the eye takes it in (ems): drawn as the blur of it.
    var blurX = 0.0, blurY = 0.0
    /// Turned and scaled about its middle rather than its foot.
    var middle = false
    /// Drawn in this order, the furthest back first.
    var depth = 0.0

    static let still = LetterPose()
}

/// A letter's place in its word, in ems from the word's middle.
struct LetterPlace: Equatable {
    var x: Double
    var width: Double
    /// 0...1 across the word, in the order it is read.
    var along: Double
    var index: Int
}

extension WordAction {
    /// Its letters move one by one (macOS 15 and later; before that the word
    /// moves as one, `LivelyPose`).
    var movesLetters: Bool {
        switch self {
        case .spin, .float, .dip, .shake, .hop, .grow, .shrink, .echo, .pulse, .wave, .free, .stretch,
             .swing, .climb, .slam, .write, .sleep, .heavy, .flip, .tick, .closer,
             .breathe, .stop, .crazy, .lost, .alone, .follow, .lock,
             .flutter, .pluck, .volume, .open, .roll, .teeter, .walk, .launch, .wake, .ring: return true
        default: return false
        }
    }
    /// Dark has no place on a lit page (the owner, 23 Dec 2026): in Book its
    /// word is sung like any other.
    var playsInBook: Bool { self != .dark }
}

enum LivelyLetters {
    typealias L = LivelyAction

    /// Every letter at `t`. `A` the strength, `steady` the strength before
    /// the line's settle.
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func poses(_ action: WordAction, t: Double, duration D: Double, intensity A: Double, hold: Double,
                      steady: Double, letters: [LetterPlace], seed: Int, rightToLeft: Bool, paper: Bool = false) -> [LetterPose] {
        guard t > 0, t < D, !letters.isEmpty else { return letters.map { _ in .still } }
        let half: Double = max(0.2, letters.map { abs($0.x) + $0.width / 2 }.max() ?? 0.5)
        if let more = more(action, letters: letters, t: t, D: D, A: A, half: half, seed: seed, side: rightToLeft ? -1 : 1) { return more }
        switch action {
        case .spin:
            return letters.map { spin($0, t: t, D: D, A: A, hold: hold, steady: steady) }
        case .float:
            return letters.map { float($0, t: t, D: D, A: A, seed: seed) }
        case .dip:
            return letters.map { fall($0, t: t, D: D, A: A, seed: seed) }
        case .shake:
            return letters.map { shake($0, t: t, D: D, A: A, seed: seed) }
        case .hop:
            return letters.map { hop($0, t: t, A: A, seed: seed) }
        case .wave:
            return letters.map { wave($0, t: t, D: D, A: A) }
        case .free:
            return free(letters, t: t, D: D, A: A, seed: seed, side: rightToLeft ? -1 : 1)
        case .swing:
            return letters.map { swing($0, t: t, D: D, A: A, half: half) }
        case .climb:
            return letters.map { climb($0, t: t, D: D, A: A, count: letters.count) }
        case .slam:
            return letters.map { slam($0, t: t, D: D, A: A, half: half, seed: seed) }
        case .write:
            return letters.map { write($0, t: t, D: D, A: A, hold: hold, seed: seed) }
        case .sleep:
            return letters.map { sleep($0, t: t, D: D, A: A, seed: seed) }
        case .flip:
            return letters.map { flip($0, t: t, D: D) }
        case .tick:
            return letters.map { _ in tick(t: t, D: D, A: A) }
        case .closer:
            return letters.map { closer($0, t: t, D: D, A: A, half: half) }
        case .breathe:
            return letters.map { breathe($0, t: t, D: D, A: A, half: half, room: paper ? 0.08 : 0.11) }
        case .stop:
            return letters.map { stop($0, t: t, D: D, A: A, half: half, side: rightToLeft ? -1 : 1, far: paper ? 0.18 : 0.30) }
        case .crazy:
            return crazy(letters, t: t, D: D, A: A, seed: seed)
        case .lost:
            return letters.map { lost($0, t: t, D: D, A: A, seed: seed) }
        case .alone:
            return alone(letters, t: t, D: D, A: A, half: half)
        case .follow:
            return letters.map { follow($0, t: t, D: D, A: A, side: rightToLeft ? -1 : 1, round: paper ? 0.20 : 0.27) }
        case .lock:
            return letters.map { lock($0, t: t, D: D, A: A) }
        case .grow, .shrink, .pulse, .stretch, .heavy:
            // The type set again at each letter's own size, closing up or
            // pushing its neighbours along, against the whole word's (`LivelyPose`).
            let whole = L.wordSize(action, t: t, duration: D, intensity: A, hold: hold)
            let sizes: [(x: Double, y: Double)] = letters.map { letter in
                let from: Double = abs(letter.x) / half
                let late: Double
                switch action {
                case .grow: late = 0.16 * letter.along
                case .shrink: late = 0.12 * (1 - from)
                case .pulse: late = 0.05 * from
                case .heavy: late = 0.05 * from
                default: late = 0.09 * from
                }
                return L.wordSize(action, t: t - late, duration: D, intensity: A, hold: hold)
            }
            // Never far into the words either side: a long word fills out
            // less than a short one, and a line of a book has less room.
            let room: Double = (action == .stretch || action == .heavy ? (paper ? 0.17 : 0.27) : (paper ? 0.13 : 0.20)) / half
            let wide: [Double] = sizes.map { $0.x > 1 ? 1 + L.soft($0.x - 1, action == .pulse ? 1 : room) : $0.x }
            let places = reset(letters, widths: wide)
            return zip(letters, zip(zip(wide, sizes).map { (x: $0, y: $1.y) }, places)).map { letter, set in
                var pose = LetterPose()
                pose.sx = set.0.x / whole.x
                pose.sy = set.0.y / whole.y
                pose.dx = set.1 / whole.x - letter.x
                return pose
            }
        default:
            return letters.map { _ in .still }
        }
    }

    /// The letters' middles when each is `widths` times as wide, keeping the
    /// gaps between them and the word's own middle.
    static func reset(_ letters: [LetterPlace], widths: [Double]) -> [Double] {
        let order = letters.indices.sorted { letters[$0].x < letters[$1].x }
        var places = [Double](repeating: 0, count: letters.count)
        guard let first = order.first, let last = order.last else { return places }
        var edge = 0.0
        for (n, i) in order.enumerated() {
            if n > 0 {
                let before = letters[order[n - 1]]
                edge += letters[i].x - letters[i].width / 2 - (before.x + before.width / 2)
            }
            places[i] = edge + letters[i].width * widths[i] / 2
            edge += letters[i].width * widths[i]
        }
        let was = (letters[first].x - letters[first].width / 2 + letters[last].x + letters[last].width / 2) / 2
        return places.map { $0 - edge / 2 + was }
    }

    // MARK: One by one

    /// Spin: each letter goes round on its own upright pin, the first
    /// setting off the next, quick at first and coming gently to rest. (A held
    /// word goes round twice.)
    static func spin(_ letter: LetterPlace, t: Double, D: Double, A: Double, hold: Double, steady: Double) -> LetterPose {
        let late: Double = 0.34 * letter.along
        let angle: Double = L.spinAngle(t - late, hold: hold, duration: D - 0.34, steady: steady) * .pi / 180
        let face: Double = cos(angle)
        var pose = LetterPose()
        // Its back reads the right way round, as if cut on both sides.
        pose.sx = abs(face)
        // The near edge swings toward the eye: a little larger edge on.
        let side: Double = abs(sin(angle)) * min(1, A * 1.5)
        pose.sy = 1 + 0.05 * side
        // The light goes off it as it turns away.
        pose.opacity = 1 - 0.45 * side
        return pose
    }

    /// Float: the page lets go of the letters. Each comes up off it in its
    /// own time, to its own height, turning slowly, its shadow left below.
    static func float(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let r = { (n: Int) in L.rnd(seed, letter.index + 1, n) }
        let late: Double = 0.32 * r(1)
        let up: Double = L.ss5((t - 0.02 - late) / 1.0) * (1 - L.ss5((t - (D - 0.95) + 0.12 * r(2)) / 0.8))
        let height: Double = (0.26 + 0.30 * r(3)) * A * up
        let phase: Double = 6.3 * r(4), pace: Double = 0.34 + 0.16 * r(5)
        var pose = LetterPose()
        pose.middle = true
        pose.height = height
        pose.dy = -height * 1.05 - 0.05 * A * up * sin(2 * .pi * pace * t + phase)
        pose.dx = 0.07 * A * up * sin(2 * .pi * pace * 0.8 * t + 1.7 * phase)
        pose.turn = (r(6) - 0.5) * 26 * A * up + 4 * A * up * sin(2 * .pi * pace * t + phase * 0.6)
        // Nearer the eye.
        pose.sx = 1 + 0.10 * height / 0.5
        pose.sy = pose.sx
        return pose
    }

    /// Fall: what holds the letters up goes, one after another; they drop,
    /// strike, bounce and lie as they fell, and are set back in line.
    static func fall(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let r = { (n: Int) in L.rnd(seed, letter.index + 1, 10 + n) }
        let start: Double = 0.05 + 0.20 * letter.along + 0.14 * r(1)
        let drop = tumble(t - start, floor: 0.50)
        let back: Double = L.ss5((t - (D - 0.72) - 0.10 * letter.along) / 0.55)
        let lean: Double = (r(2) - 0.5) * 2
        let rest: Double = (lean < 0 ? -1 : 1) * (6 + 15 * abs(lean))
        var pose = LetterPose()
        pose.dy = drop.y * A * (1 - back)
        pose.dx = 0.05 * lean * A * drop.fell * (1 - back)
        pose.turn = rest * A * drop.turned * (1 - back)
        // The strike takes a little out of it.
        pose.sy = 1 - 0.10 * A * drop.struck * (1 - back)
        pose.sx = 1 + 0.05 * A * drop.struck * (1 - back)
        return pose
    }

    /// Something let go at u = 0 over a floor `floor` ems down: under gravity,
    /// bouncing twice.
    static func tumble(_ u: Double, floor: Double) -> (y: Double, fell: Double, turned: Double, struck: Double) {
        guard u > 0 else { return (0, 0, 0, 0) }
        let g = 13.0, first: Double = sqrt(2 * floor / g)
        let turned: Double = L.spring(u, peak: first * 1.25, overshoot: 0.28)
        if u < first {
            let y: Double = 0.5 * g * u * u
            return (y, y / floor, turned, 0)
        }
        var left = u - first, speed = g * first
        let struck: Double = L.bump(left, 0.16)
        for _ in 0..<3 {
            speed *= 0.36
            let air: Double = 2 * speed / g
            if left < air { return (floor - speed * left + 0.5 * g * left * left, 1, turned, struck) }
            left -= air
        }
        return (floor, 1, turned, struck)
    }

    /// Shake: a shiver that comes in bursts, too quick to follow: each letter
    /// is drawn as the eye has it, blurred along its own shaking.
    static func shake(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let burst: Double = L.shiver(t, duration: D)
        let phase: Double = 5.1 * L.rnd(seed, letter.index + 1, 21)
        func noise(_ rate: Double, _ n: Int) -> Double {
            let x: Double = t * rate + phase, k: Double = x.rounded(.down)
            let a: Double = L.rnd(seed + n, letter.index, Int(k)), b: Double = L.rnd(seed + n, letter.index, Int(k) + 1)
            return (a + (b - a) * L.ss(x - k)) * 2 - 1
        }
        var pose = LetterPose()
        pose.middle = true
        pose.dx = 0.056 * A * burst * noise(13, 1)
        pose.dy = 0.036 * A * burst * noise(11, 2)
        pose.turn = 5.6 * A * burst * noise(10, 3)
        pose.blurX = 0.030 * A * burst
        pose.blurY = 0.008 * A * burst
        return pose
    }

    /// Hop: the letters jump one after another, first to last, each off the
    /// ground, up and over, down and once more, as things with weight do.
    static func hop(_ letter: LetterPlace, t: Double, A: Double, seed: Int) -> LetterPose {
        let jump = L.hop(t - 0.34 * letter.along, A: A)
        var pose = LetterPose()
        pose.dy = -jump.up
        pose.sy = jump.sy
        pose.sx = 1 - 0.6 * (jump.sy - 1)
        pose.turn = (L.rnd(seed, letter.index + 1, 31) - 0.5) * 18 * jump.up
        pose.height = 0.5 * jump.up
        return pose
    }

    /// Wave: one long swell comes in under the word and goes out the other
    /// side, each letter riding it, tipped as steep as the water is.
    static func wave(_ letter: LetterPlace, t: Double, D: Double, A: Double) -> LetterPose {
        let e: Double = L.ss5((t - 0.16 * letter.along) / 0.5) * (1 - L.ss5((t - (D - 0.70) - 0.12 * letter.along) / 0.55))
        // Ems from crest to crest, and crests a second.
        let long = 2.7, rate = 0.95
        let phase: Double = 2 * .pi * (letter.x / long - rate * t)
        let high: Double = 0.19 * A * e
        var pose = LetterPose()
        pose.middle = true
        pose.dy = high * sin(phase)
        // Water goes round in circles, not up and down.
        pose.dx = 0.5 * high * cos(phase)
        pose.turn = atan(high * 2 * .pi / long * cos(phase)) * 180 / .pi
        return pose
    }

    /// Free: the wind takes the end of the word. Its last letters come loose
    /// one by one and are gone, fluttering up and away; each is written
    /// again as soon as it has gone, so the word is not left in half.
    static func free(_ letters: [LetterPlace], t: Double, D: Double, A: Double, seed: Int, side: Double) -> [LetterPose] {
        let count = letters.count, flyers = L.freeFlyers(count: count)
        return letters.map { letter in
            let from = count - 1 - letter.index
            let r = { (n: Int) in L.rnd(seed, letter.index + 1, 40 + n) }
            var pose = LetterPose()
            guard from < flyers else {
                // What stays leans after them.
                let pull: Double = L.ss5((t - 0.1) / 0.5) * (1 - L.ss5((t - (D - 0.9)) / 0.6))
                pose.turn = side * 2.2 * A * pull * letter.along
                pose.dy = -0.03 * A * pull * letter.along
                return pose
            }
            let start: Double = 0.06 + 0.15 * Double(from), u: Double = t - start
            let life: Double = 0.82 + 0.16 * r(1)
            let home: Double = min(D - 0.45, start + life)
            if t >= home {
                let set: Double = L.ss5((t - home) / 0.42)
                pose.opacity = set
                pose.dy = 0.05 * (1 - set)
                return pose
            }
            guard u > 0 else { return pose }
            let p: Double = min(1.3, u / life)
            // Slow to come loose, then the wind has it.
            let gone: Double = p * p * (1.6 - 0.6 * min(1, p))
            pose.middle = true
            pose.dx = side * (1.55 + 0.5 * r(2)) * gone * A + 0.10 * A * sin(5.2 * u + 6 * r(3)) * min(1, p * 2)
            pose.dy = -(0.85 + 0.5 * r(4)) * pow(p, 1.7) * A - 0.10 * A * sin(4.3 * u + 6 * r(5)) * min(1, p * p * 2)
            pose.turn = side * (40 + 70 * r(6)) * gone * A
            // Turning over like a leaf as it goes.
            let flutter: Double = L.ss(p * 2.2)
            pose.sx = (1 - 0.18 * p) * (1 - flutter * 0.42 * (1 - cos(7.5 * u + 2 * r(7))) * A)
            pose.sy = 1 - 0.18 * p
            pose.height = 0.45 * min(1, p * 1.4) * A
            // (At a low strength it only lifts, so it need not go far to be gone.)
            pose.opacity = 1 - L.ss5((p - 0.42) / 0.55) * min(1, A * 1.8)
            return pose
        }
    }

    /// Swing: the word is a sign on two chains: it swings from a point over
    /// it, all of a piece, and hangs still again.
    static func swing(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double) -> LetterPose {
        // A long word's ends would go far: it swings less.
        let widest: Double = min(15, 13 / max(0.6, half))
        let e: Double = L.ss5(t / 0.45) * exp(-0.55 * t) * (1 - L.ss5((t - (D - 0.7)) / 0.65))
        let turn: Double = 1.35 * widest * A * e * sin(2 * .pi * 0.85 * t), angle: Double = turn * .pi / 180
        let chain = 1.5
        var pose = LetterPose()
        pose.turn = turn
        pose.dx = letter.x * (cos(angle) - 1) - chain * sin(angle)
        pose.dy = letter.x * sin(angle) + chain * (cos(angle) - 1)
        return pose
    }

    /// Climb: the letters go up a stair, each a step above the one before,
    /// and come down again the same way.
    static func climb(_ letter: LetterPlace, t: Double, D: Double, A: Double, count: Int) -> LetterPose {
        let step: Double = min(0.14, 0.48 / Double(max(1, count - 1)))
        let start: Double = 0.12 + 0.60 * letter.along
        let up: Double = L.spring(t - start, peak: 0.26, overshoot: 0.10)
        let down: Double = L.ss5((t - (D - 0.72) - 0.22 * (1 - letter.along)) / 0.42)
        let high: Double = count > 1 ? step * (Double(letter.index) - 0.42 * Double(count - 1)) : 0.3
        var pose = LetterPose()
        pose.dy = -high * A * up * (1 - down)
        // It gathers itself, and lands on its step.
        let crouch: Double = L.bump(t - start + 0.10, 0.18), land: Double = L.bump(t - start - 0.20, 0.20)
        pose.sy = 1 - (0.10 * crouch + 0.06 * land) * A
        pose.sx = 1 + (0.05 * crouch + 0.03 * land) * A
        return pose
    }

    /// Slam: up toward the eye, and down hard: the letters jump where it hits.
    static func slam(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double, seed: Int) -> LetterPose {
        let hit = 0.31
        let raise: Double = L.ss5(t / 0.19), fall: Double = pow(L.clamp01((t - 0.19) / (hit - 0.19)), 2)
        let near: Double = raise * (1 - fall)
        let u: Double = t - hit, r = { (n: Int) in L.rnd(seed, letter.index + 1, 60 + n) }
        let struck: Double = L.bump(u, 0.20)
        // Each comes down a little after, from as high as it was thrown.
        let thrown: Double = (0.05 + 0.15 * r(1)) * L.bump(u - 0.01, 0.24 + 0.10 * r(2)) + 0.035 * L.bump(u - 0.30, 0.16)
        // (A long word comes up less far: its ends would sweep past.)
        let size: Double = 1 + 0.40 * min(1, 1.7 / max(0.5, half)) * A * near
        var pose = LetterPose()
        pose.sx = size * (1 + 0.07 * A * struck)
        pose.sy = size * (1 - 0.15 * A * struck)
        pose.dx = letter.x * (size - 1)
        pose.dy = -0.10 * A * near - A * thrown
        pose.turn = (r(3) - 0.5) * 20 * A * L.bump(u, 0.42)
        pose.height = 0.42 * A * near + A * thrown
        return pose
    }

    /// Write: the word is taken off the page and typed again, a key at a time,
    /// each a little out of true, as an old machine sets it.
    static func write(_ letter: LetterPlace, t: Double, D: Double, A: Double, hold: Double, seed: Int) -> LetterPose {
        let r = { (n: Int) in L.rnd(seed, letter.index + 1, 80 + n) }
        let span: Double = min(1.0, max(0.40, hold * 0.75))
        let key: Double = 0.15 + span * letter.along, u: Double = t - key
        let off: Double = L.ss(t / 0.13), home: Double = 1 - L.ss5((t - (D - 0.45)) / 0.40)
        let faint: Double = 1 - 0.24 * r(1) * off * home
        var pose = LetterPose()
        pose.middle = true
        pose.opacity = u > 0 ? L.ss(u / 0.12) * faint : 1 - off
        let press: Double = off * (u > 0 ? exp(-u / 0.045) * (1 + u / 0.045) : 1)
        pose.sx = 1 + 0.20 * A * press
        pose.sy = pose.sx
        pose.dy = (r(2) - 0.5) * 0.085 * A * off * home
        pose.dx = (r(3) - 0.5) * 0.04 * A * off * home
        pose.turn = (r(4) - 0.5) * 7 * A * off * home
        // Low strengths leave some of the letter there.
        pose.opacity = 1 - (1 - pose.opacity) * min(1, A * 2)
        return pose
    }

    /// Sleep: the letters nod off one after another, each against the next,
    /// and breathe slowly until they are woken.
    static func sleep(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let r = { (n: Int) in L.rnd(seed, letter.index + 1, 100 + n) }
        let asleep: Double = L.ss5((t - 0.06 - 0.38 * letter.along) / 0.62) * (1 - L.ss5((t - (D - 0.58) - 0.12 * letter.along) / 0.42))
        let breath: Double = sin(2 * .pi * 0.62 * (t - 0.3) - 0.5 * letter.along)
        var pose = LetterPose()
        pose.turn = (15 + 9 * r(1)) * A * asleep
        pose.sy = 1 - (0.17 - 0.045 * breath) * A * asleep
        pose.sx = 1 + (0.02 - 0.012 * breath) * A * asleep
        pose.dx = -0.04 * A * asleep
        pose.opacity = 1 - 0.42 * A * asleep
        return pose
    }

    /// Flip: every letter turns over on its own middle, first to last, stands
    /// on its head, and turns back. (Half over is no word at all, so it goes
    /// all the way at any strength.)
    static func flip(_ letter: LetterPlace, t: Double, D: Double) -> LetterPose {
        let over: Double = L.ss5((t - 0.02 - 0.24 * letter.along) / 0.88) - L.ss5((t - (D - 1.16) - 0.24 * letter.along) / 0.88)
        let angle: Double = .pi * over
        var pose = LetterPose()
        pose.middle = true
        pose.sy = cos(angle)
        pose.opacity = 1 - 0.45 * abs(sin(angle))
        return pose
    }

    /// Tick: the letters go to and fro together like the hands of a clock, a
    /// beat at a time, and wait for the next.
    static func tick(t: Double, D: Double, A: Double) -> LetterPose {
        let beat = 0.42, n: Double = (t / beat).rounded(.down), u: Double = t - n * beat
        func side(_ n: Double) -> Double { n < 0 ? 0 : Int(n) % 2 == 0 ? 1 : -1 }
        let swing: Double = side(n - 1) + (side(n) - side(n - 1)) * L.spring(u, peak: 0.10, overshoot: 0.16)
        var pose = LetterPose()
        pose.middle = true
        pose.turn = 9 * A * swing * (1 - L.ss5((t - (D - 0.38)) / 0.34))
        return pose
    }

    /// Closer: the letters draw together until they touch, lean on each
    /// other, and are held a moment tighter.
    static func closer(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double) -> LetterPose {
        let near: Double = (L.spring(t - 0.04, peak: 0.42, overshoot: 0.05) + 0.28 * L.bump(t - 0.55, 0.62)) * (1 - L.ss5((t - (D - 0.72)) / 0.66))
        let side: Double = letter.x / half
        var pose = LetterPose()
        pose.dx = -letter.x * 0.10 * A * near
        pose.turn = -side * 7 * A * near
        pose.sy = 1 + 0.035 * A * near * (1 - abs(side))
        return pose
    }

    /// Breathe: the word fills, its letters making room for each other, and
    /// empties, slower than it filled. (A long one breathes twice.)
    static func breathe(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double, room: Double) -> LetterPose {
        let times: Double = D > 3 ? 2 : 1, long: Double = D / times
        let u: Double = t.truncatingRemainder(dividingBy: long) / long
        let full: Double = u < 0.44 ? L.ss5(u / 0.44) : 1 - L.ss5((u - 0.44) / 0.56)
        var pose = LetterPose()
        pose.middle = true
        pose.sx = 1 + 0.08 * A * full
        pose.sy = 1 + 0.17 * A * full
        pose.dx = letter.x * min(0.15, room / half) * A * full
        // The ribs open.
        pose.turn = letter.x / half * 4 * A * full
        return pose
    }

    /// Stop: under way, then the brakes: what is behind runs up on what is in
    /// front, all of it rocks on its feet, and it stands.
    static func stop(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double, side: Double, far: Double) -> LetterPose {
        let halt = 0.40, u: Double = t - halt
        let go: Double = pow(L.clamp01(t / halt), 2) * (1 - L.ss5((t - (D - 0.62)) / 0.56))
        // Leaning back as it gathers way, thrown forward as it stops.
        let back: Double = -7 * L.bump(t, halt + 0.12)
        let rock: Double = u > 0 ? 24 * exp(-4.2 * u) * sin(2 * .pi * 1.55 * u) : 0
        let behind: Double = (1 - side * letter.x / half) / 2
        let shunt: Double = u > 0 ? L.bump(u, 0.46) : 0
        var pose = LetterPose()
        pose.dx = side * A * (far * go + 0.13 * behind * shunt)
        pose.turn = side * A * (back + rock) * (1 - L.ss5((t - (D - 0.3)) / 0.28))
        return pose
    }

    /// Crazy: the letters change places with the ones beside them, over and
    /// under each other, and again, and end up as they were.
    static func crazy(_ letters: [LetterPlace], t: Double, D: Double, A: Double, seed: Int) -> [LetterPose] {
        let moves = max(3, Int((D - 0.12) / 0.46)), long: Double = (D - 0.06) / Double(moves)
        let n = min(moves - 1, Int(t / long)), u: Double = L.ss5((t - Double(n) * long) / (long * 0.86))
        let order = letters.indices.sorted { letters[$0].x < letters[$1].x }
        // Where each stands after so many moves, how it is turned, and its size.
        func stand(_ move: Int) -> [(x: Double, turn: Double, size: Double)] {
            guard move > 0, move < moves else { return letters.map { ($0.x, 0, 1) } }
            let mixed = order.enumerated().map { (letter: $1, at: Double($0) + 3.0 * L.rnd(seed + move, $0 + 1, 121)) }.sorted { $0.at < $1.at }
            var out = letters.map { (x: $0.x, turn: 0.0, size: 1.0) }
            var edge: Double = letters[order[0]].x - letters[order[0]].width / 2
            for (letter, _) in mixed {
                let r = { (k: Int) in L.rnd(seed + move, letter + 1, k) }
                out[letter] = (edge + letters[letter].width / 2, (r(122) - 0.5) * 44, 0.86 + 0.34 * r(123))
                edge += letters[letter].width
            }
            return out
        }
        let from = stand(n), to = stand(n + 1)
        // (Half way is no place to stand: at a low strength they go all the
        // same, only straighter.)
        let much: Double = min(1, A * 3)
        return letters.indices.map { i in
            let step: Double = to[i].x - from[i].x
            var pose = LetterPose()
            pose.middle = true
            pose.dx = (from[i].x + step * u - letters[i].x) * much
            pose.dy = -0.44 * L.soft(step, 0.9) * 4 * u * (1 - u) * much
            pose.turn = (from[i].turn + (to[i].turn - from[i].turn) * u) * A
            pose.sx = 1 + (from[i].size + (to[i].size - from[i].size) * u - 1) * A
            pose.sy = pose.sx
            pose.depth = step < 0 ? -1 : 0
            return pose
        }
    }

    /// Lost: each letter turns this way and that by itself, like a compass
    /// with no north, small and unsure, until all of them find it.
    static func lost(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let r = { (n: Int) in L.rnd(seed, letter.index + 1, 140 + n) }
        let e: Double = L.ss5((t - 0.10 * r(1)) / 0.60)
        let found: Double = D - 0.95 + 0.20 * r(2), v: Double = t - found
        let phase: Double = 6.3 * r(3), pace: Double = 0.42 + 0.22 * r(4)
        let hunt: Double = 0.72 * sin(2 * .pi * pace * t + phase) + 0.38 * sin(2 * .pi * pace * 2.3 * t + 2.1 * phase)
        // North: it swings past, and back, and is still.
        let left: Double = v > 0 ? 1 - L.spring(v, peak: 0.34, overshoot: 0.16) : 1
        let last: Double = 1 - L.ss5((t - (D - 0.24)) / 0.22), out: Double = 1 - L.ss5(v / 0.6)
        var pose = LetterPose()
        pose.middle = true
        pose.turn = 78 * A * e * hunt * left * last
        pose.sx = 1 - 0.13 * A * e * out
        pose.sy = pose.sx
        pose.dx = 0.07 * A * e * out * sin(2 * .pi * 0.31 * t + 2 * phase)
        pose.dy = 0.07 * A * e * out * cos(2 * .pi * 0.37 * t + phase)
        pose.opacity = 1 - 0.30 * A * e * out
        return pose
    }

    /// Alone: the others draw off to either side and are gone, the furthest
    /// first, and one letter is left standing where it was.
    static func alone(_ letters: [LetterPlace], t: Double, D: Double, A: Double, half: Double) -> [LetterPose] {
        let one = letters.indices.min { abs(letters[$0].x) < abs(letters[$1].x) } ?? 0
        return letters.indices.map { i in
            var pose = LetterPose()
            guard i != one || letters.count == 1 else { return pose }
            let away: Double = letters[i].x - letters[one].x, far: Double = min(1, abs(away) / half)
            let gone: Double = L.ss5((t - 0.05 - 0.30 * (1 - far)) / 0.62) * (1 - L.ss5((t - (D - 0.98) - 0.26 * far) / 0.66))
            pose.middle = true
            pose.dx = (away < 0 ? -1 : 1) * (letters.count == 1 ? 0 : 0.30) * A * gone
            pose.sx = 1 - 0.16 * A * gone
            pose.sy = pose.sx
            pose.opacity = 1 - (letters.count == 1 ? 0.5 : 0.95) * min(1, A * 1.3) * gone
            return pose
        }
    }

    /// Follow: the letter in front goes once round a loop, up, over and down,
    /// and every other takes the same way after it.
    static func follow(_ letter: LetterPlace, t: Double, D: Double, A: Double, side: Double, round: Double) -> LetterPose {
        let long = 1.02, lag: Double = min(0.62, D - long - 0.14)
        let u: Double = L.ss((t - 0.03 - lag * (1 - letter.along)) / long), angle: Double = 2 * .pi * u
        var pose = LetterPose()
        pose.middle = true
        pose.dx = side * 1.15 * round * A * sin(angle)
        pose.dy = -round * 1.25 * A * (1 - cos(angle))
        // Nose up as it climbs, nose down as it comes off.
        pose.turn = -side * 17 * A * sin(angle)
        pose.height = 0.22 * A * (1 - cos(angle)) / 2
        return pose
    }

    /// Lock: each letter is on a wheel: it rolls up and over, comes round from
    /// underneath, and clicks home, one after another.
    static func lock(_ letter: LetterPlace, t: Double, D: Double, A: Double) -> LetterPose {
        let long = 0.74, u: Double = t - 0.04 - min(0.56, D - 1.02) * letter.along
        // Past its notch, and back in it.
        let angle: Double = .pi * L.ss(u / long) + 0.34 * L.bump(u - long * 0.80, 0.16) - 0.10 * L.bump(u - long * 0.80 - 0.14, 0.13)
        // Round the back, where it is not seen, it is the next one up.
        let seen: Double = angle > .pi / 2 ? angle - .pi : angle
        var pose = LetterPose()
        pose.middle = true
        pose.dy = -0.46 * sin(seen)
        pose.sy = max(0, cos(seen))
        pose.opacity = L.ss(cos(seen) / 0.8)
        // (Part way round is no letter at all: it goes round at any strength,
        // and clicks the harder for more.)
        pose.sx = 1 + 0.07 * A * L.bump(u - long * 0.86, 0.22)
        return pose
    }

    /// Slow: how far off its place the word is (ems) at `t`.
    static func slowTravel(_ t: Double, duration D: Double) -> Double {
        L.bump(t, D - 0.66)
    }

    /// Echo: the word again and again behind itself, as type is stacked on a
    /// poster: each copy comes up from behind the one before, a little higher
    /// and fainter, and only what shows over it is drawn. The furthest goes
    /// first. Nearest first here.
    static func echoes(t: Double, duration D: Double, intensity A: Double) -> [(dy: Double, opacity: Double)] {
        guard t > 0, t < D else { return [] }
        let copies = 3
        return (1...copies).map { k in
            let n = Double(k)
            let come: Double = L.spring(t - 0.06 - 0.13 * n, peak: 0.30, overshoot: 0.04)
            let go: Double = 1 - L.ss5((t - (D - 0.80) - 0.07 * (Double(copies) - n)) / 0.46)
            let out: Double = max(0, come * go)
            return (-0.16 * n * A * out, 0.52 * pow(0.60, n - 1) * min(1, out * 1.6) * min(1, A * 1.5))
        }
    }
}

extension LivelyAction {
    /// Spin: how far round it is, in degrees: a whole turn, or two for a held
    /// word at a strong strength; off smartly, and slowing all the way to rest.
    static func spinAngle(_ t: Double, hold: Double, duration D: Double, steady: Double) -> Double {
        let time: Double = max(0.5, D - 0.12), x: Double = clamp01(t / time)
        // Up to speed over the first seventh, then a long run down.
        let eased: Double = ss5(x / 0.62) * 0.35 + (1 - pow(1 - ss(x), 2.2)) * 0.65
        return 360 * spinTurns(steady, hold: hold) * eased
    }
    static func spinTurns(_ A: Double, hold: Double) -> Double { hold >= 0.9 && A > 0.35 ? 2 : 1 }
    /// Hop: one letter's jump: how far up (ems) and its height against its own.
    static func hop(_ u: Double, A: Double) -> (up: Double, sy: Double) {
        let crouch = 0.11
        guard u > 0, A > 0.001 else { return (0, 1) }
        var sy: Double = 1 - 0.13 * A * bump(u, 0.20)
        var at: Double = u - crouch, height: Double = 0.52 * A, up = 0.0
        let g = 13.0
        for n in 0..<3 {
            let air: Double = 2 * sqrt(2 * height / g)
            if at > 0, at < air {
                let x: Double = at / air
                up = height * 4 * x * (1 - x)
            }
            at -= air
            // It gives as it lands, from a moment before.
            sy -= 0.10 * A * pow(0.4, Double(n)) * bump(at + 0.05, 0.17)
            height *= 0.17
        }
        return (up, sy)
    }

    /// Shake: how hard it shivers, 0...1: two or three bursts, dying away.
    static func shiver(_ t: Double, duration D: Double) -> Double {
        guard t > 0, t < D else { return 0 }
        let bursts: Double = 0.62 + 0.38 * sin(2 * .pi * 2.1 * t - 0.6)
        return ss(t / 0.09) * bursts * exp(-0.55 * t) * (1 - ss5((t - (D - 0.42)) / 0.40))
    }

    /// How many letters of a word the wind takes: about half, at most four.
    static func freeFlyers(count: Int) -> Int {
        guard count > 2 else { return 1 }
        return min(4, Int((Double(count) / 2).rounded(.up)))
    }

    /// Grow, Shrink, Heartbeat and Stretch: the size of the type, across and
    /// up, against its own.
    static func wordSize(_ action: WordAction, t: Double, duration D: Double, intensity A: Double, hold: Double) -> (x: Double, y: Double) {
        guard t > 0, t < D else { return (1, 1) }
        switch action {
        case .grow:
            // Up from the root: taller first, then filling out.
            let tall: Double = spring(t, peak: 0.62, overshoot: 0.05) - ss5((t - (D - 0.92)) / 0.70)
            let full: Double = spring(t - 0.08, peak: 0.66, overshoot: 0.03) - ss5((t - (D - 0.92)) / 0.70)
            let r = rest(t, D)
            return (1 + 0.36 * A * full * r, 1 + 0.52 * A * tall * r)
        case .shrink:
            let small: Double = (spring(t, peak: 0.42, overshoot: 0.05) - spring(t - (D - 0.74), peak: 0.36, overshoot: 0.07)) * rest(t, D)
            return (1 - 0.52 * A * small, 1 - 0.52 * A * small)
        case .pulse:
            var s = 0.0, beat = 0.0
            let last: Double = max(0.01, hold - 0.3)
            while beat <= last {
                s += 0.17 * thump(t - beat) + 0.10 * thump(t - beat - 0.24)
                beat += 0.84
            }
            s *= A * rest(t, D)
            return (1 + s, 1 + s)
        case .heavy:
            // It comes down on the word, and goes on pressing.
            let load: Double = 0.78 * spring(t - 0.03, peak: 0.24, overshoot: 0.10) + 0.22 * ss5((t - 0.35) / 1.0)
            let borne: Double = load * (1 - ss5((t - (D - 0.78)) / 0.70)) * rest(t, D)
            return (1 + 0.05 * A * borne, 1 - 0.42 * A * borne)
        case .stretch:
            // Pulled by both ends, giving a little, and let go.
            let open: Double = ss5(t / 0.55) + 0.10 * ss((t - 0.5) / 1.4) * (1 - ss5((t - (D - 0.95)) / 0.3))
            let close: Double = spring(t - (D - 0.72), peak: 0.22, overshoot: 0.16)
            let pull: Double = open * (1 - close) * rest(t, D)
            return (1 + 0.42 * A * pull, 1 - 0.07 * A * pull)
        default:
            return (1, 1)
        }
    }

    /// Fall: the whole word's drop (before macOS 15), in ems.
    static func dip(_ t: Double, A: Double, duration D: Double) -> Double {
        guard t > 0, t < D else { return 0 }
        return 0.5 * A * (ss5((t - 0.05) / 0.4) - ss5((t - (D - 0.72)) / 0.55)) * rest(t, D)
    }

    /// Hide: how far below its line the word is, in ems: it ducks, waits,
    /// looks out over the edge for as long as it is sung, bobs once and comes up.
    static func hideDepth(_ t: Double, duration D: Double, intensity A: Double) -> Double {
        guard t > 0, t < D else { return 0 }
        let up: Double = -0.07 * bump(t, 0.24)
        let down: Double = 1.42 * ss5((t - 0.12) / 0.30)
        // (Out of sight only a moment: the word is there to be read.)
        let bob: Double = 0.30 * bump(t - max(0.95, D - 1.0), 0.40)
        let peek: Double = -1.06 * ss5((t - 0.52) / 0.32) + bob
        let back: Double = ss5((t - (D - 0.50)) / 0.40)
        return (up + (down + peek) * (1 - back)) * A
    }

    /// Rush: how far ahead of its place the word is, in ems: a breath back,
    /// then away at a dash, and the rest of its time gliding home.
    static func rushTravel(_ t: Double, duration D: Double) -> Double {
        guard t > 0, t < D else { return 0 }
        let back: Double = -0.10 * bump(t, 0.24)
        let go: Double = ss5((t - 0.10) / 0.30)
        let home: Double = ss((t - 0.40) / max(0.4, D - 0.52))
        return (back + 0.40 * go * (1 - home)) * rest(t, D, last: 0.1)
    }
    static func rushSpeed(_ t: Double, duration D: Double) -> Double {
        let dt = 1.0 / 240
        return (rushTravel(t + dt, duration: D) - rushTravel(t - dt, duration: D)) / (2 * dt)
    }
}
