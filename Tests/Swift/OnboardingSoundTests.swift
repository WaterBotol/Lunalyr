import XCTest
@testable import VersoCustom

/// Onboarding's Sound step: the microphone and system audio. Every
/// `SoundAccess` here gives fixed answers, so no test raises a prompt.
final class OnboardingSoundTests: XCTestCase {
    @MainActor
    func testTheSoundStepFollowsYourMusic() {
        let steps = OnboardingFlow.Step.allCases
        XCTAssertEqual(steps.firstIndex(of: .sound), steps.firstIndex(of: .music).map { $0 + 1 })
        XCTAssertEqual(OnboardingFlow.Step.sound.title, "Sound & microphone")
        XCTAssertEqual(OnboardingFlow.Step.sound.position, "Step 3 of 10")
    }

    /// Reaching and showing the step asks nothing; Continue asks about the
    /// microphone, then system audio once that is answered.
    @MainActor
    func testContinueAsksTheMicrophoneThenSystemAudio() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let log = SoundAccessLog()
        let access = SoundAccess.fixed(log: log)
        let flow = OnboardingFlow(models: rig.models, firstRun: true, step: .music, soundAccess: access)
        flow.advance()
        XCTAssertEqual(flow.step, .sound)
        access.refresh()
        XCTAssertEqual(log.asked, [], "looking never asks")
        XCTAssertTrue(access.undecided.microphone && access.undecided.systemAudio)
        flow.advance()
        XCTAssertEqual(flow.step, .look)
        XCTAssertEqual(log.asked, ["microphone", "systemAudio"])
        XCTAssertEqual(access.microphone, .granted)
        XCTAssertTrue(access.askingSystemAudio)
        flow.finish(.done)
        XCTAssertEqual(log.asked.last, "stop", "the quiet tap stops with onboarding")
        XCTAssertFalse(access.askingSystemAudio)
    }

    /// What macOS has already asked about isn't asked again.
    @MainActor
    func testContinueSkipsWhatMacOSHasAsked() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let log = SoundAccessLog()
        let access = SoundAccess.fixed(microphone: .denied, systemAudio: .asked, log: log)
        let flow = OnboardingFlow(models: rig.models, firstRun: true, step: .sound, soundAccess: access)
        XCTAssertFalse(access.undecided.microphone || access.undecided.systemAudio)
        flow.advance()
        XCTAssertEqual(log.asked, [])
        let heard = SoundAccess.fixed(microphone: .notDetermined, systemAudio: .heard, log: log)
        let second = OnboardingFlow(models: rig.models, firstRun: true, step: .sound, soundAccess: heard)
        second.advance()
        XCTAssertEqual(log.asked, ["microphone"])
    }

    func testTheStepSaysWhatContinueWillAsk() {
        XCTAssertEqual(OnboardingCopy.soundAsksOnContinue(microphone: true, systemAudio: true),
                       "macOS asks about the microphone and system audio when you continue.")
        XCTAssertEqual(OnboardingCopy.soundAsksOnContinue(microphone: false, systemAudio: true),
                       "macOS asks about system audio when you continue.")
        XCTAssertNil(OnboardingCopy.soundAsksOnContinue(microphone: false, systemAudio: false))
    }

    func testThePrivacyPanesOpenWhereEachIsTurnedOn() {
        XCTAssertEqual(SystemSettingsPane.microphone.url.absoluteString,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }
}
