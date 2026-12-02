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
/// that keeps going while song time stands still at the song's end, the
/// last song's card and stats (so they can leave once the next song has
/// begun), and the night stats as last worked out. Fed once per drawn frame
/// by `KaraokeScoreLayer`, with plain values (`Facts`), so tests drive it.
@MainActor
final class KaraokeScoreStage {
    static let shared = KaraokeScoreStage()

    /// One frame's facts: the song, its time and play state, the wall time,
    /// and what the scoring model and the ranking hold.
    struct Facts {
        var song: String?
        var lines: [LyricsFetcher.Line]
        var time: Double
        var playing: Bool
        var wall: Double
        var cardStart: Double?
        var result: KaraokeSongResult?
        var entry: KaraokeRankingEntry?
        var entries: [KaraokeRankingEntry]
        var tonightSince: Date?
        var board = KaraokeLiveBoard()
        var now = Date()
        var upNext: String?
    }

    /// The last song's overlays leaving: when the song changed, the card
    /// clock it had reached, its card, and whether its stats were up.
    struct Leaving: Equatable {
        var at: Double
        var clock: Double?
        var card: KaraokeEndCard?
        var stats: KaraokeNightStats?
    }

    private(set) var clock = KaraokeInterludeClock()
    private(set) var leaving: Leaving?
    /// The last song's card, kept up over the next song while Karaoke holds
    /// that one paused at its start (its pause landed after the track had
    /// moved on): from the card clock it had reached at the change, until
    /// the new song has played for `grace` (`played`: since when) or the
    /// card's own time is up.
    struct Carried: Equatable {
        var card: KaraokeEndCard
        var clock: Double
        var at: Double
        var played: Double?

        /// The next song plays for a moment before Karaoke's pause reaches
        /// the player: only playing on past this lets the card go.
        static let grace = 1.5

        /// When the card starts to leave for the next song playing, if it does.
        var leavesAt: Double? { played.map { $0 + Self.grace } }
        func cardClock(wall: Double) -> Double { clock + (min(wall, leavesAt ?? wall) - at) }
    }
    private(set) var carried: Carried?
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

    func feed(_ facts: Facts, night: KaraokeNight) {
        let wall = facts.wall
        if facts.song != clock.song {
            if clock.song != nil {
                let old = cardClock(wall: wall)
                let statsUp = KaraokeInterlude.statsAge(clock: old, allowed: atEnd(wall: wall)) != nil ? stats : nil
                let cardUp = old.map { $0 >= 0 && $0 < KaraokeCardTimeline.exitAt } ?? false
                // A card still up goes on over the next song while that one
                // stands still at its start; a card already leaving leaves.
                carried = cardUp ? card.flatMap { card in old.map { Carried(card: card, clock: $0, at: wall) } } : nil
                let leavingCard = carried == nil && (old.map { $0 >= 0 && $0 < KaraokeCardTimeline.exitAt + KaraokeExit.clear } ?? false)
                leaving = (leavingCard && card != nil) || statsUp != nil
                    ? Leaving(at: wall, clock: old, card: leavingCard ? card : nil, stats: statsUp) : nil
            }
            clock.update(song: facts.song, playing: true, wall: wall)
            card = nil
            cardKey = nil
            cardEntry = nil
            cardStart = nil
            lastTime = nil
            night.beginSong()
        }
        if let leaving, wall - leaving.at > KaraokeExit.clear + 0.1 || wall < leaving.at { self.leaving = nil }
        if var carried {
            // Paused again within the grace (Karaoke's pause arriving): held.
            if facts.playing { if carried.played == nil { carried.played = wall } }
            else if let leaves = carried.leavesAt, wall < leaves { carried.played = nil }
            let gone = carried.leavesAt.map { wall - $0 > KaraokeExit.clear + 0.1 } ?? false
                || carried.cardClock(wall: wall) > KaraokeCardTimeline.exitAt + KaraokeExit.clear + 0.1 || wall < carried.at
            self.carried = gone ? nil : carried
        }
        // Lines: when the strip comes in and goes.
        let timing = KaraokeScoringModel.timing(of: facts.lines)
        if timing != linesKey {
            linesKey = timing
            firstLine = KaraokeSchedule.sung(facts.lines).first.map { facts.lines[$0].start }
            lastLeave = KaraokeSchedule(lines: facts.lines).entries.last?.leave
        }
        if cardStart != nil, facts.cardStart == nil { clock.restartHold() }
        cardStart = facts.cardStart
        lastTime = facts.time
        // Only standing still once the card is due counts (a pause mid-song
        // doesn't move the card on); the model has already placed the card
        // at a song's stop at its end.
        let late = cardStart.map { facts.time >= $0 - 0.05 } ?? false
        clock.update(song: facts.song, playing: facts.playing || !late, wall: wall)
        // The night: ranges from the board, each result once.
        night.sync(tonightSince: facts.tonightSince)
        night.observe(facts.board)
        night.commit(facts.result, board: facts.board)
        // The card, made once per result.
        if let result = facts.result {
            if result != cardKey || facts.entry?.id != cardEntry {
                cardKey = result
                cardEntry = facts.entry?.id
                card = KaraokeEndCard.make(result: result, entry: facts.entry, entries: facts.entries, now: facts.now,
                                           tonightSince: facts.tonightSince)
            }
        } else {
            card = nil
            cardKey = nil
        }
        // The night stats.
        if facts.entries != statsKey || statsAt.map({ wall - $0 >= Self.statsEvery || wall < $0 }) ?? true {
            statsKey = facts.entries
            statsAt = wall
            let next = KaraokeNightStats.make(entries: facts.entries, now: facts.now, tonightSince: facts.tonightSince,
                                              ranges: night.ranges, upNext: facts.upNext)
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

    /// Whether the song has stood still at its end (the pause between
    /// songs): the night stats show only then.
    func atEnd(wall: Double) -> Bool { clock.held(at: wall) > 0 }

    /// The overlays at `wall`. The scene on screen (`live`) draws the strip
    /// and this song's card and stats; a scene fading out draws the last
    /// song's, leaving (or, before the next song has fed the stage, what it
    /// had), so an exit fades with its own scene.
    func frame(board: KaraokeLiveBoard, time: Double, wall: Double, listening: Bool, reduced: Bool,
               live: Bool = true) -> (strip: KaraokeStripState?, card: KaraokeCardState?, stats: KaraokeStatsState?) {
        if !live, let leaving {
            let age = max(0, wall - leaving.at)
            var cardState: KaraokeCardState?
            var statsState: KaraokeStatsState?
            if let card = leaving.card, let old = leaving.clock {
                let natural = old - KaraokeCardTimeline.exitAt
                let exit = KaraokeExit(age: natural > 0 ? natural + age : age, reduced: reduced)
                if !exit.done { cardState = KaraokeCardState(card: card, motion: KaraokeMotion(age: old, reduced: reduced), exit: exit) }
            }
            if let stats = leaving.stats, let old = leaving.clock {
                let exit = KaraokeExit(age: age, reduced: reduced)
                if !exit.done {
                    statsState = KaraokeStatsState(stats: stats, motion: KaraokeMotion(age: old - KaraokeInterlude.statsStart,
                                                                                       reduced: reduced), exit: exit)
                }
            }
            return (nil, cardState, statsState)
        }
        var strip: KaraokeStripState?
        if live, listening, !board.mics.isEmpty, let first = firstLine, let last = lastLeave {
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
        } else if live, let carried, let phase = KaraokeInterlude.card(clock: carried.cardClock(wall: wall), reduced: reduced) {
            // The last song's card, until this one plays.
            let played = carried.leavesAt.flatMap { wall >= $0 ? KaraokeExit(age: wall - $0, reduced: reduced) : nil }
            let exit = [phase.exit, played].compactMap { $0 }.max { ($0.age ?? -1) < ($1.age ?? -1) } ?? phase.exit
            if !exit.done { cardState = KaraokeCardState(card: carried.card, motion: phase.motion, exit: exit) }
        }
        var statsState: KaraokeStatsState?
        if let stats, KaraokeInterlude.statsAllowed(scoring: true, songsTonight: stats.songsTonight),
           let age = KaraokeInterlude.statsAge(clock: clock, allowed: atEnd(wall: wall)) {
            let change = statsChangedAt.map { wall - $0 }.flatMap { $0 >= 0 && $0 < 2 ? $0 : nil }
            statsState = KaraokeStatsState(stats: stats, motion: KaraokeMotion(age: age, reduced: reduced),
                                           previous: change == nil ? nil : previousStats, changeAge: change)
        }
        return (strip, cardState, statsState)
    }

    /// Whether anything moves at `wall` (so the layer gets every frame,
    /// song time standing still or not): from the card's call until the
    /// stats have settled (or the card has cleared when no stats are due),
    /// a change in the stats, and a last song's overlays leaving.
    func moves(wall: Double, listening: Bool) -> Bool {
        if listening { return true }
        if carried != nil { return true }
        if let leaving, wall >= leaving.at, wall - leaving.at <= KaraokeExit.clear + 0.1 { return true }
        guard let clock = cardClock(wall: wall) else { return false }
        let statsDue = stats != nil && atEnd(wall: wall)
        guard card != nil || statsDue else { return false }
        let end = statsDue ? KaraokeInterlude.statsStart + KaraokeStatsTimeline.settled
            : KaraokeCardTimeline.exitAt + KaraokeExit.clear + 0.1
        if clock >= -0.05, clock <= end { return true }
        if statsDue, let changed = statsChangedAt, wall >= changed, wall - changed < 1.5,
           clock >= KaraokeInterlude.statsStart { return true }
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
    /// Only the scene on screen feeds the scorer and draws the strip; a
    /// scene fading out draws the last song's card or stats leaving.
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
        let frame = stage.frame(board: model.live, time: time, wall: wall, listening: listening, reduced: reduceMotion,
                                live: live)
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
        let ranking = model.ranking
        KaraokeScoreStage.shared.feed(.init(song: song, lines: lines, time: time, playing: playing, wall: wall,
                                            cardStart: model.cardStart, result: model.result, entry: model.rankedEntry,
                                            entries: ranking.entries, tonightSince: ranking.tonightSince, board: model.live,
                                            upNext: QueueLookAhead.shared.nextSong?.title),
                                      night: .shared)
    }
}
