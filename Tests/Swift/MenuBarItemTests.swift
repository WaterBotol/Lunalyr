import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// The moon's panel opens on the screen whose moon was clicked (the owner, 25
/// Dec 2026: with two monitors it "sometimes opens it on the primary monitor").
final class MenuBarItemTests: XCTestCase {
    /// The owner's desk: 2560 x 1440 as the main display, the laptop beside and below it.
    private let main = CGRect(x: 0, y: 0, width: 2560, height: 1440), laptop = CGRect(x: -1728, y: 120, width: 1728, height: 1117)
    private func visible(_ screen: CGRect, bar: CGFloat = 25) -> CGRect { CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height - bar) }
    private let size = CGSize(width: 364, height: 520)

    func testAClickOpensItOnTheScreenThatWasClicked() {
        let screens = [main, laptop], moonOnMain = CGRect(x: 2100, y: 1415, width: 30, height: 25)
        // AppKit knows the moon by the main display's; the pointer says otherwise.
        XCTAssertEqual(MenuBarPanelPlace.screen(pointer: CGPoint(x: -400, y: 1230), icon: moonOnMain, screens: screens), 1)
        XCTAssertEqual(MenuBarPanelPlace.screen(pointer: CGPoint(x: 2110, y: 1430), icon: moonOnMain, screens: screens), 0)
        // The very top of a screen still counts as on it.
        XCTAssertEqual(MenuBarPanelPlace.screen(pointer: CGPoint(x: -400, y: laptop.maxY), icon: moonOnMain, screens: screens), 1)
        // From the keyboard there is no pointer to go by: the moon's own screen.
        XCTAssertEqual(MenuBarPanelPlace.screen(pointer: nil, icon: CGRect(x: -500, y: 1212, width: 30, height: 25), screens: screens), 1)
        XCTAssertNil(MenuBarPanelPlace.screen(pointer: nil, icon: nil, screens: []))
    }

    func testItStandsUnderTheMoonAndStaysOnTheScreen() {
        let moon = CGRect(x: 2100, y: 1415, width: 30, height: 25)
        let under = MenuBarPanelPlace.frame(size: size, icon: moon, pointer: CGPoint(x: 2110, y: 1430), screen: main, visible: visible(main))
        XCTAssertEqual(under.minX, 2100); XCTAssertEqual(under.maxY, 1415 - MenuBarPanelPlace.gap)
        // On the laptop, with only the main display's moon known: under the pointer, on the laptop.
        let there = MenuBarPanelPlace.frame(size: size, icon: moon, pointer: CGPoint(x: -400, y: 1230), screen: laptop, visible: visible(laptop, bar: 33))
        XCTAssertTrue(laptop.contains(there)); XCTAssertEqual(there.minX, -414); XCTAssertEqual(there.maxY, laptop.maxY - 33 - MenuBarPanelPlace.gap)
        // By the right edge it moves in rather than off the screen.
        let edge = MenuBarPanelPlace.frame(size: size, icon: CGRect(x: 2500, y: 1415, width: 30, height: 25), pointer: nil, screen: main, visible: visible(main))
        XCTAssertEqual(edge.maxX, main.maxX - MenuBarPanelPlace.margin)
        // A menu bar that hides itself takes no room from the screen: still under the moon.
        let hidden = MenuBarPanelPlace.frame(size: size, icon: moon, pointer: nil, screen: main, visible: main)
        XCTAssertEqual(hidden.maxY, 1415 - MenuBarPanelPlace.gap)
    }

    /// The panel takes the keyboard (search, Esc) without bringing the app
    /// forward, shows over full-screen apps, and is as large as what is in it.
    @MainActor func testThePanelIsAMenusWindow() {
        let (panel, host) = MenuBarItem.makePanel(AnyView(Color.red.frame(width: 364, height: 210)))
        XCTAssertTrue(panel.canBecomeKey); XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel)); XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertLessThan(panel.level.rawValue, NSWindow.Level.popUpMenu.rawValue, "its own menus open over it")
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.fittingSize, CGSize(width: 364, height: 210))
    }

    /// Esc, Settings, the guide and others close it wherever it is open; closed, nothing happens.
    @MainActor func testClosingAClosedPanelDoesNothing() {
        LunalyrNavigation.dismissMenuBarPanel()
        XCTAssertFalse(MenuBarItem.shared.isOpen)
    }
}
