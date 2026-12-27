import XCTest
@testable import VersoCustom

/// The in-app guide: a short list of plain pages, every "Settings › …" path
/// it prints real, and that it only ever opens because the person asked.
@MainActor
final class GuideTests: XCTestCase {
    private func words(_ topic: GuideTopic) -> [String] { topic.page.blocks.flatMap(\.words) }

    func testEveryPageIsInAGroupAndTheArrowsWalkTheList() {
        XCTAssertEqual(GuideSection.allCases.flatMap(\.topics), GuideTopic.allCases,
                       "the sidebar lists every page once, in order")
        XCTAssertLessThanOrEqual(GuideTopic.allCases.count, 18, "a short list")
        let model = GuideModel()
        XCTAssertEqual(model.topic, GuideTopic.allCases.first)
        model.move(by: -1)
        XCTAssertEqual(model.topic, GuideTopic.allCases.first)
        var walked = [model.topic]
        for _ in 1..<GuideTopic.allCases.count { model.move(by: 1); walked.append(model.topic) }
        XCTAssertEqual(walked, GuideTopic.allCases)
        model.move(by: 1)
        XCTAssertEqual(model.topic, GuideTopic.allCases.last)
    }

    /// Short and plain: a few sentences, no dashes that read as written by a
    /// machine, titles that fit the sidebar.
    func testThePagesAreShortAndPlain() {
        var clips: [AppClip] = []
        for topic in GuideTopic.allCases {
            let page = topic.page
            XCTAssertEqual(page.topic, topic)
            XCTAssertFalse(page.blocks.isEmpty, topic.rawValue)
            XCTAssertLessThanOrEqual(topic.title.count, 32, topic.title)
            XCTAssertFalse(topic.title.hasSuffix("."), topic.title)
            for block in page.blocks {
                guard case .text(let text) = block else { continue }
                XCTAssertLessThanOrEqual(text.count, 240, text)
            }
            for text in words(topic) { XCTAssertFalse(text.contains("—"), text) }
            if let clip = page.clip { clips.append(clip) }
        }
        XCTAssertEqual(Set(clips).count, clips.count, "a clip is on one page only")
        XCTAssertEqual(Set(clips + [.welcome, .menuBar]), Set(AppClip.allCases), "every clip is used")
    }

    /// What people can't find out from Settings is still here.
    func testTheGuideKeepsWhatSettingsDoesNotSay() {
        let text = GuideTopic.allCases.flatMap { [$0.title] + words($0) }.joined(separator: " ").lowercased()
        for fact in ["automation", "tccutil reset appleevents local.verso.custom", "system audio", "microphone",
                     "allow javascript from apple events", "notch", "applications folder", "airplay", "vlc",
                     "youtube", "lrc", "discord app", "relay", "cloudflare", "macos 15", "github", "defaults delete local.verso.custom"] {
            XCTAssertTrue(text.contains(fact), "the guide mentions \(fact)")
        }
        for action in GlobalHotkeys.Action.allCases { XCTAssertTrue(text.contains(action.title.lowercased()), action.title) }
    }

    /// The names it gives things are the app's own.
    func testTheGuideNamesThingsAsTheAppDoes() {
        let text = GuideTopic.allCases.flatMap(words).joined(separator: "\n")
        for name in [LyricPlace.windows.name, LyricPlace.both.name, AppPage.Name.player, AppPage.Name.shortcuts,
                     BackgroundChoice.mode(.musicVideo).title, MenuBarLyricCardRow.title, KaraokeControlsWindowController.title,
                     LookTab.ready.title, LookTab.lyrics.title, LookTab.background.title, LookTab.text.title] {
            XCTAssertTrue(text.contains(name.replacingOccurrences(of: "…", with: "")), name)
        }
        XCTAssertEqual(GuideBlock.steps(for: [.safari, .chrome, .arc]).count, 2)
        XCTAssertEqual(GuideBlock.steps(for: [.chrome, .arc]), ["In Chrome and Arc, choose View › Developer › Allow JavaScript from Apple Events."])
    }

    /// Every "Settings › …" the guide prints names a real page, then real
    /// sections or settings on it (a value may follow a setting's name).
    func testEverySettingsPathIsReal() {
        var paths: [String] = []
        for text in GuideTopic.allCases.flatMap(words) {
            var rest = Substring(text)
            while let range = rest.range(of: "Settings › ") {
                // Not System Settings: those are macOS's own.
                let before = rest[rest.startIndex..<range.lowerBound]
                let after = rest[range.upperBound...]
                // A path ends with its sentence.
                if !before.hasSuffix("System ") { paths.append(String(after).components(separatedBy: "Settings › ")[0].components(separatedBy: ". ")[0]) }
                rest = after
            }
        }
        XCTAssertGreaterThan(paths.count, 15)
        for path in paths where !path.hasPrefix("Advanced and turn on “Show features") && !path.hasPrefix("Developer turn on") {
            XCTAssertTrue(Self.isReal(path), "Settings › \(path)")
        }
    }

    /// Walks "Look › Background" against the window's places, or "Advanced ›
    /// Timing and sources › Sources" against the full pages and the settings
    /// catalogue. The last part may run on into a sentence.
    static func isReal(_ path: String) -> Bool {
        var parts = path.components(separatedBy: " › ")
        guard let place = SettingsPlace.rows.first(where: { parts[0].hasPrefix($0.title) }) else { return false }
        parts.removeFirst()
        switch place {
        case .song: return parts.isEmpty
        case .app: return parts.allSatisfy { part in AppPage.Name.all.contains { part.hasPrefix($0) } }
        case .look:
            guard let first = parts.first else { return true }
            return parts.count == 1 && LookTab.allCases.contains { first.hasPrefix($0.title) }
        case .advanced, .page: break
        }
        guard let first = parts.first, let page = AdvancedPage.pages.first(where: { first.hasPrefix($0.title) })?.page else { return parts.isEmpty }
        parts.removeFirst()
        let entries = SettingsCatalogue.all.filter { $0.page == page }
        let names = Set(entries.map(\.section) + entries.map(\.label))
        for part in parts {
            if names.contains(part) { continue }
            // The sentence goes on after the last name.
            if names.contains(where: { part.hasPrefix($0) }) { return true }
            return false
        }
        return true
    }

    func testOpeningTheGuideGoesThroughNavigationAndNeverInTheTestHost() {
        var asked: [GuideTopic?] = []
        let navigation = LunalyrNavigation(presentSettings: {}, presentOnboarding: {}, openURL: { _ in },
                                           presentGuide: { asked.append($0) })
        navigation.openGuide()
        navigation.openGuide(.karaoke)
        XCTAssertEqual(asked, [nil, .karaoke])
        // The real window never opens in the test host.
        GuideWindowController.shared.show()
        XCTAssertFalse(GuideWindowController.shared.isOpen)
    }

    /// Closing the guide returns Lunalyr to the menu bar only when no other
    /// titled window of its own is up.
    func testClosingTheGuideKeepsTheDockWhileAnotherWindowIsUp() {
        typealias Window = GuideWindowController.OpenWindow
        XCTAssertTrue(GuideWindowController.returnsToMenuBar(others: []))
        XCTAssertTrue(GuideWindowController.returnsToMenuBar(others: [
            Window(visible: false, titled: true, panel: false),   // Settings, closed
            Window(visible: true, titled: false, panel: false),   // the wallpaper
            Window(visible: true, titled: true, panel: true),     // the menu-bar panel
        ]))
        XCTAssertFalse(GuideWindowController.returnsToMenuBar(others: [
            Window(visible: true, titled: true, panel: false),    // Settings, open
        ]))
    }

    func testSettingsCanFindTheGuide() {
        XCTAssertTrue(SettingsCatalogue.all.contains { $0.page == .general && $0.label == "Lunalyr Guide…" })
    }
}
