import CoreText
import SwiftUI

// MARK: - Karaoke scoring on screen
//
// While singing: the live strip, every mic on one shared note grid (B,
// `KaraokeStripDrawing`). After the last line has gone: the D3 end card,
// the song's one score with who sang and the month's top five
// (`KaraokeEndCardDrawing`). Between songs, once the card has gone, when
// more than one song has been sung tonight: the night stats, N1 · Columns
// (`KaraokeNightStatsDrawing`). Designs: work/karaoke-mode-renders/round2/
// score-notes/round2c, round2d and round2/round2e; motion in
// KaraokeScoreMotion.swift.
//
// `KaraokeScoreView` is a pure function of what it is handed: the board,
// the song time and each overlay's motion. `KaraokeScoreLayer` works those
// out from the scoring model, the song time and the wall time (which keeps
// going while song time stands still at the song's end), so renders and
// tests can draw any moment exactly.

/// The strip at one moment.
struct KaraokeStripState: Equatable {
    var board: KaraokeLiveBoard
    /// Song time now.
    var time: Double
    var opacity: Double = 1
    /// px at 1080p.
    var offset: Double = 0
}

/// The end card at one moment.
struct KaraokeCardState: Equatable {
    var card: KaraokeEndCard
    var motion = KaraokeMotion.settled
    var exit = KaraokeExit()
}

/// The night stats at one moment.
struct KaraokeStatsState: Equatable {
    var stats: KaraokeNightStats
    var motion = KaraokeMotion.settled
    var exit = KaraokeExit()
    var previous: KaraokeNightStats?
    var changeAge: Double?
}

struct KaraokeScoreView: View {
    /// The scrim goes under the lyrics (which are never darkened), the
    /// rest over them.
    enum Part { case scrim, content }

    var part: Part = .content
    var strip: KaraokeStripState?
    var card: KaraokeCardState?
    var stats: KaraokeStatsState?
    var reduceMotion = false
    /// The lyric face (heavy), for the strip's notes and pop-ups.
    let font: (CGFloat) -> CTFont
    let cache: KaraokeTextCache
    var locale: Locale = .current
    var timeZone: TimeZone = .current

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            switch part {
            case .scrim:
                KaraokeCardStyle.drawScrim(context, size: size, opacity: scrim)
            case .content:
                if let strip {
                    KaraokeStripDrawing(board: strip.board, time: strip.time, opacity: strip.opacity, offset: strip.offset,
                                        reduced: reduceMotion, font: font, cache: cache)
                        .draw(context, size: size)
                }
                if let stats { statsDrawing(stats).draw(context, size: size) }
                if let card { KaraokeEndCardDrawing(card: card.card, motion: card.motion, exit: card.exit).draw(context, size: size) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The scrim's strength: the card's or the stats', whichever is stronger.
    var scrim: Double {
        let fromCard = card.map { KaraokeEndCardDrawing(card: $0.card, motion: $0.motion, exit: $0.exit).scrim } ?? 0
        let fromStats = stats.map { statsDrawing($0).scrim } ?? 0
        return max(fromCard, fromStats)
    }

    private func statsDrawing(_ state: KaraokeStatsState) -> KaraokeNightStatsDrawing {
        KaraokeNightStatsDrawing(stats: state.stats, motion: state.motion, exit: state.exit, previous: state.previous,
                                 changeAge: state.changeAge, locale: locale, timeZone: timeZone)
    }

    /// How present the card's scrim is `time − cardStart` song seconds
    /// after it was called (song time running throughout).
    static func cardOpacity(time: Double, cardStart: Double?, hasResult: Bool) -> Double {
        guard hasResult, let start = cardStart,
              let card = KaraokeInterlude.card(clock: time - start, reduced: false) else { return 0 }
        return card.motion.progress(KaraokeCardTimeline.scrim.start, KaraokeCardTimeline.scrim.duration) * card.exit.scrim
    }
}

// MARK: - The app's score layer

/// What the screen's score overlays need that outlives a frame: the clock
/// that keeps going while song time stands still, the last song's card (so
/// it can leave once the next song has begun), and the night stats as last
/// worked out. Fed once per drawn frame by `KaraokeScoreLayer`.
@MainActor
final class KaraokeScoreStage {
    static let shared = KaraokeScoreStage()

    /// The last song's overlays leaving: when the song changed, the card
    /// clock it had reached, and its card.
    struct Leaving: Equatable {
        var at: Double
        var clock: Double?
        var card: KaraokeEndCard?
        var stats: Bool
    }

    private(set) var clock = KaraokeInterludeClock()
    private(set) var leaving: Leaving?
    private(set) var card: KaraokeEndCard?
    private(set) var stats: KaraokeNightStats?
    private(set) var previousStats: KaraokeNightStats?
    private(set) var statsChangedAt: Double?
    private var cardKey: KaraokeSongResult?
    private var cardEntry: UUID?
    private var lastTime: Double?
    private var cardStart: Double?
    private var statsAt: Double?
    private var statsKey: [KaraokeRankingEntry] = []
    /// The song's first sung line and when its last line leaves (song s).
    private(set) var firstLine: Double?
    private(set) var lastLeave: Double?
    private var linesKey: [Double] = []

    /// Worked out again at most this often (wall s), or when the ranking changes.
    static let statsEvery = 1.0
    /// A song counts as at its end from this long before its card (the
    /// wall clock only counts pauses from then).
    static let lateBy = KaraokeScoringModel.endCardSettle + 0.5

    /// One frame's facts.
    func feed(song: String?, lines: [LyricsFetcher.Line], time: Double, playing: Bool, wall: Double,
              model: KaraokeScoringModel, night: KaraokeNight, upNext: @autoclosure () -> String?) {
        if song != clock.song {
            if clock.song != nil {
                let old = cardClock(wall: wall)
                let statsUp = stats != nil && KaraokeInterlude.statsAge(clock: old, allowed: true) != nil
                let cardUp = old.map { $0 >= 0 && $0 < KaraokeCardTimeline.exitAt + KaraokeExit.clear } ?? false
                leaving = (cardUp && card != nil) || statsUp
                    ? Leaving(at: wall, clock: old, card: cardUp ? card : nil, stats: statsUp) : nil
            }
            clock.update(song: song, playing: true, wall: wall)
            card = nil
            cardKey = nil
            cardEntry = nil
            cardStart = nil
            night.beginSong()
        }
        if let leaving, wall - leaving.at > KaraokeExit.clear + 0.1 { self.leaving = nil }
        // Lines: when the strip comes in and goes.
        let timing = KaraokeScoringModel.timing(of: lines)
        if timing != linesKey {
            linesKey = timing
            let schedule = KaraokeSchedule(lines: lines)
            firstLine = KaraokeSchedule.sung(lines).first.map { lines[$0].start }
            lastLeave = schedule.entries.last?.leave
        }
        cardStart = model.cardStart
        lastTime = time
        let late = cardStart.map { time >= $0 - Self.lateBy } ?? false
        clock.update(song: song, playing: playing || !late, wall: wall)
        // The night: ranges from the board, each result once.
        night.sync(tonightSince: model.ranking.tonightSince)
        night.observe(model.live)
        night.commit(model.result, board: model.live)
        // The card, made once per result.
        if let result = model.result {
            if result != cardKey || model.rankedEntry?.id != cardEntry {
                cardKey = result
                cardEntry = model.rankedEntry?.id
                card = KaraokeEndCard.make(result: result, entry: model.rankedEntry, entries: model.ranking.entries,
                                           now: Date(), tonightSince: model.ranking.tonightSince)
            }
        } else {
            card = nil
            cardKey = nil
        }
        // The night stats.
        let entries = model.ranking.entries
        if entries != statsKey || statsAt.map({ wall - $0 >= Self.statsEvery || wall < $0 }) ?? true {
            statsKey = entries
            statsAt = wall
            let next = KaraokeNightStats.make(entries: entries, now: Date(), tonightSince: model.ranking.tonightSince,
                                              ranges: night.ranges, upNext: upNext())
            if let next, let shown = stats, !Self.sameFigures(next, shown) {
                previousStats = shown
                statsChangedAt = wall
            }
            stats = next
        }
    }

    /// Two stats with the same figures (the date and up next aside).
    static func sameFigures(_ a: KaraokeNightStats, _ b: KaraokeNightStats) -> Bool {
        a.singers == b.singers && a.songsTonight == b.songsTonight && a.scale == b.scale
    }

    /// The card clock: song seconds since the card was called, plus the
    /// wall seconds song time has stood still at the song's end.
    func cardClock(wall: Double) -> Double? {
        guard let cardStart, let lastTime else { return nil }
        return lastTime - cardStart + clock.held(at: wall)
    }

    /// The overlays at `wall`.
    func frame(board: KaraokeLiveBoard, time: Double, wall: Double, listening: Bool,
               reduced: Bool) -> (strip: KaraokeStripState?, card: KaraokeCardState?, stats: KaraokeStatsState?) {
        var strip: KaraokeStripState?
        if listening, !board.mics.isEmpty, let first = firstLine, let last = lastLeave {
            let presence = KaraokeStripTimeline.presence(appearAge: time - (first - KaraokeStripTimeline.lead),
                                                         leaveAge: time - (last + KaraokeStripTimeline.leaveAfter),
                                                         reduced: reduced)
            if presence.opacity > 0.002 {
                strip = KaraokeStripState(board: board, time: time, opacity: presence.opacity, offset: presence.x)
            }
        }
        let clock = cardClock(wall: wall)
        var cardState: KaraokeCardState?
        if let card, let phase = KaraokeInterlude.card(clock: clock, reduced: reduced) {
            cardState = KaraokeCardState(card: card, motion: phase.motion, exit: phase.exit)
        }
        var statsState: KaraokeStatsState?
        if let stats, let age = KaraokeInterlude.statsAge(clock: clock, allowed: true) {
            let change = statsChangedAt.map { wall - $0 }
            statsState = KaraokeStatsState(stats: stats, motion: KaraokeMotion(age: age, reduced: reduced),
                                           previous: change.map { $0 < 2 } == true ? previousStats : nil,
                                           changeAge: change.map { $0 < 2 } == true ? change : nil)
        }
        // The last song's, leaving.
        if let leaving {
            let age = wall - leaving.at
            if let card = leaving.card, let old = leaving.clock {
                let natural = old - KaraokeCardTimeline.exitAt
                let exit = KaraokeExit(age: max(age, natural + age), reduced: reduced)
                if !exit.done { cardState = KaraokeCardState(card: card, motion: KaraokeMotion(age: old, reduced: reduced), exit: exit) }
            }
            if leaving.stats, let stats, let old = leaving.clock {
                let exit = KaraokeExit(age: age, reduced: reduced)
                if !exit.done {
                    statsState = KaraokeStatsState(stats: stats, motion: KaraokeMotion(age: old - KaraokeInterlude.statsStart,
                                                                                       reduced: reduced), exit: exit)
                }
            }
        }
        return (strip, cardState, statsState)
    }

    /// Whether anything moves at `wall` (so the layer draws every frame).
    func moves(wall: Double, listening: Bool) -> Bool {
        if listening { return true }
        if let leaving, wall - leaving.at <= KaraokeExit.clear + 0.1 { return true }
        guard let clock = cardClock(wall: wall) else { return false }
        if card != nil, clock >= -0.05, clock <= KaraokeCardTimeline.settled + 0.1 { return true }
        if card != nil, clock >= KaraokeCardTimeline.exitAt - 0.05, clock <= KaraokeCardTimeline.exitAt + KaraokeExit.clear + 0.1 {
            return true
        }
        if stats != nil, clock >= KaraokeInterlude.statsStart - 0.05,
           clock <= KaraokeInterlude.statsStart + KaraokeStatsTimeline.settled { return true }
        if let changed = statsChangedAt, wall - changed < 1.5, stats != nil, clock >= KaraokeInterlude.statsStart { return true }
        return false
    }
}

/// The score over the karaoke stage: feeds the scorer the stage's lines and
/// song time, and draws the strip, the end card and the night stats. One
/// copy goes under the lyrics for the scrim (`part: .scrim`), one over them.
/// Observes the model on its own, so its many updates redraw only this view.
struct KaraokeScoreLayer: View {
    let lines: [LyricsFetcher.Line]
    let song: String
    let time: Double
    let playing: Bool
    /// The wall time (s): it keeps going while song time stands still.
    let wall: Double
    var part: KaraokeScoreView.Part = .content
    /// Only the scene on screen feeds the scorer and draws (a scene fading
    /// out draws nothing, so nothing is drawn twice).
    var live = true
    var reduceMotion = false
    let font: (CGFloat) -> CTFont
    let cache: KaraokeTextCache
    @ObservedObject private var model = KaraokeScoringModel.shared

    /// Whether the strip is to show this song: Scoring on with a mic picked.
    /// The corner title moves to the top right for it.
    static func stripShows(scoring: Bool, microphones: [KaraokeMicPick]) -> Bool {
        scoring && !microphones.isEmpty
    }

    /// Whether the score is moving at `time` and `wall`: listening, or an
    /// overlay coming in, changing or leaving.
    @MainActor static func moves(at time: Double, wall: Double) -> Bool {
        let model = KaraokeScoringModel.shared
        if case .listening = model.status { return true }
        return KaraokeScoreStage.shared.moves(wall: wall, listening: false)
    }

    var body: some View {
        let stage = KaraokeScoreStage.shared
        let listening = model.status != .off && model.status != .noMicrophone
        let frame = live ? stage.frame(board: model.live, time: time, wall: wall, listening: listening, reduced: reduceMotion)
            : (strip: nil, card: nil, stats: nil)
        KaraokeScoreView(part: part, strip: frame.strip, card: frame.card, stats: frame.stats, reduceMotion: reduceMotion,
                         font: font, cache: cache)
            .onAppear { feed() }
            .onChange(of: time) { _, _ in feed() }
            .onChange(of: playing) { _, _ in feed() }
            .onChange(of: wall) { _, _ in feed() }
    }

    private func feed() {
        guard live, part == .content else { return }
        model.update(song: song, lines: lines, time: time, playing: playing)
        KaraokeScoreStage.shared.feed(song: song, lines: lines, time: time, playing: playing, wall: wall, model: model,
                                      night: .shared, upNext: QueueLookAhead.shared.nextSong?.title)
    }
}
