import simd
import SwiftUI

// MARK: - Book's own player
//
// While Book fills the desktop, the desktop player is the book itself: with
// the pointer resting there, the page creases down the middle, the camera
// draws up over the desk the book lies on, its pages turn over and its front
// board comes down on them, and that board is the player. With the pointer
// gone it opens again at the line being sung.
//
// The closing is drawn on the wallpaper (`wlBookClose`, over the page, over
// the desk's picture); the player's panel comes up over the shut book when it
// is down, the same board in the same place, lit the same way (`BookBoard`).

/// Which displays show Book, and on which its book is shut.
@MainActor
final class BookOnDesktop: ObservableObject {
    static let shared = BookOnDesktop()
    /// Displays whose wallpaper is a Book page now.
    private(set) var pages: Set<CGDirectDisplayID> = []
    /// Where the book is shut, under the player.
    @Published private(set) var shut: CGDirectDisplayID?
    /// The book shut now came up under a player already there (the next
    /// song's page): it has nothing to close from.
    private(set) var arrivedShut = false
    /// Displays whose player is dressed as a book. Settled as it comes up and
    /// kept until the next time, through a song change and as it fades.
    @Published private(set) var dressed: Set<CGDirectDisplayID> = []
    /// Whether the player over a page is the book (`BookPlayerLook`), as it comes up.
    var dresses: () -> Bool = { DesktopOptions.shared.bookPlayer == .book }
    /// Where the player is up.
    @Published private(set) var player: CGDirectDisplayID?

    /// The player is up there as a book: with no page to close, the shut book
    /// and its desk lie there all the same.
    func rests(on display: CGDirectDisplayID) -> Bool { player == display && dressed.contains(display) }

    func setPage(_ on: Bool, on display: CGDirectDisplayID) {
        guard on != pages.contains(display) else { return }
        if on {
            pages.insert(display)
            // Only a player dressed as a book has one under it.
            guard player == display, dressed.contains(display) else { return }
            arrivedShut = true
            shut = display
        } else {
            pages.remove(display)
            // No page to open again: the book simply goes.
            if shut == display { shut = nil }
        }
    }

    /// Called just before the player moves to `display` (nil: goes away).
    func playerMoves(to display: CGDirectDisplayID?) {
        player = display
        let next = display.flatMap { pages.contains($0) && dresses() ? $0 : nil }
        if let display, dressed.contains(display) != (next != nil) {
            if next != nil { dressed.insert(display) } else { dressed.remove(display) }
        }
        arrivedShut = false
        if shut != next { shut = next }
    }
}

/// How far the page's book is shut (0...1), its front board and its desk.
struct BookShut: Equatable {
    var amount = 0.0
    var board: CGImage?
    var desk = BookDesk(atmosphere: .noir)

    /// A page closing, and opening (s).
    static let closing = 3.4, opening = 2.0
    /// The opening waits for the player's words to fade off the board.
    static let openingAfter = 0.14
    /// When, from the pointer settling, the player comes up over it: the
    /// board is down but for its last touch.
    static let playerAfter = 3.0
}

private struct BookShutKey: EnvironmentKey { static let defaultValue = BookShut() }
extension EnvironmentValues {
    var bookShut: BookShut {
        get { self[BookShutKey.self] }
        set { self[BookShutKey.self] = newValue }
    }
}

/// A Book page that closes with `bookShut`.
struct BookCloses: ViewModifier {
    let stage: CGSize
    /// Not a page's paper or ink alone, as it gives way to the next song's.
    var closes = true
    @Environment(\.bookShut) private var shut
    @Environment(\.menuBarPage) private var strip

    @ViewBuilder
    func body(content: Content) -> some View {
        if closes { closing(content) } else { content }
    }

    private func closing(_ content: Content) -> some View {
        content.modifier(BookClosing(shut: shut.amount, board: shut.board, desk: shut.desk, stage: stage, strip: strip?.displayID))
    }
}

struct BookClosing: ViewModifier, Animatable {
    var shut: Double
    let board: CGImage?
    var desk = BookDesk(atmosphere: .noir)
    let stage: CGSize
    /// Whose menu-bar strip follows it.
    var strip: CGDirectDisplayID? = nil
    /// Somebody can see it: its desk's picture is read if need be.
    var seen = true

    var animatableData: Double {
        get { shut }
        set { shut = newValue }
    }

    func body(content: Content) -> some View {
        let on = shut > 0.0005 && board != nil, pose = BookPose(shut: shut, stage: stage)
        // Past its first moments the closing draws its own small print and
        // takes nothing from the page (`wlPageInk`): the page is not drawn.
        content.opacity(on && !pose.readsPage ? 0 : 1).background(Color.black.opacity(on ? 0.004 : 0)).layerEffect(
            ShaderLibrary.wlBookClose(.float2(stage), .image(board.map { Image(decorative: $0, scale: 2) } ?? Image(systemName: "circle")),
                                      .floatArray(desk.floats + pose.floats)),
            maxSampleOffset: CGSize(width: stage.width * 0.6, height: stage.height), isEnabled: on)
            .background(alignment: .top) { if on { BookDeskPicture(picture: seen ? desk.picture : desk.known, pose: pose, stage: stage) } }
            .background { if let strip { MenuBarBookFeed(displayID: strip, shut: shut).frame(width: 0, height: 0) } }
    }
}

/// The shut book on its desk where no page closed: under Reduce Motion, and
/// between two songs. Or at any moment of a closing past `readsPage`, and
/// only the top of the stage, for the strip over the menu bar.
struct BookAtRest: View {
    let board: CGImage?
    let desk: BookDesk
    let stage: CGSize
    var shut = 1.0
    var top: CGFloat? = nil
    /// Not while it waits, unseen, for the player to come up over it: with
    /// every new cover it read its desk's picture, some sixty milliseconds in
    /// one frame, as the songs changed.
    var seen = true

    var body: some View {
        Color.black.opacity(0.004)
            .frame(width: stage.width, height: min(stage.height, top ?? .infinity))
            .modifier(BookClosing(shut: shut, board: board, desk: desk, stage: stage, seen: seen))
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// How the book lies at a moment of its closing, and where it is seen from:
/// what `wlBookClose` draws. In the book's own space x is from the spine, y
/// down the page, z up off the table, in points at its size when shut.
struct BookPose {
    static let page = CGSize(width: 406, height: 552)
    /// A board's thickness, and that of all its pages.
    static let thick = 9.0, block = 122.0
    static let leaves = 9, bits = 8

    /// A leaf in the air: its number, and its curve from the spine (x, z).
    struct Leaf { var number: Int; var curve: [SIMD2<Double>] }

    var zoomed = 1.0, wide = 0.0, crease = 0.0
    /// How much smaller the page's own type has become (`BookPrint`), and how
    /// far from the middle the page on the stage still shows.
    var type = 1.0, close = 1.4
    /// Whether any of the page on the stage still shows.
    var readsPage: Bool { close >= 0.005 || type < 1.0005 }
    static let small = 3.5
    var left = 0.0, right = 0.0, cover = Double.pi, hinge = SIMD2(0.0, 0.0)
    var gone = 0, landed = 0, shade = 1.0, highest = 0.0
    /// How far the desk's light has taken over from the page's own.
    var lit = 0.0
    var zoom = 1.0, pivot = SIMD3(0.0, 0.0, 0.0), eye = SIMD3(0.0, 0.0, 0.0)
    var rays = 4
    var air: [Leaf] = []

    init(shut: Double, stage: CGSize) {
        let shut = min(1, max(0, shut)), board = Double(DesktopPlayerView.width)
        zoomed = Double(stage.height / Self.page.height)
        crease = Self.easer(shut / 0.24)
        wide = Self.mix(Double(stage.width) * 0.5 / zoomed, Double(Self.page.width), Self.ease((shut - 0.02) / 0.24))
        lit = Self.step(0.03, 0.30, shut)
        type = pow(Self.small, Self.easer((shut - 0.01) / 0.23))
        close = 1.4 * (1 - Self.ease((shut - 0.012) / 0.105))
        rays = shut < 0.015 ? 1 : 4

        // The pages, one after another, each taking its time over the top.
        let progress = (0..<Self.leaves).map { i -> Double in
            let x = Double(i) / Double(Self.leaves - 1)
            return Self.turn((shut - 0.15 - 0.27 * x) / 0.27)
        }
        gone = progress.filter { $0 > 0 }.count
        landed = progress.filter { $0 >= 1 }.count
        for k in progress where k > 0.45 && k < 1 { shade *= 1 - 0.10 * Self.step(0.45, 0.8, k) }

        // Air in the pages, which the board presses out.
        let down = min(1, max(0, (shut - 0.585) / 0.30)), settling = min(1, max(0, (shut - 0.885) / 0.115))
        let loose = 1 + 0.07 * Self.step(0.12, 0.5, shut) * (1 - Self.step(0, 0.6, settling))
        let half = Self.block * 0.5 * loose, share = 1 / Double(Self.leaves)
        left = half * share * progress.reduce(0) { $0 + 1 - Self.step(0, 0.25, $1) }
        right = half + half * share * progress.reduce(0) { $0 + Self.step(0.75, 1, $1) }

        // The front board: heavy to lift, then falling, slowed by the air
        // under it, and one small bounce.
        let fall = down < 0.5 ? 0.5 * pow(down * 2, 1.8) : 0.5 + 0.5 * Self.mix(pow(down * 2 - 1, 1.35), Self.ease(down * 2 - 1), 0.35)
        let bounce = 0.030 * abs(sin(settling * .pi * 2)) * pow(1 - settling, 2)
        // One spine holds all the pages: as they go over to the right it
        // stands up beside them, and takes its edge of the front board with
        // it. The other edge stays on the desk until the board is lifted.
        hinge = SIMD2(0, Self.thick + max(0, right - left))
        let slope = asin(min(1, (hinge.y - Self.thick) / board))
        cover = down <= 0 ? .pi + slope : max(0, (.pi + slope) * (1 - fall) + (down >= 1 ? bounce : 0))
        highest = max(hinge.y + board * max(0, sin(cover)), Self.thick + max(left, right)) + Self.thick * 1.5

        // The leaves in the air, each bent by the air it goes through: the
        // free edge lags, and lifts as it lands.
        for (i, k) in progress.enumerated() where k > 0 && k < 1 {
            let angle = (.pi + slope) * (1 - k), up = max(0, sin(angle)), lag = Self.mix(1.15, 0.65, k)
            var at = SIMD2(0, hinge.y + left + 0.4), curve = [at]
            for j in 0..<Self.bits {
                let x = (Double(j) + 0.5) / Double(Self.bits)
                // Stiff at the spine, limp at the free edge.
                let bend = angle + up * lag * (1.05 * pow(x, 1.4) - 0.34)
                at += SIMD2(cos(bend), sin(bend)) * (wide / Double(Self.bits))
                at.y = max(at.y, (at.x < 0 ? hinge.y + left / cos(slope) + at.x * tan(slope) : Self.thick + right) + 0.4)
                curve.append(at)
                highest = max(highest, at.y + 1)
            }
            air.append(Leaf(number: i, curve: curve))
        }

        // The camera hangs over the desk; it draws back from the page and
        // comes over the shut book.
        let back = Self.easer((shut - 0.02) / 0.50), over = Self.easer((shut - 0.36) / 0.50)
        let thud = -0.008 * sin(settling * .pi * 2.5) * pow(1 - settling, 2)
        zoom = pow(zoomed, 1 - back) * (1 - 0.10 * sin(.pi * Self.ease((shut - 0.10) / 0.80)) + thud)
        pivot = SIMD3(board * 0.5 * over, 0, Self.mix(Self.thick + Self.block * 0.5, Self.thick * 2 + Self.block, Self.ease((shut - 0.4) / 0.46)))
        eye = SIMD3(board * 0.5 + BookDesk.eye.x, BookDesk.eye.y, BookDesk.eye.z) - pivot
        // Half the work while the pages fly.
        if air.count >= 3 { rays = 2 }
    }

    /// Where a point of the book is on the stage, from its middle.
    func seen(_ point: SIMD3<Double>) -> CGPoint {
        let view = point - pivot, t = eye.z / (eye.z - view.z)
        return CGPoint(x: (eye.x + (view.x - eye.x) * t) * zoom, y: (eye.y + (view.y - eye.y) * t) * zoom)
    }

    /// Where the desk's picture is, from the stage's middle, and its size.
    /// It is flat, and the eye does not move, so it only slides and grows.
    var desk: (middle: CGPoint, scale: CGFloat) {
        let far = BookDesk.eye.z, face = far - Self.thick * 2 - Self.block
        // The desk under the picture's middle, and a point beside it.
        func seenThere(_ x: Double) -> CGPoint {
            let on = SIMD2(BookDesk.eye.x, BookDesk.eye.y) + (SIMD2(x, 0) - SIMD2(BookDesk.eye.x, BookDesk.eye.y)) * (far / face)
            return seen(SIMD3(on.x + Double(DesktopPlayerView.width) * 0.5, on.y, 0))
        }
        let middle = seenThere(0)
        return (middle, (seenThere(100).x - middle.x) / 100)
    }

    var floats: [Float] {
        var out: [Double] = [zoomed, wide, crease, left, right, cover, hinge.x, hinge.y, Double(gone), Double(landed), shade, highest, lit, zoom,
                             pivot.x, pivot.y, pivot.z, eye.x, eye.y, eye.z, Double(rays), type, close, Double(air.count)]
        for leaf in air { out.append(Double(leaf.number)); for point in leaf.curve { out += [point.x, point.y] } }
        return (out + [0, 0]).map(Float.init)
    }

    /// A page turning: lifted slowly, over, and laid down.
    private static func turn(_ t: Double) -> Double { let t = min(1, max(0, t)); return mix(ease(t), t * t * (2 - t), 0.35) }
    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    private static func ease(_ t: Double) -> Double { let t = min(1, max(0, t)); return t * t * (3 - 2 * t) }
    private static func easer(_ t: Double) -> Double { let t = min(1, max(0, t)); return t * t * t * (t * (t * 6 - 15) + 10) }
    private static func step(_ a: Double, _ b: Double, _ x: Double) -> Double { ease((x - a) / (b - a)) }
}

/// The front board (`BookCover`): bookcloth in the album's colour with a
/// design stamped into it, and the cover let into the design.
@MainActor
enum BookBoard {
    static let radius: CGFloat = 2
    /// The last one drawn, for every display showing the song; and lit, once asked for.
    private static var last: (cover: NSImage?, plain: CGImage)?
    private static var lit: (plain: CGImage, picture: CGImage)?
    private static var sheet: (plain: CGImage, language: BookLanguage, picture: CGImage)?

    private static func plain(of artwork: NSImage?) -> CGImage? {
        if let last, last.cover === artwork { return last.plain }
        guard let plain = BookCover(palette: .of(artwork)).picture(artwork: artwork) else { return nil }
        last = (artwork, plain)
        return plain
    }

    static func desk(for artwork: NSImage?) -> BookDesk { BookDesk(atmosphere: BookAtmosphere(.of(artwork))) }
    /// The board as it is and a page of the book, for it to close with.
    static func picture(of artwork: NSImage?, language: BookLanguage = .english) -> CGImage? {
        guard let plain = plain(of: artwork) else { return nil }
        if let sheet, sheet.plain === plain, sheet.language == language { return sheet.picture }
        guard let page = BookPrint.page(in: language), let picture = BookPrint.sheet(board: plain, page: page) else { return nil }
        sheet = (plain, language, picture)
        return picture
    }

    /// The same, drawn off the main thread: painting it takes some forty
    /// milliseconds, just as one song's page gives way to the next's. Nil
    /// if another was asked for meanwhile.
    static func prepared(of artwork: NSImage?, language: BookLanguage) async -> CGImage? {
        let known = last.flatMap { $0.cover === artwork ? $0.plain : nil }
        if let sheet, let known, sheet.plain === known, sheet.language == language { return sheet.picture }
        asked += 1
        let turn = asked, cover = BookCover(palette: .of(artwork))
        guard let page = BookPrint.page(in: language) else { return nil }
        let drawn = await Task.detached(priority: .utility) { () -> (CGImage, CGImage)? in
            guard let plain = known ?? cover.picture(artwork: artwork), let picture = BookPrint.sheet(board: plain, page: page) else { return nil }
            return (plain, picture)
        }.value
        guard turn == asked, let drawn else { return nil }
        last = (artwork, drawn.0)
        sheet = (drawn.0, language, drawn.1)
        return drawn.1
    }
    private static var asked = 0

    /// The board shut on its desk, for the player's card.
    static func shut(of artwork: NSImage?) -> CGImage? {
        guard let plain = plain(of: artwork) else { return nil }
        if let lit, lit.plain === plain { return lit.picture }
        let eye = BookDesk.eye, face = BookPose.thick * 2 + BookPose.block
        let renderer = ImageRenderer(content: Image(decorative: plain, scale: 2)
            .colorEffect(ShaderLibrary.wlBookBoardLit(.floatArray(desk(for: artwork).floats + [Float(face), Float(eye.x), Float(eye.y), Float(eye.z)]))))
        renderer.scale = 2
        guard let picture = renderer.cgImage else { return nil }
        lit = (plain, picture)
        return picture
    }
}
