import AppKit
import SwiftUI

// MARK: - Choices under the picture
//
// Pictures for the selected object's main choice (spec §3, "Choices"):
// static drawings in the playing song's colours (or the sample wallpaper's
// while nothing plays), never a second live preview.

/// The colours the tiles are drawn in.
enum ChoicePalette {
    /// The sample wallpaper's colours (`SampleWallpaper`), while nothing plays.
    static let sample = ArtworkPalette(accent: ArtworkPalette.RGB(0.99, 0.56, 0.32),
                                       deep: ArtworkPalette.RGB(0.10, 0.07, 0.20), fromArtwork: false)
}

/// Wallpaper type: eight pictures, four to a row. Choosing one is what the
/// old type grid did, including asking for a file for Image or video when
/// nothing is imported yet.
@MainActor
struct WallpaperTypeChoices: View {
    let width: CGFloat
    let palette: ArtworkPalette
    var cover: NSImage?
    var desktopPicture: NSImage?
    let chooseImport: () -> Void
    @Model(\.settings) private var settings

    var body: some View {
        let tile = ChoiceGridMetrics.tile(count: 4, ratio: 0.5, width: width)
        VStack(alignment: .leading, spacing: 12) {
            ChoiceHeader(title: "Wallpaper type", value: settings.backgroundMode.title)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(ChoiceGridMetrics.rows(LookChoices.wallpaperTypes, count: 4).enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: ChoiceGridMetrics.gap) {
                        ForEach(row) { mode in
                            ChoiceTile(name: mode.title, chosen: settings.backgroundMode.listed == mode, size: tile,
                                       hint: mode.summary, action: { Self.choose(mode, settings: settings, chooseImport: chooseImport) }) {
                                WallpaperTypePicture(mode: mode, palette: palette, cover: cover, desktopPicture: desktopPicture)
                                    .overlay(alignment: .topTrailing) { powerLeaf(mode) }
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Wallpaper type")
        }
    }

    /// While power saving draws another type, a leaf marks the one it draws.
    @ViewBuilder private func powerLeaf(_ mode: Settings.BackgroundMode) -> some View {
        if settings.effectiveBackgroundMode.listed == mode && settings.backgroundMode.listed != mode {
            Image(systemName: "leaf.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .help("Power saving shows \(mode.title) for now")
        }
    }

    /// The type grid's choice: Image or video with nothing imported asks
    /// for a file instead.
    static func choose(_ mode: Settings.BackgroundMode, settings: Settings, chooseImport: () -> Void) {
        if mode == .custom && !CustomWallpaperStore.isAvailable(settings.customWallpaperPath) {
            chooseImport()
            return
        }
        settings.backgroundMode = mode
    }
}

/// Layout: Custom Mix and a recorded still of every layout (the welcome's),
/// five to a row, each named under it like the wallpaper types above; the
/// header names the chosen one.
@MainActor
struct LayoutTileChoices: View {
    static let columns = 5
    let width: CGFloat
    @Model(\.settings) private var settings
    @ObservedObject private var showing = ShowingLayout.shared
    @AppStorage(LyricLayoutRotation.enabledKey) private var rotateLayouts = true

    var body: some View {
        let tile = ChoiceGridMetrics.tile(count: Self.columns, ratio: 0.5625, width: width)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                ChoiceHeader(title: "Layout", value: ShowingLayout.title(chosen: settings.lyricComposition, mix: settings.lyricMix,
                                                                         showing: showing.layout(for: LyricStyles.shared.editingSlot)))
                Spacer(minLength: 8)
                Toggle("Change layout every song", isOn: $rotateLayouts)
                    .toggleStyle(StudioCheckboxStyle())
                    .font(.system(size: 13))
                    .foregroundStyle(Color.studio(.ink))
                    .disabled(!settings.takesTurns)
                    .help(settings.takesTurns
                          ? "Each new song takes the next layout"
                          : "Applies while the layout is Custom Mix")
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: ChoiceGridMetrics.gap) {
                ForEach(Array(ChoiceGridMetrics.rows(LookChoices.layouts, count: Self.columns).enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: ChoiceGridMetrics.gap) {
                        ForEach(row, id: \.self) { layout in
                            ChoiceTile(name: LookChoices.layoutTitle(layout), chosen: settings.lyricComposition == layout && (layout != nil || settings.takesTurns),
                                       size: tile,
                                       action: { settings.layoutChoice = layout }) {
                                if let layout { LayoutPictureTile(composition: layout) } else { MixPicture() }
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Layout")
        }
    }
}

/// Custom Mix: four of the layouts it takes turns with.
struct MixPicture: View {
    var shown: [LyricComposition] = [.cutout, .book, .torque, .scattered]
    /// In place of the last one: the background a look of one's own has.
    var background: AnyView?

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: (proxy.size.width - 1) / 2, height: (proxy.size.height - 1) / 2)
            VStack(spacing: 1) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 1) {
                        ForEach(0..<2, id: \.self) { column in
                            Group {
                                if let background, row == 1, column == 1 { background } else { LayoutPictureTile(composition: shown[row * 2 + column]) }
                            }
                            .frame(width: size.width, height: size.height).clipped()
                        }
                    }
                }
            }
        }
        .background(Color.black)
        .accessibilityHidden(true)
    }
}

/// A look's picture. A ready-made one is its layout's; one of the person's
/// own is its layout over its own background (the owner's "My Look" showed
/// the picture of A mix, 25 Dec 2026). A look keeps the kind of background,
/// not which scene, so the scene is the one it would be drawn with now.
struct LookTilePicture: View {
    let look: Look
    @Model(\.settings) private var settings

    /// These paint the whole desktop themselves.
    static let covering: Set<LyricComposition> = [.book, .textMessages, .road]

    var body: some View {
        if let layout = look.layout {
            if look.isBuiltIn || Self.covering.contains(layout) {
                LayoutPictureTile(composition: layout)
            } else {
                over(layout)
            }
        } else if look.isBuiltIn {
            MixPicture(shown: look.values.mix.map(LyricMix.pictured) ?? [.cutout, .book, .torque, .scattered])
        } else {
            MixPicture(shown: look.values.mix.map(LyricMix.pictured) ?? [.cutout, .book, .torque, .scattered],
                       background: AnyView(LookBackgroundPicture(mode: look.wallpaper, scene: settings.scene)))
        }
    }

    private func over(_ layout: LyricComposition) -> some View {
        GeometryReader { proxy in
            let thumb = LunalyrDesign.Onboarding.layoutThumb
            ZStack {
                LookBackgroundPicture(mode: look.wallpaper, scene: settings.scene)
                LayoutThumbnail(composition: layout, showsGround: false)
                    .scaleEffect(max(proxy.size.width / thumb.width, proxy.size.height / thumb.height))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// A look's background by itself.
struct LookBackgroundPicture: View {
    let mode: Settings.BackgroundMode
    let scene: WallpaperScene

    var body: some View {
        if mode.listed == .visualizer { ScenePicture(scene: scene) } else { WallpaperTypePicture(mode: mode, palette: ChoicePalette.sample) }
    }
}

/// Typeface: Match, the built-in faces, Google and Installed as big
/// specimens, five to a row.
@MainActor
struct TypefaceChoices: View {
    let width: CGFloat
    @Model(\.settings) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChoiceHeader(title: "Typeface", value: settings.fontChoice.title)
            TypefaceTiles(columns: 5, tileHeight: 56, width: width)
        }
    }
}

/// Animated covers' Placement: where the square cover sits on the screen.
@MainActor
struct PlacementChoices: View {
    let width: CGFloat
    let aspect: CGFloat
    var cover: NSImage?
    @Model(\.settings) private var settings

    var body: some View {
        let tile = ChoiceGridMetrics.tile(count: 4, ratio: 1 / max(0.2, aspect), width: width)
        VStack(alignment: .leading, spacing: 12) {
            ChoiceHeader(title: "Placement", value: settings.motionPlacement.title)
            HStack(alignment: .top, spacing: ChoiceGridMetrics.gap) {
                ForEach(Settings.MotionPlacement.allCases) { placement in
                    ChoiceTile(name: placement.title, chosen: settings.motionPlacement == placement, size: tile,
                               hint: placement.detail, action: { settings.motionPlacement = placement }) {
                        PlacementPicture(placement: placement, cover: cover)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Placement")
            Text(settings.motionPlacement.detail)
                .font(LunalyrDesign.Studio.TypeScale.caption)
                .foregroundStyle(Color.studio(.ink2))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The square cover on a wide screen: filled (centred, top, bottom) or whole.
struct PlacementPicture: View {
    let placement: Settings.MotionPlacement
    var cover: NSImage?

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                Color.black
                if placement == .fit {
                    art.frame(width: h, height: h)
                } else {
                    art.frame(width: w, height: w).offset(y: offset(w: w, h: h))
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var art: some View {
        if let cover {
            Image(nsImage: cover).resizable()
        } else {
            SampleWallpaper()
        }
    }

    private func offset(w: CGFloat, h: CGFloat) -> CGFloat {
        switch placement {
        case .fillTop: return (w - h) / 2
        case .fillBottom: return -(w - h) / 2
        default: return 0
        }
    }
}
