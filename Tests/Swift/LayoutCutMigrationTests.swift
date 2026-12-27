import XCTest
@testable import VersoCustom

/// Layouts merged into another or taken out (`RetiredLayouts`): a preferences domain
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
        XCTAssertEqual(LyricComposition.saved("constellation"), .scattered)
        XCTAssertEqual(LyricComposition.saved("constellationEditorial"), .scattered)
        XCTAssertEqual(LyricComposition.saved("echo"), .scattered)
        XCTAssertEqual(LyricComposition.saved("portal"), .carousel)
        XCTAssertEqual(LyricComposition.saved("mosaic"), .cutout)
        XCTAssertEqual(LyricComposition.saved("fable"), .spoken)
        XCTAssertEqual(LyricComposition.saved("hold"), .swell)
        XCTAssertEqual(LyricComposition.saved("pleat"), .shear)
        XCTAssertEqual(LyricComposition.saved("vantage"), .dive)
    }

    func testNoPickerOrBuiltInNamesACutLayout() {
        let shown = Set(LyricCompositionGroup.allCases.flatMap(\.layouts))
        XCTAssertEqual(shown, Set(LyricComposition.allCases), "every layout is in one group")
        XCTAssertEqual(Set(LyricLayoutRotation.order), Set(LyricComposition.allCases))
        XCTAssertEqual(LyricLayoutRotation.order.count, LyricComposition.allCases.count)
        for cut in RetiredLayouts.merged {
            XCTAssertNil(ShippedDefaults.rotateLayoutCounts[cut.name], cut.name)
            XCTAssertNil(ShippedDefaults.wordArrivalByStyle[cut.name], cut.name)
            XCTAssertNil(ShippedDefaults.wordRevealByStyle[cut.name], cut.name)
            XCTAssertNil(ShippedDefaults.nextWordPreviewByStyle[cut.name], cut.name)
        }
        XCTAssertEqual(Look.builtIns.first { $0.id == "builtin.nightDrive" }?.layout, .spoken)
        XCTAssertEqual(Look.builtIns.first { $0.id == "builtin.starChart" }?.layout, .scattered)
        XCTAssertEqual(Look.builtIns.first { $0.id == "builtin.collage" }?.layout, .cutout)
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
        // The shipped counts give Spoken Cascade's song, and Scattered
        // Constellation's.
        XCTAssertEqual(ShippedDefaults.rotateLayoutCounts["spoken"], 3)
        XCTAssertEqual(ShippedDefaults.rotateLayoutCounts["scattered"], 2)
        XCTAssertEqual(ShippedDefaults.rotateLayoutCounts.values.reduce(0, +), 9, "Fable's two went with it")
    }

    /// Both cuts at once, as an install from before them gets them.
    func testBothCutsAddUpInTheRotation() {
        let d = defaults("BothCounts")
        d.set([String: Int](), forKey: LyricLayoutRotation.countsKey)
        LayoutCutMigration.run(d)
        XCTAssertEqual(d.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int], ["spoken": 2, "scattered": 2])
        let rotation = LyricLayoutRotation(defaults: d)
        XCTAssertEqual(rotation.sequence.count, 7, "the four taken out since take their songs with them")
        let e = defaults("BothCountsExplicit")
        e.set(["cascade": 1, "spoken": 2, "constellation": 2, "scattered": 0, "echo": 0], forKey: LyricLayoutRotation.countsKey)
        LayoutCutMigration.run(e)
        XCTAssertEqual(e.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int],
                       ["spoken": 3, "scattered": 2])
    }

    /// An old domain that names Constellation everywhere, with its own
    /// Spread and Links.
    func testAnOldDomainWithConstellationEverywhereLandsOnScattered() throws {
        let d = defaults("Constellation")
        d.set("constellation", forKey: "lyricComposition")
        d.set("constellation", forKey: BackingVocals.styleKey)
        d.set(1.2, forKey: "constellationSpread")
        d.set(0.4, forKey: "constellationLinkOpacity")
        d.set(["constellation": "automatic", "scattered": "mix"], forKey: "custom.wordArrivalByStyle")
        d.set(["constellation": true, "scattered": false], forKey: "custom.wordRevealByStyle")
        d.set(["lyricComposition": "hinge", "constellationSpread": 0.7, "constellationLinkOpacity": 0.6,
               BackingVocals.styleKey: "constellation"], forKey: LyricStyleProfiles.storeKey(.floating))
        // "Constellation + Editorial" (cut in 2.2) read as Constellation,
        // with Constellation's entries.
        d.set(["lyricComposition": "constellationEditorial", "constellationSpread": 1.0,
               "custom.wordArrivalByStyle": ["constellation": "pop"]],
              forKey: "custom.look.\(Self.display).floating")
        d.set(["constellation": 3, "scattered": 1], forKey: LyricLayoutRotation.countsKey)
        let looks = [#"{"id":"s","name":"Stars","wallpaper":"pattern","layout":"constellation","typeface":"serif","entrance":"automatic","highlight":"album"}"#]
        d.set(Data(("[" + looks.joined(separator: ",") + "]").utf8), forKey: LookStore.Keys.saved)

        XCTAssertEqual(LayoutCutMigration.run(d), ["cascade", "constellation", "echo", "portal", "mosaic", "fable", "hold", "pleat", "vantage"])

        XCTAssertEqual(d.string(forKey: "lyricComposition"), "scattered")
        XCTAssertEqual(d.string(forKey: BackingVocals.styleKey), "scattered")
        XCTAssertNil(d.object(forKey: "constellationSpread"))
        XCTAssertNil(d.object(forKey: "constellationLinkOpacity"))
        XCTAssertEqual(d.dictionary(forKey: "custom.wordArrivalByStyle") as? [String: String], ["scattered": "orbit"],
                       "Constellation's Match the style, written out")
        XCTAssertEqual(d.dictionary(forKey: "custom.wordRevealByStyle") as? [String: Bool], ["scattered": true])
        let settings = Settings(defaults: d, notifications: NotificationCenter())
        XCTAssertEqual(settings.lyricComposition, .scattered)
        XCTAssertEqual(settings.arrival(in: .scattered), .orbit)
        XCTAssertTrue(settings.revealsWords(in: .scattered))

        let floating = try XCTUnwrap(d.dictionary(forKey: LyricStyleProfiles.storeKey(.floating)))
        XCTAssertEqual(floating["lyricComposition"] as? String, "hinge")
        XCTAssertEqual(floating[BackingVocals.styleKey] as? String, "scattered")
        XCTAssertNil(floating["constellationSpread"])
        XCTAssertNil(floating["constellationLinkOpacity"])
        let monitor = try XCTUnwrap(d.dictionary(forKey: "custom.look.\(Self.display).floating"))
        XCTAssertNil(monitor["constellationSpread"])
        XCTAssertEqual(monitor["lyricComposition"] as? String, "scattered")
        XCTAssertEqual(monitor["custom.wordArrivalByStyle"] as? [String: String], ["scattered": "pop"],
                       "the entrance it showed comes with it")

        // Constellation's 3 and Scattered's 1; Cascade's implied 1 and
        // Spoken's implied 1.
        XCTAssertEqual(d.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int], ["scattered": 4, "spoken": 2])

        let saved = try JSONDecoder().decode([StoredLook].self, from: try XCTUnwrap(d.data(forKey: LookStore.Keys.saved)))
        XCTAssertEqual(saved.first?.layout, "scattered")
        XCTAssertEqual(saved.first?.entrance, "orbit")
    }

    // MARK: The four taken out (26 Dec 2026)

    /// 2.5.0's preferences, each of the four chosen somewhere, on an install
    /// that has had the earlier cuts.
    func testAnOldDomainWithTheFourEverywhereLandsOnTheirHeirs() throws {
        let d = defaults("Four")
        d.set(["cascade", "constellation"], forKey: LayoutCutMigration.doneKey)
        d.set("echo", forKey: "lyricComposition")
        d.set("portal", forKey: BackingVocals.styleKey)
        d.set(0.4, forKey: "echoStrength")
        d.set(["echo": "automatic", "scattered": "mix", "mosaic": "cutoutHighlight"], forKey: "custom.wordArrivalByStyle")
        d.set(["echo": false, "scattered": true], forKey: "custom.wordRevealByStyle")
        d.set(["echo": false, "scattered": true, "portal": true], forKey: "custom.nextWordPreviewByStyle")
        d.set(["lyricComposition": "portal", "lyricScale": 1.0, "echoStrength": 1.2, "custom.wordArrivalByStyle": ["portal": "pop", "carousel": "fade"]],
              forKey: LyricStyleProfiles.storeKey(.floating))
        // Nothing but the layout: it read the shipped choices.
        d.set(["lyricComposition": "mosaic"], forKey: LyricStyleProfiles.storeKey(.desktop))
        d.set(["lyricComposition": "fable", "custom.wordArrivalByStyle": ["torque": "mix"]], forKey: "custom.look.\(Self.display).desktop")
        d.set(["lyricComposition": "portal", "custom.wordArrivalByStyle": ["torque": "mix"]], forKey: "custom.look.\(Self.display).floating")
        d.set(["cutout": 1, "spoken": 3, "torque": 0, "portal": 5, "hinge": 1, "scattered": 2, "fable": 2, "echo": 1, "road": 0, "carousel": 0],
              forKey: LyricLayoutRotation.countsKey)
        d.set("fable", forKey: LunalyrExtras.Keys.lyricCardComposition)
        let names = [("echo", "automatic"), ("portal", "automatic"), ("mosaic", "domino"), ("fable", "automatic"), ("hinge", "automatic")]
        let looks = names.map { #"{"id":"\#($0.0)","name":"\#($0.0)","wallpaper":"auto","layout":"\#($0.0)","typeface":"manrope","entrance":"\#($0.1)","highlight":"album"}"# }
        d.set(Data(("[" + looks.joined(separator: ",") + "]").utf8), forKey: LookStore.Keys.saved)
        let memory = StyleMemory(defaults: d), song = NowPlayingMonitor.Track(title: "Paper Boats", artist: "The Wrens", duration: 200, genre: nil, album: nil)
        memory.remember(.init(composition: "fable", colour: nil), for: song, scope: .song)

        XCTAssertEqual(LayoutCutMigration.run(d), ["echo", "portal", "mosaic", "fable", "hold", "pleat", "vantage"])

        // The style being edited: Echo's Match the style (Float up), its
        // reveal and its preview are Scattered's now.
        XCTAssertEqual(d.string(forKey: "lyricComposition"), "scattered")
        XCTAssertEqual(d.string(forKey: BackingVocals.styleKey), "carousel")
        XCTAssertNil(d.object(forKey: "echoStrength"))
        XCTAssertEqual(d.dictionary(forKey: "custom.wordArrivalByStyle") as? [String: String], ["scattered": "lift"])
        XCTAssertEqual(d.dictionary(forKey: "custom.wordRevealByStyle") as? [String: Bool], ["scattered": false])
        XCTAssertEqual(d.dictionary(forKey: "custom.nextWordPreviewByStyle") as? [String: Bool], ["scattered": false])
        XCTAssertEqual(Settings(defaults: d, notifications: NotificationCenter()).lyricComposition, .scattered)

        // The kept styles, each with the entrance it showed.
        let floating = try XCTUnwrap(d.dictionary(forKey: LyricStyleProfiles.storeKey(.floating)))
        XCTAssertEqual(floating["lyricComposition"] as? String, "carousel")
        XCTAssertEqual(floating["custom.wordArrivalByStyle"] as? [String: String], ["carousel": "pop"])
        XCTAssertNil(floating["echoStrength"]); XCTAssertEqual(floating["lyricScale"] as? Double, 1.0)
        let desktop = try XCTUnwrap(d.dictionary(forKey: LyricStyleProfiles.storeKey(.desktop)))
        XCTAssertEqual(desktop["lyricComposition"] as? String, "cutout")
        XCTAssertEqual((desktop["custom.wordArrivalByStyle"] as? [String: String])?["cutout"], "cutoutHighlight", "every word on a tile, as it was")
        let monitor = try XCTUnwrap(d.dictionary(forKey: "custom.look.\(Self.display).desktop"))
        XCTAssertEqual(monitor["lyricComposition"] as? String, "spoken")
        XCTAssertEqual(monitor["custom.wordArrivalByStyle"] as? [String: String], ["spoken": "fade", "torque": "mix"])
        let monitorFloating = try XCTUnwrap(d.dictionary(forKey: "custom.look.\(Self.display).floating"))
        XCTAssertEqual(monitorFloating["lyricComposition"] as? String, "carousel")
        XCTAssertEqual(monitorFloating["custom.wordArrivalByStyle"] as? [String: String], ["carousel": "automatic", "torque": "mix"],
                       "Portal moved its words its own way, and so does Carousel")

        // The rotation: dropped, and nobody's songs go to a layout left out of it.
        XCTAssertEqual(d.dictionary(forKey: LyricLayoutRotation.countsKey) as? [String: Int],
                       ["cutout": 1, "spoken": 3, "torque": 0, "hinge": 1, "scattered": 2, "road": 0, "carousel": 0])

        // Looks, the lyric card and a song's own layout.
        let saved = try JSONDecoder().decode([StoredLook].self, from: try XCTUnwrap(d.data(forKey: LookStore.Keys.saved)))
        XCTAssertEqual(saved.map(\.layout), ["scattered", "carousel", "cutout", "spoken", "hinge"])
        XCTAssertEqual(saved.map(\.entrance), ["lift", "automatic", "domino", "fade", "automatic"])
        XCTAssertEqual(saved.compactMap(\.look).count, 5, "no Look is lost")
        XCTAssertEqual(LunalyrExtras(defaults: d).lyricCardComposition, .scattered, "a card ends with its whole line on it")
        XCTAssertEqual(StyleMemory(defaults: d).remembered(for: song)?.style.layout, .spoken)

        // Once only.
        XCTAssertEqual(LayoutCutMigration.run(d), [])
        XCTAssertEqual(d.stringArray(forKey: LayoutCutMigration.doneKey), RetiredLayouts.merged.map(\.name))
    }

    /// A rotation of nothing but the four goes back to the shipped one; one
    /// with anything left, or switched off altogether, stays as it is.
    func testARotationOfOnlyTheFourGoesBackToTheShippedOne() {
        func rotation(_ on: [String: Int]) -> (stored: Bool, sequence: [LyricComposition]) {
            let d = defaults("OnlyTheFour")
            d.set(["cascade", "constellation"], forKey: LayoutCutMigration.doneKey)
            let off = Dictionary(uniqueKeysWithValues: (LyricComposition.allCases.map(\.rawValue) + ["echo", "portal", "mosaic", "fable", "hold"]).map { ($0, 0) })
            d.set(off.merging(on) { $1 }, forKey: LyricLayoutRotation.countsKey)
            LayoutCutMigration.run(d)
            return (d.object(forKey: LyricLayoutRotation.countsKey) != nil, LyricLayoutRotation(defaults: d).sequence)
        }
        let shipped = LyricLayoutRotation(defaults: defaults("Shipped")).sequence
        XCTAssertFalse(shipped.isEmpty)
        for on in [["echo": 1], ["portal": 2, "fable": 1], ["echo": 1, "portal": 1, "mosaic": 1, "fable": 1], ["pleat": 1, "vantage": 2]] {
            let left = rotation(on)
            XCTAssertFalse(left.stored); XCTAssertEqual(left.sequence, shipped, "\(on)")
        }
        XCTAssertEqual(rotation(["mosaic": 3, "hinge": 2]).sequence, [.hinge, .hinge])
        let off = rotation([:])
        XCTAssertTrue(off.stored); XCTAssertEqual(off.sequence, [], "every layout was switched off")
    }

    /// A Look sent by someone with an older version.
    func testASharedLookNamingOneOfTheFourComesInAsItsHeir() throws {
        for (name, heir) in [("echo", LyricComposition.scattered), ("portal", .carousel), ("mosaic", .cutout), ("fable", .spoken)] {
            let entry = try XCTUnwrap(LookShare.entry(from: ["name": "Theirs", "wallpaper": "shader", "layout": name, "typeface": "manrope", "entrance": "pop", "highlight": "album"]))
            XCTAssertEqual(entry.values.layout, heir, name); XCTAssertEqual(entry.values.entrance, .pop)
        }
    }

    /// An install from before the 2026 defaults, migrated in the app's
    /// order: the old defaults are written (Constellation among them),
    /// then Constellation moves to Scattered with the entrance it had.
    func testAnOldInstallInTheAppsOrder() throws {
        let d = defaults("Legacy")
        d.set(true, forKey: "hasOnboarded")
        d.set(["lyricScale": 0.8], forKey: LyricStyleProfiles.storeKey(.floating))
        d.set(0.2, forKey: "constellationLinkOpacity")
        XCTAssertTrue(DefaultsMigration.isExistingInstall(LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.LayoutCutsMarker")
            .settingOnly("constellationSpread", 1.0)), "a retired key still marks an old install")
        XCTAssertTrue(DefaultsMigration.run(d))
        LayoutCutMigration.run(d)
        XCTAssertEqual(d.string(forKey: "lyricComposition"), "scattered")
        XCTAssertEqual((d.dictionary(forKey: "custom.wordArrivalByStyle") as? [String: String])?["scattered"], "orbit")
        XCTAssertNil(d.object(forKey: "constellationLinkOpacity"))
        let floating = try XCTUnwrap(d.dictionary(forKey: LyricStyleProfiles.storeKey(.floating)))
        XCTAssertEqual(floating["lyricComposition"] as? String, "scattered")
        XCTAssertEqual((floating["custom.wordArrivalByStyle"] as? [String: String])?["scattered"], "orbit")
        XCTAssertEqual(floating["lyricScale"] as? Double, 0.8)
        let settings = Settings(defaults: d, notifications: NotificationCenter())
        XCTAssertEqual(settings.arrival(in: .scattered), .orbit)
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

private extension UserDefaults {
    func settingOnly(_ key: String, _ value: Any) -> UserDefaults {
        set(value, forKey: key)
        return self
    }
}
