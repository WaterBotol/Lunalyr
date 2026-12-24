import Metal
import simd

/// Everything one visualiser is drawn with on one GPU: the passes over each
/// other that make its picture, and for Sand the step that moves the grains.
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
        step = style == .sand ? try library.makeFunction(name: "wlSandStep").map(device.makeComputePipelineState(function:)) : nil
        if style == .sand, step == nil { throw Missing(name: "wlSandStep") }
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
        case .pulse: return [Pass(fragment: "wlPulseGround"), dots("wlPulseVertex", 17_000)]
        case .ripple: return [Pass(fragment: "wlRippleGround"), dots("wlRippleVertex", 250 * 170)]
        case .ridges: return [Pass(fragment: "wlRidgesGround"), Pass(vertex: "wlRidgesVertex", fragment: "wlRidgesFragment", count: 960, copies: 150, depth: true)]
        case .blocks: return [Pass(fragment: "wlBlocksGround"), Pass(vertex: "wlBlocksVertex", fragment: "wlBlocksFragment", count: 24, copies: 124 * 116, depth: true)]
        case .ferro: return [Pass(fragment: "wlFerroGround"), Pass(vertex: "wlFerroVertex", fragment: "wlFerroFragment", kind: .triangleStrip, count: 722, copies: 200, depth: true)]
        case .sand: return [Pass(fragment: "wlSandGround"), dots("wlSandShadow", SceneSand.grains), dots("wlSandVertex", SceneSand.grains)]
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

/// The grains of Sand on one surface, moved on the GPU.
@MainActor
final class SceneSand {
    static let grains = 60_000
    /// `Plate` in SceneShaders.metal.
    struct Plate {
        var figure: SIMD4<Float>
        var mix: Float, shake: Float, kick: Float, step: Float
        var wide: Float = 1
        var tick: UInt32
        var pad = SIMD2<Float>()
    }
    private(set) var buffer: MTLBuffer?
    private var tick: UInt32 = 0, last: Double?, owed = 0.0, kicked: Float = 60

    /// Moves the grains on to `time`. A new plate is shaken for a second and
    /// a half first, so it never opens on sand strewn at random.
    func advance(_ sound: SceneSound, at time: Double, with step: MTLComputePipelineState, on device: MTLDevice, command: MTLCommandBuffer) {
        var steps: Int
        if buffer?.device.registryID != device.registryID {
            guard let fresh = device.makeBuffer(length: Self.grains * 16, options: .storageModeShared) else { return }
            let grains = fresh.contents().assumingMemoryBound(to: SIMD4<Float>.self)
            var random = SystemRandomNumberGenerator()
            for i in 0..<Self.grains { grains[i] = SIMD4(.random(in: -1...1, using: &random), .random(in: -1...1, using: &random), 0, 0) }
            buffer = fresh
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
        let figures = sound.figures
        for k in 0..<steps {
            tick &+= 1
            var plate = Plate(figure: SIMD4(figures.from.x, figures.from.y, figures.to.x, figures.to.y), mix: figures.mix, shake: max(figures.shake, steps > 20 ? 1 : 0),
                              kick: k == 0 && new ? 0.8 * kick.y : 0, step: 1 / 60, tick: tick)
            encoder.setBytes(&plate, length: MemoryLayout<Plate>.stride, index: 1)
            encoder.dispatchThreadgroups(MTLSize(width: (Self.grains + 63) / 64, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        }
        encoder.endEncoding()
    }
    func release() { buffer = nil; last = nil }
}
