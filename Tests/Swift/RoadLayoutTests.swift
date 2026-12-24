import SwiftUI
import XCTest
@testable import VersoCustom

/// Road's geometry and motion (the road layout of 5 Dec 2026), without
/// rendering: the projection words and road share, where a word lands, how
/// the words behind it slide back, the held creep, the crest and the road's
/// travel.
@MainActor
final class RoadLayoutTests: XCTestCase {
    typealias Word = LyricsFetcher.Word

    /// The stage on the 14" laptop and on a 16:9 monitor.
    static let stages: [CGSize] = [LyricViewportMetrics(size: CGSize(width: 1728, height: 1117)).stageSize,
                                   LyricViewportMetrics(size: CGSize(width: 2560, height: 1440)).stageSize]

    private func plan(_ words: [Word]) -> (StageLyricView.RoadPlan, [StageRun]) {
        let runs = StageRun.make(words, glue: [Bool](repeating: false, count: words.count))
        return (StageLyricView.makeRoadPlan(runs, phrasing: StagePhrases.analyse(runs)), runs)
    }

    private func drive(_ words: [Word], exitStart: Double = .infinity, carry: StageCarry? = nil, previews: Bool = false, stands: Bool = false,
                       arrivedCount: Int? = nil) -> StageLyricView.RoadDrive {
        let (plan, runs) = plan(words)
        return .init(plan: plan, runs: runs, speed: 1, exitStart: exitStart, carry: carry, previews: previews, stands: stands,
                     waits: runs.map { _ in -0.5 }, arrivedCount: arrivedCount)
    }

    private func poses(_ words: [Word], at time: Double, exitStart: Double = .infinity, previews: Bool = false) -> [StageLyricView.RoadPose] {
        let drive = drive(words, exitStart: exitStart, previews: previews)
        return words.indices.map { drive.pose($0, at: time) }
    }

    // MARK: The projection

    /// Further back is smaller and nearer the horizon, never past it; a
    /// word's rush starts below the stage.
    func testDepthShrinksTowardsTheVanishingPoint() {
        for stage in Self.stages {
            let frame = RoadGeometry.Frame(stage: stage)
            var last = RoadGeometry.point(slot: RoadGeometry.arrivalSlot, across: 0, in: frame)
            XCTAssertGreaterThan(last.y, stage.height, "A rush starts below the stage")
            for step in 1...40 {
                let slot = RoadGeometry.arrivalSlot + Double(step) * 0.2
                let point = RoadGeometry.point(slot: slot, across: 0, in: frame)
                XCTAssertLessThan(point.y, last.y)
                XCTAssertGreaterThan(point.y, frame.horizon)
                XCTAssertLessThan(RoadGeometry.scale(slot: slot), RoadGeometry.scale(slot: slot - 0.2))
                last = point
            }
            XCTAssertEqual(RoadGeometry.point(slot: 0, across: 0, in: frame).y, frame.front, accuracy: 1e-9)
            XCTAssertEqual(RoadGeometry.scale(slot: 0), 1)
        }
    }

    /// The vanishing point is near the middle of the screen: the stage is
    /// centred and 72 % of the screen's height.
    func testVanishingPointIsNearTheMiddleOfTheScreen() {
        for screen in [CGSize(width: 1728, height: 1117), CGSize(width: 2560, height: 1440)] {
            let stage = LyricViewportMetrics(size: screen).stageSize
            let frame = RoadGeometry.Frame(stage: stage)
            let onScreen = (screen.height - stage.height) / 2 + frame.horizon
            XCTAssertEqual(onScreen / screen.height, 0.37, accuracy: 0.05)
            XCTAssertEqual(frame.centre, stage.width / 2)
        }
    }

    /// The front word fits on the stage above its foot, under the horizon
    /// it never covers, and a word a step back stands clear of it.
    func testFrontWordFitsAndTheWordsBehindStandClear() {
        for stage in Self.stages {
            let frame = RoadGeometry.Frame(stage: stage)
            let unit = LyricViewportMetrics(size: CGSize(width: stage.width / 0.8, height: stage.height / 0.72)).baseSize * 0.8
            // The biggest word, at the size slider's top (1.5).
            let size = min(StageLyricView.roadSize(.focal, unit: unit * 1.5), stage.height * RoadGeometry.tallest)
            XCTAssertLessThan(frame.front, stage.height)
            XCTAssertGreaterThan(frame.front - size * 1.25, frame.horizon * 0.8, "Room for the front word")
            // Ascenders ~0.75 em: each word's top clears the foot of the one behind it.
            for slot in stride(from: 0.0, through: 4, by: 1) {
                let gap = RoadGeometry.point(slot: slot, across: 0, in: frame).y
                    - RoadGeometry.point(slot: slot + 1, across: 0, in: frame).y
                XCTAssertGreaterThan(gap, size * 0.75 * CGFloat(RoadGeometry.scale(slot: slot)),
                                     "Step \(slot) at \(stage)")
            }
        }
    }

    /// A duet's parts take sides, by colour and side only; no part, the middle.
    func testDuetLanes() {
        XCTAssertEqual(RoadGeometry.lane(for: nil), 0)
        XCTAssertEqual(RoadGeometry.lane(for: .both), 0)
        XCTAssertEqual(RoadGeometry.lane(for: .main), -1)
        XCTAssertEqual(RoadGeometry.lane(for: .duet), 1)
        XCTAssertNil(RoadGeometry.duetTint(.main))
        XCTAssertNotNil(RoadGeometry.duetTint(.duet))
        // A part's words stay on its side, however they vary.
        for lateral in [-RoadGeometry.lateralReach.upperBound, 0, RoadGeometry.lateralReach.upperBound] {
            XCTAssertLessThan(RoadGeometry.across(lane: -1, lateral: lateral), 0)
            XCTAssertGreaterThan(RoadGeometry.across(lane: 1, lateral: lateral), 0)
        }
        let frame = RoadGeometry.Frame(stage: Self.stages[0])
        let right = RoadGeometry.point(slot: 0, across: 0.5, in: frame)
        let left = RoadGeometry.point(slot: 0, across: -0.5, in: frame)
        XCTAssertEqual(left.x + right.x, frame.centre * 2, accuracy: 1e-9)
        // Every place converges on the vanishing point.
        let far = RoadGeometry.point(slot: 4, across: 0.5, in: frame)
        XCTAssertLessThan(far.x - frame.centre, right.x - frame.centre)
    }

    /// Words don't queue in one column: neighbours land apart, mostly on
    /// opposite sides, at varied reach; the same line always lands the same.
    func testWordsLandAtVariedPlaces() {
        let roles = [StageLyricView.TorqueRole](repeating: .content, count: 40)
        let places = RoadGeometry.lateral(roles: roles, seed: 1234)
        XCTAssertEqual(places, RoadGeometry.lateral(roles: roles, seed: 1234))
        XCTAssertNotEqual(places, RoadGeometry.lateral(roles: roles, seed: 99))
        XCTAssertTrue(places.allSatisfy { RoadGeometry.lateralReach.contains(abs($0)) })
        let flips = zip(places, places.dropFirst()).filter { ($0 < 0) != ($1 < 0) }.count
        XCTAssertGreaterThan(flips, 20, "mostly alternating sides")
        XCTAssertLessThan(flips, 39, "but not a strict zig-zag")
        XCTAssertGreaterThan(Set(places.map { (abs($0) * 10).rounded() }).count, 2, "varied reach")
    }

    /// However far to one side it lands, a word as wide as the road allows
    /// stays on the stage; a short one stands where it landed.
    func testWideWordsComeInFromTheEdge() {
        for stage in Self.stages {
            let frame = RoadGeometry.Frame(stage: stage)
            let side = Double(RoadGeometry.point(slot: 0, across: RoadGeometry.lateralReach.upperBound, in: frame).x - frame.centre)
            for sign in [-1.0, 1] {
                for share in [0.1, 0.4, 0.6, 0.86] {
                    let width = stage.width * share
                    let x = RoadGeometry.inward(side * sign, width: width, in: frame)
                    XCTAssertLessThanOrEqual(abs(x) + width / 2, stage.width / 2 + 1e-6, "\(share)")
                }
                XCTAssertEqual(RoadGeometry.inward(side * sign, width: stage.width * 0.1, in: frame), CGFloat(side * sign), accuracy: 1e-6)
            }
        }
    }

    // MARK: The words' motion

    /// The word being sung is at the front; the ones before it step back
    /// one each, in order; before it sets off a word is not there.
    func testWordsStepBackAsTheNextLands() {
        let words = StagePhrasesTests.even("we keep dreaming under neon rain", step: 0.8)
        let settled = poses(words, at: words[3].start + 0.55)
        XCTAssertEqual(settled[3].slot, 0, accuracy: 0.13, "all but its last drift")
        XCTAssertEqual(settled[2].slot, 1, accuracy: 0.13)
        XCTAssertEqual(settled[0].slot, 3, accuracy: 0.13)
        XCTAssertEqual(settled[4].opacity, 0, "not yet sung")
        XCTAssertEqual(settled[3].streak, 0, accuracy: 1e-6, "no light once landed")
        // Mid-rush: nearer than the front line, pushing the rest back.
        let rushing = poses(words, at: words[4].start - 0.06)
        XCTAssertLessThan(rushing[4].slot, -0.2)
        XCTAssertGreaterThan(rushing[4].streak, 0.2)
        XCTAssertGreaterThan(rushing[3].slot, 0)
        XCTAssertLessThan(rushing[3].slot, 1)
        // All but there as it is sung.
        XCTAssertEqual(poses(words, at: words[4].start + 0.1)[4].slot, 0, accuracy: 0.2)
    }

    /// Nothing on the road stops while a word is sung: it drifts on, slowly.
    func testTheRoadNeverQuiteStops() {
        let words = StagePhrasesTests.even("we keep dreaming", step: 2)
        let drive = drive(words)
        for t in stride(from: words[1].start + 0.6, to: words[1].start + 1.6, by: 0.1) {
            let step = drive.slot(0, at: t + 0.1) - drive.slot(0, at: t)
            XCTAssertGreaterThan(step, 0.0005, "at \(t)"); XCTAssertLessThan(step, 0.05)
        }
        // And the road itself bends and climbs all the while, never far.
        var last = RoadGeometry.course(at: 0)
        for frame in 1...(120 * 60) {
            let now = RoadGeometry.course(at: Double(frame) / 60)
            XCTAssertLessThan(abs(now.bend - last.bend), 0.006); XCTAssertLessThan(abs(now.bend), 0.6); XCTAssertLessThan(abs(now.climb), 0.045)
            last = now
        }
    }

    /// With the preview the next word waits nearer than the front, and only
    /// it; then it goes from there to the front.
    func testTheNextWordWaitsNearerThanTheFront() {
        let words = StagePhrasesTests.even("we keep dreaming under neon rain", step: 0.8)
        let waiting = poses(words, at: words[2].start + 0.55, previews: true)
        XCTAssertEqual(waiting[3].slot, -0.5, accuracy: 0.13)
        XCTAssertGreaterThan(waiting[3].opacity, 0.9)
        XCTAssertEqual(waiting[4].opacity, 0)
        XCTAssertEqual(poses(words, at: words[3].start + 0.55, previews: true)[3].slot, 0, accuracy: 0.13)
        // It lies on the road until then, and the first word is there too.
        let drive = drive(words, previews: true)
        XCTAssertEqual(drive.pitch(3, at: words[2].start + 0.5), RoadGeometry.flat)
        XCTAssertEqual(drive.pitch(3, at: words[3].start + 0.6), 0, accuracy: 0.05)
        XCTAssertEqual(drive.slot(0, at: words[0].start + 0.55), 0, accuracy: 0.13)
        // A wide one waits closer in, so that it is on the screen.
        let frame = RoadGeometry.Frame(stage: Self.stages[1]), widest = Double(RoadGeometry.widest(in: frame))
        XCTAssertGreaterThan(RoadGeometry.waitingSlot(width: widest, in: frame), RoadGeometry.waitingSlot(width: 200, in: frame))
        XCTAssertLessThan(widest * RoadGeometry.scale(slot: RoadGeometry.waitingSlot(width: widest, in: frame)), Double(frame.stage.width) * 1.25)
    }

    /// Every word moves smoothly: nothing jumps between two frames, at an
    /// onset or anywhere else, on the long line with its quick run.
    func testNoWordJumpsBetweenFrames() {
        let words = StagePhrasesTests.mixed
        let start = words[0].start - 0.2, end = (words.last?.end ?? 0) + 1
        for previews in [false, true] {
            var last = poses(words, at: start, previews: previews)
            for frame in 1...Int((end - start) * 120) {
                let now = poses(words, at: start + Double(frame) / 120, previews: previews)
                for (a, b) in zip(last, now) where a.opacity > 0.01 && b.opacity > 0.01 {
                    XCTAssertLessThan(abs(a.slot - b.slot), 0.12, "at \(start + Double(frame) / 120)")
                }
                last = now
            }
        }
    }

    /// About the last four or five words stay in sight behind the one sung.
    func testOnlyTheLastFewWordsStayInSight() {
        let words = StagePhrasesTests.even("one two three four five six seven eight nine ten eleven twelve")
        let visible = poses(words, at: words[11].start + 1).filter { $0.opacity > 0.05 }.count
        XCTAssertGreaterThanOrEqual(visible, 4)
        XCTAssertLessThanOrEqual(visible, 6)
        XCTAssertEqual(poses(words, at: words[11].start + 1)[0].opacity, 0, "the first word is long gone")
    }

    /// A held word creeps towards the viewer while it is sung, and lets go.
    func testHeldWordCreepsForwardThenLetsGo() throws {
        let words = StagePhrasesTests.mixed
        let (plan, runs) = plan(words)
        let held = try XCTUnwrap(plan.held.firstIndex { $0 > 0 }, "the long line has a held word")
        var still = plan; still.held[held] = 0
        func slot(_ plan: StageLyricView.RoadPlan, _ time: Double) -> Double {
            StageLyricView.RoadDrive(plan: plan, runs: runs, speed: 1, exitStart: .infinity).slot(held, at: time)
        }
        let late = words[held].start + (words[held].end - words[held].start) * 0.75
        XCTAssertLessThan(slot(plan, late), slot(still, late) - RoadGeometry.heldCreep * 0.6)
        let after = words[held].end + 0.6
        XCTAssertEqual(slot(plan, after), slot(still, after), accuracy: 1e-6)
    }

    /// Going over the crest: the line runs up the road and is gone.
    func testLineGoesOverTheCrest() {
        let words = StagePhrasesTests.even("hold me close")
        let exit = (words.last?.end ?? 0) + 0.3
        let before = poses(words, at: exit, exitStart: exit)
        let during = poses(words, at: exit + RoadGeometry.crestTime / 2, exitStart: exit)
        let gone = poses(words, at: exit + RoadGeometry.crestTime + 0.01, exitStart: exit)
        XCTAssertGreaterThan(during[2].slot, before[2].slot)
        XCTAssertLessThan(during[2].opacity, before[2].opacity)
        XCTAssertTrue(gone.allSatisfy { $0.opacity < 0.001 })
    }

    /// Inside a run it is one road: the next line's words push the line on
    /// down it, a gap ahead of them, and it is gone by the time the stage
    /// stops holding it.
    func testNextLinePushesTheLineOnDownTheRoad() {
        let words = StagePhrasesTests.even("hold me close")
        let nextOnset = (words.last?.end ?? 0) + 0.4
        var hand = StageCarry.Hand(boundary: .init(lastOnset: words[2].start, nextOnset: nextOnset), laterStart: nextOnset - 0.3)
        hand.words = (0..<3).map { CarouselWord(text: "word", start: nextOnset + Double($0) * 0.5, seed: 1, id: $0) }
        let carry = StageCarry(seed: 0, wordsBefore: 0, incoming: nil, outgoing: hand)
        let drive = drive(words, carry: carry), handover = StageMotion.roadHandover(hand)
        XCTAssertEqual(handover, nextOnset - StageMotion.roadLead, accuracy: 1e-9)
        XCTAssertEqual(drive.slot(2, at: handover), 0, accuracy: 0.1)
        // As the new word lands, the old line is more than a step back.
        XCTAssertGreaterThan(drive.slot(2, at: handover + 0.4), 1.1)
        XCTAssertGreaterThan(drive.slot(2, at: handover + 1), 2)
        XCTAssertGreaterThan(drive.pose(2, at: handover + 0.4).opacity, 0.4, "still there, fainter")
        XCTAssertEqual(drive.pose(2, at: handover + StageMotion.roadTrail).opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(StageCarry.heldUntil(carry, composition: .road) ?? 0, handover + StageMotion.roadTrail, accuracy: 1e-9)
    }

    /// Each letter has a depth of its own: the word stands turned to the
    /// road, its first letter ahead of its last, and its middle where the
    /// layout put it.
    func testLettersStandOnTheRoad() {
        let frame = RoadGeometry.Frame(stage: Self.stages[1])
        var spot = RoadSpot(frame: frame, across: -200, slots: [0], width: 300, yaw: 0.2, lean: 0, lift: 40)
        XCTAssertEqual(spot.anchor.x, -200, accuracy: 1e-6)
        XCTAssertEqual(spot.anchor.y, Double(frame.front - frame.stage.height / 2), accuracy: 1e-6)
        // Its right end is further down the road: smaller.
        XCTAssertLessThan(spot.shape(140, up: 40).a, spot.shape(-140, up: 40).a)
        spot.yaw = 0; spot.slots = [0.4, 0.2, 0]
        XCTAssertGreaterThan(spot.slot(at: -150, in: spot.slots), spot.slot(at: 150, in: spot.slots))
        spot.fromRight = true
        XCTAssertLessThan(spot.slot(at: -150, in: spot.slots), spot.slot(at: 150, in: spot.slots))
        // On the road itself it is where the road is.
        for slot in [0.0, 1, 2.5] {
            let bent = RoadGeometry.Frame(stage: Self.stages[1], time: 5), there = RoadSpot(frame: { var f = bent; f.roll = 0; return f }(), across: 0, slots: [slot], width: 100, yaw: 0, lean: 0, lift: 0).anchor
            let point = RoadGeometry.point(slot: slot, across: 0, in: bent)
            XCTAssertEqual(there.x + Double(bent.centre), Double(point.x), accuracy: 1e-6); XCTAssertEqual(there.y + Double(bent.stage.height / 2), Double(point.y), accuracy: 1e-6)
        }
    }

    /// A line with no word timing arrives as one, already laid back along the road.
    func testLineTimedLineIsLaidAlongTheRoad() {
        let words = ["no", "timing", "on", "this", "line", "yet"].map { Word(text: $0, start: 2, end: 4) }
        let (plan, _) = plan(words)
        XCTAssertTrue(plan.lineTimed)
        XCTAssertEqual(plan.lineSlots.first ?? 0, RoadGeometry.visibleSlots, accuracy: 1e-9)
        XCTAssertEqual(plan.lineSlots.last, 0)
        let settled = poses(words, at: 3)
        XCTAssertEqual(settled[5].slot, 0, accuracy: 0.1)
        XCTAssertGreaterThan(settled[4].slot, settled[5].slot)
    }

    /// Reduce Motion: a word is there or not; nothing rushes or streaks.
    func testReduceMotionSteps() {
        let words = StagePhrasesTests.even("we keep dreaming")
        let pose = drive(words, arrivedCount: 3).pose(1, at: words[2].start + 0.01)
        XCTAssertEqual(pose.slot, 1)
        XCTAssertEqual(pose.streak, 0)
        XCTAssertEqual(pose.opacity, 1, accuracy: 1e-9)
    }

    // MARK: The road

    /// The road streams on without a jump, faster for a lively song, and
    /// surges a little at each word and over each crest.
    func testTravelIsContinuousAndFollowsTheSong() {
        let onsets = [1.0, 1.4, 1.8, 4.0]
        let crests = [3.9]
        var last = RoadGeometry.travel(at: 0, energy: 0.5, onsets: onsets, crests: crests)
        for frame in 1...(6 * 240) {
            let now = RoadGeometry.travel(at: Double(frame) / 240, energy: 0.5, onsets: onsets, crests: crests)
            XCTAssertGreaterThan(now, last)
            XCTAssertLessThan(now - last, 0.05)
            last = now
        }
        XCTAssertGreaterThan(RoadGeometry.cruise(energy: 0.9), RoadGeometry.cruise(energy: 0.2))
        let plain = RoadGeometry.travel(at: 6, energy: 0.5, onsets: [], crests: [])
        XCTAssertEqual(last - plain, Double(onsets.count) * RoadGeometry.wordSurge + RoadGeometry.crestSurge,
                       accuracy: 1e-6)
    }

    /// The road's projection by distance is the words' by step: a dash at
    /// distance ratio^slot is where a word `slot` steps back has its foot.
    func testRoadAndWordsShareOneProjection() {
        for stage in Self.stages {
            let frame = RoadGeometry.Frame(stage: stage)
            let road = RoadProjection(frame: frame, bottom: stage.height * RoadLayer.reach)
            for slot in [0.0, 1, 2.5, 4] {
                let word = RoadGeometry.point(slot: slot, across: 0, in: frame)
                let dash = road.point(x: 0, z: pow(RoadGeometry.depthRatio, slot))
                XCTAssertEqual(word.y, dash.y, accuracy: 1e-6)
                XCTAssertEqual(word.x, dash.x, accuracy: 1e-6)
            }
            XCTAssertEqual(road.point(x: 0, z: road.nearest).y, stage.height * RoadLayer.reach, accuracy: 1e-6)
            XCTAssertEqual(road.light(z: road.nearest), 0, accuracy: 1e-6, "faded out at the screen's foot")
            XCTAssertLessThan(road.light(z: road.farthest), 0.05, "and into the distance")
            XCTAssertGreaterThan(road.light(z: 1.5), 0.9)
        }
    }

    /// Road is a stage layout of its own, with a name and a line of its own.
    func testRoadIsAStageLayout() {
        XCTAssertTrue(LyricComposition.road.fillsStage)
        XCTAssertTrue(LyricComposition.road.carriesStage)
        XCTAssertEqual(LyricComposition.road.title, "Road")
        XCTAssertEqual(WordArrival.automatic.resolved(for: .road), .fade)
    }

    /// The headlight streaks under a word are spaced out (owner, TB201: "can
    /// they be a bit more spaced out"): two to four beams, set in from the edges, at
    /// least the gap apart wherever the word is wide enough.
    func testStreaksAreSpacedOut() {
        let size: CGFloat = 60
        for width in stride(from: CGFloat(20), through: 600, by: 7) {
            let lanes = RoadTrails.lanes(width: width, size: size)
            XCTAssertTrue((2...4).contains(lanes.count), "\(lanes.count) streaks at \(width)")
            XCTAssertEqual(lanes.first ?? -1, width * 0.1, accuracy: 0.001)
            XCTAssertEqual(lanes.last ?? -1, width * 0.9, accuracy: 0.001)
            let gaps = zip(lanes.dropFirst(), lanes).map { $0 - $1 }
            if lanes.count > 2 {
                XCTAssertTrue(gaps.allSatisfy { $0 >= size * RoadTrails.gap - 0.001 }, "\(gaps) at \(width)")
            }
        }
        // A word three sizes wide: three beams, not six.
        XCTAssertEqual(RoadTrails.lanes(width: size * 3, size: size).count, 3)
    }
}
