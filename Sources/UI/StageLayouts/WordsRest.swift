import CoreText
import SwiftUI
import simd

// Scattered, Spoken and Cutout set their words as views of their own, not on
// one canvas. What goes with the words (their readings, the voices behind the
// lead) is set by those views; a break in the singing is drawn here, from
// where the words of the line before stand. Each word says where that is
// (`WordPlace`), and from the moment the break takes the stage its letters are
// drawn on one canvas over it, from the very same places (`WordsRestView`).

extension LyricComposition {
    /// What a layout of loose words sets itself (as `PosterLayout.sets`).
    var wordSets: PosterSets {
        switch self {
        case .scattered, .spoken, .cutout: return .all
        default: return []
        }
    }
}

// MARK: - Where the words stand

/// A word as its own view has it on this frame.
struct WordPlace {
    var text: String
    var face: CTFont
    var start: Double, end: Double
    /// The pen's start on the baseline, a point along it, one straight up
    /// from the start, and the fourth corner, wherever the word has been
    /// moved, turned or leant to.
    var corners: Anchor<[CGPoint]>
    var size: CGFloat
    var colour: Color
    var opacity: Double
    /// When the break may have it: a word still in its action is its own view's until that is over.
    var free: Double
    /// A romanisation.
    var reads = false
    /// A word of the next line, where it will be as that starts, and its colour before it is sung.
    var comes: Color? = nil
    /// Cutout: the paper it lies on, from the pen's start, in ems, and the colour of it.
    var paper: (box: CGRect, colour: OKLab)? = nil
    /// The voice still in its letters, or their own way of standing (`LetterVoice`).
    var voice: LetterVoice? = nil
}

struct WordPlaces: PreferenceKey {
    static let defaultValue: [WordPlace] = []
    static func reduce(value: inout [WordPlace], nextValue: () -> [WordPlace]) { value += nextValue() }
}

extension LetterEntrance {
    /// When a word's letters are in, where they come in one by one: until then
    /// it is not a break's to take. The same at any time.
    static func over(_ style: WordArrival, text: String, start: Double, end: Double, whole: Bool, parts: [LyricsFetcher.Word] = [], boundaries: [Double] = [], speed: Double = 1) -> Double? {
        guard applies(style, text: text, whole: whole) else { return nil }
        let pieces = parts.count > 1 && boundaries.count == parts.count + 1 ? parts.count : 1
        return max(start, pieces > 1 ? parts[pieces - 1].start : start) + span(style) / (pace(sung: (end - start) / Double(pieces)) * speed)
    }
}
/// The later of two moments, either of which may not be.
func laterOf(_ a: Double?, _ b: Double?) -> Double? { a.map { max($0, b ?? $0) } ?? b }

/// What a break asks of a line's word views: from `takes` on it draws their
/// words, and they only say where those stand.
struct WordsResting: Equatable {
    var takes: Double, time: Double
    var still = false
    var hides: Bool { time >= takes }
    /// What is beside a word and no part of the break (a symbol) goes out.
    var aside: Double { 1 - Easing.smoothstep((time - takes) / 0.4) }
    /// Whether the break has a word sung at `first` whose action, if it is in one, is over at `acts`.
    func has(_ acts: Double?, first: Double) -> Bool { time >= free(acts, first: first) }
    /// (With Reduce Motion there is no action to wait for, nor for a word of
    /// the next line, already in the window of a stage that rolls.)
    func free(_ acts: Double?, first: Double) -> Double { still || first >= takes ? takes : max(takes, acts ?? -.infinity) }
}
/// A line after a break that brought its first word on: that word is there
/// from the line's first moment and makes no entrance of its own.
struct WordsBrought: Equatable {
    /// The first word's onset.
    var onset: Double
    /// The break still has the word: it only says where it will be.
    var waits = false
    func brings(_ start: Double) -> Bool { start <= onset + 0.001 }
}
private struct WordsBroughtKey: EnvironmentKey { static let defaultValue: WordsBrought? = nil }
private struct WordsRestingKey: EnvironmentKey { static let defaultValue: WordsResting? = nil }
private struct WordPlacesKey: EnvironmentKey { static let defaultValue: [WordPlace] = [] }
extension EnvironmentValues {
    /// Set on a line whose words the break after it draws.
    var wordsResting: WordsResting? {
        get { self[WordsRestingKey.self] }
        set { self[WordsRestingKey.self] = newValue }
    }
    /// Set on a line whose first word the break before it brings on.
    var wordsBrought: WordsBrought? {
        get { self[WordsBroughtKey.self] }
        set { self[WordsBroughtKey.self] = newValue }
    }
    var wordPlaces: [WordPlace] {
        get { self[WordPlacesKey.self] }
        set { self[WordPlacesKey.self] = newValue }
    }
}

/// Says where a word's text stands once a break has begun, and gives it up to that.
struct SaysWhere: ViewModifier {
    /// The word as it is set.
    struct Set { var text: String, face: CTFont, size: CGFloat, colour: Color, waiting: Color, opacity = 1.0, reads = false, paper: (box: CGRect, colour: OKLab)? = nil, voice: LetterVoice? = nil }
    /// When an action the word is in is over.
    var acts: Double? = nil
    /// The word's onset, and when it is over.
    let first: Double
    var last = -Double.infinity
    let word: () -> Set
    @Environment(\.wordsResting) private var resting
    @Environment(\.wordsBrought) private var brought

    func body(content: Content) -> some View {
        let comes = brought?.waits == true
        let free = resting?.free(acts, first: first) ?? .infinity
        content.opacity((resting?.time ?? -.infinity) >= free ? 0 : 1)
            .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                // (A word of the next line, already in the window of a stage that rolls, is not the break's.)
                if resting.map({ $0.hides && first < $0.takes }) == true || comes {
                    let word = word(), em = word.size
                    Color.clear.frame(width: 0, height: 0)
                        .anchorPreference(key: WordPlaces.self, value: Anchor<[CGPoint]>.Source([.point(.zero), .point(CGPoint(x: em, y: 0)), .point(CGPoint(x: 0, y: -em)), .point(CGPoint(x: em, y: -em))])) {
                            [WordPlace(text: word.text, face: word.face, start: first, end: max(first, last), corners: $0, size: word.size, colour: word.colour, opacity: word.opacity, free: free, reads: word.reads, comes: comes ? word.waiting : nil, paper: word.paper, voice: word.voice)]
                        }
                }
            }
    }
}

/// The same, or nothing: the second layer of a word drawn twice says nothing, and goes with the first.
struct OptionalSaysWhere: ViewModifier {
    let says: Bool
    var acts: Double? = nil
    let first: Double
    var last = -Double.infinity
    let word: () -> SaysWhere.Set
    @Environment(\.wordsResting) private var resting
    func body(content: Content) -> some View {
        if says { content.modifier(SaysWhere(acts: acts, first: first, last: last, word: word)) } else { content.opacity(resting?.has(acts, first: first) == true ? 0 : 1) }
    }
}

/// From a word's ems (from its pen's start, y down) to the stage.
struct WordMap {
    /// A plane seen from anywhere: eight numbers.
    private var m: (Double, Double, Double, Double, Double, Double, Double, Double)

    /// `corners`: where (0, 0), (1, 0), (0, -1) and (1, -1) ems are.
    init(_ corners: [CGPoint]) {
        let p = corners.map { SIMD2(Double($0.x), Double($0.y)) }, a = p[0], b = p[1], c = p[2], d = p[3]
        // (Solved for x = (m0 u + m1 v + m2) / (m6 u + m7 v + 1), v up.)
        let s = a - b - c + d, e = b - d, f = c - d, det = e.x * f.y - f.x * e.y
        let g = abs(det) > 1e-9 ? (s.x * f.y - f.x * s.y) / det : 0, h = abs(det) > 1e-9 ? (e.x * s.y - s.x * e.y) / det : 0
        m = (b.x - a.x + g * b.x, c.x - a.x + h * c.x, a.x, b.y - a.y + g * b.y, c.y - a.y + h * c.y, a.y, g, h)
    }
    func callAsFunction(_ p: PosterPoint) -> PosterPoint {
        let u = p.x, v = -p.y, w = m.6 * u + m.7 * v + 1
        return PosterPoint((m.0 * u + m.1 * v + m.2) / w, (m.3 * u + m.4 * v + m.5) / w)
    }
}

// MARK: - Type

/// Words as outlines, exactly as `Text` sets them in the same face.
@MainActor
enum LooseType {
    private struct Key: Hashable { let text: String, face: String, size: Int }
    private static var known: [Key: PosterType] = [:]

    static func set(_ text: String, _ face: CTFont) -> PosterType {
        let size = CTFontGetSize(face)
        // (The name of a face made from the system's says its weight too; one with axes is told by them.)
        let axes = (CTFontCopyVariation(face) as? [NSNumber: NSNumber])?.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ") ?? ""
        let key = Key(text: text, face: CTFontCopyPostScriptName(face) as String + axes, size: Int((size * 4).rounded()))
        if let type = known[key] { return type }
        if known.count > 600 { known.removeAll(keepingCapacity: true) }
        let type = made(text, face, size)
        known[key] = type
        return type
    }

    private static var weights: [String: CTFont] = [:]
    /// `face` in another weight, where its family has one near it: the system's
    /// has any, others the nearest upright cut they come in.
    static func weighted(_ face: CTFont, _ weight: NSFont.Weight) -> CTFont {
        let name = CTFontCopyPostScriptName(face) as String, size = CTFontGetSize(face), key = "\(name) \(weight.rawValue) \(size)"
        if let known = weights[key] { return known }
        if weights.count > 200 { weights.removeAll(keepingCapacity: true) }
        var made = face
        if name.hasPrefix(".") {
            // (With its design: rounded, serif or plain.)
            let plain = NSFont.systemFont(ofSize: size, weight: weight), design = (face as NSFont).fontDescriptor.object(forKey: .init("NSCTFontUIFontDesignTrait"))
            made = plain as CTFont
            for own in [NSFontDescriptor.SystemDesign.rounded, .serif] where design == nil && name.lowercased().contains(own == .rounded ? "rounded" : "serif") || name.contains(own == .rounded ? "Rounded" : "NewYork") {
                if let descriptor = plain.fontDescriptor.withDesign(own), let font = NSFont(descriptor: descriptor, size: size) { made = font as CTFont }
            }
        } else if let family = (face as NSFont).familyName {
            // (From 0 to 15, 5 the usual one.)
            let wanted = weight.rawValue < -0.3 ? 3 : weight.rawValue < 0.1 ? 5 : 8
            let cuts = (NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []).compactMap { cut -> (name: String, weight: Int)? in
                guard cut.count > 3, let name = cut[0] as? String, let weight = cut[2] as? Int, let traits = cut[3] as? NSNumber, !NSFontTraitMask(rawValue: traits.uintValue).contains(.italicFontMask) else { return nil }
                return (name, weight)
            }
            if let near = cuts.min(by: { abs($0.weight - wanted) < abs($1.weight - wanted) }) { made = CTFontCreateWithName(near.name as CFString, size, nil) }
        }
        weights[key] = made
        return made
    }

    /// How far a line of `text` reaches over and under its baseline, as `Text` has it.
    static func line(_ text: String, _ face: CTFont) -> (up: CGFloat, down: CGFloat) {
        var up: CGFloat = 0, down: CGFloat = 0
        _ = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): face])), &up, &down, nil)
        return (up, down)
    }

    private static func made(_ text: String, _ face: CTFont, _ size: CGFloat) -> PosterType {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): face]))
        let units = Array(text.utf16), em = Double(max(1, size))
        var letters: [PosterType.Letter] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont, large = CTFontCreateCopyWithAttributes(font, 1000, nil, nil)
            let count = CTRunGetGlyphCount(run), picture = CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs), share = Double(CTFontGetSize(font)) / em
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count), advances = [CGSize](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places); CTRunGetAdvances(run, CFRange(), &advances); CTRunGetStringIndices(run, CFRange(), &indices)
            for i in 0..<count {
                let from = indices[i], to = indices.filter { $0 > from }.min() ?? CTRunGetStringRange(run).location + CTRunGetStringRange(run).length
                var letter = PosterType.Letter(text: String(decoding: units[from..<max(from, min(units.count, to))], as: UTF16.self), x: places[i].x / em, advance: advances[i].width / em, outline: [])
                if picture { letter.picture = CGRect(x: 0, y: -0.8, width: letter.advance, height: letter.advance) }
                else if let path = CTFontCreatePathForGlyph(large, glyphs[i], nil) { letter.outline = PosterType.outline(path, curve: 8, edge: 0).map { $0.map { $0 * share + PosterPoint(0, Double(places[i].y) / -em) } } }
                letters.append(letter)
            }
        }
        letters.sort { $0.x < $1.x }
        let box = PosterType.inked(letters)
        return PosterType(letters: letters, advance: CTLineGetTypographicBounds(line, nil, nil, nil) / em, cap: max(0.4, Double(CTFontGetCapHeight(face)) / em), xHeight: Double(CTFontGetXHeight(face)) / em, box: box)
    }
}

// MARK: - The break

/// A letter of a break: what it is and where it stood.
struct RestLetter {
    var glyph: PosterType.Letter
    /// The ink's middle, and its width and height, in ems from its own pen.
    var middle: PosterPoint, ink: CGSize
    /// Its word's place among the line's, its own in the word, and in the line.
    var word: Int, index: Int, order: Int
    var colour: Color
    /// Where it stood: its ems on the stage. Nil where it was on none.
    var home: WordMap? = nil
    /// Its pen's start along its word, in ems.
    var along = 0.0
    var opacity = 1.0
    /// The type size it stood at, in the stage's points.
    var size = 1.0
    /// When the break may have it, and when it sets out: with the others, once the last of them may.
    var free = -Double.infinity, goes = -Double.infinity
    var reads = false
    /// Cutout: its share of the label its word lay on, in ems from the word's pen, and that label's colour and middle.
    var paper: CGRect? = nil, tone: OKLab? = nil, label = PosterPoint.zero
    /// How it stood in its word (`LetterVoice`), and where along that its middle was.
    var pose: LetterEntrance.Pose? = nil
    /// Where it goes at the end, its size there and its colour: the next line's first word.
    var land: (map: WordMap, size: Double, colour: Color, pose: LetterEntrance.Pose?)? = nil

    /// A letter, a number or a picture, and not a mark.
    var hangs: Bool { glyph.text.contains { $0.isLetter || $0.isNumber } || glyph.picture != nil }
    /// Its colour where it stood, on a label or not.
    func stoodIn(_ onPaper: Color) -> Color { tone == nil ? colour : onPaper }

    private func posed(_ p: PosterPoint, _ pose: LetterEntrance.Pose?) -> PosterPoint {
        let q = p + PosterPoint(along, 0)
        guard let pose else { return q }
        let hub = PosterPoint(along + glyph.advance / 2, -pose.ay), turn = pose.turn * .pi / 180, r = (q - hub) * PosterPoint(pose.sx, pose.sy)
        return hub + PosterPoint(r.x * cos(turn) - r.y * sin(turn), r.x * sin(turn) + r.y * cos(turn) + pose.dy)
    }
    /// Where a point of it (ems from its own pen) stood on the stage, and where it will.
    func stood(_ p: PosterPoint) -> PosterPoint { home.map { $0(posed(p, pose)) } ?? p }
    func lands(_ p: PosterPoint) -> PosterPoint { land.map { $0.map(posed(p, $0.pose)) } ?? p }
}

extension RestLetter {
    /// A point of the label as it lay, which was a little tilted.
    func onPaper(_ p: PosterPoint) -> PosterPoint {
        guard paper != nil else { return p + PosterPoint(along, 0) }
        let turn = CutoutTile.tilt * .pi / 180, q = p - label
        return label + PosterPoint(q.x * cos(turn) - q.y * sin(turn), q.x * sin(turn) + q.y * cos(turn))
    }
    /// From the label's own colour to the scrap's.
    func paperTone(_ to: OKLab, _ away: Double) -> OKLab { tone.map { Perceptual.mix($0, to, away) } ?? to }
}

/// The letters of the lines about a break, kept while it lasts: the words'
/// own views leave the stage one after another.
@MainActor
final class RestLetters: ObservableObject {
    private var takes: Double?
    fileprivate(set) var before: [RestLetter] = [], after: [RestLetter] = []
    private(set) var words: [WordPlace] = []
    private var placed = false, comes = false, coming = 0
    /// The words that are set from the line itself, not from a view: their colours are asked for on every frame.
    private var told: [Tone] = []
    private struct Tone { var after: Bool, number: Int, line: PosterLine, word: PosterLine.Word }
    /// The music as something with weight feels it: later than it is heard, and never at once.
    private(set) var felt: [Double] = []
    private var feltAt = -Double.infinity

    /// The same with no places to come from or go to.
    var unplaced: RestLetters {
        let copy = RestLetters()
        copy.before = before.map { var letter = $0; letter.home = nil; letter.free = -.infinity; letter.goes = -.infinity; letter.paper = nil; letter.tone = nil; letter.opacity = 1; return letter }
        copy.after = after.map { var letter = $0; letter.land = nil; return letter }
        return copy
    }

    /// A word's letters, `order` of them before it.
    static func letters(_ type: PosterType, word: Int, from order: Int, colour: Color, reads: Bool = false) -> [RestLetter] {
        var result: [RestLetter] = []
        // (A word whose letters are joined is not taken apart: it goes about whole.)
        let whole = type.letters.map(\.text).joined(), joined = !LyricScript.allowsGlyphMotion(whole) && !type.letters.contains { $0.picture != nil }
        let pieces = !joined ? type.letters : [PosterType.Letter(text: whole, x: 0, advance: type.advance, outline: type.letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) } } })]
        for letter in pieces where !letter.outline.isEmpty || letter.picture != nil {
            var at = letter; at.x = 0
            let box = PosterType.inked([at])
            result.append(RestLetter(glyph: at, middle: PosterPoint(box.midX, box.midY), ink: box.size, word: word, index: result.count, order: order + result.count, colour: colour, along: letter.x, reads: reads))
        }
        return result
    }

    func update(_ rest: PosterRest, places: [WordPlace], face: (String) -> CTFont, colour: (PosterLine, PosterLine.Word) -> Color, at point: (Anchor<[CGPoint]>) -> [CGPoint]) {
        if takes != rest.takes { takes = rest.takes; placed = false; before = []; after = []; words = []; comes = false; told = [] }
        feel(rest)
        let there = Self.last(places.filter { $0.comes == nil }.sorted { $0.start < $1.start }), next = places.filter { $0.comes != nil && $0.start >= rest.gives - 0.01 }.sorted { $0.start < $1.start }
        if !placed, !there.isEmpty || before.isEmpty {
            placed = !there.isEmpty
            before = []; words = there; told.removeAll { !$0.after }
            if there.isEmpty {
                for (index, word) in (rest.before?.words ?? []).enumerated() {
                    before += Self.letters(LooseType.set(word.text, face(word.text)), word: index, from: before.count, colour: rest.before.map { colour($0, word) } ?? .white)
                    if let line = rest.before { told.append(Tone(after: false, number: index, line: line, word: word)) }
                }
            } else {
                for (index, word) in there.enumerated() { before += Self.letters(LooseType.set(word.text, word.face), word: index, from: before.count, colour: word.colour, reads: word.reads) }
                // (As strongly as each was there then: some views go on fading.)
                for i in before.indices { before[i].opacity = there[before[i].word].opacity }
            }
        }
        for papered in there.indices where placed && words.count == there.count {
            // A label is cut half way between its letters. (Still one piece,
            // they overlap by a hair, or the cuts would show before there are any.)
            guard let label = there[papered].paper, before.first(where: { $0.word == papered })?.paper == nil else { continue }
            // (A mark between them has none: it is not hung up with them, and would leave a hole.)
            for i in before.indices where before[i].word == papered { before[i].tone = label.colour }
            let own = before.indices.filter { before[$0].word == papered && before[$0].hangs }
            func middle(_ i: Int) -> CGFloat { before[i].along + before[i].middle.x }
            for (n, i) in own.enumerated() {
                let from = n == 0 ? label.box.minX : -0.014 + (middle(own[n - 1]) + before[own[n - 1]].ink.width / 2 + middle(i) - before[i].ink.width / 2) / 2
                let to = n == own.count - 1 ? label.box.maxX : 0.014 + (middle(i) + before[i].ink.width / 2 + middle(own[n + 1]) - before[own[n + 1]].ink.width / 2) / 2
                before[i].paper = CGRect(x: from, y: label.box.minY, width: max(0.05, to - from), height: label.box.height)
                before[i].label = PosterPoint(label.box.midX, label.box.midY)
            }
        }
        if placed, there.count == words.count {
            // They come to rest for a moment yet, and are followed there.
            words = there
            let maps = there.map { WordMap(point($0.corners)) }
            // (They wait for a word still in its action, or would run over it; not for most of a short break.)
            let goes = min(there.map(\.free).max() ?? rest.takes, rest.takes + 0.4 * min(60, rest.span))
            for i in before.indices {
                let word = there[before[i].word]
                let map = maps[before[i].word]
                before[i].home = map; before[i].colour = word.colour; before[i].free = word.free; before[i].goes = max(goes, word.free); before[i].reads = word.reads; before[i].pose = pose(word, before[i], in: before)
                before[i].size = simd_length(map(PosterPoint(0, -1)) - map(PosterPoint(0, 0)))
            }
        }
        // The next line's, as its own view will have them, or as near as can be told.
        if !next.isEmpty, !comes {
            comes = true; after = []; coming = next.count; told.removeAll { $0.after }
            for (index, word) in next.enumerated() { after += Self.letters(LooseType.set(word.text, word.face), word: index, from: after.count, colour: word.colour, reads: word.reads) }
            // (A stage that rolls has only its first few there yet.)
            append(rest.after, from: (next.map(\.end).max() ?? 0) - 0.02, face: face, colour: colour)
        } else if after.isEmpty { append(rest.after, from: -.infinity, face: face, colour: colour) }
        // Where the first word goes.
        if comes, next.count == coming {
            for (index, word) in next.enumerated() where word.start <= next[0].start + 0.001 {
                let map = WordMap(point(word.corners)), size = simd_length(map(PosterPoint(0, -1)) - map(PosterPoint(0, 0)))
                for i in after.indices where after[i].word == index { after[i].land = (map, size, word.comes ?? word.colour, pose(word, after[i], in: after)) }
            }
            for i in after.indices where after[i].word < next.count { after[i].colour = next[after[i].word].colour }
        }
        // (The colours may still be on their way as a song opens.)
        for tone in told {
            let now = colour(tone.line, tone.word)
            if tone.after { for i in after.indices where after[i].word == tone.number { after[i].colour = now } }
            else { for i in before.indices where before[i].word == tone.number { before[i].colour = now } }
        }
    }

    /// The words sung last: none from before an earlier break, unless they are still to be seen.
    static func last(_ words: [WordPlace]) -> [WordPlace] {
        guard let cut = words.indices.dropFirst().last(where: { words[$0].start - (words[..<$0].map(\.end).max() ?? 0) > 2.4 && (words[..<$0].map(\.opacity).max() ?? 0) < 0.05 }) else { return words }
        return Array(words[cut...])
    }

    private func feel(_ rest: PosterRest) {
        let step = rest.time - feltAt
        defer { feltAt = rest.time }
        guard rest.bands.count == felt.count, step >= 0, step < 0.5 else { felt = rest.bands; return }
        for i in felt.indices { felt[i] += (rest.bands[i] - felt[i]) * (1 - exp(-step / (rest.bands[i] > felt[i] ? 0.075 : 0.16))) }
    }
}

private extension RestLetters {
    /// How a letter stands in its word just now.
    func pose(_ word: WordPlace, _ letter: RestLetter, in letters: [RestLetter]) -> LetterEntrance.Pose? {
        guard let voice = word.voice else { return nil }
        let own = letters.filter { $0.word == letter.word }, from = own.first?.along ?? 0, to = own.last.map { $0.along + $0.glyph.advance } ?? 1
        let share = (letter.along + letter.glyph.advance / 2 - from) / max(0.01, to - from)
        return voice.pose(index: letter.index, share: voice.rightToLeft ? 1 - share : share)
    }

    /// The words of the next line sung after `start`, each with its reading, as near as can be told to how it will be set.
    func append(_ line: PosterLine?, from start: Double, face: (String) -> CTFont, colour: (PosterLine, PosterLine.Word) -> Color) {
        guard let line else { return }
        for word in line.words where word.start > start {
            let number = (after.last?.word ?? -1) + 1
            after += Self.letters(LooseType.set(word.text, face(word.text)), word: number, from: after.count, colour: colour(line, word))
            told.append(Tone(after: true, number: number, line: line, word: word))
            if let reading = word.reading {
                after += Self.letters(LooseType.set(reading, LooseType.weighted(face(reading), .regular)), word: number + 1, from: after.count, colour: colour(line, word), reads: true)
                told.append(Tone(after: true, number: number + 1, line: line, word: word))
            }
        }
    }
}

struct WordsRestView: View {
    let composition: LyricComposition
    let rest: PosterRest
    @Environment(\.wordPlaces) private var places
    @Environment(\.lyricInk) private var ink
    @SurfaceStyle private var style
    @StateObject private var letters = RestLetters()

    var body: some View {
        GeometryReader { proxy in
            let _ = letters.update(rest, places: places, face: { style.settings.lyricMeasureFace(size: 200, hero: true, mood: .neutral, text: $0) },
                                   colour: colour, at: { proxy[$0] })
            let reach = rest.room.reach, foot = rest.room.whole.height - rest.room.stage.height
            // Its words' own size in a layout that rolls (`LyricComposition.rollingSizeShare`): the room is told in shares of the stage's.
            let unit = Double(rest.unit) / 0.8 * Double(composition.rollingSizeShare) * 1.55
            let rest = { var own = self.rest; own.bands = letters.felt; return own }()
            Canvas { context, _ in
                context.translateBy(x: reach.width, y: reach.height)
                @MainActor func draw(_ context: GraphicsContext, _ rest: PosterRest, _ letters: RestLetters) {
                    var pen = RestPen(context: context, ink: ink, rest: rest)
                    switch composition {
                    case .cutout: CutoutRest.draw(letters, with: &pen)
                    case .spoken: SpokenRest.draw(letters, unit: unit, focus: Double(rest.room.whole.height - foot) * 0.54, with: &pen)
                    default: ScatteredRest.draw(letters, with: &pen)
                    }
                }
                if rest.reduceMotion { still(context, draw); return }
                // The words' own shadow goes as the letters leave them, and is there again as the next one's do.
                let shade = max(1 - Easing.smoothstep(rest.since / 0.6), rest.gives.isFinite ? 1 - Easing.smoothstep(rest.left / 0.5) : 0)
                guard shade > 0.01 else { draw(context, rest, letters); return }
                context.addFilter(.shadow(color: ink.shadow.opacity(0.27 * shade), radius: 7, x: 0, y: 2))
                context.drawLayer { draw($0, rest, letters) }
            }
            .padding(.horizontal, -reach.width).padding(.vertical, -reach.height)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// With Reduce Motion: the line goes out where it stands, and one moment
    /// of the break comes up slowly in its place, and goes before the next.
    private func still(_ context: GraphicsContext, _ draw: (GraphicsContext, PosterRest, RestLetters) -> Void) {
        let long = rest.gives.isFinite ? rest.span : 60, slow = min(1.4, long * 0.28)
        var line = context, one = context
        line.opacity = 1 - Easing.smoothstep(rest.since / slow)
        if line.opacity > 0.004 {
            // (As one: a label is in pieces already.)
            line.drawLayer { layer in
                var pen = RestPen(context: layer, ink: ink, rest: rest)
                for letter in letters.before { CutoutRest.flat(letter, with: &pen) }
            }
        }
        one.opacity = Easing.smoothstep((rest.since - slow * 0.8) / slow) * (rest.gives.isFinite ? 1 - Easing.smoothstep(1 - rest.left / slow) : 1)
        guard one.opacity > 0.004 else { return }
        var moment = rest
        moment.takes = 0; moment.gives = .infinity; moment.bands = []; moment.time = composition == .spoken ? 7 : 6
        one.drawLayer { draw($0, moment, letters.unplaced) }
    }

    private func colour(_ line: PosterLine, _ word: PosterLine.Word) -> Color {
        let sample = ink.sample(slot: line.words.count > 1 ? Double(word.id) / Double(line.words.count - 1) : 0.5, seed: UInt64(abs(line.seed &+ word.id)))
        return sample.sweeps ? sample.sung : sample.rest
    }
}

/// Puts letters down.
struct RestPen {
    var context: GraphicsContext
    let ink: LyricInk
    let rest: PosterRest

    /// A letter, its ems put on the stage by `map`.
    mutating func letter(_ letter: RestLetter, colour: Color, opacity: Double, _ map: (PosterPoint) -> PosterPoint) {
        guard opacity > 0.004 else { return }
        if let box = letter.glyph.picture {
            let low = map(PosterPoint(box.minX, box.minY)), high = map(PosterPoint(box.maxX, box.maxY)), size = simd_length(high - low) / 2.squareRoot()
            var copy = context
            copy.opacity = context.opacity * opacity
            copy.draw(Text(letter.glyph.text).font(.system(size: max(1, size * 0.9))), at: CGPoint(x: (low.x + high.x) / 2, y: (low.y + high.y) / 2))
            return
        }
        var path = Path()
        for contour in letter.glyph.outline {
            path.addLines(contour.map { let p = map($0); return CGPoint(x: p.x, y: p.y) })
            path.closeSubpath()
        }
        fill(path, colour, opacity)
    }

    mutating func fill(_ path: Path, _ colour: Color, _ opacity: Double = 1) {
        guard opacity > 0.004 else { return }
        let was = context.opacity
        context.opacity = was * min(1, opacity)
        context.fill(path, with: .color(colour))
        context.opacity = was
    }
}
