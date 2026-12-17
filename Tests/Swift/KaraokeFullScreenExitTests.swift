import AppKit
import XCTest
@testable import VersoCustom

/// The way out of Karaoke's full screen (`KaraokeFullScreenExit`), the Karaoke
/// Controls window's place while it lasts, and the fallback to the owner's
/// wallpaper once the drawn scenes went (`KaraokeBackdrop`).
final class KaraokeFullScreenExitTests: XCTestCase {
    // MARK: The capsule

    func testTheCapsuleShowsOnMovementAndGoesThreeSecondsAfterThePointerRests() {
        XCTAssertFalse(KaraokeFullScreenExit.shows(now: 100, lastMove: nil, pointerInTopBand: false), "never moved: hidden")
        XCTAssertTrue(KaraokeFullScreenExit.shows(now: 100, lastMove: 100, pointerInTopBand: false))
        XCTAssertTrue(KaraokeFullScreenExit.shows(now: 102.9, lastMove: 100, pointerInTopBand: false))
        XCTAssertFalse(KaraokeFullScreenExit.shows(now: 103, lastMove: 100, pointerInTopBand: false), "3 s at rest: gone")
        XCTAssertFalse(KaraokeFullScreenExit.shows(now: 500, lastMove: 100, pointerInTopBand: false))
        XCTAssertTrue(KaraokeFullScreenExit.shows(now: 500, lastMove: 100, pointerInTopBand: true), "resting over it keeps it")
        XCTAssertEqual(KaraokeFullScreenExit.hideAfter, 3)
    }

    func testItLooksAgainJustWhenItIsDueToGo() {
        XCTAssertEqual(KaraokeFullScreenExit.nextCheck(now: 101, lastMove: 100) ?? -1, 2, accuracy: 1e-9)
        XCTAssertEqual(KaraokeFullScreenExit.nextCheck(now: 100, lastMove: 100) ?? -1, 3, accuracy: 1e-9)
        XCTAssertNil(KaraokeFullScreenExit.nextCheck(now: 103, lastMove: 100), "already gone")
        XCTAssertNil(KaraokeFullScreenExit.nextCheck(now: 100, lastMove: nil))
    }

    func testTheTopBandIsTheTopOfTheRaisedScreenOnly() {
        // A TV to the right of the laptop, AppKit's bottom-left origin.
        let tv = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(KaraokeFullScreenExit.inTopBand(CGPoint(x: 2400, y: 1070), screen: tv))
        XCTAssertTrue(KaraokeFullScreenExit.inTopBand(CGPoint(x: 2400, y: 1080 - KaraokeFullScreenExit.topBand), screen: tv))
        XCTAssertFalse(KaraokeFullScreenExit.inTopBand(CGPoint(x: 2400, y: 600), screen: tv), "the middle")
        XCTAssertFalse(KaraokeFullScreenExit.inTopBand(CGPoint(x: 700, y: 1070), screen: tv), "the laptop's top")
    }

    // MARK: Focus and keys

    func testLunalyrTakesTheKeyboardOnlyWhenNoDisplayIsLeftUncovered() {
        XCTAssertTrue(KaraokeFullScreenExit.takesFocus(raised: 1, connected: [1]), "the only display: Esc must work at once")
        XCTAssertFalse(KaraokeFullScreenExit.takesFocus(raised: 2, connected: [1, 2]), "the laptop beside the TV keeps focus")
        XCTAssertFalse(KaraokeFullScreenExit.takesFocus(raised: nil, connected: [1]), "nothing raised")
        XCTAssertFalse(KaraokeFullScreenExit.takesFocus(raised: 1, connected: []))
    }

    func testEscAndCommandPeriodLeaveFullScreen() {
        XCTAssertTrue(KaraokeFullScreenExit.leavesFullScreen(keyCode: 53, command: false, characters: "\u{1B}"))
        XCTAssertTrue(KaraokeFullScreenExit.leavesFullScreen(keyCode: 47, command: true, characters: "."))
        XCTAssertFalse(KaraokeFullScreenExit.leavesFullScreen(keyCode: 47, command: false, characters: "."), "a plain full stop")
        XCTAssertFalse(KaraokeFullScreenExit.leavesFullScreen(keyCode: 12, command: true, characters: "q"))
    }

    // MARK: Karaoke Controls with one display

    func testWithOneDisplayTheControlsArePutAwayAndComeBackWhenFullScreenEnds() {
        let only = KaraokeControlsPlacement.Screen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                                   visible: CGRect(x: 0, y: 0, width: 1512, height: 949))
        let window = CGRect(x: 276, y: 131, width: 960, height: 720)
        XCTAssertEqual(KaraokeControlsPlacement.place(window, raised: only.frame, screens: [only]), .hide)
        // The capsule's Karaoke Controls… leaves full screen first: then it stays.
        XCTAssertEqual(KaraokeControlsPlacement.place(window, raised: nil, screens: [only]), .stay)
    }

    // MARK: The fallback to the owner's wallpaper

    func testYourWallpaperIsDrawnWhereverKaraokeKeepsTheWindowOpaque() {
        XCTAssertTrue(KaraokeBackdrop.drawsDesktopPicture(karaoke: true, background: .musicVideo, raised: false),
                      "Music Video falling back: the window stays opaque")
        XCTAssertTrue(KaraokeBackdrop.drawsDesktopPicture(karaoke: true, background: .dramas, raised: false))
        XCTAssertTrue(KaraokeBackdrop.drawsDesktopPicture(karaoke: true, background: .myVideos, raised: false))
        XCTAssertTrue(KaraokeBackdrop.drawsDesktopPicture(karaoke: true, background: .wallpaper, raised: true),
                      "the raised screen is above every window: clear would show the apps")
        XCTAssertFalse(KaraokeBackdrop.drawsDesktopPicture(karaoke: true, background: .wallpaper, raised: false),
                       "My Wallpaper beneath the icons shows the desktop itself")
        XCTAssertFalse(KaraokeBackdrop.drawsDesktopPicture(karaoke: false, background: .musicVideo, raised: false))
    }

    func testASystemDesktopPictureDecodesForTheFallback() async throws {
        let url = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Sonoma.heic")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "no Sonoma picture on this Mac")
        let image = await CustomWallpaperView.decode(url)
        let decoded = try XCTUnwrap(image, "a desktop picture is drawn, not left black")
        XCTAssertGreaterThan(decoded.size.width, 1000)
    }
}
