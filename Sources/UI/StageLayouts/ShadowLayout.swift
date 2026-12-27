import SwiftUI
import simd

/// Shadow: a word stands in a hard light, and the shadow at its feet is the
/// next word. As that is sung the light swings over: the shadow gets up and
/// stands in it, the old word tips back and lies down behind, and the shadow
/// after that is already running out from the feet.
///
/// A change is one turn. The word that stands and the shadow at its feet are
/// a right angle hinged on the ground, and one angle moves everything: both
/// words, the colour from shade to light, the ground gliding to the next
/// word's height, the new shadow. Nothing has a clock of its own.
///
/// What stands together is a `Stand`: a word where there is time to turn at
/// each, a few where they come too fast for that, and at the end of the line,
/// where there is time, all of it.
///
/// What goes with the words is light and ground too. A word's reading is the
/// light that falls through it: its own colour on the ground at its feet, the
/// right way up. A voice behind the lead is behind it: far back on the same
/// ground, over the lead's head, its words get up out of their own shadows.
/// In a break the letters stand where they stood and the light goes round.
enum ShadowLayout: PosterLayout {
    static let timing = LyricComposition.shadow.posterTiming!
    nonisolated static let sets: PosterSets = .all

    /// How long a turn takes with time enough.
    /// (0.46 until 27 Dec 2026, and up a tenth of a second after the voice: quicker now, up as it is sung, and still for longer.)
    nonisolated static let turn = 0.32
    /// Where in it the word is up and whole, the rest being the settling.
    nonisolated static let up = 0.80
    /// How long after the voice begins a word it is up; and at the latest, where the word before has to have been read first.
    nonisolated static let late = 0.05, latest = 0.10
    /// A word sung for so long stands by itself; quicker ones stand together,
    /// as many as make a longer stay of it.
    nonisolated static let alone = 0.33, together = 0.46
    /// The shadow starts to run out when what throws it is so far up.
    nonisolated static let pours = 0.38

    // MARK: The plan

    /// Where it is looked at from, in the room's own measure: straight at the
    /// ground line from a little above it.
    struct Eye: Equatable {
        var x: Double, away: Double, over: Double
        init(_ room: PosterRoom) { x = room.block.midX; away = 2.86 * room.block.height; over = 1.22 * room.block.height }
        /// The same eye on something so far back that it is `seen` as large: it looks along the ground there.
        init(_ eye: Eye, seen: Double) { x = eye.x; away = eye.away; over = eye.over * seen }
        /// How far below the ground line something lying `z` towards us is seen.
        func below(_ z: Double) -> Double { over * z / (away - z) }
        /// And the other way: what is seen so far below it lies so far towards us.
        func out(_ below: Double) -> Double { below * away / (over + below) }
    }

    struct Plan {
        struct Word {
            var word: PosterLine.Word, type: PosterType
            /// Its baseline's start from the middle of the ground, x to the
            /// right and y up, and one em.
            var at: PosterPoint, size: Double
            /// Its outline there.
            var outline: [[PosterPoint]]
            /// The same as it stands at rest, on the stage but for the ground's height.
            var standing: Path
            /// Which contours of it each of its letters is.
            var cuts: [Range<Int>] = []
        }
        /// A word's reading on the ground: where its middle is, how large it
        /// is across, and from where to where it lies, away from the feet.
        struct Cast {
            var word: PosterLine.Word, type: PosterType, x: Double, size: Double, from: Double, to: Double
            /// A point of the type on the ground: across, and towards us.
            func callAsFunction(_ p: PosterPoint) -> PosterPoint { PosterPoint(x + (p.x - type.box.midX) * size, from + (p.y / type.cap + 1) * (to - from)) }
        }
        struct Stand {
            var words: [Word]
            var wide: Double, high: Double
            /// The first of it that is sung, and the last.
            var onset: Double, last: Double
            /// Its shadow at rest: how far it leans to the side for its
            /// length, how long it is for its height, how far below the
            /// ground it is seen, and its outline.
            var lean = 0.0, long = 1.0, depth = 0.0, lying = Path()
            /// Its words' readings, and how far below the ground they are seen.
            var casts: [Cast] = [], reads = 0.0
        }
        var line: PosterLine, room: PosterRoom, eye: Eye
        var stands: [Stand]
        /// All of the line standing at its end, and when it would get up.
        var whole: Stand?, wholeAt = 0.0
        /// The turns to its stands but the first, which hangs on the line before.
        var turns: [Turn] = []
        /// The voices behind the lead; and how much lower the ground lies for them all through the line.
        var voices: [Voice] = [], drop = 0.0
    }

    /// A voice behind the lead, far back on the ground: every word of it a
    /// stand of its own, which gets up as it is sung.
    struct Voice {
        /// The lead's word it comes after.
        var after: Int
        /// Its words as a line, for their colours.
        var line: PosterLine
        var stands: [Plan.Stand], turns: [Turn], eye: Eye
        /// Its ground on the stage, and how tall it is.
        var ground: Double, tall: Double
        /// When its shadows run out, and when it goes down again.
        var comes: Double, goes: Double
        /// The same where another comes after it, though not before its last word has been heard.
        func goes(before next: Voice) -> Double { min(goes, max((stands.last?.onset ?? comes) + 0.25, next.comes - 0.15)) }
    }

    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan {
        let face = PosterFace.named("AvenirNext-Heavy"), eye = Eye(room), small = line.words.count > 7
        func types(_ curve: Int) -> [PosterType] { line.words.map { capped(PosterType.set($0.text.uppercased(), face, tracking: LyricScript.keepsSyllables($0.text) ? 0.02 : -0.01, curve: curve)) } }
        let cut = types(small ? 6 : 9)
        var plan = Plan(line: line, room: room, eye: eye, stands: [])
        guard !line.words.isEmpty else { return plan }
        let groups = line.timed ? groups(line) : [line.words.indices]
        plan.stands = groups.enumerated().map { k, group in stand(Array(group), line, cut, share: groups.count == 1 && group.count > 1 ? 0.66 : 0.60, eye, room, turn: k) }
        guard groups.count > 1, let last = line.words.last else { answer(&plan); return plan }
        plan.whole = stand(Array(line.words.indices), line, cut, share: 0.66, eye, room, turn: groups.count)
        plan.wholeAt = last.start + max(0.27, min(0.55, last.length * 0.46))
        plan.turns = groups.indices.dropFirst().map { k in
            let before = plan.stands[k - 1], now = plan.stands[k], next = k + 1 < groups.count ? plan.stands[k + 1].onset : line.end + 0.3
            let rest = min(now.onset - before.onset, next - now.onset), slot = now.onset - before.last
            return Turn(to: now.onset, within: min(turn, max(0.28, 0.60 * rest)), from: before.last + min(0.2, 0.2 * slot))
        }
        answer(&plan)
        return plan
    }

    /// How tall a word far back is, of the picture's height: at the least and at the most.
    nonisolated static let far = 0.048...0.080

    /// The voices behind the lead stand over the heads of all the lead's words there are while they are heard.
    private static func answer(_ plan: inout Plan) {
        let line = plan.line, room = plan.room, whole = room.picture.height, face = PosterFace.named("AvenirNext-Heavy")
        guard !line.answers.isEmpty else { return }
        let top = room.reach.height > 0 ? -room.reach.height * 0.34 : whole * 0.02
        func heard(_ answer: PosterLine.Answer) -> (from: Double, to: Double) { (answer.start - 0.42, answer.end + 0.30) }
        /// The highest head there is below them, and how wide what stands there is.
        func below(_ answer: PosterLine.Answer) -> (head: Double, wide: Double) {
            let (from, to) = heard(answer), all = plan.stands + (plan.whole.map { [$0] } ?? [])
            let seen = all.indices.filter { k in (k + 1 < all.count ? (k + 1 < plan.stands.count ? all[k + 1].onset : plan.wholeAt + turn) : .infinity) > from && (k < plan.stands.count ? all[k].onset : plan.wholeAt) - 0.3 < to + 0.3 }
            // (The last of them is moved up a little by whatever shadow the next line throws.)
            let heads = (seen.isEmpty ? [0] : seen).map { k in Scene.ground(plan, k, closes: plan.whole != nil, next: nil, alone: false) - all[k].high - (k + 1 < plan.stands.count ? 0 : 0.10 * room.block.height) }
            return (heads.min() ?? 0, all[seen.first ?? 0].wide)
        }
        // Where the lead's heads leave too little room, its ground lies lower, for the whole line.
        let need = whole * far.lowerBound * 1.64, least = line.answers.map { below($0).head - top }.min() ?? need
        plan.drop = max(0, need - least)
        var wides: [(low: Double, high: Double)] = []
        plan.voices = line.answers.map { answer in
            let (head, lead) = below(answer), high = head - top
            let types = answer.words.map { capped(PosterType.set($0.text.uppercased(), face, tracking: 0.02)) }, boxes = types.map(\.box)
            let square = answer.words.contains { LyricScript.keepsSyllables($0.text) }, gap = square ? 0.2 : 0.34
            let cap = max(0.5, types.map { -$0.box.minY }.max() ?? 0.7), room = min(room.stage.width / 2 + room.reach.width * 0.5, room.screen.width * 0.47)
            // In as few rows as they are largest in.
            var best: (size: Double, rows: [Range<Int>]) = (0, [])
            for count in 1...min(3, max(1, types.count)) {
                let rows = PosterRows.share(boxes.map { $0.width + gap }, count), wide = rows.map { $0.reduce(-gap) { $0 + boxes[$1].width + gap } }.max() ?? 1
                let size = min(2 * room / wide, high / 1.64 / cap / (1 + 1.45 * Double(count - 1)), whole * far.upperBound / cap)
                if size > best.size * 1.15 { best = (size, rows) }
            }
            let size = best.size, ground = head - 0.56 * cap * size, eye = Eye(plan.eye, seen: 0.64)
            var set = line
            set.words = answer.words; set.answers = []
            var stands: [Plan.Stand] = []
            for (r, row) in best.rows.enumerated() {
                let wide = (row.reduce(-gap) { $0 + boxes[$1].width + gap }) * size
                // Flush with one side of the lead, by turns.
                let side = (line.seed + answer.id) % 2 == 0 ? -1.0 : 1, reach = max(0, max(lead, wide) - wide) / 2, middle = side * min(reach, room - wide / 2)
                var x = middle - wide / 2
                let y = Double(best.rows.count - 1 - r) * 1.45 * cap * size
                for i in line.rightToLeft ? row.reversed() : Array(row) {
                    let at = PosterPoint(x - boxes[i].minX * size, y), outline = types[i].letters.flatMap { letter in letter.outline.map { $0.map { PosterPoint(at.x + ($0.x + letter.x) * size, at.y - $0.y * size) } } }
                    var stand = Plan.Stand(words: [.init(word: answer.words[i], type: types[i], at: at, size: size, outline: outline, standing: path(outline) { CGPoint(x: eye.x + $0.x, y: -$0.y) })],
                                           wide: boxes[i].width * size, high: y - Double(boxes[i].minY) * size, onset: answer.words[i].start, last: answer.words[i].start)
                    stand.long = 0.9; stand.lean = -side * 0.35
                    stands.append(stand)
                    x += (boxes[i].width + gap) * size
                }
            }
            stands.sort { $0.onset < $1.onset }
            let turns = stands.indices.map { k in Turn(to: stands[k].onset, within: min(0.40, max(0.24, 0.8 * (k > 0 ? stands[k].onset - stands[k - 1].onset : 0.5))), from: stands[k].onset - 0.3) }
            let (from, to) = heard(answer)
            wides.append((stands.map { $0.words[0].at.x }.min() ?? 0, stands.map { $0.words[0].at.x + $0.wide }.max() ?? 0))
            return Voice(after: answer.after, line: set, stands: stands, turns: turns, eye: eye, ground: ground, tall: (stands.map(\.high).max() ?? 0), comes: from, goes: to)
        }
        // One makes room for the next where that stands in its place.
        for i in plan.voices.indices.dropLast() where wides[i].high > wides[i + 1].low && wides[i].low < wides[i + 1].high {
            plan.voices[i].goes = plan.voices[i].goes(before: plan.voices[i + 1])
        }
    }

    /// Which words stand together: each alone where there is time for a turn
    /// to it and a look at it, else as few as give that time.
    static func groups(_ line: PosterLine) -> [Range<Int>] {
        let words = line.words, count = words.count
        func start(_ i: Int) -> Double { i < count ? words[i].start / line.real(1) : line.end / line.real(1) + 0.35 }
        var best = [Double](repeating: .infinity, count: count + 1), cut = [Int](repeating: 0, count: count + 1)
        best[0] = 0
        for end in 1...count {
            var joined = 0.0
            for from in stride(from: end - 1, through: max(0, end - 6), by: -1) {
                if from < end - 1 { joined += 0.16 + 0.12 * Double(end - from - 1) + 2 * max(0, start(from + 1) - start(from) - 0.34) }
                let cost = best[from] + joined + 5 * max(0, (from == end - 1 ? alone : together) - (start(end) - start(from)))
                if cost < best[end] { best[end] = cost; cut[end] = from }
            }
        }
        var groups: [Range<Int>] = [], end = count
        while end > 0 { groups.insert(cut[end]..<end, at: 0); end = cut[end] }
        return groups
    }

    /// Some of the line's words in rows as wide as each other, as large as
    /// the room takes with a shadow at their feet.
    private static func stand(_ group: [Int], _ line: PosterLine, _ types: [PosterType], share: Double, _ eye: Eye, _ room: PosterRoom, turn: Int) -> Plan.Stand {
        let square = group.contains { LyricScript.keepsSyllables(line.words[$0].text) }
        let area = CGSize(width: line.loud ? room.wide.width : room.block.width, height: room.block.height * share)
        // Words with their readings at their feet stand side by side, so that each has its own.
        let reads = line.timed && group.count < line.words.count && group.contains { line.words[$0].reading != nil }
        let gap = square ? 0.18 : 0.24, lead = 0.17
        // Letters stand on their baseline, a tail hanging below it; what has
        // no capitals stands on its lowest ink.
        func foot(_ i: Int) -> Double { let text = line.words[i].text, low = types[i].box.maxY; return square || text.uppercased() == text.lowercased() ? max(0, low) : low > 0.05 && low < 0.3 ? 0 : max(0, low - 0.03) }
        let boxes: [CGRect] = group.map { types[$0].box }, feet: [Double] = group.map(foot)
        func across(_ row: Range<Int>) -> Double { row.reduce(0.0) { $0 + boxes[$1].width } + gap * Double(row.count - 1) }
        func head(_ row: Range<Int>) -> Double { max(0.4, row.map { Double(-boxes[$0].minY) }.max() ?? 0.7) }
        func low(_ row: Range<Int>) -> Double { row.map { feet[$0] }.max() ?? 0 }
        // Its shadow comes towards us and so grows wider: it stays in the
        // picture at the sides, with room left to lean a little.
        let side = min(room.stage.width / 2 + room.reach.width * 0.88, room.screen.width * 0.485), least = 0.10, short = 0.62
        var best: (score: Double, rows: [Range<Int>], sizes: [Double], high: Double)?
        for count in 1...(reads ? 1 : min(8, group.count)) {
            let rows = PosterRows.share(boxes.map { $0.width + gap }, count), widths = rows.map(across), widest = widths.max() ?? 1
            // Each row as wide as the next, or nearer one size where that is larger.
            for uneven in square ? [1, 1.2] : [1, 1.3, 1.6, 2.1] {
                var sizes: [Double] = widths.map { min(area.width / $0, area.width / widest * uneven) }, high = 0.0
                for r in rows.indices {
                    high += sizes[r] * (head(rows[r]) + low(rows[r]))
                    if r > 0 { high += lead * (sizes[r - 1] + sizes[r]) / 2 }
                }
                let wide = zip(widths, sizes).map(*).max() ?? 1, edge = zip(widths, sizes).map(*).min() ?? 1
                let shrink = min(1, area.height / high, side / (wide / 2 + least * short * high + short * high * side / eye.away))
                sizes = sizes.map { $0 * shrink }; high *= shrink
                // The words' own size counts, the smallest most, and that the edges are straight.
                var mean = 0.0
                for r in rows.indices { mean += Double(rows[r].count) * sizes[r] / Double(group.count) }
                let score = (0.5 * (sizes.min() ?? 0) + 0.5 * mean) * (0.8 + 0.2 * edge / wide)
                if score > (best?.score ?? 0) * 1.01 { best = (score, rows, sizes, high) }
            }
        }
        guard let best else { return Plan.Stand(words: [], wide: 0, high: 0, onset: line.start, last: line.start) }
        let wide = zip(best.rows, best.sizes).map { across($0) * $1 }.max() ?? 1
        var words: [Plan.Word] = [], y = best.high, row = [Int: Int]()
        for (r, which) in best.rows.enumerated() {
            let size = best.sizes[r]
            y -= head(which) * size
            var x = -across(which) * size / 2
            for i in line.rightToLeft ? which.reversed() : Array(which) {
                let at = PosterPoint(x - boxes[i].minX * size, y), type = types[group[i]]
                func set(_ p: PosterPoint, _ x: Double) -> PosterPoint { PosterPoint(at.x + (p.x + x) * size, at.y - p.y * size) }
                let outline = type.letters.flatMap { letter in letter.outline.map { $0.map { set($0, letter.x) } } }
                var cuts: [Range<Int>] = []
                for letter in type.letters { let from = cuts.last?.upperBound ?? 0; cuts.append(from..<(from + letter.outline.count)) }
                words.append(.init(word: line.words[group[i]], type: type, at: at, size: size, outline: outline, standing: path(outline) { CGPoint(x: eye.x + $0.x, y: -$0.y) }, cuts: cuts))
                row[group[i]] = r
                x += (boxes[i].width + gap) * size
            }
            y -= low(which) * size
            if r + 1 < best.rows.count { y -= lead * (size + best.sizes[r + 1]) / 2 }
        }
        words.sort { $0.word.id < $1.word.id }
        var stand = Plan.Stand(words: words, wide: wide, high: best.high, onset: line.words[group[0]].start, last: line.words[group[group.count - 1]].start)
        // The light stands to the left and to the right by turns.
        let k = abs(line.seed) &+ turn, wish = [0.42, 0.46, 0.30, 0.36, 0.48][k % 5] * (k % 2 == 0 ? 1 : -1) * (group.count > 4 ? 0.6 : 1)
        func spare(_ z: Double) -> Double { (side * (eye.away - z) / eye.away - wide / 2) / max(1, z) }
        while stand.long > short, spare(stand.high * stand.long) < 0.16 { stand.long -= 0.02 }
        stand.lean = min(abs(wish), max(0, spare(stand.high * stand.long))) * (wish < 0 ? -1 : 1)
        stand.depth = eye.below(stand.high * stand.long)
        let lying = Pose(angle: 0, long: stand.long, lean: stand.lean, eye: eye)
        stand.lying = path(words.flatMap(\.outline)) { let p = lying($0); return CGPoint(x: p.x, y: p.y) }
        cast(&stand, row: row, eye, room)
        return stand
    }

    /// How large a reading is on the ground, as it is seen, of the picture's
    /// height: at the least and at the most.
    nonisolated static let read = 0.030...0.095
    /// It is lying, and looks it: so much flatter than it is set.
    nonisolated static let flat = 0.84

    /// The readings of a stand's words on the ground, each at its word's feet;
    /// those of several rows one row after the other, as they are read.
    private static func cast(_ stand: inout Plan.Stand, row: [Int: Int], _ eye: Eye, _ room: PosterRoom) {
        let whole = room.picture.height, face = PosterFace.named("AvenirNext-Heavy")
        // Clear of the tails that hang below the ground.
        var y = whole * 0.010 + max(whole * 0.006, stand.words.map { $0.type.box.maxY * $0.size - $0.at.y }.max() ?? 0)
        for r in Swift.Set(row.values).sorted() {
            let words = stand.words.filter { row[$0.word.id] == r && $0.word.reading != nil }.sorted { $0.at.x < $1.at.x }
            guard !words.isEmpty else { continue }
            let types = words.map { capped(PosterType.set(PosterLine.poster($0.word.reading ?? "").uppercased(), face, tracking: 0.02)) }
            let wide = words.map { $0.type.box.width * $0.size }, middle = words.map { $0.at.x + $0.type.box.midX * $0.size }
            // As wide as its word, where that is neither too small nor too large.
            let own = zip(types, wide).map { type, wide in max(wide, words.count == 1 ? room.block.width * 0.34 : wide * 1.06) / type.box.width * type.cap * flat }
            let size = min(max(own.min() ?? 0, whole * read.lowerBound), whole * read.upperBound) / flat
            // Those longer than their words push each other aside, all about the same middle.
            let half = types.map { $0.box.width * size / $0.cap / 2 }, space = size * 0.55
            var x = middle
            for i in x.indices.dropFirst() { x[i] = max(x[i], x[i - 1] + half[i - 1] + half[i] + space) }
            let off = zip(x, middle).map { $0 - $1 }.reduce(0, +) / Double(x.count), low = x[0] - off - half[0], high = x[x.count - 1] - off + half[x.count - 1]
            // How far to the side it may go there: what lies nearer is seen wider, and leans.
            let far = eye.out(y + size * flat), most = (room.stage.width / 2 + room.reach.width * 0.6) * (eye.away - far) / eye.away - abs(stand.lean) * 0.5 * far
            let fit = min(1, 2 * most / (high - low)), into = min(0, most - high * fit) + max(0, -most - low * fit)
            let tall = size * flat * fit
            for i in words.indices {
                stand.casts.append(.init(word: words[i].word, type: types[i], x: (x[i] - off) * fit + into, size: size * fit / types[i].cap, from: eye.out(y), to: eye.out(y + tall)))
            }
            y += tall * 1.42
            stand.reads = y - tall * 0.42
        }
    }

    /// An emoji has no outline to throw a shadow: it is on a card.
    private static func capped(_ type: PosterType) -> PosterType {
        var type = type
        for i in type.letters.indices {
            guard let box = type.letters[i].picture?.insetBy(dx: -0.06, dy: -0.06) else { continue }
            let r = box.width * 0.2, inner = box.insetBy(dx: r, dy: r)
            type.letters[i].outline = [[(inner.maxX, inner.minY, -Double.pi / 2), (inner.maxX, inner.maxY, 0), (inner.minX, inner.maxY, Double.pi / 2), (inner.minX, inner.minY, Double.pi)].flatMap { x, y, turn in
                (0...5).map { let a = turn + Double($0) / 5 * .pi / 2; return PosterPoint(x + r * cos(a), y + r * sin(a)) }
            }]
        }
        type.box = PosterType.inked(type.letters)
        return type
    }

    private static func path(_ outline: [[PosterPoint]], _ map: (PosterPoint) -> CGPoint) -> Path {
        var path = Path()
        for contour in outline { path.addLines(contour.map(map)); path.closeSubpath() }
        return path
    }

    // MARK: The turn

    /// One change: a quarter turn, slowly away and slowly home.
    struct Turn: Equatable {
        var start: Double, span: Double
        /// How far up what rises already is as it starts, when nobody has
        /// seen it lying there and there is no time for the whole way.
        var from = 0.0

        init(start: Double, span: Double, from: Double = 0) { self.start = start; self.span = span; self.from = from }
        /// Up `late` after `onset`, `latest` at the latest, and not begun before `earliest`.
        init(to onset: Double, within span: Double, from earliest: Double) {
            start = max(onset + ShadowLayout.late - ShadowLayout.up * span, min(earliest, onset - 0.04))
            self.span = min(span, (onset + ShadowLayout.latest - start) / ShadowLayout.up)
        }
        /// 0 to 1.
        func callAsFunction(_ time: Double) -> Double { Easing.smoothstep((time - start) / span) }
        var end: Double { start + span }
    }

    /// The turn to a line's first stand: from the line before, whose last
    /// word is left its moment, or from nothing.
    nonisolated static func opening(_ plan: Plan, after before: Plan?, comes: Double?) -> Turn {
        guard let first = plan.stands.first else { return Turn(start: plan.line.start, span: 0.2) }
        guard let comes, let last = before?.stands.last else {
            var opening = Turn(to: first.onset, within: turn, from: first.onset - 0.04)
            opening.from = 0.4
            return opening
        }
        let free = last.last + min(0.2, 0.2 * (first.onset - last.last)), rest = first.onset - last.onset
        var opening = Turn(to: first.onset, within: min(turn, max(0.28, 0.60 * rest)), from: max(comes, free))
        // Nobody has seen it lie there: it is on its way up as it is first seen.
        if opening.start - comes < 0.03 { opening.from = 0.4 }
        return opening
    }

    /// The turn to the whole line at its end, if there is time to read it
    /// before `leaves`.
    nonisolated static func closing(_ plan: Plan, leaves: Double, alone: Bool) -> Turn? {
        guard plan.whole != nil, PosterWhole.fits(plan.line, from: plan.wholeAt, move: up * turn, leaves: leaves, last: alone) else { return nil }
        return Turn(start: plan.wholeAt, span: turn)
    }

    /// One moment of a line and its neighbours: every turn on it, and where
    /// the ground is. Both lines of a hand-over work out the same.
    struct Scene {
        var plan: Plan, time: Double, still: Bool
        var turns: [Turn]
        /// The whole line stands last on it.
        var closes: Bool
        /// The turn to the next line; and when this one leaves, if none follows.
        var out: Turn?, exit: Double
        /// When its first shadow may be seen, and the turn before that.
        var comes: Double?, thrower: Turn?
        var ground: Double
        /// What stands of the line before, and the turn to it, where it still has readings at its feet.
        var last: (stand: Plan.Stand, turn: Turn?)?
        /// The lean of what gets up next, by which the last one goes down.
        private var after: Double

        init(_ plan: Plan, before: Plan?, after: Plan?, on stage: PosterStage) {
            let before = before?.stands.isEmpty == false ? before : nil, after = after?.stands.isEmpty == false ? after : nil
            self.plan = plan; time = stage.time; still = stage.reduceMotion; comes = stage.comes; exit = stage.exitStart
            turns = [ShadowLayout.opening(plan, after: before, comes: stage.comes)] + plan.turns
            out = stage.goes.flatMap { goes in after.map { ShadowLayout.opening($0, after: plan, comes: goes) } }
            let close = still ? nil : ShadowLayout.closing(plan, leaves: out?.start ?? stage.exitStart, alone: out == nil)
            closes = close != nil
            if let close { turns.append(close) }
            self.after = after?.stands.first?.lean ?? 0
            ground = 0
            // The ground as the line before has it, moving on with its turns,
            // then this line's own.
            if let before, let comes {
                let close = ShadowLayout.closing(before, leaves: turns[0].start, alone: false), old = before.turns + (close.map { [$0] } ?? [])
                thrower = old.last
                if before.line.reads { last = close.flatMap { time > $0.start ? $0 : nil }.map { (before.whole ?? before.stands[0], $0) } ?? (before.stands[before.stands.count - 1], nil) }
                // A line of one stand is let get up first.
                if old.isEmpty { self.comes = max(comes, before.stands[0].onset + 0.2) }
                // (Through a break the shadow of the word after it does not lie there, and dots throw none ahead of them onto what is being sung.)
                if before.line.rest { self.comes = max(comes, turns[0].start - 0.34) } else if plan.line.rest { self.comes = turns[0].start - 0.31 }
                ground = Self.ground(before, 0, closes: close != nil, next: plan, alone: false)
                for (k, turn) in old.enumerated() { ground += (Self.ground(before, k + 1, closes: close != nil, next: plan, alone: false) - ground) * turn(time) }
            } else { ground = Self.ground(plan, 0, closes: closes, next: after, alone: out == nil) }
            for k in turns.indices {
                let on = ease(turns[k], k)
                guard on > 0 else { return }
                ground += (Self.ground(plan, k, closes: closes, next: out == nil ? nil : after, alone: out == nil && stage.comes == nil) - ground) * on
            }
            if let out, let after { ground += (Self.ground(after, 0, closes: false, next: nil, alone: false) - ground) * out(time) }
        }

        private func ease(_ turn: Turn, _ k: Int) -> Double {
            if still { return time >= (k < plan.stands.count ? plan.stands[k].onset : turn.start) ? 1 : 0 }
            return turn(time)
        }

        func stand(_ k: Int) -> Plan.Stand { k < plan.stands.count ? plan.stands[k] : plan.whole ?? plan.stands[k - 1] }

        /// Where the ground lies for stand `k`: it and the shadow at its feet
        /// in the middle of the room together. A line of one stand cannot
        /// know what follows, so there a shadow of the usual depth is allowed for.
        static func ground(_ plan: Plan, _ k: Int, closes: Bool, next: Plan?, alone: Bool) -> Double {
            let block = plan.room.block, stand = k < plan.stands.count ? plan.stands[k] : plan.whole ?? plan.stands[k - 1], depth: Double
            if k + 1 < plan.stands.count { depth = max(stand.reads, plan.stands[k + 1].depth) }
            else if k + 1 == plan.stands.count, closes { depth = max(stand.reads, plan.whole?.depth ?? 0) }
            else if k == 0 { depth = max(stand.reads, alone ? 0 : 0.30 * block.height) }
            else { depth = max(stand.reads, next?.stands.first?.depth ?? 0) }
            return block.midY + (stand.high - depth) / 2 + plan.drop
        }

        /// How stand `k` is now; nil if it is not to be seen.
        func pose(_ k: Int) -> Pose? {
            let stand = stand(k), rise = k == 0 && time < turns[0].start ? 0 : ease(turns[k], k)
            // How far its shadow has run out: with the turn before its own.
            var thrown = 1.0, last = 0.0
            if k == 0, rise <= 0, plan.line.rest { return nil }
            if k > 0 {
                thrown = Easing.smoothstep((ease(turns[k - 1], k - 1) - pours) / (1 - pours)); last = self.stand(k - 1).lean
            } else if let comes, turns[0].from == 0 {
                thrown = min(Easing.smoothstep((time - comes) / 0.30), Easing.smoothstep(((thrower.map { $0(time) } ?? 1) - pours) / (1 - pours)))
            } else if rise <= 0 { return nil }
            guard thrown > 0.001 else { return nil }
            var pose = Pose(angle: 0, long: stand.long * thrown, lean: 0, eye: plan.eye)
            // The light comes round as the shadow runs out.
            pose.lean = last * 0.7 + (stand.lean - last * 0.7) * thrown
            pose.ground = ground; pose.resting = thrown >= 1
            guard rise > 0 else { return pose }
            let angle = turns[k].from + (1 - turns[k].from) * rise
            pose.angle = angle * .pi / 2
            pose.long = (stand.long + (1 - stand.long) * Easing.smoothstep(angle)) * thrown
            pose.lit = Easing.smoothstep((angle - 0.14) / 0.35)
            pose.solid = Easing.smoothstep((angle - 0.10) / 0.24)
            pose.resting = rise >= 1
            if turns[k].from > 0, !still { pose.opacity = Easing.smoothstep((time - turns[k].start) / 0.06) }
            let fall = k + 1 < turns.count ? ease(turns[k + 1], k + 1) : out.map { $0(time) } ?? (still ? 0 : Easing.smoothstep((time - exit) / 0.40))
            guard fall > 0 else { return pose }
            // On over the hinge, the way what gets up under it comes.
            pose.angle += fall * .pi / 2; pose.resting = false
            if pose.angle > .pi / 2 { pose.lean = k + 1 < turns.count ? self.stand(k + 1).lean : after; pose.long = 1 }
            pose.lit *= 1 - Easing.smoothstep((fall - 0.08) / 0.66)
            pose.opacity *= 1 - Easing.smoothstep((fall - 0.30) / 0.58)
            return pose.opacity > 0.004 ? pose : nil
        }
    }

    /// How a stand is at a moment: 0 lying towards us as a shadow, a quarter
    /// turn standing, half a turn lying away behind.
    struct Pose {
        var angle: Double, long: Double, lean: Double, eye: Eye
        var ground = 0.0
        /// 0 in the shade, 1 in the light; how nearly it lets nothing through
        /// though in the shade; and how much of it is there at all.
        var lit = 0.0, solid = 0.0, opacity = 1.0
        /// Just as it was set, lying or standing: nothing to work out.
        var resting = false

        init(angle: Double, long: Double, lean: Double, eye: Eye) { self.angle = angle; self.long = long; self.lean = lean; self.eye = eye }

        /// A point of the stand (from the middle of the ground, y up) on the
        /// stage, but for the ground's height.
        func callAsFunction(_ p: PosterPoint) -> PosterPoint {
            let z = p.y * cos(angle) * long, near = eye.away / (eye.away - z)
            return PosterPoint(eye.x + (p.x + z * lean) * near, eye.over * (near - 1) - p.y * sin(angle) * near)
        }
        func place(_ p: PosterPoint) -> PosterPoint { self(p) + PosterPoint(0, ground) }
    }

    // MARK: A break

    /// Where a line left its ground: a break takes it over from there. (A line
    /// of one stand has it a little lower where another came before it.)
    private struct Ground: Hashable { let line: Int, room: PosterRoom }
    private static var grounds: [Ground: Double] = [:]

    /// One of the lights of a break: how far to the side it throws its shadows
    /// and how long, and how strong they are.
    struct Lamp: Equatable { var lean: Double, long: Double, strong: Double, slot: Double }

    /// The lights `since` seconds into a break with `left` to go. There is one
    /// and it goes round; after a while a second comes in from the other side,
    /// and goes again, each at its own pace.
    nonisolated static func lamps(since: Double, left: Double, from lean: Double) -> [Lamp] {
        let side = lean < 0 ? -1.0 : 1, passing = since > 9 ? pow(sin((since - 9) / 17 * .pi), 2) : 0, two = passing * Easing.smoothstep((left - 3) / 2.5)
        return [Lamp(lean: side * 0.62 * cos(since * 0.40), long: 0.84 + 0.16 * sin(since * 0.31), strong: 1 - 0.20 * two, slot: 0),
                Lamp(lean: -side * 0.70 * cos(since * 0.27 + 0.5), long: 0.88 - 0.16 * sin(since * 0.43), strong: 0.74 * two, slot: 0.16)].filter { $0.strong > 0.01 }
    }

    /// Every few seconds of a break the letters change places with their
    /// shadows, one after the other across the stage: how far on the letter
    /// `along` it is in that, 0 to 1 (at both it stands).
    nonisolated static func changes(_ along: Double, since: Double, left: Double) -> Double {
        let every = 7.4, first = 3.6, n = ((since - first) / every).rounded(.down), at = since - first - n * every
        guard n >= 0, left + at > 5.4 else { return 0 }
        return min(1, max(0, (at - 1.05 * (Int(n) % 2 == 0 ? along : 1 - along)) / 0.78))
    }

    /// The music as something heavy follows it. The bands jump up at a beat,
    /// which a long shadow cannot: here they push it, and it comes and goes with its own weight.
    struct Weight {
        private(set) var bands = [Double](repeating: 0, count: PosterRest.bandCount)
        private var speeds = [Double](repeating: 0, count: PosterRest.bandCount), at = -Double.infinity, takes = Double.nan

        /// `hz`: how quickly it answers. The same moment twice changes nothing.
        mutating func follow(_ rest: PosterRest, hz: Double) {
            let dt = rest.time - at, goals = bands.indices.map { rest.voice(Double($0) / Double(PosterRest.bandCount - 1)) }
            // (After a jump in the song it starts anew.)
            guard rest.takes == takes, dt > -0.1, dt < 0.6 else { bands = goals; speeds = speeds.map { _ in 0 }; at = rest.time; takes = rest.takes; return }
            guard dt > 0 else { return }
            let w = 2 * .pi * hz, fade = exp(-w * dt)
            for i in bands.indices {
                let off = bands[i] - goals[i], push = speeds[i] + w * off
                bands[i] = goals[i] + (off + push * dt) * fade; speeds[i] = (speeds[i] - w * push * dt) * fade
            }
            at = rest.time
        }
        /// As `PosterRest.voice`.
        func voice(_ slot: Double) -> Double {
            let at = min(1, max(0, slot)) * Double(bands.count - 1), i = min(bands.count - 2, Int(at)), u = at - Double(i)
            return bands[i] * (1 - u) + bands[i + 1] * u
        }
    }
    private static var weight = Weight()

    /// How a break goes over into the next line: its last seconds, 0 to 1
    /// each. First the old shadows draw in, then the next word's runs out, as
    /// before any word; then all of it turns.
    struct Close: Equatable {
        var draws = 0.0, throwing = 0.0, turns = 0.0
        init(left: Double, span: Double) {
            guard left.isFinite else { return }
            let whole = min(2.7, 0.62 * span), turn = min(0.42, 0.3 * span), at = (whole - left) / (whole - turn)
            draws = Easing.smoothstep(at / 0.50); throwing = Easing.smoothstep((at - 0.40) / 0.45); turns = min(1, max(0, 1 - left / turn))
        }
    }

    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {
        let before = before?.stands.isEmpty == false ? before : nil, after = after?.stands.isEmpty == false ? after : nil
        let close = Close(left: rest.left, span: rest.span)
        if !rest.reduceMotion { weight.follow(rest, hz: 2.4) }
        var ground = 0.0
        if let before {
            // As the line left it: the last of it that stood, and where.
            let stage = PosterStage(time: rest.takes, line: before.line, exitStart: rest.takes, room: rest.room, reduceMotion: rest.reduceMotion, rests: true)
            let scene = Scene(before, before: nil, after: nil, on: stage), stand = scene.stand(scene.turns.count - 1)
            ground = grounds[Ground(line: before.line.id, room: before.room)] ?? scene.ground
            let dance = rest.room.block.midY + (stand.high - 0.55 * deepest(rest.room)) / 2
            ground += (dance - ground) * Easing.smoothstep(rest.since / min(1.6, 0.4 * rest.span)) * (rest.reduceMotion ? 0 : 1)
            if let after { ground += (Scene.ground(after, 0, closes: after.whole != nil, next: nil, alone: false) - ground) * (rest.reduceMotion ? 0 : close.draws) }
            var up = Pose(angle: .pi / 2, long: 1, lean: 0, eye: before.eye), fades = 1.0
            up.ground = ground; up.lit = 1; up.solid = 1; up.resting = true
            if rest.reduceMotion { fades = rest.gives.isFinite ? Easing.smoothstep(rest.left / 1.4) : 1 } else if close.turns > 0 {
                let fall = Easing.smoothstep(close.turns)
                up.angle += fall * .pi / 2; up.resting = false; up.lean = after?.stands.first?.lean ?? 0
                up.lit = 1 - Easing.smoothstep((fall - 0.08) / 0.66); up.opacity = 1 - Easing.smoothstep((fall - 0.30) / 0.58)
            }
            var late = scene, letters: [Piece] = [], changing = false
            late.time = rest.time
            answers(before, after: nil, late, fades: fades, with: &pen)
            pen.context.translateBy(x: 0, y: ground)
            if !rest.reduceMotion {
                let out = Easing.smoothstep(rest.since / min(1.1, 0.3 * rest.span)) * (1 - close.draws)
                let lamps = lamps(since: rest.since, left: rest.left, from: stand.lean)
                letters = pieces(stand) { changes($0, since: rest.since, left: rest.left) }
                shadows(stand, letters, before.eye, lamps, out: out, rest, with: &pen)
                if let lamp = lamps.first, letters.contains(where: { $0.turned > 0 && $0.turned < 1 }) { change(stand, letters, before.eye, lamp, rest, with: &pen); changing = true }
            }
            read(stand, up, fades: fades, out: rest.reduceMotion ? 1 : 1 - Easing.smoothstep(rest.since / min(0.6, 0.3 * rest.span)), with: &pen)
            if !changing { paint(stand, up, fades: fades, with: &pen) }
            pen.context.translateBy(x: 0, y: -ground)
        }
        guard let after, let next = after.stands.first else { return }
        // What the next line's first word throws is there before it: at the feet of the old one, or where nothing stands yet, all through the break.
        var own = PosterPen(context: pen.context, ink: pen.ink, line: after.line, time: rest.time, scale: pen.scale, still: rest.reduceMotion)
        own.dry = pen.dry
        own.context.translateBy(x: 0, y: before == nil || rest.reduceMotion ? Scene.ground(after, 0, closes: after.whole != nil, next: nil, alone: false) : ground)
        var pose = Pose(angle: 0, long: next.long, lean: next.lean, eye: after.eye)
        if rest.reduceMotion {
            guard before == nil else { return }
            paint(next, pose, fades: Easing.smoothstep(rest.since / 1.4) * Easing.smoothstep(rest.left / 1.4), with: &own)
            return
        }
        if before == nil, close.throwing < 1 {
            // Its own dance, which comes to rest as it will lie at its feet.
            let out = Easing.smoothstep(rest.since / min(2.2, 0.35 * rest.span))
            shadows(next, pieces(next) { _ in 0 }, after.eye, lamps(since: rest.since, left: rest.left, from: next.lean), out: out, to: close.throwing, rest, with: &own)
            return
        }
        guard close.throwing > 0.001 else { return }
        pose.long = next.long * (before == nil ? 1 : close.throwing); pose.lean = next.lean
        pose.resting = close.throwing >= 1 && close.turns <= 0
        pose.angle = 0.34 * Easing.smoothstep(close.turns) * .pi / 2
        pose.lit = 0; pose.solid = Easing.smoothstep((close.turns - 0.10) / 0.24); pose.opacity = 1 - Easing.smoothstep((close.turns - 0.5) / 0.5)
        paint(next, pose, fades: 1, with: &own)
    }

    /// How far below the ground the longest shadow of a break is seen.
    nonisolated static func deepest(_ room: PosterRoom) -> Double { room.picture.height * 0.36 }

    /// One letter of what stands in a break: its outline, where along the
    /// stand it is, and how far on it is in changing places with its shadow.
    private struct Piece { var word: Int, outline: ArraySlice<[PosterPoint]>, along: Double, turned: Double }

    private static func pieces(_ stand: Plan.Stand, _ turned: (Double) -> Double) -> [Piece] {
        stand.words.indices.flatMap { w in stand.words[w].cuts.compactMap { cut -> Piece? in
            let outline = stand.words[w].outline[cut]
            guard let edge = outline.first else { return nil }
            var low = Double.infinity, high = -Double.infinity
            for point in edge { low = min(low, point.x); high = max(high, point.x) }
            let along = min(1, max(0, (low + high) / 2 / max(1, stand.wide) + 0.5))
            return Piece(word: w, outline: outline, along: along, turned: turned(along))
        } }
    }

    /// The shadows of what stands, one for every light, each letter's as long
    /// as its part of the music is loud: the deep notes to the left, the high
    /// ones to the right. `to`: how far they have come to lie as before a turn.
    private static func shadows(_ stand: Plan.Stand, _ pieces: [Piece], _ eye: Eye, _ lamps: [Lamp], out: Double, to still: Double = 0, _ rest: PosterRest, with pen: inout PosterPen) {
        guard out > 0.004, !stand.words.isEmpty else { return }
        let cast = shade(plain(pen.coat(stand.words[stand.words.count / 2].word).sample.rest, pen), pen.ink), reach = eye.out(deepest(rest.room)) / max(1, stand.high)
        for (l, lamp) in lamps.enumerated() {
            var path = Path()
            for piece in pieces {
                // One that has got up throws the next.
                let there = piece.turned <= 0 || piece.turned >= 1 ? 1 : Easing.smoothstep((piece.turned - 0.55) / 0.45)
                guard there > 0.01 else { continue }
                let long = reach * lamp.long * (0.20 + 1.0 * weight.voice(piece.along + lamp.slot * (1 - 2 * piece.along))), lying = Pose(angle: 0, long: (long + (stand.long - long) * still) * out * there, lean: lamp.lean + (stand.lean - lamp.lean) * still, eye: eye)
                add(piece.outline, lying, to: &path)
            }
            pen.fill(path, .color(cast.paint), cast.strength * (lamp.strong + (1 - lamp.strong) * (l == 0 ? still : 0)) * min(1, out * 6))
        }
    }

    private static func add(_ outline: ArraySlice<[PosterPoint]>, _ pose: Pose, to path: inout Path) {
        for contour in outline { path.addLines(contour.map { let p = pose($0); return CGPoint(x: p.x, y: p.y) }); path.closeSubpath() }
    }

    /// The letters that are changing places with their shadows: the old one
    /// goes down behind, and what lay at its feet is up in its place.
    private static func change(_ stand: Plan.Stand, _ pieces: [Piece], _ eye: Eye, _ lamp: Lamp, _ rest: PosterRest, with pen: inout PosterPen) {
        let reach = eye.out(deepest(rest.room)) / max(1, stand.high)
        for (w, word) in stand.words.enumerated() {
            let own = pieces.filter { $0.word == w }
            guard own.contains(where: { $0.turned > 0 && $0.turned < 1 }) else { one(word, stand, eye, with: &pen); continue }
            let coat = pen.coat(word.word), colour = plain(coat.sample.sweeps ? coat.sample.sung : coat.sample.rest, pen), cast = shade(plain(coat.sample.rest, pen), pen.ink), lit = Tone(colour: colour, strength: 1)
            var standing = Path()
            for piece in own {
                guard piece.turned > 0, piece.turned < 1 else { add(piece.outline, Pose(angle: .pi / 2, long: 1, lean: 0, eye: eye), to: &standing); continue }
                let u = Easing.smoothstep(piece.turned), was = reach * lamp.long * (0.20 + 1.0 * weight.voice(piece.along))
                for falls in [true, false] {
                    let angle = (falls ? 1 + u : u) * .pi / 2, light = falls ? 1 - Easing.smoothstep((u - 0.08) / 0.66) : Easing.smoothstep((u - 0.14) / 0.35)
                    let pose = Pose(angle: angle, long: falls ? 1 : was + (1 - was) * Easing.smoothstep(u * 1.4), lean: lamp.lean, eye: eye), tone = cast.to(lit, light, solid: (falls ? 1 : Easing.smoothstep((u - 0.10) / 0.24)) * (1 - pen.ink.dark))
                    var path = Path(); add(piece.outline, pose, to: &path)
                    pen.fill(path, .color(tone.paint), tone.strength * (falls ? 1 - Easing.smoothstep((u - 0.30) / 0.58) : 1))
                }
            }
            pen.fill(standing, .color(lit.paint))
        }
    }
    private static func one(_ word: Plan.Word, _ stand: Plan.Stand, _ eye: Eye, with pen: inout PosterPen) {
        var alone = stand, up = Pose(angle: .pi / 2, long: 1, lean: 0, eye: eye)
        alone.words = [word]; up.lit = 1; up.solid = 1; up.resting = true
        paint(alone, up, fades: 1, with: &pen)
    }

    // MARK: Drawing

    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen) {
        guard !here.stands.isEmpty else { return }
        let scene = Scene(here, before: before, after: after, on: stage)
        let seen = scene.turns.indices.compactMap { k in scene.pose(k).map { (k, $0) } }
        if stage.rests { if grounds.count > 60 { grounds.removeAll() }; grounds[Ground(line: here.line.id, room: here.room)] = scene.ground }
        answers(here, after: after, scene, fades: stage.fades, with: &pen)
        pen.context.translateBy(x: 0, y: scene.ground)
        // The shadow first, then what goes down, then what gets up before it.
        for lying in [true, false] {
            for (k, pose) in seen where (pose.angle == 0) == lying { paint(scene.stand(k), pose, fades: stage.fades, with: &pen) }
        }
        // (Over what gets up beneath them, as long as they are there to be read; those of the line before, too.)
        if let last = scene.last, let line = stage.before, scene.turns[0](stage.time) < 1 {
            var old = PosterPen(context: pen.context, ink: pen.ink, line: line, time: stage.time, scale: pen.scale, tiles: pen.tiles), pose = Pose(angle: .pi / 2 * ((last.turn?(stage.time) ?? 1) + scene.turns[0](stage.time)), long: 1, lean: 0, eye: here.eye)
            old.dry = pen.dry; pose.resting = false
            read(last.stand, pose, fades: 1, with: &old)
        }
        for (k, pose) in seen { read(scene.stand(k), pose, fades: stage.fades, with: &pen) }
        pen.context.translateBy(x: 0, y: -scene.ground)
    }

    /// How a word far back is at `time`: a shadow on the ground, up, or going down behind; nil if it is not there.
    nonisolated static func pose(_ k: Int, of voice: Voice, at time: Double, leaves: Double = .infinity, still: Bool = false) -> Pose? {
        let stand = voice.stands[k], goes = min(voice.goes + 0.06 * Double(k), leaves)
        var pose = Pose(angle: 0, long: stand.long, lean: stand.lean, eye: voice.eye)
        pose.ground = voice.ground
        if still { pose.angle = .pi / 2; pose.long = 1; pose.lit = 1; pose.solid = 1; pose.resting = true; return pose }
        let thrown = Easing.smoothstep((time - voice.comes - 0.04 * Double(k)) / 0.32), rise = voice.turns[k](time), fall = Easing.smoothstep((time - goes) / 0.40)
        guard thrown > 0.01, fall < 1 else { return nil }
        pose.angle = (rise + fall) * .pi / 2; pose.long = (stand.long + (1 - stand.long) * rise) * thrown
        pose.lit = Easing.smoothstep((rise - 0.14) / 0.35) * (1 - Easing.smoothstep((fall - 0.08) / 0.66)); pose.solid = Easing.smoothstep((rise - 0.10) / 0.24)
        pose.opacity = 1 - Easing.smoothstep((fall - 0.30) / 0.58); pose.resting = rise >= 1 && fall <= 0
        return pose
    }

    /// The voices behind the lead, behind it.
    private static func answers(_ here: Plan, after: Plan?, _ scene: Scene, fades: Double, with pen: inout PosterPen) {
        guard !here.voices.isEmpty else { return }
        let sung = here.line.words.last { scene.time >= $0.start }?.id ?? -1, now = here.voices.last { $0.after <= sung }
        for voice in here.voices {
            // (Where nothing moves the time stands at the lead's newest word: they come with that.)
            if scene.still { guard voice.after == now?.after, sung - voice.after < 2 else { continue } } else { guard scene.time > voice.comes, scene.time < voice.goes + 1.2 else { continue } }
            var own = PosterPen(context: pen.context, ink: pen.ink, line: voice.line, time: scene.still ? max(scene.time, voice.goes) : scene.time, scale: pen.scale, tiles: pen.tiles, still: scene.still)
            own.dry = pen.dry
            // The next line's first word may be taller: they stand further up from then on.
            var ground = voice.ground
            if let out = scene.out, let next = after?.stands.first, let after {
                let head = Scene.ground(after, 0, closes: false, next: nil, alone: false) - next.high - 0.05 * here.room.picture.height
                ground += min(0, max(head, here.room.screen.minY + here.room.reach.height * 0.5 + voice.tall) - ground) * out(scene.time)
            }
            own.context.translateBy(x: 0, y: ground)
            let leaves = after?.voices.first.map { voice.goes(before: $0) } ?? .infinity
            for k in voice.stands.indices {
                guard let pose = pose(k, of: voice, at: scene.time, leaves: leaves, still: scene.still) else { continue }
                // Up, it throws its own shadow: it stands on that ground too.
                var feet = pose
                let up = pose.angle / (.pi / 2), out = Easing.smoothstep((up - 0.55) / 0.45) * pose.opacity
                feet.angle = 0; feet.long = voice.stands[k].long * out; feet.lean = voice.stands[k].lean; feet.resting = false
                if out > 0.02 { paint(voice.stands[k], feet, fades: fades, with: &own) }
                paint(voice.stands[k], pose, fades: fades, with: &own)
            }
        }
    }

    /// How far out a stand's readings are for how far up it is: once it all but
    /// stands the light falls through it, and is gone as it goes down.
    nonisolated static func shines(_ pose: Pose) -> Double {
        let up = pose.angle / (.pi / 2)
        return up <= 1 ? Easing.smoothstep((up - 0.45) / 0.5) : 1 - Easing.smoothstep((up - 1) / 0.40)
    }

    /// The readings of a stand, on the ground at its feet.
    private static func read(_ stand: Plan.Stand, _ pose: Pose, fades: Double, out: Double = 1, with pen: inout PosterPen) {
        let out = out * shines(pose)
        guard !stand.casts.isEmpty, out > 0.02 else { return }
        let lying = Pose(angle: 0, long: out, lean: stand.lean * 0.5, eye: pose.eye)
        for cast in stand.casts { pen.word(cast.type, cast.word, opacity: fades * min(1, out * 2)) { lying(cast($0)) } }
    }

    /// A colour as it is mixed, and how much shows through it.
    private struct Tone {
        var colour: SIMD3<Double>, strength: Double
        /// On the way to `other`; `solid` lets less show through it, but makes it no brighter.
        func to(_ other: Tone, _ amount: Double, solid: Double) -> Tone {
            let whole = strength + (other.strength - strength) * max(amount, solid)
            return Tone(colour: (colour * strength * (1 - amount) + other.colour * other.strength * amount) / max(0.01, whole), strength: whole)
        }
        var paint: Color { Color(.sRGB, red: colour.x, green: colour.y, blue: colour.z) }
    }

    /// What a word is in the shade: dark, with something of its own colour in
    /// it. On a picture that is all but black it is that colour, faintly;
    /// under dark type on a light one, a soft grey.
    private static func shade(_ own: SIMD3<Double>, _ ink: LyricInk) -> Tone {
        let black = 1 - Easing.smoothstep((ink.backdrop - 0.020) / 0.004), dark = min(1, max(0, ink.dark))
        let light = Tone(colour: own * own * 0.05 * (1 - black) + own * black, strength: 0.88 - 0.64 * black)
        return Tone(colour: light.colour * (1 - dark) + own * 0.4 * dark, strength: light.strength * (1 - dark) + 0.34 * dark)
    }

    private static func plain(_ colour: Color, _ pen: PosterPen) -> SIMD3<Double> {
        let c = colour.resolve(in: pen.context.environment)
        return pointwiseMin(SIMD3(repeating: 1), pointwiseMax(SIMD3(), SIMD3(Double(c.red), Double(c.green), Double(c.blue))))
    }

    private static func paint(_ stand: Plan.Stand, _ pose: Pose, fades: Double, with pen: inout PosterPen) {
        let pen0 = pen, opacity = pose.opacity * fades
        guard opacity > 0.004 else { return }
        func plain(_ colour: Color) -> SIMD3<Double> { Self.plain(colour, pen0) }
        func on(_ p: PosterPoint) -> CGPoint { let q = pose(p); return CGPoint(x: q.x, y: q.y) }
        let middle = stand.words[stand.words.count / 2].word, cast = shade(plain(pen.coat(middle).sample.rest), pen.ink)
        if pose.angle == 0 {
            // One shadow, of one tone.
            pen.fill(pose.resting ? stand.lying : path(stand.words.flatMap(\.outline), on), .color(cast.paint), opacity * cast.strength)
            return
        }
        for word in stand.words {
            let coat = pen.coat(word.word, waiting: 0), lit = pose.lit * (0.60 + 0.40 * coat.waiting) // Up, but still to be sung: half in the shade.
            let tile = pen.tiles ? coat.waiting * pose.lit : 0
            func tone(_ colour: Color) -> Tone { cast.to(Tone(colour: plain(colour), strength: 1), lit, solid: pose.solid * (1 - pen.ink.dark)) }
            if tile > 0 { pen.fill(path([card(word)], on), .color(pen.ink.tileColour), opacity * tile) }
            let path = pose.resting ? word.standing : path(word.outline, on), rest = tone(coat.sample.rest)
            if tile > 0.5 { pen.fill(path, .color(pen.ink.tileText), opacity) }
            else if coat.sample.sweeps, coat.sung > 0 {
                let sung = tone(coat.sample.sung), box = word.type.box, right = pen.line.rightToLeft, y = word.at.y - box.midY * word.size, at = -0.06 + 1.12 * coat.sung
                func edge(_ x: Double) -> CGPoint { on(PosterPoint(word.at.x + x * word.size, y)) }
                pen.fill(path, coat.sung >= 1 ? .color(sung.paint) : .linearGradient(Gradient(stops: [.init(color: sung.paint, location: max(0, at - 0.06)), .init(color: rest.paint, location: min(1, at + 0.06))]),
                                                                                     startPoint: edge(right ? box.maxX : box.minX), endPoint: edge(right ? box.minX : box.maxX)), opacity * sung.strength)
            } else { pen.fill(path, .color(rest.paint), opacity * rest.strength) }
            guard !pen.dry, lit > 0.01 else { continue }
            for letter in word.type.letters {
                guard let box = letter.picture else { continue }
                func corner(_ x: Double, _ y: Double) -> CGPoint { on(word.at + PosterPoint(letter.x + x, -y) * word.size) }
                let a = corner(box.minX, box.minY), b = corner(box.maxX, box.minY), c = corner(box.minX, box.maxY), size = 100.0
                var copy = pen.context
                copy.opacity = opacity * lit
                copy.concatenate(CGAffineTransform(a: (b.x - a.x) / size, b: (b.y - a.y) / size, c: (c.x - a.x) / size, d: (c.y - a.y) / size, tx: a.x, ty: a.y))
                copy.draw(Text(letter.text).font(.system(size: size * 0.86)), at: CGPoint(x: size / 2, y: size / 2))
            }
        }
    }

    /// The tile under a word, where words wear them.
    private static func card(_ word: Plan.Word) -> [PosterPoint] {
        let box = word.type.box.insetBy(dx: -0.07, dy: -0.07)
        return [(box.minX, box.minY), (box.maxX, box.minY), (box.maxX, box.maxY), (box.minX, box.maxY)].map { PosterPoint(word.at.x + $0.0 * word.size, word.at.y - $0.1 * word.size) }
    }
}
