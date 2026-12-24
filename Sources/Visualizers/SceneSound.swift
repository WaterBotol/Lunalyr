import Foundation
import simd

/// What the visualisers draw from: the spectrum now and over the last four
/// seconds, the waveform, and the newest hits, each with its age. The scenes
/// used to be given six numbers (bass, mids, highs, loudness, two beats), and
/// could only swell with them (the owner, 24 Dec 2026: "none of them are
/// truly visualisers at all").
struct SceneSound {
    static let bands = 64, waves = 256, hits = 24, rows = 160
    /// Rows of history a second.
    static let rate = 40.0
    static let floats = bands + waves + hits * 4 + 4 + rows * bands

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
    /// Each band against itself: how loud it has been on the whole, and at
    /// its loudest. Music has far more of its sound low down than high up, so
    /// left as it is the bass stood still at the top and the highs never rose.
    private var usual = [Float](repeating: 0.2, count: bands), loudest = [Float](repeating: 0.3, count: bands)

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
                let raw = max(0, sound.bands[i].isFinite ? sound.bands[i] : 0)
                usual[i] += (raw - usual[i]) * (1 - exp(-Float(step) / 2.5))
                loudest[i] = max(raw, loudest[i] + (0.2 - loudest[i]) * (1 - exp(-Float(step) / 9)), 0.2)
                let heard = min(1.1, max(0, 1.55 * (raw - 0.68 * usual[i]) / loudest[i]) * gain)
                wanted = heard + (Self.idle(i, at: time) - heard) * resting
            } else { wanted = Self.idle(i, at: time) }
            let tau: Float = wanted > spectrum[i] ? 0.022 : 0.16
            spectrum[i] += (wanted - spectrum[i]) * (1 - exp(-Float(step) / tau))
        }
        if let sound { for i in 0..<Self.waves { waveform[i] = max(-1, min(1, sound.waveform[i] * gain)) } }
        else { for i in 0..<Self.waves { waveform[i] = 0 } }
        settleFigure(step)
        phase += step * Self.rate
        while phase >= 1 {
            phase -= 1
            row = (row + 1) % Self.rows
            for i in 0..<Self.bands { history[row * Self.bands + i] = spectrum[i] }
        }
        if let sound, !calm, silentFor <= 1.5 {
            var at = 0
            for (kind, ring) in [sound.sound.kickRing, sound.sound.snareRing, sound.sound.hatRing].enumerated() {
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
        put(history)
    }
}
