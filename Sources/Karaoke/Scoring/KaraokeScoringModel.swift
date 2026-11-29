import AVFoundation
import Combine
import Foundation

// MARK: - Karaoke scoring, Tier 1: what the app holds while a song plays
//
// `KaraokeScoringModel.shared` listens only while all of these hold: Scoring
// is on (KaraokeOptions.scoring, off by default), Karaoke is on
// (LunalyrExtras.karaoke), the song has timed lines, and it is playing. It
// closes the microphone as soon as one stops holding (paused, lyrics gone,
// a switch turned off) and after the song's last line. It starts over for
// each song. The caller feeds it the song's position (`update`), so it has
// no clock of its own to go wrong.

/// The song's position against the host clock, shared with the scoring
/// queue: frames are stamped on the host clock, and this turns them into
/// song seconds.
final class KaraokeSongClock: @unchecked Sendable {
    private let lock = NSLock()
    private var song = 0.0
    private var host: TimeInterval = 0
    private var playing = false

    /// Seconds on the clock audio buffers are stamped with
    /// (`AVAudioTime.seconds(forHostTime:)`).
    static func hostNow() -> TimeInterval { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    func set(song: Double, host: TimeInterval, playing: Bool) {
        lock.lock(); defer { lock.unlock() }
        self.song = song; self.host = host; self.playing = playing
    }

    /// The song position at `host`, or nil while paused.
    func songTime(atHost time: TimeInterval) -> Double? {
        lock.lock(); defer { lock.unlock() }
        guard playing else { return nil }
        return song + (time - host)
    }
}

@MainActor
final class KaraokeScoringModel: ObservableObject {
    static let shared = KaraokeScoringModel()

    enum Status: Equatable {
        /// Scoring or Karaoke is off.
        case off
        /// On, but nothing to score right now (no timed lyrics, paused, or
        /// the song's singing is over).
        case waiting
        /// Waiting for the owner to answer macOS's microphone prompt.
        case asking
        case listening
        /// Microphone access is off in System Settings.
        case denied
        case failed(String)

        /// A line for the menu-bar panel's Scoring row.
        var caption: String? {
            switch self {
            case .off, .waiting: return nil
            case .asking: return "Waiting for microphone access…"
            case .listening: return "Listening"
            case .denied: return "Microphone access is off in System Settings › Privacy & Security › Microphone."
            case .failed(let message): return message
            }
        }
    }

    @Published private(set) var status: Status = .off
    /// The live trail and technique pop-ups.
    @Published private(set) var live = KaraokeLiveState()
    /// The end-of-song breakdown, once the last line has gone (nil when too
    /// little was sung to score).
    @Published private(set) var result: KaraokeScore?
    /// The song time the end card comes in at (the last line gone).
    @Published private(set) var cardStart: Double?

    /// Under this share of the words sung, no card is shown (the owner left
    /// Scoring on but didn't sing this one).
    static let minimumVoicedShare = 0.1

    private let enabled: @MainActor () -> Bool
    private let pick: @MainActor () -> KaraokeMicPick?
    private let makeInput: () -> KaraokeAudioInput
    private let hostNow: () -> TimeInterval
    private let clock = KaraokeSongClock()
    private var changes: AnyCancellable?

    private var lines: [LyricsFetcher.Line] = []
    /// The lines' timing (what the score depends on): a romanisation or
    /// translation arriving mid-song doesn't start the song over.
    private var timing: [Double] = []
    private var firstStart: Double?
    private var songID: String?
    /// Restarts after the input stopped by itself (a device unplugged),
    /// this song; after `maximumRestarts` it gives up.
    private var restarts = 0
    static let maximumRestarts = 3
    private var session: KaraokeScoringSession?
    private var generation = 0
    private var finished = false
    private var failedThisSong = false
    private var running = false
    private var lastTime: Double?
    private var lastPlaying = false

    /// - Parameters:
    ///   - enabled: whether Scoring and Karaoke are both on.
    ///   - pick: the picked microphone (`KaraokeOptions.microphones`); none: no listening.
    ///   - makeInput: the audio input, made when first needed for a song.
    ///   - changes: fires when `enabled` may have changed.
    init(enabled: @escaping @MainActor () -> Bool,
         pick: @escaping @MainActor () -> KaraokeMicPick? = { nil },
         makeInput: @escaping () -> KaraokeAudioInput,
         hostNow: @escaping () -> TimeInterval = KaraokeSongClock.hostNow,
         changes: AnyPublisher<Void, Never>? = nil) {
        self.enabled = enabled
        self.pick = pick
        self.makeInput = makeInput
        self.hostNow = hostNow
        self.changes = changes?.receive(on: DispatchQueue.main).sink { [weak self] in self?.refresh() }
    }

    /// The app's: Scoring and Karaoke from their settings, the real mic.
    convenience init() {
        let options = KaraokeOptions.shared, extras = LunalyrExtras.shared
        self.init(enabled: { options.scoring && extras.karaoke && !options.microphones.isEmpty },
                  pick: { options.microphones.first },
                  makeInput: { KaraokeMicrophone() },
                  changes: Publishers.Merge3(options.$scoring.map { _ in () }, extras.$karaoke.map { _ in () },
                                             options.$microphones.map { _ in () }).eraseToAnyPublisher())
    }

    /// Feed it the playing song: an ID that changes with the song, its lines
    /// (as the karaoke stage draws them), the position in song seconds (nil
    /// when unknown) and whether it is playing. Cheap when nothing changed:
    /// call it on every frame or clock tick.
    func update(song id: String?, lines: [LyricsFetcher.Line], time: Double?, playing: Bool) {
        let timing = lines == self.lines ? self.timing : Self.timing(of: lines)
        if id != songID || timing != self.timing {
            begin(song: id, lines: lines, timing: timing)
        } else if let time, let first = firstStart, time < first - 1, let last = lastTime, last >= first {
            // Back to the start (played again, or sought back): score afresh.
            begin(song: id, lines: lines, timing: timing)
        } else {
            self.lines = lines
        }
        lastTime = time
        lastPlaying = playing
        if let time { clock.set(song: time, host: hostNow(), playing: playing) }
        else { clock.set(song: 0, host: hostNow(), playing: false) }
        if let time, let card = cardStart, time >= card, !finished { finish() }
        refresh()
    }

    /// Opens or closes the microphone for the current state.
    func refresh() {
        // The input stopped by itself (device gone, format change).
        if running, let input = session?.input, !input.isRunning {
            running = false
            restarts += 1
            if restarts > Self.maximumRestarts {
                failedThisSong = true
                status = .failed("The microphone stopped. Check it is connected, then play the song again.")
            } else if status == .listening {
                status = .waiting
            }
        }
        let timed = !KaraokeSchedule.sung(lines).isEmpty
        let on = enabled()
        let wanted = on && timed && lastPlaying && lastTime != nil && !finished && !failedThisSong
            && status != .denied
        if wanted, !running, status != .asking {
            listen()
        } else if !wanted, running {
            session?.pause()
            running = false
        }
        if !on { status = .off; if running { session?.pause(); running = false } }
        else if !wanted, status == .off || status == .listening { status = .waiting }
    }

    /// Closes the microphone and forgets the song (Karaoke turned off, quit).
    func stop() {
        session?.stop()
        session = nil
        running = false
        generation += 1
        status = enabled() ? .waiting : .off
    }

    // MARK: Inside

    /// Start times and ends of the sung lines and their words.
    static func timing(of lines: [LyricsFetcher.Line]) -> [Double] {
        let song = KaraokeScoringSong(lines: lines)
        return song.lines.flatMap { [$0.start, $0.end] } + song.words.flatMap { [$0.start, $0.end] }
    }

    private func begin(song id: String?, lines: [LyricsFetcher.Line], timing: [Double]) {
        session?.stop()
        session = nil
        running = false
        generation += 1
        songID = id
        self.lines = lines
        self.timing = timing
        firstStart = KaraokeSchedule.sung(lines).first.map { lines[$0].start }
        restarts = 0
        finished = false
        failedThisSong = false
        live = KaraokeLiveState()
        result = nil
        if status == .listening || status == .asking || status.isFailure { status = .waiting }
        cardStart = KaraokeSchedule(lines: lines).entries.last.map { $0.leave + KaraokeSchedule.fadeOut }
    }

    private func listen() {
        status = .asking
        let generation = self.generation
        let input = session == nil ? makeInput() : nil
        let authorizer = input ?? sessionInput
        authorizer?.authorize { [weak self] granted in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                guard granted else { self.status = .denied; return }
                self.open(with: input, generation: generation)
            }
        }
    }

    private var sessionInput: KaraokeAudioInput? { session?.input }

    private func open(with input: KaraokeAudioInput?, generation: Int) {
        // The state may have moved on while the prompt was up.
        let timed = !KaraokeSchedule.sung(lines).isEmpty
        guard enabled(), timed, lastPlaying, !finished else { status = enabled() ? .waiting : .off; return }
        if session == nil, let input {
            session = KaraokeScoringSession(lines: lines, input: input, songTime: { [clock] in clock.songTime(atHost: $0) },
                                            onLive: { [weak self] state in
                                                MainActor.assumeIsolated {
                                                    guard let self, self.generation == generation else { return }
                                                    self.live = state
                                                }
                                            })
        }
        do {
            guard let pick = pick() else { status = .waiting; return }
            try session?.start(pick: pick)
            running = true
            status = .listening
        } catch {
            failedThisSong = true
            status = .failed(error.localizedDescription)
        }
    }

    private func finish() {
        finished = true
        guard let session else { return }
        let score = session.stop()
        running = false
        result = score.details.voicedShare >= Self.minimumVoicedShare ? score : nil
        if status == .listening { status = .waiting }
    }
}

private extension KaraokeScoringModel.Status {
    var isFailure: Bool { if case .failed = self { return true } else { return false } }
}
