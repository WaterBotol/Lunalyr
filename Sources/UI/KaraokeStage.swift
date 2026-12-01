import CoreText
import SwiftUI

// MARK: - Karaoke mode
//
// Lyrics set the way karaoke rooms set them (research and sources:
// work/karaoke-mode-research-2026-11-29.md; the owner picked this look,
// "Stage", on 29 Nov 2026). Two rows in the lower third: the top row starts
// at the left margin, the bottom row ends at the right one. A verse's first
// line always takes the top row. White letters turn the sung colour as a
// hard-edged wipe passes through them (no outline since round 3, a soft
// shadow alone: `KaraokeType`),
// word by word as each is sung. A line comes in shortly before it is sung,
// and the line two after it takes its row a second after it has been sung,
// so the next line is always waiting. A numbered badge counts 3, 2, 1 into
// each verse. A romanisation is set under its line at half size and wiped
// with it; backing words in brackets are lifted onto a small line of their
// own under it (KaraokeBacking.swift).

/// The colours the karaoke stage draws with.
struct KaraokeColours: Equatable {
    /// Words before the wipe reaches them, and their edge.
    var unsung: Color
    var unsungEdge: Color
    /// Words the wipe has passed, and their edge.
    var sung: Color
    var sungEdge: Color

    /// The karaoke blue the owner picked from the renders.
    static let karaokeBlue = Color(red: 0.16, green: 0.45, blue: 1.0)

    /// White letters sung in `sung`; the edge colours are used only when
    /// `KaraokeType.edge` draws an outline (none since round 3).
    static func stage(sung: Color = karaokeBlue) -> KaraokeColours {
        KaraokeColours(unsung: .white, unsungEdge: Color(red: 0.03, green: 0.04, blue: 0.10),
                       sung: sung, sungEdge: .white)
    }
}

// MARK: - When each line shows

/// When each sung line comes on screen and goes, which row it takes, and
/// where verses start. Pure arithmetic on the lines' times; one per song.
struct KaraokeSchedule: Equatable {
    struct Entry: Equatable {
        /// The line in the song's lines.
        var line: Int
        /// When its lead's singing starts and ends (backing words lifted
        /// out of it are not counted).
        var start: Double
        var end: Double
        /// When the line has come in, and when it has gone.
        var appear: Double
        var leave: Double
        /// 0 for the top row, 1 for the bottom.
        var row: Int
        /// When the countdown into this line starts (a verse's first line
        /// after a gap, only): `countFrom` seconds before it.
        var countdown: Double?
        /// The line two after it takes its row as it goes (a quick swap),
        /// rather than it fading out before a break.
        var replaced: Bool
        /// When this line's verse comes in, and when its last line has gone
        /// (Band and Scroll keep a verse's lines up, rolling, between them).
        var verseAppear: Double = 0
        var verseLeave: Double = 0
        /// When its singing ends, backing words included: what it lingers after.
        var sungUntil: Double = 0
        /// When its first wipe starts, backing words included.
        var wipeFrom: Double = 0
    }

    var entries: [Entry]
    /// The lines that had backing words, by line: their lead and the
    /// backing lifted out of it (KaraokeBacking.swift).
    var backing: [Int: KaraokeBacking] = [:]
    /// Those backing words on a lane of their own (Stage, Neon;
    /// KaraokeBackingLane.swift).
    var lane = KaraokeBackingLane()

    /// A gap at least this long between lines starts a new verse: the
    /// stage clears, and the verse comes back with a countdown (5 s in
    /// karaoke players that copy the machines; research [34]).
    static let verseGap = 5.0
    /// How long before a verse's first line its first two lines come in.
    static let verseLead = 2.5
    /// The countdown: a number a second, 3, 2, 1, into each verse
    /// (KaraokeCountdown.swift).
    static let countFrom = 3
    /// How long before its first word a line comes in: DAM's measured
    /// 1.87 s (JOYSOUND's is 1.37 s; research [3]).
    static let lead = 1.9
    /// The least notice a line gets when the line before it in its row
    /// runs late.
    static let shortestLead = 0.6
    /// How long a sung line stays before the line after next replaces it,
    /// or before a break: DAM's measured 1.0 s (JOYSOUND 0.87 s).
    static let linger = 1.0
    /// After its row is free, a line takes at least this long to come in.
    static let swap = 0.12
    /// Fades: in, out when replaced, out before a break.
    static let fadeIn = 0.18
    static let swapOut = 0.12
    static let fadeOut = 0.35

    /// Lines with words to sing: not breaks, credits or empty lines.
    static func sung(_ lines: [LyricsFetcher.Line]) -> [Int] {
        lines.indices.filter { index in
            let line = lines[index]
            return !line.isInstrumental && line.credit != true
                && !line.text.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    init(lines: [LyricsFetcher.Line]) {
        let sung = Self.sung(lines)
        var entries: [Entry] = []
        var verseFirst = 0
        var verseStarts: [Bool] = []
        var backing: [Int: KaraokeBacking] = [:]
        for (ordinal, index) in sung.enumerated() {
            // Backing words are lifted out: the lead's words time the line,
            // and the line lingers after the last of either.
            let lifted = KaraokeBacking.lift(lines[index])
            if let lifted { backing[index] = lifted }
            let line = lifted?.lead ?? lines[index]
            let end = lifted.map { $0.lead.words.isEmpty ? $0.end : Self.sungEnd($0.lead) } ?? Self.sungEnd(line)
            let sungUntil = max(end, lifted?.end ?? end)
            let wipeFrom = min(line.start, lifted?.start ?? line.start)
            let previousEnd = ordinal > 0 ? entries[ordinal - 1].sungUntil : -Double.infinity
            let startsVerse = ordinal == 0 || line.start - previousEnd >= Self.verseGap
            if startsVerse { verseFirst = ordinal }
            verseStarts.append(startsVerse)
            let row = (ordinal - verseFirst) % 2
            var appear: Double
            if startsVerse {
                appear = line.start - Self.verseLead
            } else if ordinal - verseFirst == 1 {
                // A verse's second line comes in with its first.
                appear = entries[ordinal - 1].appear
            } else {
                // `lead` before it is sung, once the line two before (in the
                // same row) has been sung and has lingered; sooner when that
                // would leave too little notice, but never on top of it.
                let free = entries[ordinal - 2].sungUntil
                appear = min(max(line.start - Self.lead, free + Self.linger), line.start - Self.shortestLead)
                appear = max(appear, free + Self.swap)
            }
            // The song's first line counts down only with room to (2.5 s).
            let countdown = startsVerse && line.start - max(previousEnd, 0) >= Self.verseLead
                ? line.start - Double(Self.countFrom) : nil
            entries.append(Entry(line: index, start: line.start, end: end, appear: appear,
                                 leave: sungUntil + Self.linger, row: row, countdown: countdown, replaced: false,
                                 sungUntil: sungUntil, wipeFrom: wipeFrom))
        }
        // A line goes when the line two after it takes its row, if that is
        // before its linger is over.
        for ordinal in entries.indices {
            let after = ordinal + 2
            if after < entries.count, entries[after].row == entries[ordinal].row,
               entries[after].appear <= entries[ordinal].sungUntil + Self.linger + 0.01 {
                entries[ordinal].leave = entries[after].appear
                entries[ordinal].replaced = true
            }
        }
        // Each verse's first line's arrival, and its last line's end and linger.
        var verseAppear = 0.0
        for ordinal in entries.indices {
            if verseStarts[ordinal] { verseAppear = entries[ordinal].appear }
            entries[ordinal].verseAppear = verseAppear
        }
        var verseLeave = 0.0
        for ordinal in entries.indices.reversed() {
            if ordinal + 1 == entries.count || verseStarts[ordinal + 1] {
                verseLeave = entries[ordinal].sungUntil + Self.linger
            }
            entries[ordinal].verseLeave = verseLeave
        }
        self.entries = entries
        self.backing = backing
        lane = KaraokeBackingLane(backing: backing)
    }

    /// The line `entry` sets: its lead, without the backing words lifted out.
    func lead(_ entry: Entry, in lines: [LyricsFetcher.Line]) -> LyricsFetcher.Line {
        backing[entry.line]?.lead ?? lines[entry.line]
    }

    /// Where singing ends: the last word's end when the words are timed,
    /// else the end of the line's estimated sweep.
    static func sungEnd(_ line: LyricsFetcher.Line) -> Double {
        if line.wordTimed, let last = line.words.last { return max(last.end, line.start + 0.1) }
        return max(LyricsFetcher.estimatedSweepEnd(of: line), line.start + 0.1)
    }

    /// How present `entry` is at `time`, 0...1.
    static func presence(_ entry: Entry, at time: Double) -> Double {
        Easing.smoothstep((time - entry.appear) / fadeIn)
            * (1 - Easing.smoothstep((time - entry.leave) / (entry.replaced ? swapOut : fadeOut)))
    }

    /// Whether anything on the stage moves at `time`: a line coming in or
    /// going, a wipe (backing words' included), or a countdown. Between
    /// them the stage is still.
    func moves(at time: Double) -> Bool {
        entries.contains { entry in
            // From a little before, as a still stage ticks only 12 times a second.
            let early = 0.15
            let wiping = time >= entry.wipeFrom - early && time <= entry.sungUntil + 0.05
            // Its romanisation and translation come in up to 0.12 s after it.
            let arriving = time >= entry.appear - early
                && time <= entry.appear + Self.fadeIn + 2 * KaraokeStage.subStagger + 0.05
            let going = time >= entry.leave - early && time <= entry.leave + Self.fadeOut + 0.05
            let counting = entry.countdown.map { time >= $0 - early && time <= entry.start + 0.25 } ?? false
            return wiping || arriving || going || counting
        }
    }
}

// MARK: - A line set as paths

/// One line of type as glyph outlines, grouped by word with each word's
/// span along the line, so a wipe can be drawn at any point.
final class KaraokeText {
    struct Word {
        var path: CGPath
        var x0: CGFloat
        var x1: CGFloat
        var start: Double
        var end: Double
    }

    let words: [Word]
    let width: CGFloat
    let size: CGFloat
    /// Where the first word starts and the last ends.
    let x0: CGFloat
    let x1: CGFloat

    /// `text` set in `font`, its `words` found in it in order (as
    /// `LyricRuns.glue` finds them). Letters between words (punctuation) are
    /// drawn with the word before, letters before the first word with the
    /// first; each word's wipe span is its own letters. Without words found
    /// the whole line is one word sung from `start` to `end`.
    init(text: String, words timed: [LyricsFetcher.Word], start: Double, end: Double, font: CTFont) {
        // Karaoke's tracking (`KaraokeType.tracking`).
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): CTFontGetSize(font) * KaraokeType.tracking,
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        size = CTFontGetSize(font)

        // Each word's range in UTF-16 offsets.
        let ns = text as NSString
        var spans: [(range: NSRange, start: Double, end: Double)] = []
        var cursor = 0
        for word in timed {
            let token = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty, cursor < ns.length else { continue }
            let found = ns.range(of: token, options: [], range: NSRange(location: cursor, length: ns.length - cursor))
            guard found.location != NSNotFound else { continue }
            spans.append((found, word.start, word.end))
            cursor = found.location + found.length
        }
        if spans.isEmpty { spans = [(NSRange(location: 0, length: ns.length), start, end)] }
        // Each span owns up to the next one's start; the first from the line's.
        var owned: [NSRange] = []
        for (index, span) in spans.enumerated() {
            let from = index == 0 ? 0 : span.range.location
            let to = index + 1 < spans.count ? spans[index + 1].range.location : ns.length
            owned.append(NSRange(location: from, length: to - from))
        }

        // Glyph outlines, flipped so y grows downward from the baseline.
        let paths = spans.map { _ in CGMutablePath() }
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            // A fallback face for letters the lyric face lacks (kana, Hangul).
            let runFont = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            CTRunGetStringIndices(run, CFRange(location: 0, length: count), &indices)
            for glyph in 0..<count {
                guard var outline = CTFontCreatePathForGlyph(runFont, glyphs[glyph], nil) else { continue }
                // A light East Asian face thickened to meet the heavy Latin
                // one (`KaraokeType.embolden`): the outline unioned with a
                // stroke of itself, so its advance stays.
                // Thinned for a dense glyph, whose strokes would run together.
                if let bold = KaraokeType.embolden[CTFontCopyPostScriptName(runFont) as String], bold > 0 {
                    let size = CTFontGetSize(runFont)
                    let width = size * bold * KaraokeType.emboldenShare(density: KaraokeType.density(outline, size: size))
                    outline = outline.union(outline.copy(strokingWithWidth: width, lineCap: .round,
                                                         lineJoin: .round, miterLimit: 2))
                }
                let owner = owned.lastIndex { $0.location <= indices[glyph] } ?? 0
                let place = CGAffineTransform(translationX: positions[glyph].x, y: -positions[glyph].y)
                    .scaledBy(x: 1, y: -1)
                paths[owner].addPath(outline, transform: place)
            }
        }
        func offset(_ index: Int) -> CGFloat { CTLineGetOffsetForStringIndex(line, index, nil) }
        words = spans.indices.map { index in
            let range = spans[index].range
            return Word(path: paths[index], x0: offset(range.location), x1: offset(range.location + range.length),
                        start: spans[index].start, end: max(spans[index].end, spans[index].start + 0.01))
        }
        x0 = words.first?.x0 ?? 0
        x1 = words.last?.x1 ?? width
    }

    /// Words already set (`replacing`, for a voice-lit word).
    init(words: [Word], width: CGFloat, size: CGFloat, x0: CGFloat, x1: CGFloat) {
        self.words = words
        self.width = width
        self.size = size
        self.x0 = x0
        self.x1 = x1
    }

    /// How far along the line the wipe has reached at `time`: steadily
    /// through each word as it is sung, resting at its end until the next
    /// begins. Before the first word it is a size short of the line (so no
    /// edge is drawn sung), after the last a size past it.
    func wipe(at time: Double) -> CGFloat {
        guard let first = words.first else { return 0 }
        if time <= first.start { return first.x0 - size }
        var reached = first.x0
        for word in words {
            if time < word.start { return reached }
            if time < word.end {
                let share = CGFloat((time - word.start) / (word.end - word.start))
                return word.x0 + (word.x1 - word.x0) * share
            }
            reached = word.x1
        }
        return x1 + size
    }
}

/// Lines already set, by text, size, face and timing; emptied when it grows large.
final class KaraokeTextCache {
    private var texts: [Key: KaraokeText] = [:]
    static let capacity = 96

    struct Key: Hashable {
        var text: String
        var times: [Double]
        var size: CGFloat
        var face: String
    }

    func text(_ string: String, words: [LyricsFetcher.Word], start: Double, end: Double, size: CGFloat,
              font: (CGFloat) -> CTFont) -> KaraokeText {
        let face = font(size)
        let key = Key(text: string, times: [start, end] + words.flatMap { [$0.start, $0.end] }, size: size,
                      face: CTFontCopyPostScriptName(face) as String)
        if let found = texts[key] { return found }
        if texts.count >= Self.capacity { texts.removeAll() }
        let made = KaraokeText(text: string, words: words, start: start, end: end, font: face)
        texts[key] = made
        return made
    }

    /// The song's script (`KaraokeType.script`), worked out once per song
    /// (`key`, the lyrics' fingerprint).
    private var scriptMemo: (key: Int, script: KaraokeType.Script)?

    func script(_ lines: [LyricsFetcher.Line], key: Int) -> KaraokeType.Script {
        if let scriptMemo, scriptMemo.key == key { return scriptMemo.script }
        let script = KaraokeType.script(of: lines.map(\.text))
        scriptMemo = (key, script)
        return script
    }

    /// The song's row spacing (`KaraokeStackPlan`), kept for the song.
    private var plans: [Int: KaraokeStackPlan] = [:]
    /// The plan the stage last set its rows by, for overlays that keep
    /// clear of the rows (the Cheer pad's emoji lane).
    private(set) var latestPlan: KaraokeStackPlan?

    func stackPlan(_ key: Int, make: () -> KaraokeStackPlan) -> KaraokeStackPlan {
        if let found = plans[key] { latestPlan = found; return found }
        if plans.count >= 8 { plans.removeAll() }
        let made = make()
        plans[key] = made
        latestPlan = made
        return made
    }
}

// MARK: - Drawing

enum KaraokePainter {
    /// The edge around each letter, on each side, as a share of the type
    /// size (`KaraokeType.edge`).
    static var edge: CGFloat { KaraokeType.edge }

    /// `text` with its baseline starting at `origin`, scaled by `scale`,
    /// wiped up to `wipe` (in the text's own units).
    static func draw(_ text: KaraokeText, at origin: CGPoint, scale: CGFloat, opacity: Double, wipe: CGFloat,
                     colours: KaraokeColours, in context: GraphicsContext) {
        guard opacity > 0.002 else { return }
        var context = context
        context.opacity = opacity
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        let size = text.size
        let edged = Self.edge > 0
        let edge = StrokeStyle(lineWidth: size * Self.edge * 2, lineCap: .round, lineJoin: .round)
        let paths = text.words.map { Path($0.path) }
        let far: CGFloat = 1e5
        // The drop shadow, to part the letters from a busy picture. With no
        // edge it is shadow-only: no dark letter under the fill, which
        // would read as a hairline outline.
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(KaraokeType.shadowOpacity), radius: size * KaraokeType.shadowRadius,
                                    x: 0, y: size * KaraokeType.shadowDrop, options: edged ? [] : .shadowOnly))
            for path in paths {
                if edged { layer.stroke(path, with: .color(.black), style: edge) }
                layer.fill(path, with: .color(.black))
            }
        }
        func pass(_ clip: CGRect, fill: Color, edgeColour: Color, weight: CGFloat = 0) {
            var part = context
            part.clip(to: Path(clip))
            if edged { for path in paths { part.stroke(path, with: .color(edgeColour), style: edge) } }
            if weight > 0 {
                let bold = StrokeStyle(lineWidth: size * weight, lineCap: .round, lineJoin: .round)
                for path in paths { part.stroke(path, with: .color(fill), style: bold) }
            }
            for path in paths { part.fill(path, with: .color(fill)) }
        }
        pass(CGRect(x: wipe, y: -far, width: 2 * far, height: 2 * far), fill: colours.unsung, edgeColour: colours.unsungEdge)
        if wipe > text.x0 - size * 0.5 {
            pass(CGRect(x: -far, y: -far, width: wipe + far, height: 2 * far), fill: colours.sung, edgeColour: colours.sungEdge,
                 weight: KaraokeType.sungWeight)
        }
    }
}

// MARK: - The stage

/// The karaoke stage for one frame: the song's lines placed in the whole
/// layer at song time `time`.
struct KaraokeStage: View {
    let lines: [LyricsFetcher.Line]
    /// Per line, its romanisation's timed words, set under the line.
    var readings: [Int: [LyricsFetcher.Word]] = [:]
    let schedule: KaraokeSchedule
    let time: Double
    var colours = KaraokeColours.stage()
    /// How the lines are set (KaraokeLooks.swift has Neon, Band and Scroll).
    var look: KaraokeLook = .stage
    /// Scroll's colours: the layer's lyric colours, drawn as picked; nil
    /// for the Sung sweep's grey and white.
    var scrollColours: (rest: Color, sung: Color)?
    /// Band's and Scroll's rolls and Scroll's word lift become cross-fades.
    var reduceMotion = false
    /// The lyric face, heavy, at a size.
    let font: (CGFloat) -> CTFont
    /// The romanisation's face at a size.
    let readingFont: (CGFloat) -> CTFont
    /// The user's lyric size against the shipped one (1 = shipped).
    var scale: CGFloat = 1
    /// Lifts the rows clear of a title card kept at the foot.
    var footInset: CGFloat = 0
    let cache: KaraokeTextCache
    // Lyrics round 3: translations, duet colours and voice-lit words.
    /// Per line, its translation: a smaller line under the romanisation,
    /// never wiped (Stage and Neon; Band and Scroll show romaji only).
    var translations: [Int: String] = [:]
    /// The translation's face at a size (the romanisation's when nil).
    var translationFont: ((CGFloat) -> CTFont)? = nil
    /// Per line, the duet colour it is sung in (`KaraokeDuet`); lines
    /// without one keep the look's sung colour.
    var partColours: [Int: Color] = [:]
    /// The singer's live voice, lighting the word being sung.
    var voice: KaraokeVoiceLight? = nil

    /// The type size, as a share of the layer's height (`KaraokeType.Size`).
    static var typeShare: CGFloat { KaraokeType.Size.stage }
    /// A romanisation's size against its line's (`KaraokeType.Share`).
    static var readingShare: CGFloat { KaraokeType.Share.reading }
    /// Each row's margin from its side, as a share of the width.
    static let margin: CGFloat = 0.07

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            switch look {
            case .stage: draw(context, size: size)
            case .neon: drawNeon(context, size: size)
            case .band: drawBand(context, size: size)
            case .scroll: drawScroll(context, size: size)
            // The lyric layer draws Text messages' thread itself (`TextThreadView`).
            case .textMessages: break
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func typeSize(height: CGFloat, scale: CGFloat) -> CGFloat {
        max(12, (height * typeShare * scale).rounded())
    }

    /// Where each row's baseline sits in a layer of `height`, with a fixed
    /// pitch (before stack-aware spacing; `baselines(height:type:plan:footInset:)`).
    static func baselines(height: CGFloat, type: CGFloat, readings: Bool, footInset: CGFloat) -> [CGFloat] {
        let pitch = type * (readings ? 1.85 : 1.42)
        let bottom = height - height * 0.085 - (readings ? type * 0.62 : 0) - footInset
        return [bottom - pitch, bottom]
    }

    private func draw(_ context: GraphicsContext, size stage: CGSize) {
        let type = Self.typeSize(height: stage.height, scale: scale)
        let margin = stage.width * Self.margin
        let room = stage.width - 2 * margin
        // The rows part by the deepest stack any line of the song hangs
        // under itself, worked out once per song so they never jump.
        let plan = stackPlan()
        let baselines = Self.baselines(height: stage.height, type: type, plan: plan, footInset: footInset)
        for entry in schedule.entries where time >= entry.appear - 0.05
            && time <= entry.leave + KaraokeSchedule.fadeOut + 0.05 {
            let presence = KaraokeSchedule.presence(entry, at: time)
            guard presence > 0.002 else { continue }
            let line = schedule.lead(entry, in: lines)
            var text = cache.text(line.text, words: line.words, start: entry.start, end: entry.end, size: type, font: font)
            let fit = min(1, room / max(text.width, 1))
            let x = entry.row == 0 ? margin : stage.width - margin - text.width * fit
            let baseline = baselines[entry.row]
            // A duet line is sung in the duet colour, fixed as it comes in.
            var colours = self.colours
            if let part = partColours[entry.line] { colours.sung = part }
            if let lit = voiceLit(text) {
                drawVoiceGlow(lit.glow, strength: lit.strength, at: CGPoint(x: x, y: baseline), scale: fit,
                              opacity: presence, size: text.size, colour: colours.sung, in: context)
                text = lit.text
            }
            KaraokePainter.draw(text, at: CGPoint(x: x, y: baseline), scale: fit, opacity: presence,
                                wipe: text.wipe(at: time), colours: colours, in: context)
            let stack = plan.stacks[entry.line] ?? KaraokeStack(reading: false, translation: false, backing: false)
            if let (joined, words) = readingWords(entry, line: line) {
                let reading = cache.text(joined, words: words, start: entry.start, end: entry.end,
                                         size: type * Self.readingShare, font: readingFont)
                let readingFit = min(fit, room / max(reading.width, 1))
                let rx = entry.row == 0 ? x : stage.width - margin - reading.width * readingFit
                let y = baseline + type * stack.reading + subDrop(entry, order: 1, type: type)
                KaraokePainter.draw(reading, at: CGPoint(x: rx, y: y), scale: readingFit,
                                    opacity: subPresence(entry, order: 1), wipe: reading.wipe(at: time),
                                    colours: colours, in: context)
            }
            if let words = translation(entry) {
                // Set whole and never wiped: it says what the line means, not when.
                let set = translationText(words, type: type)
                let setFit = min(fit, room / max(set.width, 1))
                let tx = entry.row == 0 ? x : stage.width - margin - set.width * setFit
                let y = baseline + type * stack.translation + subDrop(entry, order: 2, type: type)
                KaraokePainter.draw(set, at: CGPoint(x: tx, y: y), scale: setFit, opacity: subPresence(entry, order: 2),
                                    wipe: set.x0 - set.size * 2, colours: colours, in: context)
            }
            if backingUnderLine(entry) {
                drawBacking(entry, lead: text, at: CGPoint(x: x, y: baseline), fit: fit, type: type,
                            below: type * stack.backing, margin: margin,
                            align: entry.row == 0 ? .leading : .trailing, opacity: presence, in: context, width: stage.width)
            }
        }
        // Backing words on their own lane above the rows (KaraokeBackingLane.swift).
        drawLane(context, stage: stage, type: type, topBaseline: baselines[0])
        // A verse's first line takes the top row, from the left margin.
        drawCountdowns(context, type: type, fill: self.colours.sung) { entry in
            KaraokeStage.badgeCentre(x: margin, baseline: baselines[entry.row], type: type)
        }
    }
}
