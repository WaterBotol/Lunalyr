import XCTest
@testable import VersoCustom

/// Entrances read back from storage (`WordArrival.saved`): retiring an
/// entrance maps it to its replacement everywhere it is kept, and never
/// drops a saved Look. Every store reads and writes a throwaway suite.
@MainActor
final class EntranceMigrationTests: XCTestCase {
    /// A made-up retirement, so these tests hold whatever is retired today.
    private let retired: [String: WordArrival] = ["oldSwoop": .glide, "oldFlip": .cutoutFold]

    func testEveryEntranceReadsBackAsItself() {
        for arrival in WordArrival.allCases {
            XCTAssertEqual(WordArrival.saved(arrival.rawValue), arrival, arrival.rawValue)
            XCTAssertEqual(WordArrival.saved(arrival.rawValue, retired: retired), arrival, arrival.rawValue)
            XCTAssertEqual(WordArrival.savedRaw(arrival.rawValue), arrival.rawValue)
        }
    }

    func testRetiredNamesMapAndUnknownOnesStay() {
        XCTAssertEqual(WordArrival.saved("oldSwoop", retired: retired), .glide)
        XCTAssertEqual(WordArrival.savedRaw("oldFlip", retired: retired), "cutoutFold")
        XCTAssertNil(WordArrival.saved("noSuchEntrance", retired: retired))
        XCTAssertEqual(WordArrival.savedRaw("noSuchEntrance", retired: retired), "noSuchEntrance",
                       "an unknown value is kept for the version that knows it")
    }

    func testRetiredEntrancesAreNeverOffered() {
        for (name, replacement) in WordArrival.retired {
            XCTAssertNil(WordArrival(rawValue: name), "\(name) is retired, so it is no longer a case")
            XCTAssertNotEqual(replacement, .automatic)
        }
    }

    func testAMixKeepsItsPartsInOrderWithoutRepeats() {
        XCTAssertEqual(WordArrival.savedMix(["cutoutHighlight", "oldSwoop", "lift", "fade"], retired: retired),
                       ["cutoutHighlight", "glide", "lift", "fade"], "a retired part is replaced, so the mix keeps four parts")
        XCTAssertEqual(WordArrival.savedMix(["oldSwoop", "glide", "lift"], retired: retired), ["glide", "lift"])
        XCTAssertEqual(WordArrival.savedMix(["pop", "noSuchEntrance"], retired: retired), ["pop", "noSuchEntrance"])
    }

    func testStoredSettingsReadThroughTheMapping() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.EntranceMigration")
        defaults.set(["scattered": "pop", "hinge": "noSuchEntrance"], forKey: "custom.wordArrivalByStyle")
        defaults.set(["pop", "pop", "lift"], forKey: "custom.wordEntranceMix")
        let settings = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        XCTAssertEqual(settings.arrival(in: .scattered), .pop)
        XCTAssertEqual(settings.arrival(in: .hinge), .automatic, "an unknown entrance plays as Match the style")
        XCTAssertEqual(settings.wordEntranceMix, ["pop", "lift"])
        XCTAssertEqual(defaults.stringArray(forKey: "custom.wordEntranceMix"), ["pop", "pop", "lift"],
                       "reading never rewrites what is stored")
    }

    func testAnUnknownEntranceNeverDropsALook() throws {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.EntranceMigration")
        let base = Look.builtIns.first { $0.name == "Poster" }!
        var unknown = StoredLook(base)
        unknown.id = "unknown"
        unknown.entrance = "noSuchEntrance"
        var mixed = StoredLook(base)
        mixed.id = "mixed"
        mixed.entrance = "mix"
        mixed.entranceMix = ["pop", "pop", "noSuchEntrance"]
        defaults.set(try JSONEncoder().encode([unknown, mixed]), forKey: LookStore.Keys.saved)
        let settings = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        let looks = LookStore(defaults: defaults, settings: settings, highlights: LyricHighlightOptions(defaults: defaults))
        XCTAssertEqual(looks.userLooks.map(\.id), ["unknown", "mixed"])
        XCTAssertEqual(looks.look(id: "unknown")?.entrance, .automatic)
        XCTAssertEqual(looks.look(id: "unknown")?.layout, .hinge, "the rest of the Look is kept")
        XCTAssertEqual(looks.look(id: "mixed")?.values.entranceMix, ["pop", "noSuchEntrance"])
        // Applied, it reads as unedited: what it wrote is what it holds.
        looks.apply(try XCTUnwrap(looks.look(id: "mixed")))
        XCTAssertFalse(looks.isEdited)
    }
}
