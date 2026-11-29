import CoreText
import SwiftUI

// MARK: - Voice-lit lyrics
//
// The owner said yes to this from the features renders (work/karaoke-mode-
// renders/round2/features/README.md §3, V1 and V2; motion in round2e §5g).
// While Scoring listens to a picked mic, the word being sung lights with the
// singer's voice: a glow in the line's own sung colour, drawn under the
// letters with a plus-lighter blend so it only adds light, swelling with the
// loudest mic's level, shimmering on vibrato, and the word's baseline bending
// up to 6 px (at 1080p) with the singer's own pitch shape. Letter colours are
// never changed or darkened. Gaps light nothing. Reduce Motion: glow only.
//
// Everything drawn is a pure function of song time and the live board's
// samples: the level's attack and release follow a one-pole curve in closed
// form from the last sample, and the shimmer's phase is taken from time.

/// The singer's voice for one frame, as the lyrics draw it.
struct KaraokeVoiceLight: Equatable {
    /// One point of the singer's pitch.
    struct Point: Equatable {
        var time: Double
        var midi: Double
    }

    /// Smoothed level, 0...1 (−40 dBFS to −10 dBFS).
    var level: Double
    /// Vibrato depth, 0...1, and its rate (Hz).
    var vibrato: Double = 0
    var vibratoRate: Double = 5.5
    /// The singer's recent pitch (absolute, fractional MIDI), oldest first.
    var trail: [Point] = []
    /// False with Reduce Motion: glow only, no swell, bend, ripple or shimmer.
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
    /// The word swells by up to this share about its centre on the baseline.
    static let swellCap: CGFloat = 0.04
    /// Bend: this share of the size per 100 cents from the singer's median
    /// of the last `medianWindow` s, at most `bendCap`.
    static let bendPer100: CGFloat = 0.05
    static let bendCap: CGFloat = 0.065
    static let medianWindow = 1.5
    /// Vibrato: the glow's outline ripples this much (type sizes) at this
    /// wavelength, and its brightness dims by up to `shimmerDepth` between crests.
    static let rippleAmplitude: CGFloat = 0.035
    static let rippleWavelength: CGFloat = 0.55
    static let shimmerDepth = 0.6
    /// Contour samples across a word.
    static let contourSamples = 16

    /// An RMS level (0...1) on the 0...1 scale.
    static func level(rms: Double) -> Double {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return min(1, max(0, (db - floorDB) / (ceilingDB - floorDB)))
    }

    /// The shimmer's and ripple's phase at song time `time`.
    func phase(at time: Double) -> Double { 2 * .pi * vibratoRate * time }

    /// The pitch across a word sung from `start` to `end`, sampled evenly,
    /// in cents from the singer's median of the last `medianWindow` s; held
    /// at the latest value past `time`. Empty without pitch.
    func contour(start: Double, end: Double, at time: Double) -> [Double] {
        let recent = trail.filter { $0.time > time - Self.medianWindow && $0.time <= time + 1e-9 }.map(\.midi).sorted()
        guard !recent.isEmpty, end > start else { return [] }
        let median = recent[recent.count / 2]
        var out: [Double] = []
        var last = 0.0
        for k in 0..<Self.contourSamples {
            let t = start + (end - start) * Double(k) / Double(Self.contourSamples - 1)
            if t <= time, let near = trail.last(where: { $0.time <= t + 1e-6 && $0.time >= start - 0.05 }) {
                last = (near.midi - median) * 100
            }
            out.append(last)
        }
        return out
    }

    /// The bend (type sizes, + is up) for `cents` from the median.
    static func bend(cents: Double) -> CGFloat {
        min(bendCap, max(-bendCap, CGFloat(cents / 100) * bendPer100))
    }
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
/// follower, its pitch trail and its vibrato. Held by the layer's cache; it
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
        let trail = state.trail.compactMap { point in point.midi.map { KaraokeVoiceLight.Point(time: point.time, midi: $0) } }
        var light = KaraokeVoiceLight(level: level, trail: trail, motion: motion)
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

extension KaraokeText {
    /// A copy with word `index`'s outline swapped, made at draw time and
    /// never cached.
    func replacing(_ index: Int, with path: CGPath) -> KaraokeText {
        var copy = words
        copy[index].path = path
        return KaraokeText(words: copy, width: width, size: size, x0: x0, x1: x1)
    }
}

extension KaraokeStage {
    /// The word lit by the voice: the one being sung, or, just after it
    /// ends and before the next begins, the one fading on the release.
    /// Its glow strength (the level times that fade); nil for none.
    static func litWord(_ text: KaraokeText, voice: KaraokeVoiceLight, at time: Double) -> (index: Int, strength: Double)? {
        guard let index = text.words.lastIndex(where: { $0.start <= time }) else { return nil }
        let word = text.words[index]
        let fade = time < word.end ? 1 : exp(-(time - word.end) / KaraokeVoiceLight.afterglow)
        let strength = min(1, max(0, voice.level)) * fade
        return strength > 0.01 ? (index, strength) : nil
    }

    /// `text` with the lit word swelled and bent, and the glow's outline
    /// (rippled on vibrato); nil when no word is lit.
    func voiceLit(_ text: KaraokeText) -> (text: KaraokeText, glow: CGPath, strength: Double)? {
        guard let voice, let lit = Self.litWord(text, voice: voice, at: time) else { return nil }
        let word = text.words[lit.index]
        let size = text.size
        let swell = voice.motion ? 1 + KaraokeVoiceLight.swellCap * CGFloat(lit.strength) : 1
        let centre = (word.x0 + word.x1) / 2
        let span = max(1, word.x1 - word.x0)
        let contour = voice.motion ? voice.contour(start: word.start, end: word.end, at: time) : []
        func bend(_ x: CGFloat) -> CGFloat {
            guard contour.count > 1 else { return 0 }
            let u = min(1, max(0, (x - word.x0) / span)) * CGFloat(contour.count - 1)
            let i = min(contour.count - 2, Int(u))
            let cents = contour[i] + (contour[i + 1] - contour[i]) * Double(u - CGFloat(i))
            // Higher lifts the letters (y grows downward).
            return -KaraokeVoiceLight.bend(cents: cents) * size
        }
        // Spelled out step by step: Xcode 16's type checker times out on
        // dense literal arithmetic in closures.
        let shaped = swell == 1 && contour.isEmpty ? word.path : Self.warp(word.path) { (point: CGPoint) -> CGPoint in
            let x: CGFloat = centre + (point.x - centre) * swell
            let y: CGFloat = point.y * swell + bend(point.x)
            return CGPoint(x: x, y: y)
        }
        let amplitude = voice.motion ? KaraokeVoiceLight.rippleAmplitude * size * CGFloat(voice.vibrato) : 0
        let wavelength = KaraokeVoiceLight.rippleWavelength * size
        let phase = voice.phase(at: time)
        let glow = amplitude > 0.01 ? Self.warp(shaped) { (point: CGPoint) -> CGPoint in
            let angle: Double = 2 * Double.pi * Double(point.x / wavelength) + phase
            let lift: CGFloat = amplitude * CGFloat(sin(angle))
            return CGPoint(x: point.x, y: point.y + lift)
        } : shaped
        return (shaped === word.path ? text : text.replacing(lit.index, with: shaped), glow, lit.strength)
    }

    /// The glow under the lit word, in `colour`: light only, never a shade.
    func drawVoiceGlow(_ glow: CGPath, strength: Double, at origin: CGPoint, scale: CGFloat, opacity: Double,
                       size: CGFloat, colour: Color, in context: GraphicsContext) {
        guard let voice, strength > 0.01, opacity > 0.002 else { return }
        var c = context
        c.opacity = opacity
        c.translateBy(x: origin.x, y: origin.y)
        c.scaleBy(x: scale, y: scale)
        c.blendMode = .plusLighter
        let shape = Path(glow)
        let round = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        let glowOpacity = KaraokeVoiceLight.glowOpacity(strength)
        let shading: GraphicsContext.Shading
        if voice.motion, voice.vibrato > 0.01 {
            // The brightness shimmers along the word with the vibrato.
            let box = glow.boundingBoxOfPath.insetBy(dx: -size * 0.3, dy: 0)
            let wavelength = Double(KaraokeVoiceLight.rippleWavelength * size)
            let phase = voice.phase(at: time)
            let count = max(8, Int(Double(box.width) / wavelength * 10))
            let stops = (0...count).map { (k: Int) -> Gradient.Stop in
                let share: Double = Double(k) / Double(count)
                let x: Double = Double(box.minX) + Double(box.width) * share
                let angle: Double = 2 * Double.pi * x / wavelength + phase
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
