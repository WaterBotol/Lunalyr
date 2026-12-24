import AppKit
import SwiftUI

// MARK: - The seven steps
//
// Each opens on a picture of the app (OnboardingPictures.swift) with its
// page on the dark ground under it (OnboardingStage.swift). Each reads its
// stores through `@Model`, so the snapshot harness can draw it against
// isolated ones; the choices made here are the real settings.

/// 1. What Lunalyr does, over a montage of it at work.
struct WelcomeStep: View {
    var focus: OnboardingTitleFocus

    var body: some View {
        OnstageSpread(step: .welcome) {
            OnboardingClipView(clip: .welcome, cornerRadius: 0)
        } content: {
            Text(OnboardingCopy.welcomeKicker.uppercased())
                .font(Onstage.kicker)
                .tracking(2)
                .foregroundStyle(Onstage.accent)
                .accessibilityHidden(true)
            OnstageHeadline(step: .welcome, text: OnboardingCopy.welcomeHeadline, size: 26, focus: focus)
                .padding(.top, 8)
            OnstageText(OnboardingCopy.welcome)
                .frame(maxWidth: 440, alignment: .leading)
                .padding(.top, 8)
        }
    }
}

/// 2. Reading Music and Spotify: what macOS will ask, each player's access
/// with its fix, which player to follow, and what else is followed.
struct MusicStep: View {
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus
    // Observed so the note under the list follows the monitor and the choice.
    @Model(\.nowPlaying) private var playing
    @Model(\.players) private var players

    var body: some View {
        OnstageSpread(step: .music) {
            OnstageHead(step: .music, title: OnboardingCopy.musicHeadline,
                        text: OnboardingCopy.permissionNote(installed: flow.models.installedPlayers) + " "
                            + OnboardingCopy.permissionPromise, focus: focus)
            OnstageGroup {
                PlayerAccessList()
                OnstageDivider()
                HStack(alignment: .firstTextBaseline) {
                    Text("Follow").font(Onstage.rowTitle).foregroundStyle(Onstage.ink).accessibilityHidden(true)
                    Spacer(minLength: LunalyrDesign.Spacing.medium)
                    LunalyrPlayerPicker(title: "Follow").labelsHidden().fixedSize().controlSize(.small)
                        .help(OnboardingCopy.followHelp)
                }
                Text(OnboardingCopy.followCaption)
                    .font(Onstage.caption)
                    .foregroundStyle(Onstage.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .padding(.top, 14)
            let asking = flow.playersMacOSWillAsk
            if !asking.isEmpty {
                OnstageAsks(text: OnboardingCopy.asksOnContinue(asking))
                    .padding(.top, 8)
            }
            HStack(alignment: .top, spacing: 24) {
                OnstageNote(title: OnboardingCopy.otherPlayersTitle,
                            text: OnboardingCopy.otherPlayers(installed: flow.models.installedPlayers))
                OnstageNote(title: OnboardingCopy.airPlayTitle, text: OnboardingCopy.airPlay)
            }
            .padding(.top, 14)
        }
    }
}

/// 3. The microphone and system audio: what each is for, its access with
/// its fix, and what Continue will ask.
struct SoundStep: View {
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus

    var body: some View {
        SoundStepContent(access: flow.soundAccess, flow: flow, focus: focus)
    }
}

private struct SoundStepContent: View {
    @ObservedObject var access: SoundAccess
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus

    /// Karaoke's pitch strip, which hears the song and the singer.
    static let pitchStrip = UnitPoint(x: 0.3, y: 0.3)

    var body: some View {
        OnstageSpread(step: .sound) {
            OnboardingClipView(clip: .karaokeStage, cornerRadius: 0, focus: Self.pitchStrip)
        } content: {
            OnstageHead(step: .sound, title: OnboardingCopy.soundHeadline, text: OnboardingCopy.sound, focus: focus)
            OnstageGroup {
                SoundAccessList(access: access, openSettings: { flow.models.navigation.openSystemSettings($0) })
            }
            .padding(.top, 14)
            let todo = access.undecided
            if let asking = OnboardingCopy.soundAsksOnContinue(microphone: todo.microphone,
                                                               systemAudio: todo.systemAudio) {
                OnstageAsks(text: asking)
                    .padding(.top, 8)
            }
            OnstageText(OnboardingCopy.soundDetail, font: Onstage.caption)
                .padding(.top, 12)
        }
    }
}

/// 4. The look, chosen while watching the live preview: the wallpaper type,
/// the lyrics' layout, their typeface, and music videos.
struct LookStep: View {
    @ObservedObject var flow: OnboardingFlow
    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    var focus: OnboardingTitleFocus
    @Model(\.settings) private var settings
    @Model(\.nowPlaying) private var playing
    @StateObject private var importer = WallpaperImporter()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let previewHeight: CGFloat = 224

    var body: some View {
        OnstageSpread(step: .look) {
            LookPreview(previewDisplay: previewDisplay, layout: settings.lyricComposition)
                .frame(height: Self.previewHeight)
                .frame(maxWidth: .infinity)
                .padding(.top, -6)
            HStack(alignment: .firstTextBaseline) {
                OnstageHeadline(step: .look, text: OnboardingCopy.lookHeadline, size: 20, focus: focus)
                Spacer(minLength: 16)
                OnstageTabs(items: OnboardingFlow.LookPart.allCases, title: \.title, selection: flow.lookPart,
                            select: { flow.lookPart = $0 }, underline: false)
                    .fixedSize()
            }
            .padding(.top, 18)
            ZStack(alignment: .topLeading) {
                switch flow.lookPart {
                case .wallpaper: wallpaper.transition(.opacity)
                case .layout: layout.transition(.opacity)
                case .typeface: typeface.transition(.opacity)
                case .video: video.transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.top, 14)
            .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion),
                       value: flow.lookPart)
        }
    }

    // MARK: Wallpaper

    static let wallpaperTile = CGSize(width: 56, height: 35)

    private var wallpaper: some View {
        let palette = ArtworkPalette.of(playing.currentTrackArtwork)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Settings.BackgroundMode.generated + Settings.BackgroundMode.own) { mode in
                    OnstageTile(title: mode.shortTitle, chosen: settings.backgroundMode.listed == mode, size: Self.wallpaperTile,
                                hint: mode.summary,
                                action: { WallpaperModeGrid.choose(mode, settings: settings,
                                                                   chooseImport: { importer.choose(into: settings) }) }) {
                        WallpaperTypePicture(mode: mode, palette: palette, cover: playing.currentTrackArtwork,
                                             desktopPicture: previewDisplay.desktopPicture)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Wallpaper type")
            status
        }
    }

    /// What the chosen type draws, or the import going on, or why it failed.
    @ViewBuilder private var status: some View {
        Group {
            if importer.showsProgress {
                HStack(spacing: LunalyrDesign.Spacing.small) {
                    ProgressView().controlSize(.small)
                    OnstageText("Importing…", font: Onstage.caption)
                }
            } else if let message = importer.message {
                Label {
                    Text("Couldn’t import that file. \(message)")
                } icon: {
                    Image(systemName: LunalyrStatus.warning.symbol).foregroundStyle(Color.studio(.warning))
                }
                .font(Onstage.caption)
                .foregroundStyle(Onstage.ink)
                .accessibilityLabel("Warning: Couldn’t import that file. \(message)")
            } else if let notice = powerSaving {
                Label { Text(notice) } icon: {
                    Image(systemName: "leaf.fill").foregroundStyle(Color.studio(.success))
                }
                .font(Onstage.caption)
                .foregroundStyle(Onstage.ink2)
            } else if settings.backgroundMode == .custom {
                Button("Choose Another Image or Video…") { importer.choose(into: settings) }
                    .buttonStyle(.link)
                    .font(Onstage.caption)
            } else {
                OnstageText(settings.backgroundMode.summary, font: Onstage.caption)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Why something else is drawn for now, while power saving replaces the
    /// chosen type (Settings › Performance can change that).
    private var powerSaving: String? {
        guard let notice = settings.powerSavingNotice, settings.effectiveBackgroundMode != settings.backgroundMode
        else { return nil }
        return notice.message
    }

    // MARK: Layout

    static let layoutTile = CGSize(width: 80, height: 50)

    private var layout: some View {
        let current = settings.lyricComposition
        let shown = LayoutChoices.shown(current: current)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                OnstageTile(title: LookChoices.layoutTitle(nil), chosen: current == nil, size: Self.layoutTile,
                            hint: OnboardingCopy.layoutCaption(nil), action: { settings.lyricComposition = nil }) {
                    ZStack {
                        Color.white.opacity(0.07)
                        Image(systemName: "shuffle").font(.system(size: 17, weight: .semibold)).foregroundStyle(Onstage.ink2)
                    }
                }
                ForEach(shown) { composition in
                    OnstageTile(title: composition.title, chosen: current == composition, size: Self.layoutTile,
                                hint: composition.detail, action: { settings.lyricComposition = composition }) {
                        LayoutPictureTile(composition: composition)
                    }
                }
                Text("+\(LayoutChoices.more(shown: shown))")
                    .font(.system(size: 13, weight: .semibold).width(.expanded))
                    .foregroundStyle(Onstage.ink2)
                    .frame(width: 48, height: Self.layoutTile.height)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.07)))
                    .help(OnboardingCopy.moreLayouts(LayoutChoices.more(shown: shown)))
                    .accessibilityLabel(OnboardingCopy.moreLayouts(LayoutChoices.more(shown: shown)))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Layout")
            OnstageText(OnboardingCopy.layoutCaption(current), font: Onstage.caption)
                .lineLimit(2)
        }
    }

    // MARK: Typeface

    static let faceTile = CGSize(width: 76, height: 48)

    private var typeface: some View {
        let current = settings.fontChoice
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(OnboardingTypefaces.offered()) { face in
                    OnstageTile(title: OnboardingTypefaces.name(face), chosen: current == face, size: Self.faceTile,
                                hint: OnboardingCopy.typefaceCaption, action: { flow.chooseTypeface(face) }) {
                        ZStack {
                            Color.white.opacity(0.07)
                            VStack(spacing: -1) {
                                Text("Static on")
                                Text("the radio,")
                            }
                            .font(OnboardingTypefaces.font(face, size: 14))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 6)
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Typeface")
            OnstageText(OnboardingCopy.typefaceCaption + " " + OnboardingCopy.lookLater, font: Onstage.caption)
        }
    }

    // MARK: Video

    private var video: some View {
        VStack(alignment: .leading, spacing: 12) {
            OnstageSwitch(title: OnboardingCopy.videoWallpaper, caption: OnboardingCopy.videoWallpaperCaption,
                          isOn: Self.videoWallpaper(settings))
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Framing").font(Onstage.rowTitle).foregroundStyle(Onstage.ink).accessibilityHidden(true)
                OnstageTabs(items: MusicVideoFraming.allCases, title: \.title, selection: settings.musicVideoFraming,
                            select: { settings.musicVideoFraming = $0 }, underline: false, spacing: 14)
                    .accessibilityLabel("Framing")
            }
            OnstageSwitch(title: OnboardingCopy.searchYouTube, caption: OnboardingCopy.youTubePrivacy,
                          isOn: $settings.musicVideoOnline)
        }
    }

    /// On: Music video. Off: back to what it falls back to, which is the
    /// type chosen before it (`Settings.musicVideoFallback`).
    static func videoWallpaper(_ settings: Settings) -> Binding<Bool> {
        Binding(get: { settings.backgroundMode == .musicVideo },
                set: { on in settings.backgroundMode = on ? .musicVideo : settings.musicVideoFallback })
    }
}

/// 5. Where lyrics come from, putting their timing right, readings and
/// translations, over a recording of a line with both.
struct LyricsStep: View {
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus
    @Model(\.hotkeys) private var hotkeys
    @Model(\.readings) private var readings
    @Model(\.extras) private var extras

    var body: some View {
        OnstageSpread(step: .lyrics) {
            OnboardingClipView(clip: .readings, cornerRadius: 0)
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                OnstageHeadline(step: .lyrics, text: OnboardingCopy.lyricsHeadline, focus: focus)
                    .fixedSize()
                OnstageText(OnboardingCopy.lyrics, font: Onstage.small)
            }
            Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 14) {
                GridRow {
                    OnstageNote(title: OnboardingCopy.sourcesTitle, text: OnboardingCopy.sources)
                    OnstageNote(title: OnboardingCopy.timingTitle,
                                text: OnboardingCopy.timing(earlier: hotkeys.label(for: .syncEarlier) ?? "⌃⌥⌘[",
                                                            later: hotkeys.label(for: .syncLater) ?? "⌃⌥⌘]"))
                }
                GridRow {
                    VStack(alignment: .leading, spacing: 8) {
                        OnstageNote(title: OnboardingCopy.readingsTitle, text: OnboardingCopy.readings)
                        OnstageTabs(items: RomanizationOptions.Display.allCases, title: \.title, selection: readings.display,
                                    select: { readings.display = $0 }, underline: false, spacing: 14)
                            .accessibilityLabel("Readings")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        OnstageSwitch(title: OnboardingCopy.showTranslations, caption: OnboardingCopy.translations,
                                      isOn: $extras.showsTranslations)
                        if OnboardingCopy.translatesOnMac {
                            OnboardingSwitchView(option: flow.machineTranslation, title: OnboardingCopy.translateOnMac,
                                                 caption: OnboardingCopy.translateOnMacCaption)
                        }
                    }
                }
            }
            .padding(.top, 16)
        }
    }
}

extension OnboardingCopy {
    /// On-device translation needs Apple's Translation (macOS 15 and later).
    static var translatesOnMac: Bool {
        #if canImport(Translation)
        if #available(macOS 15.0, *) { return true }
        #endif
        return false
    }
}

/// An `OnboardingSwitch` as a switch row.
struct OnboardingSwitchView: View {
    @ObservedObject var option: OnboardingSwitch
    let title: String
    var caption: String?

    var body: some View {
        OnstageSwitch(title: title, caption: caption, isOn: Binding(get: { option.isOn }, set: { option.isOn = $0 }))
    }
}

/// 6. Karaoke: what it is and how it goes, over a recording of a look (Stage
/// or Neon, chosen above the words; choosing only swaps the recording, it
/// sets nothing). No Karaoke switch here: turning it on changes the player, so
/// it stays in the menu bar. Learning tunes has one, on unless turned off.
struct KaraokeStep: View {
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus
    private var look: KaraokeLook { flow.karaokeLook }

    static func clip(_ look: KaraokeLook) -> OnboardingClip { look == .neon ? .karaokeNeon : .karaokeStage }

    var body: some View {
        OnstageSpread(step: .karaoke) {
            OnboardingClipView(clip: Self.clip(look), cornerRadius: 0)
                .id(look)
        } content: {
            HStack(alignment: .firstTextBaseline) {
                OnstageHeadline(step: .karaoke, text: OnboardingCopy.karaokeHeadline, focus: focus)
                Spacer(minLength: 16)
                OnstageTabs(items: OnboardingCopy.karaokeRecorded, title: \.title, selection: look,
                            select: { flow.karaokeLook = $0 }, underline: false)
                    .fixedSize()
                    .accessibilityLabel("Karaoke look")
            }
            OnstageText(OnboardingCopy.karaoke)
                .padding(.top, 10)
            OnstageText(OnboardingCopy.karaokeOtherLooks, font: Onstage.small)
                .padding(.top, 6)
            Label(OnboardingCopy.karaokeAirPlay, systemImage: "airplayaudio")
                .font(Onstage.small)
                .foregroundStyle(Onstage.ink2)
                .padding(.top, 12)
            OnboardingSwitchView(option: flow.learnTunes, title: KaraokeMelodiesCopy.learn,
                                 caption: OnboardingCopy.learnTunesCaption)
                .padding(.top, 14)
        }
    }
}

/// 7. Encore: the extras and the menu bar, with a still of its panel; then
/// Done.
struct ExtrasStep: View {
    @ObservedObject var flow: OnboardingFlow
    var focus: OnboardingTitleFocus
    @Model(\.extras) private var extras
    @Model(\.desktop) private var desktop
    @Model(\.settings) private var settings
    @Environment(\.lunalyrModels) private var models

    static let panel = CGSize(width: 176, height: 197)

    var body: some View {
        OnstageSpread(step: .extras) {
            OnstageHead(step: .extras, title: OnboardingCopy.extrasHeadline, text: OnboardingCopy.menuBarNote,
                        focus: focus)
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    OnstageLabel("Extras")
                    OnstageSwitch(title: OnboardingCopy.playerTitle, caption: OnboardingCopy.player,
                                  isOn: $desktop.showsControlsOnHover)
                    OnboardingSwitchView(option: flow.floatingLyrics, title: OnboardingCopy.floatingTitle,
                                         caption: OnboardingCopy.floating)
                    OnstageSwitch(title: OnboardingCopy.shortcutsTitle, caption: OnboardingCopy.shortcuts,
                                  isOn: $extras.shortcutsEnabled)
                    discord
                    OnstageNote(title: OnboardingCopy.cardsTitle, text: OnboardingCopy.cards)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 10) {
                    OnstageLabel("Menu bar")
                    OnboardingStillView(image: OnboardingStill.menuPanel)
                        .frame(width: Self.panel.width, height: Self.panel.height)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Onstage.rule, lineWidth: 1))
                    OnstageSwitch(title: OnboardingCopy.menuBarLine, isOn: $extras.showsMenuBarLine)
                    OnstageSwitch(title: OnboardingCopy.launchAtLogin, isOn: $settings.launchAtLogin)
                    if let error = settings.launchAtLoginError {
                        Label {
                            Text(error).foregroundStyle(Onstage.ink)
                        } icon: {
                            Image(systemName: LunalyrStatus.warning.symbol).foregroundStyle(Color.studio(.warning))
                        }
                        .font(Onstage.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Warning: \(error)")
                    }
                    // The guide, for later: optional, never opened for them.
                    HStack(spacing: 6) {
                        Text(OnboardingCopy.guideNote).font(Onstage.caption).foregroundStyle(Onstage.ink2)
                        Button(OnboardingCopy.guideButton) { models.resolved.navigation.openGuide() }
                            .buttonStyle(GuideLinkStyle())
                            .help(OnboardingCopy.guideHint)
                    }
                    .padding(.top, 2)
                }
                .frame(width: 176, alignment: .topLeading)
            }
            .padding(.top, 16)
        }
    }

    /// The Discord status: the recording of it, and Off or what it shows.
    private var discord: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(OnboardingCopy.discordTitle).font(Onstage.rowTitle).foregroundStyle(Onstage.ink)
                Spacer(minLength: 0)
                DiscordStatusPicture()
                    .frame(width: 168, height: 34)
                    .accessibilityHidden(true)
            }
            OnstageTabs(items: Self.discordChoices, title: { $0?.title ?? OnboardingCopy.discordOff },
                        hint: { _ in OnboardingCopy.discordPrivacy }, selection: Self.discord(extras),
                        select: { Self.setDiscord($0, extras: extras) }, underline: false, spacing: 12)
                .accessibilityLabel(OnboardingCopy.discordTitle)
            Text(OnboardingCopy.discordPrivacyShort)
                .help(OnboardingCopy.discordPrivacy)
                .font(Onstage.caption)
                .foregroundStyle(Onstage.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Off, then Discord's one Status shows choice (`DiscordStatusChoice`).
    static let discordChoices: [DiscordStatusChoice?] = [nil] + DiscordStatusChoice.allCases.map(Optional.some)

    /// What Discord shows now: nil while its status is off.
    static func discord(_ extras: LunalyrExtras) -> DiscordStatusChoice? {
        guard extras.showsDiscordPresence else { return nil }
        return DiscordStatusChoice(text: extras.discordStatusText, showsLyric: extras.discordShowsLyric)
    }

    /// Off turns the status off; a choice turns it on showing that, writing
    /// the same two settings as Settings › Extras' Status shows.
    static func setDiscord(_ choice: DiscordStatusChoice?, extras: LunalyrExtras) {
        guard let choice else {
            extras.showsDiscordPresence = false
            return
        }
        let stored = choice.stored(keepingLyric: extras.discordShowsLyric)
        extras.discordStatusText = stored.text
        extras.discordShowsLyric = stored.showsLyric
        extras.showsDiscordPresence = true
    }
}
