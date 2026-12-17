import XCTest
@testable import VersoCustom

/// Karaoke mode, round two: its own settings, the title's card and corner,
/// and which display the karaoke screen covers.
final class KaraokeScreenTitleTests: XCTestCase {
    // MARK: Settings

    @MainActor
    func testTheSettingsStartAsRecommendedAndAreRemembered() throws {
        let suite = "karaoke-options-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let options = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(options.look, .stage)
        XCTAssertEqual(options.title, .introThenCorner)
        XCTAssertEqual(options.corner, .topLeading)
        XCTAssertEqual(options.background, .musicVideo)
        XCTAssertNil(options.screen)
        XCTAssertFalse(options.screenDeclined)
        XCTAssertFalse(options.scoring, "scoring opens the microphone, so it waits to be switched on")
        options.look = .neon
        options.title = .cornerOnly
        options.corner = .topTrailing
        options.background = .myVideos
        options.videoFolder = URL(fileURLWithPath: "/Volumes/Videos/Karaoke", isDirectory: true)
        options.screen = "ABC"
        let again = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(again.look, .neon)
        XCTAssertEqual(again.title, .cornerOnly)
        XCTAssertEqual(again.corner, .topTrailing)
        XCTAssertEqual(again.background, .myVideos)
        XCTAssertEqual(again.videoFolder?.lastPathComponent, "Karaoke")
        XCTAssertEqual(again.screen, "ABC")
    }

    func testEveryBackgroundSurvivesItsKey() {
        for background in [KaraokeBackground.musicVideo, .dramas, .myVideos, .wallpaper] {
            XCTAssertEqual(KaraokeBackground(key: background.key), background)
        }
        XCTAssertNil(KaraokeBackground(key: "nonsense"))
        XCTAssertNil(KaraokeBackground(key: "scene"), "the drawn scenes are gone")
    }

    @MainActor
    func testAStoredSceneBecomesMusicVideoAndItsKeyGoes() throws {
        let suite = "karaoke-scenes-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("scene", forKey: KaraokeOptions.Keys.background)
        defaults.set("aurora", forKey: KaraokeOptions.Keys.legacyScene)
        let options = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(options.background, .musicVideo)
        XCTAssertEqual(defaults.string(forKey: KaraokeOptions.Keys.background), "musicVideo")
        XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.legacyScene))
        // Any other choice is left alone.
        defaults.set("wallpaper", forKey: KaraokeOptions.Keys.background)
        XCTAssertEqual(KaraokeOptions(defaults: defaults).background, .wallpaper)
    }

    // MARK: Title

    func testTheCardLeavesBeforeTheFirstLineComesIn() throws {
        let end = try XCTUnwrap(KaraokeTitle.cardEnd(firstAppear: 9.5, mode: .introThenCorner))
        XCTAssertEqual(end, 9.0, accuracy: 1e-9)
        XCTAssertEqual(KaraokeTitle.card(at: 3, end: end), 1, accuracy: 1e-9)
        XCTAssertEqual(KaraokeTitle.card(at: 9.0, end: end), 0, accuracy: 1e-9)
        XCTAssertEqual(KaraokeTitle.corner(at: 2, end: end, mode: .introThenCorner), 0, accuracy: 1e-9)
        XCTAssertEqual(KaraokeTitle.corner(at: 10, end: end, mode: .introThenCorner), 1, accuracy: 1e-9)
    }

    func testASongThatSingsAtOnceHasOnlyTheCorner() {
        XCTAssertNil(KaraokeTitle.cardEnd(firstAppear: 1.5, mode: .introThenCorner))
        XCTAssertEqual(KaraokeTitle.corner(at: 0.6, end: nil, mode: .introThenCorner), 1, accuracy: 1e-9)
    }

    func testEachTitleModeShowsWhatItSays() {
        XCTAssertNil(KaraokeTitle.cardEnd(firstAppear: 12, mode: .cornerOnly))
        XCTAssertNil(KaraokeTitle.cardEnd(firstAppear: 12, mode: .off))
        XCTAssertEqual(KaraokeTitle.corner(at: 20, end: 11.5, mode: .introOnly), 0)
        XCTAssertEqual(KaraokeTitle.corner(at: 20, end: nil, mode: .off), 0)
        XCTAssertEqual(KaraokeTitle.cardEnd(firstAppear: nil, mode: .introOnly), KaraokeTitle.untimedCard)
    }

    func testTheTitleMovesOnlyWhileItFades() {
        XCTAssertTrue(KaraokeTitle.moves(at: 0.2, firstAppear: 9.5, mode: .introThenCorner))
        XCTAssertFalse(KaraokeTitle.moves(at: 4, firstAppear: 9.5, mode: .introThenCorner))
        XCTAssertTrue(KaraokeTitle.moves(at: 8.8, firstAppear: 9.5, mode: .introThenCorner))
        XCTAssertFalse(KaraokeTitle.moves(at: 30, firstAppear: 9.5, mode: .introThenCorner))
        XCTAssertFalse(KaraokeTitle.moves(at: 30, firstAppear: 9.5, mode: .off))
    }

    // MARK: The karaoke screen

    private let mac = KaraokeScreen.Display(uuid: "MAC", id: 1, name: "Built-in Display", builtIn: true)
    private let tv = KaraokeScreen.Display(uuid: "TV", id: 7, name: "LG TV", builtIn: false)

    @MainActor
    func testItCoversTheDisplayItWasTurnedOnFrom() {
        XCTAssertEqual(KaraokeScreen.automaticChoice(turnedOnFrom: "MAC", declined: false, displays: [mac, tv]), "MAC",
                       "turned on from the laptop's menu bar: the laptop, not the TV")
        XCTAssertEqual(KaraokeScreen.automaticChoice(turnedOnFrom: "TV", declined: false, displays: [mac, tv]), "TV")
        XCTAssertNil(KaraokeScreen.automaticChoice(turnedOnFrom: "TV", declined: true, displays: [mac, tv]),
                     "turned off on purpose stays off")
        XCTAssertNil(KaraokeScreen.automaticChoice(turnedOnFrom: "TV", declined: false, displays: [mac]), "unplugged")
        XCTAssertNil(KaraokeScreen.automaticChoice(turnedOnFrom: nil, declined: false, displays: [mac, tv]))
    }

    @MainActor
    func testTheChosenDisplayIsRaisedOnlyWhileKaraokeIsOnAndItIsConnected() {
        XCTAssertEqual(KaraokeScreen.raised(karaoke: true, chosen: "TV", displays: [mac, tv]), 7)
        XCTAssertNil(KaraokeScreen.raised(karaoke: false, chosen: "TV", displays: [mac, tv]))
        XCTAssertNil(KaraokeScreen.raised(karaoke: true, chosen: "TV", displays: [mac]), "unplugged")
        XCTAssertNil(KaraokeScreen.raised(karaoke: true, chosen: nil, displays: [mac, tv]))
    }

    @MainActor
    func testChoosingOffIsRememberedAsOnPurpose() throws {
        let suite = "karaoke-screen-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let options = KaraokeOptions(defaults: defaults)
        let extras = LunalyrExtras(defaults: defaults)
        let screen = KaraokeScreen(extras: extras, options: options)
        screen.choose(tv)
        XCTAssertEqual(options.screen, "TV")
        XCTAssertFalse(options.screenDeclined)
        screen.leave()
        XCTAssertNil(options.screen)
        XCTAssertTrue(options.screenDeclined)
    }
}
