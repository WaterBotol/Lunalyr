import Metal
import XCTest
@testable import VersoCustom

/// Anim #16: the visualisers' album colours fade with the wallpaper's palette
/// (an album weight 0...1) instead of switching off in one frame.
final class AlbumWeightTests: XCTestCase {
    private static let cover = AlbumWallpaperPalette(grid: (0..<9).map { index -> SIMD3<Double> in
        SIMD3(Double(index) / 9, 0.8, 0.85)
    })

    func testStopsCarryTheWeightAndDropToUncolouredAtZero() {
        typealias C = AudioVisualizerView.Coordinator
        let none = C.albumStops(nil, weight: 1, strength: 1.2)
        XCTAssertEqual(none.count, 5)
        XCTAssertTrue(none.allSatisfy { $0 == .zero }, "No artwork binds the uncoloured stops")
        XCTAssertEqual(C.albumStops(Self.cover, weight: 0, strength: 1.2), none, "Weight 0 draws the scene's own colours")
        let half = C.albumStops(Self.cover, weight: 0.4, strength: 1.2)
        XCTAssertEqual(half[0].w, 1.2, "Stop 0 keeps the tint's strength")
        XCTAssertEqual(half[1].w, 0.4, accuracy: 1e-6, "Stop 1 carries the album weight")
        XCTAssertEqual(SIMD3(half[2].x, half[2].y, half[2].z), Self.cover.stops[2])
        XCTAssertEqual(C.albumStops(Self.cover, weight: 7, strength: 1)[1].w, 1, "The weight is clamped")
    }

    /// Weight 0 is the scene's own frame and weight 1 the album frame as it
    /// was drawn before there was a weight, byte for byte; a weight between
    /// lands between them.
    @MainActor
    func testEveryNativeSceneBlendsBetweenItsOwnColoursAndTheAlbums() throws {
        let device = try GPUTestSupport.device()
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let library = try device.makeDefaultLibrary(bundle: .main)
        let width = 96, height = 54
        var sound = AudioSnapshot()
        sound.bands = (0..<64).map { Float(0.4 + 0.35 * sin(Double($0) * 0.3)) }
        sound.components = [Float](repeating: 0.6, count: 8)
        sound.bass = 0.7; sound.mid = 0.5; sound.level = 0.7
        for style in AudioVisualizerStyle.allCases where style.fragment != nil {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "fullscreenVertex")
            descriptor.fragmentFunction = library.makeFunction(name: try XCTUnwrap(style.fragment))
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            func render(_ palette: AlbumWallpaperPalette?, weight: Double?) throws -> [UInt8] {
                let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                    width: width, height: height, mipmapped: false)
                textureDescriptor.usage = [.renderTarget]
                textureDescriptor.storageMode = .shared
                let texture = try XCTUnwrap(device.makeTexture(descriptor: textureDescriptor))
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let command = try XCTUnwrap(queue.makeCommandBuffer())
                let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
                var u = AudioVisualizerView.Coordinator.uniforms(style: style,
                    size: CGSize(width: width, height: height), time: 12, frame: sound,
                    sensitivity: 1, speed: 1, reduced: false)
                encoder.setRenderPipelineState(pipeline)
                var wavefield = WavefieldModes()
                if let weight {
                    AudioVisualizerView.Coordinator.bind(sound, to: encoder, style: style, uniforms: &u,
                        wavefield: &wavefield, at: 0, reduced: false, palette: palette, albumWeight: weight)
                } else {
                    AudioVisualizerView.Coordinator.bind(sound, to: encoder, style: style, uniforms: &u,
                        wavefield: &wavefield, at: 0, reduced: false, palette: palette)
                }
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
                XCTAssertEqual(command.status, .completed, command.error?.localizedDescription ?? style.title)
                var pixels = [UInt8](repeating: 0, count: width * height * 4)
                pixels.withUnsafeMutableBytes {
                    texture.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                        from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                }
                return pixels
            }
            func distance(_ a: [UInt8], _ b: [UInt8]) -> Int {
                zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            }
            let own = try render(nil, weight: nil)
            let album = try render(Self.cover, weight: nil)
            XCTAssertEqual(try render(Self.cover, weight: 0), own, "\(style.title): weight 0 is the scene's own colours")
            XCTAssertEqual(try render(Self.cover, weight: 1), album, "\(style.title): weight 1 is the album frame as before")
            let span = distance(own, album)
            XCTAssertGreaterThan(span, width * height, "\(style.title) takes the album colours")
            let half = try render(Self.cover, weight: 0.5)
            let fromOwn = distance(own, half), fromAlbum = distance(half, album)
            XCTAssertGreaterThan(fromOwn, span / 5, "\(style.title): half the weight is part of the way")
            XCTAssertGreaterThan(fromAlbum, span / 5, "\(style.title): half the weight is part of the way")
        }
    }

    func testStarTrailsSkyFollowsTheWeight() {
        XCTAssertEqual(StarTrailsSky.album(Self.cover, weight: 0), .original)
        XCTAssertEqual(StarTrailsSky.album(nil, weight: 1), .original)
        XCTAssertEqual(StarTrailsSky.album(Self.cover, weight: 1), StarTrailsSky.album(Self.cover))
        let half = StarTrailsSky.album(Self.cover, weight: 0.5)
        let full = StarTrailsSky.album(Self.cover)
        for (index, tint) in half.tints.enumerated() {
            let expected = (StarTrailsSky.original.tints[index] + full.tints[index]) * 0.5
            XCTAssertEqual(tint.w, expected.w, accuracy: 1e-9)
            XCTAssertEqual(tint.x, expected.x, accuracy: 1e-9)
        }
    }

    @MainActor
    func testWebPagesGetTheWeightWithTheirGradient() {
        var request = WebVisualizerView.Request(width: 10, height: 10, preset: "default", projection: .preset,
            sensitivity: 1, motion: 1, reduced: false, paused: false, palette: Self.cover)
        request.albumWeight = 0.25
        let frame = request.arguments(clock: 0, pcm: nil)["frame"] as? [String: Any]
        XCTAssertNotNil(frame?["albumGradient"])
        XCTAssertEqual(frame?["albumWeight"] as? Double, 0.25)
        request.palette = nil
        let plain = request.arguments(clock: 0, pcm: nil)["frame"] as? [String: Any]
        XCTAssertNil(plain?["albumGradient"])
        XCTAssertNil(plain?["albumWeight"])
        XCTAssertTrue(WebVisualizerView.drawScript.contains("frame.albumWeight"), "The page fades its colour blend")
    }

    /// The tint follows the palette fade and, when the cover changes again
    /// mid-fade, starts from what is on screen (it used to snap to 0 or 1).
    func testTheAlbumTintCarriesOnThroughASecondChange() {
        typealias N = NowPlayingView
        XCTAssertEqual(N.albumTint(from: 1, toAlbum: false, progress: 0), 1)
        XCTAssertEqual(N.albumTint(from: 1, toAlbum: false, progress: 1), 0)
        XCTAssertEqual(N.albumTint(from: 0, toAlbum: true, progress: 0.5), 0.5)
        XCTAssertEqual(N.albumTint(from: 1, toAlbum: true, progress: 0.3), 1, "Cover to cover keeps the full tint")
        // Artwork arrives, then goes 0.3 s into the 0.8 s fade.
        let fade = 0.8
        let arriving = N.albumTint(from: 0, toAlbum: true, progress: Easing.smoothstep(0.3 / fade))
        XCTAssertGreaterThan(arriving, 0.2)
        XCTAssertLessThan(arriving, 0.5)
        let leaving = N.albumTint(from: arriving, toAlbum: false, progress: 0)
        XCTAssertEqual(leaving, arriving, accuracy: 1e-12, "No jump when the second change starts")
        var previous = leaving
        for step in 1...24 {
            let tint = N.albumTint(from: arriving, toAlbum: false, progress: Easing.smoothstep(Double(step) / 30 / fade))
            XCTAssertLessThanOrEqual(abs(tint - previous), 0.1)
            previous = tint
        }
        XCTAssertEqual(previous, 0)
    }
}
