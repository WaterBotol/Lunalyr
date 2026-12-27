import SwiftUI

/// The instrumental break as three typing dots, as in Text messages'
/// typing bubble but without the bubble, in the lyric colours: small, and all
/// there is on screen besides the wallpaper.
///
/// - They light and hop in turn. With audio capture on, the music's level
///   and onsets swell them (60 ms attack, 250 ms release).
/// - They grow in, gather a little in the last `focusWindow` seconds before
///   the next line, then shrink and fade into its first word.
///
/// Everything the view draws is worked out in `wave` and `pose`, pure
/// functions of the cue, so it can be tested.
enum InterludeDots {
    // MARK: Size and turn

    /// A dot's diameter: this share of the layout's type size, 8...28 pt. (It
    /// was nearly three times that. The owner, 28 Dec 2026: "supposed to be
    /// unobtrusive".)
    static let sizeFactor = 0.2
    static let minDot = 8.0
    static let maxDot = 28.0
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

    // MARK: Audio

    /// The music, smoothed: `level` from loudness and bass, `onset` from
    /// the analyser's beat pulse, both 0...1.
    struct Audio: Equatable {
        var level: Double
        var onset: Double
    }

    /// Level and onset smoothing: rise in `attack` seconds, fall in `release`.
    static let attack = 0.06
    static let release = 0.25
    /// Dot radius: up this much at full level, and this much on an onset.
    static let levelDotGrowth = 0.12
    static let onsetDotGrowth = 0.25

    /// The raw targets from the analyser's levels. `level` is the same
    /// loudness the lyric layer already eases with (`liveEnergy`).
    static func targets(rms: Double, bass: Double, pulse: Double) -> (level: Double, onset: Double) {
        (min(1, max(0, rms * 2.6 + bass * 0.8)), min(1, max(0, pulse)))
    }

    /// One-pole follower with separate attack and release. Stepped once per
    /// frame while a break is on screen.
    struct AudioFollower {
        private(set) var audio = Audio(level: 0, onset: 0)
        private var lastWall: Double?

        static func approach(_ value: Double, _ target: Double, dt: Double) -> Double {
            let tau = target > value ? InterludeDots.attack : InterludeDots.release
            return value + (target - value) * (1 - exp(-dt / tau))
        }

        /// Steps to `wall`; the same `wall` twice returns the same values.
        mutating func step(level: Double, onset: Double, wall: Double) -> Audio {
            let dt = lastWall.map { wall - $0 } ?? 0
            if dt > 0 || dt < -1 || lastWall == nil {
                lastWall = wall
                // A long gap (the break began, or frames stalled) is one frame.
                let step = min(0.1, max(0, dt))
                if step > 0 {
                    audio.level = Self.approach(audio.level, level, dt: step)
                    audio.onset = Self.approach(audio.onset, onset, dt: step)
                }
            }
            return audio
        }
    }

    // MARK: Focus

    /// The last seconds, before the hand-off, in which the dots gather.
    static let focusWindow = 2.0
    /// At full focus they are this size.
    static let focusScale = 0.86

    /// 0...1: how far the dots have gathered, over the `focusWindow` (at most
    /// half the break) that ends as the hand-off begins.
    static func focus(elapsed: Double, span: Double?) -> Double {
        guard let span else { return 0 }
        let end = span - WallpaperMotion.interludeOut
        let window = min(focusWindow, 0.5 * span)
        guard window > 0 else { return 0 }
        return Easing.smoothstep((elapsed - (end - window)) / window)
    }

    // MARK: Pose

    /// Arrival grows from this scale; leaving shrinks to `exitScale`.
    static let enterScale = 0.55
    static let exitScale = 0.30

    struct Pose: Equatable {
        var opacity: Double
        /// Overall scale: arrival x leaving x focus; 1 with Reduce Motion.
        var scale: Double
        /// Dot radius multiplier (the music).
        var dotScale: Double
    }

    static func pose(_ cue: InstrumentalCue, reduceMotion: Bool) -> Pose {
        let audio = reduceMotion ? nil : cue.audio
        let level = audio?.level ?? 0, onset = audio?.onset ?? 0
        let focus = focus(elapsed: cue.elapsed, span: cue.span)
        let arrive = enterScale + (1 - enterScale) * cue.entering
        let leave = 1 - (1 - exitScale) * cue.leaving
        let tighten = 1 - (1 - focusScale) * focus
        return Pose(opacity: cue.opacity,
                    scale: reduceMotion ? 1 : arrive * leave * tighten,
                    dotScale: 1 + levelDotGrowth * level + onsetDotGrowth * onset)
    }

    // MARK: Colour

    /// The two neighbours of a palette with one colour: its hue a step
    /// either way. A neutral (Static white, or its deep charcoal) has no
    /// hue, so its neighbours are `tint` (the album accent) and the accent
    /// a step round.
    static func neighbours(of colour: OKLab, tint: OKLab?) -> (OKLab, OKLab) {
        if colour.chroma <= neutralChroma, let tint {
            let chroma = max(tint.chroma, neighbourMinChroma)
            return (OKLab(l: tint.l, chroma: chroma, hue: tint.hue),
                    OKLab(l: tint.l, chroma: chroma, hue: tint.hue + neighbourHueStep))
        }
        let chroma = max(colour.chroma, neighbourMinChroma)
        return (OKLab(l: colour.l, chroma: chroma, hue: colour.hue + neighbourHueStep),
                OKLab(l: colour.l, chroma: chroma, hue: colour.hue - neighbourHueStep))
    }
    /// At or below this OKLab chroma a colour counts as neutral.
    static let neutralChroma = 0.03
    /// Hue step to the neighbouring colours when the palette has one colour.
    static let neighbourHueStep = 0.4
    static let neighbourMinChroma = 0.06

    /// `primary` as it is, the neighbours made readable and toned like it
    /// (deep on a light wallpaper). For `LyricInkDirector`.
    static func stops(primary: OKLab, neighbours: (OKLab, OKLab), ink: LyricInk) -> [OKLab] {
        func fit(_ source: OKLab) -> OKLab {
            ink.toned(Perceptual.readable(source, background: ink.backdrop, ratio: ink.contrast), source: source)
        }
        return [primary, fit(neighbours.0), fit(neighbours.1)]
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
        let pose = InterludeDots.pose(cue, reduceMotion: reduceMotion)
        let colours = Self.colours(ink: ink, accent: accent)
        let dimmest = ink.contrast >= LyricInk.increasedContrast ? 0.7 : InterludeDots.dimmest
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
        let stops = ink.interludeDots
        guard stops.count == 3 else { return ([accent, accent, accent], .black.opacity(0.25)) }
        return ([stops[1], stops[0], stops[2]].map { Perceptual.color($0) },
                ink.dark > 0.5 ? .white.opacity(0.35) : .black.opacity(0.25))
    }
}
