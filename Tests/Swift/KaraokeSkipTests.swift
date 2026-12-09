import XCTest
@testable import VersoCustom

/// Skips within a song, and the strip's smoothness (the owner, 3 Dec 2026:
/// "if i skip back a bit of the song, scoring stops working, also scoring
/// is incredibly like choppy").
@MainActor
final class KaraokeSkipTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput
    typealias Point = KaraokeLiveState.Point

    var host = 0.0
    /// Host seconds at song time 0 now: it moves with each skip.
    var zero = 1000.0
    var inputs: [Fake] = []
    var playing: KaraokeNowPlaying?
    let ranking = KaraokeRanking(defaults: nil)
    let song = KaraokeScoringTests.song
    var end: Double { KaraokeSchedule(lines: song).entries.last!.leave + KaraokeSchedule.fadeOut }

    func model() -> KaraokeScoringModel {
        KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "usb")] },
                            makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                            nowPlaying: { [unowned self] in self.playing }, ranking: ranking,
                            hostNow: { [unowned self] in self.host })
    }

    /// The stage tells the model `time`; a skip when it isn't where the
    /// host clock has the song.
    func play(_ model: KaraokeScoringModel, at time: Double, playing: Bool = true) {
        host = max(host + 0.01, zero + time)
        zero = host - time
        if var now = self.playing { now.position = time; self.playing = now }
        model.update(song: "a", lines: song, time: time, playing: playing)
    }

    func sing(from: Double, to: Double, _ singer: KaraokeScoringTests.Singer = .init()) {
        for frame in KaraokeScoringTests.perform(song, singer) where frame.time >= from && frame.time < to {
            inputs.last?.onFrame?(KaraokeInputFrame(hostTime: frame.time + zero,
                                                    reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
    }

    func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }

    /// Runs the main loop until `done`, up to `limit` seconds: a slow CI
    /// runner can take longer than `settle` to deliver the strip.
    func settle(until done: () -> Bool, limit: TimeInterval = 3) {
        let end = Date().addingTimeInterval(limit)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    // MARK: Skipping back

    func testASkipBackAfterTheLastLineOpensTheMicsAgainAndReplacesTheScore() throws {
        playing = KaraokeNowPlaying(title: "City Lights", artist: "Band", duration: end + 30, position: 0)
        let model = model()
        play(model, at: 0.5)
        sing(from: 0, to: end, .init(silent: true))
        sing(from: 0, to: end / 2)
        model.drain()
        play(model, at: end + 0.1)
        XCTAssertFalse(try XCTUnwrap(inputs.last).isRunning)
        let first = model.rankedEntry
        // Back into the song: listening again, the score and the card gone.
        let back = end - 6
        play(model, at: back)
        XCTAssertEqual(model.status, .listening)
        XCTAssertTrue(try XCTUnwrap(inputs.last).isRunning)
        XCTAssertNil(model.result)
        XCTAssertNil(model.cardStart)
        sing(from: back, to: end)
        model.drain()
        settle(until: { model.live.time > back && model.live.first.trail.contains { $0.midi != nil } })
        XCTAssertGreaterThan(model.live.time, back, "the strip moves again")
        XCTAssertTrue(model.live.first.trail.contains { $0.midi != nil })
        play(model, at: end + 0.1)
        XCTAssertNotNil(model.result)
        let second = try XCTUnwrap(model.rankedEntry)
        XCTAssertEqual(ranking.entries, [second], "one score a play")
        XCTAssertNotEqual(second.id, first?.id)
    }

    func testASmallStepBackAfterTheEndIsNoSkip() {
        playing = KaraokeNowPlaying(title: "City Lights", artist: "Band", duration: end + 30, position: 0)
        let model = model()
        play(model, at: 0.5)
        sing(from: 0, to: end)
        model.drain()
        play(model, at: end + 0.1)
        let entry = model.rankedEntry
        XCTAssertNotNil(entry)
        // The player's clock put right by less than a second, and playing
        // on after the pause at the end.
        play(model, at: end - 0.4)
        play(model, at: end + 0.2)
        XCTAssertEqual(model.rankedEntry, entry)
        // Paused, dragged about: nothing until it plays.
        play(model, at: end - 8, playing: false)
        XCTAssertEqual(model.rankedEntry, entry)
        play(model, at: end - 8)
        XCTAssertNil(model.rankedEntry)
        XCTAssertEqual(ranking.entries, [entry], "the first score stands until there is a new one")
    }

    func testASkipBackMidSongGoesOnListening() throws {
        let model = model()
        play(model, at: 0.5)
        sing(from: 0, to: 9)
        play(model, at: 9)
        play(model, at: 5)
        sing(from: 5, to: 7)
        model.drain()
        settle()
        XCTAssertEqual(inputs.count, 1)
        XCTAssertTrue(inputs[0].isRunning)
        XCTAssertEqual(model.live.time, 7, accuracy: 0.05)
        let times = model.live.first.trail.map(\.time)
        XCTAssertEqual(times, times.sorted())
        XCTAssertLessThanOrEqual(try XCTUnwrap(times.last), 7)
    }

    /// The whole way to the strip: after a skip back mid-song it is up at
    /// full strength and the voice being sung now is on it, twice over.
    func testTheStripGoesOnAfterSkipsBackMidSong() throws {
        let model = model()
        let stage = KaraokeScoreStage(), night = KaraokeNight()
        func show(_ time: Double) -> KaraokeStripState? {
            stage.feed(.init(song: "a", lines: song, time: time, playing: true, wall: host, cardStart: model.cardStart,
                             result: model.result, entry: model.rankedEntry, entries: ranking.entries, board: model.live),
                       night: night)
            return stage.frame(board: model.live, time: time, wall: host, listening: model.status == .listening, reduced: false).strip
        }
        play(model, at: 0.5)
        sing(from: 0, to: 9)
        play(model, at: 9)
        for (back, until) in [(5.0, 8.0), (3.0, 6.0)] {
            // The player stops for a moment around a seek, and goes on.
            play(model, at: back, playing: false)
            play(model, at: back)
            XCTAssertEqual(model.status, .listening)
            sing(from: back, to: until)
            model.drain()
            settle()
            play(model, at: until)
            let strip = try XCTUnwrap(show(until))
            XCTAssertEqual(strip.opacity, 1, accuracy: 0.01)
            XCTAssertEqual(strip.board.time, until, accuracy: 0.05)
            let sung = strip.board.first.trail.filter { $0.time > back && $0.midi != nil }
            XCTAssertGreaterThan(sung.count, 50, "the voice since the skip to \(back)")
            XCTAssertNil(model.result)
        }
    }

    /// The part sung again counts, once; the rest of the first time still does.
    func testThePartSungAgainTakesThePlaceOfTheFirst() throws {
        let good = KaraokeScoringTests.perform(song, .init())
        let once = KaraokeScorer(lines: song)
        for frame in good { once.add(frame) }
        let whole = once.score()
        for (back, until) in [(6.0, 9.0), (8.7, 9.0)] {
            let scorer = KaraokeScorer(lines: song)
            // All of it sung, but `back`...`until` silent the first time.
            for frame in good { scorer.add(frame.time >= back && frame.time < until ? KaraokeFrame(time: frame.time, hz: nil, rms: 0) : frame) }
            for frame in good where frame.time >= back && frame.time < until { scorer.add(frame) }
            let score = scorer.score()
            XCTAssertEqual(score.total, whole.total, "\(back)")
            XCTAssertEqual(score.details.voicedShare, whole.details.voicedShare, accuracy: 0.01)
            let times = scorer.frames.map(\.time)
            XCTAssertEqual(times, times.sorted())
            XCTAssertEqual(Set(times).count, times.count)
        }
    }

    func testSkippingAheadOverAPartSungBeforeKeepsIt() {
        let good = KaraokeScoringTests.perform(song, .init())
        let scorer = KaraokeScorer(lines: song)
        for frame in good where frame.time < 10 { scorer.add(frame) }
        for frame in good where frame.time >= 4 && frame.time < 5 { scorer.add(frame) }
        for frame in good where frame.time >= 8 { scorer.add(frame) }
        XCTAssertEqual(scorer.frames.count, good.count)
        let times = scorer.frames.map(\.time)
        XCTAssertEqual(times, times.sorted())
        // The strip never draws a line across the skip.
        let trail = scorer.live.trail
        for (a, b) in zip(trail, trail.dropFirst()) where b.time - a.time > 0.3 {
            XCTAssertTrue(a.midi == nil || b.midi == nil)
        }
    }

    func testWhatWasHeardAgainReplacesWhatWasHeardFirst() {
        let heard = [1.0, 2, 3, 4, 5, 2.5, 3.5, 4.2]
        XCTAssertEqual(KaraokeHarmonyFeed.latest(heard) { $0 }, [1, 2, 2.5, 3.5, 4.2, 5])
        XCTAssertEqual(KaraokeHarmonyFeed.latest([1.0, 2, 3]) { $0 }, [1, 2, 3])
    }

    func testTheCardsTimeStartsOverAfterASkipBack() {
        var clock = KaraokeInterludeClock()
        clock.update(song: "a", playing: true, wall: 0)
        clock.update(song: "a", playing: false, wall: 10)
        clock.update(song: "a", playing: true, wall: 40)
        XCTAssertEqual(clock.held(at: 41), 30)
        clock.restartHold()
        XCTAssertEqual(clock.held(at: 45), 0)
    }

    // MARK: Choppiness

    /// Frames a few ms early or late, as a busy main thread makes them, don't
    /// shake the mic's times; a seek is followed at once.
    func testTheSongClockEasesJitterAndFollowsASeek() throws {
        let clock = KaraokeSongClock()
        var last = -Double.infinity, worst = 0.0
        for k in 0..<300 {
            let host = 100 + Double(k) / 60
            let late = k % 7 == 0 ? 0.06 : k % 3 == 0 ? 0.01 : 0
            clock.set(song: Double(k) / 60 - late, host: host, playing: true)
            let now = try XCTUnwrap(clock.songTime(atHost: host + 0.001))
            XCTAssertGreaterThan(now, last, "never back")
            if k > 60 { worst = max(worst, abs(now - last - 1.0 / 60)) }
            last = now
        }
        XCTAssertLessThan(worst, 0.008, "against 60 ms taken as they come")
        clock.set(song: 2, host: 106, playing: true)
        XCTAssertEqual(try XCTUnwrap(clock.songTime(atHost: 106)), 2, accuracy: 1e-9)
        clock.set(song: 2.1, host: 107, playing: false)
        XCTAssertNil(clock.songTime(atHost: 107))
        clock.set(song: 2.2, host: 110, playing: true)
        XCTAssertEqual(try XCTUnwrap(clock.songTime(atHost: 110)), 2.2, accuracy: 1e-9, "from a pause: as told")
    }

    /// The owner's strip blanked a note whose pitch was lost for a frame
    /// every 60 ms: every piece was under the shortest stretch drawn.
    func testANoteFullOfPinholesIsOneNote() {
        let trail = (0..<100).map { Point(time: Double($0) / 100, cents: nil, midi: $0 % 6 == 5 ? nil : 60) }
        XCTAssertTrue(KaraokeSteadyTrail.steady(trail).allSatisfy { $0.midi != nil })
        XCTAssertEqual(KaraokeHeldNotes.bars(KaraokeSteadyTrail.steady(trail)).count, 1)
    }

    func testRestsAndLeapsStayOpenAndBlipsStillGo() {
        func midi(_ k: Int) -> Double? {
            switch k { case 0..<30: return 60; case 30..<45: return nil; case 45..<75: return 60
            case 75..<78: return 72; case 78..<110: return 60; case 110..<114: return nil; default: return 67 }
        }
        let steady = KaraokeSteadyTrail.steady((0..<150).map { Point(time: Double($0) / 100, cents: nil, midi: midi($0)) })
        XCTAssertTrue(steady[30..<45].allSatisfy { $0.midi == nil }, "a rest of 0.15 s")
        XCTAssertTrue(steady[75..<78].allSatisfy { $0.midi == 60 }, "a slip of 30 ms, bridged over")
        XCTAssertTrue(steady[110..<114].allSatisfy { $0.midi == nil }, "a leap to another note")
    }

    /// Batches of a tenth of a second: once the lag has settled, what is
    /// drawn grows every frame by the time that passed.
    func testTheLineGrowsSmoothlyThoughTheMicComesInBatches() throws {
        var lag = KaraokeVoiceLag()
        var newest = 0.0, shown: [Double] = []
        for k in 0..<600 {
            let now = 1 + Double(k) / 60
            let due = ((now - 0.03) * 10).rounded(.down) / 10
            if due > newest + 1e-9 {
                lag.add(now - newest)
                newest = due
            }
            let trail = (0...Int((newest * 100).rounded())).map { Point(time: Double($0) / 100, cents: nil, midi: 60) }
            if k > 120 { shown.append(try XCTUnwrap(KaraokeSteadyTrail.cut(trail, at: now - lag.value).last).time) }
        }
        let steps = zip(shown.dropFirst(), shown).map { $0 - $1 }
        XCTAssertLessThan(steps.max()!, 0.022)
        XCTAssertGreaterThan(steps.min()!, 0.011)
        XCTAssertLessThan(lag.value, 0.22)
    }

    /// The window's steps come ten a second; drawn behind now it glides, and
    /// a new aim never makes it hop.
    func testTheWindowGlidesThoughItsStepsComeInBatches() {
        var follow = KaraokeViewFollow(), newest = 0.0, shown: [Double] = []
        for k in 0..<600 {
            let now = 1 + Double(k) / 60, due = ((now - 0.03) * 10).rounded(.down) / 10
            if due > newest + 1e-9 {
                // A voice ten semitones up at 3 s, and down at 6.
                let midi = due < 3 ? 60.0 : due < 6 ? 70 : 57
                follow.step([.init(id: "a", index: 0, median: midi, head: midi)], dt: newest > 0 ? due - newest : 0)
                follow.mark(due)
                newest = due
            }
            shown.append(follow.centre(at: now - 0.16))
        }
        let steps = zip(shown.dropFirst(), shown).map { $0 - $1 }
        // The fastest a glide of 13 semitones goes at `tau`, a frame.
        XCTAssertLessThan(steps.map(abs).max()!, 13 / KaraokeViewFollow.tau / 60 * 1.05)
        var turns = 0
        for (a, b) in zip(steps, steps.dropFirst()) where a * b < -1e-9 { turns += 1 }
        XCTAssertLessThanOrEqual(turns, 1, "up, then down; never back and forth")
        follow.mark(2)
        XCTAssertEqual(follow.marks.map(\.time), [2], "a skip back forgets what came after")
    }

    func testTheLagIgnoresSeeksAndKeepsWithinBounds() {
        var lag = KaraokeVoiceLag()
        lag.add(5); lag.add(-1); lag.add(.nan)
        XCTAssertEqual(lag, KaraokeVoiceLag())
        for _ in 0..<200 { lag.add(0.59) }
        XCTAssertLessThanOrEqual(lag.value, KaraokeVoiceLag.most)
        for _ in 0..<900 { lag.add(0.001) }
        XCTAssertEqual(lag.value, KaraokeVoiceLag.least, accuracy: 0.001)
    }

    /// A voice being followed is kept through frames too unclear to start
    /// one, never started by them, and let go after a while.
    func testAVoiceIsHeldThroughUnclearFrames() {
        func frame(_ d: Double, _ hz: Double = 220) -> KaraokePitchReading {
            KaraokePitchReading(hz: d < KaraokePitch.threshold ? hz : nil, clarity: 1 - d, rms: 0.1,
                                candidates: [KaraokePitchCandidate(hz: hz, aperiodicity: d)])
        }
        var path = KaraokePitchPath()
        XCTAssertNil(path.push(frame(0.2)), "not started by an unclear frame")
        XCTAssertNotNil(path.push(frame(0.05)))
        for _ in 0..<KaraokePitchPath.holdFrames { XCTAssertNotNil(path.push(frame(0.25))) }
        XCTAssertNil(path.push(frame(0.25)), "only so long")
        path.reset()
        _ = path.push(frame(0.05))
        XCTAssertNil(path.push(frame(0.25, 330)), "not another note")
        path.reset()
        _ = path.push(frame(0.05))
        XCTAssertNil(path.push(frame(0.4)), "not noise")
    }
}
