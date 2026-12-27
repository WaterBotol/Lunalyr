import SwiftUI
import XCTest
@testable import VersoCustom

/// The picture pages: the Look row and its objects, the lyric line's
/// handles, the choice grids and the Looks' naming rules.
@MainActor
final class LookCanvasTests: XCTestCase {
    // MARK: Places

    /// (The owner, 24 Dec 2026: "nice and easy to use and simple".)
    func testSettingsIsThreePlacesAndAdvanced() {
        XCTAssertEqual(SettingsPlace.rows.map(\.title), ["Look", "This song", "App", "Advanced"])
        XCTAssertEqual(LookTab.allCases.map(\.title), ["Ready-made", "Lyrics", "Background", "Text"])
        for page in SettingsPage.allCases { XCTAssertEqual(SettingsPlace.page(page).row, .advanced) }
        for place in SettingsPlace.rows + SettingsPage.allCases.map(SettingsPlace.page) {
            XCTAssertEqual(SettingsPlace(stored: place.stored), place, place.stored)
            XCTAssertNotNil(NSImage(systemSymbolName: place.symbol, accessibilityDescription: nil), place.symbol)
        }
        // What an earlier version, or nothing, stored opens Look.
        for old in ["", "wallpaper", "general", "page.zzqx"] { XCTAssertEqual(SettingsPlace(stored: old), .look) }
    }

    /// Nothing went: every full page is on Advanced, once, and its search
    /// finds every setting there is.
    func testAdvancedHasEveryPageAndFindsEverySetting() {
        XCTAssertEqual(Set(AdvancedPage.pages.map(\.page)), Set(SettingsPage.allCases))
        XCTAssertEqual(AdvancedPage.pages.count, SettingsPage.allCases.count)
        for entry in SettingsCatalogue.all { XCTAssertTrue(SettingsCatalogue.search(entry.label).contains(entry), entry.id) }
        for query in ["softening", "typing dots", "text backing", "darkening", "listen along", "capture method"] { XCTAssertFalse(SettingsCatalogue.search(query).isEmpty, query) }
    }

    /// Another surface's destination opens where that setting is.
    func testEveryDestinationOpensAPlaceThatHasIt() {
        XCTAssertEqual(SettingsPlace(.wallpaper), .look); XCTAssertEqual(LookTab(SettingsDestination.wallpaper), .background)
        XCTAssertEqual(SettingsPlace(.layout), .look); XCTAssertEqual(LookTab(SettingsDestination.layout), .lyrics)
        XCTAssertEqual(SettingsPlace(.lyricStyle), .look); XCTAssertEqual(LookTab(SettingsDestination.lyricStyle), .text)
        XCTAssertEqual(SettingsPlace(.timing), .song); XCTAssertEqual(SettingsPlace(.general), .app); XCTAssertEqual(SettingsPlace(.menuBarAndShortcuts), .app)
        for destination in SettingsDestination.allCases {
            // One that names a section opens the page that section is on.
            if SettingsAnchor(destination) != nil, destination != .menuBarAndShortcuts { XCTAssertEqual(SettingsPlace(destination), .page(SettingsPage(destination)), "\(destination)") }
        }
    }

    func testEveryBackgroundAndVisualiserIsOffered() {
        let modes = (BackgroundChoice.plain + BackgroundChoice.others).compactMap { choice -> VersoCustom.Settings.BackgroundMode? in if case .mode(let mode) = choice { return mode }; return nil }
        XCTAssertEqual(Set(modes + [.visualizer]), Set(LookChoices.wallpaperTypes.map(\.listed)))
        XCTAssertEqual(BackgroundChoice.scenes.count, WallpaperScene.all.count)
        for scene in WallpaperScene.all where scene != .perSong { XCTAssertNotNil(SceneStill.image(scene), "\(scene.title) has no picture") }
        for layout in LyricComposition.allCases { XCTAssertNotNil(OnboardingStill.layout(layout), "\(layout.title) has no picture") }
        XCTAssertEqual(Set((BackgroundChoice.plain + BackgroundChoice.scenes + BackgroundChoice.others).map(\.title)).count, BackgroundChoice.plain.count + BackgroundChoice.scenes.count + BackgroundChoice.others.count, "no two are called the same")
    }

    /// The mixes, first whichever suits the song; and those round one layout stay for whoever uses one.
    func testReadyMadeLooksAreTheMixes() {
        XCTAssertEqual(Look.ready.map(\.name), ["Matched to the song"] + LyricMix.all.map(\.name))
        XCTAssertTrue(Look.ready.allSatisfy(\.isMix)); XCTAssertEqual(Set(Look.ready.map(\.summary)).count, Look.ready.count)
        for look in Look.ready { XCTAssertEqual(Set(LyricMix.pictured(look.values.mix!)).count, 4, look.name) }
        XCTAssertEqual(Look.single.map(\.name), ["Rolling", "Crossword", "Loud", "Shadow play", "Tower", "Cover cut", "Carousel", "Novel"])
        XCTAssertTrue(Look.single.allSatisfy { $0.isBuiltIn && !$0.isMix })
    }

    /// Surprise me: never what shows already, and never something that needs
    /// a file, a page of a book or a chat.
    func testASurpriseIsAlwaysSomethingElseThatWorks() {
        struct Dice: RandomNumberGenerator { var state: UInt64; mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ (state >> 29) } }
        var dice = Dice(state: 7), layouts = Set<String>(), scenes = Set<String>()
        let now = Look.single[0].values
        for _ in 0..<400 {
            let made = LookStore.surprise(from: now, scene: .album(.waves), using: &dice)
            XCTAssertNotEqual(made.look.layout, now.layout); XCTAssertNotEqual(made.look.typeface, now.typeface); XCTAssertNotEqual(made.scene, .album(.waves))
            XCTAssertFalse([.book, .textMessages, .road].contains(made.look.layout)); XCTAssertFalse([.custom, .musicVideo, .desktop].contains(made.look.wallpaper))
            if let layout = made.look.layout, let entrance = made.look.entrance, entrance != .automatic { XCTAssertTrue(EntranceSupport.appliesToSungWords(entrance, in: layout)) }
            layouts.insert(made.look.layoutTitle); if let scene = made.scene { scenes.insert(scene.id) }
        }
        XCTAssertEqual(layouts.count, LyricComposition.allCases.count - 4); XCTAssertGreaterThan(scenes.count, 15)
    }

    /// "Where should lyrics show?" sets every monitor, and says so when they differ.
    func testWhereLyricsShow() throws {
        let name = "LunalyrTests-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let options = FloatingLyricsOptions(defaults: defaults), displays = ["a", "b"]
        for place in LyricPlace.allCases { place.choose(options, displays: displays); XCTAssertEqual(LyricPlace.current(options, displays: displays), place) }
        XCTAssertFalse(options.showsLyrics)
        LyricPlace.desktop.choose(options, displays: displays); options.setChoice(.both, for: "b")
        XCTAssertNil(LyricPlace.current(options, displays: displays))
    }

    func testSidebarArrowsHoldAtEitherEnd() {
        let rows = SettingsPlace.rows
        XCTAssertEqual(SettingsSidebar.page(from: SettingsPlace.look, by: 1, in: rows), .song); XCTAssertEqual(SettingsSidebar.page(from: SettingsPlace.look, by: -1, in: rows), .look)
        XCTAssertEqual(SettingsSidebar.page(from: SettingsPlace.advanced, by: 1, in: rows), .advanced); XCTAssertNil(SettingsSidebar.page(from: SettingsPlace.look, by: 1, in: []))
    }

    // MARK: Objects

    func testObjectsMapToTheirStoredPages() {
        for object in LookObject.allCases {
            XCTAssertEqual(LookObject(page: object.page), object)
        }
        XCTAssertNil(LookObject(page: .performance))
        XCTAssertEqual(LookObject.allCases.map(\.title), ["Wallpaper", "Layout", "Text", "Animated covers"])
        XCTAssertTrue(LookObject.animation.isLyrics, "Animation boxes the line and offers Desktop and Floating")
        XCTAssertFalse(LookObject.covers.isLyrics)
        // Destinations from other surfaces land on the right object.
        XCTAssertEqual(LookObject(page: SettingsPage(.wallpaper)), .wallpaper)
        XCTAssertEqual(LookObject(page: SettingsPage(.musicResponse)), .wallpaper)
        XCTAssertEqual(LookObject(page: SettingsPage(.lyricStyle)), .lyrics)
        XCTAssertEqual(LookObject(page: SettingsPage(.animatedCovers)), .covers)
    }

    // MARK: Lyric size handles

    func testDraggingACornerOutwardGrowsLyricSizeWithinItsRange() {
        let corner = CGPoint(x: 100, y: 50)
        // Half as far again from the centre: half as large again.
        XCTAssertEqual(LyricSizeDrag.scale(startScale: 1, start: corner, translation: CGSize(width: 50, height: 25)),
                       1.5, accuracy: 0.001)
        XCTAssertEqual(LyricSizeDrag.scale(startScale: 1, start: corner, translation: CGSize(width: -10, height: -5)),
                       0.9, accuracy: 0.001)
        // Any corner: the top-left one grows when dragged up and left.
        XCTAssertEqual(LyricSizeDrag.scale(startScale: 1, start: CGPoint(x: -100, y: -50),
                                           translation: CGSize(width: -20, height: -10)), 1.2, accuracy: 0.001)
        // Held to the slider's range, and past the centre doesn't flip it.
        XCTAssertEqual(LyricSizeDrag.scale(startScale: 1, start: corner, translation: CGSize(width: 400, height: 200)), 1.5)
        XCTAssertEqual(LyricSizeDrag.scale(startScale: 1, start: corner, translation: CGSize(width: -300, height: -150)), 0.7)
        XCTAssertEqual(LyricSizeDrag.scale(startScale: 1.2, start: .zero, translation: CGSize(width: 40, height: 0)), 1.2)
        XCTAssertEqual(LyricSizeDrag.range, 0.7...1.5)
    }

    func testTheLineBoxGrowsWithLyricSizeAndStaysCentredOnTheStage() {
        let picture = CGSize(width: 584, height: 380)
        let small = LyricSizeDrag.box(in: picture, scale: 0.7)
        let large = LyricSizeDrag.box(in: picture, scale: 1.3)
        XCTAssertLessThan(small.width, large.width)
        XCTAssertEqual(small.midX, picture.width / 2, accuracy: 0.5)
        XCTAssertEqual(large.midY, picture.height / 2, accuracy: 0.5)
        // Never past the lyric stage (80 % of the width).
        XCTAssertLessThanOrEqual(LyricSizeDrag.box(in: picture, scale: 1.5).width, picture.width * 0.8 + 0.5)
    }

    // MARK: Choices

    func testTheChoiceGridsHoldEveryOption() {
        XCTAssertEqual(Set(LookChoices.wallpaperTypes), Set(Settings.BackgroundMode.allCases.map(\.listed)), "both kinds of scene are Visualisers")
        XCTAssertEqual(LookChoices.wallpaperTypes.count, 7)
        XCTAssertEqual(LookChoices.layouts.count, LyricComposition.allCases.count + 1)
        XCTAssertNil(LookChoices.layouts.first ?? .scattered, "Custom Mix first")
        XCTAssertEqual(Set(LookChoices.layouts.compactMap { $0 }), Set(LyricComposition.allCases))
        XCTAssertEqual(Set(LookChoices.typefaces), Set(Settings.FontChoice.allCases))
        XCTAssertEqual(LookChoices.typefaces.map(LookChoices.shortName),
                       ["Custom Mix", "Manrope", "SF Pro", "Avenir", "Charter", "Rockwell", "Rounded", "Google", "Installed"])
    }

    /// The spec's tile sizes at the default window: 139 x 70 types, 89 x 52
    /// layouts, 75 x 47 Looks.
    func testTileSizesMatchTheSpecAtTheDefaultWindow() {
        XCTAssertEqual(ChoiceGridMetrics.tile(count: 4, ratio: 0.5, width: 584), CGSize(width: 139, height: 70))
        XCTAssertEqual(ChoiceGridMetrics.tile(count: 6, ratio: 56.0 / 96.0, width: 584).width, 89)
        XCTAssertEqual(ChoiceGridMetrics.tile(count: 3, ratio: 0.625, width: 246, gap: 10), CGSize(width: 75, height: 47))
        XCTAssertEqual(ChoiceGridMetrics.rows(Array(0..<15), count: 6).map(\.count), [6, 6, 3])
    }

    func testChoosingAWallpaperTileSetsTheTypeOrAsksForAFile() {
        let settings = Settings(defaults: LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.LookCanvas"),
                                notifications: NotificationCenter())
        var asked = 0
        WallpaperTypeChoices.choose(.shader, settings: settings, chooseImport: { asked += 1 })
        XCTAssertEqual(settings.backgroundMode, .shader)
        settings.customWallpaperPath = ""
        WallpaperTypeChoices.choose(.custom, settings: settings, chooseImport: { asked += 1 })
        XCTAssertEqual(asked, 1, "nothing imported yet: ask for a file")
        XCTAssertEqual(settings.backgroundMode, .shader, "the type waits for the file")
    }

    // MARK: Looks

    func testSaveAsLookSuggestsAFreeNameAndChecksIt() {
        let looks = Look.builtIns
        XCTAssertEqual(LooksSection.defaultName(for: looks[0], in: looks), "Matched copy")
        XCTAssertEqual(LooksSection.defaultName(for: nil, in: looks), "My Look")
        var copy = looks[1]
        copy = Look(id: "x", name: "Matched copy", isBuiltIn: false, values: copy.values)
        XCTAssertEqual(LooksSection.defaultName(for: looks[0], in: looks + [copy]), "Matched copy 2")
        let taken = Set(looks.map { $0.name.lowercased() })
        XCTAssertNil(LookNameSheet.problem(with: "Late train", taken: taken))
        XCTAssertNotNil(LookNameSheet.problem(with: "  ", taken: taken))
        XCTAssertNotNil(LookNameSheet.problem(with: "quiet", taken: taken), "names are unique, any case")
        XCTAssertNotNil(LookNameSheet.problem(with: String(repeating: "a", count: 31), taken: taken))
        XCTAssertNil(LookNameSheet.problem(with: String(repeating: "a", count: 30), taken: taken))
    }

    // MARK: Pages without a picture

    func testAPageKeepsItsColumnFortyFromTheSidebarAndSixHundredWide() {
        let wide = SettingsDetail.margins(for: 914)
        XCTAssertEqual(wide.leading + SettingsDetail.formPadding, 40)
        XCTAssertEqual(914 - wide.leading - wide.trailing - 2 * SettingsDetail.formPadding, 600, accuracy: 0.5)
        // Narrower than the column: the same margin both sides.
        let narrow = SettingsDetail.margins(for: 500)
        XCTAssertEqual(narrow.leading, narrow.trailing)
    }
}
