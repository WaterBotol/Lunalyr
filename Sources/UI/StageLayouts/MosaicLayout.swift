import SwiftUI

// Mosaic: one of the six stage layouts drawn by `StageLyricView`. Shared pieces
// (StageRun, StageMotion, StageLayout, the helpers) are in StageLyricStyles.swift.
// This is the original Mosaic (as shipped up to 2.0.2), restored on the user's
// word, 14 Nov 2026: "old mosaic was better".

extension StageMotion {
    /// Mosaic: the big setting shrinks to the small one's size by settle 0.7,
    /// then the two cross-fade between 0.7 and 0.95, so the two copies are
    /// never seen at different sizes. `swap`, when given, replaces that
    /// cross-fade (see `mosaicSwap`).
    static func mosaicMorph(settle: Double, smallRatio: Double,
                            swap given: Double? = nil) -> (bigScale: Double, bigOpacity: Double, smallOpacity: Double) {
        let shrink = Easing.smoothstep(settle / 0.7)
        let swap = given ?? mosaicSwap(settle: settle)
        return (1 - (1 - smallRatio) * shrink, 1 - swap, swap)
    }

    /// The cross-fade from the big setting to the small one at `settle`.
    static func mosaicSwap(settle: Double) -> Double {
        Easing.smoothstep((settle - 0.7) / 0.25)
    }

    /// How long the cross-fade takes at least, at the line's pace: by
    /// settle alone it was over in 2 to 5 frames (3 on a line sung a word
    /// every 0.15 s), so the word being sung blinked from its colour to the
    /// stack's dimmer one as it stepped back.
    static func mosaicSwapSpan(speed: Double) -> Double {
        0.2 / min(3, max(1, speed)).squareRoot()
    }

    /// The samples `mosaicSwap` is averaged over, oldest last.
    static let mosaicSwapSamples = 9

    /// The cross-fade averaged over `settles`, the word's settle now and at
    /// even steps back over `mosaicSwapSpan`: it starts as before, when the
    /// big setting has shrunk to the small one's size (so the two are still
    /// never seen at different sizes), and runs for at least the span.
    static func mosaicSwap(settles: [Double]) -> Double {
        guard !settles.isEmpty else { return 0 }
        return settles.reduce(0) { $0 + mosaicSwap(settle: $1) } / Double(settles.count)
    }

    /// How long the huge word's sideways slide takes at an ordinary pace
    /// (a fast line divides it by its pace, up to 3).
    static let mosaicSlideTime = 0.42

    /// How far the huge word has slid in, 0...1 from its arrival: a
    /// critically damped ease that starts and ends at rest. It rode the
    /// arrival spring clipped at 1, so the word stopped dead from about
    /// 26 em/s in one frame and then twitched back with the undershoot.
    static func mosaicSlide(_ start: Double, at time: Double, speed: Double) -> Double {
        Easing.settle(time - (start - lead), mosaicSlideTime / min(3, max(1, speed)))
    }

    /// How strongly a Mosaic word's big setting is drawn as it arrives, from
    /// the arrival spring: full at 0.625 of the way, as before, but eased
    /// into it (the clipped line stopped at full strength in one frame).
    static func mosaicFadeIn(arrival: Double) -> Double {
        Easing.smoothstep(arrival * 1.6)
    }

    /// The stack row a word heads for at `rank`: 1 until it is handed on,
    /// then one row per word, to the third; the two corners rounded
    /// (`softUnit`), so a word sliding up into the stack never brakes in
    /// one frame where it reaches row 1.
    static func mosaicSlot(rank: Double) -> Double {
        1 + 2 * softUnit((rank - 1) / 2, corner: 0.06)
    }

    /// When the colour bar's word, its panel and its bar arrive: all from
    /// the bar's start, `lead` before the onset. The word fades in over
    /// `mosaicBarWord` (it waited for +0.1 s and took 0.2 s, so the card was
    /// a blank orange slab while the word was sung); the pale panel over
    /// `mosaicBarPanel` at the most (a beat late, it read as a grey box while
    /// it faded), held back by `mosaicBarPanelClear`.
    static let mosaicBarWord = 0.1
    static let mosaicBarPanel = 0.16

    /// The settles of the word before over which the pale panel is let in:
    /// none of it until that word is half way to the stack, all of it once
    /// it is nine tenths there. The panel is drawn over the words before it,
    /// so let in with the bar it laid a pale grey card over the last big
    /// word (white on light grey) and then hid it on its way up.
    static let mosaicBarPanelClear: ClosedRange<Double> = 0.5...0.9

    /// How strongly the colour bar's pale panel is drawn at `time`: its own
    /// fade from the bar's start, held until the word before it
    /// (`previousSettle`, nil for a line's first word) has left the card's
    /// place. The bar and its word are not held: they arrive with the bar.
    static func mosaicBarPanelOpacity(at time: Double, barStart: Double, previousSettle: Double?) -> Double {
        let own: Double = StageLyricView.glide((time - barStart) / mosaicBarPanel)
        guard let settle = previousSettle else { return own }
        let span: Double = mosaicBarPanelClear.upperBound - mosaicBarPanelClear.lowerBound
        let clear: Double = Easing.smoothstep((settle - mosaicBarPanelClear.lowerBound) / span)
        return own * clear
    }

    /// Mosaic's letter-by-letter reveal for a word of `count` letters sung
    /// for `duration`: each letter's delay after the one before and its own
    /// fade. A word sung long enough keeps the old timing (0.05 s apart,
    /// 0.25 s each); a quicker one is spelled out within its sung time (no
    /// less than 0.2 s in all), so it never reads as a fragment ("u n").
    static func mosaicLetterTiming(count: Int, duration: Double) -> (stagger: Double, fade: Double) {
        let letters = max(1, count)
        let full: Double = 0.05 * Double(letters - 1) + 0.25
        // The whole spelling, quickened to fit, never slowed.
        let scale: Double = min(full, max(0.2, duration)) / full
        return (0.05 * scale, 0.25 * scale)
    }
}

extension StageLyricView {
    /// Mosaic's entry point, called by the dispatcher (`StageLyricView.layout`):
    /// `runs` is the whole line, `shown` the runs that have arrived.
    func mosaicBody(runs: [StageRun], shown: [StageRun]) -> some View {
        mosaic(shown, total: runs.count)
    }

    /// Mosaic leaves Reduce Motion to the shared dissolve between steps
    /// when false (`StageLyricView.reducedDissolve`).
    static let mosaicOwnsReduceMotion = false

    // MARK: Mosaic
    //
    // A collage: each word is set a different way as it arrives -- huge and cut
    // off by the edge of the stage with a star beside it, white on a colour bar
    // across a pale panel, or letter by letter on jumping baselines -- while the
    // words before it shrink into a small stack above.

    /// Whether Mosaic may set a word letter by letter on jumping baselines.
    /// Only an alphabet whose letters stand on their own, left to right
    /// (Latin, Greek, Cyrillic): a kanji, kana or Hangul block is not a
    /// letter of a word, and tilting each one apart on its own beat, with
    /// no regard for when it is sung, reads as noise to a native reader.
    /// Thai, Lao, Myanmar, Khmer and the Indic scripts stack vowels and
    /// marks on their consonants (เ before the consonant it follows in
    /// speech), Arabic and Hebrew join and run right to left: set one
    /// character to a view, each would be broken.
    /// How wide, in stage widths, the huge setting may run. A word of the
    /// alphabets may run off the edge: its letters still read. A whole word
    /// of the other scripts would lose a character that way, so it stays
    /// inside the frame wherever its sway (`chance(id, 21)`) set it down.
    static func mosaicHugeWidth(_ text: String, sway: Double) -> CGFloat {
        guard !mosaicSetsLetters(text) else { return 1.1 }
        return CGFloat(0.94 - 2 * abs(sway - 0.5) * 0.24)
    }

    static func mosaicSetsLetters(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            !scalar.properties.isAlphabetic || standingLetters.contains { $0.contains(scalar.value) }
        }
    }
    /// Latin, Greek and Cyrillic, with their extensions (Vietnamese's
    /// stacked vowels are precomposed in Latin Extended Additional).
    private static let standingLetters: [ClosedRange<UInt32>] = [0x0000...0x052F, 0x1D00...0x1FFF, 0x2C60...0x2C7F,
                                                                 0xA720...0xA7FF, 0xAB30...0xAB6F]

    /// The shortest sung time a word is set letter by letter for (s).
    static let mosaicLetterMinimum = 0.5

    /// The size Mosaic's small stack sets its words at.
    static func mosaicSmallSize(unit: CGFloat) -> CGFloat { unit * 0.6 }

    /// How far apart Mosaic's stack sets its rows: a word, and its reading
    /// when the line has readings.
    static func mosaicStackStep(unit: CGFloat, readings: Bool) -> CGFloat {
        unit * 0.85 + (readings ? readingSlot(mosaicSmallSize(unit: unit)) : 0)
    }

    /// Each run's cross-fade from its big setting to its small one
    /// (`StageMotion.mosaicSwap(settles:)`). Under Reduce Motion the stage
    /// steps and dissolves between steps, so the plain cross-fade is kept.
    static func mosaicSwaps(_ runs: [StageRun], at time: Double, speed: Double, seed: Int,
                            reduceMotion: Bool) -> [Double] {
        func settles(at moment: Double) -> [Double] {
            ranks(runs, at: moment, speed: speed, seed: seed, reduceMotion: reduceMotion)
                .map { glide(min($0, 1.2) / 1.2) }
        }
        guard !reduceMotion else { return settles(at: time).map { StageMotion.mosaicSwap(settle: $0) } }
        let count = StageMotion.mosaicSwapSamples
        let span = StageMotion.mosaicSwapSpan(speed: speed)
        let samples = (0..<count).map { settles(at: time - span * Double($0) / Double(count - 1)) }
        return runs.indices.map { index in StageMotion.mosaicSwap(settles: samples.map { $0[index] }) }
    }

    /// How strongly a word in the stack is drawn, by its rank: the same
    /// line as before, `1 - (rank - 1.5) * 0.6` (the word at three quarters
    /// of it, its reading at all of it, each held to 0...1), gone by rank
    /// 3.2, with its corners rounded off: clamped hard, a word in a fast
    /// line, whose rank is still moving there, started to dim at full speed
    /// (`StageMotion.softUnit`).
    static func mosaicStackFade(rank: Double) -> (word: Double, reading: Double) {
        let line = 1 - (rank - 1.5) * 0.6
        return (StageMotion.softUnit(0.75 * line), StageMotion.softUnit(line))
    }

    /// How far the huge word still is from its place, sideways (points).
    private func hugeSlide(_ run: StageRun, speed: Double, side: Double) -> CGFloat {
        let left: Double = 1 - StageMotion.mosaicSlide(run.start, at: time, speed: speed)
        let reach: CGFloat = stageSize.width * 0.35
        return CGFloat(left * side) * reach
    }

    /// The colour bar word's mask: `wipe` of the word's width, from `reach`
    /// beyond its leading side (where nothing of the word is drawn but an
    /// action's letters); as the wipe ends it eases out past the far side
    /// too, and above and below. From the leading side, as the bar's own
    /// wipe is drawn (its GeometryReader sets the bar top-leading whatever
    /// the mask's alignment), so the word stays on the bar.
    static func mosaicBarMask(wipe: Double, reach: CGFloat) -> some View {
        GeometryReader { box in
            let inner: CGFloat = max(0, box.size.width - 2 * reach)
            let beyond: CGFloat = reach * CGFloat(Easing.smoothstep((wipe - 0.85) / 0.15))
            Rectangle().frame(width: reach + inner * CGFloat(wipe) + beyond)
        }
        .padding(-reach)
    }

    fileprivate func mosaic(_ runs: [StageRun], total: Int) -> some View {
        let speed = lineSpeed
        let arrivals = runs.map { arrive($0, speed: speed) }
        let ranks = ranks(runs, speed: speed)
        let swaps = Self.mosaicSwaps(runs, at: time, speed: speed, seed: seed, reduceMotion: reduceMotion)
        // Mosaic's words are big solid tiles: they leave on a highlight's
        // eased exit, not the settle, which dropped them a seventh at once.
        let leaving = StageMotion.highlightLeave(at: time, exitStart: exitStart)
        // A word on a tile (Cutout · Highlight) is always the huge kind, which can carry one.
        let kinds = runs.map { (run: StageRun) -> Int in
            // Letter by letter is the third kind, for alphabets only.
            let count = Self.mosaicSetsLetters(run.text) ? 3 : 2
            let kind = tiled(run) ? 0 : Int(chance(run.id, 20) * Double(count)) % count
            // ...and for words sung long enough to be spelled out: a quick
            // one read as a fragment ("u n") for most of its time. It takes
            // one of the other two kinds instead; every other word keeps its own.
            guard kind == 2, run.end - run.start < Self.mosaicLetterMinimum else { return kind }
            return chance(run.id, 27) < 0.5 ? 0 : 1
        }
        let stage = stageSize
        let u = unit
        // The stack's rows make room for readings when the line has any.
        let step = Self.mosaicStackStep(unit: u, readings: runs.contains { Self.reading(of: $0, in: readings) != nil })
        return StageLayout(place: { measured, bounds in
            measured.indices.map { index in
                // One continuous path: the word sits where it landed, then glides into the stack.
                let rank = ranks[index]
                let settle = CGFloat(Self.glide(min(rank, 1.2) / 1.2))
                let sway = (chance(index, 21) - 0.5) * 0.24 * bounds.width
                let home = CGPoint(x: bounds.midX + sway, y: bounds.midY + (chance(index, 22) - 0.5) * 0.16 * bounds.height)
                let slot = CGFloat(StageMotion.mosaicSlot(rank: rank))
                let stack = CGPoint(x: bounds.midX - bounds.width * 0.2 + CGFloat(index % 2) * bounds.width * 0.04,
                                    y: bounds.minY + bounds.height * 0.12 + (slot - 1) * step)
                return CGPoint(x: home.x + (stack.x - home.x) * settle, y: home.y + (stack.y - home.y) * settle)
            }
        }) {
            ForEach(runs) { run in
                let a = arrivals[run.id]
                let rank = ranks[run.id]
                let settle = Self.glide(min(rank, 1.2) / 1.2)
                let sample = sample(run, of: total)
                let tile = tiled(run)
                let side: Double = chance(run.id, 23) < 0.5 ? 1 : -1
                let bigSize: CGFloat = kinds[run.id] == 0 ? 3.0 : kinds[run.id] == 1 ? 2.3 : 2.4
                let morph = StageMotion.mosaicMorph(settle: settle, smallRatio: 0.6 / bigSize, swap: swaps[run.id])
                ZStack {
                    // The big setting, shrinking and dimming as the next word takes over.
                    Group {
                        if kinds[run.id] == 0 {
                            // Huge, running off the edge, with a star beside it.
                            let size = unit * 3.0
                            let room = stage.width * Self.mosaicHugeWidth(run.text, sway: chance(run.id, 21))
                            ZStack(alignment: .topTrailing) {
                                withReading(run, size: size, colour: sample.reading, maxWidth: room) {
                                    ZStack {
                                        // Sung sweep: grey, swept white as it is sung.
                                        if let swept = sweep(run, sample, tile: tile), swept < 1 {
                                            word(run, tile ? tileRest(run, sample, ink.tileText) : sample.rest, size: size).livelyLetters()
                                            word(run, tile ? ink.tileText : sample.sung, size: size).livelyLetters(particles: false)
                                                .stageSweep(swept, text: run.text, moving: moves(run), size: size)
                                        } else {
                                            word(run, tile ? ink.tileText : sample.sung, size: size).livelyLetters()
                                        }
                                    }
                                        .font(font(size, hero: true, id: run.id))
                                        .lineLimit(1).minimumScaleFactor(Self.mosaicSetsLetters(run.text) ? 0.5 : StageWordFit.floor)
                                        .frame(maxWidth: room)
                                        .background { tileBackground(tile, size: size, run: run) }
                                        .highlightLayer(tile)
                                        .lyricShadow(0.28, radius: 8, y: 3)
                                }
                                Star4().fill(ink.tileColour).frame(width: size * 0.32, height: size * 0.32)
                                    .rotationEffect(.degrees(reduceMotion ? 0 : time * 40))
                                    .offset(x: size * 0.1, y: -size * 0.12)
                            }
                            .offset(x: reduceMotion ? 0 : hugeSlide(run, speed: speed, side: side))
                        } else if kinds[run.id] == 1 {
                            // White on a colour bar, laid across a pale panel.
                            let size = unit * 2.3
                            let barStart = run.start - StageMotion.lead
                            let wipe = reduceMotion ? 1 : Self.glide((time - barStart) / (0.32 / lineSpeed))
                            let plain = word(run, .white, size: size)
                                .font(font(size, hero: true, id: run.id))
                                .lineLimit(1).minimumScaleFactor(StageWordFit.floor).frame(maxWidth: stage.width * 0.7)
                            let tilt = (chance(run.id, 28) - 0.5) * 5
                            // The word before, still big where the panel goes, until it has moved off.
                            let previousSettle: Double? = run.id > 0 && !reduceMotion
                                ? Self.glide(min(ranks[run.id - 1], 1.2) / 1.2) : nil
                            ZStack {
                                // The pale panel behind, a little off-square, arriving with the
                                // bar once the word before has cleared its place.
                                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.9))
                                    .padding(.horizontal, -size * 0.55).padding(.vertical, -size * 0.34)
                                    .rotationEffect(.degrees(-tilt * 0.8))
                                    .offset(x: size * 0.12, y: size * 0.1)
                                    .opacity(StageMotion.mosaicBarPanelOpacity(at: time, barStart: barStart,
                                                                               previousSettle: previousSettle))
                                    .scaleEffect(x: reduceMotion ? 1 : 0.6 + 0.4 * Self.glide((time - barStart) / 0.3), y: 1)
                                // The bar wipes across, the word riding in with it; a
                                // reading is printed on the bar under its word.
                                let readingInk = ink.tileText.opacity(LyricHighlight.readingOpacity)
                                withReading(run, size: size, colour: readingInk, maxWidth: stage.width * 0.7, shadow: false) { plain }
                                    .hidden()
                                    .padding(.horizontal, size * 0.28).padding(.vertical, size * 0.06)
                                    .background {
                                        ink.tileColour
                                            .mask(alignment: side > 0 ? .leading : .trailing) {
                                                GeometryReader { box in Rectangle().frame(width: box.size.width * wipe) }
                                            }
                                    }
                                    .rotationEffect(.degrees(tilt))
                                withReading(run, size: size, colour: readingInk, maxWidth: stage.width * 0.7, shadow: false) {
                                    ZStack {
                                        // Sung sweep: faint on the bar until swept.
                                        if let swept = sweep(run, sample), swept < 1 {
                                            word(run, tileRest(run, sample, ink.tileText), size: size).livelyLetters()
                                            word(run, ink.tileText, size: size).livelyLetters(particles: false)
                                                .stageSweep(swept, text: run.text, moving: moves(run), size: size)
                                        } else {
                                            word(run, ink.tileText, size: size).livelyLetters()
                                        }
                                    }
                                        .font(font(size, hero: true, id: run.id))
                                        .lineLimit(1).minimumScaleFactor(StageWordFit.floor).frame(maxWidth: stage.width * 0.7)
                                }
                                    // Printed on the bar as it wipes across, never off it;
                                    // once across, the mask reaches past the word on every
                                    // side, so an action's letters are never clipped.
                                    .mask(alignment: side > 0 ? .leading : .trailing) {
                                        Self.mosaicBarMask(wipe: wipe, reach: size * 2.2 + 20)
                                    }
                                    .rotationEffect(.degrees(tilt))
                                    .opacity(Self.glide((time - barStart) / StageMotion.mosaicBarWord))
                                    .offset(x: reduceMotion ? 0 : CGFloat(1 - wipe) * size * 0.5 * side)
                                Star4().fill(Color.white).frame(width: size * 0.3, height: size * 0.3)
                                    .lyricShadow(0.2, radius: 3)
                                    .rotationEffect(.degrees(reduceMotion ? 0 : time * 50))
                                    // Above the word, which a reading under it lifts.
                                    .offset(x: side * size * 0.1, y: -size * 0.62
                                            - (Self.reading(of: run, in: readings) == nil ? 0 : Self.readingSlot(size) / 2))
                                    .scaleEffect(wipe)
                            }
                            .lyricShadow(0.25, radius: 8, y: 3)
                        } else {
                            // Letter by letter, each on its own baseline.
                            let size = unit * 2.4
                            let spell = StageMotion.mosaicLetterTiming(count: run.text.count, duration: run.end - run.start)
                            withReading(run, size: size, colour: sample.reading, maxWidth: stage.width * 0.8) {
                            HStack(spacing: size * 0.02) {
                                let letters = Array(run.text)
                                ForEach(Array(letters.enumerated()), id: \.offset) { index, character in
                                    let reveal = Self.glide((time - (run.start + Double(index) * spell.stagger)) / spell.fade)
                                    Text(String(character))
                                        .font(font(size * (0.85 + 0.3 * CGFloat(chance(run.id * 31 + index, 24))), hero: true, id: run.id))
                                        .foregroundStyle(sample.sung)
                                        // Each letter moves as that letter of the action word.
                                        .livelyLetters(slot: LivelyLetterSlot(index: index, count: letters.count))
                                        .offset(y: CGFloat(chance(run.id * 31 + index, 25) - 0.5) * size * 0.28
                                                + (reduceMotion ? 0 : CGFloat(1 - reveal) * size * 0.3))
                                        .rotationEffect(.degrees((chance(run.id * 31 + index, 26) - 0.5) * 22))
                                        .opacity(reveal)
                                }
                                symbol(run, size: size, colour: sample.sung)
                            }
                            .lineLimit(1).minimumScaleFactor(StageWordFit.floor).frame(maxWidth: stage.width * 0.8)
                            }
                            .lyricShadow(0.28, radius: 8, y: 3)
                        }
                    }
                    // Word presence on the big words; the letter-by-letter
                    // kind keeps its own motion.
                    .modifier(presence(run, size: unit * (kinds[run.id] == 0 ? 3.0 : 2.3), speed: speed,
                                       live: kinds[run.id] != 2))
                    .scaleEffect(morph.bigScale)
                    .opacity(StageMotion.mosaicFadeIn(arrival: a) * morph.bigOpacity)
                    // The small version it becomes, taking over once the big one has
                    // shrunk to its size.
                    let fade = Self.mosaicStackFade(rank: rank)
                    let small = Self.mosaicSmallSize(unit: unit)
                    withReading(run, size: small, colour: sample.reading.opacity(fade.reading), maxWidth: stage.width * 0.4) {
                        word(run, sample.rest.opacity(fade.word), size: small)
                            .font(font(small, hero: true, id: run.id))
                            .livelyLetters(particles: false)
                            .lineLimit(1).minimumScaleFactor(StageWordFit.floor).frame(maxWidth: stage.width * 0.4)
                    }
                        .opacity(morph.smallOpacity)
                }
                // Sized as the big word is set (the per-letter travel is in its ems).
                .wordAction(accent(run), start: run.start, end: run.end, time: time,
                            size: unit * bigSize, glow: sample.glow)
            }
        }
        .opacity(1 - leaving)
    }

}
