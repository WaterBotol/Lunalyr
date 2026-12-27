import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var lyricsWanted: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests exercise parsing/render preparation without launching
        // desktop windows, onboarding, network font loading, capture or
        // Apple events to the user's music players.
        guard !AppRuntime.isUnitTesting else { return }
        AppFont.preload()
        // Before the menu-bar line makes its own item: the moon keeps its place.
        MenuBarItem.shared.start()
        DesktopWallpaperController.shared.start()
        ControlPanelController.shared.start()
        ChatChromeController.shared.start()
        ChatFullScreen.shared.start()
        // Hides the menu bar over a bare desktop (on for new installs).
        MenuBarCoverController.shared.start()
        FloatingLyricsController.shared.start()
        // A light round the screens over the windows (off until it is asked for).
        EdgeLightController.shared.start()
        // System audio is on by default, and macOS asks before Lunalyr may
        // hear it: on a first run that prompt waits until the welcome ends.
        if Self.capturesAudioAtLaunch(hasOnboarded: Settings.shared.hasOnboarded) {
            AudioReactiveController.shared.resumeIfEnabled()
        }
        LunalyrExtras.shared.start()
        KaraokePlayerSwap.shared.start()
        KaraokeScreen.shared.start()
        // The way out of the karaoke screen: follows the pointer while it is up.
        KaraokeExitModel.shared.start()
        KaraokeSongEnd.shared.start()
        // Hear mics through this Mac follows its switch, Karaoke and the
        // picks; off by default. Scoring's model is made now too, so
        // tonight's scores start when Karaoke is turned on.
        KaraokeMonitor.shared.start()
        _ = KaraokeScoringModel.shared
        // Learns songs' tunes while they play (off by default).
        KaraokeTuneLearner.shared.start()
        // The Cheer pad follows scoring's results for its automatic cheer
        // (off by default); it makes no sound until asked.
        KaraokeCheer.shared.start()
        MusicVideoController.shared.start()
        // Karaoke's drama compilations, for a song with no music video.
        KaraokeDramaReel.shared.start()
        QueueLookAhead.shared.start()
        AppUpdates.shared.startIfConfigured()
        // Begun as just wallpapers, and now lyrics are wanted: the pages about them, before macOS asks anything.
        lyricsWanted = WallpaperOnly.shared.$isOn.removeDuplicates().dropFirst().filter { !$0 }.receive(on: DispatchQueue.main).sink { _ in
            guard WallpaperOnly.shared.skippedLyrics, Settings.shared.hasOnboarded else { return }
            WallpaperOnly.shared.skippedLyrics = false
            OnboardingWindowController.shared.present(firstRun: false, steps: OnboardingFlow.lyricsAfterAll)
        }
        let onboarding = OnboardingRevision.decide(hasOnboarded: Settings.shared.hasOnboarded,
                                                   seen: OnboardingRevision.seen(in: .standard))
        // Before the welcome: a fresh install never sees What's new, and an
        // update that shows onboarding again skips the note under the menu
        // bar (the card still waits in the panel).
        WhatsNewState.appLaunched(hasOnboarded: Settings.shared.hasOnboarded, announces: onboarding != .afterUpdate)
        if onboarding == .afterUpdate {
            // Onboarding changed since this Mac went through it: shown once
            // after the update, as Show Welcome Again… shows it. Closing it
            // counts; quit with it open, and it shows again next launch.
            OnboardingWindowController.shared.present(firstRun: false) { _ in
                OnboardingRevision.markSeen(in: .standard)
            }
        }
        if !Settings.shared.hasOnboarded {
            // Onboarding explains the permission prompt before anything can
            // raise it: its music step starts following the players without
            // prompts, and Continue there lets macOS ask about the ones open
            // now. Finishing, by either button or by closing the window,
            // counts; quit with it open, and it shows again next launch.
            OnboardingWindowController.shared.present(firstRun: true) { ending in
                OnboardingWindowController.completeFirstRun(ending, models: .live)
                HoverState.shared.start()
                AudioReactiveController.shared.resumeIfEnabled()
            }
        } else {
            // Players macOS has not asked about yet wait until the user
            // plays something in them (or asks from the menu bar).
            NowPlayingMonitor.shared.start()
        }
        if Self.startsHoverAtLaunch(hasOnboarded: Settings.shared.hasOnboarded) {
            HoverState.shared.start()
        }
        // Links that launched the app run once everything above has started.
        LunalyrLinkRouter.shared.becameReady()
    }

    /// The desktop player reads the music player's queue as soon as it
    /// shows on hover. Before the first run's welcome has explained macOS's
    /// Automation prompt -- and before the player monitor has silently
    /// checked what was decided -- that read is the first Apple event to an
    /// open Music, and raises the prompt out of the blue. So on a first run
    /// the hover controls start once the welcome has finished.
    static func startsHoverAtLaunch(hasOnboarded: Bool) -> Bool { hasOnboarded }

    /// System audio capture, on by default for a new install, may raise
    /// macOS's System Audio Recording prompt as soon as music plays under a
    /// visualiser. On a first run it starts once the welcome has finished,
    /// so the prompt never interrupts it.
    static func capturesAudioAtLaunch(hasOnboarded: Bool) -> Bool { hasOnboarded }

    /// `lunalyr://` links, from a browser, Shortcuts or `open`. Unknown or
    /// malformed ones are ignored; a join is asked about before following.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !AppRuntime.isUnitTesting else { Self.openedWhileTesting.append(contentsOf: urls); return }
        LunalyrLinkRouter.shared.open(urls)
    }

    /// Links that reached this delegate in the unit tests, which check that
    /// SwiftUI's own app delegate passes `application(_:open:)` on to it.
    @MainActor static var openedWhileTesting: [URL] = []

    /// Opening Lunalyr again (from Applications, Spotlight or the Dock)
    /// is the way back when the menu-bar icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let navigation = LunalyrNavigation.shared
        if navigation.onboardingIsVisible() {
            navigation.bringOnboardingForward()
        } else {
            navigation.openSettings()
        }
        return true
    }

    /// The wallpaper lives in borderless windows that AppKit does not count,
    /// so closing the onboarding window would otherwise look like the last
    /// window closing and terminate the app mid-song.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
