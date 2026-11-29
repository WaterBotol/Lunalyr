import Accelerate
import Foundation

// MARK: - Karaoke scoring, Key fit: the song's key and chords, from its sound
//
// Lunalyr has no melody data, but the Mac plays the song (over AirPlay to the
// Mac, or in a browser), and the visualisers' system-audio capture already
// hears it. From that sound this works out which notes fit: the key and the
// chord under each moment. It never reads the singer.
//
//   1. Mono, low-passed and resampled to `analysisRate` (11,025 Hz).
//   2. Every `hopLength` samples (about 100 ms), a 4096-sample Hann window
//      (about 370 ms; bins 2.7 Hz apart, so semitones separate down to the
//      65 Hz floor) and an FFT. Only spectral peaks count (local maxima
//      within `peakFloor` of the strongest, placed by parabolic
//      interpolation): at 65 Hz the Hann main lobe spans ±1.4 semitones, so
//      raw bins would smear a bass note into its neighbours.
//   3. Each peak from `lowestHz` to `highestHz`, log-compressed relative to
//      the frame's strongest, log(1 + `compression`·|X|/max), so a loud bass
//      or the vocal doesn't swamp the rest at any volume, goes into a
//      120-bin pitch-class profile (10 cents a bin), and its tuning (cents
//      from A440's semitones) into a phasor.
//   4. At the song's end (`Track`): the song's tuning, then 12-bin chroma
//      centred on the song's own semitones; the key from Krumhansl–Kessler
//      profiles over a two-sided exponential window (15 s each side); the
//      chords from 24 major/minor triad templates plus no-chord, smoothed
//      by a Viterbi pass with a cost for changing chord.
//
// The analysis is pure and deterministic: tests feed it synthetic chords.
// Nothing is recorded: each window is reduced to 120 numbers and dropped.

/// A key: its tonic (pitch class, 0 = C) and mode.
struct KaraokeKey: Hashable {
    var tonic: Int
    var minor: Bool

    static let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    /// The 24 keys: the majors from C, then the minors from C.
    static let all: [KaraokeKey] = (0..<24).map { KaraokeKey(tonic: $0 % 12, minor: $0 >= 12) }

    var name: String { Self.names[tonic] + (minor ? " minor" : " major") }
    /// The scale's pitch classes: major, or natural minor (the raised 7th of
    /// harmonic minor comes in as a tone of the V chord when it sounds).
    var scale: Set<Int> {
        Set((minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]).map { ($0 + tonic) % 12 })
    }
}

/// A major or minor triad.
struct KaraokeChord: Hashable {
    var root: Int
    var minor: Bool

    /// The 24 triads: the majors from C, then the minors from C.
    static let all: [KaraokeChord] = (0..<24).map { KaraokeChord(root: $0 % 12, minor: $0 >= 12) }

    var name: String { KaraokeKey.names[root] + (minor ? "m" : "") }
    var tones: Set<Int> { [root, (root + (minor ? 3 : 4)) % 12, (root + 7) % 12] }
}

enum KaraokeHarmony {
    // MARK: Constants (build notes: round2/build-notes/scoring.md, "Key fit")

    /// The analysis rate: enough for `highestHz`, and slow enough that a
    /// 4096-sample window resolves semitones at `lowestHz`.
    static let analysisRate = 11_025.0
    static let windowLength = 4_096
    /// 1102 samples: 99.95 ms.
    static let hopLength = 1_102
    static var hopSeconds: Double { Double(hopLength) / analysisRate }
    /// The low-pass taken before resampling (8th-order Butterworth).
    static let lowPassHz = 4_500.0
    /// The bins folded into pitch classes: C2 (65.4 Hz) to B6 (1976 Hz).
    static let lowestHz = 65.0
    static let highestHz = 2_000.0
    /// Log compression of each peak, relative to the frame's strongest:
    /// log(1 + compression·|X|/max). A third harmonic at 1/3 counts 0.6 of
    /// its fundamental; a peak 40 dB down, 0.04.
    static let compression = 10.0
    /// Peaks more than 40 dB under the frame's strongest are left out, and
    /// so are peaks under `peakProminence` times the mean magnitude of the
    /// ±`prominenceBins` around them (noise and hiss): a white-noise bin
    /// passes about once in a thousand.
    static let peakFloor: Float = 0.01
    static let peakProminence: Float = 3
    static let prominenceBins = 16
    /// A frame with fewer peaks than this has sound but no pitch content:
    /// its chroma is empty (no chord).
    static let minimumPeaks = 3
    /// A window under this RMS (about −60 dBFS) is silence: no chroma.
    static let silenceRMS: Float = 0.001
    /// Bins per semitone in the stored profile (120 a frame).
    static let profileBinsPerSemitone = 10
    static var profileBins: Int { 12 * profileBinsPerSemitone }
    /// The song's tuning is used when its phasor is at least this coherent
    /// (resultant length over total weight); otherwise A440.
    static let tuningMinimumStrength = 0.1
    /// A gap this long (s) in the stamps starts the frames over.
    static let resync = 0.25

    /// Time constant (s) of the key's exponential window, each side (about
    /// 30 s in all): wide enough to settle, short enough to follow a change
    /// of key within about 10 s.
    static let keySeconds = 15.0
    /// The share of the key's chroma taken from the chords found (`keyChroma`).
    static let keyChordShare = 0.75
    /// Chord likelihoods: softmax(similarity / temperature). The no-chord
    /// template is flat, less `noChordBias`.
    static let chordTemperature = 0.05
    static let noChordBias = 0.1
    /// Changing chord costs this many nats in the Viterbi pass: a chord
    /// must beat the held one by 0.1 in similarity for about 0.4 s to take
    /// over, and a blip must do so for about 0.8 s to survive (two changes).
    static let chordChangeCost = 8.0
    /// A gap this long (s) between frames (a pause, a seek) starts the chord
    /// path afresh.
    static let chordBreak = 1.0
    /// A moment's chord confidence: the chosen chord's softmax probability,
    /// averaged over this centred window (s).
    static let chordConfidenceWindow = 0.8

    /// Krumhansl–Kessler probe-tone profiles (1982), from the tonic.
    static let majorProfile = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    static let minorProfile = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    // MARK: One frame

    /// What one window leaves behind: its time (the window's centre, on
    /// whatever clock the caller stamps), its level, the pitch-class profile
    /// (empty when silent) and the tuning phasor.
    struct Frame: Equatable {
        var time: Double
        var rms: Float
        /// `profileBins` bins from C, 10 cents each; empty when silent.
        var profile: [Float]
        /// Σ w·cos and Σ w·sin of each peak's offset from A440's nearest
        /// semitone (2π per semitone), and Σ w; w = the peak's compressed weight.
        var tuning: SIMD3<Double>

        var silent: Bool { profile.isEmpty }
    }

    /// Turns 4096-sample windows at `analysisRate` into frames. vDSP, with
    /// its buffers made once. Not thread-safe: one per stream.
    final class Analyser {
        private let log2n = vDSP_Length(12)
        private let setup: FFTSetup
        private let window: [Float]
        private var real = [Float](repeating: 0, count: KaraokeHarmony.windowLength / 2)
        private var imaginary = [Float](repeating: 0, count: KaraokeHarmony.windowLength / 2)
        private var windowed = [Float](repeating: 0, count: KaraokeHarmony.windowLength)
        private var magnitudes = [Float](repeating: 0, count: KaraokeHarmony.windowLength / 2)
        private var sums = [Float](repeating: 0, count: KaraokeHarmony.windowLength / 2)
        /// The bins searched for peaks (one bin of room each side).
        private let firstBin: Int
        private let lastBin: Int

        init() {
            let n = KaraokeHarmony.windowLength
            guard let setup = vDSP_create_fftsetup(12, FFTRadix(kFFTRadix2)) else {
                fatalError("Could not make the FFT setup.")
            }
            self.setup = setup
            window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
            let binHz = KaraokeHarmony.analysisRate / Double(n)
            let side = KaraokeHarmony.prominenceBins
            firstBin = max(side + 1, Int((KaraokeHarmony.lowestHz / binHz).rounded(.down)) - 1)
            lastBin = min(n / 2 - side - 2, Int((KaraokeHarmony.highestHz / binHz).rounded(.up)) + 1)
        }

        deinit { vDSP_destroy_fftsetup(setup) }

        /// One frame from `windowLength` samples at `analysisRate`.
        func frame(_ samples: UnsafePointer<Float>, time: Double) -> Frame {
            let n = KaraokeHarmony.windowLength
            var rms: Float = 0
            vDSP_rmsqv(samples, 1, &rms, vDSP_Length(n))
            guard rms.isFinite, rms >= KaraokeHarmony.silenceRMS else {
                return Frame(time: time, rms: rms.isFinite ? rms : 0, profile: [], tuning: .zero)
            }
            vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(n))
            real.withUnsafeMutableBufferPointer { re in
                imaginary.withUnsafeMutableBufferPointer { im in
                    var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                    windowed.withUnsafeBufferPointer { input in
                        input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    // Bin 0 packs DC and Nyquist; neither is used.
                    vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(n / 2))
                }
            }
            var strongest: Float = 0
            magnitudes.withUnsafeBufferPointer {
                vDSP_maxv($0.baseAddress! + firstBin, 1, &strongest, vDSP_Length(lastBin - firstBin + 1))
            }
            var profile = [Float](repeating: 0, count: KaraokeHarmony.profileBins)
            var tuning = SIMD3<Double>.zero
            guard strongest > 0, strongest.isFinite else { return Frame(time: time, rms: rms, profile: profile, tuning: tuning) }
            let floor = strongest * KaraokeHarmony.peakFloor
            // sums[k − firstBin] = Σ magnitudes over k ± prominenceBins.
            let side = KaraokeHarmony.prominenceBins, span = 2 * side + 1
            magnitudes.withUnsafeBufferPointer { m in
                vDSP_vswsum(m.baseAddress! + firstBin - side, 1, &sums, 1, vDSP_Length(lastBin - firstBin + 1), vDSP_Length(span))
            }
            let prominence = KaraokeHarmony.peakProminence / Float(span)
            var peaks = 0
            let binHz = KaraokeHarmony.analysisRate / Double(n)
            let perSemitone = Double(KaraokeHarmony.profileBinsPerSemitone)
            for k in (firstBin + 1)..<lastBin {
                let b = magnitudes[k]
                guard b > floor, b > magnitudes[k - 1], b >= magnitudes[k + 1],
                      b >= prominence * sums[k - firstBin] else { continue }
                // Parabolic interpolation on log magnitude.
                let la = log(Double(max(magnitudes[k - 1], 1e-12))), lb = log(Double(b))
                let lc = log(Double(max(magnitudes[k + 1], 1e-12)))
                let curve = la - 2 * lb + lc
                let p = curve < 0 ? max(-0.5, min(0.5, 0.5 * (la - lc) / curve)) : 0
                let hz = (Double(k) + p) * binHz
                guard hz >= KaraokeHarmony.lowestHz, hz <= KaraokeHarmony.highestHz else { continue }
                let height = exp(lb - 0.25 * (la - lc) * p) / Double(strongest)
                let weight = log(1 + KaraokeHarmony.compression * height)
                let midi = 69 + 12 * log2(hz / 440)
                // Cents above C, within the octave.
                let fromC = (midi * 100).truncatingRemainder(dividingBy: 1200)
                let cents = fromC < 0 ? fromC + 1200 : fromC
                profile[min(KaraokeHarmony.profileBins - 1, Int(cents / 100 * perSemitone))] += Float(weight)
                let offset = (midi - midi.rounded()) * 2 * .pi
                tuning += SIMD3(weight * cos(offset), weight * sin(offset), weight)
                peaks += 1
            }
            guard peaks >= KaraokeHarmony.minimumPeaks else {
                return Frame(time: time, rms: rms, profile: [Float](repeating: 0, count: KaraokeHarmony.profileBins), tuning: .zero)
            }
            return Frame(time: time, rms: rms, profile: profile, tuning: tuning)
        }

        /// Frames from a whole mono buffer at `analysisRate`, the first
        /// window starting at sample 0 at `start` (tests and benchmarks).
        func frames(_ samples: [Float], start: Double = 0) -> [Frame] {
            let n = KaraokeHarmony.windowLength, hop = KaraokeHarmony.hopLength
            guard samples.count >= n else { return [] }
            var frames: [Frame] = []
            samples.withUnsafeBufferPointer { buffer in
                var offset = 0
                while offset + n <= buffer.count {
                    let time = start + (Double(offset) + Double(n) / 2) / KaraokeHarmony.analysisRate
                    frames.append(frame(buffer.baseAddress! + offset, time: time))
                    offset += hop
                }
            }
            return frames
        }
    }

    // MARK: The live stream

    /// Captured audio in, frames out: downmix to mono, low-pass, resample to
    /// `analysisRate`, cut windows every `hopLength`, and stamp each frame at
    /// its centre on the clock the chunks are stamped with (host seconds).
    /// A change of rate or a gap in the stamps starts over. Not thread-safe.
    final class Stream {
        private let analyser = Analyser()
        private var resampler: Resampler?
        private var pending: [Float] = []
        /// The stamp of `pending[0]`.
        private var pendingStart = 0.0
        /// Where the next chunk should start, on the stamps' clock.
        private var expected: Double?

        init() {}

        func reset() {
            resampler = nil
            pending.removeAll(keepingCapacity: true)
            expected = nil
        }

        /// Frames completed by `count` samples per channel starting at
        /// `start` (s), at `rate`. `right` nil for mono.
        func push(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, count: Int, rate: Double,
                  start: Double) -> [Frame] {
            guard count > 0, rate >= 8_000, rate.isFinite, start.isFinite else { return [] }
            if resampler?.rate != rate || expected.map({ abs(start - $0) > KaraokeHarmony.resync }) ?? true {
                reset()
                resampler = Resampler(rate: rate)
            }
            expected = start + Double(count) / rate
            var mono = [Float](repeating: 0, count: count)
            if let right {
                var half: Float = 0.5
                vDSP_vasm(left, 1, right, 1, &half, &mono, 1, vDSP_Length(count))
            } else {
                mono.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: left, count: count) }
            }
            let resampled = resampler!.push(mono)
            // Pending empties only on a reset, when the first output falls on
            // the chunk's first sample.
            if pending.isEmpty { pendingStart = start }
            pending += resampled
            var frames: [Frame] = []
            let n = KaraokeHarmony.windowLength, hop = KaraokeHarmony.hopLength
            while pending.count >= n {
                let time = pendingStart + Double(n) / 2 / KaraokeHarmony.analysisRate
                frames.append(pending.withUnsafeBufferPointer { analyser.frame($0.baseAddress!, time: time) })
                pending.removeFirst(hop)
                pendingStart += Double(hop) / KaraokeHarmony.analysisRate
            }
            return frames
        }
    }

    /// Low-pass (8th-order Butterworth at `lowPassHz`, vDSP biquads), then
    /// linear interpolation to `analysisRate`. Streams: state carries over
    /// between chunks.
    struct Resampler {
        let rate: Double
        private var filter: vDSP.Biquad<Float>?
        private let step: Double
        /// The next output's position, in input samples from the start of the
        /// next chunk (−1…0 reaches back to `previous`).
        private var position = 0.0
        private var previous: Float = 0
        init(rate: Double) {
            self.rate = rate
            step = rate / KaraokeHarmony.analysisRate
            // Butterworth Q values for four 2nd-order sections (8th order).
            let qs = [0.50980, 0.60134, 0.89998, 2.56292]
            var coefficients: [Double] = []
            let w0 = 2 * Double.pi * min(KaraokeHarmony.lowPassHz, rate * 0.45) / rate
            for q in qs {
                let alpha = sin(w0) / (2 * q), c = cos(w0)
                let a0 = 1 + alpha
                coefficients += [(1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0]
            }
            filter = step > 1.0001 ? vDSP.Biquad(coefficients: coefficients, channelCount: 1, sectionCount: 4, ofType: Float.self) : nil
        }

        mutating func push(_ input: [Float]) -> [Float] {
            guard !input.isEmpty else { return [] }
            let filtered = filter != nil ? filter!.apply(input: input) : input
            var output: [Float] = []
            output.reserveCapacity(Int(Double(filtered.count) / step) + 2)
            let last = Double(filtered.count - 1)
            while position <= last {
                let index = Int(position.rounded(.down))
                let fraction = Float(position - Double(index))
                let a = index < 0 ? previous : filtered[index]
                let b = index + 1 <= filtered.count - 1 ? filtered[index + 1] : a
                output.append(a + (b - a) * fraction)
                position += step
            }
            position -= Double(filtered.count)
            previous = filtered[filtered.count - 1]
            return output
        }
    }

    // MARK: The song

    /// One moment of the song: its key and chord, each with a confidence.
    struct Moment: Equatable {
        /// The frame's centre (song seconds, once the feed has mapped it).
        var time: Double
        /// Nil for silence or no chord.
        var chord: KaraokeChord?
        /// 0…1: the chord's probability, averaged over `chordConfidenceWindow`.
        var chordConfidence: Double
        var key: KaraokeKey?
        /// The key profile's correlation with the accumulated chroma (−1…1).
        var keyConfidence: Double
        var silent: Bool
    }

    /// The song's harmony, worked out from all its frames at once (so the
    /// chord smoothing and the key window are centred, not late).
    struct Track: Equatable {
        /// In time order.
        let moments: [Moment]
        /// The chroma of each moment (unit length; zero when silent).
        let chroma: [[Double]]
        /// The song's tuning (cents from A440), and the key of the whole song.
        let tuning: Double
        let key: KaraokeKey?
        let keyConfidence: Double
        /// Frames that heard sound.
        var audibleCount: Int { moments.filter { !$0.silent }.count }

        init(frames source: [Frame]) {
            let frames = source.filter { $0.time.isFinite }.sorted { $0.time < $1.time }
            // Tuning.
            let sum = frames.reduce(SIMD3<Double>.zero) { $0 + $1.tuning }
            let strength = sum.z > 0 ? (sum.x * sum.x + sum.y * sum.y).squareRoot() / sum.z : 0
            let tuning = strength >= KaraokeHarmony.tuningMinimumStrength ? atan2(sum.y, sum.x) / (2 * .pi) * 100 : 0
            self.tuning = tuning
            let chroma = frames.map { KaraokeHarmony.chroma($0, tuning: tuning) }
            self.chroma = chroma
            let chords = KaraokeHarmony.chords(chroma, times: frames.map(\.time))
            // Key: the whole song, and a two-sided exponential window per
            // frame, from chroma cleaned by the chords found (see `keyChroma`).
            let keyChroma = chroma.indices.map { KaraokeHarmony.keyChroma(chroma[$0], chord: chords[$0].chord,
                                                                          confidence: chords[$0].confidence) }
            let keys = KaraokeHarmony.keys(keyChroma, times: frames.map(\.time))
            let whole = KaraokeHarmony.key(of: keyChroma.reduce(into: [Double](repeating: 0, count: 12)) { total, c in
                for i in 0..<12 { total[i] += c[i] }
            })
            key = whole?.key
            keyConfidence = whole?.correlation ?? 0
            moments = frames.indices.map { index in
                Moment(time: frames[index].time, chord: chords[index].chord, chordConfidence: chords[index].confidence,
                       key: keys[index]?.key, keyConfidence: keys[index]?.correlation ?? 0, silent: frames[index].silent)
            }
        }

        /// The moments inside `range`, by binary search.
        func moments(in range: ClosedRange<Double>) -> ArraySlice<Moment> {
            var low = 0, high = moments.count
            while low < high {
                let mid = (low + high) / 2
                if moments[mid].time < range.lowerBound { low = mid + 1 } else { high = mid }
            }
            var end = low
            while end < moments.count && moments[end].time <= range.upperBound { end += 1 }
            return moments[low..<end]
        }
    }

    /// 12-bin chroma from a frame's profile, centred on the song's own
    /// semitones, unit length (zeros when silent).
    static func chroma(_ frame: Frame, tuning: Double) -> [Double] {
        var chroma = [Double](repeating: 0, count: 12)
        guard !frame.silent else { return chroma }
        let width = 100 / Double(profileBinsPerSemitone)
        for (bin, value) in frame.profile.enumerated() {
            let cents = (Double(bin) + 0.5) * width - tuning
            let semitone = Int((cents / 100).rounded())
            chroma[((semitone % 12) + 12) % 12] += Double(value)
        }
        let length = chroma.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 0 ? chroma.map { $0 / length } : chroma
    }

    /// The chroma the key is judged on: `keyChordShare` of it the found
    /// chord's tones (by its confidence), the rest the frame's own chroma.
    /// Raw chroma carries every note's harmonics (a root's 5th harmonic is
    /// its major third, which pulls minor keys major, and doubled thirds pull
    /// a major key to its mediant minor); the chords' tones don't.
    static func keyChroma(_ chroma: [Double], chord: KaraokeChord?, confidence: Double) -> [Double] {
        guard let chord else { return chroma.map { $0 * (1 - keyChordShare) } }
        let weight = keyChordShare * max(0, min(1, confidence)) / 3.0.squareRoot()
        var result = chroma.map { $0 * (1 - keyChordShare) }
        for tone in chord.tones { result[tone] += weight }
        return result
    }

    /// The best of the 24 keys for `chroma` (any scale), with its Pearson
    /// correlation; nil when there is nothing to judge.
    static func key(of chroma: [Double]) -> (key: KaraokeKey, correlation: Double)? {
        guard chroma.count == 12, chroma.contains(where: { $0 > 0 }) else { return nil }
        var best: (key: KaraokeKey, correlation: Double)?
        for key in KaraokeKey.all {
            let profile = key.minor ? minorProfile : majorProfile
            let rotated = (0..<12).map { profile[(($0 - key.tonic) % 12 + 12) % 12] }
            let r = pearson(chroma, rotated)
            if best == nil || r > best!.correlation { best = (key, r) }
        }
        return best
    }

    /// Each frame's key over a two-sided exponential window (`keySeconds`
    /// each side), so the start of the song is judged on what follows too.
    static func keys(_ chroma: [[Double]], times: [Double]) -> [(key: KaraokeKey, correlation: Double)?] {
        let n = chroma.count
        guard n > 0 else { return [] }
        var forward = [[Double]](repeating: [Double](repeating: 0, count: 12), count: n)
        var backward = forward
        for i in 0..<n {
            let decay = i > 0 ? exp(-max(0, times[i] - times[i - 1]) / keySeconds) : 0
            for p in 0..<12 { forward[i][p] = (i > 0 ? forward[i - 1][p] * decay : 0) + chroma[i][p] }
        }
        for i in stride(from: n - 1, through: 0, by: -1) {
            let decay = i < n - 1 ? exp(-max(0, times[i + 1] - times[i]) / keySeconds) : 0
            for p in 0..<12 { backward[i][p] = (i < n - 1 ? backward[i + 1][p] * decay : 0) + chroma[i][p] }
        }
        return (0..<n).map { i in key(of: (0..<12).map { forward[i][$0] + backward[i][$0] - chroma[i][$0] }) }
    }

    /// The 24 triads' similarities (cosine, 0…1) and no-chord's, for one chroma.
    static func similarities(_ chroma: [Double]) -> [Double] {
        let length = chroma.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length > 0 else { return [Double](repeating: 0, count: 24) + [1] }
        var result = KaraokeChord.all.map { chord in chord.tones.reduce(0) { $0 + chroma[$1] } / (3.0.squareRoot() * length) }
        result.append(chroma.reduce(0, +) / (12.0.squareRoot() * length) - noChordBias)
        return result
    }

    /// The chord of each frame (nil = no chord) and its confidence: a
    /// Viterbi path over the 25 states, `chordChangeCost` for a change, and
    /// a fresh start after a `chordBreak` gap.
    static func chords(_ chroma: [[Double]], times: [Double]) -> [(chord: KaraokeChord?, confidence: Double)] {
        let n = chroma.count, states = 25
        guard n > 0 else { return [] }
        var emissions = [[Double]](repeating: [], count: n)
        var probabilities = [[Double]](repeating: [], count: n)
        for i in 0..<n {
            let e = similarities(chroma[i]).map { $0 / chordTemperature }
            emissions[i] = e
            let top = e.max() ?? 0
            let exps = e.map { exp($0 - top) }
            let total = exps.reduce(0, +)
            probabilities[i] = exps.map { $0 / total }
        }
        var score = emissions[0]
        var back = [[Int]](repeating: [Int](repeating: 0, count: states), count: n)
        for i in 1..<n {
            let fresh = times[i] - times[i - 1] > chordBreak
            let best = score.indices.max { score[$0] < score[$1] } ?? 0
            var next = [Double](repeating: 0, count: states)
            for s in 0..<states {
                let stay = score[s], change = score[best] - (fresh ? 0 : chordChangeCost)
                if stay >= change { next[s] = stay + emissions[i][s]; back[i][s] = s }
                else { next[s] = change + emissions[i][s]; back[i][s] = best }
            }
            // Keep the numbers small.
            let top = next.max() ?? 0
            score = next.map { $0 - top }
        }
        var path = [Int](repeating: 0, count: n)
        path[n - 1] = score.indices.max { score[$0] < score[$1] } ?? 24
        for i in stride(from: n - 1, to: 0, by: -1) { path[i - 1] = back[i][path[i]] }
        let half = chordConfidenceWindow / 2
        var low = 0, high = 0
        return (0..<n).map { i in
            while times[low] < times[i] - half { low += 1 }
            while high + 1 < n && times[high + 1] <= times[i] + half { high += 1 }
            let state = path[i]
            let confidence = (low...high).reduce(0) { $0 + probabilities[$1][state] } / Double(high - low + 1)
            return (state < 24 ? KaraokeChord.all[state] : nil, confidence)
        }
    }

    static func pearson(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(a.count)
        let ma = a.reduce(0, +) / n, mb = b.reduce(0, +) / n
        var ab = 0.0, aa = 0.0, bb = 0.0
        for i in a.indices {
            ab += (a[i] - ma) * (b[i] - mb)
            aa += (a[i] - ma) * (a[i] - ma)
            bb += (b[i] - mb) * (b[i] - mb)
        }
        return aa > 0 && bb > 0 ? ab / (aa * bb).squareRoot() : 0
    }
}
