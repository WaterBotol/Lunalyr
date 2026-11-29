import AppKit
import SwiftUI

/// The chat screen: Up next on the left (hideable, folding to covers in a
/// narrow window), the song playing at the top, and the music video with
/// the lyrics' thread filling the rest.
struct ChatScreenView: View {
    @ObservedObject var search: ChatSearch
    /// The player whose queue is listed: the desktop player's (a preview's in tests).
    var player: DesktopPlayerModel = .shared
    @AppStorage("custom.chatScreen.sidebar") private var sidebarShown = true

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < ChatScreen.compactWidth
            HStack(spacing: 0) {
                if sidebarShown {
                    ChatSidebar(search: search, player: player, compact: compact, hide: { sidebarShown = false })
                        .frame(width: compact ? ChatScreen.compactSidebarWidth : ChatScreen.sidebarWidth)
                        .transition(.move(edge: .leading))
                }
                VStack(spacing: 0) {
                    ChatHeader(sidebarHidden: !sidebarShown, showSidebar: { sidebarShown = true })
                    ChatPane()
                }
            }
            .animation(.easeOut(duration: 0.2), value: sidebarShown)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
    }
}

// MARK: - Scrolling

/// Set while the window is drawn into an image (renders, tests): scroll
/// views come out blank there, so lists are laid out plainly instead.
private struct ChatStillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var chatScreenStill: Bool {
        get { self[ChatStillKey.self] }
        set { self[ChatStillKey.self] = newValue }
    }
}

private struct ChatScroll<Content: View>: View {
    var axis: Axis.Set = .vertical
    @ViewBuilder let content: Content
    @Environment(\.chatScreenStill) private var still

    var body: some View {
        if still, axis == .horizontal {
            content.frame(maxWidth: .infinity, alignment: .leading).clipped()
        } else if still {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView(axis, showsIndicators: false) { content }
        }
    }
}

// MARK: - Covers

/// A round cover: the artwork when there is one, else a gradient picked
/// from the title, with its first letter.
/// A song's square cover (owner, 30 Nov: album covers as the pictures,
/// square): the artwork given; else the desktop player's queue cover
/// (`RemoteCover`: the library's, else the catalogue's, as its strip does);
/// else a gradient picked from the title with its first letter.
struct ChatCover: View {
    let title: String
    /// With an artist (or an address), a song with no artwork given has its
    /// cover looked up.
    var artist = ""
    var persistentID: String? = nil
    var url: URL? = nil
    var image: NSImage? = nil
    var motion: URL? = nil
    let size: CGFloat
    var ring = false

    static func corner(_ size: CGFloat) -> CGFloat { size * 0.16 }

    /// Looked up, not drawn from a stand-in: never in the test host (no
    /// library, no network).
    private var looksUp: Bool { image == nil && (!artist.isEmpty || url != nil) && !AppRuntime.isUnitTesting }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner(size), style: .continuous)
        ZStack {
            ChatCoverFill(title: title, image: image, size: size)
            if looksUp {
                RemoteCover(url: url, symbol: "music.note", lookup: (title, artist), persistentID: persistentID)
            }
            if let motion {
                MotionArtworkView(url: motion, placement: .fill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            if ring {
                RoundedRectangle(cornerRadius: Self.corner(size) * 1.4, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.9), lineWidth: max(1.5, size * 0.035)).padding(-size * 0.08)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ChatCoverFill: View {
    let title: String
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        if let image {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
        } else {
            let hue = ChatScreen.hue(for: title)
            ZStack {
                LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.8),
                                        Color(hue: (hue + 0.1).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.38)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(title.first.map { String($0).uppercased() } ?? "♪")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }
}

// MARK: - Sidebar

private struct ChatSidebar: View {
    @ObservedObject var search: ChatSearch
    @ObservedObject var player: DesktopPlayerModel
    let compact: Bool
    let hide: () -> Void
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @FocusState private var searchFocused: Bool

    var body: some View {
        let upNext = ChatScreen.upNext(player.queue)
        let played = ChatScreen.played(player.queue)
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                ChatCompactSidebar(upNext: upNext, player: player, hide: hide)
            } else {
                HStack {
                    Text("Up next").font(.system(size: 20, weight: .bold))
                    Spacer()
                    ChatIconButton(symbol: "sidebar.left", label: "Hide the sidebar", action: hide)
                }
                .padding(.horizontal, 18).padding(.top, 40)
                ChatSearchField(search: search, focused: $searchFocused)
                    .padding(.horizontal, 12).padding(.top, 14)
                ChatScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        if search.isSearching {
                            ChatSearchResults(search: search)
                        } else {
                            if !played.isEmpty {
                                ChatPlayedRow(items: Array(played.prefix(8)), player: player)
                            }
                            HStack {
                                Text("Songs").font(.system(size: 15, weight: .bold))
                                Spacer()
                                if player.shuffleOn {
                                    Text("Shuffle").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                                }
                            }
                            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 4)
                            ChatNowRow()
                            ForEach(Array(upNext.enumerated()), id: \.element.id) { position, item in
                                Button { player.play(item) } label: {
                                    ChatRow(title: item.title, detail: ChatScreen.detail(item, position: position),
                                            cover: ChatCover(title: item.title, artist: item.artist, persistentID: item.persistentID, size: 52), selected: false)
                                }
                                .buttonStyle(.plain)
                                .disabled(!item.isPlayable)
                                .help(item.isPlayable ? "Play \(item.title) now" : "")
                            }
                            if upNext.isEmpty {
                                Text(nowPlaying.current == nil ? "Nothing playing" : "Nothing queued after this song")
                                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                                    .padding(.horizontal, 18).padding(.top, 10)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
        .foregroundStyle(.white)
        .background(Color(white: 0.05))
        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1) }
    }
}

private struct ChatCompactSidebar: View {
    let upNext: [PlayerQueueItem]
    let player: DesktopPlayerModel
    let hide: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ChatIconButton(symbol: "sidebar.left", label: "Hide the sidebar", action: hide).padding(.top, 40)
            ChatScroll {
                VStack(spacing: 12) {
                    ForEach(upNext) { item in
                        Button { player.play(item) } label: { ChatCover(title: item.title, artist: item.artist, persistentID: item.persistentID, size: 48) }
                            .buttonStyle(.plain)
                            .disabled(!item.isPlayable)
                            .help("\(item.title) · \(item.artist)")
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ChatSearchField: View {
    @ObservedObject var search: ChatSearch
    var focused: FocusState<Bool>.Binding
    @Environment(\.chatScreenStill) private var still

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.55))
            if still {
                Text(search.isSearching ? search.query : "Search songs")
                    .foregroundStyle(.white.opacity(search.isSearching ? 1 : 0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Search songs", text: $search.query)
                    .textFieldStyle(.plain)
                    .focused(focused)
                    .onSubmit { if let first = search.results.first { search.play(first) } }
            }
            if search.isSearching {
                Button { search.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear the search")
            }
        }
        .font(.system(size: 15))
        .padding(.horizontal, 12).frame(height: 36)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

private struct ChatSearchResults: View {
    @ObservedObject var search: ChatSearch

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(search.results) { result in
                HStack(spacing: 0) {
                    Button { search.play(result) } label: {
                        ChatRow(title: result.title,
                                detail: [result.artist, result.inLibrary ? "In your library" : (result.kind == .album ? "Album" : "")]
                                    .filter { !$0.isEmpty }.joined(separator: " · "),
                                cover: ChatCover(title: result.title, artist: result.artist, url: result.artworkURL, size: 52), selected: false)
                    }
                    .buttonStyle(.plain)
                    .help("Play \(result.title) now")
                    if search.canQueueNext(result) {
                        ChatIconButton(symbol: "text.line.first.and.arrowtriangle.forward",
                                       label: "Play \(result.title) next") {
                            Task { await search.queueNext(result) }
                        }
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.trailing, 12)
                    }
                }
            }
            if let note = search.note {
                Text(note).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 18).padding(.top, 10)
            }
            switch search.status {
            case .searching:
                Text("Searching…").font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                    .padding(.horizontal, 18).padding(.top, 10)
            case .message(let words):
                Text(words).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 18).padding(.top, 10)
            case .idle:
                if !search.results.isEmpty {
                    Text("Return plays the first now").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                        .padding(.horizontal, 18).padding(.top, 8)
                }
            }
        }
        .padding(.top, 8)
    }
}

/// Songs that played: a row of covers along the top.
private struct ChatPlayedRow: View {
    let items: [PlayerQueueItem]
    let player: DesktopPlayerModel

    var body: some View {
        ChatScroll(axis: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(items) { item in
                    Button { player.play(item) } label: {
                        VStack(spacing: 5) {
                            Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                                .frame(maxWidth: 80)
                            ChatCover(title: item.title, artist: item.artist, persistentID: item.persistentID, size: 58)
                            Text(item.artist).font(.system(size: 11)).lineLimit(1).frame(width: 74)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.isPlayable)
                    .help("Played: \(item.title)")
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.top, 14)
    }
}

/// The song playing: its line now as the conversation's last message.
private struct ChatNowRow: View {
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var lyrics = LyricsViewModel.shared

    var body: some View {
        if let track = nowPlaying.current {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let index = lyrics.activeLineIndex(at: nowPlaying.playbackTime())
                let line = index.flatMap { lyrics.lines.indices.contains($0) ? lyrics.lines[$0].text : nil } ?? ""
                ChatRow(title: track.title, detail: line.isEmpty ? "\(track.artist) · now" : "\(line) · now",
                        cover: ChatCover(title: track.title, image: nowPlaying.currentTrackArtwork, size: 52),
                        selected: true)
            }
        }
    }
}

private struct ChatRow: View {
    let title: String
    let detail: String
    let cover: ChatCover
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: selected ? .semibold : .regular)).lineLimit(1)
                Text(detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).frame(height: 68)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.white.opacity(0.1) : .clear)
        .contentShape(Rectangle())
    }
}

private struct ChatIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

// MARK: - Header

private struct ChatHeader: View {
    let sidebarHidden: Bool
    let showSidebar: () -> Void
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor

    var body: some View {
        let track = nowPlaying.current
        HStack(spacing: 14) {
            if sidebarHidden {
                ChatIconButton(symbol: "sidebar.left", label: "Show the sidebar", action: showSidebar)
                    .padding(.leading, 62)
            }
            ChatCover(title: track?.title ?? "", image: nowPlaying.currentTrackArtwork,
                      motion: nowPlaying.currentMotionArtwork?.square, size: 54, ring: track != nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(track?.title ?? "Nothing playing").font(.system(size: 17, weight: .semibold)).lineLimit(1)
                if let artist = track?.artist, !artist.isEmpty {
                    Text(artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                if let track, track.duration > 0, !track.isStream {
                    ChatSeekBar(duration: track.duration).padding(.top, 3)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 18) {
                ChatIconButton(symbol: "backward.fill", label: "Previous", action: { nowPlaying.previousTrack() })
                ChatIconButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill",
                               label: nowPlaying.isPlaying ? "Pause" : "Play", action: { nowPlaying.playPause() })
                ChatIconButton(symbol: "forward.fill", label: "Next", action: { nowPlaying.nextTrack() })
            }
            .disabled(!nowPlaying.canControlPlayback)
        }
        .foregroundStyle(.white)
        .padding(.leading, sidebarHidden ? 0 : 18).padding(.trailing, 18).padding(.top, 10)
        .frame(height: 96)
        .background(Color(white: 0.05))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
    }
}

/// The seek bar under the song's name: drag or click to seek.
private struct ChatSeekBar: View {
    let duration: Double
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @State private var dragging: Double?
    static let width: CGFloat = 260

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !nowPlaying.isPlaying || dragging != nil)) { _ in
            let position = dragging ?? nowPlaying.playbackPosition()
            let fraction = CGFloat(min(1, max(0, position / duration)))
            HStack(spacing: 8) {
                Text(ChatScreen.clock(position)).font(.system(size: 11).monospacedDigit())
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2)).frame(height: 3)
                    Capsule().fill(Color.white).frame(width: Self.width * fraction, height: 3)
                    Circle().fill(Color.white).frame(width: 10, height: 10).offset(x: Self.width * fraction - 5)
                }
                .frame(width: Self.width, height: 14)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in dragging = Double(min(1, max(0, value.location.x / Self.width))) * duration }
                    .onEnded { value in
                        nowPlaying.seek(to: Double(min(1, max(0, value.location.x / Self.width))) * duration)
                        dragging = nil
                    })
                .allowsHitTesting(nowPlaying.canControlPlayback)
                Text(ChatScreen.clock(duration)).font(.system(size: 11).monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.6))
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(ChatScreen.clock(nowPlaying.playbackPosition())) of \(ChatScreen.clock(duration))")
    }
}

// MARK: - The chat

/// The music video (else the cover, blurred) behind the lyrics' thread.
private struct ChatPane: View {
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var video = MusicVideoController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ChatBackdrop(source: video.source(for: nowPlaying.current), artwork: nowPlaying.currentTrackArtwork,
                             paused: !nowPlaying.isPlaying, still: reduceMotion)
                ChatThreadStage(size: geo.size)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
}

private struct ChatBackdrop: View {
    let source: MusicVideoSource?
    let artwork: NSImage?
    let paused: Bool
    let still: Bool

    var body: some View {
        if let source {
            MusicVideoBackground(source: source, paused: paused, dim: 0, blur: 0, still: still, artwork: artwork)
        } else {
            ZStack {
                LinearGradient(colors: [Color(white: 0.1), .black], startPoint: .top, endPoint: .bottom)
                MusicVideoBackdropView(artwork: artwork, videoID: nil)
            }
        }
    }
}

/// The lyrics as the Text messages thread, on the lyric clock and pace the
/// wallpaper's stage runs on (`LyricStage`), in the cover's colours (as the
/// floating lyrics take them), whatever layout the wallpaper uses.
private struct ChatThreadStage: View {
    let size: CGSize
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var lyrics = LyricsViewModel.shared
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var songOffsets = SongOffsets.shared
    @ObservedObject private var palette = FloatingLyricsPalette.shared
    @StateObject private var pace = LyricPace()

    var body: some View {
        let base = LyricViewportMetrics(size: size).baseSize
        let look = FloatingLyricsLook(grid: palette.grid, track: nowPlaying.current,
                                      wordsPerSecond: lyrics.wordsPerSecond)
        let interval = settings.effectiveAnimationRate.interval
        TimelineView(.animation(minimumInterval: pace.interval(full: interval), paused: pace.rests)) { timeline in
            let now = pace.wall(timeline.date.timeIntervalSinceReferenceDate)
            let offsets = settings.lyricOffset + songOffsets.offset(for: lyrics.currentQuery)
            let time = LyricClock.shared.time(wall: now, raw: nowPlaying.playbackTime() + offsets,
                                              playing: nowPlaying.isPlaying)
            LyricLayer(time: time, baseSize: base, maxWidth: size.width * 0.94, maxHeight: size.height * 0.96,
                       mood: look.mood, accent: look.accent, trackSeed: look.seed, wall: now,
                       palette: look.cover.artworkStops, pace: pace, titleMode: .none,
                       reportsLayout: false, sceneLayout: .textMessages)
                .frame(width: size.width, height: size.height)
        }
    }
}
