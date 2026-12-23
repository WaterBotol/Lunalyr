import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// A held word (Scattered, Constellation, Echo) keeps its layout's swell and
/// dim while an action draws its letters (`LivelyHeldSwell`), and loses its
/// glow for as long, so the letters are seen as they are.
@MainActor
final class LivelyHeldSwellTests: XCTestCase {
    static let size: CGFloat = 120

    static func swell(progress: Double, glow: Double) -> LivelyHeldSwell {
        LivelyHeldSwell(progress: progress, sustain: 0, glow: glow, rightToLeft: false, glowColour: .white,
                        dim: 0.28, scale: 0.05)
    }

    static func glyphs(_ action: WordAction, t: Double) -> LivelyGlyphs {
        LivelyGlyphs(action: action, t: t, duration: LivelyAction.duration(action, hold: 1.2), intensity: 1, hold: 1.2,
                     size: size, seed: 11, lettersMove: action.movesLetters)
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

    /// A letter the sweep has not reached stays as dim as the layout has it.
    func testAnUnsweptLetterStaysDimUnderAnAction() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("Letters move on macOS 15 and later") }
        let still = try XCTUnwrap(Self.ink(.wave, t: 0.001, held: Self.swell(progress: 0, glow: 0)))
        XCTAssertGreaterThan(still, 0)
        for action in [WordAction.wave, .float, .dip, .hop] {
            let moving = try XCTUnwrap(Self.ink(action, t: 0.6, held: Self.swell(progress: 0, glow: 0)))
            XCTAssertLessThan(moving, still * 1.15, "\(action)")
            XCTAssertGreaterThan(moving, still * 0.7, "\(action)")
        }
    }

    /// The layout's glow goes as an action begins and is back as it ends.
    func testTheGlowGivesWayToTheAction() {
        XCTAssertEqual(LivelyGlyphHook.glowShare(nil), 1)
        let D = LivelyAction.duration(.shatter, hold: 1.2)
        XCTAssertEqual(LivelyGlyphHook.glowShare(Self.glyphs(.shatter, t: 0.001)), 1, accuracy: 0.01)
        XCTAssertEqual(LivelyGlyphHook.glowShare(Self.glyphs(.shatter, t: D / 2)), 0, accuracy: 0.001)
        XCTAssertEqual(LivelyGlyphHook.glowShare(Self.glyphs(.shatter, t: D - 0.001)), 1, accuracy: 0.01)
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
}
