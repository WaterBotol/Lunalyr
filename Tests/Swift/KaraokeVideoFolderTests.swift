import Foundation
import XCTest
@testable import VersoCustom

/// Karaoke's "My Videos" folder (`KaraokeVideoFolder`). No media is played
/// here: the folder tests use empty files, and no player is made.
@MainActor
final class KaraokeVideoFolderTests: XCTestCase {
    private func folder(_ names: [String], directories: [String] = []) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("karaoke-videos-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        for name in names {
            XCTAssertTrue(FileManager.default.createFile(atPath: url.appendingPathComponent(name).path, contents: Data()))
        }
        for name in directories {
            try FileManager.default.createDirectory(at: url.appendingPathComponent(name, isDirectory: true),
                                                    withIntermediateDirectories: true)
        }
        return url
    }

    func testTheFolderListsItsVideosOnlySortedByName() throws {
        let url = try folder(["b.mov", "notes.txt", "a10.mp4", "a2.mp4", "C.M4V", ".hidden.mp4", "cover.jpg",
                              "song.mp3", "clip.MP4"],
                             directories: ["folder.mp4", "inside"])
        FileManager.default.createFile(atPath: url.appendingPathComponent("inside/deep.mp4").path, contents: Data())
        let names = KaraokeVideoFolder.videos(in: url).map(\.lastPathComponent)
        XCTAssertEqual(names, ["a2.mp4", "a10.mp4", "b.mov", "C.M4V", "clip.MP4"])
    }

    func testAnEmptyOrMissingFolderIsNotUsable() throws {
        XCTAssertFalse(KaraokeVideoFolder.isUsable(nil))
        XCTAssertFalse(KaraokeVideoFolder.isUsable(try folder(["readme.txt"])))
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-\(UUID().uuidString)")
        XCTAssertFalse(KaraokeVideoFolder.isUsable(missing))
        XCTAssertEqual(KaraokeVideoFolder.videos(in: missing), [])
        XCTAssertTrue(KaraokeVideoFolder.isUsable(try folder(["one.mov"])))
    }

    /// A fixed generator, so the shuffle is checked rather than hoped for.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    func testEachPassPlaysEveryVideoOnceShuffledAndNeverRepeatsAcrossTheSeam() {
        let videos = (1...6).map { URL(fileURLWithPath: "/videos/clip\($0).mp4") }
        var generator = Seeded(state: 7)
        var last: URL?
        var orders: Set<[URL]> = []
        for _ in 0..<200 {
            let pass = KaraokeVideoFolder.order(videos, after: last, using: &generator)
            XCTAssertEqual(Set(pass), Set(videos))
            XCTAssertEqual(pass.count, videos.count)
            if let last { XCTAssertNotEqual(pass.first, last, "no clip twice in a row") }
            last = pass.last
            orders.insert(pass)
        }
        XCTAssertGreaterThan(orders.count, 100, "the order changes from pass to pass")
        // One video loops on its own; none gives nothing.
        let one = [videos[0]]
        XCTAssertEqual(KaraokeVideoFolder.order(one, after: videos[0], using: &generator), one)
        XCTAssertEqual(KaraokeVideoFolder.order([], after: nil, using: &generator), [])
    }
}
