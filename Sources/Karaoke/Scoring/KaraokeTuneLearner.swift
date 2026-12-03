import Combine
import CoreAudio
import Foundation

// MARK: - Karaoke: learning tunes while you listen
//
// With "Learn tunes while I listen" on (Karaoke Controls › Song Melodies,
// on unless turned off), each song played in a music app with timed lyrics is
// listened to its first few times, Karaoke on or off, and the notes of its
// vocal are kept (`KaraokeTuneStore`), so the pitch strip knows them ahead.
// Only notes are kept, never sound. The vocal is taken out of the song by
// SCNet, seconds late (`KaraokeTuneFeed`), or by Apple's isolation where that
// can't run. A song learned by Apple's is learned again, better.
//
// It hears the music app alone (a tap of its processes, not the Mac's whole
// sound), so calls, alerts and videos elsewhere stay out of the tune. A
// browser's or AirPlay's song has no process of its own to tap: not learned.
//
// It stands down while scoring listens (scoring keeps its own listen), in
// Low Power Mode, and for a song already heard `KaraokeTune.mostTakes` times.
// A seek ends one listen and starts another: each is kept only with enough
// of the singing in it.

/// The music app's own sound, through a tap of its processes alone.
@MainActor
final class KaraokePlayerAudio: KaraokeMusicSource {
    /// The music app's bundle identifier now, or nil.
    private let app: @MainActor () -> String?
    private let samples = SystemAudioSamples()
    private var token: UUID?
    private var session: AudioCaptureSession?
    private var processor: AudioPCMProcessor?
    private var opening: Task<Void, Never>?
    private let heard = KaraokeLastHeard()
    /// Real sound has come through since `start` (a tap that macOS refused
    /// delivers exact silence).
    private(set) var audible = false

    init(app: @escaping @MainActor () -> String?) { self.app = app }

    /// Only once macOS has been asked about system audio (onboarding, the
    /// visualisers): starting a tap then raises no new question.
    var permitted: Bool {
        guard #available(macOS 14.2, *) else { return false }
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: AudioCaptureEnvironment.tapConfirmedKey)
            || defaults.bool(forKey: AudioCaptureEnvironment.tapAskedKey)
    }

    var outputLatency: Double { OutputLatencyMonitor.shared.latency }

    /// Seconds since the tap last delivered anything, or since it was opened.
    var silence: TimeInterval { heard.age }

    func start(deliver: @escaping KaraokeMusicSink) {
        guard token == nil else { return }
        audible = false
        OutputLatencyMonitor.shared.start()
        let heard = heard
        heard.touch()
        token = samples.add { left, right, count, rate, host in
            heard.touch()
            deliver(left, right, count, rate, host)
        }
        open()
    }

    func stop() {
        close()
        if let token { samples.remove(token) }
        token = nil
    }

    /// Opens the tap again: the output or the format changed, or it went quiet.
    func reopen() {
        guard token != nil else { return }
        close()
        heard.touch()
        open()
    }

    private func open() {
        guard #available(macOS 14.2, *), let app = app() else { return }
        let processes = AudioOutputActivityMonitor.processes(of: app)
        // None: an empty list would mean the whole Mac.
        guard !processes.isEmpty else {
            KaraokeLog.event("tune learning: \(app) has no audio process to hear")
            return
        }
        let processor = AudioPCMProcessor(target: VisualizerAudio(), listeners: samples) { [weak self] report in
            guard report.audibleAt != nil else { return }
            MainActor.assumeIsolated { if self?.audible == false { self?.audible = true } }
        }
        do {
            let capture = try SystemAudioCapture(processor: processor, processes: processes,
                                                 onFormatChange: { [weak self] in MainActor.assumeIsolated { self?.reopen() } })
            opening = Task { [weak self] in
                do { try await capture.start() } catch {
                    capture.stop()
                    if !Task.isCancelled { KaraokeLog.event("tune learning: the music app couldn't be heard (\(error.localizedDescription))") }
                    return
                }
                guard !Task.isCancelled, let self else { capture.stop(); return }
                self.session = capture
                self.processor = processor
                processor.startAnalysis()
            }
        } catch {
            KaraokeLog.event("tune learning: the music app couldn't be heard (\(error.localizedDescription))")
        }
    }

    private func close() {
        opening?.cancel()
        opening = nil
        processor?.stopAnalysis()
        processor = nil
        session?.stop()
        session = nil
    }
}

/// When something last happened, from any thread.
private final class KaraokeLastHeard: @unchecked Sendable {
    private let lock = NSLock()
    private var at = ProcessInfo.processInfo.systemUptime
    func touch() { lock.lock(); at = ProcessInfo.processInfo.systemUptime; lock.unlock() }
    var age: TimeInterval { lock.lock(); defer { lock.unlock() }; return ProcessInfo.processInfo.systemUptime - at }
}

@MainActor
final class KaraokeTuneLearner: ObservableObject {
    static let shared = KaraokeTuneLearner()

    /// What plays now, as the learner needs it.
    struct Song {
        var title: String
        var artist: String
        var duration: Double
        /// The player's own position (no lyric offset).
        var position: Double
        var playing: Bool
        /// The song's own timed lines (empty while they are looked up), and
        /// what their time is ahead of the player's.
        var lines: [LyricsFetcher.Line]
        var shift: Double

        var key: String { "\(artist)\n\(title)\n\(Int(duration.rounded()))" }
    }

    enum Status: Equatable {
        case off
        /// On, with nothing to learn from right now.
        case waiting
        /// macOS hasn't been asked about system audio yet.
        case notPermitted
        /// The song plays, but nothing has come through for `unheardAfter` s.
        case unheard
        case listening
        /// This song was heard often enough.
        case known
    }

    @Published private(set) var status: Status = .off

    static let interval = 0.5
    /// The position is off from where it should be by this (s): a seek.
    static let seekSlack = 1.0
    /// A song shorter than this (s) is a jingle.
    static let shortest = 30.0
    /// Playing with nothing heard for this long (s): the tap is opened again,
    /// at most `mostReopens` times a listen.
    static let quiet = 8.0
    /// A song's lyrics may still be on their way until here (s): it is heard
    /// meanwhile.
    static let lyricsWithin = 15.0
    static let mostReopens = 3
    static let unheardAfter = 10.0

    private let enabled: @MainActor () -> Bool
    private let busy: @MainActor () -> Bool
    private let song: @MainActor () -> Song?
    private let music: KaraokeMusicSource
    /// Whether real sound has come through `music` since it was started.
    private let audible: @MainActor () -> Bool
    private let makeSeparator: KaraokeHarmonyFeed.SeparatorMaker
    private let makeModel: KaraokeTuneFeed.ModelMaker?
    private let store: KaraokeTuneStore
    private let hostNow: () -> TimeInterval
    private var timer: AnyCancellable?
    private var switched: AnyCancellable?

    /// One listen: a stretch of a song played without a seek.
    private struct Take {
        var song: Song
        let clock: KaraokeSongClock
        let feed: KaraokeTuneFeed
        /// The lines its feed was told of.
        var told = -1
        /// The position and host time at the last tick.
        var position: Double
        var host: TimeInterval
        var hearing = false
        /// When the tap was opened (host s), and whether sound came since.
        var heardFrom: TimeInterval = 0
        var audible = false
        var reopens = 0
    }
    private var take: Take?
    /// The song last found to be known well enough, so its file isn't read
    /// twice a second.
    private var knownKey: String?
    private var checkedKey: String?

    init(enabled: @escaping @MainActor () -> Bool, busy: @escaping @MainActor () -> Bool,
         song: @escaping @MainActor () -> Song?, music: KaraokeMusicSource,
         audible: @escaping @MainActor () -> Bool = { true },
         makeSeparator: @escaping KaraokeHarmonyFeed.SeparatorMaker,
         makeModel: KaraokeTuneFeed.ModelMaker? = nil, store: KaraokeTuneStore,
         hostNow: @escaping () -> TimeInterval = KaraokeSongClock.hostNow) {
        self.enabled = enabled
        self.busy = busy
        self.song = song
        self.music = music
        self.audible = audible
        self.makeSeparator = makeSeparator
        self.makeModel = makeModel
        self.store = store
        self.hostNow = hostNow
    }

    /// The app's own.
    convenience init() {
        let monitor = NowPlayingMonitor.shared
        let player = KaraokePlayerAudio(app: { monitor.activePlayer?.outputBundleID })
        self.init(enabled: { KaraokeOptions.shared.learnTunes },
                  busy: {
                      if case .listening = KaraokeScoringModel.shared.status { return true }
                      return ProcessInfo.processInfo.isLowPowerModeEnabled
                  },
                  song: {
                      guard let track = monitor.current, !track.isStream, monitor.activePlayer?.outputBundleID != nil else { return nil }
                      let lyrics = LyricsViewModel.shared
                      return Song(title: track.title, artist: track.artist, duration: track.duration,
                                  position: monitor.playbackPosition(), playing: monitor.isPlaying, lines: lyrics.lines,
                                  shift: NowPlayingMonitor.syncLead + Settings.shared.lyricOffset
                                      + SongOffsets.shared.offset(for: lyrics.currentQuery))
                  },
                  music: player, audible: { player.audible },
                  makeSeparator: { KaraokeSoundIsolation(sampleRate: $0) }, makeModel: { KaraokeSCNet() }, store: .shared)
    }

    /// Follows the switch; the clock runs only while it is on.
    func start() {
        guard switched == nil else { return }
        switched = KaraokeOptions.shared.$learnTunes.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard let self else { return }
                self.timer = on ? AudioCaptureEnvironment.scheduleOnMain(after: 0, repeating: Self.interval) { [weak self] in
                    self?.tick()
                } : nil
                self.tick()
            }
    }

    /// The kept tunes were cleared: this song may be learned again.
    func tunesChanged() {
        knownKey = nil
        checkedKey = nil
    }

    func tick() {
        guard enabled() else { finish(); set(.off); return }
        guard let now = song(), !busy(), !now.title.isEmpty, now.duration >= Self.shortest, now.position.isFinite else {
            finish()
            set(.waiting)
            return
        }
        let host = hostNow()
        if let running = take {
            let expected = running.position + (running.song.playing ? host - running.host : 0)
            // The next song, a seek, or the song played again.
            if running.song.key != now.key || abs(now.position - expected) > Self.seekSlack { finish() }
        }
        guard music.permitted else { finish(); set(.notPermitted); return }
        if checkedKey != now.key {
            checkedKey = now.key
            let best = makeModel != nil && KaraokeTuneFeed.usable ? 1 : 0
            let listens = store.listens(title: now.title, artist: now.artist, duration: now.duration, hearing: best)
            knownKey = listens >= KaraokeTune.mostTakes ? now.key : nil
        }
        guard knownKey != now.key else { finish(); set(.known); return }
        // Without timed lyrics there is no telling the singer from a synth.
        guard !KaraokeSchedule.sung(now.lines).isEmpty || now.position < Self.lyricsWithin else { finish(); set(.waiting); return }
        if take == nil {
            guard now.playing else { set(.waiting); return }
            let clock = KaraokeSongClock()
            let feed = KaraokeTuneFeed(songTime: { clock.songTime(atHost: $0) }, makeSeparator: makeSeparator, makeModel: makeModel)
            take = Take(song: now, clock: clock, feed: feed, position: now.position, host: host)
        }
        take?.song = now
        take?.position = now.position
        take?.host = host
        take?.clock.set(song: now.position, host: host, playing: now.playing)
        if let take, take.told != now.lines.count {
            self.take?.told = now.lines.count
            let lines = KaraokeScoringSong(lines: now.lines).lines
            take.feed.setSung(lines.isEmpty ? nil : lines.map { KaraokeTune.window($0.start, $0.end, shift: now.shift) })
        }
        hear(now.playing)
        guard now.playing else { set(.waiting); return }
        if audible() {
            take?.audible = true
            set(.listening)
        } else if let take, host - take.heardFrom > Self.unheardAfter {
            if status != .unheard { KaraokeLog.event("tune learning: nothing heard from the music app") }
            set(.unheard)
        } else if status != .unheard {
            set(.waiting)
        }
    }

    /// Opens the tap while the song plays and closes it while it is paused.
    private func hear(_ wanted: Bool) {
        guard let take else { return }
        if wanted {
            take.feed.setLatency(music.outputLatency)
            if !take.hearing {
                let feed = take.feed
                self.take?.hearing = true
                self.take?.heardFrom = hostNow()
                music.start { left, right, count, rate, host in
                    feed.push(left: left, right: right, count: count, rate: rate, host: host)
                }
            } else if let player = music as? KaraokePlayerAudio, player.silence > Self.quiet, take.reopens < Self.mostReopens {
                self.take?.reopens += 1
                player.reopen()
            }
        } else if take.hearing {
            self.take?.hearing = false
            music.stop()
        }
    }

    /// The listen is over: its notes are kept if enough was heard, once the
    /// last seconds are worked out.
    private func finish() {
        guard let ended = take else { return }
        take = nil
        if ended.hearing { music.stop() }
        guard ended.audible else { return }
        let before = saving
        saving = Task { [weak self] in
            await before?.value
            guard let heard = await ended.feed.finished() else { return }
            self?.keep(heard, of: ended)
        }
    }

    /// The last listen's notes being worked out and kept (tests wait for it).
    private(set) var saving: Task<Void, Never>?

    private func keep(_ heard: KaraokeTuneFeed.Heard, of ended: Take) {
        // What came after the last tick may be another song, or after a seek.
        let frames = heard.frames.filter { $0.time <= ended.position }
        let song = KaraokeScoringSong(lines: ended.song.lines)
        var found = KaraokeTune.learned(title: ended.song.title, artist: ended.song.artist, duration: ended.song.duration,
                                        frames: frames, song: song, shift: ended.song.shift, framesShift: 0)
        found.tune?.hearing = heard.hearing
        // A glimpse of a song (skipped, or sought) isn't worth a log line.
        guard found.tune != nil || Double(frames.count) * KaraokePitch.hopSeconds > Self.shortest else { return }
        KaraokeLog.tune(found, saved: found.tune.map(store.keepLearned) ?? false,
                        while: heard.hearing > 0 ? "listening (SCNet)" : "listening")
        checkedKey = nil
    }

    private func set(_ new: Status) { if status != new { status = new } }
}
