import AppKit
import XCTest
@testable import VersoCustom

// Karaoke's drama compilations. Every seam is faked: no web view, no
// player, no YouTube and no network (oEmbed answers come from `DramaHTTP`),
// timers fired by hand, numbers from a seeded generator, no preferences.

/// SplitMix64: the same numbers for the same seed.
private struct DramaSeeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// oEmbed answers by video ID (200 unless told otherwise); records each ask.
private final class DramaHTTP: MusicVideoHTTP, @unchecked Sendable {
    private let lock = NSLock()
    var status: [String: Int] = [:]
    var offline = false
    private var askedIDs: [String] = []

    var asked: [String] {
        lock.lock()
        defer { lock.unlock() }
        return askedIDs
    }

    func get(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        XCTAssertEqual(url.host, "www.youtube.com")
        XCTAssertEqual(url.path, "/oembed", "only oEmbed is ever asked")
        let id = String(url.absoluteString.suffix(11))
        lock.lock()
        askedIDs.append(id)
        let offline = self.offline, code = status[id] ?? 200
        lock.unlock()
        if offline { throw URLError(.notConnectedToInternet) }
        return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

/// Timers fired by hand.
@MainActor
private final class DramaTimers {
    private(set) var pending: [(id: Int, delay: TimeInterval, work: @MainActor () -> Void)] = []
    private var next = 0

    func add(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        next += 1
        let id = next
        pending.append((id, delay, work))
        return { [weak self] in self?.pending.removeAll { $0.id == id } }
    }

    var delays: [TimeInterval] { pending.map(\.delay) }

    func fireAll() {
        let due = pending
        pending.removeAll()
        due.forEach { $0.work() }
    }
}

/// A drama player that plays when told and reports what it was asked.
@MainActor
private final class FakeDramaSurface: KaraokeDramaSurface {
    var events: [String] = []
    var shown: [(cut: KaraokeDramaReel.Cut, sameVideo: Bool)] = []
    var holds: [MusicVideoHold] = []
    var time: TimeInterval = 0
    var playing = false
    var loaded = true
    var duration: Double?

    func show(_ cut: KaraokeDramaReel.Cut, sameVideo: Bool) {
        shown.append((cut, sameVideo))
        events.append(sameVideo ? "seek" : "load")
        time = cut.start
    }
    func sample(_ done: @escaping @MainActor (MusicVideoDrift.Sample?, Double?) -> Void) {
        guard loaded else { done(nil, nil); return }
        done(MusicVideoDrift.Sample(videoTime: time, videoPlaying: playing, buffering: false), duration)
    }
    func playVideo() { events.append("play"); playing = true }
    func pauseVideo() { events.append("pause"); playing = false }
    func noteHold(_ hold: MusicVideoHold) { holds.append(hold) }
}

@MainActor
private final class DramaFreezeHost: MusicVideoFreezeHost {
    var events: [String] = []
    func captureFrame(_ done: @escaping @MainActor (CGImage?) -> Void) {
        events.append("capture")
        done(MusicVideoPauseTests.image(gray: 0.5))
    }
    func showFrozenFrame(_ image: CGImage) { events.append("show") }
    func hideFrozenFrame(handOver: Bool) { events.append(handOver ? "handOver" : "hide") }
    func sendPause() { events.append("pause") }
    func releasePlayer() { events.append("release") }
    func recreatePlayer() { events.append("recreate") }
}

@MainActor
final class KaraokeDramaTests: XCTestCase {
    private var clock: TimeInterval = 1000
    private var timers = DramaTimers()
    private let ids = KaraokeDramas.reel.map(\.id)

    private func makeReel(seed: UInt64 = 7, http: DramaHTTP = DramaHTTP()) -> KaraokeDramaReel {
        timers = DramaTimers()
        let timers = self.timers
        return KaraokeDramaReel(random: KaraokeDramaRandom(DramaSeeded(seed)), http: http,
                                uptime: { [unowned self] in self.clock },
                                schedule: { delay, work in timers.add(delay, work) })
    }

    private func activeReel(seed: UInt64 = 7, http: DramaHTTP = DramaHTTP()) async -> KaraokeDramaReel {
        let reel = makeReel(seed: seed, http: http)
        reel.setActive(true)
        await reel.settle()
        return reel
    }

    // MARK: The list

    func testTheReelIsTheSixApprovedVideos() {
        XCTAssertEqual(ids, ["hMMaBM8An9I", "hoRevaSstRk", "V76hpyni9Ms", "f0pFofzPNt8", "p4M7kTa2vnw", "FZSLWGqF4P0"])
        XCTAssertEqual(Set(ids).count, 6)
        for drama in KaraokeDramas.reel {
            XCTAssertTrue(YouTubeVideoID.isValid(drama.id))
            XCTAssertGreaterThan(drama.length, 3600, "each is over an hour long")
            XCTAssertEqual(KaraokeDramas.oEmbedURL(for: drama.id)?.host, "www.youtube.com")
        }
        XCTAssertNil(KaraokeDramas.oEmbedURL(for: "not an id"))
    }

    // MARK: Picking

    func testAVideoIsNeverTheOneJustUsed() {
        var rng = DramaSeeded(1)
        var seen: Set<String> = []
        var last = ids[0]
        for _ in 0..<600 {
            let next = KaraokeDramaPick.video(from: ids, notAfter: last, using: &rng)!
            XCTAssertNotEqual(next, last)
            seen.insert(next)
            last = next
        }
        XCTAssertEqual(seen, Set(ids), "every video comes up")
    }

    func testTheOnlyVideoLeftIsPickedEvenAfterItself() {
        var rng = DramaSeeded(2)
        XCTAssertEqual(KaraokeDramaPick.video(from: [ids[3]], notAfter: ids[3], using: &rng), ids[3])
        XCTAssertNil(KaraokeDramaPick.video(from: [], notAfter: nil, using: &rng))
    }

    func testStartPointsAvoidTheFirstAndLastThreeMinutes() {
        var rng = DramaSeeded(3)
        for drama in KaraokeDramas.reel {
            var starts: [TimeInterval] = []
            for _ in 0..<1000 { starts.append(KaraokeDramaPick.start(length: drama.length, using: &rng)) }
            XCTAssertGreaterThanOrEqual(starts.min()!, 180)
            XCTAssertLessThanOrEqual(starts.max()!, drama.length - 180)
            let span = drama.length - 360
            XCTAssertLessThan(starts.min()! - 180, span * 0.02, "spread over the whole video")
            XCTAssertGreaterThan(starts.max()! - 180, span * 0.98)
        }
        XCTAssertEqual(KaraokeDramaPick.bounds(length: 300), 150...150, "too short: its middle")
        XCTAssertEqual(KaraokeDramaPick.bounds(length: 0), 0...0)
        XCTAssertEqual(KaraokeDramaPick.bounds(length: .infinity), 0...0)
        XCTAssertEqual(KaraokeDramaPick.start(length: 300, using: &rng), 150)
    }

    func testACutInTheSameVideoLandsElsewhere() {
        var rng = DramaSeeded(4)
        for _ in 0..<500 {
            let start = KaraokeDramaPick.start(length: 7051, awayFrom: 1000, using: &rng)
            XCTAssertGreaterThanOrEqual(abs(start - 1000), KaraokeDramaPick.jumpDistance)
            XCTAssertTrue(KaraokeDramaPick.bounds(length: 7051).contains(start))
        }
    }

    func testCutsComeEveryTwentyToThirtySecondsAtRandom() {
        var rng = DramaSeeded(5)
        let delays = (0..<1000).map { _ in KaraokeDramaPick.jumpDelay(using: &rng) }
        XCTAssertGreaterThanOrEqual(delays.min()!, 20)
        XCTAssertLessThanOrEqual(delays.max()!, 30)
        XCTAssertLessThan(delays.min()!, 20.5)
        XCTAssertGreaterThan(delays.max()!, 29.5)
        XCTAssertGreaterThan(Set(delays).count, 900, "randomised, not a fixed beat")
    }

    func testAboutHalfTheCutsGoToAnotherVideo() {
        var rng = DramaSeeded(6)
        let others = (0..<1000).filter { _ in KaraokeDramaPick.cutsToAnotherVideo(others: 5, using: &rng) }.count
        XCTAssertTrue((400...600).contains(others), "\(others)")
        XCTAssertFalse((0..<100).contains { _ in KaraokeDramaPick.cutsToAnotherVideo(others: 0, using: &rng) })
    }

    // MARK: Back-off

    func testFailuresInARowWaitLongerEachTime() {
        XCTAssertEqual(KaraokeDramaBackoff.retryDelay(afterFailuresInARow: 0), 0)
        XCTAssertEqual((1...6).map { KaraokeDramaBackoff.retryDelay(afterFailuresInARow: $0) }, [1, 2, 4, 8, 16, 32])
        XCTAssertEqual(KaraokeDramaBackoff.retryDelay(afterFailuresInARow: 10), 300, "five minutes at most")
        XCTAssertEqual(KaraokeDramaBackoff.retryDelay(afterFailuresInARow: 10_000), 300)
        XCTAssertEqual((1...4).map { KaraokeDramaBackoff.rest(afterFailures: $0) }, [120, 240, 480, 960])
        XCTAssertEqual(KaraokeDramaBackoff.rest(afterFailures: 50), 1800, "half an hour at most")
    }

    // MARK: Cropping the captions

    func testTheCropIsAConstant() {
        XCTAssertEqual(KaraokeDramaCrop.captionShare, 0.16)
        XCTAssertEqual(KaraokeDramaCrop.titleStrip, MusicVideoOverlayMask.topBand)
    }

    func testTheCaptionBandFallsOffTheFootAtEveryShape() {
        let screens: [CGSize] = [
            CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1080), CGSize(width: 3440, height: 1440),
            CGSize(width: 1470, height: 956), CGSize(width: 1024, height: 768), CGSize(width: 1080, height: 1920),
            CGSize(width: 5120, height: 1440), CGSize(width: 800, height: 800),
        ]
        for screen in screens {
            let rect = KaraokeDramaCrop.playerRect(in: screen)
            XCTAssertEqual(rect.width / rect.height, 16.0 / 9.0, accuracy: 0.0001, "\(screen): 16:9")
            XCTAssertLessThanOrEqual(rect.minX, 0.0001, "\(screen): covers the left")
            XCTAssertGreaterThanOrEqual(rect.maxX, screen.width - 0.0001, "\(screen): covers the right")
            XCTAssertEqual(rect.minY, -KaraokeDramaCrop.titleStrip, "\(screen): anchored to the top")
            XCTAssertEqual(rect.midX, screen.width / 2, accuracy: 0.0001, "\(screen): centred across")
            let below = (rect.maxY - screen.height) / rect.height
            XCTAssertGreaterThanOrEqual(below, 0.16 - 0.0001, "\(screen): the bottom 16 % is off-screen")
            // As small as it can be: the width or the caption cut is tight.
            XCTAssertTrue(abs(rect.width - screen.width) < 0.001 || abs(below - 0.16) < 0.0001, "\(screen): no bigger than needed")
        }
        XCTAssertEqual(KaraokeDramaCrop.playerRect(in: .zero), .zero)
    }

    func testSixteenByNineLosesExactlyTheCaptionBand() {
        let screen = CGSize(width: 1920, height: 1080)
        let rect = KaraokeDramaCrop.playerRect(in: screen)
        XCTAssertEqual(rect.height, (1080 + 76) / 0.84, accuracy: 0.001)
        let seen = KaraokeDramaCrop.visibleShare(in: screen)
        XCTAssertEqual(seen.maxY, 0.84, accuracy: 0.0001, "the picture ends at 84 %")
        XCTAssertEqual(seen.minY, 76 / rect.height, accuracy: 0.0001)
        XCTAssertLessThan(seen.width, 1, "the sides are cropped a little")
    }

    func testTwentyOneByNineLosesMoreAtTheFootAndNothingAtTheSides() {
        let screen = CGSize(width: 2560, height: 1080)
        let rect = KaraokeDramaCrop.playerRect(in: screen)
        XCTAssertEqual(rect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(rect.minY, -76, accuracy: 0.001)
        XCTAssertEqual(rect.width, 2560, accuracy: 0.001)
        XCTAssertEqual(rect.height, 1440, accuracy: 0.001)
        let seen = KaraokeDramaCrop.visibleShare(in: screen)
        XCTAssertEqual(seen.width, 1, accuracy: 0.0001)
        XCTAssertEqual(seen.maxY, (76 + 1080) / 1440, accuracy: 0.0001)
        XCTAssertLessThan(seen.maxY, 0.84, "the excess comes off the bottom")
    }

    // MARK: Fallback order

    private func pick(_ background: KaraokeBackground, video: Bool = false, awaiting: Bool = false,
                      dramas: Bool = true, onScreen: Bool = false, folder: Bool = true) -> KaraokeBackdrop.Pick {
        KaraokeBackdrop.pick(background, musicVideo: video, awaitingMusicVideo: awaiting, dramas: dramas,
                             dramasOnScreen: onScreen, myVideosUsable: folder)
    }

    func testMusicVideoThenDramasThenMyWallpaper() {
        XCTAssertEqual(pick(.musicVideo, video: true), .musicVideo, "the song's own video first")
        XCTAssertEqual(pick(.musicVideo, video: true, dramas: true, onScreen: true), .musicVideo)
        XCTAssertEqual(pick(.musicVideo), .dramas, "no video: the dramas")
        XCTAssertEqual(pick(.musicVideo, dramas: false), .wallpaper, "none will play: the owner's wallpaper")
        XCTAssertEqual(pick(.musicVideo, awaiting: true), .musicVideoPending, "still looking")
        XCTAssertEqual(pick(.musicVideo, awaiting: true, onScreen: true), .dramas, "a song change keeps the dramas on")
        XCTAssertEqual(pick(.musicVideo, awaiting: true, dramas: false, onScreen: true), .musicVideoPending)
    }

    func testDramasAlwaysUseTheCompilations() {
        XCTAssertEqual(pick(.dramas), .dramas)
        XCTAssertEqual(pick(.dramas, video: true), .dramas, "even with a music video")
        XCTAssertEqual(pick(.dramas, dramas: false), .wallpaper)
    }

    func testTheOtherChoicesAreUnchanged() {
        XCTAssertEqual(pick(.myVideos), .myVideos)
        XCTAssertEqual(pick(.myVideos, folder: false), .wallpaper)
        XCTAssertEqual(pick(.wallpaper, video: true), .wallpaper)
    }

    func testDramasIsAStoredChoiceAndMusicVideoStaysTheDefault() {
        XCTAssertEqual(KaraokeBackground(key: "dramas"), .dramas)
        XCTAssertEqual(KaraokeBackground.dramas.key, "dramas")
        let suite = "lunalyr.tests.karaokeDramas"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let options = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(options.background, .musicVideo)
        options.background = .dramas
        XCTAssertEqual(KaraokeOptions(defaults: defaults).background, .dramas)
        XCTAssertEqual(MenuBarKaraokeSection.backgroundValue(options), "Dramas")
        let items = MenuBarKaraokeSection.backgroundItems(options).map(\.id)
        XCTAssertEqual(Array(items.prefix(4)), ["musicVideo", "dramas", "myVideos", "wallpaper"])
        XCTAssertFalse(items.contains { $0.hasPrefix("scene") }, "no drawn scenes")
        XCTAssertEqual(KaraokeBackgroundChoice.current(options), .dramas)
    }

    func testOnlyOneDisplayPlaysTheDramas() {
        let main: CGDirectDisplayID = 1, other: CGDirectDisplayID = 2
        func shows(_ display: CGDirectDisplayID?, raised: CGDirectDisplayID? = nil, here: Bool = true,
                   choice: MusicVideoDisplayChoice = .all) -> Bool {
            KaraokeBackdrop.showsDramas(display: display, karaokeScreen: raised, showsMusicVideoHere: here,
                                        choice: choice, main: main)
        }
        XCTAssertTrue(shows(other, raised: other), "the raised karaoke screen")
        XCTAssertFalse(shows(main, raised: other), "and only it")
        XCTAssertTrue(shows(main))
        XCTAssertFalse(shows(other), "all displays show videos: the main one plays")
        XCTAssertTrue(shows(other, choice: .display(uuid: "B", name: "TV")), "the display picked for videos")
        XCTAssertFalse(shows(main, here: false), "where no video shows, the owner's wallpaper")
        XCTAssertFalse(shows(nil), "never the Settings preview")
    }

    // MARK: The reel

    func testOEmbedRefusalsAreSkippedForTheSession() async {
        let http = DramaHTTP()
        http.status = [ids[0]: 401, ids[1]: 403, ids[2]: 404, ids[3]: 500]
        let reel = await activeReel(http: http)
        XCTAssertEqual(reel.skipped, [ids[0], ids[1], ids[2]])
        XCTAssertEqual(Set(http.asked), Set(ids), "one oEmbed check per video")
        XCTAssertEqual(http.asked.count, 6)
        for song in 0..<60 {
            reel.songChanged("song \(song)")
            XCTAssertFalse(reel.skipped.contains(reel.cut!.videoID))
        }
        reel.setActive(false)
        XCTAssertNil(reel.cut)
        XCTAssertFalse(reel.available)
        reel.setActive(true)
        await reel.settle()
        XCTAssertEqual(http.asked.count, 7, "only the unanswered one is asked again")
        XCTAssertTrue(reel.available)
    }

    func testOfflineChecksStillLetThePlayerTry() async {
        let http = DramaHTTP()
        http.offline = true
        let reel = await activeReel(http: http)
        XCTAssertTrue(reel.skipped.isEmpty)
        XCTAssertTrue(reel.available)
        XCTAssertNotNil(reel.cut)
    }

    func testNothingIsAskedOrPickedWhileOff() async {
        let http = DramaHTTP()
        let reel = makeReel(http: http)
        reel.songChanged("a song")
        await reel.settle()
        XCTAssertNil(reel.cut)
        XCTAssertFalse(reel.available)
        XCTAssertTrue(http.asked.isEmpty)
    }

    func testEachSongGetsAnotherVideoAtARandomPlace() async {
        let reel = await activeReel()
        var last = reel.cut!
        var starts: Set<Int> = []
        for song in 0..<200 {
            reel.songChanged("song \(song)")
            let cut = reel.cut!
            XCTAssertNotEqual(cut.videoID, last.videoID, "not the one just used")
            let length = KaraokeDramas.reel.first { $0.id == cut.videoID }!.length
            XCTAssertTrue((180...(length - 180)).contains(cut.start))
            starts.insert(Int(cut.start))
            last = cut
        }
        XCTAssertGreaterThan(starts.count, 190)
        reel.songChanged("song 199")
        XCTAssertEqual(reel.cut, last, "the same song again is not a new song")
    }

    func testRefusedVideosAreSkippedWithAGrowingWaitThenTheWallpaper() async {
        let reel = await activeReel()
        var refused: [String] = []
        var waits: [TimeInterval] = []
        while let cut = reel.cut {
            XCTAssertFalse(refused.contains(cut.videoID), "a refused video never comes back")
            refused.append(cut.videoID)
            reel.reportFailure(cut.videoID, .refused)
            XCTAssertNil(reel.cut, "nothing meanwhile: the wallpaper")
            XCTAssertFalse(reel.available)
            reel.songChanged("song \(refused.count)")
            XCTAssertNil(reel.cut, "a song change doesn't cut the wait short")
            waits += timers.delays
            timers.fireAll()
        }
        XCTAssertEqual(Set(refused), Set(ids), "each tried once")
        XCTAssertEqual(waits, [1, 2, 4, 8, 16], "never a quick loop")
        XCTAssertTrue(timers.pending.isEmpty, "all refused: nothing more is tried")
        XCTAssertFalse(reel.available)
        reel.songChanged("one more")
        XCTAssertNil(reel.cut)
    }

    func testOnlyThePartOnScreenCanFail() async {
        let reel = await activeReel()
        let cut = reel.cut!
        reel.reportFailure(ids.first { $0 != cut.videoID }!, .refused)
        XCTAssertEqual(reel.cut, cut)
        XCTAssertTrue(reel.skipped.isEmpty)
        XCTAssertTrue(timers.pending.isEmpty)
    }

    func testVideosThatFailToLoadRestAndComeBack() async {
        let reel = await activeReel()
        var waits: [TimeInterval] = []
        for _ in 0..<6 {
            let cut = reel.cut!
            reel.reportFailure(cut.videoID, .transient)
            waits += timers.delays
            timers.fireAll()
        }
        XCTAssertTrue(reel.skipped.isEmpty, "a load failure is not a refusal")
        XCTAssertEqual(reel.resting.count, 6)
        XCTAssertNil(reel.cut, "all resting: the wallpaper")
        XCTAssertEqual(Array(waits.prefix(5)), [1, 2, 4, 8, 16])
        // The last failure waits for the first video's rest to end.
        XCTAssertEqual(waits.count, 6)
        XCTAssertGreaterThanOrEqual(waits[5], 120 - 31, "until the first video is rested")
        XCTAssertTrue(waits.allSatisfy { $0 >= 1 })
        clock += waits[5]
        timers.fireAll()
        let back = reel.cut!
        XCTAssertTrue(reel.available, "rested: tried again")
        reel.notePlaying(back.videoID)
        XCTAssertEqual(reel.failuresInARow, 0, "it played: the run is over")
        XCTAssertNil(reel.resting[back.videoID])
        reel.reportFailure(back.videoID, .transient)
        XCTAssertEqual(reel.resting[back.videoID]?.count, 1)
    }

    func testACutComesAfterTwentyToThirtySecondsOfPlay() async {
        for seed in UInt64(10)..<UInt64(30) {
            let reel = await activeReel(seed: seed)
            for _ in 0..<5 {
                let first = reel.cut!
                var played: TimeInterval = 0
                while reel.cut == first, played < 60 {
                    reel.notePlayed(0.5, at: first.start + played)
                    played += 0.5
                }
                XCTAssertTrue((20...30.5).contains(played), "seed \(seed): \(played) s")
                let next = reel.cut!
                if next.videoID == first.videoID {
                    XCTAssertGreaterThanOrEqual(abs(next.start - (first.start + played - 0.5)), KaraokeDramaPick.jumpDistance)
                }
            }
        }
    }

    func testCutsGoToTheSameVideoOrAnother() async {
        let reel = await activeReel(seed: 99)
        var same = 0, other = 0
        for _ in 0..<200 {
            let before = reel.cut!
            while reel.cut == before { reel.notePlayed(1, at: before.start) }
            if reel.cut!.videoID == before.videoID { same += 1 } else { other += 1 }
        }
        XCTAssertGreaterThan(same, 50)
        XCTAssertGreaterThan(other, 50)
    }

    func testALateTickCountsAsTwoSecondsAtMost() async {
        let reel = await activeReel()
        let cut = reel.cut!
        reel.notePlayed(500, at: cut.start)
        reel.notePlayed(.infinity, at: cut.start)
        reel.notePlayed(-3, at: cut.start)
        XCTAssertEqual(reel.cut, cut)
    }

    func testThePlayersLengthNarrowsTheStartPoints() async {
        let reel = await activeReel()
        for id in ids { reel.noteLength(600, of: id) }
        for song in 0..<50 {
            reel.songChanged("song \(song)")
            XCTAssertTrue((180...420).contains(reel.cut!.start))
        }
    }

    // MARK: Pausing

    func testTheHoldFollowsTheMusicAndTheWallpaper() {
        XCTAssertEqual(KaraokeDramaPause.hold(surfacePaused: false, musicPlaying: true, current: true), .live)
        XCTAssertEqual(KaraokeDramaPause.hold(surfacePaused: false, musicPlaying: false, current: true), .userPaused,
                       "the music paused, by hand or by Karaoke at the song's end")
        XCTAssertEqual(KaraokeDramaPause.hold(surfacePaused: true, musicPlaying: true, current: true), .wallpaperPaused)
        XCTAssertEqual(KaraokeDramaPause.hold(surfacePaused: false, musicPlaying: true, current: false), .outgoing)
        for hold in [MusicVideoHold.userPaused, .wallpaperPaused, .outgoing] {
            XCTAssertTrue(hold.keepsFrame, "\(hold) keeps the frame on screen")
        }
    }

    private func director(_ reel: KaraokeDramaReel) -> (KaraokeDramaDirector, FakeDramaSurface) {
        let director = KaraokeDramaDirector(reel: reel, uptime: { [unowned self] in self.clock })
        let surface = FakeDramaSurface()
        director.surface = surface
        return (director, surface)
    }

    /// Ticks for `seconds`, the clock moving half a second each.
    private func run(_ director: KaraokeDramaDirector, _ surface: FakeDramaSurface, for seconds: TimeInterval) {
        for _ in 0..<Int(seconds / 0.5) {
            clock += 0.5
            if surface.playing { surface.time += 0.5 }
            director.tick()
        }
    }

    func testTheVideoPlaysWithTheMusicAndFreezesWhenItStops() async {
        let reel = await activeReel()
        let (director, surface) = director(reel)
        director.tick()
        XCTAssertEqual(surface.events, ["load", "play"], "the part, then play")
        run(director, surface, for: 5)
        director.setHold(.userPaused)
        XCTAssertEqual(surface.events.last, "pause", "the song's end pauses the music: the video holds")
        let paused = surface.events.count
        run(director, surface, for: 120)
        XCTAssertEqual(surface.events.count, paused, "nothing plays while frozen")
        director.setHold(.live)
        XCTAssertEqual(surface.events.last, "play", "play again: it plays on")
        XCTAssertEqual(surface.holds.last, .live)
    }

    func testFrozenTimeNeverCountsTowardsTheCut() async {
        let reel = await activeReel(seed: 3)
        let (director, surface) = director(reel)
        director.tick()
        let first = reel.cut!
        run(director, surface, for: 10)
        director.setHold(.wallpaperPaused)
        run(director, surface, for: 300)
        XCTAssertEqual(reel.cut, first, "no cut while the wallpaper is paused")
        director.setHold(.live)
        var live: TimeInterval = 10
        while reel.cut == first, live < 60 {
            run(director, surface, for: 0.5)
            live += 0.5
        }
        XCTAssertTrue((20...31.5).contains(live), "\(live) s of play")
        director.tick()
        XCTAssertEqual(surface.shown.count, 2, "the next check shows the next part")
    }

    func testANewPartWaitsForPlayWhileFrozen() async {
        let reel = await activeReel()
        let (director, surface) = director(reel)
        director.tick()
        run(director, surface, for: 2)
        director.setHold(.userPaused)
        reel.songChanged("the next song")
        run(director, surface, for: 5)
        XCTAssertEqual(surface.shown.count, 1, "the frozen frame is not swapped")
        director.setHold(.live)
        XCTAssertEqual(surface.shown.count, 2, "play: the next song's part")
        XCTAssertEqual(surface.shown.last?.cut, reel.cut)
        XCTAssertFalse(surface.shown.last!.sameVideo)
    }

    func testTheFirstPartLoadsEvenWhilePausedButDoesNotPlay() async {
        let reel = await activeReel()
        let (director, surface) = director(reel)
        director.setHold(.userPaused)
        XCTAssertEqual(surface.events, ["load"])
        run(director, surface, for: 5)
        XCTAssertEqual(surface.events, ["load"])
    }

    func testAFailedPartIsNotPlayedOn() async {
        let reel = await activeReel()
        let (director, surface) = director(reel)
        director.tick()
        reel.reportFailure(reel.cut!.videoID, .refused)
        surface.playing = false
        surface.events.removeAll()
        run(director, surface, for: 3)
        XCTAssertFalse(surface.events.contains("play"))
    }

    func testTheSongsEndHoldsTheFrameAsTheMusicVideoDoes() {
        let freeze = MusicVideoFrozenFrame(schedule: { _, _ in {} })
        let host = DramaFreezeHost()
        freeze.host = host
        freeze.noteHold(KaraokeDramaPause.hold(surfacePaused: false, musicPlaying: true, current: true))
        freeze.notePlayer(showing: true)
        freeze.noteHold(KaraokeDramaPause.hold(surfacePaused: false, musicPlaying: false, current: true))
        freeze.pause()
        XCTAssertEqual(host.events, ["capture", "show", "pause"], "the frame is taken and shown before the pause")
        freeze.notePlayer(showing: false)
        freeze.noteHold(.live)
        XCTAssertEqual(host.events.last, "pause", "held until the video plays again")
        freeze.notePlayer(showing: true)
        XCTAssertEqual(host.events.last, "handOver", "playing again: the frame gives way")
    }
}
