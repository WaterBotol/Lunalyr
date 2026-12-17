import SwiftUI
@testable import VersoCustom

// Karaoke scoring on screen (Sources/UI/KaraokeScore*.swift): the live strip
// with one, two and three mics, the D3 end card, the N1 night stats and
// motion storyboards, over a busy stand-in concert. Every pitch, score and
// date is made up here: no audio is made or played and no microphone is
// opened. Frames are 960 x 540 points (1920 x 1080 px); storyboards are
// 4 x 2 frames of 480 x 270 points (3840 x 1080 px), each with its time.
//
//   Scripts/render-ui.sh <absolute outdir> karaoke-score/ dark

@MainActor
extension UISnapshotCatalogue {
    static var karaokeScore: [UISnapshotCase] {
        typealias F = KaraokeScoreFixture
        let frame = CGSize(width: 960, height: 540)
        let strip = CGSize(width: 1920, height: 540)
        func still<V: View>(_ name: String, _ note: String, _ view: @escaping @MainActor () -> V) -> UISnapshotCase {
            UISnapshotCase("karaoke-score/\(name)", note: note, chrome: .plain, size: .frame(frame), looks: [.dark],
                           view: { _ in view() })
        }
        func board<V: View>(_ name: String, _ note: String, _ view: @escaping @MainActor () -> V) -> UISnapshotCase {
            UISnapshotCase("karaoke-score/motion/\(name)", note: note, chrome: .plain, size: .frame(strip), looks: [.dark],
                           view: { _ in view() })
        }
        return [
            still("strip-1-mic", "One mic (Lead): colour, head dot and note; Vibrato beside the head") {
                F.stripFrame(mics: 1, time: F.stripMoment)
            },
            still("strip-2-mics", "Two mics on one grid, an octave apart (E2a)") {
                F.stripFrame(mics: 2, time: F.stripMoment)
            },
            still("strip-3-mics", "Three mics: Bass a harmony over Lead") {
                F.stripFrame(mics: 3, time: F.stripMoment)
            },
            still("strip-chevron", "Bass two octaves up: wider than the window, Lead shows as a chevron") {
                F.stripFrame(mics: 3, time: F.chevronMoment, leap: true)
            },
            still("strip-reference", "Two mics over the song's melody (the faint white guide line)") {
                F.stripFrame(mics: 2, time: F.stripMoment, reference: true)
            },
            still("strip-2-mics-neon", "The strip over the Neon look (checks the lyrics stay clear)") {
                F.stripFrame(mics: 2, time: F.stripMoment, look: .neon)
            },
            still("strip-2-mics-band", "The strip over the Band look") {
                F.stripFrame(mics: 2, time: F.stripMoment, look: .band)
            },
            still("strip-2-mics-scroll", "The strip over the Scroll look") {
                F.stripFrame(mics: 2, time: F.stripMoment, look: .scroll)
            },
            still("card-1-mic", "D3 end card: Lead alone, 97, New No. 3") {
                F.cardFrame(F.card(mics: 1), age: nil)
            },
            still("card-2-mics", "D3 end card: Lead & Alto, 96 (93 and 99), New No. 3") {
                F.cardFrame(F.card(mics: 2), age: nil)
            },
            still("card-2-mics-melody", "D3 end card when Pitch used the song's melody: the footnote says so") {
                F.cardFrame(F.card(mics: 2, melody: true), age: nil)
            },
            still("stats-2", "Night stats, N1 Columns, two singers; Alto a new best") {
                F.statsFrame(F.stats(singers: 2), age: nil)
            },
            still("stats-3", "Night stats, N1 Columns, three singers") {
                F.statsFrame(F.stats(singers: 3), age: nil)
            },
            still("stats-3-no-up-next", "Night stats when the next song isn't known: no Up next") {
                F.statsFrame(F.stats(singers: 3, upNext: false), age: nil)
            },
            still("guide-verse", "The notes ahead, a learned tune: Lead on the low verse, drawn where written") {
                F.guideFrame(time: F.guideMoments[0])
            },
            still("guide-verse-end", "The verse's last held note, the high chorus coming in from the right") {
                F.guideFrame(time: F.guideMoments[1])
            },
            still("guide-chorus", "Into the chorus: the notes already shown stay on their lanes") {
                F.guideFrame(time: F.guideMoments[2])
            },
            still("guide-chorus-late", "Late in the chorus") {
                F.guideFrame(time: F.guideMoments[3])
            },
            still("guide-learned-heard-verse", "A learned tune heard in snippets, each note its own bar (before phrasing)") {
                F.guideFrame(time: F.guideMoments[1], tune: KaraokeTune.calm(F.snippets))
            },
            still("guide-learned-phrased-verse", "The same tune in phrases: one note a sung word, one bar a pitch in a row") {
                F.guideFrame(time: F.guideMoments[1], tune: F.phrasedSnippets)
            },
            still("guide-learned-heard-chorus", "Snippets in the chorus (before phrasing)") {
                F.guideFrame(time: F.guideMoments[2], tune: KaraokeTune.calm(F.snippets))
            },
            still("guide-learned-phrased-chorus", "The chorus in phrases") {
                F.guideFrame(time: F.guideMoments[2], tune: F.phrasedSnippets)
            },
            board("a-card-enter", "a. The end card entering") {
                F.storyboard([0.10, 0.35, 0.60, 0.90, 1.30, 1.75, 2.20, 3.00].map { t in
                    ("+\(Int((t * 1000).rounded())) ms", AnyView(F.cardFrame(F.card(mics: 2), age: t, size: F.cell)))
                })
            },
            board("a-card-exit", "a. The end card leaving, then the night stats entering") {
                let exit = KaraokeCardTimeline.exitAt, start = KaraokeInterlude.statsStart
                return F.storyboard([exit, exit + 0.12, exit + 0.25, exit + 0.4].map { t in
                    ("card +\(Int((t * 1000).rounded())) ms", AnyView(F.cardFrame(F.card(mics: 2), age: t, size: F.cell)))
                } + [start + 0.15, start + 0.6, start + 1.2, start + 2.6].map { t in
                    ("stats +\(Int(((t - start) * 1000).rounded())) ms", AnyView(F.statsFrame(F.stats(singers: 3), age: t - start, size: F.cell)))
                })
            },
            board("a-card-reduced", "a. Reduce Motion: 180 ms fades in and out, no count-up") {
                let exit = KaraokeCardTimeline.exitAt
                return F.storyboard([0.05, 0.09, 0.18, 1.0].map { t in
                    ("in +\(Int((t * 1000).rounded())) ms", AnyView(F.cardFrame(F.card(mics: 2), age: t, reduced: true, size: F.cell)))
                } + [exit, exit + 0.06, exit + 0.12, exit + 0.18].map { t in
                    ("out +\(Int(((t - exit) * 1000).rounded())) ms", AnyView(F.cardFrame(F.card(mics: 2), age: t, reduced: true, size: F.cell)))
                })
            },
            board("b-stats-enter", "b. Night stats entering, then a change (Alto's best rolls on)") {
                F.storyboard([0.10, 0.40, 0.80, 1.20, 1.70, 2.60].map { t in
                    ("+\(Int((t * 1000).rounded())) ms", AnyView(F.statsFrame(F.stats(singers: 2), age: t, size: F.cell)))
                } + [0.2, 0.9].map { t in
                    ("change +\(Int((t * 1000).rounded())) ms", AnyView(F.statsFrame(F.stats(singers: 2), age: 5, size: F.cell,
                                                                         previous: F.stats(singers: 2, beforeChange: true),
                                                                         change: t)))
                })
            },
            board("c-strip", "c. The strip: in, voices entering, a voice leaving the window, out") {
                F.storyboard(F.stripStory.map { ($0.label, AnyView(F.stripFrame(mics: $0.mics, time: $0.time, leap: $0.leap, size: F.cell))) })
            },
            board("c-strip-reduced", "c. Reduce Motion: fades only, heads at full size") {
                F.storyboard(F.stripStory.map {
                    ($0.label, AnyView(F.stripFrame(mics: $0.mics, time: $0.time, leap: $0.leap, reduced: true, size: F.cell)))
                })
            },
        ]
    }
}

/// Made-up singers, songs and scores for the Karaoke score cases and tests.
@MainActor
enum KaraokeScoreFixture {
    static let cell = CGSize(width: 480, height: 270)
    static let full = CGSize(width: 960, height: 540)
    static let font: (CGFloat) -> CTFont = { KaraokeFont.face(size: $0, hero: true) }
    static let readingFont: (CGFloat) -> CTFont = { KaraokeFont.face(size: $0, hero: false) }
    static let cache = KaraokeTextCache()
    static let locale = Locale(identifier: "en_GB")
    static let timeZone = TimeZone(identifier: "UTC")!
    /// Sunday 30 November 2025, 21:00 UTC (a Sunday, as in the approved
    /// renders); the night began at 18:00.
    static let now = Date(timeIntervalSince1970: 1_764_536_400)
    static let tonight = now.addingTimeInterval(-3 * 3600)
    static func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    // MARK: The song

    static func line(_ text: String, start: Double, hold: Double) -> LyricsFetcher.Line {
        var words: [LyricsFetcher.Word] = []
        var cursor = start
        let tokens = text.split(separator: " ").map(String.init)
        for (index, token) in tokens.enumerated() {
            let last = index == tokens.count - 1
            words.append(LyricsFetcher.Word(text: token, start: cursor, end: cursor + (last ? hold : 0.28)))
            cursor += last ? hold : 0.32
        }
        return LyricsFetcher.Line(start: start, end: cursor + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    static let lines: [LyricsFetcher.Line] = {
        var lines: [LyricsFetcher.Line] = []
        func after(_ line: LyricsFetcher.Line) -> Double { line.end + 0.2 }
        lines.append(line("City lights are calling out my name", start: 3.0, hold: 1.6))
        lines.append(line("Every window burning gold tonight", start: after(lines[0]), hold: 1.8))
        lines.append(line("Now we're singing all the way home", start: after(lines[1]), hold: 1.5))
        lines.append(line("Every mile was worth the wait", start: after(lines[2]), hold: 1.8))
        return lines
    }()

    static let schedule = KaraokeSchedule(lines: lines)
    static var firstLine: Double { lines[0].start }
    static var lastLeave: Double { schedule.entries.last?.leave ?? 20 }

    // MARK: Voices

    struct Note { var on: Double; var off: Double; var midi: Double; var vibrato = false }

    /// Seeded noise.
    struct Seeded {
        var state: UInt64
        mutating func signed() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53) * 2 - 1
        }
    }

    /// A voice singing each line's words on `phrase` notes, `late` s behind.
    static func notes(_ phrases: [[Double]], late: Double, vibratoLast: Bool = true, shift: Double = 0) -> [Note] {
        var notes: [Note] = []
        for (index, line) in lines.enumerated() {
            let phrase = phrases[index % phrases.count]
            for (n, word) in line.words.enumerated() {
                let last = n == line.words.count - 1
                notes.append(Note(on: word.start + late, off: word.end + late - 0.04,
                                  midi: phrase[min(n, phrase.count - 1)] + shift, vibrato: last && vibratoLast))
            }
        }
        return notes
    }

    /// Points every 10 ms: a scoop into each note, slight drift, vibrato on held ones.
    static func points(_ notes: [Note], seed: UInt64, until end: Double) -> [KaraokeLiveState.Point] {
        var random = Seeded(state: seed)
        var drift = 0.0
        var result: [KaraokeLiveState.Point] = []
        var t = 0.0
        while t <= end {
            if let note = notes.first(where: { $0.on <= t && t <= $0.off }) {
                let age = t - note.on
                drift = 0.85 * drift + 0.15 * 6 * random.signed()
                var cents = drift - 60 * max(0, 1 - age / 0.06)
                if note.vibrato, age > 0.45 { cents += 35 * min(1, (age - 0.45) / 0.25) * sin(2 * .pi * 5.6 * (age - 0.45)) }
                let midi = note.midi + cents / 100
                result.append(.init(time: t, cents: cents, midi: midi))
            } else {
                result.append(.init(time: t, cents: nil, midi: nil))
            }
            t = (t * 100 + 1).rounded() / 100
        }
        return result
    }

    static let low: [[Double]] = [[48, 50, 52, 53, 52, 50, 55], [55, 57, 55, 53, 52], [48, 50, 52, 55, 57, 55, 55],
                                  [53, 55, 57, 60, 59, 57]]
    static let high: [[Double]] = [[60, 62, 64, 65, 64, 62, 67], [67, 69, 67, 65, 64], [60, 64, 67, 69, 72, 71, 74],
                                   [65, 67, 69, 72, 71, 69]]
    static let harmony: [[Double]] = [[52, 53, 55, 57, 55, 53, 59], [59, 60, 59, 57, 55], [52, 55, 59, 60, 62, 60, 59],
                                      [57, 59, 60, 64, 62, 60]]

    static let names = ["Lead", "Alto", "Bass"]

    /// The song's points per mic (`leap`: Bass two octaves over Lead in line 3).
    static func voices(_ count: Int, leap: Bool) -> [[KaraokeLiveState.Point]] {
        let end = lastLeave + 2
        var all = [points(notes(low, late: 0.10), seed: 11, until: end),
                   points(notes(high, late: 0.14), seed: 22, until: end)]
        let bass = leap ? notes([[76, 77, 79, 81, 79, 77, 83]], late: 0.18, shift: 0)
            : notes(harmony, late: 0.18)
        all.append(points(bass.map { var n = $0; if leap { n.midi = n.midi + (n.on > lines[2].start ? 0 : -24) }; return n },
                          seed: 33, until: end))
        return Array(all.prefix(count))
    }

    /// The board at `time`: the last 4 s of each mic, the follow stepped
    /// through the song as the model steps it.
    static func board(mics count: Int, time: Double, leap: Bool = false, reference: Bool = false) -> KaraokeLiveBoard {
        let voices = voices(count, leap: leap)
        func state(_ points: [KaraokeLiveState.Point], at t: Double) -> KaraokeLiveState {
            var state = KaraokeLiveState()
            state.trail = points.filter { $0.time > t - KaraokeScoring.trailSeconds && $0.time <= t + 1e-9 }
            state.time = t
            state.midi = state.trail.last?.midi
            state.voiced = state.midi != nil
            return state
        }
        var follow = KaraokeViewFollow()
        var t = 0.0
        while t < time {
            t = min(time, t + 0.03)
            let states = voices.enumerated().map { (index: $0.offset, state: state($0.element, at: t)) }
            let heard = states.compactMap { KaraokeViewFollow.voice(id: "\($0.index)", index: $0.index, state: $0.state, now: t) }
            follow.step(heard, dt: 0.03)
        }
        var board = KaraokeLiveBoard()
        board.mics = voices.enumerated().map { index, points in
            var s = state(points, at: time)
            if count == 1 {
                s.events = [KaraokeTechniqueEvent(kind: .vibrato, time: time - 0.5, noteStart: time - 1.2, rate: 5.6, extent: 35)]
            }
            return KaraokeMicLive(id: "\(index)", index: index, name: names[index], state: s)
        }
        board.view = follow
        if reference {
            // The tune the singers follow: the high voice's notes, confident
            // on held ones, a little less on the quick ones.
            board.reference = notes(high, late: 0, vibratoLast: false).flatMap { note -> [KaraokeReferencePoint] in
                stride(from: note.on, through: note.off, by: 0.04).map {
                    KaraokeReferencePoint(time: $0, midi: note.midi - 12, confidence: note.off - note.on > 0.5 ? 0.95 : 0.55)
                }
            }.filter { $0.time > time - KaraokeScoring.trailSeconds && $0.time <= time }
        }
        return board
    }

    /// Line 3's held last word, its vibrato under way (as E2a).
    static var stripMoment: Double { lines[2].words[6].start + 0.55 }
    static var chevronMoment: Double { lines[2].words[2].start + 0.2 }

    struct StripBeat { var label: String; var mics: Int; var time: Double; var leap = false }

    static var stripStory: [StripBeat] {
        let appear = firstLine - KaraokeStripTimeline.lead
        let lead = lines[0].words[0].start + 0.10, alto = lines[0].words[0].start + 0.14
        let leave = lastLeave + KaraokeStripTimeline.leaveAfter
        return [StripBeat(label: "in +80 ms", mics: 2, time: appear + 0.08),
                StripBeat(label: "in +450 ms", mics: 2, time: appear + 0.45),
                StripBeat(label: "Lead enters +70 ms", mics: 2, time: lead + 0.07),
                StripBeat(label: "Alto enters +70 ms", mics: 2, time: alto + 0.07),
                StripBeat(label: "Bass leaves the window", mics: 3, time: lines[2].start + 0.06, leap: true),
                StripBeat(label: "chevron in", mics: 3, time: chevronMoment, leap: true),
                StripBeat(label: "out +120 ms", mics: 2, time: leave + 0.12),
                StripBeat(label: "out +250 ms", mics: 2, time: leave + 0.25)]
    }

    // MARK: The notes ahead (a learned tune)

    /// The made-up song's tune: the first two lines low, the last two an
    /// octave and more higher, as a learned tune would have them.
    static let guidePhrases: [[Double]] = [low[0], low[1], high[2], high[3]]
    static var guideTune: [KaraokeTuneNote] {
        notes(guidePhrases, late: 0, vibratoLast: false).map { KaraokeTuneNote(start: $0.on, end: $0.off, midi: $0.midi) }
    }

    /// The tune as a thin learned listen has it: each word heard in two or
    /// three stubs (70–200 ms, a little off pitch, holes between them), a
    /// few words not at all. Made up here.
    static var snippets: [KaraokeTuneNote] {
        var random = Seeded(state: 41)
        var heard: [KaraokeTuneNote] = []
        for note in guideTune {
            if random.signed() > 0.75 { continue }
            var t = note.start + 0.02 + 0.04 * abs(random.signed())
            while t < note.end - 0.07 {
                let length = 0.07 + 0.13 * abs(random.signed())
                let end = min(note.end, t + length)
                if random.signed() > -0.6 {
                    heard.append(KaraokeTuneNote(start: t, end: end, midi: note.midi + 0.3 * random.signed()))
                }
                t = end + 0.04 + 0.12 * abs(random.signed())
            }
        }
        return heard
    }

    /// `snippets` as the strip draws them now (`KaraokeTune.phrased`).
    static var phrasedSnippets: [KaraokeTuneNote] {
        KaraokeTune.phrased(KaraokeTune.calm(snippets), words: KaraokeTune.timedWords(KaraokeScoringSong(lines: lines)))
    }

    /// In the verse, on its last held note, into the chorus, late in it.
    static var guideMoments: [Double] {
        [lines[0].words[3].start + 0.2, lines[1].words[4].start + 0.6, lines[2].words[1].start + 0.1,
         lines[3].words[3].start + 0.2]
    }

    /// The board at `time` with Lead singing the tune as written, the notes
    /// ahead placed and the window stepped as the model does it, every 30 ms
    /// from the start (`KaraokeScoringModel.publish`).
    static func guideBoard(time: Double, tune: [KaraokeTuneNote]? = nil) -> KaraokeLiveBoard {
        let tune = tune ?? guideTune
        let sung = points(notes(guidePhrases, late: 0.10), seed: 11, until: lastLeave + 2)
        func state(at t: Double) -> KaraokeLiveState {
            var state = KaraokeLiveState()
            state.trail = sung.filter { $0.time > t - KaraokeScoring.trailSeconds && $0.time <= t + 1e-9 }
            state.time = t
            state.midi = state.trail.last?.midi
            state.voiced = state.midi != nil
            return state
        }
        func around(_ t: Double) -> [KaraokeTuneNote] {
            tune.filter { $0.end >= t - KaraokeScoringModel.guideBehind && $0.start <= t + KaraokeScoringModel.guideAhead }
        }
        var follow = KaraokeViewFollow(), register = KaraokeGuideRegister()
        var heard = -Double.infinity
        var drawn: [KaraokeTuneNote] = []
        var t = 0.0
        while t < time {
            t = min(time, t + 0.03)
            let now = state(at: t)
            let fresh: [(time: Double, midi: Double)] = now.trail.filter { $0.time > heard }.compactMap { point in
                point.midi.map { (point.time, $0) }
            }
            heard = now.trail.last?.time ?? heard
            register.hear(fresh, until: t, notes: tune)
            register.settle(from: KaraokeGuideRegister.nextPhrase(in: tune, from: t + KaraokeScoringModel.guideAhead + 0.01))
            drawn = around(t).map { note -> KaraokeTuneNote in
                KaraokeTuneNote(start: note.start, end: note.end, midi: note.midi + Double(12 * register.octave(at: note.start)))
            }
            let voices = [KaraokeViewFollow.voice(id: "0", index: 0, state: now, now: t)].compactMap { $0 }
            follow.step(voices, dt: 0.03, guide: KaraokeScoringModel.guideRange(drawn, at: t))
        }
        var board = KaraokeLiveBoard()
        board.mics = [KaraokeMicLive(id: "0", index: 0, name: names[0], state: state(at: time))]
        board.view = follow
        board.guide = drawn
        return board
    }

    static func guideFrame(time: Double, size: CGSize = full, tune: [KaraokeTuneNote]? = nil) -> some View {
        let presence = KaraokeStripTimeline.presence(appearAge: time - (firstLine - KaraokeStripTimeline.lead),
                                                     leaveAge: time - (lastLeave + KaraokeStripTimeline.leaveAfter),
                                                     reduced: false)
        let state = KaraokeStripState(board: guideBoard(time: time, tune: tune), time: time, opacity: presence.opacity, offset: presence.x)
        return ZStack {
            backdrop(time)
            KaraokeStage(lines: lines, schedule: schedule, time: time, look: .stage, font: font, readingFont: readingFont,
                         cache: cache)
            KaraokeScoreView(strip: state, reduceMotion: false, font: font, cache: cache)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    // MARK: Cards and stats

    static func score(_ total: Int, melody: Bool = false) -> KaraokeScore {
        var score = KaraokeScore(presence: .init(points: 28, outOf: KaraokeScoring.presencePoints),
                                 timing: .init(points: 24, outOf: KaraokeScoring.timingPoints),
                                 steadiness: .init(points: 23, outOf: KaraokeScoring.steadinessPoints),
                                 expression: .init(points: Double(total - 75), outOf: KaraokeScoring.expressionPoints))
        score.pitch = .init(points: 0, outOf: 0)
        score.pitchDetail.melodyShare = melody ? 0.6 : 0
        score.details.voicedShare = 0.9
        return score
    }

    static func entry(_ score: Int, _ title: String, _ singers: [String], _ date: Date) -> KaraokeRankingEntry {
        KaraokeRankingEntry(score: score, title: title, artist: "", singers: singers, date: date)
    }

    static let newEntryID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!

    static func card(mics: Int, melody: Bool = false) -> KaraokeEndCard {
        let scored = mics == 1 ? [KaraokeSongResult.Mic(id: "0", index: 0, name: "Lead", score: score(97, melody: melody))]
            : [KaraokeSongResult.Mic(id: "0", index: 0, name: "Lead", score: score(93, melody: melody)),
               KaraokeSongResult.Mic(id: "1", index: 1, name: "Alto", score: score(99, melody: melody))]
        let result = KaraokeSongResult(mics: scored)!
        var new = entry(result.total, "City Lights", result.singerNames, now.addingTimeInterval(-60))
        new.id = newEntryID
        let entries = [entry(98, "Neon Harbour", ["Alto"], daysAgo(8)),
                       entry(97, "Midnight Ferry", ["Lead", "Alto"], daysAgo(8.1)),
                       new,
                       entry(94, "Paper Moon Radio", ["Lead", "Alto"], now.addingTimeInterval(-1800)),
                       entry(91, "Static Bloom", ["Alto"], daysAgo(21)),
                       entry(88, "Harbour Lights", ["Bass"], daysAgo(3))]
        return KaraokeEndCard.make(result: result, entry: new, entries: entries, now: now, tonightSince: tonight,
                                   locale: locale, timeZone: timeZone)
    }

    static func stats(singers count: Int, upNext: Bool = true, beforeChange: Bool = false) -> KaraokeNightStats {
        let all = [KaraokeSingerNight(name: "Lead", colourIndex: 0, songs: 14, tonight: 3, best: 95, bestDate: daysAgo(8),
                                      bestTonight: false, upFrom: nil, average: 86, range: .init(low: 48, high: 62)),
                   KaraokeSingerNight(name: "Alto", colourIndex: 1, songs: beforeChange ? 10 : 11, tonight: beforeChange ? 2 : 3,
                                      best: beforeChange ? 97 : 99, bestDate: beforeChange ? daysAgo(8) : now,
                                      bestTonight: !beforeChange, upFrom: beforeChange ? nil : 97, average: 90,
                                      range: beforeChange ? .init(low: 60, high: 69) : .init(low: 60, high: 74)),
                   KaraokeSingerNight(name: "Bass", colourIndex: 2, songs: 6, tonight: 1, best: 89, bestDate: daysAgo(21),
                                      bestTonight: false, upFrom: nil, average: 81, range: .init(low: 52, high: 65))]
        let singers = Array(all.prefix(count))
        return KaraokeNightStats(date: now, songsTonight: 7, singers: singers, upNext: upNext ? "Neon Harbour" : nil,
                                 scale: KaraokeNoteRange.scale(singers.compactMap(\.range)))
    }

    // MARK: Frames

    static func backdrop(_ t: Double) -> some View {
        // A function of its own: Xcode 16.4 cannot type-check the drawing as one closure.
        Canvas { (context: inout GraphicsContext, size: CGSize) in paintBackdrop(t, context: &context, size: size) }
    }

    private static func paintBackdrop(_ t: Double, context: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(colors: [Color(hue: 0.75 + 0.04 * sin(t * 0.3), saturation: 0.8, brightness: 0.35),
                              Color(hue: 0.62, saturation: 0.85, brightness: 0.18),
                              Color(hue: 0.92, saturation: 0.7, brightness: 0.28)]),
            startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
        for i in 0..<6 {
            var beam = context
            beam.translateBy(x: w * (0.1 + 0.16 * Double(i)), y: -10)
            beam.rotate(by: .radians(sin(t * (0.5 + 0.13 * Double(i)) + Double(i)) * 0.55))
            let hue = [0.55, 0.85, 0.12, 0.6, 0.95, 0.3][i]
            beam.fill(Path(CGRect(x: -w * 0.03, y: 0, width: w * 0.06, height: h * 1.3)), with: .linearGradient(
                Gradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 1).opacity(0.85), .clear]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 1.2)))
        }
        for i in 0..<4 {
            let c = CGPoint(x: w * (0.5 + 0.38 * sin(t * 0.4 + Double(i) * 1.7)), y: h * (0.55 + 0.35 * cos(t * 0.33 + Double(i))))
            let r = h * (0.22 + 0.05 * sin(t + Double(i)))
            context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                         with: .radialGradient(Gradient(colors: [.white.opacity(0.95),
                                                                 Color(hue: 0.1 * Double(i), saturation: 0.6, brightness: 1).opacity(0.6),
                                                                 .clear]), center: c, startRadius: 0, endRadius: r))
        }
        for i in 0..<40 {
            let seed = Double(i) * 12.9898
            let x = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1)
            let y = (sin(seed * 1.7) * 24634.6345).truncatingRemainder(dividingBy: 1)
            let c = CGPoint(x: w * abs(x) + 30 * sin(t * 0.6 + seed), y: h * abs(y) + 20 * cos(t * 0.5 + seed))
            let r = h * (0.015 + 0.03 * abs(sin(seed * 3)))
            context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(Color(hue: abs(x), saturation: 0.5, brightness: 1).opacity(0.45)))
        }
        for i in 0..<22 {
            let x = w * Double(i) / 21, bob = 6 * h / 1080 * sin(t * 4 + Double(i) * 1.3), head = h * 0.05
            context.fill(Path(ellipseIn: CGRect(x: x - head / 2, y: h * 0.80 + bob, width: head, height: head)),
                         with: .color(.black.opacity(0.85)))
            context.fill(Path(roundedRect: CGRect(x: x - head, y: h * 0.84 + bob, width: head * 2, height: h * 0.3),
                              cornerRadius: head / 2), with: .color(.black.opacity(0.85)))
        }
    }

    static func stripFrame(mics: Int, time: Double, leap: Bool = false, reference: Bool = false, reduced: Bool = false,
                           look: KaraokeLook = .stage, size: CGSize = full) -> some View {
        let presence = KaraokeStripTimeline.presence(appearAge: time - (firstLine - KaraokeStripTimeline.lead),
                                                     leaveAge: time - (lastLeave + KaraokeStripTimeline.leaveAfter),
                                                     reduced: reduced)
        let state = KaraokeStripState(board: board(mics: mics, time: time, leap: leap, reference: reference), time: time,
                                      opacity: presence.opacity, offset: presence.x)
        return ZStack {
            backdrop(time)
            KaraokeStage(lines: lines, schedule: schedule, time: time, look: look, font: font, readingFont: readingFont,
                         cache: cache)
            KaraokeTitle(title: "City Lights", artist: "Lunar Tides", time: time, firstAppear: schedule.entries.first?.appear,
                         mode: .cornerOnly, corner: .topTrailing, font: font, cache: cache)
            KaraokeScoreView(strip: state, reduceMotion: reduced, font: font, cache: cache)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    static func cardFrame(_ card: KaraokeEndCard, age: Double?, reduced: Bool = false, size: CGSize = full) -> some View {
        let phase = age.flatMap { KaraokeInterlude.card(clock: $0, reduced: reduced) }
        let state = age == nil ? KaraokeCardState(card: card)
            : phase.map { KaraokeCardState(card: card, motion: $0.motion, exit: $0.exit) }
        return ZStack {
            backdrop(lastLeave + 1)
            KaraokeScoreView(part: .scrim, card: state, font: font, cache: cache)
            KaraokeScoreView(card: state, reduceMotion: reduced, font: font, cache: cache, locale: locale, timeZone: timeZone)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    static func statsFrame(_ stats: KaraokeNightStats, age: Double?, reduced: Bool = false, size: CGSize = full,
                           previous: KaraokeNightStats? = nil, change: Double? = nil) -> some View {
        let state = KaraokeStatsState(stats: stats, motion: KaraokeMotion(age: age, reduced: reduced), previous: previous,
                                      changeAge: change)
        return ZStack {
            backdrop(lastLeave + 1)
            KaraokeScoreView(part: .scrim, stats: state, font: font, cache: cache)
            KaraokeScoreView(stats: state, reduceMotion: reduced, font: font, cache: cache, locale: locale, timeZone: timeZone)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// 4 × 2 frames of 480 × 270 points, each labelled with its time.
    static func storyboard(_ frames: [(String, AnyView)]) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { column in
                        let index = row * 4 + column
                        ZStack(alignment: .topLeading) {
                            if index < frames.count {
                                frames[index].1
                                Text(frames[index].0)
                                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 5))
                                    .padding(6)
                            } else {
                                Color.black
                            }
                        }
                        .frame(width: 480, height: 270)
                        .clipped()
                    }
                }
            }
        }
        .frame(width: 1920, height: 540)
        .environment(\.colorScheme, .dark)
    }
}
