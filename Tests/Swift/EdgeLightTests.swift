import XCTest
@testable import VersoCustom

@MainActor
final class EdgeLightTests: XCTestCase {
    func testTheStripsGoRoundTheScreenAndNoFurther() {
        for screen in [CGRect(x: 0, y: 0, width: 2560, height: 1440), CGRect(x: -1512, y: 200, width: 1512, height: 982), CGRect(x: 2560, y: 0, width: 1080, height: 1920)] {
            let all = EdgeLight.Side.allCases.map { EdgeLight.frame($0, on: screen) }
            for frame in all { XCTAssertTrue(screen.contains(frame)); XCTAssertEqual(min(frame.width, frame.height), EdgeLight.depth) }
            XCTAssertEqual(all.reduce(.null) { $0.union($1) }, screen)
        }
    }

    func testItNeverTakesTheMouseOrCoversAFilm() {
        let window = EdgeLightController.window(CGRect(x: 0, y: 0, width: 100, height: 30))
        XCTAssertTrue(window.ignoresMouseEvents); XCTAssertFalse(window.isOpaque); XCTAssertFalse(window.canBecomeKey && window.isKeyWindow)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenNone)); XCTAssertLessThan(window.level.rawValue, NSWindow.Level.mainMenu.rawValue); XCTAssertGreaterThan(window.level.rawValue, NSWindow.Level.normal.rawValue)
    }

    func testFourColoursWhateverTheCover() {
        let grey = [SIMD3<Double>(0, 0, 0.5), SIMD3(0.3, 0.02, 0.9)], one = [SIMD3<Double>(0.95, 0.8, 0.4)], many = [SIMD3<Double>(0.0, 0.9, 0.5), SIMD3(0.3, 0.7, 0.6), SIMD3(0.6, 0.8, 0.7), SIMD3(0.8, 0.5, 0.9), SIMD3(0.61, 0.8, 0.7)]
        for grid in [[], grey, one, many] {
            let found = EdgeLight.colours(grid); XCTAssertEqual(found.count, 4)
            for colour in found { XCTAssertTrue((0...1).contains(colour.x)); XCTAssertGreaterThan(colour.y, 0.25); XCTAssertGreaterThanOrEqual(colour.z, 0.88) }
            for i in 1..<4 { XCTAssertNotEqual(found[i].x, found[0].x) }
        }
        XCTAssertEqual(Set(EdgeLight.colours(many).map(\.x)), [0.0, 0.3, 0.6, 0.8])
    }

    func testItsStrengthGoesWithTheSound() {
        XCTAssertLessThan(EdgeLight.strength(level: 0.2, bass: 0.1), EdgeLight.strength(level: 0.6, bass: 0.9)); XCTAssertGreaterThan(EdgeLight.strength(level: 0, bass: 0), 0.3); XCTAssertLessThanOrEqual(EdgeLight.strength(level: 5, bass: 5), 1)
    }

    func testItIsOffUntilItIsAskedFor() throws {
        let name = "EdgeLightTests", defaults = try XCTUnwrap(UserDefaults(suiteName: name)); defaults.removePersistentDomain(forName: name); defer { defaults.removePersistentDomain(forName: name) }
        let options = DesktopOptions(defaults: defaults); XCTAssertFalse(options.lightsEdges)
        options.lightsEdges = true; XCTAssertTrue(DesktopOptions(defaults: defaults).lightsEdges); XCTAssertFalse(DesktopOptions.lookKeys.contains(DesktopOptions.Keys.lightsEdges))
    }

    /// What it looks like, for a look (`ZZ_OUT`).
    func testAStripIsDrawn() throws {
        let view = EdgeLightView(side: .top, frame: CGRect(x: 0, y: 0, width: 600, height: EdgeLight.depth)); view.show(EdgeLight.colours([SIMD3(0.0, 0.9, 0.5), SIMD3(0.6, 0.8, 0.7)]), fades: false); view.layoutSubtreeIfNeeded(); view.set(1, over: 0)
        XCTAssertEqual(view.strength, 1)
    }
}
