import Foundation

// MARK: - The Cheer pad's sounds
//
// Karaoke Controls' Cheer pad plays four real crowd recordings, bundled as
// `Cheer-<Title>.m4a` (CC0 from Freesound; see THIRD_PARTY_NOTICES.md):
// trimmed, faded and levelled to the same loudness, mono at 44.1 kHz.
//
// The synthesised versions below are only a fallback, played if a recording
// can't be read. Each is drawn from a fixed seed, so the same sound comes out
// every time (and the tests can check it as plain numbers).
//
// - Applause: sixteen clappers, each a train of short noise bursts through
//   a band-pass of its own (900–2600 Hz), clapping at 3.4–5.2 a second with
//   a little jitter and stopping one by one.
// - Cheer: ten voices, a saw at 170–400 Hz rising 3–7 semitones, through two
//   formants that rise ("wo" to "yeah"), over a crowd of band-passed noise
//   whose centre rises with them.
// - Laugh: three voices of short "ha" pulses: an aspirated start, then a
//   voiced "a" (F1 780, F2 1250) on a pitch that falls through the laugh.
// - Wow: four voices on a two-formant glide, "oo" to "ah" and back to "o"
//   (F1 320 → 720 → 600, F2 750 → 1150 → 900), the pitch up then down.
//
// Every sound gets the same small room (four combs and two all-passes),
// short fades at both ends, and is normalised to `peak` (−3 dBFS).

enum KaraokeCheerSound: String, CaseIterable, Identifiable, Sendable {
    case applause, cheer, laugh, wow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .applause: return "Applause"
        case .cheer: return "Cheer"
        case .laugh: return "Laugh"
        case .wow: return "Wow"
        }
    }

    /// The bundled recording's name (without `.m4a`).
    var recording: String { "Cheer-\(title)" }

    /// The tile's SF Symbol (features README §5).
    var symbol: String {
        switch self {
        case .applause: return "hands.clap.fill"
        case .cheer: return "megaphone.fill"
        case .laugh: return "face.smiling.inverse"
        case .wow: return "sparkles"
        }
    }
}

/// Seeded random numbers (SplitMix64): the same seed, the same sound.
struct KaraokeCheerRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< 1.
    mutating func unit() -> Double { Double(next() >> 11) * 0x1.0p-53 }
    mutating func range(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
    /// White noise, −1 ..< 1.
    mutating func noise() -> Double { unit() * 2 - 1 }
}

/// A second-order filter (RBJ's cookbook), transposed direct form II.
struct KaraokeCheerFilter {
    private var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    private var z1 = 0.0, z2 = 0.0

    /// A band-pass with 0 dB at `frequency`.
    mutating func bandPass(_ frequency: Double, q: Double, rate: Double) {
        let (cosine, alpha) = Self.terms(frequency, q: q, rate: rate)
        set(alpha, 0, -alpha, 1 + alpha, -2 * cosine, 1 - alpha)
    }

    mutating func highPass(_ frequency: Double, q: Double, rate: Double) {
        let (cosine, alpha) = Self.terms(frequency, q: q, rate: rate)
        set((1 + cosine) / 2, -(1 + cosine), (1 + cosine) / 2, 1 + alpha, -2 * cosine, 1 - alpha)
    }

    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    private static func terms(_ frequency: Double, q: Double, rate: Double) -> (cosine: Double, alpha: Double) {
        let f = min(max(frequency, 20), rate * 0.45)
        let w = 2 * Double.pi * f / rate
        return (cos(w), sin(w) / (2 * max(q, 0.1)))
    }

    private mutating func set(_ n0: Double, _ n1: Double, _ n2: Double, _ d0: Double, _ d1: Double, _ d2: Double) {
        b0 = n0 / d0; b1 = n1 / d0; b2 = n2 / d0; a1 = d1 / d0; a2 = d2 / d0
    }
}

enum KaraokeCheerSynth {
    static let sampleRate = 44_100.0
    /// Every sound's highest sample (−3 dBFS): well clear of clipping, and
    /// mixed with the song by the Cheer volume on top.
    static let peak: Float = 0.708

    /// How long each sound lasts (s).
    static func duration(_ sound: KaraokeCheerSound) -> Double {
        switch sound {
        case .applause: return 2.8
        case .cheer: return 2.4
        case .laugh: return 1.9
        case .wow: return 1.5
        }
    }

    static func frames(_ sound: KaraokeCheerSound) -> Int { Int(duration(sound) * sampleRate) }

    /// The sound, mono at `sampleRate`, ready to play.
    static func samples(_ sound: KaraokeCheerSound) -> [Float] {
        let raw: [Double]
        switch sound {
        case .applause: raw = applause()
        case .cheer: raw = cheer()
        case .laugh: raw = laugh()
        case .wow: raw = wow()
        }
        return finish(raw, wet: sound == .applause || sound == .cheer ? 0.2 : 0.12)
    }

    // MARK: The four sounds

    static func applause(seed: UInt64 = 0xC1A9) -> [Double] {
        var random = KaraokeCheerRandom(seed: seed)
        let count = frames(.applause), rate = sampleRate
        var out = [Double](repeating: 0, count: count)
        var excite = [Double](repeating: 0, count: count)
        for _ in 0..<16 {
            var body = KaraokeCheerFilter(), snap = KaraokeCheerFilter()
            body.bandPass(random.range(900, 2600), q: random.range(0.9, 2.0), rate: rate)
            snap.highPass(400, q: 0.7, rate: rate)
            let pace = random.range(3.4, 5.2), level = random.range(0.45, 1.0)
            let stop = random.range(1.5, 2.6)
            for index in excite.indices { excite[index] = 0 }
            var t = random.range(0, 0.22)
            while t < stop {
                let start = Int(t * rate)
                let decay = random.range(0.005, 0.012)
                let length = Int(decay * 6 * rate)
                // Each clapper tires over its last 0.6 s.
                let amplitude = level * random.range(0.6, 1.0) * min(1, (stop - t) / 0.6)
                for k in 0..<length where start + k < count {
                    let age = Double(k) / rate
                    excite[start + k] += amplitude * (1 - exp(-age / 0.0007)) * exp(-age / decay) * random.noise()
                }
                t += random.range(0.88, 1.12) / pace
            }
            for index in out.indices {
                let x = snap.process(excite[index])
                out[index] += body.process(x) * 0.85 + x * 0.15
            }
        }
        return out
    }

    static func cheer(seed: UInt64 = 0xC4EE) -> [Double] {
        var random = KaraokeCheerRandom(seed: seed)
        let count = frames(.cheer), rate = sampleRate
        var out = [Double](repeating: 0, count: count)
        for _ in 0..<10 {
            let base = random.range(170, 400), rise = random.range(3, 7)
            let onset = random.range(0, 0.18), release = random.range(1.3, 1.85)
            let vibratoRate = random.range(5, 6.5), vibratoPhase = random.range(0, 2 * .pi)
            let formants = random.range(0.92, 1.1)
            let level = random.range(0.6, 1.0)
            voice(into: &out, from: onset, length: duration(.cheer) - onset, random: &random,
                  pitch: { t in
                      let up = rise * ease(t / 0.35)
                      let vibrato = 0.35 * smooth((t - 0.35) / 0.3) * sin(2 * .pi * vibratoRate * t + vibratoPhase)
                      let fall = -2 * smooth((t - release) / 0.5)
                      return base * semitones(up + vibrato + fall)
                  },
                  f1: { t in formants * (420 + 380 * ease(t / 0.5)) },
                  f2: { t in formants * (1100 + 700 * ease(t / 0.6)) },
                  breath: { _ in 0.12 },
                  gain: { t in level * smooth(t / 0.06) * (1 - smooth((t - release) / 0.5)) })
        }
        // The crowd under the voices: noise whose band rises with them.
        var band = KaraokeCheerFilter()
        for index in out.indices {
            let t = Double(index) / rate
            if index % 32 == 0 { band.bandPass(700 + 1000 * ease(t / 0.6), q: 1.1, rate: rate) }
            let envelope = smooth(t / 0.1) * (1 - smooth((t - 1.7) / 0.6))
            out[index] += band.process(random.noise()) * 0.55 * envelope
        }
        return out
    }

    static func laugh(seed: UInt64 = 0x1A6F) -> [Double] {
        var random = KaraokeCheerRandom(seed: seed)
        var out = [Double](repeating: 0, count: frames(.laugh))
        let voices: [(pitch: Double, offset: Double, syllables: Int, level: Double)] = [
            (250, 0, 7, 1.0), (330, 0.06, 6, 0.75), (175, 0.16, 6, 0.85),
        ]
        for voice in voices {
            let period = random.range(0.165, 0.2)
            let formants = random.range(0.94, 1.08)
            var start = voice.offset
            for syllable in 0..<voice.syllables {
                let j = Double(syllable)
                let length = random.range(0.085, 0.1) + 0.035
                let pitch = voice.pitch * (1 - 0.03 * j)
                let level = voice.level * (1 - 0.09 * j)
                self.voice(into: &out, from: start, length: length, random: &random,
                           pitch: { t in pitch * (1.06 - 0.12 * min(1, t / length)) },
                           f1: { _ in formants * 780 },
                           f2: { _ in formants * 1250 },
                           // "h", then the voiced "a".
                           breath: { t in t < 0.022 ? 0.9 : 0.1 },
                           gain: { t in level * smooth(t / 0.008) * (1 - smooth((t - (length - 0.05)) / 0.05)) })
                start += period * (1 + 0.04 * j)
            }
        }
        return out
    }

    static func wow(seed: UInt64 = 0x3A0F) -> [Double] {
        var random = KaraokeCheerRandom(seed: seed)
        var out = [Double](repeating: 0, count: frames(.wow))
        let total = duration(.wow)
        for _ in 0..<4 {
            let base = random.range(140, 300), onset = random.range(0, 0.1)
            let formants = random.range(0.94, 1.08), level = random.range(0.7, 1.0)
            let length = total - onset
            voice(into: &out, from: onset, length: length, random: &random,
                  pitch: { t in base * semitones(4 * ease(t / 0.4) - 7 * smooth((t - 0.45) / 0.85)) },
                  f1: { t in formants * (320 + 400 * ease(t / 0.45) - 120 * smooth((t - 0.5) / 0.8)) },
                  f2: { t in formants * (750 + 400 * ease(t / 0.45) - 250 * smooth((t - 0.5) / 0.8)) },
                  breath: { _ in 0.08 },
                  gain: { t in level * smooth(t / 0.07) * (1 - smooth((t - (length - 0.45)) / 0.45)) })
        }
        return out
    }

    // MARK: Parts

    /// One voice added into `out` from `from` (s) for `length` (s): a saw
    /// (band-limited with polyBLEP) at `pitch`, mixed with breath noise,
    /// through two formants plus a fixed one at 2.7 kHz for presence. Each
    /// closure takes the time since the voice began.
    static func voice(into out: inout [Double], from: Double, length: Double, random: inout KaraokeCheerRandom,
                      pitch: (Double) -> Double, f1: (Double) -> Double, f2: (Double) -> Double,
                      breath: (Double) -> Double, gain: (Double) -> Double) {
        let rate = sampleRate
        let first = max(0, Int(from * rate))
        let last = min(out.count, Int((from + length) * rate))
        guard first < last else { return }
        var one = KaraokeCheerFilter(), two = KaraokeCheerFilter(), presence = KaraokeCheerFilter()
        presence.bandPass(2700, q: 8, rate: rate)
        let smoothing = 1 - exp(-2 * Double.pi * 3500 / rate)
        var phase = random.unit(), soft = 0.0
        for index in first..<last {
            let t = Double(index - first) / rate
            if (index - first) % 32 == 0 {
                let a = f1(t), b = f2(t)
                one.bandPass(a, q: a / 90, rate: rate)
                two.bandPass(b, q: b / 120, rate: rate)
            }
            let step = min(0.45, pitch(t) / rate)
            phase += step
            if phase >= 1 { phase -= 1 }
            let saw = 2 * phase - 1 - polyBLEP(phase, step)
            let air = breath(t)
            soft += ((saw * (1 - air) + random.noise() * air) - soft) * smoothing
            let y = one.process(soft) + 0.7 * two.process(soft) + 0.25 * presence.process(soft)
            out[index] += y * gain(t)
        }
    }

    /// A little room, short fades at both ends, then normalised to `peak`.
    static func finish(_ dry: [Double], wet: Double) -> [Float] {
        var signal = room(dry, wet: wet)
        let rate = sampleRate
        let fadeIn = Int(0.004 * rate), fadeOut = Int(0.06 * rate)
        for index in signal.indices {
            if index < fadeIn { signal[index] *= Double(index) / Double(fadeIn) }
            let left = signal.count - 1 - index
            if left < fadeOut { signal[index] *= Double(left) / Double(fadeOut) }
        }
        let top = signal.reduce(0) { max($0, abs($1)) }
        guard top > 0, top.isFinite else { return [Float](repeating: 0, count: signal.count) }
        let scale = Double(peak) / top
        return signal.map { Float($0 * scale) }
    }

    /// Schroeder's room: four damped combs in parallel, two all-passes after.
    static func room(_ dry: [Double], wet: Double) -> [Double] {
        let rate = sampleRate
        let combs = [0.0297, 0.0371, 0.0411, 0.0437].map { Int($0 * rate) }
        var reverb = [Double](repeating: 0, count: dry.count)
        for delay in combs {
            var line = [Double](repeating: 0, count: delay), at = 0, damp = 0.0
            for index in dry.indices {
                let y = line[at]
                damp += (y - damp) * 0.6
                line[at] = dry[index] + damp * 0.72
                at = (at + 1) % delay
                reverb[index] += y * 0.25
            }
        }
        for delay in [Int(0.005 * rate), Int(0.0017 * rate)] {
            var line = [Double](repeating: 0, count: delay), at = 0
            for index in reverb.indices {
                let buffered = line[at]
                let x = reverb[index]
                let y = -0.7 * x + buffered
                line[at] = x + 0.7 * y
                at = (at + 1) % delay
                reverb[index] = y
            }
        }
        return dry.indices.map { dry[$0] * (1 - wet) + reverb[$0] * wet }
    }

    static func polyBLEP(_ t: Double, _ dt: Double) -> Double {
        guard dt > 0 else { return 0 }
        if t < dt {
            let x = t / dt
            return x + x - x * x - 1
        }
        if t > 1 - dt {
            let x = (t - 1) / dt
            return x * x + x + x + 1
        }
        return 0
    }

    static func semitones(_ n: Double) -> Double { pow(2, n / 12) }
    /// 0 → 1, fast then settling (clamped).
    static func ease(_ x: Double) -> Double { let u = min(max(x, 0), 1); return 1 - (1 - u) * (1 - u) }
    /// 0 → 1, smoothstep (clamped).
    static func smooth(_ x: Double) -> Double { let u = min(max(x, 0), 1); return u * u * (3 - 2 * u) }
}
