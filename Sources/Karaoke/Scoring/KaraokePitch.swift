import Accelerate
import Foundation

// MARK: - Karaoke scoring, Tier 1: the singer's pitch from the microphone
//
// YIN (de Cheveigné and Kawahara, "YIN, a fundamental frequency estimator
// for speech and music", JASA 2002), written from the paper:
//   1. the difference function d(τ) = Σ (x_j − x_{j+τ})², j < W;
//   2. its cumulative mean normalised form d′(τ) = d(τ)·τ / Σ_{k=1…τ} d(k);
//   3. the first τ whose d′ falls under an absolute threshold, walked down to
//      the bottom of its dip;
//   4. parabolic interpolation around that dip for a fractional period.
// The cross term of step 1 is one correlation (`vDSP_conv`); the two energy
// terms come from a running sum of squares, so a 2048-sample frame costs
// well under a millisecond. Voicing is the threshold plus a level gate;
// `KaraokePitchSmoother` then takes a short median, as a light stand-in for
// pYIN's HMM smoothing (Mauch and Dixon 2014; their GPL code is not used).
// research: work/karaoke-mode-renders/round2/research-scoring.md, Algorithms.

/// One analysed frame: the pitch (nil when unvoiced), how clear the period
/// was (1 − d′ at the chosen dip, 0…1) and the frame's RMS level (0…1 FS).
struct KaraokePitchReading: Equatable {
    var hz: Double?
    var clarity: Double
    var rms: Double

    static let silent = KaraokePitchReading(hz: nil, clarity: 0, rms: 0)
}

enum KaraokePitch {
    /// Samples per analysis frame (about 46 ms at 44.1 kHz, 43 ms at 48 kHz):
    /// half of it is the integration window W, which leaves room for periods
    /// down to `lowestHz` at up to 48 kHz.
    static let frameLength = 2048
    /// Seconds between frames (the hop): 10 ms, as CREPE and pYIN use.
    static let hopSeconds = 0.010
    /// The lowest and highest pitch searched: a low bass E2 (82 Hz) with room
    /// below, to a soprano's C6 (1047 Hz) with a little room above.
    static let lowestHz = 65.0
    static let highestHz = 1100.0
    /// YIN's absolute threshold on d′. The paper finds 0.10–0.15 best; the
    /// upper end keeps a singer voiced through a noisy mic channel. Pure
    /// noise rarely dips under 0.5.
    static let threshold = 0.15
    /// Below this RMS (about −54 dBFS) a frame is silence, whatever its shape.
    static let silenceRMS = 0.002

    /// The pitch of `frame` (mono samples at `sampleRate`). Pure: the same
    /// samples give the same reading. Any frame length of at least 256 works;
    /// `frameLength` is the intended one.
    static func analyse(_ frame: [Float], sampleRate: Double) -> KaraokePitchReading {
        let n = frame.count
        guard n >= 256, sampleRate > 0 else { return .silent }
        var rmsValue: Float = 0
        vDSP_rmsqv(frame, 1, &rmsValue, vDSP_Length(n))
        let rms = Double(rmsValue)
        guard rms.isFinite else { return .silent }

        let window = n / 2
        let tauMin = max(2, Int((sampleRate / highestHz).rounded(.down)))
        let tauMax = min(window - 1, Int((sampleRate / lowestHz).rounded(.up)))
        guard tauMax > tauMin + 2 else { return KaraokePitchReading(hz: nil, clarity: 0, rms: rms) }

        // Cross term r(τ) = Σ_{j<W} x_j·x_{j+τ}, τ = 0…tauMax. vDSP_conv with a
        // positive filter stride correlates: it reads tauMax + W samples (< n).
        var cross = [Float](repeating: 0, count: tauMax + 1)
        frame.withUnsafeBufferPointer { x in
            vDSP_conv(x.baseAddress!, 1, x.baseAddress!, 1, &cross, 1, vDSP_Length(tauMax + 1), vDSP_Length(window))
        }
        // Energy terms from a running sum of squares (in Double, so long sums
        // don't lose the small differences).
        var squares = [Double](repeating: 0, count: n + 1)
        for index in 0..<n { squares[index + 1] = squares[index] + Double(frame[index]) * Double(frame[index]) }
        let e0 = squares[window]

        // d′(τ), the cumulative mean normalised difference.
        var normalised = [Double](repeating: 1, count: tauMax + 1)
        var running = 0.0
        for tau in 1...tauMax {
            let energy = squares[tau + window] - squares[tau]
            let difference = max(0, e0 + energy - 2 * Double(cross[tau]))
            running += difference
            normalised[tau] = running > 0 ? difference * Double(tau) / running : 1
        }

        // The first dip under the threshold, walked to its bottom; failing
        // that, the deepest point (reported as clarity, unvoiced).
        var chosen: Int?
        var tau = tauMin
        while tau <= tauMax {
            if normalised[tau] < threshold {
                // The bottom of this dip: the lowest point while d′ stays
                // under the threshold (noise ripples on the dip's slope would
                // stop a plain downhill walk early).
                var bottom = tau
                while tau + 1 <= tauMax && normalised[tau + 1] < threshold {
                    tau += 1
                    if normalised[tau] < normalised[bottom] { bottom = tau }
                }
                chosen = bottom
                break
            }
            tau += 1
        }
        guard let best = chosen else {
            let deepest = normalised[tauMin...tauMax].min() ?? 1
            return KaraokePitchReading(hz: nil, clarity: max(0, min(1, 1 - deepest)), rms: rms)
        }
        let clarity = max(0, min(1, 1 - normalised[best]))
        guard rms >= silenceRMS else { return KaraokePitchReading(hz: nil, clarity: clarity, rms: rms) }

        // Parabolic interpolation through the dip and its neighbours.
        var period = Double(best)
        if best > 1 && best < tauMax {
            let a = normalised[best - 1], b = normalised[best], c = normalised[best + 1]
            let curve = a - 2 * b + c
            if curve > 1e-12 { period += max(-0.5, min(0.5, 0.5 * (a - c) / curve)) }
        }
        let hz = sampleRate / period
        guard hz >= lowestHz * 0.97, hz <= highestHz * 1.03 else {
            return KaraokePitchReading(hz: nil, clarity: clarity, rms: rms)
        }
        return KaraokePitchReading(hz: hz, clarity: clarity, rms: rms)
    }

    /// Cents from `reference` to `hz` (1200 per octave).
    static func cents(_ hz: Double, from reference: Double) -> Double {
        1200 * log2(hz / reference)
    }

    /// The fractional MIDI note of `hz`: 69 + 12·log2(hz / 440), so A4 =
    /// 440 Hz = 69 and C4 = 261.63 Hz = 60.
    static func midi(_ hz: Double) -> Double {
        69 + 12 * log2(hz / 440)
    }

    /// The pitch (Hz) of a fractional MIDI note.
    static func hz(midi: Double) -> Double {
        440 * pow(2, (midi - 69) / 12)
    }
}

// MARK: - Smoothing

/// A short running median over the raw readings' pitch, with octave slips
/// folded back (YIN's typical slip is to twice or half the period, for one
/// or two frames). A new octave that lasts `octaveAccept` frames in a row is
/// taken as sung, not a slip: the frames folded on the way are unfolded, so
/// a legato octave leap shows as a leap. It also holds voicing back until two
/// frames in a row agree, so one stray frame in a breath doesn't count as
/// singing. Not thread-safe: one per stream.
struct KaraokePitchSmoother {
    /// Frames in the median (50 ms at the 10 ms hop).
    static let window = 5
    /// A new pitch this close (cents) to an octave of the recent median is
    /// taken as an octave slip and folded back...
    static let octaveTolerance = 60.0
    /// ...unless the octave lasts this many frames in a row (30 ms).
    static let octaveAccept = 3

    /// The window's pitches as used (folded) and as read (raw).
    private var recent: [(used: Double?, raw: Double?)] = []
    private var voicedRun = 0
    /// Frames in a row an octave off the median, and which way (+1 up, −1 down).
    private var octaveRun = 0
    private var octaveSide = 0

    mutating func reset() { recent.removeAll(); voicedRun = 0; octaveRun = 0; octaveSide = 0 }

    /// The smoothed reading for `reading`, the newest frame.
    mutating func push(_ reading: KaraokePitchReading) -> KaraokePitchReading {
        var hz = reading.hz
        let history = recent.compactMap(\.used)
        var side = 0
        if let raw = hz, history.count >= 3 {
            let away = KaraokePitch.cents(raw, from: Self.median(history))
            if abs(away - 1200) < Self.octaveTolerance { side = 1 }
            else if abs(away + 1200) < Self.octaveTolerance { side = -1 }
        }
        if side != 0, let raw = hz {
            octaveRun = side == octaveSide ? octaveRun + 1 : 1
            octaveSide = side
            if octaveRun >= Self.octaveAccept {
                // The new octave has lasted: it was sung. Unfold the frames
                // folded on the way, so the median moves with it.
                for index in recent.indices.suffix(octaveRun - 1) { recent[index].used = recent[index].raw }
                octaveRun = 0
                octaveSide = 0
            } else {
                hz = side > 0 ? raw / 2 : raw * 2
            }
        } else {
            octaveRun = 0
            octaveSide = 0
        }
        recent.append((hz, reading.hz))
        if recent.count > Self.window { recent.removeFirst(recent.count - Self.window) }
        voicedRun = hz == nil ? 0 : voicedRun + 1
        guard hz != nil, voicedRun >= 2 else { return KaraokePitchReading(hz: nil, clarity: reading.clarity, rms: reading.rms) }
        let voiced = recent.compactMap(\.used)
        return KaraokePitchReading(hz: Self.median(voiced), clarity: reading.clarity, rms: reading.rms)
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
