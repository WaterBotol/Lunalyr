import AppKit
import SwiftUI

/// Everything the wallpaper draws above its background: the synced line and
/// its neighbours, unsynced or missing-lyrics states and instrumental cues.
///
/// Kept apart from `NowPlayingView` so lyric rendering has one owner and the
/// background code does not have to be read to follow a lyric change.
///
/// Nothing here cuts. A seek, a new song, lyrics arriving or a change of
/// lyric source fades the previous scene out (still moving, at its own
/// time) while the new one fades in.
@MainActor
struct LyricLayer: View {
    let time: TimeInterval
    let baseSize: CGFloat
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    /// The song's mood; a leaving scene is drawn in its own (`drawing`).
    var mood: TrackMood
    let accent: Color
    let trackSeed: Int
    /// Wall-clock seconds for this frame. Cross-fades run on it, so they
    /// finish even while playback is paused.
    var wall: TimeInterval = Date().timeIntervalSinceReferenceDate
    /// The album colours behind the lyrics (sRGB), for text colour and its
    /// contrast against the wallpaper.
    var palette: [SIMD3<Float>] = []
    /// How nearly the cover is grey (`ColorExtractor.varied`): its words have only a little colour.
    var plain = 0.0
    /// The luminance the wallpaper measured behind the stage, when it shows
    /// a picture (Your wallpaper, an imported image or video).
    var measuredBackdrop: Double?
    /// What a generated wallpaper measured of the frame it drew behind the
    /// stage (`StageMeter`); nil for pictures, videos and until it is known.
    var drawnBackdrop: Double? = nil
    /// False while the wallpaper is paused: no further frames will come, so
    /// fades jump to where they are heading instead of stopping part-way.
    var animating = true
    /// Told how much motion this frame has, so the stage can slow its clock
    /// while nothing moves.
    var pace: LyricPace?
    /// Where the song's title card is drawn (`LyricTitleMode`).
    var titleMode = LyricTitleMode.inline
    /// The card is kept for the whole song whatever Song title says: the
    /// floating card, with the floating lyrics turned off.
    var titleStays = false
    /// Reports the layout in use (`ShowingLayout`); off for previews.
    var reportsLayout = true
    /// The layout a leaving scene is drawn in: its own, taken with it
    /// (`LyricSceneContent.layout`); nil for the scene playing (`drawing`).
    var sceneLayout: LyricComposition? = nil
    /// The mix it is dealt out by, taken with it in the same way.
    var sceneMix: LyricMixPlan? = nil
    /// Where its lines were before its breaks were put in (`LyricRests.Song.rows`).
    var sceneRows: [Int]? = nil
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var lyricsVM = LyricsViewModel.shared
    /// The app's settings that are not part of a lyric style.
    @ObservedObject private var appSettings = Settings.shared
    /// The wallpaper behind this stage: its display's (`lyricDisplay`).
    @SurfaceStyle(.wallpaper) private var wallpaper
    @Environment(\.lyricDisplay) private var drawnDisplay
    /// The lyric style this stage draws in: Desktop on the wallpaper,
    /// Floating in the floating windows (`LyricStyles`).
    @SurfaceStyle private var style
    @Environment(\.lyricSurface) private var drawnSurface
    @ObservedObject private var readingOptions = RomanizationOptions.shared
    @ObservedObject private var extras = LunalyrExtras.shared
    /// Karaoke mode's own choices: its look, title and corner.
    @ObservedObject private var karaokeOptions = KaraokeOptions.shared
    /// Room the karaoke corner title keeps clear at the top (the menu bar).
    @Environment(\.karaokeTopInset) private var karaokeTopInset
    @Environment(\.lyricTitleLeft) private var titleLeft
    @Environment(\.textThreadDocked) private var threadDocked
    @Environment(\.menuBarPage) private var menuBarPage
    @ObservedObject private var memory = StyleMemory.shared
    @StateObject private var scenes = LyricSceneMemory()
    @StateObject private var cache = LyricLayerCache()
    @StateObject private var opening = OpeningTitleMemory()
    @StateObject private var swapped = RenderMemo<GlyphSwapKey, GlyphSwapKey>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    /// What lies behind the text when it is not the wallpaper: the floating
    /// lyrics' shaded backdrop (`FloatingBackdrop`).
    @Environment(\.lyricBackdropOverride) private var backdropOverride
    @Environment(\.lyricStageReach) private var stageReach

    private var settings: Settings { style.settings }
    private var colours: LyricColourOptions { style.colours }
    private var highlights: LyricHighlightOptions { style.highlights }
    private var readingDisplay: RomanizationOptions.Display { style.readingDisplay }

    /// How long the "no lyrics" notice stays up, and how long it takes to go.
    private static let noticeHoldDuration: TimeInterval = WallpaperMotion.noticeHold
    private static let noticeFadeDuration: TimeInterval = WallpaperMotion.noticeFade
    private static let idleHoldDuration: TimeInterval = WallpaperMotion.idleNoticeHold
    static let noticeTiming = LyricStagePresence.Timing(idleHold: idleHoldDuration, noticeHold: noticeHoldDuration,
                                                        noticeFade: noticeFadeDuration)
    /// How long after its end a word still needs every frame: the longest
    /// fade after a word, a rolling word's (`vc_rolling_pose` releases it
    /// from 0.45 s to 1.45 s after its end), with a frame to spare.
    static let wordActiveTail = 1.5
    /// How long after its onset a word may still move as an action word:
    /// the longest action (`LivelyAction.duration`) on the shortest word,
    /// with a frame to spare.
    static let actionWordSpan: Double = {
        var longest: Double = 0
        for action in WordAction.allCases {
            let run: Double = LivelyAction.duration(action, hold: 0.2)
            longest = max(longest, run)
        }
        return longest + 0.05
    }()
    /// When an action word, held however long, has come to rest.
    static func actionEnds(start: Double, end: Double) -> Double { max(end + wordActiveTail, start + actionWordSpan) }

    /// What the stage shows on this frame. Looking the lyrics up again for
    /// a song already showing "no lyrics" (a reconnect, a change of source
    /// options) stays on that state instead of bringing the loading notice
    /// back mid-song.
    private func sceneKey(wall: Double) -> (key: LyricSceneKey, loadingSince: Double?) {
        var kind: LyricSceneKey.Kind
        if nowPlaying.current == nil { kind = .idle }
        else if lyricsVM.isLoading && lyricsVM.lines.isEmpty && lyricsVM.plainLines.isEmpty { kind = .loading }
        else if !lyricsVM.plainLines.isEmpty { kind = .plain }
        else if lyricsVM.notFound || lyricsVM.lines.isEmpty { kind = .missing }
        else { kind = .synced }
        var track = Hasher()
        track.combine(nowPlaying.current?.title)
        track.combine(nowPlaying.current?.artist)
        let hash = track.finalize()
        let shown = cache.shown(kind, track: hash, wall: wall)
        return (LyricSceneKey(kind: shown.kind, track: hash,
                              fingerprint: LyricSceneKey.fingerprint(song.lines, plain: lyricsVM.plainLines)),
                shown.loadingSince)
    }

    /// The scene's text, before and after `LyricGlyphSwap`.
    struct GlyphSwapKey: Equatable {
        var lines: [LyricsFetcher.Line]
        var romanized: [Int: [LyricsFetcher.Word]]
        var machineTranslations: [Int: String]
        var plainLines: [String]
        var title: String, artist: String, album: String
        var swap: LyricGlyphSwap?
    }

    /// Accented letters the lyric face lacks, written plainly
    /// (`LyricGlyphSwap`); worked out once per song and face.
    private func plainLetters(_ content: LyricSceneContent) -> LyricSceneContent {
        guard let swap = LyricGlyphSwap.current(settings, mood: mood) else { return content }
        let key = GlyphSwapKey(lines: content.lines, romanized: content.romanized,
                               machineTranslations: content.machineTranslations, plainLines: content.plainLines,
                               title: content.title, artist: content.artist, album: content.album, swap: swap)
        let text = swapped.value(for: key) {
            let done = swap.content(content)
            return GlyphSwapKey(lines: done.lines, romanized: done.romanized, machineTranslations: done.machineTranslations,
                                plainLines: done.plainLines, title: done.title, artist: done.artist, album: done.album,
                                swap: swap)
        }
        var content = content
        content.lines = text.lines; content.romanized = text.romanized
        content.machineTranslations = text.machineTranslations; content.plainLines = text.plainLines
        content.title = text.title; content.artist = text.artist; content.album = text.album
        return content
    }

    /// The song as it is drawn, its breaks lines like any other (`LyricRests`). Book rests its page in one, and Text messages
    /// shows someone typing.
    private var song: LyricRests.Song {
        let remembered = memory.remembered(for: nowPlaying.current)?.style.composition
        let own = settings.playingMix != nil && remembered.flatMap { LyricComposition.saved($0) } == nil ? nil
            : LyricComposition.selected(settings: settings, remembered: remembered, mood: mood, seed: 0, track: nowPlaying.current.map { "\($0.artist)|\($0.title)" })
        return cache.song(lyricsVM.lines, windows: lyricsVM.vocalWindows, duration: nowPlaying.current?.duration ?? 0,
                          rests: settings.showInterludes && !extras.karaoke && own != .book && own != .textMessages, own: own)
    }
    /// The line of it that is on at `time`.
    private func active(_ scene: SceneLines, at time: Double, live: Bool) -> Int? {
        cache.lineIndex(for: scene.whole ?? (live ? song.lines : scene.lines), fingerprint: scene.fingerprint).line(at: time)
    }

    private func sceneContent(key: LyricSceneKey, loadingSince: Double?) -> LyricSceneContent {
        let one = song, mix = playingMix(key)
        // (The mix says which layout each break is in, and so how its dots are set.)
        let song = mix == nil ? one : cache.woven
        cache.playing = mix
        cache.whips = mix == nil && key.kind == .synced && !extras.karaoke ? song.moved(cache.partings(lyricsVM.lines, fingerprint: key.fingerprint)) : []
        return plainLetters(LyricSceneContent(lines: song.lines, rows: song.rows, romanized: song.moved(lyricsVM.romanized(for: sceneReadingDisplay)),
            machineTranslations: song.moved(lyricsVM.machineTranslations), plainLines: lyricsVM.plainLines,
            title: nowPlaying.current?.title ?? "", artist: nowPlaying.current?.artist ?? "",
            album: nowPlaying.current?.album ?? "", artwork: nowPlaying.currentTrackArtwork,
            motionCover: OpeningTitle.motionCover(nowPlaying.currentMotionArtwork, track: nowPlaying.current,
                                                  settings: appSettings,
                                                  enabled: style.openingTitle && style.openingTitleCover),
            coverPending: nowPlaying.awaitsArtwork,
            joined: opening.joined(track: key.track, at: time, standing: !nowPlaying.isPlaying && (style.openingTitleKeeps || titleStays)),
            notFoundAt: lyricsVM.notFoundAt, idleSince: nowPlaying.idleSince,
            duration: nowPlaying.current?.duration ?? 0, seed: trackSeed, vocalWindows: lyricsVM.vocalWindows,
            loadingSince: loadingSince, offline: lyricsVM.notFound && !LyricConnectivity.shared.isOnline,
            layout: mix?.layout(at: 0) ?? composition(at: 0), mood: mood, mix: mix, tempo: tempo(mix: mix != nil)))
    }

    /// How fast the layout the song is in plays its moves: a mix has a speed of its own, as one layout.
    private func tempo(mix: Bool) -> Double {
        // (A layout kept for the song or its artist goes at its own.)
        if !mix, memory.remembered(for: nowPlaying.current)?.style.composition != nil { return settings.layoutSpeed(composition(at: 0).rawValue) }
        return settings.layoutSpeed(settings.layoutSpeedKey)
    }

    /// The song as its layout has it: by the layout's own clock (`LyricTempo`).
    private func pacedLines(_ content: LyricSceneContent, key: LyricSceneKey, footInset: CGFloat = 0, cardInset: CGFloat = 0) -> SceneLines {
        let paced = cache.paced(content.lines, romanized: content.romanized, speed: content.clock)
        var hasher = Hasher()
        hasher.combine(key.fingerprint); hasher.combine(content.clock)
        let fingerprint = content.clock == 1 ? key.fingerprint : hasher.finalize()
        cache.tempos[fingerprint] = content.clock
        return SceneLines(lines: paced.lines, whole: content.clock == 1 ? nil : paced.lines, romanized: paced.romanized, fingerprint: fingerprint, tempo: content.clock,
                          machineTranslations: content.machineTranslations, footInset: footInset, cardInset: cardInset)
    }

    /// What kind of music the song is: by the genre the player gives, or what has been found for it.
    private var kind: MusicKind? {
        guard let track = nowPlaying.current else { return nil }
        let own = track.genre.flatMap { $0.isEmpty ? nil : $0 } ?? SongGenres.shared.genre(title: track.title, artist: track.artist)
        return SongGenres.shared.kind(own, artist: track.artist)
    }

    /// The mix this song is dealt out by. A layout kept for the song or its
    /// artist goes before it, and karaoke has its own stages.
    private func playingMix(_ key: LyricSceneKey) -> LyricMixPlan? {
        guard key.kind == .synced, !extras.karaoke, let chosen = settings.playingMix,
              memory.remembered(for: nowPlaying.current)?.style.composition.flatMap({ LyricComposition.saved($0) }) == nil,
              let mix = LyricMix.playing(chosen, kind: chosen == LyricMix.automatic ? kind : nil, mood: mood, seed: trackSeed) else { return nil }
        // (A genre that comes late does not change a song under way.)
        if chosen == LyricMix.automatic, let began = cache.matched, began.track == key.track, began.mix != mix.id, let settled = LyricMix.named(began.mix),
           let first = lyricsVM.lines.first(where: SongParts.sung), time > first.start - 1 {
            return cache.mixPlan(settled, song: song, lines: lyricsVM.lines, fingerprint: key.fingerprint, seed: trackSeed)
        }
        if chosen == LyricMix.automatic { cache.matched = (key.track, mix.id) }
        return cache.mixPlan(mix, song: song, lines: lyricsVM.lines, fingerprint: key.fingerprint, seed: trackSeed)
    }

    /// This layer drawing `content` in the layout and mood it was shown
    /// in. A scene leaving after a skip kept being laid out from the song
    /// now playing: its line, still almost fully visible, jumped into the
    /// new song's layout (Torque to Spoken, say) in one frame and then
    /// faded. The same holds the old layout while a change of layout in
    /// Settings cross-fades (`LyricSceneMemory.Fade.restyle`).
    private func drawing(_ content: LyricSceneContent) -> LyricLayer {
        var layer = self
        layer.sceneLayout = content.mix?.layout(at: 0) ?? content.layout
        layer.sceneMix = content.mix
        layer.sceneRows = content.rows
        if let mood = content.mood { layer.mood = mood }
        return layer
    }

    /// The player macOS will not let Lunalyr read, while that is why the
    /// wallpaper shows nothing playing: the one the hover controls, the
    /// menu-bar banner and VoiceOver name (`idleRefusal`), so they agree.
    private var refusedPlayer: PlayerKind? { nowPlaying.idleRefusal }

    /// When the idle notice went up: when playback stopped, or when a
    /// running player turned out to be refused -- which, at launch, leaves
    /// no stop to count from.
    private func idleNoticeSince(_ idleSince: Date?) -> Date? {
        idleNotice(idleSince).hold
    }

    /// The idle notice's timing: `hold` counts its hold and fade from the
    /// latest reason it went up; `arrival` from when it first appeared, so
    /// learning that the player is refused while "Nothing playing" is up
    /// swaps the words without the notice dropping and rising again.
    /// `swap` is when the refusal replaced the words, if it did.
    private func idleNotice(_ idleSince: Date?) -> (hold: Date?, arrival: Date?, swap: Date?) {
        let refused = cache.refusedSince(refusedPlayer, now: Date())
        return Self.idleNotice(idleSince: idleSince, refused: refused)
    }

    static func idleNotice(idleSince: Date?, refused: Date?) -> (hold: Date?, arrival: Date?, swap: Date?) {
        guard let idleSince, let refused else { return (idleSince ?? refused, idleSince ?? refused, nil) }
        guard refused > idleSince else { return (idleSince, refused, nil) }
        // The earlier notice was still up when the refusal was learned.
        let stillUp = refused.timeIntervalSince(idleSince) < noticeHoldTotal
        return (refused, stillUp ? idleSince : refused, stillUp ? refused : nil)
    }

    /// How long the idle notice is up: its hold and its fade.
    static let noticeHoldTotal = WallpaperMotion.idleNoticeHold + WallpaperMotion.noticeFade

    /// The text colours for this frame, eased and made readable.
    private func ink(wall: Double) -> LyricInk {
        let backdropSettings = wallpaper.settings
        let mode = backdropSettings.effectiveBackgroundMode
        let chosenColour = memory.remembered(for: nowPlaying.current)?.style.colourMode ?? colours.mode
        // Without any timestamps there is nothing to sweep along: the
        // lyrics are white until a timed source is available.
        let colour: LyricColourMode = chosenColour == .sungSweep && !lyricsVM.plainLines.isEmpty ? .standard : chosenColour
        // The same backdrop the wallpaper's text backing is worked out for:
        // the picture's measured luminance, the album tint and scrim laid
        // over it, and that backing.
        // (A layout's own ground, where one is up, is what they lie on.)
        let backdrop = backdropOverride ?? cache.groundTone ?? LyricBackdrop.luminance(mode: mode,
            motion: mode == .auto && backdropSettings.motionArtworkEnabled && nowPlaying.motionArtwork != nil,
            palette: palette, scrim: backdropSettings.scrimStrength, measured: measuredBackdrop,
            backing: wallpaper.desktop.manualTextBacking,
            target: LyricLegibility.targetContrast(baseSize: baseSize), tinted: nowPlaying.artwork != nil,
            pastelText: colour != .standard, increaseContrast: contrast == .increased,
            videoDim: backdropSettings.musicVideoDim, drawn: drawnBackdrop)
        // Without the automatic dark backing: what decides dark text.
        let unbacked = backdropOverride ?? cache.groundTone ?? LyricBackdrop.luminance(mode: mode,
            motion: mode == .auto && backdropSettings.motionArtworkEnabled && nowPlaying.motionArtwork != nil,
            palette: palette, scrim: backdropSettings.scrimStrength, measured: measuredBackdrop,
            backing: wallpaper.desktop.manualTextBacking ?? 0,
            target: LyricLegibility.targetContrast(baseSize: baseSize), tinted: nowPlaying.artwork != nil,
            pastelText: false, increaseContrast: contrast == .increased,
            videoDim: backdropSettings.musicVideoDim, drawn: drawnBackdrop)
        return cache.ink(.init(mode: colour, speed: colours.speed, strength: colours.strength, custom: colours.customColours,
            album: palette, plain: plain, backdrop: backdrop, reduceMotion: reduceMotion, increaseContrast: contrast == .increased, accent: cache.oklab(accent),
            highlight: highlights.mode, highlightCustom: highlights.customColour,
            toneBackdrop: unbacked, onPaper: (cache.groundTone ?? 0) > 0.5, publishesTone: backdropOverride == nil && cache.groundTone == nil,
            pastel: colours.pastelApplies(to: colour)),
            wall: wall)
    }

    var body: some View {
        // The whole layer's size: the song's title card is placed in it
        // (`OpeningTitle.box`), and translations keep clear of a kept card.
        GeometryReader { layer in
            stage(layer: layer.size)
                .modifier(StageFrame(width: layer.size.width, height: layer.size.height))
        }
    }

    @ViewBuilder
    private func stage(layer: CGSize) -> some View {
        // Each line's layout is asked for many times in a frame, and is the
        // same throughout it.
        let _ = cache.compositions.removeAll(keepingCapacity: true)
        // A resting clock's timeline hands a rebuild the date of its last
        // tick; anything this frame starts must start from now.
        let wall = pace?.wall(self.wall) ?? self.wall
        let (key, loadingSince) = sceneKey(wall: wall)
        let content = sceneContent(key: key, loadingSince: loadingSince)
        // Which layout this song is drawn in, for the menu bar and Settings
        // (Custom Mix names only itself). Not from the Settings preview.
        // Each monitor's style reports its own, so the menu bar and
        // Settings name the layout of the monitor they are about.
        let _ = reportsLayout && nowPlaying.current != nil
            ? ShowingLayout.shared.note(composition(at: 0), slot: LookSlot(
                display: drawnDisplay ?? LyricStyles.shared.editingDisplay,
                surface: drawnSurface ?? LyricStyles.shared.editing)) : ()
        // No lyrics found: the song's opening title stays, drawn once above
        // the scenes so their cross-fades neither double nor dim it. So does
        // a card that entered while the lyrics were being looked up, once
        // the lookup ends: the loading scene and the lyrics drew a card each,
        // often of different sizes, and two titles showed while one scene
        // faded into the other.
        // A cover that arrives after the card fades in; until then its place is kept.
        let coverFade = (track: key.track,
                         value: opening.coverFade(track: key.track, has: content.artwork != nil, wall: wall))
        let stay = opening.stay(track: key.track, kind: key.kind, notFoundAt: lyricsVM.notFound ? lyricsVM.notFoundAt : nil,
                                at: time)
        let hold = opening.hold(track: key.track, kind: key.kind,
                                card: key.kind == .loading ? openingSchedule(content, key: key, staying: false) : nil,
                                at: time)
        // A kept card is drawn there too, for the whole song.
        let staying = stay != nil || hold != nil || style.openingTitleKeeps || titleStays ? openingSchedule(content, key: key) : nil
        let transition = scenes.observe(key: key, content: content, time: time, wall: wall,
                                        jump: LyricClock.shared.lastJump,
                                        turnsPages: !extras.karaoke && titleMode != .only)
        // How far into the song its page came, after the last one's.
        let _ = cache.bookLate = transition.leaving.compactMap { $0.scene.fade == .page && $0.scene.followed?.page == true ? $0.scene.followed?.wall : nil }
            .max().map { max(0, time - (wall - $0)) } ?? 0
        // While the last song's page is all but whole, the next one's may be
        // set aside, out of the frame's way.
        let _ = cache.bookSetsAside = !transition.leaving.isEmpty && transition.incomingPresence < 0.3
        let energy = cache.liveEnergy(wall: wall)
        let ink = ink(wall: wall)
        // (Told again by the ground, if there is one in this frame.)
        let _ = cache.groundTone = nil
        let shown = animating ? extras.visibility.presence(at: wall) : (extras.lyricsVisible ? 1 : 0)
        // A cover fading in needs every frame for its short fade.
        let coverFading = content.artwork != nil && coverFade.value < 1
        // The title's own window paces itself by the card alone; the lyrics
        // beside it by the lyrics alone.
        let stageLevel = titleMode == .only ? LyricPace.Level.resting
            : level(content, key: key, transition: transition, shown: shown,
                    target: animating ? extras.visibility.target : shown, ink: ink, wall: wall)
        let titlePhase = shown > 0.001 && titleMode != .none
            ? OpeningTitle.upcoming(openingSchedule(content, key: key), at: time) : nil
        let _ = pace?.report(coverFading && titleMode != .none ? .active
            : OpeningTitle.pace(stageLevel, phase: titlePhase, playing: nowPlaying.isPlaying, ticks: style.titleCard.tellsTime && content.duration > 0))
        ZStack {
            if shown > 0.001, titleMode == .only {
                openingTitle(content, key: key, time: time, coverFade: coverFade)
                    .opacity(shown)
                    .blur(radius: reduceMotion ? 0 : (1 - shown) * 9)
            } else if shown > 0.001 {
                ZStack {
                    ForEach(transition.leaving, id: \.scene.id) { leaving in
                        if leaving.presence > 0.001, turnsPage(leaving.scene, wall: wall, layer: layer) {
                            if leaving.scene.followed?.page != true || transition.incomingPresence < 1 {
                            // Its bare paper, under the next song's page.
                            drawing(leaving.scene.content).songPage(
                                leaving.scene.content, key: leaving.scene.key, time: leaving.scene.renderTime(at: wall), wall: wall, live: false,
                                layer: layer, cut: Self.cut(leaving.scene, wall: wall), layers: .paper)
                                .preference(key: BookCoversWallpaper.self, value: true)
                                .opacity(leaving.presence)
                            }
                        } else if leaving.presence > 0.001 {
                            // A song change dissolves softly; a seek or a
                            // source upgrade redraws the same place and
                            // only fades.
                            let dissolve = reduceMotion || !leaving.scene.blurs ? 0 : 1 - leaving.presence
                            // In the layout and mood it was shown in.
                            let drawer = drawing(leaving.scene.content)
                            // The staying card is drawn once, below;
                            // a card this scene held before it leaves
                            // with the scene.
                            let ownCard = !Self.yieldsToStaying(leaving.scene.key, ownStart: openingSchedule(
                                leaving.scene.content, key: leaving.scene.key, staying: false)?.start,
                                                               staying: staying, track: key.track)
                            // A change of layout leaves the song's card
                            // to the arriving scene (`liveCardLevel`): a
                            // second copy here stacked on it, on its own
                            // clock, and snapped off at the fade's end.
                            let drawsCard = Self.leavingDrawsCard(leaving.scene, ownCard: ownCard)
                                && !bookHoldsCard(leaving.scene.content, key: leaving.scene.key,
                                                  time: leaving.scene.renderTime(at: wall), live: false, layer: layer)
                            ZStack {
                                drawer.scene(leaving.scene.content, key: leaving.scene.key,
                                             time: leaving.scene.renderTime(at: wall), wall: wall, live: false,
                                             energy: energy, ink: ink, layer: layer,
                                             cut: Self.cut(leaving.scene, wall: wall))
                                if drawsCard {
                                    drawer.openingTitle(leaving.scene.content, key: leaving.scene.key,
                                                        time: leaving.scene.renderTime(at: wall), staying: false)
                                }
                            }
                                .opacity(leaving.presence)
                                .blur(radius: dissolve * 5)
                                .scaleEffect(1 - 0.012 * dissolve)
                        }
                    }
                    // (On the last song's page nothing says that this one's
                    // lyrics are being looked for.)
                    let waits = key.kind == .loading && transition.leaving.contains { $0.scene.fade == .page && $0.scene.followed == nil }
                    scene(content, key: key, time: time, wall: wall, live: true, energy: energy, ink: ink, layer: layer)
                        .opacity(waits ? 0 : transition.incomingPresence)
                    // What was on that page burns off over this one's as
                    // this one's introduction burns on.
                    ForEach(transition.leaving.filter { $0.scene.burns(at: wall) && turnsPage($0.scene, wall: wall, layer: layer) }, id: \.scene.id) { leaving in
                        drawing(leaving.scene.content).songPage(
                            leaving.scene.content, key: leaving.scene.key, time: leaving.scene.renderTime(at: wall), wall: wall, live: false,
                            layer: layer, cut: Self.cut(leaving.scene, wall: wall, next: introduced(content, key: key, time: time, layer: layer)),
                            layers: .ink)
                            .allowsHitTesting(false)
                    }
                    // The song's card, at one place in the view tree whether
                    // it stays or not, so a fade never builds it (or its
                    // moving cover) afresh.
                    // In Book, its own introduction page stands in for it.
                    if !waits, !bookHoldsCard(content, key: key, time: time, live: true, layer: layer) {
                        openingTitle(content, key: key, time: time, coverFade: coverFade)
                            .opacity(Self.liveCardLevel(staying: staying != nil, key: key, transition: transition))
                    }
                }
                // Hiding the lyrics dissolves them softly rather than cutting.
                .opacity(shown)
                .blur(radius: reduceMotion ? 0 : (1 - shown) * 9)
            }
        }
        .background {
            // The page's own top, for the strip over the menu bar.
            if let menuBarPage {
                MenuBarPageFeed(displayID: menuBarPage.displayID, page: pageStrip(menuBarPage, content, key: key, time: time, wall: wall,
                                                                                  transition: transition, shown: shown, layer: layer)
                                    ?? groundStrip(menuBarPage, content, key: key, time: time, shown: shown * transition.incomingPresence))
                    .frame(width: 0, height: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.lyricInk, ink)
        .environment(\.lyricGround, groundPlace)
        .environment(\.posterPaints, posterPaints(ink))
    }

    /// Where a layout that paints a ground has it: not over the windows that
    /// floating lyrics lie on, nor over a desktop left see-through.
    private var groundPlace: LyricGround {
        backdropOverride != nil || wallpaper.settings.effectiveBackgroundMode == .desktop ? .none : .layer
    }

    /// From the cover, or the colours the user has set for the lyrics.
    private func posterPaints(_ ink: LyricInk) -> PosterPaints {
        PosterPaints.make(ink.mode == .customGradient ? ink.sources : palette.map { Perceptual.oklab(sRGB: SIMD3(Double($0.x), Double($0.y), Double($0.z))) })
    }

    /// The ground at `time`, under the line being sung (`index`) or the one
    /// coming on.
    ///
    /// In a mix the next line's may be another layout's: that is laid over
    /// the one there is (`under`), which stays until it is covered.
    private func posterGround(_ scene: SceneLines, index: Int, time: Double, live: Bool) -> StageGround? {
        let lines = scene.lines
        // (In a mix that is one layout it comes on under the last line before it, and goes under the first one after.)
        guard groundPlace == .layer, lines.indices.contains(index), paintsGround(index) || mix?.paints == true || composition(at: index).welds else { return nil }
        func sung(_ from: Int, _ step: Int) -> Int? { sungLine(from, step, in: lines).flatMap { paintsGround($0) ? $0 : nil } }
        // (In a mix that is one layout: the one of ours that the line is in.)
        func style(_ row: Int) -> LyricComposition { let style = composition(at: row); return style.welds ? Weld.kind(style, songPlace(row)) : style }
        func alike(_ row: Int, _ next: Int) -> Bool { style(row) == style(next) }
        func onset(_ row: Int) -> Double { LyricPhraseRuns.firstOnset(of: lines[row]) ?? lines[row].start }
        func joined(_ row: Int?, _ next: Int?) -> Bool {
            guard let row, let next else { return false }
            // It stays up through a break that the layout draws on it, and goes for one drawn over the wallpaper.
            if restAfter(row, in: scene) != nil { return false }
            return onset(next) - leaves(row, in: scene) < PosterGround.rest
        }
        func comes(_ row: Int) -> Double? {
            // (Out of another of ours the line comes on by itself, as its words do: `WeldedLayout.draw`.)
            if composition(at: row).welds, let last = sungLine(row - 1, -1, in: lines), !alike(last, row) { return nil }
            return StageCarry.comesOn(stageCarry(row, lines: lines, fingerprint: scene.fingerprint), composition: composition(at: row))
        }
        func comes(after row: Int) -> Double? { stageCarry(row, lines: lines, fingerprint: scene.fingerprint)?.outgoing == nil ? nil : lines.indices.contains(row + 1) ? comes(row + 1) : nil }
        func turns(_ row: Int, joins: Bool) -> Double {
            comes(row) ?? taken(row)?.on
                ?? onset(row) - (joins ? 0.30 : PosterGround.move + 0.12)
        }
        /// In a mix that is one layout a ground comes with the words, as they give way to one another, and not ahead of them: the
        /// last of the line before was read on it.
        func taken(_ row: Int) -> (on: Double, takes: Double)? {
            guard composition(at: row).welds, let last = sungLine(row - 1, -1, in: lines), !alike(last, row),
                  let on = StageCarry.comesOn(stageCarry(row, lines: lines, fingerprint: scene.fingerprint), composition: composition(at: row)) else { return nil }
            return (on, Weld.takes(on, starts: onset(row)))
        }
        /// When another layout's ground is laid over the one before it.
        func covers(_ row: Int, _ last: Int) -> Double { if let taken = taken(row) { return taken.on }; return max(onset(row) - 0.60, min(LyricPhraseRuns.lastOnset(of: lines[last]) + 0.16, onset(row) - 0.30)) }
        let last = sung(index, -1).flatMap { time >= lines[$0].start ? $0 : sung($0 - 1, -1) }
        // (In a mix that is one layout not every line has a ground: the next one from here on, not the song's first.)
        let ahead = composition(at: index).welds ? (time >= lines[index].start ? index + 1 : index) : 0
        let next = sung(last.map { $0 + 1 } ?? ahead, 1)
        guard let front = next.flatMap({ row in
                  if let last, joined(last, row), !alike(last, row) { return time >= covers(row, last) ? row : nil }
                  return time >= turns(row, joins: joined(last, row)) ? row : nil
              }) ?? last,
              let line = posterLine(front, scene: scene, live: live) else { return nil }
        let earlier = sung(front - 1, -1), stays = joined(earlier, front), joins = stays && alike(earlier ?? front, front)
        // (As the line's own view leaves: `stageExitStart`.)
        let leaving = leaves(front, in: scene), exit = heldUntil(front, lines: lines, fingerprint: scene.fingerprint) == nil ? min(leaving, Self.stageHeldUntil(lines[front])) : leaving
        var there = PosterGround.here(at: time, starts: onset(front), leaves: exit, joins: joins, joined: joined(front, sung(front + 1, 1)))
        // Where the next line is over the wallpaper again, it is off by the time that is sung, and goes as the words do.
        if composition(at: front).welds, let after = sungLine(front + 1, 1, in: lines), !paintsGround(after), onset(after) - leaving < PosterGround.rest,
           let off = StageCarry.comesOn(stageCarry(after, lines: lines, fingerprint: scene.fingerprint), composition: composition(at: after)), time >= off {
            let gone = min(1, (time - off) / Weld.takes(off, starts: onset(after)))
            there = (min(there.here, 1 - gone), true)
        }
        if !stays, !there.leaving, let taken = taken(front) { there.here = min(1, max(0, (time - taken.on) / taken.takes)) }
        var under: Int?
        if stays, !joins, let earlier {
            let laid = min(1, max(0, (time - covers(front, earlier)) / (taken(front)?.takes ?? 0.48)))
            if !there.leaving { there.here = laid }
            if laid < 1 { under = earlier }
        }
        guard there.here > 0 || under != nil else { return nil }
        // The room the words have (`StageLyricView.posterBody`): the same for every line of the song.
        let room = posterRoom(foot: groundFoot(scene, front))
        let before = joins ? earlier.flatMap { posterLine($0, scene: scene, live: live) } : nil
        let rest = restAround(scene, time: time, live: live).flatMap { around in cache.rest.flatMap { $0.takes == around.takes && time >= around.takes && time < around.gives ? $0 : nil } }
        // (Under a line that waits it is as the words are.)
        let set = awaited(front, in: scene) != nil && PosterWaits.suits(line) ? composition(at: front).posterLayout.map { PosterWaits.time($0, line, in: room, at: time) } ?? time : time
        let ground = PosterGround(time: set, line: line, before: before, turns: turns(front, joins: joins), comes: comes(front), goes: comes(after: front), exitStart: exit,
                                  here: there.here, leaving: there.leaving, room: room, reduceMotion: reduceMotion, paints: posterPaints(cache.lastInk), rest: rest)
        // The one that is covered, as it stood.
        let covered = under.flatMap { row -> StageGround.One? in
            guard let line = posterLine(row, scene: scene, live: live) else { return nil }
            return .init(style: style(row), ground: PosterGround(time: time, line: line, before: nil, turns: onset(row) - 2, comes: comes(row), goes: nil, exitStart: .infinity, here: 1, leaving: false,
                                                                           room: room, reduceMotion: reduceMotion, paints: ground.paints))
        }
        return StageGround(top: .init(style: style(front), ground: ground), under: covered)
    }

    /// The paint the whole song lies on, in a mix that is one painted layout: a colour for each part, the next one there just
    /// before that is sung.
    private func posterBase(_ scene: SceneLines, index: Int, time: Double) -> PosterBase? {
        let lines = scene.lines
        guard groundPlace == .layer, lines.indices.contains(index), Weld.based(composition(at: index)), let places = mix?.places, places.count == lines.count else { return nil }
        let paints = posterPaints(cache.lastInk), opens = lines.indices.filter { places[$0].opens && SongParts.sung(lines[$0]) }
        func onset(_ row: Int) -> Double { LyricPhraseRuns.firstOnset(of: lines[row]) ?? lines[row].start }
        // A ground of a layout's own hides the change, where there is one on either side of it: then it is made in one.
        func turns(_ k: Int) -> (time: Double, hidden: Bool) {
            if paintsGround(opens[k]) { return (onset(opens[k]) + 0.05, true) }
            if let last = sungLine(opens[k] - 1, -1, in: lines), paintsGround(last) { return (onset(last) + 0.05, true) }
            return (onset(opens[k]) - PosterBase.ahead, false)
        }
        // (The first part's is there from the start of the song.)
        let next = opens.indices.dropFirst().first { turns($0).time > time } ?? opens.count, now = max(0, next - 1)
        var base = PosterBase(colour: paints.line(now).field, room: posterRoom(foot: 0), reduceMotion: reduceMotion)
        if next < opens.count, case let turn = turns(next), !turn.hidden {
            let share = 1 - (turn.time - time) / PosterBase.takes
            if share > 0 { base.next = paints.line(next).field; base.share = min(1, share) }
        }
        return base
    }

    private func posterRoom(foot: CGFloat) -> PosterRoom {
        PosterRoom(stage: CGSize(width: maxWidth, height: maxHeight), reach: stageReach, unit: max(16, baseSize * 0.8 * CGFloat(min(1.5, max(0.7, settings.lyricScale)))), foot: foot, own: settings.posterOwn, type: mix?.type)
    }

    /// The one line `row` is set in (`renderLyricLine`), which a break must have too.
    private func posterRoom(_ row: Int, in scene: SceneLines) -> PosterRoom {
        posterRoom(foot: composition(at: row).isPoster || paintsGround(row) && groundPlace == .layer ? groundFoot(scene, row) : scene.cardInset)
    }

    /// The ground the stage is on, and while it is being laid the one it covers.
    struct StageGround {
        struct One { var style: LyricComposition, ground: PosterGround }
        var top: One, under: One?
    }

    /// The room at the foot of a ground for whatever may be written there in
    /// this song, a kept title among it: the same from line to line, or the
    /// ground would be cut anew at each.
    private func groundFoot(_ scene: SceneLines, _ row: Int) -> CGFloat {
        let lines = scene.lines, scale = CGFloat(min(1.5, max(0.7, settings.lyricScale))), size = baseSize * Self.translationShare * scale
        let translated = style.showsTranslations && !style.translationPlacement.atEdge && (cache.hasTranslations(lines, fingerprint: scene.fingerprint) || !scene.machineTranslations.isEmpty)
        // (What the layout sets itself is on its block, not at its foot.)
        let sets = composition(at: row).posterSets
        let read = readingDisplay == .below && !scene.romanized.isEmpty && !sets.contains(.readings), answered = style.backingVocals && cache.hasBacking(lines, fingerprint: scene.fingerprint) && !sets.contains(.answers)
        let written = (translated ? size * translationRows(scene) : 0) + (read ? baseSize * ReadingLine.share * scale * 2.0 : 0) + (answered ? baseSize * 0.8 * scale * 0.9 + maxHeight * 0.035 : 0)
        return max(scene.footInset, scene.cardInset) + (written > 0 ? written + baseSize * 0.2 : 0)
    }

    /// The room a translation has there, in type sizes: that of two rows where the song has one that needs them.
    private func translationRows(_ scene: SceneLines) -> CGFloat {
        let size = baseSize * Self.translationShare * CGFloat(min(1.5, max(0.7, settings.lyricScale)))
        return cache.translationLength(scene.lines, scene.machineTranslations, fingerprint: scene.fingerprint) * 0.5 * size > maxWidth * Self.translationWidth ? 2.6 : 1.5
    }

    /// The top of the ground, for the strip over the menu bar.
    private func groundStrip(_ request: MenuBarPageFeed.Request, _ content: LyricSceneContent, key: LyricSceneKey, time: Double, shown: Double) -> AnyView? {
        guard shown > 0.001, !extras.karaoke, key.kind == .synced, cache.ground != nil || cache.base != nil else { return nil }
        return AnyView(MenuBarPage(displayID: request.displayID, dimmed: request.dimmed, page: AnyView(ZStack {
            if let base = cache.base { PosterBaseLayer(base: base, top: request.height) }
            if let ground = cache.ground { PosterGroundLayer(composition: ground.style, ground: ground.ground, top: request.height) }
        }.opacity(shown))))
    }

    /// How much moves on this frame: anything in its entrance, sweep, swell,
    /// release or exit needs every frame; a break with only the slow float,
    /// drifting colour or wandering dots needs far fewer; a stage with
    /// nothing left to change needs none (`LyricPace.quietLevel`).
    private func level(_ content: LyricSceneContent, key: LyricSceneKey, transition: LyricSceneMemory.Transition, shown: Double,
                       target: Double, ink: LyricInk, wall: Double) -> LyricPace.Level {
        if shown > 0.001, !transition.leaving.isEmpty || transition.incomingPresence < 1 { return .active }
        // The loading notice fading in, after its delay.
        if key.kind == .loading, let since = cache.loadingSince,
           (WallpaperMotion.loadingDelay - 0.1)...(WallpaperMotion.loadingDelay + WallpaperMotion.loadingIn + 0.05)
            ~= wall - since { return .active }
        let drifting = ink.mode.drifts || !ink.settled
        let noticeAge: TimeInterval?
        switch key.kind {
        case .idle: noticeAge = idleNoticeSince(nowPlaying.idleSince).map { Date().timeIntervalSince($0) }
        case .missing: noticeAge = lyricsVM.notFoundAt.map { Date().timeIntervalSince($0) }
        default: noticeAge = nil
        }
        // Karaoke scoring's end card and night stats play on while the song
        // stands still at its end (`KaraokeScoreStage.moves`).
        if key.kind == .synced, extras.karaoke, karaokeOptions.scoring, shown > 0.001,
           KaraokeScoreLayer.moves(at: time, wall: wall) { return .active }
        if let quiet = LyricPace.quietLevel(.init(kind: key.kind, shown: shown, target: target,
                                                  playing: nowPlaying.isPlaying, colourMoves: drifting,
                                                  noLyrics: appSettings.noLyrics, noticeAge: noticeAge,
                                                  scrolls: !reduceMotion),
                                            timing: Self.noticeTiming) {
            return quiet
        }
        switch key.kind {
        case .idle, .missing, .loading, .plain:
            return .active
        case .synced where extras.karaoke:
            let schedule = cache.karaokeSchedule(lyricsVM.lines, fingerprint: key.fingerprint)
            let lookMoves = schedule.moves(at: time, look: karaokeOptions.look)
            let titleMoves = showsKaraokeTitle && KaraokeTitle.moves(at: time, firstAppear: schedule.entries.first?.appear,
                                                                     mode: karaokeOptions.title)
            let scoring = karaokeOptions.scoring && KaraokeScoreLayer.moves(at: time, wall: wall)
            return lookMoves || titleMoves || scoring ? .active : drifting ? .ambient : .still
        case .synced:
            let paced = pacedLines(content, key: key), lines = paced.lines, time = self.time * paced.tempo
            let index = cache.lineIndex(for: lines, fingerprint: paced.fingerprint).line(at: time) ?? 0
            let lead = max(0.9, settings.nextWordPreviewLead * paced.tempo + 0.15)
            var sings = false
            for row in max(0, index - 3)...max(0, min(lines.count - 1, index + 1)) where lines.indices.contains(row) {
                let line = lines[row]
                if composition(at: row) == .book {
                    // Every frame while the camera is on its way to a line.
                    if !reduceMotion, BookCamera.travels(to: line, at: time, tempo: content.tempo) || cache.bookActing.contains(where: { $0.contains(time) }) { return .active }
                    if time >= line.start - lead, time <= line.end + Self.wordActiveTail { sings = true }
                    continue
                }
                if time >= line.start - lead, time <= line.start + 0.8 { return .active }
                // Where the renderer starts the exit, which for most layouts
                // is earlier than the phrase's: measured from the phrase's,
                // those exits played at 12 or 24 fps.
                let exit = renderedExitStart(row, in: lines, fingerprint: paced.fingerprint)
                if time >= exit - 0.2, time <= exit + LyricPhraseTiming.exitSpan(for: composition(at: row)) + 0.1 {
                    return .active
                }
                // A rolling word fades out until 1.45 s after its end
                // (`vc_rolling_pose`): its last quarter second ran at 12 or
                // 24 fps when nothing else on the stage needed frames.
                // An action word (`LivelyAction`) runs on up to about 2.2 s
                // after a short word's end: its tail ran at 12 or 24 fps
                // as the last word of a held line.
                // (Its dots go slowly from place to place, `RestDance`: small moves, which thirty frames show whole.)
                if line.isRest {
                    if line.words.count > 1, line.words.contains(where: { time >= $0.start - lead && time <= $0.start + 1 }) { return .active }
                    if time >= line.start, time <= line.end, !reduceMotion { sings = true }
                    continue
                }
                let entering = LetterEntrance.longest / min(1, settings.entranceSpeed(in: composition(at: row)))
                for word in line.words where time >= word.start - lead
                    && time <= max(word.start + entering, Self.actionEnds(start: word.start, end: word.end)) {
                    return .active
                }
            }
            // Road's star or lane dashes stream on between words.
            if composition(at: index) == .road, !reduceMotion, RoadMarkings.chosen != .none { return .active }
            if composition(at: index) == .book {
                // The camera drifts over the page the whole time; in a break
                // it pans across the prose, which steps at a low frame rate.
                if reduceMotion { return sings ? .steady : .still }
                return BookPage.roams(lines, at: time) ? .active : sings ? .steady : .ambient
            }
            if composition(at: index) == .textMessages {
                if settings.showInterludes && TextThread.typing(lines, at: time) { return .active }
                if settings.messageCards, !reduceMotion,
                   cache.messageCardMoves(lines, fingerprint: paced.fingerprint, lifts: style.backingVocals, at: time) { return .active }
                return drifting ? .ambient : .still
            }
            return sings ? .steady : drifting ? .ambient : .still
        }
    }

    /// One scene: whatever the lyric layer shows for a given state.
    @ViewBuilder
    private func scene(_ content: LyricSceneContent, key: LyricSceneKey, time: TimeInterval, wall: Double,
                       live: Bool, energy: Double, ink: LyricInk, layer: CGSize, cut: BookPage.Cut? = nil) -> some View {
        let fallback = ink.base
        switch key.kind {
        case .idle:
            // Say so, then leave the background to itself rather than
            // parking a notice on the desktop for hours. When macOS refuses
            // Lunalyr the player, say that instead: the music may well be
            // playing. The menu bar and Settings keep saying it after this
            // has gone.
            let notice = idleNotice(content.idleSince)
            if let since = notice.hold, let arrived = notice.arrival {
                let now = Date()
                let age = now.timeIntervalSince(since)
                let presence = (1 - Easing.smoothstep((age - Self.idleHoldDuration) / Self.noticeFadeDuration))
                    * vc_settle(now.timeIntervalSince(arrived), 0.6)
                // Words that change while the notice is up cross-fade.
                let swapped = notice.swap.map { Easing.smoothstep(now.timeIntervalSince($0) / 0.3) } ?? 1
                if presence > 0.01 {
                    ZStack {
                        if swapped < 1 {
                            placeholder("Nothing playing", size: baseSize * 0.42, colour: fallback.rest)
                                .opacity(1 - swapped)
                        }
                        if let refused = refusedPlayer {
                            VStack(spacing: baseSize * 0.14) {
                                placeholder(LyricLayer.refusedTitle(refused), size: baseSize * 0.42, colour: fallback.rest)
                                placeholder(LyricLayer.refusedDetail, size: baseSize * 0.24, colour: fallback.rest)
                            }
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: maxWidth)
                            .opacity(swapped)
                        } else {
                            placeholder("Nothing playing", size: baseSize * 0.42, colour: fallback.rest)
                                .opacity(swapped)
                        }
                    }
                    .opacity(presence)
                }
            }
        case .loading:
            // Nothing for a quick lookup; for a slower one, the song's name,
            // quietly, at the lyrics' own scale -- not a system spinner.
            if let since = content.loadingSince {
                // The opening title already names the song.
                let presence = Self.loadingPresence(age: wall - since)
                    * OpeningTitle.yields(to: openingSchedule(content, key: key), at: time)
                if presence > 0.001 {
                    placeholder([content.title, content.artist].filter { !$0.isEmpty }.joined(separator: " · "),
                                size: baseSize * 0.34, colour: fallback.rest)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: maxWidth)
                        .opacity(presence)
                }
            }
        case .plain:
            // No timed source has this track, so the words are shown as a
            // static block instead of nothing at all.
            plainLyrics(content.plainLines, baseSize: baseSize, maxWidth: maxWidth, mood: mood, colour: fallback.rest,
                        progress: PlainLyricsScroll.progress(time: time, duration: content.duration,
                                                             reduceMotion: reduceMotion))
        case .missing:
            // Say so briefly, then get out of the way -- an instrumental
            // should not carry a permanent error notice on the wallpaper.
            switch appSettings.noLyrics {
            case .nothing:
                Color.clear
            case .trackName where openingSchedule(content, key: key) != nil:
                // The opening title stays in its place.
                Color.clear
            case .trackName:
                VStack(spacing: baseSize * 0.12) {
                    Text(content.title)
                        .font(settings.lyricFont(size: baseSize * 0.5, hero: true, mood: mood))
                    Text(content.artist)
                        .font(settings.uiFont(size: baseSize * 0.26, mood: mood))
                        .foregroundStyle(fallback.rest.opacity(0.6))
                }
                .foregroundStyle(fallback.rest.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(FittedLyricStage(available: CGSize(width: maxWidth, height: maxHeight),
                    userScale: CGFloat(settings.lyricScale)))
                .frame(maxWidth: maxWidth)
                .lyricShadow(0.5, radius: 10, y: 2)
            case .notice:
                if let reportedAt = content.notFoundAt {
                    let age = Date().timeIntervalSince(reportedAt)
                    let presence = 1 - Easing.smoothstep(
                        (age - Self.noticeHoldDuration) / Self.noticeFadeDuration
                    )
                    if presence > 0.01 {
                        placeholder(content.offline ? Self.offlineNotice : "Lyrics unavailable",
                                    size: baseSize * 0.34, colour: fallback.rest)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: maxWidth)
                            .opacity(presence)
                    }
                }
            }
        case .synced where extras.karaoke:
            // Karaoke mode: the karaoke stage in place of the layout, over
            // the whole layer. No interlude dots (its countdown says when the
            // singing returns), no credits, action words or symbols.
            karaoke(content, key: key, time: time, layer: layer, wall: wall, live: live)
        case .synced:
            // (`now`: the time by the layout's own clock, as `lines` are. The title, the credits and Book's page go by the song's.)
            let lines = pacedLines(content, key: key, footInset: titleFootInset(content, key: key, layer: layer),
                                   cardInset: titleFootInset(content, key: key, layer: layer, translations: false))
            let sheet = songSheet(content, key: key).lines, now = time * lines.tempo
            // The scene's own song: an outgoing scene's credits keep its
            // title and placement instead of taking the new song's. They
            // wait for the opening title to leave.
            let credits = credits(sheet, content: content, key: key), cues = credits.cues
            let thread = threadShown(lines, time: now, live: live)
            let book = !thread && bookShown(lines, time: now, live: live)
            // In a floating window drawing its own title the opening title takes the middle: a break waits for it. A card in its own
            // window is out of its way.
            let resting = shownIndex(lines, time: now, live: live).map { lines.lines.indices.contains($0) && lines.lines[$0].isRest } == true
            let card = resting && backdropOverride != nil && titleMode == .inline ? openingSchedule(content, key: key) : nil
            let _ = live && !thread && !book ? setAhead(lines, time: now) : ()
            Group {
                if thread {
                    // Text messages: the whole thread, its typing bubble in
                    // place of the large dots.
                    textThread(lines, time: now, live: live, credits: cues.map { $0.paced(lines.tempo) })
                } else if book {
                    // Book: the song as a page, over the whole layer.
                    songPage(content, key: key, time: time, wall: wall, live: live, layer: layer, cut: cut)
                } else {
                    currentLine(style.backingVocals ? lines.leading(cache) : lines, time: now, live: live, energy: energy,
                        lyricOpacity: card.map { $0.kept ? 1 : OpeningTitle.yields(to: $0, at: time) } ?? 1)
                }
            }
                // Book's paper covers the wallpaper: it pauses under it.
                .preference(key: BookCoversWallpaper.self, value: book)
                .preference(key: LyricsReachTop.self, value: thread || topReached(lines, time: now, live: live))
                .environment(\.lyricTempo, lines.tempo)
                .overlay {
                    // Text messages has its credits as replies in the thread.
                    if !thread && !book { creditsOverlay(sheet, pages: credits.pages, content: content, time: time) }
                }
                .modifier(LastingStage(size: layer, on: !thread && !book && lastingStage(lines.lines)))
        }
    }

    /// Whether the song's stage is one lasting surface. Scattered's words keep their sizes and never needed one: it is a
    /// third dearer with it. (The same all through a song, so the stage is never built anew in the middle of it. Nothing
    /// in there may host a view of AppKit's: the title card, whose cover can be a video, is outside.)
    private func lastingStage(_ lines: [LyricsFetcher.Line]) -> Bool {
        mix != nil || lines.indices.first.map { composition(at: $0) != .scattered } == true
    }

    private func karaoke(_ content: LyricSceneContent, key: LyricSceneKey, time: Double, layer: CGSize,
                         wall: Double, live: Bool = true) -> some View {
        let (lines, readings) = Self.karaokeLines(content.lines, romanized: content.romanized, display: karaokeReadingDisplay)
        let settings = self.settings, mood = self.mood
        let schedule = cache.karaokeSchedule(lines, fingerprint: key.fingerprint)
        // Scroll takes the lyrics' own colours, exactly as chosen.
        let base = karaokeOptions.look == .scroll ? ink(wall: wall).base : nil
        let scrollColours = base.map { (rest: $0.rest, sung: $0.sung) }
        // Karaoke's own type (`KaraokeType`, its East Asian faces in the
        // song's script's order), or the lyric font.
        let ownFace = !karaokeOptions.usesLyricFont
        let script = cache.karaokeTexts.script(lines, key: key.fingerprint)
        let font: (CGFloat) -> CTFont = { ownFace ? KaraokeType.font(.lyric, size: $0, script: script)
            : settings.lyricFace(size: $0, hero: true, mood: mood) }
        let readingFont: (CGFloat) -> CTFont = { ownFace ? KaraokeType.font(.reading, size: $0, script: script)
            : settings.lyricFace(size: $0, hero: false, mood: mood) }
        // Karaoke scoring (`KaraokeScoreLayer`): the end card's and night
        // stats' scrim under the lyrics, so they are never darkened; the
        // strip, card and stats over them. The corner title moves to the
        // top right while the strip shows.
        let scoring = showsKaraokeExtras && karaokeOptions.scoring
        let song = "\(key.track)-\(key.fingerprint)"
        let stripCorner = KaraokeScoreLayer.stripShows(scoring: scoring, microphones: karaokeOptions.microphones)
        let translationFont: (CGFloat) -> CTFont = { ownFace ? KaraokeType.font(.translation, size: $0, script: script)
            : settings.lyricFace(size: $0, hero: false, mood: mood) }
        // Lyrics round 3: translations, duet colours, the voice (KaraokeLyricOptions.swift).
        let translations = Self.karaokeTranslations(content, mode: karaokeReadings, look: karaokeOptions.look)
        let partColours = KaraokeDuet.colours(lines, schedule: schedule, parts: karaokeOptions.duetParts,
                                              duet: karaokeOptions.duetSung)
        let voice = karaokeVoice(time: time)
        return ZStack {
            if scoring {
                KaraokeScoreLayer(lines: lines, song: song, time: time, playing: nowPlaying.isPlaying, wall: wall,
                                  part: .scrim, live: live, reduceMotion: reduceMotion, font: font,
                                  cache: cache.karaokeTexts)
            }
            if karaokeOptions.look == .textMessages {
                karaokeThread(lines, readings: readings, schedule: schedule, time: time, layer: layer,
                              fingerprint: key.fingerprint)
            } else {
                KaraokeStage(lines: lines, readings: readings, schedule: schedule, time: time,
                             look: karaokeOptions.look, scrollColours: scrollColours,
                             reduceMotion: reduceMotion,
                             font: font, readingFont: readingFont,
                             scale: Self.karaokeScale(settings.lyricScale),
                             cache: cache.karaokeTexts,
                             translations: translations, translationFont: translationFont,
                             partColours: partColours, voice: voice)
            }
            if scoring {
                // Feeds the scorer the song's lines and time, and draws
                // (the scene on screen only, not one fading out).
                KaraokeScoreLayer(lines: lines, song: song, time: time, playing: nowPlaying.isPlaying, wall: wall,
                                  live: live, reduceMotion: reduceMotion, font: font, cache: cache.karaokeTexts)
            }
            if showsKaraokeTitle {
                KaraokeTitle(title: content.title, artist: content.artist, time: time,
                             firstAppear: schedule.entries.first?.appear, mode: karaokeOptions.title,
                             corner: stripCorner ? .topTrailing : karaokeOptions.corner, accent: karaokeOptions.look.accent,
                             topInset: karaokeTopInset,
                             font: font,
                             cache: cache.karaokeTexts)
            }
            // Cheer pad emoji (`KaraokeCheer`): up the right edge, clear of
            // the rows. The live song's only, so a song change draws them once.
            if live, showsKaraokeExtras {
                KaraokeCheerLayer(lane: KaraokeCheerLane(
                    layer: layer,
                    lyricTop: KaraokeCheerLane.lyricTop(look: karaokeOptions.look, height: layer.height,
                                                        scale: Self.karaokeScale(settings.lyricScale),
                                                        spaced: KaraokeCheerLane.spaced(schedule, readings: readings),
                                                        plan: cache.karaokeTexts.latestPlan,
                                                        lane: !schedule.lane.items.isEmpty),
                    titleTopRight: showsKaraokeTitle && karaokeOptions.title.corner && karaokeOptions.corner == .topTrailing,
                    topInset: karaokeTopInset))
            }
        }
        .frame(width: layer.width, height: layer.height)
    }

    /// Karaoke's Text messages: the thread over the whole layer, each line's
    /// bubble arriving whole on the karaoke schedule (so the line ahead is
    /// there to read) and swept as it is sung, backing vocals replying, the
    /// typing bubble in the gaps, and 3, 2, 1 into each verse. No reactions
    /// or action words, as in Karaoke's other looks. Set in the thread's own
    /// chat face, not Karaoke's.
    private func karaokeThread(_ lines: [LyricsFetcher.Line], readings: [Int: [LyricsFetcher.Word]],
                               schedule: KaraokeSchedule, time: Double, layer: CGSize, fingerprint: Int) -> some View {
        let thread = TextThread.karaoke(lines, readings: readings, schedule: schedule, time: time,
                                        keep: Self.threadLines,
                                        sides: cache.threadSides(lines, fingerprint: fingerprint))
        let type = min(KaraokeStage.typeSize(.textMessages, height: layer.height,
                                             scale: Self.karaokeScale(settings.lyricScale)),
                       layer.width / 18, layer.height / 7)
        return TextThreadView(messages: thread.messages, time: time, stageSize: layer, baseSize: baseSize, mood: mood,
                              typing: true, songStart: thread.songStart, karaoke: true, typeSize: type)
    }

    // MARK: Karaoke lyrics round 3: readings, translations, the voice

    /// Readings › in force (`KaraokeReadingsMode.effective`).
    private var karaokeReadings: KaraokeReadingsMode {
        KaraokeReadingsMode.effective(karaokeOptions.readings, settings: readingDisplay)
    }

    /// How karaoke asks for romanisations: under the line when Readings ›
    /// romanises (even with Settings' readings off), in place of the line
    /// when Settings says so.
    private var karaokeReadingDisplay: RomanizationOptions.Display {
        KaraokeReadingsMode.display(karaokeReadings, settings: readingDisplay)
    }

    /// The readings the scene carries: karaoke's while Karaoke is on.
    private var sceneReadingDisplay: RomanizationOptions.Display {
        extras.karaoke ? karaokeReadingDisplay : readingDisplay
    }

    /// Each line's translation, the source's or one made on this Mac, when
    /// Readings › translates and the look shows them (Stage and Neon).
    nonisolated static func karaokeTranslations(_ content: LyricSceneContent, mode: KaraokeReadingsMode,
                                                look: KaraokeLook) -> [Int: String] {
        guard mode.translates, look == .stage || look == .neon else { return [:] }
        var out: [Int: String] = [:]
        for (index, line) in content.lines.enumerated() {
            if let text = line.translation ?? content.machineTranslations[index] { out[index] = text }
        }
        return out
    }

    /// The singer's voice for voice-lit lyrics: only while Scoring listens
    /// to a picked mic, on the wallpaper and the karaoke screen.
    private func karaokeVoice(time: Double) -> KaraokeVoiceLight? {
        guard showsKaraokeExtras, karaokeOptions.scoring, karaokeOptions.voiceLit, !karaokeOptions.microphones.isEmpty,
              case .listening = KaraokeScoringModel.shared.status else { return nil }
        // Read, not observed: the frame is drawn on the layer's own clock.
        return cache.karaokeVoice.light(KaraokeScoringModel.shared.live, at: time, motion: !reduceMotion)
    }

    /// The karaoke title is drawn on the wallpaper (and the karaoke screen),
    /// not in the floating lyrics.
    private var showsKaraokeTitle: Bool {
        showsKaraokeExtras && karaokeOptions.title != .off
    }

    /// The title and the score are drawn on the wallpaper (and the karaoke
    /// screen), not in the floating lyrics.
    private var showsKaraokeExtras: Bool {
        titleMode == .inline && backdropOverride == nil
    }

    /// The user's lyric size against the shipped one, within reason.
    nonisolated static func karaokeScale(_ lyricScale: Double) -> CGFloat {
        CGFloat(min(1.4, max(0.6, lyricScale / ShippedDefaults.lyricScale)))
    }

    /// The lines karaoke sets, and the romanisations under them: as they
    /// are with readings off or under the line; with readings in place of
    /// the line, each line that has one is set in its reading instead.
    nonisolated static func karaokeLines(_ lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]],
                             display: RomanizationOptions.Display)
        -> (lines: [LyricsFetcher.Line], readings: [Int: [LyricsFetcher.Word]]) {
        switch display {
        case .off: return (lines, [:])
        case .below: return (lines, romanized)
        case .replace:
            var replaced = lines
            for (index, words) in romanized where replaced.indices.contains(index) && !words.isEmpty {
                replaced[index].text = words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                replaced[index].words = words
            }
            return (replaced, [:])
        }
    }

    @ViewBuilder
    private func creditsOverlay(_ scene: SceneLines, pages: [CreditTitles.Page], content: LyricSceneContent,
                                time: Double) -> some View {
        // (Once the last has gone nothing is built for them.)
        if let last = pages.last, time < last.end + CreditTitles.fadeOut {
            // Low on the side the song's title card is not; at the head while
            // something is written along the foot.
            let foot = (readingDisplay == .below && !scene.romanized.isEmpty) || (style.showsTranslations && !style.translationPlacement.overWords
                && (cache.hasTranslations(scene.lines, fingerprint: scene.fingerprint) || !scene.machineTranslations.isEmpty))
            CreditsLayer(pages: pages, time: time, stageSize: CGSize(width: maxWidth, height: maxHeight), baseSize: baseSize,
                         onLeft: (OpeningTitle.Placement.stored().corner?.x ?? 0) > 0.45, atTop: foot, mood: mood)
        }
    }

    /// The song's opening title for a scene, or nil when it has none: the
    /// setting is off or nothing is playing. For the song playing, once its
    /// lookup has found no lyrics, the card that stays (unless `staying` is
    /// false), leaving when lyrics arrive; once a lookup that a card entered
    /// during has ended, that card carried on (`OpeningTitle.carried`).
    private func openingSchedule(_ content: LyricSceneContent, key: LyricSceneKey,
                                 staying: Bool = true) -> OpeningTitle.Schedule? {
        guard style.openingTitle, !content.title.isEmpty, key.kind != .idle else { return nil }
        // Karaoke mode moves the title out of the rows' way (`KaraokeTitle`).
        if extras.karaoke, key.kind == .synced { return nil }
        let keep = style.openingTitleKeeps || titleStays
        // A kept card stays whatever the lookup finds.
        if staying, !keep, let stay = opening.currentStay(track: key.track) {
            let card = OpeningTitle.staying(joined: content.joined, found: stay.found)
            return stay.lyricsAt.map { OpeningTitle.leaving(card, at: $0) } ?? card
        }
        let words: OpeningTitle.Words
        switch key.kind {
        case .idle: return nil
        case .loading, .missing: words = .none
        case .plain: words = .showing
        case .synced: words = .timed(firstLine: OpeningTitle.firstSung(content.lines))
        }
        let card = OpeningTitle.schedule(words: words, joined: content.joined, previewLead: settings.nextWordPreviewLead,
                                         keep: keep)
        if staying, let hold = opening.currentHold(track: key.track) {
            return OpeningTitle.carried(hold.card, into: card, at: hold.arrival)
        }
        return card
    }

    /// Whether a leaving scene leaves its card to the staying one: the same
    /// song's card, entered at the same moment, so it is the same card.
    static func yieldsToStaying(_ key: LyricSceneKey, ownStart: Double?, staying: OpeningTitle.Schedule?,
                                track: Int) -> Bool {
        guard let staying, key.track == track else { return false }
        return ownStart.map { abs($0 - staying.start) < 1e-6 } ?? true
    }

    /// Whether a leaving scene draws its own card (`ownCard`: one the
    /// staying card does not stand for): not when it leaves for a change of
    /// layout, whose arriving scene owns the card (`liveCardLevel`).
    static func leavingDrawsCard(_ scene: LyricSceneMemory.Outgoing, ownCard: Bool) -> Bool {
        ownCard && scene.fade != .restyle
    }

    /// How strong the arriving scene's card is drawn, 0...1: whole for a
    /// staying card; otherwise the scene's own presence, plus what the
    /// same song leaving in its old layout (`.restyle`) still holds. A
    /// change of layout leaves the card to the arriving scene, so it holds
    /// the level it had through the cross-fade, rather than fading in again
    /// or being doubled by the leaving copy. By song, not by key: a better
    /// lyric source taking over in place during the fade changes the key.
    static func liveCardLevel(staying: Bool, key: LyricSceneKey,
                              transition: LyricSceneMemory.Transition) -> Double {
        if staying { return 1 }
        var level: Double = transition.incomingPresence
        for leaving in transition.leaving where leaving.scene.fade == .restyle && leaving.scene.key.track == key.track {
            level += leaving.presence
        }
        return min(1, max(0, level))
    }

    @ViewBuilder
    private func openingTitle(_ content: LyricSceneContent, key: LyricSceneKey, time: Double,
                              staying: Bool = true, coverFade: (track: Int, value: Double)? = nil) -> some View {
        if titleMode != .none, let phase = OpeningTitle.phase(openingSchedule(content, key: key, staying: staying), at: time) {
            // A kept card stops waiting for a cover that never comes
            // (`OpeningTitle.keptCoverWait`), and a later one stays off it.
            let gaveUp = opening.coverGivenUp(track: key.track, waiting: content.coverPending && content.artwork == nil,
                                              kept: phase.kept, wall: wall)
            OpeningTitleCard(phase: phase.drawn, title: content.title, artist: content.artist,
                             album: OpeningTitle.albumLine(album: content.album, title: content.title),
                             reading: opening.reading(of: content.title, options: style.readingSnapshot(readingOptions.snapshot)),
                             cover: gaveUp ? nil : OpeningTitle.cover(content.artwork, enabled: style.openingTitleCover),
                             motionCover: gaveUp ? nil : content.motionCover, paused: !animating,
                             coverPending: !gaveUp && content.coverPending && style.openingTitleCover,
                             coverFade: coverFade.map { key.track == $0.track ? $0.value : 1 } ?? 1,
                             baseSize: baseSize, mood: mood,
                             floating: backdropOverride != nil && titleMode == .inline, window: titleMode == .only,
                             cornerShade: OpeningTitle.shadesCorner(karaoke: extras.karaoke),
                             look: style.titleCard, played: style.titleCard.tellsTime && content.duration > 0 ? min(content.duration, max(0, time)).rounded(.down) : nil,
                             length: style.titleCard.tellsTime ? content.duration.rounded(.down) : 0, tint: style.titleCard == .player ? palette.first : nil,
                             paper: backdropOverride == nil ? cache.director.paperAmount : 0)
                .equatable()
        }
    }

    private func instrumentalGap(at time: Double, windows: [VCVocalWindow], duration: Double) -> VCVocalGap? {
        var gap = VCVocalGap()
        let found = windows.withUnsafeBufferPointer {
            vc_vocal_gap($0.baseAddress, Int32($0.count), time, duration, LyricPhraseRuns.breakGap, &gap)
        }
        return found != 0 ? gap : nil
    }

    /// 0...1: the loading notice, `age` seconds into a lookup. Nothing for
    /// a lookup that answers within `loadingDelay`, then a gentle fade in.
    static func loadingPresence(age: Double) -> Double {
        Easing.smoothstep((age - WallpaperMotion.loadingDelay) / WallpaperMotion.loadingIn)
    }

    /// No lyrics were found while the Mac was offline: say so, rather than
    /// that the song has none.
    static let offlineNotice = "You’re offline. Lyrics will load when you reconnect."

    /// Unsynced lyrics, all of them: the block scrolls slowly through the
    /// song in step with its progress, with soft edges, instead of stopping
    /// after fourteen lines.
    /// With Reduce Motion (`progress` nil) the whole block is fitted to the
    /// stage and stays still.
    @ViewBuilder
    private func plainLyrics(_ plainLines: [String], baseSize: CGFloat, maxWidth: CGFloat, mood: TrackMood,
                             colour: Color, progress: Double?) -> some View {
        if let progress {
            scrollingPlainLyrics(plainLines, baseSize: baseSize, maxWidth: maxWidth, mood: mood, colour: colour,
                                 progress: progress)
        } else {
            plainBlock(plainLines, size: baseSize * CGFloat(min(1.5, max(0.7, settings.lyricScale))) * 0.3,
                       maxWidth: maxWidth, mood: mood, colour: colour)
                .modifier(FittedLyricStage(available: CGSize(width: maxWidth, height: maxHeight), userScale: 1, neutral: 1))
                .lyricShadow(0.4, radius: 8, y: 2)
        }
    }

    private func plainBlock(_ plainLines: [String], size: CGFloat, maxWidth: CGFloat, mood: TrackMood,
                            colour: Color) -> some View {
        VStack(spacing: size * 0.42) {
            ForEach(Array(plainLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(settings.lyricFont(size: size, hero: false, mood: mood))
                    .foregroundStyle(colour.opacity(line.isEmpty ? 0 : 0.78))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: maxWidth)
    }

    private func scrollingPlainLyrics(_ plainLines: [String], baseSize: CGFloat, maxWidth: CGFloat, mood: TrackMood,
                                      colour: Color, progress: Double) -> some View {
        let visible = maxHeight * 0.92
        let size = baseSize * CGFloat(min(1.5, max(0.7, settings.lyricScale))) * 0.3
        return plainBlock(plainLines, size: size, maxWidth: maxWidth, mood: mood, colour: colour)
        .visualEffect { block, geometry in
            // A short block sits centred; a long one scrolls through.
            let overflow = geometry.size.height - visible
            return block.offset(y: overflow <= 0 ? -overflow / 2 : -CGFloat(progress) * overflow)
        }
        .frame(height: visible, alignment: .top)
        .clipped()
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                   .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .lyricShadow(0.4, radius: 8, y: 2)
    }

    /// The lines one scene draws from.
    struct SceneLines {
        /// With `BackingVocals.leading`.
        @MainActor func leading(_ cache: LyricLayerCache) -> SceneLines {
            var scene = self
            scene.lines = cache.leading(lines, fingerprint: fingerprint)
            return scene
        }
        private(set) var lines: [LyricsFetcher.Line]
        /// The same with their backing vocals, where they are not timed as the song itself is.
        var whole: [LyricsFetcher.Line]? = nil
        let romanized: [Int: [LyricsFetcher.Word]]
        let fingerprint: Int
        /// How fast the clock is that they are timed by (`LyricTempo`).
        var tempo = 1.0
        /// Translations made on this Mac; a line's own translation wins.
        var machineTranslations: [Int: String] = [:]
        /// How far up from the stage's foot a translation there keeps clear
        /// of the song's kept title card (`titleFootInset`); 0 for none.
        var footInset: CGFloat = 0
        /// The same whether or not translations are shown: a reading under
        /// the line keeps above the card too.
        var cardInset: CGFloat = 0
    }

    /// The share of the stage's width a translation runs across, centred.
    /// A translation's type size against the lyric's base size, in every
    /// layout (the rolling ones drew it at 0.30, the others at 0.34).
    static let translationShare: CGFloat = 0.34
    static let translationWidth: CGFloat = 0.8

    /// A translation set with its line, which `FittedLyricStage` then
    /// scales by up to `fitScale` (the user scale, for layouts fitted with
    /// it): its type size and width before that scale, so on screen it is
    /// `size` and no wider than `width`, as in the layouts that draw it
    /// as it is (the rolling ones, the stage layouts and the screen's edge).
    nonisolated static func fittedTranslation(size: CGFloat, width: CGFloat, fitScale: CGFloat) -> (size: CGFloat, width: CGFloat) {
        let scale: CGFloat = fitScale > 0 ? fitScale : 1
        return (size / scale, width / scale)
    }

    /// How far up from the stage's foot a translation set there -- under
    /// its line, in a rolling stage's band or at the bottom of the screen --
    /// keeps clear of the song's title card, while the card is kept on
    /// screen for the whole song low on the desktop beside the lyrics
    /// (`OpeningTitle.stageFootInset`). One rule for every layout and
    /// placement. Nothing while the card is not kept, is placed elsewhere,
    /// or is drawn in the floating lyrics or its own window, so there the
    /// translations sit as before. Set by the scene, not by the moment, so
    /// it does not move as the card enters or rests.
    /// `translations` false: whether or not translations are shown, for
    /// what else keeps clear of the card (a reading, `cardInset`).
    private func titleFootInset(_ content: LyricSceneContent, key: LyricSceneKey, layer: CGSize,
                                translations: Bool = true) -> CGFloat {
        guard titleMode == .inline, backdropOverride == nil, style.showsTranslations || !translations,
              openingSchedule(content, key: key)?.kept == true else { return 0 }
        let stage = CGSize(width: maxWidth, height: maxHeight)
        return cache.footInset(.init(layer: layer, stage: stage, baseSize: baseSize, look: style.titleCard)) {
            OpeningTitle.stageFootInset(layer: layer, stage: stage, baseSize: baseSize, placement: .stored(),
                                        span: Self.translationWidth, look: style.titleCard)
        }
    }

    /// The line showing at `time`, as the stage counts it.
    private func shownIndex(_ scene: SceneLines, time: Double, live: Bool) -> Int? {
        active(scene, at: time, live: live)
    }

    /// Whether the scene is drawn as a Text messages thread.
    private func threadShown(_ scene: SceneLines, time: Double, live: Bool) -> Bool {
        composition(at: shownIndex(scene, time: time, live: live) ?? 0) == .textMessages
    }

    /// Whether the scene is drawn as a Book page.
    private func bookShown(_ scene: SceneLines, time: Double, live: Bool) -> Bool {
        composition(at: shownIndex(scene, time: time, live: live) ?? 0) == .book
    }

    /// Whether this line or the one before it, still leaving, is drawn as
    /// high as the menu bar.
    private func topReached(_ scene: SceneLines, time: Double, live: Bool) -> Bool {
        let shown = shownIndex(scene, time: time, live: live) ?? 0
        return composition(at: shown).reachesTop || (shown > 0 && composition(at: shown - 1).reachesTop)
    }

    /// Whether a leaving scene goes as a page: its paper and its ink apart
    /// (`Fade.page`).
    private func turnsPage(_ scene: LyricSceneMemory.Outgoing, wall: Double, layer: CGSize) -> Bool {
        guard scene.fade == .page else { return false }
        return drawing(scene.content).bookHoldsCard(scene.content, key: scene.key, time: scene.renderTime(at: wall), live: false, layer: layer)
    }

    /// Where a leaving song's page was given up. `next`: how far in the
    /// next song's introduction is (`introduced`).
    static func cut(_ scene: LyricSceneMemory.Outgoing, wall: Double, next: (since: Double, credits: [Double])? = nil) -> BookPage.Cut? {
        guard scene.fade == .page || scene.fade == .song else { return nil }
        var cut = BookPage.Cut(at: scene.time, age: max(0, wall - scene.wall))
        guard scene.fade == .page else { return cut }
        cut.held = scene.held(at: wall)
        // In step with the next one's; one that waited longer catches up
        // with it rather than being cut off to where that has got to.
        if let next, let came = scene.followed, came.page, came.wall - scene.wall <= BookPage.Cut.holds {
            // (Paused there, the next one waits; this one goes all the same.)
            let gone = max(0, wall - came.wall)
            cut.next = min(max(next.since, gone - 2), 2 * gone)
            cut.credits = next.credits
        }
        return cut
    }

    /// What a song's Book page is set from.
    private func songSheet(_ content: LyricSceneContent, key: LyricSceneKey) -> (lines: SceneLines, credits: [String]) {
        let lines = SceneLines(lines: content.lines, romanized: content.romanized, fingerprint: key.fingerprint,
                               machineTranslations: content.machineTranslations)
        return (lines, credits(lines, content: content, key: key).cues.map(\.text))
    }

    /// A song's credits, which wait for its opening title to leave.
    private func credits(_ lines: SceneLines, content: LyricSceneContent, key: LyricSceneKey) -> LyricCreditMemo.Credits {
        guard style.creditCues else { return .none }
        return cache.credits.credits(in: lines.lines, fingerprint: key.fingerprint, title: content.title, artist: content.artist,
                                     notBefore: openingSchedule(content, key: key)?.clears ?? 0)
    }

    /// The introduction this song opens on, and seconds since it started to
    /// come in on its page; nil where it opens on none, or that has gone again.
    private func introduced(_ content: LyricSceneContent, key: LyricSceneKey, time: Double, layer: CGSize) -> (since: Double, credits: [Double])? {
        guard key.kind == .synced, bookHoldsCard(content, key: key, time: time, live: true, layer: layer),
              BookCamera.Framing.automatic(stage: layer) == .closeUp else { return nil }
        let (lines, credits) = songSheet(content, key: key)
        guard let intro = setPage(lines, title: content.title, artist: content.artist, credits: credits, titlePage: bookTitlePage(content),
                                  framing: .closeUp).arriving(late: cache.bookLate).colophon,
              intro.opens, time < (intro.back ?? .infinity) + BookPage.Colophon.after else { return nil }
        return (time - intro.start, intro.credits.map { $0.start - intro.start })
    }

    /// A song's Book page with everything on it, or only its paper or ink.
    private func songPage(_ content: LyricSceneContent, key: LyricSceneKey, time: Double, wall: Double, live: Bool, layer: CGSize,
                          cut: BookPage.Cut?, layers: BookPageView.Layers = .all, strip: CGFloat? = nil) -> some View {
        let (lines, credits) = songSheet(content, key: key)
        return bookPage(lines, tempo: content.tempo, title: content.title, artist: content.artist, credits: credits, time: time, layer: layer,
                        titlePage: bookTitlePage(content), cover: bookCover(content, key: key, wall: wall),
                        tag: bookTag(content, layer: layer), duration: content.duration, cut: cut, layers: layers, strip: strip)
    }

    /// The top of the page, for the strip over the menu bar: what `stage`
    /// draws of it now, in the same order. Nil where no page is up.
    private func pageStrip(_ request: MenuBarPageFeed.Request, _ content: LyricSceneContent, key: LyricSceneKey, time: Double, wall: Double,
                           transition: LyricSceneMemory.Transition, shown: Double, layer: CGSize) -> AnyView? {
        guard shown > 0.001, !extras.karaoke else { return nil }
        let live = key.kind == .synced && bookHoldsCard(content, key: key, time: time, live: true, layer: layer)
        let leaving = transition.leaving.filter { leaving in
            leaving.presence > 0.001 && leaving.scene.key.kind == .synced && drawing(leaving.scene.content)
                .bookHoldsCard(leaving.scene.content, key: leaving.scene.key, time: leaving.scene.renderTime(at: wall), live: false, layer: layer)
        }
        guard live || !leaving.isEmpty else { return nil }
        let height = Optional(request.height)
        func old(_ scene: LyricSceneMemory.Outgoing, _ layers: BookPageView.Layers) -> some View {
            drawing(scene.content).songPage(scene.content, key: scene.key, time: scene.renderTime(at: wall), wall: wall, live: false, layer: layer,
                                            cut: Self.cut(scene, wall: wall, next: layers == .ink ? introduced(content, key: key, time: time, layer: layer) : nil),
                                            layers: layers, strip: height)
        }
        return AnyView(MenuBarPage(displayID: request.displayID, dimmed: request.dimmed, page: AnyView(ZStack(alignment: .topLeading) {
            ForEach(leaving, id: \.scene.id) { leaving in
                // (Its paper only until the next page's is there, as below it.)
                let turns = turnsPage(leaving.scene, wall: wall, layer: layer)
                if !turns || leaving.scene.followed?.page != true || transition.incomingPresence < 1 {
                    old(leaving.scene, turns ? .paper : .all).opacity(leaving.presence)
                }
            }
            if live {
                songPage(content, key: key, time: time, wall: wall, live: true, layer: layer, cut: nil, strip: height)
                    .opacity(transition.incomingPresence)
            }
            ForEach(leaving.filter { $0.scene.burns(at: wall) && turnsPage($0.scene, wall: wall, layer: layer) }, id: \.scene.id) { old($0.scene, .ink) }
        }
        .opacity(shown)
        .environment(\.lyricReduceMotion, reduceMotion))))
    }

    /// The lines Book sets: readings in place of the lyric are set into the
    /// prose instead of it.
    private func setLines(_ scene: SceneLines) -> [LyricsFetcher.Line] {
        readingDisplay == .replace ? Self.karaokeLines(scene.lines, romanized: scene.romanized, display: .replace).lines : scene.lines
    }

    /// The song set on its page (once: `LyricLayerCache.bookPage`).
    private func setPage(_ scene: SceneLines, title: String?, artist: String?, credits: [String], titlePage: BookPage.TitlePage,
                         framing: BookCamera.Framing) -> BookPage {
        let lines = setLines(scene)
        // (Keyed by how many lines have readings, as they come in after the lyrics.)
        return cache.bookPage(lines, fingerprint: scene.fingerprint, title: title, artist: artist, prose: framing == .closeUp,
                              replaced: readingDisplay == .replace ? 1 + scene.romanized.count : 0, credits: credits, titlePage: titlePage) {
            Dictionary(uniqueKeysWithValues: lines.indices.map { row in
                (row, self.glue(row, words: lines[row].words, scene: scene, live: false))
            })
        }
    }

    /// Book (`BookPageView`): the whole song set into the prose of a page,
    /// the camera on the line being sung. A small stage shows the verse as a
    /// paragraph instead of a close-up.
    private func bookPage(_ scene: SceneLines, tempo: Double, title: String?, artist: String?, credits: [String], time: Double, layer: CGSize,
                          titlePage: BookPage.TitlePage = .init(), cover: (image: NSImage?, level: Double) = (nil, 1),
                          tag: BookTag.Held? = nil, duration: Double = 0, cut: BookPage.Cut? = nil, layers: BookPageView.Layers = .all, strip: CGFloat? = nil) -> some View {
        // Floating over other windows it is a card of paper, not a sheet the
        // size of the window the see-through layouts need; and its title is
        // in the title's own window, not at the head of the page as well.
        let floats = drawnSurface == .floating
        let sheet = floats ? Self.bookCard(in: layer) : layer
        let framing = BookCamera.Framing.automatic(stage: sheet)
        let replaced = readingDisplay == .replace
        let lines = setLines(scene)
        var page = setPage(scene, title: floats ? nil : title, artist: floats ? nil : artist, credits: credits, titlePage: titlePage, framing: framing)
        page.tempo = tempo
        // Its words burn off as the song ends, or as it is given up for another.
        if framing == .closeUp {
            page = page.ending(duration: duration, roams: !reduceMotion)
            if cut == nil { page = page.arriving(late: cache.bookLate) }
            page.cut = cut
        }
        let readings = readingDisplay == .below
            ? cache.bookReadings(scene.lines, romanized: scene.romanized, fingerprint: scene.fingerprint) : [:]
        var translations: [Int: String] = [:]
        if style.showsTranslations {
            for row in scene.lines.indices {
                if let text = (scene.lines[row].translation ?? scene.machineTranslations[row])?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { translations[row] = text }
            }
        }
        // Action words on the lines around now (they move only as they are sung).
        var actions: [Int: [Int: WordAccent]] = [:]
        if !replaced {
            for row in lines.indices where lines[row].wordTimed && lines[row].start < time + 3 && lines[row].end > time - 5 {
                let words = lines[row].words
                // (Parted into words as the page is: a Japanese line has no
                // spaces, and taken as one word its first character moved.)
                let plan = wordAccents(row, words: words, glue: LyricRuns.rollingGlue(line: scene.lines[row], words: words),
                                       rolling: nil, scene: scene)
                guard !plan.isEmpty else { continue }
                // Indexed as Book indexes a line's words: the ones with text.
                let kept = words.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                var byWord: [Int: WordAccent] = [:]
                for (index, word) in kept.enumerated() {
                    if let accent = plan[word.presentationID], accent.action?.playsInBook == true { byWord[index] = accent }
                }
                if !byWord.isEmpty { actions[row] = byWord }
            }
        }
        // (The page being sung, not the ink of one burning off over it.)
        if cut == nil, strip == nil {
            cache.bookActing = actions.flatMap { row, words in
                let kept = lines[row].words.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                return words.keys.filter(kept.indices.contains).map { index in
                    let sung = page.voice(row: row, index: index) ?? kept[index].start...max(kept[index].start, kept[index].end)
                    return sung.lowerBound - 0.1...Self.actionEnds(start: sung.lowerBound, end: sung.upperBound)
                }
            }
            // Nor at half the frames while a backing vocal or a reading burns in.
            for place in page.places where place.start < time + 3 && place.end > time - 3 {
                if readings[place.row] != nil {
                    cache.bookActing.append(place.start - 0.1...max(place.start, place.end) + BookInk.sung.upperBound)
                } else {
                    for line in place.lines {
                        for word in page.lines[line].parts.compactMap(\.lyric) where word.row == place.row && word.backing {
                            cache.bookActing.append(word.start - 0.1...word.start + BookInk.sung.upperBound)
                        }
                    }
                }
            }
        }
        let userScale = CGFloat(min(1.5, max(0.7, settings.lyricScale)))
        return BookPageView(page: page, time: time, stageSize: sheet, framing: framing,
                            look: BookLook(pastels: cache.bookPastels(palette)),
                            scale: userScale, translations: translations, readings: readings,
                            actions: actions,
                            cover: cover.image, coverLevel: cover.level, tag: tag, layers: layers, strip: strip)
            .modifier(BookCard(window: floats ? layer : nil, corner: min(18, sheet.height * 0.08)))
    }

    /// The desktop's page is left as it is: a clip there would cost it a
    /// pass in every frame.
    private struct BookCard: ViewModifier {
        let window: CGSize?, corner: CGFloat
        func body(content: Content) -> some View {
            if let window {
                content.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous)).frame(width: window.width, height: window.height)
            } else { content }
        }
    }

    /// The card of paper Book floats on, in the floating lyrics' window: a
    /// column wide enough to read, and a few lines of it.
    nonisolated static func bookCard(in window: CGSize) -> CGSize {
        CGSize(width: min(window.width, max(window.height * 2.3, 620)).rounded(),
               height: min(window.height, max(window.height * 0.68, 190)).rounded())
    }

    /// With the title kept for the whole song (Song title › Whole song),
    /// Book keeps it on a tag at the end of the book's cord instead of the card.
    private func bookTag(_ content: LyricSceneContent, layer: CGSize) -> BookTag.Held? {
        guard bookKeepsTitle, !content.title.isEmpty, BookCamera.Framing.automatic(stage: layer) == .closeUp else { return nil }
        return .init(title: content.title, artist: content.artist, colour: BookTag.colour(from: palette))
    }

    private var bookKeepsTitle: Bool {
        style.openingTitle && style.openingTitleKeeps && titleMode == .inline && backdropOverride == nil
    }

    /// What the usual title card would show, for Book's own introduction
    /// page, which takes its place (`bookHoldsCard`): the album, the
    /// title's reading, and room for the cover while the card's cover is
    /// on and one is there or on its way.
    private func bookTitlePage(_ content: LyricSceneContent) -> BookPage.TitlePage {
        let covered = style.openingTitle && style.openingTitleCover && (content.artwork != nil || content.coverPending)
        return BookPage.TitlePage(album: OpeningTitle.albumLine(album: content.album, title: content.title),
                                  reading: opening.reading(of: content.title, options: style.readingSnapshot(readingOptions.snapshot)),
                                  plate: covered)
    }

    /// The cover Book prints on its introduction, and how far it has
    /// faded in when it came after the page (as the card's does).
    private func bookCover(_ content: LyricSceneContent, key: LyricSceneKey, wall: Double) -> (image: NSImage?, level: Double) {
        guard style.openingTitle, style.openingTitleCover, let artwork = content.artwork else { return (nil, 1) }
        return (artwork, opening.coverFade(track: key.track, has: true, wall: wall))
    }

    /// Whether Book's own introduction page stands in for the usual title
    /// card: where the lyrics are drawn as a Book page on the desktop (a
    /// title kept for the whole song is on the book's tag
    /// there, `bookTag`). Floating lyrics, the title's own window and
    /// a stage too small for the close-up, which has neither, keep the card.
    nonisolated static func bookHoldsCard(book: Bool, framing: BookCamera.Framing, titleMode: LyricTitleMode, floating: Bool) -> Bool {
        book && framing == .closeUp && titleMode == .inline && !floating
    }

    /// `bookHoldsCard` for a scene's content.
    private func bookHoldsCard(_ content: LyricSceneContent, key: LyricSceneKey, time: Double, live: Bool, layer: CGSize) -> Bool {
        let lines = SceneLines(lines: content.lines, romanized: content.romanized, fingerprint: key.fingerprint)
        let book = !content.lines.isEmpty && !threadShown(lines, time: time, live: live) && bookShown(lines, time: time, live: live)
        return Self.bookHoldsCard(book: book, framing: .automatic(stage: layer), titleMode: titleMode, floating: backdropOverride != nil)
    }

    /// How many lines back the thread is built from: more than it can show.
    static let threadLines = 10
    /// Docked (the chat screen), enough to fill a tall chat to its top.
    static let threadLinesDocked = 30

    /// Text messages (`TextThreadView`): the lines up to the one after the
    /// current, as bubbles with their backing replies, reactions, readings
    /// and translations.
    private func textThread(_ scene: SceneLines, time: Double, live: Bool,
                            credits: [LyricCreditCues.Cue] = []) -> some View {
        let lines = scene.lines
        let index = shownIndex(scene, time: time, live: live) ?? 0
        // The main voice changes side every verse or chorus; backing
        // replies, credits and a duet's second singer sit across from it.
        let sides = cache.threadSides(lines, fingerprint: scene.fingerprint)
        let sung = { (row: Int) -> Bool in
            !lines[row].isInstrumental && lines[row].credit != true && !lines[row].words.isEmpty
        }
        var messages: [TextThread.Message] = []
        // The lead bubbles just before the thread's first: only for its reactions.
        var context: [TextThread.Message] = []
        var first = lines.count
        if !lines.isEmpty {
            let low = max(0, index - (threadDocked ? Self.threadLinesDocked : Self.threadLines))
            // Up to the next sung line, past any instrumental rows, so its
            // typing bubble and bubble arrive on time.
            var high = min(lines.count - 1, index + 1)
            while high < lines.count - 1, lines[high].isInstrumental || lines[high].credit == true || lines[high].words.isEmpty {
                high += 1
            }
            var from = low, back = 0
            while from > 0, back < TextThread.reactionRun {
                from -= 1
                if sung(from) { back += 1 }
            }
            for row in from...max(low, high) {
                let line = lines[row]
                guard sung(row) else { continue }
                if row >= low { first = min(first, row) }
                let readings = scene.romanized[row]
                let words = readingDisplay == .replace ? readings ?? line.words : line.words
                let glue = glue(row, words: words, scene: scene, live: live)
                let accents = line.wordTimed ? wordAccents(row, words: words, glue: glue, rolling: nil, scene: scene) : .none
                let pairs = readingDisplay == .below
                    ? readingPairs(row, readings: readings, words: line.words, glue: glue, scene: scene, live: live) : [:]
                let translation = style.showsTranslations ? line.translation ?? scene.machineTranslations[row] : nil
                let built = TextThread.messages(line: row, words: words, glue: glue, wordTimed: line.wordTimed,
                                                liftsBacking: style.backingVocals, accents: accents, readings: pairs,
                                                translation: translation).map { message in
                    sides.placed(message)
                }
                if row >= low { messages += built } else { context += built }
            }
        }
        let reactions = TextThread.reactions(context + messages)
        // The lines that arrive with a picture, if it is here in time.
        let cards = settings.messageCards
            ? cache.shownCards(lines, fingerprint: scene.fingerprint, lifts: style.backingVocals, rows: first..<lines.count, at: time) : [:]
        // The song's credits reply in the thread, among the lines they came with.
        if !credits.isEmpty {
            let from = lines.indices.contains(max(0, index - (threadDocked ? Self.threadLinesDocked : Self.threadLines)))
                ? lines[max(0, index - (threadDocked ? Self.threadLinesDocked : Self.threadLines))].start : 0
            let replies = TextThread.credits(credits).filter { $0.start >= from - 30 && $0.start <= time + 1 }.map(sides.placed)
            if !replies.isEmpty {
                messages = (messages + replies).enumerated()
                    .sorted { (TextThread.appear($0.element), $0.offset) < (TextThread.appear($1.element), $1.offset) }
                    .map(\.element)
            }
        }
        // The song's first sung line: the typing bubble waits in its lead-in.
        let songStart = !lines.isEmpty && !lines[0..<min(first, lines.count)].contains {
            !$0.isInstrumental && $0.credit != true && !$0.words.isEmpty
        }
        let userScale = CGFloat(min(1.5, max(0.7, settings.lyricScale)))
        let caller = MessageCard.Caller(cover: nowPlaying.currentTrackArtwork, artist: nowPlaying.current?.artist ?? "Unknown")
        return TextThreadView(messages: messages, time: time, stageSize: CGSize(width: maxWidth, height: maxHeight),
                              baseSize: baseSize * userScale, mood: mood, typing: settings.showInterludes,
                              songStart: songStart, footInset: scene.cardInset, reactions: reactions,
                              cards: cards, caller: caller)
            .environment(\.lyricActionStrength, settings.actionWordStrength.amount)
    }

    /// Outgoing ink finishes its exit after a line boundary: every word of
    /// the previous line (and, after a very short line, the one before) is
    /// drawn until its staggered exit completes. Rolling styles retain one
    /// word stage instead of drawing two overlapping timelines.
    @ViewBuilder
    private func currentLine(_ scene: SceneLines, time: TimeInterval, live: Bool, energy: Double,
                             lyricOpacity: Double) -> some View {
        let lines = scene.lines
        let activeIndex = active(scene, at: time, live: live)
        let index = activeIndex ?? 0
        let stageSize = CGSize(width: maxWidth, height: maxHeight)
        if composition(at: index) == .road, RoadMarkings.chosen != .none {
            // Road's road streams on under every line, not per line.
            roadLayer(lines, index: index, time: time, stageSize: stageSize)
                .opacity(lyricOpacity)
        }
        let ground = posterGround(scene, index: index, time: time, live: live)
        if live { let _ = cache.stand(on: ground?.top.ground, ground?.top.style ?? composition(at: index)) }
        let base = posterBase(scene, index: index, time: time)
        if live { let _ = cache.lie(on: base) }
        if let base { PosterBaseLayer(base: base) }
        if let under = ground?.under { PosterGroundLayer(composition: under.style, ground: under.ground) }
        if let top = ground?.top { PosterGroundLayer(composition: top.style, ground: top.ground) }
        LyricLineStack(stageSize: stageSize, gap: baseSize * 0.3) {
            // Three back: after two very short lines the one before them
            // can still be leaving, and was cut off.
            earlierLine(index - 3, current: index, scene: scene, time: time, stageSize: stageSize, energy: energy,
                        live: live, lyricOpacity: lyricOpacity)
            earlierLine(index - 2, current: index, scene: scene, time: time, stageSize: stageSize, energy: energy,
                        live: live, lyricOpacity: lyricOpacity)
            earlierLine(index - 1, current: index, scene: scene, time: time, stageSize: stageSize, energy: energy,
                        live: live, lyricOpacity: lyricOpacity)
            let next = live && activeIndex != nil ? nextLinePreview(after: index, in: scene, time: time) : nil
            let since = previewAllowed(after: index, in: scene)
            renderLyricLine(index: index, scene: scene, time: time, stageSize: stageSize, energy: energy, live: live,
                yield: next.map { rollsOn(after: index, in: lines) ? 0 : previewLevel(of: lines[$0], time: time, since: since, tempo: scene.tempo) } ?? 0,
                early: activeIndex == nil && comesOnEarly(index, scene: scene, time: time))
                .opacity(lyricOpacity)
            if let next {
                renderLyricLine(index: next, scene: scene, time: time, stageSize: stageSize, energy: energy,
                    live: live, previewing: true, previewSince: since)
            } else if let next = coming(after: activeIndex, in: scene, time: time) {
                // Unseen: a break asks it where its first word will be.
                renderLyricLine(index: next, scene: scene, time: lines[next].start, stageSize: stageSize, energy: 0, live: live, early: true, waits: true)
                    .opacity(0)
            } else if activeIndex != nil, comesOnEarly(index + 1, scene: scene, time: time) {
                renderLyricLine(index: index + 1, scene: scene, time: time, stageSize: stageSize, energy: energy, live: live, early: true)
                    .opacity(lyricOpacity)
            }
        }
        .overlayPreferenceValue(EdgeTranslations.self) { items in
            EdgeTranslationsView(items: items, stageSize: stageSize, mood: mood, baseSize: baseSize,
                                 footInset: scene.footInset)
        }
        // What is under it rests, once none of it is seen.
        .preference(key: GroundCoversWallpaper.self, value: live && (base != nil || ground.map { $0.under != nil || $0.top.ground.here >= 1 && !$0.top.ground.leaving } == true))
    }

    /// Whether line `row`, not begun yet, is already coming on: the stage
    /// is handed over to it a moment ahead of its first word (`StageCarry.comesOn`).
    private func comesOnEarly(_ row: Int, scene: SceneLines, time: Double) -> Bool {
        let lines = scene.lines
        guard lines.indices.contains(row), time < lines[row].start, lines[row].start - time < 1 else { return false }
        let style = composition(at: row)
        // (In a mix, a line in another layout than the one before is on its way in as that goes.)
        if let seam = seam(row), !reduceMotion, !(afterRest(row, in: scene) != nil), time >= (LyricPhraseRuns.firstOnset(of: lines[row]) ?? lines[row].start) - seam.arrives(goesSoon(before: row, in: lines)) { return true }
        // (After a break its layout drew, it is there from the moment that gives the stage up.)
        if awaited(row, in: scene) != nil, let gives = afterRest(row, in: scene), time >= gives { return true }
        guard style == .hinge || style == .carousel || style.isPoster,
              let on = StageCarry.comesOn(stageCarry(row, lines: lines, fingerprint: scene.fingerprint), composition: style) else { return false }
        return time >= on
    }

    /// Road's road (`RoadLayer`): its surges come from the words sung around
    /// `time`, its crests from each word-timed line's first onset.
    private func roadLayer(_ lines: [LyricsFetcher.Line], index: Int, time: Double, stageSize: CGSize) -> some View {
        let rows = lines.indices.filter { $0 <= index + 1 && lines[$0].wordTimed }
        let onsets = rows.flatMap { lines[$0].words.map(\.start) }
        let crests = rows.dropFirst().compactMap { LyricPhraseRuns.firstOnset(of: lines[$0]).map { $0 - StageMotion.lead } }
        return RoadLayer(time: time, stageSize: stageSize, energy: mood.energy, onsets: onsets, crests: crests,
                         markings: RoadMarkings.chosen, reduceMotion: reduceMotion)
    }

    /// An earlier line still being sung or finishing its exit. A held one
    /// (`heldShift`) moves aside above the lines in the middle of the stage
    /// (`LyricLineStack`); with Reduce Motion it does not travel there but
    /// fades out where it was as it fades in where it goes.
    @ViewBuilder
    private func earlierLine(_ row: Int, current: Int, scene: SceneLines, time: TimeInterval, stageSize: CGSize,
                             energy: Double, live: Bool, lyricOpacity: Double) -> some View {
        if leaving(row, current: current, in: scene, time: time) {
            let shift = heldShift(row, in: scene.lines, time: time)
            let crossFades = reduceMotion && (shift ?? 0) > 0 && (shift ?? 0) < 1
            let travel = shift.map { reduceMotion ? ($0 >= 1 ? 1 : 0) : $0 }
            let yield = carriedYield(row, scene: scene, time: time, live: live)
            renderLyricLine(index: row, scene: scene, time: time, stageSize: stageSize,
                energy: energy, live: live, outgoing: true, yield: yield)
                .modifier(HeldLineShift(travel: travel))
                .opacity(lyricOpacity * (crossFades ? 1 - (shift ?? 0) : 1))
            if crossFades, let shift {
                renderLyricLine(index: row, scene: scene, time: time, stageSize: stageSize,
                    energy: energy, live: live, outgoing: true, yield: yield)
                    .modifier(HeldLineShift(travel: 1))
                    .opacity(lyricOpacity * shift)
            }
        }
    }

    /// The dimming a line-timed line had reached when the next line's
    /// preview handed over to that line, kept while it leaves: dropped at
    /// the onset, the leaving line brightened from about a quarter to half
    /// strength just as the new line appeared.
    private func carriedYield(_ row: Int, scene: SceneLines, time: Double, live: Bool) -> Double {
        let lines = scene.lines
        guard live, lines.indices.contains(row + 1), !lines[row].wordTimed, !rollsOn(after: row, in: lines) else { return 0 }
        let handover = lines[row + 1].start.nextDown
        guard time > handover,
              nextLinePreview(after: row, in: scene, time: handover) == row + 1 else { return 0 }
        return previewLevel(of: lines[row + 1], time: handover, since: previewAllowed(after: row, in: scene), tempo: scene.tempo)
    }

    /// 0...1: how far the next line's preview has ramped in.
    private func previewLevel(of line: LyricsFetcher.Line, time: Double, since: Double, tempo: Double) -> Double {
        guard let onset = LyricPhraseTiming.firstWordOnset(of: line) else { return 0 }
        return vc_word_visibility(time, onset, onset + 1, 1, 1, settings.nextWordPreviewLead * tempo) / 0.25
            * Easing.smoothstep((time - since) / WordPresentation.previewRamp(start: onset, eligibleSince: since))
    }

    /// Whether an earlier line is still being sung or finishing its exit.
    private func leaving(_ line: Int, current: Int, in scene: SceneLines, time: Double) -> Bool {
        let lines = scene.lines
        return Self.isLeaving(line, current: current, lines: lines, time: time,
                              span: { LyricPhraseTiming.exitSpan(for: composition(at: $0)) },
                              heldUntil: { heldUntil($0, lines: lines, fingerprint: scene.fingerprint) }) {
            lines[$0].wordTimed && composition(at: $0).arrivalOnly
        }
    }

    /// What line `row`'s stage carries across from and into its neighbours
    /// in its run (`StageCarry`); nil under Reduce Motion, which fades every
    /// line in and out on its own.
    private func stageCarry(_ row: Int, lines: [LyricsFetcher.Line], fingerprint: Int) -> StageCarry? {
        guard !reduceMotion else { return nil }
        let runs = cache.phraseRuns(for: lines, fingerprint: fingerprint)
        let style = composition(at: row)
        // (Where a whip goes between two lines, neither is handed on to the other.)
        return StageCarry.make(row, runs: runs, lines: lines) { composition(at: $0) == style && whip(max(row, $0)) == nil }
    }

    /// The words before (`by` -1) or after line `row` in its run that turn
    /// Carousel's drum while that line is drawn, in the order they are sung.
    private func carouselWords(from row: Int, by step: Int, scene: SceneLines, live: Bool) -> [CarouselWord] {
        let lines = scene.lines
        var result: [CarouselWord] = [], at = row
        // A line is drawn from a second ahead of its first word to
        // `carouselTrail` after the next one's, and a throw settles in under one.
        guard let edge = step > 0 ? LyricPhraseRuns.firstOnset(of: lines[row + 1]) : LyricPhraseRuns.firstOnset(of: lines[row]) else { return [] }
        while let carry = stageCarry(at, lines: lines, fingerprint: scene.fingerprint), (step > 0 ? carry.outgoing : carry.incoming) != nil {
            at += step
            let words = readingDisplay == .replace ? scene.romanized[at] ?? lines[at].words : lines[at].words
            let runs = CarouselWord.make(StageRun.make(words, glue: glue(at, words: words, scene: scene, live: live)), seed: at)
            if step > 0 {
                result += runs.filter { $0.start < edge + StageMotion.carouselTrail + 1 }
                guard let last = runs.last, last.start < edge + StageMotion.carouselTrail + 1 else { break }
            } else {
                result = runs + result
                guard let first = runs.first, first.start > edge - 3 else { break }
            }
        }
        return result
    }

    /// Line `row` as the layouts of moving type see it (`PosterLine`), for
    /// its neighbours in the run, which move by it.
    private func posterLine(_ row: Int, scene: SceneLines, live: Bool) -> PosterLine? {
        guard scene.lines.indices.contains(row) else { return nil }
        let words = readingDisplay == .replace ? scene.romanized[row] ?? scene.lines[row].words : scene.lines[row].words
        let sets = composition(at: row).posterSets, reads = sets.contains(.readings) && readingDisplay == .below
        return cache.posterLine(row, fingerprint: scene.fingerprint, words: words, lifts: style.backingVocals, sets: sets.rawValue, seed: stageSeed(row) &* 2 &+ (loud(row, in: scene) ? 1 : 0), place: songPlace(row), readings: reads ? scene.romanized[row] : nil) {
            makePosterLine(row, words: words, scene: scene, live: live)
        }
    }
    private func makePosterLine(_ row: Int, words: [LyricsFetcher.Word], scene: SceneLines, live: Bool) -> PosterLine? {
        let glue = glue(row, words: words, scene: scene, live: live)
        // What is lifted out as backing vocals is not on the block.
        let split = LyricLineView.liftsBacking(wordTimed: scene.lines[row].wordTimed, firstRunOnly: nil, allowed: true, settingOn: style.backingVocals)
            ? BackingVocals.split(words, glue: glue) : nil
        let own = split.flatMap { $0.backing.isEmpty ? nil : $0 }
        let runs = StageRun.make(own?.main ?? words, glue: own?.mainGlue ?? glue)
        // (The very line its own view makes, or its neighbours would plan another.)
        let sets = composition(at: row).posterSets
        let reading = sets.contains(.readings) && readingDisplay == .below ? readingLine(row, readings: scene.romanized[row], line: scene.lines[row], scene: scene, live: live) : []
        return runs.isEmpty ? nil : PosterLine(runs: runs, seed: stageSeed(row), loud: loud(row, in: scene),
                                               reading: reading, answers: sets.contains(.answers) ? own?.backing ?? [] : [], place: songPlace(row), tempo: scene.tempo)
    }

    /// A break in the singing that a layout draws itself (`PosterLayout.rest`).
    /// `next`: the line that follows, in whatever layout; `after`: the same where it is in this one.
    private struct Around { var takes: Double, gives: Double, before: Int?, after: Int?, next: Int?, wall = false; var line: Int { before ?? after ?? 0 } }

    /// The next line with words from `row` on, `step` by `step`.
    private func sungLine(_ row: Int, _ step: Int, in lines: [LyricsFetcher.Line]) -> Int? {
        var row = row
        while lines.indices.contains(row) {
            if !lines[row].isInstrumental, lines[row].credit != true, !lines[row].words.isEmpty { return row }
            row += step
        }
        return nil
    }

    /// The break after line `row`, where its layout goes on through it: nil where it does not, or where there is no break.
    /// It is three small dots (`BreakFades`), and hands nothing on: the next line's first word is there by itself a moment ahead of the
    /// voice (`PosterWaits`). Before the first line there is none: the song has its title card then.
    /// (The owner, 27 Dec 2026: "I dont like any of the instrumental bits cause they take up too much of the screen, whether it
    /// be the layout unbique ones or the mix unique ones".)
    private func restAfter(_ row: Int?, in scene: SceneLines) -> Around? {
        let lines = scene.lines
        guard let row, settings.showInterludes, !extras.karaoke, composition(at: row).posterSets.contains(.rests), stageCarry(row, lines: lines, fingerprint: scene.fingerprint)?.outgoing == nil else { return nil }
        // (Between two layouts of a mix with hardly a pause, a seam does it.)
        if mix != nil, goesBySeam(row, lines: lines) != nil { return nil }
        let leaving = leaves(row, in: scene), takes = heldUntil(row, lines: lines, fingerprint: scene.fingerprint) == nil ? min(leaving, Self.stageHeldUntil(lines[row])) : leaving
        let next = sungLine(row + 1, 1, in: lines), gives = next.map { (LyricPhraseRuns.firstOnset(of: lines[$0]) ?? lines[$0].start) - (composition(at: $0) == .dynamic ? DynamicLayout.ahead : composition(at: $0).isPoster ? PosterWaits.ahead : 0.45) } ?? .infinity
        guard gives - takes >= 1.1 else { return nil }
        return Around(takes: takes, gives: gives, before: row, after: nil, next: next)
    }

    /// Whether line `row` follows a break: when that has given the stage up.
    private func afterRest(_ row: Int, in scene: SceneLines) -> Double? {
        // (Out of the three dots into another layout of a mix: its first word comes up as they go, well ahead of the voice. By the
        // seam alone it was there all at once, a fifth of a second before it was sung.)
        if mix != nil, let last = sungLine(row - 1, -1, in: scene.lines), scene.lines[last].isRest, comesBySeam(row) { return scene.lines[last].end }
        return restAfter(sungLine(row - 1, -1, in: scene.lines), in: scene).flatMap { $0.next == row ? $0.gives : nil }
    }

    /// The same at `time`: the break the stage is in or on its way into, or
    /// before the first line.
    private func restAround(_ scene: SceneLines, time: Double, live: Bool) -> Around? {
        let lines = scene.lines
        let active = active(scene, at: time, live: live)
        guard let around = restAfter(active.flatMap { sungLine($0, -1, in: lines) }, in: scene), time < around.gives + 0.12 else { return nil }
        return around
    }

    /// When the break before line `row` gives the line up, if it brings the line's first word on itself (`WordsBrought`).
    private func brought(_ row: Int, in scene: SceneLines) -> Double? {
        let lines = scene.lines
        guard !reduceMotion, lines.indices.contains(row), lines[row].wordTimed, composition(at: row).wordSets.contains(.rests),
              let around = restAfter(row > 0 ? sungLine(row - 1, -1, in: lines) : nil, in: scene), around.after == row else { return nil }
        return around.gives
    }

    /// The line that follows the break the stage is in, where its words are to say where they will be.
    private func coming(after active: Int?, in scene: SceneLines, time: Double) -> Int? {
        guard let around = restAfter(active.flatMap { sungLine($0, -1, in: scene.lines) }, in: scene), time >= around.takes, time < around.gives,
              let after = around.after, brought(after, in: scene) != nil else { return nil }
        return after
    }

    /// Dynamic's page in a short pause.
    private func staysUp(_ around: Around) -> Bool { composition(at: around.line) == .dynamic && around.gives - around.takes < DynamicLayout.staysUp }

    /// One frame of it, once it has the stage.
    private func posterRest(_ around: Around, scene: SceneLines, time: Double, live: Bool) -> PosterRest? {
        guard time >= around.takes, time < around.gives else { cache.rest = nil; return nil }
        let rest = restFrame(around, scene: scene, time: time, live: live)
        cache.rest = rest
        return rest
    }
    /// The same without the music, at whatever time.
    private func restFrame(_ around: Around, scene: SceneLines, time: Double, live: Bool) -> PosterRest {
        let grounded = paintsGround(around.line) && composition(at: around.line).restsOnGround && groundPlace == .layer
        let room = posterRoom(around.line, in: scene)
        // (The line stands as it stood, and only fades: `BreakFades`.)
        let stays = staysUp(around)
        var rest = PosterRest(time: stays ? time : around.takes, takes: around.takes, gives: .infinity,
                              before: around.before.flatMap { posterLine($0, scene: scene, live: live) }, after: around.after.flatMap { posterLine($0, scene: scene, live: live) },
                              room: room, reduceMotion: reduceMotion, paints: grounded ? posterPaints(cache.lastInk) : nil)
        if !grounded, groundPlace == .layer, let before = around.before, composition(at: before).welds, paintsGround(before) { rest.sungIn = posterPaints(cache.lastInk) }
        if groundPlace == .layer, Weld.based(composition(at: around.line)) { rest.base = posterPaints(cache.lastInk) }
        rest.stays = stays
        rest.unit = max(16, baseSize * 0.8 * CGFloat(min(1.5, max(0.7, settings.lyricScale))))
        if composition(at: around.line) == .typeset {
            rest.song = songAround(around, scene: scene, live: live)
            rest.next = around.next.flatMap { posterLine($0, scene: scene, live: live) }
        }
        return rest
    }

    /// Sets the next line ahead of time. It was set in the very frame that first showed it. (The owner, 27 Dec 2026:
    /// "transitioning into the instrumentals and out of the instrumentals can be choppy sometimes".)
    private func setAhead(_ scene: SceneLines, time: Double) {
        let lines = scene.lines, active = active(scene, at: time, live: true)
        if let next = sungLine(active.map { $0 + 1 } ?? 0, 1, in: lines), lines[next].start - time < 3, let layout = composition(at: next).posterLayout, let line = posterLine(next, scene: scene, live: true) {
            _ = PosterPlans.ready(layout, line, in: posterRoom(next, in: scene))
        }
    }

    /// The song's other lines, each once however often it is sung, for a break that shows them: what has been sung, the
    /// latest first, then what is to come.
    private func songAround(_ around: Around, scene: SceneLines, live: Bool) -> [PosterLine] {
        let lines = scene.lines
        return cache.around(around.before ?? -1, around.next ?? -1, fingerprint: scene.fingerprint, mix: mix?.mix ?? "", reads: readingDisplay == .replace && !scene.romanized.isEmpty) {
            func key(_ row: Int) -> String { lines[row].words.map { TypesetLayout.key($0.text) }.joined(separator: " ") }
            var known = Set([around.before, around.next].compactMap { $0.map(key) }), found: [PosterLine] = []
            let from = around.before ?? -1, order = Array(stride(from: from - 1, through: 0, by: -1)) + Array(max(0, from + 1)..<max(lines.count, from + 1))
            for row in order where sungLine(row, lines.count, in: lines) == row && row != around.next && found.count < 30 {
                guard known.insert(key(row)).inserted, let line = posterLine(row, scene: scene, live: live) else { continue }
                found.append(line)
            }
            return found
        }
    }

    // Hinge, Torque, Road and Carousel draw theirs as views (`StageRestView`, BoldRest.swift).

    private func stageSets(_ row: Int) -> PosterSets { composition(at: row).stageSets }

    private func stageOrPosterRest(_ rest: PosterRest, _ around: Around, scene: SceneLines, live: Bool) -> AnyView {
        let style = composition(at: around.line)
        guard !style.stageSets.isEmpty else { return style.posterRest(rest) }
        let before = around.before.flatMap { stageLine($0, at: rest.takes - 0.001, scene: scene, live: live) }, after = around.after.flatMap { stageLine($0, at: rest.gives, scene: scene, live: live) }
        return AnyView(StageRestView(at: StageRest(rest: rest, before: before?.view, after: after?.view, marks: (before?.marks ?? .none, after?.marks ?? .none),
                                                   part: around.before.flatMap { scene.lines[$0].part }, energy: mood.energy), composition: style))
    }

    /// Line `row` as its own view has it (`renderLyricLine`), standing at `time`.
    private func stageLine(_ row: Int, at time: Double, scene: SceneLines, live: Bool) -> (view: StageLyricView, marks: WordAccentPlan)? {
        guard scene.lines.indices.contains(row) else { return nil }
        let line = scene.lines[row], style = composition(at: row), words = readingDisplay == .replace ? scene.romanized[row] ?? line.words : line.words
        let glue = glue(row, words: words, scene: scene, live: live, parting: GlueParting(style))
        let split = LyricLineView.liftsBacking(wordTimed: line.wordTimed, firstRunOnly: nil, allowed: true, settingOn: self.style.backingVocals) ? BackingVocals.split(words, glue: glue) : nil
        let own = split.flatMap { $0.backing.isEmpty || $0.main.isEmpty ? nil : $0 }
        let marks = line.wordTimed ? wordAccents(row, words: words, glue: self.glue(row, words: words, scene: scene, live: live, parting: GlueParting(marking: style)), rolling: nil, scene: scene) : .none
        var carry = stageCarry(row, lines: scene.lines, fingerprint: scene.fingerprint)
        if style == .carousel, carry?.incoming != nil { carry?.incoming?.words = carouselWords(from: row, by: -1, scene: scene, live: live) }
        let view = StageLyricView(words: own?.main ?? words, glue: own?.mainGlue ?? glue, time: time, stageSize: CGSize(width: maxWidth, height: maxHeight),
                                  baseSize: baseSize * 0.8 * CGFloat(min(1.5, max(0.7, settings.lyricScale))), mood: mood, composition: style, seed: stageSeed(row), carry: carry,
                                  reading: readingDisplay == .below ? readingLine(row, readings: scene.romanized[row], line: line, scene: scene, live: live) : [],
                                  answers: own?.backing ?? [], settings: settings)
        return (view, marks)
    }

    /// Whether line `row` takes the stage from a break that one of these four
    /// drew: that has brought it to its place, so it does not also fade or rise in.
    private func takesFromRest(_ row: Int, in scene: SceneLines) -> Bool {
        !stageSets(row).isEmpty && restAfter(sungLine(row - 1, -1, in: scene.lines), in: scene)?.after == row
    }

    /// How strongly line `row` is there before it is sung (`PosterWaits`): on the wall it comes off, or on its way in by a seam.
    private func awaited(_ row: Int, in scene: SceneLines) -> Double? {
        guard composition(at: row).isPoster else { return nil }
        guard !reduceMotion else { return nil }
        return afterRest(row, in: scene) != nil ? PosterWaits.faint : comesBySeam(row) ? 1 : nil
    }

    /// When a carrying stage line is held until (`StageCarry.heldUntil`).
    private func heldUntil(_ row: Int, lines: [LyricsFetcher.Line], fingerprint: Int) -> Double? {
        StageCarry.heldUntil(stageCarry(row, lines: lines, fingerprint: fingerprint), composition: composition(at: row))
    }

    /// `leaving`, given which lines roll (`rolls`) and how long each takes
    /// to leave (`span`).
    static func isLeaving(_ line: Int, current: Int, lines: [LyricsFetcher.Line], time: Double,
                          span: (Int) -> Double = { _ in LyricPhraseTiming.exitSpan },
                          heldUntil: (Int) -> Double? = { _ in nil },
                          rolls: (Int) -> Bool) -> Bool {
        guard line >= 0, line < current, lines.indices.contains(current) else { return false }
        // An earlier renderer cannot reappear after a short intervening line.
        guard !changesTiming(lines[line], lines[current]),
              !(line..<current).contains(where: { changesTiming(lines[$0], lines[$0 + 1]) }) else { return false }
        let handOver = Self.handOver(after: line, in: lines, rolls: rolls)
        guard LyricPhraseTiming.stillLeaving(lines[line], nextStart: handOver, time: time, span: span(line),
                                             heldUntil: heldUntil(line)) else {
            return false
        }
        // A rolling line followed by another rolling line has no exit of its
        // own: its words carry on in that line's stage and fade with it.
        if rolls(line) && rolls(line + 1) { return false }
        return !(rolls(current) && rolls(line))
    }

    private static func changesTiming(_ from: LyricsFetcher.Line, _ to: LyricsFetcher.Line) -> Bool {
        !from.isInstrumental && !to.isInstrumental && from.wordTimed != to.wordTimed
    }

    /// Ease the whole outgoing stage away before its replacement's onset.
    /// Both styles can then enter at their own timestamps without sharing the centre.
    static func timingHandoffPresence(after row: Int, in lines: [LyricsFetcher.Line], time: Double) -> Double {
        guard lines.indices.contains(row + 1), changesTiming(lines[row], lines[row + 1]) else { return 1 }
        let duration = 0.18
        return 1 - Easing.smoothstep((time - (lines[row + 1].start - duration)) / duration)
    }

    /// A rolling stage's presence. It carries on at full strength into the
    /// next rolling line; otherwise -- and always once it is an outgoing
    /// line -- it fades on its own exit, so the value is the same before and
    /// after the hand-over and an older stage can never reappear.
    static func rollingPresence(nextRolls: Bool, outgoing: Bool, exit: Double) -> Double {
        nextRolls && !outgoing ? 1 : 1 - exit
    }

    /// When line `row` hands the stage on (`LyricPhraseTiming.handOver`).
    /// A rolling stage carries its words on into the next line by itself,
    /// so it hands over as the next line starts, as before.
    private func handOver(after row: Int, in lines: [LyricsFetcher.Line]) -> Double {
        Self.handOver(after: row, in: lines) { lines[$0].wordTimed && composition(at: $0).arrivalOnly }
    }

    /// `handOver`, given which lines roll (`rolls`).
    static func handOver(after row: Int, in lines: [LyricsFetcher.Line], rolls: (Int) -> Bool) -> Double {
        if lines.indices.contains(row + 1), rolls(row) { return lines[row + 1].start }
        return LyricPhraseTiming.handOver(after: row, in: lines)
    }

    /// 0...1: how far a held line -- a duet part or ad-lib still being sung
    /// after the next line started -- has moved aside for that line, from
    /// that line's start; nil for a line that is not held. Stage-filling
    /// layouts set every line in the middle of the stage, so the held line
    /// shrinks and rises above the lines there rather than sit on top of
    /// them -- for as long as it is drawn, however many lines start under
    /// it. Rolling stages already stack their words.
    private func heldShift(_ row: Int, in lines: [LyricsFetcher.Line], time: Double) -> Double? {
        guard LyricPhraseTiming.isHeld(row, in: lines), !composition(at: row).arrivalOnly, !composition(at: row).fillsStage else { return nil }
        return vc_settle(time - lines[row + 1].start, 0.45)
    }

    /// When line `row` starts to leave as drawn (`renderedExitStart(_:in:handOver:rolls:fillsStage:)`).
    private func renderedExitStart(_ row: Int, in lines: [LyricsFetcher.Line], fingerprint: Int) -> Double {
        let style = composition(at: row)
        return Self.renderedExitStart(row, in: lines, handOver: handOver(after: row, in: lines),
                                      rolls: lines[row].wordTimed && style.arrivalOnly, fillsStage: style.fillsStage,
                                      heldUntil: heldUntil(row, lines: lines, fingerprint: fingerprint))
    }

    /// The exit the renderer actually draws: word-timed lines that do not
    /// roll, and line-timed lines in stage layouts, leave a moment after
    /// their last word (`stageExitStart`); everything else at the phrase's
    /// own exit.
    static func renderedExitStart(_ row: Int, in lines: [LyricsFetcher.Line], handOver: Double, rolls: Bool,
                                  fillsStage: Bool, heldUntil: Double? = nil) -> Double {
        let line = lines[row]
        let phrase = min(LyricPhraseTiming.exitStart(of: line, nextStart: handOver, heldUntil: heldUntil),
                         stageClearance(row, in: lines, fillsStage: fillsStage, heldUntil: heldUntil) ?? .infinity)
        guard !rolls, line.wordTimed || fillsStage else { return phrase }
        return heldUntil == nil ? min(phrase, stageHeldUntil(line)) : phrase
    }

    /// The latest a stage-filling line (Hinge, Torque, Road, Carousel)
    /// starts to leave when the next line starts: as an ordinary line
    /// does, a quarter second before it. Such a line fills the stage,
    /// so it has nowhere to move aside to (`heldShift`): kept on while a
    /// held note or an ad-lib rang on into the next line (up to
    /// `LyricPhraseTiming.longestHold`), it sat whole under the next line
    /// as that line built up on the same stage, the two lines' words on
    /// top of each other. A line that hands its stage straight on to the
    /// next (`StageCarry`, `heldUntil`) leaves by that hand-over instead.
    /// Nil when nothing caps the exit.
    static func stageClearance(_ row: Int, in lines: [LyricsFetcher.Line], fillsStage: Bool,
                               heldUntil: Double?) -> Double? {
        guard fillsStage, heldUntil == nil, lines.indices.contains(row), lines.indices.contains(row + 1),
              !lines[row + 1].isInstrumental else { return nil }
        // Never before the line has had a moment of its own.
        return max(lines[row + 1].start - 0.25, lines[row].start + 0.5)
    }

    /// A layout remembered for this song or artist wins; "automatic" there
    /// means Custom Mix even if a fixed layout is set globally.
    private func composition(at index: Int) -> LyricComposition {
        if let mix { return mix.layout(at: index) }
        if let sceneLayout { return sceneLayout }
        if let known = cache.compositions[index] { return known }
        let found = LyricComposition.selected(settings: settings,
            remembered: memory.remembered(for: nowPlaying.current)?.style.composition, mood: mood, seed: index,
            track: nowPlaying.current.map { "\($0.artist)|\($0.title)" })
        cache.compositions[index] = found
        return found
    }

    /// What a line's small choices are drawn from: its place in the song and, in a mix, the song itself, or Pages would
    /// turn the same pages in the same order in every one of them.
    private func stageSeed(_ row: Int) -> Int {
        let rows = sceneRows ?? cache.woven.rows, own = rows.indices.contains(row) ? rows[row] : row
        return mix.map { own + $0.turn } ?? own
    }

    /// The mix this scene is dealt out by: the one it took along, or the song playing's.
    private var mix: LyricMixPlan? { sceneMix ?? (sceneLayout == nil ? cache.playing : nil) }

    /// Whether line `row` is set as a chorus: one the song sings again or, in a mix, one of the part that comes back.
    private func loud(_ row: Int, in scene: SceneLines) -> Bool {
        if scene.lines.indices.contains(row), scene.lines[row].isRest { return false }
        if let mix, mix.parts.indices.contains(row) { return mix.parts[row] == .chorus }
        return cache.repeats(scene.lines, fingerprint: scene.fingerprint).contains(row)
    }

    /// Where in the song line `row` is, for a layout that is a whole mix (`LyricComposition.welded`).
    private func songPlace(_ row: Int) -> PosterPlace? {
        guard let mix, mix.places.indices.contains(row), composition(at: row).welds else { return nil }
        return mix.places[row]
    }

    /// Whether line `row` is on a ground of its layout's own: Pour always is, and in a mix that paints
    /// the others that can.
    private func paintsGround(_ row: Int) -> Bool {
        let style = composition(at: row)
        if style.welds { return Weld.paints(style, songPlace(row)) }
        return style.paintsGround || (mix?.paints == true && style.canPaint)
    }

    /// The lines about `row` that a mix gives the same layout; nil without one.
    private func stretch(_ row: Int, lines: [LyricsFetcher.Line]) -> ClosedRange<Int>? {
        guard let mix, lines.indices.contains(row) else { return nil }
        var low = row, high = row
        while low > 0, mix.seams[low] == nil { low -= 1 }
        while high + 1 < lines.count, mix.seams[high + 1] == nil { high += 1 }
        return low...high
    }

    /// Whether line `row` comes on by a seam, and when it has gone by the next one, where it goes by one.
    private func comesBySeam(_ row: Int) -> Bool { !reduceMotion && seam(row).map { $0 != .cut } == true }
    /// How the stage goes to line `row`: by the mix's seam, or by a whip where a song in one bold layout goes on to another part.
    private func seam(_ row: Int) -> MixSeam? { mix.map { $0.seams[row] } ?? whip(row) }
    private func whip(_ row: Int) -> MixSeam? {
        guard mix == nil, sceneLayout == nil, row > 0, !reduceMotion, cache.whips.contains(row), composition(at: row).whips, composition(at: row - 1).whips else { return nil }
        return .whip
    }
    private func goesBySeam(_ row: Int, lines: [LyricsFetcher.Line]) -> Double? {
        guard !reduceMotion, let next = sungLine(row + 1, 1, in: lines), let seam = seam(next), seam != .cut else { return nil }
        let onset = LyricPhraseRuns.firstOnset(of: lines[next]) ?? lines[next].start
        // (After a break it has long gone by itself.)
        let ended = SongParts.ended(lines[row])
        guard onset - ended < 2.5 else { return nil }
        // (Sooner if it has been sung by then: over before the voice is back.)
        return max(seam.sets(onset, sung: ended), min(LyricPhraseRuns.lastOnset(of: lines[row]) + 0.16, onset - 0.12)) + seam.span
    }
    /// Whether what line `row` comes after has gone by then as soon as it can, or has long gone by itself: `row` has time to come to rest.
    private func goesSoon(before row: Int, in lines: [LyricsFetcher.Line]) -> Bool {
        guard let last = sungLine(row - 1, -1, in: lines), let gone = goesBySeam(last, lines: lines) else { return true }
        return gone <= (LyricPhraseRuns.firstOnset(of: lines[row]) ?? lines[row].start) - MixSeam.sooner + 0.03
    }

    /// Where line `row` is in the seams of a mix, on its way on or off the stage.
    private func seamPose(_ row: Int, scene: SceneLines, time: Double) -> MixSeamPose {
        let lines = scene.lines
        guard !reduceMotion, mix?.seams.isEmpty == false || !cache.whips.isEmpty else { return .none }
        func onset(_ row: Int) -> Double { LyricPhraseRuns.firstOnset(of: lines[row]) ?? lines[row].start }
        var pose = MixSeamPose()
        if let seam = seam(row), !(afterRest(row, in: scene) != nil) {
            let on = onset(row) - seam.arrives(goesSoon(before: row, in: lines))
            pose.comes = seam; pose.turned = row % 2 == 1; pose.since = max(0, time - on)
        }
        if let gone = goesBySeam(row, lines: lines), let next = sungLine(row + 1, 1, in: lines), let seam = seam(next), time >= gone - seam.span {
            pose.goes = seam; pose.turned = next % 2 == 1; pose.until = time - gone + seam.span
        }
        return pose
    }

    /// Whether the line after `row` waits under it and comes up as it goes
    /// (`LyricLineStack.Roll`): Scattered sets a line as a block of its own.
    /// The rest have the whole stage, with no under.
    private func rollsOn(after row: Int, in lines: [LyricsFetcher.Line]) -> Bool {
        return !reduceMotion && lines.indices.contains(row + 1) && composition(at: row) == .scattered && composition(at: row + 1) == .scattered
    }

    /// When line `row` starts to leave.
    private func leaves(_ row: Int, in scene: SceneLines) -> Double {
        let lines = scene.lines, style = composition(at: row), held = heldUntil(row, lines: lines, fingerprint: scene.fingerprint)
        let own = LyricPhraseTiming.exitStart(of: lines[row], nextStart: handOver(after: row, in: lines), heldUntil: held)
        return min(own, Self.stageClearance(row, in: lines, fillsStage: style.fillsStage, heldUntil: held) ?? .infinity)
    }

    /// How line `row` comes up from under the one before it.
    private func roll(_ row: Int, in scene: SceneLines, time: Double, live: Bool, peek: CGFloat) -> LyricLineStack.Roll? {
        let lines = scene.lines
        // (Long after it has, nothing is left above it to have moved.)
        guard live, row > 0, lines.indices.contains(row), time < lines[row].start + 3, rollsOn(after: row - 1, in: lines),
              nextLinePreview(after: row - 1, in: scene, time: lines[row].start.nextDown) == row else { return nil }
        let onset = LyricPhraseTiming.firstWordOnset(of: lines[row]) ?? lines[row].start
        return .init(time: time, leaves: leaves(row - 1, in: scene), appears: max(previewAllowed(after: row - 1, in: scene), onset - settings.nextWordPreviewLead * scene.tempo),
                     onset: min(onset, lines[row].start), peek: peek)
    }

    /// The next line may be previewed once the current line's last word
    /// has begun; its preview ramps in from that moment. Where it would
    /// wait on top of the current line, only once that has gone.
    private func previewAllowed(after index: Int, in scene: SceneLines) -> Double {
        let lines = scene.lines
        guard lines.indices.contains(index) else { return -.infinity }
        let line = lines[index]
        let sung = line.wordTimed ? line.words.last { LyricRuns.isVisible($0.text) }?.start ?? line.start : line.start
        return rollsOn(after: index, in: lines) ? sung : max(sung, leaves(index, in: scene) + LyricPhraseTiming.exitSpan(for: composition(at: index)) * 0.8)
    }

    private func nextLinePreview(after index: Int, in scene: SceneLines, time: Double) -> Int? {
        let lines = scene.lines
        let next = index + 1
        guard lines.indices.contains(index), lines.indices.contains(next), !lines[next].isInstrumental, !lines[next].isRest,
              !Self.changesTiming(lines[index], lines[next]), time < lines[next].start else { return nil }
        let style = composition(at: next)
        // The break before it brings its first word on.
        if !style.wordSets.isEmpty, brought(next, in: scene) != nil { return nil }
        // A stage layout draws nothing for a line-timed preview, so the
        // line being sung would only dim for nothing.
        guard lines[next].wordTimed || !style.fillsStage else { return nil }
        // A carrying stage brings the next line in itself, by its hand-over:
        // a preview of it would sit where the hand-over then draws it again.
        guard !style.carriesStage || stageCarry(next, lines: lines, fingerprint: scene.fingerprint)?.incoming == nil
        else { return nil }
        guard settings.previewsNextWord(in: style),
              !lines[next].wordTimed || settings.revealsWords(in: style),
              !(lines[index].wordTimed && lines[next].wordTimed && style.arrivalOnly
                && composition(at: index).arrivalOnly) else { return nil }
        // A break that brings the next line in itself ends on its first word.
        guard !takesFromRest(next, in: scene) else { return nil }
        // Nor does one that is there already, its first word in place, off the wall or by a seam (`PosterWaits`).
        guard awaited(next, in: scene) == nil else { return nil }
        // One preview at a time, even if two lines overlap in the source.
        if lines[index].wordTimed, lines[index].words.contains(where: { $0.start > time && LyricRuns.isVisible($0.text) }) {
            return nil
        }
        guard let onset = LyricPhraseTiming.firstWordOnset(of: lines[next]),
              onset > time, onset - time <= settings.nextWordPreviewLead * scene.tempo,
              time >= previewAllowed(after: index, in: scene) else { return nil }
        let line = lines[next]
        let words = readingDisplay == .replace ? scene.romanized[next] ?? line.words : line.words
        if line.wordTimed {
            guard let first = words.first(where: { LyricRuns.isVisible($0.text) }),
                  LyricRuns.isPreviewWord(first.text) else { return nil }
        } else {
            let glue = glue(next, words: words, scene: scene, live: true)
            guard LyricRuns.canPreviewFirstRun(words, glue: glue) else { return nil }
        }
        return next
    }

    /// How far a line timed as one is on the stage: from the hand-over, where
    /// a layout is handed on from line to line, or as it begins.
    static func linePresence(_ pose: LyricPhraseTiming, carriedIn: Bool) -> Double { carriedIn ? 1 - pose.exit : pose.presence }

    /// `yield` (0...1) dims a line-timed line while the next line's first
    /// word previews in its place, so the two never sit at full strength on
    /// top of each other.
    @ViewBuilder
    private func renderLyricLine(index: Int, scene: SceneLines, time: TimeInterval, stageSize: CGSize,
                                 energy: Double, live: Bool, outgoing: Bool = false, previewing: Bool = false,
                                 previewSince: Double = -.infinity, yield: Double = 0, early: Bool = false, waits: Bool = false) -> some View {
        let lines = scene.lines
        if lines.indices.contains(index), !lines[index].words.isEmpty, previewing || early || time >= lines[index].start {
            let line = lines[index]
            let composition = composition(at: index)
            // Inside a run the stage carries on from the line before and into
            // the line after (`StageCarry`); a preview is drawn on its own.
            var carry = previewing ? nil : stageCarry(index, lines: lines, fingerprint: scene.fingerprint)
            if composition == .carousel {
                if carry?.incoming != nil { let _ = carry?.incoming?.words = carouselWords(from: index, by: -1, scene: scene, live: live) }
                if carry?.outgoing != nil { let _ = carry?.outgoing?.words = carouselWords(from: index, by: 1, scene: scene, live: live) }
            }
            if composition.isPoster {
                if carry?.incoming != nil { let _ = carry?.incoming?.line = posterLine(index - 1, scene: scene, live: live) }
                if carry?.outgoing != nil { let _ = carry?.outgoing?.line = posterLine(index + 1, scene: scene, live: live) }
            }
            let held = StageCarry.heldUntil(carry, composition: composition)
            let pose = LyricPhraseTiming(line: line, nextStart: handOver(after: index, in: lines), time: time,
                                         heldUntil: held,
                                         leavesBy: previewing ? nil : Self.stageClearance(index, in: lines,
                                             fillsStage: composition.fillsStage, heldUntil: held),
                                         speed: line.wordTimed ? 1 : settings.entranceSpeed(in: composition))
            // A carrying layout's own hand-over is the line's entrance and
            // exit: the line does not also fade, rise or swell in and out.
            // (So is a seam between two layouts of a mix.)
            let carriedIn = composition.carriesStage && (carry?.incoming != nil || takesFromRest(index, in: scene)) || !previewing && awaited(index, in: scene) != nil
            let seamed = previewing ? nil : goesBySeam(index, lines: lines)
            // After a break its first word comes up where it waits.
            let appears = previewing || awaited(index, in: scene) == nil ? 1 : afterRest(index, in: scene).map { Easing.smoothstep((time - $0) / 0.35) } ?? 1
            let carriedOut = composition.carriesStage && carry?.outgoing != nil || seamed != nil
            // A translation or whole-line reading leaves as the hand-over
            // starts, not once it is over: the next line's fades in there.
            let textExit: Double = StageCarry.handoverStart(carry, composition: composition)
                .map { vc_settle(time - $0, LyricPhraseTiming.exitDuration) } ?? pose.exit
            let rolls = line.wordTimed && composition.arrivalOnly
            // On a ground of its own the line stays where the ground is cut for
            // it: what is written with it has a place of its own at the foot.
            let grounded = paintsGround(index) && groundPlace == .layer
            // So is it with every layout of moving type, which has the whole stage. (A translation stood under the stage and made it
            // smaller, words and all, to six tenths over a title card; and a break, which has none, drew the line at its size.)
            let footed = grounded || composition.isPoster
            // The break before it has its first word there already.
            let brought = previewing ? nil : brought(index, in: scene).map { WordsBrought(onset: $0, waits: waits) }
            let handsOffPreview = line.wordTimed && !outgoing && settings.revealsWords(in: composition)
                && settings.previewsNextWord(in: composition)
            // Word-timed lines leave word by word (see `exitStart` below), so
            // only their entrance is applied to the line as a whole. A
            // rolling stage carries on into the next rolling line; when the
            // next line will not roll, it fades on its own exit -- the same
            // value before and after it becomes the outgoing line, so the
            // hand-over is a fade rather than a drop.
            let nextRolls = index + 1 < lines.count && lines[index + 1].wordTimed
                && self.composition(at: index + 1).arrivalOnly
            let stagePresence: Double = previewing ? 1
                : rolls ? Self.rollingPresence(nextRolls: nextRolls, outgoing: outgoing, exit: pose.exit)
                : line.wordTimed ? (handsOffPreview || carriedIn || brought != nil ? 1 : pose.progress)
                // (Timed as one, it is on the stage from the hand-over too: it
                // stayed away until it began, and the stage was empty between.)
                : Self.linePresence(pose, carriedIn: carriedIn)
            let readings = scene.romanized[index]
            // The romanisation goes once, as a line of its own under the
            // words, lit as they are sung (`SungCaption`). It arrives and
            // leaves with the line as a translation does; a rolling stage
            // has it at its foot. A preview lays it out too, unseen, so the
            // line's first word previews exactly where it will sit.
            let reading = readingDisplay == .below ? readingLine(index, readings: readings, line: line, scene: scene, live: live) : []
            if stagePresence > 0.001 {
                // Rolling stages fill the stage by design, so the size slider
                // scales their words directly; fitting the whole stage capped
                // the slider's top fifth at "already full".
                let userScale = CGFloat(min(1.5, max(0.7, settings.lyricScale)))
                // Laid out in a preview as well (it is unseen until the line
                // starts): the line is centred with it, so leaving it out
                // made the previewed word jump up when the line arrived.
                let translation = style.showsTranslations
                    ? (line.translation ?? scene.machineTranslations[index])?.trimmingCharacters(in: .whitespacesAndNewlines)
                    : nil
                // One translation size in every layout and place.
                let translationSize = baseSize * Self.translationShare * userScale
                let place = style.translationPlacement
                // A translation at the stage's foot keeps clear of a kept
                // title card there (`titleFootInset`): a rolling stage's
                // band rises by it, and a line with its translation under
                // it is fitted above it (`LyricLineStack.footLift`).
                let readingSize = baseSize * ReadingLine.share * userScale
                // Loose words stand on, unseen, in a break that is drawn from where they are (`WordsRestView`).
                let resting = previewing || !composition.wordSets.contains(.rests) ? nil : restAfter(index, in: scene).map { WordsResting(takes: $0.takes, time: time, still: reduceMotion) }
                // As the translations' band, for a song with anything to read.
                // (Loose words set theirs beside them; a line timed as one has a row of its own.)
                let setsReading = composition.posterSets.contains(.readings) && (line.wordTimed || composition.isPoster)
                let readBand = (rolls || footed) && readingDisplay == .below && !scene.romanized.isEmpty && !setsReading ? readingSize * 2.0 : 0
                // So do its words, with nothing written under them: the next
                // word waits below the one being sung, and lay on the title.
                let bandFoot = rolls || footed ? max(place.overWords && !footed ? 0 : scene.footInset, scene.cardInset) : 0
                // A rolling stage keeps a band for translations clear of its
                // words whenever the song has any, so its size never changes
                // from line to line.
                let band = rolls && style.showsTranslations
                    && (cache.hasTranslations(lines, fingerprint: scene.fingerprint) || !scene.machineTranslations.isEmpty)
                    ? translationSize * 2.7 + baseSize * 0.3 : 0
                // What answers the lead on a rolling stage has the foot too.
                let answers = rolls && style.backingVocals && line.wordTimed ? BackingVocals.split(line.words, glue: BackingVocals.parting(self.glue(index, words: line.words, scene: scene, live: live), of: line.words)).backing : []
                let answerBand = rolls && style.backingVocals && !composition.posterSets.contains(.answers) && cache.hasBacking(lines, fingerprint: scene.fingerprint) ? baseSize * userScale * 0.62 : 0
                let headBand = place.overWords ? band : 0, footBand = (place.overWords ? 0 : band) + readBand + answerBand + bandFoot
                let lineFoot = rolls || footed ? 0 : !reading.isEmpty && (!setsReading || !composition.wordSets.isEmpty) ? max(scene.footInset, scene.cardInset)
                    : place == .below && translation?.isEmpty == false ? scene.footInset : 0
                let available = stageSize
                let fit = LyricLineStack.Fit(available: CGSize(width: available.width,
                                                               height: min(available.height, stageSize.height - lineFoot)),
                    userScale: rolls || composition.fillsStage ? 1 : userScale,
                    neutral: rolls || composition.fillsStage ? 1 : 0.75)
                // A translation fitted with its line is scaled with it, by
                // the user scale among the rest (`fit`): set before that
                // scale, so it is the same size on screen as in every other
                // layout. Set at `translationSize`, it counted the user
                // scale twice: Scattered drew its translations half as big
                // again as the rest (2.25 times the share at the shipped
                // scale, 1.5).
                let fitted = Self.fittedTranslation(size: translationSize, width: stageSize.width * Self.translationWidth,
                                                    fitScale: fit.userScale)
                let translationFont = settings.lyricFont(size: fitted.size, hero: false, mood: mood)
                // What is written with one line is gone as the next one's
                // comes, in the same place; lines that roll take it along.
                let written = (rollsOn(after: index, in: lines) ? 1 : 1 - Easing.smoothstep((time - handOver(after: index, in: lines) + 0.14) / 0.16))
                    * (index > 0 && rollsOn(after: index - 1, in: lines) ? 1 : Easing.smoothstep((time - line.start - 0.02) / 0.20))
                LineAndTranslations(spacing: baseSize * 0.2) {
                if !rolls, !footed, place == .above, let translation, !translation.isEmpty {
                    TranslationLine(text: translation, font: translationFont, width: fitted.width,
                                    lines: 2)
                        .opacity(pose.progress * (1 - textExit) * written)
                        .layoutValue(key: LineAndTranslations.Spills.self, value: true)
                }
                Group {
                    if line.wordTimed {
                        let rolling = rolls ? rollingWords(around: index, scene: scene, time: time, live: live) : nil
                        let words = rolling?.words ?? (readingDisplay == .replace ? readings ?? line.words : line.words)
                        // Scattered parts only a long run (`GlueParting`).
                        let parting = GlueParting(composition)
                        let glue = rolls ? [] : glue(index, words: words, scene: scene, live: live, parting: parting)
                        // The runs its marks and readings go by.
                        let marking = GlueParting(marking: composition)
                        let runGlue = rolls || marking == parting ? glue
                            : self.glue(index, words: words, scene: scene, live: live, parting: marking)
                        // Reduce Motion: the line fades; it does not slide or swell.
                        let still = rolls || reduceMotion
                        let rollingShare: CGFloat = composition.rollingSizeShare
                        let lineBase: CGFloat = (rolls ? baseSize * rollingShare * userScale
                            : composition.fillsStage ? baseSize * 0.8 * userScale : baseSize) * (line.isRest ? LyricRests.restSize(composition) : 1)
                        // (The very one its neighbours and a break set it by, or it is another page to them.)
                        let lineSeed = rolls ? trackSeed : composition.isPoster ? stageSeed(index) : index
                        let lineExit: Double = rolls || previewing || resting != nil ? .infinity
                            : seamed ?? Self.stageExitStart(line, pose: pose, heldUntil: held)
                        let lineView = LyricLineView(words: words, time: time, stageSize: stageSize,
                            baseSize: lineBase,
                            mood: mood, composition: composition,
                            seed: lineSeed, accent: accent,
                            energy: energy, readings: setsReading && !composition.wordSets.isEmpty ? besideReadings(index, rolling: rolling, words: words, glue: glue, scene: scene, live: live) : [:], lineEnd: line.end,
                            exitStart: lineExit,
                            previewSince: previewSince,
                            glue: glue,
                            bottomInset: footed ? readBand + bandFoot + (place.atEdge || !style.showsTranslations ? 0 : translationSize * translationRows(scene)) : headBand + footBand, following: rolling?.following, ordinals: rolling?.ordinals ?? [:],
                            rollingLineEnds: rolling?.lineEnds ?? [:], parts: rolling?.parts ?? [:],
                            accents: wordAccents(index, words: words, glue: runGlue, rolling: rolling, scene: scene),
                            carry: carry, reading: setsReading && composition.isPoster ? reading : [], rests: !previewing && (seamed != nil || restAfter(index, in: scene) != nil))
                            .environment(\.lyricActionStrength, settings.actionWordStrength.amount)
                            // Road sets a duet's parts in lanes of their own.
                            .environment(\.lyricLinePart, line.part)
                        let arrived: Double = carriedIn || brought != nil ? 1 : pose.arrival
                        let gone: Double = carriedOut ? 0 : pose.exit
                        // Road's words sit on the road under them (`RoadLayer`), so
                        // the line as a whole neither swells nor slides.
                        let pinned = still || composition == .road || composition.isPoster
                        let swell: CGFloat = pinned ? 1 : 0.965 + 0.035 * arrived - 0.012 * gone
                        // A line leaving lifts away as the next one rises
                        // into the same place, rather than sitting under it.
                        let makesWay: Double = outgoing && !composition.fillsStage && !rollsOn(after: index, in: lines)
                            ? Self.incomingArrival(after: index, in: lines, time: time) { handOver(after: $0, in: lines) } : 0
                        let travel: Double = (1 - arrived) * 0.20 - gone * 0.10 - 0.30 * makesWay
                        let slide: CGFloat = pinned ? 0 : CGFloat(travel) * baseSize
                        lineView
                            .opacity(stagePresence * appears)
                            .scaleEffect(swell)
                            .offset(y: slide)
                    } else {
                        let words = readingDisplay == .replace ? readings ?? line.words : line.words
                        let glue = glue(index, words: words, scene: scene, live: live)
                        lineTimedLyric(line, words: words, time: time, tempo: scene.tempo, pose: pose,
                            stageSize: stageSize, composition: composition, seed: stageSeed(index), previewing: previewing,
                            previewSince: previewSince, glue: glue, carry: carry, heldUntil: held,
                            reading: setsReading ? reading : [], rests: !previewing && restAfter(index, in: scene) != nil, fromRest: takesFromRest(index, in: scene),
                            yield: yield, stands: !previewing && awaited(index, in: scene) != nil, seamed: seamed,
                            heldPreview: !previewing && live && index > 0 && time - line.start < 1
                                && nextLinePreview(after: index - 1, in: scene, time: line.start.nextDown) == index)
                            .opacity(appears)
                    }
                }
                .environment(\.wordsResting, resting)
                .environment(\.wordsBrought, brought)
                .environment(\.lyricLineLoud, composition.isPoster && loud(index, in: scene))
                .environment(\.lyricLinePlace, songPlace(index))
                .environment(\.lyricFromRest, takesFromRest(index, in: scene))
                .environment(\.lyricStageFoot, footed ? groundFoot(scene, index) : composition == .torque ? scene.cardInset : 0)
                if !rolls, !footed, !reading.isEmpty, !setsReading {
                    let set = Self.fittedTranslation(size: readingSize, width: stageSize.width * Self.translationWidth, fitScale: fit.userScale)
                    SungCaption(words: reading, time: time, font: settings.lyricFont(size: set.size, hero: false, mood: mood), size: set.size,
                                width: set.width, sweeps: line.wordTimed)
                        .opacity(pose.progress * (1 - textExit) * written)
                        .layoutValue(key: LineAndTranslations.Spills.self, value: true)
                }
                // A translation from the lyric source sits under its line as
                // a quieter second voice, arriving and leaving with it. A
                // rolling stage keeps one size across lines, so there it
                // rests over the stage's foot instead of resizing the stage.
                if !rolls, !footed, place == .below, let translation, !translation.isEmpty {
                    TranslationLine(text: translation, font: translationFont, width: fitted.width,
                                    lines: 2)
                        .opacity(pose.progress * (1 - textExit) * written)
                        .layoutValue(key: LineAndTranslations.Spills.self, value: true)
                }
                }
                // A rolling stage keeps its band at the foot, or at the head
                // (the words move down by it) when the translation sits over them.
                .offset(y: rolls ? headBand : 0)
                .overlay(alignment: .top) {
                    if rolls, place.overWords, let translation, !translation.isEmpty {
                        TranslationLine(text: translation, font: settings.lyricFont(size: translationSize, hero: false, mood: mood),
                                        width: stageSize.width * Self.translationWidth, lines: 2)
                            .opacity(pose.progress * (1 - textExit) * written)
                            .padding(.top, baseSize * 0.2)
                    }
                }
                .overlay(alignment: .bottom) {
                    if rolls || footed {
                        VStack(spacing: baseSize * 0.12) {
                            if !answers.isEmpty, !composition.posterSets.contains(.answers) {
                                BackingVocalLayer(groups: answers, time: time, baseSize: baseSize * userScale, width: stageSize.width * Self.translationWidth,
                                                  font: { settings.lyricFont(size: $0, hero: false, mood: mood) })
                            }
                            if !reading.isEmpty, !setsReading {
                                SungCaption(words: reading, time: time, font: settings.lyricFont(size: readingSize, hero: false, mood: mood), size: readingSize,
                                            width: stageSize.width * Self.translationWidth, sweeps: line.wordTimed)
                            }
                            if footed ? !place.atEdge : !place.overWords, let translation, !translation.isEmpty {
                                TranslationLine(text: translation, font: settings.lyricFont(size: translationSize, hero: false, mood: mood),
                                                width: stageSize.width * Self.translationWidth, lines: 2)
                            }
                        }
                        .opacity(pose.progress * (1 - textExit) * written)
                        .padding(.bottom, baseSize * 0.2 + bandFoot)
                    }
                }
                // At the screen's edge: handed to the stage (`EdgeTranslations`).
                .preference(key: EdgeTranslations.self, value: !rolls && place.atEdge
                    && !previewing && translation?.isEmpty == false
                    ? [EdgeTranslations.Item(id: index, text: translation ?? "", top: place == .top,
                                             opacity: EdgeTranslations.presence(own: pose.progress * (1 - textExit),
                                                 handoff: Self.timingHandoffPresence(after: index, in: lines, time: time),
                                                 handedOn: Self.edgeHandover(after: index, in: lines, time: time) {
                                                     handOver(after: $0, in: lines)
                                                 }),
                                             size: translationSize)] : [])
                .opacity(line.isRest && TitleOpening.covers(time / scene.tempo, left: titleLeft) ? 0 : Self.timingHandoffPresence(after: index, in: lines, time: time))
                .modifier(FittedLyricStage(available: fit.available, userScale: fit.userScale, neutral: fit.neutral))
                .modifier(MixSeamEffect(pose: previewing ? .none : seamPose(index, scene: scene, time: time), stage: stageSize))
                .environment(\.lyricMixPaints, mix?.paints == true)
                .environment(\.lyricMixType, mix?.type)
                .environment(\.lyricFromPosterRest, !previewing && composition == .typeset && afterRest(index, in: scene) != nil)
                .environment(\.lyricWaits, previewing ? nil : awaited(index, in: scene))
                // Set no wider than the stage, and placed, by `LyricLineStack`.
                .layoutValue(key: LyricLineStack.LineKey.self, value: .init(fit: fit,
                    presence: previewing ? nil : pose.progress * (1 - pose.exit), footClearance: lineFoot,
                    roll: roll(index, in: scene, time: time, live: live,
                               peek: baseSize * 1.25 * userScale + (place == .above && translation?.isEmpty == false ? translationSize * 1.5 : 0))))
            }
        } else {
            Color.clear
        }
    }

    /// 0...1: how far the line after `row` has taken the translation slot
    /// at the screen's edge over from it (`EdgeTranslations`): that line's
    /// own entrance, from its start, whether or not it has a translation.
    /// A held line, still being sung, would otherwise keep its translation
    /// in the slot under the next line's.
    static func edgeHandover(after row: Int, in lines: [LyricsFetcher.Line], time: Double,
                             handOver: (Int) -> Double) -> Double {
        guard lines.indices.contains(row + 1), !lines[row + 1].isInstrumental, time >= lines[row + 1].start else { return 0 }
        return min(1, max(0, LyricPhraseTiming(line: lines[row + 1], nextStart: handOver(row + 1), time: time).progress))
    }

    /// 0...1: how far the line after `row` has arrived (its spring), or 0
    /// before it starts. A held line moves aside instead (`heldShift`).
    static func incomingArrival(after row: Int, in lines: [LyricsFetcher.Line], time: Double,
                                handOver: (Int) -> Double) -> Double {
        guard lines.indices.contains(row + 1), time >= lines[row + 1].start,
              !LyricPhraseTiming.isHeld(row, in: lines) else { return 0 }
        return min(1, max(0, LyricPhraseTiming(line: lines[row + 1], nextStart: handOver(row + 1), time: time).arrival))
    }

    /// A line with only a line timestamp, set as one level phrase of words.
    /// Its preview is the same layout with only the first word showing, so
    /// that word appears exactly where it will be rather than mid-screen
    /// over the line still being sung.
    /// When a stage layout starts clearing its line. These layouts show every
    /// word sung so far at once, so a line that lingers (a long gap before the
    /// next one, or a source whose line end is the next line's start) would
    /// sit there fully built; leave a moment after the last word instead.
    ///
    /// The cap on a long held note counts from the last word's onset, not
    /// the line's start: counted from the start, a word sung more than about
    /// nine seconds into a line was already gone at its onset and never
    /// appeared, and a held last word faded while still being sung.
    /// A carrying line held until its hand-over (`heldUntil`, already in
    /// `pose`) leaves then: the hand-over is its exit.
    static func stageExitStart(_ line: LyricsFetcher.Line, pose: LyricPhraseTiming, heldUntil: Double? = nil) -> Double {
        heldUntil == nil ? min(pose.exitStart, stageHeldUntil(line)) : pose.exitStart
    }

    /// When a stage layout's line has been sung and held long enough.
    static func stageHeldUntil(_ line: LyricsFetcher.Line) -> Double {
        let sung = line.words.map(\.end).max() ?? line.end
        let lastOnset = line.words.map(\.start).max() ?? line.start
        let sungEnd = min(sung, lastOnset + 8)
        return max(line.start + 1.5, sungEnd) + WallpaperMotion.holdAfterSung
    }

    private func lineTimedLyric(_ line: LyricsFetcher.Line, words: [LyricsFetcher.Word], time: Double, tempo: Double,
                                pose: LyricPhraseTiming, stageSize: CGSize, composition: LyricComposition,
                                seed: Int, previewing: Bool,
                                previewSince: Double, glue: [Bool], carry: StageCarry? = nil, heldUntil: Double? = nil,
                                reading: [SungCaption.Word] = [], rests: Bool = false, fromRest: Bool = false,
                                yield: Double, stands: Bool = false, seamed: Double? = nil, heldPreview: Bool = false) -> some View {
        let phrase = LyricsFetcher.Word(text: line.text, start: line.start, end: line.end)
        // A line sung as one has no words to highlight one by one; it
        // enters as its layout has it enter.
        let entrance = settings.arrival(in: composition, for: phrase).motion(in: composition)
        // The phrase's words are set at 0.68 of `base`: this matches the
        // single-text sizes used before (0.72, or 0.86 for Spoken).
        let base = baseSize * (composition == .spoken ? 1.26 : 1.06)
        let pointSize = base * 0.68
        let previewOpacity = vc_word_visibility(time, line.start, line.end, 1, 1, settings.nextWordPreviewLead * tempo)
            * Easing.smoothstep((time - previewSince) / WordPresentation.previewRamp(start: line.start, eligibleSince: previewSince))
        let stage = composition.fillsStage
        // A carrying layout's hand-over brings the line in (`StageCarry`).
        // So does a seam, both ways, and the wall of a mix. (`stands`, `seamed`)
        let carriedIn = stage && composition.carriesStage && (carry?.incoming != nil || fromRest) || stands
        let progress = carriedIn ? 1 : pose.progress
        let visibility = progress * (seamed == nil ? 1 - pose.exit : 1) * (1 - 0.5 * yield)
        // The previewed first word stays where the preview showed it, at
        // least as strong, while the rest of the line makes its entrance:
        // restarting it with the line blinked it out for a frame or two
        // and dropped it back to the entrance's starting pose.
        let holdsFirstRun = !previewing && !stage && heldPreview
            && (pose.progress < 1 || pose.arrival != 1) && pose.exit <= 0
        let lineView = { (firstRun: Double?, held: Bool, hides: Bool) in
            LyricLineView(words: words, time: time, stageSize: stageSize,
                baseSize: stage ? baseSize * 0.8 * CGFloat(min(1.5, max(0.7, self.settings.lyricScale))) * (line.isRest ? LyricRests.restSize(composition) : 1) : base,
                mood: self.mood, composition: stage ? composition : .scattered, seed: seed,
                wordTimed: false, phraseSweep: LyricPhraseTiming.sweep(of: line, at: time),
                exitStart: stage && !previewing ? seamed ?? Self.stageExitStart(line, pose: pose, heldUntil: heldUntil) : .infinity,
                glue: glue, firstRunOnly: firstRun, heldFirstRun: held, hidesFirstRun: hides,
                carry: stage ? carry : nil, reading: reading, rests: rests)
        }
        return ZStack {
            lineView(previewing ? previewOpacity : nil, false, holdsFirstRun)
                .modifier(WordEntrance(progress: previewing ? 1 : progress, style: entrance, size: pointSize,
                    direction: seed.isMultiple(of: 2) ? 1 : -1, visibility: previewing ? 1 : visibility,
                    arrival: previewing || carriedIn ? 1 : pose.arrival))
            if holdsFirstRun {
                lineView(Self.heldFirstRunOpacity(presence: pose.presence) * (1 - 0.5 * yield), true, false)
            }
        }
    }

    /// The words of a line's romanisation, worked out once a line.
    private func readingLine(_ index: Int, readings: [LyricsFetcher.Word]?, line: LyricsFetcher.Line, scene: SceneLines, live: Bool) -> [SungCaption.Word] {
        guard let readings, !readings.isEmpty else { return [] }
        let glue = glue(index, words: line.words, scene: scene, live: live)
        return cache.readingLine(index, fingerprint: scene.fingerprint, readings: readings, lifts: style.backingVocals && line.wordTimed) {
            // What is set apart as backing vocals is not read with the lead.
            let split = style.backingVocals && line.wordTimed ? BackingVocals.split(line.words, glue: glue) : nil
            let apart = split.map { split in Set(line.words.map(\.presentationID)).subtracting(split.main.map(\.presentationID)) } ?? []
            return ReadingLine.words(readings, for: line, glue: glue, leaving: apart)
        }
    }

    /// The readings of loose words, by the word each is of (`LyricReadingPairs`):
    /// of a rolling stage's window, or of a line in runs. One that is only
    /// given for a whole line is spread over its words.
    private func besideReadings(_ index: Int, rolling: LyricLayerCache.RollingWindow?, words: [LyricsFetcher.Word], glue: [Bool], scene: SceneLines, live: Bool) -> [TimedWordKey: String] {
        func spread(_ row: Int) -> [TimedWordKey: String]? {
            let line = scene.lines[row]
            guard LyricReadingPairs.line(scene.romanized[row], for: line, display: .below) != nil else { return nil }
            let reading = readingLine(row, readings: scene.romanized[row], line: line, scene: scene, live: live)
            return cache.beside(row, fingerprint: scene.fingerprint, reading: reading) {
                LyricLineView.beside(reading, rolling == nil ? line.words : LyricRuns.merged(line.words, glue: LyricRuns.rollingGlue(line: line, words: line.words)).words)
            }
        }
        guard var all = rolling?.readings else {
            return spread(index) ?? readingPairs(index, readings: scene.romanized[index], words: words, glue: glue, scene: scene, live: live)
        }
        for row in LyricPhraseTiming.rollingRange(around: index, lines: scene.lines) {
            if let own = spread(row) { all.merge(own) { $1 } }
        }
        return all
    }

    /// The previewed first word of a line-timed line as the line arrives:
    /// never fainter than the preview it takes over from.
    static func heldFirstRunOpacity(presence: Double) -> Double {
        max(0.25, presence)
    }

    /// Which words of a line run together, worked out once per line and
    /// the words shown for it. `parting` parts unspaced runs further
    /// (`LyricRuns.splittingWords`).
    private func glue(_ index: Int, words: [LyricsFetcher.Word], scene: SceneLines, live: Bool,
                      parting: GlueParting = .none) -> [Bool] {
        guard scene.lines.indices.contains(index) else { return [] }
        let line = scene.lines[index]
        let build = {
            parting.glue(line: line, words: words)
        }
        guard live else { return build() }
        return cache.glue(line: index, fingerprint: scene.fingerprint, words: words, parting: parting, build: build)
    }

    /// How a layout parts a line's unspaced runs: Scattered only a long run,
    /// into words (`LyricRuns.longRun`); the others not at all (a stage
    /// layout parts its own, `StageRun`, and `stageRuns` is how).
    enum GlueParting: Hashable {
        case none, longRuns, stageRuns

        init(_ composition: LyricComposition) {
            switch composition {
            case .scattered: self = .longRuns
            default: self = .none
            }
        }

        /// How a layout's action words and symbols, and the readings under
        /// its words, are told apart: by the runs it draws. Planned on the
        /// line's own glue in a stage layout, an unspaced line (Japanese,
        /// Chinese, Thai) was one run, and its first word played the action
        /// that belongs to a word further on.
        init(marking composition: LyricComposition) {
            self = composition.fillsStage ? .stageRuns : GlueParting(composition)
        }

        func glue(line: LyricsFetcher.Line, words: [LyricsFetcher.Word]) -> [Bool] {
            let glue = LyricRuns.glue(line: line, words: words)
            switch self {
            case .none: return glue
            case .longRuns: return LyricRuns.splittingWords(words, glue: glue, into: .words, longerThan: LyricRuns.longRun)
            case .stageRuns: return StageRun.glue(words, glue: glue)
            }
        }
    }

    /// Word symbols and action words for a word-timed line, planned on the
    /// line's own words (none when readings replace them: a romanisation is
    /// not English). A rolling stage's window spans several lines, so each
    /// line is planned whole, with its own caps, and the plans are keyed by
    /// the window's runs.
    private func wordAccents(_ index: Int, words: [LyricsFetcher.Word], glue: [Bool],
                             rolling: LyricLayerCache.RollingWindow?, scene: SceneLines) -> WordAccentPlan {
        let lists = settings.wordAccentLists
        guard lists.symbols != nil || lists.actions != nil else { return .none }
        guard readingDisplay != .replace || scene.romanized[index] == nil else { return .none }
        // A song's repeats of an action word move gently every other time.
        let gentle = lists.actions == nil ? [] : pace == nil
            ? WordAccentPlan.gentleLines(scene.lines, fingerprint: scene.fingerprint, settings: settings, liftsBacking: style.backingVocals)
            : WordAccentPlan.gentleLinesAside(scene.lines, fingerprint: scene.fingerprint, settings: settings, liftsBacking: style.backingVocals)
        guard let rolling else {
            return WordAccentPlan.line(words, glue: glue, settings: settings, liftsBacking: style.backingVocals,
                                       gentle: gentle.contains(index))
        }
        return WordAccentPlan.kept(rolling.words.map(\.presentationID), settings: settings, liftsBacking: style.backingVocals) {
            var plan = WordAccentPlan()
            for row in LyricPhraseTiming.rollingRange(around: index, lines: scene.lines) {
                let line = scene.lines[row]
                plan.merge(WordAccentPlan.line(line.words, glue: LyricRuns.rollingGlue(line: line, words: line.words),
                                               settings: settings, liftsBacking: style.backingVocals,
                                               gentle: gentle.contains(row)))
            }
            return plan.rekeyed(for: rolling.words, parts: rolling.parts)
        }
    }

    /// Reading pairs for a line set in runs, built once per line rather
    /// than per frame.
    /// Each token keeps its share of its run's reading, so the reading fills
    /// in as the run is sung: by the stage's own runs given `byPart`
    /// (`LyricReadingPairs.parts`), else by the line's (`shares`).
    private func readingPairs(_ index: Int, readings: [LyricsFetcher.Word]?, words: [LyricsFetcher.Word],
                              glue: [Bool], byPart: Bool = false, scene: SceneLines, live: Bool) -> [TimedWordKey: String] {
        guard live else {
            return byPart ? LyricReadingPairs.parts(readings, to: words, glue: glue)
                : LyricReadingPairs.shares(readings, to: words, glue: glue)
        }
        return cache.readingPairs(line: index, fingerprint: scene.fingerprint, readings: readings, words: words,
                                  glue: glue, byPart: byPart)
    }

    /// The words a rolling stage holds. Rebuilt only when a word actually
    /// joins or leaves the window, not every frame.
    private func rollingWords(around index: Int, scene: SceneLines, time: Double,
                              live: Bool) -> LyricLayerCache.RollingWindow {
        let lead = live ? max(SpokenTypographyView.windowLead, settings.nextWordPreviewLead * scene.tempo) : 0
        let display = readingDisplay
        let offsets = cache.wordOffsets(fingerprint: scene.fingerprint, lines: scene.lines, romanized: scene.romanized,
                                        display: display)
        let build = { LyricLayerCache.rollingWindow(around: index, lines: scene.lines, romanized: scene.romanized,
                                                    time: time, lead: lead, display: display, offsets: offsets, within: stretch(index, lines: scene.lines)) }
        guard live else { return build() }
        let key = LyricLayerCache.RollingKey(index: index, fingerprint: scene.fingerprint, display: display,
                                             lead: lead, readings: LyricLayerCache.signature(scene.romanized))
        return cache.rolling(key, time: time, build: build)
    }

    private func placeholder(_ text: String, size: CGFloat, colour: Color) -> some View {
        Text(text)
            .font(settings.uiFont(size: size, mood: mood))
            .foregroundStyle(colour.opacity(0.5))
    }

    /// The idle notice when macOS refuses Lunalyr a running player, worded
    /// as the hover controls and the menu-bar banner word it.
    static func refusedTitle(_ player: PlayerKind) -> String { "Lunalyr can’t read \(player.displayName)" }
    static let refusedDetail = "Allow it in System Settings › Privacy & Security › Automation"
}

/// Per-layer memo for work that would otherwise repeat every frame. Never
/// publishes; consulted while the frame is built, like `RenderMemo`.
@MainActor
final class LyricLayerCache: ObservableObject {
    /// The lines' layouts as worked out for the frame being drawn
    /// (`LyricLayer.composition(at:)`), emptied as each one starts.
    var compositions: [Int: LyricComposition] = [:]
    let credits = LyricCreditMemo()
    /// What the title card's inset (`LyricLayer.titleFootInset`) is worked
    /// out for, besides the card's stored place and size.
    struct FootInsetKey: Equatable {
        var layer: CGSize
        var stage: CGSize
        var baseSize: CGFloat
        var look = TitleCardStyle.classic
    }
    private var footInsetMemo: (key: FootInsetKey, value: CGFloat)?
    private var defaultsObserver: NSObjectProtocol?

    /// The title card's inset, worked out once for the screen rather than
    /// from the card's three stored values (`OpeningTitle.Placement.stored`)
    /// every frame, and again whenever a stored value changes (the card
    /// moved or resized in Settings).
    /// Karaoke mode's lines already set, and its schedule for the lyrics
    /// showing (by fingerprint and the lines' times).
    let karaokeTexts = KaraokeTextCache()
    /// The singer's level, smoothed, for voice-lit lyrics.
    let karaokeVoice = KaraokeVoiceMeter()
    private var karaoke: (key: [Double], schedule: KaraokeSchedule)?

    /// Text messages' sides (`TextThread.sides`), worked out once per song
    /// rather than every frame.
    private var threadSidesMemo: (key: [Double], value: TextThread.Sides)?

    /// The songs' pages last set. Skipping quickly has several of them
    /// giving way to each other at once: with room for only two, each was set
    /// all over again in every frame, a hundred milliseconds and more a frame
    /// (the owner, 24 Dec 2026: "it feels laggy when skipping songs").
    private static let bookPagesKept = 6
    private var bookMemo: [(key: [Double], title: String?, artist: String?, credits: [String], titlePage: BookPage.TitlePage,
                            value: BookPage)] = []
    private var barePages: [(key: [Double], value: BookPage)] = []
    private var bookReadingsMemo: [(key: [Int], value: [Int: BookReading.Line])] = []

    /// Book's readings under the line, worked out once a song (and again as
    /// the romaniser's readings come in).
    func bookReadings(_ lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]],
                      fingerprint: Int) -> [Int: BookReading.Line] {
        let key = [fingerprint, lines.count, romanized.count, romanized.values.reduce(0) { $0 + $1.count }]
        if let known = bookReadingsMemo.first(where: { $0.key == key }) { return known.value }
        let value = BookReading.lines(lines, romanized: romanized)
        bookReadingsMemo = [(key, value)] + bookReadingsMemo.prefix(Self.bookPagesKept - 1)
        return value
    }

    /// Book's page for a song, set once (its typesetting measures every
    /// word). `replaced`: 0, or 1 + how many lines are set in their readings.
    func bookPage(_ lines: [LyricsFetcher.Line], fingerprint: Int, title: String?, artist: String? = nil, prose: Bool,
                  replaced: Int = 0, credits: [String] = [], titlePage: BookPage.TitlePage = .init(),
                  glue: () -> [Int: [Bool]]) -> BookPage {
        let key: [Double] = [Double(fingerprint), Double(lines.count), lines.first?.start ?? 0, lines.last?.end ?? 0,
                             prose ? 1 : 0, Double(replaced)]
        if let known = bookMemo.first(where: { $0.key == key && $0.title == title && $0.artist == artist && $0.credits == credits
            && $0.titlePage == titlePage }) {
            return known.value
        }
        let value: BookPage
        if !prose {
            value = BookPage.compose(lines, glue: glue(), seed: fingerprint, title: title, artist: artist, prose: false)
        } else {
            // The page is set once a song; its introduction again as the
            // credits, the cover and the title's reading come in.
            let bare: BookPage
            if let known = barePages.first(where: { $0.key == key }) {
                bare = known.value
            } else if bookSetsAside {
                setAside(lines, glue: glue(), seed: fingerprint, key: key)
                return BookPage.unwritten
            } else {
                bare = BookPage.compose(lines, glue: glue(), seed: fingerprint)
                keep(bare, key: key)
            }
            value = bare.introduced(credits, title: title, artist: artist, titlePage: titlePage)
        }
        bookMemo = [(key, title, artist, credits, titlePage, value)] + bookMemo.prefix(Self.bookPagesKept - 1)
        return value
    }

    /// Whether a page may be a moment late: nobody can see it yet.
    var bookSetsAside = false
    private var beingSet: [Double]?
    /// How many pages have been set, for tests.
    private(set) var bookPagesSet = 0

    private func keep(_ page: BookPage, key: [Double]) {
        guard !barePages.contains(where: { $0.key == key }) else { return }
        bookPagesSet += 1
        barePages = [(key, page)] + barePages.prefix(Self.bookPagesKept - 1)
    }

    /// Sets a page off the main thread: some 25 ms of measuring, just as one
    /// song gives way to the next. It is there a frame or two later.
    private func setAside(_ lines: [LyricsFetcher.Line], glue: [Int: [Bool]], seed: Int, key: [Double]) {
        guard beingSet != key else { return }
        beingSet = key
        Task { @MainActor [weak self] in
            let page = await Task.detached(priority: .userInitiated) {
                // (With a measure of its own: the shared one is the frames'.)
                BookPage.compose(lines, glue: glue, seed: seed,
                                 measure: BookMeasure(metrics: BookMetrics.book.written(in: BookLanguage.of(lines))))
            }.value
            guard let self else { return }
            self.keep(page, key: key)
            if self.beingSet == key { self.beingSet = nil }
        }
    }

    func threadSides(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> TextThread.Sides {
        let ends: [Double] = [lines.first?.start ?? 0, lines.last?.end ?? 0]
        let key: [Double] = [Double(fingerprint), Double(lines.count)] + ends
        if let threadSidesMemo, threadSidesMemo.key == key { return threadSidesMemo.value }
        let value = TextThread.sides(lines)
        threadSidesMemo = (key, value)
        return value
    }

    /// Text messages' picture cards: a song's, worked out once, and which
    /// came in with their picture (`MessageCardShow`). Two songs', for while
    /// one scene gives way to the next.
    private final class SongCards {
        let key: [Double]
        let cards: [Int: MessageCard]
        var show = MessageCardShow()
        init(key: [Double], cards: [Int: MessageCard]) {
            self.key = key
            self.cards = cards
        }
    }
    private var songCards: [SongCards] = []

    private func cards(_ lines: [LyricsFetcher.Line], fingerprint: Int, lifts: Bool) -> SongCards {
        let ends: [Double] = [lines.first?.start ?? 0, lines.last?.end ?? 0]
        let key: [Double] = [Double(fingerprint), Double(lines.count), lifts ? 1 : 0] + ends
        if let known = songCards.first(where: { $0.key == key }) { return known }
        let chunks = threadSides(lines, fingerprint: fingerprint).chunks
        let made = SongCards(key: key, cards: MessageCard.cards(MessageCard.leads(lines, lifts: lifts, chunks: chunks)))
        songCards = [made] + songCards.prefix(1)
        return made
    }

    /// The cards to draw among `rows`, by message id.
    func shownCards(_ lines: [LyricsFetcher.Line], fingerprint: Int, lifts: Bool, rows: Range<Int>, at time: Double) -> [Int: MessageCard] {
        let song = cards(lines, fingerprint: fingerprint, lifts: lifts)
        guard !song.cards.isEmpty else { return [:] }
        return song.show.shown(song.cards.filter { rows.contains($0.key) }, starts: { lines[$0].start }, at: time,
                               pictures: .shared)
    }

    /// Whether some card's picture is moving at `time` (the frame clock).
    func messageCardMoves(_ lines: [LyricsFetcher.Line], fingerprint: Int, lifts: Bool, at time: Double) -> Bool {
        cards(lines, fingerprint: fingerprint, lifts: lifts).cards.keys.contains { row in
            lines.indices.contains(row) && time >= lines[row].start - 0.5 && time <= lines[row].start + MessageCard.span
        }
    }

    func karaokeSchedule(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> KaraokeSchedule {
        let key = [Double(fingerprint), Double(lines.count)] + [lines.first?.start, lines.last?.end].map { $0 ?? 0 }
        if let karaoke, karaoke.key == key { return karaoke.schedule }
        let schedule = KaraokeSchedule(lines: lines)
        karaoke = (key, schedule)
        return schedule
    }

    func footInset(_ key: FootInsetKey, compute: () -> CGFloat) -> CGFloat {
        if defaultsObserver == nil {
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.footInsetMemo = nil }
            }
        }
        if let memo = footInsetMemo, memo.key == key { return memo.value }
        let value = compute()
        footInsetMemo = (key, value)
        return value
    }

    deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
    }

    struct RollingKey: Equatable {
        let index: Int
        let fingerprint: Int
        let display: RomanizationOptions.Display
        let lead: Double
        let readings: Int
    }
    struct RollingWindow {
        var words: [LyricsFetcher.Word]
        var readings: [TimedWordKey: String]
        /// The window is exactly this set of words while `from <= time < until`.
        var from: Double
        var until: Double
        /// The onset of the first word after the window, if any.
        var following: Double? = nil
        /// Each word's place in the whole song, which its colour is keyed
        /// by: its place in the window shifts whenever a line or a word
        /// leaves it.
        var ordinals: [TimedWordKey: Int] = [:]
        /// The tokens each glued run of the window is made of.
        var parts: [TimedWordKey: [LyricsFetcher.Word]] = [:]
        var lineEnds: [TimedWordKey: Double] = [:]
    }
    private var rollingKey: RollingKey?
    private var rollingWindow = RollingWindow(words: [], readings: [:], from: .infinity, until: -.infinity)
    private(set) var rollingBuilds = 0

    func rolling(_ key: RollingKey, time: Double, build: () -> RollingWindow) -> RollingWindow {
        if key != rollingKey || time < rollingWindow.from || time >= rollingWindow.until {
            rollingWindow = build()
            rollingKey = key
            rollingBuilds += 1
        }
        return rollingWindow
    }

    private var offsets: [Int: [Int]] = [:]

    /// `wordOffsets` for a scene's lines, worked out once per song and
    /// display, not at every change of window. Two scenes cross-fading each
    /// keep theirs.
    func wordOffsets(fingerprint: Int, lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]],
                     display: RomanizationOptions.Display) -> [Int] {
        var hasher = Hasher()
        hasher.combine(fingerprint)
        hasher.combine(display)
        hasher.combine(Self.signature(romanized))
        let key = hasher.finalize()
        if let hit = offsets[key], hit.count == lines.count + 1 { return hit }
        let value = Self.wordOffsets(lines: lines, romanized: romanized, display: display)
        if offsets.count > 4 { offsets.removeAll() }
        offsets[key] = value
        return value
    }

    /// Where each line's words begin among the words of the whole song, as
    /// a rolling stage sets them: a glued run is one word, punctuation on
    /// its own none. One entry per line, then the total.
    static func wordOffsets(lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]],
                            display: RomanizationOptions.Display) -> [Int] {
        var offsets: [Int] = [], total = 0
        offsets.reserveCapacity(lines.count + 1)
        for (row, line) in lines.enumerated() {
            offsets.append(total)
            let source = display == .replace ? romanized[row] ?? line.words : line.words
            total += LyricRuns.merged(source, glue: LyricRuns.rollingGlue(line: line, words: source)).words
                .filter { LyricRuns.isVisible($0.text) }.count
        }
        offsets.append(total)
        return offsets
    }

    /// How long a rolling word takes to hand the stage to the next one:
    /// `vc_rolling_handoff` has landed exactly by then.
    static let rollingHandover: Double = 3

    /// The words of a rolling stage around one line, and the span of time
    /// over which that set does not change. `offsets` is `wordOffsets` for
    /// these lines, worked out here when not given.
    static func rollingWindow(around index: Int, lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]],
                              time: Double, lead: Double, display: RomanizationOptions.Display,
                              offsets: [Int]? = nil, within own: ClosedRange<Int>? = nil) -> RollingWindow {
        var result: [LyricsFetcher.Word] = [], seen = Set<TimedWordKey>()
        var readings: [TimedWordKey: String] = [:]
        var ordinals: [TimedWordKey: Int] = [:]
        var parts: [TimedWordKey: [LyricsFetcher.Word]] = [:]
        var from = -Double.infinity, until = Double.infinity
        var candidates: [(row: Int, word: LyricsFetcher.Word)] = []
        var lineEnds: [TimedWordKey: Double] = [:]
        // `own`: in a mix, the lines this layout has; the rest have been, or will be, shown in another.
        let near = LyricPhraseTiming.rollingRange(around: index, lines: lines)
        let rows = own.map { max(near.lowerBound, $0.lowerBound)...min(near.upperBound, $0.upperBound) } ?? near
        let ends = rows.map { LyricHighlightTiming.lineEnd(lines[$0].end, words: lines[$0].words) }
        // A place for each word that no change of window can move, counted
        // in the words the stage shows: every earlier line's, then the
        // word's place in its own. Counting earlier lines' tokens instead
        // put a glued line's last word and the next line's first nearly a
        // whole line of characters apart, which can land on almost the
        // same colour.
        let offsets = offsets.flatMap { $0.count == lines.count + 1 ? $0 : nil }
            ?? wordOffsets(lines: lines, romanized: romanized, display: display)
        for row in rows {
            let source = display == .replace ? romanized[row] ?? lines[row].words : lines[row].words
            let glue = LyricRuns.rollingGlue(line: lines[row], words: source)
            let pairs = display == .below ? LyricReadingPairs.rolling(romanized[row], for: lines[row], glue: glue) : [:]
            // Glued syllables and characters roll as the word they form.
            let runs = LyricRuns.merged(source, glue: glue, readings: pairs)
            readings.merge(runs.readings) { first, _ in first }
            // Each token's share too, by the token: a glued word's reading
            // fills in as its tokens are sung (`SpokenTypography.prepare`).
            readings.merge(pairs) { first, _ in first }
            parts.merge(runs.tokens) { first, _ in first }
            var place = offsets[row]
            for word in runs.words where LyricRuns.isVisible(word.text) {
                if ordinals[word.presentationID] == nil { ordinals[word.presentationID] = place }
                place += 1
                candidates.append((row, word))
            }
        }
        let onsets = candidates.map(\.word.start).sorted()
        for (row, word) in candidates {
            // Old words leave twelve seconds after they end, and never before
            // the word after them has taken their place: the stack is
            // anchored on the last word sung, so a preview waiting through a
            // long break keeps its place when that word goes. (It faded out
            // long before; see `vc_rolling_pose`.)
            var low = 0, high = onsets.count
            while low < high {
                let middle = (low + high) / 2
                if onsets[middle] <= word.start { low = middle + 1 } else { high = middle }
            }
            let successor = low < onsets.count ? onsets[low] : .infinity
            let lineEnd = max(ends[row - rows.lowerBound], word.end)
            let leaves = max(word.end + 12, successor + rollingHandover, lineEnd + LyricHighlightTiming.fade)
            if time > leaves { from = max(from, leaves); continue }
            until = min(until, leaves)
            // Words of the following line join a little before they are sung.
            if row > index {
                let joins = word.start - lead
                if time < joins { until = min(until, joins); continue }
                from = max(from, joins)
            }
            if seen.insert(word.presentationID).inserted {
                result.append(word)
                lineEnds[word.presentationID] = lineEnd
            }
        }
        let words = result.sorted { $0.start < $1.start }
        // The next word to come after the window, looked up in the lines
        // themselves: the window's last word keeps this pace before and
        // after that word joins, so the stage cannot lurch at the join.
        var following: Double?
        if let last = words.last {
            let rows = LyricPhraseTiming.rollingRange(around: index, lines: lines)
            for row in rows.lowerBound..<min(lines.count, rows.upperBound + 3) where following == nil {
                let source = display == .replace ? romanized[row] ?? lines[row].words : lines[row].words
                let runs = LyricRuns.merged(source, glue: LyricRuns.rollingGlue(line: lines[row], words: source))
                following = runs.words.first {
                    $0.start > last.start && LyricRuns.isVisible($0.text) && !seen.contains($0.presentationID)
                }?.start
            }
        }
        return RollingWindow(words: words, readings: readings, from: from, until: until, following: following,
                             ordinals: ordinals.filter { seen.contains($0.key) },
                             parts: parts.filter { seen.contains($0.key) }, lineEnds: lineEnds)
    }

    /// Cheap identity for a readings table: changes when readings arrive or
    /// are regenerated in another language.
    static func signature(_ romanized: [Int: [LyricsFetcher.Word]]) -> Int {
        var hasher = Hasher()
        hasher.combine(romanized.count)
        if let first = romanized.keys.min(), let words = romanized[first] {
            hasher.combine(first); hasher.combine(words.first?.text); hasher.combine(words.count)
        }
        return hasher.finalize()
    }

    private var pairsFingerprint = 0
    private var pairs: [Int: (signature: Int, value: [TimedWordKey: String])] = [:]

    func readingPairs(line: Int, fingerprint: Int, readings: [LyricsFetcher.Word]?,
                      words: [LyricsFetcher.Word], glue: [Bool] = [], byPart: Bool = false) -> [TimedWordKey: String] {
        if fingerprint != pairsFingerprint { pairs.removeAll(); pairsFingerprint = fingerprint }
        var hasher = Hasher()
        hasher.combine(Self.signature(words))
        hasher.combine(readings?.count)
        for reading in readings ?? [] {
            hasher.combine(reading.text); hasher.combine(reading.start); hasher.combine(reading.end)
        }
        hasher.combine(glue)
        hasher.combine(byPart)
        let signature = hasher.finalize()
        if let hit = pairs[line], hit.signature == signature { return hit.value }
        let value = byPart ? LyricReadingPairs.parts(readings, to: words, glue: glue)
            : LyricReadingPairs.shares(readings, to: words, glue: glue)
        if pairs.count > 48 { pairs.removeAll() }
        pairs[line] = (signature, value)
        return value
    }

    /// Identity of the words a line is shown with: its own, or the
    /// readings replacing them.
    static func signature(_ words: [LyricsFetcher.Word]) -> Int {
        var hasher = Hasher()
        hasher.combine(words.count)
        for word in words { hasher.combine(word.text) }
        return hasher.finalize()
    }

    private var translationsFingerprint: Int?
    private var translations = false

    /// Whether any line of the song carries a translation; once per song.
    private struct BesideKey: Hashable { var line: Int, fingerprint: Int, count: Int, first: String }
    private var besides: [BesideKey: [TimedWordKey: String]] = [:]
    /// A rolling line's readings by the words it is set in, worked out once a line.
    func beside(_ line: Int, fingerprint: Int, reading: [SungCaption.Word], build: () -> [TimedWordKey: String]) -> [TimedWordKey: String] {
        let key = BesideKey(line: line, fingerprint: fingerprint, count: reading.count, first: reading.first?.text ?? "")
        if let known = besides[key] { return known }
        if besides.count > 24 { besides.removeAll(keepingCapacity: true) }
        let value = build()
        besides[key] = value
        return value
    }

    private var leadingLines: (fingerprint: Int, count: Int, lines: [LyricsFetcher.Line], backing: Bool)?
    private func backed(_ lines: [LyricsFetcher.Line], _ fingerprint: Int) -> (lines: [LyricsFetcher.Line], backing: Bool) {
        if let known = leadingLines, known.fingerprint == fingerprint, known.count == lines.count { return (known.lines, known.backing) }
        let led = BackingVocals.leading(lines), backing = led.contains { $0.wordTimed && !$0.isInstrumental && $0.text.contains { "(（".contains($0) } && !BackingVocals.split($0.words, glue: []).backing.isEmpty }
        leadingLines = (fingerprint, lines.count, led, backing)
        return (led, backing)
    }
    func leading(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> [LyricsFetcher.Line] { backed(lines, fingerprint).lines }
    /// Whether anything in the song answers the lead.
    func hasBacking(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> Bool { backed(lines, fingerprint).backing }

    private struct ReadingLineKey: Hashable { var line: Int, fingerprint: Int, readings: Int, lifts: Bool }
    private var readingLines: [ReadingLineKey: [SungCaption.Word]] = [:]
    func readingLine(_ line: Int, fingerprint: Int, readings: [LyricsFetcher.Word], lifts: Bool, build: () -> [SungCaption.Word]) -> [SungCaption.Word] {
        var hasher = Hasher()
        for reading in readings { hasher.combine(reading.text); hasher.combine(reading.start) }
        let key = ReadingLineKey(line: line, fingerprint: fingerprint, readings: hasher.finalize(), lifts: lifts)
        if let known = readingLines[key] { return known }
        if readingLines.count > 24 { readingLines.removeAll(keepingCapacity: true) }
        let value = build()
        readingLines[key] = value
        return value
    }

    func hasTranslations(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> Bool {
        if translationsFingerprint != fingerprint {
            translations = lines.contains { !($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
            translationsFingerprint = fingerprint
        }
        return translations
    }

    /// How long the song's longest translation is, in letters (one of a script written without spaces for two).
    func translationLength(_ lines: [LyricsFetcher.Line], _ made: [Int: String], fingerprint: Int) -> CGFloat {
        if let longest, longest.fingerprint == fingerprint, longest.made == made.count { return longest.length }
        func length(_ text: String) -> Int { text.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 2 : 1) } }
        let most = (lines.compactMap(\.translation) + made.values).map(length).max() ?? 0
        longest = (fingerprint, made.count, CGFloat(most)); return CGFloat(most)
    }
    private var longest: (fingerprint: Int, made: Int, length: CGFloat)?

    private var glueFingerprint = 0
    /// By line and parting: a layout may ask for a line both parted and whole.
    private var glues: [GlueKey: (words: Int, value: [Bool])] = [:]
    private struct GlueKey: Hashable { var line: Int; var parting: LyricLayer.GlueParting }

    /// Keyed by the words themselves: comparing only the first word reused
    /// one display mode's grouping in the other whenever a line began with
    /// a word that has no reading ("Baby 夢ならば").
    func glue(line: Int, fingerprint: Int, words: [LyricsFetcher.Word],
              parting: LyricLayer.GlueParting = .none, build: () -> [Bool]) -> [Bool] {
        if fingerprint != glueFingerprint { glues.removeAll(); glueFingerprint = fingerprint }
        var hasher = Hasher()
        hasher.combine(Self.signature(words))
        let signature = hasher.finalize()
        let key = GlueKey(line: line, parting: parting)
        if let hit = glues[key], hit.words == signature { return hit.value }
        let value = build()
        if glues.count > 48 { glues.removeAll() }
        glues[key] = (signature, value)
        return value
    }

    private var indices: [(fingerprint: Int, index: LyricLineIndex)] = []
    private var runs: [Int: LyricPhraseRuns] = [:]
    private(set) var phraseRunBuilds = 0

    /// A scene's phrase runs (`LyricPhraseRuns`), worked out once per song,
    /// never per frame. Two scenes cross-fading each keep theirs.
    /// How fast the clock is that a scene's lines are timed by, by its fingerprint.
    var tempos: [Int: Double] = [:] { didSet { if tempos.count > 64 { tempos = oldValue.filter { runs[$0.key] != nil } } } }
    private var pacedSongs: [LyricTempo.Song] = []
    /// A song as a layout has it that plays at `speed`, worked out once. (Of the one playing and those on their way out.)
    func paced(_ lines: [LyricsFetcher.Line], romanized: [Int: [LyricsFetcher.Word]], speed: Double) -> LyricTempo.Song {
        guard speed != 1 else { return LyricTempo.Song(lines, romanized: romanized, speed: 1) }
        if let known = pacedSongs.first(where: { $0.isOf(lines, romanized, speed) }) { return known }
        let song = LyricTempo.Song(lines, romanized: romanized, speed: speed)
        pacedSongs = [song] + pacedSongs.prefix(3)
        return song
    }

    func phraseRuns(for lines: [LyricsFetcher.Line], fingerprint: Int) -> LyricPhraseRuns {
        if let hit = runs[fingerprint], hit.lines.count == lines.count { return hit }
        let value = LyricPhraseRuns(lines: lines, tempo: tempos[fingerprint] ?? 1)
        if runs.count > 4 { runs.removeAll() }
        runs[fingerprint] = value
        phraseRunBuilds += 1
        return value
    }

    private struct PosterKey: Hashable { var line: Int, fingerprint: Int, words: Int, lifts: Bool, sets: Int, seed: Int, place: PosterPlace?, readings: Int }
    private var posterLines: [PosterKey: PosterLine?] = [:]
    /// A neighbouring line for the layouts of moving type, worked out once.
    func posterLine(_ line: Int, fingerprint: Int, words: [LyricsFetcher.Word], lifts: Bool, sets: Int = 0, seed: Int = 0, place: PosterPlace? = nil, readings: [LyricsFetcher.Word]? = nil, build: () -> PosterLine?) -> PosterLine? {
        let key = PosterKey(line: line, fingerprint: fingerprint, words: Self.signature(words), lifts: lifts, sets: sets, seed: seed, place: place, readings: readings.map(Self.signature) ?? 0)
        if let known = posterLines[key] { return known }
        // (A break in a mix has thirty lines about it, and while one song gives way to the next there are two.)
        if posterLines.count > 160 { posterLines.removeAll(keepingCapacity: true) }
        let value = build()
        posterLines[key] = .some(value)
        return value
    }

    private struct AroundKey: Hashable { var before: Int, after: Int, fingerprint: Int, mix: String, reads: Bool }
    private var arounds: [AroundKey: [PosterLine]] = [:]
    /// The lines round a break, gathered once. (Of two songs, while one gives way to the next.)
    func around(_ before: Int, _ after: Int, fingerprint: Int, mix: String, reads: Bool, build: () -> [PosterLine]) -> [PosterLine] {
        let key = AroundKey(before: before, after: after, fingerprint: fingerprint, mix: mix, reads: reads)
        if let known = arounds[key] { return known }
        if arounds.count > 3 { arounds.removeAll(keepingCapacity: true) }
        let lines = build(); arounds[key] = lines
        return lines
    }

    private var repeated: [Int: Set<Int>] = [:]
    /// The song dealt out by a mix, worked out once.
    func mixPlan(_ mix: LyricMix, song: LyricRests.Song, lines: [LyricsFetcher.Line], fingerprint: Int, seed: Int) -> LyricMixPlan {
        if let known = mixed, known.fingerprint == fingerprint, known.seed == seed, known.plan.mix == mix.id { return known.plan }
        let plan = LyricMixPlan.make(mix, lines: lines, seed: seed).woven(song)
        woven = woven.set { plan.layout(at: $0) ?? .swell }
        mixed = (fingerprint, seed, plan)
        return plan
    }
    private var mixed: (fingerprint: Int, seed: Int, plan: LyricMixPlan)?
    /// The one the song playing is dealt out by.
    var playing: LyricMixPlan?
    /// Where the song playing goes on to another part, with no mix: a bold layout whips over to it.
    var whips: Set<Int> = []
    /// The lines that begin another part than the one before (`SongParts`), worked out once.
    func partings(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> Set<Int> {
        if let parted, parted.fingerprint == fingerprint { return parted.rows }
        // (After a break that the layout draws, that brings the line.)
        let rows = SongParts.begin(lines).filter { row in
            guard let last = lines[..<row].lastIndex(where: SongParts.sung) else { return true }
            return (LyricPhraseRuns.firstOnset(of: lines[row]) ?? lines[row].start) - max(lines[last].start + 1.5, SongParts.ended(lines[last])) < 1.34
        }
        parted = (fingerprint, rows)
        return rows
    }
    private var parted: (fingerprint: Int, rows: Set<Int>)?
    /// The mix matched to the song playing.
    var matched: (track: Int, mix: String)?

    /// The lines a song sings more than once, as Text messages finds its
    /// chorus (`TextThread.sides`).
    func repeats(_ lines: [LyricsFetcher.Line], fingerprint: Int) -> Set<Int> {
        if let known = repeated[fingerprint] { return known }
        var rows: [String: [Int]] = [:]
        for row in lines.indices where !lines[row].isInstrumental && lines[row].credit != true && !lines[row].words.isEmpty && !lines[row].isRest {
            rows[TextThread.normalised(lines[row].text), default: []].append(row)
        }
        if repeated.count > 4 { repeated.removeAll() }
        let value = Set(rows.values.filter { $0.count > 1 }.joined())
        repeated[fingerprint] = value
        return value
    }

    /// A scene's line index, built once. (Of three: the song playing, and two that may be on their way out.)
    func lineIndex(for lines: [LyricsFetcher.Line], fingerprint: Int) -> LyricLineIndex {
        if let known = indices.first(where: { $0.fingerprint == fingerprint }) { return known.index }
        let index = LyricLineIndex(lines: lines)
        indices.insert((fingerprint, index), at: 0)
        if indices.count > 3 { indices.removeLast() }
        return index
    }

    private struct SongKey: Equatable { var lines: Int, windows: Int, heard: Double, duration: Double, rests: Bool, own: LyricComposition? }
    private var songKey: SongKey?
    /// The song playing with its breaks in it (`LyricRests`), worked out once.
    private(set) var woven = LyricRests.Song.plain([])
    /// `own`: the layout it is all in; nil in a mix, whose plan says for each line (`mixPlan`).
    func song(_ lines: [LyricsFetcher.Line], windows: [VCVocalWindow], duration: Double, rests: Bool, own: LyricComposition?) -> LyricRests.Song {
        let key = SongKey(lines: LyricSceneKey.fingerprint(lines, plain: []), windows: windows.count, heard: windows.reduce(0) { $0 + $1.end }, duration: rests ? duration : 0, rests: rests, own: own)
        if songKey != key {
            songKey = key; mixed = nil; runs.removeAll(); woven = rests ? LyricRests.woven(lines, windows: windows, duration: duration) : .plain(lines)
            if let own { woven = woven.set { _ in own } }
        }
        return woven
    }

    let director = LyricInkDirector()

    func ink(_ inputs: LyricInkDirector.Inputs, wall: Double) -> LyricInk {
        lastInk = director.ink(inputs, wall: wall)
        return lastInk
    }
    /// The ink of this frame.
    private(set) var lastInk = LyricInk()

    private var accentKey: Color?
    private var accentLab: OKLab?

    /// The album accent in OKLab, converted once per accent.
    /// When Book's action words around now move: every frame is drawn then.
    var bookActing: [ClosedRange<Double>] = []
    /// How far into its song Book's page came (`BookPage.arriving`).
    var bookLate = 0.0
    /// The ground drawn in this frame (`PosterGroundLayer`), and how bright
    /// it is where a translation or the title lies on it.
    private(set) var ground: (style: LyricComposition, ground: PosterGround)?
    /// The paint all of the song is on, where it is (`PosterBase`).
    private(set) var base: PosterBase?
    var groundTone: Double? { didSet { if groundTone == nil { ground = nil; base = nil } } }
    func lie(on base: PosterBase?) {
        guard let base else { return }
        self.base = base
        if ground == nil { groundTone = Perceptual.luminance(base.under) }
    }
    func stand(on ground: PosterGround?, _ style: LyricComposition) {
        guard let ground, ground.here > 0.5 else { return }
        self.ground = (style, ground)
        groundTone = Perceptual.luminance(style.groundUnder(ground.line.seed, ground.paints))
    }

    /// The highlighters for Book, from the wallpaper's colours, kept while
    /// they stay the same.
    func bookPastels(_ wallpaper: [SIMD3<Float>]) -> [OKLab] {
        if wallpaper != pastelKey || pastels.isEmpty {
            pastelKey = wallpaper
            pastels = BookHighlight.pastels(from: wallpaper)
        }
        return pastels
    }
    private var pastelKey: [SIMD3<Float>] = []
    private var pastels: [OKLab] = []

    func oklab(_ colour: Color) -> OKLab? {
        if colour != accentKey {
            accentKey = colour
            accentLab = NSColor(colour).usingColorSpace(.sRGB).map {
                Perceptual.oklab(sRGB: SIMD3(Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)))
            }
        }
        return accentLab
    }

    private var shownTrack: Int?
    private var shownKind: LyricSceneKey.Kind?
    /// Wall time the current song's lyrics started loading, while they are.
    private(set) var loadingSince: Double?

    /// The scene kind to show for `kind` on this frame (see
    /// `LyricLayer.sceneKey`), and when loading began.
    func shown(_ kind: LyricSceneKey.Kind, track: Int, wall: Double) -> (kind: LyricSceneKey.Kind, loadingSince: Double?) {
        if track != shownTrack { shownTrack = track; shownKind = nil; loadingSince = nil }
        var kind = kind
        if kind == .loading, shownKind == .missing { kind = .missing }
        if kind == .loading {
            if loadingSince == nil || wall < (loadingSince ?? wall) - 1 { loadingSince = wall }
        } else {
            loadingSince = nil
        }
        shownKind = kind
        return (kind, loadingSince)
    }

    private var refused: PlayerKind?
    private var refusedAt: Date?

    /// When `player` was first seen refused (nil while none is), so the
    /// notice saying so holds and fades like the others.
    func refusedSince(_ player: PlayerKind?, now: Date) -> Date? {
        if player != refused {
            refused = player
            refusedAt = player == nil ? nil : now
        }
        return refusedAt
    }

    private var energy = VCFollower()
    private var energyWall: Double?
    private var dotsFollower = InterludeDots.AudioFollower()

    /// The break drawn in the frame before (`PosterRest`): a ground is drawn first and goes by it.
    var rest: PosterRest?
    private var ear = PosterRest.Ear()
    /// The spectrum as a break's layout has it; nil when audio capture is off.
    func hear(wall: Double) -> PosterRest.Ear? {
        guard AudioReactiveController.shared.drivesVisuals else { return nil }
        let sound = VisualizerAudio.shared.latest()
        ear.hear(sound.bands, level: Double(sound.level), beat: Double(sound.beat), wall: wall)
        return ear
    }

    /// The music for the interlude dots, while a break is on screen: level
    /// and onsets with a 60 ms attack and 250 ms release. Nil when audio
    /// capture is off. Only stepped while the dots are drawn, so nothing
    /// runs outside a break.
    func dotsAudio(wall: Double) -> InterludeDots.Audio? {
        let audio = AudioReactiveController.shared
        guard audio.drivesVisuals else { return nil }
        let target = InterludeDots.targets(rms: audio.levels.rms, bass: audio.levels.bass, pulse: audio.levels.pulse)
        return dotsFollower.step(level: target.level, onset: target.onset, wall: wall)
    }

    /// Live loudness when the visualiser is capturing audio, smoothed so it
    /// can only ever ease the motion rather than jolt it. Zero otherwise.
    func liveEnergy(wall: Double) -> Double {
        let audio = AudioReactiveController.shared
        let target = audio.drivesVisuals ? min(1, max(0, audio.levels.rms * 2.6 + audio.levels.bass * 0.8)) : 0
        let dt = energyWall.map { wall - $0 } ?? 0
        // Later than the last frame, or the system clock stepped back.
        if dt > 0 || dt < -1 || energyWall == nil {
            energyWall = wall
            return min(1, max(0, vc_follow(&energy, target, max(0, dt), 0.18, 2.5)))
        }
        return min(1, max(0, energy.value))
    }
}

/// How far through unsynced lyrics the scroll is. They carry no timing, so
/// the block moves evenly with the song: holding for an intro, reaching the
/// end shortly before the song does. Continuous, so it never jumps.
enum PlainLyricsScroll {
    /// Nil with Reduce Motion: the block is fitted and held still instead.
    static func progress(time: Double, duration: Double, reduceMotion: Bool) -> Double? {
        reduceMotion ? nil : progress(time: time, duration: duration)
    }

    static func progress(time: Double, duration: Double) -> Double {
        guard duration > 30, time.isFinite else { return 0 }
        let lead = min(12, duration * 0.08), tail = min(20, duration * 0.12)
        return Easing.smoothstep((time - lead) / max(1, duration - lead - tail))
    }
}

/// How fast the lyric clock needs to run. Reported by the layer each frame;
/// published only when it changes, after the frame, so it never interrupts
/// the update that measured it.
@MainActor
final class LyricPace: ObservableObject {
    enum Level: Equatable {
        /// Something is entering, being sung, swelling or leaving.
        case active
        /// Words come in and are sung, but nothing travels across the
        /// stage: Book between its camera's moves. 30 frames a second.
        case steady
        /// Only slow motion: the interlude dots, drifting colour,
        /// scrolling unsynced lyrics.
        case ambient
        /// Nothing visible changes beyond the slow float.
        case still
        /// Playback is paused: the words and their float follow the song's
        /// position, so nothing moves, but a seek in the player still
        /// changes the line. Looked at twice a second.
        case waiting
        /// Nothing on the stage can change until an input does: the
        /// notices have gone, the lyrics are hidden, or there is nothing to
        /// show. The clock stops; any input change rebuilds the layer, which
        /// reports a new level and starts it again.
        case resting
    }
    @Published private(set) var level: Level = .active
    private var pending: Level?
    private var lastWall = -Double.infinity

    /// The newest report wins: one waiting to be published is replaced, not
    /// kept. Holding on to the first of two reports in one turn (a scene
    /// changing as a notice finishes) could publish `.resting` after an
    /// `.active` -- and a resting clock draws no frame that would correct it.
    func report(_ next: Level) {
        if next == .active { QuietMoment.shared.moves() }
        guard next != (pending ?? level) else { return }
        let scheduled = pending != nil
        pending = next
        guard !scheduled else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let pending = self.pending else { return }
            self.pending = nil
            if pending != self.level { self.level = pending }
        }
    }

    /// Whether the clock is stopped.
    var rests: Bool { level == .resting }

    /// The frame interval for `level`, never faster than `full`.
    func interval(full: Double) -> Double {
        switch level {
        case .active: return full
        case .steady: return max(full, 1.0 / 30)
        case .ambient: return max(full, 1.0 / 24)
        case .still: return max(full, 1.0 / 12)
        case .waiting: return max(full, 0.5)
        case .resting: return max(full, 1)
        }
    }

    /// How far behind the real time a frame may be drawn.
    static let staleness = 0.05

    /// The wall time to draw a frame at. A tick is drawn at its own date,
    /// so frames step evenly. But a rebuild between ticks -- any input
    /// changing -- is handed the date of the last tick: up to half a second
    /// old while paused, hours while resting. A cross-fade or a hide it
    /// started would begin in the past and be mostly over by the next
    /// frame, so such a frame is drawn at the real time, give or take
    /// `staleness`.
    ///
    /// Never earlier than a frame already drawn, as a rebuild and the next
    /// tick can arrive slightly out of order -- unless the system clock
    /// stepped back (set by hand, or corrected): then the frames follow it,
    /// rather than every fade and note holding still until the old time
    /// comes round again.
    func wall(_ date: Double) -> Double {
        let now = max(date, Date().timeIntervalSinceReferenceDate - Self.staleness)
        if now < lastWall - 1 { lastWall = now }
        lastWall = max(lastWall, now)
        return lastWall
    }

    /// What the clock needs on a frame where no word is being sung.
    struct Quiet: Equatable {
        var kind: LyricSceneKey.Kind
        /// How shown the lyrics are (hiding fades them out).
        var shown: Double
        /// Where that is heading: 1 while the lyrics are shown or coming
        /// back, 0 while they are hidden or going.
        var target: Double
        var playing: Bool
        /// Colour that changes by itself: drifting, music reactive, or
        /// still easing towards a new colour.
        var colourMoves: Bool
        var noLyrics: Settings.NoLyricsBehaviour
        /// Seconds since the idle or "lyrics unavailable" notice went up.
        var noticeAge: TimeInterval?
        /// Unsynced lyrics scroll through the song (not with Reduce Motion).
        var scrolls = false
    }

    /// The level for a quiet frame, or nil while a song is being sung: its
    /// words decide then. Notices hold still, fade on every frame and then
    /// need nothing; hidden lyrics and an empty stage need nothing; paused
    /// lyrics only wait for a seek unless their colour moves.
    static func quietLevel(_ quiet: Quiet, timing: LyricStagePresence.Timing) -> Level? {
        // Only hidden lyrics that have finished fading out rest. Shown again,
        // their first frame -- a millisecond into the fade, presence still
        // about a millionth -- must start the clock, or nothing would ever
        // draw the rest of the fade: Settings and mirroring show the lyrics
        // without anything else changing on the stage.
        if quiet.target <= 0, quiet.shown <= 0.001 { return .resting }
        if abs(quiet.shown - quiet.target) > 0.001 { return .active }
        switch quiet.kind {
        case .idle:
            return notice(age: quiet.noticeAge, hold: timing.idleHold, fade: timing.noticeFade, arrival: 0.6,
                          colourMoves: quiet.colourMoves)
        case .missing:
            switch quiet.noLyrics {
            case .nothing: return .resting
            // The title and artist are set in the text colour, which may
            // still be drifting or easing to a new cover.
            case .trackName: return quiet.colourMoves ? .ambient : .resting
            case .notice:
                return notice(age: quiet.noticeAge, hold: timing.noticeHold, fade: timing.noticeFade,
                              colourMoves: quiet.colourMoves)
            }
        case .loading:
            return .still
        case .plain:
            // The block scrolls about a pixel a second: at 24 fps it moved
            // in visible steps of most of a pixel, so it gets every frame.
            if quiet.playing && quiet.scrolls { return .active }
            return quiet.playing || quiet.colourMoves ? .ambient : .waiting
        case .synced:
            guard !quiet.playing else { return nil }
            return quiet.colourMoves ? .ambient : .waiting
        }
    }

    /// A notice that arrives, holds for `hold` seconds and fades over
    /// `fade`: every frame while it moves, few while it holds (more if its
    /// colour moves), none once it has gone or if it never went up.
    static func notice(age: TimeInterval?, hold: TimeInterval, fade: TimeInterval,
                       arrival: TimeInterval = 0, colourMoves: Bool = false) -> Level {
        guard let age, age < hold + fade + 0.05 else { return .resting }
        if age < arrival || age >= hold - 0.1 { return .active }
        return colourMoves ? .ambient : .still
    }
}

/// The lyrics on their own frame clock.
///
/// They used to share the background's: every wallpaper frame rebuilt and
/// re-diffed the whole lyric tree on every display, whether or not a word
/// moved. Here the stage compares equal across background frames, so they
/// pass it by, and its own clock runs at the display rate only while words
/// are entering, being sung or leaving -- 24 fps in a break with only slow
/// drift, 12 when nothing changes but the float, twice a second while the
/// song is paused, and not at all once nothing on the stage can change
/// (nothing playing, no lyrics, hidden lyrics) until an input does.
/// Where a lyric stage draws the song's title card.
enum LyricTitleMode: Equatable {
    /// With the lyrics, as the desktop does.
    case inline
    /// Not at all: the floating lyrics, whose card has a window of its own.
    case none
    /// Only the card, filling the stage: that window
    /// (`FloatingTitleCardView`). No lyrics are drawn.
    case only
}

struct LyricStage: View, Equatable {
    let size: CGSize
    let mood: TrackMood
    let accent: Color
    let trackSeed: Int
    let palette: [SIMD3<Float>]
    /// How nearly the cover is grey (`ColorExtractor.varied`).
    var plain = 0.0
    /// The wallpaper's frame interval: the fastest the lyrics will run.
    let interval: Double
    let paused: Bool
    /// What the wallpaper measured behind the stage, for a picture (see
    /// `LyricBackdrop`); nil for generated wallpapers or until it is known.
    var backdrop: Double? = nil
    /// What a generated wallpaper measured of the frame it drew behind the
    /// stage (`StageMeter`); nil for pictures and videos, or until known.
    var drawnBackdrop: Double? = nil
    /// The display this stage is on: a drag on that display's seek bar
    /// previews its lyric here (`ScrubPreview`). Nil for previews elsewhere.
    var displayID: CGDirectDisplayID? = nil
    /// The floating lyrics' text size; nil follows the screen's size.
    var textSize: CGFloat? = nil
    /// Where the song's title card is drawn.
    var titleMode = LyricTitleMode.inline
    /// The card is kept for the whole song whatever Song title says: the
    /// floating card, with the floating lyrics turned off.
    var titleStays = false
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @ObservedObject private var lyricsVM = LyricsViewModel.shared
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var songOffsets = SongOffsets.shared
    @ObservedObject private var scrubPreview = ScrubPreview.shared
    @StateObject private var pace = LyricPace()
    @Environment(\.textThreadDocked) private var threadDocked

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.size == rhs.size && lhs.mood == rhs.mood && lhs.accent == rhs.accent && lhs.trackSeed == rhs.trackSeed
            && lhs.palette == rhs.palette && lhs.plain == rhs.plain && lhs.interval == rhs.interval && lhs.paused == rhs.paused
            && lhs.backdrop == rhs.backdrop && lhs.drawnBackdrop == rhs.drawnBackdrop && lhs.displayID == rhs.displayID && lhs.textSize == rhs.textSize
            && lhs.titleMode == rhs.titleMode && lhs.titleStays == rhs.titleStays
    }

    var body: some View {
        let layout = LyricViewportMetrics(size: size, textSize: textSize)
        let previewed = scrubPreview.songTime(on: displayID)
        let _ = SurfaceKeeper.shared.drew()
        FrameTimeline(interval: previewed == nil ? pace.interval(full: interval) : interval,
                      paused: paused || (pace.rests && previewed == nil),
                      // (Paused, only a seek is waited for; playing, there is a card that stays as it is.)
                      sees: pace.level == .waiting && previewed == nil ? { [nowPlaying] in nowPlaying.isPlaying ? -1 : nowPlaying.playbackTime() } : nil) { timeline in
            let now = pace.wall(timeline.date.timeIntervalSinceReferenceDate)
            let offsets = settings.lyricOffset + songOffsets.offset(for: lyricsVM.currentQuery)
            // Smoothed so Music's periodic re-anchoring bends the pace
            // instead of jumping every word mid-animation. A scrub preview
            // follows the hand directly.
            let time = previewed.map { $0 + offsets } ?? LyricClock.shared.time(wall: now,
                raw: nowPlaying.playbackTime() + offsets,
                playing: nowPlaying.isPlaying)
            // The chat screen's thread fills its chat, laid out as a chat
            // app lays out a conversation (`TextThread.dock`).
            let stage = threadDocked ? size : layout.stageSize
            LyricLayer(time: time, baseSize: layout.baseSize, maxWidth: stage.width,
                       maxHeight: stage.height, mood: mood, accent: accent, trackSeed: trackSeed,
                       wall: now, palette: palette, plain: plain, measuredBackdrop: backdrop, drawnBackdrop: drawnBackdrop, animating: !paused, pace: pace,
                       titleMode: titleMode, titleStays: titleStays)
                // (The floating lyrics' stage all but fills its window.)
                .environment(\.lyricStageReach, threadDocked || textSize != nil ? .zero
                    : CGSize(width: max(0, (size.width - stage.width) / 2), height: max(0, (size.height - stage.height) / 2)))
        }
    }
}

/// A shortcut's confirmation on the wallpaper (`LunalyrExtras.post`): rises
/// in, holds, fades, whether or not the lyrics are showing. Drawn over the
/// lyric stage but outside the player's hover blur, so it stays sharp while
/// the player is up, and on a clock of its own that runs only for the
/// note's life, so the lyric stage need not speed up for it and a paused
/// wallpaper ("Wallpaper paused" itself) still shows it. A note the action
/// HUD already showed is left out: it would be the same words twice.
struct WallpaperNoteLayer: View, Equatable {
    let size: CGSize
    let mood: TrackMood
    /// The wallpaper's frame interval.
    let interval: Double
    @ObservedObject private var extras = LunalyrExtras.shared
    @StateObject private var notes = LyricNoteHolder()

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.size == rhs.size && lhs.mood == rhs.mood && lhs.interval == rhs.interval
    }

    /// The note the wallpaper draws, if any: not one the HUD showed.
    static func drawn(_ note: LunalyrExtras.Note?) -> LunalyrExtras.Note? {
        guard let note, !note.inHUD else { return nil }
        return note
    }

    var body: some View {
        let now = Date().timeIntervalSinceReferenceDate
        if let note = Self.drawn(extras.note), now - note.at < WallpaperMotion.toastLife {
            let layout = LyricViewportMetrics(size: size)
            FrameTimeline(interval: max(1.0 / 120, interval), until: note.at + WallpaperMotion.toastLife) { timeline in
                LyricNoteView(note: note, chain: notes.memory.observe(note),
                              wall: timeline.date.timeIntervalSinceReferenceDate, baseSize: layout.baseSize,
                              maxHeight: layout.stageSize.height, mood: mood)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
        }
    }
}

/// A shortcut's confirmation on the wallpaper: rises in, holds, fades.
/// A note replacing one that is still well shown keeps the capsule up and
/// cross-fades only its words (`LyricNoteMemory`), so repeating a shortcut
/// does not blink it.
struct LyricNoteView: View {
    let note: LunalyrExtras.Note
    let chain: LyricNoteMemory.Chain
    let wall: Double
    let baseSize: CGFloat
    let maxHeight: CGFloat
    let mood: TrackMood
    @SurfaceStyle private var style
    private var settings: Settings { style.settings }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0...1 capsule presence for `note`, `chain` as observed, at `wall`.
    static func presence(_ note: LunalyrExtras.Note, chain: LyricNoteMemory.Chain, wall: Double) -> Double {
        let age = wall - note.at
        guard age >= 0, age < WallpaperMotion.toastLife else { return 0 }
        return vc_settle(wall - chain.capsuleSince, WallpaperMotion.toastIn)
            * (1 - vc_settle(age - WallpaperMotion.toastOutAt, WallpaperMotion.toastOut))
    }

    /// 0...1: how far the words have changed to `note`'s.
    static func swap(_ note: LunalyrExtras.Note, chain: LyricNoteMemory.Chain, wall: Double) -> Double {
        chain.previous == nil ? 1 : Easing.smoothstep((wall - note.at) / 0.2)
    }

    var body: some View {
        let shown = Self.presence(note, chain: chain, wall: wall)
        if shown > 0.001 {
            let swap = Self.swap(note, chain: chain, wall: wall)
            ZStack {
                if let previous = chain.previous, swap < 1 {
                    label(previous).opacity(1 - swap)
                }
                label(note).opacity(swap)
            }
            .padding(.horizontal, baseSize * 0.34)
            .padding(.vertical, baseSize * 0.16)
            .background(Capsule().fill(.black.opacity(0.42)))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 3)
            .opacity(shown)
            .offset(y: reduceMotion ? 0 : (1 - shown) * baseSize * 0.25)
            .padding(.bottom, max(24, maxHeight * 0.09))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(note.text)
        }
    }

    private func label(_ note: LunalyrExtras.Note) -> some View {
        Label(note.text, systemImage: note.symbol)
            .font(settings.uiFont(size: max(13, baseSize * 0.26), bold: true, mood: mood))
            .foregroundStyle(.white)
            .fixedSize()
    }
}

/// Which notes follow on from one another (see `LyricNoteView`). Never
/// publishes; consulted while the frame is built.
final class LyricNoteMemory {
    struct Chain: Equatable {
        /// When the capsule began to rise.
        var capsuleSince: Double
        /// The note whose words are giving way to the current one's.
        var previous: LunalyrExtras.Note?
    }
    private var current: LunalyrExtras.Note?
    private var chain = Chain(capsuleSince: -.infinity)

    func observe(_ note: LunalyrExtras.Note) -> Chain {
        guard note != current else { return chain }
        if let current, LyricNoteView.presence(current, chain: chain, wall: note.at) > 0.5 {
            chain = Chain(capsuleSince: chain.capsuleSince, previous: current)
        } else {
            chain = Chain(capsuleSince: note.at, previous: nil)
        }
        current = note
        return chain
    }
}

/// Holds a `LyricNoteMemory` across a view's rebuilds.
final class LyricNoteHolder: ObservableObject {
    let memory = LyricNoteMemory()
}

/// A held line moving aside for the lines that started under it (see
/// `LyricLayer.heldShift`): smaller, and -- placed by `LyricLineStack` --
/// above them. `travel` is nil for a line that is not held.
struct HeldLineShift: ViewModifier {
    let travel: Double?

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 - LyricLineStack.heldShrink * CGFloat(travel ?? 0))
            .layoutValue(key: LyricLineStack.HeldKey.self, value: travel)
    }
}

/// The lines on a stage, each centred on it as a `ZStack` would -- except
/// a held line (a duet part or ad-lib still being sung after the next line
/// started), which rises clear above the lines in the middle, by their
/// measured, fitted height, as far as the top of the stage allows. Lifted
/// by a fixed share of the stage, it sat over any line taller than that
/// share, as a constellation fitted to most of the stage can be.
struct LyricLineStack: Layout {
    /// How a line is fitted to the stage (`FittedLyricStage`).
    struct Fit: Equatable {
        var available: CGSize
        var userScale: CGFloat
        var neutral: CGFloat

        func scale(for size: CGSize) -> CGFloat {
            LyricStageFit.presentationScale(content: size, available: available, userScale: userScale, neutral: neutral)
        }
    }

    /// A drawn line: how it is fitted, and how present it is in the middle
    /// of the stage (its entrance and exit, 0...1). A preview, which shows
    /// only its first word, has none: it never pushes a held line about.
    struct Line: Equatable {
        var fit: Fit
        var presence: Double?
        /// How far above the stage's foot the line's own foot (its
        /// translation) keeps, clear of a kept title card
        /// (`LyricLayer.titleFootInset`); 0 for anywhere on the stage.
        var footClearance: CGFloat = 0
        /// How it comes up from under the line before it, if it does.
        var roll: Roll? = nil
    }

    /// A line whose first word waits under the line still being sung, and
    /// comes up into the middle as that one goes: the two move as one, as a
    /// page is scrolled. The word used to wait where it would be sung, which
    /// is where the line before it still stood (the owner, 24 Dec 2026).
    struct Roll: Equatable {
        /// 0 while it waits, 1 in its place.
        var up: Double
        /// How far its first word has faded in.
        var comes: Double
        /// How much of it has to be on the stage as it waits: its first row.
        var peek: CGFloat

        static let duration = 0.44, lead = 0.12

        /// `leaves`: when the line before starts to go; `appears`: when the
        /// first word starts to show; `onset`: when it is sung. Where the
        /// line before is long gone it waits in its own place.
        init(time: Double, leaves: Double, appears: Double, onset: Double, peek: CGFloat) {
            up = Easing.smoothstep((time - min(leaves, onset - Self.lead)) / Self.duration)
            comes = Easing.smoothstep((time - appears) / 0.28)
            self.peek = peek
        }
    }

    struct LineKey: LayoutValueKey {
        static let defaultValue: Line? = nil
    }

    /// 0...1: how far a held line has moved aside; nil for any other.
    struct HeldKey: LayoutValueKey {
        static let defaultValue: Double? = nil
    }

    /// How much smaller a held line is once it has moved aside.
    static let heldShrink: CGFloat = 0.3

    let stageSize: CGSize
    /// Between a held line and the lines below it.
    let gap: CGFloat

    /// One subview as the placement sees it.
    struct Item: Equatable {
        /// The line's size before it is fitted.
        var size: CGSize
        var line: Line?
        var held: Double?
    }

    /// How far a line of height `extent`, centred on a stage of
    /// `stageHeight`, rises so its foot keeps `clearance` above the stage's:
    /// only as far as it reaches into that, and never past the stage's top.
    /// Its fit (`Fit.available`) already keeps it short enough to fit.
    static func footLift(extent: CGFloat, clearance: CGFloat, stageHeight: CGFloat) -> CGFloat {
        guard clearance > 0 else { return 0 }
        return max(0, min(extent / 2 - (stageHeight / 2 - clearance), stageHeight / 2 - extent / 2))
    }

    /// Each subview's vertical offset from the middle of the stage: zero
    /// for all but held lines and lines keeping their foot clear
    /// (`footLift`). Held lines stack upwards, the latest nearest the
    /// middle, above the tallest line there (weighted by how present it is,
    /// so the held line follows lines arriving and leaving instead of
    /// jumping between them), and never past the top of the stage.
    static func offsets(_ items: [Item], stageHeight: CGFloat, gap: CGFloat) -> [CGFloat] {
        func extent(_ item: Item) -> CGFloat {
            guard let line = item.line else { return 0 }
            return item.size.height * line.fit.scale(for: item.size)
        }
        var middle: CGFloat = 0
        var result = [CGFloat](repeating: 0, count: items.count)
        for (index, item) in items.enumerated() {
            guard let line = item.line else { continue }
            let lift = footLift(extent: extent(item), clearance: line.footClearance, stageHeight: stageHeight)
            result[index] = -lift
            guard item.held == nil, let presence = line.presence else { continue }
            middle = max(middle, (extent(item) / 2 + lift) * CGFloat(min(1, max(0, presence))))
        }
        for (index, item) in items.enumerated() {
            guard let line = item.line, let roll = line.roll,
                  let before = items[..<index].lastIndex(where: { $0.line != nil && ($0.held ?? 0) <= 0 }) else { continue }
            let half = extent(items[before]) / 2, apart = half + gap + extent(item) / 2
            // Where the line before leaves too little room under it, it
            // makes some by moving up, no further than the stage's top.
            let room = max(0, min(half + gap + roll.peek - stageHeight / 2, stageHeight / 2 - half))
            let up = CGFloat(roll.up), comes = CGFloat(roll.comes)
            result[index] += (apart - room * comes) * (1 - up)
            for earlier in 0...before where items[earlier].line != nil && (items[earlier].held ?? 0) <= 0 {
                result[earlier] -= (apart * up + room * (1 - up)) * comes
            }
        }
        var top = -middle
        for index in items.indices.reversed() {
            guard let travel = items[index].held, travel > 0, items[index].line != nil else { continue }
            let amount = CGFloat(min(1, travel))
            let half = extent(items[index]) * (1 - heldShrink * amount) / 2
            let target = max(-stageHeight / 2 + half, top - gap - half)
            // From where it was as the current line (lifted, if it was).
            result[index] = result[index] * (1 - amount) + min(0, target) * amount
            top = result[index] - half
        }
        return result
    }

    private func lineProposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: min(stageSize.width, proposal.width ?? stageSize.width), height: proposal.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var size = CGSize.zero
        for subview in subviews {
            let line = subview[LineKey.self] != nil
            let measured = subview.sizeThatFits(line ? lineProposal(proposal) : proposal)
            // A line takes the stage's width, as its frame did.
            let width = line ? max(measured.width, lineProposal(proposal).width ?? measured.width) : measured.width
            size = CGSize(width: max(size.width, width), height: max(size.height, measured.height))
        }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let lines = lineProposal(proposal)
        let items = subviews.map { subview -> Item in
            let line = subview[LineKey.self]
            return Item(size: line == nil ? .zero : subview.sizeThatFits(lines), line: line, held: subview[HeldKey.self])
        }
        let offsets = Self.offsets(items, stageHeight: stageSize.height, gap: gap)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY + offsets[index]), anchor: .center,
                          proposal: items[index].line == nil ? proposal : lines)
        }
        Self.recorder?(items, offsets)
    }

    /// Tests watch what the real layout placed. Never set in the app.
    nonisolated(unsafe) static var recorder: (([Item], [CGFloat]) -> Void)?
}

/// Translations set at the screen's top or bottom edge, handed up by their
/// lines so they arrive and leave with them.
struct EdgeTranslations: PreferenceKey {
    struct Item: Equatable {
        let id: Int
        let text: String
        let top: Bool
        let opacity: Double
        let size: CGFloat
    }
    static let defaultValue: [Item] = []
    static func reduce(value: inout [Item], nextValue: () -> [Item]) { value += nextValue() }

    /// A line's translation's strength in the slot: its own entrance and
    /// exit, the stage's hand-over between word- and line-timed lines
    /// (`LyricLayer.timingHandoffPresence`, which fades the line itself),
    /// and how far the next line has taken the slot over (`handedOn`).
    static func presence(own: Double, handoff: Double, handedOn: Double) -> Double {
        min(1, max(0, own)) * min(1, max(0, handoff)) * (1 - min(1, max(0, handedOn)))
    }

    /// What each edge's slot shows: one translation per line (a held line
    /// drawn twice under Reduce Motion hands the same one up twice), the
    /// latest line's at its own strength, and an earlier line's only as
    /// much as the later ones leave room for -- together never more than
    /// one translation's strength -- so it fades out as they come in
    /// rather than sitting under them. Ordered oldest first.
    static func slot(_ items: [Item]) -> [Item] {
        var strongest: [Int: Item] = [:]
        for item in items where item.opacity > (strongest[item.id]?.opacity ?? -1) { strongest[item.id] = item }
        var shown: [Item] = []
        for top in [true, false] {
            var room = 1.0
            for item in strongest.values.filter({ $0.top == top }).sorted(by: { $0.id > $1.id }) {
                let opacity = min(item.opacity, room)
                room -= opacity
                if opacity > 0.001 {
                    shown.append(Item(id: item.id, text: item.text, top: item.top, opacity: opacity, size: item.size))
                }
            }
        }
        return shown.sorted { $0.id < $1.id }
    }
}

private struct EdgeTranslationsView: View {
    let items: [EdgeTranslations.Item]
    let stageSize: CGSize
    let mood: TrackMood
    let baseSize: CGFloat
    /// How far up from the stage's foot one at the bottom keeps clear of a
    /// kept title card (`LyricLayer.titleFootInset`).
    var footInset: CGFloat = 0
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        // Lines overlapping in a hand-over share the place, cross-fading:
        // one translation each, the later one taking over (`slot`).
        ZStack {
            ForEach(EdgeTranslations.slot(items), id: \.id) { item in
                TranslationLine(text: item.text, font: settings.lyricFont(size: item.size, hero: false, mood: mood),
                                width: stageSize.width * LyricLayer.translationWidth, lines: 2)
                    .opacity(item.opacity)
                    // At the foot, clear of a kept title card (`LyricLayer.titleFootInset`).
                    .padding(item.top ? .top : .bottom, item.top ? baseSize * 0.5 : max(baseSize * 0.5, footInset))
                    .frame(width: stageSize.width, height: stageSize.height, alignment: item.top ? .top : .bottom)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .allowsHitTesting(false)
    }
}

/// A line with its translation (and a whole-line reading) stacked over or
/// under it, as wide as the line itself. A translation wrapped wider than
/// its line reaches past it instead of widening what is fitted to the
/// stage: fitted together, a long translation made the sung words smaller.
struct LineAndTranslations: Layout {
    var spacing: CGFloat

    /// A translation or reading, which may reach past its line.
    struct Spills: LayoutValueKey {
        static let defaultValue = false
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = measure(proposal, subviews)
        return Self.size(of: sizes, spills: subviews.map { $0[Spills.self] }, spacing: spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (subview, size) in zip(subviews, measure(proposal, subviews)) {
            subview.place(at: CGPoint(x: bounds.midX, y: y), anchor: .top, proposal: ProposedViewSize(size))
            y += size.height + spacing
        }
    }

    private func measure(_ proposal: ProposedViewSize, _ subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
    }

    /// As wide as the widest part that is not a translation (all of them,
    /// when every part is one), as tall as all of them stacked.
    static func size(of sizes: [CGSize], spills: [Bool], spacing: CGFloat) -> CGSize {
        guard !sizes.isEmpty else { return .zero }
        let own = zip(sizes, spills).filter { !$0.1 }.map(\.0.width)
        let width = own.max() ?? sizes.map(\.width).max() ?? 0
        let height = sizes.map(\.height).reduce(0, +) + spacing * CGFloat(sizes.count - 1)
        return CGSize(width: width, height: height)
    }
}

/// A line's translation, or a reading of the whole line: the reading
/// colour, centred, under its line. A translation is set in italics, so
/// with a whole-line reading on as well the two never look like two
/// translations.
private struct TranslationLine: View {
    let text: String
    let font: Font
    let width: CGFloat
    /// Kept to the band reserved for it on rolling stages.
    var lines: Int?
    /// A reading of the line rather than a translation: upright.
    var isReading = false
    @Environment(\.lyricInk) private var ink

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(ink.base.aside)
            .lineLimit(lines)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: width)
            .modifier(TranslationSlant(text: isReading ? "" : text))
            .lyricShadow(0.3, radius: 6, y: 2)
    }
}

/// A translation leans, as italics would, so it never reads as a whole-line
/// reading set the same way. A lean rather than `italic()`, which a lyric
/// face without an italic cut ignores; and only in scripts written with
/// italics (Latin, Cyrillic, Greek), never Chinese or Japanese.
struct TranslationSlant: ViewModifier {
    let text: String
    /// About 11 degrees.
    static let lean: CGFloat = 0.2

    static func leans(_ text: String) -> Bool {
        guard let script = TranslationLanguages.dominantScript(of: text) else { return false }
        return [.latin, .cyrillic, .greek].contains(script)
    }

    func body(content: Content) -> some View {
        if Self.leans(text) {
            content.visualEffect { view, geometry in
                // Sheared about its middle, so it stays centred where it was.
                view.transformEffect(CGAffineTransform(a: 1, b: 0, c: -Self.lean, d: 1,
                                                       tx: Self.lean * geometry.size.height / 2, ty: 0))
            }
        } else {
            content
        }
    }
}

/// The backdrop luminance the lyric colours are judged against, when the
/// lyrics are not drawn over the wallpaper (the floating window).
private struct LyricBackdropOverrideKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    var lyricBackdropOverride: Double? {
        get { self[LyricBackdropOverrideKey.self] }
        set { self[LyricBackdropOverrideKey.self] = newValue }
    }
}
