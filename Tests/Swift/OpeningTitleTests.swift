import SwiftUI
import XCTest
@testable import VersoCustom

final class OpeningTitleTests: XCTestCase {
    typealias T = OpeningTitle

    func testALongIntroGetsTheFullCardGoneBeforeTheFirstLine() throws {
        let schedule = try XCTUnwrap(T.schedule(words: .timed(firstLine: 11), previewLead: 0.45))
        XCTAssertEqual(schedule.size, .full)
        XCTAssertEqual(schedule.start, T.lead, accuracy: 1e-9)
        XCTAssertEqual(schedule.settled, T.lead + T.fullEntrance, accuracy: 1e-9)
        // Gone a second before the first line can first be drawn.
        XCTAssertLessThanOrEqual(schedule.end, 11 - 0.45 - 0.6 + 1e-9)
        XCTAssertLessThanOrEqual(schedule.end, 11 - T.clearance)
        // A quicker exit than entrance.
        XCTAssertLessThan(schedule.end - schedule.leave, schedule.settled - schedule.start)
        XCTAssertNil(T.phase(schedule, at: 0.2))
        XCTAssertNotNil(T.phase(schedule, at: 3))
        XCTAssertNil(T.phase(schedule, at: schedule.end))
        XCTAssertNil(T.phase(schedule, at: 11))
    }

    func testAVeryLongIntroHoldsThenLeavesWellBeforeTheVoice() throws {
        let schedule = try XCTUnwrap(T.schedule(words: .timed(firstLine: 60)))
        XCTAssertEqual(schedule.leave - schedule.settled, T.lyricHold, accuracy: 1e-9)
        XCTAssertLessThan(schedule.end, 15)
    }

    func testAFirstLineSoonGetsTheCompactCardOrNone() throws {
        let compact = try XCTUnwrap(T.schedule(words: .timed(firstLine: 4.2), previewLead: 0.45))
        XCTAssertEqual(compact.size, .compact)
        XCTAssertLessThanOrEqual(compact.end, 4.2 - T.clearance + 1e-9)
        XCTAssertGreaterThanOrEqual(compact.leave - compact.settled, T.compactMinimumHold - 1e-9)
        // Under about three seconds: no card at all.
        XCTAssertNil(T.schedule(words: .timed(firstLine: 2.8), previewLead: 0.45))
        XCTAssertNil(T.schedule(words: .timed(firstLine: 0.4)))
        // A longer preview lead keeps it further from the line.
        let early = try XCTUnwrap(T.schedule(words: .timed(firstLine: 9), previewLead: 1.5))
        XCTAssertLessThanOrEqual(early.end, 9 - 1.5 - 0.6 + 1e-9)
    }

    func testNeverOverlapsTheFirstLineAcrossManyStarts() {
        for tenth in 0...400 {
            let first = Double(tenth) / 10
            for lead in [0.0, 0.45, 1.0, 2.0] {
                guard let schedule = T.schedule(words: .timed(firstLine: first), previewLead: lead) else { continue }
                XCTAssertLessThanOrEqual(schedule.end, first - max(T.clearance, lead + 0.6) + 1e-9, "\(first) \(lead)")
                XCTAssertLessThan(schedule.start, schedule.settled)
                XCTAssertLessThanOrEqual(schedule.settled, schedule.leave)
                XCTAssertLessThan(schedule.leave, schedule.end)
            }
        }
    }

    func testWithoutWordsTheCardHoldsLongerThenFades() throws {
        let none = try XCTUnwrap(T.schedule(words: .none))
        let instrumental = try XCTUnwrap(T.schedule(words: .timed(firstLine: nil)))
        XCTAssertEqual(none, instrumental)
        XCTAssertEqual(none.size, .full)
        XCTAssertEqual(none.leave - none.settled, T.wordlessHold, accuracy: 1e-9)
        XCTAssertGreaterThan(T.wordlessHold, T.lyricHold)
        XCTAssertEqual(T.firstSung([]), nil)
        let lines = [LyricsFetcher.Line(start: 0, end: 0.01, text: "Produced by: A", words: [], isInstrumental: true, credit: true),
                     LyricsFetcher.Line(start: 0, end: 6, text: "", words: [], isInstrumental: true),
                     LyricsFetcher.Line(start: 6, end: 9, text: "Hello", words: [], isInstrumental: false)]
        XCTAssertEqual(T.firstSung(lines), 6)
    }

    func testASongJoinedPartWayGetsABriefCompactCard() throws {
        // Mid-song, the words already going: a brief reminder from where we joined.
        let brief = try XCTUnwrap(T.schedule(words: .timed(firstLine: 10), joined: 95))
        XCTAssertEqual(brief.size, .compact)
        XCTAssertEqual(brief.start, 95 + T.joinLead, accuracy: 1e-9)
        XCTAssertEqual(brief.leave - brief.settled, T.briefHold, accuracy: 1e-9)
        // Joined during a long intro: the ordinary rules, from the join.
        let intro = try XCTUnwrap(T.schedule(words: .timed(firstLine: 30), joined: 6))
        XCTAssertEqual(intro.size, .full)
        XCTAssertEqual(intro.start, 6.3, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(intro.end, 29)
        // Joined just before the first line: nothing would fit before it,
        // and the words have not started -- no card.
        XCTAssertNil(T.schedule(words: .timed(firstLine: 6), joined: 5))
        // Unsynced words are already on screen: always brief.
        XCTAssertEqual(T.schedule(words: .showing)?.size, .compact)
    }

    @MainActor
    func testTheSongIsJoinedFromTheStartUnlessFirstSeenPartWay() {
        let memory = OpeningTitleMemory()
        XCTAssertEqual(memory.joined(track: 1, at: 0.3), 0)
        XCTAssertEqual(memory.joined(track: 1, at: 50), 0, "Same song playing on")
        XCTAssertEqual(memory.joined(track: 2, at: 120), 120, "A song first seen part-way")
        XCTAssertEqual(memory.joined(track: 2, at: 140), 120)
        XCTAssertEqual(memory.joined(track: 2, at: 0.5), 0, "Back to the start: the full card again")
        XCTAssertEqual(memory.joined(track: 2, at: 140), 0)
        // The old song's time read once as the new song starts does not
        // count as joining it part-way.
        XCTAssertEqual(memory.joined(track: 3, at: 210), 210)
        XCTAssertEqual(memory.joined(track: 3, at: 0.1), 0)
    }

    /// Lunalyr started under a song paused part-way: a card kept for the whole song never came.
    @MainActor
    func testAKeptCardIsThereOverASongThatStandsStill() throws {
        for time in [2.6, 4, 73.0] {
            let memory = OpeningTitleMemory(), joined = memory.joined(track: 1, at: time, standing: true)
            let card = try XCTUnwrap(T.schedule(words: .timed(firstLine: 12), joined: joined, keep: true)), now = try XCTUnwrap(T.phase(card, at: time))
            XCTAssertGreaterThanOrEqual(time + 1e-9, card.settled, "\(time)"); XCTAssertEqual(now.exit, 0)
            // It stays as it is as the song goes on, and as it is paused again.
            XCTAssertEqual(memory.joined(track: 1, at: time), joined); XCTAssertEqual(memory.joined(track: 1, at: time + 40, standing: true), joined)
        }
        // Paused before a card had come in: it is there at once. Playing, it comes in as ever.
        let memory = OpeningTitleMemory(); XCTAssertEqual(memory.joined(track: 1, at: 50), 50); XCTAssertEqual(memory.joined(track: 1, at: 50.2, standing: true), 50.2 - T.joinLead - T.fullEntrance, accuracy: 1e-9)
    }

    func testPhaseIsAPureFunctionOfTime() throws {
        let schedule = try XCTUnwrap(T.schedule(words: .timed(firstLine: 12)))
        for time in stride(from: 0.0, through: 12, by: 0.25) {
            XCTAssertEqual(T.phase(schedule, at: time), T.phase(schedule, at: time))
        }
        let entering = try XCTUnwrap(T.phase(schedule, at: schedule.start + 0.5))
        XCTAssertTrue(entering.moving); XCTAssertEqual(entering.exit, 0)
        let held = try XCTUnwrap(T.phase(schedule, at: schedule.settled + 0.5))
        XCTAssertFalse(held.moving); XCTAssertEqual(held.exit, 0)
        let leaving = try XCTUnwrap(T.phase(schedule, at: (schedule.leave + schedule.end) / 2))
        XCTAssertTrue(leaving.moving); XCTAssertEqual(leaving.exit, 0.5, accuracy: 1e-9)
    }

    func testRevealIsStagedAndReduceMotionOnlyFades() {
        let early = T.Reveal.at(0.3, size: .full, reduceMotion: false)
        XCTAssertGreaterThan(early.rule, early.title, "The rule draws in first")
        XCTAssertEqual(early.album, 0, "The album comes last")
        let done = T.Reveal.at(T.fullEntrance, size: .full, reduceMotion: false)
        for part in [done.rule, done.title, done.wipe, done.reading, done.artist, done.album] { XCTAssertEqual(part, 1, accuracy: 1e-9) }
        let compact = T.Reveal.at(T.compactEntrance, size: .compact, reduceMotion: false)
        for part in [compact.rule, compact.title, compact.wipe, compact.artist] { XCTAssertEqual(part, 1, accuracy: 1e-9) }
        // Reduce Motion: one fade for the whole card, nothing staged.
        let reduced = T.Reveal.at(0.3, size: .full, reduceMotion: true)
        XCTAssertEqual(Set([reduced.rule, reduced.title, reduced.reading, reduced.artist, reduced.album]).count, 1)
        XCTAssertEqual(reduced.wipe, 1, "No wipe: the title fades")
        XCTAssertEqual(T.Reveal.at(0.6, size: .full, reduceMotion: true).title, 1, accuracy: 1e-9)
    }

    func testTheClockRunsWhileTheCardMovesAndNeverRestsWhileItIsUp() throws {
        let schedule = try XCTUnwrap(T.schedule(words: .none))
        let entering = T.phase(schedule, at: schedule.start + 0.2)
        let held = T.phase(schedule, at: schedule.settled + 1)
        XCTAssertEqual(T.pace(.still, phase: entering, playing: true), .active)
        XCTAssertEqual(T.pace(.resting, phase: held, playing: true), .still)
        XCTAssertEqual(T.pace(.resting, phase: held, playing: false), .waiting)
        XCTAssertEqual(T.pace(.ambient, phase: held, playing: true), .ambient)
        XCTAssertEqual(T.pace(.resting, phase: nil, playing: true), .resting)
        // Still to come: the clock is kept awake for it.
        XCTAssertEqual(T.pace(.resting, phase: T.upcoming(schedule, at: 0.1), playing: true), .active)
        XCTAssertNil(T.upcoming(schedule, at: schedule.end + 0.1))
        let later = try XCTUnwrap(T.schedule(words: .timed(firstLine: 10), joined: 95))
        XCTAssertNil(T.upcoming(later, at: 30), "Long before a card, the clock may rest")
    }

    func testTheLoadingNoticeYieldsToTheCard() throws {
        let schedule = try XCTUnwrap(T.schedule(words: .none))
        XCTAssertEqual(T.yields(to: schedule, at: 3), 0)
        XCTAssertEqual(T.yields(to: schedule, at: schedule.end + 1), 1)
        XCTAssertEqual(T.yields(to: nil, at: 3), 1)
    }

    func testAlbumLineLeavesOutASingleNamedAfterTheSong() {
        XCTAssertEqual(T.albumLine(album: "Rare Hymns", title: "Human Nature"), "Rare Hymns")
        XCTAssertNil(T.albumLine(album: "Fast Start - Single", title: "Fast Start"))
        XCTAssertNil(T.albumLine(album: "Human Nature", title: "Human Nature"))
        XCTAssertNil(T.albumLine(album: "  ", title: "x"))
    }

    @MainActor
    func testAJapaneseTitleGetsItsReadingWhenReadingsShow() {
        let memory = OpeningTitleMemory()
        let below = RomanizationOptions.Snapshot(display: .below, language: .automatic, toneMarks: false, preferSaved: true)
        let reading = memory.reading(of: "夜に駆ける", options: below)
        XCTAssertEqual(reading?.lowercased().replacingOccurrences(of: " ", with: ""), "yorunikakeru")
        XCTAssertNil(memory.reading(of: "Human Nature", options: below))
        var off = below
        off.display = .off
        XCTAssertNil(memory.reading(of: "夜に駆ける", options: off))
        XCTAssertEqual(OpeningTitleMemory.capitalised("yoru ni kakeru"), "Yoru ni Kakeru")
    }

    @MainActor
    func testTheSettingIsPartOfEachSurfacesStyle() {
        XCTAssertTrue(LyricStyleProfiles.keys.contains(OpeningTitle.settingKey))
        XCTAssertTrue(LyricStyleProfiles.keys.contains(OpeningTitle.coverKey))
    }

    func testTheCoverIsOnByDefaultAndOnlyWithArtwork() {
        let key = OpeningTitle.coverKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertTrue(OpeningTitle.showsCover)
        UserDefaults.standard.set(false, forKey: key)
        XCTAssertFalse(OpeningTitle.showsCover)
        let art = NSImage(size: NSSize(width: 4, height: 4))
        XCTAssertTrue(OpeningTitle.cover(art, enabled: true) === art)
        XCTAssertNil(OpeningTitle.cover(art, enabled: false), "Setting off: no cover")
        XCTAssertNil(OpeningTitle.cover(nil, enabled: true), "No artwork: no cover, the words stay put")
        XCTAssertNil(OpeningTitle.cover(NSImage(size: .zero), enabled: true))
    }

    func testSecondaryLinesKeepTheHierarchy() {
        XCTAssertGreaterThanOrEqual(OpeningTitle.artistShare, 0.30)
        XCTAssertLessThanOrEqual(OpeningTitle.artistShare, 0.34)
        XCTAssertEqual(OpeningTitle.albumShare, 0.26, accuracy: 0.01)
        XCTAssertLessThan(OpeningTitle.albumShare, OpeningTitle.artistShare)
        XCTAssertGreaterThan(T.Reveal.at(0.15, size: .full, reduceMotion: false).cover,
                             T.Reveal.at(0.15, size: .full, reduceMotion: false).wipe, "The cover leads the wipe")
    }

    // MARK: No lyrics found: the card stays

    func testWithNoLyricsFoundTheCardStaysForTheRestOfTheSong() throws {
        let card = T.staying()
        XCTAssertEqual(card.size, .full)
        XCTAssertEqual(card.start, T.lead, accuracy: 1e-9)
        XCTAssertEqual(card.settled, T.lead + T.fullEntrance, accuracy: 1e-9)
        XCTAssertTrue(card.stays)
        XCTAssertEqual(card.leave, .infinity)
        for time in [5.0, 60, 600, 3600] {
            let phase = try XCTUnwrap(T.phase(card, at: time), "\(time)")
            XCTAssertEqual(phase.exit, 0)
        }
        // Nothing hides it: what else names the song stays away.
        XCTAssertEqual(T.yields(to: card, at: 600), 0)
        // Paused, the same moment draws the same frame.
        XCTAssertEqual(T.phase(card, at: 12), T.phase(card, at: 12))
    }

    func testAStayingCardRestsAtFiftyFivePercentAfterThirtySeconds() throws {
        let card = T.staying()
        let rest = card.settled + T.restAfter
        XCTAssertEqual(try XCTUnwrap(T.phase(card, at: card.settled + 1)).opacity, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(T.phase(card, at: rest)).opacity, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(T.phase(card, at: rest + 1)).opacity, 0.775, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(T.phase(card, at: rest + 2)).opacity, 0.55, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(T.phase(card, at: rest + 500)).opacity, 0.55, accuracy: 1e-9)
        // Its clock runs for the ease, and only looks in while it is held.
        XCTAssertTrue(try XCTUnwrap(T.phase(card, at: rest + 1)).moving)
        let held = try XCTUnwrap(T.phase(card, at: rest + 10))
        XCTAssertFalse(held.moving)
        XCTAssertEqual(T.pace(.resting, phase: held, playing: true), .waiting)
        // Other cards never rest.
        let intro = try XCTUnwrap(T.schedule(words: .none))
        XCTAssertEqual(try XCTUnwrap(T.phase(intro, at: 10)).opacity, 1)
    }

    func testLateLyricsSendTheStayingCardOffWithItsOrdinaryExit() throws {
        let full = T.staying()
        // Arriving long after it settled: it leaves from that moment.
        let late = T.leaving(full, at: 95)
        XCTAssertEqual(late.leave, 95, accuracy: 1e-9)
        XCTAssertEqual(late.end, 95 + T.fullExit, accuracy: 1e-9)
        XCTAssertNil(T.phase(late, at: late.end))
        // Rested, it leaves from its resting strength, without a jump.
        let before = try XCTUnwrap(T.phase(late, at: 95))
        let after = try XCTUnwrap(T.phase(late, at: 95.01))
        XCTAssertEqual(before.opacity, 0.55, accuracy: 1e-9)
        XCTAssertEqual(after.opacity, 0.55, accuracy: 1e-9)
        XCTAssertLessThan(after.exit, 0.05)
        // Arriving during the entrance: it settles first.
        let early = T.leaving(full, at: 1)
        XCTAssertEqual(early.leave, full.settled, accuracy: 1e-9)
        // Compact leaves with the compact exit.
        let compact = T.leaving(T.staying(joined: 95), at: 120)
        XCTAssertEqual(compact.end - compact.leave, T.compactExit, accuracy: 1e-9)
        // A second arrival does not move it.
        XCTAssertEqual(T.leaving(late, at: 200), late)
    }

    func testAStayingCardIsCompactForASongJoinedPartWay() {
        let compact = T.staying(joined: 95, found: 96)
        XCTAssertEqual(compact.size, .compact)
        XCTAssertEqual(compact.start, 95.3, accuracy: 1e-9)
        XCTAssertEqual(compact.settled, 95.3 + T.compactEntrance, accuracy: 1e-9)
        XCTAssertEqual(T.staying(joined: 2.4).size, .full)
        XCTAssertEqual(T.staying(joined: 2.6).size, .compact)
        // Found while the lookup's card still held: the same card stays.
        XCTAssertEqual(T.staying(found: 9).start, T.lead, accuracy: 1e-9)
        // Found after that card began to leave: it enters afresh.
        XCTAssertEqual(T.staying(found: 20).start, 20 + T.joinLead, accuracy: 1e-9)
    }

    @MainActor
    func testWhetherTheCardStaysIsKeptPerSong() throws {
        let memory = OpeningTitleMemory()
        XCTAssertNil(memory.stay(track: 1, kind: .loading, notFoundAt: nil, at: 1))
        let found = try XCTUnwrap(memory.stay(track: 1, kind: .missing, notFoundAt: Date(), at: 4))
        XCTAssertEqual(found.found, 4)
        XCTAssertNil(found.lyricsAt)
        XCTAssertEqual(memory.stay(track: 1, kind: .synced, notFoundAt: nil, at: 40)?.lyricsAt, 40)
        XCTAssertEqual(memory.stay(track: 1, kind: .synced, notFoundAt: nil, at: 41)?.lyricsAt, 40)
        // A seek back to before the lyrics came forgets it.
        XCTAssertNil(memory.stay(track: 1, kind: .synced, notFoundAt: nil, at: 10))
        // A new song starts afresh; the song before's report is not its own.
        _ = memory.stay(track: 3, kind: .missing, notFoundAt: Date(), at: 4)
        XCTAssertNil(memory.stay(track: 2, kind: .missing, notFoundAt: Date().addingTimeInterval(-5), at: 1))
        XCTAssertNil(memory.currentStay(track: 3))
    }

    // MARK: A card up while the lyrics are looked up

    /// The playing song's loading stage, frame by frame from `from` to `to`
    /// (song time), as `LyricLayer` reports it.
    @MainActor
    private func loading(_ memory: OpeningTitleMemory, track: Int = 1, from: Double, to: Double) {
        let card = T.schedule(words: .none)
        var time = from
        while time < to {
            XCTAssertNil(memory.hold(track: track, kind: .loading, card: card, at: time))
            time += 1.0 / 60
        }
    }

    /// Music reports where a new song really is a moment after it starts
    /// (2 s in, on the reporter's Mac), and the lyrics often land after that:
    /// the loading stage's card was up, and the lyrics' scene drew its own
    /// card while the two scenes cross-faded -- two titles, often of
    /// different sizes, stacked for half a second. The card on screen now
    /// carries on as the only card, drawn once above the scenes.
    @MainActor
    func testACardUpWhileLookingUpCarriesOnAsTheOnlyCardWhenTheLyricsLand() throws {
        let memory = OpeningTitleMemory()
        loading(memory, from: 0.05, to: 0.1)
        loading(memory, from: 2.17, to: 2.37)
        let arrival = 2.37
        let hold = try XCTUnwrap(memory.hold(track: 1, kind: .synced, card: nil, at: arrival))
        XCTAssertEqual(hold.arrival, arrival, accuracy: 1e-9)
        let up = try XCTUnwrap(T.schedule(words: .none))
        XCTAssertEqual(hold.card, up)
        // The first line at 4 s leaves room only for the compact card.
        let next = try XCTUnwrap(T.schedule(words: .timed(firstLine: 4), previewLead: 0.45))
        XCTAssertEqual(next.size, .compact)
        let carried = T.carried(hold.card, into: next, at: hold.arrival)
        // The same card at the same point of its entrance: nothing jumps.
        let before = try XCTUnwrap(T.phase(up, at: arrival - 0.01))
        let after = try XCTUnwrap(T.phase(carried, at: arrival))
        XCTAssertEqual(after.size, before.size)
        XCTAssertEqual(after.age, before.age + 0.01, accuracy: 1e-6)
        XCTAssertEqual(after.exit, 0)
        // Gone by the time the compact card would have been.
        XCTAssertLessThanOrEqual(carried.end, next.end + 1e-9)
        XCTAssertGreaterThanOrEqual(carried.leave, arrival)
        // The loading scene, fading out, leaves its card to that one card,
        // so it is drawn once.
        let loadingKey = LyricSceneKey(kind: .loading, track: 1, fingerprint: 0)
        XCTAssertTrue(LyricLayer.yieldsToStaying(loadingKey, ownStart: up.start, staying: carried, track: 1))
        // It stays that card after the cross-fade, not the compact one.
        XCTAssertEqual(memory.hold(track: 1, kind: .synced, card: nil, at: 3.2)?.card, up)
    }

    @MainActor
    func testACarriedCardIsTheLyricsCardWhenTheyMatch() throws {
        let memory = OpeningTitleMemory()
        loading(memory, from: 0.6, to: 2.3)
        let hold = try XCTUnwrap(memory.hold(track: 1, kind: .synced, card: nil, at: 2.3))
        let next = try XCTUnwrap(T.schedule(words: .timed(firstLine: 13), previewLead: 0.45))
        XCTAssertEqual(next.size, .full)
        XCTAssertEqual(T.carried(hold.card, into: next, at: hold.arrival), next)
    }

    @MainActor
    func testACarriedCardWithNoRoomLeavesAtOnce() throws {
        let memory = OpeningTitleMemory()
        loading(memory, from: 0.6, to: 2.3)
        let hold = try XCTUnwrap(memory.hold(track: 1, kind: .synced, card: nil, at: 2.3))
        // The first line is about to be drawn: no card of its own.
        XCTAssertNil(T.schedule(words: .timed(firstLine: 2.4), previewLead: 0.45))
        let carried = T.carried(hold.card, into: nil, at: hold.arrival)
        XCTAssertEqual(carried.leave, 2.3, accuracy: 1e-9)
        // No longer over the first line than the loading scene's dissolve.
        XCTAssertLessThanOrEqual(carried.end - carried.leave, WallpaperMotion.sceneOut + 1e-9)
        XCTAssertNil(T.phase(carried, at: carried.end))
        // A card already leaving when the lyrics land keeps its own exit,
        // never brought back.
        for next in [nil, T.schedule(words: .timed(firstLine: 30), joined: 0, previewLead: 0.45)] {
            let late = T.carried(hold.card, into: next, at: hold.card.leave + 0.2)
            XCTAssertEqual(late.leave, hold.card.leave, accuracy: 1e-9)
            XCTAssertEqual(late.end, hold.card.end, accuracy: 1e-9)
        }
    }

    @MainActor
    func testLyricsInBeforeTheCardKeepTheirOwnCard() {
        let memory = OpeningTitleMemory()
        // The card starts at 0.5 s; the lyrics landed at 0.2 s.
        loading(memory, from: 0.05, to: 0.2)
        XCTAssertNil(memory.hold(track: 1, kind: .synced, card: nil, at: 0.2))
        XCTAssertNil(memory.hold(track: 1, kind: .synced, card: nil, at: 2.4))
    }

    @MainActor
    func testACarriedCardIsForgottenOnAReplayAndANewSong() throws {
        let memory = OpeningTitleMemory()
        loading(memory, from: 0.6, to: 2.3)
        XCTAssertNotNil(memory.hold(track: 1, kind: .synced, card: nil, at: 2.3))
        // Repeat One: the same song from its start shows its lyrics' card.
        XCTAssertNil(memory.hold(track: 1, kind: .synced, card: nil, at: 0.1))
        XCTAssertNil(memory.hold(track: 1, kind: .synced, card: nil, at: 2.3))
        loading(memory, track: 2, from: 0.6, to: 1)
        XCTAssertNotNil(memory.hold(track: 2, kind: .synced, card: nil, at: 1))
        XCTAssertNil(memory.currentHold(track: 1))
        XCTAssertNil(memory.hold(track: 3, kind: .synced, card: nil, at: 1))
    }

    // MARK: Kept on screen for the whole song

    func testAKeptCardEntersAsUsualAndNeverLeaves() throws {
        let ordinary = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14)))
        let kept = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14), keep: true))
        XCTAssertEqual(kept.start, ordinary.start, accuracy: 1e-9)
        XCTAssertEqual(kept.size, .full)
        XCTAssertTrue(kept.kept)
        XCTAssertTrue(kept.stays)
        XCTAssertEqual(kept.leave, .infinity)
        XCTAssertEqual(kept.end, .infinity)
        for time in [3.0, 30.0, 200.0, 1_000.0] {
            XCTAssertNotNil(OpeningTitle.phase(kept, at: time), "on screen at \(time) s")
        }
        // Lyrics arriving after a lookup found none do not end it.
        XCTAssertEqual(OpeningTitle.leaving(kept, at: 40), kept)
    }

    func testAKeptCardRestsWhenTheOrdinaryOneWouldHaveLeft() throws {
        let ordinary = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14)))
        let kept = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14), keep: true))
        XCTAssertEqual(kept.restsFrom, ordinary.leave, accuracy: 1e-9)
        XCTAssertEqual(OpeningTitle.rest(kept, at: ordinary.leave - 0.1), 0, accuracy: 1e-9)
        XCTAssertEqual(OpeningTitle.rest(kept, at: ordinary.leave + OpeningTitle.restEase), 1, accuracy: 1e-9)
        let phase = try XCTUnwrap(OpeningTitle.phase(kept, at: 60))
        XCTAssertEqual(phase.opacity, OpeningTitle.keptStrength(), accuracy: 1e-9)
        XCTAssertFalse(phase.moving, "held at rest, nothing on it changes")
        XCTAssertTrue(phase.kept)
    }

    func testWhatWaitsForAKeptCardWaitsOnlyForTheOrdinaryOne() throws {
        let ordinary = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14)))
        let kept = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14), keep: true))
        XCTAssertEqual(kept.clears, ordinary.end, accuracy: 1e-9, "credits start where they always did")
        XCTAssertEqual(ordinary.clears, ordinary.end)
        // Singing at once: no ordinary card, so nothing is held up.
        let soon = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 1), keep: true))
        XCTAssertEqual(soon.clears, soon.start, accuracy: 1e-9)
        XCTAssertEqual(soon.restsFrom, soon.settled, accuracy: 1e-9, "quiet as soon as it has arrived")
    }

    @MainActor func testAKeptCardShowsWhenLunalyrOpensMidSong() throws {
        let memory = OpeningTitleMemory()
        let joined = memory.joined(track: 7, at: 120)
        XCTAssertEqual(joined, 120)
        let kept = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 12), joined: joined, keep: true))
        XCTAssertEqual(kept.start, 120 + OpeningTitle.joinLead, accuracy: 1e-9)
        XCTAssertEqual(kept.size, .full)
        XCTAssertNotNil(OpeningTitle.phase(kept, at: 125))
        XCTAssertNotNil(OpeningTitle.phase(kept, at: 200))
        // Even when the song was first seen before its position was known.
        let unknown = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 12), joined: 0, keep: true))
        XCTAssertNotNil(OpeningTitle.phase(unknown, at: 120))
    }

    @MainActor
    func testSeekingBackBeforeTheJoinJoinsThere() throws {
        let memory = OpeningTitleMemory()
        XCTAssertEqual(memory.joined(track: 7, at: 120), 120)
        XCTAssertEqual(memory.joined(track: 7, at: 130), 120, "playing on")
        XCTAssertEqual(memory.joined(track: 7, at: 60), 60, "sought back")
        let kept = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 12), joined: 60, keep: true))
        XCTAssertNotNil(OpeningTitle.phase(kept, at: 61), "not missing until 120 s comes round again")
        XCTAssertEqual(memory.joined(track: 7, at: 1), 0, "back at the start")
    }

    func testAKeptCardIsNotKeptWithoutTheSetting() throws {
        XCTAssertFalse(try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14))).kept)
        XCTAssertNil(OpeningTitle.schedule(words: .timed(firstLine: 1)))
        XCTAssertEqual(OpeningTitle.staying(joined: 60).size, .compact)
    }

    func testTheFloatingLyricsKeepNoRowForTheTitle() {
        // The card has a window of its own: the lyrics' stage is the same
        // whether or not the title is kept.
        let size = CGSize(width: 836, height: 202)
        let floating = LyricViewportMetrics(size: size, textSize: 44)
        XCTAssertEqual(floating.stageSize.height, size.height * 0.88, accuracy: 0.001)
        XCTAssertEqual(floating.stageSize.width, size.width * 0.94, accuracy: 0.001)
        XCTAssertNotEqual(LyricTitleMode.none, .inline, "the floating lyrics draw no title")
    }

    // MARK: The animated cover

    @MainActor
    func testTheCardPlaysTheAnimatedCoverWhateverTheSwitch() throws {
        let name = "OpeningTitleTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        settings.useMotionArtwork = false
        let saved = (UserDefaults.standard.object(forKey: OpeningTitle.settingKey),
                     UserDefaults.standard.object(forKey: OpeningTitle.coverKey))
        defer {
            if let on = saved.0 { UserDefaults.standard.set(on, forKey: OpeningTitle.settingKey) }
            else { UserDefaults.standard.removeObject(forKey: OpeningTitle.settingKey) }
            if let cover = saved.1 { UserDefaults.standard.set(cover, forKey: OpeningTitle.coverKey) }
            else { UserDefaults.standard.removeObject(forKey: OpeningTitle.coverKey) }
        }
        UserDefaults.standard.set(true, forKey: OpeningTitle.settingKey)
        UserDefaults.standard.set(true, forKey: OpeningTitle.coverKey)
        let motion = MotionArtworkProvider.Motion(square: URL(string: "https://example.invalid/square.m3u8")!, tall: nil)
        XCTAssertEqual(OpeningTitle.motionCover(motion, track: nil, settings: settings), motion.square,
                       "Animated covers off: the card still plays it")
        XCTAssertTrue(OpeningTitle.wantsMotionCover([LyricStyles.shared.edited]))
        XCTAssertNil(OpeningTitle.motionCover(nil, track: nil, settings: settings))
        UserDefaults.standard.set(false, forKey: OpeningTitle.coverKey)
        XCTAssertNil(OpeningTitle.motionCover(motion, track: nil, settings: settings), "no cover, no animated cover")
        XCTAssertFalse(OpeningTitle.wantsMotionCover([LyricStyles.shared.edited]),
                       "this style's card wants none; the other style's is asked on its own")
    }

    // MARK: Moved and resized on the Settings picture

    /// The place worked out from the screen, which installs from before
    /// the November 2026 defaults keep.
    func testTheWorkedOutPlaceIsUnchanged() {
        for size in [CGSize(width: 1512, height: 982), CGSize(width: 1280, height: 800), CGSize(width: 2560, height: 1440)] {
            let base = LyricViewportMetrics(size: size).baseSize
            let box = OpeningTitle.box(in: size, baseSize: base, placement: .init(corner: nil, scale: 1))
            XCTAssertEqual(box.minX, max(40, size.width * 0.058), accuracy: 0.001)
            XCTAssertEqual(size.height - box.maxY, max(96, size.height * 0.13), accuracy: 0.001)
            XCTAssertEqual(box.width, size.width * 0.46, accuracy: 0.001)
        }
    }

    func testAPlacedCardStaysOnEveryScreen() {
        let corners = [CGPoint(x: -1, y: -1), CGPoint(x: 0.99, y: 0.99), CGPoint(x: 0.5, y: 2), CGPoint(x: 3, y: 0.1)]
        for size in [CGSize(width: 1512, height: 982), CGSize(width: 1024, height: 640), CGSize(width: 900, height: 1600),
                     CGSize(width: 5120, height: 1440)] {
            let base = LyricViewportMetrics(size: size).baseSize
            for corner in corners {
                for scale in [0.6, 1, 1.6, 9] {
                    let box = OpeningTitle.box(in: size, baseSize: base,
                                               placement: .init(corner: corner, scale: scale))
                    XCTAssertGreaterThanOrEqual(box.minX, 0, "\(size) \(corner) \(scale)")
                    XCTAssertGreaterThanOrEqual(box.minY, 0, "\(size) \(corner) \(scale)")
                    XCTAssertLessThanOrEqual(box.maxX, size.width, "\(size) \(corner) \(scale)")
                    XCTAssertLessThanOrEqual(box.maxY, size.height, "\(size) \(corner) \(scale)")
                }
            }
        }
    }

    func testThePlacementIsSavedAsSharesOfTheScreen() throws {
        let name = "OpeningTitlePlacement-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(OpeningTitle.Placement.stored(defaults).isStandard)
        let placed = OpeningTitle.Placement(corner: CGPoint(x: 0.6, y: 0.5), scale: 1.3)
        placed.store(defaults)
        XCTAssertEqual(OpeningTitle.Placement.stored(defaults), placed)
        // The same share of a different screen.
        let small = OpeningTitle.box(in: CGSize(width: 1000, height: 600), baseSize: 40,
                                     placement: .init(corner: CGPoint(x: 0.3, y: 0.5), scale: 1))
        XCTAssertEqual(small.minX, 300, accuracy: 0.001)
        XCTAssertEqual(600 - small.maxY, 300, accuracy: 0.001)
        defaults.set(40.0, forKey: OpeningTitle.Placement.scaleKey)
        XCTAssertEqual(OpeningTitle.Placement.stored(defaults).scale, OpeningTitle.Placement.scales.upperBound)
        OpeningTitle.Placement.reset(defaults)
        XCTAssertTrue(OpeningTitle.Placement.stored(defaults).isStandard)
    }

    @MainActor
    func testDraggingTheBoxMovesAndResizesTheCard() {
        let desktop = CGSize(width: 1512, height: 982)
        let base = LyricViewportMetrics(size: desktop).baseSize
        let box = OpeningTitle.box(in: desktop, baseSize: base, placement: .standard)
        let moved = TitleCardHandles.dragged(box, placement: .standard, by: CGSize(width: 300, height: -200),
                                             resizing: false, desktop: desktop, baseSize: base)
        let after = OpeningTitle.box(in: desktop, baseSize: base, placement: moved)
        XCTAssertEqual(after.minX, box.minX + 300, accuracy: 0.5)
        XCTAssertEqual(after.minY, box.minY - 200, accuracy: 0.5)
        // Far off the screen: kept on it.
        let flung = TitleCardHandles.dragged(box, placement: .standard, by: CGSize(width: 9_000, height: 9_000),
                                             resizing: false, desktop: desktop, baseSize: base)
        let kept = OpeningTitle.box(in: desktop, baseSize: base, placement: flung)
        XCTAssertLessThanOrEqual(kept.maxX, desktop.width)
        XCTAssertLessThanOrEqual(kept.maxY, desktop.height)
        // The top-right corner out and up: larger, from the same lower-left corner.
        let grown = TitleCardHandles.dragged(box, placement: .standard, by: CGSize(width: 100, height: -40),
                                             resizing: true, desktop: desktop, baseSize: base)
        XCTAssertGreaterThan(grown.scale, 1)
        let grownBox = OpeningTitle.box(in: desktop, baseSize: base, placement: grown)
        XCTAssertEqual(grownBox.minX, box.minX, accuracy: 0.5)
        XCTAssertEqual(grownBox.maxY, box.maxY, accuracy: 0.5)
        let shrunk = TitleCardHandles.dragged(box, placement: .standard, by: CGSize(width: -2_000, height: 2_000),
                                              resizing: true, desktop: desktop, baseSize: base)
        XCTAssertEqual(shrunk.scale, OpeningTitle.Placement.scales.lowerBound)
    }

    // MARK: The cover is the song's own

    @MainActor
    func testACoverThatArrivesLateFadesIn() {
        let memory = OpeningTitleMemory()
        XCTAssertEqual(memory.coverFade(track: 1, has: true, wall: 100), 1, "here from the start: the entrance brings it")
        XCTAssertEqual(memory.coverFade(track: 2, has: false, wall: 200), 0, "a new song: no cover until its own")
        XCTAssertEqual(memory.coverFade(track: 2, has: true, wall: 201), 0, accuracy: 1e-9)
        XCTAssertGreaterThan(memory.coverFade(track: 2, has: true, wall: 201.2), 0)
        XCTAssertEqual(memory.coverFade(track: 2, has: true, wall: 201 + OpeningTitleMemory.coverFadeIn), 1, accuracy: 1e-9)
    }

    func testTheCoversPlaceIsKeptWhileItIsFetched() {
        XCTAssertTrue(OpeningTitle.reservesCover(age: 0))
        XCTAssertTrue(OpeningTitle.reservesCover(age: OpeningTitle.coverWait - 0.1))
        XCTAssertFalse(OpeningTitle.reservesCover(age: OpeningTitle.coverWait + 0.1))
        // A kept card holds it while the lookup runs: never moving the
        // words left at `coverWait` and back when a slow cover comes. It
        // gives up on the wall clock instead (`coverGivenUp`, below).
        XCTAssertTrue(OpeningTitle.reservesCover(age: OpeningTitle.coverWait + 0.1, kept: true))
        XCTAssertTrue(OpeningTitle.reservesCover(age: 600, kept: true))
        XCTAssertEqual(OpeningTitle.keptCoverWait, 30)
    }

    /// D7: once a kept card has given up on its cover, a cover that comes
    /// later stays off it for the rest of the song; a new song starts over.
    @MainActor
    func testAKeptCardThatGaveUpOnItsCoverDoesNotTakeALateOne() {
        let memory = OpeningTitleMemory()
        let wait = OpeningTitle.keptCoverWait
        XCTAssertFalse(memory.coverGivenUp(track: 1, waiting: true, kept: false, wall: 100), "only a kept card")
        XCTAssertFalse(memory.coverGivenUp(track: 1, waiting: true, kept: true, wall: 100))
        XCTAssertFalse(memory.coverGivenUp(track: 1, waiting: true, kept: true, wall: 100 + wait - 1))
        XCTAssertTrue(memory.coverGivenUp(track: 1, waiting: true, kept: true, wall: 100 + wait + 0.1))
        XCTAssertTrue(memory.coverGivenUp(track: 1, waiting: false, kept: true, wall: 100 + wait + 5), "the late cover stays off")
        XCTAssertFalse(memory.coverGivenUp(track: 2, waiting: true, kept: true, wall: 200), "a new song")
        // A cover that came in time is never given up.
        let inTime = OpeningTitleMemory()
        XCTAssertFalse(inTime.coverGivenUp(track: 3, waiting: true, kept: true, wall: 10))
        XCTAssertFalse(inTime.coverGivenUp(track: 3, waiting: false, kept: true, wall: 10 + wait + 10))
        // Joined (or seeked) far into a song: the wait counts from when the
        // card was first seen waiting, not from the card's start.
        let joined = OpeningTitleMemory()
        XCTAssertFalse(joined.coverGivenUp(track: 4, waiting: true, kept: true, wall: 500))
        XCTAssertFalse(joined.coverGivenUp(track: 4, waiting: false, kept: true, wall: 501), "the cover a second later shows")
    }

    // MARK: The floating title card, in a window of its own

    func testTheCardStartsJustAboveTheLyricsCentred() {
        let area = CGRect(x: 0, y: 70, width: 1512, height: 874)
        let box = CGRect(x: 338, y: 94, width: 836, height: 202)
        let card = FloatingTitleFrame.start(.standard, box: box, area: area, textSize: 44)
        XCTAssertEqual(card.midX, box.midX, accuracy: 0.5)
        XCTAssertEqual(card.minY, box.maxY + FloatingTitleFrame.gap, accuracy: 0.5, "just above the box")
        XCTAssertEqual(card.size, FloatingTitleFrame.defaultSize(textSize: 44))
        XCTAssertFalse(card.intersects(box))
        // No room above a box at the top: below it instead, still on the area.
        let high = CGRect(x: 338, y: area.maxY - 202, width: 836, height: 202)
        let under = FloatingTitleFrame.start(.standard, box: high, area: area, textSize: 44)
        XCTAssertEqual(under.maxY, high.minY - FloatingTitleFrame.gap, accuracy: 0.5)
        XCTAssertTrue(area.contains(under))
    }

    func testTheOldRowsPlaceBecomesTheCardsStart() {
        let start = FloatingTitleFrame.Start(row: OpeningTitle.RowPlacement(centre: 0.2, bottom: true, scale: 1.3))
        XCTAssertEqual(start, FloatingTitleFrame.Start(centre: 0.2, below: true, scale: 1.3))
        let area = CGRect(x: 0, y: 70, width: 1512, height: 874)
        let box = CGRect(x: 338, y: 400, width: 836, height: 202)
        let card = FloatingTitleFrame.start(start, box: box, area: area, textSize: 44)
        XCTAssertEqual(card.midX, box.minX + 0.2 * box.width, accuracy: 0.5, "across the box where the row was")
        XCTAssertEqual(card.maxY, box.minY - FloatingTitleFrame.gap, accuracy: 0.5, "below it, where the row was at the foot")
        XCTAssertEqual(card.height, FloatingTitleFrame.defaultSize(textSize: 44, scale: 1.3).height)
        XCTAssertEqual(FloatingTitleFrame.Start(encoded: start.encoded), start)
        XCTAssertNil(FloatingTitleFrame.Start(encoded: [1]))
    }

    func testTheCardIsStackedUntilItIsTooSmall() {
        let standard = FloatingTitleFrame.layout(for: FloatingTitleFrame.defaultSize(textSize: 44))
        XCTAssertTrue(standard.stacked, "the default card is the desktop's stacked card")
        XCTAssertGreaterThanOrEqual(standard.nominal, FloatingTitleFrame.minimumStackedTitle)
        // The line: the height at which the stacked title reaches its minimum.
        let line = FloatingTitleFrame.minimumStackedTitle * OpeningTitle.coverShare(compact: false) / FloatingTitleFrame.fill
        XCTAssertTrue(FloatingTitleFrame.layout(for: CGSize(width: 600, height: line + 1)).stacked, "stacked above it")
        XCTAssertFalse(FloatingTitleFrame.layout(for: CGSize(width: 600, height: line - 1)).stacked, "one row below it")
        // Too narrow for the stacked words, however tall: one row.
        XCTAssertFalse(FloatingTitleFrame.layout(for: CGSize(width: 90, height: 200)).stacked)
        // Resizing scales it.
        let small = FloatingTitleFrame.layout(for: CGSize(width: 400, height: 60))
        let large = FloatingTitleFrame.layout(for: CGSize(width: 800, height: 120))
        XCTAssertEqual(large.nominal, small.nominal * 2, accuracy: 0.001)
        let row = FloatingTitleFrame.layout(for: CGSize(width: 600, height: 28))
        XCTAssertEqual(row.rowBase * OpeningTitle.rowCover, 28 * FloatingTitleFrame.fill, accuracy: 0.001,
                       "the row's cover fills the card's height")
        XCTAssertLessThanOrEqual(FloatingTitleFrame.minimumSize.height, line, "small enough to reach the row")
    }

    @MainActor
    func testDraggingTheCardOnThePictureMovesItFreely() {
        let area = CGRect(x: 0, y: 70, width: 1512, height: 874)
        let start = CGRect(x: 400, y: 400, width: 316, height: 70)
        // A quarter-size picture: 10 points on it are 40 on the desktop; y runs down there.
        let moved = FloatingTitleHandles.dragged(start, translation: CGSize(width: 10, height: -20), scale: 0.25,
                                                 resizing: false, area: area)
        XCTAssertEqual(moved.origin, CGPoint(x: 440, y: 480))
        XCTAssertEqual(moved.size, start.size)
        let resized = FloatingTitleHandles.dragged(start, translation: CGSize(width: -60, height: -20), scale: 0.25,
                                                   resizing: true, area: area)
        XCTAssertEqual(resized.width, FloatingTitleFrame.minimumSize.width, "no smaller than the least")
        XCTAssertEqual(resized.maxY, start.maxY, "the top left stays put")
        XCTAssertEqual(resized.height, FloatingTitleFrame.minimumSize.height)
        let far = FloatingTitleHandles.dragged(start, translation: CGSize(width: 9_000, height: 0), scale: 1,
                                               resizing: false, area: area)
        XCTAssertEqual(far.maxX, area.maxX, "kept on the display")
    }

    func testTheRowPlacementIsReadForTheMigration() throws {
        let name = "OpeningTitleRow-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(OpeningTitle.RowPlacement.stored(defaults).isStandard)
        let placed = OpeningTitle.RowPlacement(centre: 0.2, bottom: true, scale: 1.3)
        placed.store(defaults)
        XCTAssertEqual(OpeningTitle.RowPlacement.stored(defaults), placed)
        defaults.set(9.0, forKey: OpeningTitle.RowPlacement.scaleKey)
        XCTAssertEqual(OpeningTitle.RowPlacement.stored(defaults).scale, OpeningTitle.RowPlacement.scales.upperBound)
        OpeningTitle.RowPlacement.reset(defaults)
        XCTAssertTrue(OpeningTitle.RowPlacement.stored(defaults).isStandard)
    }

    // MARK: Title strength

    func testTitleStrengthSetsWhereAKeptCardRests() throws {
        let saved = UserDefaults.standard.object(forKey: OpeningTitle.strengthKey)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: OpeningTitle.strengthKey) }
            else { UserDefaults.standard.removeObject(forKey: OpeningTitle.strengthKey) }
        }
        UserDefaults.standard.removeObject(forKey: OpeningTitle.strengthKey)
        let kept = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 14), keep: true))
        let rested = kept.restsFrom + OpeningTitle.restEase + 1
        XCTAssertEqual(try XCTUnwrap(OpeningTitle.phase(kept, at: rested)).opacity, 1, accuracy: 1e-9,
                       "solid by default since November 2026")
        for (set, expected) in [(1.0, 1.0), (0.3, 0.3), (0.8, 0.8), (0.05, 0.3), (4.0, 1.0)] {
            UserDefaults.standard.set(set, forKey: OpeningTitle.strengthKey)
            XCTAssertEqual(try XCTUnwrap(OpeningTitle.phase(kept, at: rested)).opacity, expected, accuracy: 1e-9, "\(set)")
            XCTAssertEqual(try XCTUnwrap(OpeningTitle.phase(kept, at: kept.settled + 0.1)).opacity, 1, accuracy: 1e-9,
                           "full strength before it rests")
        }
        // A card staying for want of lyrics keeps its own rest.
        let staying = OpeningTitle.staying()
        let late = staying.restsFrom + OpeningTitle.restEase + 1
        XCTAssertEqual(try XCTUnwrap(OpeningTitle.phase(staying, at: late)).opacity, OpeningTitle.restOpacity, accuracy: 1e-9)
    }

    /// Settings › Text › Song title: one choice over the two stored
    /// switches, reading every state they can be in (26 Nov 2026).
    func testSongTitleChoiceReadsBothSwitches() {
        XCTAssertEqual(SongTitleShowing(shows: false, keeps: false), .off)
        XCTAssertEqual(SongTitleShowing(shows: false, keeps: true), .off)
        XCTAssertEqual(SongTitleShowing(shows: true, keeps: false), .atStart)
        XCTAssertEqual(SongTitleShowing(shows: true, keeps: true), .wholeSong)
        XCTAssertEqual(SongTitleShowing.allCases.map(\.title), ["Off", "At the start", "Always"])
    }
}
