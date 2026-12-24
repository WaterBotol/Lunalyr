import SwiftUI

// MARK: - Action words whose ink is a material
//
// Burn burns, Freeze freezes, Bleed runs: each is one shader over the word's
// own letters (`WordActions.metal`), so it looks the same whatever layout set
// the word, and leaves the card a word is on clean. On paper (Book) the
// word is ink multiplied into the page, and the shaders work in ink too.

private struct ActionOnPaperKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True where the lyrics are ink on paper (Book): nothing can be lighter
    /// than the page.
    var lyricActionOnPaper: Bool {
        get { self[ActionOnPaperKey.self] }
        set { self[ActionOnPaperKey.self] = newValue }
    }
}

/// One action's shader, at one moment.
struct LivelyMaterial: Equatable {
    var shader: String
    /// What it moves by (see each shader).
    var k = SIMD4<Double>(repeating: 0)
    /// How far past the word it reaches, in ems.
    var reach = 0.6

    typealias L = LivelyAction

    // swiftlint:disable:next cyclomatic_complexity
    static func make(_ action: WordAction, t: Double, duration D: Double, intensity A: Double, hold: Double,
                     paper: Bool, darkText: Double, rightToLeft: Bool) -> LivelyMaterial? {
        guard t > 0, t < D, A > 0.001 else { return nil }
        switch action {
        case .dissolve:
            let gone: Double = L.ss5(t / (D * 0.52)) * (1 - L.ss5((t - D * 0.56) / (D * 0.43)))
            return .init(shader: "wlActFade", k: [gone * min(1, A * 1.6), 0, 0, 0], reach: 1.1)
        case .flicker:
            let climb: Double = 0.10 + 0.90 * L.easeOutSine(t / (D * 0.62))
            let alight: Double = L.ss(t / 0.14) * (1 - L.ss5((t - (D - 0.85)) / 0.80))
            return .init(shader: "wlActBurn", k: [climb, alight, 0, 0], reach: 0.1)
        case .frost:
            let thaw: Double = 1 - L.ss5((t - (D - 0.75)) / 0.70)
            return .init(shader: "wlActFrost", k: [L.easeOutSine(t / 1.05), thaw, 0, 0], reach: 0.35)
        case .bleed:
            let left: Double = 1 - L.ss5((t - (D - 0.70)) / 0.65)
            let run: Double = 1 - exp(-max(0, t - 0.12) * 1.5)
            return .init(shader: "wlActBleed", k: [L.ss5(t / 0.9), (paper ? 0.24 : 0.46) * A * run, left, 0], reach: 1.0)
        case .dark:
            let dark: Double = 1 - L.ss5((t - (D - 0.80)) / 0.75)
            return .init(shader: "wlActDark", k: [1.6 * L.ss5(t / 0.95), 0.94 * min(1, A * 1.5) * dark, darkText > 0.5 ? 1 : 0, 0], reach: 0.1)
        case .shatter:
            // Struck; the cracks run; it goes; it hangs; it is whole again.
            let crack: Double = L.easeOutSine((t - 0.01) / 0.14)
            let back: Double = 1 - L.ss5((t - (D - 0.66)) / 0.58)
            let burst: Double = L.spring(t - 0.12, peak: 0.24, overshoot: 0.05) + 0.10 * max(0, t - 0.4)
            let fall: Double = 0.16 * pow(max(0, t - 0.13), 2)
            return .init(shader: "wlActShatter", k: [burst * back, fall * back * back, crack * L.ss(back * 9), 0], reach: 0.7)
        case .melt:
            let soft: Double = L.ss5(t / (D * 0.62)) * (1 - L.ss5((t - (D - 0.62)) / 0.58))
            return .init(shader: "wlActMelt", k: [soft * (0.25 + 0.75 * A) * min(1, A * 4), 0, 0, 0], reach: 1.4)
        case .sink:
            let over: Double = L.ss5(t / 0.85) * (1 - L.ss5((t - (D - 0.85)) / 0.75))
            let down: Double = 0.24 * A * L.ss5((t - 0.25) / 1.0) * (1 - L.ss5((t - (D - 0.80)) / 0.70))
            return .init(shader: "wlActSink", k: [over, down, 0, 0], reach: 0.55)
        case .moonlight:
            // From low on one side, over, to low on the other. (y up is negative.)
            let across: Double = L.ss((t + 0.1) / (D + 0.2)), angle: Double = .pi * (0.14 + 0.72 * across)
            let side: Double = rightToLeft ? 1 : -1
            let lit: Double = L.ss5(t / 0.5) * (1 - L.ss5((t - (D - 0.70)) / 0.65))
            return .init(shader: "wlActMoon", k: [side * cos(angle), -sin(angle), lit, 0.62 + 0.5 * abs(cos(angle))], reach: 1.25)
        case .rush:
            let way: Double = rightToLeft ? -1 : 1
            // Only a dash blurs it: gliding home it is sharp.
            let fast: Double = L.rushSpeed(t, duration: D)
            let speed: Double = (fast < 0 ? -1 : 1) * max(0, abs(fast) - 0.75) * A * way
            return .init(shader: "wlActRush", k: [L.soft(speed * 0.27, 0.80), L.soft(speed * 0.075, 0.24), 0, 0], reach: 0.95)
        case .glitch:
            let step: Double = (t * L.glitchSteps).rounded(.down)
            let lost: Double = L.glitchLoss(step: Int(step), duration: D)
            return .init(shader: "wlActGlitch", k: [step, lost * min(1, A * 2.5), 0, 0], reach: 0.85)
        case .sparkle:
            let quiet: Double = L.ss5(t / 0.35) * (1 - L.ss5((t - (D - 0.55)) / 0.50))
            return .init(shader: "wlActShine", k: [L.ss((t - 0.10) / (D * 0.52)), quiet, L.ss((t - D * 0.40) / (D * 0.45)), 0], reach: 0.25)
        case .rain:
            let wet: Double = L.ss5(t / 0.45) * (1 - L.ss5((t - (D - 0.75)) / 0.70))
            return .init(shader: "wlActRain", k: [wet * min(1, A * 1.3), 0, 0, 0], reach: 0.4)
        case .cry:
            let left: Double = 1 - L.ss5((t - (D - 0.75)) / 0.70)
            let run: Double = L.ss(t / 0.4) * (1 - exp(-t * 1.5))
            return .init(shader: "wlActCry", k: [run * (0.2 + 0.8 * A) * min(1, A * 4), left, 0, 0], reach: 1.15)
        case .smoke:
            let gone: Double = L.ss5(t / 0.95) * (1 - L.ss5((t - (D - 0.90)) / 0.85))
            return .init(shader: "wlActSmoke", k: [gone * min(1, A * 1.4), 0.40 + 0.75 * L.easeOutSine(t / 1.8), 0, 0], reach: 1.35)
        case .wind:
            let blows: Double = L.ss5(t / 0.55) * (1 - L.ss5((t - (D - 0.80)) / 0.75))
            return .init(shader: "wlActWind", k: [blows * A, 0, 0, 0], reach: 0.95)
        case .mirror:
            let there: Double = L.ss5(t / 0.75) * (1 - L.ss5((t - (D - 0.75)) / 0.70))
            return .init(shader: "wlActMirror", k: [there * min(1, A * 1.5), 0.5 + 0.5 * exp(-t * 0.9), 0, 0], reach: 0.8)
        case .woozy:
            let gone: Double = L.ss5(t / 0.70) * (1 - L.ss5((t - (D - 0.75)) / 0.70))
            return .init(shader: "wlActWoozy", k: [gone * A, 0, 0, 0], reach: 0.45)
        case .cut:
            // The blade goes through; the top slides off along the cut, and back.
            let through: Double = L.ss(t / 0.20), back: Double = 1 - L.ss5((t - (D - 0.72)) / 0.62)
            let slid: Double = L.spring(t - 0.17, peak: 0.52, overshoot: 0.04) * back
            return .init(shader: "wlActCut", k: [slid * (paper ? 0.22 : 0.30), through * min(1, max(0, back) * 6), slid, 0], reach: 0.6)
        case .tear:
            let run: Double = L.ss(t / 0.62), back: Double = 1 - L.ss5((t - (D - 0.80)) / 0.72)
            return .init(shader: "wlActTear", k: [run, back * (L.ss5(t / 0.7) + 0.12 * L.ss5((t - 0.6) / 0.9)), min(1, max(0, back) * 5), 0], reach: 0.8)
        case .slow:
            // Where it is, and where it was.
            let far: Double = (paper ? 0.26 : 0.36) * A
            func at(_ n: Double) -> Double { far * LivelyLetters.slowTravel(t - 0.15 * n, duration: D) }
            return .init(shader: "wlActSlow", k: [at(0), at(1), at(2), at(3)], reach: 0.6)
        case .blink:
            // Slowly shut, and open; then twice, quickly.
            func lid(_ at: Double, _ down: Double, _ shut: Double, _ up: Double) -> Double { L.ss5((t - at) / down) * (1 - L.ss5((t - at - down - shut) / up)) }
            let second: Double = min(0.98, D - 0.62)
            let shut: Double = max(lid(0.04, 0.26, 0.10, 0.30), 0.86 * lid(second, 0.14, 0.02, 0.16), 0.94 * lid(second + 0.27, 0.13, 0.02, 0.18))
            return .init(shader: "wlActBlink", k: [shut * min(1, A * 1.8), 0, 0, 0], reach: 0.25)
        case .fill:
            // Run out, then filled, and what is in it goes on moving.
            let empties: Double = L.ss5(t / 0.42), fills: Double = L.easeOutSine((t - 0.42) / (D - 0.98)), there: Double = 1 - L.ss5((t - (D - 0.52)) / 0.48)
            let level: Double = 1 - 1.08 * empties + 1.16 * fills * empties
            let slosh: Double = 0.16 * L.ss(t / 0.3) * exp(-0.9 * max(0, t - 0.4)) + 0.035
            return .init(shader: "wlActFill", k: [level, slosh * A * there, there * min(1, A * 1.4) * L.ss(t / 0.12), 0], reach: 0.2)
        case .secret:
            // Covered; a finger goes across it, and it can be read.
            let covers: Double = L.ss5(t / 0.40), wiped: Double = L.ss((t - max(0.62, D * 0.34)) / max(0.6, D * 0.40))
            return .init(shader: "wlActSecret", k: [covers * min(1, A * 1.5), 1.25 * wiped, 0, 0], reach: 0.45)
        case .colour:
            return .init(shader: "wlActHue", k: [1.35 * L.ss(t / (D * 0.38)), 1.35 * L.ss((t - D * 0.56) / (D * 0.40)), min(1, A * 1.5), darkText], reach: 0.1)
        case .search:
            // Along the word, and back, until it is found.
            let there: Double = L.ss5(t / 0.40) * (1 - L.ss5((t - (D - 0.55)) / 0.50)), u: Double = L.clamp01((t - 0.10) / (D - 0.45))
            let at: Double = 0.5 - 0.56 * cos(2 * .pi * 0.80 * L.ss(u) + 0.25)
            return .init(shader: "wlActLoupe", k: [at, there * A, 0.10 * sin(2 * .pi * 0.45 * t), 0], reach: 0.55)
        case .fold:
            let shut: Double = max(0, L.spring(t - 0.02, peak: 0.52, overshoot: 0.05) - L.spring(t - (D - 0.80), peak: 0.46, overshoot: 0.05)) * L.rest(t, D, last: 0.16)
            return .init(shader: "wlActFold", k: [0.96 * A * shut, 0, 0, 0], reach: 0.35)
        default:
            return nil
        }
    }
}

extension LivelyAction {
    static func easeOutSine(_ x: Double) -> Double { sin(clamp01(x) * .pi / 2) }

    /// Glitch: how many moments a second the picture has: whole frames at 60
    /// and at 120 Hz.
    static let glitchSteps = 20.0
    /// Glitch: how much of the picture is lost at a moment: in three spells,
    /// each worse and then better, with a clean picture between.
    static func glitchLoss(step: Int, duration D: Double) -> Double {
        let total = D * glitchSteps
        guard step >= 1, Double(step) < total - 2 else { return 0 }
        let spells: [(at: Double, long: Int, much: Double)] = [(0.06, 5, 1.0), (0.42, 4, 0.72), (0.72, 3, 0.5)]
        for spell in spells {
            let first = Int((spell.at * total).rounded(.up)), n = step - first
            if n >= 0, n < spell.long { return spell.much * [0.7, 1.0, 0.85, 0.5, 0.3][n] }
        }
        return 0
    }
}

/// Runs an action's shader over the word, with room round it.
struct LivelyMaterialEffect: ViewModifier {
    let material: LivelyMaterial
    let time: Double
    let intensity: Double
    let size: CGFloat
    let paper: Bool
    let seed: Int
    let backwards: Bool

    func body(content: Content) -> some View {
        // Whole steps of room, so the picture under the shader is one size.
        let room = SteadyEffect.stepped(size * CGFloat(material.reach) + 4, by: 8)
        content
            .padding(room)
            .layerEffect(Shader(function: ShaderFunction(library: .default, name: material.shader), arguments: [
                .boundingRect,
                .float4(Double(size), time, intensity, paper ? 1 : 0),
                .float4(material.k.x, material.k.y, material.k.z, material.k.w),
                .float4(Double(abs(seed) % 211) * 0.37, Double(room), backwards ? 1 : 0, 0),
            ]), maxSampleOffset: CGSize(width: room, height: room))
            .padding(-room)
    }
}

/// Hide: everything below the word's line is out of sight.
struct LivelyDuck: ViewModifier {
    let hides: Bool
    /// How far down the word is (ems).
    let depth: Double
    let size: CGFloat

    func body(content: Content) -> some View {
        if hides {
            // The edge is the line the word stands on. (At rest it is lower,
            // clear of what hangs under the line, as in "why".)
            let line = CGFloat(0.26 * LivelyAction.ss5(depth / 0.4) - 0.1) * size
            content.mask { Rectangle().padding(.horizontal, -size * 2).padding(.top, -size * 3).padding(.bottom, line) }
        } else {
            content
        }
    }
}
