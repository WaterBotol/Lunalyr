import AppKit
import QuartzCore
import XCTest
@testable import VersoCustom

/// The introduction that is the song's title (`TitleOpening`). The owner, 28 Dec 2026: "maybe add that as an option too? ensure
/// the way it fades in from previous song is good thoughh".
@MainActor
final class TitleOpeningTests: XCTestCase {
    private typealias T = TitleOpening
    private final class Player { var song = 0.05, up = 1000.0, playing = true, first: Double?, showing = false }

    private func run(_ player: Player) -> TitleOpeningRun {
        let run = TitleOpeningRun(song: .init(position: { player.song }, playing: { player.playing }, words: { (player.first, player.showing) }, uptime: { player.up }))
        run.ticks = false; run.stage.needsWindow = false; run.stage.clock = { player.up }; run.scale = 1; run.stage.frame = CGRect(x: 0, y: 0, width: 800, height: 450)
        return run
    }
    private func track(_ title: String) -> NowPlayingMonitor.Track { .init(title: title, artist: "Wren Aldous", duration: 200, album: "Lanterns") }
    private let blue = SIMD3(0.5, 0.7, 1.0)
    private func pass(_ seconds: Double, _ player: Player, _ run: TitleOpeningRun, each: () -> Void = {}) {
        for _ in 0..<Int((seconds * 10).rounded()) { player.up += 0.1; if player.playing { player.song += 0.1 }; run.look(); each() }
    }

    // MARK: From the song before

    /// Its words have gone before anything of the title is there, and stay away until the title goes.
    func testTheLastSongsWordsGoFirst() {
        let player = Player(), run = run(player); player.first = 9
        run.follow(.init(allowed: true, track: track("Paper Harbour"), colour: blue))
        XCTAssertTrue(run.holds, "the words go at once"); XCTAssertNil(run.state, "and nothing else is there yet")
        var began: Double?
        pass(8.1, player, run) { if run.state != nil, began == nil { began = player.up - 1000 } }
        XCTAssertGreaterThanOrEqual(began ?? 0, T.clears); XCTAssertLessThanOrEqual(began ?? 9, 0.61)
        XCTAssertNil(run.state, "gone for the first line"); XCTAssertTrue(run.holds, "no words yet")
        XCTAssertTrue(T.covers(player.song + 0.6, left: run.left), "no dots for a moment in between"); XCTAssertFalse(T.covers(player.song + 6, left: run.left), "the song's other breaks have theirs")
        pass(0.6, player, run); XCTAssertFalse(run.holds); XCTAssertLessThan(player.song, 9, "the words are there before they are sung")
    }

    func testASkipWhileATitleIsUpTakesItOffFirst() {
        let player = Player(), run = run(player); player.first = 20
        run.follow(.init(allowed: true, track: track("Paper Harbour"), colour: blue)); pass(3, player, run)
        XCTAssertEqual(run.stage.card?.title, "Paper Harbour")
        player.song = 0.05
        run.follow(.init(allowed: true, track: track("Lantern"), colour: nil))
        XCTAssertNil(run.stage.card, "the old one goes"); XCTAssertTrue(run.holds, "no words in between")
        pass(0.3, player, run); XCTAssertNil(run.stage.card, "and has the time to")
        run.follow(.init(allowed: true, track: track("Lantern"), colour: blue)); pass(0.4, player, run)
        XCTAssertEqual(run.stage.card?.title, "Lantern"); XCTAssertEqual(run.stage.card?.colour, blue)
        XCTAssertGreaterThan(T.clears, T.goesAtOnce)
    }

    /// The cover is late: the title comes all the same, and turns to its colour then.
    func testAColourThatIsLate() {
        let player = Player(), run = run(player); player.first = 20
        run.follow(.init(allowed: true, track: track("Lantern"), colour: nil)); pass(1.0, player, run)
        XCTAssertNil(run.state); pass(0.4, player, run)
        XCTAssertNotNil(run.state); XCTAssertNil(run.stage.card?.colour)
        run.follow(.init(allowed: true, track: track("Lantern"), colour: blue)); XCTAssertEqual(run.stage.card?.colour, blue)
    }

    // MARK: The words come first

    func testTheTitleIsGoneBeforeTheFirstLine() {
        for first in stride(from: 1.0, through: 12, by: 0.25) {
            let player = Player(), run = run(player); player.first = first
            run.follow(.init(allowed: true, track: track("Lantern"), colour: blue))
            var came: Double?, went: Double?
            while player.song < first + 1 { pass(0.1, player, run); if run.state != nil { came = came ?? player.song } else if came != nil { went = went ?? player.song } }
            guard let came else { XCTAssertLessThan(first, 4.5, "there was time for it"); continue }
            XCTAssertLessThanOrEqual((went ?? 99) + T.goes, first - 0.44, "\(first)")
            XCTAssertGreaterThanOrEqual((went ?? 0) - came, T.comes + 0.3, "\(first): it is not only passing through")
        }
    }

    func testNoTitleWhereThereIsNoTimeOrTheSongIsNotNew() {
        for (at, first, showing) in [(0.05, 1.5, false), (40, 60, false), (0.05, 20, true)] {
            let player = Player(), run = run(player); player.song = at; player.first = first; player.showing = showing
            run.follow(.init(allowed: true, track: track("Lantern"), colour: blue)); XCTAssertFalse(run.holds, "\(at) \(first)")
            pass(2, player, run); XCTAssertNil(run.state); XCTAssertFalse(run.holds)
        }
        // The lyrics are only found while it waits, and the song sings at once.
        let player = Player(), run = run(player)
        run.follow(.init(allowed: true, track: track("Lantern"), colour: blue)); XCTAssertTrue(run.holds)
        player.first = 1.6; pass(0.2, player, run); XCTAssertFalse(run.holds, "the words are not kept waiting")
    }

    /// A title with no letters to set, only an emoji: the words are not kept away for nothing.
    func testATitleThatCannotBeSetIsLeftOut() {
        let player = Player(), run = run(player); player.first = 20
        run.follow(.init(allowed: true, track: track("🌊"), colour: blue)); pass(1, player, run)
        XCTAssertNil(run.state); XCTAssertFalse(run.holds)
        for title in ["夜に駆ける", "Ночь", "ليل"] { XCTAssertTrue(TitleOpeningStage.draws(title, .init(title, "")), title) }
    }

    func testItHoldsThroughAPauseAndEndsWithoutWords() {
        let player = Player(), run = run(player)
        run.follow(.init(allowed: true, track: track("Lantern"), colour: blue)); pass(2, player, run)
        player.playing = false; pass(30, player, run); XCTAssertNotNil(run.state, "a paused song holds its title")
        player.playing = true; pass(T.longest - 2, player, run); XCTAssertNotNil(run.state)
        pass(3, player, run); XCTAssertNil(run.state, "a song without words is not under its title for good"); XCTAssertFalse(run.holds)
        run.follow(.init(allowed: false)); XCTAssertFalse(run.holds)
    }

    // MARK: What it is set as

    func testWhatIsLarge() {
        XCTAssertTrue(T.parts("Two Voices for the Winter") == ("Two", "Voices", "for the Winter"))
        XCTAssertTrue(T.parts("Lantern") == ("", "Lantern", ""))
        XCTAssertTrue(T.parts("Drive, Don’t Wait") == ("", "Drive,", "Don’t Wait"), "as long by its letters, and first")
        for (whole, plain) in [("Lantern (feat. Someone Else)", "Lantern"), ("Lantern - 2011 Remaster", "Lantern"), ("Lantern (Live at the Pier)", "Lantern"), ("Lantern (My Own)", "Lantern (My Own)"), ("Live Wire", "Live Wire"), ("(Remix)", "(Remix)"), ("Stand by Me", "Stand by Me")] {
            XCTAssertEqual(T.plain(whole), plain)
        }
    }

    func testItFitsTheScreenAndLooksTheSameEveryTime() {
        var looks = Set<String>()
        for title in (0..<60).map({ "Song number \($0)" }) {
            let look = T.Look(title, "Wren"); XCTAssertEqual(look, T.Look(title, "Wren"))
            XCTAssertLessThan(abs(look.tilt), 0.08, "never on end"); looks.insert("\(look.outlined) \(look.coloured)")
        }
        XCTAssertEqual(looks.count, 4, "filled and outlined, white and in the cover's colour")
        for screen in [CGSize(width: 1512, height: 982), CGSize(width: 3440, height: 1440), CGSize(width: 1080, height: 1920)] {
            for (wide, tall) in [(1.2, 0.7), (6.0, 0.9), (14.0, 0.9)] { for tilt in [0, 0.07] {
                let em = T.size(wide: wide, tall: tall, tilt: tilt, on: screen)
                XCTAssertLessThanOrEqual((wide * cos(tilt) + tall * sin(tilt)) * em, 0.841 * screen.width); XCTAssertLessThanOrEqual((tall * cos(tilt) + wide * sin(tilt)) * em, 0.501 * screen.height)
            } }
        }
    }

    // MARK: The choice

    func testTheChoiceOfHowASongBegins() {
        let suite = "TitleOpeningTests-\(UUID().uuidString)", d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        func settings() -> VersoCustom.Settings { .init(defaults: d, notifications: NotificationCenter()) }
        XCTAssertEqual(settings().introduction, .cover, "as it was")
        for choice in [SongIntroduction.title, .none, .cover, .title] { settings().introduction = choice; XCTAssertEqual(settings().introduction, choice) }
        settings().musicVideoOpening = false; XCTAssertEqual(settings().introduction, .none, "turned off before there was a choice")
    }
}
