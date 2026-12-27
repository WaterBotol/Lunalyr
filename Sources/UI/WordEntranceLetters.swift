import SwiftUI

// MARK: - Word entrances, letter by letter
//
// Each entrance is one idea carried out by the word's own letters (the
// owner, 24 Dec 2026: "redone and given flair and uniqueness to each one
// while leaving a few more basic, smooth ones"). A layout works out where a
// word is in its entrance (`LetterEntrance.make`) and hands it to the word's
// `Text` through the environment, as an action word's letters are
// (`LivelyGlyphHook`). A word that cannot be parted into letters -- on a
// tile, in an action, in a joined script, before macOS 15 -- and every word
// under Reduce Motion enters as one piece (`WordEntrance.transform`).

/// One word's entrance at one moment.
struct LetterEntrance: Equatable {
    var style: WordArrival
    /// Seconds since the word's onset.
    var age: Double
    /// The type size, in points.
    var size: CGFloat
    /// How much faster than usual it plays: a quickly sung word is there to
    /// be read while it is sung.
    var pace = 1.0
    var seed = 7
    var rightToLeft = false
    /// The word waits faintly before it is sung (the next-word preview): its
    /// letters stand ready, where the entrance has them as it begins, and
    /// make it from there (the owner, 24 Dec 2026: previews "are supposed to
    /// work with word entrances and not simply show the final position").
    /// How strongly it waits is its layout's to say.
    var previewed = false
    /// A word sung in parts: where each begins across it (0...1), and how
    /// long after the first it is sung.
    var parts: [Part] = []
    struct Part: Equatable { var from: Double, after: Double }
    /// How strongly each part is there, where the layout says: a part waits
    /// only when it is the next to be sung. Without it every word of a line
    /// written without spaces stood faint from four seconds before.
    var strengths: [Double]? = nil

    /// Seconds the last letter of a part takes to come to rest, at pace 1.
    static func span(_ style: WordArrival) -> Double {
        switch style {
        case .drop: return 1.35
        case .orbit, .satinRibbon: return 1.15
        case .slots: return 1.1
        case .domino, .ripple: return 1.05
        default: return 0.9
        }
    }
    /// The longest of them (`drop`).
    static let longest = 1.35
    static func pace(sung: Double) -> Double { min(2.2, max(1, 0.5 / max(0.1, sung))) }

    /// Whether `text` makes the entrance letter by letter: before it does and
    /// after, it stands in its place.
    static func applies(_ style: WordArrival, text: String, whole: Bool) -> Bool {
        style.movesLetters && !whole && LivelyGlyphHook.lettersCanMove && LyricScript.allowsGlyphMotion(text)
    }

    /// Nil where the word enters whole, before it is sung, and once it is in.
    static func make(_ style: WordArrival, text: String, start: Double, end: Double, at time: Double, size: CGFloat, seed: UInt64,
                     whole: Bool, previewed: Bool = false, parts: [LyricsFetcher.Word] = [], boundaries: [Double] = [], speed: Double = 1) -> LetterEntrance? {
        guard applies(style, text: text, whole: whole), time >= start || (previewed && time > start - 4) else { return nil }
        var pieces: [Part] = []
        if parts.count > 1, boundaries.count == parts.count + 1 {
            pieces = zip(parts, boundaries).map { Part(from: $1, after: max(0, $0.start - start)) }
        }
        let sung = pieces.isEmpty ? end - start : (end - start) / Double(pieces.count)
        let pace = pace(sung: sung) * speed
        guard time - start < (pieces.last?.after ?? 0) + span(style) / pace else { return nil }
        return LetterEntrance(style: style, age: time - start, size: size, pace: pace, seed: Int(seed % 9973),
                              rightToLeft: LyricScript.isRightToLeft(text), previewed: previewed, parts: pieces)
    }

    /// How far into the entrance (seconds, at pace 1) a waiting letter
    /// stands: far enough to be read, not so far that nothing is left to do.
    static func ready(_ style: WordArrival) -> Double {
        switch style {
        case .domino: return 0.1
        case .orbit: return 0.24
        case .satinRibbon: return 0.16
        case .magnet: return 0.26
        case .unfold, .cutoutFold, .cutoutSlide: return 0.07
        case .elastic: return 0.05
        default: return 0.012
        }
    }

    /// How long after the first of its part letter `index` sets off.
    static func stagger(_ style: WordArrival, index: Int, count: Int, along: Double) -> Double {
        let step = min(0.05, 0.28 / Double(max(1, count))), n = Double(index)
        switch style {
        case .domino, .drop, .cutoutSlide, .slots: return n * step
        case .orbit: return n * step
        case .lift: return n * step * 0.5
        case .glide: return n * step * 0.6
        case .unfold: return n * step * 0.55
        case .satinRibbon: return 0.02 * n
        case .cutoutFold: return abs(along) * 0.05
        case .ripple: return n * min(0.045, 0.4 / Double(max(1, count)))
        default: return 0
        }
    }

    /// Letter `index`'s own time: `u`, or, for a word that waited, never
    /// before the moment it stands ready at, and on from there.
    func clock(_ u: Double, index: Int, count: Int, along: Double) -> Double {
        guard previewed else { return u }
        let ready = Self.ready(style)
        return max(ready + Self.stagger(style, index: index, count: count, along: along), u + (u > 0 ? ready : 0))
    }

    /// How strongly part `number` of a word that waited is there, `u` after
    /// it is sung.
    func strength(of number: Int, sung u: Double) -> Double {
        if let strengths, strengths.indices.contains(number) { return strengths[number] }
        return number == 0 ? 1 : 0.3 + 0.7 * Easing.smoothstep(u / 0.12)
    }

    /// One letter's place: travel in ems, angles in degrees.
    struct Pose: Equatable {
        var dx = 0.0, dy = 0.0, turn = 0.0, sx = 1.0, sy = 1.0, lean = 0.0, opacity = 1.0, blur = 0.0
        /// What it turns and scales about: across it, and ems over the baseline.
        var ax = 0.5, ay = 0.36
    }

    /// The pose of letter `index` of `count` in its part, `u` seconds (at
    /// pace 1) after the part began. `along`: its middle from the word's, in
    /// ems, the way the word reads; `before`: from the letter before it.
    /// Split and Slots are drawn in pieces besides (`LetterEntranceRenderer`).
    // swiftlint:disable:next cyclomatic_complexity
    static func pose(_ style: WordArrival, index: Int, count: Int, u t: Double, along: Double, before: Double, seed: Int) -> Pose {
        func ss(_ x: Double) -> Double { Easing.smoothstep(x) }
        func spring(_ t: Double, _ w: Double) -> Double { StageCurve.spring(t, w) }
        func settle(_ t: Double, _ w: Double, _ z: Double) -> Double { StageCurve.settle(t, w, damping: z) }
        func rnd(_ n: Int) -> Double { LivelyAction.rnd(seed, index + 1, n) }
        let step = min(0.05, 0.28 / Double(max(1, count))), late = t - Double(index) * step
        var p = Pose()
        guard t > 0 else { p.opacity = 0; return p }
        switch style {
        case .lift:
            let u = t - Double(index) * step * 0.5
            p.dy = 0.42 * (1 - spring(u, 10)); p.opacity = ss(u / 0.25)
        case .glide:
            let u = t - Double(index) * step * 0.6, e = spring(u, 9)
            p.dx = 0.8 * (1 - e); p.opacity = ss(u / 0.28); p.blur = 0.035 * (1 - e)
        case .domino:
            // Stood up from lying flat, one after another, each rocking still.
            p.turn = 90 * (1 - settle(late, 13, 0.5)); p.ax = 0.95; p.ay = 0; p.opacity = ss(late / 0.06)
        case .drop:
            // Dropped on the line: squashed as it strikes, and one small bounce.
            let fall = LivelyLetters.tumble(late, floor: 0.95)
            p.dy = late <= 0 ? -0.95 : fall.y - 0.95
            p.sx = 1 + 0.16 * fall.struck; p.sy = 1 - 0.24 * fall.struck; p.ay = 0; p.opacity = ss(late / 0.05)
        case .orbit:
            // Swung in round the word's middle.
            let e = spring(late * 0.8, 9), angle = (1 - e) * 3.6, wide = 1 + 0.5 * (1 - e)
            p.dx = along * wide * cos(angle) - along; p.dy = along * wide * sin(angle) * 0.62
            p.turn = angle * 180 / .pi; p.sx = 0.45 + 0.55 * e; p.sy = p.sx; p.opacity = ss(late / 0.16)
        case .unfold:
            // A paper concertina (its letters' places: `LetterEntranceRenderer`).
            p.sx = open(index, count: count, t); p.ax = 0
            p.opacity = (1 - (index.isMultiple(of: 2) ? 0.62 : 0.2) * (1 - p.sx)) * ss(t / 0.08)
        case .satinRibbon:
            // In along a ribbon that is being pulled straight.
            let u = t - 0.02 * Double(index), e = spring(u, 6.5), phase = along * 1.7 - t * 7, high = 0.5 * (1 - e)
            p.dx = 1.4 * (1 - e); p.dy = high * sin(phase); p.turn = atan(high * 1.7 * cos(phase)) * 180 / .pi; p.opacity = ss(u / 0.2)
        case .splitInk:
            p.dx = 0.55 * (1 - settle(t, 11, 0.8)); p.opacity = ss(t / 0.14)
        case .slots:
            p.opacity = ss(t / 0.08)
        case .magnet:
            // Strewn about, and pulled in with a snap.
            let x = min(1, max(0, (t - 0.03 * rnd(3)) / 0.36)), e = x * x * x
            let ring = t > 0.39 ? 0.06 * exp(-14 * (t - 0.39)) * sin(34 * (t - 0.39)) : 0
            p.dx = (rnd(1) - 0.5) * 2.2 * (1 - e) + along * ring; p.dy = (rnd(2) - 0.5) * 1.8 * (1 - e)
            p.turn = (rnd(4) - 0.5) * 150 * (1 - e); p.opacity = ss(t / 0.12) * (0.55 + 0.45 * e)
        case .elastic:
            // Drawn out to a thread and let go.
            let e = settle(t, 17, 0.36)
            p.sx = 1 + 0.42 * (1 - e); p.sy = max(0.04, 1 - 0.94 * (1 - e)); p.dx = along * (p.sx - 1); p.opacity = ss(t / 0.06)
        case .cutoutFold:
            // Folded up from the line, from the middle outwards.
            let u = t - abs(along) * 0.05, e = settle(u, 12, 0.6)
            p.sy = max(0.01, sin(min(1.25, max(0, e)) * .pi / 2) / (e > 1 ? sin(min(1.25, e) * .pi / 2) / (1 + 0.5 * (e - 1)) : 1))
            p.lean = -0.7 * (1 - e); p.ay = 0; p.opacity = (0.35 + 0.65 * min(1, e)) * ss(u / 0.05)
        case .cutoutSlide:
            // Dealt out from under the letter before.
            let e = settle(late, 14, 0.72)
            p.dx = -before * (1 - e); p.dy = -0.12 * sin(.pi * min(1, max(0, e))); p.turn = -26 * (1 - e); p.ay = 0; p.opacity = ss(late / 0.08)
        case .ripple:
            // A wave goes through and leaves them standing.
            let u = t - Double(index) * min(0.045, 0.4 / Double(max(1, count))), h = u > 0 ? exp(-5.2 * u) * sin(13 * u) : 0
            p.dy = (u <= 0 ? 0.3 : 0.3 * exp(-9 * u)) - 0.42 * h
            p.sx = 1 - 0.1 * h; p.sy = 1 + 0.32 * h; p.ay = 0; p.opacity = ss(u / 0.1)
        default: break
        }
        // Whatever is left of it is gone by the end.
        let rest = 1 - ss((t - span(style) + 0.32) / 0.28)
        p.dx *= rest; p.dy *= rest; p.turn *= rest; p.lean *= rest; p.blur *= rest
        p.sx = 1 + (p.sx - 1) * rest; p.sy = 1 + (p.sy - 1) * rest; p.opacity = 1 + (p.opacity - 1) * rest
        return p
    }

    /// Unfold: how far open fold `index` is.
    static func open(_ index: Int, count: Int, _ t: Double) -> Double {
        let step = min(0.05, 0.28 / Double(max(1, count))) * 0.55
        return max(0.02, sin(min(1, StageCurve.settle(t - Double(index) * step, 11, damping: 0.85)) * .pi / 2))
    }
}

private struct LetterEntranceKey: EnvironmentKey { static let defaultValue: LetterEntrance? = nil }
extension EnvironmentValues {
    /// The entrance a word's letters are making, for its `Text` (`LivelyGlyphHook`).
    var lyricEntrance: LetterEntrance? {
        get { self[LetterEntranceKey.self] }
        set { self[LetterEntranceKey.self] = newValue }
    }
}

@available(macOS 15.0, *)
struct LetterEntranceRenderer: TextRenderer {
    let entrance: LetterEntrance
    var held: LivelyHeldSwell? = nil
    /// A sung layer over the word: how far the sweep is through it. Each
    /// letter takes the colour whole, as the mask would cut letters in flight.
    var sweep: Double? = nil
    /// The voice already going through it.
    var voice: LetterVoice? = nil
    /// Where a stage layout puts each letter: the entrance is made there.
    var stage: StageLetters? = nil

    var displayPadding: EdgeInsets {
        let room = entrance.size * 1.9 + 12
        guard let own = stage?.padding else { return EdgeInsets(top: room, leading: room, bottom: room, trailing: room) }
        return EdgeInsets(top: max(room, own.top), leading: max(room, own.leading), bottom: max(room, own.bottom), trailing: max(room, own.trailing))
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var slices: [Text.Layout.RunSlice] = []
        for line in layout { for run in line {
            // (A symbol set after the word stays where it is.)
            if run[LivelyStill.self] != nil, stage == nil { context.draw(run) } else { slices += Array(run) }
        } }
        guard !slices.isEmpty else { return }
        let rects = slices.map(\.typographicBounds.rect), em = max(1, entrance.size), side: CGFloat = entrance.rightToLeft ? -1 : 1
        let left = rects.map(\.minX).min()!, wide = max(1, rects.map(\.maxX).max()! - left)
        // The letters in reading order, each in the part it is sung in.
        let order = slices.indices.sorted { a, b in
            rects[a].midY != rects[b].midY && abs(rects[a].midY - rects[b].midY) > em * 0.6 ? rects[a].midY < rects[b].midY
                : entrance.rightToLeft ? rects[a].midX > rects[b].midX : rects[a].midX < rects[b].midX
        }
        let parts = entrance.parts.isEmpty ? [LetterEntrance.Part(from: 0, after: 0)] : entrance.parts
        func part(_ along: CGFloat) -> Int { max(0, parts.lastIndex { CGFloat($0.from) <= along + 0.001 } ?? 0) }
        var groups = [[Int]](repeating: [], count: parts.count)
        for slice in order {
            let share = (rects[slice].midX - left) / wide
            groups[part(entrance.rightToLeft ? 1 - share : share)].append(slice)
        }
        for (number, letters) in groups.enumerated() where !letters.isEmpty {
            let u = (entrance.age - parts[number].after) * entrance.pace
            let from = letters.map { rects[$0].minX }.min()!, to = letters.map { rects[$0].maxX }.max()!, centre = (from + to) / 2
            var opened: CGFloat = 0
            for (index, slice) in letters.enumerated() {
                let rect = rects[slice], base = slices[slice].typographicBounds.origin.y
                var c = context
                let share = Double((rect.midX - left) / wide), reading = entrance.rightToLeft ? 1 - share : share
                if let sweep {
                    c.opacity *= Easing.smoothstep((sweep - reading) * Double(max(2, slices.count)) + 0.5)
                    if c.opacity < 0.004 { if entrance.style == .unfold { opened += rect.width * CGFloat(LetterEntrance.open(index, count: letters.count, entrance.clock(u, index: index, count: letters.count, along: 0))) }; continue }
                }
                if let stage, !stage.place(rect, baseline: base, middle: left + wide / 2, in: &c) { continue }
                held?.apply(along: share, count: slices.count, rect: rect, baseline: base, to: &c)
                voice?.apply(index: slice, share: share, rect: rect, baseline: base, to: &c)
                let before = index > 0 ? Double((rect.midX - rects[letters[index - 1]].midX) * side / em) : 0.5
                let along = Double((rect.midX - centre) * side / em), t = entrance.clock(u, index: index, count: letters.count, along: along)
                var pose = LetterEntrance.pose(entrance.style, index: index, count: letters.count, u: t,
                                               along: along, before: before, seed: entrance.seed + number * 31)
                if entrance.style == .unfold {
                    // Each fold starts where the one before it ends.
                    let fold = CGFloat(pose.sx) * rect.width
                    pose.dx = Double(((entrance.rightToLeft ? to - opened - rect.maxX : from + opened - rect.minX) * side) / em)
                    pose.ax = entrance.rightToLeft ? 1 : 0
                    opened += fold
                }
                // There already, as faint as its layout has it; what is sung
                // later in the word stays so until then.
                if entrance.previewed { pose.opacity = entrance.strength(of: number, sung: u) }
                guard pose.opacity > 0.003 else { continue }
                c.opacity *= min(1, pose.opacity)
                switch entrance.style {
                case .splitInk:
                    // Cut along its middle: the halves come from either side and meet.
                    let cut = base - em * 0.36
                    for top in [true, false] {
                        var half = c
                        half.clip(to: Path(CGRect(x: -5000, y: top ? cut - 4000 : cut, width: 10_000, height: 4000)))
                        half.translateBy(x: (top ? -1 : 1) * CGFloat(pose.dx) * em, y: 0)
                        half.draw(slices[slice], options: .disablesSubpixelQuantization)
                    }
                case .slots:
                    reel(slices, letters: letters, index: index, u: t, rect: rect, base: base, em: em, in: c)
                default:
                    place(pose, rect: rect, base: base, em: em, side: side, in: &c)
                    let still = pose == LetterEntrance.Pose() || (abs(pose.dx) + abs(pose.dy) < 0.0005 && pose.turn == 0 && pose.sx == 1 && pose.sy == 1)
                    c.draw(slices[slice], options: still ? [] : .disablesSubpixelQuantization)
                }
            }
        }
    }

    private func place(_ pose: LetterEntrance.Pose, rect: CGRect, base: CGFloat, em: CGFloat, side: CGFloat, in c: inout GraphicsContext) {
        if pose.blur * em > 0.3 { c.addFilter(.blur(radius: pose.blur * em)) }
        let x = rect.minX + rect.width * CGFloat(side < 0 ? 1 - pose.ax : pose.ax), y = base - em * CGFloat(pose.ay)
        c.translateBy(x: x + CGFloat(pose.dx) * em * side, y: y + CGFloat(pose.dy) * em)
        c.rotate(by: .degrees(pose.turn * Double(side)))
        c.concatenate(CGAffineTransform(a: 1, b: 0, c: CGFloat(pose.lean) * side, d: 1, tx: 0, ty: 0))
        c.scaleBy(x: abs(pose.sx) < 0.01 ? 0.01 : pose.sx, y: abs(pose.sy) < 0.01 ? 0.01 : pose.sy)
        c.translateBy(x: -x, y: -y)
    }

    /// Slots: the letter's reel, carrying the word's other letters past, runs
    /// down and stops on it, the first reel first.
    private func reel(_ slices: [Text.Layout.RunSlice], letters: [Int], index: Int, u: Double, rect: CGRect, base: CGFloat, em: CGFloat,
                      in context: GraphicsContext) {
        let step = min(0.05, 0.28 / Double(letters.count)), turns = 3 + index % 2
        let end = 1 - Easing.smoothstep((u - LetterEntrance.span(.slots) + 0.32) / 0.28)
        let at = (1 - StageCurve.settle((u - Double(index) * step) * 0.9 + 0.02, 8.5, damping: 0.82)) * Double(turns) * end
        let stopped = abs(at) <= 0.001
        var window = context
        if !stopped {
            window.clip(to: Path(CGRect(x: rect.minX - em * 0.12, y: base - em * 0.98, width: rect.width + em * 0.24, height: em * 1.28)))
        }
        for k in 0...(stopped ? 0 : turns) {
            let y = stopped ? 0 : at - Double(k)
            guard abs(y) < 1.3 else { continue }
            let other = letters[k == 0 ? index : (index + k * 2 + 1) % letters.count]
            var c = window
            c.opacity *= 1 - 0.75 * Easing.smoothstep(abs(y))
            c.translateBy(x: rect.midX - slices[other].typographicBounds.rect.midX, y: -CGFloat(y) * em * 1.15)
            c.draw(slices[other], options: stopped ? [] : .disablesSubpixelQuantization)
        }
    }
}

/// A sung layer's sweep: its mask, or, while the letters are coming in, none
/// (`LetterEntranceRenderer.sweep` colours them one by one instead).
struct EntranceSweep: ViewModifier {
    let progress: Double
    let rightToLeft: Bool
    let feather: Double
    let active: Bool
    let pad: CGFloat
    @Environment(\.lyricEntrance) private var entrance
    @Environment(\.lyricLivelyGlyphs) private var lively
    func body(content: Content) -> some View {
        if entrance != nil, lively == nil { content } else {
            content.livelySweepMask(progress: progress, rightToLeft: rightToLeft, feather: feather, active: active, pad: pad)
        }
    }
}
