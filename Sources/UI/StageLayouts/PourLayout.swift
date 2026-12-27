import SwiftUI
import simd

/// Pour: the line stands there from the start, colour on colour, and never
/// moves. Paint is poured down over it: it runs over each word as it is
/// sung, and the letters come up pale through it. The next line comes in a
/// sheet of its own colour, down over everything.
///
/// What the paint has reached is one edge (`Edge`), worked out from the plan
/// and the time alone. The ground draws the fields, the letters still to
/// come and the paint over them; the line's own view the pale letters, cut
/// by that same edge. So the line can be read before its view is there, and
/// what is covered is covered by the paint and not by anybody's clipping.
///
/// The edge is thick because it is slow to turn a corner: each row's fall is
/// worked out at a few columns, smoothed across them, and a curve is put
/// through what comes out. Its runs are shapes of their own, hanging from
/// where the edge comes to rest; the next row's paint takes them in.
///
/// A word's reading floats: the paint brings it down on its edge and sets it
/// on the row it comes to rest under (`Reading`). Another voice wells up from
/// the foot, in a third paint and with its words on it (`Swell`). In a break
/// the edge is a sea that the music moves, long waves from the low of it and
/// ripples from the high, and what stands there is seen over it and under it
/// (`Sea`).
enum PourLayout: PosterLayout {
    static let timing = LyricComposition.pour.posterTiming!
    static let restShare = 0.078
    nonisolated static let sets: PosterSets = .all

    // MARK: The plan

    struct Plan {
        struct Word {
            var word: PosterLine.Word
            var type: PosterType
            /// Its baseline's start, and an em, in points.
            var at: PosterPoint, size: Double
            var row: Int
            /// Its ink, and its letters where they stand.
            var box: CGRect
            var path: Path
            /// When the paint starts down over its first letter and its last.
            var pours = 0.0...0.0
            var reading: Reading? = nil
            func place(_ p: PosterPoint) -> PosterPoint { at + p * size }
        }
        struct Row { var words: Range<Int>, box: CGRect, path: Path }
        /// The paint coming down over one row, by column.
        struct Fall {
            /// Where its edge comes to rest.
            var rest: [Double]
            var begins: [Double], spans: [Double]
            /// How far a column's neighbours take part in it.
            var soft: [Double]
            var from = 0.0, done = 0.0
            init(rest: [Double], begins: [Double], spans: [Double], soft: [Double]) {
                self.rest = rest; self.begins = begins; self.spans = spans; self.soft = soft
                from = begins.min() ?? 0
                done = zip(begins, spans).map { $0 + $1 }.max() ?? 0
            }
        }
        /// Paint that gets ahead of the edge, and stops.
        struct Run {
            var x: Double
            /// Where the edge rests at its left foot, over it, and at its
            /// right, and how it slopes there.
            var left: Double, top: Double, right: Double
            var slopes: (Double, Double)
            /// Half its width, how far it gets, and how long it takes.
            var half: Double, length: Double
            var starts: Double, span: Double
            static let shoulder = 4.6
        }
        var words: [Word], rows: [Row]
        var falls: [Fall]
        /// Over the rest of the screen when the line is done, if there is time (`floods`).
        var flood: Fall
        var runs: [Run]
        /// The times nothing moves, and the edge then.
        var stills: [(from: Double, to: Double, edge: Edge)] = []
        var line: PosterLine
        var start: Double { line.start }
        /// All the picture, and the columns across it.
        var picture: CGRect
        var x0: Double, step: Double
        var top: Double { picture.minY - picture.height * 0.03 }
        var swell: Swell? = nil
        /// Its words one by one, as they stand in a break.
        var stands: [Stand] = []
    }

    /// How a word sounds, in the space its row's paint comes to rest under.
    struct Reading {
        var type: PosterType, at: PosterPoint, size: Double
        var box: CGRect, path: Path
        /// Where the edge lies when it is there, and how far over that it is first seen on it.
        var floor: Double, ride: Double
        /// By letter: its middle, and when the edge is at rest under it.
        var lands: [(x: Double, at: Double)] = []
    }

    /// Enough of them that a corner is round at 2560 points.
    static let columns = 145

    /// How far the paint has got: it covers all above.
    struct Edge {
        /// By column.
        var y: [Double]
        var x0: Double, step: Double
        /// What hangs from it, and how far each has got.
        var runs: [(run: Plan.Run, far: Double)] = []
        /// Its highest and its lowest point, runs and all.
        var low: Double, high: Double
        var region: Path

        init(_ y: [Double], x0: Double, step: Double, top: Double, runs: [(run: Plan.Run, far: Double)] = []) {
            self.y = y; self.x0 = x0; self.step = step; self.runs = runs
            low = y.min() ?? 0
            high = runs.reduce(y.max() ?? 0) { max($0, $1.run.top + $1.far) }
            region = Edge.path(y, x0: x0, step: step, to: min(top, low))
            for hang in runs { Edge.hang(hang.run, hang.far, on: &region) }
        }

        private func span(_ box: CGRect) -> ClosedRange<Int> {
            let a = min(y.count - 1, max(0, Int(((box.minX - x0) / step).rounded(.down)))), b = min(y.count - 1, max(a, Int(((box.maxX - x0) / step).rounded(.up))))
            return a...b
        }
        /// All of `box` is under the paint.
        func covers(_ box: CGRect) -> Bool { low >= box.maxY || (high >= box.maxY && y[span(box)].allSatisfy { $0 >= box.maxY }) }
        /// Some of it is.
        func touches(_ box: CGRect) -> Bool {
            guard high > box.minY else { return false }
            return y[span(box)].contains { $0 > box.minY } || runs.contains { $0.run.top + $0.far > box.minY && abs($0.run.x - box.midX) < box.width / 2 + $0.run.half * Plan.Run.shoulder }
        }
        func height(at x: Double) -> Double {
            let at = min(Double(y.count) - 1.001, max(0, (x - x0) / step)), i = Int(at)
            return y[i] + (y[i + 1] - y[i]) * (at - Double(i))
        }

        /// A curve through the columns that never swings past one of them,
        /// closed along `to`.
        static func path(_ y: [Double], x0: Double, step: Double, to: Double) -> Path {
            func slope(_ i: Int) -> Double {
                guard i > 0, i < y.count - 1 else { return 0 }
                let a = y[i] - y[i - 1], b = y[i + 1] - y[i]
                return a * b <= 0 ? 0 : 2 * a * b / (a + b)
            }
            var path = Path(), last = slope(0)
            path.move(to: CGPoint(x: x0, y: to))
            path.addLine(to: CGPoint(x: x0, y: y[0]))
            for i in 1..<y.count {
                let next = slope(i), x = x0 + Double(i) * step
                if abs(last) + abs(next) + abs(y[i] - y[i - 1]) < 0.02 {
                    // (Where it is flat, one long line will do.)
                    if i == y.count - 1 || abs(y[i + 1] - y[i]) >= 0.004 { path.addLine(to: CGPoint(x: x, y: y[i])) }
                } else {
                    path.addCurve(to: CGPoint(x: x, y: y[i]), control1: CGPoint(x: x - step * 2 / 3, y: y[i - 1] + last / 3), control2: CGPoint(x: x - step / 3, y: y[i] - next / 3))
                }
                last = next
            }
            path.addLine(to: CGPoint(x: x0 + Double(y.count - 1) * step, y: to))
            path.closeSubpath()
            return path
        }

        /// A run: a soft shoulder on each side, straight down, a round end.
        /// Wound as the paint is, so that the two are one shape.
        static func hang(_ run: Plan.Run, _ far: Double, on path: inout Path) {
            let w = run.half, foot = w * Plan.Run.shoulder, bend = min(far * 0.55, w * 2.6), round = min(far - bend, w * 1.15)
            let neck = w * (1 - 0.12 * min(1, far / (5 * w))), tip = run.top + far, out = (foot - neck) * 0.46
            func at(_ side: Double, _ dx: Double, _ y: Double) -> CGPoint { CGPoint(x: run.x + side * dx, y: y) }
            path.move(to: at(-1, foot, min(run.left, run.top) - 1))
            path.addLine(to: at(-1, foot, run.left))
            path.addCurve(to: at(-1, neck, run.top + bend), control1: at(-1, foot - out, run.left + run.slopes.0 * out), control2: at(-1, neck, run.top + bend * 0.52))
            path.addLine(to: at(-1, w, tip - round))
            path.addCurve(to: at(1, 0, tip), control1: at(-1, w, tip - round * 0.42), control2: at(-1, w * 0.58, tip))
            path.addCurve(to: at(1, w, tip - round), control1: at(1, w * 0.58, tip), control2: at(1, w, tip - round * 0.42))
            path.addLine(to: at(1, neck, run.top + bend))
            path.addCurve(to: at(1, foot, run.right), control1: at(1, neck, run.top + bend * 0.52), control2: at(1, foot - out, run.right - run.slopes.1 * out))
            path.addLine(to: at(1, foot, min(run.right, run.top) - 1))
            path.closeSubpath()
        }
    }

    // MARK: The edge at a moment

    /// Away at once, softly to where it stops, and stopped for good.
    nonisolated static func glide(_ u: Double) -> Double {
        guard u > 0 else { return 0 }
        guard u < 1 else { return 1 }
        let x = pow(u, 0.70)
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    /// How far down the paint has run in each column, without its runs.
    static func heights(_ plan: Plan, at t: Double, flooded: Bool = false) -> [Double] {
        var y = [Double](repeating: plan.top, count: columns), before = y
        for fall in flooded ? plan.falls + [plan.flood] : plan.falls {
            guard t > fall.from else { break }
            if t >= fall.done {
                for c in y.indices { y[c] += fall.rest[c] - before[c] }
            } else {
                let share = fall.begins.indices.map { glide((t - fall.begins[$0]) / fall.spans[$0]) }
                let reach = fall.soft.count - 1
                for c in y.indices {
                    var part = share[c] * fall.soft[0]
                    for d in 1...max(1, reach) where d <= reach { part += (share[max(0, c - d)] + share[min(columns - 1, c + d)]) * fall.soft[d] }
                    y[c] += (fall.rest[c] - before[c]) * part
                }
            }
            before = fall.rest
        }
        return y
    }

    /// The paint's edge at `t`; under `sheet`, the one the line itself comes
    /// in, it can be no lower than that. `runs`: not where there is no paint
    /// to be seen, only letters (they would be specks on the next row).
    static func edge(_ plan: Plan, at t: Double, flooded: Bool = false, under sheet: Edge? = nil, runs hangs: Bool = true) -> Edge {
        if sheet == nil, hangs, !flooded || t < plan.flood.from, let still = plan.stills.first(where: { t >= $0.from && t <= $0.to }) { return still.edge }
        var y = heights(plan, at: t, flooded: flooded)
        if let sheet { for c in y.indices { y[c] = min(y[c], sheet.y[c]) } }
        let made = Edge(y, x0: plan.x0, step: plan.step, top: plan.top)
        guard hangs else { return made }
        let runs = plan.runs.compactMap { run -> (run: Plan.Run, far: Double)? in
            let u = min(1, (t - run.starts) / run.span)
            guard u > 0 else { return nil }
            let far = run.length * (1 - (1 - u) * (1 - u) * (1 - u)), tip = run.top + far
            guard far > 0.3, tip > made.height(at: run.x - run.half) || tip > made.height(at: run.x + run.half) else { return nil }
            if let sheet, sheet.height(at: run.x) < tip { return nil }
            return (run, far)
        }
        return runs.isEmpty ? made : Edge(y, x0: plan.x0, step: plan.step, top: plan.top, runs: runs)
    }

    /// The edge of a whole sheet of paint `share` of its way down the screen.
    static func sheet(_ plan: Plan, _ share: Double) -> Edge {
        let high = plan.picture.height, a = high * 0.081, b = high * 0.054, width = plan.picture.width, turn = Double(plan.line.seed)
        let y = (0..<columns).map { c -> Double in
            let x: Double = (plan.x0 + Double(c) * plan.step - plan.picture.minX) / width
            let level: Double = plan.picture.minY - a - b + (high + 2 * (a + b)) * share
            let slow: Double = a * sin(x * 7.1 + turn), quick: Double = b * sin(x * 15.3 + 1 + 2 * turn)
            return level + slow + quick
        }
        return Edge(y, x0: plan.x0, step: plan.step, top: plan.top - a - b)
    }

    /// 0 to 1: how far down the sheet with `plan`'s line in it is, from
    /// `turn` on. It is over the first word by that word's onset, however
    /// late it is let go.
    static func comes(_ plan: Plan, turn: Double, at t: Double) -> Double { glide((t - turn) / min(0.54, max(0.27, plan.start - turn + 0.10))) }

    /// Whether the paint runs on down over the rest of the screen when
    /// `plan`'s line is done: only where that is then let stand
    /// (`PosterWhole`). Otherwise the next sheet comes down over the paint
    /// where it is: two moves in a rush are one too many. A line with none
    /// after it (`goes` nil) runs off the foot as it stands.
    static func floods(_ plan: Plan, goes: Double?) -> Bool {
        goes.map { PosterWhole.fits(plan.line, from: plan.flood.from, move: plan.flood.done - plan.flood.from, leaves: $0, needed: true) } ?? false
    }

    // MARK: Colours

    /// What a line stands in and what is poured over it.
    struct Coats {
        var base: PosterPaint, over: PosterPaint
        /// The letters still to come: a little lighter than the base.
        var waiting: OKLab
        /// The readings still to come: smaller, and so a little stronger.
        var hinted: OKLab
        /// What the rows are printed in, in turn, where the paint has gone over them.
        var types: [OKLab]
        /// The readings under them: each row's in the next one's, or a little of the paint in it where there is but one.
        var read: [OKLab] { types.count > 1 ? types.indices.map { types[($0 + 1) % types.count] } : types.map { Perceptual.mix($0, over.field, 0.22) } }
    }

    static func coats(_ line: Int, _ paints: PosterPaints) -> Coats {
        let base = paints.line(line)
        // (Two colours cannot be three: the paint is then the base's own shade.)
        let over = ahead(paints).map { paints.line(line, $0) } ?? PosterPaint(field: base.shade, type: base.type)
        return Coats(base: base, over: over, waiting: waiting(on: base), hinted: waiting(on: base, faint: 2.3), types: Array(paints.types(on: over).prefix(3)))
    }

    /// How many lines on the paint's colour is the field's. One number for
    /// the song, or two lines running could be painted the same: whichever
    /// keeps the paint best apart from what it is poured on, from the next
    /// line's field, which comes down over it, and from that line's paint.
    static func ahead(_ paints: PosterPaints) -> Int? {
        let all = paints.all.map { SIMD3($0.field.l, $0.field.a, $0.field.b) }, count = all.count
        guard count > 2 else { return nil }
        func least(_ step: Int) -> Double {
            all.indices.map { i in
                let paint = all[(i + step) % count], next = min(simd_distance(paint, all[(i + 1) % count]), simd_distance(paint, all[(i + 1 + step) % count]))
                return min(simd_distance(paint, all[i]), next * 1.5)
            }.min() ?? 0
        }
        return (2..<count).max { least($0) < least($1) }
    }

    nonisolated static let faint = 1.7
    /// The field's own colour, lighter, `faint` to 1 on it: colour on colour.
    static func waiting(on paint: PosterPaint, faint: Double = PourLayout.faint) -> OKLab {
        let ground = Perceptual.luminance(paint.field)
        var low = paint.field.l, high = 1.0
        for _ in 0..<9 {
            let middle = (low + high) / 2
            if Perceptual.contrast(Perceptual.luminance(OKLab(l: middle, a: paint.field.a, b: paint.field.b)), ground) < faint { low = middle } else { high = middle }
        }
        return Perceptual.clipped(OKLab(l: high, a: paint.field.a, b: paint.field.b))
    }

    // MARK: Drawing

    /// Under the paint only once a line is done and there is time, so the
    /// line's own field is what lies at the foot while anything is read.
    static func under(_ line: Int, _ paints: PosterPaints) -> OKLab { paints.line(line).field }

    /// A break's dots as they hang just now.
    private static func moving(_ plan: Plan, _ pen: PosterPen) -> Plan {
        guard pen.dance != nil, !pen.still else { return plan }
        var plan = plan
        func now(_ path: Path) -> Path { pen.moving(path).reduce(into: Path()) { $0.addPath($1.path) } }
        for i in plan.words.indices { plan.words[i].path = now(plan.words[i].path) }
        for i in plan.rows.indices { plan.rows[i].path = now(plan.rows[i].path) }
        return plan
    }

    /// `plan`'s letters as far as `edge` covers them, in one colour. What it
    /// crosses is cut by it; `hidden`: the edge over which they are gone.
    private static func letters(_ plan: Plan, _ colours: [Color], over edge: Edge?, below hidden: Edge? = nil, in context: GraphicsContext) {
        var cut: [(word: Int, colour: Color)] = []
        func whole(_ box: CGRect) -> Bool { (edge?.covers(box) ?? true) && !(hidden?.touches(box) ?? false) }
        func none(_ box: CGRect) -> Bool { !(edge?.touches(box) ?? true) || hidden?.covers(box) ?? false }
        for (r, row) in plan.rows.enumerated() where !none(row.box) {
            let colour = colours[r % max(1, colours.count)]
            if whole(row.box) {
                context.fill(row.path, with: .color(colour))
                for i in row.words { pictures(plan.words[i], 1, in: context) }
                continue
            }
            for i in row.words where !none(plan.words[i].box) {
                guard whole(plan.words[i].box) else { cut.append((i, colour)); continue }
                context.fill(plan.words[i].path, with: .color(colour))
                pictures(plan.words[i], 1, in: context)
            }
        }
        guard !cut.isEmpty else { return }
        var part = context
        if let edge { part.clip(to: edge.region) }
        if let hidden { part.clip(to: under(hidden, plan)) }
        for (i, colour) in cut {
            part.fill(plan.words[i].path, with: .color(colour))
            pictures(plan.words[i], 1, in: part)
        }
    }

    /// All of the picture an edge has not reached.
    private static func under(_ edge: Edge, _ plan: Plan) -> Path { Edge.path(edge.y, x0: edge.x0, step: edge.step, to: max(plan.picture.maxY, edge.high) + 8) }

    /// Letters that are pictures: emoji.
    private static func pictures(_ word: Plan.Word, _ opacity: Double, in context: GraphicsContext) {
        for letter in word.type.letters {
            guard let box = letter.picture else { continue }
            let middle = word.place(PosterPoint(letter.x + box.midX, box.midY))
            var copy = context
            copy.opacity = context.opacity * opacity
            copy.draw(Text(letter.text).font(.system(size: max(1, box.width * word.size * 0.9))), at: CGPoint(x: middle.x, y: middle.y))
        }
    }

    /// `plan`'s line in its colours: the base, the letters still to come and
    /// the paint, as far down as `sheet` is, and nothing above `from`.
    private static func field(_ plan: Plan, _ coat: Coats, _ paint: Edge, sheet: Edge? = nil, from: Double = -.infinity, in context: GraphicsContext) {
        let picture = plan.picture, least = max(picture.minY, from)
        func rect(_ top: Double) -> Path { Path(CGRect(x: picture.minX, y: top, width: picture.width, height: picture.maxY - top)) }
        // (The base goes on a little under the paint, so nothing shows between the two.)
        if let sheet { context.fill(sheet.region, with: .color(coat.base.field.colour)) }
        else if paint.low < picture.maxY { context.fill(rect(max(least, (paint.low - 2).rounded(.down))), with: .color(coat.base.field.colour)) }
        for row in plan.rows where row.box.maxY > least && !paint.covers(row.box) {
            guard sheet?.touches(row.box) ?? true else { break }
            if sheet?.covers(row.box) ?? true, !row.words.contains(where: { paint.covers(plan.words[$0].box) }) {
                context.fill(row.path, with: .color(coat.waiting.colour))
                for i in row.words { pictures(plan.words[i], 0.4, in: context); if let reading = plan.words[i].reading { context.fill(reading.path, with: .color(coat.hinted.colour)) } }
                continue
            }
            var part = context
            if let sheet, !sheet.covers(row.box) { part.clip(to: sheet.region) }
            for i in row.words {
                if let reading = plan.words[i].reading, !paint.covers(reading.box) { part.fill(reading.path, with: .color(coat.hinted.colour)) }
                guard !paint.covers(plan.words[i].box) else { continue }
                part.fill(plan.words[i].path, with: .color(coat.waiting.colour))
                pictures(plan.words[i], 0.4, in: part)
            }
        }
        if paint.low >= picture.maxY { context.fill(rect(least), with: .color(coat.over.field.colour)) }
        else if paint.high > least { context.fill(paint.region, with: .color(coat.over.field.colour)) }
    }

    static func ground(_ here: Plan, before: Plan?, on ground: PosterGround, in context: inout GraphicsContext) {
        let t = ground.time, coat = coats(ground.line.seed, ground.paints)
        if ground.reduceMotion {
            let turned = ground.before == nil ? 1 : Easing.smoothstep((t - ground.turns) / 0.4)
            context.fill(Path(ground.room.picture), with: .color(Perceptual.mix(ground.paintBefore.field, ground.paint.field, turned).colour.opacity(ground.here)))
            return
        }
        if ground.leaving {
            // Off the foot, all of it as it stands (`leaves`).
            context.clip(to: under(sheet(here, Easing.smoothstep(1 - ground.here)), here))
            var paint = edge(here, at: t)
            if var rest = ground.rest, rest.before == ground.line { rest.time = t; if let sea = Sea(rest, before: here, after: nil, hears: hears(rest)), sea.scene == 0 { paint = sea.edge } }
            field(here, coat, paint, in: context)
            return
        }
        if var rest = ground.rest, let own = rest.before, let next = rest.after, own == ground.line {
            // The break between two lines, by the same moves as its words (`rest`).
            rest.time = t
            let after = PosterPlans.plan(Self.self, next, in: ground.room)
            if let sea = Sea(rest, before: here, after: after, hears: hears(rest)) {
                Self.sea(sea, here, ground.paints, in: context)
                if let swell = here.swell { well(swell, here, third(ground.paints, own.seed), at: t, until: .infinity, in: context) }
                if sea.comes > 0 { field(after, coats(next.seed, ground.paints), edge(after, at: t), sheet: sea.comes < 1 ? Self.sheet(after, sea.comes) : nil, in: context); brought = next.id }
                return
            }
        }
        var sheet: Edge?
        // (What a break has brought already is there.)
        let there = ground.comes == nil && brought == ground.line.id
        if let before, !there {
            let share = comes(here, turn: ground.turns, at: t)
            if share < 1 {
                let over = Self.sheet(here, share)
                field(before, coats(ground.before?.seed ?? 0, ground.paints), edge(before, at: t, flooded: floods(before, goes: ground.comes)), from: over.low, in: context)
                sheet = over
            }
        } else if before == nil, ground.here < 1 {
            sheet = Self.sheet(here, Easing.smoothstep(ground.here))
        }
        let paint = edge(here, at: t, flooded: floods(here, goes: ground.goes), under: sheet)
        field(here, coat, paint, sheet: sheet, in: context)
        if ground.comes == nil, alone(here, until: ground.goes ?? ground.exitStart, at: t) { letters(here, coat.types.map(\.colour), over: paint, in: context); float(here, coat.read.map(\.colour), over: paint, at: t, in: context) }
        if let swell = here.swell {
            let paint = third(ground.paints, ground.line.seed)
            well(swell, here, paint, at: t, until: ground.goes.map { $0 + 0.2 } ?? .infinity, in: context)
            // (Where it is there before the line's own view.)
            if ground.comes == nil, t < here.start + 0.02 { var pen = PosterPen(context: context, ink: context.environment.lyricInk, line: here.line, time: t, scale: 1); answer(swell, paint, at: t, until: .infinity, still: false, &pen) }
        }
        if let before, let swell = before.swell { well(swell, before, third(ground.paints, before.line.seed), at: t, until: ground.comes.map { $0 + 0.2 } ?? .infinity, in: context) }
    }
    /// The line whose sheet the break before it has brought down (`Sea.comes`).
    private static var brought: Int?

    /// A line that comes by itself has no view of its own until it is sung,
    /// and that fades in, while the paint is on its way before: until then
    /// the ground draws its pale letters, and its view does not.
    static func alone(_ plan: Plan, until leaves: Double, at t: Double) -> Bool { t < min(plan.start + 0.4, leaves) }

    /// The edge a line goes under when it leaves with nothing after it: the
    /// one the ground runs off the foot with (`PosterGround.here`).
    static func leaves(_ plan: Plan, exit: Double, at t: Double) -> Double { Easing.smoothstep((t - exit - 0.10) / PosterGround.move) }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let here = moving(here, pen)
        pen.dance = nil
        let t = stage.time, coat = stage.paints.map { coats(stage.line.seed, $0) }
        if stage.reduceMotion {
            for word in here.words {
                let sung = t >= word.word.start
                if let coat { pen.fill(word.path, .color((sung ? coat.base.type : coat.waiting).colour)); pictures(word, sung ? 1 : 0.4, in: pen.context); if let reading = word.reading { pen.fill(reading.path, .color((sung ? coat.base.type : coat.hinted).colour)) } }
                else { pen.word(word.type, word.word, word.place); if let reading = word.reading { pen.word(reading.type, word.word) { reading.at + $0 * reading.size } } }
            }
            if let swell = here.swell { answer(swell, stage.paints.map { third($0, stage.line.seed) }, at: t, until: .infinity, still: true, &pen) }
            return
        }
        // The break has it from here on, as it stands.
        if stage.rests, t >= stage.exitStart { return }
        if let swell = here.swell { answer(swell, stage.paints.map { third($0, stage.line.seed) }, at: t, until: stage.goes.map { $0 + 0.2 } ?? .infinity, still: false, &pen) }
        // Gone under the next line's sheet, or off the foot by itself.
        let goes = stage.rests ? 0 : stage.goes.map { turn in after.map { comes($0, turn: turn, at: t) } ?? (t >= turn ? 1 : 0) } ?? leaves(here, exit: stage.exitStart, at: t)
        // (Its view does not last until the paint has gone: what is left by then fades.)
        let fades = stage.goes == nil && !stage.rests ? 1 - Easing.smoothstep((t - stage.exitStart - 0.20) / 0.28) : 1
        guard goes < 1, fades > 0.004 else { return }
        let hidden = goes > 0 ? sheet(stage.goes == nil ? here : after ?? here, goes) : nil
        var context = pen.context
        context.opacity *= fades
        if let coat {
            guard stage.comes != nil || !alone(here, until: stage.goes ?? stage.exitStart, at: t) else { return }
            let share = stage.comes.map { comes(here, turn: $0, at: t) } ?? 1
            let paint = edge(here, at: t, under: share < 1 ? sheet(here, share) : nil)
            if !pen.dry { letters(here, coat.types.map(\.colour), over: paint, below: hidden, in: context); float(here, coat.read.map(\.colour), over: paint, below: hidden, at: t, in: context) }
            return
        }
        // Over the wallpaper: faint letters, filled from above in the lyric colour.
        // A line that comes by itself has no time to be wiped in: it is there.
        let share = stage.comes.map { comes(here, turn: $0, at: t) } ?? 1
        if stage.comes == nil { context.opacity *= Easing.smoothstep((t - here.start + 0.05) / 0.11) }
        let into = share < 1 ? sheet(here, share) : nil, paint = edge(here, at: t, under: into, runs: false)
        if let hidden { context.clip(to: under(hidden, here)) }
        pen.context = context
        for word in here.words where !(hidden?.covers(word.reading?.box ?? word.box) ?? false) {
            let ink = pen.coat(word.word).sample
            if !paint.covers(word.box), into?.touches(word.box) ?? true {
                if let into, !into.covers(word.box) { pen.context.clip(to: into.region) }
                pen.fill(word.path, .color(ink.rest), waiting)
                if let reading = word.reading, !paint.covers(reading.box) { pen.fill(reading.path, .color(ink.rest), waiting * 1.25) }
                pictures(word, waiting, in: pen.context)
                pen.context = context
            }
            if word.reading != nil, !pen.dry { float(here, only: word.word.id, [stage.tiles ? pen.ink.tileColour : ink.sweeps ? ink.sung : ink.rest], over: paint, at: t, in: context) }
            guard paint.touches(word.box) else { continue }
            if !paint.covers(word.box) { pen.context.clip(to: paint.region) }
            if stage.tiles { pen.fill(pen.tile(word.type, word.place), .color(pen.ink.tileColour)) }
            pen.fill(word.path, .color(stage.tiles ? pen.ink.tileText : ink.sweeps ? ink.sung : ink.rest))
            pictures(word, 1, in: pen.context)
            pen.context = context
        }
    }

    /// How strongly a word still to come is seen where there is no ground.
    static let waiting = 0.32

    // MARK: The readings

    /// `plan`'s readings: each letter comes down on the edge of the paint, is
    /// set down where that comes to rest, and rocks there a moment.
    private static func float(_ plan: Plan, only: Int? = nil, _ colours: [Color], over edge: Edge, below hidden: Edge? = nil, at t: Double, in context: GraphicsContext) {
        var part = context
        if let hidden { part.clip(to: under(hidden, plan)) }
        for word in plan.words where only == nil || only == word.word.id {
            guard let reading = word.reading, edge.high > reading.box.minY - reading.ride, !(hidden?.covers(reading.box) ?? false) else { continue }
            let colour = colours[word.row % max(1, colours.count)], rocks = 1.1
            if t > (reading.lands.map(\.at).max() ?? 0) + rocks, edge.covers(reading.box) { part.fill(reading.path, with: .color(colour)); continue }
            for (letter, land) in zip(reading.type.letters, reading.lands) {
                let off = reading.floor - edge.height(at: land.x)
                guard off < reading.ride else { continue }
                let since = max(0, t - land.at), height = reading.box.height
                // (It sinks in a little and comes up again.)
                let rock = since < rocks ? exp(-since / 0.22) * sin(since * 2 * .pi / 0.52) * (1 - since / rocks) : 0
                let lean = (edge.height(at: land.x + plan.step) - edge.height(at: land.x - plan.step)) / (2 * plan.step), turn = max(-0.35, min(0.35, lean * 0.6)) + 0.10 * rock
                let up = max(0, off) - rock * 0.20 * height, middle = PosterPoint(land.x, reading.at.y - height / 2 - up), c = cos(turn), s = sin(turn)
                var path = Path()
                for contour in letter.outline {
                    path.addLines(contour.map { p in
                        let from = reading.at + PosterPoint(p.x + letter.x, p.y) * reading.size - PosterPoint(land.x, reading.at.y - height / 2)
                        return CGPoint(x: middle.x + from.x * c - from.y * s, y: middle.y + from.x * s + from.y * c)
                    })
                    path.closeSubpath()
                }
                var own = part
                own.opacity *= 1 - Easing.smoothstep((off / reading.ride - 0.45) / 0.55)
                own.fill(path, with: .color(colour))
            }
        }
    }

    // MARK: Another voice

    /// The voices behind the lead: they well up from the foot of the picture,
    /// against the way the lead's paint runs, in a paint of their own that has
    /// their words on it, and sink away again.
    struct Swell {
        struct Answer {
            var line: PosterLine
            var types: [(type: PosterType, at: PosterPoint)], size: Double, box: CGRect
            /// How much longer it is than the room there is for it.
            var over = 0.0
            /// Too long for the picture, it drifts by with the voice: how far it is from its middle.
            func along(at time: Double) -> Double {
                guard over > 0, !types.isEmpty else { return 0 }
                func middle(_ i: Int) -> Double { types[i].at.x + types[i].type.box.midX * size - box.midX }
                let k = line.words.lastIndex { $0.start <= time } ?? 0, from = line.words[k].start, until = k + 1 < types.count ? line.words[k + 1].start : from
                let sung = time <= from || until <= from ? middle(k) : middle(k) + (middle(min(k + 1, types.count - 1)) - middle(k)) * min(1, (time - from) / (until - from))
                return min(over / 2, max(-over / 2, -sung))
            }
        }
        var answers: [Answer] = []
        /// When it is up: answers close on one another come on one swell.
        var tides: [(from: Double, to: Double)] = []
        /// Where it lies when it is up.
        var level: Double
        var picture: CGRect
        static let rises = 0.62, across = 0.20
        /// A capital, and all the room it takes from the lead, of the picture's height.
        static let tall = 0.076, room = 0.142

        @MainActor init(_ line: PosterLine, _ room: PosterRoom, tracking: Double = 0.01) {
            let picture = room.picture, high = picture.height, foot = min(room.stage.height + high * 0.012, picture.maxY - high * 0.10)
            level = foot - high * (Swell.tall + 0.032); self.picture = picture
            let face = PosterFace.display(weight: 780, width: 112), press = PosterFace.press(to: 112)
            for answer in line.answers {
                var own = line
                own.words = answer.words; own.answers = []; own.timed = true
                let types = answer.words.map { PosterType.set($0.text.uppercased(), face, tracking: tracking, curve: 8).pressed(press) }, cap = max(0.3, types.map(\.cap).max() ?? 0.7), gap = 0.46
                let wide = types.reduce(0) { $0 + $1.box.width } + gap * Double(types.count - 1), size = min(Swell.tall * high / cap, max(0.052 * high / cap, picture.width * 0.84 / max(0.1, wide)))
                var x = picture.midX - wide * size / 2, set: [(type: PosterType, at: PosterPoint)] = []
                for i in line.rightToLeft ? types.indices.reversed() : Array(types.indices) { set.append((types[i], PosterPoint(x - types[i].box.minX * size, foot))); x += (types[i].box.width + gap) * size }
                if line.rightToLeft { set.reverse() }
                answers.append(.init(line: own, types: set, size: size, box: CGRect(x: picture.midX - wide * size / 2, y: foot - cap * size, width: wide * size, height: cap * size), over: max(0, wide * size - picture.width * 0.88)))
                let from = answer.start - 0.46, to = answer.end + 0.35
                if let last = tides.last, from < last.to + 0.5 { tides[tides.count - 1].to = max(last.to, to) } else { tides.append((from, to)) }
            }
        }
        /// How far up it is at `x` (0 to 1 across the picture).
        func up(_ x: Double, at t: Double, until: Double = .infinity) -> Double {
            tides.reduce(0) { sum, tide in
                let to = min(tide.to, until)
                guard t > tide.from, t < to + Swell.rises + Swell.across, tide.from < to else { return sum }
                return max(sum, PourLayout.glide((t - tide.from - Swell.across * x) / Swell.rises) - PourLayout.glide((t - to - Swell.across * x) / Swell.rises))
            }
        }
        /// Its surface.
        func height(_ x: Double, in picture: CGRect, at t: Double, until: Double = .infinity) -> Double {
            let up = up(x, at: t, until: until), high = picture.height, wave = high * (0.0085 * sin(x * 8.2 - t * 1.9) + 0.0045 * sin(x * 17.0 + t * 2.7 + 1))
            return picture.maxY + high * 0.02 + (level - picture.maxY - high * 0.02 + wave) * up
        }
        /// Which answer is on it: the one being sung, until the next is about to be.
        func now(at t: Double) -> Int? {
            guard tides.contains(where: { t > $0.from && t < $0.to + Swell.rises + Swell.across }) else { return nil }
            return answers.lastIndex { t >= $0.line.start - 0.46 } ?? nil
        }
    }

    /// The paint a line has for another voice: neither its own nor the one poured over it.
    static func third(_ paints: PosterPaints, _ line: Int) -> PosterPaint {
        let ahead = ahead(paints) ?? 1
        return paints.line(line, (1..<max(2, paints.all.count)).last { $0 != ahead && $0 != 1 } ?? 1)
    }

    private static func well(_ swell: Swell, _ plan: Plan, _ paint: PosterPaint, at t: Double, until: Double, in context: GraphicsContext) {
        guard swell.now(at: t) != nil else { return }
        let picture = plan.picture, y = (0..<columns).map { swell.height((plan.x0 + Double($0) * plan.step - picture.minX) / picture.width, in: picture, at: t, until: until) }
        guard (y.min() ?? 0) < picture.maxY else { return }
        context.fill(Edge.path(y, x0: plan.x0, step: plan.step, to: picture.maxY + 40), with: .color(paint.field.colour))
    }

    /// Its words, as high as it is and as it moves, each lit as it is sung.
    private static func answer(_ swell: Swell, _ paint: PosterPaint?, at t: Double, until: Double, still: Bool, _ pen: inout PosterPen) {
        let picture = swell.picture
        guard let k = still ? swell.answers.lastIndex(where: { t >= $0.line.start - 0.05 && t < $0.line.end + 0.5 }) : swell.now(at: t) else { return }
        let own = swell.answers[k], next = k + 1 < swell.answers.count ? swell.answers[k + 1].line.start - 0.46 : .infinity
        // (Where one follows another on the same swell, it is there once the last has gone.)
        let there = still ? 1 : (k > 0 ? Easing.smoothstep((t - own.line.start + 0.40) / 0.2) : 1) * (1 - Easing.smoothstep((t - next + 0.20) / 0.2))
        var other = PosterPen(context: pen.context, ink: pen.ink, line: own.line, time: pen.time, scale: pen.scale, tiles: pen.tiles, still: pen.still, dry: pen.dry)
        let along = own.along(at: t)
        for (word, set) in zip(own.line.words, own.types) {
            let middle = PosterPoint(set.at.x + along + set.type.box.midX * own.size, set.at.y - set.type.cap * own.size / 2), x = (middle.x - picture.minX) / picture.width
            let up = still ? 1 : swell.up(x, at: t, until: until)
            guard up > 0.01, x > -0.3, x < 1.3 else { continue }
            let rides = still ? 0 : swell.height(x, in: picture, at: t, until: until) - swell.level, lean = still ? 0 : (swell.height(x + 0.02, in: picture, at: t, until: until) - swell.height(x - 0.02, in: picture, at: t, until: until)) / (0.04 * picture.width) * 0.5, c = cos(lean), s = sin(lean)
            let map = { (p: PosterPoint) -> PosterPoint in let from = set.at + PosterPoint(along, 0) + p * own.size - middle; return PosterPoint(middle.x + from.x * c - from.y * s, middle.y + rides + from.x * s + from.y * c) }
            if let paint {
                let sung = still ? (t >= word.start ? 1 : 0) : Easing.smoothstep((t - word.start + 0.05) / 0.10)
                other.painted(set.type, Perceptual.mix(Perceptual.mix(paint.field, paint.type, 0.40), paint.type, sung), opacity: there, map)
            } else { other.word(set.type, word, opacity: there * Easing.smoothstep(up * 1.4 - 0.4), waiting: 0.42, map) }
        }
    }

    // MARK: The break

    /// A word by itself, over the whole screen.
    struct Stand {
        var word: PosterLine.Word
        var outline: [[PosterPoint]], path: Path, box: CGRect
    }

    /// The paint with nobody singing: its edge is the surface of a sea. The
    /// low of the music makes its long waves and the high its ripples; where
    /// it is quiet the sea lies flat. What stands in it does not move: pale
    /// over the surface, faint and bent under it, as the tide comes up. Every
    /// few seconds a sheet brings another word of the line in other paints,
    /// and the last of them the line that comes next, which is there to be
    /// read before it is sung.
    struct Sea {
        /// One word, or the line as it stood (`stand` nil), and the paints it is in.
        struct Scene {
            var stand: Int?
            var seed: Int
            var edge: Edge
        }
        /// How many there have been: none yet while the line before stands.
        var scene: Int
        var now: Scene
        /// The one before, while the sheet with this one on it is on its way down, and how far that is.
        var was: Scene?, share = 1.0
        /// The same for the next line's own sheet (painted), or for one with nothing on it (over the wallpaper).
        var comes = 0.0
        var time: Double
        var edge: Edge { now.edge }

        static let every = 5.4

        @MainActor init?(_ rest: PosterRest, before: Plan?, after: Plan?, hears: Music? = nil) {
            guard let plan = before ?? after, !plan.stands.isEmpty else { return nil }
            let t = rest.time, takes = rest.takes, span = rest.span, music = hears ?? Music(rest), painted = rest.paints != nil && before != nil && after != nil
            time = t
            // The next line's sheet comes early and slowly; without a ground there is only time to clear the stage.
            let lasts = painted ? min(1.15, 0.45 * span) : PosterGround.move, ends = rest.gives - (painted ? min(2.3, 0.64 * span) : PosterGround.move)
            comes = rest.gives.isFinite ? painted ? PourLayout.glide((t - ends) / lasts) : Easing.smoothstep((t - ends) / lasts) : 0
            let first = before == nil ? takes + 0.1 : takes + 2.7 + (after == nil ? 0.5 : 0), room = ends - first, none = rest.gives.isFinite && room < 2.4 && before != nil
            guard room > 0.6 || before != nil else { return nil }
            let every = rest.gives.isFinite ? max(0.6, room / max(1, (room / Sea.every).rounded())) : Sea.every
            let nth = none || t < first ? 0 : 1 + max(0, Int(((min(t, ends) - first) / every - 1e-9).rounded(.down)))
            // Each in paints unlike the ones before it, not always the same with a word, and none like the next line's before that comes.
            let count = rest.paints?.all.count ?? 4, ahead = rest.paints.flatMap { PourLayout.ahead($0) } ?? 2, all = rest.gives.isFinite ? Int((room / every).rounded()) : Int.max
            func paints(_ k: Int) -> Int {
                var last = 0
                for i in 0..<k {
                    let free = (0..<count).filter { $0 != last && $0 != (last + ahead) % count && ($0 != 1 || i + 1 < all) }
                    last = free.isEmpty ? (last + 1) % count : free[(i / 2 + i % 3) % free.count]
                }
                return last
            }
            let calm = rest.gives.isFinite ? 1 - 0.75 * Easing.smoothstep((t - ends + 1.4) / 1.4) : 1
            func made(_ k: Int) -> Scene {
                let picture = plan.picture, high = picture.height, wide = picture.width, xs = (0..<PourLayout.columns).map { (plan.x0 + Double($0) * plan.step - picture.minX) / wide }
                let from = k == 0 ? takes : first + Double(k - 1) * every, until = k == 0 ? min(first, ends) : from + every
                let box = k == 0 ? plan.rows.reduce(CGRect.null) { $0.union($1.box) } : plan.stands[(k - 1) % plan.stands.count].box
                // The tide: from under the letters up to the middle of them.
                let low = k == 0 ? plan.falls.last.map { $0.rest.reduce(0, +) / Double($0.rest.count) } ?? box.maxY : box.maxY + high * 0.045, tide = Easing.smoothstep((t - from - (k == 0 ? 0 : 1.0)) / max(0.8, until - from + (k == 0 ? 0.8 : -0.6)))
                let level = low + (box.minY + 0.44 * box.height - low) * tide - high * 0.035 * music.level
                var surface = xs.map { x in level + high * calm * music.waves(x, t) }
                var hung: [(run: Plan.Run, far: Double)] = []
                if k == 0, before != nil {
                    // It begins as the paint came to rest, and what hung from that goes back into it.
                    let come = Easing.smoothstep((t - takes) / min(1.6, 0.5 * span)), stood = PourLayout.heights(plan, at: t)
                    surface = zip(stood, surface).map { $0 + ($1 - $0) * come }
                    let back = 1 - Easing.smoothstep((t - takes) / 0.45)
                    if back > 0 { hung = PourLayout.edge(plan, at: t).runs.map { ($0.run, $0.far * back) }.filter { $0.far > 1 } }
                } else {
                    // It is poured in, over the sheet the word came on.
                    let turn = Double(k) * 1.7
                    let since: Double = t - from - 0.42
                    for c in surface.indices {
                        let late: Double = 0.16 * (0.5 + 0.5 * sin(xs[c] * 6.6 + turn))
                        surface[c] = plan.top + (surface[c] - plan.top) * PourLayout.glide((since - late) / 1.15)
                    }
                }
                return Scene(stand: k == 0 ? nil : (k - 1) % plan.stands.count, seed: plan.line.seed + paints(k), edge: Edge(surface, x0: plan.x0, step: plan.step, top: plan.top, runs: hung))
            }
            scene = nth; now = made(nth)
            if nth > 0 {
                share = PourLayout.glide((t - first - Double(nth - 1) * every) / 1.05)
                if share < 1, nth > 1 || before != nil { was = made(nth - 1) }
            }
        }
    }

    /// The music as the sea follows it: water does not start at every stroke.
    struct Music {
        var time: Double, takes: Double, voices: [Double], level: Double
        init(_ rest: PosterRest) { time = rest.time; takes = rest.takes; voices = (0..<6).map { rest.voice(Double($0) / 5) }; level = rest.hears ? rest.level : 0.35 }
        func next(_ rest: PosterRest) -> Music {
            var now = Music(rest)
            let dt = rest.time - time
            guard abs(dt) < 0.25, rest.takes == takes else { return now }
            // (Two screens are not quite at one time.)
            guard dt > 0 else { var same = self; same.time = rest.time; return same }
            func ease(_ a: Double, _ b: Double, _ up: Double, _ down: Double) -> Double { a + (b - a) * (1 - exp(-dt / (b > a ? up : down))) }
            now.voices = voices.indices.map { ease(voices[$0], now.voices[$0], 0.24 - 0.035 * Double($0), 0.90 - 0.12 * Double($0)) }; now.level = ease(level, now.level, 0.35, 1.2)
            return now
        }
        /// How far down from its level the surface is at `x` (0 to 1), of the picture's height. A wave runs the slower the shorter it is, and every other the other way.
        func waves(_ x: Double, _ t: Double) -> Double {
            var sum = 0.0
            for (k, wave) in Music.kinds.enumerated() { let v = max(0, voices[k] - 0.06); sum += wave.high * (0.10 + 1.15 * v) * sin(wave.long * x + (k % 2 == 0 ? -1 : 1) * wave.speed * t + Double(k) * 1.3) }
            return sum
        }
        private static let kinds: [(long: Double, high: Double, speed: Double)] = [(4.4, 0.105, 1.15), (7.9, 0.066, 1.45), (13.0, 0.040, 1.9), (21.5, 0.0205, 2.5), (35, 0.0115, 3.2), (55, 0.0065, 4.0)]
    }
    /// The ground is painted first and by the music of the frame before: words
    /// cut in the same frame are cut by the same.
    private static var heard: Music?
    private static func hears(_ rest: PosterRest) -> Music {
        if let heard, heard.time == rest.time, heard.takes == rest.takes { return heard }
        let now = heard?.next(rest) ?? Music(rest)
        heard = now
        return now
    }

    /// A word under the surface: bent, the more the deeper, by water that moves.
    private static func bent(_ stand: Stand, under edge: Edge, _ plan: Plan, at t: Double) -> Path {
        let high = plan.picture.height, much = high * 0.0075
        var path = Path()
        for contour in stand.outline {
            path.addLines(contour.map { p in
                let deep = min(1, max(0, (p.y - edge.height(at: p.x)) / (high * 0.10)))
                return CGPoint(x: p.x + (deep > 0 ? much * deep * (sin(p.y / high * 38 + t * 2.1) + 0.5 * sin(p.y / high * 71 - t * 3.3)) : 0), y: p.y)
            })
            path.closeSubpath()
        }
        return path
    }

    /// A break's fields, and what is under the surface.
    private static func sea(_ sea: Sea, _ plan: Plan, _ paints: PosterPaints, in context: GraphicsContext) {
        func scene(_ scene: Sea.Scene, sheet: Edge?) {
            let coat = coats(scene.seed, paints)
            guard let k = scene.stand else { return field(plan, coat, scene.edge, in: context) }
            let stand = plan.stands[k], picture = plan.picture
            var part = context
            if let sheet { part.clip(to: sheet.region) }
            part.fill(Path(picture.insetBy(dx: -2, dy: -2)), with: .color(coat.base.field.colour))
            if !scene.edge.covers(stand.box) { part.fill(bent(stand, under: scene.edge, plan, at: sea.time), with: .color(waiting(on: coat.base, faint: 2.0).colour)) }
            if scene.edge.high > picture.minY { part.fill(scene.edge.region, with: .color(coat.over.field.colour)) }
        }
        if let was = sea.was { scene(was, sheet: nil) }
        scene(sea.now, sheet: sea.share < 1 ? sheet(plan, sea.share) : nil)
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let t = rest.time
        guard let plan = before ?? after else { return }
        // How much of the line's own ground has gone where nothing follows it: over the wallpaper it is in the lyric colour.
        let gone = before != nil && after != nil ? 0 : before == nil ? 1 : Easing.smoothstep((t - rest.takes - 0.10) / PosterGround.move)
        let paints = rest.paints.flatMap { before != nil && gone < 1 ? $0 : nil }
        func ink(_ word: PosterLine.Word) -> Color {
            let count = plan.line.words.count, sample = before != nil ? pen.coat(word).sample : pen.ink.sample(slot: count > 1 ? Double(word.id) / Double(count - 1) : 0.5, seed: UInt64(abs(plan.line.seed &+ word.id)), back: 0, odd: word.id % 2 == 1)
            return sample.sweeps ? sample.sung : sample.rest
        }
        if rest.reduceMotion {
            let leaves = rest.gives.isFinite ? 1 - Easing.smoothstep((t - rest.gives + 0.9) / 0.8) : 1, comes = before == nil ? Easing.smoothstep(rest.since / 1.5) * 0.6 : 1
            for word in plan.words {
                if let paints { pen.fill(word.path, .color(coats(plan.line.seed, paints).base.type.colour), leaves * (1 - gone)); if let reading = word.reading { pen.fill(reading.path, .color(coats(plan.line.seed, paints).base.type.colour), leaves * (1 - gone)) } }
                if paints == nil || gone > 0 { pen.fill(word.path, .color(ink(word.word)), leaves * comes * (paints == nil ? 1 : gone)); if let reading = word.reading, before != nil { pen.fill(reading.path, .color(ink(word.word)), leaves * (paints == nil ? 1 : gone)) } }
            }
            return
        }
        guard !pen.dry, let sea = Sea(rest, before: before, after: after, hears: hears(rest)) else { return }
        var stage = pen.context
        if sea.comes > 0 { guard sea.comes < 1 else { return }; stage.clip(to: under(sheet(after ?? plan, sea.comes), plan)) }
        /// One scene's letters: `cut`: under the sheet of the next, or on its own.
        func scene(_ scene: Sea.Scene, _ context: GraphicsContext, _ paints: PosterPaints?) {
            let coat = paints.map { coats(scene.seed, $0) }
            func read(_ reading: Reading, _ colour: Color) {
                guard scene.edge.touches(reading.box) else { return }
                var part = context
                if !scene.edge.covers(reading.box) { part.clip(to: scene.edge.region) }
                part.fill(reading.path, with: .color(colour))
            }
            guard let k = scene.stand else {
                if let coat {
                    letters(plan, coat.types.map(\.colour), over: scene.edge, in: context)
                    // (They have been set down: the sea goes over them as over their words.)
                    for word in plan.words { if let reading = word.reading { read(reading, coat.read[word.row % max(1, coat.read.count)].colour) } }
                    return
                }
                for word in plan.words {
                    var part = context
                    if !scene.edge.covers(word.reading?.box ?? word.box) { var faint = context; faint.opacity *= waiting; faint.clip(to: under(scene.edge, plan)); faint.fill(word.path, with: .color(ink(word.word))); if let reading = word.reading { faint.fill(reading.path, with: .color(ink(word.word))) } }
                    if let reading = word.reading { read(reading, ink(word.word)) }
                    guard scene.edge.touches(word.box) else { continue }
                    if !scene.edge.covers(word.box) { part.clip(to: scene.edge.region) }
                    part.fill(word.path, with: .color(ink(word.word))); pictures(word, 1, in: part)
                }
                return
            }
            let stand = plan.stands[k], colour = coat.map { $0.types[k % max(1, $0.types.count)].colour } ?? ink(stand.word)
            if coat == nil, !scene.edge.covers(stand.box) { var faint = context; faint.opacity *= waiting; faint.clip(to: under(scene.edge, plan)); faint.fill(bent(stand, under: scene.edge, plan, at: t), with: .color(colour)) }
            guard scene.edge.touches(stand.box) else { return }
            var part = context
            if !scene.edge.covers(stand.box) { part.clip(to: scene.edge.region) }
            part.fill(stand.path, with: .color(colour))
        }
        func both(_ context: GraphicsContext, _ paints: PosterPaints?) {
            guard sea.share < 1 else { return scene(sea.now, context, paints) }
            let sheet = sheet(plan, sea.share)
            if let was = sea.was { var part = context; part.clip(to: under(sheet, plan)); scene(was, part, paints) }
            var part = context
            part.clip(to: sheet.region)
            scene(sea.now, part, paints)
        }
        if let paints, gone > 0 {
            let edge = sheet(plan, gone)
            var on = stage, beyond = stage
            on.clip(to: under(edge, plan)); both(on, paints)
            beyond.clip(to: edge.region); both(beyond, nil)
        } else { both(stage, paints) }
        if let swell = before?.swell { answer(swell, paints.map { third($0, plan.line.seed) }, at: t, until: .infinity, still: false, &pen) }
    }

    // MARK: Setting

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let picture = room.picture, wide = picture.width, high = picture.height
        // The paint goes from side to side, so the line has more of the
        // screen's width than a block over a picture.
        // Another voice takes its room from the foot of it.
        let width = min(room.wide.width, wide * (line.loud ? 0.93 : 0.87)), least = line.answers.isEmpty ? 0 : high * Swell.room, height = room.block.height * 0.98 - least
        let texts = line.words.map { $0.text.uppercased() }, square = texts.contains(where: LyricRuns.writtenWithoutSpaces)
        let face = PosterFace.display(weight: 1000, width: 74), types = texts.map { PosterType.set($0, face, tracking: square ? 0 : -0.005, curve: 8) }
        let gap = wide * 0.0185
        let middle = PosterPoint(room.middle.x, room.middle.y - least / 2)
        var (words, rows) = block(line, types, width: width, height: height, gap: gap, middle: middle, square: square, high: high)

        let margin = wide * 0.02, x0 = picture.minX - margin, step = (wide + 2 * margin) / Double(columns - 1)
        let swell = line.answers.isEmpty ? nil : Swell(line, room)
        var plan = Plan(words: [], rows: rows, falls: [], flood: .init(rest: [], begins: [], spans: [], soft: [1]), runs: [], line: line, picture: picture, x0: x0, step: step)
        let xs = (0..<columns).map { x0 + Double($0) * step }
        var chance = Chance(UInt64(bitPattern: Int64(line.seed &* 17 &+ 3)))

        // Where the runs hang: not many, not evenly, never under one another.
        var hangs: [[(x: Double, half: Double, long: Double)]] = []
        for r in rows.indices {
            var below: Double = high * 0.16
            if r + 1 < rows.count { below = rows[r + 1].box.height } else if let swell { below = max(0, (swell.level - rows[r].box.maxY) * 0.9) }
            var found: [(x: Double, half: Double, long: Double)] = []
            if !line.timed, r < rows.count - 1 { hangs.append([]); continue }
            let many = min(4, max(2, Int((rows[r].box.width / (wide * 0.26)).rounded())))
            for k in 0..<many {
                for _ in 0..<8 {
                    let half: Double = high * chance.next(0.0095, 0.0150), along: Double = Double(k) + chance.next(0.10, 0.90)
                    let x: Double = rows[r].box.minX + rows[r].box.width * along / Double(many), clear: Double = 10 * half
                    let near = found + (hangs.last ?? [])
                    guard near.allSatisfy({ (other) -> Bool in abs(other.x - x) > clear }) else { continue }
                    let long: Double = min(below * 0.56, high * chance.next(0.032, 0.088))
                    found.append((x: x, half: half, long: long)); break
                }
            }
            hangs.append(found)
        }

        // The edge rests in the middle of the space under a row, and sags where a run will leave it.
        func rest(_ r: Int) -> [Double] {
            let foot = rows[r].box.maxY + gap * (r + 1 < rows.count ? 0.46 : 0.62)
            return xs.map { x in foot + hangs[r].reduce(0) { sum, run in let d = (x - run.x) / (run.half * 7); return max(sum, gap * 0.22 * exp(-d * d / 2)) } }
        }
        if line.timed {
            for (r, row) in rows.enumerated() {
                var begins = [Double](repeating: 0, count: columns), spans = begins
                // It does not run quite evenly.
                let turns = (chance.next(0, 6), chance.next(0, 6))
                func stray(_ c: Int) -> Double { let x = (xs[c] - picture.minX) / wide; return 0.6 * sin(x * 14 + turns.0) + 0.3 * sin(x * 29 + turns.1) }
                let order = line.rightToLeft ? Array(row.words.reversed()) : Array(row.words)
                // (A word and its reading, which may be the wider, are covered together.)
                let wides = words.map { $0.box.union($0.reading?.box ?? $0.box) }
                for i in row.words {
                    // Quick words are covered quicker, or the paint would be a word behind; and it has further to come to the first.
                    let pace = line.pace(i), first = r == 0 ? 0.08 : 0, from = words[i].word.start - 0.20 / pace.squareRoot() - first / pace
                    words[i].pours = from...(from + min(0.17, words[i].word.length * 0.36))
                }
                for c in 0..<columns {
                    // The word over this column, and where in it: the edge waits close before the next one.
                    let near = order.dropLast().firstIndex { i in
                        let a = wides[i], b = wides[order[order.firstIndex(of: i)! + 1]], share = line.rightToLeft ? 0.30 : 0.70
                        return xs[c] < a.maxX + (b.minX - a.maxX) * share
                    }.map { order[$0] } ?? order[order.count - 1]
                    let box = wides[near], u = min(1, max(0, (xs[c] - box.minX) / max(1, box.width))), pours = words[near].pours
                    begins[c] = pours.lowerBound + (line.rightToLeft ? 1 - u : u) * (pours.upperBound - pours.lowerBound)
                    spans[c] = 0.27 / pow(line.pace(near), 0.65)
                    begins[c] += 0.030 / line.pace(near) * stray(c)
                }
                let space = row.words.count > 1 ? (wides[order[1]].minX - wides[order[0]].maxX) * 0.36 : wide
                plan.falls.append(.init(rest: rest(r), begins: begins, spans: spans, soft: soft(min(wide * 0.016, max(wide * 0.005, space)) / step)))
            }
        } else if !rows.isEmpty {
            // All of it at once: one even fall over the whole block.
            let turn = chance.next(0, 6)
            plan.falls = [.init(rest: rest(rows.count - 1), begins: xs.map { line.start - 0.30 + 0.05 * sin(($0 - picture.minX) / wide * 6.3 + turn) }, spans: [Double](repeating: 0.66, count: columns), soft: soft(wide * 0.016 / step))]
        }
        let last = line.words.last?.length ?? 0, done = max(line.end - min(0.3, last * 0.3), plan.falls.last?.done ?? 0), turn = chance.next(0, 6)
        plan.flood = .init(rest: [Double](repeating: picture.maxY + high * 0.03, count: columns), begins: xs.map { done + 0.07 * (1 + sin(($0 - picture.minX) / wide * 7.4 + turn)) },
                           spans: [Double](repeating: 0.62, count: columns), soft: soft(wide * 0.016 / step))
        for i in words.indices {
            guard var reading = words[i].reading, !plan.falls.isEmpty else { continue }
            let fall = plan.falls[min(words[i].row, plan.falls.count - 1)]
            reading.lands = reading.type.letters.map { letter in
                let x = reading.at.x + (letter.x + letter.advance / 2) * reading.size, c = min(columns - 1, max(0, Int(((x - x0) / step).rounded())))
                return (x, fall.begins[c] + fall.spans[c] * 0.86)
            }
            words[i].reading = reading
        }
        plan.words = words; plan.swell = swell
        plan.stands = stands(line, in: CGRect(x: picture.midX - width / 2, y: room.middle.y - high * 0.26, width: width, height: high * 0.52), square: square)
        for (r, row) in hangs.enumerated() {
            let fall = plan.falls[min(r, plan.falls.count - 1)]
            for hang in row {
                // It leaves once the edge has come to rest all round it.
                let foot = hang.half * Plan.Run.shoulder, reach = foot + Double(fall.soft.count) * step
                let starts = xs.indices.filter { abs(xs[$0] - hang.x) <= reach }.map { fall.begins[$0] + fall.spans[$0] * 0.9 }.max() ?? fall.done
                // Where the next row's paint is over it at once there is none to be seen.
                if r + 1 < plan.falls.count, plan.falls[r + 1].begins[min(columns - 1, max(0, Int(((hang.x - x0) / step).rounded())))] - starts < 0.40 { continue }
                func level(_ x: Double) -> Double { let at = (x - x0) / step, i = min(columns - 2, max(0, Int(at))); return fall.rest[i] + (fall.rest[i + 1] - fall.rest[i]) * (at - Double(i)) }
                plan.runs.append(.init(x: hang.x, left: level(hang.x - foot), top: level(hang.x), right: level(hang.x + foot),
                                       slopes: ((level(hang.x - foot + 4) - level(hang.x - foot - 4)) / 8, (level(hang.x + foot + 4) - level(hang.x + foot - 4)) / 8), half: hang.half, length: hang.long, starts: starts, span: 0.95))
            }
        }
        // Between its moves the paint is still: that edge is worked out once.
        var moves: [(Double, Double)] = []
        for fall in plan.falls { moves += busy(fall) }
        for run in plan.runs { moves.append((run.starts, run.starts + run.span)) }
        moves.sort { $0.0 < $1.0 }
        var free = -Double.infinity, stills: [(from: Double, to: Double, edge: Edge)] = []
        for move in moves + [(.infinity, .infinity)] {
            if move.0 > free + 0.05 { stills.append((free, move.0, edge(plan, at: free.isFinite ? free + 0.02 : move.0 - 1))) }
            free = max(free, move.1)
        }
        plan.stills = stills
        return plan
    }

    /// The times some of a fall is on its way.
    private static func busy(_ fall: Plan.Fall) -> [(Double, Double)] {
        var times: [(Double, Double)] = []
        for (from, span) in zip(fall.begins, fall.spans).sorted(by: { $0.0 < $1.0 }) {
            if let last = times.last, from <= last.1 { times[times.count - 1].1 = max(last.1, from + span) } else { times.append((from, from + span)) }
        }
        return times
    }

    /// Half of a bell, `width` columns to its shoulder; both halves together weigh 1.
    private static func soft(_ width: Double) -> [Double] {
        let half = (0...max(1, Int((width * 2.6).rounded(.up)))).map { exp(-pow(Double($0) / max(0.1, width), 2) / 2) }, all = 2 * half.reduce(0, +) - half[0]
        return half.map { $0 / all }
    }

    private struct Chance {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234567 }
        mutating func next(_ a: Double, _ b: Double) -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; z ^= z >> 31
            return a + (b - a) * Double(z >> 11) / Double(1 << 53)
        }
    }

    /// The words in rows of one width, as large as the room holds them, each
    /// with its reading under it: spaced out to the width of its word, as a
    /// second row of the same block.
    private static func block(_ line: PosterLine, _ types: [PosterType], width: Double, height: Double, gap: Double, middle: PosterPoint, square: Bool, high: Double, share: Double = 0.40) -> ([Plan.Word], [Plan.Row]) {
        let cap = types.map(\.cap).max() ?? 0.7, space = (square ? 0.12 : 0.27) * cap, face = PosterFace.display(weight: 760, width: 88), press = line.reads ? PosterFace.press(to: 88) : 1
        // A reading's own em, in its word's.
        let sounds = line.words.map { $0.reading.map { PosterType.set(PosterLine.poster($0).uppercased(), face, tracking: 0.02, curve: 8).pressed(press) } }, em = sounds.map { share * cap / max(0.3, $0?.cap ?? 0.7) }
        // (A word shorter than its reading has as much room as that.)
        let inks = types.indices.map { i in max(types[i].box.width, sounds[i].map { Double($0.box.width) * em[i] + (square ? 0.16 * cap : 0) } ?? 0) }, under = line.reads ? (share + 0.15) * cap : 0
        // Letters stand on the baseline and reach a capital's height; only
        // what goes well past either (É, Ç, a whole character) needs more.
        let heads = types.map { -$0.box.minY - $0.cap < 0.035 && -$0.box.minY > $0.cap - 0.1 ? $0.cap : -$0.box.minY }, feet = types.map { ($0.box.maxY > 0.035 ? $0.box.maxY : 0) + under }
        var best: (score: Double, rows: [Range<Int>], sizes: [Double])?
        for count in 1...max(1, min(9, types.count)) {
            let rows = PosterRows.share(inks.map { $0 + space }, count)
            let widths = rows.map { row in row.reduce(0) { $0 + inks[$1] } + space * Double(row.count - 1) }
            // No row out of all proportion to the others; characters stay near one size, and so one weight.
            let least = width / (widths.max() ?? 1)
            var sizes = widths.map { min(width / $0, least * (square ? 1.35 : 3)) }
            var tall = 0.0
            for (r, row) in rows.enumerated() {
                let head: Double = row.map { heads[$0] }.max() ?? 0.7, foot: Double = row.map { feet[$0] }.max() ?? 0
                tall += (head + foot) * sizes[r]
            }
            let fit = min(1, (height - gap * Double(rows.count - 1)) / tall)
            guard fit > 0 else { continue }
            sizes = sizes.map { $0 * fit }
            var area = 0.0
            for (row, size) in zip(rows, sizes) {
                let ink: Double = row.reduce(0.0) { $0 + inks[$1] }
                area += ink * cap * size * size
            }
            let uneven = (sizes.max() ?? 1) / (sizes.min() ?? 1), score = area / pow(max(1, uneven / 2.2), 1.2)
            if score > best?.score ?? 0 { best = (score, rows, sizes) }
        }
        guard let best else { return ([], []) }
        // Never so small that it cannot be sung from.
        if line.reads, share < 0.6, let small = best.sizes.min(), small * cap * share < high * 0.031 {
            return block(line, types, width: width, height: height, gap: gap, middle: middle, square: square, high: high, share: min(0.6, max(share + 0.05, high * 0.032 / (small * cap))))
        }
        func head(_ row: Range<Int>) -> Double { row.map { heads[$0] }.max() ?? 0.7 }
        func foot(_ row: Range<Int>) -> Double { row.map { feet[$0] }.max() ?? 0 }
        let all = zip(best.rows, best.sizes).reduce(gap * Double(best.rows.count - 1)) { $0 + (head($1.0) + foot($1.0)) * $1.1 }
        var words: [Plan.Word] = [], rows: [Plan.Row] = [], y = middle.y - all / 2
        for (r, row) in best.rows.enumerated() {
            let size = best.sizes[r], base = y + head(row) * size, wide = (row.reduce(0) { $0 + inks[$1] } + space * Double(row.count - 1)) * size
            var x = -wide / 2, path = Path(), box = CGRect.null
            for i in row {
                let ink = types[i].box, slot = max(ink.width, inks[i]), left = middle.x + (line.rightToLeft ? -x - ink.width * size : x), at = PosterPoint(left - ink.minX * size, base)
                var word = Plan.Word(word: line.words[i], type: types[i], at: at, size: size, row: r,
                                     box: CGRect(x: left, y: base + ink.minY * size, width: ink.width * size, height: ink.height * size), path: Path())
                for letter in types[i].letters {
                    for contour in letter.outline {
                        word.path.addLines(contour.map { let p = word.place($0 + PosterPoint(letter.x, 0)); return CGPoint(x: p.x, y: p.y) })
                        word.path.closeSubpath()
                    }
                }
                path.addPath(word.path); box = box.union(word.box)
                if let sound = sounds[i] {
                    let own = em[i] * size, spare = (word.box.width / own - sound.box.width - 0.30) / Double(max(1, sound.letters.count - 1)), set = spaced(sound, by: min(0.10, max(0, spare)))
                    let lies = base + foot(row) * size, start = line.rightToLeft ? word.box.maxX - set.box.maxX * own : word.box.minX - set.box.minX * own
                    word.reading = reading(set, at: PosterPoint(start, lies), size: own, floor: lies + gap * 0.46, ride: under * size * 1.05)
                    box = box.union(word.reading!.box)
                }
                words.append(word)
                x += (slot + space) * size
            }
            rows.append(.init(words: row, box: box, path: path))
            y = base + foot(row) * size + gap
        }
        return (words, rows)
    }

    /// `type` with so much more between its letters.
    private static func spaced(_ type: PosterType, by more: Double) -> PosterType {
        guard more > 0.001, type.letters.count > 1 else { return type }
        var type = type
        for i in type.letters.indices { type.letters[i].x += more * Double(i) }
        type.advance += more * Double(type.letters.count - 1)
        type.box = PosterType.inked(type.letters)
        return type
    }

    private static func reading(_ type: PosterType, at: PosterPoint, size: Double, floor: Double, ride: Double) -> Reading {
        var path = Path()
        for letter in type.letters { for contour in letter.outline { path.addLines(contour.map { CGPoint(x: at.x + ($0.x + letter.x) * size, y: at.y + $0.y * size) }); path.closeSubpath() } }
        return Reading(type: type, at: at, size: size, box: CGRect(x: at.x + type.box.minX * size, y: at.y + type.box.minY * size, width: type.box.width * size, height: type.box.height * size), path: path, floor: floor, ride: ride)
    }

    /// The words that stand alone in a break: the line's longer ones, as large
    /// as they go in `area`, cut fine enough to be bent by the water.
    private static func stands(_ line: PosterLine, in area: CGRect, square: Bool) -> [Stand] {
        let long = square ? line.words : line.words.filter { $0.text.count > 3 }
        var seen: Set<String> = [], stands: [Stand] = []
        for word in long.isEmpty ? line.words : long where stands.count < 8 && seen.insert(word.text.lowercased()).inserted {
            var type = PosterType.set(word.text.uppercased(), PosterFace.display(weight: 1000, width: 74), tracking: square ? 0 : -0.005, curve: 8, edge: 18)
            if !square, type.box.width / type.cap > 4.2 { type = PosterType.set(word.text.uppercased(), PosterFace.display(weight: 1000, width: 46), tracking: 0, curve: 8, edge: 18) }
            let size = min(area.width / type.box.width, area.height / type.box.height), at = PosterPoint(area.midX - type.box.midX * size, area.midY - type.box.midY * size)
            let outline = type.letters.flatMap { letter in letter.outline.map { $0.map { at + PosterPoint($0.x + letter.x, $0.y) * size } } }
            var path = Path()
            for contour in outline { path.addLines(contour.map { CGPoint(x: $0.x, y: $0.y) }); path.closeSubpath() }
            stands.append(Stand(word: word, outline: outline, path: path, box: CGRect(x: area.midX - type.box.width * size / 2, y: area.midY - type.box.height * size / 2, width: type.box.width * size, height: type.box.height * size)))
        }
        return stands
    }
}
