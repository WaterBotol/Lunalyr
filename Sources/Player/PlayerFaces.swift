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
    /// Its cover as it stands behind the card (`PlayerSleeves`), shadow and all.
    var sleeve: CGImage? = nil
    /// How far that shadow reaches past the cover.
    static let sleeveOut: CGFloat = 32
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
        var duration = 0.0
        var persistentID: String? = nil
        var key: String { PlayerFace.key(title: title, artist: artist) }

        init(title: String, artist: String, album: String? = nil, duration: Double = 0, persistentID: String? = nil) {
            self.title = title; self.artist = artist; self.album = album; self.duration = duration; self.persistentID = persistentID
        }
        init(_ track: NowPlayingMonitor.Track) {
            self.init(title: track.title, artist: track.artist, album: track.album, duration: track.duration, persistentID: track.persistentID)
        }
        init(_ item: PlayerQueueItem) { self.init(title: item.title, artist: item.artist, album: item.album, duration: item.duration, persistentID: item.persistentID) }

        /// The very song, not one of the same name on another album: that
        /// has another cover.
        var own: String { key + "|" + ArtworkProvider.release(album) }
        func isSame(as other: Song) -> Bool { own == other.own }
        /// The album, where it says more than the title.
        var shownAlbum: String? { album.flatMap { $0.isEmpty || $0 == title ? nil : $0 } }
        var track: NowPlayingMonitor.Track { .init(title: title, artist: artist, duration: duration, genre: nil, album: album, persistentID: persistentID) }
    }

    /// The cards made, whose each is, and the cover it was drawn with.
    private var made: [(song: Song, cover: NSImage?, face: PlayerFace)] = []
    /// The covers in hand, for a card wanted before it was made.
    private var covers: [(song: Song, cover: NSImage)] = []
    private static let kept = 8
    /// The covers being looked for.
    private var finding: [String: Task<NSImage?, Never>] = [:]
    /// The style they are drawn in.
    private var style = PlayerStyle.standard
    /// The songs played before this one, as one after another came on.
    private var played: [Song] = []
    private(set) var playing: Song?
    /// The song before the one playing, once one has been seen.
    var last: Song? { played.last }
    /// The one playing was gone back to.
    private(set) var wentBack = false

    func face(_ key: String?) -> PlayerFace? { made.first { $0.song.key == key }?.face }
    private func face(of song: Song) -> PlayerFace? { made.first { $0.song.isSame(as: song) }?.face }
    /// The song a card was made of.
    func song(_ key: String) -> Song? { made.first { $0.song.key == key }?.song }
    private func cover(of song: Song) -> NSImage? { covers.first { $0.song.isSame(as: song) }?.cover }

    /// What is playing now; what played until now is the song before, unless
    /// this is that one again: gone back to, its own song before is the one
    /// before it (or not known).
    /// `afresh`: what played until now has nothing to do with it.
    func plays(_ song: Song, afresh: Bool = false) {
        // (What is asked for by name alone from here on is this one's.)
        made.removeAll { $0.song.key == song.key && !$0.song.isSame(as: song) }
        covers.removeAll { $0.song.key == song.key && !$0.song.isSame(as: song) }
        guard song.key != playing?.key else { playing = song; return }
        if afresh { played = []; playing = nil }
        wentBack = played.last?.key == song.key
        if wentBack { played.removeLast() } else if let playing { played = played.suffix(20) + [playing] }
        playing = song
    }

    func forget() {
        finding.values.forEach { $0.cancel() }
        made = []; covers = []; finding = [:]; played = []; playing = nil; wentBack = false
    }

    // MARK: Covers

    func holds(_ song: String) -> Bool { covers.contains { $0.song.key == song } }

    /// A song's cover is in hand.
    func keep(_ cover: NSImage, of song: Song) {
        guard self.cover(of: song) !== cover else { return }
        covers = Array(([(song, cover)] + covers.filter { $0.song.key != song.key }).prefix(Self.kept))
        // A card drawn with another one is made again: it came back with the
        // wrong cover for as long as it was kept.
        made.removeAll { $0.song.key == song.key && $0.cover !== cover }
        PlayerSwipe.shared.dresses(song.key)
    }

    /// Looks for the covers of these songs, all at once. Each is looked for
    /// until it is found or there is none, however often it is asked for: a
    /// quick swiper's songs change before one look is over, and it began
    /// again each time. (One no longer among them is dropped: Music finds
    /// covers one at a time, and is asked to skip in the same line.)
    func find(_ songs: [Song], cover: @escaping @MainActor (Song) async -> NSImage?) {
        for (own, task) in finding where !songs.contains(where: { $0.own == own }) { task.cancel(); finding[own] = nil }
        for song in songs where finding[song.own] == nil && self.cover(of: song) == nil {
            finding[song.own] = Task { [weak self] in
                let found = await cover(song)
                guard let self, !Task.isCancelled else { return nil }
                self.finding[song.own] = nil
                // (Not over the player's own, come meanwhile.)
                if let found, self.cover(of: song) == nil { self.keep(found, of: song) }
                return self.cover(of: song) ?? found
            }
        }
    }

    /// A song's card now: the one made already, else one made on the spot, a
    /// whole card with its cover if that is in hand. (There used to be none,
    /// and the cover standing behind was all that was there as the last card
    /// left.)
    func now(_ song: Song, scale: CGFloat, look: PlayerLook, style: PlayerStyle, cover: NSImage? = nil) -> PlayerFace? {
        // (One made with another cover than the player has for it is no use.)
        if style == self.style, let card = made.first(where: { $0.song.isSame(as: song) }), cover == nil || card.cover === cover { return card.face }
        let cover = cover ?? self.cover(of: song)
        let face = draw(song, cover: cover, scale: scale, look: look, style: style)
        if cover != nil, style == self.style, let face { add(face, of: song, in: cover) }
        return face
    }

    /// A song's cover as it stands behind the card, or the plain tile that
    /// stands there until its cover is in.
    func sleeve(_ song: Song, scale: CGFloat, look: PlayerLook) -> CGImage? {
        face(of: song)?.sleeve ?? Self.picture(PlayerSleeveView(cover: cover(of: song)), scale: scale, look: look)
    }

    private func add(_ face: PlayerFace, of song: Song, in cover: NSImage?) { made = [(song, cover, face)] + made.filter { $0.song.key != song.key }.prefix(Self.kept - 1) }

    private func draw(_ song: Song, cover: NSImage?, scale: CGFloat, look: PlayerLook, style: PlayerStyle) -> PlayerFace? {
        Self.picture(PlayerFaceView(title: song.title, artist: song.artist, album: song.shownAlbum, artwork: cover, style: style), scale: scale, look: look).map {
            PlayerFace(song: song.key, picture: $0, sleeve: cover.flatMap { Self.picture(PlayerSleeveView(cover: $0), scale: scale, look: look) })
        }
    }

    static func picture(_ view: some View, scale: CGFloat, look: PlayerLook) -> CGImage? {
        let renderer = ImageRenderer(content: view.environment(\.playerLook, look).environment(\.colorScheme, .dark))
        renderer.scale = scale
        return renderer.cgImage
    }

    /// Makes the cards that are missing, one at a time and with a pause
    /// between: each takes the main thread a few milliseconds.
    /// `cover`: a song's cover, if it is to be had.
    func prepare(_ songs: [Song], scale: CGFloat, look: PlayerLook, style: PlayerStyle = .standard, cover: @escaping @MainActor (Song) async -> NSImage?) async {
        if style != self.style { made = []; self.style = style }
        find(songs, cover: cover)
        for song in songs where face(of: song) == nil {
            let found = await finding[song.own]?.value ?? self.cover(of: song)
            if Task.isCancelled { return }
            guard let picture = found else { continue }
            // Never under the fingers. (A card on its way by itself is not held up.)
            while PlayerSwipe.shared.isHeld {
                try? await Task.sleep(nanoseconds: 60_000_000)
                if Task.isCancelled { return }
            }
            let cover = self.cover(of: song) ?? picture
            guard let face = draw(song, cover: cover, scale: scale, look: look, style: style) else { continue }
            add(face, of: song, in: cover)
            try? await Task.sleep(nanoseconds: 80_000_000)
            if Task.isCancelled { return }
        }
    }

    /// A queue song's cover, the same one the player will show when it is on,
    /// and none where that is not sure (`SongCovers.ahead`).
    static func cover(of song: Song) async -> NSImage? {
        await SongCovers.shared.ahead(of: song.track, beside: shared.playing?.track)?.image
    }
}

/// A cover standing behind the card, with its shadow.
private struct PlayerSleeveView: View {
    let cover: NSImage?

    var body: some View {
        let side = DesktopPlayerView.width
        Group {
            if let cover { Image(nsImage: cover).resizable().interpolation(.high).aspectRatio(contentMode: .fill) } else { Color(white: 0.2) }
        }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous))
            .overlay(alignment: .top) { PlayerRim().opacity(0.6).frame(height: side) }
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            .padding(PlayerFace.sleeveOut)
    }
}

/// How far a song has got, on a card's picture.
struct PlayerFaceSeek {
    var elapsed = 0.0, duration = 0.0
    var showsRemaining = true
    /// The bar as it is on the card, with the pointer over it or not.
    var live: (scrub: ScrubController, kind: ScrubRowKind, tint: Color)?
}

/// The card as `DesktopPlayerView` draws it: at the start of a song, or
/// (`seek`) as it is now.
struct PlayerFaceView: View {
    let title: String
    let artist: String
    let album: String?
    let artwork: NSImage?
    let style: PlayerStyle
    var seek: PlayerFaceSeek? = nil
    var playing = true, canControl = true
    /// The pointer, on the card that is leaving: it leaves as it is.
    var pointer: PlayerPointer? = nil
    @Environment(\.playerLook) private var look

    var body: some View {
        let palette = ArtworkPalette.of(artwork), width = DesktopPlayerView.width
        let capsules = seek?.live.map { $0.kind == .seekable && $0.scrub.activity.capsulesUp } ?? false
        ZStack(alignment: .topLeading) {
            PlayerBackdrop(artwork: artwork, palette: palette, open: false)
            if !style.melts { if artwork != nil { PlayerGround(artwork: artwork, palette: palette).opacity(PlayerStyle.framedGround) }; PlayerMount() }
            let side = style.melts ? width : PlayerStyle.framedCover, reach = PlayerCoverLean<Color>.reach
            Group {
                if let artwork {
                    let grown: CGFloat = 1 + 2 * reach / width + 0.004, leanX: CGFloat = pointer?.at?.x ?? 0, leanY: CGFloat = pointer?.at?.y ?? 0
                    Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                        .scaleEffect(grown)
                        .offset(x: -leanX * reach, y: -leanY * reach)
                } else {
                    ZStack {
                        Color.white.opacity(style.melts ? 0 : P.Fill.placeholder)
                        Image(systemName: "music.note").font(.system(size: 84, weight: .light)).foregroundStyle(P.Ink.quaternary.color(look))
                            .offset(y: style.melts ? -30 : 0)
                    }
                }
            }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: style.melts ? 0 : PlayerStyle.framedRadius, style: .continuous))
                .saturation(playing ? 1 : 0.72).brightness(playing ? 0 : -0.07)
                .mask { PlayerCoverMelt(whole: style.melts) }
                .padding(style.melts ? 0 : DesktopPlayerView.padding)
            if style.melts, artwork != nil { PlayerFoot(artwork: artwork, palette: palette) }
            if style == .book { PlayerWeave() }
            if !style.melts { PlayerBevel(palette: palette) }
            if style.melts, let pointer { PlayerLight(pointer: pointer, on: true) }
            if style == .book { PlayerBinding(artwork: artwork, palette: palette, pointer: pointer ?? PlayerPointer()) }
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: style == .book ? .center : .leading, spacing: 2) {
                    if style == .book { PlayerOrnament(palette: palette).padding(.bottom, 5) }
                    Text(title).font(P.TypeScale.song(style)).lineLimit(1).minimumScaleFactor(0.7)
                    Text([artist, album ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                        .font(P.TypeScale.artist(style)).foregroundStyle(P.Ink.secondary.color(look)).lineLimit(1)
                }
                .frame(maxWidth: style == .book ? .infinity : nil)
                .opacity(DesktopPlayerView.titleOpacity(dimmed: capsules))
                bar(palette: palette).frame(width: ScrubRow.rowWidth).padding(.top, style.songGap)
                PlayerControlsRow(searchOpen: false, queueOpen: false, onSearch: {}, onQueue: {}) {
                    PlayerTransport(size: .large, canControl: canControl, hasSong: true, isPlaying: playing, onPrevious: {}, onPlayPause: {}, onNext: {})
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
        .overlay(RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous).strokeBorder(P.Line.hairline(look), lineWidth: P.Line.width))
    }

    @ViewBuilder
    private func bar(palette: ArtworkPalette) -> some View {
        if let live = seek?.live {
            ScrubRow(controller: live.scrub, kind: live.kind, tint: live.tint, isPlaying: playing, shown: false, showsRemaining: .constant(seek?.showsRemaining ?? true))
                // (Drawn as a preview: without its view that feels for the mouse.)
                .environment(\.playerPreview, PlayerPreview()).environment(\.playerPalette, palette)
        } else {
            let elapsed = seek?.elapsed ?? 0, duration = seek?.duration ?? 0
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(look.increaseContrast ? 0.40 : 0.22))
                    if duration > 0 {
                        Capsule().fill(.white.opacity(playing ? 0.92 : 0.55))
                            .mask(alignment: .leading) { Rectangle().frame(width: CGFloat(ScrubMath.x(time: elapsed, duration: duration))) }
                    }
                }
                .frame(height: 4).frame(height: ScrubRow.barHeight)
                HStack {
                    Text(ScrubMath.timestamp(elapsed))
                    Spacer(minLength: 0)
                    if duration > 0 { Text(ScrubMath.trailingLabel(elapsed: elapsed, duration: duration, showsRemaining: seek?.showsRemaining ?? true)) }
                }
                .font(P.TypeScale.time).foregroundStyle(P.Ink.tertiary.color(look)).frame(height: ScrubRow.timesHeight)
            }
        }
    }
}
