import CoreText
import SwiftUI

// Shared by Mosaic, Portal and Hinge: type measured before it is set, words
// pinned by their baselines, and letters drawn one by one (macOS 15) with a
// place of their own in the row, the strip or the wheel.

/// A word's extent at 100 points: its advance, and its ink about the pen's
/// start on the baseline (y up).
struct StageTypeBox: Equatable {
    var advance: CGFloat = 0
    var left: CGFloat = 0, right: CGFloat = 0
    var up: CGFloat = 0, down: CGFloat = 0
    /// The face's own line: how far it stands over and hangs under the baseline.
    var ascent: CGFloat = 0, descent: CGFloat = 0
}

@MainActor
enum StageType {
    private struct Key: Hashable {
        let text: String, face: LyricFontIdentity, mood: LyricFace, pick: UInt64, alternate: Bool, symbol: String?
    }
    private static var known: [Key: StageTypeBox] = [:]

    static func box(_ text: String, symbol: String?, face: LyricFontIdentity, settings: Settings, mood: TrackMood,
                    seed: UInt64, alternate: Bool) -> StageTypeBox {
        let key = Key(text: text, face: face, mood: mood.face, pick: face.randomize ? seed % 4 : 0, alternate: alternate, symbol: symbol)
        if let box = known[key] { return box }
        if known.count > 3000 { known.removeAll(keepingCapacity: true) }
        // (Measured about as large as it is set: some faces are drawn
        // differently, and stand taller or lower, at small sizes.)
        let set: CGFloat = 240, share = 100 / set
        let font = settings.lyricMeasureFace(size: set, hero: true, mood: mood, seed: seed, alternate: alternate, text: text)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font as Any]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        var box = StageTypeBox()
        box.advance = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil)) * share
        box.ascent = ascent * share; box.descent = descent * share
        let whole = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let ink = whole.isNull ? whole : whole.applying(CGAffineTransform(scaleX: share, y: share))
        if ink.isNull || ink.width < 1 || ink.height < 1 {
            // Nothing drawn as outlines (an emoji): its line box.
            box.right = box.advance; box.up = box.ascent; box.down = box.descent
        } else {
            box.left = ink.minX; box.right = ink.maxX; box.up = max(1, ink.maxY); box.down = max(0, -ink.minY)
        }
        if let symbol {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 100 * WordSymbolMark.scale, weight: .semibold))
            box.advance += 100 * WordSymbolMark.gap * 0.6 + (image?.size.width ?? 60)
            box.right = box.advance
        }
        known[key] = box
        return box
    }
}

/// Puts each child's first baseline and horizontal middle at a point, its
/// own scale (about its top left corner) allowed for.
struct StagePins: Layout {
    struct Pin: Equatable {
        /// The middle of the child, and its baseline.
        var x: CGFloat, y: CGFloat
        var scaleX: CGFloat = 1, scaleY: CGFloat = 1
    }
    var pins: [Pin]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 300)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, child) in subviews.enumerated() where pins.indices.contains(index) {
            let pin = pins[index], size = child.dimensions(in: .unspecified)
            child.place(at: CGPoint(x: bounds.minX + pin.x - size.width / 2 * pin.scaleX,
                                    y: bounds.minY + pin.y - size[.firstTextBaseline] * pin.scaleY),
                        anchor: .topLeading, proposal: .unspecified)
        }
    }
}

enum StageCurve {
    /// Critically damped, from rest: 0 to 1, never past it. `w` a second.
    static func spring(_ t: Double, _ w: Double) -> Double { t <= 0 ? 0 : 1 - (1 + w * t) * exp(-w * t) }
    /// Goes a little past (`damping` under 1) and settles.
    static func settle(_ t: Double, _ w: Double, damping z: Double) -> Double {
        guard t > 0 else { return 0 }
        let d = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * t) * (cos(d * t) + z * w / d * sin(d * t))
    }
    /// 0...1 while a word is held: nothing for one sung under 0.6 s.
    static func hold(_ run: StageRun, at time: Double) -> Double { held(from: run.start, to: run.end, at: time) }
    static func held(from start: Double, to end: Double, at time: Double, over least: Double = 0.6) -> Double {
        let long = end - start
        guard long > least else { return 0 }
        let up: Double = Easing.smoothstep((time - start - 0.1) / min(long, 1.1))
        return up * (1 - Easing.smoothstep((time - end + 0.05) / 0.35))
    }
    /// 0...1: how far through the word the voice is.
    static func sung(_ run: StageRun, at time: Double) -> Double {
        min(1, max(0, (time - run.start) / max(0.12, run.end - run.start)))
    }
}

extension StageLyricView {
    func setsAlternate(_ id: Int) -> Bool { Self.setsAlternate(id, seed: seed, settings: settings) }

    /// The same for a word of another line, by that line's seed.
    static func setsAlternate(_ id: Int, seed: Int, settings: Settings) -> Bool {
        settings.editorialTypography && chance(id, 60, seed: seed) < 0.34 && chance(id, 61, seed: seed) < settings.editorialAmount
    }

    /// The run as it will be set (`stageWord`), symbol and all, at 100 points.
    func box(_ run: StageRun, face: LyricFontIdentity) -> StageTypeBox {
        StageType.box(run.text, symbol: accent(run)?.symbol, face: face, settings: settings, mood: mood,
                      seed: UInt64(abs(seed &+ run.id)), alternate: setsAlternate(run.id))
    }

    /// The run's text in `colour`, what is still to be sung at `waiting` of
    /// its strength, each syllable coming up as it is sung.
    func waitingText(_ run: StageRun, _ colour: Color, waiting: Double, size: CGFloat) -> Text {
        var text = AttributedString()
        for part in run.parts {
            var piece = AttributedString(part.text)
            let sung: Double = vc_settle(time - (part.start - 0.03), StageMotion.syllableFade)
            piece.foregroundColor = colour.opacity(waiting + (1 - waiting) * min(1, max(0, sung)))
            text.append(piece)
        }
        guard let symbol = accent(run)?.symbol else { return Text(text) }
        return Text(text) + WordSymbolMark.inline(symbol, size: size, colour: colour,
                                                  opacity: WordSymbolMark.opacity(elapsed: time - run.start))
    }

    /// One word as Mosaic, Portal and Hinge set it: at rest, with the sung
    /// colour crossing it, its action's letters in both. `drawn` places the
    /// letters (`StageLetters`).
    func stageWord(_ run: StageRun, of count: Int, size: CGFloat, waiting: Double, white: Bool = false, tint: Color? = nil,
                   letters: StageLetters?) -> some View {
        var sample = sample(run, of: count)
        if let tint { sample.sung = tint; if !sample.sweeps { sample.rest = tint.opacity(0.85) } }
        let tile = tiled(run)
        let swept = white || tile ? nil : sweep(run, sample)
        let base: Color = white ? .white : tile ? tileRest(run, sample, ink.tileText) : settled(run, sample)
        let whole = (swept ?? 0) >= 1
        return ZStack {
            waitingText(run, whole ? sample.sung : base, waiting: waiting, size: size)
                .modifier(StageLetterHook(letters: letters)).livelyLetters()
            if let swept, swept > 0, swept < 1 {
                waitingText(run, sample.sung, waiting: 1, size: size)
                    .modifier(StageLetterHook(letters: letters)).livelyLetters(particles: false, sweep: swept)
                    .stageSweep(swept, text: run.text, moving: true, size: size)
            }
        }
        .environment(\.lyricStageLetters, letters)
        .font(font(size, hero: true, id: run.id))
        .lineLimit(1).fixedSize()
        .background { if tile { tileBackground(true, size: size, run: run).opacity(waiting + (1 - waiting) * Easing.smoothstep((time - run.start + 0.04) / 0.12)) } }
    }

    /// The reading under a word in the three layouts, or nothing.
    @ViewBuilder
    func stageReading(_ run: StageRun, of count: Int, size: CGFloat, maxWidth: CGFloat, waiting: Double, white: Bool = false,
                      letters: StageLetters?) -> some View {
        if let text = Self.reading(of: run, in: readings) {
            let line = Self.readingSize(size, ratio: Self.stageReadingRatio), colour = white ? Color.white.opacity(0.85) : sample(run, of: count).reading
            Text(text).font(readingFont(size, id: run.id, ratio: Self.stageReadingRatio))
                .foregroundStyle(colour.opacity(waiting + (1 - waiting) * Easing.smoothstep((time - run.start + 0.04) / 0.16)))
                .modifier(StageLetterHook(letters: letters))
                .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: maxWidth).frame(height: line * 1.25)
        }
    }
    /// A reading's size against its word's: a little over Fable's, as these
    /// layouts' words are smaller (Mosaic's most of all, on their tiles).
    static let stageReadingRatio: CGFloat = 0.42
    /// The room it takes under the word's line.
    static func stageReadingSlot(_ size: CGFloat) -> CGFloat { readingSlot(size, ratio: stageReadingRatio) }

    /// Letters can be drawn one by one for `run` here: not on a tile, which
    /// moves whole, nor in an action, which has the letters itself.
    func drawsLetters(_ run: StageRun) -> Bool {
        LivelyGlyphHook.lettersCanMove && !reduceMotion && !moves(run) && !tiled(run)
    }
}

/// Where a layout puts each letter of a word.
enum StageLetters {
    /// Mosaic: up into the row from under it, one behind the other.
    case rise(StageRise)
    /// Hinge: on the wheel.
    case roll(HingeRoll)
    /// Carousel: round the drum.
    case turn(CarouselSpot)
    /// Road: down the road.
    case road(RoadSpot)
}

struct StageRise {
    /// Seconds since the word began to arrive, and from one letter to the next.
    var age: Double, step: Double, pace: Double
    /// Where a letter comes from, in points.
    var from: CGSize
    /// The row's ink over and under the baseline: nothing shows outside it.
    var up: CGFloat, down: CGFloat
}

struct StageLetterHook: ViewModifier {
    let letters: StageLetters?
    @Environment(\.lyricEntrance) private var entrance
    func body(content: Content) -> some View {
        // (In an entrance `LetterEntranceRenderer` draws them, in the same places.)
        if #available(macOS 15.0, *), let letters, entrance == nil { content.textRenderer(StageLetterRenderer(letters: letters)) } else { content }
    }
}

extension StageLetters {
    var padding: EdgeInsets {
        switch self {
        case .rise(let rise):
            let side = abs(rise.from.width) + 8, tall = rise.up * 0.4 + 8
            return EdgeInsets(top: tall, leading: side, bottom: tall, trailing: side)
        case .roll(let roll): return EdgeInsets(top: roll.wheel.height * 1.7, leading: 90, bottom: roll.wheel.height * 1.7, trailing: 90)
        case .turn(let spot): let room = spot.drum.size * 0.9; return EdgeInsets(top: room, leading: room, bottom: room, trailing: room)
        case .road(let spot):
            // Larger than itself only nearer than the front.
            let near = (spot.slots.min() ?? 0) < -0.12, side = near ? spot.width * 0.9 + 60 : spot.lift * 0.8, tall = spot.lift * (near ? 5 : 1.2)
            return EdgeInsets(top: tall, leading: side, bottom: tall, trailing: side)
        }
    }

    /// Moves `c` from a letter's place in its line to its place on the wheel
    /// or the drum; `middle`: the word's. False when nothing of it is seen.
    func place(_ rect: CGRect, baseline: CGFloat, middle: CGFloat, in c: inout GraphicsContext) -> Bool {
        switch self {
        case .rise: return true
        case .roll(let roll):
            let local = CGPoint(x: rect.midX, y: baseline - roll.lift0)
            let x = Double(roll.x + local.x - middle), y = Double(roll.baseline - roll.lift0)
            let off = roll.off(at: x), seen = HingeWheel.seen(off)
            guard seen > 0.004 else { return false }
            let place = roll.wheel.affine(x: x, y: y, off: off, raised: roll.raised)
            c.opacity *= seen
            // From the wheel's own coordinates to this text's.
            c.translateBy(x: place.at.x - roll.x + middle, y: place.at.y - roll.baseline + baseline)
            c.concatenate(CGAffineTransform(a: place.across, b: 0, c: place.lean, d: place.tall, tx: 0, ty: 0))
            c.translateBy(x: -local.x, y: -local.y)
        case .turn(let spot):
            let local = CGPoint(x: rect.midX, y: baseline - spot.lift), anchor = spot.anchor
            let dx = Double(local.x - middle), seen = CarouselDrum.seen(spot.angle(dx))
            guard seen > 0.004 else { return false }
            let place = spot.project(dx, up: spot.lift)
            c.opacity *= seen
            // From the drum's own coordinates to this text's.
            c.translateBy(x: place.x - anchor.x + middle, y: place.y - anchor.y + baseline)
            c.concatenate(spot.shape(dx, up: spot.lift))
            c.translateBy(x: -local.x, y: -local.y)
        case .road(let spot): Self.stand(rect, baseline: baseline, middle: middle, on: spot, slots: spot.slots, in: &c)
        }
        return true
    }

    /// From the road's own coordinates to this text's.
    static func stand(_ rect: CGRect, baseline: CGFloat, middle: CGFloat, on spot: RoadSpot, slots: [Double], in c: inout GraphicsContext) {
        let local = CGPoint(x: rect.midX, y: baseline - spot.lift), anchor = spot.anchor, dx = Double(local.x - middle)
        let place = spot.project(dx, up: spot.lift, in: slots)
        c.translateBy(x: place.x - anchor.x + middle, y: place.y - anchor.y + baseline)
        c.concatenate(spot.shape(dx, up: spot.lift, in: slots))
        c.translateBy(x: -local.x, y: -local.y)
    }
}

@available(macOS 15.0, *)
struct StageLetterRenderer: TextRenderer {
    let letters: StageLetters

    var displayPadding: EdgeInsets { letters.padding }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let slices = layout.flatMap { line in line.flatMap { run in Array(run) } }
        guard let first = slices.first else { return }
        if case .rise(let rise) = letters {
            let base = first.typographicBounds.origin.y
            if rise.age < 0.9 {
                context.clip(to: Path(CGRect(x: -4000, y: base - rise.up, width: 8000, height: rise.up + rise.down)))
            }
            for (index, slice) in slices.enumerated() {
                let come = StageCurve.spring(rise.age - Double(index) * rise.step, rise.pace)
                guard come > 0 else { continue }
                var c = context
                c.translateBy(x: rise.from.width * (1 - come), y: rise.from.height * (1 - come))
                c.draw(slice, options: come < 1 ? .disablesSubpixelQuantization : [])
            }
            return
        }
        let rects = slices.map(\.typographicBounds.rect), middle = ((rects.map(\.minX).min() ?? 0) + (rects.map(\.maxX).max() ?? 0)) / 2
        if case .road(let spot) = letters, !spot.blur.isEmpty {
            // The shutter: the mean of where the word was while it was open.
            for (at, slots) in ([spot.slots] + spot.blur).enumerated() {
                for (slice, rect) in zip(slices, rects) {
                    var c = context
                    c.opacity *= 1 / Double(at + 1)
                    StageLetters.stand(rect, baseline: slice.typographicBounds.origin.y, middle: middle, on: spot, slots: slots, in: &c)
                    c.draw(slice, options: .disablesSubpixelQuantization)
                }
            }
            return
        }
        for (slice, rect) in zip(slices, rects) {
            var c = context
            guard letters.place(rect, baseline: slice.typographicBounds.origin.y, middle: middle, in: &c) else { continue }
            c.draw(slice, options: .disablesSubpixelQuantization)
        }
    }
}

/// One child held to `limit` wide, shrinking to it, and no wider than it needs.
struct StageCap: Layout {
    var limit: CGFloat

    private func width(_ subview: LayoutSubview) -> CGFloat {
        min(subview.sizeThatFits(.unspecified).width, limit)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        return subview.sizeThatFits(ProposedViewSize(width: width(subview), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                      proposal: ProposedViewSize(width: width(subview), height: nil))
    }
}
