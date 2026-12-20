import Accelerate
import AudioToolbox
import Foundation
import os

// MARK: - Karaoke scoring, Melody: a reference tune from the song's own vocal
//
// The Mac plays the song with its vocal (fully, or lowered by Apple Music
// Sing). From the same system audio Key fit hears:
//   1. Apple's AUSoundIsolation (HighQualityVoice on macOS 15+, the default
//      Voice model before) keeps the voice and drops most of the band,
//      offline, in 1024-frame blocks: no device, no engine.
//   2. The app's own YIN and smoother (`KaraokePitch`) read the isolated
//      voice every 10 ms, as they read the mic.
//   3. A gate keeps a frame only if it is clearly pitched (clarity at least
//      1 − `KaraokePitch.threshold`), the isolated voice is no more than
//      `minimumVoiceMarginDB` under the mix it came from (a band with no
//      lead comes through about 28 dB down, a sung lead about 0–10 dB), and
//      its pitch holds within `stableCents` for `stableSeconds`. SCNet's
//      vocal for learning is heard by SwiftF0 instead (`KaraokeStemPitch`),
//      or, without it, by YIN through gentler gates (`Gates.stem`).
// research: work/karaoke-mode-renders/round2/research-auto-melody.md (§4, §5).
// YIN on the raw mix calls a band with no lead "voiced" about 26 % of the
// time; the gate is there to reject that.
//
// The isolation model is built for speech: how well it keeps singing is
// unknown until real songs are heard (the per-line log is for that).

/// What isolates the lead voice from a mono stream: Apple's unit in the
/// app, a stand-in in tests.
protocol KaraokeVoiceSeparator: AnyObject {
    var sampleRate: Double { get }
    /// Seconds the output lags the input.
    var latency: Double { get }
    /// The isolated voice for the samples pushed so far, in order, in
    /// whatever blocks are complete: output sample k is the voice of input
    /// sample k − latency·rate.
    func process(_ input: [Float]) -> [Float]
    func reset()
}

/// Apple's AUSoundIsolation, run offline (v2 AudioUnit, a render callback
/// fed from a FIFO): no device, no engine, nothing played.
final class KaraokeSoundIsolation: KaraokeVoiceSeparator {
    static let block = 1_024

    let sampleRate: Double
    private(set) var latency: Double = 0
    /// Whether the HighQualityVoice model is in use (macOS 15+).
    let highQuality: Bool
    private let unit: AudioUnit
    private let source = Source()
    private var sampleTime = 0.0
    private let output: UnsafeMutablePointer<Float>

    /// The samples the render callback reads.
    private final class Source {
        var pending: [Float] = []
        var cursor = 0
    }

    /// Nil when the unit is missing or refuses the format (any error).
    init?(sampleRate: Double) {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_AUSoundIsolation, componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0)
        guard sampleRate >= 8_000, let component = AudioComponentFindNext(nil, &description) else { return nil }
        var made: AudioUnit?
        guard AudioComponentInstanceNew(component, &made) == noErr, let unit = made else { return nil }
        var format = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var maximum = UInt32(4_096)
        var ok = AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, size) == noErr
            && AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, size) == noErr
            && AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maximum, 4) == noErr
        var highQuality = false
        if ok, #available(macOS 15.0, *) {
            highQuality = AudioUnitSetParameter(unit, AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate),
                                                kAudioUnitScope_Global, 0,
                                                AudioUnitParameterValue(kAUSoundIsolationSoundType_HighQualityVoice), 0) == noErr
        }
        self.unit = unit
        self.sampleRate = sampleRate
        self.highQuality = highQuality
        output = .allocate(capacity: Self.block)
        output.initialize(repeating: 0, count: Self.block)
        var callback = AURenderCallbackStruct(inputProc: { refCon, _, _, _, frames, list in
            let source = Unmanaged<Source>.fromOpaque(refCon).takeUnretainedValue()
            guard let list else { return noErr }
            for buffer in UnsafeMutableAudioBufferListPointer(list) {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for j in 0..<Int(frames) {
                    let index = source.cursor + j
                    data[j] = index < source.pending.count ? source.pending[index] : 0
                }
            }
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(source).toOpaque())
        ok = ok && AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                                        UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr
            && AudioUnitInitialize(unit) == noErr
        guard ok else {
            AudioComponentInstanceDispose(unit)
            output.deallocate()
            return nil
        }
        var seconds = Float64(0)
        var latencySize = UInt32(MemoryLayout<Float64>.size)
        if AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &seconds, &latencySize) == noErr,
           seconds.isFinite, seconds >= 0, seconds < 2 {
            latency = seconds
        }
    }

    deinit {
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
        output.deallocate()
    }

    func process(_ input: [Float]) -> [Float] {
        source.pending += input
        var result: [Float] = []
        let block = Self.block
        while source.pending.count - source.cursor >= block {
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1,
                mDataByteSize: UInt32(block * 4), mData: output))
            var flags = AudioUnitRenderActionFlags()
            var stamp = AudioTimeStamp()
            stamp.mFlags = .sampleTimeValid
            stamp.mSampleTime = sampleTime
            let status = AudioUnitRender(unit, &flags, &stamp, 0, UInt32(block), &list)
            if status == noErr {
                result.append(contentsOf: UnsafeBufferPointer(start: output, count: block))
            } else {
                // Keep the stream's length (and timing): silence for a failed block.
                result.append(contentsOf: [Float](repeating: 0, count: block))
            }
            source.cursor += block
            sampleTime += Double(block)
        }
        if source.cursor >= 16 * block {
            source.pending.removeFirst(source.cursor)
            source.cursor = 0
        }
        return result
    }

    func reset() {
        AudioUnitReset(unit, kAudioUnitScope_Global, 0)
        source.pending.removeAll()
        source.cursor = 0
        sampleTime = 0
    }
}

enum KaraokeMelody {
    // MARK: Constants (build notes: round2/build-notes/scoring.md, "Pitch")

    /// A frame of the isolated voice counts only this clear (1 − YIN's d′).
    static var minimumClarity: Double { 1 - KaraokePitch.threshold }
    /// The isolated voice's level against the mix it came from (dB), at
    /// least: a band with no lead leaks through HighQualityVoice about
    /// 28 dB down (research §5c), a lead mixed level with the band gives
    /// about −3 dB, one 6 dB under it about −7 dB. Untuned: the per-line
    /// log reports the margin heard on real songs.
    static let minimumVoiceMarginDB = -15.0
    /// The isolated voice must also be above this RMS (about −54 dBFS).
    static let minimumVoiceRMS = 0.002
    /// A pitch must hold within ±`stableCents` of the run's first frame for
    /// `stableSeconds` before any of it counts.
    static let stableCents = 50.0
    static let stableSeconds = 0.08
    /// Confidence: half from clarity above `minimumClarity`, half from the
    /// margin above `minimumVoiceMarginDB`, full at `fullMarginDB` above it.
    static let fullMarginDB = 15.0
    /// What a frame must pass to count, and how a run of them holds.
    /// `strict` is the gate above, for Apple's isolation (live, and learning
    /// where SCNet can't run): a band leaks through it, so every frame must
    /// be clear on its own and a run is measured against its first frame.
    /// `stem` is for SCNet's vocal stem (`KaraokeTuneFeed`), where the band
    /// is mostly gone and the strict gate threw most of the singing away:
    /// on the owner's 80 tunes a listen kept notes for about 27 % of what it
    /// heard, and in a simulation of the strict gate a note whose frames are
    /// 90 % clear keeps only 72 % of them (side-session notes,
    /// LEARN-TUNES-MODELS.md §1.2–1.3). So, for the stem:
    ///   - hysteresis: a run starts only as clear as before (d′ ≤ 0.15) but
    ///     goes on down to d′ ≤ 0.22, and 6 dB further under the mix;
    ///   - failing frames for up to `bridge` s inside a run don't end it
    ///     (they still count for nothing themselves);
    ///   - steadiness is measured against the median of the run's last
    ///     `medianFrames`, not its first frame, so a glide, a scoop or a wide
    ///     vibrato no longer starts the run over.
    /// Tuned on a synthetic singer (breathy, in a room, a harmony in the
    /// chorus) over a synthetic band through SCNet (KaraokeMelodyTrialTests):
    /// sung frames kept rose from 63 to 81 %, right ones from 59 to 73 %,
    /// and those kept that are right fell from 93 to 90 %. Going on down to
    /// d′ 0.30 (the level `KaraokePitchPath` holds a voice through) took
    /// more octave slips; a 50–60 ms run took frames from the band alone.
    /// The 80 ms run stays.
    struct Gates: Equatable {
        /// Clarity (1 − d′) to start a run, and to stay in one.
        var startClarity: Double
        var keepClarity: Double
        /// The voice's level against the mix (dB) to start a run, and to stay in one.
        var startMarginDB: Double
        var keepMarginDB: Double
        /// Failing frames a run carries through (s); 0: none.
        var bridge: Double
        /// A frame is steady within `stableCents` of the median of the
        /// run's last this many frames; 0: of the run's first frame.
        var medianFrames: Int
        /// A run counts once it has held this long (s).
        var stableSeconds: Double

        static var strict: Gates {
            Gates(startClarity: KaraokeMelody.minimumClarity, keepClarity: KaraokeMelody.minimumClarity,
                  startMarginDB: KaraokeMelody.minimumVoiceMarginDB, keepMarginDB: KaraokeMelody.minimumVoiceMarginDB,
                  bridge: 0, medianFrames: 0, stableSeconds: KaraokeMelody.stableSeconds)
        }

        static var stem: Gates {
            Gates(startClarity: KaraokeMelody.minimumClarity, keepClarity: 0.78,
                  startMarginDB: KaraokeMelody.minimumVoiceMarginDB, keepMarginDB: KaraokeMelody.minimumVoiceMarginDB - 6,
                  bridge: 0.06, medianFrames: 4, stableSeconds: KaraokeMelody.stableSeconds)
        }
    }

    /// Why a frame wasn't kept, for the per-listen log (`KaraokeTune.Diagnosis`).
    enum Rejection: String, CaseIterable, Equatable {
        /// No pitch at all (silence, breath, a consonant).
        case unpitched
        /// A pitch, but not clear enough.
        case clarity
        /// Under `minimumVoiceRMS`.
        case quiet
        /// Too far under the mix it came from.
        case margin
        /// Passed, but its run never held long enough.
        case unsteady
    }

    /// A gap this long (s) in the stamps starts over.
    static let resync = 0.25
    /// How much reference the live board keeps (s).
    static let liveSeconds = 6.0

    /// One 10 ms frame of the reference.
    struct Frame: Equatable {
        /// Host seconds while tracking; song seconds once the feed maps it.
        var time: Double
        /// The isolated voice's pitch (fractional MIDI), nil when unpitched.
        var midi: Double?
        /// 0…1; 0 unless `confident`.
        var confidence: Double
        /// Passed the gate.
        var confident: Bool
        /// Isolated voice against the mix (dB); −120 for silence.
        var margin: Double
        /// Why it isn't confident; nil when it is, or not known.
        var rejected: Rejection? = nil
        /// What SwiftF0 said, whatever the gates made of it (Hz, 0…1), and
        /// the isolated voice's level: kept for `KaraokeTuneLearner`'s
        /// frames dump only.
        var rawHz: Float? = nil
        var rawSure: Float? = nil
        var rawVoice: Float? = nil
    }

    /// The song's reference, in time order.
    struct Reference: Equatable {
        let frames: [Frame]

        init(frames: [Frame]) {
            self.frames = frames.filter { $0.time.isFinite }.sorted { $0.time < $1.time }
        }

        /// The frames inside `range`, by binary search.
        func frames(in range: ClosedRange<Double>) -> ArraySlice<Frame> {
            var low = 0, high = frames.count
            while low < high {
                let mid = (low + high) / 2
                if frames[mid].time < range.lowerBound { low = mid + 1 } else { high = mid }
            }
            var end = low
            while end < frames.count && frames[end].time <= range.upperBound { end += 1 }
            return frames[low..<end]
        }

        var confidentCount: Int { frames.filter(\.confident).count }
    }

    /// Mono audio in (host-stamped chunks at any rate), reference frames out
    /// on the same clock: separator → YIN → smoother → gate. A change of
    /// rate or a gap in the stamps starts over. Not thread-safe.
    final class Tracker {
        private let makeSeparator: (Double) -> KaraokeVoiceSeparator?
        private var separator: KaraokeVoiceSeparator?
        private var rate = 0.0
        /// Whether a separator could be made at all (nil: not tried yet).
        private(set) var available: Bool?
        private var cutter = KaraokeFrameCutter()
        private var smoother = KaraokePitchSmoother()
        /// Host time of input sample 0 since the last start.
        private var anchor = 0.0
        private var inputCount = 0
        private var outputCount = 0
        private var expected: Double?
        /// The mix since `mixBase` (input sample index), for the margin.
        private var mix: [Float] = []
        private var mixBase = 0
        let gates: Gates
        /// The run of passing frames: its pitches (the last `medianFrames`,
        /// or its first), when it began, whether it has held long enough,
        /// its frames held back until it has, and the failing frames it is
        /// carrying (`Gates.bridge`).
        private var runPitches: [Double] = []
        private var runStart = 0.0
        private var runConfirmed = false
        private var held: [Frame] = []
        private var bridging: [Frame] = []

        init(gates: Gates = .strict, makeSeparator: @escaping (Double) -> KaraokeVoiceSeparator?) {
            self.gates = gates
            self.makeSeparator = makeSeparator
        }

        func push(_ mono: [Float], rate: Double, host: Double) -> [Frame] {
            guard !mono.isEmpty, rate >= 8_000, rate.isFinite, host.isFinite else { return [] }
            if rate != self.rate || expected.map({ abs(host - $0) > KaraokeMelody.resync }) ?? true {
                restart(rate: rate, host: host)
            }
            expected = host + Double(mono.count) / rate
            guard let separator else { return [] }
            mix += mono
            inputCount += mono.count
            let voice = separator.process(mono)
            guard !voice.isEmpty else { return [] }
            // Output sample k is the voice of input sample k − lag.
            let lag = Int((separator.latency * rate).rounded())
            let start = anchor + Double(outputCount - lag) / rate
            outputCount += voice.count
            var frames: [Frame] = []
            for input in cutter.push(voice, rate: rate, at: start) {
                frames += gate(input)
            }
            // Keep a few windows of mix behind the newest output.
            let keep = outputCount - lag - 4 * KaraokePitch.frameLength
            if keep - mixBase > 8 * KaraokePitch.frameLength {
                let drop = max(0, min(mix.count, keep - mixBase))
                mix.removeFirst(drop)
                mixBase += drop
            }
            return frames
        }

        /// Everything still held back (the end of the stream).
        func flush() -> [Frame] {
            // Frames held back belong to a run too short to count.
            let out = held.map { frame -> Frame in
                var f = frame
                f.confident = false
                f.confidence = 0
                f.rejected = .unsteady
                return f
            }
            held.removeAll()
            runPitches.removeAll()
            runConfirmed = false
            defer { bridging.removeAll() }
            return out + bridging
        }

        private func restart(rate: Double, host: Double) {
            if rate != self.rate || separator == nil {
                self.rate = rate
                separator = makeSeparator(rate)
                available = separator != nil
            } else {
                separator?.reset()
            }
            cutter.reset()
            smoother.reset()
            anchor = host
            inputCount = 0
            outputCount = 0
            mix.removeAll(keepingCapacity: true)
            mixBase = 0
            held.removeAll()
            bridging.removeAll()
            runPitches.removeAll()
            runConfirmed = false
        }

        /// The mix's RMS over the window centred at host time `time`.
        private func mixRMS(at time: Double, length: Int) -> Double {
            let centre = Int(((time - anchor) * rate).rounded()) - mixBase
            let from = max(0, centre - length / 2), to = min(mix.count, centre + length / 2)
            guard to > from else { return 0 }
            var value: Float = 0
            mix.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + from, 1, &value, vDSP_Length(to - from)) }
            return Double(value)
        }

        private func gate(_ input: KaraokeInputFrame) -> [Frame] {
            let reading = smoother.push(input.reading)
            let length = KaraokePitch.frameLength * KaraokeFrameCutter.decimation(for: rate)
            let mixLevel = mixRMS(at: input.hostTime, length: length)
            let voice = input.reading.rms
            let margin = voice > 0 && mixLevel > 0 ? 20 * log10(voice / mixLevel) : -120
            let midi = reading.hz.map(KaraokePitch.midi)
            // Inside a run, the gates to stay in it; else those to start one.
            let inRun = !runPitches.isEmpty
            let clarityNeeded = inRun ? gates.keepClarity : gates.startClarity
            let marginNeeded = inRun ? gates.keepMarginDB : gates.startMarginDB
            let reason: Rejection?
            if midi == nil {
                reason = .unpitched
            } else if input.reading.clarity < clarityNeeded {
                reason = .clarity
            } else if voice < KaraokeMelody.minimumVoiceRMS {
                reason = .quiet
            } else if margin < marginNeeded {
                reason = .margin
            } else {
                reason = nil
            }
            var frame = Frame(time: input.hostTime, midi: midi, confidence: 0, confident: false, margin: margin, rejected: reason)
            var out: [Frame] = []
            guard reason == nil, let midi else {
                // A failing frame inside a run: carried, up to `bridge` s.
                let carried = Double(bridging.count + 1) * KaraokePitch.hopSeconds
                if inRun, gates.bridge > 0, carried <= gates.bridge + 1e-6 {
                    bridging.append(frame)
                    return out
                }
                out += flush()
                out.append(frame)
                return out
            }
            let clarity = (input.reading.clarity - KaraokeMelody.minimumClarity) / max(1e-6, 1 - KaraokeMelody.minimumClarity)
            let level = (margin - KaraokeMelody.minimumVoiceMarginDB) / KaraokeMelody.fullMarginDB
            frame.confidence = max(0.01, min(1, 0.5 * max(0, min(1, clarity)) + 0.5 * max(0, min(1, level))))
            frame.confident = true
            // Stability: within ±stableCents of the run's first frame, or of
            // the median of its last frames.
            var continues = false
            if let anchor = steadyPitch() { continues = abs(midi - anchor) * 100 <= KaraokeMelody.stableCents }
            if continues {
                // The frames carried were inside the run: they go out in order.
                if runConfirmed { out += bridging } else { held += bridging }
                bridging.removeAll()
            } else {
                out += flush()
                runStart = frame.time
            }
            // The strict gate keeps the first pitch alone.
            if gates.medianFrames > 0 || runPitches.isEmpty { runPitches.append(midi) }
            if gates.medianFrames > 0, runPitches.count > gates.medianFrames {
                runPitches.removeFirst(runPitches.count - gates.medianFrames)
            }
            if runConfirmed {
                out.append(frame)
            } else {
                held.append(frame)
                if frame.time - runStart + KaraokePitch.hopSeconds >= gates.stableSeconds - 1e-6 {
                    runConfirmed = true
                    out += held
                    held.removeAll()
                }
            }
            return out
        }

        /// What a frame must be near to carry the run on; nil outside one.
        private func steadyPitch() -> Double? {
            guard let first = runPitches.first else { return nil }
            guard gates.medianFrames > 0 else { return first }
            let sorted = runPitches.sorted()
            return sorted[sorted.count / 2]
        }
    }

    /// The difference between two notes in cents, octaves folded out
    /// (−600…600): a singer an octave from the record is on the note.
    static func foldedCents(_ midi: Double, from reference: Double) -> Double {
        let cents = (midi - reference) * 100
        let folded = cents.truncatingRemainder(dividingBy: 1200)
        if folded > 600 { return folded - 1200 }
        if folded < -600 { return folded + 1200 }
        return folded
    }
}

/// A point of the reference melody for the live strip (song seconds).
struct KaraokeReferencePoint: Equatable {
    var time: Double
    var midi: Double
    var confidence: Double
}

// MARK: - Diagnostics

/// What a mic's input delivered over a song (`KaraokeScoringSession`), for
/// the log: frames, voiced ones, their level, and the clarity of the rest.
struct KaraokeCaptureStats: Equatable {
    var frames = 0
    var voiced = 0
    /// Frames that came while the song was paused or its time unknown.
    var dropped = 0
    private(set) var levels: [Float] = []
    private(set) var unvoicedClarity: [Float] = []
    /// How long after it was sung each frame reached the scorer (s).
    private(set) var lateness: [Float] = []
    /// Times the voice was lost and back within `KaraokeSteadyTrail.bridge`.
    private(set) var dropouts = 0
    private var sinceVoiced: Int?

    mutating func add(_ reading: KaraokePitchReading, late: Double = 0) {
        frames += 1
        if reading.hz != nil {
            if let gap = sinceVoiced, gap > 0, Double(gap) * KaraokePitch.hopSeconds <= KaraokeSteadyTrail.bridge { dropouts += 1 }
            sinceVoiced = 0
            voiced += 1
        } else {
            sinceVoiced = sinceVoiced.map { $0 + 1 }
            unvoicedClarity.append(Float(reading.clarity))
        }
        lateness.append(Float(late))
        levels.append(Float(reading.rms))
    }

    var medianRMS: Double? { Self.median(levels) }
    var maxRMS: Double? { levels.max().map(Double.init) }
    var medianUnvoicedClarity: Double? { Self.median(unvoicedClarity) }
    var medianLateness: Double? { Self.median(lateness) }
    /// The lateness 1 frame in 20 is over.
    var slowLateness: Double? {
        lateness.isEmpty ? nil : Double(lateness.sorted()[lateness.count * 19 / 20])
    }

    private static func median(_ values: [Float]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return Double(sorted[sorted.count / 2])
    }
}

/// What the reference did, per line and per song, in the system log on this
/// Mac only (Console, subsystem `local.verso.custom`, category `karaoke`),
/// so the owner's first real nights tell how well it works. Numbers only,
/// plus the song's title; nothing is logged in tests.
enum KaraokeLog {
    private static let logger = Logger(subsystem: "local.verso.custom", category: "karaoke")

    /// One sung line: the share of its frames with a confident reference,
    /// their median confidence, the median isolated-voice margin, and what
    /// its held notes were scored by.
    struct Line: Equatable {
        var index: Int
        var confidentShare: Double
        var medianConfidence: Double?
        var medianMargin: Double?
        /// "melody", "key fit", "melody + key fit" or "none".
        var scoredBy: String
    }

    static func lineText(_ line: Line) -> String {
        let confidence = line.medianConfidence.map { String(format: "%.2f", $0) } ?? "-"
        let margin = line.medianMargin.map { String(format: "%.1f dB", $0) } ?? "-"
        return "line \(line.index + 1): reference \(Int((line.confidentShare * 100).rounded())) %, confidence \(confidence), voice margin \(margin), pitch by \(line.scoredBy)"
    }

    static func summaryText(title: String, total: Int, score: KaraokeScore, referenceNote: String) -> String {
        let pitch = score.pitchDetail
        let part = pitch.available
            ? "pitch \(score.pitch.shown)/\(Int(score.pitch.outOf.rounded())): melody \(Int((pitch.melodyShare * 100).rounded())) %, key fit \(Int((pitch.keyFitShare * 100).rounded())) %"
            : "pitch left out (\(pitch.unavailable?.reason ?? "-"))"
        return "song \"\(title)\": \(total)/100, \(part); reference over \(Int((pitch.referenceCoverage * 100).rounded())) % of the singing; \(referenceNote)"
    }

    /// The per-line figures from a reference and a judged score.
    static func lines(song: KaraokeScoringSong, reference: KaraokeMelody.Reference?, score: KaraokeScore) -> [Line] {
        song.lines.enumerated().map { index, line in
            let window = line.start...(line.end + KaraokeScoring.presenceTail)
            let frames = reference.map { Array($0.frames(in: window)) } ?? []
            let confident = frames.filter(\.confident)
            let margins = frames.map(\.margin).filter { $0 > -120 }
            let notes = score.pitchDetail.notes.filter { $0.start >= window.lowerBound - 0.2 && $0.start <= window.upperBound }
            let sources = Set(notes.map(\.source))
            let scoredBy = sources.isEmpty ? "none"
                : sources.count == 2 ? "melody + key fit" : (sources.first == .melody ? "melody" : "key fit")
            return Line(index: index, confidentShare: frames.isEmpty ? 0 : Double(confident.count) / Double(frames.count),
                        medianConfidence: KaraokeScorer.median(confident.map(\.confidence)),
                        medianMargin: KaraokeScorer.median(margins), scoredBy: scoredBy)
        }
    }

    /// A listen's tune: how much of the singing was heard, and whether kept.
    static func tune(_ found: (tune: KaraokeTune?, heard: Double, sung: Double), saved: Bool, while doing: String,
                     diagnosis: KaraokeTune.Diagnosis? = nil, kept: KaraokeTune? = nil,
                     aside: KaraokeTuneStore.Aside? = nil, partial: KaraokeTune? = nil) {
        event(tuneText(found, saved: saved, while: doing, diagnosis: diagnosis, kept: kept, aside: aside, partial: partial))
    }

    /// The line `tune` logs: with a diagnosis, where the frames by the lines
    /// went (`KaraokeTune.Diagnosis`), and with the tune kept, how much the
    /// merge with the listens before holds against this one (or, while a
    /// better way of hearing is still being tried, how far it has come).
    static func tuneText(_ found: (tune: KaraokeTune?, heard: Double, sung: Double), saved: Bool, while doing: String,
                         diagnosis: KaraokeTune.Diagnosis? = nil, kept: KaraokeTune? = nil,
                         aside: KaraokeTuneStore.Aside? = nil, partial: KaraokeTune? = nil) -> String {
        let notes = (found.tune ?? partial)?.notes.count ?? 0
        var text = "tune heard while \(doing): \(notes) notes, \(Int(found.heard)) s of \(Int(found.sung)) s of singing; "
        switch (found.tune, aside) {
        case (.some, _): text += saved ? "saved" : "couldn't be saved"
        case let (nil, .waiting(listens)?): text += "too little alone, kept aside (\(listens) of them so far)"
        case let (nil, .agreed(listens)?): text += "too little alone, but \(listens) listens kept aside agree: saved"
        case (nil, .added?): text += "too little alone, merged into the tune kept"
        case (nil, .failed?): text += "too little alone, couldn't be kept aside"
        case (nil, nil): text += "too little, not saved"
        }
        if let line = diagnosis?.text { text += "; \(line)" }
        if let kept, let own = found.tune {
            if kept.hearing == own.hearing {
                text += String(format: "; merged with %d listens: %.0f s of tune (this listen %.0f s)",
                               max(0, kept.listens.count - 1), kept.seconds, own.seconds)
            } else if let newer = kept.newer {
                let tried = KaraokeTune.merged(listens: kept.newerListens).reduce(0) { $0 + $1.end - $1.start }
                text += String(format: "; heard the new way %d times: %.0f s of tune, the old one kept (%.0f s)",
                               newer.count, tried, kept.seconds)
            }
        }
        return text
    }

    /// A line of its own (capture events, per-mic figures).
    static func event(_ text: String) {
        guard !AppRuntime.isUnitTesting else { return }
        logger.notice("\(text, privacy: .public)")
    }

    /// One mic's input over the song: how many frames reached the scorer,
    /// how many were voiced, their level, and how its capture went. Numbers
    /// only. "0 voiced" with frames says the voice was never pitched (level
    /// or clarity); "0 frames" says the input delivered nothing.
    static func captureText(mic: Int, stats: KaraokeCaptureStats, opens: Int, restarts: Int, failure: String?,
                            hearMics: Bool) -> String {
        func db(_ rms: Double?) -> String {
            guard let rms, rms > 0 else { return "-" }
            return String(format: "%.0f dBFS", 20 * log10(rms))
        }
        func ms(_ seconds: Double?) -> String { seconds.map { String(format: "%.0f", $0 * 1000) } ?? "-" }
        let clarity = stats.medianUnvoicedClarity.map { String(format: "%.2f", $0) } ?? "-"
        return "mic \(mic): \(stats.frames) frames, \(stats.voiced) voiced, \(stats.dropped) while paused; "
            + "level median \(db(stats.medianRMS)), loudest \(db(stats.maxRMS)); unvoiced clarity median \(clarity); "
            + "\(stats.dropouts) short dropouts; \(ms(stats.medianLateness)) ms late, slowest \(ms(stats.slowLateness)); "
            + "opened \(opens), restarts \(restarts), failure \(failure == nil ? "none" : "yes"); "
            + "Hear mics \(hearMics ? "on" : "off")"
    }

    static func song(title: String, total: Int, score: KaraokeScore, lines: [Line], referenceNote: String) {
        guard !AppRuntime.isUnitTesting else { return }
        for line in lines { logger.notice("\(lineText(line), privacy: .public)") }
        logger.notice("\(summaryText(title: title, total: total, score: score, referenceNote: referenceNote), privacy: .public)")
    }
}

// MARK: - Pitch: the melody where it is known, Key fit only without one

extension KaraokeScorer {
    /// Pitch for the held `notes`: each against the reference melody where
    /// a confident reference covers it. Where the song's melody is known
    /// somewhere but not under a note (a gap the tune learned before or the
    /// vocal heard now has, between its notes, a break), that note is left
    /// out: singing where the app doesn't know the melody costs nothing,
    /// and it still counts towards `pitchMinimumNotes`, so leaving it out
    /// can't shrink Pitch either. With notes left out and fewer than
    /// `pitchMinimumNotes` judged, Pitch is left out of the song (the other
    /// four scaled to 100): one or two notes, or a stray frame of the
    /// reference, can't stand for the rest. Key fit (the song's chords) judges the
    /// notes only in a song with no melody known at all, where it is the
    /// only judge of pitch there is, as before. The owner asked, December
    /// 2026: "dont penalise people for singing in places where no melody is
    /// detected". Its share (0…1), breakdown, and Key fit's own breakdown.
    /// `offset` is the singer's steady lag behind the lyrics, which the
    /// reference (the song's own vocal) doesn't have.
    static func pitch(notes: [HeldNote], harmony: KaraokeHarmony.Track?, reference: KaraokeMelody.Reference?,
                      span: ClosedRange<Double>?, offset: Double)
        -> (share: Double, detail: KaraokeScore.Pitch, keyFit: KaraokeScore.KeyFit) {
        let key = keyFit(notes: notes, harmony: harmony, span: span)
        var detail = KaraokeScore.Pitch()
        detail.melodyTracked = reference != nil
        if let reference, let span, span.upperBound > span.lowerBound {
            let heard = reference.frames(in: (span.lowerBound - offset)...(span.upperBound - offset)).filter(\.confident).count
            detail.referenceCoverage = min(1, Double(heard) * KaraokePitch.hopSeconds / (span.upperBound - span.lowerBound))
        }
        let tuning = harmony?.tuning ?? 0
        let melodyKnown = reference.map { reference -> Bool in
            guard let span else { return reference.confidentCount > 0 }
            return reference.frames(in: (span.lowerBound - offset)...(span.upperBound - offset)).contains(where: \.confident)
        } ?? false
        var weighted = 0.0, seconds = 0.0, melodySeconds = 0.0, keySeconds = 0.0
        // Held notes sung where the melody isn't known: never judged.
        var unknown = 0
        for note in notes {
            if let reference, let judged = melodyNote(note, reference: reference, offset: offset, tuning: tuning) {
                detail.notes.append(judged)
                melodySeconds += judged.seconds
            } else if melodyKnown {
                unknown += 1
                continue
            } else if key.detail.available, let start = note.times.first,
                      let judged = key.detail.notes.first(where: { $0.start == start }) {
                detail.notes.append(.init(start: judged.start, end: judged.end, midi: judged.midi, source: .keyFit,
                                          score: judged.fit * judged.inTune, cents: judged.cents, inTune: judged.inTune,
                                          seconds: judged.seconds))
                keySeconds += judged.seconds
            } else {
                continue
            }
            weighted += detail.notes[detail.notes.count - 1].score * detail.notes[detail.notes.count - 1].seconds
            seconds += detail.notes[detail.notes.count - 1].seconds
        }
        guard seconds > 0 else {
            // Nothing judged. No held notes, with something to judge by:
            // judged, at nothing (as Steadiness is). Otherwise left out.
            let couldJudge = key.detail.available || detail.referenceCoverage > 0
            if notes.isEmpty && couldJudge { return (0, detail, key.detail) }
            // Held notes and a source, but no note met it; or no source, and why.
            detail.unavailable = couldJudge ? .nothingToJudge : key.detail.unavailable ?? .noSystemAudio
            return (0, detail, key.detail)
        }
        detail.melodyShare = melodySeconds / seconds
        detail.keyFitShare = keySeconds / seconds
        if unknown > 0, detail.notes.count < KaraokeScoring.pitchMinimumNotes {
            detail.unavailable = .nothingToJudge
            return (0, detail, key.detail)
        }
        let coverage = min(1, Double(detail.notes.count + unknown) / Double(KaraokeScoring.pitchMinimumNotes))
        return (clamp(weighted / seconds * coverage), detail, key.detail)
    }

    /// One held note against the reference, or nil when under
    /// `melodyCoverage` of its frames met a confident reference frame.
    static func melodyNote(_ note: HeldNote, reference: KaraokeMelody.Reference, offset: Double,
                           tuning: Double) -> KaraokeScore.Pitch.Note? {
        guard let first = note.times.first, let last = note.times.last, note.times.count == note.hz.count else { return nil }
        let slack = KaraokeScoring.melodySlack
        let candidates = reference.frames(in: (first - offset - slack)...(last - offset + slack))
            .filter { $0.confident && $0.midi != nil }
        guard !candidates.isEmpty else { return nil }
        var credits: [Double] = [], differences: [Double] = []
        var low = 0
        for (time, hz) in zip(note.times, note.hz) where hz > 0 {
            let at = time - offset
            while low < candidates.count && candidates[low].time < at - slack { low += 1 }
            var best: Double?
            var index = low
            while index < candidates.count && candidates[index].time <= at + slack {
                let d = KaraokeMelody.foldedCents(KaraokePitch.midi(hz), from: candidates[index].midi!)
                if best == nil || abs(d) < abs(best!) { best = d }
                index += 1
            }
            guard let best else { continue }
            differences.append(best)
            credits.append(melodyCredit(cents: best))
        }
        guard !credits.isEmpty, Double(credits.count) >= KaraokeScoring.melodyCoverage * Double(note.times.count),
              let hz = median(note.hz), hz > 0 else { return nil }
        let midi = KaraokePitch.midi(hz) - tuning / 100
        let inTune = inTune(cents: (midi - midi.rounded()) * 100)
        let mean = credits.reduce(0, +) / Double(credits.count)
        return .init(start: first, end: last, midi: midi, source: .melody, score: mean * inTune,
                     cents: median(differences) ?? 0, inTune: inTune,
                     seconds: Double(credits.count) * KaraokePitch.hopSeconds)
    }

    /// 1 within ±`melodyFullCents` (octave-folded), falling linearly to 0 at
    /// ±`melodyZeroCents`.
    static func melodyCredit(cents: Double) -> Double {
        let off = abs(cents)
        let full = KaraokeScoring.melodyFullCents, zero = KaraokeScoring.melodyZeroCents
        guard off > full else { return 1 }
        return max(0, 1 - (off - full) / (zero - full))
    }
}
