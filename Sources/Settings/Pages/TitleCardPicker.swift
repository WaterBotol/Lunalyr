import SwiftUI

/// The song title's cards to pick from, each drawn as it is, on a small screen (`TitleCardStyle`).
@MainActor
struct TitleCardPicker: View {
    @AppStorage(TitleCardStyle.key) private var look = TitleCardStyle.classic
    @AppStorage(OpeningTitle.coverKey) private var showsCover = true

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], alignment: .leading, spacing: 10) {
            ForEach(TitleCardStyle.allCases) { card in
                Button { look = card } label: {
                    VStack(spacing: 4) {
                        TitleCardTile(card: card, showsCover: showsCover)
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(look == card ? Color.accentColor : .primary.opacity(0.12), lineWidth: look == card ? 2.5 : 1))
                        Text(card.title).font(.system(size: 11)).foregroundStyle(look == card ? .primary : .secondary).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(card.detail)
                .accessibilityLabel(card.title).accessibilityHint(card.detail).accessibilityAddTraits(look == card ? .isSelected : [])
            }
        }
    }
}

/// One card on a small dark screen, with an invented song.
@MainActor
struct TitleCardTile: View {
    let card: TitleCardStyle
    var showsCover = true
    static let screen = CGSize(width: 560, height: 350)

    var body: some View {
        GeometryReader { space in
            let scale = space.size.width / Self.screen.width
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.18, blue: 0.34), Color(red: 0.34, green: 0.20, blue: 0.36), Color(red: 0.12, green: 0.24, blue: 0.30)], startPoint: .topLeading, endPoint: .bottomTrailing)
                OpeningTitleCard(phase: .init(age: 10, exit: 0, size: .full, moving: false), title: "Paper Harbour", artist: "The Made Ups", album: "Two Voices", reading: nil,
                                 cover: showsCover ? Self.cover : nil, baseSize: [.classic: 46, .headline: 54, .film: 74, .small: 78, .cover: 58, .line: 48][card] ?? 62, mood: .neutral, cornerShade: false,
                                 look: card, played: card.tellsTime ? 74 : nil, length: card.tellsTime ? 201 : 0, tint: SIMD3(0.80, 0.42, 0.34),
                                 place: .init(corner: card.centred ? OpeningTitle.Placement.standard.corner.map { CGPoint(x: $0.x, y: 0.12) } : CGPoint(x: 0.07, y: 0.11), scale: 1))
                    .environment(\.colorScheme, .dark)
            }
            .frame(width: Self.screen.width, height: Self.screen.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
        }
        .aspectRatio(Self.screen.width / Self.screen.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityHidden(true)
    }

    /// A made-up cover: a low sun over water.
    static let cover: NSImage = {
        let side = 240.0
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { box in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.62, blue: 0.42, alpha: 1), NSColor(red: 0.80, green: 0.34, blue: 0.40, alpha: 1), NSColor(red: 0.24, green: 0.18, blue: 0.36, alpha: 1)])?.draw(in: box, angle: -90)
            NSColor(red: 1.0, green: 0.90, blue: 0.74, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: side * 0.32, y: side * 0.36, width: side * 0.36, height: side * 0.36)).fill()
            NSColor(red: 0.17, green: 0.14, blue: 0.30, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: side, height: side * 0.42).fill()
            NSColor(red: 0.96, green: 0.66, blue: 0.50, alpha: 0.75).setFill()
            for (k, width) in [0.34, 0.28, 0.20, 0.24, 0.12].enumerated() { NSRect(x: side * (0.5 - width / 2), y: side * (0.36 - Double(k) * 0.075), width: side * width, height: side * 0.018).fill() }
            return true
        }
    }()
}
