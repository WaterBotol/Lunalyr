import SwiftUI
import simd

/// Pieces of any shape packed into one block with straight edges: side by
/// side at one height, or over one another at one width, and so on inwards.
/// None is stretched, so each comes out at a size of its own.
struct Lockup {
    /// Where each piece is, in the order they were given, and the four edges of it all.
    private(set) var frames: [CGRect] = []
    private(set) var box = CGRect.zero
    private var root: Part?, shapes: [Double] = [], gap = 0.0, mirrored = false

    /// A part of the block: its height for any width is `a` times that and `b` more.
    private indirect enum Part {
        case piece(Int, a: Double)
        case beside([Part], a: Double, b: Double)
        case over([Part], a: Double, b: Double)
        var a: Double { switch self { case .piece(_, let a), .beside(_, let a, _), .over(_, let a, _): return a } }
        var b: Double { switch self { case .piece: return 0; case .beside(_, _, let b), .over(_, _, let b): return b } }
    }

    private static func join(_ parts: [Part], beside: Bool, gap: Double) -> Part {
        let between = gap * Double(parts.count - 1)
        if beside {
            // One height h for all: each is (h - b) / a wide.
            let wide = parts.reduce(0) { $0 + 1 / $1.a }, off = parts.reduce(0) { $0 + $1.b / $1.a }
            return .beside(parts, a: 1 / wide, b: (off - between) / wide)
        }
        return .over(parts, a: parts.reduce(0) { $0 + $1.a }, b: parts.reduce(0) { $0 + $1.b } + between)
    }

    /// The same block, between the same four edges, with some pieces wider
    /// for their height and others less: `wider` 1 for one as it is. What one
    /// takes its neighbours give up.
    func pressed(_ wider: [Double]) -> [CGRect] {
        guard let root, wider.count == shapes.count else { return frames }
        func press(_ part: Part) -> Part {
            switch part {
            case .piece(let index, _): return .piece(index, a: 1 / (shapes[index] * wider[index]))
            case .beside(let parts, _, _): return Self.join(parts.map(press), beside: true, gap: gap)
            case .over(let parts, _, _): return Self.join(parts.map(press), beside: false, gap: gap)
            }
        }
        let part = press(root), high = part.a * Double(box.width) + part.b
        guard high > 1 else { return frames }
        var result = frames
        Self.place(part, CGRect(x: box.minX, y: 0, width: box.width, height: high), gap: gap, mirrored: mirrored, into: &result)
        let down = Double(box.height) / high
        return result.map { CGRect(x: $0.minX, y: box.minY + $0.minY * down, width: $0.width, height: $0.height * down) }
    }

    private struct Dice {
        var state: UInt64
        mutating func roll() -> Double { state = state &* 6364136223846793005 &+ 1442695040888963407; return Double((state >> 33) % 100_000) / 100_000 }
    }

    private static func grow(_ range: Range<Int>, beside: Bool, _ shapes: [Double], gap: Double, _ dice: inout Dice) -> Part {
        if range.count == 1 { return .piece(range.lowerBound, a: 1 / shapes[range.lowerBound]) }
        let count = min(range.count, dice.roll() < 0.62 ? 2 : dice.roll() < 0.75 ? 3 : 4)
        // Cut anywhere, near an end as often as in the middle: that is what makes the large and the small.
        var cuts = Set<Int>()
        while cuts.count < count - 1 { cuts.insert(range.lowerBound + 1 + min(range.count - 2, Int(dice.roll() * Double(range.count - 1)))) }
        let edges = [range.lowerBound] + cuts.sorted() + [range.upperBound]
        return join(zip(edges, edges.dropFirst()).map { grow($0..<$1, beside: !beside, shapes, gap: gap, &dice) }, beside: beside, gap: gap)
    }

    private static func place(_ part: Part, _ rect: CGRect, gap: Double, mirrored: Bool, into frames: inout [CGRect]) {
        switch part {
        case .piece(let index, _): frames[index] = rect
        case .beside(let parts, _, _):
            var x = Double(mirrored ? rect.maxX : rect.minX)
            for part in parts {
                let wide = (Double(rect.height) - part.b) / part.a
                place(part, CGRect(x: mirrored ? x - wide : x, y: rect.minY, width: wide, height: rect.height), gap: gap, mirrored: mirrored, into: &frames)
                x += mirrored ? -(wide + gap) : wide + gap
            }
        case .over(let parts, _, _):
            var y = Double(rect.minY)
            for part in parts {
                let high = part.a * Double(rect.width) + part.b
                place(part, CGRect(x: rect.minX, y: y, width: rect.width, height: high), gap: gap, mirrored: mirrored, into: &frames)
                y += high + gap
            }
        }
    }

    /// Words nobody wants to find written across their desktop by the letters of a harmless line.
    private static let rude = ["shit", "fuck", "fuk", "cunt", "cock", "dick", "tits", "piss", "cum", "fag", "slut", "whore", "nazi", "sex", "porn", "anal", "anus", "twat", "wank", "rape", "nig", "kkk", "poo", "pee", "penis", "arse"]

    /// Whether one of those is to be read in a block, along or down it, that is not in the line itself (`own`).
    static func isRude(_ frames: [CGRect], _ letters: [String], own: String) -> Bool {
        guard frames.count == letters.count, frames.count > 2 else { return false }
        let whole = frames.reduce(CGRect.null) { $0.union($1) }, words = rude.filter { !own.contains($0) }
        for down in [false, true] {
            for step in 0..<14 {
                let at = (Double(step) + 0.5) / 14
                let met = frames.indices.filter { down ? (frames[$0].minX...frames[$0].maxX).contains(whole.minX + whole.width * at) : (frames[$0].minY...frames[$0].maxY).contains(whole.minY + whole.height * at) }
                    .sorted { down ? frames[$0].minY < frames[$1].minY : frames[$0].minX < frames[$1].minX }
                let most = met.map { frames[$0].height }.max() ?? 0
                // (What stands out is read together, whatever small letters are between.)
                for least in [0.0, 0.3, 0.5] {
                    let read = met.filter { frames[$0].height >= most * least }.map { letters[$0] }.joined().lowercased()
                    if words.contains(where: { read.contains($0) }) { return true }
                }
            }
        }
        return false
    }

    /// `shapes`: how wide each piece is for its height. Of many blocks the
    /// one that fills `room` best with sizes far apart, and none too small.
    /// `letters`: what is on the pieces, where they are single letters, and the line they are of.
    init(_ shapes: [Double], in room: CGRect, gap: Double, seed: UInt64, mirrored: Bool = false, tries: Int = 260, letters: (each: [String], line: String)? = nil) {
        guard !shapes.isEmpty, room.width > 1, room.height > 1 else { return }
        let shapes = shapes.map { min(12, max(0.14, $0)) }, wide = Double(room.width), high = Double(room.height)
        var dice = Dice(state: seed &* 0x9E37_79B9_7F4A_7C15 | 1), best: (score: Double, frames: [CGRect], root: Part)?
        for _ in 0..<(shapes.count < 3 ? 8 : tries) {
            let part = Self.grow(0..<shapes.count, beside: dice.roll() < 0.5, shapes, gap: gap, &dice)
            let width = min(wide, (high - part.b) / part.a), height = part.a * width + part.b
            guard width > high * 0.1, height > high * 0.1 else { continue }
            var frames = [CGRect](repeating: .zero, count: shapes.count)
            Self.place(part, CGRect(x: Double(room.midX) - width / 2, y: Double(room.midY) - height / 2, width: width, height: height), gap: gap, mirrored: mirrored, into: &frames)
            var small = Double.infinity, large = 0.0
            for frame in frames { let size = Double(min(frame.height, frame.width * 2.2)); small = min(small, size); large = max(large, size) }
            guard small > 0 else { continue }
            let full = width * height / (wide * high), apart = min(1, log(large / small) / 2.1), tiny = max(0, 0.055 * high - small) / (0.055 * high)
            let score = full + 0.45 * apart - 1.6 * tiny
            if score > best?.score ?? -.infinity, letters.map({ !Self.isRude(frames, $0.each, own: $0.line) }) ?? true { best = (score, frames, part) }
        }
        frames = best?.frames ?? []; root = best?.root; box = frames.reduce(CGRect.null) { $0.union($1) }
        self.shapes = shapes; self.gap = gap; self.mirrored = mirrored
    }
}

/// A break in Scattered. The layout is words of every size; with nobody
/// singing, the line before is set as large as the stage, its words and then
/// its letters of every size in one block with four straight edges. The block
/// is always full: a letter whose part of the music is loud is drawn wider,
/// and presses those about it together. Every few bars the letters are packed
/// another way. The next line comes in from the side it is read from and
/// pushes the last one out at the other, first its letters, in the second
/// half, and before the singing its first word alone, as large as the stage,
/// which then goes down to where it will be sung.
@MainActor
enum ScatteredRest {
    /// How long a setting stands, about.
    nonisolated static let stand = 6.0

    /// The last part of a break, with the next line's first word; none where it is too short for that.
    nonisolated static func ending(_ span: Double) -> Double { span.isFinite && span >= 2.4 ? min(2.7, span * 0.52) : 0 }

    /// When the settings of a break start, from its first moment.
    nonisolated static func settings(_ span: Double) -> [Double] {
        guard span.isFinite else { return (0..<200).map { Double($0) * stand } }
        let long = span - ending(span), count = max(long > 4.8 ? 2 : 1, Int((long / stand).rounded()))
        return (0..<count).map { Double($0) * long / Double(count) }
    }

    /// One setting of a line.
    struct Setting {
        /// The letters each piece is of, and their ink together, in ems from the pen.
        var pieces: [[Int]] = [], boxes: [CGRect] = []
        var block = Lockup([], in: .zero, gap: 0, seed: 0)
        /// How low each one's part of the music is: 0 for the largest to 1 for the smallest.
        var slots: [Double] = []
        var words = false
    }
    /// Where a letter's middle is, and its size across and up.
    struct Cell { var at: PosterPoint, wide: Double, high: Double }
    private struct Key: Hashable { let text: String, count: Int, words: Bool, seed: Int, room: CGRect }
    private static var known: [Key: Setting] = [:]

    /// The most letters there are at once; of a longer line the rest are left out.
    nonisolated static let most = 40

    static func setting(_ letters: [RestLetter], words: Bool, seed: Int, room: CGRect, mirrored: Bool) -> Setting {
        let key = Key(text: letters.map(\.glyph.text).joined(), count: letters.count, words: words, seed: seed, room: room)
        if let setting = known[key] { return setting }
        // The pieces: words as they are written, or letters.
        var pieces: [[Int]] = []
        for (index, letter) in letters.enumerated() {
            if words, let last = pieces.last?.last, letters[last].word == letter.word { pieces[pieces.count - 1].append(index) }
            // (A hyphen or a comma as large as a letter is a bar.)
            else if words || letter.glyph.text.contains(where: { $0.isLetter || $0.isNumber }) || letter.glyph.picture != nil { pieces.append([index]) }
        }
        if !words, pieces.count > most { pieces = Array(pieces.prefix(most)) }
        let boxes = pieces.map { piece in
            piece.reduce(CGRect.null) { box, i in
                let letter = letters[i], ink = CGRect(x: letter.along + letter.middle.x - letter.ink.width / 2, y: letter.middle.y - letter.ink.height / 2, width: letter.ink.width, height: letter.ink.height)
                return box.union(ink)
            }
        }
        let block = Lockup(boxes.map { Double($0.width / max(0.02, $0.height)) }, in: room, gap: Double(room.height) * (words ? 0.05 : 0.032), seed: UInt64(truncatingIfNeeded: seed), mirrored: mirrored,
                           letters: words ? nil : (pieces.map { letters[$0[0]].glyph.text }, spelled(letters)))
        var slots = [Double](repeating: 0.5, count: pieces.count)
        let order = block.frames.indices.sorted { block.frames[$0].width * block.frames[$0].height > block.frames[$1].width * block.frames[$1].height }
        for (rank, piece) in order.enumerated() { slots[piece] = Double(rank) / Double(max(1, order.count - 1)) }
        if known.count > 60 { known.removeAll(keepingCapacity: true) }
        let setting = Setting(pieces: pieces, boxes: boxes, block: block, slots: slots, words: words)
        known[key] = setting
        return setting
    }

    /// The line, a space between its words.
    private static func spelled(_ letters: [RestLetter]) -> String {
        letters.indices.reduce("") { $0 + ($1 > 0 && letters[$1].word != letters[$1 - 1].word ? " " : "") + letters[$1].glyph.text }.lowercased()
    }

    /// How much wider for its height than it is written a piece is, at a
    /// loudness of 0 to 1 where the others' is `mean`. A word keeps its shape more.
    nonisolated static func press(_ loud: Double, mean: Double, word: Bool = false) -> Double {
        exp(min(0.62, max(-0.62, (loud - mean) * (word ? 0.42 : 0.95))))
    }

    /// Where the letters of a setting are with the music as it is, by their order on the line.
    static func cells(_ setting: Setting, _ letters: [RestLetter], voice: (Double) -> Double) -> [Cell?] {
        var cells = [Cell?](repeating: nil, count: letters.count)
        let loud = setting.slots.map(voice), mean = loud.reduce(0, +) / Double(max(1, loud.count))
        for (piece, frame) in zip(setting.pieces.indices, setting.block.pressed(loud.map { press($0, mean: mean, word: setting.words) })) {
            let box = setting.boxes[piece], wide = Double(frame.width / max(0.02, box.width)), high = Double(frame.height / max(0.02, box.height))
            for i in setting.pieces[piece] {
                cells[i] = Cell(at: PosterPoint(Double(frame.midX) + (letters[i].along + letters[i].middle.x - Double(box.midX)) * wide, Double(frame.midY) + (letters[i].middle.y - Double(box.midY)) * high), wide: wide, high: high)
            }
        }
        return cells
    }

    /// Two blocks as one, the second coming in at the side the line is read
    /// from: `share` of the way, each has what it has of the width between
    /// them. Where one ends and the other begins is all that moves.
    nonisolated static func push(_ old: CGRect, _ new: CGRect, _ share: Double, gap: Double, mirrored: Bool) -> (old: CGRect, new: CGRect) {
        let a = old.isNull || old.width < 1 ? new : old, b = new.isNull || new.width < 1 ? old : new
        func mid(_ a: CGFloat, _ b: CGFloat) -> Double { Double(a) + Double(b - a) * share }
        let left = mid(a.minX, b.minX), right = mid(a.maxX, b.maxX), top = mid(a.minY, b.minY), foot = mid(a.maxY, b.maxY), wide = right - left
        let between = old.isNull || new.isNull ? 0 : gap * min(1, 12 * share, 12 * (1 - share)), first = max(0, (wide - between) * share), other = max(0, (wide - between) * (1 - share))
        func rect(_ x: Double, _ w: Double) -> CGRect { CGRect(x: x, y: top, width: w, height: foot - top) }
        return mirrored ? (rect(left, other), rect(right - first, first)) : (rect(right - other, other), rect(left, first))
    }

    /// From rest to rest.
    nonisolated static func eased(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * x * (10 + x * (6 * x - 15)) }

    static func draw(_ letters: RestLetters, with pen: inout RestPen) {
        let rest = pen.rest, span = rest.span, stage = CGRect(origin: .zero, size: rest.room.stage), mirrored = (rest.before ?? rest.after)?.rightToLeft == true
        let room = stage.insetBy(dx: -rest.room.reach.width * 0.30, dy: stage.height * 0.015), since = rest.since, gap = Double(room.height) * 0.032
        let times = settings(span), now = times.lastIndex { $0 <= since } ?? 0
        // The second half is the next line's.
        let turn = letters.before.isEmpty ? 0 : letters.after.isEmpty ? Int.max : max(1, (times.count + 1) / 2)
        func line(_ k: Int) -> [RestLetter] { k >= turn ? letters.after : letters.before }
        func set(_ k: Int) -> Setting {
            let line = line(k), joined = line.contains { !LyricScript.allowsGlyphMotion($0.glyph.text) }
            // (The next line's words are not shown whole before they are sung.)
            return setting(line, words: joined || (k == 0 && turn != 0), seed: Int(rest.takes * 10) &* 31 &+ k &* 7 &+ 1, room: room, mirrored: mirrored)
        }
        /// A whole setting, its block put into another rectangle: only pressed out of shape, never cut.
        func whole(_ setting: Setting, _ line: [RestLetter], in area: CGRect, opacity: Double = 1) {
            let box = setting.block.box
            guard area.width > 0.6, box.width > 1, box.height > 1 else { return }
            let x = Double(area.width / box.width), y = Double(area.height / box.height)
            for (letter, cell) in zip(line, cells(setting, line, voice: rest.voice)) {
                guard let cell else { continue }
                let at = PosterPoint(Double(area.minX) + (cell.at.x - Double(box.minX)) * x, Double(area.minY) + (cell.at.y - Double(box.minY)) * y), size = PosterPoint(cell.wide * x, cell.high * y)
                pen.letter(letter, colour: letter.colour, opacity: opacity) { ($0 - letter.middle) * size + at }
            }
        }
        let here = set(now), current = line(now), ending = ending(span), end = span - ending
        if ending > 0, since >= end {
            // The next line's first word has the stage to itself, and goes down to where it will be sung.
            let first = letters.after.filter { $0.land != nil }, alone = first.isEmpty ? Setting() : setting(first, words: true, seed: 3, room: room, mirrored: mirrored)
            let share = eased((since - end) / (ending * 0.50)), lands = eased((since - end - ending * 0.58) / (ending * 0.40))
            let areas = push(here.block.box, first.isEmpty ? .null : alone.block.box, share, gap: gap, mirrored: mirrored)
            if share < 1 { whole(here, current, in: areas.old) }
            guard !first.isEmpty else { return }
            if lands <= 0 { whole(alone, first, in: areas.new); return }
            for (letter, cell) in zip(first, cells(alone, first, voice: rest.voice)) {
                guard let cell, let land = letter.land else { continue }
                func flies(_ p: PosterPoint) -> PosterPoint { let from = cell.at + (p - letter.middle) * PosterPoint(cell.wide, cell.high); return from + (letter.lands(p) - from) * lands }
                pen.letter(letter, colour: land.colour, opacity: 1, flies)
                pen.letter(letter, colour: letter.colour, opacity: 1 - lands, flies)
            }
            return
        }
        if now == turn {
            // The next line pushes the last one out; or opens, with none before it.
            let share = eased((since - times[now]) / (now == 0 ? 1.3 : 1.7)), last = now > 0 ? set(now - 1) : nil
            let areas = push(last?.block.box ?? .null, here.block.box, share, gap: gap, mirrored: mirrored)
            if let last, share < 1 { whole(last, line(now - 1), in: areas.old) }
            whole(here, current, in: now > 0 || share >= 1 ? areas.new : CGRect(x: mirrored ? here.block.box.maxX - here.block.box.width * share : here.block.box.minX, y: here.block.box.minY, width: here.block.box.width * share, height: here.block.box.height))
            return
        }
        // A break too short for that: the line only starts out, and the next one's first word comes up where it will be sung.
        let short = span.isFinite && ending == 0, out = short ? Easing.smoothstep((since - span * 0.34) / (span * 0.36)) : 0
        let place = cells(here, current, voice: rest.voice), last = now > 0 ? cells(set(now - 1), current, voice: rest.voice) : []
        for (i, letter) in current.enumerated() where out < 1 {
            guard now > 0 || letter.home == nil || rest.time >= letter.free else { continue }
            guard let cell = place[i] else {
                // No room for it: it goes out where it stood.
                let gone = 1 - Easing.smoothstep((since - times[now]) / 0.5)
                if now == 0, letter.home != nil { pen.letter(letter, colour: letter.colour, opacity: letter.opacity * gone) { letter.stood($0) } }
                if now > 0, let was = last[i] { pen.letter(letter, colour: letter.colour, opacity: gone) { ($0 - letter.middle) * PosterPoint(was.wide, was.high) * gone + was.at } }
                continue
            }
            func there(_ p: PosterPoint) -> PosterPoint { (p - letter.middle) * PosterPoint(cell.wide, cell.high) + cell.at }
            if now == 0 {
                let free = letter.goes.isFinite ? max(0, letter.goes - rest.takes) : 0, away = StageCurve.spring(since - free - 0.35 * Double(i) / Double(max(1, current.count)), 2 * .pi * 0.62)
                guard letter.home != nil else {
                    pen.letter(letter, colour: letter.colour, opacity: min(1, away * 3) * (1 - out)) { cell.at + (there($0) - cell.at) * away }
                    continue
                }
                pen.letter(letter, colour: letter.colour, opacity: (letter.opacity + (1 - letter.opacity) * away) * (1 - out)) { let from = letter.stood($0); return from + (there($0) - from) * away }
                continue
            }
            // The same letters packed another way: one after another from where the line is read, smaller while they pass each other.
            let share = Double((cell.at.x - Double(room.minX)) / Double(room.width)), away = eased((since - times[now] - 0.5 * (mirrored ? 1 - share : share)) / 1.15), was = last[i] ?? Cell(at: cell.at, wide: 0.001, high: 0.001)
            let small = 1 - 0.35 * sin(.pi * away), at = was.at + (cell.at - was.at) * away, size = PosterPoint(was.wide * pow(cell.wide / was.wide, away), was.high * pow(cell.high / was.high, away)) * small
            pen.letter(letter, colour: letter.colour, opacity: 1) { ($0 - letter.middle) * size + at }
        }
        if short {
            for (i, letter) in letters.after.enumerated() {
                guard let land = letter.land else { continue }
                let come = eased((since - span * 0.55 - 0.02 * Double(min(i, 6))) / (span * 0.45 - 0.14)), at = letter.lands(letter.middle)
                guard come > 0.01 else { continue }
                pen.letter(letter, colour: land.colour, opacity: min(1, come * 2)) { at + (letter.lands($0) - at) * come }
            }
        }
    }
}

/// A word's reading in Scattered: one more size on the line. It stands on the
/// same baseline at the word's shoulder and waits there from the line's start,
/// so that it can be read ahead; the word is thrown in beside it, gives it a
/// nudge, and the voice goes through the two of them together.
struct ScatteredReading: View {
    let text: String
    let face: CTFont
    let ink: LyricInkSample
    let start: Double
    /// 0 to 1: how far it is sung, and how far it is there.
    let said: Double, awaited: Double
    let still: Bool

    /// How strongly it is there before it is sung.
    static let waiting = 0.55

    var body: some View {
        let colour = ink.sweeps ? ink.sung : ink.rest, faint = (ink.sweeps ? ink.rest : colour).opacity(Self.waiting), size = CTFontGetSize(face), rtl = LyricScript.isRightToLeft(text)
        ZStack {
            if said < 1 { Text(text).foregroundStyle(faint) }
            if said >= 1 { Text(text).foregroundStyle(colour) } else if said > 0 { Text(text).foregroundStyle(colour).mask(LyricSweepMask(progress: said, rightToLeft: rtl, feather: 0.2)) }
        }
        .font(Font(face)).lineLimit(1).fixedSize()
        .modifier(SaysWhere(first: start) { .init(text: text, face: face, size: size, colour: colour, waiting: faint, reads: true) })
        .lyricShadow(0.32, radius: 7, y: 2)
        // Up a little as the voice is in it.
        .offset(y: still ? 0 : -size * 0.07 * sin(.pi * min(1, said * 1.15)))
        .opacity(awaited)
    }
}

/// The voices behind the lead in Scattered: the largest type on the stage and
/// the lightest. Where the lead is heavy words close together on a line, they
/// are thin letters over it, set as wide as they are high, over the word they
/// answer; they open out like a breath for as long as they are heard, each
/// word coming up as it is sung.
struct ScatteredAnswers: View {
    let groups: [BackingVocals.Group]
    /// When each of the lead's words is sung.
    let lead: [Double]
    let time: Double, exitStart: Double
    let baseSize: CGFloat, stageSize: CGSize
    let mood: TrackMood, seed: Int
    @SurfaceStyle private var style
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.wordsResting) private var resting

    /// How strongly a word is there before it is sung.
    static let waiting = 0.30

    /// How far a group has come, and gone: 0 to 1 each.
    static func life(_ group: BackingVocals.Group, next: BackingVocals.Group?, at time: Double, exitStart: Double) -> (come: Double, gone: Double) {
        // (Quicker where another is on its way to the same place.)
        let calm = min(max(group.end + 0.45, group.start + 0.9), max(group.end - 0.1, exitStart - 0.1)), soon = next.map { $0.start - 0.46 } ?? .infinity
        return (Easing.smoothstep((time - group.start + 0.24) / 0.34), Easing.smoothstep((time - min(calm, soon)) / (soon < calm ? 0.30 : 0.55)))
    }

    var body: some View {
        GeometryReader { line in
            // The line is fitted to the stage once it is set: what is over it, in its own points.
            let fit = LyricStageFit.presentationScale(content: line.size, available: stageSize, userScale: CGFloat(style.settings.lyricScale), neutral: 0.75)
            let wide = stageSize.width / fit, high = stageSize.height / fit, over = max(high * 0.16, high * 0.56 - line.size.height / 2)
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for (index, group) in groups.enumerated() {
                    let (come, gone) = Self.life(group, next: index + 1 < groups.count ? groups[index + 1] : nil, at: time, exitStart: min(exitStart, resting?.takes ?? .infinity))
                    guard come > 0, gone < 1 else { continue }
                    draw(group, come: come, gone: gone, wide: Double(wide), over: Double(over), foot: -Double(line.size.height) / 2, in: context)
                }
            }
            .lyricShadow(0.30, radius: 8, y: 2)
            .frame(width: wide * 1.25, height: high * 1.3)
            .position(x: line.size.width / 2, y: line.size.height / 2)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func draw(_ group: BackingVocals.Group, come: Double, gone: Double, wide: Double, over: Double, foot: Double, in context: GraphicsContext) {
        let words = BackingVocalLayer.words([group]), own = style.settings.lyricMeasureFace(size: 200, hero: false, mood: mood, seed: UInt64(abs(seed)), text: "a"), face = LooseType.weighted(own, .light)
        // (A typeface that has only one weight cannot be light: it is fainter.)
        let light = CTFontCopyPostScriptName(own) as String != CTFontCopyPostScriptName(face) as String ? 0.92 : 0.60
        let types = words.map { LooseType.set($0.text, face) }, space = 0.30, lead = 1.02, most = 0.13
        let open = reduceMotion ? 0.05 : 0.015 + 0.075 * (1 - exp(-max(0, time - group.start + 0.24) / 1.1)) + 0.10 * gone
        let joined = words.contains { !LyricScript.allowsGlyphMotion($0.text) }, track = joined ? 0 : open
        let box = types.reduce(CGRect.null) { $0.union($1.box) }, tall = max(0.5, Double(box.height))
        // As large as there is room for over the line, in as many rows as that takes.
        let widths = types.map { $0.advance + (joined ? 0 : most * Double($0.letters.count)) + space }
        var size = 0.0, rows: [Range<Int>] = []
        for count in 1...max(1, min(3, types.count)) {
            let share = PosterRows.share(widths, count), longest = share.map { widths[$0].reduce(0, +) - space }.max() ?? 1
            let fits = min(wide * 0.92 / max(0.5, longest), over * 0.80 / (tall + lead * Double(count - 1)), Double(baseSize) * 3.0)
            if fits > size * 1.15 { size = fits; rows = share }
        }
        size *= reduceMotion ? 1 : 0.94 + 0.06 * come + 0.03 * gone
        // Over the word it answers, as far as it is not wider than the stage.
        let after = self.lead.lastIndex { $0 <= group.start } ?? 0, share = self.lead.count > 1 ? Double(after) / Double(self.lead.count - 1) : 0.5
        let longest = (rows.map { widths[$0].reduce(0, +) - space }.max() ?? 1) * size, middle = (share - 0.5) * max(0, min(wide * 0.92 - longest, wide * 0.7))
        let sample = ink.sample(slot: (share + 0.45).truncatingRemainder(dividingBy: 1), seed: UInt64(abs(seed &+ group.id))), colour = sample.sweeps ? sample.sung : sample.rest
        for (line, row) in rows.enumerated() {
            let set = row.reduce(0.0) { $0 + types[$1].advance + track * Double(types[$1].letters.count) + space } - space
            let base = foot - over * 0.10 - (Double(box.maxY) + lead * Double(rows.count - 1 - line)) * size
            var x = middle - set * size / 2
            for index in row {
                let type = types[index], said = SungCaption.sung(words[index], at: time)
                for (n, letter) in type.letters.enumerated() {
                    let lit = Easing.smoothstep((said * 1.3 - Double(n) / Double(max(1, type.letters.count))) / 0.3), at = PosterPoint(x + (letter.x + track * Double(n)) * size, base)
                    var path = Path()
                    for contour in letter.outline {
                        path.addLines(contour.map { CGPoint(x: at.x + $0.x * size, y: at.y + $0.y * size) })
                        path.closeSubpath()
                    }
                    var c = context
                    c.opacity = come * (1 - gone) * (Self.waiting + (1 - Self.waiting) * lit) * light
                    c.fill(path, with: .color(colour))
                }
                x += (type.advance + track * Double(type.letters.count) + space) * size
            }
        }
    }
}
