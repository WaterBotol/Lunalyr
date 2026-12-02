import CoreText
import SwiftUI

// MARK: - Voice-lit lyrics
//
// The owner said yes to this from the features renders (work/karaoke-mode-
// renders/round2/features/README.md §3, V1 and V2; motion in round2e §5g).
// While Scoring listens to a picked mic, the words light with the singer's
// voice as the sweep passes them: a glow in the line's own sung colour,
// drawn under the letters with a plus-lighter blend so it only adds light,
// swelling with the loudest mic's level and shimmering on vibrato. It lights
// what has been swept, never ahead of it, comes in and goes out softly, and
// leaves the letters where they are. (Until 3 Dec 2026 it lit the whole word
// at once, swelled it 4 %, bent it with the raw pitch and dropped it in one
// frame at the next word; the owner found Karaoke's sweep "really buggy"
// with it.) Gaps light nothing. Reduce Motion: no shimmer.
//
// Everything drawn is a pure function of song time and the live board's
// samples: the level's attack and release follow a one-pole curve in closed
// form from the last sample, and the shimmer's phase is taken from time.

/// The singer's voice for one frame, as the lyrics draw it.
struct KaraokeVoiceLight: Equatable {
    /// Smoothed level, 0...1 (−40 dBFS to −10 dBFS).
    var level: Double
    /// Vibrato depth, 0...1, and its rate (Hz).
    var vibrato: Double = 0
    var vibratoRate: Double = 5.5
    /// False with Reduce Motion: no ripple or shimmer.
    var motion = true

    // MARK: Constants (features README §3)

    /// The level's range: −40 dBFS is 0, −10 dBFS is 1.
    static let floorDB = -40.0
    static let ceilingDB = -10.0
    /// The level follower's attack and release (s).
    static let attack = 0.06
    static let release = 0.25
    /// A word's glow fades on the release after the word ends.
    static let afterglow = 0.25
    /// Outer glow: a stroke this wide (type sizes) plus the fill, at
    /// `glowOpacity`, blurred by `glowRadius`.
    static let glowWidth: CGFloat = 0.34
    static func glowOpacity(_ level: Double) -> Double { 0.22 + 0.58 * level }
    static func glowRadius(_ level: Double) -> CGFloat { 0.07 + 0.09 * CGFloat(level) }
    /// Core: white at `coreOpacity`·level, this wide, this blurred.
    static let coreOpacity = 0.35
    static let coreWidth: CGFloat = 0.12
    static let coreRadius: CGFloat = 0.035
    /// A word's glow comes in over this long from its start...
    static let wordAttack = 0.12
    /// ...and ends at the sweep over this much of the line (type sizes).
    static let sweepSoftness: CGFloat = 0.5
    /// Vibrato: the glow's outline ripples this much (type sizes) at this
    /// wavelength, and its brightness dims by up to `shimmerDepth` between crests.
    static let rippleAmplitude: CGFloat = 0.035
    static let rippleWavelength: CGFloat = 0.55
    static let shimmerDepth = 0.6

    /// An RMS level (0...1) on the 0...1 scale.
    static func level(rms: Double) -> Double {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return min(1, max(0, (db - floorDB) / (ceilingDB - floorDB)))
    }

    /// The shimmer's and ripple's phase at song time `time`.
    func phase(at time: Double) -> Double { 2 * .pi * vibratoRate * time }
}

/// The level's attack and release: a one-pole follower, `y += (x − y)(1 −
/// e^(−dt/τ))`, τ the attack rising and the release falling. Stepped with
/// each sample; read at any later time in closed form.
struct KaraokeLevelFollower: Equatable {
    private(set) var value = 0.0
    private(set) var target = 0.0
    /// The song time of the last sample.
    private(set) var time: Double?

    /// The level `dt` after a sample at `value`, heading for `target`.
    static func approach(_ value: Double, to target: Double, after dt: Double) -> Double {
        let tau = target > value ? KaraokeVoiceLight.attack : KaraokeVoiceLight.release
        return target + (value - target) * exp(-max(0, dt) / tau)
    }

    /// A new sample: the level `level` at song time `at`.
    mutating func step(to level: Double, at now: Double) {
        if let time, now > time {
            value = Self.approach(value, to: target, after: now - time)
        } else if let time, now < time - 1 {
            // Song time went back (a seek): start again.
            value = 0
        }
        target = level
        time = now
    }

    /// The level at song time `now`.
    func level(at now: Double) -> Double {
        guard let time else { return 0 }
        return Self.approach(value, to: target, after: now - time)
    }
}

/// Reads the live board for the lyrics: the loudest mic's level through the
/// follower, and its vibrato. Held by the layer's cache; it
/// never publishes, so it never redraws anything by itself.
@MainActor
final class KaraokeVoiceMeter {
    private var follower = KaraokeLevelFollower()
    private var lastSample: Double?

    /// The voice for a frame at song time `time`, from `board`.
    func light(_ board: KaraokeLiveBoard, at time: Double, motion: Bool) -> KaraokeVoiceLight? {
        guard let loudest = board.mics.max(by: { $0.state.level < $1.state.level }) else { return nil }
        let sample = loudest.state.time
        if lastSample.map({ sample != $0 }) ?? true {
            follower.step(to: KaraokeVoiceLight.level(rms: loudest.state.level), at: sample)
            lastSample = sample
        }
        return Self.light(state: loudest.state, level: follower.level(at: time), at: time, motion: motion)
    }

    /// The voice from one mic's state and a smoothed level.
    nonisolated static func light(state: KaraokeLiveState, level: Double, at time: Double,
                                  motion: Bool) -> KaraokeVoiceLight {
        var light = KaraokeVoiceLight(level: level, motion: motion)
        // Vibrato noticed on the note still being held.
        if state.voiced, let event = state.events.last(where: { $0.kind == .vibrato }),
           event.time <= time + 0.05, time - event.time < 1.5 {
            light.vibrato = min(1, max(0, (event.extent ?? 30) / 60))
            light.vibratoRate = event.rate ?? light.vibratoRate
        }
        return light
    }
}

// MARK: - Drawing

extension KaraokeStage {
    /// The words the voice lights at `time`, each with its glow's strength:
    /// the one being sung, and those before it still fading on the release.
    /// Each comes in over `wordAttack`, so none snaps on or off as the next
    /// begins.
    static func litWords(_ text: KaraokeText, voice: KaraokeVoiceLight, at time: Double) -> [(index: Int, strength: Double)] {
        let level = min(1, max(0, voice.level))
        guard level > 0.01 else { return [] }
        return text.words.indices.compactMap { index in
            let word = text.words[index]
            guard word.start <= time else { return nil }
            let rise = Easing.smoothstep((time - word.start) / KaraokeVoiceLight.wordAttack)
            let fade = time < word.end ? 1 : exp(-(time - word.end) / KaraokeVoiceLight.afterglow)
            let strength = level * rise * fade
            return strength > 0.01 ? (index, strength) : nil
        }
    }

    /// The glow under `text`'s lit words, in `colour`, up to the sweep:
    /// light only, never a shade. The text itself isn't touched.
    func drawVoiceGlow(_ text: KaraokeText, at origin: CGPoint, scale: CGFloat, opacity: Double,
                       colour: Color, in context: GraphicsContext) {
        guard let voice, opacity > 0.002 else { return }
        let lit = Self.litWords(text, voice: voice, at: time)
        guard !lit.isEmpty else { return }
        var c = context
        c.opacity = opacity
        c.translateBy(x: origin.x, y: origin.y)
        c.scaleBy(x: scale, y: scale)
        c.blendMode = .plusLighter
        let size = text.size
        let wipe = min(text.wipe(at: time), text.x1 + size)
        let soft = size * KaraokeVoiceLight.sweepSoftness
        // Everything swept, fading out at the sweep; past the line's end
        // `wipe` is a size on, so the last letter keeps its halo.
        let shown = CGRect(x: text.x0 - 2 * size, y: -2 * size, width: wipe - text.x0 + 2 * size, height: 4 * size)
        guard shown.width > 0 else { return }
        let fade = Gradient(colors: [.white, .white.opacity(0)])
        c.clipToLayer { mask in
            mask.fill(Path(shown), with: .linearGradient(fade, startPoint: CGPoint(x: wipe - soft, y: 0),
                                                         endPoint: CGPoint(x: wipe, y: 0)))
        }
        for word in lit { drawGlow(text.words[word.index].path, strength: word.strength, size: size, colour: colour,
                                   voice: voice, in: c) }
    }

    private func drawGlow(_ path: CGPath, strength: Double, size: CGFloat, colour: Color, voice: KaraokeVoiceLight,
                          in c: GraphicsContext) {
        let amplitude = voice.motion ? KaraokeVoiceLight.rippleAmplitude * size * CGFloat(voice.vibrato) : 0
        let wavelength = KaraokeVoiceLight.rippleWavelength * size
        let phase = voice.phase(at: time)
        // Spelled out step by step: Xcode 16's type checker times out on
        // dense literal arithmetic in closures.
        let glow = amplitude > 0.01 ? Self.warp(path) { (point: CGPoint) -> CGPoint in
            let angle: Double = 2 * Double.pi * Double(point.x / wavelength) + phase
            let lift: CGFloat = amplitude * CGFloat(sin(angle))
            return CGPoint(x: point.x, y: point.y + lift)
        } : path
        let shape = Path(glow)
        let round = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        // From nothing at no voice, so a word's glow never starts or ends at a step.
        let glowOpacity = KaraokeVoiceLight.glowOpacity(strength) * Easing.smoothstep(strength / 0.15)
        let shading: GraphicsContext.Shading
        if voice.motion, voice.vibrato > 0.01 {
            // The brightness shimmers along the word with the vibrato.
            let box = glow.boundingBoxOfPath.insetBy(dx: -size * 0.3, dy: 0)
            let count = max(8, Int(Double(box.width) / Double(wavelength) * 10))
            let stops = (0...count).map { (k: Int) -> Gradient.Stop in
                let share: Double = Double(k) / Double(count)
                let x: Double = Double(box.minX) + Double(box.width) * share
                let angle: Double = 2 * Double.pi * x / Double(wavelength) + phase
                let wave: Double = 0.5 * (1 + sin(angle))
                let dim: Double = 1 - KaraokeVoiceLight.shimmerDepth * voice.vibrato * wave
                return Gradient.Stop(color: colour.opacity(glowOpacity * dim), location: CGFloat(k) / CGFloat(count))
            }
            shading = .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: box.minX, y: 0),
                                      endPoint: CGPoint(x: box.maxX, y: 0))
        } else {
            shading = .color(colour.opacity(glowOpacity))
        }
        c.drawLayer { layer in
            layer.addFilter(.blur(radius: size * KaraokeVoiceLight.glowRadius(strength)))
            layer.stroke(shape, with: shading, style: round(size * KaraokeVoiceLight.glowWidth))
            layer.fill(shape, with: shading)
        }
        c.drawLayer { layer in
            layer.addFilter(.blur(radius: size * KaraokeVoiceLight.coreRadius))
            layer.stroke(shape, with: .color(Color.white.opacity(KaraokeVoiceLight.coreOpacity * strength)),
                         style: round(size * KaraokeVoiceLight.coreWidth))
        }
    }

    /// `path` with every point moved by `move` (curves' control points too).
    static func warp(_ path: CGPath, _ move: @escaping (CGPoint) -> CGPoint) -> CGPath {
        let out = CGMutablePath()
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            let points = element.points
            switch element.type {
            case .moveToPoint: out.move(to: move(points[0]))
            case .addLineToPoint: out.addLine(to: move(points[0]))
            case .addQuadCurveToPoint: out.addQuadCurve(to: move(points[1]), control: move(points[0]))
            case .addCurveToPoint: out.addCurve(to: move(points[2]), control1: move(points[0]), control2: move(points[1]))
            case .closeSubpath: out.closeSubpath()
            @unknown default: break
            }
        }
        return out
    }
}
