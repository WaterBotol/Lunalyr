import SwiftUI

// MARK: - Moonlight (approved 23 Nov 2026)
//
// A cool silver sheen sweeps across the letters from the leading side and
// the ink cools behind it, then everything fades. No rays, no halo.
// (Sunlight, the warm one with rays, was dropped on 3 Dec 2026: the owner
// found it looked generated.)

extension LivelyAction {
    /// Where the sheen's centre is across the word: 0 the leading edge, 1
    /// the far one; it crosses once, in about a second.
    static func moonSweep(_ t: Double) -> Double { -0.35 + 1.75 * ss5((t - 0.06) / 1.05) }

    /// How lit the word is: up over half a second, held, down over the
    /// last 0.75 s.
    static func moonLit(_ t: Double, duration D: Double) -> Double {
        guard t > 0, t < D else { return 0 }
        return ss5(t / 0.5) * (1 - ss5((t - (D - 0.8)) / 0.75))
    }

    /// The tint the letters cool to, and the sheen's brighter core.
    static let moonTint: (r: Float, g: Float, b: Float) = (0.80, 0.88, 1.0)
    static let moonSheen: (r: Float, g: Float, b: Float) = (0.95, 0.98, 1.0)
}

extension LivelyPose {
    /// The whole word: it cools and lifts a hair toward the light.
    static func moonlight(t: Double, duration D: Double, intensity A: Double) -> LivelyPose {
        typealias L = LivelyAction
        var pose = LivelyPose()
        let lit = L.moonLit(t, duration: D)
        pose.cool = 0.3 * A * lit
        pose.glow = 0.3 * lit * A
        pose.dy = -0.03 * A * lit
        let s = 0.025 * A * lit
        pose.sx = 1 + s
        pose.sy = 1 + s
        pose.anchorY = 1
        return pose
    }
}

@available(macOS 15.0, *)
extension LivelyGlyphRenderer {
    /// A letter: drawn, then washed in the cool tint where the sheen
    /// has passed, and lit by the sheen's band itself, a slanted soft stripe
    /// across the whole word, so it crosses each letter smoothly.
    func moonlightGlyph(_ g: Glyph, word: CGRect, in context: GraphicsContext) {
        typealias L = LivelyAction
        let t = state.t, D = state.duration, A = state.intensity, size = state.size
        context.draw(g.slice)
        let lit = L.moonLit(t, duration: D)
        guard lit > 0.002 else { return }
        let sweep = L.moonSweep(t)
        // Behind the sheen: the letter keeps a cool wash until the light fades.
        let passed = L.ss((sweep - g.along) / 0.3)
        let wash = Float(min(0.65, 0.62 * passed * lit * A))
        if wash > 0.004 {
            var tinted = context
            tinted.addFilter(.colorMatrix(Self.flat(L.moonTint, alpha: wash)))
            tinted.draw(g.slice)
        }
        // The sheen: a soft slanted band, brightest at its centre. In a
        // right-to-left word it crosses from the right, slanted the other way.
        let backwards: Bool = readsBackwards
        let across: CGFloat = word.width * CGFloat(sweep)
        let x: CGFloat = backwards ? word.maxX - across : word.minX + across
        let band = max(size * 0.45, word.width * 0.16)
        guard x + band > g.rect.minX, x - band < g.rect.maxX else { return }
        var sheen = context
        let slant: CGFloat = band * 0.45 * (backwards ? -1 : 1)
        let core = Color.white
        sheen.clipToLayer { layer in
            layer.fill(Path(g.rect.insetBy(dx: -size * 0.2, dy: -size * 0.3)), with: .linearGradient(
                Gradient(stops: [
                    .init(color: core.opacity(0), location: 0),
                    .init(color: core.opacity(0.55), location: 0.35),
                    .init(color: core, location: 0.5),
                    .init(color: core.opacity(0.55), location: 0.65),
                    .init(color: core.opacity(0), location: 1),
                ]),
                startPoint: CGPoint(x: x - band, y: word.midY + slant), endPoint: CGPoint(x: x + band, y: word.midY - slant)))
        }
        sheen.addFilter(.colorMatrix(Self.flat(L.moonSheen, alpha: Float(min(0.97, 0.97 * A * L.ss(lit / 0.4))))))
        sheen.draw(g.slice)
    }

    /// A colour matrix that paints a glyph one colour at `alpha` of its coverage.
    static func flat(_ rgb: (r: Float, g: Float, b: Float), alpha: Float) -> ColorMatrix {
        var matrix = ColorMatrix()
        matrix.r1 = 0; matrix.r5 = rgb.r
        matrix.g2 = 0; matrix.g5 = rgb.g
        matrix.b3 = 0; matrix.b5 = rgb.b
        matrix.a4 = alpha
        return matrix
    }
}
