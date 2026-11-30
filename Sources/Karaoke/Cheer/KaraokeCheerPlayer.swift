import AVFoundation
import Foundation
import os

// MARK: - Playing the Cheer pad's sounds
//
// Through the default output, mixed with the song, at the Cheer volume, and
// only when a tile is pressed or the automatic cheer goes off. Nothing is
// made or opened at launch: the engine is built at the first sound and
// stopped again a few seconds after the last one ends, so the output isn't
// held open. It never touches an input. The test host gets a player that
// only records what it was asked to play.

@MainActor
protocol KaraokeCheerPlaying: AnyObject {
    /// Plays `sound` once at `volume` (0…1). Nothing at 0.
    func play(_ sound: KaraokeCheerSound, volume: Double)
}

/// Plays nothing; remembers each request (the test host's player, and the
/// tests' fake).
@MainActor
final class KaraokeCheerSilentPlayer: KaraokeCheerPlaying {
    private(set) var played: [(sound: KaraokeCheerSound, volume: Double)] = []

    func play(_ sound: KaraokeCheerSound, volume: Double) { played.append((sound, volume)) }
}

/// The app's player: AVAudioEngine with a few player nodes, so sounds can
/// overlap.
@MainActor
final class KaraokeCheerEnginePlayer: KaraokeCheerPlaying {
    /// Sounds that can play at once; a fifth cuts the oldest.
    static let voices = 4
    /// The engine stops this long (s) after the last sound ends.
    static let idleStop = 3.0

    private var engine: AVAudioEngine?
    private var nodes: [AVAudioPlayerNode] = []
    private var next = 0
    private var buffers: [KaraokeCheerSound: AVAudioPCMBuffer] = [:]
    /// When the last sound asked for ends (uptime, s).
    private var quietFrom = 0.0
    private var stopLater: DispatchWorkItem?
    private var changeObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "local.verso.custom", category: "KaraokeCheer")

    /// The sounds' own format: mono at 44.1 kHz (the recordings', and the
    /// synth's). The mixer converts it to the output's.
    static let format = AVAudioFormat(standardFormatWithSampleRate: KaraokeCheerSynth.sampleRate, channels: 1)

    func play(_ sound: KaraokeCheerSound, volume: Double) {
        guard volume > 0.005, let buffer = buffer(for: sound), let engine = prepared() else { return }
        if !engine.isRunning {
            do { try engine.start() } catch {
                log.error("Cheer sound could not start the output: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
        let node = nodes[next]
        next = (next + 1) % nodes.count
        // Reusing a node cuts what it was playing.
        node.stop()
        node.volume = Float(min(max(volume, 0), 1))
        node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        node.play()
        let now = ProcessInfo.processInfo.systemUptime
        quietFrom = max(quietFrom, now + Double(buffer.frameLength) / buffer.format.sampleRate)
        stopWhenQuiet(after: quietFrom - now + Self.idleStop)
    }

    /// The sound as a buffer, read once: its recording, or the synthesised
    /// one if the recording can't be read.
    private func buffer(for sound: KaraokeCheerSound) -> AVAudioPCMBuffer? {
        if let buffer = buffers[sound] { return buffer }
        guard let format = Self.format else { return nil }
        if let recording = Self.recording(sound, format: format) {
            buffers[sound] = recording
            return recording
        }
        log.error("Cheer sound \(sound.rawValue, privacy: .public) recording unreadable; using the synthesised one")
        let samples = KaraokeCheerSynth.samples(sound)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            channel.update(from: base, count: samples.count)
        }
        buffers[sound] = buffer
        return buffer
    }

    /// The bundled recording (`KaraokeCheerSound.recording`), as a buffer
    /// in `format`: the files are mono at 44.1 kHz, so it is read as is.
    static func recording(_ sound: KaraokeCheerSound, format: AVAudioFormat,
                          bundle: Bundle = .main) -> AVAudioPCMBuffer? {
        guard let url = bundle.url(forResource: sound.recording, withExtension: "m4a"),
              let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
              file.processingFormat.sampleRate == format.sampleRate,
              file.processingFormat.channelCount == format.channelCount,
              file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { return nil }
        do { try file.read(into: buffer) } catch { return nil }
        return buffer.frameLength > 0 ? buffer : nil
    }

    /// The engine and its player nodes, built at the first sound.
    private func prepared() -> AVAudioEngine? {
        if let engine { return engine }
        guard let format = Self.format else { return nil }
        let engine = AVAudioEngine()
        var nodes: [AVAudioPlayerNode] = []
        for _ in 0..<Self.voices {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            nodes.append(node)
        }
        engine.prepare()
        // The output changed (headphones in, a new default device): the
        // engine stops; the next sound builds a fresh one.
        changeObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.drop() }
        }
        self.engine = engine
        self.nodes = nodes
        next = 0
        return engine
    }

    /// Stops the engine once every sound has ended and `idleStop` passed.
    private func stopWhenQuiet(after delay: Double) {
        stopLater?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, ProcessInfo.processInfo.systemUptime >= self.quietFrom else { return }
                self.engine?.stop()
            }
        }
        stopLater = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }

    private func drop() {
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        changeObserver = nil
        stopLater?.cancel()
        stopLater = nil
        engine?.stop()
        engine = nil
        nodes = []
    }
}
