import XCTest
@testable import VersoCustom

/// Layouts merged into another (`RetiredLayouts`): a preferences domain
/// from before the cut, naming the cut layout everywhere it can be stored,
/// lands on the layout it became, with nothing else changed on screen.
@MainActor
final class LayoutCutMigrationTests: XCTestCase {
    private func defaults(_ label: String) -> UserDefaults {
        LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.LayoutCuts\(label)")
    }

    private static let display = "37D8832A-2D66-02CA-B9F7-8F30A301B230"

    // MARK: Reading a cut layout's name

    func testACutLayoutsNameReadsAsItsHeir() {
        for cut in RetiredLayouts.merged {
            XCTAssertNil(LyricComposition(rawValue: cut.name), "\(cut.name) is no longer a layout")
            XCTAssertEqual(LyricComposition.saved(cut.name), cut.heir, cut.name)
            XCTAssertEqual(StyleMemory.Style(composition: cut.name, colour: nil).layout, cut.heir, cut.name)
            let json = #"{"id":"a","name":"Old","wallpaper":"auto","layout":"\#(cut.name)","typeface":"manrope","highlight":"album"}"#
            let stored = try? JSONDecoder().decode(StoredLook.self, from: Data(json.utf8))
            XCTAssertEqual(stored?.look?.values.layout, cut.heir, "a Look naming \(cut.name) survives")
        }
        XCTAssertEqual(LyricComposition.saved("cascade"), .spoken)
    }

    func testNoPickerOrBuiltInNamesACutLayout() {
        let shown = Set(LyricCompositionGroup.allCases.flatMap(\.layouts))
        XCTAssertEqual(shown, Set(LyricComposition.allCases), "every layout is in one group")
        XCTAssertEqual(Set(LyricLayoutRotation.order), Set(LyricComposition.allCases))
        XCTAssertEqual(LyricLayoutRotation.order.count, LyricComposition.allCases.count)
        for cut in RetiredLayouts.merged {
            XCTAssertNil(ShippedDefaults.rotateLayoutCounts[cut.name], cut.name)
            XCTAssertNil(ShippedDefaults.wordArrivalByStyle[cut.name], cut.name)
        }
        XCTAssertEqual(Look.builtIns.first { $0.id == "builtin.nightDrive" }?.layout, .spoken)
        XCTAssertTrue(LayoutChoices.featured.allSatisfy { LyricComposition.allCases.contains($0) })
    }

    // MARK: Every place at once

    /// An old domain that names Cascade everywhere: the layout chosen at the
    /// top level, in the kept Floating and Desktop styles and in a monitor's
    /// style, the per-layout choices, the rotation counts and a saved Look.
    func testAnOldDomainWithCascadeEverywhereLandsOnSpoken() throws {
        let d = defaults("Everywhere")
        d.set("cascade", forKey: "lyricComposition")
        // Match the style under Cascade was Float up.
        d.set(["cascade": "automatic", "spoken": "fade", "hinge": "pop"], forKey: "custom.wordArrivalByStyle")
        d.set(["cascade": false, "scattered": true], forKey: "custom.wordRevealByStyle")
        d.set(["cascade": false, "spoken": true], forKey: "custom.nextWordPreviewByStyle")
        // A kept style with nothing but the layout: it read the shipped
        // choices, which gave Cascade Glide.
        d.set(["lyricComposition": "cascade", "lyricScale": 1.0], forKey: LyricStyleProfiles.storeKey(.floating))
        // A kept style on another layout: Spoken keeps its own.
        d.set(["lyricComposition": "hinge", "custom.wordArrivalByStyle": ["cascade": "orbit", "hinge": "fade"]],
              forKey: LyricStyleProfiles.storeKey(.desktop))
        d.set(["lyricComposition": "cascade", "custom.wordArrivalByStyle": ["cascade": "orbit", "spoken": "fade"]],
              forKey: "custom.look.\(Self.display).desktop")
        d.set(["cascade": 2, "spoken": 2, "hinge": 0], forKey: LyricLayoutRotation.countsKey)
        let looks = [
            #"{"id":"a","name":"Column","wallpaper":"auto","layout":"cascade","typeface":"manrope","entrance":"automatic","highlight":"album"}"#,
            #"{"id":"b","name":"Pop column","wallpaper":"auto","layout":"cascade","typeface":"manrope","entrance":"pop","highlight":"album"}"#,
            #"{"id":"c","name":"Book","wallpaper":"auto","layout":"hinge","typeface":"manrope","highlight":"album"}"#,
        ]
        d.set(Data(("[" + looks.joined(separator: ",") + "]").utf8), forKey: LookStore.Keys.saved)

        XCTAssertEqual(LayoutCutMigration.run(d, cuts: Array(RetiredLayouts.merged.prefix(1))), ["cascade"])

        // The style being edited.
        XCTAssertEqual(d.string(forKey: "lyricComposition"), "spoken")
        let arrivals = try XCTUnwrap(d.dictionary(forKey: "custom.wordArrivalByStyle") as? [String: String])
        XCTAssertEqual(arrivals, ["spoken": "lift", "hinge": "pop"], "Cascade's Match the style, written out")
        XCTAssertEqual(d.dictionary(forKey: "custom.wordRevealByStyle") as? [String: Bool],
                       ["spoken": false, "scattered": true])
        XCTAssertEqual(d.dictionary(forKey: "custom.nextWordPreviewByStyle") as? [String: Bool], ["spoken": false])
        let settings = Settings(defaults: d, notifications: NotificationCenter())
        XCTAssertEqual(settings.lyricComposition, .spoken)
        XCTAssertEqual(settings.arrival(in: .spoken), .lift)
        XCTAssertFalse(settings.previewsNextWord(in: .spoken), "the preview stays off, as it was for Cascade")

        // The kept styles.
        let floating = try XCTUnwrap(d.dictionary(forKey: LyricStyleProfiles.storeKey(.floating)))
        XCTAssertEqual(floating["lyricComposition"] as? String, "spoken")
        XCTAssertEqual(floating["lyricScale"] as? Double, 1.0)
        let floatingArrivals = try XCTUnwrap(floating["custom.wordArrivalByStyle"] as? [String: String])
        XCTAssertEqual(floatingArrivals["spoken"], "glide", "the shipped entrance it saw")
        XCTAssertNil(floatingArrivals["cascade"])
        XCTAssertEqual(floatingArrivals["cutout"], ShippedDefaults.wordArrivalByStyle["cutout"], "the rest as shipped")
        let desktop = try XCTUnwrap(d.dictionary(forKey: LyricStyleProfiles.storeKey(.desktop)))
        XCTAssertEqual(desktop["lyricComposition"] as? String, "hinge")
        XCTAssertEqual(desktop["custom.wordArrivalByStyle"] as? [String: String], ["hinge": "fade"],
                       "Spoken keeps its own; Cascade's entry goes")
        let monitor = try XCTUnwrap(d.dictionary(forKey: "custom.look.\(Self.display).desktop"))
        XCTAssertEqual(monitor["lyricComposition"] as? String, "spoken")
        XCTAssertEqual(monitor["custom.wordArrivalByStyle"] as? [String: String], ["spoken": "orbit"])

        // The rotation: Cascade's songs go to Spoken.
        XCTAssertEqual(d.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int], ["spoken": 4, "hinge": 0])
        XCTAssertEqual(LyricLayoutRotation(defaults: d).count(for: .spoken), 4)

        // The saved Looks.
        let saved = try JSONDecoder().decode([StoredLook].self, from: try XCTUnwrap(d.data(forKey: LookStore.Keys.saved)))
        XCTAssertEqual(saved.map(\.layout), ["spoken", "spoken", "hinge"])
        XCTAssertEqual(saved.map(\.entrance), ["lift", "pop", nil])
        XCTAssertEqual(saved.compactMap(\.look).count, 3, "no Look is lost")

        // Once only: a second run adds nothing.
        XCTAssertEqual(LayoutCutMigration.run(d, cuts: Array(RetiredLayouts.merged.prefix(1))), [])
        XCTAssertEqual(d.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int], ["spoken": 4, "hinge": 0])
        XCTAssertEqual(d.stringArray(forKey: LayoutCutMigration.doneKey), ["cascade"])
    }

    // MARK: Rotation counts

    func testTheRotationCountsAddUp() {
        func counts(after stored: [String: Int]?) -> [String: Int]? {
            let d = defaults("Counts")
            if let stored { d.set(stored, forKey: LyricLayoutRotation.countsKey) }
            LayoutCutMigration.run(d, cuts: Array(RetiredLayouts.merged.prefix(1)))
            return d.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int]
        }
        // Saved before the 2026 defaults: every layout had 1.
        XCTAssertEqual(counts(after: [:]), ["spoken": 2])
        XCTAssertEqual(counts(after: ["cascade": 0, "spoken": 2]), ["spoken": 2], "left out stays out")
        XCTAssertEqual(counts(after: ["cascade": 3, "spoken": 0]), ["spoken": 3])
        XCTAssertEqual(counts(after: ["cascade": 4, "spoken": 3]), ["spoken": LyricLayoutRotation.maximumCount],
                       "at most the stepper's top")
        XCTAssertNil(counts(after: nil), "nothing stored reads the shipped counts")
        // The shipped counts give Spoken Cascade's song.
        XCTAssertEqual(ShippedDefaults.rotateLayoutCounts["spoken"], 3)
        XCTAssertEqual(ShippedDefaults.rotateLayoutCounts.values.reduce(0, +), 11, "as many songs per round as before")
    }

    func testANewInstallHasNothingToMove() {
        let d = defaults("Fresh")
        XCTAssertEqual(LayoutCutMigration.run(d), RetiredLayouts.merged.map(\.name), "marked done")
        XCTAssertNil(d.object(forKey: "lyricComposition"))
        XCTAssertNil(d.object(forKey: "custom.wordArrivalByStyle"))
        XCTAssertNil(d.object(forKey: LyricLayoutRotation.countsKey))
        XCTAssertEqual(LayoutCutMigration.run(d), [])
    }
}
