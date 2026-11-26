import XCTest
@testable import VersoCustom

/// The lyric sheet in the menu-bar panel: where a click seeks to, through
/// the player's own seek, and that nothing shows while lyrics are hidden.
/// Fake players only; no Apple event leaves the test.
@MainActor
final class LyricSheetTests: XCTestCase {
    func testAClickSeeksToTheLineLessTheOffsets() {
        XCTAssertEqual(LyricSheet.playerTime(forLineStart: 30, lyricOffset: 0, songOffset: 0), 30)
        // Positive offsets show lyrics earlier, so the player is behind lyric time.
        XCTAssertEqual(LyricSheet.playerTime(forLineStart: 30, lyricOffset: 0.5, songOffset: 0.25), 29.25, accuracy: 0.0001)
        XCTAssertEqual(LyricSheet.playerTime(forLineStart: 30, lyricOffset: -1, songOffset: 0), 31, accuracy: 0.0001)
        XCTAssertEqual(LyricSheet.playerTime(forLineStart: 0.2, lyricOffset: 1, songOffset: 0), 0, "never before the start")
    }

    func testPlayingFromALineUsesThePlayersSeek() throws {
        let scene = UISnapshotScene(player: .playing)
        defer { scene.tearDown() }
        scene.settings.lyricOffset = 0.5
        scene.setSongOffset(0.25)
        let line = LyricSheet.Line(index: 3, text: "Counting every mile", start: 90)
        LyricSheet.play(from: line, models: scene.models)
        scene.pump()
        XCTAssertEqual(scene.harness.music.position, 89.25, accuracy: 0.01)
        XCTAssertEqual(scene.harness.players.sent.filter { $0.source.contains("set player position") }.count, 1,
                       "one seek, the player's own")
    }

    func testTheLiveSheetIsEmptyWithNothingPlaying() {
        let scene = UISnapshotScene(player: .idle)
        defer { scene.tearDown() }
        XCTAssertTrue(LyricSheet.live(scene.models).isEmpty)
    }

    func testTheExtrasPanelCasesCoverTheSheet() {
        let names = UISnapshotCatalogue.extras.map(\.name)
        XCTAssertTrue(names.contains("extras/menu-bar-lyric-sheet-open"))
        XCTAssertTrue(names.contains("extras/menu-bar-lyric-sheet-hidden-lyrics"))
    }
}
