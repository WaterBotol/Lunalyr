import SwiftUI
import XCTest
@testable import VersoCustom

/// The clock of everything drawn frame by frame (`FrameTimeline`).
@MainActor
final class FrameTimelineTests: XCTestCase {
    private final class Count { var frames: [Double] = [], layouts = 0 }
    private final class Host<V: View>: NSHostingView<V> {
        var count: Count?
        override func layout() { count?.layouts += 1; super.layout() }
    }
    private struct Clock: View {
        let count: Count, interval: Double
        var paused = false, until: Double? = nil
        var body: some View {
            FrameTimeline(interval: interval, paused: paused, until: until) { frame in
                let _ = count.frames.append(frame.date.timeIntervalSinceReferenceDate)
                Text("\(frame.date.timeIntervalSinceReferenceDate)").frame(width: 300, height: 40)
            }
        }
    }

    private func run(_ clock: Clock, for seconds: Double) -> Count {
        let host = Host(rootView: clock); host.count = clock.count
        let window = NSWindow(contentRect: CGRect(x: -9_000, y: -9_000, width: 300, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2)); clock.count.frames = []; clock.count.layouts = 0
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        window.orderOut(nil); window.contentView = nil; window.close()
        return clock.count
    }

    /// A frame is always the same number of refreshes, as near as there is to what was asked.
    func testAFrameIsAWholeNumberOfRefreshes() {
        let cases: [(rate: Double, refresh: Double, wanted: Int)] = [(60, 60, 1), (60, 120, 2), (120, 120, 1), (120, 60, 1), (60, 144, 2), (60, 165, 3), (60, 280, 5), (120, 280, 2), (30, 60, 2)]
        for one in cases {
            XCTAssertEqual(FrameBeat.refreshes(1 / one.rate, refresh: one.refresh), one.wanted, "\(one.rate) at \(one.refresh)")
        }
    }

    /// The window's views are gone through once a frame and no more: `TimelineView` has it done at every refresh of the fastest display.
    func testNothingIsDrawnBetweenTwoFrames() {
        let count = run(Clock(count: Count(), interval: 1.0 / 20), for: 1)
        XCTAssertGreaterThan(count.frames.count, 8); XCTAssertLessThan(count.frames.count, 26)
        XCTAssertLessThan(count.layouts, count.frames.count + 12)
        XCTAssertEqual(count.frames, count.frames.sorted())
    }

    func testItRestsWhenPausedAndEndsWhenToldTo() {
        XCTAssertLessThan(run(Clock(count: Count(), interval: 1.0 / 60, paused: true), for: 0.4).frames.count, 2)
        let end = Date().timeIntervalSinceReferenceDate + 0.5
        let count = run(Clock(count: Count(), interval: 1.0 / 30, until: end), for: 1)
        XCTAssertGreaterThan(count.frames.count, 3); XCTAssertLessThan(count.frames.last ?? 0, end + 0.2)
        XCTAssertGreaterThan(count.frames.last ?? 0, end, "the last frame is past the end")
    }

    /// Nothing drawn frame by frame may go back to SwiftUI's own clock.
    func testNoViewUsesTheOldClock() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != "FrameTimeline.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(text.contains("TimelineView(.animation") || text.contains("TimelineView(.explicit"), file.lastPathComponent)
        }
    }
}
