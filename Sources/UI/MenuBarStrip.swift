import AppKit
import MetalKit
import SwiftUI

// MARK: - The wallpaper's top strip, shown over the menu bar
//
// The strip is a second window (`MenuBarCoverController`), and a view can
// only be in one. So the wallpaper hands its strip over every time it draws:
// `MenuBarStripFeed`, inside its frame clock, carries the same background
// layers with the same colours, phases and crossfade, laid out at the full
// screen size and cut to the strip. Nothing in the strip has a state or a
// clock of its own, so the two can't drift apart.
//
// - Colour fields, patterns, gradients and pictures are drawn again (the
//   field at its own small pixel budget, a pattern only in the strip).
// - Looping videos (animated covers, imported videos) get a second layer on
//   the same muted player (`SharedVideoPlayers`): one decoder.
// - Effects and the native visualisers are not drawn twice: the top rows of
//   each finished frame are copied on the GPU (`WallpaperStripMirror`).
// - A web page or a music video's player can be in one place only: the strip
//   is black there, with a longer fade into the picture (`.black`).
// - The user's own desktop picture is not Lunalyr's to draw: the menu bar
//   stays as it is there (`.none`).

/// How a background layer gets into the strip.
enum MenuBarStripSource: Equatable {
    case redrawn, mirrored, black, none
}

extension NowPlayingView.BackgroundLayer {
    var menuBarStrip: MenuBarStripSource {
        switch self {
        case .motion, .custom, .albumGradient, .generated: return .redrawn
        case .shader: return .mirrored
        case .visualizer(let style, let web):
            return style.webEngine == nil || web == .standIn ? .mirrored : .black
        case .musicVideo, .musicVideoPending, .karaokeDesktopPicture, .karaokeVideos, .karaokeDramas: return .black
        case .desktop: return .none
        }
    }
}

/// Carries the wallpaper's strip to the window over the menu bar, in the
/// same update that draws the wallpaper.
struct MenuBarStripFeed: NSViewRepresentable {
    struct Strip {
        /// Every layer on screen can be shown in the strip.
        var available: Bool
        /// The fade into the wallpaper below the menu bar (`MenuBarCoverMotion`).
        var tail: CGFloat
        var content: AnyView

        /// Above the chat screen's sidebar and header its window is black,
        /// and ends sharply at the header.
        static var chat: Strip { Strip(available: true, tail: 0, content: AnyView(Color.black)) }

        /// A strip of these layers' own top can fade out anywhere: it is the
        /// same picture below. Black needs a longer, softer way down, and
        /// keeps it until a crossfade has left no black behind.
        static func tail(for sources: [MenuBarStripSource]) -> CGFloat {
            sources.contains(.black) ? MenuBarCoverMotion.blackTail : MenuBarCoverMotion.tail
        }
    }

    let displayID: CGDirectDisplayID
    let strip: Strip

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        MenuBarCoverState.shared.receiver?(strip, displayID)
    }
}

/// The top of the Book page on the wallpaper, for the same window: over the
/// wallpaper's own strip, which a page covers. With the album's colours there
/// the page ended in a coloured band under the menu bar (the owner, 23 Dec
/// 2026: "better hide the menu bar"). Handed over in the same update that
/// draws the page, as the wallpaper's strip is.
struct MenuBarPageFeed: NSViewRepresentable {
    /// What the wallpaper asks its lyrics for.
    struct Request: Equatable {
        let displayID: CGDirectDisplayID
        /// How much of the page's top.
        var height: CGFloat
        /// The page is closing into its book, or opening from it.
        var whole = false
        /// Out of focus under a player that is not a book (`PlayerHoverFocus`).
        var dimmed = false
    }

    let displayID: CGDirectDisplayID
    /// Nil with no page up.
    let page: AnyView?

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.displayID = displayID
        MenuBarCoverState.shared.pageReceiver?(page, displayID)
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        guard let id = coordinator.displayID else { return }
        MenuBarCoverState.shared.pageReceiver?(nil, id)
    }

    final class Coordinator { var displayID: CGDirectDisplayID? }
}

private struct MenuBarPageKey: EnvironmentKey { static let defaultValue: MenuBarPageFeed.Request? = nil }
extension EnvironmentValues {
    /// The strip over this display's menu bar wants the page's top.
    var menuBarPage: MenuBarPageFeed.Request? {
        get { self[MenuBarPageKey.self] }
        set { self[MenuBarPageKey.self] = newValue }
    }
}

/// How far each display's book is shut, for the strip's copy of the page.
/// In another window, a closing of its own ran beside the wallpaper's and
/// not with it (the owner, 23 Dec 2026: it "doesnt work well with the book
/// desktop player animation"): the wallpaper says, frame by frame, how far
/// its own has come (`MenuBarBookFeed`).
@MainActor
final class MenuBarBook: ObservableObject {
    static let shared = MenuBarBook()
    @Published private(set) var shut: [CGDirectDisplayID: Double] = [:]

    func follow(_ amount: Double, on display: CGDirectDisplayID) {
        if shut[display] != amount { shut[display] = amount }
    }
}

/// Inside the wallpaper's closing (`BookClosing`), which draws every frame.
struct MenuBarBookFeed: NSViewRepresentable {
    let displayID: CGDirectDisplayID
    let shut: Double

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { MenuBarBook.shared.follow(shut, on: displayID) }
    }
}

/// A page in the strip, closing as the wallpaper's does.
struct MenuBarPage: View {
    let displayID: CGDirectDisplayID
    let shut: BookShut
    var dimmed = false
    var stage = CGSize.zero
    /// How much of the stage's top the strip shows.
    var reach: CGFloat = 0
    let page: AnyView
    @ObservedObject private var book = MenuBarBook.shared

    var body: some View {
        let amount = book.shut[displayID] ?? 0, past = shut.board != nil && amount > 0.0005 && !BookShot.readsPage(amount)
        ZStack(alignment: .top) {
            // Kept for the opening: setting it afresh took a quarter of a second.
            page.environment(\.bookShut, BookShut(amount: past ? 0 : amount, closing: shut.closing, board: shut.board, desk: shut.desk))
                .opacity(past ? 0 : 1)
            // The closing of the whole stage, for a strip of it, took as much
            // from the graphics card as the wallpaper's own.
            if past { BookAtRest(board: shut.board, desk: shut.desk, stage: stage, shut: amount, closing: shut.closing, top: reach) }
        }
            // (From nothing: a page taller than the strip, as one closing is,
            // was set by its middle.)
            .modifier(PlayerHoverFocus(hovered: dimmed, displayID: shut.amount > 0 ? nil : displayID))
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

/// One surface's frames, for the strip: the wallpaper's renderer copies the
/// top rows of each frame it presents into the strip's own layer.
@MainActor
final class WallpaperStripMirror {
    weak var surface: WallpaperStripSurface?
    private(set) var hasFrame = false
    /// Draws the wallpaper's surface again as it is.
    var redraw: (@MainActor () -> Void)?
    private let inFlight = DispatchSemaphore(value: 2)

    func attach(_ surface: WallpaperStripSurface) {
        guard self.surface !== surface else { return }
        self.surface = surface
        hasFrame = false
        // A paused wallpaper presents nothing for the strip to copy: it
        // draws its still frame once more. Not from inside SwiftUI's update.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.hasFrame else { return }
                self.redraw?()
            }
        }
    }

    /// How many of a frame's rows reach `visible` points down a view of
    /// `viewHeight`: one more, so the strip's last line is blended between
    /// rows just as the wallpaper's is.
    nonisolated static func rows(frameHeight: Int, viewHeight: CGFloat, visible: CGFloat) -> Int {
        guard frameHeight > 0, viewHeight > 0, visible > 0 else { return 0 }
        let reach = (visible * CGFloat(frameHeight) / viewHeight).rounded(.up)
        return min(frameHeight, Int(reach) + 1)
    }

    /// Copies the strip of `frame`, the drawable `command` has just drawn
    /// and is about to present, and presents it with the same buffer.
    func copy(_ frame: MTLTexture, of view: MTKView, on command: MTLCommandBuffer) {
        guard let surface, surface.window != nil, inFlight.wait(timeout: .now()) == .success else { return }
        let rows = Self.rows(frameHeight: frame.height, viewHeight: view.bounds.height, visible: surface.visible)
        guard rows > 0, let target = surface.drawable(like: frame, rows: rows, of: view),
              let blit = command.makeBlitCommandEncoder() else { inFlight.signal(); return }
        Self.encode(frame, to: target.texture, rows: rows, on: blit)
        blit.endEncoding()
        let semaphore = inFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.present(target)
        hasFrame = true
    }

    nonisolated static func encode(_ frame: MTLTexture, to target: MTLTexture, rows: Int, on blit: MTLBlitCommandEncoder) {
        let origin = MTLOrigin(x: 0, y: 0, z: 0)
        blit.copy(from: frame, sourceSlice: 0, sourceLevel: 0, sourceOrigin: origin,
                  sourceSize: MTLSize(width: frame.width, height: rows, depth: 1),
                  to: target, destinationSlice: 0, destinationLevel: 0, destinationOrigin: origin)
    }
}

/// The mirrors of the layers on screen, one per layer, so each side of a
/// crossfade keeps its own.
@MainActor
final class WallpaperStripMirrors {
    private var mirrors: [NowPlayingView.BackgroundLayer: WallpaperStripMirror] = [:]

    func mirror(for layer: NowPlayingView.BackgroundLayer) -> WallpaperStripMirror {
        if let known = mirrors[layer] { return known }
        let made = WallpaperStripMirror()
        mirrors[layer] = made
        return made
    }

    /// Lets go of those no longer drawn.
    func keep(_ layers: [NowPlayingView.BackgroundLayer]) {
        guard !mirrors.isEmpty else { return }
        mirrors = mirrors.filter { layers.contains($0.key) }
    }
}

/// Shows a mirrored surface, laid out like the surface itself.
struct WallpaperStripSurfaceView: NSViewRepresentable {
    let mirror: WallpaperStripMirror
    /// The strip's height.
    let visible: CGFloat

    func makeNSView(context: Context) -> WallpaperStripSurface { WallpaperStripSurface() }
    func updateNSView(_ view: WallpaperStripSurface, context: Context) {
        view.visible = visible
        mirror.attach(view)
    }
}

final class WallpaperStripSurface: NSView {
    var visible: CGFloat = 0
    private let metal = CAMetalLayer()
    /// The strip's rows, in points: the same rows, as tall as in the wallpaper.
    private var shown: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        let host = CALayer()
        layer = host
        wantsLayer = true
        metal.isOpaque = true
        metal.magnificationFilter = .linear
        // The copy writes to it.
        metal.framebufferOnly = false
        host.addSublayer(metal)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a nib") }

    func drawable(like frame: MTLTexture, rows: Int, of view: MTKView) -> CAMetalDrawable? {
        if metal.device !== frame.device { metal.device = frame.device }
        if metal.pixelFormat != frame.pixelFormat { metal.pixelFormat = frame.pixelFormat }
        if metal.colorspace !== view.colorspace { metal.colorspace = view.colorspace }
        let size = CGSize(width: frame.width, height: rows)
        if metal.drawableSize != size { metal.drawableSize = size }
        let height = CGFloat(rows) * view.bounds.height / CGFloat(frame.height)
        if height != shown { shown = height; place() }
        return metal.nextDrawable()
    }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.frame = CGRect(x: 0, y: bounds.height - shown, width: bounds.width, height: shown)
        CATransaction.commit()
    }
}
