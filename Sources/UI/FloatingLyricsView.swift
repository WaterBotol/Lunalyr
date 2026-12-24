import AppKit
import SwiftUI

/// The album palette the wallpaper last took from the cover, shared with the
/// floating lyrics so the cover is not read twice
/// (`DesktopWallpaperController.currentPalette` publishes it here).
@MainActor
final class FloatingLyricsPalette: ObservableObject {
    static let shared = FloatingLyricsPalette()
    @Published var grid: [SIMD3<Double>] = ColorExtractor.fallbackHSBPalette
}

/// What the floating window's content needs from its controller.
@MainActor
final class FloatingLyricsState: ObservableObject {
    /// The window is on screen: the lyric clock runs.
    @Published var active = false
    /// Edit position: draggable, with a resize grip and Done.
    @Published var editing = false
    /// The see-through margin round the box on every side
    /// (`FloatingFrame.spillMargin`): the lyrics are laid out in the box and
    /// may draw into the margin.
    @Published var margin: CGFloat = 0
}

/// The floating lyrics: the wallpaper's own lyric stage (`LyricStage`, same
/// clock, layouts, colours and readings), on a soft shade instead of a
/// wallpaper, so it reads over any app. No background, video or visualiser.
struct FloatingLyricsView: View {
    @ObservedObject var state: FloatingLyricsState
    @ObservedObject var options: FloatingLyricsOptions = .shared
    /// A drag in edit mode: `resizing` for the corner grip; `ended` once let go.
    var onDrag: (_ resizing: Bool, _ ended: Bool) -> Void = { _, _ in }
    var onDone: () -> Void = {}
    @ObservedObject private var palette = FloatingLyricsPalette.shared
    @ObservedObject private var settings = Settings.shared
    /// This display's wallpaper, which the shade is judged against.
    @SurfaceStyle(.wallpaper) private var wallpaper
    @ObservedObject private var lyricsVM = LyricsViewModel.shared
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { geometry in
            let look = FloatingLyricsLook(grid: palette.grid, track: nowPlaying.current,
                                          wordsPerSecond: lyricsVM.wordsPerSecond)
            let margin = FloatingLyricsFrame<EmptyView>.fittingMargin(state.margin, in: geometry.size)
            let box = CGSize(width: max(0, geometry.size.width - 2 * margin),
                             height: max(0, geometry.size.height - 2 * margin))
            ZStack {
                FloatingLyricsFrame(backdrop: options.backdrop, reduceTransparency: reduceTransparency,
                                    albumAccent: look.albumAccent,
                                    behind: FloatingBackdrop.behind(mode: wallpaper.settings.effectiveBackgroundMode,
                                                                    scrim: wallpaper.settings.scrimStrength,
                                                                    videoDim: wallpaper.settings.musicVideoDim),
                                    margin: margin) {
                    // Laid out in the box; drawn wherever it reaches.
                    LyricStage(size: box, mood: look.mood, accent: look.accent, trackSeed: look.seed,
                               palette: look.cover.artworkStops, interval: settings.lyricInterval,
                               paused: !state.active, textSize: CGFloat(options.textSize),
                               // The title card has a window of its own.
                               titleMode: .none)
                        .equatable()
                        .frame(width: box.width, height: box.height)
                }
                if state.editing {
                    FloatingEditChrome(placeholder: nowPlaying.current == nil || lyricsVM.lines.isEmpty
                                       && lyricsVM.plainLines.isEmpty,
                                       onDrag: onDrag, onDone: onDone)
                        .frame(width: box.width, height: box.height)
                        .padding(margin)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        // Drawn in the Floating style, beside the desktop's (`LyricStyles`).
        .environment(\.lyricSurface, .floating)
    }
}

/// The floating song title card's window: the desktop's card (cover, title,
/// artist and album), drawn by a lyric stage that draws only the card
/// (`LyricTitleMode.only`), so it enters, stays and leaves exactly as it
/// does on the desktop, in the Floating style. On the same soft shade as
/// the floating lyrics (`FloatingLyricsFrame`), so it reads over any app
/// and its colours are judged as theirs are.
struct FloatingTitleCardView: View {
    @ObservedObject var state: FloatingLyricsState
    @ObservedObject var options: FloatingLyricsOptions = .shared
    var onDrag: (_ resizing: Bool, _ ended: Bool) -> Void = { _, _ in }
    var onDone: () -> Void = {}
    @ObservedObject private var palette = FloatingLyricsPalette.shared
    @ObservedObject private var settings = Settings.shared
    /// This display's wallpaper, which the shade is judged against.
    @SurfaceStyle(.wallpaper) private var wallpaper
    @ObservedObject private var lyricsVM = LyricsViewModel.shared
    @EnvironmentObject private var nowPlaying: NowPlayingMonitor
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { geometry in
            let look = FloatingLyricsLook(grid: palette.grid, track: nowPlaying.current,
                                          wordsPerSecond: lyricsVM.wordsPerSecond)
            let margin = FloatingLyricsFrame<EmptyView>.fittingMargin(state.margin, in: geometry.size)
            let box = CGSize(width: max(0, geometry.size.width - 2 * margin),
                             height: max(0, geometry.size.height - 2 * margin))
            ZStack {
                FloatingLyricsFrame(backdrop: options.backdrop, reduceTransparency: reduceTransparency,
                                    albumAccent: look.albumAccent,
                                    behind: FloatingBackdrop.behind(mode: wallpaper.settings.effectiveBackgroundMode,
                                                                    scrim: wallpaper.settings.scrimStrength,
                                                                    videoDim: wallpaper.settings.musicVideoDim),
                                    margin: margin) {
                    LyricStage(size: box, mood: look.mood, accent: look.accent, trackSeed: look.seed,
                               palette: look.cover.artworkStops, interval: settings.lyricInterval,
                               paused: !state.active, textSize: CGFloat(options.textSize), titleMode: .only,
                               titleStays: !options.showsLyrics)
                        .equatable()
                        .frame(width: box.width, height: box.height)
                }
                if state.editing {
                    FloatingEditChrome(placeholder: nowPlaying.current == nil, onDrag: onDrag, onDone: onDone,
                                       compact: true, placeholderText: "Song title")
                        .frame(width: box.width, height: box.height)
                        .padding(margin)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .environment(\.lyricSurface, .floating)
    }
}

/// The floating lyrics' surroundings: the shade behind, the text colours
/// judged against it, and one soft shadow for the whole stage, so thin type
/// still reads where the shade fades out.
///
/// With a `margin`, the frame fills the whole window: the shade covers only
/// the box (the window inset by `margin`), and the stage, sized to the box,
/// sits in it with the margin all round it, so nothing it draws past the
/// box is cut off, not even by the shadow's offscreen group.
struct FloatingLyricsFrame<Stage: View>: View {
    let backdrop: Double
    let reduceTransparency: Bool
    let albumAccent: SIMD3<Double>
    /// What the shade lies over (`FloatingBackdrop.behind`).
    var behind = LyricLegibility.unknownBackdropLuminance
    /// The see-through margin round the box, on every side.
    var margin: CGFloat = 0
    @ViewBuilder let stage: () -> Stage

    /// The margin, no more than leaves the box an empty size in a window of `size`.
    static func fittingMargin(_ margin: CGFloat, in size: CGSize) -> CGFloat {
        guard margin.isFinite, margin > 0 else { return 0 }
        return min(margin, max(0, min(size.width, size.height) / 2))
    }

    var body: some View {
        ZStack {
            FloatingLyricsBackdrop(strength: backdrop, reduceTransparency: reduceTransparency)
                .padding(margin)
            stage()
                .padding(margin)
                .environment(\.lyricSwipePalette, LyricSwipePalette(hue: albumAccent.x, saturation: albumAccent.y))
                .environment(\.lyricBackdropOverride,
                             FloatingBackdrop.luminance(strength: backdrop, reduceTransparency: reduceTransparency,
                                                        behind: behind))
                .compositingGroup()
                .shadow(color: .black.opacity(0.35 + 0.35 * backdrop), radius: 6, y: 1)
                .accessibilityHidden(true)
        }
    }
}

/// The colours and character the wallpaper derives from the song, worked out
/// the same way (`NowPlayingView`'s mood, seed and accent).
struct FloatingLyricsLook {
    let cover: AlbumWallpaperPalette
    let albumAccent: SIMD3<Double>
    let accent: Color
    let mood: TrackMood
    let seed: Int

    init(grid: [SIMD3<Double>], track: NowPlayingMonitor.Track?, wordsPerSecond: Double) {
        cover = AlbumWallpaperPalette(grid: grid)
        albumAccent = ColorExtractor.accent(in: grid)
        accent = Color(hue: albumAccent.x, saturation: min(0.65, max(0.2, albumAccent.y)),
                       brightness: max(0.78, albumAccent.z))
        seed = TrackMood.seed(title: track?.title ?? "", artist: track?.artist ?? "")
        let saturation = grid.isEmpty ? 0.5 : grid.map(\.y).reduce(0, +) / Double(grid.count)
        mood = TrackMood.derive(genre: track?.genre, wordsPerSecond: wordsPerSecond,
                                artworkSaturation: saturation, seed: seed)
    }
}

/// A soft dark shade behind the floating lyrics, fading out towards every
/// edge so there is no box. Reduce Transparency draws a plain, nearly
/// opaque panel instead.
struct FloatingLyricsBackdrop: View {
    let strength: Double
    let reduceTransparency: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if reduceTransparency {
                RoundedRectangle(cornerRadius: min(22, size.height * 0.2), style: .continuous)
                    .fill(Color.black.opacity(0.86))
                    .padding(LunalyrDesign.Spacing.xSmall)
            } else if strength > 0.01 {
                // A plain fill under two gradient masks: soft on every
                // side, no blur to redraw while the words above animate.
                Rectangle()
                    .fill(Color.black.opacity(FloatingBackdrop.maximumShade * min(1, strength)))
                    .mask { LinearGradient(stops: Self.fade(edge: 0.22), startPoint: .leading, endPoint: .trailing) }
                    .mask { LinearGradient(stops: Self.fade(edge: 0.3), startPoint: .top, endPoint: .bottom) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Clear at both ends, full from `edge` in from each.
    static func fade(edge: Double) -> [Gradient.Stop] {
        [.init(color: .clear, location: 0), .init(color: .black, location: edge),
         .init(color: .black, location: 1 - edge), .init(color: .clear, location: 1)]
    }
}

/// Edit position: the area lit with the card's veil and a focus-ring edge, a
/// hint, Done, and a grip in the corner. The whole window moves with a drag;
/// the grip resizes it. It sits on the desktop, so it draws in the player's
/// white ink rather than the windows' violet.
struct FloatingEditChrome: View {
    private typealias P = LunalyrDesign.Player

    /// Nothing playing: say where the lyrics will be.
    let placeholder: Bool
    let onDrag: (_ resizing: Bool, _ ended: Bool) -> Void
    let onDone: () -> Void
    /// The small title card's window: only the outline, the drag and the
    /// grip; Done is on the lyrics' own window.
    var compact = false
    var placeholderText = "Lyrics appear here"
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var look: PlayerLook {
        PlayerLook(reduceMotion: reduceMotion, increaseContrast: contrast == .increased)
    }

    var body: some View {
        let area = RoundedRectangle(cornerRadius: LunalyrDesign.Radius.card)
        ZStack {
            area
                .fill(Color.black.opacity(P.Fill.veil))
                .strokeBorder(P.Line.focus(look), lineWidth: P.Line.focusWidth)
                .contentShape(Rectangle())
                .gesture(drag(resizing: false))
                // VoiceOver can place the box without a pointer: the same
                // steps as the Nudge buttons in Settings, kept as a drag's
                // release is. Only the lyrics' box moves by a nudge, so the
                // title card's outline has no actions.
                .accessibilityElement()
                .accessibilityLabel(compact ? "Song title card" : "Floating lyrics")
                .accessibilityHint(compact ? "Drag to move" : "Use the actions to move or resize")
                .accessibilityActions {
                    ForEach(Self.voiceOverNudges(compact: compact), id: \.self) { nudge in
                        Button(nudge.title) { FloatingLyricsController.shared.nudge(nudge) }
                    }
                }
            if placeholder {
                Text(placeholderText)
                    .font(compact ? P.TypeScale.note : P.TypeScale.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(P.Ink.secondary.color(look))
                    .shadow(color: P.Shadow.coverColor, radius: P.Shadow.coverRadius, y: P.Shadow.coverY)
                    .allowsHitTesting(false)
            }
            VStack {
                if !compact {
                HStack(spacing: LunalyrDesign.Spacing.small) {
                    Label("Drag to move, corner to resize", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(P.TypeScale.note)
                        .foregroundStyle(P.Ink.primary.color(look))
                        .padding(.horizontal, LunalyrDesign.Spacing.medium)
                        .padding(.vertical, LunalyrDesign.Spacing.xSmall)
                        .background(Color.black.opacity(FloatingBackdrop.maximumShade), in: Capsule())
                        .overlay { Capsule().strokeBorder(P.Line.hairline(look), lineWidth: P.Line.width) }
                        .allowsHitTesting(false)
                    Spacer(minLength: 0)
                    Button("Done", action: onDone)
                        .buttonStyle(FloatingDoneButtonStyle(look: look))
                        .help("Locks the floating lyrics in place; clicks pass through them again")
                }
                }
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(P.Glyph.icon)
                        .foregroundStyle(P.Ink.primary.color(look))
                        .frame(width: P.Glyph.button, height: P.Glyph.button)
                        .background(Color.black.opacity(FloatingBackdrop.maximumShade), in: Circle())
                        .overlay { Circle().strokeBorder(P.Line.hairline(look), lineWidth: P.Line.width) }
                        .contentShape(Rectangle().inset(by: -LunalyrDesign.Spacing.xSmall))
                        .gesture(drag(resizing: true))
                        .accessibilityLabel("Resize")
                }
            }
            .padding(compact ? LunalyrDesign.Spacing.xSmall : LunalyrDesign.Spacing.small)
        }
    }

    /// The VoiceOver actions on the box: every keyboard step for the lyrics'
    /// box (22 Nov #14), none for the title card's, which a nudge doesn't move.
    nonisolated static func voiceOverNudges(compact: Bool) -> [FloatingLyricsController.Nudge] {
        compact ? [] : FloatingLyricsController.Nudge.allCases
    }

    private func drag(resizing: Bool) -> some Gesture {
        // The window moves under the pointer, so the controller follows the
        // pointer on screen rather than this gesture's own translation.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { _ in onDrag(resizing, false) }
            .onEnded { _ in onDrag(resizing, true) }
    }
}

/// Done in edit position: a white pill with black type, like the player's
/// play disc, sinking a little when pressed (no overshoot; still under
/// Reduce Motion).
private struct FloatingDoneButtonStyle: ButtonStyle {
    private typealias P = LunalyrDesign.Player
    let look: PlayerLook

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !look.reduceMotion
        configuration.label
            .font(P.TypeScale.rowTitle)
            .foregroundStyle(.black)
            .padding(.horizontal, LunalyrDesign.Spacing.medium)
            .frame(minHeight: LunalyrDesign.Size.minimumHitTarget)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(pressed ? P.Motion.pressScale : 1)
            .animation(pressed ? P.Motion.press : P.Motion.release, value: pressed)
    }
}
