import SwiftUI
import simd

// What goes with the words in Cutout, a collage of cut paper: a word's label
// turns over on to it like a flap as it is sung. Its reading is on another
// piece, pasted over the first one's edge. The voices behind the lead are
// letters cut out of the paper itself, with nothing behind them. And in a
// break the line is cut into its letters, each on a scrap of its own, hung up
// by the top edge over the whole stage and blown about by the music.

/// The papers of the collage: the label's own, and two more as light and as
/// strong with their hues a step to either side, so that the same ink reads on all.
@MainActor
enum CutoutPapers {
    static func tones(_ label: OKLab) -> [OKLab] {
        // (A grey cover's are light blue, aqua and lilac.)
        let grey = label.chroma < 0.03, chroma = max(label.chroma, 0.075), hue = grey ? 4.3 : label.hue
        return [grey ? OKLab(l: label.l, chroma: chroma, hue: hue) : label, OKLab(l: label.l, chroma: chroma, hue: hue + 0.75), OKLab(l: label.l, chroma: chroma, hue: hue - 0.80)]
    }
    static func label(_ ink: LyricInk) -> OKLab {
        guard let tone = ink.highlight else { return SpokenTypographyView.calmLabel(LyricHighlight.fallback.tile) }
        return ink.highlightAsPicked ? tone.tile : SpokenTypographyView.calmLabel(tone.tile)
    }
}

/// A word beside its reading, which lies over the word's label by a little and a touch lower.
struct Pasted: Layout {
    /// How far the second piece reaches over the first, and how far down it is.
    var over: CGFloat, down: CGFloat
    var mirrored = false

    private func place(_ subviews: Subviews) -> (first: CGRect, second: CGRect, whole: CGSize) {
        let a = subviews[0].dimensions(in: .unspecified)
        guard subviews.count > 1 else { return (CGRect(x: 0, y: 0, width: a.width, height: a.height), .zero, CGSize(width: a.width, height: a.height)) }
        let b = subviews[1].dimensions(in: .unspecified), wide = a.width + b.width - over
        let y = a[.firstTextBaseline] + down - b[.firstTextBaseline], top = min(0, y)
        return (CGRect(x: mirrored ? wide - a.width : 0, y: -top, width: a.width, height: a.height), CGRect(x: mirrored ? 0 : wide - b.width, y: y - top, width: b.width, height: b.height),
                CGSize(width: wide, height: max(a.height, y + b.height) - top))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews.isEmpty ? .zero : place(subviews).whole }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let (first, second, _) = place(subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX + first.minX, y: bounds.minY + first.minY), anchor: .topLeading, proposal: .unspecified)
        if subviews.count > 1 { subviews[1].place(at: CGPoint(x: bounds.minX + second.minX, y: bounds.minY + second.minY), anchor: .topLeading, proposal: .unspecified) }
    }
}

/// A word's reading in Cutout. Where the word has a label, it is on a piece of
/// another paper pasted over the edge of that: down a moment after it, tilted
/// the other way, and off again with it. Where the word is plain type, so is
/// its reading, as it is before it is sung and once it has been.
struct CutoutReading: View {
    let text: String
    let face: CTFont
    let ink: LyricInkSample
    let paper: OKLab, onPaper: Color
    let start: Double, end: Double, time: Double, eligible: Double
    let visible: Double
    /// How far the paper has gone again (`RollingUnit.labelLeaving`).
    let leaving: Double
    let side: Double
    /// Whether its word has a label.
    let papered: Bool
    let still: Bool
    @Environment(\.wordsResting) private var resting

    var body: some View {
        let colour = ink.sweeps ? ink.sung : ink.rest, faint = (ink.sweeps ? ink.rest : colour).opacity(SpokenReading.waiting), size = CTFontGetSize(face)
        let said = min(1, max(0, (time - start) / max(0.12, end - start)))
        let flip = RollingUnit.labelFlip(arrival: StageCurve.settle(time - start - 0.05, 15, damping: 0.62), leaving: leaving, reduceMotion: still)
        let there = !papered ? 0 : still ? Easing.smoothstep((time - start) / 0.2) * (1 - leaving) : RollingUnit.labelFlipOpacity(flip), on = Easing.smoothstep((there - 0.25) / 0.5)
        ZStack {
            if on < 1 {
                letters(faint, colour, said).opacity(1 - on)
            }
            if on > 0 { letters(onPaper.opacity(LyricHighlight.unsweptText), onPaper, ink.sweeps ? said : 1).opacity(on) }
        }
        .font(Font(face)).lineLimit(1).fixedSize()
        .modifier(SaysWhere(first: start) {
            let line = LooseType.line(text, face), long = LooseType.set(text, face).advance
            let box = CGRect(x: -0.26, y: -line.up / size - 0.06, width: long + 0.52, height: (line.up + line.down) / size + 0.12)
            return .init(text: text, face: face, size: size, colour: colour, waiting: faint, opacity: visible, reads: true, paper: there > 0.5 ? (box, paper) : nil)
        })
        .padding(.horizontal, size * 0.26).padding(.vertical, size * 0.06)
        .background {
            if there > 0.001 {
                CutoutTile(colour: paper.colour, width: 1).modifier(LabelFlip(degrees: flip)).opacity(there * (resting?.hides == true ? 0 : 1))
            }
        }
        .rotationEffect(.degrees(still ? 0 : side * 2.4 * there))
        // The paper has the shadow, not the letters on it.
        .compositingGroup()
        .lyricShadow(papered ? 0.30 * there : 0.32, radius: papered ? 6 : 7, y: 2)
        .opacity(visible * SpokenReading.awaited(at: time, start: start, eligible: eligible))
    }

    @ViewBuilder private func letters(_ faint: Color, _ colour: Color, _ said: Double) -> some View {
        ZStack {
            if said < 1 { Text(text).foregroundStyle(faint) }
            if said >= 1 { Text(text).foregroundStyle(colour) } else if said > 0 { Text(text).foregroundStyle(colour).mask(LyricSweepMask(progress: said, rightToLeft: LyricScript.isRightToLeft(text), feather: 0.2)) }
        }
    }
}

/// The other voice in Cutout: letters cut out of the coloured paper, with
/// nothing behind them, on the free side of the collage. Each is turned over
/// into its place as it is sung, none of them quite straight.
struct CutoutAnswers: View {
    let groups: [BackingVocals.Group]
    let words: [SpokenTypography.Word]
    let time: Double
    let baseSize: CGFloat, stage: CGSize, focus: CGFloat
    let mood: TrackMood
    @SurfaceStyle private var style
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.lyricWordAccents) private var accents

    var body: some View {
        let shown = RollingAnswers.current(groups, at: time)
        Canvas { context, _ in
            for (index, group) in shown.enumerated() { draw(group, next: shown.indices.contains(index + 1) ? shown[index + 1].start : .infinity, in: context) }
        }
        .frame(width: stage.width, height: stage.height)
        .frame(maxHeight: .infinity, alignment: .top)
        .lyricShadow(0.30, radius: 7, y: 2)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func draw(_ group: BackingVocals.Group, next: Double, in context: GraphicsContext) {
        let sung = BackingVocalLayer.words([group]), papers = CutoutPapers.tones(CutoutPapers.label(ink)), calm = max(group.end + 0.6, group.start + 1.0), leaves = min(next - 0.40, calm)
        // (Quicker where another is on its way to the same place.)
        let hurried = next - 0.40 < calm, spread = hurried ? 0.14 : 0.35, turning = hurried ? 0.20 : 0.32
        guard time > group.start - 0.2, time < leaves + 1.2 else { return }
        let types = sung.map { LooseType.set($0.text, style.settings.lyricMeasureFace(size: 200, hero: true, mood: mood, text: $0.text)) }
        // The room to the right of what the lead sings meanwhile.
        let lead = words.filter { $0.source.start < group.end + 0.8 && $0.source.end > group.start - 0.6 }.map { word -> Double in
            let label = word.tile ? 2 * Double(RollingUnit.tilePadding(word.pointSize).width) : 0
            let mark: Double = accents[word.source.presentationID]?.symbol == nil ? 0 : 1
            var own = 0.0, read = 0.0
            if let face = word.face { own = (LooseType.set(word.source.text, face).advance + mark) * Double(word.pointSize) + label }
            if let reading = word.reading, let face = word.readingFace { read = (LooseType.set(reading.text, face).advance + 0.52) * Double(CTFontGetSize(face)) }
            return (own + read) * 0.54 + Double(baseSize) * 0.55
        }.max() ?? 0
        let from = max(Double(stage.width) * 0.52, Double(stage.width) * 0.34 + lead), room = Double(stage.width) * 0.985 - from, beside = room > Double(stage.width) * 0.20
        let wide = beside ? room : Double(stage.width) * 0.9, middle = beside ? from + room / 2 : Double(stage.width) / 2
        // In as few rows as let them be large.
        let widths = types.map { $0.advance + 0.05 * Double($0.letters.count) }, space = 0.34
        var size = 0.0, rows: [Range<Int>] = []
        for count in 1...max(1, min(4, widths.count)) {
            let share = PosterRows.share(widths.map { $0 + space }, count), long: [Double] = share.map { (row: Range<Int>) -> Double in
                let all: Double = widths[row].reduce(0, +)
                return all + space * Double(row.count - 1)
            }
            let longest: Double = long.max() ?? 1
            let fits = min(Double(baseSize) * 1.75, wide / max(0.5, longest), Double(stage.height) * 0.62 / (0.98 * Double(count)))
            if fits > size * 1.12 { size = fits; rows = share }
        }
        let centre = beside ? Double(focus) - Double(baseSize) * 0.45 : Double(focus) + Double(baseSize) * 1.9
        var order = 0
        let many = types.reduce(0) { $0 + $1.letters.count }
        for (line, row) in rows.enumerated() {
            var x = middle - (widths[row].reduce(0, +) + space * Double(row.count - 1)) * size / 2
            let base = centre + (Double(line) - Double(rows.count - 1) / 2) * size * 0.98 + size * 0.34
            for index in row {
                let word = sung[index], paper = papers[(group.id + index) % papers.count].colour
                for (n, letter) in types[index].letters.enumerated() {
                    defer { order += 1 }
                    let share = Double(n) / Double(max(1, types[index].letters.count)), at = word.start - 0.04 + share * min(0.45, word.end - word.start) * 0.8
                    let up = reduceMotion ? Easing.smoothstep((time - at) / 0.2) : StageCurve.settle(time - at, 15, damping: 0.6), gone = Easing.smoothstep((time - leaves - spread * Double(order) / Double(max(1, many))) / turning)
                    guard up > 0.002, gone < 1 else { continue }
                    let turn = reduceMotion ? 1 : max(0.02, sin(min(1.12, up) * .pi / 2)) * cos(gone * .pi / 2)
                    func rnd(_ k: Int) -> Double { LivelyAction.rnd(group.id * 17 + index * 5 + 3, n + 1, k) - 0.5 }
                    let grown = size * (1 + rnd(1) * 0.28), lean = rnd(2) * 19 * .pi / 180, box = PosterType.inked([{ var l = letter; l.x = 0; return l }()])
                    let hub = PosterPoint(box.midX, -0.34), centre = PosterPoint(x + (letter.x + 0.05 * Double(n) + hub.x) * size, base + (hub.y + rnd(3) * 0.20) * size)
                    var path = Path()
                    for contour in letter.outline {
                        path.addLines(contour.map { p in
                            let q = (p - hub) * grown, flat = PosterPoint(q.x, q.y * turn)
                            return CGPoint(x: centre.x + flat.x * cos(lean) - flat.y * sin(lean), y: centre.y + flat.x * sin(lean) + flat.y * cos(lean))
                        })
                        path.closeSubpath()
                    }
                    var c = context
                    c.opacity = reduceMotion ? up * (1 - gone) : Easing.smoothstep(up / 0.12) * (1 - Easing.smoothstep((gone - 0.7) / 0.3))
                    c.fill(path, with: .color(paper))
                }
                x += (widths[index] + space) * size
            }
        }
    }
}

/// A break in Cutout: the line is cut up into its letters, the last word's
/// label along with it, and hung over the stage in rows, every letter on a
/// scrap of paper held by its top edge. The music blows them about: each lifts
/// as its part of it is strong, the low notes on the left and the high on the
/// right. Every few bars they turn over, one after another from the left, and
/// come down in other places and other papers, in the end as the next line's
/// letters; and before the singing they are turned away until only the first
/// word's are left.
@MainActor
enum CutoutRest {
    /// A scrap in its place: the middle of its top edge, its size in points, how far it is tilted.
    struct Scrap { var top: PosterPoint, wide: Double, high: Double, type: Double, tilt: Double, slot: Double }

    nonisolated static let stand = 7.0, most = 34
    /// A scrap's height and the space about it, in ems of its letter, and where in it the baseline is.
    nonisolated static let height = 1.18, gap = 0.10, baseline = 0.86

    nonisolated static func settings(_ span: Double) -> [Double] {
        guard span.isFinite else { return (0..<200).map { Double($0) * stand } }
        let count = max(span > 5.0 ? 2 : 1, Int(((span - 1.5) / stand).rounded()))
        return (0..<count).map { Double($0) * (span - 1.5) / Double(count) }
    }

    /// The letters that are hung: whole words from the end of the line before, or from the start of the next.
    static func hung(_ letters: [RestLetter], last: Bool) -> [Int] {
        let kept = letters.indices.filter { letters[$0].hangs }
        guard kept.count > most else { return kept }
        let order = last ? kept.reversed() : kept, words = order.map { letters[$0].word }
        var cut = most
        while cut < order.count, cut > most / 2, words[cut] == words[cut - 1] { cut -= 1 }
        return order.prefix(cut).sorted()
    }

    /// The scraps in rows over `room`, `more` rows than would be the largest.
    static func wall(_ letters: [RestLetter], _ kept: [Int], in room: CGRect, more: Int, seed: Int, mirrored: Bool = false) -> [Scrap] {
        func wide(_ i: Int) -> Double { max(0.50, letters[i].ink.width + 0.30) * (letters[i].reads ? 0.74 : 1) }
        func tall(_ i: Int) -> Double { letters[i].reads ? 0.74 : 1 }
        let widths = kept.map { wide($0) + gap }
        // (A new word starts after a little more air.)
        let starts = kept.indices.map { $0 > 0 && letters[kept[$0]].word != letters[kept[$0 - 1]].word }
        var best: (size: Double, rows: [Range<Int>]) = (0, [])
        func long(_ row: Range<Int>) -> Double {
            let words = row.dropFirst().filter { starts[$0] }.count
            return widths[row].reduce(0, +) + 0.26 * Double(words)
        }
        func set(_ count: Int) -> (size: Double, rows: [Range<Int>]) {
            // Between words where there are enough of them, or a long one is cut.
            let words = kept.indices.filter { $0 == 0 || starts[$0] } + [kept.count], whole = words.count - 1 >= count
            let rows = !whole ? PosterRows.share(widths, count) : PosterRows.share(zip(words, words.dropFirst()).map { widths[$0..<$1].reduce(0, +) + 0.26 }, count).map { words[$0.lowerBound]..<words[$0.upperBound] }
            let longest: Double = rows.map(long).max() ?? 1, deep: Double = Double(rows.count) * (height + gap * 1.4)
            return (min(Double(room.width) / longest, Double(room.height) / deep, Double(room.height) * 0.42), rows)
        }
        var number = 1
        for count in 1...max(1, min(6, kept.count)) { let one = set(count); if one.size > best.size * 1.02 { best = one; number = count } }
        if more != 0, kept.count > 5 { let other = set(max(1, min(kept.count / 2, number + more))); if other.size > best.size * 0.80 { best = other } }
        var result: [Scrap] = []
        func place(_ x: Double, _ line: Int) -> Double { let at = (x - Double(room.minX)) / Double(room.width) * 0.8 + 0.24 * Double(line); return 1 - abs(1 - at.truncatingRemainder(dividingBy: 2)) }
        let size = best.size, high = Double(best.rows.count) * (height + gap * 1.4) * size
        for (line, row) in best.rows.enumerated() {
            var x = Double(room.midX) - long(row) * size / 2
            for k in row {
                if k > row.lowerBound, starts[k] { x += 0.26 * size }
                func rnd(_ n: Int) -> Double { LivelyAction.rnd(seed, k + 1, n) - 0.5 }
                let own: Double = widths[k] * size, tall: Double = tall(kept[k]), middle: Double = x + own / 2
                let down: Double = Double(line) * (height + gap * 1.4) + 0.05 + rnd(2) * 0.10, top: Double = Double(room.midY) - high / 2 + down * size + (1 - tall) * height * size * 0.5
                // (Every row a step further up the scale: they do not all lift at one beat.)
                let slot: Double = place(middle, line), deep: Double = height * size * tall * (1 + rnd(1) * 0.06)
                result.append(Scrap(top: PosterPoint(middle, top), wide: own - gap * size, high: deep, type: size * tall * 0.98, tilt: rnd(3) * 5.2, slot: slot))
                x += own
            }
            guard mirrored else { continue }
            // Written from the right: the words change sides, each as it is written.
            var from = row.lowerBound
            while from < row.upperBound {
                var to = from + 1; while to < row.upperBound, !starts[to] { to += 1 }
                let middle = (result[from].top.x + result[to - 1].top.x) / 2, shift = 2 * (Double(room.midX) - middle)
                for k in from..<to { result[k].top.x += shift; result[k].slot = place(result[k].top.x, line) }
                from = to
            }
        }
        return result
    }
    private struct Key: Hashable { let text: String, count: Int, last: Bool, more: Int, seed: Int, room: CGRect, mirrored: Bool }
    private static var known: [Key: (kept: [Int], scraps: [Scrap])] = [:]
    private static func setting(_ letters: [RestLetter], last: Bool, more: Int, seed: Int, room: CGRect, mirrored: Bool) -> (kept: [Int], scraps: [Scrap]) {
        let key = Key(text: letters.map(\.glyph.text).joined(), count: letters.count, last: last, more: more, seed: seed, room: room, mirrored: mirrored)
        if let one = known[key] { return one }
        if known.count > 40 { known.removeAll(keepingCapacity: true) }
        let kept = hung(letters, last: last), made = (kept, wall(letters, kept, in: room, more: more, seed: seed, mirrored: mirrored))
        known[key] = made
        return made
    }

    /// How far a scrap is blown up from the wall, in radians, by its part of the music.
    nonisolated static func lift(_ loud: Double, _ time: Double, _ slot: Double) -> Double {
        0.05 + 0.86 * pow(min(1, loud * 1.1), 1.35) + 0.05 * sin(time * 1.3 - slot * 5)
    }

    static func draw(_ letters: RestLetters, with pen: inout RestPen) {
        let rest = pen.rest, span = rest.span, since = rest.since, stage = CGRect(origin: .zero, size: rest.room.stage)
        let room = stage.insetBy(dx: -rest.room.reach.width * 0.25, dy: stage.height * 0.03), times = settings(span), now = times.lastIndex { $0 <= since } ?? 0
        let turn = letters.before.isEmpty ? 0 : letters.after.isEmpty ? Int.max : max(1, (times.count + 1) / 2)
        func line(_ k: Int) -> [RestLetter] { k >= turn ? letters.after : letters.before }
        func set(_ k: Int) -> (kept: [Int], scraps: [Scrap]) { setting(line(k), last: k < turn, more: [0, 1, 0, -1, 2][k % 5], seed: Int(rest.takes * 10) &+ k &* 7, room: room, mirrored: (rest.before ?? rest.after)?.rightToLeft == true) }
        let papers = CutoutPapers.tones(CutoutPapers.label(pen.ink)), inkOn = pen.ink.tileText
        func paper(_ letter: RestLetter, _ k: Int) -> OKLab { papers[(letter.word + k * 2) % papers.count] }
        let here = set(now), current = line(now), before = now > 0 ? set(now - 1) : nil, ending = span.isFinite ? min(2.6, span * 0.45) : 0, count = max(here.kept.count, before?.kept.count ?? 0)
        let lands: Double = span.isFinite ? ScatteredRest.eased((since - (span - min(1.0, ending * 0.5))) / (min(1.0, ending * 0.5) - 0.05)) : 0
        for n in 0..<count {
            let scrap = here.scraps.indices.contains(n) ? here.scraps[n] : nil, old = before.flatMap { $0.scraps.indices.contains(n) ? $0.scraps[n] : nil }
            let letter = scrap.map { _ in current[here.kept[n]] }, was = old.map { _ in line(now - 1)[before!.kept[n]] }
            // Turning over: from the left, away with the old side and down with the new.
            let share = min(1, max(0, ((scrap ?? old)!.top.x - Double(room.minX)) / Double(room.width))), over = now == 0 ? 1 : Easing.smoothstep((since - times[now] - 0.9 * share) / 0.72), away = now == 0 ? 1 : over
            let showsNew = over >= 0.5 || now == 0
            guard let side = showsNew ? letter : was, let place = showsNew ? scrap : old else { continue }
            let from = old ?? scrap!, to = scrap ?? old!
            func mid(_ a: Double, _ b: Double) -> Double { a + (b - a) * away }
            let spot = Scrap(top: from.top + (to.top - from.top) * away, wide: mid(from.wide, to.wide), high: mid(from.high, to.high), type: place.type, tilt: mid(from.tilt, to.tilt), slot: place.slot)
            // The flap is edge on half way over.
            var turned = cos(over * .pi), lift = lift(rest.voice(spot.slot), rest.time, spot.slot) * rest.comes, colour = paper(side, showsNew ? now : now - 1), whole = 1.0
            turned = now == 0 ? 1 : abs(turned)
            if letters.before.isEmpty, now == 0 { turned = StageCurve.settle(since - 0.9 * share, 9, damping: 0.7); whole = Easing.smoothstep((since - 0.9 * share) / 0.1) }
            var landing: (map: WordMap, size: Double, colour: Color, pose: LetterEntrance.Pose?)?
            if span.isFinite {
                if let land = side.land, now >= turn { landing = land } else {
                    let out = Easing.smoothstep((since - (span - ending) - Double(count - 1 - n) / Double(max(1, count)) * ending * 0.44) / (ending * 0.20))
                    turned *= cos(out * .pi / 2); whole *= 1 - Easing.smoothstep((out - 0.75) / 0.25)
                }
            }
            guard whole > 0.004, abs(turned) > 0.012 else { continue }
            if let land = landing {
                lift *= 1 - lands
                scrapped(side, spot, lift: lift, turned: turned * cos(min(1, lands / 0.5) * .pi / 2), colour: colour, ink: inkOn, opacity: whole, printed: 1 - Easing.smoothstep(lands / 0.12), with: &pen)
                // Off its paper as that is turned away, to where it will be sung.
                let start = middle(of: side, in: spot), shows = Easing.smoothstep(lands / 0.12)
                pen.letter(side, colour: land.colour, opacity: shows * whole) { p in let from = start + (p - side.middle) * spot.type; return from + (side.lands(p) - from) * lands }
                continue
            }
            if now == 0, let home = side.home {
                // Cut out of the line: with its share of the label, if its word has one.
                guard rest.time >= side.free else { continue }
                let gone = StageCurve.spring(rest.time - max(rest.takes, side.goes) - 0.02 * Double(n), 2 * .pi * 0.60)
                let cover = side.paper == nil ? Easing.smoothstep((gone - 0.30) / 0.45) : 1
                pulled(side, home, to: spot, gone, lift: lift * gone, cover: cover, colour: side.paper == nil ? colour : side.paperTone(colour, gone), ink: inkOn, with: &pen)
                continue
            }
            if now == 0 { colour = paper(side, 0) }
            scrapped(side, spot, lift: lift, turned: turned, colour: colour, ink: inkOn, opacity: whole, with: &pen)
        }
        // What there is no scrap for goes out where it stood.
        if now == 0 {
            let kept = Set(here.kept)
            for (i, letter) in current.enumerated() where !kept.contains(i) && letter.home != nil && rest.time >= letter.free {
                pen.letter(letter, colour: letter.stoodIn(inkOn), opacity: letter.opacity * (1 - Easing.smoothstep((rest.time - max(rest.takes, letter.goes)) / 0.3))) { letter.stood($0) }
            }
        }
        // A break too short for the next line's letters: its first word comes up where it will be sung.
        if now < turn, span.isFinite {
            for (i, letter) in letters.after.enumerated() {
                guard let land = letter.land else { continue }
                let come = StageCurve.spring(since - (span - min(0.95, span * 0.4)) - 0.03 * Double(min(i, 8)), 2 * .pi * 1.3), at = letter.lands(letter.middle)
                pen.letter(letter, colour: land.colour, opacity: min(1, come * 2)) { at + (letter.lands($0) - at) * come }
            }
        }
    }

    /// A letter as it stood, on its share of the label if its word had one.
    static func flat(_ letter: RestLetter, with pen: inout RestPen) {
        guard let home = letter.home else { return }
        pulled(letter, home, to: Scrap(top: .zero, wide: 1, high: 1, type: 1, tilt: 0, slot: 0), 0, lift: 0, cover: letter.paper == nil ? 0 : 1, colour: letter.tone ?? .white, ink: pen.ink.tileText, with: &pen)
    }

    /// Where a letter's middle is on its scrap, lying flat.
    private static func middle(of letter: RestLetter, in spot: Scrap) -> PosterPoint {
        spot.top + PosterPoint(0, spot.high * baseline / height + letter.middle.y * spot.type)
    }

    /// The scrap's own plane on the stage: `across` from its middle and `down` from its top edge, in points, held there and lifted by `lift`.
    private static func plane(_ spot: Scrap, lift: Double, turned: Double) -> (PosterPoint) -> PosterPoint {
        let far = spot.high * 4.2, tilt = spot.tilt * .pi / 180
        return { p in
            // Turned about its own middle, blown up about its top edge.
            let y = spot.high / 2 + (p.y - spot.high / 2) * turned, down = y * cos(lift), near = far / (far - y * sin(lift))
            let q = PosterPoint(p.x * near, down * (1 + (near - 1) * 0.35))
            return spot.top + PosterPoint(q.x * cos(tilt) - q.y * sin(tilt), q.x * sin(tilt) + q.y * cos(tilt))
        }
    }

    private static func quad(_ wide: Double, _ high: Double, _ map: (PosterPoint) -> PosterPoint) -> Path {
        var path = Path()
        path.addLines([PosterPoint(-wide / 2, 0), PosterPoint(wide / 2, 0), PosterPoint(wide / 2, high), PosterPoint(-wide / 2, high)].map { let p = map($0); return CGPoint(x: p.x, y: p.y) })
        path.closeSubpath()
        return path
    }

    private static func scrapped(_ letter: RestLetter, _ spot: Scrap, lift: Double, turned: Double, colour: OKLab, ink: Color, opacity: Double, printed: Double = 1, with pen: inout RestPen) {
        guard abs(turned) > 0.012, opacity > 0.004 else { return }
        let map = plane(spot, lift: lift, turned: turned)
        // Its shadow on the wall, further off the higher it is blown.
        let shade = plane(spot, lift: lift * 0.35, turned: turned), off = PosterPoint(spot.high * (0.015 + 0.05 * sin(lift)), spot.high * (0.03 + 0.13 * sin(lift)))
        pen.fill(quad(spot.wide, spot.high) { shade($0) + off }, pen.ink.shadow, 0.20 * opacity * abs(turned))
        // Less light falls on it as it leans out over itself.
        let lit = OKLab(l: colour.l * (1 - 0.20 * sin(lift) - 0.10 * (1 - abs(turned))), a: colour.a, b: colour.b)
        pen.fill(quad(spot.wide, spot.high, map), lit.colour, opacity)
        let base = spot.high * baseline / height
        pen.letter(letter, colour: ink, opacity: opacity * printed) { map(PosterPoint(($0.x - letter.middle.x) * spot.type, base + $0.y * spot.type)) }
    }

    /// The same on its way from where the letter stood.
    private static func pulled(_ letter: RestLetter, _ home: WordMap, to spot: Scrap, _ away: Double, lift: Double, cover: Double, colour: OKLab, ink: Color, with pen: inout RestPen) {
        let map = plane(spot, lift: lift, turned: 1), base = spot.high * baseline / height
        func go(_ from: PosterPoint, _ to: PosterPoint) -> PosterPoint { from + (to - from) * away }
        let own = letter.paper ?? CGRect(x: letter.middle.x - 0.3, y: -0.9, width: 0.6, height: 1.2)
        // The corners of its share of the label, as that lay, and of its scrap.
        let corners: [(PosterPoint, PosterPoint)] = [(PosterPoint(own.minX, own.minY), PosterPoint(-spot.wide / 2, 0)), (PosterPoint(own.maxX, own.minY), PosterPoint(spot.wide / 2, 0)),
                                                     (PosterPoint(own.maxX, own.maxY), PosterPoint(spot.wide / 2, spot.high)), (PosterPoint(own.minX, own.maxY), PosterPoint(-spot.wide / 2, spot.high))]
        if cover > 0.004 {
            var path = Path()
            path.addLines(corners.map { let p = go(home(letter.onPaper($0.0)), map($0.1)); return CGPoint(x: p.x, y: p.y) })
            path.closeSubpath()
            pen.fill(path, colour.colour, cover * (letter.paper == nil ? 1 : letter.opacity + (1 - letter.opacity) * away))
        }
        func at(_ p: PosterPoint) -> PosterPoint { go(letter.stood(p), map(PosterPoint((p.x - letter.middle.x) * spot.type, base + p.y * spot.type))) }
        let strength = letter.opacity + (1 - letter.opacity) * away
        if cover < 1 { pen.letter(letter, colour: letter.stoodIn(ink), opacity: strength * (1 - cover), at) }
        if cover > 0 { pen.letter(letter, colour: ink, opacity: strength * cover, at) }
    }
}
