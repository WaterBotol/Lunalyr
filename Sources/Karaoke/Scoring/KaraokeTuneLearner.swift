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
// SCNet, seconds late (`KaraokeTuneFeed`), and its pitch heard by SwiftF0
// (`KaraokeStemPitch`), or by Apple's isolation and YIN where that can't run.
// A song learned an older way is learned again, better.
//
// It hears the music app alone (a tap of its processes, not the Mac's whole
// sound), so calls, alerts and videos elsewhere stay out of the tune. A
// browser's or AirPlay's song has no process of its own to tap: not learned.
//
// It stands down while scoring listens (scoring keeps its own listen), in
// Low Power Mode, and where enough was heard (`KaraokeTuneStore.wanting`).
// One play of a song is one listen, skips and rewinds in it too, kept only
// with enough of the singing in it.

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
        /// On, with nothing to learn from right now (or from this part).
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
    /// Back within this (s) of the start, and what it took to notice, from the
    /// song's second half: the song again, not a rewind.
    static let restart = 3.0
    /// Listening begins this long (s) before a part worth hearing.
    static let ahead = 12.0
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
    /// How late (s) a skip made in the player may be noticed.
    private let notice: @MainActor () -> Double
    private let makeSeparator: KaraokeHarmonyFeed.SeparatorMaker
    private let makeModel: KaraokeTuneFeed.ModelMaker?
    private let store: KaraokeTuneStore
    private let hostNow: () -> TimeInterval
    private var timer: AnyCancellable?
    private var switched: AnyCancellable?

    /// One listen: one play of a song.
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
    /// What of the song is worth hearing (the player's time), nil until its
    /// lines are known; looked up once for the song and its lines, not twice
    /// a second.
    private var wanting: [ClosedRange<Double>]?
    private var checked: (key: String, lines: Int, hearing: Int)?

    init(enabled: @escaping @MainActor () -> Bool, busy: @escaping @MainActor () -> Bool,
         song: @escaping @MainActor () -> Song?, music: KaraokeMusicSource,
         audible: @escaping @MainActor () -> Bool = { true }, notice: @escaping @MainActor () -> Double = { 2.5 },
         makeSeparator: @escaping KaraokeHarmonyFeed.SeparatorMaker,
         makeModel: KaraokeTuneFeed.ModelMaker? = nil, store: KaraokeTuneStore,
         hostNow: @escaping () -> TimeInterval = KaraokeSongClock.hostNow) {
        self.enabled = enabled
        self.busy = busy
        self.song = song
        self.music = music
        self.audible = audible
        self.notice = notice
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
                  // The player is asked where it is this often, give or take.
                  notice: { (monitor.resyncInterval ?? 2) * 1.1 + 0.3 },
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
    func tunesChanged() { checked = nil }

    func tick() {
        guard enabled() else { finish(); set(.off); return }
        guard let now = song(), !busy(), !now.title.isEmpty, now.duration >= Self.shortest, now.position.isFinite else {
            finish()
            set(.waiting)
            return
        }
        let host = hostNow()
        var skipped: Double?
        if let running = take {
            let expected = running.position + (running.song.playing ? host - running.host : 0)
            let sought = running.song.key == now.key && abs(now.position - expected) > Self.seekSlack
            // The next song, or the song again. Cut short, that was noticed late too.
            if running.song.key != now.key || (sought && now.position < Self.restart + notice() && expected > now.duration / 2) {
                finish(late: expected < running.song.duration - Self.restart ? notice() : 0)
            } else if sought {
                skipped = running.host - notice()
            }
        }
        guard music.permitted else { finish(); set(.notPermitted); return }
        let best = makeModel != nil && KaraokeTuneFeed.usable ? KaraokeTuneFeed.stemHearing : 0
        if checked.map({ $0 != (now.key, now.lines.count, best) }) ?? true {
            checked = (now.key, now.lines.count, best)
            let sung = windows(now)
            wanting = sung.isEmpty ? nil : store.wanting(title: now.title, artist: now.artist, duration: now.duration, hearing: best, sung: sung)
        }
        if wanting?.isEmpty == true { finish(); set(.known); return }
        // Without timed lyrics there is no telling the singer from a synth.
        guard !KaraokeSchedule.sung(now.lines).isEmpty || now.position < Self.lyricsWithin else { finish(); set(.waiting); return }
        if take == nil {
            guard now.playing else { set(.waiting); return }
            // The rest was heard often enough.
            if let wanting, !wanting.contains(where: { $0.lowerBound - Self.ahead <= now.position && now.position < $0.upperBound }),
               wanting.count < windows(now).count { set(.waiting); return }
            let clock = KaraokeSongClock()
            let feed = KaraokeTuneFeed(songTime: { clock.songTime(atHost: $0) }, makeSeparator: makeSeparator, makeModel: makeModel)
            take = Take(song: now, clock: clock, feed: feed, position: now.position, host: host)
        }
        take?.song = now
        take?.position = now.position
        take?.host = host
        take?.clock.set(song: now.position, host: host, playing: now.playing)
        // After the clock: what comes from now on is told by it rightly.
        if let skipped { take?.feed.cut(after: skipped) }
        if let take, take.told != now.lines.count {
            self.take?.told = now.lines.count
            let sung = windows(now)
            take.feed.setSung(sung.isEmpty ? nil : sung)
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

    /// Where the song's lines may be sung, in the player's time.
    private func windows(_ song: Song) -> [ClosedRange<Double>] {
        KaraokeScoringSong(lines: song.lines).lines.map { KaraokeTune.window($0.start, $0.end, shift: song.shift) }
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
    /// last seconds are worked out. What came after the last tick may be
    /// another song, and so may the `late` s before it.
    private func finish(late: Double = 0) {
        guard let ended = take else { return }
        take = nil
        if ended.hearing { music.stop() }
        guard ended.audible else { return }
        let before = saving
        saving = Task { [weak self] in
            await before?.value
            guard let heard = await ended.feed.finished(at: ended.host - late) else { return }
            self?.keep(heard, of: ended)
        }
    }

    /// The last listen's notes being worked out and kept (tests wait for it).
    private(set) var saving: Task<Void, Never>?

    private func keep(_ heard: KaraokeTuneFeed.Heard, of ended: Take) {
        let frames = heard.frames
        let song = KaraokeScoringSong(lines: ended.song.lines)
        var found = KaraokeTune.judged(title: ended.song.title, artist: ended.song.artist, duration: ended.song.duration,
                                       frames: frames, song: song, shift: ended.song.shift, framesShift: 0)
        found.tune?.hearing = heard.hearing
        found.partial?.hearing = heard.hearing
        // A glimpse of a song (skipped, or sought) isn't worth a log line.
        guard found.tune != nil || Double(frames.count) * KaraokePitch.hopSeconds > Self.shortest else { return }
        if UserDefaults.standard.bool(forKey: Self.dumpKey) { Self.dump(frames, of: ended.song, rmvpe: heard.rmvpe) }
        let (saved, aside) = store.keep(found)
        let kept = saved ? store.learned(title: ended.song.title, artist: ended.song.artist, duration: ended.song.duration) : nil
        let diagnosis = KaraokeTune.Diagnosis(frames, song: song, shift: ended.song.shift, framesShift: 0)
        KaraokeLog.tune((found.tune, found.heard, found.sung), saved: saved,
                        while: heard.hearing == KaraokeTune.stemHearing ? "listening (SCNet, SwiftF0)"
                            : heard.hearing > 0 ? "listening (SCNet)" : "listening",
                        diagnosis: diagnosis, kept: kept, aside: aside, partial: found.partial)
        checked = nil
    }

    private func set(_ new: Status) { if status != new { status = new } }

    /// A test build's switch: each listen's frames, as SwiftF0 heard them
    /// (pitch and confidence a 10 ms frame, no sound), go to a file in
    /// Application Support/Lunalyr/Debug/Listens, to look into what a song's
    /// singing gives.
    nonisolated static let dumpKey = "custom.karaoke.keepListenFrames"

    nonisolated static func dump(_ frames: [KaraokeMelody.Frame], of song: Song, rmvpe: [KaraokeRMVPEShadow.Frame] = []) {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let folder = base.appendingPathComponent("Lunalyr/Debug/Listens", isDirectory: true)
        func round(_ value: Double, _ places: Double = 1000) -> Double { (value * places).rounded() / places }
        let rows: [[Double]] = frames.map { frame in
            [round(frame.time), round(Double(frame.rawHz ?? 0), 100), round(Double(frame.rawSure ?? 0)),
             round(frame.margin, 10), round(Double(frame.rawVoice ?? 0), 100_000), round(frame.midi ?? 0, 100),
             frame.confident ? 1 : 0, Double(frame.rejected.flatMap { KaraokeMelody.Rejection.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)]
        }
        let body: [String: Any] = [
            "title": song.title, "artist": song.artist, "duration": song.duration, "shift": song.shift,
            "lines": song.lines.filter { !$0.isInstrumental }.map { [round($0.start), round($0.end)] },
            "columns": ["time", "hz", "sure", "marginDB", "voiceRMS", "midi", "confident",
                        "rejected (0 none, 1 unpitched, 2 clarity, 3 quiet, 4 margin, 5 unsteady)"],
            "frames": rows,
            "rmvpeColumns": ["time", "mixHz", "mixPeak", "voiceHz", "voicePeak"],
            "rmvpe": rmvpe.map { [round($0.time), round(Double($0.mixHz), 100), round(Double($0.mixPeak)),
                                  round(Double($0.voiceHz), 100), round(Double($0.voicePeak))] },
        ]
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let name = "\(song.artist) - \(song.title) \(stamp)".map { "/:\\".contains($0) ? "-" : $0 }
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent(String(name) + ".json"), options: .atomic)
    }
}
