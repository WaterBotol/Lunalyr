import AppKit
import SwiftUI

private typealias P = LunalyrDesign.Player

// What gives the desktop player's card its life, all of it from the covers:
// the colours the song is written on, the light over the cover, its glow on
// the wallpaper, and the next songs' covers behind it.

// MARK: - Ground

/// The cover's colours as a ground to write on: where each is on the cover,
/// as vivid as it can be with white type on it still at `deepContrast`.
enum PlayerGroundColours {
    static let side = 5

    /// The cover's colours on a `side` × `side` grid, guarded. Nil for a
    /// cover that can't be read.
    static func grid(pixels: [ArtworkPalette.RGB], deep: ArtworkPalette.RGB) -> [ArtworkPalette.RGB]? {
        guard pixels.count == side * side else { return nil }
        return pixels.map { ArtworkPalette.guarded(vivid($0, deep: deep), contrast: ArtworkPalette.deepContrast) }
    }

    /// A colour of the cover, strong; a grey one leans to the cover's deep shade.
    private static func vivid(_ colour: ArtworkPalette.RGB, deep: ArtworkPalette.RGB) -> ArtworkPalette.RGB {
        let hsb = colour.hsb
        let strong = ArtworkPalette.RGB.hsb(hsb.hue, min(0.92, hsb.saturation * 1.35), max(0.42, min(0.85, hsb.brightness)))
        return deep.mixed(with: strong, min(1, max(0, (hsb.saturation - 0.08) / 0.3)))
    }

    /// The ground as a smooth picture, made once a cover.
    @MainActor
    static func picture(of artwork: NSImage, palette: ArtworkPalette) -> CGImage? {
        if let last, last.cover === artwork { return last.picture }
        let made = grid(pixels: ArtworkPalette.samples(of: artwork, side: side), deep: palette.deep).flatMap(smooth)
        last = (artwork, made)
        return made
    }

    @MainActor private static var last: (cover: NSImage, picture: CGImage?)?

    /// The grid drawn out to a soft field (smoothstep between its colours, so
    /// nothing in it is brighter than the brightest of them).
    static func smooth(_ grid: [ArtworkPalette.RGB]) -> CGImage? {
        let size = 128
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let u = Double(x) / Double(size - 1) * Double(side - 1), v = Double(y) / Double(size - 1) * Double(side - 1)
                let i = min(side - 2, Int(u)), j = min(side - 2, Int(v))
                let s = ease(u - Double(i)), t = ease(v - Double(j))
                let top = grid[j * side + i].mixed(with: grid[j * side + i + 1], s)
                let foot = grid[(j + 1) * side + i].mixed(with: grid[(j + 1) * side + i + 1], s)
                let colour = top.mixed(with: foot, t), at = (y * size + x) * 4
                bytes[at] = UInt8(max(0, min(255, colour.red * 255)))
                bytes[at + 1] = UInt8(max(0, min(255, colour.green * 255)))
                bytes[at + 2] = UInt8(max(0, min(255, colour.blue * 255)))
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func ease(_ t: Double) -> Double { let k = min(1, max(0, t)); return k * k * (3 - 2 * k) }
}

/// The ground on the card, turning slowly while the music plays.
struct PlayerGround: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    var moving = false

    var body: some View {
        ZStack {
            palette.deepColor
            if let artwork, let picture = PlayerGroundColours.picture(of: artwork, palette: palette) {
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !moving)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    // Larger than the card at every angle.
                    Image(decorative: picture, scale: 1).resizable().interpolation(.high)
                        .frame(width: 780, height: 780)
                        .rotationEffect(.degrees(Self.angle(time)))
                        .offset(x: 34 * sin(time / 7.3), y: 40 * cos(time / 9.1))
                }
            }
        }
        .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A turn takes a minute and a half.
    static func angle(_ time: Double) -> Double { (time * 4).truncatingRemainder(dividingBy: 360) }
}

// MARK: - Light

/// Where the pointer is over the card (-1...1 each way), or nil. The card's
/// view doesn't observe it: only the cover and the light on it follow.
@MainActor
final class PlayerPointer: ObservableObject {
    @Published private(set) var at: CGPoint?

    func moved(to point: CGPoint?) {
        let next = point.map {
            CGPoint(x: min(1, max(-1, $0.x / DesktopPlayerView.width * 2 - 1)), y: min(1, max(-1, $0.y / DesktopPlayerView.height * 2 - 1)))
        }
        if next != at { at = next }
    }
}

/// The cover, a little larger than its place, leaning away from the pointer
/// as something with depth does.
struct PlayerCoverLean<Content: View>: View {
    @ObservedObject var pointer: PlayerPointer
    let on: Bool
    @ViewBuilder let content: Content
    static var reach: CGFloat { 7 }

    var body: some View {
        let at = on ? pointer.at ?? .zero : .zero
        content
            .scaleEffect(on ? 1 + 2 * Self.reach / DesktopPlayerView.width + 0.004 : 1)
            .offset(x: -at.x * Self.reach, y: -at.y * Self.reach)
            .animation(.spring(response: 0.55, dampingFraction: 1), value: at)
    }
}

/// Light on the card: from above at rest, and where the pointer is.
struct PlayerLight: View {
    @ObservedObject var pointer: PlayerPointer
    let on: Bool

    var body: some View {
        let at = on ? pointer.at : nil
        let x = ((at?.x ?? -0.5) + 1) / 2, y = ((at?.y ?? -1) + 1) / 2
        RadialGradient(colors: [.white.opacity(at == nil ? 0.16 : 0.26), .white.opacity(0.05), .clear], center: .center, startRadius: 0, endRadius: 250)
            .frame(width: 500, height: 500)
            .position(x: x * DesktopPlayerView.width, y: y * DesktopPlayerView.height)
            .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
            // Over the picture, not the type.
            .mask { LinearGradient(stops: [.init(color: .white, location: 0.5), .init(color: .clear, location: 0.74)], startPoint: .top, endPoint: .bottom) }
            .blendMode(.plusLighter)
            .animation(.spring(response: 0.55, dampingFraction: 1), value: at)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The card's edge catching the light along the top and losing it down the sides.
struct PlayerRim: View {
    var body: some View {
        RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous)
            .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.42), location: 0), .init(color: .white.opacity(0.05), location: 0.12),
                                                 .init(color: .white.opacity(0.02), location: 0.8), .init(color: .white.opacity(0.10), location: 1)],
                                         startPoint: .top, endPoint: .bottom), lineWidth: 1)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The cover's colours on the wallpaper about the card, while it plays.
struct PlayerGlow: View {
    let artwork: NSImage?
    let playing: Bool

    var body: some View {
        if let artwork {
            Image(nsImage: artwork).resizable()
                .frame(width: DesktopPlayerView.width - 20, height: DesktopPlayerView.height - 20)
                .clipShape(RoundedRectangle(cornerRadius: 60))
                .scaleEffect(1.12)
                .blur(radius: 52)
                .saturation(1.5)
                .offset(y: 14)
                .opacity(playing ? 0.85 : 0.16)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Next covers

/// The next songs' covers, standing behind the card like the next records in
/// a stack. When the song changes the front one comes forward and the rest
/// step up.
struct PlayerSleeves: View {
    let items: [PlayerQueueItem]
    let covers: [String: NSImage]?
    /// The first song's whole card, coming forward under a swipe, and how
    /// far it has come (0...1); the others step up with it.
    var face: PlayerFace? = nil
    var reach: CGFloat = 0
    @Environment(\.playerStyle) private var style
    static let shown = 2
    /// How much of each shows over the one in front.
    static let step: CGFloat = 15
    /// How much smaller each is than the one in front, and the first's shade.
    static let smaller: CGFloat = 0.075, shade = 0.18

    /// The songs to come, where their order is known.
    nonisolated static func next(queue: [PlayerQueueItem], orderKnown: Bool, current: String?) -> [PlayerQueueItem] {
        guard orderKnown, let now = queue.firstIndex(where: { $0.id == current }) ?? queue.firstIndex(where: \.isCurrent) else { return [] }
        return Array(queue[(now + 1)...].prefix(shown))
    }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array((style.stacks ? items : face == nil ? [] : Array(items.prefix(1))).enumerated()).reversed(), id: \.element.id) { index, item in
                let back = CGFloat(index + 1) - reach, scale = 1 - Self.smaller * back
                let shade = Double(back <= 1 ? back * CGFloat(Self.shade) : CGFloat(Self.shade) + 0.16 * (back - 1))
                Group {
                    if index == 0, let face {
                        PlayerFacePicture(face: face)
                            .overlay { style.shape.fill(.black.opacity(shade)) }
                            // (With no stack to come out of, it comes up out of the dark.)
                            .opacity(style.stacks ? 1 : min(1, Double(reach) * 2.5))
                    } else {
                        cover(item)
                            .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.width)
                            .clipShape(RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous).fill(.black.opacity(shade)) }
                            .overlay(alignment: .top) { PlayerRim().opacity(0.6).frame(height: DesktopPlayerView.width) }
                    }
                }
                    .shadow(color: .black.opacity(style == .standard ? 0.3 : 0), radius: 10, y: 4)
                    .scaleEffect(scale, anchor: .top)
                    .offset(y: -Self.step * back)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: Self.step)),
                                            removal: .opacity.combined(with: .offset(y: Self.step))))
            }
        }
        .frame(width: DesktopPlayerView.width, height: style.height(open: false), alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cover(_ item: PlayerQueueItem) -> some View {
        if let covers {
            if let cover = covers[item.id] { Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill) } else { Color(white: 0.2) }
        } else {
            ZStack {
                Color(white: 0.2)
                RemoteCover(url: nil, symbol: "music.note", lookup: (item.title, item.artist), persistentID: item.persistentID)
            }
        }
    }
}
