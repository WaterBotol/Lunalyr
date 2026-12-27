import MetalKit
import QuartzCore
import SwiftUI

enum AudioVisualizerStyle: String, CaseIterable, Identifiable {
    case starTrails, aurora, curtainAurora, fosforaAurora, tunnel, wavefield, wavefieldSphere, overprint
    var id: String { rawValue }
    var isWavefield: Bool { self == .wavefield || self == .wavefieldSphere }
    var title: String {
        switch self {
        case .aurora: return "Spectral Aurora"
        case .tunnel: return "Spectrum Tunnel"
        case .curtainAurora: return "Aurora Curtains"
        case .fosforaAurora: return "Fosfora Aurora"
        case .wavefield: return "Wavefield"
        case .wavefieldSphere: return "Wavefield Sphere"
        case .starTrails: return "Star Trails"
        case .overprint: return "Overprint"
        }
    }
    var detail: String {
        switch self {
        case .aurora: return "A flowing sky with a ribbon for each musical register."
        case .tunnel: return "An immersive passage carved from the live spectrum."
        case .curtainAurora: return "Bass on the left, treble on the right. Each curtain’s sections bend, widen and glow with their own frequencies."
        case .fosforaAurora: return "Seven luminous frequency ribbons, adapted from Fosfora’s open-source Aurora."
        case .wavefield: return "Live spectral peaks redraw Wavefield’s heatmap interference patterns."
        case .wavefieldSphere: return "Wavefield’s interference patterns wrap around a three-dimensional sphere."
        case .starTrails: return "Two craft circle each other and leave neon trails: the tune bends the pink one, the bass the green one. A kick rushes the stars forward, a snare is lightning in the clouds, hi-hats glitter, and each note of a chord has its own stars. The sky takes the album’s colours."
        case .overprint: return "Overlapping matte ink in album colours. Bass swells a plate, mids shift the overlap, and highs bring out fine dots."
        }
    }
    /// The one shown in place of a scene that was removed (the owner, 24 Dec
    /// 2026: Silk Ribbons, Wavefield Original, Wavecore, Light 3D, Colour Strata).
    static func replacing(_ removed: String) -> AudioVisualizerStyle? {
        switch removed {
        case "silk": return .aurora
        case "wavefieldOriginal": return .wavefield
        case "light3D": return .wavefieldSphere
        case "wavecore": return .tunnel
        case "colourStrata": return .overprint
        default: return nil
        }
    }
    var fragment: String? {
        switch self {
        case .tunnel: return "tunnelFragment"
        case .starTrails: return "starTrailsFragment"
        case .overprint: return "overprintFragment"
        case .curtainAurora: return "curtainAuroraFragment"
        case .fosforaAurora: return "fosforaAuroraFragment"
        case .wavefield, .wavefieldSphere: return "wavefieldFragment"
        default: return "auroraFragment"
        }
    }
}

/// The imported scenes are the entire wallpaper. They render directly into
/// one Metal surface; nothing reactive is overlaid on an ambient effect.
/// Lunalyr's existing scheduled frame drives this view, so it shares the
/// wallpaper's frame limit and sleep/occlusion pause.
@MainActor
struct AudioVisualizerView: NSViewRepresentable {
    let style: AudioVisualizerStyle
    let time: Double
    var paused = false
    var preview = false
    var palette: AlbumWallpaperPalette?
    /// How much of `palette` is drawn, 0 (the scene's own colours) to 1.
    /// NowPlayingView passes its palette fade (`albumTint`), so the album
    /// colours ease out with the wallpaper's instead of switching off in one
    /// frame (Anim #16).
    var albumWeight: Double = 1
    /// Colour richness for the shader, or nil for the Colour richness
    /// setting.
    var vividness: Double?
    /// Called once, after the first frame is sent to the screen: the scene's
    /// pipeline compiles on first use, and until then there is nothing to
    /// show, so the wallpaper's crossfade into it waits for this.
    var onFirstFrame: (() -> Void)? = nil
    /// Called with how bright the scene is behind the lyrics (`StageMeter`).
    var onStageMeasured: ((StageMeter.Reading) -> Void)? = nil
    /// Where each frame's top rows are copied, for the strip over the menu bar.
    var mirror: WallpaperStripMirror? = nil
    /// The surface keeps its own time (`SceneDrive`); `time` is only its first.
    var drive: SceneDrive? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator(preview: preview) }
    func makeNSView(context: Context) -> MTKView {
        let view = SceneMetalView(frame: .zero, device: context.coordinator.device)
        // It may be given its window after its first update: its clock starts then.
        view.onWindow = { [weak coordinator = context.coordinator, weak view] in if let view { coordinator?.keepTime(view) } }
        view.colorPixelFormat = .bgra8Unorm
        // The stage meter copies the frame it measures (`StageMeter`).
        view.framebufferOnly = false
        view.autoResizeDrawable = false
        view.enableSetNeedsDisplay = false
        view.isPaused = true // Draw only from the containing scheduled frame.
        view.delegate = context.coordinator
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) {
        let coordinator = context.coordinator, response = VisualizerResponse.current(reduceMotion: reduceMotion)
        // What a frame is made of, but for when it is.
        coordinator.prepareAt = { [weak coordinator, style, palette, albumWeight, vividness] at in
            coordinator?.prepare(style: style, time: at, response: response, palette: palette, albumWeight: albumWeight, vividness: vividness)
        }
        coordinator.drive = paused ? nil : drive
        coordinator.keepTime(view)
        if !coordinator.keepsTime { coordinator.prepareAt?(time) }
        context.coordinator.onFirstFrame = onFirstFrame
        context.coordinator.meter.onReading = onStageMeasured
        context.coordinator.mirror = mirror
        mirror?.redraw = { [weak view] in view?.draw() }
        if !paused, !coordinator.keepsTime { view.draw() }
    }
    static func dismantleNSView(_ view: MTKView, coordinator: Coordinator) {
        (view as? SceneMetalView)?.onWindow = nil
        view.isPaused = true; view.delegate = nil; coordinator.stopKeepingTime()
    }

    /// Everything one scene binds for a frame. It is computed once, so the
    /// photosensitivity probe and the full-size pass see the same modal state.
    struct SceneInputs {
        var uniforms: VizUniforms
        var field: WavefieldFrame?
        var bands: [Float]
        var waveform: [Float]
        var colours: [SIMD4<Float>]
        /// Star Trails' simulation state (fragment buffer 6; nil for other scenes).
        var starTrails: StarTrailsBinding?
    }
    /// Where Star Trails' state comes from: a surface's ring buffer, or bytes for a static frame.
    enum StarTrailsBinding {
        case buffer(MTLBuffer)
        case bytes([SIMD4<Float>])
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        /// Makes ready the frame at a time on the visualisers' clock.
        var prepareAt: ((Double) -> Void)?
        /// How the surface keeps its own time; nil, drawn as it is told to.
        var drive: SceneDrive?
        private var ticker: SceneTicker?
        var keepsTime: Bool { ticker?.isRunning ?? false }
        func keepTime(_ view: MTKView) {
            guard drive != nil || ticker != nil else { return }
            if ticker == nil {
                ticker = SceneTicker { [weak self, weak view] now in
                    guard let self, let view, let drive = self.drive else { return }
                    if self.rest.look(hears: Settings.shared.audioReactiveEnabled, level: VisualizerAudio.shared.latest().level, at: now) {
                        self.ticker?.run(self.rest.paced(drive), for: view)
                    }
                    self.prepareAt?(drive.phases(at: now).visualizer)
                    view.draw()
                }
            }
            ticker?.run(rest.paced(drive), for: view)
        }
        private var rest = SceneRest()
        func stopKeepingTime() { ticker?.stop(); ticker = nil; prepareAt = nil }

        /// How bright the scene is behind the lyrics.
        let meter = StageMeter()
        var mirror: WallpaperStripMirror?
        /// The shared device, queue and pipelines for this surface's GPU.
        private var gpu: VisualizerGPU.Context?
        private var probe: ExposureProbe?
        /// The limiter's CPU copy, for a GPU whose kernel can't be built.
        /// A surface holds this or `probe`, never both.
        private var cpuProbe: CPUExposureProbe?
        private var displayID: CGDirectDisplayID?
        private let preview: Bool
        private let inFlight = DispatchSemaphore(value: 2)
        private let gpuTimer = GPUFrameTimer()
        /// Internal for tests; drawFrame adjusts it from `gpuTimer`.
        var ladder = RenderScaleLadder()
        private var smoothing = VisualizerSmoother()
        /// What this surface's scene is shown of the sound types (idle hides them).
        private var soundGate = SoundTypeIdleGate()
        private var wavefieldModes = WavefieldModes()
        /// Star Trails' shared simulation (from the timelines) and this surface's ring of
        /// state buffers, one per frame in flight plus one, so the CPU never writes a
        /// buffer the GPU is still reading.
        private var starTrailsSimulations: StarTrailsSimulations?
        private var starTrailsBuffers: [MTLBuffer] = []
        private var starTrailsNext = 0
        private var style: AudioVisualizerStyle = .aurora
        private var hasStyle = false
        private var sceneTime = 0.0
        private var response = VisualizerResponse()
        private var frame = AudioSnapshot()
        private var palette: AlbumWallpaperPalette?
        private var albumWeight = 1.0
        private var vividness: Double?
        private var lastAudibleTime = -Double.infinity
        /// Told once, after the first frame is committed (see `AudioVisualizerView.onFirstFrame`).
        var onFirstFrame: (() -> Void)?
        private(set) var hasPresented = false
        /// Whether this surface has shown a frame, and whether the last one
        /// went through the limiter. A limiter starting on a surface that
        /// is already showing keeps its brightness. A new surface for a scene
        /// that is on screen (the copy a crossfade fades out) starts at the
        /// level the scene is shown at; one bringing a scene on screen fades in.
        private var hasDrawn = false, limiting = false
        /// The scene the limiter last measured, which `ExposureMemory` files
        /// the probe's level under (the style may have changed since).
        private var limitedStyle: AudioVisualizerStyle?
        /// When the display's GPU was last checked; automatic graphics
        /// switching can move a display between GPUs without changing its ID.
        private var deviceCheckedAt = -Double.infinity
        nonisolated static let deviceCheckInterval = 2.0

        init(preview: Bool = false) {
            self.preview = preview
            super.init()
            gpu = VisualizerGPU.shared.context(for: nil)
        }

        var device: MTLDevice? { gpu?.device }
        /// Colour richness applied in the shader: the override a stand-in
        /// passes, otherwise the setting.
        var shaderVividness: Double { vividness ?? Settings.shared.vividness }

        func prepare(style: AudioVisualizerStyle, time: Double, response: VisualizerResponse,
                     palette: AlbumWallpaperPalette?, albumWeight: Double = 1, vividness: Double? = nil) {
            let clock = CACurrentMediaTime()
            prepare(style: style, time: time, response: response, palette: palette, albumWeight: albumWeight,
                    vividness: vividness, sound: VisualizerAudio.shared.latest(), at: clock, timelines: .shared)
        }
        /// `sound` is what the listener hears at `clock` (`CACurrentMediaTime`
        /// seconds). The render harness (Tests/Swift/Support) passes its own
        /// analyser's reading, a simulated clock and its own timelines.
        func prepare(style: AudioVisualizerStyle, time: Double, response: VisualizerResponse,
                     palette: AlbumWallpaperPalette?, albumWeight: Double = 1, vividness: Double?, sound: AudioSnapshot,
                     at clock: Double, timelines: VisualizerTimelines) {
            self.vividness = vividness
            self.albumWeight = min(1, max(0, albumWeight.isFinite ? albumWeight : 1))
            // A surface's first frame is not a break: it may be the copy of
            // the outgoing scene that fades out while another surface keeps
            // the same timeline running.
            let settled = hasStyle
            let rebuilt = settled && self.style != style
            if self.style.isWavefield, !style.isWavefield { wavefieldModes = WavefieldModes() }
            // Each scene costs the GPU differently: the new one starts at
            // full resolution and is measured afresh, rather than keeping
            // the Tunnel's half-resolution rung (or a light scene's budget).
            if rebuilt { restartScaleLadder() }
            let newPalette = settled && palette != self.palette
            self.style = style; hasStyle = true
            self.response = response
            self.palette = palette
            if style == .starTrails { starTrailsSimulations = timelines.starTrails }
            var target = sound
            // The captured RMS is scaled by 2.4. Keep the live source through
            // short rests, even if capture continues delivering silence.
            let recentlyAudible = clock - lastAudibleTime < 0.6
            let threshold: Float = recentlyAudible ? 0.0006 : 0.0012
            let audible = target.wavefield.rms >= threshold * 2.4
            let returned = settled && audible && !recentlyAudible
            // Music returning after a rest, a new scene and a new cover are
            // moments where the scene clock can restart unnoticed.
            sceneTime = timelines.time(for: style, source: time, rate: response.motionScale, pace: smoothing.fullness.pace(calm: response.calm),
                wallClock: clock, atBreak: rebuilt || newPalette || returned)
            let resting = !audible && !recentlyAudible
            if audible {
                lastAudibleTime = clock
            } else if !recentlyAudible {
                // A rest in a song stays a rest; what lasts longer is no song.
                let alive = clock - lastAudibleTime < 60 ? Float(Easing.smoothstep((clock - lastAudibleTime - 2) / 5)) : 1
                var idle = style.isWavefield ? AudioSnapshot() : Self.ambientSpectrum(at: sceneTime, alive: alive)
                idle.sound = target.sound
                target = idle
            }
            // While idle nothing new flares and the counters hold; the
            // sustained classes fade out and back in over a quarter second.
            target.sound = soundGate.frame(target.sound, live: audible || recentlyAudible, at: clock)
            frame = smoothing.frame(target, at: clock, resting: resting)
            frame.fullness = smoothing.fullness.lift
        }
        /// The smoothed sound the next frame draws (read by the render harness).
        var preparedSound: AudioSnapshot { frame }
        /// A quiet, slowly changing spectrum for the wallpaper renderer.
        /// Leave capture, meters, and beat detection on the real audio.
        /// `alive`: with no song at all a slow swell goes up through it, from the
        /// low notes to the high ones, so the wallpaper keeps moving (the owner,
        /// 26 Dec 2026: "when no songs are playing ... still be movement").
        static func ambientSpectrum(at time: Double, alive: Float = 1) -> AudioSnapshot {
            var ambient = AudioSnapshot()
            for band in ambient.bands.indices {
                let x = Double(band) / Double(AudioSnapshot.bandCount - 1)
                let still = 0.16 + 0.055 * sin(7 * x + 0.24 * time) + 0.025 * cos(13 * x - 0.17 * time)
                let moving = 0.25 + 0.17 * sin(5 * x - 0.62 * time) + 0.05 * cos(13 * x + 0.35 * time)
                ambient.bands[band] = Float(still) + (Float(moving) - Float(still)) * alive
            }
            let bandsPerComponent = AudioSnapshot.bandCount / AudioSnapshot.componentCount
            for component in ambient.components.indices {
                let start = component * bandsPerComponent
                ambient.components[component] = ambient.bands[start..<(start + bandsPerComponent)]
                    .reduce(0, +) / Float(bandsPerComponent)
            }
            ambient.bass = ambient.components[1]
            ambient.mid = ambient.components[3]
            ambient.treble = ambient.components[6]
            ambient.level = 0.12
            ambient.centroid = 0.45
            return ambient
        }

        nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        nonisolated func draw(in view: MTKView) {
            // The view is permanently paused and only updateNSView calls
            // draw(), synchronously on the main actor.
            MainActor.assumeIsolated { drawFrame(in: view) }
        }
        /// Follows the surface to the GPU that drives its display, when the
        /// window moves to another display and every couple of seconds, since
        /// a dual-GPU MacBook Pro can move a display to the other GPU.
        private func followDisplay(of view: MTKView, at now: Double) {
            guard let id = view.window?.screen?.versoDisplayID,
                  Self.shouldCheckDevice(display: id, current: displayID, now: now, checkedAt: deviceCheckedAt) else { return }
            displayID = id
            deviceCheckedAt = now
            guard let context = VisualizerGPU.shared.context(for: id),
                  context.device.registryID != gpu?.device.registryID else { return }
            move(to: context, at: now)
            view.device = context.device
        }
        /// Draws with `context` (another GPU) from the next frame on. The
        /// limiter carries on from the brightness on screen: dropping it
        /// used to make the next frame adopt the scene's full brightness at
        /// once, a jump of up to the whole limited rise.
        func move(to context: VisualizerGPU.Context, at now: Double) {
            rememberLimitedLevel(at: now)
            gpu = context
            probe = nil
            cpuProbe = nil
            restartScaleLadder()
        }
        private func restartScaleLadder() {
            ladder.reset()
            gpuTimer.reset()
        }
        nonisolated static func shouldCheckDevice(display: CGDirectDisplayID, current: CGDirectDisplayID?,
                                                  now: Double, checkedAt: Double) -> Bool {
            display != current || now - checkedAt >= deviceCheckInterval || now < checkedAt
        }
        private func drawFrame(in view: MTKView) {
            guard view.bounds.width > 0, view.bounds.height > 0 else { return }
            followDisplay(of: view, at: CACurrentMediaTime())
            guard let gpu, inFlight.wait(timeout: .now()) == .success else { return }
            guard let fragment = style.fragment, let pipeline = gpu.pipeline(fragment) else {
                inFlight.signal(); return
            }
            let fps = preview ? 15 : Double(Settings.shared.effectiveAnimationRate.rawValue)
            if let average = gpuTimer.drain(minimumSamples: 30) {
                ladder.adjust(averageGPUTime: average, budget: 1 / fps)
            }
            let backing = view.window?.backingScaleFactor ?? 2
            let native = CGSize(width: view.bounds.width * backing, height: view.bounds.height * backing)
            let wanted = Self.drawableSize(native: native, style: style, preview: preview, ladderScale: ladder.scale)
            if view.drawableSize != wanted { view.drawableSize = wanted }
            guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let command = gpu.queue.makeCommandBuffer() else {
                inFlight.signal(); return
            }
            guard encodeFrame(pipeline, on: gpu, into: command, pass: pass, size: wanted,
                              sensitivity: Settings.shared.audioSensitivity, at: CACurrentMediaTime()) != nil else {
                inFlight.signal(); return
            }
            meter.measure(drawable.texture, on: command, at: CACurrentMediaTime())
            mirror?.copy(drawable.texture, of: view, on: command)
            let timer = gpuTimer, semaphore = inFlight
            command.addCompletedHandler { buffer in
                timer.record(buffer.gpuEndTime - buffer.gpuStartTime)
                semaphore.signal()
            }
            command.present(drawable); command.commit()
            if !hasPresented {
                hasPresented = true
                // This runs inside a SwiftUI update (updateNSView), where
                // view state must not change.
                if let report = onFirstFrame { DispatchQueue.main.async { report() } }
            }
        }
        /// The drawable for a surface of `native` pixels. Soft wallpaper
        /// fields do not need retina-sized offscreen surfaces (text keeps
        /// native resolution in its separate view), so each scene has a pixel
        /// budget, which the ladder trims while the GPU falls behind.
        nonisolated static func drawableSize(native: CGSize, style: AudioVisualizerStyle, preview: Bool,
                                             ladderScale: CGFloat = 1) -> CGSize {
            let cap = preview ? 220_000.0 : (style.isWavefield || style == .tunnel ? 950_000.0 : 1_800_000.0)
            let budgetScale = min(1, sqrt(cap / max(1, native.width * native.height)))
            let scale = budgetScale * ladderScale
            return CGSize(width: max(1, floor(native.width * scale)), height: max(1, floor(native.height * scale)))
        }
        /// Encodes the prepared frame into `pass`, after the limiter's probe
        /// while calm, and returns what it bound (nil if it could not encode).
        /// drawFrame passes the window's drawable; the render harness
        /// (Tests/Swift/Support) passes an offscreen texture and a simulated clock.
        @discardableResult
        func encodeFrame(_ pipeline: MTLRenderPipelineState, on gpu: VisualizerGPU.Context,
                         into command: MTLCommandBuffer, pass: MTLRenderPassDescriptor, size: CGSize,
                         sensitivity: Double, at now: Double) -> SceneInputs? {
            let uniforms = Self.uniforms(style: style, size: size, time: sceneTime, frame: frame,
                sensitivity: sensitivity,
                speed: 1, reduced: response.calm, vividness: shaderVividness, // The containing clock already applies Speed.
                punch: response.punch)
            // Star Trails takes the album colours into its own sky (StarTrailsSky), not this tint.
            let inputs = Self.sceneInputs(frame, style: style, uniforms: uniforms, wavefield: &wavefieldModes,
                at: now, response: response, palette: style == .starTrails ? nil : palette, albumWeight: albumWeight,
                starTrails: style == .starTrails ? starTrailsState(on: gpu.device, size: size, sensitivity: sensitivity, at: now) : nil)
            // File the level the limiter last showed, under the scene it
            // measured, for a surface that takes the scene over.
            rememberLimitedLevel(at: now)
            // Every frame's mean brightness may rise only so fast (G1): about
            // three flashes a second at most for everyone, and slower with
            // Reduce Motion or Dim Flashing Lights, which also remove beat
            // flashes. The GPU measures this frame first.
            var exposure: MTLBuffer?
            var cpuGain: Float?
            let limiter = gpu.exposureLimiter
            // A calm frame is never shown without its limiter: while the
            // kernel builds (once per GPU) the surface keeps what it shows
            // rather than drawing the scene at full brightness. If the kernel
            // can't be built at all, the CPU copy of the limiter holds the
            // calm cap rather than the surface staying black for good
            // (22 Nov #19) or going unlimited (review 2, #1). Other frames
            // never wait for it.
            switch VisualizerResponse.frame(calm: response.calm, limiterReady: limiter != nil,
                                            limiterFailed: gpu.limiterFailed) {
            case .wait:
                return nil
            case .limited:
                if let limiter, let probe = probe(on: gpu.device, at: now),
                   probe.encode(into: command, pipeline: pipeline, limiter: limiter, at: now,
                                maxRise: ExposureLimiter.maxRise(calm: response.calm),
                                // A surface already drawing keeps its brightness as the
                                // limiter takes over; a new everyday one starts as drawn
                                // (calm ones fade in from black).
                                adopting: !limiting && (hasDrawn || !response.calm),
                                bind: { Self.bind(inputs, to: $0) }) {
                    exposure = probe.state
                } else if response.calm {
                    return nil
                }
            case .limitedOnCPU:
                // Only if even the probe's small target can't be made is
                // the frame drawn unlimited (still calm), never black.
                if let cpu = cpuProbe(on: gpu.device, at: now) {
                    if !limiting, hasDrawn { cpu.adoptCurrentBrightness() }
                    cpuGain = cpu.gain(on: gpu.queue, pipeline: pipeline, at: now,
                                       bind: { Self.bind(inputs, to: $0) })
                }
            case .unlimited:
                // An everyday frame while (or if) the kernel isn't there.
                break
            }
            limiting = exposure != nil || cpuGain != nil
            limitedStyle = limiting ? style : nil
            guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
            encoder.setRenderPipelineState(pipeline)
            Self.bind(inputs, to: encoder)
            if let cpuGain {
                Self.bindExposure(gain: cpuGain, to: encoder)
            } else {
                Self.bindExposure(exposure, to: encoder)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            hasDrawn = true
            return inputs
        }
        /// Advances the shared Star Trails simulation to this frame (once per scene time,
        /// however many displays draw it) and packs it into the next ring buffer.
        private func starTrailsState(on device: MTLDevice, size: CGSize, sensitivity: Double,
                                     at now: Double) -> StarTrailsBinding? {
            guard let simulations = starTrailsSimulations else { return nil }
            let simulation = simulations.advance(sceneTime: sceneTime, clock: now, frame: frame,
                                                 response: response, sensitivity: sensitivity,
                                                 palette: VisualizerPreferences.shared.starTrailsColours == .album ? palette : nil,
                                                 albumWeight: albumWeight,
                                                 word: StarTrailsLyricWord.newest(
                                                    in: LyricsViewModel.shared.lines,
                                                    at: NowPlayingMonitor.shared.playbackTime() + Settings.shared.lyricOffset))
            if starTrailsBuffers.first?.device.registryID != device.registryID {
                starTrailsBuffers = (0..<3).compactMap {
                    _ in device.makeBuffer(length: StarTrailsLayout.byteCount, options: .storageModeShared)
                }
                starTrailsNext = 0
            }
            guard !starTrailsBuffers.isEmpty else { return nil }
            let buffer = starTrailsBuffers[starTrailsNext % starTrailsBuffers.count]
            starTrailsNext = (starTrailsNext + 1) % starTrailsBuffers.count
            let state = buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: StarTrailsLayout.float4Count)
            simulation.pack(aspect: size.width / max(1, size.height), into: state)
            return .buffer(buffer)
        }
        private func probe(on device: MTLDevice, at now: Double) -> ExposureProbe? {
            if let probe, probe.device.registryID == device.registryID { return probe }
            cpuProbe = nil
            probe = Self.makeProbe(on: device, for: memoryKey(for: style), in: .shared, at: now)
            return probe
        }
        private func cpuProbe(on device: MTLDevice, at now: Double) -> CPUExposureProbe? {
            if let cpuProbe, cpuProbe.device.registryID == device.registryID { return cpuProbe }
            probe = nil
            cpuProbe = CPUExposureProbe(device: device, shown: ExposureMemory.shared.shown(for: memoryKey(for: style), at: now) ?? 0)
            return cpuProbe
        }
        /// The level the limiter last showed (on the GPU or its CPU copy),
        /// filed under the scene it measured for a surface that takes it over.
        private func rememberLimitedLevel(at now: Double) {
            guard limiting, let limitedStyle, let level = probe?.shownLuminance ?? cpuProbe?.shownLuminance else { return }
            ExposureMemory.shared.record(level, for: memoryKey(for: limitedStyle), at: now)
        }
        private func memoryKey(for style: AudioVisualizerStyle) -> ExposureMemory.Key {
            .init(style: style, display: displayID, preview: preview)
        }
        /// A probe for a surface showing `key`'s scene: at the level the scene
        /// is shown at while it is on screen, otherwise fading in from black.
        static func makeProbe(on device: MTLDevice, for key: ExposureMemory.Key,
                              in memory: ExposureMemory, at now: Double) -> ExposureProbe? {
            ExposureProbe(device: device, shown: memory.shown(for: key, at: now) ?? 0)
        }
        static func remember(_ probe: ExposureProbe, as key: ExposureMemory.Key,
                             in memory: ExposureMemory, at now: Double) {
            memory.record(probe.shownLuminance, for: key, at: now)
        }

        /// Computes the scene's per-frame inputs, advancing the Wavefield
        /// modal bank exactly once.
        static func sceneInputs(_ frame: AudioSnapshot, style: AudioVisualizerStyle, uniforms: VizUniforms,
                                wavefield: inout WavefieldModes, at clock: Double, response: VisualizerResponse,
                                palette: AlbumWallpaperPalette?, albumWeight: Double = 1,
                                starTrails: StarTrailsBinding? = nil) -> SceneInputs {
            var uniforms = uniforms
            var field: WavefieldFrame?
            if style.isWavefield {
                let pace = Float(SceneSound.Fullness.pace(frame.fullness, calm: response.calm))
                let next = wavefield.frame(frame, at: clock, time: uniforms.time, sensitivity: uniforms.sensitivity,
                    reduced: response.calm, transient: response.transientScale,
                    motion: Float(response.motionScale) * pace, patternRate: response.patternRate * pace)
                next.apply(to: &uniforms)
                field = next
            }
            let colours = albumStops(palette, weight: albumWeight, strength: uniforms.p15)
            var state = starTrails
            if style == .starTrails, case .none = state {
                // A static frame: a fresh simulation run up to the frame's time.
                state = .bytes(StarTrailsSimulation.snapshot(frame: frame, time: Double(uniforms.time),
                    sensitivity: Double(uniforms.sensitivity), calm: response.calm,
                    aspect: Double(uniforms.resolution.x / max(1, uniforms.resolution.y)), palette: palette,
                    albumWeight: albumWeight))
            }
            return SceneInputs(uniforms: uniforms, field: field, bands: frame.bands, waveform: frame.waveform,
                               colours: colours, starTrails: state)
        }
        /// Buffer 4: the album's five stops, with the tint's strength in
        /// stop 0's w and the album weight in stop 1's w
        /// (VisualizerShaderTypes.h). No palette, or a weight of 0, binds the
        /// uncoloured stops, so the scene draws exactly its own colours.
        nonisolated static func albumStops(_ palette: AlbumWallpaperPalette?, weight: Double, strength: Float) -> [SIMD4<Float>] {
            let clamped = min(1, max(0, weight.isFinite ? weight : 1))
            guard let palette, clamped > 0 else { return [SIMD4<Float>](repeating: .zero, count: 5) }
            var stops: [SIMD4<Float>] = palette.stops.map { (stop: SIMD3<Float>) -> SIMD4<Float> in
                SIMD4<Float>(stop.x, stop.y, stop.z, strength)
            }
            if stops.count > 1 { stops[1].w = Float(clamped) }
            return stops
        }
        static func bind(_ inputs: SceneInputs, to encoder: MTLRenderCommandEncoder) {
            var uniforms = inputs.uniforms
            if let field = inputs.field {
                field.bindModes(to: encoder)
            } else {
                inputs.bands.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
                inputs.waveform.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2) }
            }
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VizUniforms>.stride, index: 0)
            inputs.colours.withUnsafeBytes { bytes in
                encoder.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 4)
            }
            switch inputs.starTrails {
            case .buffer(let buffer)?:
                encoder.setFragmentBuffer(buffer, offset: 0, index: StarTrailsLayout.bufferIndex)
            case .bytes(let state)?:
                state.withUnsafeBytes {
                    encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: StarTrailsLayout.bufferIndex)
                }
            case nil:
                break
            }
        }
        /// A gain worked out on the CPU (`CPUExposureProbe`).
        static func bindExposure(gain: Float, to encoder: MTLRenderCommandEncoder) {
            var gain = gain.isFinite ? min(1, max(0, gain)) : 1
            encoder.setFragmentBytes(&gain, length: MemoryLayout<Float>.stride, index: 5)
        }
        /// The limiter's gain buffer, or a unit gain when it is off.
        static func bindExposure(_ buffer: MTLBuffer?, to encoder: MTLRenderCommandEncoder) {
            if let buffer {
                encoder.setFragmentBuffer(buffer, offset: 0, index: 5)
            } else {
                var unity: Float = 1
                encoder.setFragmentBytes(&unity, length: MemoryLayout<Float>.stride, index: 5)
            }
        }
        /// One unlimited pass: the scene's inputs at full exposure.
        static func bind(_ frame: AudioSnapshot, to encoder: MTLRenderCommandEncoder,
                         style: AudioVisualizerStyle, uniforms: inout VizUniforms,
                         wavefield: inout WavefieldModes, at clock: Double, reduced: Bool, palette: AlbumWallpaperPalette? = nil,
                         albumWeight: Double = 1) {
            let inputs = sceneInputs(frame, style: style, uniforms: uniforms, wavefield: &wavefield, at: clock,
                response: VisualizerResponse(reduceMotion: reduced), palette: palette, albumWeight: albumWeight)
            uniforms = inputs.uniforms
            bind(inputs, to: encoder)
            bindExposure(nil, to: encoder)
        }
        /// `time` is the scene clock (Reduce Motion's slower rate is already
        /// applied by its timeline). `reduced` means calm: Reduce Motion or
        /// Dim Flashing Lights, which remove beat-driven transients.
        /// `presentationTime` is the displayed time on the capture clock that
        /// the sound types are evaluated at; nil uses the time `frame` was
        /// read at.
        static func uniforms(style: AudioVisualizerStyle, size: CGSize, time: Double, frame: AudioSnapshot,
                             sensitivity: Double, speed: Double, reduced: Bool, vividness: Double = 1,
                             punch: Double = 1, presentationTime: Double? = nil) -> VizUniforms {
            var u = VizUniforms()
            u.resolution = SIMD2(Float(size.width), Float(size.height))
            u.time = Float(time); u.dt = 1 / 30
            u.speed = Float(speed * (style == .tunnel ? 0.22 : 0.34))
            u.sensitivity = Float(min(3, max(0.3, sensitivity)))
            u.p15 = Float(min(1.8, max(0.4, vividness)))
            u.palette = 0
            u.bass = frame.bass; u.mid = frame.mid; u.treble = frame.treble; u.level = frame.level
            u.subBass = frame.components[0]; u.lowMid = frame.components[2]
            u.highMid = frame.components[4]; u.presence = frame.components[5]; u.air = frame.components[7]
            u.centroid = frame.centroid
            // Keep musical phrasing while removing camera jolts, flashing
            // stars and beat-wide exposure jumps from desktop defaults. Punch
            // scales what remains (1 is the shipped look); calm removes it.
            let response = VisualizerResponse(reduceMotion: reduced, punch: punch)
            let transient = response.transientScale
            u.beat = frame.beat * 0.20 * transient
            u.trebleBeat = frame.trebleBeat * 0.12 * transient
            u.flux = frame.flux * 0.14 * transient
            u.reduceMotion = reduced ? 1 : 0
            // Sound types, re-read from the onsets at the displayed time so
            // calm gets its own slow flares (`frame.sound` keeps the normal
            // shapes for CPU-side scene code). Kicks are the beat count.
            SoundTypeUniforms(frame.sound, at: presentationTime ?? frame.sound.presentationTime, response: response)
                .apply(to: &u)
            u.beatCount = u.kickOnsets
            if style.isWavefield {
                u.p0 = style == .wavefieldSphere ? 1 : 0
            } else if style == .tunnel {
                u.p0 = 0.38; u.p1 = 0.78; u.p2 = 0.50
                u.p3 = 0; u.p4 = 0.42; u.p5 = 0.72
            } else {
                u.p0 = 6
                u.p1 = 0.20
                u.p2 = 0 // A calm background for lyrics, without flashing stars.
            }
            if style == .starTrails {
                // The sky's eight parts of the sound, low at the left.
                u.p3 = frame.components[0]; u.p4 = frame.components[1]; u.p5 = frame.components[2]; u.p6 = frame.components[3]
                u.p7 = frame.components[4]; u.p8 = frame.components[5]; u.p9 = frame.components[6]; u.p10 = frame.components[7]
                u.p11 = frame.fullness
            }
            if style == .fosforaAurora {
                // Each of Fosfora's seven ribbons is its own register. The
                // broad bass (30–250 Hz) and mid (250 Hz–2 kHz) registers
                // contain their neighbours' ranges, so those ribbons moved
                // together; these two read 60–150 Hz and 400–1200 Hz instead.
                u.p3 = frame.components[1]
                u.p4 = frame.components[3]
            }
            return u
        }
    }
}

/// The twelve sound-type values a native scene receives at one displayed
/// time: the last fields of VizUniforms, in order.
struct SoundTypeUniforms: Equatable {
    var kick: Float = 0
    var snare: Float = 0
    var hat: Float = 0
    var bass: Float = 0
    var vocal: Float = 0
    var pad: Float = 0
    var kickOnsets: Float = 0
    var snareOnsets: Float = 0
    var hatOnsets: Float = 0
    var kickAge: Float = 60
    var snareAge: Float = 60
    var hatAge: Float = 60

    /// Counters wrap here, so a float holds every value exactly.
    static let counterWrap: UInt32 = 1 << 24
    /// An age longer than any scene cares about; also "no onset yet".
    static let maximumAge: Float = 60

    /// The transients are re-read from the onset rings at `time`, the way
    /// `response` asks. Punch scales them, clamped to 1. Calm (Reduce Motion
    /// or Dim Flashing Lights) reads slow shapes instead, at half strength at
    /// most: 0.5 × Punch up to Punch 1, so calm never flares harder than
    /// Punch alone would, and Punch Off stays off. The sustained classes are
    /// never scaled. Ages are real seconds.
    init(_ sound: SoundTypeFeatures, at time: Double, response: VisualizerResponse) {
        let shapes: SoundTypeShapes = response.calm ? .calm : .normal
        let gain = Self.transientGain(response)
        func flare(_ shape: SoundOnsetShape, _ ring: SoundOnsetRing) -> Float {
            min(1, max(0, shape.envelope(ring, at: time) * gain))
        }
        func unit(_ value: Float) -> Float { min(1, max(0, value)) }
        func count(_ onsets: UInt32) -> Float { Float(onsets % Self.counterWrap) }
        kick = flare(shapes.kick, sound.kickRing)
        snare = flare(shapes.snare, sound.snareRing)
        hat = flare(shapes.hat, sound.hatRing)
        bass = unit(sound.bass)
        vocal = unit(sound.vocal)
        pad = unit(sound.pad)
        kickOnsets = count(sound.kickOnsets)
        snareOnsets = count(sound.snareOnsets)
        hatOnsets = count(sound.hatOnsets)
        kickAge = Self.age(since: sound.kickTime, at: time)
        snareAge = Self.age(since: sound.snareTime, at: time)
        hatAge = Self.age(since: sound.hatTime, at: time)
    }

    /// What the transient envelopes are multiplied by (see `init`).
    static func transientGain(_ response: VisualizerResponse) -> Float {
        guard response.calm else { return response.transientScale }
        return 0.5 * Float(min(1, VisualizerPreferences.clampedPunch(response.punch)))
    }

    /// Real seconds from `onset` to `time`, 0...`maximumAge` (the maximum
    /// when there was no onset).
    static func age(since onset: Double, at time: Double) -> Float {
        guard onset.isFinite, time.isFinite else { return maximumAge }
        return Float(min(Double(maximumAge), max(0, time - onset)))
    }

    func apply(to u: inout VizUniforms) {
        u.soundKick = kick; u.soundSnare = snare; u.soundHat = hat
        u.soundBass = bass; u.soundVocal = vocal; u.soundPad = pad
        u.kickOnsets = kickOnsets; u.snareOnsets = snareOnsets; u.hatOnsets = hatOnsets
        u.kickAge = kickAge; u.snareAge = snareAge; u.hatAge = hatAge
    }
}
