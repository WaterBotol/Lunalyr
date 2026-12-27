import SwiftUI

// MARK: - Lyrics, or just wallpapers
//
// The first thing a new install is asked, and what follows for someone who
// wants only the wallpaper (`WallpaperOnly`): a background, and where to find
// Lunalyr. macOS asks one thing, after the welcome: whether it may hear the Mac.

struct PurposeStep: View {
    @ObservedObject var flow: OnboardingFlow
    @ObservedObject private var alone: WallpaperOnly
    var focus: OnboardingTitleFocus

    init(flow: OnboardingFlow, focus: OnboardingTitleFocus) {
        self.flow = flow
        alone = flow.alone
        self.focus = focus
    }

    private static let size = CGSize(width: 270, height: 170)

    var body: some View {
        WelcomePage(step: .purpose, text: OnboardingCopy.purpose, focus: focus) {
            HStack(alignment: .top, spacing: 20) {
                choice(OnboardingCopy.lyrics, OnboardingCopy.lyricsNote, chosen: !alone.isOn, wallpapers: false) { LayoutPictureTile(composition: .book) }
                choice(OnboardingCopy.wallpapers, OnboardingCopy.wallpapersNote, chosen: alone.isOn, wallpapers: true) { WallpaperOnlyPicture(choice: .scene(.album(.flock)), colours: .dusk) }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("What would you like?")
        }
    }

    private func choice<Picture: View>(_ name: String, _ note: String, chosen: Bool, wallpapers: Bool, @ViewBuilder picture: () -> Picture) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ChoiceTile(name: name, chosen: chosen, size: Self.size, radius: 12, nameFont: 14, hint: note, action: { flow.choose(justWallpapers: wallpapers) }, picture: picture)
            Text(note).font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(width: Self.size.width).accessibilityHidden(true)
        }
    }
}

/// Some of the backgrounds, each tried by a click.
struct WallpaperStep: View {
    @ObservedObject var alone: WallpaperOnly
    var focus: OnboardingTitleFocus
    @Model(\.settings) private var settings

    static let offered: [BackgroundChoice] = [.flock, .lightTrails, .jellyfish, .blocks, .nebula, .ridges].map { .scene(.album($0)) }

    /// Whatever shows now is among them.
    private var tiles: [BackgroundChoice] {
        let now = BackgroundChoice.chosen(in: settings)
        return Self.offered.contains(now) || !(BackgroundChoice.aloneScenes + BackgroundChoice.alonePlain).contains(now) ? Self.offered : [now] + Self.offered.dropLast()
    }

    var body: some View {
        WelcomePage(step: .wallpaper, text: OnboardingCopy.wallpaper, focus: focus) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(WelcomeLayout.lookTile.width), spacing: 16), count: 3), alignment: .leading, spacing: 14) {
                ForEach(tiles) { choice in
                    ChoiceTile(name: choice.aloneTitle, chosen: choice.isChosen(in: settings), size: WelcomeLayout.lookTile, radius: 10, nameFont: 12.5,
                               hint: choice.detail, action: { choice.choose(in: settings) }) { WallpaperOnlyPicture(choice: choice, colours: alone.colours) }
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("Backgrounds")
        }
    }
}
