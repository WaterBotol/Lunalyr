import SwiftUI
import XCTest
@testable import VersoCustom

/// The versions of the song title's card (`TitleCardStyle`), and that each monitor has its own.
@MainActor
final class TitleCardStyleTests: XCTestCase {
    private let desktops = [CGSize(width: 1512, height: 982), CGSize(width: 2560, height: 1440), CGSize(width: 3440, height: 1440), CGSize(width: 5120, height: 1440), CGSize(width: 1080, height: 1920), CGSize(width: 1280, height: 800)]

    func testEveryCardStaysOnTheScreen() {
        for size in desktops { let base = LyricViewportMetrics(size: size).baseSize
            for look in TitleCardStyle.allCases { for scale in [0.6, 1, 1.6] { for corner in [nil, OpeningTitle.Placement.standard.corner, CGPoint(x: 0, y: 0), CGPoint(x: 0.95, y: 0.95)] {
                let box = OpeningTitle.box(in: size, baseSize: base, placement: .init(corner: corner, scale: scale), look: look)
                XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1).contains(box), "\(look) at \(String(describing: corner)) x\(scale) on \(size): \(box)")
                if let cover = look.coverPlace(in: box, unit: base * scale, compact: false) { XCTAssertTrue(box.insetBy(dx: -1, dy: -1).contains(cover) || look == .classic, "\(look): \(cover) in \(box)"); XCTAssertEqual(cover.width, cover.height, accuracy: 0.01) }
                XCTAssertEqual(look.coverPlace(in: box, unit: base, compact: false) != nil, look.hasCover)
            } } }
        }
    }

    /// Those that stand in the middle do so at the usual place, and any goes where it is dragged.
    func testPlaces() {
        for size in desktops { let base = LyricViewportMetrics(size: size).baseSize
            for look in TitleCardStyle.allCases {
                let home = OpeningTitle.box(in: size, baseSize: base, placement: .standard, look: look)
                if look.centred { XCTAssertEqual(home.midX, size.width / 2, accuracy: 1, "\(look)") }
                let moved = home.offsetBy(dx: look.centred ? 40 : 60, dy: -50), placed = OpeningTitle.placement(for: moved, in: size, scale: OpeningTitle.Placement.standard.scale, look: look), again = OpeningTitle.box(in: size, baseSize: base, placement: placed, look: look)
                XCTAssertEqual(again.minX, moved.minX, accuracy: 1, "\(look) on \(size)"); XCTAssertEqual(again.maxY, moved.maxY, accuracy: 1, "\(look) on \(size)")
            }
        }
    }

    /// Which card, and whether it stays, belong to a monitor's look; what was one setting for all is taken on by each.
    func testEachMonitorHasItsOwn() {
        for key in [TitleCardStyle.key, OpeningTitle.alwaysKey, OpeningTitle.settingKey] { XCTAssertTrue(MonitorLookKeys.style.contains(key), key); XCTAssertNil(MonitorLookKeys.shared[key], key) }
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.TitlePerMonitor"), slot = "custom.look.A.desktop", other = "custom.look.B.desktop"
        defaults.set(false, forKey: OpeningTitle.alwaysKey); defaults.set(["fontChoice": "x"], forKey: slot); defaults.set([OpeningTitle.alwaysKey: true], forKey: other)
        TitlePerMonitor.run(defaults)
        XCTAssertEqual(defaults.dictionary(forKey: slot)?[OpeningTitle.alwaysKey] as? Bool, false); XCTAssertEqual(defaults.dictionary(forKey: other)?[OpeningTitle.alwaysKey] as? Bool, true)
        defaults.set(true, forKey: OpeningTitle.alwaysKey); TitlePerMonitor.run(defaults)
        XCTAssertEqual(defaults.dictionary(forKey: slot)?[OpeningTitle.alwaysKey] as? Bool, false, "once only")
        XCTAssertEqual(TitleCardStyle.stored(in: defaults), .classic); defaults.set("film", forKey: TitleCardStyle.key); XCTAssertEqual(TitleCardStyle.stored(in: defaults), .film); defaults.set("gone", forKey: TitleCardStyle.key); XCTAssertEqual(TitleCardStyle.stored(in: defaults), .classic)
    }

    /// Every card draws its words, in light on a dark picture, long ones too, and nothing outside its box but its shade.
    func testEveryCardIsDrawn() throws {
        let size = CGSize(width: 1512, height: 982), base = LyricViewportMetrics(size: size).baseSize
        for look in TitleCardStyle.allCases { for title in ["Paper Harbour", "Everything We Never Said on the Last Train Home"] { for age in [10.0, 0.6] {
            let card = OpeningTitleCard(phase: .init(age: age, exit: 0, size: .full, moving: age < 5), title: title, artist: "The Made Ups", album: "Two Voices", reading: nil, cover: TitleCardTile.cover, baseSize: base, mood: .neutral, cornerShade: false,
                                        look: look, played: look.tellsTime ? 74 : nil, length: look.tellsTime ? 201 : 0, tint: SIMD3(0.8, 0.4, 0.3))
            let renderer = ImageRenderer(content: card.frame(width: size.width, height: size.height).background(.black)); _ = renderer.cgImage
            let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 378 * 245)
            CGContext(data: &bytes, width: 378, height: 245, bitsPerComponent: 8, bytesPerRow: 378, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 378, height: 245))
            let box = OpeningTitle.box(in: size, baseSize: base, placement: .stored(), look: look).insetBy(dx: -30, dy: -30), lit = bytes.indices.filter { bytes[$0] > 90 }
            XCTAssertGreaterThan(lit.count, age > 5 ? 60 : 1, "\(look), \(title), \(age)")
            XCTAssertTrue(lit.allSatisfy { box.contains(CGPoint(x: Double($0 % 378) * 4, y: Double($0 / 378) * 4)) }, "\(look), \(title), \(age)")
        } } }
    }

    /// A stream or a broken player may say anything of how long a song is; the cards with a clock are drawn all the same.
    func testAnOddLengthDoesNotStopACard() throws {
        let size = CGSize(width: 1512, height: 982), base = LyricViewportMetrics(size: size).baseSize
        for look in TitleCardStyle.allCases where look.tellsTime { for (played, length) in [(0, 0), (90, 60), (5, .infinity), (.infinity, .infinity), (.nan, 200), (5, .nan), (1e300, 1e300), (-4, 200)] as [(Double, Double)] {
            let card = OpeningTitleCard(phase: .init(age: 10, exit: 0, size: .full, moving: false), title: "Paper Harbour", artist: "The Made Ups", album: nil, reading: nil, cover: TitleCardTile.cover, baseSize: base, mood: .neutral, cornerShade: false,
                                        look: look, played: played, length: length, tint: nil)
            let renderer = ImageRenderer(content: card.frame(width: size.width, height: size.height).background(.black)); _ = renderer.cgImage
            XCTAssertNotNil(renderer.cgImage, "\(look), \(played) of \(length)")
        } }
    }
}
