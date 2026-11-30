import CoreText
import SwiftUI

// MARK: - Karaoke looks beside Stage
//
// The owner approved these from renders (work/karaoke-mode-renders/round2/
// layouts/compare-looks.png; round one's B-band-* and C-sing-*):
//
// - Neon: Stage's two rows and timing, both rows centred. Unsung letters are
//   a white tube round a dark core; the wipe lights them hot pink with a glow.
// - Band: sing-along players (KaraFun, Singa). The line being sung centred
//   on a dark band along the foot, the next one smaller and dimmer under it,
//   rolling up to take its place. White, sung gold, no edges.
// - Scroll: Apple Music Sing (round one's "Sing"). The line being sung large
//   on the left, the one before above it and the next two below, smaller,
//   rolling up; each word rises a little as it is sung. The layer's lyric
//   colours, no edges, a soft shadow.
//
// Band and Scroll keep a verse's lines up from when the verse comes in until
// a linger after its last line, and roll from line to line as each is sung.
// Every constant is listed for the Windows port in
// work/karaoke-mode-renders/round2/build-notes/looks.md.

extension KaraokeColours {
    /// Neon's sung glow.
    static let neonGlow = Color(red: 1.0, green: 0.22, blue: 0.62)
    /// Neon's lit tube.
    static let neonTube = Color(red: 1.0, green: 0.88, blue: 0.95)
    /// Band's sung colour.
    static let bandGold = Color(red: 1.0, green: 0.78, blue: 0.24)
    /// Scroll's colours with none given: the Sung sweep's grey, swept white.
    static var scrollDefault: (rest: Color, sung: Color) {
        (Perceptual.color(OKLab(l: LyricInk.sweepGrey, a: 0, b: 0)), .white)
    }
}

// MARK: - Schedule extras: the line in focus, and the roll onto it

extension KaraokeSchedule {
    /// Band and Scroll: a line takes the focus this long before it is sung
    /// (once the line before has been sung).
    static let focusLead = 0.35
    /// Band and Scroll: a verse fades in, and out after its last line's linger.
    static let verseFadeIn = 0.3
    static let verseFadeOut = 0.4

    /// How long the roll from one line to the next takes.
    static func rollDuration(_ look: KaraokeLook) -> Double {
        look == .band ? 0.38 : 0.45
    }

    /// The entry sung now, or the next one to be sung (Band, Scroll).
    func focus(at time: Double) -> Int? {
        guard !entries.isEmpty else { return nil }
        var focus = 0
        for (ordinal, entry) in entries.enumerated()
        where Self.takesFocus(entry, previous: ordinal > 0 ? entries[ordinal - 1] : nil) <= time {
            focus = ordinal
        }
        return focus
    }

    /// When a line becomes the one in focus: `focusLead` before it is
    /// sung, but not before the line before has been sung (unless that
    /// leaves it under 0.05 s); a verse's first line when its verse comes in.
    static func takesFocus(_ entry: Entry, previous: Entry?) -> Double {
        if arrivesInPlace(entry, previous: previous) { return entry.verseAppear }
        let early = entry.start - focusLead
        guard let previous else { return early }
        return max(early, min(previous.end, entry.start - 0.05))
    }

    /// A verse's first line, once the verse before has gone, comes in where
    /// it is sung rather than rolling up from below.
    static func arrivesInPlace(_ entry: Entry, previous: Entry?) -> Bool {
        guard let previous else { return true }
        return previous.verseLeave <= entry.verseAppear + 0.05
    }

    /// How far the roll onto the line in focus has gone at `time`, 0...1
    /// (1 for a line that arrives in place).
    func roll(onto focus: Int, at time: Double, duration: Double) -> Double {
        let previous = focus > 0 ? entries[focus - 1] : nil
        if Self.arrivesInPlace(entries[focus], previous: previous) { return 1 }
        return Easing.smoothstep((time - Self.takesFocus(entries[focus], previous: previous)) / duration)
    }

    /// Band and Scroll: how present `entry`'s verse is at `time`, 0...1.
    static func versePresence(_ entry: Entry, at time: Double) -> Double {
        Easing.smoothstep((time - entry.verseAppear) / verseFadeIn)
            * (1 - Easing.smoothstep((time - entry.verseLeave) / verseFadeOut))
    }

    /// Whether anything moves at `time` in `look`. Stage, Neon and Text
    /// messages move as `moves(at:)` says (Text messages also while its
    /// typing dots are up); Band and Scroll also while a verse fades and while
    /// they roll, and Scroll while its last word is still rising.
    func moves(at time: Double, look: KaraokeLook) -> Bool {
        switch look {
        case .stage, .neon:
            return moves(at: time) || lane.moves(at: time)
        case .textMessages:
            // Its bubbles arrive and sweep on the same schedule; its typing
            // dots move through the gaps.
            return moves(at: time) || TextThread.typing(self, at: time)
        case .band, .scroll:
            let early = 0.15
            let duration = Self.rollDuration(look)
            // Scroll's lift runs at least 0.15 s from a word's start.
            let tail = look == .scroll ? 0.2 : 0.05
            if look.hasBackingLane, lane.moves(at: time) { return true }
            return entries.indices.contains { ordinal in
                let entry = entries[ordinal]
                let previous = ordinal > 0 ? entries[ordinal - 1] : nil
                let wiping = time >= entry.wipeFrom - early && time <= entry.sungUntil + tail
                let arriving = time >= entry.verseAppear - early && time <= entry.verseAppear + Self.verseFadeIn + 0.05
                let going = time >= entry.verseLeave - early && time <= entry.verseLeave + Self.verseFadeOut + 0.05
                let counting = entry.countdown.map { time >= $0 - early && time <= entry.start + 0.25 } ?? false
                var rolling = false
                if !Self.arrivesInPlace(entry, previous: previous) {
                    let from = Self.takesFocus(entry, previous: previous)
                    rolling = time >= from - early && time <= from + duration + 0.05
                }
                return wiping || arriving || going || counting || rolling
            }
        }
    }
}

// MARK: - A word's rise (Scroll)

extension KaraokeText {
    /// 0 before word `index` is sung, rising to 1 over its span (at least
    /// `least` seconds), then 1.
    func lift(_ index: Int, at time: Double, least: Double = 0.15) -> Double {
        let word = words[index]
        return Easing.smoothstep((time - word.start) / max(least, word.end - word.start))
    }
}

// MARK: - Painting

/// A line drawn without edges (Band, Scroll).
struct KaraokePlainLine {
    var text: KaraokeText
    var origin: CGPoint
    var scale: CGFloat
    var opacity: Double
    var wipe: CGFloat
    /// Per word, how far it has risen (Scroll), 0...1; empty for none.
    var lifts: [Double] = []
    var unsung: Color
    var sung: Color
    /// A line that only previews is drawn unsung throughout.
    var wipes = true
}

extension KaraokePainter {
    /// How far a word rises as it is sung (Scroll), as a share of the size.
    static let liftHeight: CGFloat = 0.06

    /// `line` without edges, over a soft dark shadow of strength `shadow`.
    static func drawPlain(_ line: KaraokePlainLine, shadow: Double, in context: GraphicsContext) {
        guard line.opacity > 0.002 else { return }
        var context = context
        context.opacity = line.opacity
        context.translateBy(x: line.origin.x, y: line.origin.y)
        context.scaleBy(x: line.scale, y: line.scale)
        let text = line.text, size = text.size
        let lifted = line.lifts.count == text.words.count
        let paths = text.words.indices.map { index in
            let rise = lifted ? -CGFloat(line.lifts[index]) * liftHeight * size : 0
            return Path(text.words[index].path).applying(CGAffineTransform(translationX: 0, y: rise))
        }
        let far: CGFloat = 1e5
        let wipe = line.wipes ? line.wipe : text.x0 - size
        if shadow > 0 {
            // Shadow-only, as the edged lines' (`KaraokeType`): no dark letter under the fill.
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(shadow), radius: size * KaraokeType.shadowRadius, x: 0,
                                        y: size * KaraokeType.shadowDrop, options: .shadowOnly))
                for path in paths { layer.fill(path, with: .color(.black)) }
            }
        }
        func pass(_ clip: CGRect, fill: Color) {
            var part = context
            part.clip(to: Path(clip))
            for path in paths { part.fill(path, with: .color(fill)) }
        }
        pass(CGRect(x: wipe, y: -far, width: 2 * far, height: 2 * far), fill: line.unsung)
        if wipe > text.x0 - size * 0.5 {
            pass(CGRect(x: -far, y: -far, width: wipe + far, height: 2 * far), fill: line.sung)
        }
    }

    /// `text` in Neon: a white tube round a dark core, lit in `glow` with a
    /// glow up to `wipe`, over a soft dark halo.
    static func drawNeon(_ text: KaraokeText, at origin: CGPoint, scale: CGFloat, opacity: Double, wipe: CGFloat,
                         glow: Color, in context: GraphicsContext) {
        guard opacity > 0.002 else { return }
        var context = context
        context.opacity = opacity
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        let size = text.size
        let paths = text.words.map { Path($0.path) }
        let far: CGFloat = 1e5
        let round = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        // A soft dark halo so the tubes read over a bright picture.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: size * 0.09))
            for path in paths {
                layer.stroke(path, with: .color(.black.opacity(0.75)), style: round(size * 0.2))
                layer.fill(path, with: .color(.black.opacity(0.75)))
            }
        }
        var unsung = context
        unsung.clip(to: Path(CGRect(x: wipe, y: -far, width: 2 * far, height: 2 * far)))
        for path in paths { unsung.fill(path, with: .color(Color(white: 0.06).opacity(0.85))) }
        for path in paths { unsung.stroke(path, with: .color(.white), style: round(size * 0.055)) }
        guard wipe > text.x0 - size * 0.5 else { return }
        var sung = context
        sung.clip(to: Path(CGRect(x: -far, y: -far, width: wipe + far, height: 2 * far)))
        sung.drawLayer { layer in
            layer.addFilter(.blur(radius: size * 0.16))
            for path in paths { layer.stroke(path, with: .color(glow), style: round(size * 0.14)) }
        }
        sung.drawLayer { layer in
            layer.addFilter(.blur(radius: size * 0.04))
            for path in paths { layer.stroke(path, with: .color(glow), style: round(size * 0.1)) }
        }
        for path in paths { sung.fill(path, with: .color(glow)) }
        for path in paths { sung.stroke(path, with: .color(KaraokeColours.neonTube), style: round(size * 0.05)) }
    }

}

// MARK: - The looks

extension KaraokeStage {
    /// Band's and Scroll's type, as a share of the layer's height (Stage's
    /// and Neon's is `typeShare`).
    static var bandTypeShare: CGFloat { KaraokeType.Size.band }
    static var scrollTypeShare: CGFloat { KaraokeType.Size.scroll }
    /// Text messages' bubble type (several bubbles are up at once).
    static let threadTypeShare: CGFloat = 0.068
    /// Band's band, as a share of the layer's height at the shipped size.
    static let bandShare: CGFloat = 0.27

    static func typeSize(_ look: KaraokeLook, height: CGFloat, scale: CGFloat) -> CGFloat {
        switch look {
        case .stage, .neon: return typeSize(height: height, scale: scale)
        case .band: return max(12, (height * bandTypeShare * scale).rounded())
        case .scroll: return max(12, (height * scrollTypeShare * scale).rounded())
        case .textMessages: return max(12, (height * threadTypeShare * scale).rounded())
        }
    }

    /// `entry`'s line set at `size`, and its romanisation at half that when
    /// it reads differently (without the backing words' readings).
    private func set(_ entry: KaraokeSchedule.Entry, size: CGFloat) -> (text: KaraokeText, reading: KaraokeText?) {
        let line = schedule.lead(entry, in: lines)
        let text = cache.text(line.text, words: line.words, start: entry.start, end: entry.end, size: size, font: font)
        let reading = readingWords(entry, line: line).map { joined, words in
            cache.text(joined, words: words, start: entry.start, end: entry.end, size: size * Self.readingShare,
                       font: readingFont)
        }
        return (text, reading)
    }

    /// The arrangements to draw for the line in `focus`: rolled part way,
    /// or, with Reduce Motion, the one before and this one cross-faded.
    func arrangements(_ focus: Int, look: KaraokeLook) -> [(focus: Int, roll: Double, weight: Double)] {
        let roll = schedule.roll(onto: focus, at: time, duration: KaraokeSchedule.rollDuration(look))
        guard reduceMotion, roll < 1, focus > 0 else { return [(focus, roll, 1)] }
        return [(focus - 1, 1, 1 - roll), (focus, 1, roll)]
    }

    // MARK: Neon

    func drawNeon(_ context: GraphicsContext, size stage: CGSize) {
        let neon = KaraokeColours.neonGlow
        let type = Self.typeSize(.neon, height: stage.height, scale: scale)
        let margin = stage.width * Self.margin
        let room = stage.width - 2 * margin
        // Stage's rows: spaced by the song's deepest stack.
        let plan = stackPlan()
        let baselines = Self.baselines(height: stage.height, type: type, plan: plan, footInset: footInset)
        for entry in schedule.entries where time >= entry.appear - 0.05
            && time <= entry.leave + KaraokeSchedule.fadeOut + 0.05 {
            let presence = KaraokeSchedule.presence(entry, at: time)
            guard presence > 0.002 else { continue }
            var (text, reading) = set(entry, size: type)
            let glow = partColours[entry.line] ?? neon
            let fit = min(1, room / max(text.width, 1))
            let baseline = baselines[entry.row]
            let x = (stage.width - text.width * fit) / 2
            if let lit = voiceLit(text) {
                drawVoiceGlow(lit.glow, strength: lit.strength, at: CGPoint(x: x, y: baseline), scale: fit,
                              opacity: presence, size: text.size, colour: glow, in: context)
                text = lit.text
            }
            KaraokePainter.drawNeon(text, at: CGPoint(x: x, y: baseline), scale: fit,
                                    opacity: presence, wipe: text.wipe(at: time), glow: glow, in: context)
            let stack = plan.stacks[entry.line] ?? KaraokeStack(reading: false, translation: false, backing: false)
            if let reading {
                let readingFit = min(fit, room / max(reading.width, 1))
                KaraokePainter.drawNeon(reading, at: CGPoint(x: (stage.width - reading.width * readingFit) / 2,
                                                             y: baseline + type * stack.reading
                                                                + subDrop(entry, order: 1, type: type)),
                                        scale: readingFit, opacity: subPresence(entry, order: 1),
                                        wipe: reading.wipe(at: time), glow: glow, in: context)
            }
            if let words = translation(entry) {
                // An unlit tube: never wiped.
                let set = translationText(words, type: type)
                let setFit = min(fit, room / max(set.width, 1))
                KaraokePainter.drawNeon(set, at: CGPoint(x: (stage.width - set.width * setFit) / 2,
                                                         y: baseline + type * stack.translation
                                                            + subDrop(entry, order: 2, type: type)),
                                        scale: setFit, opacity: subPresence(entry, order: 2), wipe: set.x0 - set.size * 2,
                                        glow: glow, in: context)
            }
            if backingUnderLine(entry) {
                drawBacking(entry, lead: text, at: CGPoint(x: x, y: baseline), fit: fit, type: type,
                            below: type * stack.backing, margin: margin, align: .centre,
                            opacity: presence, in: context, width: stage.width)
            }
        }
        drawLane(context, stage: stage, type: type, topBaseline: baselines[0])
        drawCountdowns(context, type: type, fill: neon, glow: neon) { entry in
            KaraokeStage.badgeCentre(x: stage.width / 2 - type * 0.68, baseline: baselines[entry.row], type: type)
        }
    }

    // MARK: Band

    func drawBand(_ context: GraphicsContext, size stage: CGSize) {
        let type = Self.typeSize(.band, height: stage.height, scale: scale)
        let foot = stage.height - footInset
        let bandTop = stage.height * (1 - Self.bandShare * scale.squareRoot()) - footInset
        // The band: dark, its top edge soft, while any verse is up. A song
        // whose stacks move the line up takes the band up with it.
        let bandMain = Self.bandMain(top: bandTop, foot: foot, type: type,
                                     plan: stackPlan(readingDrop: Self.bandReadingDrop, translated: false))
        var fillTop = min(bandTop, bandMain - type * Self.bandHeadroom)
        // A song with backing on the lane: the band reaches over it, all song long.
        if !schedule.lane.items.isEmpty {
            let lane = bandMain - type * KaraokeBackingLane.rise(.band)
            fillTop = min(fillTop, lane - type * KaraokeBackingLane.size * 1.15)
        }
        let level = schedule.entries.map { KaraokeSchedule.versePresence($0, at: time) }.max() ?? 0
        if level > 0.001 {
            let soft = stage.height * 0.05
            let rect = CGRect(x: 0, y: fillTop - soft, width: stage.width, height: stage.height - fillTop + soft)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(stops: [.init(color: .black.opacity(0), location: 0),
                                 .init(color: .black.opacity(0.88 * level), location: soft / rect.height),
                                 .init(color: .black.opacity(0.95 * level), location: 1)]),
                startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        }
        guard let focus = schedule.focus(at: time) else { return }
        let main = bandMain
        let next = bandTop + (foot - bandTop) * 0.82
        for arrangement in arrangements(focus, look: .band) {
            drawBandLines(context, stage: stage, type: type, focus: arrangement.focus, roll: arrangement.roll,
                          weight: arrangement.weight, main: main, next: next)
        }
        drawLane(context, stage: stage, type: type, topBaseline: main)
        drawCountdowns(context, type: type, fill: KaraokeColours.bandGold) { _ in
            KaraokeStage.badgeCentre(x: stage.width / 2 - type * 0.68, baseline: main, type: type)
        }
    }

    private func drawBandLines(_ context: GraphicsContext, stage: CGSize, type: CGFloat, focus: Int, roll: Double,
                               weight: Double, main: CGFloat, next: CGFloat) {
        let entries = schedule.entries
        let room = stage.width * 0.84
        let small: CGFloat = 0.62
        let gold = KaraokeColours.bandGold
        for ordinal in max(0, focus - 1)...min(entries.count - 1, focus + 1) {
            let entry = entries[ordinal]
            var (text, reading) = set(entry, size: type)
            // -1 above (leaving), 0 the line being sung, 1 the next.
            let position = Double(ordinal - focus) + (1 - roll)
            let shrink = position <= 0 ? 1 : 1 - (1 - small) * CGFloat(min(1, position))
            let fit = min(1, room / max(text.width, 1)) * shrink
            let baseline = position <= 0 ? main + CGFloat(position) * type * 1.2
                : main + (next - main) * CGFloat(min(1, position))
            var presence = position < 0 ? max(0, 1 + position * 2.2) : position > 1 ? max(0, 2 - position) : 1
            presence *= KaraokeSchedule.versePresence(entry, at: time) * weight
            guard presence > 0.002 else { continue }
            if schedule.backing[entry.line]?.lead.words.isEmpty == true {
                // A line of only backing words: set where the lead would be, sung or previewed.
                drawBacking(entry, lead: text, at: CGPoint(x: 0, y: baseline), fit: fit, type: type, below: 0,
                            margin: (stage.width - room) / 2, align: .centre, opacity: presence, lineScale: shrink,
                            in: context, width: stage.width)
                continue
            }
            let upcoming = abs(position) >= 0.5 && position > 0
            let unsung = upcoming ? Color.white.opacity(0.62) : .white
            let sung = partColours[entry.line] ?? gold
            let origin = CGPoint(x: (stage.width - text.width * fit) / 2, y: baseline)
            if abs(position) < 0.5, let lit = voiceLit(text) {
                drawVoiceGlow(lit.glow, strength: lit.strength, at: origin, scale: fit, opacity: presence,
                              size: text.size, colour: sung, in: context)
                text = lit.text
            }
            KaraokePainter.drawPlain(KaraokePlainLine(text: text, origin: origin,
                                                      scale: fit, opacity: presence, wipe: text.wipe(at: time),
                                                      unsung: unsung, sung: sung, wipes: position <= 0.5),
                                     shadow: 0.25, in: context)
            guard position > -0.5, position < 0.5 else { continue }
            let near = presence * (1 - abs(position) * 2)
            if let reading {
                let readingFit = min(fit, room / max(reading.width, 1))
                KaraokePainter.drawPlain(KaraokePlainLine(text: reading,
                                                          origin: CGPoint(x: (stage.width - reading.width * readingFit) / 2,
                                                                          y: baseline + type * 0.6 * fit),
                                                          scale: readingFit, opacity: near,
                                                          wipe: reading.wipe(at: time), unsung: unsung, sung: sung),
                                         shadow: 0.25, in: context)
            }
            let x = (stage.width - text.width * fit) / 2
            guard backingUnderLine(entry) else { continue }
            drawBacking(entry, lead: text, at: CGPoint(x: x, y: baseline), fit: fit, type: type,
                        below: reading != nil ? type * fit * (0.6 + Self.readingShare * 1.1) : type * 0.66 * fit,
                        margin: (stage.width - room) / 2, align: .centre, opacity: near, lineScale: shrink,
                        in: context, width: stage.width)
        }
    }

    // MARK: Scroll

    func drawScroll(_ context: GraphicsContext, size stage: CGSize) {
        guard let focus = schedule.focus(at: time) else { return }
        let type = Self.typeSize(.scroll, height: stage.height, scale: scale)
        for arrangement in arrangements(focus, look: .scroll) {
            drawScrollLines(context, stage: stage, type: type, focus: arrangement.focus, roll: arrangement.roll,
                            weight: arrangement.weight)
        }
        // Scroll's sung colour is often white, which a badge can't show:
        // its badge is karaoke blue.
        drawCountdowns(context, type: type, fill: KaraokeColours.karaokeBlue) { _ in
            KaraokeStage.badgeCentre(x: stage.width * Self.scrollMargin, baseline: Self.scrollFocusBaseline(stage, footInset),
                                     type: type)
        }
    }

    static let scrollMargin: CGFloat = 0.075

    /// Band's romanisation sits this far under its line (type sizes).
    static let bandReadingDrop: CGFloat = 0.6
    /// Above Band's line, the band keeps this much room (type sizes).
    static let bandHeadroom: CGFloat = 1.05
    /// Band's next line is set at this share of the type size.
    static let bandNextShare: CGFloat = 0.62

    /// Where Band sets the line being sung: halfway down the band, or
    /// higher when the song's deepest stack under it would reach the next
    /// line's capitals (that line is set at `bandNextShare`, its baseline
    /// at 0.82 of the band).
    static func bandMain(top: CGFloat, foot: CGFloat, type: CGFloat, plan: KaraokeStackPlan) -> CGFloat {
        let main = top + (foot - top) * 0.50
        let next = top + (foot - top) * 0.82
        let needed = type * (plan.depth + bandNextShare * 0.84 + 0.06)
        return min(main, next - needed)
    }

    /// Where Scroll sets the line in focus.
    static func scrollFocusBaseline(_ stage: CGSize, _ footInset: CGFloat) -> CGFloat {
        stage.height * 0.70 - footInset
    }

    private func drawScrollLines(_ context: GraphicsContext, stage: CGSize, type: CGFloat, focus: Int, roll: Double,
                                 weight: Double) {
        let entries = schedule.entries
        let colours = scrollColours ?? KaraokeColours.scrollDefault
        let margin = stage.width * Self.scrollMargin
        let room = stage.width * 0.62
        let small: CGFloat = 0.6
        // The line in focus sits with its baseline here; the others step by a pitch.
        let focusBaseline = Self.scrollFocusBaseline(stage, footInset)
        let pitchBig = type * 1.55, pitchSmall = type * small * 1.6
        let spaced = !schedule.backing.isEmpty || entries.contains { readings[$0.line] != nil }
        let readingRoom = spaced ? type * 0.55 : 0
        for ordinal in max(0, focus - 2)...min(entries.count - 1, focus + 3) {
            let entry = entries[ordinal]
            var (text, reading) = set(entry, size: type)
            let position = Double(ordinal - focus) + (1 - roll)
            // Full size in focus, `small` a step away.
            let grow = max(0, 1 - abs(position))
            let shrink = small + (1 - small) * CGFloat(grow)
            let fit = min(1, room / max(text.width, 1)) * shrink
            let offset: CGFloat = position >= 0
                ? CGFloat(min(1, position)) * (pitchBig + readingRoom) + CGFloat(max(0, position - 1)) * pitchSmall
                : -CGFloat(min(1, -position)) * pitchSmall * 1.15 - CGFloat(max(0, -position - 1)) * pitchSmall
            let baseline = focusBaseline + offset
            var presence = KaraokeSchedule.versePresence(entry, at: time) * weight
            presence *= position < 0 ? max(0, 1 - (-position) * 0.55) : position > 2 ? max(0, 3 - position) : 1
            presence *= position < -1 ? max(0, 2 + position) : 1
            guard presence > 0.002 else { continue }
            if schedule.backing[entry.line]?.lead.words.isEmpty == true {
                // A line of only backing words: set where the lead would be, sung or previewed.
                drawBacking(entry, lead: text, at: CGPoint(x: margin, y: baseline), fit: fit, type: type, below: 0,
                            margin: margin, align: .leading, opacity: presence, lineScale: shrink, in: context,
                            width: stage.width)
                continue
            }
            let wipes = position < 0.5
            let lineSung = partColours[entry.line] ?? colours.sung
            let sung = position < -0.5 ? lineSung.opacity(0.55) : lineSung
            if abs(position) < 0.5, let lit = voiceLit(text) {
                drawVoiceGlow(lit.glow, strength: lit.strength, at: CGPoint(x: margin, y: baseline), scale: fit,
                              opacity: presence, size: text.size, colour: lineSung, in: context)
                text = lit.text
            }
            let lifts = reduceMotion || !wipes ? [] : text.words.indices.map { text.lift($0, at: time) }
            KaraokePainter.drawPlain(KaraokePlainLine(text: text, origin: CGPoint(x: margin, y: baseline), scale: fit,
                                                      opacity: presence, wipe: text.wipe(at: time), lifts: lifts,
                                                      unsung: colours.rest, sung: sung, wipes: wipes),
                                     shadow: 0.65, in: context)
            guard abs(position) < 0.6 else { continue }
            let near = presence * (1 - abs(position) * 1.6)
            if let reading {
                let readingFit = min(fit, room / max(reading.width, 1))
                KaraokePainter.drawPlain(KaraokePlainLine(text: reading,
                                                          origin: CGPoint(x: margin, y: baseline + type * 0.58 * fit),
                                                          scale: readingFit, opacity: near,
                                                          wipe: reading.wipe(at: time), unsung: colours.rest, sung: sung),
                                         shadow: 0.65, in: context)
            }
            drawBacking(entry, lead: text, at: CGPoint(x: margin, y: baseline), fit: fit, type: type,
                        below: reading != nil ? type * fit * (0.58 + Self.readingShare * 1.1) : type * 0.66 * fit,
                        margin: margin, align: .leading, opacity: near, lineScale: shrink, in: context,
                        width: stage.width)
        }
    }
}
