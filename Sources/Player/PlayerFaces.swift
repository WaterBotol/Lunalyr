import AppKit
import SwiftUI

private typealias P = LunalyrDesign.Player

// MARK: - The player's card, ready before its song is
//
// A swipe brings the next song's card forward under the fingers, and the
// player that plays it answers only a third of a second later (longer for a
// cover). So the cards that a swipe can bring are finished pictures, made
// while nothing moves: the next two songs', and the one before.

/// A song's card as a picture.
struct PlayerFace: Equatable {
    let song: String
    let picture: CGImage
    static func == (a: Self, b: Self) -> Bool { a.song == b.song && a.picture === b.picture }

    /// A song by what it is called: a queue's row and the player's own
    /// track have no identifier in common in every player.
    static func key(title: String, artist: String) -> String { title.lowercased() + "|" + artist.lowercased() }
}

@MainActor
final class PlayerFaces {
    static let shared = PlayerFaces()

    struct Song: Equatable {
        var title: String
        var artist: String
        var album: String? = nil
        var persistentID: String? = nil
        var key: String { PlayerFace.key(title: title, artist: artist) }
    }

    private var made: [PlayerFace] = []
    private static let kept = 6
    /// The style they are drawn in.
    private var style = PlayerStyle.standard
    /// The songs played before this one, as one after another came on.
    private var played: [String] = []
    private var playing: String?
    /// The song before the one playing, once one has been seen.
    var last: String? { played.last }

    func face(_ key: String?) -> PlayerFace? { key.flatMap { key in made.first { $0.song == key } } }

    /// What is playing now; what played until now is the song before, unless
    /// this is that one again: gone back to, its own song before is the one
    /// before it (or not known).
    func plays(_ key: String?) {
        guard let key, key != playing else { return }
        if played.last == key { played.removeLast() } else if let playing { played = played.suffix(20) + [playing] }
        playing = key
    }

    func forget() { made = []; played = []; playing = nil }

    /// Makes the cards that are missing, one at a time and with a pause
    /// between: each takes the main thread a few milliseconds.
    /// `cover`: a song's cover, if it is to be had.
    func prepare(_ songs: [Song], scale: CGFloat, look: PlayerLook, style: PlayerStyle = .standard, cover: (Song) async -> NSImage?) async {
        if style != self.style { made = []; self.style = style }
        for song in songs where face(song.key) == nil {
            guard let picture = await cover(song), !Task.isCancelled else { continue }
            // Never in the middle of a swipe.
            while PlayerSwipe.shared.isMoving {
                try? await Task.sleep(nanoseconds: 60_000_000)
                if Task.isCancelled { return }
            }
            let renderer = ImageRenderer(content: PlayerFaceView(title: song.title, artist: song.artist, album: song.album, artwork: picture, style: style)
                .environment(\.playerLook, look).environment(\.colorScheme, .dark))
            renderer.scale = scale
            guard let image = renderer.cgImage else { continue }
            made = [PlayerFace(song: song.key, picture: image)] + made.filter { $0.song != song.key }.prefix(Self.kept - 1)
            try? await Task.sleep(nanoseconds: 80_000_000)
            if Task.isCancelled { return }
        }
    }

    /// A queue song's cover: its own from the Music library, else looked up.
    static func cover(of song: Song) async -> NSImage? {
        if let id = song.persistentID, let art = await LibraryArtwork.image(persistentID: id) { return art }
        guard let address = await CoverLookup.url(title: song.title, artist: song.artist),
              let (data, _) = try? await URLSession.shared.data(from: address) else { return nil }
        return NSImage(data: data)
    }
}

/// The card as `DesktopPlayerView` draws it at the start of a song.
private struct PlayerFaceView: View {
    let title: String
    let artist: String
    let album: String?
    let artwork: NSImage
    let style: PlayerStyle
    @Environment(\.playerLook) private var look

    var body: some View {
        let palette = ArtworkPalette.of(artwork), width = DesktopPlayerView.width
        ZStack(alignment: .topLeading) {
            PlayerBackdrop(artwork: artwork, palette: palette, open: false)
            if !style.melts { PlayerGround(artwork: artwork, palette: palette).opacity(PlayerStyle.framedGround); PlayerMount() }
            let side = style.melts ? width : PlayerStyle.framedCover
            Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                .scaleEffect(1 + 2 * PlayerCoverLean<Color>.reach / width + 0.004)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: style.melts ? 0 : PlayerStyle.framedRadius, style: .continuous))
                .mask { PlayerCoverMelt(whole: style.melts) }
                .padding(style.melts ? 0 : DesktopPlayerView.padding)
            if style.melts { PlayerFoot(artwork: artwork, palette: palette) }
            if style == .book { PlayerWeave(); PlayerBinding(artwork: artwork, palette: palette, pointer: PlayerPointer()) }
            if !style.melts { PlayerBevel(palette: palette) }
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: style == .book ? .center : .leading, spacing: 2) {
                    if style == .book { PlayerOrnament(palette: palette).padding(.bottom, 5) }
                    Text(title).font(P.TypeScale.song(style)).lineLimit(1).minimumScaleFactor(0.7)
                    Text([artist, album ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                        .font(P.TypeScale.artist(style)).foregroundStyle(P.Ink.secondary.color(look)).lineLimit(1)
                }
                .frame(maxWidth: style == .book ? .infinity : nil)
                VStack(spacing: 0) {
                    Capsule().fill(.white.opacity(look.increaseContrast ? 0.40 : 0.22)).frame(height: 4).frame(height: ScrubRow.barHeight)
                    Text(ScrubMath.timestamp(0)).font(P.TypeScale.time).foregroundStyle(P.Ink.tertiary.color(look))
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: ScrubRow.timesHeight)
                }
                .frame(width: ScrubRow.rowWidth).padding(.top, style.songGap)
                PlayerControlsRow(searchOpen: false, queueOpen: false, onSearch: {}, onQueue: {}) {
                    PlayerTransport(size: .large, canControl: true, hasSong: true, isPlaying: true, onPrevious: {}, onPlayPause: {}, onNext: {})
                }
                // (Without the views that feel for the pointer: a picture
                // draws a stop sign for each.)
                .environment(\.playerMaskRender, true)
                .padding(.top, style.controlsGap)
            }
            .frame(width: DesktopPlayerView.column, height: DesktopPlayerView.height - 2 * DesktopPlayerView.padding, alignment: .bottomLeading)
            .padding(DesktopPlayerView.padding)
            .offset(y: style.foot)
        }
        .foregroundStyle(.white)
        .frame(width: width, height: DesktopPlayerView.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous))
        .overlay { PlayerRim() }

    }
}

/// A card's picture in the card's place.
struct PlayerFacePicture: View {
    let face: PlayerFace

    var body: some View {
        Image(decorative: face.picture, scale: 1).resizable().interpolation(.high)
            .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
