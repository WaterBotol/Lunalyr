import AppKit
import SwiftUI

private typealias P = LunalyrDesign.Player

// MARK: - The desktop player's styles
//
// One player, three cards. What it does is the same in each: the seek bar,
// the controls, search, the queue and the swipes (`DesktopPlayerView`).

enum PlayerStyle: String, CaseIterable, Identifiable {
    /// The cover fills the card and melts into its own colours at the foot.
    case standard
    /// The front board of a clothbound book, the cover let into it.
    case book
    /// A small pane of dark glass, the cover beside the song.
    case glass

    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: "Standard"
        case .book: "Book"
        case .glass: "Glass"
        }
    }
    var caption: String {
        switch self {
        case .standard: "The album cover fills the card."
        case .book: "A clothbound book in the album\u{2019}s colour, its cover set into the cloth."
        case .glass: "A small glass panel that your wallpaper shows through."
        }
    }

    /// The card. Search and the queue have the whole height in every style.
    func height(open: Bool) -> CGFloat { self == .glass && !open ? 246 : DesktopPlayerView.height }
    var radius: CGFloat { self == .book ? 4 : DesktopPlayerView.radius }
    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: self == .book ? .circular : .continuous) }
    /// The next songs' covers stand behind the standard card only: a book
    /// has none on top of it, and glass would show them through.
    var stacks: Bool { self == .standard }

    /// The cover beside the song on glass.
    static let glassCover: CGFloat = 96
}

private struct PlayerStyleKey: EnvironmentKey { static let defaultValue = PlayerStyle.standard }
extension EnvironmentValues {
    var playerStyle: PlayerStyle {
        get { self[PlayerStyleKey.self] }
        set { self[PlayerStyleKey.self] = newValue }
    }
}

// MARK: - Book

/// The front boards, painted off the main thread (some forty milliseconds
/// each). The last song's stays until this one's is there.
@MainActor
final class PlayerBoards: ObservableObject {
    static let shared = PlayerBoards()
    private var made: [(cover: NSImage?, picture: CGImage)] = []
    private var making: [(cover: NSImage?, task: Task<CGImage?, Never>)] = []
    @Published private var count = 0
    private static let kept = 5

    func board(of artwork: NSImage?) -> CGImage? { made.first { $0.cover === artwork }?.picture }
    /// The one painted last, whoever's it is.
    var latest: CGImage? { made.first?.picture }

    @discardableResult
    func prepare(_ artwork: NSImage?) async -> CGImage? {
        if let index = made.firstIndex(where: { $0.cover === artwork }) { return made[index].picture }
        let task: Task<CGImage?, Never>
        if let under = making.first(where: { $0.cover === artwork }) { task = under.task } else {
            let cover = BookCover(palette: .of(artwork))
            task = Task.detached(priority: .userInitiated) { cover.picture(artwork: artwork) }
            making.append((artwork, task))
        }
        let picture = await task.value
        making.removeAll { $0.cover === artwork }
        if let picture, board(of: artwork) == nil {
            made = [(artwork, picture)] + made.prefix(Self.kept - 1)
            count += 1
        }
        return picture
    }

    func forget() { made = [] }
}

/// The book's front board under the type. `open`: search or the queue is on
/// a plain sheet of its cloth.
struct PlayerBookGround: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    var open = false
    /// A picture's own board, painted already.
    var board: CGImage? = nil
    @ObservedObject private var boards = PlayerBoards.shared
    @Environment(\.playerPreview) private var preview

    var body: some View {
        let cover = BookCover(palette: palette), cloth = cover.cloth.scaled(0.62).color
        // (A picture can't wait for it.)
        let picture = board ?? boards.board(of: artwork) ?? (preview == nil ? boards.latest : cover.picture(artwork: artwork))
        ZStack {
            cloth
            if let picture {
                Image(decorative: picture, scale: CGFloat(BookCover.scale)).resizable()
                    .overlay { cloth.opacity(open ? 0.975 : 0) }
                    .id(ObjectIdentifier(picture))
                    .transition(.opacity)
            }
        }
        .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
        .animation(LunalyrDesign.Motion.emphasised, value: picture.map(ObjectIdentifier.init))
        .task(id: artwork.map(ObjectIdentifier.init)) { if preview == nil, board == nil { await boards.prepare(artwork) } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What shows of the book under its front board from straight above: the
/// pages' foot and the back board, and the shadow they lie in.
struct PlayerBookBody: View {
    let palette: ArtworkPalette

    var body: some View {
        let cloth = BookCover(palette: palette).cloth, width = DesktopPlayerView.width, height = DesktopPlayerView.height
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 4).fill(cloth.scaled(0.42).color)
                .frame(width: width, height: height).offset(y: 9)
                .shadow(color: .black.opacity(0.38), radius: 5, y: 4)
                .shadow(color: .black.opacity(0.42), radius: 34, y: 22)
            // Sheet on sheet, in the shade of the board over them.
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.80, green: 0.76, blue: 0.67)))
                for k in 0..<7 {
                    let y = CGFloat(k) + 0.5
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.4)), with: .color(.black.opacity(k % 2 == 0 ? 0.20 : 0.10)))
                }
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [.black.opacity(0.55), .black.opacity(0.10)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            .frame(width: width - 16, height: 7)
            .offset(x: 4, y: height)
        }
        .frame(width: width, height: height, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Glass

/// Dark glass over whatever is behind the player's window, with a little of
/// the album's shade in it, so white type reads on it over any wallpaper.
struct PlayerGlassGround: View {
    let palette: ArtworkPalette
    /// Deeper under a list.
    var open = false
    @Environment(\.playerLook) private var look
    @Environment(\.playerPreview) private var preview

    /// How much of the album's deep shade is in the glass.
    static func shade(open: Bool, increaseContrast: Bool) -> Double { open ? 0.80 : increaseContrast ? 0.76 : 0.62 }

    var body: some View {
        ZStack {
            if look.reduceTransparency {
                Color(white: 0.10)
            } else if let backdrop = preview?.backdrop {
                // An image can't draw the system's material: its like.
                GeometryReader { space in
                    let at = space.frame(in: .named(PlayerPreview.space))
                    backdrop.offset(x: -at.minX, y: -at.minY)
                }
                .blur(radius: 30, opaque: true)
                .overlay(Color(white: 0.12).opacity(0.62))
                .clipped()
            } else {
                PlayerGlass(radius: PlayerStyle.glass.radius)
            }
            palette.deepColor.opacity(look.reduceTransparency ? 0.5 : Self.shade(open: open, increaseContrast: look.increaseContrast))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The system's own dark glass, looking through the window.
private struct PlayerGlass: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Lunalyr is hardly ever the app in front.
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        // (Only its own mask cuts what is seen through the window.)
        let side = 2 * radius + 1
        let mask = NSImage(size: CGSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The shadow round a pane of glass, and none under it.
struct PlayerGlassShadow: View {
    var body: some View {
        let shape = PlayerStyle.glass.shape
        shape.fill(.black)
            .shadow(color: P.Shadow.cardColor, radius: P.Shadow.cardRadius, y: P.Shadow.cardY)
            .overlay { shape.fill(.black).blendMode(.destinationOut) }
            .compositingGroup()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
