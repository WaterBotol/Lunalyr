import SwiftUI
import XCTest
@testable import VersoCustom

/// Hinge: a wheel with a phrase on each face. Pure functions of the line and
/// the time; nothing drawn.
@MainActor
final class HingeWheelTests: XCTestCase {
    private let starts = [1.0, 2.2, 3.6]

    /// Each phrase's face is in front while it is sung, and nothing jumps.
    func testTheWheelStandsAtThePhraseBeingSung() {
        for speed in [1.0, 2.6] {
            let place = { StageMotion.hingePosition(starts: self.starts, at: $0, speed: speed, carry: nil) }
            for (face, start) in starts.enumerated() { XCTAssertEqual(place(start + 0.7), Double(face), accuracy: 0.03) }
            XCTAssertGreaterThan(place(1.0), -0.5, "the first words are there to be read as they are sung")
            var before = place(0.6)
            for step in 1...600 {
                let now = place(0.6 + Double(step) / 120)
                XCTAssertLessThan(abs(now - before), 0.09); before = now
            }
        }
    }

    /// Two lines of a run turn as one wheel: the later one's first face is
    /// always one on from the earlier one's last.
    func testLinesShareOneWheel() {
        let hand = StageCarry.Hand(boundary: .init(lastOnset: 3.8, nextOnset: 5), laterStart: 4.9)
        let out = StageCarry(seed: 1, wordsBefore: 0, incoming: nil, outgoing: hand), come = StageCarry(seed: 1, wordsBefore: 6, incoming: hand, outgoing: nil)
        for step in 0...60 {
            let t = 4.6 + Double(step) / 60
            let earlier = StageMotion.hingePosition(starts: starts, at: t, speed: 1, carry: out)
            let later = StageMotion.hingePosition(starts: [5, 6.4], at: t, speed: 1, carry: come)
            XCTAssertEqual(Double(starts.count) - earlier, 0 - later, accuracy: 0.02)
        }
    }

    /// The face in front lies flat to the eye; the next is under it, joined
    /// at the edge, and those behind are not seen.
    func testTheFacesAreJoined() {
        let wheel = HingeWheel(height: 180)
        let flat = wheel.project(x: 300, y: 40, off: 0, raised: 0)
        XCTAssertEqual(flat.x, 300, accuracy: 0.001); XCTAssertEqual(flat.y, 40, accuracy: 0.001)
        let foot = wheel.project(x: 300, y: 90, off: 0, raised: 0), head = wheel.project(x: 300, y: -90, off: 1, raised: 0)
        XCTAssertEqual(foot.x, head.x, accuracy: 0.001); XCTAssertEqual(foot.y, head.y, accuracy: 0.001)
        XCTAssertGreaterThan(wheel.project(x: 300, y: 0, off: 0, raised: 40).x, 300, "a held word comes nearer")
        XCTAssertEqual(HingeWheel.seen(0), 1); XCTAssertEqual(HingeWheel.seen(2), 0, accuracy: 1e-9)
        // The transform and the letters' own places agree.
        let m = wheel.transform(off: 0.6, raised: 12)
        let w = 300 * m.m14 + 40 * m.m24 + m.m44
        let at = wheel.project(x: 300, y: 40, off: 0.6, raised: 12)
        XCTAssertEqual((300 * m.m11 + 40 * m.m21 + m.m41) / w, at.x, accuracy: 0.01)
        XCTAssertEqual((300 * m.m12 + 40 * m.m22 + m.m42) / w, at.y, accuracy: 0.01)
    }

    func testAPhraseTooWideIsPartedNearItsMiddle() {
        let widths = [CGFloat](repeating: 200, count: 6)
        XCTAssertEqual(StageLyricView.hingeFaces([0..<6], widths: widths, gap: 20, room: 2000), [0..<6])
        XCTAssertEqual(StageLyricView.hingeFaces([0..<6], widths: widths, gap: 20, room: 700), [0..<3, 3..<6])
        XCTAssertEqual(StageLyricView.hingeFaces([0..<1], widths: [5000], gap: 20, room: 700), [0..<1], "one word stays whole")
    }
}

/// A fast line (ten words in two seconds) through Hinge,
/// written as 30 fps frames only when LUNALYR_HB_FAST_DIR is set (pass it
/// as TEST_RUNNER_LUNALYR_HB_FAST_DIR): <dir>/<size>/<layout>/fast/frames.
/// Drawn as StageLayoutVideoTests draws its clips.
@MainActor
final class HingeBroadsideFastLineTests: XCTestCase {
    static var fastClip: StageLayoutVideoTests.Clip {
        let texts = "we were running out of time and never looked back again".split(separator: " ").map(String.init)
        let words = texts.enumerated().map { i, text in
            LyricsFetcher.Word(text: text, start: 1 + Double(i) * 0.19, end: 1 + Double(i) * 0.19 + 0.17)
        }
        let line = StageLayoutVideoTests.line(words)
        let next = StageLayoutVideoTests.line(StageLayoutVideoTests.follower(["hold", "on", "tight", "now"], after: line,
                                                                             step: 0.2))
        let flat = [Bool](repeating: false, count: words.count)
        return StageLayoutVideoTests.Clip(name: "fast", line: line, glue: flat, readings: [:], next: next,
                                          nextGlue: [false, false, false, false], nextReadings: [:], hue: 0.9)
    }

    func testWriteFastLineFrames() throws {
        guard let dir = ProcessInfo.processInfo.environment["LUNALYR_HB_FAST_DIR"], !dir.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_LUNALYR_HB_FAST_DIR to write the fast-line frames")
        }
        let clip = Self.fastClip
        for size in StageLayoutVideoTests.sizes {
            for composition in [LyricComposition.hinge] {
                let frames = "\(dir)/\(size.name)/\(composition.rawValue)/fast/frames"
                try? FileManager.default.removeItem(atPath: frames)
                try FileManager.default.createDirectory(atPath: frames, withIntermediateDirectories: true)
                let painter = StageLayoutVideoTests.Painter(size: size.stage,
                                                            renderer: StageLayoutVideoTests.renderer(for: composition))
                defer { painter.close() }
                let span = StageLayoutVideoTests.span(of: clip)
                let count = Int(((span.upperBound - span.lowerBound) * StageLayoutVideoTests.fps).rounded(.up))
                for index in 0...count {
                    try autoreleasepool {
                        let time = span.lowerBound + Double(index) / StageLayoutVideoTests.fps
                        let rep = try painter.draw(StageLayoutVideoTests.frame(clip, composition: composition, size: size,
                                                                               time: time))
                        try StageLayoutVideoTests.writePNG(rep, to: frames + String(format: "/%04d.png", index))
                    }
                }
            }
        }
    }
}
