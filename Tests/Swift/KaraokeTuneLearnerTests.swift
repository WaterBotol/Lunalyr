import XCTest
@testable import VersoCustom

/// Learning tunes while a song just plays: what is listened to, when a
/// listen ends, and whose name it is kept under. No real audio is opened.
@MainActor
final class KaraokeTuneLearnerTests: XCTestCase {
    private var on = true, busy = false, audible = true
    private var host = 1000.0
    private var now: KaraokeTuneLearner.Song?
    private let music = FakeMusicSource()
    private var store: KaraokeTuneStore!
    private var learner: KaraokeTuneLearner!

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeTuneLearnerTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        store = KaraokeTuneStore(folder: folder)
        music.permitted = true
        learner = KaraokeTuneLearner(enabled: { [unowned self] in self.on }, busy: { [unowned self] in self.busy },
                                     song: { [unowned self] in self.now }, music: music,
                                     audible: { [unowned self] in self.audible },
                                     makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) }, store: store,
                                     hostNow: { [unowned self] in self.host })
        now = song("Neon Harbour", at: 0)
    }

    private func song(_ title: String, at position: Double, lines: [LyricsFetcher.Line] = KaraokeScoringTests.song)
        -> KaraokeTuneLearner.Song {
        .init(title: title, artist: "The Lanterns", duration: 300, position: position, playing: true, lines: lines, shift: 0.2)
    }

    /// Plays `seconds` of a held G4 from here, ticking as the app does.
    private func play(_ seconds: Double) {
        let rate = 48_000.0
        for _ in 0..<Int(seconds / 0.5) {
            learner.tick()
            if music.listening {
                music.play((0..<Int(rate / 2)).map { Float(0.2 * sin(2 * .pi * 392 * Double($0) / rate)) }, rate: rate, host: host)
            }
            host += 0.5
            now?.position += 0.5
        }
        learner.tick()
    }

    /// The last listen's notes are kept a moment later.
    private func settle() async { await learner.saving?.value }

    private var length: Double { (KaraokeScoringTests.song.last?.end ?? 40) + 2 }
    private func learned(_ title: String = "Neon Harbour") -> KaraokeTune? {
        store.learned(title: title, artist: "The Lanterns", duration: 300)
    }

    func testASongJustPlayedIsLearnedUnderItsOwnName() async throws {
        play(length)
        XCTAssertEqual(learner.status, .listening)
        XCTAssertNil(learned(), "not before it ends")
        now = song("Next Up", at: 0)
        learner.tick()
        await settle()
        let tune = try XCTUnwrap(learned())
        XCTAssertEqual(tune.median ?? 0, 67, accuracy: 0.1)
        XCTAssertNil(learned("Next Up"))
        XCTAssertGreaterThan(tune.notes.first?.start ?? 0, KaraokeScoringTests.song[0].start - 0.7, "in the player's time, from the first line")
        // Three more listens, then it is known and no longer listened to.
        for _ in 0..<3 {
            now = song("Neon Harbour", at: 0)
            play(length)
            now = nil
            learner.tick()
            await settle()
        }
        XCTAssertEqual(learned()?.takes?.count, KaraokeTune.mostTakes)
        now = song("Neon Harbour", at: 0)
        learner.tick()
        XCTAssertEqual(learner.status, .known)
        XCTAssertFalse(music.listening)
        // Cleared: learned again.
        store.clear()
        learner.tunesChanged()
        learner.tick()
        XCTAssertEqual(learner.status, .listening)
    }

    func testItListensOnlyWhenItMay() async {
        on = false
        learner.tick()
        XCTAssertEqual(learner.status, .off)
        XCTAssertFalse(music.listening)
        on = true
        busy = true
        learner.tick()
        XCTAssertFalse(music.listening, "scoring listens, or Low Power Mode")
        busy = false
        music.permitted = false
        learner.tick()
        XCTAssertEqual(learner.status, .notPermitted)
        XCTAssertFalse(music.listening)
        music.permitted = true
        now?.playing = false
        learner.tick()
        XCTAssertFalse(music.listening, "paused")
        now = song("No Lyrics", at: 40, lines: [])
        learner.tick()
        XCTAssertFalse(music.listening, "no timed lyrics")
        now = song("Their Lyrics Are Coming", at: 1, lines: [])
        learner.tick()
        XCTAssertTrue(music.listening)
        on = false
        learner.tick()
        XCTAssertFalse(music.listening, "switched off mid-song")
        await settle()
        XCTAssertEqual(store.learnedCount, 0)
    }

    func testSilenceFromTheMusicAppIsSaidAndNotKept() async {
        audible = false
        learner.tick()
        XCTAssertEqual(learner.status, .waiting, "not yet said to be learning")
        play(length)
        XCTAssertEqual(learner.status, .unheard)
        now = nil
        learner.tick()
        await settle()
        XCTAssertEqual(store.learnedCount, 0)
        XCTAssertNotNil(KaraokeMelodiesCopy.learning(.unheard))
    }

    func testASeekEndsTheListenAndAGlimpseIsNotKept() async {
        play(5)
        now?.position = 200
        learner.tick()
        await settle()
        XCTAssertEqual(store.learnedCount, 0)
        XCTAssertTrue(music.listening, "another listen from there")
        now?.playing = false
        learner.tick()
        XCTAssertFalse(music.listening, "paused")
        host += 600
        now?.playing = true
        learner.tick()
        XCTAssertTrue(music.listening, "the same listen goes on after the pause")
    }

    /// A song learned through Apple's isolation is learned again by SCNet.
    func testABetterWayOfHearingStartsOver() async {
        var tune = KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 300,
                               notes: [.init(start: 20, end: 24, midi: 60)])
        for _ in 0..<KaraokeTune.mostTakes { store.keepLearned(tune) }
        learner.tick()
        XCTAssertEqual(learner.status, .known)
        learner = KaraokeTuneLearner(enabled: { true }, busy: { false }, song: { [unowned self] in self.now }, music: music,
                                     makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) },
                                     makeModel: { KaraokeSongVoiceTests.Whole() }, store: store, hostNow: { [unowned self] in self.host })
        play(length)
        XCTAssertEqual(learner.status, KaraokeTuneFeed.usable ? .listening : .known)
        guard KaraokeTuneFeed.usable else { return }
        now = nil
        learner.tick()
        await settle()
        XCTAssertEqual(learned()?.hearing, 1)
        XCTAssertEqual(learned()?.takes?.count, 1, "the old listens went")
        XCTAssertEqual(learned()?.median ?? 0, 67, accuracy: 0.1)
        // One heard the old way (Karaoke scoring) changes nothing.
        tune.notes = [.init(start: 20, end: 200, midi: 50)]
        XCTAssertTrue(store.keepLearned(tune))
        XCTAssertEqual(learned()?.takes?.count, 1)
        // And a scrap heard the better way doesn't replace a whole tune.
        store.clear()
        store.keepLearned(tune)
        tune.hearing = 1
        tune.notes = [.init(start: 20, end: 22, midi: 60)]
        store.keepLearned(tune)
        XCTAssertNil(learned()?.hearing)
        // A whole one with rather less in it does, and the song gets known.
        tune.notes = [.init(start: 20, end: 140, midi: 60)]
        for _ in 0..<KaraokeTune.mostTakes { store.keepLearned(tune) }
        XCTAssertEqual(store.listens(title: "Neon Harbour", artist: "The Lanterns", duration: 300, hearing: 1), KaraokeTune.mostTakes)
        learner.tunesChanged()
        now = song("Neon Harbour", at: 0)
        learner.tick()
        XCTAssertEqual(learner.status, .known)
    }
}
