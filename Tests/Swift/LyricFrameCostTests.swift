import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// What a lyric frame no longer works out again (25 Dec 2026: "its still
/// laggin"): the resting title card and the song's credits.
@MainActor
final class LyricFrameCostTests: XCTestCase {
    // MARK: The title card

    private func card(_ phase: OpeningTitle.Phase, cover: NSImage? = nil, title: String = "Neon Dreams") -> OpeningTitleCard {
        OpeningTitleCard(phase: phase.drawn, title: title, artist: "Lunar Tides", album: "Tidelines", reading: nil, cover: cover,
                         baseSize: 64, mood: .neutral)
    }

    func testARestingTitleCardIsTheSameOnEveryFrame() throws {
        let schedule = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 12), previewLead: 0.3, keep: true))
        XCTAssertTrue(schedule.kept)
        let cover = NSImage(size: CGSize(width: 10, height: 10))
        let rested = (schedule.restsFrom + OpeningTitle.restEase).rounded(.up) + 10
        let first = try XCTUnwrap(OpeningTitle.phase(schedule, at: rested)), later = try XCTUnwrap(OpeningTitle.phase(schedule, at: rested + 73.2))
        XCTAssertFalse(first.moving)
        XCTAssertNotEqual(first, later)
        XCTAssertEqual(card(first, cover: cover), card(later, cover: cover))
        // Another song, another cover: drawn again.
        XCTAssertNotEqual(card(first, cover: cover), card(later, cover: cover, title: "Paper Lanterns"))
        XCTAssertNotEqual(card(first, cover: cover), card(later, cover: NSImage(size: CGSize(width: 10, height: 10))))
    }

    func testAMovingTitleCardIsDrawnOnEveryFrame() throws {
        let schedule = try XCTUnwrap(OpeningTitle.schedule(words: .timed(firstLine: 12), previewLead: 0.3))
        for time in [schedule.start + 0.2, schedule.start + 0.9, schedule.leave + 0.1] {
            let now = try XCTUnwrap(OpeningTitle.phase(schedule, at: time)), next = try XCTUnwrap(OpeningTitle.phase(schedule, at: time + 1.0 / 60))
            XCTAssertTrue(now.moving)
            XCTAssertNotEqual(card(now), card(next))
            XCTAssertEqual(now.drawn.age, now.age)
        }
    }

    func testARestingCardIsDrawnAsItCameToRest() throws {
        for compact in [false, true] {
            for still in [false, true] {
                let size: OpeningTitle.Size = compact ? .compact : .full
                let entrance = compact ? OpeningTitle.compactEntrance : OpeningTitle.fullEntrance
                for age in [entrance, entrance + 0.4, 5, 7.99, 8, 40, 200] {
                    let phase = OpeningTitle.Phase(age: age, exit: 0, size: size, moving: false, kept: true)
                    let own = OpeningTitle.Reveal.at(max(age, 1.6), size: size, reduceMotion: still)
                    XCTAssertEqual(OpeningTitle.Reveal.at(phase.drawn.age, size: size, reduceMotion: still), own)
                    XCTAssertEqual(OpeningTitle.reservesCover(age: phase.drawn.age), OpeningTitle.reservesCover(age: age))
                    XCTAssertEqual(phase.drawn.opacity, phase.opacity)
                }
            }
        }
    }

    /// A layer's shadow is worked out again whenever what is behind it
    /// changes, which over a visualiser is every frame (`OnePicture`).
    func testTheTitleCardCastsNoShadowForMacOSToWorkOut() throws {
        let cover = NSImage(size: CGSize(width: 40, height: 40), flipped: false) { NSColor.orange.setFill(); $0.fill(); return true }
        let phase = OpeningTitle.Phase(age: 10, exit: 0, size: .full, moving: false, kept: true)
        let size = CGSize(width: 1728, height: 1117)
        let host = NSHostingView(rootView: card(phase, cover: cover).frame(width: size.width, height: size.height))
        host.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        for _ in 0..<3 { host.layoutSubtreeIfNeeded(); CATransaction.flush(); RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        var layers = 0, shadows = 0
        func walk(_ layer: CALayer) {
            layers += 1
            if layer.shadowOpacity > 0, !layer.isHidden { shadows += 1 }
            layer.sublayers?.forEach(walk)
        }
        walk(try XCTUnwrap(host.layer))
        XCTAssertGreaterThan(layers, 4)
        XCTAssertEqual(shadows, 0)
    }

    // MARK: The credits

    private func line(_ text: String, _ start: Double, credit: Bool = false) -> LyricsFetcher.Line {
        LyricsFetcher.Line(start: start, end: start + 3, text: text, words: [], isInstrumental: credit, credit: credit ? true : nil)
    }

    func testASongsCreditsAreWorkedOutOnce() {
        let lines = [line("作詞：青井 ミナ", 0, credit: true), line("作曲：Fen & Fable", 1, credit: true),
                     line("夜の灯りが揺れてる", 12), line("紙の灯籠を抱いて", 16)]
        let memo = LyricCreditMemo()
        let direct = LyricCreditCues.cues(in: lines, title: "Paper Lanterns", artist: "Fen & Fable", notBefore: 9)
        XCTAssertFalse(direct.isEmpty)
        for _ in 0..<60 {
            let found = memo.credits(in: lines, fingerprint: 7, title: "Paper Lanterns", artist: "Fen & Fable", notBefore: 9)
            XCTAssertEqual(found.cues, direct)
            XCTAssertEqual(found.pages, CreditTitles.pages(direct))
        }
        XCTAssertEqual(memo.builds, 1)
        // The title card's end moved, another credit, another song.
        _ = memo.credits(in: lines, fingerprint: 7, title: "Paper Lanterns", artist: "Fen & Fable", notBefore: 4)
        _ = memo.credits(in: Array(lines.dropFirst()), fingerprint: 7, title: "Paper Lanterns", artist: "Fen & Fable", notBefore: 9)
        _ = memo.credits(in: lines, fingerprint: 8, title: "Neon Dreams", artist: "Lunar Tides", notBefore: 9)
        XCTAssertEqual(memo.builds, 4)
        // The song leaving is still known while the next one plays.
        _ = memo.credits(in: lines, fingerprint: 7, title: "Paper Lanterns", artist: "Fen & Fable", notBefore: 9)
        XCTAssertEqual(memo.builds, 4)
        XCTAssertTrue(memo.credits(in: Array(lines.suffix(2)), fingerprint: 7, title: "", artist: "", notBefore: 0).cues.isEmpty)
        XCTAssertEqual(memo.builds, 4)
    }
}
