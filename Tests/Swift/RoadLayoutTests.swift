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

    private func poses(_ words: [Word], at time: Double, exitStart: Double = .infinity) -> [StageLyricView.RoadPose] {
        let (plan, runs) = plan(words)
        return runs.indices.map {
            StageLyricView.roadPose($0, plan: plan, runs: runs, at: time, speed: 1, exitStart: exitStart)
        }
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
            XCTAssertEqual(onScreen / screen.height, 0.40, accuracy: 0.05)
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
            let size = StageLyricView.roadSize(.focal, unit: unit * 1.5)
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
    /// one each, in order; before its onset a word is not there.
    func testWordsStepBackAsTheNextLands() {
        let words = StagePhrasesTests.even("we keep dreaming under neon rain")
        let settled = poses(words, at: words[3].start + 0.55)
        XCTAssertEqual(settled[3].slot, 0, accuracy: 1e-6)
        XCTAssertEqual(settled[2].slot, 1, accuracy: 1e-6)
        XCTAssertEqual(settled[0].slot, 3, accuracy: 1e-6)
        XCTAssertEqual(settled[4].opacity, 0, "not yet sung")
        XCTAssertGreaterThan(settled[3].pool, 0.9, "its light pools at the front")
        XCTAssertEqual(settled[3].streak, 0, accuracy: 1e-6, "no streak once landed")
        // Mid-rush: below the front line, with its streak, pushing the rest back.
        let rushing = poses(words, at: words[4].start + 0.05)
        XCTAssertLessThan(rushing[4].slot, 0)
        XCTAssertGreaterThan(rushing[4].streak, 0.2)
        XCTAssertGreaterThan(rushing[3].slot, 0)
        XCTAssertLessThan(rushing[3].slot, 1)
    }

    /// Every word moves smoothly: nothing jumps between two frames, at an
    /// onset or anywhere else, on the long line with its quick run.
    func testNoWordJumpsBetweenFrames() {
        let words = StagePhrasesTests.mixed
        let start = words[0].start - 0.2, end = (words.last?.end ?? 0) + 1
        var last = poses(words, at: start)
        for frame in 1...Int((end - start) * 120) {
            let now = poses(words, at: start + Double(frame) / 120)
            for (a, b) in zip(last, now) where a.opacity > 0.01 && b.opacity > 0.01 {
                XCTAssertLessThan(abs(a.slot - b.slot), 0.12, "at \(start + Double(frame) / 120)")
            }
            last = now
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

    /// A held word creeps towards the viewer while it is sung, and lets go
    /// as the next word lands.
    func testHeldWordCreepsForwardThenLetsGo() {
        let words = StagePhrasesTests.mixed
        let (plan, _) = plan(words)
        let held = try? XCTUnwrap(plan.held.firstIndex { $0 > 0 })
        guard let held else { return XCTFail("the long line has a held word") }
        let late = poses(words, at: words[held].end - 0.05)[held]
        XCTAssertLessThan(late.slot, -RoadGeometry.heldCreep * 0.8)
        // Once the words after it have landed, it is a whole number of steps back.
        let after = poses(words, at: (words.last?.end ?? 0) + 1)[held]
        XCTAssertEqual(after.slot, Double(words.count - 1 - held), accuracy: 1e-5)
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

    /// Inside a run the next line's first word pushes the line a step back
    /// as it lands, never onto it, and the line has crested away by the
    /// time the stage stops holding it.
    func testNextLinePushesTheLineBackThenItCrests() {
        let words = StagePhrasesTests.even("hold me close")
        let (plan, runs) = plan(words)
        let nextOnset = (words.last?.end ?? 0) + 0.4
        let hand = StageCarry.Hand(boundary: .init(lastOnset: words[2].start, nextOnset: nextOnset),
                                   laterStart: nextOnset - 0.3)
        let handover = StageMotion.roadHandover(hand)
        XCTAssertEqual(handover, nextOnset - StageMotion.lead, accuracy: 1e-9)
        func pose(_ time: Double) -> StageLyricView.RoadPose {
            StageLyricView.roadPose(2, plan: plan, runs: runs, at: time, speed: 1, exitStart: .infinity, handover: handover)
        }
        XCTAssertEqual(pose(handover).slot, 0, accuracy: 1e-6)
        // As the new word lands (its rush is never slower than this), the
        // old one is at least a step back: the two never share the front.
        XCTAssertGreaterThan(pose(handover + RoadGeometry.rush).slot, 1)
        XCTAssertGreaterThan(pose(handover + 0.1).slot, 0.5)
        XCTAssertEqual(pose(handover + StageMotion.roadHandoverSpan).opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(StageCarry.heldUntil(StageCarry(seed: 0, wordsBefore: 0, incoming: nil, outgoing: hand),
                                            composition: .road) ?? 0,
                       handover + StageMotion.roadHandoverSpan, accuracy: 1e-9)
    }

    /// A line with no word timing arrives as one, already laid back along the road.
    func testLineTimedLineIsLaidAlongTheRoad() {
        let words = ["no", "timing", "on", "this", "line", "yet"].map { Word(text: $0, start: 2, end: 4) }
        let (plan, _) = plan(words)
        XCTAssertTrue(plan.lineTimed)
        XCTAssertEqual(plan.lineSlots.first ?? 0, RoadGeometry.visibleSlots, accuracy: 1e-9)
        XCTAssertEqual(plan.lineSlots.last, 0)
        let settled = poses(words, at: 3)
        XCTAssertEqual(settled[5].slot, 0, accuracy: 1e-6)
        XCTAssertGreaterThan(settled[4].slot, settled[5].slot)
    }

    /// Reduce Motion: a word is there or not; nothing rushes or streaks.
    func testReduceMotionSteps() {
        let words = StagePhrasesTests.even("we keep dreaming")
        let (plan, runs) = plan(words)
        let pose = StageLyricView.roadPose(1, plan: plan, runs: runs, at: words[2].start + 0.01, speed: 1,
                                           exitStart: .infinity, arrivedCount: 3)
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
        XCTAssertEqual(RoadGeometry.crestLift(at: 2, crests: crests), 0)
        XCTAssertGreaterThan(RoadGeometry.crestLift(at: 3.9 + RoadGeometry.crestTime * 0.8, crests: crests), 0.02)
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
            let lanes = RoadWordLight.lanes(width: width, size: size)
            XCTAssertTrue((2...4).contains(lanes.count), "\(lanes.count) streaks at \(width)")
            XCTAssertEqual(lanes.first ?? -1, width * 0.1, accuracy: 0.001)
            XCTAssertEqual(lanes.last ?? -1, width * 0.9, accuracy: 0.001)
            let gaps = zip(lanes.dropFirst(), lanes).map { $0 - $1 }
            if lanes.count > 2 {
                XCTAssertTrue(gaps.allSatisfy { $0 >= size * RoadWordLight.streakGap - 0.001 }, "\(gaps) at \(width)")
            }
        }
        // A word three sizes wide: three beams, not six.
        XCTAssertEqual(RoadWordLight.lanes(width: size * 3, size: size).count, 3)
    }
}
