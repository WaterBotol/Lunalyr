import SwiftUI

// MARK: - Words burning in and out
//
// A word comes onto the page, and goes from it, as if its ink were paper and
// fire took it: it catches in several places at once, each at its own moment,
// and the ragged holes spread and run together until it is all gone (or, on
// the way in, all there). Only the ink burns; the page under it does not.

/// How the burn looks. All of it is here, to be turned up or down.
struct BookBurn: Equatable {
    /// The whole of its colour: 0 leaves the ragged edges and no fire, 1 is all of it.
    var heat = 1.0
    /// How strong the glow at the edge is, and how wide (ems).
    var glow = 0.85
    var edge = 0.055
    /// How torn the edges are: 0 round holes, 1 very ragged.
    var ragged = 0.62
    /// How far apart the places it catches are (ems): less, more of them.
    var apart = 0.62
    /// How differently in time they catch: 0 all at once, 1 one after another.
    var uneven = 0.50
    /// How much the paper beside it is scorched: none, as only the ink burns.
    var scorch = 0.0

    static let current = BookBurn()

    var colour: Shader.Argument { .float4(heat * glow, max(0.01, edge), heat * scorch, 0) }
    var shape: Shader.Argument { .float4(ragged, max(0.25, apart), min(0.8, max(0, uneven)), 0) }
}

/// One part of a line of type, `progress` (0...1) of the way in or out.
struct BookBurningWord<Word: View>: View {
    let part: BookPage.Part
    let progress: Double
    /// Coming onto the page, or burning off it.
    let coming: Bool
    let seed: Int
    let scale: CGFloat
    /// The face's ascent: the line's view starts that far over its baseline.
    let ascent: Double
    /// The line of type with only this part shown.
    let word: Word
    var burn = BookBurn.current

    var body: some View {
        let state = Shader.Argument.float4(progress, coming ? 1 : 0, Double(abs(seed) % 997) * 0.71, ascent)
        ZStack(alignment: .topLeading) {
            if burn.heat * burn.scorch > 0.001 {
                let margin = 0.4
                Rectangle()
                    .fill(ShaderLibrary.wlBookScorch(.float2(part.x - margin, -0.2), .float(scale), .float2(part.x, max(part.width, 0.3)), state, burn.shape, burn.colour))
                    .frame(width: CGFloat(part.width + 2 * margin) * scale, height: CGFloat(ascent + 0.65) * scale)
                    .offset(x: CGFloat(part.x - margin) * scale, y: -0.2 * scale)
            }
            word.colorEffect(ShaderLibrary.wlBookBurn(.float(scale), state, burn.shape, burn.colour))
        }
        .allowsHitTesting(false)
    }
}

extension BookInk {
    /// How far one of a run of prose words giving way together has gone: each
    /// a little before or after the others.
    static func staggered(_ progress: Double, index: Int, seed: Int) -> Double {
        let turn = Double((index &* 7919 &+ seed &* 104_729) & 0xff) / 255
        return min(1, max(0, progress * 1.5 - turn * 0.5))
    }
}
