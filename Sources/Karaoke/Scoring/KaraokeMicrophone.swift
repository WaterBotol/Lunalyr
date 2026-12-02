import AVFoundation
import CoreAudio
import Foundation

// MARK: - Karaoke scoring: the microphones
//
// A mic opens only when `start` is called (the owner turned Scoring on,
// picked it, and Karaoke is on) and closes on `stop`. Nothing is recorded,
// saved or uploaded: each 10 ms the newest 2048 samples are reduced to a
// pitch and a level, and the samples are dropped. Listing the input devices
// reads Core Audio's device list and opens nothing.
//
// Several picks: each picked device is opened once (one AVAudioEngine per
// device UID, `KaraokeDeviceCapture`), however many of its inputs are
// picked. Its buffers are split per picked channel (`floatChannelData[ch]`);
// only a pick of the whole device (`channel == nil`) gets the mono mix.
// Each pick has its own analysis queue and frame cutter, and its own
// `KaraokeScoringSession`. Frames are stamped on the host clock, which every
// device shares, so the devices line up on the song with no aggregate device.
//
// Tests and renders never use `KaraokeMicrophone` or `KaraokeDeviceCapture`;
// they drive `KaraokeScoringSession` with their own `KaraokeAudioInput`,
// through the same `KaraokeFrameCutter` and `KaraokeChannelSplit`.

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
    /// Opens the picked device (or the one input channel of it) and calls
    /// `onFrame` for every frame, on a background queue, until `stop`.
    /// Throws when the device isn't connected or has no such input: there is
    /// no fallback to another input.
    func start(pick: KaraokeMicPick, onFrame: @escaping (KaraokeInputFrame) -> Void) throws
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
    /// How it is connected (`kAudioDevicePropertyTransportType`).
    var transport: Transport = .other

    enum Transport: Equatable {
        case builtIn, bluetooth, usb, thunderbolt, pci, firewire, other

        init(_ code: UInt32) {
            switch code {
            case kAudioDeviceTransportTypeBuiltIn: self = .builtIn
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: self = .bluetooth
            case kAudioDeviceTransportTypeUSB: self = .usb
            case kAudioDeviceTransportTypeThunderbolt: self = .thunderbolt
            case kAudioDeviceTransportTypePCI: self = .pci
            case kAudioDeviceTransportTypeFireWire: self = .firewire
            default: self = .other
            }
        }
    }

    var id: String { uid }

    /// An audio interface, whose inputs are picked one by one: 2 or more
    /// inputs on USB, Thunderbolt, PCIe or FireWire. Built-in mics,
    /// Bluetooth headsets and aggregate or virtual devices are picked whole
    /// (mixed to mono).
    var isInterface: Bool {
        channels >= 2 && [.usb, .thunderbolt, .pci, .firewire].contains(transport)
    }

    /// "Scarlett 4i4 · Input 2" for the 0-based `channel`.
    func inputName(_ channel: Int) -> String { "\(name) · Input \(channel + 1)" }
}

struct KaraokeMicrophoneError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: - Cutting samples into analysed frames

/// Turns a stream of mono samples into analysed frames: decimates inputs
/// above 40 kHz by an integer factor (averaging neighbours), cuts
/// `KaraokePitch.frameLength`-sample frames every `hopSeconds`, analyses each
/// (`KaraokePitch.analyse`) and stamps it on the host clock at its centre.
/// A change of rate starts the frames over; falling more than 4 frames
/// behind drops the backlog. Not thread-safe: one per stream, on one queue.
struct KaraokeFrameCutter {
    private var pending: [Float] = []
    private var pendingStart: TimeInterval = 0
    private(set) var sampleRate: Double = 0
    private(set) var decimation = 1

    /// A buffer this far (s) from where the stream should be starts the
    /// frames over.
    static let resync = 0.1

    /// The decimation for an input `rate`: max(1, floor(rate / 40 kHz)).
    static func decimation(for rate: Double) -> Int { max(1, Int(rate / 40_000)) }

    mutating func reset() {
        pending.removeAll(keepingCapacity: true)
        sampleRate = 0
        decimation = 1
    }

    /// The frames completed by `samples`, which start at host time `host`
    /// (seconds) at `rate`.
    mutating func push(_ samples: [Float], rate: Double, at host: TimeInterval) -> [KaraokeInputFrame] {
        guard rate > 0, !samples.isEmpty else { return [] }
        // The first buffer, or the device's rate changed: start the frames over.
        let factor = Self.decimation(for: rate)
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
        // A gap in the stream (the device reopened, buffers dropped): the
        // samples waiting no longer join up with these.
        if !pending.isEmpty, abs(host - (pendingStart + Double(pending.count) / sampleRate)) > Self.resync {
            pending.removeAll(keepingCapacity: true)
        }
        if pending.isEmpty { pendingStart = host }
        pending += reduced
        let length = KaraokePitch.frameLength
        let hop = max(1, Int((KaraokePitch.hopSeconds * sampleRate).rounded()))
        var frames: [KaraokeInputFrame] = []
        while pending.count >= length {
            let frame = Array(pending[0..<length])
            let reading = KaraokePitch.analyse(frame, sampleRate: sampleRate)
            frames.append(KaraokeInputFrame(hostTime: pendingStart + Double(length) / 2 / sampleRate, reading: reading))
            pending.removeFirst(hop)
            pendingStart += Double(hop) / sampleRate
        }
        // Fell far behind (the queue stalled): keep only the newest frame's worth.
        if pending.count > length * 4 {
            let drop = pending.count - length
            pending.removeFirst(drop)
            pendingStart += Double(drop) / sampleRate
        }
        return frames
    }
}

/// Which samples a pick reads from a device's buffer.
enum KaraokeChannelSplit {
    /// From `width` non-interleaved channels of `count` samples: the 0-based
    /// `channel`'s own samples, or (nil) every channel mixed to mono. Nil when
    /// the device has no such channel.
    static func samples(_ data: UnsafePointer<UnsafeMutablePointer<Float>>, width: Int, count: Int,
                        channel: Int?) -> [Float]? {
        guard width > 0, count > 0 else { return nil }
        if let channel {
            guard channel >= 0, channel < width else { return nil }
            return Array(UnsafeBufferPointer(start: data[channel], count: count))
        }
        var mono = [Float](repeating: 0, count: count)
        for index in 0..<width {
            let samples = data[index]
            for sample in 0..<count { mono[sample] += samples[sample] }
        }
        if width > 1 { let scale = 1 / Float(width); for sample in 0..<count { mono[sample] *= scale } }
        return mono
    }
}

// MARK: - One open device, shared by its picks

/// One input device opened once (its own `AVAudioEngine`, the device set on
/// the input unit with `kAudioOutputUnitProperty_CurrentDevice`), its buffers
/// handed to every pick on it: each pick's channel, or the mono mix.
/// `attach` and `detach` run on the main queue; the engine opens with the
/// first pick and closes with the last.
final class KaraokeDeviceCapture {
    /// One pick reading this device: its channel, analysis queue and cutter.
    final class Sink {
        let channel: Int?
        /// Frames are cut and analysed here, never on the audio thread.
        let queue = DispatchQueue(label: "local.verso.karaoke.pitch", qos: .userInitiated)
        // Touched only on `queue`.
        private var cutter = KaraokeFrameCutter()
        private var onFrame: ((KaraokeInputFrame) -> Void)?

        init(channel: Int?, onFrame: @escaping (KaraokeInputFrame) -> Void) {
            self.channel = channel
            self.onFrame = onFrame
        }

        /// On `queue`.
        fileprivate func consume(_ samples: [Float], rate: Double, at host: TimeInterval) {
            guard let onFrame else { return }
            for frame in cutter.push(samples, rate: rate, at: host) { onFrame(frame) }
        }

        fileprivate func close() {
            queue.async { [self] in onFrame = nil; cutter.reset() }
        }
    }

    let uid: String
    // Made in `open` only: no engine, and no input node, exists before.
    private var engine: AVAudioEngine?
    private var configurationObserver: NSObjectProtocol?
    /// The picks reading it; the audio thread takes a copy under the lock.
    private let lock = NSLock()
    private var sinks: [Sink] = []
    /// The open device's input channels.
    private(set) var channelCount = 0

    init(uid: String) { self.uid = uid }

    deinit { close() }

    var isRunning: Bool { engine?.isRunning ?? false }
    var isEmpty: Bool { lock.lock(); defer { lock.unlock() }; return sinks.isEmpty }

    /// Adds a pick, opening the device if it isn't open.
    func attach(_ sink: Sink) throws {
        if engine == nil { try open() }
        if let channel = sink.channel, channel >= channelCount {
            if isEmpty { close() }
            throw KaraokeMicrophoneError(message: "Input \(channel + 1) isn't on this device.")
        }
        lock.lock(); sinks.append(sink); lock.unlock()
    }

    /// Removes a pick, closing the device with the last.
    func detach(_ sink: Sink) {
        lock.lock(); sinks.removeAll { $0 === sink }; let empty = sinks.isEmpty; lock.unlock()
        sink.close()
        if empty { close() }
    }

    private func open() throws {
        // The picked device and only it: an unplugged one fails this pick.
        guard var id = KaraokeMicrophone.deviceID(uid: uid) else {
            throw KaraokeMicrophoneError(message: "The microphone isn't connected.")
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Choose the device before the node's format is read.
        guard let unit = input.audioUnit else { throw KaraokeMicrophoneError(message: "The microphone isn't available.") }
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        if status != noErr {
            throw KaraokeMicrophoneError(message: "Choosing the microphone failed (Core Audio \(status)).")
        }
        // A 0 Hz or channel-less format (no input, or access denied) would
        // raise an exception in installTap, which Swift can't catch.
        let hardware = input.inputFormat(forBus: 0), client = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0, client.sampleRate > 0, client.channelCount > 0 else {
            throw KaraokeMicrophoneError(message: "The microphone isn't available.")
        }
        channelCount = Int(client.channelCount)
        // No format of our own: a format that doesn't match the chosen
        // device's raises. Each buffer brings its rate and width.
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, time in
            self?.deliver(buffer, time: time)
        }
        KaraokeLog.event("scoring capture opened: \(Int(hardware.sampleRate)) Hz, \(hardware.channelCount) channel(s)")
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            // From the main queue: tearing the engine down inside this
            // notification can deadlock.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.configurationChanged(engineRunning: self.engine?.isRunning ?? false)
            }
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

    private func close() {
        if let observer = configurationObserver { NotificationCenter.default.removeObserver(observer) }
        configurationObserver = nil
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    /// Whether a configuration notice closes the capture: only when it
    /// stopped the engine (the device went away or changed format). macOS
    /// also sends one as a device settles, about a second after the engine
    /// starts, with the engine still running; closing on that closed every
    /// capture right after it opened, so scoring never heard a voiced frame
    /// (Test Build 192: "pitch by none", 0/100). Hear mics keeps the same
    /// rule (`KaraokeMonitorEngine`).
    static func closesOnConfigurationChange(engineRunning: Bool) -> Bool { !engineRunning }

    /// A configuration notice, on the main queue: closes if the engine
    /// stopped (every pick on it then reads `isRunning` false, which
    /// `KaraokeScoringModel.refresh` notices), else carries on. Returns
    /// whether it closed.
    @discardableResult
    func configurationChanged(engineRunning: Bool) -> Bool {
        guard Self.closesOnConfigurationChange(engineRunning: engineRunning) else {
            KaraokeLog.event("scoring capture kept: a configuration notice came while it was running")
            return false
        }
        KaraokeLog.event("scoring capture closed: the device's configuration changed and the engine stopped")
        close()
        return true
    }

    /// On the audio thread: copy each pick's samples and hand them off.
    private func deliver(_ buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        guard let data = buffer.floatChannelData else { return }
        let count = Int(buffer.frameLength), width = Int(buffer.format.channelCount)
        guard count > 0, width > 0 else { return }
        let host = time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime)
            : AVAudioTime.seconds(forHostTime: mach_absolute_time())
        let rate = buffer.format.sampleRate
        lock.lock(); let current = sinks; lock.unlock()
        var mono: [Float]?
        for sink in current {
            let samples: [Float]?
            if sink.channel == nil {
                if mono == nil { mono = KaraokeChannelSplit.samples(UnsafePointer(data), width: width, count: count, channel: nil) }
                samples = mono
            } else {
                samples = KaraokeChannelSplit.samples(UnsafePointer(data), width: width, count: count, channel: sink.channel)
            }
            guard let samples else { continue }
            sink.queue.async { sink.consume(samples, rate: rate, at: host) }
        }
    }
}

/// The open devices, by UID: each is opened once, whoever picks it. Used
/// from the main queue (the model starts and stops its inputs there).
final class KaraokeCaptureHub: @unchecked Sendable {
    static let shared = KaraokeCaptureHub()
    private let lock = NSLock()
    private var captures: [String: KaraokeDeviceCapture] = [:]

    /// The device's capture, made (not opened) if needed.
    func capture(uid: String) -> KaraokeDeviceCapture {
        lock.lock(); defer { lock.unlock() }
        if let capture = captures[uid] { return capture }
        let capture = KaraokeDeviceCapture(uid: uid)
        captures[uid] = capture
        return capture
    }

    /// Forgets a capture no pick reads any more.
    func release(_ capture: KaraokeDeviceCapture) {
        lock.lock(); defer { lock.unlock() }
        if capture.isEmpty, captures[capture.uid] === capture { captures[capture.uid] = nil }
    }
}

// MARK: - One picked microphone

/// The real input for one pick: its device's shared capture, reading the
/// pick's channel (or the mono mix).
final class KaraokeMicrophone: KaraokeAudioInput {
    private let hub: KaraokeCaptureHub
    private var capture: KaraokeDeviceCapture?
    private var sink: KaraokeDeviceCapture.Sink?

    var isRunning: Bool { sink != nil && capture?.isRunning == true }

    init(hub: KaraokeCaptureHub = .shared) { self.hub = hub }

    deinit { stop() }

    // MARK: Devices (no audio is opened)

    /// The input devices: their Core Audio UID (what a `KaraokeMicPick`
    /// stores), name and number of input channels. Reads the device list
    /// only.
    static func inputDevices() -> [KaraokeInputDevice] {
        deviceIDs().compactMap { id in
            let channels = inputChannels(id)
            guard channels > 0, let uid = stringProperty(id, kAudioDevicePropertyDeviceUID) else { return nil }
            return KaraokeInputDevice(uid: uid, name: stringProperty(id, kAudioObjectPropertyName) ?? uid, channels: channels,
                                      transport: .init(uint32Property(id, kAudioDevicePropertyTransportType) ?? 0))
        }
    }

    private static func uint32Property(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var where_ = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &where_, 0, nil, &size, &value) == noErr else { return nil }
        return value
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

    // MARK: Start and stop (the only place a mic opens)

    /// On the main queue. Reopening (after the device went away) starts over.
    func start(pick: KaraokeMicPick, onFrame: @escaping (KaraokeInputFrame) -> Void) throws {
        stop()
        let capture = hub.capture(uid: pick.uid)
        let sink = KaraokeDeviceCapture.Sink(channel: pick.channel, onFrame: onFrame)
        do {
            try capture.attach(sink)
        } catch {
            hub.release(capture)
            throw error
        }
        self.capture = capture
        self.sink = sink
    }

    /// On the main queue.
    func stop() {
        if let sink, let capture {
            capture.detach(sink)
            hub.release(capture)
        }
        sink = nil
        capture = nil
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
    /// What the input delivered this song, for the log (touched on `queue`).
    private var heard = KaraokeCaptureStats()
    /// Frames between live updates (3 × 10 ms ≈ 33 per second).
    static let liveEvery = 3

    init(lines: [LyricsFetcher.Line], input: KaraokeAudioInput, songTime: @escaping SongClock,
         onLive: @escaping (KaraokeLiveState) -> Void) {
        self.input = input
        self.songTime = songTime
        self.onLive = onLive
        scorer = KaraokeScorer(lines: lines)
    }

    /// Opens the input for `pick`. Call only when the owner has Scoring on.
    func start(pick: KaraokeMicPick) throws {
        try input.start(pick: pick) { [weak self] frame in
            self?.queue.async { self?.receive(frame) }
        }
    }

    /// Closes the input, keeping what was scored (a pause); `start` again
    /// carries on.
    func pause() {
        input.stop()
        queue.sync { smoother.reset() }
    }

    /// Closes the input and returns the breakdown of what was sung, with
    /// Pitch judged against the song's `reference` melody and `harmony`
    /// (neither: Pitch is left out).
    @discardableResult
    func stop(harmony: KaraokeHarmony.Track? = nil, reference: KaraokeMelody.Reference? = nil) -> KaraokeScore {
        input.stop()
        return queue.sync {
            smoother.reset()
            return scorer.score(harmony: harmony, reference: reference)
        }
    }

    /// The breakdown so far, without stopping.
    func score(harmony: KaraokeHarmony.Track? = nil, reference: KaraokeMelody.Reference? = nil) -> KaraokeScore {
        queue.sync { scorer.score(harmony: harmony, reference: reference) }
    }

    /// The song as scored (for the per-line log).
    var song: KaraokeScoringSong { scorer.song }

    /// What the input delivered this song (for the log).
    var captureStats: KaraokeCaptureStats { queue.sync { heard } }

    /// The live state now (what `onLive` last handed on, or newer).
    var live: KaraokeLiveState { queue.sync { scorer.live } }

    /// Waits for frames already handed over (tests).
    func drain() { queue.sync {} }

    private func receive(_ frame: KaraokeInputFrame) {
        let reading = smoother.push(frame.reading)
        guard let time = songTime(frame.hostTime) else { heard.dropped += 1; return }
        heard.add(frame.reading, late: KaraokeSongClock.hostNow() - frame.hostTime)
        scorer.add(KaraokeFrame(time: time, hz: reading.hz, rms: reading.rms))
        sinceLive += 1
        guard sinceLive >= Self.liveEvery else { return }
        sinceLive = 0
        let live = scorer.live
        let deliver = onLive
        DispatchQueue.main.async { deliver(live) }
    }
}
