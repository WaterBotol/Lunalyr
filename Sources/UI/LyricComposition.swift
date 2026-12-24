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
        case .echo: return .lift
        case .spoken: return .glide
        case .cutout: return .cutoutFold
        case .hinge, .portal, .mosaic, .torque, .fable, .road, .carousel: return .fade
        case .textMessages: return .lift
        case .book: return .fade
        }
    }
}

/// How a lyric line is composed on the screen.
///
/// The Lyric Speaker does not set every line the same way. It re-composes
/// around the words themselves: sometimes a web of connected fragments,
/// sometimes one phrase echoed at half a dozen sizes, sometimes an editorial
/// spread mixing two typefaces in a single line. These are those three
/// behaviours, plus the original scattered setting.
///
/// The original layouts share karaoke fill and emphasis in
/// `ScatteredLyricText`; the rolling layouts use `SpokenTypographyView`.
/// Both renderers share timestamp-derived word entrances and preview state.
enum LyricComposition: String, CaseIterable, Identifiable {
    case scattered, echo, spoken, cutout, hinge, portal, mosaic, torque, fable, road, carousel, textMessages, book

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scattered: return "Scattered"
        case .echo: return "Echo"
        case .spoken: return "Spoken"
        case .cutout: return "Cutout"
        case .hinge: return "Hinge"
        case .portal: return "Portal"
        case .mosaic: return "Mosaic"
        case .torque: return "Torque"
        case .fable: return "Fable"
        case .road: return "Road"
        case .carousel: return "Carousel"
        case .textMessages: return "Text messages"
        case .book: return "Book"
        }
    }

    var detail: String {
        switch self {
        case .scattered: return "Words of every size along the line."
        case .echo: return "Each phrase heard again over and under the line, every word a beat behind."
        case .spoken: return "Each sung word takes focus; recent words settle around it."
        case .cutout: return "Uneven type and album-colour labels, built word by word."
        case .hinge: return "Phrases on the faces of a wheel, rolling round to each one as it’s sung."
        case .portal: return "The word being sung is always in the window, which moves differently every line."
        case .mosaic: return "Every word a tile; the others make room, and the one being sung fills with colour."
        case .torque: return "Words wrung into place with a thick edge, stacking upwards."
        case .fable: return "A new shape and accent every line; each word lands its own way."
        case .road: return "Words lie on a winding road and stand up as they’re sung; earlier ones slide back towards the horizon."
        case .carousel: return "The song written round a slowly climbing drum, thrown on to each word as it’s sung."
        case .textMessages: return "A chat thread: each line a bubble that grows as it is sung, backing vocals reply."
        case .book: return "A close-up of a book page: each line set in the prose, highlighted as it is sung."
        }
    }

    /// A layout read back from saved data: settings, a Look, a remembered
    /// style, a lyric card or the backing-vocal choice. A cut layout comes
    /// back as its heir (`RetiredLayouts`): the layouts cut in 2.2 as their
    /// nearest ("Editorial" and "Constellation + Editorial" as Scattered,
    /// whose second typeface Font variety's Editorial brings back,
    /// "Broadside" as Hinge), Cascade as Spoken and Constellation as
    /// Scattered.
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
        // Sparse organic music suits the echo; everything else is scattered
        // (dense, mechanical music took Constellation until it was merged
        // into Scattered, 27 Nov 2026).
        if mood.energy < 0.38 && mood.organic > 0.62 { return .echo }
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
    /// How present the line is, 0...1. Echo fades its repeats in with it.
    var presence: Double = 1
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
    /// hand over to the next line through it, and Echo's repeats drift on
    /// one path through a run. Nil draws the line on its own.
    var carry: StageCarry? = nil
    /// The glue Echo sets its repeats by, when the live line's runs were
    /// parted further than the line itself parts them (`LyricLayer.GlueParting`):
    /// the repeats are the line as written. Nil repeats it by `glue`.
    var phraseGlue: [Bool]? = nil
    @StateObject private var echoText = RenderMemo<EchoPhrase, (text: String, rightToLeft: Bool)>()
    @StateObject private var bookPage = RenderMemo<EchoPhrase, BookPage>()
    @SurfaceStyle private var style

    /// The words Echo repeats, and how they run together.
    struct EchoPhrase: Equatable {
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
            if let split, !split.backing.isEmpty {
                let answer = BackingVocalLayer(groups: split.backing, time: time, baseSize: baseSize, width: stageSize.width * 0.8,
                                               font: { style.settings.lyricFont(size: $0, hero: false, mood: mood) },
                                               alone: split.main.isEmpty, lineExit: exitStart, exitSpan: LyricPhraseTiming.exitSpan(for: composition))
                if composition.arrivalOnly {
                    // (The layer has them answer from the foot, with what else is there.)
                    lineBody(words: split.main, glue: split.mainGlue, phraseGlue: split.mainGlue)
                } else if composition.fillsStage {
                    // The lead has the whole stage: they answer from its foot.
                    ZStack(alignment: split.main.isEmpty ? .center : .bottom) {
                        lineBody(words: split.main, glue: split.mainGlue, phraseGlue: split.mainGlue)
                            .frame(width: stageSize.width, height: stageSize.height)
                        answer.padding(.bottom, split.main.isEmpty ? 0 : stageSize.height * 0.035)
                    }
                } else {
                    VStack(spacing: baseSize * 0.16) {
                        if !split.main.isEmpty { lineBody(words: split.main, glue: split.mainGlue, phraseGlue: split.mainGlue).environment(\.lyricEchoAnswer, baseSize * BackingVocalLayer.share * 1.5) }
                        answer
                    }
                }
            } else {
                lineBody(words: words, glue: glue, phraseGlue: phraseGlue.flatMap { $0.count == glue.count ? $0 : nil } ?? glue)
            }
        }
        .environment(\.lyricWordAccents, accents)
        .environment(\.lyricLineExit, exitStart)
    }

    /// Whether a line's bracketed words are drawn apart as backing vocals:
    /// only word-timed lines, not a first-run preview, with the setting on.
    static func liftsBacking(wordTimed: Bool, firstRunOnly: Double?, allowed: Bool,
                             settingOn: Bool = BackingVocals.isOn) -> Bool {
        allowed && wordTimed && firstRunOnly == nil && settingOn
    }

    @ViewBuilder
    private func lineBody(words: [LyricsFetcher.Word], glue: [Bool], phraseGlue: [Bool]) -> some View {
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
                let page = bookPage.value(for: EchoPhrase(words: words, glue: glue)) {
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
                               readings: readings, carry: carry, settings: style.settings)
            } else if composition.arrivalOnly {
                SpokenTypographyView(words: words, time: time, baseSize: baseSize, mood: mood,
                                     composition: composition, seed: seed, accent: accent, energy: energy, readings: readings,
                                     stageHeight: stageSize.height, stageHeightInTypeSizes: rollingHeightInTypeSizes, bottomInset: bottomInset, following: following,
                                     ordinals: ordinals, parts: parts, lineEnd: lineEnd, lineEnds: rollingLineEnds)
            } else {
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
                readings: readings,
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
              // Echo lays repeats of the whole phrase behind the live line,
              // stepped off its top and bottom edges, so it needs the
              // line's height.
              .background {
                  if composition == .echo {
                      GeometryReader { proxy in
                          echoBackdrop(words: words, glue: phraseGlue, lineHeight: proxy.size.height,
                                       lineWidth: proxy.size.width)
                              .frame(width: proxy.size.width, height: proxy.size.height)
                      }
                  }
              }
            }
        }
    }
    private func echoBackdrop(words: [LyricsFetcher.Word], glue: [Bool], lineHeight: CGFloat,
                              lineWidth: CGFloat) -> some View {
        let settings = style.settings
        let reveals = wordTimed && settings.revealsWords(in: composition)
        // Set as the line reads: glued characters and syllables together,
        // as the live line shows them.
        let phrase = echoText.value(for: EchoPhrase(words: words, glue: glue)) {
            (LyricRuns.text(words, glue: glue), LyricScript.lineIsRightToLeft(words.map(\.text)))
        }
        return EchoBackdrop(
            text: phrase.text,
            pieces: reveals ? MenuBarLineView.pieces(phrase.text, words: words, pages: [phrase.text])[0] : [.init(text: phrase.text, start: nil)],
            phraseStarts: reveals ? { let runs = StageRun.make(words, glue: glue); return StagePhrases.phrasing(runs).phrases.compactMap { runs[$0.runs].first?.start } }() : [],
            revealed: reveals ? EchoBackdrop.revealed(words, at: time) : 1,
            rightToLeft: phrase.rightToLeft,
            font: { settings.lyricFont(size: $0, hero: false, mood: mood) },
            baseSize: baseSize,
            stageSize: stageSize,
            seed: seed,
            driftSeed: carry?.seed,
            presence: presence,
            time: time,
            lineHeight: lineHeight,
            lineWidth: lineWidth
        )
        .frame(width: 0, height: 0)
    }
}

// MARK: - Echo

/// The phrase repeated behind itself at descending sizes, a few copies
/// inverted.
///
/// The inversion is the detail that makes it read as the Lyric Speaker
/// rather than as a drop shadow: on the real display the repeats are mirrored
/// through the horizontal, so the line appears reflected in the glass.
struct EchoBackdrop: View {
    /// The whole line. Ghosts are always laid out from all of it and revealed
    /// through a mask: setting only the sung words re-centred every ghost at
    /// each onset, so the whole backdrop jumped sideways word by word.
    let text: String
    /// The same, parted at its words, for the room (`EchoRoom`).
    var pieces: [MenuBarLineView.Piece] = []
    /// When each of its phrases begins.
    var phraseStarts: [Double] = []
    /// How much of the line has been sung, 0...1, weighted by characters.
    var revealed: Double = 1
    var rightToLeft = false
    let font: (CGFloat) -> Font
    let baseSize: CGFloat
    let stageSize: CGSize
    let seed: Int
    /// The run's seed (`StageCarry.seed`): every line of a run drifts its
    /// repeats on the same path, so the drift runs on through a hand-over
    /// instead of jumping to a new one. Nil drifts on the line's own.
    var driftSeed: Int? = nil
    /// Rises as the line is sung, so the echoes arrive with the vocal.
    let presence: Double
    /// Drives a slow, seeded drift so the reflections never sit frozen.
    var time: Double = 0
    /// The live line's height: the repeats step away from its edges.
    var lineHeight: CGFloat = 0
    /// The live line's width: a repeat may always run as wide as the line
    /// (`fit`).
    var lineWidth: CGFloat = 0
    /// How the line is fitted to the stage after it is laid out
    /// (`EchoStageFit`).
    @Environment(\.lyricEchoFit) private var stageFit
    @SurfaceStyle private var style
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.lyricInk) private var ink
    /// The screen edge this line's translation sits at, if any.
    @Environment(\.lyricEdgeTranslation) private var translationEdge
    /// What is written over and under the line: the room's rows start beyond.
    @Environment(\.lyricEchoStandoff) private var standoff
    @Environment(\.lyricEchoAnswer) private var answer
    /// How far the next line has come in under this one, among the rows.
    @Environment(\.lyricEchoHush) private var hush

    /// How strong the repeats are on the side a translation sits at: the
    /// translation reads over them instead of over reversed ghost text.
    static let quietUnderTranslation = 0.3

    /// A repeat's share of its strength: quieted on the translation's side
    /// (mirrored repeats lie below the line, the others above it).
    static func strength(flipped: Bool, translationEdge: VerticalEdge?) -> Double {
        switch translationEdge {
        case .bottom?: return flipped ? quietUnderTranslation : 1
        case .top?: return flipped ? 1 : quietUnderTranslation
        case nil: return 1
        }
    }

    /// Where a repeat may reach, in the line's own units, from the line's
    /// centre: `halfWidth` either way, `above` up and `below` down.
    struct Room: Equatable {
        var halfWidth: CGFloat
        var above: CGFloat
        var below: CGFloat
    }

    /// The room a repeat has. The line is fitted to the stage after it is
    /// laid out, scaled by up to the user scale (`EchoStageFit.scale`), so
    /// across, the title-safe area (90% of the stage) is that much smaller
    /// (or larger) here:
    /// measured against the stage as it is, long lines' repeats ran off
    /// both edges of the screen at the shipped lyric size. Across, a repeat
    /// may also run as wide as the line itself, which the fit keeps on the
    /// screen. Below, it keeps above a kept title card (`EchoStageFit.foot`).
    static func room(stage: CGSize, line: CGSize, fit: EchoStageFit, drift: CGFloat) -> Room {
        let scale: CGFloat = fit.scale(for: line)
        let lineWidth: CGFloat = line.width
        let halfWidth: CGFloat = max(stage.width * 0.45 / scale, lineWidth / 2) - drift
        // Up as before: the repeats there stayed on screen. Down, the
        // mirrored repeats ran on past the stage's foot, through a kept
        // title card: they keep to the stage as fitted, and above the card.
        let halfHeight: CGFloat = stage.height * 0.45
        let card: CGFloat = max(0, fit.foot - stage.height * 0.05)
        let below: CGFloat = (halfHeight - card) / scale
        return Room(halfWidth: max(0, halfWidth), above: max(0, halfHeight), below: max(0, below))
    }

    /// The scale (at most 1) that keeps a repeat of `ink` size, centred
    /// `shift` from the line's centre, in `room`, with a 4 pt margin.
    static func fit(ink: CGSize, shift: CGPoint, room: Room) -> CGFloat {
        guard ink.width > 0, ink.height > 0, shift.x.isFinite, shift.y.isFinite else { return 0 }
        let across: CGFloat = max(0, room.halfWidth - abs(shift.x) - 4)
        let up: CGFloat = max(0, room.above + shift.y - 4)
        let down: CGFloat = max(0, room.below - shift.y - 4)
        let width: CGFloat = ink.width * 1.02
        let height: CGFloat = ink.height * 1.02
        let fitsAcross: CGFloat = across * 2 / width
        let fitsUpright: CGFloat = min(up, down) * 2 / height
        return min(1, min(fitsAcross, fitsUpright))
    }

    private struct Ghost {
        var scale: CGFloat
        var dx: CGFloat
        var dy: CGFloat
        var angle: Double
        var opacity: Double
        var flipped: Bool
    }

    /// The share of the line revealed so far: each word counts by its
    /// length and arrives on its own reveal curve, so this never steps.
    static func revealed(_ words: [LyricsFetcher.Word], at time: Double) -> Double {
        var total = 0.0, shown = 0.0
        for word in words {
            let weight = Double(max(1, word.text.count))
            total += weight
            shown += weight * vc_settle(time - word.start, min(0.46, max(0.16, (word.end - word.start) * 0.65)))
        }
        return total > 0 ? shown / total : 1
    }

    /// Each repeat's drift seed. Never traps: any seed works, however large
    /// or negative (a seed's multiple used to overflow into a negative
    /// number, which `UInt64` refuses).
    static func wanderSeed(_ seed: Int, slot: Int) -> UInt64 {
        UInt64(seed.magnitude) &* 31 &+ UInt64(slot.magnitude)
    }

    /// Fixed rather than random: a line must set the same way every frame,
    /// and `TimelineView` rebuilds this view continuously.
    ///
    /// The repeats recede in steps from the live line: smaller and fainter
    /// with each step away, rising above it, and mirrored below it as a
    /// reflection in glass. The earlier set scattered five copies around the
    /// line at random-looking places and near-invisible strengths, which
    /// read as a smudge rather than an echo. `dx` and `dy` are in ems of the
    /// base size; `dx` is mirrored by the seed, so lines alternate the side
    /// the echo drifts to.
    /// `dy` is measured from the line's nearer edge (negative above). Two
    /// strengths only: the repeat next to the line, and those further off.
    private static let variants: [Ghost] = [
        .init(scale: 0.62, dx: 0.30, dy: -0.48, angle: 0, opacity: 0.18, flipped: false),
        .init(scale: 0.42, dx: 0.62, dy: -1.16, angle: 0, opacity: 0.08, flipped: false),
        .init(scale: 0.28, dx: 0.90, dy: -1.66, angle: 0, opacity: 0.08, flipped: false),
        .init(scale: 0.78, dx: 0.0, dy: 0.58, angle: 0, opacity: 0.18, flipped: true),
        .init(scale: 0.52, dx: -0.30, dy: 1.44, angle: 0, opacity: 0.08, flipped: true),
    ]

    var body: some View {
        // The seed decides which way the echo drifts, so two lines in a row
        // do not arrange themselves identically.
        let side: CGFloat = seed.isMultiple(of: 2) ? 1 : -1
        let drift = reduceMotion ? 0.0 : 1.0
        let tint = ink.sample(slot: 0.5, seed: UInt64(seed.magnitude)).rest
        let strength = presence * style.settings.echoStrength
        if #available(macOS 15.0, *), LivelyGlyphHook.lettersCanMove, !pieces.isEmpty {
            let sample = ink.sample(slot: 0.5, seed: UInt64(seed.magnitude)), size = Double(baseSize) * 1.1
            let bounds = Self.room(stage: stageSize, line: CGSize(width: lineWidth, height: lineHeight), fit: stageFit, drift: 0)
            let phrases = EchoRoom.phrases(pieces, starts: phraseStarts)
            ZStack {
                ForEach(phrases.indices, id: \.self) { index in
                    let phrase = phrases[index]
                    if phrase.pieces.first?.start.map({ time > $0 - 0.1 }) ?? true, phrase.until.map({ time < $0 + 1.6 }) ?? true {
                        EchoRoomView(pieces: phrase.pieces, until: phrase.until, room: EchoRoom(clear: Double(lineHeight) / 2 - size * 0.1, size: size, over: Double(standoff.above), under: Double(standoff.below + answer)), time: time,
                                     font: font(CGFloat(size)), rest: sample.rest, sung: sample.sweeps ? sample.sung : sample.rest, reduceMotion: reduceMotion,
                                     // (Beyond what is written there, they need not be quieter for it.)
                                     floor: strength * (1 - hush) * (standoff.below > 0 ? 1 : Self.strength(flipped: true, translationEdge: translationEdge)),
                                     ceiling: strength * (standoff.above > 0 ? 1 : Self.strength(flipped: false, translationEdge: translationEdge)), bounds: bounds)
                    }
                }
            }
                .allowsHitTesting(false)
        } else {
            flat(tint: tint, strength: strength, side: side, drift: drift)
        }
    }

    /// Before macOS 15: flat copies over and under the line.
    private func flat(tint: Color, strength: Double, side: CGFloat, drift: Double) -> some View {
        ZStack {
            ForEach(0..<Self.variants.count, id: \.self) { slot in
                let ghost = Self.variants[slot]
                let wander = Self.wanderSeed(driftSeed ?? seed, slot: slot)
                let x = baseSize * ghost.dx * side + CGFloat(drift * vc_noise2(wander, time * 0.09)) * baseSize * 0.08
                let edge = (ghost.dy < 0 ? -lineHeight : lineHeight) / 2
                let y = edge + baseSize * ghost.dy + CGFloat(drift * vc_noise2(wander ^ 0x5EED, time * 0.07)) * baseSize * 0.03
                // Kept inside the title-safe area, 5% in from every edge,
                // once the line is fitted (`fit`).
                let shift = CGPoint(x: baseSize * ghost.dx * side, y: edge + baseSize * ghost.dy)
                let room = Self.room(stage: stageSize, line: CGSize(width: lineWidth, height: lineHeight), fit: stageFit,
                                     drift: drift > 0 ? baseSize * 0.08 : 0)
                Text(text)
                    .font(font(baseSize * ghost.scale))
                    .foregroundStyle(tint.opacity(ghost.opacity * strength
                                                  * Self.strength(flipped: ghost.flipped, translationEdge: translationEdge)))
                    .lineLimit(1)
                    .fixedSize()
                    .mask(LyricSweepMask(progress: revealed, rightToLeft: rightToLeft, feather: 0.2))
                    .visualEffect { ink, geometry in
                        ink.scaleEffect(Self.fit(ink: geometry.size, shift: shift, room: room))
                    }
                    .rotationEffect(.degrees(ghost.angle + drift * vc_noise(wander ^ 0xA9, time * 0.11) * 0.4))
                    .scaleEffect(x: 1, y: ghost.flipped ? -1 : 1)
                    .offset(x: x, y: y)
            }
        }
        .allowsHitTesting(false)
    }
}


/// How a line is fitted to the stage after it is laid out, for Echo's
/// repeats (`EchoBackdrop.room`): the fit (with the user scale, for
/// layouts fitted with it), and how far up from the stage's foot
/// a kept title card reaches (`LyricLayer.titleFootInset`), in points.
struct EchoStageFit: Equatable {
    /// How the line is fitted (`FittedLyricStage`); nil for not at all.
    var fit: LyricLineStack.Fit? = nil
    var foot: CGFloat = 0

    /// The scale the fit gives a line of `size`: a little more than it
    /// gives the line with its translation, so a repeat kept in by it is
    /// kept in on screen.
    func scale(for size: CGSize) -> CGFloat {
        guard let fit, size.width > 0, size.height > 0 else { return 1 }
        let scale: CGFloat = fit.scale(for: size)
        return scale.isFinite && scale > 0 ? scale : 1
    }
}

private struct EchoStageFitKey: EnvironmentKey {
    static let defaultValue = EchoStageFit()
}

extension EnvironmentValues {
    var lyricEchoFit: EchoStageFit {
        get { self[EchoStageFitKey.self] }
        set { self[EchoStageFitKey.self] = newValue }
    }
}

// MARK: - A new layout for every song

/// With the layout on Custom Mix, each new song takes the next layout in
/// a rotation you set up: which layouts take part, and how many songs in a
/// row each one gets (0 leaves it out). Layouts that don't suit a song's
/// energy are skipped for that song. A song keeps its layout for as long as
/// the app runs, so replaying it looks the same. "Change layout every song"
/// off brings back the older choice by energy alone.
@MainActor
final class LyricLayoutRotation: ObservableObject {
    static let shared = LyricLayoutRotation()
    static let enabledKey = "custom.rotateLayouts"
    static let countsKey = "custom.rotateLayoutCounts"
    private static let cursorKey = "custom.rotateLayoutsCursor"
    static let maximumCount = 5

    /// The order songs step through: contrasting looks sit next to each other.
    static let order: [LyricComposition] = [
        .cutout, .hinge, .portal, .spoken, .mosaic, .echo, .torque,
        .fable, .scattered, .road, .carousel, .textMessages, .book,
    ]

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
    static let optIn: Set<LyricComposition> = [.textMessages, .road, .carousel, .book]

    func count(for layout: LyricComposition) -> Int { counts[layout] ?? (Self.optIn.contains(layout) ? 0 : 1) }

    func setCount(_ value: Int, for layout: LyricComposition) {
        counts[layout] = min(max(value, 0), Self.maximumCount)
        defaults.set(Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) }), forKey: Self.countsKey)
    }

    /// The layouts in turn, each as many times as its count says.
    var sequence: [LyricComposition] {
        Self.order.flatMap { Array(repeating: $0, count: count(for: $0)) }
    }

    /// Layouts that read well for a song of this energy: slow songs skip the
    /// fast, busy ones, and the busiest songs skip the slowest.
    static func suits(_ layout: LyricComposition, mood: TrackMood) -> Bool {
        switch layout {
        case .echo: return mood.energy <= 0.8
        default: return true
        }
    }

    func layout(for track: String, mood: TrackMood) -> LyricComposition {
        if let existing = assigned[track] { return existing }
        let turns = sequence
        guard !turns.isEmpty else {
            // Every layout is switched off: fall back to the energy match.
            return LyricComposition.matching(mood, seed: Self.stableSeed(track))
        }
        var pick = turns[(cursor + 1) % turns.count], at = (cursor + 1) % turns.count
        for step in 1...turns.count {
            let index = (cursor + step) % turns.count
            if Self.suits(turns[index], mood: mood) { pick = turns[index]; at = index; break }
        }
        cursor = at
        defaults.set(cursor, forKey: Self.cursorKey)
        assigned[track] = pick
        return pick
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
    case calm = "Calm", bold = "Bold", playful = "Playful"
    var id: String { rawValue }

    var layouts: [LyricComposition] {
        switch self {
        case .calm: return [.scattered, .spoken, .book]
        case .bold: return [.echo, .hinge, .torque, .carousel, .road]
        case .playful: return [.cutout, .portal, .mosaic, .fable, .textMessages]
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
    nonisolated static func title(chosen: LyricComposition?, showing: LyricComposition?) -> String {
        guard chosen == nil else { return chosen?.title ?? "Custom Mix" }
        guard let showing else { return "Custom Mix" }
        return "Custom Mix · \(showing.title)"
    }
}

/// How much is written over and under an Echo line, in its own units.
struct EchoStandoff: Equatable { var above: CGFloat = 0, below: CGFloat = 0 }
private struct EchoStandoffKey: EnvironmentKey { static let defaultValue = EchoStandoff() }
private struct EchoAnswerKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct EchoHushKey: EnvironmentKey { static let defaultValue = 0.0 }
extension EnvironmentValues {
    var lyricEchoStandoff: EchoStandoff {
        get { self[EchoStandoffKey.self] }
        set { self[EchoStandoffKey.self] = newValue }
    }
    /// 0...1: how far the next line's first word is in, under an Echo line.
    var lyricEchoHush: Double {
        get { self[EchoHushKey.self] }
        set { self[EchoHushKey.self] = newValue }
    }
    /// How tall the backing vocals' row under the line is.
    var lyricEchoAnswer: CGFloat {
        get { self[EchoAnswerKey.self] }
        set { self[EchoAnswerKey.self] = newValue }
    }
}
