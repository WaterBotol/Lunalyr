import XCTest
@testable import VersoCustom

/// Share a Look: the file and the code round-trip, reading is tolerant,
/// and an import only adds a Look. Every store reads and writes a
/// throwaway suite; no file outside the test's temporary folder is touched.
@MainActor
final class LookSharingTests: XCTestCase {
    private func store() -> (LookStore, VersoCustom.Settings, UserDefaults) {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.LookSharing")
        let settings = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        let highlights = LyricHighlightOptions(defaults: defaults)
        return (LookStore(defaults: defaults, settings: settings, highlights: highlights), settings, defaults)
    }

    private let custom = LookValues(wallpaper: .shader, layout: .spoken, typeface: .serif, entrance: .mix,
                                    entranceMix: ["glide", "pop"], highlight: .custom, highlightCustomHex: "#ff8800")

    private func json(_ object: Any) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    // MARK: Round trip

    func testEveryBuiltInRoundTripsThroughTheFileAndTheCode() throws {
        for look in Look.builtIns {
            let share = LookShare(looks: [.init(name: look.name, values: look.values)])
            XCTAssertEqual(try LookShare.read(share.fileData()).get(), share, look.name)
            XCTAssertEqual(try LookShare.read(code: share.code()).get(), share, look.name)
        }
    }

    func testACustomLookRoundTripsWithItsMixAndColour() throws {
        let share = LookShare(looks: [.init(name: "Late night", values: custom)])
        let back = try LookShare.read(share.fileData()).get()
        XCTAssertEqual(back.looks.first?.values, custom)
        XCTAssertEqual(back.looks.first?.values.highlightCustomHex, "#FF8800")
        XCTAssertEqual(try LookShare.read(code: share.code()).get(), share)
    }

    func testTheCodeIsOneShortLine() {
        let code = LookShare(looks: [.init(name: "Late night", values: custom)]).code()
        XCTAssertTrue(code.hasPrefix(LookShare.codePrefix))
        XCTAssertFalse(code.contains("\n"))
        XCTAssertFalse(code.contains("="), "no padding")
        XCTAssertLessThan(code.count, 400)
    }

    func testACodePastedWithSpacesAroundItStillReads() throws {
        let code = LookShare(looks: [.init(name: "Quiet copy", values: Look.builtIns[1].values)]).code()
        XCTAssertEqual(try LookShare.read(code: "  \(code)\n").get().looks.first?.name, "Quiet copy")
        XCTAssertEqual(try LookShare.read(Data("\n\(code) ".utf8)).get().looks.first?.name, "Quiet copy")
    }

    func testTheFileHoldsOnlyWhatALookCovers() throws {
        let data = LookShare(looks: [.init(name: "Late night", values: custom)]).fileData()
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["format", "version", "looks"])
        let entry = try XCTUnwrap((root["looks"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(entry.keys), ["name", "wallpaper", "layout", "typeface", "entrance", "entranceMix",
                                         "highlight", "highlightCustomHex"])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("/"), "no paths")
        XCTAssertFalse(text.lowercased().contains("token"))
    }

    // MARK: Tolerant reading

    func testUnknownKeysAreIgnored() throws {
        let data = json(["format": "lunalyr.look", "version": 9, "future": ["x": 1],
                         "looks": [["name": "Poster copy", "wallpaper": "colourOnly", "layout": "hinge",
                                    "typeface": "manrope", "entrance": "automatic", "highlight": "complement",
                                    "importedWallpaperPath": "/Volumes/Media/a.mov", "apiToken": "abc"]]])
        let entry = try XCTUnwrap(LookShare.read(data).get().looks.first)
        XCTAssertEqual(entry.values, Look.builtIns[3].values)
    }

    func testAnUnknownEntranceKeepsTheRestOfTheLook() throws {
        let data = json(["format": "lunalyr.look",
                         "looks": [["name": "From the future", "wallpaper": "visualizer", "layout": "cascade",
                                    "typeface": "sans", "entrance": "teleport", "highlight": "album"]]])
        let values = try XCTUnwrap(LookShare.read(data).get().looks.first?.values)
        XCTAssertEqual(values.wallpaper, .visualizer)
        XCTAssertEqual(values.layout, .spoken, "a cut layout comes in as its heir")
        XCTAssertEqual(values.typeface, .sans)
        XCTAssertEqual(values.entrance, .automatic)
    }

    func testUnknownValuesFallBackFieldByField() throws {
        let data = json(["format": "lunalyr.look",
                         "looks": [["name": 12, "wallpaper": "hologram", "layout": "editorial",
                                    "typeface": "comicSans", "entrance": "mix", "entranceMix": ["warp", 3, "fade", "fade"],
                                    "highlight": "custom", "highlightCustomHex": "orange"]]])
        let entry = try XCTUnwrap(LookShare.read(data).get().looks.first)
        XCTAssertEqual(entry.name, "Shared Look")
        XCTAssertEqual(entry.values.wallpaper, .auto)
        XCTAssertEqual(entry.values.layout, .scattered, "an old layout name reads as today's")
        XCTAssertEqual(entry.values.typeface, ShippedDefaults.fontChoice)
        XCTAssertEqual(entry.values.entrance, .mix)
        XCTAssertEqual(entry.values.entranceMix, ["fade"])
        XCTAssertEqual(entry.values.highlight, .album, "a colour that can't be read isn't kept")
        XCTAssertNil(entry.values.highlightCustomHex)
    }

    func testAMixWithNoKnownEntrancesBecomesMatchTheStyle() throws {
        let data = json(["format": "lunalyr.look",
                         "looks": [["wallpaper": "desktop", "entrance": "mix", "entranceMix": ["warp"]]]])
        let values = try XCTUnwrap(LookShare.read(data).get().looks.first?.values)
        XCTAssertEqual(values.entrance, .automatic)
        XCTAssertNil(values.entranceMix)
    }

    func testOnlyCatalogueGoogleFamiliesComeIn() throws {
        let known = try XCTUnwrap(GoogleFontsCatalog.allFamilies.first)
        func typeface(_ family: String) throws -> (Settings.FontChoice, String?) {
            let data = json(["format": "lunalyr.look",
                             "looks": [["wallpaper": "auto", "typeface": "google", "fontFamily": family]]])
            let values = try XCTUnwrap(LookShare.read(data).get().looks.first?.values)
            return (values.typeface, values.fontFamily)
        }
        XCTAssertEqual(try typeface(known).0, .google)
        XCTAssertEqual(try typeface(known).1, known)
        XCTAssertEqual(try typeface("Not A Real Family 123").0, ShippedDefaults.fontChoice)
        XCTAssertEqual(try typeface("../../etc/passwd").0, ShippedDefaults.fontChoice)
    }

    func testAnInstalledFamilyComesInByName() throws {
        let data = json(["format": "lunalyr.look",
                         "looks": [["wallpaper": "auto", "typeface": "installed", "fontFamily": "  Gill   Sans "]]])
        let values = try XCTUnwrap(LookShare.read(data).get().looks.first?.values)
        XCTAssertEqual(values.typeface, .installed)
        XCTAssertEqual(values.fontFamily, "Gill Sans")
    }

    func testLongAndControlCharacterNamesAreTidied() {
        XCTAssertEqual(LookShare.name("A\u{0007}  b\n c"), "A b c")
        XCTAssertEqual(LookShare.name(String(repeating: "x", count: 80)).count, LookNameSheet.maximumLength)
        XCTAssertEqual(LookShare.name("   "), "Shared Look")
    }

    func testWhatIsNotALookIsRefused() {
        XCTAssertEqual(LookShare.read(Data("hello".utf8)).failure, .notALook)
        XCTAssertEqual(LookShare.read(json(["format": "something.else", "looks": []])).failure, .notALook)
        XCTAssertEqual(LookShare.read(json(["format": "lunalyr.look", "looks": [["name": "x"]]])).failure, .empty)
        XCTAssertEqual(LookShare.read(code: "lunalyr-look:%%%").failure, .notALook)
        XCTAssertEqual(LookShare.read(code: "not a code").failure, .notALook)
        XCTAssertEqual(LookShare.read(Data(count: LookShare.maximumBytes + 1)).failure, .tooLarge)
    }

    func testAtMostFiftyLooksComeInFromOneFile() throws {
        let entry: [String: Any] = ["wallpaper": "desktop"]
        let data = json(["format": "lunalyr.look", "looks": Array(repeating: entry, count: 80)])
        XCTAssertEqual(try LookShare.read(data).get().looks.count, LookShare.maximumLooks)
    }

    func testFileNamesAreSafe() {
        XCTAssertEqual(LookShare.fileName(for: "Late night"), "Late night.lunalyrlook")
        XCTAssertEqual(LookShare.fileName(for: "a/b:c"), "a-b-c.lunalyrlook")
        XCTAssertEqual(LookShare.fileName(for: " "), "Look.lunalyrlook")
    }

    // MARK: Importing

    func testImportAddsWithANewIdAndAFreeNameWithoutApplying() throws {
        let (looks, settings, _) = store()
        let before = settings.backgroundMode
        let share = LookShare(looks: [.init(name: "Matched", values: custom)])
        let added = looks.importLooks(share)
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added[0].name, "Matched 2", "a name in use gets a number")
        XCTAssertFalse(added[0].isBuiltIn)
        XCTAssertEqual(added[0].values, custom)
        XCTAssertNil(looks.current, "importing chooses nothing")
        XCTAssertEqual(settings.backgroundMode, before, "and changes no setting")
        XCTAssertEqual(looks.userLooks.map(\.id), added.map(\.id))
        let again = looks.importLooks(share)
        XCTAssertNotEqual(again[0].id, added[0].id)
        XCTAssertEqual(again[0].name, "Matched 3")
    }

    func testAnImportedLookIsKeptAndAppliesLikeAnyOther() throws {
        let (looks, settings, defaults) = store()
        let added = looks.importLooks(LookShare(looks: [.init(name: "Late night", values: custom)]))
        let reloaded = LookStore(defaults: defaults, settings: settings, highlights: LyricHighlightOptions(defaults: defaults))
        XCTAssertEqual(reloaded.userLooks.map(\.name), ["Late night"])
        reloaded.apply(try XCTUnwrap(reloaded.look(id: added[0].id)))
        XCTAssertEqual(settings.backgroundMode, .shader)
        XCTAssertEqual(settings.lyricComposition, .spoken)
        XCTAssertEqual(reloaded.liveValues, custom)
    }

    func testImportingAFileFromDisk() throws {
        let (looks, _, _) = store()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LookSharing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("Late night.lunalyrlook")
        try LookShare(looks: [.init(name: "Late night", values: custom)]).fileData().write(to: good)
        let bad = folder.appendingPathComponent("notes.lunalyrlook")
        try Data("not a look".utf8).write(to: bad)
        XCTAssertEqual(LookSharing.importFiles([good], into: looks), "Added “Late night” to your Looks.")
        XCTAssertEqual(LookSharing.importFiles([bad], into: looks), "That isn’t a Lunalyr Look.")
        XCTAssertEqual(LookSharing.importCode("nonsense", into: looks), "That isn’t a Lunalyr Look.")
        XCTAssertEqual(looks.userLooks.count, 1)
    }

    func testTheCodeSheetSaysWhyACodeCantBeAdded() {
        XCTAssertNil(LookCodeSheet.problem(with: ""))
        XCTAssertEqual(LookCodeSheet.problem(with: "hello"), "That isn’t a Lunalyr Look.")
        let code = LookShare(looks: [.init(name: "x", values: custom)]).code()
        XCTAssertNil(LookCodeSheet.problem(with: code))
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}
