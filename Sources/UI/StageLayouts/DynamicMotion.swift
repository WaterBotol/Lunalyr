import SwiftUI
import simd

/// How Dynamic moves. All of it is a function of the song's time alone.
extension DynamicLayout {
    /// Where the view is: `centre` of the page is seen at `seen` of the screen, so many times as large, the page turned about it.
    struct Pose {
        var centre: PosterPoint, seen: PosterPoint, zoom = 1.0, turn = 0.0
        func moved(_ by: PosterPoint) -> Pose { var pose = self; pose.centre += by; return pose }
        func towards(_ to: Pose, _ u: Double) -> Pose { Pose(centre: centre + (to.centre - centre) * u, seen: seen + (to.seen - seen) * u, zoom: zoom + (to.zoom - zoom) * u, turn: turn + (to.turn - turn) * u) }
        var transform: CGAffineTransform { CGAffineTransform(translationX: seen.x, y: seen.y).rotated(by: turn).scaledBy(x: zoom, y: zoom).translatedBy(x: -centre.x, y: -centre.y) }
    }
    /// It sets out at `at`, from wherever it is by then. `soft`: gently at both ends; otherwise at once, and gently at its end.
    struct Key { var at: Double, takes: Double, pose: Pose, soft = false }
    enum Shot { case none, words, crane, dolly, open }

    static func home(_ area: CGRect) -> Pose { let mid = PosterPoint(area.midX, area.midY); return Pose(centre: mid, seen: mid) }
    static func view(_ keys: [Key], _ time: Double) -> Pose? {
        guard var now = keys.first?.pose else { return nil }
        for (k, key) in keys.enumerated().dropFirst() {
            guard time > key.at else { break }
            let until = k + 1 < keys.count ? min(time, max(key.at, keys[k + 1].at)) : time, u = min(1, max(0, (until - key.at) / key.takes))
            now = now.towards(key.pose, key.soft ? Easing.smoothstep(u) : 1 - pow(1 - u, 3))
        }
        return now
    }

    /// How the words of a page come on. A verse, what leads into a chorus, a chorus and a bridge each have their own.
    enum Entrance: String, CaseIterable {
        case fade, rise, wipe, slam, skew, fly, zoom, stretch, pop, iris, collide, gravity, flip, split, ripple, cascade, orbit
        /// How long all of it takes. Most of that is over before the word is there to be seen: what shows is how it settles.
        var takes: Double {
            switch self {
            case .fade: return 1.4; case .rise: return 0.6; case .wipe: return 0.55; case .slam: return 0.85; case .skew: return 0.75; case .fly: return 1.0; case .zoom: return 0.7; case .stretch: return 0.6
            case .pop: return 0.55; case .iris: return 0.7; case .collide: return 1.0; case .gravity: return 1.13; case .flip: return 0.8; case .split: return 0.6; case .ripple, .cascade: return 0.5; case .orbit: return 1.1
            }
        }
    }

    /// The moment a frame is of.
    struct Moment {
        var time: Double, still = false
        /// No new word is there before this: the old page has to be gone.
        var held = -Double.infinity
        /// The line was there before it is sung (`PosterWaits`): its first word does not come on, it stands.
        var waits = false
        /// How far the singer is, where that is not `time`.
        var voice: Double?
        var sung: Double { voice ?? time }
    }

    // MARK: The path

    static func linked(_ a: Plan, _ b: Plan) -> Bool { a.form.isPath && b.form.isPath && a.cue.run == b.cue.run && a.line.place != nil && b.line.place != nil }
    /// Where the line after lies from the one before it. In the same shape it simply goes on; otherwise the path turns: down a
    /// step, back a little where it goes down from there, and out from beside a column.
    static func link(_ a: Plan, _ b: Plan) -> PosterPoint {
        if b.cue.goesOn, a.form == b.form { return a.page.on }
        let tall = a.room.screen.height * a.room.share, wide = a.room.wide.width, way = a.line.rightToLeft ? -1.0 : 1, end = a.page.end
        if a.form == .wheel || a.form == .bow { return a.page.on + PosterPoint(0, b.form.falls ? 0.19 * tall : 0) }
        if a.form.falls { return end + PosterPoint(way * 0.16 * tall, b.form == .ascent ? 0.10 * tall : 0) }
        if b.form.falls { return end + PosterPoint(-way * 0.24 * wide, b.form == .down ? 0.36 * tall : 0.20 * tall) }
        return end + PosterPoint(way * 0.06 * tall, (b.form == .ascent ? 0.44 : 0.27) * tall)
    }

    // MARK: A frame

    /// How long an old page takes to go, at the least and where there is time.
    static let clears = 0.14, clearsAtEase = 0.30

    /// When an old page goes: as the next one's first word is about to be there, so that the screen is not empty in between.
    /// (It went at once, in a seventh of a second, and there was nothing for as long again.)
    static func clearing(_ here: Plan, _ to: Plan?, _ goes: Double) -> (from: Double, to: Double) {
        // (A wheel goes at once: it would swing the line across the screen.)
        guard let to, here.form != .wheel, here.form != .bow else { return (goes, goes + clears) }
        let end = max(goes + clears, to.line.start - seen(to.page) + 0.03)
        return (max(goes, end - clearsAtEase), end)
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let t = stage.time, still = stage.reduceMotion || stage.seenWhole, rides = here.form.isPath && !still, page = still ? here.whole ?? here.page : here.page
        guard !page.cuts.isEmpty else { return }
        let from = rides && stage.comes != nil ? before.flatMap { linked($0, here) ? $0 : nil } : nil, to = rides && stage.goes != nil ? after.flatMap { linked(here, $0) ? $0 : nil } : nil
        let fades = stage.fades * stays(here, to, stage, after: after), leaving = stage.goes.map { goes in
            let way = clearing(here, after, goes)
            return t > way.from && to == nil && !still && here.form != .wheel && here.form != .bow ? leaves(rides ? here.page : page, rides ? here.line.rightToLeft : nil, min(1, (t - way.from) / (way.to - way.from))) : .identity
        } ?? .identity
        guard fades > 0.004 else { return }
        var now = Moment(time: t, still: still)
        now.waits = stage.waits != nil && !still; if pen.waits != nil { now.voice = pen.time }
        if let comes = stage.comes, from == nil, let before, !still { now.held = clearing(before, here, comes).to - 0.05 }

        let view = still ? .identity : seen(here, from, to, stage)
        let whole = leaving.concatenating(view)
        for mark in page.marks where !mark.over { stroke(mark, page, here, now, whole, fades, &pen) }
        if !still { light(page, here, now, whole, fades, energy: stage.energy, pen) }
        for i in page.cuts.indices { lay(i, page, here, now, whole, fades * round(i, page, t, view, rides), &pen) }
        for mark in page.marks where mark.over { stroke(mark, page, here, now, whole, fades, &pen) }
    }

    /// How much of a line is still there once the next one has the stage: nothing once that is about to begin. Only on the path it
    /// is left behind, quieter and quieter, and goes out of sight with the view.
    static func stays(_ here: Plan, _ to: Plan?, _ stage: PosterStage, after: Plan? = nil) -> Double {
        guard let goes = stage.goes, stage.time > goes else { return 1 }
        if stage.reduceMotion { return 0 }
        guard let to, here.form != .wheel, here.form != .bow else {
            let way = clearing(here, after, goes)
            return 1 - Easing.smoothstep((stage.time - way.from) / (way.to - way.from))
        }
        // (A wheel would swing it across the screen: it is gone before that turns.)
        let last = to.form == .wheel ? (to.line.words.dropFirst().first?.start ?? goes) - 0.10 : (to.line.words.last?.start ?? goes) + 0.16
        let gone = min(goes + timing.span - 0.05, max(goes + 0.35, last))
        return (1 - 0.40 * Easing.smoothstep((stage.time - goes) / 0.35)) * (1 - 0.37 * Easing.smoothstep((stage.time - goes - 1.2) / 1.0)) * (1 - Easing.smoothstep((stage.time - gone + 0.35) / 0.35))
    }

    /// Where a line's own page is seen, `from` and `to` being its neighbours where they are on the same path.
    static func seen(_ here: Plan, _ from: Plan?, _ to: Plan?, _ stage: PosterStage) -> CGAffineTransform {
        let t = stage.time, page = here.page
        if here.form.isPath {
            var keys = page.keys
            if let from, let comes = stage.comes, let last = Self.view(from.page.keys, comes), let first = keys.first {
                keys = [Key(at: -.infinity, takes: 1, pose: last.moved(-link(from, here))), Key(at: comes, takes: 0.65, pose: first.pose)] + keys.dropFirst()
            }
            if let to, let goes = stage.goes, let next = to.page.keys.first {
                let off = link(here, to)
                keys.append(Key(at: goes, takes: 0.65, pose: next.pose.moved(off)))
                for key in to.page.keys.dropFirst() { var key = key; key.pose = key.pose.moved(off); keys.append(key) }
            }
            return Self.view(keys, t)?.transform ?? .identity
        } else {
            var pose = home(page.area)
            if page.shot != .none {
                // Back to all of it once the last word is there.
                var keys = page.keys
                if page.shot != .open, let last = here.line.words.last?.start { keys.append(Key(at: max(last + 0.55, (stage.goes ?? stage.exitStart) - 1.0), takes: 0.9, pose: home(page.area), soft: true)) }
                pose = Self.view(keys, t) ?? pose
            }
            return sways(pose, here, t).transform
        }
    }

    /// Words set down never stand quite still, all of them together. A title does; only a band runs on, slowly.
    static func sways(_ pose: Pose, _ here: Plan, _ t: Double) -> Pose {
        var pose = pose
        if here.page.form == .band { pose.seen.x += (here.line.rightToLeft ? -1 : 1) * min(0.045, 0.012 * max(0, t - here.line.start)) * here.page.area.width }
        else if !here.page.form.isTitle { pose.turn += 0.0105 * sin(t * 0.31 + Double(here.line.seed % 7)); pose.zoom *= 1 + 0.010 * (1 + sin(t * 0.157)) / 2 }
        return pose
    }

    /// How long before it is sung a word begins to be there. Those that fly in are seen on the last of their way, not only where
    /// they come to rest: with a tenth of a second for all of them hardly any of it showed.
    static func seen(_ page: Page) -> Double {
        if page.form.isTitle { return 0.12 }
        switch page.entrance {
        case .slam, .skew, .fly, .zoom, .stretch, .pop, .gravity, .flip, .orbit: return 0.24
        default: return 0.16
        }
    }

    /// How much of a word is there: none of it until shortly before it is sung.
    static func there(_ cut: Cut, _ page: Page, _ here: Plan, _ now: Moment) -> Double {
        if now.still { return now.time >= cut.word.start ? 1 : 0 }
        if now.waits, cut.word.start <= here.line.start + 0.01 { return 1 }
        let seen = seen(page), there = Easing.smoothstep((now.time - max(cut.word.start - seen, now.held)) / (seen + 0.03))
        // (Two that rush at each other are seen on their way.)
        return page.entrance == .collide && !page.form.isTitle && !page.form.isPath ? max(there, 0.40 * Easing.smoothstep((now.time - max(here.line.start - 0.42, now.held)) / 0.12)) : there
    }

    /// A word on a wheel is gone before the wheel has turned it so far that it would be read upwards.
    static func round(_ i: Int, _ page: Page, _ t: Double, _ view: CGAffineTransform, _ rides: Bool) -> Double {
        guard rides, page.hub != nil, page.round.indices.contains(i) else { return 1 }
        // (Past half a turn it has still gone all that way, and not come back from the other side.)
        var turned = (page.round[i] + atan2(view.b, view.a)).truncatingRemainder(dividingBy: 2 * .pi)
        if turned > 1.6 { turned -= 2 * .pi } else if turned < 1.6 - 2 * .pi { turned += 2 * .pi }
        return 1 - Easing.smoothstep((-turned - 0.50) / 0.30)
    }

    /// The whole page as it goes: the way its words came on, the other way round.
    private static func leaves(_ page: Page, _ path: Bool?, _ u: Double) -> CGAffineTransform {
        let e = u * u, mid = PosterPoint(page.area.midX, page.area.midY), W = page.area.width, H = page.area.height
        // A path runs on and out of sight.
        if let rightToLeft = path { return CGAffineTransform(translationX: (rightToLeft ? 0.34 : -0.34) * W * e, y: 0) }
        switch page.form.isTitle ? .zoom : page.entrance {
        case .zoom, .slam, .collide, .pop: return about(mid, x: 1 + 0.42 * e, y: 1 + 0.42 * e)
        case .stretch: return about(mid, x: 1 + 0.60 * e, y: 1 - 0.40 * e)
        case .flip, .split: return about(mid, x: 1 + 0.05 * e, y: 1 - 0.80 * e)
        case .rise, .fade: return CGAffineTransform(translationX: 0, y: -0.14 * H * e)
        case .wipe: return CGAffineTransform(translationX: 0.16 * W * e, y: 0)
        case .skew: return about(mid, lean: 0.35 * e, by: PosterPoint(0.16 * W * e, 0))
        case .gravity: return about(mid, turn: 0.05 * e, by: PosterPoint(0, 0.30 * H * e))
        case .iris, .ripple, .cascade: return about(mid, x: 1 - 0.30 * e, y: 1 - 0.30 * e)
        case .orbit, .fly: return about(mid, x: 1 - 0.28 * e, y: 1 - 0.28 * e, turn: 0.22 * e)
        }
    }

    static func about(_ mid: PosterPoint, x: Double = 1, y: Double = 1, turn: Double = 0, lean: Double = 0, by: PosterPoint = PosterPoint(0, 0)) -> CGAffineTransform {
        var move = CGAffineTransform(translationX: mid.x + by.x, y: mid.y + by.y)
        if turn != 0 { move = move.rotated(by: turn) }
        if lean != 0 { move = CGAffineTransform(a: 1, b: 0, c: -tan(lean), d: 1, tx: 0, ty: 0).concatenating(move) }
        return CGAffineTransform(translationX: -mid.x, y: -mid.y).concatenating(CGAffineTransform(scaleX: x, y: y)).concatenating(move)
    }
    private static func sharp(_ u: Double) -> Double { u <= 0 ? 0 : u >= 1 ? 1 : (1 - pow(2, -10 * u)) / (1 - pow(2, -10)) }
    /// Past its place, and back to it.
    private static func over(_ u: Double, _ much: Double) -> Double { let v = min(1, max(0, u)) - 1; return 1 + (much + 1) * v * v * v + much * v * v }

    /// A block of words on its way: where it is, and what of it is uncovered.
    static func comes(_ cut: Cut, _ page: Page, _ here: Plan, _ now: Moment) -> (move: CGAffineTransform, through: Path?) {
        let block = cut.block, own = page.blocks[block], style = page.entrance, quick = style == .collide ? max(0.45, here.quick) : here.quick, takes = style.takes * quick, head = min(0.5, 0.55 * style.takes) * quick
        // (What is uncovered is each word by itself; what moves is the row, with its first word.)
        let bare: Set<Entrance> = [.wipe, .rise, .iris, .split], first = style == .collide ? here.line.start : bare.contains(style) ? cut.word.start : own.start, late = max(0, now.held - first + seen(page)), u = (now.time - (first - head + late)) / takes
        guard u < 1, !now.still, !(now.waits && own.start <= here.line.start + 0.01) else { return (.identity, nil) }
        let field = page.form.isPath ? here.room.screen : page.area, W = field.width, H = field.height, side = block % 2 == 0 ? -1.0 : 1, e = sharp(u), left = 1 - e, frame = cut.frame.insetBy(dx: -0.06 * cut.frame.height, dy: -0.12 * cut.frame.height)
        // (Uncovered along the way it is set.)
        func uncovered(_ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double) -> Path {
            // On a path a word may lie on its end or round a wheel: it is uncovered as it is read there.
            if page.form.isPath {
                let box = cut.type.box, wide = max(box.width, cut.type.advance) + 0.12, up = min(box.minY, -cut.type.cap) - 0.10, down = max(0, box.maxY) + 0.10
                func at(_ x: Double, _ y: Double) -> CGPoint { let p = cut.place(PosterPoint(min(0, box.minX) - 0.06 + wide * x, up + (down - up) * y)); return CGPoint(x: p.x, y: p.y) }
                var path = Path(); path.addLines([at(x0, y0), at(max(x0, x1), y0), at(max(x0, x1), max(y0, y1)), at(x0, max(y0, y1))]); path.closeSubpath(); return path
            }
            return Path(CGRect(x: frame.minX + frame.width * x0, y: frame.minY + frame.height * y0, width: frame.width * max(0, x1 - x0), height: frame.height * max(0, y1 - y0)))
        }
        let v = min(1, max(0, u)), even = Easing.smoothstep(v), right = here.line.rightToLeft
        switch style {
        case .fade: let s = 1 - pow(1 - v, 3); return (about(own.mid, x: 1 + 0.045 * (1 - s), y: 1 + 0.045 * (1 - s), by: PosterPoint(0, 0.03 * H * (1 - s))), nil)
        case .rise: return (CGAffineTransform(translationX: 0, y: 0.06 * H * left), uncovered(0, 1, 1 - min(1, 0.15 + 1.0 * even), 1))
        case .wipe: return (.identity, right ? uncovered(1 - even, 1, 0, 1) : uncovered(0, even, 0, 1))
        case .slam: return (CGAffineTransform(translationX: side * 0.70 * W * left, y: 0), nil)
        case .skew: return (about(own.mid, lean: 38 * .pi / 180 * left, by: PosterPoint(0, 0.25 * H * left)), nil)
        case .fly: var dice = Dice("fly", here.line.seed &* 17 &+ block); let a = dice.roll() * 2 * .pi; return (about(own.mid, x: 1 - 0.4 * left, y: 1 - 0.4 * left, turn: (dice.roll() - 0.5) * 4.2 * left, by: PosterPoint(cos(a), sin(a)) * (0.8 * W * left)), nil)
        case .zoom: return (about(own.mid, x: 1 + 2.2 * left, y: 1 + 2.2 * left), nil)
        case .stretch: return (about(own.mid, x: 1 + 2 * left, y: 1 - 0.67 * left, by: PosterPoint(side * 0.25 * W * left, 0)), nil)
        case .pop: let s = 0.3 + 0.7 * over(u, 2.2); return (about(own.mid, x: s, y: s), nil)
        case .iris:
            let r = hypot(frame.width, frame.height) / 2 * even
            return (about(cut.mid, x: 1 + 0.08 * left, y: 1 + 0.08 * left), Path(ellipseIn: CGRect(x: frame.midX - r, y: frame.midY - r, width: 2 * r, height: 2 * r)))
        case .collide:
            // Two and two rush at each other, meet, and spring apart to their places.
            let mate = block ^ 1, other = page.blocks.indices.contains(mate) ? page.blocks[mate].mid : own.mid, meet = (own.mid + other) / 2 - own.mid
            if v < 0.42 { let r = pow(v / 0.42, 2.4), squash = Easing.smoothstep((v - 0.34) / 0.08); return (about(own.mid, x: 1 - 0.40 * squash, y: 1 + 0.10 * squash, by: PosterPoint(side * 0.75 * W, 0) * (1 - r) + meet * (0.55 * r)), nil) }
            let k = over((v - 0.42) / 0.58, 1.9), grown = 1 + 0.14 * sin(.pi * min(1, (v - 0.42) / 0.58)); return (about(own.mid, x: (0.60 + 0.40 * k) * grown, y: (1.10 - 0.10 * k) * grown, by: meet * (0.55 * (1 - k))), nil)
        case .gravity: let k = over((v - 0.16) / 0.84, 1.6); return (about(own.mid, turn: side * 0.24 * (1 - k), by: PosterPoint(side * 0.03 * W, -(0.70 + 0.08 * Double(block)) * H) * (1 - k)), nil)
        case .flip: return (about(own.mid, y: max(0.02, sin(.pi / 2 * min(1.12, over(u, 1.2))))), nil)
        case .split: return (.identity, uncovered(0.5 - 0.5 * even, 0.5 + 0.5 * even, 0, 1))
        case .orbit:
            let k = 1 - pow(1 - v, 4), mid = PosterPoint(page.area.midX, page.area.midY)
            return (about(own.mid, x: 0.5 + 0.5 * k, y: 0.5 + 0.5 * k).concatenating(about(mid, turn: -1.4 * (1 - k))), nil)
        case .ripple, .cascade: return (.identity, nil)
        }
    }

    // MARK: Drawing a word

    /// What a word is drawn in: all the plain ones of a line alike, the one it is about in the colour the others do not use.
    static func coat(_ cut: Cut, _ now: Moment, _ pen: PosterPen) -> PosterPen.Coat {
        let word = cut.word, key = cut.look == .key || cut.look == .hollowKey
        return PosterPen.Coat(sample: pen.ink.sample(slot: 0.5, seed: 11, back: 0, odd: false, part: key ? .star : .other), waiting: 1,
                              sung: now.still ? (now.time >= word.start ? 1 : 0) : min(1, max(0, (now.sung - word.start) / max(0.12, word.length))))
    }
    static func hollow(_ look: Look) -> Bool { look == .hollow || look == .hollowKey }

    // MARK: The light behind the word being sung

    /// How far it reaches, in ems: with a quiet voice, and with a loud one; and where nobody is listening to the song.
    static let reach = 0.08...0.21, unheard = 0.15
    /// How much of it there is `time` into the song: it comes up with the word, and goes as the next one is sung or the voice stops.
    static func lit(_ word: PosterLine.Word, next: PosterLine.Word?, at time: Double) -> Double {
        let ends = min(next?.start ?? .infinity, word.start + max(0.30, word.length + 0.10))
        return Easing.smoothstep((time - word.start + 0.06) / 0.20) * (1 - Easing.smoothstep((time - ends) / 0.30))
    }
    /// Soft, in the cover's own colour, under that word alone. (The owner asked for it, 28 Dec 2026. Dark letters on a light wallpaper have none: it would be a smudge.)
    static func light(_ page: Page, _ here: Plan, _ now: Moment, _ view: CGAffineTransform, _ fades: Double, energy: Double, _ pen: PosterPen) {
        guard here.line.timed, !here.line.rest, page.form != .marker, !pen.tiles, !pen.dry, pen.ink.dark < 0.5 else { return }
        let tall = energy > 0.01 ? reach.lowerBound + (reach.upperBound - reach.lowerBound) * min(1, energy) : unheard, words = here.line.words
        let colour = (pen.ink.key ?? pen.ink.stops.0).colour
        for cut in page.cuts where !cut.pictured && now.sung > cut.word.start - 0.07 && now.sung < cut.word.start + cut.word.length + 1 {
            let next = cut.word.id + 1 < words.count ? words[cut.word.id + 1] : nil, much = lit(cut.word, next: next, at: now.sung) * fades
            guard much > 0.01, cut.frame.applying(view).intersects(here.room.screen) else { continue }
            var under = pen.context
            under.opacity *= much
            under.addFilter(.shadow(color: colour.opacity(0.8), radius: tall * cut.size * abs(view.a * view.d - view.b * view.c).squareRoot(), options: .shadowOnly))
            // (It comes on with the word.)
            let come = comes(cut, page, here, now)
            under.concatenate(come.move.concatenating(view))
            // (Of the letters drawn fat: what a letter itself throws is mostly under it, and nothing of it was to be seen.)
            under.stroke(cut.path, with: .color(colour), style: StrokeStyle(lineWidth: cut.size * (hollow(cut.look) ? 0.06 : 0.11), lineJoin: .round))
        }
    }

    /// One word as it is now, its page seen through `view`.
    static func lay(_ i: Int, _ page: Page, _ here: Plan, _ now: Moment, _ view: CGAffineTransform, _ fades: Double, _ pen: inout PosterPen) {
        let cut = page.cuts[i], word = cut.word, t = now.time, first = max(word.start - seen(page), now.held)
        guard fades > 0.004, now.still ? t >= word.start : t > first - 0.10 || page.form == .band || page.form == .marquee || page.entrance == .collide else { return }
        let waits = now.waits && word.start <= here.line.start + 0.01, there = there(cut, page, here, now)
        var own = pen, move = CGAffineTransform.identity, through: Path?
        own.turnsPictures = true
        let shade: GraphicsContext.Shading, coat = coat(cut, now, pen)
        shade = pen.shading(coat, cut.type) { cut.place($0) }
        if page.form.isTitle, !now.still { return title(cut, page, here, now, view, fades, coat, shade, &own) }

        let come = comes(cut, page, here, now); move = come.move; through = come.through
        // (A word that is held, or sung already, stands: no swelling, no pulse. The owner, 25 Dec 2026: "i kinda dont like how the
        // words keep moving around and jiggling so much".)
        let all = move.concatenating(view)
        guard there > 0.004, cut.frame.insetBy(dx: -0.1 * cut.size, dy: -0.1 * cut.size).applying(all).intersects(here.room.screen) else { return }
        if let through { own.context.clip(to: through.applying(view)) }

        if [.ripple, .cascade].contains(page.entrance), !page.form.isPath, !now.still, !waits, t < word.start + 0.62 + 0.035 * Double(cut.type.letters.count) { return letters(cut, page, here, now, all, fades, coat, &own) }
        let close: Set<Form> = [.wave, .arc, .stair, .ring, .echo, .centre, .along, .swell, .ascent, .descent, .growing]
        if let act = own.acts[word.id], !close.contains(page.form), !LyricComposition.closeActs.contains(act.action) { own.acts[word.id] = nil }
        func map(_ p: PosterPoint) -> PosterPoint { let q = cut.place(p), to = CGPoint(x: q.x, y: q.y).applying(all); return PosterPoint(to.x, to.y) }
        let hollow = hollow(cut.look)
        if own.tiles || cut.pictured { return own.word(cut.type, word, opacity: fades * there, waiting: 1) { map($0) } }
        if let acted = own.acted(cut.type, word, map) {
            let shade = pen.shading(coat, cut.type) { map($0) }
            func paint(_ path: Path, _ much: Double) { if hollow { stroke(path, shade, cut.size * 0.026 * abs(all.a * all.d - all.b * all.c).squareRoot(), much, &own) } else { own.fill(path, shade, much) } }
            paint(acted.path, fades * there)
            for letter in acted.loose { paint(letter.path, fades * there * letter.opacity) }
            return
        }
        own.context.concatenate(all)
        if hollow { stroke(cut.path, shade, max(1.4, cut.size * 0.026), fades * there, &own) } else { own.fill(cut.path, shade, fades * there) }
    }
    private static func stroke(_ path: Path, _ shade: GraphicsContext.Shading, _ width: Double, _ opacity: Double, _ pen: inout PosterPen) {
        guard opacity > 0.004, !pen.dry else { return }
        let was = pen.context.opacity
        pen.context.opacity = was * min(1, opacity); pen.context.stroke(path, with: shade, style: StrokeStyle(lineWidth: width, lineJoin: .round)); pen.context.opacity = was
    }

    /// Letter by letter: dropping into the word one after another, or popping up out of its foot.
    private static func letters(_ cut: Cut, _ page: Page, _ here: Plan, _ now: Moment, _ all: CGAffineTransform, _ fades: Double, _ coat: PosterPen.Coat, _ pen: inout PosterPen) {
        let drops = page.entrance == .cascade, each = drops ? 0.028 : 0.035, takes = drops ? 0.45 : 0.50, from = max(cut.word.start - 0.14, now.held), shade = pen.shading(coat, cut.type) { cut.place($0) }, hollow = hollow(cut.look)
        var own = pen
        own.context.concatenate(all)
        for (k, letter) in cut.type.letters.enumerated() {
            let u = (now.time - from - each * Double(min(k, 13))) / takes, e = over(u, 1.6), there = Easing.smoothstep(u / 0.35)
            guard there > 0.004 else { continue }
            var path = Path()
            let mid = letter.x + letter.advance / 2, s = drops ? 1 : 0.6 + 0.4 * e, dy = (drops ? -0.70 : 0.50) * (1 - e), turn = drops ? 0.16 * (1 - e) : 0
            for contour in letter.outline { path.addLines(contour.map { p in
                let x = (p.x + letter.x - mid) * s, y = p.y * s, q = cut.place(PosterPoint(mid + x * cos(turn) - y * sin(turn), y * cos(turn) + x * sin(turn) + dy)); return CGPoint(x: q.x, y: q.y)
            }); path.closeSubpath() }
            if hollow { stroke(path, shade, max(1.4, cut.size * 0.026), fades * there, &own) } else { own.fill(path, shade, fades * there) }
        }
    }

    // MARK: Titles

    /// The place of a word on a title page: it comes up within that and never leaves it.
    private static func slot(_ cut: Cut) -> CGRect {
        let up = max(cut.type.cap, -cut.type.box.minY), down = max(0.03, cut.type.box.maxY)
        return CGRect(x: cut.frame.minX, y: cut.at.y - up * cut.size, width: cut.frame.width, height: (up + down) * cut.size).insetBy(dx: -0.05 * cut.size, dy: -0.055 * cut.size)
    }

    private static func title(_ cut: Cut, _ page: Page, _ here: Plan, _ now: Moment, _ view: CGAffineTransform, _ fades: Double, _ coat: PosterPen.Coat, _ shade: GraphicsContext.Shading, _ pen: inout PosterPen) {
        // It sets out a fifth of a second early and is all but there on the beat.
        let t = now.time, start = cut.word.start, from = max(start - 0.20, now.held), u = (t - from) / max(0.20, 0.34 * here.quick), e = sharp(u), slot = slot(cut), right = here.line.rightToLeft
        pen.context.concatenate(view)
        func whole(_ much: Double = 1) { if hollow(cut.look) { stroke(cut.path, shade, max(1.4, cut.size * 0.026), fades * much, &pen) } else { pen.fill(cut.path, shade, fades * much) } }
        func part(_ a: Double, _ b: Double) -> CGRect { CGRect(x: right ? slot.maxX - slot.width * b : slot.minX + slot.width * a, y: slot.minY, width: slot.width * max(0, b - a), height: slot.height) }
        /// In its slot, moved by so much of it.
        func moved(_ x: Double, _ y: Double) { pen.context.clip(to: Path(slot)); pen.context.translateBy(x: x * slot.width, y: y * slot.height); whole() }
        let side: Double = cut.block % 2 == 0 ? -1 : 1
        switch page.form {
        case _ where now.waits && start <= here.line.start + 0.01 && page.form != .band && page.form != .marquee:
            whole(); if page.form == .marker { strip(cut, right, Easing.smoothstep((now.sung - start + 0.04) / 0.2), &pen, .identity, fades) }
            return
        case .band, .marquee:
            // Hollow from the first, and filled as it is sung.
            let there = Easing.smoothstep((t - max(here.line.start - 0.22, now.held)) / 0.24)
            stroke(cut.path, shade, max(1.4, cut.size * 0.022), fades * there * 0.75, &pen)
            if coat.sung > 0 { pen.context.clip(to: Path(part(0, 0.04 + 0.96 * coat.sung))); whole() }
            return
        case .typing:
            // Letter by letter, as fast as a typist.
            let count = cut.type.letters.count, each = min(0.06, cut.word.length / Double(max(1, count))), shown = Int((t - max(start - 0.05, now.held)) / max(0.01, each)) + 1
            guard t >= max(start - 0.05, now.held) else { return }
            if shown >= count { return whole() }
            var some = cut; some.type.letters = Array(cut.type.letters.prefix(shown))
            return pen.fill(Setter.outline(some), shade, fades)
        case .cut:
            guard t >= max(start - 0.04, now.held) else { return }
            let s = 1 + 0.06 * (1 - Easing.smoothstep((t - start + 0.04) / 0.09)); pen.context.concatenate(about(cut.mid, x: s, y: s)); return whole()
        default: break
        }
        guard u > 0 else { return }
        guard u < 1.4 || page.form == .giant || page.form == .marker else { return whole() }
        switch page.form {
        case .reveal, .chapter, .steps:
            // A bar runs over its place and off the far side of it, and the word is there.
            let a = Easing.smoothstep(min(1, u * 2)), b = Easing.smoothstep(min(1, max(0, u * 2 - 1)))
            if b > 0 { var under = pen; under.context.clip(to: Path(part(0, b))); under.fill(cut.path, shade, fades) }
            if a > b { var bar = cut; bar.look = page.form == .steps ? .plain : .key; pen.fill(Path(part(b, a)), .color(Self.coat(bar, now, pen).sample.sung), fades) }
        case .slam: let k = min(1, max(0, u)), s = 1 - (1 - sharp(k)) + 0.07 * sin(.pi * min(1, k * 1.2)) * k; moved(side * 1.06 * (1 - s), 0)
        case .halves: moved((cut.mid.x < page.area.midX && cut.block == 0 || cut.block == 0 ? -1 : 1) * (right ? -1 : 1) * 1.06 * (1 - e), 0)
        case .sides: moved(side * (right ? -1 : 1) * 1.06 * (1 - e), 0)
        case .boxed where cut.look == .key: let s = 1.35 - 0.35 * over(u, 1.1); pen.context.concatenate(about(cut.mid, x: s, y: s)); whole(Easing.smoothstep(u / 0.35))
        case .marker:
            whole(Easing.smoothstep(u / 0.5))
            let k = sharp((t - max(start - 0.04, now.held)) / 0.30)
            if k > 0 { strip(cut, right, k, &pen, .identity, fades) }
        case .giant:
            // One letter after another out of the foot of its place.
            let count = cut.type.letters.count
            if t > from + 0.045 * Double(count) + 0.5 { return whole() }
            pen.context.clip(to: Path(slot))
            for k in 0..<count {
                let left = 1 - sharp((t - from - 0.045 * Double(k)) / 0.40); guard left < 1 else { continue }
                var one = cut; one.type.letters = [cut.type.letters[k]]; one.at.y += left * slot.height * 1.05
                pen.fill(Setter.outline(one), shade, fades)
            }
        default: moved(0, 1.05 * (1 - e))
        }
    }

    /// The strip of colour behind a word, and the word upon it.
    private static func strip(_ cut: Cut, _ right: Bool, _ much: Double, _ pen: inout PosterPen, _ view: CGAffineTransform, _ fades: Double) {
        // (Each word has its own, a gap between them, nearly down to the next row.)
        let up = max(cut.type.cap, -cut.type.box.minY) * cut.size, pad = 0.055 * cut.size, wide = (cut.frame.width + 2 * pad) * much
        let box = CGRect(x: right ? cut.frame.maxX + pad - wide : cut.frame.minX - pad, y: cut.at.y - up - 0.045 * cut.size, width: wide, height: up + 0.165 * cut.size)
        var own = pen
        own.context.concatenate(view); own.fill(Path(box), .color(pen.ink.tileColour), fades)
        own.context.clip(to: Path(box)); own.fill(cut.path, .color(pen.ink.tileText), fades)
    }

    // MARK: What there is besides words

    static func stroke(_ mark: Mark, _ page: Page, _ here: Plan, _ now: Moment, _ view: CGAffineTransform, _ fades: Double, _ pen: inout PosterPen) {
        let t = now.time, start = max(mark.start, now.held), ready = now.still || now.waits && mark.start <= here.line.start, u = now.waits && ready ? 1 : ready ? (t >= here.line.start - 0.01 ? 1 : 0) : min(1, max(0, (t - start) / mark.takes))
        guard u > 0, fades > 0.004, !pen.dry, let any = page.cuts.first else { return }
        var own = pen, one = any; one.look = mark.key ? .key : .plain
        let colour = coat(one, Moment(time: .infinity), pen).sample.sung, H = page.area.height, slid = now.still ? 0 : min(14, max(0, now.sung - start))
        own.context.concatenate(view)
        switch mark.kind {
        case .copy(let slides): own.context.translateBy(x: slides.x * slid, y: slides.y * slid); own.fill(mark.path, .color(colour), fades * mark.strength * Easing.smoothstep(u))
        // (It stops short of the edge of the screen.)
        case .ghost(let slides): own.context.translateBy(x: min(0.06 * page.area.width, max(-0.06 * page.area.width, slides.x * slid)), y: slides.y * slid); stroke(mark.path, .color(colour), max(1.4, 0.0042 * H) * mark.width, fades * mark.strength * Easing.smoothstep(u), &own)
        case .reflection:
            guard mark.points.count == 2 else { return }
            let y = mark.points[0].y, deep = mark.points[1].y - y
            own.context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * y))
            for cut in page.cuts {
                let there = now.still ? (t >= cut.word.start ? 1 : 0) : Easing.smoothstep((t - max(cut.word.start - 0.12, now.held)) / 0.15), ink = coat(cut, now, pen).sample.sung
                // (Its ground line is the letters' own foot.)
                own.fill(cut.path, .linearGradient(Gradient(colors: [ink.opacity(mark.strength), ink.opacity(0)]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y - deep * 1.05)), fades * there)
            }
        case .rule, .frame:
            var points = mark.points; if case .frame = mark.kind, let first = points.first { points.append(first) }
            guard points.count > 1 else { return }
            let e = sharp(u), long = zip(points, points.dropFirst()).reduce(0) { $0 + simd_length($1.1 - $1.0) }
            var left = long * e, path = Path()
            path.move(to: CGPoint(x: points[0].x, y: points[0].y))
            for (a, b) in zip(points, points.dropFirst()) where left > 0 { let far = simd_length(b - a), p = a + (b - a) * min(1, left / max(0.01, far)); path.addLine(to: CGPoint(x: p.x, y: p.y)); left -= far }
            stroke(path, .color(colour), max(1.6, 0.0052 * H), fades * mark.strength, &own)
        case .cursor(let blinks):
            // After what has been typed so far, or where the first letter will be; one that does not blink waits at the very end.
            let em = mark.strength, right = here.line.rightToLeft, last = blinks ? page.cuts.last { t >= max($0.word.start - (now.still ? 0 : 0.05), now.held) } ?? any : page.cuts.max { $0.word.id < $1.word.id } ?? any, typed = !blinks || t >= max(any.word.start - 0.05, now.held)
            var x = typed ? (right ? last.frame.minX : last.frame.maxX) : (right ? last.frame.maxX : last.frame.minX)
            if blinks, typed, !now.still {
                let count = last.type.letters.count, each = min(0.06, last.word.length / Double(max(1, count))), shown = min(count, Int((t - max(last.word.start - 0.05, now.held)) / max(0.01, each)) + 1)
                if shown < count { let letter = last.type.letters[shown - 1]; x = last.place(PosterPoint(letter.x + letter.advance, 0)).x }
            }
            guard !blinks || now.still || (t - start).truncatingRemainder(dividingBy: 0.9) < 0.45 else { return }
            let gap = (typed ? 0.16 : 0) * em, box = CGRect(x: right ? x - gap - 0.42 * em : x + gap, y: last.at.y - 0.80 * em, width: 0.42 * em, height: 0.94 * em)
            own.fill(Path(box), .color(colour), fades * Easing.smoothstep(u))
        }
    }
}

extension DynamicLayout.Mark {
    /// Over the words, not behind them.
    var over: Bool { switch kind { case .cursor, .frame, .rule: return true; default: return false } }
}
