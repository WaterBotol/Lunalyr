import SwiftUI
import XCTest
@testable import VersoCustom

/// A line that is there before it is sung (`PosterWaits`), and the store of lines that are set (`PosterPlans`).
@MainActor
final class PosterWaitsTests: XCTestCase {
    private let room = PosterRoom(stage: CGSize(width: 1200, height: 640), reach: CGSize(width: 100, height: 60), unit: 80, type: LyricMix.all[0].type)

    func testItLightsUpAsTheVoiceComesIn() {
        for beat in [0.18, 0.4, 0.9] {
            let line = PosterStageTests.line("paper boats on the river", from: 20, beat: beat), settled = PosterWaits.settled(line)
            XCTAssertGreaterThanOrEqual(settled, line.start + 0.1); XCTAssertLessThan(settled, line.words[1].start)
            XCTAssertEqual(PosterWaits.there(line, at: line.start - 0.5, from: 0.42), 0.42); XCTAssertEqual(PosterWaits.there(line, at: line.start + 0.03, from: 0.42), 1)
        }
    }

    /// What waits stands still: it is set by a moment at which the first word is home and the second has not set out, in every
    /// layout and at any pace but the quickest. (Shear's first word waited torn, half way to the second.)
    func testWhatWaitsIsAtRest() throws {
        for layout in LyricComposition.allCases where layout != .typeset {
            guard let poster = layout.posterLayout else { continue }
            func check<L: PosterLayout>(_ poster: L.Type) throws {
                for beat in [0.45, 0.7] {
                    let line = PosterStageTests.line("marble engines follow every river", from: 20, beat: beat), plan = PosterPlans.plan(L.self, line, in: room), at = L.stands(plan, line)
                    func bytes(_ time: Double) throws -> [UInt8] {
                        let renderer = ImageRenderer(content: Canvas { context, _ in
                            context.translateBy(x: 100, y: 60); var pen = PosterPen(context: context, ink: LyricInk(), line: line, time: 19, scale: 1, waits: time)
                            L.draw(plan, before: nil, after: nil, on: PosterStage(time: time, line: line, exitStart: line.end + 2, room: self.room, reduceMotion: false, rests: true), with: &pen)
                        }.frame(width: 1400, height: 760).background(.black)); renderer.scale = 0.25
                        let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 350 * 190)
                        CGContext(data: &bytes, width: 350, height: 190, bitsPerComponent: 8, bytesPerRow: 350, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 350, height: 190)); return bytes
                    }
                    let now = try bytes(at), next = try bytes(at + 1.0 / 60)
                    XCTAssertGreaterThan(now.reduce(0) { $0 + Int($1) } / now.count, 1, "\(layout) shows it")
                    XCTAssertLessThan(Double(zip(now, next).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(now.count), 5, "\(layout), \(beat) s a word")
                }
            }
            try check(poster)
        }
    }

    /// "layouts that show the full line at the end after being word by word for the rest of the line need to not do that unless
    /// necessary" (the owner, 27 Dec 2026): what stands once the last word has landed stands until the line goes.
    func testALineEndsOnItsLastWord() throws {
        for layout in [LyricComposition.squeeze, .corner, .strobe, .crossword, .finePrint, .shadow, .bothWays, .shear, .spill, .register] {
            func check<L: PosterLayout>(_ poster: L.Type) throws {
                let line = PosterStageTests.line("marble engines follow every river", from: 20, beat: 0.5), plan = PosterPlans.plan(L.self, line, in: room), last = line.words.last!.start
                func bytes(_ time: Double) throws -> [UInt8] {
                    // (In its colour once sung: only what moves counts.)
                    let renderer = ImageRenderer(content: Canvas { context, _ in
                        context.translateBy(x: 100, y: 60); var pen = PosterPen(context: context, ink: LyricInk(), line: line, time: line.end + 5, scale: 1)
                        L.draw(plan, before: nil, after: nil, on: PosterStage(time: time, line: line, exitStart: line.end + 3, room: self.room, reduceMotion: false, rests: true), with: &pen)
                    }.frame(width: 1400, height: 760).background(.black)); renderer.scale = 0.25
                    let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 350 * 190)
                    CGContext(data: &bytes, width: 350, height: 190, bitsPerComponent: 8, bytesPerRow: 350, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 350, height: 190)); return bytes
                }
                let landed = try bytes(last + 0.45), later = try bytes(line.end + 1.6), lit = landed.reduce(0) { $0 + Int($1) }
                XCTAssertLessThan(zip(landed, later).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }, lit / 3, "\(layout)")
            }
            let poster = try XCTUnwrap(layout.posterLayout); try check(poster)
        }
    }

    /// The store was emptied when it was full, and everything in use was set again in one frame.
    func testNoLineInUseIsSetTwice() {
        func line(_ n: Int, from: Double) -> PosterLine { PosterStageTests.line("count the lamps along the shore", from: from, beat: 0.4, seed: n) }
        let used = (0..<30).map { line($0, from: 1000 + Double($0) * 5) }
        for line in used { _ = PosterPlans.plan(StrobeLayout.self, line, in: room) }
        for n in 0..<400 {
            _ = PosterPlans.plan(StrobeLayout.self, line(n, from: 5000 + Double(n)), in: room)
            let before = PosterPlans.builds; _ = PosterPlans.plan(StrobeLayout.self, used[n % 30], in: room); XCTAssertEqual(PosterPlans.builds, before)
        }
        XCTAssertFalse(PosterPlans.has(StrobeLayout.self, line(0, from: 5000), in: room), "and it does not grow for ever")
    }
}
