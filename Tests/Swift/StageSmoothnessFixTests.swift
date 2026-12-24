import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// The stage layouts' curves that used to stop dead or switch on in one
/// frame (smoothness audit, 27 Nov 2026): each now starts and lands at rest.
final class StageSmoothnessFixTests: XCTestCase {
    /// The largest change of speed between two neighbouring steps of `f`
    /// over `range`, sampled `rate` times a second (units per second).
    private func largestSpeedStep(_ range: ClosedRange<Double>, rate: Double = 960, _ f: (Double) -> Double) -> Double {
        let step: Double = 1 / rate
        var worst = 0.0
        var t = range.lowerBound
        while t + 2 * step <= range.upperBound {
            let v0: Double = (f(t + step) - f(t)) / step
            let v1: Double = (f(t + 2 * step) - f(t + step)) / step
            worst = max(worst, abs(v1 - v0))
            t += step
        }
        return worst
    }

    /// Torque's thick edge grows from rest, about as quickly as before.
    func testTorqueEdgeGrowsFromRest() {
        let unit = StageMotion.torqueUnit
        XCTAssertEqual(StageMotion.torqueEdge(0), 0)
        XCTAssertLessThan(StageMotion.torqueEdge(0.005), 0.02, "starts at rest")
        XCTAssertGreaterThan(StageMotion.torqueEdge(0.11), 0.88)
        XCTAssertEqual(StageMotion.torqueEdge(2 * unit), 1)
    }

    /// Torque's edge colour is the word's colour multiplied, as the old
    /// `colorMultiply` drew it.
    func testTorqueShadedMultipliesTheColour() throws {
        let shaded = StageLyricView.torqueShaded(Color(.sRGB, red: 1, green: 0.5, blue: 0.2, opacity: 0.8), by: 0.5)
        let rgb = try XCTUnwrap(NSColor(shaded).usingColorSpace(.sRGB))
        XCTAssertEqual(rgb.redComponent, 0.5, accuracy: 0.002)
        XCTAssertEqual(rgb.greenComponent, 0.25, accuracy: 0.002)
        XCTAssertEqual(rgb.blueComponent, 0.1, accuracy: 0.002)
        XCTAssertEqual(rgb.alphaComponent, 0.8, accuracy: 0.002)
        XCTAssertEqual(StageLyricView.torqueEdgeShade(0), 0.5)
        XCTAssertEqual(StageLyricView.torqueEdgeShade(1), 0.28, accuracy: 1e-12)
    }

    /// A Fable word that lands with its own move fades in over 60 ms.
    func testFableLandingFade() {
        let run = StageRun(id: 0, text: "keep", start: 1, end: 1.5, parts: [.init(text: "keep", start: 1)])
        XCTAssertEqual(StageLyricView.fableLandingFade(run, at: 1 - StageMotion.lead), 0)
        XCTAssertGreaterThan(StageLyricView.fableLandingFade(run, at: 1 - StageMotion.lead + 0.03), 0.3)
        XCTAssertEqual(StageLyricView.fableLandingFade(run, at: 1 - StageMotion.lead + 0.06), 1)
    }
}
