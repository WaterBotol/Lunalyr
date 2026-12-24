import Metal
import simd

/// Everything one visualiser is drawn with on one GPU: the passes over each
/// other that make its picture, and the step that moves its pieces, where
/// they have a life of their own (`SceneBodies`).
final class SceneProgram: @unchecked Sendable {
    /// One draw. `copies` of `count` vertices, each placed by `vertex` from
    /// its number and the sound.
    struct Pass {
        enum Blend { case none, over, light }
        var vertex = "wlSceneVertex"
        var fragment: String
        var kind = MTLPrimitiveType.triangle
        var count = 3
        var copies = 1
        var blend = Blend.none
        var depth = false
    }

    let states: [(pass: Pass, state: MTLRenderPipelineState)]
    let solid: MTLDepthStencilState?, flat: MTLDepthStencilState?
    let step: MTLComputePipelineState?
    let bodies: SceneBodies.Kind?
    /// Whether it is made of pieces: drawn at four samples a pixel, with
    /// depth. One pass over the whole screen needs neither.
    let isBuilt: Bool

    /// Compiles `style`; slow, so off the main thread but in tests.
    init(_ style: ShaderStyle, device: MTLDevice, library: MTLLibrary) throws {
        let passes = style.passes
        isBuilt = passes.count > 1
        let samples = isBuilt ? 4 : 1
        states = try passes.map { pass in
            guard let vertex = library.makeFunction(name: pass.vertex), let fragment = library.makeFunction(name: pass.fragment) else { throw Missing(name: pass.vertex + " / " + pass.fragment) }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.rasterSampleCount = samples
            if samples > 1 { descriptor.depthAttachmentPixelFormat = .depth32Float }
            let colour = descriptor.colorAttachments[0]!
            colour.pixelFormat = .bgra8Unorm
            if pass.blend != .none {
                colour.isBlendingEnabled = true
                colour.sourceRGBBlendFactor = .one
                colour.sourceAlphaBlendFactor = .one
                colour.destinationRGBBlendFactor = pass.blend == .over ? .oneMinusSourceAlpha : .oneMinusSourceColor
                colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return (pass, try device.makeRenderPipelineState(descriptor: descriptor))
        }
        let near = MTLDepthStencilDescriptor(), any = MTLDepthStencilDescriptor()
        near.depthCompareFunction = .less
        near.isDepthWriteEnabled = true
        any.depthCompareFunction = .always
        solid = isBuilt ? device.makeDepthStencilState(descriptor: near) : nil
        flat = isBuilt ? device.makeDepthStencilState(descriptor: any) : nil
        bodies = style.bodies
        step = try bodies.map { bodies in
            guard let function = library.makeFunction(name: bodies.step) else { throw Missing(name: bodies.step) }
            return try device.makeComputePipelineState(function: function)
        }
    }

    struct Missing: Error { var name: String }
}

extension ShaderStyle {
    /// (The numbers are the ones the vertex functions in SceneShaders.metal
    /// count by.)
    var passes: [SceneProgram.Pass] {
        typealias Pass = SceneProgram.Pass
        func dots(_ vertex: String, _ copies: Int) -> Pass { Pass(vertex: vertex, fragment: "wlDotFragment", kind: .point, count: 1, copies: copies, blend: .over) }
        switch self {
        case .nebula: return [Pass(fragment: "wlNebulaBackground")]
        case .waves: return [Pass(fragment: "wlWavesBackground")]
        case .wormhole: return [Pass(fragment: "wlWormholeBackground")]
        case .paper: return [Pass(fragment: "wlPaperGround")]
        case .pulse: return [Pass(fragment: "wlPulseGround"), dots("wlPulseVertex", 17_000 + 420 * 18)]
        case .ripple: return [Pass(fragment: "wlRippleGround"), dots("wlRippleVertex", 250 * 170)]
        case .ridges: return [Pass(fragment: "wlRidgesGround"), Pass(vertex: "wlRidgesVertex", fragment: "wlRidgesFragment", count: 960, copies: 150, depth: true)]
        case .blocks: return [Pass(fragment: "wlBlocksGround"), Pass(vertex: "wlBlocksVertex", fragment: "wlBlocksFragment", count: 24, copies: 124 * 116, depth: true)]
        case .ferro: return [Pass(fragment: "wlFerroGround"), Pass(vertex: "wlFerroVertex", fragment: "wlFerroFragment", kind: .triangleStrip, count: 722, copies: 200, depth: true),
                              Pass(vertex: "wlFerroDrops", fragment: "wlFerroFragment", kind: .triangleStrip, count: 42, copies: 12 * 24, depth: true)]
        case .sand: return [Pass(fragment: "wlSandGround"), dots("wlSandShadow", SceneBodies.Kind.sand.count), dots("wlSandVertex", SceneBodies.Kind.sand.count)]
        case .fireworks: return [Pass(fragment: "wlFireworksGround"), Pass(vertex: "wlFireworksVertex", fragment: "wlFireworksFragment", count: 6, copies: 2 * (8 * 130 + 8 * 150 + 8 * 26 + 260 + 80 * 26), blend: .light)]
        case .city: return [Pass(fragment: "wlCityGround"), Pass(vertex: "wlCityStreet", fragment: "wlCityStreetFragment", count: 6, depth: true), Pass(vertex: "wlCityVertex", fragment: "wlCityFragment", count: 24, copies: 26 * 44, depth: true)]
        case .jellyfish: return [Pass(fragment: "wlJellyGround"), dots("wlJellyMotes", 900), Pass(vertex: "wlJellyArms", fragment: "wlJellyArmsFragment", kind: .triangleStrip, count: 96, copies: 7 * 14, blend: .over),
                                 Pass(vertex: "wlJellyVertex", fragment: "wlJellyFragment", kind: .triangleStrip, count: 114, copies: 7 * 20, blend: .over)]
        case .marbles: return [Pass(fragment: "wlMarblesGround"), Pass(vertex: "wlDrumVertex", fragment: "wlDrumFragment", kind: .triangleStrip, count: 194, copies: 50, depth: true),
                               Pass(vertex: "wlMarbleShadow", fragment: "wlSoftFragment", kind: .point, count: 1, copies: SceneTray.all, blend: .over), Pass(vertex: "wlMarblesVertex", fragment: "wlMarblesFragment", kind: .point, count: 1, copies: SceneTray.all, blend: .over)]
        case .flock: return [Pass(fragment: "wlFlockGround"), Pass(vertex: "wlFlockVertex", fragment: "wlFlockFragment", count: 6, copies: SceneBodies.Kind.flock.count, blend: .over)]
        case .lightTrails: return [Pass(fragment: "wlLightTrailsGround"), Pass(vertex: "wlLightTrailsVertex", fragment: "wlLightTrailsFragment", kind: .triangleStrip, count: 240, copies: 88, blend: .light)]
        }
    }
}

/// The textures a built scene is drawn into before its samples are averaged.
/// On Apple silicon they never leave the GPU's own tile memory.
@MainActor
final class SceneTargets {
    private var colour: MTLTexture?, depth: MTLTexture?

    func textures(width: Int, height: Int, on device: MTLDevice) -> (colour: MTLTexture, depth: MTLTexture)? {
        if let colour, let depth, colour.width == width, colour.height == height, colour.device.registryID == device.registryID { return (colour, depth) }
        func make(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = 4
            descriptor.usage = .renderTarget
            descriptor.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
            return device.makeTexture(descriptor: descriptor)
        }
        colour = make(.bgra8Unorm)
        depth = make(.depth32Float)
        guard let colour, let depth else { return nil }
        return (colour, depth)
    }
    func release() { colour = nil; depth = nil }
}

/// The sound as one surface hands it to the GPU: a buffer for each frame in
/// flight and one more, so none is written while it is being read.
@MainActor
final class SceneSoundBuffers {
    private var buffers: [MTLBuffer] = [], next = 0

    func write(_ sound: SceneSound, on device: MTLDevice) -> MTLBuffer? {
        if buffers.first?.device.registryID != device.registryID {
            buffers = (0..<3).compactMap { _ in device.makeBuffer(length: SceneSound.floats * MemoryLayout<Float>.stride, options: .storageModeShared) }
        }
        guard buffers.count == 3 else { return nil }
        next = (next + 1) % 3
        sound.write(to: buffers[next].contents().assumingMemoryBound(to: Float.self))
        return buffers[next]
    }
}

extension ShaderStyle {
    /// The scenes whose pieces are where they are because of where they were.
    var bodies: SceneBodies.Kind? {
        switch self {
        case .sand: return .sand
        case .marbles: return .marbles
        case .flock: return .flock
        default: return nil
        }
    }
}

/// Sand's grains, Marbles' marbles or Flock's birds on one surface, moved on
/// the GPU.
@MainActor
final class SceneBodies {
    enum Kind {
        case sand, marbles, flock
        var step: String { self == .sand ? "wlSandStep" : self == .marbles ? "wlMarbleStep" : "wlFlockStep" }
        var count: Int { self == .sand ? 60_000 : self == .marbles ? SceneTray.all : 26_000 }
        /// Bytes each: `Grain`, `Marble` and `Bird` in SceneShaders.metal.
        var size: Int { self == .sand ? 16 : 32 }

        /// How they start: grains and birds anywhere, marbles in their places.
        func strew(_ bytes: UnsafeMutableRawPointer) {
            let all = bytes.assumingMemoryBound(to: SIMD4<Float>.self)
            switch self {
            case .sand:
                var random = SystemRandomNumberGenerator()
                for i in 0..<count { all[i] = SIMD4(.random(in: -1...1, using: &random), .random(in: -1...1, using: &random), 0, 0) }
            case .marbles:
                for (i, home) in SceneTray.homes.enumerated() { all[i * 2] = .zero; all[i * 2 + 1] = home }
            case .flock:
                for i in 0..<count * 2 { all[i] = .zero }
            }
        }
    }
    /// `Plate` in SceneShaders.metal.
    struct Plate {
        var figure: SIMD4<Float>
        var mix: Float, shake: Float, kick: Float, step: Float
        /// 1 on the first of a frame's steps, which is when a hit lands.
        var first: Float
        var tick: UInt32
        var pad = SIMD2<Float>()
    }
    private(set) var buffer: MTLBuffer?
    private var kind: Kind?, tick: UInt32 = 0, last: Double?, owed = 0.0, kicked: Float = 60

    /// Moves them on to `time`. New ones are given a second and a half
    /// first, so the scene never opens on sand strewn at random.
    func advance(_ sound: SceneSound, heard: MTLBuffer, at time: Double, with program: SceneProgram, on device: MTLDevice, command: MTLCommandBuffer) {
        guard let step = program.step, let wanted = program.bodies else { return }
        var steps: Int
        if buffer?.device.registryID != device.registryID || kind != wanted {
            guard let fresh = device.makeBuffer(length: wanted.count * wanted.size, options: .storageModeShared) else { return }
            wanted.strew(fresh.contents())
            buffer = fresh
            kind = wanted
            steps = 90
        } else {
            owed = min(4, owed + max(0, time - (last ?? time)) * 60)
            steps = Int(owed)
            owed -= Double(steps)
        }
        last = time
        guard steps > 0, let buffer, let encoder = command.makeComputeCommandEncoder() else { return }
        let kick = sound.newest.first { $0.z == 0 } ?? SIMD4(60, 0, 0, 0), new = kick.x < kicked && kick.x < 0.1
        kicked = kick.x
        encoder.setComputePipelineState(step)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.setBuffer(heard, offset: 0, index: 3)
        let figures = sound.figures
        for k in 0..<steps {
            // (Wrapped long before a Float would lose count of it.)
            tick = (tick &+ 1) % 4_194_304
            var plate = Plate(figure: SIMD4(figures.from.x, figures.from.y, figures.to.x, figures.to.y), mix: figures.mix, shake: max(figures.shake, steps > 20 ? 1 : 0),
                              kick: k == 0 && new ? 0.8 * kick.y : 0, step: 1 / 60, first: k == 0 ? 1 : 0, tick: tick)
            encoder.setBytes(&plate, length: MemoryLayout<Plate>.stride, index: 1)
            encoder.dispatchThreadgroups(MTLSize(width: (wanted.count + 63) / 64, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        }
        encoder.endEncoding()
    }
    func release() { buffer = nil; kind = nil; last = nil }
}
