import SwiftUI

// Word by word in Hinge and Carousel. They kept every word
// that was still to come on the stage, whatever "Reveal sung words" and
// "Faint next-word preview" said, and brought words in their own way,
// whatever entrance was chosen (the owner, 24 Dec 2026: they "should animate
// differently when word by word animation is on with word preview").
//
// Reveal off: the whole line is there, faint until it is sung. Reveal on: a
// word is not there until it is sung, and then makes the chosen entrance
// where the layout has put it. With the preview, the next word (only) waits
// there faintly, and makes its entrance from that.

extension StageLyricView {
    /// What the settings ask for on this line.
    struct WordByWord {
        /// Words show as they are sung.
        var reveals: Bool
        /// The next one waits faintly.
        var previews: Bool
        /// An entrance of the viewer's own, rather than the layout's.
        var chosen: Bool
        /// The words make their entrances where the layout stands: it does
        /// not swing in under them as well.
        var stands: Bool { reveals && (previews || chosen) }
    }

    /// (A line timed only as a whole has no words to bring in one by one.)
    func wordByWord(_ runs: [StageRun]) -> WordByWord {
        guard !StagePhrases.looksLineTimed(runs), settings.revealsWords(in: composition) else {
            return WordByWord(reveals: false, previews: false, chosen: false)
        }
        let arrival = settings.arrival(in: composition)
        return WordByWord(reveals: true, previews: settings.previewsNextWord(in: composition),
                          chosen: arrival != .automatic && arrival != .cutoutHighlight)
    }

    /// The time a word's chosen entrance is at, at the speed set for it.
    func entering(_ run: StageRun) -> Double { LyricTempo.entering(time, from: run.start - StageMotion.lead, speed: settings.entranceSpeed(in: composition)) }

    /// One word on this frame.
    struct WordShown {
        /// How strongly it is there.
        var opacity = 1.0
        /// Its share of its strength before it is sung (`waitingText`).
        var waiting: Double
        /// Its letters' entrance, or the whole word's.
        var letters: LetterEntrance? = nil
        var pose: WordEntrance.Transform? = nil
        /// How much of its reading is there: it stands still under the
        /// word's place, so it comes once the word has all but landed.
        var reading = 1.0
    }

    /// `waiting`: how strongly the layout shows a word still to come when the
    /// whole line is there.
    func wordShown(_ index: Int, of runs: [StageRun], mode: WordByWord, waiting: Double, size: CGFloat) -> WordShown {
        guard mode.reveals, runs.indices.contains(index) else { return WordShown(waiting: waiting) }
        let run = runs[index]
        let word = LyricsFetcher.Word(text: run.text, start: run.start - StageMotion.lead, end: run.end)
        // The first word may wait from when the last word before it is sung.
        let since = index > 0 ? runs[index - 1].start - StageMotion.lead : carry?.incoming?.boundary.lastOnset ?? -.infinity
        let shown = WordPresentation.make(word: word, index: index, nextIndex: time >= since ? runs.firstIndex { $0.start - StageMotion.lead > time } : nil,
                                          time: time, composition: composition, eligibleSince: since, inRuns: run.parts.count > 1, settings: settings, tempo: tempo)
        var result = WordShown(opacity: shown.opacity, waiting: run.parts.count > 1 ? 0.5 : 1)
        guard !reduceMotion, shown.opacity > 0 else { return result }
        // With none chosen it rises a little into its place.
        let own: WordArrival? = mode.chosen || tiled(run) ? nil : .lift
        guard mode.chosen || own != nil else { return result }
        if let letters = enteringLetters(run, size: size, previewed: mode.previews, own: own) {
            result.letters = letters
            result.reading = Self.readingLands(run.start, at: time)
            if !mode.previews { result.opacity = 1 }
        } else {
            let arrival = own ?? settings.arrival(in: composition, for: LyricsFetcher.Word(text: run.text, start: run.start, end: run.end))
            // (Its letters have made it already.)
            guard !LetterEntrance.applies(arrival, text: run.text, whole: moves(run) || tiled(run)) else { return result }
            result.pose = Self.chosenEntrance(arrival, progress: StageMotion.arrival(run.start, at: entering(run)), size: size,
                                              side: run.id.isMultiple(of: 2) ? 1 : -1, reduceMotion: false)
            result.reading = Self.readingLands(run.start, at: time)
        }
        return result
    }
    static func readingLands(_ start: Double, at time: Double) -> Double { Easing.smoothstep((time - start - 0.08) / 0.2) }
}

extension View {
    /// A word of these layouts at its place in its entrance.
    func stageEntrance(_ shown: StageLyricView.WordShown) -> some View {
        let pose = shown.pose
        return environment(\.lyricEntrance, shown.letters)
            .rotation3DEffect(.degrees(pose?.fold ?? 0), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .rotationEffect(.degrees(pose?.turn ?? 0), anchor: .bottom)
            .scaleEffect(pose?.scale ?? 1)
            .offset(pose?.offset ?? .zero)
            .opacity(shown.opacity)
    }
}

private struct StageLettersKey: EnvironmentKey { static let defaultValue: StageLetters? = nil }
extension EnvironmentValues {
    /// Where the layout puts each letter, for an entrance they make there.
    var lyricStageLetters: StageLetters? {
        get { self[StageLettersKey.self] }
        set { self[StageLettersKey.self] = newValue }
    }
}
