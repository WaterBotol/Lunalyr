import CoreGraphics
import CoreImage
import CoreVideo
import XCTest
@testable import VersoCustom

/// A music video's brightness behind the lyrics is measured from the
/// picture playing (`MusicVideoStageMeter`) and smoothed over seconds
/// (`MusicVideoStageSmoother`), so the lyric colours judge bright footage
/// as bright instead of capping every video at a dark guess.
@MainActor
final class MusicVideoStageMeterTests: XCTestCase {
    /// A 14" MacBook Pro's built-in display at its default size.
    private let screen = CGSize(width: 1512, height: 982)

    /// A synthetic frame `width` by `height`: each pixel the grey `shade`
    /// gives for its position (0...1 across and down, top-left origin).
    private func frame(width: Int, height: Int, shade: (Double, Double) -> Double) throws -> CGImage {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let x: Double = (Double(column) + 0.5) / Double(width)
                let y: Double = (Double(row) + 0.5) / Double(height)
                let value = UInt8((min(1, max(0, shade(x, y))) * 255).rounded())
                let offset = (row * width + column) * 4
                pixels[offset] = value
                pixels[offset + 1] = value
                pixels[offset + 2] = value
            }
        }
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let data = try XCTUnwrap(CFDataCreate(nil, pixels, pixels.count))
        let provider = try XCTUnwrap(CGDataProvider(data: data))
        return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                     bytesPerRow: width * 4, space: space,
                                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                     provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
    }

    /// A frame the screen's shape, as a YouTube snapshot of a filled player is.
    private func screenFrame(_ shade: @escaping (Double, Double) -> Double) throws -> CGImage {
        try frame(width: 160, height: 104, shade: shade)
    }

    private func reading(_ image: CGImage, framing: MusicVideoFraming = .fill) -> Double {
        MusicVideoStageMeter.reading(of: image, screen: screen, framing: framing) ?? -1
    }

    // MARK: The measure

    func testABrightFrameReadsBright() throws {
        let value = reading(try screenFrame { (_: Double, _: Double) -> Double in 0.95 })
        XCTAssertEqual(value, LyricLegibility.luminance(SIMD3(0.95, 0.95, 0.95)), accuracy: 0.02)
        XCTAssertGreaterThan(value, 0.85)
    }

    func testADarkFrameReadsDark() throws {
        XCTAssertLessThan(reading(try screenFrame { (_: Double, _: Double) -> Double in 0.08 }), 0.02)
    }

    /// Only the part behind the lyric stage counts (`LyricViewportMetrics`:
    /// the middle 80% by 72%), not the whole frame.
    func testOnlyTheStageIsRead() throws {
        let stage = LyricViewportMetrics(size: CGSize(width: 1, height: 1)).stageSize
        let inset = (x: (1 - Double(stage.width)) / 2, y: (1 - Double(stage.height)) / 2)
        // A little past the stage's edges, so none of the other shade is inside it.
        let left: Double = inset.x - 0.02, right: Double = 1 - inset.x + 0.02
        let top: Double = inset.y - 0.02, bottom: Double = 1 - inset.y + 0.02
        func inStage(_ x: Double, _ y: Double) -> Bool {
            let across: Bool = x > left && x < right
            let down: Bool = y > top && y < bottom
            return across && down
        }
        let darkStage = try screenFrame { (x: Double, y: Double) -> Double in inStage(x, y) ? 0.06 : 1 }
        XCTAssertLessThan(reading(darkStage), 0.03, "a bright frame edge must not make the stage read bright")
        let brightStage = try screenFrame { (x: Double, y: Double) -> Double in inStage(x, y) ? 0.95 : 0 }
        XCTAssertGreaterThan(reading(brightStage), 0.8, "a dark frame edge must not make the stage read dark")
    }

    /// A frame half bright and half dark behind the stage reads as its
    /// bright part, as an imported picture does (the 85th percentile): the
    /// text is judged against the brightest of what it may cross. A small
    /// bright patch does not.
    func testAMixedFrameReadsItsBrightPart() throws {
        let bright = LyricLegibility.luminance(SIMD3(0.9, 0.9, 0.9))
        let half = reading(try screenFrame { (x: Double, _: Double) -> Double in x < 0.5 ? 0.05 : 0.9 })
        XCTAssertEqual(half, bright, accuracy: 0.03)
        let patch = reading(try screenFrame { (x: Double, _: Double) -> Double in x < 0.92 ? 0.05 : 0.9 })
        XCTAssertLessThan(patch, 0.05)
    }

    /// A filled video is cropped to the screen; one shown whole is fitted,
    /// so more of its top and bottom fall behind the stage (and the
    /// backdrop around it counts as dark).
    func testTheFramingDecidesWhichPartIsBehindTheStage() throws {
        // A 4:3 picture, bright in bands across its top and bottom quarter.
        let picture = try frame(width: 160, height: 120) { (_: Double, y: Double) -> Double in
            let banded: Bool = y < 0.25 || y > 0.75
            return banded ? 0.95 : 0.05
        }
        let wide = CGSize(width: 1600, height: 900)
        let filled = MusicVideoStageMeter.reading(of: picture, screen: wide, framing: .fill) ?? -1
        let whole = MusicVideoStageMeter.reading(of: picture, screen: wide, framing: .whole) ?? -1
        let ambient = MusicVideoStageMeter.reading(of: picture, screen: wide, framing: .ambient) ?? -1
        XCTAssertLessThan(filled, 0.05, "filled, the bands are cropped off above and below the stage")
        XCTAssertGreaterThan(whole, 0.8, "whole, the bands reach into the stage")
        XCTAssertEqual(whole, ambient, accuracy: 0.0001)
        XCTAssertEqual(filled, LyricLegibility.stageLuminance(of: picture, screen: wide, placement: .fill) ?? -2,
                       accuracy: 0.0001, "measured as an imported picture is")
        XCTAssertEqual(whole, LyricLegibility.stageLuminance(of: picture, screen: wide, placement: .fit) ?? -2,
                       accuracy: 0.0001)
    }

    /// The measure is cheap: about a millisecond (a Debug build on an M5 Pro)
    /// for the 160-pixel copy it is handed twice a second, off the main thread.
    func testTheMeasureIsCheap() throws {
        let picture = try screenFrame { (x: Double, y: Double) -> Double in
            let wave: Double = sin(x * 9) * cos(y * 7)
            return 0.5 + 0.4 * wave
        }
        let runs = 400
        let start = CFAbsoluteTimeGetCurrent()
        var total = 0.0
        for _ in 0..<runs { total += reading(picture) }
        let each: Double = (CFAbsoluteTimeGetCurrent() - start) / Double(runs)
        print("MusicVideoStageMeter.reading: \(String(format: "%.3f", each * 1000)) ms each (\(total > 0))")
        XCTAssertLessThan(each, 0.005)
    }

    // MARK: When it measures

    func testItMeasuresOnlyAMovingVideoOnADrawnWallpaper() {
        XCTAssertTrue(MusicVideoStageMeter.measures(paused: false, still: false, preview: false, testing: false))
        XCTAssertFalse(MusicVideoStageMeter.measures(paused: true, still: false, preview: false, testing: false),
                       "paused or covered")
        XCTAssertFalse(MusicVideoStageMeter.measures(paused: false, still: true, preview: false, testing: false),
                       "Reduce Motion's still")
        XCTAssertFalse(MusicVideoStageMeter.measures(paused: false, still: false, preview: true, testing: false),
                       "the Settings preview")
        XCTAssertFalse(MusicVideoStageMeter.measures(paused: false, still: false, preview: false, testing: true))
        XCTAssertLessThanOrEqual(1 / MusicVideoStageMeter.interval, 2, "a few times a second at most")
        XCTAssertGreaterThan(MusicVideoStageMeter.lowPowerInterval, MusicVideoStageMeter.interval)
    }

    func testAnInactiveMeterTakesNoPicture() {
        let meter = MusicVideoStageMeter()
        var asked = 0
        meter.capture = { done in asked += 1; done(nil) }
        meter.screen = screen
        meter.setActive(false)
        RunLoop.main.run(until: Date().addingTimeInterval(MusicVideoStageMeter.interval * 2.5))
        XCTAssertEqual(asked, 0)
        XCTAssertFalse(meter.isActive)
        meter.setActive(true)
        XCTAssertTrue(meter.isActive)
        meter.stop()
        XCTAssertFalse(meter.isActive)
        XCTAssertNil(meter.capture)
    }

    func testTheMeterReportsSmoothedReadingsAndForgetsAVideo() {
        let meter = MusicVideoStageMeter()
        var told: [Double] = []
        meter.onReading = { told.append($0) }
        meter.take(0.7, at: 0)
        meter.take(0.7, at: 0.5)
        XCTAssertEqual(told.count, 0, "never from one or two frames")
        meter.take(0.7, at: 1)
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(told.last ?? -1, 0.7, accuracy: 0.0001)
        meter.reset()
        meter.take(0.1, at: 1.5)
        meter.take(0.1, at: 2)
        XCTAssertEqual(told.count, 1, "a new video starts over")
        meter.take(0.1, at: 2.5)
        XCTAssertEqual(told.count, 2)
        XCTAssertEqual(told.last ?? -1, 0.1, accuracy: 0.0001)
    }

    // MARK: The smoothing

    /// Feeds `readings` at the meter's interval; returns what was published
    /// at each step (nil where nothing was).
    private func publish(_ readings: [Double?], into smoother: inout MusicVideoStageSmoother,
                         from start: Double = 0) -> [Double?] {
        var out: [Double?] = []
        for (index, reading) in readings.enumerated() {
            out.append(smoother.add(reading, at: start + Double(index) * MusicVideoStageMeter.interval))
        }
        return out
    }

    func testNothingIsPublishedFromOneFrame() {
        var smoother = MusicVideoStageSmoother()
        XCTAssertNil(smoother.add(0.8, at: 0))
        XCTAssertNil(smoother.add(0.8, at: 0.5))
        XCTAssertEqual(smoother.add(0.8, at: 1) ?? -1, 0.8, accuracy: 0.0001)
    }

    func testASteadyVideoIsPublishedOnce() {
        var smoother = MusicVideoStageSmoother()
        let out = publish(Array(repeating: 0.5, count: 40), into: &smoother)
        let told = out.compactMap { $0 }
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(told.first ?? -1, 0.5, accuracy: 0.0001)
    }

    func testAFlashIsIgnored() {
        var smoother = MusicVideoStageSmoother()
        let dark: [Double?] = Array(repeating: 0.08, count: 10)
        _ = publish(dark, into: &smoother)
        XCTAssertEqual(smoother.published ?? -1, 0.08, accuracy: 0.0001)
        // One white frame, then two in a row (a flash caught twice).
        let one = publish([1.0] + dark + [1.0, 1.0] + dark, into: &smoother, from: 5)
        XCTAssertEqual(one.compactMap { $0 }.count, 0, "a flash must not move the reading")
        XCTAssertEqual(smoother.published ?? -1, 0.08, accuracy: 0.0001)
    }

    func testAStrobeSettlesNearItsAverage() {
        var smoother = MusicVideoStageSmoother()
        let strobe: [Double?] = (0..<120).map { (index: Int) -> Double? in index % 2 == 0 ? 0.9 : 0.05 }
        let out = publish(strobe, into: &smoother)
        // It starts from the first readings' median (bright) and settles.
        let settled = out.dropFirst(40).compactMap { $0 }
        for value in settled { XCTAssertEqual(value, 0.475, accuracy: 0.05) }
        XCTAssertEqual(smoother.published ?? -1, 0.475, accuracy: 0.05)
    }

    func testASustainedChangeIsFollowedWithinSeconds() throws {
        var smoother = MusicVideoStageSmoother()
        _ = publish(Array(repeating: 0.1, count: 10), into: &smoother)
        let bright: [Double?] = Array(repeating: 0.9, count: 30)
        let out = publish(bright, into: &smoother, from: 5)
        let halfway = try XCTUnwrap(out.firstIndex { ($0 ?? 0) >= 0.5 })
        let seconds = Double(halfway) * MusicVideoStageMeter.interval
        XCTAssertGreaterThanOrEqual(seconds, 1.5, "not on the cut itself")
        XCTAssertLessThanOrEqual(seconds, 5, "but within a few seconds")
        XCTAssertGreaterThanOrEqual(smoother.published ?? 0, 0.86)
    }

    func testMissingReadingsHoldTheLastValue() {
        var smoother = MusicVideoStageSmoother()
        _ = publish(Array(repeating: 0.6, count: 6), into: &smoother)
        let out = publish(Array(repeating: nil, count: 20), into: &smoother, from: 3)
        XCTAssertEqual(out.compactMap { $0 }.count, 0)
        XCTAssertEqual(smoother.published ?? -1, 0.6, accuracy: 0.0001)
        XCTAssertNil(smoother.add(.nan, at: 20))
    }

    // MARK: The text colour it leads to

    private let palette: [SIMD3<Float>] = [SIMD3(0.8, 0.6, 0.3), SIMD3(0.5, 0.3, 0.2), SIMD3(0.9, 0.8, 0.6)]

    /// The luminance that decides light or dark text over footage of
    /// `footage`, with the shipped darkening (scrim) and no text backing.
    private func tone(_ footage: Double?, dim: Double) -> Double {
        LyricBackdrop.luminance(mode: .musicVideo, motion: false, palette: palette,
                                scrim: ShippedDefaults.scrimStrength, measured: footage, backing: 0, videoDim: dim)
    }

    /// How many times the text turns dark or light over `readings`, taken
    /// at the meter's interval and drawn at 60 frames a second.
    private func flips(_ readings: [Double], dim: Double, smoothed: Bool) -> Int {
        let director = LyricInkDirector()
        var smoother = MusicVideoStageSmoother()
        var footage: Double?
        var flips = 0
        var last: Bool?
        var wall = 1000.0
        for (index, reading) in readings.enumerated() {
            let time = Double(index) * MusicVideoStageMeter.interval
            if smoothed {
                if let value = smoother.add(reading, at: time) { footage = value }
            } else {
                footage = reading
            }
            let behind = tone(footage, dim: dim)
            var inputs = LyricInkDirector.Inputs(mode: .albumDrift, album: palette, backdrop: behind)
            inputs.toneBackdrop = behind
            for _ in 0..<30 {
                wall += 1.0 / 60
                _ = director.ink(inputs, wall: wall)
                if let last, last != director.darkText { flips += 1 }
                last = director.darkText
            }
        }
        return flips
    }

    /// With no video dimming, so bright footage can call for dark text:
    /// flashes, a strobe and quick cuts never flip it; each long scene
    /// does, once.
    func testCutsAndFlashesDoNotFlipTheText() {
        let darkShot: Double = 0.06, brightShot: Double = 0.85
        let flashes: [Double] = (0..<120).map { (index: Int) -> Double in index % 9 == 4 ? 1.0 : darkShot }
        let strobe: [Double] = (0..<120).map { (index: Int) -> Double in index % 2 == 0 ? brightShot : darkShot }
        let quickCuts: [Double] = (0..<120).map { (index: Int) -> Double in (index / 2) % 2 == 0 ? brightShot : darkShot }
        XCTAssertGreaterThan(flips(flashes, dim: 0, smoothed: false), 4, "unsmoothed, each flash flips the text")
        XCTAssertEqual(flips(flashes, dim: 0, smoothed: true), 0)
        XCTAssertLessThanOrEqual(flips(strobe, dim: 0, smoothed: true), 1, "a strobe settles one way")
        XCTAssertLessThanOrEqual(flips(quickCuts, dim: 0, smoothed: true), 1, "one-second cuts settle one way")
        let scenes: [Double] = (0..<160).map { (index: Int) -> Double in (index / 40) % 2 == 0 ? darkShot : brightShot }
        XCTAssertEqual(flips(scenes, dim: 0, smoothed: true), 3, "dark, bright, dark, bright: three turns")
    }

    /// What the measure changes, and what it cannot: at the shipped video
    /// dimming (35%) and darkening, even white footage stays under the
    /// dark-text line once dimmed, so the text stays light (now judged
    /// against the real, brighter backdrop). Dark text needs a lighter
    /// dimming and bright footage.
    func testWhereDarkTextBegins() {
        let shippedDim = 0.35
        XCTAssertLessThan(tone(1, dim: shippedDim), LyricInkDirector.darkAbove)
        XCTAssertGreaterThan(tone(1, dim: shippedDim), tone(nil, dim: shippedDim), "judged brighter than the guess")
        XCTAssertGreaterThan(tone(0.85, dim: 0), LyricInkDirector.darkAbove)
        XCTAssertGreaterThan(tone(0.85, dim: 0.15), LyricInkDirector.darkAbove)
        XCTAssertLessThan(tone(0.06, dim: 0), LyricInkDirector.lightBelow, "a dark video keeps light text")
        XCTAssertEqual(tone(nil, dim: 0), LyricBackdrop.unmeasuredVideoCeiling, accuracy: 0.0001,
                       "unmeasured, the dark guess as before")
    }

    /// A bright scene that cuts to black is followed to black: a black
    /// picture is a reading (the YouTube snapshot keeps it for the meter),
    /// not a missing one.
    func testABrightSceneThatCutsToBlackIsFollowed() throws {
        let black = reading(try screenFrame { (_: Double, _: Double) -> Double in 0 })
        XCTAssertEqual(black, 0, accuracy: 0.001)
        var smoother = MusicVideoStageSmoother()
        _ = publish(Array(repeating: 0.9, count: 10), into: &smoother)
        _ = publish(Array(repeating: black, count: 30), into: &smoother, from: 5)
        XCTAssertLessThanOrEqual(smoother.published ?? 1, 0.06)
        XCTAssertLessThan(tone(smoother.published, dim: 0), LyricInkDirector.lightBelow, "light text again")
    }

    /// A library video's frame is scaled down on the main thread (the
    /// ambient glow's `ambientFrame`, now twice a second for the meter): what
    /// that costs for a 1080p and a 4K frame.
    func testScalingALibraryFrameIsCheap() throws {
        let context = CIContext(options: [.useSoftwareRenderer: false, .allowLowPower: true])
        for (width, height) in [(1920, 1080), (3840, 2160)] {
            var buffer: CVPixelBuffer?
            let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer)
            let pixels = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            if let base = CVPixelBufferGetBaseAddress(pixels) {
                memset(base, 200, CVPixelBufferGetBytesPerRow(pixels) * height)
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            func scaled() -> CGImage? {
                let picture = CIImage(cvPixelBuffer: pixels)
                let wide: CGFloat = max(1, picture.extent.width)
                let scale: CGFloat = min(1, MusicVideoAmbience.sampleWidth * 2 / wide)
                let small = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                return context.createCGImage(small, from: small.extent)
            }
            _ = scaled()
            let runs = 40
            let start = CFAbsoluteTimeGetCurrent()
            for _ in 0..<runs { XCTAssertNotNil(scaled()) }
            let each: Double = (CFAbsoluteTimeGetCurrent() - start) / Double(runs)
            print("ambientFrame scale-down \(width)x\(height): \(String(format: "%.2f", each * 1000)) ms each")
            XCTAssertLessThan(each, 0.02)
        }
    }

    // MARK: An explicit text colour

    /// The text colour over a bright, measured video at no dimming, against
    /// the same video unmeasured. White and the user's own colours behave as
    /// they already do over a bright measured picture: the ink turns dark
    /// (white becomes the deep neutral; own colours keep their hue, darkened).
    func testAnExplicitColourOverABrightMeasuredVideo() {
        func ink(_ mode: LyricColourMode, measured: Double?) -> (dark: Double, lightness: Double, chroma: Double) {
            let director = LyricInkDirector()
            let behind = tone(measured, dim: 0)
            var inputs = LyricInkDirector.Inputs(mode: mode, album: palette, backdrop: behind)
            inputs.toneBackdrop = behind
            if mode == .customGradient {
                inputs.custom = [OKLab(l: 0.8, chroma: 0.15, hue: 5.5), OKLab(l: 0.75, chroma: 0.16, hue: 0.4)]
                inputs.pastel = false
            }
            var last = LyricInk()
            var wall = 500.0
            for _ in 0..<240 { wall += 1.0 / 60; last = director.ink(inputs, wall: wall) }
            let colour = last.stops.0
            return (director.darkAmount, colour.l, colour.chroma)
        }
        for mode in [LyricColourMode.standard, .customGradient] {
            let before = ink(mode, measured: nil)
            let after = ink(mode, measured: 0.98)
            print("\(mode): unmeasured dark \(before.dark), measured dark \(after.dark)")
            XCTAssertEqual(before.dark, 0, "\(mode): light text over an unmeasured video, as before")
            XCTAssertEqual(after.dark, 1, "\(mode): dark text over a bright measured video, as over a bright picture")
        }
    }

    // MARK: The visualiser's path is untouched

    func testTheVisualiserMeterStillWinsAndIsUnchanged() {
        for mode in [VersoCustom.Settings.BackgroundMode.visualizer, .musicVideo, .shader] {
            let drawn = LyricBackdrop.beforeBacking(mode: mode, motion: false, palette: palette, scrim: 0.5,
                                                    measured: 0.9, drawn: 0.1)
            let only = LyricBackdrop.beforeBacking(mode: mode, motion: false, palette: palette, scrim: 0.5, drawn: 0.1)
            XCTAssertEqual(drawn, only, accuracy: 0.0001, "\(mode.rawValue): a drawn reading wins over a measured one")
        }
        XCTAssertEqual(StageMeter.interval, 0.5)
        XCTAssertEqual(StageMeter.region, CGRect(x: 0.15, y: 0.25, width: 0.7, height: 0.5))
        XCTAssertEqual(LyricBackdrop.unmeasuredVisualizerCeiling, 0.2)
        XCTAssertEqual(LyricBackdrop.unmeasuredVideoCeiling, 0.2)
    }
}
