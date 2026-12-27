import Combine
import MetalKit
import SwiftUI

/// The visualisers in the album's colours (SceneShaders.metal). They are made
/// of the sound when System audio is on, and move by themselves when it is
/// not. In Settings they are listed with the others (`WallpaperScene`).
enum ShaderStyle: String, CaseIterable, Identifiable {
    case balloonNight, thunderstorm, phoneBox, projector, campfire, ferrisWheel, piano, lanterns, speakers, soapBubble, musicBox, valves, pinScreen, tape, pulse, ferro, jellyfish, flock, wetWindow, northernLights, mistyLake, moonlitSea, promenade, wetCrossing, flutedGlass, metalWall, satin, blocks, ridges, ripple, paper, lightTrails, nebula, waves, wormhole

    var id: String { rawValue }

    /// Rough expense, used to keep the wallpaper cheap when the machine
    /// cannot afford it.
    enum Cost { case light, medium, heavy }

    var cost: Cost {
        switch self {
        case .nebula: return .heavy
        case .projector, .musicBox, .phoneBox, .campfire, .thunderstorm, .ferrisWheel, .piano, .tape, .lanterns, .valves, .balloonNight, .speakers, .soapBubble, .pinScreen, .paper, .blocks, .wormhole, .ripple, .flock, .lightTrails, .wetWindow, .northernLights, .mistyLake, .moonlitSea, .promenade, .wetCrossing, .flutedGlass, .satin: return .medium
        case .pulse, .ferro, .ridges, .waves, .jellyfish, .metalWall: return .light
        }
    }

    var title: String {
        switch self {
        case .projector: return "Projector"
        case .musicBox: return "Music Box"
        case .phoneBox: return "Phone Box"
        case .campfire: return "Campfire"
        case .thunderstorm: return "Thunderstorm"
        case .ferrisWheel: return "Ferris Wheel"
        case .piano: return "Piano"
        case .tape: return "Tape"
        case .lanterns: return "Lanterns"
        case .valves: return "Valves"
        case .balloonNight: return "Balloon Night"
        case .speakers: return "Speakers"
        case .soapBubble: return "Soap Bubble"
        case .pinScreen: return "Pin Screen"
        case .pulse: return "Pulse"
        case .ferro: return "Ferro"
        case .jellyfish: return "Jellyfish"
        case .flock: return "Flock"
        case .wetWindow: return "Wet Window"
        case .northernLights: return "Northern Lights"
        case .mistyLake: return "Misty Lake"
        case .moonlitSea: return "Moonlit Sea"
        case .promenade: return "Promenade"
        case .wetCrossing: return "Wet Crossing"
        case .flutedGlass: return "Fluted Glass"
        case .metalWall: return "Metal Wall"
        case .satin: return "Satin"
        case .blocks: return "Blocks"
        case .ridges: return "Ridges"
        case .ripple: return "Ripple"
        case .paper: return "Paper"
        case .lightTrails: return "Light Trails"
        case .nebula: return "Nebula"
        case .waves: return "Waves"
        case .wormhole: return "Wormhole"
        }
    }

    var detail: String {
        switch self {
        case .projector: return "An old film projector in an empty cinema. Its beam is made of the notes, low ones at its foot and high ones at its top, a kick flares the lamp, and the voice comes back from the screen."
        case .musicBox: return "The works of a music box from very close. Each steel tooth is a note, low ones at the left, and the pins on the cylinder behind are the notes just played, turning away over the top."
        case .phoneBox: return "An empty phone box on a country road in rain and fog. The voice is its lamp, the bass how far it reaches, a kick makes the tube stutter, and water runs down the glass."
        case .campfire: return "A fire by a lake at night, seven tongues of flame for the notes from low to high. The voice glows in the embers, chords in the lantern of the tent, and a kick throws up sparks. Stars turn above, fireflies wander."
        case .thunderstorm: return "A lone tree under a huge storm cloud. Every kick is lightning inside it that lights the field, notes glow in it from low to high, the bass is the wind and the voice the evening light."
        case .ferrisWheel: return "A fair in the rain. Each spoke of the wheel fills with a note, the bulbs on the wires play them from left to right, the voice is the lamps of the cabins and the carousel, and a kick lights the legs. Rides glow in the mist behind it."
        case .piano: return "An open grand piano that plays along by itself. Each key goes down and each string shines as its note sounds, low at the left, high at the right, and a kick runs down the copper."
        case .tape: return "A studio tape machine in a dark room, its reels turning. The bass lights the left one, the voice the right one and the wall, the needles are the level, and the beat goes off along the tape."
        case .lanterns: return "Paper lanterns on a river at night. The near one burns with the bass and the kick, and every beat floats away upstream from one lantern to the next; three at the left sing."
        case .valves: return "An old valve amplifier in a dark room. Each valve is one range of notes, low to high, glowing as loud as it is; the needles are the level, and a kick lights the wall behind."
        case .balloonNight: return "Hot-air balloons that drift over a misty valley on the wind. The music fires their burners: the kick lights the large one, the snare the next, the hats and the notes the small ones."
        case .speakers: return "A stack of loudspeakers in a smoky room. The bass pushes the big cones, the voice the row above, highs glint on top, and a kick throws dust into the light."
        case .soapBubble: return "One large bubble adrift in a dark room. The bass swells it, the voice is the window’s light in it, notes glow in its film, low to high, and a kick runs over it as a quiver."
        case .pinScreen: return "Tens of thousands of steel pins, pressed out from behind. Notes are hills, low ones at the left, the bass one deep swell, a kick a ball, and the voice a ridge as high as its note."
        case .pulse: return "A ball of dots that swells with each part of the sound, and every hit runs over it as a ring."
        case .ferro: return "Magnetic liquid, bright as metal, in the cover’s colours. Each spike is a note, low ones at the left. The bass swells it and lights the left lamp, the voice the right one, and a snare shakes drops off."
        case .jellyfish: return "Every kick is a stroke they all swim by. The big one carries the whole spectrum up its bell and down its threads, two rise and fall with the voice, and a snare lights the far ones."
        case .flock: return "Starlings over a lake at dusk. A kick sends a wave through them, a snare parts them, and they climb and fall with the voice. The water shivers with the spectrum."
        case .wetWindow: return "A town at night through a window in the rain. Every light out there is one part of the sound, a snare shakes a drop loose, and hi-hats glint in those that stay."
        case .northernLights: return "Two tents under the northern lights. The spectrum is the curtain, bass folds it, kicks run along its foot, snares send up rays, and the voice lights the tents."
        case .mistyLake: return "A village over a still lake at dusk. The bass and the kick open the light behind the ridge, hi-hats glint on the water, and the fuller the music, the more wind there is on it."
        case .moonlitSea: return "The open sea under a hidden moon. The bass rolls in as swell, a kick is a bright wave, a snare a gust of wind, hi-hats are sparks, and the voice widens the moonlight."
        case .promenade: return "An avenue after rain. The lanterns at the left are the bass, those at the right the voice, the bulbs the notes, low to high, and a kick runs away from you down the strings. The fuller the music, the more the light on the wet stone stirs."
        case .wetCrossing: return "A tram crossing in the rain. Red light is the bass, green the voice, headlamps the kick and the street lamps the notes, all drawn long in the wet road; a snare brings a gust of rain."
        case .flutedGlass: return "Coloured light behind ribbed glass. It climbs as high as each part of the sound is loud, and a kick bends the glass."
        case .metalWall: return "A wall of steel plates that lean out where the music plays and mirror the light, low notes at the left and high ones at the right. A kick runs along it, and hats turn single plates."
        case .satin: return "Heavy cloth in the album’s colours. Its big folds rise into the light as their notes play, low ones on one side and high ones on the other, and the voice is in its shine."
        case .blocks: return "A small planet of blocks in the album’s colours, under one low sun. Low notes rise at the left and high ones at the right, each as far as it stands out from the last second."
        case .ridges: return "The last few seconds of the song as mountains, with the tune written in the sky."
        case .ripple: return "A dark pool of dots. A kick is a stone dropped in it, a snare a splash, hi-hats rain, and the voice a rise in the water."
        case .paper: return "Layers of cut paper. The sound opens hollows in them, and every hit is a ring that runs outwards."
        case .lightTrails: return "Looking down into a city at night, its rooms lit by whoever lives there. The skyline is the spectrum, and the music drives the light along the road."
        case .nebula: return "Clouds of gas and dust, lit from inside by each part of the sound. Snares are lightning."
        case .waves: return "Range behind range of swell. Low notes lift it at the left and high ones at the right, a snare throws up spray, and the sun climbs with the voice."
        case .wormhole: return "Down a tunnel of light. The sound runs along its walls, and the tune winds away down it."
        }
    }

    /// The one shown in place of a scene that was removed; nil for a name
    /// that never was one.
    static func replacing(_ removed: String) -> ShaderStyle? {
        switch removed {
        case "plasma", "warp", "liquid": return .ferro
        case "kaleido", "fractal", "voronoi": return .paper
        case "aurora", "curtains", "clouds": return .nebula
        case "silk", "ribbons", "prism", "helix": return .lightTrails
        case "mirror", "sand": return .ripple
        case "rings", "vortex": return .wormhole
        case "orbit", "orbs", "galaxy", "bubbles": return .pulse
        case "strata", "tidal": return .waves
        case "stage": return .speakers
        default: return nil
        }
    }

    /// Effects cheap enough to leave running on battery or a low-power Mac.
    static var economical: [ShaderStyle] { allCases.filter { $0.cost == .light } }

    /// Where an effect sits, so a track can be *matched* to one instead of
    /// drawn out of a bucket.
    struct Character {
        /// 0 = still, 1 = frantic.
        var energy: Double
        /// 0 = open and sparse, 1 = busy. Busy effects fight the lyrics, so
        /// this is the axis that protects readability.
        var density: Double
        /// 0 = geometric and hard-edged, 1 = organic and flowing. This is
        /// what separates a techno track from a folk one when both happen to
        /// sit at the same energy.
        var organic: Double
    }

    var character: Character {
        switch self {
        case .projector: return .init(energy: 0.60, density: 0.40, organic: 0.50)
        case .musicBox: return .init(energy: 0.50, density: 0.75, organic: 0.55)
        case .phoneBox: return .init(energy: 0.45, density: 0.35, organic: 0.60)
        case .campfire: return .init(energy: 0.70, density: 0.50, organic: 1.00)
        case .thunderstorm: return .init(energy: 0.85, density: 0.45, organic: 1.00)
        case .ferrisWheel: return .init(energy: 0.60, density: 0.60, organic: 0.25)
        case .piano: return .init(energy: 0.55, density: 0.75, organic: 0.50)
        case .tape: return .init(energy: 0.50, density: 0.35, organic: 0.35)
        case .lanterns: return .init(energy: 0.45, density: 0.40, organic: 0.90)
        case .valves: return .init(energy: 0.50, density: 0.30, organic: 0.45)
        case .balloonNight: return .init(energy: 0.60, density: 0.45, organic: 0.80)
        case .speakers: return .init(energy: 0.75, density: 0.35, organic: 0.30)
        case .soapBubble: return .init(energy: 0.45, density: 0.35, organic: 0.95)
        case .pinScreen: return .init(energy: 0.65, density: 0.75, organic: 0.45)
        case .pulse: return .init(energy: 0.55, density: 0.40, organic: 0.65)
        case .ferro: return .init(energy: 0.75, density: 0.45, organic: 0.45)
        case .jellyfish: return .init(energy: 0.25, density: 0.25, organic: 0.95)
        case .flock: return .init(energy: 0.45, density: 0.30, organic: 0.90)
        case .wetWindow: return .init(energy: 0.32, density: 0.45, organic: 0.85)
        case .northernLights: return .init(energy: 0.55, density: 0.50, organic: 0.95)
        case .mistyLake: return .init(energy: 0.45, density: 0.50, organic: 0.95)
        case .moonlitSea: return .init(energy: 0.55, density: 0.65, organic: 0.95)
        case .promenade: return .init(energy: 0.60, density: 0.75, organic: 0.60)
        case .wetCrossing: return .init(energy: 0.55, density: 0.60, organic: 0.70)
        case .flutedGlass: return .init(energy: 0.45, density: 0.35, organic: 0.55)
        case .metalWall: return .init(energy: 0.68, density: 0.65, organic: 0.25)
        case .satin: return .init(energy: 0.28, density: 0.30, organic: 0.98)
        case .blocks: return .init(energy: 0.80, density: 0.75, organic: 0.10)
        case .ridges: return .init(energy: 0.60, density: 0.45, organic: 0.50)
        case .ripple: return .init(energy: 0.30, density: 0.35, organic: 0.70)
        case .paper: return .init(energy: 0.40, density: 0.55, organic: 0.85)
        case .lightTrails: return .init(energy: 0.72, density: 0.40, organic: 0.60)
        case .nebula: return .init(energy: 0.42, density: 0.70, organic: 0.80)
        case .waves: return .init(energy: 0.35, density: 0.45, organic: 0.95)
        case .wormhole: return .init(energy: 0.85, density: 0.70, organic: 0.30)
        }
    }

    /// Squared distance from a track's character to this effect's, lower
    /// being a better fit. Energy leads, because it is the axis a listener
    /// notices first; organic follows, because it is what separates two
    /// effects that happen to move at the same speed.
    func fit(to target: Character) -> Double {
        let c = character
        let dEnergy = (c.energy - target.energy) * (c.energy - target.energy) * 1.00
        let dOrganic = (c.organic - target.organic) * (c.organic - target.organic) * 0.75
        let dDensity = (c.density - target.density) * (c.density - target.density) * 0.45
        return dEnergy + dOrganic + dDensity
    }

    /// How many of the best-fitting effects a track chooses between.
    ///
    /// Sweeping the plausible mood space showed why this cannot be 1: taking
    /// only the nearest effect meant 20 of 25 could never be selected at all,
    /// because a handful of them sit nearest to every point real music
    /// occupies. Four is where coverage reaches 24 of 25 while every
    /// candidate is still a genuinely close match.
    private static let candidatePoolSize = 4

    /// The effect that best suits a track, chosen from the closest few.
    static func matching(_ target: Character, seed: Int, from pool: [ShaderStyle]) -> ShaderStyle {
        guard !pool.isEmpty else { return .waves }
        let ranked = pool.sorted { $0.fit(to: target) < $1.fit(to: target) }
        let candidates = Array(ranked.prefix(candidatePoolSize))
        let index = Int(stableNoise(seed) * Double(candidates.count)) % candidates.count
        return candidates[index]
    }

    /// A stable [0,1) from a track seed.
    ///
    /// Deliberately not `Hasher`: Swift seeds that randomly per process, so
    /// it would deal every track a new effect on each launch. The seed is
    /// folded in *first* and the result avalanched at the end -- FNV mixes
    /// forward only, so a seed folded in last barely reaches the high bits
    /// sampled here. Measured: without the avalanche, seeds 1 and 1337
    /// differed by 0.0001 and the seed was effectively ignored.
    private static func stableNoise(_ seed: Int) -> Double {
        var h: UInt64 = 1469598103934665603
        var s = UInt64(bitPattern: Int64(seed))
        for _ in 0..<8 {
            h = (h ^ (s & 0xFF)) &* 1099511628211
            s >>= 8
        }
        for byte in "verso".utf8 { h = (h ^ UInt64(byte)) &* 1099511628211 }
        // splitmix64 finalizer.
        h ^= h >> 30; h = h &* 0xBF58476D1CE4E5B9
        h ^= h >> 27; h = h &* 0x94D049BB133111EB
        h ^= h >> 31
        return Double(h >> 40) / Double(1 << 24)
    }

    /// Calm enough to sit under a full line of lyrics.
    static let calm: [ShaderStyle] = [.nebula, .ripple, .paper, .waves, .pulse, .jellyfish, .flock, .wetWindow, .northernLights, .mistyLake, .moonlitSea, .promenade, .wetCrossing, .flutedGlass, .satin]
}

/// Draws a GPU effect with Lunalyr's own Metal view.
///
/// SwiftUI's `colorEffect` shaded every Retina pixel of every display, then
/// flattened the result again to tint it with the album gradient and again to
/// adjust saturation. This renders the same effect once, at a bounded pixel
/// budget (soft fields survive upscaling far better than they survive dropped
/// frames), with the tint and saturation folded into that one pass.
///
/// Each surface draws on the GPU driving its display, with the device, queue
/// and library the visualisers share (`VisualizerGPU`). The system default
/// device is never asked for: on a dual-GPU MacBook Pro it is the discrete
/// GPU, which it powers up for as long as it is held.
@MainActor
struct ShaderBackgroundView: NSViewRepresentable {
    let style: ShaderStyle
    /// Steady accumulated phase from `VisualClock`.
    let time: Double
    /// The effects advect along this flow phase.
    let flow: Double
    let palette: AlbumWallpaperPalette
    var vividness: Double = 1
    var paused = false
    var preview = false
    /// How strongly it answers the music; nil, it does not listen.
    var sensitivity: Double?
    /// Spend fewer pixels while power is being saved.
    var economical = false
    /// The display this surface is on, whose GPU draws it; nil for the
    /// Settings preview, which takes the GPU the visualisers prefer.
    var displayID: CGDirectDisplayID?
    /// Called with how bright the effect is behind the lyrics (`StageMeter`).
    var onStageMeasured: ((StageMeter.Reading) -> Void)? = nil
    /// Where each frame's top rows are copied, for the strip over the menu bar.
    var mirror: WallpaperStripMirror? = nil
    /// The surface keeps its own time (`SceneDrive`); `time` and `flow` are only its first.
    var drive: SceneDrive? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> ShaderBackgroundRenderer { ShaderBackgroundRenderer() }

    func makeNSView(context: Context) -> ShaderSurfaceView {
        context.coordinator.displayID = displayID
        return ShaderSurfaceView.make(drawnBy: context.coordinator)
    }

    func updateNSView(_ view: ShaderSurfaceView, context: Context) {
        let renderer = context.coordinator
        renderer.displayID = displayID
        // Keeping its own time, it is already further on than this update knows.
        let own = drive != nil ? renderer.frame : nil
        renderer.frame = .init(style: style, time: own?.time ?? time, flow: own?.flow ?? flow, palette: palette,
            vividness: vividness, budget: ShaderRenderBudget.pixels(for: style, preview: preview, economical: economical))
        renderer.hears = sensitivity.map { ($0, .current(reduceMotion: reduceMotion)) }
        renderer.paused = paused
        renderer.meter.onReading = onStageMeasured
        renderer.mirror = mirror
        mirror?.redraw = { [weak view] in view?.draw() }
        renderer.drive = paused ? nil : drive
        renderer.keepTime(view)
        if paused { renderer.showStillIfNeeded(in: view) } else if !renderer.keepsTime { view.draw() }
    }

    static func dismantleNSView(_ view: ShaderSurfaceView, coordinator: ShaderBackgroundRenderer) {
        view.isPaused = true
        view.onLayout = nil
        view.delegate = nil
        coordinator.stopKeepingTime()
        coordinator.surfaceRemoved()
    }
}

/// An effect's Metal view. It is drawn only from the wallpaper's own frame
/// clock, and tells its renderer when it gains a size or a window, so a
/// surface made while its wallpaper is paused can show its still frame.
final class ShaderSurfaceView: MTKView {
    var onLayout: (@MainActor () -> Void)?

    @MainActor static func make(drawnBy renderer: ShaderBackgroundRenderer) -> ShaderSurfaceView {
        let view = ShaderSurfaceView(frame: .zero, device: renderer.adoptDisplayGPU())
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // The stage meter copies the frame it measures (`StageMeter`).
        view.framebufferOnly = false
        view.autoResizeDrawable = false
        view.enableSetNeedsDisplay = false
        view.isPaused = true // Drawn only from the wallpaper's own frame clock.
        view.layer?.isOpaque = true
        view.layer?.magnificationFilter = .linear
        view.delegate = renderer
        view.onLayout = { [weak renderer, weak view] in
            guard let view else { return }
            renderer?.keepTime(view)
            renderer?.showStillIfNeeded(in: view)
        }
        return view
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onLayout?()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onLayout?()
    }
}

/// How many pixels a GPU effect may shade per frame.
enum ShaderRenderBudget {
    /// Matches the native visualisers' ceiling for soft wallpaper fields.
    static let standard = 1_800_000.0
    static let heavy = 1_200_000.0
    static let preview = 220_000.0

    static func pixels(for style: ShaderStyle, preview: Bool, economical: Bool) -> Double {
        if preview { return Self.preview }
        let budget = style.cost == .heavy ? heavy : standard
        return economical ? budget * 0.6 : budget
    }

    /// The drawable for a view of `points` at `backingScale`: native pixels
    /// when they fit the budget, otherwise the same aspect scaled down.
    static func drawableSize(points: CGSize, backingScale: CGFloat, budget: Double) -> CGSize {
        guard points.width > 0, points.height > 0, points.width.isFinite, points.height.isFinite else {
            return CGSize(width: 1, height: 1)
        }
        let scale = backingScale.isFinite && backingScale > 0 ? backingScale : 2
        let native = CGSize(width: points.width * scale, height: points.height * scale)
        let fit = min(1, sqrt(max(1, budget) / Double(native.width * native.height)))
        return CGSize(width: max(1, (native.width * CGFloat(fit)).rounded(.down)),
                      height: max(1, (native.height * CGFloat(fit)).rounded(.down)))
    }
}

/// Keeps the shader's 32-bit time small. The wallpaper clocks run for as
/// long as the app does; once they pass about 2^16 seconds a Float can no
/// longer represent a frame step evenly and motion visibly stutters. Each
/// renderer starts from the clock's position within a fixed period, so a new
/// effect (a crossfade, a mode switch) never begins at the same state, then
/// advances continuously -- it never jumps while it is on screen.
struct ShaderTimeBase: Equatable {
    static let period = 4096.0
    private(set) var origin: SIMD2<Double>?

    mutating func uniforms(time: Double, flow: Double) -> SIMD2<Float> {
        let base = origin ?? SIMD2((time / Self.period).rounded(.down) * Self.period,
                                   (flow / Self.period).rounded(.down) * Self.period)
        origin = base
        return SIMD2(Float(time - base.x), Float(flow - base.y))
    }
}

@MainActor
final class ShaderBackgroundRenderer: NSObject, MTKViewDelegate {
    struct Frame {
        var style: ShaderStyle
        var time: Double
        var flow: Double
        var palette: AlbumWallpaperPalette
        var vividness: Double
        var budget: Double
    }

    /// Mirrors `WLSceneUniforms` in SceneShaders.metal.
    struct Uniforms {
        var size: SIMD2<Float>
        var pixelScale: SIMD2<Float>
        var time: Float
        var flow: Float
        var vividness: Float
        var padding: Float = 0
        var tintA: SIMD4<Float>
        var tintB: SIMD4<Float>
    }

    /// Mirrors `WLMusic` in SceneShaders.metal: silence unless told otherwise.
    /// The same springs as the rest of `SceneSound`, for what needs only a few.
    struct Music: Equatable {
        var bass: Float = 0, mid: Float = 0, treble: Float = 0, level: Float = 0, kick: Float = 0, hat: Float = 0
        /// How far the music has carried the scene (`SceneSound.run`).
        var drive: Float = 0
        var spare: Float = 0

        init(_ sound: SceneSound) {
            let thirds = sound.thirds
            bass = thirds.x; mid = thirds.y; treble = thirds.z; level = sound.lift
            kick = min(1, sound.voices.kick); hat = min(1, sound.voices.hat); drive = Float(sound.run)
        }
        init() {}
    }

    /// How strongly the scene answers the music, and how; nil, not at all.
    var hears: (sensitivity: Double, response: VisualizerResponse)?
    /// What every surface's visualiser is made of: one history of the sound,
    /// kept by whichever draws, so a new surface has the last seconds too.
    private static var shared = SceneSound()
    private let soundBuffers = SceneSoundBuffers(), targets = SceneTargets(), bodies = SceneBodies()

    /// The music for a frame shown at `time` on the scene's own clock.
    private func music(at time: Double) -> Music {
        let now = CACurrentMediaTime()
        guard let hears else {
            Self.shared.advance(nil, clock: now, time: now, calm: VisualizerResponse.current(reduceMotion: false).calm)
            return Music(Self.shared)
        }
        Self.shared.advance(VisualizerAudio.shared.latest(), clock: VisualizerAudio.shared.presentationTime, time: now,
                            sensitivity: hears.sensitivity, calm: hears.response.calm)
        return Music(Self.shared)
    }

    var frame: Frame?
    /// How the surface keeps its own time; nil, drawn as it is told to.
    var drive: SceneDrive?
    private var ticker: SceneTicker?
    var keepsTime: Bool { ticker?.isRunning ?? false }

    /// Starts, stops or paces the surface's own clock, for `drive`.
    func keepTime(_ view: ShaderSurfaceView) {
        guard drive != nil || ticker != nil else { return }
        if ticker == nil {
            ticker = SceneTicker { [weak self, weak view] now in
                guard let self, let view, let drive = self.drive, self.frame != nil else { return }
                if self.rest.look(hears: self.hears != nil, level: VisualizerAudio.shared.latest().level, at: now) {
                    self.ticker?.run(self.rest.paced(drive), for: view)
                }
                let phases = drive.phases(at: now)
                self.frame?.time = phases.colour
                self.frame?.flow = phases.flow
                view.draw()
            }
        }
        ticker?.run(rest.paced(drive), for: view)
    }
    func stopKeepingTime() { ticker?.stop(); ticker = nil }
    private var rest = SceneRest()

    /// The display this surface is on; nil for the Settings preview.
    var displayID: CGDirectDisplayID?
    /// The wallpaper's frame clock is paused: covered, Pause wallpaper, or
    /// the screens asleep.
    var paused = false
    /// The GPU this surface draws with.
    private(set) var gpu: ShaderGPU?
    /// Frames this surface has presented.
    private(set) var framesPresented = 0
    /// How bright the effect is behind the lyrics.
    let meter = StageMeter()
    var mirror: WallpaperStripMirror?
    private let cache: ShaderPipelineCache
    private var timeBase = ShaderTimeBase()
    private let inFlight = DispatchSemaphore(value: 2)
    private var stillScheduled = false
    private var compileWatch: AnyCancellable?

    init(cache: ShaderPipelineCache? = nil) {
        self.cache = cache ?? .shared
        super.init()
        // The GPU this surface draws with stays in use for as long as it does.
        self.cache.register(self)
    }

    /// Takes the display's GPU, for a surface that has none yet.
    func adoptDisplayGPU() -> MTLDevice? {
        if gpu == nil { gpu = cache.gpu(for: displayID) }
        return gpu?.device
    }

    /// A surface made while its wallpaper is paused shows one still frame
    /// instead of nothing -- a black desktop, under the scrim -- until the
    /// wallpaper resumes. It is drawn once the view has a size and a window
    /// and the effect has compiled, whichever comes last. A surface that has
    /// shown a frame keeps it while paused, as before.
    func showStillIfNeeded(in view: MTKView) {
        guard paused, framesPresented == 0, !stillScheduled else { return }
        stillScheduled = true
        // Not from inside SwiftUI's update or AppKit's layout.
        DispatchQueue.main.async { [weak self, weak view] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.stillScheduled = false
                guard let view, self.paused, self.framesPresented == 0 else { return }
                view.draw()
                if self.framesPresented == 0 { self.waitForCompile(view) }
            }
        }
    }

    /// The surface is gone: its GPU may be one nothing uses any more.
    func surfaceRemoved() {
        compileWatch = nil
        cache.scheduleRelease()
    }

    /// Tries the still again whenever an effect finishes compiling.
    private func waitForCompile(_ view: MTKView) {
        guard compileWatch == nil else { return }
        compileWatch = cache.$settled.dropFirst().sink { [weak self, weak view] _ in
            guard let self, let view else { return }
            self.showStillIfNeeded(in: view)
        }
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    nonisolated func draw(in view: MTKView) {
        // The view is permanently paused; only updateNSView and the
        // surface's own clock call draw(), on the main actor.
        MainActor.assumeIsolated { render(in: view) }
    }

    /// Which GPU draws a frame. Automatic graphics switching can move a
    /// display to the other GPU, and a window can move to a display another
    /// GPU drives: the surface follows once the effect is compiled there,
    /// and meanwhile keeps drawing where it is rather than going blank --
    /// though only with what that GPU already has: nothing is compiled on a
    /// GPU the surface is leaving, which would put it back to work.
    enum GPUChoice: Equatable { case current, display, none }

    nonisolated static func choose(current: UInt64?, display: UInt64?, readyOnCurrent: Bool,
                                   readyOnDisplay: Bool) -> GPUChoice {
        if let display, display != current, readyOnDisplay { return .display }
        if current != nil, readyOnCurrent { return .current }
        return .none
    }

    private func render(in view: MTKView) {
        guard let frame, view.bounds.width > 0, view.bounds.height > 0,
              inFlight.wait(timeout: .now()) == .success else { return }
        let wanted = cache.gpu(for: displayID)
        let onWanted = wanted.flatMap { cache.pipeline(for: frame.style, on: $0) }
        // Without a GPU for the display, the one in hand is all there is.
        let onCurrent = wanted?.id == gpu?.id ? onWanted : gpu.flatMap {
            wanted == nil ? cache.pipeline(for: frame.style, on: $0) : cache.compiledPipeline(for: frame.style, on: $0)
        }
        let pipeline: SceneProgram
        switch Self.choose(current: gpu?.id, display: wanted?.id, readyOnCurrent: onCurrent != nil,
                           readyOnDisplay: onWanted != nil) {
        case .display:
            guard let wanted, let onWanted else { inFlight.signal(); return }
            if gpu?.id != wanted.id {
                let left = gpu != nil
                gpu = wanted
                view.device = wanted.device
                // The GPU left behind may be one nothing uses any more.
                if left { cache.scheduleRelease() }
            }
            pipeline = onWanted
        case .current:
            guard let onCurrent else { inFlight.signal(); return }
            pipeline = onCurrent
        case .none:
            inFlight.signal(); return
        }
        guard let gpu else { inFlight.signal(); return }
        let points = view.bounds.size
        let drawable = ShaderRenderBudget.drawableSize(points: points,
            backingScale: view.window?.backingScaleFactor ?? 2, budget: frame.budget)
        if view.drawableSize != drawable { view.drawableSize = drawable }
        guard let pass = view.currentRenderPassDescriptor, let target = view.currentDrawable,
              let command = gpu.queue.makeCommandBuffer() else { inFlight.signal(); return }
        let clock = timeBase.uniforms(time: frame.time, flow: frame.flow)
        let music = music(at: frame.time)
        if frame.style.bodies == nil { bodies.release() }
        guard Self.encode(pipeline, frame: frame, clock: clock, music: music, sound: Self.shared, buffers: soundBuffers, targets: targets, bodies: bodies,
                          points: points, pixels: drawable, pass: pass, command: command) else { inFlight.signal(); return }
        meter.measure(target.texture, on: command, at: CACurrentMediaTime())
        mirror?.copy(target.texture, of: view, on: command)
        let semaphore = inFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.present(target)
        command.commit()
        framesPresented &+= 1
        compileWatch = nil
    }

    static func uniforms(for frame: Frame, clock: SIMD2<Float>, points: CGSize, pixels: CGSize) -> Uniforms {
        func tint(_ index: Int) -> SIMD4<Float> {
            let stop = frame.palette.stops.indices.contains(index) ? frame.palette.stops[index] : .zero
            return SIMD4(stop.x, stop.y, stop.z, 1)
        }
        return Uniforms(
            size: SIMD2(Float(points.width), Float(points.height)),
            pixelScale: SIMD2(Float(pixels.width / points.width), Float(pixels.height / points.height)),
            time: clock.x, flow: clock.y, vividness: Float(min(1.8, max(0, frame.vividness))),
            tintA: tint(0), tintB: tint(2))
    }

    /// One frame into `pass`. What a surface keeps from frame to frame it
    /// passes in; a single picture needs none of it.
    @discardableResult
    static func encode(_ program: SceneProgram, frame: Frame, clock: SIMD2<Float>, music: Music = Music(), sound: SceneSound? = nil,
                       buffers: SceneSoundBuffers? = nil, targets: SceneTargets? = nil, bodies: SceneBodies? = nil, points: CGSize,
                       pixels: CGSize, pass: MTLRenderPassDescriptor, command: MTLCommandBuffer) -> Bool {
        let device = command.device
        var still = SceneSound()
        if sound == nil { still.advance(nil, clock: frame.time, time: frame.time) }
        let sound = sound ?? still
        guard let heard = (buffers ?? SceneSoundBuffers()).write(sound, on: device) else { return false }
        let bodies = bodies ?? SceneBodies()
        bodies.advance(heard: heard, at: frame.time, with: program, on: device, command: command)
        if program.isBuilt {
            guard let colour = pass.colorAttachments[0], let shown = colour.texture,
                  let own = (targets ?? SceneTargets()).textures(width: shown.width, height: shown.height, on: device) else { return false }
            colour.texture = own.colour
            colour.resolveTexture = shown
            colour.loadAction = .clear
            colour.storeAction = .multisampleResolve
            pass.depthAttachment.texture = own.depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = 1
            pass.depthAttachment.storeAction = .dontCare
        } else {
            targets?.release()
        }
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var uniforms = uniforms(for: frame, clock: clock, points: points, pixels: pixels)
        // Its own time runs with the music: slowly through a quiet passage and
        // three times as fast through a full one.
        uniforms.flow = 0.25 * clock.y + 0.7 * Float(sound.run)
        var stops = frame.palette.stops.map(oklab)
        while stops.count < 5 { stops.append(stops.last ?? .zero) }
        // (A city at night takes the light blue alone from a cover without colour.)
        let ice = frame.style == .lightTrails
        if !ice || frame.palette.plain < 1 { stops = SceneColours.fanned(stops) }
        if ice { stops = SceneColours.iced(stops, atLeast: frame.palette.plain) }
        stops = SceneColours.moved(stops, time: frame.time, drive: Double(music.drive))
        var music = music
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        stops.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1)
        }
        encoder.setVertexBytes(&music, length: MemoryLayout<Music>.stride, index: 2)
        encoder.setFragmentBytes(&music, length: MemoryLayout<Music>.stride, index: 2)
        encoder.setVertexBuffer(heard, offset: 0, index: 3)
        encoder.setFragmentBuffer(heard, offset: 0, index: 3)
        if let moved = bodies.buffer { encoder.setVertexBuffer(moved, offset: 0, index: 4) }
        // (Thunderstorm's tree is a table of its boughs in a picture, read as they are set out.)
        for (index, picture) in program.pictures.enumerated() { encoder.setFragmentTexture(picture, index: index); encoder.setVertexTexture(picture, index: index) }
        for (part, state) in program.states {
            encoder.setRenderPipelineState(state)
            if let depth = part.depth ? program.solid : program.flat { encoder.setDepthStencilState(depth) }
            encoder.drawPrimitives(type: part.kind, vertexStart: 0, vertexCount: part.count, instanceCount: part.copies)
        }
        encoder.endEncoding()
        return true
    }

    /// Gamma-encoded sRGB to OKLab, the space SwiftUI interpolates
    /// gradient stops in.
    nonisolated static func oklab(_ rgb: SIMD3<Float>) -> SIMD4<Float> {
        func linear(_ c: Float) -> Float {
            let c = min(1, max(0, c))
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linear(rgb.x), g = linear(rgb.y), b = linear(rgb.z)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD4(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s, 0)
    }
}

/// One GPU as the effects use it: the device, command queue and shader
/// library the visualisers share for it (`VisualizerGPU.Context`).
struct ShaderGPU {
    /// The device's registry ID, which every cache keys by.
    let id: UInt64
    let device: MTLDevice
    let queue: MTLCommandQueue
    let library: MTLLibrary

    init(id: UInt64, device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        self.id = id
        self.device = device
        self.queue = queue
        self.library = library
    }

    @MainActor init(_ context: VisualizerGPU.Context) {
        self.init(id: context.device.registryID, device: context.device, queue: context.queue, library: context.library)
    }
}

/// Compiled effects per GPU, shared by every display on that GPU and by both
/// sides of a crossfade. Each is compiled once per GPU, off the main thread.
///
/// Until an effect has *settled* on a display's GPU -- compiled, or failed --
/// its view there has nothing to draw, so a crossfade into it waits rather
/// than fading towards an empty view. An effect that fails to compile draws
/// the fallback effect meanwhile and is tried again later instead of staying
/// black for the rest of the session.
///
/// A GPU that no display uses and no surface draws with any more is let go,
/// with the visualisers' context for it (see `releaseUnusedGPUs`).
@MainActor
final class ShaderPipelineCache: ObservableObject {
    /// Starts compiling `style` on a GPU and reports the result on the main
    /// actor; false when it cannot even start (the effect is missing).
    typealias Compiler = @MainActor (ShaderStyle, ShaderGPU, @escaping @MainActor (SceneProgram?) -> Void) -> Bool
    /// The GPU driving a display, or the one preferred when there is none.
    typealias GPUFinder = @MainActor (CGDirectDisplayID?) -> ShaderGPU?
    /// The registry IDs of the GPUs a surface may draw with now (see
    /// `VisualizerGPU.devicesInUse`).
    typealias GPUsInUse = @MainActor () -> Set<UInt64>

    static let shared: ShaderPipelineCache = {
        let cache = ShaderPipelineCache()
        cache.followDisplayChanges()
        return cache
    }()
    /// Drawn while another effect is unavailable: light, and the plainest.
    static let fallback: ShaderStyle = .waves
    static let retryInterval: TimeInterval = 30
    /// How long a display's GPU is trusted before it is looked up again, as
    /// for the visualisers: automatic graphics switching can move a display
    /// between GPUs without changing its ID.
    static let deviceCheckInterval: TimeInterval = 2
    /// How long after a display or surface change the GPUs nothing uses are
    /// let go: long enough for every surface to look its display's GPU up
    /// again.
    static let releaseDelay: TimeInterval = 3

    struct Key: Hashable {
        let gpu: UInt64
        let style: ShaderStyle
    }

    /// Effects that have compiled, or failed and use the fallback, per GPU.
    @Published private(set) var settled: Set<Key> = []
    /// When the last compile finished, on the cache's clock (system uptime).
    private(set) var lastSettledAt: TimeInterval?
    private var pipelines: [Key: SceneProgram] = [:]
    /// When each was last asked for, to draw with.
    private var used: [Key: TimeInterval] = [:]
    private var compiling: Set<Key> = []

    /// A compile is in flight: some surface may be holding its crossfade.
    var isCompiling: Bool { !compiling.isEmpty }
    private var failedAt: [Key: TimeInterval] = [:]
    private var displayGPUs: [CGDirectDisplayID?: (gpu: ShaderGPU, checkedAt: TimeInterval)] = [:]
    /// The surfaces drawing with this cache; each one's GPU stays in use.
    private struct Surface { weak var renderer: ShaderBackgroundRenderer? }
    private var surfaces: [ObjectIdentifier: Surface] = [:]
    private let compiler: Compiler
    private let findGPU: GPUFinder
    private let gpusInUse: GPUsInUse
    private let releaseContexts: @MainActor (Set<UInt64>) -> Void
    private let clock: () -> TimeInterval
    private var schedulesReleases = false
    private var releaseScheduled = false
    private var displayObserver: NSObjectProtocol?

    /// `gpusInUse` defaults to the visualisers' GPUs when they are the ones
    /// `gpus` finds (the default), and their contexts are then let go with
    /// this cache's; a cache given its own GPUs keeps to them.
    init(compiler: @escaping Compiler = ShaderPipelineCache.compileWithMetal,
         gpus: GPUFinder? = nil,
         gpusInUse: GPUsInUse? = nil,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.compiler = compiler
        self.findGPU = gpus ?? { VisualizerGPU.shared.context(for: $0).map(ShaderGPU.init) }
        self.gpusInUse = gpusInUse ?? (gpus == nil ? { VisualizerGPU.devicesInUse() } : { [] })
        self.releaseContexts = gpus == nil ? { VisualizerGPU.shared.releaseContexts(keeping: $0) } : { _ in }
        self.clock = clock
    }

    /// The GPU that draws a surface on `display` (nil: the Settings preview),
    /// looked up again every couple of seconds.
    func gpu(for display: CGDirectDisplayID?) -> ShaderGPU? {
        let now = clock()
        let known = displayGPUs[display]
        if let known, now - known.checkedAt >= 0, now - known.checkedAt < Self.deviceCheckInterval {
            return known.gpu
        }
        guard let gpu = findGPU(display) else {
            displayGPUs[display] = nil
            return nil
        }
        // The display moved: the GPU it left may be one nothing uses now.
        if let known, known.gpu.id != gpu.id { scheduleRelease() }
        displayGPUs[display] = (gpu, now)
        return gpu
    }

    /// A surface drawing with this cache. The GPU it draws with stays in use
    /// for as long as it does.
    func register(_ renderer: ShaderBackgroundRenderer) {
        surfaces = surfaces.filter { $0.value.renderer != nil }
        surfaces[ObjectIdentifier(renderer)] = Surface(renderer: renderer)
    }

    /// Lets go of every GPU that no display uses and no surface draws with
    /// any more: its pipelines and settled effects here, and the visualisers'
    /// device, queue and library for it. After an external display wired to
    /// a MacBook Pro's discrete GPU was unplugged, they were held for the
    /// rest of the session, which may keep macOS from switching that GPU off.
    func releaseUnusedGPUs() {
        var live = gpusInUse()
        surfaces = surfaces.filter { $0.value.renderer != nil }
        for surface in surfaces.values {
            if let id = surface.renderer?.gpu?.id { live.insert(id) }
        }
        let kept: (Key) -> Bool = { live.contains($0.gpu) }
        pipelines = pipelines.filter { kept($0.key) }
        used = used.filter { kept($0.key) }
        failedAt = failedAt.filter { kept($0.key) }
        // A compile still running for a GPU let go is dropped when it ends.
        compiling = compiling.filter(kept)
        let stillSettled = settled.filter(kept)
        if stillSettled != settled { settled = stillSettled }
        displayGPUs = displayGPUs.filter { live.contains($0.value.gpu.id) }
        releaseContexts(live)
    }

    /// How long a scene is not drawn before its pictures may be let go: well past any crossfade out of it.
    static let unseenAfter: TimeInterval = 10

    /// Lets go of the scenes made from pictures that nobody sees any more,
    /// but for the one seen last, which is the likeliest to come back. Each
    /// holds 10 to 60 MB on the graphics side, and all that had been shown
    /// were kept until a display was unplugged: with a new wallpaper for each
    /// song the app grew and grew. (Those drawn by a formula alone weigh next
    /// to nothing and stay.)
    private func releaseUnseenPictures() {
        let now = clock(), shown = Set(surfaces.values.compactMap { surface -> Key? in
            guard let renderer = surface.renderer, let gpu = renderer.gpu, let style = renderer.frame?.style else { return nil }
            return Key(gpu: gpu.id, style: style)
        })
        let unseen = pipelines.keys.filter { key in
            !shown.contains(key) && pipelines[key]?.pictures.isEmpty == false && now - (used[key] ?? 0) > Self.unseenAfter
        }.sorted { (used[$0] ?? 0) > (used[$1] ?? 0) }
        for key in unseen.dropFirst() {
            pipelines[key] = nil
            used[key] = nil
            settled.remove(key)
        }
    }

    /// Looks for GPUs nothing uses any more a little after something may
    /// have stopped using one: the displays changed, or a surface moved to
    /// another GPU or went away. Only the shared cache does this.
    func scheduleRelease() {
        guard schedulesReleases, !releaseScheduled else { return }
        releaseScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseDelay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.releaseScheduled = false
                self.releaseUnusedGPUs()
            }
        }
    }

    private func followDisplayChanges() {
        schedulesReleases = true
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.scheduleRelease() }
        }
    }

    /// Whether a surface on `display` has something to draw `style` with.
    /// With no GPU at all nothing will ever compile, so nothing waits.
    func isSettled(_ style: ShaderStyle, display: CGDirectDisplayID?) -> Bool {
        guard let gpu = gpu(for: display) else { return true }
        return isSettled(style, on: gpu)
    }

    func isSettled(_ style: ShaderStyle, on gpu: ShaderGPU) -> Bool {
        settled.contains(Key(gpu: gpu.id, style: style))
    }

    /// Starts compiling an effect that is about to be shown on `display`.
    func prepare(_ style: ShaderStyle, display: CGDirectDisplayID?) {
        guard let gpu = gpu(for: display) else { return }
        prepare(style, on: gpu)
    }

    func prepare(_ style: ShaderStyle, on gpu: ShaderGPU) {
        if pipelines[Key(gpu: gpu.id, style: style)] == nil { request(style, on: gpu) }
    }

    /// What `style` is drawn with on `gpu` without compiling anything there:
    /// its own pipeline, the fallback's while it has failed, or nil.
    func compiledPipeline(for style: ShaderStyle, on gpu: ShaderGPU) -> SceneProgram? {
        let key = Key(gpu: gpu.id, style: style)
        if let own = pipelines[key] { used[key] = clock(); return own }
        guard failedAt[key] != nil, style != Self.fallback else { return nil }
        return pipelines[Key(gpu: gpu.id, style: Self.fallback)]
    }

    /// What to draw `style` with on `gpu`: its own pipeline, the fallback's
    /// while it has failed, or nil while it is still compiling.
    func pipeline(for style: ShaderStyle, on gpu: ShaderGPU) -> SceneProgram? {
        let key = Key(gpu: gpu.id, style: style)
        if pipelines[key] == nil { request(style, on: gpu) }
        if let own = pipelines[key] { used[key] = clock(); return own }
        guard failedAt[key] != nil, style != Self.fallback else { return nil }
        let fallback = Key(gpu: gpu.id, style: Self.fallback)
        if pipelines[fallback] == nil { request(Self.fallback, on: gpu) }
        return pipelines[fallback]
    }

    private func request(_ style: ShaderStyle, on gpu: ShaderGPU) {
        let key = Key(gpu: gpu.id, style: style)
        guard !compiling.contains(key) else { return }
        if let failed = failedAt[key], clock() - failed < Self.retryInterval { return }
        compiling.insert(key)
        let started = compiler(style, gpu) { [weak self] state in self?.finish(key, state) }
        if !started {
            // Reported later: this can run while SwiftUI is drawing.
            Task { @MainActor [weak self] in self?.finish(key, nil) }
        }
    }

    private func finish(_ key: Key, _ state: SceneProgram?) {
        // Not kept for a GPU let go while it compiled.
        guard compiling.remove(key) != nil else { return }
        lastSettledAt = clock()
        if let state {
            pipelines[key] = state
            used[key] = clock()
            failedAt[key] = nil
            releaseUnseenPictures()
        } else {
            failedAt[key] = clock()
        }
        if !settled.contains(key) { settled.insert(key) }
    }

    static func compileWithMetal(_ style: ShaderStyle, on gpu: ShaderGPU,
                                 _ done: @escaping @MainActor (SceneProgram?) -> Void) -> Bool {
        let device = gpu.device, library = gpu.library
        DispatchQueue.global(qos: .userInitiated).async {
            let program: SceneProgram?
            do { program = try SceneProgram(style, device: device, library: library) } catch {
                NSLog("Visualiser %@: %@", style.rawValue, String(describing: error))
                program = nil
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(program) } }
        }
        return true
    }
}
