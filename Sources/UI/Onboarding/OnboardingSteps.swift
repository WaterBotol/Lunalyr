import AppKit
import SwiftUI

// MARK: - The five steps
//
// Each is a title, a sentence or two, and one film of the app or one thing
// to choose. Made of Settings' own pieces (`SimpleCard`, `ChoiceTile`), so it
// follows light, dark and Increase Contrast as Settings does. Each reads its
// stores through `@Model`; the choices made here are the real settings.

enum WelcomeLayout {
    static let side: CGFloat = 40
    /// A film across the top of the window, under its see-through title bar.
    static let film: CGFloat = 300
    /// The first step's, which has one sentence under it.
    static let tallFilm: CGFloat = 360
    /// Above the title of a step with no film.
    static let bareTop: CGFloat = 50
    static let lookTile = CGSize(width: 176, height: 106)
}

typealias OnboardingTitleFocus = AccessibilityFocusState<OnboardingFlow.Step?>.Binding

/// A step's page: its film, if it has one, then its title, its words and
/// what there is to choose. It scrolls only when it doesn't fit.
struct WelcomePage<Content: View>: View {
    let step: OnboardingFlow.Step
    var clip: AppClip?
    var clipHeight = WelcomeLayout.film
    let text: String
    var focus: OnboardingTitleFocus
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            if let clip, clip.exists {
                AppClipView(clip: clip).frame(height: clipHeight).frame(maxWidth: .infinity)
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(step.title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.studio(.ink))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused(focus, equals: step)
                    Text(text)
                        .font(.system(size: 14))
                        .lineSpacing(2.5)
                        .foregroundStyle(Color.studio(.ink2))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 7)
                    content.padding(.top, 16)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, WelcomeLayout.side)
                .padding(.top, clip?.exists == true ? 22 : WelcomeLayout.bareTop)
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// "ⓘ macOS asks about Music when you click Continue."
struct AsksNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(LunalyrDesign.Studio.TypeScale.caption)
            .foregroundStyle(Color.studio(.ink2))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
    }
}

/// 1. What Lunalyr does.
struct WelcomeStep: View {
    var focus: OnboardingTitleFocus
    var body: some View {
        WelcomePage(step: .welcome, clip: .welcome, clipHeight: WelcomeLayout.tallFilm, text: OnboardingCopy.welcome, focus: focus) { EmptyView() }
    }
}

/// 3. A look: Book, a mix, or one of the ready-made ones from Settings › Look.
struct LookStep: View {
    @ObservedObject var flow: OnboardingFlow
    @ObservedObject private var looks: LookStore
    var focus: OnboardingTitleFocus
    @Model(\.settings) private var settings

    init(flow: OnboardingFlow, focus: OnboardingTitleFocus) {
        self.flow = flow
        looks = flow.looks
        self.focus = focus
    }

    var body: some View {
        let size = WelcomeLayout.lookTile
        WelcomePage(step: .look, text: OnboardingCopy.look, focus: focus) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(size.width), spacing: 16), count: 3), alignment: .leading, spacing: 14) {
                ForEach(flow.offeredTiles) { tile in
                    ChoiceTile(name: Self.name(tile), chosen: flow.chosenTile == tile, size: size, radius: 10, nameFont: 12.5,
                               hint: Self.hint(tile), action: { flow.choose(tile) }) { picture(tile) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Looks")
        }
    }

    static func name(_ tile: OnboardingFlow.LookTile) -> String {
        switch tile {
        case .book: return OnboardingCopy.book
        case .mix: return OnboardingCopy.mix
        case .look(let look): return look.name
        case .own: return OnboardingCopy.own
        }
    }
    static func hint(_ tile: OnboardingFlow.LookTile) -> String {
        switch tile {
        case .book: return LyricComposition.book.detail
        case .mix: return OnboardingCopy.mixNote
        case .look(let look): return look.summary
        case .own(let layout): return layout.title
        }
    }
    @ViewBuilder private func picture(_ tile: OnboardingFlow.LookTile) -> some View {
        switch tile {
        case .book: LayoutPictureTile(composition: .book)
        case .mix: MixPicture()
        case .look(let look): LookTilePicture(look: look)
        case .own(let layout): LayoutPictureTile(composition: layout)
        }
    }
}

/// 4. Discord, and listening along.
struct DiscordStep: View {
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus
    @Model(\.extras) private var extras

    var body: some View {
        WelcomePage(step: .discord, clip: .discord, text: OnboardingCopy.discord, focus: focus) {
            VStack(alignment: .leading, spacing: 10) {
                SimpleCard {
                    SimpleSwitch(title: OnboardingCopy.discordSwitch, note: Self.note(on: extras.showsDiscordPresence, status: extras.discordStatus),
                                 isOn: $extras.showsDiscordPresence)
                    SimpleRow(title: OnboardingCopy.listenAlong, note: extras.listenAlongAvailable ? OnboardingCopy.listenAlongReady : OnboardingCopy.listenAlongNote, last: true) {
                        if !extras.listenAlongAvailable {
                            // (Settings waits behind the welcome; the guide opens beside it, and says how.)
                            Button("Set up…") { flow.models.navigation.openRelaySetup() }.buttonStyle(SimpleButtonStyle())
                                .accessibilityLabel("Set up listening along")
                        }
                    }
                }
                AsksNote(text: OnboardingCopy.discordHelp)
            }
        }
    }

    /// Under the switch: what it needs, then how it stands.
    static func note(on: Bool, status: DiscordPresence.ConnectionStatus) -> String {
        guard on else { return OnboardingCopy.discordNeeds }
        switch status {
        case .connected: return ShareStatusRow.discord(status).text
        case .off, .waitingForDiscord: return OnboardingCopy.discordWaiting
        }
    }
}

/// 5. Where Lunalyr is from now on.
struct MenuBarStep: View {
    @ObservedObject var alone: WallpaperOnly
    var focus: OnboardingTitleFocus
    @Model(\.settings) private var settings

    var body: some View {
        WelcomePage(step: .menuBar, clip: alone.isOn ? nil : .menuBar, text: alone.isOn ? OnboardingCopy.wallpaperMenuBar : OnboardingCopy.menuBar, focus: focus) {
            SimpleCard {
                SimpleSwitch(title: OnboardingCopy.openAtLogin, note: settings.launchAtLoginError, last: true, isOn: $settings.launchAtLogin)
            }
        }
    }
}
