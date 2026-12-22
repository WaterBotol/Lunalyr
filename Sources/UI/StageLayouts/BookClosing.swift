import SwiftUI

// MARK: - Book's own player
//
// While Book fills the desktop, the desktop player is the book itself: with
// the pointer resting there, the page creases down the middle, the camera
// draws back and the book closes, and its front board is the player. With the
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
    static let closing = 1.05, opening = 0.85
    /// The opening waits for the player's words to fade off the board.
    static let openingAfter = 0.14
    /// When, from the pointer settling, the player comes up over it: the
    /// board is down but for its last touch.
    static let playerAfter = 0.86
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
            ShaderLibrary.wlBookClose(.float2(stage), .float(min(1, max(0, shut))),
                                      .float2(DesktopPlayerView.width, DesktopPlayerView.height),
                                      .image(board.map { Image(decorative: $0, scale: 2) } ?? Image(systemName: "circle"))),
            // (No point of the page moves further than to the middle.)
            maxSampleOffset: CGSize(width: stage.width * 0.5, height: stage.height * 0.35), isEnabled: shut > 0.0005 && board != nil)
    }
}

/// The front board: the cover printed to its edges, melting into the board's
/// own colour at the foot, where the song and the controls are.
struct BookBoard: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    static let radius: CGFloat = 6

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

/// The edges of the pages under the board, and the book's shadow.
struct BookBlock: View {
    var body: some View {
        Canvas { context, size in
            let box = CGRect(x: 0, y: 0, width: DesktopPlayerView.width, height: DesktopPlayerView.height)
            context.fill(Path(roundedRect: box.offsetBy(dx: 5, dy: 6), cornerRadius: 4), with: .color(Color(red: 0.77, green: 0.745, blue: 0.695)))
            for step in 0..<3 {
                let out = CGFloat(step) * 1.75 + 1
                context.stroke(Path(roundedRect: box.offsetBy(dx: out * 0.85, dy: out), cornerRadius: 5),
                               with: .color(Color(red: 0.90, green: 0.875, blue: 0.82)), lineWidth: 0.8)
            }
        }
        .frame(width: DesktopPlayerView.width + 8, height: DesktopPlayerView.height + 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
