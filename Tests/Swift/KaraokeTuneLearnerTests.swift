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
    private func play(_ seconds: Double, hz: Double = 392) {
        let rate = 48_000.0
        for _ in 0..<Int(seconds / 0.5) {
            learner.tick()
            if music.listening {
                music.play(KaraokeSongVoiceTests.sung(hz, 0.5, rate: rate), rate: rate, host: host)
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

    func testAGlimpseIsNotKeptAndAPauseEndsNothing() async {
        play(5)
        now?.position = 200
        learner.tick()
        XCTAssertNil(learner.saving, "a skip ends nothing")
        XCTAssertTrue(music.listening)
        now = song("Next Up", at: 0)
        learner.tick()
        await settle()
        XCTAssertEqual(store.learnedCount, 0)
        now?.playing = false
        learner.tick()
        XCTAssertFalse(music.listening, "paused")
        host += 600
        now?.playing = true
        learner.tick()
        XCTAssertTrue(music.listening, "the same listen goes on after the pause")
    }

    /// Skips and rewinds in one play are one listen, with each part of the
    /// song in its place.
    func testOnePlayIsOneListenWithSkipsInIt() async throws {
        let half = (length / 2).rounded()
        now?.position = half
        play(length - half)
        now?.position = 0
        play(half)
        now?.position = 4
        play(4)
        XCTAssertNil(learner.saving)
        now = nil
        learner.tick()
        await settle()
        let tune = try XCTUnwrap(learned())
        XCTAssertEqual(tune.takes?.count, 1)
        let sung = KaraokeScoringTests.song.filter { !$0.words.isEmpty }
        XCTAssertLessThan(tune.notes.first?.start ?? 99, sung[0].end)
        XCTAssertGreaterThan(tune.notes.last?.end ?? 0, half)
        XCTAssertEqual(tune.notes.map(\.start), tune.notes.map(\.start).sorted())
        XCTAssertEqual(tune.median ?? 0, 67, accuracy: 0.1)
    }

    /// The song started over, by the player or by hand, is another listen.
    func testTheSongAgainIsAnotherListen() async {
        now = song("Neon Harbour", at: 0)
        now?.duration = length
        for _ in 0..<2 {
            play(length - 1)
            now?.position = 0
            learner.tick()
            await settle()
        }
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: length)?.takes?.count, 2)
    }

    /// A skip made in the player is noticed up to 2 s late: what came through
    /// meanwhile was told the old place, and isn't kept there.
    func testWhatCameBeforeASkipWasNoticedIsDropped() async throws {
        let half = (length / 2).rounded()
        play(half)
        // Really somewhere else by now, and still thought to be here.
        play(2, hz: 523.25)
        now?.position = half
        play(length - half)
        now = nil
        learner.tick()
        await settle()
        let tune = try XCTUnwrap(learned())
        XCTAssertFalse(tune.notes.isEmpty)
        for note in tune.notes { XCTAssertEqual(note.midi, 67, accuracy: 0.3, "\(note.start)") }
        // The same at a skip to the next song, mid-song.
        store.clear()
        learner.tunesChanged()
        now = song("Neon Harbour", at: 0)
        play(length - 4)
        play(2, hz: 523.25)
        now = song("Next Up", at: 2)
        learner.tick()
        await settle()
        for note in try XCTUnwrap(learned()).notes { XCTAssertEqual(note.midi, 67, accuracy: 0.3, "\(note.start)") }
    }

    /// Four listens to the same part: only the rest is listened to.
    func testOnlyWhatIsMissingIsListenedToAgain() {
        let sung = KaraokeScoringTests.song.filter { !$0.words.isEmpty }
        let middle = sung[sung.count / 2].start - 0.5
        for _ in 0..<KaraokeTune.mostTakes {
            store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 300,
                                          notes: [.init(start: 0.5, end: middle, midi: 67)], heard: [[0, middle]]))
        }
        guard middle > KaraokeTuneLearner.ahead + 1 else { return XCTFail("the song is too short for this: \(middle)") }
        learner.tick()
        XCTAssertEqual(learner.status, .waiting, "not the whole song")
        XCTAssertFalse(music.listening)
        now?.position = middle
        learner.tick()
        XCTAssertEqual(learner.status, .listening)
        XCTAssertTrue(music.listening)
    }

    /// A song learned another way (Apple's isolation, or SCNet through the
    /// strict gate) is learned again the way it is heard now, and replaced
    /// only once that holds more of it.
    func testABetterWayOfHearingStartsOver() async {
        var tune = KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 300,
                               notes: [.init(start: 0, end: 5, midi: 60)], hearing: 1, heard: [[0, length]])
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
        XCTAssertEqual(learned()?.hearing, KaraokeTune.stemHearing)
        XCTAssertEqual(learned()?.takes?.count, 1, "the old listens went")
        XCTAssertNil(learned()?.newer)
        XCTAssertEqual(learned()?.median ?? 0, 67, accuracy: 0.1)
        // One heard an older way (Karaoke scoring) changes nothing.
        tune.hearing = nil
        tune.notes = [.init(start: 0, end: 200, midi: 50)]
        XCTAssertTrue(store.keepLearned(tune))
        XCTAssertEqual(learned()?.takes?.count, 1)
        XCTAssertEqual(learned()?.hearing, KaraokeTune.stemHearing)
        // A scrap heard the new way doesn't replace a whole tune: it waits.
        store.clear()
        store.keepLearned(tune)
        tune.hearing = KaraokeTune.stemHearing
        tune.notes = [.init(start: 20, end: 22, midi: 60)]
        store.keepLearned(tune)
        XCTAssertNil(learned()?.hearing)
        XCTAssertEqual(learned()?.seconds ?? 0, 200, accuracy: 0.05, "the old tune stays")
        XCTAssertEqual(learned()?.newer?.count, 1)
        // Nor does a whole one with rather less in it, however often it is
        // heard; once it has been heard as often as a song is, it is known
        // (the old tune holds more), so a song isn't listened to for ever.
        learner.tunesChanged()
        now = song("Neon Harbour", at: 0)
        learner.tick()
        XCTAssertEqual(learner.status, .listening, "still trying the new way")
        learner.tick()
        now = nil
        learner.tick()
        await settle()
        tune.notes = [.init(start: 0, end: 140, midi: 60)]
        for _ in 0..<KaraokeTune.mostTakes { store.keepLearned(tune) }
        XCTAssertNil(learned()?.hearing)
        XCTAssertGreaterThanOrEqual(learned()?.newer?.count ?? 0, KaraokeTune.mostTakes, "the scrap and the whole ones")
        XCTAssertLessThanOrEqual(learned()?.newer?.count ?? 0, KaraokeTune.mostKept)
        learner.tunesChanged()
        now = song("Neon Harbour", at: 0)
        learner.tick()
        XCTAssertEqual(learner.status, .known)
        // A listen that holds more replaces it, with the new listens kept.
        tune.notes = [.init(start: 0, end: 205, midi: 60)]
        store.keepLearned(tune)
        XCTAssertEqual(learned()?.hearing, KaraokeTune.stemHearing)
        XCTAssertEqual(learned()?.seconds ?? 0, 205, accuracy: 0.05)
        XCTAssertEqual(learned()?.listens.count, KaraokeTune.mostKept)
        XCTAssertNil(learned()?.newer)
    }
}
