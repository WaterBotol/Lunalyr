import SwiftUI
import simd

// A mix that is one layout, made of several of ours. (The owner, 27 Dec 2026:
// "its meant to behave as a singular layout in terms of performance and how it
// draws but its supposed to look like several different ones joined together",
// and of the first two, which only took hints from ours: "i dont see our
// layouts in there at all"; then "not one part per song but maybe several for a
// part as long as its visually cohesive", "similar looking ideas with similar
// themes going together work out better".)
//
// So every line is drawn by one of our layouts, with that layout's own code and
// everything it does: the accordion, the dive, the paint. What makes them one is
// here: a set of layouts that are alike to begin with, one typeface in capitals
// for all of them, and joins in which the line that goes and the line that comes
// are moved by one and the same thing. Between two lines of one layout its own
// hand-over stays.

/// A line in the layout that it is given.
struct WeldPlan {
    var kind: LyricComposition
    var line: PosterLine, room: PosterRoom
    /// That layout's own plan.
    var plan: Any
}

/// How one of the layouts gives way to another.
enum WeldJoin {
    /// A wall goes across: the old line is pressed flat against one side as the new one opens from the other.
    case across
    /// The same from the foot up.
    case up
    /// The camera flies on through the old line, to the new one that lies behind it.
    case through
    /// It draws back from the old one until the new one is in the picture.
    case back
    /// The old line falls over backwards, and the new one stands up from its foot.
    case over
    /// Both are cut into bands: the old ones slide out, every other one the other way, and the new ones in behind them.
    case cut
}

/// A layout made of others.
@MainActor
protocol WeldedLayout: PosterLayout where Plan == WeldPlan {
    nonisolated static var composition: LyricComposition { get }
    /// All in the system's black capitals, whatever typeface each has by itself (`PosterRoom.one`).
    nonisolated static var one: Bool { get }
    static func join(_ old: LyricComposition, _ new: LyricComposition) -> WeldJoin
}

enum Weld {
    /// The layouts of a welded mix, by the part of the song: each keeps the stage for two lines, so that its own way from
    /// one line to the next is seen.
    static func kinds(_ mix: LyricComposition, _ part: SongPart) -> [LyricComposition] {
        switch (mix, part) {
        case (.elbowRoom, .verse): return [.swell, .rise]
        case (.elbowRoom, .build): return [.squeeze]
        case (.elbowRoom, .chorus): return [.dive, .squeeze, .rise]
        case (.elbowRoom, .bridge): return [.swell]
        // (The first of a chorus opens every one of them: `deal`.)
        case (.everyLine, .verse): return [.swell, .crossword, .corner, .rise, .shadow, .spill]
        case (.everyLine, .build): return [.squeeze, .heavy]
        case (.everyLine, .chorus): return [.pour, .strobe, .shear, .bothWays, .dive, .register]
        case (.everyLine, .bridge): return [.finePrint, .slant]
        case (_, .verse): return [.bothWays, .register]
        case (_, .build): return [.shear]
        case (_, .chorus): return [.pour, .shear]
        case (_, .bridge): return [.bothWays]
        }
    }
    /// The one a line is in. A chorus is the same each time; a verse begins with another than the last one did.
    static func kind(_ mix: LyricComposition, _ place: PosterPlace?) -> LyricComposition {
        if let kind = place?.kind { return kind }
        let place = place ?? PosterPlace(), all = kinds(mix, place.part)
        return all[(place.row / 2 + (place.part == .chorus ? 0 : place.visit)) % all.count]
    }
    static func layout(_ kind: LyricComposition) -> any PosterLayout.Type { if let layout = kind.posterLayout { return layout }; return SwellLayout.self }
    /// Whether that line is on a ground of its own, over the mix's base. (Register prints on that: its white sheet among deep colours is a flash.)
    static func paints(_ mix: LyricComposition, _ place: PosterPlace?) -> Bool { based(mix) && [.pour, .shear].contains(kind(mix, place)) }
    /// Whether all of the song is on paint, from its first moment to its last, whichever of ours a line is in: a mix that is
    /// one layout covers the wallpaper throughout or never. (The owner, 27 Dec 2026: "like there can be painted backgrounds but
    /// its really all or nothing per layout".)
    static func based(_ mix: LyricComposition) -> Bool { mix == .freshPaint }
    /// What the base is in that line's part of the song.
    static func base(_ paints: PosterPaints, _ place: PosterPlace?) -> PosterPaint { paints.line(place?.section ?? 0) }
    /// The words on it: the song's light types that read there, and until they are sung a pale one of the paint itself (white
    /// or grey, as over a wallpaper, was dull on a clean colour).
    static func ink(_ ink: LyricInk, on paint: PosterPaint, _ paints: PosterPaints) -> LyricInk {
        var ink = ink
        // (Teal takes only one of them as it is: the others are made light enough for it, or every word was in one colour.)
        let field = Perceptual.luminance(paint.field), types = paints.all.map { Perceptual.readable($0.type, background: field, ratio: 4.5) }.reduce(into: [paint.type]) { types, type in
            guard types.allSatisfy({ simd_distance(SIMD3($0.l, $0.a, $0.b), SIMD3(type.l, type.a, type.b)) > 0.06 }) else { return }
            types.append(type)
        }, last = types[types.count - 1]
        ink.mode = ink.mode == .sungSweep ? .sungSweep : .albumDrift
        ink.stops = (types[0], types.count > 1 ? types[1] : last, types.count > 2 ? types[2] : last, types.count > 3 ? types[3] : last)
        ink.stopCount = min(4, types.count); ink.asPicked = false; ink.dark = 0; ink.clean = true
        ink.backdrop = field; ink.sweepRest = Perceptual.clipped(OKLab(l: paint.field.l + (0.97 - paint.field.l) * 0.5, chroma: paint.field.chroma * 0.55, hue: paint.field.hue))
        ink.base = LyricInk.sample(ink.mode == .sungSweep ? ink.sweepRest : types[0], sung: ink.mode == .sungSweep ? types[0] : nil); ink.base.dim = ink.dim
        return ink
    }

    /// Every Line's layouts for a whole song: another for each line, those of a part in turn and on from where that part last
    /// left off, so a second verse is not the first again. Lines that come faster than `least` share one. `turn`: the song's
    /// own, so that not every song begins alike.
    static func deal(_ places: [PosterPlace], _ lines: [LyricsFetcher.Line], turn: Int) -> [PosterPlace] {
        var places = places, next: [SongPart: Int] = [.verse: turn, .chorus: turn], last: LyricComposition?, since = -Double.infinity
        for i in lines.indices where places.indices.contains(i) {
            let line = lines[i], place = places[i]
            guard SongParts.sung(line) else { places[i].kind = last; continue }
            if place.row > 0, line.start - since < least, let last, last.takes(line) { places[i].kind = last; continue }
            let all = kinds(.everyLine, place.part)
            var kind = all[0]
            if place.part != .chorus || place.row > 0 {
                let deck = place.part == .chorus ? Array(all.dropFirst()) : all, from = next[place.part, default: 0]
                let step = (0..<deck.count).first { let one = deck[(from + $0) % deck.count]; return one != last && one.takes(line) } ?? 0
                kind = deck[(from + step) % deck.count]; next[place.part] = from + step + 1
            }
            places[i].kind = kind; last = kind; since = line.start
        }
        return places
    }
    /// A layout has the stage for at least so long.
    static let least = 2.0

    /// How long a join takes, all of it before the voice comes in.
    static func takes(_ turn: Double, starts: Double) -> Double { min(0.46, max(0.18, starts - 0.02 - turn)) }
    static func takes(_ turn: Double, _ line: PosterLine) -> Double { takes(turn, starts: line.start) }

    /// One of the pieces a line is drawn in while it is joined to another.
    struct Piece { var move = CGAffineTransform.identity, clip: CGRect? = nil, there = 1.0 }

    /// `u`: 0 to 1, how far the join has come; `enters`: for the line that comes, or for the one that goes.
    static func pieces(_ join: WeldJoin, _ u: Double, enters: Bool, _ room: PosterRoom, turned: Bool) -> [Piece] {
        let wide = room.wide, screen = room.screen, middle = CGPoint(x: room.middle.x, y: room.middle.y)
        func about(_ at: CGPoint, _ x: Double, _ y: Double, lean: Double = 0) -> CGAffineTransform {
            // (`lean`: how far a point goes sideways for each point it is above `at`.)
            CGAffineTransform(a: x, b: 0, c: -lean, d: y, tx: at.x * (1 - x) + lean * at.y, ty: at.y * (1 - y))
        }
        let on = 1 - pow(1 - u, 3)
        switch join {
        case .across:
            let share = max(0.0005, enters ? on : 1 - on), edge = enters != turned ? screen.maxX : screen.minX
            return [Piece(move: about(CGPoint(x: edge, y: middle.y), share, 1), there: Easing.smoothstep(share / 0.05))]
        case .up:
            let share = max(0.0005, enters ? on : 1 - on)
            return [Piece(move: about(CGPoint(x: middle.x, y: enters ? wide.maxY : wide.minY), 1, share), there: Easing.smoothstep(share / 0.05))]
        case .through, .back:
            // Even in how many times larger it gets, which is what a flight at one speed looks like.
            let way = Easing.smoothstep(u), deep = join == .through ? 11.0 : 1 / 7.0, size = pow(deep, enters ? way - 1 : way)
            let there = enters ? Easing.smoothstep((way - 0.22) / 0.38) : 1 - Easing.smoothstep((way - 0.34) / 0.36)
            return [Piece(move: about(middle, size, size), there: there)]
        case .over:
            if enters { let high = max(0.0005, on); return [Piece(move: about(CGPoint(x: middle.x, y: wide.maxY), 0.86 + 0.14 * on, high, lean: 0.35 * (1 - on)), there: Easing.smoothstep(on / 0.12))] }
            let fall = Easing.smoothstep(min(1, u / 0.62))
            return [Piece(move: about(CGPoint(x: middle.x, y: wide.minY), 1 - 0.22 * fall, max(0.0005, 1 - fall), lean: -0.35 * fall), there: 1 - Easing.smoothstep((fall - 0.8) / 0.2))]
        case .cut:
            let high = screen.height / Double(bands), far = screen.width * 1.04
            return (0..<bands).map { b in
                let late = 0.055 * Double(b), own = min(1, max(0, (u - late) / (1 - 0.055 * Double(bands - 1)))), run = own * own * (3 - 2 * own), way = (b % 2 == 0) != turned ? 1.0 : -1
                return Piece(move: CGAffineTransform(translationX: way * far * (enters ? run - 1 : run), y: 0), clip: CGRect(x: screen.minX, y: screen.minY + high * Double(b), width: screen.width, height: high + 0.5))
            }
        }
    }
    static let bands = 5
}

extension WeldedLayout {
    nonisolated static var sets: PosterSets { .all }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> WeldPlan {
        let kind = Weld.kind(composition, line.place)
        var room = room
        room.one = one
        func set<L: PosterLayout>(_ layout: L.Type) -> Any { PosterPlans.plan(L.self, line, in: room) }
        return WeldPlan(kind: kind, line: line, room: room, plan: set(Weld.layout(kind)))
    }

    static func stands(_ plan: WeldPlan, _ line: PosterLine) -> Double {
        func own<L: PosterLayout>(_ layout: L.Type) -> Double { (plan.plan as? L.Plan).map { L.stands($0, line) } ?? PosterWaits.settled(line) }
        return own(Weld.layout(plan.kind))
    }

    static func draw(_ here: WeldPlan, before: WeldPlan?, after: WeldPlan?, on stage: PosterStage, with pen: inout PosterPen) {
        let t = stage.time, plays = here.kind.posterActs
        var own = stage, pen = pen, pieces = [Weld.Piece()]
        own.room = here.room
        if pen.dance != nil { pen.dance = .of(here.kind, seed: here.line.seed) }
        if !pen.acts.isEmpty { pen.acts = pen.acts.filter { plays.contains($0.value.action) } }
        if let paints = stage.paints, !Weld.paints(composition, here.line.place) {
            own.paints = nil; pen.ink = Weld.ink(pen.ink, on: Weld.base(paints, here.line.place), paints)
        }
        // (Which way it goes: the new line's to say, as both draw the same join.)
        func turned(_ line: PosterLine) -> Bool { line.rightToLeft != (line.seed % 2 != 0) }
        if let before, let comes = stage.comes, before.kind != here.kind {
            own.before = nil; own.comes = nil
            if stage.reduceMotion { guard t >= comes else { return } } else {
                // It is set, its first word at its place and not yet sung, and comes on as it stands.
                let set = max(t, stands(here, here.line))
                if set > t { own.time = set; pen.waits = pen.waits ?? set }
                let u = min(1, max(0, (t - comes) / Weld.takes(comes, here.line)))
                guard u > 0 else { return }
                if u < 1 { pieces = Weld.pieces(join(before.kind, here.kind), u, enters: true, here.room, turned: turned(here.line)) }
            }
        }
        if let after, let goes = stage.goes, after.kind != here.kind {
            // It stands at its end, as for a break, and is taken off as it is.
            own.after = nil; own.goes = nil; own.rests = true; own.exitStart = goes
            if t >= goes {
                guard !stage.reduceMotion else { return }
                let u = min(1, (t - goes) / Weld.takes(goes, after.line))
                guard u < 1 else { return }
                own.time = goes - 0.0005
                let off = Weld.pieces(join(here.kind, after.kind), u, enters: false, here.room, turned: turned(after.line))
                pieces = pieces.flatMap { on in off.map { Weld.Piece(move: on.move.concatenating($0.move), clip: $0.clip ?? on.clip, there: on.there * $0.there) } }
            }
        }
        func show<L: PosterLayout>(_ layout: L.Type) {
            guard let plan = here.plan as? L.Plan else { return }
            let old = own.before == nil ? nil : before?.plan as? L.Plan, new = own.after == nil ? nil : after?.plan as? L.Plan
            for piece in pieces where piece.there > 0.004 {
                var part = pen
                if let clip = piece.clip { part.context.clip(to: Path(clip)) }
                part.context.concatenate(piece.move)
                part.context.opacity *= piece.there
                L.draw(plan, before: old, after: new, on: own, with: &part)
            }
        }
        show(Weld.layout(here.kind))
    }

    static func rest(_ before: WeldPlan?, _ after: WeldPlan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let one = before ?? after else { return }
        func show<L: PosterLayout>(_ layout: L.Type) {
            var own = rest
            own.room = one.room
            // (The line after it is told of only where it is in the same layout, as between any two.)
            let new = after?.kind == one.kind ? after?.plan as? L.Plan : nil
            if new == nil { own.after = nil }
            if let paints = rest.base { pen.ink = Weld.ink(pen.ink, on: Weld.base(paints, (before ?? after)?.line.place), paints) }
            // (Pour's paint runs off the foot as its break begins, and its letters change with it.)
            if one.kind == .pour { own.paints = rest.sungIn }
            L.rest(before?.plan as? L.Plan, new, on: own, with: &pen)
        }
        show(Weld.layout(one.kind))
    }
}
