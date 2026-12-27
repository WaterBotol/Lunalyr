import CoreText
import QuartzCore
import SwiftUI
import simd

/// Fine Print: the big word is made of small ones. The whole line is set
/// tiny and hair thin, over and over, on a sheet that never moves; where the
/// word being sung lies over it the small letters are bold and in its
/// colour. The word slides on, the letters stay. At its end the line is
/// there whole, and the next one's sheet comes in behind its first word.
///
/// The sheet is two pictures of one tile, thin and bold, the same letters in
/// the same places. A frame draws the thin one faintly and the bold one
/// clipped to the word's outline: nothing is set, and no point is moved.
///
/// What goes with the words is the same sheet, laid open in other ways. A
/// reading is a second outline as wide as its word, which slides over the sheet
/// the other way and stops under it. A voice behind the lead is the sheet
/// turned about: rows of it are printed bold from side to side, and its
/// letters are what is left blank in them. In a break the eye goes down into
/// the line until a letter is larger than the screen, and every row of small
/// print is as bold as the music has it (`rest`).
enum FinePrintLayout: PosterLayout {
    static let timing = LyricComposition.finePrint.posterTiming!
    static let restShare = 0.085
    nonisolated static let sets: PosterSets = .all

    struct Plan {
        /// A word of big type at rest, in points on the stage; `size` is an em of it, across and down.
        struct Word { var word: PosterLine.Word, type: PosterType, at: PosterPoint, size: PosterPoint, path: Path, box: CGRect }
        /// What stands on the sheet at one time: a word, a few quick ones, or the whole line.
        struct Stop {
            var words: [Word], box: CGRect, turn: Turn
            /// The words' romanisations, each as wide as its word, and where the words end above them, where they are in one row.
            var readings: [Word] = [], edge = Double.infinity, rows = 1
            /// For a break: the middle of each letter, along one row and back along the next, and how tall they are.
            var path: [PosterPoint] = [], tall = 1.0
        }
        /// Rows of the sheet from side to side of the screen with a voice's words left blank in them.
        struct Band { var line: PosterLine, words: [Word], frame: CGRect, opens: Double, shuts: Double }
        var bands: [Band] = []
        var line: PosterLine
        var stops: [Stop], whole: Stop
        /// The line where nothing moves (Reduce Motion): clear of every voice that answers it.
        var still: Stop
        var sheet: Sheet
        var start: Double, timed: Bool
        var room: PosterRoom
    }

    /// The sheet moves on to a stop: from when, for how long, and which way
    /// the words go (one screen on; -1, 0 is to the left).
    struct Turn: Equatable {
        var start: Double, span: Double, way: PosterPoint
        /// Which way the readings go: against the words, or where those come from above or below, along the line.
        var counter: PosterPoint { way.x != 0 ? PosterPoint(-way.x, 0) : PosterPoint(way.y > 0 ? 1 : -1, 0) }
        /// Away quickly and softly home, and home for good at its end: a
        /// spring's tail would keep the word stirring while it is read.
        func done(_ time: Double) -> Double {
            let x = min(1, max(0, (time - start) / span)), u = pow(x, 0.7)
            return u * u * u * (u * (6 * u - 15) + 10)
        }
    }

    // MARK: Setting

    /// How much of the move to a word is over when it is sung.
    static let ahead = 0.66

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let area = CGSize(width: room.wide.width * (line.loud ? 0.995 : 0.95), height: room.block.height)
        let face = PosterFace.named("HelveticaNeue-CondensedBlack")
        let types = line.words.map { PosterType.set($0.text.uppercased(), face, tracking: LyricRuns.writtenWithoutSpaces($0.text) ? 0 : -0.004, curve: 10) }
        let reads = line.words.map { word in word.reading.map { PosterType.set($0.uppercased(), face, tracking: -0.002, curve: 10) } }
        // Large enough to be read, and fine enough for the smallest letters it has to draw.
        let high = room.screen.height, all = rows(types, reads, area), least = all.rows.map { -$0.top * $0.em }.min() ?? 100
        let pitch = max(6, min(high * 0.0155, max(high * 0.0095, 9, least / 7.5)).rounded())
        let bands = line.answers.map { band($0, of: line, on: pitch, room) }
        /// The words `group` in their places, while the stage has them: over a voice that answers in that time.
        func stop(_ group: Range<Int>, _ from: Double, _ to: Double) -> Plan.Stop {
            let words = Array(line.words[group]), set = Array(types[group]), read = Array(reads[group])
            guard let top = bands.filter({ $0.opens < to && $0.shuts > from }).map(\.frame.minY).min() else { return block(Self.rows(set, read, area), words, set, read, on: pitch, line, room) }
            let gap = 2 * pitch, over = CGRect(x: room.block.minX, y: room.block.minY, width: room.block.width, height: top - gap - room.block.minY)
            return block(Self.rows(set, read, CGSize(width: area.width, height: over.height)), words, set, read, on: pitch, line, room, in: over)
        }
        let done = line.words.last.map { $0.start + max(0.22, min(0.5, $0.length * 0.46)) } ?? line.start
        let whole = stop(line.words.indices, line.timed ? done : line.start, .infinity)
        // One after another they come from the right, from above, from the left and from below; a new line from where lines run to.
        let on = line.rightToLeft ? -1.0 : 1, ways = [PosterPoint(-on, 0), PosterPoint(0, 1), PosterPoint(on, 0), PosterPoint(0, -1)]
        var stops: [Plan.Stop] = []
        /// (Rows with readings between them pass one another only from side to side.)
        func way(_ i: Int, _ stop: Plan.Stop, _ last: Plan.Stop?) -> PosterPoint {
            let way = ways[i % 4]
            return way.y != 0 && line.reads && (stop.rows > 1 || (last?.rows ?? 1) > 1) ? ways[i % 4 == 1 ? 0 : 2] : way
        }
        if line.timed {
            let groups = shared(line)
            for (i, group) in groups.enumerated() {
                let start = line.words[group.lowerBound].start, before = i > 0 ? start - line.words[groups[i - 1].lowerBound].start : 0.7
                let stands = i + 1 < groups.count ? line.words[groups[i + 1].lowerBound].start - start : 0.6
                // Not while the last quick word of those before is only just sung, and home a tenth of a second in.
                var span = min(0.40, max(0.18, 0.68 * min(before, stands))), lead = ahead * span
                if i > 0 {
                    let gap = start - line.words[group.lowerBound - 1].start
                    lead = min(lead, gap * (gap < 0.3 ? 0.4 : 0.5)); span = min(span, (lead + 0.1) / 0.9)
                }
                var stop = group.count == line.words.count ? whole : stop(group, start - lead, i + 1 < groups.count ? line.words[groups[i + 1].lowerBound].start : line.end + 0.6)
                stop.turn = Turn(start: start - lead, span: span, way: way(i, stop, stops.last))
                stops.append(stop)
            }
        }
        var last = whole
        if line.timed { last.turn = Turn(start: done, span: 0.42, way: way(stops.count, whole, stops.last)) }
        else { last.turn = Turn(start: line.start - ahead * 0.4, span: 0.4, way: ways[0]) }
        if !line.timed { stops = [last] }
        var still = last
        if !bands.isEmpty { still = stop(line.words.indices, -.infinity, .infinity); still.turn = last.turn }
        return Plan(bands: bands, line: line, stops: stops, whole: last, still: still, sheet: Sheet(line, pitch: pitch), start: line.start, timed: line.timed, room: room)
    }

    /// The words that stand together: each alone, but where they come faster
    /// than they could be read in passing two or three share the sheet.
    static func shared(_ line: PosterLine) -> [Range<Int>] {
        let one: Double = line.real(1), final: Double = (line.words.last?.start ?? 0) / one + 0.34, n = line.words.count
        var starts: [Double] = line.words.map { $0.start / one }
        starts.append(max(line.end / one, final))
        var best = [Double](repeating: .infinity, count: n + 1), cut = [Int](repeating: 0, count: n + 1)
        best[0] = 0
        for end in 1...max(1, n) {
            for from in max(0, end - 4)..<end {
                let short = max(0, 0.36 - (starts[end] - starts[from])) / 0.06
                let cost = best[from] + 0.35 * (Double(end - from - 1) + short * short)
                if cost < best[end] { best[end] = cost; cut[end] = from }
            }
        }
        var groups: [Range<Int>] = [], end = n
        while end > 0 { groups.insert(cut[end]..<end, at: 0); end = cut[end] }
        return groups
    }

    /// A row of a block: its words, points to an em, how far over and under
    /// the baseline it goes (ems, down is more), and how wide it is.
    /// `read`: how tall its readings are, in the same ems.
    private struct Row { var words: Range<Int>, em: Double, top: Double, foot: Double, width: Double, read = 0.0 }
    /// How tall it stands: to the flat top of its letters (a T's), over
    /// which round ones reach a little, or to all it has (É, a whole character).
    private static func head(_ type: PosterType) -> Double {
        let top = type.box.minY
        var flat = 0.0
        for letter in type.letters { for contour in letter.outline { for i in contour.indices {
            let a = contour[i], b = contour[(i + 1) % contour.count]
            if a.y < top + 0.03, abs(a.y - b.y) < 0.0005, abs(a.x - b.x) > 0.05 { flat = min(flat, a.y) }
        } } }
        return max(0.3, flat < 0 ? -flat : abs(-top - type.cap) < 0.04 ? type.cap : -top)
    }
    private static func square(_ types: [PosterType]) -> Bool { types.contains { $0.letters.contains { LyricRuns.writtenWithoutSpaces($0.text) } } }
    private static func space(_ types: [PosterType]) -> Double { square(types) ? 0.10 : 0.19 }

    /// Words in rows of one width, as large as the room holds them.
    private static func rows(_ types: [PosterType], _ reads: [PosterType?], _ area: CGSize) -> (rows: [Row], gap: Double) {
        let space = space(types), most = square(types) ? 1.4 : 4.0
        var best: (score: Double, rows: [Row], gap: Double) = (-1, [], 0)
        for count in 1...min(8, max(1, types.count)) {
            let ranges = PosterRows.share(types.map { $0.box.width + space }, count)
            let widths = ranges.map { row in row.reduce(0) { $0 + types[$1].box.width } + space * Double(row.count - 1) }
            // Square characters stay near one size, so they stay one weight.
            let least = area.width / (widths.max() ?? 1)
            var rows = zip(ranges, widths).map { row, wide in
                Row(words: row, em: min(area.width / wide, least * most), top: row.map { -head(types[$0]) }.min() ?? -0.7, foot: row.map { types[$0].box.maxY > 0.04 ? types[$0].box.maxY : 0 }.max() ?? 0, width: wide)
            }
            for r in rows.indices {
                // As tall as they are when as wide as their words, within reason.
                let fits = rows[r].words.compactMap { i in reads[i].map { types[i].box.width * $0.cap / $0.box.width } }
                if let least = fits.min() { rows[r].read = min(-rows[r].top * (types.count == 1 ? 0.44 : 0.36), max(-rows[r].top * 0.17, least / 0.74)) }
            }
            let gap = area.width * 0.013, high = rows.reduce(0) { $0 + ($1.foot - $1.top + ($1.read > 0 ? $1.read + 0.05 : 0)) * $1.em } + gap * Double(rows.count - 1), fit = min(1, area.height / high)
            for r in rows.indices { rows[r].em *= fit }
            let inked = rows.reduce(0) { $0 + $1.width * ($1.foot - $1.top) * $1.em * $1.em }, uneven = (rows.map(\.em).max() ?? 1) / (rows.map(\.em).min() ?? 1)
            let score = inked / pow(max(1, uneven / 2.2), 1.2)
            if score > best.score { best = (score, rows, gap * fit) }
        }
        return (best.rows, best.gap)
    }

    /// The rows in their places in the room, each as tall as so many rows of
    /// small type: no letter is cut along the top or the foot of a word.
    private static func block(_ set: (rows: [Row], gap: Double), _ words: [PosterLine.Word], _ types: [PosterType], _ reads: [PosterType?], on pitch: Double, _ line: PosterLine, _ room: PosterRoom, in area: CGRect? = nil) -> Plan.Stop {
        let space = space(types), origin = room.screen.minY, area = area ?? room.block
        // As wide as they were, a few hundredths taller or shorter.
        let rows = set.rows, gap = max(1, (set.gap / pitch).rounded()) * pitch
        var tall = rows.map { max(2, (-$0.top * $0.em / pitch).rounded()) * pitch }
        func feet() -> [Double] { zip(rows, tall).map { ($0.foot * $1 / -$0.top / pitch).rounded(.up) * pitch } }
        // A reading is its own rows of small type tall, one row under its word.
        func under() -> [Double] { zip(rows, tall).map { $0.read > 0 ? max(2, ($0.read * $1 / -$0.top / pitch).rounded()) * pitch : 0 } }
        func high() -> Double { tall.reduce(0, +) + feet().reduce(0, +) + under().reduce(0) { $0 + ($1 > 0 ? $1 + pitch : 0) } + gap * Double(rows.count - 1) }
        while high() > area.height, let most = tall.indices.max(by: { tall[$0] < tall[$1] }), tall[most] > 3 * pitch { tall[most] -= pitch }
        let foot = feet(), read = under()
        var out: [Plan.Word] = [], readings: [Plan.Word] = [], edge = Double.infinity, y = origin + ((area.midY - high() / 2 - origin) / pitch).rounded() * pitch
        for (r, row) in rows.enumerated() {
            let base = y + tall[r], wide = row.width * row.em, size = PosterPoint(row.em, tall[r] / -row.top)
            var x = 0.0
            for i in row.words {
                let type = types[i], left = line.rightToLeft ? room.middle.x + wide / 2 - x - type.box.width * row.em : room.middle.x - wide / 2 + x
                out.append(outlined(type, words[i], at: PosterPoint(left - type.box.minX * row.em, base), size: size))
                if let reading = reads[i] {
                    let wide = type.box.width * row.em, down = read[r] / reading.cap, across = min(1.3 * down, wide / reading.box.width)
                    readings.append(outlined(reading, words[i], at: PosterPoint(left + (wide - reading.box.width * across) / 2 - reading.box.minX * across, base + foot[r] + pitch + read[r]), size: PosterPoint(across, down)))
                }
                x += (type.box.width + space) * row.em
            }
            if read[r] > 0 { edge = base + foot[r] + pitch / 2 }
            y = base + foot[r] + gap + (read[r] > 0 ? read[r] + pitch : 0)
        }
        var path: [PosterPoint] = []
        for (r, base) in Set(out.map(\.at.y)).sorted().enumerated() {
            var row: [PosterPoint] = []
            for word in out where word.at.y == base {
                let middle: Double = word.type.box.midY
                for letter in word.type.letters { row.append(word.at + PosterPoint(letter.x + letter.advance / 2, middle) * word.size) }
            }
            row.sort { $0.x < $1.x }
            path += (r % 2 == 1) == line.rightToLeft ? row : row.reversed()
        }
        return Plan.Stop(words: out, box: (out + readings).dropFirst().reduce(out.first?.box ?? .zero) { $0.union($1.box) }, turn: Turn(start: 0, span: 0.4, way: .zero), readings: readings, edge: rows.count == 1 ? edge : .infinity, rows: rows.count,
                         path: path, tall: out.map { Double($0.box.height) }.sorted().dropFirst(out.count / 2).first ?? 1)
    }

    private static func outlined(_ type: PosterType, _ word: PosterLine.Word, at: PosterPoint, size: PosterPoint) -> Plan.Word {
        var path = Path()
        for letter in type.letters { for contour in letter.outline {
            path.addLines(contour.map { CGPoint(x: at.x + ($0.x + letter.x) * size.x, y: at.y + $0.y * size.y) })
            path.closeSubpath()
        } }
        return .init(word: word, type: type, at: at, size: size, path: path, box: CGRect(x: at.x + type.box.minX * size.x, y: at.y + type.box.minY * size.y, width: type.box.width * size.x, height: type.box.height * size.y))
    }

    /// A voice behind the lead: at the foot of the room, in letters as wide as
    /// the face has them, so that its few words go right across it.
    private static func band(_ answer: PosterLine.Answer, of line: PosterLine, on pitch: Double, _ room: PosterRoom) -> Plan.Band {
        var voice = line
        voice.words = answer.words; voice.answers = []
        voice.timed = answer.words.count < 2 || answer.words.contains { $0.start > answer.start + 0.01 }
        let wide = room.wide.width * 0.94, high = room.screen.height, space = 0.42
        var types: [PosterType] = [], cap = 0.0
        for width in [150.0, 128, 108, 92, 76, 60, 44] {
            types = answer.words.map { PosterType.set($0.text.uppercased(), PosterFace.display(weight: 900, width: width), tracking: 0.02) }
            cap = min(high * 0.15, wide / (types.reduce(0) { $0 + $1.box.width / $1.cap } + space * Double(types.count - 1)))
            if cap >= high * 0.095 { break }
        }
        let rows = max(3, (cap / pitch).rounded()), tall = rows * pitch, origin = room.screen.minY
        let top = origin + ((room.block.maxY - tall - 2 * pitch - origin) / pitch).rounded(.down) * pitch
        // What is left of the width goes between the letters, and more of it between the words.
        let inks = types.map { $0.box.width / $0.cap * tall }, gaps = types.reduce(0) { $0 + Double(max(0, $1.letters.count - 1)) }, joints = Double(types.count - 1)
        // (Not where a script joins its letters, or sets marks over and under them.)
        let plain = types.allSatisfy { type in type.letters.allSatisfy { letter in letter.text.unicodeScalars.allSatisfy { $0.value < 0x0530 || (0x1E00...0x1FFF).contains($0.value) || $0.value >= 0x2E80 } } }
        let left = max(0, wide - inks.reduce(0, +) - joints * space * tall), each = plain ? min(0.34 * tall, left / max(1, gaps + 2 * joints)) : 0
        let full = inks.reduce(0, +) + joints * (space * tall + 2 * each) + gaps * each
        var x = room.middle.x - full / 2
        let words = types.indices.map { i -> Plan.Word in
            var type = types[i]
            let size = tall / type.cap
            for k in type.letters.indices { type.letters[k].x += Double(k) * each / size }
            type.box.size.width += Double(max(0, type.letters.count - 1)) * each / size
            let wide = type.box.width * size, from = line.rightToLeft ? 2 * room.middle.x - x - wide : x
            x += wide + space * tall + 2 * each
            return outlined(type, answer.words[i], at: PosterPoint(from - type.box.minX * size, top + pitch + tall), size: PosterPoint(size, size))
        }
        return .init(line: voice, words: words, frame: CGRect(x: room.screen.minX, y: top, width: room.screen.width, height: tall + 2 * pitch), opens: answer.start - 0.20, shuts: answer.end + 0.22)
    }

    // MARK: Moving

    /// The stops a line makes in the time it has, how it comes and how it goes.
    struct Way {
        var stops: [Plan.Stop]
        /// The turn it comes on by (nil: by itself), and the one it leaves by.
        var into: Turn?, away: Turn?
        var starts: Double, leaves: Double
    }

    /// The turn from one line to the next, the same for both: as its first
    /// word would have it, but not before the stage lets go of the last.
    static func turn(to plan: Plan, from comes: Double) -> Turn {
        var turn = plan.stops[0].turn
        let end = max(plan.start + 0.06, min(turn.start + turn.span, plan.start + 0.14))
        turn.start = max(turn.start, comes)
        turn.span = max(0.1, end - turn.start)
        return turn
    }

    static func way(_ plan: Plan, after: Plan?, on stage: PosterStage) -> Way {
        let away = stage.goes.map { goes in after.map { turn(to: $0, from: goes) } ?? Turn(start: goes, span: 0.3, way: plan.stops[0].turn.way) }
        var way = Way(stops: plan.stops, into: stage.comes.map { turn(to: plan, from: $0) }, away: away, starts: plan.start - 0.04, leaves: away?.start ?? stage.exitStart)
        // Under Reduce Motion nothing slides: the line stands whole, and its words go bold as they are sung.
        if stage.reduceMotion { way.stops = [plan.still]; return way }
        // With no line before it, it comes in from the side all the same: a break has gone out at the other.
        if way.into == nil { way.into = Turn(start: plan.start - 0.12, span: 0.22, way: plan.stops[0].turn.way) }
        // The whole line at its end, if there is time to see it.
        let whole = plan.whole.turn
        if plan.timed, plan.stops.count > 1, PosterWhole.fits(plan.line, from: whole.start, move: whole.span, leaves: way.leaves, last: away == nil) { way.stops.append(plan.whole) }
        return way
    }

    /// From one line's words to the next one's, in widths of the screen.
    static let apart = 1.09

    /// The part of the screen that is this line's sheet, from side to side.
    /// Between two lines one takes over from the other where the one's words
    /// end and the other's begin.
    static func share(_ way: Way, in plan: Plan, on stage: PosterStage) -> (low: Double, high: Double) {
        let screen = plan.room.screen, over = (apart - 1) / 2
        var low = screen.minX, high = screen.maxX
        if stage.reduceMotion { return stage.time < way.starts ? (low, low) : (low, high) }
        func edge(_ turn: Turn) -> Double { let gone = apart * turn.done(stage.time) - over; return turn.way.x < 0 ? screen.maxX - screen.width * gone : screen.minX + screen.width * gone }
        if let turn = way.into { if turn.way.x < 0 { low = edge(turn) } else { high = edge(turn) } }
        if let turn = way.away { if turn.way.x < 0 { high = min(high, edge(turn)) } else { low = max(low, edge(turn)) } }
        return (max(low, screen.minX), min(high, screen.maxX))
    }

    /// How far a stop is off its place, and how strongly it is there.
    /// `read`: the same for its readings.
    struct Pose: Equatable { var off: PosterPoint, opacity: Double, read = PosterPoint.zero }

    static func pose(of index: Int, _ way: Way, in plan: Plan, on stage: PosterStage) -> Pose {
        let time = stage.time, screen = plan.room.screen, far = PosterPoint(screen.width * apart, screen.height * 1.05)
        func done(_ turn: Turn) -> Double { stage.reduceMotion ? (time >= turn.start ? 1 : 0) : turn.done(time) }
        var pose = Pose(off: .zero, opacity: stage.reduceMotion && time < way.starts ? 0 : stage.fades)
        if index > 0 || way.into != nil {
            let turn = index > 0 ? way.stops[index].turn : way.into!, u = done(turn)
            if u <= 0 { pose.opacity = 0 }
            pose.off -= turn.way * far * (1 - u); pose.read -= turn.counter * far * (1 - u)
        }
        if let turn = index + 1 < way.stops.count ? way.stops[index + 1].turn : way.away {
            let u = done(turn)
            if u >= 1 { pose.opacity = 0 }
            pose.off += turn.way * far * u; pose.read += turn.counter * far * u
        }
        return pose
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard let first = here.stops.first, !first.words.isEmpty else { return }
        let way = way(here, after: after, on: stage), screen = here.room.screen, time = stage.time
        let sheet = here.sheet.pictures(scale: pen.scale)
        after?.sheet.warm(scale: pen.scale)

        // Over a bright picture the thin letters step back, and the word is given more body.
        let bright = brightness(pen), fill = fill(pen)
        // The strip the menu bar lies on stays clear; what passes under it goes row by row.
        let pitch = here.sheet.pitch, reach = here.room.reach.height, head = screen.minY + (reach * 0.6 / pitch).rounded(.up) * pitch
        let dim = max(0, min(3, Int((screen.minY + reach - head) / pitch)))
        thin(sheet, here, way, level: 0.25 - 0.17 * bright, head: head, on: stage, with: &pen)

        let open = CGRect(x: screen.minX, y: head, width: screen.width, height: screen.maxY - head)
        // Rows printed for a voice behind the lead are its own.
        let shown = here.bands.map { printed($0, at: stage) }.filter { !$0.isEmpty }
        for index in way.stops.indices {
            let pose = pose(of: index, way, in: here, on: stage), words = way.stops[index].words
            guard pose.opacity > 0.004 else { continue }
            // What comes on by itself is bold as it comes; quick words that share the sheet, as each is sung.
            func early(_ word: Plan.Word) -> Bool { !here.timed || word.word.id == words[0].word.id }
            func tiled(_ word: Plan.Word) -> Double { !pen.tiles ? 0 : early(word) || (pen.still && time >= word.word.start) ? 1 : pen.still ? 0 : Easing.smoothstep((time - word.word.start + 0.05) / 0.12) }
            if pen.tiles {
                // Tiles first, so that none lies on the word beside it; each as much larger than its word as leaves a gap.
                let more = -pitch * (words.count > 1 ? 0.4 : 1)
                for word in words {
                    let box = word.box.offsetBy(dx: pose.off.x, dy: pose.off.y).insetBy(dx: more, dy: more).intersection(open)
                    if !box.isEmpty { pen.fill(Path(box), .color(pen.ink.tileColour), pose.opacity * tiled(word)) }
                }
            }
            let edge = way.stops[index].edge
            for (word, off, reads) in words.map({ ($0, pose.off, false) }) + way.stops[index].readings.map({ ($0, pose.read, true) }) {
                // What passes a reading from above or below is cut off where that begins.
                let there = reads || off.y == 0 || edge == .infinity ? open : CGRect(x: open.minX, y: open.minY, width: open.width, height: max(0, edge - open.minY))
                let box = word.box.offsetBy(dx: off.x, dy: off.y).intersection(there)
                guard !box.isEmpty else { continue }
                let coat = pen.coat(word.word, waiting: words.contains { $0.word.id == word.word.id && early($0) } ? 1 : 0.3), at = word.at + off
                func put(_ p: PosterPoint) -> PosterPoint { at + p * word.size }
                let shading = !reads && tiled(word) > 0.5 ? .color(pen.ink.tileText) : pen.shading(coat, word.type, put)
                guard !pen.dry else { continue }
                var ink = pen.context
                ink.opacity *= pose.opacity * coat.waiting
                for band in shown { ink.clip(to: Path(band), options: .inverse) }
                for letter in word.type.letters {
                    // An emoji is itself.
                    guard let box = letter.picture else { continue }
                    let low = put(PosterPoint(letter.x + box.minX, box.minY)), high = put(PosterPoint(letter.x + box.maxX, box.maxY))
                    ink.draw(Text(letter.text).font(.system(size: max(1, (high.y - low.y) * 0.9))), at: CGPoint(x: (low.x + high.x) / 2, y: (low.y + high.y) / 2))
                }
                let letters = pen.dance == nil ? word.path : pen.moving(word.path).reduce(into: Path()) { $0.addPath($1.path) }
                // Only the outline moves: the letters under it are where they always are.
                func print(_ part: CGRect, _ strength: Double) {
                    let part = box.intersection(part)
                    guard !part.isEmpty else { return }
                    var ink = ink
                    ink.opacity *= strength
                    ink.clip(to: Path(part))
                    ink.translateBy(x: off.x, y: off.y)
                    ink.clip(to: letters)
                    ink.translateBy(x: -off.x, y: -off.y)
                    var body = ink
                    body.opacity *= fill
                    body.fill(Path(part), with: shading)
                    lay(sheet, sheet.bold, shading, over: part, in: ink, from: screen.origin)
                }
                for row in 0..<dim { print(CGRect(x: open.minX, y: head + Double(row) * pitch, width: open.width, height: pitch), Double(row + 1) / Double(dim + 1)) }
                print(CGRect(x: open.minX, y: head + Double(dim) * pitch, width: open.width, height: screen.maxY - head - Double(dim) * pitch), 1)
            }
        }
        for band in here.bands { answer(band, sheet, fill: fill, from: screen.origin, at: stage, with: pen) }
    }

    private static func brightness(_ pen: PosterPen) -> Double { Easing.smoothstep((pen.ink.backdrop - 0.08) / 0.3) }
    private static func fill(_ pen: PosterPen) -> Double { 0.42 + 0.12 * brightness(pen) }

    /// How much of a band is printed: from the side lines begin at, and so it goes again.
    static func printed(_ band: Plan.Band, at stage: PosterStage) -> CGRect {
        let on = stage.ease(from: band.opens, over: 0.26), off = stage.ease(from: band.shuts, over: 0.34), frame = band.frame
        guard on > off else { return .null }
        let from = band.line.rightToLeft ? 1 - on : off, to = band.line.rightToLeft ? 1 - off : on
        return CGRect(x: frame.minX + frame.width * from, y: frame.minY, width: frame.width * (to - from), height: frame.height)
    }

    private static func answer(_ band: Plan.Band, _ sheet: Sheet.Pictures, fill: Double, from origin: CGPoint, at stage: PosterStage, with pen: PosterPen) {
        let printed = printed(band, at: stage)
        guard !printed.isEmpty, stage.fades > 0.004, !pen.dry else { return }
        let voice = PosterPen(context: pen.context, ink: pen.ink, line: band.line, time: pen.time, scale: pen.scale, still: pen.still)
        var letters = Path()
        for word in band.words { letters.addPath(word.path) }
        let inOrder = band.words.sorted { $0.box.minX < $1.box.minX }
        for (i, word) in inOrder.enumerated() {
            // Each word has the rows about it, half way to the next.
            let from = i == 0 ? band.frame.minX : (inOrder[i - 1].box.maxX + word.box.minX) / 2, to = i + 1 == inOrder.count ? band.frame.maxX : (word.box.maxX + inOrder[i + 1].box.minX) / 2
            let part = CGRect(x: from, y: band.frame.minY, width: to - from, height: band.frame.height).intersection(printed)
            guard !part.isEmpty else { continue }
            let coat = voice.coat(word.word, waiting: 0.40)
            let shading = voice.shading(coat, word.type) { word.at + $0 * word.size }
            var ink = pen.context
            ink.opacity *= stage.fades * coat.waiting
            ink.clip(to: Path(part))
            ink.clip(to: letters, options: .inverse)
            var body = ink
            body.opacity *= fill
            body.fill(Path(part), with: shading)
            lay(sheet, sheet.bold, shading, over: part, in: ink, from: origin)
        }
    }

    /// The thin sheet, over all of the picture but its top strip and, softly, its foot, where the title and the corner cards are.
    private static func thin(_ sheet: Sheet.Pictures, _ here: Plan, _ way: Way, level: Double, head: Double, on stage: PosterStage, with pen: inout PosterPen) {
        let screen = here.room.screen, share = share(way, in: here, on: stage), tall = screen.maxY - head
        let there = stage.fades * (way.into == nil ? stage.ease(from: way.starts, over: 0.3) : 1)
        guard share.high - share.low > 0.5, there > 0.004, !pen.dry else { return }
        let ink = pen.ink.sample(slot: 0.5, seed: UInt64(abs(pen.line.seed))).rest, box = CGRect(x: share.low, y: head, width: share.high - share.low, height: tall)
        let reach = here.room.reach.height, foot = reach > 0 ? 0.0 : level
        let fades = Gradient(stops: [.init(color: ink.opacity(0), location: 0), .init(color: ink.opacity(level), location: here.room.stage.height * 0.06 / tall),
                                     .init(color: ink.opacity(level), location: 1 - 0.95 * reach / tall), .init(color: ink.opacity(foot), location: 1 - 0.25 * reach / tall)])
        var context = pen.context
        context.opacity *= there
        context.clip(to: Path(box))
        for band in here.bands.map({ printed($0, at: stage) }) where !band.isEmpty { context.clip(to: Path(band), options: .inverse) }
        lay(sheet, sheet.light, .linearGradient(fades, startPoint: CGPoint(x: 0, y: head), endPoint: CGPoint(x: 0, y: screen.maxY)), over: box, in: context, from: screen.origin)
    }

    /// A tile's picture over and over, where it touches `box`.
    private static func lay(_ sheet: Sheet.Pictures, _ picture: Image, _ shading: GraphicsContext.Shading, over box: CGRect, in context: GraphicsContext, from origin: CGPoint) {
        var picture = context.resolve(picture)
        picture.shading = shading
        let size = sheet.size
        for row in Int(((box.minY - origin.y) / size.height).rounded(.down))...Int(((box.maxY - origin.y) / size.height).rounded(.down)) {
            for column in Int(((box.minX - origin.x) / size.width).rounded(.down))...Int(((box.maxX - origin.x) / size.width).rounded(.down)) {
                context.draw(picture, in: CGRect(x: origin.x + Double(column) * size.width, y: origin.y + Double(row) * size.height, width: size.width, height: size.height))
            }
        }
    }

    // MARK: A break

    private static var mass = SwellLayout.Mass()

    /// The eye over a block of type: what of it is where on the screen, and how many times its size it is seen.
    struct Eye {
        var at: PosterPoint, over: PosterPoint, scale: Double
        func place(_ p: PosterPoint) -> PosterPoint { over + (p - at) * scale }
        func place(_ box: CGRect) -> CGRect { let p = place(PosterPoint(box.minX, box.minY)); return CGRect(x: p.x, y: p.y, width: box.width * scale, height: box.height * scale) }
    }

    /// How far into the line the eye is, 0 to 1: down in the first seconds of a break, and up again in the last ones.
    static func depth(_ rest: PosterRest) -> Double {
        let down = min(3.0, 0.42 * rest.span), up = min(2.6, 0.45 * rest.span), out = off(rest.span)
        let most = Easing.smoothstep((rest.span - 1.2) / 4)
        return most * Easing.smoothstep(rest.since / down) * (rest.gives.isFinite ? Easing.smoothstep((rest.left - out * 0.6) / up) : 1)
    }
    /// How long the line takes to go out at the side at the end.
    private static func off(_ span: Double) -> Double { min(0.62, 0.35 * span) }
    /// How far it is out, 0 to 1: the first half of the move the next line comes in by.
    static func out(_ rest: PosterRest) -> Double {
        guard rest.gives.isFinite else { return 0 }
        return pow(max(0, 1 - rest.left / off(rest.span)), 2.6)
    }

    /// Letter after letter along the line, never standing: `since` seconds after it went in.
    static func eye(_ stop: Plan.Stop, in room: PosterRoom, since: Double, depth: Double) -> Eye {
        let screen = room.screen, middle = PosterPoint(screen.midX, screen.midY), path = stop.path
        guard !path.isEmpty else { return Eye(at: middle, over: middle, scale: 1) }
        let s = max(0, since) / 3.1, k = Int(s), u = s - Double(k)
        // To the end and back again.
        func point(_ i: Int) -> PosterPoint { let round = max(1, 2 * path.count - 2), at = i % round; return path[at < path.count ? at : round - at] }
        // (From the first letter it sets out, and does not come from the last one.)
        let a = k == 0 ? point(0) : point(k - 1), b = point(k), c = point(k + 1), d = point(k + 2)
        // (Piece by piece: older compilers give up on the whole of it.)
        let two: PosterPoint = b * 2, step: PosterPoint = c - a, straight: PosterPoint = two + step * u
        let a2: PosterPoint = a * 2, b5: PosterPoint = b * 5, c4: PosterPoint = c * 4, bent: PosterPoint = a2 - b5 + c4 - d
        let b3: PosterPoint = b * 3, c3: PosterPoint = c * 3, turned: PosterPoint = b3 - a - c3 + d
        let bend: PosterPoint = bent * (u * u), turn: PosterPoint = turned * (u * u * u), sum: PosterPoint = straight + bend + turn
        let at: PosterPoint = sum * 0.5
        // A letter is a little taller than the screen, now more, now less.
        let slow: Double = 0.40 * sin(since * 0.21 - 0.5), quick: Double = 0.12 * cos(since * 0.34)
        let near: Double = 1.35 * Double(screen.height) / max(1, stop.tall) * exp(slow - quick)
        return Eye(at: at, over: at + (middle - at) * depth, scale: exp(depth * log(max(1.2, near))))
    }

    /// How bold the small rows are from the top of the picture to its foot, each with its own part of the music.
    static func rows(_ count: Int, voice: (Double) -> Double) -> [Double] {
        (0..<max(1, count)).map { row in
            // Low at the foot and high at the top, and no row quite like the ones beside it.
            let slot = 1 - (Double(row) + 0.5) / Double(max(1, count)), own = (0.618034 * Double(row)).truncatingRemainder(dividingBy: 1)
            return min(1, max(0, 1.7 * voice(min(1, max(0, slot * 0.8 + own * 0.2)))))
        }
    }

    /// One shade a row, with a hard edge between two of them.
    private static func ruled(_ colour: Color, _ rows: [Double], _ screen: CGRect, _ pitch: Double, _ shade: (Double, Double) -> Double) -> GraphicsContext.Shading {
        var stops: [Gradient.Stop] = []
        for (row, plays) in rows.enumerated() {
            let from = Double(row) / Double(rows.count), to = Double(row + 1) / Double(rows.count), ink = colour.opacity(shade(plays, (from + to) / 2 * pitch * Double(rows.count)))
            stops.append(.init(color: ink, location: from)); stops.append(.init(color: ink, location: to))
        }
        return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: 0, y: screen.minY), endPoint: CGPoint(x: 0, y: screen.minY + pitch * Double(rows.count)))
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let near = before ?? after, !near.stops.isEmpty else { return }
        if rest.reduceMotion {
            guard let still = SwellLayout.stands(rest) else { return }
            let time = rest.before == nil ? still.line.start - 0.03 : still.time
            var quiet = PosterPen(context: pen.context, ink: pen.ink, line: still.line, time: time, scale: pen.scale, still: true)
            quiet.context.opacity *= still.opacity; quiet.dry = pen.dry
            return draw(near, before: nil, after: nil, on: PosterStage(time: time, line: still.line, before: nil, after: nil, comes: still.line.start - 1, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: true), with: &quiet)
        }
        mass.follow(rest, 3.0)
        let mass = mass, voice = { (slot: Double) in mass.voice(slot) }
        let views = views(before, after, on: rest), screen = rest.room.screen, out = out(rest), depth = depth(rest)
        guard let at = views.lastIndex(where: { rest.time >= $0.comes }) else { return }
        let side = (after ?? near).stops[0].turn.way, last = views[at], done = at > 0 ? Turn(start: last.comes, span: 2.8, way: side).done(rest.time) : 1
        // The one before still on its way out, as from any word to the next, only slowly.
        let same = at > 0 && !last.next, way = same ? PosterPoint(0, 1) : side, far = way * PosterPoint(screen.width * apart, screen.height * apart)
        if done < 1 { view(views[at - 1], depth: depth, off: far * done, sheet: same ? .all : .until(done), left: side.x < 0, rest, voice, pen) }
        view(last, depth: depth, off: far * (done - 1) + side * PosterPoint(screen.width * apart, 0) * out, sheet: done < 1 ? (same ? .none : .from(done)) : .until(out), left: side.x < 0, rest, voice, pen)
        if let before { let sheet = before.sheet.pictures(scale: pen.scale); for band in before.bands { answer(band, sheet, fill: fill(pen), from: before.room.screen.origin, at: still(before, rest), with: pen) } }
        if rest.left < 6 { after?.sheet.warm(scale: pen.scale) }
    }

    /// The line before as its own view has it.
    private static func still(_ plan: Plan, _ rest: PosterRest) -> PosterStage {
        PosterStage(time: rest.time, line: plan.line, before: nil, after: nil, comes: nil, goes: nil, exitStart: .infinity, room: rest.room, reduceMotion: rest.reduceMotion)
    }

    /// What of a line stands on the sheet as a break takes it over.
    static func left(_ plan: Plan, _ rest: PosterRest) -> Plan.Stop {
        var stage = still(plan, rest)
        stage.exitStart = rest.takes
        return way(plan, after: nil, on: stage).stops.last!
    }

    /// What the eye goes over in a break, and from when: the words the line
    /// was left with, in a long one then the whole line, and at last the next.
    struct View { var plan: Plan, stop: Plan.Stop, comes: Double, stands: Bool, next: Bool }
    static func views(_ before: Plan?, _ after: Plan?, on rest: PosterRest) -> [View] {
        guard let before else { return after.map { [View(plan: $0, stop: $0.whole, comes: rest.takes, stands: false, next: true)] } ?? [] }
        let left = left(before, rest), turns = after != nil && rest.gives.isFinite && rest.span > 13 ? rest.gives - min(14, max(6.5, 0.4 * rest.span)) : rest.gives
        var views = [View(plan: before, stop: left, comes: rest.takes, stands: true, next: false)]
        let whole = rest.takes + max(9, min(16, 3.1 * Double(left.path.count)))
        if left.words.count < before.whole.words.count, whole < turns - 9 { views.append(View(plan: before, stop: before.whole, comes: whole, stands: true, next: false)) }
        if let after, turns < rest.gives { views.append(View(plan: after, stop: after.whole, comes: turns, stands: false, next: true)) }
        return views
    }

    /// How much of the screen a sheet has while another comes or goes (as in
    /// `share`): that before the edge between them, or that beyond it, which is
    /// so much of its way across. None: it is there already.
    private enum Share { case none, all, until(Double), from(Double) }

    /// One of them: its sheet, and the block of its words as the eye has it.
    /// `stands`: it was there before, all of it bold; the letters of a line
    /// still to come go bold as the eye goes into them. `left`: sheets go out at the left.
    private static func view(_ view: View, depth: Double, off: PosterPoint, sheet part: Share, left: Bool, _ rest: PosterRest, _ voice: (Double) -> Double, _ pen: PosterPen) {
        let plan = view.plan, stands = view.stands, since = rest.time - view.comes
        let screen = plan.room.screen, pitch = plan.sheet.pitch, reach = plan.room.reach.height, sheet = plan.sheet.pictures(scale: pen.scale)
        let head = screen.minY + (reach * 0.6 / pitch).rounded(.up) * pitch, bright = brightness(pen)
        func edge(_ part: Double) -> Double { let gone = min(1, max(0, apart * part - (apart - 1) / 2)); return left ? screen.maxX - screen.width * gone : screen.minX + screen.width * gone }
        var low = screen.minX, high = screen.maxX, comes = false
        switch part {
        case .none: high = low
        case .all: break
        case .until(let part): if left { high = edge(part) } else { low = edge(part) }
        case .from(let part): comes = true; if left { low = edge(part) } else { high = edge(part) }
        }
        let mine = CGRect(x: low, y: head, width: high - low, height: screen.maxY - head)
        let rows = rows(Int((screen.height / pitch).rounded(.up)), voice: voice), begins = Easing.smoothstep(rest.since / min(2.0, 0.4 * rest.span)), plays = begins * min(1, depth * 1.6)
        let line = PosterPen(context: pen.context, ink: pen.ink, line: plan.line, time: rest.time, scale: pen.scale)
        guard !pen.dry else { return }
        if mine.width > 0.5 {
            let level = 0.25 - 0.17 * bright, foot = reach > 0 ? 0.0 : 1, there = stands || comes ? 1 : Easing.smoothstep(since / 1.6)
            let ink = pen.ink.sample(slot: 0.5, seed: UInt64(abs(plan.line.seed))).rest
            var context = pen.context
            context.opacity *= there
            context.clip(to: Path(mine))
            // As it is under a line (`thin`), and more where the music is.
            lay(sheet, sheet.light, ruled(ink, rows, screen, pitch) { loud, y in
                let top = min(1, max(0, (y - (head - screen.minY)) / (plan.room.stage.height * 0.06))), low = min(1, max(0, (screen.height - 0.25 * reach - y) / max(1, 0.70 * reach)))
                return min(1, level * top * (foot + (1 - foot) * low) * (1 + 1.5 * loud * plays))
            }, over: mine, in: context, from: screen.origin)
        }
        var eye = eye(view.stop, in: plan.room, since: since, depth: depth)
        eye.over += off
        let fill = fill(pen), open = CGRect(x: screen.minX, y: head, width: screen.width, height: screen.maxY - head), dim = max(0, min(3, Int((screen.minY + reach - head) / pitch)))
        for word in view.stop.words + view.stop.readings {
            // (No further than its own screen goes: beside that is the other's.)
            let box = eye.place(word.box).intersection(open).intersection(screen.offsetBy(dx: off.x, dy: off.y).insetBy(dx: -0.04 * screen.width, dy: 0))
            guard !box.isEmpty, box.width > 0.5 else { continue }
            let coat = line.coat(word.word, waiting: 1), colour = stands ? coat.sample.sung : coat.sample.rest
            var ink = pen.context
            ink.opacity *= stands ? 1 : min(1, depth * 1.5)
            ink.clip(to: Path(box))
            let to = eye.place(PosterPoint.zero)
            ink.translateBy(x: to.x, y: to.y); ink.scaleBy(x: eye.scale, y: eye.scale)
            ink.clip(to: word.path)
            ink.scaleBy(x: 1 / eye.scale, y: 1 / eye.scale); ink.translateBy(x: -to.x, y: -to.y)
            // Loud rows are bold, quiet ones thin.
            func soft(_ y: Double) -> Double { min(1, max(0, (y - (head - screen.minY)) / pitch + 1) / Double(dim + 1)) }
            ink.fill(Path(box), with: ruled(colour, rows, screen, pitch) { loud, y in fill * soft(y) * (1 - plays * 0.70 * (1 - loud)) })
            lay(sheet, sheet.bold, ruled(colour, rows, screen, pitch) { loud, y in soft(y) * (1 - plays * 0.66 * (1 - loud)) }, over: box, in: ink, from: screen.origin)
        }
    }

    // MARK: The sheet

    /// The line in small type, and its pictures while they are wanted.
    @MainActor
    final class Sheet {
        struct Pictures { var light: Image, bold: Image, size: CGSize }
        let words: [String], turned: Bool
        /// The line's romanisation: every other row is set in it.
        let readings: [String]
        /// From row to row, in points: whole ones, so a row begins on a pixel.
        let pitch: Double
        /// Rows on a tile. Each begins 0.382 of a line further on than the one
        /// above, which after 13 of them is all but round to where it began.
        static let rows = 13
        var rows: Int { readings.isEmpty ? Self.rows : 2 * Self.rows }
        /// How large the letters are for that.
        static let em = 1.25
        static private(set) var drawn = 0
        /// Those in use: a line's and the next one's, on each screen. One not
        /// asked for in the last three seconds goes when another is made.
        private static var kept: [(sheet: Sheet, scale: CGFloat, pictures: Pictures, used: Double)] = []

        init(_ line: PosterLine, pitch: Double) {
            words = line.words.map { $0.text.uppercased() }
            readings = line.words.compactMap { $0.reading?.uppercased() }
            self.pitch = pitch; turned = line.rightToLeft
        }

        func warm(scale: CGFloat) { _ = pictures(scale: scale) }

        func pictures(scale: CGFloat) -> Pictures {
            let now = CACurrentMediaTime()
            if let index = Self.kept.firstIndex(where: { $0.sheet === self && $0.scale == scale }) {
                Self.kept[index].used = now
                return Self.kept[index].pictures
            }
            let made = make(scale: scale)
            Self.kept.removeAll { now - $0.used > 3 }
            Self.kept.append((self, scale, made, now))
            Self.drawn += 1
            return made
        }

        /// One glyph in its place: the same place in both weights.
        private struct Mark { var glyph: CGGlyph, font: CTFont, x: Double }
        private static let faces: (light: CTFont, slots: CTFont, bold: CTFont) = (PosterFace.flowing(weight: 150, width: 92), PosterFace.flowing(weight: 720, width: 92), PosterFace.flowing(weight: 1000, width: 92))

        private static func marks(_ text: String, _ face: CTFont, weight: NSFont.Weight) -> (marks: [Mark], advances: [Double], width: Double) {
            var units = Array(text.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
            let own = CTFontGetGlyphsForCharacters(face, &units, &glyphs, units.count)
            let font = own ? face : CTFontCreateForString(NSFont.systemFont(ofSize: 1000, weight: weight) as CTFont, text as CFString, CFRange(location: 0, length: units.count))
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): own ? 12 : 0]))
            var marks: [Mark] = [], advances: [Double] = []
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont, count = CTRunGetGlyphCount(run)
                guard !CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) else { continue }
                var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count), wide = [CGSize](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places); CTRunGetAdvances(run, CFRange(), &wide)
                for i in 0..<count { marks.append(Mark(glyph: glyphs[i], font: font, x: places[i].x)); advances.append(wide[i].width) }
            }
            return (marks, advances, CTLineGetTypographicBounds(line, nil, nil, nil))
        }

        /// Words one after another, in thousandths of an em: every glyph of either weight in the middle of its slot.
        private static func text(_ words: [String]) -> (light: [Mark], bold: [Mark], width: Double) {
            var light: [Mark] = [], bold: [Mark] = [], x = 0.0
            for word in words {
                let slots = marks(word, faces.slots, weight: .bold), thin = marks(word, faces.light, weight: .thin), heavy = marks(word, faces.bold, weight: .black)
                guard !slots.marks.isEmpty else { continue }
                func placed(_ set: (marks: [Mark], advances: [Double], width: Double)) -> [Mark] {
                    set.marks.indices.map { i in
                        var mark = set.marks[i]
                        // Where a script joins its letters otherwise in the other weight, the word as a whole.
                        mark.x = x + (set.marks.count == slots.marks.count ? slots.marks[i].x + (slots.advances[i] - set.advances[i]) / 2 : mark.x + (slots.width - set.width) / 2)
                        return mark
                    }
                }
                light += placed(thin); bold += placed(heavy)
                x += slots.width + (LyricRuns.writtenWithoutSpaces(word) ? 120 : 250)
            }
            return (light, bold, x)
        }

        private func make(scale: CGFloat) -> Pictures {
            let line = Self.text(turned ? words.reversed() : words), read = readings.isEmpty ? nil : Self.text(turned ? readings.reversed() : readings), size = pitch * Self.em * scale
            func once(_ width: Double) -> Double { max(1, width / 1000 * size) }
            // As often as makes a tile of about the least width; with two texts, at which both come out whole.
            let least = max(1, Int((800 * scale / once(line.width)).rounded(.up)))
            var times = least, other = 1
            if let read {
                func off(_ times: Int) -> Double { let n = once(line.width) * Double(times) / once(read.width); return abs(n / max(1, n.rounded()) - 1) }
                times = (least...(2 * least + 2)).min { off($0) < off($1) } ?? least
                other = max(1, Int((once(line.width) * Double(times) / once(read.width)).rounded()))
            }
            let wide = Int((once(line.width) * Double(times)).rounded()), pitch = max(4, Int((self.pitch * scale).rounded())), rows = rows
            /// One row, with room for what reaches into its neighbours.
            func strip(_ marks: [Mark], _ times: Int, _ width: Double) -> CGImage {
                let over = pitch / 2, high = pitch + 2 * over, step = Double(wide) / Double(times), size = min(size, size * step / once(width))
                let strip = Self.canvas(wide, high)
                strip.setShouldSmoothFonts(false)
                strip.setAllowsFontSubpixelPositioning(true); strip.setShouldSubpixelPositionFonts(true); strip.setShouldSubpixelQuantizeFonts(false)
                strip.setFillColor(gray: 1, alpha: 1)
                let base = Double(over) + (Double(pitch) - 0.705 * size) / 2
                var fonts: [(face: CTFont, glyphs: [CGGlyph], places: [CGPoint])] = []
                for mark in marks {
                    let index = fonts.firstIndex { $0.face === mark.font } ?? fonts.count
                    if index == fonts.count { fonts.append((mark.font, [], [])) }
                    for time in -1...times {
                        let at = mark.x / 1000 * size + Double(time) * step
                        if at > -2 * size, at < Double(wide) + size { fonts[index].glyphs.append(mark.glyph); fonts[index].places.append(CGPoint(x: at, y: base)) }
                    }
                }
                for font in fonts { CTFontDrawGlyphs(CTFontCreateCopyWithAttributes(font.face, size, nil, nil), font.glyphs, font.places, font.glyphs.count, strip) }
                return strip.makeImage()!
            }
            func picture(_ weight: ((light: [Mark], bold: [Mark], width: Double)) -> [Mark]) -> Image {
                let over = pitch / 2, high = pitch + 2 * over, tile = Self.canvas(wide, pitch * rows)
                var strips = [(strip(weight(line), times, line.width), Double(wide) / Double(times))]
                if let read { strips.append((strip(weight(read), other, read.width), Double(wide) / Double(other))) }
                for r in -1...rows {
                    let (row, step) = strips[(r + rows) % rows % strips.count]
                    let turn = (Double((r + rows) % rows) * 0.381966 * step).truncatingRemainder(dividingBy: step).rounded()
                    let y = Double(tile.height) - Double((r + 1) * pitch) - Double(over)
                    for x in [-turn, Double(wide) - turn] { tile.draw(row, in: CGRect(x: x, y: y, width: Double(wide), height: Double(high))) }
                }
                return Image(decorative: tile.makeImage()!, scale: scale).renderingMode(.template)
            }
            return Pictures(light: picture { $0.light }, bold: picture { $0.bold }, size: CGSize(width: Double(wide) / scale, height: Double(pitch * rows) / scale))
        }

        /// Only how much ink there is: a byte a pixel.
        private static func canvas(_ width: Int, _ height: Int) -> CGContext {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
        }
    }
}
