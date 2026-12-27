import Foundation
import simd

/// What the visualisers draw from: the spectrum now and over the last six
/// seconds, the instruments apart, the tune, the newest hits, and how far the
/// music has carried the scene.
///
/// Nothing here jumps. Every part of the sound pulls a weight on a spring, a
/// hit is a push that swells and dies away, and the louder the music, the
/// faster a scene flows and the further it moves. (The owner, 25 Dec 2026:
/// "really jerky", "all of these react to music pretty badly". They were moved
/// straight by the levels, each blown up to its full range against its own
/// last second and a half: over a real song a quiet opening moved them nearly
/// as much as the chorus.) Large things have slow springs and small ones
/// quick, as in other visualisers: MilkDrop's damped `bass_att` and running
/// `time`, VoxelWall's "too little smoothing looks nervous".
struct SceneSound {
    /// A weight on a spring that comes to rest without swinging past.
    struct Spring: Equatable {
        var at: Float = 0, speed: Float = 0
        /// What is pressing on it, and for how much longer.
        private var press: Float = 0, left: Float = 0
        init(at: Float = 0) { self.at = at }

        /// `quick`: how fast it follows; it is most of the way in 2 / `quick` seconds.
        mutating func pull(to wanted: Float, quick: Float, _ step: Float) {
            let pressed = min(step, left)
            if pressed > 0 { settle(to: wanted + press, quick, pressed); left -= pressed }
            if step > pressed { settle(to: wanted, quick, step - pressed) }
        }
        /// Struck: pressed for a moment, so that it swells to about `much`
        /// and comes back. (A knock would have it half way there by the next
        /// frame.)
        mutating func strike(_ much: Float, quick: Float) { press = max(0, much - 0.5 * max(0, at)) * 2.3; left = 1.3 / quick }
        /// (Exact for a target that holds through the step, so it is the same
        /// at 15 frames a second as at 120.)
        private mutating func settle(to wanted: Float, _ quick: Float, _ step: Float) {
            let away = at - wanted, push = (speed + quick * away) * step, fade = exp(-quick * step)
            speed = (speed - quick * push) * fade
            at = wanted + (away + push) * fade
        }
    }
    /// How full the music is against the fullest it has been lately: near
    /// nothing in a quiet opening, all the way in a chorus.
    struct Fullness: Equatable {
        private var lifting = Spring(at: 0.5), loud: Float = 0, fullest: Float = 0.5
        var lift: Float { min(1, max(0, lifting.at)) }

        /// `level`: how loud a band is now.
        mutating func hear(_ step: Float, _ level: (Int) -> Float) {
            // Mostly the low end: a song opens up when the bass and the drums
            // come in, however loud what played before them.
            func mean(_ range: Range<Int>) -> Float { range.reduce(Float(0)) { $0 + level($1) } / Float(range.count) }
            loud += (0.40 * mean(0..<SceneSound.bands) + 0.60 * mean(2..<16) - loud) * (1 - exp(-step / 0.5))
            fullest = max(0.25, fullest + (loud - fullest) * (1 - exp(-step / (loud > fullest ? 1.2 : 18))))
            lifting.pull(to: SceneSound.smooth((loud / fullest - 0.50) / 0.42), quick: 2.4, step)
        }
        /// Nothing is listened to.
        mutating func rest(_ step: Float) { lifting.pull(to: 0.5, quick: 2.4, step) }
        /// How fast a scene runs with it: 1 is a scene's own pace.
        /// (Never faster than that under Reduce Motion.)
        func pace(calm: Bool) -> Double { Self.pace(lift, calm: calm) }
        static func pace(_ lift: Float, calm: Bool) -> Double { min(calm ? 1 : 2, 0.55 + 0.75 * Double(lift)) }
    }
    static let bands = 64, hits = 24, rows = 160
    /// Rows of history a second.
    static let rate = 26.0
    static let floats = bands + hits * 4 + 4 + 8 + rows * 2 + rows * bands + 4 + 8 + bands + 4

    /// What moves the city's road: the music itself. It has three streams, each
    /// with its own part of the sound: towards you the low notes and the kick,
    /// away from you the middle ones and the snare, and the high ones and the
    /// hats for whatever has a third. The louder its part, the faster a stream
    /// runs, and a beat pushes it on, at once and then easing off. (The owner,
    /// 26 Dec 2026: "how does sound affect streak movement? it doesnt seem very
    /// good".) It is never less than rolling, and so never goes back.
    struct Road: Equatable {
        static let rolls: Float = 6
        private(set) var pace = SIMD3<Float>(repeating: rolls), gone = SIMD3<Double>()
        /// How hard each is being pushed, 0...1 and a little over.
        private(set) var push = SIMD3<Float>()

        mutating func hit(_ stream: Int, _ strength: Float) { push[stream] = max(push[stream], min(1.2, 0.35 + 0.85 * strength)) }
        mutating func roll(_ step: Double, loud: SIMD3<Float>, lift: Float, resting: Float) {
            let dt = Float(step)
            for k in 0..<3 {
                let wanted = Self.rolls + (1 - resting) * (7 * lift + 20 * loud[k] * loud[k] + 34 * push[k])
                pace[k] += (wanted - pace[k]) * (1 - exp(-dt / (wanted > pace[k] ? 0.035 : 0.16)))
                gone[k] = (gone[k] + step * Double(pace[k])).truncatingRemainder(dividingBy: 1_048_576)
                push[k] *= exp(-dt / 0.20)
            }
        }
    }
    private(set) var road = Road()
    /// How long ago the newest hit of each kind was that a car was asked for.
    private var called = [Double](repeating: 60, count: 3)

    private(set) var spectrum = [Float](repeating: 0, count: bands)
    private(set) var newest = [SIMD4<Float>](repeating: SIMD4(60, 0, 0, 0), count: hits)
    private(set) var history = [Float](repeating: 0, count: rows * bands)
    private(set) var row = 0
    private(set) var phase = 0.0
    private var last: Double?
    /// How far the slow swell has taken over: all the way when nothing is
    /// listened to, and in a rest of a second or two.
    private(set) var resting: Float = 0
    private var silentFor = 0.0
    /// 0...1: the music is being listened to and has just stopped (a pause, the
    /// gap before a song): the scene lies down. Not when nothing is listened to
    /// at all; and once it has been silent for `patience`, it moves slowly by
    /// itself again, as a live wallpaper does (the owner, 26 Dec 2026: "when no
    /// songs are playing … id like for there still to be movement").
    private(set) var hushed: Float = 1
    private var quietFor = 1.0
    static let patience = 4.0
    /// Each band against the quietest and the loudest it has been in the last
    /// several seconds: a finished record is loud all the time, and against
    /// its average alone a band moved over an eighth of its range.
    private var floor = [Float](repeating: 0, count: bands), ceiling = [Float](repeating: 0.2, count: bands)
    /// The instruments apart, 0...1 each, as `SoundTypeDetector` hears them,
    /// each against its own last seconds too.
    struct Voices: Equatable { var kick: Float = 0, snare: Float = 0, hat: Float = 0, bass: Float = 0, vocal: Float = 0, pad: Float = 0, pitch: Float = 0.5, rise: Float = 0 }
    private(set) var voices = Voices()
    private var form = [Spring](repeating: Spring(), count: bands)
    /// How far each band stands out from its own last second, 0...1: what comes
    /// in stands up, what is held steady lies low again. In a loud song the
    /// bands themselves hardly fall between two notes, and whatever they moved
    /// stood high all the time; with the sound off nobody could have followed
    /// it (the owner, 27 Dec 2026: "actually seeing the music through the
    /// screen"). It is never more than the band is loud: against its last
    /// second alone a quiet opening moved a scene as much as a chorus.
    private(set) var standing = [Float](repeating: 0, count: bands)
    private var lately = [SIMD2<Float>](repeating: SIMD2(0, 0.2), count: bands)
    private var springs = [Spring](repeating: Spring(at: 0), count: 8), struck = [Double](repeating: 60, count: 3)
    private var fullness = Fullness()
    /// The lead and the low end as one follows them by ear, 0...1 each: the loudest few of the bands they lie in, and
    /// nothing in the gaps between two notes. (`Voices.vocal` and `.bass` are what the detector makes of the instruments,
    /// eased over a third of a second. Held against two songs those said very little of what was sung and played: 0.16 and
    /// 0.29 of 1, these 0.70 and 0.60.)
    private(set) var sung: Float = 0, low: Float = 0

    /// The kick for a scene in which it lights up much of the picture: how long ago, how strong, its own number. Never more
    /// than three in a second, however fast the song: past that a large flash can set off a seizure in people who are
    /// sensitive to it. (`newest` has every kick, for whatever only moves or glints.)
    private(set) var flash = SIMD4<Float>(60, 0, 0, 0)
    static let betweenFlashes: Float = 0.36
    /// Since the last one began to show.
    private var sinceFlash: Float = 60

    /// Where the tune's pitch is between the lowest and the highest it has been
    /// lately: a tune keeps to about an octave of the four that are heard.
    private var tuneLow: Float = 0.32, tuneHigh: Float = 0.52
    var lift: Float { fullness.lift }
    /// How far the music has carried the scene, in seconds of its own: it runs
    /// at half pace through a quiet passage and at more than twice through a
    /// full one. (Starts again after 32,768, half a day of it.)
    private(set) var run = 0.0
    /// The tune: how high the lead is (0 low, 1 high) and how strong, row by row as the history is.
    private(set) var melody = [SIMD2<Float>](repeating: SIMD2(0.5, 0), count: rows)
    private var tops = SIMD3<Float>(repeating: 0.35)
    /// Hits found here, where the detector finds none: a burst across the
    /// bands a kick, a snare or a hi-hat is made of. Under a wall of guitars
    /// it heard neither snare nor hat. (`alone`: found while it had been
    /// silent for a while; only those are shown.)
    private struct Strikes { var ages = [Double](repeating: 60, count: 8), strengths = [Float](repeating: 0, count: 8), alone = [Bool](repeating: false, count: 8), usual: Float = 0.05, since = 60.0, heardSince = 60.0 }
    private var strikes = [Strikes](repeating: Strikes(), count: 3), now = [Float](repeating: 0, count: bands), trail = [Float](repeating: 0, count: bands)
    private static let ranges = [2..<11, 24..<44, 50..<64]

    /// `sound` at `clock` (the capture clock), for a frame at `time` on the
    /// scene's own clock, which stops with the wallpaper.
    mutating func advance(_ sound: AudioSnapshot?, clock: Double, time: Double, sensitivity: Double = 1, calm: Bool = false) {
        let step = min(0.1, max(0, time - (last ?? time - 1 / 60)))
        if last == nil {
            for back in 0..<Self.rows { for i in 0..<Self.bands { history[(Self.rows - back) % Self.rows * Self.bands + i] = Self.idle(i, at: time - Double(back) / Self.rate) } }
            for i in 0..<Self.bands { spectrum[i] = Self.idle(i, at: time); form[i].at = spectrum[i] }
            springs[6].at = 0.5
        }
        last = time
        silentFor = (sound?.level ?? 0) > 0.02 ? 0 : silentFor + step
        resting += ((sound == nil || silentFor > 1.5 ? 1 : 0) - resting) * (1 - exp(-Float(step) / 0.7))
        quietFor = sound == nil || (sound?.level ?? 0) > 0.02 ? 0 : quietFor + step
        let alone = quietFor > Self.patience
        hushed += ((quietFor > 0.25 && !alone ? 1 : 0) - hushed) * (1 - exp(-Float(step) / (alone ? 3 : quietFor > 0.25 ? 0.8 : 0.35)))
        let gain = Float(min(3, max(0.3, sensitivity.isFinite ? sensitivity : 1))) * (calm ? 0.55 : 1), dt = Float(step)
        if let sound, !alone {
            fullness.hear(dt) { Self.level($0, of: sound) }
        } else { fullness.rest(dt) }
        let reach = min(1.15, (0.42 + 0.68 * lift) * gain), held = resting
        run = (run + step * Double((0.45 + 1.55 * lift * lift) * (1 - held) + 1.0 * held) * (calm ? 0.6 : 1)).truncatingRemainder(dividingBy: 32_768)
        for i in 0..<Self.bands {
            var wanted = Self.idle(i, at: time)
            if let sound {
                let raw = Self.level(i, of: sound)
                floor[i] += (raw - floor[i]) * (1 - exp(-dt / (raw < floor[i] ? 0.12 : 7)))
                ceiling[i] += (raw - ceiling[i]) * (1 - exp(-dt / (raw > ceiling[i] ? 0.05 : 6)))
                let there = Self.smooth((ceiling[i] - 0.02) / 0.16), span = max(ceiling[i] - floor[i], 0.10 + 0.05 * ceiling[i])
                now[i] = min(1.1, max(0, (raw - floor[i]) / span) * there)
                wanted = now[i] * reach + (wanted - now[i] * reach) * resting
            }
            // Low notes are heavy and high ones light.
            form[i].pull(to: wanted, quick: 8 + 7 * Float(i) / Float(Self.bands - 1), dt)
            spectrum[i] = min(1.1, max(0, form[i].at))
            let at = spectrum[i]
            lately[i].x += (at - lately[i].x) * (1 - exp(-dt / (at < lately[i].x ? 0.05 : 0.9)))
            lately[i].y += (at - lately[i].y) * (1 - exp(-dt / (at > lately[i].y ? 0.05 : 0.9)))
            // (It comes up quickly and sinks back slower, so what it moves is not shaken.)
            let stands = min(1, max(0, (at - lately[i].x) / max(0.16, lately[i].y - lately[i].x))) * min(1, at * 1.15)
            standing[i] += (stands - standing[i]) * (1 - exp(-dt / (stands > standing[i] ? 0.035 : 0.17)))
        }
        // (`hard`: how much the loudest of them counts over the rest. In a quiet passage both are less.)
        func heard(_ range: Range<Int>, hard: Float, from: Float, over: Float) -> Float {
            let mean = range.reduce(Float(0)) { $0 + pow(spectrum[$1], hard) } / Float(range.count), full = 0.42 + 0.68 * lift
            return min(1, max(0, (pow(mean, 1 / hard) / full - from) / over)) * full
        }
        let slow = Float(time * 0.35), idle = SIMD2<Float>(0.35 + 0.25 * sin(slow), 0.35 + 0.2 * sin(slow * 1.7)) * (1 - hushed)
        sung = heard(21..<45, hard: 12, from: 0.54, over: 0.32) * (1 - resting) + idle.x * resting
        low = heard(6..<19, hard: 2, from: 0.40, over: 0.40) * (1 - resting) + idle.y * resting
        strike(sound, clock: clock, step: step)
        hear(sound, step: step, time: time, gain: gain, calm: calm)
        func loud(_ range: Range<Int>) -> Float { spectrum[range].reduce(0, +) / Float(range.count) }
        road.roll(step, loud: SIMD3(loud(0..<14), loud(16..<42), loud(44..<64)) * (calm ? 0.5 : 1), lift: lift, resting: resting)
        for k in called.indices { called[k] += step }
        phase += step * Self.rate
        while phase >= 1 {
            phase -= 1
            row = (row + 1) % Self.rows
            for i in 0..<Self.bands { history[row * Self.bands + i] = spectrum[i] }
            melody[row] = SIMD2(voices.pitch, voices.vocal)
        }
        if let sound, !calm, silentFor <= 1.5 {
            var at = 0
            for (kind, ring) in [sound.sound.kickRing, sound.sound.snareRing, sound.sound.hatRing].enumerated() {
                var hits: [SIMD4<Float>] = ring.compactMap { hit in
                    let age = clock - hit.time
                    guard age.isFinite, age >= 0, age < 60 else { return nil }
                    // A hit's place is drawn from its own time, so it keeps it.
                    return SIMD4(Float(age), min(1, hit.strength), Float(kind), Float(abs((hit.time * 7.31).truncatingRemainder(dividingBy: 1))))
                }
                // Those found here go in between them, each from when it is
                // struck. (One list took the other's place whenever the
                // detector fell silent or began again, and whatever is drawn
                // from the hits' ages jumped.)
                let told = hits.count
                for k in 0..<8 where strikes[kind].alone[k] && strikes[kind].ages[k] < 60 {
                    let age = Float(strikes[kind].ages[k]), strength = strikes[kind].strengths[k]
                    if !hits[..<told].contains(where: { abs($0.x - age) < 0.12 }) { hits.append(SIMD4(age, strength, Float(kind), Float((Double(strength) * 41.7).truncatingRemainder(dividingBy: 1)))) }
                }
                if hits.count > told { hits.sort { $0.x < $1.x } }
                for k in 0..<8 { newest[at] = k < hits.count ? hits[k] : SIMD4(60, 0, 0, 0); at += 1 }
                if let hit = hits.first, hit.x < 0.3, Double(hit.x) + 0.10 < called[kind] {
                    called[kind] = Double(hit.x)
                    // (A kick found here just as the detector hears a snare is that snare.)
                    if kind == 0, strikes[0].heardSince > 2.5, abs(strikes[1].heardSince - Double(hit.x)) < 0.08 { continue }
                    road.hit(kind, hit.y)
                }
            }
            // Each comes up over a few hundredths of a second, not from one
            // frame to the next, and is as strong as the music is full.
            for i in newest.indices { newest[i].y *= Self.smooth(newest[i].x / 0.07) * (0.45 + 0.65 * lift) }
        } else {
            // Nothing to hear: a drop now and then, so the scene is not still.
            for i in 0..<Self.hits { newest[i] = SIMD4(60, 0, 0, 0) }
            let every = 2.6
            for i in 0..<(calm ? 1 : 3) {
                let n = (time / every).rounded(.down) - Double(i)
                newest[i] = SIMD4(Float(time - n * every), calm ? 0.2 : 0.4, 0, Float((abs(n) * 0.618).truncatingRemainder(dividingBy: 1)))
            }
        }
        spare(dt)
    }

    private mutating func spare(_ step: Float) {
        flash.x = min(60, flash.x + step); sinceFlash = min(60, sinceFlash + step)
        let kick = newest[0]
        // (One that came a moment too soon may still show a moment late, but not so late that it is off the beat.)
        if kick.w != flash.w, kick.x < max(0.06, 1.5 * step), sinceFlash >= Self.betweenFlashes { flash = kick; sinceFlash = 0 }
        // (As the kick itself comes up over its first frames.)
        else if kick.w == flash.w, kick.x < 1 { flash.y = max(flash.y, kick.y) }
    }

    /// A band with a little of its neighbours, so a hiss does not make every
    /// one of them flicker on its own.
    private static func level(_ i: Int, of sound: AudioSnapshot) -> Float {
        func at(_ k: Int) -> Float { let v = sound.bands[min(Self.bands - 1, max(0, k))]; return v.isFinite ? max(0, v) : 0 }
        return 0.25 * at(i - 1) + 0.5 * at(i) + 0.25 * at(i + 1)
    }

    private mutating func strike(_ sound: AudioSnapshot?, clock: Double, step: Double) {
        guard let sound, step > 0 else { return }
        var burst = [Float](repeating: 0, count: 3)
        for (kind, range) in Self.ranges.enumerated() { for i in range { burst[kind] += max(0, now[i] - trail[i]) / Float(range.count) } }
        for i in 0..<Self.bands { trail[i] += (now[i] - trail[i]) * (1 - exp(-Float(step) / 0.06)) }
        for (kind, ring) in [sound.sound.kickRing, sound.sound.snareRing, sound.sound.hatRing].enumerated() {
            let last = clock - ring[0].time
            strikes[kind].heardSince = last.isFinite && last >= 0 ? last : 60
            strikes[kind].since += step
            for k in 0..<8 { strikes[kind].ages[k] = min(60, strikes[kind].ages[k] + step) }
            // A snare is in the middle and the highs at once; a hat only in the highs.
            let here = kind == 1 ? min(burst[1], burst[2] * 1.4) : kind == 2 ? max(0, burst[2] - 0.3 * burst[1]) : burst[0]
            if here > 0.10 + 1.7 * strikes[kind].usual, strikes[kind].since > (kind == 2 ? 0.09 : 0.16) {
                strikes[kind].ages.removeLast(); strikes[kind].ages.insert(0, at: 0)
                strikes[kind].strengths.removeLast(); strikes[kind].strengths.insert(min(1, 0.35 + here * 1.3), at: 0)
                strikes[kind].alone.removeLast(); strikes[kind].alone.insert(strikes[kind].heardSince > 2.5, at: 0)
                strikes[kind].since = 0
            }
            strikes[kind].usual += (here - strikes[kind].usual) * (1 - exp(-Float(step) / 0.8))
        }
    }
    /// The instruments, each a weight of its own: `springs` in the order of
    /// `Voices`.
    private mutating func hear(_ sound: AudioSnapshot?, step: Double, time: Double, gain: Float, calm: Bool) {
        let dt = Float(step)
        // How quickly each follows: the hats light, the chords heavy.
        let quick: [Float] = [14, 16, 20, 7, 6.5, 2.6, 5, 9]
        var wanted = [Float](repeating: 0, count: 8); wanted[6] = springs[6].at
        if let sound, silentFor <= 1.5 {
            let reach = min(1.1, (0.42 + 0.68 * lift) * gain)
            // The held sounds against how strong they have been lately.
            let held = SIMD3(sound.sound.bass, sound.sound.vocal, sound.sound.pad)
            for k in 0..<3 { tops[k] = max(0.18, max(held[k], tops[k] * exp(-dt / 7))) }
            // (The bass line's own band as well: a low note under a kick is hard to tell from it.)
            let low = (4..<14).reduce(Float(0)) { $0 + now[$1] } / 10
            wanted[3] = min(1, 0.6 * held.x / tops.x + 0.6 * low) * reach
            wanted[4] = min(1, held.y / tops.y) * reach
            wanted[5] = min(1, held.z / tops.z) * reach
            wanted[7] = calm ? 0 : min(1, sound.flux * 1.6) * reach
            // How high the lead is: the strongest place from about 200 Hz to 2.5 kHz.
            var best: Float = 0, place: Float = 0, sum: Float = 0
            for i in 19..<45 {
                let v = Self.level(i, of: sound) - 0.5 * (Self.level(i - 3, of: sound) + Self.level(i + 3, of: sound)) + 0.15 * Self.level(i, of: sound)
                let w = pow(max(0, v), 4); sum += w; place += w * Float(i); best = max(best, v)
            }
            if sum > 1e-7, best > 0.03 { wanted[6] = min(1, max(0, (place / sum - 19) / 25)) }
            // The tune itself, where it is heard: its own notes, and its own strength.
            if sound.sound.vocal > 0.12 {
                let p = sound.sound.tunePitch, quick = 1 - exp(-dt / 0.12), slow = 1 - exp(-dt / 30)
                tuneLow += (p - tuneLow) * (p < tuneLow ? quick : slow); tuneHigh += (p - tuneHigh) * (p > tuneHigh ? quick : slow)
                let short = 0.20 - (tuneHigh - tuneLow); if short > 0 { tuneLow -= short / 2; tuneHigh += short / 2 }
                wanted[6] = min(1, max(0, (p - tuneLow) / (tuneHigh - tuneLow)))
            } else {
                // Sung or played, what carries a tune stands out of the rest.
                wanted[4] = max(wanted[4], 0.6 * Self.smooth((best - 0.06) / 0.20) * reach)
            }
            // A hit is a push.
            for (kind, ring) in [sound.sound.kickRing, sound.sound.snareRing, sound.sound.hatRing].enumerated() {
                let own = strikes[kind].heardSince > 2.5, since = own ? strikes[kind].ages[0] : strikes[kind].heardSince, much = own ? strikes[kind].strengths[0] : ring[0].strength
                if !calm, since < struck[kind], since < 0.15 { springs[kind].strike(min(1, 0.35 + 0.65 * much) * reach, quick: quick[kind]) }
                struck[kind] = since
            }
        } else {
            let slow = Float(time * 0.35)
            wanted[3] = 0.35 + 0.2 * sin(slow * 1.7); wanted[4] = 0.35 + 0.25 * sin(slow); wanted[5] = 0.4; wanted[6] = 0.5 + 0.35 * sin(slow * 0.8)
        }
        for k in springs.indices { springs[k].pull(to: wanted[k], quick: quick[k], dt) }
        func at(_ k: Int) -> Float { min(1.1, max(0, springs[k].at)) }
        voices = Voices(kick: at(0), snare: at(1), hat: at(2), bass: at(3), vocal: at(4), pad: at(5), pitch: at(6), rise: at(7))
    }

    fileprivate static func smooth(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
    /// Bass, middle and highs, for what only needs three.
    var thirds: SIMD3<Float> {
        func mean(_ range: Range<Int>) -> Float { min(1, range.reduce(Float(0)) { $0 + spectrum[$1] } / Float(range.count) * 1.5) }
        return SIMD3(mean(0..<18), mean(18..<42), mean(42..<64))
    }

    /// A slow swell, for a Mac that is not listening to the music.
    static func idle(_ band: Int, at time: Double) -> Float {
        let x = Double(band) / 63
        let slow: Double = 0.24 * sin(6 * x + 0.5 * time), quick: Double = 0.14 * cos(15 * x - 0.8 * time)
        return Float(max(0, 0.36 + slow + quick))
    }

    /// As `WLSound` in SceneShaders.metal lays it out.
    func write(to pointer: UnsafeMutablePointer<Float>) {
        var at = 0
        func put(_ values: [Float]) { values.withUnsafeBufferPointer { (pointer + at).update(from: $0.baseAddress!, count: $0.count) }; at += values.count }
        put(spectrum)
        for hit in newest { pointer[at] = hit.x; pointer[at + 1] = hit.y; pointer[at + 2] = hit.z; pointer[at + 3] = hit.w; at += 4 }
        pointer[at] = Float(phase); pointer[at + 1] = Float(row); pointer[at + 2] = lift; pointer[at + 3] = Float(run); at += 4
        put([voices.kick, voices.snare, voices.hat, voices.bass, voices.vocal, voices.pad, voices.pitch, voices.rise])
        for note in melody { pointer[at] = note.x; pointer[at + 1] = note.y; at += 2 }
        put(history)
        put([hushed, resting, sung, low])
        put([Float(road.gone.x), Float(road.gone.y), Float(road.gone.z), 0, road.pace.x, road.pace.y, road.pace.z, 0])
        put(standing)
        put([flash.x, flash.y, flash.z, flash.w])
    }
}
