import CoreText
import SwiftUI
import simd

/// How Dynamic's lines are set. All sizes are shares of the part of the screen a line has: two thirds of it on one side for a
/// verse, all of it for a chorus (`Setter.box`), and for a title that part clear of the screen's edges (`Setter.safe`). Words
/// set down that come too near one another are made smaller and moved apart (`Setter.tidy`), which is what makes their rows
/// uneven. A page is worked out once; what moves is `DynamicMotion`'s.
extension DynamicLayout {
    /// Its typefaces: tall capitals, letters as heavy as they come, both at once, a slanted one with serifs, and a typewriter's,
    /// spaced out in capitals or as it types.
    enum Face: Int, CaseIterable, Hashable {
        case tall, heavy, block, serif, mono, typed
        /// The one it is set in: in a mix that has one typeface for all its layouts, its large words are in that.
        @MainActor private var told: Face { PosterFace.one && (self == .tall || self == .heavy || self == .serif) ? .block : self }
        @MainActor var capitals: Bool { told == .tall || told == .block || told == .mono }
        @MainActor var tracking: Double { switch told { case .tall: return 0.012; case .heavy: return -0.022; case .block: return 0.004; case .serif: return -0.01; case .mono: return 0.20; case .typed: return 0 } }
        /// Between two words, in ems.
        @MainActor var gap: Double { switch told { case .tall: return 0.23; case .heavy: return 0.24; case .block: return 0.21; case .serif: return 0.24; case .mono: return 0.62; case .typed: return 0.60 } }

        /// How much of the height of a row its capitals take up. Every height a line is set by is a row's, the air over and under
        /// the letters in it: rows set at their full height touch.
        @MainActor var fills: Double { told == .block ? 0.86 : 0.75 }

        @MainActor private static var known: [Face: CTFont] = [:]
        @MainActor var font: CTFont {
            if let own = PosterFace.own { return own }
            let face = told
            if let font = Self.known[face] { return font }
            let font: CTFont
            switch face {
            case .tall: font = PosterFace.flowing(weight: 780, width: 56)
            case .heavy: font = PosterFace.flowing(weight: 1000, width: 98)
            case .block: font = PosterFace.flowing(weight: 1000, width: 62)
            case .serif:
                let system = NSFont.systemFont(ofSize: 1000, weight: .medium).fontDescriptor
                // (Cut for reading, not for a poster: the large cut has hairlines that are lost on a picture.)
                font = (system.withDesign(.serif)?.withSymbolicTraits(.italic)).map { CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes($0 as CTFontDescriptor, [kCTFontOpticalSizeAttribute: 24] as CFDictionary), 1000, nil) } ?? PosterFace.beside("Georgia-Italic")
            case .mono, .typed: font = NSFont.monospacedSystemFont(ofSize: 1000, weight: .medium) as CTFont
            }
            Self.known[face] = font
            return font
        }
    }

    /// What a word is drawn as: filled, in the one word's colour, or only its outline.
    enum Look { case plain, key, hollow, hollowKey, small }

    /// A word where it stands.
    struct Cut {
        var word: PosterLine.Word, type: PosterType
        /// Its baseline's start, an em, and how far it is turned.
        var at: PosterPoint, size: Double, angle: Double
        var look: Look
        var path = Path(), frame = CGRect.zero, mid = PosterPoint(0, 0)
        /// What it comes on with, and its place in that.
        var block = 0
        /// Some of it is a picture (an emoji).
        var pictured = false
        func place(_ p: PosterPoint) -> PosterPoint {
            let c = cos(angle), s = sin(angle)
            return at + PosterPoint(p.x * c - p.y * s, p.x * s + p.y * c) * size
        }
    }
    /// Words that come on together, as the first of them is sung.
    struct Block { var mid: PosterPoint, frame: CGRect, angle: Double, start: Double }
    /// What there is besides the words.
    struct Mark {
        enum Kind {
            /// The line once more, faint; it slides so far in a second.
            case copy(PosterPoint)
            /// The same, only its outline.
            case ghost(PosterPoint)
            /// Its mirror image, less and less of it further down.
            case reflection
            /// A stroke drawn from its first point to its last; the four sides of a frame.
            case rule, frame
            /// The block that stands after the last word typed.
            case cursor(blinks: Bool)
        }
        var kind: Kind, path = Path(), points: [PosterPoint] = [], start: Double, takes = 0.4, strength = 1.0, key = false, width = 1.0
    }
    struct Page {
        var form = Form.flow, cuts: [Cut] = [], blocks: [Block] = [], marks: [Mark] = [], area = CGRect.zero
        var entrance = Entrance.fade, shot = Shot.none, zoom = 1.0
        /// Where a path begins its next line: right after this one in the same shape, and at the end of it in another.
        var on = PosterPoint(0, 0), end = PosterPoint(0, 0), keys: [Key] = []
        /// The hub of a wheel, and how far each word lies round it.
        var hub: PosterPoint?, round: [Double] = []
        var frame: CGRect { cuts.reduce(CGRect.null) { $0.union($1.frame) } }
    }

    /// Sets one line.
    @MainActor struct Setter {
        struct Item { var word: Int, face: Face, scale = 1.0, look = Look.plain, letter = false }

        let line: PosterLine, words: [PosterLine.Word], n: Int, room: PosterRoom, cue: Cue, part: SongPart, right: Bool, key: Int
        /// Where words may be; the part of it this line has.
        let area: CGRect; private(set) var box: CGRect
        /// The part of it a title has, and what its letters' heights are shares of.
        private(set) var safe: CGRect
        let high: Double
        var W: Double { box.width }
        var H: Double { box.height }
        var axis: Double
        var dice: Dice
        var page = Page()
        private var types: [Face: [PosterType]] = [:]

        static func page(_ line: PosterLine, _ room: PosterRoom, _ cue: Cue) -> Page {
            var setter = Setter(line, room, cue)
            if cue.form.isPath { setter.path() } else {
                setter.set(cue.form); setter.tidy(); setter.settle()
                // (Nobody reads small print from across a room: another arrangement, where this line would be that.)
                if ![.flow, .stack, .cut].contains(cue.form), setter.least < 0.030 * room.screen.height * room.share {
                    let had = setter.page.form
                    setter = Setter(line, room, cue); setter.set(had == .centre || setter.n > 4 ? .flow : .stack); setter.tidy(); setter.settle()
                }
                setter.lights()
                setter.stage()
            }
            return setter.page
        }

        init(_ line: PosterLine, _ room: PosterRoom, _ cue: Cue) {
            self.line = line; self.room = room; self.cue = cue; words = line.words; n = words.count; right = line.rightToLeft; key = DynamicLayout.key(line)
            part = line.place?.part ?? (line.loud ? .chorus : .verse)
            dice = Dice(line.words.map(\.text).joined(separator: " ") + cue.form.rawValue, cue.again)
            // As large as the screen is, clear of the menu bar over it and of what answers under it.
            let wide = room.wide.width, whole = room.screen, top = -0.30 * room.reach.height, foot = room.stage.height + 0.34 * room.reach.height
            let share = room.share, middle = (top + foot) / 2, high = (foot - top) * (0.55 + 0.45 * share)
            let area = CGRect(x: room.middle.x - wide / 2, y: middle - high / 2, width: wide, height: high)
            self.area = area; axis = area.midX
            let tall = min(whole.height, (foot - top) * 1.24) * share, side = whole.width * share, upright = whole.height > whole.width
            self.high = tall
            func region(_ x: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: area.midX + side * (x - 0.5), y: area.midY - tall * h / 2, width: side * w, height: tall * h) }
            // (A verse keeps to the left and to the right by turns.)
            let part: (x: Double, w: Double, h: Double)
            switch self.part {
            case .verse: part = upright ? (0, 1, 0.88) : ((line.place?.visit ?? 0) % 2 == 0 ? 0.04 : 0.32, 0.64, 0.88)
            case .build: part = upright ? (0, 1, 0.80) : (0.14, 0.72, 0.80)
            case .bridge: part = upright ? (0, 1, 0.60) : (0.27, 0.46, 0.60)
            default: part = (0, 1, 1)
            }
            box = region(part.x, part.w, part.h)
            safe = region(max(0.07, part.x + 0.05 * part.w), min(0.93, part.x + 0.95 * part.w) - max(0.07, part.x + 0.05 * part.w), min(0.78, 0.90 * part.h)).intersection(area)
            page.form = cue.form; page.area = area
        }

        // MARK: Putting words down

        mutating func type(_ item: Item) -> PosterType {
            if item.letter { return Self.type(String(words[item.word].text.prefix(1)).uppercased(), item.face) }
            if let known = types[item.face] { return known[item.word] }
            let made = words.map { Self.type($0.text, item.face) }
            types[item.face] = made
            return made[item.word]
        }
        static func type(_ text: String, _ face: Face) -> PosterType {
            let joined = LyricScript.isRightToLeft(text) || LyricRuns.writtenWithoutSpaces(text)
            return PosterType.set(face.capitals ? text.uppercased() : text, face.font, tracking: joined ? 0 : face.tracking, curve: 12)
        }
        static func up(_ type: PosterType) -> Double { max(type.cap, type.xHeight, -type.box.minY * (square(type) ? 1 : 0.94)) }
        /// Characters that fill a square, from under the line up.
        private static func square(_ type: PosterType) -> Bool { type.box.minY < -0.78 && type.box.maxY > 0.02 }
        /// How far it hangs under its foot, where that is more than a comma's tail.
        static func down(_ type: PosterType) -> Double { type.box.maxY > 0.12 || square(type) ? type.box.maxY : 0 }

        func gap(_ a: Item, _ b: Item) -> Double { (a.face.gap * a.scale + b.face.gap * b.scale) / 2 }
        mutating func measure(_ items: [Item]) -> (wide: Double, up: Double, down: Double, line: Double) {
            var wide = 0.0, up = 0.0, down = 0.0, line = 0.05
            for (k, item) in items.enumerated() {
                let type = type(item)
                wide += type.advance * item.scale + (k > 0 ? gap(items[k - 1], item) : 0)
                let own = Self.up(type) * item.scale, under = Self.down(type) * item.scale
                up = max(up, own); down = max(down, under); line = max(line, own / item.face.fills, (own + under) * 1.04)
            }
            return (max(0.05, wide), max(0.05, up), down, line)
        }
        /// An em, for a row no wider than `w` and no taller than `h`.
        mutating func fit(_ items: [Item], _ w: Double, _ h: Double) -> Double { let m = measure(items); return min(w / m.wide, h / m.line) }

        func items(_ ids: [Int], _ face: Face, _ look: Look = .plain, scale: Double = 1) -> [Item] { ids.map { Item(word: $0, face: face, scale: scale, look: look) } }

        /// A row, its middle at `mid` (`lean` 0: its beginning there, 1: its end), turned about that. All of it is one block, or
        /// every word one of its own. `foot`: `mid` is on the line the letters stand on.
        @discardableResult
        mutating func put(_ items: [Item], _ size: Double, _ mid: PosterPoint, lean: Double = 0.5, angle: Double = 0, apart: Bool = false, foot: Bool = false) -> CGRect {
            guard !items.isEmpty, size > 0 else { return .null }
            let m = measure(items), lean = right ? 1 - lean : lean, angle = right ? -angle : angle, mid = mirrored(mid), c = cos(angle), s = sin(angle)
            func turned(_ x: Double, _ y: Double) -> PosterPoint { mid + PosterPoint(x * c - y * s, x * s + y * c) * size }
            let base = foot ? 0 : (m.up - m.down * 0.5) / 2, order = right ? Array(items.reversed()) : items
            var x = -m.wide * lean, all = CGRect.null
            let start = items.map { words[$0.word].start }.min() ?? line.start
            if !apart { page.blocks.append(Block(mid: turned(m.wide * (0.5 - lean), base - m.up / 2), frame: .zero, angle: angle, start: start)) }
            for (k, item) in order.enumerated() {
                let type = type(item)
                if k > 0 { x += gap(order[k - 1], item) }
                var cut = Cut(word: words[item.word], type: type, at: turned(x, base), size: size * item.scale, angle: angle, look: item.look)
                Self.trace(&cut)
                if apart { page.blocks.append(Block(mid: cut.mid, frame: cut.frame, angle: angle, start: cut.word.start)) }
                cut.block = page.blocks.count - 1
                page.cuts.append(cut); all = all.union(cut.frame)
                x += type.advance * item.scale
            }
            if !apart { page.blocks[page.blocks.count - 1].frame = all }
            return all
        }
        func mirrored(_ p: PosterPoint) -> PosterPoint { right ? PosterPoint(2 * axis - p.x, p.y) : p }

        /// Its outline and its frame, from where it stands.
        static func trace(_ cut: inout Cut) {
            cut.path = Self.outline(cut)
            cut.pictured = cut.type.letters.contains { $0.picture != nil }
            let b = cut.type.box, corners = [PosterPoint(b.minX, b.minY), PosterPoint(b.maxX, b.minY), PosterPoint(b.maxX, b.maxY), PosterPoint(b.minX, b.maxY)].map(cut.place)
            let low = corners.reduce(corners[0], simd_min), high = corners.reduce(corners[0], simd_max)
            cut.frame = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y); cut.mid = (low + high) / 2
            // (Only the outside of it: the pieces a letter is made of lie over one another.)
            if cut.look == .hollow || cut.look == .hollowKey { cut.path = Path(cut.path.cgPath.normalized(using: .winding)) }
        }
        static func outline(_ cut: Cut) -> Path {
            var path = Path()
            for letter in cut.type.letters { for contour in letter.outline {
                path.addLines(contour.map { let p = cut.place(PosterPoint($0.x + letter.x, $0.y)); return CGPoint(x: p.x, y: p.y) }); path.closeSubpath()
            } }
            return path
        }
        /// Words that are only there to be seen: the outlines of a row.
        mutating func traced(_ items: [Item], _ size: Double, _ mid: PosterPoint, lean: Double = 0.5, angle: Double = 0, whole: Bool = false) -> Path {
            let was = page
            put(items, size, mid, lean: lean, angle: angle)
            var path = Path()
            for cut in page.cuts[was.cuts.count...] { path.addPath(cut.path) }
            page = was
            return whole ? Path(path.cgPath.normalized(using: .winding)) : path
        }

        // MARK: Rows

        /// Rows filled up to so many letters, the spaces between counted: a word that goes past that begins the next.
        func filled(_ ids: [Int], _ most: Int) -> [[Int]] {
            var sets: [[Int]] = [], letters = 0
            for i in ids {
                let own = words[i].text.count
                if sets.isEmpty || letters + 1 + own > most { sets.append([i]); letters = own } else { sets[sets.count - 1].append(i); letters += 1 + own }
            }
            return sets
        }
        /// Rows of about `aim` letters each, in order, as even as they go.
        func rows(_ ids: [Int], aim: Double) -> [[Int]] {
            guard !ids.isEmpty else { return [] }
            let sizes = ids.map { Double(max(1, words[$0].text.count)) + 0.8 }, count = max(1, min(ids.count, Int((sizes.reduce(0, +) / aim).rounded(.up))))
            return split(ids, count)
        }
        func split(_ ids: [Int], _ count: Int) -> [[Int]] {
            let sizes = ids.map { Double(max(1, words[$0].text.count)) + 0.8 }
            let ends = ids.indices.map { k -> Double in
                guard k + 1 < ids.count else { return 0 }
                let breath = line.timed ? min(0.4, max(0, line.sung(words[ids[k + 1]].start - words[ids[k]].end))) : 0
                return (line.slight.contains(ids[k]) ? 0.25 : 0) - 0.5 * breath
            }
            return PosterRows.share(sizes, count, ends: ends).map { $0.map { ids[$0] } }
        }
        /// Rows one on another between `top` and as far down as they go, each as large as `sizes` has it.
        struct Row { var items: [Item], size: Double, lean = 0.5, x = 0.0, angle = 0.0 }
        /// The rows are pressed towards `pivot`, where they are of one width.
        /// Puts `rows` down about `mid`, no more than `tall` in all: pressed together in size where they would be.
        mutating func lay(_ rows: [Row], mid: Double, tall: Double, space: Double = 0, apart: Bool = false, pivot: Double? = nil) {
            let all = rows.map { measure($0.items) }
            func high(_ r: Int) -> Double { all[r].line * rows[r].size }
            let gaps = rows.indices.dropLast().map { space * min(rows[$0].size * all[$0].up, rows[$0 + 1].size * all[$0 + 1].up) }
            let whole = rows.indices.reduce(0) { $0 + high($1) } + gaps.reduce(0, +), press = min(1, tall / max(1, whole))
            var y = mid - whole * press / 2
            for r in rows.indices {
                // (About the middle of its letters, which is what a row turns about.)
                put(rows[r].items, rows[r].size * press, PosterPoint(pivot.map { $0 + (rows[r].x - $0) * press } ?? rows[r].x, y + high(r) * press / 2), lean: rows[r].lean, angle: rows[r].angle, apart: apart)
                y += high(r) * press + (r < gaps.count ? gaps[r] * press : 0)
            }
        }

        /// Rows as wide as one another, whatever is in them: short ones become huge.
        mutating func stack(_ ids: [Int], in place: CGRect, _ face: Face, keyed: Bool = true, hollows: Bool = true, leans: Double = 0, size: Double = 1) {
            guard !ids.isEmpty else { return }
            let sets = filled(ids, ids.count <= 6 ? 9 : 14), upright = place.height > place.width
            let wide = place.width * (upright ? 0.86 : 0.48 + 0.16 * dice.roll()) * size
            let one = keyed ? Int(dice.roll() * Double(sets.count)) : -1, side = dice.pick([0.0, 0.5, 1])
            var made: [Row] = []
            for (r, set) in sets.enumerated() {
                let look: Look = r == one ? .key : hollows && r % 2 == 1 && dice.chance(0.6) ? .hollow : .plain, items = items(set, face, look)
                made.append(Row(items: items, size: fit(items, wide, 0.34 * place.height * size), lean: side, x: place.midX + wide * (side - 0.5), angle: leans == 0 ? 0 : (r % 2 == 0 ? -1 : 1) * leans))
            }
            lay(made, mid: place.midY, tall: 0.78 * place.height * size, pivot: place.midX)
        }

        /// A word that carries the line is large, the small ones between are small, all standing on the same foot.
        mutating func flow(in place: CGRect) {
            let face = strong, other = dice.pick([Face.serif, .mono]), all = words.map { word in
                n > 2 && !DynamicLayout.matters(word) ? Item(word: word.id, face: other, scale: other == .mono ? 0.36 : 0.46) : Item(word: word.id, face: face, look: word.id == key ? .key : .plain)
            }
            var size = 0.40 * place.height
            for turn in 0...30 {
                var sets: [[Item]] = [[]]
                for item in all { if !sets[sets.count - 1].isEmpty, measure(sets[sets.count - 1] + [item]).wide * size > 0.84 * place.width { sets.append([]) }; sets[sets.count - 1].append(item) }
                let most = sets.map { measure($0) }, tall = most.reduce(0) { $0 + $1.line } * size
                if tall <= 0.80 * place.height, most.allSatisfy({ $0.wide * size <= place.width * 0.94 }) || turn == 30 {
                    lay(sets.map { Row(items: $0, size: size, x: place.midX) }, mid: place.midY, tall: 0.80 * place.height, apart: true)
                    return
                }
                size *= 0.90
            }
        }

        // MARK: The arrangements

        var ids: [Int] { Array(0..<n) }
        var odd: (Int) -> Look { { $0 % 2 == 1 ? .hollow : .plain } }
        func at(_ x: Double, _ y: Double) -> PosterPoint { PosterPoint(box.minX + W * x, box.minY + H * y) }
        var strong: Face { mutating get { dice.pick([.tall, .heavy, .block]) } }

        mutating func set(_ form: Form) {
            page.form = form
            let start = line.start, last = words[n - 1].start, big = DynamicLayout.longest(line)
            switch form {
            case .stack: let face = strong; stack(ids, in: box, face)

            case .hero, .headline:
                // One word as large as the room is, the rest small over it and under it.
                let calm = form == .headline, at0 = calm ? key : big, face = calm ? strong : dice.pick([.tall, .heavy, .block, .serif]), one = [Item(word: at0, face: face, look: calm ? .key : dice.pick([.plain, .key, .hollow, .hollowKey]))]
                let before = Array(0..<at0), after = Array(at0 + 1..<n), lean = calm ? 0 : dice.pick([0.0, -4, 4]) * .pi / 180
                if !calm, n <= 4, n > 1, dice.chance(0.2), DynamicLayout.stands(words[at0].text) {
                    let size = fit(one, 0.84 * H, 0.30 * W); put(one, size, at(0.5, 0.5), angle: .pi / 2)
                    let beside = 0.5 * measure(one).up * size + 0.04 * W, most = max(0.1 * W, 0.46 * W - beside)
                    for (set, side) in [(before, -1.0), (after, 1.0)] where !set.isEmpty { let row = items(set, .mono, .small); put(row, fit(row, most, 0.060 * H), PosterPoint(box.midX + side * beside, box.midY), lean: side < 0 ? 1 : 0) }
                    return
                }
                let frame = put(one, fit(one, (calm ? 0.86 : 0.84) * W, (calm ? 0.42 : 0.50) * H), at(0.5, 0.5), angle: lean)
                for (set, side) in [(before, -1.0), (after, 1.0)] where !set.isEmpty {
                    let small: Face = calm && side > 0 ? .serif : .mono, sets = rows(set, aim: 34)
                    var y = side < 0 ? frame.minY - 0.050 * H : frame.maxY + 0.050 * H
                    for row in side < 0 ? sets.reversed() : sets {
                        let row = items(row, small, .small), size = fit(row, (calm ? 0.70 : 0.84) * W, (calm ? 0.070 : 0.045) * H), tall = measure(row).up * size
                        put(row, size, PosterPoint(box.midX, y + side * tall / 2), angle: lean); y += side * (tall + 0.030 * H)
                    }
                }

            case .diagonal:
                // One row up a slope, and twice more on both sides of it, fainter the further off: outlines, or in a refrain whole.
                let face = strong, row = items(ids, face, dice.chance(0.5) ? .key : .plain), size = fit(row, 0.95 * W, 0.26 * H), angle = dice.pick([-12.0, -8, 8, 12]) * .pi / 180, down = PosterPoint(-sin(angle), cos(angle)), step = measure(row).up * size * 1.28
                put(row, size, at(0.5, 0.5), angle: angle)
                for (k, strength) in cue.solid ? [(1.0, 0.36), (2, 0.20)] : [(1.0, 0.32), (2, 0.16)] { for side in [-1.0, 1] {
                    let path = traced(items(ids, face), size, at(0.5, 0.5) + down * (side * k * step), angle: angle, whole: true)
                    page.marks.append(Mark(kind: cue.solid ? .copy(PosterPoint(0, 0)) : .ghost(PosterPoint(0, 0)), path: path, start: start - 0.24 + 0.05 * k, takes: 0.24, strength: strength))
                } }

            case .centre:
                let row = items(ids, strong), size = fit(row, 0.86 * W, 0.32 * H)
                if size * measure(row).up < 0.070 * H, n > 3 { stack(ids, in: box, row[0].face) } else { put(row, size, at(0.5, 0.5)) }

            case .flow: flow(in: box)

            case .stair: let face = strong; stair(in: box, face)
            case .climb:
                // Each further on, and larger.
                let face = strong; stair(in: box, face, from: 0.07, grows: 0.55, wide: 0.62, tall: 0.34, whole: 0.78, flips: dice.chance(0.4), last: true)
            case .crescendo: stair(in: CGRect(x: safe.minX, y: area.midY - high / 2, width: safe.width, height: high), .tall, from: 0, grows: 0.42, wide: 0.80, tall: 0.30, whole: safe.height / high, hollows: false)
            case .steps: stair(in: CGRect(x: safe.minX, y: area.midY - high / 2, width: safe.width, height: high), .tall, from: 0, step: 0.07, wide: 0.72, tall: 0.20, whole: safe.height / high, hollows: false)

            case .column:
                // A word to a row, all as wide as one another: the short ones are the tallest.
                let face = strong, wide = (0.30 + 0.12 * dice.roll()) * W * (box.height > box.width ? 1.9 : 1), x = box.height > box.width ? 0.5 : dice.pick([0.30, 0.5, 0.70])
                let sizes = ids.map { fit(items([$0], face), wide, 0.40 * H) }, tallest = ids.max { sizes[$0] < sizes[$1] } ?? 0
                lay(ids.map { Row(items: items([$0], face, $0 == tallest ? .key : $0 % 3 == 2 ? .hollow : .plain), size: sizes[$0], x: box.minX + W * x) }, mid: box.midY, tall: 0.86 * H, pivot: box.minX + W * x)

            case .split:
                // The first half up on the left, the second down on the right, in another face.
                let half = halves(at: (n + 1) / 2), first = dice.pick([Face.serif, .heavy, .block]), second: Face = first == .serif ? dice.pick([.heavy, .block]) : .serif
                for (ids, face, look, y) in [(half.0, first, Look.plain, 0.33), (half.1, second, .key, 0.67)] where !ids.isEmpty {
                    let left = y < 0.5, x = left ? box.minX + 0.08 * W : box.maxX - 0.07 * W, row = items(ids, face, look), size = fit(row, 0.66 * W, 0.30 * H)
                    // (Two rows where one would be small print.)
                    if size * measure(row).up >= 0.055 * H || ids.count < 4 { put(row, size, PosterPoint(x, box.minY + y * H), lean: left ? 0 : 1); continue }
                    let sets = split(ids, 2).map { items($0, face, look) }, own = sets.map { fit($0, 0.66 * W, 0.15 * H) }.min() ?? 1
                    lay(sets.map { Row(items: $0, size: own, lean: left ? 0 : 1, x: x) }, mid: box.minY + y * H, tall: 0.32 * H)
                }

            case .halves:
                let half = halves(), a = keyed(half.0), b = keyed(half.1), size = min(fit(a, safe.width, 0.26 * high), fit(b, safe.width, 0.26 * high)), y = safe.midY, gap = 0.032 * high
                put(a, size, PosterPoint(safe.minX, y - gap - measure(a).down * size), lean: 0, foot: true); put(b, size, PosterPoint(safe.maxX, y + gap + measure(b).up * size), lean: 1, foot: true)
                page.marks.append(Mark(kind: .rule, points: [PosterPoint(safe.minX, y), PosterPoint(safe.maxX, y)].map(mirrored), start: start - 0.25, takes: 0.45))

            case .grid:
                // In cells, read along the rows, each word as large as its own lets it be; now and then one stands on end.
                let across = box.height > box.width ? 2 : n <= 4 ? 2 : 3, down = (n + across - 1) / across, cell = CGSize(width: 0.84 * W / Double(across), height: 0.80 * H / Double(down)), face = strong
                for i in ids {
                    let one = items([i], face, i % 3 == 2 ? .hollow : .plain), turns = i % 4 == 3 && words[i].text.count > 3 && DynamicLayout.stands(words[i].text)
                    let mid = PosterPoint(box.midX + (Double(i % across) + 0.5 - Double(across) / 2) * cell.width, box.midY + (Double(i / across) + 0.5 - Double(down) / 2) * cell.height)
                    put(one, turns ? fit(one, 0.86 * cell.height, 0.72 * cell.width) : fit(one, 0.86 * cell.width, 0.72 * cell.height), mid, angle: turns ? .pi / 2 : 0)
                }

            case .scatter, .chaos:
                // The same with other faces, sizes and angles; still read along the rows.
                let wild = form == .chaos, across = box.height > box.width || n <= 4 ? 2 : wild && n > 6 ? 4 : 3, down = (n + across - 1) / across, short = across * down - n
                let cell = CGSize(width: (wild ? 0.86 : 0.80) * W / Double(across), height: (wild ? 0.82 : 0.76) * H / Double(down))
                for i in ids {
                    let r = i / across, lone = r == down - 1 ? Double(short) / 2 : 0, face = dice.pick([Face.tall, .heavy, .block, .serif, .mono]), look = dice.pick([Look.plain, .plain, .key, .hollow]), kind = Int(dice.roll() * 7)
                    let turn = kind < 3 ? 0 : kind < 5 && DynamicLayout.stands(words[i].text) ? Double.pi / 2 : dice.pick([-7.0, 7]) * .pi / 180, one = items([i], face, look), stood = turn > 1
                    let share = wild ? 0.60 + 0.40 * min(1, Double(words[i].text.count) / 6.5) : 1, shift = PosterPoint((dice.roll() - 0.5) * 0.08 * cell.width, (dice.roll() - 0.5) * 0.08 * cell.height)
                    let size = min((stood ? fit(one, 0.86 * cell.height, 0.72 * cell.width) : fit(one, 0.86 * cell.width, 0.72 * cell.height)) * share, 0.30 * H / measure(one).line)
                    put(one, size, PosterPoint(box.midX + (Double(i % across) + lone + 0.5 - Double(across) / 2) * cell.width, box.midY + (Double(r) + 0.5 - Double(down) / 2) * cell.height) + shift, angle: turn)
                }

            case .zigzag:
                // Along, and down, and along again.
                let face = strong, gap = 0.12
                var wide = 0.0, tall = 0.0
                for i in ids { let m = measure(items([i], face)); wide += (i % 2 == 0 ? m.wide : m.up) + (i > 0 ? gap : 0); tall = max(tall, i % 2 == 0 ? m.up : m.wide) }
                let size = min(0.88 * W / wide, 0.84 * H / tall)
                var x = box.midX - wide * size / 2
                for i in ids {
                    let m = measure(items([i], face)), own = (i % 2 == 0 ? m.wide : m.up) * size
                    put(items([i], face, i % 2 == 0 ? .plain : i % 4 == 1 ? .key : .hollow), size, PosterPoint(x + own / 2, box.midY), angle: i % 2 == 0 ? 0 : .pi / 2); x += own + gap * size
                }

            case .cross:
                // The longest word from top to bottom, the rest on both sides of it.
                let main = strong, face = dice.pick([Face.serif, .mono]), one = [Item(word: big, face: main, look: .key)], size = fit(one, 0.90 * H, 0.22 * W), wide = measure(one).up * size
                let x = box.minX + W * dice.pick([0.38, 0.5, 0.62]), air = 0.042 * W, a = items(Array(0..<big), face), b = items(Array(big + 1..<n), face)
                if !a.isEmpty { put(a, fit(a, x - wide / 2 - air - box.minX - 0.02 * W, 0.18 * H), PosterPoint(x - wide / 2 - air, box.midY), lean: 1) }
                put(one, size, PosterPoint(x, box.midY), angle: .pi / 2)
                if !b.isEmpty { put(b, fit(b, box.maxX - x - wide / 2 - air - 0.02 * W, 0.18 * H), PosterPoint(x + wide / 2 + air, box.midY), lean: 0) }

            case .tower:
                // The longest word as tall as the page at one side of it, the rest in rows beside it.
                let main = strong, one = [Item(word: big, face: main, look: .key)], size = fit(one, 0.92 * H, 0.24 * W), wide = measure(one).up * size, left = big == 0 || big < n - 1 && dice.chance(0.5), air = wide + 0.05 * W
                put(one, size, PosterPoint(left ? box.minX + 0.02 * W + wide / 2 : box.maxX - 0.02 * W - wide / 2, box.midY), angle: .pi / 2)
                let face = strong; stack(ids.filter { $0 != big }, in: CGRect(x: left ? box.minX + air : box.minX, y: box.minY + 0.07 * H, width: W - air, height: 0.86 * H), face)

            case .frame:
                // The longest word in the middle, the rest round the edge of the screen.
                let band = 0.10 * min(W, H), inner = box.insetBy(dx: band * 1.6, dy: band * 1.6), one = [Item(word: big, face: strong, look: dice.pick([.plain, .hollow]))], sides = around(n, big).map { without(big, $0) }
                let places = [(PosterPoint(box.midX, box.minY + 0.75 * band), 0.0, W), (PosterPoint(box.maxX - 0.75 * band, box.midY), Double.pi / 2, H), (PosterPoint(box.midX, box.maxY - 0.75 * band), 0, W), (PosterPoint(box.minX + 0.75 * band, box.midY), Double.pi / 2, H)]
                put(one, fit(one, 0.80 * inner.width, 0.75 * inner.height), at(0.5, 0.5))
                for (side, ids) in sides.enumerated() where !ids.isEmpty { let row = items(ids, .tall, side == 1 ? .key : .plain); put(row, fit(row, places[side].2 - 3.4 * band, 0.80 * band), places[side].0, angle: places[side].1) }

            case .arc: bow(smile: dice.chance(0.35), in: box)

            case .wave:
                let face = dice.pick([Face.tall, .heavy, .block, .serif]), all = items(ids, face), wide = ids.map { measure([all[$0]]).wide }, gap = 0.42, long = wide.reduce(0, +) + gap * Double(n - 1), size = min(0.90 * W / long, 0.30 * H / measure(all).up), widest = ids.max { wide[$0] < wide[$1] } ?? 0
                var x = -long * size / 2
                for i in ids {
                    let mid = x + wide[i] * size / 2, u = (mid / (long * size) + 0.5) * 0.8 * 2 * .pi - 0.54
                    put(items([i], face, i == widest ? .key : i % 3 == 1 ? .hollow : .plain), size, PosterPoint(box.midX + mid, box.midY - sin(u) * 0.17 * H), angle: -cos(u) * 5 * .pi / 180); x += (wide[i] + gap) * size
                }

            case .pyramid, .diamond:
                // Rows that grow by a word; in the one the widest is sometimes first, in the other they shrink again.
                var counts: [Int] = [], left = n, k = 1, grows = true
                let peak = form == .diamond ? Int(Double(n).squareRoot().rounded(.up)) : n
                while left > 0 { counts.append(min(k, left)); left -= k; if k >= peak { grows = false }; k = max(1, k + (grows ? 1 : -1)) }
                if form == .pyramid { if counts.count > 1, let tail = counts.last, tail < counts[counts.count - 2] { counts.removeLast(); counts[counts.count - 1] += tail }; if dice.chance(0.3) { counts.reverse() } }
                // (As wide as where the row is in the shape has it, however many words are in it.)
                let face = strong, spike = form == .pyramid, down = counts.count > 1 && counts[0] > counts[counts.count - 1] && spike, middle = Double(counts.count - 1) / 2, span = spike ? (0.34, 0.92, 0.30, 0.84) : (0.30, 0.85, 0.24, 0.82)
                var at = 0, made: [Row] = []
                for (r, count) in counts.enumerated() {
                    let along = Double(r) / Double(max(1, counts.count - 1)), share = spike ? (down ? 1 - along : along) : middle > 0 ? 1 - abs(Double(r) - middle) / middle : 1, tip = spike ? share < 0.01 : abs(Double(r) - middle) < 0.6
                    let items = items(Array(at..<at + count), face, tip ? .key : r % 2 == 1 ? .hollow : .plain); at += count
                    made.append(Row(items: items, size: fit(items, (span.0 + (span.1 - span.0) * share) * W, span.2 * H), x: box.midX))
                }
                lay(made, mid: box.midY, tall: span.3 * H, pivot: box.midX)

            case .initial:
                // Its first letter as tall as the page, the whole line beside it.
                let left = dice.chance(0.65), letter = [Item(word: 0, face: dice.pick([.heavy, .block, .serif]), look: .key, letter: true)], size = fit(letter, 0.34 * W, 0.86 * H), wide = measure(letter).wide * size, air = wide + 0.04 * W, face = strong
                put(letter, size, PosterPoint(left ? box.minX + 0.02 * W + wide / 2 : box.maxX - 0.02 * W - wide / 2, box.midY))
                let rest = CGRect(x: left ? box.minX + air : box.minX, y: box.minY, width: W - air, height: H)
                if n <= 3 { stair(in: rest, face, keyed: false) } else { stack(ids, in: rest, face, keyed: false) }

            case .caps:
                // The cover of a magazine: wide rows to the left, narrower ones to the right in another face, small words small.
                let a = strong, b = dice.pick([Face.serif, .mono]), slight = ids.map { !DynamicLayout.matters(words[$0]) }
                let sizes = ids.map { i in let one = items([i], i % 2 == 0 ? a : b); return fit(one, (slight[i] ? 0.22 : i % 2 == 0 ? 0.78 : 0.50) * W, 0.34 * H) }
                let areas = ids.map { i in let m = measure(items([i], i % 2 == 0 ? a : b)); return m.wide * m.up * sizes[i] * sizes[i] }, most = ids.max { areas[$0] < areas[$1] } ?? 0
                lay(ids.map { i in Row(items: items([i], i % 2 == 0 ? a : b, i == most ? .key : i % 4 == 3 ? .hollow : .plain), size: sizes[i], lean: slight[i] ? 0.5 : i % 2 == 0 ? 0 : 1, x: box.minX + W * (slight[i] ? 0.5 : i % 2 == 0 ? 0.05 : 0.95)) }, mid: box.minY + 0.48 * H, tall: 0.78 * H)

            case .sandwich:
                // The first word and the last huge, what is between them small.
                let face = strong, small = dice.pick([Face.mono, .serif]), a = items([0], face), b = items([n - 1], face, .key), sets = filled(Array(1..<n - 1), 18).map { items($0, small) }, own = sets.map { fit($0, 0.70 * W, 0.075 * H) }.min() ?? 1
                let between = sets.map { measure($0).line * own }.reduce(0, +)
                func far(_ one: [Item], _ size: Double) -> Double { max(0.25 * H, between / 2 + 0.030 * H + measure(one).up * size / 2) }
                let one = fit(a, 0.84 * W, 0.34 * H), two = fit(b, 0.84 * W, 0.34 * H)
                put(a, one, PosterPoint(box.midX, box.midY - far(a, one)))
                lay(sets.map { Row(items: $0, size: own, x: box.midX) }, mid: box.midY, tall: between * 1.01)
                put(b, two, PosterPoint(box.midX, box.midY + far(b, two)))

            case .billboard:
                // The word it is about as an outline over all of it, the line itself in front.
                let face = strong, one = items([key], face), path = traced(one, fit(one, 0.96 * W, 0.70 * H), at(0.5, 0.5), whole: true)
                page.marks.append(Mark(kind: .ghost(PosterPoint(0, 0)), path: path, start: start - 0.30, takes: 0.4, strength: 0.18, width: 1.4))
                let front = box.insetBy(dx: 0.07 * W, dy: 0.19 * H), own = strong
                if n <= 3 { let row = items(ids, own); put(row, fit(row, front.width, 0.32 * H), at(0.5, 0.5)) } else { stack(ids, in: front, own) }

            case .spiral: spiral()

            case .corner:
                // Along the top, and down the side.
                let half = halves(at: n / 2), face = strong, a = items(half.0, face), b = items(half.1, face, .key), down = fit(b, 0.77 * H, 0.20 * W), thick = measure(b).up * down, size = fit(a, min(0.72 * W, 0.92 * W - thick), 0.24 * H), m = measure(a)
                put(a, size, PosterPoint(box.minX + 0.05 * W, max(box.minY + 0.13 * H, box.minY + 0.03 * H + m.line * size / 2)), lean: 0)
                put(b, down, PosterPoint(box.maxX - 0.06 * W - thick / 2, box.minY + 0.18 * H), lean: 0, angle: .pi / 2)

            case .echo:
                let face = strong, row = items(ids, face, .key), size = fit(row, 0.86 * W, 0.22 * H), m = measure(row)
                put(row, size, at(0.5, 0.56))
                for (share, strength, over) in [(0.72, 0.45, 1.47), (0.5, 0.22, 2.68)] {
                    let y = box.minY + 0.56 * H - m.up * size * over
                    page.marks.append(Mark(kind: .copy(PosterPoint(0, 0)), path: traced(items(ids, face), size * share, PosterPoint(box.midX, y)), start: start - 0.2, takes: 0.3, strength: strength))
                }

            case .mirror:
                let row = items(ids, dice.pick([.tall, .heavy, .block, .serif])), size = fit(row, 0.86 * W, 0.30 * H), m = measure(row); put(row, size, at(0.5, 0.42))
                let foot = box.minY + 0.42 * H + (m.up - m.down * 0.5) / 2 * size + 0.006 * H + m.down * size
                // (Not the words that are still to come: each is there with its own.)
                page.marks.append(Mark(kind: .reflection, points: [PosterPoint(box.midX, foot), PosterPoint(box.midX, foot + m.up * size)], start: start, strength: 0.28))

            case .quote:
                let sets = filled(ids, n <= 6 ? 12 : 16), marks = Self.type("“”", .serif)
                lay(sets.enumerated().map { r, set in let row = items(set, .serif, r == sets.count - 1 ? .key : .plain); return Row(items: row, size: fit(row, 0.72 * W, 0.22 * H), x: box.midX) }.evened(), mid: box.midY, tall: 0.66 * H, space: 0.08)
                if marks.letters.count == 2 {
                    let frame = page.frame, size = 0.50 * H
                    for (k, letter) in marks.letters.enumerated() {
                        // (Each by its own ink: outside the words, up on the one side and down on the other; where there is no
                        // room beside them, over them and under them.)
                        let own = PosterType(letters: [letter], advance: letter.advance, cap: marks.cap, xHeight: marks.xHeight, box: PosterType.inked([letter])), b = own.box
                        let wide = b.width * size, tall = b.height * size, beside = k == 0 ? frame.minX - 0.02 * W - wide >= area.minX : frame.maxX + 0.02 * W + wide <= area.maxX
                        let x = k == 0 ? beside ? min(frame.minX - 0.02 * W - wide, box.minX + 0.07 * W) : frame.minX : beside ? max(frame.maxX + 0.02 * W, box.minX + 0.87 * W) : frame.maxX - wide
                        let y = k == 0 ? beside ? box.minY + 0.10 * H : frame.minY - tall - 0.02 * H : beside ? box.minY + 0.50 * H : frame.maxY + 0.02 * H
                        page.marks.append(Mark(kind: .copy(PosterPoint(0, 0)), path: Self.outline(Cut(word: words[0], type: own, at: PosterPoint(x - b.minX * size, y - b.minY * size), size: size, angle: 0, look: .key)), start: start - 0.2, takes: 0.4, strength: 0.5, key: true))
                    }
                }

            case .typewriter, .typing:
                // Set left like a page. (The one is typed out as it is sung; in the other the block waits at the end of it.)
                let types = form == .typing, place = types ? safe : CGRect(x: box.minX + 0.12 * W, y: box.minY, width: 0.74 * W, height: H), face: Face = types ? .typed : .mono, sets = filled(ids, types ? 22 : 14)
                let pitch = types ? 1.35 : 1.25, size = min(sets.map { place.width / measure(items($0, face)).wide }.min() ?? 1, (types ? 0.09 * high : 0.14 * H), 0.90 * place.height / (pitch * Double(sets.count))), top = place.midY - pitch * size * Double(sets.count - 1) / 2
                for (r, set) in sets.enumerated() { put(items(set, face, r == sets.count - 1 && !types ? .key : .plain), size, PosterPoint(place.minX, top + Double(r) * pitch * size), lean: 0, apart: true) }
                page.marks.append(Mark(kind: .cursor(blinks: types), start: start - 0.3, strength: size, key: true))

            case .pillars:
                let half = halves(at: (n + 1) / 2), face = strong, a = items(half.0, face, .hollow), b = items(half.1, face, .key)
                put(a, fit(a, 0.84 * H, 0.20 * W), at(0.38, 0.5), angle: .pi / 2); put(b, fit(b, 0.84 * H, 0.20 * W), at(0.62, 0.5), angle: .pi / 2)

            case .banners:
                let face = strong, all = items(ids, face), each = 0.86 * W / Double(n), size = min(0.78 * H / (ids.map { measure([all[$0]]).wide }.max() ?? 1), 0.80 * each / measure(all).line)
                for i in ids { put(items([i], face, i % 2 == 1 ? .hollow : i == big ? .key : .plain), size, PosterPoint(box.midX + (Double(i) + 0.5 - Double(n) / 2) * each, box.minY + 0.08 * H), lean: 0, angle: .pi / 2) }

            case .fan: fan()

            case .ransom:
                // Every word cut out of another page.
                let made = ids.map { i -> Item in
                    var own = Dice(words[i].text, 7); let face = own.pick([Face.tall, .heavy, .block, .serif, .mono]), scale = 0.60 + 0.49 * own.roll()
                    return Item(word: i, face: face, scale: scale, look: i % 4 == 1 ? .key : i % 4 == 3 ? .hollow : .plain)
                }
                var size = 0.34 * H, sets: [[Item]] = [[]]
                for _ in 0..<30 {
                    sets = [[]]
                    for item in made { if !sets[sets.count - 1].isEmpty, measure(sets[sets.count - 1] + [item]).wide * size > 0.82 * W { sets.append([]) }; sets[sets.count - 1].append(item) }
                    let all = sets.map { measure($0) }
                    if all.reduce(0, { $0 + $1.line }) * size * 1.06 <= 0.78 * H, all.allSatisfy({ $0.wide * size <= 0.86 * W }) { break }
                    size *= 0.92
                }
                let tall = sets.map { measure($0) }
                var y = box.midY - tall.reduce(0) { $0 + $1.line } * size * 1.06 / 2
                for (r, set) in sets.enumerated() {
                    var x = box.midX - tall[r].wide * size / 2; let half = tall[r].line * size * 0.53; y += half
                    for (k, item) in set.enumerated() {
                        var own = Dice(words[item.word].text, 11); let m = measure([item])
                        put([item], size, PosterPoint(x + m.wide * size / 2, y), angle: (own.roll() - 0.5) * 8 * Double.pi / 180); x += (m.wide + (k + 1 < set.count ? gap(item, set[k + 1]) * 1.2 : 0)) * size
                    }
                    y += half
                }

            case .tilt: let face = strong; stack(ids, in: box, face, leans: 3.5 * .pi / 180, size: 0.92)

            case .bookends:
                let face = strong, a = items([0], face), b = items([n - 1], face, .key), size = min(fit(a, 0.86 * H, 0.16 * W), fit(b, 0.86 * H, 0.16 * W)), wide = measure(a + b).up * size
                let edge = max(0.11 * W, wide / 2 + 0.02 * W)
                put(a, size, PosterPoint(box.minX + edge, box.midY), angle: .pi / 2)
                let own = strong; stack(Array(1..<n - 1), in: box.insetBy(dx: edge + wide / 2 + 0.02 * W, dy: 0), own, keyed: false)
                put(b, size, PosterPoint(box.maxX - edge, box.midY), angle: .pi / 2)

            case .ring:
                // The first word in the middle, the others round it like the hours.
                let one = items([0], strong, .key), others = Array(1..<n)
                put(one, fit(one, 0.40 * W, 0.30 * H), at(0.5, 0.5))
                for (k, i) in others.enumerated() { let a = 2 * .pi * Double(k) / Double(others.count), own = items([i], .tall, k % 2 == 1 ? .hollow : .plain); put(own, fit(own, 0.20 * W, 0.10 * H), PosterPoint(box.midX + sin(a) * 0.38 * W, box.midY - cos(a) * 0.38 * H)) }

            // MARK: Titles

            case .reveal, .marker, .chapter:
                let marked = form == .marker, wide = form == .chapter ? 0.72 * safe.width : safe.width
                block(ids, most: n <= 4 ? 2 : n <= 8 ? 3 : 4, in: CGRect(x: safe.minX, y: safe.minY, width: wide, height: safe.height), 0, (marked ? 0.20 : 0.24) * high, key: !marked)
                let frame = page.frame
                if !marked { page.marks.append(Mark(kind: .rule, points: (right ? [frame.maxX, frame.minX] : [frame.minX, frame.maxX]).map { PosterPoint($0, frame.maxY + 0.045 * high) }, start: last + 0.15, takes: 0.45)) }
                if form == .chapter {
                    let text = Self.type(String(format: "%02d", (line.place?.row ?? 0) + 1), .tall), size = 0.70 * high, long = text.box.width * size
                    var cut = Cut(word: words[0], type: text, at: PosterPoint((right ? safe.minX : safe.maxX - long) - text.box.minX * size, safe.midY + text.cap * size / 2), size: size, angle: 0, look: .hollow); Self.trace(&cut)
                    page.marks.append(Mark(kind: .ghost(PosterPoint(0, 0)), path: cut.path, start: start - 0.35, takes: 0.5, strength: 0.32, width: 2.4))
                }

            case .slam: block(ids, most: 3, in: safe, 0.5, 0.30 * high, key: true)
            case .cut: block(ids, most: 4, in: safe, 0.5, 0.20 * high, key: true)

            case .giant:
                let row = items(ids, .tall).map { var item = $0; if n == 1 || item.word == key { item.look = .key }; return item }; put(row, fit(row, safe.width, 0.46 * high), PosterPoint(safe.midX, safe.midY))
                for k in 1...3 { let x = area.minX + area.width * Double(k) / 4; page.marks.append(Mark(kind: .rule, points: [PosterPoint(x, area.minY), PosterPoint(x, area.maxY)], start: start - 0.45 + 0.06 * Double(k), takes: 0.6, strength: 0.16)) }

            case .boxed:
                let one = [Item(word: key, face: .tall, look: .key)], size = fit(one, 0.80 * safe.width, 0.34 * high), frame = put(one, size, PosterPoint(safe.midX, safe.midY)).insetBy(dx: -0.034 * high, dy: -0.045 * high)
                page.marks.append(Mark(kind: .frame, points: [PosterPoint(frame.minX, frame.minY), PosterPoint(frame.maxX, frame.minY), PosterPoint(frame.maxX, frame.maxY), PosterPoint(frame.minX, frame.maxY)], start: words[key].start + 0.12, takes: 0.63))
                for (set, side) in [(Array(0..<key), -1.0), (Array(key + 1..<n), 1.0)] where !set.isEmpty {
                    let row = items(set, .tall), own = fit(row, 0.80 * safe.width, 0.070 * high), tall = measure(row).up * own
                    put(row, own, PosterPoint(safe.midX, (side < 0 ? frame.minY : frame.maxY) + side * (tall / 2 + 0.045 * high)))
                }

            case .editorial:
                // Tiny, then huge, then small.
                let one = [Item(word: key, face: .tall, look: .key)], size = fit(one, safe.width, 0.36 * high), before = Array(0..<key), after = Array(key + 1..<n), tall = measure(one).up * size, x = safe.minX
                let lead = items(before, .mono, .small), tiny = before.isEmpty ? 0 : fit(lead, safe.width, 0.040 * high)
                let sets = after.isEmpty ? [] : fitted(after, most: 2, wide: safe.width, tall: 0.40 * tall), small = sets.map { fit(items($0, .tall), safe.width, 0.40 * tall) }.min() ?? 0, pitch = small * 0.92
                let above = before.isEmpty ? 0 : 0.080 * high, below = after.isEmpty ? 0 : 0.035 * high + Double(sets.count) * pitch
                var y = safe.midY - (above + tall + below) / 2
                if !before.isEmpty { put(lead, tiny, PosterPoint(x, y + 0.040 * high), lean: 0, foot: true) }
                y += above + tall; put(one, size, PosterPoint(x, y), lean: 0, foot: true)
                y += after.isEmpty ? 0 : 0.035 * high + measure(one).down * size
                for set in sets { let row = items(set, .tall); put(row, small, PosterPoint(x, y + measure(row).up * small), lean: 0, foot: true); y += pitch }
                page.marks.append(Mark(kind: .rule, points: [PosterPoint(x, y + 0.045 * high), PosterPoint(x + 0.40 * safe.width, y + 0.045 * high)].map(mirrored), start: last + 0.15, takes: 0.45))

            case .band, .marquee:
                // The whole line on one row, hollow until it is sung, and its outline over and under it.
                let runs = form == .marquee, row = keyed(ids), size = fit(row, 0.88 * area.width, 0.26 * high), m = measure(row), step = m.up * size * 1.42
                if m.line * size < (runs ? 0.070 : 0.085) * high { set(.reveal); return }
                put(row, size, PosterPoint(area.midX, area.midY), apart: true)
                for side in [-1.0, 1] {
                    let path = traced(row, size, PosterPoint(area.midX, area.midY + side * step), whole: true)
                    page.marks.append(Mark(kind: .ghost(PosterPoint(runs ? side * 0.015 * area.width : 0, 0)), path: path, start: start - 0.22, takes: 0.3, strength: runs ? 0.22 : 0.16))
                }

            case .sides:
                // Left, and right, and left again.
                let tall = measure(items(ids, .tall)).line, size = min(ids.map { fit(items([$0], .tall), 0.60 * safe.width, 0.24 * high) }.min() ?? 1, safe.height / (Double(n) * tall)), step = tall * size
                for i in ids { let left = i % 2 == 0; put(items([i], .tall, i == key ? .key : .plain), size, PosterPoint(left ? safe.minX : safe.maxX, safe.midY + (Double(i) + 0.5 - Double(n) / 2) * step), lean: left ? 0 : 1) }
                page.marks.append(Mark(kind: .rule, points: [PosterPoint(safe.midX, safe.minY), PosterPoint(safe.midX, safe.maxY)], start: start - 0.35, takes: 0.6, strength: 0.16))

            case .along, .down, .descent, .upright, .swell, .growing, .ascent, .stamps, .bow, .wheel: flow(in: box)
            }
        }

        /// The line in two, where the singer breathes if that is near the middle.
        func halves(at middle: Int? = nil) -> ([Int], [Int]) {
            let mid = middle ?? { let two = split(ids, 2); return two.count == 2 ? two[0].count : max(1, n / 2) }()
            return (Array(0..<mid), Array(mid..<n))
        }
        /// As few rows of tall capitals as will do: another only where the letters are a twelfth larger for it.
        mutating func fitted(_ ids: [Int], most: Int, wide: Double, tall: Double) -> [[Int]] {
            var best = [ids], size = fit(items(ids, .tall), wide, tall)
            for count in 1..<max(2, min(most, ids.count) + 1) where count > 1 {
                let sets = split(ids, count), own = sets.map { fit(items($0, .tall), wide, tall) }.min() ?? 0
                if own > size * 1.08 { best = sets; size = own }
            }
            return best
        }
        /// Rows of tall capitals, all of one size.
        mutating func block(_ ids: [Int], most: Int, in place: CGRect, _ lean: Double, _ tall: Double, key keyed: Bool) {
            let sets = fitted(ids, most: most, wide: place.width, tall: tall), size = sets.map { fit(items($0, .tall), place.width, tall) }.min() ?? 1
            lay(sets.map { set in Row(items: set.map { Item(word: $0, face: .tall, look: keyed && $0 == key ? .key : .plain) }, size: size, lean: lean, x: place.minX + place.width * lean) }, mid: place.midY, tall: place.height)
        }
        /// Tall capitals, the word the line is about in the colour of its own.
        func keyed(_ ids: [Int]) -> [Item] { ids.map { Item(word: $0, face: .tall, look: $0 == key ? .key : .plain) } }

        /// A word to a row, each further on by the same step: as far as lets all of them end within `place`, or by `step` of it.
        /// `grows`: how large the first is beside the last.
        mutating func stair(in place: CGRect, _ face: Face, from: Double = 0.08, step fixed: Double? = nil, grows: Double = 1, wide: Double = 0.92, tall: Double = 0.30, whole: Double = 0.86, flips: Bool = false, hollows: Bool = true, keyed: Bool = true, last: Bool = false) {
            func large(_ i: Int) -> Double { grows + (1 - grows) * Double(i) / Double(max(1, n - 1)) }
            // (Of one size they stand further apart.)
            let W = place.width, H = place.height, least = fixed ?? 0.03, even = fixed == nil && grows == 1, airy = even ? 1.20 : 1, to = page.form.isTitle ? 1 : 0.93
            var size = Double.infinity, high = 0.0
            for i in ids {
                let one = items([i], face), m = measure(one)
                size = min(size, fit(one, min(wide, 1 - from - least * Double(i)) * W, tall * H) / large(i)); high += m.line * large(i) * airy
            }
            size = min(size, whole * H / high)
            let widest = ids.map { measure(items([$0], face)).wide * size }.max() ?? 0, step = fixed.map { $0 * W } ?? (n > 1 ? max(0, ((to - from) * W - widest) / Double(n - 1)) : 0)
            var y = place.midY - size * high / 2
            for i in ids {
                // (The last is in the colour of its own; where all are of one size, only if it is not an outline.)
                let end = i == n - 1, look: Look = keyed && (hollows ? end && (last || i % 2 == 0) : last ? end : i == key) ? .key : hollows ? odd(i) : .plain, one = items([i], face, look), m = measure(one), own = size * large(i)
                // (Of one size: by even steps. Growing: the first begins at the one edge, the last ends at the other.)
                let x = from * W + (even || fixed != nil ? step * Double(i) : max(0, (to - from) * W - m.wide * own) * Double(i) / Double(max(1, n - 1)))
                put(one, own, PosterPoint(place.minX + (flips ? W - x - m.wide * own : x), y + m.line * own * airy / 2), lean: 0)
                y += m.line * own * airy
            }
        }

        /// Along an arch, or a smile. (No steeper at its ends than can be read from side to side.)
        mutating func bow(smile: Bool, in place: CGRect) {
            let face = dice.pick([Face.heavy, .tall, .block]), wide = ids.map { measure(items([$0], face)).wide }, gap = 0.36, long = wide.reduce(0, +) + gap * Double(n - 1), up = measure(items(ids, face)).up
            let widest = ids.max { wide[$0] < wide[$1] } ?? 0
            var bend = min(100, 73 + 9 * Double(n - 3)) * .pi / 180
            // (The middle of the first word and of the last, leaning no more than 42 degrees.)
            let ends = 1 - min(wide[0], wide[n - 1]) / long
            bend = min(bend, 84 * .pi / 180 / max(0.3, ends))
            let across = 2 * sin(bend / 2) / bend, tall = (1 - cos(bend / 2)) / bend
            let size = min(0.92 * place.width / (long * across + up * sin(bend / 2) * 2), 0.80 * place.height / (long * tall + up * 1.6), 0.30 * place.height), radius = long * size / bend
            let hub = PosterPoint(place.midX, place.midY + (smile ? -1 : 1) * (radius - (radius * (1 - cos(bend / 2))) / 2))
            var along = 0.0
            for i in ids {
                let a = ((along + wide[i] / 2) * size - long * size / 2) / radius; along += wide[i] + gap
                put(items([i], face, i == widest ? .key : i % 3 == 1 ? .hollow : .plain), size, hub + PosterPoint(sin(a), smile ? cos(a) : -cos(a)) * radius, angle: smile ? -a : a)
            }
        }

        /// Three to five words from a point at the foot of the page, like rays. (One in the middle is read down its own.)
        mutating func fan() {
            let spread: Double = n <= 3 ? 90 : n == 4 ? 110 : 130, step: Double = spread / Double(max(1, n - 1)), from: Double = (n > 3 ? 0.16 : 0.12) * H
            let face = dice.pick([Face.tall, .block]), pivot = PosterPoint(box.midX, box.minY + 0.96 * H)
            func out(_ i: Int) -> Double { (-spread / 2 + step * Double(i)) * .pi / 180 }
            // (Their inner ends stand clear of one another.)
            var size = min(0.20 * H, 2.6 * from * tan(step / 2 * .pi / 180)) / measure(items(ids, face)).up
            for i in ids {
                let a = out(i), m = measure(items([i], face)), across = abs(sin(a)), down = max(0.05, cos(a))
                size = min(size, (0.90 * H / down - from) / m.wide)
                // (Its corners have to be on the page too.)
                if across > 0.01 { size = min(size, (0.47 * W / across - from) / (m.wide + m.up / 2 * down / across)) }
            }
            for i in ids {
                let a = out(i), way = PosterPoint(sin(a), -cos(a)), m = measure(items([i], face)), mid = pivot + way * (from + m.wide * size / 2)
                // Read towards the point on the left and in the middle, away from it on the right.
                put(items([i], face, i == n - 1 ? .key : odd(i)), size, mid, angle: Self.legible(a - .pi / 2))
            }
        }

        /// Round and inwards from the left, over the top and down: what would stand on its head is turned the other way up.
        mutating func spiral() {
            let face = strong, wide = ids.map { measure(items([$0], face)).wide }, up = measure(items(ids, face)).up, gap = 0.50, first = 0.36 * min(W, H), flat = min(1.3, max(1, W / H))
            func at(_ a: Double) -> (PosterPoint, Double) {
                let r = first * (1 - 0.42 * a / (2 * .pi)), p = PosterPoint(-cos(a) * r * flat, -sin(a) * r), q = PosterPoint(-cos(a + 0.01) * r * flat, -sin(a + 0.01) * r)
                return (p, atan2(q.y - p.y, q.x - p.x))
            }
            var size = 0.16 * H / up, spots: [(PosterPoint, Double)] = []
            for _ in 0..<40 {
                var a = 0.0; spots = []
                func go(_ far: Double) { var left = far; while left > 0 { let p = at(a).0, q = at(a + 0.02).0; left -= simd_length(q - p); a += 0.02 } }
                for i in ids { go(wide[i] * size / 2); spots.append(at(a)); go((wide[i] / 2 + gap) * size) }
                if a < 1.6 * .pi { break }
                size *= 0.93
            }
            for i in ids { put(items([i], face, i == n - 1 ? .key : odd(i)), size, PosterPoint(box.midX, box.midY) + spots[i].0, angle: Self.legible(spots[i].1)) }
        }

        /// The way a word lies along something, turned so that it is read: from side to side, or down, never on its head and never
        /// steeply upwards.
        static func legible(_ along: Double) -> Double {
            var turn = atan2(sin(along), cos(along))
            if abs(turn) > 0.64 * .pi { turn += turn > 0 ? -.pi : .pi }
            return turn < -0.36 * .pi ? turn + .pi : max(turn, -0.22 * .pi)
        }

        // MARK: Finishing

        /// Words that come too near one another: the larger piece is made smaller and both are moved apart, until none touch or
        /// eighty times over; then each is brought within the line's part of the screen.
        mutating func tidy() {
            guard !page.form.isTitle, page.blocks.count > 0 else { return }
            let near = 0.012 * min(W, H)
            var mids = page.blocks.map { PosterPoint($0.frame.midX, $0.frame.midY) }, shares = [Double](repeating: 1, count: page.blocks.count)
            let sizes = page.blocks.map { PosterPoint($0.frame.width, $0.frame.height) }
            if page.blocks.count > 1 { for _ in 0..<80 {
                var touch = false
                for a in mids.indices { for b in mids.indices where b > a {
                    let far = mids[b] - mids[a], need = (sizes[a] * shares[a] + sizes[b] * shares[b]) / 2 + PosterPoint(near, near), over = need - simd_abs(far)
                    guard over.x > 0.01, over.y > 0.01 else { continue }
                    touch = true
                    let larger = sizes[a].x * sizes[a].y * shares[a] * shares[a] >= sizes[b].x * sizes[b].y * shares[b] * shares[b] ? a : b, smaller = larger == a ? b : a
                    if shares[larger] > 0.5 { shares[larger] = max(0.5, shares[larger] * 0.92) }
                    if shares[smaller] > 0.6 { shares[smaller] = max(0.6, shares[smaller] * 0.97) }
                    let push = over.x < over.y ? PosterPoint((far.x < 0 ? -1 : 1) * over.x / 2, 0) : PosterPoint(0, (far.y < 0 ? -1 : 1) * over.y / 2)
                    mids[a] -= push; mids[b] += push
                } }
                if !touch { break }
            } }
            // (Read from the right, all of it lies on the other side.)
            let inner = (right ? CGRect(x: 2 * axis - box.maxX, y: box.minY, width: W, height: H) : box).insetBy(dx: 0.02 * W, dy: 0.02 * H)
            for k in mids.indices {
                for _ in 0..<8 where sizes[k].x * shares[k] > inner.width || sizes[k].y * shares[k] > inner.height { shares[k] *= 0.9 }
                let half = sizes[k] * shares[k] / 2
                mids[k].x = min(max(mids[k].x, inner.minX + half.x), max(inner.minX + half.x, inner.maxX - half.x)); mids[k].y = min(max(mids[k].y, inner.minY + half.y), max(inner.minY + half.y, inner.maxY - half.y))
                let from = PosterPoint(page.blocks[k].frame.midX, page.blocks[k].frame.midY), to = mids[k], share = shares[k]
                guard share < 0.999 || simd_length(to - from) > 0.2 else { continue }
                let move = CGAffineTransform(translationX: to.x, y: to.y).scaledBy(x: share, y: share).translatedBy(x: -from.x, y: -from.y)
                page.blocks[k].mid = to + (page.blocks[k].mid - from) * share; page.blocks[k].frame = page.blocks[k].frame.applying(move)
                for i in page.cuts.indices where page.cuts[i].block == k {
                    page.cuts[i].at = to + (page.cuts[i].at - from) * share; page.cuts[i].mid = to + (page.cuts[i].mid - from) * share; page.cuts[i].size *= share
                    page.cuts[i].path = page.cuts[i].path.applying(move); page.cuts[i].frame = page.cuts[i].frame.applying(move)
                }
            }
        }

        /// In a chorus the largest piece is in the colour of its own, whatever its arrangement has, and never an outline.
        mutating func lights() {
            guard part == .chorus, !page.form.isTitle, let most = page.blocks.indices.max(by: { page.blocks[$0].frame.width * page.blocks[$0].frame.height < page.blocks[$1].frame.width * page.blocks[$1].frame.height }) else { return }
            for i in page.cuts.indices where page.cuts[i].block == most {
                let traced = DynamicLayout.hollow(page.cuts[i].look); page.cuts[i].look = .key
                if traced { page.cuts[i].path = Self.outline(page.cuts[i]) }
            }
        }

        /// Its smallest letters that are meant to be read from afar, in points.
        var least: Double { page.cuts.filter { $0.look != .small && $0.type.cap > 0 }.map { $0.size * $0.type.cap }.min() ?? .infinity }

        /// All of it within the area: smaller where it has to be, and moved in.
        mutating func settle() {
            // (An outline is only for letters large enough to have one, and not for a refrain.)
            for i in page.cuts.indices where [.hollow, .hollowKey].contains(page.cuts[i].look) && (cue.solid || page.cuts[i].size * page.cuts[i].type.cap < 0.048 * min(room.screen.height, room.screen.width)) {
                page.cuts[i].look = page.cuts[i].look == .hollow ? .plain : .key; page.cuts[i].path = Self.outline(page.cuts[i])
            }
            let frame = page.frame
            guard !frame.isNull else { return }
            let inner = area.insetBy(dx: 0.008 * area.width, dy: 0.008 * area.height), share = min(1, inner.width / frame.width, inner.height / frame.height)
            var mid = PosterPoint(frame.midX, frame.midY)
            let half = PosterPoint(frame.width, frame.height) * share / 2
            mid.x = min(max(mid.x, inner.minX + half.x), inner.maxX - half.x); mid.y = min(max(mid.y, inner.minY + half.y), inner.maxY - half.y)
            let from = PosterPoint(frame.midX, frame.midY)
            guard share < 0.999 || simd_length(mid - from) > 0.5 else { return }
            let move = CGAffineTransform(translationX: mid.x, y: mid.y).scaledBy(x: share, y: share).translatedBy(x: -from.x, y: -from.y)
            func moved(_ p: PosterPoint) -> PosterPoint { mid + (p - from) * share }
            for i in page.cuts.indices { page.cuts[i].at = moved(page.cuts[i].at); page.cuts[i].size *= share; page.cuts[i].mid = moved(page.cuts[i].mid); page.cuts[i].path = page.cuts[i].path.applying(move); page.cuts[i].frame = page.cuts[i].frame.applying(move) }
            for i in page.blocks.indices { page.blocks[i].mid = moved(page.blocks[i].mid); page.blocks[i].frame = page.blocks[i].frame.applying(move) }
            for i in page.marks.indices { page.marks[i].path = page.marks[i].path.applying(move); page.marks[i].points = page.marks[i].points.map(moved); if case .cursor = page.marks[i].kind { page.marks[i].strength *= share } }
        }
    }
}

private extension Array where Element == DynamicLayout.Setter.Row {
    /// All in the size of the one that has the least room.
    func evened() -> [Element] { let least = map(\.size).min() ?? 1; return map { var row = $0; row.size = least; return row } }
}
