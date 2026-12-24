import SwiftUI

// MARK: - Action words: the motion
//
// Redone 23 Dec 2026: the word does what it says with its own ink, and
// nothing is drawn beside it (no sparkles, flakes, dust or halos). Three parts:
// - its letters move one by one (`LivelyLetters`, WordActionLetters.swift),
//   placed by a `TextRenderer` (`LivelyGlyphRenderer`, macOS 15 and later);
// - or its ink behaves as a material does (`LivelyMaterial`,
//   WordActionMaterial.swift and WordActions.metal);
// - and the word as a whole, with whatever card it is on, takes a pose
//   (`LivelyPose`): all of it before macOS 15, and for a word on a card,
//   which falls or hops as a card does.
// The first two reach the layout's own word `Text` through the environment
// (`lyricLivelyGlyphs`, `livelyLetters()`).
//
// Every effect is identity before the onset and from `duration` on. The
// duration grows with how long the word is held; a quickly sung word plays
// the same motion faster (`LivelyAction.pace`), so it ends about 0.5-0.9 s
// after the word instead of up to ~2 s after it. The strength ("Action word
// strength": Subtle, Middle, Wild) and the hold scale the size of every motion
// (`LivelyAction.intensity`). Under Reduce Motion a word only glows
// (`LivelyAction.reduceMotionCue`).

/// "Action word strength".
enum ActionWordStrength: String, CaseIterable, Identifiable {
    case subtle, middle, wild
    var id: String { rawValue }
    var title: String {
        switch self {
        case .subtle: return "Subtle"
        case .middle: return "Middle"
        case .wild: return "Wild"
        }
    }
    /// The motion's amount, 0...1.
    var amount: Double {
        switch self {
        case .subtle: return LivelyAction.subtle
        case .middle: return LivelyAction.middle
        case .wild: return LivelyAction.wild
        }
    }
}

private struct ActionStrengthKey: EnvironmentKey { static let defaultValue = LivelyAction.defaultAmount }
private struct EdgeTranslationKey: EnvironmentKey { static let defaultValue: VerticalEdge? = nil }
private struct LineExitKey: EnvironmentKey { static let defaultValue = Double.infinity }
private struct LivelyGlyphsKey: EnvironmentKey { static let defaultValue: LivelyGlyphs? = nil }
private struct LivelyParticlesKey: EnvironmentKey { static let defaultValue = true }
private struct ActionOnCardKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// When the line a word belongs to starts to leave: an action still
    /// moving then settles as the line goes (`WordActionEffect`).
    var lyricLineExit: Double {
        get { self[LineExitKey.self] }
        set { self[LineExitKey.self] = newValue }
    }
    /// The screen edge a line's translation sits at ("Top" or "Bottom of the
    /// screen"), for Echo to quiet its repeats on that side.
    var lyricEdgeTranslation: VerticalEdge? {
        get { self[EdgeTranslationKey.self] }
        set { self[EdgeTranslationKey.self] = newValue }
    }
    /// "Action word strength" as an amount, 0...1 (set once at the lyric
    /// layer's root; Wild by default).
    var lyricActionStrength: Double {
        get { self[ActionStrengthKey.self] }
        set { self[ActionStrengthKey.self] = newValue }
    }
    /// The per-letter part of an action in progress, for the word's `Text`.
    var lyricLivelyGlyphs: LivelyGlyphs? {
        get { self[LivelyGlyphsKey.self] }
        set { self[LivelyGlyphsKey.self] = newValue }
    }
    /// False on a copy of the word (a tile's overlay), so particles are drawn once.
    var lyricLivelyParticles: Bool {
        get { self[LivelyParticlesKey.self] }
        set { self[LivelyParticlesKey.self] = newValue }
    }
    /// True while the word sits on a card of its own (a Cutout label, a
    /// "Cutout · Highlight" tile): Dark then leaves the card clean, its ink
    /// and dimming kept behind it. Set by the layout, outside `wordAction`.
    var lyricActionOnCard: Bool {
        get { self[ActionOnCardKey.self] }
        set { self[ActionOnCardKey.self] = newValue }
    }
}

enum LivelyAction {
    /// Wild.
    static let defaultAmount = 1.0
    static let subtle = 0.2, middle = 0.5, wild = 1.0
    /// A chorus repeat moves at this share of the strength (`WordAccent.gentle`).
    static let gentleShare = 0.35

    /// 0...1: the amount, scaled from 0.6× for a quickly sung word up to 1×
    /// for one held 1.2 s or longer.
    static func intensity(amount: Double, hold: Double) -> Double {
        let held = 0.6 + 0.4 * Easing.smoothstep((hold - 0.25) / 0.95)
        return min(1, max(0, amount)) * held
    }

    /// How much faster an action plays for a quickly sung word, so the
    /// motion fits the time the word has (owner, 27 Nov): the same motion,
    /// sped up to about max(0.7 s, 0.35 s + 1.6 × hold). The speed-up fades
    /// out between 0.6 s and 1.1 s of hold, so a held word moves exactly as
    /// before. Capped where a rate would read badly at 60 Hz: Spin's turn
    /// (under 500 degrees a second), Burn's fire, Break's fall; Shake,
    /// Heartbeat and Glitch are already short and keep their pace.
    static func pace(_ action: WordAction, hold: Double) -> Double {
        let h = min(2.5, max(0.2, hold))
        let full = duration(action, hold: hold)
        let target = max(0.7, 0.35 + 1.6 * h)
        let cap: Double
        switch action {
        case .shake, .pulse, .glitch, .slam, .ring: cap = 1
        // (Bars, wings, a string: any faster is a flicker.)
        case .volume, .pluck: cap = 1.25
        case .flutter, .roll, .walk, .colour: cap = 1.7
        case .tick, .flip: cap = 1.7
        case .crazy, .lock: cap = 1.8
        case .shatter: cap = 1.4
        case .flicker: cap = 1.4
        case .spin: cap = 1.5
        default: cap = 2.2
        }
        let fade = 1 - Easing.smoothstep((h - 0.6) / 0.5)
        return 1 + (min(cap, max(1, full / target)) - 1) * fade
    }

    /// How long the action takes as it is played, a quick word's sooner
    /// (`pace`): after this the word is the plain word.
    static func length(_ action: WordAction, hold: Double) -> Double { duration(action, hold: hold) / pace(action, hold: hold) }

    /// Seconds from the onset; longer for a longer-held word. Every curve
    /// has come to rest (to well under a pixel) a little before this.
    static func duration(_ action: WordAction, hold rawHold: Double) -> Double {
        let h = min(2.5, max(0.2, rawHold))
        switch action {
        case .spin: return h >= 0.9 ? 2.1 : 1.75
        case .float: return max(1.7, h + 0.9)
        case .dip: return 1.9
        case .shake: return max(0.9, min(h, 1.4) + 0.5)
        case .hop: return 1.6
        case .grow: return max(1.8, h + 1.0)
        case .shrink: return max(1.2, h + 0.6)
        case .dissolve: return max(2.3, h + 1.3)
        case .flicker: return max(1.5, h + 0.7)
        case .frost: return max(2.0, h + 1.0)
        case .bleed: return max(2.4, h + 1.2)
        case .dark: return max(1.9, h + 0.8)
        case .shatter: return 1.6
        case .melt: return max(1.7, h + 0.8)
        case .echo: return max(1.8, h + 0.7)
        case .pulse: return max(1.0, h + 0.5)
        case .wave: return max(1.3, h + 0.6)
        case .sink: return max(2.2, h + 1.1)
        case .moonlight: return max(2.0, h + 1.0)
        case .rush: return max(1.3, h + 0.6)
        case .glitch: return max(0.9, min(h, 1.0) + 0.45)
        case .sparkle: return max(1.6, h + 0.8)
        case .free: return max(2.4, h + 1.2)
        case .stretch: return max(1.8, h + 0.9)
        case .hide: return max(1.9, h + 1.0)
        case .rain: return max(2.2, h + 1.1)
        case .cry: return max(2.3, h + 1.1)
        case .smoke: return max(2.4, h + 1.2)
        case .wind: return max(2.0, h + 0.9)
        case .mirror: return max(2.2, h + 1.0)
        case .woozy: return max(2.0, h + 1.0)
        case .swing: return max(2.3, h + 1.0)
        case .climb: return max(1.9, h + 0.9)
        // (As long as it is held, so that the held word's own glow keeps out of it.)
        case .slam: return max(1.0, h + 0.3)
        case .write: return max(1.6, h + 0.7)
        case .sleep: return max(2.2, h + 1.0)
        case .heavy: return max(1.8, h + 0.9)
        case .flip: return max(2.0, h + 1.3)
        case .tick: return max(1.7, h + 0.6)
        case .closer: return max(1.8, h + 0.8)
        case .breathe: return max(2.2, h + 1.0)
        case .cut: return max(1.7, h + 0.8)
        case .tear: return max(1.9, h + 0.9)
        case .stop: return max(1.7, h + 0.7)
        case .slow: return max(2.4, h + 1.2)
        case .crazy: return max(2.0, h + 0.8)
        case .lost: return max(2.2, h + 1.0)
        case .alone: return max(2.2, h + 1.0)
        case .follow: return max(1.8, h + 0.7)
        case .lock: return max(1.6, h + 0.5)
        case .flutter: return max(2.0, h + 1.0)
        case .pluck: return max(1.5, h + 0.7)
        case .volume: return max(1.3, h + 0.4)
        case .open: return max(1.9, h + 0.9)
        case .roll: return max(2.0, h + 1.0)
        case .teeter: return max(2.1, h + 0.8)
        case .walk: return max(1.9, h + 0.7)
        case .launch: return max(2.4, h + 1.0)
        case .wake: return max(1.7, h + 0.6)
        case .ring: return max(1.0, min(h, 2.0) + 0.4)
        case .blink: return max(1.5, h + 0.5)
        case .fill: return max(2.3, h + 0.9)
        case .secret: return max(2.1, h + 0.9)
        case .colour: return max(1.9, h + 0.8)
        case .search: return max(2.2, h + 0.9)
        case .fold: return max(2.0, h + 0.9)
        }
    }

    // MARK: Curves
    //
    // The motion is built from damped springs (zero speed at the start, an
    // overshoot, a settle), sin² bumps for anticipation and squash, and
    // smoothsteps: every curve is continuous in value and speed, so nothing
    // pops, snaps or freezes at its start or its end.

    static func ss(_ x: Double) -> Double { Easing.smoothstep(x) }
    static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
    /// In over `attack`, out over the last `release` of `duration`.
    static func envelope(_ t: Double, attack: Double, release: Double, duration: Double) -> Double {
        ss(t / attack) * (1 - ss((t - (duration - release)) / release))
    }
    static func easeOutBack(_ x: Double, _ s: Double) -> Double {
        let u = x - 1
        return 1 + (s + 1) * u * u * u + s * u * u
    }

    /// A damped spring let go at t = 0, from 0 towards 1, starting at rest.
    /// `peak`: seconds to its first (overshooting) peak; `overshoot`: how
    /// far past 1 that peak goes (0.1 = 10 %).
    static func spring(_ t: Double, peak: Double, overshoot: Double) -> Double {
        guard t > 0 else { return 0 }
        let l = log(max(1e-4, overshoot))
        let zeta = -l / sqrt(.pi * .pi + l * l)
        let wd = .pi / peak
        let w = wd / sqrt(1 - zeta * zeta)
        return 1 - exp(-zeta * w * t) * (cos(wd * t) + zeta * w / wd * sin(wd * t))
    }
    /// A sin² hump over [0, width]: starts and ends at rest.
    static func bump(_ t: Double, _ width: Double) -> Double {
        guard t > 0, t < width else { return 0 }
        let s = sin(.pi * t / width)
        return s * s
    }
    /// 1, falling smoothly to 0 over the last `last` seconds before `D`
    /// (by then whatever it multiplies has all but come to rest).
    static func rest(_ t: Double, _ D: Double, last: Double = 0.22) -> Double {
        1 - ss((t - (D - last)) / last)
    }
    /// Smootherstep: at rest at both ends, with no jolt (no jump in
    /// acceleration) either.
    static func ss5(_ x: Double) -> Double {
        let c = clamp01(x)
        return c * c * c * (c * (6 * c - 15) + 10)
    }
    /// A soft limit to ±`limit`.
    static func soft(_ x: Double, _ limit: Double) -> Double { limit * tanh(x / limit) }

    /// A seeded number in 0..<1.
    static func rnd(_ seed: Int, _ a: Int, _ b: Int) -> Double {
        var h = UInt64(bitPattern: Int64(seed &* 73_856_093 ^ a &* 19_349_663 ^ b &* 83_492_791))
        h ^= h >> 33; h &*= 0xff51afd7ed558ccd; h ^= h >> 33; h &*= 0xc4ceb9fe1a85ec53; h ^= h >> 33
        return Double(h % 10_000) / 10_000
    }
    /// A heartbeat's thump: a smooth swell to 1 at 70 ms and a fall
    /// (zero speed at the start, no corner at the peak).
    static func thump(_ u: Double) -> Double {
        guard u > 0 else { return 0 }
        let x = u / 0.07
        return x * x * exp(2 * (1 - x))
    }
}

/// The whole-word part of one frame. Travel in ems, angles in degrees.
struct LivelyPose: Equatable {
    var dx = 0.0, dy = 0.0
    /// About the upright axis, drawn as a real turn in perspective
    /// (the back of the word reads the right way round).
    var turn = 0.0
    /// In the plane.
    var tilt = 0.0
    var sx = 1.0, sy = 1.0
    /// Scale anchor: 0 the top, 0.5 centre, 1 the foot.
    var anchorY = 0.5
    var opacity = 1.0
    // Reduce Motion's cue only.
    var glow = 0.0
    /// A wide soft bloom, 0...1.
    var bloom = 0.0
    var warm = 0.0, cool = 0.0, red = 0.0
    /// 0...1: the whole word (and its label) darkened.
    var dim = 0.0

    static let identity = LivelyPose()

    var multiply: Color {
        Color(red: (1 - 0.35 * cool) * (1 - dim), green: max(0, 1 - 0.25 * warm - 0.12 * cool - 0.6 * red) * (1 - dim),
              blue: max(0, 1 - 0.55 * warm - 0.55 * red) * (1 - dim))
    }

    /// The turn as drawn: past edge-on the word shows its back, which reads
    /// the right way round (the flip happens while it is a sliver).
    var shownTurn: Double {
        let a = turn.truncatingRemainder(dividingBy: 360)
        return cos(a * .pi / 180) < 0 ? a + 180 : a
    }

    /// `steady`: the intensity before the line's settle (Spin's turns).
    /// `lettersMove`: its letters move one by one, so the word as a whole
    /// does only what they leave to it.
    // swiftlint:disable:next cyclomatic_complexity
    static func make(_ action: WordAction, t: Double, duration D: Double, intensity A: Double, hold: Double,
                     steady: Double? = nil, rightToLeft: Bool = false, lettersMove: Bool = false) -> LivelyPose {
        guard t > 0, t < D else { return .identity }
        typealias L = LivelyAction
        var pose = LivelyPose()
        switch action {
        case .grow, .shrink, .pulse, .stretch, .heavy:
            let size = L.wordSize(action, t: t, duration: D, intensity: A, hold: hold)
            pose.sx = size.x
            pose.sy = size.y
            // Grow from the root; the others about the middle.
            pose.anchorY = action == .grow || action == .heavy ? 1 : 0.5
        case .hide:
            pose.dy = L.hideDepth(t, duration: D, intensity: A)
        case .rush:
            pose.dx = (rightToLeft ? -1 : 1) * A * L.rushTravel(t, duration: D)
        case _ where lettersMove:
            break
        case .spin:
            pose.turn = L.spinAngle(t, hold: hold, duration: D, steady: steady ?? A)
        case .float:
            let one = LivelyLetters.float(whole, t: t, D: D, A: A, seed: 11)
            pose.dx = one.dx; pose.dy = one.dy; pose.tilt = one.turn * 0.35; pose.sx = one.sx; pose.sy = one.sy
        case .dip:
            // A card falls as one, and lies a little crooked.
            let one = LivelyLetters.fall(whole, t: t, D: D, A: A, seed: 11)
            pose.dy = one.dy; pose.tilt = one.turn * 0.4; pose.sx = one.sx; pose.sy = one.sy; pose.anchorY = 1
        case .shake:
            let one = LivelyLetters.shake(whole, t: t, D: D, A: A, seed: 11)
            pose.dx = one.dx; pose.dy = one.dy; pose.tilt = one.turn * 0.5
        case .hop:
            let jump = L.hop(t, A: A)
            pose.dy = -jump.up; pose.sy = jump.sy; pose.sx = 1 - 0.6 * (jump.sy - 1); pose.anchorY = 1
        case .wave:
            let one = LivelyLetters.wave(whole, t: t, D: D, A: A)
            pose.dx = one.dx; pose.dy = one.dy; pose.tilt = one.turn * 0.4
        case .free:
            let up: Double = L.ss5(t / 0.9) * (1 - L.ss5((t - (D - 0.8)) / 0.7))
            pose.dy = -0.35 * A * up; pose.dx = (rightToLeft ? -1 : 1) * 0.3 * A * up
            pose.tilt = (rightToLeft ? 1 : -1) * 5 * A * up
        case .swing, .climb, .slam, .sleep, .flip, .tick, .breathe, .stop, .crazy, .lost, .alone, .follow, .lock,
             .flutter, .pluck, .volume, .open, .roll, .teeter, .walk, .launch, .wake, .ring:
            let one = LivelyLetters.poses(action, t: t, duration: D, intensity: A, hold: hold, steady: A, letters: [whole],
                                          seed: 11, rightToLeft: rightToLeft)[0]
            pose.dx = one.dx; pose.dy = one.dy; pose.sx = one.sx; pose.sy = one.sy; pose.opacity = one.opacity
            // (A card rocks along: it does not turn over.)
            pose.tilt = action == .roll ? 20 * sin(one.turn * .pi / 180) : one.turn * (action == .swing || action == .teeter ? 0.8 : 0.45); pose.anchorY = one.middle ? 0.5 : 1
        default:
            // The materials: the word stays where it is.
            break
        }
        return pose
    }

    /// The word as one letter, for the actions that move letters.
    static let whole = LetterPlace(x: 0, width: 1, along: 0, index: 0)
}

extension WordAction {
    /// On a card of its own, the card does it, not the letters: they would
    /// leave it, dark on a dark stage.
    var cardMovesWhole: Bool {
        switch self {
        case .spin, .float, .dip, .hop, .shake, .wave, .swing, .slam, .flip, .tick, .stop, .follow, .lock, .roll, .teeter, .walk, .launch, .ring: return true
        default: return false
        }
    }
}

extension LivelyAction {
    /// Reduce Motion's cue for an action: only a glow, a wide soft bloom and
    /// an ink tint, rising over the first fifth and fading over the last
    /// half of `duration`; nothing moves, scales, turns or flashes. The
    /// actions of 23 Nov each have a cue of their own (until 27 Nov
    /// Moonlight read as Freeze, and Rush, Glitch, Free
    /// and Stretch as the plain glow): Moonlight a cool
    /// halo, Sparkle a bright warm glint, Rush a quick early glow, Glitch
    /// a magenta-cyan cast, Free a wide pale halo, Stretch a long slow glow.
    static func reduceMotionCue(_ action: WordAction, elapsed: Double, duration: Double,
                                gentle: Bool = false) -> LivelyPose {
        guard elapsed > 0, elapsed < duration else { return .identity }
        let p = elapsed / duration
        let share = gentle ? 0.5 : 1
        let cue = ss(p / 0.2) * (1 - ss((p - 0.5) / 0.5)) * share
        var pose = LivelyPose()
        pose.glow = 0.6 * cue
        switch action {
        case .flicker: pose.warm = 0.5 * cue
        case .frost: pose.cool = 0.5 * cue
        case .bleed: pose.red = 0.4 * cue
        case .dark: pose.dim = 0.25 * cue
        case .moonlight:
            pose.cool = 0.28 * cue
            pose.glow = 0.4 * cue
            pose.bloom = 0.45 * cue
        case .sparkle:
            pose.warm = 0.15 * cue
            pose.glow = 0.95 * cue
        case .rush:
            // Early and quick: in over the first tenth, gone by 0.6.
            let rise: Double = ss(p / 0.1)
            let fall: Double = 1 - ss((p - 0.2) / 0.4)
            let quick: Double = rise * fall * share
            pose.glow = 0.75 * quick
            pose.warm = 0.12 * quick
        case .glitch:
            pose.cool = 0.3 * cue
            pose.red = 0.22 * cue
            pose.glow = 0.35 * cue
        case .free:
            pose.glow = 0.35 * cue
            pose.bloom = 0.5 * cue
        case .stretch:
            // Slow: in over the first 40 %, held, out over the last third.
            let rise: Double = ss(p / 0.4)
            let fall: Double = 1 - ss((p - 0.67) / 0.33)
            let slow: Double = rise * fall * share
            pose.glow = 0.5 * slow
            pose.bloom = 0.2 * slow
        default: break
        }
        return pose
    }
}

/// What the word's `Text` needs to draw an action's letters or its ink.
struct LivelyGlyphs: Equatable {
    var action: WordAction
    /// Seconds since the onset.
    var t: Double
    var duration: Double
    var intensity: Double
    var hold: Double
    /// The word's type size.
    var size: CGFloat
    var seed: Int
    /// The intensity before the line's settle (Spin's turns), if it differs.
    var steadyIntensity: Double? = nil
    /// The word reads right to left.
    var rightToLeft = false
    /// Its letters move one by one.
    var lettersMove = false
    /// It is drawn letter by letter, whether they move or, on a card, its
    /// card does: a card comes and goes while the word stands there.
    var lettersDrawn = false
    /// How its ink behaves, for an action that is a material.
    var material: LivelyMaterial? = nil
    /// The lyrics are ink on paper.
    var paper = false
}

/// The lively style around a word: the whole-word pose, and the part of its
/// letters or its ink handed to the word's `Text` through the environment.
struct LivelyActionEffect: ViewModifier {
    let action: WordAction
    let elapsed: Double
    let hold: Double
    let amount: Double
    let size: CGFloat
    var glow: Color = .white
    let reduceMotion: Bool
    /// A chorus repeat: under Reduce Motion its glow is fainter too.
    var gentle = false
    /// `amount` before the settle (Spin keeps the turns it started with).
    var steadyAmount: Double? = nil
    /// The word reads right to left (Rush dashes that way).
    var rightToLeft = false
    /// Which word this is: no two fall, burn or break alike.
    var seed = 11
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricActionOnCard) private var onCard
    @Environment(\.lyricActionOnPaper) private var paper

    func body(content: Content) -> some View {
        let duration = LivelyAction.duration(action, hold: hold)
        // A quick word plays the same motion faster (`pace`): every curve
        // below runs on this sped-up clock, against the unchanged `duration`.
        let elapsed = self.elapsed * LivelyAction.pace(action, hold: hold)
        let active = elapsed > 0 && elapsed < duration
        let letters = LivelyGlyphHook.lettersCanMove && action.movesLetters && !(onCard && action.cardMovesWhole)
        // (Drawn as in its action before and after it too, letter by letter
        // or through its shader, at rest: type drawn plainly is set to the
        // pixels its own way, and the word hopped by up to a pixel as its
        // action ended. Hide only moves, and is cut off at its line.)
        if !active && (reduceMotion || action == .hide) {
            content
        } else if reduceMotion {
            // Reduce Motion: a glow in the word's own ink (warmer, cooler
            // or redder for the colour actions); nothing moves, scales,
            // turns or fades.
            let cue = LivelyAction.reduceMotionCue(action, elapsed: elapsed, duration: duration, gentle: gentle)
            content
                .colorMultiply(cue.multiply)
                .shadow(color: glow.opacity(min(0.9, 0.75 * cue.glow)), radius: max(1, size * 0.22 * CGFloat(cue.glow)))
                .shadow(color: glow.opacity(0.55 * cue.bloom), radius: max(1, size * 0.8 * CGFloat(cue.bloom)))
        } else {
            let intensity = LivelyAction.intensity(amount: amount, hold: hold)
            let steady = steadyAmount.map { LivelyAction.intensity(amount: $0, hold: hold) }
            let elapsed = active ? elapsed : 0
            let pose = LivelyPose.make(action, t: elapsed, duration: duration, intensity: intensity, hold: hold,
                                       steady: steady, rightToLeft: rightToLeft, lettersMove: letters)
            let glyphs = LivelyGlyphs(action: action, t: elapsed, duration: duration, intensity: intensity, hold: hold,
                                      size: size, seed: seed, steadyIntensity: steady, rightToLeft: rightToLeft,
                                      lettersMove: letters, lettersDrawn: LivelyGlyphHook.lettersCanMove && action.movesLetters,
                                      material: .make(action, t: elapsed, duration: duration, intensity: intensity, hold: hold,
                                                      paper: paper, darkText: onCard ? 1 : ink.dark, rightToLeft: rightToLeft),
                                      paper: paper)
            content
                .environment(\.lyricLivelyGlyphs, glyphs)
                .scaleEffect(x: CGFloat(pose.sx), y: CGFloat(pose.sy), anchor: UnitPoint(x: 0.5, y: pose.anchorY))
                .modifier(LivelyTurn(degrees: action == .spin && !letters ? pose.shownTurn : nil, room: size))
                .rotationEffect(.degrees(pose.tilt), anchor: UnitPoint(x: 0.5, y: pose.anchorY))
                .offset(x: CGFloat(pose.dx) * size, y: CGFloat(pose.dy) * size)
                .modifier(LivelyDuck(hides: action == .hide, depth: pose.dy, size: size))
                .opacity(pose.opacity)
        }
    }
}

/// A real turn about the upright axis, in perspective.
struct LivelyTurn: ViewModifier {
    /// Nil: no turn.
    let degrees: Double?
    let room: CGFloat

    func body(content: Content) -> some View {
        if let degrees {
            content.rotation3DEffect(.degrees(degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        } else {
            content
        }
    }
}


/// A held word's own letter swell (`HeldWordText`: Scattered, Constellation
/// and Echo): each letter grows about its foot, lights and glows as the
/// sweep reaches it. A text renderer on the word's `Text` takes over from
/// the layout's, so while an action draws the letters it draws this too;
/// without it the word lost its swell (up to 5 %) for the action and grew
/// back in one frame as the action ended (27 Nov audit, finding 8).
struct LivelyHeldSwell: Equatable {
    /// How far the sweep is through the word, 0...1.
    var progress: Double
    /// How far the held swell has grown, 0...1.
    var sustain: Double
    var glow: Double
    var rightToLeft: Bool
    var glowColour: Color
    /// The opacity of a letter the sweep has not reached.
    var dim: Double
    /// A lit letter's growth at full `sustain` (`HeldWordText.glyphScale`).
    var scale: CGFloat

    /// One letter's swell, light and glow, applied to `context` before it
    /// is drawn: `along` is its centre across the word (0 the left edge),
    /// `count` the word's letters, `baseline` its foot.
    func apply(along: Double, count: Int, rect: CGRect, baseline: CGFloat, to context: inout GraphicsContext) {
        let reading: Double = rightToLeft ? 1 - along : along
        let lit: Double = Easing.smoothstep((progress - reading) * Double(count) + 0.5)
        let grown = 1 + scale * CGFloat(lit * sustain)
        // About its own foot on the baseline.
        context.translateBy(x: rect.midX, y: baseline)
        context.scaleBy(x: grown, y: grown)
        context.translateBy(x: -rect.midX, y: -baseline)
        if glow * lit > 0.01 {
            context.addFilter(.shadow(color: glowColour.opacity(0.55 * glow * lit), radius: 6 + 18 * glow * lit))
        }
        context.opacity *= dim + (1 - dim) * lit
    }
}

/// Applies an action in progress to a word's `Text`: its letters' places, or
/// its ink's shader.
struct LivelyGlyphHook: ViewModifier {
    /// Whether this layer draws Echo's repeats (the first layer of the word).
    var particles = true
    /// For a word set as one `Text` per letter: this letter's place.
    var slot: LivelyLetterSlot? = nil
    /// The layout's own letter swell this layer draws with (a held word).
    var held: LivelyHeldSwell? = nil
    /// A sung layer: how far the sweep is through the word, for an entrance.
    var sweep: Double? = nil
    @Environment(\.lyricEntrance) private var entrance
    @Environment(\.lyricVoice) private var voice
    @Environment(\.lyricStageLetters) private var stage
    @Environment(\.lyricLivelyGlyphs) private var glyphs
    @Environment(\.lyricLivelyParticles) private var particlesAllowed
    /// For the opt-in renders only: draw as macOS 14 does (whole word only).
    nonisolated(unsafe) static var disabledForPreview = false
    /// How much of a layout's own glow round a held word is left under an
    /// action: none, eased away and back, so the action's letters are seen
    /// as they are.
    static func glowShare(_ glyphs: LivelyGlyphs?) -> Double {
        guard let glyphs else { return 1 }
        return 1 - LivelyAction.envelope(glyphs.t, attack: 0.22, release: 0.3, duration: glyphs.duration)
    }
    /// Letters can be drawn one by one here.
    static var lettersCanMove: Bool {
        if #available(macOS 15.0, *) { return !disabledForPreview }
        return false
    }

    func body(content: Content) -> some View {
        if let glyphs, let material = glyphs.material {
            // (A held word's swell stays with the layout's own renderer.)
            content.modifier(LivelyMaterialEffect(material: material, time: glyphs.t, intensity: glyphs.intensity, size: glyphs.size,
                                                  paper: glyphs.paper, seed: glyphs.seed, backwards: glyphs.rightToLeft))
        } else if #available(macOS 15.0, *), let glyphs, glyphs.lettersDrawn || glyphs.lettersMove {
            content.textRenderer(LivelyGlyphRenderer(state: glyphs, particles: particles && particlesAllowed, slot: slot,
                                                     frame: LivelyGlyphFrame(), held: held))
        } else if #available(macOS 15.0, *), glyphs == nil, let entrance {
            content.textRenderer(LetterEntranceRenderer(entrance: entrance, held: held, sweep: sweep, voice: voice, stage: stage))
        } else if #available(macOS 15.0, *), glyphs == nil, let voice {
            content.textRenderer(LetterVoiceRenderer(voice: voice, held: held))
        } else {
            content
        }
    }
}

/// A letter of a word set one `Text` per letter (Mosaic's letter-by-letter
/// words): its index in the word and the word's letter count, so each
/// letter moves as that letter of the word, over its estimated extent.
struct LivelyLetterSlot: Equatable {
    var index: Int
    var count: Int
}

/// Marks text an action word's letters leave alone (a symbol set inline
/// after the word): drawn in place, and not counted as a letter.
@available(macOS 15.0, *)
struct LivelyStill: TextAttribute {}

extension Text {
    /// This text stays still under an action word's per-letter pass.
    func livelyStill() -> Text {
        if #available(macOS 15.0, *) { return customAttribute(LivelyStill()) }
        return self
    }
}

extension View {
    /// Lets an action in progress move this word's letters (macOS 15+);
    /// `particles` on only one layer of a word drawn in several. `held`: the
    /// layout's own letter swell, drawn with the action's (a held word).
    func livelyLetters(particles: Bool = true, slot: LivelyLetterSlot? = nil, held: LivelyHeldSwell? = nil, sweep: Double? = nil) -> some View {
        modifier(LivelyGlyphHook(particles: particles, slot: slot, held: held, sweep: sweep))
    }

    /// A sweep mask that, while an action moves the letters, reaches past
    /// the word on every side (sung on the leading side, unsung beyond).
    @ViewBuilder
    func livelySweepMask(progress: Double, rightToLeft: Bool, feather: Double, active: Bool, pad: CGFloat) -> some View {
        if active {
            mask {
                LyricSweepMask(progress: progress, rightToLeft: rightToLeft, feather: feather)
                    .padding(.vertical, -pad)
                    .overlay(alignment: rightToLeft ? .trailing : .leading) {
                        Color.black.frame(width: pad).padding(.vertical, -pad).offset(x: rightToLeft ? pad : -pad)
                    }
            }
        } else {
            mask(LyricSweepMask(progress: progress, rightToLeft: rightToLeft, feather: feather))
        }
    }
}

// MARK: - Letters

/// The width a word's `Text` was given, as `LivelyGlyphRenderer` last
/// learned it. Shared by the renderer's layout and drawing for one frame.
final class LivelyGlyphFrame {
    /// The size the word was last laid out at (not the drawing pass).
    var laidOut: CGSize?
    /// The frame it is drawn in, learned from the drawing pass.
    var drawn: CGSize?
}

@available(macOS 15.0, *)
struct LivelyGlyphRenderer: TextRenderer {
    var state: LivelyGlyphs
    var particles: Bool
    var slot: LivelyLetterSlot? = nil
    var frame = LivelyGlyphFrame()
    /// The layout's own letter swell, drawn under the action's.
    var held: LivelyHeldSwell? = nil

    /// The letters go the other way about: a right-to-left word. Not for a
    /// word set one `Text` per letter (`slot`, Mosaic): its letters' places
    /// are counted in reading order already.
    var readsBackwards: Bool { slot == nil && state.rightToLeft }

    /// The letters as the action reads them, in a right-to-left word: the
    /// first letter read (the rightmost) is index 0 and `along` 0. Each
    /// stays in its place in the array; only its index and `along` change.
    static func readingOrder(_ glyphs: [Glyph]) -> [Glyph] {
        var out: [Glyph] = []
        out.reserveCapacity(glyphs.count)
        let ranked: [Int] = glyphs.indices.sorted { (a: Int, b: Int) -> Bool in glyphs[a].rect.midX > glyphs[b].rect.midX }
        var rank = [Int](repeating: 0, count: glyphs.count)
        for (position, k) in ranked.enumerated() { rank[k] = position }
        for (k, g) in glyphs.enumerated() {
            let along: Double = 1 - g.along
            out.append(Glyph(slice: g.slice, rect: g.rect, baseline: g.baseline, index: rank[k], along: along))
        }
        return out
    }

    var displayPadding: EdgeInsets {
        let room = state.size * 2.2 + 20
        return EdgeInsets(top: room, leading: room, bottom: room, trailing: room)
    }

    /// SwiftUI lays a word out to fit its frame, but to draw it, lays it out
    /// again in the frame plus `displayPadding` on each side, so a word set
    /// to shrink to fit (`minimumScaleFactor`, Hinge's pages) was drawn at
    /// full size, far past its place. That drawing pass is the last one
    /// asked for before `draw`, offered the size last laid out plus the
    /// padding; `draw` scales the word back into that width.
    func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize {
        let size = text.sizeThatFits(proposal)
        let wide = displayPadding.leading + displayPadding.trailing
        if let width = proposal.width, let laidOut = frame.laidOut, abs(width - wide - laidOut.width) < 1 {
            // The drawing pass: the frame plus the padding (the height
            // offered may be none at all, as Hinge's pages offer).
            frame.drawn = laidOut
        } else {
            frame.laidOut = size
        }
        return size
    }

    /// How much to scale a one-line word to fit the width it is drawn in, or 1.
    static func fitScale(lineWidth: CGFloat, lines: Int, frame: CGFloat?) -> CGFloat {
        guard lines == 1, let frame, frame > 0, lineWidth > frame + 0.5 else { return 1 }
        return frame / lineWidth
    }

    struct Glyph {
        let slice: Text.Layout.RunSlice
        let rect: CGRect
        let baseline: CGFloat
        let index: Int
        let along: Double
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let lines = Array(layout)
        let bounds = lines.map(\.typographicBounds.rect).reduce(CGRect.null) { $0.union($1) }
        let fit = Self.fitScale(lineWidth: bounds.isNull ? 0 : bounds.width, lines: lines.count, frame: frame.drawn?.width)
        if fit < 1 {
            // Into the frame where the layout set the line box (not always
            // at the origin: a face with a tall ascender sets it lower):
            // from its leading edge, centred in the frame's height.
            let height = frame.drawn?.height ?? bounds.height * fit
            context.translateBy(x: bounds.minX, y: bounds.minY + height / 2)
            context.scaleBy(x: fit, y: fit)
            context.translateBy(x: -bounds.minX, y: -bounds.midY)
        }
        var glyphs: [Glyph] = []
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity
        var index = 0
        var still: [Text.Layout.Run] = []
        for line in layout {
            for run in line {
                if run[LivelyStill.self] != nil { still.append(run); continue }
                for slice in run {
                    let bounds = slice.typographicBounds
                    let rect = bounds.rect
                    minX = min(minX, rect.minX); maxX = max(maxX, rect.maxX)
                    glyphs.append(Glyph(slice: slice, rect: rect, baseline: bounds.origin.y, index: index, along: 0))
                    index += 1
                }
            }
        }
        guard !glyphs.isEmpty, maxX > minX else {
            for line in layout { context.draw(line) }
            return
        }
        for run in still { context.draw(run) }
        var width = maxX - minX
        var count = glyphs.count
        if let slot, slot.count > 0 {
            // One letter of a word set letter by letter: placed as that
            // letter of the word, which is estimated from its own width.
            let place = Double(slot.index)
            glyphs = glyphs.enumerated().map { k, g in
                Glyph(slice: g.slice, rect: g.rect, baseline: g.baseline, index: slot.index + k,
                      along: slot.count > 1 ? min(1, (place + Double(k)) / Double(slot.count - 1)) : 0.5)
            }
            minX -= width * CGFloat(slot.index)
            width *= CGFloat(max(1, slot.count))
            count = slot.count
        } else {
            glyphs = glyphs.map {
                Glyph(slice: $0.slice, rect: $0.rect, baseline: $0.baseline, index: $0.index,
                      along: Double(($0.rect.midX - minX) / width))
            }
        }
        let em: CGFloat = max(1, state.size)
        let middle: CGFloat = minX + width / 2
        let reading: [Glyph] = readsBackwards ? Self.readingOrder(glyphs) : glyphs
        var places: [LetterPlace] = reading.map {
            LetterPlace(x: Double(($0.rect.midX - middle) / em), width: Double($0.rect.width / em), along: $0.along, index: $0.index)
        }
        var first = 0
        if let slot, slot.count > 0, let one = glyphs.first {
            // The whole word, as its one letter here has it.
            let wide = one.rect.width
            first = min(slot.index, slot.count - 1)
            places = (0..<slot.count).map { k in
                LetterPlace(x: (Double(k) + 0.5 - Double(slot.count) / 2) * Double(wide / em), width: Double(wide / em),
                            along: slot.count > 1 ? Double(k) / Double(slot.count - 1) : 0.5, index: k)
            }
        }
        let poses = !state.lettersMove ? [] : LivelyLetters.poses(state.action, t: state.t, duration: state.duration, intensity: state.intensity, hold: state.hold,
                                        steady: state.steadyIntensity ?? state.intensity, letters: places, seed: state.seed,
                                        rightToLeft: state.rightToLeft, paper: state.paper)
        let posed: [(glyph: Glyph, pose: LetterPose)] = glyphs.enumerated().map { k, glyph in
            (glyph, poses.indices.contains(first + k) ? poses[first + k] : .still)
        }
        if state.action == .echo, particles {
            let calls = LivelyLetters.echoes(t: state.t, duration: state.duration, intensity: state.intensity)
            if calls.contains(where: { $0.opacity > 0.002 }) {
                context.drawLayer { layer in
                    for call in calls.reversed() {
                        // Out of what is behind it first, so none shows through.
                        var cut = layer
                        cut.translateBy(x: 0, y: CGFloat(call.dy) * em)
                        var ink = cut
                        cut.blendMode = .destinationOut
                        for glyph in glyphs { cut.draw(glyph.slice, options: .disablesSubpixelQuantization) }
                        ink.opacity *= call.opacity
                        for glyph in glyphs { ink.draw(glyph.slice, options: .disablesSubpixelQuantization) }
                    }
                }
            }
        }
        // Their shadows first, on the page under all of them.
        for (glyph, pose) in posed where pose.height > 0.01 && pose.opacity > 0.01 { shadow(of: glyph, pose, em: em, in: context) }
        for (glyph, pose) in posed.sorted(by: { $0.pose.depth < $1.pose.depth }) where pose.opacity > 0.002 {
            var c = context
            if let held {
                // The held swell's dim and glow go on the letter as a whole, once.
                held.apply(along: glyph.along, count: count, rect: glyph.rect, baseline: glyph.baseline, to: &c)
            }
            c.opacity *= pose.opacity
            place(pose, glyph, em: em, in: &c)
            guard pose.blurX + pose.blurY > 0.002 else {
                c.draw(glyph.slice, options: .disablesSubpixelQuantization)
                continue
            }
            // As the eye has it while it shakes: most at the ends of its swing.
            let still = c
            for (at, much) in [(-1.0, 0.30), (-0.55, 0.26), (0.55, 0.30), (1.0, 0.36), (0.0, 0.62)] {
                var copy = still
                copy.opacity *= much
                copy.translateBy(x: CGFloat(at * pose.blurX) * em, y: CGFloat(at * pose.blurY) * em)
                copy.draw(glyph.slice, options: .disablesSubpixelQuantization)
            }
        }
    }

    /// Moves `context` to where the letter is drawn.
    private func place(_ pose: LetterPose, _ glyph: Glyph, em: CGFloat, in context: inout GraphicsContext) {
        let x = glyph.rect.midX, y = pose.middle ? glyph.baseline - em * 0.33 : glyph.baseline
        context.translateBy(x: x + CGFloat(pose.dx) * em, y: y + CGFloat(pose.dy) * em)
        context.rotate(by: .degrees(pose.turn))
        // (Edge on, a letter has no width: a hair, never nothing.)
        let across: Double = abs(pose.sx) < 0.004 ? 0.004 : pose.sx
        let tall: Double = abs(pose.sy) < 0.004 ? 0.004 : pose.sy
        context.scaleBy(x: CGFloat(across), y: CGFloat(tall))
        context.translateBy(x: -x, y: -y)
    }

    /// The letter's shadow on the page under it: further off, softer and
    /// fainter the higher it is.
    private func shadow(of glyph: Glyph, _ pose: LetterPose, em: CGFloat, in context: GraphicsContext) {
        var c = context
        let high = CGFloat(pose.height)
        c.opacity *= (state.paper ? 0.34 : 0.5) * pose.opacity * min(1, pose.height * 9) / (1 + 1.6 * pose.height)
        c.addFilter(.blur(radius: em * (0.02 + 0.13 * high)))
        c.addFilter(.colorMultiply(.black))
        var under = pose
        // On the page, a little down and to the right of straight below.
        under.dy += pose.height * 1.12
        under.dx += pose.height * 0.16
        under.sx *= 0.96
        place(under, glyph, em: em, in: &c)
        c.draw(glyph.slice, options: .disablesSubpixelQuantization)
    }
}

// MARK: - Symbol entrance

/// A word's symbol pops in rather than only fading: a springy scale-up with a little overshoot, a wobble and a rise,
/// settling still. An action word's symbol echoes its action (spinning in,
/// dripping in, frosting in, ...). Reduce Motion keeps today's fade.
/// Every spring overshoots by 10 % or less, so a small symbol settles with
/// one soft give rather than wobbling 2-4 times (20-35 % until 27 Nov);
/// Shake's shiver and Heartbeat's thumps are the designed exceptions.
struct SymbolEntrancePose: Equatable {
    var dx = 0.0, dy = 0.0
    var sx = 1.0, sy = 1.0
    var rotation = 0.0
    /// Scale anchor: 0.5 the centre, 1 the foot.
    var anchorY = 0.5
    var cool = 0.0

    static let rest = SymbolEntrancePose()
    /// Seconds after which it is at rest.
    static let duration = 1.5

    /// `elapsed` seconds after the word's onset; travel in ems of the symbol.
    static func make(_ action: WordAction?, elapsed e: Double) -> SymbolEntrancePose {
        typealias L = LivelyAction
        guard e > 0 else { return from(action) }
        guard e < duration else { return .rest }
        var p = SymbolEntrancePose()
        let pop = L.spring(e, peak: 0.26, overshoot: 0.08)
        let wobble = L.spring(e, peak: 0.3, overshoot: 0.1)
        switch action {
        case .spin:
            let turn = L.spring(e, peak: 0.45, overshoot: 0.06)
            p.rotation = -360 * (1 - turn)
            p.sx = 0.4 + 0.6 * pop; p.sy = p.sx
        case .bleed, .melt:
            // A drop falling into place: stretched as it falls, squashed as it lands.
            let fall = L.spring(e, peak: 0.3, overshoot: 0.1)
            p.dy = -0.8 * (1 - fall)
            p.sy = 1 + 0.35 * (1 - fall)
            p.sx = 1 - 0.15 * (1 - fall)
            p.anchorY = 1
        case .frost:
            // Crisp: in from a little large, settling with hardly a bounce,
            // cold as it lands.
            let set = L.spring(e, peak: 0.35, overshoot: 0.05)
            p.sx = 1.35 - 0.35 * set; p.sy = p.sx
            p.cool = 1 - L.ss5((e - 0.3) / 0.9)
        case .float, .dissolve:
            let rise = L.ss5(e / 0.8) + 0.08 * L.bump(e - 0.5, 0.8)
            p.dy = 0.7 * (1 - rise)
            p.sx = 0.75 + 0.25 * L.ss5(e / 0.6); p.sy = p.sx
        case .sink:
            let drop = L.ss5(e / 0.8) + 0.08 * L.bump(e - 0.5, 0.8)
            p.dy = -0.7 * (1 - drop)
        case .hop, .dip:
            let land = L.spring(e, peak: 0.22, overshoot: 0.1)
            p.dy = -0.9 * (1 - land)
            let squash = L.bump(e - 0.16, 0.2)
            p.sy = 1 - 0.25 * squash; p.sx = 1 + 0.18 * squash
            p.anchorY = 1
        case .shake:
            p.sx = 0.3 + 0.7 * pop; p.sy = p.sx
            p.dx = 0.12 * L.ss(e / 0.05) * exp(-5 * e) * sin(2 * .pi * 7 * e)
        case .grow:
            let big = L.spring(e, peak: 0.32, overshoot: 0.1)
            p.sx = big; p.sy = big
        case .shrink:
            let small = L.spring(e, peak: 0.3, overshoot: 0.08)
            p.sx = 1.8 - 0.8 * small; p.sy = p.sx
        case .pulse:
            let beat = 0.22 * L.thump(e - 0.35) + 0.14 * L.thump(e - 0.59)
            p.sx = 0.3 + 0.7 * pop + beat; p.sy = p.sx
        case .moonlight:
            // Rising like the moon over the line, turning a little as it comes up.
            let rise = L.ss5(e / 0.85) + 0.06 * L.bump(e - 0.55, 0.8)
            p.dy = 0.75 * (1 - rise)
            p.rotation = -40 * (1 - L.ss5(e / 1.0))
            p.sx = 0.6 + 0.4 * L.ss5(e / 0.7); p.sy = p.sx
        default:
            p.sx = 0.3 + 0.7 * pop; p.sy = p.sx
            p.rotation = -20 * (1 - wobble)
            p.dy = 0.35 * (1 - pop)
        }
        // Whatever is left of a settle eases out by the end.
        let r = L.rest(e, duration, last: 0.3)
        p.dx *= r; p.dy *= r; p.rotation *= r; p.cool *= r
        p.sx = 1 + (p.sx - 1) * r; p.sy = 1 + (p.sy - 1) * r
        return p
    }

    /// Where it starts (it is unseen there: its opacity is still 0).
    static func from(_ action: WordAction?) -> SymbolEntrancePose {
        make(action, elapsed: 1e-9)
    }
}

/// Draws a symbol's lively entrance.
struct SymbolEntranceEffect: ViewModifier {
    let action: WordAction?
    let elapsed: Double
    let size: CGFloat

    func body(content: Content) -> some View {
        let p = SymbolEntrancePose.make(action, elapsed: elapsed)
        let em = size * WordSymbolMark.scale
        content
            .colorMultiply(LivelyPose(cool: 0.9 * p.cool).multiply)
            .scaleEffect(x: CGFloat(p.sx), y: CGFloat(p.sy), anchor: UnitPoint(x: 0.5, y: p.anchorY))
            .rotationEffect(.degrees(p.rotation))
            .offset(x: CGFloat(p.dx) * em, y: CGFloat(p.dy) * em)
    }
}
