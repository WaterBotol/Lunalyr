import AppKit
import AVFoundation
import XCTest
@testable import VersoCustom

/// Onboarding (Sources/UI/Onboarding): what it promises, the order of its
/// steps, and above all that nothing asks a permission before the person
/// continues past the step that says it will.
final class WelcomeTests: XCTestCase {
    private let musicID = "com.apple.Music"

    @MainActor
    func testTheWelcomeExplainsThePromptAndTheWayBack() {
        let note = OnboardingCopy.permissionNote(installed: PlayerKind.allCases)
            + OnboardingCopy.permissionDetail(installed: PlayerKind.allCases)
        XCTAssertTrue(note.contains("macOS asks"))
        XCTAssertTrue(note.contains("only reads the song and its position"))
        for kind in PlayerKind.apps {
            XCTAssertTrue(note.contains(kind.displayName))
        }
        for service in WebService.allCases {
            XCTAssertTrue(note.contains(service.displayName))
        }
        XCTAssertTrue(OnboardingCopy.menuBarNote.contains("notch"))
        XCTAssertTrue(OnboardingCopy.menuBarNote.contains("Applications"))
        XCTAssertTrue(PlayerAccessStatus.denied.summary.contains("Privacy & Security › Automation"))
        let statuses: [PlayerAccessStatus] = [.granted, .denied, .notDetermined, .notRunning, .notInstalled, .unknown]
        XCTAssertEqual(Set(statuses.map(\.symbol)).count, statuses.count, "Each status reads differently")
        // What lyric services receive, as About › Privacy says.
        XCTAssertTrue(OnboardingCopy.sources.contains("title, artist, album and length"))
        XCTAssertTrue(OnboardingCopy.translations.contains("Lyrics are never sent anywhere to be translated"))
        XCTAssertEqual(OnboardingCopy.asksOnContinue([.appleMusic]), "macOS asks about Music when you continue.")
        XCTAssertEqual(OnboardingCopy.asksOnContinue([.appleMusic, .spotify]),
                       "macOS asks about Music and Spotify when you continue.")
        XCTAssertTrue(OnboardingCopy.timing(earlier: "⌃⌥⌘[", later: "⌃⌥⌘]").contains("⌃⌥⌘[ and ⌃⌥⌘]"))
        XCTAssertTrue(OnboardingCopy.doneFirstRun.hasPrefix("Open Settings"))
        XCTAssertTrue(OnboardingCopy.airPlay.contains("Automatic"), "AirPlay is followed under Player › Automatic")
    }

    func testPermissionStatusesMapFromAppleEventResults() {
        XCTAssertEqual(PlayerAccessStatus(status: 0), .granted)
        XCTAssertEqual(PlayerAccessStatus(status: -1743), .denied)
        XCTAssertEqual(PlayerAccessStatus(status: -1744), .notDetermined)
        XCTAssertEqual(PlayerAccessStatus(status: -600), .notRunning)
        XCTAssertEqual(PlayerAccessStatus(status: -50), .unknown)
    }

    @MainActor
    func testStepsRunInOrderWithNoWayBackFromTheFirst() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let flow = OnboardingFlow(models: rig.models, firstRun: true)
        XCTAssertEqual(flow.step, .welcome)
        XCTAssertFalse(flow.canGoBack, "Back is absent on the first step")
        flow.back()
        XCTAssertEqual(flow.step, .welcome)
        var visited = [flow.step]
        while !flow.isLastStep {
            flow.advance()
            visited.append(flow.step)
        }
        XCTAssertEqual(visited, OnboardingFlow.Step.allCases)
        XCTAssertEqual(visited, [.welcome, .music, .sound, .look, .lyrics, .karaoke, .extras])
        XCTAssertEqual(visited.map(\.title), ["Welcome", "Your music", "Sound & microphone", "Look", "Lyrics", "Karaoke",
                                              "Extras & menu bar"])
        flow.advance()
        XCTAssertEqual(flow.step, .extras, "Continue stops at the end")
        flow.back()
        XCTAssertEqual(flow.step, .karaoke)
        XCTAssertTrue(flow.canGoBack)
        XCTAssertEqual(OnboardingFlow.Step.music.position, "Step 2 of 7")
        XCTAssertEqual(OnboardingFlow.Step.extras.position, "Step 7 of 7")
    }

    /// The access step starts following the players without asking, so
    /// Allow Access… can reach them; Continue from it lets macOS ask about a
    /// running player it hasn't asked about, and about nothing else.
    @MainActor
    func testTheMusicStepFollowsSilentlyAndContinueAsksAboutUndecidedPlayers() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        rig.harness.permission.statuses[musicID] = OSStatus(AppleEventCode.wouldRequireConsent)
        let flow = OnboardingFlow(models: rig.models, firstRun: true)
        XCTAssertTrue(rig.harness.monitor.runningPlayers.isEmpty, "nothing is followed on the welcome step")

        flow.advance()
        rig.harness.scheduler.drain()
        XCTAssertEqual(flow.step, .music)
        XCTAssertEqual(rig.harness.monitor.runningPlayers, [.appleMusic], "the monitor found the running player")
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 0, "arriving at the step asks nothing")
        XCTAssertEqual(flow.playersMacOSWillAsk, [.appleMusic], "the step says macOS will ask about Music")

        // Back and forth again asks nothing either.
        flow.back()
        flow.advance()
        rig.harness.scheduler.drain()
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 0)

        flow.advance()
        rig.harness.scheduler.drain()
        XCTAssertEqual(flow.step, .sound)
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 1, "Continue raised macOS's prompt once")

        // Every later Continue leaves the players alone.
        while !flow.isLastStep { flow.advance() }
        rig.harness.scheduler.drain()
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 1)
    }

    @MainActor
    func testContinueLeavesDecidedUnfollowedAndClosedPlayersAlone() {
        // Allowed already: macOS has nothing to ask.
        let allowed = OnboardingRig()
        defer { allowed.tearDown() }
        let first = OnboardingFlow(models: allowed.models, firstRun: true, step: .welcome)
        first.advance()
        allowed.harness.scheduler.drain()
        XCTAssertTrue(first.playersMacOSWillAsk.isEmpty)
        first.advance()
        allowed.harness.scheduler.drain()
        XCTAssertEqual(allowed.harness.permission.prompts(musicID), 0)

        // Refused: only Open Privacy Settings can change that.
        let refused = OnboardingRig()
        defer { refused.tearDown() }
        refused.harness.permission.statuses[musicID] = OSStatus(AppleEventCode.notPermitted)
        let second = OnboardingFlow(models: refused.models, firstRun: true)
        second.advance()
        refused.harness.scheduler.drain()
        second.advance()
        refused.harness.scheduler.drain()
        XCTAssertEqual(refused.harness.permission.prompts(musicID), 0)

        // Undecided, but the person chose to follow Spotify only.
        let unfollowed = OnboardingRig()
        defer { unfollowed.tearDown() }
        unfollowed.harness.permission.statuses[musicID] = OSStatus(AppleEventCode.wouldRequireConsent)
        unfollowed.players.choice = .spotify
        let third = OnboardingFlow(models: unfollowed.models, firstRun: true)
        third.advance()
        unfollowed.harness.scheduler.drain()
        XCTAssertTrue(third.playersToAsk.isEmpty)
        third.advance()
        unfollowed.harness.scheduler.drain()
        XCTAssertEqual(unfollowed.harness.permission.prompts(musicID), 0)

        // Not open: nothing to ask until it is.
        let closed = OnboardingRig(running: [])
        defer { closed.tearDown() }
        let fourth = OnboardingFlow(models: closed.models, firstRun: true)
        fourth.advance()
        fourth.advance()
        closed.harness.scheduler.drain()
        XCTAssertTrue(closed.harness.permission.requests.allSatisfy { !$0.ask })
    }

    /// B1, B2: finishing by either button or by closing the window counts,
    /// follows the players (silently, if the music step was never reached),
    /// and only Open Settings opens Settings.
    @MainActor
    func testFinishingTheFirstRunCountsAndOnlyOpenSettingsOpensSettings() {
        for (ending, opensSettings) in [(OnboardingEnding.openSettings, true), (.done, false), (.closed, false)] {
            let rig = OnboardingRig()
            defer { rig.tearDown() }
            rig.harness.permission.statuses[musicID] = OSStatus(AppleEventCode.wouldRequireConsent)
            XCTAssertFalse(rig.models.settings.hasOnboarded)
            OnboardingWindowController.completeFirstRun(ending, models: rig.models, defaults: rig.defaults)
            rig.harness.scheduler.drain()
            XCTAssertTrue(rig.models.settings.hasOnboarded, "\(ending)")
            XCTAssertTrue(rig.defaults.bool(forKey: "hasOnboarded"), "saved under the same key")
            XCTAssertEqual(rig.harness.monitor.runningPlayers, [.appleMusic], "\(ending): following the players")
            XCTAssertEqual(rig.harness.permission.prompts(musicID), 0, "\(ending): without asking")
            XCTAssertEqual(rig.navigated, opensSettings ? ["settings"] : [], "\(ending)")
        }
    }

    @MainActor
    func testFinishingSaysHowItEndedAndShownAgainItJustCloses() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        var endings: [OnboardingEnding] = []
        let firstRun = OnboardingFlow(models: rig.models, firstRun: true, step: .extras) { endings.append($0) }
        firstRun.finish(.openSettings)
        firstRun.finish(.done)
        let again = OnboardingFlow(models: rig.models, firstRun: false, step: .extras) { endings.append($0) }
        again.finish(.openSettings)
        again.finish(.done)
        XCTAssertEqual(endings, [.openSettings, .done, .done, .done])
    }

    @MainActor
    func testTheWindowIsAFixedSizeWithASeeThroughTitleBarAndClosesWithCommandW() throws {
        let window = OnboardingWindow(contentRect: NSRect(origin: .zero, size: LunalyrDesign.Layout.onboarding),
                                      styleMask: OnboardingWindowController.styleMask, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        OnboardingWindowController.configure(window)
        XCTAssertEqual(window.title, "Welcome to Lunalyr", "VoiceOver and the Window menu name it")
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertTrue(window.styleMask.contains(.closable))
        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertFalse(window.styleMask.contains(.miniaturizable))
        XCTAssertEqual(window.frame.size, LunalyrDesign.Layout.onboarding, "640 x 540, title bar included")
        // Fits a 13-inch Air at its Larger Text resolution (1024 x 665) with room to spare.
        XCTAssertLessThan(window.frame.height, 665 - 37 - 66)

        let closing = CloseRecorder()
        window.delegate = closing
        let commandW = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                      timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                      characters: "w", charactersIgnoringModifiers: "w",
                                                      isARepeat: false, keyCode: 13))
        XCTAssertTrue(window.performKeyEquivalent(with: commandW))
        XCTAssertTrue(closing.closed, "⌘W closes it, which counts as finishing")
    }

    /// Drawing every step asks no permission, opens nothing and writes no
    /// shared preference: the snapshot harness and the app's own first
    /// frames rely on it.
    @MainActor
    func testDrawingTheStepsAsksNothingAndOpensNothing() throws {
        let scene = UISnapshotScene(player: .needsConsent)
        defer { scene.tearDown() }
        let shared = VersoCustom.Settings.shared.hasOnboarded
        let floating = FloatingLyricsOptions.shared.floats(among: FloatingFrame.connectedKeys())
        let translating = MachineTranslationOptions.shared.enabled
        // Every step, every part of the look step, and the last step both ways.
        var pages: [(OnboardingFlow.Step, OnboardingFlow.LookPart, Bool)] = OnboardingFlow.Step.allCases.map { ($0, .wallpaper, true) }
        pages += OnboardingFlow.LookPart.allCases.dropFirst().map { (.look, $0, true) }
        pages.append((.extras, .wallpaper, false))
        for (step, part, firstRun) in pages {
            let image = try UISnapshotRenderer.render(
                UISnapshotCatalogue.onboardingView(scene, step: step, firstRun: firstRun, lookPart: part)
                    .lunalyrModels(scene.models).defaultAppStorage(scene.defaults),
                chrome: UISnapshotCatalogue.onboardingWindowChrome, size: .frame(LunalyrDesign.Layout.onboarding),
                look: .light, pump: scene.pump)
            XCTAssertEqual(image.width, 1280, "\(step.title) \(part): drawn at 2x, 640 points wide")
            XCTAssertTrue(UISnapshotTests.hasContent(image), "\(step.title) \(part)")
        }
        XCTAssertEqual(FloatingLyricsOptions.shared.floats(among: FloatingFrame.connectedKeys()), floating,
                       "drawing never touches the app's floating lyrics")
        XCTAssertEqual(MachineTranslationOptions.shared.enabled, translating, "nor its on-device translation")
        XCTAssertEqual(scene.harness.permission.prompts(musicID), 0, "drawing never raises macOS's prompt")
        XCTAssertEqual(scene.navigated, [], "nor opens Settings or System Settings")
        XCTAssertEqual(VersoCustom.Settings.shared.hasOnboarded, shared)
        XCTAssertFalse(scene.settings.hasOnboarded, "showing a step isn't finishing")
    }

    @MainActor
    func testEverySymbolOnboardingNamesExists() {
        let symbols = ["checkmark.circle.fill", "info.circle", "leaf.fill", "airplayaudio", "shuffle"]
        for symbol in symbols {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), symbol)
        }
        let recording = try? XCTUnwrap(DiscordStatusRecording.image, "the Discord status recording is in the bundle")
        XCTAssertEqual(recording?.representations.first?.pixelsWide, 254)
        // A recorded still for every layout, and of today's menu-bar panel.
        for composition in LyricComposition.allCases {
            XCTAssertNotNil(OnboardingStill.layout(composition), "OnboardingLayout-\(composition.rawValue).jpg")
        }
        XCTAssertEqual(OnboardingStill.menuPanel?.representations.first?.pixelsWide, 480)
    }
    // MARK: The reworked steps

    /// The new steps' promises: music videos say what YouTube receives (the
    /// same words as Settings), and Discord what it talks to.
    func testTheNewStepsSayWhatIsSentAndWhere() {
        XCTAssertEqual(OnboardingCopy.youTubePrivacy, MusicVideoSection.privacyCaption)
        XCTAssertTrue(OnboardingCopy.youTubePrivacy.hasPrefix("Off by default"))
        XCTAssertTrue(OnboardingCopy.videoWallpaperCaption.contains("need nothing sent"))
        XCTAssertTrue(OnboardingCopy.discordPrivacy.hasPrefix("Off by default"))
        XCTAssertTrue(OnboardingCopy.discordPrivacy.contains("only to the Discord app on this Mac"))
        XCTAssertTrue(OnboardingCopy.discordPrivacy.contains("clears when playback stops"))
        XCTAssertTrue(OnboardingCopy.discordPrivacy.contains("Apple"), "the cover lookup is named")
        XCTAssertEqual(MusicVideoFraming.allCases.map(\.title), ["Fill the screen", "Show the whole video", "Whole video, ambient glow"])
        XCTAssertEqual(OnboardingCopy.layoutCaption(nil), "Custom Mix picks a layout to suit each song.")
        XCTAssertEqual(OnboardingCopy.layoutCaption(.hinge), LyricComposition.hinge.detail)
        XCTAssertEqual(OnboardingFlow.LookPart.allCases.map(\.title), ["Wallpaper", "Layout", "Typeface", "Video"])
        // Sentence case, no periods in titles.
        for step in OnboardingFlow.Step.allCases {
            XCTAssertFalse(step.title.hasSuffix("."), step.title)
            XCTAssertNotEqual(step.title, step.title.uppercased(), step.title)
        }
    }

    /// The switches write the real settings, here a throwaway suite: Discord
    /// under its own key, off until turned on; the music-video switch picks
    /// Music video and turns back to the look chosen before it.
    @MainActor
    func testTheNewSwitchesAreBoundToTheirSettings() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let extras = rig.models.extras
        XCTAssertFalse(extras.showsDiscordPresence, "off by default")
        XCTAssertNil(rig.defaults.object(forKey: "custom.discordPresence"))
        extras.showsDiscordPresence = true
        XCTAssertEqual(rig.defaults.object(forKey: "custom.discordPresence") as? Bool, true)
        XCTAssertTrue(LunalyrExtras(defaults: rig.defaults).showsDiscordPresence, "read back from the same suite")
        extras.showsDiscordPresence = false
        XCTAssertEqual(rig.defaults.object(forKey: "custom.discordPresence") as? Bool, false)

        let settings = rig.models.settings
        XCTAssertFalse(settings.musicVideoOnline, "searching YouTube is off by default")
        settings.backgroundMode = .pattern
        let videos = LookStep.videoWallpaper(settings)
        XCTAssertFalse(videos.wrappedValue)
        videos.wrappedValue = true
        XCTAssertEqual(settings.backgroundMode, .musicVideo)
        XCTAssertTrue(videos.wrappedValue)
        videos.wrappedValue = false
        XCTAssertEqual(settings.backgroundMode, .pattern, "back to the look chosen before")
        settings.musicVideoFraming = .whole
        XCTAssertEqual(rig.defaults.string(forKey: MusicVideoFraming.youTubeKey), "whole")
    }

    /// The look step's layouts: a few reworked ones, the one in use always
    /// among them; the chosen one plays its line a few times, then holds.
    @MainActor
    func testTheLookStepShowsTheLayoutInUse() {
        XCTAssertEqual(LayoutChoices.featured, [.portal, .mosaic, .torque, .textMessages])
        XCTAssertEqual(LayoutChoices.shown(current: nil), LayoutChoices.featured)
        XCTAssertEqual(LayoutChoices.shown(current: .portal), LayoutChoices.featured)
        let withEcho = LayoutChoices.shown(current: .echo)
        XCTAssertEqual(withEcho, [.echo, .portal, .mosaic, .textMessages], "the one in use leads; Text messages stays")
        XCTAssertEqual(LayoutChoices.more(shown: LayoutChoices.featured),
                       LookChoices.layouts.count - 1 - LayoutChoices.featured.count, "the rest, Custom Mix aside")
        XCTAssertEqual(LayoutThumbnail.time(after: 0), 0)
        XCTAssertEqual(LayoutThumbnail.time(after: LayoutThumbnail.cycle + 1), 1, accuracy: 0.0001)
        XCTAssertEqual(LayoutThumbnail.time(after: LayoutThumbnail.cycle * Double(LayoutThumbnail.plays) + 1),
                       LayoutThumbnail.held)
        XCTAssertEqual(LayoutThumbnail.words.count, SampleLyric.lines.flatMap { $0 }.count)

        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let flow = OnboardingFlow(models: rig.models, firstRun: true, step: .look)
        XCTAssertEqual(flow.lookPart, .wallpaper)
        flow.lookPart = .typeface
        flow.advance()
        flow.back()
        XCTAssertEqual(flow.lookPart, .typeface, "Back returns to the part that was showing")
    }

    // MARK: Recordings and the opening

    /// Every recording and its poster is in the app, with no audio track at
    /// all, at most 8 s and 960 px wide, and onboarding's media together
    /// (recordings, stills, the Discord recording and the opening) stay
    /// under 6 MB.
    func testTheRecordingsAreBundledSilentAndSmall() async throws {
        var bytes = 0
        for clip in OnboardingClip.allCases {
            let video = try XCTUnwrap(clip.videoURL, "\(clip.rawValue).mp4 is bundled")
            let poster = try XCTUnwrap(clip.posterURL, "\(clip.rawValue).jpg is bundled")
            let asset = AVURLAsset(url: video)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertTrue(audio.isEmpty, "\(clip.rawValue) has no audio track")
            let picture = try await asset.loadTracks(withMediaType: .video)
            XCTAssertEqual(picture.count, 1, clip.rawValue)
            let duration = try await asset.load(.duration)
            XCTAssertLessThanOrEqual(duration.seconds, 8.05, "\(clip.rawValue): 8 s at most")
            let size = try await picture[0].load(.naturalSize)
            XCTAssertLessThanOrEqual(size.width, 960, clip.rawValue)
            XCTAssertEqual(size.width / size.height, clip.aspect, accuracy: 0.01, clip.rawValue)
            for url in [video, poster] {
                bytes += try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            }
        }
        let stills = LyricComposition.allCases.map { "OnboardingLayout-\($0.rawValue)" } + [OnboardingStill.menuPanelName]
        for name in stills {
            let still = try XCTUnwrap(OnboardingStill.url(name), "\(name).jpg is bundled")
            bytes += try XCTUnwrap(still.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        }
        let gif = try XCTUnwrap(Bundle.main.url(forResource: DiscordStatusRecording.resource, withExtension: "gif"))
        bytes += try XCTUnwrap(gif.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let glass = try XCTUnwrap(WelcomeGlass.url)
        bytes += try XCTUnwrap(glass.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        XCTAssertLessThanOrEqual(bytes, 6_000_000, "onboarding's media: \(bytes) bytes")
        let glassAudio = try await AVURLAsset(url: glass).loadTracks(withMediaType: .audio)
        XCTAssertTrue(glassAudio.isEmpty, "the opening has no audio track either")
    }

    /// Recordings play only live, with motion allowed, in an active window
    /// and never in the test host; each fills its box around its focus.
    @MainActor
    func testRecordingsPlayOnlyWhenAllowedAndFillTheirBox() {
        XCTAssertTrue(OnboardingClip.plays(live: true, reduceMotion: false, windowActive: true, isUnitTesting: false))
        XCTAssertFalse(OnboardingClip.plays(live: true, reduceMotion: true, windowActive: true, isUnitTesting: false))
        XCTAssertFalse(OnboardingClip.plays(live: false, reduceMotion: false, windowActive: true, isUnitTesting: false))
        XCTAssertFalse(OnboardingClip.plays(live: true, reduceMotion: false, windowActive: false, isUnitTesting: false))
        XCTAssertFalse(OnboardingClip.plays(live: true, reduceMotion: false, windowActive: true))
        for clip in OnboardingClip.allCases {
            XCTAssertNotNil(clip.poster, clip.rawValue)
            for box in [CGSize(width: 392, height: 253), CGSize(width: 196, height: 64), CGSize(width: 176, height: 104)] {
                let frame = clip.frame(in: box)
                XCTAssertLessThanOrEqual(frame.minX, 0.001, "\(clip) \(box)")
                XCTAssertLessThanOrEqual(frame.minY, 0.001, "\(clip) \(box)")
                XCTAssertGreaterThanOrEqual(frame.maxX, box.width - 0.001, "\(clip) \(box)")
                XCTAssertGreaterThanOrEqual(frame.maxY, box.height - 0.001, "\(clip) \(box)")
                XCTAssertEqual(frame.width / frame.height, clip.aspect, accuracy: 0.001)
            }
        }
    }

    /// The opening: only on the welcome step, once per launch, never under
    /// Reduce Motion or in tests; the logo's tile about half the window high.
    @MainActor
    func testTheOpeningPlaysOnceOnTheWelcomeAndFillsHalfTheWindow() {
        XCTAssertTrue(WelcomeGlass.opensOnIntro(step: .welcome, reduceMotion: false, alreadyPlayed: false,
                                                isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(step: .music, reduceMotion: false, alreadyPlayed: false,
                                                 isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(step: .welcome, reduceMotion: true, alreadyPlayed: false,
                                                 isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(step: .welcome, reduceMotion: false, alreadyPlayed: true,
                                                 isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(step: .welcome, reduceMotion: false, alreadyPlayed: false,
                                                 isUnitTesting: false, hasVideo: false))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(step: .welcome, reduceMotion: false, alreadyPlayed: false),
                       "never in the test host")
        let window = LunalyrDesign.Layout.onboarding
        let side = WelcomeGlass.videoSide(in: window)
        XCTAssertLessThanOrEqual(side, window.height)
        XCTAssertEqual(side * WelcomeGlass.tileShare / window.height, 0.5, accuracy: 0.01)
    }


    // MARK: The typeface step

    /// A few faces that need no download, SF Pro first and chosen on a new
    /// install; Manrope only once it has loaded.
    @MainActor
    func testTheTypefaceStepOffersFacesThatNeedNoDownload() {
        XCTAssertEqual(OnboardingTypefaces.offered(manropeLoaded: false), [.appleMusic, .sans, .serif, .slab, .soft])
        XCTAssertEqual(OnboardingTypefaces.offered(manropeLoaded: true),
                       [.appleMusic, .manrope, .sans, .serif, .slab, .soft])
        for loaded in [false, true] {
            let offered = OnboardingTypefaces.offered(manropeLoaded: loaded)
            XCTAssertTrue((4...6).contains(offered.count))
            XCTAssertFalse(offered.contains(where: \.takesFamily), "Google Fonts and installed fonts stay in Settings")
            XCTAssertFalse(offered.contains(.auto))
        }
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        XCTAssertEqual(rig.models.settings.fontChoice, .appleMusic, "the default is preselected")
        XCTAssertEqual(OnboardingCopy.lookLater, "All of it stays in Settings › Look.")
    }

    /// The choice is both styles' typeface: the one being edited, and the
    /// kept Floating style, which the parked stores then draw.
    @MainActor
    func testTheTypefaceStepSetsBothLyricStyles() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let defaults = rig.defaults
        DefaultsMigration.run(defaults) // a new install: its Floating style is kept
        let settings = rig.models.settings
        let styles = LyricStyles(defaults: defaults, edited: LyricStyle(
            settings: settings, colours: rig.models.colours, highlights: rig.models.highlightColours, defaults: defaults),
            notifications: NotificationCenter())
        var reloads = 0
        let flow = OnboardingFlow(models: rig.models, firstRun: true, step: .look, styleDefaults: defaults,
                                  reloadStyles: { reloads += 1; styles.reloadParked() })
        flow.chooseTypeface(.serif)
        XCTAssertEqual(settings.fontChoice, .serif)
        XCTAssertEqual(defaults.string(forKey: "fontChoice"), "serif")
        XCTAssertEqual(LyricStyleProfiles(defaults: defaults).saved(.floating)?["fontChoice"] as? String, "serif")
        XCTAssertEqual(styles.style(for: .floating).settings.fontChoice, .serif)
        XCTAssertEqual(styles.style(for: .desktop).settings.fontChoice, .serif)
        XCTAssertEqual(reloads, 1)
        flow.chooseTypeface(.slab)
        XCTAssertEqual(styles.style(for: .floating).settings.fontChoice, .slab)
        // With the Floating style being edited, the Desktop one is kept: it
        // takes the choice too.
        let options = FloatingLyricsOptions(defaults: defaults) {
            settings.reloadLyricStyle(); styles.followEditing()
        }
        options.surface = .floating
        flow.chooseTypeface(.soft)
        XCTAssertEqual(styles.style(for: .floating).settings.fontChoice, .soft)
        XCTAssertEqual(styles.style(for: .desktop).settings.fontChoice, .soft)
        options.surface = .desktop
        XCTAssertEqual(settings.fontChoice, .soft)
    }

    /// An install whose Floating style was never kept starts it from the
    /// Desktop's, so it takes the choice from there.
    @MainActor
    func testTheTypefaceStepReachesAFloatingStyleNotYetKept() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let defaults = rig.defaults
        defaults.set(true, forKey: "hasOnboarded")
        DefaultsMigration.run(defaults)
        let styles = LyricStyles(defaults: defaults, edited: LyricStyle(
            settings: rig.models.settings, colours: rig.models.colours, highlights: rig.models.highlightColours,
            defaults: defaults), notifications: NotificationCenter())
        let flow = OnboardingFlow(models: rig.models, firstRun: false, step: .look, styleDefaults: defaults,
                                  reloadStyles: { styles.reloadParked() })
        XCTAssertEqual(styles.style(for: .floating).settings.fontChoice, .manrope, "the old default, kept")
        flow.chooseTypeface(.sans)
        XCTAssertNil(LyricStyleProfiles(defaults: defaults).saved(.floating))
        XCTAssertEqual(styles.style(for: .floating).settings.fontChoice, .sans)
    }
}

extension WelcomeTests {
    /// The names onboarding gives things are the app's own: the karaoke
    /// window, the lyric card row, the translation switch, the looks.
    @MainActor
    func testOnboardingNamesThingsAsTheAppDoes() {
        XCTAssertEqual(OnboardingCopy.karaokeControls, KaraokeControlsWindowController.title)
        XCTAssertEqual(OnboardingCopy.cardRow, LunalyrExtras.Titles.copyCard)
        XCTAssertEqual(OnboardingCopy.cardRow, MenuBarLyricCardRow.title)
        XCTAssertEqual(OnboardingCopy.translateOnMac, MachineTranslationCopy.toggle)
        XCTAssertEqual(OnboardingCopy.karaokeRecorded.map(\.title), ["Stage", "Neon"])
        for look in KaraokeLook.allCases where !OnboardingCopy.karaokeRecorded.contains(look) {
            XCTAssertTrue(OnboardingCopy.karaokeOtherLooks.contains(look.title), look.title)
        }
        XCTAssertEqual(KaraokeStep.clip(.stage), .karaokeStage)
        XCTAssertEqual(KaraokeStep.clip(.neon), .karaokeNeon)
        XCTAssertTrue(OnboardingCopy.karaoke.contains("menu bar"), "Karaoke is turned on in the menu bar, not here")
        XCTAssertEqual(OnboardingCopy.discordPrivacy.hasPrefix("Off by default"), true)
    }

    /// Discord's choice: Off, or what the status shows, written to the same
    /// two settings as Settings › Extras' Status shows.
    @MainActor
    func testTheDiscordChoiceWritesTheRealSettings() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let extras = rig.models.extras
        XCTAssertEqual(ExtrasStep.discordChoices.count, DiscordStatusChoice.allCases.count + 1)
        XCTAssertNil(ExtrasStep.discord(extras), "off by default")
        ExtrasStep.setDiscord(.song, extras: extras)
        XCTAssertTrue(extras.showsDiscordPresence)
        XCTAssertEqual(extras.discordStatusText, .song)
        XCTAssertFalse(extras.discordShowsLyric)
        XCTAssertEqual(ExtrasStep.discord(extras), .song)
        ExtrasStep.setDiscord(.songAndLyric, extras: extras)
        XCTAssertEqual(ExtrasStep.discord(extras), .songAndLyric)
        ExtrasStep.setDiscord(nil, extras: extras)
        XCTAssertFalse(extras.showsDiscordPresence)
        XCTAssertNil(ExtrasStep.discord(extras))
        XCTAssertEqual(rig.defaults.object(forKey: "custom.discordPresence") as? Bool, false)
        XCTAssertFalse(extras.shortcutsEnabled, "global shortcuts are off by default")
    }

    /// Floating lyrics and on-device translation are kept outside the
    /// models: a fixed switch only remembers, and a live one reads and
    /// writes through what it is given.
    @MainActor
    func testOutsideSwitchesWriteOnlyThroughWhatTheyAreGiven() {
        let fixed = OnboardingSwitch.fixed(false)
        XCTAssertFalse(fixed.isOn)
        fixed.isOn = true
        XCTAssertTrue(fixed.isOn)
        var stored = false
        var writes = 0
        let live = OnboardingSwitch(read: { stored }, write: { stored = $0; writes += 1 })
        live.isOn = false
        XCTAssertEqual(writes, 0, "setting what it already is writes nothing (Floating toggles)")
        live.isOn = true
        XCTAssertTrue(stored)
        XCTAssertEqual(writes, 1)
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let flow = OnboardingFlow(models: rig.models, firstRun: true)
        flow.floatingLyrics = .fixed(true)
        XCTAssertTrue(flow.floatingLyrics.isOn)
    }
}

/// Isolated stores around players that haven't been followed yet, as at
/// launch before onboarding's music step: a preferences suite of its own,
/// fake players (no Apple event is ever sent) and navigation that records.
@MainActor
final class OnboardingRig {
    let suite = "LunalyrOnboardingTests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let players: PlayerOptions
    let harness: PlayerHarness
    let models: LunalyrModels
    private(set) var navigated: [String] = []

    init(running: Set<String> = ["com.apple.Music"]) {
        defaults = UserDefaults(suiteName: suite)!
        players = PlayerOptions(defaults: defaults)
        var services = NowPlayingServices.offline
        services.followedPlayers = players.playersPublisher
        harness = PlayerHarness(running: running, services: services)
        let navigation = LunalyrNavigation(presentSettings: {}, presentOnboarding: {}, onboardingIsVisible: { false },
                                           bringOnboardingForward: {}, openURL: { _ in })
        models = LunalyrModels(
            settings: VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter()),
            colours: LyricColourOptions(defaults: defaults), highlightColours: LyricHighlightOptions(defaults: defaults),
            styleMemory: StyleMemory(defaults: defaults),
            extras: LunalyrExtras(defaults: defaults),
            hotkeys: GlobalHotkeys(defaults: defaults, registrar: .init(register: { _, _, _ in true }, unregister: { _ in })),
            desktop: DesktopOptions(defaults: defaults), players: players,
            visualizer: VisualizerPreferences(defaults: defaults), offsets: SongOffsets(defaults: defaults),
            nowPlaying: harness.monitor, audio: AudioReactiveController(environment: UISnapshotScene.captureEnvironment()),
            updates: AppUpdates(defaults: defaults), navigation: navigation, installedPlayers: [.appleMusic, .spotify])
        navigation.presentSettings = { [weak self] in self?.navigated.append("settings") }
        navigation.openURL = { [weak self] url in self?.navigated.append(url.absoluteString) }
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }
}

private final class CloseRecorder: NSObject, NSWindowDelegate {
    private(set) var closed = false
    func windowWillClose(_ notification: Notification) { closed = true }
}
