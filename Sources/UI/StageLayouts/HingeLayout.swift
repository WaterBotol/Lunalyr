import SwiftUI

// Hinge: one of the stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift and StageType.swift.
//
// A wheel seen from the front, as the iPhone's time picker is: each phrase
// (`StagePhrases`) lies on a face, joined to the next along its edge. The
// face being sung is flat to the eye; at each phrase the wheel rolls on, its
// letters one behind the other, goes a touch too far and settles; the phrase
// before folds back over the top and the next waits, faint, underneath. A
// held word leans out of the wheel. From line to line it rolls on the same
// way (`StageCarry`), so a verse is one long turn. (The owner, 24 Dec 2026;
// until then it was an open book, which "looks clunky".)
// What goes with the words, and the break, are in HingeRest.swift.

/// The wheel: faces `height` tall and `step` apart, seen from `eye` away.
struct HingeWheel: Equatable {
    var height: Double
    static let step = 44.0 * .pi / 180
    /// How far the wheel stands back from the eye while it rolls.
    var back = 0.0
    /// How tall the narrow face is that lies under each phrase's own, joined
    /// to it, with its reading; none where there is nothing to read.
    var sill = 0.0
    /// How much larger the wheel is than the least it can be: its faces lie
    /// flatter to each other, and more of them are seen.
    var open = 1.0
    /// From the axis to the edges.
    private var edge: Double { height / 2 / sin(Self.step / 2) * (sill > 0 ? 1.22 : 1) * open }
    /// The angle a phrase's face takes, the one its reading's does, and from
    /// one phrase to the next.
    var face: Double { 2 * asin(min(1, height / 2 / edge)) }
    var under: Double { sill > 0 ? 2 * asin(min(1, sill / 2 / edge)) : 0 }
    var pitch: Double { face + under }
    var radius: Double { edge * cos(face / 2) }
    var eye: Double { height * 8.6 }

    /// Where a point of a face goes: `x` from the wheel's middle, `y` from the
    /// face's own (down), `off` faces below the front, `raised` out of it.
    /// `reads`: of the reading's face under it.
    func project(x: Double, y: Double, off: Double, raised: Double, reads: Bool = false) -> CGPoint {
        let angle: Double = off * pitch + (reads ? pitch / 2 : 0), out: Double = (reads ? edge * cos(under / 2) : radius) + raised
        let down: Double = y * cos(angle) + out * sin(angle)
        let near: Double = -y * sin(angle) + out * cos(angle) - radius - back
        let scale: Double = eye / (eye - near)
        return CGPoint(x: x * scale, y: down * scale)
    }

    /// The same round one letter: where it goes, and its shape there.
    func affine(x: Double, y: Double, off: Double, raised: Double, reads: Bool = false) -> (at: CGPoint, across: CGFloat, lean: CGFloat, tall: CGFloat) {
        let d: Double = height * 0.1
        let at = project(x: x, y: y, off: off, raised: raised, reads: reads), aside = project(x: x + d, y: y, off: off, raised: raised, reads: reads)
        let over = project(x: x, y: y - d, off: off, raised: raised, reads: reads), under = project(x: x, y: y + d, off: off, raised: raised, reads: reads)
        return (at, (aside.x - at.x) / d, (under.x - over.x) / (2 * d), (under.y - over.y) / (2 * d))
    }

    /// The whole face as a transform, for what is not drawn letter by letter.
    func transform(off: Double, raised: Double) -> CATransform3D {
        var eyeward = CATransform3DIdentity
        eyeward.m34 = -1 / eye
        var m = CATransform3DMakeTranslation(0, 0, radius + raised)
        m = CATransform3DConcat(m, CATransform3DMakeRotation(-off * pitch, 1, 0, 0))
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(0, 0, -radius - back))
        return CATransform3DConcat(m, eyeward)
    }

    /// How strongly a face `off` from the front is seen.
    static func seen(_ off: Double) -> Double {
        let far = abs(off)
        return max(0, 1 - 0.55 * Easing.smoothstep(far) - 0.45 * Easing.smoothstep(far - 0.95))
    }
    /// The same on this wheel, whose faces may lie closer or further apart.
    func seen(_ off: Double) -> Double { Self.seen(off * pitch / Self.step) }
}

/// One word on the wheel, for `StageLetterRenderer` and `HingeRollEffect`.
struct HingeRoll {
    var wheel: HingeWheel
    /// The word's middle from the wheel's, its baseline from the face's.
    var x: CGFloat, baseline: CGFloat
    /// How far over the baseline a letter's own middle is.
    var lift0: CGFloat
    /// The face, and where the wheel stands now and at even steps back.
    var face: Double
    var positions: [Double]
    /// The line's extent, which the lag runs along.
    var left: Double, width: Double
    var raised: Double

    /// How far in front of or behind this face the wheel is at `x`: the far
    /// end of a phrase follows the near one.
    func off(at x: Double) -> Double {
        guard positions.count > 1 else { return face - (positions.first ?? 0) }
        let along: Double = min(1, max(0, (x - left) / max(1, width))) * Double(positions.count - 1)
        let index = min(positions.count - 2, Int(along)), part: Double = along - Double(index)
        return face - (positions[index] * (1 - part) + positions[index + 1] * part)
    }
}

/// A word on a tile, in an action, or before macOS 15: its face as one.
struct HingeRollEffect: GeometryEffect {
    let roll: HingeRoll
    /// The baseline from the view's top.
    let baseline: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        var m = CATransform3DMakeTranslation(roll.x - size.width / 2, roll.baseline - baseline, 0)
        m = CATransform3DConcat(m, roll.wheel.transform(off: roll.off(at: roll.x), raised: roll.raised))
        return ProjectionTransform(CATransform3DConcat(m, CATransform3DMakeTranslation(size.width / 2 - roll.x, baseline - roll.baseline, 0)))
    }
}

struct HingeRollWhole: ViewModifier {
    let roll: HingeRoll?
    let baseline: CGFloat
    func body(content: Content) -> some View {
        if let roll {
            content.modifier(HingeRollEffect(roll: roll, baseline: baseline)).opacity(roll.wheel.seen(roll.off(at: roll.x)))
        } else { content }
    }
}

extension StageMotion {
    /// The wheel starts to roll this far ahead of a phrase's first word.
    static let hingeRollLead = 0.22
    /// The hand-over to the next line, start to rest.
    static let hingeTurn = 0.62
    static let hingePace = 11.0, hingeDamping = 0.62
    /// How far behind a phrase's near end its far end rolls (seconds).
    static let hingeLag = 0.13

    /// The wheel's turn from one face to the next, 0 to 1 and a touch past it.
    static func hingeRoll(_ t: Double, speed: Double = 1) -> Double {
        StageCurve.settle(t, hingePace * min(2.2, max(1, speed)).squareRoot(), damping: hingeDamping)
    }

    /// How far round the wheel stands at `time`: 0 with the first face in
    /// front. `starts`: each face's first onset. A line that takes the stage
    /// over from the one before starts a face early; one that hands it on
    /// goes a face further.
    static func hingePosition(starts: [Double], at time: Double, speed: Double, carry: StageCarry?, stands: Bool = false) -> Double {
        guard let first = starts.first else { return 0 }
        var place = 0.0
        for (k, start) in starts.enumerated().dropFirst() {
            // No sooner than half-way through the phrase before.
            let lead = min(hingeRollLead / max(1, speed), (start - starts[k - 1]) * 0.5)
            place += hingeRoll(time - start + lead, speed: speed)
        }
        if let hand = carry?.incoming { place -= 1 - hingeRoll(time - hingeHandover(hand)) }
        else if !stands { place -= 0.9 * (1 - StageCurve.spring(time - first + lead + 0.1, 12)) }
        if let hand = carry?.outgoing { place += hingeRoll(time - hingeHandover(hand)) }
        return place
    }
}

extension StageLyricView {
    /// Hinge's entry point, called by the dispatcher (`StageLyricView.layout`).
    func hingeBody(runs: [StageRun], shown: [StageRun]) -> some View {
        hinge(runs, shown: shown)
    }

    /// The runs on each face: one phrase each, a phrase too wide for the
    /// stage at two thirds of the size parted near its middle.
    static func hingeFaces(_ phrases: [Range<Int>], widths: [CGFloat], gap: CGFloat, room: CGFloat) -> [Range<Int>] {
        func wide(_ range: Range<Int>) -> CGFloat { widths[range].reduce(0, +) + gap * CGFloat(max(0, range.count - 1)) }
        func parted(_ range: Range<Int>) -> [Range<Int>] {
            guard range.count > 1, wide(range) * 0.66 > room else { return [range] }
            let half = wide(range) / 2
            let cut = (range.lowerBound + 1..<range.upperBound).min { abs(wide(range.lowerBound..<$0) - half) < abs(wide(range.lowerBound..<$1) - half) }!
            return parted(range.lowerBound..<cut) + parted(cut..<range.upperBound)
        }
        return phrases.filter { !$0.isEmpty }.flatMap(parted)
    }

    /// The line set on the wheel, the same at every moment.
    func hingeSetting(_ runs: [StageRun], boxes: [StageTypeBox]) -> HingeSetting {
        let phrasing = StagePhrases.phrasing(runs)
        let size: CGFloat = min(unit * 2.9, stageSize.height * 0.23), room: CGFloat = stageSize.width * 0.98
        let gap: CGFloat = 0.24
        let faces = Self.hingeFaces(phrasing.phrases.map(\.runs), widths: boxes.map { $0.advance / 100 * size }, gap: gap * size, room: room)
        let read = readingWords(runs), under = runs.contains { Self.reading(of: $0, in: readings) != nil } && read.isEmpty
        var set = HingeSetting(size: size, room: room, faces: faces, starts: faces.map { runs[$0.lowerBound].start }, backwards: phrasing.rightToLeft,
                               height: Double(size) * (under ? 1.62 : 1.16), foot: under ? 0.14 : 0.35)
        let columns = hingeColumns(runs, set)
        for (k, range) in faces.enumerated() {
            // (Beside an answer's column the phrase makes room from the start.)
            let kept = columns.filter { $0.beside.contains(k) }.map(\.room).max() ?? 0
            let whole: CGFloat = range.reduce(0) { $0 + boxes[$1].advance / 100 } + gap * CGFloat(range.count - 1)
            let type = min(size, (room - kept) / max(0.1, whole)), wide = whole * type, aside = max(0, wide / 2 + kept - room / 2)
            var x: CGFloat = -wide / 2 - aside
            set.words += range.map { index in
                let advance = boxes[index].advance / 100 * type
                defer { x += advance + gap * type }
                let middle = x + advance / 2
                return HingeWord(id: index, face: Double(k), size: type, x: set.backwards ? -middle : middle, line: wide, left: -wide / 2 - aside)
            }
        }
        set.setReadings(read)
        set.setColumns(columns)
        return set
    }

    @ViewBuilder
    private func hinge(_ runs: [StageRun], shown: [StageRun]) -> some View {
        let identity = LyricFontIdentity(settings: settings)
        let boxes = runs.map { box($0, face: identity) }
        let set = hingeSetting(runs, boxes: boxes), faces = set.faces, reads = set.foot < 0.3
        let speed = lineSpeed
        let mode = readWordByWord(runs), stands = wordByWord(runs).stands || fromRest
        let place = { (t: Double) in StageMotion.hingePosition(starts: set.starts, at: t, speed: speed, carry: carry, stands: stands) }
        let still = Double(faces.lastIndex { $0.lowerBound < max(1, shown.count) } ?? 0)
        let turning = reduceMotion ? 0 : min(5, abs(place(time + 0.01) - place(time - 0.01)) / 0.02)
        let wheel = set.wheel(back: set.height * 0.14 * turning), height = set.height
        let positions: [Double] = reduceMotion ? [still] : (0...5).map { place(time - StageMotion.hingeLag * Double($0) / 5) }
        let near = positions.max() ?? 0, far = positions.min() ?? 0
        let backwards = set.backwards, axis = stageSize.height / 2 - set.rise
        let words = set.words.filter { $0.face - near < 1.9 && $0.face - far > -1.95 }
        // (Where a break follows, that has the stage from then on.)
        let gone: Double = rests ? (time < exitStart ? 0 : 1) : Easing.smoothstep((time - exitStart) / 0.4)
        let come: Double = reduceMotion || stands ? 1 : carry?.incoming.map { Easing.smoothstep((time - StageMotion.hingeHandover($0)) / 0.12) }
            ?? Easing.smoothstep((time - (runs.first?.start ?? 0) + StageMotion.lead + 0.1) / 0.16)
        StagePins(pins: words.flatMap { word -> [StagePins.Pin] in
            let base = axis + word.size * set.foot
            return [.init(x: stageSize.width / 2 + word.x, y: base),
                    .init(x: stageSize.width / 2 + word.x, y: base + Self.stageReadingSlot(word.size) + word.size * 0.12)]
        }) {
            ForEach(words) { word in
                let run = runs[word.id], letters = drawsLetters(run)
                let roll = HingeRoll(wheel: wheel, x: word.x, baseline: word.size * set.foot, lift0: word.size * 0.3,
                                     face: word.face, positions: positions, left: Double(word.left) * (backwards ? -1 : 1),
                                     width: Double(word.line) * (backwards ? -1 : 1),
                                     raised: reduceMotion ? 0 : height * (0.26 * StageCurve.hold(run, at: time) + 0.07 * sin(.pi * StageCurve.sung(run, at: time))))
                let below = under(roll, size: word.size)
                let shown = shownOverReading(word.id, of: runs, mode: mode, waiting: waitingShare(run), size: word.size), waiting = shown.waiting
                stageWord(run, of: runs.count, size: word.size, waiting: waiting, letters: letters ? .roll(roll) : nil)
                    .wordAction(accent(run), start: run.start, end: run.end, time: time, size: word.size, glow: sample(run, of: runs.count).glow)
                    .environment(\.lyricActionOnCard, tiled(run))
                    .stageEntrance(shown)
                    .modifier(HingeRollWhole(roll: letters ? nil : roll, baseline: boxes[word.id].ascent / 100 * word.size))
                    .lyricShadow(0.3, radius: 8, y: 3)
                ZStack {
                    Color.clear.frame(width: 1, height: 1)
                    stageReading(run, of: runs.count, size: word.size, maxWidth: max(word.size, boxes[word.id].advance / 100 * word.size),
                                 waiting: waiting, letters: LivelyGlyphHook.lettersCanMove && !reduceMotion ? .roll(below) : nil)
                        .modifier(HingeRollWhole(roll: LivelyGlyphHook.lettersCanMove && !reduceMotion ? nil : below, baseline: word.size * 0.34))
                }
                .opacity(shown.opacity * shown.reading)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .overlay { hingeAsides(runs, set, wheel: wheel, positions: positions, axis: axis) }
        .opacity(come * (1 - gone))
    }

    /// How strongly a word is drawn before it is sung.
    private func waitingShare(_ run: StageRun) -> Double { ink.mode == .sungSweep ? 0.6 : 0.36 }

    /// The same place on the wheel for the reading under the word.
    private func under(_ roll: HingeRoll, size: CGFloat) -> HingeRoll {
        var below = roll
        below.baseline += Self.stageReadingSlot(size) + size * 0.12
        below.lift0 = size * 0.1
        return below
    }

    struct HingeWord: Identifiable {
        let id: Int
        let face: Double
        let size: CGFloat
        /// Its middle from the wheel's, its phrase's width, and where that starts.
        let x: CGFloat, line: CGFloat, left: CGFloat
    }
}
