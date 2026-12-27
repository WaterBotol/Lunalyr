import AppKit
import AVFoundation
import XCTest
@testable import VersoCustom

/// Onboarding (Sources/UI/Onboarding): what it promises, the order of its
/// steps, and above all that nothing asks a permission before the person
/// continues past the step that says it will.
final class WelcomeTests: XCTestCase {
    private let musicID = "com.apple.Music"
    private let safariID = "com.apple.Safari"

    @MainActor
    func testTheWelcomeExplainsThePromptAndTheWayBack() {
        XCTAssertTrue(OnboardingCopy.permissions.contains("macOS checks with you"))
        XCTAssertTrue(OnboardingCopy.permissions.contains("System Settings"))
        XCTAssertTrue(OnboardingCopy.microphoneUse.hasPrefix("Only"), "karaoke's, and no one else's")
        for service in WebService.allCases { XCTAssertTrue(OnboardingCopy.browserNote.contains(service.displayName)) }
        XCTAssertTrue(OnboardingCopy.menuBar.contains("notch"))
        XCTAssertTrue(OnboardingCopy.menuBar.contains("Applications"))
        XCTAssertTrue(OnboardingCopy.menuBar.contains("the guide"))
        XCTAssertTrue(OnboardingCopy.discord.contains("off until you turn it on"))
        XCTAssertTrue(OnboardingCopy.discordNeeds.contains("Discord app"))
        XCTAssertTrue(OnboardingCopy.discordHelp.contains("Activity Privacy"))
        XCTAssertTrue(OnboardingCopy.listenAlongNote.contains("server of yours"))
        XCTAssertTrue(PlayerAccessStatus.denied.summary.contains("Privacy & Security › Automation"))
        let statuses: [PlayerAccessStatus] = [.granted, .denied, .notDetermined, .notRunning, .notInstalled, .unknown]
        XCTAssertEqual(Set(statuses.map(\.symbol)).count, statuses.count, "Each status reads differently")
        XCTAssertEqual(OnboardingCopy.asksOnContinue([.appleMusic, .spotify]),
                       "macOS asks about Music and Spotify when you click Continue.")
    }

    /// Plain words: sentence case, no full stop in a title, no dashes that
    /// read as written by a machine, and never more than a few sentences.
    func testTheWelcomeIsShortAndPlain() {
        XCTAssertLessThanOrEqual(OnboardingFlow.usual.count, 5)
        for step in OnboardingFlow.Step.allCases {
            XCTAssertFalse(step.title.hasSuffix("."), step.title)
            XCTAssertLessThanOrEqual(step.title.count, 40, step.title)
        }
        for text in [OnboardingCopy.welcome, OnboardingCopy.permissions, OnboardingCopy.look,
                     OnboardingCopy.discord, OnboardingCopy.menuBar] {
            XCTAssertFalse(text.contains("—"), text)
            XCTAssertLessThanOrEqual(text.count, 200, text)
        }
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
        XCTAssertTrue(flow.isFirstStep, "Back is absent on the first step")
        flow.back()
        XCTAssertEqual(flow.step, .welcome)
        var visited = [flow.step]
        while !flow.isLastStep {
            flow.advance()
            visited.append(flow.step)
        }
        XCTAssertEqual(visited, [.welcome, .permissions, .look, .discord, .menuBar])
        XCTAssertEqual(visited, OnboardingFlow.usual)
        flow.advance()
        XCTAssertEqual(flow.step, .menuBar, "Continue stops at the end")
        XCTAssertEqual(flow.position, "Step 5 of 5")
        flow.back()
        XCTAssertEqual(flow.step, .discord)
        XCTAssertEqual(flow.position, "Step 4 of 5")
    }

    /// The flow walks its own list: another step can come first, and what
    /// follows the one on screen can be swapped.
    @MainActor
    func testTheStepsCanStartElsewhereAndSkipTheRest() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let short = OnboardingFlow(models: rig.models, firstRun: true, steps: [.look, .menuBar])
        XCTAssertEqual(short.step, .look)
        XCTAssertTrue(short.isFirstStep)
        XCTAssertEqual(short.position, "Step 1 of 2")
        short.advance()
        XCTAssertTrue(short.isLastStep)
        XCTAssertTrue(rig.harness.monitor.runningPlayers.isEmpty, "without the permissions, no player is followed yet")

        let flow = OnboardingFlow(models: rig.models, firstRun: true)
        flow.follow([.look, .welcome, .menuBar])
        XCTAssertEqual(flow.steps, [.welcome, .look, .menuBar], "a step already passed isn't walked twice")
        flow.advance()
        XCTAssertEqual(flow.step, .look)
        flow.follow([.menuBar])
        flow.advance()
        XCTAssertEqual(flow.position, "Step 3 of 3")
        flow.back()
        flow.back()
        XCTAssertEqual(flow.step, .welcome)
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
        XCTAssertEqual(flow.step, .permissions)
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
        XCTAssertEqual(flow.step, .look)
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 1, "Continue raised macOS's prompt once")

        // Every later Continue leaves the players alone.
        while !flow.isLastStep { flow.advance() }
        rig.harness.scheduler.drain()
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 1)
    }

    /// "I play music in a browser": Continue then asks about the open
    /// browser as well, and says so first. Off, browsers are left alone.
    @MainActor
    func testContinueAsksAboutAnOpenBrowserOnlyWithTheSwitchOn() {
        let rig = OnboardingRig(running: ["com.apple.Music", safariID], installed: [.appleMusic, .safari])
        defer { rig.tearDown() }
        rig.harness.permission.statuses[safariID] = OSStatus(AppleEventCode.wouldRequireConsent)
        let flow = OnboardingFlow(models: rig.models, firstRun: true)
        flow.advance()
        rig.harness.scheduler.drain()
        XCTAssertTrue(flow.playersToAsk.isEmpty, "the switch is off")
        rig.players.followsWebPlayers = true
        rig.harness.scheduler.drain()
        XCTAssertEqual(flow.playersMacOSWillAsk, [.safari])
        XCTAssertEqual(rig.harness.permission.prompts(safariID), 0, "turning it on asks nothing yet")
        flow.advance()
        rig.harness.scheduler.drain()
        XCTAssertEqual(rig.harness.permission.prompts(safariID), 1)
        XCTAssertEqual(rig.harness.permission.prompts(musicID), 0)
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
        let firstRun = OnboardingFlow(models: rig.models, firstRun: true, step: .menuBar) { endings.append($0) }
        firstRun.finish(.openSettings)
        firstRun.finish(.done)
        let again = OnboardingFlow(models: rig.models, firstRun: false, step: .menuBar) { endings.append($0) }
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
        let look = LookStore.shared.current
        for (step, firstRun) in OnboardingFlow.usual.map({ ($0, true) }) + [(.menuBar, false)] {
            let image = try UISnapshotRenderer.render(
                UISnapshotCatalogue.onboardingView(scene, step: step, firstRun: firstRun)
                    .lunalyrModels(scene.models).defaultAppStorage(scene.defaults),
                chrome: UISnapshotCatalogue.onboardingWindowChrome, size: .frame(LunalyrDesign.Layout.onboarding),
                look: .light, pump: scene.pump)
            XCTAssertEqual(image.width, 1280, "\(step.title): drawn at 2x, 640 points wide")
            XCTAssertTrue(UISnapshotTests.hasContent(image), step.title)
        }
        XCTAssertEqual(LookStore.shared.current, look, "drawing never touches the app's look")
        XCTAssertEqual(scene.harness.permission.prompts(musicID), 0, "drawing never raises macOS's prompt")
        XCTAssertEqual(scene.navigated, [], "nor opens Settings or System Settings")
        XCTAssertEqual(VersoCustom.Settings.shared.hasOnboarded, shared)
        XCTAssertFalse(scene.settings.hasOnboarded, "showing a step isn't finishing")
    }

    // MARK: The look

    /// A new install starts on Book, the first tile. Picking a look is the
    /// same as picking it in Settings, on the welcome's own settings; Book
    /// and A mix bring back the background there was.
    @MainActor
    func testPickingALookAppliesIt() throws {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let settings = rig.models.settings
        let flow = OnboardingFlow(models: rig.models, firstRun: true, step: .look, defaults: rig.defaults)
        XCTAssertFalse(flow.looks === LookStore.shared, "a test's looks are its own")
        XCTAssertEqual(settings.lyricComposition, .book)
        XCTAssertEqual(flow.chosenTile, .book, "a new install starts on Book")
        XCTAssertEqual(flow.offeredTiles, [.book, .mix] + Look.ready.prefix(4).map(OnboardingFlow.LookTile.look))
        let background = settings.backgroundMode, opened = flow.looks.liveValues
        flow.choose(.book)
        XCTAssertEqual(flow.looks.liveValues, opened, "clicking what is chosen changes nothing")
        XCTAssertNil(flow.looks.current)

        let first = try XCTUnwrap(Look.ready.first)
        flow.choose(.look(first))
        XCTAssertEqual(settings.playingMix, first.values.mix)
        XCTAssertEqual(settings.backgroundMode, background, "a mix leaves the background")
        XCTAssertEqual(flow.chosenTile, .look(first))

        flow.choose(.mix)
        XCTAssertEqual(flow.chosenTile, .mix)
        XCTAssertTrue(settings.takesTurns)
        XCTAssertEqual(settings.backgroundMode, background, "and the background is what it was before trying looks")
        flow.choose(.look(first))
        flow.choose(.book)
        XCTAssertEqual(flow.looks.liveValues, opened)
        XCTAssertNil(flow.looks.current)

        // One picked in Settings meanwhile shows among them too.
        let last = try XCTUnwrap(Look.earlier.last)
        flow.looks.apply(last)
        XCTAssertEqual(flow.offeredTiles.count, 6)
        XCTAssertEqual(flow.offeredTiles.last, .look(last), "the look in use is always among them")
    }

    /// Shown again to someone with a look of their own: it is among the
    /// tiles, named and pictured as theirs, only while it is really what
    /// shows; and trying the others never loses it.
    @MainActor
    func testTheirOwnLookIsAmongThemWhileItIsWhatShows() throws {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let settings = rig.models.settings
        let store = LookStore(defaults: rig.defaults, settings: settings, highlights: rig.models.highlightColours)
        settings.lyricComposition = .hinge
        settings.backgroundMode = .pattern
        let mine = store.saveCurrent(as: "My Look")
        let flow = OnboardingFlow(models: rig.models, firstRun: false, step: .look, defaults: rig.defaults)
        XCTAssertEqual(flow.chosenTile, .look(mine))
        XCTAssertEqual(flow.offeredTiles.last, .look(mine))
        flow.choose(.book)
        XCTAssertEqual(flow.chosenTile, .book)
        XCTAssertEqual(settings.backgroundMode, .pattern, "Book keeps their background")
        XCTAssertEqual(flow.offeredTiles.last, .look(mine), "still there to go back to")
        flow.choose(.look(mine))
        XCTAssertEqual(settings.lyricComposition, .hinge)
        XCTAssertEqual(flow.chosenTile, .look(mine))

        // Changed since: no longer that look, and Book is Book.
        settings.lyricComposition = .book
        XCTAssertEqual(OnboardingFlow(models: rig.models, firstRun: false, defaults: rig.defaults).chosenTile, .book)
        settings.lyricComposition = .torque
        let own = OnboardingFlow(models: rig.models, firstRun: false, defaults: rig.defaults)
        XCTAssertEqual(own.chosenTile, .own(.torque))
        own.choose(.mix)
        own.choose(.own(.torque))
        XCTAssertEqual(settings.lyricComposition, .torque)
    }

    @MainActor
    func testEveryLayoutHasItsPicture() {
        for composition in LyricComposition.allCases {
            XCTAssertNotNil(OnboardingStill.layout(composition), "OnboardingLayout-\(composition.rawValue).jpg")
        }
        XCTAssertEqual(LayoutThumbnail.time(after: 0), 0)
        XCTAssertEqual(LayoutThumbnail.time(after: LayoutThumbnail.cycle + 1), 1, accuracy: 0.0001)
        XCTAssertEqual(LayoutThumbnail.time(after: LayoutThumbnail.cycle * Double(LayoutThumbnail.plays) + 1), LayoutThumbnail.held)
    }

    // MARK: Clips and the opening

    /// Every clip there is has its picture. A film, once there is one, is silent, 3
    /// to 8 seconds, the shape it is shown at and no wider than twice that;
    /// all of them together stay under 15 MB.
    func testTheClipsAreBundledSilentAndSmall() async throws {
        XCTAssertLessThan(AppClip.allCases.count, 10)
        var bytes = 0
        // Not recorded yet: the pages it belongs to are laid out without it.
        let waiting = AppClip.allCases.filter { !$0.exists }
        XCTAssertTrue(waiting.allSatisfy { $0 == .discord }, "\(waiting)")
        for clip in AppClip.allCases where clip.exists {
            let picture = try XCTUnwrap(clip.picture, "\(clip.file).jpg is bundled")
            bytes += try XCTUnwrap(picture.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            let still = try XCTUnwrap(NSImageRep(contentsOf: picture), clip.file)
            XCTAssertGreaterThanOrEqual(CGFloat(still.pixelsWide), clip.size.width * 1.5, "\(clip.file).jpg is sharp enough")
            guard let film = clip.film else { continue }
            bytes += try XCTUnwrap(film.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            let asset = AVURLAsset(url: film)
            let sound = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertTrue(sound.isEmpty, "\(clip.file) has no sound track")
            let tracks = try await asset.loadTracks(withMediaType: .video)
            XCTAssertEqual(tracks.count, 1, clip.file)
            let duration = try await asset.load(.duration)
            XCTAssertGreaterThanOrEqual(duration.seconds, 2.95, clip.file)
            XCTAssertLessThanOrEqual(duration.seconds, 8.05, clip.file)
            let size = try await tracks[0].load(.naturalSize)
            XCTAssertLessThanOrEqual(size.width, clip.size.width * 2, clip.file)
            XCTAssertEqual(size.width / size.height, clip.size.width / clip.size.height, accuracy: 0.06, clip.file)
        }
        XCTAssertLessThanOrEqual(bytes, 15_000_000, "the clips: \(bytes) bytes")
        let glass = try XCTUnwrap(WelcomeGlass.url)
        let glassSound = try await AVURLAsset(url: glass).loadTracks(withMediaType: .audio)
        XCTAssertTrue(glassSound.isEmpty, "the opening has no sound track either")
    }

    /// A film put in the folder by itself is enough: its own first frame
    /// stands for it until it plays. A page whose clip has nothing yet is
    /// laid out without one.
    @MainActor
    func testAFilmNeedsNoPictureAndAMissingClipNoPage() throws {
        let film = try XCTUnwrap(AppClip.karaoke.film)
        let frame = try XCTUnwrap(AppClip.firstFrame(of: film))
        XCTAssertGreaterThan(frame.size.width, 600)
        XCTAssertNil(AppClip.firstFrame(of: film.deletingLastPathComponent().appendingPathComponent("Clip-none.mp4")))
        for topic in GuideTopic.allCases {
            let page = topic.page
            XCTAssertEqual(page.shownClip, page.clip?.exists == true ? page.clip : nil, topic.rawValue)
        }
        XCTAssertEqual(GuideTopic.discord.page.clip, .discord, "waiting for its film")
    }

    /// Films play only live, with motion allowed, in an active window and
    /// never in the test host.
    func testFilmsPlayOnlyWhenAllowed() {
        XCTAssertTrue(AppClip.plays(live: true, reduceMotion: false, windowActive: true, isUnitTesting: false))
        XCTAssertFalse(AppClip.plays(live: true, reduceMotion: true, windowActive: true, isUnitTesting: false))
        XCTAssertFalse(AppClip.plays(live: false, reduceMotion: false, windowActive: true, isUnitTesting: false))
        XCTAssertFalse(AppClip.plays(live: true, reduceMotion: false, windowActive: false, isUnitTesting: false))
        XCTAssertFalse(AppClip.plays(live: true, reduceMotion: false, windowActive: true))
    }

    /// The opening: only on the first step, once per launch, never under
    /// Reduce Motion or in tests; the logo's tile about half the window high.
    @MainActor
    func testTheOpeningPlaysOnceOnTheWelcomeAndFillsHalfTheWindow() {
        XCTAssertTrue(WelcomeGlass.opensOnIntro(firstStep: true, reduceMotion: false, alreadyPlayed: false,
                                                isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(firstStep: false, reduceMotion: false, alreadyPlayed: false,
                                                 isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(firstStep: true, reduceMotion: true, alreadyPlayed: false,
                                                 isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(firstStep: true, reduceMotion: false, alreadyPlayed: true,
                                                 isUnitTesting: false, hasVideo: true))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(firstStep: true, reduceMotion: false, alreadyPlayed: false,
                                                 isUnitTesting: false, hasVideo: false))
        XCTAssertFalse(WelcomeGlass.opensOnIntro(firstStep: true, reduceMotion: false, alreadyPlayed: false),
                       "never in the test host")
        let window = LunalyrDesign.Layout.onboarding
        let side = WelcomeGlass.videoSide(in: window)
        XCTAssertLessThanOrEqual(side, window.height)
        XCTAssertEqual(side * WelcomeGlass.tileShare / window.height, 0.5, accuracy: 0.01)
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

    init(running: Set<String> = ["com.apple.Music"], installed: [PlayerKind] = [.appleMusic, .spotify], sound: SoundAccess? = nil) {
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
            updates: AppUpdates(defaults: defaults), navigation: navigation, soundAccess: sound, installedPlayers: installed)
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
