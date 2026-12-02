import XCTest
@testable import VersoCustom

/// Karaoke scoring, round 3: picks, the shared note window, the song's one
/// score and the 30-day ranking. Pure values and a store on its own
/// UserDefaults suite: no microphone, no real preferences.
final class KaraokeMicsTests: XCTestCase {
    // MARK: Picks

    func testPickIdentityAndNames() {
        let whole = KaraokeMicPick(uid: "usb-mic")
        let input2 = KaraokeMicPick(uid: "scarlett", channel: 1, name: "Alto")
        XCTAssertEqual(whole.id, "usb-mic")
        XCTAssertEqual(input2.id, "scarlett#1")
        var renamed = input2
        renamed.name = "Bass"
        XCTAssertEqual(renamed.id, input2.id, "a rename keeps the id")
        XCTAssertEqual(whole.displayName(index: 0), "Mic 1")
        XCTAssertEqual(input2.displayName(index: 1), "Alto")
        XCTAssertEqual(KaraokeMicPick(uid: "x", name: "   ").displayName(index: 2), "Mic 3", "blank falls back")
        XCTAssertEqual(KaraokeMicPick.colourIndex(index: 5, paletteCount: 4), 1)
        XCTAssertEqual(KaraokeMicPick.unique([whole, input2, KaraokeMicPick(uid: "usb-mic", name: "dup")]), [whole, input2])
    }

    func testPickCodesAsJSON() throws {
        let picks = [KaraokeMicPick(uid: "a"), KaraokeMicPick(uid: "b", channel: 3, name: "Lead")]
        let data = try JSONEncoder().encode(picks)
        XCTAssertEqual(try JSONDecoder().decode([KaraokeMicPick].self, from: data), picks)
    }

    // MARK: MIDI

    func testMIDI() {
        XCTAssertEqual(KaraokePitch.midi(440), 69, accuracy: 1e-12)
        XCTAssertEqual(KaraokePitch.midi(261.6256), 60, accuracy: 1e-4)
        XCTAssertEqual(KaraokePitch.midi(880), 81, accuracy: 1e-12)
        XCTAssertEqual(KaraokePitch.hz(midi: 57), 220, accuracy: 1e-9)
    }

    func testTrailCarriesAbsoluteMIDI() throws {
        let scorer = KaraokeScorer(lines: KaraokeScoringTests.song)
        scorer.add(KaraokeFrame(time: 1, hz: 220, rms: 0.1))
        scorer.add(KaraokeFrame(time: 1.01, hz: nil, rms: 0.0005))
        scorer.add(KaraokeFrame(time: 1.02, hz: 440, rms: 0.1))
        let trail = scorer.live.trail
        XCTAssertEqual(try XCTUnwrap(trail[0].midi), 57, accuracy: 1e-9)
        XCTAssertNil(trail[1].midi)
        XCTAssertEqual(try XCTUnwrap(trail[2].midi), 69, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(scorer.live.midi), 69, accuracy: 1e-9)
    }

    // MARK: The shared window

    /// A live state singing `notes` (MIDI), one every 10 ms up to `until`.
    static func state(_ note: (Double) -> Double?, from: Double = 0, until: Double) -> KaraokeLiveState {
        var state = KaraokeLiveState()
        var t = from
        while t <= until + 1e-9 {
            let midi = note(t)
            state.trail.append(.init(time: t, cents: midi.map { $0 * 100 }, midi: midi))
            t += 0.01
        }
        state.time = until
        state.midi = state.trail.last?.midi
        return state
    }

    func testVoiceIsTheLastSecondAndAHalf() throws {
        // Two seconds: 1 s on C4, then 1 s on G4. The median of the last
        // 1.5 s is G4 (100 of 151 frames); the head is G4.
        let state = Self.state({ $0 < 1 ? 60 : 67 }, until: 2)
        let voice = try XCTUnwrap(KaraokeViewFollow.voice(id: "a", index: 0, state: state, now: 2))
        XCTAssertEqual(voice.median, 67)
        XCTAssertEqual(voice.head, 67)
        // Silent for 1.5 s: left out.
        let silent = Self.state({ $0 < 0.4 ? 60 : nil }, until: 2)
        XCTAssertNil(KaraokeViewFollow.voice(id: "b", index: 1, state: silent, now: 2))
    }

    func testStartsOnDSharp4AndSnapsToTheFirstTarget() {
        var follow = KaraokeViewFollow()
        XCTAssertEqual(follow.centre, 63)
        follow.step([], dt: 0.1)
        XCTAssertEqual(follow.centre, 63, "nobody singing: it stays")
        XCTAssertFalse(follow.started)
        follow.step([.init(id: "a", index: 0, median: 50, head: 50)], dt: 0.01)
        XCTAssertEqual(follow.centre, 50, "the first target is taken at once")
        XCTAssertEqual(follow.low, 35)
        XCTAssertEqual(follow.high, 65)
    }

    func testEasesWithTauAndFasterNearAnEdge() {
        var follow = KaraokeViewFollow()
        follow.step([.init(id: "a", index: 0, median: 60, head: 60)], dt: 0)
        // Target 64, head well inside: τ = 0.3, so dt = 0.3 goes 63 %.
        follow.step([.init(id: "a", index: 0, median: 64, head: 64)], dt: 0.3)
        XCTAssertEqual(follow.centre, 60 + 4 * (1 - exp(-1)), accuracy: 1e-9)
        // A leap of an octave and a half: the head is past the top edge, so
        // τ = 0.12; the clamp keeps the head 3 inside.
        var leap = KaraokeViewFollow()
        leap.step([.init(id: "a", index: 0, median: 60, head: 60)], dt: 0)
        let voices = [KaraokeViewFollow.Voice(id: "a", index: 0, median: 62, head: 78)]
        XCTAssertTrue(KaraokeViewFollow.isFast(voices, centre: 60, fits: true))
        let aim = KaraokeViewFollow.target(voices)!
        XCTAssertEqual(aim.target, 78 - 12, "clamped: the head 3 semitones inside the top")
        leap.step(voices, dt: 0.12)
        XCTAssertEqual(leap.centre, 60 + 6 * (1 - exp(-1)), accuracy: 1e-9)
        XCTAssertEqual(leap.chevrons, [], "63.8 ± 15 holds 78")
    }

    /// Between the board's updates the window goes on as its next step will,
    /// so the strip glides instead of jerking 30 times a second.
    func testTheWindowGlidesBetweenUpdates() {
        let voice = [KaraokeViewFollow.Voice(id: "a", index: 0, median: 66, head: 66)]
        var follow = KaraokeViewFollow()
        XCTAssertEqual(follow.centre(after: 0.02), 63, "before anyone sings")
        follow.step([.init(id: "a", index: 0, median: 60, head: 60)], dt: 0)
        follow.step(voice, dt: 0.03)
        XCTAssertEqual(follow.centre(after: 0), follow.centre)
        let expected = follow.centre(after: 0.03)
        XCTAssertGreaterThan(expected, follow.centre)
        follow.step(voice, dt: 0.03)
        XCTAssertEqual(follow.centre, expected, accuracy: 1e-9)
    }

    /// A slip an octave up for 30 ms neither heads nor moves the window.
    func testABlipDoesNotHeadTheWindow() throws {
        let state = Self.state({ $0 > 1.975 ? 72 : 60 }, until: 2)
        XCTAssertEqual(try XCTUnwrap(KaraokeViewFollow.voice(id: "a", index: 0, state: state, now: 2)).head, 60)
    }

    func testSharedWindowTakesTheMidpointAndKeepsEveryoneIn() throws {
        // Lead round G3 (55), Alto an octave up (67): midpoint 61.
        let lead = KaraokeViewFollow.Voice(id: "t", index: 0, median: 55, head: 55)
        let alto = KaraokeViewFollow.Voice(id: "j", index: 1, median: 67, head: 67)
        let aim = try XCTUnwrap(KaraokeViewFollow.target([lead, alto]))
        XCTAssertEqual(aim.target, 61)
        XCTAssertTrue(aim.fits)
        // Heads 24 apart still fit; the clamp holds both 3 inside.
        let low = KaraokeViewFollow.Voice(id: "t", index: 0, median: 50, head: 48)
        let high = KaraokeViewFollow.Voice(id: "j", index: 1, median: 60, head: 72)
        let tight = try XCTUnwrap(KaraokeViewFollow.target([low, high]))
        XCTAssertTrue(tight.fits)
        XCTAssertEqual(tight.target, 60, "the only centre with both heads 3 inside")
    }

    func testTooWideShowsChevrons() throws {
        // A third voice two octaves and more above Lead: the window holds the midpoint
        // and Lead drops to a chevron below.
        let lead = KaraokeViewFollow.Voice(id: "t", index: 0, median: 43, head: 43)
        let alto = KaraokeViewFollow.Voice(id: "j", index: 1, median: 60, head: 60)
        let bass = KaraokeViewFollow.Voice(id: "s", index: 2, median: 77, head: 79)
        let aim = try XCTUnwrap(KaraokeViewFollow.target([lead, alto, bass]))
        XCTAssertFalse(aim.fits)
        XCTAssertEqual(aim.target, 60)
        XCTAssertFalse(KaraokeViewFollow.isFast([lead, alto, bass], centre: 60, fits: false))
        var follow = KaraokeViewFollow()
        follow.step([lead, alto, bass], dt: 0.01)
        XCTAssertEqual(follow.centre, 60)
        XCTAssertEqual(follow.chevrons, [.init(id: "t", index: 0, edge: .below, midi: 43),
                                         .init(id: "s", index: 2, edge: .above, midi: 79)])
        let lower = KaraokeViewFollow.Voice(id: "t", index: 0, median: 40, head: 40)
        follow.step([lower, bass], dt: 10)
        XCTAssertEqual(follow.centre, 58.5, accuracy: 1e-6)
        XCTAssertEqual(follow.chevrons.map(\.edge), [.below, .above])
    }

    // MARK: The song's one score

    static func score(total: Int, voiced: Double) -> KaraokeScore {
        var score = KaraokeScore.zero
        score.presence = .init(points: Double(total), outOf: 100)
        score.details.voicedShare = voiced
        return score
    }

    func testOneScoreIsTheMeanOfTheMicsThatSang() throws {
        let result = try XCTUnwrap(KaraokeSongResult(mics: [
            .init(id: "j", index: 1, name: "Alto", score: Self.score(total: 99, voiced: 0.78)),
            .init(id: "t", index: 0, name: "Lead", score: Self.score(total: 93, voiced: 0.76)),
            .init(id: "x", index: 2, name: "Mic 3", score: Self.score(total: 12, voiced: 0.19)),
        ]))
        XCTAssertEqual(result.total, 96)
        XCTAssertEqual(result.singerNames, ["Lead", "Alto"], "in mic order; the idle mic left out")
        XCTAssertEqual(result.who, "Lead & Alto")
        XCTAssertEqual(result.mics.map(\.id), ["t", "j", "x"])
        XCTAssertNil(KaraokeSongResult(mics: [.init(id: "x", index: 0, name: "Mic 1", score: Self.score(total: 40, voiced: 0.1))]),
                     "nobody sang: no card")
        XCTAssertEqual(KaraokeSongResult.combined([93, 98]), 96, "95.5 rounds away from zero")
        XCTAssertEqual(KaraokeSongResult.combined([80, 81, 81]), 81)
        XCTAssertNil(KaraokeSongResult.combined([]))
        XCTAssertEqual(KaraokeSongResult.joined(["Lead", "Alto", "Bass"]), "Lead, Alto & Bass")
        XCTAssertEqual(KaraokeSongResult.sangShare, 0.20)
    }
}

/// The 30-day ranking, on its own UserDefaults suite.
@MainActor
final class KaraokeRankingTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suite = "KaraokeRankingTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    private func store() -> KaraokeRanking { KaraokeRanking(defaults: defaults, now: { [unowned self] in self.now }) }

    func testAddRanksAndSaves() throws {
        let ranking = store()
        let a = ranking.add(score: 88, title: "Neon Harbour", artist: "A", singers: ["Alto"])
        now += 60
        let b = ranking.add(score: 96, title: "City Lights", artist: "B", singers: ["Lead", "Alto"])
        now += 60
        let c = ranking.add(score: 88, title: "Golden Hour Static", artist: "C", singers: ["Bass"])
        XCTAssertEqual(ranking.entries.map(\.id), [b.id, a.id, c.id], "best first; a tie keeps the earlier first")
        XCTAssertEqual(ranking.rank(of: c.id), 3)
        XCTAssertEqual(ranking.top(2).map(\.title), ["City Lights", "Neon Harbour"])
        XCTAssertEqual(b.who, "Lead & Alto")
        // Saved: a new store on the same defaults reads it back.
        XCTAssertNotNil(defaults.data(forKey: KaraokeRanking.key))
        XCTAssertEqual(store().entries, ranking.entries)
    }

    func testKeepsThirtyDays() {
        let ranking = store()
        let old = ranking.add(score: 99, title: "Old", artist: "", singers: ["Mic 1"])
        now += 29 * 86_400
        XCTAssertEqual(ranking.top(5).map(\.id), [old.id], "29 days on: still kept")
        now += 2 * 86_400
        XCTAssertEqual(ranking.top(5), [], "31 days on: gone from the list")
        XCTAssertEqual(ranking.rank(of: old.id), nil)
        ranking.prune()
        XCTAssertEqual(ranking.entries, [])
        XCTAssertNil(defaults.data(forKey: KaraokeRanking.key), "and from the saved list")
        // Reading old saved data drops it too.
        let stale = KaraokeRankingEntry(score: 70, title: "Stale", artist: "", singers: [], date: now - 40 * 86_400)
        let fresh = KaraokeRankingEntry(score: 60, title: "Fresh", artist: "", singers: [], date: now - 86_400)
        defaults.set(KaraokeRanking.encode([stale, fresh]), forKey: KaraokeRanking.key)
        XCTAssertEqual(store().entries.map(\.title), ["Fresh"])
        XCTAssertEqual(KaraokeRanking.decode(defaults.data(forKey: KaraokeRanking.key)!).map(\.title), ["Fresh"])
    }

    func testClearAndBadData() {
        let ranking = store()
        ranking.add(score: 80, title: "One", artist: "", singers: ["Mic 1"])
        ranking.clear()
        XCTAssertEqual(ranking.entries, [])
        XCTAssertNil(defaults.data(forKey: KaraokeRanking.key))
        defaults.set(Data("not json".utf8), forKey: KaraokeRanking.key)
        XCTAssertEqual(store().entries, [])
        XCTAssertEqual(KaraokeRanking(defaults: nil).entries, [], "in memory only")
    }

    func testJSONShape() throws {
        let entry = KaraokeRankingEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, score: 96,
                                        title: "City Lights", artist: "B", singers: ["Lead", "Alto"],
                                        date: Date(timeIntervalSince1970: 1_800_000_000))
        let json = String(decoding: try XCTUnwrap(KaraokeRanking.encode([entry])), as: UTF8.self)
        XCTAssertEqual(json, #"[{"artist":"B","date":1800000000,"id":"00000000-0000-0000-0000-000000000001","score":96,"singers":["Lead","Alto"],"title":"City Lights"}]"#)
    }
}

/// `KaraokeOptions.microphones`: saved as JSON, and migrated once from the
/// single microphone of before.
@MainActor
final class KaraokeMicrophoneOptionsTests: XCTestCase {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "karaoke-mics-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    func testNoPickByDefaultAndPicksAreRemembered() throws {
        try withDefaults { defaults in
            let options = KaraokeOptions(defaults: defaults)
            XCTAssertEqual(options.microphones, [], "nothing listens until a mic is picked")
            options.microphones = [KaraokeMicPick(uid: "usb"), KaraokeMicPick(uid: "scarlett", channel: 1, name: "Alto")]
            XCTAssertNotNil(defaults.data(forKey: KaraokeOptions.Keys.microphones))
            XCTAssertEqual(KaraokeOptions(defaults: defaults).microphones, options.microphones)
            defaults.set(Data("[{".utf8), forKey: KaraokeOptions.Keys.microphones)
            XCTAssertEqual(KaraokeOptions(defaults: defaults).microphones, [], "unreadable: no pick")
        }
    }

    func testAnOldDeviceBecomesTheFirstPick() throws {
        try withDefaults { defaults in
            defaults.set("mixer-aux", forKey: KaraokeOptions.Keys.legacyMicrophone)
            let options = KaraokeOptions(defaults: defaults)
            XCTAssertEqual(options.microphones, [KaraokeMicPick(uid: "mixer-aux", channel: nil, name: nil)])
            XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.legacyMicrophone), "the old key is removed")
            XCTAssertEqual(KaraokeOptions(defaults: defaults).microphones, options.microphones, "and it happens once")
        }
    }

    func testTheOldSystemInputBecomesNoPick() throws {
        try withDefaults { defaults in
            // The system input was stored as no value at all.
            KaraokeOptions.migrateMicrophones(defaults)
            XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.microphones), "nothing to migrate")
            XCTAssertEqual(KaraokeOptions(defaults: defaults).microphones, [])
            // An empty string (never written, but read as none).
            defaults.set("", forKey: KaraokeOptions.Keys.legacyMicrophone)
            KaraokeOptions.migrateMicrophones(defaults)
            XCTAssertEqual(KaraokeOptions.loadMicrophones(defaults), [])
            XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.legacyMicrophone))
        }
    }

    func testPicksSavedAlreadyWin() throws {
        try withDefaults { defaults in
            KaraokeOptions.save([KaraokeMicPick(uid: "new", channel: 2)], to: defaults)
            defaults.set("old", forKey: KaraokeOptions.Keys.legacyMicrophone)
            KaraokeOptions.migrateMicrophones(defaults)
            XCTAssertEqual(KaraokeOptions.loadMicrophones(defaults), [KaraokeMicPick(uid: "new", channel: 2)])
            XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.legacyMicrophone))
        }
    }
}
