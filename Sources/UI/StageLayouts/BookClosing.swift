import simd
import SwiftUI

// MARK: - Book's own player
//
// While Book fills the desktop, the desktop player is the book itself: with
// the pointer resting there, the page creases down the middle, the camera
// swings back round a thick hardback, its pages riffle over and its front
// board comes down on them, and that board is the player. With the
// pointer gone it opens again at the line being sung.
//
// The closing is drawn on the wallpaper (`wlBookClose`, over the page); the
// player's panel comes up over the closed book when it is down, the same board
// in the same place (`BookBoard`).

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
    /// Where the player is up.
    private var player: CGDirectDisplayID?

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
        let next = display.flatMap { pages.contains($0) ? $0 : nil }
        if let display, dressed.contains(display) != (next != nil) {
            if next != nil { dressed.insert(display) } else { dressed.remove(display) }
        }
        arrivedShut = false
        if shut != next { shut = next }
    }
}

/// How far the page's book is shut (0...1), and its front board.
struct BookShut: Equatable {
    var amount = 0.0
    var board: CGImage?

    /// A page closing, and opening (s).
    static let closing = 1.75, opening = 1.2
    /// The opening waits for the player's words to fade off the board.
    static let openingAfter = 0.14
    /// When, from the pointer settling, the player comes up over it: the
    /// board is down but for its last touch.
    static let playerAfter = 1.5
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
    @Environment(\.bookShut) private var shut

    func body(content: Content) -> some View {
        content.modifier(BookClosing(shut: shut.amount, board: shut.board, stage: stage))
    }
}

struct BookClosing: ViewModifier, Animatable {
    var shut: Double
    let board: CGImage?
    let stage: CGSize

    var animatableData: Double {
        get { shut }
        set { shut = newValue }
    }

    func body(content: Content) -> some View {
        content.layerEffect(
            ShaderLibrary.wlBookClose(.float2(stage), .image(board.map { Image(decorative: $0, scale: 2) } ?? Image(systemName: "circle")),
                                      .floatArray(BookPose(shut: shut, stage: stage).floats)),
            maxSampleOffset: CGSize(width: stage.width * 0.6, height: stage.height), isEnabled: shut > 0.0005 && board != nil)
    }
}

/// How the book lies at a moment of its closing, and where it is seen from:
/// what `wlBookClose` draws. In the book's own space x is from the spine, y
/// down the page, z up off the table, in points at its size when shut.
struct BookPose {
    static let page = CGSize(width: 406, height: 552)
    /// A board's thickness, and that of all its pages.
    static let thick = 6.0, block = 96.0
    static let leaves = 16, bits = 5

    /// A leaf in the air: its number, and its curve from the spine (x, z).
    struct Leaf { var number: Int; var curve: [SIMD2<Double>] }

    var zoomed = 1.0, wide = 0.0, crease = 0.0
    var left = 0.0, right = 0.0, cover = Double.pi, hinge = SIMD2(0.0, 0.0)
    var gone = 0, landed = 0, shade = 1.0, highest = 0.0, shadow = 0.0, lift = 0.0
    var zoom = 1.0, pivot = SIMD3(0.0, 0.0, 0.0), eye = SIMD3(0.0, 0.0, 1500.0)
    /// Book to view, by columns.
    var turn = matrix_identity_double3x3
    var reach = 100_000.0, rays = 4
    var air: [Leaf] = []

    init(shut: Double, stage: CGSize) {
        let shut = min(1, max(0, shut))
        zoomed = Double(stage.height / Self.page.height)
        crease = Self.step(0, 0.13, shut)
        wide = Self.mix(Double(stage.width) * 0.5 / zoomed, Double(Self.page.width), Self.ease((shut - 0.04) / 0.26))
        shadow = Self.step(0.02, 0.16, shut)
        rays = shut < 0.02 ? 1 : 4

        // The riffle: slow to start, then all at once.
        let progress = (0..<Self.leaves).map { i -> Double in
            let x = Double(i) / Double(Self.leaves - 1)
            return Self.ease((shut - 0.20 - 0.31 * pow(x, 0.72)) / Self.mix(0.27, 0.17, x))
        }
        gone = progress.filter { $0 > 0 }.count
        landed = progress.filter { $0 >= 1 }.count
        for k in progress where k > 0.45 && k < 1 { shade *= 1 - 0.13 * Self.step(0.45, 0.8, k) }

        // Air in the pages, which the board presses out.
        let down = min(1, max(0, (shut - 0.56) / 0.30)), settling = min(1, max(0, (shut - 0.86) / 0.14))
        let loose = 1 + 0.10 * Self.step(0.15, 0.6, shut) * (1 - Self.step(0, 0.5, settling))
        let half = Self.block * 0.5 * loose, share = 1 / Double(Self.leaves)
        left = half * share * progress.reduce(0) { $0 + 1 - Self.step(0, 0.25, $1) }
        right = half + half * share * progress.reduce(0) { $0 + Self.step(0.75, 1, $1) }

        // The front board: heavy to lift, then falling, then one small bounce.
        let fall = down < 0.5 ? 0.5 * pow(down * 2, 1.7) : 0.5 + 0.5 * pow(down * 2 - 1, 1.5)
        let bounce = 0.075 * abs(sin(settling * .pi * 2)) * pow(1 - settling, 2)
        cover = down <= 0 ? .pi : max(0, .pi * (1 - fall) + (down >= 1 ? bounce : 0))
        hinge = SIMD2(-7 * sin(.pi * fall), Self.mix(Self.thick, Self.thick + right, Self.ease(fall * 1.25)))
        highest = max(hinge.y + Double(DesktopPlayerView.width) * sin(cover), Self.thick + max(left, right)) + Self.thick

        // The leaves in the air, each bent by the air it goes through: the
        // free edge lags, and lifts as it lands.
        for (i, k) in progress.enumerated() where k > 0 && k < 1 {
            let angle = .pi * (1 - k), up = sin(angle)
            var at = SIMD2(0, Self.thick + Self.mix(left, right, k) + 0.4), curve = [at]
            for j in 0..<Self.bits {
                let bend = angle + up * (0.95 * (Double(j) + 0.5) / Double(Self.bits) - 0.28) * Self.mix(1, 0.55, k)
                at += SIMD2(cos(bend), sin(bend)) * (wide / Double(Self.bits))
                curve.append(at)
                highest = max(highest, at.y + 1)
            }
            air.append(Leaf(number: i, curve: curve))
        }

        // The camera: back from the page, round the book, and square to its cover.
        let back = Self.easer((shut - 0.05) / 0.55), round = Self.easer((shut - 0.05) / 0.86)
        let swing = pow(max(0, sin(.pi * Self.ease((shut - 0.05) / 0.83))), 1.3)
        let thud = -0.020 * sin(settling * .pi * 2.5) * pow(1 - settling, 2)
        zoom = pow(zoomed, 1 - back) * (1 - 0.17 * swing + thud)
        lift = 40 * swing
        let pitch = -0.80 * swing, yaw = -0.30 * swing, roll = -0.13 * swing
        let rx = simd_double3x3(columns: (SIMD3(1, 0, 0), SIMD3(0, cos(pitch), -sin(pitch)), SIMD3(0, sin(pitch), cos(pitch))))
        let ry = simd_double3x3(columns: (SIMD3(cos(yaw), 0, sin(yaw)), SIMD3(0, 1, 0), SIMD3(-sin(yaw), 0, cos(yaw))))
        let rz = simd_double3x3(columns: (SIMD3(cos(roll), sin(roll), 0), SIMD3(-sin(roll), cos(roll), 0), SIMD3(0, 0, 1)))
        turn = rz * rx * ry
        pivot = SIMD3(Double(DesktopPlayerView.width) * 0.5 * Self.easer((shut - 0.34) / 0.52), 0,
                      Self.mix(Self.thick + Self.block * 0.5, Self.thick * 2 + Self.block, Self.ease((shut - 0.4) / 0.46)))
        eye = SIMD3(790 * round, 960 * round, 1500)
        if shut >= 0.999 { reach = 420 }
        // Half the work while the pages fly.
        if air.count >= 4 { rays = 2 }
    }

    /// Where a point of the book is on the stage, from its middle.
    func seen(_ point: SIMD3<Double>) -> CGPoint {
        let view = turn * (point - pivot), t = eye.z / (eye.z - view.z)
        return CGPoint(x: (eye.x + (view.x - eye.x) * t) * zoom, y: (eye.y + (view.y - eye.y) * t) * zoom)
    }

    var floats: [Float] {
        var out: [Double] = [zoomed, wide, crease, left, right, cover, hinge.x, hinge.y, Double(gone), Double(landed), shade, highest, shadow, lift, zoom,
                             pivot.x, pivot.y, pivot.z, eye.x, eye.y, eye.z]
        for column in [turn.columns.0, turn.columns.1, turn.columns.2] { out += [column.x, column.y, column.z] }
        out += [reach, Double(rays), Double(air.count)]
        for leaf in air { out.append(Double(leaf.number)); for point in leaf.curve { out += [point.x, point.y] } }
        return (out + [0]).map(Float.init)
    }

    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    private static func ease(_ t: Double) -> Double { let t = min(1, max(0, t)); return t * t * (3 - 2 * t) }
    private static func easer(_ t: Double) -> Double { let t = min(1, max(0, t)); return t * t * t * (t * (t * 6 - 15) + 10) }
    private static func step(_ a: Double, _ b: Double, _ x: Double) -> Double { ease((x - a) / (b - a)) }
}

/// The front board: the cover printed to its edges, melting into the board's
/// own colour at the foot, where the song and the controls are.
struct BookBoard: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    static let radius: CGFloat = 2

    var body: some View {
        ZStack(alignment: .topLeading) {
            PlayerBackdrop(artwork: artwork, palette: palette, open: false)
            if let artwork {
                Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.width)
                    .clipped()
                    .mask { PlayerCoverMelt(whole: true) }
                PlayerFoot(artwork: artwork, palette: palette)
            }
            BookBoardFinish()
        }
        .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
    }

    /// The last one drawn, for every display showing the song.
    @MainActor private static var last: (cover: NSImage?, picture: CGImage)?

    /// The board as a picture, for the page to close with.
    @MainActor
    static func picture(of artwork: NSImage?) -> CGImage? {
        if let last, last.cover === artwork { return last.picture }
        let renderer = ImageRenderer(content: BookBoard(artwork: artwork, palette: ArtworkPalette.of(artwork)))
        renderer.scale = 2
        guard let picture = renderer.cgImage else { return nil }
        last = (artwork, picture)
        return picture
    }
}

/// What makes the player's card a printed board: the paper's tooth through the
/// ink, the groove it hinges on, and light across it.
struct BookBoardFinish: View {
    var body: some View {
        ZStack(alignment: .leading) {
            if let scan = BookPaper.scan {
                scan.resizable().aspectRatio(contentMode: .fill)
                    .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height).clipped()
                    .blendMode(.softLight).opacity(0.34)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0), .init(color: .white.opacity(0.13), location: 0.16),
                                   .init(color: .white.opacity(0.02), location: 0.46), .init(color: .black.opacity(0.30), location: 0.68),
                                   .init(color: .black.opacity(0.22), location: 0.78), .init(color: .white.opacity(0.13), location: 0.90),
                                   .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 30)
            LinearGradient(stops: [.init(color: .white.opacity(0.13), location: 0), .init(color: .clear, location: 0.34),
                                   .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.14), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The shut book under the player where no page lies closed on the wallpaper
/// (Reduce Motion, or between two songs): its boards, its pages and its shadow.
struct BookBlock: View {
    let board: CGImage?
    private static let room = CGSize(width: 780, height: 780)

    var body: some View {
        Color.black.opacity(0.004)
            .frame(width: Self.room.width, height: Self.room.height)
            .modifier(BookClosing(shut: 1, board: board, stage: Self.room))
            .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
