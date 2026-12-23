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
    /// The same, bound: a fine line of foil inside the edge, Book's type in
    /// the middle, and a weave in the ground it is on.
    case book
    /// The cover whole, with an even margin round it, on its own colours.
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
        case .book: "The same card with a fine foil line round it and book lettering."
        case .framed: "The whole album cover inside the card, with the song under it."
        }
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

/// The line of foil inside the card's edge, following it: a fine one and a
/// hair inside that.
struct PlayerFoil: View {
    let palette: ArtworkPalette

    /// Pale gold, with a little of the album in it.
    static func colour(_ palette: ArtworkPalette) -> ArtworkPalette.RGB {
        let gold = ArtworkPalette.RGB(0.95, 0.84, 0.64)
        return palette.fromArtwork ? gold.mixed(with: .hsb(palette.accent.hsb.hue, 0.22, 1), 0.3) : .init(0.88, 0.88, 0.90)
    }

    var body: some View {
        let foil = Self.colour(palette).color
        // Brighter where it answers the light from over the top left corner.
        let shine = LinearGradient(stops: [.init(color: foil, location: 0), .init(color: foil.opacity(0.62), location: 0.35),
                                           .init(color: foil.opacity(0.9), location: 0.55), .init(color: foil.opacity(0.55), location: 1)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            line(12).strokeBorder(shine, lineWidth: 1.25)
            line(16).strokeBorder(shine, lineWidth: 0.5)
        }
        // (Pressed in: it reads on a pale cover too.)
        .shadow(color: .black.opacity(0.45), radius: 0.6, y: 0.6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func line(_ inset: CGFloat) -> some InsettableShape {
        RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous).inset(by: inset)
    }
}

/// Bookcloth's weave in the ground the song is written on, gone where the
/// cover is.
struct PlayerWeave: View {
    var open = false

    var body: some View {
        if let tile = Self.tile {
            Image(decorative: tile, scale: 2).resizable(resizingMode: .tile)
                .mask {
                    LinearGradient(stops: [.init(color: .black.opacity(open ? 1 : 0), location: open ? 0 : 0.48), .init(color: .black, location: open ? 0.01 : 0.74)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Threads over and under, some thicker than others: only ever darker
    /// than the ground, so the type on it reads as well as without.
    static let tile: CGImage? = {
        let side = 192
        func noise(_ a: Int, _ b: Int) -> Double {
            var x = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663); x ^= x >> 13; x = x &* 0x5bd1e995; x ^= x >> 15
            return Double(x & 0xFFFF) / 65535
        }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side { for x in 0..<side {
            let over = (x / 3 + y / 3) % 2 == 0, thread = over ? noise(x / 3, 1000) : noise(5000, y / 3), round = over ? x % 3 : y % 3
            let dark = (over ? 0.06 : 0.20) + thread * 0.12 + (round == 2 ? 0.10 : 0)
            bytes[(y * side + x) * 4 + 3] = UInt8(dark * 255)
        } }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }()
}
