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
        let sum: SIMD4<Float> = stops.reduce(SIMD4<Float>(), +)
        let weights: [Float] = stops.map { (stop: SIMD4<Float>) -> Float in hypot(stop.y, stop.z) }
        let total: Float = weights.reduce(0, +)
        guard total > 0.02 else { return stops }
        let main: Float = atan2(sum.z, sum.y)
        let apart: [Float] = stops.map { (stop: SIMD4<Float>) -> Float in remainder(atan2(stop.z, stop.y) - main, 2 * Float.pi) }
        let squares: Float = zip(apart, weights).reduce(Float(0)) { (sum: Float, one: (Float, Float)) -> Float in sum + one.0 * one.0 * one.1 }
        let spread: Float = (squares / total).squareRoot()
        let much: Float = simd_smoothstep(0.75, 0.15, spread), strongest: Float = weights.max() ?? 0
        // Past yellow lies olive, which looks like mud: gold goes to
        // orange and rose instead, and only a little towards green.
        let gold: Float = simd_smoothstep(0.75, 0.15, abs(remainder(main - 1.55, 2 * Float.pi)))
        return stops.indices.map { (i: Int) -> SIMD4<Float> in
            let stop: SIMD4<Float> = stops[i], way: Float = lean[i % lean.count]
            let share: Float = way > 0 ? 1 - 1.5 * gold : 1 + 0.25 * gold
            let turn: Float = much * (way * share), c: Float = cos(turn), s: Float = sin(turn)
            let weaker: Float = max(1, 0.72 * strongest / max(weights[i], 0.01))
            let rich: Float = 1 + much * (weaker - 1) * 0.8
            let a: Float = (stop.y * c - stop.z * s) * rich, b: Float = (stop.y * s + stop.z * c) * rich
            return SIMD4<Float>(stop.x, a, b, stop.w)
        }
    }

    /// A black and white cover's five for a city at night: very light blues, as
    /// its air is. (White and grey throughout, it looked like a ward: the
    /// owner, 26 Dec 2026.) The more colour a cover has, the less of it, and
    /// none for one that has some of its own. (After `fanned`, which would
    /// make violet and green of them.)
    /// `atLeast`: for a cover whose colours have been given to it.
    static func iced(_ stops: [SIMD4<Float>], atLeast: Float = 0) -> [SIMD4<Float>] {
        guard !stops.isEmpty else { return stops }
        let much = max(atLeast, simd_smoothstep(0.040, 0.012, stops.reduce(Float(0)) { $0 + hypot($1.y, $1.z) } / Float(stops.count)))
        guard much > 0 else { return stops }
        let ways: [Float] = [4.30, 4.50, 4.16, 4.62, 4.38], strong: [Float] = [0.055, 0.075, 0.050, 0.062, 0.090]
        return stops.indices.map { i in
            let stop = stops[i], way = ways[i % 5], blue = SIMD4<Float>(stop.x, strong[i % 5] * cos(way), strong[i % 5] * sin(way), stop.w)
            return simd_mix(stop, blue, SIMD4(repeating: much))
        }
    }

    /// The five as they are `time` seconds in, `drive` being how much sound
    /// has gone by: each moves on to where the next one was and rests there a
    /// little, once round in a minute and a half or so, sooner when it is loud;
    /// and each wanders a few degrees by itself, so that it is not quite the
    /// same colour when it comes round again.
    static func moved(_ stops: [SIMD4<Float>], time: Double, drive: Double) -> [SIMD4<Float>] {
        // (`drive` starts again at 32,768, a whole number of times round.)
        let gone: Double = time / 26 + drive * 800 / 32_768, whole: Double = gone.rounded(.down)
        let share: Float = simd_smoothstep(0.15, 1, Float(gone - whole)), count = stops.count
        let first = Int(whole.truncatingRemainder(dividingBy: Double(stops.count)))
        return stops.indices.map { (i: Int) -> SIMD4<Float> in
            let from: SIMD4<Float> = stops[(i + first + count) % count], to: SIMD4<Float> = stops[(i + first + 1 + count) % count]
            let colour: SIMD4<Float> = simd_mix(from, to, SIMD4<Float>(repeating: share))
            // Halfway between two far hues lies grey: it keeps its strength.
            let one: Float = hypot(from.y, from.z), other: Float = hypot(to.y, to.z)
            let strong: Float = simd_mix(one, other, share), left: Float = max(hypot(colour.y, colour.z), 0.001)
            let rich: Float = min(3.5, max(1, 0.95 * strong / left))
            let once: Double = 61 + 9 * Double(i), phase: Double = time * 2 * Double.pi / once + Double(i) * 1.7
            let turn: Float = 0.24 * Float(sin(phase))
            let c: Float = cos(turn) * rich, s: Float = sin(turn) * rich
            let a: Float = colour.y * c - colour.z * s, b: Float = colour.y * s + colour.z * c
            return SIMD4<Float>(colour.x, a, b, colour.w)
        }
    }
}
