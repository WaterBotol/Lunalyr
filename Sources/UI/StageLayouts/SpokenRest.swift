import SwiftUI
import simd

// What goes with the words in Spoken, a reel that each new word turns up by
// one. A reading is the other half of its word's row, as in the credits of a
// film: the script up to a line down the middle, the reading from it. The
// voices behind the lead have a reel of their own beside it, which turns the
// other way. And in a break the reel goes on turning with nobody speaking.

/// Two halves about a line down the middle, on one baseline. It is as wide on
/// either side as its wider half, so that the line stays where it is.
struct Spine: Layout {
    var gap: CGFloat
    /// The first half on the right, as a script written from there has it.
    var mirrored = false

    private func measure(_ subviews: Subviews) -> (sizes: [ViewDimensions], half: CGFloat, up: CGFloat, down: CGFloat) {
        let sizes = subviews.map { $0.dimensions(in: .unspecified) }
        return (sizes, sizes.map(\.width).max() ?? 0, sizes.map { $0[.firstTextBaseline] }.max() ?? 0, sizes.map { $0.height - $0[.firstTextBaseline] }.max() ?? 0)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (sizes, half, up, down) = measure(subviews)
        return CGSize(width: sizes.count < 2 ? half : 2 * half + gap, height: up + down)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (sizes, _, up, _) = measure(subviews)
        for (index, child) in subviews.enumerated() {
            let left = (index == 0) != mirrored, x = sizes.count < 2 ? bounds.midX - sizes[index].width / 2 : left ? bounds.midX - gap / 2 - sizes[index].width : bounds.midX + gap / 2
            child.place(at: CGPoint(x: x, y: bounds.minY + up - sizes[index][.firstTextBaseline]), anchor: .topLeading, proposal: .unspecified)
        }
    }
}

/// A word's reading in Spoken. It is on the reel before its word is: the row
/// that comes next can be read as it waits, and its word joins it as it is sung.
struct SpokenReading: View {
    let text: String
    let face: CTFont
    let ink: LyricInkSample
    let start: Double, end: Double, time: Double
    /// When the word before it was sung.
    let eligible: Double
    /// How strongly its row is there.
    let visible: Double
    let still: Bool

    static let waiting = 0.5
    /// How far it is there before its word is: from the moment it is next, not long before it is sung.
    static func awaited(at time: Double, start: Double, eligible: Double) -> Double {
        Easing.smoothstep((time - min(start - 0.12, max(eligible.isFinite ? eligible + 0.04 : -.infinity, start - 1.15))) / 0.24)
    }

    var body: some View {
        let colour = ink.sweeps ? ink.sung : ink.rest, faint = (ink.sweeps ? ink.rest : colour).opacity(Self.waiting), size = CTFontGetSize(face)
        let said = min(1, max(0, (time - start) / max(0.12, end - start)))
        ZStack {
            if said < 1 { Text(text).foregroundStyle(faint) }
            if said >= 1 { Text(text).foregroundStyle(colour) } else if said > 0 { Text(text).foregroundStyle(colour).mask(LyricSweepMask(progress: said, rightToLeft: LyricScript.isRightToLeft(text), feather: 0.2)) }
        }
        .font(Font(face)).lineLimit(1).fixedSize()
        .modifier(SaysWhere(first: start) { .init(text: text, face: face, size: size, colour: colour, waiting: faint, opacity: visible, reads: true) })
        .opacity(visible * Self.awaited(at: time, start: start, eligible: eligible))
    }
}

/// The voices behind the lead on a stage that rolls.
struct RollingAnswers: View {
    let composition: LyricComposition
    let groups: [BackingVocals.Group]
    let words: [SpokenTypography.Word]
    let time: Double
    let baseSize: CGFloat, stage: CGSize
    /// Where the word in focus is, down the stage.
    let focus: CGFloat
    let reads: Bool
    let mood: TrackMood

    var body: some View {
        switch composition {
        case .cutout: CutoutAnswers(groups: groups, words: words, time: time, baseSize: baseSize, stage: stage, focus: focus, mood: mood)
        default: SpokenAnswers(groups: groups, words: words, time: time, baseSize: baseSize, stage: stage, focus: focus, reads: reads, mood: mood)
        }
    }

    /// The groups that may show at `time`: the window goes back several lines.
    static func current(_ groups: [BackingVocals.Group], at time: Double) -> [BackingVocals.Group] {
        groups.filter { time > $0.start - 1 && time < $0.end + 2.5 }
    }
}

/// The other voice in Spoken has a reel of its own, beside the lead's and at
/// its height, that turns the other way: what it sings comes down from over the
/// top as the lead's words go up, a row at a time where it is more than fits in
/// one, stands at the lead's height while it is sung, and goes on down.
struct SpokenAnswers: View {
    let groups: [BackingVocals.Group]
    let words: [SpokenTypography.Word]
    let time: Double
    let baseSize: CGFloat, stage: CGSize, focus: CGFloat
    /// The lead has readings to the right of the middle: the reel is on its left.
    let reads: Bool
    let mood: TrackMood
    @SurfaceStyle private var style
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.lyricWordAccents) private var accents

    /// How far a group's reel has turned: -1 before it comes, 0 with its first
    /// row at the lead's height, 1 with its second, and one more as it leaves.
    static func roll(_ starts: [Double], end: Double, next: Double, at time: Double) -> Double {
        guard let first = starts.first else { return -1 }
        // (Quicker where the rows are.)
        let turns = starts.indices.reduce(0.0) { sum, k in sum + vc_settle(time - starts[k] + 0.30, min(0.55, max(0.30, (k > 0 ? starts[k] - starts[k - 1] : 1) * 1.1))) }
        return turns - 1 + vc_settle(time - min(next - 0.30, max(end + 0.55, first + 1.0)), 0.60)
    }

    /// Where a row is that is `rank` rows below the lead's height, how large and how strongly there, in its own type size.
    static func row(_ rank: Double, first: Bool) -> (down: Double, scale: Double, shown: Double) {
        let far = abs(rank), near = min(1, far)
        let shown = rank < 0 ? (first ? 1 - Easing.smoothstep(far / 0.9) : 1 - 0.15 * Easing.smoothstep(far) - 0.85 * Easing.smoothstep(far - 1)) : 1 - 0.34 * Easing.smoothstep(rank) - 0.66 * Easing.smoothstep((rank - 1) / 1.1)
        return ((rank < 0 ? -1 : 1) * (1.08 * near + 0.86 * max(0, far - 1)), 1 - 0.34 * near - 0.08 * min(1, max(0, far - 1)), shown)
    }

    /// Words in as few rows as `room` allows, in order.
    static func rows(_ widths: [Double], in room: Double, space: Double) -> [Range<Int>] {
        var rows: [Range<Int>] = [], from = 0, wide = 0.0
        for (index, width) in widths.enumerated() {
            if index > from, wide + space + width > room { rows.append(from..<index); from = index; wide = width } else { wide += width + (index > from ? space : 0) }
        }
        return from < widths.count ? rows + [from..<widths.count] : rows
    }

    var body: some View {
        let shown = RollingAnswers.current(groups, at: time)
        ZStack {
            ForEach(shown.indices, id: \.self) { index in
                reel(shown[index], next: shown.indices.contains(index + 1) ? shown[index + 1].start : .infinity)
            }
        }
        .frame(width: stage.width, height: stage.height)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func reel(_ group: BackingVocals.Group, next: Double) -> some View {
        let sung = BackingVocalLayer.words([group]), full = baseSize * 1.55 * 0.76
        // The room beside whatever the lead sings meanwhile.
        var lead = 0.0
        for word in words where word.source.start < group.end + 0.7 && word.source.end > group.start - 0.6 {
            guard let face = word.face else { continue }
            let mark: Double = accents[word.source.presentationID]?.symbol == nil ? 0 : 0.8, advance: Double = LooseType.set(word.source.text, face).advance
            lead = max(lead, (advance + mark) * Double(word.pointSize) * 1.04)
        }
        let edge = reads ? CGFloat(lead) + baseSize * 0.27 : CGFloat(lead) / 2, room = stage.width * 0.49 - edge - baseSize * 0.5
        // (Lighter than the lead's words that have gone up, which are as small.)
        let own = LooseType.weighted(style.settings.lyricMeasureFace(size: 200, hero: false, mood: mood, text: "a"), .regular)
        let widths = sung.map { LooseType.set($0.text, own).advance }, widest = widths.max() ?? 1
        let beside = room > max(baseSize * 1.9, CGFloat(widest) * full * 0.62)
        let largest = beside ? min(full, room / CGFloat(max(0.5, widest))) : full * 0.9, across = Double(beside ? room : stage.width * 0.86)
        // (A long one a little smaller, or its reel would turn at every word.)
        let size = [1, 0.86, 0.74].map { largest * $0 }.first { Self.rows(widths, in: across / Double($0), space: 0.30).count < 3 } ?? largest * 0.74
        let side: CGFloat = reads ? -1 : 1, x = beside ? stage.width / 2 + side * (edge + baseSize * 0.5 + room / 2) : stage.width / 2
        let y = beside ? focus : focus + baseSize * 1.95, wide = beside ? room : stage.width * 0.86
        let rows = Self.rows(widths, in: Double(wide / size), space: 0.30)
        let roll = Self.roll(rows.map { sung[$0.lowerBound].start }, end: group.end, next: next, at: time)
        // (All of it goes as the last row goes on.)
        let there = 1 - Easing.smoothstep((roll - Double(rows.count - 1)) / 0.9), font = Font(CTFontCreateCopyWithAttributes(own, size, nil, nil))
        return ZStack {
            ForEach(rows.indices, id: \.self) { index in
                let rank = roll - Double(index), place = Self.row(rank, first: index == 0), shown = (reduceMotion ? 1 - Easing.smoothstep(abs(rank) / 0.7) : place.shown) * there
                SungCaption(words: Array(sung[rows[index]]), time: time, font: font, size: size, width: wide * 1.5)
                    .fixedSize()
                    // (Seen a little from the side as it goes round.)
                    .scaleEffect(x: reduceMotion ? 1 : place.scale, y: reduceMotion ? 1 : place.scale * cos(0.5 * min(1.6, abs(rank))))
                    .opacity(shown)
                    .position(x: x, y: y + (reduceMotion ? 0 : CGFloat(place.down) * size))
            }
        }
    }
}

/// A break in Spoken: the reel goes on turning. Its rows are the line before,
/// over and over. With nobody speaking none of them is in front: they are all
/// of a size, and each is as large as the music is at its height, the low
/// notes at the foot of the reel and the high ones at the top. More reels join
/// it on either side, two by two, turning up and down by turns. Every few bars
/// they all come to rest at once, with the line written across them, and turn on. Before the singing they run out one by one, and
/// the last row to come up on the first is the next line's first word.
@MainActor
enum SpokenRest {
    /// A row of a reel: a word, and its reading if it has one, about the middle of the reel; in ems of the word.
    struct Row {
        var letters: [(letter: RestLetter, x: Double, size: Double)]
        /// How far it reaches from the reel's middle, either way.
        var reach: Double
        var start = 0.0
    }

    static func rows(_ letters: [RestLetter], mirrored: Bool = false) -> [Row] {
        var rows: [Row] = [], index = 0
        func wide(_ from: Int, _ to: Int) -> Double { letters[from..<to].map { $0.along + $0.middle.x + $0.ink.width / 2 }.max() ?? 0 }
        while index < letters.count {
            var end = index; while end < letters.count, letters[end].word == letters[index].word { end += 1 }
            var after = end
            if end < letters.count, letters[end].reads, !letters[index].reads { while after < letters.count, letters[after].word == letters[end].word { after += 1 } }
            let own = wide(index, end)
            if after > end {
                let other = wide(end, after) * 0.62, script = mirrored ? 0.17 : -own - 0.17, reading = mirrored ? -other - 0.17 : 0.17
                var row = Row(letters: letters[index..<end].map { ($0, $0.along + script, 1) }, reach: max(own, other) + 0.17)
                for letter in letters[end..<after] { row.letters.append((letter, letter.along * 0.62 + reading, 0.62)) }
                rows.append(row)
            } else {
                rows.append(Row(letters: letters[index..<end].map { ($0, $0.along - own / 2, 1) }, reach: own / 2))
            }
            index = max(after, end)
        }
        return rows
    }

    /// The reels turn by `turn` rows and rest, about every `bars` seconds.
    nonisolated static let turn = 4, bars = 7.0

    /// How long one turn and its rest are, and how many of them there are.
    nonisolated static func turns(_ span: Double) -> (long: Double, count: Int) {
        guard span.isFinite else { return (bars, .max) }
        let count = max(1, Int((span / bars).rounded()))
        return (span / Double(count), count)
    }

    /// How many rows a reel has turned by `since`, and how far it is at rest (0 to 1). From rest, and to rest at the end.
    nonisolated static func turned(_ since: Double, span: Double) -> (rows: Double, rests: Double) {
        let (long, count) = turns(span), at = since / long, whole = min(Double(count == .max ? 1 << 30 : count), at.rounded(.down)), u = at - whole
        // (Off gently and on for most of it, in to its rest more gently still.)
        let on = min(1, max(0, (u - 0.02) / 0.84)), eased = on * on * on * (10 + on * (6 * on - 15))
        let rests = max(1 - Easing.smoothstep((u - 0.05) / 0.16), Easing.smoothstep((u - 0.66) / 0.16))
        return (Double(turn) * (whole + eased), rests)
    }

    /// When reel `number` (1 up) comes on and goes, in seconds from the break's start; none where there is no time for it.
    nonisolated static func stay(_ number: Int, span: Double) -> (comes: Double, goes: Double)? {
        guard number > 0 else { return (-.infinity, .infinity) }
        // (Two by two, or the reel in the middle would not be.)
        let pair = (number - 1) / 2, late = (number - 1) % 2 == 1 ? 0.35 : 0, comes = 1.1 + 7.4 * Double(pair), goes = span.isFinite ? span - 1.75 - 0.5 * Double(pair) : .infinity
        return goes - comes > 2.4 ? (comes + late, goes + late * 0.6) : nil
    }

    static func draw(_ letters: RestLetters, unit: Double, focus: Double, with pen: inout RestPen) {
        // (It turns once the last word is free to: `RestLetter.goes`.)
        var rest = pen.rest
        rest.takes = max(rest.takes, letters.before.map(\.goes).filter(\.isFinite).max() ?? rest.takes)
        let since = rest.since, span = rest.span, stage = CGRect(origin: .zero, size: rest.room.stage), reach = Double(rest.room.reach.width)
        let rtl = (rest.before ?? rest.after)?.rightToLeft == true, before = rows(letters.before, mirrored: rtl), after = rows(letters.after, mirrored: rtl)
        guard !before.isEmpty || !after.isEmpty else { return }
        let said = before.isEmpty ? after : before, count = before.count
        // From one reel to five, each as wide as there is room for.
        let others = (1...4).compactMap { n in stay(n, span: span).map { (number: n, comes: $0.comes, goes: $0.goes) } }
        var there = [Int: Double]()
        for other in others { there[other.number] = StageCurve.spring(since - other.comes, 2 * .pi * 0.45) * (1 - Easing.smoothstep((since - other.goes) / 1.0)) }
        let joined = others.reduce(0.0) { $0 + (there[$1.number] ?? 0) }, wide = Double(stage.width) + 1.5 * reach, column = wide / Double(1 + others.count)
        let (turned, rests) = turned(since, span: span), music = StageCurve.spring(since, 2 * .pi * 0.35), turns = turns(span).count
        // The first reel's row `first` is the last word sung; at the end the next line's first word waits under its middle.
        let first = max(0, count - 1), last = turns == .max ? Int.max : first + turns * turn + 1
        // At rest the line is read across them: so many words of it each time.
        let line = said, across = 1 + others.count, early = 1 + others.filter { $0.comes < SpokenRest.turns(span).long - 1 }.count
        let ends = span.isFinite ? Easing.smoothstep((since - (span - 1.5)) / 1.3) : 0
        for number in [4, 3, 2, 1, 0] {
            let own = number == 0, share = own ? 1 : there[number] ?? 0
            guard share > 0.004 else { continue }
            // 0 in the middle, 1 to its right, 2 to its left and so on.
            let place = number == 0 ? 0 : (number + 1) / 2 * (number % 2 == 1 ? 1 : -1), way: Double = place % 2 == 0 ? 1 : -1
            let x = Double(stage.midX) + Double(place) * column
            // (Alone it is as large as the layout has it.)
            let roll = Double(first) + turned - (own ? 0 : (1 - StageCurve.spring(since - (others.first { $0.number == number }?.comes ?? 0), 2 * .pi * 0.40)) * 3)
            // The rows they come to rest on.
            func rested(_ k: Int) -> Int? {
                let set = (k - first) / turn
                guard k > first, (k - first) % turn == 0, across > 1 else { return nil }
                // (On from where the rest before it ended: at the first there may be fewer reels.)
                let there = set == 1 ? early : across, start = set == 1 ? 0 : early + (set - 2) * across
                return abs(place) <= there / 2 ? (start + place + there / 2) % line.count : nil
            }
            func row(_ k: Int) -> Row? {
                // (The next line's first word only where it can be handed over.)
                if own, k >= last { return k == last ? after.first.flatMap { $0.letters.contains { $0.letter.land != nil } ? $0 : nil } : nil }
                if let set = rested(k) { return line[set] }
                if own {
                    if before.isEmpty { return k > first ? after[(k + after.count) % after.count] : nil }
                    return k < 0 ? nil : before[k % count]
                }
                // The next line's words come among the others as it draws near.
                let list = !after.isEmpty && !before.isEmpty && turns != .max && k - first > turns * turn * 7 / 10 ? after : said
                // (Down the reel they are read in order, whichever way it turns.)
                let index = ((k * Int(way) + number * 2) % list.count + list.count) % list.count
                // (Nor the same word twice, one under the other.)
                return list[list.count > 2 && (rested(k - 1) == index || rested(k + 1) == index) ? (index + 2) % list.count : index]
            }
            // Every row's size, and from the middle outwards where each of them stands.
            let near = Int(roll.rounded()), range = (near - 6)...(near + 6)
            func scale(_ k: Int) -> (size: Double, loud: Double) {
                let rank = roll - Double(k), front = exp(-rank * rank * 2.4)
                // High up the reel are the high notes; on the next one a little higher.
                let loud = pow(min(1, rest.voice(min(1, max(0, 0.46 + way * rank * 0.17 + Double(place) * 0.05))) * 1.3), 1.15), calm = music * (1 - ends) * (1 - 0.85 * rests)
                return ((0.5 + 0.54 * front) * (1 - calm) + (0.58 + 0.80 * loud) * calm, loud)
            }
            var spots: [Int: (y: Double, size: Double, loud: Double)] = [:]
            func fits(_ k: Int, _ size: Double) -> Double {
                guard let row = row(k), joined > 0.001 || own else { return size }
                let most = column * 0.47 / max(0.2, row.reach * unit)
                return joined > 0 ? size * min(1, pow(most / max(size, 0.01), min(1, joined))) : size
            }
            func pitch(_ size: Double) -> Double { (1.12 * size + 0.10) * unit }
            let base = Int(roll.rounded(.down)), part = roll - Double(base), a = scale(base), b = scale(base + 1), sa = fits(base, a.size), sb = fits(base + 1, b.size)
            let apart = (pitch(sa) + pitch(sb)) / 2
            spots[base] = (-part * apart, sa, a.loud); spots[base + 1] = ((1 - part) * apart, sb, b.loud)
            for k in stride(from: base - 1, through: range.lowerBound, by: -1) { let s = scale(k), size = fits(k, s.size), was = spots[k + 1]!; spots[k] = (was.y - (pitch(was.size) + pitch(size)) / 2, size, s.loud) }
            for k in stride(from: base + 2, through: range.upperBound, by: 1) { let s = scale(k), size = fits(k, s.size), was = spots[k - 1]!; spots[k] = (was.y + (pitch(was.size) + pitch(size)) / 2, size, s.loud) }
            for (k, spot) in spots {
                guard let row = row(k) else { continue }
                let y = focus + way * spot.y, rank = roll - Double(k)
                // Out at the stage's edges.
                let edge = min(y - Double(stage.minY) + unit * 0.3, Double(stage.maxY) + unit * 0.3 - y), seen = Easing.smoothstep(edge / (unit * 0.9))
                var strength = seen * share * (0.46 + 0.54 * (exp(-rank * rank * 2.4) * (1 - music * (1 - 0.85 * rests)) + spot.loud * music * (1 - 0.85 * rests)))
                if own, k >= count { strength *= Easing.smoothstep((since - 0.1) / 1.4) }
                if own, span.isFinite, k < last { strength *= 1 - Easing.smoothstep((since - (span - 1.4) + 0.14 * Double(min(3, max(-1, last - k - 1)))) / 0.8) }
                if own, k == last { strength = seen * Easing.smoothstep((since - (span - 1.8)) / 0.7) }
                let lean = cos(min(0.62, abs(spot.y) / Double(stage.height) * 1.1)), held = own && k < count && k >= 0 && !before.isEmpty
                guard strength > 0.004 || held else { continue }
                let size = spot.size * unit
                for (letter, dx, share) in row.letters {
                    let middle = PosterPoint(x, y)
                    func reel(_ p: PosterPoint) -> PosterPoint { middle + PosterPoint((p.x * share + dx) * size, (p.y * share + 0.355) * size * lean) }
                    if held, let home = letter.home {
                        guard rest.time >= letter.free else { continue }
                        let away = StageCurve.spring(rest.time - max(rest.takes, letter.goes), 2 * .pi * 0.55)
                        pen.letter(letter, colour: letter.colour, opacity: letter.opacity * (1 - away) + strength * away) { p in let from = letter.stood(p); return from + (reel(p) - from) * away }
                    } else if own, k == last, let land = letter.land {
                        let goes = Easing.smoothstep((since - (span - 1.0)) / 0.95)
                        func at(_ p: PosterPoint) -> PosterPoint { let from = reel(p); return from + (letter.lands(p) - from) * goes }
                        pen.letter(letter, colour: land.colour, opacity: strength, at)
                        pen.letter(letter, colour: letter.colour, opacity: strength * (1 - goes) * 0.4, at)
                    } else if !held {
                        pen.letter(letter, colour: letter.colour, opacity: strength, reel)
                    }
                }
            }
        }
    }
}
