import CoreText
import SwiftUI

// MARK: - Karaoke scoring on screen: the live strip (B, one shared grid)
//
// Picked in work/karaoke-mode-renders/round2/score-notes/round2c (B shared)
// with round 2e's change: no names while singing. Every mic's pitch on one
// note grid, 2.5 octaves tall, leaning 7° at the left of the picture and
// following the voices (`KaraokeViewFollow`, the engine's). Each mic is
// only its colour (`KaraokeMicSwatch`): its held notes as bars on their
// lanes, a thin line for the rest, a head dot just behind "now" (where the
// line ends, `KaraokeVoiceLag`) and its note ("G3")
// beside it. A voice outside the window shows as a chevron on the edge it
// left by, with its note. When the song's tune is known ahead
// (`KaraokeLiveBoard.guide`), "now" moves towards the middle and its notes
// come in from the right as pale bars on their lanes. Otherwise the song's
// own melody as heard (`reference`) runs under the trails as a faint white
// line. A pure function of the board and the song time.

struct KaraokeStripDrawing {
    let board: KaraokeLiveBoard
    /// Song time now.
    let time: Double
    /// Appear and leave (`KaraokeStripTimeline.presence`).
    var opacity: Double = 1
    /// px at 1080p (the slide in and out).
    var offset: Double = 0
    var reduced = false
    /// The lyric face (heavy), for the head notes and pop-ups.
    let font: (CGFloat) -> CTFont
    let cache: KaraokeTextCache

    // MARK: Layout (shares of the layer's width w and height h)

    enum Layout {
        /// The strip: `left`·w to `right`·w, `top`·h to `bottom`·h, leaning
        /// right by `lean` degrees (a shear about its foot).
        static let left: CGFloat = 0.035
        static let right: CGFloat = 0.33
        static let top: CGFloat = 0.05
        static let bottom: CGFloat = 0.615
        static let lean = 7.0
        /// "Now" along the strip, and the seconds shown.
        static let now: CGFloat = 0.84
        /// "Now" when the notes ahead are known: the same speed, about two
        /// seconds behind and three ahead.
        static let guidedNow: CGFloat = 0.42
        /// The notes ahead: their fill, sung past and still to come.
        static let guidePast = 0.16
        static let guideAhead = 0.42
        static let seconds = 4.0
        /// The note names' gutter (share of h).
        static let gutter: CGFloat = 0.055
        /// Line width (share of h, at least 2 pt).
        static let line: CGFloat = 0.0032
        /// The part of a trail lit as "being sung" (s).
        static let fresh = 0.45
        /// Head dot radius, in line widths.
        static let head: CGFloat = 2.3
        /// The head note: size (share of h), gap after the head (px at 1080p),
        /// and how far apart two notes are kept (share of h).
        static let noteSize: CGFloat = 0.026
        static let noteGap: CGFloat = 10
        static let noteSpacing: CGFloat = 0.026
        /// With the notes ahead known, the head note is lifted this much
        /// (share of h), off the bar being sung.
        static let guidedNoteLift: CGFloat = 0.03
        /// Bars: their height as a share of a lane.
        static let barShare: CGFloat = 0.8
        /// The reference melody: its opacity at full confidence, its width
        /// in line widths, and the gap (s) that breaks it.
        static let referenceOpacity = 0.34
        static let referenceWidth: CGFloat = 1.1
        static let referenceGap = 0.12
        /// Pop-ups (one mic): beside the head, stepping right and up.
        static let popupSize: CGFloat = 0.04
        static let popupStep: CGFloat = 0.2
        static let popupLift: CGFloat = 0.05
    }

    static let edge = KaraokeColours.stage().unsungEdge

    /// The song time the voices are drawn up to: a little behind now, so the
    /// notes drawn next have always come already (`KaraokeVoiceLag`). Their
    /// place along the strip stays their own.
    private var voiceTime: Double { time - board.lag }

    /// The strip's rectangle in a layer of `size` (before its lean).
    static func rect(in size: CGSize) -> CGRect {
        CGRect(x: size.width * Layout.left, y: size.height * Layout.top,
               width: size.width * (Layout.right - Layout.left), height: size.height * (Layout.bottom - Layout.top))
    }

    // MARK: Pure pieces

    /// When the newest voiced run of `trail` began, if the voice was quiet
    /// for `KaraokeStripTimeline.quiet` s before it (a voice entering).
    static func entered(_ trail: [KaraokeLiveState.Point]) -> Double? {
        guard let lastVoiced = trail.lastIndex(where: { $0.midi != nil }) else { return nil }
        var start = lastVoiced
        while start > 0, trail[start - 1].midi != nil { start -= 1 }
        let began = trail[start].time
        let before = trail[..<start].last { $0.midi != nil }
        if let before, began - before.time < KaraokeStripTimeline.quiet { return nil }
        return began
    }

    /// For a head outside `low…high`: seconds it has been outside; for one
    /// back inside: seconds since it came back. From the trail, at `now`.
    static func outside(_ trail: [KaraokeLiveState.Point], low: Double, high: Double,
                        now: Double) -> (outside: Double?, back: Double?) {
        let voiced = trail.filter { $0.midi != nil }
        guard let newest = voiced.last, let head = newest.midi else { return (nil, nil) }
        func out(_ midi: Double) -> Bool { midi > high || midi < low }
        if out(head) {
            var since = newest.time
            for point in voiced.reversed() {
                guard let midi = point.midi, out(midi) else { break }
                since = point.time
            }
            return (max(0, now - since), nil)
        }
        let last = voiced.last { $0.midi.map(out) ?? false }
        return (nil, last.map { max(0, now - $0.time) })
    }

    // MARK: Drawing

    func draw(_ context: GraphicsContext, size: CGSize) {
        guard opacity > 0.002 else { return }
        let mics = board.mics.map { mic -> KaraokeMicLive in
            var mic = mic
            mic.state.trail = KaraokeSteadyTrail.cut(KaraokeSteadyTrail.steady(mic.state.trail), at: voiceTime)
            return mic
        }
        let h = size.height
        let s = h / 1080
        var base = context
        base.opacity = opacity
        base.translateBy(x: CGFloat(offset) * s, y: 0)
        let whole = Self.rect(in: size)
        let k = CGFloat(tan(Layout.lean * .pi / 180))
        var leaned = base
        leaned.concatenate(CGAffineTransform(a: 1, b: 0, c: -k, d: 1, tx: k * whole.maxY, ty: 0))
        let span = KaraokeViewFollow.span
        let centre = board.view.centre(at: voiceTime)
        let lane = whole.height / CGFloat(span)
        let gutter = h * Layout.gutter
        let plot = CGRect(x: whole.minX + gutter, y: whole.minY, width: whole.width - gutter, height: whole.height)
        let guided = board.guide != nil
        let nowX = whole.minX + whole.width * (guided ? Layout.guidedNow : Layout.now)
        let speed = (whole.width * Layout.now - gutter) / CGFloat(Layout.seconds)
        let line = max(2, h * Layout.line)
        func y(_ midi: Double) -> CGFloat { whole.midY - CGFloat(midi - centre) * lane }
        func x(_ t: Double) -> CGFloat { nowX - CGFloat(time - t) * speed }
        // Labels and notes upright at their leaned place.
        func place(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + (whole.maxY - p.y) * k, y: p.y) }

        drawLanes(leaned, rect: whole, centre: centre, span: span, lane: lane, y: y)
        drawLabels(base, rect: whole, centre: centre, span: span, lane: lane, h: h, y: y, place: place)

        var plotContext = leaned
        plotContext.clip(to: Path(plot.insetBy(dx: 0, dy: -1)))
        if let guide = board.guide {
            drawGuide(plotContext, guide, lane: lane, x: x, y: y)
        } else {
            drawReference(plotContext, line: line, y: y, x: x)
        }
        for mic in mics {
            drawTrail(plotContext, mic: mic, lane: lane, line: line, y: y, x: x)
        }

        var nowLine = Path()
        nowLine.move(to: CGPoint(x: nowX, y: whole.minY - lane * 0.3))
        nowLine.addLine(to: CGPoint(x: nowX, y: whole.maxY + lane * 0.3))
        edged(leaned, nowLine, width: line * 0.5, colour: .white.opacity(0.9), opacity: 0.8)

        drawHeads(base, mics: mics, leaned: leaned, rect: whole, centre: centre, span: span, lane: lane, line: line, nowX: x(voiceTime),
                  h: h, s: s, y: y, place: place)
    }

    /// Lanes: the sharps' rows a shade darker, a hairline between rows, a
    /// firmer one under each C; the strip's top and bottom fade at the sides.
    private func drawLanes(_ context: GraphicsContext, rect: CGRect, centre: Double, span: Double, lane: CGFloat,
                           y: (Double) -> CGFloat) {
        var lanes = context
        lanes.clip(to: Path(rect))
        let lowNote = Int((centre - span / 2).rounded(.down)), highNote = Int((centre + span / 2).rounded(.up))
        for note in lowNote...highNote {
            let row = CGRect(x: rect.minX, y: y(Double(note)) - lane / 2, width: rect.width, height: lane)
            if KaraokeNoteName.isSharp(note) { lanes.fill(Path(row), with: .color(.black.opacity(0.07))) }
            var rule = Path()
            rule.move(to: CGPoint(x: rect.minX, y: row.maxY))
            rule.addLine(to: CGPoint(x: rect.maxX, y: row.maxY))
            let isC = KaraokeNoteName.pitchClass(note) == 0
            lanes.stroke(rule, with: .color(Self.edge.opacity(isC ? 0.45 : 0.16)), lineWidth: isC ? 2.4 : 1.4)
            lanes.stroke(rule, with: .color(.white.opacity(isC ? 0.42 : 0.10)), lineWidth: isC ? 1.2 : 0.7)
        }
        let fade = Gradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0.55), .white.opacity(0)])
        for edgeY in [rect.minY, rect.maxY] {
            var rule = Path()
            rule.move(to: CGPoint(x: rect.minX, y: edgeY))
            rule.addLine(to: CGPoint(x: rect.maxX, y: edgeY))
            lanes.stroke(rule, with: .linearGradient(fade, startPoint: CGPoint(x: rect.minX, y: 0),
                                                     endPoint: CGPoint(x: rect.maxX, y: 0)), lineWidth: 1.5)
        }
    }

    /// Note names in the gutter: C, E and G large, the rest small and faint.
    private func drawLabels(_ context: GraphicsContext, rect: CGRect, centre: Double, span: Double, lane: CGFloat,
                            h: CGFloat, y: (Double) -> CGFloat, place: (CGPoint) -> CGPoint) {
        let size = min(lane * 0.92, h * 0.024)
        let lowNote = Int((centre - span / 2).rounded(.down)), highNote = Int((centre + span / 2).rounded(.up))
        for note in lowNote...highNote {
            let cy = y(Double(note))
            guard cy > rect.minY + lane * 0.3, cy < rect.maxY - lane * 0.3 else { continue }
            let pc = KaraokeNoteName.pitchClass(note)
            let big = [0, 4, 7].contains(pc)
            Self.drawNoteLabel(context, note, size: max(8, size * (big ? 1 : 0.62)),
                               weight: pc == 0 ? .heavy : big ? .bold : .medium,
                               opacity: big ? 1 : (KaraokeNoteName.isSharp(note) ? 0.5 : 0.64),
                               at: place(CGPoint(x: rect.minX + 4, y: cy)))
        }
    }

    /// A note name, its ♯ drawn as a path (two upright stems, two thick bars
    /// rising to the right), so it can't read as "#" at any size or lean.
    static func drawNoteLabel(_ context: GraphicsContext, _ note: Int, size: CGFloat, weight: Font.Weight,
                              opacity: Double, at point: CGPoint) {
        let letter = ["C", "C", "D", "D", "E", "F", "F", "G", "G", "A", "A", "B"][KaraokeNoteName.pitchClass(note)]
        let font = Font.system(size: size, weight: weight, design: .rounded)
        let colour = Color.white.opacity(opacity)
        var c = context
        c.addFilter(.shadow(color: .black.opacity(0.9), radius: 1.6, x: 0, y: 0.6))
        let first = c.resolve(Text(letter).font(font).foregroundColor(colour))
        let firstWidth = first.measure(in: CGSize(width: 1000, height: 1000)).width
        c.draw(first, at: point, anchor: .leading)
        var x = point.x + firstWidth
        if KaraokeNoteName.isSharp(note) {
            let g = size * 0.62, top = point.y - size * 0.5, left = x + size * 0.06
            var stems = Path(), bars = Path()
            stems.move(to: CGPoint(x: left + g * 0.32, y: top))
            stems.addLine(to: CGPoint(x: left + g * 0.32, y: top + g * 1.05))
            stems.move(to: CGPoint(x: left + g * 0.68, y: top - g * 0.08))
            stems.addLine(to: CGPoint(x: left + g * 0.68, y: top + g * 0.97))
            for dy in [g * 0.36, g * 0.74] {
                bars.move(to: CGPoint(x: left, y: top + dy + g * 0.1))
                bars.addLine(to: CGPoint(x: left + g, y: top + dy - g * 0.12))
            }
            c.stroke(stems, with: .color(colour), lineWidth: max(1, size * 0.075))
            c.stroke(bars, with: .color(colour), style: StrokeStyle(lineWidth: max(1.4, size * 0.15), lineCap: .butt))
            x = left + g + size * 0.06
        }
        let octave = KaraokeNoteName.octave(note)
        c.draw(c.resolve(Text("\(octave)").font(font).foregroundColor(colour)), at: CGPoint(x: x, y: point.y), anchor: .leading)
    }

    /// The notes known ahead: pale bars on their lanes, dimmer once past
    /// "now" (a note being sung is split there).
    private func drawGuide(_ context: GraphicsContext, _ notes: [KaraokeTuneNote], lane: CGFloat, x: (Double) -> CGFloat,
                           y: (Double) -> CGFloat) {
        let height = lane * Layout.barShare
        for note in notes {
            let left = x(note.start), width = max(height * 0.6, x(note.end) - left - 1)
            let bar = CGRect(x: left, y: y(note.midi.rounded()) - height / 2, width: width, height: height)
            let shape = Path(roundedRect: bar, cornerRadius: min(height, width) / 2)
            for past in [true, false] {
                let half = past ? CGRect(x: bar.minX, y: bar.minY, width: max(0, x(time) - bar.minX), height: bar.height)
                    : CGRect(x: max(bar.minX, x(time)), y: bar.minY, width: max(0, bar.maxX - max(bar.minX, x(time))), height: bar.height)
                guard half.width > 0 else { continue }
                var c = context
                c.clip(to: Path(half))
                c.fill(shape, with: .color(.white.opacity(past ? Layout.guidePast : Layout.guideAhead)))
            }
        }
    }

    /// The song's melody, faint white, under the singers' trails: each
    /// step as strong as its confidence, broken where there is no point.
    private func drawReference(_ context: GraphicsContext, line: CGFloat, y: (Double) -> CGFloat, x: (Double) -> CGFloat) {
        let points = board.reference.filter { $0.time >= time - Layout.seconds - 0.2 && $0.time <= time }
        guard points.count > 1 else { return }
        let width = max(1.5, line * Layout.referenceWidth)
        for (a, b) in zip(points, points.dropFirst())
        where b.time - a.time <= Layout.referenceGap && !KaraokeSteadyTrail.leaps(a.midi, b.midi) {
            let strength = Layout.referenceOpacity * min(1, max(0, (a.confidence + b.confidence) / 2))
            guard strength > 0.01 else { continue }
            var step = Path()
            step.move(to: CGPoint(x: x(a.time), y: y(a.midi)))
            step.addLine(to: CGPoint(x: x(b.time), y: y(b.midi)))
            context.stroke(step, with: .color(.white.opacity(strength)),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
    }

    /// One mic: its held notes as bars, a thin line for the rest, the part
    /// being sung glowing; all in its colour.
    private func drawTrail(_ context: GraphicsContext, mic: KaraokeMicLive, lane: CGFloat, line: CGFloat,
                           y: (Double) -> CGFloat, x: (Double) -> CGFloat) {
        let trail = mic.state.trail
        guard trail.count > 1 else { return }
        let colour = KaraokeMicSwatch.colour(index: mic.index)
        let bars = KaraokeHeldNotes.bars(trail)
        var inBar = [Bool](repeating: false, count: trail.count)
        for bar in bars { for k in bar.first...bar.last { inBar[k] = true } }
        var thin = Path(), fresh = Path()
        var drawing = false
        for k in trail.indices {
            guard let m = trail[k].midi else { drawing = false; continue }
            // A leap is two notes: never a line up or down the lanes between them.
            let leapt = k > 0 && trail[k - 1].midi.map { KaraokeSteadyTrail.leaps($0, m) } ?? false
            if leapt { drawing = false }
            let p = CGPoint(x: x(trail[k].time), y: y(m))
            let isFresh = voiceTime - trail[k].time < Layout.fresh
            if inBar[k] {
                if drawing { thin.addLine(to: p); if isFresh { fresh.addLine(to: p) } }
                drawing = false
                continue
            }
            if !drawing {
                if k > 0, !leapt, inBar[k - 1], let previous = trail[k - 1].midi {
                    let q = CGPoint(x: x(trail[k - 1].time), y: y(previous))
                    thin.move(to: q)
                    thin.addLine(to: p)
                } else {
                    thin.move(to: p)
                }
                fresh.move(to: p)
            } else {
                thin.addLine(to: p)
                if isFresh { fresh.addLine(to: p) } else { fresh.move(to: p) }
            }
            drawing = true
        }
        let thinWidth = max(1.5, line * 0.62)
        let height = lane * Layout.barShare
        for bar in bars {
            let end = min(bar.end, voiceTime)
            let rect = CGRect(x: x(bar.start), y: y(Double(bar.lane)) - height / 2,
                              width: max(height, x(end) - x(bar.start)), height: height)
            let isFresh = voiceTime - end < Layout.fresh
            let shape = Path(roundedRect: rect, cornerRadius: rect.height / 2)
            let c = context
            c.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.4), radius: line, x: 0, y: line * 0.3))
                layer.fill(shape, with: .color(isFresh ? .white : Self.edge))
            }
            let inner = Path(roundedRect: rect.insetBy(dx: line * 0.55, dy: line * 0.55),
                             cornerRadius: (rect.height - line * 1.1) / 2)
            if isFresh {
                c.drawLayer { layer in
                    layer.addFilter(.blur(radius: line * 2))
                    layer.fill(shape, with: .color(colour.opacity(0.8)))
                }
                c.fill(inner, with: .color(colour))
            } else {
                c.fill(inner, with: .color(colour))
                c.stroke(inner, with: .color(.white.opacity(0.75)), lineWidth: 1)
            }
        }
        let c = context
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.35), radius: thinWidth, x: 0, y: thinWidth * 0.3))
            layer.stroke(thin, with: .color(Self.edge),
                         style: StrokeStyle(lineWidth: thinWidth * 2.6, lineCap: .round, lineJoin: .round))
        }
        c.stroke(thin, with: .color(colour), style: StrokeStyle(lineWidth: thinWidth, lineCap: .round, lineJoin: .round))
        c.drawLayer { layer in
            layer.addFilter(.blur(radius: line * 1.4))
            layer.stroke(fresh, with: .color(colour), style: StrokeStyle(lineWidth: line * 2.4, lineCap: .round))
        }
        c.stroke(fresh, with: .color(colour), style: StrokeStyle(lineWidth: thinWidth * 1.3, lineCap: .round, lineJoin: .round))
    }

    /// Heads at "now", with their note; chevrons for voices outside.
    private func drawHeads(_ base: GraphicsContext, mics: [KaraokeMicLive], leaned: GraphicsContext, rect: CGRect, centre: Double, span: Double,
                           lane: CGFloat, line: CGFloat, nowX: CGFloat, h: CGFloat, s: CGFloat,
                           y: (Double) -> CGFloat, place: (CGPoint) -> CGPoint) {
        let low = centre - span / 2, high = centre + span / 2
        var placed: [CGFloat] = []
        for mic in mics {
            let colour = KaraokeMicSwatch.colour(index: mic.index)
            let state = mic.state
            let recent = state.trail.last { $0.midi != nil && voiceTime - $0.time < 0.3 }
            let head = recent?.midi
            let voiced = recent.map { voiceTime - $0.time < 0.05 } ?? false
            let away = Self.outside(state.trail, low: low, high: high, now: voiceTime)
            let chevron = KaraokeStripTimeline.chevron(outside: away.outside, back: away.back, reduced: reduced)
            if chevron > 0.002, let note = away.outside != nil ? head : state.trail.last(where: { $0.midi.map { $0 > high || $0 < low } ?? false })?.midi {
                drawChevron(base, leaned: leaned, rect: rect, lane: lane, nowX: nowX, h: h, up: note > centre,
                            note: note, colour: colour, opacity: chevron, place: place)
            }
            if let head, head > high || head < low { continue }
            let headY = Self.restingY(state.trail, rect: rect, y: y)
            let entered = Self.entered(state.trail).map { voiceTime - $0 }
            let scale = CGFloat(KaraokeStripTimeline.pop(age: entered, reduced: reduced))
            let r = line * Layout.head * scale
            let dot = leaned
            let disc = Path(ellipseIn: CGRect(x: nowX - r, y: headY - r, width: 2 * r, height: 2 * r))
            if voiced {
                dot.fill(Path(ellipseIn: CGRect(x: nowX - r - line, y: headY - r - line, width: 2 * (r + line),
                                                height: 2 * (r + line))), with: .color(.white))
                dot.fill(disc, with: .color(colour))
            } else {
                dot.stroke(disc, with: .color(Self.edge), lineWidth: line * 2)
                dot.stroke(disc, with: .color(.white.opacity(0.85)), lineWidth: line)
            }
            guard let head else { continue }
            var noteY = headY
            for other in placed where abs(other - noteY) < h * Layout.noteSpacing {
                noteY = other + (noteY >= other ? 1 : -1) * h * Layout.noteSpacing
            }
            placed.append(noteY)
            tag(base, KaraokeNoteName.name(midi: head), colour: colour, size: h * Layout.noteSize,
                at: place(CGPoint(x: nowX + r + Layout.noteGap * s, y: noteY - (board.guide == nil ? 0 : h * Layout.guidedNoteLift))),
                opacity: Double(min(1, scale)))
        }
        // One mic: "Long tone" and "Vibrato" rise beside its head.
        guard mics.count == 1, let mic = mics.first else { return }
        let headY = mic.state.trail.last(where: { $0.midi != nil && voiceTime - $0.time < 0.3 })?.midi.map(y) ?? Self.restingY(mic.state.trail, rect: rect, y: y)
        let due = mic.state.events.filter { voiceTime - $0.time >= 0 && voiceTime - $0.time < 1.8 }
        for (n, event) in due.enumerated() {
            let age = voiceTime - event.time
            let shown = reduced ? Easing.smoothstep(age / KaraokeMotion.reducedFade) * (1 - Easing.smoothstep((age - 1.6) / 0.18))
                : Easing.smoothstep(age / 0.18) * (1 - Easing.smoothstep((age - 1.4) / 0.4))
            let rise = reduced ? 0 : CGFloat(Easing.smoothstep(age / 0.5)) * h * 0.012
            let set = cache.text(event.kind.title, words: [], start: 0, end: 1, size: (h * Layout.popupSize).rounded(), font: font)
            let p = place(CGPoint(x: nowX + h * Layout.popupStep * CGFloat(n + 1),
                                  y: headY - h * Layout.popupLift * CGFloat(n + 1) - rise))
            KaraokePainter.draw(set, at: CGPoint(x: p.x - set.width / 2, y: p.y), scale: 1, opacity: shown,
                                wipe: set.width + set.size * 4,
                                colours: .stage(sung: KaraokeMicSwatch.colour(index: mic.index)), in: base)
        }
    }

    /// Where a mic's dot sits: on its newest note, and there still through a
    /// breath (inside the strip); the middle before it has sung.
    static func restingY(_ trail: [KaraokeLiveState.Point], rect: CGRect, y: (Double) -> CGFloat) -> CGFloat {
        guard let note = trail.last(where: { $0.midi != nil })?.midi else { return rect.midY }
        return min(rect.maxY, max(rect.minY, y(note)))
    }

    private func drawChevron(_ base: GraphicsContext, leaned: GraphicsContext, rect: CGRect, lane: CGFloat, nowX: CGFloat,
                             h: CGFloat, up: Bool, note: Double, colour: Color, opacity: Double,
                             place: (CGPoint) -> CGPoint) {
        let edgeY = up ? rect.minY : rect.maxY
        let size = lane * 0.55 + 4
        var chevron = Path()
        chevron.move(to: CGPoint(x: nowX - size, y: edgeY + (up ? size * 0.9 : -size * 0.9)))
        chevron.addLine(to: CGPoint(x: nowX, y: edgeY))
        chevron.addLine(to: CGPoint(x: nowX + size, y: edgeY + (up ? size * 0.9 : -size * 0.9)))
        chevron.closeSubpath()
        var c = leaned
        c.opacity = opacity
        c.fill(chevron, with: .color(colour))
        c.stroke(chevron, with: .color(.white), lineWidth: 1.5)
        tag(base, KaraokeNoteName.name(midi: note), colour: colour, size: h * 0.022,
            at: place(CGPoint(x: nowX + size + 8, y: edgeY + (up ? size * 0.5 : -size * 0.5))), opacity: opacity)
    }

    /// A note in the lyric face, in `colour` with a white edge (the mic's
    /// colour drawn exactly as picked), vertically centred on `point`.
    private func tag(_ context: GraphicsContext, _ string: String, colour: Color, size: CGFloat, at point: CGPoint,
                     opacity: Double) {
        let set = cache.text(string, words: [], start: 0, end: 1, size: max(8, size.rounded()), font: font)
        KaraokePainter.draw(set, at: CGPoint(x: point.x, y: point.y + size * 0.36), scale: 1, opacity: opacity,
                            wipe: set.width + size * 4, colours: .stage(sung: colour), in: context)
    }

    private func edged(_ context: GraphicsContext, _ path: Path, width: CGFloat, colour: Color, opacity: Double) {
        var c = context
        c.opacity *= opacity
        let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.35), radius: width, x: 0, y: width * 0.3))
            layer.stroke(path, with: .color(Self.edge), style: round(width * 2.6))
        }
        c.stroke(path, with: .color(colour), style: round(width))
    }
}
