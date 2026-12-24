import XCTest
@testable import VersoCustom

/// What's new: after an update the card stays until it is closed, with the
/// note under the menu bar on the first launch only; never on a fresh
/// install; never again once closed. Throwaway suites only.
@MainActor
final class WhatsNewTests: XCTestCase {
    private func state(_ defaults: UserDefaults, running: String = "2.4.0") -> WhatsNewState {
        WhatsNewState(defaults: defaults, notes: .current, running: { running })
    }

    func testTheDecision() {
        // An update from 2.2.0: the card's key was never written.
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: true, seen: nil, running: "2.3.0", notes: "2.3.0"), .show)
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: true, seen: "2.2.0", running: "2.3.0", notes: "2.3.0"), .show)
        // A fresh install has the welcome instead.
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: false, seen: nil, running: "2.3.0", notes: "2.3.0"), .markSeen)
        // Seen already.
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: true, seen: "2.3.0", running: "2.3.0", notes: "2.3.0"), .nothing)
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: true, seen: "2.3.0", running: "2.3.1", notes: "2.3.0"), .nothing)
        // A build before the version bump doesn't offer notes it hasn't reached.
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: true, seen: nil, running: "2.2.0", notes: "2.3.0"), .nothing)
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: false, seen: nil, running: "2.2.0", notes: "2.3.0"), .nothing)
        // A patch on top still shows notes skipped by updating straight past.
        XCTAssertEqual(WhatsNew.decide(hasOnboarded: true, seen: "2.2.0", running: "2.3.2", notes: "2.3.0"), .show)
    }

    func testVersionsCompareByNumber() {
        XCTAssertEqual(WhatsNew.compare("2.10.0", "2.9.1"), .orderedDescending)
        XCTAssertEqual(WhatsNew.compare("2.3", "2.3.0"), .orderedSame)
        XCTAssertEqual(WhatsNew.compare("2.2.0", "2.3.0"), .orderedAscending)
        XCTAssertEqual(WhatsNew.compare("2.3.0-beta", "2.3.0"), .orderedSame)
    }

    func testTheCardStaysUntilClosedAndIsAnnouncedOnce() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        let first = state(defaults)
        XCTAssertTrue(first.launched(hasOnboarded: true))
        XCTAssertTrue(first.showsCard)
        XCTAssertTrue(first.announces, "the note under the menu bar, the first time")
        XCTAssertNil(defaults.string(forKey: WhatsNew.seenKey), "not seen until closed")
        XCTAssertEqual(defaults.string(forKey: WhatsNew.announcedKey), "2.4.0")
        // The next launch, not closed: the card is still there, without the note.
        let second = state(defaults)
        XCTAssertTrue(second.launched(hasOnboarded: true))
        XCTAssertTrue(second.showsCard)
        XCTAssertFalse(second.announces)
        second.close()
        XCTAssertEqual(defaults.string(forKey: WhatsNew.seenKey), "2.4.0")
        let third = state(defaults)
        XCTAssertFalse(third.launched(hasOnboarded: true))
        XCTAssertFalse(third.showsCard)
        XCTAssertFalse(third.announces)
    }

    func testClosingTakesItAway() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        let whatsNew = state(defaults)
        whatsNew.launched(hasOnboarded: true)
        whatsNew.close()
        XCTAssertFalse(whatsNew.showsCard)
        XCTAssertEqual(defaults.string(forKey: WhatsNew.seenKey), "2.4.0")
        XCTAssertFalse(state(defaults).launched(hasOnboarded: true))
    }

    func testNeverOnAFreshInstallNorAfterIt() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        let fresh = state(defaults)
        XCTAssertFalse(fresh.launched(hasOnboarded: false))
        XCTAssertFalse(fresh.announces)
        XCTAssertEqual(defaults.string(forKey: WhatsNew.seenKey), "2.4.0")
        // The launch after the welcome.
        XCTAssertFalse(state(defaults).launched(hasOnboarded: true))
    }

    func testTheNextReleasesNotesShowAgain() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        let first = state(defaults)
        first.launched(hasOnboarded: true)
        first.close()
        let next = WhatsNewNotes(version: "2.5.0", items: [.init(title: "Something", detail: "New.", symbol: "star")])
        let later = WhatsNewState(defaults: defaults, notes: next, running: { "2.5.0" })
        XCTAssertTrue(later.launched(hasOnboarded: true))
        XCTAssertTrue(later.announces)

        // Updating past a release whose card was never closed shows the newer notes.
        let skipped = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew.skipped")
        state(skipped).launched(hasOnboarded: true)
        let past = WhatsNewState(defaults: skipped, notes: next, running: { "2.5.0" })
        XCTAssertTrue(past.launched(hasOnboarded: true))
        XCTAssertTrue(past.announces)
    }

    func testAboutOffersTheNotesOnlyOnceReached() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        XCTAssertTrue(state(defaults, running: "2.4.0").notesApply)
        XCTAssertFalse(state(defaults, running: "2.2.0").notesApply)
    }

    func testTheNotesNameAFewRealFeatures() {
        let notes = WhatsNewNotes.current
        XCTAssertTrue((3...5).contains(notes.items.count))
        XCTAssertEqual(Set(notes.items.map(\.id)).count, notes.items.count)
        XCTAssertTrue(notes.items.contains { $0.title == "Lunalyr Guide" })
        XCTAssertEqual(notes.items.map(\.title), ["Two new layouts", "Lunalyr Guide", "Karaoke shows the notes ahead", "Picture cards in Text messages"])
        XCTAssertEqual(notes.headline, "New in Lunalyr 2.4.0")
    }
}
