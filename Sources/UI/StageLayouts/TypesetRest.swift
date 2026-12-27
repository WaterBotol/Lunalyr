import simd
import SwiftUI

/// A break in the singing, on Typeset's pages. They have always lain side by
/// side on one great sheet; with nobody singing the camera stands back from it,
/// and it is the whole song: on every page another of its lines, set and moving
/// in its own way. What has been sung is in full colour, what is still to come
/// faint. The camera goes slowly along them, and at the end to the page where
/// the next line is waiting, on into it, as the voice comes back. (The owner, 27 Dec 2026: "why is it the last line on every one of
/// them and not different parts of the song everywhere that way we can do the
/// same thing as what happens in the book layout where it moves into and
/// transitions into the next line?")
///
/// It moves by itself and not by the music. (The same day: "instruments dont
/// rlly need to be music reactive".)
extension TypesetLayout {
    static let sets: PosterSets = .rests

    /// Where the camera is over the sheet: at which page (0, 0 is the one the break began on), how near, how far rolled.
    struct Over { var at = PosterPoint(0, 0), near = 1.0, roll = 0.0 }

    /// The way along the wall, always as far back from it (the owner, 27 Dec 2026: "just move around the layouts dont zoom
    /// in pls only do that when the actual line comes in"): where the camera sets out for, and when.
    static func walk(_ span: Double, seed: Int) -> [(time: Double, at: PosterPoint)] {
        let turn = seed % 2 == 0 ? 1.0 : -1
        var all = [(time: 0.05, at: PosterPoint(0.50, 0.40 * turn))], t = 4.2
        while t + 2.6 < min(span, 600) {
            all.append((t, all.last!.at + [PosterPoint(1, 0.35 * turn), PosterPoint(0.9, -0.55 * turn), PosterPoint(1, 0.2 * turn), PosterPoint(0.6, 0.8 * turn)][(all.count - 1) % 4])); t += 4.4
        }
        return all
    }
    /// The page the next line will be on, and when the camera sets out for it.
    static func landing(_ span: Double, seed: Int) -> (time: Double, at: PosterPoint) {
        let last = walk(span, seed: seed).last!.at
        return (span - 1.12, PosterPoint((last.x + 0.5).rounded(.up), last.y.rounded()))
    }

    /// The camera's places, and when it sets out for each, from the break's start on.
    static func tour(_ span: Double, seed: Int) -> [(time: Double, over: Over)] {
        guard span > 2.2 else { return [(0, Over())] }
        let back = span < 4 ? 0.66 : 0.50
        var stops: [(time: Double, over: Over)] = [(0, Over())]
        for (k, place) in walk(span, seed: seed).enumerated() { stops.append((place.time, Over(at: place.at, near: back, roll: (k % 2 == 0 ? 0.025 : -0.025) * (seed % 2 == 0 ? 1 : -1)))) }
        if span.isFinite { let last = landing(span, seed: seed); stops.append((last.time, Over(at: last.at, near: 1, roll: 0))) }
        return stops
    }

    static func over(_ since: Double, _ span: Double, seed: Int) -> Over {
        let stops = tour(span, seed: seed); var now = stops[0].over, near = log(now.near)
        for (a, b) in zip(stops, stops.dropFirst()) {
            // (Out to the wall and about it at leisure; into the next line's page without dawdling.)
            let last = b.time == stops.last!.time && span.isFinite, p = StageCurve.spring(since - b.time, 2 * .pi * (last ? 1.15 : b.time < 1 ? 0.52 : 0.26))
            now.at += (b.over.at - a.over.at) * p; near += (log(b.over.near) - log(a.over.near)) * p; now.roll += (b.over.roll - a.over.roll) * p
        }
        // Never still between two places, and quite in place at the end.
        let free = Easing.smoothstep(since / 1.5) * (span.isFinite ? 1 - Easing.smoothstep((since - span + 1.2) / 0.9) : 1)
        now.at += PosterPoint(0.10 * sin(since * 0.31), 0.06 * sin(since * 0.43 + 1) - 0.06 * sin(1)) * free
        // (A spring comes to rest only in time; the next line takes over at a moment, and must find its page straight in front of it.)
        let sure = span.isFinite ? Easing.smoothstep((since - span + 0.42) / 0.40) : 0, last = stops.last!.over
        now.at += (last.at - now.at) * sure; near += (log(last.near) - near) * sure; now.roll += (last.roll - now.roll) * sure
        now.near = exp(near); return now
    }

    // MARK: The wall

    private struct Known: Hashable { let line: Int, room: PosterRoom, form: Form }
    private static var known: [Known: Plan] = [:]
    /// The line set as `form`, once; nil where there have been enough new ones in this frame.
    private static func wall(_ line: PosterLine, _ room: PosterRoom, _ form: Form, _ fresh: inout Int) -> Plan? {
        let key = Known(line: line.id, room: room, form: form)
        if let plan = known[key] { return plan }
        guard fresh > 0 else { return nil }
        fresh -= 1
        if known.count > 48 { known.removeAll(keepingCapacity: true) }
        let plan = PosterFace.with(room.own) { set(line, in: room, as: form, star: star(line)) }
        known[key] = plan; return plan
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let base = before ?? after, !base.spots.isEmpty else { return }
        let room = rest.room, screen = room.screen, since = rest.since, own = before != nil
        // Where another layout has the next line, it waits on a page here too, and goes as that brings it.
        let leaves = after == nil && rest.gives.isFinite ? Easing.smoothstep(rest.left / 0.35) : 1, coming = after ?? rest.next.map { PosterPlans.plan(TypesetLayout.self, $0, in: rest.room) }
        if rest.reduceMotion {
            guard own else { return }
            page(base, now(base, base.line.end, still: true), 1 - 0.5 * rest.comes, leaves: 1 - rest.goes, steps: 1, &pen); return
        }
        let seed = abs(base.line.seed), over = over(since, rest.span, seed: seed), lands = coming == nil ? nil : landing(rest.span, seed: seed)
        let wide = PosterPoint(screen.width, screen.height) * 1.04, short = rest.span <= 2.2
        // What has been sung, the line just now first; what is to come after it. (Before the first line none has: then all are as if they had.)
        let sung = (before.map { [$0.line] } ?? []) + rest.song.filter { own && $0.start < rest.takes }, later = rest.song.filter { !own || $0.start >= rest.takes }
        let song = sung + later, others = Array(song.indices.dropFirst(song.count > 1 ? 1 : 0))
        /// Which line is on the page at `at`.
        func cast(_ at: PosterPoint) -> (line: PosterLine, sung: Bool)? {
            if own, at == PosterPoint(0, 0) { return (base.line, true) }
            guard !song.isEmpty else { return nil }
            let place = Int(at.x) + Int(at.y) * 4, k = others[((place - 1) % others.count + others.count) % others.count]
            return (song[k], k < sung.count || sung.isEmpty)
        }
        /// A page's own picture as it lies on the wall now.
        func hung(_ at: PosterPoint) -> CGAffineTransform {
            let from = (at - over.at) * wide - room.middle
            return CGAffineTransform(translationX: from.x, y: from.y).concatenating(CGAffineTransform(rotationAngle: over.roll))
                .concatenating(CGAffineTransform(scaleX: over.near, y: over.near)).concatenating(CGAffineTransform(translationX: room.middle.x, y: room.middle.y))
        }
        // How far on its way into the next line's page the camera is.
        let nears = lands.map { Easing.smoothstep((since - $0.time) / 1.05) } ?? 0
        var fresh = 2
        for row in Int(floor(over.at.y - 0.5 / over.near - 0.6))...Int(ceil(over.at.y + 0.5 / over.near + 0.6)) {
            for column in Int(floor(over.at.x - 0.5 / over.near - 0.6))...Int(ceil(over.at.x + 0.5 / over.near + 0.6)) {
                let at = PosterPoint(Double(column), Double(row)), place = hung(at), frame = CGRect(origin: screen.origin, size: screen.size)
                guard frame.applying(place).intersects(screen) else { continue }
                let edges = max(Easing.smoothstep((0.93 - over.near) / 0.22), Easing.smoothstep((simd_length(at - over.at) - 0.35) / 0.35)), up = Easing.smoothstep((since - 0.10) / 0.9)
                var hangs = pen
                hangs.context.clip(to: Path(frame).applying(place))
                if let coming, let lands, simd_length(lands.at - at) < 0.1 {
                    // The next line, waiting. The whole of its page is seen from afar; close to, the camera looks where the first words will be.
                    var soon = now(coming, rest.time, still: false); let near = soon.view
                    func part(_ far: CGFloat, _ near: CGFloat) -> CGFloat { far + (near - far) * nears }
                    soon.view = CGAffineTransform(a: part(1, near.a), b: part(0, near.b), c: part(0, near.c), d: part(1, near.d), tx: part(0, near.tx), ty: part(0, near.ty)).concatenating(place)
                    var own = PosterPen(context: hangs.context, ink: pen.ink, line: coming.line, time: rest.time, scale: pen.scale); own.dry = pen.dry
                    let there = short ? Easing.smoothstep((since - 0.4) / 0.6) : up
                    scenery(coming, soon, there * leaves, over: false, waits: true, &own)
                    prints(coming, soon, there * leaves, &own)
                    scenery(coming, soon, there * leaves, over: true, waits: true, &own)
                    page(coming, soon, there, leaves: leaves, sung: false, edges: edges, &own)
                    continue
                }
                guard case (var line, let isSung)? = cast(at) else { continue }
                line.loud = true
                let first = own && row == 0 && column == 0, lasts = max(0.5, line.end - line.start), round = lasts + 2.6
                // Each at a moment of its own, round and round; the one it began on goes on from where it was.
                let phase = Double(abs(row &* 7 &+ column &* 3) % 11) / 11 * round
                var t = line.start - 0.35 + (since + phase).truncatingRemainder(dividingBy: round), there = min(1, max(0, (line.start - 0.35 + round - t) / 0.45))
                if first {
                    let goesOn = lasts + 0.35 + since
                    if goesOn < round || short { t = max(rest.time, line.end); there = short ? 1 - Easing.smoothstep(since / 0.5) : min(1, max(0, (round - goesOn) / 0.45)) }
                    else { t = line.start - 0.35 + goesOn.truncatingRemainder(dividingBy: round); there = min(1, max(0, (line.start - 0.35 + round - t) / 0.45)) }
                } else if short { continue }
                // What is to come is all there, faint, and stands.
                if !isSung { t = line.end + 0.4; there = 0.40 }
                // The rest come up as one stands back, and go as one goes on into the next line.
                if !first { there *= up * (isSung ? 0.86 : 1) }
                there *= 1 - nears
                let star = star(line), forms = [Form.column, .arc, .stair, .pyramid, .wave, .tower, .corner, .bookends].filter { suits($0, line, star) }
                let form = forms[abs(column + row * 3) % forms.count]
                guard there > 0.004, let plan = first ? base : wall(line, room, form, &fresh) else { continue }
                // Seen whole, without a camera of its own: a page that also turned and came closer would be hard to read among so many.
                // What the eye is on stands out from what lies round it.
                var now = now(plan, t, still: false); now.view = (first && since < 2.2 ? now.view : .identity).concatenating(place)
                if !first || since > 2.2 { there *= 1 - 0.45 * Easing.smoothstep((simd_length((at - over.at) * PosterPoint(1, 0.8)) - 0.45) / 0.6) }
                page(plan, now, Easing.smoothstep(there), leaves: leaves, edges: edges, steps: first ? 1 - Easing.smoothstep(since / 0.9) : 0, &hangs)
            }
        }
    }

    /// One page, all its words sung.
    private static func page(_ here: Plan, _ now: Now, _ fades: Double, leaves: Double, sung: Bool = true, edges: Double = 0, steps: Double = 0, _ pen: inout PosterPen) {
        guard fades * leaves > 0.004 else { return }
        var own = PosterPen(context: pen.context, ink: pen.ink, line: here.line, time: sung ? here.line.end + 60 : pen.time, scale: pen.scale, still: now.still); own.dry = pen.dry
        // A line that runs through a page of the wall is not cut off at its edges: its words come up inside them and are gone before the other.
        let slants = here.form == .marquee ? 1 - edges : 1
        if slants > 0 { for ghost in here.ghosts { behind(ghost, here, now, fades * leaves * slants, &own) } }
        for i in here.spots.indices {
            let far = runs(here.form) ? abs(here.play.track[i] - now.run) / here.room.wide.width : 0
            lay(i, here, now, fades * leaves * (1 - edges * Easing.smoothstep((far - 0.34) / 0.16)), steps: sung ? steps : 1, &own)
        }
    }
}
