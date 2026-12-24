import SwiftUI
import XCTest
@testable import VersoCustom

/// Carousel: the song round a drum, one turn from line to line.
@MainActor
final class CarouselLayoutTests: XCTestCase {
    private let places = [100.0, 420, 700, 1200], starts = [1.0, 1.5, 1.7, 3.0]

    func testTheDrumStandsAtTheWordBeingSung() {
        XCTAssertEqual(StageMotion.carouselPosition(at: places, starts: starts, time: 0.5), 100)
        XCTAssertEqual(StageMotion.carouselPosition(at: places, starts: starts, time: 2.8), 700, accuracy: 8)
        XCTAssertEqual(StageMotion.carouselPosition(at: places, starts: starts, time: 6), 1200, accuracy: 0.5)
        XCTAssertEqual(StageMotion.carouselPosition(at: [], starts: [], time: 6), 0)
        // Never a jump, however close the words.
        var last = 100.0
        for frame in 0..<600 {
            let at = StageMotion.carouselPosition(at: places, starts: starts, time: 0.5 + Double(frame) / 120)
            XCTAssertLessThan(abs(at - last), 45); last = at
        }
    }

    /// A line, and the next with the same words told as its neighbour's,
    /// find the drum the same distance from a word through the hand-over.
    func testNeighboursWorkOutOneTurn() {
        let first = Array(places.prefix(2)), shift = 250.0
        for time in stride(from: 1.2, to: 4, by: 0.05) {
            let whole = StageMotion.carouselPosition(at: places, starts: starts, time: time)
            let moved = StageMotion.carouselPosition(at: places.map { $0 + shift }, starts: starts, time: time)
            XCTAssertEqual(moved - shift, whole, accuracy: 1e-9)
        }
        XCTAssertEqual(StageMotion.carouselPosition(at: first, starts: Array(starts.prefix(2)), time: 1.4),
                       StageMotion.carouselPosition(at: places, starts: starts, time: 1.4), accuracy: 1e-9)
    }

    func testTheFrontIsClearAndTheBackFaintAndReversed() {
        XCTAssertEqual(CarouselDrum.seen(0), 1, accuracy: 1e-9)
        XCTAssertLessThan(CarouselDrum.seen(.pi), 0.14)
        XCTAssertEqual(CarouselDrum.seen(CarouselDrum.reach), 0, accuracy: 1e-9)
        for step in 0..<580 { XCTAssertLessThan(abs(CarouselDrum.seen(Double(step) / 100) - CarouselDrum.seen(Double(step + 1) / 100)), 0.03) }
        let drum = CarouselDrum(radius: 500, size: 180, readings: false)
        func spot(_ along: Double, side: Double = 1) -> CarouselSpot {
            CarouselSpot(drum: drum, along: along, side: side, twist: 0, raised: 0, baseline: 60, lift: 60)
        }
        XCTAssertGreaterThan(spot(0).shape(0, up: 0).a, 0.99, "facing us, its own size")
        XCTAssertLessThan(spot(.pi * 500).shape(0, up: 0).a, 0, "seen from behind")
        // The next word is to the right and lower; from right to left, to the left and lower.
        XCTAssertGreaterThan(spot(300).anchor.x, 0); XCTAssertLessThan(spot(300, side: -1).anchor.x, 0)
        XCTAssertGreaterThan(spot(300).anchor.y, spot(0).anchor.y)
        XCTAssertEqual(spot(300).anchor.y, spot(300, side: -1).anchor.y, accuracy: 1e-9)
    }

    func testTheStageIsHandedOn() throws {
        let hand = StageCarry.Hand(boundary: .init(lastOnset: 4, nextOnset: 5), laterStart: 4.98)
        let out = StageCarry(seed: 1, wordsBefore: 0, incoming: nil, outgoing: hand), into = StageCarry(seed: 1, wordsBefore: 4, incoming: hand, outgoing: nil)
        XCTAssertTrue(LyricComposition.carousel.carriesStage && LyricComposition.carousel.fillsStage)
        let on = try XCTUnwrap(StageCarry.comesOn(into, composition: .carousel)), turn = try XCTUnwrap(StageCarry.handoverStart(out, composition: .carousel))
        XCTAssertLessThan(on, turn); XCTAssertGreaterThan(on, hand.laterStart - 1, "the layer looks a second ahead")
        XCTAssertGreaterThan(try XCTUnwrap(StageCarry.heldUntil(out, composition: .carousel)), hand.boundary.nextOnset + 1)
    }

    /// Nobody's Custom Mix takes it up by itself.
    func testItIsLeftOutOfTheMixUntilAdded() {
        let rotation = LyricLayoutRotation(defaults: UserDefaults(suiteName: "CarouselLayoutTests")!)
        rotation.reset()
        XCTAssertEqual(rotation.count(for: .carousel), 0)
        XCTAssertEqual(ShippedDefaults.rotateLayoutCounts["carousel"], 0)
        XCTAssertEqual(LyricComposition(rawValue: "carousel"), .carousel)
        XCTAssertFalse(EntranceSupport.appliesToSungWords(.pop, in: .carousel))
    }
}
