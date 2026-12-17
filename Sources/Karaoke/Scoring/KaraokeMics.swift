import Foundation

// MARK: - Karaoke scoring, round 3: several microphones
//
// The owner picks each microphone beforehand (scoring doesn't listen until
// at least one is picked; there is no "System Input" any more). A pick is a
// device, or one input channel of a device (an interface's Input 2). Each
// pick is scored on its own; the song gets one score, the mean of the mics
// that sang. Every mic's live pitch is drawn on one shared note grid, 2.5
// octaves tall, that follows the voices up and down.
// Design: work/karaoke-mode-renders/round2/score-notes/ (README, round2b,
// round2c).

/// One microphone the owner picked: a Core Audio input device, or one
/// input channel of it, with the name the owner gave it.
struct KaraokeMicPick: Codable, Hashable, Identifiable {
    /// The device's `kAudioDevicePropertyDeviceUID`.
    var uid: String
    /// The 0-based input channel; nil = the whole device mixed to mono.
    var channel: Int?
    /// The owner's name for it ("Lead"); nil or blank = "Mic N".
    var name: String?
    /// The device's name when it was picked ("Scarlett 4i4"), so a pick
    /// can still be named while its device is unplugged.
    var device: String?

    init(uid: String, channel: Int? = nil, name: String? = nil, device: String? = nil) {
        self.uid = uid
        self.channel = channel
        self.name = name
        self.device = device
    }

    /// Stable across renames: the device and channel only. Sessions, live
    /// state and results are keyed by it, so renaming a mic mid-song keeps
    /// its score.
    var id: String { channel.map { "\(uid)#\($0)" } ?? uid }

    /// The name shown for the pick at `index` (0-based, in pick order):
    /// the owner's name, or "Mic N".
    func displayName(index: Int) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? Self.defaultName(index: index) : trimmed
    }

    static func defaultName(index: Int) -> String { "Mic \(index + 1)" }

    /// What it is, for the line under its name: "Scarlett 4i4 · Input 2",
    /// "Shure MV7", from the device's current name (`connected`) or the one
    /// saved when it was picked.
    func sourceName(connected: String? = nil) -> String {
        let device = connected ?? self.device ?? "Unknown Microphone"
        return channel.map { "\(device) · Input \($0 + 1)" } ?? device
    }

    /// "Mic 2 · Scarlett 4i4 · Input 2": its number and what it is.
    func sourceLine(index: Int, connected: String? = nil) -> String {
        "\(Self.defaultName(index: index)) · \(sourceName(connected: connected))"
    }

    /// The mic's colour: an index into the look's accent family (Stage:
    /// karaoke blue, aqua, violet, sky…), in pick order. The palette is the
    /// look's; it wraps when there are more mics than colours.
    static func colourIndex(index: Int, paletteCount: Int) -> Int {
        paletteCount > 0 ? index % paletteCount : 0
    }

    /// The picks with repeats of the same device and channel dropped (the
    /// first kept).
    static func unique(_ picks: [KaraokeMicPick]) -> [KaraokeMicPick] {
        var seen = Set<String>()
        return picks.filter { seen.insert($0.id).inserted }
    }
}

// MARK: - Live, per mic

/// One mic's live state as the screen draws it.
struct KaraokeMicLive: Equatable, Identifiable {
    /// `KaraokeMicPick.id`.
    var id: String
    /// Its place in the picks (Mic 1 is 0): its number and its colour.
    var index: Int
    var name: String
    /// Its trail (absolute MIDI on each point), pop-ups and newest note.
    var state: KaraokeLiveState
    /// Why this mic isn't listening (unplugged, failed), or nil.
    var failure: String?
}

/// Everything the live strip draws, published at once: each mic in pick
/// order, and the one note window they share.
struct KaraokeLiveBoard: Equatable {
    var mics: [KaraokeMicLive] = []
    var view = KaraokeViewFollow()
    /// The song's own melody, as heard (`KaraokeMelody`): the confident
    /// reference of the last `KaraokeScoring.trailSeconds`, oldest first,
    /// for a guide line the UI may draw (nothing draws it yet).
    var reference: [KaraokeReferencePoint] = []
    /// The song's tune known ahead (`KaraokeTune`): its notes around now,
    /// in song time, in the song's one register (`KaraokeGuideRegister`).
    /// Nil when the song has none; empty in a break.
    var guide: [KaraokeTuneNote]?
    /// How far behind now the voices are drawn (`KaraokeVoiceLag`).
    var lag = 0.0

    /// The newest frame time across the mics (song seconds).
    var time: Double { mics.map(\.state.time).max() ?? 0 }

    /// Mic 1's state (the single-trail ribbon draws it).
    var first: KaraokeLiveState { mics.first?.state ?? KaraokeLiveState() }
}

// MARK: - When the voices are drawn

/// A mic's notes come a batch at a time (macOS hands its sound over in
/// pieces, up to about a tenth of a second long) and a little after they
/// were sung. Drawn as they came, the line would grow in jerks behind
/// "now". This is how old the newest note gets before the next batch:
/// drawn that far behind, the line always has its next point and runs on
/// smoothly. It follows the slowest of the last `kept` batches, gradually.
struct KaraokeVoiceLag: Equatable {
    static let least = 0.04
    static let most = 0.35
    static let spare = 0.03
    static let kept = 40
    /// Where it starts: macOS's usual batch and the analysis frame.
    static let start = 0.16

    private(set) var value = KaraokeVoiceLag.start
    private var ages: [Double] = []

    mutating func reset() { self = KaraokeVoiceLag() }

    mutating func add(_ age: Double) {
        // Longer than any batch: a seek, a pause, or the mic opened again.
        guard age.isFinite, age >= 0, age < 0.6 else { return }
        ages.append(age)
        if ages.count > Self.kept { ages.removeFirst(ages.count - Self.kept) }
        let target = min(Self.most, max(Self.least, (ages.max() ?? 0) + Self.spare))
        value += (target - value) * (target > value ? 0.2 : 0.03)
    }
}

// MARK: - What of a trail is a note

/// A trail without its blips and its pinholes, for the strip and the window
/// it sits in. The tracker loses a held note for a moment now and then (a
/// consonant, breath, the room); a gap of up to `bridge` s between two
/// points that don't leap is joined, so one note is one line. A stretch of
/// pitch that leaps in from its neighbours and is gone within `shortest` is
/// a slip of the tracker, not a note. Display only; the scorer keeps every
/// frame. Pure.
enum KaraokeSteadyTrail {
    /// Neighbouring points further apart than this (semitones) are a leap:
    /// separate notes, never joined by a line.
    static let leap = 2.5
    /// A stretch between leaps or silences lasts at least this long (s). A
    /// new note therefore shows this much after it begins.
    static let shortest = 0.06
    /// Gaps up to this long (s) inside a note are joined.
    static let bridge = 0.09

    static func leaps(_ a: Double, _ b: Double) -> Bool { abs(a - b) > leap }

    static func steady(_ trail: [KaraokeLiveState.Point]) -> [KaraokeLiveState.Point] {
        // Joined first, so a note full of pinholes isn't taken for blips;
        // again after, over the holes the blips leave.
        joined(withoutBlips(joined(trail)))
    }

    /// Short gaps filled along the line between their two sides.
    static func joined(_ trail: [KaraokeLiveState.Point]) -> [KaraokeLiveState.Point] {
        var out = trail
        var last: Int?
        for k in trail.indices {
            guard let midi = trail[k].midi else { continue }
            if let from = last, k - from > 1, let before = trail[from].midi, !leaps(before, midi) {
                let span = trail[k].time - trail[from].time
                if span > 0, span <= bridge + KaraokePitch.hopSeconds + 1e-6 {
                    for hole in (from + 1)..<k {
                        let share = (trail[hole].time - trail[from].time) / span
                        out[hole].midi = before + (midi - before) * share
                    }
                }
            }
            last = k
        }
        return out
    }

    /// The trail as far as `time`, its last point exactly there: what is
    /// drawn at `time` when the notes after it have already come.
    static func cut(_ trail: [KaraokeLiveState.Point], at time: Double) -> [KaraokeLiveState.Point] {
        guard let next = trail.firstIndex(where: { $0.time > time }) else { return trail }
        guard next > 0 else { return [] }
        var out = Array(trail[..<next])
        let a = trail[next - 1], b = trail[next]
        if let from = a.midi, let to = b.midi, !leaps(from, to), b.time > a.time, b.time - a.time < 0.1 {
            out.append(.init(time: time, cents: nil, midi: from + (to - from) * (time - a.time) / (b.time - a.time)))
        }
        return out
    }

    private static func withoutBlips(_ trail: [KaraokeLiveState.Point]) -> [KaraokeLiveState.Point] {
        var out = trail
        var i = 0
        while i < trail.count {
            guard var last = trail[i].midi else { i += 1; continue }
            var j = i
            while j + 1 < trail.count, let next = trail[j + 1].midi, !leaps(last, next) { last = next; j += 1 }
            if trail[j].time - trail[i].time + KaraokePitch.hopSeconds < shortest - 1e-6 {
                for k in i...j { out[k].midi = nil; out[k].cents = nil }
            }
            i = j + 1
        }
        return out
    }
}

// MARK: - The shared note window (round 2c follow rule)

/// The note window every mic's trail is drawn on: `span` semitones, centred
/// on `centre` (a fractional MIDI note), following the voices. Step it with
/// each live update's dt; it is a pure function of the voices and dt.
///
/// Each step:
/// 1. For each mic voiced in the last `window` s: m = the median of its
///    voiced notes over that time; its head is its newest voiced note.
///    Mics silent that long are left out.
/// 2. Target: the midpoint of the lowest and highest median (one mic: m).
/// 3. When every head fits (highest − lowest ≤ span − 2·margin), the target
///    is clamped so each head sits at least `margin` inside an edge.
///    Otherwise it stays at the midpoint and voices outside show as chevrons.
/// 4. c += (target − c)·(1 − e^(−dt/τ)), τ = `tau`, or `fastTau` while the
///    heads fit and one is within `nearEdge` of an edge or outside.
/// 5. Before anyone sings the centre is `startCentre`; the first target is
///    taken at once.
/// When the song's notes ahead are known, their range on the strip counts as
/// one more voice (its middle among the medians, its ends among the heads),
/// never shown as a chevron: they stay in view while nobody sings, and are
/// what the window starts on.
struct KaraokeViewFollow: Equatable {
    /// Semitones shown (2.5 octaves).
    static let span = 30.0
    /// Heads are kept this far (semitones) inside an edge when they fit.
    static let margin = 3.0
    /// The widest spread of heads that fits with the margin: 24 semitones.
    static var fitSpread: Double { span - 2 * margin }
    /// A head this close to an edge (or past it) speeds the follow up.
    static let nearEdge = 2.0
    /// Easing time constants (s).
    static let tau = 0.30
    static let fastTau = 0.12
    /// Notes looked at for each mic's median (s).
    static let window = 1.5
    /// D♯4: where the window sits before anyone sings.
    static let startCentre = 63.0

    /// One voiced mic as the follow sees it.
    struct Voice: Equatable {
        var id: String
        var index: Int
        /// Median note of the last `window` s, and the newest voiced note.
        var median: Double
        var head: Double
    }

    enum Edge: Equatable { case above, below }

    /// A voice outside the window: drawn on the edge it left by, at "now",
    /// in its colour with its tag and note.
    struct Chevron: Equatable {
        var id: String
        var index: Int
        var edge: Edge
        var midi: Double
    }

    private(set) var centre = KaraokeViewFollow.startCentre
    /// Whether anyone has sung yet, or notes ahead came (the first target is
    /// snapped to).
    private(set) var started = false
    /// Voices outside the window after the last step.
    private(set) var chevrons: [Chevron] = []
    /// Where the last step was heading, and how fast (for `centre(after:)`).
    private var aim = KaraokeViewFollow.startCentre
    private var aimTau = KaraokeViewFollow.tau

    /// The centre `dt` seconds after the last step, still heading where that
    /// step was: the board comes about 30 times a second, and a window drawn
    /// only where the steps left it would jerk the whole strip.
    func centre(after dt: Double) -> Double {
        guard started, dt.isFinite else { return centre }
        return centre + (aim - centre) * (1 - exp(-min(0.2, max(0, dt)) / aimTau))
    }

    /// Where the window was after each of the last steps (song s).
    struct Mark: Equatable { var time: Double; var centre: Double }
    private(set) var marks: [Mark] = []
    /// Long enough to reach back past `KaraokeVoiceLag.most`.
    static let marksKept = 0.8

    /// Remembers where the last step left the window, at song time `time`.
    mutating func mark(_ time: Double) {
        marks.removeAll { $0.time >= time || $0.time < time - Self.marksKept }
        marks.append(Mark(time: time, centre: centre))
    }

    /// The centre at song time `time`, on the way between two steps: drawn
    /// behind now like the voices, the window glides though its steps come
    /// a batch at a time and each knows better than the last where to go.
    func centre(at time: Double) -> Double {
        guard let last = marks.last, let first = marks.first else { return centre }
        if time >= last.time { return centre(after: time - last.time) }
        guard time > first.time, let next = marks.firstIndex(where: { $0.time > time }), next > 0 else { return first.centre }
        let a = marks[next - 1], b = marks[next]
        return a.centre + (b.centre - a.centre) * (time - a.time) / (b.time - a.time)
    }

    var low: Double { centre - Self.span / 2 }
    var high: Double { centre + Self.span / 2 }

    /// The voice for one mic's live state at `now` (song s), or nil when it
    /// hasn't been voiced in the last `window` s.
    static func voice(id: String, index: Int, state: KaraokeLiveState, now: Double) -> Voice? {
        let steady = KaraokeSteadyTrail.steady(state.trail)
        let trail = steady.contains { $0.midi != nil && $0.time >= now - window } ? steady : state.trail
        let notes = trail.filter { $0.time >= now - window && $0.time <= now + 1e-9 }.compactMap(\.midi)
        guard let head = notes.last else { return nil }
        return Voice(id: id, index: index, median: KaraokePitchSmoother.median(notes), head: head)
    }

    /// Where the window wants to be, and whether every head fits; `guide`
    /// is the lowest to highest of the notes ahead on the strip.
    static func target(_ voices: [Voice], guide: ClosedRange<Double>? = nil) -> (target: Double, fits: Bool)? {
        var medians: [Double] = voices.map(\.median), heads: [Double] = voices.map(\.head)
        if let guide {
            medians.append((guide.lowerBound + guide.upperBound) / 2)
            heads += [guide.lowerBound, guide.upperBound]
        }
        guard let lowest = medians.min(), let highest = medians.max(),
              let lowHead = heads.min(), let highHead = heads.max() else { return nil }
        var target = (lowest + highest) / 2
        let fits = highHead - lowHead <= fitSpread + 1e-9
        if fits {
            let reach = span / 2 - margin
            target = min(max(target, highHead - reach), lowHead + reach)
        }
        return (target, fits)
    }

    /// Whether the follow runs fast: the heads fit and one is near or past
    /// an edge of the window centred on `centre`.
    static func isFast(_ voices: [Voice], centre: Double, fits: Bool) -> Bool {
        fits && voices.contains { abs($0.head - centre) > span / 2 - nearEdge }
    }

    /// Moves the window `dt` seconds on, towards `voices` and the notes
    /// ahead (`guide`, their lowest to highest).
    mutating func step(_ voices: [Voice], dt: Double, guide: ClosedRange<Double>? = nil) {
        if let aim = Self.target(voices, guide: guide) {
            if !started {
                centre = aim.target
                started = true
                self.aim = aim.target
            } else {
                let tau = Self.isFast(voices, centre: centre, fits: aim.fits) ? Self.fastTau : Self.tau
                let elapsed = dt.isFinite ? max(0, dt) : 0
                centre += (aim.target - centre) * (1 - exp(-elapsed / tau))
                self.aim = aim.target
                aimTau = tau
            }
        }
        let low = self.low, high = self.high
        chevrons = voices.compactMap { voice in
            if voice.head > high { return Chevron(id: voice.id, index: voice.index, edge: .above, midi: voice.head) }
            if voice.head < low { return Chevron(id: voice.id, index: voice.index, edge: .below, midi: voice.head) }
            return nil
        }
    }

    /// Back to the start (a new song).
    mutating func reset() { self = KaraokeViewFollow() }
}

// MARK: - The song's one score

/// A song's result: each mic's breakdown, and the one score of the mics
/// that sang. Nil (no card) when no mic sang.
struct KaraokeSongResult: Equatable {
    /// A mic counts as having sung with at least this share of the lyric
    /// words' time voiced (`KaraokeScore.Details.voicedShare`); bleed from a
    /// neighbour or an idle open mic stays under it.
    static let sangShare = 0.20

    struct Mic: Equatable, Identifiable {
        var id: String
        var index: Int
        var name: String
        var score: KaraokeScore
        var sang: Bool { score.details.voicedShare >= KaraokeSongResult.sangShare }
    }

    /// Every mic that listened, in pick order.
    let mics: [Mic]
    /// The rounded mean of the singing mics' totals (0…100).
    let total: Int

    /// Nil when no mic sang.
    init?(mics: [Mic]) {
        guard let total = Self.combined(mics.filter(\.sang).map(\.score.total)) else { return nil }
        self.mics = mics.sorted { $0.index < $1.index }
        self.total = total
    }

    /// The mics that sang, in pick order.
    var singers: [Mic] { mics.filter(\.sang) }
    var singerNames: [String] { singers.map(\.name) }
    /// "Lead", "Lead & Alto", "Lead, Alto & Bass".
    var who: String { Self.joined(singerNames) }

    /// The one score: the mean of `totals`, rounded half away from zero
    /// (93 and 99 give 96; 93 and 98 give 96). Nil for none.
    static func combined(_ totals: [Int]) -> Int? {
        guard !totals.isEmpty else { return nil }
        let mean = Double(totals.reduce(0, +)) / Double(totals.count)
        return Int(mean.rounded(.toNearestOrAwayFromZero))
    }

    static func joined(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) & \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + " & " + names[names.count - 1]
        }
    }
}
