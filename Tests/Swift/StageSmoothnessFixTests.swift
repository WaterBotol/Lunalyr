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

    /// Mosaic's huge word slides in from rest and lands at rest, never past
    /// its place (the clipped spring stopped from 26 em/s in one frame).
    func testMosaicSlideStartsAndLandsAtRest() {
        let start = 2.0
        let slide = { (t: Double) in StageMotion.mosaicSlide(start, at: t, speed: 1) }
        XCTAssertEqual(slide(start - StageMotion.lead), 0, accuracy: 1e-9)
        XCTAssertEqual(slide(start + 1), 1, accuracy: 1e-9)
        var last = 0.0
        for k in 0...600 {
            let value = slide(start - 0.1 + Double(k) / 600)
            XCTAssertGreaterThanOrEqual(value, last - 1e-12, "never back")
            XCTAssertLessThanOrEqual(value, 1 + 1e-12, "never past its place")
            last = value
        }
        // No step in its speed (the clipped spring's was about 3.4 a second).
        XCTAssertLessThan(largestSpeedStep((start - 0.1)...(start + 0.8), slide), 1)
        XCTAssertEqual(StageMotion.mosaicFadeIn(arrival: 0), 0)
        XCTAssertEqual(StageMotion.mosaicFadeIn(arrival: 1 / 1.6), 1, accuracy: 1e-12)
        XCTAssertEqual(StageMotion.mosaicFadeIn(arrival: 1.08), 1)
    }

    /// Mosaic's stack row turns its corners smoothly and keeps its rows.
    func testMosaicSlotCornersAreRounded() {
        XCTAssertEqual(StageMotion.mosaicSlot(rank: 0), 1)
        XCTAssertEqual(StageMotion.mosaicSlot(rank: 2), 2, accuracy: 1e-12)
        XCTAssertEqual(StageMotion.mosaicSlot(rank: 5), 3)
        XCTAssertLessThan(abs(StageMotion.mosaicSlot(rank: 1) - 1), 0.04)
        // Slope at most 1, and no step in it at either corner.
        XCTAssertLessThan(largestSpeedStep(0.5...3.5, rate: 2000) { StageMotion.mosaicSlot(rank: $0) }, 0.05)
    }

    /// Mosaic's letter-by-letter reveal is spelled out within a quick
    /// word's sung time and unchanged for a long one.
    func testMosaicLetterTiming() {
        let long = StageMotion.mosaicLetterTiming(count: 5, duration: 1.2)
        XCTAssertEqual(long.stagger, 0.05, accuracy: 1e-12)
        XCTAssertEqual(long.fade, 0.25, accuracy: 1e-12)
        let quick = StageMotion.mosaicLetterTiming(count: 5, duration: 0.3)
        XCTAssertLessThanOrEqual(quick.stagger * 4 + quick.fade, 0.3 + 1e-9)
        XCTAssertGreaterThanOrEqual(StageMotion.mosaicLetterTiming(count: 1, duration: 0).fade, 0.2 - 1e-12, "never under 0.2 s")
    }

    /// Portal's old pill eases onto its smallest size.
    func testPortalScaleFloorIsSoft() {
        XCTAssertEqual(StageLyricView.portalScale(rank: 0), 1)
        XCTAssertEqual(Double(StageLyricView.portalScale(rank: 1)), 0.6, accuracy: 1e-9)
        XCTAssertEqual(Double(StageLyricView.portalScale(rank: 3)), 0.4, accuracy: 1e-9)
        XCTAssertLessThan(largestSpeedStep(0.5...2.5, rate: 2000) { Double(StageLyricView.portalScale(rank: $0)) }, 0.02)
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
