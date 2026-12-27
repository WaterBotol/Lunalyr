import SwiftUI

// Carousel: one of the stage layouts drawn by `StageLyricView`. Shared pieces
// are in StageLyricStyles.swift and StageType.swift.
//
// The song is written round a drum in one long, slowly climbing spiral. The
// drum is thrown on to each word as it is sung, goes a touch too far and
// settles, its letters leaning with the speed; sung words go round to the
// left and pass, faint and seen from behind, at the back. A verse is one
// unbroken turn: each line knows its neighbours' words (`StageCarry.Hand.words`),
// so every line on the stage works out the same turn. (The owner, 24 Dec
// 2026: first shown to them as a new Torque.) What goes with the words, and
// the break, are in CarouselRest.swift.

/// A word as its neighbours' lines need it, to turn with it.
struct CarouselWord: Equatable {
    var text: String
    var start: Double
    /// What the word's face is chosen by (`StageLyricView.box`).
    var seed: Int, id: Int

    static func make(_ runs: [StageRun], seed: Int) -> [CarouselWord] {
        runs.map { CarouselWord(text: $0.text, start: $0.start, seed: seed, id: $0.id) }
    }
}

/// The drum, in points.
struct CarouselDrum: Equatable {
    var radius: Double
    /// The type size it is built for.
    var size: Double
    /// How far the spiral climbs for each radian.
    var climb: Double
    var eye: Double

    init(radius: Double, size: Double, readings: Bool) {
        self.init(radius: radius, size: size, climb: size * 1.25 / .pi * (readings ? 1.3 : 1), eye: radius * 2.6)
    }
    /// A ring about the same axis, seen from as far.
    init(radius: Double, size: Double, climb: Double, eye: Double) { self.radius = radius; self.size = size; self.climb = climb; self.eye = eye }

    /// How strongly a letter `angle` round from the front is seen: faint at
    /// the back, and gone past most of a turn.
    static func seen(_ angle: Double) -> Double {
        let near = cos(angle), far = max(0, 1 - max(0, abs(angle) - 3.6) / 2.2)
        return (near > 0 ? 0.13 + 0.87 * pow(near, 1.3) : 0.13 * (1 + near * 0.4)) * far
    }
    /// Past this nothing is seen.
    static let reach = 5.8
}

/// One word on the drum, for `StageLetterRenderer` and `CarouselWhole`.
struct CarouselSpot: Equatable {
    var drum: CarouselDrum
    /// The word's middle along the spiral, from the front.
    var along: Double
    /// -1 when the line reads from right to left: the drum turns the other way.
    var side: Double
    /// How the letters lean with the turn, in radians over one type size.
    var twist: Double
    var raised: Double
    /// The baseline under the drum's middle, and how high a letter's middle is.
    var baseline: Double, lift: Double

    /// How far round a point `dx` right of the word's middle is.
    func angle(_ dx: Double) -> Double { side * along / drum.radius + dx / drum.radius }

    /// Where it goes, from the middle of the stage; `up` from the baseline.
    func project(_ dx: Double, up: Double) -> CGPoint {
        let a: Double = angle(dx) - side * twist * (up / drum.size - 0.35)
        let z: Double = (drum.radius + raised) * cos(a) - drum.radius
        let scale: Double = drum.eye / (drum.eye - z)
        let height: Double = side * angle(dx) * drum.climb + baseline - up
        return CGPoint(x: drum.radius * sin(a) * scale, y: height * scale)
    }

    /// Where the word itself stands: its middle, on its baseline.
    var anchor: CGPoint { project(0, up: 0) }

    /// The shape of what is at a point, as a transform of its own axes.
    func shape(_ dx: Double, up: Double) -> CGAffineTransform {
        let d = 4.0, o = project(dx, up: up), across = project(dx + d, up: up), over = project(dx, up: up + d)
        return CGAffineTransform(a: (across.x - o.x) / d, b: (across.y - o.y) / d, c: (o.x - over.x) / d, d: (o.y - over.y) / d, tx: 0, ty: 0)
    }
}

/// A word on a tile, in an action, or before macOS 15: turned as one.
struct CarouselWhole: ViewModifier {
    let spot: CarouselSpot?
    /// The baseline from the view's top.
    let baseline: CGFloat

    private struct Turn: GeometryEffect {
        let shape: CGAffineTransform, baseline: CGFloat
        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(translationX: -size.width / 2, y: -baseline).concatenating(shape)
                .concatenating(CGAffineTransform(translationX: size.width / 2, y: baseline)))
        }
    }

    func body(content: Content) -> some View {
        if let spot {
            content.modifier(Turn(shape: spot.shape(0, up: 0), baseline: baseline)).opacity(CarouselDrum.seen(spot.angle(0)))
        } else { content }
    }
}

extension StageMotion {
    /// The drum starts for a word this far ahead of it.
    static let carouselLead = 0.17
    static let carouselPace = 12.0, carouselDamping = 0.66
    /// How long a line goes on round the back after the next one has begun,
    /// and how far ahead of its first word the next comes round from the right.
    static let carouselTrail = 1.5, carouselAhead = 0.8

    /// Where the drum stands: at the first word, then thrown on to each. The
    /// throws are added up, so a quick line runs on without a stop.
    static func carouselPosition(at places: [Double], starts: [Double], time: Double) -> Double {
        guard var place = places.first else { return 0 }
        for k in places.indices.dropFirst() {
            place += (places[k] - places[k - 1]) * StageCurve.settle(time - starts[k] + carouselLead, carouselPace, damping: carouselDamping)
        }
        return place
    }

    /// When the drum turns from one line to the next.
    static func carouselHandover(_ hand: StageCarry.Hand) -> Double { hand.boundary.nextOnset - carouselLead }
}

extension StageLyricView {
    func carouselBody(runs: [StageRun], shown: [StageRun]) -> some View {
        let identity = LyricFontIdentity(settings: settings)
        let read = readingWords(runs), under = read.isEmpty && runs.contains { Self.reading(of: $0, in: readings) != nil }
        let (type, drum, room) = carouselDrum(reads: under || !read.isEmpty)
        let base = CarouselRest.baseline(reads: !read.isEmpty, under: under)
        // This line's words, with those of the lines before and after that
        // the drum may still be turning from or already turning to.
        let boxes = runs.map { box($0, face: identity) }
        let before = carry?.incoming?.words ?? [], after = carry?.outgoing?.words ?? []
        let own = boxes.map(\.advance)
        let advances: [CGFloat] = before.map { carouselAdvance($0, face: identity) } + own + after.map { carouselAdvance($0, face: identity) }
        let starts: [Double] = before.map(\.start) + runs.map(\.start) + after.map(\.start)
        let sizes: [CGFloat] = advances.map { min(type, room / max(0.1, $0 / 100)) }
        var places: [Double] = [], edge = 0.0
        for (advance, size) in zip(advances, sizes) {
            let wide = Double(advance / 100 * size)
            places.append(edge + wide / 2)
            edge += wide + Double(type) * 0.34
        }
        let first = before.count
        let mode = readWordByWord(runs)
        let stands = wordByWord(runs).stands || fromRest
        // (Where a break follows, that has the stage from then on.)
        let come = reduceMotion || stands ? 1 : carouselCome(runs), gone: Double = rests ? (time < exitStart ? 0 : 1) : Easing.smoothstep((time - exitStart) / 0.45)
        let swing = { (t: Double) -> Double in
            let alone: Double = before.isEmpty && !stands ? (1 - StageCurve.spring(t - (runs.first?.start ?? 0) + StageMotion.lead + 0.1, 9)) * 2.2 : 0
            return StageMotion.carouselPosition(at: places, starts: starts, time: t) - alone * drum.radius
        }
        let still = places.isEmpty ? 0 : places[min(places.count - 1, first + max(0, shown.count - 1))]
        let now = reduceMotion ? still : swing(time) + (after.isEmpty && !rests ? 0.35 * drum.radius * gone : 0)
        let speed = reduceMotion ? 0 : (swing(time + 0.008) - swing(time - 0.008)) / 0.016 / drum.radius
        let twist = max(-0.2, min(0.2, speed * 0.028))
        let side: Double = runs.first.map { LyricScript.isRightToLeft($0.text) } == true ? -1 : 1
        let near = runs.indices.filter { abs(places[first + $0] - now) / drum.radius < CarouselDrum.reach + 0.8 }
        let middle = CGPoint(x: stageSize.width / 2, y: stageSize.height / 2)
        return StagePins(pins: near.flatMap { _ in [StagePins.Pin(x: middle.x, y: middle.y), StagePins.Pin(x: middle.x, y: middle.y)] }) {
            ForEach(near, id: \.self) { index in
                let run = runs[index], size = sizes[first + index], letters = drawsLetters(run)
                let shown = shownOverReading(index, of: runs, mode: mode, waiting: ink.mode == .sungSweep ? 0.6 : 0.42, size: size), waiting = shown.waiting
                let spot = CarouselSpot(drum: drum, along: places[first + index] - now, side: side, twist: twist,
                                        raised: reduceMotion ? 0 : drum.radius * 0.08 * StageCurve.hold(run, at: time),
                                        baseline: Double(size) * base, lift: Double(size) * 0.35)
                let below = carouselUnder(spot, size: size), depth = cos(spot.angle(0))
                stageWord(run, of: runs.count, size: size, waiting: waiting, letters: letters ? .turn(spot) : nil)
                    .wordAction(accent(run), start: run.start, end: run.end, time: time, size: size, glow: sample(run, of: runs.count).glow)
                    .environment(\.lyricActionOnCard, tiled(run))
                    .stageEntrance(shown)
                    .modifier(CarouselWhole(spot: letters ? nil : spot, baseline: boxes[index].ascent / 100 * size))
                    .lyricShadow(0.3, radius: 8, y: 3)
                    .offset(x: spot.anchor.x, y: spot.anchor.y)
                    .zIndex(depth)
                ZStack {
                    Color.clear.frame(width: 1, height: 1)
                    let alone = LivelyGlyphHook.lettersCanMove && !reduceMotion
                    stageReading(run, of: runs.count, size: size, maxWidth: max(size, boxes[index].advance / 100 * size),
                                 waiting: waiting, letters: alone ? .turn(below) : nil)
                        .modifier(CarouselWhole(spot: alone ? nil : below, baseline: size * 0.34))
                }
                .opacity(shown.opacity * shown.reading)
                .offset(x: below.anchor.x, y: below.anchor.y)
                .zIndex(depth)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .background { carouselAnswers(runs, drum: drum, base: base) }
        .overlay { carouselReadings(runs, read, drum: drum, places: Array(places[first..<(first + runs.count)]), now: now, side: side, twist: twist, base: base) }
        .opacity(come * (1 - gone))
    }

    /// The type size, the drum, and the widest a word may be on it.
    func carouselDrum(reads: Bool) -> (type: CGFloat, drum: CarouselDrum, room: CGFloat) {
        let type: CGFloat = min(unit * 2.9, stageSize.height * 0.225, stageSize.width * 0.14)
        let drum = CarouselDrum(radius: min(Double(stageSize.width) * 0.4, Double(type) * 4.2), size: Double(type), readings: reads)
        return (type, drum, CGFloat(drum.radius) * 1.6)
    }

    /// The line coming on: round from the right ahead of its first word, or
    /// with the drum's first swing.
    private func carouselCome(_ runs: [StageRun]) -> Double {
        if let hand = carry?.incoming, let on = StageCarry.comesOn(carry, composition: .carousel), !hand.words.isEmpty {
            return Easing.smoothstep((time - on) / 0.4)
        }
        return Easing.smoothstep((time - (runs.first?.start ?? 0) + StageMotion.lead + 0.1) / 0.2)
    }

    private func carouselAdvance(_ word: CarouselWord, face: LyricFontIdentity) -> CGFloat {
        let there = StageLyricView.setsAlternate(word.id, seed: word.seed, settings: settings)
        return StageType.box(word.text, symbol: nil, face: face, settings: settings, mood: mood,
                             seed: UInt64(abs(word.seed &+ word.id)), alternate: there).advance
    }

    /// The same place on the drum for the reading under the word.
    private func carouselUnder(_ spot: CarouselSpot, size: CGFloat) -> CarouselSpot {
        var below = spot
        below.baseline += Double(Self.stageReadingSlot(size) + size * 0.12)
        below.lift = Double(size) * 0.1
        return below
    }
}
