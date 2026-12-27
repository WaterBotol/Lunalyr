import CoreText
import SwiftUI
import simd

// What Swell, Squeeze, Heavy, Dive and Rise share: pure moving type,
// drawn as outlines on one canvas (the owner, 26 Dec 2026, of the sketches:
// "all the layouts are … incredible"). A layout says two things: how a
// line is set (`PosterLayout.plan`, worked out once a line) and where that
// goes at a moment (`draw`, every frame: moving points, never measuring).
//
// Each line is a view of its own, so a line knows its neighbours in its run:
// it draws only its own words, and works out the move between two lines from
// the same two plans as the other does.
//
// They bring their own type, as Book and Text messages do, unless the user
// has chosen a typeface of their own (`PosterOwn`); the ink is the
// lyric colour's. Entrances and word symbols are not theirs; each plays the
// action words that suit it (`PosterActs.swift`).

typealias PosterPoint = SIMD2<Double>

// MARK: - The line

/// One line as these layouts see it.
struct PosterLine: Equatable {
    struct Word: Equatable {
        /// Its place on the line.
        var id: Int
        /// As sung; `poster` is as set.
        var text: String
        var start: Double, end: Double
        /// Its romanisation, where that is shown under the lyrics and the
        /// layout sets it (`PosterSets.readings`). One reading may be for
        /// several words written together: the first of them has it.
        var reading: String? = nil
        var length: Double { max(0, end - start) }
    }
    /// Such a word is never stood on end: the apostrophe would have a row to itself. (The owner, 27 Dec 2026.)
    nonisolated static func hasApostrophe(_ text: String) -> Bool { text.contains { "'’‘ʼ＇`´".contains($0) } }
    /// Plans are kept by this: the words and their times.
    var id: Int
    var seed: Int
    /// (Given others, as an answer's are, it is about none of them.)
    var words: [Word] { didSet { star = nil; slight = [] } }
    /// Sung word by word. A line timed as one has every word at its start:
    /// it stands whole, nothing on it takes over from anything.
    var timed: Bool
    /// The song sings it more than once: a chorus is set larger.
    var loud: Bool
    /// Where in the song it is: told only to a layout that is a whole mix (`LyricComposition.welded`).
    var place: PosterPlace?
    /// The voices behind the lead, where the layout sets them (`PosterSets.answers`).
    var answers: [Answer] = []
    /// How fast the clock is that it is timed by (`LyricTempo`).
    let tempo: Double
    /// Seconds as the eye has them, by that clock: how long something must stand for the stage not to turn over more than three
    /// times a second, however fast the layout plays.
    func real(_ seconds: Double) -> Double { seconds * max(1, tempo) }
    /// A time by that clock as the singer takes it: which word a line is about, and where it is parted, goes by this.
    func sung(_ time: Double) -> Double { tempo == 1 ? time : time / tempo }
    /// The word it is about, which has a colour of its own (`LyricWordPart`): nil where it is too short to be about one of
    /// its words. And those that carry little by themselves, which stand back a step.
    var star: Int?, slight: Set<Int> = []
    func part(_ word: Int) -> LyricWordPart { star == nil ? .plain : word == star ? .star : slight.contains(word) ? .slight : .other }
    /// Some of it has a reading.
    var reads: Bool { words.contains { $0.reading != nil } }

    var start: Double { words.first?.start ?? 0 }
    var end: Double { words.map(\.end).max() ?? 0 }
    /// It is a break: its one word is three dots (`LyricRests`).
    var rest: Bool { words.count == 1 && words[0].text == LyricRests.mark }
    var rightToLeft: Bool { words.first.map { LyricScript.isRightToLeft($0.text) } == true }

    /// `reading`: the line's romanisation as words of its own (`ReadingLine.words`).
    init(runs: [StageRun], seed: Int, loud: Bool, reading: [SungCaption.Word] = [], answers groups: [BackingVocals.Group] = [], place: PosterPlace? = nil, tempo: Double = 1) {
        // (In a layout that is a whole mix a chorus is one, sung again or not.)
        let loud = loud || place?.part == .chorus
        self.seed = seed; self.loud = loud; self.place = place; self.tempo = tempo
        timed = !StagePhrases.looksLineTimed(runs)
        var words = runs.enumerated().map { Word(id: $0.offset, text: Self.poster($0.element.text), start: $0.element.start, end: max($0.element.start + 0.05, $0.element.end)) }
        for word in reading {
            // (A little early or late is still the same word: they are timed by the same tokens.)
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let i = words.lastIndex(where: { $0.start <= word.start + 0.02 }) ?? words.indices.first else { continue }
            words[i].reading = words[i].reading.map { $0 + " " + text } ?? text
        }
        answers = groups.compactMap { group in
            let sung = group.words.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            var set: [Word] = []
            for (index, word) in group.words.enumerated() where !sung[index].isEmpty {
                if index > 0, group.glue.indices.contains(index), group.glue[index], !set.isEmpty { set[set.count - 1].text += Self.poster(sung[index]); set[set.count - 1].end = max(set[set.count - 1].end, word.end) }
                else { set.append(Word(id: set.count, text: Self.poster(sung[index]), start: word.start, end: max(word.start + 0.05, word.end))) }
            }
            guard let first = set.first else { return nil }
            return Answer(id: group.id, words: set, after: words.last { $0.start <= first.start }?.id ?? -1)
        }
        self.words = words
        var hasher = Hasher()
        for word in words { hasher.combine(word.text); hasher.combine(word.start); hasher.combine(word.end); hasher.combine(word.reading) }
        for answer in answers { hasher.combine(answer.after); for word in answer.words { hasher.combine(word.text); hasher.combine(word.start); hasher.combine(word.end) } }
        hasher.combine(seed); hasher.combine(loud); hasher.combine(tempo)
        if let place { hasher.combine(place) }
        id = hasher.finalize()
        if words.count >= 3 {
            let about = TypesetLayout.star(self)
            if TypesetLayout.matters(words[about]) { star = about; slight = Set(words.filter { !TypesetLayout.matters($0) }.map(\.id)) }
        }
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    /// When the word after `index` is sung; the last one is let go a moment
    /// after it ends (`rest`).
    func next(_ index: Int, rest: Double = 0.35) -> Double {
        guard timed else { return .infinity }
        return index + 1 < words.count ? words[index + 1].start : (words.last?.end ?? 0) + rest
    }

    /// 1 at an ordinary pace, up to 3 where the words about `index` come
    /// fast: springs are made as much quicker.
    func pace(_ index: Int) -> Double {
        guard timed, words.count > 1 else { return 1 }
        let gaps = [index - 1, index].filter { words.indices.contains($0) && words.indices.contains($0 + 1) }.map { words[$0 + 1].start - words[$0].start }
        return min(3, max(1, 0.34 / max(0.08, gaps.min() ?? 0.34)))
    }

    /// A word as it is set: without the commas, stops and quotes about it,
    /// which hang off a block of type. What is said stays: ? ! & and any
    /// mark inside the word (I'm, 9:15, half-lit).
    static func poster(_ text: String) -> String {
        let kept: Set<Character> = ["?", "!", "&", "%", "$", "€", "£", "¥", "#", "+", "=", "@", "°", "？", "！", "ー", "〜", "々"]
        func stays(_ c: Character) -> Bool { c.isLetter || c.isNumber || c.isEmoji || kept.contains(c) }
        guard let first = text.firstIndex(where: { stays($0) || (($0 == "'" || $0 == "’") && text.count > 1) }), let last = text.lastIndex(where: { stays($0) || $0 == "'" || $0 == "’" }), first <= last else { return text }
        let word = String(text[first...last])
        return word.contains(where: stays) ? word : text
    }
}

private extension Character {
    var isEmoji: Bool { unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F } }
}

/// Where in a song a line is, for a layout that is another thing in each part of it.
struct PosterPlace: Hashable, Sendable {
    var part: SongPart = .verse
    /// Which line of its part it is, of how many; and how often there has been such a part before.
    var row = 0, rows = 1, visit = 0
    /// Which part of the song it is, counted from its first.
    var section = 0
    /// The part before this one and the one after, nil at either end of the song.
    var last: SongPart?, next: SongPart?
    /// The one of ours the line is in, where that is settled for the whole song at once (`Weld.deal`).
    var kind: LyricComposition? = nil
    /// Which of Dynamic's arrangements it has, settled in the same way (`DynamicLayout.deal`).
    var cue: DynamicLayout.Cue? = nil
    /// The same place with one of Dynamic's arrangements in it: how a mix takes any one of them by itself.
    func with(_ form: DynamicLayout.Form, again: Int = 0) -> PosterPlace { var place = self; place.kind = .dynamic; place.cue = DynamicLayout.Cue(form: form, again: again); return place }
    var opens: Bool { row == 0 }
    var closes: Bool { row == rows - 1 }
}

// MARK: - The room

/// Where the type goes, in points, from the stage's top left corner.
struct PosterRoom: Hashable {
    var stage: CGSize
    /// How far the picture goes on past the stage, on each side (none on a
    /// card or in a preview).
    var reach: CGSize
    /// 0.55 to 1: how much of the room the size slider gives.
    var share: Double
    /// The stage with the room at its foot that a block keeps clear of.
    var whole: CGSize
    /// The typeface the words are set in, where the user brought one (`PosterOwn`).
    var own: PosterOwn?
    /// The two typefaces of the mix the line is in, or the user's own in place of both.
    var type: MixType?
    /// All in the system's black capitals, for layouts that are one mix (`WeldedLayout.one`); not where the user has a typeface.
    var one = false

    /// What a break's dots are set in: they are small, in the middle, whatever the size of the words (`LyricRests`).
    /// (`share`: the layout's own, `PosterLayout.restShare`, so that they are about as large in every one.)
    func forRest(_ share: Double) -> PosterRoom { var room = self; room.share = share; return room }

    /// A block of type. It keeps to the stage, clear of the menu bar and the
    /// corner cards.
    var block: CGRect { centred(stage.width * 0.92 * share, stage.height * share) }
    /// The same, from side to side of the screen: for a chorus.
    var wide: CGRect { centred((stage.width + 2 * reach.width * 0.82) * share, stage.height * share) }
    /// The whole picture. The menu bar's strip lies across its top
    /// (`reach.height` * 0.6 deep), so nothing that is read belongs there.
    var screen: CGRect { CGRect(origin: .zero, size: stage).insetBy(dx: -reach.width, dy: -reach.height) }
    /// The whole screen, down to its foot: what a ground covers.
    var picture: CGRect { CGRect(origin: .zero, size: whole).insetBy(dx: -reach.width, dy: -reach.height) }
    var middle: PosterPoint { PosterPoint(stage.width / 2, stage.height / 2) }

    private func centred(_ width: Double, _ height: Double) -> CGRect {
        CGRect(x: (stage.width - width) / 2, y: (stage.height - height) / 2, width: width, height: height)
    }

    init(stage: CGSize, reach: CGSize = .zero, unit: CGFloat, foot: CGFloat = 0, own: PosterOwn? = nil, type: MixType? = nil) {
        // (A mix that names none is in the system's own, whose weight and width can be anything: `FlowType`.)
        let type = type.flatMap { $0.large.isEmpty ? nil : $0 }
        self.own = own ?? type.map { PosterOwn(name: $0.large) }
        self.type = type.map { type in own.map { MixType(large: $0.name, small: $0.name, capitals: type.capitals, spaced: type.spaced, scenes: type.scenes) } ?? type }
        // What answers from the foot has its room taken off the block's.
        self.stage = CGSize(width: stage.width, height: max(stage.height * 0.4, stage.height - foot))
        self.reach = reach
        whole = stage
        share = min(1, max(0.55, 0.55 + 0.45 * (unit / max(1, stage.height) - 0.0636) / 0.0727))
    }

    /// For what is only seen, not read, and runs on to the screen's top (Slant's rows): it is gone where the menu bar's strip
    /// begins, which would cut it off. In a context whose origin is at `origin` on the stage, one step along it being `along`
    /// there, and one across it `across`.
    func belowMenuBar(_ colour: Color, origin: PosterPoint, along: PosterPoint, across: PosterPoint) -> GraphicsContext.Shading {
        let down = PosterPoint(along.y, across.y), size = simd_length_squared(down)
        guard reach.height > 1, size > 1e-9 else { return .color(colour) }
        let gone = screen.minY + 0.62 * reach.height, whole = gone + 0.11 * screen.height
        func at(_ y: Double) -> CGPoint { let p = down * ((y - origin.y) / size); return CGPoint(x: p.x, y: p.y) }
        return .linearGradient(Gradient(colors: [colour.opacity(0), colour]), startPoint: at(gone), endPoint: at(whole))
    }
}

/// How far the picture goes on past the lyric stage on each side.
private struct LyricStageReachKey: EnvironmentKey { static let defaultValue = CGSize.zero }
/// Whether the line being drawn is one the song sings again (`PosterLine.loud`).
private struct LyricLineLoudKey: EnvironmentKey { static let defaultValue = false }
/// Where in the song the line being drawn is (`PosterPlace`).
private struct LyricLinePlaceKey: EnvironmentKey { static let defaultValue: PosterPlace? = nil }
/// How far up from the stage's foot a block of type keeps clear of the song's kept title card.
private struct LyricStageFootKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    var lyricStageReach: CGSize {
        get { self[LyricStageReachKey.self] }
        set { self[LyricStageReachKey.self] = newValue }
    }
    var lyricStageFoot: CGFloat {
        get { self[LyricStageFootKey.self] }
        set { self[LyricStageFootKey.self] = newValue }
    }
    var lyricLinePlace: PosterPlace? {
        get { self[LyricLinePlaceKey.self] }
        set { self[LyricLinePlaceKey.self] = newValue }
    }
    var lyricLineLoud: Bool {
        get { self[LyricLineLoudKey.self] }
        set { self[LyricLineLoudKey.self] = newValue }
    }
}

// MARK: - A layout

/// When a layout's lines change over.
struct PosterTiming {
    /// How far ahead of the next line's first word the move to it starts.
    var lead: Double
    /// How long the line before is still drawn from then.
    var span: Double

    func handover(_ hand: StageCarry.Hand) -> Double {
        // Not before the last word has had a moment, nor before the layer
        // looks for the next line (a second ahead of it).
        max(hand.boundary.nextOnset - lead, min(hand.boundary.lastOnset + 0.18, hand.boundary.nextOnset - 0.06), hand.laterStart - 0.95)
    }
}

@MainActor
protocol PosterLayout {
    associatedtype Plan
    static var timing: PosterTiming { get }
    /// The line set in `room`. A pure function of the two, and kept: both
    /// neighbours of a line get the very plan the line itself has.
    static func plan(_ line: PosterLine, in room: PosterRoom) -> Plan
    /// The room a break's dots get in it.
    static var restShare: Double { get }
    /// `here`'s words as they are at `stage.time`. `before` and `after` are
    /// there while their line's move to or from this one may show.
    static func draw(_ here: Plan, before: Plan?, after: Plan?, on stage: PosterStage, with pen: inout PosterPen)
    /// The ground the words are on, over `room.picture` and under every line
    /// (`PosterGround`), for a layout that has one (`paintsGround`). Its words
    /// are cut and moved by the same functions of the plans and the time.
    static func ground(_ here: Plan, before: Plan?, on ground: PosterGround, in context: inout GraphicsContext)
    /// What lies behind the translation and the title, at the ground's foot.
    static func under(_ line: Int, _ paints: PosterPaints) -> OKLab
    /// What of the romanisation, the voices behind the lead and the breaks it
    /// sets in its own way (`PosterRest.swift`).
    nonisolated static var sets: PosterSets { get }
    /// When the first word is at its place and the second has not set out: so a line that waits is set (`PosterWaits`).
    static func stands(_ plan: Plan, _ line: PosterLine) -> Double
    /// A break in the singing, from the line before it to the one after
    /// (`PosterRest`). Drawn over the ground, where the layout has one: that
    /// stays up, and is told of the break (`PosterGround.rest`).
    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen)
}

extension PosterLayout {
    static var restShare: Double { 0.11 }
    nonisolated static var sets: PosterSets { [] }
    static func stands(_ plan: Plan, _ line: PosterLine) -> Double { PosterWaits.settled(line) }
    static func rest(_ before: Plan?, _ after: Plan?, on rest: PosterRest, with pen: inout PosterPen) {}
    static func ground(_ here: Plan, before: Plan?, on ground: PosterGround, in context: inout GraphicsContext) {}
    static func under(_ line: Int, _ paints: PosterPaints) -> OKLab { paints.line(line).field }
}

/// A line shown whole at its end, in the layouts that have it a word at a
/// time. Only where it can be taken in: with quick words and a short rest it
/// was thrown on and off again (the owner, 26 Dec 2026: "a bit clunky on
/// faster moving songs"). Where there is no time for it the last word stays
/// until the next line's first one takes over, as from any word to the next.
/// And since 27 Dec 2026 only where the way on to the next line `needs` it, as
/// Dive's does ("layouts that show the full line at the end after being word
/// by word for the rest of the line need to not do that unless necessary").
enum PosterWhole {
    /// How long it has to stand, by how fast the line is sung: a moment at a
    /// slow pace, most of a second for words that come four a second.
    nonisolated static func stands(_ line: PosterLine) -> Double {
        let gaps = zip(line.words.dropFirst(), line.words).map { $0.start - $1.start }.sorted()
        guard !gaps.isEmpty else { return 0.2 }
        return 0.2 + 0.7 * min(1, max(0, (0.45 - gaps[gaps.count / 2]) / 0.20))
    }
    /// Whether it may set out at `start` and be there `move` later. `leaves`:
    /// when the next line takes over or, with none (`last`), when this one
    /// goes by itself, which nothing hurries.
    nonisolated static func fits(_ line: PosterLine, from start: Double, move: Double, leaves: Double, last: Bool = false, needed: Bool = false) -> Bool {
        needed && leaves - start - move >= (last ? min(0.45, stands(line)) : stands(line))
    }
    /// When a line's last word has been read.
    nonisolated static func read(_ line: PosterLine) -> Double {
        guard let last = line.words.last else { return line.start }
        return last.start + max(0.24, min(0.55, last.length * 0.46))
    }
}

/// A line that is on the stage before it is sung: at the end of a break, or on its way in by a seam. Its
/// first word stands where it will be sung and has only to light up. (The owner, 27 Dec 2026: "into the next line its
/// preview is wrong". It showed how the line would look at its end, went, and then the first word came in from elsewhere.)
enum PosterWaits {
    /// How strongly it is there after a break, and how long ahead.
    nonisolated static let faint = 0.42, ahead = 0.9
    /// When the first word has come to rest and the second has not set out: how the line is set until then.
    /// (A layout whose second word sets out sooner says so itself: `PosterLayout.stands`.)
    nonisolated static func settled(_ line: PosterLine) -> Double {
        // (Timed as one, all of it comes in together, and at leisure.)
        guard line.timed else { return line.start + 0.6 }
        let next = line.words.first { $0.start > line.start + 0.01 }?.start ?? .infinity
        return line.start + max(0.10, min(0.24, next - line.start - 0.24))
    }
    /// Whether it is the lead that begins. Where the voices behind it do, they come first, and the line comes in as it always has.
    nonisolated static func suits(_ line: PosterLine) -> Bool { line.answers.allSatisfy { $0.start > line.start - 0.05 } }
    /// The time by which what waits is set, and the ground under it.
    @MainActor static func time(_ layout: any PosterLayout.Type, _ line: PosterLine, in room: PosterRoom, at time: Double) -> Double {
        func stands<L: PosterLayout>(_ layout: L.Type) -> Double { L.stands(PosterPlans.plan(L.self, line, in: room), line) }
        return max(time, stands(layout))
    }
    /// From `strength` to all of it, as the voice comes in.
    nonisolated static func there(_ line: PosterLine, at time: Double, from strength: Double) -> Double { strength + (1 - strength) * Easing.smoothstep((time - line.start + 0.11) / 0.14) }
}

/// Everything a frame is drawn from.
struct PosterStage {
    var time: Double
    var line: PosterLine
    var before: PosterLine?, after: PosterLine?
    /// When the stage turns from the line before to this one, and from this
    /// one to the next; nil where it does not, and the line comes on and
    /// leaves by itself.
    var comes: Double?, goes: Double?
    var exitStart: Double
    var room: PosterRoom
    var reduceMotion: Bool
    /// Each sung word on a tile (Cutout · Highlight chosen as the entrance).
    var tiles = false
    /// The words an action is moving, by their place on the line.
    var acts: [Int: PosterAct] = [:]
    /// The song's paints where the layout's ground is there; nil where the
    /// words are over the wallpaper, in the lyric colour.
    var paints: PosterPaints? = nil
    /// A break follows that the layout draws (`PosterLayout.rest`): the line
    /// does not fade out but is there until that takes over, at `exitStart`.
    var rests = false
    /// It comes out of a break that the layout drew, which had it waiting there.
    var fromRest = false
    /// It is there before it is sung (`PosterWaits`), this strongly.
    var waits: Double? = nil
    /// All of it is seen, without the camera a layout has close to its words.
    var seenWhole = false
    /// How its dots move where it is a break (`RestDance`).
    var dance: RestDance?
    /// How loud the song is just now, 0 to 1, where it is listened to (`liveEnergy`).
    var energy = 0.0

    /// 0 to 1 as a spring of `hz` and damping `z` takes it from `start`.
    /// Under Reduce Motion everything steps; the stage dissolves between.
    func spring(from start: Double, _ hz: Double, _ z: Double = 1) -> Double {
        let t = time - start
        if reduceMotion { return t >= 0 ? 1 : 0 }
        return z < 0.999 ? StageCurve.settle(t, 2 * .pi * hz, damping: z) : StageCurve.spring(t, 2 * .pi * hz)
    }
    func ease(from start: Double, over span: Double) -> Double {
        reduceMotion ? (time >= start ? 1 : 0) : Easing.smoothstep((time - start) / max(0.001, span))
    }
    /// 0 to 1: this line coming on, by the hand-over or on its own ahead of
    /// its first word; and 0 to 1: it leaving, to the next line or for good.
    func come(_ hz: Double, _ z: Double = 1, lead: Double) -> Double { spring(from: comes ?? line.start - min(lead, 0.12), hz, z) }
    func go(_ hz: Double, _ z: Double = 1) -> Double { spring(from: goes ?? exitStart, hz, z) }
    /// What a line leaving with nothing after it is drawn at.
    var fades: Double { goes != nil ? 1 : rests ? (time < exitStart ? 1 : 0) : 1 - ease(from: exitStart, over: WallpaperMotion.lineExit) }
}

/// Plans worked out, for every stage there is: a line's own view and its
/// neighbours' ask for the same one.
@MainActor
enum PosterPlans {
    /// (With its place in the song: a mix may give the same words another arrangement.)
    private struct Key: Hashable { let layout: ObjectIdentifier, line: Int, place: PosterPlace?, room: PosterRoom }
    private static var known: [Key: (plan: Any, used: Int)] = [:]
    private static var uses = 0
    static private(set) var builds = 0
    /// (It was emptied when it was full: what was in use had to be set again too, all of it in one frame. Two screens have a
    /// room each, and a song that gives way to the next is still there.)
    static let most = 96

    static func plan<L: PosterLayout>(_ layout: L.Type, _ line: PosterLine, in room: PosterRoom) -> L.Plan {
        let room = line.rest ? room.forRest(L.restShare) : room, key = Key(layout: ObjectIdentifier(layout), line: line.id, place: line.place, room: room)
        uses += 1
        if let found = known[key], let plan = found.plan as? L.Plan { known[key]!.used = uses; return plan }
        // (Those not looked at for the longest go, a few at a time.)
        if known.count >= most { for old in known.sorted(by: { $0.value.used < $1.value.used }).prefix(most / 8) { known[old.key] = nil } }
        let plan = PosterFace.with(room) { L.plan(line, in: room) }
        known[key] = (plan, uses); builds += 1
        return plan
    }
    /// Sets the line, if it is not yet: true where that had to be done.
    static func ready(_ layout: any PosterLayout.Type, _ line: PosterLine, in room: PosterRoom) -> Bool {
        func set<L: PosterLayout>(_ layout: L.Type) -> Bool { if has(layout, line, in: room) { return false }; _ = plan(layout, line, in: room); return true }
        return set(layout)
    }
    /// Whether the line is set already, so that showing it costs no more than drawing it.
    static func has<L: PosterLayout>(_ layout: L.Type, _ line: PosterLine, in room: PosterRoom) -> Bool { known[Key(layout: ObjectIdentifier(layout), line: line.id, place: line.place, room: line.rest ? room.forRest(L.restShare) : room)] != nil }
}

struct PosterStageView<L: PosterLayout>: View {
    let stage: PosterStage
    @Environment(\.lyricInk) private var ink
    @Environment(\.displayScale) private var scale

    var body: some View {
        let here = PosterPlans.plan(L.self, stage.line, in: stage.room)
        let before = stage.before.map { PosterPlans.plan(L.self, $0, in: stage.room) }
        let after = stage.after.map { PosterPlans.plan(L.self, $0, in: stage.room) }
        let reach = stage.room.reach, set = stage.waits == nil ? stage.time : max(stage.time, L.stands(here, stage.line))
        // Flat: letters this large are read without a shadow under each, and
        // one blurred over the whole stage would cost as much as the type.
        Canvas { context, _ in
            context.translateBy(x: reach.width, y: reach.height)
            var pen = PosterPen(context: context, ink: ink, line: stage.line, time: stage.time, scale: scale, tiles: stage.tiles, still: stage.reduceMotion, acts: stage.acts, waits: set > stage.time ? set : nil, dance: stage.line.rest ? stage.dance : nil), stage = stage
            stage.time = set
            L.draw(here, before: before, after: after, on: stage, with: &pen)
        }
        .opacity(stage.waits.map { PosterWaits.there(stage.line, at: stage.time, from: $0) } ?? 1)
        .padding(.horizontal, -reach.width).padding(.vertical, -reach.height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

extension LyricComposition {
    /// Painted on a ground of its own, over the whole wallpaper (`PosterGround`).
    /// Only Pour, whose words are filled by it. (The owner, 26 Dec 2026: "the
    /// layouts that replace the background can they uh not do that ... i get
    /// pour might need it". Shear and Register had one until then.)
    var paintsGround: Bool { self == .pour }
    /// `mixed`: in a mix whose layouts all paint (the owner, 27 Dec 2026: "since some of the layouts work
    /// well replacing the background i thought it a good idea to like group those in a mix").
    func paintsGround(mixed: Bool) -> Bool { paintsGround || (mixed && canPaint) }
    /// Its breaks are drawn on its ground, which stays up through them. The others' are over the wallpaper.
    var restsOnGround: Bool { self == .pour || self == .register }

    /// Drawn as one block of moving type (`PosterLayout`).
    var isPoster: Bool { posterTiming != nil }

    var posterTiming: PosterTiming? {
        switch self {
        case .swell: return PosterTiming(lead: 0.42, span: 0.9)
        case .squeeze: return PosterTiming(lead: 0.34, span: 0.8)
        case .heavy: return PosterTiming(lead: 0.42, span: 0.8)
        case .dive: return PosterTiming(lead: 0.52, span: 1.0)
        case .rise: return PosterTiming(lead: 0.50, span: 1.0)
        case .corner: return PosterTiming(lead: 0.42, span: 0.9)
        case .strobe: return PosterTiming(lead: 0.42, span: 0.9)
        case .crossword: return PosterTiming(lead: 0.45, span: 0.9)
        case .finePrint: return PosterTiming(lead: 0.40, span: 0.8)
        // (The next line's first shadow lies at the feet of the last word in time.)
        case .shadow: return PosterTiming(lead: 0.90, span: 1.3)
        case .bothWays: return PosterTiming(lead: 0.42, span: 0.9)
        case .shear: return PosterTiming(lead: 0.36, span: 0.8)
        case .pour: return PosterTiming(lead: 0.52, span: 1.1)
        case .spill: return PosterTiming(lead: 0.30, span: 1.1)
        case .register: return PosterTiming(lead: 0.40, span: 0.8)
        case .slant: return PosterTiming(lead: 0.40, span: 0.8)
        case .typeset: return PosterTiming(lead: 0.42, span: 0.9)
        case .elbowRoom: return PosterTiming(lead: 0.42, span: 0.9)
        case .freshPaint: return PosterTiming(lead: 0.50, span: 1.0)
        case .everyLine: return PosterTiming(lead: 0.48, span: 1.0)
        // (The old page is gone before the next word: `DynamicMotion`. On the path it goes out of sight with the view.)
        case .dynamic: return PosterTiming(lead: 0.50, span: 2.3)
        default: return nil
        }
    }
}

extension StageLyricView {
    /// One of the six, for this line (`StageLyricView.layout`).
    func posterBody(runs: [StageRun], shown: [StageRun]) -> AnyView {
        guard !runs.isEmpty, let timing = composition.posterTiming else { return AnyView(EmptyView()) }
        let line = PosterLine(runs: runs, seed: seed, loud: loud, reading: reading, answers: answers, place: composition.welds ? songPlace : nil, tempo: tempo)
        let into = carry?.incoming.flatMap { hand in hand.line.map { (timing.handover(hand), $0) } }
        let out = carry?.outgoing.flatMap { hand in hand.line.map { (timing.handover(hand), $0) } }
        // Reduce Motion: as things stand once the newest word is there.
        let still = shown.last.map { newest in max(newest.start + 0.01, line.timed ? 0 : time) } ?? line.start - 1
        var stage = PosterStage(time: reduceMotion ? min(time, still) : time, line: line,
                                before: into?.1, after: out?.1, comes: into?.0, goes: out?.0, exitStart: exitStart,
                                room: PosterRoom(stage: stageSize, reach: reach, unit: unit, foot: max(foot, cardFoot), own: settings.posterOwn, type: mixType), reduceMotion: reduceMotion,
                                tiles: settings.arrival(in: composition).highlightsSungWords, acts: posterActs(runs, exit: out?.0 ?? exitStart),
                                paints: (composition.paintsGround(mixed: mixPaints) || ground == .layer && Weld.based(composition)) && ground != .none ? paints : nil, rests: rests, fromRest: fromPosterRest, waits: composition == .typeset || composition == .dynamic && waits == PosterWaits.faint || !PosterWaits.suits(line) ? nil : waits)
        stage.dance = line.rest ? .of(composition, seed: seed) : nil; stage.energy = energy
        // The stage's own time stands under Reduce Motion, so the line's end is told here.
        let there = reduceMotion && line.timed ? 1 - Easing.smoothstep((time - exitStart) / WallpaperMotion.lineExit) : 1
        guard composition.paintsGround(mixed: mixPaints), ground == .own else { return AnyView(posterWords(stage).opacity(there)) }
        // By itself: the ground is up before the line and after it.
        let own = PosterGround(time: time, line: line, before: into?.1, turns: into?.0 ?? line.start - 2, comes: into?.0, goes: out?.0, exitStart: exitStart, here: 1, leaving: false, room: stage.room, reduceMotion: reduceMotion, paints: paints)
        return AnyView(ZStack { PosterGroundLayer(composition: composition, ground: own); posterWords(stage).opacity(there) })
    }

    private func posterWords(_ stage: PosterStage) -> AnyView {
        func view<L: PosterLayout>(_ layout: L.Type) -> AnyView { AnyView(PosterStageView<L>(stage: stage)) }
        return composition.posterLayout.map { view($0) } ?? AnyView(EmptyView())
    }
}

// MARK: - Type

/// Words as outlines, in ems from the baseline at the first letter, y down.
struct PosterType {
    struct Letter {
        /// The letter it is of, in the text as set.
        var text: String
        var x: Double, advance: Double
        /// Closed, the curves cut into short straight pieces, from the letter's own pen.
        var outline: [[PosterPoint]]
        /// Not an outline (an emoji): drawn as text in this box.
        var picture: CGRect? = nil
    }
    var letters: [Letter]
    var advance: Double
    /// The height of a flat letter: a capital's, or a whole character's in
    /// a script without capitals.
    var cap: Double
    var xHeight: Double
    /// The ink, all letters together.
    var box: CGRect

    /// The same, `share` as wide.
    /// Larger or smaller, from its baseline's start.
    func scaled(_ share: Double) -> PosterType {
        var type = self
        for i in type.letters.indices {
            type.letters[i].x *= share; type.letters[i].advance *= share
            type.letters[i].picture = type.letters[i].picture.map { CGRect(x: $0.minX * share, y: $0.minY * share, width: $0.width * share, height: $0.height * share) }
            for c in type.letters[i].outline.indices { for k in type.letters[i].outline[c].indices { type.letters[i].outline[c][k] *= share } }
        }
        type.advance *= share; type.cap *= share; type.xHeight *= share
        type.box = CGRect(x: box.minX * share, y: box.minY * share, width: box.width * share, height: box.height * share)
        return type
    }

    func pressed(_ share: Double) -> PosterType {
        guard share != 1 else { return self }
        var type = self
        for i in type.letters.indices {
            type.letters[i].x *= share; type.letters[i].advance *= share
            for c in type.letters[i].outline.indices { for k in type.letters[i].outline[c].indices { type.letters[i].outline[c][k].x *= share } }
        }
        type.advance *= share
        type.box = CGRect(x: box.minX * share, y: box.minY, width: box.width * share, height: box.height)
        return type
    }

    static func inked(_ letters: [Letter]) -> CGRect {
        var low = PosterPoint(repeating: .infinity), high = PosterPoint(repeating: -.infinity)
        for letter in letters {
            for contour in letter.outline { for point in contour { let p = PosterPoint(point.x + letter.x, point.y); low = simd_min(low, p); high = simd_max(high, p) } }
            if let box = letter.picture { low = simd_min(low, PosterPoint(box.minX + letter.x, box.minY)); high = simd_max(high, PosterPoint(box.maxX + letter.x, box.maxY)) }
        }
        return low.x <= high.x ? CGRect(x: low.x, y: low.y, width: max(0.01, high.x - low.x), height: max(0.01, high.y - low.y)) : CGRect(x: 0, y: -0.7, width: 0.3, height: 0.7)
    }

    /// `text` in `face` (made at 1000 points); what the face has not comes
    /// from the system's, heavy. `curve`: straight pieces to a curve; `edge`:
    /// pieces to an em of straight line, for a layout that bends them.
    @MainActor
    static func set(_ text: String, _ face: CTFont, tracking: Double = 0, curve: Int = 9, edge: Double = 0) -> PosterType {
        let text = PosterFace.spelled(text, face)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .init(kCTFontAttributeName as String): PosterFace.covering(text, face), .init(kCTKernAttributeName as String): tracking * 1000]))
        let units = Array(text.utf16)
        var letters: [Letter] = [], written = false
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            let count = CTRunGetGlyphCount(run), picture = CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &places)
            CTRunGetAdvances(run, CFRange(), &advances); CTRunGetStringIndices(run, CFRange(), &indices)
            for i in 0..<count {
                let from = indices[i], to = indices.filter { $0 > from }.min() ?? CTRunGetStringRange(run).location + CTRunGetStringRange(run).length
                var letter = Letter(text: String(decoding: units[from..<max(from, min(units.count, to))], as: UTF16.self),
                                    x: Double(places[i].x) / 1000, advance: Double(advances[i].width) / 1000, outline: [])
                if picture { letter.picture = CGRect(x: 0, y: -0.8, width: letter.advance, height: letter.advance) }
                else if let path = CTFontCreatePathForGlyph(font, glyphs[i], nil) { letter.outline = outline(path, curve: curve, edge: edge) }
                if LyricRuns.writtenWithoutSpaces(letter.text) || LyricScript.keepsSyllables(letter.text) { written = true }
                letters.append(letter)
            }
        }
        let box = inked(letters)
        return PosterType(letters: letters, advance: CTLineGetTypographicBounds(line, nil, nil, nil) / 1000 - tracking,
                          cap: written ? max(0.5, -box.minY) : PosterFace.height(of: "H", face, told: CTFontGetCapHeight(face)), xHeight: PosterFace.height(of: "x", face, told: CTFontGetXHeight(face)), box: box)
    }

    static func outline(_ path: CGPath, curve n: Int, edge: Double) -> [[PosterPoint]] {
        var all: [[PosterPoint]] = [], open: [PosterPoint] = []
        func at(_ p: CGPoint) -> PosterPoint { PosterPoint(p.x / 1000, -p.y / 1000) }
        path.applyWithBlock { element in
            let q = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: if open.count > 2 { all.append(open) }; open = [at(q[0])]
            case .addLineToPoint:
                guard let a = open.last else { return }
                let b = at(q[0]), pieces = max(1, Int(simd_length(b - a) * edge))
                for i in 1...pieces { open.append(a + (b - a) * (Double(i) / Double(pieces))) }
            case .addQuadCurveToPoint:
                guard let a = open.last else { return }
                let c = at(q[0]), b = at(q[1])
                for i in 1...n { let t = Double(i) / Double(n), s = 1 - t; open.append(a * (s * s) + c * (2 * s * t) + b * (t * t)) }
            case .addCurveToPoint:
                guard let a = open.last else { return }
                let c = at(q[0]), d = at(q[1]), b = at(q[2])
                for i in 1...n { let t = Double(i) / Double(n), s = 1 - t; let near = a * (s * s * s) + c * (3 * s * s * t), far = d * (3 * s * t * t) + b * (t * t * t); open.append(near + far) }
            default: break
            }
        }
        if open.count > 2 { all.append(open) }
        return all
    }
}

/// The typeface the user chose, an installed one or one of Google's, for the
/// layouts of moving type, which otherwise bring their own: its heaviest cut.
/// (The owner, 26 Dec 2026: "allow custom installed fonts to work on the layouts".)
struct PosterOwn: Hashable {
    var name: String
    /// For a typeface whose weight can be anything: the most it has.
    var weight: Double?

    @MainActor private static var made: [PosterOwn: CTFont] = [:]
    @MainActor private static var known: [String: PosterOwn] = [:]
    @MainActor var face: CTFont {
        if let face = Self.made[self] { return face }
        var face = CTFontCreateWithName(name as CFString, 1000, nil)
        if let weight { face = CTFontCreateCopyWithAttributes(face, 1000, nil, CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: [NSNumber(value: 0x77676874): NSNumber(value: weight)]] as CFDictionary)) }
        Self.made[self] = face
        return face
    }

    /// The heaviest upright cut of the family `name` is of.
    @MainActor static func heaviest(like name: String) -> PosterOwn {
        if let own = known[name] { return own }
        var best = name
        if let font = NSFont(name: name, size: 12), let family = font.familyName {
            // (Name, style, weight from 0 to 15, traits.)
            let cuts = (NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []).compactMap { cut -> (name: String, weight: Int, traits: NSFontTraitMask)? in
                guard cut.count > 3, let name = cut[0] as? String, let weight = cut[2] as? Int, let traits = cut[3] as? NSNumber else { return nil }
                return (name, weight, NSFontTraitMask(rawValue: traits.uintValue))
            }.filter { !$0.traits.contains(.italicFontMask) }
            let usual = cuts.filter { !$0.traits.contains(.condensedFontMask) && !$0.traits.contains(.expandedFontMask) && !$0.traits.contains(.narrowFontMask) }
            if let heavy = (usual.isEmpty ? cuts : usual).max(by: { $0.weight < $1.weight }) { best = heavy.name }
        }
        let axes = CTFontCopyVariationAxes(CTFontCreateWithName(best as CFString, 1000, nil)) as? [[CFString: Any]] ?? []
        let most = axes.first { ($0[kCTFontVariationAxisIdentifierKey] as? NSNumber)?.intValue == 0x77676874 }.flatMap { ($0[kCTFontVariationAxisMaximumValueKey] as? NSNumber)?.doubleValue }
        let own = PosterOwn(name: best, weight: most)
        known[name] = own
        return own
    }
}

/// The faces, at 1000 points.
@MainActor
enum PosterFace {
    private static var known: [String: CTFont] = [:]

    // MARK: The user's own

    /// The user's typeface, while a plan is made that is to be set in it.
    private(set) static var own: CTFont?
    static func with<T>(_ own: PosterOwn?, one: Bool = false, _ work: () -> T) -> T {
        let before = self.own, was = self.one
        self.own = own?.face; self.one = one
        defer { self.own = before; self.one = was }
        return work()
    }
    static func with<T>(_ room: PosterRoom, _ work: () -> T) -> T { with(room.own, one: room.one, work) }
    /// Every layout in the system's black capitals (`PosterRoom.one`).
    private(set) static var one = false
    /// For a layout that is set in small letters by itself.
    static func cased(_ text: String) -> String { one ? text.uppercased() : text.lowercased() }
    static func has(_ face: CTFont, _ text: String) -> Bool {
        var units = Array(text.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(face, &units, &glyphs, units.count)
    }
    /// The user's typeface leans, as handwriting does.
    static var leans: Bool { own.map { abs(CTFontGetSlantAngle($0)) > 4 || CTFontGetSymbolicTraits($0).contains(.traitItalic) } ?? false }
    static func isOwn(_ face: CTFont) -> Bool { own.map { CTFontCopyPostScriptName($0) as String == CTFontCopyPostScriptName(face) as String } ?? false }

    /// `text` as the user's typeface can spell it: in capitals where it has no small letters.
    static func spelled(_ text: String, _ face: CTFont) -> String {
        guard isOwn(face) else { return text }
        let letters = String(text.unicodeScalars.filter(CharacterSet.letters.contains)), large = text.uppercased()
        if !letters.isEmpty, !has(face, letters), large.count == text.count, has(face, letters.uppercased()) { return large }
        return text
    }
    /// How tall a flat letter is. The user's typeface is measured: many a free one says nothing true of itself.
    static func height(of letter: String, _ face: CTFont, told: CGFloat) -> Double {
        let told = Double(told) / 1000
        guard isOwn(face) else { return told }
        var units = Array(letter.utf16), glyphs = [CGGlyph](repeating: 0, count: 1)
        guard CTFontGetGlyphsForCharacters(face, &units, &glyphs, 1), let path = CTFontCreatePathForGlyph(face, glyphs[0], nil) else { return max(0.3, told) }
        return max(0.2, Double(path.boundingBoxOfPath.maxY) / 1000)
    }

    /// How far to press the user's typeface from side to side for it to be about as wide as
    /// SF Pro is at `width`: never drawn out, nor to less than half. 1 with none.
    static func press(to width: Double) -> Double {
        guard let own else { return 1 }
        let name = "\(CTFontCopyPostScriptName(own)) \(width)"
        if let share = shares[name] { return share }
        func wide(_ face: CTFont) -> Double { let type = PosterType.set("HAMBURGEFONTS", face); return type.advance / max(0.2, type.cap) }
        let share = min(1, max(0.5, wide(flowing(weight: 1000, width: width)) / max(0.1, wide(own))))
        shares[name] = share
        return share
    }
    private static var shares: [String: Double] = [:]

    /// The user's typeface at each of `weights`, where it can have any; none otherwise.
    static func lighter(_ own: CTFont, _ weights: [Double]) -> [CTFont] {
        let axes = CTFontCopyVariationAxes(own) as? [[CFString: Any]] ?? []
        guard let axis = axes.first(where: { ($0[kCTFontVariationAxisIdentifierKey] as? NSNumber)?.intValue == 0x77676874 }),
              let low = (axis[kCTFontVariationAxisMinimumValueKey] as? NSNumber)?.doubleValue, let high = (axis[kCTFontVariationAxisMaximumValueKey] as? NSNumber)?.doubleValue else { return [] }
        return weights.map { weight in
            let variation: [NSNumber: NSNumber] = [NSNumber(value: 0x77676874): NSNumber(value: min(high, max(low, weight)))]
            return CTFontCreateCopyWithAttributes(own, 1000, nil, CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: variation] as CFDictionary))
        }
    }

    // MARK: The layouts' own

    /// A layout's own face, or the user's: SF Pro at a weight and a width.
    static func display(weight: Double, width: Double) -> CTFont { own ?? flowing(weight: weight, width: width) }

    /// A face by its PostScript name (the user's, where they brought one); the system's black where a Mac has not got it.
    static func named(_ name: String) -> CTFont {
        if let own { return own }
        if one {
            // As black and as wide as the typeface it stands for.
            let heavy = name.contains("Heavy") || name.contains("Black") || name.contains("Extra"), key = "one \(name)"
            if let face = known[key] { return face }
            let face = flowing(weight: heavy ? 1000 : 760, width: name.contains("Condensed") ? 78 : 104)
            known[key] = face
            return face
        }
        if let face = known[name] { return face }
        let found = CTFontCreateWithName(name as CFString, 1000, nil)
        let face = CTFontCopyPostScriptName(found) as String == name ? found : flowing(weight: 900, width: 80)
        known[name] = face
        return face
    }

    /// The small typeface of a mix (`MixType`), whatever the large one is.
    static func beside(_ name: String) -> CTFont {
        if let face = known[name] { return face }
        let found = CTFontCreateWithName(name as CFString, 1000, nil), face = CTFontCopyPostScriptName(found) as String == name ? found : CTFontCreateWithName("Georgia-Italic" as CFString, 1000, nil)
        known[name] = face
        return face
    }

    /// SF Pro at any weight (1 to 1000) and width (30 to 150).
    static func flowing(weight: Double, width: Double) -> CTFont {
        let axes: [NSNumber: NSNumber] = [0x77676874: NSNumber(value: weight), 0x77647468: NSNumber(value: width), 0x6F70737A: 28]
        let base = CTFontCopyFontDescriptor(NSFont.systemFont(ofSize: 1000) as CTFont)
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(base, [kCTFontVariationAttribute: axes] as CFDictionary), 1000, nil)
    }

    /// `face`, or for a word it has no letters for, the heaviest the system
    /// has for that script: the first it falls back on is a text weight,
    /// and a line of posters in it looks unfinished.
    static func covering(_ text: String, _ face: CTFont) -> CTFont {
        var units = Array(text.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
        if CTFontGetGlyphsForCharacters(face, &units, &glyphs, units.count) { return face }
        // (A mark the user's typeface has not is put in from another; its letters stay.)
        if isOwn(face) { let letters = String(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)); if !letters.isEmpty, has(face, letters) { return face } }
        return CTFontCreateForString(NSFont.systemFont(ofSize: 1000, weight: .black) as CTFont, text as CFString, CFRange(location: 0, length: units.count))
    }
}

/// A word in SF Pro whose weight and width may be anything at any moment:
/// the outlines of its letters at a grid of them, blended. In the user's own
/// typeface (`PosterOwn`) too: that one is pressed and drawn out from side to
/// side by as much as SF Pro is, and has whatever weights it brings.
@MainActor
struct FlowType {
    static let weights: [Double] = [100, 250, 400, 550, 700, 850, 1000], widths: [Double] = [30, 45, 60, 80, 100, 125, 150]
    private struct Cut { var outline: [[PosterPoint]], advance: Double }
    /// Each letter is cut once, whatever word it is in.
    private static var cuts: [Character: [Cut]] = [:]
    private static var ownCuts: [String: [Character: [Cut]]] = [:]
    private static let faces: [CTFont] = weights.flatMap { weight in widths.map { PosterFace.flowing(weight: weight, width: $0) } }
    /// How wide SF Pro's letters are at each width, against its width of 100.
    private static let spans: [Double] = {
        let wide = widths.indices.map { PosterType.set("HAMBURGEFONTS", faces[widths.count * 5 + $0]).advance }
        return wide.map { $0 / wide[4] }
    }()

    /// How far a line's letters go up from their foot and down from it, in capitals' heights: 1 and 0 for capitals, more for a
    /// script whose letters stand taller or hang lower. (The tail of a Q, a comma and a round letter's hair's breadth are not counted.)
    @MainActor static func extent(_ types: [FlowType]) -> (rise: Double, drop: Double) {
        let set = types.map { $0.at(weight: 900, width: 100) }
        let rise = set.map { -$0.box.minY / $0.cap }.max() ?? 1, drop = set.map { $0.box.maxY / $0.cap }.max() ?? 0
        return (rise > 1.06 ? rise : 1, drop > 0.24 ? drop : 0)
    }

    let text: String
    /// A capital's height and a small letter's, in ems.
    private(set) var cap = Double(CTFontGetCapHeight(faces[0]) / 1000), xHeight = Double(CTFontGetXHeight(faces[0]) / 1000)
    private var letters: [(text: String, kerns: [Double], cuts: [Cut])] = []
    /// Letters SF Pro has not: one cut, only stretched.
    private(set) var plain: PosterType?
    private var inks: [Double] = []

    init(_ written: String, tracking: Double = 0) {
        let text = PosterFace.own.map { PosterFace.spelled(written, $0) } ?? written
        self.text = text
        var units = Array(text.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
        if let own = PosterFace.own {
            // A script SF Pro has not stays whole, and so does a word that has a letter the typeface has not, or a ligature.
            // A mark it has not (many a free one has no apostrophe) is SF Pro's, as tall as the typeface has it.
            let whole = PosterType.set(text, own, tracking: tracking), characters = Array(text)
            guard !LyricScript.isRightToLeft(text), PosterFace.isOwn(PosterFace.covering(text, own)),
                  CTFontGetGlyphsForCharacters(Self.faces[24], &units, &glyphs, units.count), whole.letters.count == characters.count else { plain = whole; return }
            cap = whole.cap; xHeight = whole.xHeight
            let has = characters.map { PosterFace.has(own, String($0)) }
            for (index, character) in characters.enumerated() {
                let cuts = has[index] ? Self.cut(character, own) : Self.cut(character).map { cut in
                    let size = cap / Double(CTFontGetCapHeight(Self.faces[0]) / 1000)
                    return Cut(outline: cut.outline.map { $0.map { $0 * size } }, advance: cut.advance * size)
                }
                let next = index + 1 < characters.count && has[index] && has[index + 1] ? whole.letters[index + 1].x - whole.letters[index].x - cuts[Self.widths.count * 6 + 4].advance - tracking : 0
                letters.append((String(character), Self.spans.map { next * $0 + tracking }, cuts))
            }
            inks = Self.weights.indices.flatMap { w in Self.widths.indices.map { d in ink(Self.weights[w], Self.widths[d]) } }
            return
        }
        guard !LyricScript.isRightToLeft(text), CTFontGetGlyphsForCharacters(Self.faces[24], &units, &glyphs, units.count) else {
            plain = PosterType.set(text, Self.faces[Self.widths.count * 6 + 4], tracking: tracking)
            return
        }
        // Kerning and tracking, as the face has them at each width: a pair like TA closes up far less when narrow.
        let sets = Self.widths.indices.map { PosterType.set(text, Self.faces[Self.widths.count * 4 + $0], tracking: tracking).letters }
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            let cuts = Self.cut(character)
            let kerns = sets.enumerated().map { column, set in
                set.count == characters.count && index + 1 < characters.count ? set[index + 1].x - set[index].x - cuts[Self.widths.count * 4 + column].advance : tracking
            }
            letters.append((String(character), kerns, cuts))
        }
        inks = Self.weights.indices.flatMap { w in Self.widths.indices.map { d in ink(Self.weights[w], Self.widths[d]) } }
    }

    private static func cut(_ character: Character) -> [Cut] {
        if let known = cuts[character] { return known }
        let made = faces.map { face -> Cut in
            let type = PosterType.set(String(character), face, curve: 8)
            return Cut(outline: type.letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) } } }, advance: type.advance)
        }
        cuts[character] = made
        return made
    }

    /// The same of the user's typeface: every width of it is the one it has,
    /// pressed or drawn out. Where its weight can be anything, so can this.
    private static func cut(_ character: Character, _ own: CTFont) -> [Cut] {
        let name = "\(CTFontCopyPostScriptName(own))", heavy = PosterType.set(String(character), own, curve: 8)
        if let known = ownCuts[name]?[character] { return known }
        let light = PosterFace.lighter(own, weights).map { PosterType.set(String(character), $0, curve: 8) }
        let made = weights.indices.flatMap { w -> [Cut] in
            // (Only cuts of the same points can be blended.)
            let type = light.indices.contains(w) && light[w].letters.map({ $0.outline.map(\.count) }) == heavy.letters.map({ $0.outline.map(\.count) }) ? light[w] : heavy
            let outline = type.letters.flatMap { letter in letter.outline.map { $0.map { $0 + PosterPoint(letter.x, 0) } } }
            return spans.map { span in Cut(outline: outline.map { $0.map { PosterPoint($0.x * span, $0.y) } }, advance: type.advance * span) }
        }
        ownCuts[name, default: [:]][character] = made
        return made
    }

    private static func place(_ value: Double, on axis: [Double]) -> (Int, Double) {
        let value = min(axis[axis.count - 1], max(axis[0], value)), i = min(axis.count - 2, max(0, axis.lastIndex { $0 <= value } ?? 0))
        return (i, (value - axis[i]) / (axis[i + 1] - axis[i]))
    }

    private func ink(_ weight: Double, _ width: Double) -> Double { let type = at(weight: weight, width: width); return type.box.width / type.cap }

    /// How wide its ink is for a capital 1 tall.
    func wide(weight: Double, width: Double) -> Double {
        if let plain { return plain.box.width / plain.cap }
        let (i, u) = Self.place(weight, on: Self.weights), (j, v) = Self.place(width, on: Self.widths), n = Self.widths.count
        let light = inks[i * n + j] * (1 - v) + inks[i * n + j + 1] * v, heavy = inks[(i + 1) * n + j] * (1 - v) + inks[(i + 1) * n + j + 1] * v
        return light * (1 - u) + heavy * u
    }

    /// The width at which it is `ratio` times as wide as tall, as near as the face goes.
    func width(for ratio: Double, weight: Double) -> Double {
        var low = 30.0, high = 150.0
        for _ in 0..<14 { let middle = (low + high) / 2; if wide(weight: weight, width: middle) < ratio { low = middle } else { high = middle } }
        return (low + high) / 2
    }

    func at(weight: Double, width: Double) -> PosterType {
        if let plain { return plain }
        let (i, u) = Self.place(weight, on: Self.weights), (j, v) = Self.place(width, on: Self.widths), n = Self.widths.count
        let a = i * n + j, wa = (1 - u) * (1 - v), wb = (1 - u) * v, wc = u * (1 - v), wd = u * v
        var out: [PosterType.Letter] = [], x = 0.0
        out.reserveCapacity(letters.count)
        for letter in letters {
            let p = letter.cuts[a], q = letter.cuts[a + 1], r = letter.cuts[a + n], s = letter.cuts[a + n + 1]
            let advance = p.advance * wa + q.advance * wb + r.advance * wc + s.advance * wd
            var outline = p.outline
            for c in outline.indices where q.outline.indices.contains(c) && r.outline.indices.contains(c) && s.outline.indices.contains(c)
                && q.outline[c].count == outline[c].count && r.outline[c].count == outline[c].count && s.outline[c].count == outline[c].count {
                outline[c].withUnsafeMutableBufferPointer { to in
                    q.outline[c].withUnsafeBufferPointer { q in r.outline[c].withUnsafeBufferPointer { r in s.outline[c].withUnsafeBufferPointer { s in
                        for k in to.indices { let light = to[k] * wa + q[k] * wb, heavy = r[k] * wc + s[k] * wd; to[k] = light + heavy }
                    } } }
                }
            }
            out.append(.init(text: letter.text, x: x, advance: advance, outline: outline))
            x += advance + letter.kerns[j] * (1 - v) + letter.kerns[j + 1] * v
        }
        return PosterType(letters: out, advance: x, cap: cap, xHeight: xHeight, box: PosterType.inked(out))
    }
}

// MARK: - The pen

/// Puts words down in the lyric colour. `map` takes a point of the word's
/// type (ems, from its baseline) to the stage (points).
struct PosterPen {
    var context: GraphicsContext
    var ink: LyricInk
    let line: PosterLine
    let time: Double
    let scale: CGFloat
    /// Each sung word on a tile (Cutout · Highlight chosen as the entrance).
    var tiles = false
    /// Reduce Motion: the time stands at the newest word's onset, and that word is all there.
    var still = false
    /// The words an action is moving.
    var acts: [Int: PosterAct] = [:]
    /// The line is there before it is sung (`PosterWaits`), which says itself how strongly: its first word is drawn whole.
    /// The time by which it is set.
    var waits: Double? = nil
    /// The time by which what is there is told, where that is not its place: `time`, but for a line that waits.
    var sees: Double { max(time, waits ?? time) }
    /// Everything is worked out and nothing filled, for timing it.
    var dry = false
    /// How the dots of a break move (`RestDance`), where that is what the line is.
    var dance: RestDance?
    /// Emoji turn with the word they are in.
    var turnsPictures = false

    /// What a word is drawn in.
    struct Coat { var sample: LyricInkSample, waiting: Double, sung: Double }

    /// `waiting`: how strongly a word still to be sung is there. `steps`: how
    /// far one that has been sung may step back where all are of one colour
    /// (less in a layout that has it fainter already).
    func coat(_ word: PosterLine.Word, waiting: Double = 0.34, steps: Double = 1) -> Coat {
        let there: Double = still ? (time >= word.start ? 1 : 0) : Easing.smoothstep((time - word.start + 0.05) / 0.10), waiting = waits != nil && word.start < line.start + 0.01 ? 1 : waiting
        // The one being sung stands out, also where they are all of one colour.
        let odd = word.id % 2 == 1, back: Double
        if !line.timed { back = odd ? 0.8 : 0 } else if word.id + 1 < line.words.count, there >= 1 {
            let next = line.words[word.id + 1].start
            back = still ? (time >= next ? 1 : 0) : Easing.smoothstep((time - next + 0.04) / 0.20)
        } else { back = (1 - there) * 0.5 }
        let sample = ink.sample(slot: line.words.count > 1 ? Double(word.id) / Double(line.words.count - 1) : 0.5, seed: UInt64(abs(line.seed &+ word.id)), back: back * steps, odd: odd, part: line.part(word.id))
        return Coat(sample: sample, waiting: waiting + (1 - waiting) * there, sung: still ? there : min(1, max(0, (time - word.start) / max(0.12, word.length))))
    }

    /// The outline of `type` where `map` puts it.
    func path(_ type: PosterType, _ map: (PosterPoint) -> PosterPoint) -> Path {
        var path = Path()
        for letter in type.letters {
            let from = PosterPoint(letter.x, 0)
            for contour in letter.outline {
                path.addLines(contour.map { let p = map($0 + from); return CGPoint(x: p.x, y: p.y) })
                path.closeSubpath()
            }
        }
        return path
    }

    /// A word: its tile, if it wears one, then its letters, the sung colour
    /// crossing them as it is sung.
    /// (`em`, `foot`: see `acted`.)
    mutating func word(_ type: PosterType, _ word: PosterLine.Word, opacity: Double = 1, waiting: Double = 0.34, em: Double = 1, foot: Double = 0, _ map: (PosterPoint) -> PosterPoint) {
        guard opacity > 0.004 else { return }
        let coat = coat(word, waiting: waiting)
        let on: Double = !tiles ? 0 : still ? (time >= word.start ? 1 : 0) : Easing.smoothstep((time - word.start + 0.05) / 0.12)
        if on > 0 { fill(tile(type, map), .color(ink.tileColour), opacity * on) }
        if let acted = acted(type, word, em: em, foot: foot, map) {
            let shade = shading(coat, type, map)
            fill(acted.path, shade, opacity * coat.waiting)
            for letter in acted.loose { fill(letter.path, shade, opacity * coat.waiting * letter.opacity) }
            return
        }
        let path = path(type, map)
        if on > 0.5 { fill(path, .color(ink.tileText), opacity) } else { fill(path, shading(coat, type, map), opacity * coat.waiting) }
        pictures(type, opacity * coat.waiting, map)
    }

    /// The letters that are pictures: emoji.
    private func pictures(_ type: PosterType, _ opacity: Double, _ map: (PosterPoint) -> PosterPoint) {
        for letter in type.letters {
            guard let box = letter.picture else { continue }
            let low = map(PosterPoint(letter.x + box.minX, box.minY)), high = map(PosterPoint(letter.x + box.maxX, box.maxY)), size = simd_length(high - low) / 2.squareRoot()
            var copy = context
            copy.opacity = context.opacity * opacity
            var at = CGPoint(x: (low.x + high.x) / 2, y: (low.y + high.y) / 2)
            if turnsPictures {
                let along = map(PosterPoint(letter.x + box.maxX, box.minY)) - low
                copy.translateBy(x: at.x, y: at.y); copy.rotate(by: .radians(atan2(along.y, along.x))); at = .zero
            }
            copy.draw(Text(letter.text).font(.system(size: max(1, size * 0.9))), at: at)
        }
    }

    /// The word's colour, or while it is being swept, both with the edge
    /// between them where the voice is.
    func shading(_ coat: Coat, _ type: PosterType, _ map: (PosterPoint) -> PosterPoint) -> GraphicsContext.Shading {
        guard coat.sample.sweeps else { return .color(coat.sample.rest) }
        if coat.sung <= 0 { return .color(coat.sample.rest) }
        if coat.sung >= 1 { return .color(coat.sample.sung) }
        let box = type.box, middle = box.midY, right = line.rightToLeft
        let from = map(PosterPoint(right ? box.maxX : box.minX, middle)), to = map(PosterPoint(right ? box.minX : box.maxX, middle)), at = -0.06 + 1.12 * coat.sung
        return .linearGradient(Gradient(stops: [.init(color: coat.sample.sung, location: max(0, at - 0.06)), .init(color: coat.sample.rest, location: min(1, at + 0.06))]),
                               startPoint: CGPoint(x: from.x, y: from.y), endPoint: CGPoint(x: to.x, y: to.y))
    }

    func tile(_ type: PosterType, _ map: (PosterPoint) -> PosterPoint) -> Path {
        let box = type.box.insetBy(dx: -0.07, dy: -0.07), corners = [PosterPoint(box.minX, box.minY), PosterPoint(box.maxX, box.minY), PosterPoint(box.maxX, box.maxY), PosterPoint(box.minX, box.maxY)]
        var path = Path()
        path.addLines(corners.map { let p = map($0); return CGPoint(x: p.x, y: p.y) })
        path.closeSubpath()
        return path
    }

    /// Words on a ground: in the paint they are given.
    mutating func painted(_ type: PosterType, _ colour: OKLab, opacity: Double = 1, _ map: (PosterPoint) -> PosterPoint) {
        guard opacity > 0.004 else { return }
        fill(path(type, map), .color(colour.colour), opacity)
        pictures(type, opacity, map)
    }

    /// How far a break's row is moved as one (`RestDance.whole`).
    var rests: Double {
        guard let dance, !still, let word = line.words.first else { return 0 }
        return dance.whole(at: time, from: word.start, to: word.start + word.length)
    }
    /// What is to be filled for an outline: itself, but for a break's three dots, each as it is now.
    func moving(_ path: Path) -> [(path: Path, there: Double)] {
        guard let dance, !still, let word = line.words.first else { return [(path, 1)] }
        return RestDance.row(path, dance, at: time, from: word.start, to: word.start + word.length) ?? [(path, 1)]
    }

    /// The same, in a context of the layout's own.
    func fill(_ path: Path, _ shading: GraphicsContext.Shading, in context: GraphicsContext) {
        guard !dry else { return }
        for one in moving(path) where one.there > 0.004 {
            var own = context
            if one.there < 0.996 { own.opacity *= one.there }
            own.fill(one.path, with: shading)
        }
    }

    mutating func fill(_ path: Path, _ shading: GraphicsContext.Shading, _ opacity: Double = 1) {
        guard opacity > 0.004, !dry else { return }
        if dance != nil {
            let was = context.opacity
            for dot in moving(path) where dot.there > 0.004 { context.opacity = was * min(1, opacity) * dot.there; context.fill(dot.path, with: shading) }
            context.opacity = was
            return
        }
        if opacity > 0.996 { context.fill(path, with: shading); return }
        let was = context.opacity
        context.opacity = was * min(1, opacity)
        context.fill(path, with: shading)
        context.opacity = was
    }
}

// MARK: - Setting

enum PosterRows {
    /// `sizes` broken into `count` rows in order, as even as they go:
    /// ranges of indices.
    /// `ends`: what it costs a row to end with each of them, against a row that is as long again as it should be.
    static func share(_ sizes: [Double], _ count: Int, ends: [Double] = []) -> [Range<Int>] {
        let rows = max(1, min(count, sizes.count)), whole = sizes.reduce(0, +) / Double(rows)
        guard !sizes.isEmpty else { return [] }
        // best[k][i]: the least uneven way to set the first i in k rows.
        var best = [[Double]](repeating: [Double](repeating: .infinity, count: sizes.count + 1), count: rows + 1), cut = [[Int]](repeating: [Int](repeating: 0, count: sizes.count + 1), count: rows + 1)
        best[0][0] = 0
        for k in 1...rows {
            for i in k...sizes.count {
                var sum = 0.0
                for j in stride(from: i - 1, through: k - 1, by: -1) {
                    sum += sizes[j]
                    let cost = best[k - 1][j] + (sum - whole) * (sum - whole) + (i < sizes.count && ends.indices.contains(i - 1) ? ends[i - 1] * whole * whole : 0)
                    if cost < best[k][i] { best[k][i] = cost; cut[k][i] = j }
                }
            }
        }
        var ranges: [Range<Int>] = [], end = sizes.count
        for k in stride(from: rows, to: 0, by: -1) { ranges.insert(cut[k][end]..<end, at: 0); end = cut[k][end] }
        return ranges
    }
    /// The same for the words of a line that are sung a few at a time: a row ends where the singer breathes, if it can, and not
    /// with a word that belongs to the next one ("the", "a").
    static func phrases(_ line: PosterLine, _ sizes: [Double], _ count: Int) -> [Range<Int>] {
        share(sizes, count, ends: line.words.indices.map { i in
            guard i + 1 < line.words.count else { return 0 }
            let breath = line.timed ? min(0.4, max(0, line.sung(line.words[i + 1].start - line.words[i].end))) : 0
            return (line.slight.contains(line.words[i].id) ? 0.8 : 0) - 0.5 * breath
        })
    }
    /// The same, and none of them gone again within `least` seconds: one that would be takes a word of the next, or all of it.
    static func phrases(_ line: PosterLine, _ sizes: [Double], _ count: Int, least: Double) -> [Range<Int>] {
        guard line.timed else { return line.words.isEmpty ? [] : [0..<line.words.count] }
        var rows = phrases(line, sizes, count), r = 0
        while r + 1 < rows.count {
            while r + 1 < rows.count, line.words[rows[r + 1].lowerBound].start - line.words[rows[r].lowerBound].start < line.real(least) {
                let to = rows[r].upperBound + 1
                rows[r] = rows[r].lowerBound..<to
                if to >= rows[r + 1].upperBound { rows.remove(at: r + 1) } else { rows[r + 1] = to..<rows[r + 1].upperBound }
            }
            r += 1
        }
        return rows
    }
}
