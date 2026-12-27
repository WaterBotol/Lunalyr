import SwiftUI

// Hinge: what goes with the words, and the break (`BoldRest.swift`).
//
// Readings are on the wheel itself. Under each phrase's face lies a narrow
// one, joined to it along the edge and leaning back a little, with the whole
// reading of the phrase on it in one line about as wide as the phrase: it
// comes up with its phrase, lights word by word, and rolls over the top after
// it. An answer is another column of the same picker, as the minutes are
// beside the hours: narrower, a few words to a face, and it rolls the other
// way. In a break the wheel is let go: every place along the line is turned
// by its own part of the music, so where it is calm the phrases sung before
// come round again whole, and where it is loud they are thrown out of step.

/// A line as it lies on the wheel.
struct HingeSetting {
    var size: CGFloat, room: CGFloat
    /// The runs on each face, and when each is first sung.
    var faces: [Range<Int>], starts: [Double]
    var backwards: Bool
    /// A face's height, and how far under its middle the baseline is (in type sizes).
    var height: Double, foot: CGFloat
    var words: [StageLyricView.HingeWord] = []
    /// The height of the reading's own face under each phrase's.
    var sill = 0.0
    /// How far the axis stands over the middle, so that the two together are in it.
    var rise: CGFloat = 0
    var readings: [Reading] = [], columns: [Column] = []

    struct Reading {
        var word: StageAsideWord
        var face: Int, size: CGFloat, x: CGFloat
    }
    /// An answer: `chunks` on a small wheel of their own.
    struct Column {
        var chunks: [[StageAsideWord]]
        /// The lead's faces it stands beside, and the room it asks of them.
        var beside: ClosedRange<Int>
        var room: CGFloat
        var size: CGFloat, width: CGFloat
        var x: CGFloat = 0
        var start: Double { chunks.first?.first?.start ?? 0 }
        var end: Double { chunks.last?.map(\.end).max() ?? 0 }
        static let gap: CGFloat = 0.30
    }

    func wheel(back: Double = 0, open: Double = 1) -> HingeWheel { HingeWheel(height: height, back: back, sill: sill, open: open) }

    /// Each phrase's reading: one line, each word as near as may be under the
    /// one it reads, the whole about as wide as the phrase.
    @MainActor mutating func setReadings(_ read: [StageAsideWord]) {
        guard !read.isEmpty else { return }
        let gap = 0.30
        for (k, range) in faces.enumerated() {
            let own = read.filter { range.contains($0.run) }, over = words.filter { Int($0.face) == k }
            guard let first = own.first, let lead = over.first else { continue }
            let natural = own.reduce(0) { $0 + Double($1.type.advance) } + gap * Double(own.count - 1)
            let least = Double(lead.size) * 0.42, most = Double(lead.size) * 0.62
            let type = min(Double(room) / max(0.1, natural), max(least, min(most, Double(lead.line) / max(0.1, natural))))
            // Where one word has several, they share its place.
            var centres = own.map { word in Double(over.first { $0.id == word.run }?.x ?? 0) }
            for (i, word) in own.enumerated() {
                let same = own.indices.filter { own[$0].run == word.run }
                if same.count > 1, let at = same.firstIndex(of: i) { centres[i] += Double(at) - Double(same.count - 1) / 2 }
            }
            let widths = own.map { Double($0.type.advance) * type }
            if backwards { centres = centres.map { -$0 } }
            var places = StageSpread.places(centres, widths: widths, gap: gap * type)
            // Not past the edge of the stage.
            let low = (places.first ?? 0) - (widths.first ?? 0) / 2, high = (places.last ?? 0) + (widths.last ?? 0) / 2, half = Double(room) / 2
            let shift = high - low > half * 2 ? -(high + low) / 2 : max(0, -half - low) - max(0, high - half)
            places = places.map { $0 + shift }
            _ = first
            readings += own.enumerated().map { Reading(word: $0.element, face: k, size: type, x: backwards ? -places[$0.offset] : places[$0.offset]) }
        }
        sill = (readings.map { Double($0.size) }.max() ?? 0) * 1.26
        rise = CGFloat(sill * 0.46)
    }

    /// The answers' columns, each just past the end of the longest phrase it stands beside.
    mutating func setColumns(_ given: [Column]) {
        columns = given.map { column in
            var column = column
            let ends: CGFloat = words.filter { column.beside.contains(Int($0.face)) }.map { $0.left + $0.line }.max() ?? 0
            column.x = (ends + column.room - column.width / 2) * (backwards ? -1 : 1)
            return column
        }
    }
}

extension StageLyricView {
    /// The line's answers as columns, before they have a place.
    func hingeColumns(_ runs: [StageRun], _ set: HingeSetting) -> [HingeSetting.Column] {
        guard !set.faces.isEmpty else { return [] }
        return answerWords(runs).compactMap { words in
            // As much on a face as is read at a glance.
            var chunks: [[StageAsideWord]] = []
            for word in words {
                if let last = chunks.last, last.reduce(0, { $0 + $1.text.count + 1 }) + word.text.count <= 9 { chunks[chunks.count - 1].append(word) } else { chunks.append([word]) }
            }
            let ems: CGFloat = chunks.map { chunk in chunk.reduce(CGFloat(0)) { $0 + $1.type.advance } + CGFloat(chunk.count - 1) * HingeSetting.Column.gap }.max() ?? 0
            let size = min(set.size * 0.56, set.room * 0.34 / max(0.1, ems))
            guard let start = words.first?.start, let end = words.map(\.end).max() else { return nil }
            // The phrases in front while it is there.
            let from = set.starts.lastIndex { $0 <= start + 0.05 } ?? 0, until = set.starts.lastIndex { $0 <= end + 0.3 } ?? from
            return HingeSetting.Column(chunks: chunks, beside: from...max(from, until), room: ems * size + size * 0.75, size: size, width: ems * size)
        }
    }

    /// The readings and the answers of the line, on the wheel.
    @ViewBuilder
    func hingeAsides(_ runs: [StageRun], _ set: HingeSetting, wheel: HingeWheel, positions: [Double], axis: CGFloat) -> some View {
        if !set.readings.isEmpty || !set.columns.isEmpty {
            let over = CGSize(width: stageSize.width * 0.125, height: stageSize.height * 0.20), come = readingsCome(runs)
            Canvas { context, _ in
                context.translateBy(x: over.width + stageSize.width / 2, y: over.height + axis)
                var brush = StageBrush(context: context)
                for reading in set.readings {
                    let ends = set.words.first { Int($0.face) == reading.face }
                    let roll = HingeRoll(wheel: wheel, x: reading.x, baseline: 0, lift0: 0, face: Double(reading.face), positions: positions,
                                         left: Double(ends?.left ?? 0) * (set.backwards ? -1 : 1), width: Double(ends?.line ?? 1) * (set.backwards ? -1 : 1), raised: 0)
                    let sample = sample(runs[reading.word.run], of: runs.count)
                    HingeRest.reading(reading, roll: roll, rest: sample.rest, sung: sample.sung, at: time, still: reduceMotion, strength: come, with: &brush)
                }
                for column in set.columns {
                    let sample = ink.sample(slot: 0.5, seed: UInt64(abs(seed &+ 31)))
                    HingeRest.column(column, lead: set.foot * set.size, rest: sample.rest, sung: sample.sweeps ? sample.sung : sample.rest,
                                     leaves: carry?.outgoing.map(StageMotion.hingeHandover) ?? exitStart, at: time, still: reduceMotion, with: &brush)
                }
            }
            .padding(.horizontal, -over.width).padding(.vertical, -over.height)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

@MainActor
enum HingeRest {
    /// A letter on the wheel: `x` from its middle, its baseline `foot` under the middle of its face.
    static func place(_ letter: StageGlyphs.Letter, wheel: HingeWheel, x: Double, foot: Double, off: Double, raised: Double, size: CGFloat, reads: Bool = false) -> CGAffineTransform {
        let lift = 0.3, at = wheel.affine(x: x, y: foot - lift * Double(size), off: off, raised: raised, reads: reads)
        return StageBrush.place(letter, lift: lift, size: size, at: at.at, across: CGVector(dx: at.across, dy: 0), down: CGVector(dx: at.lean, dy: at.tall))
    }

    /// One word of a phrase's reading, on the face under it.
    static func reading(_ reading: HingeSetting.Reading, roll: HingeRoll, rest: Color, sung: Color, at time: Double, still: Bool, strength: Double = 1, with brush: inout StageBrush) {
        let word = reading.word, size = reading.size, left = Double(reading.x) - Double(word.type.advance * size) / 2
        let raised = still ? 0 : Double(size) * 0.10 * StageLit.lift(start: word.start, end: word.end, at: time)
        for (i, letter) in word.type.letters.enumerated() {
            // (What is still to come up lies edge-on under the front, too flat to be read.)
            let x = left + Double(letter.middle * size), off = roll.off(at: x), seen = roll.wheel.seen(off) * strength * (1 - Easing.smoothstep((off - 0.50) / 0.35))
            guard seen > 0.004 else { continue }
            let lit = StageLit.letter(i, of: word.type.letters.count, start: word.start, end: word.end, at: time, still: still)
            let place = place(letter, wheel: roll.wheel, x: x, foot: Double(size) * 0.27, off: off, raised: raised, size: size, reads: true)
            if lit < 1 { brush.letter(letter, place, rest, seen * StageLit.waiting * (lit > 0 ? 1 - lit * 0.5 : 1)) }
            brush.letter(letter, place, sung, seen * lit)
        }
    }

    /// Where an answer's column stands: -1 before it comes, then at each of its faces, and past the last.
    static func columnPlace(_ column: HingeSetting.Column, leaves: Double, at time: Double) -> Double {
        var place = -1.0
        for (k, chunk) in column.chunks.enumerated() {
            let start = chunk.first?.start ?? 0, before = k > 0 ? column.chunks[k - 1].first?.start ?? start : start - 1
            place += StageMotion.hingeRoll(time - start + min(0.20, (start - before) * 0.5), speed: 1.4)
        }
        return place + StageMotion.hingeRoll(time - goes(column, leaves: leaves))
    }
    /// When it rolls away: held a moment, but no longer than the line.
    static func goes(_ column: HingeSetting.Column, leaves: Double) -> Double { min(max(column.end + 0.45, column.start + 1.1), max(column.end, leaves)) }

    static func column(_ column: HingeSetting.Column, lead: CGFloat, rest: Color, sung: Color, leaves: Double, at time: Double, still: Bool, with brush: inout StageBrush) {
        let wheel = HingeWheel(height: Double(column.size) * 1.24), foot = Double(column.size) * 0.35
        let goes = goes(column, leaves: leaves)
        // (Nothing of it is there before or after.)
        let fade = Easing.smoothstep((time - column.start + 0.24) / 0.20) * (1 - Easing.smoothstep((time - goes - (still ? 0 : 0.06)) / 0.34))
        guard fade > 0.004 else { return }
        let place = still ? Double(column.chunks.lastIndex { time >= ($0.first?.start ?? 0) - 0.1 } ?? 0) : columnPlace(column, leaves: leaves, at: time)
        // On the lead's own line.
        let was = brush.context
        brush.context.translateBy(x: column.x, y: lead - CGFloat(foot))
        for (k, chunk) in column.chunks.enumerated() {
            let off = place - Double(k)   // The other way: from above, and away below.
            guard abs(off) < 1.95 else { continue }
            let wide: CGFloat = chunk.reduce(CGFloat(0)) { $0 + $1.type.advance } + CGFloat(chunk.count - 1) * HingeSetting.Column.gap
            var pen = -wide * column.size / 2
            for word in chunk {
                for (i, letter) in word.type.letters.enumerated() {
                    let x = Double(pen + letter.middle * column.size)
                    let lit = StageLit.letter(i, of: word.type.letters.count, start: word.start, end: word.end, at: time, still: still), seen = wheel.seen(off) * fade
                    let at = Self.place(letter, wheel: wheel, x: x, foot: foot, off: off, raised: 0, size: column.size)
                    if lit < 1 { brush.letter(letter, at, rest, seen * 0.42 * (1 - lit * 0.5)) }
                    brush.letter(letter, at, sung, seen * lit)
                }
                pen += (word.type.advance + HingeSetting.Column.gap) * column.size
            }
        }
        brush.context = was
    }

    // MARK: The break

    /// How the wheel turns through a break: from `from`, the last face of the
    /// line before, to `to`, the first of the next.
    struct Turn {
        var from: Double, to: Double
        /// When it starts, and when it sets off for its last face.
        var starts: Double, click: Double
        static let pace = 0.42, held = 0.14

        init(from: Double, takes: Double, gives: Double) {
            self.from = from
            starts = takes + Self.held
            click = gives.isFinite ? max(starts, gives - 0.80) : .infinity
            to = gives.isFinite ? from + max(1, (Self.pace * (click - starts)).rounded()) : .infinity
        }

        /// The wheel's place, before the music has a say.
        func place(_ t: Double) -> Double {
            let s = t - starts
            guard s > 0 else { return from }
            guard to.isFinite else { return from + Self.lingering(Self.pace * (s < 1.4 ? s * s / 2.8 : s - 0.7)) }
            // Up to speed, on, and slower again: one face short of the last, which it clicks into.
            let long = click - starts, way = to - from - 1
            var place = from
            if long > 0.01, way > 0 {
                let ramp = min(1.4, long / 2), speed = way / (long - ramp), u = min(s, long)
                place += Self.lingering(u < ramp ? speed * u * u / (2 * ramp) : u > long - ramp ? way - speed * (long - u) * (long - u) / (2 * ramp) : speed * (u - ramp / 2))
            }
            return place + StageMotion.hingeRoll(t - click)
        }
        /// Slower as a face passes the front, as a picker's rests are felt.
        static func lingering(_ run: Double) -> Double { run - 0.085 * sin(2 * .pi * run) }
    }

    static func draw(_ at: StageRest, ink: LyricInk, stage: CGSize, reach: CGSize, with brush: inout StageBrush) {
        let rest = at.rest, time = rest.time
        let before = StageWordset(at.before, marks: at.marks.before, ink: ink, sung: true), after = StageWordset(at.after, marks: at.marks.after, ink: ink, sung: false)
        let set0 = at.before?.hingeSetting(before.runs, boxes: before.words.map(\.box)), set1 = at.after?.hingeSetting(after.runs, boxes: after.words.map(\.box))
        guard let set = set0 ?? set1 else { return }
        let from = Double(max(0, (set0?.faces.count ?? 1) - 1))
        let turn = Turn(from: from, takes: rest.takes, gives: rest.gives)
        let span = rest.span, half = Double(stage.width / 2 + reach.width)

        // The break taking hold, and letting go from one end of the line to the other.
        let comes = Easing.smoothstep((rest.since - Turn.held) / min(1.8, 0.4 * span))
        func holds(_ along: Double) -> Double {
            guard rest.gives.isFinite else { return comes }
            return comes * (1 - Easing.smoothstep((time - (turn.click - min(1.7, 0.35 * span) + 1.1 * along)) / 0.8))
        }
        let goes = rest.gives.isFinite ? Easing.smoothstep((time - (rest.gives - min(1.7, 0.5 * span))) / min(1.4, 0.4 * span)) : 0
        let grown = 0.65 + 0.35 * Easing.smoothstep(rest.since / 14)
        let open = 1 + 0.86 * comes * (1 - goes)
        let turning = min(2, abs(turn.place(time + 0.01) - turn.place(time - 0.01)) / 0.02)
        let sill = (set0?.sill ?? 0) + ((set1?.sill ?? set0?.sill ?? 0) - (set0?.sill ?? set1?.sill ?? 0)) * goes
        let wheel = HingeWheel(height: set.height, back: set.height * 0.14 * turning, sill: set0 == nil ? set1?.sill ?? 0 : sill, open: open)
        let axis = stage.height / 2 - ((set0?.rise ?? set1?.rise ?? 0) * (1 - goes) + (set1?.rise ?? set0?.rise ?? 0) * goes) * (1 - 0.5 * comes * (1 - goes))

        /// The wheel's place at `x`: the turn, wound along the line and thrown about by the music.
        func place(_ x: Double) -> Double {
            let along = min(1, max(0, (x + half) / (2 * half))), side = along * 2 - 1, hold = holds(along)
            let base = turn.place(time - 0.10 * along)
            guard hold > 0 else { return base }
            let wound = 0.75 * sin(rest.since * 0.23) * side + 0.28 * sin(side * 3.4 - rest.since * 0.7) * Easing.smoothstep((rest.since - 4) / 6)
            let thrown = 1.25 * (rest.voice(along) - 0.22)
            return base + hold * grown * (wound + thrown)
        }

        let was = brush.context
        brush.context.translateBy(x: stage.width / 2, y: axis)
        let middle = turn.place(time), low = Int((middle - 5).rounded(.down)), high = Int((middle + 5.5).rounded(.up))
        for row in low...high {
            // Which line's face it is: the one before's, round and round, then the next one's.
            let next = turn.to.isFinite && Double(row) >= turn.to
            let lineSet = next ? set1 : set0 ?? set1, words = next ? after : set0 == nil ? after : before
            guard let lineSet, !lineSet.faces.isEmpty, !(next && at.handsOn) else { continue }
            let faces = lineSet.faces.count, face = next ? row - Int(turn.to) : ((row % faces) + faces) % faces
            guard !next || face < faces else { continue }
            // (Nothing was over the first face of a line.)
            let own = !next && set0 != nil && row <= Int(from), there: Double = own ? (row >= 0 ? 1 : 0) : 1
            guard there > 0 else { continue }
            let strength: Double = next ? 1 : (own ? 1 : set0 == nil ? comes : min(1, comes * 3)) * (1 - goes)
            let onFace = lineSet.words.filter { Int($0.face) == face }
            guard let line = onFace.first else { continue }
            let wide = Double(line.line) + Double(lineSet.size) * 0.62, copies = next ? 0 : Int((half / wide).rounded(.up))
            for copy in -copies...copies {
                let shift = Double(copy) * wide, beside = copy == 0 ? 1 : comes * (1 - goes)
                guard beside > 0.004, abs(shift) - wide / 2 < half else { continue }
                for spot in onFace {
                    let word = words.words[spot.id], left = Double(spot.x) - Double(word.box.advance / 100 * spot.size) / 2 + shift
                    let colour = next ? word.rest : word.sung, much = strength * beside * (next ? word.waits : 1)
                    guard much > 0.004 else { continue }
                    for (i, letter) in word.type.letters.enumerated() {
                        let x = left + Double(letter.middle * spot.size), off = Double(row) - place(x), seen = wheel.seen(off)
                        guard seen > 0.004 else { continue }
                        let at = HingeRest.place(letter, wheel: wheel, x: x, foot: Double(spot.size * lineSet.foot), off: off, raised: 0, size: spot.size)
                            .concatenating(CGAffineTransform(translationX: 0, y: next ? 0 : -words.lift * spot.size * CGFloat(1 - comes)))
                        // (The next line's first word waits where its entrance has it.)
                        brush.letter(letter, next && word.stands.indices.contains(i) ? word.stands[i].concatenating(at) : at, colour, much * seen)
                    }
                }
                // The phrase's reading goes round with it.
                for read in lineSet.readings where read.face == face {
                    let word = words.words[read.word.run], left = Double(read.x) - Double(read.word.type.advance * read.size) / 2 + shift
                    let much = strength * beside * (next ? StageLit.waiting : 1)
                    guard much > 0.004 else { continue }
                    for letter in read.word.type.letters {
                        let x = left + Double(letter.middle * read.size), off = Double(row) - place(x), seen = wheel.seen(off) * (next ? 1 - Easing.smoothstep((off - 0.50) / 0.35) : 1)
                        guard seen > 0.004 else { continue }
                        brush.letter(letter, HingeRest.place(letter, wheel: wheel, x: x, foot: Double(read.size) * 0.27, off: off, raised: 0, size: read.size, reads: true), next ? word.rest : word.sung, much * seen)
                    }
                }
            }
        }
        brush.context = was
    }
}
