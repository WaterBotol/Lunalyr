import XCTest
@testable import VersoCustom

/// Echo's repeats, over and under the line.
@MainActor
final class EchoRoomTests: XCTestCase {
    private let room = EchoRoom(clear: 60, size: 80)

    func testRowsRecedeOnBothSides() {
        var last = (y: Double.infinity, width: Double.infinity)
        for row in stride(from: 0.6, through: 5, by: 0.4) {
            let floor = room.project(200, up: 0, row: row, side: 1), ceiling = room.project(200, up: 0, row: row, side: -1)
            XCTAssertGreaterThan(floor.y, 0); XCTAssertLessThan(ceiling.y, 0)
            XCTAssertLessThan(floor.y, last.y, "nearer the line the further off"); XCTAssertGreaterThan(floor.y, 60, "and never behind it"); XCTAssertLessThan(floor.x, last.width, "and smaller")
            last = (floor.y, floor.x)
            // Both read upright: a letter's head is over its foot.
            for side in [1.0, -1.0] { XCTAssertLessThan(room.project(0, up: 60, row: row, side: side).y, room.project(0, up: 0, row: row, side: side).y) }
        }
    }

    /// Drifting on by a whole row is where the next row was: no jump.
    func testTheRowsComeAndGoWithoutAJump() {
        XCTAssertEqual(EchoRoom.seen(0), 0, accuracy: 1e-6); XCTAssertEqual(EchoRoom.seen(Double(EchoRoom.rows)), 0, accuracy: 0.002)
        for step in 0..<500 { XCTAssertLessThan(abs(EchoRoom.seen(Double(step + 1) / 100) - EchoRoom.seen(Double(step) / 100)), 0.02) }
    }

    func testAWordLandsABeatLaterOnEachRow() {
        func when(_ row: Double) -> Double { stride(from: 9.0, to: 13, by: 0.01).first { EchoRoom.landed(10, row: row, at: $0, reduceMotion: false) > 0.5 }! }
        XCTAssertEqual(when(2) - when(1), EchoRoom.beat, accuracy: 0.011); XCTAssertEqual(when(5) - when(1), 4 * EchoRoom.beat, accuracy: 0.011)
        XCTAssertEqual(EchoRoom.landed(10, row: 1, at: 9.9, reduceMotion: false), 0); XCTAssertEqual(EchoRoom.landed(10, row: 5, at: 14, reduceMotion: false), 1, accuracy: 0.001)
        // Reduce Motion: every row at once.
        XCTAssertEqual(EchoRoom.landed(10, row: 1, at: 10.1, reduceMotion: true), EchoRoom.landed(10, row: 6, at: 10.1, reduceMotion: true))
    }

    func testOnlyThePhraseBeingSungEchoes() {
        let pieces = ["we ", "keep ", "dreaming ", "under ", "neon"].enumerated().map { MenuBarLineView.Piece(text: $1, start: Double($0)) }
        let phrases = EchoRoom.phrases(pieces, starts: [0, 3])
        XCTAssertEqual(phrases.map { $0.pieces.map(\.text).joined() }, ["we keep dreaming", "under neon"]); XCTAssertEqual(phrases.map(\.until), [3, nil])
        XCTAssertEqual(EchoRoom.phrases([.init(text: "all of it", start: nil)], starts: []).count, 1)
    }

    /// Rows never run into each other.
    func testEveryRowIsClearOfTheNext() {
        for row in stride(from: 0.8, through: 3.5, by: 0.1) { for side in [1.0, -1.0] {
            let a = room.project(0, up: 0, row: row, side: side).y, b = room.project(0, up: 0, row: row + 1, side: side).y
            XCTAssertGreaterThan(abs(a - b), 0.36 * 80 * EchoRoom.lean * (EchoRoom.scale(row) + EchoRoom.scale(row + 1)))
        } }
    }
}
