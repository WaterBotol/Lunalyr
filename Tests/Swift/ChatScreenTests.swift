import XCTest
import SwiftUI
import AppKit
@testable import VersoCustom

@MainActor
final class ChatScreenTests: XCTestCase {
    static func item(_ title: String, _ artist: String, current: Bool = false, step: Int? = nil) -> PlayerQueueItem {
        PlayerQueueItem(id: title, title: title, artist: artist, index: 0, isCurrent: current, persistentID: nil,
                        upNextStep: step)
    }

    static let queue = [item("Copper Sky", "Ferro Vale"), item("Kites", "Mara Quill"),
                        item("Porch Light", "Juniper Hale", current: true),
                        item("Slow Tide", "Mara Quill", step: 1), item("Glasshouse", "Oteo Brandt", step: 2),
                        item("Northbound", "Kit and the Lanterns", step: 3)]

    func testUpNextIsWhatFollowsTheSongPlaying() {
        XCTAssertEqual(ChatScreen.upNext(Self.queue).map(\.title), ["Slow Tide", "Glasshouse", "Northbound"])
        XCTAssertEqual(ChatScreen.played(Self.queue).map(\.title), ["Kites", "Copper Sky"], "newest first")
        XCTAssertTrue(ChatScreen.upNext([]).isEmpty)
        XCTAssertTrue(ChatScreen.played([Self.item("Lone", "Nobody")]).isEmpty, "nothing marked playing")
    }

    func testAConversationsLastLineSaysWhenTheSongPlays() {
        let next = ChatScreen.upNext(Self.queue)
        XCTAssertEqual(ChatScreen.detail(next[0], position: 0), "Mara Quill · next")
        XCTAssertEqual(ChatScreen.detail(next[1], position: 1), "Oteo Brandt · after 1 song")
        XCTAssertEqual(ChatScreen.detail(next[2], position: 2), "Kit and the Lanterns · after 2 songs")
        XCTAssertEqual(ChatScreen.detail(Self.item("Untitled", ""), position: 0), "next")
    }

    func testTheSeekBarsClock() {
        XCTAssertEqual(ChatScreen.clock(0), "0:00")
        XCTAssertEqual(ChatScreen.clock(108.9), "1:48")
        XCTAssertEqual(ChatScreen.clock(232), "3:52")
        XCTAssertEqual(ChatScreen.clock(-3), "0:00")
        XCTAssertEqual(ChatScreen.clock(.nan), "0:00")
    }

    func testAStandInCoverKeepsItsColoursForTheSameSong() {
        XCTAssertEqual(ChatScreen.hue(for: "Slow Tide"), ChatScreen.hue(for: "Slow Tide"))
        XCTAssertNotEqual(ChatScreen.hue(for: "Slow Tide"), ChatScreen.hue(for: "Glasshouse"))
        XCTAssertTrue((0..<1).contains(ChatScreen.hue(for: "")))
    }

    struct StubSearch: PlayerSearching {
        var kind: PlayerKind { .appleMusic }
        func search(_ query: String) async throws -> [PlayerSearchResult] {
            guard query.lowercased() == "rain" else { return [] }
            return [PlayerSearchResult(id: "1", kind: .song, title: "Rain on Tin", artist: "Mara Quill", album: "Kites",
                                       artworkURL: nil, target: .libraryTrack(persistentID: "A1"), inLibrary: true)]
        }
        func play(_ result: PlayerSearchResult) async throws {}
        func queue() async throws -> PlayerQueueSnapshot { PlayerQueueSnapshot() }
        func playQueueItem(_ item: PlayerQueueItem) async throws {}
    }

    func testSearchFindsSongsAndPlayingOneClosesIt() async throws {
        var played: [String] = []
        let search = ChatSearch(searcher: { StubSearch() }, play: { played.append($0.title) }, debounce: 0)
        search.run("r")
        XCTAssertEqual(search.status, .idle, "one letter is not searched")
        search.query = "rain"
        search.run("rain")
        XCTAssertEqual(search.status, .searching)
        for _ in 0..<50 where search.results.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(search.results.map(\.title), ["Rain on Tin"])
        XCTAssertEqual(search.status, .idle)
        search.play(search.results[0])
        XCTAssertEqual(played, ["Rain on Tin"])
        XCTAssertEqual(search.query, "")
        XCTAssertTrue(search.results.isEmpty)
        // Typing searches (after the debounce).
        search.query = "snow"
        for _ in 0..<50 where search.status != .message("Nothing found for \u{201C}snow\u{201D}") {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(search.status, .message("Nothing found for \u{201C}snow\u{201D}"))
    }

    /// Play next puts a song after the playing one without playing it, and
    /// keeps the search open; it says when it couldn't.
    func testPlayNextQueuesASongWithoutPlayingIt() async {
        var played: [String] = [], queued: [String] = [], refreshed = 0
        var accepts = true
        let search = ChatSearch(searcher: { StubSearch() }, play: { played.append($0.title) },
                                queueNext: { queued.append($0.title); return accepts },
                                canQueueNext: { $0.kind == .song }, afterQueueing: { refreshed += 1 }, debounce: 0)
        let song = PlayerSearchResult(id: "1", kind: .song, title: "Rain on Tin", artist: "Mara Quill", album: "Kites",
                                      artworkURL: nil, target: .libraryTrack(persistentID: "A1"), inLibrary: true)
        let album = PlayerSearchResult(id: "2", kind: .album, title: "Kites", artist: "Mara Quill", album: "Kites",
                                       artworkURL: nil, target: .address(URL(string: "music://x")!), inLibrary: false)
        search.query = "rain"
        XCTAssertTrue(search.canQueueNext(song))
        XCTAssertFalse(search.canQueueNext(album), "albums only play")
        await search.queueNext(song)
        XCTAssertEqual(queued, ["Rain on Tin"])
        XCTAssertTrue(played.isEmpty, "nothing plays")
        XCTAssertEqual(refreshed, 1)
        XCTAssertEqual(search.note, "\u{201C}Rain on Tin\u{201D} plays next")
        XCTAssertEqual(search.query, "rain", "the search stays open")
        accepts = false
        await search.queueNext(song)
        XCTAssertEqual(search.note, "Couldn\u{2019}t add \u{201C}Rain on Tin\u{201D} to Up next")
        XCTAssertEqual(refreshed, 1)
        await search.queueNext(album)
        XCTAssertEqual(queued.count, 2, "an album is never queued")
    }

    func testUpNextIsReadWhileADisplayShowsTheChatScreen() {
        let state = ChatScreenState.shared
        let reader = MusicQueueReader.shared
        let saved = (reader.wantedByPlayer, state.displays)
        defer { state.update(displays: saved.1); reader.wantedByPlayer = saved.0 }
        state.update(displays: ["display-a"])
        XCTAssertTrue(state.isShowing)
        XCTAssertTrue(reader.wantedByPlayer, "Up next is read while a chat screen shows")
        state.update(displays: [])
        XCTAssertFalse(state.isShowing)
        XCTAssertEqual(reader.wantedByPlayer, DesktopPlayerModel.shared.pane == .queue)
    }

    /// Where the parts sit: the sidebar below the menu bar down the left,
    /// the header across the rest of the top, the chat under it.
    func testTheChatScreensPartsTileTheDisplay() {
        let wide = ChatScreen.layout(in: CGSize(width: 1512, height: 982), top: 33, sidebarShown: true)
        XCTAssertFalse(wide.compact)
        XCTAssertEqual(wide.sidebar, CGRect(x: 0, y: 33, width: ChatScreen.sidebarWidth, height: 949))
        XCTAssertEqual(wide.header, CGRect(x: ChatScreen.sidebarWidth, y: 33, width: 1512 - ChatScreen.sidebarWidth,
                                           height: ChatScreen.headerHeight))
        XCTAssertEqual(wide.pane.minY, wide.header.maxY)
        XCTAssertEqual(wide.pane.maxY, 982)
        XCTAssertEqual(wide.pane.minX, wide.sidebar!.maxX)
        let hidden = ChatScreen.layout(in: CGSize(width: 1512, height: 982), top: 33, sidebarShown: false)
        XCTAssertNil(hidden.sidebar)
        XCTAssertEqual(hidden.header.minX, 0)
        XCTAssertEqual(hidden.pane.width, 1512)
        let narrow = ChatScreen.layout(in: CGSize(width: 800, height: 600), top: 0, sidebarShown: true)
        XCTAssertTrue(narrow.compact)
        XCTAssertEqual(narrow.sidebar?.width, ChatScreen.compactSidebarWidth)
        let tiny = ChatScreen.layout(in: CGSize(width: 50, height: 40), top: 60, sidebarShown: true)
        XCTAssertGreaterThanOrEqual(tiny.pane.height, 0)
        XCTAssertGreaterThanOrEqual(tiny.header.height, 0)
    }

    /// The panels that take the clicks cover exactly the parts the
    /// wallpaper draws, in AppKit's bottom-up screen coordinates.
    func testThePanelsSitOverThePartsTheWallpaperDraws() {
        // A second display to the right of a 1512 x 982 one, with a 33 pt menu bar.
        let screen = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let visible = CGRect(x: 1512, y: 0, width: 1920, height: 1047)
        let top = ChatChromeController.menuBarHeight(frame: screen, visibleFrame: visible)
        XCTAssertEqual(top, 33)
        let layout = ChatScreen.layout(in: screen.size, top: top, sidebarShown: true)
        let sidebar = ChatChromeController.frame(of: layout.sidebar!, on: screen)
        XCTAssertEqual(sidebar, CGRect(x: 1512, y: 0, width: ChatScreen.sidebarWidth, height: 1047),
                       "from the menu bar down to the bottom edge")
        let header = ChatChromeController.frame(of: layout.header, on: screen)
        XCTAssertEqual(header.maxY, 1047, "its top at the menu bar's foot")
        XCTAssertEqual(header.minX, sidebar.maxX)
        XCTAssertEqual(header.maxX, screen.maxX)
        XCTAssertEqual(header.height, ChatScreen.headerHeight)
        XCTAssertTrue(ChatChromeController.shared.windowIDs.isEmpty, "no panels in the test host")
    }

    /// The live chrome (scroll views, the search field) lays out in a
    /// hosting view at both widths, with and without the sidebar.
    func testTheLiveChromeLaysOut() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: ChatScreen.sidebarKey)
        defer { defaults.set(saved, forKey: ChatScreen.sidebarKey) }
        for shown in [true, false] {
            defaults.set(shown, forKey: ChatScreen.sidebarKey)
            for size in [CGSize(width: 1280, height: 800), CGSize(width: 700, height: 480)] {
                let host = NSHostingView(rootView: ChatChrome(size: size, top: 24, search: ChatSearch(debounce: 0))
                    .environmentObject(NowPlayingMonitor.shared))
                host.frame = CGRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                XCTAssertFalse(host.subviews.isEmpty)
            }
        }
    }

    /// The chrome draws at a desk size and folds its sidebar to covers when narrow.
    func testTheChromeDrawsWideAndNarrow() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: ChatScreen.sidebarKey)
        defer { defaults.set(saved, forKey: ChatScreen.sidebarKey) }
        defaults.set(true, forKey: ChatScreen.sidebarKey)
        for (size, compact) in [(CGSize(width: 1280, height: 800), false), (CGSize(width: 700, height: 480), true)] {
            XCTAssertEqual(size.width < ChatScreen.compactWidth, compact)
            let painter = StageLayoutVideoTests.Painter(size: size, renderer: .image)
            defer { painter.close() }
            let rep = try painter.draw(ChatChrome(size: size, search: ChatSearch(debounce: 0))
                .environmentObject(NowPlayingMonitor.shared)
                .environment(\.chatScreenStill, true)
                .background(Color.red))
            // The sidebar's panel (white 0.05) runs down the left edge.
            let sidebar = try XCTUnwrap(rep.colorAt(x: 10, y: Int(size.height) - 20)?.usingColorSpace(.sRGB))
            XCTAssertEqual(sidebar.redComponent, 0.05, accuracy: 0.03)
            // The header's divider sits at its foot, right of the sidebar.
            let right = Int(compact ? ChatScreen.compactSidebarWidth : ChatScreen.sidebarWidth) + 40
            let divider = try XCTUnwrap(rep.colorAt(x: right, y: Int(ChatScreen.headerHeight) - 1)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(divider.redComponent, 0.08)
            // The chat is left to the wallpaper: nothing drawn there.
            let chat = try XCTUnwrap(rep.colorAt(x: right + 100, y: Int(size.height) - 40)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(chat.redComponent, 0.9, "the chat area is the wallpaper's")
        }
    }

    // MARK: Full screen (owner, 1 Dec: "hide the menubar on that screen and be fullscreen")

    /// Every display showing the chat screen goes full screen except the
    /// main one, which only does when its button asks.
    func testFullScreenCoversEveryChatDisplayButTheMainOne() {
        typealias Choices = ChatFullScreen.Choices
        var choices = Choices()
        // One display (a laptop alone): it is the main one, so not by itself.
        XCTAssertEqual(choices.raised(showing: ["laptop"], main: "laptop"), [])
        // Two displays, the chat on the external one: that one only.
        XCTAssertEqual(choices.raised(showing: ["external"], main: "laptop"), ["external"])
        XCTAssertEqual(choices.raised(showing: ["laptop", "external"], main: "laptop"), ["external"])
        // Nothing showing it: nothing raised.
        XCTAssertEqual(choices.raised(showing: [], main: "laptop"), [])
        // The main display's button enters it...
        choices.toggle("laptop", raised: false)
        XCTAssertEqual(choices.raised(showing: ["laptop", "external"], main: "laptop"), ["laptop", "external"])
        // ...and once it stops showing the chat screen, that is forgotten.
        choices.forget(notShowing: ["external"])
        XCTAssertEqual(choices.raised(showing: ["laptop", "external"], main: "laptop"), ["external"])
    }

    /// Left on purpose (Esc or the button), a display stays out, until its
    /// button is pressed again, and the choice is kept across launches.
    func testLeavingFullScreenSticks() throws {
        var choices = ChatFullScreen.Choices()
        choices.leave("external")
        XCTAssertEqual(choices.raised(showing: ["external"], main: "laptop"), [])
        choices.forget(notShowing: [])
        XCTAssertEqual(choices.raised(showing: ["external"], main: "laptop"), [], "unplugged or switched away: still left")
        choices.toggle("external", raised: false)
        XCTAssertEqual(choices.raised(showing: ["external"], main: "laptop"), ["external"])
        choices.toggle("external", raised: true)
        XCTAssertEqual(choices.raised(showing: ["external"], main: "laptop"), [])
        // Kept in the defaults it was given.
        let suite = "ChatFullScreenTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let screen = ChatFullScreen(defaults: defaults)
        screen.leave("external")
        XCTAssertEqual(defaults.stringArray(forKey: ChatFullScreen.offKey), ["external"])
        XCTAssertEqual(ChatFullScreen(defaults: defaults).raised, [], "nothing raised before it follows the displays")
    }

    /// Full screen, the chat is laid out from the very top: no menu bar's room.
    func testAFullScreenChatStartsAtTheTop() {
        let size = CGSize(width: 1728, height: 1117)
        let windowed = ChatScreen.layout(in: size, top: 33, sidebarShown: true)
        let full = ChatScreen.layout(in: size, top: 0, sidebarShown: true)
        XCTAssertEqual(full.header.minY, 0)
        XCTAssertEqual(full.sidebar?.minY, 0)
        XCTAssertEqual(full.sidebar?.height, size.height)
        XCTAssertEqual(full.pane.height, windowed.pane.height + 33)
    }
}
