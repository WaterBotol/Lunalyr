import SwiftUI

/// The song title's card, in versions to pick from (the owner, 27 Dec 2026: "i want myltiple versions of the title
/// card built so users can pick"). Each monitor has its own, as it has its own layout. The floating lyrics' title, in a
/// window of its own, stays the classic one, which is made to be resized.
enum TitleCardStyle: String, CaseIterable, Identifiable {
    /// The cover with the title, artist and album beside it: how it has been since the first.
    case classic
    /// As the Mac's own Now Playing: a dark card in the cover's colour, with how far the song is.
    case player
    /// The cover, large, the words under it.
    case cover
    /// The title as large as a poster's.
    case headline
    /// As a film shows its title: in the middle, set wide.
    case film
    /// All of it on one line.
    case line
    /// Title and artist, small.
    case small

    static let key = "custom.openingTitleStyle"
    static func stored(in defaults: UserDefaults) -> TitleCardStyle { defaults.string(forKey: key).flatMap(TitleCardStyle.init) ?? .classic }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return "Classic"
        case .player: return "Player"
        case .cover: return "Big cover"
        case .headline: return "Headline"
        case .film: return "Film"
        case .line: return "One line"
        case .small: return "Small"
        }
    }
    var detail: String {
        switch self {
        case .classic: return "The cover, with the title, artist and album beside it."
        case .player: return "A dark card in the cover’s colour, and how far the song is."
        case .cover: return "The cover, large, with the title under it."
        case .headline: return "The title as large as on a poster."
        case .film: return "In the middle at the foot, as a film shows its title."
        case .line: return "Everything on one line, with how far the song is."
        case .small: return "The title and the artist, small, out of the way."
        }
    }
    /// Has a place for the cover.
    var hasCover: Bool { [.classic, .player, .cover, .line].contains(self) }
    /// Shows how far the song is, and so is drawn anew every second.
    var tellsTime: Bool { self == .player || self == .line }
    /// Stands across the middle; where the user drags it is counted from there.
    var centred: Bool { self == .film || self == .line }

    /// How much larger than the others' its measures are.
    var grown: CGFloat { self == .player ? 1.18 : 1 }

    /// Its largest size on a desktop of `size`: `unit` is the lyrics' size there, at the card's scale.
    func extent(in size: CGSize, unit: CGFloat, scale: CGFloat) -> CGSize {
        let unit = unit * grown
        switch self {
        case .classic: return CGSize(width: size.width * 0.46 * scale, height: unit * 2.3)
        case .player: return CGSize(width: unit * 5.7, height: unit * 1.86)
        case .cover: return CGSize(width: unit * 5.0, height: unit * 5.4)
        case .headline: return CGSize(width: size.width * 0.62 * scale, height: unit * 3.7)
        case .film: return CGSize(width: size.width * 0.70, height: unit * 1.6)
        case .line: return CGSize(width: min(size.width * 0.52, unit * 11) , height: unit * 0.86)
        case .small: return CGSize(width: size.width * 0.32 * scale, height: unit * 0.96)
        }
    }

    /// Where its cover stands in its box, for the introduction's cover to go to; nil where it has none.
    func coverPlace(in box: CGRect, unit: CGFloat, compact: Bool) -> CGRect? {
        let unit = unit * grown
        switch self {
        case .classic: let side = unit * (compact ? 0.72 : 0.92) * OpeningTitle.coverShare(compact: compact); return CGRect(x: box.minX, y: box.maxY - side, width: side, height: side)
        case .player: let side = box.height - unit * 0.40; return CGRect(x: box.minX + unit * 0.20, y: box.minY + unit * 0.20, width: side, height: side)
        // (Over a title of one line, as most are.)
        case .cover: let side = unit * 3.6; return CGRect(x: box.minX, y: box.maxY - unit * 1.27 - side, width: side, height: side)
        case .line: let side = unit * 0.62; return CGRect(x: box.minX, y: box.minY, width: side, height: side)
        case .headline, .film, .small: return nil
        }
    }
}

/// All but the classic card (`OpeningTitleCard`), filling its box.
struct TitleCardFace: View {
    let kind: TitleCardStyle
    let title: String, artist: String, album: String?, reading: String?
    let cover: NSImage?, motion: (url: URL, paused: Bool)?
    /// The cover's place is kept while it is fetched.
    let waits: Bool, coverFade: Double
    /// Seconds played and in all; nil where that is not known.
    let played: Double?, length: Double
    /// The cover's own colour, for the player's card.
    let tint: SIMD3<Float>?
    let unit: CGFloat, size: CGSize, compact: Bool
    let reveal: OpeningTitle.Reveal, colours: OpeningTitle.Colours, inked: Double
    let mood: TrackMood, settings: Settings, still: Bool

    var body: some View {
        switch kind {
        case .classic: EmptyView()
        case .player: player
        case .cover: large
        case .headline: headline
        case .film: film
        case .line: line
        case .small: small
        }
    }

    private func words(_ text: String, _ size: CGFloat, _ colour: Color, weight: Font.Weight = .regular) -> some View {
        Text(text).font(settings.uiFont(size: size, mood: mood).weight(weight)).foregroundStyle(colour).lineLimit(1).truncationMode(.tail)
    }
    private func shown(_ share: Double, _ rise: CGFloat = 0.18) -> (opacity: Double, y: CGFloat) { (min(1, share), still ? 0 : (1 - share) * unit * rise) }

    /// The cover, or its empty place.
    @ViewBuilder private func picture(_ side: CGFloat, _ radius: CGFloat, shade: Double = 0.4) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let cover { TitleCover(still: cover, motion: motion).frame(width: side, height: side).clipShape(shape).opacity(coverFade) } else if waits { shape.fill(.white.opacity(0.08)) }
        }
        .frame(width: side, height: side)
        .background { if cover != nil { shape.fill(.black).shadow(color: .black.opacity(shade * (1 - inked)), radius: side * 0.06, y: side * 0.025).opacity(coverFade) } }
        .scaleEffect(still ? 1 : 0.92 + 0.08 * reveal.cover, anchor: .bottomLeading)
        .opacity(reveal.cover)
    }
    private var pictured: Bool { cover != nil || waits }

    /// How far the song is: a thin bar that fills.
    private func bar(_ height: CGFloat, _ colour: Color) -> some View {
        GeometryReader { space in
            let share = length > 0 ? min(1, max(0, (played ?? 0) / length)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(colour.opacity(0.22))
                Capsule().fill(colour.opacity(0.9)).frame(width: max(height, space.size.width * share))
            }
        }
        .frame(height: height)
    }
    private static func clock(_ seconds: Double) -> String { ScrubMath.timestamp(max(0, seconds)) }
    private func time(_ text: String, _ size: CGFloat, _ colour: Color) -> some View { Text(text).font(.system(size: size, weight: .medium).monospacedDigit()).foregroundStyle(colour).lineLimit(1).fixedSize() }

    // MARK: Player

    /// The cover's colour, dark enough for white words on it (at least 7 to 1).
    static func ground(_ tint: SIMD3<Float>?) -> Color {
        guard let tint else { return Color(white: 0.13) }
        var lab = Perceptual.oklab(sRGB: SIMD3(Double(tint.x), Double(tint.y), Double(tint.z))); let chroma = min(0.085, (lab.a * lab.a + lab.b * lab.b).squareRoot()), hue = atan2(lab.b, lab.a)
        lab = OKLab(l: 0.30, chroma: chroma, hue: hue)
        return Perceptual.color(lab)
    }
    private var player: some View {
        let shape = RoundedRectangle(cornerRadius: unit * 0.30, style: .continuous), inset = unit * 0.20, came = shown(reveal.cover, 0.4), knows = played != nil && length > 0
        return HStack(spacing: unit * 0.24) {
            if pictured { picture(size.height - inset * 2, unit * 0.15, shade: 0.25) }
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                words(title, unit * 0.40, colours.title, weight: .semibold).opacity(reveal.title)
                words(artist.isEmpty ? album ?? "" : artist, unit * 0.30, colours.artist.opacity(0.68)).padding(.top, unit * 0.045).opacity(reveal.artist)
                if knows {
                    bar(max(2, unit * 0.062), .white).padding(.top, unit * 0.20)
                    HStack { time(Self.clock(played ?? 0), unit * 0.175, .white.opacity(0.55)); Spacer(minLength: 0); time("-" + Self.clock(length - (played ?? 0)), unit * 0.175, .white.opacity(0.55)) }
                        .padding(.top, unit * 0.06).opacity(reveal.album)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(inset).padding(.trailing, unit * 0.10)
        .frame(width: size.width, height: size.height)
        .background(shape.fill(Self.ground(tint)).overlay(shape.strokeBorder(.white.opacity(0.10), lineWidth: 1)).shadow(color: .black.opacity(0.35), radius: unit * 0.16, y: unit * 0.06))
        .scaleEffect(still ? 1 : 0.96 + 0.04 * reveal.cover).opacity(came.opacity).offset(y: came.y)
    }

    // MARK: Big cover

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            if pictured { picture(unit * 3.6, unit * 0.14).padding(.bottom, unit * 0.26) }
            Text(title).font(settings.lyricFont(size: unit * 0.50, hero: true, mood: mood)).foregroundStyle(colours.title).lineLimit(2).lineSpacing(-unit * 0.04).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                .modifier(PlainShade(unit: unit, much: 1 - inked)).opacity(shown(reveal.title).opacity).offset(y: shown(reveal.title).y)
            words(artist, unit * 0.31, colours.artist.opacity(0.75)).padding(.top, unit * 0.02).modifier(PlainShade(unit: unit, much: 1 - inked)).opacity(reveal.artist)
        }
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }

    // MARK: Headline

    private var headline: some View {
        VStack(alignment: .leading, spacing: unit * 0.10) {
            Spacer(minLength: 0)
            words(artist, unit * 0.36, colours.artist.opacity(0.85), weight: .medium).opacity(reveal.artist)
            Text(title).font(settings.lyricFont(size: unit * (title.count > 26 ? 1.02 : title.count > 12 ? 1.28 : 1.62), hero: true, mood: mood)).foregroundStyle(colours.title)
                .lineLimit(2).lineSpacing(-unit * 0.10).minimumScaleFactor(0.45).multilineTextAlignment(.leading)
                // Comes up line by line out of its own foot.
                .mask(alignment: .bottomLeading) { Rectangle().scale(x: 1.2, y: 1.2).offset(y: still ? 0 : (1 - reveal.title) * unit * 1.8) }
                .offset(y: still ? 0 : (1 - reveal.title) * unit * 0.5).opacity(min(1, reveal.title * 2))
        }
        .modifier(PlainShade(unit: unit, much: 1 - inked))
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }

    // MARK: Film

    private var film: some View {
        let long = title.count > 24, points = unit * (long ? 0.44 : 0.60), apart = still ? 0.20 : 0.20 + 0.10 * (1 - reveal.title)
        return VStack(spacing: unit * 0.24) {
            Text(title.uppercased()).font(settings.lyricFont(size: points, hero: false, mood: mood)).kerning(points * apart).foregroundStyle(colours.title).lineLimit(1).minimumScaleFactor(0.4)
                // (Set apart, a line has the same room after its last letter: moved back into the middle.)
                .padding(.leading, points * apart).opacity(reveal.title)
            Text(artist).font(settings.uiFont(size: unit * 0.27, mood: mood)).kerning(unit * 0.045).foregroundStyle(colours.artist.opacity(0.78)).lineLimit(1).opacity(reveal.artist)
        }
        .modifier(PlainShade(unit: unit, much: 1 - inked))
        .frame(width: size.width, height: size.height)
    }

    // MARK: One line

    private var line: some View {
        let came = shown(reveal.title, 0.3)
        return VStack(spacing: unit * 0.13) {
            HStack(spacing: unit * 0.20) {
                if pictured { picture(unit * 0.62, unit * 0.09) }
                HStack(alignment: .firstTextBaseline, spacing: unit * 0.18) {
                    words(title, unit * 0.34, colours.title, weight: .semibold).layoutPriority(1)
                    words(artist, unit * 0.30, colours.artist.opacity(0.70))
                }
                Spacer(minLength: unit * 0.2)
                if let played, length > 0 { time(Self.clock(played) + " / " + Self.clock(length), unit * 0.20, colours.album.opacity(0.65)) }
            }
            .frame(height: unit * 0.62)
            if played != nil, length > 0 { bar(max(1.5, unit * 0.035), colours.title).scaleEffect(x: still ? 1 : max(0.001, reveal.wipe), anchor: .leading) }
        }
        .modifier(PlainShade(unit: unit, much: 1 - inked))
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .opacity(came.opacity).offset(y: came.y)
    }

    // MARK: Small

    private var small: some View {
        VStack(alignment: .leading, spacing: unit * 0.04) {
            words(title, unit * 0.36, colours.title, weight: .semibold).opacity(shown(reveal.title).opacity).offset(y: shown(reveal.title).y)
            words([artist, album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), unit * 0.27, colours.artist.opacity(0.70)).opacity(reveal.artist)
        }
        .modifier(PlainShade(unit: unit, much: 1 - inked))
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }
}

/// A soft dark edge that keeps words readable over a bright picture; no light of its own.
private struct PlainShade: ViewModifier {
    let unit: CGFloat, much: Double
    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(0.42 * much), radius: unit * 0.05, y: unit * 0.012).shadow(color: .black.opacity(0.28 * much), radius: unit * 0.22)
    }
}

/// Which card, and whether it stays for the whole song, belong to each monitor's look since 27 Dec 2026 ("make it always
/// showing up a basic setting and decideable per screen"). Until then whether it stays was one setting for all of them:
/// every kept look takes on what that was.
enum TitlePerMonitor {
    static let doneKey = "custom.titlePerMonitor"
    @MainActor static func run(_ defaults: UserDefaults) {
        guard defaults.object(forKey: doneKey) == nil else { return }
        defaults.set(true, forKey: doneKey)
        guard let keeps = defaults.object(forKey: OpeningTitle.alwaysKey) as? Bool else { return }
        for storeKey in LyricsSurface.allCases.map(LyricStyleProfiles.storeKey) + defaults.dictionaryRepresentation().keys.filter({ $0.hasPrefix("custom.look.") }) {
            guard var style = defaults.dictionary(forKey: storeKey), style[OpeningTitle.alwaysKey] == nil else { continue }
            style[OpeningTitle.alwaysKey] = keeps; defaults.set(style, forKey: storeKey)
        }
    }
}
