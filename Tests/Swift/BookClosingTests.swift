import SwiftUI
import XCTest
@testable import VersoCustom

/// Book's own player: the page closes into the book it is, and the player is
/// its front board (`BookClosing.swift`).
@MainActor
final class BookClosingTests: XCTestCase {
    func testTheBookShutsOnlyWhereItsPageIs() {
        let book = BookOnDesktop()
        book.setPage(true, on: 1)
        book.playerMoves(to: 2)
        XCTAssertNil(book.shut)
        XCTAssertFalse(book.dressed.contains(2), "another layout keeps the plain player")
        book.playerMoves(to: 1)
        XCTAssertEqual(book.shut, 1)
        XCTAssertFalse(book.arrivedShut, "it closes")
        XCTAssertTrue(book.dressed.contains(1))
        book.playerMoves(to: nil)
        XCTAssertNil(book.shut)
        XCTAssertTrue(book.dressed.contains(1), "still a book while it fades")
    }

    func testASongChangeUnderThePlayer() {
        let book = BookOnDesktop()
        book.setPage(true, on: 1)
        book.playerMoves(to: 1)
        book.setPage(false, on: 1)
        XCTAssertNil(book.shut)
        XCTAssertTrue(book.dressed.contains(1), "the player keeps its dress while it is up")
        book.setPage(true, on: 1)
        XCTAssertEqual(book.shut, 1)
        XCTAssertTrue(book.arrivedShut, "the next page comes up already shut")
        book.playerMoves(to: nil)
        book.setPage(false, on: 1)
        book.playerMoves(to: 1)
        XCTAssertFalse(book.dressed.contains(1), "no page there now: the plain player")
    }

    func testAPlainPlayerIsNotTurnedIntoABookMidway() {
        let book = BookOnDesktop()
        book.playerMoves(to: 1)
        book.setPage(true, on: 1)
        XCTAssertNil(book.shut)
        XCTAssertFalse(book.dressed.contains(1))
    }

    func testThePoseBeginsAsThePageAndEndsAsTheCard() {
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 1920, height: 1080), CGSize(width: 3440, height: 1440)] {
            let open = BookPose(shut: 0, stage: stage), top = BookPose.thick + open.right
            let corner = open.seen(SIMD3(open.wide, BookPose.page.height / 2, top))
            XCTAssertEqual(corner.x, stage.width / 2, accuracy: 0.5, "the open book fills the stage")
            XCTAssertEqual(corner.y, stage.height / 2, accuracy: 0.5)
            let shut = BookPose(shut: 1, stage: stage), face = BookPose.thick * 2 + shut.right
            XCTAssertEqual(shut.cover, 0, accuracy: 1e-9)
            XCTAssertEqual(shut.right, BookPose.block, accuracy: 1e-6, "every page is under the board")
            XCTAssertEqual(shut.left, 0, accuracy: 1e-6)
            for (x, y) in [(0.0, -280.0), (412.0, 280.0)] {
                let at = shut.seen(SIMD3(x, y, face))
                XCTAssertEqual(at.x, x - 206, accuracy: 0.5, "the board is the player's card")
                XCTAssertEqual(at.y, y, accuracy: 0.5)
            }
            XCTAssertGreaterThan(shut.seen(SIMD3(412, 280, 0)).x, 206 + 30, "seen from the side of its pages")
        }
    }

    func testEveryPoseOnTheWayCanBeDrawn() {
        var flying = 0
        for step in 0...200 {
            let pose = BookPose(shut: Double(step) / 200, stage: CGSize(width: 1728, height: 1117))
            XCTAssertTrue(pose.floats.allSatisfy(\.isFinite), "\(step)")
            XCTAssertGreaterThan(pose.zoom, 0.5)
            flying = max(flying, pose.air.count)
        }
        XCTAssertGreaterThan(flying, 6, "a flurry, not one page at a time")
    }

    /// The closed book lies exactly where the player comes up.
    func testShutItIsTheCardInTheMiddle() throws {
        let stage = CGSize(width: 1000, height: 800)
        let board = try XCTUnwrap(BookBoard.picture(of: nil))
        func alpha(_ shut: Double) throws -> (CGFloat, CGFloat) -> CGFloat {
            let renderer = ImageRenderer(content: Color.white.frame(width: stage.width, height: stage.height)
                .modifier(BookClosing(shut: shut, board: board, stage: stage)))
            let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            return { picture.colorAt(x: Int($0), y: Int($1))?.alphaComponent ?? -1 }
        }
        let width = DesktopPlayerView.width, height = DesktopPlayerView.height
        let left = (stage.width - width) / 2, top = (stage.height - height) / 2
        let shut = try alpha(1), open = try alpha(0)
        for (x, y) in [(left + 6, top + 12), (left + width - 6, top + 12), (left + 6, top + height - 12), (left + width - 6, top + height - 12)] {
            XCTAssertGreaterThan(shut(x, y), 0.98, "\(x) \(y)")
        }
        XCTAssertLessThan(shut(left - 12, 400), 0.8, "only its shadow beside it")
        XCTAssertGreaterThan(shut(left + width + 24, 400), 0.98, "the thickness of its pages on the right")
        XCTAssertGreaterThan(shut(500, top + height + 24), 0.98, "and at the foot")
        XCTAssertLessThan(shut(left + width + 80, 400), 0.8)
        XCTAssertLessThan(shut(20, 20), 0.05, "the wallpaper shows around it")
        XCTAssertGreaterThan(open(20, 20), 0.98, "an open page fills the stage")
    }
}
