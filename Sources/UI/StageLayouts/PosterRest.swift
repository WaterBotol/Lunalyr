import SwiftUI
import simd

// What goes with the words in a layout of moving type, and what happens where
// there are none. Until 26 Dec 2026 every layout had the same small row under
// it for the romanisation and for the voices behind the lead, and the same
// three dots in a break. (The owner: "our romanising and background vocals
// need to look good as well which kinda means you need to devise ways to
// integrate that with each layout", "the instrumentals bits needs to be
// integrated into each layout".) A layout that sets one of these itself says
// so (`PosterLayout.sets`); what it leaves out is set as before.

/// What a layout sets in its own way.
struct PosterSets: OptionSet, Sendable {
    let rawValue: Int
    /// Each word's reading (`PosterLine.Word.reading`), in `plan` and `draw`.
    static let readings = PosterSets(rawValue: 1)
    /// The voices that answer the lead (`PosterLine.answers`), in `plan` and `draw`.
    static let answers = PosterSets(rawValue: 2)
    /// The break in the singing (`PosterLayout.rest`), and its ground stays up through it.
    static let rests = PosterSets(rawValue: 4)
    static let all: PosterSets = [.readings, .answers, .rests]
}

extension PosterLine {
    /// Voices behind the lead: "oh oh", sung over the line or after it.
    struct Answer: Equatable {
        /// Its place among the line's answers.
        var id: Int
        /// As set, without their brackets; `id` counts within the answer.
        var words: [Word]
        /// The lead's word it comes after, or -1 where it comes first.
        var after: Int
        var start: Double { words.first?.start ?? 0 }
        var end: Double { words.map(\.end).max() ?? 0 }
        var text: String { words.map(\.text).joined(separator: " ") }
    }
}

private struct LyricFromPosterRestKey: EnvironmentKey { static let defaultValue = false }
private struct LyricWaitsKey: EnvironmentKey { static let defaultValue: Double? = nil }
extension EnvironmentValues {
    /// The line takes the stage from a break that its layout drew (`PosterStage.fromRest`).
    var lyricFromPosterRest: Bool { get { self[LyricFromPosterRestKey.self] } set { self[LyricFromPosterRestKey.self] = newValue } }
    /// The line is there before it is sung (`PosterStage.waits`).
    var lyricWaits: Double? { get { self[LyricWaitsKey.self] } set { self[LyricWaitsKey.self] = newValue } }
}

// MARK: - A break in the singing

/// One frame of a break: from the moment the line before it lets go of the
/// stage (`takes`) to the moment the next one takes it (`gives`). The layout
/// draws all of it, out of what is on its stage: at `takes` it looks as the
/// line before does at rest, and at `gives` it leaves the stage as the next
/// line's entrance expects it.
struct PosterRest {
    /// The song's.
    var time: Double
    var takes: Double
    /// Infinite where nothing is known to follow.
    var gives: Double
    /// The lines on either side, where they are in this layout: nil before the
    /// first and after the last, and where another layout sets them.
    var before: PosterLine?, after: PosterLine?
    /// The song's other lines, for a layout that shows them (Typeset): what has been sung, the latest first, then what is to come.
    var song: [PosterLine] = []
    /// The line that follows, also where another layout sets it.
    var next: PosterLine? = nil
    var room: PosterRoom
    /// The type size of the stage (`PosterRoom.init`).
    var unit: CGFloat = 60
    var reduceMotion: Bool
    /// It is short, and the page stays as it is, without dots (`DynamicLayout.staysUp`).
    var stays = false
    var paints: PosterPaints? = nil
    /// The paints the line before was sung in, where their ground goes as the break begins (a mix that is one layout).
    var sungIn: PosterPaints? = nil
    /// The paints the whole song lies on, in a mix that is one painted layout (`Weld.based`).
    var base: PosterPaints? = nil
    /// The music now, low to high, 0 to 1, eased; none where it is not heard.
    var bands: [Double] = []
    /// How loud it is, and 1 as a beat falls, dying away over a quarter second.
    var level = 0.0, beat = 0.0

    static let bandCount = 16
    var hears: Bool { !bands.isEmpty }
    /// Seconds since the line before let go, and until the next one comes.
    var since: Double { max(0, time - takes) }
    var left: Double { max(0, gives - time) }
    var span: Double { gives - takes }
    /// 0 to 1: the break taking over the stage, and giving it up.
    var comes: Double { reduceMotion ? 1 : Easing.smoothstep(since / min(0.9, 0.35 * span)) }
    var goes: Double { gives.isFinite ? 1 - Easing.smoothstep(left / min(1.4, 0.4 * span)) : 0 }
    /// How much of the break itself is there: 0 at both its ends.
    var here: Double { comes * (1 - goes) }

    /// How strong the music is at `slot`, 0 the lowest to 1 the highest. Where
    /// it is not heard, a slow swell that wanders over the slots, so the stage
    /// is never dead.
    func voice(_ slot: Double) -> Double {
        let slot = min(1, max(0, slot))
        guard hears else {
            guard !reduceMotion else { return 0.3 }
            let a = sin(time * 1.10 + slot * 7.0), b = sin(time * 0.63 - slot * 11.0 + 1.7), c = sin(time * 1.90 + slot * 3.1 + 0.6)
            return 0.34 + 0.20 * a * b + 0.12 * c
        }
        let at = slot * Double(bands.count - 1), i = min(bands.count - 2, Int(at)), u = at - Double(i)
        guard bands.count > 1 else { return bands[0] }
        return bands[i] * (1 - u) + bands[i + 1] * u
    }

    /// The spectrum's 64 bands in sixteen, each eased: up at once, down gently.
    struct Ear {
        private(set) var bands = [Double](repeating: 0, count: PosterRest.bandCount)
        private(set) var level = 0.0, beat = 0.0
        private var wall: Double?

        /// The same `wall` twice changes nothing.
        mutating func hear(_ raw: [Float], level loud: Double, beat hit: Double, wall now: Double) {
            let dt = wall.map { now - $0 } ?? 0
            guard dt != 0 || wall == nil else { return }
            wall = now
            // (After a pause it is one frame, not all the time since.)
            let step = dt > 0 && dt < 0.5 ? min(0.1, dt) : 1.0 / 60
            func ease(_ value: Double, _ target: Double, up: Double, down: Double) -> Double { value + (target - value) * (1 - exp(-step / (target > value ? up : down))) }
            let each = max(1, raw.count / bands.count)
            for i in bands.indices {
                let some = raw.dropFirst(i * each).prefix(each)
                let target = some.isEmpty ? 0 : Double(some.reduce(0, +)) / Double(some.count)
                bands[i] = ease(bands[i], min(1, max(0, target)), up: 0.035, down: 0.22)
            }
            level = ease(level, min(1, max(0, loud)), up: 0.06, down: 0.30)
            beat = hit > beat ? min(1, hit) : beat * exp(-step / 0.25)
        }
    }
}

struct PosterRestView<L: PosterLayout>: View {
    let rest: PosterRest
    @Environment(\.lyricInk) private var ink
    @Environment(\.displayScale) private var scale

    var body: some View {
        let before = rest.before.map { PosterPlans.plan(L.self, $0, in: rest.room) }
        let after = rest.after.map { PosterPlans.plan(L.self, $0, in: rest.room) }
        let reach = rest.room.reach
        Canvas { context, _ in
            context.translateBy(x: reach.width, y: reach.height)
            // (Words of neither line are drawn: the pen has the nearer one's for its colours.)
            guard let line = rest.before ?? rest.after else { return }
            var pen = PosterPen(context: context, ink: ink, line: line, time: rest.time, scale: scale, still: rest.reduceMotion)
            L.rest(before, after, on: rest, with: &pen)
        }
        .padding(.horizontal, -reach.width).padding(.vertical, -reach.height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

extension LyricComposition {
    /// The layout of moving type this is, if it is one.
    var posterLayout: (any PosterLayout.Type)? {
        switch self {
        case .swell: return SwellLayout.self
        case .squeeze: return SqueezeLayout.self
        case .heavy: return HeavyLayout.self
        case .dive: return DiveLayout.self
        case .rise: return RiseLayout.self
        case .corner: return CornerLayout.self
        case .strobe: return StrobeLayout.self
        case .crossword: return CrosswordLayout.self
        case .finePrint: return FinePrintLayout.self
        case .shadow: return ShadowLayout.self
        case .bothWays: return BothWaysLayout.self
        case .shear: return ShearLayout.self
        case .pour: return PourLayout.self
        case .spill: return SpillLayout.self
        case .register: return RegisterLayout.self
        case .slant: return SlantLayout.self
        case .typeset: return TypesetLayout.self
        case .elbowRoom: return ElbowRoomLayout.self
        case .freshPaint: return FreshPaintLayout.self
        case .everyLine: return EveryLineLayout.self
        case .dynamic: return DynamicLayout.self
        default: return nil
        }
    }
    /// What it sets itself of what goes with the words.
    /// (Never a break: that is a line like any other, `LyricRests`.)
    var posterSets: PosterSets { (posterLayout?.sets ?? wordSets.union(stageSets)).subtracting(.rests) }

    /// A break as this layout draws it.
    @MainActor func posterRest(_ rest: PosterRest) -> AnyView {
        func view<L: PosterLayout>(_ layout: L.Type) -> AnyView { AnyView(PosterRestView<L>(rest: rest)) }
        if posterLayout == nil, wordSets.contains(.rests) { return AnyView(WordsRestView(composition: self, rest: rest)) }
        guard let layout = posterLayout, layout.sets.contains(.rests) else { return AnyView(EmptyView()) }
        return view(layout)
    }
}
