import AVFoundation
import Combine
import Foundation

// MARK: - Karaoke scoring: what the app holds while a song plays
//
// `KaraokeScoringModel.shared` listens only while all of these hold: Scoring
// is on (KaraokeOptions.scoring, off by default), Karaoke is on
// (LunalyrExtras.karaoke), at least one microphone is picked
// (KaraokeOptions.microphones), the song has timed lines, and it is playing.
// It closes the microphones as soon as one stops holding (paused, lyrics
// gone, a switch turned off, the last pick removed) and when the singing is
// over: after the song's last line, or when the song reaches its end
// (Karaoke pauses each song just before it ends, so the track no longer
// changes by itself). It starts over for each song, and for each play of
// it. Each pick has its own session; the song gets one score, the mean of
// the mics that sang, which goes into the 30-day ranking. The caller feeds
// it the song's position (`update`), so it has no clock of its own to go
// wrong.
//
// Pitch: while the mics listen, the Mac's own audio is analysed too
// (`music`, the visualisers' shared capture), but only if that capture is
// already permitted; it never asks. It gives the song's harmony (Key fit)
// and, through voice isolation, its own vocal melody (`KaraokeMelody`).
// One harmony and one reference per song serve every mic; the recent
// reference goes out on the live board. Without either, Pitch is left out
// of the song. Each song's result is logged (`KaraokeLog`).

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

    /// The stage tells the time once a frame, a few ms early or late, and
    /// later after a hitch. Taken as they come, those would shake every mic
    /// frame's time, so a small difference is eased in and only a larger one
    /// (a seek, the player's clock put right) moves the clock at once.
    static let jump = 0.3
    static let easing = 0.15

    func set(song: Double, host: TimeInterval, playing: Bool) {
        lock.lock(); defer { lock.unlock() }
        let expected = self.song + (host - self.host), error = song - expected
        let eased = playing && self.playing && host >= self.host && abs(error) < Self.jump && abs(error) > 1e-9
        self.song = eased ? expected + error * (1 - exp(-(host - self.host) / Self.easing)) : song
        self.host = host; self.playing = playing
    }

    /// The song position at `host`, or nil while paused.
    func songTime(atHost time: TimeInterval) -> Double? {
        lock.lock(); defer { lock.unlock() }
        guard playing else { return nil }
        return song + (time - host)
    }
}

/// What the player says is playing, for the song's end and the ranking:
/// the position is the player's own (no lyric offset).
struct KaraokeNowPlaying: Equatable {
    var title: String
    var artist: String
    var duration: Double
    var position: Double
    var isStream = false
}

@MainActor
final class KaraokeScoringModel: ObservableObject {
    static let shared = KaraokeScoringModel()

    enum Status: Equatable {
        /// Scoring or Karaoke is off.
        case off
        /// On, but no microphone is picked: nothing listens.
        case noMicrophone
        /// On, but nothing to score right now (no timed lyrics, paused, or
        /// the song's singing is over).
        case waiting
        /// Waiting for the owner to answer macOS's microphone prompt.
        case asking
        /// At least one picked mic is open.
        case listening
        /// Microphone access is off in System Settings.
        case denied
        /// Every picked mic failed (each mic's own reason is on its live state).
        case failed(String)

        /// A line for the menu-bar panel's Scoring row.
        var caption: String? {
            switch self {
            case .off, .waiting: return nil
            case .noMicrophone: return "Pick at least one microphone to start scoring"
            case .asking: return "Waiting for microphone access…"
            case .listening: return "Listening"
            case .denied: return "Microphone access is off in System Settings › Privacy & Security › Microphone."
            case .failed(let message): return message
            }
        }
    }

    @Published private(set) var status: Status = .off
    /// Every picked mic's live state (trail, pop-ups, failure) and the one
    /// note window they share, published together about 33 times a second
    /// while singing. Observe it in a small view of its own: the panel
    /// watches `status` alone.
    @Published private(set) var live = KaraokeLiveBoard()
    /// The song's result once the singing is over: each mic's breakdown and
    /// the one score (nil when no mic sang).
    @Published private(set) var result: KaraokeSongResult?
    /// The ranking entry the result made, for "New #N!" (`ranking.rank(of:)`).
    @Published private(set) var rankedEntry: KaraokeRankingEntry?
    /// The song time the end card comes in at: when Karaoke pauses the song
    /// at its end, `endCardSettle` before that moment (song time stands
    /// still there, so the card is already in). The owner, 1 Dec 2026:
    /// "Yes, at the pause". A song Karaoke won't pause (a stream, a short
    /// track, an unknown player) gets it as its last line goes, as before.
    /// Nil until then: the score is made as the last line goes either way.
    @Published private(set) var cardStart: Double?
    /// When the singing is over: the last line gone. The mics close and the
    /// song is scored and ranked here.
    private var singingEnd: Double?

    /// The 30-day ranking each result is added to.
    let ranking: KaraokeRanking

    /// Restarts after a mic's input stopped by itself (a device unplugged),
    /// per mic and song; after `maximumRestarts` that mic gives up.
    static let maximumRestarts = 3
    /// The song is at its end from this long (s) before its duration, by
    /// the player's own position.
    static let endWithin = 1.0
    /// The lyric time must be within this (s) of the duration too: a lyric
    /// offset is smaller, and a position left over from the last song (the
    /// player not yet re-read) can't end a new one at its start.
    static let endLyricSlack = 10.0
    /// When the song stops at its end before its card: how far (song s)
    /// before that moment the card is placed, so it is in and counted up
    /// while song time stands still (`KaraokeScoreView.Timing`: in 0.5 s,
    /// counting from 0.35 s for 1.2 s).
    static let endCardSettle = 1.6
    /// The live board goes out at most this often (s): the sessions' own
    /// cadence (every 3rd 10 ms frame, about 33 a second) however many mics
    /// are picked. The newest state always goes out, at most this late.
    static let publishInterval = 0.03

    private let enabled: @MainActor () -> Bool
    private let picks: @MainActor () -> [KaraokeMicPick]
    private let makeInput: @MainActor (KaraokeMicPick) -> KaraokeAudioInput
    private let nowPlaying: @MainActor () -> KaraokeNowPlaying?
    private let hostNow: () -> TimeInterval
    /// Each mic's level, for Karaoke Controls' meters.
    private let levels: KaraokeMicLevels?
    /// The Mac's audio for Pitch (nil: Pitch is always left out), and the
    /// voice separator for the reference melody (nil: Key fit only).
    private let music: KaraokeMusicSource?
    private let makeSeparator: KaraokeHarmonyFeed.SeparatorMaker?
    /// Whether the music could be listened to at some point this song.
    private var musicPermitted: Bool?
    /// This song's harmony, and whether the music is being listened to.
    private var harmony: KaraokeHarmonyFeed?
    private var musicOn = false
    /// Hear mics is playing a singer through the Mac: the Mac's audio then
    /// carries the singer too, so the song's chords and tune are not taken
    /// from it (they would be the singer's own).
    private let micsAudible: @MainActor () -> Bool
    private var musicHeldForHearMics = false
    /// The tunes kept on this Mac (nil: none used or saved).
    private let guides: KaraokeTuneStore?
    /// This song's tune known ahead, in song time (a learned one once the
    /// lyrics' offset is known), and the song it was looked up for.
    private var guide: KaraokeTune?
    /// The guide's notes as the strip draws them, in song time: a learned
    /// tune in phrases (`KaraokeTune.phrased`), worked out once for the song
    /// as soon as the lyrics' offset has been seen (before then the words
    /// can be a whole offset away from the notes), then moved with it, never
    /// worked out again, so nothing drawn moves.
    private var shown: [KaraokeTuneNote] = []
    private var shownPhrased = false
    private var guideSong: String?
    /// Song time minus the player's position (the lyric offsets), as last
    /// seen while playing, and the one the guide was placed with.
    private var lyricShifts: [Double] = []
    private var guideShift = 0.0
    /// The octave the guide is drawn in, and how far each mic's singing has
    /// been taken into it (song s).
    private var register = KaraokeGuideRegister()
    private var registerHeard: [String: Double] = [:]
    /// What the strip knows of this song ahead, for Karaoke Controls.
    @Published private(set) var guideStatus: GuideStatus = .none
    private let clock = KaraokeSongClock()
    private var cancellables: Set<AnyCancellable> = []

    private var lines: [LyricsFetcher.Line] = []
    /// The lines' timing (what the score depends on): a romanisation or
    /// translation arriving mid-song doesn't start the song over.
    private var timing: [Double] = []
    private var firstStart: Double?
    private var songID: String?
    private var generation = 0
    private var finished = false
    /// The furthest song time since the singing was over, and whether this
    /// play's tune has been kept.
    private var furthest = 0.0
    private var tuneKept = false
    /// The ranking entry the score made again after a skip back replaces.
    private var replacedEntry: KaraokeRankingEntry?
    /// How far back (s) a skip goes to count as one, once the singing is over.
    static let skipBack = 1.0
    private var lastTime: Double?
    private var lastPlaying = false

    /// One picked mic, this song.
    private final class Mic {
        var session: KaraokeScoringSession?
        var running = false
        /// Times its input was opened this song (for the log).
        var opens = 0
        var restarts = 0
        var failure: String?
        var live = KaraokeLiveState()
    }
    /// By `KaraokeMicPick.id`.
    private var mics: [String: Mic] = [:]
    private var follow = KaraokeViewFollow()
    private var followTime: Double?
    private var lag = KaraokeVoiceLag()
    private var publishPending = false
    /// When the board last went out (host s, the real clock).
    private var lastPublish = -Double.infinity
    /// The picks' ids, names and failures as last published.
    private var published: [String] = []

    /// - Parameters:
    ///   - enabled: whether Scoring and Karaoke are both on.
    ///   - picks: the picked microphones, in Mic order (`KaraokeOptions.microphones`).
    ///   - makeInput: a pick's audio input, made when first needed for a song.
    ///   - nowPlaying: the player's track and position (the song's end, the ranking).
    ///   - ranking: where each song's score goes (in memory if not given).
    ///   - music: the Mac's own audio, for Pitch (none: it is left out).
    ///   - makeSeparator: the voice separator for the reference melody, made
    ///     on the analysis queue for the capture's rate (none: Key fit only).
    ///   - guides: the tunes kept on this Mac, used and added to (none: neither).
    ///   - changes: fires when `enabled` or `picks` may have changed.
    init(enabled: @escaping @MainActor () -> Bool,
         picks: @escaping @MainActor () -> [KaraokeMicPick],
         makeInput: @escaping @MainActor (KaraokeMicPick) -> KaraokeAudioInput,
         nowPlaying: @escaping @MainActor () -> KaraokeNowPlaying? = { nil },
         ranking: KaraokeRanking? = nil,
         hostNow: @escaping () -> TimeInterval = KaraokeSongClock.hostNow,
         levels: KaraokeMicLevels? = nil,
         music: KaraokeMusicSource? = nil,
         makeSeparator: KaraokeHarmonyFeed.SeparatorMaker? = nil,
         micsAudible: @escaping @MainActor () -> Bool = { false },
         guides: KaraokeTuneStore? = nil,
         changes: AnyPublisher<Void, Never>? = nil) {
        self.micsAudible = micsAudible
        self.guides = guides
        self.music = music
        self.makeSeparator = makeSeparator
        self.enabled = enabled
        self.picks = picks
        self.makeInput = makeInput
        self.nowPlaying = nowPlaying
        self.ranking = ranking ?? KaraokeRanking(defaults: nil)
        self.hostNow = hostNow
        self.levels = levels
        changes?.receive(on: DispatchQueue.main).sink { [weak self] in self?.refresh() }.store(in: &cancellables)
    }

    /// The app's: Scoring, Karaoke and the picks from their settings, the
    /// real mics, the player's position, the saved ranking.
    convenience init() {
        let options = KaraokeOptions.shared, extras = LunalyrExtras.shared, monitor = NowPlayingMonitor.shared
        self.init(enabled: { options.scoring && extras.karaoke },
                  picks: { options.microphones },
                  makeInput: { _ in KaraokeMicrophone() },
                  nowPlaying: {
                      guard let track = monitor.current else { return nil }
                      return KaraokeNowPlaying(title: track.title, artist: track.artist, duration: track.duration,
                                               position: monitor.playbackPosition(), isStream: track.isStream)
                  },
                  ranking: .shared,
                  levels: .shared,
                  music: KaraokeSystemAudio(),
                  makeSeparator: { KaraokeSoundIsolation(sampleRate: $0) },
                  micsAudible: { if case .hearing = KaraokeMonitor.shared.status { return true } else { return false } },
                  guides: .shared,
                  changes: Publishers.Merge4(options.$scoring.map { _ in () }, extras.$karaoke.map { _ in () },
                                             options.$microphones.map { _ in () },
                                             KaraokeMonitor.shared.$status.removeDuplicates().map { _ in () })
                    .eraseToAnyPublisher())
        // Karaoke pauses each song just before it ends: that is its end.
        KaraokeSongEnd.shared.pausedAtEnd.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.songReachedEnd() }.store(in: &cancellables)
        // Scores past 30 days drop off when Karaoke turns on.
        // Tonight's rows (Karaoke Controls) are the ones since then.
        extras.$karaoke.removeDuplicates().filter { $0 }.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.ranking.prune()
                self?.ranking.startTonight()
            }.store(in: &cancellables)
    }

    /// Feed it the playing song: an ID that changes with the song, its lines
    /// (as the karaoke stage draws them), the position in song seconds (nil
    /// when unknown) and whether it is playing. Cheap when nothing changed:
    /// call it on every frame or clock tick, and when playing changes.
    func update(song id: String?, lines: [LyricsFetcher.Line], time: Double?, playing: Bool) {
        let timing = lines == self.lines ? self.timing : Self.timing(of: lines)
        if id != songID || timing != self.timing {
            if id == songID, id != nil, !mics.isEmpty {
                KaraokeLog.event("scoring started over: the song's lyric timing changed (a source swap or caption offset)")
            }
            begin(song: id, lines: lines, timing: timing)
        } else if let time, let first = firstStart, time < first - 1, let last = lastTime, last >= first {
            // Back to the start (played again, or sought back): score afresh.
            KaraokeLog.event("scoring started over: the song went back to its start")
            begin(song: id, lines: lines, timing: timing)
        } else {
            self.lines = lines
            if let time { followSkip(to: time, playing: playing) }
        }
        lastTime = time
        lastPlaying = playing
        findGuide(time: time, playing: playing)
        if let time { clock.set(song: time, host: hostNow(), playing: playing) }
        else { clock.set(song: 0, host: hostNow(), playing: false) }
        if let time {
            if !finished, let end = singingEnd, time >= end { finish() }
            // At the end with no card yet: the pause (or its signal lost,
            // the player's own end) brings it in.
            if cardStart == nil, let playing = nowPlaying(), Self.atEnd(playing),
               time >= playing.duration - Self.endLyricSlack {
                finishAtEnd(time)
            } else if cardStart == nil, finished, let playing = nowPlaying(), Self.cardDue(playing),
                      time >= playing.duration - Self.endLyricSlack {
                // Where the pause would place it: in by the song's last
                // moments even when the pause lands on the next song (the
                // card then stays up over it, `KaraokeScoreStage.carried`).
                cardStart = time
            }
        }
        refresh()
    }

    /// A skip back within the song. Once the singing was over it is sung
    /// again from there: the mics open again, the card goes, and the score
    /// made at the end takes the first one's place. A mic that isn't
    /// listening keeps nothing from after the new time, or the board would
    /// stay there.
    private func followSkip(to time: Double, playing: Bool) {
        if finished {
            furthest = max(furthest, time)
            if playing, let end = singingEnd, time < min(end, furthest) - Self.skipBack {
                KaraokeLog.event("scoring taken up again: the song was skipped back to \(Int(time)) s after its last line")
                finished = false
                result = nil
                cardStart = nil
                replacedEntry = rankedEntry ?? replacedEntry
                rankedEntry = nil
            }
        }
        if let last = lastTime, time < last - KaraokeSongClock.jump {
            KaraokeLog.event("skipped back from \(Int(last)) s to \(Int(time)) s; \(mics.values.filter(\.running).count) mic(s) listening, status \(status)")
            for mic in mics.values where !mic.running { mic.live = KaraokeLiveState() }
        }
    }

    /// The song stopped at its end (Karaoke's pause before the next song):
    /// the singing is over, if it wasn't already. Once per play of the song.
    func songReachedEnd() {
        guard songID != nil, let time = lastTime else { return }
        finishAtEnd(time)
        refresh()
    }

    /// Whether the card is due by the player's position: as far from the
    /// end as Karaoke's pause would place it (`KaraokeSongEndRule.lead` and
    /// `endCardSettle`), on a song Karaoke pauses.
    static func cardDue(_ playing: KaraokeNowPlaying) -> Bool {
        !playing.isStream && playing.duration >= KaraokeSongEndRule.shortest && playing.position.isFinite
            && playing.position >= playing.duration - KaraokeSongEndRule.lead - endCardSettle
    }

    /// Whether the player is at the song's end: a song of known length (not
    /// a stream, at least `KaraokeSongEndRule.shortest`) within `endWithin`
    /// of its duration.
    static func atEnd(_ playing: KaraokeNowPlaying) -> Bool {
        !playing.isStream && playing.duration >= KaraokeSongEndRule.shortest && playing.position.isFinite
            && playing.position >= playing.duration - endWithin
    }

    /// Opens or closes the microphones for the current state.
    func refresh() {
        let on = enabled()
        let picks = KaraokeMicPick.unique(self.picks())
        let picked = Set(picks.map(\.id))
        // A pick removed: its mic closes and its score is dropped.
        for (id, mic) in mics where !picked.contains(id) {
            mic.session?.stop()
            mics[id] = nil
        }
        // An input that stopped by itself (device gone, format change).
        for mic in mics.values where mic.running {
            guard let input = mic.session?.input, !input.isRunning else { continue }
            mic.running = false
            mic.restarts += 1
            if mic.restarts > Self.maximumRestarts {
                mic.failure = "The microphone stopped. Check it is connected, then play the song again."
            }
        }
        let timed = !KaraokeSchedule.sung(lines).isEmpty
        let wanted = on && !picks.isEmpty && timed && lastPlaying && lastTime != nil && !finished && status != .denied
        if wanted {
            let closed = picks.filter { pick in mics[pick.id].map { !$0.running && $0.failure == nil } ?? true }
            if !closed.isEmpty, status != .asking { listen(closed) }
        } else {
            for mic in mics.values where mic.running {
                mic.session?.pause()
                mic.running = false
            }
        }
        let hearing = micsAudible()
        if wanted, hearing { musicHeldForHearMics = true }
        listenToMusic(wanted && !hearing)
        settleStatus(on: on, picks: picks)
        publishIfChanged(picks)
    }

    /// Key fit's music: listened to while the mics are wanted, if the
    /// capture is already permitted (checked once each time it is wanted
    /// again; never asks).
    private func listenToMusic(_ wanted: Bool) {
        guard let music, let harmony else { return }
        if wanted {
            harmony.setLatency(music.outputLatency)
            guard !musicOn else { return }
            musicOn = true
            guard music.permitted else { if musicPermitted == nil { musicPermitted = false }; return }
            musicPermitted = true
            harmony.markConnected()
            music.start { [harmony] left, right, count, rate, host in
                harmony.push(left: left, right: right, count: count, rate: rate, host: host)
            }
        } else if musicOn {
            musicOn = false
            music.stop()
        }
    }

    /// Closes the microphones and forgets the song (Karaoke turned off, quit).
    func stop() {
        listenToMusic(false)
        for mic in mics.values { mic.session?.stop() }
        mics = [:]
        generation += 1
        status = enabled() ? (picks().isEmpty ? .noMicrophone : .waiting) : .off
    }

    /// Waits for the frames already handed to every session (tests).
    func drain() {
        for mic in mics.values { mic.session?.drain() }
        harmony?.drain()
    }

    // MARK: Inside

    /// Start times and ends of the sung lines and their words.
    static func timing(of lines: [LyricsFetcher.Line]) -> [Double] {
        let song = KaraokeScoringSong(lines: lines)
        return song.lines.flatMap { [$0.start, $0.end] } + song.words.flatMap { [$0.start, $0.end] }
    }

    private func begin(song id: String?, lines: [LyricsFetcher.Line], timing: [Double]) {
        for mic in mics.values { mic.session?.stop() }
        mics = [:]
        listenToMusic(false)
        harmony = music.map { _ in
            KaraokeHarmonyFeed(songTime: { [clock] in clock.songTime(atHost: $0) }, makeSeparator: makeSeparator)
        }
        musicPermitted = nil
        musicHeldForHearMics = false
        guide = nil
        shown = []
        shownPhrased = false
        guideSong = nil
        register = KaraokeGuideRegister()
        registerHeard = [:]
        lyricShifts = []
        guideStatus = .none
        generation += 1
        songID = id
        self.lines = lines
        self.timing = timing
        firstStart = KaraokeSchedule.sung(lines).first.map { lines[$0].start }
        finished = false
        furthest = 0
        tuneKept = false
        replacedEntry = nil
        lag.reset()
        follow.reset()
        followTime = nil
        published = []
        live = KaraokeLiveBoard()
        result = nil
        rankedEntry = nil
        if status == .listening || status == .asking || status.isFailure { status = .waiting }
        singingEnd = KaraokeSchedule(lines: lines).entries.last.map { $0.leave + KaraokeSchedule.fadeOut }
        cardStart = nil
    }

    /// Whether Karaoke will pause this song at its end (`KaraokeSongEndRule`):
    /// a track of known length, not a stream, long enough.
    private func pausesAtEnd() -> Bool {
        guard let playing = nowPlaying() else { return false }
        return !playing.isStream && playing.duration >= KaraokeSongEndRule.shortest
    }

    /// Asks macOS once (one permission covers every device), then opens the
    /// `picks` not open yet.
    private func listen(_ picks: [KaraokeMicPick]) {
        status = .asking
        let generation = self.generation
        for pick in picks where mics[pick.id]?.session == nil { makeSession(for: pick, generation: generation) }
        guard let asker = picks.first.flatMap({ mics[$0.id]?.session?.input }) else { return }
        asker.authorize { [weak self] granted in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                guard granted else { self.status = .denied; return }
                self.status = .waiting
                self.open()
            }
        }
    }

    private func makeSession(for pick: KaraokeMicPick, generation: Int) {
        let mic = mics[pick.id] ?? Mic()
        mics[pick.id] = mic
        let id = pick.id
        mic.session = KaraokeScoringSession(lines: lines, input: makeInput(pick),
                                            songTime: { [clock] in clock.songTime(atHost: $0) },
                                            onLive: { [weak self] state in
                                                MainActor.assumeIsolated {
                                                    guard let self, self.generation == generation else { return }
                                                    self.received(state, for: id)
                                                }
                                            })
    }

    private func open() {
        // The state may have moved on while the prompt was up.
        let picks = KaraokeMicPick.unique(self.picks())
        let timed = !KaraokeSchedule.sung(lines).isEmpty
        if enabled(), !picks.isEmpty, timed, lastPlaying, !finished {
            for pick in picks {
                if mics[pick.id]?.session == nil { makeSession(for: pick, generation: generation) }
                guard let mic = mics[pick.id], !mic.running, mic.failure == nil, let session = mic.session else { continue }
                do {
                    try session.start(pick: pick)
                    mic.running = true
                    mic.opens += 1
                } catch {
                    mic.failure = "\(pick.displayName(index: picks.firstIndex(of: pick) ?? 0)): \(error.localizedDescription)"
                    KaraokeLog.event("scoring capture failed to open: \(error.localizedDescription)")
                }
            }
        }
        settleStatus(on: enabled(), picks: picks)
        publishIfChanged(picks)
    }

    private func settleStatus(on: Bool, picks: [KaraokeMicPick]) {
        if !on {
            for mic in mics.values where mic.running { mic.session?.pause(); mic.running = false }
            status = .off
        } else if picks.isEmpty {
            status = .noMicrophone
        } else if status == .asking || status == .denied {
            return
        } else if mics.values.contains(where: \.running) {
            status = .listening
        } else if let failure = picks.compactMap({ mics[$0.id]?.failure }).first,
                  picks.allSatisfy({ mics[$0.id]?.failure != nil }) {
            status = .failed(failure)
        } else {
            status = .waiting
        }
    }

    /// The singing is over: every mic's score, the one score, the ranking.
    private func finish() {
        guard !finished else { return }
        finished = true
        furthest = lastTime ?? 0
        // No pause to wait for: the card comes in now, as the singing ends.
        if cardStart == nil, !pausesAtEnd() { cardStart = singingEnd ?? lastTime }
        listenToMusic(false)
        // One harmony and one reference for every mic (neither: Pitch is left out).
        let track = harmony?.track()
        let heard = harmony?.reference()
        let reference = guide.map { $0.reference(heard: heard) } ?? heard
        learn(heard)
        let picks = KaraokeMicPick.unique(self.picks())
        var scored: [KaraokeSongResult.Mic] = []
        for (index, pick) in picks.enumerated() {
            guard let mic = mics[pick.id], let session = mic.session else { continue }
            let score = session.stop(harmony: track, reference: reference)
            mic.running = false
            scored.append(.init(id: pick.id, index: index, name: pick.displayName(index: index), score: score))
        }
        result = KaraokeSongResult(mics: scored)
        let playing = nowPlaying()
        if let result {
            if let old = replacedEntry { ranking.remove(old.id); replacedEntry = nil }
            rankedEntry = ranking.add(score: result.total, title: playing?.title ?? "", artist: playing?.artist ?? "",
                                      singers: result.singerNames)
        }
        // The log: what each mic's input delivered, then the first mic that
        // sang (or listened), per line and in sum.
        for (index, pick) in picks.enumerated() {
            guard let mic = mics[pick.id], let session = mic.session else {
                KaraokeLog.event("mic \(index + 1): never opened this song (status \(status))")
                continue
            }
            KaraokeLog.event(KaraokeLog.captureText(mic: index + 1, stats: session.captureStats, opens: mic.opens,
                                                    restarts: mic.restarts, failure: mic.failure,
                                                    hearMics: micsAudible()))
        }
        if let first = result?.singers.first ?? scored.first, let session = mics[first.id]?.session {
            KaraokeLog.song(title: playing?.title ?? "", total: result?.total ?? first.score.total, score: first.score,
                            lines: KaraokeLog.lines(song: session.song, reference: reference, score: first.score),
                            referenceNote: referenceNote())
        }
    }

    /// Why the reference melody was, or wasn't, there, for the log.
    func referenceNote() -> String {
        guard let guide else { return heardNote() }
        return (guide.source == .chart ? "an UltraStar chart was used" : "the tune learned before was used") + "; " + heardNote()
    }

    /// What was heard of the song's own vocal this time, for the log.
    private func heardNote() -> String {
        guard music != nil else { return "no system-audio source" }
        if musicHeldForHearMics && musicPermitted != true { return "not listened to: Hear mics was playing the singers through the Mac" }
        switch musicPermitted {
        case nil: return "system audio not asked for (nothing played while scoring)"
        case false?: return "system audio not yet known to be allowed (System audio has to have worked once); nothing was asked"
        case true?: break
        }
        guard let status = harmony?.status else { return "no feed" }
        if status.harmonyFrames == 0 { return "the capture delivered nothing" }
        if status.audibleFrames * 4 < status.harmonyFrames { return "the capture heard almost nothing (playing elsewhere?)" }
        guard makeSeparator != nil else { return "no voice separator" }
        if status.separatorMade == false { return "voice isolation unavailable" }
        let share = status.referenceFrames > 0 ? Int((Double(status.confidentFrames) / Double(status.referenceFrames) * 100).rounded()) : 0
        return "voice isolation ran; \(share) % of its frames confident"
    }

    /// The song reached its end (Karaoke's pause): the card is placed so it
    /// is already in at `time` (song time stops there), once per play of
    /// the song; the singing is scored now if it wasn't already.
    private func finishAtEnd(_ time: Double) {
        if cardStart.map({ $0 > time - Self.endCardSettle }) ?? true { cardStart = time - Self.endCardSettle }
        finish()
    }

    // MARK: The tune known ahead

    /// What is known of the song's tune before it is sung.
    enum GuideStatus: Equatable {
        case none
        /// An UltraStar chart that fits this version.
        case chart
        /// A chart by this name whose timing fits nowhere; a learned tune
        /// may still be used.
        case chartDoesNotFit(learned: Bool)
        case learned
    }

    /// The notes around now that the board carries (s): what the strip shows
    /// behind and ahead of it.
    static let guideBehind = 4.5
    static let guideAhead = 4.5
    /// The lyric offset is the median of this many sightings; the guide is
    /// moved only when it changes by more than `shiftSlack` s.
    private static let shiftSamples = 25
    private static let shiftSlack = 0.06

    /// Looks the song's tune up once its name is known, and keeps a learned
    /// one on the lyrics' clock.
    private func findGuide(time: Double?, playing: Bool) {
        guard let guides, let now = nowPlaying(), !now.title.isEmpty, !now.isStream else { return }
        if playing, let time, now.position.isFinite, abs(time - now.position) < Self.endLyricSlack {
            lyricShifts.append(time - now.position)
            if lyricShifts.count > Self.shiftSamples { lyricShifts.removeFirst(lyricShifts.count - Self.shiftSamples) }
        }
        let song = Self.guideKey(now)
        if song != guideSong {
            guideSong = song
            register = KaraokeGuideRegister()
            registerHeard = [:]
            let timed = KaraokeScoringSong(lines: lines)
            var fits = guides.charts(title: now.title, artist: now.artist).map { ($0, KaraokeChartFit.best($0, on: timed)) }
            let tried = !fits.isEmpty
            fits.removeAll { !($0.1?.accepted ?? false) }
            let learned = guides.learned(title: now.title, artist: now.artist, duration: now.duration)
            if let (chart, fit) = fits.max(by: { $0.1!.score < $1.1!.score }), let fit {
                guide = chart.shifted(by: fit.offset)
                shown = guide?.notes ?? []
                guideStatus = .chart
            } else {
                guideShift = lyricShift
                // Tidied each time it is used (`KaraokeTune.calmed`); kept as heard.
                guide = learned?.calmed().shifted(by: guideShift)
                shown = guide?.notes ?? []
                shownPhrased = false
                guideStatus = tried ? .chartDoesNotFit(learned: learned != nil) : learned != nil ? .learned : .none
            }
        } else if let placed = guide, placed.source == .learned, abs(lyricShift - guideShift) > Self.shiftSlack {
            let by = lyricShift - guideShift
            guide = placed.shifted(by: by)
            shown = shown.map { KaraokeTuneNote(start: $0.start + by, end: $0.end + by, midi: $0.midi) }
            register = register.shifted(by: by)
            guideShift = lyricShift
        }
        if let placed = guide, placed.source == .learned, !shownPhrased, !lyricShifts.isEmpty {
            shown = KaraokeTune.phrased(placed.notes, words: KaraokeTune.timedWords(KaraokeScoringSong(lines: lines)))
            shownPhrased = true
        }
    }

    /// The song a guide is for: the track can move on before its score is made.
    private static func guideKey(_ now: KaraokeNowPlaying) -> String {
        "\(now.artist)\n\(now.title)\n\(Int(now.duration.rounded()))"
    }

    /// Looks again: a chart was added or the tunes were cleared.
    func guidesChanged() {
        guideSong = nil
        guide = nil
        shown = []
        shownPhrased = false
        guideStatus = .none
        findGuide(time: lastTime, playing: lastPlaying)
    }

    private var lyricShift: Double { KaraokeScorer.median(lyricShifts) ?? 0 }

    /// Saves what was heard of the song's own vocal (notes, no sound), unless
    /// Hear mics was putting the singers into the same audio.
    private func learn(_ heard: KaraokeMelody.Reference?) {
        guard let guides, let heard, !tuneKept, !musicHeldForHearMics, let now = nowPlaying(), !now.title.isEmpty, !now.isStream,
              now.duration > 0, Self.guideKey(now) == guideSong else { return }
        let found = KaraokeTune.judged(title: now.title, artist: now.artist, duration: now.duration, frames: heard.frames,
                                       song: KaraokeScoringSong(lines: lines), shift: lyricShift, framesShift: lyricShift)
        let (saved, aside) = guides.keep(found)
        tuneKept = saved || aside != nil
        KaraokeLog.tune((found.tune, found.heard, found.sung), saved: saved, while: "scoring", aside: aside, partial: found.partial)
    }

    /// The notes around `time` as the strip draws them, each in the octave
    /// the register gives its start (`KaraokeGuideRegister`): a note once
    /// shown never moves.
    private func guideNotes(around time: Double) -> [KaraokeTuneNote]? {
        // A learned tune waits for the lyrics' offset (`shown`): drawn
        // before it, every note would move when it came.
        guard let guide, guide.source == .chart || shownPhrased else { return nil }
        let from = time - Self.guideBehind, to = time + Self.guideAhead
        return shown.filter { $0.end >= from && $0.start <= to }.map { note -> KaraokeTuneNote in
            let octave = Double(12 * register.octave(at: note.start))
            return KaraokeTuneNote(start: note.start, end: note.end, midi: note.midi + octave)
        }
    }

    /// What the mics sang since last time, set against the guide as written;
    /// the register moves, if the singing says so, from the first phrase not
    /// on the strip yet.
    private func hearRegister(_ mics: [KaraokeMicLive], at time: Double) {
        guard guide != nil, !shown.isEmpty else { return }
        var sung: [(time: Double, midi: Double)] = []
        for mic in mics {
            var since = registerHeard[mic.id] ?? -.infinity
            // A skip back: from what this trail holds.
            if mic.state.time < since - 0.5 { since = -.infinity }
            for point in mic.state.trail where point.time > since {
                if let midi = point.midi { sung.append((point.time, midi)) }
            }
            if let last = mic.state.trail.last?.time { registerHeard[mic.id] = last }
        }
        register.hear(sung, until: time, notes: shown)
        register.settle(from: KaraokeGuideRegister.nextPhrase(in: shown, from: time + Self.guideAhead + 0.01))
    }

    /// The lowest to highest of the notes on the strip ahead of now and just
    /// behind it, for the note window.
    static func guideRange(_ notes: [KaraokeTuneNote]?, at time: Double) -> ClosedRange<Double>? {
        let near = (notes ?? []).filter { $0.end >= time - 1 && $0.start <= time + 3 }.map(\.midi)
        guard let low = near.min(), let high = near.max() else { return nil }
        return low...high
    }

    // MARK: Live

    private func received(_ state: KaraokeLiveState, for id: String) {
        guard let mic = mics[id] else { return }
        // How old the newest note had become when this one came.
        if let now = clock.songTime(atHost: hostNow()), mic.live.time > 0, state.time > mic.live.time {
            lag.add(now - mic.live.time)
        }
        mic.live = state
        levels?.report(state.level, for: id)
        guard !publishPending else { return }
        // Every mic's update goes out together, at most once per
        // `publishInterval` (mics deliver out of phase).
        publishPending = true
        let wait = max(0, lastPublish + Self.publishInterval - KaraokeSongClock.hostNow())
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.publishPending = false
                self.lastPublish = KaraokeSongClock.hostNow()
                self.publish(KaraokeMicPick.unique(self.picks()), step: true)
            }
        }
    }

    /// Republishes when a pick, a name or a failure changed (not every tick).
    private func publishIfChanged(_ picks: [KaraokeMicPick]) {
        let signature = picks.enumerated().map { "\($1.id)|\($1.displayName(index: $0))|\(mics[$1.id]?.failure ?? "")" }
        if signature != published { publish(picks, step: false) }
    }

    private func publish(_ picks: [KaraokeMicPick], step: Bool) {
        published = picks.enumerated().map { "\($1.id)|\($1.displayName(index: $0))|\(mics[$1.id]?.failure ?? "")" }
        var board = KaraokeLiveBoard()
        board.mics = picks.enumerated().map { index, pick in
            KaraokeMicLive(id: pick.id, index: index, name: pick.displayName(index: index),
                           state: mics[pick.id]?.live ?? KaraokeLiveState(), failure: mics[pick.id]?.failure)
        }
        if step { hearRegister(board.mics, at: board.time) }
        board.guide = guideNotes(around: board.time)
        if step {
            let now = board.time
            let dt = followTime.map { max(0, min(1, now - $0)) } ?? 0
            let voices = board.mics.compactMap { KaraokeViewFollow.voice(id: $0.id, index: $0.index, state: $0.state, now: now) }
            follow.step(voices, dt: dt, guide: Self.guideRange(board.guide, at: now))
            follow.mark(now)
            followTime = now
        }
        board.view = follow
        board.lag = lag.value
        board.reference = harmony?.recentReference(in: (board.time - KaraokeScoring.trailSeconds)...board.time) ?? []
        if board != live { live = board }
    }
}

private extension KaraokeScoringModel.Status {
    var isFailure: Bool { if case .failed = self { return true } else { return false } }
}
