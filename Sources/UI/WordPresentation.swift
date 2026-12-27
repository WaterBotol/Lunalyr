import Foundation

struct TimedWordKey: Hashable {
    let text: String
    let start: Double
    let end: Double
    var visualSeed: UInt64 {
        text.utf8.reduce(LyricTempo.original(start).bitPattern ^ 1469598103934665603) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
    init(_ word: LyricsFetcher.Word) { text = word.text; start = word.start; end = word.end }
}
extension LyricsFetcher.Word {
    var presentationID: TimedWordKey { TimedWordKey(self) }
}

/// Where "Below lyrics" draws a line's readings: under each word they read
/// (`match`), or, for a reading that cannot be split by word, once under the
/// whole line (`line`).
enum LyricReadingPairs {
    static func isDistinct(_ reading: String, from lyric: String) -> Bool {
        func key(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
                .filter { $0.isLetter || $0.isNumber }
        }
        let readingKey = key(reading)
        return !readingKey.isEmpty && readingKey != key(lyric)
    }

    static func match(_ readings: [LyricsFetcher.Word]?, to words: [LyricsFetcher.Word]) -> [TimedWordKey: String] {
        guard let readings, readings.count == words.count else { return [:] }
        var result: [TimedWordKey: String] = [:]
        for (word, reading) in zip(words, readings) where isDistinct(reading.text, from: word.text) {
            result[word.presentationID] = reading.text
        }
        return result
    }

    /// The same for a line set in runs (`glue`, see `LyricRuns`): a glued
    /// run is one word on screen, so its reading is written once, on the
    /// run's first token, spaced by phrase (`LyricRuns.reading`). Joining
    /// the tokens' readings as they came ran a run's phrases together
    /// ("kyoumo" under 今日も, "bàntiānshàng" under 半天上).
    static func match(_ readings: [LyricsFetcher.Word]?, to words: [LyricsFetcher.Word],
                      glue: [Bool]) -> [TimedWordKey: String] {
        guard glue.contains(true) else { return match(readings, to: words) }
        guard let readings, readings.count == words.count else { return [:] }
        var timed: [TimedWordKey: LyricsFetcher.Word] = [:]
        for (word, reading) in zip(words, readings) where timed[word.presentationID] == nil {
            timed[word.presentationID] = reading
        }
        let visible = LyricRuns.visible(words, glue: glue)
        var result: [TimedWordKey: String] = [:]
        for range in LyricRuns.ranges(visible.glue, count: visible.words.count) {
            let tokens = visible.words[range]
            guard let first = tokens.first else { continue }
            if range.count == 1 {
                if let reading = timed[first.presentationID], isDistinct(reading.text, from: first.text) {
                    result[first.presentationID] = reading.text
                }
            } else if let reading = LyricRuns.reading(of: tokens, readings: timed) {
                result[first.presentationID] = reading
            }
        }
        return result
    }

    /// For the stage layouts, which reveal a run part by part as it is sung:
    /// each token's own share of its run's reading, led by a space where a
    /// new phrase starts inside the run (the rule `LyricRuns.reading` uses).
    /// The parts of a run written together read as the run's reading, and
    /// each part's share can show with that part.
    static func parts(_ readings: [LyricsFetcher.Word]?, to words: [LyricsFetcher.Word],
                      glue: [Bool]) -> [TimedWordKey: String] {
        guard let readings, readings.count == words.count else { return [:] }
        var result: [TimedWordKey: String] = [:]
        for range in LyricRuns.ranges(glue, count: words.count) {
            var shares: [(key: TimedWordKey, text: String)] = []
            var phrase: (start: Double, end: Double)?
            var previous: LyricsFetcher.Word?
            var reads = false
            for index in range {
                let token = words[index], reading = readings[index]
                defer { previous = token }
                let piece = reading.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let own = (start: reading.start, end: reading.end)
                let continues = phrase.map { $0.start == own.start && $0.end == own.end } ?? true
                phrase = own
                guard !piece.isEmpty else { continue }
                if isDistinct(piece, from: token.text) { reads = true }
                let spaced = !shares.isEmpty && !continues
                    && (LyricRuns.writtenWithoutSpaces(token.text) || previous.map { LyricRuns.writtenWithoutSpaces($0.text) } == true)
                shares.append((token.presentationID, (spaced ? " " : "") + piece))
            }
            guard reads else { continue }
            for share in shares where result[share.key] == nil { result[share.key] = share.text }
        }
        return result
    }

    /// `parts` over the tokens a line actually draws (`LyricRuns.visible`),
    /// for the layouts that set a line by those runs (Scattered, the rolling
    /// stages, lyric cards). A glued run's
    /// shares written together read exactly as `match` writes the run's
    /// reading on its first token, so the run reads as before; each share
    /// can now show as its own token is sung (`LyricReadingInk.Share`).
    static func shares(_ readings: [LyricsFetcher.Word]?, to words: [LyricsFetcher.Word],
                       glue: [Bool]) -> [TimedWordKey: String] {
        guard let readings, readings.count == words.count else { return [:] }
        guard glue.contains(true) else { return match(readings, to: words) }
        let kept = words.indices.filter { LyricRuns.isVisible(words[$0].text) }
        let visible = LyricRuns.visible(words, glue: glue)
        return parts(kept.map { readings[$0] }, to: visible.words, glue: visible.glue)
    }

    /// A saved or source reading that could not be split by word, which
    /// `match` places under no word: it is drawn once under the whole line.
    /// Nil when the readings are drawn word by word, and when not "Below
    /// lyrics" ("Replace lyrics" already sets such a reading in the line's
    /// place).
    static func line(_ readings: [LyricsFetcher.Word]?, for line: LyricsFetcher.Line,
                     display: RomanizationOptions.Display) -> String? {
        guard display == .below, let readings, readings.count != line.words.count else { return nil }
        guard let reading = LyricRomanizer.lineReading(readings, for: line),
              isDistinct(reading, from: line.text) else { return nil }
        return reading
    }

    /// For a rolling stage, which sets words one at a time with no line of
    /// their own: the readings by word (by run, given the line's `glue`,
    /// each token keeping its share, see `shares`), and a reading of the
    /// whole line under the line's first word, arriving with it.
    static func rolling(_ readings: [LyricsFetcher.Word]?, for line: LyricsFetcher.Line,
                        glue: [Bool] = []) -> [TimedWordKey: String] {
        guard let whole = self.line(readings, for: line, display: .below) else {
            return shares(readings, to: line.words, glue: glue)
        }
        guard let first = line.words.first(where: { LyricRuns.isVisible($0.text) }) else { return [:] }
        return [first.presentationID: whole]
    }
}

/// A line's entrance and exit. Line-only lyrics animate as one phrase from
/// these; word-timed lines take their entrance from here and hand the exit
/// to their words, which leave one by one from `exitStart`.
struct LyricPhraseTiming {
    /// Monotone 0...1 entrance, for opacity.
    let progress: Double
    /// The same entrance as a spring, for movement: it can overshoot a
    /// touch and settle instead of stopping dead.
    let arrival: Double
    /// Monotone 0...1 exit of the phrase as a whole.
    let exit: Double
    /// When the line starts to leave.
    let exitStart: Double
    var presence: Double { progress * (1 - exit) }

    /// How far through a line-only lyric the sweep is: across the line,
    /// or, for the last line or one before a long break, only across the time
    /// its estimated words were given (`LyricsFetcher.estimatedSweepEnd`),
    /// not a window that runs on through a break or the end of the song.
    static func sweep(of line: LyricsFetcher.Line, at time: Double) -> Double {
        let end = line.wordTimed ? line.end : LyricsFetcher.estimatedSweepEnd(of: line)
        return min(1, max(0, (time - line.start) / max(0.001, end - line.start)))
    }

    static let exitDuration = WallpaperMotion.lineExit
    /// From `exitStart` until the last, most staggered word has gone.
    static let exitSpan = WallpaperMotion.exitSpan

    /// `heldUntil`: a carrying stage line held until its hand-over to the
    /// next line (`StageCarry.heldUntil`); it leaves no earlier than that.
    /// `leavesBy`: the latest the line may start to leave, whatever else it
    /// is held for (`LyricLayer.stageClearance`).
    /// `speed`: how fast its entrance plays (`Settings.entranceSpeed`), for a line that enters as one.
    init(line: LyricsFetcher.Line, nextStart: Double, time: Double, heldUntil: Double? = nil, leavesBy: Double? = nil, speed: Double = 1) {
        let duration = max(0, min(line.end, nextStart) - line.start)
        let attack = line.wordTimed ? WallpaperMotion.lineAttack : min(0.32, max(0.12, duration * 0.18))
        let since = LyricTempo.entering(time, from: line.start, speed: speed) - line.start
        progress = vc_settle(since, attack)
        let seed = Self.timeSeed(line.start) ^ 0x51ED_C0DE
        arrival = vc_spring_step(since,
            VCSpring(omega: 3.36 / max(0.14, attack * 1.6), zeta: 0.82 + 0.06 * vc_jitter(seed, 1)))
        exitStart = min(Self.exitStart(of: line, nextStart: nextStart, heldUntil: heldUntil), leavesBy ?? .infinity)
        exit = vc_settle(time - exitStart, Self.exitDuration)
    }

    /// A seed from a time, by the millisecond. Never traps: a time too large
    /// for 64 bits (a malformed source's) or not a number gives 0 instead.
    static func timeSeed(_ seconds: Double) -> UInt64 {
        UInt64(bitPattern: Int64(exactly: (LyricTempo.original(seconds) * 1000).rounded()) ?? 0)
    }

    /// A line starts to leave a quarter second before the next one, so the
    /// two are not both mostly visible in the middle of the stage -- but
    /// never before its own last word has been sung.
    static func exitStart(of line: LyricsFetcher.Line, nextStart: Double, heldUntil: Double? = nil) -> Double {
        let lastWordEnd = line.words.map(\.end).max() ?? -.infinity
        let own = max(lastWordEnd + 0.10, min(line.end + 0.12, nextStart - 0.25))
        return max(own, heldUntil ?? -.infinity)
    }

    /// The longest a line still being sung keeps the stage once the next
    /// line has started.
    static let longestHold = 4.0

    /// When line `row` hands over to the next: as the next line starts --
    /// unless `row` is a duet part or an ad-lib whose words are still being
    /// sung then (TTML, Lyrics+ and YRC keep overlapping lines), which
    /// stays until its own last word ends, at most `longestHold` later.
    /// Exiting at the next line's start cut such a line off mid-word and
    /// never showed its later words. Line-only lyrics, which never overlap,
    /// hand over at the next line's start as before.
    static func handOver(after row: Int, in lines: [LyricsFetcher.Line]) -> Double {
        guard lines.indices.contains(row) else { return .infinity }
        guard row + 1 < lines.count else { return lines[row].end + 0.8 }
        let next = lines[row + 1].start
        guard let end = LyricLineIndex.heldEnd(after: row, in: lines) else { return next }
        return min(end, next + longestHold)
    }

    /// Whether line `row` is still on the stage, held, after the next line
    /// has started.
    static func isHeld(_ row: Int, in lines: [LyricsFetcher.Line]) -> Bool {
        lines.indices.contains(row + 1) && handOver(after: row, in: lines) > lines[row + 1].start
    }

    /// How long a line in `composition` takes to leave once its exit has
    /// begun. Hinge's last faces are still folding back over the wheel after
    /// the other layouts' exits are done.
    static func exitSpan(for composition: LyricComposition) -> Double {
        composition == .hinge ? 1.0 : exitSpan
    }

    /// Whether an earlier line still has words on their way out.
    static func stillLeaving(_ line: LyricsFetcher.Line, nextStart: Double, time: Double,
                             span: Double = exitSpan, heldUntil: Double? = nil) -> Bool {
        time < exitStart(of: line, nextStart: nextStart, heldUntil: heldUntil) + span
    }

    static func firstWordOnset(of line: LyricsFetcher.Line) -> Double? {
        guard !line.isInstrumental else { return nil }
        // (The dots of a break are a line too: without an onset it had none before it and none after, and no layout handed over to them.)
        if line.isRest { return line.start }
        guard let first = line.words.first(where: { $0.text.contains { $0.isLetter || $0.isNumber } }) else { return nil }
        return line.wordTimed ? first.start : line.start
    }

    /// Keep rolling words inside their contiguous run of real word timing.
    /// Looks back far enough that words still fading out (up to about four
    /// ranks) are never cut when the active line changes; words that ended
    /// long ago are dropped by the window itself.
    static func rollingRange(around index: Int, lines: [LyricsFetcher.Line]) -> ClosedRange<Int> {
        var first = index, last = index
        while first > max(0, index - 4), lines[first - 1].wordTimed { first -= 1 }
        if last + 1 < lines.count, lines[last + 1].wordTimed { last += 1 }
        return first...last
    }
}

struct WordPresentation: Equatable {
    /// Monotone 0...1 reveal: opacity, blur, masks.
    var progress: Double
    /// The word's spring, for travel and scale. Can pass 1 and settle back.
    var arrival: Double
    var opacity: Double
    var preview: Bool
    /// `eligibleSince` is when this word could first be previewed: the
    /// onset of the word before it, or when its line's preview was allowed.
    /// The preview ramps in from then, so it never appears part-way up.
    /// `inRuns`: the word is a run of a script written without spaces, as
    /// its layout sets it (a bubble's 夕焼けの帰り道, a rolling 窓辺に). It is
    /// previewed though it reads as more than one word: counted as a phrase,
    /// most of a Japanese song, and its romanisation, had no preview.
    /// `motion`: the word's own at `time`, as far as its entrance has got
    /// (`entering`). `tempo`: how fast the clock is that `time` is by (`LyricTempo`).
    @MainActor
    static func make(word: LyricsFetcher.Word, index: Int, nextIndex: Int?, time: Double,
                     composition: LyricComposition, motion: VCWordMotion? = nil,
                     eligibleSince: Double = -.infinity, inRuns: Bool = false,
                     settings: Settings = .shared, tempo: Double = 1) -> WordPresentation {
        guard settings.revealsWords(in: composition) else {
            return .init(progress: 1, arrival: 1, opacity: 1, preview: false)
        }
        let motion = motion ?? vc_word_motion(entering(word, at: time, composition: composition, settings: settings), word.start, word.end, word.end - word.start,
            .infinity, 0, word.presentationID.visualSeed, 0, 0)
        let ahead = settings.previewsNextWord(in: composition)
        let oneLabel = { LyricRuns.isPreviewWord(word.text) || (inRuns && LyricRuns.writtenWithoutSpaces(word.text)) }
        // The faint preview ramps up to a quarter and hands over, without a
        // blink, to the word's own reveal at its onset.
        let opacity: Double
        if time < word.start {
            let hint = vc_word_visibility(time, word.start, word.end, ahead ? 1 : 0,
                index == nextIndex ? 1 : 0, settings.nextWordPreviewLead * tempo)
                * Easing.smoothstep((time - eligibleSince) / Self.previewRamp(start: word.start,
                                                                              eligibleSince: eligibleSince))
            opacity = hint > 0 && oneLabel() ? hint : 0
        } else {
            let carriesPreview = ahead && (motion.reveal == 1 || oneLabel())
            opacity = carriesPreview ? 0.25 + 0.75 * motion.reveal : motion.reveal
        }
        return .init(progress: motion.reveal, arrival: motion.enter, opacity: opacity,
                     preview: time < word.start && opacity > 0)
    }

    /// The time `word`'s entrance is at, at the speed set for the entrances of `composition`.
    @MainActor
    static func entering(_ word: LyricsFetcher.Word, at time: Double, composition: LyricComposition, settings: Settings) -> Double {
        LyricTempo.entering(time, from: word.start, speed: settings.entranceSpeed(in: composition))
    }

    /// How long the preview takes to ramp in: `WallpaperMotion.previewRamp`,
    /// or less when the word starts sooner than that after it could first be
    /// previewed. With words under 0.16 s apart (fast rap, sung CJK) the
    /// ramp had not finished at the onset, and the preview stepped up to
    /// the word's own quarter in one frame (12.5 % at 80 ms apart).
    static func previewRamp(start: Double, eligibleSince: Double) -> Double {
        let room: Double = start - eligibleSince
        guard room.isFinite else { return WallpaperMotion.previewRamp }
        return min(WallpaperMotion.previewRamp, max(0.001, room))
    }
}
