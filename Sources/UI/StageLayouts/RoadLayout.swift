import SwiftUI

// Road: one of the stage layouts drawn by `StageLyricView`. Shared pieces
// (StageRun, StageMotion, the helpers) are in StageLyricStyles.swift.
//
// The lyrics drive down a road that runs into the screen towards a vanishing
// point a little above the middle. Each word is sung in by rushing up from
// below the stage, trailing long streaks of light like headlights, and lands
// big at the front with a soft pool of its own light on the road under it.
// As the next word lands, the words before it slide back along the road,
// shrinking and rising towards the vanishing point, so the last four or five
// words stay in view behind the one being sung. A held word creeps a little
// towards the viewer while it is held. A new line goes over a crest: the
// line before runs away over it and fades, while the road beneath surges.
//
// The road itself (dashes, edges, star streaks) is not drawn per line: it is
// one layer under the whole stage (`RoadLayer`), so it never fades or doubles
// between lines. Both read the same projection (`RoadGeometry`). What goes
// with the words, and the break, are in RoadRest.swift.
//
// Every move is a pure function of playback time, and every word is a flat
// billboard (scale and offset only): `rotation3DEffect` draws at the stage's
// corner in a window's cached display and is dropped by `ImageRenderer`.

extension StageLyricView {
    /// Road's entry point, called by the dispatcher (`StageLyricView.layout`).
    func roadBody(runs: [StageRun], shown: [StageRun]) -> some View {
        road(runs, shown: shown)
    }

    // MARK: The view

    func road(_ runs: [StageRun], shown: [StageRun]) -> some View {
        let plan = Self.roadPlan(runs)
        let stage = stageSize
        let frame = RoadGeometry.Frame(stage: stage)
        let lane = RoadGeometry.lane(for: linePart)
        let speed = lineSpeed
        let arrived = reduceMotion ? shown.count : nil
        // Far words first, so a nearer word is drawn over them.
        // Inside a run the next line's first word pushes this line back
        // (`StageMotion.roadHandover`); on its own the line leaves at its exit.
        let handover = carry?.outgoing.map(StageMotion.roadHandover)
        let poses = runs.map { run in
            Self.roadPose(run.id, plan: plan, runs: runs, at: time, speed: speed, exitStart: exitStart,
                          handover: handover, arrivedCount: arrived)
        }
        // (Where a break follows, that has the stage from the line's end on.)
        let order = rests && time >= exitStart ? [] : runs.indices.filter { poses[$0].opacity > 0.002 }.sorted { poses[$0].slot > poses[$1].slot }
        return ZStack(alignment: .bottom) {
            ForEach(order, id: \.self) { id in
                // Each word lands at a place of its own across the road (a
                // duet keeps to its part's side), and recedes from there.
                roadWord(runs[id], plan: plan, runs: runs, pose: poses[id], frame: frame,
                         across: RoadGeometry.across(lane: lane, lateral: plan.lateral[id]))
            }
        }
        .frame(width: stage.width, height: stage.height, alignment: .bottom)
        .background { if !order.isEmpty || !rests { roadAsides(runs, plan: plan, poses: poses, frame: frame, lane: lane) } }
    }

    @ViewBuilder
    private func roadWord(_ run: StageRun, plan: RoadPlan, runs: [StageRun], pose: RoadPose,
                          frame: RoadGeometry.Frame, across: Double) -> some View {
        let role = plan.roles[run.id]
        let size = Self.roadSize(role, unit: unit)
        let live = Self.torqueLive(run, runs: runs, at: time)
        let sample = sample(run, of: runs.count)
        let tile = tiled(run)
        let duet = RoadGeometry.duetTint(linePart)
        let restColour = tile ? tileRest(run, sample, ink.tileText) : duet.map { $0.opacity(0.8) } ?? settled(run, sample).opacity(0.86)
        let liveColour = tile ? ink.tileText : duet ?? sample.sung
        let scale = CGFloat(RoadGeometry.scale(slot: pose.slot))
        let point = RoadGeometry.point(slot: pose.slot, across: across, in: frame)
        // At full size wherever it lands: a wide word comes in from the side
        // (`RoadGeometry.inward`) rather than shrinking or running off the stage.
        let width = RoadGeometry.widest(in: frame)
        let side = Double(point.x - frame.centre)
        StageCap(limit: width) {
        withReading(run, size: size, colour: sample.reading,
                    liveColour: (tile ? sample.reading : sample.sung).opacity(LyricHighlight.readingOpacity),
                    live: live, gap: size * 0.04, maxWidth: width) {
            ZStack {
                // Sung sweep keeps the grey word under its sweep.
                if live < 0.999 || sweep(run, sample, tile: tile).map({ $0 < 1 }) == true {
                    word(run, restColour, size: size).livelyLetters()
                }
                if live > 0.001 {
                    word(run, liveColour, size: size).livelyLetters(particles: live >= 0.999)
                        .stageSweep(sweep(run, sample, tile: tile), text: run.text, moving: moves(run), size: size)
                        .opacity(live)
                }
            }
            .background { tileBackground(tile, size: size, run: run) }
            .highlightLayer(tile)
            .wordAction(accent(run), start: run.start, end: run.end, time: time, size: size, glow: sample.glow)
            .environment(\.lyricActionOnCard, tile)
            .modifier(landedPresence(run, size: size, live: !plan.lineTimed))
            .font(font(size, hero: true, id: run.id))
            .lineLimit(1).minimumScaleFactor(StageWordFit.floor)
            // The headlight streaks trail below a word rushing in, and its
            // light pools on the road under it at the front: the word's own,
            // as wide as its letters, and shrinking with it.
            .background(alignment: .bottom) {
                RoadWordLight(colour: liveColour, streak: pose.streak, pool: pose.pool, size: size)
            }
        }
        }
        .compositingGroup()
        .lyricShadow(0.24, radius: max(3, size * 0.05), y: size * 0.02)
        .scaleEffect(max(0.001, scale), anchor: .bottom)
        .visualEffect { ink, word in
            ink.offset(x: RoadGeometry.inward(side, width: word.size.width * scale, in: frame))
        }
        // Standing on its baseline, not on the foot of its descenders.
        .offset(y: point.y - frame.stage.height + size * RoadGeometry.descent * scale)
        .opacity(pose.opacity)
    }

    /// The line's duet part, read from the environment the lyric layer sets
    /// (`lyricLinePart`).
    private var linePart: LyricsFetcher.Line.Part? { roadLinePart }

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
        /// back, negative below the stage (rushing in).
        var slot: Double = 0
        var opacity: Double = 1
        /// The headlight streak behind a word rushing in, 0...1.
        var streak: Double = 0
        /// Its light pooled on the road, 0...1 (strongest at the front).
        var pool: Double = 0
    }

    /// A word's pose at `time`. Every word that has started arrives on its
    /// own clock (from `RoadGeometry.arrivalSlot` to the front) and is pushed
    /// one step back by each later word's arrival, on that word's clock, so
    /// the road moves as one. Under Reduce Motion (`arrivedCount` given) the
    /// arrivals are steps, and the shared dissolve cross-fades them.
    ///
    /// `handover` (inside a run): when the next line's first word starts its
    /// rush. The whole line steps back with it, as with any later word, and
    /// then goes over the crest; otherwise the crest starts at `exitStart`.
    static func roadPose(_ id: Int, plan: RoadPlan, runs: [StageRun], at time: Double, speed: Double,
                         exitStart: Double, handover: Double? = nil, arrivedCount: Int? = nil) -> RoadPose {
        guard runs.indices.contains(id), plan.clocks.indices.contains(id) else { return RoadPose(opacity: 0) }
        func arrival(_ index: Int) -> Double {
            if let arrivedCount { return index < arrivedCount ? 1 : 0 }
            return RoadGeometry.arrival(time - (plan.clocks[index] - StageMotion.lead), speed: speed)
        }
        let own = arrival(id)
        guard own > 0 || (arrivedCount == nil && time >= plan.clocks[id] - StageMotion.lead) else {
            return RoadPose(opacity: 0)
        }
        var slot = RoadGeometry.arrivalSlot * (1 - own)
        if plan.lineTimed {
            // No word timing: the line arrives as one, already laid along the road.
            slot += plan.lineSlots.indices.contains(id) ? plan.lineSlots[id] : 0
        } else {
            for later in (id + 1)..<max(id + 1, runs.count) { slot += arrival(later) }
        }
        // A held word creeps towards the viewer while it is held, and lets go
        // as the next word lands.
        if arrivedCount == nil, plan.held[id] > 0 {
            let held = min(1, max(0, (time - runs[id].start) / plan.held[id]))
            let release = runs.indices.contains(id + 1) ? arrival(id + 1) : 0
            slot -= RoadGeometry.heldCreep * Easing.smoothstep(held) * (1 - release)
        }
        // The next line's first word arriving pushes the line a step back.
        var leaveAt = exitStart
        if let handover, arrivedCount == nil {
            slot += RoadGeometry.arrival(time - handover, speed: speed)
            leaveAt = min(exitStart, handover + RoadGeometry.crestDelay)
        }
        // The line going over the crest: it runs away up the road and fades.
        let crest = arrivedCount == nil ? RoadGeometry.crest(at: time, exitStart: leaveAt) : 0
        slot += RoadGeometry.crestRun * crest * crest
        var pose = RoadPose(slot: slot)
        let appear = arrivedCount == nil ? Easing.smoothstep(own / 0.35) : 1
        let leaving = arrivedCount == nil ? 1 - crest
            : 1 - Easing.smoothstep((time - exitStart) / WallpaperMotion.reducedDissolve)
        pose.opacity = appear * RoadGeometry.fog(slot: slot) * leaving
        pose.streak = arrivedCount == nil ? pow(1 - own, 0.7) * Easing.smoothstep(own / 0.08) : 0
        pose.pool = max(0, 1 - abs(slot)) * leaving
        return pose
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
        let seed = UInt64(truncatingIfNeeded: Int((LyricTempo.original(runs[0].start) * 1000).rounded()))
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

        init(stage: CGSize) {
            self.stage = stage
            horizon = stage.height * RoadGeometry.horizonShare
            front = stage.height * RoadGeometry.frontShare
            centre = stage.width / 2
            halfRoad = stage.width * RoadGeometry.halfRoadShare
        }

        var vanishingPoint: CGPoint { CGPoint(x: centre, y: horizon) }
    }

    /// The horizon at 30 % of the stage's height, a little above the middle
    /// of the screen, and the front line at 86 %: enough road between them
    /// for each word to stand clear of the one behind it at the largest size.
    static let horizonShare: CGFloat = 0.30
    static let frontShare: CGFloat = 0.86
    static let halfRoadShare: CGFloat = 0.46
    /// How much further away each step back is.
    static let depthRatio = 1.85
    /// Where a word starts its rush: this many steps in front of the front
    /// line, below the stage.
    static let arrivalSlot = -1.5
    /// How long a rush takes at an ordinary pace (s); a fast line divides it
    /// by `StageLyricView.lineSpeed` (up to 3).
    static let rush = 0.46
    /// How far a held word creeps towards the viewer, in steps.
    static let heldCreep = 0.16
    /// How far a line runs on over the crest as it leaves, in steps.
    static let crestRun = 2.6
    /// The crest's length (s).
    static let crestTime = 0.55
    /// Inside a run, how long after the next line's first word sets off
    /// the line before goes over the crest (s).
    static let crestDelay = 0.12
    /// Steps of road a word stays visible on: fully to `clearSlots`, gone by `visibleSlots`.
    static let clearSlots = 3.4
    static let visibleSlots = 4.8
    /// How far a word's box reaches below its baseline, as a share of its size.
    static let descent: CGFloat = 0.24
    /// Lanes for a duet, as a share of the road's half width.
    static let laneShare = 0.5

    /// How much smaller a word `slot` steps back is drawn than at the front.
    static func scale(slot: Double) -> Double { pow(depthRatio, -slot) }

    /// The foot of a word `slot` steps back, `across` half road widths
    /// from the middle (negative to the left).
    static func point(slot: Double, across: Double, in frame: Frame) -> CGPoint {
        let k = CGFloat(scale(slot: slot))
        return CGPoint(x: frame.centre + CGFloat(across) * frame.halfRoad * k,
                       y: frame.horizon + (frame.front - frame.horizon) * k)
    }

    /// A word's rush, 0...1, `age` seconds after it starts: fast off the
    /// mark and landing softly (an out-ease with no overshoot, so the words
    /// behind it slide back as smoothly as it lands).
    static func arrival(_ age: Double, speed: Double = 1) -> Double {
        guard age > 0 else { return 0 }
        let p = min(1, age / (rush / min(3, max(1, speed))))
        let u = 1 - p
        return 1 - u * u * u * u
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

    /// The horizon's lift going over a crest, as a share of the stage's
    /// height: up and back down as the road drops away beyond it.
    static func crestLift(at time: Double, crests: [Double]) -> Double {
        var lift = 0.0
        for crest in crests {
            let p = (time - crest) / (crestTime * 1.6)
            guard p > 0, p < 1 else { continue }
            lift += sin(p * .pi) * sin(p * .pi)
        }
        return min(1, lift) * 0.035
    }
}

/// The light a Road word carries: streaks below it while it rushes in, and a
/// pool of light on the road under it at the front.
struct RoadWordLight: View {
    let colour: Color
    let streak: Double
    let pool: Double
    let size: CGFloat

    var body: some View {
        Canvas { context, canvas in
            let width = canvas.width
            let foot = canvas.height - size * 2.9
            // The baseline, where the word stands on the road.
            let base = foot - size * RoadGeometry.descent
            if pool > 0.01 {
                // A soft wash of light on the road at the word's feet, squashed
                // into the road's perspective; no edge of its own.
                var pooled = context
                pooled.translateBy(x: width / 2, y: base + size * 0.04)
                pooled.scaleBy(x: 1, y: 0.16)
                let radius = width * 0.48
                pooled.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                            with: .radialGradient(Gradient(stops: [.init(color: colour.opacity(0.16 * pool), location: 0),
                                                                   .init(color: colour.opacity(0.06 * pool), location: 0.45),
                                                                   .init(color: colour.opacity(0), location: 1)]),
                                                  center: .zero, startRadius: 0, endRadius: radius))
            }
            if streak > 0.01 {
                // Streaks below the word: long and bright at the word, fading
                // to nothing, spread across it like headlights in the rain. A
                // soft glow under each, and a thin bright core.
                let lanes = Self.lanes(width: width, size: size)
                for pass in 0..<2 {
                    var layer = context
                    if pass == 0 { layer.addFilter(.blur(radius: size * 0.06)) }
                    for (index, x) in lanes.enumerated() {
                        let wobble = 0.55 + 0.45 * abs(sin(Double(index) * 2.3 + 0.7))
                        let length = size * 2.6 * streak * wobble
                        let thickness = max(1, size * (pass == 0 ? 0.11 : 0.022))
                        let top = base - size * 0.3
                        let rect = CGRect(x: x - thickness / 2, y: top, width: thickness, height: length + size * 0.3)
                        let strength = (pass == 0 ? 0.45 : 0.9) * streak
                        layer.fill(Path(roundedRect: rect, cornerRadius: thickness / 2), with: .linearGradient(
                            Gradient(colors: [colour.opacity(strength), colour.opacity(0)]),
                            startPoint: CGPoint(x: x, y: top), endPoint: CGPoint(x: x, y: top + rect.height)))
                    }
                }
            }
        }
        // Reaches 2.9 sizes below the word's foot.
        .padding(.bottom, -size * 2.9)
        .allowsHitTesting(false)
    }

    /// Nearest two streaks may sit, in word sizes: about two letters
    /// apart, so they read as separate beams rather than a curtain.
    static let streakGap: CGFloat = 0.9

    /// Where the streaks run across a word `width` wide: two to four,
    /// set in from the edges, at least `streakGap` sizes apart where the word
    /// is wide enough (a short word gets two).
    static func lanes(width: CGFloat, size: CGFloat) -> [CGFloat] {
        let inset = width * 0.1, span = width - inset * 2
        let fit = Int(span / max(size * streakGap, 1)) + 1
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
