import Foundation
import simd

/// The five colours a visualiser is drawn in, OKLab, from the cover's five.
enum SceneColours {
    /// Which way each goes when the cover is all one hue: its neighbours on
    /// the wheel, blue to teal and violet, red to orange and magenta.
    private static let lean: [Float] = [0, 0.55, -0.9, -0.5, 0.9]

    /// `stops` as they are when the cover has several hues; a cover that is
    /// all one is fanned out round it, or the scene is a single colour. A
    /// grey cover stays grey. (It has no steps in it: one song's colours
    /// fade into the next one's through here.)
    static func fanned(_ stops: [SIMD4<Float>]) -> [SIMD4<Float>] {
        let sum = stops.reduce(SIMD4<Float>(), +), weights = stops.map { hypot($0.y, $0.z) }, total = weights.reduce(0, +)
        guard total > 0.02 else { return stops }
        let main = atan2(sum.z, sum.y)
        let apart = stops.map { stop in remainder(atan2(stop.z, stop.y) - main, 2 * .pi) }
        let spread = sqrt(zip(apart, weights).reduce(0) { $0 + $1.0 * $1.0 * $1.1 } / total)
        let much = simd_smoothstep(0.75, 0.15, spread), strongest = weights.max() ?? 0
        // Past yellow lies olive, which looks like mud: gold goes to
        // orange and rose instead, and only a little towards green.
        let gold = simd_smoothstep(0.75, 0.15, abs(remainder(main - 1.55, 2 * .pi)))
        return stops.enumerated().map { i, stop in
            let way = lean[i % lean.count], turn = much * (way > 0 ? way * (1 - 1.5 * gold) : way * (1 + 0.25 * gold)), c = cos(turn), s = sin(turn)
            let rich = 1 + much * (max(1, 0.72 * strongest / max(weights[i], 0.01)) - 1) * 0.8
            return SIMD4(stop.x, (stop.y * c - stop.z * s) * rich, (stop.y * s + stop.z * c) * rich, stop.w)
        }
    }
}
