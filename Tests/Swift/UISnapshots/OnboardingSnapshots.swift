import SwiftUI
@testable import VersoCustom

/// The welcome: each step and the access states it explains, in the window
/// it opens in (640 x 540, see-through title bar). See UISnapshotTests.swift
/// for how to add a case.
@MainActor
extension UISnapshotCatalogue {
    static var onboarding: [UISnapshotCase] {
        let every: [UISnapshotRenderer.Look] = [.light, .dark, .lightContrast, .darkContrast]
        return [
            step("onboarding/1-welcome", "What Lunalyr does; no Back on the first step", .welcome),
            step("onboarding/1-purpose", "A new install: lyrics, or just wallpapers", .purpose),
            step("onboarding/1-purpose-wallpapers", "Just wallpapers chosen: three dots left", .purpose) { flow in flow.choose(justWallpapers: true) },
            step("onboarding/3-wallpaper", "Just wallpapers: a background", .wallpaper) { flow in
                flow.alone.isOn = true
                flow.models.settings.scene = .album(.flock)
            },
            step("onboarding/5-menu-bar-wallpapers", "Just wallpapers: where to find Lunalyr", .menuBar) { flow in flow.alone.isOn = true },
            step("onboarding/2-permissions", "Music open and allowed, Spotify not open", .permissions),
            step("onboarding/2-permissions-needs-consent", "macOS hasn't asked about Music; Continue will", .permissions, looks: every, player: .needsConsent),
            step("onboarding/2-permissions-denied", "Music refused in Automation, with its fix", .permissions, looks: every, player: .denied, sound: .asked, microphone: .refused),
            step("onboarding/2-permissions-browser", "The browser switch on, sound and the microphone allowed", .permissions, sound: .heard, microphone: .allowed) { flow in
                flow.models.players.followsWebPlayers = true
            },
            step("onboarding/3-look", "Book, as on a new install", .look),
            step("onboarding/3-look-picked", "A ready-made look picked", .look, looks: every) { flow in
                if let look = Look.ready.dropFirst(2).first { flow.choose(.look(look)) }
            },
            step("onboarding/3-look-own", "A look of one's own, shown again", .look, firstRun: false, opening: { models, defaults in
                models.settings.lyricComposition = .hinge
                models.settings.backgroundMode = .visualizer
                LookStore(defaults: defaults, settings: models.settings, highlights: models.highlightColours).saveCurrent(as: "My Look")
            }),
            step("onboarding/3-look-own-mix", "A look of one's own with a mix", .look, firstRun: false, opening: { models, defaults in
                models.settings.lyricComposition = nil
                models.settings.backgroundMode = .visualizer
                LookStore(defaults: defaults, settings: models.settings, highlights: models.highlightColours).saveCurrent(as: "My Look")
            }),
            step("onboarding/4-discord", "Off, as on a new install", .discord, looks: every),
            step("onboarding/4-discord-waiting", "On, Discord not open", .discord) { flow in
                flow.models.extras.showsDiscordPresence = true
                flow.models.extras.discordStatus = .waitingForDiscord
            },
            step("onboarding/4-discord-connected", "On and connected, listening along set up", .discord) { flow in
                flow.models.extras.showsDiscordPresence = true
                flow.models.extras.discordStatus = .connected(name: "Maya")
                flow.models.extras.listenRelayURL = "https://lunalyr-relay.example.workers.dev"
            },
            step("onboarding/5-menu-bar", "First run: Done, and Open Settings beside it", .menuBar, looks: every),
            step("onboarding/5-menu-bar-again", "Shown again from Settings: Done just closes", .menuBar, firstRun: false),
        ]
    }

    /// One step in its window.
    private static func step(_ name: String, _ note: String, _ step: OnboardingFlow.Step,
                             looks: [UISnapshotRenderer.Look] = [.light, .dark], player: UISnapshotScene.Player = .idle,
                             firstRun: Bool = true, sound: SystemAudioAccess = .notAsked, microphone: MicrophoneAccess.State = .notAsked,
                             opening: @escaping @MainActor (LunalyrModels, UserDefaults) -> Void = { _, _ in },
                             prepare: @escaping @MainActor (OnboardingFlow) -> Void = { _ in }) -> UISnapshotCase {
        UISnapshotCase(name, note: note, chrome: .onboardingWindow, size: .frame(LunalyrDesign.Layout.onboarding),
                       looks: looks, player: player,
                       view: { scene in
                           opening(scene.models, scene.defaults)
                           return onboardingView(scene, step: step, firstRun: firstRun, sound: sound, microphone: microphone, prepare: prepare)
                       })
    }

    /// The window the welcome draws in, configured as the app configures it.
    static var onboardingWindowChrome: UISnapshotRenderer.Chrome {
        .window(styleMask: OnboardingWindowController.styleMask, configure: OnboardingWindowController.configure)
    }

    /// A step with isolated stores and fixed answers for sound and the
    /// microphone (never the app's own).
    static func onboardingView(_ scene: UISnapshotScene, step: OnboardingFlow.Step, firstRun: Bool = true,
                               sound: SystemAudioAccess = .notAsked, microphone: MicrophoneAccess.State = .notAsked,
                               prepare: @MainActor (OnboardingFlow) -> Void = { _ in }) -> some View {
        let flow = OnboardingFlow(models: scene.models, firstRun: firstRun, steps: step == .purpose ? OnboardingFlow.new : step == .wallpaper ? [.welcome, .purpose] + OnboardingFlow.wallpapers : OnboardingFlow.usual, step: step, soundAccess: .fixed(sound),
                                  microphone: .fixed(microphone), defaults: scene.defaults)
        prepare(flow)
        return OnboardingView(flow: flow)
    }
}
