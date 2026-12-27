import simd
import SwiftUI

/// Typeset's little scenes: a line's words, and a few strokes in the colours of the song that belong to them. A mix whose
/// type asks for them (`MixType.scenes`) goes to another with every line. No picture and no ground: the wallpaper stays.
/// Everything in them lands at once and then stands, as the words do.
extension TypesetLayout {
    /// What is drawn beside the words, worked out with the page.
    struct Scene {
        /// Where the stops of a route are, one for each word, and the way its line goes: two points to a stop.
        var stops: [PosterPoint] = [], rail: [PosterPoint] = []
        /// A list's boxes, and the words each stands for.
        var marks: [(box: CGRect, words: Range<Int>)] = []
        /// How tall a field is, or how wide a countdown's ring.
        var tall = 0.0
    }

    /// Whether its words have the page one at a time.
    static func alone(_ form: Form) -> Bool { form == .countdown }

    /// Quick, and hardly past: there within a sixth of a second.
    private static func snap(_ age: Double, _ still: Bool, _ hz: Double = 3.6, _ damping: Double = 0.78) -> Double { still ? (age >= 0 ? 1 : 0) : damping < 0.999 ? StageCurve.settle(age, 2 * .pi * hz, damping: damping) : StageCurve.spring(age, 2 * .pi * hz) }

    // MARK: The words

    /// How a word of one comes: moved about its middle, and how much of it is there.
    static func comes(_ i: Int, _ here: Plan, _ now: Now, _ mid: PosterPoint) -> (CGAffineTransform, Double) {
        let play = here.play, age = now.time - play.onsets[i], n = here.spots.count, soon = Easing.smoothstep((age + 0.07) / 0.07)
        func sized(_ size: Double, _ off: PosterPoint = PosterPoint(0, 0)) -> CGAffineTransform {
            CGAffineTransform(translationX: -mid.x, y: -mid.y).concatenating(CGAffineTransform(scaleX: size, y: size)).concatenating(CGAffineTransform(translationX: mid.x + off.x, y: mid.y + off.y))
        }
        switch here.form {
        case .finder:
            // All of the line is there from the first, faint, until the finder is on it.
            return (sized(1 + 0.05 * (1 - snap(age + 0.05, now.still))), max(0.20 * Easing.smoothstep((now.time - here.line.start + 0.5) / 0.3), soon))
        case .list: return (sized(1, PosterPoint((here.line.rightToLeft ? 1 : -1) * 0.5 * here.spots[i].size * (snap(age + 0.08, now.still) - 1) * -1, 0)), soon)
        case .field: return (CGAffineTransform(translationX: typed(here, now).shift, y: 0), Easing.smoothstep((age + 0.04) / 0.04))
        case .countdown:
            // Cut in, and cut out as the next is.
            let left = i + 1 < n ? 1 - Easing.smoothstep((now.time - play.onsets[i + 1] + 0.02) / 0.04) : 1
            return (sized(1 + 0.16 * (1 - snap(age + 0.06, now.still)) + 0.03 * min(1, max(0, age))), min(Easing.smoothstep((age + 0.02) / 0.04), left))
        case .sticker where i == here.star:
            // As large as the page, and faint until it is sung.
            return (sized(1 + 0.04 * (1 - snap(age + 0.06, now.still))), max(0.16 * Easing.smoothstep((now.time - here.line.start + 0.5) / 0.3), soon))
        case .sticker:
            // Slapped on.
            let size = 1 + 0.45 * (1 - snap(age + 0.07, now.still, 4.2, 0.70))
            return (sized(size), soon)
        default: return (sized(0.55 + 0.45 * snap(age + 0.07, now.still, 3.8, 0.62)), soon)
        }
    }

    /// A sticker: the word on a slip in the highlight's colour, a shadow close under it.
    static func sticks(_ word: Placed, _ strength: Double, _ pen: inout PosterPen) {
        let spot = word.spot, box = spot.type.box, x = 0.17, y = 0.15, much = strength * word.there
        // (One an action moves, or with a picture in it, goes on a tile as any word can.)
        guard pen.acts[spot.word.id] == nil, !spot.pictured else { pen.tiles = true; return pen.word(spot.type, spot.word, opacity: much, waiting: 1) { word($0) } }
        func slip(_ off: Double) -> Path {
            Path { path in
                let corners = [PosterPoint(box.minX - x, box.minY - y), PosterPoint(box.maxX + x, box.minY - y), PosterPoint(box.maxX + x, max(0, box.maxY) + y), PosterPoint(box.minX - x, max(0, box.maxY) + y)].map { let p = word($0); return CGPoint(x: p.x, y: p.y + off * spot.size) }
                path.addLines(corners); path.closeSubpath()
            }
        }
        pen.fill(slip(0.055), .color(.black), 0.28 * much)
        pen.fill(slip(0), .color(pen.ink.tileColour), much)
        let ink = pen.path(spot.type) { word($0) }
        pen.fill(ink, .color(pen.ink.tileText), much)
    }

    // MARK: The strokes

    /// How far a field's line has been typed, and how far it stands aside so that what there is of it is in the middle.
    static func typed(_ here: Plan, _ now: Now) -> (from: Double, to: Double, shift: Double) {
        let play = here.play; guard let first = play.frames.first, let last = play.frames.last else { return (0, 0, 0) }
        var to = first.minX
        for i in play.frames.indices { to += (play.frames[i].maxX - (i > 0 ? play.frames[i - 1].maxX : first.minX)) * snap(now.time - play.onsets[i] + 0.05, now.still, 4.4, 1) }
        return (first.minX, to, ((last.maxX - first.minX) - (to - first.minX)) / 2)
    }

    /// Where a finder is: on the word being sung, a little larger.
    static func found(_ here: Plan, _ now: Now) -> CGRect {
        let play = here.play, frames = play.frames, size = here.spots.first?.size ?? 1
        guard var box = frames.first else { return .zero }
        for i in frames.indices.dropFirst() {
            let p = snap(now.time - play.onsets[i] + 0.07, now.still), a = frames[i - 1], b = frames[i]
            box = CGRect(x: box.minX + (b.minX - a.minX) * p, y: box.minY + (b.minY - a.minY) * p, width: max(1, box.width + (b.width - a.width) * p), height: max(1, box.height + (b.height - a.height) * p))
        }
        return box.insetBy(dx: -0.26 * size, dy: -0.24 * size)
    }

    /// Everything of a scene that is not a word: `over` them, or under. `waits`: out of a break, whose camera has it in view already.
    static func scenery(_ here: Plan, _ now: Now, _ fades: Double, over: Bool, waits: Bool = false, _ pen: inout PosterPen) {
        guard Form.scenes.contains(here.form), here.form != .sticker, fades > 0.004, !here.spots.isEmpty, over == (here.form == .finder) else { return }
        let play = here.play, scene = play.scene, H = here.room.wide.height, t = now.time, begun = waits ? 1 : now.still ? (t >= here.line.start - 0.02 ? 1 : 0) : Easing.smoothstep((t - here.line.start + 0.45) / 0.25), strength = fades * begun
        guard strength > 0.004, !pen.dry else { return }
        let colour = pen.coat(here.line.words[here.star], waiting: 1, steps: 0).sample.sung
        var c = pen.context
        c.concatenate(now.view)
        func stroke(_ path: Path, _ width: Double, _ much: Double, cap: CGLineCap = .round) {
            guard much > 0.004 else { return }
            var own = c; own.opacity *= much * strength
            own.stroke(path, with: .color(colour), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round))
        }
        func fill(_ path: Path, _ much: Double) { guard much > 0.004 else { return }; var own = c; own.opacity *= much * strength; own.fill(path, with: .color(colour)) }
        func point(_ p: PosterPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }

        switch here.form {
        case .route:
            // The line ahead faint; behind the voice drawn, as far as the stop it is at.
            var way = Path(), long = [0.0]
            way.addLines(scene.rail.map(point))
            for (a, b) in zip(scene.rail, scene.rail.dropFirst()) { long.append(long.last! + simd_length(b - a)) }
            let all = max(1, long.last!), at = scene.stops.indices.map { k in (long[2 * k] + long[2 * k + 1]) / 2 / all }
            var to = at.first ?? 0
            for k in at.indices.dropFirst() { to += (at[k] - at[k - 1]) * snap(t - play.onsets[k] + 0.10, now.still, 2.9, 1) }
            if let last = play.onsets.last { to += (1 - (at.last ?? 1)) * snap(t - last - 0.12, now.still, 2.2, 1) }
            let wide = H * 0.020
            stroke(way, wide, 0.20); stroke(way.trimmedPath(from: 0, to: min(1, max(0, to))), wide, 1)
            for (k, stop) in scene.stops.enumerated() {
                let there = snap(t - play.onsets[k] + 0.05, now.still, 3.8, 0.55), r = wide * (0.80 + 0.55 * min(1.3, max(0, there))), ring = Path(ellipseIn: CGRect(x: stop.x - r, y: stop.y - r, width: 2 * r, height: 2 * r))
                // (A hole in the line where it has not come yet; a light one with a rim where it has.)
                var own = c; own.opacity *= strength * (0.35 + 0.65 * min(1, max(0, there)))
                own.fill(ring, with: .color(pen.ink.dark > 0.5 ? .black : .white)); own.stroke(ring, with: .color(colour), lineWidth: wide * 0.42)
            }
        case .finder:
            let box = found(here, now), arm = min(box.width, box.height) * 0.26
            var path = Path()
            for (x, y, dx, dy) in [(box.minX, box.minY, 1.0, 1.0), (box.maxX, box.minY, -1, 1), (box.maxX, box.maxY, -1, -1), (box.minX, box.maxY, 1, -1)] {
                path.move(to: CGPoint(x: x + dx * arm, y: y)); path.addLine(to: CGPoint(x: x, y: y)); path.addLine(to: CGPoint(x: x, y: y + dy * arm))
            }
            stroke(path, H * 0.0085, 1, cap: .square)
        case .list:
            for mark in scene.marks {
                let first = play.onsets[mark.words.lowerBound], last = mark.words.upperBound - 1, sung = play.onsets[last] + min(0.22, here.spots[last].word.length * 0.6)
                let box = mark.box, there = Easing.smoothstep((t - first + 0.14) / 0.12), ticked = now.still ? (t >= sung ? 1 : 0) : min(1, max(0, (t - sung) / 0.13))
                stroke(Path(roundedRect: box, cornerRadius: box.width * 0.20), H * 0.0075, now.still ? (t >= first ? 1 : 0) : there)
                guard ticked > 0 else { continue }
                var tick = Path(); tick.move(to: CGPoint(x: box.minX + box.width * 0.22, y: box.minY + box.height * 0.52)); tick.addLine(to: CGPoint(x: box.minX + box.width * 0.44, y: box.minY + box.height * 0.74)); tick.addLine(to: CGPoint(x: box.minX + box.width * 1.02, y: box.minY + box.height * 0.06))
                stroke(tick.trimmedPath(from: 0, to: ticked), H * 0.0150, 1)
            }
        case .field:
            let line = typed(here, now), size = here.spots[0].size, mid = here.room.middle.y, left = line.from + line.shift - 1.30 * size, right = line.to + line.shift + 0.85 * size
            let pill = CGRect(x: left, y: mid - scene.tall / 2, width: max(scene.tall, right - left), height: scene.tall), shape = Path(roundedRect: pill, cornerRadius: scene.tall / 2)
            fill(shape, 0.13); stroke(shape, H * 0.0060, 0.9)
            // The glass, and the caret: up while it types, then going on and off.
            let r = 0.21 * size, eye = CGPoint(x: left + 0.72 * size, y: mid - 0.05 * size)
            var glass = Path(ellipseIn: CGRect(x: eye.x - r, y: eye.y - r, width: 2 * r, height: 2 * r)); glass.move(to: CGPoint(x: eye.x + r * 0.72, y: eye.y + r * 0.72)); glass.addLine(to: CGPoint(x: eye.x + r * 1.62, y: eye.y + r * 1.62))
            stroke(glass, 0.060 * size, 0.9)
            let idle = t - (play.onsets.last { $0 <= t } ?? t), shows = now.still || idle < 0.55 ? 1 : 0.5 + 0.5 * tanh(6 * cos((idle - 0.55) * 2 * .pi / 1.06))
            fill(Path(CGRect(x: line.to + line.shift + 0.13 * size, y: mid - 0.62 * size, width: 0.055 * size, height: 1.24 * size)), shows)
        case .countdown:
            // A ring, a cross through it, and a hand that goes round once a word, what it has gone over a shade darker.
            let r = scene.tall / 2, at = here.room.middle, ring = Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)), wide = here.room.wide.width
            stroke(ring, H * 0.0070, 0.85); stroke(Path(ellipseIn: CGRect(x: at.x - r * 0.90, y: at.y - r * 0.90, width: 1.8 * r, height: 1.8 * r)), H * 0.0032, 0.45)
            var cross = Path(); cross.move(to: CGPoint(x: at.x - wide / 2, y: at.y)); cross.addLine(to: CGPoint(x: at.x + wide / 2, y: at.y)); cross.move(to: CGPoint(x: at.x, y: at.y - r)); cross.addLine(to: CGPoint(x: at.x, y: at.y + r))
            stroke(cross, H * 0.0032, 0.26)
            let k = play.onsets.lastIndex { $0 <= t } ?? 0, from = play.onsets[k], next = k + 1 < play.onsets.count ? play.onsets[k + 1] : max(from + 0.5, here.line.end), part = now.still ? 0 : min(1, max(0, (t - from) / max(0.1, next - from)))
            let turn = part * 2 * .pi, tip = CGPoint(x: at.x + r * sin(turn), y: at.y - r * cos(turn))
            var gone = Path(); gone.move(to: point(at)); gone.addArc(center: point(at), radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + part * 360), clockwise: false); gone.closeSubpath()
            fill(gone, 0.13); var hand = Path(); hand.move(to: point(at)); hand.addLine(to: tip); stroke(hand, H * 0.0060, 0.8)
        default: break
        }
    }
}
