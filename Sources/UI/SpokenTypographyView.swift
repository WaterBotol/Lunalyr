import QuartzCore
import SwiftUI

/// Fit the actual rotated ink around its intended centre. Font estimates
/// cannot bound wide glyphs, custom typefaces or the Cutout label padding.
enum WordStageFit {
    static func scale(ink: CGSize, stage: CGSize, centre: CGPoint,
                      scale: Double, angle: Double, margin: CGFloat, marginY: CGFloat? = nil) -> CGFloat {
        guard ink.width.isFinite, ink.height.isFinite, stage.width.isFinite, stage.height.isFinite,
              centre.x.isFinite, centre.y.isFinite, scale.isFinite, angle.isFinite, margin.isFinite,
              (marginY ?? margin).isFinite,
              ink.width > 0, ink.height > 0, stage.width > 0, stage.height > 0, scale > 0 else { return 0 }
        let radians = angle * .pi / 180
        let cosine = CGFloat(abs(cos(radians))), sine = CGFloat(abs(sin(radians)))
        let rotatedWidth = ink.width * cosine + ink.height * sine
        let rotatedHeight = ink.height * cosine + ink.width * sine
        let inset = max(0, margin), insetY = max(0, marginY ?? margin)
        let clearanceX = max(0, min(centre.x, stage.width - centre.x) - inset)
        let clearanceY = max(0, min(centre.y, stage.height - centre.y) - insetY)
        return min(1, clearanceX * 2 / max(1, rotatedWidth * CGFloat(scale)),
            clearanceY * 2 / max(1, rotatedHeight * CGFloat(scale)))
    }

}

/// A free lyric stage. Onsets move the composition; held notes keep their
/// focus. Every exit fades while it is still inside the stage, with no mask.
@MainActor
struct SpokenTypographyView: View {
    let words: [LyricsFetcher.Word]
    let time: Double
    let baseSize: CGFloat
    let mood: TrackMood
    let composition: LyricComposition
    let seed: Int
    let accent: Color
    let energy: Double
    var readings: [TimedWordKey: String] = [:]
    /// The lyric stage's height. Rolling words are stacked by their real
    /// size, so the stage gives them its full height to stack into.
    var stageHeight: CGFloat?
    var stageHeightInTypeSizes: CGFloat = 7.2
    /// Room kept clear at the foot of the stage (for a translation line).
    var bottomInset: CGFloat = 0
    /// The onset of the first word after this window, so the window's last
    /// word keeps the same pace when that word joins it.
    var following: Double?
    /// Each word's place in the whole song, which keys its colour.
    var ordinals: [TimedWordKey: Int] = [:]
    /// The tokens each glued run is made of.
    var parts: [TimedWordKey: [LyricsFetcher.Word]] = [:]
    var lineEnd: Double?
    var lineEnds: [TimedWordKey: Double] = [:]
    /// The voices behind the lead.
    var answers: [BackingVocals.Group] = []
    @Environment(\.wordsBrought) private var brought
    @Environment(\.wordsResting) private var resting
    @Environment(\.lyricReduceMotion) private var reduceMotion
    /// How fast the clock is that it is all timed by (`LyricTempo`).
    @Environment(\.lyricTempo) private var tempo
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricWordAccents) private var accents
    @Environment(\.lyricWordPresence) private var wordPresence
    @SurfaceStyle private var style
    private var settings: Settings { style.settings }
    @StateObject private var typography = RenderMemo<SpokenTypography.Key, [SpokenTypography.Word]>()

    private var nextIndex: Int? { words.firstIndex { $0.start > time } }

    /// The least time before its onset a word joins the rolling window
    /// (`LyricLayer.rollingWords`): the intensity looks no further ahead.
    static let windowLead = 1.2

    /// How far the stage has rolled: one step per onset. Each step is a
    /// seeded spring paced by the gap to the next word, so quick passages
    /// move briskly, slow ones glide, and overlapping steps add their
    /// velocities instead of restarting from rest. With Reduce Motion each
    /// step is a short dissolve instead (`stacks`).
    ///
    /// Each layout keeps one motion personality for the roll. Spoken is
    /// calm: a critically damped glide of 350-600 ms with no overshoot.
    /// Cutout is playful: a livelier spring that runs about 6% past and
    /// settles back. Both land well inside `LyricLayerCache.rollingHandover`.
    /// (The seeded spring, `vc_rolling_handoff`, was Cascade's, merged into
    /// Spoken on 27 Nov 2026; it is kept as the roll of a layout with no
    /// personality of its own.)
    static func cursor(_ prepared: [SpokenTypography.Word], time: Double, intensity: Double,
                       reduceMotion: Bool, composition: LyricComposition = .spoken) -> Double {
        var total = 0.0
        for word in prepared {
            let age = time - word.source.start
            total += reduceMotion ? Easing.smoothstep(age / WallpaperMotion.reducedDissolve)
                : handoff(age, word: word, intensity: intensity, composition: composition)
        }
        return total
    }

    /// One onset's share of the roll (see `cursor`).
    static func handoff(_ age: Double, word: SpokenTypography.Word, intensity: Double,
                        composition: LyricComposition) -> Double {
        let cadence = word.cadence.isFinite ? word.cadence : 0.4
        switch composition {
        case .spoken:
            return vc_settle(age, min(0.6, max(0.35, cadence * 0.9)))
        case .cutout:
            // (0.30 at most, half the cadence and 0.55 until 27 Dec 2026: there sooner now, and still for longer.)
            let rise = min(0.19, max(0.15, cadence * 0.32))
            return vc_spring_step(age, VCSpring(omega: 3.36 / rise, zeta: 0.66))
        default:
            return vc_rolling_handoff(age, word.cadence, word.seed, intensity)
        }
    }

    /// Where the stack is drawn, and how strongly. In motion: once, at the
    /// cursor. With Reduce Motion the words never travel: the stack is drawn
    /// at settled positions only, and an onset dissolves from one settled
    /// position to the next over `reducedDissolve` rather than jumping the
    /// whole column a rank in one frame.
    static func stacks(cursor: Double, reduceMotion: Bool) -> [(position: Double, opacity: Double)] {
        guard reduceMotion else { return [(cursor, 1)] }
        let low = cursor.rounded(.down), share = cursor - low
        if share < 0.001 { return [(low, 1)] }
        if share > 0.999 { return [(low + 1, 1)] }
        return [(low, 1 - share), (low + 1, share)]
    }

    var body: some View {
        let key = SpokenTypography.Key(words: words, baseSize: baseSize, mood: mood,
            composition: composition, fontIdentity: LyricFontIdentity(settings: settings), readings: readings,
            following: following, ordinals: ordinals, parts: parts)
        let prepared = typography.value(for: key) { SpokenTypography.prepare(key, settings: settings) }
        let defaultEnd = LyricHighlightTiming.lineEnd(lineEnd, words: words)
        let intensity = max(energy, OrganicMotion.vocalIntensity(words, at: time, horizon: Self.windowLead))
        // The shared rolling styles (`vc_rolling_pose`): 0 Spoken, 2 Cutout
        // (1 was Cascade's).
        let style: Int32 = composition == .spoken ? 0 : 2
        GeometryReader { geometry in
            let cursor = Self.cursor(prepared, time: time, intensity: intensity, reduceMotion: reduceMotion,
                                     composition: composition)
            let stacks = Self.stacks(cursor: cursor, reduceMotion: reduceMotion)
            ZStack {
                ForEach(stacks.indices, id: \.self) { index in
                    stack(prepared, position: stacks[index].position, geometry: geometry, style: style,
                          intensity: intensity, defaultEnd: defaultEnd)
                        .opacity(stacks[index].opacity)
                }
                if !answers.isEmpty {
                    RollingAnswers(composition: composition, groups: answers, words: prepared, time: time, baseSize: baseSize, stage: CGSize(width: geometry.size.width, height: max(1, geometry.size.height - bottomInset)),
                                   focus: (geometry.size.height - bottomInset) * focusHeight + CGFloat(vc_rolling_baseline(style, 0)) * baseSize, reads: !readings.isEmpty, mood: mood)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: max(baseSize * stageHeightInTypeSizes, stageHeight ?? 0))
        .accessibilityElement(children: .combine)
    }
    /// Where the word in focus is, down the stage.
    /// (Over a kept title or a translation there is less above it to clear.)
    private var focusHeight: CGFloat { composition == .cutout && bottomInset <= 0 ? 0.59 : 0.54 }

    /// The words stacked about `position` (see `cursor`).
    private func stack(_ prepared: [SpokenTypography.Word], position: Double, geometry: GeometryProxy, style: Int32,
                       intensity: Double, defaultEnd: Double) -> some View {
        let next = nextIndex
        // The words keep clear of the band at the foot of the stage.
        let stage = CGSize(width: geometry.size.width, height: max(1, geometry.size.height - bottomInset))
        // Rank 0 -- the word in focus -- sits here; every other word is
        // stacked above or below it by measured size (`RollingStack`).
        // Cutout's labels are tall, and the words already sung stack above
        // the one in focus, so its focus sits a little lower to keep the
        // collage off the top edge.
        let anchor = CGPoint(x: stage.width * 0.5,
                             y: stage.height * focusHeight + CGFloat(vc_rolling_baseline(style, 0)) * baseSize)
        return RollingStackLayout(anchor: anchor, gap: baseSize * Self.gap(composition)) {
            ForEach(prepared) { word in
                let rank = position - 1 - Double(word.index)
                if rank >= -2 && rank <= 5.2 {
                    let chosen = settings.arrival(in: composition, for: word.source)
                    // (Not in across its own reading, which stands to its right.)
                    let own = chosen.motion(in: composition), arrival = word.reading != nil && [.glide, .satinRibbon].contains(own) ? .fade : own
                    let eligible = word.index > 0 ? prepared[word.index - 1].source.start : -Double.infinity
                    let highlight = chosen.highlightsSungWords && !word.tile
                        ? Self.highlight(word, lineEnd: lineEnds[word.source.presentationID] ?? defaultEnd,
                                         time: time, reduceMotion: reduceMotion)
                        : .hidden
                    token(word, next: next, rank: rank, size: stage, arrival: arrival,
                          intensity: intensity, eligibleSince: eligible, highlight: highlight,
                          handover: word.index + 1 < prepared.count ? prepared[word.index + 1].source.start : nil,
                          jolt: reduceMotion ? 0 : Self.jolt(word.index, starts: prepared.map(\.source.start), at: time))
                }
            }
        }
        .coordinateSpace(.named(RollingStack.space))
        .frame(width: geometry.size.width, height: geometry.size.height)
    }

    /// The clear space between neighbouring words, in type sizes. Cutout's
    /// labels are tilted blocks, so they get more air or their corners
    /// nearly meet.
    static func gap(_ composition: LyricComposition) -> CGFloat {
        // One spacing unit is 8 pt at the gallery's 46 pt type.
        let unit: CGFloat = 8 / 46
        return composition == .cutout ? 2 * unit : unit
    }

    /// How word `index` is knocked by the ones that have come after it:
    /// from one to the next up the column, weaker each time.
    static func jolt(_ index: Int, starts: [Double], at time: Double) -> Double {
        var sum = 0.0
        for later in starts.indices where later > index && later - index <= 5 {
            let far = Double(later - index)
            sum += LetterVoice.knock(time - starts[later] - 0.05 * far) / (1 + 0.4 * (far - 1))
        }
        return max(-1.2, min(1.2, sum))
    }

    /// A rolling window can show words from more than one line.
    static func highlight(_ word: SpokenTypography.Word, lineEnd: Double, time: Double,
                          reduceMotion: Bool) -> LyricHighlightTiming.Pose {
        LyricHighlightTiming.pose(time: time, onset: word.source.start, release: lineEnd, reduceMotion: reduceMotion)
    }

    /// Cutout's labels: the highlight's own tile at the same lightness and
    /// hue, with its chroma eased back in OKLab, so a stack of labels on a
    /// dark stage reads as coloured paper rather than a row of warnings.
    /// Lightness is kept, so the text set on it stays as legible.
    static func calmLabel(_ tile: OKLab) -> OKLab {
        OKLab(l: tile.l, chroma: tile.chroma * 0.78, hue: tile.hue)
    }

    private var labelColour: Color {
        // The user's own highlight colour is drawn as picked, not calmed.
        if let tone = ink.highlight {
            return Perceptual.color(ink.highlightAsPicked ? tone.tile : Self.calmLabel(tone.tile))
        }
        // A tile set without its tone is drawn as given.
        return ink.tile == nil ? Perceptual.color(Self.calmLabel(LyricHighlight.fallback.tile)) : ink.tileColour
    }

    private func token(_ token: SpokenTypography.Word, next: Int?, rank: Double, size: CGSize, arrival: WordArrival,
                       intensity: Double, eligibleSince: Double,
                       highlight: LyricHighlightTiming.Pose = .hidden, handover: Double? = nil, jolt: Double = 0) -> some View {
        let presence = WordPresence.effective(wordPresence, reduceMotion: reduceMotion)
        // (Words a break takes over stay as they were when it did: an action may still have one of them.)
        let held = resting.map { token.source.start < $0.takes ? min(time, $0.takes) : time } ?? time
        let state = RollingTokenState.make(token, next: next, rank: rank, time: held, composition: composition,
            baseSize: baseSize, stageWidth: size.width, intensity: intensity, reduceMotion: reduceMotion,
            arrival: arrival, eligibleSince: eligibleSince,
            highlightOpacity: highlight.opacity, presence: presence, settings: settings,
            brought: brought?.brings(token.source.start) == true, level: composition == .spoken && !readings.isEmpty, tempo: tempo)
        let presentation = state.presentation
        let colours = ink.sample(slot: token.slot, seed: token.seed)
        let sung = RollingTokenState.sweep(token, time: time)
        let entrance = state.slot, scale = state.scale, angle = state.angle
        // Title-safe: kept about 5% in from every edge of the stage.
        let stageMargin = max(baseSize * 0.22, size.width * 0.05)
        // (A word that only waits, under the one being sung, may be nearer to it.)
        let stageMarginY = max(baseSize * 0.22, size.height * 0.05) * CGFloat(1 - 0.85 * Easing.smoothstep(-rank))
        let reveal = RollingTokenState.partReveal(token, time: time, composition: composition,
            runOpacity: presentation.opacity, intensity: intensity, reduceMotion: reduceMotion, settings: settings, tempo: tempo)
        // Cutout's label turns over onto its word like a flap with the
        // word's spring, a little past and back, and carries on over as it
        // leaves (`RollingUnit.labelFlip`; it used to be pressed on from
        // the leading edge, until 26 Nov 2026). Otherwise the tile
        // "Cutout · Highlight" presses in behind a word as it is sung,
        // drawn out to a label's size around the word without moving or
        // resizing it.
        // Used with restraint: only the word in focus wears its label; as
        // it steps back the label turns away and it is plain type again.
        // A label leaving as its word steps back leaves as a highlight does
        // (`LyricHighlightTiming`): softening with its word, which eases
        // back to its own colour.
        let tile: RollingUnit.Tile? = token.tile
            // (A word that was there before it is sung still has its label turned on to it then.)
            ? RollingUnit.label(arrival: brought?.brings(token.source.start) == true ? StageCurve.settle(time - token.source.start, 14, damping: 0.62) : presentation.arrival,
                                leaving: RollingUnit.labelLeaving(rank: rank, time: time, handover: handover),
                                pointSize: token.pointSize, textSwitch: ink.tileTextSwitch, ink: token.inkReach,
                                reduceMotion: reduceMotion)
            : highlight.isVisible
            ? .init(width: CGFloat(highlight.width), pose: highlight, pointSize: token.pointSize,
                    reach: RollingUnit.labelReach, textSwitch: ink.tileTextSwitch, ink: token.inkReach) : nil
        // Word symbols and action words: the plan is keyed by the run.
        let wordAccent = accents[token.source.presentationID]
        // Its letters' own entrance, where they make one.
        let whole = reduceMotion || tile != nil || token.tile || wordAccent?.action != nil
        var letters = LetterEntrance.make(arrival, text: token.source.text, start: token.source.start, end: token.source.end, at: time,
            size: token.pointSize, seed: token.seed, whole: whole,
            previewed: settings.previewsNextWord(in: composition), parts: token.parts, boundaries: token.boundaries, speed: settings.entranceSpeed(in: composition))
        letters?.strengths = reveal
        if brought?.brings(token.source.start) == true { letters = nil }
        // The voice going through it (`LetterVoice`).
        let voice = LetterVoice.make(composition == .spoken ? .press : .jostle, text: token.source.text, start: token.source.start,
                                     end: token.source.end, at: time, size: token.pointSize, seed: token.seed,
                                     still: reduceMotion || wordAccent?.action != nil)
        let side: Double = token.hash % 2 == 0 ? 1 : -1
        // Pressed onto the wall: a piece rocks as its label comes down on it.
        let pressed = composition == .cutout && !reduceMotion ? LetterVoice.knock(time - token.source.start - 0.05) : 0
        let word = RollingUnit(token: token, composition: composition,
                           colour: colours.rest,
                           sung: colours.sung, tint: colours.sweeps ? sung : 0, sweeps: colours.sweeps,
                           sweepUnderline: colours.sweepUnderline,
                           readingColour: colours.reading,
                           readingWidth: size.width * 0.8,
                           reveal: letters == nil ? reveal : nil,
                           // A word shown whole (a Korean word) shows its
                           // whole reading with it, not one syllable's at a time.
                           readingReveal: reveal == nil && token.parts.count > 1 ? nil
                               : token.reading?.shareOpacities(at: time, syllables: reveal, reduceMotion: reduceMotion),
                           tile: tile, tileText: ink.tileText,
                           symbol: wordAccent?.symbol,
                           symbolOpacity: presentation.preview ? 0
                               : WordSymbolMark.opacity(elapsed: time - token.source.start),
                           symbolElapsed: presentation.preview ? nil
                               : WordSymbolMark.entering(elapsed: time - token.source.start),
                           symbolAction: wordAccent?.action,
                           lettersIn: LetterEntrance.over(arrival, text: token.source.text, start: token.source.start, end: token.source.end, whole: whole || brought?.brings(token.source.start) == true, parts: token.parts, boundaries: token.boundaries),
                           shown: state.shown, paperColour: composition == .cutout ? CutoutPapers.label(ink) : nil)
            .background {
                // A label at nothing is not drawn: edge on, before its
                // word's onset and once it has gone, its turn has no area
                // and logged "ignoring singular matrix" every frame.
                if let tile, tile.opacity > 0.001, resting?.has(wordAccent?.action.map { token.source.start + LivelyAction.duration($0, hold: token.source.end - token.source.start) }, first: token.source.start) != true {
                    CutoutTile(colour: token.tile ? labelColour : ink.tileColour, width: tile.width,
                               rightToLeft: token.rightToLeft)
                        .padding(.horizontal, -tile.reach.width)
                        .padding(.top, -tile.top).padding(.bottom, -tile.bottom)
                        .modifier(LabelFlip(degrees: tile.flip))
                        .scaleEffect(tile.scale)
                        .blur(radius: tile.blur)
                        .opacity(tile.opacity)
                }
            }
            // Drawn at the word presence; the stack and the fit below keep
            // the plain entrance (`state.slot`), so placement never changes.
            .modifier(WordEntrance(progress: presentation.progress, style: arrival,
                size: token.pointSize, direction: RollingTokenState.side(token), visibility: state.shown,
                arrival: presentation.arrival, maxTurn: state.maxTurn,
                presence: presence, softRise: !presentation.preview, byLetters: LetterEntrance.applies(arrival, text: token.source.text, whole: whole)))
            .environment(\.lyricEntrance, letters)
            .environment(\.lyricVoice, voice)
        return reads(token, state: state, colours: colours, eligibleSince: eligibleSince, leaving: RollingUnit.labelLeaving(rank: rank, time: time, handover: handover)) { word }
            .visualEffect { ink, geometry in
                // Fitted where the stack actually placed it, word and
                // reading together as one unit, including the travel and
                // turn its entrance still has to make.
                let placed = geometry.frame(in: .named(RollingStack.space))
                let envelope = CGSize(width: geometry.size.width + 2 * abs(entrance.entrance.width),
                                      height: geometry.size.height + 2 * abs(entrance.entrance.height))
                return ink.scaleEffect(WordStageFit.scale(ink: envelope, stage: size,
                    centre: CGPoint(x: placed.midX, y: placed.midY), scale: scale * max(1, Double(entrance.entranceScale)),
                    angle: abs(angle) + abs(entrance.turn) + entrance.tilt, margin: stageMargin, marginY: stageMarginY))
            }
            .scaleEffect(CGFloat(state.drawScale))
            .rotationEffect(.degrees(state.drawAngle + (composition == .cutout ? side * (1.2 * jolt + 2 * pressed) : 0)))
            // Spoken's column leans back as it goes up, away from the eye;
            // each new word knocks the ones over it, one after another.
            .rotation3DEffect(.degrees(composition == .spoken && !reduceMotion ? 20 * min(3, max(0, rank)) : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .offset(x: composition == .cutout ? CGFloat(side * jolt) * baseSize * 0.02 : 0,
                    y: -CGFloat(jolt) * baseSize * (composition == .spoken ? 0.05 : 0.02))
            // An action word's motion: outside the stage fit, which measures
            // where the stack placed the word, never where it moves to.
            .wordAction(wordAccent, start: token.source.start, end: token.source.end, time: time, size: token.pointSize, glow: colours.glow)
            // Dark leaves the word's label or highlight tile clean.
            .environment(\.lyricActionOnCard, tile != nil)
            .blur(radius: state.pose.blur)
            // The label casts the shadow, not the type printed on it.
            .highlightLayer(token.tile || tile != nil)
            .lyricShadow(0.25, radius: 7, y: 2)
            .layoutValue(key: RollingSlotKey.self, value: state.slot)
            .zIndex(state.focus)
            .accessibilityHidden(state.shown < 0.05)
    }
}

extension SpokenTypographyView {
    /// A word with its reading, each set by the layout's own idea; or the word alone.
    @ViewBuilder
    private func reads(_ token: SpokenTypography.Word, state: RollingTokenState, colours: LyricInkSample, eligibleSince: Double, leaving: Double, @ViewBuilder word: () -> some View) -> some View {
        if let reading = token.reading, let face = token.readingFace, composition == .spoken {
            Spine(gap: token.pointSize * 0.34, mirrored: token.rightToLeft) {
                word()
                SpokenReading(text: reading.text, face: face, ink: colours, start: token.source.start, end: token.source.end, time: time, eligible: eligibleSince, visible: state.visible, still: reduceMotion)
            }
        } else if let reading = token.reading, let face = token.readingFace, composition == .cutout {
            let papers = CutoutPapers.tones(CutoutPapers.label(ink)), side: Double = token.hash % 2 == 0 ? -1 : 1
            Pasted(over: token.tile ? token.pointSize * 0.10 : -token.pointSize * 0.06, down: token.pointSize * (token.tile ? 0.20 : 0.06), mirrored: token.rightToLeft) {
                word()
                CutoutReading(text: reading.text, face: face, ink: colours, paper: papers[1 + Int(token.hash % 2)], onPaper: ink.tileText, start: token.source.start, end: token.source.end, time: time,
                              eligible: eligibleSince, visible: state.visible, leaving: leaving, side: side, papered: token.tile, still: reduceMotion)
            }
        } else {
            word()
        }
    }
}

/// Everything one rolling word does on one frame, worked out in one place
/// so the stage and its tests agree exactly.
struct RollingTokenState {
    let presentation: WordPresentation
    let pose: VCWordPose
    /// Final opacity: reveal, preview and the rank fade together.
    let shown: Double
    /// The rank fade alone.
    var visible = 1.0
    let focus: Double
    let scale: Double
    /// Degrees.
    let angle: Double
    /// `scale` and `angle` as drawn: the word in focus holds them more
    /// strongly at a word presence above 1 (`WordPresence.hold`). The
    /// stack and the stage fit keep `scale` and `angle`.
    var drawScale: Double
    var drawAngle: Double
    /// The entrance turn this unit may make (see `RollingStack.turnLimit`).
    let maxTurn: Double
    let slot: RollingStack.Slot

    @MainActor
    static func make(_ token: SpokenTypography.Word, next: Int?, rank: Double, time: Double,
                     composition: LyricComposition, baseSize: CGFloat, stageWidth: CGFloat, intensity: Double,
                     reduceMotion: Bool, arrival: WordArrival, eligibleSince: Double = -.infinity,
                     highlightOpacity: Double = 0, presence: Double = 1,
                     settings: Settings = .shared, brought: Bool = false, level: Bool = false, tempo: Double = 1) -> RollingTokenState {
        let word = token.source
        let motion = vc_word_motion(WordPresentation.entering(word, at: time, composition: composition, settings: settings), word.start, word.end, token.cadence, .infinity, 0, token.seed,
                                    intensity, reduceMotion ? 1 : 0)
        // (The break before the line brought its first word on: `WordsBrought`.)
        let presentation = brought ? WordPresentation(progress: 1, arrival: 1, opacity: 1, preview: false) : WordPresentation.make(word: word, index: token.index, nextIndex: next,
                                                  time: time, composition: composition, motion: motion,
                                                  eligibleSince: eligibleSince, inRuns: token.parts.count > 1,
                                                  settings: settings, tempo: tempo)
        // The shared rolling styles (`vc_rolling_pose`): 0 Spoken, 2 Cutout
        // (1 was Cascade's).
        let style: Int32 = composition == .spoken ? 0 : 2
        let pose = vc_rolling_pose(style, rank, time - word.start, word.end - word.start,
                                   token.seed, intensity, reduceMotion ? 1 : 0)
        let focus = exp(-rank * rank * 2.4)
        // Hold against the time-based fade while the tile is lit. The
        // stage still fades words as they scroll off the top.
        let visible = max(pose.opacity * recede(rank, composition: composition),
                          highlightOpacity * vc_rolling_rank_opacity(rank))
        let shown = presentation.opacity * (presentation.preview ? 1 : visible)
        // Words with their readings stand level, about one upright line.
        let lean = level ? 0.0 : 1.0
        // Settled words hold still while they are read.
        let drift = vc_idle_drift(token.seed, time, 0)
        // Cutout's collage sits a little left of centre.
        let columnShift: CGFloat = composition == .spoken ? 0 : -stageWidth * 0.16
        let scale = pose.scale * drift.scale
        let angle = pose.angle * lean + drift.angle
        // Word presence: the focus word's pose (its scale's distance from
        // 1, and its angle) held more strongly, eased out with focus so a
        // word stepping back never shrinks or steps. Receding words' blur
        // is unchanged. 1 under Reduce Motion (the caller passes it so).
        let hold = 1 + (WordPresence.hold(reduceMotion ? 1 : presence) - 1) * focus
        let drawScale = WordPresence.about1(pose.scale, hold) * drift.scale
        let drawAngle = pose.angle * lean * hold + drift.angle
        // The entrance's travel, turn and scale are reserved continuously
        // while they unwind (a preview shows the entrance's starting pose,
        // so it needs the most). The room follows the word's steady reveal
        // (`progress`), not its spring: the spring passes its rest and
        // comes back, and the room taken from it -- the size of what is
        // left, whichever side -- turned from shrinking to growing at that
        // moment, jolting every word above on fast lines (27 Nov audit,
        // finding 7). The drawn word still follows its spring.
        let maxTurn = token.turnLimit
        let travel = WordEntrance.transform(progress: presentation.progress, arrival: presentation.progress,
            style: arrival, size: token.pointSize, direction: RollingTokenState.side(token), reduceMotion: reduceMotion,
            // (Its reading beside it does not turn with it: the room is for as much less.)
            maxTurn: min(maxTurn, token.unitTurn))
        // Where the stack puts this word comes from its measured size; the
        // breath and float ride on top as a small lift inside the gap.
        let slot = RollingStack.Slot(rank: rank, scale: scale, angle: angle,
            dx: columnShift + CGFloat(pose.x * lean + drift.x) * baseSize,
            lift: CGFloat(pose.y - vc_rolling_baseline(style, rank) + drift.y) * baseSize,
            entrance: travel.offset, turn: travel.turn, entranceScale: travel.scale,
            tilt: token.tile && !reduceMotion ? 1.2 : 0, shown: shown,
            align: 0)
        return RollingTokenState(presentation: presentation, pose: pose, shown: shown, visible: visible, focus: focus, scale: scale,
                                 angle: angle, drawScale: drawScale, drawAngle: drawAngle, maxTurn: maxTurn, slot: slot)
    }
}

extension RollingTokenState {
    /// Which side a word comes in from: never across its own reading.
    static func side(_ token: SpokenTypography.Word) -> Double { token.readingFace != nil ? (token.rightToLeft ? 1 : -1) : token.hash % 2 == 0 ? 1 : -1 }

    /// Words already sung step back in two tiers, so the word being sung
    /// is plainly the one in front: the last word at about three quarters,
    /// the one before at a little over half. Cutout, whose units are
    /// taller, retires them sooner too, before they reach the top of the
    /// stage. A held highlight is not dimmed (see `make`).
    ///
    /// Each tier is eased (smoothstep over its rank), not a straight ramp
    /// between hard corners: in a fast line the rank is still moving as a
    /// word passes 0, 1 or 2, and a corner there started or stopped its fade
    /// at full speed. The tiers' values at whole ranks are unchanged.
    static func recede(_ rank: Double, composition: LyricComposition) -> Double {
        let back = Easing.smoothstep(rank) * 0.26 + Easing.smoothstep(rank - 1) * 0.16
        guard composition != .spoken else { return 1 - back }
        let retire = composition == .cutout ? Easing.smoothstep((rank - 1.4) / 1.0)
            : Easing.smoothstep((rank - 1.7) / 1.2)
        return (1 - back) * (1 - retire)
    }

    /// A glued run's syllables or characters arriving one by one, as a
    /// scattered run's do: each token's opacity, relative to the run's own,
    /// over its share of the word (see `TokenReveal`). A run of Chinese or
    /// Japanese with no spaces rolls as one word, which appeared whole at
    /// its first character and then showed nothing of what was being sung.
    /// Nil for a single token, and for a Korean word, which shows whole
    /// (`LyricRuns.revealsByPart`).
    @MainActor
    static func partReveal(_ token: SpokenTypography.Word, time: Double, composition: LyricComposition,
                           runOpacity: Double, intensity: Double, reduceMotion: Bool,
                           settings: Settings = .shared, tempo: Double = 1) -> [Double]? {
        guard token.parts.count > 1, token.boundaries.count == token.parts.count + 1,
              LyricRuns.revealsByPart(token.source.text) else { return nil }
        let next = token.parts.firstIndex { $0.start > time }
        return token.parts.enumerated().map { offset, part in
            guard offset > 0 else { return 1 }
            let motion = vc_word_motion(time, part.start, part.end, OrganicMotion.cadence(of: token.parts, at: offset),
                                        .infinity, 0, part.presentationID.visualSeed, intensity, reduceMotion ? 1 : 0)
            let opacity = WordPresentation.make(word: part, index: offset, nextIndex: next, time: time,
                composition: composition, motion: motion, eligibleSince: token.parts[offset - 1].start,
                settings: settings, tempo: tempo).opacity
            return min(1, opacity / max(runOpacity, 0.001))
        }
    }

    /// How far a sweeping colour has run through the word: through a glued
    /// run, each token's own timing over its own letters.
    static func sweep(_ token: SpokenTypography.Word, time: Double) -> Double {
        func progress(_ word: LyricsFetcher.Word) -> Double {
            min(max((time - word.start) / max(word.end - word.start, 0.001), 0), 1)
        }
        guard token.parts.count > 1, token.boundaries.count == token.parts.count + 1 else { return progress(token.source) }
        var total = 0.0
        for (offset, part) in token.parts.enumerated() {
            total += (token.boundaries[offset + 1] - token.boundaries[offset]) * progress(part)
        }
        return min(1, total)
    }
}

/// A rolling word and its reading as one unit: exactly what the stack
/// measures and the stage fits.
struct RollingUnit: View {
    /// How far a Cutout label has turned, in degrees about its middle
    /// (`LabelFlip`): edge on (-90) before its word's onset, turned over
    /// onto the word with its spring (`arrival` to 1.06: a little past,
    /// then back), and on over to +90 as it leaves (`labelLeaving`). With
    /// Reduce Motion it is simply there and fades in with its word.
    static func labelFlip(arrival: Double, leaving: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 0 }
        let arrived = labelPast(max(0, arrival))
        return -90 * (1 - arrived) + 90 * Easing.smoothstep(leaving)
    }

    /// How far past flat the label's spring may carry it: unchanged up to
    /// 3 % past, then easing in towards 6 %. A hard `min` at 6 % stopped a
    /// lively label's turn dead at 5.4 degrees past flat.
    static func labelPast(_ arrival: Double) -> Double {
        let knee = 1.03, most = 1.06
        guard arrival > knee else { return arrival }
        let soft: Double = most - knee
        let past: Double = (arrival - knee) / soft
        return knee + soft * (1 - exp(-past))
    }

    /// A turning label's strength: gone while it is edge on, whole from
    /// about 37° off flat.
    static func labelFlipOpacity(_ degrees: Double) -> Double {
        Easing.smoothstep((cos(degrees * .pi / 180) - 0.2) / 0.6)
    }

    /// Cutout's label at `arrival` and `leaving`: always the word's full
    /// width, turned by `labelFlip` and softened as a highlight leaves.
    static func label(arrival: Double, leaving: Double, pointSize: CGFloat, textSwitch: Double,
                      ink: LyricInkReach, reduceMotion: Bool) -> Tile {
        var tile = Tile(width: 1, pose: .leaving(leaving, reduceMotion: reduceMotion), pointSize: pointSize,
                        textSwitch: textSwitch, ink: ink)
        tile.flip = labelFlip(arrival: arrival, leaving: leaving, reduceMotion: reduceMotion)
        tile.opacity *= labelFlipOpacity(tile.flip)
        return tile
    }

    /// How much of a Cutout label is left as its word steps back from focus:
    /// whole until it is a third of the way to the next rank, gone by then.
    static func labelHold(rank: Double) -> Double {
        1 - Easing.smoothstep((rank - 0.35) / 0.65)
    }

    /// How far a Cutout label has lifted away, 0...1: as its word steps
    /// back (`labelHold`), but never quicker than a highlight leaves
    /// (`LyricHighlightTiming.exitDuration`) from `handover`, the next
    /// word's onset. The stack can step back in a few frames; the label
    /// then took only those frames to go.
    ///
    /// The two are multiplied, not the smaller taken: a `min` switched from
    /// one curve to the other as the label started to leave, and its turn
    /// stuttered (660, 230, 640 degrees a second about 6 degrees from flat;
    /// 27 Nov audit, finding 15). The product is never quicker than either.
    static func labelLeaving(rank: Double, time: Double, handover: Double?) -> Double {
        let stepped = 1 - labelHold(rank: rank)
        guard let handover else { return stepped }
        let exit: Double = LyricHighlightTiming.exitProgress(time - handover)
        return stepped * exit
    }

    /// A label's padding past an unlabelled word's, so a highlight tile
    /// behind any word is the size of a label.
    static let labelReach = CGSize(width: 9, height: 3)

    let token: SpokenTypography.Word
    /// Its layout sets the word's reading beside it, not under it.
    var composition: LyricComposition? = nil
    var colour: Color = .white
    var sung: Color = .white
    var tint: Double = 0
    /// Sung sweep: the word's label text fills in with `tint` too.
    var sweeps = false
    var sweepUnderline: Color?
    var readingColour: Color = .white.opacity(0.7)
    /// The widest a reading may run under its word (a reading of the whole
    /// line hangs under the line's first word) before it wraps.
    var readingWidth: CGFloat?
    /// A glued run's tokens arriving one by one (`RollingTokenState.partReveal`).
    var reveal: [Double]?
    /// Its reading filling in with them (`LyricReadingInk.shareOpacities`).
    var readingReveal: [Double]?
    /// The cutout tile behind the unit, if any, and the colour the word and
    /// its reading take where the tile has pressed in.
    var tile: Tile?
    var tileText: Color = .white
    /// The word's symbol (`WordAccentPlan`): beside the word from its first
    /// frame, so the stack measures it, shown at `symbolOpacity`.
    var symbol: String? = nil
    var symbolOpacity = 0.0
    /// PREVIEW: the symbol's entrance (`WordSymbolView.elapsed`, `.action`).
    var symbolElapsed: Double? = nil
    var symbolAction: WordAction? = nil
    /// When its letters are in, if they come in one by one.
    var lettersIn: Double? = nil
    /// How strongly the word is there, for a break that takes it over.
    var shown = 1.0
    /// The label's paper.
    var paperColour: OKLab? = nil
    @Environment(\.lyricVoice) private var voice
    @Environment(\.wordsResting) private var resting

    /// Cutout's label, or the tile "Cutout · Highlight" presses in behind a
    /// sung word.
    struct Tile: Equatable {
        /// How far it has pressed in from the word's leading edge, 0...1.
        var width: CGFloat
        var opacity: Double
        /// How far it reaches past the unit on each side.
        var reach: CGSize = .zero
        /// How far the word's letters reach past its line box, added above
        /// and below (`LyricInkReach`).
        var ink = LyricInkReach.none
        /// The tile's reach above and below the unit.
        var top: CGFloat { reach.height + ink.top }
        var bottom: CGFloat { reach.height + ink.bottom }
        /// The opacity at which the word on it changes colour (`LyricHighlight.textSwitch`).
        var textSwitch = 0.4
        /// While it leaves (`LyricHighlightTiming.Pose`): how much of the
        /// colour set on it the word still shows comes from `leaving`, and
        /// the tile shrinks to `scale` and softens by `blur` points.
        var leaving = 0.0
        var scale: CGFloat = 1
        var blur: CGFloat = 0
        /// A Cutout label's turn about its middle, in degrees (`labelFlip`).
        var flip = 0.0

        init(width: CGFloat, opacity: Double, reach: CGSize = .zero, textSwitch: Double = 0.4) {
            self.width = width; self.opacity = opacity; self.reach = reach; self.textSwitch = textSwitch
        }

        /// A tile at `pose`'s strength, shrink and softness; a label's
        /// strength is its hold and its own press `width`.
        init(width: CGFloat, pose: LyricHighlightTiming.Pose, pointSize: CGFloat, reach: CGSize = .zero,
             textSwitch: Double, ink: LyricInkReach = .none) {
            self.init(width: width, opacity: pose.opacity, reach: reach, textSwitch: textSwitch)
            self.ink = ink
            leaving = pose.leaving
            scale = CGFloat(pose.scale)
            blur = CGFloat(pose.blur) * pointSize
        }

        /// How much of the colour set on the tile the word shows.
        var textOpacity: Double {
            LyricHighlightTiming.Pose(opacity: opacity, width: Double(width), leaving: leaving)
                .textOpacity(switchAt: textSwitch)
        }
    }

    var body: some View {
        if let tile, tile.opacity > 0.001 {
            // On the tile the word takes the colour set on it -- only as far
            // as the tile has pressed in, so no letter is ever left in dark
            // ink past its edge.
            content(colour: colour, sung: sung, tint: tint, reading: readingColour, says: true)
                .overlay {
                    // Sung sweep: faint on the label until the sweep crosses it.
                    content(colour: sweeps ? tileText.opacity(LyricHighlight.unsweptText) : tileText,
                            sung: tileText, tint: sweeps ? tint : 0,
                            reading: tileText.opacity(LyricHighlight.readingOpacity))
                        .environment(\.lyricLivelyParticles, false)
                        .mask { TileMask(tile: tile, rightToLeft: token.rightToLeft) }
                }
        } else {
            content(colour: colour, sung: sung, tint: tint, reading: readingColour, says: true)
        }
    }

    /// The word as a break finds it (`WordsRestView`), its label with it.
    private func place() -> SaysWhere.Set {
        let pad = token.tile ? Self.tilePadding(token.pointSize) : .zero, size = token.pointSize
        let type = token.face.map { LooseType.set(token.source.text, $0) }
        let line = token.face.map { LooseType.line(token.source.text, $0) } ?? (up: size, down: size * 0.2)
        let paper = tile.flatMap { tile -> (box: CGRect, colour: OKLab)? in
            guard tile.opacity > 0.5, let paperColour else { return nil }
            let box = CGRect(x: -pad.width - tile.reach.width, y: -line.up - pad.height - tile.top, width: CGFloat(type?.advance ?? 1) * size + 2 * (pad.width + tile.reach.width),
                             height: line.up + line.down + 2 * pad.height + tile.top + tile.bottom)
            return (CGRect(x: box.minX / size, y: box.minY / size, width: box.width / size, height: box.height / size), paperColour)
        }
        return .init(text: token.source.text, face: token.face ?? NSFont.boldSystemFont(ofSize: size) as CTFont, size: size, colour: sweeps ? sung : colour, waiting: colour, opacity: shown, paper: paper, voice: voice)
    }

    private func content(colour: Color, sung: Color, tint: Double, reading: Color, says: Bool = false) -> some View {
        VStack(spacing: token.pointSize * 0.02) {
            HStack(spacing: token.pointSize * WordSymbolMark.gap) {
                RollingWordText(text: token.source.text, font: token.font, colour: colour, sung: sung, tint: tint,
                                rightToLeft: token.rightToLeft)
                    .modifier(LyricSweepUnderline(colour: sweepUnderline, progress: tint, rightToLeft: token.rightToLeft))
                    .modifier(TokenReveal(boundaries: token.boundaries, opacities: reveal, rightToLeft: token.rightToLeft))
                    .modifier(OptionalSaysWhere(says: says, acts: laterOf(symbolAction.map { token.source.start + LivelyAction.duration($0, hold: token.source.end - token.source.start) }, lettersIn), first: token.source.start, last: token.source.end) { place() })
                if let symbol {
                    WordSymbolView(symbol: symbol, size: token.pointSize, rest: colour, sung: sung, tint: tint,
                                   opacity: symbolOpacity * (resting?.aside ?? 1), elapsed: symbolElapsed, action: symbolAction)
                }
            }
            // A word with a symbol keeps its own width, never wrapping to fit it.
            .fixedSize(horizontal: symbol != nil, vertical: false)
            if composition == nil, let reading = token.reading?.revealing(readingReveal).tinted(reading) {
                if let readingWidth { reading.wrapping(at: readingWidth) } else { reading }
            }
        }
        .padding(.horizontal, token.tile ? Self.tilePadding(token.pointSize).width : 2)
        .padding(.vertical, token.tile ? Self.tilePadding(token.pointSize).height : 0)
    }

    /// A Cutout label's padding around its word: in proportion to the
    /// type, so a label on a large stage is not a tight sliver.
    static func tilePadding(_ pointSize: CGFloat) -> CGSize {
        CGSize(width: max(11, pointSize * 0.26), height: max(3, pointSize * 0.08))
    }

    /// Where a unit's tile has pressed in, at its strength.
    private struct TileMask: View {
        let tile: Tile
        let rightToLeft: Bool

        var body: some View {
            GeometryReader { proxy in
                let full = CGRect(x: -tile.reach.width, y: -tile.top,
                                  width: proxy.size.width + 2 * tile.reach.width,
                                  height: proxy.size.height + tile.top + tile.bottom)
                let pressed = full.width * min(1, max(0, tile.width))
                // A turning label (`LabelFlip`) lights the letters, the
                // reading under them included, only where it covers them.
                Rectangle()
                    .frame(width: pressed, height: full.height)
                    .modifier(LabelFlip(degrees: tile.flip))
                    .position(x: (rightToLeft ? full.maxX - pressed : full.minX) + pressed / 2, y: full.midY)
                    .opacity(tile.textOpacity)
            }
        }
    }
}

/// Where each word of a rolling stage sits, stacked by the size it takes.
///
/// Places used to come from a fixed spacing per rank -- about 1.2 em
/// between neighbours. A word with its reading under it is close to twice
/// that tall, so the next-word preview and the words fading out ran into the
/// word being sung. Each word is now measured -- reading, label tile, scale
/// and tilt included -- and neighbours are spaced by their real extents plus
/// a gap, so no two can meet at any size or in any face.
enum RollingStack {
    static let space = "LunalyrRollingStage"

    struct Slot: Equatable {
        /// Continuous. 0 is the word in focus; older words (positive) stack
        /// above it, words still to come (negative) below.
        var rank: Double = 0
        var scale: Double = 1
        /// Degrees.
        var angle: Double = 0
        /// Horizontal place relative to the stage's anchor.
        var dx: CGFloat = 0
        /// Breath and float: small, and well inside the gap.
        var lift: CGFloat = 0
        /// The entrance still to unwind: travel (points), turn (degrees,
        /// signed) and scale, as `WordEntrance.transform` draws them.
        var entrance: CGSize = .zero
        var turn: Double = 0
        var entranceScale: CGFloat = 1
        /// A Cutout label's own tilt, in degrees.
        var tilt: Double = 0
        /// How visible the unit is; not used for placement.
        var shown = 1.0
        /// Which edge sits on the anchor's column: 0 centres the unit, 1
        /// puts its leading (left) edge there, -1 its right edge.
        var align: CGFloat = 0
    }

    /// The largest entrance turn for a unit, in degrees: the ends of the
    /// label may swing by at most about a third of its height. A unit no
    /// wider than about three times its height -- a short word -- keeps the
    /// full 12 degrees; longer words turn less (a seven-letter word about
    /// 10), and a glued phrase or a long Replace run only a few, which reads
    /// the same and needs far less room. Estimated from the text, so it is
    /// known before layout; worked out once per word (`SpokenTypography`),
    /// and the stack and the drawing use the same value.
    static func turnLimit(text: String, reading: String?, pointSize: CGFloat, tile: Bool) -> Double {
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            text.unicodeScalars.reduce(0) { total, scalar in
                total + size * (scalar.value >= 0x1100 ? 1.0 : 0.6)
            }
        }
        let readingWidth = reading.map { width($0, pointSize * 0.56) } ?? 0
        let unitWidth = max(width(text, pointSize), readingWidth) + (tile ? 2 * RollingUnit.tilePadding(pointSize).width : 4)
        let unitHeight = pointSize * 1.3 + (reading == nil ? 0 : pointSize * 0.75)
        let ratio = min(1, 0.6 * unitHeight / max(1, unitWidth))
        return min(12, asin(ratio) * 180 / .pi)
    }

    /// The height a unit can take: its scale and tilt, the entrance's turn
    /// and scale (taken at their worst), and room on both sides for the
    /// travel still to come. Every term shrinks continuously as the
    /// entrance lands, so neighbours ease back together rather than snap.
    static func extent(_ size: CGSize, _ slot: Slot) -> CGFloat {
        let radians = min(90, abs(slot.angle) + abs(slot.turn) + slot.tilt) * .pi / 180
        let rotated = size.height * CGFloat(abs(cos(radians))) + size.width * CGFloat(abs(sin(radians)))
        return rotated * CGFloat(max(0, slot.scale)) * max(1, slot.entranceScale) + 2 * abs(slot.entrance.height)
    }

    /// Centres for every unit. Units are ordered by
    /// rank and spaced by half of each neighbour's extent plus `gap`; the
    /// stack is then shifted so that rank 0 falls on `anchor`. Positions are
    /// continuous in rank, so the stage still rolls smoothly.
    static func centres(sizes: [CGSize], slots: [Slot], anchor: CGPoint, gap: CGFloat) -> [CGPoint] {
        var result = [CGPoint](repeating: anchor, count: slots.count)
        let members = slots.indices.sorted { slots[$0].rank > slots[$1].rank }
        guard let first = members.first, let last = members.last else { return result }
        var stack = [CGFloat](repeating: 0, count: members.count)
        for k in members.indices.dropFirst() {
            stack[k] = stack[k - 1] + (extent(sizes[members[k - 1]], slots[members[k - 1]])
                + extent(sizes[members[k]], slots[members[k]])) / 2 + gap
        }
        let origin: CGFloat
        if let k = members.indices.dropLast().first(where: { slots[members[$0]].rank >= 0 && slots[members[$0 + 1]].rank <= 0 }) {
            let upper = slots[members[k]].rank, lower = slots[members[k + 1]].rank
            let share = upper - lower > 1e-9 ? upper / (upper - lower) : 0
            origin = stack[k] + CGFloat(share) * (stack[k + 1] - stack[k])
        } else if slots[first].rank < 0 {
            // Nothing sung yet: the first word waits below the anchor at
            // its plain height -- there is nothing above it to clear.
            var plain = slots[first]
            plain.entrance = .zero; plain.turn = 0; plain.entranceScale = 1; plain.tilt = 0
            origin = CGFloat(slots[first].rank) * (extent(sizes[first], plain) + gap)
        } else {
            // Only older words: the anchor is below the last of them.
            origin = stack[members.count - 1] + CGFloat(slots[last].rank) * (extent(sizes[last], slots[last]) + gap)
        }
        for (k, member) in members.enumerated() {
            let flush = slots[member].align * sizes[member].width * CGFloat(max(0, slots[member].scale)) / 2
            result[member] = CGPoint(x: anchor.x + slots[member].dx + flush,
                                     y: anchor.y + stack[k] - origin + slots[member].lift)
        }
        return result
    }
}

struct RollingSlotKey: LayoutValueKey {
    static let defaultValue = RollingStack.Slot()
}

/// Measures every rolling word -- with its reading and label -- and places
/// it where `RollingStack` says.
struct RollingStackLayout: Layout {
    let anchor: CGPoint
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let slots = subviews.map { $0[RollingSlotKey.self] }
        let centres = RollingStack.centres(sizes: sizes, slots: slots, anchor: anchor, gap: gap)
        for (subview, centre) in zip(subviews, centres) {
            subview.place(at: CGPoint(x: bounds.minX + centre.x, y: bounds.minY + centre.y),
                          anchor: .center, proposal: .unspecified)
        }
        Self.recorder?(zip(zip(sizes, slots), centres).map { RollingStack.Placed(size: $0.0, slot: $0.1, centre: $1) })
    }

    /// Tests watch what the real layout placed. Never set in the app.
    nonisolated(unsafe) static var recorder: (([RollingStack.Placed]) -> Void)?
}

extension RollingStack {
    /// The fit the stage applies to a placed unit (see `WordStageFit`), with
    /// the same inputs the unit's view uses.
    static func fit(size: CGSize, slot: Slot, centre: CGPoint, stage: CGSize, margin: CGFloat,
                    marginY: CGFloat? = nil) -> CGFloat {
        let envelope = CGSize(width: size.width + 2 * abs(slot.entrance.width),
                              height: size.height + 2 * abs(slot.entrance.height))
        return WordStageFit.scale(ink: envelope, stage: stage, centre: centre,
            scale: slot.scale * max(1, Double(slot.entranceScale)),
            angle: abs(slot.angle) + abs(slot.turn) + slot.tilt, margin: margin, marginY: marginY)
    }

    /// One unit as the layout placed it.
    struct Placed {
        let size: CGSize
        let slot: Slot
        let centre: CGPoint
        /// The stage fit `WordStageFit` applies on top, when known.
        var fit: CGFloat = 1

        /// The unit as drawn: rotated by its tilt and the entrance's turn,
        /// scaled by its own and the entrance's scale, and moved by the
        /// entrance's remaining travel (under the stage's scale).
        var box: CGRect {
            let radians = min(90, abs(slot.angle + slot.turn) + slot.tilt) * .pi / 180
            let cosine = CGFloat(abs(cos(radians))), sine = CGFloat(abs(sin(radians)))
            let scale = CGFloat(slot.scale) * slot.entranceScale * fit
            let width = (size.width * cosine + size.height * sine) * scale
            let height = (size.height * cosine + size.width * sine) * scale
            let x = centre.x + slot.entrance.width * CGFloat(slot.scale) * fit
            let y = centre.y + slot.entrance.height * CGFloat(slot.scale) * fit
            return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
        }
    }
}

/// One rolling word, with the ink's colour running through it as it is sung.
private struct RollingWordText: View {
    let text: String
    let font: Font
    let colour: Color
    let sung: Color
    let tint: Double
    let rightToLeft: Bool
    /// PREVIEW: a lively action word's letters (`LivelyGlyphHook`).
    @Environment(\.lyricLivelyGlyphs) private var lively
    @Environment(\.lyricVoice) private var voice

    var body: some View {
        ZStack {
            if tint < 1 {
                Text(text).font(font).foregroundStyle(colour)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(LivelyGlyphHook(particles: true))
            }
            if tint > 0 {
                Text(text).font(font).foregroundStyle(sung)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                    .modifier(LivelyGlyphHook(particles: tint >= 1, sweep: tint >= 1 ? nil : tint))
                    .modifier(EntranceSweep(progress: tint, rightToLeft: rightToLeft, feather: LyricSweepMask.colourFeather,
                                            active: lively != nil || voice != nil, pad: lively.map { $0.size * 2.5 } ?? (voice?.size ?? 0) * 0.4))
            }
        }
    }
}


/// Cutout's label turning over like a flap, about the line across its
/// middle, `degrees` from flat. Its perspective is measured on its own
/// height, so a label with a reading under its word, or a script that
/// reaches high and low (`LyricInkReach`), turns as a taller card and its
/// near edge swells as much as a short one's; a long word's label does
/// not flatten out as SwiftUI's own 3D rotation (measured on the longer
/// side) would make it. The letters' colour on the label is masked by the
/// same turn (`RollingUnit.TileMask`).
struct LabelFlip: GeometryEffect {
    var degrees: Double
    /// The eye's distance from the label, in label heights.
    static let distance: CGFloat = 2.4

    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    /// The furthest it is drawn turned: exactly edge on (90 degrees) the
    /// projection has no area and cannot be inverted.
    static let steepest = 89.5

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard abs(degrees) > 0.01, size.height > 0 else { return ProjectionTransform() }
        let drawn: Double = min(Self.steepest, max(-Self.steepest, degrees))
        var turn = CATransform3DIdentity
        turn.m34 = -1 / (Self.distance * size.height)
        turn = CATransform3DRotate(turn, CGFloat(drawn * .pi / 180), 1, 0, 0)
        let toMiddle = CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0)
        let back = CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0)
        return ProjectionTransform(CATransform3DConcat(CATransform3DConcat(toMiddle, turn), back))
    }
}
