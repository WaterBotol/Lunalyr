import XCTest
@testable import VersoCustom

/// The release extras' menu-bar states stay inside the panel's height
/// budget, as `MenuBarTests.testEveryPanelStateFitsTheHeightBudget` holds
/// the panel's own states.
@MainActor
final class ExtrasPanelBudgetTests: XCTestCase {
    func testTheExtrasPanelStatesFitTheHeightBudget() throws {
        let cases = UISnapshotCatalogue.extras.filter { $0.name.hasPrefix("extras/menu-bar") }
        XCTAssertFalse(cases.isEmpty)
        for snapshot in cases {
            let scene = UISnapshotScene(player: snapshot.player)
            defer { scene.tearDown() }
            snapshot.prepare(scene)
            let view = snapshot.view(scene).lunalyrModels(scene.models).defaultAppStorage(scene.defaults)
            let image = try UISnapshotRenderer.render(view, chrome: .none, size: .fitting(width: 0, maxHeight: 2000),
                                                      look: .light, pump: scene.pump)
            let width = CGFloat(image.width) / UISnapshotRenderer.scale
            let height = CGFloat(image.height) / UISnapshotRenderer.scale
            XCTAssertEqual(width, LunalyrDesign.Layout.menuPanelWidth, "\(snapshot.name) is \(width) points wide")
            XCTAssertLessThan(height, MenuBarView.maximumPanelHeight(screens: [UISnapshotDisplay.visibleFrame]),
                              "\(snapshot.name) is \(height) points tall")
        }
    }
}
