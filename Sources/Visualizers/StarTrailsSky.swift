import Foundation
import simd

/// The reference nebula provides the light and shape. Album mode adds a
/// separate field of nine cover tints, so colour can vary across the sky
/// independently of the cloud density.
struct StarTrailsSky: Equatable {
    static let originalColours: [SIMD3<Double>] = [
        [0.031, 0.008, 0.075], // Deep sky
        [0.055, 0.035, 0.112], [0.082, 0.043, 0.145], [0.118, 0.059, 0.188], [0.180, 0.078, 0.259],
        [0.235, 0.110, 0.310], [0.298, 0.141, 0.353], [0.360, 0.165, 0.392], // Cloud ramp
        [0.647, 0.282, 0.565], [0.831, 0.369, 0.706], // Wisps
        [1.0, 0.97, 1.0], // Dust stars
    ]
    static let count = originalColours.count
    static let tintCount = 9

    /// Linear RGB, scaled to at most unit luminance. W is the strength of
    /// the album effect, also used for the nebula's softness.
    let tints: [SIMD4<Double>]
    static let original = StarTrailsSky(tints: Array(repeating: SIMD4(1, 1, 1, 0), count: tintCount))

    static func album(_ palette: AlbumWallpaperPalette) -> StarTrailsSky {
        StarTrailsSky(tints: palette.artworkStops.map { rgb in
            let colour = SIMD3<Double>(rgb)
            let luminance = Perceptual.luminance(sRGB: colour)
            let linear = SIMD3(Perceptual.linear(colour.x), Perceptual.linear(colour.y), Perceptual.linear(colour.z))
            // Keep a little of the cover's light and dark structure. The
            // shader multiplies this by the original cloud luminance.
            let gain = 0.68 + 0.28 * sqrt(luminance)
            let tint = luminance > 0.0005 ? linear * (gain / luminance) : SIMD3(repeating: gain)
            return SIMD4(tint.x, tint.y, tint.z, 1)
        })
    }

    /// The album sky `weight` of the way from the original (0) to the
    /// cover's (1), as the three lags of `StarTrailsSkyFade` blend them:
    /// the wallpaper's palette fade passes its album weight here.
    static func album(_ palette: AlbumWallpaperPalette?, weight: Double) -> StarTrailsSky {
        let clamped = min(1, max(0, weight.isFinite ? weight : 1))
        guard let palette, clamped > 0 else { return .original }
        let full = album(palette)
        guard clamped < 1 else { return full }
        var tints: [SIMD4<Double>] = []
        for (from, to) in zip(original.tints, full.tints) {
            let change: SIMD4<Double> = to - from
            let tint: SIMD4<Double> = from + change * clamped
            tints.append(tint)
        }
        return StarTrailsSky(tints: tints)
    }

    static let packedOriginal = originalColours.map { colour in
        SIMD4<Float>(Float(colour.x), Float(colour.y), Float(colour.z), 0)
    }
}

/// Three equal lags blend the album's tints and effect strength in linear
/// light. A new cover arrives over about 2.5 seconds without a pop.
struct StarTrailsSkyFade {
    static let tau = 0.42
    private(set) var target: StarTrailsSky
    private var a: [SIMD4<Double>], b: [SIMD4<Double>], c: [SIMD4<Double>]

    init(_ sky: StarTrailsSky) {
        target = sky
        a = sky.tints; b = sky.tints; c = sky.tints
    }

    mutating func aim(at sky: StarTrailsSky) {
        target = sky
    }

    mutating func step(_ dt: Double) {
        guard dt > 0 else { return }
        let k = 1 - exp(-dt / Self.tau)
        for i in target.tints.indices {
            a[i] += (target.tints[i] - a[i]) * k
            b[i] += (a[i] - b[i]) * k
            c[i] += (b[i] - c[i]) * k
        }
    }

    func write(into out: UnsafeMutablePointer<SIMD4<Float>>) {
        for (i, colour) in StarTrailsSky.packedOriginal.enumerated() { out[i] = colour }
        for (i, tint) in c.enumerated() {
            let goal = target.tints[i]
            let value = simd_distance(tint, goal) < 1e-7 ? goal : tint
            out[StarTrailsSky.count + i] = SIMD4<Float>(value)
        }
    }
}
