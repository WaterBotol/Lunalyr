import AppKit
import XCTest
@testable import VersoCustom

/// The menu-bar line's words: parted, timed, and handed to Core Animation.
@MainActor
final class MenuBarLineViewTests: XCTestCase {
    typealias Piece = MenuBarLineView.Piece
    private func words(_ texts: [String], from start: Double = 10) -> [LyricsFetcher.Word] {
        texts.enumerated().map { .init(text: $1, start: start + Double($0) * 0.5, end: start + Double($0) * 0.5 + 0.4) }
    }

    func testALineIsPartedAtItsWordsAndReadsTheSame() {
        let text = "paper boats along the kerb", sung = words(text.split(separator: " ").map(String.init))
        let one = MenuBarLineView.pieces(text, words: sung, pages: [text])[0]
        XCTAssertEqual(one.map(\.text).joined(), text); XCTAssertEqual(one.map(\.start), sung.map { Optional($0.start) })
        let two = MenuBarLineView.pieces(text, words: sung, pages: ["paper boats along", "the kerb"])
        XCTAssertEqual(two.map { $0.map(\.text).joined() }, ["paper boats along", "the kerb"]); XCTAssertEqual(two[1].first?.start, 11.5)
        // Written without spaces, syllable by syllable.
        XCTAssertEqual(MenuBarLineView.pieces("雨の匂い", words: words(["雨", "の", "匂い"]), pages: ["雨の匂い"])[0].map(\.text), ["雨", "の", "匂い"])
        // What cannot be parted stays whole.
        XCTAssertEqual(MenuBarLineView.pieces(text, words: [], pages: [text]), [[Piece(text: text, start: nil)]])
        XCTAssertEqual(MenuBarLineView.pieces(text, words: words(["other", "words"]), pages: [text]), [[Piece(text: text, start: nil)]])
        XCTAssertEqual(MenuBarLineView.pieces(text, words: sung, pages: ["paper boats…", "the kerb"])[0], [Piece(text: "paper boats…", start: nil)])
    }

    /// With a second display macOS copies the item for its menu bar each time a
    /// view in it asks to be drawn. A text field asks while it is being copied
    /// (it is drawn twice in each copy, which is how that shows here), so the
    /// copying never ended and took most of a processor core.
    func testTheCopyForAnotherDisplayDrawsEachWordOnceAndOnlyTheNewLine() throws {
        let view = MenuBarLineView(frame: NSRect(x: 0, y: 0, width: 300, height: 24)), window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua); window.contentView = view
        func copy() throws -> [CGFloat] {
            let picture = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds)); view.cacheDisplay(in: view.bounds, to: picture)
            return (0..<picture.pixelsHigh).flatMap { y in (0..<picture.pixelsWide).map { picture.colorAt(x: $0, y: y)?.alphaComponent ?? 0 } }
        }
        func show(_ words: [String], rolls: Bool) { view.show(words.map { .init(text: $0, start: nil) }, font: .menuBarFont(ofSize: 0), dimmed: false, playing: true, at: 0, rolls: rolls, reduceMotion: false); window.displayIfNeeded() }
        show(["the ", "quiet ", "harbour"], rolls: false)
        let alone = try copy(); XCTAssertGreaterThan(alone.max() ?? 0, 0.6); XCTAssertLessThan(alone.max() ?? 1, 0.9)
        show(["paper ", "boats"], rolls: false); show(["the ", "quiet ", "harbour"], rolls: true)
        XCTAssertLessThan(zip(alone, try copy()).map { abs($0 - $1) }.max() ?? 1, 0.02, "the line that is leaving is not in the copy")
    }

    func testEachWordIsCuedOnceAndNothingWhenStopped() throws {
        let view = MenuBarLineView(frame: NSRect(x: 0, y: 0, width: 240, height: 24)), font = MenuBarLyricTicker.font
        let pieces = [Piece(text: "one ", start: 10), Piece(text: "two ", start: 10.5), Piece(text: "three", start: 11)]
        view.show(pieces, font: font, dimmed: false, playing: true, at: 10.2, rolls: true, reduceMotion: false)
        let labels = view.words.compactMap { $0.subviews.first?.layer }
        XCTAssertEqual(labels.map { $0.animation(forKey: "light") != nil }, [false, true, true], "the first is sung already")
        let gap = try XCTUnwrap(labels[2].animation(forKey: "light")).beginTime - XCTUnwrap(labels[1].animation(forKey: "light")).beginTime
        XCTAssertEqual(gap, 0.5, accuracy: 0.001)
        XCTAssertNotNil(view.words[0].layer?.animation(forKey: "roll.transform.rotation.x"))
        // In their places, in order, inside the item.
        for (a, b) in zip(view.words, view.words.dropFirst()) { XCTAssertLessThan(a.frame.minX, b.frame.minX) }
        // Paused: as they stand, without a cue.
        view.show(pieces, font: font, dimmed: true, playing: false, at: 10.6, rolls: false, reduceMotion: false)
        let still = view.words.compactMap { $0.subviews.first?.layer }
        XCTAssertTrue(still.allSatisfy { $0.animation(forKey: "light") == nil }); XCTAssertEqual(still.map(\.opacity), [1, 1, MenuBarLineView.waiting])
        XCTAssertEqual(view.subviews.count, 3, "the line before has gone")
        // Reduce Motion: they light up, and nothing moves.
        view.show(pieces, font: font, dimmed: false, playing: true, at: 9, rolls: true, reduceMotion: true)
        XCTAssertNil(view.words[1].subviews.first?.layer?.animation(forKey: "hop")); XCTAssertNil(view.words[1].layer?.animation(forKey: "roll.transform.rotation.x"))
        XCTAssertNotNil(view.words[1].subviews.first?.layer?.animation(forKey: "light"))
        XCTAssertNil(view.hitTest(NSPoint(x: 20, y: 10)), "clicks are the status item's")
    }
}
