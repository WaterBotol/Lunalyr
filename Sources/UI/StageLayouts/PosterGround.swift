import SwiftUI
import simd

// The ground Shear, Pour and Register are painted on (the owner, 26 Dec
// 2026, of the second reel of sketches: "All seven"). It is drawn once under
// all the lines, not by each of them, so it goes on from line to line; in a
// break in the singing it leaves the wallpaper alone, and comes back ahead of
// the next line. Where a ground would cover what is somebody else's (floating
// lyrics, a see-through wallpaper, a lyric card) there is none, and the same
// layouts are drawn in the lyric colour alone.

/// Whether a layout that paints a ground has one here.
enum LyricGround {
    /// The line paints its own: a line shown by itself, in a preview.
    case own
    /// The lyric layer paints it under all the lines (`PosterGroundLayer`).
    case layer
    /// None.
    case none
}

private struct LyricGroundKey: EnvironmentKey { static let defaultValue = LyricGround.own }
private struct PosterPaintsKey: EnvironmentKey {
    static let defaultValue = PosterPaints.make([paint(0xF4452F), paint(0x5A1E78), paint(0x14327A), paint(0x0C5C4A)])
    private static func paint(_ hex: Int) -> OKLab {
        let red = Double((hex >> 16) & 255), green = Double((hex >> 8) & 255), blue = Double(hex & 255)
        return Perceptual.oklab(sRGB: SIMD3<Double>(red, green, blue) / 255)
    }
}
private struct LyricMixPaintsKey: EnvironmentKey { static let defaultValue = false }
private struct LyricMixTypeKey: EnvironmentKey { static let defaultValue: MixType? = nil }
extension EnvironmentValues {
    /// The line is in a mix whose layouts paint their own grounds (`LyricMix.paints`).
    var lyricMixPaints: Bool {
        get { self[LyricMixPaintsKey.self] }
        set { self[LyricMixPaintsKey.self] = newValue }
    }
    /// The two typefaces of the mix the line is in.
    var lyricMixType: MixType? {
        get { self[LyricMixTypeKey.self] }
        set { self[LyricMixTypeKey.self] = newValue }
    }
    var lyricGround: LyricGround {
        get { self[LyricGroundKey.self] }
        set { self[LyricGroundKey.self] = newValue }
    }
    /// The song's paints (`PosterPaints`), for a layout with a ground.
    var posterPaints: PosterPaints {
        get { self[PosterPaintsKey.self] }
        set { self[PosterPaintsKey.self] = newValue }
    }
}

/// Whether a ground covers the whole wallpaper: what is under it rests. Apart
/// from a Book page's (`BookCoversWallpaper`), which also ends a music video.
struct GroundCoversWallpaper: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

// MARK: - Paint

/// Two colours that read on one another, either way round.
struct PosterPaint: Equatable {
    /// Deep enough for light type, and for the translation's and the title's.
    var field: OKLab
    /// Light, with a colour of its own.
    var type: OKLab
    /// The field, and the type, turned away from the light.
    var shade: OKLab { OKLab(l: field.l * 0.56, a: field.a * 0.8, b: field.b * 0.8) }
    var dimmed: OKLab { Perceptual.mix(type, shade, 0.72) }
}

/// The colours a song's grounds are painted in, all from its cover.
struct PosterPaints: Equatable {
    /// Four, each unlike the one before it.
    var all: [PosterPaint]
    /// Almost white, and three inks that make a deep colour where they lie
    /// over one another (`GraphicsContext.BlendMode.multiply`).
    var paper: OKLab
    var inks: [OKLab]

    /// A line's own, by its place in the song.
    func line(_ seed: Int, _ next: Int = 0) -> PosterPaint { all[(((seed + next) % all.count) + all.count) % all.count] }

    /// What may be printed on a paint: its own type, then the song's other types
    /// that read on it. (The owner, 26 Dec 2026: "general colour variation in
    /// lyrics is nice for any layout".)
    func types(on paint: PosterPaint) -> [OKLab] {
        let field = Perceptual.luminance(paint.field)
        return all.map(\.type).reduce(into: [paint.type]) { types, type in
            guard Perceptual.contrast(Perceptual.luminance(type), field) >= 4.5,
                  types.allSatisfy({ simd_distance(SIMD3($0.l, $0.a, $0.b), SIMD3(type.l, type.a, type.b)) > 0.06 }) else { return }
            types.append(type)
        }
    }

    /// From the cover's colours, the first the strongest. A cover with next to
    /// no colour gets night, ink and a very light blue (the owner, 26 Dec 2026).
    static func make(_ colours: [OKLab]) -> PosterPaints {
        let key = colours.map { [Int(($0.l * 40).rounded()), Int(($0.a * 100).rounded()), Int(($0.b * 100).rounded())] }
        if let known = known.first(where: { $0.key == key }) { return known.paints }
        let paints = work(colours)
        if known.count > 7 { known.removeFirst() }
        known.append((key, paints))
        return paints
    }
    private static let lock = NSLock()
    private nonisolated(unsafe) static var kept: [(key: [[Int]], paints: PosterPaints)] = []
    private static var known: [(key: [[Int]], paints: PosterPaints)] {
        get { lock.withLock { kept } }
        set { lock.withLock { kept = newValue } }
    }

    private static func work(_ colours: [OKLab]) -> PosterPaints {
        var hues: [Double] = []
        for colour in colours where colour.chroma > 0.03 && hues.allSatisfy({ LyricHighlight.hueDistance($0, colour.hue) > 0.42 }) { hues.append(colour.hue) }
        guard let first = hues.first else {
            let blue = 4.35, pale = OKLab(l: 0.90, chroma: 0.035, hue: blue)
            let deep = [(0.24, 0.025), (0.42, 0.045), (0.31, 0.035), (0.48, 0.05)]
            return PosterPaints(all: deep.map { PosterPaint(field: OKLab(l: $0.0, chroma: $0.1, hue: blue), type: pale) },
                                paper: OKLab(l: 0.955, chroma: 0.012, hue: blue),
                                inks: [OKLab(l: 0.66, chroma: 0.05, hue: blue), OKLab(l: 0.74, chroma: 0.035, hue: blue - 0.6), OKLab(l: 0.80, chroma: 0.03, hue: blue + 0.6)])
        }
        // A cover of one colour or two: neighbours of its own, one of them well away.
        for step in [0.75, -0.75, 2.4, -1.5] where hues.count < 4 {
            let hue = first + step
            if hues.allSatisfy({ LyricHighlight.hueDistance($0, hue) > 0.42 }) { hues.append(hue) }
        }
        var fields: [OKLab] = []
        for hue in hues.prefix(4) { fields.append(field(hue, unlike: fields)) }
        let all = fields.indices.map { i in PosterPaint(field: fields[i], type: type(on: fields[i], hue: hues[(i + 1) % hues.count])) }
        // Inks need to be well apart, or three of them are one.
        var turned = [first]
        for hue in hues.dropFirst() where turned.count < 3 && turned.allSatisfy({ LyricHighlight.hueDistance($0, hue) > 1.2 }) { turned.append(hue) }
        for step in [2.1, -2.1, 1.3, -1.3] where turned.count < 3 && turned.allSatisfy({ LyricHighlight.hueDistance($0, first + step) > 1.2 }) { turned.append(first + step) }
        let inks = turned.map { hue -> OKLab in
            let l = 0.70 + 0.13 * max(0, 1 - LyricHighlight.hueDistance(hue, 1.75) / 0.9)
            return OKLab(l: l, chroma: min(0.19, LyricHighlight.maxChroma(l: l, hue: hue) * 0.94), hue: hue)
        }
        return PosterPaints(all: all, paper: OKLab(l: 0.955, chroma: 0.022, hue: first), inks: inks)
    }

    /// A deep, clean colour of about this hue, never brown, olive or brick,
    /// and plainly another than those there are. (Yellow has no deep one:
    /// its ground is the nearest red or green.)
    private static func field(_ hue: Double, unlike others: [OKLab]) -> OKLab {
        var best = OKLab(l: 0.45, chroma: 0.10, hue: hue), least = Double.infinity
        for turn in stride(from: -88.0, through: 88, by: 8) {
            let h = hue + turn * .pi / 180
            for l in [0.40, 0.45, 0.50, 0.54] {
                let colour = OKLab(l: l, chroma: min(0.185, LyricHighlight.maxChroma(l: l, hue: h) * 0.92), hue: h)
                guard !LyricHighlight.isMuddy(colour) else { continue }
                let near: Double = others.map { (other) -> Double in
                    let light: Double = abs(other.l - l), a: Double = abs(other.a - colour.a), b: Double = abs(other.b - colour.b)
                    return light + a + b
                }.min() ?? 1
                let off: Double = abs(turn) / 48, light: Double = abs(l - 0.47) * 2, close: Double = max(0, 0.14 - near) * 30
                let cost: Double = off + light - colour.chroma * 3 + close
                if cost < least { least = cost; best = colour }
            }
        }
        return best
    }

    /// Light type in another of the song's colours, 4.5 to 1 on `field`.
    private static func type(on field: OKLab, hue: Double) -> OKLab {
        var l = 0.86
        while l < 0.985 {
            let colour = OKLab(l: l, chroma: min(0.10, LyricHighlight.maxChroma(l: l, hue: hue) * 0.8), hue: hue)
            if Perceptual.contrast(Perceptual.luminance(colour), Perceptual.luminance(field)) >= 4.6 { return colour }
            l += 0.01
        }
        return LyricHighlight.lightInk(field)
    }
}

extension OKLab { var colour: Color { Perceptual.color(self) } }

// MARK: - When it is there

/// One moment of a ground.
struct PosterGround {
    var time: Double
    /// The line it is painted for, and the one it was painted for before, if
    /// the ground has stayed up between the two.
    var line: PosterLine
    var before: PosterLine?
    /// When it turns from that one's to this one's: the moment the stage is
    /// handed over, so the two move as one.
    var turns: Double
    /// As the line's own view has them (`PosterStage`), so that both work out
    /// the same moves: when the stage is handed to it and on from it, nil
    /// where it comes or leaves by itself, and when it leaves then.
    var comes: Double? = nil, goes: Double? = nil, exitStart = Double.infinity
    /// 0 to 1: how much of it is there. 1 throughout the singing; it comes
    /// ahead of the first line after a break and goes after the last.
    var here: Double
    /// On its way out (`here` falls).
    var leaving: Bool
    var room: PosterRoom
    var reduceMotion: Bool
    var paints: PosterPaints
    /// The break it stays up through, in a layout that draws its breaks (`PosterSets.rests`).
    var rest: PosterRest? = nil

    var paint: PosterPaint { paints.line(line.seed) }
    var paintBefore: PosterPaint { paints.line(before?.seed ?? line.seed) }

    /// How long a break in the singing is before the ground makes room for
    /// the wallpaper, and how long it takes to come and to go.
    static let rest = 4.0, move = 0.75

    /// `starts`, `leaves`: the line's first word, and its last leaving.
    /// `joins`, `joined`: whether the ground stays up from the line before,
    /// and on to the one after.
    static func here(at time: Double, starts: Double, leaves: Double, joins: Bool, joined: Bool) -> (here: Double, leaving: Bool) {
        let come = joins ? 1 : min(1, max(0, (time - starts + move + 0.12) / move))
        let go = joined ? 0 : min(1, max(0, (time - leaves - 0.10) / move))
        return (min(come, 1 - go), go > 0)
    }
}

extension LyricComposition {
    /// What lies behind the translation and the title (`PosterLayout.under`).
    @MainActor func groundUnder(_ line: Int, _ paints: PosterPaints) -> OKLab {
        switch self {
        case .pour: return PourLayout.under(line, paints)
        case .register: return RegisterLayout.under(line, paints)
        default: return ShearLayout.under(line, paints)
        }
    }
}

// MARK: - The base

/// The paint a whole song lies on in a mix that is one painted layout (`Weld.based`): another colour for each part of it, and
/// the layouts' own grounds come and go on top. The next part's slides in over it in bands, every other one the other way.
struct PosterBase: Equatable {
    var colour: OKLab, next: OKLab? = nil
    /// 0 to 1: how much of the next one's is there.
    var share = 0.0
    var room: PosterRoom, reduceMotion: Bool
    /// What is written lies on.
    var under: OKLab { share > 0.5 ? next ?? colour : colour }
    /// The next one is there this long before its first word, and takes this long.
    static let ahead = 0.02, takes = 0.42
}

struct PosterBaseLayer: View {
    let base: PosterBase
    /// Only the top of it, this high: the strip over the menu bar.
    var top: CGFloat? = nil

    var body: some View {
        let reach = base.room.reach, stage = base.room.whole, picture = base.room.picture.insetBy(dx: -1, dy: -1)
        Canvas { context, _ in
            context.translateBy(x: reach.width, y: reach.height)
            guard let next = base.next, base.share > 0 else { context.fill(Path(picture), with: .color(base.colour.colour)); return }
            if base.reduceMotion || base.share >= 1 { context.fill(Path(picture), with: .color(Perceptual.mix(base.colour, next, Easing.smoothstep(base.share)).colour)); return }
            context.fill(Path(picture), with: .color(base.colour.colour))
            var bands = Path()
            let high = picture.height / Double(Weld.bands), last = 0.055 * Double(Weld.bands - 1)
            for b in 0..<Weld.bands {
                let wide = picture.width * Easing.smoothstep((base.share - 0.055 * Double(b)) / (1 - last))
                bands.addRect(CGRect(x: b % 2 == 0 ? picture.minX : picture.maxX - wide, y: picture.minY + high * Double(b), width: wide, height: high + 0.5))
            }
            context.fill(bands, with: .color(next.colour))
        }
        .frame(width: stage.width + 2 * reach.width, height: top ?? stage.height + 2 * reach.height)
        .frame(width: top == nil ? stage.width : nil, height: top == nil ? stage.height : nil)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Drawing it

/// The ground under the lines, as high and wide as the screen.
struct PosterGroundLayer: View {
    let composition: LyricComposition
    let ground: PosterGround
    /// Only the top of it, this high: the strip over the menu bar.
    var top: CGFloat? = nil

    var body: some View {
        switch composition {
        case .shear: AnyView(canvas(ShearLayout.self))
        case .pour: AnyView(canvas(PourLayout.self))
        case .register: AnyView(canvas(RegisterLayout.self))
        default: AnyView(EmptyView())
        }
    }

    private func canvas<L: PosterLayout>(_ layout: L.Type) -> some View {
        let here = PosterPlans.plan(L.self, ground.line, in: ground.room), before = ground.before.map { PosterPlans.plan(L.self, $0, in: ground.room) }
        let reach = ground.room.reach, stage = ground.room.whole
        return Canvas { context, _ in
            guard ground.here > 0 else { return }
            context.translateBy(x: reach.width, y: reach.height)
            L.ground(here, before: before, on: ground, in: &context)
        }
        .frame(width: stage.width + 2 * reach.width, height: top ?? stage.height + 2 * reach.height)
        .frame(width: top == nil ? stage.width : nil, height: top == nil ? stage.height : nil)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
