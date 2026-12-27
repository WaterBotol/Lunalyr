import SwiftUI
import simd

/// Slant: the line runs uphill across the screen, and rows of the same words
/// slide past above and below it, faint, each the other way from the one
/// before. (The owner, 27 Dec 2026: "i like that layout ... that has the main
/// line in a diagonal and moving less opaque lines on the sides", "i want it
/// as a proper layout as well".)
///
/// The rows are belts, and the voice drives them: every word sung throws them
/// on by a letter or two, and they creep while nothing is. Where the line goes
/// on every row is thrown a whole screen along, the sung one with them: the old
/// words out at one end and the new in at the other, close behind.
/// They take the colour of the word being sung. Letters, and no outlines.
///
/// Every row is as tall as the others and as long as the screen is wide: the
/// typeface gives way, not its size (`FlowType`). A line too long for that is
/// sung a few words at a time.
enum SlantLayout: PosterLayout {
    static let timing = LyricComposition.slant.posterTiming!
    static let restShare = 0.078

    /// Away at once, softly home, and home for good.
    nonisolated static func glide(_ x: Double) -> Double {
        let t = pow(min(1, max(0, x)), 0.62)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    // MARK: The plan

    struct Plan {
        struct Spot {
            var word: PosterLine.Word, type: PosterType
            /// Where its baseline starts, along the row from its middle, and an em.
            var x: Double, size: Double
        }
        /// A few words that stand on the slope together.
        struct Row {
            var spots: [Spot]
            /// Its length and a capital's height.
            var long: Double, tall: Double
            /// All of it as one outline, along the row from its middle, for the belts; and its letters, with where each begins and ends.
            var belt: Path, letters: [(path: Path, from: Double, to: Double)]
            var start: Double { spots.first?.word.start ?? 0 }
        }
        var line: PosterLine, room: PosterRoom
        var rows: [Row]
        /// How steep it is, in radians, and how far apart the rows are.
        var angle: Double, pitch: Double
    }

    /// The slope, by the screen's own shape: steeper where a chorus is sung.
    nonisolated static func angle(_ room: PosterRoom, loud: Bool) -> Double {
        min(0.36, max(0.085, atan((loud ? 0.34 : 0.235) * room.screen.height / max(1, room.screen.width))))
    }
    nonisolated static func tall(_ room: PosterRoom, loud: Bool) -> Double {
        (loud ? 0.150 : 0.124) * (room.screen.width * room.screen.height).squareRoot() * (0.72 + 0.28 * room.share)
    }

    /// Between two words, in capitals' heights, at a width of the typeface.
    private static func gap(_ width: Double, _ square: Bool) -> Double { square ? 0.24 : 0.17 + 0.24 * width / 100 }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let square = line.words.contains { LyricScript.keepsSyllables($0.text) }, loud = line.loud
        let types = line.words.map { FlowType($0.text.uppercased(), tracking: square ? 0.02 : 0) }
        let angle = angle(room, loud: loud), tall = tall(room, loud: loud), wide = room.wide.width * 0.97 / cos(angle)
        let ratio = wide / tall, weight = 880.0, extent = FlowType.extent(types)
        // (A script with a typeface of its own is as wide as it is, and so are its spaces.)
        func gap(_ width: Double, _ square: Bool) -> Double { line.rightToLeft ? 0.40 : Self.gap(width, square) }
        func long(_ words: Range<Int>, _ width: Double) -> Double { words.reduce(0) { $0 + types[$1].wide(weight: weight, width: width) } + gap(width, square) * Double(words.count - 1) }

        // As few rows as can be read: none pressed below `least`, and none gone again before it was taken in.
        let least = 41.0, n = line.words.count
        var rows: [Range<Int>] = n == 0 ? [] : [0..<n]
        if n > 1 {
            for count in 1...n {
                let set = PosterRows.phrases(line, (0..<n).map { types[$0].wide(weight: weight, width: least) + gap(least, square) }, count, least: 0.6)
                rows = set
                if set.allSatisfy({ long($0, least) <= 1.2 * ratio }) { break }
            }
        }
        let made = rows.map { words -> Plan.Row in
            // As wide as the slope, by the typeface; what is short even at its widest is larger, and no more than that.
            var low = 34.0, high = 112.0
            for _ in 0..<14 { let middle = (low + high) / 2; if long(words, middle) < ratio { low = middle } else { high = middle } }
            let width = (low + high) / 2, length = long(words, width), size = min(1.12, ratio / length) * tall
            var spots: [Plan.Spot] = [], x = -length * size / 2, belt = Path(), letters: [(path: Path, from: Double, to: Double)] = []
            for i in line.rightToLeft ? words.reversed() : Array(words) {
                let type = types[i].at(weight: weight, width: width), em = size / type.cap
                spots.append(.init(word: line.words[i], type: type, x: x - type.box.minX * em, size: em))
                x += type.box.width * em + gap(width, square) * size
            }
            for spot in spots {
                for letter in spot.type.letters where !letter.outline.isEmpty {
                    var path = Path()
                    for contour in letter.outline { path.addLines(contour.map { CGPoint(x: spot.x + ($0.x + letter.x) * spot.size, y: $0.y * spot.size + size / 2) }); path.closeSubpath() }
                    belt.addPath(path); letters.append((path, path.boundingRect.minX, path.boundingRect.maxX))
                }
            }
            return Plan.Row(spots: spots.sorted { $0.word.id < $1.word.id }, long: length * size, tall: size, belt: belt, letters: letters)
        }
        return Plan(line: line, room: room, rows: made, angle: angle, pitch: tall * (0.30 + extent.rise + extent.drop))
    }

    // MARK: The move

    /// From one row of words to the next.
    struct Move {
        var start: Double, span: Double
        func done(_ time: Double, still: Bool) -> Double { still ? (time >= start + span * 0.5 ? 1 : 0) : glide((time - start) / span) }
    }
    /// How `plan`'s row `i` comes on. `from`: when the stage is handed to its line.
    static func comes(_ plan: Plan, _ i: Int, from: Double?) -> Move {
        let onset = plan.rows[i].start
        guard i > 0 else {
            let start = from ?? plan.line.start - 0.30
            return Move(start: start, span: min(0.40, max(0.20, onset + 0.02 - start)))
        }
        let before = plan.rows[i - 1].spots.last?.word.start ?? onset - 0.5, lead = min(0.32, max(0.10, 0.52 * (onset - before)))
        return Move(start: onset - lead, span: max(0.20, lead + 0.02))
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.rows.isEmpty, stage.fades > 0.004 else { return }
        let t = stage.time, still = stage.reduceMotion, moves = here.rows.indices.map { comes(here, $0, from: stage.comes) }
        let last = stage.goes.map { goes in after.flatMap { $0.rows.isEmpty ? nil : comes($0, 0, from: goes) } ?? Move(start: goes, span: 0.32) }
        // One slope for both lines while the one gives way to the other.
        var angle = here.angle
        if let before, stage.comes != nil { angle = before.angle + (angle - before.angle) * moves[0].done(t, still: still) }
        if let after, let last { angle += (after.angle - angle) * last.done(t, still: still) }
        let along = PosterPoint(cos(angle), -sin(angle)), across = PosterPoint(sin(angle), cos(angle)), middle = here.room.middle
        let screen = here.room.screen, level: Double = screen.width * cos(angle), upright: Double = screen.height * sin(angle), reach: Double = (level + upright) / 2
        pen.context.opacity *= stage.fades

        // The colour of the word being sung, for the belts.
        func tint(_ row: Plan.Row) -> Color {
            let spot = row.spots.last { $0.word.start <= t } ?? row.spots[0]
            return pen.coat(spot.word, steps: 0).sample.sung
        }
        for (i, row) in here.rows.enumerated() {
            let come = moves[i].done(t, still: still), go = (i + 1 < moves.count ? moves[i + 1] : last)?.done(t, still: still) ?? 0
            guard come > 0, go < 1 else { continue }

            // The belts: on by a letter or two with every word, and creeping. They hold still while they are thrown out.
            let period = row.long + row.tall * 0.62, colour = tint(row), forth = here.line.rightToLeft ? -1.0 : 1.0
            if still, go > 0 { continue }
            let out = i + 1 < moves.count ? moves[i + 1].start : last?.start ?? .infinity, now = min(t, out), lands = moves[i].start + moves[i].span
            var ride = still ? 0 : 0.10 * row.tall * max(0, now - lands)
            if !still { for spot in row.spots { let since = now - max(spot.word.start, lands - 0.04); if since > 0 { ride += 0.85 * row.tall * (1 - exp(-13 * since)) } } }
            // (A break is its three dots. The owner, 28 Dec 2026: "maybe slant doesnt need a billion dots lol".)
            for k in here.line.rest ? [] : [-2, -1, 1, 2] {
                // (The sung row goes to the left, or for a script that is read that way to the right: its first word comes first.)
                let way = (k % 2 == 0 ? -1.0 : 1.0) * forth, far = abs(k) == 1 ? 1.0 : 0.72, y = Double(k) * here.pitch
                // It lands with the end of its words at the screen's edge, so that none of them is cut where the old ones end.
                let at: Double = way * (reach - row.long / 2 - 0.3 * row.tall + ride * far), whole: Double = 2 * reach + 1.7 * row.tall, thrown: Double = way * whole * ((come - 1) + go)
                var belt = pen.context
                belt.concatenate(CGAffineTransform(a: along.x, b: along.y, c: across.x, d: across.y, tx: middle.x + across.x * y, ty: middle.y + across.y * y))
                belt.opacity *= abs(k) == 1 ? 0.24 : 0.12
                let turns: Double = (at + reach + period / 2) / period
                var x: Double = at - turns.rounded(.down) * period
                while x - period / 2 < reach {
                    let place = x + thrown
                    if !pen.dry, !(come < 1 && way * (x - at) > 0.5 * period), place + period / 2 > -reach, place - period / 2 < reach {
                        belt.translateBy(x: place, y: 0)
                        let shade = here.room.belowMenuBar(colour, origin: middle + across * y + along * place, along: along, across: across)
                        if go > 0, x - row.long / 2 < -reach || x + row.long / 2 > reach {
                            // Only what was to be seen of it.
                            var seen = Path()
                            for letter in row.letters where x + letter.to > -reach && x + letter.from < reach { seen.addPath(letter.path) }
                            belt.fill(seen, with: shade)
                        } else { belt.fill(row.belt, with: shade) }
                        belt.translateBy(x: -place, y: 0)
                    }
                    x += period
                }
            }

            let ends = reach + row.long / 2 + row.tall, slide = still ? 0 : forth * ends * ((1 - come) - go)
            for spot in row.spots {
                let since = t - spot.word.start, sung = still ? 0 : line(sung: since, here.line.timed)
                // Sung, it is a little large in its first frame and a little above its place, and there within a fifth of a second.
                // (Never into the next word, which is as faint as a belt.)
                let long = spot.type.box.width * spot.size, large = 1 + min(0.16, 0.34 * row.tall / max(1, long)) * sung, mid = spot.x + spot.type.box.midX * spot.size, hop = -0.11 * row.tall * sung
                pen.word(spot.type, spot.word, waiting: 0.30, em: spot.size) { p in
                    let q = PosterPoint(mid + slide + (spot.x + p.x * spot.size - mid) * large, (p.y * spot.size + row.tall / 2) * large + hop)
                    return middle + along * q.x + across * q.y
                }
            }
        }
    }

    /// How far a word still is from its place, 1 to 0, so long after it was sung.
    private static func line(sung since: Double, _ timed: Bool) -> Double {
        guard timed, since > -0.05 else { return 0 }
        return 1 - Easing.smoothstep(pow(min(1, (since + 0.05) / 0.20), 0.6))
    }
}
