import simd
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

    /// The film ends with the cover exactly where the player comes up, seen
    /// square on (the owner, 24 Dec 2026: "the 3d book in the middle is kinda
    /// uh weird angle looking").
    func testTheFilmBeginsOnThePageAndEndsAsTheCard() throws {
        let shots = BookShot.all
        XCTAssertEqual(shots.count, 205, "3.4 seconds at 60, and the first")
        let first = try XCTUnwrap(shots.first), last = try XCTUnwrap(shots.last)
        XCTAssertEqual(first.angle, .pi, accuracy: 1e-4); XCTAssertEqual(last.angle, 0, accuracy: 1e-6)
        XCTAssertEqual(first.near, 1); XCTAssertLessThan(last.near, 0.4)
        for (corner, wanted) in zip(last.cover, [(-206.0, -280.0), (206, -280), (206, 280), (-206, 280)]) {
            XCTAssertEqual(corner[0], wanted.0, accuracy: 0.01); XCTAssertEqual(corner[1], wanted.1, accuracy: 0.01)
        }
        // No jump anywhere: the board and the eye go from each frame to the next.
        for (a, b) in zip(shots, shots.dropFirst()) {
            XCTAssertLessThan(abs(a.angle - b.angle), 0.09); XCTAssertLessThan(abs(a.near / b.near - 1), 0.03)
            for (p, q) in zip(a.desk, b.desk) { XCTAssertLessThan(hypot(p[0] - q[0], p[1] - q[1]), 120) }
        }
        // And from the stage back to the cover.
        let flat = BookShot.flat(last.cover)
        for (point, wanted) in [(SIMD3<Float>(-206, -280, 1), SIMD2<Float>(0, 0)), (SIMD3(206, 280, 1), SIMD2(1, 1)), (SIMD3(0, 0, 1), SIMD2(0.5, 0.5))] {
            let at = simd_mul(flat, point)
            XCTAssertEqual(at.x / at.z, wanted.x, accuracy: 1e-4); XCTAssertEqual(at.y / at.z, wanted.y, accuracy: 1e-4)
        }
    }

    /// Wherever it is, the open book fills the stage at first, and the cover
    /// is the card at the end.
    func testTheFilmFillsAnyStage() throws {
        for stage in [CGSize(width: 1728, height: 1117), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440), CGSize(width: 3440, height: 1440), CGSize(width: 3008, height: 1692)] {
            let first = BookTableRenderer.closer(0, stage: stage)
            XCTAssertGreaterThanOrEqual(2600 * first + 0.01, stage.width); XCTAssertGreaterThanOrEqual(1500 * first + 0.01, stage.height)
            XCTAssertEqual(BookTableRenderer.closer(1, stage: stage), 1)
        }
        XCTAssertEqual(BookTableRenderer.closer(0, stage: CGSize(width: 2560, height: 1440)), 1)
    }

    /// The film takes over from the page in the page's own light, whatever the
    /// desk's is, and is in the desk's alone well before the book is shut.
    func testEveryDeskTakesOverInThePagesLight() throws {
        let stage = CGSize(width: 1728, height: 1117), board = try XCTUnwrap(BookBoard.picture(of: nil))
        for desk in BookAtmosphere.allCases {
            let picture = try XCTUnwrap(BookTableRenderer.shared.picture(BookOnTable(shut: 0.09, board: board, atmosphere: desk, stage: stage), part: CGRect(origin: .zero, size: stage), scale: 0.1))
            let bitmap = NSBitmapImageRep(cgImage: picture)
            var mean = SIMD3<Double>()
            for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide {
                let c = try XCTUnwrap(bitmap.colorAt(x: x, y: y)); mean += SIMD3(c.redComponent, c.greenComponent, c.blueComponent)
            } }
            mean /= Double(bitmap.pixelsHigh * bitmap.pixelsWide)
            for (it, page) in [(mean.x, 0.80), (mean.y, 0.77), (mean.z, 0.71)] { XCTAssertEqual(it, page, accuracy: 0.07, "\(desk) \(mean)") }
            XCTAssertEqual(BookTableRenderer.light(0.5, on: desk), SIMD4(1, 1, 1, 0))
        }
    }

    /// Both reels are whole, and any frame can be had, whichever way it goes.
    func testTheFilmCanBeReadEitherWay() throws {
        let film = BookFilm()
        for number in [0, 100, 101, 60, 204] { XCTAssertEqual(try XCTUnwrap(film.exactly(number, on: .night), "\(number)").number, number) }
        for closing in [true, false] {
            let last = closing ? 40 : 164
            for number in closing ? Array(0...40) : Array((164...204).reversed()) { _ = film.frame(number, closing: closing, on: .night); usleep(8000) }
            let end = Date().addingTimeInterval(3)
            while film.frame(last, closing: closing, on: .night)?.number != last, Date() < end { usleep(5000) }
            XCTAssertEqual(film.frame(last, closing: closing, on: .night)?.number, last)
        }
        // Asked for faster than it can be read, there is always a book.
        for number in stride(from: 204, through: 0, by: -3) { XCTAssertNotNil(film.frame(number, closing: false, on: .night), "\(number)") }
        // Another desk's film is never taken for this one's.
        let changed = Date().addingTimeInterval(3)
        while film.frame(90, closing: true, on: .rose)?.number != 90, Date() < changed { usleep(5000) }
        let rose = try XCTUnwrap(film.frame(90, closing: true, on: .rose)), night = try XCTUnwrap(BookFilm().exactly(90, on: .night))
        func light(_ picture: CVPixelBuffer) throws -> [Double] {
            CVPixelBufferLockBaseAddress(picture, .readOnly); defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(picture, 0)), row = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
            return stride(from: 20, to: 1480, by: 73).flatMap { y in stride(from: 20, to: 2560, by: 97).map { x in Double(base.load(fromByteOffset: y * row + x * 2, as: UInt16.self)) / 65535 } }
        }
        func apart(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.reduce(0, +) / Double(a.count) }
        let same = try XCTUnwrap(BookFilm().exactly(90, on: .rose))
        XCTAssertLessThan(apart(try light(rose.picture), try light(same.picture)), 0.001)
        XCTAssertGreaterThan(apart(try light(rose.picture), try light(night.picture)), 0.01, "each desk its own")
        // Turned round half way.
        let end = Date().addingTimeInterval(3)
        while film.frame(90, closing: true, on: .night)?.number != 90, Date() < end { usleep(5000) }
        XCTAssertEqual(film.frame(90, closing: true, on: .night)?.number, 90)
        film.forget()
    }

    /// The page gives way once, and is gone before the book is lifted.
    func testThePageGivesWayToTheFilm() {
        XCTAssertEqual(BookClosing.fade(0), 1); XCTAssertEqual(BookClosing.fade(BookShot.page), 0, accuracy: 1e-9)
        XCTAssertEqual(BookClosing.scale(0), 1, accuracy: 1e-9)
        var before = (1.0, 1.0)
        for step in 1...100 {
            let shut = BookShot.page * Double(step) / 100, now = (BookClosing.scale(shut), BookClosing.fade(shut))
            XCTAssertLessThanOrEqual(now.0, before.0 + 1e-9); XCTAssertLessThanOrEqual(now.1, before.1 + 1e-9)
            before = now
        }
        XCTAssertTrue(BookShot.readsPage(0)); XCTAssertFalse(BookShot.readsPage(BookShot.page))
        XCTAssertGreaterThan(BookShot.all[BookShot.number(BookShot.page)].angle, .pi - 0.02)
    }

    func testEveryAtmosphereHasItsDeskAndCover() throws {
        for room in BookAtmosphere.allCases {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "BookDesk-\(room.rawValue)", withExtension: "heic"), room.rawValue)
            let picture = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)))
            XCTAssertEqual(Double(picture.pixelsWide) / Double(picture.pixelsHigh), 2600.0 / 2250, accuracy: 0.01, "the picture, and its cloth under it")
            XCTAssertNotNil(BookFilm().exactly(100, on: room), "\(room.rawValue) has its film")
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

    /// A new cover under the shut book is painted aside: the player's card
    /// keeps the last one until then, and takes next to no time to ask.
    func testANewCoverDoesNotHoldThePlayerUp() async throws {
        func tile(_ hue: CGFloat) -> NSImage {
            let image = NSImage(size: CGSize(width: 900, height: 900)); image.lockFocus()
            NSColor(hue: hue, saturation: 0.8, brightness: 0.8, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 900, height: 900).fill(); image.unlockFocus()
            return image
        }
        BookBoard.forget()
        let one = tile(0.02), two = tile(0.6), first = try XCTUnwrap(BookBoard.shown(of: one)), before = BookOnDesktop.shared.boards
        let asked = Date(), waiting = BookBoard.shown(of: two)
        XCTAssertLessThan(Date().timeIntervalSince(asked), 0.03)
        XCTAssertTrue(waiting === first, "the last song's until this one's is there")
        let end = Date().addingTimeInterval(5)
        while BookOnDesktop.shared.boards == before, Date() < end { try await Task.sleep(nanoseconds: 5_000_000) }
        let now = try XCTUnwrap(BookBoard.shown(of: two))
        XCTAssertFalse(now === first)
        let c = try XCTUnwrap(NSBitmapImageRep(cgImage: now).colorAt(x: 80, y: 960)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(c.blueComponent, c.redComponent)
        BookBoard.forget()
    }

    /// The closed book lies exactly where the player comes up: the board's
    /// colours there, the desk's beside it, and a shadow between.
    func testShutItIsTheCardInTheMiddle() throws {
        let stage = CGSize(width: 1000, height: 800)
        let artwork = NSImage(size: CGSize(width: 24, height: 24), flipped: false) { NSColor(hue: 0.58, saturation: 0.8, brightness: 0.8, alpha: 1).setFill(); $0.fill(); return true }
        let board = try XCTUnwrap(BookBoard.picture(of: artwork))
        let book = BookOnTable(board: board, atmosphere: .ember, stage: stage)
        let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(BookTableRenderer.shared.picture(book, part: CGRect(origin: .zero, size: stage), scale: 1)))
        func colour(_ x: CGFloat, _ y: CGFloat) throws -> NSColor { try XCTUnwrap(picture.colorAt(x: Int(x), y: Int(y))?.usingColorSpace(.sRGB)) }
        let left = (stage.width - DesktopPlayerView.width) / 2, top = (stage.height - DesktopPlayerView.height) / 2
        for (x, y) in [(left + 40, top + 470), (left + 370, top + 470), (left + 40, top + 540)] {
            let c = try colour(x, y); XCTAssertGreaterThan(c.blueComponent, c.redComponent, "blue cloth at \(x) \(y)")
        }
        let wood = try colour(80, 700); XCTAssertGreaterThan(wood.redComponent, wood.blueComponent, "a brown desk")
        XCTAssertLessThan(try colour(left + 412 + 10, 500).brightnessComponent, try colour(80, 500).brightnessComponent, "the book's shadow on it")
        // The player's card is the same picture.
        let card = NSBitmapImageRep(cgImage: try XCTUnwrap(BookBoard.shut(of: artwork)))
        XCTAssertEqual(card.pixelsWide, 824); XCTAssertEqual(card.pixelsHigh, 1120)
        // The strip's top is the stage's.
        let strip = NSBitmapImageRep(cgImage: try XCTUnwrap(BookTableRenderer.shared.picture(book, part: CGRect(x: 0, y: 0, width: 1000, height: 40), scale: 1)))
        for x in [100, 500, 900] {
            let a = try XCTUnwrap(strip.colorAt(x: x, y: 20)), b = try XCTUnwrap(picture.colorAt(x: x, y: 20))
            XCTAssertEqual(a.redComponent, b.redComponent, accuracy: 0.02)
        }
        BookTableRenderer.shared.forget()
    }
}
