import SwiftUI

// Mosaic: one of the stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift and StageType.swift.
//
// Every word is a tile, and the tiles always make one clean rectangle. A new
// one is let in where it belongs and the others slide and resize to make
// room, as widgets do when one is dropped among them. The tile being sung
// fills with the song's colour as far as the voice has got, then goes back
// to dark glass. A line that ends on a long word gives it a tall tile down
// one side. (The owner, 24 Dec 2026, of the block of plain type before it:
// it "kinda looks bad when i actually tried it"; with their "Cutout ·
// Highlight" each word of that solid block had a tile behind it.)

/// Which words share a row.
struct MosaicPlan: Equatable {
    var rows: [Range<Int>]
    /// The last row is one word's, and may stand taller than the others.
    var closes = false

    /// A tile's width against its height for a word `advance` ems wide.
    static func aspect(_ advance: CGFloat) -> CGFloat { advance * type + 0.56 }
    /// The type's size against its tile's height.
    static let type: CGFloat = 0.6

    /// Rows as even as they come, for a block `shape` times as wide as high;
    /// `closes`: the last word has a row to itself.
    static func make(_ aspects: [CGFloat], closes: Bool, shape: CGFloat) -> MosaicPlan {
        let closes = closes && aspects.count >= 3, count = closes ? aspects.count - 1 : aspects.count
        guard count > 0 else { return MosaicPlan(rows: []) }
        let shape = closes ? shape * 1.7 : shape
        var best: (score: CGFloat, rows: [Range<Int>]) = (.infinity, [0..<count])
        for number in 1...min(5, count) {
            // Even by width: each row ends nearest its share of the whole.
            let whole = aspects[..<count].reduce(0, +)
            var rows: [Range<Int>] = [], from = 0, run: CGFloat = 0
            for index in 0..<count {
                run += aspects[index]
                let left = number - rows.count - 1
                let after = index + 1 < count ? aspects[index + 1] / 2 : 0
                if left > 0, count - index - 1 >= left, run + after >= whole * CGFloat(rows.count + 1) / CGFloat(number) || count - index - 1 == left {
                    rows.append(from..<index + 1); from = index + 1
                }
            }
            rows.append(from..<count)
            let heights = rows.map { 1 / aspects[$0].reduce(0, +) }, all = heights.reduce(0, +)
            let uneven = (heights.max()! / heights.min()!) - 1
            let score = abs(log(1 / all / shape)) + 0.16 * max(0, uneven - 1)
            if score < best.score { best = (score, rows) }
        }
        return MosaicPlan(rows: best.rows + (closes ? [count..<count + 1] : []), closes: closes)
    }

    /// Every tile there is with the first `count` words, about the middle of
    /// the stage: rows as wide as the block, whatever is in them.
    func frames(_ count: Int, aspects: [CGFloat], width: CGFloat, height: CGFloat, gap: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let there = rows.map { $0.clamped(to: 0..<count) }.filter { !$0.isEmpty }
        var wide = width
        // No row taller than this, however few its words.
        func high(_ k: Int) -> CGFloat {
            let row = there[k], own = closes && k == rows.count - 1
            return min(height * (own ? 0.46 : there.count == 1 ? 0.42 : 0.32), (wide - gap * CGFloat(row.count - 1)) / aspects[row].reduce(0, +))
        }
        // Too few words for the whole width: the block is as wide as the
        // widest row is at its tallest.
        let most = there.indices.map { k -> CGFloat in high(k) * aspects[there[k]].reduce(0, +) + gap * CGFloat(there[k].count - 1) }.max()!
        wide = min(wide, most)
        let block = there.indices.reduce(0) { $0 + high($1) } + gap * CGFloat(there.count - 1), fit = min(1, height / block)
        var result = [CGRect](repeating: .zero, count: count), top = -block * fit / 2
        for (k, row) in there.enumerated() {
            let h = high(k), sum = aspects[row].reduce(0, +), room = wide - gap * CGFloat(row.count - 1)
            var x = -wide / 2
            for index in row {
                let w = room * aspects[index] / sum
                result[index] = CGRect(x: x, y: top, width: w, height: h * fit); x += w + gap
            }
            top += (h + gap) * fit
        }
        return result
    }
}

extension StageMotion {
    /// Tiles making room, and a new one let in.
    static let mosaicPace = 11.0, mosaicDamping = 0.78
    static let mosaicLead = 0.12
}

extension StageLyricView {
    /// Mosaic's entry point, called by the dispatcher (`StageLyricView.layout`).
    func mosaicBody(runs: [StageRun], shown: [StageRun]) -> some View { mosaic(runs, shown: shown) }

    /// The shared dissolve between steps: the tiles stand where they are.
    static let mosaicOwnsReduceMotion = false

    private func mosaic(_ runs: [StageRun], shown: [StageRun]) -> some View {
        let identity = LyricFontIdentity(settings: settings), mode = wordByWord(runs)
        let reads = runs.contains { Self.reading(of: $0, in: readings) != nil }
        let boxes = runs.map { box($0, face: identity) }
        // A held word has a wider tile, so a larger share of its row.
        let aspects = zip(runs, boxes).map { run, box in MosaicPlan.aspect(box.advance / 100) * (run.end - run.start > 0.9 ? 1.15 : 1) }
        let width = min(unit * 14.5, stageSize.width * 0.9), height = min(unit * 8.4, stageSize.height * 0.84), gap = unit * 0.13
        let ends = zip(runs, boxes).map { $1.advance }.last.map { $0 > 190 } ?? false
        let plan = MosaicPlan.make(aspects, closes: ends && (seed % 3 != 1 || (runs.last.map { $0.end - $0.start } ?? 0) > 0.9), shape: width / height)
        let backwards = runs.first.map { LyricScript.isRightToLeft($0.text) } ?? false
        let whole = !mode.reveals && !StagePhrases.looksLineTimed(runs)
        // When each tile is let in: with its word, or, waiting for it, just
        // after the word before.
        let comes: [Double] = runs.indices.map { index in
            guard !whole else { return (runs.first?.start ?? 0) - StageMotion.mosaicLead }
            let own = runs[index].start - StageMotion.mosaicLead
            guard mode.previews, index > 0 else { return own }
            return min(own, max(runs[index - 1].start + 0.1, runs[index].start - settings.nextWordPreviewLead))
        }
        let there = reduceMotion ? (whole ? runs.count : min(runs.count, shown.count + (mode.previews ? 1 : 0))) : comes.prefix { time >= $0 }.count
        let steps = (0...max(0, there)).map { plan.frames($0, aspects: aspects, width: width, height: height, gap: gap) }
        let leaves = reduceMotion ? exitStart : max(exitStart - 0.3, min(exitStart, (runs.last?.end ?? exitStart) - 0.05))
        return ZStack {
            ForEach(0..<there, id: \.self) { index in
                let place: CGRect = reduceMotion || whole ? steps[there][index] : Self.mosaicPlace(index, steps: steps, comes: comes, at: time)
                let since: Double = time - comes[index]
                let grown: Double = reduceMotion ? 1 : StageCurve.settle(since, StageMotion.mosaicPace, damping: 0.7)
                let leave: Double = Easing.smoothstep((time - leaves - Double(there - 1 - index) * 0.025) / 0.3)
                let held: Double = reduceMotion ? 0 : StageCurve.hold(runs[index], at: time)
                let shrink: Double = reduceMotion ? 1 : 1 - 0.18 * leave
                let scale: Double = (0.55 + 0.45 * grown) * (1 + 0.035 * held) * shrink
                let seen: Double = reduceMotion ? 1 : Easing.smoothstep(since / 0.16)
                let x: CGFloat = backwards ? -place.midX : place.midX
                let y: CGFloat = place.midY + (reduceMotion ? 0 : unit * 0.5 * CGFloat(leave))
                mosaicTile(runs[index], index: index, runs: runs, mode: mode, size: place.size, advance: boxes[index].advance / 100, reads: reads)
                    .scaleEffect(CGFloat(scale))
                    .opacity(seen * (1 - leave))
                    .offset(x: x, y: y)
                    .zIndex(held > 0 ? 1 : 0)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
    }

    /// Where tile `index` is as the ones after it are let in: `steps[k]`, the
    /// tiles with `k` words.
    static func mosaicPlace(_ index: Int, steps: [[CGRect]], comes: [Double], at time: Double) -> CGRect {
        var place = steps[index + 1][index]
        for k in steps.indices where k > index + 1 {
            let e = CGFloat(StageCurve.settle(time - comes[k - 1], StageMotion.mosaicPace, damping: StageMotion.mosaicDamping))
            let a = steps[k - 1][index], b = steps[k][index]
            place.origin.x += (b.minX - a.minX) * e; place.origin.y += (b.minY - a.minY) * e
            place.size.width += (b.width - a.width) * e; place.size.height += (b.height - a.height) * e
        }
        place.size.width = max(8, place.width); place.size.height = max(8, place.height)
        return place
    }

    private func mosaicTile(_ run: StageRun, index: Int, runs: [StageRun], mode: WordByWord, size: CGSize, advance: CGFloat, reads: Bool) -> some View {
        // As large as the tile lets it be; set in steps and drawn a little
        // smaller, never enlarged, so always sharp while tiles resize.
        let type = max(4, min(size.height * (reads ? 0.44 : MosaicPlan.type), (size.width - size.height * 0.3) / max(0.2, advance), size.width * 0.8))
        let set = pow(1.12, (log(type) / log(1.12)).rounded(.up))
        let shown = wordShown(index, of: runs, mode: mode, waiting: 0.5, size: set)
        let sample = sample(run, of: runs.count)
        let next = index + 1 < runs.count ? runs[index + 1].start : exitStart
        let swept: Double = StageCurve.sung(run, at: time)
        // The colour goes once the next word has it.
        let lit: Double = time < run.start ? 0 : 1 - Easing.smoothstep((time - max(next, run.end - 0.1)) / 0.3)
        // The tile is lit in a moment, from the side the word starts at.
        let filled = CGFloat(reduceMotion ? (time >= run.start ? 1 : 0) : StageCurve.spring(time - run.start + 0.03, 22))
        let backwards = LyricScript.isRightToLeft(run.text)
        let shape = RoundedRectangle(cornerRadius: min(unit * 0.34, size.height * 0.24), style: .continuous)
        let quiet: Double = time < run.start ? 0.62 : 1
        func face(_ colour: Color, sung: Bool) -> some View {
            VStack(spacing: Self.readingGap(set)) {
                ZStack {
                    waitingText(run, colour, waiting: sung ? 0.42 : shown.waiting, size: set).opacity(sung && sample.sweeps && swept < 1 ? 0.5 : 1).livelyLetters(particles: !sung)
                    if sung, sample.sweeps, swept > 0, swept < 1 {
                        waitingText(run, colour, waiting: 1, size: set).livelyLetters(particles: false, sweep: swept)
                            .stageSweep(swept, text: run.text, moving: true, size: set)
                    }
                }
                    .font(font(set, hero: true, id: run.id)).lineLimit(1).fixedSize()
                if let text = Self.reading(of: run, in: readings) {
                    Text(text).font(readingFont(set, id: run.id, ratio: Self.stageReadingRatio)).foregroundStyle(colour.opacity(0.85 * shown.reading))
                        .lineLimit(1).fixedSize()
                }
            }
            .wordAction(accent(run), start: run.start, end: run.end, time: time, size: set, glow: sample.glow)
            .environment(\.lyricActionOnCard, true)
            .environment(\.lyricVoice, LetterVoice.make(.press, text: run.text, start: run.start, end: run.end, at: time, size: set * 0.8,
                                                        seed: UInt64(abs(seed &+ run.id)), still: reduceMotion || moves(run)))
            .stageEntrance(shown)
            .scaleEffect(type / set)
            .frame(width: size.width, height: size.height)
        }
        return ZStack {
            // Dark glass under light words, and light under dark ones.
            shape.fill(ink.shadow.opacity((index + seed).isMultiple(of: 2) ? 0.42 : 0.32))
            face(sample.sweeps && time >= run.start ? sample.sung : sample.rest, sung: false)
            if lit > 0.004, filled > 0 {
                ZStack {
                    ink.tileColour
                    face(ink.tileText, sung: true)
                }
                .frame(width: size.width, height: size.height)
                .mask(alignment: backwards ? .trailing : .leading) { Rectangle().frame(width: size.width * filled) }
                .opacity(lit)
            }
            shape.strokeBorder(.white.opacity(0.1), lineWidth: max(0.5, unit * 0.012))
        }
        .frame(width: size.width, height: size.height)
        .clipShape(moves(run) ? AnyShape(Rectangle().inset(by: -unit * 4)) : AnyShape(shape))
        .shadow(color: .black.opacity(0.22), radius: unit * 0.14, y: unit * 0.06)
        .opacity(quiet)
    }
}
