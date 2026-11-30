import XCTest
@testable import VersoCustom

/// The scoring model with several picked mics, driven with fake inputs, a
/// fake host clock and a fake player: gating, one session per pick, the
/// live board, the one score, the ranking, and the song's end.
@MainActor
final class KaraokeMultiMicModelTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput

    var host = 0.0
    var enabled = true
    var picks = [KaraokeMicPick(uid: "usb", name: "Lead"), KaraokeMicPick(uid: "interface", channel: 1)]
    var inputs: [String: [Fake]] = [:]
    var failing: Set<String> = []
    var playing: KaraokeNowPlaying?
    var ranking = KaraokeRanking(defaults: nil)

    func model() -> KaraokeScoringModel {
        KaraokeScoringModel(enabled: { [unowned self] in self.enabled }, picks: { [unowned self] in self.picks },
                            makeInput: { [unowned self] pick in
                                let input = Fake()
                                if self.failing.contains(pick.id) {
                                    input.startError = KaraokeMicrophoneError(message: "The microphone isn't connected.")
                                }
                                self.inputs[pick.id, default: []].append(input)
                                return input
                            },
                            nowPlaying: { [unowned self] in self.playing },
                            ranking: ranking,
                            hostNow: { [unowned self] in self.host })
    }

    func play(_ model: KaraokeScoringModel, at time: Double, playing: Bool = true, song: String = "a") {
        host = time + 1000
        if var now = self.playing { now.position = time; self.playing = now }
        model.update(song: song, lines: KaraokeScoringTests.song, time: time, playing: playing)
    }

    func input(_ id: String) throws -> Fake { try XCTUnwrap(inputs[id]?.last, id) }

    /// The whole song sung (or not) into `input`.
    func sing(_ input: Fake, _ singer: KaraokeScoringTests.Singer = .init()) {
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, singer) {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
    }

    /// Lets the sessions' live updates reach the model.
    func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    var cardStart: Double {
        KaraokeSchedule(lines: KaraokeScoringTests.song).entries.last!.leave + KaraokeSchedule.fadeOut
    }

    // MARK: Gating

    func testNothingListensUntilAMicIsPicked() {
        picks = []
        let model = model()
        play(model, at: 3)
        XCTAssertTrue(inputs.isEmpty)
        XCTAssertEqual(model.status, .noMicrophone)
        XCTAssertEqual(model.status.caption, "Pick at least one microphone to start scoring")
        picks = [KaraokeMicPick(uid: "usb")]
        model.refresh()
        XCTAssertEqual(model.status, .listening)
        XCTAssertTrue(try input("usb").isRunning)
        picks = []
        model.refresh()
        XCTAssertFalse(try input("usb").isRunning, "the last pick removed closes it")
        XCTAssertEqual(model.status, .noMicrophone)
        enabled = false
        model.refresh()
        XCTAssertEqual(model.status, .off)
    }

    func testEachPickHasItsOwnSessionAndMacOSIsAskedOnce() throws {
        let model = model()
        play(model, at: 1, playing: false)
        XCTAssertTrue(inputs.isEmpty, "paused: nothing opened")
        play(model, at: 1)
        let usb = try input("usb"), second = try input("interface#1")
        XCTAssertEqual(usb.startedWith, picks[0])
        XCTAssertEqual(second.startedWith, picks[1])
        XCTAssertTrue(usb.isRunning && second.isRunning)
        XCTAssertEqual(usb.asked + second.asked, 1, "one permission covers every device")
        XCTAssertEqual(model.status, .listening)
        play(model, at: 2, playing: false)
        XCTAssertFalse(usb.isRunning || second.isRunning, "pausing closes every mic")
        play(model, at: 2)
        XCTAssertTrue(usb.isRunning && second.isRunning)
        XCTAssertEqual(inputs.values.map(\.count), [1, 1], "the same song keeps its sessions")
    }

    func testARenameKeepsTheSessionAndAnAddedPickJoins() throws {
        let model = model()
        play(model, at: 3)
        picks[1].name = "Alto"
        play(model, at: 3.1)
        XCTAssertEqual(inputs["interface#1"]?.count, 1, "renamed: the same session")
        XCTAssertTrue(try input("interface#1").isRunning)
        XCTAssertEqual(model.live.mics.map(\.name), ["Lead", "Alto"])
        picks.append(KaraokeMicPick(uid: "interface", channel: 2))
        play(model, at: 3.2)
        XCTAssertTrue(try input("interface#2").isRunning, "an added pick opens at once")
        XCTAssertEqual(model.live.mics.map(\.name), ["Lead", "Alto", "Mic 3"])
        XCTAssertEqual(model.live.mics.map(\.index), [0, 1, 2])
        picks.remove(at: 0)
        play(model, at: 3.3)
        XCTAssertFalse(try input("usb").isRunning, "a removed pick closes")
        XCTAssertEqual(model.live.mics.map(\.id), ["interface#1", "interface#2"])
    }

    func testAMicThatFailsLeavesTheOthersListening() throws {
        failing = ["interface#1"]
        let model = model()
        play(model, at: 3)
        XCTAssertTrue(try input("usb").isRunning)
        XCTAssertEqual(model.status, .listening)
        XCTAssertNil(model.live.mics[0].failure)
        XCTAssertEqual(model.live.mics[1].failure, "Mic 2: The microphone isn't connected.")
        failing = ["usb", "interface#1"]
        play(model, at: 0.5, song: "b")
        if case .failed(let message) = model.status { XCTAssertEqual(message, "Lead: The microphone isn't connected.") }
        else { XCTFail("\(model.status)") }
    }

    func testAMicThatStopsIsReopenedOnItsOwn() throws {
        let model = model()
        play(model, at: 3)
        let usb = try input("usb"), second = try input("interface#1")
        usb.stop()   // unplugged
        play(model, at: 3.1)
        XCTAssertTrue(usb.isRunning, "reopened")
        XCTAssertTrue(second.isRunning)
        for attempt in 2...(KaraokeScoringModel.maximumRestarts + 1) {
            usb.stop()
            play(model, at: 3 + Double(attempt) * 0.1)
        }
        XCTAssertFalse(usb.isRunning, "given up after \(KaraokeScoringModel.maximumRestarts) restarts")
        XCTAssertTrue(second.isRunning, "the other mic carries on")
        XCTAssertEqual(model.status, .listening)
        XCTAssertNotNil(model.live.mics[0].failure)
    }

    // MARK: Live

    func testEveryMicIsPublishedTogetherOnOneWindow() throws {
        let model = model()
        play(model, at: 0.5)
        var published = 0
        let watch = model.$live.dropFirst().sink { _ in published += 1 }
        defer { watch.cancel() }
        // Lead sings the melody; Mic 2 the same an octave up, for 5 s.
        let lead = KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()).filter { $0.time < 5 }
        for frame in lead {
            try input("usb").onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                                        reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
            try input("interface#1").onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                                                reading: KaraokePitchReading(hz: frame.hz.map { $0 * 2 },
                                                                                             clarity: 1, rms: frame.rms)))
        }
        for id in ["usb", "interface#1"] { _ = try input(id) }
        settle()
        let board = model.live
        XCTAssertEqual(board.mics.count, 2)
        let low = board.mics[0].state.trail.compactMap(\.midi), high = board.mics[1].state.trail.compactMap(\.midi)
        XCTAssertFalse(low.isEmpty)
        XCTAssertFalse(high.isEmpty)
        XCTAssertEqual((high.max() ?? 0) - (low.max() ?? 0), 12, accuracy: 0.5, "Mic 2 an octave up, in absolute notes")
        XCTAssertTrue(board.view.started)
        // Both voices inside the 30-semitone window, which sits between them.
        let lastLow = try XCTUnwrap(board.mics[0].state.trail.last { $0.midi != nil }?.midi)
        let lastHigh = try XCTUnwrap(board.mics[1].state.trail.last { $0.midi != nil }?.midi)
        XCTAssertGreaterThanOrEqual(lastLow, board.view.low)
        XCTAssertLessThanOrEqual(lastHigh, board.view.high)
        XCTAssertEqual(board.view.chevrons, [])
        // Two sessions each sending ~33 updates a second: the board still
        // goes out at most once per publishInterval, as one mic's would.
        XCTAssertGreaterThan(published, 0)
        XCTAssertLessThanOrEqual(published, 4, "5 s of two mics delivered at once, then 0.1 s: a handful of publishes")
    }

    // MARK: The one score and the ranking

    func testTheSongScoresTheMeanOfTheMicsThatSangAndIsRanked() throws {
        picks.append(KaraokeMicPick(uid: "idle"))
        playing = KaraokeNowPlaying(title: "City Lights", artist: "Band", duration: 240, position: 0)
        let model = model()
        play(model, at: 0.5)
        sing(try input("usb"))
        sing(try input("interface#1"), .init(offset: 0.15, jitter: 0.2, seed: 3))
        sing(try input("idle"), .init(silent: true))
        play(model, at: cardStart + 0.1)
        let result = try XCTUnwrap(model.result)
        XCTAssertEqual(result.mics.count, 3)
        XCTAssertEqual(result.singers.map(\.id), ["usb", "interface#1"], "the idle mic didn't sing")
        let totals = result.singers.map(\.score.total)
        XCTAssertEqual(result.total, KaraokeSongResult.combined(totals))
        XCTAssertEqual(result.who, "Lead & Mic 2")
        for id in ["usb", "interface#1", "idle"] { XCTAssertFalse(try input(id).isRunning) }
        let entry = try XCTUnwrap(model.rankedEntry)
        XCTAssertEqual(ranking.entries, [entry])
        XCTAssertEqual(entry.score, result.total)
        XCTAssertEqual(entry.title, "City Lights")
        XCTAssertEqual(entry.artist, "Band")
        XCTAssertEqual(entry.singers, ["Lead", "Mic 2"])
        XCTAssertEqual(ranking.rank(of: entry.id), 1)
        play(model, at: cardStart + 1)
        XCTAssertEqual(ranking.entries.count, 1, "once")
    }

    func testNobodySangNoCardNoRanking() throws {
        let model = model()
        play(model, at: 0.5)
        sing(try input("usb"), .init(silent: true))
        play(model, at: cardStart + 0.1)
        XCTAssertNil(model.result)
        XCTAssertNil(model.rankedEntry)
        XCTAssertEqual(ranking.entries, [])
    }

    // MARK: The song's end (Karaoke pauses before it; the track no longer changes)

    /// The owner, 1 Dec 2026: the card comes in "at the pause", not as the
    /// last line goes. The mics still close and the song is scored then.
    func testTheCardComesInAtThePauseAndTheMicsCloseAfterTheLastLine() throws {
        let duration = cardStart + 40
        playing = KaraokeNowPlaying(title: "Long Outro", artist: "Band", duration: duration, position: 0)
        picks = [KaraokeMicPick(uid: "usb")]
        let model = model()
        play(model, at: 0.5)
        sing(try input("usb"))
        model.drain()
        // The last line gone: scored, ranked, mics closed, but no card in the outro.
        play(model, at: cardStart + 0.1)
        XCTAssertNotNil(model.result)
        XCTAssertFalse(try input("usb").isRunning, "the mics close after the last line")
        XCTAssertEqual(ranking.entries.count, 1)
        XCTAssertNil(model.cardStart, "no card while the outro plays")
        play(model, at: duration - 5)
        XCTAssertNil(model.cardStart)
        // Karaoke's pause at the end: the card is in.
        let stop = duration - KaraokeSongEndRule.lead
        play(model, at: stop, playing: false)
        model.songReachedEnd()
        let card = try XCTUnwrap(model.cardStart)
        XCTAssertEqual(card, stop - KaraokeScoringModel.endCardSettle, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: stop, cardStart: card, hasResult: true), 1)
        XCTAssertEqual(ranking.entries.count, 1, "still once")
    }

    /// When the pause lands after the track has moved on, the card is still
    /// in by the song's last moments (the stage keeps it over the next song).
    func testTheCardIsInByTheEndEvenWhenThePauseNeverComes() throws {
        let duration = cardStart + 40
        playing = KaraokeNowPlaying(title: "Long Outro", artist: "Band", duration: duration, position: 0)
        picks = [KaraokeMicPick(uid: "usb")]
        let model = model()
        play(model, at: 0.5)
        sing(try input("usb"))
        model.drain()
        play(model, at: cardStart + 0.1)
        play(model, at: duration - 3)
        XCTAssertNil(model.cardStart, "not yet")
        let due = duration - KaraokeSongEndRule.lead - KaraokeScoringModel.endCardSettle + 0.05
        play(model, at: due)
        XCTAssertEqual(try XCTUnwrap(model.cardStart), due, accuracy: 1e-9, "in where the pause would have put it")
        XCTAssertEqual(ranking.entries.count, 1)
    }

    func testASongKaraokeWontPauseGetsItsCardAsTheLastLineGoes() throws {
        for now in [KaraokeNowPlaying(title: "Radio", artist: "", duration: 0, position: 0, isStream: true),
                    KaraokeNowPlaying(title: "Jingle", artist: "", duration: 20, position: 0), nil] {
            playing = now
            picks = [KaraokeMicPick(uid: "usb")]
            let model = model()
            play(model, at: 0.5)
            sing(try input("usb"))
            model.drain()
            play(model, at: cardStart + 0.1)
            XCTAssertEqual(try XCTUnwrap(model.cardStart, "\(String(describing: now))"), cardStart, accuracy: 1e-9)
        }
    }

    func testASongThatStopsAtItsEndBeforeTheCardStillGetsItOnce() throws {
        // The song ends half a second before the card would come in.
        let duration = cardStart - 0.5
        XCTAssertGreaterThanOrEqual(duration, KaraokeSongEndRule.shortest)
        playing = KaraokeNowPlaying(title: "Late Ending", artist: "Band", duration: duration, position: 0)
        picks = [KaraokeMicPick(uid: "usb")]
        let model = model()
        play(model, at: 0.5)
        sing(try input("usb"))
        model.drain()
        play(model, at: duration - 1.5)
        XCTAssertNil(model.result, "not yet")
        // Karaoke's pause, 0.75 s before the end: song time stops here.
        let stop = duration - KaraokeSongEndRule.lead
        play(model, at: stop, playing: false)
        let result = try XCTUnwrap(model.result)
        XCTAssertGreaterThanOrEqual(result.total, 85)
        XCTAssertFalse(try input("usb").isRunning)
        let card = try XCTUnwrap(model.cardStart)
        XCTAssertEqual(card, stop - KaraokeScoringModel.endCardSettle, accuracy: 1e-9)
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: stop, cardStart: card, hasResult: true), 1,
                       "the card is in while the song stands at its end")
        XCTAssertEqual(ranking.entries.count, 1)
        // Still paused, the pause's own signal, then play goes on past the
        // old card time: still one.
        play(model, at: stop, playing: false)
        model.songReachedEnd()
        play(model, at: stop + 0.3)
        play(model, at: cardStart + 0.2)
        XCTAssertEqual(ranking.entries.count, 1, "exactly once per play-through")
        // Played again from the start: a new play-through, a new score.
        play(model, at: 0.2)
        XCTAssertNil(model.result)
        sing(try input("usb"))
        model.drain()
        play(model, at: stop, playing: false)
        XCTAssertNotNil(model.result)
        XCTAssertEqual(ranking.entries.count, 2)
    }

    func testThePauseAtTheEndFinishesWhateverTheLyricOffset() throws {
        // A lyric offset of −0.5 s: lyric time is behind the player, and the
        // player's position is the one compared with the duration.
        let duration = cardStart + 0.2
        playing = KaraokeNowPlaying(title: "Offset", artist: "", duration: duration, position: 0)
        picks = [KaraokeMicPick(uid: "usb")]
        let model = model()
        play(model, at: 0.5)
        sing(try input("usb"))
        model.drain()
        host = 2000
        playing?.position = duration - 0.75
        model.update(song: "a", lines: KaraokeScoringTests.song, time: duration - 1.25, playing: false)
        XCTAssertNotNil(model.result, "the player is 0.75 s from its end")
        XCTAssertEqual(ranking.entries.count, 1)
        // And with no player position at all, Karaoke's pause signal does it.
        playing = nil
        play(model, at: 0.2, song: "b")
        sing(try input("usb"))
        model.drain()
        play(model, at: duration - 1.25, playing: false, song: "b")
        XCTAssertNil(model.result)
        model.songReachedEnd()
        XCTAssertNotNil(model.result)
        model.songReachedEnd()
        XCTAssertEqual(ranking.entries.count, 2)
    }

    func testStreamsAndUnknownLengthsNeverEndEarly() throws {
        picks = [KaraokeMicPick(uid: "usb")]
        playing = KaraokeNowPlaying(title: "Radio", artist: "", duration: 0, position: 0, isStream: true)
        let model = model()
        play(model, at: 0.5)
        XCTAssertTrue(try input("usb").isRunning)
        XCTAssertNil(model.result)
        playing = KaraokeNowPlaying(title: "Jingle", artist: "", duration: 12, position: 0)
        play(model, at: 11.5)
        XCTAssertTrue(try input("usb").isRunning, "a track too short for Karaoke's pause")
        // A new song while the player still reports the last one's end
        // position: lyric time is at the start, so it doesn't end.
        playing = KaraokeNowPlaying(title: "Next", artist: "", duration: 200, position: 0)
        play(model, at: 0.5, song: "next")
        playing?.position = 239.5
        model.update(song: "next", lines: KaraokeScoringTests.song, time: 0.6, playing: true)
        XCTAssertNil(model.result)
        XCTAssertTrue(try input("usb").isRunning, "still listening")
        XCTAssertFalse(KaraokeScoringModel.atEnd(.init(title: "", artist: "", duration: 240, position: .nan)))
        XCTAssertTrue(KaraokeScoringModel.atEnd(.init(title: "", artist: "", duration: 240, position: 239.1)))
        XCTAssertFalse(KaraokeScoringModel.atEnd(.init(title: "", artist: "", duration: 240, position: 238.9)))
    }
}
