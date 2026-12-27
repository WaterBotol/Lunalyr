import Metal
import XCTest
@testable import VersoCustom

/// The lyrics over a GPU effect follow how bright the effect really is
/// behind them (`StageMeter`), not a guess from the cover: with a pale
/// cover the guess was about 0.8, but most effects draw 0.02 to 0.2 there,
/// so the lyrics turned dark and muddy over a dark wallpaper.
@MainActor
final class StageMeterTests: XCTestCase {
    static func palePalette() -> AlbumWallpaperPalette {
        AlbumWallpaperPalette(grid: (0..<9).map { SIMD3(Double($0) / 9, 0.18, 0.95) })
    }

    private func gpu() throws -> ShaderGPU {
        _ = try GPUTestSupport.device()
        return try XCTUnwrap(VisualizerGPU.shared.context(for: nil).map(ShaderGPU.init))
    }

    /// A frame of `style` drawn as the wallpaper draws it, into a texture
    /// the meter can copy (as the effect's drawable now is).
    private func draw(_ style: ShaderStyle, cover: AlbumWallpaperPalette, at time: Double, on gpu: ShaderGPU,
                      into target: MTLTexture, command: MTLCommandBuffer) throws {
        let pipeline = try SceneProgram(style, device: gpu.device, library: gpu.library)
        let frame = ShaderBackgroundRenderer.Frame(style: style, time: time, flow: time * 0.7, palette: cover,
                                                   vividness: 1, budget: 1)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        XCTAssertTrue(ShaderBackgroundRenderer.encode(pipeline, frame: frame, clock: SIMD2(Float(time), Float(time * 0.7)),
            points: CGSize(width: 1280, height: 720), pixels: CGSize(width: target.width, height: target.height),
            pass: pass, command: command))
    }

    /// The stage's mean luminance read straight from every pixel.
    private func exact(_ texture: MTLTexture) -> Double {
        var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        texture.getBytes(&bytes, bytesPerRow: texture.width * 4,
                         from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        return bytes.withUnsafeBytes {
            StageMeter.stageLuminance(bgra: $0, width: texture.width, height: texture.height,
                                      bytesPerRow: texture.width * 4) ?? -1
        }
    }

    func testTheMeterReadsWhatEachEffectDrew() throws {
        let gpu = try gpu()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 640, height: 360,
                                                                  mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(gpu.device.makeTexture(descriptor: descriptor))
        let cover = Self.palePalette()
        let guess = LyricBackdrop.beforeBacking(mode: .shader, motion: false, palette: cover.stops, scrim: 1)
        var darkerThanGuessed = 0
        for style in ShaderStyle.allCases {
            let meter = StageMeter()
            var reading: Double?
            let read = expectation(description: style.rawValue)
            meter.onReading = { reading = $0.mean; read.fulfill() }
            let command = try XCTUnwrap(gpu.queue.makeCommandBuffer())
            try draw(style, cover: cover, at: 35, on: gpu, into: target, command: command)
            XCTAssertTrue(meter.measure(target, on: command, at: 100), style.rawValue)
            command.commit()
            wait(for: [read], timeout: 10)
            let truth = exact(target)
            let value = try XCTUnwrap(reading, style.rawValue)
            // Averaged through the mipmaps in encoded values, then rounded: close to the exact mean, and never far on
            // the bright side. (Of a picture that is all fine glints on black, as Pin Screen's thousands of pins are,
            // it takes the darkness the eye does, up to half under the mean light.)
            XCTAssertLessThanOrEqual(value, truth + max(0.04, truth * 0.35), style.rawValue)
            XCTAssertGreaterThanOrEqual(value, min(truth - 0.04, truth * (style == .pinScreen ? 0.5 : 0.65)), style.rawValue)
            // What it is for: the lyrics are light or dark by it as they would be by the exact mean.
            func ink(_ drawn: Double) -> Bool { LyricBackdrop.beforeBacking(mode: .shader, motion: false, palette: cover.stops, scrim: 1, drawn: drawn) < LyricInkDirector.lightBelow }
            XCTAssertEqual(ink(value), ink(truth), style.rawValue)
            // The lyric colours take it, under the scrim.
            let behind = LyricBackdrop.beforeBacking(mode: .shader, motion: false, palette: cover.stops, scrim: 1,
                                                     drawn: value)
            XCTAssertEqual(behind, LyricLegibility.darkened(value, by: WallpaperShade.scrimAtStage(strength: 1)),
                           accuracy: 1e-9)
            if behind < LyricInkDirector.lightBelow { darkerThanGuessed += 1 }
            // Not due again until the interval has passed.
            XCTAssertFalse(meter.isDue(at: 100 + StageMeter.interval / 2))
            XCTAssertTrue(meter.isDue(at: 100 + StageMeter.interval))
        }
        // The guess called every effect light enough for dark lyrics; most are not.
        XCTAssertGreaterThan(guess, LyricInkDirector.darkAbove)
        XCTAssertGreaterThan(darkerThanGuessed, ShaderStyle.allCases.count / 2)
    }

    func testADrawnReadingWinsWhateverTheMode() {
        let pale = Self.palePalette().stops
        for mode in Settings.BackgroundMode.allCases {
            let value = LyricBackdrop.beforeBacking(mode: mode, motion: false, palette: pale, scrim: 0, drawn: 0.08)
            XCTAssertEqual(value, 0.08, accuracy: 1e-9, mode.rawValue)
        }
        // Without one, nothing changes.
        XCTAssertEqual(LyricBackdrop.beforeBacking(mode: .shader, motion: false, palette: pale, scrim: 1),
                       LyricBackdrop.beforeBacking(mode: .shader, motion: false, palette: pale, scrim: 1, drawn: nil))
    }

    func testReadingsAreRoundedAndClamped() {
        XCTAssertEqual(StageMeter.rounded(0.333), 0.34, accuracy: 1e-9)
        XCTAssertEqual(StageMeter.rounded(-1), 0)
        XCTAssertEqual(StageMeter.rounded(4), 1)
    }

    func testTheReadLevelIsAboutFortyEightPixelsWide() {
        XCTAssertEqual(StageMeter.level(forWidth: 40), 0)
        XCTAssertEqual(StageMeter.level(forWidth: 1920), 5) // 60 px
        XCTAssertEqual(StageMeter.level(forWidth: 2880), 5) // 90 px
    }

    func testASnapshotIsMeasuredLikeAFrame() throws {
        // Dark all round, white in the middle 70% x 50%.
        let width = 200, height = 100
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: space,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 30, y: 25, width: 140, height: 50))
        let image = try XCTUnwrap(context.makeImage())
        XCTAssertEqual(try XCTUnwrap(StageMeter.stageLuminance(of: image)), 1, accuracy: 0.08)
    }

    /// A small bright thing on a dark picture: the mean hardly knows of it, the brightest sixth does.
    func testABrightThingBehindAWordIsSeen() throws {
        func picture(_ lit: CGRect?, _ ground: CGFloat = 0.12) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(gray: ground, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
            if let lit { context.setFillColor(gray: 0.95, alpha: 1); context.fill(lit) }
            return try XCTUnwrap(context.makeImage())
        }
        func read(_ image: CGImage) throws -> StageMeter.Reading {
            let width = 96, height = 54; var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height)) }
            return try XCTUnwrap(bytes.withUnsafeBytes { StageMeter.reading(bgra: $0, width: width, height: height, bytesPerRow: width * 4, redFirst: true) })
        }
        let scrim = WallpaperShade.scrimAtStage(strength: 0.77), dark = try read(picture(nil)), lamp = try read(picture(CGRect(x: 330, y: 110, width: 110, height: 150)))
        XCTAssertEqual(dark.mean, dark.spots, accuracy: 0.005); XCTAssertLessThan(lamp.mean, 0.25); XCTAssertGreaterThan(lamp.spots, 0.6)
        XCTAssertEqual(LyricLegibility.spotBacking(forSpots: dark.spots, existingDarkening: scrim), 0)
        let shade = LyricLegibility.spotBacking(forSpots: lamp.spots, existingDarkening: scrim); XCTAssertGreaterThan(shade, 0.1); XCTAssertLessThanOrEqual(shade, 0.32)
        XCTAssertGreaterThan(LyricLegibility.spotBacking(forSpots: lamp.spots, existingDarkening: scrim, increaseContrast: true), shade)
    }

    /// One flash in a dark scene hardly moves the shade; a lamp that stays lit does, and is told of in few steps.
    @MainActor func testAFlashDoesNotMakeTheShadeBeat() {
        let meter = StageMeter(); var told: [Double] = []; meter.onReading = { told.append($0.spots) }
        for i in 0..<20 { meter.record(i == 10 ? 0.9 : 0.05, at: Double(i)) }
        XCTAssertLessThan(told.max()!, 0.40); XCTAssertLessThanOrEqual(zip(told, told.dropFirst()).map { abs($0 - $1) }.max()!, 0.32)
        told = []; for i in 0..<12 { meter.record(0.7, at: 100 + Double(i)) }
        XCTAssertGreaterThan(told.last!, 0.6); XCTAssertLessThan(Set(told).count, 9)
    }

    /// A wallpaper that pulses is one brightness to the lyrics; another scene is another at once, and a slow change is followed.
    @MainActor func testAPulseIsNoNewBrightness() {
        let meter = StageMeter(); var told: [Double] = []; meter.onReading = { told.append($0.mean) }
        for i in 0..<60 { meter.record(0.10 + (i % 5 == 0 ? 0.08 : 0) + 0.01 * Double(i % 2), at: Double(i)) }
        XCTAssertLessThanOrEqual(Set(told).count, 2); XCTAssertEqual(told.last!, 0.12, accuracy: 0.07)
        meter.record(0.60, at: 100); XCTAssertEqual(told.last!, 0.60, accuracy: 0.011)
        for i in 0..<60 { meter.record(0.60 - 0.006 * Double(i), at: 101 + Double(i)) }; XCTAssertEqual(told.last!, 0.25, accuracy: 0.10)
    }
}
