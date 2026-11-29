import AVFoundation
import CoreAudio
import Foundation

// MARK: - Karaoke scoring, Tier 1: the microphone
//
// The mic opens only when `start` is called (the owner turned Scoring on,
// and Karaoke is on) and closes on `stop`. Nothing is recorded, saved or
// uploaded: each 10 ms the newest 2048 samples are reduced to a pitch and a
// level, and the samples are dropped. Listing the input devices reads Core
// Audio's device list and opens nothing.
//
// Tests and renders never use `KaraokeMicrophone`; they drive
// `KaraokeScoringSession` with their own `KaraokeAudioInput`.

/// One analysed frame from an input, stamped on the host clock (seconds,
/// `AVAudioTime.seconds(forHostTime:)`) at the frame's centre.
struct KaraokeInputFrame: Equatable {
    var hostTime: TimeInterval
    var reading: KaraokePitchReading
}

/// Something that delivers analysed frames: the mic, or a test's fake.
protocol KaraokeAudioInput: AnyObject {
    var isRunning: Bool { get }
    /// Whether the input may be opened, asking the owner first if macOS has
    /// not been told yet (the mic's privacy prompt); `done` runs on the main
    /// queue. Call only when the owner has Scoring on.
    func authorize(_ done: @escaping (Bool) -> Void)
    /// Opens the input (`deviceUID` nil: the system's input) and calls
    /// `onFrame` for every frame, on a background queue, until `stop`.
    func start(deviceUID: String?, onFrame: @escaping (KaraokeInputFrame) -> Void) throws
    func stop()
}

/// An input device as Core Audio lists it (reading the list opens nothing).
struct KaraokeInputDevice: Equatable, Identifiable {
    /// `kAudioDevicePropertyDeviceUID`: what a `KaraokeMicPick` stores.
    var uid: String
    var name: String
    /// Its input channels (an interface's inputs): a UI lists "Name ·
    /// Input N" for each when there are several.
    var channels: Int

    var id: String { uid }

    /// "Scarlett 4i4 · Input 2" for the 0-based `channel`.
    func inputName(_ channel: Int) -> String { "\(name) · Input \(channel + 1)" }
}

struct KaraokeMicrophoneError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

final class KaraokeMicrophone: KaraokeAudioInput {
    /// The analysis queue: frames are cut and analysed here, never on the
    /// audio thread.
    private let queue = DispatchQueue(label: "local.verso.karaoke.pitch", qos: .userInitiated)
    // Made in `start` only: no engine, and no input node, exists before.
    private var engine: AVAudioEngine?
    private var configurationObserver: NSObjectProtocol?

    // Analysis state, touched only on `queue`.
    private var pending: [Float] = []
    private var pendingStart: TimeInterval = 0
    private var sampleRate: Double = 0
    private var decimation = 1
    private var onFrame: ((KaraokeInputFrame) -> Void)?

    var isRunning: Bool { engine?.isRunning ?? false }

    init() {}

    deinit { stop() }

    // MARK: Devices (no audio is opened)

    /// The input devices: their Core Audio UID (what a `KaraokeMicPick`
    /// stores), name and number of input channels. Reads the device list
    /// only.
    static func inputDevices() -> [KaraokeInputDevice] {
        deviceIDs().compactMap { id in
            let channels = inputChannels(id)
            guard channels > 0, let uid = stringProperty(id, kAudioDevicePropertyDeviceUID) else { return nil }
            return KaraokeInputDevice(uid: uid, name: stringProperty(id, kAudioObjectPropertyName) ?? uid, channels: channels)
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func deviceIDs() -> [AudioDeviceID] {
        var where_ = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &where_, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &where_, 0, nil, &size, &ids) == noErr
        else { return [] }
        return ids
    }

    private static func inputChannels(_ id: AudioDeviceID) -> Int {
        var where_ = address(kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &where_, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &where_, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func stringProperty(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var where_ = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &where_, 0, nil, &size, &value) == noErr, let string = value else { return nil }
        return string.takeRetainedValue() as String
    }

    /// The device with this UID, if it is present and has an input.
    static func deviceID(uid: String) -> AudioDeviceID? {
        deviceIDs().first { inputChannels($0) > 0 && stringProperty($0, kAudioDevicePropertyDeviceUID) == uid }
    }

    // MARK: Permission

    func authorize(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: done(true)
        case .notDetermined:
            // macOS shows its microphone prompt (NSMicrophoneUsageDescription).
            AVCaptureDevice.requestAccess(for: .audio) { granted in DispatchQueue.main.async { done(granted) } }
        default: done(false)
        }
    }

    // MARK: Start and stop (the only place the mic opens)

    func start(deviceUID: String?, onFrame: @escaping (KaraokeInputFrame) -> Void) throws {
        guard engine == nil else { return }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Choose the device before the node's format is read; an unknown or
        // absent UID leaves the system's input.
        if let uid = deviceUID, var id = Self.deviceID(uid: uid), let unit = input.audioUnit {
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                              &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr {
                throw KaraokeMicrophoneError(message: "Choosing the microphone failed (Core Audio \(status)).")
            }
        }
        // A 0 Hz or channel-less format (no input, or access denied) would
        // raise an exception in installTap, which Swift can't catch.
        let hardware = input.inputFormat(forBus: 0), client = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0, client.sampleRate > 0, client.channelCount > 0 else {
            throw KaraokeMicrophoneError(message: "The microphone isn't available.")
        }
        queue.sync {
            self.pending.removeAll(keepingCapacity: true)
            self.sampleRate = 0
            self.onFrame = onFrame
        }
        // No format of our own: a format that doesn't match the chosen
        // device's raises. Each buffer brings its rate (`consume`).
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, time in
            // The audio thread only copies the samples (mixed to mono) and hands off.
            guard let self, let channels = buffer.floatChannelData else { return }
            let count = Int(buffer.frameLength), width = Int(buffer.format.channelCount)
            guard count > 0, width > 0 else { return }
            var mono = [Float](repeating: 0, count: count)
            for channel in 0..<width {
                let samples = channels[channel]
                for index in 0..<count { mono[index] += samples[index] }
            }
            if width > 1 { let scale = 1 / Float(width); for index in 0..<count { mono[index] *= scale } }
            let host = time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime)
                : AVAudioTime.seconds(forHostTime: mach_absolute_time())
            let rate = buffer.format.sampleRate
            self.queue.async { self.consume(mono, rate: rate, at: host) }
        }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            // The device went away or changed format: close rather than
            // misread, from the main queue (tearing the engine down inside
            // this notification can deadlock). `isRunning` then reads false,
            // which `KaraokeScoringModel.refresh` notices.
            DispatchQueue.main.async { self?.stop() }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            if let observer = configurationObserver { NotificationCenter.default.removeObserver(observer) }
            configurationObserver = nil
            throw error
        }
        self.engine = engine
    }

    func stop() {
        if let observer = configurationObserver { NotificationCenter.default.removeObserver(observer) }
        configurationObserver = nil
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        queue.async { [weak self] in
            self?.onFrame = nil
            self?.pending.removeAll()
        }
    }

    /// On `queue`: decimate, cut 2048-sample frames every 10 ms, analyse.
    private func consume(_ samples: [Float], rate: Double, at host: TimeInterval) {
        guard onFrame != nil, rate > 0 else { return }
        // The first buffer, or the device's rate changed: start the frames over.
        let factor = max(1, Int(rate / 40_000))
        if rate / Double(factor) != sampleRate || factor != decimation {
            sampleRate = rate / Double(factor)
            decimation = factor
            pending.removeAll(keepingCapacity: true)
        }
        var reduced = samples
        if decimation > 1 {
            reduced = stride(from: 0, to: samples.count - decimation + 1, by: decimation).map { start in
                var sum: Float = 0
                for offset in 0..<decimation { sum += samples[start + offset] }
                return sum / Float(decimation)
            }
        }
        if pending.isEmpty { pendingStart = host }
        pending += reduced
        let length = KaraokePitch.frameLength
        let hop = max(1, Int((KaraokePitch.hopSeconds * sampleRate).rounded()))
        while pending.count >= length {
            let frame = Array(pending[0..<length])
            let reading = KaraokePitch.analyse(frame, sampleRate: sampleRate)
            onFrame?(KaraokeInputFrame(hostTime: pendingStart + Double(length) / 2 / sampleRate, reading: reading))
            pending.removeFirst(hop)
            pendingStart += Double(hop) / sampleRate
        }
        // Fell far behind (the queue stalled): keep only the newest frame's worth.
        if pending.count > length * 4 {
            let drop = pending.count - length
            pending.removeFirst(drop)
            pendingStart += Double(drop) / sampleRate
        }
    }
}

// MARK: - A scoring session: input → smoothing → scorer

/// What the lead wires: one per song while Karaoke and Scoring are on.
/// Frames from `input` are smoothed and stamped on the song's clock by
/// `songTime`, fed to a `KaraokeScorer` on its own queue, and the live state
/// is handed to `onLive` on the main queue about 30 times a second.
final class KaraokeScoringSession {
    /// Song seconds at a host time (seconds), or nil while the song is
    /// paused or unknown (such frames are dropped). Called on the session's
    /// queue, so it must be safe off the main thread: capture the playback
    /// anchor (song position, host time, rate) rather than reading a view model.
    typealias SongClock = (TimeInterval) -> Double?

    let input: KaraokeAudioInput
    private let songTime: SongClock
    private let onLive: (KaraokeLiveState) -> Void
    private let queue = DispatchQueue(label: "local.verso.karaoke.score")
    private let scorer: KaraokeScorer
    private var smoother = KaraokePitchSmoother()
    private var sinceLive = 0
    /// Frames between live updates (3 × 10 ms ≈ 33 per second).
    static let liveEvery = 3

    init(lines: [LyricsFetcher.Line], input: KaraokeAudioInput, songTime: @escaping SongClock,
         onLive: @escaping (KaraokeLiveState) -> Void) {
        self.input = input
        self.songTime = songTime
        self.onLive = onLive
        scorer = KaraokeScorer(lines: lines)
    }

    /// Opens the input. Call only when the owner has Scoring on.
    func start(deviceUID: String?) throws {
        try input.start(deviceUID: deviceUID) { [weak self] frame in
            self?.queue.async { self?.receive(frame) }
        }
    }

    /// Closes the input, keeping what was scored (a pause); `start` again
    /// carries on.
    func pause() {
        input.stop()
        queue.sync { smoother.reset() }
    }

    /// Closes the input and returns the breakdown of what was sung.
    @discardableResult
    func stop() -> KaraokeScore {
        input.stop()
        return queue.sync { scorer.score() }
    }

    /// The breakdown so far, without stopping.
    func score() -> KaraokeScore { queue.sync { scorer.score() } }

    /// Waits for frames already handed over (tests).
    func drain() { queue.sync {} }

    private func receive(_ frame: KaraokeInputFrame) {
        let reading = smoother.push(frame.reading)
        guard let time = songTime(frame.hostTime) else { return }
        scorer.add(KaraokeFrame(time: time, hz: reading.hz, rms: reading.rms))
        sinceLive += 1
        guard sinceLive >= Self.liveEvery else { return }
        sinceLive = 0
        let live = scorer.live
        let deliver = onLive
        DispatchQueue.main.async { deliver(live) }
    }
}
