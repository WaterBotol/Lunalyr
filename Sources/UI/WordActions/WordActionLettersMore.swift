import Foundation

// Ten more actions that move their letters (the owner, 25 Dec 2026: "also
// more action words"). In ems, as the rest are (`LivelyLetters`).

extension LivelyLetters {
    /// The letters of the actions of 25 Dec 2026; nil for any other.
    static func more(_ action: WordAction, letters: [LetterPlace], t: Double, D: Double, A: Double, half: Double, seed: Int, side: Double) -> [LetterPose]? {
        switch action {
        case .flutter: return letters.map { flutter($0, t: t, D: D, A: A, half: half) }
        case .pluck: return letters.map { pluck($0, t: t, D: D, A: A, half: half) }
        case .volume: return letters.map { volume($0, t: t, D: D, A: A, seed: seed) }
        case .open: return letters.map { open($0, t: t, D: D, A: A, half: half) }
        case .roll: return letters.map { roll($0, t: t, D: D, A: A, side: side) }
        case .teeter: return letters.map { teeter($0, t: t, D: D, A: A, half: half) }
        case .walk: return letters.map { walk($0, t: t, D: D, A: A, side: side) }
        case .launch: return letters.map { launch($0, t: t, D: D, A: A, seed: seed) }
        case .wake: return letters.map { wake($0, t: t, D: D, A: A, seed: seed) }
        case .ring: return letters.map { ring($0, t: t, D: D, A: A) }
        default: return nil
        }
    }

    /// Flutter: its two halves are wings, hinged down the middle: a few quick
    /// beats, a glide, and again, and it is lifted by them.
    static func flutter(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double) -> LetterPose {
        let up: Double = L.ss5(t / 0.55) * (1 - L.ss5((t - (D - 0.75)) / 0.70))
        let beats: Double = 0.30 + 0.70 * L.ss((sin(2 * .pi * 0.62 * t + 0.9) + 0.55) / 1.1)
        let most: Double = min(1.08, (1.5 / half).squareRoot())
        let wing: Double = most * A * up * beats * (0.5 - 0.5 * cos(2 * .pi * 3.0 * t)), out: Double = letter.x / half
        var pose = LetterPose()
        pose.middle = true
        pose.dx = letter.x * (cos(wing) - 1) + 0.09 * A * up * sin(2 * .pi * 0.55 * t)
        pose.sx = cos(wing)
        // The tips come towards the eye.
        pose.sy = 1 + 0.24 * sin(wing) * abs(out)
        pose.dy = -A * up * (0.24 + 0.07 * sin(2 * .pi * 0.8 * t)) - 0.16 * sin(wing) * abs(out)
        pose.turn = out * 9 * sin(wing)
        pose.height = 0.26 * A * up
        return pose
    }

    /// Pluck: the word is a string held at both ends: pulled up near one, let
    /// go, and it rings, a blur of itself, until it is still.
    static func pluck(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double) -> LetterPose {
        // Where along the string (its ends are a little past the word's).
        let at: Double = (letter.x + half + 0.25) / (2 * half + 0.5), pull = 0.20
        let bent: Double = at < 0.34 ? at / 0.34 : (1 - at) / 0.66
        let first: Double = sin(.pi * at), second: Double = sin(2 * .pi * at)
        var pose = LetterPose()
        pose.middle = true
        let v: Double = t - pull, left: Double = exp(-2.6 * max(0, v) / max(1, D - 1)) * (1 - L.ss5((t - (D - 0.40)) / 0.38))
        let taken: Double = L.ss5(t / pull) * (1 - L.ss(v / 0.07))
        let rings: Double = v > 0 ? L.ss(v / 0.05) * left * (first * cos(2 * .pi * 5.4 * v) + 0.22 * second * cos(2 * .pi * 10.4 * v)) : 0
        pose.dy = -A * (0.20 * (0.5 * bent + 0.5 * first) * taken + 0.20 * rings)
        pose.blurY = v > 0 ? 0.16 * A * first * left * L.ss(v / 0.06) : 0
        return pose
    }

    /// Volume: each letter is a level: it jumps with the sound and falls
    /// back slower, every one to a tune of its own.
    static func volume(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let on: Double = L.ss5(t / 0.22) * (1 - L.ss5((t - (D - 0.42)) / 0.40)), beat = 0.24
        let now = Int(t / beat)
        var level = 0.0
        for n in max(0, now - 5)...max(0, now) {
            let age: Double = t - Double(n) * beat, r: Double = L.rnd(seed + letter.index * 7, n + 1, 171)
            // On the beat they all go up; between, one here and one there.
            let high: Double = n % 2 == 0 ? 0.18 + 0.82 * r : r * r
            level = max(level, high * L.ss5(age / 0.27) * exp(-3.4 * max(0, age - 0.18)))
        }
        var pose = LetterPose()
        pose.sy = 1 + A * on * (0.88 * level - 0.17)
        pose.sx = 1 - 0.05 * A * on * level
        return pose
    }

    /// Open: a pair of doors, hung at the word's two ends: they swing towards
    /// the eye, stand open, and shut.
    static func open(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double) -> LetterPose {
        let leaf: Double = letter.x < 0 ? -1 : 1, from: Double = half - abs(letter.x)
        let wide: Double = max(0, L.spring(t - 0.02, peak: 0.58, overshoot: 0.05) - L.ss5((t - (D - 0.72)) / 0.62)) * L.rest(t, D, last: 0.10)
        let angle: Double = 0.98 * A * wide
        var pose = LetterPose()
        pose.middle = true
        pose.dx = leaf * from * (1 - cos(angle))
        pose.sx = cos(angle)
        pose.sy = 1 + 0.30 * sin(angle) * from / half
        pose.turn = leaf * 3 * sin(angle)
        pose.depth = from
        return pose
    }

    /// Roll: the letters roll off along the line like dice, corner over
    /// corner, one behind the other, and roll back.
    static func roll(_ letter: LetterPlace, t: Double, D: Double, A: Double, side: Double) -> LetterPose {
        let long = 0.82, lag = 0.15
        // The one in front goes first, and comes back last.
        let away: Double = L.ss5((t - 0.02 - lag * (1 - letter.along)) / long), home: Double = L.ss5((t - (D - 1.00) - lag * letter.along) / long)
        let over: Double = away - home, angle: Double = 2 * .pi * over
        var pose = LetterPose()
        pose.middle = true
        pose.turn = side * 360 * over
        pose.dx = side * 0.42 * A * over
        pose.dy = -0.11 * pow(sin(2 * angle), 2)
        return pose
    }

    /// Teeter: a plank on its middle: it tips one way, too far the other, and
    /// the letters slide down whichever way is low.
    static func teeter(_ letter: LetterPlace, t: Double, D: Double, A: Double, half: Double) -> LetterPose {
        let most: Double = min(12.0 * .pi / 180, 0.40 / half)
        func tip(_ t: Double) -> Double {
            let on: Double = L.ss5(t / 0.5) * (1 - L.ss5((t - (D - 0.70)) / 0.64))
            return on * (sin(2 * .pi * 0.72 * t) + 0.30 * sin(2 * .pi * 1.65 * t + 0.8)) / 1.15
        }
        let angle: Double = most * A * tip(t), slid: Double = tip(t - 0.12)
        var pose = LetterPose()
        pose.dx = letter.x * (cos(angle) - 1) + 0.13 * A * slid
        pose.dy = letter.x * sin(angle)
        pose.turn = angle * 180 / .pi + 5 * A * tip(t)
        return pose
    }

    /// Walk: left, right, left: every other letter lifts and sets down
    /// ahead, and the word goes along its line on them and comes back.
    static func walk(_ letter: LetterPlace, t: Double, D: Double, A: Double, side: Double) -> LetterPose {
        let on: Double = L.ss5(t / 0.30) * (1 - L.ss5((t - (D - 0.36)) / 0.33)), foot: Double = letter.index % 2 == 0 ? 0 : .pi
        let step: Double = sin(2 * .pi * 1.9 * t + foot)
        var pose = LetterPose()
        pose.dx = side * A * (0.27 * L.ss5(t / (D * 0.50)) * (1 - L.ss5((t - D * 0.52) / (D * 0.44))) + 0.035 * on * step)
        pose.dy = -0.19 * A * on * pow(max(0, step), 1.5)
        pose.turn = side * 8 * A * on * cos(2 * .pi * 1.9 * t + foot)
        return pose
    }

    /// Launch: it shakes on the pad, sinks on its heels, and is gone straight
    /// up; it comes down again slowly, swaying, as under a parachute.
    static func launch(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let off = 0.48, u: Double = t - off
        let shakes: Double = L.ss(t / 0.30) * (1 - L.ss5((u - 0.10) / 0.25))
        var pose = LetterPose()
        pose.blurX = 0.030 * A * shakes
        pose.dx = 0.022 * A * shakes * sin(2 * .pi * 11 * t + Double(letter.index) * 2.2)
        pose.sy = 1 - 0.12 * A * L.bump(t - 0.10, 0.62)
        let gone = off + 0.66, down: Double = L.easeOutSine((t - gone - 0.06) / (D - gone - 0.16))
        if t < gone {
            let up: Double = u > 0 ? 3.4 * u * u : 0
            pose.dy = -up * min(1, A * 1.4)
            pose.blurY = min(0.17, 0.5 * max(0, u))
            pose.opacity = 1 - L.ss((up - 0.55) / 0.85)
            pose.height = 0.2 * L.ss(up)
        } else {
            let high: Double = 1 - down
            pose.dy = -1.0 * high * min(1, A * 1.4)
            pose.dx = 0.15 * A * sin(2 * .pi * 0.62 * (t - gone)) * high
            pose.turn = 9 * A * cos(2 * .pi * 0.62 * (t - gone)) * high * L.ss(down / 0.12)
            pose.opacity = L.ss(down / 0.22)
            pose.height = 0.3 * high * L.ss(down / 0.12)
        }
        return pose
    }

    /// Wake: the letters loll, half asleep; then, one here and one there,
    /// they are bolt upright, and have a stretch.
    static func wake(_ letter: LetterPlace, t: Double, D: Double, A: Double, seed: Int) -> LetterPose {
        let r = { (n: Int) in L.rnd(seed, letter.index + 1, 180 + n) }
        let up: Double = 0.56 + 0.24 * r(1), way: Double = letter.index % 2 == 0 ? -1 : 1
        let asleep: Double = L.ss5(t / 0.42) * (1 - L.spring(t - up, peak: 0.17, overshoot: 0.24)) * (1 - L.ss5((t - (D - 0.24)) / 0.22))
        var pose = LetterPose()
        pose.turn = way * (24 + 14 * r(2)) * A * asleep
        pose.sy = 1 - 0.24 * A * asleep + 0.24 * A * L.bump(t - up - 0.16, 0.66)
        pose.sx = 1 - 0.07 * A * L.bump(t - up - 0.16, 0.66)
        return pose
    }

    /// Ring: two short bursts, a rest, and two more, as a telephone on a table.
    static func ring(_ letter: LetterPlace, t: Double, D: Double, A: Double) -> LetterPose {
        func burst(_ u: Double) -> Double { L.ss(u / 0.05) * (1 - L.ss((u - 0.27) / 0.08)) }
        var on = 0.0, at = 0.02
        while at < D - 0.36 { on += burst(t - at) + (at + 0.78 < D ? burst(t - at - 0.42) : 0); at += 1.10 }
        let phase: Double = 2 * .pi * 11 * t + letter.x * 1.3
        var pose = LetterPose()
        pose.middle = true
        pose.turn = 6.5 * A * on * sin(phase)
        pose.dx = 0.030 * A * on * sin(phase + 0.6)
        pose.dy = -0.045 * A * on + 0.022 * A * on * sin(phase * 1.0 + 2)
        pose.blurX = 0.030 * A * on
        return pose
    }
}
