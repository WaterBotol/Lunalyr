import SwiftUI
import Combine

private typealias P = LunalyrDesign.Player

extension PlayerKind {
    /// The colour each player is known by, so the switch reads at a glance.
    var tint: Color {
        switch self {
        case .appleMusic: return Color(red: 0.98, green: 0.26, blue: 0.40)
        case .spotify: return Color(red: 0.12, green: 0.84, blue: 0.38)
        case .vlc: return Color(red: 1.0, green: 0.53, blue: 0.0)
        case .swinsian: return Color(red: 0.35, green: 0.62, blue: 1.0)
        case .vox: return Color(red: 0.98, green: 0.36, blue: 0.22)
        case .safari, .chrome, .arc, .brave, .edge:
            return WebTabMemory.shared.entry(for: self)?.service.tint ?? Color(red: 0.62, green: 0.70, blue: 1.0)
        }
    }

    /// The switch's label: the web player last seen in a browser, else "Web".
    var shortName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .safari, .chrome, .arc, .brave, .edge: return WebTabMemory.shared.entry(for: self)?.service.displayName ?? "Web"
        default: return displayName
        }
    }
}

extension WebService {
    var tint: Color {
        switch self {
        case .youTubeMusic: return Color(red: 1.0, green: 0.2, blue: 0.2)
        case .soundCloud: return Color(red: 1.0, green: 0.47, blue: 0.1)
        case .amazonMusic: return Color(red: 0.15, green: 0.82, blue: 0.85)
        }
    }
}

/// Set while the hit mask is drawn: scroll views come out blank in an image,
/// so the mask is told to paint plain blocks where they are.
private struct MaskRenderKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var playerMaskRender: Bool {
        get { self[MaskRenderKey.self] }
        set { self[MaskRenderKey.self] = newValue }
    }
}

/// What the player draws of the song: the monitor's, or a preview's.
struct PlayerNow: Equatable {
    var track: NowPlayingMonitor.Track?
    var isPlaying = false
    /// The player that is playing it.
    var player: PlayerKind?
    var artwork: NSImage?
    var canControl = true
    var idleTitle = "Nothing playing"
}

/// The player that lives on the desktop: the cover itself. The artwork fills
/// the card to its edges and melts into its own colours at the foot, where
/// the song, the seek bar and the controls are. Search and the queue open in
/// the same card, at the same size: the cover draws up into its corner, the
/// song beside it, and the list has the rest.
struct DesktopPlayerView: View {
    static let column = CGFloat(ScrubMath.barWidth)
    static let padding: CGFloat = 24
    static let width: CGFloat = column + 2 * padding
    static let radius: CGFloat = P.Radius.card
    /// The card, the same height whatever is open in it.
    static let height: CGFloat = width + 148
    /// The cover, drawn up into the corner while search or the queue is open.
    static let thumb: CGFloat = 52

    /// Where the card's top sits in the panel (centred on the screen).
    static func cardTop(panelHeight: CGFloat, cardHeight: CGFloat = height) -> CGFloat {
        max(0, (panelHeight - cardHeight) / 2)
    }

    /// The song's titles while the seek bar's capsules are up over them:
    /// all but gone, so the capsules read.
    static func titleOpacity(dimmed: Bool) -> Double { dimmed ? 0.08 : 1 }

    @ObservedObject var model: DesktopPlayerModel
    let displayID: CGDirectDisplayID
    @ObservedObject private var hover = HoverState.shared
    @ObservedObject private var options = DesktopOptions.shared
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var lyrics = LyricsViewModel.shared
    @ObservedObject private var readings = RomanizationOptions.shared
    @Environment(\.playerMaskRender) private var maskRender
    @Environment(\.playerPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.playerLookOverride) private var lookOverride
    @FocusState private var searchFocused: Bool
    /// Not observed here: the bar redraws itself; the titles only follow
    /// `ScrubActivity`, which changes when hover or a drag starts and ends.
    @State private var scrub: ScrubController
    /// The rise on appearing is only set while hidden, so leaving is a plain fade.
    @State private var riseArmed = true
    @State private var noteTrigger = 0
    @State private var playToggle = OptimisticToggle()
    @State private var toggleRefresh = 0
    /// The queue row a Next press moved to before the player answered.
    @State private var optimisticCurrent: String?
    @State private var pendingCoverToggle: Task<Void, Never>?
    @State private var pointer = PlayerPointer()

    init(model: DesktopPlayerModel, displayID: CGDirectDisplayID, scrub: ScrubController? = nil) {
        self.model = model
        self.displayID = displayID
        _scrub = State(initialValue: scrub ?? ScrubController(displayID: displayID))
    }

    private var look: PlayerLook {
        lookOverride ?? PlayerLook(reduceMotion: systemReduceMotion, reduceTransparency: systemReduceTransparency,
                                   increaseContrast: contrast == .increased)
    }

    /// The song as drawn: a preview's, else the monitor's.
    private var now: PlayerNow {
        if let fixture = preview?.now { return fixture }
        return PlayerNow(track: nowPlaying.current, isPlaying: nowPlaying.isPlaying, player: nowPlaying.activePlayer,
                         artwork: nowPlaying.currentTrackArtwork, canControl: nowPlaying.canControlPlayback,
                         idleTitle: nowPlaying.idleTitle)
    }

    private var style: PlayerStyle { preview?.style ?? .shown(chosen: options.playerStyle, layout: options.playerStyle == nil ? PlayerStyle.layout(on: displayID) : nil) }
    private var isBook: Bool { style == .book }

    /// The next songs, whose covers stand behind the card.
    private var sleeves: [PlayerQueueItem] {
        guard now.track != nil else { return [] }
        return PlayerSleeves.next(queue: model.queue, orderKnown: orderKnown, current: optimisticCurrent ?? playingRow.map { model.queue[$0].id })
    }

    private var orderKnown: Bool { preview != nil || model.showsUpNext || !model.shuffleOn }
    /// The queue's row of the song on the card.
    private var playingRow: Int? {
        now.track.flatMap { PlayerSleeves.row(of: PlayerFace.key(title: $0.title, artist: $0.artist), in: model.queue) }
    }

    private var playingKind: PlayerKind { now.player ?? model.player }

    private var pane: DesktopPlayerModel.Pane {
        model.showsSearch ? .search : model.showsQueue ? .queue : .song
    }

    var body: some View {
        let shown = preview != nil || hover.showsPlayer(on: displayID, searching: model.isPinned)
        let look = self.look
        let now = self.now
        let palette = ArtworkPalette.of(now.track == nil ? nil : now.artwork)
        GeometryReader { proxy in
            VStack(spacing: 0) {
                Color.clear.frame(height: Self.cardTop(panelHeight: proxy.size.height))
                card(now: now, palette: palette, shown: shown)
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.playerLook, look)
        .environment(\.playerPalette, palette)
        // Faded as one: the foil and the weave lie over other layers.
        .compositingGroup()
        .opacity(shown ? 1 : 0)
        .offset(y: shown || !riseArmed || look.reduceMotion ? 0 : P.Motion.rise)
        .animation(PlayerMotion.reveal(shown: shown, reduceMotion: look.reduceMotion), value: shown)
        .animation(P.Motion.pane(reduceMotion: look.reduceMotion), value: pane)
        .onChange(of: shown) { _, now in shownChanged(now) }
        .onChange(of: searchFocused) { _, focused in
            guard !maskRender, preview == nil else { return }
            PlayerInteraction.shared.searchFocused = focused
            // Opened from the keyboard, Tab may move on to the player's
            // buttons: the panel keeps the keyboard until Esc.
            if !focused && !model.openedFromKeyboard { ControlPanelController.shared.releaseKeyboard() }
        }
        .onChange(of: model.searchFocusRequest) { _, _ in
            guard !maskRender, preview == nil, hover.showsPlayer(on: displayID, searching: model.isPinned) else { return }
            searchFocused = true
        }
        .onChange(of: contextKey, initial: true) { _, _ in
            if !maskRender && preview == nil { scrub.update(scrubContext) }
        }
        .onChange(of: now.isPlaying) { _, playing in
            playToggle.reconcile(actual: playing, now: Self.uptime)
        }
        .onChange(of: model.playNoteToken) { _, _ in noteTrigger += 1 }
        .onChange(of: model.queue) { _, queue in
            if let optimisticCurrent, queue.first(where: \.isCurrent)?.id == optimisticCurrent { self.optimisticCurrent = nil }
        }
        .onAppear { if !maskRender && preview == nil { registerKeys() } }
        .onDisappear { if !maskRender && preview == nil { PlayerKeyboard.shared.unregister(displayID) } }
    }

    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    private func shownChanged(_ now: Bool) {
        guard !maskRender, preview == nil else { return }
        if now {
            riseArmed = false
            model.refreshQueue()
            registerKeys()
        } else {
            searchFocused = false
            scrub.pointerExited()
            // The queue closes with the player; a typed search stays.
            model.closePane()
            // Re-armed out of sight, after the fade.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 260_000_000)
                guard !hover.showsPlayer(on: displayID, searching: model.isPinned) else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { riseArmed = true }
            }
            ControlPanelController.shared.releaseKeyboard()
        }
    }

    // MARK: Seek context

    private var canSeek: Bool { now.player != nil && now.canControl }

    private var trackKey: String {
        guard let track = now.track else { return "" }
        return "\(track.title)|\(track.artist)|\(track.persistentID ?? "")|\(Int(track.duration))"
    }

    private var lyricOffset: Double {
        Settings.shared.lyricOffset + SongOffsets.shared.offset(for: lyrics.currentQuery)
    }

    /// Changes only when what the bar draws for the song does.
    private struct ContextKey: Equatable {
        var track: String
        var duration: Double
        var canSeek: Bool
        var lines: Int
        var first: Double
        var last: Double
        var offset: Double
        var display: RomanizationOptions.Display
        var readings: Int
    }

    private var contextKey: ContextKey {
        // A preview brings its own bar, and never reads the app's lyrics or settings.
        guard preview == nil else {
            return ContextKey(track: "", duration: 0, canSeek: false, lines: 0, first: 0, last: 0, offset: 0,
                              display: .off, readings: 0)
        }
        return ContextKey(track: trackKey, duration: now.track?.duration ?? 0, canSeek: canSeek,
                   lines: lyrics.lines.count, first: lyrics.lines.first?.start ?? 0, last: lyrics.lines.last?.start ?? 0,
                   offset: lyricOffset, display: readings.display, readings: lyrics.romanized.count)
    }

    private var scrubContext: ScrubController.Context {
        let track = now.track
        let readingsOn = readings.display != .off
        let romanized: [Int: String] = readingsOn ? lyrics.romanized.mapValues { words in
            words.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        } : [:]
        let lines = ScrubLine.lines(from: lyrics.lines, offset: lyricOffset, romanized: romanized)
        return ScrubController.Context(duration: track?.duration ?? 0, trackKey: trackKey,
                                       lines: readingsOn ? lines : lines.map { var line = $0; line.romanized = nil; return line },
                                       canSeek: canSeek && !(track?.isStream ?? true) && !(track?.isAdvert ?? true),
                                       romanization: readings.display)
    }

    // MARK: Card

    private func card(now: PlayerNow, palette: ArtworkPalette, shown: Bool) -> some View {
        let style = self.style, open = pane != .song
        // The ground drifts while there is music and someone to see it.
        let alive = shown && !look.reduceMotion && preview == nil && displayedPlaying
        let sleeves = maskRender ? [] : self.sleeves
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        return ZStack(alignment: .topLeading) {
            if maskRender {
                // Every point of the card takes the click, never Finder.
                Color.black
            } else {
                PlayerBackdrop(artwork: now.track == nil ? nil : now.artwork, palette: palette, open: open, moving: alive)
                // Framed, the cover lies on the card's own ground.
                if !style.melts, !open, now.track != nil, now.artwork != nil { PlayerGround(artwork: now.artwork, palette: palette, moving: alive).opacity(PlayerStyle.framedGround) }
                if isBook, open { PlayerWeave(everywhere: true) }
                if style == .framed { PlayerMount() }
            }
            coverButton(now: now, whole: pane == .song)
            if !maskRender, style.melts, now.track != nil, now.artwork != nil {
                PlayerFoot(artwork: now.artwork, palette: palette, moving: alive && pane == .song).opacity(pane == .song ? 1 : 0)
            }
            if !maskRender, isBook, !open { PlayerWeave() }
            if !maskRender, !style.melts, !open { PlayerBevel(palette: palette) }
            if !maskRender, style.melts { PlayerLight(pointer: pointer, on: !look.reduceMotion).opacity(pane == .song ? 1 : 0) }
            if !maskRender, isBook { PlayerBinding(artwork: now.track == nil ? nil : now.artwork, palette: palette, pointer: pointer) }
            Group {
                switch pane {
                case .song: songPane(now: now, palette: palette, shown: shown)
                case .search, .queue: listPane(now: now)
                }
            }
            .frame(width: Self.column, height: Self.height - 2 * Self.padding, alignment: .bottomLeading)
            .padding(Self.padding)
            .offset(y: open ? 0 : style.foot)
            .transition(.opacity)
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .clipShape(shape)
        .overlay { if !maskRender { PlayerRim() } }
        .overlay(shape.strokeBorder(P.Line.hairline(look), lineWidth: P.Line.width))
        .onContinuousHover { phase in
            guard !maskRender, !look.reduceMotion else { return }
            if case .active(let point) = phase { pointer.moved(to: point) } else { pointer.moved(to: nil) }
        }
        .shadow(color: maskRender ? .clear : P.Shadow.cardColor, radius: P.Shadow.cardRadius, y: P.Shadow.cardY)
        .modifier(PlayerSwipeCover(displayID: maskRender ? 0 : displayID))
        .background(alignment: .top) {
            if !maskRender {
                PlayerGlow(artwork: now.track == nil ? nil : now.artwork, playing: displayedPlaying)
                    .animation(P.Motion.settle, value: displayedPlaying)
                PlayerSleeves(items: sleeves, covers: preview?.covers)
                    .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.emphasised, reduceMotion: look.reduceMotion), value: sleeves)
                    .modifier(PlayerSwipeCover(displayID: displayID))
            }
        }
        .overlay(alignment: .top) {
            PlayerNoteToast(note: model.playNote, trigger: noteTrigger, alwaysShown: preview != nil,
                            announce: { model.speak($0, for: .note(model.playNoteToken)) })
                .alignmentGuide(.top) { $0[.bottom] + 12 + PlayerSleeves.step * CGFloat(sleeves.count) }
        }
        .onChange(of: now) { old, now in songChanged(from: old, to: now) }
        .onChange(of: shown && pane == .song) { _, there in if !maskRender, !there { PlayerSwipe.shared.leaves(displayID) } }
        .task(id: facesKey(shown: shown)) { await prepareFaces(shown: shown) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lunalyr player")
    }

    // MARK: The cards a swipe can bring

    /// Whether the cards move here: not under Reduce Motion, nor in a still.
    private var swipes: Bool { !maskRender && !look.reduceMotion && preview?.swipes ?? true }

    private func facesKey(shown: Bool) -> [String] {
        guard shown, swipes else { return [] }
        return [style.rawValue, trackKey, now.artwork == nil ? "" : "cover", before?.key ?? ""] + ahead.map(\.id)
    }

    /// The songs after this one, a few further than are shown.
    private var ahead: [PlayerQueueItem] {
        guard orderKnown, let at = playingRow else { return [] }
        return Array(model.queue[(at + 1)...].prefix(5))
    }

    /// The song before this one: the one above it in a list played in order,
    /// else the one it came on after. (Music goes to the song before; the
    /// others may only start this one over.)
    private var before: PlayerFaces.Song? {
        guard playingKind == .appleMusic || preview != nil, let track = now.track else { return nil }
        return model.listed(before: PlayerFace.key(title: track.title, artist: track.artist)).map(PlayerFaces.Song.init) ?? PlayerFaces.shared.last
    }

    private var screenScale: CGFloat {
        NSScreen.screens.first { $0.versoDisplayID == displayID }?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// The song playing, the next two, and what a skip finds of them.
    private func prepareFaces(shown: Bool) async {
        // The hit mask is this view drawn again, every two seconds while the
        // pointer is over it: it took the player's songs away each time, and
        // a swipe then moved nothing until the song or the queue had changed.
        guard !maskRender else { return }
        guard swipes else { PlayerSwipe.shared.players[displayID] = nil; return }
        guard shown, let track = now.track else { return }
        // (Nothing either side of a station; nor the last song's card for it.)
        guard !track.isStream, !track.isAdvert else { PlayerSwipe.shared.players[displayID] = nil; return }
        let faces = PlayerFaces.shared, covers = preview?.covers, artwork = now.artwork, look = self.look, style = self.style, scale = screenScale
        let current = PlayerFaces.Song(track)
        // (The model says so in the app, whether the player shows or not.)
        if preview != nil { faces.plays(current) }
        let next = ahead, songs = next.map(PlayerFaces.Song.init), before = before, queue = model.queue
        let model = model, hover = hover, displayID = displayID, inPreview = preview != nil
        PlayerSwipe.shared.players[displayID] = PlayerSwipe.Player(current: current.key, ahead: songs, before: before,
            takes: { model.pane == .song && !model.isSearching && (inPreview || hover.showsPlayer(on: displayID, searching: model.isPinned)) },
            face: { faces.now($0, scale: scale, look: look, style: style) },
            sleeve: { faces.sleeve($0, scale: scale, look: look) },
            picture: { picture(of: now, live: true) })
        if let artwork { faces.keep(artwork, of: current) }
        var wanted = [current]
        wanted += songs.prefix(PlayerSleeves.shown)
        if let before { wanted.append(before) }
        let cover: @MainActor (PlayerFaces.Song) async -> NSImage? = { song in
            if song.isSame(as: current) { return artwork }
            if let covers { return queue.first { PlayerFace.key(title: $0.title, artist: $0.artist) == song.key }.flatMap { covers[$0.id] } }
            return await PlayerFaces.cover(of: song)
        }
        // Their covers at once, for a swipe that will not wait; the cards
        // once the player is up, or the song has come in.
        faces.find(wanted, cover: cover)
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }
        await faces.prepare(wanted, scale: scale, look: look, style: style, cover: cover)
        guard !Task.isCancelled else { return }
        _ = PlayerSwipeShadow.picture(scale: scale)
    }

    private func album(of track: NowPlayingMonitor.Track) -> String? { track.album.flatMap { $0.isEmpty || $0 == track.title ? nil : $0 } }

    /// The card as a picture: as it is now (`live`), or as it was with an
    /// earlier song on it.
    private func picture(of now: PlayerNow, live: Bool) -> PlayerFace? {
        guard let track = now.track else { return nil }
        let palette = ArtworkPalette.of(now.artwork), key = PlayerFace.key(title: track.title, artist: track.artist)
        var seek = PlayerFaceSeek(elapsed: PlayerSwipe.shared.elapsed[displayID].flatMap { $0.song == key ? $0.elapsed : nil } ?? 0, duration: track.duration, showsRemaining: model.showsRemaining)
        if live { seek.live = (scrub, ScrubRowKind.of(track: track, canSeek: canSeek), palette.fromArtwork ? palette.accentColor : playingKind.tint) }
        let view = PlayerFaceView(title: track.title, artist: track.artist, album: album(of: track), artwork: now.artwork, style: style, seek: seek,
                                  playing: live ? displayedPlaying : now.isPlaying, canControl: now.canControl, pointer: pointer)
        return PlayerFaces.picture(view, scale: screenScale, look: look).map { PlayerFace(song: key, picture: $0) }
    }

    /// Another song on the card, however it came on, or its cover.
    private func songChanged(from old: PlayerNow, to now: PlayerNow) {
        guard swipes else { return }
        func plain(_ track: NowPlayingMonitor.Track?) -> NowPlayingMonitor.Track? { track.flatMap { $0.isStream || $0.isAdvert ? nil : $0 } }
        guard let track = plain(now.track) else { PlayerSwipe.shared.leaves(displayID); return }
        let song = PlayerFace.key(title: track.title, artist: track.artist), was = plain(old.track).map { PlayerFace.key(title: $0.title, artist: $0.artist) }
        guard was != song || old.artwork !== now.artwork else { return }
        if let artwork = now.artwork { PlayerFaces.shared.keep(artwork, of: .init(track)) }
        PlayerSwipe.shared.shows(song, whole: now.artwork != nil, on: displayID,
            was: { was == nil ? nil : picture(of: old, live: false) },
            // (Made later perhaps, with another song on: that one's cover is not for this card.)
            made: { PlayerFaces.shared.now(.init(track), scale: screenScale, look: look, style: style, cover: now.artwork ?? (nowPlaying.artworkTrack?.isSameTrack(as: track) == true ? nowPlaying.artwork : nil)) })
    }

    // MARK: Cover

    /// The cover: the whole top of the card, melting away at its foot, or
    /// (`whole` false) small in the corner over search or the queue.
    private func coverButton(now: PlayerNow, whole: Bool) -> some View {
        let side = !whole ? Self.thumb : style.melts ? Self.width : PlayerStyle.framedCover, fills = whole && style.melts
        return Button(action: coverClicked) {
            coverImage(now: now, whole: whole)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: fills ? 0 : whole ? PlayerStyle.framedRadius : P.Radius.cover, style: .continuous))
                // Paused, it rests: a little darker and greyer.
                .saturation(displayedPlaying || now.track == nil ? 1 : 0.72)
                .brightness(displayedPlaying || now.track == nil ? 0 : -0.07)
                .mask { PlayerCoverMelt(whole: fills) }
                .contentShape(Rectangle())
        }
        .buttonStyle(CoverButtonStyle())
        .animation(look.reduceMotion ? nil : P.Motion.settle, value: displayedPlaying)
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.emphasised, reduceMotion: look.reduceMotion), value: now.artwork.map(ObjectIdentifier.init))
        .padding(fills ? 0 : Self.padding)
        .disabled(now.track == nil)
        .help(now.track == nil ? "" : "Click to play or pause, double-click to open \(playingKind.shortName)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(now.track.map { $0.artist.isEmpty ? "Cover, \($0.title)" : "Cover, \($0.title) by \($0.artist)" }
                            ?? now.idleTitle)
        .accessibilityHint(now.track == nil ? "" : "Plays or pauses. Double-click opens \(playingKind.shortName)")
        .accessibilityAddTraits(.isButton)
        // (An element of its own loses the button's press.)
        .accessibilityAction { playPause() }
        .accessibilityAction(named: displayedPlaying ? "Pause" : "Play") { playPause() }
        .accessibilityAction(named: "Open \(playingKind.shortName)") { openPlayerApp() }
    }

    private func fills(_ whole: Bool) -> Bool { whole && style.melts }

    @ViewBuilder
    private func coverImage(now: PlayerNow, whole: Bool) -> some View {
        if now.track != nil, let artwork = now.artwork {
            PlayerCoverLean(pointer: pointer, on: whole && !look.reduceMotion && !maskRender) {
                Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            }
            // The next cover comes forward from behind, over the last.
            .id(ObjectIdentifier(artwork))
            .transition(look.reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.925, anchor: .top)), removal: .opacity))
        } else {
            ZStack {
                Color.white.opacity(fills(whole) ? 0 : P.Fill.placeholder)
                Image(systemName: now.track?.isStream == true ? "dot.radiowaves.left.and.right" : "music.note")
                    .font(.system(size: whole ? 84 : 20, weight: .light)).foregroundStyle(P.Ink.quaternary.color(look))
                    .offset(y: fills(whole) ? -30 : 0)
            }
        }
    }

    /// A click on the cover plays or pauses; a double-click brings the
    /// player's app forward instead (Sleeve's convention). The single click
    /// waits out a short double-click window for that.
    private func coverClicked() {
        PlayerInteraction.shared.noteClick()
        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
            pendingCoverToggle?.cancel()
            pendingCoverToggle = nil
            openPlayerApp()
            return
        }
        pendingCoverToggle?.cancel()
        let wait = min(NSEvent.doubleClickInterval, 0.3)
        pendingCoverToggle = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            playPause()
        }
    }

    private func openPlayerApp() {
        guard !AppRuntime.isUnitTesting, preview == nil,
              let kind = nowPlaying.activePlayer ?? nowPlaying.transportTarget else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: kind.bundleID).first?.activate()
    }

    // MARK: Song

    private func songPane(now: PlayerNow, palette: ArtworkPalette, shown: Bool) -> some View {
        let kind = ScrubRowKind.of(track: now.track, canSeek: canSeek)
        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            ScrubActivityReader(activity: scrub.activity) { activity in
                titles(now: now)
                    .opacity(Self.titleOpacity(dimmed: activity.capsulesUp && kind == .seekable))
                    .animation(activity.capsulesUp ? P.Motion.feedbackOut : P.Motion.feedback,
                               value: activity.capsulesUp)
            }
            if kind != .hidden {
                seekRow(kind: kind, shown: shown)
                    .padding(.top, style.songGap)
            }
            controlsRow
                .padding(.top, style.controlsGap)
        }
    }

    private func titles(now: PlayerNow) -> some View {
        let track = now.track
        let artist = track?.artist ?? "Search to start something"
        let album = track?.album.flatMap { $0.isEmpty || $0 == track?.title ? nil : $0 }
        return VStack(alignment: isBook ? .center : .leading, spacing: 2) {
            if isBook { PlayerOrnament(palette: palette).padding(.bottom, 5) }
            Text(track?.title ?? now.idleTitle)
                .font(P.TypeScale.song(style))
                .lineLimit(1).minimumScaleFactor(0.7)
            if !artist.isEmpty || album != nil {
                Text([artist, album ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                    .font(P.TypeScale.artist(style))
                    .foregroundStyle(P.Ink.secondary.color(look)).lineLimit(1)
            }
        }
        .frame(maxWidth: isBook ? .infinity : nil)
        .accessibilityElement(children: .combine)
    }

    private func seekRow(kind: ScrubRowKind, shown: Bool) -> some View {
        let accent = palette.fromArtwork ? palette.accentColor : playingKind.tint
        return ScrubRow(controller: scrub, kind: kind, tint: accent, isPlaying: displayedPlaying, shown: shown,
                        showsRemaining: $model.showsRemaining)
    }

    private var palette: ArtworkPalette { ArtworkPalette.of(now.track == nil ? nil : now.artwork) }

    // MARK: Transport

    private var displayedPlaying: Bool {
        _ = toggleRefresh
        return playToggle.displayed(actual: now.isPlaying, now: Self.uptime)
    }

    /// The glyph flips now; the player's answer settles it, or after 1.5 s
    /// the glyph goes back to the truth.
    private func playPause() {
        guard preview == nil else { return }
        playToggle.press(actual: nowPlaying.isPlaying, now: Self.uptime)
        nowPlaying.playPause()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((OptimisticToggle.timeout + 0.05) * 1_000_000_000))
            playToggle.reconcile(actual: nowPlaying.isPlaying, now: Self.uptime)
            toggleRefresh += 1
        }
    }

    /// Next moves the queue's highlight at once when what comes next is
    /// known (Music with its Up Next read, or shuffle off), and the bar goes to 0:00. Otherwise the
    /// press shows and the real change moves things, so nothing shows a guess.
    private func skip(forward: Bool) {
        guard preview == nil, nowPlaying.current != nil else { return }
        if forward {
            if let next = DesktopPlayerModel.optimisticNext(queue: model.queue, shuffleOn: model.shuffleOn && !model.showsUpNext,
                                                             kind: nowPlaying.activePlayer) {
                optimisticCurrent = next
                scrub.showStart()
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if optimisticCurrent == next { optimisticCurrent = nil }
                }
            }
            nowPlaying.nextTrack()
        } else {
            nowPlaying.previousTrack()
        }
    }

    private func transport(_ size: PlayerTransport.Size) -> some View {
        PlayerTransport(size: size, canControl: now.canControl, hasSong: now.track != nil, isPlaying: displayedPlaying,
                        onPrevious: { skip(forward: false) }, onPlayPause: playPause, onNext: { skip(forward: true) })
    }

    private var controlsRow: some View {
        PlayerControlsRow(searchOpen: pane == .search, queueOpen: pane == .queue,
                          onSearch: { openSearch(toggle: true) }, onQueue: { model.toggle(.queue) }) {
            transport(.large)
        }
    }

    private func openSearch(toggle: Bool = false) {
        if toggle { model.toggle(.search) } else { model.pane = .search }
        if model.pane == .search { searchFocused = true }
    }

    private var switchKinds: [PlayerKind] {
        if let preview { return preview.kinds }
        return DesktopPlayerModel.switchKinds(
            installed: DesktopPlayerModel.installed, running: nowPlaying.runningPlayers,
            followed: nowPlaying.followedPlayers,
            webSeen: Set(PlayerKind.browsers.filter { WebTabMemory.shared.entry(for: $0) != nil }),
            active: nowPlaying.activePlayer, selected: model.player)
    }

    private func registerKeys() {
        let model = model, focus = $searchFocused
        PlayerKeyboard.shared.register(.init(
            scrub: scrub,
            playPause: { playPause() },
            track: { skip(forward: $0) },
            focusSearch: {
                model.pane = .search
                focus.wrappedValue = true
            },
            clearSearch: {
                // Esc ends a keyboard opening, whatever else it does.
                model.endKeyboardOpen()
                if !model.query.isEmpty || focus.wrappedValue {
                    model.query = ""
                    focus.wrappedValue = false
                    model.pane = .song
                    return true
                }
                guard model.pane != .song else { return false }
                model.pane = .song
                return true
            },
            hasResults: { model.isSearching && !model.results.isEmpty },
            moveSelection: { model.moveSelection(by: $0) },
            playSelection: { model.playSelection() },
            takesSwipes: {
                model.pane == .song && HoverState.shared.activeDisplayID == displayID && NowPlayingMonitor.shared.current != nil
            }), for: displayID)
    }

    // MARK: Search and the queue

    /// The song beside its small cover with the transport, over the list.
    private func listPane(now: PlayerNow) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(now.track?.title ?? now.idleTitle).font(P.TypeScale.rowTitle).lineLimit(1)
                    if let artist = now.track?.artist, !artist.isEmpty {
                        Text(artist).font(P.TypeScale.meta).foregroundStyle(P.Ink.secondary.color(look)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                transport(.small)
            }
            .padding(.leading, Self.thumb + 12)
            .frame(height: Self.thumb)
            Group {
                if pane == .search { searchColumn } else { queueColumn(now: now) }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var searchColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                PlayerPicker(kinds: switchKinds, selected: model.player) { model.player = $0 }
                Spacer(minLength: 0)
                PaneCloseButton(label: "Close search") {
                    model.query = ""
                    searchFocused = false
                    model.pane = .song
                }
            }
            PlayerSearchField(query: $model.query, focused: $searchFocused, player: model.player,
                              shownFocused: preview?.searchFocused ?? searchFocused) { model.playSelection() }
            PlayerResultsList(results: model.results, status: model.status, selection: model.selection,
                              player: model.player,
                              announce: { model.speak($0, for: .status(model.statusRevision)) }) { model.play($0) }
        }
        .onAppear { if !maskRender && preview == nil { searchFocused = true } }
    }

    private func queueColumn(now: PlayerNow) -> some View {
        let items: [PlayerQueueItem]
        var footnote: String?
        if model.queue.isEmpty, let track = now.track {
            // A player that shares no queue (Spotify): just what is playing.
            items = [PlayerQueueItem(id: "now", title: track.title, artist: track.artist, index: 0, isCurrent: true)]
            footnote = DesktopPlayerModel.emptyQueueMessage(for: playingKind)
        } else {
            items = model.queue
            if items.isEmpty { footnote = DesktopPlayerModel.emptyQueueMessage(for: playingKind) }
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Queue").font(P.TypeScale.rowTitle).foregroundStyle(P.Ink.primary.color(look))
                Spacer(minLength: 0)
                if model.shuffleOn, !model.showsUpNext, !model.queue.isEmpty {
                    Label("Playlist order, shuffle is on", systemImage: "shuffle")
                        .font(P.TypeScale.tag)
                        .help("Shuffle is on: this is the playlist\u{2019}s order, not the order songs will play in")
                }
                PaneCloseButton(label: "Close queue") { model.pane = .song }
            }
            .foregroundStyle(P.Ink.tertiary.color(look))
            .padding(.leading, 6)
            PlayerQueueList(items: items, optimisticCurrent: optimisticCurrent, isPlaying: displayedPlaying,
                            artwork: now.artwork, footnote: footnote, onTap: queueTapped)
        }
    }

    private func queueTapped(_ item: PlayerQueueItem) {
        PlayerInteraction.shared.noteClick()
        let isCurrent = optimisticCurrent.map { $0 == item.id } ?? item.isCurrent
        if isCurrent { playPause() } else { model.play(item) }
    }
}

/// Redraws its content only when hover over the bar, a drag or a key's
/// time capsule starts or ends.
private struct ScrubActivityReader<Content: View>: View {
    @ObservedObject var activity: ScrubActivity
    @ViewBuilder let content: (_ activity: ScrubActivity) -> Content

    var body: some View { content(activity) }
}

/// Reveal and dismiss: in on a soft spring with no bounce, out quicker as a
/// plain fade. Under Reduce Motion, short fades.
enum PlayerMotion {
    static func reveal(shown: Bool, reduceMotion: Bool) -> Animation {
        P.Motion.reveal(shown: shown, reduceMotion: reduceMotion)
    }
}

/// Set by previews drawn offscreen: made-up songs, covers by id and the
/// scene behind the glass; lists draw as plain rows (scroll views come out
/// blank in an image), and AppKit-backed pieces (mouse tracking, the text
/// field) are left out. Never set in the app.
struct PlayerPreview: Equatable {
    var covers: [String: NSImage] = [:]
    /// The song, instead of the monitor's.
    var now: PlayerNow?
    /// The players the switch offers.
    var kinds: [PlayerKind] = [.appleMusic, .spotify]
    /// The search field drawn with the keyboard in it.
    var searchFocused = false
    /// What the glass shows through, placed in the `PlayerPreview.space`
    /// coordinate space: an image can't draw the system's materials.
    var backdrop: AnyView?
    /// The card it is drawn as.
    var style = PlayerStyle.standard
    /// Whether its cards move, on a stage of the preview's own.
    var swipes = false

    static let space = "playerPreviewScene"

    static func == (lhs: PlayerPreview, rhs: PlayerPreview) -> Bool {
        lhs.covers == rhs.covers && lhs.now == rhs.now
            && lhs.kinds == rhs.kinds && lhs.searchFocused == rhs.searchFocused
            && (lhs.backdrop == nil) == (rhs.backdrop == nil) && lhs.style == rhs.style && lhs.swipes == rhs.swipes
    }
}

private struct PlayerPreviewKey: EnvironmentKey { static let defaultValue: PlayerPreview? = nil }
extension EnvironmentValues {
    var playerPreview: PlayerPreview? {
        get { self[PlayerPreviewKey.self] }
        set { self[PlayerPreviewKey.self] = newValue }
    }
}

/// A cover gives a little on mouse-down, so the press is felt at once even
/// when the click waits to see whether it is a double-click.
struct CoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(configuration.isPressed ? P.Motion.press : P.Motion.release,
                       value: configuration.isPressed)
    }
}

/// A song's own cover, straight from the Music library: the exact artwork of
/// that track, not a guess by name. Covers asked for together (a strip
/// coming into view) are read in one script; a cover scrolled away before its
/// turn is not read at all.
enum LibraryArtwork {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 160
        return cache
    }()
    private static let batcher = ArtworkBatcher(desk: .shared)
    /// Covers in rows are drawn small; a library
    /// cover can be thousands of pixels, decoded on the main thread.
    static let maxPixelSize = 400

    /// The cover's own bytes, for where it is drawn large.
    static func data(persistentID id: String) async -> Data? { await batcher.data(for: id) }

    static func image(persistentID id: String) async -> NSImage? {
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let data = await batcher.data(for: id), data.count > 100,
              let decoded = await ArtworkImage.decodeDetached(data, maxPixelSize: maxPixelSize) else { return nil }
        let image = ArtworkImage.image(decoded)
        cache.setObject(image, forKey: id as NSString)
        return image
    }

    /// Covers read at most per script, so one reply stays a sensible size.
    static let batchSize = 8

    /// Reads the artwork of each track by persistent ID. A track that is
    /// gone or has no artwork is left out; anything worse (a timeout) ends
    /// the script, rather than waiting for every cover in turn.
    static func script(for ids: [String]) -> PlayerScript {
        let list = ids.map(ScriptText.quoted).joined(separator: ", ")
        let source = PlayerScriptSource.query(AppleMusicSearch.bundleID, """
        set found to {}
        repeat with idItem in {\(list)}
        set wantedID to contents of idItem
        try
        set t to first track of library playlist 1 whose persistent ID is wantedID
        if (count of artworks of t) > 0 then set end of found to {wantedID, data of artwork 1 of t}
        on error number errorNumber
        if errorNumber is not in \(PlayerScriptSource.tolerated) then error number errorNumber
        end try
        end repeat
        return {"ok", found}
        """)
        return PlayerScript(name: "desktop-player.artwork", source: source, cacheable: false)
    }

    static func parse(_ reply: NSAppleEventDescriptor) -> [String: Data] {
        let items = reply.scriptItems
        guard items.first?.scriptText == "ok", items.count >= 2 else { return [:] }
        var covers: [String: Data] = [:]
        for row in items[1].scriptItems {
            let fields = row.scriptItems
            guard fields.count >= 2, let id = fields[0].scriptText else { continue }
            covers[id] = fields[1].data
        }
        return covers
    }
}

/// Gathers cover requests into batches for `ScriptDesk`.
final class ArtworkBatcher: @unchecked Sendable {
    private let desk: ScriptDesk
    private let lock = NSLock()
    /// Who waits for each track's cover.
    private var waiters: [String: [UUID: CheckedContinuation<Data?, Never>]] = [:]
    /// Tracks asked for, oldest first, not yet in a script.
    private var order: [String] = []
    private var inFlight: [String] = []
    private var scheduled = false

    init(desk: ScriptDesk) {
        self.desk = desk
    }

    func data(for id: String) async -> Data? {
        let token = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                add(id, token, continuation)
            }
        } onCancel: {
            remove(id, token)
        }
    }

    private func add(_ id: String, _ token: UUID, _ continuation: CheckedContinuation<Data?, Never>) {
        if Task.isCancelled { continuation.resume(returning: nil); return }
        lock.lock()
        if waiters[id] == nil, !inFlight.contains(id) { order.append(id) }
        waiters[id, default: [:]][token] = continuation
        let start = !scheduled
        scheduled = true
        lock.unlock()
        if start { Task { await flush() } }
    }

    private func remove(_ id: String, _ token: UUID) {
        lock.lock()
        let continuation = waiters[id]?.removeValue(forKey: token)
        if waiters[id]?.isEmpty == true { waiters[id] = nil }
        lock.unlock()
        continuation?.resume(returning: nil)
    }

    /// The tracks still wanted, oldest first, for the script about to run.
    private func takeBatch() -> PlayerScript? {
        lock.lock(); defer { lock.unlock() }
        order.removeAll { waiters[$0] == nil }
        let ids = Array(order.prefix(LibraryArtwork.batchSize))
        order.removeFirst(ids.count)
        inFlight = ids
        return ids.isEmpty ? nil : LibraryArtwork.script(for: ids)
    }

    /// Hands each waiter its cover (nil when there was none); true while more are wanted.
    private func settle(_ covers: [String: Data]) -> Bool {
        lock.lock()
        var done: [(CheckedContinuation<Data?, Never>, Data?)] = []
        for id in inFlight {
            for continuation in (waiters.removeValue(forKey: id) ?? [:]).values { done.append((continuation, covers[id])) }
        }
        inFlight = []
        order.removeAll { waiters[$0] == nil }
        let more = !order.isEmpty
        if !more { scheduled = false }
        lock.unlock()
        for (continuation, data) in done { continuation.resume(returning: data) }
        return more
    }

    private func flush() async {
        // A strip comes into view a few covers at a time; let them gather.
        try? await Task.sleep(nanoseconds: 40_000_000)
        while true {
            let covers: [String: Data]
            if let reply = try? await desk.run(for: .appleMusic, priority: .artwork, polling: true, make: { [self] in takeBatch() }) {
                covers = LibraryArtwork.parse(reply)
            } else {
                covers = [:]
            }
            let more = settle(covers)
            guard more else { return }
        }
    }
}

/// Covers found by name, once each, for songs that carry neither a cover
/// address nor a library id. Only the same song on the same album is
/// accepted (`ArtworkProvider.bestMatch`); otherwise the tile stays plain
/// rather than show the wrong album. Only the song's own title and artist are
/// sent.
enum CoverLookup {
    private static let cache = NSCache<NSString, NSURL>()

    /// Case, accents, spaces and punctuation ignored.
    static func normal(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    static func url(for song: NowPlayingMonitor.Track) async -> URL? {
        let key = "\(song.title)|\(song.artist)|\(song.album ?? "")".lowercased() as NSString
        if let hit = cache.object(forKey: key) { return hit as URL }
        guard let url = AppleMusicSearch.searchURL("\(song.title) \(song.artist)", entity: "song", limit: 50),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let found = try? JSONDecoder().decode(ArtworkProvider.SearchResponse.self, from: data),
              let art = ArtworkProvider.bestMatch(in: found.results, title: song.title, artist: song.artist, album: song.album, duration: song.duration)?.artworkUrl100,
              let large = URL(string: art.replacingOccurrences(of: "100x100", with: "400x400")) else { return nil }
        cache.setObject(large as NSURL, forKey: key)
        return large
    }
}

/// A cover that downloads itself, with a plain tile while it does. Order of
/// trust: its own address, the library's artwork for that exact track, then
/// an exact-match lookup by name.
struct RemoteCover: View {
    let url: URL?
    let symbol: String
    var lookup: NowPlayingMonitor.Track?
    /// Behind the card, and as large: the picture its own card will have.
    /// (In rows that would be a large one for every line.)
    var large = false
    var persistentID: String?
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.white.opacity(P.Fill.placeholder))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
            } else {
                Image(systemName: symbol).foregroundStyle(.white.opacity(P.Ink.quaternary.opacity(increaseContrast: false)))
            }
        }
        .animation(LunalyrDesign.Motion.standard, value: image)
        .clipShape(RoundedRectangle(cornerRadius: P.Radius.thumb, style: .continuous))
        .task(id: "\(url?.absoluteString ?? "")|\(persistentID ?? "")|\(lookup?.title ?? "")|\(lookup?.artist ?? "")|\(lookup?.album ?? "")") {
            image = nil
            if large, let lookup {
                let cover = await PlayerFaces.cover(of: .init(lookup))
                if !Task.isCancelled { image = cover }
                return
            }
            if url == nil, let persistentID, let art = await LibraryArtwork.image(persistentID: persistentID) {
                image = art
                return
            }
            guard !Task.isCancelled else { return }
            var address = url
            if address == nil, let lookup { address = await CoverLookup.url(for: lookup) }
            guard let address, let (data, _) = try? await URLSession.shared.data(from: address),
                  let decoded = await ArtworkImage.decodeDetached(data, maxPixelSize: LibraryArtwork.maxPixelSize), !Task.isCancelled else { return }
            image = ArtworkImage.image(decoded)
        }
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(P.Fill.selected) : Color.clear,
                        in: RoundedRectangle(cornerRadius: P.Radius.row, style: .continuous))
    }
}
