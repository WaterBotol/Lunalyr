import SwiftUI
import CoreGraphics

@MainActor
struct NowPlayingView: View {
    let displayID: CGDirectDisplayID
    @ObservedObject var renderActivity: WindowRenderActivity
    var isSettingsPreview = false
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var lyricsVM = LyricsViewModel.shared
    @ObservedObject private var tone = LyricTone.shared
    @ObservedObject private var hover = HoverState.shared
    /// The app's settings; a test passes its own, which then stand for
    /// the display's look too.
    @ObservedObject var settings: Settings = .shared
    /// Passed to the web scenes, so a test can host this view with its own.
    /// Also decides where a music video plays ("Heavy scenes on main
    /// display only").
    @ObservedObject var visualizerPreferences: VisualizerPreferences = .shared
    @ObservedObject private var musicVideo = MusicVideoController.shared
    @ObservedObject private var mainDisplay = MainDisplayMonitor.shared
    // Read the current envelope on a scheduled frame. Subscribing to every
    // meter publication would trigger extra wallpaper redraws outside it.
    @ObservedObject private var readingOptions = RomanizationOptions.shared
    @ObservedObject private var songOffsets = SongOffsets.shared
    /// This display's look (`lyricDisplay`): its wallpaper, scenes and
    /// text backing; the monitor Settings edits when no display is set.
    @SurfaceStyle(.wallpaper) private var look
    /// The chat screen (`ChatScreen`): on displays whose lyrics use Text
    /// messages, the wallpaper and its lyrics fill the chat, under a header
    /// and beside a sidebar.
    @ObservedObject private var chatState = ChatScreenState.shared
    @AppStorage(ChatScreen.sidebarKey) private var chatSidebarShown = true
    @Environment(\.karaokeTopInset) private var chatTop
    private var wall: Settings { settings === Settings.shared ? look.settings : settings }
    private var scenes: VisualizerPreferences {
        visualizerPreferences === VisualizerPreferences.shared ? look.visualizer : visualizerPreferences
    }
    private var desktopOptions: DesktopOptions { look.desktop }
    @ObservedObject private var floatingOptions = FloatingLyricsOptions.shared
    /// Published when an effect finishes compiling, so a crossfade into it
    /// can start.
    @ObservedObject private var effects = ShaderPipelineCache.shared
    @StateObject private var backdrop = BackdropLuminance()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var extras = LunalyrExtras.shared
    /// Just the wallpaper: no lyrics, and colours of its own (`WallpaperOnly`).
    @ObservedObject private var alone = WallpaperOnly.shared
    /// The hour the wallpaper alone was last looked at, which picks for what a song would.
    @State private var aloneHour = 0
    @ObservedObject private var karaokeOptions = KaraokeOptions.shared
    @ObservedObject private var karaokeScreen = KaraokeScreen.shared
    /// Karaoke's drama compilations: whether there is a part to show.
    @ObservedObject private var dramas = KaraokeDramaReel.shared
    /// Whether this display's menu bar takes a strip of the wallpaper over it.
    @ObservedObject private var menuBarCover = MenuBarCoverState.shared
    @State private var stripMirrors = WallpaperStripMirrors()
    @State private var paletteGeneration = UUID()
    /// What the layer on screen measured of the frame it drew behind the
    /// lyrics (`StageMeter`): GPU effects and visualisers only.
    @State private var drawnStage: DrawnStage?
    /// A Book page covers the lyric stage (`BookCoversWallpaper`): the
    /// wallpaper under its paper is paused and hidden.
    @State private var bookCovers = false
    /// A layout's own ground covers all of it for now (`GroundCoversWallpaper`).
    @State private var groundCovers = false
    /// Lyrics are drawn as high as the menu bar (`LyricsReachTop`).
    @State private var lyricsReachTop = false
    @State private var palette = ColorExtractor.fallbackHSBPalette
    /// The colours `palette` was made from (`ColorExtractor.varied`).
    @State private var paletteCover = ColorExtractor.fallbackHSBPalette
    @State private var wallpaperPalette = AlbumWallpaperPalette(grid: ColorExtractor.fallbackHSBPalette)
    @State private var previousWallpaperPalette: AlbumWallpaperPalette?
    @State private var paletteChangedAt = Date.distantPast
    @State private var hasAlbumPalette = false
    /// How much album tint was drawn when the palette last changed, so the
    /// album tint fades with the colours instead of popping in or out, even
    /// when the cover changes again mid-fade (it used to round to 0 or 1).
    @State private var albumTintAtChange = 0.0
    /// The cover the palette was last asked for, the track that cover is
    /// for, and whether its colours are still being taken.
    @State private var paletteRequest: (image: NSImage?, track: NowPlayingMonitor.Track?, inFlight: Bool)?
    /// The track whose cover's colours are applied: a song change's
    /// background waits until they are in.
    @State private var paletteTrack: NowPlayingMonitor.Track?
    /// The background layers on screen, bottom first, and their fades. It
    /// starts empty (an invisible placeholder) until the view appears.
    @State private var crossfade = BackgroundCrossfade<BackgroundLayer>(.generated(pattern: nil, seed: 0), ready: false,
                                                                        fadingInAt: .distantFuture)
    /// The mood and seed the background is chosen from: held across a song
    /// change until the new song's cover and lyrics are in, then kept for
    /// that recording, and kept while nothing plays (see
    /// `BackgroundChoiceHold`).
    @State private var choiceHold = BackgroundChoiceHold<NowPlayingMonitor.Track, BackgroundInputs?>(choice: nil)
    /// Layers whose view has drawn its first frame (visualisers, imported
    /// pictures): the crossfade into one waits for it.
    @State private var drawnLayers: Set<BackgroundLayer> = []
    /// A layer whose first frame took longer than `firstFrameWait`: shown
    /// anyway rather than holding the old one forever.
    @State private var firstFrameOverdue: BackgroundLayer?
    /// The song whose music video took longer than `musicVideoWait` to
    /// find: its surface falls back meanwhile.
    @State private var musicVideoOverdue: NowPlayingMonitor.Track?
    @State private var viewportSize: CGSize = .zero
    /// Renewed at natural breaks to keep the shader's clock small.
    @State private var shaderEpoch = 0
    @State private var shaderEpochStartedAt = Date()
    /// Bumped when a fade or notice ends, so a quiet frame clock can stop.
    @State private var clockCheck = 0

    /// The background crossfade: the surface fade, or a short dissolve under
    /// Reduce Motion (`WallpaperTransition`).
    private var backgroundFadeDuration: TimeInterval { WallpaperTransition.fadeDuration(reduceMotion: reduceMotion) }
    private static let paletteFadeDuration: TimeInterval = WallpaperMotion.surfaceFade
    /// How long the "no lyrics" notice stays up, and how long it takes to go.
    private static let noticeHoldDuration: TimeInterval = WallpaperMotion.noticeHold
    private static let noticeFadeDuration: TimeInterval = WallpaperMotion.noticeFade
    private static let idleHoldDuration: TimeInterval = WallpaperMotion.idleNoticeHold
    /// How long a crossfade waits for a layer's first frame.
    static let firstFrameWait: TimeInterval = WallpaperTransition.firstFrameWait
    /// How long a song change in Music video holds what is on screen for
    /// the song's video before showing the fallback wallpaper.
    static let musicVideoWait: TimeInterval = WallpaperTransition.videoLookupWait
    /// The cover each music video layer was shown with, so a video held on
    /// its last frame after a song change keeps its own backdrop (shown
    /// whole) rather than the next song's.
    @State private var videoCovers: [MusicVideoSource: NSImage] = [:]
    /// A song opens on its cover (`MusicVideoOpening`).
    @StateObject private var opening = MusicVideoOpeningRun()
    /// Or on its title (`TitleOpening`).
    @StateObject private var titled = TitleOpeningRun()
    /// Ambient motion under Reduce Motion, matching the visualisers.
    private static let reducedMotionRate = 0.15
    /// How long the text backing takes to come or go when the lyric stage
    /// fills or empties at once.
    private static let backingFadeDuration: TimeInterval = 0.6

    /// A hidden or covered surface stops, and so do the desktop wallpapers
    /// while the user has paused them. The Settings preview keeps moving
    /// through that pause -- it is where changes are judged -- and stops
    /// only with its own window. System audio follows the same rule
    /// (`WindowRenderActivity.state`), so it runs exactly while a visualiser
    /// can be drawn. The Settings preview ignores the user's Pause wallpaper.
    private var renderingPaused: Bool {
        !renderActivity.shouldRender(pauseWhenCovered: wall.pauseWhenCovered,
                                     wallpaperPaused: !isSettingsPreview && extras.wallpaperPaused)
    }

    /// The wallpaper itself also stops under a Book page, which covers it
    /// (the lyrics keep `renderingPaused`).
    /// So does one that is drawn, while a layout's ground is over it; a
    /// music video keeps the song's time.
    private var backgroundPaused: Bool { renderingPaused || bookHides || groundCovers && !currentLayerIsVideo }
    private var currentLayerIsVideo: Bool {
        switch currentLayer { case .musicVideo, .musicVideoPending: return true; default: return false }
    }

    /// The page covers the wallpaper.
    private var bookHides: Bool { bookCovers }

    /// What the background should be right now. Changing any input -- the
    /// album gaining motion art, a settings change, the track's mood -- makes
    /// this differ from `currentLayer` and starts a crossfade.
    enum BackgroundLayer: Hashable {
        case desktop
        /// `still` shows the cover itself instead of its animation (Reduce
        /// Motion); `cover` is that song's cover, so a new one crossfades in.
        case motion(URL, still: Bool, cover: NSImage? = nil)
        case custom(URL)
        /// The song's music video, kept on the song's position.
        case musicVideo(MusicVideoSource)
        /// The video's stand-in (the cover's colours, dimmed) while the new
        /// song's video is being looked for, so a song change goes from one
        /// video to the next without the fallback wallpaper in between.
        case musicVideoPending
        /// A new epoch is the same effect restarted on a fresh clock.
        case shader(ShaderStyle, epoch: Int)
        /// `web` is where a web scene is drawn (live, or the native stand-in
        /// on another display); nil for the native scenes.
        case visualizer(AudioVisualizerStyle)
        case albumGradient
        /// "Your wallpaper" drawn as a picture where Karaoke keeps the window
        /// opaque (`KaraokeBackdrop.drawsDesktopPicture`): the display's
        /// desktop picture, over the cover's colours (all that shows when it
        /// can't be read).
        case karaokeDesktopPicture(URL?)
        /// Karaoke mode's videos from the owner's folder, muted.
        case karaokeVideos(URL)
        /// Karaoke mode's drama compilations from YouTube, muted
        /// (`KaraokeDramaBackground`). One layer for every part, so a cut
        /// is never a crossfade.
        case karaokeDramas
        /// `nil` pattern means colour field only. Each layer keeps its own
        /// seed, so the outgoing pattern keeps its geometry while it fades.
        case generated(pattern: BackgroundStyle?, seed: Int)

        /// Whether the wallpaper clock must redraw it every frame. Videos and
        /// still pictures draw themselves.
        var animatesWithClock: Bool {
            switch self {
            case .desktop, .motion, .custom, .musicVideo, .musicVideoPending, .karaokeVideos, .karaokeDramas,
                 .karaokeDesktopPicture: return false
            case .shader, .visualizer, .generated, .albumGradient: return true
            }
        }

        /// Of those, the ones that need nothing of the wallpaper's clock.
        var keepsOwnTime: Bool {
            switch self {
            case .shader, .visualizer, .generated, .albumGradient: return true
            default: return false
            }
        }

        /// Everything but Your wallpaper covers what is beneath it (each
        /// layer is drawn over its own black), so a crossfade between two of
        /// them leaves the outgoing one fully drawn under the incoming one.
        var isOpaque: Bool { self != .desktop }

        /// The kind of layer, for `SongStartLog` (no paths or URLs).
        var traceName: String {
            switch self {
            case .desktop: return "your wallpaper"
            case .motion(_, let still, _): return still ? "motion cover (still)" : "motion cover"
            case .custom: return "imported picture"
            case .musicVideo: return "music video"
            case .musicVideoPending: return "music video stand-in"
            case .shader(let style, let epoch): return "effect \(style.rawValue) #\(epoch)"
            case .visualizer(let style): return "visualiser \(style.rawValue)"
            case .albumGradient: return "album gradient"
            case .karaokeDesktopPicture(let url): return url == nil ? "your wallpaper (cover colours)" : "your wallpaper (drawn)"
            case .karaokeVideos: return "karaoke videos"
            case .karaokeDramas: return "karaoke dramas"
            case .generated(let pattern, let seed): return "generated \(pattern.map { "\($0.rawValue)" } ?? "colour") \(seed)"
            }
        }
    }

    /// What a song's background is chosen from (see `BackgroundChoiceHold`).
    struct BackgroundInputs: Equatable {
        var mood: TrackMood
        var seed: Int
    }

    private var desiredLayer: BackgroundLayer {
        if let karaoke = karaokeLayer { return karaoke }
        let wallpaper = wallpaperLayer
        // Your wallpaper is clear; where Karaoke keeps the window opaque it
        // is drawn instead, never left black.
        guard wallpaper == .desktop, !isSettingsPreview,
              KaraokeBackdrop.drawsDesktopPicture(karaoke: extras.karaoke, background: karaokeOptions.background,
                                                  raised: isKaraokeScreen) else { return wallpaper }
        return .karaokeDesktopPicture(desktopPictureURL)
    }

    /// This display's desktop picture.
    private var desktopPictureURL: URL? {
        NSScreen.screens.first { $0.versoDisplayID == displayID }.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
    }

    /// The wallpaper as chosen, without Karaoke's own background.
    private var wallpaperLayer: BackgroundLayer {
        // Read once: on battery each read asks IOKit for the power source.
        let mode = wall.effectiveBackgroundMode
        if mode == .musicVideo {
            // Under a Book page, which hides all of it, no video is loaded:
            // a player starting up, unseen, just as each song did.
            if bookCovers, musicVideoHere != nil || awaitsMusicVideo { return .musicVideoPending }
            if let source = musicVideoHere { return .musicVideo(source) }
            if awaitsMusicVideo { return .musicVideoPending }
            // No video for this song, or kept off this display: whatever
            // was chosen before Music video, under the same power rules.
            return layer(for: Settings.effectiveMode(wall.musicVideoFallback, under: wall.powerConstraint))
        }
        return layer(for: mode)
    }

    /// Karaoke mode's background in place of the wallpaper's own, or nil
    /// for the wallpaper as chosen: the song's music video, else the drama
    /// compilations, else the owner's wallpaper (`KaraokeBackdrop.pick`); or
    /// always the dramas or the owner's videos. Never in Settings' preview.
    private var karaokeLayer: BackgroundLayer? {
        guard extras.karaoke, !isSettingsPreview else { return nil }
        let background = karaokeOptions.background
        let musicVideoSource = background == .musicVideo ? musicVideoHere : nil
        let folder = karaokeOptions.videoFolder
        let pick = KaraokeBackdrop.pick(background, musicVideo: musicVideoSource != nil,
                                        awaitingMusicVideo: background == .musicVideo && awaitsMusicVideo,
                                        dramas: dramasHere, dramasOnScreen: currentLayer == .karaokeDramas,
                                        myVideosUsable: background == .myVideos && KaraokeVideoFolder.isUsable(folder))
        switch pick {
        case .wallpaper: return nil
        case .musicVideo: return musicVideoSource.map { .musicVideo($0) }
        case .musicVideoPending: return .musicVideoPending
        case .dramas: return .karaokeDramas
        case .myVideos: return folder.map { .karaokeVideos($0) }
        }
    }

    /// The dramas have a part to show, and this display plays them (one
    /// display only: `KaraokeBackdrop.showsDramas`).
    private var dramasHere: Bool {
        dramas.available && KaraokeBackdrop.showsDramas(
            display: isSettingsPreview ? nil : displayID, karaokeScreen: karaokeScreen.raised,
            showsMusicVideoHere: showsMusicVideoHere, choice: wall.musicVideoDisplays, main: mainDisplay.id)
    }

    /// The raised karaoke screen shows the video whatever "Show the video
    /// on" says.
    private var isKaraokeScreen: Bool {
        extras.karaoke && karaokeScreen.raised == displayID
    }

    /// The playing song's video is still being looked for, for a surface
    /// that would show it (see `musicVideoWait`).
    private var awaitsMusicVideo: Bool {
        guard let track = nowPlaying.current, musicVideoOverdue != track else { return false }
        return musicVideoLookupPending && showsMusicVideoHere
    }

    /// The video controller is looking for the playing song's video, or
    /// has not caught up with the song change yet (it still shows the last
    /// song's video, which `source(for:)` does not return for this one).
    private var musicVideoLookupPending: Bool {
        guard nowPlaying.current != nil else { return false }
        switch musicVideo.status {
        case .searching, .showing: return true
        case .off, .idle, .missing: return false
        }
    }

    /// Whether this surface shows music videos at all (display choice).
    private var showsMusicVideoHere: Bool {
        if isKaraokeScreen { return true }
        // Placement does not depend on the video, so any source asks it.
        return MusicVideoController.placement(source: .youTube(""), preview: isSettingsPreview,
                                       heavyScenesOnMainDisplayOnly: scenes.heavyScenesOnMainDisplayOnly,
                                       choice: wall.musicVideoDisplays, displays: mainDisplay.displays,
                                       display: effectDisplay, mainDisplay: mainDisplay.id) != nil
    }

    /// The song's video, when this surface shows it.
    private var musicVideoHere: MusicVideoSource? {
        if isKaraokeScreen { return musicVideo.source(for: nowPlaying.current) }
        return MusicVideoController.placement(source: musicVideo.source(for: nowPlaying.current), preview: isSettingsPreview,
                                       heavyScenesOnMainDisplayOnly: scenes.heavyScenesOnMainDisplayOnly,
                                       choice: wall.musicVideoDisplays, displays: mainDisplay.displays,
                                       display: effectDisplay, mainDisplay: mainDisplay.id)
    }

    /// The type drawn, with Music video resolved to the video or its fallback.
    private var drawnMode: Settings.BackgroundMode {
        let mode = wall.effectiveBackgroundMode
        guard mode == .musicVideo, musicVideoHere == nil, !awaitsMusicVideo else { return mode }
        return Settings.effectiveMode(wall.musicVideoFallback, under: wall.powerConstraint)
    }

    private func layer(for mode: Settings.BackgroundMode) -> BackgroundLayer {
        if mode == .auto,
           let motion = nowPlaying.motionArtwork, wall.motionArtworkEnabled,
           !wall.excludesMotion(artist: nowPlaying.current?.artist,
                                    album: nowPlaying.current?.album) {
            // Portrait displays get the tall rendition when the album has a
            // dependable one.
            return .motion(motion.rendition(portrait: prefersTallArtwork), still: reduceMotion,
                           cover: reduceMotion ? nowPlaying.currentTrackArtwork : nil)
        }
        let inputs = backgroundInputs
        let mood = inputs.mood
        let seed = inputs.seed
        if mode == .desktop { return .desktop }
        if mode == .custom, CustomWallpaperStore.isAvailable(wall.customWallpaperPath) {
            return .custom(URL(fileURLWithPath: wall.customWallpaperPath))
        }
        if mode == .visualizer {
            return .visualizer(wall.audioVisualizerStyle)
        }
        if mode == .shader || (mode == .auto && mood.energy > 0.72) {
            return .shader(wall.resolvedShader(for: mood, seed: seed), epoch: shaderEpoch)
        }
        if mode == .colourOnly {
            return wall.albumGradientWallpaper ? .albumGradient : .generated(pattern: nil, seed: 0)
        }
        return .generated(pattern: wall.resolvedPattern(for: mood), seed: seed)
    }

    private var trackSeed: Int {
        TrackMood.seed(title: nowPlaying.current?.title ?? "", artist: nowPlaying.current?.artist ?? "")
    }

    private var artworkSaturation: Double {
        guard !palette.isEmpty else { return 0.5 }
        return palette.map(\.y).reduce(0, +) / Double(palette.count)
    }

    private var mood: TrackMood {
        TrackMood.derive(
            genre: nowPlaying.current?.genre,
            wordsPerSecond: lyricsVM.wordsPerSecond,
            artworkSaturation: artworkSaturation,
            seed: trackSeed
        )
    }

    /// The playing song's inputs as they stand now.
    private var liveInputs: BackgroundInputs { BackgroundInputs(mood: mood, seed: trackSeed) }

    /// What the background is chosen from: the held choice, once there is
    /// one (see `choiceHold`).
    private var backgroundInputs: BackgroundInputs {
        guard !alone.isOn else {
            let seed = TrackMood.seed(title: "wallpaper", artist: String(aloneHour))
            return BackgroundInputs(mood: TrackMood.derive(genre: nil, wordsPerSecond: 0, artworkSaturation: artworkSaturation, seed: seed), seed: seed)
        }
        return choiceHold.choice ?? liveInputs
    }

    /// The playing song's cover colours are applied and its lyrics are no
    /// longer loading: its background can be chosen.
    private var backgroundInputsSettled: Bool {
        guard let track = nowPlaying.current, let paletteTrack, paletteTrack.isSameTrack(as: track) else { return false }
        return !lyricsVM.isLoading
    }

    private struct SettleKey: Equatable {
        let track: NowPlayingMonitor.Track?
        let settled: Bool
    }

    /// Takes the playing song's background choice once its inputs settle
    /// (or `settleLimit` passes). A new song's effect clock is renewed in
    /// the same step, so a song change is one crossfade.
    private func settleBackgroundChoice() {
        var hold = choiceHold
        if hold.update(track: nowPlaying.current, choice: liveInputs, settled: backgroundInputsSettled, now: Date()) {
            renewShaderClock(.trackChange)
        }
        if hold != choiceHold { choiceHold = hold }
    }

    private var currentLayer: BackgroundLayer { crossfade.current }

    /// Whether `layer` has something to draw. A crossfade into a layer that
    /// has never had anything to draw waits instead of fading towards an
    /// empty view (see `BackgroundCrossfade`): an effect compiling on this
    /// surface's GPU; a visualiser, picture, animated cover or music video
    /// until its first frame is up; the video stand-in while there is
    /// anything else to hold (`WallpaperTransition`). `firstLayer`: the
    /// surface's first layer, with nothing beneath it to hold.
    private func canDraw(_ layer: BackgroundLayer, firstLayer: Bool = false) -> Bool {
        var compiled = true
        if case .shader(let style, _) = layer { compiled = effects.isSettled(style, display: effectDisplay) }
        return WallpaperTransition.canDraw(layer.transitionGate, firstFrameDrawn: drawnLayers.contains(layer),
                                           overdue: firstFrameOverdue == layer, firstLayer: firstLayer,
                                           compiled: compiled, overOpaque: shownLayerIsOpaque)
    }

    /// The layer on screen beneath any held one covers the desktop.
    private var shownLayerIsOpaque: Bool {
        crossfade.entries.last(where: \.isReady)?.layer.isOpaque ?? true
    }

    /// `layer` is the one being faded to, still held for its first frame:
    /// drawn at no opacity yet.
    private func isHeld(_ layer: BackgroundLayer) -> Bool {
        WallpaperTransition.revealsAtOnce(isCurrent: crossfade.current == layer, held: crossfade.isHeld)
    }

    /// Notes the cover shown with the playing song's video (see `videoCovers`).
    private func rememberVideoCover() {
        guard let artwork = nowPlaying.artwork, let track = nowPlaying.artworkTrack,
              let source = musicVideo.source(for: track), videoCovers[source] !== artwork else { return }
        videoCovers[source] = artwork
    }

    /// A generated layer's reading of what it drew behind the lyrics.
    struct DrawnStage: Equatable {
        var layer: BackgroundLayer
        var value: Double
        /// How bright its brightest parts are (`StageMeter.Reading.spots`).
        var spots = 0.0
    }

    /// Keeps `layer`'s readings, when it is the layer on screen (the one a
    /// crossfade is heading to); the layer fading out reports none.
    private func stageMeasured(_ layer: BackgroundLayer) -> ((StageMeter.Reading) -> Void)? {
        guard layer == currentLayer else { return nil }
        return { value in
            let reading = DrawnStage(layer: layer, value: value.mean, spots: value.spots)
            if drawnStage != reading {
                drawnStage = reading
                BackdropLog.drawn(value.mean, layer: layer.traceName)
            }
        }
    }

    /// What `layer` measured behind the lyrics, if it is the layer that did.
    private func drawnBackdrop(for layer: BackgroundLayer) -> Double? {
        guard let drawnStage, drawnStage.layer == layer else { return nil }
        return drawnStage.value
    }

    /// Records that `layer`'s view has drawn, outside the view update that
    /// drew it.
    private func firstFrameDrawn(_ layer: BackgroundLayer) -> () -> Void {
        { if !drawnLayers.contains(layer) { drawnLayers.insert(layer) } }
    }

    /// A date for a fade that starts now: while the surface is paused,
    /// changes apply at once instead, so the still wallpaper shows the new
    /// layer and the new colours together, and resuming does not jump the
    /// last of a frozen fade.
    private var fadeStart: Date { renderingPaused ? .distantPast : Date() }

    private func prepareEffect(for layer: BackgroundLayer) {
        if case .shader(let style, _) = layer { effects.prepare(style, display: effectDisplay) }
    }

    /// The display whose GPU draws this surface's effects; the Settings
    /// preview takes the GPU the visualisers prefer.
    private var effectDisplay: CGDirectDisplayID? { isSettingsPreview ? nil : displayID }

    /// How much of the lyric stage is in use, following `lyricsSection`, so
    /// the text backing is drawn only behind something. Hidden lyrics leave
    /// nothing: the boolean, not the dissolve, so the backing eases out with
    /// them even while this frame clock is idle.
    private func stagePresence(at date: Date) -> Double {
        LyricStagePresence.presence(.init(
            hasTrack: nowPlaying.current != nil, idleSince: nowPlaying.idleSince,
            isLoading: lyricsVM.isLoading, hasTimedLines: !lyricsVM.lines.isEmpty,
            hasPlainLines: !lyricsVM.plainLines.isEmpty, notFound: lyricsVM.notFound,
            notFoundAt: lyricsVM.notFoundAt, noLyrics: wall.noLyrics, lyricsShown: extras.lyricsVisible && drawsLyrics),
            at: date, timing: .init(idleHold: Self.idleHoldDuration, noticeHold: Self.noticeHoldDuration,
                                    noticeFade: Self.noticeFadeDuration))
    }

    /// Whether this wallpaper draws the lyrics: as its display's choice
    /// says (`DisplayLyrics`), and always as the raised karaoke screen.
    private var drawsLyrics: Bool {
        !alone.isOn && Self.drawsLyrics(settingsPreview: isSettingsPreview,
                         choice: floatingOptions.choice(for: FloatingFrame.cachedKey(displayID)),
                         karaokeScreen: !isSettingsPreview && karaokeScreen.raised == displayID)
    }

    /// A wallpaper draws the lyrics when its display is set to Desktop
    /// lyrics or Both; the Settings preview always does, to show the style
    /// being edited. So does the karaoke screen (`KaraokeScreen`), whatever
    /// its display is set to: raised over everything, it covers that
    /// display's floating lyrics, and with Floating lyrics or None chosen
    /// there it showed the video or scene with no lyrics at all.
    nonisolated static func drawsLyrics(settingsPreview: Bool, choice: DisplayLyrics,
                                        karaokeScreen: Bool = false) -> Bool {
        settingsPreview || karaokeScreen || choice.onDesktop
    }

    private var prefersTallArtwork: Bool {
        let size = viewportSize.width > 0 ? viewportSize
            : NSScreen.screens.first { $0.versoDisplayID == displayID }?.frame.size ?? .zero
        return size.height > size.width
    }

    /// The Settings preview follows the desktop's frame rate, except while
    /// power is being saved.
    private var frameInterval: Double {
        isSettingsPreview && wall.sparesGPU ? 1.0 / 15 : wall.effectiveAnimationRate.interval
    }

    /// When the frame clock may stop: every visible layer draws itself or
    /// holds still, no lyric is advancing, and fades and notices are done.
    private var quietAfter: Date? {
        var ends: [Date] = []
        if let end = crossfade.fadesEnd(duration: backgroundFadeDuration) { ends.append(end) }
        ends.append(paletteChangedAt.addingTimeInterval(Self.paletteFadeDuration))
        if nowPlaying.current == nil, let since = nowPlaying.idleSince {
            ends.append(since.addingTimeInterval(Self.idleHoldDuration + Self.noticeFadeDuration))
        }
        if lyricsVM.notFound, wall.noLyrics == .notice, let at = lyricsVM.notFoundAt {
            ends.append(at.addingTimeInterval(Self.noticeHoldDuration + Self.noticeFadeDuration))
        }
        // An outgoing layer only needs the clock until its fade ends, which
        // is already one of the transition deadlines.
        return FrameClockPolicy.quietAfter(.init(
            backgroundAnimates: WallpaperTransition.backgroundAnimates(
                layers: crossfade.entries.map { (animates: animatesWithClock($0.layer), isReady: $0.isReady) },
                held: crossfade.isHeld),
            // (The lyrics keep a clock of their own, `LyricStage`: they need none of this one.)
            lyricsAdvance: false, transitionsEnd: ends))
    }

    /// Whether `layer` needs the frame clock: a still album gradient under
    /// Reduce Motion does not.
    private func animatesWithClock(_ layer: BackgroundLayer) -> Bool {
        layer.animatesWithClock && !(reduceMotion && layer == .albumGradient) && !keepsOwnTime(layer)
    }

    /// The scenes draw themselves from their display's own link (`SceneDrive`),
    /// and what only drifts has a clock to itself (`DriftingLayer`).
    private func keepsOwnTime(_ layer: BackgroundLayer) -> Bool { layer.keepsOwnTime }

    /// How fast they go.
    private var sceneDrive: SceneDrive {
        let speed = wall.effectSpeed
        return SceneDrive(interval: frameInterval, ambient: speed * (reduceMotion ? Self.reducedMotionRate : 1), speed: speed)
    }

    /// Whether the backgrounds listen: as chosen, or as chosen for the wallpaper alone.
    private var hearsSound: Bool { alone.isOn ? alone.hearsMusic : wall.audioReactiveEnabled }

    var body: some View {
        let isHovered = !isSettingsPreview && hover.isActive(on: displayID)
        let quietAfter = self.quietAfter
        // Read so that a passing quiet deadline re-evaluates this body.
        let _ = clockCheck
        let clockIdle = FrameClockPolicy.isIdle(quietAfter: quietAfter, now: Date())
        // Power state is read once per update, never once per frame.
        let economical = wall.sparesGPU
        let chat = !isSettingsPreview && !alone.isOn && chatState.displays.contains(FloatingFrame.cachedKey(displayID))
        GeometryReader { geometry in
            let mood = self.mood
            let chatLayout = chat ? ChatScreen.layout(in: geometry.size, top: chatTop, sidebarShown: chatSidebarShown) : nil
            // The wallpaper and its lyrics: the whole display, or the chat.
            let area = chatLayout?.pane.size ?? geometry.size

            // One timeline drives the gradient and the pattern so they share a
            // frame clock; the lyrics keep their own (see LyricStage). It stops
            // while the surface is hidden, and while nothing on it can change.
            FrameTimeline(interval: frameInterval, paused: backgroundPaused || clockIdle) { timeline in
                let now = timeline.date.timeIntervalSinceReferenceDate

                let speed = wall.effectSpeed
                // Reduce Motion slows the ambient wallpaper, as the
                // visualisers already slow themselves.
                let ambientSpeed = speed * (reduceMotion ? Self.reducedMotionRate : 1)
                // Kept steady: the shaders take this as `time`, where it drives
                // the slow breathing that must not lurch with the music.
                let colourPhase = VisualClock.gradient.advance(to: now, rate: ambientSpeed)
                // Ambient wallpapers and lyric gestures follow their own
                // continuous clocks. Only the dedicated visualiser consumes
                // audio; no global deformation or beat overlay remains.
                let flowPhase = VisualClock.ambientFlow.advance(to: now, rate: ambientSpeed * 0.70)
                let visualizerPhase = VisualClock.flow.advance(to: now, rate: speed * VisualClock.visualizerRate)
                let cover = wallpaperPalette(at: renderingPaused ? .distantFuture : Date(timeIntervalSinceReferenceDate: now))

                // Background switches are crossfaded from a timestamp
                // rather than a SwiftUI transition: this view is rebuilt
                // every frame by TimelineView, which discards transition
                // state, so a `.transition` here would simply cut. An effect
                // that has not yet had anything to draw holds the fade at its
                // start.
                let layers = crossfade.layers(at: Date(), duration: backgroundFadeDuration, isOpaque: \.isOpaque)
                let phases = LayerPhases(colour: colourPhase, flow: flowPhase,
                                         visualizer: visualizerPhase, economical: economical)
                let stage = stagePresence(at: Date())

                ZStack(alignment: .topLeading) {
                WallpaperViewport(size: area) {
                  ZStack {
                    // Keyed by the layer itself, so the outgoing layer stays
                    // the same view -- and the same video or web page -- for
                    // the whole fade instead of being rebuilt in a new slot.
                    ForEach(layers, id: \.layer) { drawn in
                        crossfaded(drawn.layer, opacity: drawn.opacity,
                                   phases: phases, size: area, cover: cover, stage: stage)
                    }
                    if opening.covers {
                        MusicVideoOpeningView(stage: opening.stage).ignoresSafeArea().allowsHitTesting(false)
                    }
                    if settings.introduction == .title {
                        TitleOpeningView(stage: titled.stage).ignoresSafeArea().allowsHitTesting(false)
                    }
                  }
                  // Under a Book page the wallpaper is hidden, the paper's
                  // colour in its place, so no edge of it shows.
                  .opacity(bookHides ? 0 : 1)
                  .background(bookHides ? BookPaper.colour : Color.clear)
                  .animation(.easeInOut(duration: Self.backingFadeDuration), value: bookHides)
                } lyrics: {
                  ZStack {
                    // The lyrics run on their own clock (see LyricStage), so
                    // this frame passes them by unless an input changed.
                    // With Floating lyrics chosen they are drawn over the
                    // apps instead, never here too (the Settings preview
                    // still shows the style being edited).
                    if drawsLyrics {
                    LyricStage(
                        size: area,
                        mood: mood,
                        accent: lyricAccent,
                        trackSeed: trackSeed,
                        palette: cover.artworkStops,
                        plain: Double(cover.plain),
                        interval: isSettingsPreview ? frameInterval : wall.effectiveAnimationRate.interval,
                        paused: renderingPaused,
                        // The measured brightness behind the lyrics, so text
                        // colours over Your wallpaper or an imported picture
                        // are judged against what is really there.
                        backdrop: lyricBackdrop(for: cover),
                        // What a GPU effect or visualiser really drew there.
                        drawnBackdrop: drawnBackdrop(for: currentLayer),
                        displayID: effectDisplay,
                        // The chat screen's header names the song.
                        titleMode: chat ? .none : .inline
                    )
                    .equatable()
                    .frame(width: area.width, height: area.height)
                    // Under the player; clearer while its seek bar is dragged.
                    .modifier(PlayerHoverFocus(hovered: isHovered, displayID: effectDisplay))
                    // The cover and title of a song's opening have the
                    // middle; it is empty again before the first word.
                    .environment(\.lyricTitleLeft, titled.left)
                    .opacity(opening.hidesWords || titled.holds ? 0 : 1)
                    // (Out at once: the next song's card was up for a moment before its introduction.)
                    .animation(opening.hidesWords ? .easeOut(duration: 0.10) : .easeInOut(duration: 0.35), value: opening.hidesWords)
                    // (The last song's words are seen to go before its title comes.)
                    .animation(.easeInOut(duration: titled.holds ? TitleOpening.clears : 0.35), value: titled.holds)
                    .environment(\.menuBarPage, chat ? nil : stripHeight.map {
                        // (All of it that shows: under a page the strip's foot is the short one.)
                        .init(displayID: displayID, height: $0 - MenuBarCoverMotion.longestTail + MenuBarCoverMotion.tail,
                              dimmed: isHovered)
                    })
                    // The chat screen's chat: the thread docked as a chat
                    // app's conversation, the song's cover as the singer's picture.
                    .environment(\.textThreadDocked, chat)
                    .environment(\.textThreadAvatar, chat ? nowPlaying.currentTrackArtwork : nil)
                    }
                    // Shortcut confirmations stay sharp over that blur.
                    WallpaperNoteLayer(size: area, mood: mood, interval: frameInterval)
                        .equatable()
                  }
                }
                .onPreferenceChange(BookCoversWallpaper.self) { covers in
                    if bookCovers != covers { bookCovers = covers }
                }
                .onPreferenceChange(GroundCoversWallpaper.self) { covers in
                    if groundCovers != covers { groundCovers = covers }
                }
                .onPreferenceChange(LyricsReachTop.self) { reach in
                    if lyricsReachTop != reach { lyricsReachTop = reach }
                }
                // The words on screen are decoration for
                // assistive technology; the element below speaks for them.
                .accessibilityHidden(true)
                .frame(width: area.width, height: area.height)
                .clipped()
                .offset(x: chatLayout?.pane.minX ?? 0, y: chatLayout?.pane.minY ?? 0)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .background(chatLayout != nil ? Color.black : Color.clear)
                .background {
                    if let height = stripHeight {
                        MenuBarStripFeed(displayID: displayID, strip: chat ? .chat : menuBarStrip(
                            layers, height: height, phases: phases, size: area, cover: cover, stage: stage))
                            .frame(width: 0, height: 0)
                    }
                }
            }
            // The chat screen's sidebar and header, off the frame clock.
            // Drawn here too; the panels over them take the clicks.
            .overlay(alignment: .topLeading) {
                if chatLayout != nil {
                    ChatChrome(size: geometry.size, top: chatTop, search: .shared)
                        .allowsHitTesting(false)
                }
            }
            // One element per surface for assistive technology: the line being
            // sung. It keeps its own slow clock, because the background clock
            // above idles while the lyrics run on theirs.
            .overlay {
                if !alone.isOn {
                    FrameTimeline(interval: 1, paused: renderingPaused) { _ in
                        Color.clear
                            .accessibilityElement()
                            .accessibilityLabel("Lyrics")
                            .accessibilityValue(accessibleLyric(at: accessiblePlaybackTime))
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: geometry.size, initial: true) { _, size in
                if viewportSize != size { viewportSize = size }
            }
        }
        .ignoresSafeArea(edges: isSettingsPreview ? [] : .all)
        .onChange(of: ArtworkKey(image: nowPlaying.artwork, track: nowPlaying.artworkTrack)) {
            updatePalette(nowPlaying.artwork, for: nowPlaying.artworkTrack)
            rememberVideoCover()
        }
        .task(id: AloneColours(isOn: alone.isOn, colours: alone.colours)) { await colourAlone() }
        .onChange(of: desiredLayer) { _, next in
            // Hold the old layers alive just long enough to fade them out.
            // A layer that never had anything to draw was never seen, so the
            // fade carries on from the one that is on screen.
            prepareEffect(for: next)
            crossfade.change(to: next, ready: canDraw(next), at: fadeStart, duration: backgroundFadeDuration)
            SongStartLog.note("display \(displayID)\(isSettingsPreview ? " preview" : ""): background → \(next.traceName), "
                + (crossfade.isReady ? "fading \(backgroundFadeDuration) s" : "held for its first frame")
                + ", \(crossfade.entries.count) layers")
            let kept = Set(crossfade.entries.map(\.layer))
            if !drawnLayers.isSubset(of: kept) { drawnLayers.formIntersection(kept) }
            if let overdue = firstFrameOverdue, !kept.contains(overdue) { firstFrameOverdue = nil }
            rememberVideoCover()
            let keptVideos = Set(kept.compactMap { layer -> MusicVideoSource? in
                if case .musicVideo(let source) = layer { return source }
                return nil
            })
            if videoCovers.keys.contains(where: { !keptVideos.contains($0) }) {
                videoCovers = videoCovers.filter { keptVideos.contains($0.key) }
            }
        }
        .onChange(of: canDraw(currentLayer)) { _, ready in
            // The effect is ready: start the fade into it now. Once shown, it
            // stays shown -- its surface keeps drawing it on the GPU it has
            // while the display's new GPU compiles it.
            if ready {
                crossfade.becameReady(at: fadeStart)
                SongStartLog.note("display \(displayID)\(isSettingsPreview ? " preview" : ""): background "
                    + "\(currentLayer.traceName) ready, fading \(backgroundFadeDuration) s")
            }
        }
        // A layer that never reports a first frame is shown anyway (a music
        // video onto its stand-in), so the outgoing one is never held long.
        .task(id: crossfade.isHeld ? currentLayer : nil) {
            guard crossfade.isHeld else { return }
            let held = currentLayer
            try? await Task.sleep(for: .seconds(WallpaperTransition.firstFrameWait(for: held.transitionGate)))
            if !Task.isCancelled, crossfade.isHeld, currentLayer == held { firstFrameOverdue = held }
        }
        // A song change holds the background until the song's cover and
        // lyrics are in, then crossfades once.
        .onChange(of: SettleKey(track: nowPlaying.current, settled: backgroundInputsSettled), initial: true) {
            settleBackgroundChoice()
        }
        .task(id: choiceHold.deadline) {
            guard let deadline = choiceHold.deadline else { return }
            try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow) + 0.01))
            if !Task.isCancelled { settleBackgroundChoice() }
        }
        // A video still being looked for after `musicVideoWait` gives way to
        // the fallback wallpaper.
        .task(id: musicVideoLookupPending ? nowPlaying.current : nil) {
            guard musicVideoLookupPending, let track = nowPlaying.current else { return }
            try? await Task.sleep(for: .seconds(Self.musicVideoWait))
            if !Task.isCancelled, nowPlaying.current == track { musicVideoOverdue = track }
        }
        .onChange(of: renderActivity.screensAsleep) { _, asleep in
            if !asleep { renewShaderClock(.wake) }
        }
        .onChange(of: backdropSource, initial: true) { _, source in
            backdrop.track(mode: source.mode, customPath: source.path, placement: source.placement,
                           displayID: displayID, screen: source.screen)
        }
        // A music video's opening: which song, and whether its video and
        // cover are in.
        .onChange(of: openingScene, initial: true) { _, scene in followOpening(scene) }
        .onChange(of: titleScene, initial: true) { _, scene in followTitle(scene) }
        .onChange(of: openingVideoShows, initial: true) { _, shows in if let source = shows.source { opening.videoShows(source) } }
        // Stop the frame clock the moment the last fade or notice ends.
        .task(id: quietAfter) {
            guard let quietAfter, quietAfter > Date() else { return }
            try? await Task.sleep(for: .seconds(quietAfter.timeIntervalSinceNow + 0.05))
            if !Task.isCancelled { clockCheck &+= 1 }
        }
        // A long-running effect is renewed even without a track change.
        .task(id: shaderEpoch) {
            try? await Task.sleep(for: .seconds(ShaderEpochPolicy.maximumAge))
            if !Task.isCancelled { renewShaderClock(.elapsed) }
        }
        .onAppear {
            updatePalette(nowPlaying.artwork, for: nowPlaying.artworkTrack)
            rememberVideoCover()
            let layer = desiredLayer
            prepareEffect(for: layer)
            // A desktop surface fades in from its black window once its
            // first layer can draw, rather than popping in; the Settings
            // preview shows at once.
            let ready = canDraw(layer, firstLayer: true)
            crossfade = isSettingsPreview ? BackgroundCrossfade(layer, ready: ready)
                : BackgroundCrossfade(layer, ready: ready, fadingInAt: fadeStart)
            SongStartLog.note("display \(displayID)\(isSettingsPreview ? " preview" : ""): wallpaper view appeared, "
                + "background \(layer.traceName)")
        }
        // The wallpaper's lyrics draw in the Desktop style, its Settings
        // preview too: the Floating style shows on the picture's floating window.
        .environment(\.lyricSurface, .desktop)
    }

    // MARK: A song's opening

    /// What the opening goes by. Every wallpaper has one (`MusicVideoOpening`),
    /// while nothing else has its screen: Karaoke has its own start, a Book
    /// page its title page, the chat screen its header; a paused or covered
    /// wallpaper shows nobody anything, and a wallpaper alone has no songs.
    private var openingScene: MusicVideoOpeningRun.Scene {
        let track = nowPlaying.current, source = musicVideoHere, allowed = settings.introduction == .cover && introduces
        let videos = wall.effectiveBackgroundMode == .musicVideo && showsMusicVideoHere
        let own = nowPlaying.artworkTrack.flatMap { of in track.map { of.isSameTrack(as: $0) } } ?? false
        let missing = videos && (track.map { source == nil && (musicVideo.lacksVideo(for: $0) || musicVideoOverdue == $0) } ?? false)
        return .init(allowed: allowed, track: track, video: videos ? source : nil, missing: missing, wallpaper: !videos || missing,
                     cover: own ? nowPlaying.artwork : nil)
    }

    /// Nothing else has this surface's screen.
    private var introduces: Bool {
        !isSettingsPreview && !extras.karaoke && !bookCovers && !chatState.displays.contains(FloatingFrame.cachedKey(displayID)) && !renderingPaused && !alone.isOn
    }

    private var titleScene: TitleOpeningRun.Scene {
        guard settings.introduction == .title, introduces else { return .init(allowed: false, track: nowPlaying.current) }
        let track = nowPlaying.current, own = paletteTrack.flatMap { of in track.map { of.isSameTrack(as: $0) } } ?? false
        return .init(allowed: true, track: track, colour: own ? CalmColours.key(of: wallpaperPalette.artworkStops, plain: Double(wallpaperPalette.plain)) : nil)
    }
    private func followTitle(_ scene: TitleOpeningRun.Scene) {
        if titled.still != reduceMotion { titled.still = reduceMotion }
        titled.scale = NSScreen.screens.first { $0.versoDisplayID == displayID }?.backingScaleFactor ?? 2
        titled.drawsWords = drawsLyrics && extras.lyricsVisible
        titled.energy = {
            let audio = AudioReactiveController.shared
            return audio.drivesVisuals ? min(1, max(0, audio.levels.rms * 1.6 + audio.levels.bass * 0.9)) : nil
        }
        var scene = scene
        scene.behind = lyricBackdrop(for: wallpaperPalette) ?? 0
        titled.follow(scene)
    }

    private struct OpeningVideo: Equatable {
        var track: NowPlayingMonitor.Track?
        var source: MusicVideoSource?
    }
    /// The song's video, once its layer is the wallpaper and has a picture.
    private var openingVideoShows: OpeningVideo {
        guard crossfade.isReady, case .musicVideo(let source) = currentLayer, drawnLayers.contains(currentLayer) else { return OpeningVideo() }
        return OpeningVideo(track: nowPlaying.current, source: source)
    }

    private func followOpening(_ scene: MusicVideoOpeningRun.Scene) {
        if opening.still != reduceMotion { opening.still = reduceMotion }
        opening.size = { [displayID] in
            let screen = NSScreen.screens.first { $0.versoDisplayID == displayID }
            return (screen?.frame.size ?? viewportSize, screen?.backingScaleFactor ?? 2)
        }
        opening.drawsWords = drawsLyrics && extras.lyricsVisible
        opening.shade = 1 - (1 - min(1, max(0, wall.musicVideoDim))) * (1 - WallpaperShade.scrimAtStage(strength: max(0, wall.scrimStrength)))
        opening.makeCard = { track, pictures in openingCard(track, pictures) }
        opening.follow(scene)
    }

    /// The opening's title and artist, set in the title card's own faces,
    /// and where that card will be once the video has opened.
    private func openingCard(_ track: NowPlayingMonitor.Track, _ pictures: MusicVideoOpening.Pictures) -> MusicVideoOpeningStage.Card {
        let screen = opening.size(), size = viewportSize.width > 0 ? viewportSize : screen.size, places = MusicVideoOpening.Places(size)
        let type = look.settings, mood = self.mood
        let metrics = OpeningTitle.TypeMetrics(track.title, font: type.lyricFace(size: 100, hero: true, mood: mood))
        func line(_ text: String, _ size: CGFloat, _ look: @escaping (CGFloat) -> AnyView) -> (image: CGImage, size: CGSize)? {
            MusicVideoOpeningStage.line(text, type: size, width: places.widest, scale: screen.scale, leading: places.beside, look: look)
        }
        let album = track.album.flatMap { $0.isEmpty || $0 == track.title ? nil : $0 } ?? ""
        return .init(pictures: pictures, lines: [
            line(track.title, places.titleSize * metrics.scale) { AnyView(Text(track.title).font(type.lyricFont(size: $0, hero: true, mood: mood)).cardLine(metrics, size: $0).foregroundStyle(.white)) },
            line(track.artist, places.artistSize) { AnyView(Text(track.artist).font(type.uiFont(size: $0, mood: mood)).foregroundStyle(.white.opacity(0.82))) },
            line(album, places.albumSize) { AnyView(Text(album).font(type.uiFont(size: $0, mood: mood)).foregroundStyle(.white.opacity(0.55))) }
        ], corner: openingCorner(size: size))
    }

    /// The card's place, when there will be one: the same card the lyrics draw (`OpeningTitle.schedule`).
    private func openingCorner(size: CGSize) -> MusicVideoOpening.Corner? {
        guard look.openingTitle, look.openingTitleCover, look.titleCard.hasCover, drawsLyrics, extras.lyricsVisible else { return nil }
        let words: OpeningTitle.Words = !lyricsVM.lines.isEmpty ? .timed(firstLine: OpeningTitle.firstSung(lyricsVM.lines))
            : lyricsVM.plainLines.isEmpty ? .none : .showing
        let lands = MusicVideoOpening.turnsAt(onVideo: openingScene.video != nil) + MusicVideoOpening.Turn.wordsBack
        guard let card = OpeningTitle.schedule(words: words, previewLead: wall.nextWordPreviewLead, keep: look.openingTitleKeeps),
              card.end > lands else { return nil }
        return .init(size: size, baseSize: LyricViewportMetrics(size: size).baseSize, placement: .stored(), compact: card.size == .compact, look: look.titleCard)
    }

    private struct LayerPhases {
        let colour: Double, flow: Double, visualizer: Double
        let economical: Bool
    }

    private struct BackdropSource: Equatable {
        let mode: Settings.BackgroundMode
        let path: String
        let placement: Settings.MotionPlacement
        let screen: CGSize
    }

    private var backdropSource: BackdropSource {
        BackdropSource(mode: drawnMode, path: wall.customWallpaperPath,
                       placement: wall.customWallpaperPlacement, screen: viewportSize)
    }

    /// The cover and the track it belongs to. Compared by identity: holding
    /// the image keeps a new cover from reusing an old one's address.
    private struct ArtworkKey: Equatable {
        let image: NSImage?
        let track: NowPlayingMonitor.Track?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.image === rhs.image && lhs.track == rhs.track && lhs.track?.persistentID == rhs.track?.persistentID
        }
    }

    private func crossfaded(_ layer: BackgroundLayer, opacity: Double, phases: LayerPhases,
                            size: CGSize, cover: AlbumWallpaperPalette, stage: Double,
                            strip: CGFloat? = nil) -> some View {
        // `compositingGroup` flattens each layer with its own scrim before the
        // fade opacity is applied; without it the two scrims blend through
        // each other and the screen visibly lightens mid-transition. Videos,
        // web views and Metal views are included: their layers sit in one
        // group-opacity layer, so the fade applies to the whole layer rather
        // than to each part separately.
        //
        // Every layer but Your wallpaper sits on its own opaque black, so it
        // covers what is beneath it as it fades in (see `isOpaque`).
        backgroundLayer(layer, phases: phases, size: size, cover: cover, stage: stage, strip: strip)
            .background { if layer.isOpaque { Color.black.ignoresSafeArea() } }
            .compositingGroup()
            .opacity(opacity)
    }

    /// The background's top strip for the window over the menu bar: the same
    /// layers at the same moment, in the same places. Lyrics are not in it:
    /// that room has always been the menu bar's.
    private func menuBarStrip(_ layers: [BackgroundCrossfade<BackgroundLayer>.Drawn], height: CGFloat,
                              phases: LayerPhases, size: CGSize, cover: AlbumWallpaperPalette,
                              stage: Double) -> MenuBarStripFeed.Strip {
        stripMirrors.keep(layers.map(\.layer))
        let content = ZStack {
            ForEach(layers, id: \.layer) { drawn in
                crossfaded(drawn.layer, opacity: drawn.opacity, phases: phases, size: size, cover: cover, stage: stage,
                           strip: height)
            }
        }
        .frame(width: size.width, height: size.height)
        .frame(width: size.width, height: height, alignment: .top)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // A Book page covers all of it (its own top is laid over this strip,
        // `MenuBarPageFeed`).
        if bookCovers {
            return .init(available: true, tail: MenuBarCoverMotion.tail, content: AnyView(BookPaper.colour.frame(maxWidth: .infinity, maxHeight: .infinity)))
        }
        // A song's introduction, the same as below the strip: a twin of it.
        let introduction = opening.covers ? AnyView(MusicVideoOpeningView(stage: opening.stage.pair()).frame(width: size.width, height: size.height)
            .frame(width: size.width, height: height, alignment: .top).clipped().allowsHitTesting(false)) : nil
        if let introduction, opening.onVideo {
            // As deep as over anything else, until the video itself is up there.
            let there = opening.reachedTop
            return .init(available: true, tail: there ? MenuBarCoverMotion.blackTail : MenuBarCoverMotion.tail, deep: !there,
                         content: AnyView(Color.black.frame(maxWidth: .infinity, maxHeight: .infinity).overlay(alignment: .top) { introduction }))
        }
        let sources = layers.map(\.layer.menuBarStrip)
        return .init(available: !sources.contains(.none), tail: MenuBarStripFeed.Strip.tail(for: sources),
                     deep: opening.centred || !lyricsReachTop && !titleReaches(height - MenuBarCoverMotion.longestTail + MenuBarCoverMotion.tail, size: size), content: AnyView(content.overlay(alignment: .top) { introduction }))
    }

    /// Whether the song's title has been put up beside the menu bar, within `depth` of the top.
    private func titleReaches(_ depth: CGFloat, size: CGSize) -> Bool {
        guard look.openingTitle, drawsLyrics else { return false }
        return OpeningTitle.box(in: size, baseSize: LyricViewportMetrics(size: size).baseSize, placement: .stored(), look: look.titleCard).minY < depth
    }

    private func renewShaderClock(_ trigger: ShaderEpochPolicy.Trigger) {
        guard ShaderEpochPolicy.shouldRenew(age: Date().timeIntervalSince(shaderEpochStartedAt), trigger: trigger) else { return }
        shaderEpoch &+= 1
        shaderEpochStartedAt = Date()
    }

    /// Renders one background layer. Each carries its own scrim so the two
    /// sides of a crossfade stay legible throughout the blend. `strip` is the
    /// height of the copy over the menu bar, which draws the layer again only
    /// where that is cheap and never starts a player or a page
    /// (`MenuBarStripSource`).
    @ViewBuilder
    private func backgroundLayer(_ layer: BackgroundLayer, phases: LayerPhases, size: CGSize,
                                 cover: AlbumWallpaperPalette, stage: Double, strip: CGFloat? = nil) -> some View {
        let backing = textBackingAmount(for: layer, cover: cover, size: size)
        // The album tint follows the palette's fade.
        let tint = albumTint(at: renderingPaused ? .distantFuture : Date())
        switch layer {
        // Over the layer's own black (`isOpaque`), or over nothing.
        case _ where strip != nil && (layer.menuBarStrip == .none || layer.menuBarStrip == .black):
            Color.clear

        case _ where strip != nil && layer.menuBarStrip == .mirrored:
            ZStack {
                WallpaperStripSurfaceView(mirror: stripMirrors.mirror(for: layer), visible: strip ?? 0)
                    .ignoresSafeArea()
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .desktop:
            ZStack {
                Color.clear
                textBacking(backing, presence: stage, size: size)
            }

        case .custom(let url):
            ZStack {
                // Reduce Motion holds an imported video on a still frame.
                CustomWallpaperView(url: url, placement: wall.customWallpaperPlacement,
                                    paused: backgroundPaused || reduceMotion, sharesPicture: strip != nil,
                                    onFirstFrame: strip == nil ? firstFrameDrawn(layer) : nil)
                if tint > 0 { cover.gradient.opacity(0.18 * tint).ignoresSafeArea() }
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .musicVideo(let source):
            ZStack {
                // Reduce Motion shows a still: a library video's paused
                // frame, or a YouTube video's own still (no player at all).
                // A paused or covered wallpaper holds the video's frame.
                // Held for its first picture while the outgoing layer stays
                // on screen; that picture shows at once, as the crossfade
                // is the fade (`WallpaperTransition`).
                MusicVideoBackground(source: source, paused: backgroundPaused,
                                     dim: wall.musicVideoDim, blur: wall.musicVideoBlur,
                                     preview: isSettingsPreview, still: reduceMotion, standIn: cover.gradient,
                                     youTubeFraming: wall.musicVideoFraming,
                                     libraryFraming: wall.musicVideoFraming,
                                     artwork: videoCovers[source] ?? nowPlaying.artwork,
                                     revealsAtOnce: isHeld(layer), onFirstFrame: firstFrameDrawn(layer), opening: isSettingsPreview ? nil : opening.link)
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .karaokeDesktopPicture(let url):
            ZStack {
                // Over the cover's colours: all that shows if the picture
                // can't be read (a dynamic or aerial wallpaper, say).
                KaraokeDesktopPicture(url: url, standIn: cover.gradient, onFirstFrame: firstFrameDrawn(layer))
                    .ignoresSafeArea()
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .karaokeVideos(let folder):
            ZStack {
                // Always muted; held while the wallpaper is paused or covered.
                KaraokeVideoLoop(folder: folder, paused: backgroundPaused || reduceMotion)
                    .ignoresSafeArea()
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .karaokeDramas:
            ZStack {
                // Muted, on its own clock; frozen on its frame while the
                // music is paused (Karaoke pauses it at each song's end),
                // while the wallpaper is paused or covered, and as it fades
                // out. Dimmed as the music video is; a still under Reduce Motion.
                KaraokeDramaBackground(hold: KaraokeDramaPause.hold(surfacePaused: backgroundPaused,
                                                                    musicPlaying: nowPlaying.isPlaying,
                                                                    current: layer == currentLayer),
                                       dim: wall.musicVideoDim, still: reduceMotion,
                                       revealsAtOnce: isHeld(layer), onFirstFrame: firstFrameDrawn(layer))
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .musicVideoPending:
            ZStack {
                // MusicVideoBackground's stand-in, as it looks before a
                // video's first frame.
                cover.gradient.ignoresSafeArea()
                Color.black.opacity(min(Settings.musicVideoDimRange.upperBound, max(0, wall.musicVideoDim)))
                    .ignoresSafeArea()
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .motion(let url, let still, let artwork):
            ZStack {
                cover.gradient.ignoresSafeArea()
                Group {
                    if still {
                        stillCover(artwork)
                    } else {
                        MotionArtworkView(url: url, placement: wall.motionPlacement, isPaused: backgroundPaused,
                                          onFirstFrame: strip == nil ? firstFrameDrawn(layer) : nil)
                    }
                }
                .ignoresSafeArea()
                // Only softened enough to stop fine detail fighting the
                // type -- the footage should still be recognisable.
                .blur(radius: wall.motionBlur)
                // A fixed overscan, purely to keep the blur from showing
                // the frame edge. It used to breathe with the beat; that
                // twitched the whole picture on every hit.
                .scaleEffect(1.04)
                if tint > 0 { cover.gradient.opacity(0.18 * tint).ignoresSafeArea() }
                Color.black.opacity(0.40 * wall.scrimStrength).ignoresSafeArea()
                RadialGradient(
                    colors: [.black.opacity(0.5), .black.opacity(0.16), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: max(size.width, size.height) * 0.55
                )
                .ignoresSafeArea()
                textBacking(backing, presence: stage, size: size)
            }

        case .shader(let style, _):
            ZStack {
                // The album tint and colour richness are applied inside the
                // effect's own pass, at a bounded resolution.
                ShaderBackgroundView(style: style, time: phases.colour, flow: phases.flow, palette: cover,
                                     vividness: wall.vividness, paused: backgroundPaused,
                                     preview: isSettingsPreview, sensitivity: hearsSound ? wall.audioSensitivity : nil, economical: phases.economical,
                                     displayID: effectDisplay, onStageMeasured: stageMeasured(layer),
                                     mirror: feedsStrip(layer), drive: sceneDrive)
                    .ignoresSafeArea()
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .visualizer(let style):
            ZStack {
                AudioVisualizerView(style: style, time: phases.visualizer, paused: backgroundPaused, preview: isSettingsPreview,
                    palette: tint > 0 ? cover : nil, albumWeight: tint, onFirstFrame: firstFrameDrawn(layer),
                    onStageMeasured: stageMeasured(layer), mirror: feedsStrip(layer), drive: sceneDrive)
                    .ignoresSafeArea()
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .albumGradient:
            ZStack {
                DriftingLayer(drive: sceneDrive, slowest: SceneDrive.field, paused: backgroundPaused || reduceMotion) { flow in
                    let turn = reduceMotion ? 0 : sin(flow * 0.16) * 0.2
                    LinearGradient(colors: cover.gradientStops(vividness: wall.vividness).map(AlbumWallpaperPalette.color),
                        startPoint: UnitPoint(x: 0, y: 0.22 + turn), endPoint: UnitPoint(x: 1, y: 0.78 - turn))
                        .ignoresSafeArea()
                }
                scrim
                textBacking(backing, presence: stage, size: size)
            }

        case .generated(let pattern, let seed):
            ZStack {
                DriftingLayer(drive: sceneDrive, slowest: pattern?.slowest ?? SceneDrive.field, paused: backgroundPaused) { flow in
                    ZStack {
                        // Drawn at a bounded pixel budget, richness included.
                        // The colour field drifted on a metronome and answered
                        // the music only by leaning its blobs 5% wider --
                        // effectively deaf, which made "Colour only" the one
                        // mode that ignored what was playing. It now orbits on
                        // the same clock as everything else, at a third the
                        // rate: the blobs are large and slow, so they need far
                        // less of it than a shader does to read as moving with
                        // the track.
                        AnimatedGradientView(
                            palette: cover,
                            time: flow * 0.34,
                            vividness: wall.vividness,
                            economical: phases.economical
                        )
                        if let pattern {
                            LinePatternView(
                                seed: seed,
                                phase: flow * 0.5,
                                style: pattern,
                                top: strip.map { (height: $0, size: size) }
                            )
                            .opacity(wall.patternOpacity)
                        }
                    }
                }
                scrim
                textBacking(backing, presence: stage, size: size)
            }
        }
    }

    /// Where a layer's frames are copied for the strip over the menu bar,
    /// while there is one.
    private func feedsStrip(_ layer: BackgroundLayer) -> WallpaperStripMirror? {
        stripHeight == nil ? nil : stripMirrors.mirror(for: layer)
    }

    /// The strip's height while the window over the menu bar takes one.
    private var stripHeight: CGFloat? { isSettingsPreview ? nil : menuBarCover.feeding[displayID] }

    /// The album's own cover, softened and filled like its animation, for
    /// Reduce Motion. Each layer keeps its own song's cover, so a new one
    /// crossfades in rather than replacing the outgoing one at once.
    @ViewBuilder
    private func stillCover(_ artwork: NSImage?) -> some View {
        if let artwork {
            GeometryReader { geometry in
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: wall.motionPlacement == .fit ? .fit : .fill)
                    .frame(width: geometry.size.width, height: geometry.size.height,
                           alignment: wall.motionPlacement == .fillTop ? .top
                               : wall.motionPlacement == .fillBottom ? .bottom : .center)
                    .clipped()
            }
        }
    }

    private var scrim: some View {
        // There for the lyrics to be read on; a wallpaper alone is shown as it is.
        let strength = alone.isOn ? 0 : wall.scrimStrength
        return LinearGradient(
            colors: WallpaperShade.scrim.map { .black.opacity($0 * strength) },
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    /// Soft shade behind the lyric stage: as strong as this layer's backdrop
    /// needs for white type to reach its contrast target -- across the whole
    /// stage, where long lines and plain lyrics end, easing out by the
    /// screen's edges -- or the user's own amount in the ellipse it has always
    /// been; and only while the stage is in use. See `TextBackingShade`.
    @ViewBuilder
    private func textBacking(_ amount: Double, presence: Double, size: CGSize) -> some View {
        if amount > WallpaperShade.minimumBacking {
            TextBackingShade(amount: amount, manual: backingIsManual(amount), size: size)
            // Notices fade it frame by frame on the running clock; a stage
            // that fills or empties at once (a track starting, lyrics turning
            // out to be missing) eases it in or out.
            .opacity(presence)
            .animation(.easeInOut(duration: Self.backingFadeDuration), value: presence > 0.001)
            .allowsHitTesting(false)
        }
    }

    private func lyricBackdrop(for cover: AlbumWallpaperPalette) -> Double? {
        switch currentLayer {
        case .albumGradient: return cover.gradientLuminance(vividness: wall.vividness)
        case .generated(pattern: nil, seed: _): return nil
        default: return backdrop.luminance
        }
    }

    private func textBackingAmount(for layer: BackgroundLayer, cover: AlbumWallpaperPalette, size: CGSize) -> Double {
        // Dark lyrics (only the user's own dark colours) need the light behind
        // them: no shade of the app's own as they turn dark (`LyricTone`).
        let light = 1 - tone.dark
        // The user's own amount, or off (0): no more shade than that, unless
        // light lyrics would be really hard to read.
        if let manual = desktopOptions.manualTextBacking { return max(manual, hardToReadBacking(for: layer, cover: cover) * light) }
        return automaticTextBacking(for: layer, cover: cover, size: size) * light
    }

    /// Whether the shade drawn is the user's own amount (their ellipse) rather
    /// than one the app worked out.
    private func backingIsManual(_ amount: Double) -> Bool {
        guard let manual = desktopOptions.manualTextBacking else { return false }
        return amount <= manual
    }

    /// The least shade that takes white lyrics to `hardToReadTarget`: 0 unless
    /// the backdrop is near white.
    private func hardToReadBacking(for layer: BackgroundLayer, cover: AlbumWallpaperPalette) -> Double {
        let behind = backingBackdrop(for: layer, cover: cover)
        return LyricLegibility.backing(forLuminance: behind.luminance, existingDarkening: behind.existing,
                                       target: LyricLegibility.hardToReadTarget)
    }

    private func automaticTextBacking(for layer: BackgroundLayer, cover: AlbumWallpaperPalette, size: CGSize) -> Double {
        // The lyric target whenever a song plays, not only once its lyrics
        // are in: switching then stepped the backing darker mid-fade.
        let hasLyrics = nowPlaying.current != nil || !lyricsVM.lines.isEmpty || !lyricsVM.plainLines.isEmpty
        let target = hasLyrics ? LyricLegibility.pastelBackingTarget(increaseContrast: wall.increaseContrast)
            : LyricLegibility.targetContrast(baseSize: LyricViewportMetrics(size: size).baseSize)
        let behind = backingBackdrop(for: layer, cover: cover)
        let whole = LyricLegibility.stageBacking(forLuminance: behind.luminance, existingDarkening: behind.existing, target: target)
        guard hasLyrics, let drawnStage, drawnStage.layer == layer else { return whole }
        return max(whole, LyricLegibility.spotBacking(forSpots: drawnStage.spots, existingDarkening: behind.existing, increaseContrast: wall.increaseContrast))
    }

    /// The luminance behind the lyrics, and the darkening already over it.
    private func backingBackdrop(for layer: BackgroundLayer, cover: AlbumWallpaperPalette)
        -> (luminance: Double, existing: Double) {
        let strength = max(0, wall.scrimStrength)
        // The shared scrim is lightest exactly where the lyrics sit.
        let scrim = WallpaperShade.scrimAtStage(strength: strength)
        let luminance: Double, existing: Double
        switch layer {
        case .desktop:
            luminance = backdrop.luminance ?? LyricLegibility.unknownBackdropLuminance
            existing = 0
        case .custom:
            luminance = backdrop.luminance ?? LyricLegibility.unknownBackdropLuminance
            existing = scrim
        case .karaokeDesktopPicture:
            // The desktop picture as measured for Your wallpaper, under the scrim.
            luminance = backdrop.luminance ?? LyricLegibility.unknownBackdropLuminance
            existing = scrim
        case .karaokeVideos:
            // The owner's videos are unmeasured.
            luminance = LyricLegibility.unknownBackdropLuminance
            existing = scrim
        case .musicVideo, .musicVideoPending, .karaokeDramas:
            // Footage is unmeasured; the dimming is laid over it before the scrim.
            luminance = LyricLegibility.unknownBackdropLuminance
            existing = 1 - (1 - min(1, max(0, wall.musicVideoDim))) * (1 - scrim)
        case .motion:
            // From the interpolated colours, so it follows the palette fade.
            luminance = Self.coverLuminance(cover)
            existing = 1 - (1 - min(1, 0.40 * strength)) * 0.5
        case .shader:
            luminance = drawnBackdrop(for: layer) ?? LyricLegibility.shaderLuminance(cover)
            existing = scrim
        case .visualizer:
            luminance = drawnBackdrop(for: layer) ?? LyricLegibility.visualizerLuminance(cover)
            existing = scrim
        case .albumGradient:
            luminance = cover.gradientLuminance(vividness: wall.vividness)
            existing = scrim
        case .generated(let pattern, _):
            luminance = LyricLegibility.colourFieldLuminance(cover, patternOpacity: pattern == nil ? nil : wall.patternOpacity)
            existing = scrim
        }
        return (luminance, existing)
    }

    /// The line being sung, for VoiceOver.
    /// Where the song is, with the same offsets the lyric stage applies.
    private var accessiblePlaybackTime: TimeInterval {
        nowPlaying.playbackTime() + wall.lyricOffset + songOffsets.offset(for: lyricsVM.currentQuery)
    }

    private func accessibleLyric(at time: TimeInterval) -> String {
        guard let track = nowPlaying.current else { return "Nothing playing" }
        if !lyricsVM.lines.isEmpty {
            guard let index = lyricsVM.activeLineIndex(at: time), lyricsVM.lines.indices.contains(index) else {
                return track.title
            }
            let text = lyricsVM.lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? track.title : text
        }
        if !lyricsVM.plainLines.isEmpty {
            return lyricsVM.plainLines.prefix(4).filter { !$0.isEmpty }.joined(separator: " ")
        }
        return lyricsVM.notFound ? "Lyrics unavailable" : track.title
    }

    private func paletteProgress(at date: Date) -> Double {
        Easing.smoothstep(date.timeIntervalSince(paletteChangedAt) / Self.paletteFadeDuration)
    }

    private func wallpaperPalette(at date: Date) -> AlbumWallpaperPalette {
        let progress = paletteProgress(at: date)
        guard progress < 1, let previousWallpaperPalette else { return wallpaperPalette }
        return previousWallpaperPalette.interpolated(to: wallpaperPalette, fraction: progress)
    }

    /// How much of the album tint is drawn, 0 to 1, following the palette
    /// fade between an album's colours and the fallback ones.
    private func albumTint(at date: Date) -> Double {
        let progress = paletteProgress(at: date)
        return Self.albumTint(from: albumTintAtChange, toAlbum: hasAlbumPalette, progress: progress)
    }

    /// The album tint `progress` (0...1) of the way through a palette fade
    /// that started at `start` and ends at 1 (artwork) or 0 (none).
    nonisolated static func albumTint(from start: Double, toAlbum: Bool, progress: Double) -> Double {
        let p = min(1, max(0, progress))
        let target: Double = toAlbum ? 1 : 0
        return start + (target - start) * p
    }

    /// `LyricLegibility.coverLuminance` of the colours on screen: the
    /// brightest cell of the cover's middle row.
    nonisolated static func coverLuminance(_ cover: AlbumWallpaperPalette) -> Double {
        let middle = [3, 4, 5].filter(cover.artworkStops.indices.contains).map { cover.artworkStops[$0] }
        return middle.map { LyricLegibility.luminance(SIMD3<Double>(Double($0.x), Double($0.y), Double($0.z))) }.max()
            ?? LyricLegibility.unknownBackdropLuminance
    }

    private func applyPalette(_ cover: [SIMD3<Double>], hasArtwork: Bool) {
        // (Whatever the cover, more than one colour.)
        let (extracted, plain) = ColorExtractor.varied(cover)
        let now = Date()
        // While paused the colours change at once, with the layers.
        let start = fadeStart
        albumTintAtChange = albumTint(at: now)
        previousWallpaperPalette = wallpaperPalette(at: now)
        wallpaperPalette = AlbumWallpaperPalette(grid: extracted, plain: plain)
        paletteChangedAt = start
        hasAlbumPalette = hasArtwork
        palette = extracted
        paletteCover = cover
        SongStartLog.note("display \(displayID)\(isSettingsPreview ? " preview" : ""): palette applied (\(hasArtwork ? "cover" : "fallback"))")
        if let request = paletteRequest {
            paletteRequest = (request.image, request.track, false)
            paletteTrack = request.track
        }
        DesktopWallpaperController.shared.currentPlain = plain
        DesktopWallpaperController.shared.currentPalette = extracted
    }

    private struct AloneColours: Equatable { let isOn: Bool, colours: WallpaperColours }

    /// With the wallpaper alone, the colours chosen for it, kept up with the
    /// day if they follow it; turned off, the playing song's again.
    private func colourAlone() async {
        guard alone.isOn else {
            guard aloneHour != 0 else { return }
            aloneHour = 0
            paletteRequest = nil
            updatePalette(nowPlaying.artwork, for: nowPlaying.artworkTrack)
            return
        }
        while !Task.isCancelled {
            let now = Date(), grid = alone.colours.grid(at: now)
            aloneHour = 1 + Int(now.timeIntervalSinceReferenceDate / 3600)
            if grid != paletteCover || !hasAlbumPalette { applyPalette(grid, hasArtwork: true) }
            try? await Task.sleep(for: .seconds(WallpaperColours.step), tolerance: .seconds(30))
        }
    }

    private var albumAccent: SIMD3<Double> { ColorExtractor.accent(in: palette) }

    private var lyricAccent: Color {
        let hsb = albumAccent
        return Color(hue: hsb.x, saturation: min(0.65, max(0.2, hsb.y)), brightness: max(0.78, hsb.z))
    }

    /// Takes the colours from `artwork`, the cover of `track`. The same
    /// cover for another track (the next song on the album) needs no new
    /// colours, only the note that they are that track's now.
    private func updatePalette(_ artwork: NSImage?, for track: NowPlayingMonitor.Track?) {
        // (With the wallpaper alone the last song leaving takes no colours with it.)
        guard !alone.isOn else { return }
        if let request = paletteRequest, request.image === artwork {
            paletteRequest = (artwork, track, request.inFlight)
            if !request.inFlight { paletteTrack = track }
            return
        }
        let token = UUID()
        paletteGeneration = token
        paletteRequest = (artwork, track, artwork != nil)
        guard let artwork else {
            applyPalette(ColorExtractor.fallbackHSBPalette, hasArtwork: false)
            return
        }
        Task.detached(priority: .userInitiated) {
            let extracted = ColorExtractor.extractPalette(from: artwork)
            await MainActor.run {
                guard self.paletteGeneration == token else { return }
                self.applyPalette(extracted, hasArtwork: true)
            }
        }
    }
}
