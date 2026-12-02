import SwiftUI

/// The instrumental break as three typing dots, as in Text messages'
/// typing bubble but large and without the bubble, in the lyric colours.
/// They light and hop in turn; with audio capture on, an onset swells them.
/// They come and go as the orb did (`ThinkingOrb.pose`): grow in, gather a
/// little before the next line, shrink into it.
enum InterludeDots {
    /// A dot's diameter: this share of the layout's type size, 22...84 pt.
    static let sizeFactor = 0.55
    static let minDot = 22.0
    static let maxDot = 84.0
    /// Between dots, and how high one hops, in dots.
    static let gap = 0.55
    static let hop = 0.5
    /// One dot's whole turn (s), and how far each starts after the last
    /// (`TypingBubble`'s, a little slower at this size).
    static let turn = 1.35
    static let stagger = 0.2
    static let dimmest = 0.45

    static func dot(baseSize: Double) -> Double { min(maxDot, max(minDot, baseSize * sizeFactor)) }

    /// 0...1: how far up its hop (and how lit) dot `index` is.
    static func wave(index: Int, elapsed: Double) -> Double {
        let phase = (elapsed - Double(index) * stagger) / turn
        return phase > 0 ? max(0, sin(2 * .pi * phase)) : 0
    }
}

struct InterludeDotsView: View {
    let cue: InstrumentalCue
    /// The album accent: the dots' colour when the ink has none of its own.
    let accent: Color
    let baseSize: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lyricInk) private var ink

    var body: some View {
        let dot = CGFloat(InterludeDots.dot(baseSize: Double(baseSize)))
        let pose = ThinkingOrb.pose(cue, reduceMotion: reduceMotion, increaseContrast: ink.contrast >= LyricInk.increasedContrast)
        let colours = Self.colours(ink: ink, accent: accent)
        let dimmest = pose.increaseContrast ? 0.7 : InterludeDots.dimmest
        Canvas { context, size in
            let step = dot * CGFloat(1 + InterludeDots.gap) * CGFloat(pose.scale)
            for index in 0..<3 {
                let wave = InterludeDots.wave(index: index, elapsed: cue.elapsed)
                let r = dot / 2 * CGFloat(pose.scale * pose.dotScale)
                let centre = CGPoint(x: size.width / 2 + CGFloat(index - 1) * step,
                                     y: size.height / 2 + dot * CGFloat(InterludeDots.hop * (reduceMotion ? 0 : 0.5 - wave) * pose.scale))
                var c = context
                c.addFilter(.shadow(color: colours.shade, radius: dot * 0.16, x: 0, y: dot * 0.05))
                c.fill(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)),
                       with: .color(colours.dots[index].opacity(dimmest + (1 - dimmest) * wave)))
            }
        }
        .frame(width: dot * 5.6, height: dot * 2.6)
        .opacity(pose.opacity)
        .accessibilityElement()
        .accessibilityLabel("Instrumental break")
        .accessibilityValue(cue.remaining.map { "\(Int($0.rounded(.up))) seconds until the next line" } ?? "")
        .allowsHitTesting(false)
    }

    /// The lyric colour and its two neighbours, one a dot; the shade keeps
    /// them readable over a picture.
    static func colours(ink: LyricInk, accent: Color) -> (dots: [Color], shade: Color) {
        guard !ink.orb.isEmpty else { return ([accent, accent, accent], .black.opacity(0.25)) }
        let lobes = ThinkingOrb.palette(ink.orb, dark: ink.dark).lobes
        return ([lobes[1], lobes[0], lobes[2]].map { Perceptual.color($0) },
                ink.dark > 0.5 ? .white.opacity(0.35) : .black.opacity(0.25))
    }
}

/// An instrumental break in the chosen style: the typing dots, or an orb.
struct InterludeView: View {
    let cue: InstrumentalCue
    let accent: Color
    let baseSize: CGFloat
    /// `ThinkingOrb.styles`.
    let style: String
    let state: OrbEngine.State

    var body: some View {
        if ThinkingOrb.normalised(style) == ThinkingOrb.typingStyle {
            InterludeDotsView(cue: cue, accent: accent, baseSize: baseSize)
        } else {
            ThinkingOrbView(cue: cue, accent: accent, baseSize: baseSize, state: state)
        }
    }
}
