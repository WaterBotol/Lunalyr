import XCTest
@testable import VersoCustom

/// Karaoke stops after each song (`KaraokeSongEndRule`), and Player: AirPlay
/// pauses through the system Now Playing.
final class KaraokeSongEndTests: XCTestCase {
    func testItPausesJustBeforeTheEndOnce() {
        let d = 240.0
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: 200, duration: d, playing: true, isStream: false, stopped: false))
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: d - 1, duration: d, playing: true, isStream: false, stopped: false))
        XCTAssertTrue(KaraokeSongEndRule.pausesNow(position: d - 0.7, duration: d, playing: true, isStream: false, stopped: false))
        XCTAssertTrue(KaraokeSongEndRule.pausesNow(position: d + 2, duration: d, playing: true, isStream: false, stopped: false),
                      "a late reading still pauses")
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: d - 0.5, duration: d, playing: true, isStream: false, stopped: true),
                       "stopped once: play goes on to the next song")
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: d - 0.5, duration: d, playing: false, isStream: false, stopped: false))
    }

    func testStreamsJinglesAndBadLengthsAreLeftAlone() {
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: 10, duration: 0, playing: true, isStream: true, stopped: false))
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: 14.5, duration: 15, playing: true, isStream: false, stopped: false))
        XCTAssertFalse(KaraokeSongEndRule.pausesNow(position: .nan, duration: 240, playing: true, isStream: false, stopped: false))
    }

    func testPlayingItAgainStopsItAgain() {
        XCTAssertTrue(KaraokeSongEndRule.rearms(position: 12, duration: 240))
        XCTAssertFalse(KaraokeSongEndRule.rearms(position: 237, duration: 240))
    }

    func testASongThatSlippedPastTheEndPausesTheNextOne() {
        XCTAssertTrue(KaraokeSongEndRule.endedUnstopped(lastPosition: 239.2, duration: 240, stopped: false))
        XCTAssertFalse(KaraokeSongEndRule.endedUnstopped(lastPosition: 239.2, duration: 240, stopped: true),
                       "stopped, then played on: the next song plays")
        XCTAssertFalse(KaraokeSongEndRule.endedUnstopped(lastPosition: 120, duration: 240, stopped: false), "skipped")
        XCTAssertFalse(KaraokeSongEndRule.endedUnstopped(lastPosition: nil, duration: 240, stopped: false))
    }

    func testMusicAndSpotifyHaveARealPause() {
        XCTAssertTrue(MusicBackend().commandScript(.pause).source.contains("pause"))
        XCTAssertFalse(MusicBackend().commandScript(.pause).source.contains("playpause"))
        XCTAssertFalse(SpotifyBackend().commandScript(.pause).source.contains("playpause"))
    }
}
