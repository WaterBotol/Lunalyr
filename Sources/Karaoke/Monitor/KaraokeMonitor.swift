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
    /// The mic joined to the Mac's output; removed in `stop()`.
    private var route: KaraokeMonitorRoute?
    /// Listens for the Mac's default output changing.
    private var outputChanged: AudioObjectPropertyListenerBlock?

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
        guard let mic = KaraokeMicrophone.deviceID(uid: pick.uid) else {
            throw KaraokeMicrophoneError(message: "The microphone isn't connected.")
        }
        // The mic's input and the Mac's output as one device (see
        // `KaraokeMonitorRoute`). Kept before anything can throw, so `stop()`
        // (here, or the monitor's after a throw) removes it.
        let route = try KaraokeMonitorRoute(mic: mic, micUID: pick.uid)
        self.route = route
        var device = route.device
        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let unit = input.audioUnit else { throw KaraokeMicrophoneError(message: "The microphone isn't available.") }
        // The device, before any format is read.
        var status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            throw KaraokeMicrophoneError(message: "Choosing the microphone failed (Core Audio \(status)).")
        }
        if var map = route.outputMap {
            // Before any format is read or node connected (setting it on a
            // connected engine changes its configuration, which stops it).
            // Device channel i plays client channel map[i]: the mic's own
            // outputs (a headphone jack) get nothing, the Mac's output the
            // stereo mix.
            status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 0,
                                          &map, UInt32(MemoryLayout<Int32>.size * map.count))
            guard status == noErr else {
                throw KaraokeMicrophoneError(message: "Choosing this Mac's output failed (Core Audio \(status)).")
            }
        }
        var frames = Self.ioFrames
        _ = AudioUnitSetProperty(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0,
                                 &frames, UInt32(MemoryLayout<UInt32>.size))
        let hardware = input.inputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              let stereo = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: 2) else {
            throw KaraokeMicrophoneError(message: "The microphone isn't available.")
        }
        // The mic's own inputs: on a joined route the output's inputs (a
        // headset's mic, say) follow them and are left out.
        let micInputs = route.micInputs ?? Int(hardware.channelCount)
        var source = input.outputFormat(forBus: 0)
        var inputMap: [Int32]?
        if let channel = pick.channel {
            guard channel >= 0, channel < micInputs,
                  let mono = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate, channels: 1) else {
                throw KaraokeMicrophoneError(message: "Input \(channel + 1) isn't on this device.")
            }
            source = mono
            inputMap = [Int32(channel)]
        } else if route.micInputs != nil {
            guard micInputs > 0,
                  let mic = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate,
                                          channels: AVAudioChannelCount(micInputs)) else {
                throw KaraokeMicrophoneError(message: "The microphone isn't available.")
            }
            source = mic
            inputMap = (0..<micInputs).map(Int32.init)
        }
        let gain = AVAudioMixerNode(), delay = AVAudioUnitDelay(), reverb = AVAudioUnitReverb()
        [gain, delay, reverb].forEach(engine.attach)
        // A mono input reaches the gain mixer as is (centred in stereo); a
        // whole device's channels are mixed down by it.
        engine.connect(input, to: gain, format: source)
        engine.connect(gain, to: delay, format: stereo)
        engine.connect(delay, to: reverb, format: stereo)
        engine.connect(reverb, to: engine.mainMixerNode, format: stereo)
        if var map = inputMap {
            // Client channel i is device channel map[i]: one input of an
            // interface, or the mic's own inputs.
            status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 1,
                                          &map, UInt32(MemoryLayout<Int32>.size * map.count))
            guard status == noErr else {
                let what = pick.channel.map { "Input \($0 + 1)" } ?? "the microphone"
                throw KaraokeMicrophoneError(message: "Choosing \(what) failed (Core Audio \(status)).")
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
            // main queue, and let the monitor open it again (once, even if
            // the output listener below heard the same change). A real
            // change stops the engine; a joined route whose mic has outputs
            // of its own posts one while it settles and keeps running, and
            // that one is let be.
            DispatchQueue.main.async {
                guard let self, let engine = self.engine, !engine.isRunning else { return }
                self.stop()
                stopped()
            }
        }
        // The Mac's output changed (headphones, AirPlay, a TV): the route
        // still plays to the old one, so close and let the monitor open it
        // again on the new output.
        let outputChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.engine != nil else { return }
            self.stop()
            stopped()
        }
        var address = KaraokeMonitorRoute.defaultOutputAddress
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address,
                                               DispatchQueue.main, outputChanged) == noErr {
            self.outputChanged = outputChanged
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
        if let outputChanged {
            var address = KaraokeMonitorRoute.defaultOutputAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address,
                                                   DispatchQueue.main, outputChanged)
        }
        outputChanged = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        // After the engine, which was playing through it.
        route?.close()
        route = nil
        gain = nil
        delay = nil
        reverb = nil
        room = nil
    }
}

// MARK: - The route: the mic in, the Mac's output out

/// Where a heard mic plays. On a Mac an `AVAudioEngine`'s input and output
/// are one audio unit on one device, so pointing the engine at a mic alone
/// also sends its output to the mic: a mic with no output (most USB and
/// wireless mics) fails with Core Audio -10875, and one with a headphone jack
/// plays there instead of through the Mac. So a private aggregate device
/// joins the two: the mic first (drift-compensated), then the Mac's default
/// output (the clock). The engine only reads the mic's input when the mic
/// comes first. An aggregate keeps every channel of both (the sub-device
/// channel keys are ignored), so the engine's channel maps pick the mic's
/// inputs (`micInputs`, the first ones) and send the mix to the output's
/// channels only (`outputMap`, after the mic's own outputs). A mic that is
/// itself the default output (a headset) is used as it is. Private: no other
/// app and no Audio MIDI Setup sees it, and it goes when Lunalyr quits.
final class KaraokeMonitorRoute {
    /// The device the engine opens: the aggregate, or the mic itself.
    let device: AudioDeviceID
    /// On a joined route: how many inputs are the mic's (channels 0..<n).
    /// Nil when the mic is used as it is.
    let micInputs: Int?
    /// On a joined route, the output channel map: -1 for each of the mic's
    /// own outputs, then the output's channels playing the stereo mix.
    let outputMap: [Int32]?
    private var aggregate: AudioDeviceID?

    static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// `output` is the Mac's default output unless given (a check that
    /// plays to a virtual device instead).
    init(mic: AudioDeviceID, micUID: String, output given: AudioDeviceID? = nil) throws {
        var address = Self.defaultOutputAddress
        var output = given ?? 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        if given == nil {
            _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &output)
        }
        guard output != 0, let outputUID = Self.uid(of: output) else {
            throw KaraokeMicrophoneError(message: "No sound output is available.")
        }
        guard let description = Self.description(micUID: micUID, outputUID: outputUID,
                                                 uid: "local.verso.custom.hearmics.\(UUID().uuidString)") else {
            device = mic
            micInputs = nil
            outputMap = nil
            return
        }
        micInputs = Self.channels(mic, kAudioObjectPropertyScopeInput)
        outputMap = Self.outputMap(micOutputs: Self.channels(mic, kAudioObjectPropertyScopeOutput),
                                   outputs: Self.channels(output, kAudioObjectPropertyScopeOutput))
        var made = AudioDeviceID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &made)
        guard status == noErr, made != 0 else {
            throw KaraokeMicrophoneError(message: "Joining the microphone to this Mac's output failed (Core Audio \(status)).")
        }
        aggregate = made
        device = made
        // Made asynchronously by the HAL: wait (briefly) until it is alive.
        guard Self.waitUntilAlive(made) else {
            close()
            throw KaraokeMicrophoneError(message: "The microphone wasn't ready. Turn Hear mics off and on.")
        }
    }

    deinit { close() }

    func close() {
        if let aggregate { AudioHardwareDestroyAggregateDevice(aggregate) }
        aggregate = nil
    }

    /// The private aggregate's description, or nil when the mic is the
    /// output (nothing to join). The mic comes first; the output is the
    /// clock, and the mic follows it.
    static func description(micUID: String, outputUID: String, uid: String) -> [String: Any]? {
        guard micUID != outputUID else { return nil }
        return [
            kAudioAggregateDeviceNameKey: "Lunalyr Hear Mics",
            kAudioAggregateDeviceUIDKey: uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: micUID, kAudioSubDeviceDriftCompensationKey: true],
                [kAudioSubDeviceUIDKey: outputUID]
            ]
        ]
    }

    /// Silence on the mic's own outputs, then the stereo mix on the
    /// output's first two channels (one, for a mono output).
    static func outputMap(micOutputs: Int, outputs: Int) -> [Int32] {
        Array(repeating: -1, count: max(micOutputs, 0)) + (0..<max(outputs, 0)).map { $0 < 2 ? Int32($0) : -1 }
    }

    private static func channels(_ device: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
            .reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func uid(of device: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    /// Up to half a second, on the caller's (main) queue; it is usually
    /// alive at once.
    private static func waitUntilAlive(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        for _ in 0..<25 {
            var alive: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &alive) == noErr, alive != 0 { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return false
    }
}
