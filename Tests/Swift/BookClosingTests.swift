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

    /// Settings › General › Player over Book.
    func testTheStandardPlayerLeavesThePageOpen() throws {
        let book = BookOnDesktop()
        var look = BookPlayerLook.standard
        book.dresses = { look == .book }
        book.setPage(true, on: 1)
        book.playerMoves(to: 1)
        XCTAssertNil(book.shut)
        XCTAssertFalse(book.dressed.contains(1))
        XCTAssertFalse(book.rests(on: 1))
        look = .book
        XCTAssertNil(book.shut, "not midway: the next time it comes up")
        book.playerMoves(to: nil)
        book.playerMoves(to: 1)
        XCTAssertEqual(book.shut, 1)

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BookPlayerLook"))
        defaults.removePersistentDomain(forName: "BookPlayerLook")
        let options = DesktopOptions(defaults: defaults)
        XCTAssertEqual(options.bookPlayer, .book, "as it was before there was a choice")
        options.bookPlayer = .standard
        XCTAssertEqual(DesktopOptions(defaults: defaults).bookPlayer, .standard)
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
            let foot = shut.seen(SIMD3(412, 280, 0))
            XCTAssertGreaterThan(foot.y, 280 + 30, "the thickness of its pages shows at the foot")
            XCTAssertGreaterThan(foot.x, 206 + 10)
            XCTAssertEqual(shut.desk.middle.x, 0, accuracy: 0.5, "the desk lies as its picture has it")
            XCTAssertEqual(shut.desk.middle.y, 0, accuracy: 0.5)
            XCTAssertEqual(shut.desk.scale, 1, accuracy: 0.001)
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
        XCTAssertGreaterThan(flying, 2, "one page after another, overlapping")
    }

    /// The board never leaves the pages it is bound to: its hinge is level
    /// with the gutter, it goes up without a jump, and until the board is
    /// lifted its other edge lies on the desk.
    func testTheBoardHangsOnItsSpine() {
        let board = Double(DesktopPlayerView.width)
        var before = BookPose(shut: 0, stage: CGSize(width: 1728, height: 1117))
        for step in 1...400 {
            let pose = BookPose(shut: Double(step) / 400, stage: CGSize(width: 1728, height: 1117))
            XCTAssertGreaterThanOrEqual(pose.hinge.y, before.hinge.y - 1.5, "\(step)")
            XCTAssertEqual(pose.hinge.y, before.hinge.y, accuracy: 4, "no jump at \(step)")
            XCTAssertEqual(pose.cover, before.cover, accuracy: 0.09, "no jump at \(step)")
            let edge = pose.hinge.y + board * sin(pose.cover)
            if step <= 234 { XCTAssertEqual(edge, BookPose.thick, accuracy: 0.01, "on the desk at \(step)") }
            XCTAssertGreaterThanOrEqual(edge, BookPose.thick - 0.01, "never through it")
            before = pose
        }
        XCTAssertEqual(before.hinge.y, BookPose.thick + BookPose.block, accuracy: 1e-6)
    }

    func testEveryLanguageHasItsSmallPrint() throws {
        for language in BookLanguage.allCases {
            let page = NSBitmapImageRep(cgImage: try XCTUnwrap(BookPrint.page(in: language)))
            func ink(_ y: Double) -> Double {
                stride(from: 50, to: 360, by: 1).map { Double(page.colorAt(x: $0 * BookPrint.scale, y: Int(y * Double(BookPrint.scale)))?.whiteComponent ?? 0) }.reduce(0, +)
            }
            XCTAssertEqual(ink(20), 0, "a margin at the head")
            XCTAssertGreaterThan((0..<8).map { ink(BookPrint.head + Double($0) * 1.8) }.max() ?? 0, 5, language.rawValue)
            XCTAssertGreaterThan((0..<8).map { ink(BookPrint.head + Double(BookPrint.rows - 2) * BookPrint.pitch + Double($0) * 1.8) }.max() ?? 0, 2, "set to the foot")
        }
        XCTAssertNotNil(BookBoard.picture(of: nil, language: .japanese))
    }

    func testEveryAtmosphereHasItsDeskAndCover() throws {
        for room in BookAtmosphere.allCases {
            let picture = try XCTUnwrap(BookDesk(atmosphere: room).picture, room.rawValue)
            XCTAssertEqual(Double(picture.width) / Double(picture.height), BookDesk.area.width / BookDesk.area.height, accuracy: 0.01)
            XCTAssertEqual(BookDesk(atmosphere: room).floats.count, 30, "as wlDeskFloats")
        }
        func room(_ degrees: Double) -> BookAtmosphere {
            BookAtmosphere(ArtworkPalette(accent: .hsb(degrees / 360, 0.7, 0.7), deep: .init(0, 0, 0), fromArtwork: true))
        }
        XCTAssertEqual([room(8), room(40), room(120), room(210), room(300), room(350)], [.ember, .ember, .grove, .night, .rose, .ember])
        XCTAssertEqual(BookAtmosphere(.neutral), .noir)
    }

    /// The player's words read on the cloth in every light: 4.5:1 for the
    /// smallest, at the brightest spot under them.
    func testTheWordsReadOnEveryBoard() throws {
        for hue in stride(from: 0.0, to: 360, by: 30) {
            let artwork = NSImage(size: CGSize(width: 24, height: 24), flipped: false) { rect in
                NSColor(hue: hue / 360, saturation: 0.8, brightness: 0.8, alpha: 1).setFill(); rect.fill(); return true
            }
            let board = NSBitmapImageRep(cgImage: try XCTUnwrap(BookBoard.shut(of: artwork)))
            let k = board.pixelsWide / 412
            for y in stride(from: 380, to: 540, by: 16) { for x in stride(from: 30, to: 390, by: 24) {
                var sum = ArtworkPalette.RGB(0, 0, 0)
                for dy in 0..<8 { for dx in 0..<8 {
                    let c = try XCTUnwrap(board.colorAt(x: x * k + dx, y: y * k + dy)?.usingColorSpace(.sRGB))
                    sum = .init(sum.red + c.redComponent / 64, sum.green + c.greenComponent / 64, sum.blue + c.blueComponent / 64)
                } }
                XCTAssertGreaterThan(sum.contrastWithWhite, 7, "hue \(hue) at \(x) \(y)")
            } }
        }
    }

    func testTheShutBookStaysBetweenSongs() {
        let book = BookOnDesktop()
        book.setPage(true, on: 1)
        book.playerMoves(to: 1)
        XCTAssertTrue(book.rests(on: 1))
        book.setPage(false, on: 1)
        XCTAssertTrue(book.rests(on: 1), "its desk stays under the player")
        book.playerMoves(to: nil)
        XCTAssertFalse(book.rests(on: 1))
    }

    /// The closed book lies exactly where the player comes up.
    func testShutItIsTheCardInTheMiddle() throws {
        let stage = CGSize(width: 1000, height: 800)
        let board = try XCTUnwrap(BookBoard.picture(of: nil))
        func alpha(_ shut: Double) throws -> (CGFloat, CGFloat) -> CGFloat {
            let renderer = ImageRenderer(content: Color.white.frame(width: stage.width, height: stage.height)
                .modifier(BookClosing(shut: shut, board: board, desk: BookDesk(atmosphere: .noir), stage: stage)))
            let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            return { picture.colorAt(x: Int($0), y: Int($1))?.alphaComponent ?? -1 }
        }
        let width = DesktopPlayerView.width, height = DesktopPlayerView.height
        let left = (stage.width - width) / 2, top = (stage.height - height) / 2
        let shut = try alpha(1), open = try alpha(0)
        for (x, y) in [(left + 6, top + 12), (left + width - 6, top + 12), (left + 6, top + height - 12), (left + width - 6, top + height - 12)] {
            XCTAssertGreaterThan(shut(x, y), 0.98, "\(x) \(y)")
        }
        XCTAssertGreaterThan(shut(500, top + height + 24), 0.98, "the thickness of its pages at the foot")
        XCTAssertGreaterThan(open(20, 20), 0.98, "an open page fills the stage")
    }
}
