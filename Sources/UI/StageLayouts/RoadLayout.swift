import SwiftUI

// Road: one of the stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift, StageType.swift and StageReveal.swift.
//
// The lyrics drive down a road that runs into the screen. Each word comes up
// from under the camera lying on the road, as a marking is painted on one,
// and is sung by standing up at the front, its first letters ahead of its
// last, a touch past upright and back; the words before it are pushed back
// along the road, shrinking towards the horizon. The road is a real one:
// it bends and climbs all the while, so the words far down it swing round the
// bend, each stands a little turned to the road, like a sign beside it, and
// nothing on it ever quite stops. A held word creeps towards the viewer. From
// line to line it is one road (`StageCarry`): the line before goes on back
// down it as the next is sung. (Refined 25 Dec 2026; the idea is of 5 Dec.)
//
// The road itself (dashes, star streaks) is not drawn per line: it is one
// layer under the whole stage (`RoadLayer`). Both read the same projection
// (`RoadGeometry`). Every move is a pure function of playback time.

/// One word on the road, for `StageLetterRenderer` and `RoadWhole`.
struct RoadSpot: Equatable {
    var frame: RoadGeometry.Frame
    /// The word's middle from the road's at the front, in points.
    var across: Double
    /// How far down the road the word is, in word steps: along its letters
    /// as they are read, its first one ahead of its last.
    var slots: [Double]
    /// The same a moment before, and before that: what the shutter saw.
    var blur: [[Double]] = []
    /// The word's width at the front, and whether it reads from the right.
    var width: Double
    var fromRight = false
    /// Turned to the road, and laid back on it (radians: a quarter turn is
    /// flat); its top over its feet as it speeds up and brakes.
    var yaw: Double, pitch: Double = 0, lean: Double
    /// What is drawn hangs this far under the word's foot, and how high a
    /// letter's own middle is over its line.
    var under: Double = 0, lift: Double

    func slot(at dx: Double, in slots: [Double]) -> Double {
        guard slots.count > 1 else { return slots.first ?? 0 }
        let share: Double = min(1, max(0, dx / max(1, width) + 0.5)), along: Double = (fromRight ? 1 - share : share) * Double(slots.count - 1)
        let index = min(slots.count - 2, Int(along)), part: Double = along - Double(index)
        return slots[index] * (1 - part) + slots[index + 1] * part
    }

    /// Where a point `dx` right of the word's middle and `up` over its line
    /// goes, from the middle of the stage.
    func project(_ dx: Double, up: Double, in slots: [Double]? = nil) -> CGPoint {
        let tall: Double = (up - under) * cos(pitch), deep: Double = (up - under) * sin(pitch)
        let z: Double = pow(RoadGeometry.depthRatio, slot(at: dx, in: slots ?? self.slots)) + (dx * sin(yaw) + deep + tall * lean) / frame.eye
        let k: Double = 1 / max(0.22, z)
        let x: Double = (across + dx * cos(yaw)) * k + Double(frame.bend) * (1 - k)
        let y: Double = Double(frame.front - frame.horizon) * (k - 1) - tall * k
        // The camera leans into the bend.
        let turn = frame.roll
        return CGPoint(x: x * cos(turn) - y * sin(turn), y: x * sin(turn) + y * cos(turn) + Double(frame.front - frame.stage.height / 2))
    }

    /// Where the word itself stands: its middle, on its line.
    var anchor: CGPoint { project(0, up: 0) }

    /// The shape of what is at a point, as a transform of its own axes.
    func shape(_ dx: Double, up: Double, in slots: [Double]? = nil) -> CGAffineTransform {
        let d = 4.0, o = project(dx, up: up, in: slots), aside = project(dx + d, up: up, in: slots), over = project(dx, up: up + d, in: slots)
        return CGAffineTransform(a: (aside.x - o.x) / d, b: (aside.y - o.y) / d, c: (o.x - over.x) / d, d: (o.y - over.y) / d, tx: 0, ty: 0)
    }
}

/// Its entrance, while it makes one.
private struct RoadEntrance: ViewModifier {
    let shown: StageLyricView.WordShown
    func body(content: Content) -> some View {
        if shown.letters != nil || shown.pose != nil { content.stageEntrance(shown) } else { content.opacity(shown.opacity) }
    }
}

private struct RoadShadow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.lyricShadow(0.3, radius: 8, y: 3) } else { content } }
}

/// A word on a tile, in an action, or before macOS 15: set down as one.
struct RoadWhole: ViewModifier {
    let spot: RoadSpot?
    /// The baseline from the view's top.
    let baseline: CGFloat

    private struct Stand: GeometryEffect {
        let shape: CGAffineTransform, baseline: CGFloat
        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(translationX: -size.width / 2, y: -baseline).concatenating(shape)
                .concatenating(CGAffineTransform(translationX: size.width / 2, y: baseline)))
        }
    }

    func body(content: Content) -> some View {
        if let spot { content.modifier(Stand(shape: spot.shape(0, up: spot.lift), baseline: baseline)) } else { content }
    }
}

extension StageMotion {
    /// A word sets off up the road this far ahead of being sung.
    static let roadLead = 0.17
    /// How long a line goes on back down the road once the next has begun.
    static let roadTrail = 2.4
}

extension StageLyricView {
    /// Road leaves Reduce Motion to the shared dissolve between steps
    /// (`StageLyricView.reducedDissolve`): under it nothing rushes or slides.
    static let roadOwnsReduceMotion = false

    /// Road's entry point, called by the dispatcher (`StageLyricView.layout`).
    func roadBody(runs: [StageRun], shown: [StageRun]) -> some View {
        let plan = Self.roadPlan(runs), identity = LyricFontIdentity(settings: settings)
        let frame = RoadGeometry.Frame(stage: stageSize, time: reduceMotion ? nil : time)
        let lane = RoadGeometry.lane(for: roadLinePart), tint = RoadGeometry.duetTint(roadLinePart)
        var mode = wordByWord(runs)
        // (A road has no room for the whole line to wait on: the next word does.)
        if !mode.reveals, !plan.lineTimed { mode = WordByWord(reveals: true, previews: true, chosen: mode.chosen) }
        let boxes = runs.map { box($0, face: identity) }, reads = runs.contains { Self.reading(of: $0, in: readings) != nil }
        let widest = RoadGeometry.widest(in: frame), tallest = stageSize.height * RoadGeometry.tallest
        let sizes: [CGFloat] = runs.map { run in min(Self.roadSize(plan.roles[run.id], unit: unit), tallest * (tiled(run) ? 0.8 : 1), widest / max(0.1, boxes[run.id].advance / 100)) }
        let widths: [Double] = runs.indices.map { Double(boxes[$0].advance / 100 * sizes[$0]) }
        let drive = RoadDrive(plan: plan, runs: runs, speed: lineSpeed, exitStart: exitStart, carry: carry, previews: mode.previews,
                              stands: mode.chosen && !mode.previews, waits: widths.map { RoadGeometry.waitingSlot(width: $0, in: frame) },
                              arrivedCount: reduceMotion ? shown.count : nil)
        let poses = runs.indices.map { drive.pose($0, at: time) }
        let near = runs.indices.filter { poses[$0].opacity > 0.004 }
        let middle = CGPoint(x: stageSize.width / 2, y: stageSize.height / 2)
        return ZStack {
            RoadTrails(trails: near.flatMap { trails($0, drive: drive, pose: poses[$0], frame: frame, width: widths[$0], size: sizes[$0], lane: lane, plan: plan, runs: runs, tint: tint) },
                       stage: stageSize)
            StagePins(pins: near.flatMap { _ in [StagePins.Pin](repeating: StagePins.Pin(x: middle.x, y: middle.y), count: reads ? 2 : 1) }) {
                ForEach(near, id: \.self) { index in
                    let run = runs[index], size = sizes[index], letters = drawsLetters(run), pose = poses[index]
                    let word = mode.reveals && (mode.previews || mode.chosen) ? wordShown(index, of: runs, mode: mode, waiting: 1, size: size, lifts: false) : WordShown(waiting: 1)
                    let spot = roadSpot(index, drive: drive, at: time, frame: frame, width: widths[index], size: size, lane: lane, plan: plan, runs: runs)
                    let under = Self.under(spot, by: Double(Self.stageReadingSlot(size) + size * 0.12), size: size)
                    stageWord(run, of: runs.count, size: size, waiting: word.waiting, tint: tint, letters: letters ? .road(spot) : nil)
                        .wordAction(accent(run), start: run.start, end: run.end, time: time, size: size, glow: sample(run, of: runs.count).glow)
                        .environment(\.lyricActionOnCard, tiled(run))
                        .modifier(RoadEntrance(shown: word))
                        .modifier(RoadWhole(spot: letters ? nil : spot, baseline: boxes[index].ascent / 100 * size))
                        // (Too small to need one, down the road.)
                        .modifier(RoadShadow(on: pose.slot < 2.4))
                        .opacity(pose.opacity)
                        .offset(x: spot.anchor.x, y: spot.anchor.y)
                        .zIndex(-pose.slot)
                    if reads { ZStack {
                        Color.clear.frame(width: 1, height: 1)
                        let alone = LivelyGlyphHook.lettersCanMove && !reduceMotion
                        stageReading(run, of: runs.count, size: size, maxWidth: max(size, CGFloat(widths[index])), waiting: word.waiting, letters: alone ? .road(under) : nil)
                            .modifier(RoadWhole(spot: alone ? nil : under, baseline: size * 0.34))
                    }
                    // (Down the road it would lie across the next word.)
                    .opacity(pose.opacity * word.opacity * word.reading * (1 - Easing.smoothstep((pose.slot - 0.25) / 0.5)))
                    .offset(x: under.anchor.x, y: under.anchor.y)
                    .zIndex(-pose.slot) }
                }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
    }

    /// Where a word stands on this frame, letter by letter.
    private func roadSpot(_ index: Int, drive: RoadDrive, at time: Double, frame: RoadGeometry.Frame, width: Double, size: CGFloat,
                          lane: Double, plan: RoadPlan, runs: [StageRun]) -> RoadSpot {
        let place = RoadGeometry.across(lane: lane, lateral: plan.lateral[index]) * Double(frame.halfRoad)
        let across = Double(RoadGeometry.inward(place, width: CGFloat(width), in: frame))
        // Its last letter follows its first by this much.
        let lag = drive.arrivedCount == nil && !plan.lineTimed ? min(0.10, 0.016 * Double(runs[index].text.count)) : 0
        let slots: [Double] = lag > 0 ? (0..<4).map { drive.slot(index, at: time - lag * Double($0) / 3) } : [drive.slot(index, at: time)]
        let speed = drive.arrivedCount == nil ? (slots[0] - drive.slot(index, at: time - 0.016)) / 0.016 : 0
        var blur: [[Double]] = []
        if speed > 1.6, slots[0] < 0.2 {
            // A rushing word is seen over a sixtieth of a second, not at one point of it.
            for step in 1...7 { blur.append(slots.indices.map { drive.slot(index, at: time - lag * Double($0) / 3 - Double(step) * 0.0022) }) }
        }
        let halfRoad = Double(frame.halfRoad)
        return RoadSpot(frame: frame, across: across, slots: slots, blur: blur, width: width,
                        fromRight: LyricScript.isRightToLeft(runs[index].text),
                        yaw: -0.42 * across / halfRoad + 0.16 * Double(frame.bend) / halfRoad,
                        pitch: drive.pitch(index, at: time), lean: max(-0.6, min(0.6, -speed * 0.1)), lift: Double(size) * 0.35)
    }

    private static func under(_ spot: RoadSpot, by drop: Double, size: CGFloat) -> RoadSpot {
        var below = spot
        below.under += drop; below.lift = Double(size) * 0.1
        return below
    }

    /// The light its feet draw down the road while a word rushes in.
    private func trails(_ index: Int, drive: RoadDrive, pose: RoadPose, frame: RoadGeometry.Frame, width: Double, size: CGFloat,
                        lane: Double, plan: RoadPlan, runs: [StageRun], tint: Color?) -> [RoadTrails.Trail] {
        guard pose.streak > 0.02 else { return [] }
        let colour = tint ?? sample(runs[index], of: runs.count).sung
        let steps: [RoadSpot] = (0..<6).map { roadSpot(index, drive: drive, at: time - Double($0) * 0.02, frame: frame, width: width, size: size, lane: lane, plan: plan, runs: runs) }
        return RoadTrails.lanes(width: CGFloat(width), size: size).enumerated().map { at, x in
            let long = 3 + Int(3 * RoadGeometry.hash(UInt64(index + 7), at))
            return RoadTrails.Trail(points: steps.prefix(long).map { $0.project(Double(x) - width / 2, up: 0) }, colour: colour.opacity(0.75 * pose.streak), width: size * 0.018)
        }
    }

    // MARK: Sizes

    /// A Road word's size at the front, by its role: size carries the hierarchy.
    static func roadSize(_ role: TorqueRole, unit: CGFloat) -> CGFloat {
        switch role {
        case .focal: return unit * 2.5
        case .content: return unit * 2.1
        case .function: return unit * 1.55
        }
    }

    // MARK: Motion (pure functions of time)

    /// Where a word is on the road and how it looks there.
    struct RoadPose: Equatable {
        /// Depth along the road, in word steps: 0 at the front, 1 a step
        /// back, negative nearer than the front (rushing in, or waiting).
        var slot: Double = 0
        var opacity: Double = 1
        /// The light behind a word rushing in, 0...1.
        var streak: Double = 0
    }

    /// A line's drive: where each of its words is at any time. Every word
    /// arrives on its own clock and is pushed one step back by each later
    /// word, on that word's clock, so the road moves as one; the pushes are
    /// added up, so a quick line runs on without a stop. Under Reduce Motion
    /// (`arrivedCount`) the arrivals are steps, and the shared dissolve
    /// cross-fades them.
    struct RoadDrive {
        let plan: RoadPlan, runs: [StageRun], speed: Double, exitStart: Double
        /// When the next line begins, and its words' own arrivals.
        let handover: Double?, after: [Double]
        /// The next word waits ahead of the front, at `waits`; a word with an
        /// entrance of its own stands at the front from the start.
        let previews: Bool, stands: Bool, waits: [Double]
        let arrivedCount: Int?
        let clocks: [Double]
        /// When each word comes up to where it waits.
        private let comes: [Double]

        init(plan: RoadPlan, runs: [StageRun], speed: Double, exitStart: Double, carry: StageCarry? = nil, previews: Bool = false,
             stands: Bool = false, waits: [Double] = [], arrivedCount: Int? = nil) {
            self.plan = plan; self.runs = runs; self.speed = speed; self.exitStart = exitStart
            self.previews = previews && !plan.lineTimed; self.stands = stands; self.waits = waits; self.arrivedCount = arrivedCount
            // (A line's first word sets off with the line, which is not on the stage before.)
            let first = carry?.incoming == nil ? StageMotion.lead : StageMotion.roadLead
            clocks = plan.clocks.enumerated().map { $1 - ($0 == 0 ? first : StageMotion.roadLead) }
            comes = plan.clocks.indices.map { $0 == 0 ? (carry?.incoming?.boundary.lastOnset ?? plan.clocks[0] - 60) : plan.clocks[$0 - 1] - StageMotion.roadLead }
            handover = carry?.outgoing.map(StageMotion.roadHandover)
            let next = (carry?.outgoing?.words ?? []).map(\.start).dropFirst()
            after = next.map { $0 - StageMotion.roadLead }
        }

        private func arrival(_ index: Int, at time: Double) -> Double {
            if let arrivedCount { return index < arrivedCount ? 1 : 0 }
            return RoadGeometry.arrival(time - clocks[index], speed: speed)
        }

        /// How far down the road word `id` is, in steps.
        func slot(_ id: Int, at time: Double) -> Double {
            let own = arrival(id, at: time)
            var slot = 0.0
            if arrivedCount == nil, !stands {
                var from = RoadGeometry.arrivalSlot
                if previews, waits.indices.contains(id) { from += (waits[id] - from) * RoadGeometry.arrival(time - comes[id], speed: speed) }
                slot = from * (1 - own)
            }
            if plan.lineTimed {
                // No word timing: the line arrives as one, already laid along the road.
                slot += plan.lineSlots.indices.contains(id) ? plan.lineSlots[id] : 0
            } else {
                for later in (id + 1)..<max(id + 1, runs.count) { slot += arrival(later, at: time) }
            }
            guard arrivedCount == nil else { return slot }
            // A held word creeps towards the viewer while it is held.
            if plan.held[id] > 0 { slot -= RoadGeometry.heldCreep * StageCurve.hold(runs[id], at: time) }
            if let handover, time > handover {
                // The next line's words push this one on, a gap ahead of them.
                slot += (1 + RoadGeometry.lineGap) * RoadGeometry.arrival(time - handover, speed: speed)
                for start in after { slot += RoadGeometry.arrival(time - start, speed: speed) }
            } else if handover == nil {
                // Nothing follows: it runs away over the crest.
                let crest = RoadGeometry.crest(at: time, exitStart: exitStart)
                slot += RoadGeometry.crestRun * crest * crest
            }
            return slot
        }

        /// How far back word `id` lies on the road (radians): flat until it
        /// is its turn, then up on its feet, a touch past upright and back.
        func pitch(_ id: Int, at time: Double) -> Double {
            guard arrivedCount == nil, !stands else { return 0 }
            return RoadGeometry.flat * (1 - StageCurve.settle(time - clocks[id] - 0.02, RoadGeometry.pace * min(3, max(1, speed)).squareRoot(), damping: 0.62))
        }

        func pose(_ id: Int, at time: Double) -> RoadPose {
            guard runs.indices.contains(id), clocks.indices.contains(id) else { return RoadPose(opacity: 0) }
            let slot = slot(id, at: time)
            var pose = RoadPose(slot: slot, opacity: RoadGeometry.fog(slot: slot))
            guard arrivedCount == nil else {
                pose.opacity = id < (arrivedCount ?? 0) ? pose.opacity * (1 - Easing.smoothstep((time - exitStart) / WallpaperMotion.reducedDissolve)) : 0
                return pose
            }
            let age = time - clocks[id]
            // (Waiting, or with an entrance of its own, `wordShown` says how strongly.)
            if previews { pose.opacity *= Easing.smoothstep((time - comes[id]) / 0.25) }
            else if !stands { pose.opacity *= Easing.smoothstep(age / 0.1) }
            if let handover {
                let gone = time - handover
                pose.opacity *= (1 - 0.5 * Easing.smoothstep(gone / 0.5)) * (1 - Easing.smoothstep((gone - StageMotion.roadTrail + 0.7) / 0.7))
            } else {
                pose.opacity *= 1 - RoadGeometry.crest(at: time, exitStart: exitStart)
            }
            if !stands, age > 0 { pose.streak = Easing.smoothstep(age / 0.06) * (1 - Easing.smoothstep((age - 0.1) / 0.22)) }
            return pose
        }
    }

    // MARK: The plan (per line, cached)

    struct RoadPlan: Equatable {
        /// By run id: its role (size), when it starts to arrive (a quick run
        /// arrives on its own onsets: unlike Torque it is not grouped), and
        /// how long a held word is sung (0 for the rest).
        var roles: [TorqueRole]
        var clocks: [Double]
        var held: [Double]
        var lineTimed: Bool
        /// A line-timed line's words laid along the road at once (by run id).
        var lineSlots: [Double]
        /// Where each word lands across the road, in half road widths
        /// (`RoadGeometry.lateral`): words never queue in one column.
        var lateral: [Double] = []

        static let empty = RoadPlan(roles: [], clocks: [], held: [], lineTimed: false, lineSlots: [])
    }

    private struct RoadKey: Hashable {
        var texts: [String]
        var starts: [Double]
        var ends: [Double]
    }

    private final class RoadCache: @unchecked Sendable {
        let lock = NSLock()
        var plans: [RoadKey: RoadPlan] = [:]
    }

    private static let roadCache = RoadCache()

    static func roadPlan(_ runs: [StageRun]) -> RoadPlan {
        let key = RoadKey(texts: runs.map(\.text), starts: runs.map(\.start), ends: runs.map(\.end))
        roadCache.lock.lock()
        if let hit = roadCache.plans[key] { roadCache.lock.unlock(); return hit }
        roadCache.lock.unlock()
        let plan = makeRoadPlan(runs, phrasing: StagePhrases.phrasing(runs))
        roadCache.lock.lock()
        if roadCache.plans.count >= 64 { roadCache.plans.removeAll(keepingCapacity: true) }
        roadCache.plans[key] = plan
        roadCache.lock.unlock()
        return plan
    }

    static func makeRoadPlan(_ runs: [StageRun], phrasing: StagePhrasing) -> RoadPlan {
        guard !runs.isEmpty, phrasing.words.count == runs.count else { return .empty }
        let infos = phrasing.words
        let roles: [TorqueRole] = infos.map { info in
            if info.isFocal { return .focal }
            return info.isFunction ? .function : .content
        }
        let held = infos.map { $0.isHeld ? $0.duration : 0 }
        let count = runs.count
        // Read from the back of the road to the front, packed into the
        // visible stretch of road.
        let step = count > 1 ? min(1, RoadGeometry.visibleSlots / Double(count - 1)) : 0
        let lineSlots = runs.indices.map { Double(count - 1 - $0) * step }
        let seed = UInt64(truncatingIfNeeded: Int((runs[0].start * 1000).rounded()))
        let lateral = RoadGeometry.lateral(roles: roles, seed: seed)
        return RoadPlan(roles: roles, clocks: runs.map(\.start), held: held, lineTimed: phrasing.lineTimed,
                        lineSlots: lineSlots, lateral: lateral)
    }
}

// MARK: - The projection both layers share

/// The road's projection, in the stage's own coordinates (origin at the
/// stage's top-left, y down). A word step back along the road (`slot` + 1)
/// is `depthRatio` times as far away, so it is drawn that much smaller and
/// that much nearer the horizon: y = horizon + (front - horizon) / ratio^slot.
/// The road layer uses the same projection by distance (`z`, 1 at the front
/// line), so its dashes and the words move along one road.
enum RoadGeometry {
    struct Frame: Equatable {
        var stage: CGSize
        /// The horizon (the vanishing point's height) and the front line,
        /// where a word lands (its foot), as y in the stage.
        var horizon: CGFloat
        var front: CGFloat
        var centre: CGFloat
        /// Half the road's width at the front line.
        var halfRoad: CGFloat
        /// How far the bend has carried the vanishing point to one side, and
        /// how the camera leans into it (radians).
        var bend: CGFloat = 0
        var roll: Double = 0
        /// How far off the eye is, for what has a depth of its own.
        var eye: Double { Double(stage.width) * 0.7 }

        /// The road at `time`; nil: straight and level.
        init(stage: CGSize, time: Double? = nil) {
            self.stage = stage
            let course = time.map(RoadGeometry.course) ?? (bend: 0, climb: 0)
            horizon = stage.height * (RoadGeometry.horizonShare + CGFloat(course.climb))
            front = stage.height * RoadGeometry.frontShare
            centre = stage.width / 2
            halfRoad = stage.width * RoadGeometry.halfRoadShare
            bend = halfRoad * CGFloat(course.bend)
            roll = course.bend * -0.026
        }

        var vanishingPoint: CGPoint { CGPoint(x: centre + bend, y: horizon) }
    }

    /// The horizon at 28 % of the stage's height, above the middle of the
    /// screen, and the front line at 87 %: enough road between them
    /// for each word to stand clear of the one behind it at the largest size.
    static let horizonShare: CGFloat = 0.28
    static let frontShare: CGFloat = 0.87
    static let halfRoadShare: CGFloat = 0.46
    /// How much further away each step back is.
    static let depthRatio = 1.95
    /// Where a word starts its rush: this many steps in front of the front
    /// line, below the stage.
    static let arrivalSlot = -1.5
    /// How quickly a word rushes in and brakes (`StageCurve.settle`).
    static let pace = 12.0, brake = 0.72
    /// How long a rush takes at an ordinary pace (s), all but its last drift.
    static let rush = 0.5
    /// The share of each step that is left to a slow drift after it, and how
    /// long that lasts (s): the road never quite stops.
    static let drift = 0.1, driftTime = 2.4
    /// The empty road between a line and the next, in steps.
    static let lineGap = 0.45
    /// How far a held word creeps towards the viewer, in steps.
    static let heldCreep = 0.16
    /// How far a line runs on over the crest as it leaves, in steps.
    static let crestRun = 2.6
    /// The crest's length (s).
    static let crestTime = 0.55
    /// Steps of road a word stays visible on: fully to `clearSlots`, gone by `visibleSlots`.
    static let clearSlots = 3.4
    static let visibleSlots = 4.8
    /// How far a word's box reaches below its baseline, as a share of its size.
    static let descent: CGFloat = 0.24
    /// The largest type, as a share of the stage's height: under it a word
    /// stands clear of the one behind.
    static let tallest: CGFloat = 0.30
    /// How far back a word lies on the road before it is sung.
    static let flat = 86.0 * .pi / 180
    /// Lanes for a duet, as a share of the road's half width.
    static let laneShare = 0.5

    /// How much smaller a word `slot` steps back is drawn than at the front.
    static func scale(slot: Double) -> Double { pow(depthRatio, -slot) }

    /// The foot of a word `slot` steps back, `across` half road widths
    /// from the middle (negative to the left).
    static func point(slot: Double, across: Double, in frame: Frame) -> CGPoint {
        let k = CGFloat(scale(slot: slot))
        return CGPoint(x: frame.centre + CGFloat(across) * frame.halfRoad * k + frame.bend * (1 - k),
                       y: frame.horizon + (frame.front - frame.horizon) * k)
    }

    /// The road's own shape: how far it bends (the vanishing point's place,
    /// in half road widths) and climbs (in stage heights), slowly and never
    /// twice the same.
    static func course(at time: Double) -> (bend: Double, climb: Double) {
        (bend: 0.40 * sin(time * 0.37 + 1.1) + 0.18 * sin(time * 0.83 + 0.3), climb: 0.026 * sin(time * 0.29 + 0.4) + 0.014 * sin(time * 0.67))
    }

    /// A word's rush, 0...1, `age` seconds after it sets off: up the road
    /// fast, braking a touch past its place and rocking back, then drifting
    /// on the last of the way as the road goes on under it.
    static func arrival(_ age: Double, speed: Double = 1) -> Double {
        guard age > 0 else { return 0 }
        let left = 1 - min(1, age / driftTime)
        return (1 - drift) * StageCurve.settle(age, pace * min(3, max(1, speed)).squareRoot(), damping: brake) + drift * (1 - left * left * left)
    }

    /// Where the next word waits: nearer than the front, as far as there is
    /// room for its width on the screen.
    static func waitingSlot(width: Double, in frame: Frame) -> Double {
        let room = Double(frame.stage.width) * 1.12 / max(1, width)
        return -min(0.5, max(0.3, log(room) / log(depthRatio)))
    }

    /// How visible a word `slot` steps back is: fading into the distance.
    static func fog(slot: Double) -> Double {
        1 - Easing.smoothstep((slot - clearSlots) / (visibleSlots - clearSlots))
    }

    /// How far the line has gone over the crest, 0...1: an in-ease from its exit start.
    static func crest(at time: Double, exitStart: Double) -> Double {
        guard exitStart.isFinite else { return 0 }
        return Easing.smoothstep((time - exitStart) / crestTime)
    }

    /// Where a word lands across the road: its own place (`lateral`), kept
    /// to its duet part's side.
    static func across(lane: Double, lateral: Double) -> Double {
        lane == 0 ? lateral : lane * laneShare + lateral * duetSpread
    }

    /// A duet part's words vary less, staying on their side.
    static let duetSpread = 0.35

    /// The widest a word may be at the front.
    static func widest(in frame: Frame) -> CGFloat { frame.stage.width * 0.86 }

    /// How far from the middle a word drawn `width` wide stands, for one
    /// that lands `side` points off it: kept in from the stage's edges.
    static func inward(_ side: Double, width: CGFloat, in frame: Frame) -> CGFloat {
        let room = max(0, frame.stage.width * 0.47 - width / 2)
        return min(room, max(-room, CGFloat(side)))
    }

    /// Each word's place across the road, in half road widths: a zig-zag of
    /// varied reach, so neighbouring words land apart (mostly on opposite
    /// sides, now and then twice on one side), little words near the middle.
    /// Steady for a line (from `seed`), so a seek lands on the same picture.
    static func lateral(roles: [StageLyricView.TorqueRole], seed: UInt64) -> [Double] {
        var side: Double = hash(seed, 0) < 0.5 ? -1 : 1
        return roles.indices.map { index in
            if index > 0, hash(seed, index * 3 + 1) > 0.22 { side = -side }
            let reach = lateralReach.lowerBound
                + (lateralReach.upperBound - lateralReach.lowerBound) * hash(seed, index * 3 + 2)
            return side * reach * (roles[index] == .function ? 0.55 : 1)
        }
    }

    /// How far a word lands from the middle, in half road widths.
    static let lateralReach = 0.1...0.5

    /// A steady random number, 0..<1.
    static func hash(_ seed: UInt64, _ salt: Int) -> Double {
        var value = seed &* 0x9E3779B97F4A7C15 &+ UInt64(truncatingIfNeeded: salt) &* 0xBF58476D1CE4E5B9
        value ^= value >> 31
        value = value &* 0x94D049BB133111EB
        value ^= value >> 29
        return Double(value % 10_000) / 10_000
    }

    /// A duet's lanes: the main singer left, the second right, both centred.
    /// A line with no part (no duet in the song) is centred.
    static func lane(for part: LyricsFetcher.Line.Part?) -> Double {
        switch part {
        case .main: return -1
        case .duet: return 1
        case .both, nil: return 0
        }
    }

    /// The second singer's colour: a soft peach, told apart by colour only.
    static func duetTint(_ part: LyricsFetcher.Line.Part?) -> Color? {
        part == .duet ? Color(.sRGB, red: 1.0, green: 0.80, blue: 0.70, opacity: 1) : nil
    }

    // MARK: The road's motion

    /// How far the road has streamed past by `time`, in road units (a dash
    /// and its gap is one): a steady drive whose speed follows the song's
    /// energy, plus a short surge at every sung word and a longer one over
    /// each crest. A pure function of time, so a seek or a dropped frame
    /// never jumps it.
    static func travel(at time: Double, energy: Double, onsets: [Double], crests: [Double]) -> Double {
        var distance = cruise(energy: energy) * time
        for onset in onsets where time > onset {
            distance += wordSurge * Easing.smoothstep((time - onset) / 0.32)
        }
        for crest in crests where time > crest {
            distance += crestSurge * Easing.smoothstep((time - crest) / crestTime)
        }
        return distance
    }

    /// Road units a second at a steady drive: calm songs cruise, lively ones race.
    static func cruise(energy: Double) -> Double { 1.1 + 1.6 * min(1, max(0, energy)) }
    static let wordSurge = 0.22
    static let crestSurge = 0.9
}

/// The light under the words rushing in: thin lines their feet draw down the
/// road they have come up, each along its own way.
struct RoadTrails: View {
    struct Trail: Equatable {
        /// From the foot back, from the middle of the stage.
        var points: [CGPoint]
        var colour: Color
        var width: CGFloat
    }
    let trails: [Trail]
    let stage: CGSize

    var body: some View {
        if !trails.isEmpty {
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for trail in trails {
                    guard let foot = trail.points.first, let end = trail.points.last, foot != end else { continue }
                    var path = Path()
                    path.addLines(trail.points)
                    context.stroke(path, with: .linearGradient(Gradient(colors: [trail.colour, trail.colour.opacity(0)]), startPoint: foot, endPoint: end),
                                   style: StrokeStyle(lineWidth: max(1, trail.width), lineCap: .round, lineJoin: .round))
                }
            }
            // (Down to the foot of the screen, past the stage.)
            .frame(width: stage.width * 1.3, height: stage.height * 1.5)
            .frame(width: stage.width, height: stage.height)
            .allowsHitTesting(false)
        }
    }

    /// Nearest two lines may be, in word sizes: about two letters apart.
    static let gap: CGFloat = 0.9

    /// Where the lines run under a word `width` wide: two to four, set in
    /// from the edges, at least `gap` sizes apart where the word is wide
    /// enough (a short word gets two).
    static func lanes(width: CGFloat, size: CGFloat) -> [CGFloat] {
        let inset = width * 0.1, span = width - inset * 2
        let fit = Int(span / max(size * gap, 1)) + 1
        let count = min(4, max(2, fit))
        return (0..<count).map { inset + span * CGFloat($0) / CGFloat(count - 1) }
    }
}

// MARK: - The line's duet part

private struct LyricLinePartKey: EnvironmentKey {
    static let defaultValue: LyricsFetcher.Line.Part? = nil
}

extension EnvironmentValues {
    /// The duet part of the line being drawn (`LyricsFetcher.Line.part`),
    /// for Road's lanes; nil when the song names no singers.
    var lyricLinePart: LyricsFetcher.Line.Part? {
        get { self[LyricLinePartKey.self] }
        set { self[LyricLinePartKey.self] = newValue }
    }
}
