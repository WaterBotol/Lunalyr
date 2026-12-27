import SwiftUI

private struct LyricReduceMotionOverride: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    /// Offscreen rendering supplies the system preference explicitly.
    var lyricReduceMotion: Bool {
        get { self[LyricReduceMotionOverride.self] ?? accessibilityReduceMotion }
        set { self[LyricReduceMotionOverride.self] = newValue }
    }
}

enum WordArrival: String, CaseIterable, Identifiable {
    /// The smooth ones first, then those with an idea of their own
    /// (`LetterEntrance`), in the order the menu lists them. Some kept the
    /// names they were first stored under: `satinRibbon` is Ribbon,
    /// `splitInk` Split, `cutoutFold` Fold and `cutoutSlide` Deal.
    case automatic, fade, lift, pop, glide,
         domino, drop, orbit, unfold, satinRibbon, splitInk, slots, magnet, elastic, cutoutFold, cutoutSlide, ripple,
         cutoutHighlight, mix
    static let smooth: [Self] = [.fade, .lift, .pop, .glide]
    static let lively: [Self] = [.domino, .drop, .orbit, .unfold, .satinRibbon, .splitInk, .slots, .magnet, .elastic, .cutoutFold,
                                 .cutoutSlide, .ripple]
    static var mixChoices: [Self] { allCases.filter { $0 != .automatic && $0 != .mix } }
    var id: String { rawValue }

    /// Entrances taken out of the menu, and the entrance each now plays as.
    /// Every place an entrance comes back from storage reads it through
    /// `saved(_:)`, so retiring one never drops a saved Look or a setting.
    static let retired: [String: WordArrival] = [:]

    /// An entrance read back from saved data: settings, the custom mix, a
    /// Look, or a style kept per surface or monitor (those are copied back
    /// into the settings keys, so they read through here too). A retired
    /// entrance comes back as the one that replaced it; nil for a value
    /// this version doesn't know.
    static func saved(_ raw: String, retired: [String: WordArrival] = retired) -> WordArrival? {
        retired[raw] ?? WordArrival(rawValue: raw)
    }

    /// A stored value as it should be kept now: a retired entrance's
    /// replacement; anything else unchanged (an unknown value is left for
    /// the version that knows it).
    static func savedRaw(_ raw: String, retired: [String: WordArrival] = retired) -> String {
        retired[raw]?.rawValue ?? raw
    }

    /// A stored custom mix as it should be kept now: retired entrances
    /// replaced, then repeats dropped, in stored order. A mix with both an
    /// entrance and the one it replaced keeps one of them.
    static func savedMix(_ raw: [String], retired: [String: WordArrival] = retired) -> [String] {
        var seen = Set<String>()
        var mix: [String] = []
        for value in raw {
            let kept = savedRaw(value, retired: retired)
            if seen.insert(kept).inserted { mix.append(kept) }
        }
        return mix
    }

    var title: String {
        switch self {
        case .automatic: return "Match the style"
        case .fade: return "Soft focus"
        case .lift: return "Float up"
        case .pop: return "Pop"
        case .orbit: return "Orbit"
        case .glide: return "Glide"
        case .unfold: return "Unfold"
        case .cutoutFold: return "Fold"
        case .cutoutSlide: return "Deal"
        case .domino: return "Domino"
        case .drop: return "Drop"
        case .slots: return "Slots"
        case .magnet: return "Magnet"
        case .elastic: return "Elastic"
        case .ripple: return "Ripple"
        case .cutoutHighlight: return "Cutout · Highlight"
        case .satinRibbon: return "Ribbon"
        case .splitInk: return "Split"
        case .mix: return "Mixed entrances"
        }
    }
    var isCutout: Bool { self == .cutoutFold || self == .cutoutSlide }
    /// "Cutout · Highlight": words enter as the layout has them enter, and
    /// each gets a cutout tile from its onset until the line ends
    /// (`LyricHighlightTiming`). This works whether the words are already
    /// visible or enter as they are sung.
    var highlightsSungWords: Bool { self == .cutoutHighlight }
    /// The word's letters make it one by one.
    var movesLetters: Bool { self == .lift || self == .glide || Self.lively.contains(self) }
    /// What a word that enters in one piece does instead (a word on a tile,
    /// in an action or in a joined script, a line timed as one).
    var inOnePiece: WordArrival {
        switch self {
        case .domino: return .unfold
        case .drop, .slots, .ripple: return .lift
        case .magnet, .elastic: return .pop
        case .satinRibbon, .splitInk: return .glide
        default: return self
        }
    }
    var requiresReveal: Bool { isCutout || inOnePiece != self }

    /// The entrance a word makes: "Cutout · Highlight" keeps the layout's
    /// own (what Match the style picks); every other entrance is its own.
    func motion(in composition: LyricComposition) -> WordArrival {
        highlightsSungWords ? WordArrival.automatic.resolved(for: composition) : self
    }

    func resolved(for composition: LyricComposition) -> WordArrival {
        guard self == .automatic else { return self }
        switch composition {
        case .scattered: return .pop
        case .spoken: return .glide
        case .cutout: return .cutoutFold
        case .hinge, .torque, .road, .carousel, .swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow,
             .bothWays, .shear, .pour, .spill, .register, .slant, .typeset, .elbowRoom, .freshPaint, .everyLine, .dynamic: return .fade
        case .textMessages: return .lift
        case .book: return .fade
        }
    }
}

/// How a lyric line is composed on the screen.
///
/// The Lyric Speaker does not set every line the same way. It re-composes
/// around the words themselves, and so does each of these in its own way.
///
/// Scattered has its karaoke fill and emphasis in `ScatteredLyricText`; the
/// rolling layouts use `SpokenTypographyView`, and those with the whole stage
/// `StageLyricView`. The renderers share timestamp-derived word entrances and
/// preview state.
enum LyricComposition: String, CaseIterable, Identifiable {
    case scattered, spoken, cutout, hinge, torque, road, carousel, textMessages, book
    // One block of moving type each (`PosterLayout`).
    case swell, squeeze, heavy, dive, rise, corner, strobe, crossword, finePrint, shadow
    case bothWays, shear, pour, spill, register, slant
    /// Only in a mix (`LyricMix`): in no menu, and in no Custom Mix.
    case typeset
    /// A whole mix each (`welded`).
    case elbowRoom, freshPaint, everyLine, dynamic
    static let mixOnly: Set<LyricComposition> = [.typeset, .elbowRoom, .freshPaint, .everyLine, .dynamic]
    /// One layout that is another in each part of a song, and goes from one to the next by itself: it is told where in the
    /// song a line is (`PosterPlace`). (The owner, 27 Dec 2026, of mixes: "its meant to behave as a singular layout in terms
    /// of performance and how it draws but its supposed to look like several different ones joined together".)
    static let welded: Set<LyricComposition> = [.elbowRoom, .freshPaint, .everyLine, .dynamic]

    /// Layouts still being built: known by name, and offered nowhere.
    static let unfinished: Set<LyricComposition> = []
    static let allCases: [LyricComposition] = [.scattered, .spoken, .cutout, .hinge, .torque, .road, .carousel, .swell, .squeeze, .heavy,
                                               .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow,
                                               .bothWays, .shear, .pour, .spill, .register, .slant, .textMessages, .book].filter { !unfinished.contains($0) }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scattered: return "Scattered"
        case .spoken: return "Spoken"
        case .cutout: return "Cutout"
        case .hinge: return "Hinge"
        case .torque: return "Torque"
        case .road: return "Road"
        case .carousel: return "Carousel"
        case .textMessages: return "Text messages"
        case .book: return "Book"
        case .swell: return "Swell"
        case .squeeze: return "Squeeze"
        case .heavy: return "Heavy"
        case .dive: return "Dive"
        case .rise: return "Rise"
        case .corner: return "Corner"
        case .strobe: return "Strobe"
        case .crossword: return "Crossword"
        case .finePrint: return "Fine Print"
        case .shadow: return "Shadow"
        case .bothWays: return "Both Ways"
        case .shear: return "Shear"
        case .pour: return "Pour"
        case .spill: return "Spill"
        case .register: return "Register"
        case .slant: return "Slant"
        case .typeset: return "Typeset"
        case .elbowRoom: return "Elbow Room"
        case .freshPaint: return "Fresh Paint"
        case .everyLine: return "Every Line"
        case .dynamic: return "Dynamic"
        }
    }

    var detail: String {
        switch self {
        case .scattered: return "Words of every size along the line."
        case .spoken: return "Each sung word takes focus; recent words settle around it."
        case .cutout: return "Uneven type and album-colour labels, built word by word."
        case .hinge: return "Phrases on the faces of a wheel, rolling round to each one as it’s sung."
        case .torque: return "Words wrung into place with a thick edge, stacking upwards."
        case .road: return "Each word rushes up the road and lands big; earlier words slide back towards the horizon."
        case .carousel: return "The song written round a slowly climbing drum, thrown on to each word as it’s sung."
        case .textMessages: return "A chat thread: each line a bubble that grows as it is sung, backing vocals reply."
        case .book: return "A close-up of a book page: each line set in the prose, highlighted as it is sung."
        case .swell: return "One block of type: the word being sung takes the room, and the others give it up."
        case .squeeze: return "The whole line across the screen, each word opening like an accordion as it’s sung."
        case .heavy: return "A tower of heavy words, each driven in under the load as it’s sung."
        case .dive: return "A camera flying close over huge words, then through a letter into the next line."
        case .rise: return "A page of type seen from above, each word standing up out of it as solid blocks."
        case .corner: return "A room made only of type: words slide over the floor and fold up the walls, round the corner."
        case .strobe: return "Each word swings in and leaves itself behind at every flash."
        case .crossword: return "Each new word swings in on a letter of one already there, until the whole figure stands."
        case .finePrint: return "Big words made of the whole line set tiny, the small letters going bold where each passes."
        case .shadow: return "Each word’s shadow is the next word: it gets up, and throws the one after."
        case .bothWays: return "Solid letters cut to read two ways: they turn a quarter, and the word is the next one."
        case .shear: return "Words cut into bands that slide past one another and agree only on the one being sung."
        case .pour: return "The line is there from the start, and paint runs down over each word as it is sung."
        case .spill: return "Each word knocks the last one down into a heap of letters."
        case .register: return "Each word printed three times over in three inks, which slide into one."
        case .slant: return "The line runs uphill across the screen, and faint rows of it slide past on either side."
        case .typeset: return "Pages of two typefaces, one word the largest, and a camera that goes from each to the next."
        case .elbowRoom: return "Swell, Squeeze, Dive and Rise as one: letters that grow, stretch and come at you."
        case .freshPaint: return "Shear, Register, Pour and Both Ways as one: letters cut, inked and painted."
        case .everyLine: return "A new layout for every line, sixteen of them: calm in a verse, loud in a chorus."
        case .dynamic: return "A new arrangement for every line, sixty of them, picked by the part of the song it is in."
        }
    }

    /// A layout read back from saved data: settings, a Look, a remembered
    /// style, a lyric card or the backing-vocal choice. A cut layout comes
    /// back as its heir (`RetiredLayouts`): the layouts cut in 2.2 as their
    /// nearest ("Editorial" and "Constellation + Editorial" as Scattered,
    /// whose second typeface Font variety's Editorial brings back,
    /// "Broadside" as Hinge), Cascade and Fable as Spoken, Constellation and
    /// Echo as Scattered, Portal as Carousel and Mosaic as Cutout.
    static func saved(_ raw: String) -> LyricComposition? {
        RetiredLayouts.heir(of: raw) ?? LyricComposition(rawValue: raw)
    }
    var arrivalOnly: Bool { self == .spoken || self == .cutout }

    /// A rolling layout's words, as a share of the stage's base size (before
    /// the size slider). Cutout's cards set short words in a narrow column,
    /// so at Spoken's 0.75 they read small on a 14" display; it has its own,
    /// larger share (27 Nov 2026, owner's pick D2).
    var rollingSizeShare: CGFloat { self == .cutout ? 0.95 : 0.75 }

    /// A remembered "automatic" choice takes precedence over a global layout.
    /// While the layout is Custom Mix with its rotation on, a remembered
    /// layout taken out of the mix (count 0) is passed over for the
    /// rotation's pick; the memory itself is kept.
    @MainActor
    static func selected(settings: Settings, remembered: String?, mood: TrackMood, seed: Int,
                         track: String? = nil, rotation: LyricLayoutRotation? = nil) -> Self {
        let rotation = rotation ?? .shared
        if let remembered {
            guard let layout = saved(remembered) else { return matching(mood, seed: seed) }
            if settings.lyricComposition == nil, rotation.isEnabled, rotation.count(for: layout) == 0 {
                if let track { return rotation.layout(for: track, mood: mood) }
                return matching(mood, seed: seed)
            }
            return layout
        }
        return settings.resolvedComposition(for: mood, seed: seed, track: track)
    }

    /// Which composition suits a track, when the choice is left automatic.
    ///
    /// Deliberately coarse: the composition changes the *reading* of a line,
    /// so switching on something as jittery as per-line word count would be
    /// restless. Energy and how played-by-hand the music is are stable for a
    /// whole track, which is the right granularity for this.
    static func matching(_ mood: TrackMood, seed: Int) -> LyricComposition {
        // Sparse organic music suits Spoken, a word at a time (it took Echo
        // until that was cut, 26 Dec 2026); everything else is scattered.
        if mood.energy < 0.38 && mood.organic > 0.62 { return .spoken }
        return .scattered
    }
}

// MARK: - Assembled line

/// One lyric line, arranged by its composition.
///
/// The wallpaper and the settings preview both render through this, so a
/// preview cannot quietly drift from what actually appears on screen.
@MainActor
struct LyricLineView: View {
    let words: [LyricsFetcher.Word]
    let time: TimeInterval
    let stageSize: CGSize
    var baseSize: CGFloat = 44
    var mood: TrackMood = .neutral
    var composition: LyricComposition = .scattered
    var seed: Int = 0
    var accent: Color = Color(hue: 0.16, saturation: 0.55, brightness: 0.64)
    var energy: Double = 0
    var readings: [TimedWordKey: String] = [:]
    var wordTimed = true
    var lineEnd: Double?
    var phraseSweep = 0.0
    /// When the line begins to leave; its words then exit one by one.
    var exitStart: Double = .infinity
    /// When the line's first word could first be previewed.
    var previewSince: Double = -.infinity
    /// Per word: continues the previous word's run (see `LyricRuns`).
    var glue: [Bool] = []
    /// Line-timed preview: draw only the first word, at this opacity.
    var firstRunOnly: Double?
    /// See `ScatteredLyricText.heldFirstRun` and `hidesFirstRun`.
    var heldFirstRun = false
    var hidesFirstRun = false
    /// Rolling stages: room kept at the foot, the onset after the window,
    /// and each word's place in the song (its colour).
    var bottomInset: CGFloat = 0
    var rollingHeightInTypeSizes: CGFloat = 7.2
    var following: Double?
    var ordinals: [TimedWordKey: Int] = [:]
    var rollingLineEnds: [TimedWordKey: Double] = [:]
    /// Rolling stages: the tokens each glued run is made of.
    var parts: [TimedWordKey: [LyricsFetcher.Word]] = [:]
    /// Bracketed words are lifted out as backing vocals. Credits and the
    /// song's title are not sung, so their brackets ("Song (Remix)",
    /// "(feat. …)") stay in the line.
    var liftsBackingVocals = true
    /// Word symbols and action words for these words (`WordAccentPlan`),
    /// planned by the caller once for the whole line. Empty draws none:
    /// backing vocals, credits and the title wear none.
    var accents: WordAccentPlan = .none
    /// The line's place in its run (`StageCarry`): carrying stage layouts
    /// hand over to the next line through it. Nil draws the line on its own.
    var carry: StageCarry? = nil
    /// For a layout of moving type that sets them itself (`PosterSets`).
    var reading: [SungCaption.Word] = []
    var rests = false
    @StateObject private var bookPage = RenderMemo<Phrase, BookPage>()
    @SurfaceStyle private var style
    @Environment(\.lyricGround) private var lyricGround
    @Environment(\.lyricMixPaints) private var mixPaints

    /// The words Book sets, and how they run together.
    private struct Phrase: Equatable {
        let words: [LyricsFetcher.Word]
        let glue: [Bool]
    }

    var body: some View {
        // Bracketed backing vocals are lifted out and drawn apart, under the
        // lead (see BackingVocals). Only word-timed lines are split.
        // Text messages lifts backing vocals into replies of its own.
        let split = composition != .textMessages
            && Self.liftsBacking(wordTimed: wordTimed, firstRunOnly: firstRunOnly, allowed: liftsBackingVocals,
                                 settingOn: style.backingVocals)
            ? BackingVocals.split(words, glue: glue) : nil
        Group {
            if let split, !split.backing.isEmpty, !split.main.isEmpty, composition.posterSets.contains(.answers) {
                // The layout answers in its own way.
                lineBody(words: split.main, glue: split.mainGlue, answers: split.backing)
            } else if let split, !split.backing.isEmpty {
                let answer = BackingVocalLayer(groups: split.backing, time: time, baseSize: baseSize, width: stageSize.width * 0.8,
                                               font: { style.settings.lyricFont(size: $0, hero: false, mood: mood) },
                                               alone: split.main.isEmpty, lineExit: exitStart, exitSpan: LyricPhraseTiming.exitSpan(for: composition))
                if composition.arrivalOnly {
                    // (The layer has them answer from the foot, with what else is there.)
                    lineBody(words: split.main, glue: split.mainGlue)
                } else if composition.fillsStage {
                    // The lead has the whole stage: they answer from its foot.
                    ZStack(alignment: split.main.isEmpty ? .center : .bottom) {
                        lineBody(words: split.main, glue: split.mainGlue, foot: composition.isPoster ? baseSize * 0.9 + stageSize.height * 0.035 : 0)
                            .frame(width: stageSize.width, height: stageSize.height)
                        answer.padding(.bottom, split.main.isEmpty ? 0 : stageSize.height * 0.035 + (composition.isPoster || composition.paintsGround(mixed: mixPaints) && lyricGround == .layer ? bottomInset : 0))
                    }
                } else {
                    VStack(spacing: baseSize * 0.16) {
                        if !split.main.isEmpty { lineBody(words: split.main, glue: split.mainGlue) }
                        answer
                    }
                }
            } else {
                lineBody(words: words, glue: glue)
            }
        }
        .environment(\.lyricWordAccents, accents)
        .environment(\.lyricLineExit, exitStart)
    }

    /// A line's reading by the words it is of, for a layout that sets it beside them.
    static func beside(_ reading: [SungCaption.Word], _ words: [LyricsFetcher.Word]) -> [TimedWordKey: String] {
        var result: [TimedWordKey: String] = [:]
        for word in reading {
            guard let own = words.last(where: { $0.start <= word.start + 0.02 && LyricRuns.isVisible($0.text) }) ?? words.first else { continue }
            result[own.presentationID] = result[own.presentationID].map { $0 + " " + word.text } ?? word.text
        }
        return result
    }

    /// Whether a line's bracketed words are drawn apart as backing vocals:
    /// only word-timed lines, not a first-run preview, with the setting on.
    static func liftsBacking(wordTimed: Bool, firstRunOnly: Double?, allowed: Bool,
                             settingOn: Bool = BackingVocals.isOn) -> Bool {
        allowed && wordTimed && firstRunOnly == nil && settingOn
    }

    @ViewBuilder
    private func lineBody(words: [LyricsFetcher.Word], glue: [Bool], foot: CGFloat = 0, answers: [BackingVocals.Group] = []) -> some View {
        ZStack {
            if composition == .textMessages {
                // One line on its own (a preview, a lyric card): its bubble
                // and any backing replies, as the thread draws them.
                TextThreadView(messages: TextThread.messages(line: 0, words: words, glue: glue, wordTimed: wordTimed,
                                                             liftsBacking: liftsBackingVocals && style.backingVocals,
                                                             accents: accents, readings: readings),
                               time: time, stageSize: stageSize, baseSize: baseSize, mood: mood, typing: false)
            } else if composition == .book {
                // One line on its own (a preview, a lyric card): the line on
                // its page, highlighted as it is sung.
                let framing = BookCamera.Framing.automatic(stage: stageSize)
                let page = bookPage.value(for: Phrase(words: words, glue: glue)) {
                    let line = LyricsFetcher.Line(start: words.first?.start ?? 0, end: words.last?.end ?? 0,
                                                  text: words.map(\.text).joined(separator: " "), words: words,
                                                  isInstrumental: false, wordTimed: wordTimed)
                    // As the wallpaper would show it: in prose close up, on its own as a paragraph.
                    return BookPage.compose([line], glue: [0: glue], seed: seed, prose: framing == .closeUp)
                }
                BookPageView(page: page, time: time, stageSize: stageSize, framing: framing)
            } else if composition.fillsStage {
                StageLyricView(words: words, glue: glue, time: time, stageSize: stageSize, baseSize: baseSize, mood: mood,
                               composition: composition, seed: seed, exitStart: exitStart, firstRunOnly: firstRunOnly,
                               readings: readings, carry: carry, foot: foot, reading: composition.posterSets.contains(.readings) ? reading : [], answers: answers, rests: rests, energy: energy, settings: style.settings)
            } else if composition.arrivalOnly {
                SpokenTypographyView(words: words, time: time, baseSize: baseSize, mood: mood,
                                     composition: composition, seed: seed, accent: accent, energy: energy, readings: readings,
                                     stageHeight: stageSize.height, stageHeightInTypeSizes: rollingHeightInTypeSizes, bottomInset: bottomInset, following: following,
                                     ordinals: ordinals, parts: parts, lineEnd: lineEnd, lineEnds: rollingLineEnds, answers: answers)
            } else {
              let beside = readings.isEmpty ? Self.beside(reading, words) : readings
              ScatteredLyricText(
                words: words,
                stageWidth: stageSize.width,
                time: time,
                baseSize: baseSize,
                style: .forLine(seed),
                mood: mood,
                composition: composition,
                seed: seed,
                energy: energy,
                readings: beside,
                wordTimed: wordTimed,
                lineEnd: lineEnd,
                phraseSweep: phraseSweep,
                exitStart: exitStart,
                previewSince: previewSince,
                glue: glue,
                firstRunOnly: firstRunOnly,
                heldFirstRun: heldFirstRun,
                hidesFirstRun: hidesFirstRun
              )
              .overlay {
                  if !answers.isEmpty {
                      ScatteredAnswers(groups: answers, lead: words.map(\.start), time: time, exitStart: exitStart, baseSize: baseSize, stageSize: stageSize, mood: mood, seed: seed)
                  }
              }
            }
        }
    }
}

// MARK: - A new layout for every song

/// With the layout on Custom Mix, each new song takes the next layout in
/// a rotation you set up: which layouts take part, and how many songs in a
/// row each one gets (0 leaves it out). A song keeps its layout for as long
/// as the app runs, so replaying it looks the same. "Change layout every
/// song" off brings back the older choice by energy alone.
@MainActor
final class LyricLayoutRotation: ObservableObject {
    static let shared = LyricLayoutRotation()
    static let enabledKey = "custom.rotateLayouts"
    static let countsKey = "custom.rotateLayoutCounts"
    private static let cursorKey = "custom.rotateLayoutsCursor"
    static let maximumCount = 5

    /// The order songs step through: contrasting looks sit next to each other.
    static let order: [LyricComposition] = [
        .cutout, .hinge, .spoken, .torque, .scattered,
        .road, .carousel, .textMessages, .book,
        .swell, .heavy, .dive, .squeeze, .rise, .corner, .strobe, .crossword, .shadow, .finePrint,
        .bothWays, .spill, .pour, .shear, .register, .slant,
    ].filter { !LyricComposition.unfinished.contains($0) }

    private let defaults: UserDefaults
    private var assigned: [String: LyricComposition] = [:]
    private var cursor: Int

    /// Songs in a row per layout; a layout missing here gets 1.
    @Published private(set) var counts: [LyricComposition: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cursor = defaults.integer(forKey: Self.cursorKey)
        let saved = defaults.dictionary(forKey: Self.countsKey) as? [String: Int] ?? ShippedDefaults.rotateLayoutCounts
        counts = Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in
            LyricComposition(rawValue: key).map { ($0, min(max(value, 0), Self.maximumCount)) }
        })
    }

    var isEnabled: Bool {
        defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// Layouts added after the rotation shipped, left out of it until the
    /// user adds them, so an existing mix doesn't change under them.
    static let optIn: Set<LyricComposition> = [.textMessages, .road, .carousel, .book, .swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow,
                                               .bothWays, .shear, .pour, .spill, .register, .slant]

    func count(for layout: LyricComposition) -> Int { counts[layout] ?? (Self.optIn.contains(layout) ? 0 : 1) }

    func setCount(_ value: Int, for layout: LyricComposition) {
        counts[layout] = min(max(value, 0), Self.maximumCount)
        defaults.set(Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) }), forKey: Self.countsKey)
    }

    /// The layouts in turn, each as many times as its count says.
    var sequence: [LyricComposition] {
        Self.order.flatMap { Array(repeating: $0, count: count(for: $0)) }
    }

    func layout(for track: String, mood: TrackMood) -> LyricComposition {
        if let existing = assigned[track] { return existing }
        let turns = sequence
        guard !turns.isEmpty else {
            // Every layout is switched off: fall back to the energy match.
            return LyricComposition.matching(mood, seed: Self.stableSeed(track))
        }
        cursor = (cursor + 1) % turns.count
        defaults.set(cursor, forKey: Self.cursorKey)
        assigned[track] = turns[cursor]
        return turns[cursor]
    }

    private static func stableSeed(_ text: String) -> Int { TrackMood.seed(title: text, artist: "") }

    /// For tests.
    func reset() {
        assigned = [:]
        cursor = 0
        counts = [:]
        defaults.removeObject(forKey: Self.cursorKey)
        defaults.removeObject(forKey: Self.countsKey)
    }
}

/// Layouts gathered by the feel they give a song, for the pickers.
enum LyricCompositionGroup: String, CaseIterable, Identifiable {
    case calm = "Calm", bold = "Bold", poster = "Moving type", playful = "Playful"
    var id: String { rawValue }
    /// (A group with nothing finished in it is not listed.)
    static let allCases: [LyricCompositionGroup] = [.calm, .bold, .poster, .playful].filter { !$0.layouts.isEmpty }

    var layouts: [LyricComposition] { every.filter { !LyricComposition.unfinished.contains($0) } }
    private var every: [LyricComposition] {
        switch self {
        case .calm: return [.scattered, .spoken, .book]
        case .bold: return [.hinge, .torque, .carousel, .road]
        case .poster: return [.swell, .squeeze, .heavy, .dive, .rise, .corner, .strobe, .crossword, .finePrint, .shadow,
                              .bothWays, .shear, .pour, .spill, .register, .slant]
        case .playful: return [.cutout, .textMessages]
        }
    }
}

/// The layout choices in the pickers, under a heading for each group.
struct LyricCompositionOptions: View {
    var body: some View {
        ForEach(LyricCompositionGroup.allCases) { group in
            Section(group.rawValue) {
                ForEach(group.layouts) { Text($0.title).tag(Optional($0)) }
            }
        }
    }
}


/// The layout the lyrics are drawn in right now, as the lyric layer reports
/// it, for each monitor's style (`LookSlot`). Under Custom Mix the setting
/// says only "Custom Mix"; this says which layout the current song took,
/// for the menu bar and Settings.
@MainActor
final class ShowingLayout: ObservableObject {
    static let shared = ShowingLayout()
    /// Per monitor and style; nil, from a stage that names none.
    @Published private(set) var layouts: [LookSlot?: LyricComposition] = [:]

    /// The layout reported with no monitor named.
    var layout: LyricComposition? { layouts[nil] }

    /// The layout `slot`'s lyrics are in.
    func layout(for slot: LookSlot?) -> LyricComposition? { layouts[slot] }

    /// Called from the lyric layer's body: publishes later, and only a change.
    func note(_ layout: LyricComposition, slot: LookSlot? = nil) {
        guard layout != layouts[slot], pending[slot] != layout else { return }
        let wasEmpty = pending.isEmpty
        pending[slot] = layout
        guard wasEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let pending = self.pending
            self.pending = [:]
            for (slot, layout) in pending where self.layouts[slot] != layout { self.layouts[slot] = layout }
        }
    }
    private var pending: [LookSlot?: LyricComposition] = [:]

    /// "Custom Mix · Hinge" under Custom Mix once a song has taken a layout;
    /// otherwise the chosen layout's name.
    /// A mix by its own name (`LyricMix`).
    nonisolated static func title(chosen: LyricComposition?, mix: String? = nil, showing: LyricComposition?) -> String {
        guard chosen == nil else { return chosen?.title ?? "Custom Mix" }
        if let mix = LyricMix.title(mix) { return mix }
        guard let showing else { return "Custom Mix" }
        return "Custom Mix · \(showing.title)"
    }
}
