import AppKit
import SwiftUI

// Torque: what goes with the words, and the break (`BoldRest.swift`).
//
// The column is built in storeys. Under each row of words lies one with the
// reading of them, set from edge to edge of that row and as solid, so the block
// is one piece of heavy and light courses; and since no torque comes without
// its opposite, each reading is wrung in the other way round at the very moment
// its word is. An answer has a storey over the words, flush to the side they
// are not: it swings in against the column's turn and goes on out the way the
// words come from. In a break the block grows into a tower, a row of the line
// to each storey, on all four sides, up and down past the picture's edges. The
// storeys turn by quarters, together or one after another, and the music wrings
// them, the low at the foot; towards the end the tower is wound up, let go, and
// is gone as the next phrase is wrung in.

/// What a face has besides its words: the readings under its rows, and room over it for an answer.
struct TorqueStoreys {
    struct Reading {
        var words: [(word: StageAsideWord, x: CGFloat)]
        var size: CGFloat
        /// Its baseline from the block's top.
        var foot: CGFloat
    }
    var face: Int
    /// The words' block with the readings in it, without the head.
    var block: CGSize = .zero
    var readings: [Reading] = []
    /// The room under each row, and the widest reading.
    var under: [CGFloat] = [], reach: CGFloat = 0
    var inks: [TorqueFaceLayout.Ink] = []
    var head: CGFloat = 0
    var whole: CGSize { CGSize(width: block.width, height: block.height + head) }
}

extension StageLyricView {
    /// Where a face's words stand in their block (`TorqueFaceLayout`), as they will be measured.
    func torqueFrames(_ face: TorquePlan.Face, plan: TorquePlan, boxes: [StageTypeBox], texts: [String], under: [CGFloat] = [], least: CGFloat = 0, inks: [TorqueFaceLayout.Ink] = []) -> (size: CGSize, frames: [CGRect], baselines: [CGFloat]) {
        var sizes: [CGSize] = [], baselines: [CGFloat] = []
        // (A line of text is as tall as its own face, whatever script is on it, and a whole number of points.)
        for id in face.runs {
            let measure = settings.lyricMeasureFace(size: 240, hero: true, mood: mood, seed: UInt64(abs(seed &+ id)), alternate: setsAlternate(id), text: texts[id])
            let over = CTFontGetAscent(measure) / 240, under0 = CTFontGetDescent(measure) / 240
            let role = plan.roles[id], size = Self.torqueSize(role, unit: unit), deep = size * Self.torqueDepth(role), box = boxes[id]
            let fitted = min(1, stageSize.width * 0.8 / max(1, box.advance / 100 * size))
            sizes.append(CGSize(width: box.advance / 100 * size * fitted + deep * 0.9, height: ((over * size * fitted).rounded(.up) + (under0 * size * fitted).rounded(.up)) + deep * 1.4))
            baselines.append((over * size * fitted).rounded(.up))
        }
        let laid = TorqueFaceLayout.arrange(sizes, baselines: baselines, rows: face.rowSlots, trailing: face.flushTrailing != plan.rightToLeft, rightToLeft: plan.rightToLeft,
                                            wordGap: unit * 0.24, rowGap: -unit * 0.06, spread: 0.2, under: under, least: least, inks: inks)
        return (laid.size, laid.frames, baselines)
    }

    /// The storeys this line's faces have besides their words'.
    func torqueStoreys(_ runs: [StageRun], plan: TorquePlan) -> [TorqueStoreys] {
        let read = readingWords(runs), groups = answerWords(runs)
        guard !read.isEmpty || !groups.isEmpty else { return [] }
        let face = LyricFontIdentity(settings: settings), boxes = runs.map { box($0, face: face) }, gap: CGFloat = 0.34
        func ems(_ words: [StageAsideWord]) -> CGFloat { words.reduce(CGFloat(0)) { $0 + $1.type.advance } + gap * CGFloat(max(0, words.count - 1)) }
        return plan.faces.indices.compactMap { index in
            let here = plan.faces[index], bare = torqueFrames(here, plan: plan, boxes: boxes, texts: runs.map(\.text)), trailing = here.flushTrailing != plan.rightToLeft
            var storeys = TorqueStoreys(face: index, block: bare.size)
            if groups.contains(where: { torqueBeside($0, plan: plan).contains(index) }) { storeys.head = unit * 1.22 }
            var set: [(row: Int, words: [StageAsideWord], size: CGFloat, wide: CGFloat)] = []
            for (r, slots) in here.rowSlots.enumerated() {
                let ids = slots.map { here.runs[$0] }, own = read.filter { ids.contains($0.run) }
                guard !own.isEmpty else { storeys.under.append(unit * 0.34); continue }
                // As wide as its row, where that is neither too small to sing from (however small the words are set) nor larger than the words.
                let span = slots.map { bare.frames[$0].maxX }.max()! - slots.map { bare.frames[$0].minX }.min()!, row = ids.map { Self.torqueSize(plan.roles[$0], unit: unit) }.max() ?? unit
                let size = min(max(stageSize.height * 0.050, min(row * 0.60, unit * 1.30, max(unit * 0.80, span / ems(own)))), stageSize.width * 0.9 / ems(own))
                set.append((r, own, size, max(ems(own) * size, min(span, ems(own) * size * 1.35))))
                storeys.under.append(unit * 0.20 + size * 0.96 + (r < here.rows.count - 1 ? unit * 0.24 : 0))
            }
            storeys.reach = set.map(\.wide).max() ?? 0
            guard !set.isEmpty else { storeys.under = []; return storeys.head > 0 ? storeys : nil }
            if storeys.head > 0 { storeys.head += unit * 0.22 }
            storeys.inks = here.runs.map { id in
                let role = plan.roles[id], size = Self.torqueSize(role, unit: unit), box = boxes[id], fitted = min(1, stageSize.width * 0.8 / max(1, box.advance / 100 * size))
                return .init(up: box.up / 100 * size * fitted, down: box.down / 100 * size * fitted + size * Self.torqueDepth(role))
            }
            let laid = torqueFrames(here, plan: plan, boxes: boxes, texts: runs.map(\.text), under: storeys.under, least: storeys.reach, inks: storeys.inks)
            storeys.block = laid.size
            storeys.readings = set.map { row, words, size, wide in
                let slots = here.rowSlots[row], left = slots.map { laid.frames[$0].minX }.min() ?? 0, right = slots.map { laid.frames[$0].maxX }.max() ?? 0
                // Drawn out to both edges of its row, or past the loose one.
                let space = words.count > 1 ? (wide - words.reduce(CGFloat(0)) { $0 + $1.type.advance } * size) / CGFloat(words.count - 1) : 0
                var x = trailing ? right - wide : left, spots: [(word: StageAsideWord, x: CGFloat)] = []
                if words.count == 1 { x = trailing ? right - words[0].type.advance * size : left }
                for word in words { spots.append((word, x)); x += word.type.advance * size + space }
                // (Its capitals start a little under the row's own ink.)
                let line = (slots.map { laid.frames[$0].minY + laid.baselines[$0] }.first ?? 0) + (slots.map { storeys.inks[$0].down }.max() ?? 0)
                return .init(words: spots, size: size, foot: line + unit * 0.20 + size * 0.74)
            }
            return storeys
        }
    }

    /// The faces an answer stands over.
    func torqueBeside(_ words: [StageAsideWord], plan: TorquePlan) -> ClosedRange<Int> {
        let start = words.first?.start ?? 0, end = words.map(\.end).max() ?? start
        let from = plan.faces.lastIndex { $0.start <= start + 0.05 } ?? 0, until = plan.faces.lastIndex { $0.start <= end + 0.3 } ?? from
        return from...max(from, until)
    }

    /// A face's readings, each in the storey under its row.
    func torqueReadings(_ storeys: TorqueStoreys, runs: [StageRun]) -> some View {
        let over = unit, come = carry?.incoming != nil ? 1 : Easing.smoothstep((time - (runs.first?.start ?? 0) + 0.05) / 0.2)
        return Canvas { context, _ in
            context.translateBy(x: over, y: over)
            var brush = StageBrush(context: context)
            for reading in storeys.readings {
                for (word, x) in reading.words {
                    let sample = sample(runs[word.run], of: runs.count), onset = word.start - StageMotion.lead, unitTime = StageMotion.torqueUnit
                    // The other way round to its word: out from where it waited and
                    // back, so there is never a second of it beside the first, and
                    // not so far that it cannot be read meanwhile.
                    let there = reduceMotion ? (time >= onset ? 1 : 0) : Easing.smoothstep((time - onset) / unitTime)
                    let wrung = reduceMotion ? 0 : -StageMotion.torqueWringAngle * 0.55 * TorqueRest.wrings((time - onset) / (4.5 * unitTime))
                    let deep = reduceMotion ? 1 : StageMotion.torqueEdge(time - onset - unitTime * 0.5)
                    if there < 1 {
                        TorqueRest.word(word.type, x: x, foot: reading.foot, size: reading.size, wrung: wrung, deep: 0, colours: [sample.rest], strength: StageLit.waiting * (1 - there) * come, with: &brush)
                    }
                    TorqueRest.word(word.type, x: x, foot: reading.foot, size: reading.size, wrung: wrung, deep: deep, colours: TorqueRest.shades(sample.sweeps ? sample.sung : sample.rest), strength: there, with: &brush)
                }
            }
        }
        .padding(-over)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// The answers, each in its storey over the words, turning against the column.
    @ViewBuilder
    func torqueAnswers(_ runs: [StageRun], plan: TorquePlan, storeys: [TorqueStoreys], available: CGSize) -> some View {
        let groups = answerWords(runs)
        if !groups.isEmpty, !(rests && time >= exitStart) {
            let over = CGSize(width: stageSize.width * 0.125, height: stageSize.height * 0.20)
            Canvas { context, _ in
                context.translateBy(x: over.width, y: over.height)
                var brush = StageBrush(context: context)
                let sample = ink.sample(slot: 0.5, seed: UInt64(abs(seed &+ 31))), sung = sample.sweeps ? sample.sung : sample.rest
                for words in groups {
                    guard let start = words.first?.start, let end = words.map(\.end).max(), let first = storeys.first(where: { $0.face == torqueBeside(words, plan: plan).lowerBound }) else { continue }
                    let leaves = carry?.outgoing.map(StageMotion.torqueHandover) ?? exitStart, goes = min(max(end + 0.35, start + 1.0), max(end, leaves))
                    guard time > start - 0.4, time < goes + 1 else { continue }
                    // Over the block it is with, and from one to the next as the column turns.
                    func stands(_ index: Int) -> (top: CGFloat, half: CGFloat, fit: CGFloat) {
                        let whole = (storeys.first { $0.face == index } ?? first).whole, fit = LyricStageFit.scale(content: whole, available: available)
                        let lift = TorqueTurn.lift(size: whole, available: available, clear: cardFoot > 0 ? stageSize.height / 2 - cardFoot : nil)
                        return (stageSize.height / 2 - lift - whole.height * fit / 2, whole.width * fit / 2, fit)
                    }
                    let beside = torqueBeside(words, plan: plan), rho = Self.torqueRotation(plan, at: time, shownCount: runs.count, reduceMotion: false, carry: nil)
                    let on = min(Double(beside.upperBound), max(Double(beside.lowerBound), rho)), one = stands(Int(on.rounded(.down))), two = stands(Int(on.rounded(.up))), part = CGFloat(on - on.rounded(.down))
                    let top = one.top + (two.top - one.top) * part, fit = one.fit + (two.fit - one.fit) * part, wide = one.half + (two.half - one.half) * part, flush = !plan.faces[beside.lowerBound].flushTrailing
                    let gap: CGFloat = 0.30, ems = words.reduce(CGFloat(0)) { $0 + $1.type.advance } + gap * CGFloat(words.count - 1)
                    let half = max(wide, unit * 2.5 * fit), size = min(unit * 1.02 * fit, stageSize.width * 0.8 / max(0.1, ems))
                    let onset = start - 0.16, unitTime = StageMotion.torqueUnit
                    // In from the left as the faces come from the right, and out where they come from.
                    let turn = reduceMotion ? 0 : -90 * (1 - StageMotion.torqueTurn((time - onset) / (4 * unitTime))) + 75 * StageMotion.torqueIn((time - goes) / (3 * unitTime))
                    let fade = reduceMotion ? Easing.smoothstep((time - start + 0.3) / 0.3) * (1 - Easing.smoothstep((time - goes) / 0.4))
                        : Easing.smoothstep((time - onset) / (1.5 * unitTime)) * (1 - Easing.smoothstep((time - goes) / (3 * unitTime)))
                    guard fade > 0.004 else { continue }
                    let angle = turn * .pi / 180, c = CGFloat(cos(angle)), s = CGFloat(sin(angle)), foot = top + size * 0.80
                    var pen = flush ? half - ems * size : -half
                    for word in words {
                        for (i, letter) in word.type.letters.enumerated() {
                            let lit = StageLit.letter(i, of: word.type.letters.count, start: word.start, end: word.end, at: time, still: reduceMotion)
                            // On the column's side: carried round it and squashed as it turns.
                            let x = stageSize.width / 2 + half * s + (pen + letter.x * size) * c
                            let place = CGAffineTransform(a: size * c, b: -s * 0.1 * size, c: 0, d: size * (1 - 0.08 * abs(s)), tx: x, ty: foot - s * 0.1 * (pen + letter.x * size))
                            if lit < 1 { brush.letter(letter, place, sample.rest, fade * 0.45 * (1 - lit * 0.5)) }
                            brush.letter(letter, place, sung, fade * lit)
                        }
                        pen += (word.type.advance + gap) * size
                    }
                }
            }
            .padding(.horizontal, -over.width).padding(.vertical, -over.height)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

@MainActor
enum TorqueRest {
    static let deep: CGFloat = 0.055
    /// How far a word is wrung on its way out and back again, `u` from 0 to 1.
    static func wrings(_ u: Double) -> Double { Easing.smoothstep(u / 0.32) * (1 - Easing.smoothstep((u - 0.32) / 0.68)) }

    /// A word's own colour, and its thick edge's from the near step to the far.
    static func shades(_ colour: Color) -> [Color] {
        [colour] + StageLyricView.torqueEdgeColours(colour, factors: [0.33, 0.67, 1].map { StageLyricView.torqueEdgeShade($0) })
    }

    /// A word flat on a storey, wrung about its own middle by `wrung` degrees, with its thick edge.
    static func word(_ type: StageGlyphs, x: CGFloat, foot: CGFloat, size: CGFloat, wrung: Double, deep share: Double, colours: [Color], strength: Double, with brush: inout StageBrush) {
        guard strength > 0.004 else { return }
        let angle = wrung * .pi / 180, c = CGFloat(max(0.001, cos(angle))), s = CGFloat(sin(angle)), half = type.advance * size / 2, depth = size * deep * CGFloat(share)
        for step in colours.indices.reversed() {
            let back = colours.count > 1 ? CGFloat(step) / CGFloat(colours.count - 1) : 0
            if step > 0, depth < 0.2 { continue }
            for letter in type.letters {
                let along = letter.x * size - half
                brush.letter(letter, CGAffineTransform(a: size * c, b: -s * 0.1 * size, c: 0, d: size * (1 - 0.08 * abs(s)),
                                                       tx: x + half + along * c + depth * back * 0.55, ty: foot - s * 0.1 * along + depth * back), colours[step], strength)
            }
        }
    }
}

// MARK: - The break

extension TorqueRest {
    /// A colour that can be put in shade.
    private struct Tint {
        var r = 1.0, g = 1.0, b = 1.0
        init(_ colour: Color) {
            guard let rgb = NSColor(colour).usingColorSpace(.sRGB) else { return }
            r = Double(rgb.redComponent); g = Double(rgb.greenComponent); b = Double(rgb.blueComponent)
        }
        func shaded(_ by: Double) -> Color { Color(.sRGB, red: r * by, green: g * by, blue: b * by) }
    }

    /// One row of the tower: some of a line's words, drawn out to its sides.
    @MainActor private struct Course {
        var words: [(id: Int, type: StageGlyphs, x: Double)] = []
        var size = 0.0
        var height: Double { size * 0.94 }

        /// The rows of a line's faces, each `wide` from edge to edge.
        static func rows(_ words: [StageWordset.Word], plan: StageLyricView.TorquePlan, wide: Double) -> [Course] {
            let gap = 0.27
            // (A row with more in it than is heavy enough for a tower is two.)
            func parted(_ row: [StageWordset.Word]) -> [[StageWordset.Word]] {
                func ems(_ words: ArraySlice<StageWordset.Word>) -> Double { words.reduce(0) { $0 + Double($1.type.advance) + gap } }
                guard row.count > 1, ems(row[...]) > 5.4 else { return [row] }
                let cut = (1..<row.count).min { abs(ems(row[..<$0]) - ems(row[$0...])) < abs(ems(row[..<$1]) - ems(row[$1...])) }!
                let halves = [Array(row[..<cut]), Array(row[cut...])]
                return (plan.rightToLeft ? halves.reversed() : halves).flatMap(parted)
            }
            let groups = plan.faces.flatMap(\.rows).map { row in (plan.rightToLeft ? row.reversed() : row).compactMap { id in words.first { $0.run.id == id } } }.filter { !$0.isEmpty }.flatMap(parted)
            return groups.map { group in
                let taken = group.reduce(0.0) { $0 + Double($1.type.advance) }, ems = taken + gap * Double(group.count - 1)
                var course = Course(); course.size = min(wide / max(0.1, ems), wide * 0.40)
                // Edge to edge: what is over goes between the words, or, with one alone, on both its sides.
                let loose = wide - taken * course.size
                var x = group.count > 1 ? -wide / 2 : -taken * course.size / 2
                for word in group { course.words.append((word.run.id, word.type, x)); x += Double(word.type.advance) * course.size + (group.count > 1 ? loose / Double(group.count - 1) : 0) }
                return course
            }
        }
    }

    /// The quarter turns of the storeys: when each sets out, and in what order they follow.
    struct Quarters {
        static let first = 1.5, every = 2.3
        var starts: [Double] = []
        /// The whole quarters made before those, of the storeys with an even number and of the others.
        var made = (even: 0, odd: 0)
        /// The one that brings the next line round; nil in a break too short for it.
        var last: Double?

        init(span: Double, since: Double) {
            guard span.isFinite else {
                // (Only the ones still on their way are asked for.)
                let now = max(0, Int(((since - Self.first) / Self.every).rounded(.down)))
                starts = (max(0, now - 1)...(now + 1)).map { Self.first + Self.every * Double($0) }
                for n in 0..<max(0, now - 1) {
                    let way = Self.way(Self.first + Self.every * Double(n))
                    made.even += Self.side(way, even: true); made.odd += Self.side(way, even: false)
                }
                return
            }
            last = span > 4.6 ? span - 3.3 : nil
            let room = (last ?? 0) - Self.first - 1.6
            guard room > 0 else { return }
            let count = max(1, Int((room / Self.every).rounded())) , each = max(Self.every * 0.8, room / Double(count))
            starts = (0..<count).map { Self.first + each * Double($0) }
        }

        /// Which of the five ways a turn that sets out at `start` goes, and to which side.
        static func way(_ start: Double) -> Int { Int((LyricTempo.original(start) * 10).rounded()) % 5 }
        static func side(_ way: Int, even: Bool) -> Int {
            switch way {
            case 0, 1: return 1
            case 2: return even ? 1 : -1
            case 3: return -1
            default: return even ? -1 : 1
            }
        }

        /// How far storey `j` is through its turns, in quarters; `y`: -1 at the top, 1 at the foot.
        func turned(_ j: Int, y: Double, since: Double) -> (quarters: Double, whole: Int) {
            let even = j.isMultiple(of: 2)
            var whole = even ? made.even : made.odd, sum = Double(whole)
            for start in starts {
                let way = Self.way(start), side = Self.side(way, even: even), late: Double, long: Double
                switch way {
                case 0: late = abs(y) * 0.16; long = 0.95
                case 1: late = (1 - y) * 0.34; long = 1.0
                case 2: late = abs(y) * 0.10; long = 1.1
                case 3: late = (1 + y) * 0.42; long = 1.15
                default: late = (1 - abs(y)) * 0.40; long = 1.0
                }
                sum += Double(side) * StageMotion.torqueTurn((since - start - late) / long); whole += side
            }
            return (sum, whole)
        }
        func brings(_ y: Double, since: Double) -> Double { last.map { StageMotion.torqueTurn((since - $0 - (1 - y) * 0.30) / 1.0) } ?? 0 }
    }

    static func draw(_ at: StageRest, ink: LyricInk, stage: CGSize, reach: CGSize, with brush: inout StageBrush) {
        let rest = at.rest, since = rest.since, span = rest.span
        guard let line = at.before ?? at.after else { return }
        let before = StageWordset(at.before, marks: at.marks.before, ink: ink, sung: true), after = StageWordset(at.after, marks: at.marks.after, ink: ink, sung: false)
        let wide = Double(stage.width) * 0.50, half = wide / 2, eye = wide * 3.4, middle = Double(stage.height) / 2, high = Double(stage.height / 2 + reach.height)
        let nextPlan = StageLyricView.torquePlan(after.runs), next = Course.rows(after.words, plan: nextPlan, wide: wide)
        let rows = before.words.isEmpty ? next : Course.rows(before.words, plan: StageLyricView.torquePlan(before.runs), wide: wide)
        guard !rows.isEmpty else { return }
        let tints = (before.words.isEmpty ? after : before).words.map { Tint($0.sung) }, nextTints = after.words.map { Tint($0.rest) }

        // Where the last phrase stood, word by word (`torqueFace`, `TorqueTurn`).
        var stood: [Int: (x: Double, y: Double, size: Double, deep: Double, shade: Double)] = [:], tip = 0.0
        if let own = at.before, !before.words.isEmpty {
            let plan = StageLyricView.torquePlan(before.runs)
            if let face = plan.faces.last {
                let storeys = own.torqueStoreys(before.runs, plan: plan).first { $0.face == plan.faces.count - 1 }
                let laid = own.torqueFrames(face, plan: plan, boxes: before.words.map(\.box), texts: before.runs.map(\.text), under: storeys?.under ?? [], least: storeys?.reach ?? 0, inks: storeys?.inks ?? [])
                let head = storeys?.head ?? 0, whole = CGSize(width: laid.size.width, height: laid.size.height + head), available = CGSize(width: stage.width * 0.9, height: stage.height * 0.9)
                let fit = Double(LyricStageFit.scale(content: whole, available: available)), up = Double(TorqueTurn.lift(size: whole, available: available, clear: at.foot > 0 ? stage.height / 2 - at.foot : nil))
                tip = (face.flushTrailing ? 4 : -4) * .pi / 180
                for (slot, id) in face.runs.enumerated() {
                    let role = plan.roles[id], size = Double(StageLyricView.torqueSize(role, unit: own.unit)), box = before.words[id].box
                    let fitted = min(1, Double(stage.width) * 0.8 / max(1, Double(box.advance) / 100 * size)), lift = Double(before.lift) * size
                    let x = Double(laid.frames[slot].minX) + (plan.rightToLeft ? size * Double(StageLyricView.torqueDepth(role)) * 0.9 : 0) - Double(whole.width) / 2, y = Double(head + laid.frames[slot].minY + laid.baselines[slot]) - lift - Double(whole.height) / 2
                    let deep = Double(StageLyricView.torqueDepth(role)) * (role == .focal && plan.held[id] > 0 ? 1.6 : 1)
                    stood[id] = ((x * cos(tip) - y * sin(tip)) * fit, (x * sin(tip) + y * cos(tip)) * fit - up, size * fitted * fit, deep, id == before.runs.count - 1 ? 1 : 0.93)
                }
            }
        }

        // The tower: the rows with the last phrase in the middle, the line on over and under them.
        let ownRows = rows.indices.filter { row in rows[row].words.contains { stood[$0.id] != nil } }
        let firstOwn = ownRows.first ?? 0, lastOwn = ownRows.last ?? 0, tall = (firstOwn...lastOwn).reduce(0.0) { $0 + rows[$1].height }
        var storeys: [(row: Int, j: Int, y: Double)] = []
        var y = -tall / 2, j = firstOwn
        while y < high * 1.02 { let row = ((j % rows.count) + rows.count) % rows.count; storeys.append((row, j, y + rows[row].height / 2)); y += rows[row].height; j += 1 }
        y = -tall / 2; j = firstOwn - 1
        while y > -high * 1.02 { let row = ((j % rows.count) + rows.count) % rows.count; y -= rows[row].height; storeys.append((row, j, y + rows[row].height / 2)); j -= 1 }
        let nextFrom = storeys.filter { $0.y > -high * 0.62 }.map(\.j).min() ?? 0

        // (In a short break there is no time for a tower, nor half of one: the phrase itself is wrung, and gone.)
        let much = span < 2.6 ? 0.0 : 1
        let quarters = Quarters(span: rest.gives.isFinite ? span : .infinity, since: since)
        let hold = Easing.smoothstep((since - min(0.9, 0.22 * span)) / min(2.2, 0.4 * span)) * (0.5 + 0.5 * much), grown = 0.7 + 0.3 * Easing.smoothstep(since / 12)
        let released = rest.gives.isFinite ? rest.gives - rest.takes - min(0.78, span * 0.3) : .infinity, leaves = rest.gives.isFinite ? span - 0.33 : .infinity
        let wound = span > 3 ? Easing.smoothstep((since - released + 1.5) / 1.45) : 0
        let unwound = 1 - StageCurve.settle(since - released, 10, damping: 0.6)
        let calm = 1 - Easing.smoothstep((since - released + 0.3) / 0.3), going = StageMotion.torqueIn((since - leaves) / 0.30), gone = 1 - Easing.smoothstep((since - leaves) / 0.30)
        guard gone > 0.004 else { return }

        let was = brush.context
        brush.context.translateBy(x: stage.width / 2, y: CGFloat(middle))
        for storey in storeys.sorted(by: { abs($0.y) > abs($1.y) }) {
            let course = rows[storey.row], isOwn = (firstOwn...lastOwn).contains(storey.j) && !stood.isEmpty, level = max(-1, min(1, storey.y / high))
            // Each storey is wrung into its place, from the block outwards.
            let away = max(0, abs(storey.y) - tall / 2) / high
            guard isOwn || away < much * 1.3 else { continue }
            let set = isOwn ? 1 : StageMotion.torqueOut((since - 0.22 - away * 1.0) / 0.62)
            let there = isOwn ? 1 : Easing.smoothstep((since - 0.22 - away * 1.0) / 0.22)
            guard there > 0.004 else { continue }
            let turned = quarters.turned(storey.j, y: level, since: since), brings = quarters.brings(level, since: since)
            let ear = rest.voice(0.5 - level * 0.5)
            var angle = (storey.j.isMultiple(of: 2) ? 1.0 : -1) * 84 * (1 - set)
            angle += hold * calm * grown * (92 * (ear - 0.28) + 24 * level * sin(since * 0.33))
            angle += 165 * level * wound * unwound - 60 * going
            let quarter = turned.0 + brings, showsNext = turned.1 + 1
            let edge = 1 - Easing.smoothstep((abs(storey.y) - high * 0.80) / (high * 0.24))
            for side in Int((quarter - angle / 90).rounded(.down)) - 1...Int((quarter - angle / 90).rounded(.up)) + 1 {
                // (A phrase that is only wrung has no other sides.)
                guard much > 0 || side == 0 else { continue }
                let turn = ((Double(side) - quarter) * 90 + angle) * .pi / 180, c = cos(turn), s = sin(turn)
                // (Round the corner it is hidden a little sooner than edge-on: near is one to it.)
                let facing = (c - 0.13) / 0.87
                guard facing > 0.02 else { continue }
                let news = quarters.last.map { since >= $0 } == true && side >= showsNext && !next.isEmpty
                let strength = there * gone * edge * Easing.smoothstep(facing / 0.22), light = 0.40 + 0.60 * pow(facing, 0.8)
                guard strength > 0.006 else { continue }
                // On each side of a storey is another row of the line, so every quarter builds the tower anew.
                let shown = news ? next[(((storey.j - nextFrom) % next.count) + next.count) % next.count] : rows[(((storey.row + side) % rows.count) + rows.count) % rows.count]
                // Another row's words are pressed to the height of this storey.
                let other = news || side % rows.count != 0, press = other ? min(1.7, max(0.5, course.height / shown.height)) : 1
                func point(_ u: Double, _ v: Double) -> CGPoint {
                    let x = half * s + u * c, z = half * c - u * s - half, scale = eye / (eye - z)
                    return CGPoint(x: x * scale, y: v * scale)
                }
                for (id, type, x) in shown.words {
                    let tint = (news ? nextTints : tints)[id]
                    // The last phrase's words from where they stood; the rest are there.
                    var left = x, foot = storey.y + course.height * 0.5 - shown.size * 0.17 * press, size = shown.size, tall = shown.size * press, deep = 0.075, shade = 1.0, tipped = 0.0
                    if isOwn, !other, let from = stood[id] {
                        let e = much * Easing.smoothstep((since - 0.16) / 0.95)
                        left = from.x + (left - from.x) * e; foot = from.y + (foot - from.y) * e; size = from.size + (size - from.size) * e; tall = size
                        deep = from.deep + (deep - from.deep) * e; shade = from.shade + (1 - from.shade) * e; tipped = tip * (1 - e)
                    } else if isOwn, !other {
                        // A word of the row that was not in that phrase comes with it.
                        let e = much * Easing.smoothstep((since - 0.5) / 0.5); guard e > 0.01 else { continue }; shade = 1; size *= 0.8 + 0.2 * e; tall = size
                        if e < 1 { brush.context.opacity = e }
                    }
                    let steps = 3, depth = size * deep, ct = cos(tipped), st = sin(tipped)
                    for step in stride(from: steps, through: 0, by: -1) {
                        let back = Double(step) / Double(steps), du = depth * back * 0.55, dv = depth * back
                        let colour = tint.shaded(light * (step == 0 ? shade : StageLyricView.torqueEdgeShade(CGFloat(back))))
                        for letter in type.letters {
                            let along = Double(letter.middle) * size, up = 0.34
                            let u = left + along * ct + up * tall * st + du * ct - dv * st, v = foot + along * st - up * tall * ct + du * st + dv * ct
                            let o = point(u, v), d = 2.0, right = point(u + d * ct, v + d * st), below = point(u - d * st, v + d * ct)
                            let place = CGAffineTransform(a: (right.x - o.x) / d * size, b: (right.y - o.y) / d * size, c: (below.x - o.x) / d * tall, d: (below.y - o.y) / d * tall, tx: 0, ty: 0)
                            let from = CGPoint(x: letter.advance / 2, y: -up).applying(place)
                            brush.letter(letter, place.concatenating(CGAffineTransform(translationX: o.x - from.x, y: o.y - from.y)), colour, strength)
                        }
                    }
                    brush.context.opacity = 1
                }
            }
        }
        brush.context = was
    }
}
