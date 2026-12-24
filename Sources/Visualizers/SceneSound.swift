import Foundation
import simd

/// What the visualisers draw from: the spectrum now and over the last four
/// seconds, the waveform, the instruments apart, the tune, and the newest
/// hits, each with its age. The scenes
/// used to be given six numbers (bass, mids, highs, loudness, two beats), and
/// could only swell with them (the owner, 24 Dec 2026: "none of them are
/// truly visualisers at all").
struct SceneSound {
    static let bands = 64, waves = 256, hits = 24, rows = 160
    /// Rows of history a second.
    static let rate = 40.0
    static let floats = bands + waves + hits * 4 + 4 + 8 + rows * 2 + rows * bands

    private(set) var spectrum = [Float](repeating: 0, count: bands)
    private(set) var waveform = [Float](repeating: 0, count: waves)
    private(set) var newest = [SIMD4<Float>](repeating: SIMD4(60, 0, 0, 0), count: hits)
    private(set) var history = [Float](repeating: 0, count: rows * bands)
    private(set) var row = 0
    private(set) var phase = 0.0
    private var last: Double?
    /// How far the slow swell has taken over: all the way when nothing is
    /// listened to, and in a rest of a second or two.
    private var resting: Float = 0
    private var silentFor = 0.0
    /// Each band against its own last second or two: the quietest and the
    /// loudest it has been. A finished record is loud all the time, so a band
    /// measured against its average alone moved over an eighth of its range
    /// (the owner, 24 Dec 2026: "they dont seem lively and in line with
    /// enough of the music spectrum"). Against these it uses all of it.
    private var floor = [Float](repeating: 0, count: bands), ceiling = [Float](repeating: 0.2, count: bands)
    /// The instruments apart, 0...1 each, as `SoundTypeDetector` hears them,
    /// each against its own last seconds too.
    struct Voices: Equatable { var kick: Float = 0, snare: Float = 0, hat: Float = 0, bass: Float = 0, vocal: Float = 0, pad: Float = 0, pitch: Float = 0.5, rise: Float = 0 }
    private(set) var voices = Voices()
    /// The tune: how high the lead is (0 low, 1 high) and how strong, row by row as the history is.
    private(set) var melody = [SIMD2<Float>](repeating: SIMD2(0.5, 0), count: rows)
    private var tops = SIMD3<Float>(repeating: 0.35)
    /// Hits found here, where the detector finds none: a burst across the
    /// bands a kick, a snare or a hi-hat is made of. Under a wall of guitars
    /// it heard neither snare nor hat.
    private struct Strikes { var ages = [Double](repeating: 60, count: 8), strengths = [Float](repeating: 0, count: 8), usual: Float = 0.05, since = 60.0, heardSince = 60.0 }
    private var strikes = [Strikes](repeating: Strikes(), count: 3), now = [Float](repeating: 0, count: bands), trail = [Float](repeating: 0, count: bands)
    private static let ranges = [2..<11, 24..<44, 50..<64]

    /// The figure the sand is making and the one it was, for Sand: which of
    /// them is asked for by the note that stands out, held a while.
    struct Figures { var from = SIMD2<Float>(2, 4), to = SIMD2<Float>(2, 4), mix: Float = 1, shake: Float = 0 }
    private(set) var figures = Figures()
    private var figureAge = 10.0
    static let shapes: [SIMD2<Float>] = [SIMD2(0, 2), SIMD2(2, 4), SIMD2(0, 4), SIMD2(2, 6), SIMD2(4, 6), SIMD2(0, 6), SIMD2(2, 8), SIMD2(4, 8), SIMD2(0, 8), SIMD2(6, 8)]

    private mutating func settleFigure(_ step: Double) {
        figureAge += step
        figures.mix = min(1, figures.mix + Float(step) / 0.35)
        var sum: Float = 0, place: Float = 0, total: Float = 0
        for i in 6..<56 { let v = spectrum[i] * spectrum[i]; let w = v * v; sum += w; place += w * Float(i - 6) / 49; total += spectrum[i] }
        figures.shake += (min(1.6, 0.25 + total / 50 * 3.2) - figures.shake) * Float(min(1, step / 0.15))
        guard sum > 0.01, figureAge > 1.9 else { return }
        let next = Self.shapes[min(Self.shapes.count - 1, Int(place / sum * Float(Self.shapes.count)))]
        guard next != figures.to else { return }
        figures = Figures(from: figures.to, to: next, mix: 0, shake: figures.shake); figureAge = 0
    }

    /// `sound` at `clock` (the capture clock), for a frame at `time` on the
    /// scene's own clock, which stops with the wallpaper.
    mutating func advance(_ sound: AudioSnapshot?, clock: Double, time: Double, sensitivity: Double = 1, calm: Bool = false) {
        let step = min(0.1, max(0, time - (last ?? time - 1 / 60)))
        if last == nil {
            for back in 0..<Self.rows { for i in 0..<Self.bands { history[(Self.rows - back) % Self.rows * Self.bands + i] = Self.idle(i, at: time - Double(back) / Self.rate) } }
            for i in 0..<Self.bands { spectrum[i] = Self.idle(i, at: time) }
        }
        last = time
        silentFor = (sound?.level ?? 0) > 0.02 ? 0 : silentFor + step
        resting += ((sound == nil || silentFor > 1.5 ? 1 : 0) - resting) * (1 - exp(-Float(step) / 0.7))
        let gain = Float(min(3, max(0.3, sensitivity.isFinite ? sensitivity : 1))) * (calm ? 0.55 : 1)
        for i in 0..<Self.bands {
            let wanted: Float
            if let sound {
                let raw = level(i, of: sound)
                floor[i] += (raw - floor[i]) * (1 - exp(-Float(step) / (raw < floor[i] ? 0.05 : 1.5)))
                ceiling[i] += (raw - ceiling[i]) * (1 - exp(-Float(step) / (raw > ceiling[i] ? 0.02 : 1.3)))
                let there = Easing01.smooth((ceiling[i] - 0.02) / 0.16), span = max(ceiling[i] - floor[i], 0.055 + 0.05 * ceiling[i])
                let heard = min(1.1, max(0, (raw - floor[i]) / span) * there * gain)
                now[i] = heard
                wanted = heard + (Self.idle(i, at: time) - heard) * resting
            } else { wanted = Self.idle(i, at: time) }
            let tau: Float = wanted > spectrum[i] ? 0.014 : 0.115
            spectrum[i] += (wanted - spectrum[i]) * (1 - exp(-Float(step) / tau))
        }
        if let sound { for i in 0..<Self.waves { waveform[i] = max(-1, min(1, sound.waveform[i] * gain)) } }
        else { for i in 0..<Self.waves { waveform[i] = 0 } }
        strike(sound, clock: clock, step: step)
        hear(sound, step: step, time: time, gain: gain, calm: calm)
        settleFigure(step)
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
                if strikes[kind].heardSince > 2.5 {
                    for k in 0..<8 { newest[at] = strikes[kind].ages[k] < 60 ? SIMD4(Float(strikes[kind].ages[k]), strikes[kind].strengths[k], Float(kind), Float((Double(strikes[kind].strengths[k]) * 41.7).truncatingRemainder(dividingBy: 1))) : SIMD4(60, 0, 0, 0); at += 1 }
                    continue
                }
                for hit in ring {
                    let age = clock - hit.time
                    // A hit's place is drawn from its own time, so it keeps it.
                    let seed = hit.time.isFinite ? (hit.time * 7.31).truncatingRemainder(dividingBy: 1) : 0
                    newest[at] = age.isFinite && age >= 0 && age < 60 ? SIMD4(Float(age), min(1, hit.strength), Float(kind), Float(abs(seed))) : SIMD4(60, 0, 0, 0)
                    at += 1
                }
            }
        } else {
            // Nothing to hear: a drop now and then, so the scene is not still.
            for i in 0..<Self.hits { newest[i] = SIMD4(60, 0, 0, 0) }
            let every = 2.6
            for i in 0..<(calm ? 1 : 3) {
                let n = (time / every).rounded(.down) - Double(i)
                newest[i] = SIMD4(Float(time - n * every), calm ? 0.2 : 0.4, 0, Float((abs(n) * 0.618).truncatingRemainder(dividingBy: 1)))
            }
        }
    }

    /// A band with a little of its neighbours, so a hiss does not make every
    /// one of them flicker on its own.
    private func level(_ i: Int, of sound: AudioSnapshot) -> Float {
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
                strikes[kind].since = 0
            }
            strikes[kind].usual += (here - strikes[kind].usual) * (1 - exp(-Float(step) / 0.8))
        }
    }
    /// The hit's flare now: the detector's, or the one found here.
    private func flare(_ kind: Int, _ own: Float, _ release: Double) -> Float {
        strikes[kind].heardSince <= 2.5 ? own : zip(strikes[kind].ages, strikes[kind].strengths).reduce(Float(0)) { max($0, $1.1 * Float(exp(-$1.0 / release))) }
    }

    private mutating func hear(_ sound: AudioSnapshot?, step: Double, time: Double, gain: Float, calm: Bool) {
        let dt = Float(step)
        func follow(_ value: inout Float, _ wanted: Float, _ up: Float, _ down: Float) { value += (wanted - value) * (1 - exp(-dt / (wanted > value ? up : down))) }
        guard let sound, silentFor <= 1.5 else {
            for path in [\Voices.kick, \.snare, \.hat, \.rise] { follow(&voices[keyPath: path], 0, 0.02, 0.2) }
            let slow = Float(time * 0.35)
            follow(&voices.bass, 0.35 + 0.2 * sin(slow * 1.7), 0.5, 0.5); follow(&voices.vocal, 0.35 + 0.25 * sin(slow), 0.5, 0.5); follow(&voices.pad, 0.4, 0.5, 0.5)
            follow(&voices.pitch, 0.5 + 0.35 * sin(slow * 0.8), 0.4, 0.4)
            return
        }
        // The held sounds against how strong they have been lately.
        let held = SIMD3(sound.sound.bass, sound.sound.vocal, sound.sound.pad)
        for k in 0..<3 { tops[k] = max(0.18, max(held[k], tops[k] * exp(-dt / 7))) }
        let beat: Float = calm ? 0 : 1
        follow(&voices.kick, flare(0, sound.sound.kick, 0.20) * beat, 0.006, 0.16); follow(&voices.snare, flare(1, sound.sound.snare, 0.16) * beat, 0.006, 0.14); follow(&voices.hat, flare(2, sound.sound.hat, 0.08) * beat, 0.005, 0.07)
        // (The bass line's own band as well: a low note under a kick is hard to tell from it.)
        let low = (4..<14).reduce(Float(0)) { $0 + spectrum[$1] } / 10
        follow(&voices.bass, min(1, 0.6 * held.x / tops.x + 0.6 * low) * min(1, gain), 0.03, 0.16)
        follow(&voices.vocal, min(1, held.y / tops.y) * min(1, gain), 0.03, 0.18); follow(&voices.pad, min(1, held.z / tops.z) * min(1, gain), 0.2, 0.6)
        follow(&voices.rise, min(1, sound.flux * 1.6) * beat, 0.01, 0.12)
        // How high the lead is: the strongest place from about 200 Hz to 2.5 kHz.
        var best: Float = 0, place: Float = 0, sum: Float = 0
        for i in 19..<45 {
            let v = level(i, of: sound) - 0.5 * (level(i - 3, of: sound) + level(i + 3, of: sound)) + 0.15 * level(i, of: sound)
            let w = pow(max(0, v), 4); sum += w; place += w * Float(i); best = max(best, v)
        }
        if sum > 1e-7, best > 0.03 { follow(&voices.pitch, min(1, max(0, (place / sum - 19) / 25)), 0.10, 0.10) }
    }

    private enum Easing01 { static func smooth(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) } }

    /// A slow swell, for a Mac that is not listening to the music.
    static func idle(_ band: Int, at time: Double) -> Float {
        let x = Double(band) / 63
        return Float(max(0, 0.36 + 0.24 * sin(6 * x + 0.5 * time) + 0.14 * cos(15 * x - 0.8 * time)))
    }

    /// As `WLSound` in SceneShaders.metal lays it out.
    func write(to pointer: UnsafeMutablePointer<Float>) {
        var at = 0
        func put(_ values: [Float]) { values.withUnsafeBufferPointer { (pointer + at).update(from: $0.baseAddress!, count: $0.count) }; at += values.count }
        put(spectrum); put(waveform)
        for hit in newest { pointer[at] = hit.x; pointer[at + 1] = hit.y; pointer[at + 2] = hit.z; pointer[at + 3] = hit.w; at += 4 }
        pointer[at] = Float(phase); pointer[at + 1] = Float(row); pointer[at + 2] = 0; pointer[at + 3] = 0; at += 4
        put([voices.kick, voices.snare, voices.hat, voices.bass, voices.vocal, voices.pad, voices.pitch, voices.rise])
        for note in melody { pointer[at] = note.x; pointer[at + 1] = note.y; at += 2 }
        put(history)
    }
}
