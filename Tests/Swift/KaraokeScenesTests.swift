import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// Karaoke mode's scenes drawn in code (`KaraokeSceneView`) and the "My
/// videos" folder (`KaraokeVideoFolder`). No media is played here: the
/// folder tests use empty files, and no player is made.
@MainActor
final class KaraokeScenesTests: XCTestCase {
    // MARK: Pixels

    struct Frame {
        let width: Int, height: Int
        let bytes: [UInt8]   // RGBA, premultiplied, 8 bits

        var meanLuma: Double {
            var sum = 0.0
            for p in stride(from: 0, to: bytes.count, by: 4) {
                sum += 0.2126 * Double(bytes[p]) + 0.7152 * Double(bytes[p + 1]) + 0.0722 * Double(bytes[p + 2])
            }
            return sum / Double(width * height) / 255
        }

        /// The spread of luma: zero for a flat colour.
        var lumaDeviation: Double {
            let mean = meanLuma
            var sum = 0.0
            for p in stride(from: 0, to: bytes.count, by: 4) {
                let l = (0.2126 * Double(bytes[p]) + 0.7152 * Double(bytes[p + 1]) + 0.0722 * Double(bytes[p + 2])) / 255
                sum += (l - mean) * (l - mean)
            }
            return (sum / Double(width * height)).squareRoot()
        }

        /// The mean absolute difference per channel, 0 to 1.
        func difference(_ other: Frame) -> Double {
            precondition(bytes.count == other.bytes.count)
            var sum = 0
            for i in bytes.indices where i % 4 != 3 { sum += abs(Int(bytes[i]) - Int(other.bytes[i])) }
            return Double(sum) / Double(width * height * 3) / 255
        }
    }

    static func cgImage(_ view: some View, size: CGSize) throws -> CGImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 1
        return try XCTUnwrap(renderer.cgImage)
    }

    static func frame(_ view: some View, size: CGSize) throws -> Frame {
        let image = try cgImage(view, size: size)
        let w = Int(size.width), h = Int(size.height)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        XCTAssertTrue(ok)
        return Frame(width: w, height: h, bytes: bytes)
    }

    static func scene(_ scene: KaraokeScene, _ t: Double, size: CGSize, reduceMotion: Bool = false) throws -> Frame {
        try frame(KaraokeSceneView(scene: scene, time: t, reduceMotion: reduceMotion), size: size)
    }

    let small = CGSize(width: 320, height: 180)

    // MARK: Scenes

    func testEveryScenePaintsAPictureAtTwoSizes() throws {
        for scene in KaraokeScene.allCases {
            for size in [small, CGSize(width: 480, height: 360)] {
                let f = try Self.scene(scene, 8.9, size: size)
                XCTAssertGreaterThan(f.meanLuma, 0.02, "\(scene) at \(size) is not black")
                XCTAssertGreaterThan(f.lumaDeviation, 0.02, "\(scene) at \(size) is a picture, not a flat colour")
                // Opaque all over: nothing behind shows through.
                XCTAssertTrue(stride(from: 3, to: f.bytes.count, by: 4).allSatisfy { f.bytes[$0] == 255 },
                              "\(scene) at \(size) covers its frame")
            }
        }
    }

    func testEverySceneMoves() throws {
        for scene in KaraokeScene.allCases {
            XCTAssertTrue(KaraokeSceneView.moves(scene))
            let a = try Self.scene(scene, 10, size: small), b = try Self.scene(scene, 11, size: small)
            XCTAssertGreaterThan(a.difference(b), 0.0005, "\(scene) changes over a second")
        }
    }

    func testTheSameTimeDrawsTheSameFrame() throws {
        for scene in KaraokeScene.allCases {
            let a = try Self.scene(scene, 33.3, size: small), b = try Self.scene(scene, 33.3, size: small)
            XCTAssertEqual(a.difference(b), 0, "\(scene): a pause is a still")
        }
    }

    func testEverySceneRepeatsAfterItsPeriod() throws {
        for scene in KaraokeScene.allCases {
            let period = KaraokeSceneView.period(scene)
            for t in [3.7, 41.2] {
                let a = try Self.scene(scene, t, size: small), b = try Self.scene(scene, t + period, size: small)
                XCTAssertLessThan(a.difference(b), 0.0005, "\(scene) at \(t) and one period on")
            }
        }
    }

    /// Wrapping time would pass the test above even with a jump at the
    /// wrap: the step across the wrap must look like any other step.
    func testNoSceneJumpsWhereItWraps() throws {
        let step = 1.0 / 30
        for scene in KaraokeScene.allCases {
            let period = KaraokeSceneView.period(scene)
            let seam = try Self.scene(scene, period - step / 2, size: small)
                .difference(try Self.scene(scene, period + step / 2, size: small))
            var typical = 0.0
            for t in [7.0, 19.0, 28.5, 50.0] {
                typical = max(typical, try Self.scene(scene, t - step / 2, size: small)
                    .difference(try Self.scene(scene, t + step / 2, size: small)))
            }
            XCTAssertLessThanOrEqual(seam, typical * 2 + 0.0005, "\(scene): the wrap is a frame like any other")
        }
    }

    func testReduceMotionSlowsTimeToATenth() throws {
        XCTAssertEqual(KaraokeSceneView.sceneTime(50, reduceMotion: true), 5, accuracy: 1e-12)
        for scene in KaraokeScene.allCases {
            let slowed = try Self.scene(scene, 77, size: small, reduceMotion: true)
            let tenth = try Self.scene(scene, 7.7, size: small)
            XCTAssertLessThan(slowed.difference(tenth), 0.0005, "\(scene)")
            // A second under Reduce Motion moves less than a tenth of a
            // second does at full speed would suggest; it is near still.
            let next = try Self.scene(scene, 78, size: small, reduceMotion: true)
            let full = try Self.scene(scene, 7.7 + 1, size: small)
            XCTAssertLessThan(slowed.difference(next), tenth.difference(full) + 1e-9, "\(scene) is slower")
        }
    }

    /// Nothing flashes: from one frame to the next (30 fps) the brightness of
    /// the whole picture barely moves.
    func testNothingFlashes() throws {
        let tiny = CGSize(width: 192, height: 108)
        for scene in KaraokeScene.allCases {
            var last: Double?
            var worst = 0.0
            for f in 0..<60 {
                let luma = try Self.scene(scene, 20 + Double(f) / 30, size: tiny).meanLuma
                if let last { worst = max(worst, abs(luma - last)) }
                last = luma
            }
            XCTAssertLessThan(worst, 0.01, "\(scene): no frame-to-frame flash")
        }
    }

    /// Things that wrap inside the loop (trails, drops, street lights)
    /// leave faded or off screen: no step between frames stands out.
    func testNoStepBetweenFramesStandsOut() throws {
        let tiny = CGSize(width: 192, height: 108)
        for scene in KaraokeScene.allCases {
            var steps: [Double] = []
            var last = try Self.scene(scene, 30, size: tiny)
            for f in 1...90 {
                let next = try Self.scene(scene, 30 + Double(f) / 30, size: tiny)
                steps.append(last.difference(next))
                last = next
            }
            let median = steps.sorted()[steps.count / 2]
            XCTAssertLessThan(steps.max() ?? 0, median * 4 + 0.002, "\(scene): steps \(median) … \(steps.max() ?? 0)")
        }
    }

    func testLoopPhaseStaysInItsRangeForAnyTime() {
        for t in [-90.0, -1e-9, 0, 59.999, 60, 1e7, .infinity, .nan] {
            let u = KaraokeSceneView.loopPhase(.rain, time: t)
            XCTAssertTrue(u >= 0 && u < 1, "\(t) → \(u)")
        }
    }

    // MARK: Timing (set TEST_RUNNER_KARAOKE_SCENE_TIMING=1)

    /// Milliseconds to draw one frame offscreen at scale 1, the median of
    /// nine moments after a warm-up, with a plain colour's time (the
    /// renderer and the copy) taken off. Two renderers:
    /// - `gpu`: `ImageRenderer.cgImage`, whose image is filled lazily (on
    ///   the GPU, judging by its speed), so its bytes are read to wait for it.
    /// - `cpu`: `ImageRenderer.render` into a CoreGraphics bitmap, the
    ///   software path.
    /// Which of the two a wallpaper window's Canvas takes is not settled
    /// here. A proxy for the drawing work, not on-screen frame time.
    struct Timing { var gpu: Double; var cpu: Double }

    static func timing(_ make: (Double) -> some View, size: CGSize) throws -> Timing {
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                              bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        func gpu(_ t: Double) throws -> Double {
            let start = CFAbsoluteTimeGetCurrent()
            let data = try XCTUnwrap(try cgImage(make(t), size: size).dataProvider?.data)
            XCTAssertGreaterThan(CFDataGetLength(data), 0)
            return (CFAbsoluteTimeGetCurrent() - start) * 1000
        }
        func cpu(_ t: Double) -> Double {
            let renderer = ImageRenderer(content: make(t).frame(width: size.width, height: size.height))
            renderer.scale = 1
            let start = CFAbsoluteTimeGetCurrent()
            renderer.render { _, draw in draw(context) }
            return (CFAbsoluteTimeGetCurrent() - start) * 1000
        }
        func median(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        _ = try gpu(1); _ = cpu(1)
        let moments = (0..<9).map { 5 + Double($0) * 3.1 }
        return Timing(gpu: median(try moments.map(gpu)), cpu: median(moments.map(cpu)))
    }

    static let timingSizes = [CGSize(width: 1920, height: 1080), CGSize(width: 3840, height: 2160)]

    /// A table of each drawing's time at 1080p and 4K, floors taken off.
    static func timingReport(_ title: String, _ rows: [(String, (Double) -> AnyView)]) throws -> String {
        let floors = try timingSizes.map { try timing({ _ in Color.black }, size: $0) }
        var report = "\(title)\nms per frame, median of 9, minus a plain colour's "
        report += String(format: "(gpu %.1f / %.1f, cpu %.1f / %.1f)\n", floors[0].gpu, floors[1].gpu,
                         floors[0].cpu, floors[1].cpu)
        report += "scene      gpu 1080p  gpu 4K   cpu 1080p  cpu 4K\n"
        for (name, make) in rows {
            let t = try timingSizes.map { try timing(make, size: $0) }
            report += String(format: "%-9@ %9.1f %7.1f %10.1f %7.1f\n", name as NSString,
                             max(0, t[0].gpu - floors[0].gpu), max(0, t[1].gpu - floors[1].gpu),
                             max(0, t[0].cpu - floors[0].cpu), max(0, t[1].cpu - floors[1].cpu))
        }
        return report
    }

    func testTiming() throws {
        guard ProcessInfo.processInfo.environment["KARAOKE_SCENE_TIMING"] != nil else {
            throw XCTSkip("set TEST_RUNNER_KARAOKE_SCENE_TIMING=1")
        }
        let report = try Self.timingReport("KaraokeSceneView", KaraokeScene.allCases.map { scene in
            (scene.rawValue, { AnyView(KaraokeSceneView(scene: scene, time: $0)) })
        })
        print(report)
        if let out = ProcessInfo.processInfo.environment["KARAOKE_SCENES_OUT"] {
            try report.write(toFile: "\(out)/timing-after.txt", atomically: true, encoding: .utf8)
        }
    }

    // MARK: Production sheet (set TEST_RUNNER_KARAOKE_SCENES_OUT=<folder>)

    func testProductionSheet() throws {
        guard let out = ProcessInfo.processInfo.environment["KARAOKE_SCENES_OUT"] else {
            throw XCTSkip("set TEST_RUNNER_KARAOKE_SCENES_OUT")
        }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let cell = CGSize(width: 960, height: 540)
        func labelled(_ scene: KaraokeScene, _ t: Double, _ text: String) -> AnyView {
            AnyView(ZStack(alignment: .bottomLeading) {
                KaraokeSceneView(scene: scene, time: t)
                Text(text)
                    .font(.system(size: cell.height * 0.028, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(12)
            })
        }
        let painter = StageLayoutVideoTests.Painter(size: cell, renderer: .image)
        defer { painter.close() }
        let cells = KaraokeScene.allCases.map { labelled($0, 8.9, $0.title) }
            + [labelled(.highway, 18, "Highway, 18 s")]
        let reps = try cells.map { try painter.draw($0) }
        let sheet = try StageLayoutVideoTests.sheet([Array(reps[0..<3]), Array(reps[3..<6])], cell: cell)
        try StageLayoutVideoTests.writePNG(sheet, to: "\(out)/scenes-production.png")
        // One frame at 4K, to look at the detail.
        let big = CGSize(width: 3840, height: 2160)
        let bigPainter = StageLayoutVideoTests.Painter(size: big, renderer: .image)
        defer { bigPainter.close() }
        for scene in KaraokeScene.allCases {
            try StageLayoutVideoTests.writePNG(try bigPainter.draw(KaraokeSceneView(scene: scene, time: 8.9)),
                                               to: "\(out)/scene-\(scene.rawValue)-4k.png")
        }
    }

    // MARK: My videos folder

    private func folder(_ names: [String], directories: [String] = []) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("karaoke-videos-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        for name in names {
            XCTAssertTrue(FileManager.default.createFile(atPath: url.appendingPathComponent(name).path, contents: Data()))
        }
        for name in directories {
            try FileManager.default.createDirectory(at: url.appendingPathComponent(name, isDirectory: true),
                                                    withIntermediateDirectories: true)
        }
        return url
    }

    func testTheFolderListsItsVideosOnlySortedByName() throws {
        let url = try folder(["b.mov", "notes.txt", "a10.mp4", "a2.mp4", "C.M4V", ".hidden.mp4", "cover.jpg",
                              "song.mp3", "clip.MP4"],
                             directories: ["folder.mp4", "inside"])
        FileManager.default.createFile(atPath: url.appendingPathComponent("inside/deep.mp4").path, contents: Data())
        let names = KaraokeVideoFolder.videos(in: url).map(\.lastPathComponent)
        XCTAssertEqual(names, ["a2.mp4", "a10.mp4", "b.mov", "C.M4V", "clip.MP4"])
    }

    func testAnEmptyOrMissingFolderIsNotUsable() throws {
        XCTAssertFalse(KaraokeVideoFolder.isUsable(nil))
        XCTAssertFalse(KaraokeVideoFolder.isUsable(try folder(["readme.txt"])))
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-\(UUID().uuidString)")
        XCTAssertFalse(KaraokeVideoFolder.isUsable(missing))
        XCTAssertEqual(KaraokeVideoFolder.videos(in: missing), [])
        XCTAssertTrue(KaraokeVideoFolder.isUsable(try folder(["one.mov"])))
    }

    /// A fixed generator, so the shuffle is checked rather than hoped for.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    func testEachPassPlaysEveryVideoOnceShuffledAndNeverRepeatsAcrossTheSeam() {
        let videos = (1...6).map { URL(fileURLWithPath: "/videos/clip\($0).mp4") }
        var generator = Seeded(state: 7)
        var last: URL?
        var orders: Set<[URL]> = []
        for _ in 0..<200 {
            let pass = KaraokeVideoFolder.order(videos, after: last, using: &generator)
            XCTAssertEqual(Set(pass), Set(videos))
            XCTAssertEqual(pass.count, videos.count)
            if let last { XCTAssertNotEqual(pass.first, last, "no clip twice in a row") }
            last = pass.last
            orders.insert(pass)
        }
        XCTAssertGreaterThan(orders.count, 100, "the order changes from pass to pass")
        // One video loops on its own; none gives nothing.
        let one = [videos[0]]
        XCTAssertEqual(KaraokeVideoFolder.order(one, after: videos[0], using: &generator), one)
        XCTAssertEqual(KaraokeVideoFolder.order([], after: nil, using: &generator), [])
    }
}
