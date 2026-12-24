import Metal
import MetalKit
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
    /// The pictures it is lit from, for its fragments in this order.
    let pictures: [MTLTexture]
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
        let loader = MTKTextureLoader(device: device)
        pictures = try style.pictures.map { picture in
            guard let url = Bundle.main.url(forResource: picture.name, withExtension: picture.kind) else { throw Missing(name: picture.name) }
            return try loader.newTexture(URL: url, options: [.SRGB: false, .generateMipmaps: picture.softens, .origin: MTKTextureLoader.Origin.topLeft,
                                                              .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue])
        }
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
        case .pulse: return [Pass(fragment: "wlPulseGround"), dots("wlPulseVertex", 17_000)]
        case .ripple: return [Pass(fragment: "wlRippleGround"), dots("wlRippleVertex", 250 * 170)]
        case .ridges: return [Pass(fragment: "wlRidgesGround"), Pass(vertex: "wlRidgesVertex", fragment: "wlRidgesFragment", count: 960, copies: 150, depth: true)]
        case .blocks: return [Pass(fragment: "wlBlocksGround"), Pass(vertex: "wlBlocksVertex", fragment: "wlBlocksFragment", count: 24, copies: 124 * 116, depth: true)]
        case .ferro: return [Pass(fragment: "wlFerroGround"), Pass(vertex: "wlFerroVertex", fragment: "wlFerroFragment", kind: .triangleStrip, count: 722, copies: 200, depth: true),
                              Pass(vertex: "wlFerroDrops", fragment: "wlFerroFragment", kind: .triangleStrip, count: 42, copies: 12 * 24, depth: true)]
        case .jellyfish: return [Pass(fragment: "wlJellyGround"), Pass(vertex: "wlJellyArms", fragment: "wlJellyArmsFragment", kind: .triangleStrip, count: 96, copies: 7 * 14, blend: .over),
                                 Pass(vertex: "wlJellyVertex", fragment: "wlJellyFragment", kind: .triangleStrip, count: 114, copies: 7 * 20, blend: .over)]
        case .flock: return [Pass(fragment: "wlFlockGround"), Pass(vertex: "wlFlockVertex", fragment: "wlFlockFragment", count: 6, copies: SceneBodies.Kind.flock.count, blend: .over)]
        case .lightTrails: return [Pass(fragment: "wlLightTrails")]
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
    struct Picture { var name: String, kind: String, softens: Bool }
    /// Light Trails is lit from a photograph: how light each place is, and
    /// which window it belongs to, and the road with its traffic by itself (made by
    /// Tools/city-night.swift).
    var pictures: [Picture] {
        self == .lightTrails ? [Picture(name: "CityNight", kind: "jpg", softens: true), Picture(name: "CityWindows", kind: "png", softens: false),
                                 Picture(name: "CityRoad", kind: "jpg", softens: true)] : []
    }
    /// The scene whose pieces are where they are because of where they were.
    var bodies: SceneBodies.Kind? { self == .flock ? .flock : nil }
}

/// Flock's birds on one surface, moved on the GPU.
@MainActor
final class SceneBodies {
    enum Kind {
        case flock
        var step: String { "wlFlockStep" }
        var count: Int { 26_000 }
        /// Bytes each: `Bird` in SceneShaders.metal.
        var size: Int { 32 }
    }
    /// `Plate` in SceneShaders.metal.
    struct Plate {
        var step: Float
        /// 1 on the first of a frame's steps, which is when a hit lands.
        var first: Float
        var tick: UInt32
        var pad: Float = 0
    }
    private(set) var buffer: MTLBuffer?
    private var kind: Kind?, tick: UInt32 = 0, last: Double?, owed = 0.0

    /// Moves them on to `time`. New ones are given a second and a half
    /// first, so the scene never opens on a cloud that has yet to gather.
    func advance(heard: MTLBuffer, at time: Double, with program: SceneProgram, on device: MTLDevice, command: MTLCommandBuffer) {
        guard let step = program.step, let wanted = program.bodies else { return }
        var steps: Int
        if buffer?.device.registryID != device.registryID || kind != wanted {
            // (Zeroed: the step places a bird it has not seen before.)
            guard let fresh = device.makeBuffer(length: wanted.count * wanted.size, options: .storageModeShared) else { return }
            memset(fresh.contents(), 0, fresh.length)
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
        encoder.setComputePipelineState(step)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.setBuffer(heard, offset: 0, index: 3)
        for k in 0..<steps {
            // (Wrapped long before a Float would lose count of it.)
            tick = (tick &+ 1) % 4_194_304
            var plate = Plate(step: 1 / 60, first: k == 0 ? 1 : 0, tick: tick)
            encoder.setBytes(&plate, length: MemoryLayout<Plate>.stride, index: 1)
            encoder.dispatchThreadgroups(MTLSize(width: (wanted.count + 63) / 64, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        }
        encoder.endEncoding()
    }
    func release() { buffer = nil; kind = nil; last = nil }
}
