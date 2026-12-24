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

    /// The five as they are `time` seconds in, `drive` being how much sound
    /// has gone by: each moves on to where the next one was and rests there a
    /// little, once round in a minute and a half or so, sooner when it is loud;
    /// and each wanders a few degrees by itself, so that it is not quite the
    /// same colour when it comes round again.
    static func moved(_ stops: [SIMD4<Float>], time: Double, drive: Double) -> [SIMD4<Float>] {
        // (`drive` starts again at 32,768, a whole number of times round.)
        let gone = time / 26 + drive * 800 / 32_768, whole = gone.rounded(.down), share = simd_smoothstep(0.15, 1, Float(gone - whole))
        let first = Int(whole.truncatingRemainder(dividingBy: Double(stops.count)))
        return stops.indices.map { i in
            let from = stops[(i + first + stops.count) % stops.count], to = stops[(i + first + 1 + stops.count) % stops.count]
            var colour = simd_mix(from, to, SIMD4(repeating: share))
            // Halfway between two far hues lies grey: it keeps its strength.
            let strong = simd_mix(hypot(from.y, from.z), hypot(to.y, to.z), share), left = max(hypot(colour.y, colour.z), 0.001)
            let rich = min(3.5, max(1, 0.95 * strong / left)), turn = 0.24 * Float(sin(time * 2 * .pi / (61 + 9 * Double(i)) + Double(i) * 1.7))
            let c = cos(turn) * rich, s = sin(turn) * rich
            colour = SIMD4(colour.x, colour.y * c - colour.z * s, colour.y * s + colour.z * c, colour.w)
            return colour
        }
    }
}
