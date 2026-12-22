import XCTest
@testable import VersoCustom

/// The desktop player's ink levels against its card (docs/DESIGN.md,
/// "Desktop player"): checked over covers of every hue, on the brightest
/// wallpaper the frosted material could show through (white).
final class PlayerTokensTests: XCTestCase {
    private typealias P = LunalyrDesign.Player
    private typealias RGB = ArtworkPalette.RGB

    /// Every hue at a few strengths and brightnesses, plus pale and white-ish covers.
    private var palettes: [ArtworkPalette] {
        var result: [ArtworkPalette] = []
        for step in 0..<24 {
            let hue = Double(step) / 24
            for (saturation, brightness) in [(0.9, 0.95), (0.5, 0.9), (0.35, 1.0), (0.8, 0.5)] {
                let pixel = RGB.hsb(hue, saturation, brightness)
                result.append(ArtworkPalette.of(pixels: Array(repeating: pixel, count: 100)))
            }
        }
        result.append(.neutral)
        return result
    }

    /// The card where its small type is, over a cover that is white there
    /// (the worst case): the deep shade at the lighter of its two opacities.
    private func card(_ palette: ArtworkPalette) -> RGB {
        RGB(1, 1, 1).mixed(with: palette.deep, min(P.Fill.list, P.Fill.foot))
    }

    private func contrast(ink: P.Ink, on ground: RGB, increaseContrast: Bool = false) -> Double {
        let text = ground.mixed(with: RGB(1, 1, 1), ink.opacity(increaseContrast: increaseContrast))
        return (text.luminance + 0.05) / (ground.luminance + 0.05)
    }

    func testSmallTypeReadsWhereItSits() {
        for palette in palettes {
            let ground = card(palette)
            XCTAssertGreaterThanOrEqual(contrast(ink: .secondary, on: ground), 4.5, "\(palette)")
            XCTAssertGreaterThanOrEqual(contrast(ink: .tertiary, on: ground), 4.5, "\(palette)")
            XCTAssertGreaterThan(contrast(ink: .tertiary, on: ground, increaseContrast: true),
                                 contrast(ink: .tertiary, on: ground))
        }
    }

    /// 22 Nov #10: an earlier queue row recedes by its cover and by tertiary
    /// ink, not by dimming its words to 55 %, which left the artist at 3.4:1.
    func testEarlierQueueRowsStayReadable() {
        var oldWorst = Double.infinity
        for palette in palettes {
            let ground = card(palette)
            for increase in [false, true] {
                for ink in [PlayerQueueList.titleInk(earlier: true), PlayerQueueList.artistInk(earlier: true)] {
                    XCTAssertGreaterThanOrEqual(contrast(ink: ink, on: ground, increaseContrast: increase), 4.5, "\(palette)")
                }
            }
            // The old row: secondary ink at 55 %.
            let dimmed = ground.mixed(with: RGB(1, 1, 1), P.Ink.secondary.opacity(increaseContrast: false) * 0.55)
            oldWorst = min(oldWorst, (dimmed.luminance + 0.05) / (ground.luminance + 0.05))
        }
        XCTAssertLessThan(oldWorst, 4.5, "the probe sees the old failure")
        XCTAssertEqual(PlayerQueueList.titleInk(earlier: false), .primary)
        XCTAssertEqual(PlayerQueueList.artistInk(earlier: false), .secondary)
        XCTAssertLessThan(PlayerQueueList.earlierCoverOpacity(increaseContrast: false),
                          PlayerQueueList.earlierCoverOpacity(increaseContrast: true))
    }

    /// The ground takes its colours from all over the cover: white type reads
    /// on every one of them, whatever is there.
    func testTheGroundCarriesWhiteTypeOnAnyCover() throws {
        var random = SystemRandomNumberGenerator()
        for palette in palettes {
            let pixels = (0..<PlayerGroundColours.side * PlayerGroundColours.side).map { _ in
                RGB(.random(in: 0...1, using: &random), .random(in: 0...1, using: &random), .random(in: 0...1, using: &random)) }
            for colour in try XCTUnwrap(PlayerGroundColours.grid(pixels: pixels, deep: palette.deep)) {
                XCTAssertGreaterThanOrEqual(colour.contrastWithWhite, ArtworkPalette.deepContrast - 0.01)
                let ground = RGB(1, 1, 1).mixed(with: colour, min(P.Fill.list, P.Fill.foot))
                XCTAssertGreaterThanOrEqual(contrast(ink: .tertiary, on: ground), 4.5, "\(colour)")
            }
        }
        XCTAssertNil(PlayerGroundColours.grid(pixels: [], deep: ArtworkPalette.neutral.deep))
    }

    func testTheNextCoversAreTheNextSongs() {
        let queue = (0..<5).map { PlayerQueueItem(id: "q\($0)", title: "", artist: "", index: $0, isCurrent: $0 == 1) }
        XCTAssertEqual(PlayerSleeves.next(queue: queue, orderKnown: true, current: nil).map(\.id), ["q2", "q3"])
        XCTAssertEqual(PlayerSleeves.next(queue: queue, orderKnown: true, current: "q3").map(\.id), ["q4"], "a Next press moves them at once")
        XCTAssertEqual(PlayerSleeves.next(queue: queue, orderKnown: false, current: nil), [], "shuffled: never a guess")
        XCTAssertEqual(PlayerSleeves.next(queue: [], orderKnown: true, current: nil), [])
    }

    func testLevelsStayInOrder() {
        for increase in [false, true] {
            let levels = [P.Ink.primary, .secondary, .tertiary, .quaternary].map { $0.opacity(increaseContrast: increase) }
            XCTAssertEqual(levels, levels.sorted(by: >))
        }
    }

    func testCardIsConcentricWithTheCover() {
        XCTAssertEqual(P.Radius.card, P.Radius.cover + DesktopPlayerView.padding)
    }
}
