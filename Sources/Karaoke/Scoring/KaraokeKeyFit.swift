import Accelerate
import Foundation

// MARK: - Karaoke scoring, Key fit: the score, and the music it listens to
//
// Key fit (20 of the 100) asks whether the singer's held notes belong to the
// song's harmony, as heard from the Mac's own audio (`KaraokeHarmony`):
//   • each held note Steadiness measures is folded to a pitch class from its
//     median pitch, on the song's own tuning;
//   • at every confident moment under it (chord confidence at least
//     `keyFitMinimumConfidence`, a chord rather than none), it earns 1 for a
//     tone of that chord, 0.7 for another tone of the key's scale, 0.2
//     otherwise; the note's fit is the mean;
//   • times an in-tune factor from its cents off the nearest semitone: 1
//     within ±25, falling linearly to 0.5 at ±50;
//   • notes are weighted by their confident time; under
//     `keyFitMinimumNotes` judged notes the item scales down.
// It is left out of the song (the other four scaled to 100) when the Mac's
// audio wasn't available, heard nothing, or had too little clear harmony.
//
// The feed: Key fit never opens its own capture. It asks the visualisers'
// `AudioReactiveController` to keep its one system-audio session running
// (shared with the visualisers when they run, quietly on its own when they
// don't), and only when that capture is already permitted: scoring never
// raises a permission prompt.

extension KaraokeScorer {
    /// Key fit for `notes` against `harmony` over the song's sung `span`:
    /// its share (0…1) and breakdown (`unavailable` set when left out).
    static func keyFit(notes: [HeldNote], harmony: KaraokeHarmony.Track?,
                       span: ClosedRange<Double>?) -> (share: Double, detail: KaraokeScore.KeyFit) {
        var detail = KaraokeScore.KeyFit()
        guard let harmony else {
            detail.unavailable = .noSystemAudio
            return (0, detail)
        }
        detail.key = harmony.key
        detail.keyConfidence = harmony.keyConfidence
        detail.tuning = harmony.tuning
        let hop = KaraokeHarmony.hopSeconds
        func confident(_ moment: KaraokeHarmony.Moment) -> Bool {
            !moment.silent && moment.chord != nil && moment.chordConfidence >= KaraokeScoring.keyFitMinimumConfidence
        }
        // Was the music heard, with clear harmony, while the song was sung?
        let spanSeconds = span.map { max(hop, $0.upperBound - $0.lowerBound) } ?? 0
        let inSpan = span.map { harmony.moments(in: $0) } ?? []
        detail.audibleShare = spanSeconds > 0 ? min(1, Double(inSpan.filter { !$0.silent }.count) * hop / spanSeconds) : 0
        detail.harmonyShare = spanSeconds > 0 ? min(1, Double(inSpan.filter(confident).count) * hop / spanSeconds) : 0
        guard detail.audibleShare >= KaraokeScoring.keyFitAudibleShare else {
            detail.unavailable = .noMusicHeard
            return (0, detail)
        }
        guard detail.harmonyShare >= KaraokeScoring.keyFitHarmonyShare else {
            detail.unavailable = .unclearHarmony
            return (0, detail)
        }

        var weighted = 0.0, seconds = 0.0
        var chordTime = 0.0, scaleTime = 0.0, outsideTime = 0.0, inTuneTime = 0.0
        for note in notes {
            guard let first = note.times.first, let last = note.times.last,
                  let hz = KaraokeScorer.median(note.hz), hz > 0 else { continue }
            let moments = harmony.moments(in: first...last).filter(confident)
            guard !moments.isEmpty else { continue }
            let midi = KaraokePitch.midi(hz) - harmony.tuning / 100
            let nearest = midi.rounded()
            let cents = (midi - nearest) * 100
            let pitchClass = ((Int(nearest) % 12) + 12) % 12
            let inTune = Self.inTune(cents: cents)
            var fit = 0.0
            var counts: [KaraokeChord: Int] = [:]
            for moment in moments {
                guard let chord = moment.chord else { continue }
                counts[chord, default: 0] += 1
                let value = Self.fit(pitchClass: pitchClass, chord: chord, key: moment.key ?? harmony.key)
                fit += value
                switch value {
                case KaraokeScoring.keyFitChordTone: chordTime += hop
                case KaraokeScoring.keyFitScaleTone: scaleTime += hop
                default: outsideTime += hop
                }
            }
            fit /= Double(moments.count)
            let time = Double(moments.count) * hop
            weighted += fit * inTune * time
            seconds += time
            inTuneTime += inTune * time
            let chord = counts.max { ($0.value, $1.key.root) < ($1.value, $0.key.root) }?.key
            detail.notes.append(.init(start: first, end: last, midi: midi, pitchClass: pitchClass, cents: cents,
                                      inTune: inTune, fit: fit, seconds: time, chord: chord))
        }
        // Held notes, none of which met a clear chord: nothing to judge them by.
        if !notes.isEmpty && detail.notes.isEmpty {
            detail.unavailable = .unclearHarmony
            return (0, detail)
        }
        guard seconds > 0 else { return (0, detail) }
        detail.chordToneShare = chordTime / seconds
        detail.scaleToneShare = scaleTime / seconds
        detail.outsideShare = outsideTime / seconds
        detail.inTune = inTuneTime / seconds
        let coverage = min(1, Double(detail.notes.count) / Double(KaraokeScoring.keyFitMinimumNotes))
        return (clamp(weighted / seconds * coverage), detail)
    }

    /// 1 within ±`keyFitInTuneCents`, falling linearly to
    /// `keyFitOutOfTuneFactor` at ±`keyFitOutOfTuneCents` (and beyond).
    static func inTune(cents: Double) -> Double {
        let off = abs(cents)
        let good = KaraokeScoring.keyFitInTuneCents, bad = KaraokeScoring.keyFitOutOfTuneCents
        guard off > good else { return 1 }
        let floor = KaraokeScoring.keyFitOutOfTuneFactor
        return max(floor, 1 - (1 - floor) * (off - good) / (bad - good))
    }

    /// The fit of one pitch class at one moment (1, 0.7 or 0.2).
    static func fit(pitchClass: Int, chord: KaraokeChord, key: KaraokeKey?) -> Double {
        if chord.tones.contains(pitchClass) { return KaraokeScoring.keyFitChordTone }
        if key?.scale.contains(pitchClass) == true { return KaraokeScoring.keyFitScaleTone }
        return KaraokeScoring.keyFitOutside
    }
}

// MARK: - The Mac's audio, for Key fit

/// Where Key fit's music comes from: the app's system-audio capture, or a
/// test's fake. Main thread.
@MainActor
protocol KaraokeMusicSource: AnyObject {
    /// Whether the capture can run without asking for any permission: it
    /// has delivered sound on this Mac before (see
    /// `AudioReactiveController.listenerPermitted`). Never asks.
    var permitted: Bool { get }
    /// The output's latency (s): what the tap hears is heard from the
    /// speakers this much later.
    var outputLatency: Double { get }
    /// Starts wanting the music: `deliver` gets each decoded chunk on a
    /// background queue (left, right or nil for mono, frames, rate, and
    /// the host time in seconds of its first frame) until `stop`.
    func start(deliver: @escaping KaraokeMusicSink)
    func stop()
}

typealias KaraokeMusicSink = (_ left: UnsafePointer<Float>, _ right: UnsafePointer<Float>?, _ count: Int,
                              _ rate: Double, _ hostTime: TimeInterval) -> Void

/// The app's source: the visualisers' capture, shared.
@MainActor
final class KaraokeSystemAudio: KaraokeMusicSource {
    static let listenerID = "karaoke.keyfit"
    private let controller: AudioReactiveController
    private let samples: SystemAudioSamples
    private var token: UUID?

    init(controller: AudioReactiveController = .shared, samples: SystemAudioSamples = .shared) {
        self.controller = controller
        self.samples = samples
    }

    var permitted: Bool { controller.listenerPermitted }
    var outputLatency: Double { OutputLatencyMonitor.shared.latency }

    func start(deliver: @escaping KaraokeMusicSink) {
        if token == nil {
            OutputLatencyMonitor.shared.start()
            token = samples.add(deliver)
        }
        controller.listen(true, as: Self.listenerID)
    }

    func stop() {
        if let token { samples.remove(token) }
        token = nil
        controller.listen(false, as: Self.listenerID)
    }
}

/// One song's music, analysed as it plays: chunks from a `KaraokeMusicSource`
/// in, harmony frames on the song's clock out. Thread-safe: chunks arrive on
/// the capture's queue and are analysed on the feed's own; `track()` is read
/// on the main thread at the song's end.
final class KaraokeHarmonyFeed: @unchecked Sendable {
    /// Song seconds at a host time, or nil while paused (`KaraokeSongClock`).
    typealias SongClock = (TimeInterval) -> Double?
    /// A voice separator for a sample rate (Melody), or nil when there is none.
    typealias SeparatorMaker = (Double) -> KaraokeVoiceSeparator?

    /// What the feed heard this song, for the log.
    struct Status: Equatable {
        var connected = false
        var harmonyFrames = 0
        var audibleFrames = 0
        /// Nil until audio arrived; then whether a separator could be made.
        var separatorMade: Bool?
        var referenceFrames = 0
        var confidentFrames = 0
    }

    private let songTime: SongClock
    private let queue = DispatchQueue(label: "local.verso.karaoke.harmony", qos: .utility)
    private let stream = KaraokeHarmony.Stream()
    private let tracker: KaraokeMelody.Tracker?
    private let wantsHarmony: Bool
    private let lock = NSLock()
    // Under `lock`.
    private var latency = 0.0
    private var recent: [KaraokeReferencePoint] = []
    // On `queue`.
    private var frames: [KaraokeHarmony.Frame] = []
    private var melody: [KaraokeMelody.Frame] = []
    /// Whether the capture was wanted and permitted at some point this song.
    private var connected = false

    /// `makeSeparator` nil: no Melody, Key fit only. `harmony` false: the
    /// melody only (learning a tune needs no chords).
    init(songTime: @escaping SongClock, makeSeparator: SeparatorMaker? = nil, harmony: Bool = true) {
        self.songTime = songTime
        wantsHarmony = harmony
        tracker = makeSeparator.map { KaraokeMelody.Tracker(makeSeparator: $0) }
    }

    /// The output latency to add to every stamp (any thread).
    func setLatency(_ seconds: Double) {
        lock.lock(); latency = seconds.isFinite ? max(0, min(seconds, 5)) : 0; lock.unlock()
    }

    /// The capture was asked for, with its permission known (main thread).
    func markConnected() { queue.async { self.connected = true } }

    /// A decoded chunk (the source's queue): copied now, analysed on the
    /// feed's queue: the harmony, and the reference melody.
    func push(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, count: Int, rate: Double, host: TimeInterval) {
        guard count > 0 else { return }
        let l = Array(UnsafeBufferPointer(start: left, count: count))
        let r = right.map { Array(UnsafeBufferPointer(start: $0, count: count)) }
        queue.async { [self] in
            let made: [KaraokeHarmony.Frame] = !wantsHarmony ? [] : l.withUnsafeBufferPointer { lp in
                if let r {
                    return r.withUnsafeBufferPointer { rp in
                        stream.push(left: lp.baseAddress!, right: rp.baseAddress!, count: count, rate: rate, start: host)
                    }
                }
                return stream.push(left: lp.baseAddress!, right: nil, count: count, rate: rate, start: host)
            }
            lock.lock(); let latency = self.latency; lock.unlock()
            for var frame in made {
                // Heard from the speakers `latency` after the tap had it.
                guard let time = songTime(frame.time + latency) else { continue }
                frame.time = time
                frames.append(frame)
            }
            guard let tracker else { return }
            var mono = l
            if let r { mono = vDSP.multiply(0.5, vDSP.add(l, r)) }
            var points: [KaraokeReferencePoint] = []
            for var frame in tracker.push(mono, rate: rate, host: host) {
                guard let time = songTime(frame.time + latency) else { continue }
                frame.time = time
                melody.append(frame)
                if frame.confident, let midi = frame.midi {
                    points.append(KaraokeReferencePoint(time: time, midi: midi, confidence: frame.confidence))
                }
            }
            guard let newest = points.last?.time else { return }
            lock.lock()
            // After a skip back the later ones are heard again.
            if let first = points.first?.time { recent.removeAll { $0.time >= first } }
            recent += points
            if let keep = recent.firstIndex(where: { $0.time >= newest - KaraokeMelody.liveSeconds }), keep > 0 {
                recent.removeFirst(keep)
            }
            lock.unlock()
        }
    }

    /// The song's harmony so far, or nil when the capture never ran or
    /// delivered nothing this song (Key fit is then left out as `noSystemAudio`).
    func track() -> KaraokeHarmony.Track? {
        let (connected, frames) = queue.sync { (self.connected, self.frames) }
        // Wanted but nothing ever arrived: the capture didn't run.
        guard connected, !frames.isEmpty else { return nil }
        return KaraokeHarmony.Track(frames: Self.latest(frames) { $0.time })
    }

    /// The song's reference melody so far, or nil when there is no
    /// separator or the capture never ran.
    func reference() -> KaraokeMelody.Reference? {
        let (connected, frames, made) = queue.sync { (self.connected, self.melody, tracker?.available) }
        guard connected, made == true, !frames.isEmpty else { return nil }
        return KaraokeMelody.Reference(frames: Self.latest(frames) { $0.time })
    }

    /// Frames in the order heard, in song order, each part of the song once:
    /// what a skip back played again replaces what was heard there before.
    static func latest<Frame>(_ frames: [Frame], time: (Frame) -> Double) -> [Frame] {
        var passes: [ArraySlice<Frame>] = [], start = 0
        for k in frames.indices.dropFirst() where time(frames[k]) < time(frames[k - 1]) - KaraokeSongClock.jump {
            passes.append(frames[start..<k])
            start = k
        }
        guard !passes.isEmpty else { return frames }
        passes.append(frames[start...])
        var kept: [Frame] = [], covered: [ClosedRange<Double>] = []
        for pass in passes.reversed() {
            kept += pass.filter { frame in !covered.contains { $0.contains(time(frame)) } }
            let times = pass.map(time)
            if let low = times.min(), let high = times.max() { covered.append(low...high) }
        }
        return kept.sorted { time($0) < time($1) }
    }

    /// The confident reference inside `range` (song s), for the live
    /// strip. Any thread; never waits for the analysis.
    func recentReference(in range: ClosedRange<Double>) -> [KaraokeReferencePoint] {
        lock.lock(); defer { lock.unlock() }
        return recent.filter { range.contains($0.time) }
    }

    var status: Status {
        queue.sync {
            Status(connected: connected, harmonyFrames: frames.count, audibleFrames: frames.filter { !$0.silent }.count,
                   separatorMade: tracker?.available, referenceFrames: melody.count,
                   confidentFrames: melody.filter(\.confident).count)
        }
    }

    /// Waits for chunks already handed over (tests).
    func drain() { queue.sync {} }
}
