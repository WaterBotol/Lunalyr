import SwiftUI

// Road: what goes with the words, and the break (`BoldRest.swift`).
//
// The reading is painted on the road at its word's feet, as lane lettering is:
// flat on it, drawn long so that whoever drives reads it as it should be, and
// it stays behind on the road with its word. An answer is oncoming traffic: it
// comes out of the distance on the other side, is read as it draws near, and is
// past you. In a break the line runs away over the crest as it always does, and
// one drives on: along both sides of the road stand its words again, letter by
// letter into the distance, each as tall as the music there, the low close by
// and the high far off, while the road takes a slow bend this way and that. The
// last of them are the next line's, and one sees from far off where they stop:
// there it is sung again.

extension RoadGeometry {
    /// The answers' own side of the road and height over it (1 on the road, 0
    /// at the horizon).
    static let oncoming = 1.70, overRoad = 0.20
    /// Where the letters stand along the road in a break, in half road widths.
    static let verge = 0.84

    /// How far off an answer is: out of the distance as it is sung, drawing
    /// near meanwhile, and past once it is over.
    static func oncoming(start: Double, end: Double, leaves: Double, at time: Double) -> Double {
        let near = 2.75 - 0.60 * min(1.3, max(0, (time - start) / max(0.8, end - start)))
        let comes = StageCurve.spring(time - start + 0.42, 7.5), goes = max(0, time - passes(start: start, end: end, leaves: leaves))
        return max(0.05, near + 9 * (1 - comes) - 2.6 * goes * goes - 0.4 * goes)
    }
    static func passes(start: Double, end: Double, leaves: Double) -> Double { min(max(end + 0.30, start + 0.9), max(end, leaves)) }
}

@MainActor
enum RoadRest {
    /// How a word stands on the road at the front, before its distance is told.
    struct Stand {
        var size: CGFloat
        /// Its width there, and by how much it was made smaller to fit.
        var width: CGFloat, fitted: CGFloat
        /// How far its baseline is under its foot.
        var under: CGFloat

        init(role: StageLyricView.TorqueRole, box: StageTypeBox, unit: CGFloat, frame: RoadGeometry.Frame) {
            size = StageLyricView.roadSize(role, unit: unit)
            let natural = box.advance / 100 * size
            fitted = min(1, RoadGeometry.widest(in: frame) / max(1, natural))
            width = natural * fitted
            under = size * RoadGeometry.descent - box.descent / 100 * size * fitted
        }
    }

    /// Where a point painted on the road goes. The word's foot is `z` away and
    /// `middle` across; the letter's point is `dx` beside it and `up` over its
    /// baseline, in points at the front.
    struct Paint {
        let frame: RoadGeometry.Frame
        let z: Double, middle: Double, cap: Double
        /// How far off the letters' heads and feet are, against the word's own foot.
        let head: Double, foot: Double

        init(frame: RoadGeometry.Frame, z: Double, middle: Double, size: Double, cap: Double, clear: Double) {
            self.frame = frame; self.z = z; self.middle = middle; self.cap = cap
            let fall = Double(frame.front - frame.horizon)
            head = 1 / (1 + clear / fall); foot = 1 / (1 + (clear + cap * 0.92) / fall)
        }

        func callAsFunction(_ dx: Double, _ up: Double) -> CGPoint {
            let far = z * max(0.2, foot + (head - foot) * up / max(1, cap))
            return CGPoint(x: Double(frame.centre) + (middle + dx * foot) / far, y: Double(frame.horizon) + Double(frame.front - frame.horizon) / far)
        }
    }

    /// A word painted there, each letter lit as `lit` says.
    static func paint(_ word: StageAsideWord, from pen: Double, size: CGFloat, on road: Paint, rest: Color, sung: Color, waiting: Double, strength: Double, lit: (Int) -> Double, with brush: inout StageBrush) {
        for (i, letter) in word.type.letters.enumerated() {
            let shape = letter.path.mapped { point in road(pen + Double((letter.x + point.x) * size), -Double(point.y * size)) }
            let lit = lit(i), whole = StageGlyphs.Letter(x: 0, advance: letter.advance, path: shape)
            if lit < 1 { brush.letter(whole, .identity, rest, strength * waiting * (1 - lit * 0.5)) }
            brush.letter(whole, .identity, sung, strength * lit)
        }
    }

    /// The size a reading is painted in under a word `width` wide and `size` large.
    static func paintSize(_ ems: CGFloat, width: CGFloat, size: CGFloat, most: CGFloat) -> CGFloat {
        min(most / max(0.1, ems), max(size * 0.46, min(size * 0.62, width / max(0.1, ems))))
    }
}

extension Path {
    /// Every point of it moved by `place`.
    func mapped(_ place: (CGPoint) -> CGPoint) -> Path {
        var path = Path()
        forEach { element in
            switch element {
            case .move(let to): path.move(to: place(to))
            case .line(let to): path.addLine(to: place(to))
            case .quadCurve(let to, let c): path.addQuadCurve(to: place(to), control: place(c))
            case .curve(let to, let c, let d): path.addCurve(to: place(to), control1: place(c), control2: place(d))
            case .closeSubpath: path.closeSubpath()
            }
        }
        return path
    }
}

extension StageLyricView {
    /// The readings painted on the road, and the answers coming the other way.
    @ViewBuilder
    func roadAsides(_ runs: [StageRun], plan: RoadPlan, poses: [RoadPose], frame: RoadGeometry.Frame, lane: Double) -> some View {
        let read = readingWords(runs), groups = answerWords(runs)
        if !read.isEmpty || !groups.isEmpty {
            let over = CGSize(width: stageSize.width * 0.125, height: stageSize.height * 0.20)
            let face = LyricFontIdentity(settings: settings)
            Canvas { context, _ in
                context.translateBy(x: over.width, y: over.height)
                var brush = StageBrush(context: context)
                for words in groups { answer(words, plan: plan, frame: frame, lane: lane, with: &brush) }
                guard !read.isEmpty else { return }
                let most = stageSize.width * 1.02, gap: CGFloat = 0.30
                if plan.lineTimed {
                    // A line timed as one stands along the road at once: its reading is one line across it.
                    let ems = read.reduce(CGFloat(0)) { $0 + $1.type.advance } + gap * CGFloat(read.count - 1), size = min(most / max(0.1, ems), unit * 1.1)
                    let there = (poses.map(\.opacity).max() ?? 0), sample = sample(runs[0], of: runs.count)
                    let road = RoadRest.Paint(frame: frame, z: 1, middle: 0, size: Double(size), cap: Double(size) * 0.72, clear: Double(unit) * 0.75)
                    var pen = -Double(ems * size) / 2
                    for word in read {
                        RoadRest.paint(word, from: pen, size: size, on: road, rest: sample.rest, sung: sample.sung, waiting: 0.5, strength: there, lit: { _ in 1 }, with: &brush)
                        pen += Double((word.type.advance + gap) * size)
                    }
                    return
                }
                for run in runs {
                    let own = read.filter { $0.run == run.id }, pose = poses[run.id]
                    // It is there once its word has come in over it, and driven over as the next one lands.
                    let lands = reduceMotion ? 1 : Easing.smoothstep((RoadGeometry.arrival(time - (plan.clocks[run.id] - StageMotion.lead), speed: lineSpeed) - 0.78) / 0.18)
                    let away = max(0, pose.slot), strength = pose.opacity * lands * (1 - Easing.smoothstep((away - 0.12) / 0.55))
                    guard !own.isEmpty, strength > 0.004 else { continue }
                    let stand = RoadRest.Stand(role: plan.roles[run.id], box: box(run, face: face), unit: unit, frame: frame), z = 1 / RoadGeometry.scale(slot: away)
                    let ems = own.reduce(CGFloat(0)) { $0 + $1.type.advance } + gap * CGFloat(own.count - 1), size = RoadRest.paintSize(ems, width: stand.width, size: stand.size, most: most)
                    let at = RoadGeometry.across(lane: lane, lateral: plan.lateral[run.id]) * Double(frame.halfRoad)
                    // Under its word, and in from the picture's edge.
                    let middle = Double(RoadGeometry.inward(at, width: stand.width, in: frame)), half = Double(ems * size) / 2, edge = max(0, Double(stageSize.width) * 0.56 - half)
                    let sample = sample(run, of: runs.count), sung = RoadGeometry.duetTint(roadLinePart) ?? sample.sung
                    let road = RoadRest.Paint(frame: frame, z: z, middle: min(edge, max(-edge, middle)), size: Double(size), cap: Double(size) * 0.72, clear: Double(stand.size) * 0.27)
                    var pen = -half
                    for word in own {
                        RoadRest.paint(word, from: pen, size: size, on: road, rest: sample.rest, sung: sung, waiting: 0.5, strength: strength,
                                       lit: { StageLit.letter($0, of: word.type.letters.count, start: word.start, end: word.end, at: time, still: reduceMotion) }, with: &brush)
                        pen += Double((word.type.advance + gap) * size)
                    }
                }
            }
            .padding(.horizontal, -over.width).padding(.vertical, -over.height)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// One answer on its way towards you, on the side the lead has free.
    private func answer(_ words: [StageAsideWord], plan: RoadPlan, frame: RoadGeometry.Frame, lane: Double, with brush: inout StageBrush) {
        guard let first = words.first, let end = words.map(\.end).max() else { return }
        let leaves = carry?.outgoing.map(StageMotion.roadHandover) ?? exitStart, goes = RoadGeometry.passes(start: first.start, end: end, leaves: leaves)
        guard time > first.start - 0.5, time < goes + 1.2 else { return }
        let lateral = plan.lateral.indices.contains(first.run) ? plan.lateral[first.run] : 0, side: Double = lane != 0 ? -lane : lateral > 0 ? -1 : 1
        let z = reduceMotion ? 2.3 : RoadGeometry.oncoming(start: first.start, end: end, leaves: leaves, at: time)
        let gap: CGFloat = 0.30, ems = words.reduce(CGFloat(0)) { $0 + $1.type.advance } + gap * CGFloat(words.count - 1)
        let size = min(unit * 2.3, frame.stage.width * 0.84 / max(0.1, ems)), k = CGFloat(1 / z)
        let far = 1 - Easing.smoothstep((z - 4.5) / 5), near = Easing.smoothstep((z - 0.35) / 0.35)
        let fade = reduceMotion ? Easing.smoothstep((time - first.start + 0.3) / 0.3) * (1 - Easing.smoothstep((time - goes) / 0.4)) : far * near
        guard fade > 0.004 else { return }
        let sample = ink.sample(slot: 0.5, seed: UInt64(abs(seed &+ 31))), sung = sample.sweeps ? sample.sung : sample.rest
        let y = frame.horizon + (frame.front - frame.horizon) * CGFloat(RoadGeometry.overRoad) * k + size * 0.3 * k
        var pen = frame.centre + CGFloat(side * RoadGeometry.oncoming) * frame.halfRoad * k - ems * size * k / 2
        for word in words {
            for (i, letter) in word.type.letters.enumerated() {
                let lit = StageLit.letter(i, of: word.type.letters.count, start: word.start, end: word.end, at: time, still: reduceMotion)
                let place = CGAffineTransform(a: size * k, b: 0, c: 0, d: size * k, tx: pen + letter.x * size * k, ty: y)
                if lit < 1 { brush.letter(letter, place, sample.rest, fade * 0.5 * (1 - lit * 0.5)) }
                brush.letter(letter, place, sung, fade * lit)
            }
            pen += (word.type.advance + gap) * size * k
        }
    }
}

// MARK: - The break

extension RoadRest {
    /// How far one has driven since the break began, in road units.
    struct Drive {
        var takes: Double, speed: Double
        static let ramp = 1.6
        func way(_ t: Double) -> Double {
            let s = max(0, t - takes)
            return speed * (s < Self.ramp ? s * s / (2 * Self.ramp) : s - Self.ramp / 2)
        }
    }

    /// A line of words along the roadside: letters by how far on they are, in type sizes.
    @MainActor private struct Side {
        struct Glyph { var letter: StageGlyphs.Letter, at: CGFloat, word: ClosedRange<CGFloat>, colour: Color, next: Bool }
        var glyphs: [Glyph] = [], length: CGFloat = 0

        mutating func add(_ words: [StageWordset.Word], next: Bool) {
            for word in words {
                let whole = length...(length + word.type.advance)
                for letter in word.type.letters { glyphs.append(Glyph(letter: letter, at: length + letter.x, word: whole, colour: next ? word.rest : word.sung, next: next)) }
                length += word.box.advance / 100 + 0.42
            }
        }
    }

    static func draw(_ at: StageRest, ink: LyricInk, stage: CGSize, reach: CGSize, with brush: inout StageBrush) {
        let rest = at.rest, time = rest.time, frame = RoadGeometry.Frame(stage: stage), span = rest.span
        guard let line = at.before ?? at.after else { return }
        let before = StageWordset(at.before, marks: at.marks.before, ink: ink, sung: true), after = StageWordset(at.after, marks: at.marks.after, ink: ink, sung: false)

        // Along the road: the line over and over, and at the end the next one.
        let size = Double(line.unit) * 2.15, unit = Double(stage.width) * 0.80, em = size / unit
        var echo = Side(), last = Side()
        echo.add(before.words.isEmpty ? after.words : before.words, next: false)
        guard echo.length > 0 else { return }
        let drive = Drive(takes: rest.takes, speed: 0.42 + 0.34 * min(1, max(0, at.energy))), way = drive.way(time)
        // As much of the next line as goes by in three seconds, and none in a break too short for it.
        for word in after.words where rest.gives.isFinite && !before.words.isEmpty {
            guard Double(last.length + word.box.advance / 100) * em < min(3.2, span * 0.34) * drive.speed + 0.1 else { break }
            last.add([word], next: true)
        }
        // (The last letter goes out of the picture a moment before the singing; on a very wide one it is let go there.)
        let ends = rest.gives.isFinite ? drive.way(rest.gives - min(0.16, 0.08 * span)) + 0.68 : Double.infinity
        let there = rest.gives.isFinite ? Easing.smoothstep((rest.left - 0.02) / 0.16) : 1
        let hold = Easing.smoothstep((rest.since - 0.5) / min(1.8, 0.4 * span)), grown = 0.7 + 0.3 * Easing.smoothstep(rest.since / 14)

        // The road's bends and rises, slow and never twice the same.
        let bends = RoadMarkings.chosen != .none ? 0 : Easing.smoothstep((rest.since - 1.5) / 5) * (rest.gives.isFinite ? Easing.smoothstep((rest.left - 0.6) / 2.6) : 1)
        let bend = bends * Double(stage.width) * (0.18 * sin(rest.since * 0.21) + 0.10 * sin(rest.since * 0.37 + 0.8) - 0.10 * sin(0.8)), rise = bends * Double(stage.height) * 0.10 * sin(rest.since * 0.29)
        /// A point `x` half roads across, `up` points over the road, `z` away.
        func point(_ x: Double, _ up: Double, _ z: Double) -> CGPoint {
            let k = 1 / z, far = max(0, 1 - k), off = far * far
            return CGPoint(x: Double(frame.centre) + x * Double(frame.halfRoad) * k + bend * off,
                           y: Double(frame.horizon) + (Double(frame.front - frame.horizon) - up) * k - rise * off)
        }

        /// One letter along the road on `side`, its near or far edge first as it is read.
        func stand(_ glyph: Side.Glyph, from: Double, side: Double) {
            let near = side > 0 ? from - Double(glyph.at + glyph.letter.advance) * em : from + Double(glyph.at) * em, z = near - way, wide = Double(glyph.letter.advance) * em
            guard z + wide > 0.42, z < 10, near + wide <= ends + 0.02 else { return }
            let middle = max(0.42, z + wide / 2)
            // They stand up one after another out of the distance, and the near ones are gone past the edge.
            let up = Easing.smoothstep((rest.since - 0.10 - 0.055 * min(9, max(0, 9 - middle))) / 0.8)
            let strength = up * (1 - Easing.smoothstep((middle - 5) / 5)) * Easing.smoothstep((middle - 0.42) / 0.12) * (glyph.next ? 0.85 : 1) * there
            guard strength > 0.006 else { return }
            let slot = min(1, max(0, log(middle / 0.55) / log(13))), tall = up * (0.80 + 0.35 * hold + hold * grown * 4.6 * max(0, rest.voice(slot) - 0.08) * min(1, 0.04 + 0.60 * middle))
            let path = glyph.letter.path.mapped { p in
                let along = Double(p.x) * em
                return point(side * RoadGeometry.verge, -Double(p.y) * size * tall, max(0.24, side > 0 ? z + wide - along : z + along))
            }
            brush.letter(StageGlyphs.Letter(x: 0, advance: 0, path: path), .identity, glyph.colour, strength)
        }

        for side in [-1.0, 1.0] {
            // On the left the words run away from you, on the right towards you.
            let next = Double(max(0, last.length - 0.42)) * em, joins = ends - next, one = Double(echo.length) * em, shift = side > 0 ? one * 0.45 : 0
            let seen = min(way + 10, joins)
            var k = Int(((way - shift) / one).rounded(.down)) - 1
            while shift + one * Double(k) < seen + one {
                let start = shift + one * Double(k)
                for glyph in echo.glyphs {
                    // (No word, nor part of one, in the room the next line has.)
                    let far = side > 0 ? start + one - Double(glyph.word.lowerBound) * em : start + Double(glyph.word.upperBound) * em
                    if far < joins - (joins < ends ? em * 0.42 : -0.02) { stand(glyph, from: side > 0 ? start + one : start, side: side) }
                }
                k += 1
            }
            if joins.isFinite { for glyph in last.glyphs { stand(glyph, from: side > 0 ? ends : joins, side: side) } }
        }

        // The line before, over the crest as it always goes (`roadPose`), and
        // slower in a break that has time for nothing else.
        let gone = rest.since * (0.45 + 0.55 * Easing.smoothstep((span - 1.0) / 2.2))
        guard !before.words.isEmpty, gone < 0.9 else { return }
        let plan = StageLyricView.roadPlan(before.runs), lane = RoadGeometry.lane(for: at.part)
        for word in before.words {
            let id = word.run.id, pose = StageLyricView.roadPose(id, plan: plan, runs: before.runs, at: rest.takes + gone, speed: line.lineSpeed, exitStart: rest.takes + 0.12)
            let stand = Stand(role: plan.roles[id], box: word.box, unit: line.unit, frame: frame), scale = CGFloat(RoadGeometry.scale(slot: pose.slot))
            let foot = RoadGeometry.point(slot: pose.slot, across: RoadGeometry.across(lane: lane, lateral: plan.lateral[id]), in: frame), wide = stand.width * scale
            let left = frame.centre + RoadGeometry.inward(Double(foot.x - frame.centre), width: wide, in: frame) - wide / 2, em = stand.size * stand.fitted * scale
            let strength = pose.opacity * (id == before.runs.count - 1 ? 1 : 0.86)
            for letter in word.type.letters {
                brush.letter(letter, CGAffineTransform(a: em, b: 0, c: 0, d: em, tx: left + letter.x * em, ty: foot.y + (stand.under - before.lift * stand.size) * scale), word.sung, strength)
            }
        }
    }
}
