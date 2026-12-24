import SwiftUI

// Mosaic: one of the six stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift and StageType.swift.
//
// The whole line set as one solid block: two to five rows, each as wide as
// the block, so a row of few words is set large, and a held word gets a row
// to itself where it can. Each word comes up into its row from under it,
// letter behind letter (every third row's come in from the side); a held
// word stands taller and pushes the rows apart. The camera starts close on
// the first word and draws back as the block builds; the rows leave to
// either side. (The owner, 24 Dec 2026; until then a collage of tiles, stars
// and colour bars, which had "an overly ai look".)

/// The block's rows, worked out once for a line.
struct MosaicBlock: Equatable {
    struct Row: Equatable {
        var runs: Range<Int>
        /// The type size, and each word's middle from the block's left edge.
        var size: CGFloat
        var middles: [CGFloat]
        /// The row's ink over and under its baseline, its readings included.
        var up: CGFloat, down: CGFloat
        var height: CGFloat { up + down }
    }
    var width: CGFloat
    var rows: [Row]
    var gap: CGFloat
    static let most = 5

    /// The space between two words, in ems.
    static let space: CGFloat = 0.2

    /// `held`: how long each word is sung; `room` the tallest the block may be.
    static func make(_ boxes: [StageTypeBox], held: [Double], little: [Bool], readings: Bool, width: CGFloat, room: CGFloat,
                     tallest: CGFloat, gap: CGFloat) -> MosaicBlock {
        let count = boxes.count
        guard count > 0 else { return MosaicBlock(width: width, rows: [], gap: gap) }
        func row(_ runs: Range<Int>) -> Row {
            var pen: CGFloat = 0, left = CGFloat.infinity, right = -CGFloat.infinity, up: CGFloat = 1, down: CGFloat = 0
            var middles: [CGFloat] = []
            for index in runs {
                let box = boxes[index]
                left = min(left, pen + box.left); right = max(right, pen + box.right)
                up = max(up, box.up); down = max(down, box.down)
                middles.append(pen + box.advance / 2)
                pen += box.advance + space * 100
            }
            let size = width / max(1, right - left) * 100
            if readings { down = max(down, boxes[runs].map(\.descent).max() ?? 0) }
            return Row(runs: runs, size: size, middles: middles.map { ($0 - left) / 100 * size }, up: up / 100 * size,
                       down: down / 100 * size + (readings ? StageLyricView.stageReadingSlot(size) : 0))
        }
        var best: (score: Double, rows: [Row])?
        func weigh(_ cuts: [Int]) {
            let edges = [0] + cuts + [count]
            let rows = zip(edges, edges.dropFirst()).map { row($0..<$1) }
            let tall = rows.map(\.height).reduce(0, +) + gap * CGFloat(rows.count - 1)
            var score: Double = max(0, Double(tall / room) - 1) * 40 + max(0, 0.55 - Double(tall / room)) * 10
            if let top = rows.map(\.height).max(), top > tallest { score += 14 * Double(top / tallest - 1) + 1 }
            // A held word's row is a tall one; no row ends on a small word.
            score -= 5 * rows.reduce(0.0) { $0 + Double($1.height / tall) * min(1.6, held[$1.runs].max() ?? 0) }
            // Rows of like sizes: no line of small print under two giant words.
            let sizes = rows.map(\.size)
            score += 4 * max(0, Double(sizes.max()! / sizes.min()!) - 2.4)
            for row in rows.dropLast() where little[row.runs.upperBound - 1] { score += 0.7 }
            if best.map({ score < $0.score }) ?? true { best = (score, rows) }
        }
        weigh([])
        if count <= 22 {
            func cut(_ cuts: [Int], from: Int) {
                guard cuts.count < most - 1, from < count else { return }
                for next in from..<count { weigh(cuts + [next]); cut(cuts + [next], from: next + 1) }
            }
            cut([], from: 1)
        } else {
            // A very long line: rows of about the same length.
            let whole = boxes.map(\.advance).reduce(0, +)
            for rows in 2...most {
                var cuts: [Int] = [], pen: CGFloat = 0
                for index in 0..<count - 1 {
                    pen += boxes[index].advance
                    if cuts.count < rows - 1, pen >= whole * CGFloat(cuts.count + 1) / CGFloat(rows) { cuts.append(index + 1) }
                }
                weigh(cuts)
            }
        }
        var rows = best!.rows
        let tall = rows.map(\.height).reduce(0, +) + gap * CGFloat(rows.count - 1), top = rows.map(\.height).max()!
        let fit = min(1, room / tall, tallest / top)
        for index in rows.indices {
            rows[index].size *= fit; rows[index].up *= fit; rows[index].down *= fit
            rows[index].middles = rows[index].middles.map { $0 * fit }
        }
        return MosaicBlock(width: width * fit, rows: rows, gap: gap * fit)
    }

    private struct Key: Hashable { let words: [String]; let held: [Int]; let face: LyricFontIdentity; let seed: Int; let sizes: [Int]; let readings: Bool }
    @MainActor private static var known: [Key: MosaicBlock] = [:]
    @MainActor static func kept(_ runs: [StageRun], face: LyricFontIdentity, seed: Int, sizes: [CGFloat], readings: Bool, make: () -> MosaicBlock) -> MosaicBlock {
        let key = Key(words: runs.map(\.text), held: runs.map { Int(($0.end - $0.start) * 100) }, face: face, seed: seed,
                      sizes: sizes.map { Int($0 * 4) }, readings: readings)
        if let block = known[key] { return block }
        if known.count > 64 { known.removeAll(keepingCapacity: true) }
        let block = make(); known[key] = block
        return block
    }
}

extension StageMotion {
    /// A row making room, and a word coming up into it.
    static let mosaicRowPace = 9.0, mosaicWordPace = 14.0
    static let mosaicRowLead = 0.14, mosaicWordLead = 0.09
    /// The closest the camera comes to a line's first words.
    static let mosaicClosest = 2.4
    /// A held word's extra height.
    static let mosaicStand = 0.2
}

extension StageLyricView {
    /// Mosaic's entry point, called by the dispatcher (`StageLyricView.layout`).
    func mosaicBody(runs: [StageRun], shown: [StageRun]) -> some View { mosaic(runs, shown: shown) }

    /// The shared dissolve between steps: the block stands whole, each word
    /// appearing in its place.
    static let mosaicOwnsReduceMotion = false

    /// How near the camera stands and what it is centred on, at `time`: the
    /// words there so far, and the rows that hold them.
    struct MosaicCamera: Equatable {
        var near: CGFloat, middle: CGPoint
    }

    static func mosaicCamera(_ block: MosaicBlock, starts: [Double], ends: [CGFloat], heights: [CGFloat], at time: Double,
                             speed: Double, stage: CGSize) -> MosaicCamera {
        var reach: CGFloat = 0, tall: CGFloat = 0, row1: CGFloat = 1
        for (k, row) in block.rows.enumerated() {
            let made = StageCurve.spring(time - starts[row.runs.lowerBound] + StageMotion.mosaicRowLead, StageMotion.mosaicRowPace * speed)
            tall += (heights[k] + block.gap) * CGFloat(made)
            row1 = max(row1, heights[k] * CGFloat(made))
            for index in row.runs {
                let come = StageCurve.spring(time - starts[index] + 0.16, 8 * speed)
                if come > 0 { reach += max(0, ends[index] - reach) * CGFloat(come) }
            }
        }
        reach = min(block.width, max(reach, 1)); tall = max(tall - block.gap, 1)
        // As near as it all allows, turning softly from one limit to the
        // next. (And no word taller than the last, however short the line.)
        let limits = [Double(StageMotion.mosaicClosest), Double(stage.width / max(reach, block.width * 0.3)), Double(stage.height * 1.02 / tall),
                      Double(stage.height * 0.38 / row1)]
        let near = pow(limits.reduce(0) { $0 + pow($1, -8) }, -1.0 / 8)
        return MosaicCamera(near: CGFloat(near), middle: CGPoint(x: reach / 2, y: tall / 2))
    }

    private func mosaic(_ runs: [StageRun], shown: [StageRun]) -> some View {
        let identity = LyricFontIdentity(settings: settings)
        let width: CGFloat = min(unit * 15, stageSize.width * 0.92), room = stageSize.height * 0.94, tallest = min(unit * 5, stageSize.height * 0.5)
        let reads = runs.contains { Self.reading(of: $0, in: readings) != nil }
        let boxes = runs.map { box($0, face: identity) }
        let block = MosaicBlock.kept(runs, face: identity, seed: settings.editorialTypography ? seed : 0, sizes: [width, room, tallest], readings: reads) {
            MosaicBlock.make(boxes, held: runs.map { $0.end - $0.start }, little: runs.map { StagePhrases.isFunctionWord($0.text) },
                             readings: reads, width: width, room: room, tallest: tallest, gap: unit * 0.36)
        }
        let backwards = runs.first.map { LyricScript.isRightToLeft($0.text) } ?? false
        // The whole block at once (`WordByWord`), or as it is sung: with the
        // next word there already, the camera makes room for it too.
        let mode = wordByWord(runs), whole = reduceMotion || (!mode.reveals && !StagePhrases.looksLineTimed(runs)), ahead = mode.previews ? 0.3 : 0
        let next = runs.firstIndex { $0.start - StageMotion.lead > time }
        let speed = min(2, lineSpeed).squareRoot(), starts = runs.map(\.start)
        var ends = [CGFloat](repeating: 0, count: runs.count)
        for row in block.rows { for (n, index) in row.runs.enumerated() { ends[index] = row.middles[n] + boxes[index].advance / 200 * row.size } }
        // A held word stands up taller, its row with it.
        let tall = block.rows.map { row in reduceMotion ? 1 : 1 + StageMotion.mosaicStand * (runs[row.runs].map { StageCurve.hold($0, at: time) }.max() ?? 0) }
        let heights = zip(block.rows, tall).map { $0.up * CGFloat($1) + $0.down }
        let grown: [Double] = block.rows.map { row in
            whole ? 1 : StageCurve.spring(time + ahead - starts[row.runs.lowerBound] + StageMotion.mosaicRowLead, StageMotion.mosaicRowPace * speed)
        }
        // (Reduce Motion: the camera stands where it will end.)
        let camera = whole ? Self.mosaicCamera(block, starts: starts, ends: ends, heights: heights, at: 1e6, speed: 1, stage: stageSize)
            : Self.mosaicCamera(block, starts: starts, ends: ends, heights: heights, at: time + ahead, speed: speed, stage: stageSize)
        // The type is set as large as it is or was a moment ago, in steps, and
        // drawn a little smaller: never enlarged, so always sharp.
        let was = whole ? camera.near : Self.mosaicCamera(block, starts: starts, ends: ends, heights: heights, at: time + ahead - 0.3, speed: speed, stage: stageSize).near
        let set: CGFloat = pow(1.12, (log(max(camera.near, was)) / log(1.12)).rounded(.up))
        let drift: CGFloat = reduceMotion ? 1 : 1 + 0.03 * CGFloat(1 - exp(-max(0, time - (starts.first ?? 0)) / 4))
        let near = min(set, camera.near * drift)
        var top: CGFloat = 0
        let tops: [CGFloat] = block.rows.indices.map { k in defer { top += (heights[k] + block.gap) * CGFloat(grown[k]) }; return top }
        let words: [MosaicWord] = block.rows.enumerated().flatMap { k, row in
            row.runs.enumerated().compactMap { n, index -> MosaicWord? in
                let waits = !mode.reveals || (mode.previews && index == next)
                guard reduceMotion ? index < shown.count || (mode.reveals ? waits : false) : whole || waits && mode.reveals || time > starts[index] - 0.2 else { return nil }
                return MosaicWord(id: index, row: k, x: backwards ? block.width - row.middles[n] : row.middles[n])
            }
        }
        // Off the stage as the next line comes on, not after: the block has the
        // whole of it. (From the last word's end, if that is later.)
        let leaves = reduceMotion ? exitStart : max(exitStart - 0.34, min(exitStart, (runs.last?.end ?? exitStart) - 0.08))
        let middle = backwards ? block.width - camera.middle.x : camera.middle.x
        return StagePins(pins: words.map { word in
            let row = block.rows[word.row]
            return .init(x: stageSize.width / 2 + (word.x - middle) * near,
                         y: stageSize.height / 2 + (tops[word.row] + row.up * CGFloat(tall[word.row]) - camera.middle.y) * near,
                         scaleX: near / set, scaleY: near / set * CGFloat(tall[word.row]))
        }) {
            ForEach(words) { word in
                let run = runs[word.id], row = block.rows[word.row], size = row.size * set
                // Its own way up into the row, unless an entrance is chosen or it is there already.
                let own = !whole && !mode.chosen && !mode.previews
                let shown = own ? WordShown(waiting: 0.78) : wordShown(word.id, of: runs, mode: mode, waiting: 0.5, size: size)
                let letters = drawsLetters(run) && own, count = max(1, run.text.count)
                let age = (time - run.start + StageMotion.mosaicWordLead) * speed
                let aside = word.row % 3 == 1
                let from = aside ? CGSize(width: (backwards ? -1 : 1) * width * 0.5 * set, height: 0) : CGSize(width: 0, height: (row.height + block.gap) * set)
                let come = !own ? 1 : StageCurve.spring(age, StageMotion.mosaicWordPace)
                // Words before the one being sung step back a little.
                let after = word.id + 1 < runs.count ? runs[word.id + 1].start : .infinity
                let past: Double = Easing.smoothstep((time - after + 0.05) / 0.5)
                let leave: Double = pow(Easing.smoothstep((time - leaves - Double(word.row) * 0.03) / 0.34), 1.3)
                VStack(spacing: Self.readingGap(size)) {
                    stageWord(run, of: runs.count, size: size, waiting: shown.waiting,
                              letters: letters ? .rise(StageRise(age: age, step: min(0.028, 0.16 / Double(count)), pace: StageMotion.mosaicWordPace, from: from,
                                                                 up: (row.up + block.gap * 0.45) * set,
                                                                 down: (reads ? boxes[word.id].descent / 100 * row.size : row.down + block.gap * 0.45) * set)) : nil)
                        .wordAction(accent(run), start: run.start, end: run.end, time: time, size: size, glow: sample(run, of: runs.count).glow)
                        .environment(\.lyricActionOnCard, tiled(run))
                        .stageEntrance(shown)
                    stageReading(run, of: runs.count, size: size, maxWidth: max(size, boxes[word.id].advance / 100 * size), waiting: 0, letters: nil)
                        .opacity(come * shown.opacity)
                }
                .offset(x: letters ? 0 : from.width * 0.3 * CGFloat(1 - come), y: letters ? 0 : from.height * 0.4 * CGFloat(1 - come))
                .opacity((letters ? 1 : come) * (1 - 0.36 * past) * (1 - Easing.smoothstep(leave * 1.4)))
                .lyricShadow(0.28, radius: 10, y: 3)
                .scaleEffect(x: near / set, y: near / set * CGFloat(tall[word.row]), anchor: .topLeading)
                .offset(x: reduceMotion ? 0 : (word.row.isMultiple(of: 2) ? -1 : 1) * CGFloat(leave) * width * 0.7 * near)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .opacity(whole && !reduceMotion ? Easing.smoothstep((time - (starts.first ?? 0) + StageMotion.lead + 0.1) / 0.25) : 1)
    }

    struct MosaicWord: Identifiable {
        let id: Int, row: Int
        let x: CGFloat
    }
}
