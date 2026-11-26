import XCTest
@testable import VersoCustom

final class MusicPlayNextTests: XCTestCase {
    private func result(_ target: PlayerSearchResult.Target, kind: PlayerSearchResult.Kind = .song) -> PlayerSearchResult {
        PlayerSearchResult(id: "r", kind: kind, title: "Idol", artist: "YOASOBI", album: "Idol - Single",
                           artworkURL: nil, target: target, inLibrary: false)
    }

    func testLibraryIDIsTheSameNumberInDecimal() {
        XCTAssertEqual(MusicPlayNext.librarySong(persistentID: "4940B36A4889AF8A"), .library("5278416032343109514"))
        XCTAssertEqual(MusicPlayNext.librarySong(persistentID: "ffffffffffffffff"), .library("18446744073709551615"))
        XCTAssertNil(MusicPlayNext.librarySong(persistentID: ""))
        XCTAssertNil(MusicPlayNext.librarySong(persistentID: "0000000000000000"))
        XCTAssertNil(MusicPlayNext.librarySong(persistentID: "XYZ"))
        XCTAssertNil(MusicPlayNext.librarySong(persistentID: "1FFFFFFFFFFFFFFFF"))
    }

    func testStoreIDComesFromTheAddress() {
        let album = URL(string: "music://music.apple.com/au/album/idol/1679278166?i=1679278167&uo=4")!
        XCTAssertEqual(MusicPlayNext.storeID(in: album), "1679278167")
        let song = URL(string: "music://music.apple.com/au/song/idol/1679278167")!
        XCTAssertEqual(MusicPlayNext.storeID(in: song), "1679278167")
        let wholeAlbum = URL(string: "music://music.apple.com/au/album/idol/1679278166?uo=4")!
        XCTAssertNil(MusicPlayNext.storeID(in: wholeAlbum))
        let odd = URL(string: "music://music.apple.com/au/album/idol/1679278166?i=12a")!
        XCTAssertNil(MusicPlayNext.storeID(in: odd))
    }

    func testOnlySongsGoToUpNext() {
        XCTAssertEqual(MusicPlayNext.song(for: result(.libraryTrack(persistentID: "4940B36A4889AF8A"))),
                       .library("5278416032343109514"))
        let address = URL(string: "music://music.apple.com/au/album/idol/1679278166?i=1679278167")!
        XCTAssertEqual(MusicPlayNext.song(for: result(.address(address))), .catalogue("1679278167"))
        XCTAssertNil(MusicPlayNext.song(for: result(.address(address), kind: .album)))
        XCTAssertNil(MusicPlayNext.song(for: result(.spotifySearch("idol"))))
    }

    func testAnswers() {
        XCTAssertEqual(MusicPlayNext.parse(#"{"type":"inserted","v":1,"status":0,"next":true}"#), .next)
        XCTAssertEqual(MusicPlayNext.parse(#"{"type":"inserted","v":1,"status":0,"next":false}"#), .notNext(status: 0))
        XCTAssertEqual(MusicPlayNext.parse(#"{"type":"inserted","v":1,"status":3,"next":true}"#), .notNext(status: 3))
        XCTAssertEqual(MusicPlayNext.parse(#"{"type":"error","code":"symbols"}"#), .failed("helper: symbols"))
        XCTAssertEqual(MusicPlayNext.parse("not json"), .failed("unreadable answer"))
    }

    private func shell(_ script: String) -> MusicPlayNext.Command {
        MusicPlayNext.Command(executable: URL(fileURLWithPath: "/bin/sh")) { ["-c", script] }
    }

    func testTheHelperGetsTheSongInItsEnvironmentOnly() async {
        let command = shell(#"""
        ok=false
        if [ "$LUNALYR_INSERT_KIND" = library ] && [ "$LUNALYR_INSERT_ID" = 42 ] && [ -z "$HOME" ]; then ok=true; fi
        printf '{"type":"inserted","v":1,"status":0,"next":%s}\n' "$ok"
        """#)
        let outcome = await MusicPlayNext.insert(.library("42"), command: command)
        XCTAssertEqual(outcome, .next)
    }

    func testTheLastLineIsTheAnswer() async {
        let command = shell(#"echo noise; echo '{"type":"inserted","v":1,"status":0,"next":false}'"#)
        let outcome = await MusicPlayNext.insert(.catalogue("1"), command: command)
        XCTAssertEqual(outcome, .notNext(status: 0))
    }

    func testASlowHelperIsStopped() async {
        let started = Date()
        let outcome = await MusicPlayNext.insert(.catalogue("1"), command: shell("sleep 5"), timeout: 0.5)
        XCTAssertEqual(outcome, .failed("timed out"))
        XCTAssertLessThan(Date().timeIntervalSince(started), 3)
    }

    func testNoHelperMeansTheOldWay() async {
        let missing = MusicPlayNext.Command(executable: URL(fileURLWithPath: "/bin/sh")) { nil }
        let outcome = await MusicPlayNext.insert(.catalogue("1"), command: missing)
        XCTAssertEqual(outcome, .failed("helper missing"))
        let silent = await MusicPlayNext.insert(.catalogue("1"), command: shell("exit 0"))
        XCTAssertEqual(silent, .failed("no answer (exit 0)"))
    }
}
