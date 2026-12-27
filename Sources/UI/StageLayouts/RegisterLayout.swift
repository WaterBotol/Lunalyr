import CoreText
import SwiftUI
import simd

/// Register: three inks, three plates. A word crosses the picture three
/// times over, huge and flat, the colours mixing where they overlap; when the
/// voice reaches it the three fall into register and make one deep, sharp
/// word. At its end, if there is time to read it, the whole line stands, each
/// word in two of the inks and the last in all three.
///
/// A plate is a sheet: as it carries the next word in, it carries the last
/// one out the far side. That is one word in a second or so: between those the
/// plates only slip out of register and back with the next word on them. In
/// quick singing the words come together and stand together, in register at
/// once (nothing in them moves again word by word; the owner, 27 Dec 2026).
///
/// On paper the plates multiply. Without a ground they are lights, three
/// parts of the lyric colour that add up to it. Either way a word that stands
/// is drawn once, in the colour the three make.
///
/// A reading is printed with its word, a row as wide and closed up to it. (On paper
/// it has two of the inks: a colour, where the word is the dark.) A voice behind the
/// lead has two plates to itself and a strip of the sheet: they come from left and
/// right and meet word by word as it is sung, all but: a hair of each ink stays out.
/// In a break each plate goes its own way along the line (`Interlude`).
enum RegisterLayout: PosterLayout {
    static let timing = LyricComposition.register.posterTiming!
    static let restShare = 0.085
    nonisolated static let sets: PosterSets = .all

    // MARK: Ink

    /// Which of the three plates, a bit each.
    typealias Plates = UInt8
    nonisolated static let all: Plates = 7

    /// The song's inks as they are on the paper: deep enough that a word in
    /// all three has 7 to 1 on it, and one in any two 3 to 1.
    static func inks(_ paints: PosterPaints) -> [SIMD3<Double>] {
        if let mixed, mixed.paints == paints { return mixed.inks }
        var inks = paints.inks.map(Perceptual.clipped)
        // A cover with next to no colour: the first is night, or the three are one grey.
        if inks.allSatisfy({ $0.chroma < 0.07 }), let first = inks.first { inks[0] = Perceptual.clipped(OKLab(l: first.l - 0.14, chroma: first.chroma + 0.02, hue: first.hue)) }
        let paper = Perceptual.luminance(paints.paper)
        func reads(_ plates: Plates, _ least: Double) -> Bool { Perceptual.contrast(paper, Perceptual.luminance(sRGB: mix(plates, inks.map(Perceptual.sRGB)))) >= least }
        for _ in 0..<60 {
            var pale = [3, 5, 6].filter { !reads($0, 3.15) }.reduce(0, |)
            if !reads(all, 7.3) { pale = all }
            guard pale != 0, let ink = inks.indices.filter({ pale & (1 << $0) != 0 }).max(by: { inks[$0].l < inks[$1].l }) else { break }
            inks[ink] = Perceptual.clipped(OKLab(l: inks[ink].l * 0.97, chroma: inks[ink].chroma, hue: inks[ink].hue))
        }
        let made = inks.map(Perceptual.sRGB)
        mixed = (paints, made)
        return made
    }
    private static var mixed: (paints: PosterPaints, inks: [SIMD3<Double>])?

    /// What `plates` make lying on one another.
    nonisolated static func mix(_ plates: Plates, _ inks: [SIMD3<Double>]) -> SIMD3<Double> {
        inks.indices.reduce(SIMD3(repeating: 1)) { plates & (1 << $1) != 0 ? $0 * inks[$1] : $0 }
    }
    /// What each plate has of a colour's red, green and blue: together all of each.
    private nonisolated static let shares = [SIMD3(0.88, 0.12, 0.10), SIMD3(0.06, 0.56, 0.16), SIMD3(0.06, 0.32, 0.74)]
    /// The same where they stand apart for long, in a break: each nearer to the lyric colour, for alone and as
    /// large as the screen those are plain red, green and blue.
    private nonisolated static let calm = [SIMD3(0.52, 0.27, 0.26), SIMD3(0.23, 0.42, 0.28), SIMD3(0.25, 0.31, 0.46)]
    /// One plate's part of `colour` where there is no paper: a light, and the
    /// three add up to exactly it; or for dark letters over something light an
    /// ink, and the three multiply to it. `off`: how far out the plate is, 0 to
    /// 1; out there a faint one is brought up to `least`, to be seen at all.
    nonisolated static func part(_ plate: Int, of colour: SIMD3<Double>, dark: Bool, off: Double = 0, least: Double = 0.62, calm much: Double = 0) -> SIMD3<Double> {
        let share = shares[plate] + (calm[plate] - shares[plate]) * much
        if dark { let c = pointwiseMax(SIMD3(repeating: 0.02), colour); return SIMD3(pow(c.x, share.x), pow(c.y, share.y), pow(c.z, share.z)) }
        let part = colour * share, most = part.max()
        let up: Double = max(1, least / max(0.05, most)) - 1, far: Double = Easing.smoothstep(off / 0.3)
        return part * (1 + up * far)
    }

    // MARK: The plan

    struct Plan {
        struct Spot {
            var word: PosterLine.Word, type: PosterType
            /// Its baseline's start, and an em.
            var at: PosterPoint, size: Double
            var row: Int
            /// Its outline where it rests, on the stage.
            var path: Path, tile: Path, box: CGRect
            /// The inks it is in once it stands.
            var plates: Plates
            /// Its letters from `said` on are its reading's, which has an outline and inks of its own.
            var said: Int, reading: Path? = nil, readingPlates: Plates = 0, readingBox = CGRect.null
            /// Where that starts from the word's own start, and its em, in the word's ems.
            var readingAt = PosterPoint.zero, readingSize = 1.0
        }
        /// A voice behind the lead, set in one row.
        struct Answer { var answer: PosterLine.Answer, spots: [Spot], box: CGRect, slip: Double }
        /// What stands on the stage together: a word, a few quick ones, or the whole line.
        struct Stop {
            var spots: [Spot], box: CGRect
            /// Each plate as one outline, and each colour at rest: for as long as
            /// all its words move, or stand, as one.
            var sheets: [Path], rests: [(plates: Plates, path: Path)]
            /// Its letters one by one, for a break: of which spot, and which of its type's.
            struct Letter { var spot: Int, index: Int, box: CGRect }
            var letters: [Letter] = []
        }
        var line: PosterLine, room: PosterRoom
        var stops: [Stop]
        /// Those that come from across the picture, one in a second or so; the
        /// others slip into their place.
        var crossing: [Bool]
        /// The line as a whole at its end, where that is not the only stop.
        var whole: Stop?
        var answers: [Answer] = []
        /// Each word's letters, and its reading's, in ems with their curves kept:
        /// in a break one of them may be as large as the picture.
        var curves: [(word: [Path], reading: [Path])]
    }

    /// Small letters, but in a mix that is set in capitals (`MixType`). Set as each plan is begun.
    private static var capitals = false
    private static func cased(_ text: String) -> String { capitals ? text.uppercased() : text.lowercased() }

    /// A word, and closed up under it its reading, as one block of type.
    private struct Block { var type: PosterType, said: Int, at = PosterPoint.zero, size = 1.0 }

    /// The reading is as wide as the word, where that makes it no larger than
    /// half as tall and not too small to sing from.
    private static func block(_ word: PosterLine.Word, _ face: CTFont, square: Bool) -> Block {
        var type = PosterType.set(cased(word.text), face, tracking: square ? 0.01 : -0.035, curve: square ? 8 : 14)
        let count = type.letters.count
        guard let reading = word.reading else { return Block(type: type, said: count) }
        let said = PosterType.set(cased(reading), face, tracking: -0.02, curve: 12), tall = Double(type.box.height)
        let size = max(0.24 * tall / said.cap, min(type.box.width / said.box.width, 0.40 * tall / said.cap)), left = type.box.midX - said.box.midX * size
        // As near as the feet of the one and the heads of the other let them.
        let feet = Skyline(type), heads = Skyline(said)
        var y = -Double.infinity
        for c in heads.top.indices where heads.top[c] < .infinity {
            let x = (said.box.minX + (Double(c) + 0.5) * Skyline.step) * size + left - type.box.minX, at = Int((x / Skyline.step).rounded(.down))
            for k in max(0, at - 1)...max(0, at + 1) where feet.foot.indices.contains(k) && feet.foot[k] > -.infinity { y = max(y, feet.foot[k] - heads.top[c] * size) }
        }
        y = max(y, type.box.maxY - said.box.minY * size - 0.10 * tall) + 0.075 * tall
        type.letters += said.letters.map { letter in
            var letter = letter
            letter.x = letter.x * size + left; letter.advance *= size
            letter.outline = letter.outline.map { $0.map { PosterPoint($0.x * size, $0.y * size + y) } }
            letter.picture = letter.picture.map { CGRect(x: $0.minX * size, y: $0.minY * size + y, width: $0.width * size, height: $0.height * size) }
            return letter
        }
        type.box = PosterType.inked(type.letters)
        return Block(type: type, said: count, at: PosterPoint(left, y), size: size)
    }

    /// Which words stand together. One by one; where they come so fast that
    /// the stage would turn over more than three times a second, which some
    /// eyes cannot take, by twos and threes; and a line that is quick all
    /// through stands as one, for its plates have no time to cross.
    nonisolated static func stops(_ line: PosterLine) -> [Range<Int>] {
        let count = line.words.count
        guard line.timed, count > 1 else { return count == 0 ? [] : [0..<count] }
        let gaps = (1..<count).map { line.words[$0].start - line.words[$0 - 1].start }
        if gaps.filter({ $0 < line.real(0.24) }).count * 2 >= gaps.count { return [0..<count] }
        var all: [Range<Int>] = [], from = 0
        while from < count {
            var to = from + 1
            func lasts() -> Double { line.words[to].start - line.words[from].start }
            if to < count, lasts() < line.real(0.345) { while to < count, to - from < 5, lasts() < line.real(0.5) { to += 1 } }
            all.append(from..<to); from = to
        }
        return all
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        capitals = room.type?.capitals == true || room.one
        let face = PosterFace.named("AvenirNext-Heavy")
        let square = line.words.contains { LyricScript.keepsSyllables($0.text) }
        let types = line.words.map { block($0, face, square: square) }
        let wide = room.wide, full = wide.insetBy(dx: line.loud ? wide.width * 0.015 : (wide.width - room.block.width) / 3, dy: wide.height * 0.015)
        // A line that is answered leaves a strip of the sheet to the other voice.
        let strip = line.answers.isEmpty ? 0 : full.height * 0.20, area = CGRect(x: full.minX, y: full.minY, width: full.width, height: full.height - (strip > 0 ? strip + 0.05 * full.height : 0))
        func stop(_ words: Range<Int>, whole: Bool) -> Plan.Stop {
            var spots = set(words.map { (line.words[$0], types[$0]) }, in: area, square: square, rightToLeft: line.rightToLeft)
            // In the whole line each word goes without one of the three, in turn.
            // One with readings is all dark: the colours are theirs.
            if whole, !line.reads { for i in spots.indices.dropLast() { spots[i].plates = pair(i + abs(line.seed)) } }
            var stop = Plan.Stop(spots: spots, box: spots.reduce(CGRect.null) { $0.union($1.box) }, sheets: [], rests: [])
            func together(_ includes: (Plates) -> Bool) -> Path {
                spots.reduce(into: Path()) { path, spot in
                    if includes(spot.plates) { path.addPath(spot.path) }
                    if let reading = spot.reading, includes(spot.readingPlates) { path.addPath(reading) }
                }
            }
            stop.sheets = (0..<3).map { plate in together { $0 & (1 << plate) != 0 } }
            for plates in [3, 5, 6, RegisterLayout.all] as [Plates] where spots.contains(where: { $0.plates == plates || $0.reading != nil && $0.readingPlates == plates }) { stop.rests.append((plates, together { $0 == plates })) }
            for (i, spot) in spots.enumerated() {
                for (k, letter) in spot.type.letters.enumerated() where !letter.outline.isEmpty || letter.picture != nil {
                    let ink = PosterType.inked([letter])
                    stop.letters.append(.init(spot: i, index: k, box: CGRect(x: spot.at.x + ink.minX * spot.size, y: spot.at.y + ink.minY * spot.size, width: ink.width * spot.size, height: ink.height * spot.size)))
                }
            }
            return stop
        }
        let stands = stops(line)
        var crossed = -Double.infinity
        let crossing = stands.map { words -> Bool in
            let onset = line.words[words.lowerBound].start
            guard onset - crossed >= 1.2 else { return false }
            crossed = onset
            return true
        }
        return Plan(line: line, room: room, stops: stands.map { stop($0, whole: !line.timed) }, crossing: crossing,
                    whole: line.timed && stands.count > 1 ? stop(line.words.indices, whole: true) : nil,
                    answers: line.answers.map { answer($0, line, face, in: CGRect(x: wide.minX, y: full.maxY - strip, width: wide.width, height: strip)) },
                    curves: line.words.map { word in (curves(cased(word.text), face, tracking: square ? 0.01 : -0.035), word.reading.map { curves(cased($0), face, tracking: -0.02) } ?? []) })
    }

    /// What `PosterType.set` sets, one outline a glyph, in true curves.
    private static func curves(_ text: String, _ face: CTFont, tracking: Double) -> [Path] {
        let text = PosterFace.spelled(text, face)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .init(kCTFontAttributeName as String): PosterFace.covering(text, face), .init(kCTKernAttributeName as String): tracking * 1000]))
        return (CTLineGetGlyphRuns(line) as? [CTRun] ?? []).flatMap { run -> [Path] in
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont, count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places)
            return (0..<count).map { i in
                let outline = CGMutablePath()
                if let glyph = CTFontCreatePathForGlyph(font, glyphs[i], nil) { outline.addPath(glyph, transform: CGAffineTransform(a: 0.001, b: 0, c: 0, d: -0.001, tx: places[i].x / 1000, ty: 0)) }
                return Path(outline)
            }
        }
    }

    /// All the inks but one of them, in turn.
    nonisolated static func pair(_ turn: Int) -> Plates { all & ~(1 << (abs(turn) % 3)) }

    /// A voice behind the lead: one row, as large as its strip holds it.
    private static func answer(_ answer: PosterLine.Answer, _ line: PosterLine, _ face: CTFont, in strip: CGRect) -> Plan.Answer {
        let square = answer.words.contains { LyricScript.keepsSyllables($0.text) }, types = answer.words.map { PosterType.set(cased($0.text), face, tracking: square ? 0.01 : -0.03, curve: 12) }
        let gap = square ? 0.18 : 0.24, wide = types.reduce(0) { $0 + $1.box.width } + gap * Double(types.count - 1)
        let top = types.map { Double($0.box.minY) }.min() ?? -0.7, foot = max(0.16, types.map { Double($0.box.maxY) }.max() ?? 0), size = min(strip.height / (foot - top), strip.width / max(0.1, wide))
        var x = strip.midX - wide * size / 2, spots: [Plan.Spot] = []
        for i in line.rightToLeft ? types.indices.reversed() : Array(types.indices) {
            let spot = spot(answer.words[i], block: Block(type: types[i], said: types[i].letters.count), at: PosterPoint(x - types[i].box.minX * size, strip.midY - (top + foot) / 2 * size), size: size, row: 0, plates: pair(answer.id + abs(line.seed) + 1))
            spots.append(spot); x += (types[i].box.width + gap) * size
        }
        spots.sort { $0.word.id < $1.word.id }
        return Plan.Answer(answer: answer, spots: spots, box: spots.reduce(CGRect.null) { $0.union($1.box) }, slip: 0.16 * size)
    }

    /// Something set where it rests.
    private static func spot(_ word: PosterLine.Word, block: Block, at: PosterPoint, size em: Double, row: Int, plates: Plates) -> Plan.Spot {
        let type = block.type, said = block.said
        func path(_ letters: ArraySlice<PosterType.Letter>) -> Path {
            var path = Path()
            for letter in letters {
                for contour in letter.outline { path.addLines(contour.map { CGPoint(x: at.x + ($0.x + letter.x) * em, y: at.y + $0.y * em) }); path.closeSubpath() }
            }
            return path
        }
        func box(_ box: CGRect) -> CGRect { CGRect(x: at.x + box.minX * em, y: at.y + box.minY * em, width: box.width * em, height: box.height * em) }
        let reads = said < type.letters.count
        var spot = Plan.Spot(word: word, type: type, at: at, size: em, row: row, path: path(type.letters[..<said]), tile: Path(box(type.box).insetBy(dx: -0.07 * em, dy: -0.07 * em)), box: box(type.box), plates: plates, said: said)
        if reads { spot.readingAt = block.at; spot.readingSize = block.size; spot.reading = path(type.letters[said...]); spot.readingPlates = pair(word.id); spot.readingBox = box(PosterType.inked(Array(type.letters[said...]))) }
        return spot
    }

    /// How far down and up a word's ink reaches, in columns of its width.
    private struct Skyline {
        static let step = 0.04
        var top: [Double], foot: [Double]
        init(_ type: PosterType) {
            let count = max(1, Int((type.box.width / Self.step).rounded(.up)))
            top = [Double](repeating: .infinity, count: count); foot = [Double](repeating: -.infinity, count: count)
            for letter in type.letters {
                for contour in letter.outline {
                    guard var a = contour.last else { continue }
                    for b in contour {
                        let low = min(a.x, b.x) + letter.x - type.box.minX, high = max(a.x, b.x) + letter.x - type.box.minX
                        for c in max(0, min(count - 1, Int(low / Self.step)))...max(0, min(count - 1, Int(high / Self.step))) { top[c] = min(top[c], a.y, b.y); foot[c] = max(foot[c], a.y, b.y) }
                        a = b
                    }
                }
                if let box = letter.picture { for c in 0..<count where (box.minX...box.maxX).contains(type.box.minX + (Double(c) + 0.5) * Self.step - letter.x) { top[c] = min(top[c], box.minY); foot[c] = max(foot[c], box.maxY) } }
            }
        }
    }

    /// Words in rows as wide as `area`, as many as give the largest type,
    /// about its middle. The rows close up as far as their letters let them.
    private static func set(_ words: [(word: PosterLine.Word, block: Block)], in area: CGRect, square: Bool, rightToLeft: Bool) -> [Plan.Spot] {
        guard !words.isEmpty else { return [] }
        let gap = square ? 0.16 : 0.20, inks = words.map { Double($0.block.type.box.width) }, lines = words.map { Skyline($0.block.type) }
        struct Setting { var score = -1.0, rows: [Range<Int>] = [], ems: [Double] = [], feet: [Double] = [], top = 0.0, foot = 0.0 }
        var best = Setting()
        let columns = 180, across = area.width / Double(columns)
        for count in 1...min(9, words.count) {
            let rows = PosterRows.share(inks.map { $0 + gap }, count), widths = rows.map { row in row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1) }
            // No row out of all proportion to the others.
            let least = area.width / (widths.max() ?? 1), ems = widths.map { min(area.width / $0, least * (square ? 1.4 : 2.4)) }
            var feet: [Double] = [], low = -Double.infinity, high = Double.infinity, above = [Double](repeating: -.infinity, count: columns)
            for (r, row) in rows.enumerated() {
                // The row's own skyline, a little wider than it is so that corners keep off one another too.
                var top = [Double](repeating: .infinity, count: columns), foot = [Double](repeating: -.infinity, count: columns), x = (area.width - widths[r] * ems[r]) / 2
                for i in rightToLeft ? row.reversed() : Array(row) {
                    for c in lines[i].top.indices where lines[i].top[c] < .infinity {
                        let from = Int((x + Double(c) * Skyline.step * ems[r]) / across) - 1, to = Int((x + Double(c + 1) * Skyline.step * ems[r]) / across) + 1
                        for k in max(0, from)...min(columns - 1, max(0, to)) { top[k] = min(top[k], lines[i].top[c] * ems[r]); foot[k] = max(foot[k], lines[i].foot[c] * ems[r]) }
                    }
                    x += (inks[i] + gap) * ems[r]
                }
                var y = 0.0
                if r > 0 { y = (0..<columns).reduce(-Double.infinity) { max($0, above[$1] - top[$1]) } + 0.095 * (ems[r] + ems[r - 1]) / 2 }
                feet.append(y)
                for k in 0..<columns { above[k] = max(above[k], foot[k] + y) }
                high = min(high, (top.min() ?? 0) + y); low = max(low, (foot.max() ?? 0) + y)
            }
            let fit = min(1, area.height / max(1, low - high))
            let ink = zip(widths, ems).reduce(0) { $0 + $1.0 * $1.1 * $1.1 } * fit * fit
            let score = ink / pow(max(1, (ems.max() ?? 1) / (ems.min() ?? 1) / 1.8), 0.9)
            if score > best.score { best = Setting(score: score, rows: rows, ems: ems.map { $0 * fit }, feet: feet.map { $0 * fit }, top: high * fit, foot: low * fit) }
        }
        var spots: [Plan.Spot] = []
        for (r, row) in best.rows.enumerated() {
            let em = best.ems[r], y = area.midY - (best.top + best.foot) / 2 + best.feet[r]
            var x = area.midX - (row.reduce(0) { $0 + inks[$1] } + gap * Double(row.count - 1)) * em / 2
            for i in rightToLeft ? row.reversed() : Array(row) {
                let block = words[i].block
                spots.append(spot(words[i].word, block: block, at: PosterPoint(x - block.type.box.minX * em, y), size: em, row: r, plates: all))
                x += (inks[i] + gap) * em
            }
        }
        return spots.sorted { $0.word.id < $1.word.id }
    }

    // MARK: The show

    /// Away quickly, softly home, and home for good: a spring's tail would
    /// keep a word stirring while it is read.
    nonisolated static func glide(_ x: Double) -> Double {
        let t = pow(min(1, max(0, x)), 0.70)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    /// The stage turning from one stop to the next: each plate slides on its
    /// own way, one word on it and the other off it.
    struct Turn {
        var start: Double, span: Double
        /// Which way the plates go: one after another they go all ways.
        var way: Int
        /// How far out the next word sets off, and how far the last one goes, of
        /// all the way off the picture. Where words come soon after one another
        /// they slip only a little out of register, and pale out there: letters
        /// crossing the whole screen at that rate would flash.
        var from = 1.0, to = 1.0
        var ends: Double { start + span }

        /// Where a stop is on plate `plate`, -1 (yet to come) to 1 (gone), and
        /// how much of its ink is there: all of it, if it goes right off.
        func pose(_ plate: Int, at t: Double, goes: Bool) -> (on: Double, there: Double) {
            let on = on(plate, at: t) - (goes ? 0 : 1), reach = goes ? to : from
            return (on * reach, reach >= 1 ? 1 : 1 - Easing.smoothstep((abs(on) - 0.6 * reach) / (1 - 0.6 * reach)))
        }

        /// How far on plate `plate` is, 0 to 1: they close a hair one after the other.
        func on(_ plate: Int, at t: Double) -> Double { glide((t - start - Double(plate) * 0.05 * span) / (0.90 * span)) }

        /// The way plate `plate` goes.
        func along(_ plate: Int) -> PosterPoint {
            let angle = Double(plate) * 2 * .pi / 3 + Double((abs(way) * 5) % 7) * 0.9
            return simd_normalize(PosterPoint(1.35 * cos(angle), sin(angle)))
        }

        /// Where on its plate a stop is: at -1 it has yet to come, at 0 it is
        /// home, at 1 it has gone. Just off the picture at either end.
        func place(_ on: Double, _ plate: Int, _ box: CGRect, _ picture: CGRect) -> CGAffineTransform {
            guard on != 0 else { return .identity }
            let along = along(plate) * (on < 0 ? -1 : 1)
            // One plate comes from nearer than the paper, one from further.
            let size = 1 - Double(plate - 1) * 0.30 * on, last = 1 - Double(plate - 1) * 0.30 * (on < 0 ? -1 : 1)
            let half = PosterPoint(box.width, box.height) / 2 * max(1, last), centre = PosterPoint(box.midX, box.midY)
            let x = along.x > 0 ? (picture.maxX - centre.x + half.x) / along.x : along.x < 0 ? (picture.minX - centre.x - half.x) / along.x : .infinity
            let y = along.y > 0 ? (picture.maxY - centre.y + half.y) / along.y : along.y < 0 ? (picture.minY - centre.y - half.y) / along.y : .infinity
            let to = centre + along * (min(x, y) * 1.04 * abs(on))
            return CGAffineTransform(a: size, b: 0, c: 0, d: size, tx: to.x - centre.x * size, ty: to.y - centre.y * size)
        }
    }

    /// Something printed: an outline, where its plate has it, and in which inks.
    struct Print {
        var path: Path, box: CGRect, place: CGAffineTransform, plates: Plates
        /// How far out its plate is, 0 to 1.
        var off = 0.0
        /// Which of its stop's words it is, where it is one, or the reading of which.
        var spot: Int?
        var opacity = 1.0
        var reads = false
    }

    /// A line's stops in time. The line before and the line after work the
    /// hand-over out of the same two plans.
    struct Show {
        struct Act { var stop: Plan.Stop, comes: Turn, goes: Turn? }
        var acts: [Act] = []
        var still: Bool
        let line: PosterLine, room: PosterRoom

        /// `early`: with no hand-over, the plates may still be seen ahead of
        /// the first word (the ground draws them until the line does).
        init(_ plan: Plan, before: Plan? = nil, after: Plan? = nil, comes: Double?, goes: Double?, exit: Double, early: Bool = true, still: Bool = false) {
            self.still = still; line = plan.line; room = plan.room
            acts = plan.stops.indices.map { i in Act(stop: plan.stops[i], comes: RegisterLayout.turn(plan, i, comes: comes, last: before, early: early), goes: nil) }
            for i in acts.indices.dropFirst() { acts[i - 1].goes = acts[i].comes }
            guard !still, !acts.isEmpty else { return }
            let next = goes.flatMap { goes in after.flatMap { $0.stops.isEmpty ? nil : RegisterLayout.turn($0, 0, comes: goes, last: plan, early: true) } }
            let away = next?.start ?? goes ?? exit
            if let whole = plan.whole, let turn = RegisterLayout.whole(plan, leaves: goes ?? exit, last: goes == nil) {
                acts[acts.count - 1].goes = turn
                acts.append(Act(stop: whole, comes: turn, goes: nil))
            }
            if let next { acts[acts.count - 1].goes = next } else if away.isFinite { acts[acts.count - 1].goes = Turn(start: away, span: 0.42, way: RegisterLayout.way(line, acts.count)) }
        }

        func shows(_ act: Act, at t: Double) -> Bool { t >= act.comes.start && (act.goes.map { t < (still ? $0.start : $0.ends) } ?? true) }

        /// All that is to be printed of a stop, the least first: one outline
        /// for each plate on its way, and one for each colour that stands.
        /// `each`: word by word, where each has a colour of its own.
        func prints(_ act: Act, at t: Double, each: Bool) -> [Print] {
            guard shows(act, at: t) else { return [] }
            let stop = act.stop, picture = room.screen
            var poses = [(on: Double, there: Double)](repeating: (0, 1), count: 3), turn = act.comes
            if !still {
                if t < turn.ends { poses = (0..<3).map { turn.pose($0, at: t, goes: false) } } else if let goes = act.goes, t > goes.start { turn = goes; poses = (0..<3).map { goes.pose($0, at: t, goes: true) } }
            }
            let places = (0..<3).map { turn.place(poses[$0].on, $0, stop.box, picture) }
            let home = places.allSatisfy(\.isIdentity)
            if !each {
                if home { return stop.rests.map { Print(path: $0.path, box: stop.box, place: .identity, plates: $0.plates) } }
                return (0..<3).map { Print(path: stop.sheets[$0], box: stop.box, place: places[$0], plates: 1 << $0, off: abs(poses[$0].on), opacity: poses[$0].there) }
            }
            return stop.spots.indices.flatMap { i -> [Print] in
                let spot = stop.spots[i]
                // (Lights: every word is in all three, or it would not be in its colour.)
                func prints(_ path: Path, _ plates: Plates, reads: Bool) -> [Print] {
                    if home { return [Print(path: path, box: spot.box, place: .identity, plates: plates, spot: i, reads: reads)] }
                    return (0..<3).filter { each || plates & (1 << $0) != 0 }.map { plate in
                        Print(path: path, box: spot.box, place: places[plate], plates: 1 << plate, off: abs(poses[plate].on), spot: i, opacity: poses[plate].there, reads: reads)
                    }
                }
                return prints(spot.path, spot.plates, reads: false) + (spot.reading.map { prints($0, spot.readingPlates, reads: true) } ?? [])
            }
        }
    }

    // MARK: The other voice

    /// How much of its slip an answer keeps, sung: it is never quite in register, as the lead is.
    nonisolated static let astray = 0.24
    /// How long an answer's plates take from the sides of the picture, and off it again.
    nonisolated static let meets = 0.42

    /// A voice behind the lead at `t`: one plate comes from the left and one
    /// from the right. They stop a little short of each other, and a word
    /// closes as it is sung; then each goes on the way it came. On paper it is
    /// in two inks; as lights one of the three comes against the other two.
    /// `until`: when it has to go in any case.
    static func prints(_ one: Plan.Answer, of plan: Plan, at t: Double, until: Double, paper: Bool, still: Bool) -> [Print] {
        let pair = paper ? one.spots[0].plates : all, left: Plates = paper ? 1 << pair.trailingZeroBitCount : 1, right = pair & ~left
        if still {
            // (The time stands at the lead's newest word: it is there with that, until another answers.)
            let now = plan.line.words.last { $0.start <= t }?.id ?? -1
            guard now >= one.answer.after, !plan.answers.contains(where: { $0.answer.id > one.answer.id && $0.answer.after <= now }) else { return [] }
            return one.spots.indices.flatMap { i in [(left, -astray * one.slip), (right, astray * one.slip)].map { Print(path: one.spots[i].path, box: one.spots[i].box, place: CGAffineTransform(translationX: $1, y: 0), plates: $0, spot: i) } }
        }
        let from = one.answer.start - 0.36, leaves = min(one.answer.end + 0.32, until)
        guard t > from, t < leaves + meets else { return [] }
        let picture = plan.room.screen, come = 1 - glide((t - from) / meets), go = glide((t - leaves) / meets)
        // One goes right all the way, one left.
        let reach = (left: 1.02 * (one.box.maxX - picture.minX), right: 1.02 * (picture.maxX - one.box.minX)), off = max(come, go)
        let at = (left: go * reach.right - come * reach.left, right: come * reach.right - go * reach.left)
        return one.spots.indices.flatMap { i -> [Print] in
            let spot = one.spots[i], span = min(0.17, max(0.10, 0.5 * spot.word.length)), apart = (1 - (1 - astray) * glide((t - spot.word.start - 0.05 + span) / span)) * one.slip
            return [(left, at.left - apart), (right, at.right + apart)].map { plates, x in
                Print(path: spot.path, box: spot.box, place: CGAffineTransform(translationX: x, y: 0), plates: plates, off: min(1, off + 0.2 * apart / one.slip), spot: i)
            }
        }
    }

    /// When the whole line comes at its end, if it can then stand a while
    /// (`PosterWhole`); if not, the last word stays until the next line's
    /// first takes over. `last`: no line takes over.
    nonisolated static func whole(_ plan: Plan, leaves: Double, last: Bool) -> Turn? {
        guard let whole = plan.whole else { return nil }
        var turn = Turn(start: PosterWhole.read(plan.line), span: 0.50, way: way(plan.line, plan.stops.count), to: slips)
        turn.from = min(crosses(whole), far(0.28, leaves - turn.ends))
        return PosterWhole.fits(plan.line, from: turn.start, move: turn.span, leaves: leaves, last: last) ? turn : nil
    }

    /// How far a stop may cross: many words are many small letters passing.
    nonisolated static func crosses(_ stop: Plan.Stop) -> Double { min(1, max(0.35, 1.3 - 0.1 * Double(stop.spots.count))) }

    /// The least a plate slips out of register from one word to the next.
    nonisolated static let slips = 0.08

    nonisolated static func way(_ line: PosterLine, _ stop: Int) -> Int { abs(line.seed) * 3 + stop }

    /// When stop `index` of a line comes: in register by the time its first
    /// word is heard. `comes`: when the stage is handed over, and `last`: by
    /// whom.
    nonisolated static func turn(_ plan: Plan, _ index: Int, comes: Double?, last: Plan?, early: Bool) -> Turn {
        let line = plan.line, first = plan.stops[index].spots[0].word, onset = first.start, way = way(line, index)
        // (One that comes on by itself has the time for it, however quick it goes on: a break leads up to it.)
        let before = index > 0 ? onset - line.words[first.id - 1].start : 0.7, alone = index == 0 && comes == nil && early, gap = index + 1 < plan.stops.count && !alone ? plan.stops[index + 1].spots[0].word.start - onset : 0.7
        let ideal = min(0.42, max(0.15, 0.62 * min(gap, before)))
        // However fast they come, the word before has had half its time.
        let start = max(onset - 0.8 * ideal, index > 0 ? onset - before / 2 : comes ?? onset - (early ? 0.28 : 0.04))
        let span = max(onset + min(0.08, 0.2 * ideal), start + 0.12) - start
        // How long it is since anything moved, and until something does.
        let stood: Double
        if index > 0 { stood = before }
        else if let comes { stood = onset - (last.flatMap { whole($0, leaves: comes, last: false)?.ends } ?? last?.line.words.last?.start ?? -.infinity) }
        else { stood = early ? .infinity : 0 }
        let will = first.id + 1 < line.words.count && line.timed ? line.words[first.id + 1].start - onset : 0.35 + max(0, (line.words.last?.end ?? onset) - onset), rest = min(stood, will)
        let from = !early && comes == nil && index == 0 || !plan.crossing[index] ? 0 : min(far(plan.line.timed && plan.stops[index].spots.count > 1 ? 0.28 : 0.65, rest), Easing.smoothstep((span - 0.10) / 0.24), crosses(plan.stops[index]))
        func reach(_ far: Double) -> Double { far > 0.8 ? 1 : slips + (1 - slips) * far }
        return Turn(start: start, span: span, way: way, from: reach(from), to: reach(min(from, Easing.smoothstep((rest - 0.9) / 0.4))))
    }
    /// Right across the picture where it is still for a second about the turn;
    /// else from some of the way.
    private nonisolated static func far(_ least: Double, _ rest: Double) -> Double { least + (1 - least) * Easing.smoothstep((rest - 0.6) / 0.4) }

    // MARK: Drawing

    /// What passes under the menu bar fades out before it.
    private static func shading(_ colour: SIMD3<Double>, _ print: Print, _ room: PosterRoom) -> GraphicsContext.Shading {
        let colour = Color(.sRGB, red: colour.x, green: colour.y, blue: colour.z)
        guard !print.place.isIdentity, room.reach.height > 0, print.box.applying(print.place).minY < 0 else { return .color(colour) }
        let back = print.place.inverted(), top = -0.4 * room.reach.height
        return .linearGradient(Gradient(stops: [0, 0.25, 0.5, 0.75, 1].map { .init(color: colour.opacity(Easing.smoothstep($0)), location: $0) }),
                               startPoint: CGPoint(x: 0, y: top).applying(back), endPoint: CGPoint(x: 0, y: 0).applying(back))
    }

    /// `prints` on paper, in `inks`.
    private static func put(_ prints: [Print], _ inks: [SIMD3<Double>], _ spots: [Plan.Spot], _ room: PosterRoom, in context: GraphicsContext, dry: Bool) {
        for print in prints where print.box.applying(print.place).intersects(room.screen) {
            var copy = context
            // Only plates that are still apart lie on one another; and what crosses the sheet lies over what stands.
            if print.plates.nonzeroBitCount == 1 || !print.place.isIdentity { copy.blendMode = .multiply }
            copy.concatenate(print.place); copy.opacity *= print.opacity
            if !dry { copy.fill(print.path, with: shading(mix(print.plates, inks), print, room)) }
        }
        for (i, spot) in spots.enumerated() { pictures(spot, prints.first { $0.spot == nil || $0.spot == i }, in: context, dry: dry) }
    }

    /// The letters that are pictures: emoji. They are on one plate only.
    private static func pictures(_ spot: Plan.Spot, _ print: Print?, in context: GraphicsContext, dry: Bool) {
        guard !dry, let print, spot.type.letters.contains(where: { $0.picture != nil }) else { return }
        for letter in spot.type.letters {
            guard let box = letter.picture else { continue }
            var copy = context
            copy.concatenate(print.place); copy.opacity *= print.opacity
            copy.draw(Text(letter.text).font(.system(size: max(1, box.width * spot.size * 0.9))), at: CGPoint(x: spot.at.x + (letter.x + box.midX) * spot.size, y: spot.at.y + box.midY * spot.size))
        }
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        // From the hand-over on the next line prints this one's plates with its
        // own: inks mix only on one canvas.
        // And a break has it from its end on.
        if !stage.reduceMotion, after != nil, let goes = stage.goes, stage.time >= goes { return }
        if stage.rests, stage.time >= stage.exitStart { return }
        let t = stage.time
        if !stage.reduceMotion, let before, let comes = stage.comes {
            let show = Show(before, after: here, comes: nil, goes: comes, exit: comes)
            var theirs = PosterPen(context: pen.context, ink: pen.ink, line: before.line, time: t, scale: pen.scale, tiles: pen.tiles, still: false, acts: [:], dry: pen.dry)
            for act in show.acts { ink(show, act, at: t, on: stage, with: &theirs) }
            // (Still being sung, it goes on where the next line leaves it its strip.)
            answer(before, at: t, until: here.answers.isEmpty ? comes : .infinity, paints: stage.paints, with: theirs)
        }
        let show = Show(here, before: before, after: after, comes: stage.comes, goes: stage.goes, exit: stage.exitStart, early: stage.paints != nil, still: stage.reduceMotion)
        for act in show.acts { ink(show, act, at: t, on: stage, with: &pen) }
        answer(here, at: t, until: after == nil && !stage.rests ? stage.exitStart : .infinity, paints: stage.paints, with: pen)
    }

    /// The voices behind the lead.
    private static func answer(_ plan: Plan, at t: Double, until: Double, paints: PosterPaints?, with pen: PosterPen) {
        for one in plan.answers {
            let prints = prints(one, of: plan, at: t, until: until, paper: paints != nil, still: pen.still)
            guard !prints.isEmpty else { continue }
            if let paints { put(prints, inks(paints), one.spots, plan.room, in: pen.context, dry: pen.dry); continue }
            // (A voice of its own: its words have the lyric's colours as a line's have.)
            var line = plan.line
            line.words = one.answer.words; line.timed = true
            var theirs = PosterPen(context: pen.context, ink: pen.ink, line: line, time: t, scale: pen.scale, still: false, dry: pen.dry)
            lights(prints, one.spots, gone: 0, tiles: 0, plan.room, with: &theirs)
        }
    }

    /// How much of a word's tile is there: it comes off just before a break, whose letters wear none.
    private static func worn(_ stage: PosterStage) -> Double { !stage.tiles ? 0 : stage.rests && !stage.reduceMotion ? 1 - Easing.smoothstep((stage.time - stage.exitStart + 0.32) / 0.28) : 1 }

    private static func ink(_ show: Show, _ act: Show.Act, at t: Double, on stage: PosterStage, with pen: inout PosterPen) {
        let prints = show.prints(act, at: t, each: stage.paints == nil)
        guard !prints.isEmpty else { return }
        if let paints = stage.paints { put(prints, inks(paints), act.stop.spots, show.room, in: pen.context, dry: pen.dry); return }
        lights(prints, act.stop.spots, gone: act.goes.map { show.still ? 0 : $0.on(0, at: t) } ?? 0, tiles: worn(stage), show.room, with: &pen)
    }

    /// Without paper the plates are lights that add up to the word's colour,
    /// or for dark letters inks that multiply to it. A word's tile comes up
    /// under it as it is sung, and goes off with one of its plates.
    private static func lights(_ prints: [Print], _ spots: [Plan.Spot], gone: Double, tiles worn: Double, _ room: PosterRoom, with pen: inout PosterPen) {
        let tiles = worn > 0.5, dark = tiles || pen.ink.dark > 0.5
        func plain(_ colour: Color) -> SIMD3<Double> { let c = colour.resolve(in: pen.context.environment); return SIMD3(Double(c.red), Double(c.green), Double(c.blue)) }
        func fill(_ path: Path, _ print: Print, _ shading: GraphicsContext.Shading, _ blend: GraphicsContext.BlendMode, _ opacity: Double = 1) {
            guard print.box.applying(print.place).intersects(room.screen) else { return }
            var copy = pen.context
            copy.blendMode = blend; copy.concatenate(print.place); copy.opacity *= print.opacity * opacity
            pen.fill(path, shading, in: copy)
        }
        var from = 0, words: [(spot: Plan.Spot, own: ArraySlice<Print>)] = []
        while from < prints.count {
            let own = prints[from...].prefix { $0.spot == prints[from].spot && $0.reads == prints[from].reads }
            words.append((spots[prints[from].spot ?? 0], own)); from = own.endIndex
        }
        if worn > 0 {
            for (spot, own) in words where !own[own.startIndex].reads {
                let print = own[own.startIndex + own.count / 2], on: Double = pen.still ? (pen.time >= spot.word.start ? 1 : 0) : Easing.smoothstep((pen.time - spot.word.start + 0.05) / 0.12)
                if on > 0 { fill(spot.tile, print, .color(pen.ink.tileColour), .normal, worn * on * (gone > 0 ? 1 - Easing.smoothstep(print.off / 0.4) : 1)) }
            }
        }
        for (spot, own) in words {
            var coat = pen.coat(spot.word, waiting: 1)
            // A reading is second to its word: there is less light in it.
            let reads = own[own.startIndex].reads, path = reads ? spot.reading ?? Path() : spot.path, much = reads && !tiles ? 0.86 : 1
            if tiles { coat.sample.rest = pen.ink.tileText; coat.sample.sung = pen.ink.tileText; coat.sample.sweeps = false }
            // Carried off before it has been sung to its end, the colour runs on through it.
            coat.sung += (1 - coat.sung) * gone
            if let print = own.first, own.count == 1 {
                pen.fill(path, pen.shading(coat, spot.type) { spot.at + $0 * spot.size }, print.opacity * much)
            } else {
                let sung = plain(coat.sample.sung), rest = plain(coat.sample.rest), crossed = !coat.sample.sweeps || coat.sung >= 1 ? 1 : coat.sung
                for print in own {
                    func tone(_ colour: SIMD3<Double>) -> SIMD3<Double> {
                        (0..<3).filter { print.plates & (1 << $0) != 0 }.map { part($0, of: colour, dark: dark, off: print.off) }.reduce(SIMD3(repeating: dark ? 1 : 0)) { dark ? $0 * $1 : simd_min($0 + $1, SIMD3(repeating: 1)) }
                    }
                    var shade = shading(tone(crossed <= 0 ? rest : sung), print, room)
                    if crossed > 0, crossed < 1 {
                        // The colour is crossing the word (`PosterPen.shading`), on each plate.
                        func colour(_ c: SIMD3<Double>) -> Color { let c = tone(c); return Color(.sRGB, red: c.x, green: c.y, blue: c.z) }
                        let right = pen.line.rightToLeft, at = -0.06 + 1.12 * crossed
                        shade = .linearGradient(Gradient(stops: [.init(color: colour(sung), location: max(0, at - 0.06)), .init(color: colour(rest), location: min(1, at + 0.06))]),
                                                startPoint: CGPoint(x: right ? spot.box.maxX : spot.box.minX, y: 0), endPoint: CGPoint(x: right ? spot.box.minX : spot.box.maxX, y: 0))
                    }
                    fill(path, print, shade, dark ? .multiply : .plusLighter, much)
                }
            }
            if !reads { pictures(spot, own.first, in: pen.context, dry: pen.dry) }
        }
    }

    // MARK: The break

    /// A break in the singing. Nothing holds the plates in register now but the
    /// quiet: each is pushed out by its own part of the music, the lows, the
    /// middle or the highs, as far as that is loud. Each goes in on a letter of
    /// its own until that is as large as the picture and the others are out of it:
    /// three letters of the line on one another, in one ink each, and the colours
    /// they make. One plate after another moves on along the line, to its next
    /// letter. At the end they bring the next line's first word, one each, and
    /// wait apart; a moment before the voice they are flung out again, and with
    /// it the word is there, in register.
    struct Interlude {
        /// One plate's sheet at a moment: which line's stop is on it, and how that lies on the stage.
        struct Leaf {
            var plate: Int, sheet: Int, place: CGAffineTransform, there = 1.0
            /// How far its letters are drawn apart about `focus`: 1 as they are set.
            var spread = 1.0, focus = PosterPoint.zero
            /// The one of its letters that is seen, once it is in on that: the others are out of the picture.
            var only: Int?
            func place(_ box: CGRect) -> CGAffineTransform { CGAffineTransform(translationX: (box.midX - focus.x) * (spread - 1), y: (box.midY - focus.y) * (spread - 1)).concatenating(place) }
        }
        struct Sheet { var plan: Plan, stop: Plan.Stop }
        /// Where a plate rests: a letter's middle, how many times its size, where on the stage that is, and how far the others are from it.
        private struct Look: Equatable { var sheet: Int, focus: PosterPoint, size: Double, at: PosterPoint, spread = 1.0, letter: Int? = nil }

        let rest: PosterRest
        /// The next line's plates are printed on the sheet of paper this break is on.
        let lands: Bool
        /// When it begins: with the break, or once the last answer is over.
        let starts: Double
        /// What stands as the break begins, and what the next line has to give; the first word of that comes last.
        private(set) var sheets: [Sheet] = []
        private(set) var first: Int?
        private let from: Int?, to: Int?, more: Int?
        private var turn: Turn?
        /// Seconds for a plate to go in on its letter and to go on to another, and how long it is on one.
        private static let dives = 2.2, moves = 1.9, stays = 4.5

        init(_ before: Plan?, _ after: Plan?, _ rest: PosterRest) {
            self.rest = rest
            var sheets: [Sheet] = [], from: Int?, to: Int?, first: Int?
            if let before, let last = before.stops.last { from = 0; sheets.append(Sheet(plan: before, stop: RegisterLayout.whole(before, leaves: rest.takes, last: true) == nil ? last : before.whole ?? last)) }
            if let after, let start = after.stops.first { to = sheets.count; first = to! + 1; sheets += [Sheet(plan: after, stop: after.whole ?? start), Sheet(plan: after, stop: start)] }
            // (Where only the last word stood, the rest of its line has letters to give too.)
            if let whole = before?.whole, let before, sheets[0].stop.spots.count < whole.spots.count { more = sheets.count; sheets.append(Sheet(plan: before, stop: whole)) } else { more = nil }
            (self.sheets, self.from, self.to, self.first) = (sheets, from, to, first)
            starts = RegisterLayout.lets(before, rest); lands = rest.paints != nil && before != nil && after != nil
            turn = after.flatMap { $0.stops.isEmpty ? nil : RegisterLayout.turn($0, 0, comes: nil, last: nil, early: lands) }
        }

        private var picture: CGRect { rest.room.screen }
        private var span: Double { rest.gives - starts }
        /// When plate `plate` is given over to the next line, and how long that takes.
        private func hands(_ plate: Int) -> (from: Double, over: Double) {
            guard rest.gives.isFinite else { return (.infinity, 1) }
            // (Ahead of a sheet of paper that comes with the next word: it goes over them.)
            return (rest.gives - min(lands || rest.paints == nil ? 2.8 : 1.5, 0.86 * span) + Double(plate) * min(0.30, 0.09 * span), min(1.25, 0.46 * span))
        }
        /// When a plate sets out for its look `step`: one after another, so that something is always on its way.
        private func sets(_ plate: Int, _ step: Int) -> Double {
            starts + (step == 0 ? (from == nil ? 0.1 + 0.7 * Double(plate) : 0.30 + 0.35 * Double(plate)) : 3.0 + Self.stays * (Double(step - 1) + Double(plate) / 3))
        }
        private func look(_ plate: Int, _ step: Int) -> Look? {
            guard step >= 0 else { return from.map { Look(sheet: $0, focus: middle($0), size: 1, at: middle($0)) } }
            // The next line's letters in the last part, if the break is a long one.
            let far = sets(plate, step) - starts, sheet = from == nil || to != nil && span > 14 && far > 0.6 * span ? to ?? 0 : step > 0 ? more ?? from! : from!
            guard sheets.indices.contains(sheet) else { return nil }
            let letters = sheets[sheet].stop.letters, tall = letters.map { Double($0.box.height) }.max() ?? 1, some = letters.enumerated().map { (index: $0.offset, box: $0.element.box, spot: $0.element.spot) }.filter { letter in
                // (On paper a word of a whole line has two of the inks: a plate goes in on one it has.)
                letter.box.height > 0.42 * tall && (step > 0 || rest.paints == nil || sheets[sheet].stop.spots[letter.spot].plates & (1 << plate) != 0)
            }
            // (An i or an l is only a bar: where there are others, not those.)
            let broad = some.filter { $0.box.width > 0.40 * $0.box.height }, own = broad.count > 2 ? broad : some
            // Each letter once: three of the same on one another are none.
            var known = Set<String>()
            let heads = own.filter { known.insert(sheets[sheet].stop.spots[$0.spot].type.letters[letters[$0.index].index].text).inserted }
            guard !heads.isEmpty else { return nil }
            var chance = SplitMix(seed: abs(rest.before?.seed ?? rest.after?.seed ?? 0) &* 31 &+ step &* 7 &+ plate)
            // One is large, one is half as large, and one between; they lie across one another about the middle.
            let index = heads[(heads.count * plate / 3 + step) % heads.count].index, letter = letters[index].box, high = [0.92, 0.66, 0.46][(plate + step) % 3] * picture.height
            let size = max(1.2, min(high / letter.height, 0.62 * picture.width / letter.width)), angle = Double(plate) * 2 * .pi / 3 + 0.9 * Double(step) + chance.next() * 0.8
            let aside = PosterPoint(cos(angle) * 0.125 * picture.width, sin(angle) * 0.12 * picture.height)
            return Look(sheet: sheet, focus: PosterPoint(letter.midX, letter.midY), size: size, at: PosterPoint(picture.midX, picture.midY) + aside,
                        spread: max(1, min(6, 1.25 * picture.width / (size * max(1, neighbour(letters, letter))))), letter: index)
        }
        /// How far the next letter in the row is, from middle to middle.
        private func neighbour(_ letters: [Plan.Stop.Letter], _ own: CGRect) -> Double {
            letters.map { $0.box }.filter { $0 != own }.map { hypot($0.midX - own.midX, $0.midY - own.midY) }.min() ?? 1e6
        }
        private func middle(_ sheet: Int) -> PosterPoint { PosterPoint(sheets[sheet].stop.box.midX, sheets[sheet].stop.box.midY) }
        /// It never quite stands: nearer all the time, and a little aside.
        private func drifting(_ look: Look, _ plate: Int, _ since: Double) -> Look {
            var look = look
            guard look.size > 1 else { return look }
            look.size *= exp(0.022 * since)
            look.at += PosterPoint(sin(0.41 * since + Double(plate) * 2.1), sin(0.33 * since + Double(plate) * 1.3)) * (0.030 * picture.height * Easing.smoothstep(since / 3))
            return look
        }
        private static func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * t * (t * (6 * t - 15) + 10) }
        private static func place(_ look: Look) -> CGAffineTransform { CGAffineTransform(a: look.size, b: 0, c: 0, d: look.size, tx: look.at.x - look.focus.x * look.size, ty: look.at.y - look.focus.y * look.size) }

        /// How far the inks have come up to what they are apart, as the plates part.
        var opened: Double { Easing.smoothstep((rest.time - starts) / min(1.9, 0.5 * span)) }
        /// How much of the break is there: none as it begins and as it ends.
        var here: Double { min(Easing.smoothstep((rest.time - starts) / min(0.9, 0.35 * span)), rest.gives.isFinite ? Easing.smoothstep(rest.left / min(1.0, 0.4 * span)) : 1) }
        /// How far the music has pushed a plate out: the lows are the first one's, the highs the last one's.
        private func lean(_ plate: Int) -> PosterPoint {
            let loud = rest.voice([0.04, 0.42, 0.85][plate]), way = Turn(start: 0, span: 1, way: abs((rest.before ?? rest.after)?.seed ?? 0)).along(plate)
            return way * (here * loud * 0.13 * picture.height)
        }

        /// Every plate's sheets at this moment, the least first.
        func leaves() -> [Leaf] {
            if rest.reduceMotion { return still() }
            return (0..<3).flatMap { plate -> [Leaf] in
                let t = rest.time, lean = lean(plate), hands = hands(plate)
                var leaves: [Leaf] = []
                // As loud as its part of the music is, so much larger it is too.
                let large = 1 + 0.12 * here * rest.voice([0.10, 0.48, 0.90][plate])
                func leaf(_ look: Look) -> Leaf { var look = look; if look.size > 1 { look.size *= 1 + (large - 1) * min(1, look.size - 1) }; return Leaf(plate: plate, sheet: look.sheet, place: Self.place(look), spread: look.spread, focus: look.focus, only: look.letter) }
                // The letter it is on, or on its way to. (None it could not rest on before the end.)
                var step = -1
                while sets(plate, step + 1) <= t, sets(plate, step + 1) + (step < 0 ? 0.6 : Self.moves + 0.8) < hands.from { step += 1 }
                let on = step < 0 ? 0 : t - sets(plate, step), over = step == 0 && from != nil ? Self.dives : Self.moves
                let now = look(plate, step).map { drifting($0, plate, on) }, was = step >= 0 ? look(plate, step - 1).map { drifting($0, plate, step > 0 ? t - sets(plate, step - 1) : 0) } : nil
                let u = Self.ease(on / over), out = Self.ease((t - hands.from) / hands.over)
                if let now {
                    if step == 0, was != nil, on < over {
                        // In on a letter: that is what it turns about from the first.
                        var mid = now
                        mid.size = exp(log(now.size) * u); mid.at = now.focus + (now.at - now.focus) * u; mid.spread = 1 + (now.spread - 1) * u; mid.letter = nil
                        leaves.append(leaf(mid))
                    } else if step >= 0, on < over {
                        // On to the next: one letter goes off as the other comes, the way the line runs.
                        var way = was.map { $0.sheet == now.sheet ? $0.focus - now.focus : PosterPoint(1, 0) } ?? PosterPoint(-1, 0)
                        way = simd_length(way) > 1 ? simd_normalize(way) : PosterPoint(1, 0)
                        let across: Double = abs(way.x) * Double(picture.width), down: Double = abs(way.y) * 1.3 * Double(picture.height)
                        way *= 1.1 * (across + down)
                        for (look, much) in [(was, u), (now, u - 1)] {
                            guard let look else { continue }
                            var one = leaf(look)
                            one.place = one.place.concatenating(CGAffineTransform(translationX: way.x * much, y: way.y * much)); leaves.append(one)
                        }
                    } else { leaves.append(leaf(now)) }
                }
                if out > 0 {
                    // It carries its letter off, and what is on it next in.
                    let way = (turn ?? Turn(start: 0, span: 1, way: 1)).along(plate) * (out * 1.1 * hypot(picture.width, picture.height))
                    leaves = out >= 1 ? [] : leaves.map { leaf in var leaf = leaf; leaf.place = leaf.place.concatenating(CGAffineTransform(translationX: way.x, y: way.y)); leaf.there *= 1 - Easing.smoothstep((out - 0.3) / 0.65); return leaf }
                    // (On the paper of the next line the ground prints that itself.)
                    if let turn, let first, lands || rest.paints == nil {
                        // Three of the word, apart and coming slowly nearer; then, faster and faster, back out the way they came.
                        // (The stage is empty for a moment, and the voice has all three on it at once: the line's own entrance.)
                        let last = min(0.46, 0.3 * span), flung = pow(max(0, 1 - rest.left / last), 2.6), waits = 0.17 + 0.05 * min(1, rest.left / 2)
                        // On paper there is no gap: they are where the line's own entrance has them as that takes over.
                        let meets = turn.pose(plate, at: rest.gives, goes: false), near = lands ? Easing.smoothstep(1 - rest.left / 0.8) : 0
                        let on = lands ? -1.05 + (1.05 - waits + (waits + min(-0.02, meets.on)) * near) * out : -1.05 + (1.05 - waits) * out * (1 - flung)
                        leaves.append(Leaf(plate: plate, sheet: first, place: turn.place(on, plate, sheets[first].stop.box, picture), there: lands ? 1 + (meets.there - 1) * Easing.smoothstep(1 - rest.left / 0.3) : 1))
                    }
                }
                let push = CGAffineTransform(translationX: lean.x, y: lean.y)
                return leaves.map { leaf in var leaf = leaf; leaf.place = leaf.place.concatenating(push); return leaf }
            }
        }

        /// Reduce Motion: what stood pales and goes; before a song one look of the plates, that comes and goes.
        private func still() -> [Leaf] {
            let ends = rest.gives.isFinite ? Easing.smoothstep(rest.left / min(1.6, 0.4 * rest.span)) : 1
            return (0..<3).compactMap { plate in
                if let from { return Leaf(plate: plate, sheet: from, place: .identity, there: (1 - 0.6 * Easing.smoothstep(rest.since / 2.5)) * ends) }
                return look(plate, 0).map { Leaf(plate: plate, sheet: $0.sheet, place: Self.place($0), there: 0.6 * Easing.smoothstep(rest.since / 2.5) * ends, spread: $0.spread, focus: $0.focus, only: $0.letter) }
            }
        }
    }

    /// The same numbers every time.
    private struct SplitMix {
        private var state: UInt64
        init(seed: Int) { state = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) * 0x1p-53
        }
    }

    /// When the plates let go: as the break begins, or when the last answer is over.
    nonisolated static func lets(_ before: Plan?, _ rest: PosterRest) -> Double {
        guard let last = before?.answers.map({ $0.answer.end + 0.32 }).max(), last > rest.takes else { return rest.takes }
        return min(last, rest.takes + 0.35 * min(rest.span, 8))
    }

    /// Over the wallpaper the plates are lights, or inks if the letters are dark. In a mix whose
    /// layouts paint they are inks on the paper: throughout between two lines; ahead of the first
    /// and behind the last that comes over the letters, and goes from under them.
    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let rest = RegisterSway.follow(rest), show = Interlude(before, after, rest), t = rest.time, dark = pen.ink.dark > 0.5, leaves = show.leaves()
        if let before, !rest.reduceMotion { answer(before, at: t, until: show.starts, paints: rest.paints, with: pen) }
        var paper = CGRect.null
        if rest.paints != nil {
            if show.lands { paper = rest.room.picture.insetBy(dx: -99, dy: -99) }
            else if before != nil { let gone = min(1, max(0, (t - rest.takes - 0.10) / PosterGround.move)); if gone < 1 { paper = sheet(rest.reduceMotion ? 1 : 1 - gone, leaving: true, rest.room.picture) } }
            else if let after, !rest.reduceMotion { paper = sheet(min(1, max(0, (t - after.line.start + PosterGround.move + 0.12) / PosterGround.move)), leaving: false, rest.room.picture) }
        }
        if let paints = rest.paints, !paper.isNull, !paper.isEmpty {
            var copy = pen.context
            if !show.lands { copy.clip(to: Path(paper)) }
            let inks = inks(paints)
            for leaf in leaves {
                let sheet = show.sheets[leaf.sheet]
                fill(leaf, sheet, { (leaf.only != nil ? all : $0.reads ? $1.readingPlates : $1.plates) & (1 << leaf.plate) != 0 }, inks[leaf.plate], .multiply, 1, rest.room, in: copy, dry: pen.dry)
                if leaf.plate == 1 { pictures(leaf, sheet, in: copy, dry: pen.dry) }
            }
            if show.lands { return }
        }
        var over = pen.context
        if !paper.isNull, !paper.isEmpty { over.clip(to: Path(paper), options: .inverse) }
        for leaf in leaves {
            let sheet = show.sheets[leaf.sheet], theirs = PosterPen(context: pen.context, ink: pen.ink, line: sheet.plan.line, time: leaf.sheet == 0 && before != nil ? t : .infinity, scale: pen.scale)
            // All the words of one colour in one path.
            var at = 0
            let spots = sheet.stop.spots
            while at < spots.count {
                let sample = theirs.coat(spots[at].word, waiting: 1).sample, own = sample.sweeps ? sample.sung : sample.rest
                var to = at + 1
                while to < spots.count { let next = theirs.coat(spots[to].word, waiting: 1).sample; guard (next.sweeps ? next.sung : next.rest) == own else { break }; to += 1 }
                let plain = own.resolve(in: pen.context.environment), colour = part(leaf.plate, of: SIMD3(Double(plain.red), Double(plain.green), Double(plain.blue)), dark: dark, off: rest.reduceMotion ? 0 : show.opened * 0.3, least: 0.62 + 0.16 * show.opened, calm: rest.reduceMotion ? 0 : min(1, show.opened)), span = at..<to
                for reads in [false, true] where !reads || spots[at..<to].contains(where: { $0.reading != nil }) {
                    fill(leaf, sheet, { letter, _ in letter.reads == reads && span.contains(letter.spot) }, colour, dark ? .multiply : .plusLighter, reads ? 0.86 : 1, rest.room, in: over, dry: pen.dry)
                }
                at = to
            }
            if leaf.plate == 1 { pictures(leaf, sheet, in: over, dry: pen.dry) }
        }
    }

    /// The letters `has` picks of a plate's sheet, as one outline in one colour.
    private static func fill(_ leaf: Interlude.Leaf, _ sheet: Interlude.Sheet, _ has: ((spot: Int, reads: Bool), Plan.Spot) -> Bool, _ colour: SIMD3<Double>, _ blend: GraphicsContext.BlendMode, _ much: Double, _ room: PosterRoom, in context: GraphicsContext, dry: Bool) {
        var path = Path()
        for (index, letter) in sheet.stop.letters.enumerated() where leaf.only == nil || leaf.only == index {
            let spot = sheet.stop.spots[letter.spot], reads = letter.index >= spot.said, place = leaf.place(letter.box), box = letter.box.applying(place)
            guard box.intersects(room.screen), has((letter.spot, reads), spot) else { continue }
            let curves = sheet.plan.curves[spot.word.id], own = reads ? curves.reading : curves.word, index = reads ? letter.index - spot.said : letter.index
            guard own.indices.contains(index) else { continue }
            let em = reads ? spot.size * spot.readingSize : spot.size, at = reads ? spot.at + spot.readingAt * spot.size : spot.at
            path.addPath(own[index], transform: CGAffineTransform(a: em, b: 0, c: 0, d: em, tx: at.x, ty: at.y).concatenating(place))
        }
        guard !path.isEmpty, leaf.there > 0.004, !dry else { return }
        var copy = context
        copy.blendMode = blend; copy.opacity *= leaf.there * much
        copy.fill(path, with: .color(Color(.sRGB, red: colour.x, green: colour.y, blue: colour.z)))
    }

    /// Emoji are on one plate only, and small ones: none as large as the picture.
    private static func pictures(_ leaf: Interlude.Leaf, _ sheet: Interlude.Sheet, in context: GraphicsContext, dry: Bool) {
        guard leaf.place.a < 3 else { return }
        for spot in sheet.stop.spots { pictures(spot, Print(path: Path(), box: spot.box, place: leaf.place, plates: all, opacity: leaf.there), in: context, dry: dry) }
    }

    // MARK: The paper

    static func under(_ line: Int, _ paints: PosterPaints) -> OKLab { paints.paper }

    /// The sheet: up from the foot of the screen, and on out at the top.
    nonisolated static func sheet(_ here: Double, leaving: Bool, _ picture: CGRect) -> CGRect {
        let on = Easing.smoothstep(leaving ? 1 - here : here), edge = picture.maxY - picture.height * on
        return leaving ? CGRect(x: picture.minX, y: picture.minY, width: picture.width, height: edge - picture.minY) : CGRect(x: picture.minX, y: edge, width: picture.width, height: picture.maxY - edge)
    }

    static func ground(_ here: Plan, before: Plan?, on ground: PosterGround, in context: inout GraphicsContext) {
        let paper = ground.paints.paper, picture = ground.room.picture
        if ground.reduceMotion { context.fill(Path(picture), with: .color(paper.colour.opacity(ground.here))); return }
        let sheet = sheet(ground.here, leaving: ground.leaving, picture)
        context.fill(Path(sheet), with: .color(paper.colour))
        // A line nothing hands the stage to is first drawn as it is sung: until
        // then its plates come in here, just as it has them.
        let onset = here.line.start
        // (In a break between two lines that has them already: `rest`.)
        guard ground.comes == nil, !ground.leaving, ground.time < onset, ground.time > onset - 0.5, ground.rest.map({ $0.before == nil || $0.after == nil }) ?? true else { return }
        let show = Show(here, comes: nil, goes: nil, exit: .infinity), tint = Perceptual.sRGB(paper)
        guard let act = show.acts.first else { return }
        var copy = context
        if ground.here < 1 { copy.clip(to: Path(sheet)) }
        put(show.prints(act, at: ground.time, each: false), inks(ground.paints).map { pointwiseMin(SIMD3(repeating: 1), $0 / tint) }, act.stop.spots, show.room, in: copy, dry: false)
    }
}

/// The music as something heavy follows it: softly away and softly home. As it
/// is heard a kick is there from one frame to the next, and moved letters as
/// large as these with a jerk.
@MainActor
private enum RegisterSway {
    private static var takes = Double.nan, time = 0.0, bands: [Double] = [], speeds: [Double] = []

    static func follow(_ rest: PosterRest) -> PosterRest {
        guard rest.hears, !rest.reduceMotion else { return rest }
        let gone = rest.time - time
        if takes != rest.takes || bands.count != rest.bands.count || gone < -0.2 || gone > 0.5 {
            (takes, time, bands, speeds) = (rest.takes, rest.time, rest.bands, [Double](repeating: 0, count: rest.bands.count))
        } else if gone > 0 {
            let steps = max(1, Int((gone * 120).rounded(.up))), step = gone / Double(steps), quick = 2 * Double.pi * 3.6
            for _ in 0..<steps { for i in bands.indices { speeds[i] += (quick * quick * (rest.bands[i] - bands[i]) - 2 * quick * speeds[i]) * step; bands[i] += speeds[i] * step } }
            time = rest.time
        }
        var rest = rest
        rest.bands = bands
        return rest
    }
}
