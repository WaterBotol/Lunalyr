import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// The colours of a song's words go together, whatever its cover (the owner, 28 Dec 2026: "any way to make it so a colour combo
/// always looks good??").
@MainActor
final class CalmColoursTests: XCTestCase {
    /// Covers of every kind: one to nine colours each, strong, pale, dark and grey, the same every time.
    private static let covers: [[OKLab]] = {
        var seed: UInt64 = 28
        func roll() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 33) / Double(1 << 31) }
        return (0..<600).map { n in
            let strong = [0.02, 0.06, 0.14, 0.26][n % 4]
            return (0..<(1 + n % 9)).map { _ in Perceptual.clipped(OKLab(l: 0.1 + 0.85 * roll(), chroma: strong * (0.4 + 0.6 * roll()), hue: 2 * .pi * roll())) }
        }
    }()
    private func sets() -> [CalmColours] { Self.covers.map { CalmColours($0, lead: LyricInkDirector.sweepPair($0)?.0) } }

    func testTheTwoHuesAreNeighboursAndNeitherIsOlive() {
        for set in sets() {
            XCTAssertLessThanOrEqual(CalmColours.apart(set.main, set.near), CalmColours.reach + 0.01, "\(set)")
            XCTAssertGreaterThan(CalmColours.apart(set.main, set.near), 15, "two colours, not one: \(set)")
            for hue in [set.main, set.near] { XCTAssertFalse(hue > 98.01 && hue < 141.99, "\(set)") }
        }
    }

    func testEveryColourIsSoftLightAndReadable() {
        for set in sets() {
            for strength in [0.5, 1, 2] {
                for pastel in [false, true] {
                    let (a, b, c, d) = set.stops(strength: strength, pastel: pastel), key = set.key(strength: strength, pastel: pastel)
                    for colour in [a, b, c, d, key] {
                        XCTAssertLessThanOrEqual(CalmColours.saturation(colour), CalmColours.calm + 0.005, "\(set)")
                        XCTAssertGreaterThan(Perceptual.contrast(Perceptual.luminance(colour), 0.03), 4.5, "\(set)")
                    }
                }
            }
        }
    }

    /// The word a line is about stands out from the pale ones about it, and those are not white.
    func testTheKeyWordStandsOut() {
        for set in sets() where !set.faint {
            for strength in [1.0, 2] {
                let (a, b, c, d) = set.stops(strength: strength, pastel: false), key = set.key(strength: strength, pastel: false)
                for colour in [a, b, c, d] {
                    let pale = CalmColours.beside(colour)
                    XCTAssertGreaterThan(pale.l - key.l, 0.08, "\(set)")
                    XCTAssertGreaterThan(key.chroma, pale.chroma * 1.3, "\(set)")
                    XCTAssertGreaterThan(Perceptual.clipped(pale).chroma, 0.036, "\(set): it has the cover's colour still")
                }
            }
        }
    }

    func testTheCoversOwnNeighbourIsTakenWhereItHasOne() {
        func colours(_ rgb: [SIMD3<Double>]) -> [OKLab] { rgb.map { Perceptual.oklab(sRGB: $0) } }
        let red = SIMD3(0.80, 0.10, 0.12), orange = SIMD3(0.95, 0.55, 0.15), green = SIMD3(0.1, 0.6, 0.25), grey = SIMD3(repeating: 0.5)
        let cover = colours([red, red, red, orange, green]), set = CalmColours(cover, lead: cover[0])
        XCTAssertLessThan(CalmColours.apart(set.near, CalmColours.degrees(cover[3].hue)), 1, "its orange, and never its green")
        let plain = colours([grey, SIMD3(repeating: 0.9), SIMD3(repeating: 0.05)])
        XCTAssertEqual(CalmColours(plain, lead: LyricInkDirector.sweepPair(plain)?.0), .blue)
    }

    /// The tile behind words is of the same set. (It was turned away from the wallpaper's hue: purple on a red cover.)
    func testTheTileIsOfTheSameSet() throws {
        for (name, rgb) in [("red", SIMD3<Float>(0.8, 0.15, 0.18)), ("blue", SIMD3(0.15, 0.3, 0.8)), ("teal", SIMD3(0.1, 0.6, 0.6)), ("violet", SIMD3(0.45, 0.2, 0.75))] {
            for backdrop in [0.02, 0.1] {
                let director = LyricInkDirector(), album = Array(repeating: rgb, count: 9)
                var ink = LyricInk.white
                for frame in 0...240 { ink = director.ink(.init(mode: .sungSweep, album: album, backdrop: backdrop, highlight: .album), wall: Double(frame) / 60) }
                let hue = CalmColours.clean(CalmColours.degrees(Perceptual.oklab(sRGB: SIMD3<Double>(rgb)).hue))
                XCTAssertLessThan(CalmColours.apart(CalmColours.degrees(try XCTUnwrap(ink.highlight).tile.hue), hue), 12, "\(name) on \(backdrop)")
            }
        }
    }
}
