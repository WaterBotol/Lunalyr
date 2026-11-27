import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// The lyric-motion polish pass (POLISH-AUDIT 2026-11-10, WP1b): words that
/// never appeared, exits at a low frame rate, scene cross-fades that popped
/// or dimmed, notices that cut.
@MainActor
final class LyricMotionPolishTests: XCTestCase {
    private func words(_ texts: [String], start: Double, step: Double = 0.5,
                       length: Double = 0.4) -> [LyricsFetcher.Word] {
        texts.enumerated().map {
            LyricsFetcher.Word(text: $0.element, start: start + Double($0.offset) * step,
                               end: start + Double($0.offset) * step + length)
        }
    }

    private func line(_ words: [LyricsFetcher.Word], end: Double? = nil, wordTimed: Bool = true) -> LyricsFetcher.Line {
        .init(start: words.first?.start ?? 0, end: end ?? words.last?.end ?? 0,
              text: words.map(\.text).joined(separator: " "), words: words, isInstrumental: false, wordTimed: wordTimed)
    }

    // MARK: L1

    func testAWordSungLateInALongLineStillAppears() {
        var late = words(["a", "slow", "line"], start: 10)
        late.append(LyricsFetcher.Word(text: "finally", start: 21, end: 21.4))
        let long = line(late, end: 30)
        let pose = LyricPhraseTiming(line: long, nextStart: 40, time: 21)
        let exit = LyricLayer.stageExitStart(long, pose: pose)
        XCTAssertGreaterThan(exit, 21.4, "the last word must be on screen while it is sung")
        XCTAssertEqual(exit, 21.4 + WallpaperMotion.holdAfterSung, accuracy: 1e-9)
    }

    func testAHeldLastWordIsNotCutWhileItIsSung() {
        var held = words(["hold", "this"], start: 10)
        held.append(LyricsFetcher.Word(text: "note", start: 14, end: 20))
        let long = line(held, end: 22)
        let exit = LyricLayer.stageExitStart(long, pose: LyricPhraseTiming(line: long, nextStart: 40, time: 15))
        XCTAssertGreaterThan(exit, 20)
    }

    func testAVeryLongHeldNoteIsStillCapped() {
        let endless = line([LyricsFetcher.Word(text: "ooh", start: 10, end: 60)], end: 60)
        let exit = LyricLayer.stageExitStart(endless, pose: LyricPhraseTiming(line: endless, nextStart: 80, time: 11))
        XCTAssertEqual(exit, 18 + WallpaperMotion.holdAfterSung, accuracy: 1e-9)
    }

    // MARK: L17

    func testTheFrameRateFollowsTheExitTheRendererDraws() {
        // A line whose end runs into a long break: the renderer clears it a
        // moment after its last word, long before the phrase's own exit.
        let lingering = line(words(["gone", "soon"], start: 10), end: 30)
        let lines = [lingering, line(words(["next"], start: 40))]
        let handOver = LyricPhraseTiming.handOver(after: 0, in: lines)
        let phrase = LyricPhraseTiming.exitStart(of: lingering, nextStart: handOver)
        let drawn = LyricLayer.renderedExitStart(0, in: lines, handOver: handOver, rolls: false, fillsStage: false)
        XCTAssertLessThan(drawn, phrase)
        XCTAssertEqual(drawn, LyricLayer.stageExitStart(lingering, pose: LyricPhraseTiming(line: lingering,
                                                                                          nextStart: handOver, time: 12)))
        // Rolling lines, and line-timed lines outside the stage layouts,
        // leave at the phrase's exit.
        XCTAssertEqual(LyricLayer.renderedExitStart(0, in: lines, handOver: handOver, rolls: true, fillsStage: false), phrase)
        var lineTimed = lines
        lineTimed[0].wordTimed = false
        XCTAssertEqual(LyricLayer.renderedExitStart(0, in: lineTimed, handOver: handOver, rolls: false, fillsStage: false),
                       phrase)
        XCTAssertEqual(LyricLayer.renderedExitStart(0, in: lineTimed, handOver: handOver, rolls: false, fillsStage: true),
                       drawn)
    }

    // MARK: Scene memory (L4, L9, W6, L21)

    private var sheet: [LyricsFetcher.Line] {
        (0..<20).map { row in line(words(["line", "\(row)"], start: Double(row) * 4), end: Double(row) * 4 + 3) }
    }

    /// Rapid jumps while scrubbing: no scene's presence ever steps, nothing
    /// visible is dropped, and no more than two scenes leave at once.
    func testScrubbingNeverPopsAScene() {
        let memory = LyricSceneMemory()
        let key = LyricSceneKey(kind: .synced, track: 1, fingerprint: 3)
        let content = LyricSceneContent(lines: sheet)
        var wall = 500.0, time = 10.0
        _ = memory.observe(key: key, content: content, time: time, wall: wall, jump: nil)
        var previous: [Int: Double] = [:]
        var previousIncoming = 1.0
        for frame in 1...120 {
            wall += 1.0 / 60
            time += 1.0 / 60
            // A jump every six frames for the first second.
            var jump: LyricClock.Jump?
            if frame <= 60, frame.isMultiple(of: 6) {
                jump = LyricClock.Jump(from: time, to: time + 7, wall: wall)
                time += 7
            }
            let t = memory.observe(key: key, content: content, time: time, wall: wall, jump: jump)
            XCTAssertLessThanOrEqual(t.leaving.filter { $0.presence > LyricSceneMemory.dropBelow }.count,
                                     LyricSceneMemory.maxLeaving)
            XCTAssertLessThanOrEqual(t.leaving.count, LyricSceneMemory.maxLeaving + 1)
            var now: [Int: Double] = [:]
            for leaving in t.leaving { now[leaving.scene.id] = leaving.presence }
            for (id, presence) in now {
                if let before = previous[id] {
                    XCTAssertLessThan(abs(presence - before), 0.2, "a leaving scene stepped at frame \(frame)")
                } else {
                    // A newly leaving scene starts where the incoming one was.
                    XCTAssertEqual(presence, previousIncoming, accuracy: 0.2, "frame \(frame)")
                }
            }
            for (id, before) in previous where now[id] == nil {
                XCTAssertLessThanOrEqual(before, 0.2, "a visible scene was dropped at frame \(frame)")
            }
            if now.keys.allSatisfy({ previous[$0] != nil }) {
                XCTAssertGreaterThanOrEqual(t.incomingPresence, previousIncoming - 1e-9,
                                            "the arriving scene was pushed back at frame \(frame)")
            }
            previous = now
            previousIncoming = t.incomingPresence
        }
        XCTAssertEqual(previousIncoming, 1)
        XCTAssertTrue(previous.isEmpty)
    }

    /// A seek that keeps the line on screen re-times it in place: it is
    /// never dimmed, blurred or drawn twice.
    func testASeekNeitherDimsNorBlursTheLine() throws {
        let memory = LyricSceneMemory()
        let key = LyricSceneKey(kind: .synced, track: 1, fingerprint: 3)
        let content = LyricSceneContent(lines: sheet)
        _ = memory.observe(key: key, content: content, time: 10, wall: 600, jump: nil)
        let jump = LyricClock.Jump(from: 10.02, to: 10.6, wall: 600.02)
        var wall = 600.02
        while wall < 601 {
            let t = memory.observe(key: key, content: content, time: 10.6 + (wall - 600.02), wall: wall, jump: jump)
            XCTAssertNil(t.outgoing, "a copy of the line at +\(wall - 600.02) s")
            XCTAssertEqual(t.incomingPresence, 1)
            wall += 1.0 / 60
        }
        // A song change still dissolves softly.
        let other = LyricSceneKey(kind: .synced, track: 2, fingerprint: 4)
        let change = memory.observe(key: other, content: content, time: 0, wall: 602, jump: nil)
        XCTAssertTrue(try XCTUnwrap(change.outgoing).blurs)
    }

    /// A better source for the new song arriving while the old song's
    /// lyrics are still fading out keeps them fading, and keeps the new
    /// song's entrance going.
    func testALyricUpgradeAtSongStartKeepsTheSongChangeFade() {
        let memory = LyricSceneMemory()
        let old = LyricSceneKey(kind: .synced, track: 1, fingerprint: 3)
        let new = LyricSceneKey(kind: .synced, track: 2, fingerprint: 4)
        let upgraded = LyricSceneKey(kind: .synced, track: 2, fingerprint: 5)
        _ = memory.observe(key: old, content: LyricSceneContent(lines: sheet), time: 30, wall: 700, jump: nil)
        let change = memory.observe(key: new, content: LyricSceneContent(lines: sheet), time: 0, wall: 700.1, jump: nil)
        XCTAssertEqual(change.outgoing?.key, old)
        let upgrade = memory.observe(key: upgraded, content: LyricSceneContent(lines: sheet), time: 0.15,
                                     wall: 700.25, jump: nil)
        XCTAssertEqual(upgrade.outgoing?.key, old, "the old song keeps fading out")
        XCTAssertGreaterThan(upgrade.outgoingPresence, 0.05)
        XCTAssertLessThan(upgrade.incomingPresence, 1, "the new song's entrance carries on")
        XCTAssertGreaterThan(upgrade.incomingPresence, change.incomingPresence)
    }

    /// A better source that shows a different line cross-fades briefly,
    /// without blur, instead of cutting; one showing the same line still
    /// takes over in place.
    func testAnUpgradeShowingAnotherLineCrossFades() throws {
        let memory = LyricSceneMemory()
        let old = LyricSceneKey(kind: .synced, track: 1, fingerprint: 3)
        let upgraded = LyricSceneKey(kind: .synced, track: 1, fingerprint: 5)
        var reworded = sheet
        reworded[5].text = "other words"
        _ = memory.observe(key: old, content: LyricSceneContent(lines: sheet), time: 21, wall: 800, jump: nil)
        let swap = memory.observe(key: upgraded, content: LyricSceneContent(lines: reworded), time: 21.02,
                                  wall: 800.02, jump: nil)
        let outgoing = try XCTUnwrap(swap.outgoing)
        XCTAssertFalse(outgoing.blurs)
        XCTAssertEqual(swap.outgoingPresence, 1, accuracy: 0.01)
        XCTAssertEqual(swap.incomingPresence, 0, accuracy: 0.01)
        let done = memory.observe(key: upgraded, content: LyricSceneContent(lines: reworded), time: 21.3,
                                  wall: 800.02 + LyricSceneMemory.upgradeFade + 0.01, jump: nil)
        XCTAssertNil(done.outgoing)
        XCTAssertEqual(done.incomingPresence, 1)
        XCTAssertTrue(LyricSceneMemory.activeLineDiffers(LyricSceneContent(lines: sheet),
                                                          LyricSceneContent(lines: reworded), at: 21))
        XCTAssertFalse(LyricSceneMemory.activeLineDiffers(LyricSceneContent(lines: sheet),
                                                           LyricSceneContent(lines: reworded), at: 25))
    }

    // MARK: L5

    /// Hinge's fold runs 0.9 s: its line is drawn until the fold is done,
    /// not cut at the other layouts' 0.7 s.
    func testAHingeLineIsDrawnUntilItsFoldEnds() {
        let first = line(words(["fold", "away"], start: 10), end: 11)
        let lines = [first, line(words(["next"], start: 11.5))]
        let exit = LyricPhraseTiming.exitStart(of: first, nextStart: 11.5)
        let late = exit + 0.85
        XCTAssertFalse(LyricLayer.isLeaving(0, current: 1, lines: lines, time: late, rolls: { _ in false }))
        XCTAssertTrue(LyricLayer.isLeaving(0, current: 1, lines: lines, time: late,
                                           span: { _ in LyricPhraseTiming.exitSpan(for: .hinge) }, rolls: { _ in false }))
        XCTAssertEqual(LyricPhraseTiming.exitSpan(for: .scattered), LyricPhraseTiming.exitSpan)
    }

    // MARK: L11

    /// With Reduce Motion the rolling column no longer jumps a rank in one
    /// frame at each onset: it dissolves between two settled positions.
    func testReduceMotionDissolvesTheRollingColumnBetweenSettledPlaces() {
        let sung = words(["one", "two", "three"], start: 10, step: 1)
        let prepared = SpokenTypography.prepare(.init(words: sung, baseSize: 40, mood: .neutral, composition: .spoken,
                                                      fontIdentity: LyricFontIdentity(settings: .shared), readings: [:]),
                                                settings: .shared)
        var previous: [Double: Double] = [:]
        var time = 9.9
        while time < 12.5 {
            let cursor = SpokenTypographyView.cursor(prepared, time: time, intensity: 0, reduceMotion: true)
            let stacks = SpokenTypographyView.stacks(cursor: cursor, reduceMotion: true)
            XCTAssertLessThanOrEqual(stacks.count, 2)
            XCTAssertEqual(stacks.map(\.opacity).reduce(0, +), 1, accuracy: 1e-9)
            var now: [Double: Double] = [:]
            for stack in stacks {
                XCTAssertEqual(stack.position, stack.position.rounded(), "a settled place only")
                now[stack.position] = stack.opacity
            }
            for position in Set(now.keys).union(previous.keys) where !previous.isEmpty {
                XCTAssertLessThan(abs((now[position] ?? 0) - (previous[position] ?? 0)), 0.25,
                                  "the column jumped at \(time)")
            }
            previous = now
            time += 1.0 / 60
        }
        XCTAssertEqual(SpokenTypographyView.cursor(prepared, time: 10 + WallpaperMotion.reducedDissolve, intensity: 0,
                                                   reduceMotion: true), 1, accuracy: 1e-9)
        XCTAssertEqual(SpokenTypographyView.stacks(cursor: 1.37, reduceMotion: false).map(\.position), [1.37])
    }

    // MARK: L7

    /// A line-timed line can be drawn as its previewed first word alone,
    /// held, and the rest of the line without that word: together exactly
    /// the whole line, so the word can stay put while the rest arrives.
    func testAPreviewedFirstWordAndTheRestOfTheLineMakeTheWholeLine() throws {
        let phrase = LyricsFetcher.makeLine(text: "Hold the light", start: 1, end: 5)
        let ink = LyricInk(mode: .standard,
                           base: LyricInkSample(rest: .white, sung: .white, glow: .clear, reading: .white, sweeps: false))
        func lit(firstRun: Double? = nil, held: Bool = false, hides: Bool = false) throws -> Int {
            let stage = CGSize(width: 600, height: 220)
            let renderer = ImageRenderer(content: LyricLineView(words: phrase.words, time: 1.02, stageSize: stage,
                baseSize: 72, wordTimed: false, firstRunOnly: firstRun, heldFirstRun: held, hidesFirstRun: hides)
                .environment(\.lyricInk, ink)
                .frame(width: stage.width, height: stage.height)
                .background(.black))
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            var count = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                    if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), pixel.redComponent > 0.6 {
                        count += 1
                    }
                }
            }
            return count
        }
        let whole = try lit()
        let first = try lit(firstRun: 1, held: true)
        let rest = try lit(hides: true)
        XCTAssertGreaterThan(first, 20)
        XCTAssertGreaterThan(rest, first)
        XCTAssertEqual(Double(first + rest), Double(whole), accuracy: Double(whole) * 0.08)
        XCTAssertEqual(LyricLayer.heldFirstRunOpacity(presence: 0.02), 0.25, "never fainter than the preview")
        XCTAssertEqual(LyricLayer.heldFirstRunOpacity(presence: 0.8), 0.8)
    }

    // MARK: L8

    /// A line starts leaving a quarter second before the next line, not
    /// 80 ms before it -- but never before its own last word is sung.
    func testALineLeavesBeforeTheNextOneArrivesButNotBeforeItsLastWord() {
        let early = line(words(["done", "early"], start: 10), end: 12)
        XCTAssertEqual(LyricPhraseTiming.exitStart(of: early, nextStart: 12), 11.75, accuracy: 1e-9)
        let busy = line([LyricsFetcher.Word(text: "right", start: 10, end: 11),
                         LyricsFetcher.Word(text: "through", start: 11, end: 11.95)], end: 12)
        XCTAssertEqual(LyricPhraseTiming.exitStart(of: busy, nextStart: 12), 12.05, accuracy: 1e-9)
        // A line that ends well before the next keeps its own end.
        let short = line(words(["short"], start: 10), end: 10.4)
        XCTAssertEqual(LyricPhraseTiming.exitStart(of: short, nextStart: 20), 10.52, accuracy: 1e-9)
    }

    func testALeavingLineLiftsAsTheNextArrives() {
        let lines = [line(words(["first"], start: 10), end: 12), line(words(["second"], start: 12), end: 14)]
        let handOver = { LyricPhraseTiming.handOver(after: $0, in: lines) }
        XCTAssertEqual(LyricLayer.incomingArrival(after: 0, in: lines, time: 11.9, handOver: handOver), 0)
        var last = 0.0
        for frame in 0...60 {
            let value = LyricLayer.incomingArrival(after: 0, in: lines, time: 12 + Double(frame) / 60, handOver: handOver)
            XCTAssertLessThan(abs(value - last), 0.2)
            last = value
        }
        XCTAssertGreaterThan(last, 0.95)
    }

    // MARK: Notices and empty states (W7, W13, W18)

    func testTheLoadingNoticeWaitsThenFadesIn() {
        XCTAssertEqual(LyricLayer.loadingPresence(age: 0.1), 0, "a cached lookup shows nothing")
        XCTAssertEqual(LyricLayer.loadingPresence(age: WallpaperMotion.loadingDelay), 0)
        XCTAssertEqual(LyricLayer.loadingPresence(age: WallpaperMotion.loadingDelay + WallpaperMotion.loadingIn), 1)
        var last = 0.0
        for step in 0...120 {
            let value = LyricLayer.loadingPresence(age: Double(step) / 60)
            XCTAssertLessThan(abs(value - last), 0.1)
            last = value
        }
    }

    func testALookupAgainKeepsTheNoLyricsStateInsteadOfLoading() {
        let cache = LyricLayerCache()
        XCTAssertEqual(cache.shown(.loading, track: 7, wall: 10).kind, .loading)
        XCTAssertEqual(cache.shown(.loading, track: 7, wall: 10.5).loadingSince, 10)
        XCTAssertEqual(cache.shown(.missing, track: 7, wall: 12).kind, .missing)
        // Looked up again mid-song: still "no lyrics", no loading notice.
        let again = cache.shown(.loading, track: 7, wall: 90)
        XCTAssertEqual(again.kind, .missing)
        XCTAssertNil(again.loadingSince)
        XCTAssertEqual(cache.shown(.synced, track: 7, wall: 91).kind, .synced)
        // A new song loads as usual.
        XCTAssertEqual(cache.shown(.loading, track: 8, wall: 100).kind, .loading)
    }

    func testLearningThePlayerIsRefusedSwapsTheIdleWordsWithoutRestarting() {
        let stopped = Date(timeIntervalSinceReferenceDate: 1000)
        let refused = stopped.addingTimeInterval(2)
        let notice = LyricLayer.idleNotice(idleSince: stopped, refused: refused)
        XCTAssertEqual(notice.hold, refused, "the refusal gets its own full hold")
        XCTAssertEqual(notice.arrival, stopped, "but the notice does not drop and rise again")
        XCTAssertEqual(notice.swap, refused)
        // A refusal learned long after the notice had gone arrives afresh.
        let late = LyricLayer.idleNotice(idleSince: stopped, refused: stopped.addingTimeInterval(60))
        XCTAssertEqual(late.arrival, late.hold)
        XCTAssertNil(late.swap)
        XCTAssertEqual(LyricLayer.idleNotice(idleSince: stopped, refused: nil).hold, stopped)
    }

    func testInterludeDotsLeaveAsGentlyAsTheyArrive() {
        var gap = VCVocalGap()
        gap.start = 10; gap.end = 30; gap.nextVocal = 1
        let lead = 1.0
        let cueEnd = 30 - lead
        let mid = gap.instrumentalCue(at: cueEnd - WallpaperMotion.interludeOut / 2, previewLead: lead)
        XCTAssertEqual(mid?.opacity ?? 0, 0.5, accuracy: 0.01)
        XCTAssertNotNil(gap.instrumentalCue(at: cueEnd - 0.3, previewLead: lead))
    }

    // MARK: Notes (W16, W17)

    func testARepeatedShortcutKeepsItsNoteUpAndSwapsOnlyTheWords() {
        let memory = LyricNoteMemory()
        let first = LunalyrExtras.Note(text: "Layout: Echo", symbol: "textformat", at: 100)
        let chain = memory.observe(first)
        XCTAssertEqual(LyricNoteView.presence(first, chain: chain, wall: 100), 0)
        let second = LunalyrExtras.Note(text: "Layout: Hinge", symbol: "textformat", at: 100.8)
        let before = LyricNoteView.presence(first, chain: chain, wall: 100.8)
        let next = memory.observe(second)
        XCTAssertEqual(next.previous, first)
        XCTAssertGreaterThanOrEqual(LyricNoteView.presence(second, chain: next, wall: 100.8), before - 1e-9,
                                    "the capsule does not blink")
        XCTAssertEqual(LyricNoteView.swap(second, chain: next, wall: 100.8), 0)
        XCTAssertEqual(LyricNoteView.swap(second, chain: next, wall: 101.0), 1)
        // The hold restarts from the new note.
        XCTAssertGreaterThan(LyricNoteView.presence(second, chain: next, wall: 102.5), 0.5)
        // A note long after the last one rises afresh.
        let later = LunalyrExtras.Note(text: "Wallpaper paused", symbol: "pause", at: 200)
        let fresh = memory.observe(later)
        XCTAssertNil(fresh.previous)
        XCTAssertEqual(fresh.capsuleSince, 200)
    }

    func testTheWallpaperLeavesOutANoteTheHUDShowed() {
        // F1: one confirmation, in one place.
        let mine = LunalyrExtras.Note(text: "Lyrics hidden", symbol: "eye.slash", at: 10)
        XCTAssertEqual(WallpaperNoteLayer.drawn(mine), mine)
        let shownInHUD = LunalyrExtras.Note(text: "Lyrics hidden", symbol: "eye.slash", at: 10, inHUD: true)
        XCTAssertNil(WallpaperNoteLayer.drawn(shownInHUD))
        XCTAssertNil(WallpaperNoteLayer.drawn(nil))
        // The layer is drawn apart from the stage, so it compares on its own inputs.
        let a = WallpaperNoteLayer(size: CGSize(width: 800, height: 500), mood: .neutral, interval: 1.0 / 60)
        let b = WallpaperNoteLayer(size: CGSize(width: 800, height: 500), mood: .neutral, interval: 1.0 / 60)
        let c = WallpaperNoteLayer(size: CGSize(width: 800, height: 600), mood: .neutral, interval: 1.0 / 60)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    func testANoteWhilePausedGetsAClockThatEnds() {
        let note = LunalyrExtras.Note(text: "Wallpaper paused", symbol: "pause", at: 50)
        let frames = LyricNoteView.frames(for: note, from: 50.01, interval: 1.0 / 60)
        XCTAssertGreaterThan(frames.count, 100)
        XCTAssertLessThanOrEqual(frames.last?.timeIntervalSinceReferenceDate ?? 0, 50 + WallpaperMotion.toastLife + 0.03)
        XCTAssertTrue(LyricNoteView.frames(for: note, from: 60, interval: 1.0 / 60).isEmpty)
    }

    // MARK: W22

    func testBackingVocalsKeepToTheBandACreditLeavesFree() {
        let group = try! XCTUnwrap(BackingVocals.split(words(["(ooh)", "la"], start: 12), glue: []).backing.first)
        let topCredit = [LyricCreditBand(start: 10, end: 16, top: true)]
        XCTAssertFalse(BackingVocalLayer.onTop(group, preferred: true, credits: topCredit))
        XCTAssertFalse(BackingVocalLayer.onTop(group, preferred: false, credits: topCredit))
        XCTAssertTrue(BackingVocalLayer.onTop(group, preferred: true, credits: []))
        // Both bands busy: it keeps its own.
        let both = topCredit + [LyricCreditBand(start: 10, end: 16, top: false)]
        XCTAssertTrue(BackingVocalLayer.onTop(group, preferred: true, credits: both))
        // A credit long gone does not move it.
        XCTAssertTrue(BackingVocalLayer.onTop(group, preferred: true, credits: [LyricCreditBand(start: 0, end: 5, top: true)]))
    }

    // MARK: Estimated word timing

    /// The last LRC line of a song runs to the end of the track: its
    /// estimated words and sweep must finish in a natural time, not across
    /// minutes of outro. The line's own times are unchanged.
    func testTheLastLineIsNotSpreadOverTheOutro() throws {
        let text = "And I will always love you"
        let lrc = "[02:52.00]I hope life treats you kind\n[02:56.00]And I hope you have all you dreamed of\n[03:00.00]" + text
        let source = LyricsFetcher.Result.synced(LyricsFetcher.parseLRC(lrc, trackDuration: 300),
                                                 .init(precision: "Line-synced", source: "LRCLIB"))
        let lines = LyricsViewModel.presentation(of: source, repairingGaps: true).lines
        let last = try XCTUnwrap(lines.last)
        XCTAssertEqual(last.text, text)
        XCTAssertEqual(last.start, 180)
        XCTAssertEqual(last.end, 300)
        let span = LyricsFetcher.estimatedSweepEnd(of: last) - last.start
        XCTAssertLessThan(span, 20)
        XCTAssertGreaterThan(span, 3)
        XCTAssertEqual(last.words.last?.end ?? 0, 180 + span * LyricsFetcher.estimatedWordShare, accuracy: 1e-6)
        XCTAssertEqual(LyricPhraseTiming.sweep(of: last, at: 180 + span), 1)
        XCTAssertEqual(LyricPhraseTiming.sweep(of: last, at: 180 + span / 2), 0.5, accuracy: 1e-9)
        // An ordinary line keeps its window as before.
        let ordinary = LyricsFetcher.makeLine(text: text, start: 10, end: 13)
        XCTAssertEqual(ordinary.words.last?.end ?? 0, 10 + 3 * 0.88, accuracy: 1e-6)
        XCTAssertEqual(LyricPhraseTiming.sweep(of: ordinary, at: 11.5), 0.5, accuracy: 1e-9)
    }

    // MARK: Audit 27 Nov: fades with no corner

    /// A short break's cue turned from fading in to fading out in one
    /// frame (the lesser of the two curves): a blink at its peak.
    func testAShortBreaksCueHasNoCornerAtItsPeak() {
        for end in [11.2, 12.0, 20.0] {
            let gap = VCVocalGap(start: 10, end: end, nextVocal: 1)
            let dt = 1.0 / 960
            var previous = 0.0, previousSpeed = 0.0, previousPresence = 0.0, previousPresenceSpeed = 0.0
            for step in 0...Int((end - 9.8) / dt) {
                let time = 9.8 + Double(step) * dt
                let opacity = gap.instrumentalCue(at: time, previewLead: 0.45)?.opacity ?? 0
                let presence = gap.presence(at: time)
                let speed = (opacity - previous) / dt, presenceSpeed = (presence - previousPresence) / dt
                if step > 1 {
                    XCTAssertLessThan(abs(speed - previousSpeed), 0.3, "cue at \(time) in a break to \(end)")
                    XCTAssertLessThan(abs(presenceSpeed - previousPresenceSpeed), 0.3, "presence at \(time) to \(end)")
                }
                previous = opacity; previousSpeed = speed
                previousPresence = presence; previousPresenceSpeed = presenceSpeed
            }
        }
    }

    /// A leaving scene fades to nothing instead of vanishing at 5% when
    /// another scene starts to leave.
    func testALeavingSceneFadesToNothing() {
        let memory = LyricSceneMemory()
        let content = LyricSceneContent(lines: sheet)
        func key(_ track: Int) -> LyricSceneKey { LyricSceneKey(kind: .synced, track: track, fingerprint: track) }
        var wall = 800.0
        _ = memory.observe(key: key(1), content: content, time: 10, wall: wall, jump: nil)
        wall += 0.01
        var t = memory.observe(key: key(2), content: content, time: 0, wall: wall, jump: nil)
        let first = try? XCTUnwrap(t.leaving.first?.scene.id)
        // Wait until the first song is nearly gone, then skip again.
        while (t.leaving.first?.presence ?? 0) > 0.04 {
            wall += 1.0 / 120
            t = memory.observe(key: key(2), content: content, time: 0, wall: wall, jump: nil)
        }
        var previous = t.leaving.first { $0.scene.id == first }?.presence ?? 0
        XCTAssertGreaterThan(previous, 0.01)
        repeat {
            wall += 1.0 / 120
            t = memory.observe(key: key(3), content: content, time: 0, wall: wall, jump: nil)
            let presence = t.leaving.first { $0.scene.id == first }?.presence ?? 0
            XCTAssertLessThan(previous - presence, 0.01, "the first song's scene stepped from \(previous)")
            previous = presence
        } while previous > 0
    }

    /// The title card's inset is worked out once for a screen, and again
    /// when a stored value changes.
    func testTheTitleCardInsetIsWorkedOutOncePerScreen() async {
        let cache = LyricLayerCache()
        let key = LyricLayerCache.FootInsetKey(layer: CGSize(width: 1512, height: 982),
                                               stage: CGSize(width: 1200, height: 700), baseSize: 64)
        var computed = 0
        for _ in 0..<5 { _ = cache.footInset(key) { computed += 1; return 12 } }
        XCTAssertEqual(computed, 1)
        _ = cache.footInset(LyricLayerCache.FootInsetKey(layer: key.layer, stage: key.stage, baseSize: 70)) {
            computed += 1; return 13
        }
        XCTAssertEqual(computed, 2)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = cache.footInset(LyricLayerCache.FootInsetKey(layer: key.layer, stage: key.stage, baseSize: 70)) {
            computed += 1; return 13
        }
        XCTAssertEqual(computed, 3, "a stored value changed")
    }

    /// A skip: the leaving scene keeps the layout and mood it was shown
    /// in, not the new song's (it was drawn in the new song's layout).
    func testALeavingSceneKeepsItsOwnLayout() {
        let memory = LyricSceneMemory()
        var old = LyricSceneContent(lines: sheet)
        old.layout = .torque
        old.mood = .neutral
        var new = LyricSceneContent(lines: sheet)
        new.layout = .spoken
        _ = memory.observe(key: LyricSceneKey(kind: .synced, track: 1, fingerprint: 3), content: old, time: 10,
                           wall: 900, jump: nil)
        let t = memory.observe(key: LyricSceneKey(kind: .synced, track: 2, fingerprint: 4), content: new, time: 0,
                               wall: 900.02, jump: nil)
        XCTAssertEqual(t.leaving.map(\.scene.content.layout), [.torque])
        XCTAssertEqual(t.leaving.first?.scene.content.mood, .neutral)
    }

    /// A change of layout in Settings cross-fades over `styleSwitch` from
    /// the old layout, with no step, instead of cutting.
    func testAChangeOfLayoutCrossFades() {
        let memory = LyricSceneMemory()
        let key = LyricSceneKey(kind: .synced, track: 1, fingerprint: 3)
        var content = LyricSceneContent(lines: sheet)
        content.layout = .torque
        var wall = 1_000.0, time = 10.0
        _ = memory.observe(key: key, content: content, time: time, wall: wall, jump: nil)
        wall += 1.0 / 60; time += 1.0 / 60
        _ = memory.observe(key: key, content: content, time: time, wall: wall, jump: nil)
        content.layout = .hinge
        var previous = (out: 1.0, in: 0.0)
        var frames = 0
        repeat {
            wall += 1.0 / 120; time += 1.0 / 120
            let t = memory.observe(key: key, content: content, time: time, wall: wall, jump: nil)
            let out = t.leaving.first { $0.scene.fade == .restyle }?.presence ?? 0
            if frames == 0 { XCTAssertEqual(t.leaving.first?.scene.content.layout, .torque) }
            XCTAssertLessThan(abs(out - previous.out), 0.1, "the old layout stepped")
            XCTAssertLessThan(abs(t.incomingPresence - previous.in), 0.1, "the new layout stepped")
            previous = (out, t.incomingPresence)
            frames += 1
        } while previous.out > 0 && frames < 200
        XCTAssertEqual(previous.in, 1, accuracy: 0.001)
        XCTAssertEqual(Double(frames) / 120, WallpaperMotion.styleSwitch, accuracy: 0.03)
        // The same layout on later frames changes nothing.
        let after = memory.observe(key: key, content: content, time: time + 0.01, wall: wall + 0.01, jump: nil)
        XCTAssertTrue(after.leaving.isEmpty)
        XCTAssertEqual(after.incomingPresence, 1)
    }

    /// A change of layout while the song's ordinary card is up draws the
    /// card once: the leaving scene draws none, and the arriving scene's
    /// copy holds the level the card had, from the frame before the change
    /// to the end of the fade. It drew a second copy at full strength over
    /// the arriving one, then snapped it off.
    func testAChangeOfLayoutDrawsTheTitleCardOnce() {
        // Settled, and part-way through the song's own arrival.
        for settleFrames in [120, 20] {
            let memory = LyricSceneMemory()
            var key = LyricSceneKey(kind: .synced, track: 1, fingerprint: 3)
            var content = LyricSceneContent(lines: sheet)
            content.layout = .torque
            var wall = 1_000.0, time = 1.0
            // The song arrives (from a loading scene).
            _ = memory.observe(key: LyricSceneKey(kind: .loading, track: 1, fingerprint: 0), content: content,
                               time: time, wall: wall, jump: nil)
            func cardStrength(_ t: LyricSceneMemory.Transition) -> Double {
                var total: Double = LyricLayer.liveCardLevel(staying: false, key: key, transition: t)
                // This song's lyric scenes (the loading scene's card is
                // another matter: `OpeningTitleMemory.hold`).
                for leaving in t.leaving where leaving.scene.key.kind == .synced && leaving.scene.key.track == key.track
                    && LyricLayer.leavingDrawsCard(leaving.scene, ownCard: true) {
                    total += leaving.presence
                }
                return total
            }
            var previous = 0.0
            for _ in 0..<settleFrames {
                wall += 1.0 / 120; time += 1.0 / 120
                previous = cardStrength(memory.observe(key: key, content: content, time: time, wall: wall, jump: nil))
            }
            let before = previous
            if settleFrames < 100 { XCTAssertLessThan(before, 0.99, "the song was still arriving") }
            content.layout = .hinge
            var frames = 0
            var restyling = true
            while restyling && frames < 200 {
                wall += 1.0 / 120; time += 1.0 / 120
                // A better lyric source for the song takes over in place
                // during the fade: the key changes, the card must not.
                if frames == 6 { key = LyricSceneKey(kind: .synced, track: 1, fingerprint: 9) }
                let t = memory.observe(key: key, content: content, time: time, wall: wall, jump: nil)
                restyling = t.leaving.contains { $0.scene.fade == .restyle }
                let strength = cardStrength(t)
                if frames == 0 {
                    XCTAssertTrue(restyling, "the change of layout cross-fades")
                    XCTAssertEqual(strength, before, accuracy: 0.03, "the card changed as the layout did")
                }
                XCTAssertLessThanOrEqual(strength, 1.0001, "the card was drawn twice")
                // (A leaving scene goes at `LyricSceneMemory.gone`.)
                XCTAssertGreaterThanOrEqual(strength, previous - 0.002, "the card dimmed")
                XCTAssertLessThan(strength - previous, 0.05, "the card stepped")
                previous = strength
                frames += 1
            }
            XCTAssertEqual(previous, 1, accuracy: 0.002)
            // A song change still takes its card with the leaving scene.
            let skip = memory.observe(key: LyricSceneKey(kind: .synced, track: 2, fingerprint: 4), content: content,
                                      time: 0, wall: wall + 0.01, jump: nil)
            XCTAssertTrue(skip.leaving.contains { $0.scene.fade == .song
                && LyricLayer.leavingDrawsCard($0.scene, ownCard: true) })
        }
    }

    /// A scene of every kind leaves in the mood and layout it had on its
    /// last frame, not its first: a plain, missing or loading scene was
    /// redrawn, as it left, in the mood it had before the artwork's
    /// palette arrived.
    func testALeavingSceneOfEveryKindKeepsItsLatestMood() {
        var later = TrackMood.neutral
        later.energy = 0.9
        later.face = later.face == .serif ? .slab : .serif
        XCTAssertNotEqual(later, .neutral)
        let kinds: [LyricSceneKey.Kind] = [.plain, .missing, .loading, .idle, .synced]
        for kind in kinds {
            let memory = LyricSceneMemory()
            let key = LyricSceneKey(kind: kind, track: 1, fingerprint: 3)
            var content = LyricSceneContent(lines: kind == .synced ? sheet : [])
            content.plainLines = kind == .plain ? ["one", "two"] : []
            content.layout = .torque
            content.mood = .neutral
            var wall = 900.0
            _ = memory.observe(key: key, content: content, time: 10, wall: wall, jump: nil)
            // The artwork's palette arrives: a new mood (and layout), same scene.
            content.mood = later
            if kind != .synced { content.layout = .hinge }
            for _ in 0..<3 {
                wall += 1.0 / 60
                _ = memory.observe(key: key, content: content, time: 10, wall: wall, jump: nil)
            }
            // A skip.
            let t = memory.observe(key: LyricSceneKey(kind: .synced, track: 2, fingerprint: 4),
                                   content: LyricSceneContent(lines: sheet), time: 0, wall: wall + 1.0 / 60, jump: nil)
            let leaving = t.leaving.first { $0.scene.key == key }?.scene.content
            XCTAssertEqual(leaving?.mood, later, "\(kind) left in its first frame's mood")
            XCTAssertEqual(leaving?.layout, kind == .synced ? .torque : .hinge, "\(kind)")
        }
    }
}
