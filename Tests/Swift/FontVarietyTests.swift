import CoreText
import XCTest
@testable import VersoCustom

/// Text › Typeface › Font variety (27 Nov 2026, C4) stands for the three
/// settings it replaced and keeps every stored combination drawing as it
/// did. Each Settings here has its own suite.
@MainActor
final class FontVarietyTests: XCTestCase {
    private func isolatedSettings(_ prepare: (UserDefaults) -> Void = { _ in }) -> (Settings, UserDefaults) {
        let name = "LunalyrTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        let defaults = UserDefaults(suiteName: name)!
        prepare(defaults)
        return (Settings(defaults: defaults, notifications: NotificationCenter()), defaults)
    }

    func testEveryStoredCombinationReadsAsWhatItDrew() {
        let read = FontVariety.reading
        XCTAssertEqual(read(false, false, 1), .off)
        XCTAssertEqual(read(false, true, 1), .editorial)
        XCTAssertEqual(read(false, true, 0.25), .editorial, "a lower amount still draws a second face")
        XCTAssertEqual(read(false, true, 0), .off, "0 % drew no second face")
        XCTAssertEqual(read(false, false, 0), .off)
        XCTAssertEqual(read(true, false, 1), .random)
        XCTAssertEqual(read(true, true, 1), .random, "random always won when drawing")
        XCTAssertEqual(read(true, true, 0), .random)
    }

    func testEachChoiceWritesTheThreeKeysConsistently() {
        let (settings, defaults) = isolatedSettings { defaults in
            defaults.set(true, forKey: "custom.randomizeLyricFonts")
            defaults.set(true, forKey: "custom.editorialTypography")
            defaults.set(0.25, forKey: "custom.editorialAmount")
        }
        XCTAssertEqual(settings.fontVariety, .random)

        settings.fontVariety = .editorial
        XCTAssertEqual(defaults.object(forKey: "custom.randomizeLyricFonts") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "custom.editorialTypography") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "custom.editorialAmount") as? Double, 1, "Editorial is 100 %")
        XCTAssertEqual(settings.fontVariety, .editorial)

        settings.fontVariety = .random
        XCTAssertTrue(settings.randomizeLyricFonts)
        XCTAssertFalse(settings.editorialTypography)
        XCTAssertEqual(settings.fontVariety, .random)

        settings.fontVariety = .off
        XCTAssertFalse(settings.randomizeLyricFonts)
        XCTAssertFalse(settings.editorialTypography)
        XCTAssertEqual(settings.fontVariety, .off)

        // A new Settings on the same suite reads the same choice.
        settings.fontVariety = .editorial
        XCTAssertEqual(Settings(defaults: defaults, notifications: NotificationCenter()).fontVariety, .editorial)
    }

    func testAStoredAmountKeepsDrawingUntilAnotherChoice() {
        let (settings, _) = isolatedSettings { defaults in
            defaults.set(true, forKey: "custom.editorialTypography")
            defaults.set(0.4, forKey: "custom.editorialAmount")
        }
        XCTAssertEqual(settings.fontVariety, .editorial)
        XCTAssertEqual(settings.editorialAmount, 0.4, "nothing stored is rewritten by reading it")
    }

    /// Random with Editorial on draws exactly what Random alone did, so
    /// reading the pair as Random (and writing Editorial off) changes no word.
    func testRandomIgnoresTheEditorialSecondFace() {
        let (settings, _) = isolatedSettings { defaults in
            defaults.set(true, forKey: "custom.randomizeLyricFonts")
        }
        func name(_ face: CTFont) -> String { CTFontCopyPostScriptName(face) as String }
        for seed in UInt64(0)..<8 {
            let plain = settings.lyricMeasureFace(size: 30, hero: false, mood: .neutral, seed: seed, alternate: false,
                                                  text: "word")
            let second = settings.lyricMeasureFace(size: 30, hero: false, mood: .neutral, seed: seed, alternate: true,
                                                   text: "word")
            XCTAssertEqual(name(plain), name(second), "seed \(seed)")
        }
    }

    func testTheMenuIsCataloguedWithTheThreeKeysAndTheOldNames() {
        let entry = SettingsCatalogue.all.first { $0.label == "Font variety" }
        XCTAssertEqual(entry?.page, .typography)
        XCTAssertEqual(Set(entry?.keys ?? []),
                       ["custom.randomizeLyricFonts", "custom.editorialTypography", "custom.editorialAmount"])
        for old in ["Randomise lyric fonts", "Editorial typography", "Editorial amount"] {
            XCTAssertTrue(SettingsCatalogue.search(old).contains { $0.label == "Font variety" }, old)
            XCTAssertFalse(SettingsCatalogue.all.contains { $0.label == old }, old)
        }
    }
}
