import SwiftUI

// Carousel: what goes with the words, and the break (`BoldRest.swift`).
//
// The reading is a second thread on the drum. It is one running line of its
// own, wound on a rim a little wider than the drum and geared to it: however
// much longer or shorter than their words the readings are, the thread runs so
// much faster or slower between two words that each reading comes to the front
// with its word. An answer comes round the other way: a ring inside the drum,
// from the left as the song goes by from the right, over the lead and out on
// the right again. In a break one steps back from the word last sung, and the
// drum is seen whole: the thread wound close from top to bottom, a tall barrel
// of type turning, its girth at every height that of the music there, low at
// the foot. Then in again, on to the next line's first word.

@MainActor
enum CarouselRest {
    /// How far under the middle a word's baseline is, in its own size.
    static func baseline(reads: Bool, under: Bool) -> Double { reads ? 0.10 : under ? 0.16 : 0.36 }

    static let reading = 0.52, answer = 0.50
    /// How far over the drum its rim stands.
    static let rim = 1.06, inner = 0.70

    /// Where the thread of readings is when the drum stands at `now`: it goes
    /// through the middle of each reading as the drum does through its word.
    static func geared(_ now: Double, words: [Double], readings: [Double]) -> Double {
        guard words.count == readings.count, let first = words.first, let last = words.last else { return now }
        if now <= first { return readings[0] + now - first }
        if now >= last { return readings[readings.count - 1] + now - last }
        let i = max(0, (words.lastIndex { $0 <= now } ?? 0)), j = min(words.count - 1, i + 1)
        guard j > i, words[j] > words[i] else { return readings[i] }
        return readings[i] + (readings[j] - readings[i]) * (now - words[i]) / (words[j] - words[i])
    }

    /// The answer's ring: how far round from the front it is, from the left
    /// and on to the right.
    static func ring(start: Double, end: Double, leaves: Double, at time: Double) -> Double {
        let goes = goes(start: start, end: end, leaves: leaves)
        let drift = 0.10 * min(1, max(0, (time - start) / max(0.4, end - start)))
        return -2.5 * (1 - StageCurve.settle(time - start + 0.34, 9, damping: 0.8)) + drift + 2.6 * StageCurve.spring(time - goes, 4.6)
    }
    static func goes(start: Double, end: Double, leaves: Double) -> Double { min(max(end + 0.35, start + 1.0), max(end, leaves)) }

    static func letter(_ letter: StageGlyphs.Letter, spot: CarouselSpot, dx: Double, size: CGFloat, at middle: CGPoint) -> CGAffineTransform {
        let place = spot.project(dx, up: spot.lift), shape = spot.shape(dx, up: spot.lift)
        return StageBrush.place(letter, lift: CGFloat(spot.lift) / size, size: size, at: CGPoint(x: middle.x + place.x, y: middle.y + place.y),
                                across: CGVector(dx: shape.a, dy: shape.b), down: CGVector(dx: shape.c, dy: shape.d))
    }
}

extension CarouselRest {
    /// A line's readings in one running line: where each word's middle is, and
    /// for each run the middle of what reads it.
    struct Readings {
        var spots: [(word: StageAsideWord, at: Double)] = [], centres: [Double] = [], size: CGFloat = 0

        init(_ read: [StageAsideWord], runs: [StageRun], type: Double) {
            size = CGFloat(type * CarouselRest.reading)
            guard !read.isEmpty else { return }
            let gap = 0.34 * Double(size)
            var edge = 0.0
            for run in runs {
                let own = read.filter { $0.run == run.id }, from = edge
                for word in own {
                    let wide = Double(word.type.advance * size)
                    spots.append((word, edge + wide / 2)); edge += wide + gap
                }
                centres.append(own.isEmpty ? from - gap / 2 : (from + edge - gap) / 2)
            }
        }
    }

    /// The thread as it stands when the drum is at `now`. `lit`: how far a letter is sung.
    static func draw(_ thread: Readings, drum: CarouselDrum, places: [Double], now: Double, side: Double, twist: Double, base: Double, middle: CGPoint, strength: Double = 1,
                     raised: (StageAsideWord) -> Double = { _ in 0 }, colours: (Int) -> (rest: Color, sung: Color), lit: (StageAsideWord, Int) -> Double, with brush: inout StageBrush) {
        let rim = CarouselDrum(radius: drum.radius * rim, size: drum.size, climb: drum.climb, eye: drum.eye), turned = geared(now, words: places, readings: thread.centres), size = thread.size
        for (word, at) in thread.spots {
            let along = at - turned
            guard abs(along) / rim.radius < CarouselDrum.reach else { continue }
            let spot = CarouselSpot(drum: rim, along: along, side: side, twist: twist, raised: 0, baseline: drum.size * (base + 0.74), lift: Double(size) * 0.3)
            let up = CGFloat(raised(word)), colour = colours(word.run)
            for (i, letter) in word.type.letters.enumerated() {
                let dx = Double((letter.middle - word.type.advance / 2) * size), seen = CarouselDrum.seen(spot.angle(dx)) * strength
                guard seen > 0.004 else { continue }
                let lit = lit(word, i), place = Self.letter(letter, spot: spot, dx: dx, size: size, at: middle).concatenating(CGAffineTransform(translationX: 0, y: -size * 0.05 * up))
                if lit < 1 { brush.letter(letter, place, colour.rest, seen * StageLit.waiting * (1 - lit * 0.5)) }
                brush.letter(letter, place, colour.sung, seen * lit)
            }
        }
    }
}

extension StageLyricView {
    /// The thread of readings under the words.
    @ViewBuilder
    func carouselReadings(_ runs: [StageRun], _ read: [StageAsideWord], drum: CarouselDrum, places: [Double], now: Double, side: Double, twist: Double, base: Double) -> some View {
        if !read.isEmpty {
            let over = CGSize(width: stageSize.width * 0.125, height: stageSize.height * 0.20)
            Canvas { context, _ in
                var brush = StageBrush(context: context)
                let middle = CGPoint(x: over.width + stageSize.width / 2, y: over.height + stageSize.height / 2)
                CarouselRest.draw(CarouselRest.Readings(read, runs: runs, type: drum.size), drum: drum, places: places, now: now, side: side, twist: twist, base: base, middle: middle, strength: readingsCome(runs),
                                  raised: { reduceMotion ? 0 : StageLit.lift(start: $0.start, end: $0.end, at: time) },
                                  colours: { let sample = sample(runs[$0], of: runs.count); return (sample.rest, sample.sung) },
                                  lit: { StageLit.letter($1, of: $0.type.letters.count, start: $0.start, end: $0.end, at: time, still: reduceMotion) }, with: &brush)
            }
            .padding(.horizontal, -over.width).padding(.vertical, -over.height)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// The answers, on a ring inside the drum that turns the other way.
    @ViewBuilder
    func carouselAnswers(_ runs: [StageRun], drum: CarouselDrum, base: Double) -> some View {
        let groups = answerWords(runs)
        if !groups.isEmpty {
            let over = CGSize(width: stageSize.width * 0.125, height: stageSize.height * 0.20)
            Canvas { context, _ in
                var brush = StageBrush(context: context)
                let middle = CGPoint(x: over.width + stageSize.width / 2, y: over.height + stageSize.height / 2)
                let leaves = carry?.outgoing.map(StageMotion.carouselHandover) ?? exitStart
                let sample = ink.sample(slot: 0.5, seed: UInt64(abs(seed &+ 31))), sung = sample.sweeps ? sample.sung : sample.rest
                for words in groups {
                    guard let start = words.first?.start, let end = words.map(\.end).max() else { continue }
                    let goes = CarouselRest.goes(start: start, end: end, leaves: leaves)
                    guard time > start - 0.5, time < goes + 1.6 else { continue }
                    let gap: CGFloat = 0.30, wide = words.reduce(CGFloat(0)) { $0 + $1.type.advance } + gap * CGFloat(words.count - 1)
                    let ring = CarouselDrum(radius: drum.radius * CarouselRest.inner, size: drum.size * CarouselRest.answer, climb: 0, eye: drum.eye)
                    let size = min(CGFloat(ring.size), CGFloat(ring.radius) * 1.9 / max(0.1, wide))
                    let turn = reduceMotion ? 0 : CarouselRest.ring(start: start, end: end, leaves: leaves, at: time)
                    let speed = reduceMotion ? 0 : (CarouselRest.ring(start: start, end: end, leaves: leaves, at: time + 0.008) - CarouselRest.ring(start: start, end: end, leaves: leaves, at: time - 0.008)) / 0.016
                    let fade = reduceMotion ? Easing.smoothstep((time - start + 0.3) / 0.3) * (1 - Easing.smoothstep((time - goes) / 0.4)) : 1 - Easing.smoothstep((time - goes - 0.15) / 0.75)
                    let spot = CarouselSpot(drum: ring, along: turn * ring.radius, side: 1, twist: max(-0.2, min(0.2, -speed * 0.03)), raised: 0,
                                            baseline: -drum.size * (0.72 - base + 0.36), lift: Double(size) * 0.3)
                    var pen = -wide / 2 * size
                    for word in words {
                        for (i, letter) in word.type.letters.enumerated() {
                            let dx = Double(pen + letter.middle * size), angle = spot.angle(dx), seen = CarouselDrum.seen(angle) * fade
                            guard seen > 0.004 else { continue }
                            let lit = StageLit.letter(i, of: word.type.letters.count, start: word.start, end: word.end, at: time, still: reduceMotion)
                            let place = CarouselRest.letter(letter, spot: spot, dx: dx, size: size, at: middle)
                            if lit < 1 { brush.letter(letter, place, sample.rest, seen * 0.45 * (1 - lit * 0.5)) }
                            brush.letter(letter, place, sung, seen * lit)
                        }
                        pen += (word.type.advance + gap) * size
                    }
                }
            }
            .padding(.horizontal, -over.width).padding(.vertical, -over.height)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

// MARK: - The break

extension CarouselRest {
    /// The thread of a line: where each of its words' middles is, and its length with the gap to the next.
    struct Thread {
        var places: [Double] = [], sizes: [CGFloat] = [], length = 0.0

        init(_ words: [StageWordset.Word], type: CGFloat, room: CGFloat) {
            for word in words {
                let size = min(type, room / max(0.1, word.box.advance / 100)), wide = Double(word.box.advance / 100 * size)
                sizes.append(size); places.append(length + wide / 2); length += wide + Double(type) * 0.34
            }
        }

        /// A piece of thread `length` long with as many of a line's words on it as go there.
        @MainActor static func filling(_ length: Double, with line: StageWordset, _ thread: Thread, gap: Double) -> (StageWordset, Thread) {
            var words = StageWordset(nil, marks: .none, ink: LyricInk(), sung: true), some = Thread([], type: 0, room: 0), wide: [Double] = [], used = 0.0
            guard !line.words.isEmpty else { return (words, some) }
            for i in 0..<200 {
                let word = line.words[i % line.words.count], size = thread.sizes[i % line.words.count], own = Double(word.box.advance / 100 * size)
                guard used + own + gap <= length || i == 0 && own <= length else { break }
                words.words.append(word); some.sizes.append(size); wide.append(own); used += own + gap
            }
            // (What is over goes between them.)
            let more = wide.isEmpty ? 0 : max(0, length - used) / Double(wide.count)
            var x = 0.0
            for own in wide { some.places.append(x + own / 2); x += own + gap + more }
            some.length = length
            return (words, some)
        }
    }

    /// How the drum turns through a break: up to speed, on, and slower again, in one throw.
    struct Turn {
        var from: Double, to: Double, starts: Double, ends: Double, speed: Double
        static let held = 0.12

        func place(_ t: Double) -> Double {
            let s = max(0, t - starts)
            guard to.isFinite else { return from + speed * (s < 2 ? s * s / 4 : s - 1) }
            let long = max(0.05, ends - starts), way = to - from, u = min(s, long), ramp = min(2, long * 0.45), v = way / (long - ramp)
            return from + (u < ramp ? v * u * u / (2 * ramp) : u > long - ramp ? way - v * (long - u) * (long - u) / (2 * ramp) : v * (u - ramp / 2))
        }
    }

    /// Where the thread has to lie on a ring of `girth` for the rings to be seen as
    /// far apart as they are wound: a wide one is nearer, and would come down over
    /// the next. (Reckoned a little to the side of the front, so that both that and
    /// the ends of the rows are even.)
    static func laid(_ y: Double, girth: Double, radius: Double, eye: Double, tilt: Double) -> Double {
        let c = cos(tilt), s = sin(tilt), near = girth * 0.86, on = y + radius * (0.86 - 0.55) * s
        return (on * (eye + radius - near * c) - eye * (near - radius * 0.55) * s) / max(eye * 0.4, eye * c - on * s)
    }

    static func draw(_ at: StageRest, ink: LyricInk, stage: CGSize, reach: CGSize, with brush: inout StageBrush) {
        let rest = at.rest, time = rest.time
        let before = StageWordset(at.before, marks: at.marks.before, ink: ink, sung: true), after = StageWordset(at.after, marks: at.marks.after, ink: ink, sung: false)
        guard let line = at.before ?? at.after else { return }
        let read0 = at.before?.readingWords(before.runs) ?? [], read1 = at.after?.readingWords(after.runs) ?? []
        let reads0 = at.before == nil ? !read1.isEmpty : !read0.isEmpty, reads1 = at.after == nil ? reads0 : !read1.isEmpty
        let (type, drum, room) = line.carouselDrum(reads: reads0), climb1 = line.carouselDrum(reads: reads1).drum.climb
        let own = Thread(before.words, type: type, room: room), next = Thread(after.words, type: type, room: room)
        // What goes round: the line before, or before the first one, the next.
        let echo = before.words.isEmpty ? next : own, echoed = before.words.isEmpty ? after : before
        guard echo.length > 0 else { return }
        let span = rest.span, wide = drum.radius * 2.05

        // Seen from afar, and near again: in a short break one hardly steps back.
        let much = Easing.smoothstep((span - 0.9) / 4.5), comes = Easing.smoothstep((rest.since - Turn.held) / min(2.4, 0.45 * span))
        let goes = rest.gives.isFinite && !next.places.isEmpty ? Easing.smoothstep((time - (rest.gives - min(2.3, 0.45 * span) - 0.12)) / min(2.3, 0.45 * span)) : 0
        let open = much * comes * (1 - goes), whole = open.squareRoot()

        // The thread: the line over and over, then the next one's words.
        let from = own.places.last ?? 0, pace = 0.40 * wide, long = rest.gives - 0.12 - rest.takes - Turn.held
        var turn = Turn(from: from, to: .infinity, starts: rest.takes + Turn.held, ends: .infinity, speed: pace), joins = Double.infinity
        if rest.gives.isFinite, let first = next.places.first {
            let rounds = max(own.places.isEmpty ? 0 : 1, ((pace * max(0, long - 2) * (0.25 + 0.75 * much) + from - first) / echo.length).rounded())
            joins = rounds * echo.length
            turn.to = joins + first; turn.ends = rest.gives - 0.12
        }
        let now = turn.place(time), side: Double = echoed.runs.first.map { LyricScript.isRightToLeft($0.text) } == true ? -1 : 1
        let radius = drum.radius + (wide - drum.radius) * open, eye = radius * 2.6
        let near = drum.climb + (climb1 - drum.climb) * goes, climb = near + (Double(type) * 0.198 - near) * open
        let zoom = 1 - 0.47 * open
        let base0 = baseline(reads: reads0, under: false), base1 = baseline(reads: reads1, under: false), base = (base0 + (base1 - base0) * goes) * (1 - open) + 0.36 * open
        let speed = (turn.place(time + 0.008) - turn.place(time - 0.008)) / 0.016 / radius, twist = max(-0.2, min(0.2, speed * 0.028)) * (1 - open)
        let high = Double(stage.height / 2 + reach.height), grown = 0.7 + 0.3 * Easing.smoothstep(rest.since / 12)

        let tilt = open * 0.11 * sin(rest.since * 0.19)
        /// The girth at a height: the music there, low at the foot.
        func girth(_ y: Double) -> Double {
            guard open > 0 else { return 1 }
            let slot = 0.5 - y * zoom / (2 * high * 0.86)
            let wave = 0.10 * sin(y / high * 2.6 + rest.since * 0.5)
            // (Of three rings together, or one would stand out over the next.)
            let ear = rest.voice(slot) * 0.5 + (rest.voice(slot - 0.09) + rest.voice(slot + 0.09)) * 0.25
            return 1 + open * grown * (0.72 * (ear - 0.30) + wave)
        }
        /// Where a point of a word goes: the word `along` the thread from the front, the point `dx` from its middle, `up` from its baseline.
        func project(_ along: Double, _ dx: Double, _ up: Double, _ size: Double) -> (point: CGPoint, angle: Double) {
            let round = (side * along + dx) / radius, angle = round - side * twist * (up / Double(type) - 0.35), y = side * round * climb, r = radius * girth(y)
            // Seen a little from above, then from below.
            let deep = r * cos(angle), high = y + (open > 0 ? (laid(y, girth: r, radius: radius, eye: eye, tilt: tilt) - y) * whole : 0) + base * size - up, z = deep * cos(tilt) - high * sin(tilt) - radius, scale = eye / (eye - z) * zoom
            return (CGPoint(x: r * sin(angle) * scale, y: (high * cos(tilt) + (deep - radius * 0.55) * sin(tilt)) * scale), angle)
        }
        func seen(_ angle: Double, _ y: Double) -> Double {
            // (Round the side it is hidden sooner than half-way, so near is one to it.)
            let front = max(0, (cos(angle) - 0.27 * whole) / (1 - 0.27 * whole)), facing = front > 0 ? min(1, front * 9) * (0.22 + 0.78 * pow(front, 0.8)) : 0
            // (Gone at the picture's edge.)
            let edge = 1 - Easing.smoothstep((abs(y) - high * 0.86) / (high * 0.16))
            return (CarouselDrum.seen(angle) * (1 - whole) + facing * whole) * edge
        }

        let was = brush.context
        brush.context.translateBy(x: stage.width / 2, y: stage.height / 2)
        brush.context.rotate(by: .radians(open * 0.085 * sin(rest.since * 0.27)))
        let turns = open > 0 ? high / zoom / climb : CarouselDrum.reach, room1 = min(turns, max(CarouselDrum.reach, 60)) * radius
        /// `written`: how far a letter is there by its place along these words, from 0 to 1.
        func set(_ words: StageWordset, _ thread: Thread, at offset: Double, own: Bool, next: Bool, written: ((Double) -> Double)? = nil) {
            for (i, word) in words.words.enumerated() {
                let size = Double(thread.sizes[i]), along = offset + thread.places[i] - now
                guard abs(along) < room1 + size * 4 else { continue }
                let much = own ? 1 - goes : next ? word.waits * (1 - whole) + 0.85 * whole : whole
                guard much > 0.004 else { continue }
                let left = -Double(word.box.advance / 100) * size / 2, colour = next ? word.rest : word.sung
                let raised = own ? Double(words.lift) * size * (1 - comes) : 0
                for (k, letter) in word.type.letters.enumerated() {
                    let s = left + Double(letter.middle) * size, up = size * 0.35
                    let o = project(along, s, up, size)
                    let strength = seen(o.angle, Double(o.point.y)) * much * (written?((thread.places[i] + s) / max(1, thread.length)) ?? 1)
                    guard strength > 0.006 else { continue }
                    let d = 4.0, across = project(along, s + d, up, size).point, over = project(along, s, up + d, size).point
                    let place = StageBrush.place(letter, lift: 0.35, size: CGFloat(size), at: CGPoint(x: o.point.x, y: o.point.y - raised),
                                                 across: CGVector(dx: (across.x - o.point.x) / d, dy: (across.y - o.point.y) / d), down: CGVector(dx: (o.point.x - over.x) / d, dy: (o.point.y - over.y) / d))
                    // (The next line's first word waits where its entrance has it.)
                    let stands = next && word.stands.indices.contains(k) ? word.stands[k] : .identity
                    brush.letter(letter, stands.concatenating(place), colour, strength)
                }
            }
        }
        // Round and round as far as is seen, both ways, with the next line in its place among them.
        let rounds = echo.length, low = Int(((now - room1) / rounds).rounded(.down)), top = Int(((now + room1) / rounds).rounded(.up))
        for round in low...max(low, top) where Double(round) * rounds < joins - 1 {
            set(echoed, echo, at: Double(round) * rounds, own: round == 0 && !before.words.isEmpty, next: false)
        }
        if joins.isFinite {
            // Its place has the line before's words in it till towards the end: then it is
            // written over them along the thread, from its first word on.
            let writes = min(1, max(0, (rest.since - max(0, span - 6.5)) / min(1.8, 0.35 * span))) * 1.3
            if writes < 1.3, whole > 0 {
                let (words, thread) = Thread.filling(next.length, with: echoed, echo, gap: Double(type) * 0.34)
                set(words, thread, at: joins, own: false, next: false) { 1 - Easing.smoothstep((writes - $0) / 0.12) }
            }
            if !at.handsOn { set(after, next, at: joins, own: false, next: true) { Easing.smoothstep((writes - $0 - 0.12) / 0.15) } }
            var beyond = joins + next.length
            while beyond < now + room1 { set(echoed, echo, at: beyond, own: false, next: false); beyond += rounds }
        }
        // The readings go with their words as one steps back, and are there again as one comes near.
        let near0 = 1 - Easing.smoothstep(rest.since / 0.9), near1 = Easing.smoothstep((goes - 0.55) / 0.45)
        let round = CarouselDrum(radius: radius, size: Double(type), climb: climb, eye: eye)
        brush.context.scaleBy(x: zoom, y: zoom)
        if !read0.isEmpty, near0 > 0 {
            draw(Readings(read0, runs: before.runs, type: Double(type)), drum: round, places: own.places, now: now, side: side, twist: twist, base: base, middle: .zero, strength: near0,
                 colours: { (before.words[$0].rest, before.words[$0].sung) }, lit: { _, _ in 1 }, with: &brush)
        }
        if !read1.isEmpty, near1 > 0, !at.handsOn, joins.isFinite {
            draw(Readings(read1, runs: after.runs, type: Double(type)), drum: round, places: next.places, now: now - joins, side: side, twist: twist, base: base, middle: .zero, strength: near1,
                 colours: { (after.words[$0].rest, after.words[$0].sung) }, lit: { _, _ in 0 }, with: &brush)
        }
        brush.context = was
    }
}
