import SwiftUI
@testable import VersoCustom

/// First run: each onboarding step and the access states it explains, in the
/// window it opens in (640 x 540, see-through title bar). Owned by the
/// onboarding builder; see UISnapshotTests.swift for how to add a case.
@MainActor
extension UISnapshotCatalogue {
    static var onboarding: [UISnapshotCase] {
        let every: [UISnapshotRenderer.Look] = [.light, .dark, .lightContrast, .darkContrast]
        return [
            step("onboarding/1-welcome", "Welcome: Sung sweep on the desktop; no Back on the first step", .welcome),
            step("onboarding/2-music", "Your music: Music open and allowed, Spotify not open", .music),
            step("onboarding/2-music-needs-consent", "Your music: macOS hasn't asked about Music; Continue will",
                 .music, player: .needsConsent),
            step("onboarding/2-music-denied", "Your music: Music refused in Automation, with its fix", .music,
                 looks: every, player: .denied),
            step("onboarding/2-music-not-running", "Your music: no player open", .music, player: .notRunning),
            step("onboarding/3-sound", "Sound: macOS hasn't asked about either; Continue will", .sound),
            step("onboarding/3-sound-allowed", "Sound: system audio heard and the microphone allowed", .sound,
                 sound: (.granted, .heard)),
            step("onboarding/3-sound-refused", "Sound: system audio asked (maybe refused), the microphone refused",
                 .sound, looks: every, sound: (.denied, .asked)),
            step("onboarding/4-look", "Look: the wallpaper types over the live preview", .look, player: .playing),
            step("onboarding/4-look-your-wallpaper", "Look: Your wallpaper (lyrics only)", .look,
                 prepare: { $0.settings.backgroundMode = .desktop }),
            step("onboarding/4-look-power-saving", "Look: Visualisers, held back by Low Power Mode", .look,
                 prepare: { scene in
                     scene.settings.backgroundMode = .visualizer
                     scene.settings.lowPowerModeOverride = true; scene.settings.respectLowPower = true
                 }),
            step("onboarding/4-look-layout", "Look › Layout: Custom Mix and four layouts as stills", .look,
                 lookPart: .layout),
            step("onboarding/4-look-layout-text-messages", "Look › Layout: Text messages chosen", .look,
                 looks: every, prepare: { $0.settings.lyricComposition = .textMessages }, lookPart: .layout),
            step("onboarding/4-look-layout-other", "Look › Layout: a layout not featured leads the row", .look,
                 prepare: { $0.settings.lyricComposition = .echo }, lookPart: .layout),
            step("onboarding/4-look-typeface", "Look › Typeface: the sample line in each face, Charter chosen", .look,
                 prepare: { $0.settings.fontChoice = .serif }, lookPart: .typeface),
            step("onboarding/4-look-video", "Look › Music video: off, YouTube search off", .look, lookPart: .video),
            step("onboarding/4-look-video-on", "Look › Music video: on, shown whole, YouTube search on", .look,
                 looks: every, prepare: { scene in
                     scene.settings.backgroundMode = .musicVideo
                     scene.settings.musicVideoFraming = .whole
                     scene.settings.musicVideoOnline = true
                 }, lookPart: .video),
            step("onboarding/5-lyrics", "Lyrics: sources, timing, readings and translations", .lyrics, looks: every),
            step("onboarding/6-karaoke", "Karaoke: the Stage look's recording (its countdown frame)", .karaoke),
            step("onboarding/6-karaoke-neon", "Karaoke: the Neon look's recording", .karaoke, karaokeLook: .neon),
            step("onboarding/7-extras", "Everywhere else, first run: extras and the menu bar; Open Settings is the default",
                 .extras, looks: every, player: .playing),
            step("onboarding/7-extras-on", "Everywhere else: the line in the menu bar, floating lyrics, Discord on",
                 .extras, prepare: { scene in
                     scene.extras.showsMenuBarLine = true
                     scene.extras.showsDiscordPresence = true
                 }, floating: true),
            step("onboarding/7-extras-again", "Everywhere else, shown again from Settings: Done just closes", .extras,
                 firstRun: false),
        ]
    }

    /// One step of onboarding in its window.
    private static func step(_ name: String, _ note: String, _ step: OnboardingFlow.Step,
                             looks: [UISnapshotRenderer.Look] = [.light, .dark], player: UISnapshotScene.Player = .idle,
                             firstRun: Bool = true,
                             prepare: @escaping @MainActor (UISnapshotScene) -> Void = { _ in },
                             lookPart: OnboardingFlow.LookPart = .wallpaper,
                             sound: (MicrophoneAccess, SystemAudioAccess) = (.notDetermined, .notAsked),
                             floating: Bool = false, karaokeLook: KaraokeLook = .stage) -> UISnapshotCase {
        UISnapshotCase(name, note: note, chrome: .onboardingWindow, size: .frame(LunalyrDesign.Layout.onboarding),
                       looks: looks, player: player, prepare: prepare,
                       view: { scene in onboardingView(scene, step: step, firstRun: firstRun, lookPart: lookPart,
                                                       sound: sound, floating: floating, karaokeLook: karaokeLook) })
    }

    /// The window onboarding draws in, configured as the app configures it.
    static var onboardingWindowChrome: UISnapshotRenderer.Chrome {
        .window(styleMask: OnboardingWindowController.styleMask, configure: OnboardingWindowController.configure)
    }

    /// A step with isolated stores: fixed sound access, and floating lyrics
    /// and on-device translation that only remember (never the app's own
    /// preferences).
    static func onboardingView(_ scene: UISnapshotScene, step: OnboardingFlow.Step, firstRun: Bool = true,
                               lookPart: OnboardingFlow.LookPart = .wallpaper,
                               sound: (MicrophoneAccess, SystemAudioAccess) = (.notDetermined, .notAsked),
                               floating: Bool = false, karaokeLook: KaraokeLook = .stage) -> some View {
        let flow = OnboardingFlow(models: scene.models, firstRun: firstRun, step: step,
                                  soundAccess: .fixed(microphone: sound.0, systemAudio: sound.1))
        flow.lookPart = lookPart
        flow.karaokeLook = karaokeLook
        flow.floatingLyrics = .fixed(floating)
        flow.machineTranslation = .fixed(true)
        flow.learnTunes = .fixed(true)
        return OnboardingView(flow: flow, previewDisplay: SettingsPreviewDisplay(size: UISnapshotDisplay.screen))
    }
}
