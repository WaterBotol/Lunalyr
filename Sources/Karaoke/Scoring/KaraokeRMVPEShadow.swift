import CoreML
import Foundation

/// A test build's second way of hearing, for the December 2026 trial: RMVPE
/// (Wei et al., Interspeech 2023; RVC's weights, MIT) reads the singing's
/// pitch from the mix and from SCNet's vocal beside SwiftF0, for the frame
/// dump alone. Nothing it hears is kept, learned or scored.
///
/// The model is not in the app: it is read from
/// Debug/RMVPE.mlpackage (compiled once beside it) while the dump is on, and
/// without it there is no shadow. Raw 16 kHz samples go in, 512 frames of
/// 10 ms at a time; pieces overlap and their edges go, so the network's
/// padding and its GRU starting over never touch what is kept.
final class KaraokeRMVPEShadow {
    struct Frame: Equatable {
        /// Seconds from the stretch's first sample.
        var time: Double
        var mixHz: Float, mixPeak: Float
        var voiceHz: Float, voicePeak: Float
    }

    static let rate = 16_000.0
    static let hop = 160
    static let frames = 512
    static let samples = (frames - 1) * hop
    /// Frames let go at each inner edge of a piece.
    static let edge = 64

    private let model: MLModel
    private var mix: Stream
    private var voice: Stream

    /// Nil where the model isn't in `folder` or doesn't load.
    init?(folder: URL? = KaraokeRMVPEShadow.folder) {
        guard let folder, let model = Self.loaded(from: folder), let mix = Stream(), let voice = Stream() else { return nil }
        self.model = model
        self.mix = mix
        self.voice = voice
    }

    /// SCNet's next piece (44.1 kHz): the mix and the vocal made from it.
    func push(mix x: [Float], voice v: [Float]) {
        mix.push(x, model)
        voice.push(v, model)
    }

    /// The stretch ended: its frames, and a fresh start.
    func finish() -> [Frame] {
        mix.finish(model)
        voice.finish(model)
        let made = zip(mix.out, voice.out).map {
            Frame(time: $0.time, mixHz: $0.hz, mixPeak: $0.peak, voiceHz: $1.hz, voicePeak: $1.peak)
        }
        mix = Stream() ?? mix
        voice = Stream() ?? voice
        return made
    }

    // MARK: The model

    private static let lock = NSLock()
    private static var cached: [String: MLModel?] = [:]

    static var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Lunalyr/Debug", isDirectory: true)
    }

    private static func loaded(from folder: URL) -> MLModel? {
        lock.lock(); defer { lock.unlock() }
        if let known = cached[folder.path] { return known }
        cached[folder.path] = .some(nil)
        let package = folder.appendingPathComponent("RMVPE.mlpackage")
        let compiled = folder.appendingPathComponent("RMVPE.mlmodelc")
        let files = FileManager.default
        do {
            if !files.fileExists(atPath: compiled.path) {
                guard files.fileExists(atPath: package.path) else { return nil }
                let made = try MLModel.compileModel(at: package)
                try files.moveItem(at: made, to: compiled)
            }
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .cpuAndGPU
            cached[folder.path] = try MLModel(contentsOf: compiled, configuration: configuration)
            KaraokeLog.event("tune learning: RMVPE hears beside SwiftF0 (frame dump only)")
        } catch {
            KaraokeLog.event("tune learning: RMVPE didn't load (\(error.localizedDescription))")
        }
        return cached[folder.path] ?? nil
    }

    // MARK: One way in

    private final class Stream {
        let resampler: KaraokeMonoResampler
        /// 16 kHz samples from sample `start` of the stretch.
        var buffer: [Float] = []
        var start = 0
        var first = true
        var out: [(time: Double, hz: Float, peak: Float)] = []

        init?() {
            guard let resampler = KaraokeMonoResampler(from: KaraokeSongVoice.rate, to: KaraokeRMVPEShadow.rate) else { return nil }
            self.resampler = resampler
        }

        func push(_ x: [Float], _ model: MLModel) {
            buffer += resampler.push(x)
            while buffer.count >= KaraokeRMVPEShadow.samples { run(model, last: false) }
        }

        func finish(_ model: MLModel) {
            buffer += resampler.finish()
            if buffer.count > KaraokeRMVPEShadow.hop { run(model, last: true) }
            buffer.removeAll()
        }

        private func run(_ model: MLModel, last: Bool) {
            let shadow = KaraokeRMVPEShadow.self
            var chunk = Array(buffer.prefix(shadow.samples))
            let real = chunk.count
            if real < shadow.samples { chunk += [Float](repeating: 0, count: shadow.samples - real) }
            // The model wants [-1, 1]; a clipped peak barely matters to pitch.
            chunk = chunk.map { max(-1, min(1, $0)) }
            let low = first ? 0 : shadow.edge
            let high = last ? min(shadow.frames, (real - 1) / shadow.hop + 1) : shadow.frames - shadow.edge
            if let salience = Self.salience(model, chunk), low < high {
                for index in low..<high {
                    let row = salience[(index * 360)..<((index + 1) * 360)]
                    let (hz, peak) = Self.decode(row)
                    out.append((Double(start + index * shadow.hop) / shadow.rate, hz, peak))
                }
            }
            let advance = (shadow.frames - 2 * shadow.edge) * shadow.hop
            if !last {
                buffer.removeFirst(min(advance, buffer.count))
                start += advance
            }
            first = false
        }

        private static func salience(_ model: MLModel, _ chunk: [Float]) -> [Float]? {
            let input = MLMultiArray(MLShapedArray<Float>(scalars: chunk, shape: [1, chunk.count]))
            guard let given = try? MLDictionaryFeatureProvider(dictionary: ["audio": input]),
                  let made = try? model.prediction(from: given),
                  let array = made.featureValue(for: "salience")?.multiArrayValue else { return nil }
            let scalars: [Float]
            switch array.dataType {
            case .float32: scalars = MLShapedArray<Float>(array).scalars
            #if arch(arm64)
            case .float16 where ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 15, minorVersion: 0, patchVersion: 0)):
                if #available(macOS 15, *) { scalars = MLShapedArray<Float16>(array).scalars.map(Float.init) } else { return nil }
            #endif
            default: scalars = (0..<array.count).map { array[$0].floatValue }
            }
            return scalars.count == KaraokeRMVPEShadow.frames * 360 ? scalars : nil
        }

        /// RMVPE's own reading: the weighted cents of the nine bins around
        /// the strongest; no threshold (the trial sweeps it later).
        static func decode(_ row: ArraySlice<Float>) -> (hz: Float, peak: Float) {
            let base = row.startIndex
            var best = 0, peak: Float = -1
            for (index, value) in row.enumerated() where value > peak { best = index; peak = value }
            var weighted: Float = 0, total: Float = 0
            for index in max(0, best - 4)...min(359, best + 4) {
                let value = row[base + index]
                weighted += value * (20 * Float(index) + 1997.3794)
                total += value
            }
            guard total > 0 else { return (0, peak) }
            return (10 * powf(2, weighted / total / 1200), peak)
        }
    }
}
