import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// Nothing in a Look inspector may be wider than the inspector: one row that
/// is pushes the whole column past the window's edge and clips every row.
/// Every More options is drawn open, for every wallpaper type and both lyric
/// surfaces, on a throwaway settings store.
@MainActor
final class MoreOptionsWidthTests: XCTestCase {
    /// The inspector less its 20-point sides and the scroll bar that always
    /// shows with a mouse attached.
    private let available = LunalyrDesign.Studio.Layout.inspectorWidth - 40
        - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)

    private func measure<V: View>(_ name: String, _ scene: UISnapshotScene, _ view: V,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let host = NSHostingController(rootView: view
            .environment(\.moreOptionsOpen, true)
            .environment(\.inspectorMeasuring, true)
            .lunalyrModels(scene.models)
            // The page's own switches too, never the app's preferences.
            .defaultAppStorage(scene.defaults))
        let width = host.sizeThatFits(in: CGSize(width: available, height: 20_000)).width
        XCTAssertLessThanOrEqual(width, available + 0.5,
                                 "\(name) is \(width) pt wide; the inspector has \(available) pt",
                                 file: file, line: line)
    }

    func testMusicVideoMoreOptionsFitTheInspector() {
        let scene = UISnapshotScene(player: .playing)
        defer { scene.tearDown() }
        measure("Music video's More options", scene, VStack(alignment: .leading) { MusicVideoMoreOptions() })
    }

    func testEveryWallpaperTypeFitsTheInspector() {
        for mode in Settings.BackgroundMode.allCases {
            let scene = UISnapshotScene(player: .playing)
            scene.settings.backgroundMode = mode
            measure("Wallpaper (\(mode.title))", scene,
                    WallpaperPage(showPerformance: {}, scrollRequest: nil, importer: WallpaperImporter()))
            scene.tearDown()
        }
    }

    /// Its banner, with the longest button there is.
    func testPowerSavingFitsTheInspector() {
        let scene = UISnapshotScene(player: .playing)
        defer { scene.tearDown() }
        scene.settings.backgroundMode = .shader
        scene.settings.lowPowerModeOverride = true
        scene.settings.respectLowPower = true
        XCTAssertNotNil(scene.settings.powerSavingNotice, "the banner is out")
        measure("Wallpaper while saving power", scene,
                WallpaperPage(showPerformance: {}, scrollRequest: nil, importer: WallpaperImporter()))
    }

    /// 26 Dec 2026: "Use my own title colours" brought out three colour wells
    /// side by side, 401 points wide, and the page slid over the picture.
    func testOwnTitleColoursFitTheInspector() {
        for surface in LyricsSurface.allCases {
            let scene = UISnapshotScene(player: .playing)
            let floating = FloatingLyricsOptions(defaults: scene.defaults)
            floating.surface = surface
            scene.defaults.set(true, forKey: OpeningTitle.settingKey)
            scene.defaults.set(true, forKey: OpeningTitle.alwaysKey)
            scene.defaults.set(true, forKey: OpeningTitle.customColoursKey)
            measure("Text with its own title colours (\(surface.title))", scene, LyricStylePage(floating: floating))
            scene.tearDown()
        }
    }

    /// Whatever is in it, a form is as wide as the room it is given.
    func testARowTooWideDoesNotWidenItsColumn() {
        for density in [FormDensity.inspector, .page] {
            let form = ThemedForm { Color.clear.frame(width: 900, height: 20) }.environment(\.formDensity, density)
            let width = NSHostingController(rootView: form).sizeThatFits(in: CGSize(width: 286, height: 400)).width
            XCTAssertEqual(width, 286, accuracy: 0.5, "\(density)")
        }
    }

    func testTextAnimationAndCoversFitTheInspector() {
        for surface in LyricsSurface.allCases {
            let scene = UISnapshotScene(player: .playing)
            let floating = FloatingLyricsOptions(defaults: scene.defaults)
            floating.surface = surface
            measure("Text (\(surface.title))", scene, LyricStylePage(floating: floating))
            measure("Animation (\(surface.title))", scene, AnimationPage(floating: floating))
            scene.tearDown()
        }
        let scene = UISnapshotScene(player: .playing)
        defer { scene.tearDown() }
        measure("Animated covers", scene, CoversPage())
    }
}
