import Combine
import Foundation

// MARK: - Karaoke stops after each song
//
// Karaoke rooms play one song and stop: the next singer chooses theirs. So
// while Karaoke is on, Lunalyr pauses the music just before a song ends,
// before the player can start the next one. Play goes on from there as
// usual: pressing play lets the song finish and the next one start.
// AirPlay (Karaoke's player) pauses through the system Now Playing, so an
// iPhone playing with Sing pauses itself; a player picked by hand pauses
// through its own Pause (`NowPlayingMonitor.pause`).

enum KaraokeSongEndRule {
    /// Paused this long (seconds) before the end: room for the command to
    /// reach the player (over AirPlay, the iPhone) before it moves on. A
    /// song's last moment is nearly always its fade or silence.
    static let lead = 0.75
    /// Shorter tracks (jingles, intros, bad lengths) are left alone.
    static let shortest = 30.0
    /// Moved back this far from the end (seeked, or played again), a song
    /// already stopped once stops again.
    static let rearm = 5.0
    /// A song that moved on within this much of its end, without being
    /// stopped, ended by itself: the next one is paused as it starts.
    static let endedWithin = 1.5

    /// Whether to pause now: `position` (seconds) of a playing song of
    /// `duration`, not stopped already.
    static func pausesNow(position: Double, duration: Double, playing: Bool, isStream: Bool, stopped: Bool) -> Bool {
        guard playing, !stopped, !isStream, duration >= shortest, position.isFinite else { return false }
        return position >= duration - lead
    }

    /// Whether a song stopped already is to stop again (played from earlier).
    static func rearms(position: Double, duration: Double) -> Bool {
        position < duration - rearm
    }

    /// The song changed: whether the old one ended by itself (last seen
    /// within `endedWithin` of its end and not stopped by Karaoke), so the
    /// one that just started is paused. A song that Karaoke stopped and
    /// someone played on is left to move on.
    static func endedUnstopped(lastPosition: Double?, duration: Double, stopped: Bool) -> Bool {
        guard !stopped, let lastPosition, duration >= shortest else { return false }
        return lastPosition >= duration - endedWithin
    }
}

/// Applies `KaraokeSongEndRule` while Karaoke is on, five times a second
/// (the position is read from the monitor's clock, so nothing is asked of
/// the player until it is time to pause).
@MainActor
final class KaraokeSongEnd {
    static let shared = KaraokeSongEnd()

    static let interval = 0.2

    /// Fires each time a song is paused at its end (once per play of it):
    /// Karaoke scoring takes it as the song's end (`KaraokeScoringModel`).
    let pausedAtEnd = PassthroughSubject<Void, Never>()

    private let extras: LunalyrExtras
    private let monitor: NowPlayingMonitor
    private var timer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var song: NowPlayingMonitor.Track?
    private var lastPosition: Double?
    private var stopped = false

    init(extras: LunalyrExtras = .shared, monitor: NowPlayingMonitor = .shared) {
        self.extras = extras
        self.monitor = monitor
    }

    /// Started by the app delegate, never in the test host.
    func start() {
        guard cancellables.isEmpty else { return }
        extras.$karaoke.removeDuplicates()
            .sink { [weak self] on in
                Task { @MainActor [weak self] in self?.karaokeChanged(on) }
            }
            .store(in: &cancellables)
    }

    private func karaokeChanged(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        song = nil
        lastPosition = nil
        stopped = false
        guard on else { return }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        // Between songs nothing may show for a moment: the last song is
        // kept, so the next one is still seen as following it.
        guard let track = monitor.current else { return }
        let position = monitor.playbackPosition()
        if song.map({ !$0.isSameTrack(as: track) }) ?? true {
            let ended = song.map { KaraokeSongEndRule.endedUnstopped(lastPosition: lastPosition, duration: $0.duration,
                                                                    stopped: stopped) } ?? false
            song = track
            stopped = false
            lastPosition = position
            if ended, monitor.isPlaying {
                monitor.pause()
                stopped = true
            }
            return
        }
        if stopped, KaraokeSongEndRule.rearms(position: position, duration: track.duration) { stopped = false }
        if KaraokeSongEndRule.pausesNow(position: position, duration: track.duration, playing: monitor.isPlaying,
                                        isStream: track.isStream, stopped: stopped) {
            monitor.pause()
            stopped = true
            pausedAtEnd.send()
        }
        if monitor.isPlaying { lastPosition = position }
    }
}
