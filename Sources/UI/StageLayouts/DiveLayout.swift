import CoreText
import SwiftUI
import simd

/// Dive: a camera flying close over still type. The line is set as one packed
/// page of enormous words; the camera goes to each as it is sung, rolling with
/// one that stands on end, draws back to show the page, then dives through the
/// eye of a letter, where the next line's page is.
///
/// Only the camera moves. It is one camera to both lines of a hand-over: the
/// next page lies inside the eye at a fixed place and scale (`Dive`), so what
/// either line sees of the dive is the same flight in its own page's points.
///
/// What goes with the words is on the page too. A word's reading is packed
/// into the word's own place, as wide as it, and lies nearer than the page: as
/// the camera comes down to its word it comes up, and in flight it passes the
/// quicker. A voice behind the lead stands on end along the side of the page, and
/// where the lead leaves it the time the camera rolls over to it. In a break it
/// flies on (`rest`).
enum DiveLayout: PosterLayout {
    static let timing = LyricComposition.dive.posterTiming!
    static let restShare = 0.088
    nonisolated static let sets: PosterSets = .all

    /// Where it looks: a point of the page (points, from the page's middle) in
    /// the middle of the stage, how close, and how far it is rolled.
    struct Camera: Equatable {
        var at: PosterPoint, zoom: Double, roll: Double
        /// The whole page, as it is fitted to its room.
        static let whole = Camera(at: .zero, zoom: 1, roll: 0)
    }

    struct Plan {
        struct Spot {
            var word: PosterLine.Word, type: PosterType
            /// Its letters, in ems, with their own curves: a letter dived
            /// through is drawn many times the size of the screen.
            var path: Path
            /// On the page: its ink's middle, its size (points to an em), its
            /// turn, and what it covers there.
            var at: PosterPoint, size: Double, turn: Double, half: PosterPoint
            /// The rest of the camera it is seen in.
            var stop = 0
            var ink: PosterPoint { PosterPoint(type.box.midX, type.box.midY) }
            /// Its reading, in ems of its own, and where that lies on the word's: its pen, and the size of its em there.
            var under: (type: PosterType, path: Path, at: PosterPoint, size: Double)? = nil
            /// Of a voice behind the lead: which answer.
            var answer: Int? = nil
        }
        /// A rest of the camera: at a word, or where they come fast at a few.
        struct Stop { var from: Double, speed: Double, view: Camera, answers = false }
        var line: PosterLine, room: PosterRoom
        var spots: [Spot], stops: [Stop], size: PosterPoint
        /// The way through: a point of the page, and the scale at which a
        /// whole screen fits into the opening there.
        var eye: (at: PosterPoint, scale: Double)
        /// The voices behind the lead: their words on the page, and each as a line of its own, for its colours.
        var replies: [Spot] = [], answers: [PosterLine] = []
        /// More ways through, the roomiest first, for a break; and the letters
        /// of its words, of their readings and of the answers one by one, in
        /// ems: there each lies at a height of its own.
        @MainActor var eyes: [(at: PosterPoint, scale: Double, rim: [PosterPoint])] { looks { PosterFace.with(room) { DivePage.eyes(DiveLayout.read(spots), square: square, screen: PosterPoint(room.screen.width, room.screen.height)) } } }
        @MainActor var letters: (words: [[Path]], unders: [[Path]], replies: [[Path]]) { parts { PosterFace.with(room) { DiveLayout.parts(self) } } }
        private let looks = Later<[(at: PosterPoint, scale: Double, rim: [PosterPoint])]>(), parts = Later<(words: [[Path]], unders: [[Path]], replies: [[Path]])>()
        var square: Bool { line.words.contains { LyricRuns.writtenWithoutSpaces($0.text) || LyricScript.keepsSyllables($0.text) } }
        /// When the last of them is over.
        var answered: Double { replies.map(\.word.end).max() ?? -.infinity }
    }

    // MARK: The page

    /// Words nearer together than this are looked at together.
    nonisolated static let dwell = 0.355
    /// Between two rows, of the page's width.
    nonisolated static let gap = 0.016

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let face = PosterFace.named("AvenirNext-Heavy")
        let texts = line.words.map { PosterFace.cased($0.text) }
        var types = texts.map { PosterType.set($0, face, tracking: -0.03, curve: 7) }
        let square = texts.contains { LyricRuns.writtenWithoutSpaces($0) || LyricScript.keepsSyllables($0) }
        // Characters of a square script keep one size along a row; other
        // words are fitted by their own ink, which is what packs the page.
        let low = types.map(\.box.minY).min() ?? -0.8, high = types.map(\.box.maxY).max() ?? 0.1
        for i in types.indices {
            var box = types[i].box
            if square { box = CGRect(x: box.minX, y: low, width: box.width, height: high - low) }
            if box.height < 0.34 { box = box.insetBy(dx: 0, dy: (box.height - 0.34) / 2) }
            if box.width < 0.16 { box = box.insetBy(dx: (box.width - 0.16) / 2, dy: 0) }
            types[i].box = box
        }
        // A reading takes the foot of its word's place: as wide as the word, and there no taller than it should be beside it.
        let unders = line.words.indices.map { i -> (type: PosterType, path: Path, at: PosterPoint, size: Double)? in
            guard let text = line.words[i].reading.map(PosterFace.cased) else { return nil }
            let type = PosterType.set(text, face, tracking: -0.01, curve: 7), box = types[i].box, wide: Double = 0.90 * box.width / type.box.width, size: Double = min(square ? 0.47 : 0.44, wide)
            let x: Double = box.minX - type.box.minX * size, y: Double = box.maxY + 0.09 - type.box.minY * size
            return (type: type, path: curves(text, face, tracking: -0.01), at: PosterPoint(x, y), size: size)
        }
        let deep: [Double] = types.indices.map { i -> Double in
            guard let under = unders[i] else { return 0 }
            let foot: Double = under.at.y + under.type.box.maxY * under.size
            return foot - types[i].box.maxY
        }
        let deepest = deep.max() ?? 0
        for i in types.indices { types[i].box.size.height += square ? deepest : deep[i] }
        let shape = types.map { Double($0.box.width / $0.box.height) }, groups = groups(line)
        // A chorus from side to side of the stage; never past it, as a line
        // of one word is sung at rest there.
        let frame = CGSize(width: line.loud ? room.stage.width * room.share : room.block.width, height: room.block.height)
        // What answers stands beside the words, so these have a little less.
        let (voices, aside) = voices(line, frame)
        var stands = [Bool](repeating: false, count: texts.count)
        if line.timed, !square, !line.rightToLeft, voices.isEmpty, !line.reads {
            for i in texts.indices.dropFirst().dropLast() {
                stands[i] = texts[i].filter(\.isLetter).count > 2 && shape[i] > 1.3 && types[i].letters.allSatisfy { $0.picture == nil }
                    && groups[i - 1] != groups[i] && groups[i] != groups[i + 1]
            }
        }
        let page = DivePage.pack(shape: shape, groups: groups, stands: stands, loud: line.loud, target: frame.height / (frame.width - aside), across: square ? 0.05 : 0.25, down: square ? gap * 1.5 : gap)
        let fit = min(frame.width - aside, frame.height / page.height)
        var spots: [Plan.Spot] = []
        for (i, cell) in page.cells.enumerated() {
            let half = PosterPoint(cell.width, cell.height) * (fit / 2)
            var at = PosterPoint(cell.midX - 0.5, cell.midY - page.height / 2) * fit
            if line.rightToLeft { at.x = -at.x }
            let turned = page.standing.contains(i), size = Double(turned ? cell.width : cell.height) * fit / Double(types[i].box.height)
            spots.append(.init(word: line.words[i], type: types[i], path: curves(texts[i], face, tracking: -0.03), at: at,
                               size: size, turn: turned ? -.pi / 2 : 0, half: half, under: unders[i]))
        }
        let (replies, moved) = stand(voices, beside: spots, line, PosterPoint(1, page.height) * fit, aside: aside)
        for i in spots.indices { spots[i].at.x += moved }

        // Where the camera rests, and how soon it sets out for there.
        let widest = room.stage.width * room.share * 0.98, tallest = room.stage.height * room.share * 0.8
        var stops: [Plan.Stop] = []
        for group in 0...(groups.last ?? 0) {
            let words = spots.indices.filter { groups[$0] == group }
            guard let first = words.first else { continue }
            for i in words { spots[i].stop = stops.count }
            var from = PosterPoint(repeating: .infinity), to = PosterPoint(repeating: -.infinity)
            for i in words { from = simd_min(from, spots[i].at - spots[i].half); to = simd_max(to, spots[i].at + spots[i].half) }
            let turn = spots[first].turn, size = turn == 0 ? to - from : PosterPoint(to.y - from.y, to.x - from.x)
            let since = first > 0 ? line.words[first].start - line.words[first - 1].start : 1
            let lead = min(0.18, max(0.06, since * 0.45))
            stops.append(.init(from: line.words[first].start - lead, speed: max(2.9, 5 / (2 * .pi * (lead + 0.08))), view: Camera(at: (from + to) / 2, zoom: min(widest / size.x, tallest / size.y), roll: -turn)))
        }
        // All in one look: that is the page.
        if stops.count == 1 { stops[0].view = .whole }
        answered(&spots, replies, &stops, line, widest: widest, tallest: tallest)
        // (A reading has eyes as well: characters seldom do.)
        let eye = DivePage.eye(line.reads ? read(spots) : spots, square: square, screen: PosterPoint(room.screen.width, room.screen.height))
        return Plan(line: line, room: room, spots: spots, stops: stops, size: PosterPoint(1, page.height) * fit + PosterPoint(2 * abs(moved), 0), eye: eye,
                    replies: replies, answers: line.answers.map { answer in var own = line; own.words = answer.words; own.answers = []; own.timed = true; own.seed = line.seed &+ answer.after + 2; return own })
    }

    // MARK: Voices behind the lead

    /// An answer as it is set, in ems: its words one after the other, a long one in two lines or three.
    @MainActor private struct Voice {
        var answer: PosterLine.Answer, types: [PosterType]
        /// Each word's line, and its pen on that; how long the longest is.
        var lines: [Int], pens: [Double], length = 0.0, count = 1
        /// From a baseline up, and down; and from one to the next.
        var up: Double, down: Double, pitch: Double
        var deep: Double { up + down + pitch * Double(count - 1) }

        init(_ answer: PosterLine.Answer, lines count: Int) {
            self.answer = answer
            let face = PosterFace.named("AvenirNext-DemiBold")
            types = answer.words.map { PosterType.set(PosterFace.cased($0.text), face, tracking: -0.01, curve: 7) }
            lines = types.map { _ in 0 }; pens = types.map { _ in 0 }
            up = max(0.3, -(types.map(\.box.minY).min() ?? -0.7)); down = max(0, types.map(\.box.maxY).max() ?? 0); pitch = up + down + 0.10
            for (line, words) in PosterRows.share(types.map { $0.box.width + 0.30 }, count).enumerated() {
                var x = 0.0
                for i in words { lines[i] = line; pens[i] = x - types[i].box.minX; x += types[i].box.width + 0.30 }
                length = max(length, x - 0.30); self.count = line + 1
            }
        }
        func path(_ i: Int) -> Path { DiveLayout.curves(PosterFace.cased(answer.words[i].text), PosterFace.named("AvenirNext-DemiBold"), tracking: -0.01) }
    }

    /// From one answer to the next, in ems: well more than between two words, or they are read as one.
    private static let apart = 0.85

    /// A line's answers for a page in `frame`, one below another from its head
    /// to its foot, in as many lines as make them largest; and how much of the frame's width they have.
    private static func voices(_ line: PosterLine, _ frame: CGSize) -> (all: [Voice], aside: Double) {
        guard !line.answers.isEmpty else { return ([], 0) }
        var best: (all: [Voice], size: Double) = ([], 0)
        for count in 1...3 {
            let all = line.answers.map { answer in Voice(answer, lines: min(count, (answer.words.count + 1) / 2)) }
            let size = min(frame.height / (all.reduce(0) { $0 + $1.length + apart } - apart), 0.23 * frame.width / (all.map(\.deep).max() ?? 1))
            if size > best.size * 1.12 { best = (all, size) }
        }
        return (best.all, best.size * (best.all.map(\.deep).max() ?? 1) + 0.03 * frame.width)
    }

    /// The answers on end down the page's far side, each from the row it is an
    /// answer to; and how far the words move over for them.
    private static func stand(_ voices: [Voice], beside spots: [Plan.Spot], _ line: PosterLine, _ page: PosterPoint, aside: Double) -> (replies: [Plan.Spot], moved: Double) {
        guard !voices.isEmpty, !spots.isEmpty else { return ([], 0) }
        let on = line.rightToLeft ? -1.0 : 1, gap = 0.03 * page.x
        // From the head of its word's row to the next one's; what is too long for that goes on, and pushes that down.
        var heads = voices.map { voice in voice.answer.after < 0 ? -page.y / 2 : spots[min(spots.count - 1, voice.answer.after)].at.y - spots[min(spots.count - 1, voice.answer.after)].half.y }
        let tall = voices.map(\.deep).max() ?? 1, long = voices.reduce(0) { $0 + $1.length + apart } - apart
        var size = min((aside - 0.03 * page.x) / tall, page.y / long), at = size * 1.6
        // As large as they can stand each at its own row.
        while at > size {
            var foot = -Double.infinity, fits = true
            for (i, voice) in voices.enumerated() { let head = max(heads[i], foot); foot = head + (voice.length + apart) * at; if foot - apart * at > page.y / 2 + 0.5 { fits = false } }
            if fits, at * tall <= aside * 1.3 { break }
            at *= 0.96
        }
        size = max(size, at)
        var foot = page.y / 2
        for i in voices.indices.reversed() { heads[i] = min(heads[i], foot - voices[i].length * size); foot = heads[i] - apart * size }
        let moved = -on * (gap + tall * size) / 2, left = on * (page.x / 2 + gap) + moved
        var replies: [Plan.Spot] = []
        for (i, voice) in voices.enumerated() {
            for (k, type) in voice.types.enumerated() {
                // Turned to the right (its feet to the page), read downwards; on the other side of a page read from the right, up.
                let along = voice.pens[k] + type.box.midX, up = voice.pitch * Double(voice.count - 1 - voice.lines[k]) - type.box.midY
                let y = on > 0 ? heads[i] + along * size : heads[i] + (voice.length - along) * size
                replies.append(.init(word: voice.answer.words[k], type: type, path: voice.path(k), at: PosterPoint(left + on * (voice.down + up) * size, y),
                                     size: size, turn: on * .pi / 2, half: PosterPoint(type.box.height, type.box.width) * (size / 2), answer: i))
            }
        }
        return (replies, moved)
    }

    /// The camera and the answers: while the lead sings on, its rest takes in both; where it leaves the time, the camera turns to them.
    private static func answered(_ spots: inout [Plan.Spot], _ replies: [Plan.Spot], _ stops: inout [Plan.Stop], _ line: PosterLine, widest: Double, tallest: Double) {
        guard line.timed, let last = replies.compactMap(\.answer).max() else { return }
        func frame(_ spots: [Plan.Spot]) -> (low: PosterPoint, high: PosterPoint) {
            (spots.reduce(PosterPoint(repeating: .infinity)) { simd_min($0, $1.at - $1.half) }, spots.reduce(PosterPoint(repeating: -.infinity)) { simd_max($0, $1.at + $1.half) })
        }
        for answer in 0...last {
            let voice = replies.filter { $0.answer == answer }, own = frame(voice)
            guard let first = voice.first?.word.start, let end = voice.map(\.word.end).max() else { continue }
            let since = line.words.last { $0.start <= first + 0.02 }, until = line.words.first { $0.start > first + 0.02 }.map { $0.start - 0.18 } ?? .infinity
            // (The word before it has been read by then.)
            let from = max(first - 0.12, since.map { $0.start + max(0.26, min(0.5, $0.length * 0.46)) } ?? -.infinity)
            if min(until, end) - from > (until.isFinite ? 0.8 : 0.5) {
                let size = own.high - own.low, stop = Plan.Stop(from: from, speed: 2.4, view: Camera(at: (own.low + own.high) / 2, zoom: min(widest * 0.86 / size.y, tallest * 0.6 / size.x), roll: -(voice.first?.turn ?? 0)), answers: true)
                let place = stops.firstIndex { $0.from > from } ?? stops.count
                // (A rest already on its way there gives way to it.)
                stops.insert(stop, at: place)
                for i in spots.indices where spots[i].stop >= place { spots[i].stop += 1 }
            }
            for s in stops.indices where !stops[s].answers {
                let words = spots.filter { $0.stop == s && $0.answer == nil }, next = s + 1 < stops.count ? stops[s + 1].from : .infinity
                guard !words.isEmpty, stops[s].from < end - 0.1, next > first + 0.1, words[0].turn == 0 else { continue }
                let both = frame(words + voice), size = both.high - both.low
                stops[s].view = Camera(at: (both.low + both.high) / 2, zoom: min(widest / size.x, tallest * 1.1 / size.y), roll: 0)
            }
        }
    }

    /// Which words are looked at together: each by itself at a singing pace;
    /// so many as last a moment where they come fast. One number a word.
    nonisolated static func groups(_ line: PosterLine) -> [Int] {
        var group = 0, since = line.start
        return line.words.indices.map { i in
            if i > 0, line.timed, line.words[i].start - since >= line.real(dwell) { group += 1; since = line.words[i].start }
            return group
        }
    }

    /// The words of a page and their readings, each a word of its own.
    static func read(_ spots: [Plan.Spot]) -> [Plan.Spot] { spots.flatMap { spot in [spot] + (read(spot).map { [$0] } ?? []) } }

    static func parts(_ plan: Plan) -> (words: [[Path]], unders: [[Path]], replies: [[Path]]) {
        let face = PosterFace.named("AvenirNext-Heavy"), light = PosterFace.named("AvenirNext-DemiBold")
        return (plan.spots.map { letters(PosterFace.cased($0.word.text), face, tracking: -0.03) }, plan.spots.map { $0.word.reading.map { letters(PosterFace.cased($0), face, tracking: -0.01) } ?? [] }, plan.replies.map { letters(PosterFace.cased($0.word.text), light, tracking: -0.01) })
    }

    private static func read(_ spot: Plan.Spot) -> Plan.Spot? {
        guard let under = spot.under, spot.turn == 0 else { return nil }
        let box = under.type.box, middle = PosterPoint(box.midX, box.midY) * under.size + under.at
        return .init(word: spot.word, type: under.type, path: under.path, at: spot.at + (middle - spot.ink) * spot.size, size: spot.size * under.size, turn: 0, half: PosterPoint(box.width, box.height) * (spot.size * under.size / 2))
    }

    /// The outline of `text` as `PosterType.set` sets it, its curves kept.
    static func curves(_ text: String, _ face: CTFont, tracking: Double) -> Path { letters(text, face, tracking: tracking).reduce(into: Path()) { $0.addPath($1) } }

    /// The same letter by letter; what is written joined, as one.
    static func letters(_ text: String, _ face: CTFont, tracking: Double) -> [Path] {
        let text = PosterFace.spelled(text, face)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .init(kCTFontAttributeName as String): PosterFace.covering(text, face), .init(kCTKernAttributeName as String): tracking * 1000]))
        var letters: [Path] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont, count = CTRunGetGlyphCount(run)
            guard !CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places)
            for i in 0..<count {
                if let glyph = CTFontCreatePathForGlyph(font, glyphs[i], nil) { letters.append(Path(glyph).applying(CGAffineTransform(a: 0.001, b: 0, c: 0, d: -0.001, tx: places[i].x / 1000, ty: 0))) }
            }
        }
        return LyricScript.isRightToLeft(text) ? [letters.reduce(into: Path()) { $0.addPath($1) }] : letters
    }

    // MARK: The flight

    /// 0 to 1 on the way from one rest to another: `hz` and damping as
    /// `PosterStage.spring` has them, of any moment.
    nonisolated static func spring(_ t: Double, _ hz: Double, _ damping: Double) -> Double { StageCurve.settle(t, 2 * .pi * hz, damping: damping) }

    /// `u` of the way from one view to another. As close again takes as long
    /// at any height, and the way across goes with it, so what it is going to
    /// keeps its bearing; across the page it rises on the way, the more the
    /// further it goes (`span`: a screen's width).
    nonisolated static func fly(_ a: Camera, _ b: Camera, _ u: Double, span: Double) -> Camera {
        if u <= 0 { return a }
        let near = log(b.zoom / a.zoom), along = abs(near) < 1e-4 ? u : (1 - exp(-near * u)) / (1 - exp(-near))
        let part = min(1, max(0, u)), far = simd_distance(a.at, b.at) * (a.zoom * b.zoom).squareRoot() / span
        let hop = 4 * min(0.38, 0.06 + 0.14 * far) * part * (1 - part) * (1 - Easing.smoothstep((abs(near) - 0.4) / 0.9))
        return Camera(at: a.at + (b.at - a.at) * along, zoom: a.zoom * exp(near * u) * (1 - hop), roll: a.roll + (b.roll - a.roll) * u)
    }

    /// When it draws back from the last word to show the page: once that has
    /// been read, and only if the page can be read as well before `leaving`.
    nonisolated static func drawsBack(_ page: Plan, before leaving: Double, last: Bool = false) -> Double? {
        // (Not while another voice still answers.)
        let back = max(PosterWhole.read(page.line), min(page.answered - 0.05, leaving))
        return page.stops.count > 1 && PosterWhole.fits(page.line, from: back, move: 0.40, leaves: leaving, last: last, needed: true) ? back : nil
    }
    /// How far back it is.
    nonisolated static func shown(_ page: Plan, leaving: Double, last: Bool = false, at t: Double) -> Double {
        guard let back = drawsBack(page, before: leaving, last: last) else { return 0 }
        return spring(t - back, 1.8, 0.95)
    }

    /// Over one page by itself, from its first word to `leaving`.
    nonisolated static func over(_ page: Plan, leaving: Double, last: Bool = false, at t: Double) -> Camera {
        var camera = page.stops.first?.view ?? .whole
        guard page.line.timed else { return camera }
        for stop in page.stops.dropFirst() { camera = fly(camera, stop.view, spring(t - stop.from, stop.speed, 0.93), span: page.room.screen.width) }
        return fly(camera, .whole, shown(page, leaving: leaving, last: last, at: t), span: page.room.screen.width)
    }

    /// The dive into `page` from the page before it.
    struct Dive {
        var comes: Double, start: Double
        /// Where the page lies on the one before: its middle, and its scale.
        var at: PosterPoint, scale: Double
        /// 1 where there is no time to go through a letter: the next page then
        /// comes up from close behind, the one before going as it does.
        var short: Double
        var time: Double { max(0.14, start - comes + 0.08) }

        init(from before: Plan, to page: Plan, comes: Double) {
            self.comes = comes; start = page.line.start
            at = before.eye.at
            short = 1 - Easing.smoothstep((max(0.14, page.line.start - comes + 0.08) - 0.24) / 0.22)
            scale = exp(log(before.eye.scale) * (1 - short) + log(0.45) * short)
        }

        /// 0 to 1. Its first word is there as it is sung, and the way in is
        /// quite over a moment later: whatever comes next starts from this
        /// page alone.
        func way(_ t: Double) -> Double { 1 - (1 - spring(t - comes, 6.2 / (2 * .pi * time), 0.98)) * (1 - Easing.smoothstep((t - start + 0.04) / 0.20)) }
        /// How much is left of the page before: it has gone past the screen's
        /// edges by then, or nearly.
        func passing(_ t: Double) -> Double {
            let through = 1 - Easing.smoothstep((t - start + 0.14) / 0.12), close = 1 - Easing.smoothstep((t - comes) / (time * 0.5))
            return through + (close - through) * short
        }
        func coming(_ t: Double) -> Double { 1 - short * (1 - Easing.smoothstep((t - comes - time * 0.15) / (time * 0.45))) }
        /// A camera over this page as one over the page before, and back.
        func outer(_ c: Camera) -> Camera { Camera(at: c.at * scale + at, zoom: c.zoom / scale, roll: c.roll) }
        func inner(_ c: Camera) -> Camera { Camera(at: (c.at - at) / scale, zoom: c.zoom * scale, roll: c.roll) }
    }

    /// One line's flight, with its neighbours': everything a moment is worked
    /// out from.
    struct Flight {
        var here: Plan
        var before: Plan?, after: Plan?
        var into: Dive?, away: Dive?
        var leaving: Double, still: Bool
        /// Nothing takes over from it.
        var ends: Bool

        init(_ here: Plan, before: Plan? = nil, after: Plan? = nil, comes: Double? = nil, goes: Double? = nil, exit: Double = .infinity, still: Bool = false) {
            self.here = here; self.before = before; self.after = after; self.still = still
            if let before, let comes { into = Dive(from: before, to: here, comes: comes) }
            if let after, let goes { away = Dive(from: here, to: after, comes: goes) }
            leaving = goes ?? exit; ends = goes == nil
        }

        private static func arriving(_ page: Plan, from before: Plan, by dive: Dive, leaving: Double, last: Bool = false, at t: Double) -> Camera {
            let own = over(page, leaving: leaving, last: last, at: t), way = dive.way(t)
            return way >= 1 ? own : fly(dive.inner(over(before, leaving: dive.comes, at: t)), own, way, span: page.room.screen.width)
        }

        /// The camera over this line's page.
        func camera(at t: Double) -> Camera {
            // Reduce Motion: the page stands, its words light up on it.
            if still { return .whole }
            if let after, let away, t >= away.comes { return away.outer(Self.arriving(after, from: here, by: away, leaving: .infinity, at: t)) }
            if let before, let into { return Self.arriving(here, from: before, by: into, leaving: leaving, last: ends, at: t) }
            // By itself: on in from where a break has let it fall to, settling on the first word, and off when it goes.
            var camera = over(here, leaving: leaving, last: ends, at: t)
            camera.zoom *= 1 - 0.32 * (1 - spring(t - here.line.start + 0.10, 2.4, 1 - 1e-6))
            return camera
        }

        /// How much of the page is there: words apart from this are the pen's.
        func presence(at t: Double) -> Double {
            if still { return (into.map { t >= $0.comes } ?? true) && (away.map { t < $0.comes } ?? true) ? 1 : 0 }
            let on = into.map { $0.coming(t) } ?? Easing.smoothstep((t - here.line.start + 0.05) / 0.10)
            return on * (away.map { t < $0.comes ? 1 : $0.passing(t) } ?? 1)
        }

        /// How far a word that has been sung is left behind: it steps back
        /// beside the one being sung, until the whole page is shown.
        func passed(_ index: Int, at t: Double) -> Double {
            let stop = here.spots[index].stop
            guard !still, here.line.timed, stop + 1 < here.stops.count else { return 0 }
            let next = here.stops[stop + 1]
            return min(1, max(0, spring(t - next.from, next.speed, 0.99))) * (1 - min(1, max(0, shown(here, leaving: leaving, at: t))))
        }

        /// The same of a voice behind the lead, once it is over.
        func passed(_ reply: Plan.Spot, at t: Double) -> Double {
            guard !still, let end = here.replies.last(where: { $0.answer == reply.answer })?.word.end else { return 0 }
            return Easing.smoothstep((t - end - 0.1) / 0.3) * (1 - min(1, max(0, shown(here, leaving: leaving, last: ends, at: t))))
        }

        /// A word as it lies on the stage at a moment.
        struct Pose {
            var at: PosterPoint, size: Double, turn: Double, passed: Double, opacity: Double, place: CGAffineTransform, frame: CGRect
            /// A point of its type, on the stage.
            func map(_ p: PosterPoint) -> PosterPoint { let q = CGPoint(x: p.x, y: p.y).applying(place); return PosterPoint(q.x, q.y) }
        }

        func pose(of index: Int, at t: Double) -> Pose { pose(of: index, at: t, lens: lens(at: t), presence: presence(at: t)) }

        /// The camera, and how it leans into the way it is going.
        struct Lens { var camera: Camera, lean: PosterPoint }
        func lens(at t: Double) -> Lens {
            let now = camera(at: t)
            guard !still else { return Lens(camera: now, lean: .zero) }
            let was = camera(at: t - 0.012), screen = here.room.screen.width
            let speed = turned((now.at - was.at) * now.zoom, now.roll) / (0.012 * screen)
            let lean = simd_clamp(speed / 40, PosterPoint(-0.18, -0.14), PosterPoint(0.18, 0.14))
            return Lens(camera: now, lean: lean / (screen * 0.52))
        }

        func pose(of index: Int, at t: Double, lens: Lens, presence: Double) -> Pose { pose(of: here.spots[index], at: t, lens: lens, passed: passed(index, at: t), presence: presence) }
        func pose(of spot: Plan.Spot, at t: Double, lens: Lens, passed: Double, presence: Double) -> Pose {
            let camera = lens.camera, zoom = camera.zoom, roll = camera.roll
            // The lean is taken at the point of the word nearest the middle
            // of the view, so each keeps a plain transform.
            let nearest = simd_clamp(camera.at, spot.at - spot.half, spot.at + spot.half)
            let q = turned((nearest - camera.at) * zoom, roll), w = max(0.3, 1 + simd_dot(q, lens.lean))
            let whole = spot.size * zoom, turn = roll + spot.turn, c = cos(turn) * whole, s = sin(turn) * whole
            func lent(_ d: PosterPoint) -> PosterPoint { (d - q * (simd_dot(d, lens.lean) / w)) / w }
            let x = lent(PosterPoint(c, s)), y = lent(PosterPoint(-s, c)), middle = q / w + lent(turned((spot.at - nearest) * zoom, roll)) + here.room.middle
            let to = middle - x * spot.ink.x - y * spot.ink.y
            let place = CGAffineTransform(a: x.x, b: x.y, c: y.x, d: y.y, tx: to.x, ty: to.y)
            return Pose(at: middle, size: whole, turn: turn, passed: passed, opacity: presence * (1 - (spot.answer == nil ? 0.38 : 0.66) * passed), place: place, frame: spot.type.box.applying(place))
        }

        /// A word's reading as it lies on the stage: a word of its own, in its word's place and colour, and nearer the closer the camera is.
        func under(_ index: Int, at t: Double, lens: Lens, presence: Double) -> (spot: Plan.Spot, pose: Pose)? {
            var spot = here.spots[index], pose = pose(of: index, at: t, lens: lens, presence: presence)
            guard let under = spot.under else { return nil }
            spot.type = under.type; spot.path = under.path
            // (Not once the camera has gone down past it, through a letter of it perhaps.)
            let deep = log(max(1, lens.camera.zoom)), near = 1 + 0.13 * Easing.smoothstep(deep / 0.8) * (1 - Easing.smoothstep((deep - 1.2) / 0.9))
            // (From where it begins under its word; and off with that, the further from the middle of the view.)
            let place = CGAffineTransform(a: under.size, b: 0, c: 0, d: under.size, tx: under.at.x, ty: under.at.y).concatenating(pose.place)
            let from = CGPoint(x: under.type.box.minX, y: under.type.box.minY).applying(place), away = (pose.at - here.room.middle) * (near - 1)
            pose.place = DiveLayout.nearer(place, by: near, PosterPoint(from.x, from.y)).concatenating(CGAffineTransform(translationX: away.x, y: away.y))
            pose.size *= under.size * near; pose.frame = under.type.box.applying(pose.place)
            return (spot, pose)
        }
    }

    /// `place` nearer the camera, which has `middle` before it: larger, and further from there.
    nonisolated static func nearer(_ place: CGAffineTransform, by f: Double, _ middle: PosterPoint) -> CGAffineTransform {
        place.concatenating(CGAffineTransform(a: f, b: 0, c: 0, d: f, tx: middle.x * (1 - f), ty: middle.y * (1 - f)))
    }

    nonisolated static func turned(_ p: PosterPoint, _ a: Double) -> PosterPoint { a == 0 ? p : PosterPoint(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a)) }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        let flight = Flight(here, before: before, after: after, comes: stage.comes, goes: stage.goes, exit: stage.exitStart, still: stage.reduceMotion)
        let time = stage.time, presence = flight.presence(at: time) * stage.fades
        guard presence > 0.004 else { return }
        let lens = flight.lens(at: time), screen = here.room.screen
        // Into the dive the letter gone through is let fill the screen.
        let diving = flight.away.map { time < $0.comes ? 0 : Easing.smoothstep((time - $0.comes) / 0.06) } ?? 0
        let seen = here.spots.indices.map { ($0, flight.pose(of: $0, at: time, lens: lens, presence: presence)) }.filter { $0.1.opacity > 0.004 && $0.1.frame.intersects(screen) }
        // Tiles first: one never lies on its neighbour's letters.
        if pen.tiles { for (index, pose) in seen { pen.fill(pen.tile(here.spots[index].type, pose.map), .color(pen.ink.tileColour), opacity(pose, here.room, diving) * tile(here.spots[index].word, pose, diving, pen)) } }
        for (index, pose) in seen { paint(here.spots[index], pose, room: here.room, diving: diving, with: &pen) }
        guard here.line.reads || !here.replies.isEmpty else { return }
        for index in here.spots.indices where here.spots[index].under != nil {
            guard let lies = flight.under(index, at: time, lens: lens, presence: presence), lies.pose.opacity > 0.004, lies.pose.frame.intersects(screen) else { continue }
            paint(lies.spot, lies.pose, room: here.room, diving: diving, with: &pen)
        }
        for index in here.replies.indices {
            let spot = here.replies[index], pose = flight.pose(of: spot, at: time, lens: lens, passed: flight.passed(spot, at: time), presence: presence)
            guard pose.opacity > 0.004, pose.frame.intersects(screen), let line = spot.answer.map({ here.answers[$0] }) else { continue }
            var own = voice(pen, line, spot.word, since: here.line, still: stage.reduceMotion)
            paint(spot, pose, room: here.room, diving: diving, with: &own)
        }
    }

    /// The pen for a word of an answer: its line's colours, and no tile, which is the lead's.
    /// (With Reduce Motion the time stands at the lead's newest word: the answer to it is lit with it.)
    private static func voice(_ pen: PosterPen, _ line: PosterLine, _ word: PosterLine.Word, since lead: PosterLine, still: Bool) -> PosterPen {
        let after = lead.words.last { $0.start <= word.start }?.start ?? lead.start
        return PosterPen(context: pen.context, ink: pen.ink, line: line, time: still ? (pen.time >= after ? word.end + 1 : word.start - 1) : pen.time, scale: pen.scale, still: still, dry: pen.dry)
    }

    /// Words run out above and below the stage as they lie there; they are
    /// gone where the menu bar is, and where the corner cards are.
    nonisolated static func band(_ room: PosterRoom) -> [(y: Double, there: Double)] {
        let steps = [0, 0.25, 0.5, 0.75, 1], top = max(room.reach.height * 0.4, room.stage.height * 0.04), foot = max(room.reach.height * 0.55, room.stage.height * 0.04)
        return steps.map { (-top * (1 - $0), Easing.smoothstep($0)) } + steps.map { (room.stage.height + foot * $0, Easing.smoothstep(1 - $0)) }
    }

    /// The more of a word lies out above or below, the fainter all of it.
    private static func opacity(_ pose: Flight.Pose, _ room: PosterRoom, _ diving: Double) -> Double {
        let within = (min(pose.frame.maxY, room.stage.height) - max(pose.frame.minY, 0)) / max(1, pose.frame.height)
        return pose.opacity * (1 - 0.6 * (1 - diving) * (1 - Easing.smoothstep(within)))
    }

    /// How far a word is on its tile: while it is sung, and on the page as it
    /// is shown. It lies behind its letters' eyes too, so not into the dive.
    private static func tile(_ word: PosterLine.Word, _ pose: Flight.Pose, _ diving: Double, _ pen: PosterPen) -> Double {
        pen.tiles ? Easing.smoothstep((pen.time - word.start + 0.05) / 0.12) * (1 - Easing.smoothstep(diving)) * (1 - pose.passed) : 0
    }

    private static func paint(_ spot: Plan.Spot, _ pose: Flight.Pose, room: PosterRoom, diving: Double, with pen: inout PosterPen) {
        let word = spot.word, coat = pen.coat(word, waiting: 0.26, steps: 0.4), opacity = opacity(pose, room, diving), tile = tile(word, pose, diving, pen)
        // (An action settles before the camera is in the letter it goes through.)
        let acted = pen.acted(spot.type, word, pose.map), path = acted?.path ?? spot.path.applying(pose.place)
        for letter in acted?.loose ?? [] { pen.fill(letter.path, pen.shading(coat, spot.type, pose.map), opacity * coat.waiting * letter.opacity) }
        if tile > 0 { pen.fill(path, .color(pen.ink.tileText), opacity * tile) }
        if tile < 1 {
            let band = band(room), top = band[0].y, foot = band[band.count - 1].y
            // While the colour crosses a word it has no second shading; it
            // lies inside the stage then.
            let crossing = coat.sample.sweeps && coat.sung > 0 ? 1 - Easing.smoothstep((pen.time - word.end) / 0.10) : 0
            let gone = (1 - crossing) * (1 - diving)
            if gone > 0, pose.frame.minY < band[4].y || pose.frame.maxY > band[5].y {
                let colour = coat.sample.sweeps && coat.sung > 0 ? coat.sample.sung : coat.sample.rest
                let stops = band.map { Gradient.Stop(color: colour.opacity(1 - gone * (1 - $0.there)), location: ($0.y - top) / (foot - top)) }
                pen.fill(path, .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: foot)), opacity * coat.waiting * (1 - tile))
            } else {
                pen.fill(path, pen.shading(coat, spot.type, pose.map), opacity * coat.waiting * (1 - tile))
            }
        }
        pictures(spot, pose, opacity * coat.waiting, with: &pen)
    }

    /// The letters that are pictures: emoji.
    private static func pictures(_ spot: Plan.Spot, _ pose: Flight.Pose, _ opacity: Double, with pen: inout PosterPen) {
        guard !pen.dry else { return }
        for letter in spot.type.letters {
            guard let box = letter.picture, pose.size < 4000 else { continue }
            let middle = pose.map(PosterPoint(letter.x + box.midX, box.midY))
            var copy = pen.context
            copy.opacity = opacity
            copy.translateBy(x: middle.x, y: middle.y); copy.rotate(by: .radians(pose.turn))
            copy.draw(Text(letter.text).font(.system(size: max(1, pose.size * 0.9))), at: .zero)
        }
    }

    // MARK: A break

    /// A flight that goes on. In the eye of a letter lies the page again,
    /// turned; the camera draws over the words, close, and through that eye to
    /// it, and there again, by another letter each time. The letters lie at
    /// heights of their own, the first of the page the lowest part of the music
    /// and the last the highest, and come up as it is loud. Towards the end it
    /// falls into the last eye, faster and faster, with nothing in it: there
    /// the next line comes up.
    @MainActor struct Voyage {
        var before: Plan?, after: Plan?
        var takes: Double, gives: Double
        /// When it sets out from the line before, how long it is from page to page, and to how many.
        var sets: Double, each: Double, pages: Int
        var flight: Flight?

        init(_ before: Plan?, _ after: Plan?, takes: Double, gives: Double) {
            self.before = before; self.after = after; self.takes = takes; self.gives = gives
            let span = gives - takes
            sets = takes + min(max(0, (before?.answered ?? -.infinity) + 0.25 - takes), 0.4 * span)
            let there = gives - sets - min(3, 0.62 * span)
            pages = gives.isFinite ? (there < 4 ? 0 : max(1, Int((there / 8).rounded()))) : .max
            each = pages == 0 ? max(0, there) : pages == .max ? 8 : there / Double(pages)
            flight = before.map { Flight($0, exit: takes) }
        }

        /// The page it is over: which, and since when.
        func page(at t: Double) -> (index: Int, from: Double) {
            guard pages > 0, t > sets else { return (0, sets) }
            let index = min(pages, Int((t - sets) / each))
            return (index, sets + Double(index) * each)
        }
        /// What is on it: the line before; in a long break the next line towards its end.
        func plan(_ index: Int) -> Plan? {
            guard let before, let after else { return self.before ?? self.after }
            return pages > 2 && pages != .max && Double(index) > 0.56 * Double(pages) ? after : before
        }
        /// The way out of page `index`: where on it, how large the next one lies there, and how far that is turned.
        func way(_ index: Int) -> (at: PosterPoint, scale: Double, turn: Double)? {
            guard let plan = plan(index) else { return nil }
            var eye = plan.eye
            if !plan.eyes.isEmpty { let one = plan.eyes[look(index, plan)]; eye = (one.at, one.scale) }
            let turns: [Double] = [0.38, -.pi / 2, 0.30, -0.42, .pi / 2, -0.34], turn = turns[index % 6], w = plan.room.screen.width, h = plan.room.screen.height, c = abs(cos(turn)), s = abs(sin(turn))
            return (eye.at, eye.scale * 0.94 * min(w / (w * c + h * s), h / (w * s + h * c)), turn)
        }

        private func look(_ index: Int, _ plan: Plan) -> Int { (index * 2 + index / max(1, plan.eyes.count)) % plan.eyes.count }
        /// How close it is when the outline of that eye has just gone past the
        /// picture's edges, all round.
        func past(_ index: Int, _ way: (at: PosterPoint, scale: Double, turn: Double)) -> Double {
            guard let plan = plan(index), !plan.eyes.isEmpty else { return 1 / way.scale }
            let half = PosterPoint(plan.room.screen.width, plan.room.screen.height) / 2
            var least = Double.infinity
            for p in plan.eyes[look(index, plan)].rim {
                let d = simd_abs(DiveLayout.turned(p - way.at, -way.turn)) / half
                least = min(least, max(d.x, d.y))
            }
            return least.isFinite ? 1 / max(0.001, least) : 1 / way.scale
        }

        /// The camera over the page it is on.
        func camera(at t: Double) -> Camera {
            let (index, from) = page(at: t), span = (plan(index)?.room.screen.width ?? 1)
            guard let plan = plan(index), let way = way(index) else { return .whole }
            var camera = Camera.whole
            if index == 0 {
                if let flight { camera = DiveLayout.fly(flight.camera(at: t), .whole, Easing.smoothstep((t - sets) / 1.2), span: span) }
                else { camera = DiveLayout.fly(Camera(at: .zero, zoom: 0.24, roll: -0.35), .whole, Easing.smoothstep((t - takes) / min(2.2, 0.5 * (gives - takes))), span: span) }
            }
            // The eye is brought before the camera first, and then gone through: there is always an opening ahead.
            let through = Camera(at: way.at, zoom: 1 / way.scale, roll: -way.turn), ahead = Camera(at: way.at, zoom: min(2.2, 0.16 / way.scale), roll: -0.3 * way.turn)
            if index >= pages {
                // Falling: slowly at first, and out past the edge just as the next line is due.
                let u = min(1, max(0, (t - from - (pages == 0 ? each : 0)) / max(0.1, gives - from - (pages == 0 ? each : 0))))
                camera = DiveLayout.fly(camera, ahead, Easing.smoothstep(u / 0.66), span: span)
                return DiveLayout.fly(camera, Camera(at: way.at, zoom: 1.07 * past(index, way), roll: -way.turn), pow(u, 2.8), span: span)
            }
            // Down to a word well away from the way out, along it, and on.
            let u = (t - from) / each, spots = plan.spots, word = spots.indices.max { simd_distance(spots[$0].at, way.at) - 0.2 * Double(($0 + index) % 3) * plan.size.x < simd_distance(spots[$1].at, way.at) - 0.2 * Double(($1 + index) % 3) * plan.size.x }
            if let word {
                let spot = spots[word], near = min(2.6, max(1.25, min(0.95 * span / (2 * spot.half.x), 0.9 * plan.room.screen.height / (2 * spot.half.y))))
                camera = DiveLayout.fly(camera, Camera(at: spot.at, zoom: near, roll: (index % 2 == 0 ? -0.10 : 0.12)), Easing.smoothstep((u - 0.08) / 0.38), span: span)
            }
            camera = DiveLayout.fly(camera, ahead, Easing.smoothstep((u - 0.32) / 0.36), span: span)
            return DiveLayout.fly(camera, through, Easing.smoothstep((u - 0.50) / 0.50), span: span)
        }
        /// One over this page as one over the page inside it.
        func inner(_ c: Camera, _ way: (at: PosterPoint, scale: Double, turn: Double)) -> Camera {
            Camera(at: DiveLayout.turned(c.at - way.at, -way.turn) / way.scale, zoom: c.zoom * way.scale, roll: c.roll + way.turn)
        }
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        if rest.reduceMotion { stands(before, after, on: rest, with: &pen); return }
        let voyage = Voyage(before, after, takes: rest.takes, gives: rest.gives), t = rest.time, (index, from) = voyage.page(at: t)
        guard let plan = voyage.plan(index), let way = voyage.way(index) else { return }
        // It never quite stands: a slow sway, from nothing at either end.
        let here = rest.here, sways = (roll: 0.030 * sin(t * 0.53) * here, zoom: 1 + 0.022 * sin(t * 0.41 + 1) * here)
        func sway(_ c: Camera) -> Camera { Camera(at: c.at, zoom: c.zoom * sways.zoom, roll: c.roll + sways.roll) }
        let camera = sway(voyage.camera(at: t)), screen = plan.room.screen.width
        // (As in flight it leans into the way it goes; not from one page's points to another's.)
        let was = voyage.page(at: t - 0.012).index == index ? sway(voyage.camera(at: t - 0.012)) : camera
        let lean = simd_clamp(turned((camera.at - was.at) * camera.zoom, camera.roll) / (0.012 * screen * 40), PosterPoint(-0.18, -0.14), PosterPoint(0.18, 0.14)) / (screen * 0.52)
        let loosens = Easing.smoothstep((t - voyage.sets) / 0.6), rises = Easing.smoothstep((t - voyage.sets - 0.6) / 1.4) * (1 - Easing.smoothstep((1.2 - rest.left) / 0.8))
        let first = index == 0 && voyage.flight != nil

        page(plan, first ? voyage.flight : nil, Flight.Lens(camera: camera, lean: lean), on: rest, sets: loosens, rises: first ? rises : 1 - Easing.smoothstep((1.2 - rest.left) / 0.8), there: index == 0 && !first ? Easing.smoothstep(rest.since / 1.2) : 1, turn: index, with: &pen)
        guard index < voyage.pages, let next = voyage.plan(index + 1) else { return }
        let inside = voyage.inner(camera, way)
        guard inside.zoom * next.size.x > 6 else { return }
        page(next, nil, Flight.Lens(camera: inside, lean: lean), on: rest, sets: 1, rises: Easing.smoothstep((inside.zoom - 0.25) / 0.7), there: Easing.smoothstep((t - from) / 1.2) * Easing.smoothstep((inside.zoom * next.size.x - 6) / 30), turn: index + 1, with: &pen)
    }

    /// One page of it. `flight`: the line before's own, while it still lies as
    /// that left it. `sets`, `rises`: how far it has come from there, and how far the letters rise.
    private static func page(_ plan: Plan, _ flight: Flight?, _ lens: Flight.Lens, on rest: PosterRest, sets: Double, rises: Double, there: Double, turn: Int, with pen: inout PosterPen) {
        let t = rest.time, screen = plan.room.screen, middle = plan.room.middle, own = flight ?? Flight(plan)
        var line = plan.line
        line.seed = line.seed &+ turn * 2
        var ink = PosterPen(context: pen.context, ink: pen.ink, line: line, time: flight == nil ? line.end + 60 : t, scale: pen.scale, dry: pen.dry)
        let parts = plan.letters, count = Double(max(1, parts.words.reduce(0) { $0 + $1.count }))
        var letter = 0.0
        /// Its letters, each as high as its part of the music is loud.
        func lay(_ letters: [Path], _ pose: Flight.Pose, _ colour: Color, _ opacity: Double, from slot: Double, over length: Double) {
            for (i, path) in letters.enumerated() {
                let high = rises > 0 ? rises * (0.02 + 0.05 * rest.level + 0.25 * rest.voice(slot + length * (Double(i) + 0.5) / Double(letters.count))) : 0
                let place = high > 0 ? nearer(pose.place, by: 1 + high, middle) : pose.place
                guard path.boundingRect.applying(place).intersects(screen), !pen.dry else { continue }
                var copy = pen.context
                copy.opacity *= opacity
                copy.concatenate(place)
                copy.fill(path, with: .color(colour))
            }
        }
        for (i, spot) in plan.spots.enumerated() {
            let passed = flight.map { $0.passed(i, at: t) * (1 - sets) } ?? 0, pose = own.pose(of: spot, at: t, lens: lens, passed: passed, presence: there)
            let slot = letter / count, long = Double(parts.words[i].count) / count
            letter += Double(parts.words[i].count)
            let read = spot.under == nil ? nil : own.under(i, at: t, lens: lens, presence: there).map { read -> (spot: Plan.Spot, pose: Flight.Pose) in (read.spot, Flight.Pose(at: read.pose.at, size: read.pose.size, turn: read.pose.turn, passed: passed, opacity: pose.opacity, place: read.pose.place, frame: read.pose.frame)) }
            if sets < 1 {
                if pose.frame.intersects(screen) { paint(spot, pose, room: plan.room, diving: sets, with: &ink) }
                if let read, read.pose.frame.intersects(screen) { paint(read.spot, read.pose, room: plan.room, diving: sets, with: &ink) }
                continue
            }
            let coat = ink.coat(spot.word, waiting: 0.26, steps: 0.4)
            lay(parts.words[i], pose, coat.sample.sung, pose.opacity, from: slot, over: long)
            pictures(spot, pose, pose.opacity, with: &pen)
            if let read { lay(parts.unders[i], read.pose, coat.sample.sung, read.pose.opacity, from: slot, over: long) }
        }
        for (i, spot) in plan.replies.enumerated() {
            guard let answer = spot.answer, plan.answers.indices.contains(answer) else { continue }
            let pose = own.pose(of: spot, at: t, lens: lens, passed: flight.map { $0.passed(spot, at: t) * (1 - sets) } ?? 0, presence: there)
            var voice = PosterPen(context: pen.context, ink: pen.ink, line: plan.answers[answer], time: flight == nil ? spot.word.end + 60 : t, scale: pen.scale, dry: pen.dry)
            if sets < 1 { if pose.frame.intersects(screen) { paint(spot, pose, room: plan.room, diving: sets, with: &voice) }; continue }
            lay(parts.replies[i], pose, voice.coat(spot.word).sample.sung, pose.opacity, from: 0.75, over: 0.25)
        }
    }

    /// Reduce Motion: the page stands, and steps back slowly.
    private static func stands(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let plan = before ?? after else { return }
        let stage = PosterStage(time: plan.line.end + 60, line: plan.line, comes: nil, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: true)
        let there = before != nil ? 1 - 0.55 * Easing.smoothstep(rest.since / 3) : 0.45 * Easing.smoothstep(rest.since / min(1.5, 0.4 * rest.span))
        var still = PosterPen(context: pen.context, ink: pen.ink, line: plan.line, time: plan.line.end + 60, scale: pen.scale, still: true, dry: pen.dry)
        still.context.opacity *= there * Easing.smoothstep(rest.left / min(1.2, 0.4 * rest.span))
        if still.context.opacity > 0.004 { draw(plan, before: nil, after: nil, on: stage, with: &still) }
    }
}

// MARK: - Packing

/// How a line's words are cut into one page, and where the way out of it is.
enum DivePage {
    struct Page { var cells: [CGRect], height: Double, standing: Range<Int> }

    /// Rows in order, each as wide as the page, so a short word is a large
    /// one; and one word, or two, on end down the side with the rest beside
    /// them. `shape`: each word's width for a height of 1. The page is 1 wide,
    /// and as near `target` tall as the words go.
    static func pack(shape: [Double], groups: [Int], stands: [Bool], loud: Bool, target: Double, across: Double, down: Double) -> Page {
        let n = shape.count
        guard n > 1 else { return Page(cells: shape.map { CGRect(x: 0, y: 0, width: 1, height: 1 / $0) }, height: 1 / (shape.first ?? 1), standing: 0..<0) }
        let sums = shape.reduce(into: [0.0]) { $0.append($0[$0.count - 1] + $1) }
        func tall(_ i: Int, _ j: Int) -> Double { 1 / (sums[j] - sums[i] + across * Double(j - i - 1)) }
        // What a row costs: too small to read from afar, too tall, too many
        // in it, or a few words looked at together broken in two.
        func cost(_ i: Int, _ j: Int) -> Double {
            let part = tall(i, j) / target
            var cost = 1.3 * max(0, log(0.15 / part)) + 1.5 * max(0, log(part / 0.62)) + 0.22 * Double(max(0, j - i - 1)).squareRoot() + 0.35 * Double(max(0, j - i - 3))
            if j < n, groups[j] == groups[j - 1] { cost += 0.9 }
            return cost
        }
        // rows[e][height]: the cheapest way to set the words from `s` up to
        // `e` in rows, by how tall that comes out.
        struct Way { var cost: Double, tall: Double, from: Int, bucket: Int }
        let steps = 20.0, buckets = 56, longest = max(6, n / 4)
        func rows(from s: Int) -> [[Way?]] {
            var ways = [[Way?]](repeating: [Way?](repeating: nil, count: buckets), count: n + 1)
            ways[s][0] = Way(cost: 0, tall: 0, from: s, bucket: 0)
            for i in s..<n {
                for b in 0..<buckets {
                    guard let way = ways[i][b] else { continue }
                    for j in (i + 1)...min(n, i + longest) {
                        let height = way.tall + (i > s ? down : 0) + tall(i, j), to = Int(height / target * steps)
                        guard to < buckets else { continue }
                        let sum = way.cost + cost(i, j)
                        if sum < ways[j][to]?.cost ?? .infinity { ways[j][to] = Way(cost: sum, tall: height, from: i, bucket: b) }
                    }
                }
            }
            return ways
        }
        func cuts(_ ways: [[Way?]], _ from: Int, _ end: Int, _ bucket: Int) -> [Range<Int>] {
            var out: [Range<Int>] = [], e = end, b = bucket
            while e > from, let way = ways[e][b] { out.insert(way.from..<e, at: 0); e = way.from; b = way.bucket }
            return out
        }
        func off(_ height: Double) -> Double { 4.5 * abs(log(height / target)) }

        let all = rows(from: 0), wanted = loud ? 2 : 1, may = stands.contains(true)
        var best = Double.infinity, rowsAbove: [Range<Int>] = [], rowsBeside: [Range<Int>] = [], standing = 0..<0
        for (b, way) in all[n].enumerated() {
            guard let way else { continue }
            let sum = way.cost + off(way.tall) + (may ? 0.5 + 0.4 * Double(wanted) : 0)
            if sum < best { best = sum; rowsAbove = cuts(all, 0, n, b); standing = 0..<0 }
        }
        // Lines the page cannot be cut into by the table (one very long word
        // or many tiny ones): plain rows.
        if best == .infinity { rowsAbove = PosterRows.share(shape, max(1, Int((Double(n) / 3).rounded(.up)))) }
        for i in 1..<max(1, n) where stands[i] {
            for m in 1...2 where i + m < n && (m == 1 || stands[i + 1]) {
                let beside = rows(from: i + m), thin = (i..<(i + m)).reduce(0) { $0 + 1 / shape[$1] }
                for (q, side) in beside[n].enumerated() {
                    guard let side else { continue }
                    let width = (1 - down * Double(m)) / (1 + side.tall * thin), height = side.tall * width
                    guard height > target * 0.42 else { continue }
                    let slim = (i..<(i + m)).map { height / shape[$0] }
                    guard slim.allSatisfy({ $0 < 0.34 }), width > 0.5 else { continue }
                    let thinner: Double = slim.reduce(0) { (sum: Double, one: Double) -> Double in sum + 1.3 * max(0, log(0.075 / one)) }
                    let shorter: Double = (i..<(i + m)).reduce(0) { (sum: Double, k: Int) -> Double in sum + 0.9 * max(0, log(2.8 / shape[k])) }
                    let fine: Double = side.cost + thinner + shorter + (m == wanted ? 0 : 0.35)
                    guard fine < best else { continue }
                    for (b, way) in all[i].enumerated() {
                        guard let way else { continue }
                        let sum = fine + way.cost + off(way.tall + down + height)
                        if sum < best { best = sum; rowsAbove = cuts(all, 0, i, b); rowsBeside = cuts(beside, i + m, n, q); standing = i..<(i + m) }
                    }
                }
            }
        }

        var cells = [CGRect](repeating: .zero, count: n), y = 0.0
        func lay(_ rows: [Range<Int>], from left: Double, _ width: Double) {
            for row in rows {
                let height = width * tall(row.lowerBound, row.upperBound)
                var x = left
                for i in row { cells[i] = CGRect(x: x, y: y, width: shape[i] * height, height: height); x += (shape[i] + across) * height }
                y += height + down * width
            }
            y -= down * width
        }
        lay(rowsAbove, from: 0, 1)
        guard !standing.isEmpty else { return Page(cells: cells, height: y, standing: standing) }
        y += down
        let thin = standing.reduce(0) { $0 + 1 / shape[$1] }, top = y
        let side = rowsBeside.reduce(-down) { $0 + down + tall($1.lowerBound, $1.upperBound) }
        let width = (1 - down * Double(standing.count)) / (1 + side * thin)
        lay(rowsBeside, from: 1 - width, width)
        var x = 0.0
        for i in standing { let slim = (y - top) / shape[i]; cells[i] = CGRect(x: x, y: top, width: slim, height: y - top); x += slim + down }
        return Page(cells: cells, height: y, standing: standing)
    }

    // MARK: The way out

    /// The eye the next line is in: the roomiest of a letter, in the last word
    /// or not far from it (a character of a square script has one only where
    /// it is a box). With none, the roomiest place between two words.
    static func eye(_ spots: [DiveLayout.Plan.Spot], square: Bool, screen: PosterPoint) -> (at: PosterPoint, scale: Double) {
        var best: (at: PosterPoint, scale: Double) = (.zero, 0), score = -Double.infinity
        for (back, spot) in spots.reversed().prefix(4).enumerated() {
            guard let eye = opening(spot, square: square, screen: screen).map({ (at: $0.at, scale: $0.scale) }) else { continue }
            let worth = min(0, log(eye.scale / 0.05)) + 0.02 * log(eye.scale) - 0.4 * Double(back)
            if worth > score { score = worth; best = eye }
        }
        return best.scale > 0 ? best : between(spots, screen: screen)
    }

    /// The eyes there are in the last words and the first, a word each, with their outlines: the roomiest first.
    static func eyes(_ spots: [DiveLayout.Plan.Spot], square: Bool, screen: PosterPoint) -> [(at: PosterPoint, scale: Double, rim: [PosterPoint])] {
        (spots.suffix(4) + spots.dropLast(4).prefix(3)).compactMap { opening($0, square: square, screen: screen) }.sorted { $0.scale > $1.scale }
    }

    /// The scale at which a screen about `p` touches the nearest outline.
    private static func clear(_ p: PosterPoint, _ ink: [[PosterPoint]], _ half: PosterPoint) -> Double {
        var least = Double.infinity
        for contour in ink { for q in contour { let d = simd_abs(q - p) / half; least = min(least, max(d.x, d.y)) } }
        return least
    }
    private static func around(_ p: PosterPoint, _ contour: [PosterPoint]) -> Int {
        var winding = 0, a = contour[contour.count - 1]
        for b in contour {
            if (a.y <= p.y) != (b.y <= p.y) { let side = (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y); if a.y <= p.y { if side > 0 { winding += 1 } } else if side < 0 { winding -= 1 } }
            a = b
        }
        return winding
    }
    private static func area(_ c: [PosterPoint]) -> Double { var sum = 0.0, a = c[c.count - 1]; for b in c { sum += a.x * b.y - b.x * a.y; a = b }; return sum / 2 }
    private static func laid(_ spot: DiveLayout.Plan.Spot, _ letter: PosterType.Letter) -> [[PosterPoint]] {
        letter.outline.map { contour in
            // Straight sides are cut up fine (the bar of an e, and the
            // one a contour closes with), or they would go unseen.
            var whole: [PosterPoint] = [], a = contour[contour.count - 1]
            for b in contour {
                let pieces = max(1, Int(simd_length(b - a) * 40))
                for i in 1...pieces { whole.append(DiveLayout.turned((a + (b - a) * (Double(i) / Double(pieces)) + PosterPoint(letter.x, 0) - spot.ink) * spot.size, spot.turn) + spot.at) }
                a = b
            }
            return whole
        }
    }

    /// The roomiest eye of a word: in it, and on nothing that stands in it.
    private static func opening(_ spot: DiveLayout.Plan.Spot, square: Bool, screen: PosterPoint) -> (at: PosterPoint, scale: Double, rim: [PosterPoint])? {
        var best: (at: PosterPoint, scale: Double, rim: [PosterPoint])?
        for letter in spot.type.letters where letter.outline.count > 1 {
            let ink = laid(spot, letter)
            guard let outside = ink.map(area).max(by: { abs($0) < abs($1) }) else { continue }
            for eye in ink where area(eye) * outside < 0 {
                let low = eye.reduce(PosterPoint(repeating: .infinity), simd_min), high = eye.reduce(PosterPoint(repeating: -.infinity), simd_max)
                if square, LyricRuns.writtenWithoutSpaces(letter.text) || LyricScript.keepsSyllables(letter.text), min(high.x - low.x, high.y - low.y) < spot.size * 0.2 { continue }
                for a in 1...7 {
                    for b in 1...7 {
                        let p = low + (high - low) * PosterPoint(Double(a) / 8, Double(b) / 8), scale = clear(p, ink, screen / 2)
                        if scale > best?.scale ?? 0.006, around(p, eye) != 0, ink.reduce(0, { $0 + around(p, $1) }) == 0 { best = (p, scale, eye) }
                    }
                }
            }
        }
        return best
    }

    /// The roomiest place between two of the last words; or by the last, where it is alone.
    private static func between(_ spots: [DiveLayout.Plan.Spot], screen: PosterPoint) -> (at: PosterPoint, scale: Double) {
        let half = screen / 2
        var best: (at: PosterPoint, scale: Double) = (.zero, 0)
        // Between words: along the gaps about the last ones.
        let near = Array(spots.suffix(5)), ink = near.flatMap { spot in spot.type.letters.flatMap { laid(spot, $0) } }
        var places: [PosterPoint] = []
        for (i, a) in near.enumerated() {
            for b in near[(i + 1)...] {
                let low = simd_max(a.at - a.half, b.at - b.half), high = simd_min(a.at + a.half, b.at + b.half)
                // They face each other across one side.
                if (high.x > low.x) != (high.y > low.y) { for step in 0...12 { let u = Double(step) / 12; places.append(PosterPoint(high.x > low.x ? low.x + (high.x - low.x) * u : (low.x + high.x) / 2, high.y > low.y ? low.y + (high.y - low.y) * u : (low.y + high.y) / 2)) } }
            }
        }
        func roomiest(_ places: [PosterPoint]) {
            for p in places { let scale = clear(p, ink, half); if scale > best.scale, scale.isFinite, ink.reduce(0, { $0 + around(p, $1) }) == 0 { best = (p, scale) } }
        }
        roomiest(places)
        guard best.scale < 0.016, let last = near.last else { return (best.at, min(0.12, best.scale)) }
        // One word without an eye: under an arch of it (h, n, u), or with
        // none (if, I) past its end.
        roomiest((1...23).flatMap { x in (1...9).map { y in last.at + last.half * PosterPoint(Double(x) / 12 - 1, Double(y) / 5 - 1) } })
        guard best.scale < 0.016 else { return best }
        return (last.at + PosterPoint(last.half.x + half.x * 0.05, 0), 0.045)
    }
}

/// What only a break needs of a line's plan: made for the first one there is beside it, and kept.
private final class Later<Value> {
    private var made: Value?
    func callAsFunction(_ make: () -> Value) -> Value {
        if let made { return made }
        let value = make()
        made = value
        return value
    }
}
