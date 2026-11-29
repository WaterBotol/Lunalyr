import CoreText
import SwiftUI

// MARK: - The song's title in Karaoke mode
//
// Karaoke's two rows sit where the usual title card goes, so in Karaoke mode
// the title moves (work/karaoke-mode-renders/round2/README.md §6): a card in
// the middle through the intro, the title large with the artist under it and
// a short rule in the look's colour between them, gone half a second before
// the first line comes in; then "Title · Artist", small, in a top corner for
// the rest of the song. A song that starts singing at once (under two
// seconds to the first line) has no card, only the corner. Everything is a
// pure function of the song's time.

struct KaraokeTitle: View {
    let title: String
    let artist: String
    let time: Double
    /// When the song's first line comes in (nil: no timed lines).
    let firstAppear: Double?
    var mode: KaraokeTitleMode = .introThenCorner
    var corner: KaraokeOptions.Corner = .topLeading
    /// The rule's colour: the look's sung colour.
    var accent: Color = KaraokeColours.karaokeBlue
    /// Room kept clear at the top (the menu bar, outside the karaoke screen).
    var topInset: CGFloat = 0
    /// The lyric face, heavy, at a size.
    let font: (CGFloat) -> CTFont
    let cache: KaraokeTextCache

    /// The card needs this long before the first line comes in, or there is none.
    static let shortest = 2.0
    /// The card has gone this long before the first line comes in.
    static let clearance = 0.5
    static let fadeIn = 0.45
    static let fadeOut = 0.5
    /// The card rises into place over this long.
    static let rise = 0.8
    /// The corner fades in over this long, as the card leaves.
    static let cornerFade = 0.5
    /// Without timed lines, how long the card stays.
    static let untimedCard = 8.0

    /// Sizes as shares of the layer's height.
    static var titleShare: CGFloat { KaraokeType.Size.title }
    static var artistShare: CGFloat { KaraokeType.Size.artist }
    static var cornerShare: CGFloat { KaraokeType.Size.corner }
    /// The title's baseline, and the artist's below it.
    static let titleBaseline: CGFloat = 0.43
    static let artistDrop: CGFloat = 0.09
    /// The corner's inset from the side (share of width) and top (share of height).
    static let cornerSide: CGFloat = 0.035
    static let cornerTop: CGFloat = 0.065

    /// When the card has gone, or nil for no card.
    static func cardEnd(firstAppear: Double?, mode: KaraokeTitleMode) -> Double? {
        guard mode.intro else { return nil }
        guard let first = firstAppear else { return untimedCard }
        let end = first - clearance
        return end >= shortest ? end : nil
    }

    /// The card's strength at `time` (0 when there is none).
    static func card(at time: Double, end: Double?) -> Double {
        guard let end, time < end else { return 0 }
        return Easing.smoothstep(time / fadeIn) * (1 - Easing.smoothstep((time - end + fadeOut) / fadeOut))
    }

    /// The corner title's strength at `time`.
    static func corner(at time: Double, end: Double?, mode: KaraokeTitleMode) -> Double {
        guard mode.corner else { return 0 }
        let from = end.map { $0 - 0.1 } ?? 0
        return Easing.smoothstep((time - from) / cornerFade)
    }

    /// Whether the title is moving at `time` (so the layer draws every frame).
    static func moves(at time: Double, firstAppear: Double?, mode: KaraokeTitleMode) -> Bool {
        let end = cardEnd(firstAppear: firstAppear, mode: mode)
        if let end, time >= -0.05, time <= max(fadeIn, rise) + 0.05 { return true }
        if let end, time >= end - fadeOut - 0.05, time <= end + 0.05 { return true }
        if mode.corner {
            let from = end.map { $0 - 0.1 } ?? 0
            if time >= from - 0.05, time <= from + cornerFade + 0.05 { return true }
        }
        return false
    }

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in draw(context, size: size) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func edged(_ string: String, size: CGFloat) -> KaraokeText {
        cache.text(string, words: [], start: 0, end: 1, size: size, font: font)
    }

    private func draw(_ context: GraphicsContext, size stage: CGSize) {
        let h = stage.height
        let colours = KaraokeColours.stage()
        let end = Self.cardEnd(firstAppear: firstAppear, mode: mode)
        let card = Self.card(at: time, end: end)
        if card > 0.002, !title.isEmpty {
            let lift = (1 - Easing.smoothstep(time / Self.rise)) * h * 0.015
            let big = edged(title, size: max(12, (h * Self.titleShare).rounded()))
            let room = stage.width * 0.86
            let fit = min(1, room / max(big.width, 1))
            let baseline = h * Self.titleBaseline + lift
            KaraokePainter.draw(big, at: CGPoint(x: (stage.width - big.width * fit) / 2, y: baseline), scale: fit,
                                opacity: card, wipe: big.x0 - big.size, colours: colours, in: context)
            if !artist.isEmpty {
                let small = edged(artist, size: max(10, (h * Self.artistShare).rounded()))
                let smallFit = min(1, room / max(small.width, 1))
                KaraokePainter.draw(small, at: CGPoint(x: (stage.width - small.width * smallFit) / 2,
                                                       y: baseline + h * Self.artistDrop),
                                    scale: smallFit, opacity: card, wipe: small.x0 - small.size,
                                    colours: colours, in: context)
            }
            // The rule, drawn out as the card arrives.
            var rule = context
            rule.opacity = card
            let width = stage.width * 0.12 * Easing.smoothstep((time - 0.2) / 0.6)
            let y = baseline + h * 0.034, thick = max(2, h * 0.006)
            if width > 1 {
                rule.fill(Path(roundedRect: CGRect(x: stage.width / 2 - width / 2 - 2, y: y - 2, width: width + 4,
                                                   height: thick + 4), cornerRadius: 3),
                          with: .color(colours.unsungEdge))
                rule.fill(Path(roundedRect: CGRect(x: stage.width / 2 - width / 2, y: y, width: width, height: thick),
                               cornerRadius: 2), with: .color(accent))
            }
        }
        let small = Self.corner(at: time, end: end, mode: mode)
        guard small > 0.002, !title.isEmpty else { return }
        let label = artist.isEmpty ? title : "\(title)  ·  \(artist)"
        let line = edged(label, size: max(10, (h * Self.cornerShare).rounded()))
        let side = stage.width * Self.cornerSide
        let fit = min(1, stage.width * 0.45 / max(line.width, 1))
        let top = max(h * Self.cornerTop, topInset + h * Self.cornerShare + h * 0.012)
        let x = corner == .topLeading ? side : stage.width - side - line.width * fit
        KaraokePainter.draw(line, at: CGPoint(x: x, y: top), scale: fit, opacity: small * 0.92,
                            wipe: line.x0 - line.size, colours: colours, in: context)
    }
}

/// Room the karaoke corner title keeps clear at the top of the layer: the
/// menu bar's height on a wallpaper beneath it (set by the wallpaper window).
private struct KaraokeTopInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var karaokeTopInset: CGFloat {
        get { self[KaraokeTopInsetKey.self] }
        set { self[KaraokeTopInsetKey.self] = newValue }
    }
}

extension KaraokeLook {
    /// The look's own colour, for the title's rule and the score.
    var accent: Color {
        switch self {
        case .stage, .scroll: return KaraokeColours.karaokeBlue
        case .neon: return KaraokeColours.neonGlow
        case .band: return KaraokeColours.bandGold
        case .textMessages: return TextThread.violet
        }
    }
}
