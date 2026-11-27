import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// A held word (Scattered, Constellation, Echo) keeps its layout's swell,
/// dim and glow while an action draws its letters (`LivelyHeldSwell`).
/// Review 2, #2: Dissolve and Sink set their letters' opacity outright,
/// so a letter the sweep had not reached (dimmed to 0.28 when the ink has
/// no separate sung colour) came up to about full in one frame mid-action,
/// and Dissolve gave each of a letter's ~70 dust cells its own glow.
@MainActor
final class LivelyHeldSwellTests: XCTestCase {
    static let size: CGFloat = 120

    static func swell(progress: Double, glow: Double) -> LivelyHeldSwell {
        LivelyHeldSwell(progress: progress, sustain: 0, glow: glow, rightToLeft: false, glowColour: .white,
                        dim: 0.28, scale: 0.05)
    }

    static func glyphs(_ action: WordAction, t: Double) -> LivelyGlyphs {
        LivelyGlyphs(action: action, t: t, duration: LivelyAction.duration(action, hold: 1.2), intensity: 1, hold: 1.2,
                     size: size, glow: .white, seed: 11, lift: action == .sink ? 0.5 : 0)
    }

    /// The total ink (green channel) of the word drawn white on black.
    static func ink(_ action: WordAction, t: Double, held: LivelyHeldSwell) -> Double? {
        let view = Text("HELD").font(.system(size: size, weight: .bold)).foregroundStyle(.white)
            .livelyLetters(held: held)
            .environment(\.lyricLivelyGlyphs, glyphs(action, t: t))
            .frame(width: 900, height: 400)
            .background(Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage, let data = image.dataProvider?.data as Data? else { return nil }
        var total = 0.0
        for y in 0..<image.height {
            for x in 0..<image.width { total += Double(data[y * image.bytesPerRow + x * 4 + 1]) }
        }
        return total
    }

    /// Dissolve starts on the first letter between these two frames (its
    /// centre is about 1/8 across, so its `d` crosses 0.005 at about
    /// 0.22 s; the second letter's at 0.33 s); nothing has drifted yet.
    static let beforeDissolve = 0.20, afterDissolve = 0.245

    func testAnUnsweptLetterStaysDimAsDissolveStarts() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("Letters move on macOS 15 and later") }
        let held = Self.swell(progress: 0, glow: 0)
        let before = try XCTUnwrap(Self.ink(.dissolve, t: Self.beforeDissolve, held: held))
        let after = try XCTUnwrap(Self.ink(.dissolve, t: Self.afterDissolve, held: held))
        XCTAssertGreaterThan(before, 0)
        XCTAssertEqual(after / before, 1, accuracy: 0.06, "The dim letter does not jump up as its dust starts")
    }

    /// A guard as much as a probe: each cell's glow is clipped to its cell,
    /// so the ~70 extra shadows barely showed (this passed before the fix);
    /// the letter now takes its glow once, as a layer.
    func testDissolveGlowsEachLetterOnce() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("Letters move on macOS 15 and later") }
        let held = Self.swell(progress: 1, glow: 1)
        let before = try XCTUnwrap(Self.ink(.dissolve, t: Self.beforeDissolve, held: held))
        let after = try XCTUnwrap(Self.ink(.dissolve, t: Self.afterDissolve, held: held))
        XCTAssertEqual(after / before, 1, accuracy: 0.06, "The dust cells do not each add a glow")
    }

    /// The layer keeps the swell's growth about each letter's foot (27 Nov
    /// S8): a lit, fully grown held word is drawn 5 % taller under an action.
    func testTheLayerKeepsTheHeldGrowth() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("Letters move on macOS 15 and later") }
        func box(sustain: Double) -> CGRect? {
            let held = LivelyHeldSwell(progress: 1, sustain: sustain, glow: 0, rightToLeft: false, glowColour: .white,
                                       dim: 0.28, scale: 0.05)
            let view = Text("HELD").font(.system(size: Self.size, weight: .bold)).foregroundStyle(.white)
                .livelyLetters(held: held)
                .environment(\.lyricLivelyGlyphs, Self.glyphs(.dip, t: 0.001))
                .frame(width: 900, height: 400)
                .background(Color.black)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            guard let image = renderer.cgImage, let data = image.dataProvider?.data as Data? else { return nil }
            var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
            for y in 0..<image.height {
                for x in 0..<image.width where data[y * image.bytesPerRow + x * 4 + 1] > 128 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
            return maxX >= minX ? CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY) : nil
        }
        let still = try XCTUnwrap(box(sustain: 0))
        let grown = try XCTUnwrap(box(sustain: 1))
        XCTAssertEqual(grown.height / still.height, 1.05, accuracy: 0.015)
        XCTAssertEqual(grown.maxY, still.maxY, accuracy: 1.5, "about the foot")
    }

    /// Sink: a letter's part under the water line (half the word, as when
    /// the word has gone half under) was drawn at 0.7 to 1, not dimmed.
    func testAnUnsweptLetterStaysDimAsItSinks() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("Letters move on macOS 15 and later") }
        let held = Self.swell(progress: 0, glow: 0)
        let still = try XCTUnwrap(Self.ink(.dissolve, t: Self.beforeDissolve, held: held))
        let sinking = try XCTUnwrap(Self.ink(.sink, t: 0.9, held: held))
        XCTAssertLessThan(sinking, still * 1.1, "Under the water line the letter is no brighter than it was")
    }
}
