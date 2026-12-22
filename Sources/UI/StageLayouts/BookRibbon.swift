import AppKit
import CoreImage
import SceneKit
import SwiftUI
import simd

// MARK: - Book's ribbon
//
// With the title kept for the whole song (Song title › Whole song), Book
// marks its page with a satin ribbon, as bound books have, the title and
// artist stamped along it in gold foil the way a spine carries them.
//
// The ribbon is a cloth surface lit in SceneKit, drawn once for a song off
// the main thread (`BookRibbonMaker`) and then moved as a picture: held at
// the spine off the top of the page, dragged by the page as the camera goes
// (`BookRibbonPath`), and bent by a shader (`wlBookRibbon`).

/// One song's ribbon. Lengths are points on a stage 1118 high, scaled to
/// the real one.
enum BookRibbon {
    struct Spec: Equatable, Sendable {
        var title: String
        var artist: String
        /// The cloth, sRGB.
        var colour: SIMD3<Double>
        /// Pixels a point.
        var scale: Double

        func names(_ other: Spec) -> Bool { title == other.title && artist == other.artist }
    }

    /// A ribbon on the page, and how far it has come down (0...1).
    struct Hung {
        var image: NSImage
        var level = 1.0
    }

    static let stage: CGFloat = 1118
    static let size = CGSize(width: 420, height: 1000)
    /// Its picture's middle on the stage.
    static let place = CGPoint(x: 126, y: 462)
    /// How wide a strip of the stage it stays in, however it swings.
    static let room: CGFloat = 470
    /// Ems the camera keeps the lines clear of it, besides its usual margin.
    static let clear = 1.2

    /// The most of the ribbon's length the names take, their middle down
    /// it, and the title's size where it fits.
    static let nameLength: CGFloat = 430
    static let nameMiddle: CGFloat = 676
    static let titleSize: CGFloat = 54
    static let titleLeast: CGFloat = 30

    /// A deep cloth in the cover's strongest hue; a grey cover's is the
    /// bookbinder's red.
    static func colour(from wallpaper: [SIMD3<Float>]) -> SIMD3<Double> {
        let hue = wallpaper.map { Perceptual.oklab(sRGB: SIMD3(Double($0.x), Double($0.y), Double($0.z))) }
            .filter { $0.chroma > 0.045 }.max { $0.chroma < $1.chroma }?.hue ?? 0.36
        // (A deep yellow is a muddy olive: leather brown instead.)
        let yellow = hue > 1.15 && hue < 2.15
        let lab = Perceptual.clipped(OKLab(l: yellow ? 0.36 : 0.31, chroma: yellow ? 0.085 : 0.115, hue: yellow ? 0.95 : hue))
        let shown = NSColor(Perceptual.color(lab)).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.42, green: 0.09, blue: 0.12, alpha: 1)
        // (In steps, so a palette still settling doesn't dye it again and again.)
        let step = { (value: CGFloat) in (Double(value) * 40).rounded() / 40 }
        return SIMD3(step(shown.redComponent), step(shown.greenComponent), step(shown.blueComponent))
    }

    // MARK: Its shape

    private static let wide: Float = 106
    private static let long: Float = 1010
    private static let across = 40
    private static let down = 420

    private static func random(_ x: Int, _ y: Int) -> Float {
        var hash = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
        hash = (hash ^ (hash >> 13)) &* 1_274_126_177
        return Float((hash ^ (hash >> 16)) & 0xffff) / 65_535
    }

    private static func smooth(_ value: Float) -> Float {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func noise(_ x: Float, _ y: Float) -> Float {
        let i = Int(x.rounded(.down)), j = Int(y.rounded(.down))
        let u = smooth(x - x.rounded(.down)), v = smooth(y - y.rounded(.down))
        let top = random(i, j) + (random(i + 1, j) - random(i, j)) * u
        let bottom = random(i, j + 1) + (random(i + 1, j + 1) - random(i, j + 1)) * u
        return top + (bottom - top) * v
    }

    /// How high it stands off the page: long soft waves where it doesn't
    /// lie flat, and its end lifting. `u` across (-1...1), `v` down it.
    private static func height(_ u: Float, _ v: Float) -> Float {
        let y = v * long
        let slow = max(0, sin(y * 0.0135 + 0.7 + u * 0.22)), quick = max(0, sin(y * 0.023 + 2.2 - u * 0.4))
        let wave = 15 * slow * slow + 8 * quick * quick
        let cup = 2.2 * u * u * (0.6 + 0.4 * sin(y * 0.017))
        let end = smooth((v - 0.9) / 0.1)
        let curl = 20 * end * end * (1 + 0.45 * u)
        let lean = 1 + 0.35 * u * sin(y * 0.009)
        return 1.2 + wave * lean + cup + curl
    }

    private static func middle(_ v: Float) -> SIMD2<Float> {
        let y = v * long
        let bend = 12 * sin(y * 0.0062 + 0.4) + 5 * sin(y * 0.013)
        return SIMD2(bend, Float(size.height) / 2 + 150 - y)
    }

    private static func point(_ i: Int, _ j: Int) -> SIMD3<Float> {
        let u = Float(i) / Float(across) * 2 - 1
        // Cut on a slant, with a thread's unevenness.
        let cut: Float = 1 - 0.04 * (u * 0.5 + 0.5) - 0.002 * random(i, 77)
        let v = Float(j) / Float(down) * cut
        let way = simd_normalize(middle(v + 0.001) - middle(v - 0.001))
        let side = SIMD2<Float>(-way.y, way.x)
        let half = wide / 2 + (noise(v * 38, u > 0 ? 3 : 9) - 0.5) * 0.7
        let spot = middle(v) + side * (u * half)
        return SIMD3(spot.x, spot.y, height(u, v))
    }

    // MARK: Drawing it

    /// The ribbon and its shadow over nothing; nil where there is no GPU.
    /// Slow (some tenths of a second): never on the main thread.
    /// `device`: the GPU in use (`VisualizerGPU.preferredDevice`);
    /// `detail`: texture pixels a point.
    static func draw(_ spec: Spec, on device: MTLDevice, detail: Int = 4) -> CGImage? {
        var points: [SIMD3<Float>] = []
        points.reserveCapacity((down + 1) * (across + 1))
        for j in 0...down { for i in 0...across { points.append(point(i, j)) } }
        func at(_ i: Int, _ j: Int) -> SIMD3<Float> { points[j * (across + 1) + i] }

        var normals: [SCNVector3] = [], spots: [CGPoint] = [], corners: [Int32] = []
        for j in 0...down {
            for i in 0...across {
                let along = at(min(across, i + 1), j) - at(max(0, i - 1), j)
                let on = at(i, min(down, j + 1)) - at(i, max(0, j - 1))
                var normal = simd_normalize(simd_cross(along, on))
                if normal.z < 0 { normal = -normal }
                normals.append(SCNVector3(normal.x, normal.y, normal.z))
                spots.append(CGPoint(x: CGFloat(i) / CGFloat(across), y: CGFloat(j) / CGFloat(down)))
                guard j < down, i < across else { continue }
                let a = Int32(j * (across + 1) + i), c = a + Int32(across + 1)
                corners += [a, c, a + 1, a + 1, c, c + 1]
            }
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points.map { SCNVector3($0.x, $0.y, $0.z) }),
                                             SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: spots)],
                                   elements: [SCNGeometryElement(indices: corners, primitiveType: .triangles)])
        guard let material = satin(spec, detail: detail), let around = surroundings() else { return nil }
        geometry.materials = [material]

        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(SCNNode(geometry: geometry))
        scene.lightingEnvironment.contents = around
        scene.lightingEnvironment.intensity = 1.9
        // The page's lamp, high on the left.
        let lamp = SCNNode()
        lamp.light = SCNLight()
        lamp.light?.type = .directional
        lamp.light?.intensity = 900
        lamp.light?.color = NSColor(calibratedRed: 1, green: 0.95, blue: 0.87, alpha: 1)
        lamp.position = SCNVector3(-650, 480, 800)
        lamp.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(lamp)
        let eye = SCNNode()
        eye.camera = SCNCamera()
        eye.camera?.usesOrthographicProjection = true
        eye.camera?.orthographicScale = Double(size.height) / 2
        eye.camera?.zFar = 3000
        eye.position = SCNVector3(0, 0, 1000)
        scene.rootNode.addChildNode(eye)

        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        let pixels = CGSize(width: (size.width * spec.scale).rounded(), height: (size.height * spec.scale).rounded())
        let cloth = renderer.snapshot(atTime: 0, with: pixels, antialiasingMode: .multisampling4X)
        guard let top = cloth.tiffRepresentation.flatMap({ CIImage(data: $0) }) else { return nil }

        // Its shadow on the page: thrown further, and softer, where it stands higher.
        let frame = CGRect(origin: .zero, size: pixels)
        func shadow(reach: CGFloat, soft: CGFloat, strength: CGFloat) -> CIImage? {
            guard let shape = silhouette(points, pixels: pixels, scale: spec.scale, reach: reach) else { return nil }
            let blurred = CIImage(cgImage: shape).clampedToExtent().applyingGaussianBlur(sigma: Double(soft) * spec.scale).cropped(to: frame)
            let s = strength
            return blurred.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: s, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: s, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: s, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: s),
            ])
        }
        guard let near = shadow(reach: 0.25, soft: 1.1, strength: 0.42), let main = shadow(reach: 1, soft: 3.6, strength: 0.36),
              let far = shadow(reach: 1.5, soft: 11, strength: 0.26) else { return nil }
        let whole = top.composited(over: near.composited(over: main).composited(over: far))
        let context = CIContext(options: [.allowLowPower: true, .cacheIntermediates: false])
        return context.createCGImage(whole, from: frame, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    private static func silhouette(_ points: [SIMD3<Float>], pixels: CGSize, scale: CGFloat, reach: CGFloat) -> CGImage? {
        guard let context = canvas(Int(pixels.width), Int(pixels.height)) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.13, green: 0.08, blue: 0.05, alpha: 1))
        context.setShouldAntialias(false)
        func spot(_ i: Int, _ j: Int) -> CGPoint {
            let point = points[j * (across + 1) + i], lift = CGFloat(point.z) * reach
            return CGPoint(x: (CGFloat(point.x) + lift * 0.85 + size.width / 2) * scale,
                           y: (CGFloat(point.y) - lift * 0.62 + size.height / 2) * scale)
        }
        for j in 0..<down {
            for i in stride(from: 0, to: across, by: 4) {
                context.addLines(between: [spot(i, j), spot(i + 4, j), spot(i + 4, j + 1), spot(i, j + 1)])
                context.closePath()
                context.fillPath()
            }
        }
        return context.makeImage()
    }

    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: $0,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }

    /// The room it reflects: a window high on the left, a dim ceiling.
    private static func surroundings() -> CGImage? {
        guard let context = canvas(1024, 512) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGradient(colors: [NSColor(white: 0.05, alpha: 1), NSColor(white: 0.20, alpha: 1), NSColor(white: 0.42, alpha: 1)])?
            .draw(in: NSRect(x: 0, y: 0, width: 1024, height: 512), angle: 90)
        let glows: [(NSRect, CGFloat)] = [(NSRect(x: 190, y: 250, width: 150, height: 190), 1), (NSRect(x: 640, y: 330, width: 240, height: 90), 0.55)]
        for (rect, strength) in glows {
            NSGradient(colors: [NSColor(calibratedRed: 1, green: 0.96, blue: 0.88, alpha: strength), NSColor(white: 1, alpha: 0)])?
                .draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
        }
        return context.makeImage()
    }

    // MARK: Its cloth

    /// The names as they are stamped: the title's size, and both cut to fit.
    static func names(_ spec: Spec) -> (title: NSAttributedString, artist: NSAttributedString) {
        func font(_ name: String, _ size: CGFloat) -> NSFont { NSFont(name: name, size: size) ?? .systemFont(ofSize: size) }
        func fitted(_ text: String, _ make: (String) -> NSAttributedString) -> NSAttributedString {
            var kept = text, set = make(kept)
            while set.size().width > nameLength + 0.5, kept.count > 1 {
                kept = String(kept.dropLast()).trimmingCharacters(in: .whitespaces)
                set = make(kept + "…")
            }
            return set
        }
        func title(_ size: CGFloat) -> (String) -> NSAttributedString {
            { NSAttributedString(string: $0, attributes: [.font: font("IowanOldStyle-Italic", size), .foregroundColor: NSColor.white]) }
        }
        let wide = title(titleSize)(spec.title).size().width
        let size = max(titleLeast, min(titleSize, titleSize * (nameLength - 2) / max(wide, 1)))
        let artist = fitted(spec.artist.uppercased()) {
            NSAttributedString(string: $0, attributes: [.font: font("IowanOldStyle-Roman", 18), .kern: 3.2, .foregroundColor: NSColor.white])
        }
        return (fitted(spec.title, title(size)), artist)
    }

    /// The foil, as coverage: along the ribbon, read with the head tilted right.
    private static func foil(_ spec: Spec, width: Int, height: Int, detail: Int) -> [UInt8]? {
        guard let context = canvas(width, height) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(detail), y: -CGFloat(detail))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let (title, artist) = names(spec)
        let length = max(title.size().width, artist.size().width)
        context.translateBy(x: CGFloat(wide) / 2, y: nameMiddle - length / 2)
        context.rotate(by: .pi / 2)
        // (A smaller title keeps to the middle of its room.)
        let tall = title.size().height
        title.draw(at: CGPoint(x: 0, y: spec.artist.isEmpty ? -tall / 2 : -18 - tall / 2))
        artist.draw(at: CGPoint(x: 4, y: 15))
        guard let data = context.data else { return nil }
        let bytes = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: context.bytesPerRow * height)
        return (0..<width * height).map { bytes[$0 / width * context.bytesPerRow + $0 % width * 4 + 3] }
    }

    /// Satin: warp threads down its length, each a little its own, the weft
    /// in fine ribs across, a woven selvedge down each side, and the foil
    /// sitting in the weave.
    private static func satin(_ spec: Spec, detail: Int) -> SCNMaterial? {
        let width = Int(wide) * detail, height = Int(long) * detail, size = Float(detail)
        guard let foil = foil(spec, width: width, height: height, detail: detail) else { return nil }
        var cloth = [Float](repeating: 0, count: width * height), stamp = cloth, warp = cloth
        fill(&cloth, &stamp, &warp, height: height) { cloth, stamp, warp, y in
            let py = Float(y) / size
            for x in 0..<width {
                let px = Float(x) / size
                let selvedge = min(px, Float(width - 1 - x) / size) < 3.2
                let rib = sin(py * 2 * .pi / 1.7 + (selvedge ? px * 3 : 0))
                let thread = noise(px * 2.52, py * 0.036) - 0.5
                let index = y * width + x
                warp[index] = selvedge ? thread - 10 : thread
                cloth[index] = 0.2 * rib * (selvedge ? 2 : 1) + 1.1 * thread
                let ink = Float(foil[index]) / 255
                stamp[index] = ink <= 0 ? 0 : ink * min(1, max(0, noise(px * 3, py * 3) * 0.35 + 0.8 - 0.08 * rib))
            }
        }
        let dye = SIMD3<Float>(Float(spec.colour.x), Float(spec.colour.y), Float(spec.colour.z))
        let gold = SIMD3<Float>(1, 0.86, 0.58)
        func texture(_ value: @escaping (Int, Int, Int) -> SIMD3<Float>) -> CGImage? {
            var data = [UInt8](repeating: 255, count: width * height * 4)
            data.withUnsafeMutableBufferPointer { buffer in
                let bytes = Pointer(buffer.baseAddress!)
                DispatchQueue.concurrentPerform(iterations: height) { y in
                    for x in 0..<width {
                        let index = y * width + x
                        let shade = simd_clamp(value(x, y, index), .zero, .one) * 255
                        bytes.at[index * 4] = UInt8(shade.x)
                        bytes.at[index * 4 + 1] = UInt8(shade.y)
                        bytes.at[index * 4 + 2] = UInt8(shade.z)
                    }
                }
            }
            guard let provider = CGDataProvider(data: Data(data) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                           shouldInterpolate: true, intent: .defaultIntent)
        }
        let threads = warp, weave = cloth, pressed = stamp
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        material.diffuse.contents = texture { _, _, index in
            let dyed = dye * (1 + 0.16 * weave[index]) * (threads[index] < -5 ? 0.86 : 1)
            return dyed + (gold - dyed) * pressed[index]
        }
        material.metalness.contents = texture { _, _, index in SIMD3(repeating: pressed[index] * 0.45) }
        material.roughness.contents = texture { _, _, index in
            let thread = threads[index] < -5 ? threads[index] + 10 : threads[index]
            return SIMD3(repeating: (0.37 + 0.05 * thread) * (1 - pressed[index]) + 0.36 * pressed[index])
        }
        // (The slopes as at six pixels a point, which they were judged at.)
        let steep = size / 6
        material.normal.contents = texture { x, y, index in
            let left = max(0, x - 1) - x, right = min(width - 1, x + 1) - x
            let up = (max(0, y - 1) - y) * width, under = (min(height - 1, y + 1) - y) * width
            let depth: Float = 0.42 * steep * (1 - 0.6 * pressed[index])
            let dx = (weave[index + right] - weave[index + left]) * depth, dy = (weave[index + under] - weave[index + up]) * depth
            let edgeX = (pressed[index + right] - pressed[index + left]) * 0.25, edgeY = (pressed[index + under] - pressed[index + up]) * 0.25
            return simd_normalize(SIMD3<Float>(edgeX - dx, dy - edgeY, 1)) * 0.5 + 0.5
        }
        return material
    }

    private struct Pointer<Value>: @unchecked Sendable {
        let at: UnsafeMutablePointer<Value>
        init(_ at: UnsafeMutablePointer<Value>) { self.at = at }
    }

    /// Fills three maps a row at a time, on every core.
    private static func fill(_ a: inout [Float], _ b: inout [Float], _ c: inout [Float], height: Int,
                             _ row: @escaping (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int) -> Void) {
        a.withUnsafeMutableBufferPointer { a in
            b.withUnsafeMutableBufferPointer { b in
                c.withUnsafeMutableBufferPointer { c in
                    let a = Pointer(a.baseAddress!), b = Pointer(b.baseAddress!), c = Pointer(c.baseAddress!)
                    DispatchQueue.concurrentPerform(iterations: height) { row(a.at, b.at, c.at, $0) }
                }
            }
        }
    }
}

/// Draws a song's ribbon when it is first asked for, and keeps it.
@MainActor
final class BookRibbonMaker: ObservableObject {
    @Published private(set) var image: NSImage?
    private var made: BookRibbon.Spec?
    private var asked: BookRibbon.Spec?
    /// When it was first there to be shown.
    private var since: Double?
    private static let queue = DispatchQueue(label: "local.verso.custom.book-ribbon", qos: .userInitiated)
    /// Seconds it takes to come down.
    static let fall = 1.1

    /// The ribbon for `spec`, coming down from when it is ready; nil until
    /// then. A change of colour or size keeps the last while it is redrawn.
    func hung(_ spec: BookRibbon.Spec, wall: Double) -> BookRibbon.Hung? {
        if asked != spec {
            asked = spec
            guard let device = VisualizerGPU.preferredDevice(for: nil) else { return nil }
            Self.queue.async { [weak self] in
                // (Overtaken while it waited.)
                guard DispatchQueue.main.sync(execute: { MainActor.assumeIsolated { self?.asked == spec } }) else { return }
                let drawn = autoreleasepool { BookRibbon.draw(spec, on: device) }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.keep(drawn, spec) } }
            }
        }
        guard let image, let made, made.names(spec) else { return nil }
        let from = since ?? wall
        since = from
        return BookRibbon.Hung(image: image, level: min(1, max(0, (wall - from) / Self.fall)))
    }

    private func keep(_ drawn: CGImage?, _ spec: BookRibbon.Spec) {
        guard asked == spec, let drawn else { return }
        if made?.names(spec) != true { since = nil }
        made = spec
        image = NSImage(cgImage: drawn, size: BookRibbon.size)
    }
}

/// How the page pulls the ribbon about: held at the spine, off the top, it
/// is dragged along by the page going by under it, gives, slips and swings
/// to rest: a damped spring at each of eight points down it, the loose end
/// dragged furthest, slowest and last. All worked out from the camera's
/// path, so the same moment always looks the same.
@MainActor
final class BookRibbonPath {
    struct Pull: Equatable {
        /// Points across and down at each node, on a stage 1118 high.
        var x = [Double](repeating: 0, count: BookRibbonPath.nodes)
        var y = [Double](repeating: 0, count: BookRibbonPath.nodes)
        /// Its travel while the shutter is open.
        var motion = CGSize.zero
        /// A really big jump, 0...1.
        var big = 0.0
        var isStill: Bool { x.allSatisfy { abs($0) < 0.05 } && y.allSatisfy { abs($0) < 0.05 } }
    }

    nonisolated static let nodes = 8
    private static let step = 1.0 / 40
    private static let count = 88
    private static let quick = 0.004

    private struct Key: Equatable {
        var places: Int
        var first: CGRect?
        var last: CGRect?
        var end: Double?
        var view: CGSize
        var ribboned: Bool
    }
    private var key: Key?
    private var stops: [BookCamera.Stop] = []
    /// The camera at each step of the song's time.
    private var path: [Int: CGPoint] = [:]

    func pull(at time: Double, page: BookPage, view: CGSize, em: Double) -> Pull {
        let now = Key(places: page.places.count, first: page.places.first?.frame, last: page.places.last?.frame,
                      end: page.places.last?.end, view: view, ribboned: page.ribboned)
        if key != now {
            key = now
            stops = BookCamera.stops(page, view: view, framing: .closeUp)
            path = [:]
        }
        let tick = Int((time / Self.step).rounded(.down))
        if path.count > 800 { path = path.filter { abs($0.key - tick) < 200 } }
        func camera(_ tick: Int) -> CGPoint {
            if let known = path[tick] { return known }
            let point = BookCamera.at(Double(tick) * Self.step, page: page, view: view, drift: false, stops: stops).centre
            path[tick] = point
            return point
        }
        // Each step's travel, newest first, and how long ago it was.
        var travel: [(ago: Double, x: Double, y: Double)] = []
        travel.reserveCapacity(Self.count)
        for back in 0..<Self.count {
            let to = camera(tick - back), from = camera(tick - back - 1)
            let x = Double(to.x - from.x), y = Double(to.y - from.y)
            if abs(x) > 1e-5 || abs(y) > 1e-5 { travel.append((time - Double(tick - back) * Self.step, x, y)) }
        }
        guard !travel.isEmpty else { return Pull() }
        // A really big jump (further than one line to the next): it slides
        // more of a piece, squashed and creased less.
        func along(_ time: Double) -> CGPoint {
            let at = time / Self.step, low = Int(at.rounded(.down)), part = at - Double(low)
            let a = camera(low), b = camera(low + 1)
            return CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
        }
        let here = along(time), before = along(time - 1.6)
        let far = hypot(Double(here.x - before.x), Double(here.y - before.y))
        let big = Easing.smoothstep((far - 3.4) / 2)
        let (x, y) = pulls(travel, later: 0, big: big, em: em), next = pulls(travel, later: Self.quick, big: big, em: em)
        let shutter = BookLens.shutter / Self.quick
        return Pull(x: x, y: y, motion: CGSize(width: (next.x[5] - x[5]) * shutter, height: (next.y[5] - y[5]) * shutter), big: big)
    }

    private func pulls(_ travel: [(ago: Double, x: Double, y: Double)], later: Double, big: Double, em: Double) -> (x: [Double], y: [Double]) {
        var whole = 0.0
        if big > 0 {
            for move in travel {
                let ago = move.ago + later - 0.03
                if ago > 0 { whole -= move.y * exp(-3.3 * ago) * sin(5.7156 * ago) }
            }
            whole = 70 * tanh(whole * em * 0.4 / 70) * big
        }
        var xs: [Double] = [], ys: [Double] = []
        for node in 0..<Self.nodes {
            let along = Double(node) / Double(Self.nodes - 1)
            let omega = 8.6 - 3.4 * along, zeta = 0.30 + 0.05 * (1 - along)
            let fade = zeta * omega, swing = omega * (1 - zeta * zeta).squareRoot()
            let wait = 0.075 * along, share = 0.06 + 0.94 * pow(along, 1.25)
            var x = 0.0, y = 0.0
            for move in travel {
                let ago = move.ago + later - wait
                guard ago > 0 else { continue }
                let answer = exp(-fade * ago) * sin(swing * ago)
                // (On screen the page goes the other way to the camera.)
                x -= move.x * answer
                y -= move.y * answer
            }
            // Cloth gives less the further it is pulled.
            func give(_ pull: Double, _ most: Double) -> Double { most * tanh(pull * em * 0.62 * share / most) }
            let up = give(y * (1 - 0.55 * big), 150), across = give(x * (1 - 0.4 * big), 95)
            // Pushed up it can't shorten: it buckles to one side, then the other.
            let bow = max(0, -up) * 0.2 * sin(along * 5.2 + 0.4) + max(0, up) * 0.06 * sin(along * 3)
            xs.append(across + bow)
            ys.append(up + whole)
        }
        return (xs, ys)
    }
}

/// The ribbon over the page, in the page's lens (sharp from the line in
/// focus down), blurred only by its own travel.
struct BookRibbonView: View {
    let ribbon: BookRibbon.Hung
    let pull: BookRibbonPath.Pull
    let stage: CGSize
    /// The hand's movement of the frame, without the camera's zoom.
    let frame: CGAffineTransform
    let focusY: CGFloat
    let band: CGFloat
    let rate: CGFloat
    let softest: CGFloat

    var body: some View {
        let scale = stage.height / BookRibbon.stage
        let strip = CGSize(width: BookRibbon.room * scale, height: stage.height)
        let away = 1 - Easing.smoothstep(ribbon.level)
        Image(nsImage: ribbon.image)
            .resizable()
            .interpolation(.high)
            .frame(width: BookRibbon.size.width * scale, height: BookRibbon.size.height * scale)
            .position(x: BookRibbon.place.x * scale, y: (BookRibbon.place.y - 940 * away) * scale)
            .frame(width: strip.width, height: strip.height)
            .steadyForShader(film: BookPaper.colour)
            .layerEffect(ShaderLibrary.wlBookRibbon(.float(scale), .floatArray(pull.x.map { Float($0) }), .floatArray(pull.y.map { Float($0) }),
                                                    .float(1 - 0.15 * pull.big)),
                         maxSampleOffset: CGSize(width: 160 * scale, height: 220 * scale), isEnabled: !pull.isStill)
            .transformEffect(frame)
            .compositingGroup()
            .modifier(BookLens(focusY: focusY, band: band, rate: rate, near: 0, softest: softest,
                               motion: CGSize(width: pull.motion.width * scale, height: pull.motion.height * scale), still: false))
            .frame(width: stage.width, height: stage.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
