import SwiftUI

// MARK: - The voice in the letters
//
// Spoken, Cutout and Fable brought a word in and then held it still while it
// was sung (the owner, 24 Dec 2026: their ideas "were already good just
// needed full refinement and make it feel alive"). The voice now goes through
// the word: each letter answers as it is reached, a held note keeps them
// moving, and they come to rest once the word is over. macOS 15 and later,
// in scripts whose letters can be parted; never under Reduce Motion.

struct LetterVoice: Equatable {
    /// Spoken's letters swell from the foot, Cutout's pieces jostle, and
    /// Fable's hop.
    enum Manner { case press, jostle, dance }
    var manner: Manner
    /// Seconds since the word's onset, and how long it is sung.
    var age: Double, length: Double
    var size: CGFloat
    var seed = 7
    var rightToLeft = false

    static func make(_ manner: Manner, text: String, start: Double, end: Double, at time: Double, size: CGFloat, seed: UInt64,
                     still: Bool) -> LetterVoice? {
        guard !still, LivelyGlyphHook.lettersCanMove, LyricScript.allowsGlyphMotion(text) else { return nil }
        let age = time - start, length = max(0.12, end - start)
        // Cutout's pieces are never set quite straight; the others are at rest.
        guard manner == .jostle || (age > -0.1 && age < length + rest) else { return nil }
        return LetterVoice(manner: manner, age: age, length: length, size: size, seed: Int(seed % 9973), rightToLeft: LyricScript.isRightToLeft(text))
    }

    /// Seconds after its last letter in which everything has come to rest.
    static let rest = 0.9

    /// A letter under the voice: up as it is reached, and slowly back.
    static func swell(_ k: Double) -> Double { Easing.smoothstep((k + 0.1) / 0.2) * (1 - Easing.smoothstep((k - 0.08) / 0.55)) }
    /// A knock, from rest and back to it.
    static func knock(_ k: Double) -> Double { k > 0 ? 2 * Easing.smoothstep(k / 0.07) * exp(-6.5 * k) * sin(14 * k) : 0 }

    /// A letter's place while it is sung; `share` is how far along the word it is.
    func pose(index: Int, share: Double) -> LetterEntrance.Pose {
        var p = LetterEntrance.Pose()
        let k = age - share * length, up = Self.swell(k)
        // A held note: nothing under 0.6 s, whole from about a second.
        let long = Easing.smoothstep((length - 0.6) / 0.6)
        let held = long * Easing.smoothstep((age - 0.25) / 0.5) * (1 - Easing.smoothstep((age - length + 0.1) / 0.5))
        func rnd(_ n: Int) -> Double { LivelyAction.rnd(seed, index + 1, n) - 0.5 }
        p.ay = 0
        switch manner {
        case .press:
            let wave = held * (0.5 + 0.5 * sin(5.5 * age - share * 5))
            p.sy = 1 + 0.2 * up + 0.13 * wave; p.sx = 1 + 0.05 * up + 0.03 * wave
        case .jostle:
            let struck = Self.knock(k), side: Double = index.isMultiple(of: 2) ? 1 : -1
            p.ay = 0.36
            p.turn = rnd(1) * 10 + side * 10 * struck + held * 4.5 * sin(8 * age + rnd(2) * 6)
            p.dy = rnd(3) * 0.08 - 0.1 * up; p.sx = 1 + rnd(4) * 0.14 + 0.07 * up; p.sy = p.sx
        case .dance:
            let wave = held * (0.5 + 0.5 * sin(6 * age - share * 5.5)), side: Double = index.isMultiple(of: 2) ? 1 : -1
            p.dy = -0.17 * up - 0.09 * wave; p.turn = side * (5 * up + 2 * wave)
            p.sy = 1 + 0.05 * up; p.sx = 1 - 0.02 * up
        }
        return p
    }

    func apply(index: Int, share: Double, rect: CGRect, baseline: CGFloat, to c: inout GraphicsContext) {
        let p = pose(index: index, share: rightToLeft ? 1 - share : share), y = baseline - size * CGFloat(p.ay)
        c.translateBy(x: rect.midX, y: y + size * CGFloat(p.dy))
        c.rotate(by: .degrees(p.turn))
        c.scaleBy(x: p.sx, y: p.sy)
        c.translateBy(x: -rect.midX, y: -y)
    }
}

private struct LetterVoiceKey: EnvironmentKey { static let defaultValue: LetterVoice? = nil }
extension EnvironmentValues {
    /// The voice going through a word, for its `Text` (`LivelyGlyphHook`).
    var lyricVoice: LetterVoice? {
        get { self[LetterVoiceKey.self] }
        set { self[LetterVoiceKey.self] = newValue }
    }
}

@available(macOS 15.0, *)
struct LetterVoiceRenderer: TextRenderer {
    let voice: LetterVoice
    var held: LivelyHeldSwell? = nil
    var displayPadding: EdgeInsets {
        let room = voice.size * 0.35 + 4
        return EdgeInsets(top: room, leading: room, bottom: room, trailing: room)
    }
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var slices: [Text.Layout.RunSlice] = []
        for line in layout { for run in line {
            if run[LivelyStill.self] != nil { context.draw(run) } else { slices += Array(run) }
        } }
        let rects = slices.map(\.typographicBounds.rect)
        guard let left = rects.map(\.minX).min(), let right = rects.map(\.maxX).max() else { return }
        for (index, slice) in slices.enumerated() {
            let share = Double((rects[index].midX - left) / max(1, right - left)), base = slice.typographicBounds.origin.y
            var c = context
            held?.apply(along: share, count: slices.count, rect: rects[index], baseline: base, to: &c)
            voice.apply(index: index, share: share, rect: rects[index], baseline: base, to: &c)
            c.draw(slice, options: .disablesSubpixelQuantization)
        }
    }
}
