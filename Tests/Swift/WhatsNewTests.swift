import XCTest
@testable import VersoCustom

/// What's new: once, on the first launch after an update; never on a fresh
/// install; never again once seen or closed. Throwaway suites only.
@MainActor
final class WhatsNewTests: XCTestCase {
    private func state(_ defaults: UserDefaults, running: String = "2.3.0") -> WhatsNewState {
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

    func testShownOnceAfterAnUpdate() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        let first = state(defaults)
        XCTAssertTrue(first.launched(hasOnboarded: true))
        XCTAssertTrue(first.showsCard)
        XCTAssertEqual(defaults.string(forKey: WhatsNew.seenKey), "2.3.0", "seen as soon as it is up")
        // The next launch, closed or not.
        let second = state(defaults)
        XCTAssertFalse(second.launched(hasOnboarded: true))
        XCTAssertFalse(second.showsCard)
    }

    func testClosingTakesItAway() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        let whatsNew = state(defaults)
        whatsNew.launched(hasOnboarded: true)
        whatsNew.close()
        XCTAssertFalse(whatsNew.showsCard)
        XCTAssertFalse(state(defaults).launched(hasOnboarded: true))
    }

    func testNeverOnAFreshInstallNorAfterIt() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        XCTAssertFalse(state(defaults).launched(hasOnboarded: false))
        XCTAssertEqual(defaults.string(forKey: WhatsNew.seenKey), "2.3.0")
        // The launch after the welcome.
        XCTAssertFalse(state(defaults).launched(hasOnboarded: true))
    }

    func testTheNextReleasesNotesShowAgain() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        state(defaults).launched(hasOnboarded: true)
        let next = WhatsNewNotes(version: "2.4.0", items: [.init(title: "Something", detail: "New.", symbol: "star")])
        let later = WhatsNewState(defaults: defaults, notes: next, running: { "2.4.0" })
        XCTAssertTrue(later.launched(hasOnboarded: true))
    }

    func testAboutOffersTheNotesOnlyOnceReached() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.WhatsNew")
        XCTAssertTrue(state(defaults, running: "2.3.0").notesApply)
        XCTAssertFalse(state(defaults, running: "2.2.0").notesApply)
    }

    func testTheNotesNameAFewRealFeatures() {
        let notes = WhatsNewNotes.current
        XCTAssertTrue((3...5).contains(notes.items.count))
        XCTAssertEqual(Set(notes.items.map(\.id)).count, notes.items.count)
        XCTAssertTrue(notes.items.contains { $0.title == "Search and Queue…" })
        XCTAssertEqual(notes.headline, "New in Lunalyr 2.3.0")
    }
}
