import SwiftUI
import XCTest
@testable import VersoCustom

/// Mosaic: a line set as one block, its rows all as wide.
@MainActor
final class MosaicLayoutTests: XCTestCase {
    /// Words measured by their letters alone.
    static func boxes(_ runs: [StageRun]) -> [StageTypeBox] {
        runs.map { let wide = CGFloat($0.text.count) * 55
            return StageTypeBox(advance: wide, left: 4, right: wide - 4, up: 72, down: 20, ascent: 95, descent: 24) }
    }
    static func block(_ runs: [StageRun], readings: Bool = false, width: CGFloat = 800, room: CGFloat = 600) -> MosaicBlock {
        MosaicBlock.make(boxes(runs), held: runs.map { $0.end - $0.start }, little: runs.map { StagePhrases.isFunctionWord($0.text) },
                         readings: readings, width: width, room: room, tallest: 280, gap: 19)
    }
    private func runs(_ text: String, step: Double = 0.4) -> [StageRun] {
        let words = StagePhrasesTests.even(text, step: step)
        return StageRun.make(words, glue: words.map { _ in false })
    }

    func testEveryRowIsAsWideAsTheBlockAndHoldsTheWordsInOrder() {
        for text in ["oh", "stay with me", "we keep dreaming under neon rain tonight", "a b c d e f g h i j k l m n",
                     "and if you ever wonder where the evening goes when nobody is watching it go I will be waiting by the old harbour wall"] {
            for readings in [false, true] {
                let runs = runs(text), boxes = Self.boxes(runs), block = Self.block(runs, readings: readings)
                XCTAssertEqual(block.rows.flatMap { Array($0.runs) }, Array(runs.indices), text)
                XCTAssertLessThanOrEqual(block.rows.count, MosaicBlock.most, text)
                for row in block.rows {
                    let first = row.runs.lowerBound, last = row.runs.upperBound - 1
                    let left = row.middles.first! + (boxes[first].left - boxes[first].advance / 2) / 100 * row.size
                    let right = row.middles.last! + (boxes[last].right - boxes[last].advance / 2) / 100 * row.size
                    XCTAssertEqual(left, 0, accuracy: 0.5, text); XCTAssertEqual(right, block.width, accuracy: 0.5, text)
                }
                let tall = block.rows.map(\.height).reduce(0, +) + block.gap * CGFloat(block.rows.count - 1)
                XCTAssertLessThanOrEqual(tall, 600.5, text)
                XCTAssertLessThanOrEqual(block.rows.map(\.height).max()!, 280.5, text)
            }
        }
    }

    /// A held last word stands in a row to itself, the tallest.
    func testAHeldWordIsSetLarge() {
        var words = StagePhrasesTests.even("we keep dreaming under neon rain tonight", step: 0.4)
        words[6].end = words[6].start + 1.6
        let block = Self.block(StageRun.make(words, glue: words.map { _ in false }))
        XCTAssertEqual(block.rows.last?.runs, 6..<7)
        XCTAssertEqual(block.rows.last?.size, block.rows.map(\.size).max())
    }

    /// The camera starts close and ends on the whole block, never past the stage.
    func testTheCameraDrawsBackAsTheBlockBuilds() {
        let runs = runs("we keep dreaming under neon rain tonight"), block = Self.block(runs), boxes = Self.boxes(runs)
        var ends = [CGFloat](repeating: 0, count: runs.count)
        for row in block.rows { for (n, i) in row.runs.enumerated() { ends[i] = row.middles[n] + boxes[i].advance / 200 * row.size } }
        let stage = CGSize(width: 1152, height: 648)
        func camera(_ t: Double) -> StageLyricView.MosaicCamera {
            StageLyricView.mosaicCamera(block, starts: runs.map(\.start), ends: ends, heights: block.rows.map(\.height), at: t, speed: 1, stage: stage)
        }
        XCTAssertGreaterThan(camera(runs[0].start + 0.1).near, 1.8)
        let last = camera(runs.last!.end + 1)
        XCTAssertLessThanOrEqual(block.width * last.near, stage.width + 1)
        XCTAssertEqual(last.middle.x, block.width / 2, accuracy: 2)
        for step in 0..<200 { XCTAssertGreaterThan(camera(runs[0].start - 0.2 + Double(step) / 50).near, 0.7) }
    }
}
