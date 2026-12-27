import XCTest
@testable import VersoCustom

/// The welcome's permissions page: everything macOS asks in one place, and
/// nothing asked but what is pressed. Every access here gives a fixed
/// answer, so no test raises a prompt.
final class OnboardingSoundTests: XCTestCase {
    /// Continue asks about the music apps only: system audio and the
    /// microphone are optional, and wait for their own buttons.
    @MainActor
    func testContinueNeverAsksForWhatIsOptional() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let log = SoundAccessLog()
        var microphone = 0
        let sound = SoundAccess.fixed(log: log), mic = MicrophoneAccess.fixed { microphone += 1 }
        let flow = OnboardingFlow(models: rig.models, firstRun: true, soundAccess: sound, microphone: mic)
        while !flow.isLastStep { flow.advance() }
        sound.refresh()
        mic.refresh()
        XCTAssertEqual(log.asked, [], "neither looking nor Continue asks")
        XCTAssertEqual(microphone, 0)
        sound.ask()
        sound.ask()
        XCTAssertEqual(log.asked, ["systemAudio"], "once, from its button")
        mic.ask()
        XCTAssertEqual(microphone, 1)
        flow.finish(.done)
        XCTAssertEqual(log.asked.last, "stop", "the quiet tap stops with the welcome")
        XCTAssertFalse(sound.asking)
    }

    /// What macOS has already asked about isn't asked again.
    @MainActor
    func testWhatIsDecidedIsNotAskedAgain() {
        let log = SoundAccessLog()
        SoundAccess.fixed(.heard, log: log).ask()
        XCTAssertEqual(log.asked, [])
        var microphone = 0
        MicrophoneAccess.fixed(.allowed) { microphone += 1 }.ask()
        MicrophoneAccess.fixed(.refused) { microphone += 1 }.ask()
        XCTAssertEqual(microphone, 0)
    }

    /// System audio left alone on a first run stays off, so macOS doesn't
    /// ask out of the blue at the first song; pressed, it stays on.
    @MainActor
    func testSoundLeftUnaskedStaysOffAfterTheFirstRun() {
        let skipped = OnboardingRig()
        defer { skipped.tearDown() }
        XCTAssertTrue(skipped.models.settings.audioReactiveEnabled, "a new install's default")
        OnboardingWindowController.completeFirstRun(.done, models: skipped.models, defaults: skipped.defaults)
        XCTAssertFalse(skipped.models.settings.audioReactiveEnabled)
        for answered in [SystemAudioAccess.asked, .heard] {
            let rig = OnboardingRig(sound: .fixed(answered))
            defer { rig.tearDown() }
            OnboardingWindowController.completeFirstRun(.done, models: rig.models, defaults: rig.defaults)
            XCTAssertTrue(rig.models.settings.audioReactiveEnabled, "\(answered)")
        }
    }

    /// One button a row, and a word where there is nothing to press.
    func testEveryStateHasAWordOrAButtonAndNeverBoth() {
        let states: [AccessState] = [.allowed, .refused, .notAsked, .asking, .later("Asked when you open it"), .asked, .checking]
        for state in states { XCTAssertNotEqual(state.words == nil, state.button == nil, "\(state)") }
        XCTAssertEqual(AccessState(PlayerAccessStatus.notDetermined).button, "Allow…")
        XCTAssertEqual(AccessState(PlayerAccessStatus.denied).button, "Open Privacy Settings")
        XCTAssertEqual(AccessState(SystemAudioAccess.notAsked, asking: true), .asking)
        XCTAssertEqual(AccessState(SystemAudioAccess.asked, asking: true), .asked)
        XCTAssertEqual(AccessState(MicrophoneAccess.State.refused, asking: false), .refused)
    }

    /// The Discord switch says what it needs, then how it stands.
    @MainActor
    func testDiscordsNoteFollowsItsState() {
        XCTAssertEqual(DiscordStep.note(on: false, status: .off), OnboardingCopy.discordNeeds)
        XCTAssertEqual(DiscordStep.note(on: true, status: .waitingForDiscord), OnboardingCopy.discordWaiting)
        XCTAssertEqual(DiscordStep.note(on: true, status: .connected(name: "Maya")), "Connected as Maya")
        XCTAssertEqual(DiscordStep.note(on: true, status: .connected(name: nil)), "Connected")
    }

    func testThePrivacyPanesOpenWhereEachIsTurnedOn() {
        XCTAssertEqual(SystemSettingsPane.microphone.url.absoluteString,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        XCTAssertEqual(SystemSettingsPane.systemAudioRecording.url.absoluteString,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")
    }
}
