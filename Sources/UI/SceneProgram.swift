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
    /// `packs`: see `packed`; false only to compare with.
    init(_ style: ShaderStyle, device: MTLDevice, library: MTLLibrary, packs: Bool = true) throws {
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
        let loaded: [MTLTexture] = try style.pictures.map { picture in
            guard let url = Bundle.main.url(forResource: picture.name, withExtension: picture.kind) else { throw Missing(name: picture.name) }
            return try loader.newTexture(URL: url, options: [.SRGB: false, .generateMipmaps: picture.softens, .origin: MTKTextureLoader.Origin.topLeft,
                                                              .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue])
        }
        pictures = !packs ? loaded : Self.packed(loaded, which: style.pictures.map(\.softens), on: device)
        bodies = style.bodies
        step = try bodies.map { bodies in
            guard let function = library.makeFunction(name: bodies.step) else { throw Missing(name: bodies.step) }
            return try device.makeComputePipelineState(function: function)
        }
    }

    struct Missing: Error { var name: String }

    /// The same pictures in about half the memory, on the graphics chips that can keep them so: a scene of eight large ones
    /// held 120 MB. Only those that are softened anyway. One that numbers what is where on it (`softens` false) has to stay
    /// exact. Whatever goes wrong, the picture as it was loaded is used.
    static func packed(_ pictures: [MTLTexture], which soft: [Bool], on device: MTLDevice) -> [MTLTexture] {
        guard device.supportsFamily(.apple8), soft.contains(true), let command = device.makeCommandQueue()?.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder() else { return pictures }
        let all = zip(pictures, soft).map { picture, soft -> MTLTexture in
            guard soft, picture.width * picture.height > 250_000 else { return picture }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: picture.pixelFormat, width: picture.width, height: picture.height, mipmapped: picture.mipmapLevelCount > 1)
            descriptor.mipmapLevelCount = picture.mipmapLevelCount
            descriptor.usage = .shaderRead; descriptor.storageMode = .private; descriptor.compressionType = .lossy
            guard let packed = device.makeTexture(descriptor: descriptor) else { return picture }
            // (Size by size: copied whole, in one call, parts of it came out wrong on an M5, in every launch and not in the same
            // scenes: pink blocks over the crossing, no large lantern. `testPackedPicturesAreThePictures`.)
            for level in 0..<picture.mipmapLevelCount {
                let size = MTLSize(width: max(1, picture.width >> level), height: max(1, picture.height >> level), depth: 1)
                blit.copy(from: picture, sourceSlice: 0, sourceLevel: level, sourceOrigin: MTLOrigin(), sourceSize: size, to: packed, destinationSlice: 0, destinationLevel: level, destinationOrigin: MTLOrigin())
            }
            return packed
        }
        blit.endEncoding(); command.commit(); command.waitUntilCompleted()
        return command.status == .completed ? all : pictures
    }
}

extension ShaderStyle {
    /// (The numbers are the ones the vertex functions in SceneShaders.metal
    /// count by.)
    var passes: [SceneProgram.Pass] {
        typealias Pass = SceneProgram.Pass
        func dots(_ vertex: String, _ copies: Int, _ fragment: String = "wlDotFragment") -> Pass { Pass(vertex: vertex, fragment: fragment, kind: .point, count: 1, copies: copies, blend: .over) }
        switch self {
        case .pinScreen: return [Pass(fragment: "wlPinsBackground"), Pass(vertex: "wlPinsFrame", fragment: "wlPinsFrameFragment", count: 54, copies: 4, depth: true), Pass(vertex: "wlPinsVertex", fragment: "wlPinsFragment", kind: .triangleStrip, count: 7, copies: 256 * 230, depth: true)]
        case .soapBubble: return [Pass(fragment: "wlBubblesBackground"), Pass(vertex: "wlBubbleDust", fragment: "wlBubbleDustFragment", count: 6, copies: 420, blend: .over), Pass(vertex: "wlBubbleVertex", fragment: "wlBubbleFragment", count: 6, copies: 14, blend: .over), Pass(vertex: "wlBubbleDrops", fragment: "wlBubbleDropsFragment", count: 6, copies: 8 * 12, blend: .over)]
        case .speakers: return [Pass(vertex: "wlSpeakersVertex", fragment: "wlSpeakersBackground"), dots("wlSpeakersDust", 360 + 90, "wlMoteFragment")]
        case .balloonNight: return [Pass(fragment: "wlBalloonsBackground"), Pass(vertex: "wlBalloonVertex", fragment: "wlBalloonFragment", count: 6, copies: 7, blend: .over), Pass(vertex: "wlBalloonMist", fragment: "wlBalloonMistFragment", count: 6, blend: .over)]
        case .valves: return [Pass(vertex: "wlValvesVertex", fragment: "wlValvesBackground"), dots("wlValvesDust", 120, "wlMoteFragment")]
        case .lanterns: return [Pass(vertex: "wlLanternAir", fragment: "wlLanternRiver"), Pass(vertex: "wlLanternVertex", fragment: "wlLanternFragment", count: 6, copies: 76, blend: .over)]
        case .tape: return [Pass(vertex: "wlTapeVertex", fragment: "wlTapeBackground"), dots("wlTapeDust", 70, "wlMoteFragment")]
        case .piano: return [Pass(vertex: "wlPianoVertex", fragment: "wlPianoBackground")]
        case .ferrisWheel: return [Pass(fragment: "wlFerrisBackground"), Pass(vertex: "wlFerrisHaze", fragment: "wlFerrisHazeFragment", count: 6, blend: .over), Pass(vertex: "wlFerrisCarousel", fragment: "wlFerrisCarouselFragment", count: 6, copies: 2, blend: .over), Pass(vertex: "wlFerrisSteelUnder", fragment: "wlFerrisSteelFragment", count: 6, copies: 1104, blend: .over), Pass(vertex: "wlFerrisCabinUnder", fragment: "wlFerrisCabinFragment", count: 6, copies: 24, blend: .over), Pass(vertex: "wlFerrisStreak", fragment: "wlFerrisStreakFragment", count: 6, copies: 420, blend: .over), Pass(vertex: "wlFerrisBulbUnder", fragment: "wlFerrisBulbFragment", count: 6, copies: 1936, blend: .over), Pass(vertex: "wlFerrisSteelBack", fragment: "wlFerrisSteelFragment", count: 6, copies: 552, blend: .over), Pass(vertex: "wlFerrisBulbBack", fragment: "wlFerrisBulbFragment", count: 6, copies: 908, blend: .over), Pass(vertex: "wlFerrisCabin", fragment: "wlFerrisCabinFragment", count: 6, copies: 24, blend: .over), Pass(vertex: "wlFerrisSteelFront", fragment: "wlFerrisSteelFragment", count: 6, copies: 552, blend: .over), Pass(vertex: "wlFerrisBulbFront", fragment: "wlFerrisBulbFragment", count: 6, copies: 1028, blend: .over), Pass(vertex: "wlFerrisRain", fragment: "wlFerrisRainFragment", count: 6, copies: 420, blend: .over)]
        case .thunderstorm: return [Pass(vertex: "wlStormVertex", fragment: "wlStormBackground"), Pass(vertex: "wlStormTree", fragment: "wlStormTreeFragment", kind: .triangleStrip, count: 40754, blend: .over), Pass(vertex: "wlStormFront", fragment: "wlStormFrontFragment", count: 6, copies: 288, blend: .over), Pass(vertex: "wlStormRain", fragment: "wlStormRainFragment", count: 6, copies: 420, blend: .over)]
        case .campfire: return [Pass(fragment: "wlCampfireBackground"), Pass(vertex: "wlCampfireMist", fragment: "wlCampfireMistFragment", count: 6, blend: .over), Pass(vertex: "wlCampfireSmoke", fragment: "wlCampfireSmokeFragment", count: 6, blend: .over), Pass(vertex: "wlCampfireFlame", fragment: "wlCampfireFlameFragment", count: 6, copies: 11, blend: .over), Pass(vertex: "wlCampfireSpark", fragment: "wlCampfireSparkFragment", count: 6, copies: 186, blend: .over), Pass(vertex: "wlCampfireFly", fragment: "wlCampfireFlyFragment", count: 6, copies: 34, blend: .over), Pass(vertex: "wlCampfireFront", fragment: "wlCampfireFrontFragment", count: 6, blend: .over)]
        case .phoneBox: return [Pass(vertex: "wlPhoneVertex", fragment: "wlPhoneBackground")]
        case .musicBox: return [Pass(vertex: "wlMusicVertex", fragment: "wlMusicGround"), Pass(vertex: "wlMusicPin", fragment: "wlMusicPinFragment", count: 6, copies: 12000, blend: .over), Pass(vertex: "wlMusicVertex", fragment: "wlMusicComb", blend: .over)]
        case .projector: return [Pass(vertex: "wlProjectorVertex", fragment: "wlProjectorBackground"), Pass(vertex: "wlProjectorDust", fragment: "wlProjectorDustFragment", kind: .point, count: 1, copies: 1700, blend: .over)]
        case .nebula: return [Pass(fragment: "wlNebulaBackground")]
        case .waves: return [Pass(fragment: "wlWavesBackground")]
        case .wormhole: return [Pass(fragment: "wlWormholeBackground")]
        case .paper: return [Pass(fragment: "wlPaperGround")]
        case .flutedGlass: return [Pass(fragment: "wlFlutedGlassBackground")]
        case .metalWall: return [Pass(fragment: "wlMetalWallBackground")]
        case .satin: return [Pass(fragment: "wlSatinBackground")]
        case .pulse: return [Pass(fragment: "wlPulseGround"), dots("wlPulseVertex", 17_000)]
        case .ripple: return [Pass(fragment: "wlRippleGround"), dots("wlRippleVertex", 250 * 170)]
        case .ridges: return [Pass(fragment: "wlRidgesGround"), Pass(vertex: "wlRidgesVertex", fragment: "wlRidgesFragment", kind: .triangleStrip, count: 562, copies: 258, depth: true)]
        case .blocks: return [Pass(fragment: "wlBlocks2Ground"), Pass(vertex: "wlBlocks2Vertex", fragment: "wlBlocks2Fragment", count: 18, copies: 74 * 62, depth: true)]
        case .ferro: return [Pass(vertex: "wlFerro2Pool", fragment: "wlFerro2Ground"), Pass(vertex: "wlFerro2Under", fragment: "wlFerro2Fragment", kind: .triangleStrip, count: 422, copies: 100, blend: .over, depth: true), Pass(vertex: "wlFerro2Vertex", fragment: "wlFerro2Fragment", kind: .triangleStrip, count: 562, copies: 140, blend: .over, depth: true), Pass(vertex: "wlFerro2Drops", fragment: "wlFerro2Fragment", kind: .triangleStrip, count: 42, copies: 12 * 18, blend: .over, depth: true)]
        case .jellyfish: return [Pass(fragment: "wlJellyGround"), Pass(vertex: "wlJellyPlankton", fragment: "wlJellyPlanktonFragment", kind: .point, count: 1, copies: 1100, blend: .over), Pass(vertex: "wlJellyVertex", fragment: "wlJellyFragment", kind: .triangleStrip, count: 114, copies: 17 * 20, blend: .over),
                                 Pass(vertex: "wlJellyArms", fragment: "wlJellyArmsFragment", kind: .triangleStrip, count: 96, copies: 14 * 7 + 2 * 32 + 53, blend: .over)]
        case .flock: return [Pass(vertex: "wlFlockLakeVertex", fragment: "wlFlockGround"), Pass(vertex: "wlFlockMirrorVertex", fragment: "wlFlockMirrorFragment", count: 6, copies: SceneBodies.Kind.flock.count / 3, blend: .over),
                              Pass(vertex: "wlFlockVertex", fragment: "wlFlockFragment", count: 6, copies: SceneBodies.Kind.flock.count, blend: .over), Pass(vertex: "wlFlockReedsVertex", fragment: "wlFlockReeds", count: 6, blend: .over)]
        case .wetWindow: return [Pass(fragment: "wlWetGround"), Pass(vertex: "wlWetTrack", fragment: "wlWetTrackFragment", kind: .triangleStrip, count: 82, copies: SceneBodies.Kind.wetWindow.count, blend: .over),
                                 Pass(vertex: "wlWetDrop", fragment: "wlWetDropFragment", count: 6, copies: SceneBodies.Kind.wetWindow.count, blend: .over)]
        case .northernLights: return [Pass(fragment: "wlNorthernLights2Background"), Pass(vertex: "wlNorthStar", fragment: "wlNorthStarFragment", kind: .point, count: 1, copies: 2700, blend: .light), Pass(vertex: "wlNorth2Curtain", fragment: "wlNorth2CurtainFragment", kind: .triangleStrip, count: 2 * 560, copies: 10, blend: .light), Pass(vertex: "wlNorth2Land", fragment: "wlNorth2LandFragment", count: 6, blend: .over)]
        case .mistyLake: return [Pass(fragment: "wlMistyLake2Background")]
        case .moonlitSea: return [Pass(fragment: "wlMoonlitSeaBackground")]
        case .promenade: return [Pass(fragment: "wlPromenade2Background")]
        case .wetCrossing: return [Pass(vertex: "wlWetCrossing2Vertex", fragment: "wlWetCrossing2Background")]
        case .lightTrails: return [Pass(vertex: "wlCityVertex", fragment: "wlLightTrails")]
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
    /// Light Trails is lit from a photograph: the light and the colour of each
    /// place, which window it belongs to, the road with its traffic by itself, and the
    /// walls between the windows (made by Tools/city-night.swift). Flock flies over one: its evening sky, and what
    /// stands before it, trees and reeds (Tools/lake-evening.swift). Wet Window looks through one (Tools/wet-window.swift).
    var pictures: [Picture] {
        switch self {
        case .lightTrails: return [Picture(name: "CityNight", kind: "jpg", softens: true), Picture(name: "CityWindows", kind: "png", softens: false),
                                   Picture(name: "CityRoad", kind: "jpg", softens: true), Picture(name: "CityWalls", kind: "jpg", softens: true)]
        case .wetWindow: return [Picture(name: "RainGlass", kind: "jpg", softens: true), Picture(name: "RainBehind", kind: "jpg", softens: true), Picture(name: "RainLamps", kind: "png", softens: false)]
        case .northernLights: return [Picture(name: "NorthSky", kind: "jpg", softens: true), Picture(name: "NorthGround", kind: "jpg", softens: true), Picture(name: "NorthShape", kind: "jpg", softens: true), Picture(name: "NorthLight", kind: "png", softens: true)]
        case .mistyLake: return [Picture(name: "MistHill", kind: "jpg", softens: true), Picture(name: "MistDepth", kind: "jpg", softens: true), Picture(name: "MistLamps", kind: "png", softens: true), Picture(name: "MistOwners", kind: "png", softens: false), Picture(name: "MistCloud", kind: "jpg", softens: true), Picture(name: "MistRipple", kind: "jpg", softens: true), Picture(name: "MistRows", kind: "png", softens: true)]
        case .moonlitSea: return [Picture(name: "SeaSurface", kind: "jpg", softens: true), Picture(name: "SeaTone", kind: "png", softens: false), Picture(name: "SeaSky", kind: "jpg", softens: true)]
        case .promenade: return [Picture(name: "PromenadeDark", kind: "jpg", softens: true), Picture(name: "PromenadeLight", kind: "jpg", softens: true), Picture(name: "PromenadeLamps", kind: "png", softens: false)]
        case .wetCrossing: return [Picture(name: "Crossing", kind: "jpg", softens: true), Picture(name: "CrossingLamps", kind: "png", softens: false), Picture(name: "CrossingCar", kind: "png", softens: true)]
        case .flock: return [Picture(name: "LakeSky", kind: "jpg", softens: true), Picture(name: "LakeShapes", kind: "jpg", softens: true)]
        case .soapBubble: return [Picture(name: "BubbleRoom", kind: "jpg", softens: true), Picture(name: "BubbleCorner", kind: "jpg", softens: true)]
        case .speakers: return [Picture(name: "SpeakersLamps0", kind: "jpg", softens: true), Picture(name: "SpeakersLamps1", kind: "jpg", softens: true), Picture(name: "SpeakersLamps2", kind: "jpg", softens: true), Picture(name: "SpeakersLamps3", kind: "jpg", softens: true), Picture(name: "SpeakersParts", kind: "png", softens: false)]
        case .balloonNight: return [Picture(name: "BalloonsValley", kind: "jpg", softens: true), Picture(name: "BalloonsLight", kind: "jpg", softens: true), Picture(name: "BalloonsPanels", kind: "png", softens: true), Picture(name: "BalloonsCover", kind: "png", softens: true), Picture(name: "BalloonsPlace", kind: "png", softens: true)]
        case .valves: return [Picture(name: "ValvesLamps0", kind: "jpg", softens: true), Picture(name: "ValvesLamps1", kind: "jpg", softens: true), Picture(name: "ValvesLamps2", kind: "jpg", softens: true), Picture(name: "ValvesLamps3", kind: "jpg", softens: true)]
        case .lanterns: return [Picture(name: "LanternA", kind: "jpg", softens: true), Picture(name: "LanternB", kind: "jpg", softens: true), Picture(name: "LanternUnder", kind: "jpg", softens: true), Picture(name: "LanternsA", kind: "jpg", softens: true), Picture(name: "LanternsB", kind: "jpg", softens: true), Picture(name: "LanternsUnder", kind: "jpg", softens: true), Picture(name: "LanternBank", kind: "jpg", softens: true), Picture(name: "LanternWater", kind: "jpg", softens: true), Picture(name: "LanternMist", kind: "jpg", softens: true)]
        case .tape: return [Picture(name: "TapeLamps0", kind: "jpg", softens: true), Picture(name: "TapeLamps1", kind: "jpg", softens: true), Picture(name: "TapeLamps2", kind: "jpg", softens: true), Picture(name: "TapeLamps3", kind: "jpg", softens: true), Picture(name: "TapeTape", kind: "png", softens: true)]
        case .piano: return [Picture(name: "Piano0", kind: "jpg", softens: true), Picture(name: "Piano1", kind: "jpg", softens: true), Picture(name: "Piano2", kind: "jpg", softens: true), Picture(name: "Piano3", kind: "jpg", softens: true), Picture(name: "PianoAbove", kind: "jpg", softens: true), Picture(name: "PianoColours", kind: "jpg", softens: true), Picture(name: "PianoMap", kind: "png", softens: false)]
        case .ferrisWheel: return [Picture(name: "FerrisFair", kind: "jpg", softens: true), Picture(name: "FerrisGround", kind: "png", softens: true), Picture(name: "FerrisCabin", kind: "png", softens: true), Picture(name: "FerrisCabinmask", kind: "png", softens: true), Picture(name: "FerrisLife", kind: "jpg", softens: true), Picture(name: "FerrisCarousel", kind: "png", softens: true), Picture(name: "FerrisMore", kind: "jpg", softens: true)]
        case .thunderstorm: return [Picture(name: "StormLamps0", kind: "jpg", softens: true), Picture(name: "StormLamps1", kind: "jpg", softens: true), Picture(name: "StormLamps2", kind: "jpg", softens: true), Picture(name: "StormLamps3", kind: "jpg", softens: true), Picture(name: "StormTree", kind: "png", softens: false), Picture(name: "StormField", kind: "jpg", softens: true), Picture(name: "StormFront", kind: "jpg", softens: true)]
        case .campfire: return [Picture(name: "CampfireFire", kind: "jpg", softens: true), Picture(name: "CampfireRest", kind: "jpg", softens: true), Picture(name: "CampfireFlame", kind: "jpg", softens: false), Picture(name: "CampfireLife", kind: "jpg", softens: true), Picture(name: "CampfireFront", kind: "png", softens: true)]
        case .phoneBox: return [Picture(name: "BoxLamps", kind: "jpg", softens: true), Picture(name: "BoxFog", kind: "jpg", softens: true), Picture(name: "BoxColours", kind: "jpg", softens: true), Picture(name: "BoxReceiver", kind: "jpg", softens: true), Picture(name: "BoxAir", kind: "jpg", softens: true)]
        case .musicBox: return [Picture(name: "MusicComb", kind: "jpg", softens: true), Picture(name: "MusicWorks", kind: "jpg", softens: true), Picture(name: "MusicMore", kind: "jpg", softens: true), Picture(name: "MusicCombTone", kind: "jpg", softens: true), Picture(name: "MusicTone", kind: "jpg", softens: true)]
        case .projector: return [Picture(name: "ProjectorLamps0", kind: "jpg", softens: true), Picture(name: "ProjectorLamps1", kind: "jpg", softens: true), Picture(name: "ProjectorLamps2", kind: "jpg", softens: true)]
        default: return []
        }
    }
    /// The scene whose pieces are where they are because of where they were.
    var bodies: SceneBodies.Kind? { self == .flock ? .flock : self == .wetWindow ? .wetWindow : self == .pinScreen ? .pins : self == .soapBubble ? .bubbles : nil }
}

/// Flock's birds, or Wet Window's running drops, on one surface, moved on the GPU.
@MainActor
final class SceneBodies {
    enum Kind {
        case flock, wetWindow, pins, bubbles
        var step: String { switch self { case .flock: return "wlFlockStep"; case .wetWindow: return "wlWetStep"; case .pins: return "wlPinsStep"; case .bubbles: return "wlBubbleStep" } }
        var count: Int { switch self { case .flock: return 38_000; case .wetWindow: return 48; case .pins: return 256 * 230; case .bubbles: return 13 } }
        /// Bytes each: `Bird`, `Run`, `Pin` and `Suds` in SceneShaders.metal.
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
