import AppKit
import SwiftUI

// Torque: one of the stage layouts drawn by `StageLyricView`. Shared pieces
// (StageRun, StageMotion, the helpers) are in StageLyricStyles.swift.
//
// A square column of heavy, extruded type turning about a vertical axis at the
// stage's centre. Each phrase (`StagePhrases`) is one face of the column: while
// it is sung its face looks straight out and its words are wrung into place on
// it; when the next phrase starts, the whole column torques a quarter turn to
// the left and the next face swings in from the right (mirrored for a
// right-to-left line). Within a face the focal word gets the wring (it arrives
// edge-on and unwinds, its thick edge growing in after it; on "Cutout ·
// Highlight" the thick edge is the card's, not the letters'), content words rise
// a little, function words cut in beside the word they ride with, and a quick
// run rises as one group. A held word is wrung tighter for as long as it is
// sung. Nothing moves once it has landed.
//
// What goes with the words, and the break, are in TorqueRest.swift.
//
// Every turn is drawn with 2D affine transforms (a horizontal squash, a slight
// shear for the keystone): `rotation3DEffect` draws at the stage's corner in a
// window's cached display and is dropped by `ImageRenderer`.

extension StageLyricView {
    /// Torque's entry point, called by the dispatcher (`StageLyricView.layout`).
    /// Under Reduce Motion `shown` decides the face (the shared dissolve then
    /// cross-fades from one step to the next); otherwise the time does.
    func torqueBody(runs: [StageRun], shown: [StageRun]) -> some View {
        torque(runs, shown: shown)
    }

    // MARK: Sizes

    /// A Torque word's size in units, by its role: size carries the hierarchy.
    static func torqueSize(_ role: TorqueRole, unit: CGFloat) -> CGFloat {
        switch role {
        case .focal: return unit * 2.4
        case .content: return unit * 1.7
        case .function: return unit * 1.1
        }
    }

    /// The depth of a word's thick edge (as a share of its size) once it has landed.
    static func torqueDepth(_ role: TorqueRole) -> CGFloat {
        switch role {
        case .focal: return 0.10
        case .content: return 0.075
        case .function: return 0.05
        }
    }

    /// How light a highlight card's thick edge is, `share` of the way back
    /// (0 at the card, 1 at the back): a shade of the card's own colour, a
    /// little lighter than a letter's edge, as the card is lighter than ink.
    static func torqueCardShade(_ share: CGFloat) -> Double {
        0.62 - 0.22 * Double(min(max(share, 0), 1))
    }

    /// How dark a letter's thick edge is, `share` of the way back: a
    /// multiplier on the word's colour (0.5 at the face, 0.28 at the back).
    static func torqueEdgeShade(_ share: CGFloat) -> Double {
        0.5 - 0.22 * Double(min(max(share, 0), 1))
    }

    /// `colour` multiplied by `factor` (its sRGB components, as
    /// `colorMultiply` does), keeping its opacity.
    static func torqueShaded(_ colour: Color, by factor: Double) -> Color {
        torqueEdgeColours(colour, factors: [factor])[0]
    }

    /// `colour` multiplied by each of `factors`, resolved once.
    static func torqueEdgeColours(_ colour: Color, factors: [Double]) -> [Color] {
        guard let rgb = NSColor(colour).usingColorSpace(.sRGB) else { return factors.map { _ in colour } }
        let red = Double(rgb.redComponent), green = Double(rgb.greenComponent), blue = Double(rgb.blueComponent)
        let alpha = Double(rgb.alphaComponent)
        return factors.map { (f: Double) -> Color in
            Color(.sRGB, red: red * f, green: green * f, blue: blue * f, opacity: alpha)
        }
    }

    /// The copies drawn for a word's thick edge.
    static func torqueSteps(_ role: TorqueRole) -> Int {
        switch role {
        case .focal: return 7
        case .content: return 5
        case .function: return 3
        }
    }

    // MARK: The view

    func torque(_ runs: [StageRun], shown: [StageRun]) -> some View {
        let plan = Self.torquePlan(runs)
        // The column is wrung round, not swung like a door: its top row sets off, and each under it follows (the owner, 28 Dec 2026:
        // "some of the layouts uh transitioning between two lines is a bit basic").
        let turns: [(rho: Double, swing: Double)] = (0..<max(1, plan.faces.map(\.rows.count).max() ?? 1)).map { row in
            let then = time - (reduceMotion ? 0 : Double(row) * StageMotion.torqueRowLag)
            return (Self.torqueRotation(plan, at: then, shownCount: shown.count, reduceMotion: reduceMotion, carry: carry),
                    Self.torqueSwing(plan, at: then, exitStart: exitStart, reduceMotion: reduceMotion, carry: carry))
        }
        let stage = stageSize
        // Inside the 5 % title-safe margins.
        let available = CGSize(width: stage.width * 0.9, height: stage.height * 0.9)
        let direction: Double = plan.rightToLeft ? -1 : 1
        // (Where a break follows, that has the stage from the line's end on.)
        let visible = rests && time >= exitStart ? [] : plan.faces.indices.filter { face in turns.contains { abs(Double(face) - $0.rho) < 0.999 } }
        let storeys = torqueStoreys(runs, plan: plan)
        return ZStack {
            ForEach(visible, id: \.self) { index in
                torqueFace(plan.faces[index], plan: plan, runs: runs, shown: shown.count, stage: stage, storeys: storeys.first { $0.face == index },
                           angles: turns.map { ((Double(index) - $0.rho) * 90 + $0.swing) * direction })
                    // Each face is set a little tipped, the other way from its neighbours.
                    .rotationEffect(.degrees(reduceMotion ? 0 : (plan.faces[index].flushTrailing ? 4 : -4)))
                    .compositingGroup()
                    .lyricShadow(0.28, radius: max(3, unit * 0.1), y: unit * 0.05)
                    .modifier(TorqueTurn(angle: 0, available: available, clear: cardFoot > 0 ? stage.height / 2 - cardFoot : nil))
            }
        }
        // The turn accelerates away (`torqueLeaving`); the fade eases out to
        // nothing, so a face -- a highlight tile above all -- never drops
        // its last third in one frame.
        .opacity(carry?.outgoing == nil && !rests ? 1 - Self.torqueFade(at: time, exitStart: exitStart) : 1)
        .frame(width: stage.width, height: stage.height)
        .overlay { torqueAnswers(runs, plan: plan, storeys: storeys, available: available) }
    }

    /// One face: its words in rows, those not yet sung invisible but keeping
    /// their room, so the face never reflows as it fills.
    private func torqueFace(_ face: TorquePlan.Face, plan: TorquePlan, runs: [StageRun], shown: Int,
                            stage: CGSize, storeys: TorqueStoreys?, angles: [Double]) -> some View {
        let rows = Dictionary(face.rows.enumerated().flatMap { row, ids in ids.map { ($0, row) } }, uniquingKeysWith: { a, _ in a })
        let trailing = face.flushTrailing != plan.rightToLeft
        return TorqueFaceLayout(rows: face.rowSlots, trailing: trailing, rightToLeft: plan.rightToLeft,
                                wordGap: unit * 0.24, rowGap: -unit * 0.06, spread: 0.2, under: storeys?.under ?? [], least: storeys?.reach ?? 0, inks: storeys?.inks ?? []) {
            // The plan is made from these runs, so every id is one of them.
            ForEach(face.runs, id: \.self) { id in
                torqueWord(runs[id], plan: plan, runs: runs, shown: shown, stage: stage)
                    .modifier(TorqueRowTurn(angle: angles[min(rows[id] ?? 0, angles.count - 1)]))
            }
        }
        .coordinateSpace(.named(TorqueRowTurn.face))
        .overlay { if let storeys, !storeys.readings.isEmpty { torqueReadings(storeys, runs: runs).modifier(TorqueRowTurn(angle: angles[0])) } }
        .padding(.top, storeys?.head ?? 0)
    }

    @ViewBuilder
    private func torqueWord(_ run: StageRun, plan: TorquePlan, runs: [StageRun], shown: Int, stage: CGSize) -> some View {
        let role = plan.roles[run.id]
        let size = Self.torqueSize(role, unit: unit)
        let pose = Self.torquePose(run, role: role, clock: plan.clocks[run.id], held: plan.held[run.id],
                                   lineTimed: plan.lineTimed, at: time, arrived: run.id < shown,
                                   reduceMotion: reduceMotion)
        let entrance = chosenEntrance(run, progress: StageMotion.arrival(run.start, at: entering(run)), size: size)
        let entering = plan.lineTimed ? nil : enteringLetters(run, size: size)
        let native = entrance.native || plan.lineTimed
        let live = Self.torqueLive(run, runs: runs, at: time)
        let sample = sample(run, of: runs.count)
        let tile = tiled(run)
        // (As it was at 0.86 over its own edge, but solid: see-through, it had a
        // pale rim where no edge lay behind it.)
        let restColour = tile ? tileRest(run, sample, ink.tileText) : Self.torqueShaded(settled(run, sample), by: 0.93)
        let liveColour = tile ? ink.tileText : sample.sung
        let steps = Self.torqueSteps(role)
        let depth = size * Self.torqueDepth(role) * CGFloat(pose.depth)
        let side: CGFloat = plan.rightToLeft ? -1 : 1
        // Measured once for the card and every step of its thick edge.
        let overhang = tileOverhang(tile, size: size, run: run)
        // The edge's shades, resolved once per word (index 0 is step 1).
        let shades: [Color] = tile || steps <= 0 ? []
            : Self.torqueEdgeColours(liveColour, factors: (1...steps).map { (step: Int) -> Double in
                Self.torqueEdgeShade(CGFloat(step) / CGFloat(steps))
            })
        withReading(run, size: size, colour: sample.reading,
                    liveColour: (tile ? sample.reading : sample.sung).opacity(LyricHighlight.readingOpacity),
                    live: live, gap: size * 0.04, maxWidth: stage.width * 0.8) {
            ZStack {
                // (A word still to come keeps its room by its face alone: its edge, which is most of what a word costs to draw,
                // is not there to be seen either.)
                if pose.opacity < 0.002 {} else if #available(macOS 15.0, *), steps > 0, depth > 0.2, !tile, !moves(run), entering == nil {
                    // At rest, one text drawn that many times, not that many texts.
                    word(run, liveColour, size: size).textRenderer(TorqueEdge(steps: steps, across: side * depth * 0.55, down: depth))
                } else if steps > 0, depth > 0.2 {
                    ZStack {
                        ForEach((1...steps).reversed(), id: \.self) { step in
                            let share = CGFloat(step) / CGFloat(steps)
                            Group {
                                if tile {
                                    // On a highlight the thick edge is the card's own: the
                                    // card in shade, so no letter edge shows past it.
                                    word(run, liveColour, size: size).hidden()
                                        .background { tileBackground(true, size: size, overhang: overhang) }
                                        .colorMultiply(Color(white: Self.torqueCardShade(share)))
                                } else {
                                    // The thick edge: the word's own colour in shade, darker
                                    // the further back it steps, so it reads as a solid edge.
                                    // The edge follows the letters; the particles are the face's.
                                    // Set in the shaded colour, not multiplied after: a window
                                    // dropped the multiply while an action drew the letters,
                                    // and the edge showed unshaded, white.
                                    word(run, shades.indices.contains(step - 1) ? shades[step - 1] : liveColour, size: size)
                                        .livelyLetters(particles: false)
                                }
                            }
                            .offset(x: side * depth * share * 0.55, y: depth * share)
                        }
                    }
                }
                ZStack {
                    // Sung sweep keeps the grey word under its sweep.
                    if live < 0.999 || sweep(run, sample, tile: tile).map({ $0 < 1 }) == true {
                        word(run, restColour, size: size).livelyLetters()
                    }
                    if live > 0.001 {
                        word(run, liveColour, size: size).livelyLetters(particles: live >= 0.999, sweep: sweep(run, sample, tile: tile))
                            .stageSweep(sweep(run, sample, tile: tile), text: run.text, moving: moves(run), size: size)
                            .opacity(live)
                    }
                }
                .background { tileBackground(tile, size: size, overhang: overhang) }
            }
            // The card and its edge fade in as one: the edge never shows through.
            .highlightLayer(tile)
            .wordAction(accent(run), start: run.start, end: run.end, time: time, size: size, glow: sample.glow)
            // Dark leaves the highlight tile clean.
            .environment(\.lyricActionOnCard, tile)
            // Word presence, about the word and its thick edge, with its action;
            // the others keep only its swell and leave (`torquePresenceLands`).
            .modifier(Self.torquePresenceLands(role, native: native) ? presence(run, size: size, speed: 1, live: !plan.lineTimed)
                      : landedPresence(run, size: size, live: !plan.lineTimed))
            .font(font(size, hero: true, id: run.id))
            .lineLimit(1).minimumScaleFactor(StageWordFit.floor)
            .frame(maxWidth: stage.width * 0.8)
            // Room for the thick edge inside the word's own box.
            .padding(.trailing, plan.rightToLeft ? 0 : size * Self.torqueDepth(role) * 0.9)
            .padding(.leading, plan.rightToLeft ? size * Self.torqueDepth(role) * 0.9 : 0)
            .padding(.bottom, size * Self.torqueDepth(role) * 1.4)
            // Room for a card's top above the word, so it never covers the
            // reading of the row above.
            .padding(.top, overhang.top)
        }
        .environment(\.lyricEntrance, entering)
        .modifier(TorqueTurn(angle: native ? pose.wring * Double(side) : 0, available: nil))
        .scaleEffect(native ? CGFloat(pose.scale) : 1)
        .offset(y: native ? size * CGFloat(pose.rise) : 0)
        .rotation3DEffect(.degrees(native ? 0 : entrance.fold), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
        .rotationEffect(.degrees(native ? 0 : entrance.spin))
        .scaleEffect(native ? 1 : entrance.scale)
        .offset(native ? .zero : entrance.offset)
        .opacity(pose.opacity)
    }

    // MARK: Motion (pure functions of time)

    /// A word's pose: how far it is still wrung (degrees), how far below its
    /// place it is (a share of its size), how deep its thick edge is (0...1
    /// of its resting depth, more for a held word) and how visible it is.
    struct TorquePose: Equatable {
        var wring: Double = 0
        var rise: Double = 0
        var depth: Double = 1
        var opacity: Double = 1
        /// The punch: a focal word lands a little large and settles.
        var scale: Double = 1
    }

    /// Whether word presence brings a word in: only one that does not land
    /// otherwise. Torque lands its big words itself (`native`), and an
    /// entrance of the viewer's choosing lands any word; presence's own
    /// landing on top of that was a second one (the owner, 26 Dec 2026: "the
    /// last word snapping into place twice and shrinking the second time").
    static func torquePresenceLands(_ role: TorqueRole, native: Bool) -> Bool { native && role == .function }

    static func torquePose(_ run: StageRun, role: TorqueRole, clock: Double, held: Double, lineTimed: Bool,
                           at time: Double, arrived: Bool, reduceMotion: Bool) -> TorquePose {
        let onset = run.start - StageMotion.lead
        guard time >= onset else { return TorquePose(wring: 0, rise: 0, depth: 0, opacity: 0) }
        // Line-timed lines, and Reduce Motion: the face move is the only move.
        if reduceMotion || lineTimed { return TorquePose() }
        var pose = TorquePose()
        let unit = StageMotion.torqueUnit
        switch role {
        case .focal:
            // The biggest word takes the longest: 4 units.
            let p = (time - onset) / (4 * unit)
            pose.wring = StageMotion.torqueWringAngle * (1 - StageMotion.torqueOut(p))
            pose.scale = 1 + 0.22 * (1 - StageMotion.torqueOut(p))
            pose.opacity = Easing.smoothstep((time - onset) / unit)
            // The thick edge follows the word in, and keeps deepening while it is held.
            let edge = StageMotion.torqueEdge(time - onset - unit)
            let tighter = held > 0 ? min(1, max(0, (time - run.start) / held)) : 0
            pose.depth = edge * (1 + 0.6 * tighter)
        case .content:
            // A quick run rises as one group, on its first member's clock.
            let start = min(clock, run.start) - StageMotion.lead
            let p = (time - start) / (2 * unit)
            pose.rise = 0.3 * (1 - StageMotion.torqueOut(p))
            // The same twist, smaller: content words are wrung half as far.
            pose.wring = StageMotion.torqueWringAngle * 0.45 * (1 - StageMotion.torqueOut(p))
            pose.opacity = Easing.smoothstep((time - onset) / (0.5 * unit))
            pose.depth = StageMotion.torqueEdge(time - onset - 0.5 * unit)
        case .function:
            pose.opacity = Easing.smoothstep((time - onset) / unit)
            pose.depth = StageMotion.torqueEdge(time - onset)
        }
        return pose
    }

    /// 1 while `run` is the word being sung, easing to 0 over a short
    /// hand-over once the next word starts. The last word stays lit.
    static func torqueLive(_ run: StageRun, runs: [StageRun], at time: Double) -> Double {
        guard time >= run.start - StageMotion.lead else { return 0 }
        guard runs.indices.contains(run.id + 1) else { return 1 }
        let next = runs[run.id + 1].start - StageMotion.lead
        return 1 - Easing.smoothstep((time - next) / 0.2)
    }

    /// How far the column has turned, in faces: 0 facing the first phrase, 1
    /// the second, and so on (a little past during the overshoot). Under
    /// Reduce Motion it steps to the face of the newest shown word.
    ///
    /// Inside a run (`carry`) the column does not stop between lines: the
    /// line before turns on past its last face as this line's first face
    /// turns in, one more face of the same column on the same turn
    /// (`torqueHandoverTurn`). This line starts a face back (-1) and turns to
    /// its first; its last face turns on (+1) into the next line's.
    static func torqueRotation(_ plan: TorquePlan, at time: Double, shownCount: Int, reduceMotion: Bool,
                               carry: StageCarry? = nil) -> Double {
        if reduceMotion {
            guard shownCount > 0, plan.faceOfRun.indices.contains(shownCount - 1) else { return 0 }
            return Double(plan.faceOfRun[shownCount - 1])
        }
        var rho = 0.0
        if let hand = carry?.incoming { rho += torqueHandoverTurn(hand, at: time) - 1 }
        for face in plan.faces.dropFirst() {
            let p = (time - face.turnStart) / (3 * StageMotion.torqueUnit)
            if p <= 0 { break }
            rho += StageMotion.torqueTurn(p)
        }
        if let hand = carry?.outgoing { rho += torqueHandoverTurn(hand, at: time) }
        return rho
    }

    /// The column's turn from one line to the next in a run, in faces
    /// (0...1, a little past during the overshoot): the turn between two
    /// faces of a line, from `StageMotion.torqueHandover`. The two lines
    /// draw it from the same hand-over, so they turn as one column.
    static func torqueHandoverTurn(_ hand: StageCarry.Hand, at time: Double) -> Double {
        StageMotion.torqueTurn((time - StageMotion.torqueHandover(hand)) / (StageMotion.torqueLineUnits * StageMotion.torqueUnit))
    }

    /// The whole column's extra turn, in degrees: a new line enters already
    /// turning (+45 degrees to 0, picking up the turn the last line left
    /// with), and leaves by turning on to the left (0 to -60).
    /// Inside a run the hand-over turn (`torqueRotation`) does both instead.
    static func torqueSwing(_ plan: TorquePlan, at time: Double, exitStart: Double, reduceMotion: Bool,
                            carry: StageCarry? = nil) -> Double {
        guard !reduceMotion, let first = plan.faces.first else { return 0 }
        let enter = (time - (first.start - StageMotion.lead)) / (2 * StageMotion.torqueUnit)
        let entering = carry?.incoming == nil && (plan.lineTimed || enter < 1) ? 45 * (1 - StageMotion.torqueOut(enter)) : 0
        let leaving = carry?.outgoing == nil ? 60 * torqueLeaving(at: time, exitStart: exitStart) : 0
        return entering - leaving
    }

    /// The line leaving, 0...1, on the in-ease.
    static func torqueLeaving(at time: Double, exitStart: Double) -> Double {
        guard exitStart.isFinite else { return 0 }
        return StageMotion.torqueIn((time - exitStart) / StageMotion.torqueExit)
    }

    /// How far the leaving line has faded, 0...1: over the same time as
    /// the turn, eased in and out.
    static func torqueFade(at time: Double, exitStart: Double) -> Double {
        guard exitStart.isFinite else { return 0 }
        return Easing.smoothstep((time - exitStart) / StageMotion.torqueExit)
    }

    // MARK: The plan (per line, cached)

    /// A word's part in Torque: the phrase's focal word, a content word, or a
    /// function word riding along.
    enum TorqueRole: Equatable {
        case focal, content, function
    }

    struct TorquePlan: Equatable {
        struct Face: Equatable {
            /// Its runs (`StageRun.id`s) in reading order.
            var runs: [Int]
            /// The rows, as run ids.
            var rows: [[Int]]
            var focal: Int
            /// Set flush right (flush left otherwise); neighbouring faces alternate.
            var flushTrailing: Bool
            /// Its first onset, and when the column starts turning to it.
            var start: Double
            var turnStart: Double

            /// The rows as positions in `runs`, for the layout.
            var rowSlots: [[Int]] {
                rows.map { row in row.compactMap { runs.firstIndex(of: $0) } }
            }
        }

        var faces: [Face]
        /// The face each run is on, by run id.
        var faceOfRun: [Int]
        var roles: [TorqueRole]
        /// When each run starts its entrance: its own onset, or the first
        /// onset of the quick run it belongs to.
        var clocks: [Double]
        /// How long each held word is sung (0 for words that are not held).
        var held: [Double]
        var lineTimed: Bool
        var rightToLeft: Bool

        static let empty = TorquePlan(faces: [], faceOfRun: [], roles: [], clocks: [], held: [], lineTimed: false,
                                      rightToLeft: false)
    }

    private struct TorqueKey: Hashable {
        var texts: [String]
        var starts: [Double]
        var ends: [Double]
    }

    private final class TorqueCache: @unchecked Sendable {
        let lock = NSLock()
        var plans: [TorqueKey: TorquePlan] = [:]
    }

    private static let torqueCache = TorqueCache()

    /// The line's plan: faces, rows, roles and clocks. Cached per line, so
    /// asking on every frame costs a lookup.
    static func torquePlan(_ runs: [StageRun]) -> TorquePlan {
        let key = TorqueKey(texts: runs.map(\.text), starts: runs.map(\.start), ends: runs.map(\.end))
        torqueCache.lock.lock()
        if let hit = torqueCache.plans[key] { torqueCache.lock.unlock(); return hit }
        torqueCache.lock.unlock()
        let plan = makeTorquePlan(runs, phrasing: StagePhrases.phrasing(runs))
        torqueCache.lock.lock()
        if torqueCache.plans.count >= 64 { torqueCache.plans.removeAll(keepingCapacity: true) }
        torqueCache.plans[key] = plan
        torqueCache.lock.unlock()
        return plan
    }

    static func makeTorquePlan(_ runs: [StageRun], phrasing: StagePhrasing) -> TorquePlan {
        guard !runs.isEmpty, phrasing.words.count == runs.count else { return .empty }
        let infos = phrasing.words
        let roles: [TorqueRole] = infos.map { info in
            if info.isFocal { return .focal }
            return info.isFunction ? .function : .content
        }
        // A quick run's members share its first onset.
        var clocks = runs.map(\.start)
        for (index, info) in infos.enumerated() {
            guard let group = info.runGroup else { continue }
            let members = infos.indices.filter { infos[$0].runGroup == group && infos[$0].phrase == info.phrase }
            clocks[index] = members.map { runs[$0].start }.min() ?? runs[index].start
        }
        let held = infos.map { $0.isHeld ? $0.duration : 0 }
        let isFunction = { (id: Int) -> Bool in infos.indices.contains(id) && infos[id].isFunction }

        var faces: [TorquePlan.Face] = []
        var faceOfRun = [Int](repeating: 0, count: runs.count)
        if phrasing.lineTimed {
            // No word timing: one face, a row per phrase, arriving with the face move.
            let rows = phrasing.phrases.map { Array($0.runs) }
            let start = runs.map(\.start).min() ?? 0
            let focal = phrasing.phrases.max { lhs, rhs in runs[lhs.focal].text.count < runs[rhs.focal].text.count }?.focal ?? 0
            faces = [TorquePlan.Face(runs: Array(runs.indices), rows: rows, focal: focal, flushTrailing: false,
                                     start: start, turnStart: -.infinity)]
        } else {
            for phrase in phrasing.phrases {
                let ids = Array(phrase.runs)
                let rows = torqueRows(ids, focal: phrase.focal, isFunction: isFunction)
                let start = ids.map { runs[$0].start }.min() ?? phrase.start
                var turnStart = -Double.infinity
                if let previous = faces.last {
                    // Facing the new phrase as its first word is sung, but never
                    // before the last word of the old face has landed.
                    let lastLanded = previous.runs.map { runs[$0].start }.max() ?? start
                    let early = start - StageMotion.lead - StageMotion.torqueTurnLead
                    turnStart = min(start - StageMotion.lead, max(early, lastLanded + StageMotion.torqueUnit))
                }
                faces.append(TorquePlan.Face(runs: ids, rows: rows, focal: phrase.focal,
                                             flushTrailing: !faces.count.isMultiple(of: 2), start: start,
                                             turnStart: turnStart))
                for id in ids where faceOfRun.indices.contains(id) { faceOfRun[id] = faces.count - 1 }
            }
        }
        return TorquePlan(faces: faces, faceOfRun: faceOfRun, roles: roles, clocks: clocks, held: held,
                          lineTimed: phrasing.lineTimed, rightToLeft: phrasing.rightToLeft)
    }

    /// A face's rows: each content word takes the function words in front of
    /// it (a function word left at the end joins the word before); the focal
    /// word's group gets a row of its own, the groups before it share a row
    /// and the groups after it share a row. So the grammar decides where the
    /// big word sits: top, middle or foot of the face.
    static func torqueRows(_ ids: [Int], focal: Int, isFunction: (Int) -> Bool) -> [[Int]] {
        guard !ids.isEmpty else { return [] }
        var groups: [[Int]] = []
        var pending: [Int] = []
        for id in ids {
            pending.append(id)
            if !isFunction(id) {
                groups.append(pending)
                pending = []
            }
        }
        if !pending.isEmpty {
            if groups.isEmpty { groups.append(pending) } else { groups[groups.count - 1] += pending }
        }
        guard let focalGroup = groups.firstIndex(where: { $0.contains(focal) }) else { return [ids] }
        var rows: [[Int]] = []
        let before = groups[..<focalGroup].flatMap { $0 }
        let after = groups[(focalGroup + 1)...].flatMap { $0 }
        if !before.isEmpty { rows.append(before) }
        rows.append(groups[focalGroup])
        if !after.isEmpty { rows.append(after) }
        return rows
    }
}

// MARK: - Torque's parts

extension StageMotion {
    /// Torque's base unit (s): arrivals take 2, the column's turn 3, the wring 4.
    static let torqueUnit = 0.12
    /// How far a focal word is turned as it starts to arrive, in degrees.
    static let torqueWringAngle = 84.0
    /// The column starts turning this long before a phrase's first word.
    static let torqueTurnLead = 0.08
    /// And from one line to the next, which has further to go: the column is nearly round as the voice comes in.
    static let torqueLineLead = 0.20
    /// That turn takes more units too: in three the old line was gone in a tenth of a second, and nobody saw it turn.
    static let torqueLineUnits = 5.0
    /// How much later each row of the column turns than the one over it.
    static let torqueRowLag = 0.055
    /// The line's exit (about three quarters of the wring and turn).
    static let torqueExit = 0.27

    /// Torque's one out-ease: easeOutBack with an overshoot of about 8 %,
    /// for every arrival and the column's turn. Clamped to 0...1 input.
    static func torqueOut(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        let c1 = 1.2, c3 = c1 + 1
        let u = t - 1
        return 1 + c3 * u * u * u + c1 * u * u
    }

    /// The column's turn, `x` (0...1 of three units) since it started: the
    /// out-ease, its overshoot and its landing as before, but run up to
    /// speed over the first `torqueLaunch` of the turn instead of starting
    /// at full speed. The out-ease alone set off at about 15 degrees in the
    /// first frame from a standstill, so the face being sung snapped away
    /// as the next phrase began. The run-up adds half of it to the turn
    /// (about 0.03 s).
    static func torqueTurn(_ x: Double) -> Double {
        let ramp = torqueLaunch
        guard x > 0 else { return 0 }
        let eased = x < ramp ? x * x / (2 * ramp) : x - ramp / 2
        return torqueOut(eased)
    }

    /// The share of the turn's out-ease over which it runs up to speed.
    static let torqueLaunch = 0.15

    /// How deep a word's thick edge has grown, 0...1, `age` seconds after it
    /// starts to (two units): a critically damped ease from rest to rest,
    /// about as quick as the out-ease it replaces (90 % at 0.11 s). On the
    /// out-ease the edge set off at full speed (up to 4 em/s) and was
    /// clipped where it overshot.
    static func torqueEdge(_ age: Double) -> Double {
        Easing.settle(age, 2 * torqueUnit)
    }

    /// Torque's one in-ease: easeInCubic, for the line leaving.
    static func torqueIn(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t
    }
}

/// A turn about a vertical axis, drawn in 2D: the view is squashed by the
/// cosine of `angle`, sheared a little for the keystone and, given the space
/// it is fitted into (`available`), scaled to fit it and carried round the
/// column (a face's centre swings by half its width times the sine).
struct TorqueTurn: GeometryEffect {
    var angle: Double
    var available: CGSize?
    /// How far below the stage's middle a face may reach before the song's
    /// kept title: one with more rows than that stands higher by the rest.
    var clear: CGFloat?

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(Self.transform(angle: angle, size: size, available: available)
            .concatenating(CGAffineTransform(translationX: 0, y: -Self.lift(size: size, available: available, clear: clear))))
    }

    /// (A face is tipped by 4 degrees, so its lower corner hangs a little.)
    static func lift(size: CGSize, available: CGSize?, clear: CGFloat?) -> CGFloat {
        guard let available, let clear else { return 0 }
        let fit = LyricStageFit.scale(content: size, available: available), half = size.height * fit / 2
        return min(max(0, half + size.width * fit * 0.035 + available.height * 0.02 - clear), max(0, available.height / 2 - half))
    }

    nonisolated static func transform(angle: Double, size: CGSize, available: CGSize?, swings: Bool = false) -> CGAffineTransform {
        let fit = available.map { LyricStageFit.scale(content: size, available: $0) } ?? 1
        let radians = min(max(angle, -90), 90) * .pi / 180
        let c = CGFloat(max(cos(radians), 0.001))
        let s = CGFloat(sin(radians))
        let swing = available == nil && !swings ? 0 : size.width * fit / 2 * s
        let centre = CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)
        let scaled = centre.concatenating(CGAffineTransform(scaleX: fit, y: fit))
        let turned = scaled.concatenating(CGAffineTransform(a: c, b: -s * 0.1, c: 0, d: 1 - 0.08 * abs(s),
                                                            tx: swing, ty: 0))
        return turned.concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
    }
}

/// A word turned with its row about the middle of the face it is on (`TorqueTurn`'s own transform), and darker the further round it is.
struct TorqueRowTurn: ViewModifier {
    static let face = "torque.face"
    var angle: Double

    func body(content: Content) -> some View {
        let angle = angle
        content.visualEffect { word, place in
            let face = place.bounds(of: .named(Self.face)) ?? CGRect(origin: .zero, size: place.size), toward = max(0, cos(min(abs(angle), 90) * .pi / 180))
            let turn = CGAffineTransform(translationX: -face.minX, y: -face.minY)
                .concatenating(TorqueTurn.transform(angle: angle, size: face.size, available: nil, swings: true)).concatenating(CGAffineTransform(translationX: face.minX, y: face.minY))
            return word.transformEffect(abs(angle) < 0.01 ? .identity : turn).brightness(-0.45 * (1 - toward)).opacity(pow(toward, 1.5))
        }
    }
}

/// A word's thick edge: the word drawn step by step on its way back, the
/// furthest and darkest first (`torqueEdgeShade`).
@available(macOS 15.0, *)
private struct TorqueEdge: TextRenderer {
    let steps: Int
    let across: CGFloat, down: CGFloat

    var displayPadding: EdgeInsets { EdgeInsets(top: 2, leading: abs(across) + 2, bottom: down + 2, trailing: abs(across) + 2) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for step in (1...max(1, steps)).reversed() {
            let share = CGFloat(step) / CGFloat(max(1, steps))
            var copy = context
            copy.translateBy(x: across * share, y: down * share)
            copy.addFilter(.colorMultiply(Color(white: StageLyricView.torqueEdgeShade(share))))
            for line in layout { copy.draw(line, options: .disablesSubpixelQuantization) }
        }
    }
}

/// Sets a Torque face: rows of words sharing a baseline, stacked, flush to
/// one side. Reports the face's own size; `TorqueTurn` fits it to the stage.
struct TorqueFaceLayout: Layout {
    /// Rows, as indices into the subviews.
    var rows: [[Int]]
    var trailing: Bool
    var rightToLeft: Bool
    var wordGap: CGFloat
    var rowGap: CGFloat
    /// The least gap beside a word, as a share of the taller neighbour's
    /// height: a big word swells as it is sung and closed up on a small one.
    var spread: CGFloat = 0
    /// Room under each row for the reading of it, and how wide the widest of those is.
    var under: [CGFloat] = []
    var least: CGFloat = 0
    /// With readings between them the rows stand by their ink, how far each
    /// word's is over and under its baseline, not by their line boxes.
    var inks: [Ink] = []
    struct Ink: Equatable { var up: CGFloat, down: CGFloat }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let measured = Self.measure(subviews)
        return Self.arrange(measured.sizes, baselines: measured.baselines, rows: rows, trailing: trailing,
                            rightToLeft: rightToLeft, wordGap: wordGap, rowGap: rowGap, spread: spread, under: under, least: least, inks: inks).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let measured = Self.measure(subviews)
        let laid = Self.arrange(measured.sizes, baselines: measured.baselines, rows: rows, trailing: trailing,
                                rightToLeft: rightToLeft, wordGap: wordGap, rowGap: rowGap, spread: spread, under: under, least: least, inks: inks)
        let origin = CGPoint(x: bounds.midX - laid.size.width / 2, y: bounds.midY - laid.size.height / 2)
        for (index, subview) in subviews.enumerated() where laid.frames.indices.contains(index) {
            let frame = laid.frames[index]
            subview.place(at: CGPoint(x: origin.x + frame.midX, y: origin.y + frame.midY), anchor: .center,
                          proposal: ProposedViewSize(measured.sizes[index]))
        }
    }

    private static func measure(_ subviews: Subviews) -> (sizes: [CGSize], baselines: [CGFloat]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let baselines = subviews.map { $0.dimensions(in: .unspecified)[VerticalAlignment.firstTextBaseline] }
        return (sizes, baselines)
    }

    /// Each word's box from the face's top-left corner, and the face's size.
    /// Words in a row share a baseline; a word in no row is placed nowhere
    /// (a zero box at the origin).
    static func arrange(_ sizes: [CGSize], baselines: [CGFloat], rows: [[Int]], trailing: Bool, rightToLeft: Bool,
                        wordGap: CGFloat, rowGap: CGFloat, spread: CGFloat = 0, under: [CGFloat] = [], least: CGFloat = 0, inks: [Ink] = []) -> (size: CGSize, frames: [CGRect]) {
        var frames = [CGRect](repeating: .zero, count: sizes.count)
        let valid = rows.map { row in row.filter { sizes.indices.contains($0) } }.filter { !$0.isEmpty }
        guard !valid.isEmpty else { return (.zero, frames) }
        func baseline(_ index: Int) -> CGFloat {
            let measured = baselines.indices.contains(index) ? baselines[index] : sizes[index].height * 0.8
            return min(sizes[index].height, max(0, measured))
        }
        func gap(_ one: Int, _ other: Int) -> CGFloat { max(wordGap, spread * max(sizes[one].height, sizes[other].height)) }
        let widths: [CGFloat] = valid.map { row in
            var width: CGFloat = 0
            for (place, index) in row.enumerated() {
                width += sizes[index].width
                if place + 1 < row.count { width += gap(index, row[place + 1]) }
            }
            return width
        }
        let widest = max(least, widths.max() ?? 0)
        var top: CGFloat = 0
        for (r, row) in valid.enumerated() {
            let inked = inks.count == sizes.count
            let ascent = row.map { inked ? inks[$0].up : baseline($0) }.max() ?? 0
            let descent = row.map { inked ? inks[$0].down : sizes[$0].height - baseline($0) }.max() ?? 0
            var x = trailing ? widest - widths[r] : 0
            let ordered = rightToLeft ? Array(row.reversed()) : row
            for (place, index) in ordered.enumerated() {
                let size = sizes[index]
                frames[index] = CGRect(x: x, y: top + ascent - baseline(index), width: size.width, height: size.height)
                x += size.width + (ordered.indices.contains(place + 1) ? gap(index, ordered[place + 1]) : 0)
            }
            top += ascent + descent + (under.indices.contains(r) ? under[r] : 0) + (r < valid.count - 1 && !inked ? rowGap : 0)
        }
        return (CGSize(width: widest, height: max(0, top)), frames)
    }
}
