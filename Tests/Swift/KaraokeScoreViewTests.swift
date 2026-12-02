import SwiftUI
import XCTest
@testable import VersoCustom

/// The karaoke score's on-screen pieces: held notes, tonight's ranges and
/// the night stats' maths, the layouts, the motion curves at key times, and
/// when the card and the stats show. All synthetic; nothing is heard.
@MainActor
final class KaraokeScoreViewTests: XCTestCase {
    private func points(_ midis: [Double?], from start: Double = 0, step: Double = 0.01) -> [KaraokeLiveState.Point] {
        midis.enumerated().map { .init(time: start + Double($0.offset) * step, cents: $0.element.map { _ in 0 }, midi: $0.element) }
    }

    // MARK: Curves

    func testEasingCurvesMatchTheAppTokens() {
        XCTAssertEqual(Easing.easeOut(0), 0)
        XCTAssertEqual(Easing.easeOut(1), 1)
        XCTAssertEqual(Easing.easeIn(0), 0)
        XCTAssertEqual(Easing.easeIn(1), 1)
        XCTAssertEqual(Easing.easeOut(-1), 0)
        XCTAssertEqual(Easing.easeOut(2), 1)
        // easeOut (0.22, 1, 0.36, 1) is mostly there by half way; easeIn (0.3, 0, 1, 1) has barely begun.
        XCTAssertGreaterThan(Easing.easeOut(0.5), 0.9)
        XCTAssertLessThan(Easing.easeIn(0.5), 0.4)
        var last = 0.0
        for k in 1...20 {
            let y = Easing.easeOut(Double(k) / 20)
            XCTAssertGreaterThanOrEqual(y, last)
            last = y
        }
    }

    func testMotionProgressAndReduceMotion() {
        let motion = KaraokeMotion(age: 0.5)
        XCTAssertEqual(motion.progress(0.6, 0.3), 0, "not started")
        XCTAssertEqual(KaraokeMotion(age: 0.9).progress(0.6, 0.3), 1, accuracy: 1e-9)
        XCTAssertEqual(KaraokeMotion(age: 1.05).progress(0.6, 0.45, settle: true), 1, accuracy: 1e-9, "settle ends at its duration")
        XCTAssertLessThan(KaraokeMotion(age: 0.8).progress(0.6, 0.45, settle: true), 1)
        XCTAssertEqual(KaraokeMotion.settled.progress(5, 1), 1)
        // Reduce Motion: everything together over 180 ms, no rise.
        let reduced = KaraokeMotion(age: 0.09, reduced: true)
        XCTAssertEqual(reduced.progress(1.5, 0.3), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KaraokeMotion(age: 0.18, reduced: true).progress(2.15, 0.3), 1)
        XCTAssertEqual(reduced.rise(0, 24), 0)
        XCTAssertEqual(motion.rise(0.25, 24), 18)
    }

    func testExitCurves() {
        let start = KaraokeExit(age: 0)
        XCTAssertEqual(start.content, 1)
        XCTAssertEqual(start.scrim, 1)
        XCTAssertEqual(KaraokeExit(age: 0.1).scrim, 1, "the scrim follows 100 ms later")
        XCTAssertEqual(KaraokeExit(age: 0.25).content, 0, accuracy: 1e-9)
        XCTAssertEqual(KaraokeExit(age: 0.25).lift, 12, accuracy: 1e-9)
        XCTAssertEqual(KaraokeExit(age: 0.45).scrim, 0, accuracy: 1e-9)
        XCTAssertFalse(KaraokeExit(age: 0.44).done)
        XCTAssertTrue(KaraokeExit(age: 0.45).done)
        XCTAssertTrue(KaraokeExit(age: 0.18, reduced: true).done, "Reduce Motion: one 180 ms fade")
        XCTAssertEqual(KaraokeExit(age: 0.09, reduced: true).content, KaraokeExit(age: 0.09, reduced: true).scrim)
        XCTAssertEqual(KaraokeExit(age: 0.2, reduced: true).lift, 0)
        XCTAssertFalse(KaraokeExit().done)
    }

    func testCardTimelineAtKeyTimes() throws {
        typealias T = KaraokeCardTimeline
        let card = KaraokeEndCardDrawing(card: KaraokeScoreFixture.card(mics: 2), motion: KaraokeMotion(age: 0))
        XCTAssertEqual(card.scrim, 0)
        XCTAssertEqual(KaraokeEndCardDrawing(card: card.card, motion: KaraokeMotion(age: 0.4)).scrim, 1, accuracy: 1e-9)
        // The score counts 0 → total over 1.2 s from 0.3 s; "/100" lands at 1.45 s; the row lights last.
        XCTAssertEqual(KaraokeMotion(age: 0.3).progress(T.countUp.start, T.countUp.duration), 0)
        XCTAssertEqual(KaraokeMotion(age: 1.5).progress(T.countUp.start, T.countUp.duration), 1, accuracy: 1e-9)
        XCTAssertEqual(KaraokeMotion(age: 1.45).progress(T.slash.start, T.slash.duration, settle: true), 0)
        XCTAssertEqual(KaraokeMotion(age: 1.75).progress(T.slash.start, T.slash.duration, settle: true), 1, accuracy: 1e-9)
        XCTAssertEqual(T.light.start + T.light.duration, T.settled, accuracy: 1e-9, "everything in by 2.45 s")
        // Row 5 starts 4 × 70 ms after row 1.
        XCTAssertEqual(T.rowsStart + 4 * T.rowStagger, 0.98, accuracy: 1e-9)
        // It holds 6 s, then leaves; gone 450 ms later.
        XCTAssertNil(KaraokeInterlude.card(clock: -0.1, reduced: false))
        XCTAssertNil(try XCTUnwrap(KaraokeInterlude.card(clock: T.exitAt - 0.01, reduced: false)).exit.age)
        XCTAssertEqual(try XCTUnwrap(KaraokeInterlude.card(clock: T.exitAt + 0.1, reduced: false)).exit.age ?? 0, 0.1,
                       accuracy: 1e-9)
        XCTAssertNil(KaraokeInterlude.card(clock: T.exitAt + KaraokeExit.clear, reduced: false))
        XCTAssertNil(KaraokeInterlude.card(clock: T.exitAt + 0.18, reduced: true))
        XCTAssertEqual(KaraokeScoreView.cardOpacity(time: 12, cardStart: 10, hasResult: true), 1)
    }

    func testStripPresenceAndHeadMotion() {
        typealias T = KaraokeStripTimeline
        XCTAssertEqual(T.presence(appearAge: -1, leaveAge: -20, reduced: false).opacity, 0)
        XCTAssertEqual(T.presence(appearAge: 0, leaveAge: -20, reduced: false).x, -48)
        XCTAssertEqual(T.presence(appearAge: 0.3, leaveAge: -20, reduced: false).opacity, 1, accuracy: 1e-9)
        XCTAssertEqual(T.presence(appearAge: 0.45, leaveAge: -20, reduced: false).x, 0, accuracy: 1e-9)
        let leaving = T.presence(appearAge: 30, leaveAge: 0.25, reduced: false)
        XCTAssertEqual(leaving.opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(leaving.x, -32, accuracy: 1e-9)
        // Reduce Motion: a 180 ms fade, no slide.
        XCTAssertEqual(T.presence(appearAge: 0.09, leaveAge: -20, reduced: true).opacity, 0.5, accuracy: 1e-9)
        XCTAssertEqual(T.presence(appearAge: 0.09, leaveAge: -20, reduced: true).x, 0)
        XCTAssertEqual(T.presence(appearAge: 30, leaveAge: 0.18, reduced: true).opacity, 0)
        // A voice entering pops from 40 %; Reduce Motion shows it whole.
        XCTAssertEqual(T.pop(age: 0, reduced: false), 0.4, accuracy: 1e-9)
        XCTAssertEqual(T.pop(age: 0.28, reduced: false), 1, accuracy: 1e-9)
        XCTAssertEqual(T.pop(age: 0, reduced: true), 1)
        XCTAssertEqual(T.pop(age: nil, reduced: false), 1)
        // Chevrons: in over 120 ms, out over 160 ms.
        XCTAssertEqual(T.chevron(outside: 0, back: nil, reduced: false), 0)
        XCTAssertEqual(T.chevron(outside: 0.12, back: nil, reduced: false), 1, accuracy: 1e-9)
        XCTAssertEqual(T.chevron(outside: nil, back: 0, reduced: false), 1)
        XCTAssertEqual(T.chevron(outside: nil, back: 0.16, reduced: false), 0, accuracy: 1e-9)
        XCTAssertEqual(T.chevron(outside: nil, back: nil, reduced: false), 0)
        XCTAssertEqual(T.chevron(outside: 0.09, back: nil, reduced: true), 0.5, accuracy: 1e-9)
    }

    func testVoicesEnteringAndLeavingTheWindow() throws {
        // Quiet for 2 s, then a voice: it entered at 2.0 s.
        let trail = points([Double?](repeating: nil, count: 200) + [Double?](repeating: 60, count: 20))
        XCTAssertEqual(try XCTUnwrap(KaraokeStripDrawing.entered(trail)), 2.0, accuracy: 1e-9)
        // A short breath (0.3 s) isn't entering.
        let breath = points([Double?](repeating: 60, count: 50) + [Double?](repeating: nil, count: 30)
                            + [Double?](repeating: 62, count: 10))
        XCTAssertNil(KaraokeStripDrawing.entered(breath))
        XCTAssertNil(KaraokeStripDrawing.entered(points([nil, nil])))
        // Above the window for the last 0.05 s; then back in 0.1 s ago.
        let out = points([Double?](repeating: 60, count: 10) + [Double?](repeating: 90, count: 6))
        let away = KaraokeStripDrawing.outside(out, low: 48, high: 78, now: 0.15)
        XCTAssertEqual(try XCTUnwrap(away.outside), 0.05, accuracy: 1e-9)
        XCTAssertNil(away.back)
        let back = points([Double?](repeating: 90, count: 6) + [Double?](repeating: 60, count: 10))
        let returned = KaraokeStripDrawing.outside(back, low: 48, high: 78, now: 0.15)
        XCTAssertNil(returned.outside)
        XCTAssertEqual(try XCTUnwrap(returned.back), 0.10, accuracy: 1e-9)
    }

    func testStripLayout() {
        let rect = KaraokeStripDrawing.rect(in: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(rect.minX, 67.2, accuracy: 1e-6)
        XCTAssertEqual(rect.maxX, 633.6, accuracy: 1e-6)
        XCTAssertEqual(rect.minY, 54, accuracy: 1e-6)
        XCTAssertEqual(rect.maxY, 664.2, accuracy: 1e-6)
        XCTAssertEqual(rect.height / CGFloat(KaraokeViewFollow.span), 20.34, accuracy: 0.01, "a lane is about 20 px")
    }

    // MARK: Held notes and ranges

    func testHeldNotes() throws {
        // A steady 0.3 s on G3 (55): one bar on its lane.
        let steady = KaraokeHeldNotes.bars(points([Double?](repeating: 55.1, count: 30)))
        XCTAssertEqual(steady.count, 1)
        XCTAssertEqual(steady.first?.lane, 55)
        // Too short (0.08 s): none.
        XCTAssertTrue(KaraokeHeldNotes.bars(points([Double?](repeating: 55, count: 9))).isEmpty)
        // Vibrato (±35 cents at 5.6 Hz) wobbles: no bar once it gets going.
        let vibrato = (0..<60).map { Double?(64 + 0.35 * sin(2 * .pi * 5.6 * Double($0) * 0.01)) }
        XCTAssertTrue(KaraokeHeldNotes.bars(points(vibrato)).allSatisfy { $0.end - $0.start < 0.3 })
        // A leap: two bars, one per note.
        let leap = KaraokeHeldNotes.bars(points([Double?](repeating: 48, count: 20) + [Double?](repeating: 60, count: 20)))
        XCTAssertEqual(leap.map(\.lane), [48, 60])
        // Unvoiced frames break a bar.
        XCTAssertEqual(KaraokeHeldNotes.bars(points([Double?](repeating: 50, count: 15) + [nil]
                                                     + [Double?](repeating: 50, count: 15))).count, 2)
    }

    /// A note held between two semitones keeps its lane as it goes on.
    func testABarKeepsItsLane() {
        let drifting = (0..<80).map { Double?(54.46 + 0.1 * min(1, Double($0) / 40)) }
        let lanes = Set((20...80).compactMap { KaraokeHeldNotes.bars(points(Array(drifting.prefix($0)))).first?.lane })
        XCTAssertEqual(lanes, [54])
    }

    /// A held note on the strip is drawn the same until it leaves it, even
    /// in one long breath that wanders between lanes.
    func testWhatIsDrawnStaysDrawn() {
        let scorer = KaraokeScorer(lines: [])
        var last = [Int: Int](), changed = 0, bars = 0, wasGrowing = 0
        for k in 0..<1000 {
            let midi = 56 + 1.4 * sin(Double(k) * 0.013) + 0.5 * sin(Double(k) * 0.031)
            scorer.add(KaraokeFrame(time: Double(k) / 100, hz: k % 450 < 20 ? nil : KaraokePitch.hz(midi: midi), rms: 0.1))
            guard k > 100, k % 3 == 0 else { continue }
            let trail = scorer.live.trail
            var lanes = [Int: Int]()
            let found = KaraokeHeldNotes.bars(trail)
            // The bar still being sung may yet move to the next lane.
            let growing = found.last.map { Int((($0.last == trail.count - 1 ? $0.start : trail[trail.count - 1].time) * 100).rounded()) } ?? k
            for bar in found {
                bars += 1
                for index in bar.first...bar.last { lanes[Int((trail[index].time * 100).rounded())] = bar.lane }
            }
            let oldest = max(0, k - Int(KaraokeStripDrawing.Layout.seconds * 100) + 1)
            for old in oldest..<max(oldest, min(k - 30, growing, wasGrowing)) where !last.isEmpty && last[old] != lanes[old] {
                changed += 1
            }
            last = lanes
            wasGrowing = growing
        }
        XCTAssertGreaterThan(bars, 100)
        XCTAssertEqual(changed, 0)
    }

    /// Through a breath the dot stays by its last note, inside the strip.
    func testTheDotRestsWhereTheVoiceWas() {
        let rect = CGRect(x: 0, y: 100, width: 10, height: 200)
        let y = { (midi: Double) in CGFloat(200 - (midi - 60) * 10) }
        XCTAssertEqual(KaraokeStripDrawing.restingY([], rect: rect, y: y), 200)
        XCTAssertEqual(KaraokeStripDrawing.restingY(points([64, 64, nil, nil]), rect: rect, y: y), 160)
        XCTAssertEqual(KaraokeStripDrawing.restingY(points([90, nil]), rect: rect, y: y), 100)
    }

    /// Blips between leaps aren't notes; a note, a glide and a held leap are.
    func testTheStripDropsBlipsOnly() {
        let held = [Double?](repeating: 55, count: 20), blip = [Double?](repeating: 67, count: 3)
        let steady = KaraokeSteadyTrail.steady(points(held + blip + held))
        // Gone, and the note it cut is whole again.
        XCTAssertEqual(steady.map(\.midi), held + [55, 55, 55] + held)
        // Between two different notes it leaves its gap.
        let apart = [Double?](repeating: 60, count: 20)
        XCTAssertEqual(KaraokeSteadyTrail.steady(points(held + blip + apart)).map(\.midi), held + [nil, nil, nil] + apart)
        let leap = points(held + [Double?](repeating: 67, count: 8))
        XCTAssertEqual(KaraokeSteadyTrail.steady(leap), leap)
        let glide = points((0..<24).map { Double?(50 + Double($0) * 0.5) })
        XCTAssertEqual(KaraokeSteadyTrail.steady(glide), glide)
    }

    func testRangesAndTheSharedScale() {
        let lead = KaraokeNoteRange(low: 48, high: 62), alto = KaraokeNoteRange(low: 60, high: 74)
        XCTAssertEqual(lead.text, "C3–D4")
        XCTAssertEqual(KaraokeNoteRange(low: 61, high: 66).text, "C♯4–F♯4")
        XCTAssertEqual(lead.union(alto), KaraokeNoteRange(low: 48, high: 74))
        XCTAssertEqual(KaraokeNoteRange(low: 70, high: 50), KaraokeNoteRange(low: 50, high: 70))
        XCTAssertEqual(KaraokeNoteRange.scale([lead, alto, .init(low: 52, high: 65)]), KaraokeNoteRange(low: 48, high: 84),
                       "C3–C6")
        XCTAssertEqual(KaraokeNoteRange.scale([]), KaraokeNoteRange(low: 48, high: 84))
        XCTAssertEqual(KaraokeNoteRange.scale([.init(low: 60, high: 60)]), KaraokeNoteRange(low: 60, high: 72),
                       "at least an octave")
        XCTAssertEqual(KaraokeNoteName.name(60), "C4")
        XCTAssertEqual(KaraokeNoteName.name(midi: 54.6), "G3")
    }

    func testTonightsRangesComeFromTheMicsThatSang() throws {
        var ranges = KaraokeNightRanges()
        var board = KaraokeLiveBoard()
        var low = KaraokeLiveState(), high = KaraokeLiveState(), idle = KaraokeLiveState()
        low.trail = points([Double?](repeating: 48, count: 20) + [Double?](repeating: 55, count: 20))
        high.trail = points([Double?](repeating: 67, count: 30))
        idle.trail = points([Double?](repeating: 40, count: 30))
        board.mics = [KaraokeMicLive(id: "a", index: 0, name: "Lead", state: low),
                      KaraokeMicLive(id: "b", index: 1, name: "Alto", state: high),
                      KaraokeMicLive(id: "c", index: 2, name: "Bass", state: idle)]
        ranges.observe(board)
        ranges.observe(board)
        XCTAssertEqual(ranges.song["a"], KaraokeNoteRange(low: 48, high: 55))
        var quiet = KaraokeScoreFixture.score(80)
        quiet.details.voicedShare = 0.05
        let result = try XCTUnwrap(KaraokeSongResult(mics: [.init(id: "a", index: 0, name: "Lead", score: KaraokeScoreFixture.score(90)),
                                                            .init(id: "b", index: 1, name: "Alto", score: KaraokeScoreFixture.score(92)),
                                                            .init(id: "c", index: 2, name: "Bass", score: quiet)]))
        ranges.commit(result)
        ranges.commit(result)
        XCTAssertEqual(ranges.tonight["Lead"], KaraokeNoteRange(low: 48, high: 55))
        XCTAssertEqual(ranges.tonight["Alto"], KaraokeNoteRange(low: 67, high: 67))
        XCTAssertNil(ranges.tonight["Bass"], "a mic that didn't sing adds nothing")
        XCTAssertEqual(ranges.micIndex["Alto"], 1)
        // The next song widens Lead's range; a new night starts over.
        ranges.beginSong()
        XCTAssertTrue(ranges.song.isEmpty)
        var lower = KaraokeLiveState()
        lower.trail = points([Double?](repeating: 45, count: 20))
        board.mics = [KaraokeMicLive(id: "a", index: 0, name: "Lead", state: lower)]
        ranges.observe(board)
        ranges.commit(try XCTUnwrap(KaraokeSongResult(mics: [.init(id: "a", index: 0, name: "Lead",
                                                                   score: KaraokeScoreFixture.score(88))])))
        XCTAssertEqual(ranges.tonight["Lead"], KaraokeNoteRange(low: 45, high: 55))
        ranges.startNight()
        XCTAssertEqual(ranges, KaraokeNightRanges())
    }

    // MARK: Night stats

    private typealias F = KaraokeScoreFixture

    func testNightStatsMaths() throws {
        let entries = [F.entry(95, "A", ["Lead"], F.daysAgo(8)),
                       F.entry(97, "B", ["Lead", "Alto"], F.daysAgo(8)),
                       F.entry(80, "C", ["Lead"], F.daysAgo(40)),            // past 30 days: left out
                       F.entry(84, "D", ["Lead", "Alto"], F.now.addingTimeInterval(-3000)),
                       F.entry(99, "E", ["Alto"], F.now.addingTimeInterval(-600)),
                       F.entry(70, "F", ["Bass"], F.now.addingTimeInterval(-1200))]
        var ranges = KaraokeNightRanges()
        ranges.commit(try XCTUnwrap(KaraokeSongResult(mics: [.init(id: "b", index: 1, name: "Alto", score: F.score(99))])))
        let stats = try XCTUnwrap(KaraokeNightStats.make(entries: entries, now: F.now, tonightSince: F.tonight, ranges: ranges,
                                                         upNext: "  Neon Harbour "))
        XCTAssertEqual(stats.songsTonight, 3)
        XCTAssertEqual(stats.upNext, "Neon Harbour")
        XCTAssertEqual(stats.singers.map(\.name), ["Alto", "Lead", "Bass"], "Alto's mic first, then by first song tonight")
        let lead = try XCTUnwrap(stats.singers.first { $0.name == "Lead" })
        XCTAssertEqual(lead.songs, 3)
        XCTAssertEqual(lead.tonight, 1)
        XCTAssertEqual(lead.best, 97)
        XCTAssertFalse(lead.bestTonight)
        XCTAssertNil(lead.upFrom)
        XCTAssertEqual(lead.average, 92, "(95 + 97 + 84) / 3 = 92")
        XCTAssertEqual(lead.bestDate, F.daysAgo(8))
        let alto = try XCTUnwrap(stats.singers.first { $0.name == "Alto" })
        XCTAssertEqual(alto.best, 99)
        XCTAssertTrue(alto.bestTonight)
        XCTAssertEqual(alto.upFrom, 97, "New, up from 97")
        XCTAssertEqual(alto.average, 93, "(97 + 84 + 99) / 3 = 93.3")
        let bass = try XCTUnwrap(stats.singers.first { $0.name == "Bass" })
        XCTAssertTrue(bass.bestTonight, "a first song is set tonight")
        XCTAssertNil(bass.upFrom, "nothing to be up from")
        XCTAssertEqual(stats.scale, KaraokeNoteRange(low: 48, high: 84), "no ranges yet: C3–C6")
        XCTAssertEqual(stats.singers.map(\.colourIndex), [1, 0, 2], "Alto on mic 2; the others take free colours")
        // A tie doesn't beat the old best.
        let tie = try XCTUnwrap(KaraokeNightStats.singer("Lead", entries: KaraokeRanking.ranked(
            [F.entry(90, "A", ["Lead"], F.daysAgo(2)), F.entry(90, "B", ["Lead"], F.now)]), tonightSince: F.tonight,
            range: nil, colourIndex: 0))
        XCTAssertFalse(tie.bestTonight)
        XCTAssertNil(tie.upFrom)
    }

    func testWhenTheNightStatsShow() {
        let one = [F.entry(90, "A", ["Lead"], F.now)]
        XCTAssertNil(KaraokeNightStats.make(entries: one, now: F.now, tonightSince: F.tonight, ranges: .init(), upNext: nil),
                     "one song tonight: no stats")
        let older = one + [F.entry(90, "B", ["Lead"], F.daysAgo(2))]
        XCTAssertNil(KaraokeNightStats.make(entries: older, now: F.now, tonightSince: F.tonight, ranges: .init(), upNext: nil),
                     "an older song isn't tonight's")
        XCTAssertNil(KaraokeNightStats.make(entries: older, now: F.now, tonightSince: nil, ranges: .init(), upNext: nil))
        let two = one + [F.entry(85, "C", ["Alto"], F.now)]
        XCTAssertNotNil(KaraokeNightStats.make(entries: two, now: F.now, tonightSince: F.tonight, ranges: .init(), upNext: nil))
        XCTAssertFalse(KaraokeInterlude.statsAllowed(scoring: false, songsTonight: 4))
        XCTAssertFalse(KaraokeInterlude.statsAllowed(scoring: true, songsTonight: 1))
        XCTAssertTrue(KaraokeInterlude.statsAllowed(scoring: true, songsTonight: 2))
        // On the card's clock: once the card has cleared, and only when allowed.
        let start = KaraokeInterlude.statsStart
        XCTAssertEqual(start, KaraokeCardTimeline.exitAt + KaraokeExit.clear, accuracy: 1e-9)
        XCTAssertNil(KaraokeInterlude.statsAge(clock: start - 0.01, allowed: true))
        XCTAssertEqual(KaraokeInterlude.statsAge(clock: start + 1, allowed: true) ?? -1, 1, accuracy: 1e-9)
        XCTAssertNil(KaraokeInterlude.statsAge(clock: start + 1, allowed: false))
        XCTAssertNil(KaraokeInterlude.statsAge(clock: nil, allowed: true))
    }

    func testNightStatsWords() {
        XCTAssertEqual(KaraokeNightStats.day(F.now, locale: F.locale, timeZone: F.timeZone), "Sunday 30 November")
        XCTAssertEqual(KaraokeNightStats.shortDay(F.daysAgo(8), locale: F.locale, timeZone: F.timeZone), "Sat 22 Nov")
        XCTAssertEqual(KaraokeNightStats.soFar(7), "seven songs so far")
        XCTAssertEqual(KaraokeNightStats.soFar(25), "25 songs so far")
        XCTAssertEqual(KaraokeNightStats.tonightLine(1), "1 song tonight")
        XCTAssertEqual(KaraokeNightStats.tonightLine(3), "3 songs tonight")
    }

    func testColumnsFitOneToFourSingers() {
        typealias D = KaraokeNightStatsDrawing
        XCTAssertTrue(D.columns(count: 0).isEmpty)
        let one = D.columns(count: 1)
        XCTAssertEqual(one.map(\.width), [762], "no wider than two singers' columns")
        let two = D.columns(count: 2)
        XCTAssertEqual(two.map(\.width), [762, 762])
        XCTAssertEqual(two[1].x, 858)
        XCTAssertEqual(two[1].x + two[1].width, 1620, "two fill the width")
        let three = D.columns(count: 3)
        XCTAssertEqual(three.map(\.width), [476, 476, 476])
        XCTAssertEqual(three.map(\.x), [0, 572, 1144])
        XCTAssertEqual(D.typeScale(width: 476), 1)
        let four = D.columns(count: 4)
        XCTAssertEqual(four[3].x + four[3].width, 1620, accuracy: 1e-6)
        XCTAssertEqual(D.typeScale(width: four[0].width), 333 / 476, accuracy: 1e-6, "four: the type scales down")
        // A narrower screen (4:3 at 1080 px tall, 1440 wide) still fits.
        let narrow = D.columns(count: 3, width: 1440 - 300)
        XCTAssertEqual(narrow.last.map { $0.x + $0.width } ?? 0, 1140, accuracy: 1e-6)
    }

    // MARK: The end card

    func testEndCardData() throws {
        let duet = F.card(mics: 2)
        XCTAssertEqual(duet.total, 96)
        XCTAssertEqual(duet.singers.map(\.name), ["Lead", "Alto"])
        XCTAssertEqual(duet.singers.map(\.colourIndex), [0, 1])
        XCTAssertEqual(duet.song, "City Lights")
        XCTAssertEqual(duet.rank, 3)
        XCTAssertEqual(duet.placeLine, "No. 3 of the last thirty days")
        XCTAssertEqual(duet.rows.count, 5)
        XCTAssertEqual(duet.rows.map(\.score), [98, 97, 96, 94, 91])
        XCTAssertEqual(duet.rows[2].isNew, true)
        XCTAssertEqual(duet.rows.map(\.tonight), [false, false, true, true, false])
        XCTAssertEqual(duet.rows[0].detail, "Alto · Sat 22 Nov")
        XCTAssertEqual(duet.rows[3].detail, "Lead & Alto")
        XCTAssertEqual(duet.footnote, "Performance score · no melody data")
        XCTAssertEqual(F.card(mics: 2, melody: true).footnote, "Performance score · melody estimated from the song")
        XCTAssertEqual(F.card(mics: 1).total, 97)
        XCTAssertEqual(F.card(mics: 1).rank, 3, "97 ties Midnight Ferry's 97: the earlier ranks first")
    }

    // MARK: The clock between songs

    func testInterludeClockCountsOnlyTheStill() {
        var clock = KaraokeInterludeClock()
        clock.update(song: "a", playing: true, wall: 100)
        XCTAssertEqual(clock.held(at: 150), 0)
        clock.update(song: "a", playing: false, wall: 150)
        XCTAssertEqual(clock.held(at: 153), 3)
        clock.update(song: "a", playing: false, wall: 153)
        XCTAssertEqual(clock.held(at: 154), 4, "a repeated update doesn't restart it")
        clock.update(song: "a", playing: true, wall: 155)
        XCTAssertEqual(clock.held(at: 170), 5, "playing again: it holds what it had")
        XCTAssertNil(clock.sinceChange(at: 170))
        clock.update(song: "b", playing: true, wall: 171, clock: 9)
        XCTAssertEqual(clock.held(at: 180), 0, "a new song starts over")
        XCTAssertEqual(clock.sinceChange(at: 171.2) ?? -1, 0.2, accuracy: 1e-9)
        XCTAssertEqual(clock.lastClockAtChange, 9)
    }

    // MARK: The stage: card, stats and exits on one clock

    func testStagePlaysTheCardThenTheStatsWhileTheSongStandsStill() throws {
        let stage = KaraokeScoreStage(), night = KaraokeNight()
        let result = try XCTUnwrap(KaraokeSongResult(mics: [.init(id: "0", index: 0, name: "Lead", score: F.score(90))]))
        let entry = F.entry(90, "City Lights", ["Lead"], F.now)
        let entries = [entry, F.entry(85, "Paper Moon Radio", ["Alto"], F.now.addingTimeInterval(-900))]
        func feed(_ song: String, time: Double, playing: Bool, wall: Double, sung: Bool = true) {
            stage.feed(.init(song: song, lines: F.lines, time: time, playing: playing, wall: wall, cardStart: 30,
                             result: sung ? result : nil, entry: sung ? entry : nil, entries: entries,
                             tonightSince: F.tonight, now: F.now, upNext: "Neon Harbour"), night: night)
        }
        func frame(_ wall: Double, time: Double, live: Bool = true) -> (card: KaraokeCardState?, stats: KaraokeStatsState?) {
            let f = stage.frame(board: KaraokeLiveBoard(), time: time, wall: wall, listening: false, reduced: false, live: live)
            return (f.card, f.stats)
        }
        // Before its card: nothing.
        feed("a", time: 29, playing: true, wall: 100, sung: false)
        XCTAssertNil(frame(100, time: 29).card)
        // The song stops at its end with the card 1.6 s in (the model placed
        // it so); song time stands still, the wall clock carries the card on.
        feed("a", time: 31.6, playing: false, wall: 200)
        XCTAssertEqual(try XCTUnwrap(frame(200, time: 31.6).card).motion.age ?? -1, 1.6, accuracy: 1e-9)
        XCTAssertTrue(stage.moves(wall: 200.5, listening: false), "the count-up still runs while paused")
        XCTAssertTrue(stage.moves(wall: 205, listening: false), "awake through the hold, for the exit")
        XCTAssertNil(try XCTUnwrap(frame(205, time: 31.6).card).exit.age)
        let exiting = try XCTUnwrap(frame(200 + KaraokeCardTimeline.exitAt - 1.6 + 0.1, time: 31.6).card)
        XCTAssertEqual(exiting.exit.age ?? -1, 0.1, accuracy: 1e-9)
        // The card clears, then the stats come in.
        let statsWall = 200 + KaraokeInterlude.statsStart - 1.6
        XCTAssertNil(frame(statsWall + 0.2, time: 31.6).card)
        XCTAssertEqual(try XCTUnwrap(frame(statsWall + 0.2, time: 31.6).stats).motion.age ?? -1, 0.2, accuracy: 1e-9)
        XCTAssertEqual(frame(statsWall + 0.2, time: 31.6).stats?.stats.upNext, "Neon Harbour")
        XCTAssertTrue(stage.moves(wall: statsWall + 1, listening: false))
        XCTAssertFalse(stage.moves(wall: statsWall + 30, listening: false), "settled: no more frames")
        XCTAssertNotNil(frame(statsWall + 30, time: 31.6).stats, "held until the next song")
        // The next song: the scene fading out draws the stats leaving; the
        // new scene doesn't draw the last song's.
        feed("b", time: 0, playing: true, wall: 300, sung: false)
        XCTAssertEqual(try XCTUnwrap(frame(300.1, time: 0, live: false).stats).exit.age ?? -1, 0.1, accuracy: 1e-9)
        XCTAssertNil(frame(300.1, time: 0).stats)
        XCTAssertNil(frame(300.1, time: 0).card)
        XCTAssertNil(frame(300 + KaraokeExit.clear + 0.01, time: 0, live: false).stats, "gone")
        XCTAssertTrue(stage.moves(wall: 300.2, listening: false))
        // A pause mid-song doesn't move the card on.
        feed("b", time: 10, playing: false, wall: 310, sung: false)
        XCTAssertEqual(stage.clock.held(at: 400), 0)
        // A long outro still playing: the card, then no stats (not standing still).
        feed("c", time: 40, playing: true, wall: 500)
        XCTAssertNil(frame(500, time: 40).card, "cleared 8.9 s after its call")
        XCTAssertNil(frame(500, time: 40).stats, "the stats wait for the pause between songs")
        feed("c", time: 32, playing: true, wall: 501)
        XCTAssertNotNil(frame(501, time: 32).card)
    }

    /// The owner, 1 Dec 2026: "sometimes the pause happens on the next song
    /// ... does that still show the card". The card, up as the track moves
    /// on, stays over the next song while Karaoke holds that one paused.
    func testACardUpAsTheTrackMovesOnStaysWhileTheNextSongIsHeldPaused() throws {
        let stage = KaraokeScoreStage(), night = KaraokeNight()
        let result = try XCTUnwrap(KaraokeSongResult(mics: [.init(id: "0", index: 0, name: "Lead", score: F.score(90))]))
        let entry = F.entry(90, "City Lights", ["Lead"], F.now)
        func feed(_ song: String, time: Double, playing: Bool, wall: Double, sung: Bool = true) {
            stage.feed(.init(song: song, lines: F.lines, time: time, playing: playing, wall: wall,
                             cardStart: sung ? 30 : nil, result: sung ? result : nil, entry: sung ? entry : nil,
                             entries: [entry], tonightSince: F.tonight, now: F.now, upNext: nil), night: night)
        }
        func card(_ wall: Double, time: Double) -> KaraokeCardState? {
            stage.frame(board: KaraokeLiveBoard(), time: time, wall: wall, listening: false, reduced: false).card
        }
        // The card came in 2 s before the track ended; the track moves on by itself.
        feed("a", time: 30, playing: true, wall: 100)
        feed("a", time: 32, playing: true, wall: 102)
        XCTAssertNotNil(card(102, time: 32))
        // The next song plays a moment, then Karaoke's pause reaches it.
        feed("b", time: 0.1, playing: true, wall: 102.2, sung: false)
        feed("b", time: 0.4, playing: false, wall: 102.6, sung: false)
        let held = try XCTUnwrap(card(104, time: 0.4), "the last song's card stays over the paused next song")
        XCTAssertNil(held.exit.age)
        XCTAssertEqual(held.motion.age ?? -1, 2 + (104 - 102.2), accuracy: 1e-9, "its clock runs on from where it was")
        XCTAssertTrue(stage.moves(wall: 104, listening: false))
        // Play goes on: after the grace, it leaves.
        feed("b", time: 0.4, playing: true, wall: 106, sung: false)
        XCTAssertNil(try XCTUnwrap(card(107, time: 1.4)).exit.age, "within the grace")
        let leaving = try XCTUnwrap(card(106 + KaraokeScoreStage.Carried.grace + 0.1, time: 2))
        XCTAssertEqual(leaving.exit.age ?? -1, 0.1, accuracy: 1e-9)
        feed("b", time: 3, playing: true, wall: 106 + KaraokeScoreStage.Carried.grace + KaraokeExit.clear + 0.2, sung: false)
        XCTAssertNil(stage.carried, "gone")
    }

    // MARK: Up next

    func testUpNextOnlyWhenTheNextSongIsKnown() {
        func queued(_ title: String, current: Bool = false) -> QueuedTrack {
            QueuedTrack(title: title, artist: "Our Artist", album: "Album", duration: 200, genre: nil, identifier: nil,
                        isCurrent: current)
        }
        let playing = NowPlayingMonitor.Track(title: "City Lights", artist: "Our Artist", duration: 200, genre: nil,
                                              album: "Album")
        let queue = [queued("City Lights", current: true), queued(" "), queued("Neon Harbour")]
        XCTAssertEqual(QueueLookAhead.nextSong(upcoming: queue, current: playing, followsMusic: true)?.title, "Neon Harbour")
        XCTAssertNil(QueueLookAhead.nextSong(upcoming: queue, current: playing, followsMusic: false), "not Apple Music")
        XCTAssertNil(QueueLookAhead.nextSong(upcoming: [], current: playing, followsMusic: true))
        XCTAssertNil(QueueLookAhead.nextSong(upcoming: queue, current: nil, followsMusic: true))
    }

    // MARK: Drawing

    func testEveryOverlayDraws() throws {
        let views: [AnyView] = [
            AnyView(F.stripFrame(mics: 3, time: F.stripMoment, reference: true)),
            AnyView(F.stripFrame(mics: 3, time: F.chevronMoment, leap: true, reduced: true)),
            AnyView(F.cardFrame(F.card(mics: 2), age: 1.0)),
            AnyView(F.statsFrame(F.stats(singers: 3), age: 0.8)),
            AnyView(F.statsFrame(F.stats(singers: 2), age: 5, previous: F.stats(singers: 2, beforeChange: true), change: 0.3)),
        ]
        for view in views {
            let renderer = ImageRenderer(content: view.frame(width: 480, height: 270))
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 480)
            XCTAssertTrue(UISnapshotTests.hasContent(image))
        }
    }

    func testTheStripShowsOnlyWithScoringAndAMic() {
        let pick = KaraokeMicPick(uid: "usb")
        XCTAssertTrue(KaraokeScoreLayer.stripShows(scoring: true, microphones: [pick]))
        XCTAssertFalse(KaraokeScoreLayer.stripShows(scoring: true, microphones: []))
        XCTAssertFalse(KaraokeScoreLayer.stripShows(scoring: false, microphones: [pick]))
    }
}
