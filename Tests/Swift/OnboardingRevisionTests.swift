import XCTest
@testable import VersoCustom

/// Onboarding shows once after an update that changed it, and never twice.
final class OnboardingRevisionTests: XCTestCase {
    func testAFreshInstallHasTheFirstRun() {
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: false, seen: 0), .firstRun)
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: false, seen: OnboardingRevision.current), .firstRun)
    }

    func testAnUpdateFromBeforeTheRevisionShowsItOnce() {
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: true, seen: 0), .afterUpdate,
                       "2.2.0 and earlier recorded nothing")
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: true, seen: 1, current: 2), .afterUpdate)
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: true, seen: 2, current: 2), .nothing)
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: true, seen: 3, current: 2), .nothing,
                       "a newer revision from a later build, then a downgrade: nothing")
    }

    /// The shorter welcome (after 2.5.0) asks nothing new, so nobody who has
    /// been through 2.5.0's sees it again.
    func testAnInstallOf250IsNotShownTheWelcomeAgain() {
        XCTAssertEqual(OnboardingRevision.current, 3, "what 2.5.0 recorded")
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: true, seen: 3), .nothing)
    }

    func testMarkingSeenRemembersTheRevisionAndNeverLowersIt() throws {
        let suite = "LunalyrOnboardingRevisionTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(OnboardingRevision.seen(in: defaults), 0)
        OnboardingRevision.markSeen(in: defaults, current: 2)
        XCTAssertEqual(OnboardingRevision.seen(in: defaults), 2)
        XCTAssertEqual(OnboardingRevision.decide(hasOnboarded: true, seen: OnboardingRevision.seen(in: defaults),
                                                 current: 2), .nothing)
        OnboardingRevision.markSeen(in: defaults, current: 1)
        XCTAssertEqual(OnboardingRevision.seen(in: defaults), 2)
    }

    /// Onboarding shown after an update keeps the What's new card but not
    /// the note under the menu bar, which waits for a later launch.
    @MainActor
    func testOnboardingAfterAnUpdateHoldsBackTheWhatsNewNote() throws {
        let suite = "LunalyrOnboardingRevisionTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let notes = WhatsNewNotes.current
        let state = WhatsNewState(defaults: defaults, notes: notes, running: { notes.version })
        XCTAssertTrue(state.launched(hasOnboarded: true, announces: false))
        XCTAssertFalse(state.announces)
        XCTAssertNil(defaults.string(forKey: WhatsNew.announcedKey))
        let next = WhatsNewState(defaults: defaults, notes: notes, running: { notes.version })
        XCTAssertTrue(next.launched(hasOnboarded: true))
        XCTAssertTrue(next.announces, "the note comes with the next launch")
    }

    /// Finishing the first run records the current revision, so the same
    /// install isn't shown onboarding again after its next update.
    @MainActor
    func testTheFirstRunRecordsTheRevision() {
        let rig = OnboardingRig()
        defer { rig.tearDown() }
        OnboardingWindowController.completeFirstRun(.done, models: rig.models, defaults: rig.defaults)
        XCTAssertEqual(OnboardingRevision.seen(in: rig.defaults), OnboardingRevision.current)
    }
}
