import SwiftUI
import XCTest
@testable import VersoCustom

/// Mosaic: every word a tile, and the tiles one clean rectangle.
@MainActor
final class MosaicLayoutTests: XCTestCase {
    private static let texts = ["oh", "stay with me", "we keep dreaming under neon rain tonight", "a b c d e f g h i j k l m n",
                                "and if you ever wonder where the evening goes when nobody is watching it go I will be waiting"]
    private func aspects(_ text: String) -> [CGFloat] { text.split(separator: " ").map { MosaicPlan.aspect(CGFloat($0.count) * 0.55) } }

    func testTheTilesAlwaysMakeOneRectangle() {
        for text in Self.texts { for tall in [false, true] {
            let aspects = aspects(text), plan = MosaicPlan.make(aspects, closes: tall, shape: 1.7)
            XCTAssertEqual(plan.rows.flatMap { Array($0) }, Array(aspects.indices), "every word once, in order")
            for count in 1...aspects.count {
                let frames = plan.frames(count, aspects: aspects, width: 1000, height: 580, gap: 9), box = frames.reduce(CGRect.null) { $0.union($1) }
                XCTAssertEqual(frames.count, count)
                XCTAssertLessThanOrEqual(box.width, 1000.5); XCTAssertLessThanOrEqual(box.height, 580.5)
                XCTAssertEqual(box.midX, 0, accuracy: 0.5); XCTAssertEqual(box.midY, 0, accuracy: 0.5)
                for (i, a) in frames.enumerated() { for b in frames[(i + 1)...] { XCTAssertTrue(a.insetBy(dx: 1, dy: 1).intersection(b.insetBy(dx: 1, dy: 1)).isEmpty, "\(text) \(count)") } }
                // Full to every edge: the tiles and the gaps between them.
                for y in [box.minY + 2, box.maxY - 2] {
                    let row = frames.filter { $0.minY < y && $0.maxY > y }
                    XCTAssertEqual(row.map(\.minX).min()!, box.minX, accuracy: 0.5); XCTAssertEqual(row.map(\.maxX).max()!, box.maxX, accuracy: 0.5)
                }
            }
        } }
    }

    func testTilesSlideWithoutAJump() {
        let aspects = aspects(Self.texts[2]), plan = MosaicPlan.make(aspects, closes: true, shape: 1.7)
        let steps = (0...aspects.count).map { plan.frames($0, aspects: aspects, width: 1000, height: 580, gap: 9) }, comes = aspects.indices.map { 1 + Double($0) * 0.3 }
        var last = StageLyricView.mosaicPlace(0, steps: steps, comes: comes, at: 0.9)
        for frame in 0..<500 {
            let now = StageLyricView.mosaicPlace(0, steps: steps, comes: comes, at: 0.9 + Double(frame) / 120)
            XCTAssertLessThan(abs(now.midX - last.midX) + abs(now.midY - last.midY), 40); last = now
        }
        XCTAssertEqual(last.width, steps.last![0].width, accuracy: 1)
    }
}
