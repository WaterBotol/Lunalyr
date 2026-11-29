import CoreText
import SwiftUI

// MARK: - The countdown into a verse
//
// The owner picked "A · Numbers" (work/karaoke-mode-renders/round2/countdown/
// countdown.png) over the four dots: before each verse that counts in, one
// round badge a second, 3, 2, 1, in the look's sung colour with a white ring,
// each number popping in. With less room since the stage cleared it starts
// from the largest number that fits, and with under a second, none.

extension KaraokeSchedule {
    /// The number showing before `entries[ordinal]`, how far it has popped
    /// (1.18 as it comes in, settling to 1) and its opacity; nil for none.
    struct Count: Equatable {
        var number: Int
        var scale: Double
        var opacity: Double
    }

    /// How long each number pops for, and how long the last fades after the line starts.
    static let countPop = 0.16
    static let countFade = 0.15

    func count(_ ordinal: Int, at time: Double) -> Count? {
        let entry = entries[ordinal]
        guard entry.countdown != nil else { return nil }
        let remaining = entry.start - time
        guard remaining <= Double(Self.countFrom), remaining > -Self.countFade else { return nil }
        // Room since the stage cleared (or the song began).
        let clear = ordinal == 0 ? 0 : entries[ordinal - 1].leave + Self.fadeOut
        let room = entry.start - clear
        guard room >= 1 else { return nil }
        let number = max(1, Int(ceil(remaining)))
        guard Double(number) <= room + 0.01 else { return nil }
        let into = Double(number) - remaining
        let scale = 1 + 0.18 * (1 - Easing.smoothstep(into / Self.countPop))
        let opacity = remaining <= 0 ? 1 - Easing.smoothstep(-remaining / Self.countFade) : 1
        return Count(number: number, scale: scale, opacity: opacity)
    }
}

extension KaraokePainter {
    /// A round countdown badge at `centre`: a disc of radius 0.68 type in
    /// `fill`, a white ring 0.07 type wide, a soft dark shadow (and, for
    /// Neon, a `glow`), and `numeral` white (with the karaoke finish), centred on
    /// its glyphs. All scaled by `scale`.
    static func countdownBadge(_ numeral: KaraokeText, at centre: CGPoint, type: CGFloat, scale: Double, fill: Color,
                               glow: Color?, opacity: Double, in context: GraphicsContext) {
        guard opacity > 0.002 else { return }
        var context = context
        context.opacity = opacity
        let radius = type * 0.68 * CGFloat(scale)
        let circle = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius,
                                            height: 2 * radius))
        if let glow {
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: type * 0.16))
                layer.stroke(circle, with: .color(glow), lineWidth: type * 0.14)
            }
        }
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.45), radius: type * 0.08, x: 0, y: type * 0.02))
            layer.fill(circle, with: .color(fill))
        }
        context.stroke(circle, with: .color(.white), lineWidth: type * 0.07)
        let bounds = numeral.words.first.map { $0.path.boundingBoxOfPath } ?? .zero
        let numeralScale = type / max(numeral.size, 1) * CGFloat(scale)
        draw(numeral, at: CGPoint(x: centre.x - bounds.midX * numeralScale, y: centre.y - bounds.midY * numeralScale),
             scale: numeralScale, opacity: opacity, wipe: numeral.x0 - numeral.size,
             colours: KaraokeColours(unsung: .white, unsungEdge: KaraokeColours.stage().unsungEdge, sung: .white,
                                     sungEdge: .white),
             in: context)
    }
}

extension KaraokeStage {
    /// Where a countdown badge sits for a line starting at `x` (left-aligned
    /// looks) with its baseline at `baseline`: its centre 0.68 type in and
    /// 1.62 type up. Centred looks take the stage's middle for `x` instead.
    static func badgeCentre(x: CGFloat, baseline: CGFloat, type: CGFloat) -> CGPoint {
        CGPoint(x: x + type * 0.68, y: baseline - type * 1.12 - type * 0.5)
    }

    /// Every countdown showing at this moment, each badge at `centre(entry)`
    /// in `fill`. The one place each look draws its countdown.
    func drawCountdowns(_ context: GraphicsContext, type: CGFloat, fill: Color, glow: Color? = nil,
                        centre: (KaraokeSchedule.Entry) -> CGPoint) {
        for ordinal in schedule.entries.indices {
            guard let count = schedule.count(ordinal, at: time) else { continue }
            let entry = schedule.entries[ordinal]
            let numeral = cache.text("\(count.number)", words: [], start: 0, end: 1, size: type, font: font)
            KaraokePainter.countdownBadge(numeral, at: centre(entry), type: type, scale: count.scale, fill: fill,
                                          glow: glow, opacity: count.opacity, in: context)
        }
    }
}
