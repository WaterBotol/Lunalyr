import simd
import SwiftUI

// MARK: - Book's own player
//
// While Book fills the desktop, the desktop player is the book itself: with
// the pointer resting there, the camera draws up from the page over the open
// book, leans back to see it close, and comes to rest straight over its front
// board, and that board is the player. With the pointer gone it opens again
// at the line being sung.
//
// The closing is drawn on the wallpaper: the page gives way (`wlBookDraws`)
// to a film of a real book closing (`BookFilm`), on the album's desk and in
// its cloth (`BookTable`). The player's panel comes up over the shut book when
// it is down, the same picture in the same place (`BookBoard.shut`).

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
    /// Counts the front boards painted aside, for the player's card to take the new one.
    @Published var boards = 0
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
    /// It is on its way shut, or open again.
    var closing = true
    var board: CGImage?
    var desk = BookAtmosphere.noir

    /// A page closing, and opening (s).
    static let closes = 3.4, opens = 2.0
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
        content.modifier(BookClosing(shut: shut.amount, closing: shut.closing, board: shut.board, desk: shut.desk, stage: stage, strip: strip?.displayID))
    }
}

struct BookClosing: ViewModifier, Animatable {
    var shut: Double
    var closing = true
    let board: CGImage?
    var desk = BookAtmosphere.noir
    let stage: CGSize
    /// Whose menu-bar strip follows it.
    var strip: CGDirectDisplayID? = nil

    var animatableData: Double {
        get { shut }
        set { shut = newValue }
    }

    func body(content: Content) -> some View {
        let on = shut > 0.0005 && board != nil, reads = !on || BookShot.readsPage(shut)
        // Past its first moments the page is not drawn at all.
        content.opacity(reads ? 1 : 0)
            .layerEffect(ShaderLibrary.wlBookDraws(.float2(stage), .float(Self.scale(shut)), .float(Self.fade(shut)), .float(16 * Self.goes(shut))),
                         maxSampleOffset: CGSize(width: stage.width * 0.5, height: stage.height * 0.5), isEnabled: on && reads)
            .background(alignment: .topLeading) {
                if on, let board {
                    BookTable(book: BookOnTable(shut: shut, closing: closing, board: board, atmosphere: desk, stage: stage))
                        .frame(width: stage.width, height: stage.height)
                }
            }
            .background { if let strip { MenuBarBookFeed(displayID: strip, shut: shut).frame(width: 0, height: 0) } }
    }

    /// The page as the eye draws away from it: its type, set for a close-up,
    /// comes down to about a book's own as it goes.
    static func scale(_ shut: Double) -> Double {
        let near = BookShot.all.isEmpty ? 1 : BookShot.all[BookShot.number(shut)].near, t = min(1, max(0, shut / BookShot.page))
        return near * (1 - 0.42 * t * t * (3 - 2 * t))
    }
    /// One gives way to the other as a lens pulls focus: the page goes soft,
    /// and the book's own print comes sharp out of the blur. (Both sharp, one
    /// text showed through the other.)
    static func goes(_ shut: Double) -> Double {
        let t = min(1, max(0, shut / BookShot.page / 0.62))
        return t * t * (3 - 2 * t)
    }
    static func fade(_ shut: Double) -> Double {
        let t = min(1, max(0, (shut / BookShot.page - 0.34) / 0.5))
        return 1 - t * t * (3 - 2 * t)
    }
    /// How far out of focus the film is, in points.
    static func soft(_ shut: Double) -> Double {
        let t = min(1, max(0, (shut / BookShot.page - 0.62) / 0.75))
        return 15 * (1 - t * t * (3 - 2 * t))
    }
}

/// The shut book on its desk where no page closed: under Reduce Motion, and
/// between two songs. Or at any moment of a closing once the page has given
/// way, and only the top of the stage, for the strip over the menu bar.
struct BookAtRest: View {
    let board: CGImage?
    let desk: BookAtmosphere
    let stage: CGSize
    var shut = 1.0
    var closing = true
    var top: CGFloat? = nil

    var body: some View {
        Group {
            if let board { BookTable(book: BookOnTable(shut: shut, closing: closing, board: board, atmosphere: desk, stage: stage)) } else { Color.clear }
        }
        .frame(width: stage.width, height: min(stage.height, top ?? .infinity))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The front board (`BookCover`): bookcloth in the album's colour with a
/// design stamped into it, and the cover let into the design.
@MainActor
enum BookBoard {
    static let radius: CGFloat = 2
    /// The last one drawn, for every display showing the song; and lit, once asked for.
    private static var last: (cover: NSImage?, plain: CGImage)?
    private static var lit: (plain: CGImage, picture: CGImage)?

    static func desk(for artwork: NSImage?) -> BookAtmosphere { BookAtmosphere(.of(artwork)) }

    /// The board, unlit, for the book to close with.
    static func picture(of artwork: NSImage?) -> CGImage? {
        if let last, last.cover === artwork { return last.plain }
        guard let plain = BookCover(palette: .of(artwork)).picture(artwork: artwork) else { return nil }
        last = (artwork, plain)
        return plain
    }

    /// The same, drawn off the main thread: painting it takes some forty
    /// milliseconds, just as one song's page gives way to the next's. Nil
    /// if another was asked for meanwhile.
    static func prepared(of artwork: NSImage?) async -> CGImage? {
        if let last, last.cover === artwork { return last.plain }
        // (The page and the player both ask: painted once for the two.)
        let task: Task<CGImage?, Never>
        if let making, making.cover === artwork { task = making.task } else {
            let cover = BookCover(palette: .of(artwork))
            task = Task.detached(priority: .userInitiated) { cover.picture(artwork: artwork) }
            making = (artwork, task)
        }
        let drawn = await task.value
        guard let making, making.cover === artwork, let drawn else { return nil }
        if last?.plain !== drawn { last = (artwork, drawn) }
        return drawn
    }
    private static var making: (cover: NSImage?, task: Task<CGImage?, Never>)?

    /// The board for the player's card: the last song's until this one's has
    /// been painted, off the main thread (`BookOnDesktop.boards`).
    static func shown(of artwork: NSImage?) -> CGImage? {
        guard let lit, last?.cover !== artwork || last?.plain !== lit.plain else { return shut(of: artwork) }
        if let last, last.cover === artwork { return shut(of: artwork) }
        Task {
            guard let plain = await prepared(of: artwork) else { return }
            await BookTableRenderer.shared.prepare(board: plain)
            BookOnDesktop.shared.boards += 1
        }
        return lit.picture
    }

    /// The board shut on its desk, for the player's card.
    static func shut(of artwork: NSImage?) -> CGImage? {
        guard let plain = picture(of: artwork) else { return nil }
        if let lit, lit.plain === plain { return lit.picture }
        let stage = CGSize(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
        guard let picture = BookTableRenderer.shared.picture(BookOnTable(board: plain, atmosphere: desk(for: artwork), stage: stage),
                                                             part: CGRect(origin: .zero, size: stage), scale: 2) else { return nil }
        lit = (plain, picture)
        return picture
    }

    static func forget() { last = nil; lit = nil; making = nil }
}
