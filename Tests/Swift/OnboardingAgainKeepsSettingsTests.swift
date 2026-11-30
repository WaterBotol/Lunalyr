import XCTest
@testable import VersoCustom

/// Onboarding shown again after an update (or from Show Welcome Again…)
/// must leave an existing setup exactly as it was when the person only
/// reads and continues: every step, Continue to the end, Done.
final class OnboardingAgainKeepsSettingsTests: XCTestCase {
    @MainActor
    func testContinuingThroughEveryStepChangesNoSetting() throws {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        let settings = rig.models.settings
        settings.backgroundMode = .desktop
        settings.lyricComposition = .hinge
        settings.fontChoice = .serif
        settings.musicVideoOnline = true
        settings.hasOnboarded = true
        let before = rig.defaults.persistentDomain(forName: rig.suite) ?? [:]
        let flow = OnboardingFlow(models: rig.models, firstRun: false,
                                  soundAccess: .fixed(microphone: .granted, systemAudio: .heard),
                                  styleDefaults: rig.defaults, reloadStyles: {})
        var steps = [flow.step]
        while !flow.isLastStep {
            flow.advance()
            steps.append(flow.step)
        }
        XCTAssertEqual(steps, OnboardingFlow.Step.allCases)
        flow.finish(.done)
        let after = rig.defaults.persistentDomain(forName: rig.suite) ?? [:]
        let ignored: Set<String> = ["custom.onboarding.revision"]
        let changed = Set(before.keys).union(after.keys).filter { key in
            !ignored.contains(key) && !NSDictionary(dictionary: [key: before[key] as Any])
                .isEqual(to: [key: after[key] as Any])
        }
        XCTAssertEqual(changed.sorted(), [], "settings changed by only continuing")
        XCTAssertEqual(settings.backgroundMode, .desktop)
        XCTAssertEqual(settings.lyricComposition, .hinge)
        XCTAssertEqual(settings.fontChoice, .serif)
    }
}
