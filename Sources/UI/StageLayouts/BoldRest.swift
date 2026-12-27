import CoreText
import SwiftUI

// What goes with the words in Hinge, Torque, Road and Carousel, and what
// happens there where nothing is sung. These four are drawn as views, not on
// the canvas of the layouts of moving type, but are handed the same things
// (`PosterRest.swift`): each word's reading, the voices behind the lead, and
// the break. Each sets them by its own move, in its own file:
//
//   Hinge     readings on the wheel's next face; answers in a column of their
//             own that rolls the other way; a break lets the wheel go.
//   Torque    readings in a storey of the column, wrung the other way;
//             answers in one that turns against it; a break wrings a tower.
//   Road      readings painted on the road; answers are oncoming traffic; a
//             break is a drive down an avenue of the letters.
//   Carousel  readings on a second thread of the drum; answers on a ring
//             inside it, turning back; a break is the whole drum, seen from afar.
//
// This file holds what they share: letters as outlines, how strongly a word
// is lit, and the view a break is drawn in.

extension LyricComposition {
    /// What these four set themselves of what goes with the words.
    var stageSets: PosterSets {
        switch self {
        case .hinge, .torque, .road, .carousel: return .all
        default: return []
        }
    }
}

// MARK: - Letters

/// A word as outlines, in ems: from the pen's start on the baseline, y down.
@MainActor
struct StageGlyphs {
    struct Letter {
        /// Where its pen starts, and how far it goes.
        var x: CGFloat, advance: CGFloat
        /// From its own pen.
        var path: Path
        /// Not an outline (an emoji): drawn as text.
        var picture: String? = nil
        var middle: CGFloat { x + advance / 2 }
    }
    var letters: [Letter] = []
    var advance: CGFloat = 0
    /// Its ink over and under the baseline.
    var up: CGFloat = 0.7, down: CGFloat = 0

    private struct Key: Hashable { let text: String, face: LyricFontIdentity, mood: LyricFace, hero: Bool, pick: UInt64, alternate: Bool }
    private static var known: [Key: StageGlyphs] = [:]

    /// As `Settings.lyricFont` sets it.
    static func set(_ text: String, hero: Bool, face: LyricFontIdentity, settings: Settings, mood: TrackMood, seed: UInt64? = nil, alternate: Bool = false) -> StageGlyphs {
        let key = Key(text: text, face: face, mood: mood.face, hero: hero, pick: face.randomize ? (seed ?? 0) % 4 : 0, alternate: alternate)
        if let set = known[key] { return set }
        if known.count > 2000 { known.removeAll(keepingCapacity: true) }
        // (As large as it is measured for the layouts: `StageType.box`.)
        let size: CGFloat = 240, share = 1 / size
        let font = settings.lyricMeasureFace(size: size, hero: hero, mood: mood, seed: seed, alternate: alternate, text: text)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font as Any]))
        let units = Array(text.utf16), small = CGAffineTransform(scaleX: share, y: -share)
        var set = StageGlyphs()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            let count = CTRunGetGlyphCount(run), pictures = CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places)
            CTRunGetAdvances(run, CFRange(), &advances); CTRunGetStringIndices(run, CFRange(), &indices)
            for i in 0..<count {
                let x = places[i].x * share, wide = advances[i].width * share
                let path = pictures ? Path() : CTFontCreatePathForGlyph(font, glyphs[i], nil).map { Path($0).applying(small) } ?? Path()
                // (A mark set over a letter goes where the letter goes.)
                if wide < 0.02, let last = set.letters.last, !pictures {
                    set.letters[set.letters.count - 1].path.addPath(path, transform: CGAffineTransform(translationX: x - last.x, y: -places[i].y * share))
                    continue
                }
                var letter = Letter(x: x, advance: wide, path: path)
                if pictures {
                    let from = indices[i], to = indices.filter { $0 > from }.min() ?? CTRunGetStringRange(run).location + CTRunGetStringRange(run).length
                    letter.picture = String(decoding: units[from..<max(from, min(units.count, to))], as: UTF16.self)
                }
                set.letters.append(letter)
            }
        }
        set.advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) * share
        var ink = CGRect.null
        for letter in set.letters where !letter.path.isEmpty { ink = ink.union(letter.path.boundingRect) }
        if !ink.isNull { set.up = max(0.1, -ink.minY); set.down = max(0, ink.maxY) }
        known[key] = set
        return set
    }
}

/// Puts letters down. `place` takes a point of a letter (ems, from its pen)
/// to the stage (points).
struct StageBrush {
    var context: GraphicsContext
    /// What is asked of it is worked out and nothing filled, for timing it.
    var dry = false

    mutating func letter(_ letter: StageGlyphs.Letter, _ place: CGAffineTransform, _ colour: Color, _ opacity: Double = 1) {
        guard opacity > 0.004, !dry else { return }
        if let picture = letter.picture {
            var c = context
            c.opacity *= min(1, opacity)
            c.concatenate(place)
            c.scaleBy(x: 0.01, y: 0.01)
            c.draw(Text(picture).font(.system(size: 86)), at: CGPoint(x: letter.advance * 50, y: -36))
            return
        }
        guard !letter.path.isEmpty else { return }
        context.fill(letter.path.applying(place), with: .color(opacity >= 0.996 ? colour : colour.opacity(opacity)))
    }

    /// From a letter's ems to `at`, its middle `lift` over the baseline there,
    /// each em `size` along the two axes given.
    static func place(_ letter: StageGlyphs.Letter, lift: CGFloat, size: CGFloat, at: CGPoint, across: CGVector, down: CGVector) -> CGAffineTransform {
        let a = across.dx * size, b = across.dy * size, c = down.dx * size, d = down.dy * size
        return CGAffineTransform(a: a, b: b, c: c, d: d, tx: at.x - letter.advance / 2 * a + lift * c, ty: at.y - letter.advance / 2 * b + lift * d)
    }
}

// MARK: - How a word of these is lit

enum StageLit {
    /// How strongly a reading is there before its word is sung: enough to
    /// read ahead by, for whoever sings from it.
    static let waiting = 0.40

    /// 0 to 1: how far letter `index` of `count` is sung, one after another
    /// over the word.
    static func letter(_ index: Int, of count: Int, start: Double, end: Double, at time: Double, still: Bool = false) -> Double {
        if still { return time >= start - StageMotion.lead ? 1 : 0 }
        let span = max(0.10, end - start), each = span / Double(max(1, count))
        return Easing.smoothstep((time - start + 0.04 - each * Double(index)) / max(0.09, each * 1.4))
    }
    /// The word taken by the voice and let go again: a small lift.
    static func lift(start: Double, end: Double, at time: Double) -> Double {
        Easing.smoothstep((time - start + 0.06) / 0.16) * (1 - Easing.smoothstep((time - end) / 0.4))
    }
}

/// Things in a row kept `gap` apart, each as near as can be to where it would
/// be: `centres` in order, from left to right.
enum StageSpread {
    static func places(_ centres: [Double], widths: [Double], gap: Double) -> [Double] {
        guard centres.count == widths.count, !centres.isEmpty else { return centres }
        // Take out the room they must have; what is left has only to rise.
        var room = [0.0]
        for i in 1..<max(1, centres.count) { room.append(room[i - 1] + (widths[i - 1] + widths[i]) / 2 + gap) }
        var pools: [(sum: Double, count: Int)] = []
        for i in centres.indices {
            pools.append((centres[i] - room[i], 1))
            while pools.count > 1, pools[pools.count - 2].sum / Double(pools[pools.count - 2].count) > pools[pools.count - 1].sum / Double(pools[pools.count - 1].count) {
                let last = pools.removeLast()
                pools[pools.count - 1].sum += last.sum; pools[pools.count - 1].count += last.count
            }
        }
        let level = pools.flatMap { pool in Array(repeating: pool.sum / Double(pool.count), count: pool.count) }
        return centres.indices.map { level[$0] + room[$0] }
    }
}

/// One word of a reading or of an answer, set.
@MainActor
struct StageAsideWord {
    /// The run of the line it goes with.
    var run: Int
    var text: String
    var start: Double, end: Double
    var type: StageGlyphs
}

extension StageLyricView {
    /// The line's romanisation, each word with the run it reads.
    func readingWords(_ runs: [StageRun]) -> [StageAsideWord] {
        guard !reading.isEmpty, !runs.isEmpty else { return [] }
        let face = LyricFontIdentity(settings: settings)
        return reading.compactMap { word in
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            // (A little early or late is still the same word: they are timed by the same tokens.)
            let run = runs.lastIndex { $0.start <= word.start + 0.02 } ?? 0
            return StageAsideWord(run: run, text: text, start: word.start, end: max(word.end, word.start + 0.05),
                                  type: StageGlyphs.set(text, hero: false, face: face, settings: settings, mood: mood))
        }
    }

    /// The voices behind the lead, each answer's words with the run they come after.
    func answerWords(_ runs: [StageRun]) -> [[StageAsideWord]] {
        guard !answers.isEmpty, !runs.isEmpty else { return [] }
        let face = LyricFontIdentity(settings: settings)
        return answers.compactMap { group in
            var words: [StageAsideWord] = []
            for (index, word) in group.words.enumerated() {
                let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                if index > 0, group.glue.indices.contains(index), group.glue[index], var last = words.popLast() {
                    last.text += text; last.end = max(last.end, word.end)
                    last.type = StageGlyphs.set(last.text, hero: false, face: face, settings: settings, mood: mood)
                    words.append(last)
                } else {
                    let run = runs.lastIndex { $0.start <= (group.words.first?.start ?? word.start) } ?? 0
                    words.append(StageAsideWord(run: run, text: text, start: word.start, end: max(word.end, word.start + 0.05),
                                                type: StageGlyphs.set(text, hero: false, face: face, settings: settings, mood: mood)))
                }
            }
            return words.isEmpty ? nil : words
        }
    }

    /// A run as outlines, in the very face the layout sets it in.
    func glyphs(_ run: StageRun, face: LyricFontIdentity) -> StageGlyphs {
        StageGlyphs.set(run.text, hero: true, face: face, settings: settings, mood: mood, seed: UInt64(abs(seed &+ run.id)), alternate: setsAlternate(run.id))
    }

    /// The run's extent, for a line that is not on the stage itself (its accents told).
    func box(_ run: StageRun, face: LyricFontIdentity, accents: WordAccentPlan) -> StageTypeBox {
        StageType.box(run.text, symbol: accents[run.parts.first?.source]?.symbol, face: face, settings: settings, mood: mood,
                      seed: UInt64(abs(seed &+ run.id)), alternate: setsAlternate(run.id))
    }

    /// 0 to 1: the readings of a line that comes on by itself coming with it.
    func readingsCome(_ runs: [StageRun]) -> Double {
        carry?.incoming != nil || fromRest ? 1 : Easing.smoothstep((time - (runs.first?.start ?? 0) + StageMotion.lead) / 0.18)
    }

    /// Word by word, in a line whose readings stand ready under it (Hinge,
    /// Carousel): the next word does not wait there as well, a little low as
    /// its entrance has it, or it lay across its own reading.
    func readWordByWord(_ runs: [StageRun]) -> WordByWord {
        var mode = wordByWord(runs)
        if !reading.isEmpty { mode.previews = false }
        return mode
    }
    /// How strongly a line's first word stands ready as a break ends.
    static let ready = 0.25
    func shownOverReading(_ index: Int, of runs: [StageRun], mode: WordByWord, waiting: Double, size: CGFloat) -> WordShown {
        var shown = wordShown(index, of: runs, mode: mode, waiting: waiting, size: size)
        guard !reading.isEmpty, mode.reveals else { return shown }
        let since = time - runs[index].start + StageMotion.lead, setDown = !mode.chosen && !reduceMotion && !tiled(runs[index])
        if setDown {
            // Set down on it from above: from below it came up through it. (After a break the first one is there.)
            let there = fromRest && index == 0
            shown.letters = nil
            shown.pose = there ? nil : .init(offset: CGSize(width: 0, height: -0.16 * size * CGFloat(1 - StageCurve.spring(since, 10))))
            shown.opacity = (there ? Self.ready : 0) + (1 - (there ? Self.ready : 0)) * Easing.smoothstep(since / 0.20)
        } else if since < 0 { shown.opacity = 0 }
        return shown
    }

    /// How strongly each run of this line is there as the line takes the
    /// stage after a break, before anything of it is sung.
    func waits(_ runs: [StageRun], waiting: Double) -> [Double] {
        let mode = readWordByWord(runs)
        guard mode.reveals else { return runs.map { _ in waiting } }
        if !reading.isEmpty { return runs.map { $0.id == 0 && !mode.chosen && !tiled($0) ? Self.ready : 0 } }
        return runs.map { mode.previews && $0.id == 0 && (LyricRuns.isPreviewWord($0.text) || $0.parts.count > 1) ? Self.ready : 0 }
    }

    /// Where the letters of a word that waits to make its entrance stand
    /// (`LetterEntrance.previewed`), each from its own pen: a break leaves the
    /// next line's first word there, for the line to take it up.
    func waitingPoses(_ run: StageRun, _ type: StageGlyphs, of runs: [StageRun]) -> [CGAffineTransform] {
        let mode = readWordByWord(runs), still = type.letters.map { _ in CGAffineTransform.identity }
        guard mode.reveals, mode.previews, !type.letters.isEmpty else { return still }
        let style: WordArrival = mode.chosen ? settings.arrival(in: composition, for: LyricsFetcher.Word(text: run.text, start: run.start, end: run.end)) : .lift
        guard let entrance = LetterEntrance.make(style, text: run.text, start: run.start - StageMotion.lead, end: run.end, at: run.start - StageMotion.lead - 0.01, size: 100,
                                                 seed: UInt64(abs(seed &+ run.id)), whole: tiled(run), previewed: true) else { return still }
        let count = type.letters.count, side: CGFloat = entrance.rightToLeft ? -1 : 1, centre = type.advance / 2
        return type.letters.enumerated().map { index, letter in
            let along = Double((letter.middle - centre) * side), before = index > 0 ? Double((letter.middle - type.letters[index - 1].middle) * side) : 0.5
            let pose = LetterEntrance.pose(style, index: index, count: count, u: entrance.clock(0, index: index, count: count, along: along), along: along, before: before, seed: entrance.seed)
            let x = letter.advance * CGFloat(side < 0 ? 1 - pose.ax : pose.ax), y = -CGFloat(pose.ay)
            return CGAffineTransform(translationX: -x, y: -y)
                .concatenating(CGAffineTransform(scaleX: pose.sx, y: pose.sy))
                .concatenating(CGAffineTransform(a: 1, b: 0, c: CGFloat(pose.lean) * side, d: 1, tx: 0, ty: 0))
                .concatenating(CGAffineTransform(rotationAngle: pose.turn * .pi / 180 * Double(side)))
                .concatenating(CGAffineTransform(translationX: x + CGFloat(pose.dx) * side, y: y + CGFloat(pose.dy)))
        }
    }
}

// MARK: - A break

/// One frame of a break on one of these stages: the lines on either side as
/// the stage sets them, nil where there is none.
struct StageRest {
    var rest: PosterRest
    var before: StageLyricView?, after: StageLyricView?
    /// The words of theirs that wear a symbol, which takes room.
    var marks: (before: WordAccentPlan, after: WordAccentPlan) = (.none, .none)
    /// Whose line the one before was, in a duet.
    var part: LyricsFetcher.Line.Part? = nil
    /// How lively the song is (`TrackMood.energy`).
    var energy = 0.5
    /// Room the song's kept title has at the stage's foot, which Torque keeps clear of.
    var foot: CGFloat { max(0, rest.room.whole.height - rest.room.stage.height) }

    /// For how long the line itself stays under the letters that take its
    /// place, so that nothing of it goes in one frame (a tile, a shadow).
    static let seam = 0.22
    /// The next line is there itself for the last moment, its first word
    /// already on its way (`StageMotion.lead`).
    static let hand = 0.05
    var handsOn: Bool { after != nil && !rest.reduceMotion && rest.left <= Self.hand }
}

/// Whether a line takes the stage from a break that one of these layouts
/// drew: that has brought it to its place, so it does not come on as well.
private struct LyricFromRestKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var lyricFromRest: Bool {
        get { self[LyricFromRestKey.self] }
        set { self[LyricFromRestKey.self] = newValue }
    }
}

/// A line's words, for a break.
@MainActor
struct StageWordset {
    struct Word {
        var run: StageRun, type: StageGlyphs, box: StageTypeBox, sung: Color, rest: Color
        /// How strongly it waits to be sung, and where its letters stand then.
        var waits: Double, stands: [CGAffineTransform]
    }
    var words: [Word] = []
    var runs: [StageRun] = []
    /// How far over the line its sung words stand as the break begins (`SungLift`), in ems.
    var lift: CGFloat = 0

    init(_ line: StageLyricView?, marks: WordAccentPlan, ink: LyricInk, sung: Bool) {
        guard let line else { return }
        runs = StageRun.make(line.words, glue: line.glue)
        lift = sung && ink.mode == .sungSweep ? CGFloat(SungLift.rise) : 0
        let face = LyricFontIdentity(settings: line.settings), waits = line.waits(runs, waiting: ink.mode == .sungSweep ? 0.6 : 0.36)
        words = runs.map { run in
            let sample = ink.sample(slot: runs.count > 1 ? Double(run.id) / Double(runs.count - 1) : 0.5, seed: UInt64(abs(line.seed &+ run.id)))
            let type = line.glyphs(run, face: face)
            return Word(run: run, type: type, box: line.box(run, face: face, accents: marks), sung: sample.sweeps ? sample.sung : sample.rest, rest: sample.rest, waits: waits[run.id],
                        stands: sung ? [] : line.waitingPoses(run, type, of: runs))
        }
    }
}

struct StageRestView: View {
    let at: StageRest
    let composition: LyricComposition
    /// The line stays under its letters while they take over from it.
    var seams = true
    @Environment(\.lyricInk) private var ink

    /// Room round the stage that is drawn on, on each side.
    static func reach(_ room: PosterRoom, stage: CGSize) -> CGSize {
        CGSize(width: max(room.reach.width, stage.width * 0.125), height: max(room.reach.height, stage.height * 0.20))
    }

    var body: some View {
        let rest = at.rest, stage = (at.before ?? at.after)?.stageSize ?? rest.room.stage, reach = Self.reach(rest.room, stage: stage)
        ZStack {
            if rest.reduceMotion { still(rest, stage: stage, reach: reach) } else {
                let passed = at.before == nil || !seams ? 1 : min(1, rest.since / StageRest.seam)
                if passed < 1, let line = at.before { stood(line).opacity(1 - Easing.smoothstep((passed - 0.45) / 0.55)) }
                canvas(at, stage: stage, reach: reach).opacity(Easing.smoothstep(passed / 0.5))
                if at.handsOn, var line = at.after {
                    let _ = line.time = rest.time
                    line.environment(\.lyricWordAccents, at.marks.after).environment(\.lyricFromRest, true).environment(\.lyricStageFoot, at.foot)
                }
            }
        }
        .frame(width: stage.width, height: stage.height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The line as it stood, gone once its letters have been taken over.
    private func stood(_ line: StageLyricView) -> some View {
        line.environment(\.lyricWordAccents, at.marks.before).environment(\.lyricLinePart, at.part).environment(\.lyricStageFoot, at.foot)
    }

    private func canvas(_ at: StageRest, stage: CGSize, reach: CGSize) -> some View {
        Canvas { context, _ in
            context.translateBy(x: reach.width, y: reach.height)
            var brush = StageBrush(context: context)
            draw(at, with: &brush, stage: stage, reach: reach)
        }
        .padding(.horizontal, -reach.width).padding(.vertical, -reach.height)
    }

    /// With Reduce Motion the break is a few pictures of itself, each standing
    /// still for a while and dissolving into the next, whatever the music does.
    @ViewBuilder
    private func still(_ rest: PosterRest, stage: CGSize, reach: CGSize) -> some View {
        let stands = 7.0, melts = 1.6, number = max(0, (rest.since / stands).rounded(.down)), into = number > 0 ? Easing.smoothstep((rest.since - number * stands) / melts) : 1
        let there = Easing.smoothstep((rest.since - 0.35) / 1.0) * (rest.gives.isFinite ? Easing.smoothstep(rest.left / min(1.0, 0.3 * rest.span)) : 1)
        if let line = at.before, rest.since < 0.6 { stood(line).opacity(1 - Easing.smoothstep(rest.since / 0.5)) }
        if rest.span > 3 {
            ForEach(number > 0 && into < 1 ? [number - 1, number] : [number], id: \.self) { picture in
                canvas(frozen(rest, picture), stage: stage, reach: reach).opacity(there * (picture == number ? into : 1 - into))
            }
        }
    }

    /// The break as it is some way in, the music even.
    private func frozen(_ rest: PosterRest, _ picture: Double) -> StageRest {
        var at = at
        at.rest.reduceMotion = false
        at.rest.gives = .infinity
        at.rest.time = rest.takes + 5.4 + picture * 6.1
        at.rest.bands = (0..<PosterRest.bandCount).map { 0.34 + 0.16 * sin(Double($0) * 0.9 + picture * 2) }
        at.rest.level = 0.4; at.rest.beat = 0
        return at
    }

    @MainActor func draw(_ at: StageRest, with brush: inout StageBrush, stage: CGSize, reach: CGSize) {
        switch composition {
        case .hinge: HingeRest.draw(at, ink: ink, stage: stage, reach: reach, with: &brush)
        case .carousel: CarouselRest.draw(at, ink: ink, stage: stage, reach: reach, with: &brush)
        case .road: RoadRest.draw(at, ink: ink, stage: stage, reach: reach, with: &brush)
        case .torque: TorqueRest.draw(at, ink: ink, stage: stage, reach: reach, with: &brush)
        default: break
        }
    }
}
