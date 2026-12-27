import Foundation
import simd

// StarTrailsSimulation is the CPU half of Star Trails (StarTrails.metal). It owns
// everything with memory and packs the StarTrailsState that starTrailsFragment reads at
// fragment buffer 6.
//
// One sound, one thing (the owner, 25 Dec 2026: "Movements dont feel unique to a particular
// sound, i cant pinpoint what sound is causing a movement"). A kick used to light the
// trails, the stars beside them, every star's length, the engines and the asteroids, and
// the other sounds lit stars too. Now each has a kind of change that is its own, over the
// whole sky ("having music correspond to only a single area is going to look bad"):
//   * a kick is a push forward: the stars, and nothing else, rush by and settle;
//   * a snare is lightning in the clouds, in another part of the sky each time;
//   * the hi-hats are a fine glitter, every other of its stars in turn;
//   * chords, keys and guitars light 96 bright stars that never move, two to a note, low
//     notes at the left and high ones at the right;
//   * held chords slowly warm the clouds a little;
//   * the voice, or whatever has the tune, and the bass are the two craft. They circle each
//     other all the time, whatever is played ("the continuous movement of the ships we have
//     right now is amazing, maybe it should only alter the movement rather than dictate it"):
//     the tune lifts the pink one and lets it sink as it goes up and down and the bass line
//     does the same to the lime one, each weaves wider the more there is of it, and its trail
//     is as wide and bright as its sound was when it was laid. A kick sends a packet of
//     light down both trails, and a kick or a bass note lights them all along.
// Each starts with its sound and nothing else answers to it. Everything glides: the bends
// follow critically damped springs, and the push is a speed, so no place ever jumps.
//
// Also here: the trail history (space-frame craft positions per substep, drifting to the
// lower left, resampled to 56 uniform axis samples per trail, each keeping the width and
// glow it was laid with), the scenery's scrolls (they wrap at 256 H), the 0.5 s calm ramp,
// morph angles, the twinkle clock, ten asteroids, and the sky's colours (StarTrailsSky),
// which crossfade in OKLab over about 2.5 s when the cover changes. One simulation serves
// every display (StarTrailsSimulations): it is aspect-free, and `pack(aspect:)` places it on
// each surface. Nothing allocates per frame.

/// The sound types one frame shows, with each onset's start on the simulation's wall clock
/// (nil = unknown: now). Envelopes are 0…1; counters only grow (a decrease is a reset).
struct StarTrailsSound: Equatable {
    var kick = 0.0, snare = 0.0, hat = 0.0
    var bass = 0.0, vocal = 0.0, pad = 0.0
    var kickOnsets: UInt32 = 0, snareOnsets: UInt32 = 0, hatOnsets: UInt32 = 0
    var kickTime: Double?, snareTime: Double?, hatTime: Double?
    var level = 0.0
    /// How high the tune and the bass line are, 0…1, and the other notes (`SoundTypeFeatures`).
    var tunePitch = 0.5, bassPitch = 0.5
    var notes = SoundNotes()
    /// How much there is above 6 kHz, 0…1, for hats the detector does not name.
    var air = 0.0
    /// The sung word that began most recently: a serial (0 = none), when it began on the
    /// simulation's wall clock (nil = now), how far along its line it sits (0…1) and how
    /// strongly it is sung (0…1). It beads the pink trail, and says a voice is there.
    var wordSerial: UInt32 = 0
    var wordTime: Double?
    var wordFraction = 0.5, wordStrength = 0.7

    /// Sensitivity shaping: identity at 1, `1 − (1 − x)^s` otherwise.
    static func shaped(_ x: Float, sensitivity: Double) -> Double {
        let s = min(3, max(0.3, sensitivity.isFinite ? sensitivity : 1))
        return 1 - pow(1 - min(1, max(0, Double(x))), s)
    }

    /// What `frame` shows. The detector's types when it has read them; otherwise the
    /// analyser's bands stand in (kick = beat, hat = trebleBeat, bass = 60–150 Hz,
    /// vocal = 1.2–3 kHz less flux, pad = mid). `wallNow` is the simulation's wall time of
    /// this frame.
    static func from(_ frame: AudioSnapshot, sensitivity: Double, wallNow: Double) -> StarTrailsSound {
        var s = StarTrailsSound()
        let f = frame.sound
        s.level = Double(min(1, max(0, frame.level)))
        if frame.components.count > 7 { s.air = Double(min(1, max(0, 0.5 * (frame.components[6] + frame.components[7])))) }
        if f.presentationTime.isFinite {
            s.kick = shaped(f.kick, sensitivity: sensitivity); s.snare = shaped(f.snare, sensitivity: sensitivity)
            s.hat = shaped(f.hat, sensitivity: sensitivity); s.bass = shaped(f.bass, sensitivity: sensitivity)
            s.vocal = shaped(f.vocal, sensitivity: sensitivity); s.pad = shaped(f.pad, sensitivity: sensitivity)
            s.kickOnsets = f.kickOnsets; s.snareOnsets = f.snareOnsets; s.hatOnsets = f.hatOnsets
            func onWall(_ t: Double) -> Double? {
                t.isFinite ? wallNow - max(0, f.presentationTime - t) : nil
            }
            s.tunePitch = Double(f.tunePitch); s.bassPitch = Double(f.bassPitch); s.notes = f.notes
            s.kickTime = onWall(f.kickTime); s.snareTime = onWall(f.snareTime); s.hatTime = onWall(f.hatTime)
        } else {
            let components = frame.components
            func component(_ i: Int) -> Float { i < components.count ? components[i] : 0 }
            s.kick = shaped(frame.beat, sensitivity: sensitivity)
            s.hat = shaped(frame.trebleBeat, sensitivity: sensitivity)
            s.bass = shaped(component(1), sensitivity: sensitivity)
            s.vocal = shaped(component(4) * (1 - min(1, max(0, frame.flux))), sensitivity: sensitivity)
            s.pad = shaped(frame.mid, sensitivity: sensitivity)
        }
        return s
    }
}

/// splitmix64 → [0, 1): the simulation's only randomness.
struct StarTrailsRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(UInt64(1) << 53)
    }
    mutating func uniform(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
    static func seeded(_ index: Int, _ salt: Int) -> StarTrailsRandom {
        StarTrailsRandom(seed: UInt64(truncatingIfNeeded: index &* 0x9E37_79B1 &+ salt &* 0x85EB_CA77) & 0xFFFF_FFFF)
    }
}

/// Slot indices of StarTrailsState (float4 units), mirrored by the `constant int`s at the
/// top of StarTrails.metal (StarTrailsTests parses them).
enum StarTrailsLayout {
    static let hdr0 = 0, hdr1 = 1, hdr2 = 2, env0 = 3, env1 = 4, stage = 5, clock = 6
    static let craft = 7, onset = 11, live = 51, trail = 52
    static let trailSamples = 56
    static let sky = trail + 2 * trailSamples              // 164: StarTrailsSky.count colours
    static let skyTints = sky + StarTrailsSky.count        // 175: nine album tints
    /// The newest sung word: (serial mod 4096, age s, strength, position along its line).
    static let asteroids = 10
    static let word = skyTints + StarTrailsSky.tintCount   // 184
    /// How strongly each of the 48 notes sounds, four to a slot.
    static let notes = word + 1                            // 185
    static let asteroid = notes + SoundNotes.count / 4     // 197: ten, two slots each
    static let float4Count = asteroid + 2 * asteroids      // 217
    static let byteCount = float4Count * 16
    /// The fragment buffer index the state is bound at.
    static let bufferIndex = 6
}

final class StarTrailsSimulation {
    enum Flight {
        case centre, beside
        var uv: SIMD2<Double> { self == .centre ? [0.488, 0.491] : [0.70, 0.64] }
    }
    // Motion (on-screen seconds at the default Speed), measured from the reference.
    static let axis = 29.5 * Double.pi / 180
    static let orbitPeriod = 3.55, orbitAlong = 0.095, orbitCross = 0.075
    static let drift = 0.97
    /// The scenery's drift against the flight, H per motion second (far layers slower), and
    /// how much faster a full kick makes it for a moment.
    static let cloudDrift = 0.02, dustDrift = 0.03, starDrift = 0.045
    static let push = 0.80
    /// How far the tune and the bass line bend each craft's path (H), from their lowest note to
    /// their highest.
    static let tuneBend = 0.17, bassBend = 0.12
    static let trailS0 = -0.16, trailS1 = 1.75
    static let substep = 1.0 / 120.0
    static let world = 256.0
    /// History keeps a sample at most every 1/240 s of motion, so slow motion (Reduce
    /// Motion, a low Speed) does not need a longer ring.
    static let historySpacing = 1.0 / 240.0
    static let historyCapacity = 768
    // Onset rings: slots, life, minimum gap, first slot; slots × gap ≥ life.
    struct Ring { let slots: Int, life: Double, gap: Double, first: Int }
    static let rings = [Ring(slots: 6, life: 0.90, gap: 0.15, first: 0), Ring(slots: 6, life: 0.78, gap: 0.13, first: 6),
                        Ring(slots: 8, life: 0.44, gap: 0.055, first: 12)]

    struct Follower {
        var attack: Double, release: Double, v: Double = 0
        mutating func step(_ target: Double, _ dt: Double) {
            let tau = target > v ? attack : release
            v += (target - v) * (1 - exp(-dt / max(1e-4, tau)))
        }
    }
    /// Three equal first-order lags in series: a critically damped smoother whose output and
    /// its first two derivatives stay continuous whatever the input does, so a quantity it
    /// shapes (the craft's cruising speed and weave) can change only slowly and smoothly.
    struct Smooth3 {
        let tau: Double
        private(set) var a: Double, b: Double, c: Double
        init(tau: Double, value: Double) { self.tau = tau; a = value; b = value; c = value }
        var value: Double { c }
        /// d value / dt (per wall second).
        var rate: Double { (b - c) / tau }
        mutating func step(_ target: Double, _ dt: Double) {
            let k = 1 - exp(-dt / tau)
            a += (target - a) * k; b += (a - b) * k; c += (b - c) * k
        }
    }
    /// A critically damped spring, exact for a target that holds through the step.
    struct Glide {
        var x: Double, v = 0.0
        mutating func step(_ target: Double, _ quick: Double, _ dt: Double) {
            let d = x - target, e = exp(-quick * dt), k = (v + quick * d) * dt
            x = target + (d + k) * e; v = (v - quick * k) * e
        }
    }
    /// Where a pitch is between the lowest and the highest sung lately. A tune keeps to
    /// about an octave of the four that are heard, so its own range is what is flown.
    struct Reach {
        var low: Double, high: Double
        let least: Double
        init(_ middle: Double, least: Double) { low = middle - least / 2; high = middle + least / 2; self.least = least }
        mutating func place(_ p: Double, _ dt: Double) -> Double {
            let quick = 1 - exp(-dt / 0.12), slow = 1 - exp(-dt / 30)
            low += p < low ? (p - low) * quick : (p - low) * slow
            high += p > high ? (p - high) * quick : (p - high) * slow
            if high - low < least { let middle = (low + high) / 2; low = middle - least / 2; high = middle + least / 2 }
            return min(1, max(0, (p - low) / (high - low)))
        }
    }
    struct Wander {
        var f = SIMD4<Double>(), p = SIMD4<Double>(), a = SIMD4<Double>()
        init(seed: UInt64) {
            var r = StarTrailsRandom(seed: seed)
            for i in 0..<4 { f[i] = r.uniform(0.11, 0.37); p[i] = r.uniform(0, 6.283); a[i] = r.uniform(0.4, 1.0) }
            a /= a.sum()
        }
        func callAsFunction(_ t: Double) -> Double {
            var v = 0.0
            for i in 0..<4 { v += a[i] * sin(2 * .pi * f[i] * t + p[i]) }
            return v
        }
        /// d/dt of the wander.
        func rate(_ t: Double) -> Double {
            var v = 0.0
            for i in 0..<4 { v += a[i] * 2 * .pi * f[i] * cos(2 * .pi * f[i] * t + p[i]) }
            return v
        }
    }
    /// `t`: the onset's time on the wall clock. `lit`: when what it does
    /// starts, the substep the simulation learned of it, so that it always rises from zero.
    struct Onset {
        var serial: Int; var t: Double; var lit: Double; var strength: Double; var pan: Double
    }
    struct Asteroid {
        var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, radius = 0.0, rot = 0.0, spin = 0.0
        var seed = 0.0, blur = 0.0, life = 0.0, age = 0.0
    }
    struct Sample { var t = 0.0, x = 0.0, y = 0.0, glow = 0.0, width = 0.0, hot = 0.0 }
    /// A fixed ring of trail samples, oldest to newest.
    struct History {
        private var buffer = [Sample](repeating: Sample(), count: StarTrailsSimulation.historyCapacity)
        private var start = 0
        private(set) var count = 0
        /// `back` 0 is the newest sample.
        subscript(back back: Int) -> Sample {
            buffer[(start + count - 1 - back) % buffer.count]
        }
        var oldest: Sample { buffer[start] }
        mutating func append(_ s: Sample) {
            if count == buffer.count { start = (start + 1) % buffer.count; count -= 1 }
            buffer[(start + count) % buffer.count] = s
            count += 1
        }
        mutating func replaceNewest(_ s: Sample) { buffer[(start + count - 1) % buffer.count] = s }
        mutating func dropOldest() { start = (start + 1) % buffer.count; count -= 1 }
        mutating func shift(t dt: Double, by d: SIMD2<Double>) {
            for i in 0..<count {
                let j = (start + i) % buffer.count
                buffer[j].t += dt; buffer[j].x += d.x; buffer[j].y += d.y
            }
        }
    }

    // Options and safety state.
    var punch = 1.0                  // VisualizerResponse.punch, 0…2
    var calmTarget = 0.0             // 1 when VisualizerResponse.calm (Reduce Motion or Dim Flashing Lights)
    var stage = SIMD4<Double>(0.5, 0.5, 0.32, 0.24)   // lyric stage ellipse (uv centre, uv radii)
    var freezeSky: Double?           // tests only: the same sky for every case

    private(set) var wall = 0.0, motion = 0.0
    private(set) var calm = 0.0
    /// Scenery scrolls along the flight axis, [0, 256) H: bright stars (`sky`), dust stars, clouds.
    private(set) var sky = 0.0, dustSky = 0.0, cloudSky = 0.0
    private var thetaA = 1.3, thetaB = 4.1, twinkle = 0.0, vocalPhase = 0.0
    /// The level, critically damped over several seconds: how fast the clouds change and the craft circle.
    private(set) var cruise = Smooth3(tau: 0.8, value: 0.3)
    /// How far each craft's path is bent: pink (the tune), lime (the bass).
    private var flown = [Glide(x: 0), Glide(x: 0)]
    private var phase = 2 * Double.pi * -0.3 / StarTrailsSimulation.orbitPeriod
    /// How much wider each weaves for its own sound.
    private var weave = [Smooth3(tau: 0.25, value: 0), Smooth3(tau: 0.25, value: 0)]
    private var tuneReach = Reach(0.42, least: 0.2), bassReach = Reach(0.35, least: 0.28)
    private var heights = SIMD2(0.5, 0.5)
    /// How much of a voice and of a bass there is as the trails are laid.
    private var voice = Follower(attack: 0.035, release: 0.16), bassLine = Follower(attack: 0.02, release: 0.14)
    /// A kick's push, 0…1.
    private(set) var surge = 0.0
    /// The light of a kick or a bass note, all along the trails.
    private var trailPulse = 0.0
    /// The snare's light in the cloud, and the hats' in every other star of their row.
    private var lightning = 0.0, ticks = SIMD2(0.0, 0.0)
    /// How long each note has been held, 0…1, and what its stars show.
    private var noteHeld = [Double](repeating: 0, count: SoundNotes.count), noteShown = [Double](repeating: 0, count: SoundNotes.count)
    private var airSlow = 0.0, airUsual = 0.05, airHigh = 0.2, lastTick = -Double.infinity, airTick: Double?
    private var display = [Follower(attack: 0.03, release: 0.12), Follower(attack: 0.03, release: 0.12),
                           Follower(attack: 0.03, release: 0.12), Follower(attack: 0.12, release: 0.5),
                           Follower(attack: 0.10, release: 0.6), Follower(attack: 0.8, release: 1.6)]
    private var level = Follower(attack: 0.3, release: 0.8, v: 0.1)
    private var breath = Follower(attack: 0.6, release: 1.4)
    private var bassAttackArmed = true
    private var bassAttackTime = -Double.infinity
    private var bassAttackStrength = 0.0
    /// Each craft's heading: the analytic tangent of its path in the space frame.
    private var headings = SIMD2<Double>(0, 0)
    /// The sky's colours, crossfading to the latest target.
    private var skyColours: StarTrailsSkyFade
    private let wander: [(Wander, Wander)]
    private var history = [History(), History()]
    private var onsets: [[Onset]] = [[], [], []]
    private var serial = [0, 0, 0]
    private var lastCount: [UInt32?] = [nil, nil, nil]
    private var wordSeen: UInt32 = 0, wordT = -Double.infinity, wordFraction = 0.5, wordStrength = 0.0
    private var pending: [[Double]] = [[], [], []]
    private static let pendingCapacity = 16
    private var asteroidRandom: StarTrailsRandom
    private var asteroids: [Asteroid] = []
    private var sound = StarTrailsSound()
    /// The youngest age at which a slot of each kind was evicted (tests: ≥ its life).
    private(set) var youngestEviction = [Double.infinity, .infinity, .infinity]

    private let f = SIMD2(cos(StarTrailsSimulation.axis), sin(StarTrailsSimulation.axis))
    private let n = SIMD2(-sin(StarTrailsSimulation.axis), cos(StarTrailsSimulation.axis))
    /// The sky frame's x axis (across the flight); its y axis is f. Mirrors the shader's.
    private let m = SIMD2(sin(StarTrailsSimulation.axis), -cos(StarTrailsSimulation.axis))

    init(seed: UInt64 = 3, calm: Bool = false, sky: StarTrailsSky = .original) {
        skyColours = StarTrailsSkyFade(sky)
        calmTarget = calm ? 1 : 0
        self.calm = calmTarget
        wander = [(Wander(seed: seed * 11 + 1), Wander(seed: seed * 11 + 2)), (Wander(seed: seed * 11 + 3), Wander(seed: seed * 11 + 4))]
        asteroidRandom = StarTrailsRandom(seed: seed + 101)
        for k in 0..<3 {
            onsets[k].reserveCapacity(Self.rings[k].slots + 1)
            pending[k].reserveCapacity(Self.pendingCapacity)
        }
        asteroids.reserveCapacity(StarTrailsLayout.asteroids)
        for _ in 0..<StarTrailsLayout.asteroids { asteroids.append(spawn(prewarm: true)) }
        // Prewarm 2.2 s of near-silence so the trails reach past the screen corner before intro fades in.
        sound.level = 0.04
        for _ in 0..<Int((2.2 / Self.substep).rounded()) { substep(motionDt: Self.substep, wallDt: Self.substep) }
        wall = 0
    }

    // MARK: Advancing

    /// The sky to show; a change crossfades over about 2.5 s of wall time.
    var skyTarget: StarTrailsSky {
        get { skyColours.target }
        set { skyColours.aim(at: newValue) }
    }

    /// One rendered frame. `wallDelta`: real seconds (envelopes, onset ages, flares).
    /// `motionDelta`: the scene-time step over 0.70 (Speed and Reduce Motion's ×0.15
    /// already applied). The frame is split into equal substeps of at most 1/120 s, so the
    /// state lands exactly on the frame time. Zero for both changes nothing.
    func advance(wallDelta: Double, motionDelta: Double, sound: StarTrailsSound) {
        self.sound = sound
        collectOnsets()
        listenForHats(wallDelta)
        let wallDt = min(max(wallDelta.isFinite ? wallDelta : 0, 0), 0.25)
        let motionDt = min(max(motionDelta.isFinite ? motionDelta : 0, 0), 0.25)
        guard wallDt > 0 || motionDt > 0 else { return }
        let steps = max(1, Int((wallDt / Self.substep - 1e-9).rounded(.up)))
        for _ in 0..<steps { substep(motionDt: motionDt / Double(steps), wallDt: wallDt / Double(steps)) }
        if motion > 1e5 { rebase() }
    }

    /// Shifts the motion clock back to 0 after about a day, before Double precision matters.
    private func rebase() {
        let shift = f * (Self.drift * motion)
        for c in 0..<2 { history[c].shift(t: -motion, by: -shift) }
        motion = 0
    }

    /// A hat the detector does not name (under a dense mix it finds under half of them) is
    /// still a sudden rise in what is above 6 kHz.
    private func listenForHats(_ dt: Double) {
        guard dt.isFinite, dt > 0 else { return }
        airHigh = max(0.12, max(sound.air, airHigh * exp(-dt / 6)))
        let now = sound.air / airHigh, burst = now - airSlow
        airSlow += burst * (1 - exp(-dt / 0.09)); airUsual += (max(0, burst) - airUsual) * (1 - exp(-dt / 0.7))
        if burst > 0.10 + 1.5 * airUsual, wall - lastTick > 0.10 { lastTick = wall; airTick = wall }
        // A drum's click and its wires are up there too, and the drum is named a moment later:
        // wait for that, and leave the row to the hats.
        guard let t = airTick, wall - t >= 0.05 else { return }
        airTick = nil
        let named = onsets.contains { $0.contains { abs($0.t - t) < 0.09 } } || pending.contains { $0.contains { abs($0 - t) < 0.09 } }
        if !named { pending[2].append(t) }
    }

    private func envelope(_ kind: Int) -> Double {
        switch kind { case 0: return sound.kick; case 1: return sound.snare; default: return sound.hat }
    }

    private func collectOnsets() {
        if sound.wordSerial != 0, sound.wordSerial != wordSeen {
            wordSeen = sound.wordSerial
            wordT = min(wall, max(sound.wordTime ?? wall, wall - 0.25))
            wordFraction = min(1, max(0, sound.wordFraction)); wordStrength = min(1, max(0, sound.wordStrength))
        }
        for k in 0..<3 {
            let count: UInt32, time: Double?
            switch k {
            case 0: count = sound.kickOnsets; time = sound.kickTime
            case 1: count = sound.snareOnsets; time = sound.snareTime
            default: count = sound.hatOnsets; time = sound.hatTime
            }
            guard let last = lastCount[k], count >= last else { lastCount[k] = count; continue }   // first frame or reset
            let new = Int(min(4, count - last))
            if new > 0 {
                var onset = time ?? wall
                if onset > wall + 0.25 { onset = wall }
                for i in 0..<new where pending[k].count < Self.pendingCapacity {
                    pending[k].append(max(onset - Double(new - 1 - i) * 0.03, wall - 0.25))
                }
            }
            lastCount[k] = count
        }
    }

    /// `lit`: the start of the substep that accepts it (or the onset itself, if later).
    private func accept(_ kind: Int, at t: Double, lit: Double) {
        let ring = Self.rings[kind]
        if let newest = onsets[kind].last, t - newest.t < ring.gap { return }   // merge into the previous onset
        serial[kind] = (serial[kind] + 1) % (1 << 24)
        let strength = min(1, max(0.3, 0.3 + 0.9 * envelope(kind)))
        onsets[kind].append(Onset(serial: serial[kind], t: t, lit: max(t, lit), strength: strength, pan: 0))
        if onsets[kind].count > ring.slots {
            youngestEviction[kind] = min(youngestEviction[kind], wall - onsets[kind][0].t)
            onsets[kind].removeFirst()
        }
    }

    private func spawn(prewarm: Bool = false) -> Asteroid {
        var a = Asteroid()
        let depth = pow(asteroidRandom.next(), 1.4)
        let speed = 0.14 + 0.20 * depth                  // nearer rocks drift faster, all faster than the stars
        let angle = Self.axis + .pi                      // against the flight, as all the scenery
        let across = asteroidRandom.uniform(-0.34, 0.34)
        let ahead = prewarm ? asteroidRandom.uniform(-0.85, 0.75) : asteroidRandom.uniform(0.35, 0.85)
        a.radius = 0.007 + 0.016 * depth + asteroidRandom.uniform(0, 0.003)
        a.rot = asteroidRandom.uniform(0, 6.283)
        a.spin = (asteroidRandom.next() < 0.5 ? -1.0 : 1.0) * asteroidRandom.uniform(0.25, 0.9)
        a.seed = Double(Int(asteroidRandom.next() * 61))
        a.life = asteroidRandom.uniform(6, 11)
        a.vx = speed * cos(angle); a.vy = speed * sin(angle)
        a.blur = Self.smoothstep(0.62, 0.95, depth)
        a.x = f.x * ahead + n.x * across; a.y = f.y * ahead + n.y * across
        if prewarm { a.age = asteroidRandom.uniform(0.8, a.life - 0.8) }
        return a
    }

    private func substep(motionDt dtM: Double, wallDt dtW: Double) {
        motion += dtM
        wall += dtW
        let t = motion, w = wall
        calm += min(max(calmTarget - calm, -dtW / 0.5), dtW / 0.5)              // 0.5 s ramp: a toggle never pops
        skyColours.step(dtW)
        let transient = min(max(punch, 0), 2) * (1 - calm)
        for k in 0..<3 {
            // Accept the onsets now due, oldest first; their light starts with this substep.
            while true {
                var due = -1
                for i in pending[k].indices where pending[k][i] <= w && (due < 0 || pending[k][i] < pending[k][due]) { due = i }
                guard due >= 0 else { break }
                accept(k, at: pending[k].remove(at: due), lit: w - dtW)
            }
            let target = min(1, max(0.3, 0.3 + 0.9 * envelope(k)))
            for i in onsets[k].indices where w - onsets[k][i].t < 0.08 {      // strength: envelope peak, rate-limited
                onsets[k][i].strength = min(max(onsets[k][i].strength, target), onsets[k][i].strength + dtW / 0.09)
            }
        }
        display[0].step(sound.kick, dtW); display[1].step(sound.snare, dtW); display[2].step(sound.hat, dtW)
        // The tonal bass envelope also follows sustained notes. Compare it
        // with its slower display envelope to catch attacks only.
        let bassRise = sound.bass - display[3].v
        if bassRise <= 0.055 { bassAttackArmed = true }
        if bassAttackArmed && bassRise >= 0.14 && w - bassAttackTime >= 0.16 {
            bassAttackArmed = false
            bassAttackTime = w - dtW
            bassAttackStrength = min(1, 0.45 + 1.1 * bassRise)
        }
        display[3].step(sound.bass, dtW); display[4].step(sound.vocal, dtW); display[5].step(sound.pad, dtW)
        level.step(sound.level, dtW)
        cruise.step(sound.level, dtW)
        let e = cruise.value
        if calmTarget > 0.5 { breath.attack = 1.2; breath.release = 2.0 } else { breath.attack = 0.6; breath.release = 1.4 }
        breath.step(sound.pad, dtW)
        vocalPhase = (vocalPhase + dtW * 1.6 * sound.vocal).truncatingRemainder(dividingBy: 4 * .pi)
        twinkle = (twinkle + dtW).truncatingRemainder(dividingBy: 64)
        // Each starts from the sound's own time (it is found some 50 ms late), rising in a
        // frame or two from when it is known.
        func answer(_ kind: Int, rise: Double, fall: Double) -> Double {
            var most = 0.0
            for o in onsets[kind] { most = max(most, o.strength * Self.answer(max(w - o.t, 0), known: w - o.lit, rise: rise, fall: fall)) }
            return most
        }
        // (Band-only frames have a kick envelope without an onset counter.)
        // A kick lays a bright packet into both trails as well, and it and a bass note light them
        // all along ("what happened to the light trails lighting up based on sound").
        let struck = answer(0, rise: 0.05, fall: 0.11) * transient
        surge = (sound.kickOnsets == 0 && sound.kickTime == nil ? display[0].v : answer(0, rise: 0.05, fall: 0.17)) * transient
        lightning = min(1, answer(1, rise: 0.02, fall: 0.16) * transient * (1 - 0.6 * calm))
        ticks = SIMD2(0, 0)
        for o in onsets[2] { ticks[o.serial & 1] = max(ticks[o.serial & 1], o.strength * Self.answer(max(w - o.t, 0), known: w - o.lit, rise: 0.012, fall: 0.075)) }
        ticks *= min(1, 0.4 + 0.6 * transient)
        // The scenery drifts against the flight (the camera follows the craft); a kick pushes it on.
        sky = (sky + (Self.starDrift + Self.push * surge) * dtM).truncatingRemainder(dividingBy: Self.world)
        dustSky = (dustSky + (Self.dustDrift + 0.6 * Self.push * surge) * dtM).truncatingRemainder(dividingBy: Self.world)
        cloudSky = (cloudSky + (Self.cloudDrift + 0.1 * Self.push * surge) * dtM).truncatingRemainder(dividingBy: Self.world)
        thetaA = (thetaA + (0.030 + 0.03 * e + 0.02 * breath.v) * dtM).truncatingRemainder(dividingBy: 2 * .pi)
        thetaB = (thetaB + (0.0185 + 0.02 * e) * dtM).truncatingRemainder(dividingBy: 2 * .pi)
        if let frozen = freezeSky { sky = frozen; dustSky = frozen; cloudSky = frozen; thetaA = 1.3; thetaB = 4.1 }
        // A note's stars flare as it is played and go down again while it is held, and only the
        // strongest of a chord light ("the held chords is too much": one lit thirty and kept them lit).
        var loudest = 0.25
        for k in 0..<SoundNotes.count { loudest = max(loudest, Double(sound.notes[k])) }
        for k in 0..<SoundNotes.count {
            let v = Double(sound.notes[k]), stands = v * Self.smoothstep(0.62 * loudest, 0.95 * loudest, v)
            noteHeld[k] += (stands - noteHeld[k]) * (1 - exp(-dtW / (stands > noteHeld[k] ? 0.45 : 0.25)))
            let wanted = max(0, stands - 0.80 * noteHeld[k])
            noteShown[k] += (wanted - noteShown[k]) * (1 - exp(-dtW / (wanted > noteShown[k] ? 0.02 : 0.16)))
        }
        // The two craft circle each other, and the tune and the bass line bend their paths.
        let sung = w - wordT < 0.45 ? wordStrength * (1 - Self.smoothstep(0.2, 0.45, w - wordT)) : 0
        voice.step(max(sound.vocal, 0.8 * sung), dtW); bassLine.step(sound.bass, dtW)
        if voice.v > 0.12 { heights.x = tuneReach.place(sound.tunePitch, dtW) }
        if bassLine.v > 0.10 { heights.y = bassReach.place(sound.bassPitch, dtW) }
        let bassBead = bassAttackStrength * Self.answer(w - bassAttackTime, known: w - bassAttackTime, rise: 0.03, fall: 0.10)
        let wordBead = wordStrength * Self.answer(w - wordT, known: w - wordT, rise: 0.03, fall: 0.10)
        trailPulse = max(sound.kickOnsets == 0 && sound.kickTime == nil ? surge : struck, 0.75 * bassBead * transient)
        let omega = 2 * .pi / Self.orbitPeriod * (0.84 + 0.24 * e)            // orbit rate, per motion second
        phase = (phase + omega * dtM).truncatingRemainder(dividingBy: 2 * .pi)
        let size = 0.88 + 0.18 * e
        for c in 0..<2 {
            let much = c == 0 ? voice.v : bassLine.v, soft = 1 - 0.6 * calm
            weave[c].step(much, dtW)
            let wide = size * (1 + 0.30 * soft * weave[c].value), bend = (c == 0 ? Self.tuneBend : Self.bassBend) * soft
            flown[c].step(bend * (heights[c] - 0.5) * Self.smoothstep(0.05, 0.35, much), 9, dtW)
            let ph = phase + (c == 1 ? 0 : .pi), sinPh = sin(ph), cosPh = cos(ph)    // craft 0 = pink (the tune), 1 = lime (the bass)
            let along = Self.orbitAlong * size * sinPh + 0.004 * wander[c].0(t)
            let cross = Self.orbitCross * wide * cosPh + 0.004 * wander[c].1(t) + flown[c].x
            let p = f * along + n * cross + f * (Self.drift * t)               // space frame, relative to the centre
            if dtM > 1e-9 {                                                      // the path's tangent (kept while paused)
                let dAlong = Self.orbitAlong * size * cosPh * omega + 0.004 * wander[c].0.rate(t)
                let widening = Self.orbitCross * size * 0.30 * soft * weave[c].rate * min(dtW / dtM, 4)
                let dCross = widening * cosPh - Self.orbitCross * wide * sinPh * omega + 0.004 * wander[c].1.rate(t) + flown[c].v * min(dtW / dtM, 4)
                let v = f * (dAlong + Self.drift) + n * dCross
                headings[c] = atan2(v.y, v.x)
            }
            let bead = (c == 0 ? wordBead : bassBead) * (1 - 0.7 * calm)
            let sample = Sample(t: t, x: p.x, y: p.y, glow: 0.72 + 0.95 * much + 0.6 * bead + 1.1 * struck,
                                width: 0.72 + 0.75 * much + 0.30 * bead, hot: max(0.7 * bead, struck))
            if history[c].count >= 2, t - history[c][back: 1].t < Self.historySpacing {
                history[c].replaceNewest(sample)
            } else {
                history[c].append(sample)
            }
            while history[c].count > 4, (t - history[c].oldest.t) * Self.drift > Self.trailS1 + 0.6 { history[c].dropOldest() }
        }
        for i in asteroids.indices {
            var a = asteroids[i]
            a.x += a.vx * dtM - f.x * 0.5 * Self.push * surge * dtM            // (scenery, so a kick moves them on as well)
            a.y += a.vy * dtM - f.y * 0.5 * Self.push * surge * dtM
            a.rot = (a.rot + a.spin * (0.85 + 0.5 * e) * dtM).truncatingRemainder(dividingBy: 2 * .pi)
            a.age += dtM
            if a.age > a.life || abs(a.x) > 1.9 || abs(a.y) > 0.62 { a = spawn() }
            asteroids[i] = a
        }
    }

    // MARK: Shapes

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t)
    }
    /// What a hit does over time: 0 as it is learned of, whole `rise` seconds after the sound
    /// itself or as soon as it can be, then gone with `fall`.
    static func answer(_ age: Double, known: Double, rise: Double, fall: Double) -> Double {
        guard age.isFinite, known > 0 else { return 0 }
        return smoothstep(0, rise, age) * smoothstep(0, 0.024, known) * exp(-max(0, age - rise) / fall)
    }

    // MARK: Packing

    /// 56 samples at uniform axis distance s (cross offset, width, glow, hot); returns the head's s.
    private func trailSamples(_ c: Int, into out: UnsafeMutablePointer<SIMD4<Float>>) -> Double {
        let offset = f * (Self.drift * motion)
        let h = history[c]
        func point(_ back: Int) -> (s: Double, c: Double, e: Sample) {
            let e = h[back: back]
            let sp = SIMD2(e.x, e.y) - offset
            return (-simd_dot(sp, f), simd_dot(sp, n), e)
        }
        let head = point(0), next = point(1)
        let slope = (next.c - head.c) / max(1e-6, next.s - head.s)
        let ds = (Self.trailS1 - Self.trailS0) / Double(StarTrailsLayout.trailSamples - 1)
        var j = 0
        var a = head, b = next
        for i in 0..<StarTrailsLayout.trailSamples {
            let s = Self.trailS0 + Double(i) * ds
            var v: SIMD4<Double>
            if s <= head.s {
                v = [head.c + slope * (s - head.s), head.e.width, head.e.glow, head.e.hot]
            } else {
                while j + 1 < h.count && b.s < s { j += 1; a = b; if j + 1 < h.count { b = point(j + 1) } }
                if j + 1 >= h.count {
                    v = [a.c, a.e.width, a.e.glow, a.e.hot]
                } else {
                    let u = (s - a.s) / max(1e-9, b.s - a.s)
                    v = [a.c + (b.c - a.c) * u, a.e.width + (b.e.width - a.e.width) * u,
                         a.e.glow + (b.e.glow - a.e.glow) * u, a.e.hot + (b.e.hot - a.e.hot) * u]
                }
            }
            out[i] = SIMD4<Float>(v)
        }
        return head.s
    }

    /// The shader state for one surface, written to `st` (StarTrailsLayout.float4Count float4s).
    func pack(aspect: Double, flight: Flight = .centre, into st: UnsafeMutablePointer<SIMD4<Float>>) {
        typealias L = StarTrailsLayout
        st.update(repeating: .zero, count: L.float4Count)
        let aspect = aspect.isFinite && aspect > 0 ? aspect : 16.0 / 9
        let centre = SIMD2(flight.uv.x * aspect, flight.uv.y)
        st[L.hdr0] = SIMD4<Float>(SIMD4(centre.x, centre.y, Self.axis, aspect))
        st[L.hdr1] = SIMD4<Float>(SIMD4(Self.trailS0, (Self.trailS1 - Self.trailS0) / Double(L.trailSamples - 1), sky, dustSky))
        st[L.hdr2] = SIMD4<Float>(SIMD4(thetaA, thetaB, calm, trailPulse))
        st[L.env0] = SIMD4<Float>(SIMD4(surge, lightning, ticks.x, ticks.y))
        st[L.env1] = SIMD4<Float>(SIMD4(voice.v, display[5].v, level.v, breath.v))
        st[L.stage] = SIMD4<Float>(stage)
        st[L.clock] = SIMD4<Float>(SIMD4(twinkle, vocalPhase, cloudSky, 1 / Self.drift))
        let offset = f * (Self.drift * motion)
        for c in 0..<2 {
            let h = history[c][back: 0]
            let p = centre + SIMD2(h.x, h.y) - offset
            let headS = trailSamples(c, into: st + L.trail + c * L.trailSamples)
            let lead = c == 0 ? voice.v : bassLine.v, ph = phase + (c == 1 ? 0 : .pi)
            st[L.craft + 2 * c] = SIMD4<Float>(SIMD4(p.x, p.y, headings[c], 0.55 * sin(ph)))
            // Engine glow (the trail's own sound swells it), head s.
            st[L.craft + 2 * c + 1] = SIMD4<Float>(SIMD4(0.55 + 0.45 * lead, headS, 0, 0))
        }
        var live = SIMD4<Float>(0, 0, 0, 0)
        for k in 0..<3 {
            let ring = Self.rings[k]
            var lit = 0
            for slot in 0..<ring.slots {
                let base = L.onset + 2 * (ring.first + slot)
                if slot < onsets[k].count {
                    let o = onsets[k][slot]
                    let age = wall - o.t
                    if age >= 0 && age <= ring.life { lit += 1 }
                    st[base] = SIMD4<Float>(SIMD4(Double(o.serial), age, o.strength, o.pan))
                } else {
                    st[base] = SIMD4<Float>(0, -1, 0, 0)
                }
            }
            live[k] = Float(lit)
        }
        st[L.live] = live
        st[L.word] = SIMD4<Float>(Float(wordSeen % 4096), Float(min(wall - wordT, 30)), Float(wordStrength), Float(wordFraction))
        for k in 0..<SoundNotes.count { st[L.notes + k / 4][k % 4] = Float(noteShown[k] * (1 - 0.4 * calm)) }
        // Where the newest snares struck: each lights another part of the sky.
        for (i, onset) in onsets[1].suffix(1).enumerated() { st[L.live + i].w = Float(onset.serial % 4096) }
        for (i, a) in asteroids.enumerated() {
            let fade = Self.smoothstep(0, 0.8, a.age) * (1 - Self.smoothstep(a.life - 0.8, a.life, a.age))
            let rot = a.rot - 2 * .pi * (a.rot / (2 * .pi)).rounded(.down)
            st[L.asteroid + 2 * i] = SIMD4<Float>(SIMD4(centre.x + a.x, centre.y + a.y, a.radius, rot))
            st[L.asteroid + 2 * i + 1] = SIMD4<Float>(SIMD4(a.seed, a.blur, fade, 0))
        }
        skyColours.write(into: st + L.sky)
    }

    /// The state as an array (tests and the static render path).
    func pack(aspect: Double, flight: Flight = .centre) -> [SIMD4<Float>] {
        [SIMD4<Float>](unsafeUninitializedCapacity: StarTrailsLayout.float4Count) { buffer, count in
            pack(aspect: aspect, flight: flight, into: buffer.baseAddress!)
            count = StarTrailsLayout.float4Count
        }
    }

    /// A state for a static frame (tests and stills): a fresh simulation advanced through
    /// `time` seconds (at most 24) at 30 fps with `frame`'s sound held constant, under the
    /// sky of `palette` (nil: the original).
    static func snapshot(frame: AudioSnapshot, time: Double, sensitivity: Double, calm: Bool, aspect: Double,
                         palette: AlbumWallpaperPalette? = nil, albumWeight: Double = 1) -> [SIMD4<Float>] {
        let simulation = StarTrailsSimulation(calm: calm, sky: StarTrailsSky.album(palette, weight: albumWeight))
        let frames = Int((min(24, max(0, time.isFinite ? time : 0)) * 30).rounded())
        for i in 0..<frames {
            let sound = StarTrailsSound.from(frame, sensitivity: sensitivity, wallNow: Double(i + 1) / 30)
            simulation.advance(wallDelta: 1.0 / 30, motionDelta: 1.0 / 30, sound: sound)
        }
        return simulation.pack(aspect: aspect)
    }
}

/// One Star Trails simulation shared by every surface on a set of timelines (each display,
/// and the copy that fades out in a scene change). It advances once per new scene time;
/// another display drawing the same frame only packs it for its own aspect.
@MainActor
final class StarTrailsSimulations {
    private(set) var simulation: StarTrailsSimulation?
    private var lastSceneTime = 0.0, lastClock = 0.0
    private var palette: AlbumWallpaperPalette?, albumWeight = 1.0, sky = StarTrailsSky.original

    /// Advances to `sceneTime` (the shared timeline's value; the wallpaper's flow clock runs at
    /// 0.70 × wall × Speed) at `clock` seconds, and returns the simulation. `palette`: the cover
    /// whose colours the sky takes (nil: the original violet sky), `albumWeight` of the way
    /// (the wallpaper's palette fade).
    @discardableResult
    func advance(sceneTime: Double, clock: Double, frame: AudioSnapshot, response: VisualizerResponse,
                 sensitivity: Double, palette: AlbumWallpaperPalette? = nil, albumWeight: Double = 1,
                 word: StarTrailsLyricWord? = nil) -> StarTrailsSimulation {
        func sound(wallNow: Double) -> StarTrailsSound {
            var sound = StarTrailsSound.from(frame, sensitivity: sensitivity, wallNow: wallNow)
            if let word {
                sound.wordSerial = word.serial; sound.wordTime = wallNow - word.age
                sound.wordFraction = word.fraction; sound.wordStrength = word.strength
            }
            return sound
        }
        if palette != self.palette || albumWeight != self.albumWeight {
            self.palette = palette
            self.albumWeight = albumWeight
            sky = StarTrailsSky.album(palette, weight: albumWeight)
        }
        simulation?.skyTarget = sky
        guard let simulation else {
            let made = StarTrailsSimulation(calm: response.calm, sky: sky)
            made.punch = VisualizerPreferences.clampedPunch(response.punch)
            simulation = made
            lastSceneTime = sceneTime; lastClock = clock
            made.advance(wallDelta: 0, motionDelta: 0, sound: sound(wallNow: made.wall))
            return made
        }
        guard sceneTime != lastSceneTime else { return simulation }
        let wallDelta = min(0.25, max(0, clock - lastClock))
        // A rebase of the scene clock (it went back) is not motion.
        let motionDelta = max(0, sceneTime - lastSceneTime) / VisualClock.visualizerRate
        lastSceneTime = sceneTime; lastClock = clock
        simulation.calmTarget = response.calm ? 1 : 0
        simulation.punch = VisualizerPreferences.clampedPunch(response.punch)
        simulation.advance(wallDelta: wallDelta, motionDelta: motionDelta, sound: sound(wallNow: simulation.wall + wallDelta))
        return simulation
    }
}
