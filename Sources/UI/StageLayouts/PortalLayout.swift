import SwiftUI

// Portal: one of the six stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift and StageType.swift.
//
// A window in the song's own colours, and the word being sung is always the
// one inside: white there and a little larger, as under a lens, and pale
// outside it. Its colours are the album's, drifting slowly and turning to
// the next of them at each word. How the words and the window meet changes
// from line to line (`PortalWay`): the line glides through it, or runs up
// through it word under word, or stands still while the window goes along
// it. It opens to each word's size, runs long while it moves and swells while
// a word is held. In a run the next line comes up into the same window
// (`StageCarry`). (The owner, 24 Dec 2026: the album cover behind the words,
// as it was, "is a bit jank and its also just the same thing all the time".)

/// How a line and Portal's window meet.
enum PortalWay: CaseIterable {
    /// The line glides through the window; runs up through it; or stands, and
    /// the window goes along it.
    case glide, reel, travel

    /// Neighbouring lines never meet it the same way.
    static func forLine(_ seed: Int) -> PortalWay {
        let order: [PortalWay] = [.glide, .travel, .reel, .glide, .reel, .travel]
        return order[(seed % 6 + 6) % 6]
    }
    /// The window stays in the middle of the stage, so the next line can take it over.
    var centred: Bool { self != .travel }
}

extension StageMotion {
    /// The strip starts towards a word this far ahead of it.
    static let portalLead = 0.2
    static let portalPace = 13.0, portalDamping = 0.8

    /// The strip's move to a word sung `gap` after the one before: a quick
    /// word is reached sooner, from no earlier than half-way through the last.
    static func portalStep(_ start: Double, gap: Double, at time: Double) -> Double {
        let quick = min(2, max(1, 0.36 / max(0.05, gap)))
        return StageCurve.settle(time - start + min(portalLead, gap * 0.5), portalPace * quick, damping: portalDamping)
    }
}

extension StageLyricView {
    /// Portal's entry point, called by the dispatcher (`StageLyricView.layout`).
    func portalBody(runs: [StageRun], shown: [StageRun]) -> some View {
        PortalStage(line: self, runs: runs, shown: shown)
    }

    /// The shared dissolve between steps: the window stands at the newest word.
    static let portalOwnsReduceMotion = false

    /// The strip at `time`: each word's middle and width along it, and how far
    /// it has gone (in words, and in points).
    struct PortalStrip: Equatable {
        var middles: [CGFloat], widths: [CGFloat]
        /// 0 at the first word, each later one adding its step.
        var steps: [Double]

        func along(_ values: [CGFloat]) -> CGFloat {
            guard var place = values.first else { return 0 }
            for k in steps.indices { place += (values[k + 1] - values[k]) * CGFloat(steps[k]) }
            return place
        }
        var place: Double { steps.reduce(0, +) }
    }

    static func portalStrip(_ runs: [StageRun], widths: [CGFloat], gap: CGFloat, backwards: Bool, at time: Double) -> PortalStrip {
        var pen: CGFloat = 0
        let middles: [CGFloat] = widths.map { width in
            defer { pen += width + gap }
            return (pen + width / 2) * (backwards ? -1 : 1)
        }
        let steps = zip(runs, runs.dropFirst()).map { before, run in StageMotion.portalStep(run.start, gap: run.start - before.start, at: time) }
        return PortalStrip(middles: middles, widths: widths, steps: steps)
    }

    /// Portal's colours for `palette`, `turn` of them round: deep enough for
    /// white type on any of them (4.5:1).
    static func portalColour(_ palette: [OKLab], _ turn: Double) -> OKLab {
        guard !palette.isEmpty else { return OKLab(l: 0.45, a: 0, b: 0) }
        let low = turn.rounded(.down), share = Easing.smoothstep(turn - low), n = palette.count
        func tone(_ k: Int) -> OKLab {
            let c = palette[(k % n + n) % n]
            return OKLab(l: min(0.5, max(0.38, c.l * 0.68)), chroma: min(0.15, c.chroma), hue: c.hue)
        }
        let a = tone(Int(low)), b = tone(Int(low) + 1)
        return OKLab(l: a.l + (b.l - a.l) * share, a: a.a + (b.a - a.a) * share, b: a.b + (b.b - a.b) * share)
    }
}

/// Portal's stage.
struct PortalStage: View {
    let line: StageLyricView
    let runs: [StageRun]
    let shown: [StageRun]

    private var time: Double { line.time }
    private var stage: CGSize { line.stageSize }
    private var way: PortalWay { .forLine(line.seed) }

    /// Where everything stands: the words from the middle of the stage, and the window.
    private struct Scene {
        var places: [CGPoint], window: CGPoint
        var size: CGFloat, step: CGFloat, base: CGFloat
    }

    var body: some View {
        let still = line.reduceMotion, carry = line.carry
        let size = min(line.unit * 2.55, stage.height * 0.2)
        let identity = LyricFontIdentity(settings: line.settings)
        // (No word wider than the window can open.)
        let boxes = runs.map { line.box($0, face: identity) }
        let widest = boxes.map(\.advance).max() ?? 100
        let type = min(size, (stage.width * 0.86 - size) / Self.lens / max(1, widest) * 100)
        let backwards = runs.first.map { LyricScript.isRightToLeft($0.text) } ?? false
        let widths = boxes.map { $0.advance / 100 * type }
        let strip: (Double) -> StageLyricView.PortalStrip = { t in
            var strip = StageLyricView.portalStrip(runs, widths: widths, gap: size * (way == .travel ? 0.5 : 0.98), backwards: backwards, at: t)
            if still { for k in strip.steps.indices { strip.steps[k] = k + 1 < shown.count ? 1 : 0 } }
            return strip
        }
        let now = strip(time), before = strip(time - 1.0 / 60)
        let along = now.along(now.middles)
        let run: Double = still || way == .reel ? 0 : min(1, Double(abs(along - before.along(before.middles)) / (size * 0.2)))
        let held: Double = still ? 0 : runs.map { StageCurve.hold($0, at: time) }.max() ?? 0
        // The window is the last line's or the next one's as well only
        // between lines that keep it in the middle.
        let from = carry?.incoming.map { StageMotion.portalHandover($0) }, to = carry?.outgoing.map { StageMotion.portalHandover($0) }
        let taken = from != nil && way.centred && PortalWay.forLine(line.seed - 1).centred
        let given = to != nil && way.centred && PortalWay.forLine(line.seed + 1).centred
        let first = runs.first?.start ?? 0
        let turn: Double = still ? 1 : from.map { StageCurve.spring(time - $0, 10) } ?? 1
        let opened: Double = still || taken ? 1 : StageCurve.settle(time - (from ?? first - StageMotion.portalLead), 13, damping: 0.75)
        let rise: Double = still ? 0 : to.map { StageCurve.spring(time - $0, 10) } ?? 0
        let closing: Double = to == nil ? Easing.smoothstep((time - line.exitStart) / 0.42) : 0
        let shut: Double = given || to == nil ? 0 : Easing.smoothstep((time - to! + 0.06) / 0.2)
        let mine = given ? time < to! : shut < 1
        let begun = from.map { time >= $0 } ?? true
        let lens = Self.lens + 0.05 * CGFloat(held)
        let reads = runs.contains { StageLyricView.reading(of: $0, in: line.readings) != nil }
        let last = taken ? carry?.incoming.map(\.lastWord).flatMap { $0.isEmpty ? nil : $0 } : nil
        let lastWide = last.map { line.lastBox($0, face: identity).advance / 100 * type } ?? 0
        let word = now.along(now.widths), open = last == nil ? word : lastWide * CGFloat(1 - turn) + word * CGFloat(turn)
        let tall = size * (reads ? 2.4 : 2.05)
        let stretch: CGFloat = CGFloat(run) * size * 0.4, swell: CGFloat = CGFloat(held) * size * 0.35
        let wide: CGFloat = open * lens + size * 0.85 + stretch + swell
        let squash: Double = 1 - 0.1 * run, growth: Double = 1 + 0.1 * held
        let high: CGFloat = tall * CGFloat(squash * growth)
        let scene = scene(now, along: along, size: type, step: tall, base: type * (reads ? 0.16 : 0.35))
        let corner = Self.corner(way, size: size, tall: tall), was = Self.corner(.forLine(line.seed - 1), size: size, tall: tall)
        let window = RoundedRectangle(cornerRadius: taken ? was * CGFloat(1 - turn) + corner * CGFloat(turn) : corner, style: .continuous)
        let there: Double = max(0, opened * (1 - closing) * (1 - shut))
        // The sung word in an action moves past the window's edges.
        let live = min(runs.count - 1, max(0, still ? self.shown.count - 1 : Int((now.place + 0.5).rounded(.down))))
        let free: CGFloat = { () -> CGFloat in
            guard runs.indices.contains(live), line.moves(runs[live]) else { return 0 }
            let opens: Double = Easing.smoothstep((time - runs[live].start - 0.02) / 0.16)
            guard live + 1 < runs.count else { return CGFloat(opens) }
            let closes: Double = Easing.smoothstep((time - runs[live + 1].start + StageMotion.portalLead) / 0.12)
            return CGFloat(opens * (1 - closes))
        }()
        ZStack {
            words(scene, widths: now.widths, up: turn - 1 + rise, inside: false, boxes: boxes, scale: 1)
                .opacity(max(0, 1 - 2 * abs(turn - 1 + rise)) * (begun ? 1 : 0))
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                           .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .padding(.vertical, -stage.height)
                }
            if mine, begun {
                ZStack {
                    glass(now.place)
                        .frame(width: wide, height: high).clipShape(window)
                        .overlay {
                            window.strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.05), .white.opacity(0.16)],
                                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(1, size * 0.011))
                        }
                        .shadow(color: .black.opacity(0.34), radius: size * 0.19, y: size * 0.1)
                        .offset(x: scene.window.x, y: scene.window.y)
                    ZStack {
                        if let last, turn < 0.99 {
                            Text(last).font(line.font(type * Self.lens, hero: true, id: 0)).lineLimit(1).fixedSize()
                                .foregroundStyle(textColour).offset(y: -CGFloat(turn) * tall)
                        }
                        words(scene, widths: now.widths, up: turn - 1, inside: true, boxes: boxes, scale: lens, alone: free > 0 ? live : nil)
                    }
                    .frame(width: stage.width, height: stage.height)
                    .mask {
                        window.frame(width: wide + free * size * 4.8, height: high + free * size * 4.8)
                            .offset(x: scene.window.x, y: scene.window.y)
                    }
                }
                .scaleEffect(still ? 1 : 0.7 + 0.3 * CGFloat(there), anchor: UnitPoint(x: 0.5 + scene.window.x / max(1, stage.width), y: 0.5))
                .opacity(min(1, there * 1.6))
            }
        }
        .frame(width: stage.width, height: stage.height)
        .opacity(1 - closing)
    }

    /// Rounder where it goes along the line, squarer on a reel.
    private static func corner(_ way: PortalWay, size: CGFloat, tall: CGFloat) -> CGFloat {
        switch way { case .travel: tall * 0.5; case .reel: size * 0.26; case .glide: size * 0.44 }
    }

    /// How much larger the words are in the window.
    static let lens: CGFloat = 1.12

    private func scene(_ strip: StageLyricView.PortalStrip, along: CGFloat, size: CGFloat, step: CGFloat, base: CGFloat) -> Scene {
        switch way {
        case .glide:
            return Scene(places: strip.middles.map { CGPoint(x: $0 - along, y: 0) }, window: .zero, size: size, step: step, base: base)
        case .reel:
            let place = CGFloat(strip.place)
            return Scene(places: strip.middles.indices.map { CGPoint(x: 0, y: (CGFloat($0) - place) * step * 0.98) }, window: .zero, size: size, step: step, base: base)
        case .travel:
            // The line about the stage's middle; one too long for it gives
            // way so the window keeps off the edges.
            let ends = (strip.middles.first ?? 0, strip.middles.last ?? 0), firstWide = (strip.widths.first ?? 0) / 2, lastWide = (strip.widths.last ?? 0) / 2
            let middle = ends.0 <= ends.1 ? (ends.0 - firstWide + ends.1 + lastWide) / 2 : (ends.0 + firstWide + ends.1 - lastWide) / 2
            let whole = abs(ends.1 - ends.0) + firstWide + lastWide, x = along - middle
            let reach = stage.width * 0.26, keeps: CGFloat = whole < stage.width * 0.84 ? 0 : 1
            let pan = keeps * (x - reach * CGFloat(tanh(Double(x / reach))))
            return Scene(places: strip.middles.map { CGPoint(x: $0 - middle - pan, y: 0) }, window: CGPoint(x: x - pan, y: 0), size: size, step: step, base: base)
        }
    }

    /// With "Cutout · Highlight", a tile of its colour.
    private var solid: Bool { runs.contains { line.tiled($0) } }
    private var textColour: Color { solid ? line.ink.tileText : .white }

    /// The words, `up` rows below their places; `inside`, seen through the window.
    private func words(_ scene: Scene, widths: [CGFloat], up: Double, inside: Bool,
                       boxes: [StageTypeBox], scale: CGFloat, alone: Int? = nil) -> some View {
        let middle = CGPoint(x: stage.width / 2, y: stage.height / 2), window = scene.window
        // Inside, set at the largest the lens makes it, never enlarged.
        let set: CGFloat = inside ? Self.lens + 0.05 : 1
        let near = runs.indices.filter {
            abs(scene.places[$0].x - (inside ? window.x : 0)) - widths[$0] / 2 < stage.width * (inside ? 0.45 : 0.55)
                && abs(scene.places[$0].y) < scene.step * (inside ? 1.2 : 2.3)
        }
        let mode = line.wordByWord(runs)
        return StagePins(pins: near.map { index in
            let place = scene.places[index]
            return StagePins.Pin(x: middle.x + window.x + (place.x - window.x) * scale,
                                 y: middle.y + place.y + scene.base * scale - CGFloat(up) * scene.step, scaleX: scale / set, scaleY: scale / set)
        }) {
            ForEach(near, id: \.self) { index in
                let run = runs[index], size = scene.size * set
                let shown = line.wordShown(index, of: runs, mode: mode, waiting: inside ? 0.72 : 0.55, size: size)
                let sung = Easing.smoothstep((time - run.start + 0.04) / 0.2)
                // On a reel, the further the fainter.
                let far = Double(abs(scene.places[index].y) / scene.step)
                VStack(spacing: StageLyricView.readingGap(size)) {
                    if inside {
                        ZStack {
                            line.waitingText(run, textColour, waiting: shown.waiting, size: size).livelyLetters()
                            if StageCurve.sung(run, at: time) > 0 {
                                line.waitingText(run, textColour, waiting: 1, size: size).livelyLetters(particles: false, sweep: StageCurve.sung(run, at: time))
                                    .stageSweep(StageCurve.sung(run, at: time), text: run.text, moving: true, size: size)
                            }
                        }
                        .font(line.font(size, hero: true, id: run.id)).lineLimit(1).fixedSize()
                        .wordAction(line.accent(run), start: run.start, end: run.end, time: time, size: size, glow: textColour)
                        .environment(\.lyricActionOnCard, solid)
                        .environment(\.lyricVoice, LetterVoice.make(.press, text: run.text, start: run.start, end: run.end, at: time, size: size * 0.7,
                                                                    seed: UInt64(abs(line.seed &+ run.id)), still: line.reduceMotion || line.moves(run)))
                        .stageEntrance(shown)
                        .lyricShadow(solid ? 0 : 0.25, radius: 6, y: 2)
                    } else {
                        let sample = line.sample(run, of: runs.count)
                        line.waitingText(run, sample.sweeps && time >= run.start ? sample.sung : sample.rest, waiting: shown.waiting, size: size).livelyLetters()
                            .font(line.font(size, hero: true, id: run.id)).lineLimit(1).fixedSize()
                            .stageEntrance(shown)
                            .opacity((0.72 + 0.13 * sung) * max(0, 1 - 0.38 * far))
                            .lyricShadow(0.35, radius: 8, y: 2)
                    }
                    line.stageReading(run, of: runs.count, size: size, maxWidth: max(size, widths[index] * set), waiting: 0.55,
                                      white: inside && !solid, letters: nil)
                        .opacity(shown.opacity * shown.reading)
                }
                // (Past the window's edges only the word in its action.)
                .opacity(alone == nil || alone == index ? 1 : 0)
                .scaleEffect(scale / set, anchor: .topLeading)
            }
        }
        .frame(width: stage.width, height: stage.height)
    }

    /// The window's own colour: one of the album's at a time, on to the next
    /// as the words go by.
    @ViewBuilder
    private func glass(_ place: Double) -> some View {
        if solid {
            line.ink.tileColour
        } else {
            let palette = line.ink.interludeDots.isEmpty ? [line.ink.highlight?.tile ?? LyricHighlight.fallback.tile] : line.ink.interludeDots
            let turn = place + Double(line.seed), slow = line.reduceMotion ? 0 : time * 0.35
            let end = UnitPoint(x: 0.5 + 0.5 * cos(slow), y: 0.5 + 0.5 * sin(slow)), start = UnitPoint(x: 1 - end.x, y: 1 - end.y)
            // One colour, a little deeper to one side.
            let colour = StageLyricView.portalColour(palette, turn), deep = OKLab(l: colour.l - 0.07, a: colour.a, b: colour.b)
            LinearGradient(colors: [Perceptual.color(colour), Perceptual.color(deep)], startPoint: start, endPoint: end)
                .opacity(0.94)
        }
    }
}

extension StageLyricView {
    /// The line before's last word, as measured with this line's face.
    func lastBox(_ text: String, face: LyricFontIdentity) -> StageTypeBox {
        StageType.box(text, symbol: nil, face: face, settings: settings, mood: mood, seed: UInt64(abs(seed)), alternate: setsAlternate(0))
    }
}
