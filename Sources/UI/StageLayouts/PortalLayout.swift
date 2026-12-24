import SwiftUI

// Portal: one of the six stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift and StageType.swift.
//
// One window in the middle of the stage, onto the album cover. The line is a
// single strip of type that glides through it, so the word being sung is
// always the one inside: white there and a little larger, as under a lens,
// and pale to either side. The window opens to each word's width, runs a
// little long while it moves and swells while a word is held; what is behind
// it slides past slower than the words do. The next line comes up into the
// same window (`StageCarry`). Without a cover, and with "Cutout · Highlight",
// the window is a solid tile in the highlight colour. (The owner, 24 Dec
// 2026; until then pills with sketched outlines, "an overly ai look".)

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

    /// How dark the cover is made behind the words: more for a light one.
    static func portalShade(luminance: Double) -> Double { min(0.52, 0.24 + 0.4 * max(0, luminance - 0.3)) }
}

/// Portal's stage: a view of its own for the cover from the environment.
struct PortalStage: View {
    let line: StageLyricView
    let runs: [StageRun]
    let shown: [StageRun]
    @Environment(\.lyricCover) private var cover
    @StateObject private var shade = RenderMemo<ObjectIdentifier, Double>()

    private var time: Double { line.time }
    private var stage: CGSize { line.stageSize }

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
            var strip = StageLyricView.portalStrip(runs, widths: widths, gap: size * 0.98, backwards: backwards, at: t)
            if still { for k in strip.steps.indices { strip.steps[k] = k + 1 < shown.count ? 1 : 0 } }
            return strip
        }
        let now = strip(time), before = strip(time - 1.0 / 60)
        let along = now.along(now.middles)
        let run: Double = still ? 0 : min(1, Double(abs(along - before.along(before.middles)) / (size * 0.2)))
        let held: Double = still ? 0 : runs.map { StageCurve.hold($0, at: time) }.max() ?? 0
        // In: up from the line before, or opening by itself.
        let first = runs.first?.start ?? 0
        let turn: Double = still ? 1 : carry?.incoming.map { StageCurve.spring(time - StageMotion.portalHandover($0), 10) } ?? 1
        let opened: Double = still || carry?.incoming != nil ? 1 : StageCurve.settle(time - first + StageMotion.portalLead, 13, damping: 0.75)
        // Out: the next line takes the window over, or it closes.
        let handed = carry?.outgoing.map { StageMotion.portalHandover($0) }
        let rise: Double = still ? 0 : handed.map { StageCurve.spring(time - $0, 10) } ?? 0
        let closing: Double = handed == nil ? Easing.smoothstep((time - line.exitStart) / 0.42) : 0
        let mine = handed.map { time < $0 } ?? true
        let begun = carry?.incoming.map { time >= StageMotion.portalHandover($0) } ?? true
        let lens = Self.lens + 0.05 * CGFloat(held)
        let reads = runs.contains { StageLyricView.reading(of: $0, in: line.readings) != nil }
        let last = carry?.incoming.map(\.lastWord).flatMap { $0.isEmpty ? nil : $0 }
        let lastWide = last.map { line.lastBox($0, face: identity).advance / 100 * type } ?? 0
        let word = now.along(now.widths), open = last == nil ? word : lastWide * CGFloat(1 - turn) + word * CGFloat(turn)
        let tall = size * (reads ? 2.4 : 2.05)
        let wide = open * lens + size * 0.85 + CGFloat(run) * size * 0.4 + CGFloat(held) * size * 0.35
        let high = tall * CGFloat((1 - 0.1 * run) * (1 + 0.1 * held))
        let rows = Rows(size: type, step: tall, base: stage.height / 2 + type * (reads ? 0.16 : 0.35))
        let window = RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
        let shown: Double = max(0, opened * (1 - closing))
        // The sung word in an action moves past the window's edges.
        let live = min(runs.count - 1, max(0, still ? self.shown.count - 1 : Int((now.place + 0.5).rounded(.down))))
        let free: CGFloat = runs.indices.contains(live) && line.moves(runs[live])
            ? CGFloat(Easing.smoothstep((time - runs[live].start - 0.02) / 0.16) * (live + 1 < runs.count ? 1 - Easing.smoothstep((time - runs[live + 1].start + StageMotion.portalLead) / 0.12) : 1)) : 0
        ZStack {
            words(now, along: along, rows: rows, up: turn - 1 + rise, inside: false, boxes: boxes, scale: 1)
                .opacity(max(0, 1 - 2 * abs(turn - 1 + rise)) * (begun ? 1 : 0))
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.17),
                                           .init(color: .black, location: 0.83), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .padding(.vertical, -stage.height)
                }
            if mine, begun {
                ZStack {
                    glass(wide: wide, pan: along)
                        .frame(width: wide, height: high).clipShape(window)
                        .overlay {
                            window.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06), .white.opacity(0.2)],
                                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(1, size * 0.011))
                        }
                        .shadow(color: .black.opacity(0.4), radius: size * 0.19, y: size * 0.1)
                    ZStack {
                        if let last, turn < 0.99 {
                            Text(last).font(line.font(type * Self.lens, hero: true, id: 0)).lineLimit(1).fixedSize()
                                .foregroundStyle(textColour).offset(y: -CGFloat(turn) * tall)
                        }
                        words(now, along: along, rows: rows, up: turn - 1, inside: true, boxes: boxes, scale: lens, alone: free > 0 ? live : nil)
                    }
                    .frame(width: stage.width, height: stage.height)
                    .mask {
                        window.frame(width: wide + free * size * 4.8, height: high + free * size * 4.8)
                    }
                }
                .scaleEffect(still ? 1 : 0.7 + 0.3 * CGFloat(shown))
                .opacity(min(1, shown * 1.6))
            }
        }
        .frame(width: stage.width, height: stage.height)
        .opacity(1 - closing)
    }

    /// How much larger the words are in the window.
    static let lens: CGFloat = 1.12

    private struct Rows { var size: CGFloat, step: CGFloat, base: CGFloat }

    /// A window with no picture behind it: a highlight tile.
    private var solid: Bool { cover == nil || runs.contains { line.tiled($0) } }
    private var textColour: Color { solid ? line.ink.tileText : .white }

    /// The strip, `up` rows below its place, about the window's middle.
    private func words(_ strip: StageLyricView.PortalStrip, along: CGFloat, rows: Rows, up: Double, inside: Bool,
                       boxes: [StageTypeBox], scale: CGFloat, alone: Int? = nil) -> some View {
        let middle = CGPoint(x: stage.width / 2, y: stage.height / 2)
        // Inside, set at the largest the lens makes it, never enlarged.
        let set: CGFloat = inside ? Self.lens + 0.05 : 1
        let near = runs.indices.filter { abs(strip.middles[$0] - along) - strip.widths[$0] / 2 < (inside ? stage.width * 0.45 : stage.width * 0.55) }
        let y = middle.y + (rows.base - middle.y) * scale - CGFloat(up) * rows.step
        let mode = line.wordByWord(runs)
        return StagePins(pins: near.map { StagePins.Pin(x: middle.x + (strip.middles[$0] - along) * scale, y: y, scaleX: scale / set, scaleY: scale / set) }) {
            ForEach(near, id: \.self) { index in
                let run = runs[index], size = rows.size * set
                let shown = line.wordShown(index, of: runs, mode: mode, waiting: inside ? 0.72 : 0.55, size: size)
                let sung = Easing.smoothstep((time - run.start + 0.04) / 0.2)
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
                        .stageEntrance(shown)
                        .lyricShadow(solid ? 0 : 0.35, radius: 8, y: 2)
                    } else {
                        let sample = line.sample(run, of: runs.count)
                        line.waitingText(run, sample.sweeps && time >= run.start ? sample.sung : sample.rest, waiting: shown.waiting, size: size).livelyLetters()
                            .font(line.font(size, hero: true, id: run.id)).lineLimit(1).fixedSize()
                            .stageEntrance(shown)
                            .opacity(0.72 + 0.13 * sung)
                            .lyricShadow(0.35, radius: 8, y: 2)
                    }
                    line.stageReading(run, of: runs.count, size: size, maxWidth: max(size, strip.widths[index] * set), waiting: 0.55,
                                      white: inside && !solid, letters: nil)
                        .opacity(shown.opacity)
                }
                // (Past the window's edges only the word in its action.)
                .opacity(alone == nil || alone == index ? 1 : 0)
                .scaleEffect(scale / set, anchor: .topLeading)
            }
        }
        .frame(width: stage.width, height: stage.height)
    }

    /// What is seen through the window: the cover, sliding past slower than
    /// the words, or the highlight tile.
    @ViewBuilder
    private func glass(wide: CGFloat, pan: CGFloat) -> some View {
        if let cover, !solid {
            let side = max(stage.width * 0.78, wide * 1.1)
            // (Never past the picture's edge, however long the line.)
            let slide = (side - wide) / 2 * CGFloat(tanh(Double(pan * 0.07 / max(1, (side - wide) / 2) - 0.2)))
            let dark = StageLyricView.portalShade(luminance: shade.value(for: ObjectIdentifier(cover)) { Self.luminance(cover) })
            Image(nsImage: cover).resizable().scaledToFill().frame(width: side, height: side)
                .offset(x: -slide).overlay(Color.black.opacity(dark))
        } else {
            line.ink.tileColour
        }
    }

    /// The cover's light, 0...1, from a few pixels of it.
    static func luminance(_ image: NSImage) -> Double {
        var pixels = [UInt8](repeating: 0, count: 8 * 8 * 4)
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return 0.5 }
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.interpolationQuality = .medium
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let sum = stride(from: 0, to: pixels.count, by: 4).reduce(0.0) {
            $0 + 0.2126 * Double(pixels[$1]) + 0.7152 * Double(pixels[$1 + 1]) + 0.0722 * Double(pixels[$1 + 2])
        }
        return sum / 255 / 64
    }
}

extension StageLyricView {
    /// The line before's last word, as measured with this line's face.
    func lastBox(_ text: String, face: LyricFontIdentity) -> StageTypeBox {
        StageType.box(text, symbol: nil, face: face, settings: settings, mood: mood, seed: UInt64(abs(seed)), alternate: setsAlternate(0))
    }
}
