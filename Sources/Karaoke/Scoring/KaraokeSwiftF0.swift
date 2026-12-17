import Accelerate
import AVFoundation
import Foundation

// MARK: - Karaoke: SwiftF0, the pitch of SCNet's vocal for learning
//
// SwiftF0 0.3.0 (Lars Nieradzik, https://github.com/lars76/swift-f0, MIT;
// ThirdParty/SwiftF0/SOURCE.md) is a small pitch network: 16 kHz in, a pitch
// and a confidence every 16 ms out. Learning a tune runs it on SCNet's vocal
// stem in place of YIN and its gates (`KaraokeStemPitch`). In an offline
// trial on SCNet's stems of synthetic singers over a band it found the right
// pitch on 71 / 66 / 52 % of sung frames at +6 / 0 / −6 dB, where YIN and
// its gates found 64 / 57 / 45 %, with 99 % of what either kept right
// (side-session notes, SWIFTF0-TRIAL.md). Most of the gain is on vibrato
// and glides, which YIN's 80 ms steadiness gate threw away.
//
// Rebuilt here from the ONNX graph with Accelerate, matching ONNX Runtime
// (KaraokeSwiftF0Tests). Per frame: three centred spectra (1024, 2048 and
// 512 samples, periodic Hann, zero padding) through the graph's sparse
// filterbanks to 128 bands each, ln(x + 1e-8); a 2-D CNN over [3 × 128 ×
// time]: a stem, six residual blocks with frequency dilations 1, 17, 27,
// 40, 48 and 2, and a head on bands 0–95 giving 95 log-spaced pitch logits
// (decoded by a softmax over the 3 bins round the largest) and, through a
// small convolution over time, a confidence. A hop whose own samples peak
// under 1e-3 has confidence 0, as the package's own code says.
//
// The weights (103 KB, Sources/Resources/SwiftF0.weights) are the ONNX
// initialisers, written once by ThirdParty/SwiftF0/convert.py; its header
// says the layout. Convolutions run as one matrix product per kernel tap on
// activations laid out [channel][band][time] with a zero column at each end
// of time, so no im2col copy is made: a stream keeps about 3 MB.

/// SwiftF0's weights, read once; immutable, so shared across threads.
final class KaraokeSwiftF0 {
    static let rate = 16_000.0
    static let hop = 256
    static let hopSeconds = Double(hop) / rate
    static let bands = 128
    static let bins = 95
    /// The frames each side of a frame that it depends on, at most: six
    /// convolutions over time to the pitch, seven to the confidence.
    static let halo = 8
    /// Frame k's longest spectrum reads samples 256k − 1024 ..< 256k + 1024.
    static let reach = 1_024
    /// A hop peaking under this is silence: confidence 0.
    static let silencePeak: Float = 1e-3
    /// Frames worked out at once (plus `halo` each side).
    static let tile = 96
    /// The floats in the weights file.
    static let count = 25_772

    /// The app's, or nil if the weights can't be read.
    static let shared: KaraokeSwiftF0? = Bundle.main.url(forResource: "SwiftF0", withExtension: "weights")
        .flatMap { try? KaraokeSwiftF0(url: $0) }

    enum Failure: Error { case format }

    /// A convolution, its weights packed per kernel tap: [ky][kx][out][in].
    struct Conv {
        var taps: [Float]
        var bias: [Float]
        var cout: Int, cin: Int, kh: Int, kw: Int
        var dh: Int, padTop: Int, padBottom: Int, padLeft: Int

        func height(_ h: Int) -> Int { h + padTop + padBottom - dh * (kh - 1) }
    }

    /// One spectrum: its size, window, FFT and filterbank (`starts` index
    /// `taps`, a band's run of bins and weights).
    struct Bank {
        var n: Int
        var window: [Float]
        var starts: [Int]
        var bins: [Int]
        var weights: [Float]
    }

    let stem: Conv, blocks: [(Conv, Conv)], head: Conv, pitch: Conv, confidence: Conv, overTime: Conv, out: Conv
    let banks: [Bank]
    /// ln(Hz) of the 95 bins: 46.875 · (2093.75 / 46.875)^(i/94).
    let logHz: [Double]
    private let setups: [Int: FFTSetup]

    convenience init(url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        guard data.count == 12 + 4 * Self.count, data.prefix(4) == Data("SwF0".utf8) else { throw Failure.format }
        let words: [UInt32] = data.subdata(in: 4..<12).withUnsafeBytes { raw in
            (0..<2).map { UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) }
        }
        guard words[0] == 1, words[1] == UInt32(Self.count) else { throw Failure.format }
        let all: [Float] = data.subdata(in: 12..<data.count).withUnsafeBytes { raw in
            (0..<Self.count).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        }
        var at = 0
        func take(_ n: Int) -> [Float] {
            defer { at += n }
            return Array(all[at..<(at + n)])
        }
        func conv(_ cout: Int, _ cin: Int, _ kh: Int, _ kw: Int, dh: Int = 1, top: Int = 0, bottom: Int = 0, left: Int = 0) -> Conv {
            let w = take(cout * cin * kh * kw)
            var taps = [Float](repeating: 0, count: w.count)
            for co in 0..<cout {
                for ci in 0..<cin {
                    for ky in 0..<kh {
                        for kx in 0..<kw {
                            let from = ((co * cin + ci) * kh + ky) * kw + kx
                            let to = ((ky * kw + kx) * cout + co) * cin + ci
                            taps[to] = w[from]
                        }
                    }
                }
            }
            return Conv(taps: taps, bias: take(cout), cout: cout, cin: cin, kh: kh, kw: kw, dh: dh, padTop: top, padBottom: bottom, padLeft: left)
        }
        stem = conv(12, 3, 3, 3, top: 1, bottom: 1, left: 1)
        var blocks: [(Conv, Conv)] = []
        for (kh, kw, dh) in [(7, 3, 1), (7, 1, 17), (5, 1, 27), (3, 1, 40), (3, 1, 48), (7, 3, 2)] {
            let pad = dh * (kh - 1) / 2
            let a = conv(12, 12, kh, kw, dh: dh, top: pad, bottom: pad, left: kw / 2)
            let b = conv(12, 12, kh, kw, dh: dh, top: pad, bottom: pad, left: kw / 2)
            blocks.append((a, b))
        }
        self.blocks = blocks
        head = conv(4, 12, 3, 3, top: 1, bottom: 0, left: 1)
        pitch = conv(1, 4, 1, 1)
        confidence = conv(4, 4, 5, 1, top: 2, bottom: 2)
        overTime = conv(16, 5, 1, 3, left: 1)
        out = conv(1, 16, 1, 1)
        var banks: [Bank] = []
        var setups: [Int: FFTSetup] = [:]
        for (n, taps) in [(1_024, 1_032), (2_048, 2_036), (512, 539)] {
            let index = take(taps), weight = take(taps)
            var columns = [[(bin: Int, weight: Float)]](repeating: [], count: Self.bands)
            for (i, w) in zip(index, weight) {
                let flat = Int(i)
                guard flat >= 0, flat / Self.bands <= n / 2 else { throw Failure.format }
                columns[flat % Self.bands].append((flat / Self.bands, w))
            }
            var starts = [0], bins: [Int] = [], weights: [Float] = []
            for column in columns {
                bins += column.map(\.bin)
                weights += column.map(\.weight)
                starts.append(bins.count)
            }
            let window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
            banks.append(Bank(n: n, window: window, starts: starts, bins: bins, weights: weights))
            guard let setup = vDSP_create_fftsetup(vDSP_Length(n.trailingZeroBitCount), FFTRadix(kFFTRadix2)) else { throw Failure.format }
            setups[n] = setup
        }
        self.banks = banks
        self.setups = setups
        let low = log(46.875), high = log(2_093.75)
        logHz = (0..<Self.bins).map { low + (high - low) * Double($0) / Double(Self.bins - 1) }
        guard at == Self.count else { throw Failure.format }
    }

    deinit { for setup in setups.values { vDSP_destroy_fftsetup(setup) } }

    /// A frame's pitch (Hz) and confidence (0…1).
    struct Estimate: Equatable {
        var hz: Double
        var confidence: Double
    }

    /// Every frame k (centred on sample 256·k) of 16 kHz mono `x`, all at
    /// once: what the stream gives, pushed in one piece.
    func detect(_ x: [Float]) -> [Estimate] {
        let stream = Stream(model: self)
        return stream.push(x) + stream.finish()
    }

    // MARK: A stream

    /// 16 kHz in, in pieces of any size, each frame out as soon as the audio
    /// it depends on (`halo`, `reach`) has come; the same as `detect` on the
    /// whole. Keeps only what the next frames need. Not thread-safe.
    final class Stream {
        let model: KaraokeSwiftF0
        private let work: Workspace
        /// The audio from sample `base` on.
        private var samples: [Float] = []
        private var base = 0
        /// The frames given out.
        private(set) var done = 0

        init(model: KaraokeSwiftF0) {
            self.model = model
            work = Workspace(frames: KaraokeSwiftF0.tile + 2 * KaraokeSwiftF0.halo)
        }

        /// The frames these samples complete.
        func push(_ x: [Float]) -> [Estimate] {
            samples += x
            let available = base + samples.count
            // Frame k is ready once (k + halo)·hop + reach samples are here.
            let ready = (available - KaraokeSwiftF0.reach) / KaraokeSwiftF0.hop - KaraokeSwiftF0.halo + 1
            guard ready > done else { return [] }
            let found = analyse(done..<ready, end: nil)
            done = ready
            let keep = max(0, (done - KaraokeSwiftF0.halo) * KaraokeSwiftF0.hop - KaraokeSwiftF0.reach)
            if keep - base > 4 * KaraokeSwiftF0.reach {
                samples.removeFirst(keep - base)
                base = keep
            }
            return found
        }

        /// The rest: the audio ended. The stream starts over after.
        func finish() -> [Estimate] {
            let available = base + samples.count
            defer {
                samples = []
                base = 0
                done = 0
            }
            let total = max(1, available / KaraokeSwiftF0.hop)
            guard available > 0, total > done else { return [] }
            return analyse(done..<total, end: total)
        }

        private func sample(_ k: Int) -> Float {
            let i = k - base
            return i >= 0 && i < samples.count ? samples[i] : 0
        }

        /// Frames `range`; `end` is the frame count once the audio ended.
        private func analyse(_ range: Range<Int>, end: Int?) -> [Estimate] {
            var found: [Estimate] = []
            found.reserveCapacity(range.count)
            for from in stride(from: range.lowerBound, to: range.upperBound, by: KaraokeSwiftF0.tile) {
                let to = min(range.upperBound, from + KaraokeSwiftF0.tile)
                found += tile(from..<to, end: end ?? Int.max)
            }
            return found
        }

        /// The peak of frame k's own hop.
        private func peak(_ k: Int) -> Float {
            var high: Float = 0
            for j in (k * KaraokeSwiftF0.hop)..<((k + 1) * KaraokeSwiftF0.hop) { high = max(high, abs(sample(j))) }
            return high
        }

        private func tile(_ frames: Range<Int>, end: Int) -> [Estimate] {
            let peaks = frames.map(peak)
            // A silent stretch (a piece passed over as not sung): nothing to hear.
            guard peaks.contains(where: { $0 >= KaraokeSwiftF0.silencePeak }) else {
                return [Estimate](repeating: Estimate(hz: 0, confidence: 0), count: frames.count)
            }
            let model = self.model, work = self.work
            let halo = KaraokeSwiftF0.halo
            let lo = frames.lowerBound - halo, t = frames.count + 2 * halo
            let width = t + 2
            work.prepare(width: width)
            // Columns 1...t are frames lo..<lo + t; those outside the audio are zero throughout.
            let live = (max(lo, 0) - lo)..<(min(lo + t, end) - lo)
            features(lo: lo, t: t, live: live)
            var h = KaraokeSwiftF0.bands
            model.convolve(model.stem, work.features.data, h: h, stride: h * width, width: width, into: work.a.data)
            work.finish(work.a.data, rows: 12 * h, width: width, live: live, relu: true)
            for (first, second) in model.blocks {
                model.convolve(first, work.a.data, h: h, stride: h * width, width: width, into: work.b.data)
                work.finish(work.b.data, rows: 12 * h, width: width, live: live, relu: true)
                model.convolve(second, work.b.data, h: h, stride: h * width, width: width, into: work.c.data)
                vDSP_vadd(work.a.data, 1, work.c.data, 1, work.a.data, 1, vDSP_Length(12 * h * width))
                work.finish(work.a.data, rows: 12 * h, width: width, live: live, relu: true)
            }
            // The head reads bands 0..<96.
            h = model.convolve(model.head, work.a.data, h: 96, stride: KaraokeSwiftF0.bands * width, width: width, into: work.head.data)
            work.finish(work.head.data, rows: 4 * h, width: width, live: live, relu: true)
            model.convolve(model.pitch, work.head.data, h: h, stride: h * width, width: width, into: work.logits.data)
            model.convolve(model.confidence, work.head.data, h: h, stride: h * width, width: width, into: work.b.data)
            // Over time: each channel's largest over the bins, and the mean of the features.
            let summary = work.c.data
            for channel in 0..<4 {
                let row = summary + channel * width
                let rows = work.b.data + channel * h * width
                row.update(from: rows, count: width)
                for r in 1..<h { vDSP_vmax(row, 1, rows + r * width, 1, row, 1, vDSP_Length(width)) }
            }
            let mean = summary + 4 * width
            mean.update(from: work.features.data, count: width)
            for r in 1..<(3 * KaraokeSwiftF0.bands) { vDSP_vadd(mean, 1, work.features.data + r * width, 1, mean, 1, vDSP_Length(width)) }
            var scale = 1 / Float(3 * KaraokeSwiftF0.bands)
            vDSP_vsmul(mean, 1, &scale, mean, 1, vDSP_Length(width))
            work.finish(summary, rows: 5, width: width, live: live, relu: false)
            model.convolve(model.overTime, summary, h: 1, stride: width, width: width, into: work.a.data)
            work.finish(work.a.data, rows: 16, width: width, live: live, relu: true)
            model.convolve(model.out, work.a.data, h: 1, stride: width, width: width, into: work.head.data)
            var found: [Estimate] = []
            found.reserveCapacity(frames.count)
            for (i, frame) in frames.enumerated() {
                let column = frame - lo + 1
                var best = 0
                var top = -Float.infinity
                for r in 0..<KaraokeSwiftF0.bins {
                    let value = work.logits.data[r * width + column]
                    if value > top { top = value; best = r }
                }
                var sum = 0.0, weighted = 0.0
                for r in max(0, best - 1)...min(KaraokeSwiftF0.bins - 1, best + 1) {
                    let w = exp(Double(work.logits.data[r * width + column]) - Double(top))
                    sum += w
                    weighted += w * model.logHz[r]
                }
                let logit = Double(work.head.data[column])
                let confidence = peaks[i] < KaraokeSwiftF0.silencePeak ? 0 : 1 / (1 + exp(-logit))
                found.append(Estimate(hz: exp(weighted / sum), confidence: confidence))
            }
            return found
        }

        /// The log band energies of frames lo..<lo + t, [spectrum][band][column].
        private func features(lo: Int, t: Int, live: Range<Int>) {
            let work = self.work, model = self.model
            let width = t + 2
            for (channel, bank) in model.banks.enumerated() {
                let n = bank.n, half = n / 2
                guard let setup = model.setups[n] else { continue }
                for f in live {
                    let start = (lo + f) * KaraokeSwiftF0.hop - half
                    for j in 0..<n { work.frame[j] = sample(start + j) * bank.window[j] }
                    work.frame.withUnsafeBufferPointer { frame in
                        work.re.withUnsafeMutableBufferPointer { re in
                            work.im.withUnsafeMutableBufferPointer { im in
                                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                                frame.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                                    vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                                }
                                vDSP_fft_zrip(setup, &split, 1, vDSP_Length(n.trailingZeroBitCount), FFTDirection(FFT_FORWARD))
                            }
                        }
                    }
                    work.magnitude[0] = abs(work.re[0]) / 2
                    work.magnitude[half] = abs(work.im[0]) / 2
                    for k in 1..<half { work.magnitude[k] = (work.re[k] * work.re[k] + work.im[k] * work.im[k]).squareRoot() / 2 }
                    for band in 0..<KaraokeSwiftF0.bands {
                        var s: Float = 0
                        for tap in bank.starts[band]..<bank.starts[band + 1] { s += work.magnitude[bank.bins[tap]] * bank.weights[tap] }
                        work.features.data[(channel * KaraokeSwiftF0.bands + band) * width + f + 1] = log(s + 1e-8)
                    }
                }
            }
        }
    }

    /// [cout][hout][width] = `c` over [cin][h][width] whose channels are
    /// `stride` apart; time is kept, the zero columns at each end padding it.
    /// One matrix product per kernel tap, over the rows that tap reaches.
    @discardableResult
    func convolve(_ c: Conv, _ input: UnsafeMutablePointer<Float>, h: Int, stride: Int, width: Int,
                  into output: UnsafeMutablePointer<Float>) -> Int {
        let hout = c.height(h)
        let plane = hout * width
        for co in 0..<c.cout {
            var bias = c.bias[co]
            vDSP_vfill(&bias, output + co * plane, 1, vDSP_Length(plane))
        }
        c.taps.withUnsafeBufferPointer { taps in
            for ky in 0..<c.kh {
                // Output row y reads input row y + shift.
                let shift = ky * c.dh - c.padTop
                let first = max(0, -shift), last = min(hout, h - shift)
                guard last > first else { continue }
                for kx in 0..<c.kw {
                    let a = taps.baseAddress! + (ky * c.kw + kx) * c.cout * c.cin
                    let b = input + (first + shift) * width + (kx - c.padLeft)
                    let n = (last - first) * width
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(c.cout), Int32(n), Int32(c.cin), 1,
                                a, Int32(c.cin), b, Int32(stride), 1, output + first * width, Int32(plane))
                }
            }
        }
        return hout
    }

    // MARK: Buffers

    /// A stream's buffers, made once.
    final class Workspace {
        /// Floats with one zero float before and after (a tap one column
        /// before the first row, or after the last, reads it).
        final class Buffer {
            let storage: UnsafeMutablePointer<Float>
            let data: UnsafeMutablePointer<Float>
            let count: Int
            init(_ count: Int) {
                self.count = count
                storage = .allocate(capacity: count + 2)
                storage.initialize(repeating: 0, count: count + 2)
                data = storage + 1
            }
            deinit { storage.deallocate() }
        }

        let features, a, b, c, head, logits: Buffer
        var frame: [Float], re: [Float], im: [Float], magnitude: [Float]

        init(frames: Int) {
            let width = frames + 2
            features = Buffer(3 * KaraokeSwiftF0.bands * width)
            a = Buffer(12 * KaraokeSwiftF0.bands * width)
            b = Buffer(12 * KaraokeSwiftF0.bands * width)
            c = Buffer(12 * KaraokeSwiftF0.bands * width)
            head = Buffer(4 * KaraokeSwiftF0.bins * width)
            logits = Buffer(KaraokeSwiftF0.bins * width)
            frame = [Float](repeating: 0, count: 2_048)
            re = [Float](repeating: 0, count: 1_024)
            im = re
            magnitude = [Float](repeating: 0, count: 1_025)
        }

        /// Clears the features for a tile `width` columns wide.
        func prepare(width: Int) {
            features.data.update(repeating: 0, count: 3 * KaraokeSwiftF0.bands * width)
        }

        /// After a convolution: ReLU, and zero in the end columns and in the
        /// frames outside the audio (`live` columns, counted from 0, are in).
        func finish(_ x: UnsafeMutablePointer<Float>, rows: Int, width: Int, live: Range<Int>, relu: Bool) {
            if relu {
                var zero: Float = 0
                vDSP_vthr(x, 1, &zero, x, 1, vDSP_Length(rows * width))
            }
            for r in 0..<rows {
                let row = x + r * width
                row[0] = 0
                row[width - 1] = 0
                for f in 0..<live.lowerBound { row[f + 1] = 0 }
                for f in live.upperBound..<(width - 2) { row[f + 1] = 0 }
            }
        }
    }
}
