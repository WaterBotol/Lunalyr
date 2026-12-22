import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// The redesigned menu-bar panel (SPEC.md section 7): the Lyrics section, the
/// Wallpaper submenu, Open Lyric Card… and the panel's sizes. Every store
/// reads and writes a throwaway suite.
@MainActor
final class MenuBarPanelTests: XCTestCase {
    private struct Stores {
        let settings: VersoCustom.Settings
        let looks: LookStore
    }

    private func stores() -> Stores {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.MenuBarPanel")
        let settings = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        let highlights = LyricHighlightOptions(defaults: defaults)
        return Stores(settings: settings, looks: LookStore(defaults: defaults, settings: settings, highlights: highlights))
    }

    private func builtIn(_ name: String) -> Look {
        Look.builtIns.first { $0.name == name }!
    }

    // MARK: Lyrics (in the Look switcher's place)

    private static let found = LyricChoices(choices: [
        .init(id: "lrclib", title: "LRCLIB · Word by word", detail: "Song · Artist · 3:34", isCurrent: true),
        .init(id: "netease", title: "NetEase · Line by line", detail: "Song · Artist · 3:35", isCurrent: false),
    ], closeMatches: [
        .init(id: "musixmatch", title: "Musixmatch · Line by line", detail: "Song (Live) · Artist · 4:10", isCurrent: false,
              reason: "a live version"),
    ])

    func testTheLyricsRowNamesWhereTheLyricsCameFrom() {
        XCTAssertEqual(MenuBarLyricSource.source(Self.found), "LRCLIB · Word by word")
        XCTAssertEqual(MenuBarLyricSource.status(Self.found), "2 others found")
        var one = Self.found
        one.closeMatches = []
        XCTAssertEqual(MenuBarLyricSource.status(one), "1 other found")
        XCTAssertEqual(MenuBarLyricSource.source(.none), "None found")
        XCTAssertNil(MenuBarLyricSource.status(.none))
        XCTAssertEqual(MenuBarLyricSource.status(LyricChoices(searching: true)), "Searching…")
        XCTAssertEqual(MenuBarLyricSource.source(LyricChoices(searching: true)), "Searching…")
        var pinned = Self.found
        pinned.pinned = true
        XCTAssertEqual(MenuBarLyricSource.status(pinned), "Chosen for this song")
    }

    func testTheSourceMenuListsEveryLyricsFoundThenTheWaysOut() {
        func menu(_ choices: LyricChoices) -> [MenuPanelMenuItem] {
            MenuBarLyricSource.items(choices, use: { _ in }, automatic: {}, again: {}, tapSync: ("Tap to Sync Lyrics…", {}), settings: {})
        }
        let items = menu(Self.found)
        let titles = items.filter { !$0.isSeparator }.map(\.title)
        XCTAssertEqual(titles, ["LRCLIB · Word by word", "NetEase · Line by line",
                                "Musixmatch · Line by line — a live version", "Search Every Source Again", "Tap to Sync Lyrics…",
                                "Find Lyrics in Settings…"])
        XCTAssertEqual(items.first?.checked, true)
        XCTAssertEqual(items.first?.enabled, false, "the lyrics showing can't be picked again")
        var pinned = Self.found
        pinned.pinned = true
        XCTAssertTrue(menu(pinned).map(\.title).contains("Return to Automatic"))
        XCTAssertEqual(menu(LyricChoices.none).first?.title, "No other lyrics found yet")
    }

    // MARK: Submenus

    /// What is set once and left is under More: the player, Discord and updates.
    func testMoreHasThePlayerDiscordAndUpdates() {
        var toggled = 0, chosen = 0
        let items = MenuBarFooter.items(players: [("auto", "Automatic", true, { chosen += 1 }), ("music", "Apple Music", false, { chosen += 1 })],
                                        discord: true, toggleDiscord: { toggled += 1 }, canUpdate: false, update: {})
        XCTAssertEqual(items.filter { !$0.isSeparator && !$0.isHeader }.map(\.title),
                       ["Automatic", "Apple Music", MenuBarFooter.discordTitle, MenuBarFooter.updatesTitle])
        XCTAssertEqual(items.first { $0.id == "discord" }?.checked, true)
        XCTAssertEqual(items.first { $0.id == "updates" }?.enabled, false, "until the update service has started")
        items.first { $0.id == "discord" }?.action()
        items.first { $0.id == "player.music" }?.action()
        XCTAssertEqual([toggled, chosen], [1, 1])
    }

    func testSubmenuSeparatorsAreNotChoices() {
        XCTAssertTrue(MenuPanelMenuItem.separator().isSeparator)
        XCTAssertFalse(MenuPanelMenuItem(id: "options", title: "Wallpaper Settings…") {}.isSeparator)
    }

    // MARK: Open Lyric Card…

    func testOpenLyricCardIsAnActionNamedAsEverywhereAndNeedsASong() {
        XCTAssertEqual(MenuBarLyricCardRow.title, "Open Lyric Card…")
        XCTAssertEqual(MenuBarLyricCardRow.title, LunalyrExtras.Titles.copyCard)
        XCTAssertTrue(MenuBarLyricCardRow.isEnabled(hasTrack: true))
        XCTAssertFalse(MenuBarLyricCardRow.isEnabled(hasTrack: false), "disabled with nothing playing")
    }

    func testOpenLyricCardRunsItsActionOnlyWithASong() {
        var opened = 0
        XCTAssertTrue(MenuBarLyricCardRow.press(hasTrack: true) { opened += 1 })
        XCTAssertEqual(opened, 1, "a click opens the lyric card window")
        XCTAssertFalse(MenuBarLyricCardRow.press(hasTrack: false) { opened += 1 })
        XCTAssertEqual(opened, 1, "nothing playing: the row is disabled and does nothing")
    }

    // MARK: Sizes and words

    func testThePanelScrollsOnlyPastTheSmallestScreen() {
        XCTAssertEqual(MenuBarView.maximumPanelHeight(screens: [NSRect(x: 0, y: 0, width: 1470, height: 853),
                                                                NSRect(x: 0, y: 0, width: 2560, height: 1400)]), 829)
        XCTAssertEqual(MenuBarView.maximumPanelHeight(screens: []), MenuBarView.fallbackPanelHeight)
    }

    func testIdleSaysWhichPlayersAreFollowed() {
        XCTAssertEqual(MenuBarNowPlaying.followingLine([.appleMusic, .spotify]), "Following Music and Spotify")
        XCTAssertEqual(MenuBarNowPlaying.followingLine([.appleMusic]), "Following Music")
        XCTAssertEqual(MenuBarNowPlaying.followingLine([]), "Following no players")
    }

    func testProgressTimes() {
        XCTAssertEqual(MenuBarProgress.time(83), "1:23")
        XCTAssertEqual(MenuBarProgress.time(213.9), "3:33")
        XCTAssertEqual(MenuBarProgress.time(3723), "1:02:03")
        XCTAssertEqual(MenuBarProgress.fraction(50, of: 100), 0.5)
        XCTAssertEqual(MenuBarProgress.fraction(150, of: 100), 1)
        XCTAssertEqual(MenuBarProgress.fraction(10, of: 0), 0)
    }
}
