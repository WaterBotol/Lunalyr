import SwiftUI
import simd

/// Heavy: words with weight. The line is a tower of type, every row as wide
/// as the next: it hops, the next row is driven in underneath, and it comes
/// down on it; the new word gives under the load and springs back, and the
/// knock runs up through the rows. The next line's first word is flung up
/// from below and knocks the whole tower off the top.
///
/// What goes with the words is a matter of weight too. A word stands on its
/// reading: a low course of the tower, cut to the word's own width and driven
/// in from the other side, which gives twice as much as the word does. The
/// voice behind the lead is the one thing here that weighs nothing: thin and
/// spread as wide as the tower, it sinks on to the top of it a word at a time
/// and is let go upwards. Where nobody sings the tower comes loose, and the
/// music throws its rows, then its words, then its letters, each resting on
/// what is under it (`Loose`).
///
/// Everything is said in the tower's own measure: its width is 1, its floor
/// is 0 and up is up. Only a frame (`Frame`) knows about points.
enum HeavyLayout: PosterLayout {
    static let timing = LyricComposition.heavy.posterTiming!
    static let restShare = 0.09
    nonisolated static let sets: PosterSets = .all

    /// Where the tower is looked at from: the point of it that is in the
    /// middle of the room, and how many points it is wide.
    struct Frame: Equatable { var x: Double, y: Double, zoom: Double }

    struct Plan {
        struct Word {
            var word: PosterLine.Word, type: PosterType
            var row: Int
            /// Its ink's left edge and width, and one em of its type.
            var x: Double, width: Double, em: Double
            /// How it is driven in: from how far to the side (left is less),
            /// how long that takes, and how hard it hits (0 to 1).
            var from = 0.0, span = 0.0, force = 0.0
            /// The spring its knock rings on.
            var hertz = 0.0
            /// It has no reading in a line that has them: it stands on the
            /// row's own floor, as tall as the others and theirs together.
            var plain = false
            var sound: Sound?
        }
        /// A word's reading, under it: its type, its ink's left edge and width, and one em.
        struct Sound { var type: PosterType, x: Double, width: Double, em: Double }
        /// A voice behind the lead, on top of the tower.
        struct Answer {
            struct Word { var word: PosterLine.Word, type: PosterType, x: Double, row: Int }
            /// Its words as a line of their own, for the pen.
            var line: PosterLine
            var words: [Word], em: Double
            /// Of a capital, from row to row, and of all of it.
            var cap: Double, lead: Double, height: Double
            /// When each row of it is set down: the rows over it make room for it then.
            var opens: [Double]
            /// When it is let go, and how long it takes to be gone.
            var leaves: Double, quits: Double
        }
        struct Row {
            var words: Range<Int>
            var height: Double
            /// Of its type, in ems: all of it, and what hangs under the baseline.
            var tall: Double, foot: Double
            /// How much of the height is the readings' course, with the joint
            /// over it, and a capital's height in that.
            var course = 0.0, cap = 0.0
            /// The space over it: enough that its tile, where words wear
            /// them, does not lie on the row above.
            var space = 0.0
            /// The hop that lets it in: when it starts, when the tower is
            /// down again, and how high it goes over what it has to clear.
            var hops = 0.0, lands = 0.0, hop = 0.0
            /// How early in the hop it is clear of the row.
            var clears = 0.0
            /// How much the landing flattens it.
            var give = 0.0
        }
        var words: [Word] = [], rows: [Row] = [], answers: [Answer] = []
        /// How the tower is seen once each word has come, and when the move there starts.
        var frames: [Frame] = [], turns: [(start: Double, hertz: Double)] = []
        var start = 0.0, timed = true, side = 1.0
        /// The tower letter by letter, for a break.
        var stones: [Stone] = []
        var room: PosterRoom

        /// The tower's rest on the stage, in points: the top of what comes
        /// first, and the floor of the whole.
        var firstTop: Double { room.middle.y - (firstHeight - frames[0].y) * frames[0].zoom }
        var firstHeight: Double { timed ? rows[0].height : height(rows.count) }
        var lastFloor: Double { room.middle.y + frames[frames.count - 1].y * frames[frames.count - 1].zoom }
        func frame(at t: Double, still: Bool = false) -> Frame {
            var now = frames[0]
            for i in frames.indices.dropFirst() {
                let on = still ? (t >= words[i].word.start ? 1 : 0) : StageCurve.spring(t - turns[i].start, 2 * .pi * turns[i].hertz)
                guard on > 0 else { break }
                let a = frames[i - 1], b = frames[i]
                now.x += (b.x - a.x) * on; now.y += (b.y - a.y) * on; now.zoom *= pow(b.zoom / a.zoom, on)
            }
            return now
        }
        /// The lead's word an answer comes after.
        func follows(_ answer: Answer) -> Int { words.last { $0.word.start <= answer.line.start }?.word.id ?? -1 }
        func height(_ count: Int) -> Double { rows[..<count].reduce(0) { $0 + $1.height + $1.space } - rows[0].space }
    }

    // MARK: Setting

    /// How much time there is for a word to throw its weight about: 0 where
    /// they come too fast for that, 1 at an ordinary pace.
    static func ease(_ gap: Double) -> Double { Easing.smoothstep((gap - 0.15) / 0.25) }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let area = line.loud ? room.wide : room.block
        // Room for a row to spread under a knock, and for the tower to hop.
        let wide = min(area.width, room.screen.width * 0.86), high = area.height * 0.95
        let face = PosterFace.named("HelveticaNeue-CondensedBlack")
        let texts = line.words.map { $0.text.uppercased() }
        let square = texts.contains(where: LyricRuns.writtenWithoutSpaces), curve = texts.reduce(0) { $0 + $1.count } > 40 ? 10 : 16
        let types = texts.map { limber(PosterType.set($0, face, tracking: square ? 0 : -0.012, curve: curve)) }
        let sounds = readings(line).map { sound in Reading(words: sound.words, text: sound.text.uppercased(), least: { $0.box.width / $0.cap }(slab(sound.text.uppercased(), width: 58))) }
        // (Two readings side by side want more between them than two characters do.)
        let space = square ? (sounds.isEmpty ? 0.07 : 0.20) : 0.16
        let set = rows(line, types, sounds, space: space, square: square, shape: high / max(1, wide))

        var plan = Plan(room: room)
        plan.rows = set.rows; plan.words = set.words
        plan.start = line.start; plan.timed = line.timed; plan.side = line.rightToLeft ? -1 : 1
        plan.answers = answers(line, plan)
        frame(&plan, line, wide: wide, high: high)
        if line.timed { drive(&plan, line) }
        plan.stones = stones(plan)
        return plan
    }

    // MARK: Readings

    /// A reading and the words it is for. `least`: how wide it is for a capital 1 tall, set as narrow as it may be.
    private struct Reading { var words: Range<Int>, text: String, least: Double }

    /// Which words each of a line's readings is for: the one it is given to,
    /// and what follows it without one where that needs one too. A line timed
    /// as one has all of them in one string on one word: they are shared out.
    nonisolated static func readings(_ line: PosterLine) -> [(words: Range<Int>, text: String)] {
        let given = line.words.indices.filter { line.words[$0].reading?.isEmpty == false }, count = line.words.count
        guard let first = given.first, let text = line.words[first].reading else { return [] }
        if !line.timed, count > 1, given.count == 1 {
            let parts = text.split(separator: " ").map(String.init), letters = parts.map { Double($0.count) }, words = line.words.map { Double($0.text.count) }
            if parts.count >= count { return share(letters, as: words).enumerated().map { ($0.offset..<$0.offset + 1, parts[$0.element].joined(separator: " ")) } }
            return share(words, as: letters).enumerated().map { ($0.element, parts[$0.offset]) }
        }
        return given.map { i in
            var end = i + 1
            while end < count, line.words[end].reading == nil, !latin(line.words[end].text) { end += 1 }
            return (i..<end, line.words[i].reading ?? "")
        }
    }
    /// Written in letters its own reading would be written in.
    nonisolated static func latin(_ text: String) -> Bool { !text.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x24F } }

    /// `sizes` in as many runs as there are `wants`, each as near its part of the whole as it goes.
    nonisolated private static func share(_ sizes: [Double], as wants: [Double]) -> [Range<Int>] {
        let n = sizes.count, m = wants.count, scale = sizes.reduce(0, +) / max(0.001, wants.reduce(0, +))
        var best = [[Double]](repeating: [Double](repeating: .infinity, count: n + 1), count: m + 1), cut = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: m + 1)
        best[0][0] = 0
        for k in 1...m { for i in k...n {
            var sum = 0.0
            for j in stride(from: i - 1, through: k - 1, by: -1) {
                sum += sizes[j]
                let off = sum - wants[k - 1] * scale, cost = best[k - 1][j] + off * off
                if cost < best[k][i] { best[k][i] = cost; cut[k][i] = j }
            }
        } }
        var ranges: [Range<Int>] = [], end = n
        for k in stride(from: m, to: 0, by: -1) { ranges.insert(cut[k][end]..<end, at: 0); end = cut[k][end] }
        return ranges
    }

    /// The other face of the tower: the readings', as heavy as its own, and the light one's of who answers.
    private static func slab(_ text: String, width: Double, light: Bool = false) -> PosterType {
        PosterType.set(text, PosterFace.display(weight: light ? 400 : 900, width: width), curve: light ? 7 : 6)
    }
    /// `text` exactly `ratio` times as wide as its capitals are tall: by the
    /// face's own width as far as that goes, then by the space between the
    /// letters, though no more than `air` capitals of it: past that a short
    /// one falls into letters, and is left narrower.
    private static func fitted(_ text: String, to ratio: Double, light: Bool = false, air: Double = .infinity, widths: ClosedRange<Double> = 40...150) -> PosterType {
        func wide(_ type: PosterType) -> Double { type.box.width / type.cap }
        var type: PosterType
        if PosterFace.own != nil {
            type = slab(text, width: 100, light: light)
            type = type.pressed(min(1.12, max(0.5, ratio / wide(type))))
        } else {
            var low = widths.lowerBound, high = widths.upperBound, small = wide(slab(text, width: low, light: light)), large = wide(slab(text, width: high, light: light)), width = ratio <= small ? low : high
            if ratio > small, ratio < large {
                // (Nearly straight between two widths: three guesses are within a hair.)
                for _ in 0..<3 {
                    width = low + (high - low) * (ratio - small) / max(0.001, large - small)
                    let now = wide(slab(text, width: width, light: light))
                    if now < ratio { low = width; small = now } else { high = width; large = now }
                }
            }
            type = slab(text, width: width, light: light)
            if width >= high { type = type.pressed(min(1.2, max(1, ratio / wide(type)))) }
        }
        let gaps = type.letters.count - 1, spare = min(ratio * type.cap - type.box.width, air * type.cap * Double(max(0, gaps)))
        if spare < 0 { return type.pressed(ratio * type.cap / type.box.width) }
        if gaps > 0 {
            for i in type.letters.indices { type.letters[i].x += spare * Double(i) / Double(gaps) }
            type.box = PosterType.inked(type.letters)
        }
        return type
    }

    // MARK: Who answers

    /// The voices behind the lead, each spread as wide as the tower.
    private static func answers(_ line: PosterLine, _ plan: Plan) -> [Plan.Answer] {
        let mean = plan.rows.reduce(0) { $0 + $1.height } / Double(max(1, plan.rows.count))
        return line.answers.enumerated().map { a, answer in
            // Long ones in rows; each row's words are taken from one setting of it all.
            let texts = answer.words.map { $0.text.uppercased() }, plain = slab(texts.joined(separator: " "), width: 100, light: true), rows = max(1, min(3, Int((plain.box.width / plain.cap / 15).rounded(.up))))
            let ranges = PosterRows.share(texts.map { Double($0.count) + 1 }, rows)
            let ratios = ranges.map { row in let type = slab(row.map { texts[$0] }.joined(separator: " "), width: 118, light: true); return type.box.width / type.cap }
            let cap = min(0.16, max(0.05, 0.52 * mean), 1 / (ratios.max() ?? 1))
            var words: [Plan.Answer.Word] = []
            for (r, row) in ranges.enumerated() {
                let type = fitted(row.map { texts[$0] }.joined(separator: " "), to: 1 / cap, light: true)
                for (k, part) in split(type).enumerated() where k < row.count {
                    words.append(.init(word: answer.words[row.lowerBound + k], type: part.type, x: (part.x - type.box.minX) * cap / type.cap, row: r))
                }
            }
            var own = line
            own.words = answer.words; own.answers = []; own.timed = true
            // The next one takes its place on the tower: it is out of the way by then.
            let next = a + 1 < line.answers.count ? line.answers[a + 1].start - 0.24 : .infinity, em = cap / max(0.2, words.first?.type.cap ?? 0.7)
            let leaves = max((answer.words.last?.start ?? 0) + 0.12, min(next - 0.30, answer.end + 0.30))
            return .init(line: own, words: words, em: em, cap: cap, lead: 1.42 * cap, height: cap + 1.42 * cap * Double(ranges.count - 1),
                         opens: ranges.map { answer.words[$0.lowerBound].start }, leaves: leaves, quits: min(0.5, max(0.14, next - leaves)))
        }
    }
    /// A row of type as its words, each from its own first letter.
    private static func split(_ type: PosterType) -> [(type: PosterType, x: Double)] {
        var words: [[PosterType.Letter]] = [[]]
        for letter in type.letters { if letter.text.allSatisfy(\.isWhitespace) { words.append([]) } else { words[words.count - 1].append(letter) } }
        return words.filter { !$0.isEmpty }.map { letters in
            var word = type
            let from = letters.map(\.x).min() ?? 0
            word.letters = letters.map { var letter = $0; letter.x -= from; return letter }
            word.box = PosterType.inked(word.letters)
            return (word, from)
        }
    }

    /// Long straight edges in pieces, so a stem bulges as a bowl does when
    /// it is pressed.
    static func limber(_ type: PosterType) -> PosterType {
        var type = type
        for l in type.letters.indices {
            for c in type.letters[l].outline.indices {
                let old = type.letters[l].outline[c]
                var new: [PosterPoint] = []
                new.reserveCapacity(old.count + 48)
                for i in old.indices {
                    let a = old[i], b = old[(i + 1) % old.count], pieces = min(16, Int(abs(b.y - a.y) / 0.05) + 1)
                    for k in 0..<pieces { new.append(a + (b - a) * (Double(k) / Double(pieces))) }
                }
                type.letters[l].outline[c] = new
            }
        }
        return type
    }

    /// The words in rows, each set as wide as the tower.
    private static func rows(_ line: PosterLine, _ types: [PosterType], _ sounds: [Reading], space: Double, square: Bool, shape: Double) -> (rows: [Plan.Row], words: [Plan.Word]) {
        let inks = types.map { $0.box.width }, bare = types.indices.map { i in !sounds.contains { $0.words.contains(i) } }
        // Letters stand on the baseline and reach a capital's height; only
        // what goes well past either (É, Ç, a whole character) needs more.
        let heads = types.map { -$0.box.minY - $0.cap < 0.035 && -$0.box.minY > $0.cap - 0.1 ? $0.cap : -$0.box.minY }, feet = types.map { $0.box.maxY > 0.035 ? $0.box.maxY : 0 }
        // As tall for its width as looks like a tower and still fills a
        // wide room: a line that stands whole has no hops to make rows for.
        let shape = max(0.3, shape).squareRoot() * (line.timed ? 0.9 : 0.8)
        let gaps = zip(line.words, line.words.dropFirst()).map { $1.start - $0.start }.sorted()
        let quick = line.timed && !gaps.isEmpty ? 1 - ease(gaps[gaps.count / 2]) : 0
        var best: (cost: Double, rows: [Plan.Row], ems: [Double], widths: [Double])?
        for count in 1...min(9, max(1, types.count)) {
            let ranges = PosterRows.share(inks.map { $0 + space }, count)
            // Its course of readings, in ems of the row's type: one height for
            // all of them, which the longest for its word decides.
            let courses = ranges.map { row -> (cap: Double, all: Double) in
                let over = sounds.filter { row.overlaps($0.words) }
                guard !over.isEmpty else { return (0, 0) }
                let head = max(0.45, row.map { heads[$0] }.max() ?? 0.7)
                let most = over.map { sound in let part = sound.words.clamped(to: row); return (part.reduce(0) { $0 + inks[$1] } + space * Double(part.count - 1)) / sound.least }.min() ?? 1
                let cap = min(0.36 * head, max(0.24 * head, most))
                return (cap, cap * 1.30)
            }
            // A word with no reading reaches down to the floor instead.
            func taller(_ r: Int) -> Double {
                guard courses[r].all > 0 else { return 1 }
                let head: Double = max(0.45, ranges[r].map { heads[$0] }.max() ?? 0.7), foot: Double = ranges[r].map { feet[$0] }.max() ?? 0
                return 1 + courses[r].all / (head + foot)
            }
            let widths = ranges.enumerated().map { r, row in row.reduce(0) { $0 + inks[$1] * (bare[$1] ? taller(r) : 1) } + space * Double(row.count - 1) }
            // No row out of all proportion to the others: an "I" is not a
            // storey high. Square characters stay near one size, so they
            // stay one weight; the row is spaced out instead.
            let least = 1 / (widths.max() ?? 1), ems = widths.map { min(1 / $0, least * (square ? 1.5 : 3.2)) }
            var rows = ranges.enumerated().map { r, row -> Plan.Row in
                let foot = row.map { feet[$0] }.max() ?? 0, tall = max(0.45, row.map { heads[$0] }.max() ?? 0.7) + foot
                return Plan.Row(words: row, height: (tall + courses[r].all) * ems[r], tall: tall, foot: foot, course: courses[r].all * ems[r], cap: courses[r].cap * ems[r])
            }
            let mean = rows.reduce(0) { $0 + $1.height } / Double(count)
            for r in rows.indices { rows[r].space = max(0.1 * mean, (courses[r].all > 0 ? 0.17 : 0.078) * ems[r]) }
            let all = rows.reduce(0) { $0 + $1.height + $1.space } - rows[0].space
            var cost = abs(log(all / shape))
            cost += 1.5 * zip(ems, widths).reduce(0) { $0 + 1 - $1.0 * $1.1 }
            if square { cost += 0.5 * log((ems.max() ?? 1) / (ems.min() ?? 1)) }
            if count == 1, types.count > 1 { cost += 0.3 }
            if line.timed, count > 1 {
                // Quick words share a row: the tower cannot hop at each.
                let beat = (line.words[ranges[count - 1].lowerBound].start - line.start) / Double(count - 1)
                cost += (1.2 + 2.8 * quick) * max(0, 0.38 + 0.1 * quick - beat) / 0.38
            }
            if cost < best?.cost ?? .infinity { best = (cost, rows, ems, widths) }
        }
        guard let best else { return ([], []) }
        var words: [Plan.Word] = []
        for (r, row) in best.rows.enumerated() {
            let em = best.ems[r], spare = max(0, 1 - best.widths[r] * em)
            let count = row.words.reduce(0) { $0 + types[$1].letters.count }, spread = square && count > 1 ? min(0.18 * em, spare / Double(count - 1)) : 0
            var x = (spare - spread * Double(count - 1)) / 2
            for i in row.words {
                let plain = bare[i] && row.course > 0, own = em
                let em = plain ? own * row.height / (row.height - row.course) : own
                var type = types[i]
                if spread > 0 {
                    for l in type.letters.indices { type.letters[l].x += spread / em * Double(l) }
                    type.box = PosterType.inked(type.letters)
                }
                let width = type.box.width * em
                words.append(Plan.Word(word: line.words[i], type: type, row: r, x: line.rightToLeft ? 1 - x - width : x, width: width, em: em, plain: plain))
                x += width + space * own + spread
            }
            // Each reading as wide as what stands on it.
            for sound in sounds where row.words.contains(sound.words.lowerBound) {
                let part = sound.words.clamped(to: row.words), left = part.map { words[$0].x }.min() ?? 0, right = part.map { words[$0].x + words[$0].width }.max() ?? 1
                let type = fitted(sound.text, to: (right - left) / row.cap, air: 0.38), em = row.cap / type.cap, width = type.box.width * em
                words[part.lowerBound].sound = .init(type: type, x: (left + right - width) / 2, width: width, em: em)
            }
        }
        return (best.rows, words)
    }

    /// How the tower is seen after each word. It is as large as the room
    /// lets it be, and draws back as it grows: ahead of what comes, a step
    /// at a time and by less the quicker the words, so it is never a jump.
    private static func frame(_ plan: inout Plan, _ line: PosterLine, wide: Double, high: Double) {
        let last = plan.words.count - 1
        func box(_ i: Int) -> (left: Double, right: Double, height: Double) {
            let row = plan.words[i].row, first = plan.words[...i].filter { $0.row <= row }
            return (first.map(\.x).min()!, first.map { $0.x + $0.width }.max()!, plan.height(row + 1))
        }
        // Who answers has the tower's top: it leaves them the room, over the words they are heard with.
        func crown(_ i: Int) -> Double {
            let from = line.words[i].start, to = i < last ? line.words[i + 1].start : .infinity
            return plan.answers.filter { ($0.line.start < to || !line.timed) && $0.leaves > from }.map { plan.rows[0].space + $0.height }.max() ?? 0
        }
        func whole(_ i: Int) -> Frame {
            var b = box(i)
            let over = crown(i)
            if over > 0 { b.left = min(b.left, 0); b.right = max(b.right, 1); b.height += over }
            return Frame(x: (b.left + b.right) / 2, y: b.height / 2, zoom: min(wide / (b.right - b.left), high / b.height))
        }
        guard line.timed else { plan.frames = [whole(last)]; return }
        var frames = [whole(last)]
        for i in stride(from: last - 1, through: 0, by: -1) {
            // The first word is never left small at the edge.
            let after = frames[0], time = max(i == 0 ? 0.45 : 0, ease(line.words[i + 1].start - line.words[i].start)), b = box(i)
            var now = whole(i)
            now.zoom = min(now.zoom, after.zoom * (1.05 + 0.55 * time))
            // Words still to come on the first row are left their places
            // where there is no time to move over for each.
            now.x = after.x + (now.x - after.x) * time
            let half = wide / 2 / now.zoom
            now.x = min(max(now.x, b.right - half), b.left + half)
            frames.insert(now, at: 0)
        }
        plan.frames = frames
        plan.turns = [(0, 0)] + (0..<last).map { i in
            let gap = line.words[i + 1].start - line.words[i].start, lead = min(0.2, max(0.05, gap * 0.45))
            return (line.words[i + 1].start - lead, min(9, 0.7 / lead))
        }
    }

    /// How each word after the first is driven in, and the tower's hops.
    private static func drive(_ plan: inout Plan, _ line: PosterLine) {
        let screen = plan.room.screen, middle = plan.room.middle.x, strong = line.loud ? 1.3 : 1
        for i in plan.words.indices.dropFirst() {
            let gap = max(0.03, line.words[i].start - line.words[i - 1].start), time = ease(gap), start = line.words[i].start
            let r = plan.words[i].row, opens = plan.rows[r].words.lowerBound == i, frame = plan.frames[i]
            // A row comes from alternate sides, what follows on it from where the line runs to.
            let right = opens ? r % 2 == 1 : plan.side > 0
            let off = right ? (screen.maxX - middle) / frame.zoom + frame.x - plan.words[i].x : -((middle - screen.minX) / frame.zoom + plan.words[i].x + plan.words[i].width - frame.x)
            plan.words[i].from = off * (opens ? 0.12 + 0.68 * time : 0.2 + 0.7 * time)
            plan.words[i].span = min(opens ? 0.175 : 0.14, max(0.05, gap * 0.6))
            plan.words[i].force = (0.25 + 0.75 * time) * strong
            plan.words[i].hertz = 4.6 * min(1.5, line.pace(i).squareRoot())
            if opens {
                // Over the top of the stage it may only just look.
                let top = plan.frame(at: start - plan.words[i].span * 0.45)
                let over = (plan.room.middle.y + 0.4 * plan.room.reach.height) / top.zoom + top.y - plan.height(r + 1)
                plan.rows[r].hop = min(0.11 * time * strong, max(0.03 * time, over))
                plan.rows[r].hops = start - plan.words[i].span; plan.rows[r].lands = start + 0.005
                plan.rows[r].clears = 0.68 - 0.2 * time
                // What comes down on it is heavier with every row.
                plan.rows[r].give = (0.045 + 0.07 * time) * min(1, 0.8 + 0.4 * plan.height(r))
            }
        }
        plan.rows[0].give = line.words.count > 1 ? 0.05 + 0.05 * ease(line.words[1].start - line.start) : 0.10
    }

    // MARK: Moving

    /// A knock's ring: 0, out to 1, back past 0 and still.
    static func ring(_ t: Double, _ hertz: Double, _ damping: Double) -> Double {
        guard t > 0, t < 1.2 else { return 0 }
        let w = 2 * .pi * hertz, d = w * (1 - damping * damping).squareRoot(), peak = atan2(d, damping * w) / d
        return exp(-damping * w * (t - peak)) * sin(d * t) / sin(d * peak)
    }

    /// The first word flung up from under the picture: over its place a
    /// little, and down on it. `rise` is in points, 0 at rest.
    struct Throw {
        var start: Double, lands: Double, depth: Double
        private var pull: Double, speed: Double

        init(_ plan: Plan, from comes: Double) {
            start = max(comes, plan.start - 0.27)
            lands = max(plan.start, start + 0.15)
            depth = plan.room.screen.maxY - plan.firstTop
            let over = min(48, 0.05 * plan.frames[0].zoom), span = lands - start
            pull = 2 * pow((depth + over).squareRoot() + over.squareRoot(), 2) / (span * span)
            speed = (2 * pull * (depth + over)).squareRoot()
        }
        func rise(_ time: Double) -> Double {
            let t = time - start
            return t <= 0 ? -depth : time >= lands ? 0 : -depth + speed * t - pull * t * t / 2
        }
        /// When it meets a tower whose floor is at `floor`, its own top
        /// resting at `top`, and how fast it is then: what the tower leaves at.
        func meets(floor: Double, top: Double) -> (at: Double, speed: Double) {
            let climbed = min(depth, max(0, depth + top - floor)), then = max(0, speed * speed - 2 * pull * climbed).squareRoot()
            return (start + (speed - then) / pull, then)
        }
    }

    /// The tower at one moment: what all its words share.
    struct Moment {
        var frame: Frame
        /// Of every row that is there: its floor, how flat it is (1 at rest).
        var floors: [Double], presses: [Double]
        /// How far the tower leans, and is off its place upwards, in points.
        var lean = 0.0, lift = 0.0
        /// Where something may lie on the top of it, and how far the last
        /// knock has thrown what lies there.
        var top = 0.0, tossed = 0.0
        var there = 1.0
        var time: Double, still: Bool, leaving = false
    }

    static func moment(_ plan: Plan, before: Plan?, after: Plan?, on stage: PosterStage) -> Moment {
        let t = stage.time, still = stage.reduceMotion
        var now = Moment(frame: plan.frame(at: t, still: still), floors: [Double](repeating: 0, count: plan.rows.count), presses: [Double](repeating: 1, count: plan.rows.count), time: t, still: still)
        let newest = !plan.timed ? plan.rows.count - 1 : plan.rows.indices.last { $0 == 0 || t > (still ? plan.words[plan.rows[$0].words.lowerBound].word.start - 0.001 : plan.rows[$0].hops) } ?? 0

        // Coming on: flung up at the tower before it, or, with nothing
        // there, dropped the last bit.
        var knocks: [(at: Double, row: Int, give: Double)] = []
        if !still {
            if let comes = stage.comes {
                let up = Throw(plan, from: comes)
                now.lift = up.rise(t); now.there = t > up.start ? 1 : 0
                knocks.append((up.lands, plan.timed ? 0 : plan.rows.count - 1, plan.timed ? plan.rows[0].give : 0.06))
            } else {
                let fall = min(1, max(0, (t - plan.start + 0.04) / 0.09))
                now.lift = (1 - fall * fall) * min(90, 0.3 * plan.firstHeight * plan.frames[0].zoom)
                now.there = Easing.smoothstep(fall / 0.7)
                knocks.append((plan.start + 0.05, plan.timed ? 0 : plan.rows.count - 1, plan.timed ? plan.rows[0].give : 0.06))
            }
            if plan.timed { for r in plan.rows.indices.dropFirst() where t > plan.rows[r].lands { knocks.append((plan.rows[r].lands, r, plan.rows[r].give)) } }
            if let goes = stage.goes, let after {
                // Knocked off the top by the next line's first word.
                let hit = Throw(after, from: goes).meets(floor: plan.lastFloor + 0.02 * plan.frames[plan.frames.count - 1].zoom, top: after.firstTop)
                if t > hit.at { now.lift += hit.speed * (t - hit.at); now.leaving = true; knocks.append((hit.at, plan.rows.count - 1, 0.10)) }
            } else if stage.goes == nil, t > stage.exitStart {
                now.lift -= 700 * pow(t - stage.exitStart, 2)
            }
        }

        // From the floor up: the newest row, then those over it, each
        // flattened by every landing since it came, the further up the
        // less and the later.
        var floor = 0.0
        for r in stride(from: newest, through: 0, by: -1) {
            let row = plan.rows[r]
            var press = 1.0
            for knock in knocks where knock.row >= r {
                let up = Double(knock.row - r)
                press -= knock.give * pow(0.78, up) * ring(t - knock.at - 0.02 * up, 4.6, 0.58)
            }
            now.presses[r] = max(0.87, press); now.floors[r] = floor
            floor += row.height * now.presses[r] + row.space
            if r == newest, r > 0, plan.timed, !still, t < row.lands {
                // The tower is in the air until the row is home.
                let s = (t - row.hops) / (row.lands - row.hops)
                floor = (row.height + row.space) * Easing.smoothstep(s / row.clears) + row.hop * 4 * s * (1 - s)
            }
        }
        now.top = floor
        if !still { now.tossed = knocks.map { knock in let u = min(1, max(0, (t - knock.at) / 0.44)); return 0.8 * knock.give * pow(sin(.pi * u), 2) }.max() ?? 0 }
        // A word driven in from the side knocks the tower over a little.
        if plan.timed, !still {
            for word in plan.words.dropFirst() where t > word.word.start && t < word.word.start + 1 {
                now.lean -= (word.from > 0 ? 1 : -1) * 0.017 * word.force * ring(t - word.word.start, word.hertz * 0.75, 0.66)
            }
        }
        return now
    }

    /// Where a word is at a moment, and how strongly it is seen.
    struct Pose {
        var opacity: Double
        /// The word's own place in the tower: its left, its floor, one em
        /// across and its row's height.
        var left: Double, floor: Double, em: Double, height: Double
        var ink: Double, foot: Double, tall: Double, centre: Double
        /// How much wider for being pressed, about the middle of the picture.
        var swell: Double, lean: Double, frame: Frame, middle: PosterPoint, lift: Double

        /// A point of its type (ems, y down) on the stage, in points.
        func callAsFunction(_ p: PosterPoint) -> PosterPoint {
            let v = (foot - p.y) / tall
            return seen(PosterPoint(left + (p.x - ink) * em, floor + v * height), waist: min(1, max(0, v)))
        }
        /// The same in the tower's own measure, up from its floor, as it is with nothing on it.
        func within(_ p: PosterPoint) -> PosterPoint { PosterPoint(left + (p.x - ink) * em, floor + (foot - p.y) / tall * height) }
        /// A point of the tower on the stage. As much wider as it is flatter,
        /// and most at the waist: the row as one slab, and each word a little by itself.
        func seen(_ q: PosterPoint, waist: Double? = nil) -> PosterPoint {
            let waist = waist ?? min(1, max(0, (q.y - floor) / max(1e-9, height))), bulge = swell * (1.5 * waist * (1 - waist) - 0.25)
            let across = (q.x - frame.x) * (1 + swell) + (q.x - (frame.x + centre) / 2) * bulge + q.y * lean * (0.4 + q.y)
            return PosterPoint(middle.x + across * frame.zoom, middle.y - (q.y - frame.y) * frame.zoom - lift)
        }
    }

    /// A word (or the reading under it) in the tower.
    static func pose(of index: Int, in plan: Plan, _ now: Moment, sound: Bool = false) -> Pose {
        let word = plan.words[index], row = plan.rows[word.row], press = now.presses[word.row]
        // The readings' course is the softer: it gives twice as much.
        let course = row.course * (1 - 2 * (1 - press))
        var pose = Pose(opacity: now.there, left: word.x, floor: now.floors[word.row], em: word.em, height: row.height * press,
                        ink: word.type.box.minX, foot: row.foot, tall: row.tall, centre: word.x + word.width / 2, swell: 1 / press - 1, lean: now.lean,
                        frame: now.frame, middle: plan.room.middle, lift: now.lift)
        if sound, let sound = word.sound {
            pose.left = sound.x; pose.em = sound.em; pose.height = course * row.cap / max(1e-9, row.course)
            pose.ink = sound.type.box.minX; pose.foot = 0; pose.tall = sound.type.cap; pose.centre = sound.x + sound.width / 2; pose.swell *= 1.5
        } else if !word.plain { pose.floor += course; pose.height -= course }
        // (Its reading is a hair behind it.)
        let t = now.time - (sound ? 0.018 : 0)
        if now.still { pose.opacity = now.time >= word.word.start || !plan.timed || index == 0 ? 1 : 0; return pose }
        if plan.timed, index > 0 {
            let u = min(1, max(0, (t - word.word.start + word.span) / word.span))
            guard u > 0 else { pose.opacity = 0; return pose }
            pose.opacity = min(1, u * 3)
            // Under the tower, once that is out of its way, it glides home,
            // its reading to meet it from the other side; against the word
            // before it, it hits.
            let opens = row.words.lowerBound == index
            if opens {
                let late = row.clears - 0.11, under = min(1, max(0, (u - late) / (0.95 - late)))
                pose.opacity = min(1, under * 4); pose.left += (sound ? -0.8 : 1) * word.from * pow(1 - under, 3)
            } else { pose.left += word.from * (1 - u * u * (2 - u)) }
            if !opens {
                let hit = 0.07 * word.force * ring(t - word.word.start, word.hertz, 0.56)
                if word.from > 0 { pose.left += word.width * hit }
                pose.em *= 1 - hit
            }
        }
        // Shoved by what is driven in after it on its row.
        if plan.timed {
            for next in (index + 1)..<max(index + 1, row.words.upperBound) {
                let word = plan.words[next]
                guard t > word.word.start else { break }
                pose.left -= (word.from > 0 ? 1 : -1) * 0.034 * word.force * max(-0.25, ring(t - word.word.start, word.hertz * 0.85, 0.56))
            }
        }
        if now.leaving { pose.opacity *= shows(pose, in: plan.room) }
        return pose
    }
    /// What goes up is gone before it is under the menu bar.
    private static func shows(_ pose: Pose, in room: PosterRoom) -> Double {
        let bar = -0.4 * room.reach.height, foot = pose(PosterPoint(pose.ink, pose.foot)).y, head = pose(PosterPoint(pose.ink, pose.foot - pose.tall)).y
        return min(1, max(0, (foot - bar) / max(1, foot - head)))
    }

    /// A word of who answers: it sinks on to the tower as it is sung, without
    /// a knock, is thrown a little by every one, and goes up when it is let go.
    /// A second row of them is laid on the tower too, under the first.
    static func pose(of index: Int, answer: Plan.Answer, in plan: Plan, _ now: Moment) -> Pose {
        let word = answer.words[index], t = now.time, start = word.word.start
        var up = now.top, there = 1.0
        if now.still {
            // The time stands at the newest word: it is there with the word it follows.
            let newest = plan.words.last { t >= $0.word.start }?.word.id ?? -1
            there = t < answer.leaves && (t >= answer.line.start || newest == max(0, plan.follows(answer))) ? 1 : 0
            up += answer.height - answer.cap - answer.lead * Double(word.row)
        } else {
            for row in answer.opens.indices where row > word.row { up += answer.lead * StageCurve.spring(t - answer.opens[row] + 0.40, 2 * .pi * 2.6) }
            up += now.tossed + (word.row == 0 ? 0.30 : 0.5 * answer.lead) * (1 - StageCurve.spring(t - start + 0.36, 2 * .pi * 1.9))
            there = Easing.smoothstep((t - start + (word.row == 0 ? 0.36 : 0.22)) / 0.22)
            let pace = answer.quits / 0.5, gone = (t - answer.leaves) / pace - 0.05 * Double(index)
            if gone > 0 { up += 0.75 * gone * gone; there *= 1 - Easing.smoothstep(gone / (0.5 - 0.05 * Double(min(6, answer.words.count - 1)))) }
        }
        var pose = Pose(opacity: there, left: word.x, floor: up, em: answer.em, height: answer.cap, ink: word.type.box.minX, foot: 0, tall: word.type.cap,
                        centre: 0.5, swell: 0, lean: now.lean, frame: now.frame, middle: plan.room.middle, lift: max(0, now.lift))
        if now.leaving || t > answer.leaves { pose.opacity *= shows(pose, in: plan.room) }
        return pose
    }

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.words.isEmpty else { return }
        let now = moment(here, before: before, after: after, on: stage), fades = stage.fades
        for i in here.words.indices {
            let pose = pose(of: i, in: here, now)
            pen.word(here.words[i].type, here.words[i].word, opacity: pose.opacity * fades, waiting: 1) { pose($0) }
        }
        sayAndAnswer(here, now, fades, &pen)
    }

    /// What goes with the words: the readings under them, and who answers on top.
    private static func sayAndAnswer(_ here: Plan, _ now: Moment, _ fades: Double, _ pen: inout PosterPen) {
        for i in here.words.indices {
            guard let sound = here.words[i].sound else { continue }
            let pose = pose(of: i, in: here, now, sound: true)
            pen.word(sound.type, here.words[i].word, opacity: pose.opacity * fades, waiting: 1) { pose($0) }
        }
        answer(here, now, fades, &pen)
    }
    private static func answer(_ here: Plan, _ now: Moment, _ fades: Double, _ pen: inout PosterPen) {
        for answer in here.answers where now.still || now.time > answer.line.start - 0.4 && now.time < answer.leaves + 1.5 {
            var own = PosterPen(context: pen.context, ink: pen.ink, line: answer.line, time: pen.time, scale: pen.scale, tiles: pen.tiles, still: pen.still, dry: pen.dry)
            for i in answer.words.indices {
                let pose = pose(of: i, answer: answer, in: here, now)
                own.word(answer.words[i].type, answer.words[i].word, opacity: pose.opacity * fades, waiting: now.still ? 1 : 0.34) { pose($0) }
            }
        }
    }

    // MARK: A break

    /// One letter of the tower, or of the readings in it.
    struct Stone {
        var word: Int, sound: Bool, letter: Int, row: Int
        /// Where its ink is, across.
        var left: Double, right: Double
    }
    private static func stones(_ plan: Plan) -> [Stone] {
        plan.words.indices.flatMap { i -> [Stone] in
            let word = plan.words[i]
            func letters(_ type: PosterType, _ x: Double, _ em: Double, _ sound: Bool) -> [Stone] {
                type.letters.enumerated().compactMap { l, letter in
                    var xs: [Double] = letter.outline.flatMap { $0.map(\.x) }
                    if let picture = letter.picture { xs += [Double(picture.minX), Double(picture.maxX)] }
                    guard let low = xs.min(), let high = xs.max() else { return nil }
                    return Stone(word: i, sound: sound, letter: l, row: word.row, left: x + (letter.x + low - type.box.minX) * em, right: x + (letter.x + high - type.box.minX) * em)
                }
            }
            return letters(word.type, word.x, word.em, false) + (word.sound.map { letters($0.type, $0.x, $0.em, true) } ?? [])
        }
    }

    /// What happens to the tower in a break, row by row: when each is dropped
    /// or driven in (an opening, with nothing there yet), when the top one is
    /// thrown off and driven in again underneath, and, before the singing
    /// comes back, when the lowest is knocked out and the rest come down.
    struct Score {
        enum Deed { case drop, under, off, out }
        struct Event { var deed: Deed, row: Int, at: Double, takes: Double; var ends: Double { at + takes } }
        var events: [Event] = [], first: [Int] = []
        /// From when the music has it, and until when.
        var loosens = 0.0, closes = Double.infinity

        init(rows all: Int, opens: Bool, takes: Double, gives: Double) {
            // (A short opening has time for a row or two of it.)
            let span = gives - takes, rows = opens ? max(1, min(all, Int(min(span, 60) / 1.3))) : all
            // It is taken down a row at a time: that is how one hears the singing coming.
            // Then nothing for a moment, before the first word comes down.
            var last = Double.infinity
            let empty = 0.32 + 0.2 * min(1, span / 6)
            if gives.isFinite {
                let room = min(2.4, 0.80 * span), step = rows > 1 ? min(0.72, (room - empty) / Double(rows - 1)) : 0
                last = gives - empty - step * Double(rows - 1)
                closes = max(takes, last - min(0.7, 0.10 * span))
            }
            var at = takes + 0.06
            if opens {
                let step = min(1.15, max(0.05, 0.34 * (min(span, 12)) / Double(rows)))
                for r in 0..<rows { events.append(.init(deed: r == 0 ? .drop : .under, row: r, at: at, takes: min(0.42, step * 0.9))); at += step }
            } else { first = Array((0..<rows).reversed()) }
            loosens = at
            // The rows change places every few seconds.
            var order = Array((0..<rows).reversed())
            at += 2.2
            while rows > 1, at + 2.2 < closes, events.count < 400 {
                // (The tower stands without it for a moment: gone and back at once would flicker.)
                let row = order.removeLast()
                events.append(.init(deed: .off, row: row, at: at, takes: 0.55)); events.append(.init(deed: .under, row: row, at: at + 1.45, takes: 0.48))
                order.insert(row, at: 0)
                at += 5.0
            }
            if gives.isFinite {
                let step = rows > 1 ? (gives - empty - last) / Double(rows - 1) : 0
                for (k, row) in order.enumerated() { events.append(.init(deed: .out, row: row, at: last + step * Double(k), takes: min(0.30, max(0.12, step * 0.8 + (k == rows - 1 ? 0.3 : 0))))) }
            }
        }
    }

    /// The tower in a break: where every row and every letter is.
    @MainActor struct Loose {
        struct Row { var floor = 0.0, press = 1.0, shift = 0.0, up = 0.0, opacity = 0.0, place = 0.0, live = 0.0 }
        struct Place { var up = 0.0, turn = 0.0, press = 0.0 }
        var now: Moment, rows: [Row], places: [Place], order: [Int]

        /// Thrown by its part of the music: it crouches, is in the air, falls
        /// and gives. All from how loud that is, which rises at once and dies
        /// away: so it needs no memory of its own.
        static func thrown(_ v: Double) -> (up: Double, press: Double) {
            let edge = 0.36
            if v <= edge { let p = max(0, v / edge); return (0, 4 * p * (1 - p)) }
            let u = (1 - v) / (1 - edge)
            return (1 - u * u, 0)
        }

        init(_ plan: Plan, opens: Bool, on rest: PosterRest) {
            let t = rest.time, count = plan.rows.count
            // The line's own last moment, going on: it starts as that stood.
            let stage = PosterStage(time: t, line: rest.before ?? rest.after!, exitStart: .infinity, room: plan.room, reduceMotion: rest.reduceMotion, rests: true)
            now = HeavyLayout.moment(plan, before: nil, after: nil, on: stage)
            if opens { now = Moment(frame: plan.frames[plan.frames.count - 1], floors: now.floors, presses: plan.rows.map { _ in 1 }, time: t, still: rest.reduceMotion) }
            rows = [Row](repeating: Row(), count: count); places = [Place](repeating: Place(), count: plan.stones.count)
            let score = Score(rows: count, opens: opens && !rest.reduceMotion, takes: rest.takes, gives: rest.reduceMotion ? .infinity : rest.gives)
            order = rest.reduceMotion ? Array((0..<count).reversed()) : score.first
            let screen = plan.room.screen, middle = plan.room.middle

            // Who is where, and what is on its way.
            var doing: Score.Event?, knocks: [(at: Double, above: Int, give: Double)] = [], arrived = [Double](repeating: rest.takes, count: count)
            for event in score.events where t >= event.at && !rest.reduceMotion {
                if t < event.ends { doing = event; break }
                switch event.deed {
                case .drop, .under: order.insert(event.row, at: 0); arrived[event.row] = event.ends; knocks.append((event.ends, 0, 0.085))
                case .off: order.removeAll { $0 == event.row }
                case .out: order.removeAll { $0 == event.row }; knocks.append((event.ends, 0, 0.075))
                }
            }
            let tall = plan.rows.map { $0.height + $0.space }
            /// Off the screen to one side: rows take turns.
            let zoom = now.frame.zoom
            func aside(_ row: Int) -> Double { (row % 2 == 0 ? -1 : 1) * ((screen.width / 2) / zoom + 0.62) }

            var floor = 0.0
            for (place, r) in order.enumerated() {
                var press = 1 - now.presses[r]
                for knock in knocks { press += knock.give * pow(0.78, Double(place)) * HeavyLayout.ring(t - knock.at - 0.02 * Double(place), 4.6, 0.58) }
                rows[r].press = max(0.87, 1 - press); rows[r].floor = floor; rows[r].opacity = 1; rows[r].place = Double(place)
                floor += plan.rows[r].height * rows[r].press + plan.rows[r].space
            }
            if let event = doing {
                let r = event.row, s = (t - event.at) / event.takes
                switch event.deed {
                case .drop:
                    rows[r].opacity = Easing.smoothstep(s / 0.3); rows[r].floor = 0
                    rows[r].up = (1 - s * s) * (middle.y - screen.minY) / zoom
                case .under:
                    // The tower hops, and it is driven in below.
                    let lifted = tall[r] * Easing.smoothstep(s / 0.55) + 0.10 * 4 * s * (1 - s), under = min(1, max(0, (s - 0.34) / 0.58))
                    for q in order { rows[q].floor += lifted; rows[q].place += Easing.smoothstep(s) }
                    rows[r].floor = 0; rows[r].opacity = min(1, under * 5); rows[r].shift = aside(r) * pow(1 - under, 3)
                case .off:
                    // The top one goes on up when the others come down again.
                    rows[r].up = 2.4 * s * s * (0.25 + 0.75 * s)
                    for q in order where q != r { rows[q].up = 0.035 * 4 * s * (1 - s) }
                case .out:
                    // Knocked out from under them, and down they come.
                    rows[r].shift = -aside(r) * s * s * (3 - 1.2 * s) / 1.8
                    let clear = 0.38, fall = min(1, max(0, (s - clear) / (1 - clear)))
                    for q in order where q != r { rows[q].floor -= tall[r] * fall * fall }
                }
            }
            guard !rest.reduceMotion else { return }

            // Drawn back a little, so there is air over it; it wanders while it plays.
            let loose = Easing.smoothstep((t - score.loosens) / min(1.6, 0.3 * rest.span)) * (score.closes.isFinite ? 1 - Easing.smoothstep((t - score.closes) / max(0.05, min(0.7, 0.10 * rest.span))) : 1)
            let since = max(0, t - score.loosens), all = plan.height(count), area = plan.room.block
            let away = Easing.smoothstep((t - rest.takes) / min(1.8, 0.35 * rest.span))
            let high = 1.34 * all, back = min(now.frame.zoom * 0.88, area.height * 0.96 / high)
            // A long one is looked at from nearer too, now and then: the top of
            // the tower, while its foot runs out of the picture.
            let near = 1 + 0.30 * loose * (1 - cos(max(0, since - 6) * 0.29))
            now.frame.zoom *= pow(back * near * (1 + 0.05 * sin(since * 0.31)) / now.frame.zoom, away)
            now.frame.x += (0.5 + 0.03 * sin(since * 0.47) - now.frame.x) * away
            now.frame.y += (high * (0.47 + 0.30 * (1 - 1 / near)) - now.frame.y) * away

            // First by rows, then by words, then every letter for itself; and in
            // a long break back and forth between those.
            let grain = since < 7 ? 2 * Easing.smoothstep((since - 0.8) / 6.2) : 1.15 + 0.85 * cos((since - 7) * 0.26)
            var below: [Int] = []
            var stood = [Double](repeating: 0, count: count)
            for r in rows.indices {
                stood[r] = Easing.smoothstep((t - arrived[r] - 0.05) / 0.8) * loose
                if let off = score.events.first(where: { $0.deed == .off && $0.row == r && $0.at > arrived[r] }) { stood[r] *= 1 - Easing.smoothstep((t - off.at + 0.4) / 0.4) }
                rows[r].live = stood[r]
            }
            // (Where the music is not heard, what stands in for it hardly gets anything off the ground.)
            func voice(_ slot: Double) -> Double { rest.hears ? rest.voice(slot) : min(1, 1.45 * rest.voice(slot)) }
            let mean = all / Double(count), reach = min(0.12, 0.40 * mean)
            let going = doing.map { $0.deed == .under || $0.deed == .drop ? [$0.row] : [] } ?? []
            for r in order {
                guard !going.contains(r) else { continue }
                let slot = rows[r].place / Double(count), wide = 1 / Double(count)
                let whole = Self.thrown((voice(slot + 0.15 * wide) + voice(slot + 0.5 * wide) + voice(slot + 0.85 * wide)) / 3), split = min(1, grain)
                for sound in [true, false] {
                    let own = plan.stones.indices.filter { plan.stones[$0].row == r && plan.stones[$0].sound == sound }
                    guard !own.isEmpty else { continue }
                    let throwing = own.map { k -> (up: Double, press: Double) in
                        let stone = plan.stones[k], word = plan.words[stone.word]
                        let one = voice(slot + wide * (word.x + word.width / 2)), single = voice(slot + wide * (stone.left + stone.right) / 2)
                        return Self.thrown(grain < 1 ? one : one + (single - one) * (grain - 1))
                    }
                    // The one thrown least stays down: loud music that goes on
                    // and on would hold all of a row up in the air. A row of
                    // one word has nothing to stay down until it is in letters.
                    let alone = Set(own.map { plan.stones[$0].word }).count == 1 ? min(1, max(0, grain - 1)) : 1
                    let least = (throwing.map(\.up).min() ?? 0) * alone
                    for (n, k) in own.enumerated() {
                        let stone = plan.stones[k], centre = (stone.left + stone.right) / 2, thrown = throwing[n]
                        // (What stands on its reading is thrown, the reading is not.)
                        let mine = sound ? 0 : whole.up * (1 - split) + (thrown.up - least) * split, press = sound ? 0 : whole.press * (1 - split) + thrown.press * split
                        // It lies on what is under each of its ends.
                        var left = 0.0, right = 0.0, most = 0.0
                        if !below.isEmpty {
                            let inset = 0.22 * (stone.right - stone.left)
                            left = Self.under(stone.left + inset, below, plan, places); right = Self.under(stone.right - inset, below, plan, places); most = Self.under(centre, below, plan, places)
                        }
                        let broad = max(0.01, stone.right - stone.left), turn = max(-0.11, min(0.11, 0.9 * (right - left) / broad))
                        places[k] = Place(up: max(most, max(left, right) - abs(turn) * broad / 2 * 0.9) + mine * reach * stood[r], turn: turn, press: press * 0.06 * stood[r])
                    }
                    below = own
                }
            }
            now.top = floor + (order.last.map { r in plan.stones.indices.filter { plan.stones[$0].row == r }.map { places[$0].up }.max() ?? 0 } ?? 0)
        }

        /// Where the word (or the reading) a letter is of stands, before that letter is thrown.
        func pose(of k: Int, in plan: Plan) -> Pose {
            let stone = plan.stones[k], word = plan.words[stone.word], row = rows[stone.row], set = plan.rows[stone.row], course = set.course * (1 - 2 * (1 - row.press))
            var pose = Pose(opacity: row.opacity, left: word.x, floor: row.floor + row.up + (word.plain ? 0 : course), em: word.em, height: 0, ink: word.type.box.minX, foot: set.foot, tall: set.tall, centre: word.x + word.width / 2,
                            swell: 1 / row.press - 1, lean: now.lean, frame: now.frame, middle: plan.room.middle, lift: now.lift)
            pose.height = set.height * row.press - (word.plain ? 0 : course)
            if stone.sound, let sound = word.sound {
                pose.left = sound.x; pose.em = sound.em; pose.floor = row.floor + row.up; pose.height = course * set.cap / max(1e-9, set.course)
                pose.ink = sound.type.box.minX; pose.foot = 0; pose.tall = sound.type.cap; pose.centre = sound.x + sound.width / 2; pose.swell *= 1.5
            }
            return pose
        }
        /// A point of that letter's type on the stage.
        func seen(_ p: PosterPoint, of k: Int, _ pose: Pose, in plan: Plan) -> CGPoint {
            let stone = plan.stones[k], place = places[k], row = rows[stone.row], under = row.floor + row.up, centre = (stone.left + stone.right) / 2, c = cos(place.turn), n = sin(place.turn)
            let q = pose.within(p), x = (q.x - centre) * (1 + place.press), y = (q.y - under) * (1 - place.press)
            let s = pose.seen(PosterPoint(centre + row.shift + x * c - y * n, under + place.up + x * n + y * c), waist: min(1, max(0, (pose.foot - p.y) / pose.tall)))
            return CGPoint(x: s.x, y: s.y)
        }

        /// How high the course below has been thrown at a place across.
        private static func under(_ x: Double, _ below: [Int], _ plan: Plan, _ places: [Place]) -> Double {
            var up = 0.0, near = Double.infinity
            for k in below {
                let stone = plan.stones[k], off = max(0, stone.left - x, x - stone.right)
                if off < near { near = off; up = places[k].up + places[k].turn * (min(stone.right, max(stone.left, x)) - (stone.left + stone.right) / 2) }
            }
            return up
        }
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        guard let plan = before ?? after, !plan.words.isEmpty else { return }
        let loose = Loose(plan, opens: before == nil, on: rest)
        // Reduce Motion: it stands, and is only faded.
        var there = 1.0
        if rest.reduceMotion {
            if before == nil { there = Easing.smoothstep(rest.since / min(0.8, 0.3 * rest.span)) }
            if rest.gives.isFinite { there *= Easing.smoothstep((rest.left - 0.02) / min(0.8, 0.3 * rest.span)) }
        }
        var k = 0
        while k < plan.stones.count {
            // The letters of a word are filled together.
            let stone = plan.stones[k], word = plan.words[stone.word], type = stone.sound ? word.sound!.type : word.type, row = loose.rows[stone.row], pose = loose.pose(of: k, in: plan)
            var path = Path(), pictures: [(PosterType.Letter, CGPoint)] = []
            while k < plan.stones.count, plan.stones[k].word == stone.word, plan.stones[k].sound == stone.sound {
                let letter = type.letters[plan.stones[k].letter]
                for contour in letter.outline { path.addLines(contour.map { loose.seen($0 + PosterPoint(letter.x, 0), of: k, pose, in: plan) }); path.closeSubpath() }
                if let box = letter.picture { pictures.append((letter, loose.seen(PosterPoint(letter.x + box.midX, box.midY), of: k, pose, in: plan))) }
                k += 1
            }
            var opacity = row.opacity * there
            if row.up > 0 { opacity *= shows(pose, in: plan.room) }
            guard opacity > 0.004 else { continue }
            let coat = pen.coat(word.word)
            pen.fill(path, .color(coat.sung >= 1 && coat.sample.sweeps ? coat.sample.sung : coat.sample.rest), opacity)
            for (letter, at) in pictures where !pen.dry { var copy = pen.context; copy.opacity = opacity; copy.draw(Text(letter.text).font(.system(size: max(1, letter.picture!.width * pose.em * loose.now.frame.zoom * 0.9))), at: at) }
        }
        if before != nil { answer(plan, loose.now, 1, &pen) }
    }
}
