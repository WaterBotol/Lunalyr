import Foundation

// MARK: - Karaoke scoring on screen: motion
//
// The curves and timelines of the live strip, the D3 end card and the night
// stats (work/karaoke-mode-renders/round2/round2e/README.md, "Motion" a, b
// and c). Everything is a pure function of an age in seconds, so a frame at
// a given song time (and wall time, while the song stands still at its
// end) always draws the same. Under Reduce Motion every piece is a 180 ms
// smoothstep fade, with no movement, scale, count-up, draw or bloom.

extension Easing {
    /// `LunalyrDesign.Motion.CA.easeOut`, cubic-bezier(0.22, 1, 0.36, 1),
    /// driven from a value 0…1 instead of a Core Animation clock.
    static func easeOut(_ x: Double) -> Double { bezier(x, 0.22, 1, 0.36, 1) }
    /// `LunalyrDesign.Motion.CA.easeIn`, cubic-bezier(0.3, 0, 1, 1).
    static func easeIn(_ x: Double) -> Double { bezier(x, 0.3, 0, 1, 1) }

    /// A CSS-style cubic-bezier timing curve: x in 0…1 (clamped) to y.
    static func bezier(_ x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
        let x = min(max(x.isFinite ? x : 0, 0), 1)
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        func bx(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t }
        func by(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t }
        var low = 0.0, high = 1.0
        for _ in 0..<32 {
            let mid = (low + high) / 2
            if bx(mid) < x { low = mid } else { high = mid }
        }
        return by((low + high) / 2)
    }
}

/// One piece's progress along a timeline: `age` seconds since the timeline
/// started (nil draws it settled).
struct KaraokeMotion: Equatable {
    var age: Double?
    var reduced = false

    static let settled = KaraokeMotion()

    /// Reduce Motion's fade.
    static let reducedFade = WallpaperMotion.reducedDissolve

    /// The progress (0…1) of a piece starting at `start` and taking
    /// `duration`: critically damped (`settle`) or easeOut. Under Reduce
    /// Motion every piece fades in together over 180 ms.
    func progress(_ start: Double, _ duration: Double, settle: Bool = false) -> Double {
        guard let age else { return 1 }
        if reduced { return Easing.smoothstep(age / Self.reducedFade) }
        let t = age - start
        guard t > 0 else { return 0 }
        return settle ? Easing.settle(t, duration) : Easing.easeOut(t / duration)
    }

    /// What is left to travel (px at 1080p) at progress `k`; none under Reduce Motion.
    func rise(_ k: Double, _ distance: Double) -> Double { reduced ? 0 : (1 - k) * distance }
}

/// How an overlay leaves: the content fades and lifts, the scrim follows
/// (a's exit, also b's). `age` is seconds since the exit began (nil: not
/// leaving).
struct KaraokeExit: Equatable {
    var age: Double?
    var reduced = false

    static let content = 0.25
    static let scrimDelay = 0.10
    static let scrim = 0.35
    static let lift = 12.0
    /// Clear by this long after the exit begins.
    static var clear: Double { scrimDelay + scrim }

    var content: Double {
        guard let age else { return 1 }
        if reduced { return 1 - Easing.smoothstep(age / KaraokeMotion.reducedFade) }
        return 1 - Easing.easeIn(age / Self.content)
    }

    var scrim: Double {
        guard let age else { return 1 }
        if reduced { return 1 - Easing.smoothstep(age / KaraokeMotion.reducedFade) }
        return 1 - Easing.easeIn((age - Self.scrimDelay) / Self.scrim)
    }

    /// px at 1080p, upwards.
    var lift: Double {
        guard let age, !reduced else { return 0 }
        return Easing.easeIn(age / Self.content) * Self.lift
    }

    var done: Bool {
        guard let age else { return false }
        return age >= (reduced ? KaraokeMotion.reducedFade : Self.clear) - 1e-9
    }
}

// MARK: - Timelines (s from the start of each)

/// a. The D3 end card.
enum KaraokeCardTimeline {
    static let scrim = (start: 0.0, duration: 0.40)
    static let names = (start: 0.15, duration: 0.45)
    static let song = (start: 0.23, duration: 0.45)
    static let countUp = (start: 0.30, duration: 1.20)
    /// The score fades in over the first part of its count.
    static let scoreFade = 0.20
    static let slash = (start: 1.45, duration: 0.30)
    static let newRule = (start: 1.60, duration: 0.40)
    static let newText = (start: 1.75, duration: 0.30)
    static let footnote = (start: 1.90, duration: 0.30)
    static let header = (start: 0.55, duration: 0.40)
    static let rowsStart = 0.70
    static let rowStagger = 0.07
    static let row = 0.40
    static let leaderDelay = 0.15
    static let leader = 0.35
    static let light = (start: 2.15, duration: 0.30)
    /// Rise distances (px at 1080p).
    static let nameRise = 24.0
    static let rowRise = 16.0
    static let slashDrop = 18.0
    static let slashScale = 0.12
    static let newSlide = 10.0
    /// Everything is in by then.
    static let settled = 2.45
    /// Held this long once in, then it leaves.
    static let hold = 6.0
    /// When the card starts to leave (s after it was called).
    static var exitAt: Double { settled + hold }
    /// The new row's accent wash at its peak.
    static let washPeak = 0.22
}

/// b. The night stats (N1 · Columns), on the card's timeline.
enum KaraokeStatsTimeline {
    static let scrim = (start: 0.0, duration: 0.40)
    static let header = (start: 0.10, duration: 0.35)
    static let name = (start: 0.15, duration: 0.45)
    static let countUp = (start: 0.30, duration: 1.00)
    static let best = (start: 1.25, duration: 0.30)
    static let newRule = (start: 1.40, duration: 0.40)
    static let newText = (start: 1.55, duration: 0.30)
    static let rowsStart = 0.55
    static let rowStagger = 0.08
    static let row = 0.40
    static let leaderDelay = 0.15
    static let leader = 0.35
    static let span = (start: 0.95, duration: 0.50)
    static let footer = (start: 0.50, duration: 0.35)
    /// Columns follow each other by this much.
    static let columnStagger = 0.09
    /// A change while up: the best rolls on from the last figure, the span
    /// moves along the scale, "New" comes back.
    static let recount = 0.60
    static let spanMove = 0.45
    static let newAgain = 0.70
    static let newAgainDuration = 0.40
    static let nameRise = 24.0
    static let rowRise = 16.0
    static let bestDrop = 18.0
    static var settled: Double { span.start + span.duration + 2 * columnStagger + 0.6 }
}

/// c. The live strip.
enum KaraokeStripTimeline {
    /// It comes in this long before the first sung line.
    static let lead = 1.6
    static let appearFade = 0.30
    static let appearSlide = 0.45
    static let appearFrom = -48.0
    /// A voice entering (its first voiced frame after `quiet` s without one).
    static let pop = 0.28
    static let popFrom = 0.4
    static let quiet = KaraokeViewFollow.window
    static let chevronIn = 0.12
    static let chevronOut = 0.16
    /// It leaves this long after the last line has gone.
    static let leaveAfter = 0.6
    static let leave = 0.25
    static let leaveTo = -32.0

    /// The strip's opacity and its x offset (px at 1080p): in from
    /// `appearAge` 0, out from `leaveAge` 0.
    static func presence(appearAge: Double, leaveAge: Double, reduced: Bool) -> (opacity: Double, x: Double) {
        if reduced {
            return (Easing.smoothstep(appearAge / KaraokeMotion.reducedFade)
                    * (1 - Easing.smoothstep(leaveAge / KaraokeMotion.reducedFade)), 0)
        }
        guard appearAge > 0 else { return (0, appearFrom) }
        let opacity = Easing.easeOut(appearAge / appearFade) * (1 - Easing.easeIn(leaveAge / leave))
        let x = appearFrom * (1 - Easing.settle(appearAge, appearSlide))
            + (leaveAge > 0 ? leaveTo * Easing.easeIn(leaveAge / leave) : 0)
        return (opacity, x)
    }

    /// A head's scale `age` s after its voice entered.
    static func pop(age: Double?, reduced: Bool) -> Double {
        guard let age, !reduced else { return 1 }
        return popFrom + (1 - popFrom) * Easing.settle(max(0, age), pop)
    }

    /// A chevron's opacity: `outside` s since its voice left the window
    /// (nil: inside), or `back` s since it came back in.
    static func chevron(outside: Double?, back: Double?, reduced: Bool) -> Double {
        if let outside {
            return reduced ? Easing.smoothstep(outside / KaraokeMotion.reducedFade) : Easing.easeOut(outside / chevronIn)
        }
        guard let back else { return 0 }
        return reduced ? 1 - Easing.smoothstep(back / KaraokeMotion.reducedFade) : 1 - Easing.easeIn(back / chevronOut)
    }
}

// MARK: - Between songs: the card, then the night stats

/// When the card and the night stats show, on one clock: song seconds since
/// the card was called, plus the wall seconds song time stood still since
/// (Karaoke pauses each song just before its end, so song time stops while
/// the card and stats play). Pure.
enum KaraokeInterlude {
    /// The stats come in once the card has cleared.
    static var statsStart: Double { KaraokeCardTimeline.exitAt + KaraokeExit.clear }

    /// The card's motion at card clock `clock` (nil: not called yet).
    static func card(clock: Double?, reduced: Bool) -> (motion: KaraokeMotion, exit: KaraokeExit)? {
        guard let clock, clock >= 0 else { return nil }
        let exitAge = clock - KaraokeCardTimeline.exitAt
        let exit = KaraokeExit(age: exitAge >= 0 ? exitAge : nil, reduced: reduced)
        if exit.done { return nil }
        return (KaraokeMotion(age: clock, reduced: reduced), exit)
    }

    /// Whether the night stats may show: Scoring on and more than one song
    /// sung tonight.
    static func statsAllowed(scoring: Bool, songsTonight: Int) -> Bool {
        scoring && songsTonight > 1
    }

    /// The stats' own clock (nil: not up).
    static func statsAge(clock: Double?, allowed: Bool) -> Double? {
        guard allowed, let clock else { return nil }
        let age = clock - statsStart
        return age >= 0 ? age : nil
    }
}

/// The song clock that keeps going while song time stands still: the
/// karaoke layer feeds it the song, whether it plays and the wall time
/// (seconds), each time one of them changes. A value type, so its rules are
/// tested on their own; `KaraokeScoreLayer` keeps one for the app.
struct KaraokeInterludeClock: Equatable {
    private(set) var song: String?
    /// Wall seconds song time stood still, this song, before `pausedSince`.
    private(set) var pausedTotal = 0.0
    /// Wall time the song last stopped at, while stopped.
    private(set) var pausedSince: Double?
    /// The wall time the song last changed at, and the card clock the last
    /// song had reached then (for the card or stats to leave).
    private(set) var changedAt: Double?
    private(set) var lastClockAtChange: Double?

    /// The song and its play state now. `clock` is the card clock the song
    /// had just before (its card's exit starts from it).
    mutating func update(song: String?, playing: Bool, wall: Double, clock: Double? = nil) {
        if song != self.song {
            if self.song != nil {
                changedAt = wall
                lastClockAtChange = clock
            }
            self.song = song
            pausedTotal = 0
            pausedSince = playing ? nil : wall
            return
        }
        if playing, let since = pausedSince {
            pausedTotal += max(0, wall - since)
            pausedSince = nil
        } else if !playing, pausedSince == nil {
            pausedSince = wall
        }
    }

    /// The card went (the song skipped back): its time starts over.
    mutating func restartHold() {
        pausedTotal = 0
        if pausedSince != nil { pausedSince = nil }
    }

    /// Wall seconds song time has stood still this song, at `wall`.
    func held(at wall: Double) -> Double {
        pausedTotal + (pausedSince.map { max(0, wall - $0) } ?? 0)
    }

    /// Seconds since the song changed (the last song's card or stats leave
    /// on this), or nil.
    func sinceChange(at wall: Double) -> Double? { changedAt.map { max(0, wall - $0) } }
}
