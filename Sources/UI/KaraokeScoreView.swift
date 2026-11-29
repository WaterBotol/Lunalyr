import CoreText
import SwiftUI

// MARK: - Karaoke scoring on screen ("Ribbon", direction A)
//
// Picked from the renders in work/karaoke-mode-renders/round2/score/. While
// singing: a slim strip across the top of the picture, clear of the lyric
// rows in the lower third, carrying the singer's pitch trail (cents from
// their own median, as there is no melody to draw target bars from), the
// newest part lit in the accent, a dot at "now", and "Long tone" /
// "Vibrato" rising from the dot when the scorer notices one. After the
// last line has gone: the total out of 100, the honest label and a bar
// per part (five with Key fit, four without), for 8 s, then it fades. Everything is edged like the Stage lyrics
// (white with a dark edge, accent with a white edge) with no panel behind.
//
// A pure function of `time` and the scorer's state: no clock, no animation
// state of its own.

struct KaraokeScoreView: View {
    let live: KaraokeLiveState
    /// The end-of-song breakdown (nil: no card).
    let result: KaraokeScore?
    /// The song time the card comes in at (`KaraokeScoringModel.cardStart`).
    let cardStart: Double?
    /// Song time now.
    let time: Double
    /// The look's accent (Stage: karaoke blue).
    var accent: Color = KaraokeColours.karaokeBlue
    /// The lyric face (heavy) and a lighter one for the label.
    let font: (CGFloat) -> CTFont
    let labelFont: (CGFloat) -> CTFont
    /// Moves the strip down to clear something at the top (a corner title
    /// drawn larger than the shipped one).
    var topInset: CGFloat = 0
    let cache: KaraokeTextCache

    // MARK: Layout and timing (shares of the layer's width w and height h)

    enum Layout {
        /// The strip: from `side`·w to (1 − `side`)·w, `top`·h down, `height`·h tall.
        static let side: CGFloat = 0.07
        static let top: CGFloat = 0.12
        static let height: CGFloat = 0.10
        /// Where "now" sits along the strip, and how much past it shows.
        static let now: CGFloat = 0.8
        static let seconds = 3.2
        /// Cents from the singer's median that reach the strip's edge.
        static let span = 500.0
        /// The part of the trail lit in the accent (s).
        static let fresh = 0.45
        /// Line width, as a share of h (at least 2 pt).
        static let line: CGFloat = 0.0035
        /// Pop-up type, and how far apart two side by side are.
        static let popupSize: CGFloat = 0.042
        static let popupStep: CGFloat = 0.2
        /// The card: total size, label size, and the bars' rows.
        static let totalSize: CGFloat = 0.2
        static let outOfSize: CGFloat = 0.07
        static let labelSize: CGFloat = 0.032
        static let itemSize: CGFloat = 0.042
        static let barsTop: CGFloat = 0.57
        static let barsPitch: CGFloat = 0.068
    }

    enum Timing {
        /// Pop-ups: in 0.18 s, held, gone by 1.8 s.
        static let popup = 1.8
        /// The strip fades this long after the last frame from the mic
        /// (paused, mic closed), and before the card.
        static let stale = 1.0
        static let fade = 0.4
        /// The card: in over 0.5 s, items count up over 1.2 s, held 8 s, out 0.6 s.
        static let cardIn = 0.5
        static let countUp = 1.2
        static let cardHold = 8.0
        static let cardOut = 0.6
    }

    /// How present the strip is at `time`.
    static func ribbonOpacity(time: Double, live: KaraokeLiveState, cardStart: Double?, card: Bool) -> Double {
        guard live.reference != nil, !live.trail.isEmpty else { return 0 }
        let fresh = 1 - Easing.smoothstep((time - live.time - Timing.stale) / Timing.fade)
        let beforeCard = card ? 1 - Easing.smoothstep((time - ((cardStart ?? .infinity) - 0.8)) / Timing.fade) : 1
        return fresh * beforeCard
    }

    /// How present the card is at `time`.
    static func cardOpacity(time: Double, cardStart: Double?, hasResult: Bool) -> Double {
        guard hasResult, let start = cardStart else { return 0 }
        return Easing.smoothstep((time - start) / Timing.cardIn)
            * (1 - Easing.smoothstep((time - start - Timing.cardHold) / Timing.cardOut))
    }

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let card = Self.cardOpacity(time: time, cardStart: cardStart, hasResult: result != nil)
            let strip = Self.ribbonOpacity(time: time, live: live, cardStart: cardStart, card: result != nil)
            if strip > 0.002 { drawRibbon(context, size: size, opacity: strip) }
            if card > 0.002, let result, let start = cardStart { drawCard(context, size: size, result: result, start: start, opacity: card) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Pieces

    private var colours: KaraokeColours { .stage(sung: accent) }

    private enum Anchor { case leading, centre, trailing }

    private func set(_ string: String, size: CGFloat, label: Bool) -> KaraokeText {
        cache.text(string, words: [], start: 0, end: 1, size: max(8, size.rounded()), font: label ? labelFont : font)
    }

    /// Edged type: white with a dark edge, or (`accent`) the accent with a white edge.
    private func text(_ string: String, size: CGFloat, at point: CGPoint, anchor: Anchor = .leading, accent: Bool = false,
                      label: Bool = false, opacity: Double, in context: GraphicsContext) {
        let line = set(string, size: size, label: label)
        let x: CGFloat
        switch anchor {
        case .leading: x = point.x
        case .centre: x = point.x - line.width / 2
        case .trailing: x = point.x - line.width
        }
        // The wipe sits wholly before (white) or past (accent) the letters.
        KaraokePainter.draw(line, at: CGPoint(x: x, y: point.y), scale: 1, opacity: opacity,
                            wipe: accent ? line.width + line.size * 4 : -line.size * 4, colours: colours, in: context)
    }

    /// A stroke drawn white (or `colour`) over a dark edge, with the lyrics' light shadow.
    private func edged(_ path: Path, width: CGFloat, colour: Color = .white, opacity: Double, in context: GraphicsContext) {
        var c = context
        c.opacity = opacity
        let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.35), radius: width, x: 0, y: width * 0.3))
            layer.stroke(path, with: .color(colours.unsungEdge), style: round(width * 2.6))
        }
        c.stroke(path, with: .color(colour), style: round(width))
    }

    // MARK: The strip

    private func drawRibbon(_ context: GraphicsContext, size: CGSize, opacity: Double) {
        let w = size.width, h = size.height
        let rect = CGRect(x: w * Layout.side, y: h * Layout.top + topInset, width: w * (1 - 2 * Layout.side), height: h * Layout.height)
        let nowX = rect.minX + rect.width * Layout.now
        let line = max(2, h * Layout.line)
        func y(_ cents: Double) -> CGFloat { rect.midY - CGFloat(max(-1, min(1, cents / Layout.span))) * rect.height / 2 }
        func x(_ at: Double) -> CGFloat { nowX - CGFloat((live.time - at) / Layout.seconds) * (nowX - rect.minX) }

        // The singer's middle, dashed, and a hairline at now.
        var guide = context
        guide.opacity = opacity * 0.55
        var middle = Path()
        middle.move(to: CGPoint(x: rect.minX, y: rect.midY)); middle.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        guide.stroke(middle, with: .color(colours.unsungEdge.opacity(0.7)), style: StrokeStyle(lineWidth: line * 1.6, dash: [line * 3, line * 3]))
        guide.stroke(middle, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: line * 0.6, dash: [line * 3, line * 3]))
        var now = Path()
        now.move(to: CGPoint(x: nowX, y: rect.minY)); now.addLine(to: CGPoint(x: nowX, y: rect.maxY))
        edged(now, width: line * 0.5, colour: .white.opacity(0.9), opacity: opacity * 0.8, in: context)

        // The trail: unvoiced frames break it; the newest part in the accent.
        var old = Path(), fresh = Path()
        var drawing = false
        for point in live.trail where live.time - point.time <= Layout.seconds {
            guard let cents = point.cents else { drawing = false; continue }
            let p = CGPoint(x: x(point.time), y: y(cents))
            if !drawing {
                old.move(to: p); fresh.move(to: p)
            } else {
                old.addLine(to: p)
                if live.time - point.time < Layout.fresh { fresh.addLine(to: p) } else { fresh.move(to: p) }
            }
            drawing = true
        }
        edged(old, width: line, opacity: opacity, in: context)
        var glow = context
        glow.opacity = opacity
        glow.drawLayer { layer in
            layer.addFilter(.blur(radius: line * 1.6))
            layer.stroke(fresh, with: .color(accent), style: StrokeStyle(lineWidth: line * 3, lineCap: .round))
        }
        glow.stroke(fresh, with: .color(accent), style: StrokeStyle(lineWidth: line * 1.2, lineCap: .round, lineJoin: .round))

        // The dot at now: filled while voiced, a ring while not.
        let headY = live.cents.map(y) ?? rect.midY
        let r = line * 2.2
        var dot = context
        dot.opacity = opacity
        let disc = Path(ellipseIn: CGRect(x: nowX - r, y: headY - r, width: 2 * r, height: 2 * r))
        if live.voiced && time - live.time < 0.3 {
            dot.fill(Path(ellipseIn: CGRect(x: nowX - r - line, y: headY - r - line, width: 2 * (r + line), height: 2 * (r + line))),
                     with: .color(.white))
            dot.fill(disc, with: .color(accent))
        } else {
            dot.stroke(disc, with: .color(colours.unsungEdge), lineWidth: line * 2)
            dot.stroke(disc, with: .color(.white.opacity(0.85)), lineWidth: line)
        }

        // Pop-ups rise from the dot, side by side when two arrive together.
        let due = live.events.filter { time - $0.time >= 0 && time - $0.time < Timing.popup }
        for (index, event) in due.enumerated() {
            let age = time - event.time
            let shown = Easing.smoothstep(age / 0.18) * (1 - Easing.smoothstep((age - (Timing.popup - 0.4)) / 0.4))
            let rise = CGFloat(Easing.smoothstep(age / 0.5)) * h * 0.012
            text(event.kind.title, size: h * Layout.popupSize,
                 at: CGPoint(x: nowX + CGFloat(index) * h * Layout.popupStep, y: rect.minY - h * 0.02 - rise),
                 anchor: .centre, accent: true, opacity: opacity * shown, in: context)
        }
    }

    // MARK: The card

    private func drawCard(_ context: GraphicsContext, size: CGSize, result: KaraokeScore, start: Double, opacity: Double) {
        let w = size.width, h = size.height
        let rise = CGFloat(1 - Easing.smoothstep((time - start) / 0.6)) * h * 0.02
        let counting = Easing.smoothstep((time - start - 0.35) / Timing.countUp)
        // The total, centred with its "/100".
        let total = "\(Int((Double(result.total) * counting).rounded()))"
        let totalWidth = set("\(result.total)", size: h * Layout.totalSize, label: false).width
        let outWidth = set("/100", size: h * Layout.outOfSize, label: false).width
        let x0 = w / 2 - (totalWidth + outWidth + h * 0.01) / 2
        let baseline = h * 0.40 + rise
        text(total, size: h * Layout.totalSize, at: CGPoint(x: x0 + totalWidth, y: baseline), anchor: .trailing, accent: true,
             opacity: opacity, in: context)
        text("/100", size: h * Layout.outOfSize, at: CGPoint(x: x0 + totalWidth + h * 0.01, y: baseline), opacity: opacity, in: context)
        text(KaraokeScore.label, size: h * Layout.labelSize, at: CGPoint(x: w / 2, y: h * 0.47 + rise), anchor: .centre, label: true,
             opacity: opacity * 0.95, in: context)
        // One bar per part: four, or five with Key fit.
        let nameX = w * 0.29, barX = w * 0.45, barWidth = w * 0.25, valueX = w * 0.72
        for (index, entry) in result.items.enumerated() {
            let y = h * (Layout.barsTop + Layout.barsPitch * CGFloat(index)) + rise
            let appear = opacity * Easing.smoothstep((time - start - 0.2 - 0.1 * Double(index)) / 0.4)
            text(entry.name, size: h * Layout.itemSize, at: CGPoint(x: nameX, y: y), opacity: appear, in: context)
            bar(CGRect(x: barX, y: y - h * 0.03, width: barWidth, height: h * 0.026), share: entry.item.share * counting,
                opacity: appear, in: context)
            text("\(Int((entry.item.points * counting).rounded()))/\(Int(entry.item.outOf.rounded()))", size: h * 0.036,
                 at: CGPoint(x: valueX, y: y), opacity: appear, in: context)
        }
    }

    private func bar(_ rect: CGRect, share: Double, opacity: Double, in context: GraphicsContext) {
        var c = context
        c.opacity = opacity
        let r = rect.height / 2
        let outline = Path(roundedRect: rect, cornerRadius: r)
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.35), radius: r * 0.6, x: 0, y: r * 0.2))
            layer.stroke(outline, with: .color(colours.unsungEdge), lineWidth: r * 0.7)
        }
        c.fill(outline, with: .color(colours.unsungEdge.opacity(0.45)))
        if share > 0.001 {
            let filled = CGRect(x: rect.minX, y: rect.minY, width: max(rect.height, rect.width * CGFloat(min(1, share))),
                                height: rect.height)
            c.fill(Path(roundedRect: filled, cornerRadius: r), with: .color(accent))
            c.stroke(Path(roundedRect: filled, cornerRadius: r), with: .color(.white), lineWidth: r * 0.32)
        }
        c.stroke(outline, with: .color(.white.opacity(0.9)), lineWidth: r * 0.18)
    }
}

/// The score over the karaoke stage: feeds the scorer the stage's lines and
/// song time each frame, and draws its live ribbon and end card. Observes
/// the model on its own, so its many updates redraw only this view.
struct KaraokeScoreLayer: View {
    let lines: [LyricsFetcher.Line]
    let song: String
    let time: Double
    let playing: Bool
    var accent: Color = KaraokeColours.karaokeBlue
    let font: (CGFloat) -> CTFont
    let labelFont: (CGFloat) -> CTFont
    var topInset: CGFloat = 0
    let cache: KaraokeTextCache
    @ObservedObject private var model = KaraokeScoringModel.shared

    /// Whether the score is moving at `time`: listening, or its card is up.
    @MainActor static func moves(at time: Double) -> Bool {
        let model = KaraokeScoringModel.shared
        if case .listening = model.status { return true }
        return KaraokeScoreView.cardOpacity(time: time, cardStart: model.cardStart, hasResult: model.result != nil) > 0
    }

    var body: some View {
        // TODO(r3-ui): the note lanes for every mic (`model.live.mics`, on
        // the shared window `model.live.view`) and the one-score card
        // (`model.result.total`, who sang, the ranking). Until then: Mic 1's
        // trail as before, and the first singer's breakdown on the card
        // (with one mic, its total is the song's score).
        KaraokeScoreView(live: model.live.first, result: model.result?.singers.first?.score,
                         cardStart: model.cardStart, time: time,
                         accent: accent, font: font, labelFont: labelFont, topInset: topInset, cache: cache)
            .onAppear { model.update(song: song, lines: lines, time: time, playing: playing) }
            .onChange(of: time) { _, now in model.update(song: song, lines: lines, time: now, playing: playing) }
            .onChange(of: playing) { _, now in model.update(song: song, lines: lines, time: time, playing: now) }
    }
}
