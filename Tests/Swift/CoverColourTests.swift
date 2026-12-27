import simd
import XCTest
@testable import VersoCustom

/// Whatever the cover, a wallpaper has more than one colour in it (the owner,
/// 26 Dec 2026: "never let any wallpaper only be one colour such as gray or
/// white").
final class CoverColourTests: XCTestCase {
    private func grid(_ hex: [Int]) -> [SIMD3<Double>] {
        (0..<9).map { i in
            let h = hex[(i * 2 + i / 3) % hex.count], c = NSColor(srgbRed: Double((h >> 16) & 255) / 255, green: Double((h >> 8) & 255) / 255, blue: Double(h & 255) / 255, alpha: 1)
            return SIMD3(c.hueComponent, c.saturationComponent, c.brightnessComponent)
        }
    }
    private func labs(_ grid: [SIMD3<Double>]) -> [OKLab] { AlbumWallpaperPalette(grid: grid).artworkStops.map { Perceptual.oklab(sRGB: SIMD3<Double>($0)) } }

    /// White, black, greys, and covers of a single hue: colours that can be told apart, none of them mud.
    func testNoCoverMakesAWallpaperOfOneColour() {
        for hex in [[0xFFFFFF], [0xF4F4F4, 0xEDEDED], [0x000000], [0x101010, 0x1A1A1A], [0x202020, 0x888888, 0xEEEEEE], [0x808080], [0xC01028, 0x801018], [0x2747B0], [0xE8B23A, 0xD09A20], [0x2E8B57], [0x7A4A2A, 0x3A2A20]] {
            let found = labs(ColorExtractor.varied(grid(hex)).grid), coloured = found.filter { $0.chroma > 0.03 }
            XCTAssertGreaterThanOrEqual(coloured.count, 6, "\(hex)")
            var apart = 0.0
            for a in coloured { for b in coloured { apart = max(apart, LyricHighlight.hueDistance(a.hue, b.hue)) } }
            XCTAssertGreaterThan(apart, 0.55, "\(hex): more than one hue")
        }
    }

    /// A white cover stays light and a black one dark.
    func testAColourlessCoverKeepsItsLight() {
        func mean(_ hex: Int) -> Double { let all = labs(ColorExtractor.varied(grid([hex])).grid); return all.reduce(0) { $0 + $1.l } / 9 }
        XCTAssertGreaterThan(mean(0xFFFFFF), 0.78); XCTAssertLessThan(mean(0x050505), 0.40); XCTAssertEqual(ColorExtractor.varied(grid([0xFFFFFF])).plain, 1, accuracy: 0.001)
    }

    /// A cover with colours of its own is left as it is.
    func testACoverOfManyColoursIsLeftAlone() {
        for hex in [[0xF4452F, 0x5A1E78, 0x14327A, 0xE8B23A], [0x1F7A5C, 0xE23A72, 0x2747B0]] {
            let own = grid(hex), made = ColorExtractor.varied(own)
            XCTAssertEqual(made.plain, 0, accuracy: 0.001)
            for (a, b) in zip(labs(own), labs(made.grid)) { XCTAssertLessThan(abs(a.l - b.l) + abs(a.a - b.a) + abs(a.b - b.b), 0.02, "\(hex)") }
        }
    }
}
