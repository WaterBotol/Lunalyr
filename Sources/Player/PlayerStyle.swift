import AppKit
import SwiftUI

private typealias P = LunalyrDesign.Player

// MARK: - The desktop player's styles
//
// One card in every style: the same size, shape, stack, light and controls
// (the owner, 24 Dec 2026: "it should be the same as standard and only
// visually slightly different like edges or layout"). What differs is the
// edge, the type and where the cover lies.

enum PlayerStyle: String, CaseIterable, Identifiable {
    /// The cover fills the card and melts into its own colours at the foot.
    case standard
    /// The same, bound: a border of cloth with foil stamped on it, Book's
    /// type in the middle under an ornament, and a weave in the ground.
    case book
    /// The cover whole, in a paper mount of its own colours.
    case framed

    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: "Standard"
        case .book: "Book"
        case .framed: "Framed"
        }
    }
    var caption: String {
        switch self {
        case .standard: "The album cover fills the card."
        case .book: "The same card bound in cloth, with gold foil and book lettering."
        case .framed: "The whole album cover in a paper mount, with the song under it."
        }
    }

    /// The style chosen, else the one that goes with the layout: Book's own
    /// over Book (the owner, 24 Dec 2026: "book should be book's default"),
    /// Framed over the others ("framed desktop player should be defaulted").
    static func shown(chosen: PlayerStyle?, layout: LyricComposition?) -> PlayerStyle {
        chosen ?? (layout == .book ? .book : .framed)
    }

    /// The layout of the lyrics on a display's wallpaper; nil with none there,
    /// in Karaoke, or with the layouts mixed.
    @MainActor static func layout(on displayID: CGDirectDisplayID) -> LyricComposition? {
        let display = FloatingFrame.cachedKey(displayID)
        guard !LunalyrExtras.shared.karaoke, FloatingLyricsOptions.shared.choice(for: display).onDesktop else { return nil }
        return LyricStyles.shared.style(for: .desktop, display: display).settings.lyricComposition
    }

    /// The cover fills the card's top and melts away.
    var melts: Bool { self != .framed }

    /// The framed cover: as wide as the column, its margin the same at the
    /// top as at the sides.
    static let framedCover = DesktopPlayerView.column
    static let framedRadius: CGFloat = P.Radius.card - 14

    /// How deep the ground under a framed cover is over the blurred one.
    static let framedGround = 0.98

    // Under the framed cover there is a little less room for the song.
    var songGap: CGFloat { self == .framed ? 6 : 10 }
    var controlsGap: CGFloat { self == .framed ? 2 : 6 }
    /// How far the controls come down into the card's lower margin.
    var foot: CGFloat { self == .framed ? 10 : 0 }
}

// MARK: - Book

/// The panel inside Book's border: a rectangle whose corners are cut away in
/// a curve, as they are stamped on a binding.
struct PlayerBoardPanel: InsettableShape {
    /// The border's width, and how far the corners are cut.
    static let border: CGFloat = 14, cut: CGFloat = 17
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> PlayerBoardPanel { PlayerBoardPanel(inset: inset + amount) }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: Self.border + inset, dy: Self.border + inset), c = Self.cut
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX, y: r.minY), radius: c, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addArc(center: CGPoint(x: r.maxX, y: r.maxY), radius: c, startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX, y: r.maxY), radius: c, startAngle: .degrees(0), endAngle: .degrees(270), clockwise: true)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addArc(center: CGPoint(x: r.minX, y: r.minY), radius: c, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// Four petals about a point: stamped in Book's corners and over the title.
private struct PlayerPetals: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        var p = Path()
        for k in 0..<4 {
            let a = CGFloat(k) * .pi / 2, tip = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            let side = CGPoint(x: -sin(a) * r * 0.42, y: cos(a) * r * 0.42), half = CGPoint(x: c.x + r * 0.5 * cos(a), y: c.y + r * 0.5 * sin(a))
            p.move(to: c)
            p.addQuadCurve(to: tip, control: CGPoint(x: half.x + side.x, y: half.y + side.y))
            p.addQuadCurve(to: c, control: CGPoint(x: half.x - side.x, y: half.y - side.y))
        }
        return p
    }
}

/// Book's binding, over the card and inside its shape: cloth round the edge,
/// and the foil stamped on it, which answers the light where the pointer is.
struct PlayerBinding: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    @ObservedObject var pointer: PlayerPointer

    var body: some View {
        ZStack {
            cloth
            foil
        }
        .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var cloth: some View {
        ZStack {
            // The border stands a little proud: its shadow on the panel.
            PlayerInnerShadow(shape: PlayerBoardPanel(), depth: 5, drop: 1)
            ZStack {
                PlayerGround(artwork: artwork, palette: palette).brightness(0.05)
                PlayerWeave(everywhere: true)
                LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .mask {
                Rectangle().overlay { PlayerBoardPanel().fill(.black).blendMode(.destinationOut) }.compositingGroup()
            }
        }
    }

    private var foil: some View {
        let at = pointer.at ?? CGPoint(x: -0.4, y: -0.6), shine = Self.shine(palette, at: at)
        return ZStack {
            // Pressed in: a dark lip over it and a light one under.
            stamp(Color.black.opacity(0.5)).offset(y: -0.8)
            stamp(Color.white.opacity(0.14)).offset(y: 0.8)
            stamp(shine)
        }
        .animation(.spring(response: 0.55, dampingFraction: 1), value: at)
    }

    private func stamp(_ ink: some ShapeStyle) -> some View {
        ZStack {
            PlayerBoardPanel().stroke(ink, lineWidth: 1.5)
            PlayerBoardPanel(inset: 4).stroke(ink, lineWidth: 0.6)
            ForEach(0..<4, id: \.self) { k in
                PlayerPetals().fill(ink).frame(width: 11, height: 11)
                    .position(x: k % 2 == 0 ? 19.5 : DesktopPlayerView.width - 19.5, y: k < 2 ? 19.5 : DesktopPlayerView.height - 19.5)
            }
        }
    }

    /// Pale gold, with a little of the album in it.
    static func colour(_ palette: ArtworkPalette) -> ArtworkPalette.RGB {
        let gold = ArtworkPalette.RGB(0.93, 0.79, 0.55)
        return palette.fromArtwork ? gold.mixed(with: .hsb(palette.accent.hsb.hue, 0.22, 1), 0.2) : .init(0.86, 0.86, 0.89)
    }

    /// Foil is bright where it faces the light and dull away from it.
    static func shine(_ palette: ArtworkPalette, at: CGPoint) -> LinearGradient {
        let foil = colour(palette), bright = foil.mixed(with: .init(1, 1, 1), 0.5).color, dull = foil.scaled(0.62).color
        let lit = min(0.86, max(0.14, 0.5 + (at.x + at.y) * 0.25))
        return LinearGradient(stops: [.init(color: dull, location: 0), .init(color: foil.color, location: lit - 0.13), .init(color: bright, location: lit),
                                      .init(color: foil.color, location: lit + 0.13), .init(color: dull, location: 1)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The shadow an edge drops on what lies inside it: lines of black, each
/// wider and all faint, so nothing is blurred while the card moves.
private struct PlayerInnerShadow<S: InsettableShape>: View {
    let shape: S
    let depth: CGFloat
    let drop: CGFloat

    var body: some View {
        ZStack {
            ForEach(1..<9, id: \.self) { k in shape.stroke(.black.opacity(0.11), lineWidth: depth * 2 * CGFloat(k) / 8) }
        }
        .offset(y: drop)
        .clipShape(shape)
    }
}

/// The ornament over the title: a rule, petals, a rule.
struct PlayerOrnament: View {
    let palette: ArtworkPalette

    var body: some View {
        let foil = PlayerBinding.colour(palette).color
        HStack(spacing: 8) {
            LinearGradient(colors: [foil.opacity(0), foil], startPoint: .leading, endPoint: .trailing).frame(width: 64, height: 0.8)
            PlayerPetals().fill(foil).frame(width: 13, height: 13)
            LinearGradient(colors: [foil, foil.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 64, height: 0.8)
        }
        .accessibilityHidden(true)
    }
}

/// Bookcloth's weave: full in the ground the song is written on, and faint
/// over the cover, as if that were printed on it.
struct PlayerWeave: View {
    var everywhere = false

    var body: some View {
        if let tile = PlayerTexture.weave {
            Image(decorative: tile, scale: 2).resizable(resizingMode: .tile)
                .mask {
                    if everywhere { Color.black } else {
                        LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0.4), .init(color: .black, location: 0.72)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Framed

/// The mount round a framed cover: the grain of its paper.
struct PlayerMount: View {
    var body: some View {
        if let tile = PlayerTexture.paper {
            Image(decorative: tile, scale: 2).resizable(resizingMode: .tile)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The mount's edge cut on a slant round the cover: its pale core, in the
/// shade at the top and lit at the foot, and its shadow on the cover.
struct PlayerBevel: View {
    let palette: ArtworkPalette
    static let width: CGFloat = 3

    var body: some View {
        let side = PlayerStyle.framedCover, out = Self.width
        let core = ArtworkPalette.RGB(0.93, 0.91, 0.86).mixed(with: palette.accent, 0.12)
        let edge = RoundedRectangle(cornerRadius: PlayerStyle.framedRadius, style: .continuous)
        ZStack {
            // The shadow falls on the cover from the edge over it.
            PlayerInnerShadow(shape: edge, depth: 6, drop: 2)
            RoundedRectangle(cornerRadius: PlayerStyle.framedRadius + out, style: .continuous).inset(by: -out)
                .strokeBorder(LinearGradient(stops: [.init(color: core.scaled(0.46).color, location: 0), .init(color: core.scaled(0.62).color, location: 0.45),
                                                     .init(color: core.scaled(0.88).color, location: 0.6), .init(color: core.color, location: 1)],
                                             startPoint: UnitPoint(x: 0.35, y: 0), endPoint: UnitPoint(x: 0.65, y: 1)), lineWidth: out)
        }
        .frame(width: side, height: side)
        .padding(DesktopPlayerView.padding)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Textures

/// Drawn once each, and laid as tiles. Both only darken what is under them,
/// so type on it reads as well as without.
enum PlayerTexture {
    private static func noise(_ a: Int, _ b: Int) -> Double {
        var x = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663); x ^= x >> 13; x = x &* 0x5bd1e995; x ^= x >> 15
        return Double(x & 0xFFFF) / 65535
    }

    /// Threads over and under, some thicker than others, each round.
    static let weave = tile(192) { x, y in
        let over = (x / 3 + y / 3) % 2 == 0, thread = over ? noise(x / 3, 1000) : noise(5000, y / 3), round = over ? x % 3 : y % 3
        return (over ? 0.04 : 0.24) + thread * 0.16 + (round == 2 ? 0.16 : 0)
    }

    /// Heavy paper: soft unevenness, a fine tooth and a few fibres.
    static let paper: CGImage? = {
        let side = 256
        func soft(_ x: Int, _ y: Int, _ cell: Int) -> Double {
            let n = side / cell, u = Double(x % cell) / Double(cell), v = Double(y % cell) / Double(cell), i = x / cell, j = y / cell
            let s: Double = u * u * (3 - 2 * u), t: Double = v * v * (3 - 2 * v)
            func at(_ a: Int, _ b: Int) -> Double { noise((a % n) + cell * 977, b % n) }
            let over: Double = at(i, j) * (1 - s) + at(i + 1, j) * s, under: Double = at(i, j + 1) * (1 - s) + at(i + 1, j + 1) * s
            return over * (1 - t) + under * t
        }
        var fibres = [Double](repeating: 0, count: side * side)
        for k in 0..<90 {
            var x = noise(k, 11) * Double(side), y = noise(k, 23) * Double(side), a = noise(k, 37) * 2 * .pi
            for step in 0..<Int(14 + noise(k, 41) * 26) {
                a += (noise(k, 100 + step) - 0.5) * 0.35; x += cos(a); y += sin(a)
                let i = ((Int(y) % side + side) % side) * side + (Int(x) % side + side) % side
                fibres[i] = max(fibres[i], 0.10 + 0.08 * noise(k, 53))
            }
        }
        return tile(side) { x, y in
            // Lit from the top left: each rise has a shaded side.
            let rise: Double = soft((x + 1) % side, (y + 1) % side, 4) - soft(x, y, 4)
            let tooth: Double = (noise(x, y) - 0.5) * 0.12, uneven: Double = (soft(x, y, 64) - 0.5) * 0.08
            let dark: Double = 0.11 + rise * 0.34 + tooth + uneven + fibres[y * side + x]
            return min(0.5, max(0, dark))
        }
    }()

    /// A tile of black, as dark at each dot as `dark` says (0...1).
    private static func tile(_ side: Int, dark: (_ x: Int, _ y: Int) -> Double) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side { for x in 0..<side { bytes[(y * side + x) * 4 + 3] = UInt8(min(1, max(0, dark(x, y))) * 255) } }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
