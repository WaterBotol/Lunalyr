import Accelerate
import AVFoundation
import CoreML
import Foundation

// MARK: - Karaoke: the song's vocal, taken out of the mix for learning
//
// Learning a tune (`KaraokeTuneLearner`) can wait a few seconds for a better
// vocal than Apple's isolation gives live: SCNet (Tong et al. 2024), a music
// separator, run on this Mac's GPU. The song is taken in 11 s pieces as it
// plays, each a quarter over the next and cross-faded, so no more than those
// seconds of sound are ever in memory. Measured on tunes known beforehand
// (work/melody-trial/README.md): 68 to 76 % of the sung notes right, where
// Apple's isolation gives 8 to 45 %. A piece takes 0.2 s of an M5 Pro's GPU.
//
// The 32-bit model: the 16-bit one loses quality on the GPU, and on the
// processor it takes 1.5 GB. Never the Neural Engine, which takes minutes to
// load it.
// Once it has worked out a piece, Core ML keeps about 900 MB of the GPU's
// buffers for as long as the model is loaded, while a piece takes 0.4 s and
// a load 0.02 s once the first is done. So the model is loaded for each
// piece and let go after it (KaraokeSongVoiceTests measures it).
// Intel Macs, and a Mac whose GPU fails or is too slow, keep to Apple's.

/// Takes the vocal out of one `KaraokeSongVoice.segment` of 44.1 kHz stereo
/// levelled to unit RMS; mono out.
protocol KaraokeVocalModel: AnyObject {
    func vocal(left: [Float], right: [Float]) throws -> [Float]
}

/// SCNet's vocal stem. STFT and levels as its model card says: 4096/1024,
/// rectangular, centred with reflection, normalised.
final class KaraokeSCNet: KaraokeVocalModel {
    static let fft = 4_096, hop = 1_024, frames = 476, bins = 2_049
    static let padded = (frames - 1) * hop

    enum Failure: Error { case output }

    private let url: URL
    private let configuration: MLModelConfiguration
    /// The model loaded to see that it can be, until the first piece.
    private var loaded: MLModel?
    private let transform: STFT

    /// Nil where it can't or shouldn't run.
    init?() {
        #if arch(arm64)
        guard let url = Bundle.main.url(forResource: "SCNet", withExtension: "mlmodelc") else { return nil }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        guard let model = try? MLModel(contentsOf: url, configuration: configuration), let transform = STFT() else { return nil }
        self.url = url
        self.configuration = configuration
        loaded = model
        self.transform = transform
        #else
        return nil
        #endif
    }

    /// The model, its buffers and its output live only while a piece is
    /// worked out.
    func vocal(left: [Float], right: [Float]) throws -> [Float] {
        try autoreleasepool {
            let model = try loaded ?? MLModel(contentsOf: url, configuration: configuration)
            loaded = nil
            return try vocal(left: left, right: right, model: model)
        }
    }

    private func vocal(left: [Float], right: [Float], model: MLModel) throws -> [Float] {
        let size = Self.bins * Self.frames
        let input = try MLMultiArray(shape: [1, 4, Self.bins as NSNumber, Self.frames as NSNumber], dataType: .float32)
        for (channel, samples) in [left, right].enumerated() {
            let spectrum = transform.forward(samples)
            input.withUnsafeMutableBytes { raw, strides in
                let start = raw.bindMemory(to: Float.self).baseAddress!
                for (part, values) in [spectrum.real, spectrum.imaginary].enumerated() {
                    for bin in 0..<Self.bins {
                        let row = start + (channel * 2 + part) * strides[1] + bin * strides[2]
                        for frame in 0..<Self.frames { row[frame * strides[3]] = values[bin * Self.frames + frame] }
                    }
                }
            }
        }
        let features = try MLDictionaryFeatureProvider(dictionary: ["spec": input])
        guard let output = try model.prediction(from: features).featureValue(for: "stems")?.multiArrayValue,
              output.dataType == .float32, output.shape == [1, 16, Self.bins as NSNumber, Self.frames as NSNumber] else { throw Failure.output }
        let strides = output.strides.map(\.intValue)
        // Drums, bass, other, vocals; each left and right, real and imaginary.
        var parts = [[Float]](repeating: [Float](repeating: 0, count: size), count: 2)
        output.withUnsafeBytes { raw in
            let start = raw.bindMemory(to: Float.self).baseAddress!
            for part in 0..<2 {
                for bin in 0..<Self.bins {
                    let l = start + (12 + part) * strides[1] + bin * strides[2], r = l + 2 * strides[1]
                    for frame in 0..<Self.frames {
                        parts[part][bin * Self.frames + frame] = (l[frame * strides[3]] + r[frame * strides[3]]) / 2
                    }
                }
            }
        }
        let voice = Array(transform.inverse(real: parts[0], imaginary: parts[1]).prefix(left.count))
        guard voice.allSatisfy(\.isFinite) else { throw Failure.output }
        return voice
    }

    /// One piece's spectrum and back, rows of bins.
    final class STFT {
        private let fft: vDSP.FFT<DSPSplitComplex>

        init?() {
            guard let fft = vDSP.FFT(log2n: vDSP_Length(KaraokeSCNet.fft.trailingZeroBitCount), radix: .radix2, ofType: DSPSplitComplex.self)
            else { return nil }
            self.fft = fft
        }

        /// `samples` up to `padded`, followed by silence.
        func forward(_ samples: [Float]) -> (real: [Float], imaginary: [Float]) {
            let half = KaraokeSCNet.fft / 2, frames = KaraokeSCNet.frames, length = KaraokeSCNet.padded
            var x = Array(samples.prefix(length))
            x += [Float](repeating: 0, count: length - x.count)
            var y = [Float](x[1...half].reversed())
            y += x
            y += x[(length - 1 - half)..<(length - 1)].reversed()
            var real = [Float](repeating: 0, count: KaraokeSCNet.bins * frames), imaginary = real
            var re = [Float](repeating: 0, count: half), im = re
            // vDSP's is twice the DFT; normalised by √4096.
            let scale = Float(0.5 / 64)
            for frame in 0..<frames {
                let at = frame * KaraokeSCNet.hop
                for i in 0..<half { re[i] = y[at + 2 * i]; im[i] = y[at + 2 * i + 1] }
                run(&re, &im, forward: true)
                real[frame] = re[0] * scale
                real[half * frames + frame] = im[0] * scale
                for bin in 1..<half {
                    real[bin * frames + frame] = re[bin] * scale
                    imaginary[bin * frames + frame] = im[bin] * scale
                }
            }
            return (real, imaginary)
        }

        /// `padded` samples.
        func inverse(real: [Float], imaginary: [Float]) -> [Float] {
            let half = KaraokeSCNet.fft / 2, frames = KaraokeSCNet.frames, length = KaraokeSCNet.padded
            var y = [Float](repeating: 0, count: length + KaraokeSCNet.fft), weight = y
            var re = [Float](repeating: 0, count: half), im = re
            let scale = Float(64.0 / 4096)
            for frame in 0..<frames {
                let at = frame * KaraokeSCNet.hop
                re[0] = real[frame]
                im[0] = real[half * frames + frame]
                for bin in 1..<half { re[bin] = real[bin * frames + frame]; im[bin] = imaginary[bin * frames + frame] }
                run(&re, &im, forward: false)
                for i in 0..<half { y[at + 2 * i] += re[i] * scale; y[at + 2 * i + 1] += im[i] * scale }
                for i in 0..<KaraokeSCNet.fft { weight[at + i] += 1 }
            }
            return (half..<(half + length)).map { y[$0] / weight[$0] }
        }

        private func run(_ re: inout [Float], _ im: inout [Float], forward: Bool) {
            re.withUnsafeMutableBufferPointer { r in
                im.withUnsafeMutableBufferPointer { i in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    if forward { fft.forward(input: split, output: &split) } else { fft.inverse(input: split, output: &split) }
                }
            }
        }
    }
}

/// 44.1 kHz stereo in, the vocal and the mix it came from out, aligned and
/// some seconds later. Not thread-safe.
final class KaraokeSongVoice {
    static let rate = 44_100.0
    /// 11 s, and how far on the next piece begins.
    static let segment = 485_100
    static let stride = segment * 3 / 4
    /// Quieter than this (RMS) there is nothing to take out.
    static let silence: Float = 0.0005

    struct Piece: Equatable { var voice: [Float]; var mix: [Float] }

    private let model: KaraokeVocalModel
    /// The sound from sample `start` on.
    private var left: [Float] = [], right: [Float] = []
    private(set) var start = 0
    /// What the pieces so far gave from `start` on, and their weights.
    private var voice: [Float] = [], weight: [Float] = []
    /// Whether anything new came since the last piece.
    private var fresh = 0
    /// How long the slowest piece took (s).
    private(set) var slowest = 0.0

    init(model: KaraokeVocalModel) { self.model = model }

    /// `wanted` says whether samples from…to are sung: a piece that isn't is
    /// passed over, its voice silent.
    func push(left l: [Float], right r: [Float], wanted: (Range<Int>) -> Bool) throws -> [Piece] {
        left += l
        right += r
        fresh += l.count
        var pieces: [Piece] = []
        while left.count >= Self.segment {
            try separate(wanted: wanted)
            pieces.append(take(Self.stride))
        }
        return pieces
    }

    /// The rest: the stretch is over.
    func flush(wanted: (Range<Int>) -> Bool) throws -> Piece? {
        guard !left.isEmpty else { return nil }
        if fresh > 0 { try separate(wanted: wanted) }
        return take(left.count)
    }

    private func separate(wanted: (Range<Int>) -> Bool) throws {
        let count = min(left.count, Self.segment)
        fresh = left.count - count
        if voice.count < count {
            voice += [Float](repeating: 0, count: count - voice.count)
            weight += [Float](repeating: 0, count: count - weight.count)
        }
        let l = Array(left[..<count]), r = Array(right[..<count])
        let mix = vDSP.multiply(0.5, vDSP.add(l, r))
        let mean = vDSP.mean(mix), level = vDSP.rootMeanSquare(vDSP.add(-mean, mix))
        guard level > Self.silence, wanted(start..<(start + count)) else { return }
        let rest = [Float](repeating: 0, count: Self.segment - count)
        let began = ProcessInfo.processInfo.systemUptime
        let made = try model.vocal(left: vDSP.multiply(1 / level, vDSP.add(-mean, l)) + rest,
                                   right: vDSP.multiply(1 / level, vDSP.add(-mean, r)) + rest)
        slowest = max(slowest, ProcessInfo.processInfo.systemUptime - began)
        for i in 0..<min(count, made.count) {
            let w = Float(min(i + 1, Self.segment - i)) / Float(Self.segment / 2)
            weight[i] += w
            voice[i] += w * (made[i] * level + mean)
        }
    }

    private func take(_ count: Int) -> Piece {
        let piece = Piece(voice: (0..<count).map { weight[$0] > 0 ? voice[$0] / weight[$0] : 0 },
                          mix: vDSP.multiply(0.5, vDSP.add(left[..<count], right[..<count])))
        left.removeFirst(count)
        right.removeFirst(count)
        voice.removeFirst(count)
        weight.removeFirst(count)
        start += count
        return piece
    }
}

/// Any stereo rate to 44.1 kHz, in order. Not thread-safe.
final class KaraokeStereoResampler {
    let rate: Double
    private let converter: AVAudioConverter?
    private let input: AVAudioFormat, output: AVAudioFormat

    init?(rate: Double) {
        guard let input = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let output = AVAudioFormat(standardFormatWithSampleRate: KaraokeSongVoice.rate, channels: 2) else { return nil }
        self.rate = rate
        self.input = input
        self.output = output
        if rate == KaraokeSongVoice.rate {
            converter = nil
        } else {
            guard let made = AVAudioConverter(from: input, to: output) else { return nil }
            made.sampleRateConverterQuality = AVAudioQuality.high.rawValue
            converter = made
        }
    }

    /// What is ready; some of the newest waits for what follows it.
    func push(left: [Float], right: [Float]) -> (left: [Float], right: [Float]) {
        guard let converter else { return (left, right) }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(left.count)), let channels = buffer.floatChannelData,
              let made = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(Double(left.count) * KaraokeSongVoice.rate / rate) + 1_024)
        else { return ([], []) }
        buffer.frameLength = buffer.frameCapacity
        channels[0].update(from: left, count: left.count)
        channels[1].update(from: right, count: right.count)
        var given = false, result = (left: [Float](), right: [Float]())
        var status = AVAudioConverterOutputStatus.haveData
        while status == .haveData {
            status = converter.convert(to: made, error: nil) { _, state in
                state.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            let count = Int(made.frameLength)
            guard status != .error, count > 0, let data = made.floatChannelData else { break }
            result.left += UnsafeBufferPointer(start: data[0], count: count)
            result.right += UnsafeBufferPointer(start: data[1], count: count)
        }
        return result
    }
}

/// One rate to another, mono, in order, the delay taken out: output sample
/// k is at the time of input sample k·from/to. `finish` gives the last and
/// starts over. Not thread-safe.
final class KaraokeMonoResampler {
    let from: Double, to: Double
    private let converter: AVAudioConverter
    private let input: AVAudioFormat, output: AVAudioFormat

    init?(from: Double, to: Double) {
        guard let input = AVAudioFormat(standardFormatWithSampleRate: from, channels: 1),
              let output = AVAudioFormat(standardFormatWithSampleRate: to, channels: 1),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        self.from = from
        self.to = to
        self.input = input
        self.output = output
        self.converter = converter
    }

    /// What is ready; the newest few samples wait for what follows them.
    func push(_ x: [Float]) -> [Float] { convert(x, ending: false) }

    /// The rest: the sound ended.
    func finish() -> [Float] {
        defer { converter.reset() }
        return convert([], ending: true)
    }

    private func convert(_ x: [Float], ending: Bool) -> [Float] {
        var source: AVAudioPCMBuffer?
        if !x.isEmpty {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(x.count)),
                  let channel = buffer.floatChannelData?[0] else { return [] }
            buffer.frameLength = buffer.frameCapacity
            channel.update(from: x, count: x.count)
            source = buffer
        }
        let capacity = AVAudioFrameCount(Double(x.count) * to / from) + 4_096
        guard let made = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return [] }
        var result: [Float] = []
        while true {
            let status = converter.convert(to: made, error: nil) { _, state in
                if let buffer = source {
                    source = nil
                    state.pointee = .haveData
                    return buffer
                }
                state.pointee = ending ? .endOfStream : .noDataNow
                return nil
            }
            if made.frameLength > 0, let data = made.floatChannelData?[0] {
                result += UnsafeBufferPointer(start: data, count: Int(made.frameLength))
            }
            guard status == .haveData else { break }
        }
        return result
    }
}

/// SCNet's vocal to the frames of a tune by SwiftF0 (`KaraokeSwiftF0`), in
/// place of YIN and its gates (`KaraokeMelody.Tracker`, which Apple's
/// isolation and live scoring keep). A frame counts with SwiftF0's
/// confidence at least `threshold`, or at least `pitched` next to such a
/// frame (`Runs`), and, as with YIN, the voice above
/// `KaraokeMelody.minimumVoiceRMS` and no more than
/// `KaraokeMelody.minimumVoiceMarginDB` under the mix it came from: SwiftF0
/// hears any pitched sound, a synth lead that SCNet lets through too, and
/// the lyric lines' windows (`KaraokeTune.inLines`) keep the breaks out.
/// No steadiness gate: SwiftF0's frames hold through vibrato and glides.
/// 0.85 is from the offline trial (SWIFTF0-TRIAL.md): the most right frames
/// with at most 1 % false pitch on band-only clips and 95 % of those kept
/// right, tuned on five synthetic singers, reported on five others.
/// SwiftF0's confidence depends on loudness, so a quiet song is raised for
/// it (`loudness`).
/// SwiftF0 hears 16 kHz every 16 ms (the network's own hop, not a setting);
/// the rest counts 10 ms frames (`KaraokePitch.hopSeconds`), so each 10 ms
/// frame is the nearest 16 ms one, and its levels are its own, over 2048
/// samples at 44.1 kHz as YIN's are. Frames come about 0.2 s after their
/// sound (SwiftF0 looks 8 frames and a spectrum ahead), or up to 5 s while
/// a run of middling frames waits for a sure one (`Runs`). One stretch at a
/// time: a gap in the stamps, or `flush`, ends it. Not thread-safe.
final class KaraokeStemPitch {
    static let threshold = 0.85
    /// Under this confidence a frame is called unpitched (no pitch given);
    /// between it and `threshold`, not clear enough.
    static let pitched = 0.5
    /// 44.1 kHz samples a 10 ms frame, and around one its levels are taken.
    static let step = 441
    static let window = KaraokePitch.frameLength
    /// SwiftF0 is surer of louder sound: the same six songs played 20 dB
    /// quieter (a music app's own volume reaches the tap) kept up to a fifth
    /// fewer frames. So a piece whose mix is under this RMS (a loud modern
    /// master is 0.25 to 0.45) is raised to it, by at most `mostBoost`, for
    /// SwiftF0 alone; then 99 % of the frames are the same as at full
    /// volume. The level gate still hears the sound as it was.
    static let loudness: Float = 0.3
    static let mostBoost: Float = 30

    private let model: KaraokeSwiftF0
    private var stream: KaraokeSwiftF0.Stream?
    private var resampler: KaraokeMonoResampler?
    /// Host time of the stretch's first sample, and where the next should be.
    private var origin = 0.0
    private var expected: Double?
    /// 44.1 kHz samples of the stretch so far.
    private var received = 0
    /// The voice and the mix from sample `tailBase` on: what levels still to
    /// be worked out need.
    private var voiceTail: [Float] = [], mixTail: [Float] = []
    private var tailBase = 0
    /// The voice's and the mix's RMS of 10 ms frames from `levelBase` on.
    private var levels: [(voice: Double, mix: Double)] = []
    private var levelBase = 0
    /// SwiftF0's 16 ms frames from `estimateBase` on.
    private var estimates: [KaraokeSwiftF0.Estimate] = []
    private var estimateBase = 0
    /// The next 10 ms frame to give out.
    private var next = 0
    private var runs = Runs()

    /// Nil without SwiftF0's weights.
    init?(model: KaraokeSwiftF0? = KaraokeSwiftF0.shared) {
        guard let model else { return nil }
        self.model = model
    }

    /// The 16 ms frame nearest 10 ms frame `j`.
    static func nearest(_ j: Int) -> Int { (5 * j + 4) / 8 }

    /// 44.1 kHz voice and the mix it came from, starting at host time `host`;
    /// the frames now complete.
    func push(voice: [Float], mix: [Float], host: Double) -> [KaraokeMelody.Frame] {
        guard !voice.isEmpty, voice.count == mix.count, host.isFinite else { return [] }
        var out: [KaraokeMelody.Frame] = []
        if let expected, abs(host - expected) > KaraokeMelody.resync { out += flush() }
        if stream == nil {
            guard let resampler = KaraokeMonoResampler(from: KaraokeSongVoice.rate, to: KaraokeSwiftF0.rate) else { return out }
            self.resampler = resampler
            stream = KaraokeSwiftF0.Stream(model: model)
            origin = host
        }
        guard let stream, let resampler else { return out }
        expected = host + Double(voice.count) / KaraokeSongVoice.rate
        voiceTail += voice
        mixTail += mix
        received += voice.count
        measure(ending: false)
        // Played quietly, louder for SwiftF0 alone (`loudness`).
        var input = voice
        let mean = vDSP.mean(mix), square = vDSP.meanSquare(mix)
        let level = max(0, square - mean * mean).squareRoot()
        if level > KaraokeSongVoice.silence, level < Self.loudness {
            input = vDSP.multiply(min(Self.mostBoost, Self.loudness / level), voice)
        }
        estimates += stream.push(resampler.push(input))
        return out + emit(ending: false)
    }

    /// The rest of the stretch.
    func flush() -> [KaraokeMelody.Frame] {
        guard let stream, let resampler else { return [] }
        estimates += stream.push(resampler.finish())
        estimates += stream.finish()
        measure(ending: true)
        let out = emit(ending: true) + runs.end()
        self.stream = nil
        self.resampler = nil
        expected = nil
        received = 0
        voiceTail = []
        mixTail = []
        tailBase = 0
        levels = []
        levelBase = 0
        estimates = []
        estimateBase = 0
        next = 0
        return out
    }

    /// The levels of the 10 ms frames whose window has all come (at the
    /// end, all of them: a frame each 10 ms the stretch lasted).
    private func measure(ending: Bool) {
        let half = Self.window / 2
        var j = levelBase + levels.count
        while ending ? Self.step * j < received : Self.step * j + half <= received {
            let centre = Self.step * j
            let from = max(0, centre - half) - tailBase, to = min(received, centre + half) - tailBase
            var voice: Float = 0, mix: Float = 0
            if to > from {
                voiceTail.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + from, 1, &voice, vDSP_Length(to - from)) }
                mixTail.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + from, 1, &mix, vDSP_Length(to - from)) }
            }
            levels.append((Double(voice), Double(mix)))
            j += 1
        }
        let keep = max(0, Self.step * j - half)
        if keep > tailBase {
            let drop = min(voiceTail.count, keep - tailBase)
            voiceTail.removeFirst(drop)
            mixTail.removeFirst(drop)
            tailBase += drop
        }
    }

    private func emit(ending: Bool) -> [KaraokeMelody.Frame] {
        var out: [KaraokeMelody.Frame] = []
        let known = estimateBase + estimates.count
        while next < levelBase + levels.count, known > 0 {
            var k = Self.nearest(next)
            if ending { k = min(k, known - 1) }
            guard k < known else { break }
            let estimate = estimates[k - estimateBase], level = levels[next - levelBase]
            let made = frame(time: origin + Double(next) * KaraokePitch.hopSeconds, estimate, voice: level.voice, mix: level.mix)
            out += runs.push(made.frame, middling: made.middling)
            next += 1
        }
        levels.removeFirst(next - levelBase)
        levelBase = next
        let keep = min(known, Self.nearest(next))
        if keep > estimateBase {
            estimates.removeFirst(keep - estimateBase)
            estimateBase = keep
        }
        return out
    }

    /// One 10 ms frame: SwiftF0's confidence, then the level gate, as
    /// `KaraokeMelody.Tracker` gates YIN's clarity; `middling`: under
    /// `threshold` but pitched and through the level gate, kept only inside
    /// a run (`Runs`).
    func frame(time: Double, _ estimate: KaraokeSwiftF0.Estimate, voice: Double, mix: Double)
        -> (frame: KaraokeMelody.Frame, middling: Bool) {
        let margin = voice > 0 && mix > 0 ? 20 * log10(voice / mix) : -120
        let sure = estimate.confidence
        let midi = sure >= Self.pitched && estimate.hz > 0 ? KaraokePitch.midi(estimate.hz) : nil
        let reason: KaraokeMelody.Rejection?
        if midi == nil {
            reason = .unpitched
        } else if sure < Self.threshold {
            reason = .clarity
        } else if voice < KaraokeMelody.minimumVoiceRMS {
            reason = .quiet
        } else if margin < KaraokeMelody.minimumVoiceMarginDB {
            reason = .margin
        } else {
            reason = nil
        }
        var frame = KaraokeMelody.Frame(time: time, midi: midi, confidence: 0, confident: false, margin: margin, rejected: reason,
                                        rawHz: Float(estimate.hz), rawSure: Float(sure), rawVoice: Float(voice))
        if reason == nil {
            let clarity = (sure - Self.threshold) / (1 - Self.threshold)
            let level = (margin - KaraokeMelody.minimumVoiceMarginDB) / KaraokeMelody.fullMarginDB
            let blend = 0.5 * max(0, min(1, clarity)) + 0.5 * max(0, min(1, level))
            frame.confidence = max(0.01, min(1, blend))
            frame.confident = true
        }
        let level = voice >= KaraokeMelody.minimumVoiceRMS && margin >= KaraokeMelody.minimumVoiceMarginDB
        return (frame, reason == .clarity && level)
    }

    /// Hysteresis on SwiftF0's confidence: a run of pitched frames counts
    /// from a frame at `threshold` or more, and takes in, before and after
    /// it, the frames of middling confidence (`pitched` or more, through the
    /// level gate) next to it, while the pitch moves under `leap` semitones
    /// from one to the next. SwiftF0 is less sure of a real vocal than of a
    /// clean one: on six real songs through SCNet a third of the frames came
    /// between 0.5 and 0.85, and 0.85 alone kept fewer frames than YIN
    /// through the stem's gates on four of them. On the known-answer trial
    /// (synthetic singer through SCNet, +6 / 0 / −6 dB, three songs) the
    /// right frames rose from 59 to 77 % (YIN through the stem's gates: 67 %),
    /// with 99.3 % of those kept right (YIN: 83 %) and 1.3 % of the unsung
    /// time inside the lines kept (YIN: 12 %). The offline trial's (h).
    struct Runs {
        static let leap = 0.75
        /// The most middling frames waiting for a sure one (5 s).
        static let longest = 500
        /// Middling frames of the run so far, while it has no sure frame.
        private var waiting: [KaraokeMelody.Frame] = []
        private var sure = false
        private var last: Double?

        /// The frames now decided, in order.
        mutating func push(_ frame: KaraokeMelody.Frame, middling: Bool) -> [KaraokeMelody.Frame] {
            guard let midi = frame.midi, frame.confident || middling else { return end() + [frame] }
            var out: [KaraokeMelody.Frame] = []
            if let last, abs(midi - last) > Self.leap { out += end() }
            last = midi
            if frame.confident {
                sure = true
                out += waiting.map(Self.keep)
                waiting.removeAll()
                out.append(frame)
            } else if sure {
                out.append(Self.keep(frame))
            } else {
                waiting.append(frame)
                if waiting.count > Self.longest { out.append(waiting.removeFirst()) }
            }
            return out
        }

        /// The run is over: what waited for a sure frame stays out.
        mutating func end() -> [KaraokeMelody.Frame] {
            defer {
                waiting.removeAll()
                sure = false
                last = nil
            }
            return waiting
        }

        /// A middling frame in a sure run: kept, its confidence from its level alone.
        static func keep(_ frame: KaraokeMelody.Frame) -> KaraokeMelody.Frame {
            var kept = frame
            let level = (frame.margin - KaraokeMelody.minimumVoiceMarginDB) / KaraokeMelody.fullMarginDB
            kept.confidence = max(0.01, min(1, 0.5 * max(0, min(1, level))))
            kept.confident = true
            kept.rejected = nil
            return kept
        }
    }
}

/// One listen of `KaraokeTuneLearner`: the music app's sound in, the notes'
/// frames on the song's clock out. Chunks come on the capture's queue and
/// are worked on here, a few seconds late; `finished()` waits for the last.
final class KaraokeTuneFeed: @unchecked Sendable {
    typealias ModelMaker = () -> KaraokeVocalModel?

    /// What a listen heard, and by which way (`KaraokeTune.hearing`).
    struct Heard {
        var frames: [KaraokeMelody.Frame]; var hearing: Int
        /// A test build's RMVPE frames beside them, at the song's time (the
        /// frame dump alone; `KaraokeRMVPEShadow`).
        var rmvpe: [KaraokeRMVPEShadow.Frame] = []
    }

    /// How SCNet's vocal is heard: by SwiftF0 (`KaraokeStemPitch`), or by
    /// YIN through `gates` (before December 2026; the trial compares them).
    enum StemPitch: Equatable {
        case swiftF0
        case yin(KaraokeMelody.Gates)
    }

    /// `KaraokeTune.hearing` of what SCNet's vocal gives by default: SwiftF0
    /// where its weights load (always, in a whole app), else YIN through the
    /// stem's gates. What the learner asks for and what a feed hears agree.
    static var stemHearing: Int { KaraokeSwiftF0.shared != nil ? KaraokeTune.stemHearing : KaraokeTune.yinStemHearing }

    /// Hands the tracker the voice made beforehand.
    private final class Made: KaraokeVoiceSeparator {
        let sampleRate = KaraokeSongVoice.rate, latency = 0.0
        var next: [Float] = []
        func process(_ input: [Float]) -> [Float] { next }
        func reset() {}
    }

    /// A piece that takes this long (s) can't keep up: one comes every 8.
    static let tooSlow = 8.0
    /// The GPU failed or was too slow: Apple's isolation until the app quits.
    private static let lock = NSLock()
    private static var gaveUp = false
    static var usable: Bool {
        #if arch(arm64)
        lock.lock(); defer { lock.unlock() }
        return !gaveUp
        #else
        return false
        #endif
    }
    /// Forgets that it failed (tests).
    static func tryAgain() { lock.lock(); gaveUp = false; lock.unlock() }
    private static func giveUp(_ why: String) {
        lock.lock(); gaveUp = true; lock.unlock()
        KaraokeLog.event("tune learning: Apple's voice isolation from now on (\(why))")
    }

    private let songTime: KaraokeHarmonyFeed.SongClock
    private let makeModel: ModelMaker?
    private let queue = DispatchQueue(label: "local.verso.karaoke.tune", qos: .utility)
    private let made = Made()
    private let byModel: KaraokeMelody.Tracker
    /// SCNet's vocal by SwiftF0; nil: by `byModel`.
    private let bySwiftF0: KaraokeStemPitch?
    private let byApple: KaraokeMelody.Tracker
    private let state = NSLock()
    // Under `state`.
    private var latency = 0.0
    private var sung: [ClosedRange<Double>]?
    // On `queue`.
    /// Made with the first piece; stays nil where there is none.
    private var model: KaraokeVocalModel?
    private var apple: Bool
    private var resampler: KaraokeStereoResampler?
    private var voice: KaraokeSongVoice?
    /// Sound kept until there is a model, or none.
    private var early: (left: [Float], right: [Float]) = ([], [])
    /// The stretch without a gap being heard: where it begins (host s), its
    /// next chunk, and the samples handed on.
    private var stretch = 0.0
    private var expected: Double?
    private var written = 0
    /// The song's time at each chunk's host time, taken as it came: the
    /// clock can't say it seconds later, after a pause.
    private var marks: [(host: Double, song: Double)] = []
    /// This stretch's frames, and the host time of each: a skip is noticed
    /// late, and what came after it goes (`cut`).
    private var fresh: [(host: Double, frame: KaraokeMelody.Frame)] = []
    /// The stretches before, in song order, each part of the song once.
    private var frames: [KaraokeMelody.Frame] = []
    /// A test build's RMVPE beside SwiftF0, while the frame dump is on; what
    /// it heard, at the song's time, kept as `frames` is.
    private var shadow: KaraokeRMVPEShadow?
    private var shadowTried = false
    private var shadowFrames: [KaraokeRMVPEShadow.Frame] = []

    /// `makeModel` nil: Apple's isolation alone. `stemPitch`: how SCNet's
    /// vocal is heard (Apple's isolation always by YIN and the strict gate);
    /// SwiftF0 without its weights falls back to YIN and the stem's gates.
    init(songTime: @escaping KaraokeHarmonyFeed.SongClock, makeSeparator: @escaping KaraokeHarmonyFeed.SeparatorMaker,
         makeModel: ModelMaker?, stemPitch: StemPitch = .swiftF0) {
        self.songTime = songTime
        self.makeModel = makeModel
        apple = makeModel == nil || !Self.usable
        let made = made
        var gates = KaraokeMelody.Gates.stem
        if case .yin(let chosen) = stemPitch { gates = chosen }
        byModel = KaraokeMelody.Tracker(gates: gates) { _ in made }
        bySwiftF0 = stemPitch == .swiftF0 ? KaraokeStemPitch() : nil
        byApple = KaraokeMelody.Tracker(makeSeparator: makeSeparator)
        modelHearing = bySwiftF0 != nil ? KaraokeTune.stemHearing : gates == .stem ? KaraokeTune.yinStemHearing : 1
    }

    /// `KaraokeTune.hearing` of what SCNet's vocal gives.
    private let modelHearing: Int

    func setLatency(_ seconds: Double) {
        state.lock(); latency = seconds.isFinite ? max(0, min(seconds, 5)) : 0; state.unlock()
    }

    /// The song's sung stretches (the player's time), nil until known:
    /// pieces outside them aren't separated.
    func setSung(_ ranges: [ClosedRange<Double>]?) { state.lock(); sung = ranges; state.unlock() }

    func push(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, count: Int, rate: Double, host: TimeInterval) {
        guard count > 0, rate >= 8_000, rate.isFinite, host.isFinite else { return }
        let l = Array(UnsafeBufferPointer(start: left, count: count))
        let r = right.map { Array(UnsafeBufferPointer(start: $0, count: count)) } ?? l
        state.lock(); let latency = latency; state.unlock()
        // Heard from the speakers `latency` after the tap had it.
        let song = songTime(host + latency)
        queue.async { [self] in hear(l, r, rate: rate, host: host, song: song) }
    }

    /// The song was skipped somewhere after host time `host`, where its sound
    /// is no longer known to be from where the clock said. Told once the
    /// clock is right again: what comes next is a stretch of its own.
    func cut(after host: Double) { queue.async { [self] in end(keeping: host) } }

    /// Everything heard up to host time `host`, once the last of it is worked
    /// out; nil for nothing.
    func finished(at host: Double = .infinity) async -> Heard? {
        await withCheckedContinuation { done in
            queue.async { [self] in
                end(keeping: host)
                done.resume(returning: frames.isEmpty ? nil : Heard(frames: frames, hearing: apple ? 0 : modelHearing, rmvpe: shadowFrames))
                model = nil
            }
        }
    }

    // MARK: On the queue

    private func hear(_ l: [Float], _ r: [Float], rate: Double, host: Double, song: Double?) {
        // Nothing while paused: a gap, as a change of rate is.
        guard let song else { end(); return }
        if resampler?.rate != rate || expected.map({ abs(host - $0) > KaraokeMelody.resync }) ?? true {
            end()
            resampler = KaraokeStereoResampler(rate: rate)
            stretch = host
        }
        expected = host + Double(l.count) / rate
        marks.append((host, song))
        guard let sound = resampler?.push(left: l, right: r), !sound.left.isEmpty else { return }
        if apple { track(apple: sound); return }
        if model == nil {
            early.left += sound.left
            early.right += sound.right
            // Skipped songs never load it.
            if early.left.count >= KaraokeSongVoice.segment { load() }
        } else {
            separate(sound)
        }
    }

    /// The stretch ended: what is left of it is worked out. One too short to
    /// have loaded the model is let go: a skipped song never loads it.
    private func end(keeping host: Double = .infinity) {
        guard expected != nil else { return }
        if let voice {
            do { keep(try voice.flush(wanted: wanted).map { [$0] } ?? []) } catch { failed(error.localizedDescription, keeping: host) }
        }
        clear(keeping: host)
    }

    /// A stretch this short (s) was separated on its own, without the sound
    /// around it: it doesn't replace what was heard there before.
    private static let short = Double(KaraokeSongVoice.segment) / KaraokeSongVoice.rate

    private func clear(keeping host: Double = .infinity) {
        add(byModel.flush() + (bySwiftF0?.flush() ?? []) + byApple.flush())
        keepShadow(keeping: host)
        // What a skip back played again replaces what was heard there.
        let new = fresh.filter { $0.host <= host }.map(\.frame).sorted { $0.time < $1.time }
        fresh.removeAll(keepingCapacity: true)
        if let first = new.first?.time, let last = new.last?.time {
            if last - first >= Self.short || frames.isEmpty {
                frames.removeAll { $0.time >= first && $0.time <= last }
                frames += new
            } else {
                let before = KaraokeTune.stretches(frames.map(\.time))
                frames += new.filter { frame in !before.contains { $0.contains(frame.time) } }
            }
            frames.sort { $0.time < $1.time }
        }
        expected = nil
        early = ([], [])
        voice = nil
        resampler = nil
        written = 0
        marks.removeAll(keepingCapacity: true)
    }

    private func load() {
        let sound = early
        early = ([], [])
        model = Self.usable ? makeModel?() : nil
        if model != nil { separate(sound); return }
        if Self.usable { Self.giveUp("the model didn't load") }
        apple = true
        track(apple: sound)
    }

    private func separate(_ sound: (left: [Float], right: [Float])) {
        guard let model else { return }
        let voice = voice ?? KaraokeSongVoice(model: model)
        self.voice = voice
        do {
            keep(try voice.push(left: sound.left, right: sound.right, wanted: wanted))
            if voice.slowest > Self.tooSlow { failed("\(Int(voice.slowest)) s a piece") }
        } catch { failed(error.localizedDescription) }
    }

    /// The rest of the listen goes by Apple's, as a new stretch; what was
    /// made stays.
    private func failed(_ why: String, keeping host: Double = .infinity) {
        Self.giveUp(why)
        model = nil
        apple = true
        clear(keeping: host)
    }

    private func wanted(_ samples: Range<Int>) -> Bool {
        state.lock(); let sung = sung; state.unlock()
        guard let sung, let from = song(at: time(samples.lowerBound)), let to = song(at: time(samples.upperBound)) else { return true }
        return sung.contains { $0.lowerBound <= max(from, to) && $0.upperBound >= min(from, to) }
    }

    private func keep(_ pieces: [KaraokeSongVoice.Piece]) {
        for piece in pieces {
            let found: [KaraokeMelody.Frame]
            if let bySwiftF0 {
                found = bySwiftF0.push(voice: piece.voice, mix: piece.mix, host: time(written))
            } else {
                made.next = piece.voice
                found = byModel.push(piece.mix, rate: KaraokeSongVoice.rate, host: time(written))
                made.next = []
            }
            written += piece.mix.count
            add(found)
            if !shadowTried {
                shadowTried = true
                shadow = UserDefaults.standard.bool(forKey: KaraokeTuneLearner.dumpKey) ? KaraokeRMVPEShadow() : nil
            }
            shadow?.push(mix: piece.mix, voice: piece.voice)
        }
    }

    private func track(apple sound: (left: [Float], right: [Float])) {
        let mix = vDSP.multiply(0.5, vDSP.add(sound.left, sound.right))
        let found = byApple.push(mix, rate: KaraokeSongVoice.rate, host: time(written))
        written += mix.count
        add(found)
    }

    private func time(_ sample: Int) -> Double { stretch + Double(sample) / KaraokeSongVoice.rate }

    /// The stretch's RMVPE frames, at the song's time, replacing what was
    /// heard there before.
    private func keepShadow(keeping host: Double) {
        guard let shadow else { return }
        let new = shadow.finish().compactMap { frame -> KaraokeRMVPEShadow.Frame? in
            let at = stretch + frame.time
            guard at <= host, let song = song(at: at) else { return nil }
            var moved = frame
            moved.time = song
            return moved
        }.sorted { $0.time < $1.time }
        guard let first = new.first?.time, let last = new.last?.time else { return }
        shadowFrames.removeAll { $0.time >= first && $0.time <= last }
        shadowFrames += new
        shadowFrames.sort { $0.time < $1.time }
    }

    private func add(_ found: [KaraokeMelody.Frame]) {
        for var frame in found {
            let host = frame.time
            guard let song = song(at: host) else { continue }
            frame.time = song
            fresh.append((host, frame))
        }
    }

    private func song(at host: Double) -> Double? {
        guard !marks.isEmpty else { return nil }
        var low = 0, high = marks.count
        while low < high {
            let middle = (low + high) / 2
            if marks[middle].host <= host { low = middle + 1 } else { high = middle }
        }
        let mark = marks[max(0, low - 1)]
        return mark.song + host - mark.host
    }
}
