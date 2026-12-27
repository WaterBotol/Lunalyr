import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// A music video's opening (`MusicVideoOpening`): the cover holds the screen
/// until the video plays in time, and the words always come first.
@MainActor
final class MusicVideoOpeningTests: XCTestCase {
    private typealias O = MusicVideoOpening
    private let source = MusicVideoSource.youTube("aaaaaaaaaaa")

    // MARK: The rules

    private func centred(_ up: Double, last: Double? = nil) -> O.State { .init(centred: true, up: up, lastSong: last ?? up) }

    func testTheCoverTurnsAtFourSecondsAndOnlyInStep() {
        XCTAssertEqual(O.step(centred(3.9), .init(song: 3.9, ready: true)), .none, "not before four seconds")
        XCTAssertEqual(O.step(centred(4), .init(song: 4, ready: true)), .turn)
        XCTAssertEqual(O.step(centred(4), .init(song: 4, ready: false)), .none, "a video that is not in step stays hidden")
        XCTAssertEqual(O.step(centred(8.4), .init(song: 8.4, ready: false)), .none, "the cover holds on")
        XCTAssertEqual(O.step(centred(8.6), .init(song: 8.6, ready: false)), .giveUp, "and lets go in the end")
        XCTAssertEqual(O.step(centred(8.6), .init(song: 8.6, ready: true)), .turn, "late is still in step")
        XCTAssertEqual(O.step(centred(1.5, last: 4.4), .init(song: 4.5, ready: true)), .none, "found late, it is still seen for a while")
    }

    func testWordsComeFirst() {
        XCTAssertTrue(O.takesMiddle(song: 0.2, words: nil, wordsShowing: false))
        XCTAssertTrue(O.takesMiddle(song: 0.2, words: 12, wordsShowing: false))
        XCTAssertFalse(O.takesMiddle(song: 0.2, words: 2, wordsShowing: false), "singing starts at once")
        XCTAssertFalse(O.takesMiddle(song: 0.2, words: nil, wordsShowing: true), "words are up from the start")
        // Whenever the first line comes, the middle is clear a second before it.
        for words in stride(from: 3.6, through: 14, by: 0.1) {
            for readyAt in [1.0, 2.5, 3.9, 6, 99] {
                var state = centred(0, last: 0), song = 0.0, clear: Double?
                while clear == nil, song < words {
                    song += 0.1; state.up += 0.1
                    switch O.step(state, .init(song: song, ready: song >= readyAt, words: words)) {
                    case .turn: clear = song + O.Turn.wordsBack
                    case .tuck: clear = song + O.tuckTime
                    case .fade, .giveUp: clear = song
                    case .none: break
                    }
                    state.lastSong = song
                }
                XCTAssertNotNil(clear, "\(words) \(readyAt)")
                XCTAssertLessThanOrEqual(clear ?? .infinity, words - 0.6, "first line at \(words), video ready at \(readyAt)")
            }
        }
    }

    /// (The owner, 28 Dec 2026: "Introduction needs some fixing up for songs with either quick first line or sometimes it just
    /// doesn't play the full intro and only expands into it".)
    func testASoonFirstLineHasAShorterIntroductionThatStillOpensFromTheMiddle() {
        for words in stride(from: 3.0, through: 6, by: 0.1) {
            XCTAssertTrue(O.takesMiddle(song: 0.15, words: words, wordsShowing: false), "\(words)")
            var state = centred(0, last: 0.15), song = 0.15, step = O.Step.none
            while step == .none, song < words { song += 0.1; state.up += 0.1; step = O.step(state, .init(song: song, ready: state.up > 0.7, words: words)); state.lastSong = song }
            XCTAssertEqual(step, .turn, "\(words): never only to the corner")
            XCTAssertGreaterThanOrEqual(state.up, 1, "\(words): the title has come")
            XCTAssertLessThanOrEqual(song + O.Turn.wordsBack, words - 0.45, "\(words)")
        }
    }

    /// A song that ran on from the last is taken to be at 0 until its player says it is two seconds in.
    func testAPositionPutRightDoesNotCostTheIntroduction() async {
        let clock = Clock(), run = run(clock); clock.song = 0.1; clock.words = 14
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true, cover: Self.cover)); await settle(run) { run.covers }
        XCTAssertTrue(run.centred)
        let began = clock.up; clock.song += 0.1; clock.up += 0.1; run.look()
        clock.song += 2.1; clock.up += 0.1; run.look()
        XCTAssertTrue(run.centred && run.state?.centred == true, "still in the middle")
        pass(clock, run, to: 12, drift: nil)
        XCTAssertTrue(run.leaving); XCTAssertTrue(run.centred, "it opens from the middle")
        XCTAssertEqual(clock.up - began, O.shortest, accuracy: 0.11, "all of it")
    }

    func testLyricsFoundLateClearTheMiddleAtOnce() {
        XCTAssertEqual(O.step(centred(2), .init(song: 2, words: 1.5)), .tuck)
        XCTAssertEqual(O.step(centred(2), .init(song: 2, wordsShowing: true)), .tuck)
        XCTAssertEqual(O.step(centred(2), .init(song: 2, ready: true, words: 1.9)), .tuck, "and no opening keeps it waiting")
        let words = O.State(centred: false, up: 3.1, lastSong: 3.1)
        XCTAssertEqual(O.step(words, .init(song: 3.2, ready: true, words: 1.5)), .fade, "then the video fades in under them")
        XCTAssertEqual(O.step(words, .init(song: 3.2, words: 1.5)), .none)
    }

    func testAPausedSongHoldsItsCoverAndAScrubGivesUpTheMiddle() {
        XCTAssertEqual(O.step(centred(20, last: 5), .init(song: 5, playing: false, ready: true)), .none)
        XCTAssertEqual(O.step(centred(2), .init(song: 80)), .tuck)
    }

    func testTheVideoIsSteadyOnlyInTime() {
        var steady = O.Steadiness()
        for k in 0..<8 { steady.note(playing: true, buffering: false, drift: 0.9, at: Double(k) * 0.25) }
        XCTAssertFalse(steady.holds(at: 2), "playing, but behind the song")
        for k in 8..<14 { steady.note(playing: true, buffering: false, drift: 0.1, at: Double(k) * 0.25) }
        XCTAssertTrue(steady.holds(at: 3.25))
        steady.note(playing: true, buffering: true, drift: 0.1, at: 3.5)
        XCTAssertFalse(steady.holds(at: 3.6), "a stall starts it over")
        steady.note(playing: true, buffering: false, drift: nil, at: 4)
        XCTAssertFalse(steady.holds(at: 9), "outside the video's own time")
    }

    /// Hidden, the video is put right at once instead of being eased along; seen, never.
    func testTheHiddenVideoIsPutRight() {
        let link = MusicVideoOpeningLink(), off = MusicVideoDrift.Sample(videoTime: 1, videoPlaying: true, buffering: false)
        XCTAssertFalse(link.note(off, drift: -0.8, of: source, at: 0), "nothing over it")
        link.covers = true
        XCTAssertTrue(link.note(off, drift: -0.8, of: source, at: 1))
        XCTAssertFalse(link.note(off, drift: -0.8, of: source, at: 1.3), "the seek is given time")
        XCTAssertFalse(link.note(off, drift: 0.1, of: source, at: 3))
        XCTAssertTrue(link.inStep(source, at: 4))
        XCTAssertFalse(link.inStep(.youTube("bbbbbbbbbbb"), at: 4))
    }

    // MARK: The turn

    func testTheSquareOpensToTheScreenAndTheVideoFillsItAllTheWay() {
        for size in [CGSize(width: 2560, height: 1440), CGSize(width: 1512, height: 982), CGSize(width: 1440, height: 2560)] {
            let square = O.Places(size).square(after: 3)
            var last = O.Turn.pose(0, from: square, in: size)
            XCTAssertEqual(last.cover, 1); XCTAssertEqual(last.window.width, square.width, accuracy: 0.01)
            for age in stride(from: 0.0, through: O.Turn.length, by: 1 / 120.0) {
                let pose = O.Turn.pose(age, from: square, in: size)
                XCTAssertGreaterThanOrEqual(pose.window.width + 1e-6, last.window.width); XCTAssertLessThanOrEqual(pose.cover, last.cover)
                XCTAssertGreaterThanOrEqual(pose.video * size.width + 0.5, pose.window.width)
                XCTAssertGreaterThanOrEqual(pose.video * size.height + 0.5, pose.window.height)
                // No jump from one frame to the next.
                XCTAssertLessThan(pose.window.width - last.window.width, size.width * 0.05)
                last = pose
            }
            let end = O.Turn.pose(O.Turn.length, from: square, in: size)
            XCTAssertEqual(end.window, CGRect(origin: .zero, size: size)); XCTAssertEqual(end.video, 1); XCTAssertEqual(end.text, 0)
        }
    }

    /// The video's own layer lands on the square whichever way up its parent counts.
    func testTheVideoStandsInTheSquare() {
        let size = CGSize(width: 1600, height: 900)
        for flipped in [false, true] {
            let whole = CGRect(origin: .zero, size: size), top = CALayer(), parent = CALayer(), layer = CALayer(), stage = MusicVideoOpeningStage(frame: whole)
            // (A view's own layer turns about its corner.)
            for each in [parent, layer] { each.anchorPoint = .zero; each.frame = whole }
            parent.isGeometryFlipped = flipped
            top.frame = whole
            top.addSublayer(parent); parent.addSublayer(layer); top.addSublayer(stage.layer!)
            stage.layer!.frame = whole
            let square = O.Places(size).square, pose = O.Turn.pose(0, from: square, in: size)
            layer.transform = stage.zoom(layer, in: parent, to: pose)
            let shown = stage.layer!.convert(layer.bounds, from: layer)
            XCTAssertEqual(shown.midX, square.midX, accuracy: 0.6, "flipped \(flipped)")
            XCTAssertEqual(shown.midY, size.height - square.midY, accuracy: 0.6, "flipped \(flipped)")
            XCTAssertEqual(shown.height, square.height, accuracy: 0.6)
            layer.transform = stage.zoom(layer, in: parent, to: O.Turn.pose(O.Turn.length, from: square, in: size))
            XCTAssertTrue(CATransform3DIsIdentity(layer.transform), "and it is left as it was")
        }
    }

    /// The strip over the menu bar has a stage of its own, in another window:
    /// told the same at the same moments, however late it comes up.
    func testTheStripsStageMovesAsOneWithTheWallpapers() throws {
        let whole = CGRect(x: 0, y: 0, width: 1600, height: 900), stage = MusicVideoOpeningStage(frame: whole); var now = 500.0
        stage.needsWindow = false; stage.clock = { now }
        let image = try XCTUnwrap(Self.cover.cgImage(forProposedRect: nil, context: nil, hints: nil))
        func moves(_ of: MusicVideoOpeningStage) -> [String] {
            func all(_ layer: CALayer) -> [CALayer] { [layer] + (layer.mask.map(all) ?? []) + (layer.sublayers ?? []).flatMap(all) }
            return all(of.layer!).enumerated().flatMap { n, layer in
                (layer.animationKeys() ?? []).sorted().map { key in layer.animation(forKey: key).map { "\(n) \(key) \($0.beginTime) \($0.duration)" } ?? "" } }
        }
        stage.begin(.init(pictures: .init(soft: image, cover: image, last: nil), corner: nil), centred: true)
        now += 1.3
        let late = stage.pair()
        late.frame = whole; late.layoutSubtreeIfNeeded()
        XCTAssertFalse(moves(stage).isEmpty); XCTAssertEqual(moves(late), moves(stage), "it takes up where the other is")
        now += 1.9
        stage.turn(video: nil)
        XCTAssertEqual(moves(late), moves(stage)); XCTAssertTrue(moves(late).contains { $0.contains("path 503.2") }, "the opening's edge with it")
        stage.end()
        XCTAssertTrue(moves(late).isEmpty)
    }

    // MARK: A song through it

    private final class Clock { var song = 0.0, up = 100.0, playing = true, words: Double?, showing = false }

    private func run(_ clock: Clock) -> MusicVideoOpeningRun {
        let run = MusicVideoOpeningRun(song: .init(position: { clock.song }, playing: { clock.playing }, words: { (clock.words, clock.showing) }, uptime: { clock.up }))
        run.ticks = false
        run.size = { (CGSize(width: 1600, height: 900), 1) }
        run.makeCard = { _, pictures in .init(pictures: pictures, corner: nil) }
        run.stage.frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        return run
    }
    private func track(_ title: String) -> NowPlayingMonitor.Track { .init(title: title, artist: "Wren Aldous", duration: 200, album: "Night Garden") }
    private static let cover: NSImage = {
        let image = NSImage(size: CGSize(width: 300, height: 300))
        image.lockFocus(); NSColor(red: 0.8, green: 0.2, blue: 0.3, alpha: 1).setFill(); CGRect(x: 0, y: 0, width: 300, height: 300).fill(); image.unlockFocus()
        return image
    }()
    private func scene(_ track: NowPlayingMonitor.Track?, video: MusicVideoSource? = nil, missing: Bool = false, cover: Bool = true, allowed: Bool = true) -> MusicVideoOpeningRun.Scene {
        .init(allowed: allowed, track: track, video: video, missing: missing, cover: cover ? Self.cover : nil)
    }
    private func settle(_ run: MusicVideoOpeningRun, until: () -> Bool) async {
        for _ in 0..<200 where !until() { try? await Task.sleep(for: .milliseconds(10)) }
    }
    private func pass(_ clock: Clock, _ run: MusicVideoOpeningRun, to song: Double, drift: Double? = 0) {
        while clock.song < song - 0.001, !run.leaving {
            clock.song += 0.1; clock.up += 0.1
            if let drift { _ = run.link.note(.init(videoTime: clock.song, videoPlaying: true, buffering: false), drift: drift, of: source, at: clock.up) }
            run.look()
        }
    }

    func testASongOpensOnItsCoverAndTurnsOnceTheVideoIsInTime() async {
        let clock = Clock(), run = run(clock)
        run.follow(scene(track("Salt Lantern")))
        XCTAssertFalse(run.covers, "nothing until there is a video: an opening never leads nowhere")
        run.follow(scene(track("Salt Lantern"), video: source))
        await settle(run) { run.covers }
        XCTAssertTrue(run.covers && run.centred && run.link.covers)
        run.videoShows(source)
        pass(clock, run, to: 3.9)
        XCTAssertFalse(run.leaving)
        pass(clock, run, to: 5)
        XCTAssertTrue(run.leaving); XCTAssertEqual(clock.song, 4, accuracy: 0.11)
        await settle(run) { !run.covers }
        XCTAssertFalse(run.covers || run.centred || run.link.covers)
    }

    /// (The owner, 26 Dec 2026: "introductions/transitions they should be for
    /// all wallpapers too".)
    func testAnyOtherWallpaperOpensASecondSooner() async {
        let clock = Clock(), run = run(clock)
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true, cover: Self.cover))
        await settle(run) { run.covers }
        XCTAssertTrue(run.covers && run.centred); XCTAssertFalse(run.link.covers, "there is no video to put right")
        XCTAssertFalse(run.onVideo, "the strip over the menu bar has the wallpaper's own top under it")
        pass(clock, run, to: 2.8, drift: nil)
        XCTAssertFalse(run.leaving)
        pass(clock, run, to: 5, drift: nil)
        XCTAssertTrue(run.leaving); XCTAssertEqual(clock.song, O.turnsSooner, accuracy: 0.11)
        await settle(run) { !run.covers }
        XCTAssertFalse(run.covers || run.centred || run.reachedTop)
    }

    func testTheCornersCardWaitsForACoverOnItsWay() async {
        let clock = Clock(), run = run(clock)
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true))
        XCTAssertTrue(run.hidesWords); XCTAssertFalse(run.covers || run.centred)
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true, cover: Self.cover)); await settle(run) { run.covers }
        XCTAssertTrue(run.centred && run.hidesWords && !run.expected)
        // None comes: the card shows.
        run.follow(.init(allowed: true, track: track("Paper Harbour"), wallpaper: true))
        XCTAssertTrue(run.expected)
        await settle(run) { !run.hidesWords }
        XCTAssertFalse(run.hidesWords)
        // Not where singing starts at once, nor in the middle of a song.
        clock.words = 1.2
        run.follow(.init(allowed: true, track: track("Low Tide"), wallpaper: true)); XCTAssertFalse(run.hidesWords)
        clock.words = nil; clock.song = 60
        run.follow(.init(allowed: true, track: track("Glass Orchard"), wallpaper: true)); XCTAssertFalse(run.hidesWords)
    }

    func testWithSingingAtOnceOnlyTheColoursChangeOver() async {
        let clock = Clock(), run = run(clock)
        clock.words = 1.2
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true, cover: Self.cover)); await settle(run) { run.covers }
        XCTAssertFalse(run.centred, "the middle is the words'")
        pass(clock, run, to: 4, drift: nil)
        XCTAssertTrue(run.leaving); XCTAssertEqual(clock.song, O.shortestWords, accuracy: 0.21)
    }

    /// (The owner, 26 Dec 2026: "react to songs with immediate lyrics better".)
    func testWithSingingAtOnceTheWallpaperOpensFromTheCornerAndNoWordIsHidden() async {
        let clock = Clock(), run = run(clock); clock.words = 0.6
        let corner = O.Corner(size: CGSize(width: 1600, height: 900), baseSize: 73, placement: .standard, compact: false)
        run.makeCard = { _, pictures in .init(pictures: pictures, corner: corner) }
        run.stage.needsWindow = false
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true, cover: Self.cover))
        XCTAssertFalse(run.hidesWords)
        await settle(run) { run.covers }
        XCTAssertFalse(run.centred || run.hidesWords); XCTAssertTrue(run.stage.opensBeside)
        while clock.song < 4, !run.leaving { clock.song += 0.1; clock.up += 0.1; run.look(); XCTAssertFalse(run.hidesWords, "at \(clock.song)") }
        XCTAssertEqual(clock.song, O.shortestWords, accuracy: 0.11, "as long as any other introduction")
        await settle(run) { !run.covers }
        XCTAssertFalse(run.covers || run.hidesWords)
    }

    /// The lyrics are often a moment behind the song: words due at once are
    /// not kept waiting for the introduction they put off.
    func testLyricsThatComeInLateAndStartAtOnceAreNotHeldBack() async {
        let clock = Clock(), run = run(clock)
        run.follow(.init(allowed: true, track: track("Salt Lantern"), wallpaper: true))
        XCTAssertTrue(run.hidesWords, "nothing is known yet")
        clock.song = 0.3; clock.words = 0.4
        for _ in 0..<40 where run.hidesWords { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(run.hidesWords)
        // And with the cover up already: it goes to its corner, the words at once.
        let other = self.run(clock); clock.song = 0; clock.words = nil
        other.follow(.init(allowed: true, track: track("Tin Orchard"), wallpaper: true, cover: Self.cover)); await settle(other) { other.covers }
        XCTAssertTrue(other.centred)
        clock.song = 0.7; clock.up += 0.7; clock.words = 0.8; other.look()
        for _ in 0..<25 where other.hidesWords { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(other.hidesWords)
        clock.song += 0.1; clock.up += 0.1; other.look()
        XCTAssertFalse(other.leaving, "not before the cover is in its corner")
    }

    /// The cover and its lines fill a wide screen as one group, and stand
    /// under one another on a tall one; clear of the menu bar either way.
    func testTheCoverAndItsLinesStandAsOneGroup() {
        for (size, bar) in [(CGSize(width: 2560, height: 1440), CGFloat(122)), (CGSize(width: 1728, height: 1117), 94), (CGSize(width: 1080, height: 1920), 122)] {
            for wide in [CGFloat(200), 600, 5000] {
                let places = O.Places(size, text: wide), text = min(wide, places.widest)
                let lines = places.lines([CGSize(width: text, height: 120), CGSize(width: text / 2, height: 60), .zero])
                let all = lines.dropLast().reduce(places.square(after: 8)) { $0.union($1) }
                XCTAssertGreaterThan(all.minY, bar); XCTAssertLessThan(all.maxY, size.height); XCTAssertGreaterThan(all.minX, 0); XCTAssertLessThan(all.maxX, size.width)
                XCTAssertEqual(places.square.union(lines[0]).midX, size.width / 2, accuracy: 2)
                XCTAssertFalse(places.square.intersects(lines[0])); XCTAssertGreaterThanOrEqual(lines[1].minY, lines[0].maxY)
            }
        }
    }

    func testASongWithoutAVideoOpensOnToWhatPlaysInItsPlace() async {
        let clock = Clock(), run = run(clock)
        run.follow(scene(track("Salt Lantern")))
        XCTAssertFalse(run.covers, "it may have one yet")
        clock.song = 1.4
        run.follow(.init(allowed: true, track: track("Salt Lantern"), missing: true, wallpaper: true, cover: Self.cover)); await settle(run) { run.covers }
        XCTAssertTrue(run.covers); XCTAssertFalse(run.state?.onVideo ?? true)
        pass(clock, run, to: 6, drift: nil)
        XCTAssertTrue(run.leaving); XCTAssertEqual(clock.song, 1.4 + O.shortest, accuracy: 0.21, "up long enough to be read")
    }

    func testAVideoThatNeverComesIntoStepIsGivenUp() async {
        let clock = Clock(), run = run(clock)
        run.follow(scene(track("Salt Lantern"), video: source)); await settle(run) { run.covers }
        run.videoShows(source)
        pass(clock, run, to: 8, drift: 2)
        XCTAssertTrue(run.covers && !run.leaving)
        pass(clock, run, to: 10, drift: 2)
        XCTAssertTrue(run.leaving)
    }

    func testNoOpeningWithoutAVideoOrForASongUnderWay() async {
        let clock = Clock(), run = run(clock)
        run.follow(scene(track("Salt Lantern"), missing: true))
        run.follow(scene(track("Salt Lantern"), video: source))
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(run.covers, "found only after the wallpaper went on without one")
        clock.song = 47
        run.follow(scene(track("Paper Harbour"), video: source))
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(run.covers, "joined in the middle")
        clock.song = 0
        run.follow(scene(track("Low Tide"), video: source, allowed: false))
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(run.covers, "Karaoke, Book, a paused wallpaper, the switch")
    }

    func testSkippingClearsTheLastCoverAndOpensTheNext() async {
        let clock = Clock(), run = run(clock)
        run.follow(scene(track("Salt Lantern"), video: source)); await settle(run) { run.covers }
        clock.song = 0
        run.follow(scene(track("Paper Harbour")))
        XCTAssertTrue(run.covers, "its colours stay until the next are in"); XCTAssertFalse(run.centred, "the last song's title does not")
        run.follow(scene(track("Paper Harbour"), video: .youTube("bbbbbbbbbbb")))
        await settle(run) { run.centred }
        XCTAssertTrue(run.centred)
        // And on to a song with no video: the wallpaper shows.
        run.follow(scene(track("Low Tide"), missing: true))
        XCTAssertTrue(run.leaving)
        // Hidden or paused in the middle of it: gone at once.
        run.follow(scene(track("Low Tide"), missing: true, allowed: false))
        XCTAssertFalse(run.covers || run.centred)
    }

    func testReduceMotionWaitsForTheStillAndDissolves() async {
        let clock = Clock(), run = run(clock)
        run.still = true
        run.follow(scene(track("Salt Lantern"), video: source)); await settle(run) { run.covers }
        pass(clock, run, to: 4.5, drift: nil)
        XCTAssertFalse(run.leaving, "no picture under it yet")
        run.videoShows(source)
        pass(clock, run, to: 7, drift: nil)
        XCTAssertTrue(run.leaving)
        XCTAssertNil(run.stage.layer?.sublayers?.first?.sublayers?.first?.mask, "nothing opens: it dissolves")
    }

    /// The lyrics float over the windows, or are hidden: there are none here to make way for.
    func testAScreenWithoutLyricsKeepsItsCover() async {
        let clock = Clock(), run = run(clock)
        clock.words = 1; run.drawsWords = false
        run.follow(scene(track("Salt Lantern"), video: source)); await settle(run) { run.covers }
        XCTAssertTrue(run.centred)
        pass(clock, run, to: 3)
        XCTAssertTrue(run.centred)
    }

    private struct NoLibrary: MusicVideoLibrary { func localVideo(for song: MusicVideoSong) async -> URL? { nil } }
    private struct Playable: MusicVideoPlayability { func check(_ url: URL) async -> MusicVideoPlayabilityResult { .playable } }
    private final class NoHTTP: MusicVideoHTTP, @unchecked Sendable {
        func get(_ url: URL) async throws -> (Data, HTTPURLResponse) { (Data(), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: [:])!) }
    }

    /// Just after a song change the controller still says what the last song
    /// had. "No video" about that one is not about this one: its opening
    /// would be given up before it was looked for.
    func testTheLastSongHavingNoVideoSaysNothingOfThisOne() async {
        let suite = "MusicVideoOpeningTests-\(UUID().uuidString)", d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let resolver = MusicVideoResolver(library: NoLibrary(), playability: Playable(), http: NoHTTP(), cache: MusicVideoCache(defaults: d), links: MusicVideoLinks(defaults: d))
        let controller = MusicVideoController(resolver: resolver, offsets: MusicVideoOffsets(defaults: d))
        controller.update(track: track("Low Tide"), enabled: true, online: false)
        await controller.settle()
        XCTAssertTrue(controller.lacksVideo(for: track("Low Tide")))
        XCTAssertFalse(controller.lacksVideo(for: track("Salt Lantern")))
    }

    /// Two songs with one video: its layer stays up, and no second first picture is told.
    func testAVideoAlreadyUpCountsForTheNextSong() async {
        let clock = Clock(), run = run(clock)
        run.follow(scene(track("Salt Lantern"), video: source)); run.videoShows(source)
        await settle(run) { run.covers }
        clock.song = 0; clock.up += 60
        run.follow(scene(track("Salt Lantern (reprise)")))
        run.follow(scene(track("Salt Lantern (reprise)"), video: source))
        await settle(run) { run.centred }
        pass(clock, run, to: 5)
        XCTAssertTrue(run.leaving); XCTAssertEqual(clock.song, 4, accuracy: 0.11)
    }

    // MARK: The soft cover, the switch

    func testTheSoftCoverIsDarkEnoughForWhiteType() throws {
        let image = NSImage(size: CGSize(width: 400, height: 400))
        image.lockFocus(); NSColor.white.setFill(); CGRect(x: 0, y: 0, width: 400, height: 400).fill(); image.unlockFocus()
        let made = try XCTUnwrap(O.pictures(XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil)), for: CGSize(width: 2560, height: 1440), scale: 1))
        let bitmap = NSBitmapImageRep(cgImage: made.soft)
        for (x, y) in [(480, 270), (480, 400), (300, 300), (20, 20)] {
            let colour = try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)), light = LyricLegibility.luminance(SIMD3(Double(colour.redComponent), Double(colour.greenComponent), Double(colour.blueComponent)))
            XCTAssertGreaterThan(1.05 / (light + 0.05), 4.5, "white on a white cover, at \(x), \(y)")
        }
        XCTAssertEqual(Double(made.soft.width) / Double(made.soft.height), 16.0 / 9, accuracy: 0.01)
    }

    /// A white sleeve lies in the colour that is drawn on it; a grey one stays grey.
    func testAPaleCoverLiesInItsOwnColour() throws {
        func field(_ ink: NSColor) throws -> SIMD3<Double> {
            let image = NSImage(size: CGSize(width: 300, height: 300))
            image.lockFocus(); NSColor.white.setFill(); CGRect(x: 0, y: 0, width: 300, height: 300).fill(); ink.setFill(); CGRect(x: 40, y: 60, width: 120, height: 150).fill(); image.unlockFocus()
            let cover = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil)), soft = try XCTUnwrap(O.pictures(cover, for: CGSize(width: 1600, height: 900), scale: 1)).soft
            var one = [UInt8](repeating: 0, count: 4)
            try XCTUnwrap(CGContext(data: &one, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                .draw(try XCTUnwrap(soft.cropping(to: CGRect(x: soft.width * 3 / 4, y: soft.height / 3, width: soft.width / 8, height: soft.height / 4))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return SIMD3(Double(one[0]), Double(one[1]), Double(one[2]))
        }
        let blue = try field(NSColor(srgbRed: 0.10, green: 0.40, blue: 0.85, alpha: 1)), grey = try field(NSColor(srgbRed: 0.4, green: 0.4, blue: 0.4, alpha: 1))
        XCTAssertGreaterThan(blue.z, blue.x * 1.6, "\(blue)"); XCTAssertLessThan(grey.max() - grey.min(), 6, "\(grey)")
    }

    func testTheSwitchIsOnAndKept() {
        let suite = "MusicVideoOpeningTests-\(UUID().uuidString)", d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let settings = VersoCustom.Settings(defaults: d, notifications: NotificationCenter())
        XCTAssertTrue(settings.musicVideoOpening)
        settings.musicVideoOpening = false
        XCTAssertFalse(VersoCustom.Settings(defaults: d, notifications: NotificationCenter()).musicVideoOpening)
    }
}
