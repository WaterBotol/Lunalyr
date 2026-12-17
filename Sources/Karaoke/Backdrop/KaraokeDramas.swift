import Combine
import CoreGraphics
import Foundation

// MARK: - Karaoke's drama backdrop
//
// A song with no music video gets what coin-karaoke rooms show: a muted,
// random part of a long official K-drama compilation (or the music-stage
// one), in YouTube's embedded player. Six fixed videos the owner approved
// (work/karaoke-mode-renders/round2/kdrama-compilations.md); nothing is
// searched for. Every 20–30 seconds it cuts to another random part, of the
// same video or another. It runs on its own clock, never the song's, and
// is never the song's music video: `MusicVideoController` knows nothing of it.

/// One compilation: its YouTube ID and its length in seconds (from the
/// research; the player's own length replaces it once known).
struct KaraokeDrama: Equatable, Sendable {
    let id: String
    let length: TimeInterval
}

enum KaraokeDramas {
    /// The six picks, about 30 hours in all, from four broadcasters.
    static let reel: [KaraokeDrama] = [
        KaraokeDrama(id: "hMMaBM8An9I", length: 9 * 3600 + 3 * 60 + 29), // Suspicious Partner, SBS Catch
        KaraokeDrama(id: "hoRevaSstRk", length: 5 * 3600 + 24 * 60 + 25), // Fight for My Way, KBS Drama
        KaraokeDrama(id: "V76hpyni9Ms", length: 4 * 3600 + 49 * 60 + 43), // Descendants of the Sun, KBS Drama
        KaraokeDrama(id: "f0pFofzPNt8", length: 3 * 3600 + 50 * 60 + 2), // Hotel del Luna, Diggle (CJ ENM)
        KaraokeDrama(id: "p4M7kTa2vnw", length: 2 * 3600 + 24 * 60 + 37), // Lovely Runner, tvN D ENT
        KaraokeDrama(id: "FZSLWGqF4P0", length: 1 * 3600 + 57 * 60 + 31), // Show! Music Core 2026 H1 stages, MBCkpop
    ]

    /// YouTube's oEmbed address for a video: the one check made per video
    /// (`YouTubeVideoShape` asks the same address for a video's shape).
    static func oEmbedURL(for videoID: String) -> URL? {
        guard YouTubeVideoID.isValid(videoID) else { return nil }
        return URL(string: "https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3D\(videoID)")
    }
}

// MARK: Picking

/// Which compilation, where in it, and when to cut away. Pure: the random
/// numbers come from the caller.
enum KaraokeDramaPick {
    /// Never this close to a video's start or end (title cards, credits,
    /// end screens).
    static let edge: TimeInterval = 180
    /// How long a part plays before the cut to the next one.
    static let jumpEvery: ClosedRange<TimeInterval> = 20...30
    /// A cut within the same video lands at least this far from where it was.
    static let jumpDistance: TimeInterval = 120
    /// The chance that a cut goes to another video (when there is one).
    static let otherVideoChance = 0.5

    /// A video from `candidates`, never `last` unless it is the only one.
    static func video<R: RandomNumberGenerator>(from candidates: [String], notAfter last: String?,
                                                using rng: inout R) -> String? {
        let fresh = candidates.filter { $0 != last }
        return (fresh.isEmpty ? candidates : fresh).randomElement(using: &rng)
    }

    /// Where a part may start in a video of `length` seconds: clear of the
    /// first and last `edge`; the middle of a video too short for that.
    static func bounds(length: TimeInterval) -> ClosedRange<TimeInterval> {
        guard length.isFinite, length > 0 else { return 0...0 }
        guard length > 2 * edge else { return length / 2...length / 2 }
        return edge...(length - edge)
    }

    /// A start point inside `bounds(length:)`; at least `jumpDistance` from
    /// `current` when it can be (a few draws, then the last one).
    static func start<R: RandomNumberGenerator>(length: TimeInterval, awayFrom current: TimeInterval? = nil,
                                                using rng: inout R) -> TimeInterval {
        let range = bounds(length: length)
        guard range.upperBound > range.lowerBound else { return range.lowerBound }
        var pick = Double.random(in: range, using: &rng)
        if let current, current.isFinite {
            for _ in 0..<8 where abs(pick - current) < jumpDistance {
                pick = Double.random(in: range, using: &rng)
            }
        }
        return pick
    }

    /// How long the next part plays.
    static func jumpDelay<R: RandomNumberGenerator>(using rng: inout R) -> TimeInterval {
        Double.random(in: jumpEvery, using: &rng)
    }

    /// Whether a cut goes to another video: never when there is no other.
    static func cutsToAnotherVideo<R: RandomNumberGenerator>(others: Int, using rng: inout R) -> Bool {
        others > 0 && Double.random(in: 0..<1, using: &rng) < otherVideoChance
    }
}

/// How fast failures are retried, so a run of errors never loops quickly.
enum KaraokeDramaBackoff {
    /// After `n` failures in a row (the first is 1), the next video is tried
    /// this long after: 1, 2, 4, 8 … seconds, at most 5 minutes.
    static func retryDelay(afterFailuresInARow n: Int) -> TimeInterval {
        guard n > 0 else { return 0 }
        return min(300, pow(2, Double(min(n - 1, 20))))
    }

    /// A video that failed to load (not refused: offline, no answer in time,
    /// player error 5) rests this long before it is tried again: 2, 4, 8 …
    /// minutes after its first, second, third failure, at most 30 minutes.
    static func rest(afterFailures count: Int) -> TimeInterval {
        min(1800, 120 * pow(2, Double(max(0, min(count - 1, 10)))))
    }
}

// MARK: Cropping the captions

/// Where the 16:9 player sits on the screen. The compilations burn their
/// captions into the bottom of the picture, so the player is drawn large
/// enough that its bottom `captionShare` falls below the screen's foot. It
/// is anchored to the top: everything it has to lose beyond that comes off
/// the bottom too (a 21:9 screen loses more there), except YouTube's title
/// strip, which comes back after every cut and is pushed just off the top
/// (`titleStrip`), as a filled music video pushes it off with its overscan.
enum KaraokeDramaCrop {
    /// The share of the picture's height cut off the bottom.
    static let captionShare: CGFloat = 0.16
    /// Points of the player above the screen's top edge: YouTube's title and
    /// channel strip (`MusicVideoOverlayMask.topBand`).
    static let titleStrip: CGFloat = MusicVideoOverlayMask.topBand
    static let aspect: CGFloat = MusicVideoFraming.youTubeAspect

    /// The player's frame in `container` (top-left origin; it runs past the
    /// container's edges, which clip it): the smallest 16:9 frame that
    /// covers the container with `titleStrip` above it and at least
    /// `captionShare` of its height below it, centred across.
    static func playerRect(in container: CGSize) -> CGRect {
        guard container.width.isFinite, container.height.isFinite, container.width > 0, container.height > 0 else {
            return .zero
        }
        let height = max(container.width / aspect, (container.height + titleStrip) / (1 - captionShare))
        let width = height * aspect
        return CGRect(x: (container.width - width) / 2, y: -titleStrip, width: width, height: height)
    }

    /// The part of the picture on screen, as shares of its width and height
    /// (top-left origin).
    static func visibleShare(in container: CGSize) -> CGRect {
        let player = playerRect(in: container)
        guard player.width > 0, player.height > 0 else { return .zero }
        let seen = player.intersection(CGRect(origin: .zero, size: container))
        return CGRect(x: (seen.minX - player.minX) / player.width, y: (seen.minY - player.minY) / player.height,
                      width: seen.width / player.width, height: seen.height / player.height)
    }
}

// MARK: Which background, where

enum KaraokeBackdrop {
    /// What Karaoke shows behind the lyrics.
    enum Pick: Equatable {
        case musicVideo
        /// The song's video is still being looked for.
        case musicVideoPending
        case dramas
        case myVideos
        /// The wallpaper as chosen, Karaoke's own background left out: My
        /// Wallpaper, and where nothing else will play.
        case wallpaper
    }

    /// The fallback order. "Music Video, Else Dramas": the song's own music
    /// video when one was found; while it is looked for, the stand-in (or
    /// the dramas, when they are on screen already, so a song change doesn't
    /// blink); else the dramas; else the owner's own wallpaper. "Dramas"
    /// always uses the compilations, else the wallpaper; My Videos without a
    /// usable folder, the wallpaper too.
    static func pick(_ background: KaraokeBackground, musicVideo: Bool, awaitingMusicVideo: Bool,
                     dramas: Bool, dramasOnScreen: Bool, myVideosUsable: Bool) -> Pick {
        switch background {
        case .wallpaper: return .wallpaper
        case .myVideos: return myVideosUsable ? .myVideos : .wallpaper
        case .dramas: return dramas ? .dramas : .wallpaper
        case .musicVideo:
            if musicVideo { return .musicVideo }
            if awaitingMusicVideo { return dramas && dramasOnScreen ? .dramas : .musicVideoPending }
            return dramas ? .dramas : .wallpaper
        }
    }

    /// Where the desktop can't show through the wallpaper window under
    /// Karaoke, the owner's "Your wallpaper" is drawn as a picture instead of
    /// left clear: on the raised karaoke screen (above every window, so clear
    /// would show the apps beneath, and the window is opaque black), and
    /// wherever Karaoke's own background is chosen (the window is kept
    /// opaque, `DesktopWallpaperController`), so a fallback to the wallpaper
    /// is never black.
    static func drawsDesktopPicture(karaoke: Bool, background: KaraokeBackground, raised: Bool) -> Bool {
        karaoke && (raised || background != .wallpaper)
    }

    /// Whether `display` plays the dramas. YouTube lets one embedded player
    /// play by itself at a time, so only one display does: the raised
    /// karaoke screen; else where the music video would show, the main
    /// display among several (`showsMusicVideoHere` already says whether
    /// this one shows it). Every other display shows the owner's wallpaper.
    static func showsDramas(display: CGDirectDisplayID?, karaokeScreen: CGDirectDisplayID?, showsMusicVideoHere: Bool,
                            choice: MusicVideoDisplayChoice, main: CGDirectDisplayID) -> Bool {
        guard let display else { return false }
        if let karaokeScreen { return display == karaokeScreen }
        guard showsMusicVideoHere else { return false }
        if case .display = choice { return true }
        return display == main
    }
}

/// Why the dramas move or hold still: as the music video, they freeze on
/// their frame while the music is paused (Karaoke pauses it at each song's
/// end, `KaraokeSongEnd`), while the wallpaper is paused or covered, and
/// while their layer fades out.
enum KaraokeDramaPause {
    static func hold(surfacePaused: Bool, musicPlaying: Bool, current: Bool) -> MusicVideoHold {
        guard current else { return .outgoing }
        if surfacePaused { return .wallpaperPaused }
        return musicPlaying ? .live : .userPaused
    }
}

// MARK: - The reel

/// Any random number generator, held by the reel.
struct KaraokeDramaRandom: RandomNumberGenerator {
    private var base: any RandomNumberGenerator
    init(_ base: any RandomNumberGenerator = SystemRandomNumberGenerator()) { self.base = base }
    mutating func next() -> UInt64 { base.next() }
}

/// The part playing now, and which video and part come next: one per song,
/// another every 20–30 seconds of play. Remembers, for the session, the
/// videos YouTube refused, and rests those that failed to load.
@MainActor
final class KaraokeDramaReel: ObservableObject {
    static let shared = KaraokeDramaReel()

    /// A part to play: a video and where in it. `serial` tells two parts
    /// apart even at the same place.
    struct Cut: Equatable {
        let videoID: String
        let start: TimeInterval
        let serial: Int
    }

    /// How a failure is taken.
    enum Failure: Equatable {
        /// YouTube said no for good (errors 2, 100, 101, 150, 152, 153;
        /// oEmbed 401, 403, 404): not tried again this session.
        case refused
        /// It didn't load (offline, no answer in time, error 5): rested.
        case transient
    }

    /// There is a part to show: the drama layer may be chosen. Published on
    /// its own (cuts are not), so the wallpaper redraws only when it flips.
    @Published private(set) var available = false
    /// The part to show; each cut sends a new one.
    let cuts = CurrentValueSubject<Cut?, Never>(nil)
    var cut: Cut? { cuts.value }

    private let videos: [KaraokeDrama]
    private var rng: KaraokeDramaRandom
    private let http: MusicVideoHTTP
    private let uptime: () -> TimeInterval
    private let schedule: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void

    private(set) var isActive = false
    /// Refused for this session.
    private(set) var skipped: Set<String> = []
    /// Failed to load: not before `until`; `count` failures so far.
    private(set) var resting: [String: (until: TimeInterval, count: Int)] = [:]
    /// oEmbed answers this session: false for a refusal.
    private(set) var checked: [String: Bool] = [:]
    private(set) var failuresInARow = 0
    /// The delay before the next attempt, while one waits.
    private(set) var waitingFor: TimeInterval?
    private var lengths: [String: TimeInterval] = [:]
    private var lastVideo: String?
    private var serial = 0
    private var songKey: String?
    private var played: TimeInterval = 0
    private(set) var jumpAfter: TimeInterval = KaraokeDramaPick.jumpEvery.lowerBound
    private var checking: Task<Void, Never>?
    private var cancelWait: (() -> Void)?
    private var cancellables: Set<AnyCancellable> = []

    init(videos: [KaraokeDrama] = KaraokeDramas.reel, random: KaraokeDramaRandom = KaraokeDramaRandom(),
         http: MusicVideoHTTP = URLSessionMusicVideoHTTP(),
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         schedule: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = MusicVideoFrozenFrame.after) {
        self.videos = videos
        self.rng = random
        self.http = http
        self.uptime = uptime
        self.schedule = schedule
        for video in videos { lengths[video.id] = video.length }
    }

    /// Follows Karaoke, its Background and the playing song. Started by the
    /// app delegate, never in the test host.
    func start(extras: LunalyrExtras = .shared, options: KaraokeOptions = .shared, monitor: NowPlayingMonitor = .shared) {
        guard cancellables.isEmpty else { return }
        extras.$karaoke.combineLatest(options.$background)
            .map { on, background in on && (background == .musicVideo || background == .dramas) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in MainActor.assumeIsolated { self?.setActive(on) } }
            .store(in: &cancellables)
        monitor.$current
            .map { track in track.map { "\($0.title)\u{1}\($0.artist)" } }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] key in MainActor.assumeIsolated { self?.songChanged(key) } }
            .store(in: &cancellables)
    }

    /// On: each video is checked once (oEmbed), then a part is picked. Off:
    /// nothing shows; what was learnt this session is kept.
    func setActive(_ on: Bool) {
        guard on != isActive else { return }
        isActive = on
        guard on else {
            checking?.cancel()
            checking = nil
            stopWaiting()
            set(nil)
            return
        }
        let unchecked = videos.map(\.id).filter { checked[$0] == nil && !skipped.contains($0) }
        guard !unchecked.isEmpty else { pickNext(); return }
        checking = Task { [weak self] in
            await self?.check(unchecked)
            guard let self, !Task.isCancelled, self.isActive else { return }
            self.checking = nil
            self.pickNext()
        }
    }

    /// A new song: another video than the last, at a random place. Nothing
    /// playing keeps the part on screen (held still by then).
    func songChanged(_ key: String?) {
        guard let key, key != songKey else { return }
        songKey = key
        guard isActive, checking == nil, waitingFor == nil else { return }
        pickNext()
    }

    /// Seconds of the part played on screen (none while it is held still);
    /// `position` is where the video is now. Cuts to the next part once the
    /// part has played its 20–30 seconds.
    func notePlayed(_ seconds: TimeInterval, at position: TimeInterval?) {
        guard let cut, seconds.isFinite, seconds > 0 else { return }
        // A late tick is never taken for a long stretch of play.
        played += min(seconds, 2)
        guard played >= jumpAfter else { return }
        let others = usable().filter { $0 != cut.videoID }
        if KaraokeDramaPick.cutsToAnotherVideo(others: others.count, using: &rng),
           let next = KaraokeDramaPick.video(from: others, notAfter: cut.videoID, using: &rng) {
            show(next)
        } else {
            show(cut.videoID, awayFrom: position ?? cut.start)
        }
    }

    /// The part's video plays: the run of failures is over.
    func notePlaying(_ videoID: String) {
        guard cut?.videoID == videoID else { return }
        failuresInARow = 0
        resting[videoID] = nil
    }

    /// The video's length, from its player.
    func noteLength(_ length: TimeInterval, of videoID: String) {
        guard length.isFinite, length > 60, lengths[videoID] != length else { return }
        lengths[videoID] = length
    }

    /// The part on screen could not be shown: the video is left out
    /// (refused for the session, rested after a load failure), nothing shows
    /// meanwhile (the wallpaper), and the next one is tried after a wait that
    /// doubles with each failure in a row. Only the part on screen counts.
    func reportFailure(_ videoID: String, _ failure: Failure) {
        guard let cut, cut.videoID == videoID else { return }
        noteFailure(videoID, failure)
        set(nil)
        waitThenPick()
    }

    /// Waits for the checks in flight, for tests.
    func settle() async { await checking?.value }

    // MARK: Inside

    /// The videos that may be shown now.
    func usable(at now: TimeInterval? = nil) -> [String] {
        let now = now ?? uptime()
        return videos.map(\.id).filter { id in
            !skipped.contains(id) && (resting[id].map { $0.until <= now } ?? true)
        }
    }

    private func check(_ ids: [String]) async {
        let http = self.http
        let answers = await withTaskGroup(of: (String, Bool?).self) { group in
            for id in ids {
                group.addTask { (id, await Self.embeddable(id, http: http)) }
            }
            var answers: [(String, Bool?)] = []
            for await answer in group { answers.append(answer) }
            return answers
        }
        guard !Task.isCancelled else { return }
        for (id, allowed) in answers {
            guard let allowed else { continue }
            checked[id] = allowed
            if !allowed { skipped.insert(id) }
        }
    }

    /// YouTube's oEmbed answer for a video: false when it refuses (401, 403:
    /// embedding is off; 404: gone), true for 200, nil for anything else (no
    /// answer, offline: the player will tell).
    nonisolated static func embeddable(_ videoID: String, http: MusicVideoHTTP) async -> Bool? {
        guard let url = KaraokeDramas.oEmbedURL(for: videoID),
              let (_, response) = try? await http.get(url) else { return nil }
        switch response.statusCode {
        case 200: return true
        case 401, 403, 404: return false
        default: return nil
        }
    }

    private func pickNext() {
        guard isActive else { return }
        let last = cut?.videoID ?? lastVideo
        guard let id = KaraokeDramaPick.video(from: usable(), notAfter: last, using: &rng) else {
            set(nil)
            wakeWhenRested()
            return
        }
        show(id)
    }

    private func show(_ videoID: String, awayFrom position: TimeInterval? = nil) {
        serial += 1
        let length = lengths[videoID] ?? 0
        let start = KaraokeDramaPick.start(length: length, awayFrom: position, using: &rng)
        played = 0
        jumpAfter = KaraokeDramaPick.jumpDelay(using: &rng)
        lastVideo = videoID
        set(Cut(videoID: videoID, start: start, serial: serial))
    }

    private func noteFailure(_ videoID: String, _ failure: Failure) {
        failuresInARow += 1
        switch failure {
        case .refused:
            skipped.insert(videoID)
            resting[videoID] = nil
        case .transient:
            let count = (resting[videoID]?.count ?? 0) + 1
            resting[videoID] = (uptime() + KaraokeDramaBackoff.rest(afterFailures: count), count)
        }
    }

    /// The next attempt, after the back-off; or, with every video resting,
    /// once the first is rested; with every video refused, never.
    private func waitThenPick() {
        stopWaiting()
        let now = uptime()
        var delay = KaraokeDramaBackoff.retryDelay(afterFailuresInARow: failuresInARow)
        if usable(at: now + delay).isEmpty {
            guard let earliest = resting.values.map(\.until).min() else { return }
            delay = max(delay, earliest - now)
        }
        wait(delay)
    }

    private func wakeWhenRested() {
        stopWaiting()
        guard let earliest = resting.values.map(\.until).min() else { return }
        wait(max(KaraokeDramaBackoff.retryDelay(afterFailuresInARow: failuresInARow), earliest - uptime()))
    }

    private func wait(_ delay: TimeInterval) {
        waitingFor = delay
        cancelWait = schedule(delay) { [weak self] in
            guard let self else { return }
            self.cancelWait = nil
            self.waitingFor = nil
            self.pickNext()
        }
    }

    private func stopWaiting() {
        cancelWait?()
        cancelWait = nil
        waitingFor = nil
    }

    private func set(_ cut: Cut?) {
        if cuts.value != cut { cuts.send(cut) }
        let available = cut != nil
        if self.available != available { self.available = available }
    }
}
