import Accelerate
import AVFoundation
import Combine
import CoreAudio
import Foundation

// MARK: - Hearing the mics through this Mac
//
// `KaraokeMonitor.shared` plays each picked mic through the Mac's output
// (input → gain → echo → reverb → main mixer → the default output) while
// all of these hold: "Hear mics through this Mac" is on (off by default),
// Karaoke is on, and the mic is picked with its Volume above Off. Scoring
// plays no part: the mics can be heard with Scoring off, and scoring never
// hears the effects.
//
// Its own engine, not scoring's. Scoring's capture (`KaraokeDeviceCapture`)
// is one input-only engine per device, open only while a song with timed
// lyrics plays, that closes the device on any configuration change. Putting
// an output on it would let a route change (headphones plugged in, AirPlay)
// close scoring's input and use up its restarts, and adding or removing the
// output while it runs would interrupt scoring. Its 1024-frame tap is also
// too late to play from. So each heard pick gets an `AVAudioEngine` of its
// own, on its own device: Core Audio serves the device to both engines as
// separate clients, and scoring keeps tapping the dry input of its own.
// One engine per pick, not per device: an interface's input is chosen
// before the engine with the input unit's channel map
// (`kAudioOutputUnitProperty_ChannelMap` = [channel]), so the engine's
// input is already that one mono channel.
//
// Nothing is recorded or saved: the samples pass from the input to the
// output, and a level is read for the meters. Tests and renders never use
// `KaraokeMonitorEngine`: they give the monitor a fake `KaraokeMonitorChain`,
// and in the test host the app's monitor gets one that plays nothing.

/// One heard mic's audio: the real engine, or a test's fake.
protocol KaraokeMonitorChain: AnyObject {
    var isRunning: Bool { get }
    /// Whether the mic may be opened, asking macOS first if it hasn't been
    /// told yet; `done` runs on the main queue.
    func authorize(_ done: @escaping (Bool) -> Void)
    /// Opens the pick's device (or its one input) and plays it with
    /// `parameters`. `level` gets the input's RMS (0…1) a few dozen times a
    /// second and `stopped` runs if it stops by itself (the device went
    /// away), both on the main queue. Throws when the device isn't
    /// connected or has no such input.
    func start(pick: KaraokeMicPick, parameters: KaraokeEffectParameters,
               level: @escaping (Double) -> Void, stopped: @escaping () -> Void) throws
    /// New slider values, while running.
    func apply(_ parameters: KaraokeEffectParameters)
    func stop()
}

// MARK: - Levels for the meters

/// Each picked mic's input level (RMS, 0…1) for Karaoke Controls' meters,
/// from whichever is listening: scoring, while a song plays, or hearing.
/// A level not reported for `staleAfter` seconds falls to 0.
@MainActor
final class KaraokeMicLevels: ObservableObject {
    static let shared = KaraokeMicLevels()

    @Published private(set) var levels: [String: Double] = [:]
    private var reported: [String: TimeInterval] = [:]
    private var timer: Timer?
    static let staleAfter: TimeInterval = 0.3

    init(levels: [String: Double] = [:]) { self.levels = levels }

    func level(_ id: String) -> Double { levels[id] ?? 0 }

    /// The newest level of a pick; the loudest wins when both scoring and
    /// hearing report within one stale period.
    func report(_ rms: Double, for id: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let value = rms.isFinite ? min(max(rms, 0), 1) : 0
        if let last = reported[id], now - last < 0.02, value < (levels[id] ?? 0) { return }
        reported[id] = now
        if levels[id] != value { levels[id] = value }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.staleAfter / 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.expire(now: ProcessInfo.processInfo.systemUptime) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Levels not reported for `staleAfter` fall to 0; the timer stops when
    /// none is left.
    func expire(now: TimeInterval) {
        for (id, time) in reported where now - time >= Self.staleAfter {
            reported[id] = nil
            levels[id] = nil
        }
        if reported.isEmpty { timer?.invalidate(); timer = nil }
    }
}

// MARK: - The monitor

@MainActor
final class KaraokeMonitor: ObservableObject {
    static let shared = KaraokeMonitor()

    enum Status: Equatable {
        /// Hearing off, Karaoke off, or no mic above Off.
        case off
        /// Waiting for the owner to answer macOS's microphone prompt.
        case asking
        /// This many mics are playing through the Mac.
        case hearing(Int)
        /// Microphone access is off in System Settings.
        case denied
        /// Every heard mic failed; the first one's reason.
        case failed(String)

        /// A line under the Hear mics switch, or nil.
        var caption: String? {
            switch self {
            case .off, .hearing: return nil
            case .asking: return "Waiting for microphone access…"
            case .denied: return "Microphone access is off in System Settings › Privacy & Security › Microphone."
            case .failed(let message): return message
            }
        }
    }

    /// Restarts after a mic's engine stopped by itself, in a row: a run of
    /// `stableRun` seconds or more (an output switched an evening later)
    /// starts the count again.
    static let maximumRestarts = 3
    static let stableRun: TimeInterval = 60

    @Published private(set) var status: Status = .off
    /// Why a heard mic isn't playing, by `KaraokeMicPick.id`.
    @Published private(set) var failures: [String: String] = [:]

    private let hearMics: @MainActor () -> Bool
    private let karaoke: @MainActor () -> Bool
    private let picks: @MainActor () -> [KaraokeMicPick]
    private let effects: @MainActor () -> [String: KaraokeMicEffects]
    private let makeChain: @MainActor (KaraokeMicPick) -> KaraokeMonitorChain
    private let levels: KaraokeMicLevels?
    private let clock: () -> TimeInterval
    private let changes: AnyPublisher<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    private final class Heard {
        let chain: KaraokeMonitorChain
        var applied: KaraokeEffectParameters?
        var restarts = 0
        var startedAt: TimeInterval = 0
        init(chain: KaraokeMonitorChain) { self.chain = chain }
    }
    /// By `KaraokeMicPick.id`.
    private var heard: [String: Heard] = [:]
    /// macOS's answer, asked once each time hearing starts.
    private var access: Bool?
    private var asking = false

    init(hearMics: @escaping @MainActor () -> Bool, karaoke: @escaping @MainActor () -> Bool,
         picks: @escaping @MainActor () -> [KaraokeMicPick],
         effects: @escaping @MainActor () -> [String: KaraokeMicEffects],
         makeChain: @escaping @MainActor (KaraokeMicPick) -> KaraokeMonitorChain,
         levels: KaraokeMicLevels? = nil, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         changes: AnyPublisher<Void, Never>? = nil) {
        self.hearMics = hearMics
        self.karaoke = karaoke
        self.picks = picks
        self.effects = effects
        self.makeChain = makeChain
        self.levels = levels
        self.clock = clock
        self.changes = changes
    }

    /// The app's: the settings and the real engines; in the test host a
    /// chain that plays nothing, so no test can open audio through it.
    convenience init() {
        let options = KaraokeOptions.shared, extras = LunalyrExtras.shared
        let testing = AppRuntime.isUnitTesting
        self.init(hearMics: { options.hearMics }, karaoke: { extras.karaoke },
                  picks: { options.microphones }, effects: { options.micEffects },
                  makeChain: { _ in testing ? KaraokeSilentChain() as KaraokeMonitorChain : KaraokeMonitorEngine() },
                  levels: .shared,
                  changes: Publishers.Merge4(options.$hearMics.map { _ in () }, extras.$karaoke.map { _ in () },
                                             options.$microphones.map { _ in () }, options.$micEffects.map { _ in () })
                      .eraseToAnyPublisher())
    }

    /// Follows the settings. Started by the app delegate, never in the test
    /// host.
    func start() {
        guard cancellables.isEmpty, let changes else { return }
        // @Published fires before the value changes: read it a turn later.
        changes.receive(on: DispatchQueue.main).sink { [weak self] in self?.refresh() }.store(in: &cancellables)
        refresh()
    }

    /// Opens, retunes or closes each mic for the current settings.
    func refresh() {
        let wanted = KaraokeMonitorRule.heard(hearMics: hearMics(), karaoke: karaoke(), picks: picks(), effects: effects())
        let ids = Set(wanted.map(\.id))
        for (id, mic) in heard where !ids.contains(id) { close(id, mic) }
        for id in failures.keys where !ids.contains(id) { failures[id] = nil }
        guard !wanted.isEmpty else {
            // Asked again the next time hearing starts.
            access = nil
            settle(0)
            return
        }
        guard let access else {
            ask(wanted[0])
            return
        }
        guard access else { status = .denied; return }
        let effects = effects()
        var playing = 0
        for pick in wanted {
            let parameters = KaraokeEffectParameters(effects[pick.id] ?? .fresh)
            if let mic = heard[pick.id], mic.chain.isRunning {
                if mic.applied != parameters { mic.chain.apply(parameters); mic.applied = parameters }
                playing += 1
                continue
            }
            guard failures[pick.id] == nil else { continue }
            let mic = heard[pick.id] ?? Heard(chain: makeChain(pick))
            heard[pick.id] = mic
            if mic.restarts > Self.maximumRestarts {
                failures[pick.id] = "\(name(pick)): the microphone stopped. Check it is connected, then turn Hear mics off and on."
                continue
            }
            let id = pick.id
            do {
                try mic.chain.start(pick: pick, parameters: parameters,
                                    level: { [weak self] rms in
                                        MainActor.assumeIsolated { self?.levels?.report(rms, for: id) }
                                    },
                                    stopped: { [weak self] in
                                        MainActor.assumeIsolated { self?.stoppedByItself(id) }
                                    })
                mic.applied = parameters
                mic.startedAt = clock()
                playing += 1
            } catch {
                mic.chain.stop()
                heard[pick.id] = nil
                failures[pick.id] = "\(name(pick)): \(error.localizedDescription)"
            }
        }
        settle(playing)
    }

    /// Closes every mic (Karaoke turned off, quit).
    func stop() {
        for (id, mic) in heard { close(id, mic) }
        failures = [:]
        access = nil
        settle(0)
    }

    /// The mics playing now (tests).
    var heardIDs: [String] { heard.filter { $0.value.chain.isRunning }.map(\.key).sorted() }

    // MARK: Inside

    private func name(_ pick: KaraokeMicPick) -> String {
        let picks = KaraokeMicPick.unique(self.picks())
        return pick.displayName(index: picks.firstIndex { $0.id == pick.id } ?? 0)
    }

    private func ask(_ pick: KaraokeMicPick) {
        guard !asking else { return }
        asking = true
        status = .asking
        let mic = heard[pick.id] ?? Heard(chain: makeChain(pick))
        heard[pick.id] = mic
        mic.chain.authorize { [weak self] granted in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.asking = false
                self.access = granted
                self.refresh()
            }
        }
    }

    private func close(_ id: String, _ mic: Heard) {
        mic.chain.stop()
        heard[id] = nil
    }

    /// An engine stopped by itself (device unplugged, format change): it
    /// is opened again, up to `maximumRestarts` times.
    private func stoppedByItself(_ id: String) {
        guard let mic = heard[id] else { return }
        if clock() - mic.startedAt >= Self.stableRun { mic.restarts = 0 }
        mic.restarts += 1
        mic.applied = nil
        refresh()
    }

    private func settle(_ playing: Int) {
        if playing > 0 {
            status = .hearing(playing)
        } else if let failure = failures.values.sorted().first, !failures.isEmpty {
            status = .failed(failure)
        } else {
            status = .off
        }
    }
}

/// The test host's chain: never opens anything, never plays.
final class KaraokeSilentChain: KaraokeMonitorChain {
    var isRunning: Bool { false }
    func authorize(_ done: @escaping (Bool) -> Void) { done(false) }
    func start(pick: KaraokeMicPick, parameters: KaraokeEffectParameters,
               level: @escaping (Double) -> Void, stopped: @escaping () -> Void) throws {
        throw KaraokeMicrophoneError(message: "Not in tests.")
    }
    func apply(_ parameters: KaraokeEffectParameters) {}
    func stop() {}
}

// MARK: - The engine (the only place a mic is played)

/// One heard mic: its own `AVAudioEngine`, the input unit set to the pick's
/// device (and, for one input of an interface, its channel), through a gain
/// mixer, an `AVAudioUnitDelay` and an `AVAudioUnitReverb` to the main mixer
/// and the Mac's default output. On the main queue.
final class KaraokeMonitorEngine: KaraokeMonitorChain {
    /// The I/O buffer asked of the devices: 256 frames, about 5 ms at
    /// 48 kHz, so the voice comes back with the singing (the HAL takes the
    /// smallest any client asks for; a device that refuses keeps its own).
    static let ioFrames: UInt32 = 256
    /// Levels go to the meters at most this often (s).
    static let levelInterval = 1.0 / 30

    private var engine: AVAudioEngine?
    private var gain: AVAudioMixerNode?
    private var delay: AVAudioUnitDelay?
    private var reverb: AVAudioUnitReverb?
    /// The room loaded, so a slider moving doesn't reload it.
    private var room: AVAudioUnitReverbPreset?
    private var observer: NSObjectProtocol?

    var isRunning: Bool { engine?.isRunning ?? false }

    deinit { stop() }

    func authorize(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: done(true)
        case .notDetermined:
            // macOS shows its microphone prompt (NSMicrophoneUsageDescription).
            AVCaptureDevice.requestAccess(for: .audio) { granted in DispatchQueue.main.async { done(granted) } }
        default: done(false)
        }
    }

    func start(pick: KaraokeMicPick, parameters: KaraokeEffectParameters,
               level: @escaping (Double) -> Void, stopped: @escaping () -> Void) throws {
        stop()
        guard var device = KaraokeMicrophone.deviceID(uid: pick.uid) else {
            throw KaraokeMicrophoneError(message: "The microphone isn't connected.")
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let unit = input.audioUnit else { throw KaraokeMicrophoneError(message: "The microphone isn't available.") }
        // The picked device, before any format is read.
        var status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            throw KaraokeMicrophoneError(message: "Choosing the microphone failed (Core Audio \(status)).")
        }
        var frames = Self.ioFrames
        _ = AudioUnitSetProperty(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0,
                                 &frames, UInt32(MemoryLayout<UInt32>.size))
        let hardware = input.inputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              let stereo = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: 2) else {
            throw KaraokeMicrophoneError(message: "The microphone isn't available.")
        }
        var source = input.outputFormat(forBus: 0)
        if let channel = pick.channel {
            guard channel >= 0, channel < Int(hardware.channelCount),
                  let mono = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: 1) else {
                throw KaraokeMicrophoneError(message: "Input \(channel + 1) isn't on this device.")
            }
            source = mono
        }
        let gain = AVAudioMixerNode(), delay = AVAudioUnitDelay(), reverb = AVAudioUnitReverb()
        [gain, delay, reverb].forEach(engine.attach)
        // A mono input reaches the gain mixer as is (centred in stereo); a
        // whole device's channels are mixed down by it.
        engine.connect(input, to: gain, format: source)
        engine.connect(gain, to: delay, format: stereo)
        engine.connect(delay, to: reverb, format: stereo)
        engine.connect(reverb, to: engine.mainMixerNode, format: stereo)
        if let channel = pick.channel {
            // The client side is one channel: device channel `channel` goes there.
            var map = [Int32(channel)]
            status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 1,
                                          &map, UInt32(MemoryLayout<Int32>.size * map.count))
            guard status == noErr else {
                throw KaraokeMicrophoneError(message: "Choosing Input \(channel + 1) failed (Core Audio \(status)).")
            }
        }
        self.gain = gain
        self.delay = delay
        self.reverb = reverb
        apply(parameters)
        // The meter reads the input as it is, before the volume.
        var lastLevel = 0.0
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastLevel >= Self.levelInterval else { return }
            lastLevel = now
            var rms: Float = 0
            vDSP_rmsqv(data[0], 1, &rms, vDSP_Length(buffer.frameLength))
            let value = Double(rms)
            DispatchQueue.main.async { level(value) }
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            // The device went away or the output changed: close, from the
            // main queue, and let the monitor open it again.
            DispatchQueue.main.async {
                self?.stop()
                stopped()
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            self.engine = engine
            stop()
            throw error
        }
        self.engine = engine
    }

    func apply(_ parameters: KaraokeEffectParameters) {
        gain?.outputVolume = parameters.gain
        if let delay {
            delay.delayTime = parameters.delayTime
            delay.feedback = parameters.delayFeedback
            delay.wetDryMix = parameters.delayMix
            delay.lowPassCutoff = parameters.delayLowPass
            delay.bypass = parameters.delayBypass
        }
        if let reverb {
            if room != parameters.reverbRoom {
                reverb.loadFactoryPreset(parameters.reverbRoom)
                room = parameters.reverbRoom
            }
            reverb.wetDryMix = parameters.reverbMix
            reverb.bypass = parameters.reverbBypass
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        gain = nil
        delay = nil
        reverb = nil
        room = nil
    }
}
