import ImageIO
import Metal
import MetalKit
import QuartzCore
import SwiftUI

// MARK: - The desk with the book on it
//
// A frame of the desk's film (`BookFilm`), or its still once the book is shut,
// and the album's cloth and front board (`BookCover`) on the book in it, put
// together on the graphics chip in one go (BookTable.metal).

/// What a book on a table is drawn from.
struct BookOnTable: Equatable {
    /// How far it is shut (0...1), and which way it is going.
    var shut = 1.0
    var closing = true
    var board: CGImage
    var atmosphere: BookAtmosphere
    /// The stage it is in the middle of (points).
    var stage: CGSize
}

@MainActor
final class BookTableRenderer {
    static let shared = BookTableRenderer()

    private struct Uniforms {
        var cover: simd_float3x3
        var size, corner: SIMD2<Float>
        var angle, still, soft: Float
        var light: SIMD4<Float>
    }

    private let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?
    private var cache: CVMetalTextureCache?
    private var board: (picture: CGImage, texture: MTLTexture)?
    private var desk: (atmosphere: BookAtmosphere, texture: MTLTexture)?
    private var reading: BookAtmosphere?
    static let format = MTLPixelFormat.bgra8Unorm_srgb

    init() {
        let device = VisualizerGPU.preferredDevice(for: nil)
        self.device = device
        queue = device?.makeCommandQueue()
        let d = MTLRenderPipelineDescriptor(), library = device?.makeDefaultLibrary()
        d.vertexFunction = library?.makeFunction(name: "wlTableVertex")
        d.fragmentFunction = library?.makeFunction(name: "wlTableFragment")
        d.colorAttachments[0].pixelFormat = Self.format
        pipeline = d.fragmentFunction == nil ? nil : try? device?.makeRenderPipelineState(descriptor: d)
        if let device { CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) }
    }

    var metal: MTLDevice? { device }

    // MARK: Its pictures

    /// Reads the desk's still off the main thread, for when the book is shut on it.
    func prepare(_ atmosphere: BookAtmosphere) async {
        guard let device, desk?.atmosphere != atmosphere, reading != atmosphere else { return }
        reading = atmosphere
        let made = await Task.detached(priority: .utility) { Self.read(Self.name(atmosphere), device) }.value
        if reading == atmosphere { reading = nil }
        if let made { desk = (atmosphere, made) }
    }

    /// Whether the still for `atmosphere` has been read.
    func knows(_ atmosphere: BookAtmosphere) -> Bool { desk?.atmosphere == atmosphere }

    /// No page and no player: the pictures' memory goes.
    func forget() { desk = nil; board = nil; if let cache { CVMetalTextureCacheFlush(cache, 0) } }

    private nonisolated static func name(_ atmosphere: BookAtmosphere) -> String { "BookDesk-\(atmosphere.rawValue)" }

    private nonisolated static func read(_ name: String, _ device: MTLDevice) -> MTLTexture? {
        // (Drawn into eight bits first: the texture loader cannot read ten.)
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic"), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let kept = CGImageSourceCreateImageAtIndex(source, 0, nil), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let g = CGContext(data: nil, width: kept.width, height: kept.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        g.draw(kept, in: CGRect(x: 0, y: 0, width: kept.width, height: kept.height))
        guard let picture = g.makeImage() else { return nil }
        // (Never much smaller than it is kept: no smaller copies of it.)
        return loaded(picture, device, smaller: false)
    }

    private func texture(of picture: CGImage) -> MTLTexture? {
        if let board, board.picture === picture { return board.texture }
        guard let device, let made = Self.loaded(picture, device) else { return nil }
        board = (picture, made)
        return made
    }

    /// Has a front board on the graphics chip before the book is closed with it.
    func prepare(board picture: CGImage) async {
        guard let device, board?.picture !== picture else { return }
        if let made = await Task.detached(priority: .utility, operation: { Self.loaded(picture, device) }).value { board = (picture, made) }
    }

    private nonisolated static func loaded(_ picture: CGImage, _ device: MTLDevice, smaller: Bool = true) -> MTLTexture? {
        try? MTKTextureLoader(device: device).newTexture(cgImage: picture, options: [
            .SRGB: false, .generateMipmaps: smaller, .textureUsage: MTLTextureUsage.shaderRead.rawValue, .textureStorageMode: MTLStorageMode.private.rawValue])
    }

    // MARK: Drawing

    /// Draws the stage's `part` (from its top left, in points) into `target`.
    /// `waits`: every picture is there for it, however long that takes.
    /// Says which frame of the film it drew.
    @discardableResult
    func draw(_ book: BookOnTable, part: CGRect, into target: MTLTexture, waits: Bool = false, then: ((MTLCommandBuffer) -> Void)? = nil) -> Int? {
        guard let device, let queue, let pipeline, !BookShot.all.isEmpty else { return nil }
        let number = BookShot.number(book.shut), rests = number == BookShot.last
        if rests, desk?.atmosphere != book.atmosphere {
            if waits || desk == nil {
                desk = Self.read(Self.name(book.atmosphere), device).map { (book.atmosphere, $0) } ?? desk
            } else {
                // The last song's desk until this one's has been read.
                Task { await prepare(book.atmosphere) }
            }
        }
        let still = rests ? desk?.texture : nil
        let frame = still != nil ? nil : waits ? BookFilm.shared.exactly(number, on: book.atmosphere)
            : BookFilm.shared.frame(number, closing: book.closing, on: book.atmosphere)
        // (Nothing to show yet: what is there stays.)
        guard still != nil || frame != nil else { return nil }
        let shot = BookShot.all[frame?.number ?? number]
        guard let painted = texture(of: book.board), let buffer = queue.makeCommandBuffer() else { return nil }
        var held: [CVMetalTexture] = []
        func plane(_ index: Int, _ format: MTLPixelFormat) -> MTLTexture? {
            guard let picture = frame?.picture, let cache else { return nil }
            var made: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(nil, cache, picture, nil, format, CVPixelBufferGetWidthOfPlane(picture, index),
                                                      CVPixelBufferGetHeightOfPlane(picture, index), index, &made)
            if let made { held.append(made) }
            return made.flatMap(CVMetalTextureGetTexture)
        }
        let luma = plane(0, .r16Unorm), chroma = plane(1, .rg16Unorm)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let closer = Self.closer(book.shut, stage: book.stage)
        var uniforms = Uniforms(cover: BookShot.flat(shot.cover),
                                size: SIMD2(Float(part.width / closer), Float(part.height / closer)),
                                corner: SIMD2(Float((part.minX - book.stage.width / 2) / closer), Float((part.minY - book.stage.height / 2) / closer)),
                                angle: Float(shot.angle), still: still == nil ? 0 : 1, soft: Float(BookClosing.soft(book.shut)),
                                light: still == nil ? Self.light(book.shut, on: book.atmosphere) : SIMD4(1, 1, 1, 0))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        for (n, texture) in [luma ?? painted, chroma ?? painted, still ?? painted, painted].enumerated() { encoder.setFragmentTexture(texture, index: n) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        // (Kept until it has been drawn from.)
        nonisolated(unsafe) let kept = (held, frame)
        buffer.addCompletedHandler { _ in _ = kept }
        then?(buffer)
        buffer.commit()
        if waits { buffer.waitUntilCompleted() }
        return frame?.number ?? number
    }

    /// The page is lit alike in every song and each desk in its own way: the
    /// film starts in the page's light, and the desk's comes up as the eye
    /// draws away. (Cut straight to, moonlight was a lamp going out.)
    static func light(_ shut: Double, on desk: BookAtmosphere) -> SIMD4<Float> {
        let t = min(1, max(0, (shut - 0.1) / 0.38)), page = Float(1 - t * t * (3 - 2 * t))
        // The page's mean light over that of the film's first frame.
        let over: SIMD3<Float> = switch desk {
        case .ember: SIMD3(1.05, 1.41, 2.24)
        case .night: SIMD3(2.43, 2.13, 1.63)
        case .grove: SIMD3(0.89, 0.94, 1.12)
        case .rose: SIMD3(1.89, 2.39, 2.28)
        case .noir: SIMD3(1.44, 1.48, 1.63)
        }
        return SIMD4(pow(over.x, page), pow(over.y, page), pow(over.z, page), page)
    }

    /// The film is 2600 points by 1500. A larger stage sees it closer as it
    /// starts, so that the open book fills it, and at its size by the end.
    static func closer(_ shut: Double, stage: CGSize) -> CGFloat {
        let most = max(1, stage.width / 2600, stage.height / 1500), t = min(1, max(0, shut / 0.6))
        return 1 + (most - 1) * CGFloat(1 - t * t * (3 - 2 * t))
    }

    /// The stage's `part` as a picture, at `scale` dots to the point.
    func picture(_ book: BookOnTable, part: CGRect, scale: CGFloat) -> CGImage? {
        guard let device else { return nil }
        let w = Int((part.width * scale).rounded()), h = Int((part.height * scale).rounded())
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard w > 0, h > 0, let target = device.makeTexture(descriptor: d) else { return nil }
        draw(book, part: part, into: target, waits: true)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        target.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The book on its desk, filling the stage from its top left (the strip over
/// the menu bar shows only its top).
struct BookTable: View {
    let book: BookOnTable
    @Environment(\.bookTableStill) private var still

    var body: some View {
        if still {
            GeometryReader { space in
                if let picture = BookTableRenderer.shared.picture(book, part: CGRect(origin: .zero, size: space.size), scale: 1) {
                    Image(decorative: picture, scale: 1)
                }
            }
        } else {
            BookTableSurface(book: book)
        }
    }
}

/// Set where views are drawn into a picture, which leaves out Metal layers.
private struct BookTableStillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var bookTableStill: Bool {
        get { self[BookTableStillKey.self] }
        set { self[BookTableStillKey.self] = newValue }
    }
}

private struct BookTableSurface: NSViewRepresentable {
    let book: BookOnTable

    func makeNSView(context: Context) -> BookTableView { BookTableView() }
    func updateNSView(_ view: BookTableView, context: Context) { view.book = book }
}

final class BookTableView: NSView {
    private let metal = CAMetalLayer()
    var book: BookOnTable? { didSet { if book != oldValue, !same(book, oldValue) { draw() } } }
    /// Two frames at most are on their way to the screen. One more is left
    /// out, not waited for on the main thread, and drawn when there is room.
    private let room = DispatchSemaphore(value: 2)
    private var missed = false

    /// The same frame of the film: a display asks up to 240 times a second,
    /// and the film has 60.
    private func same(_ a: BookOnTable?, _ b: BookOnTable?) -> Bool {
        guard var a, let b, BookShot.number(a.shut) == BookShot.number(b.shut), !late else { return false }
        a.shut = b.shut; a.closing = b.closing
        return a == b
    }
    /// The film had not been read as far when it was last drawn.
    private var late = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        metal.device = BookTableRenderer.shared.metal
        metal.pixelFormat = BookTableRenderer.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.isOpaque = true
        metal.maximumDrawableCount = 3
        // A frame that cannot be shown in time is left out, not waited for.
        metal.allowsNextDrawableTimeout = true
        layer?.addSublayer(metal)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { true }

    override func layout() { super.layout(); fit() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fit() }

    private func fit() {
        let scale = window?.backingScaleFactor ?? 2, size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        CATransaction.begin(); CATransaction.setDisableActions(true)
        metal.frame = bounds; metal.contentsScale = scale
        CATransaction.commit()
        guard size.width > 0, size.height > 0 else { return }
        if metal.drawableSize != size { metal.drawableSize = size }
        draw()
    }

    private func draw() {
        guard let book, window != nil, bounds.width > 1, bounds.height > 1, metal.drawableSize.width > 0 else { return }
        guard room.wait(timeout: .now()) == .success else { missed = true; return }
        guard let drawable = metal.nextDrawable() else { room.signal(); missed = true; return }
        missed = false
        var sent = false
        let shown = BookTableRenderer.shared.draw(book, part: bounds, into: drawable.texture) { [weak self, room] buffer in
            sent = true
            buffer.present(drawable)
            // (Once it has been on the screen, or left out: until then the
            // layer has not got it back, and asking for another waits.)
            drawable.addPresentedHandler { _ in
                room.signal()
                DispatchQueue.main.async { MainActor.assumeIsolated { if self?.missed == true { self?.draw() } } }
            }
        }
        if !sent { room.signal() }
        late = shown != BookShot.number(book.shut)
        // (Nothing else may ask for it again once the book lies still.)
        if late, book.shut <= 0 || book.shut >= 1 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in MainActor.assumeIsolated { if self?.late == true { self?.draw() } } }
        }
    }
}
