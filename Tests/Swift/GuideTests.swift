import XCTest
@testable import VersoCustom

/// The in-app guide: every page reachable, every picture bundled, every
/// "Settings › …" path it prints real, search, and that it only ever opens
/// because the person asked.
@MainActor
final class GuideTests: XCTestCase {
    func testEveryPageIsInASectionAndTheNextLinksWalkTheWholeBook() {
        XCTAssertEqual(GuideSection.allCases.flatMap(\.topics), GuideTopic.allCases,
                       "the sidebar lists every page once, in book order")
        var topic: GuideTopic? = GuideTopic.allCases.first
        var walked: [GuideTopic] = []
        while let current = topic {
            walked.append(current)
            topic = current.next
        }
        XCTAssertEqual(walked, GuideTopic.allCases)
        for topic in GuideTopic.allCases {
            let page = topic.page
            XCTAssertEqual(page.topic, topic)
            XCTAssertFalse(page.lede.isEmpty, topic.rawValue)
            XCTAssertFalse(page.blocks.isEmpty, topic.rawValue)
        }
    }

    /// The pages the task names are all there.
    func testTheGuideCoversEveryFeature() {
        let text = GuideTopic.allCases.map(\.page.searchText).joined(separator: " ")
        for feature in ["text messages", "karaoke", "romaji", "pinyin", "revised romanisation", "floating", "discord",
                        "listen along", "opening", "music video", "desktop player", "lyric card", "lrclib", "spotify",
                        "shortcuts", "reduce motion", "automation", "microphone", "update", "uninstall", "tccutil"] {
            XCTAssertTrue(text.contains(feature), "the guide mentions \(feature)")
        }
        for layout in LyricComposition.allCases {
            XCTAssertTrue(text.contains(layout.title.lowercased()), layout.title)
        }
        for look in KaraokeLook.allCases {
            XCTAssertTrue(text.contains(look.title.lowercased()), look.title)
        }
    }

    /// Counts come from the app, never from a number typed into the copy.
    func testCountsAreReadFromTheApp() {
        XCTAssertTrue(GuideTopic.layouts.page.lede.hasPrefix("\(LyricComposition.allCases.count) "))
        XCTAssertTrue(GuideTopic.sources.page.lede.hasPrefix("\(LyricSourceID.allCases.count) "))
        let text = GuideTopic.allCases.map(\.page.searchText).joined(separator: " ")
        for typed in ["ten layouts", "eleven layouts", "11 layouts", "five looks"] {
            XCTAssertFalse(text.contains(typed), typed)
        }
    }

    func testEveryPictureIsBundledAndTheGuidesOwnStillsStaySmall() throws {
        var bytes = 0
        for name in GuidePicture.guideStills {
            let url = try XCTUnwrap(GuideStill.url(name), "\(name).jpg is bundled")
            bytes += try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            let image = try XCTUnwrap(GuideStill.image(name), name)
            XCTAssertLessThanOrEqual(image.size.width, 960, name)
        }
        XCTAssertLessThanOrEqual(bytes, 1_000_000, "the guide's stills: \(bytes) bytes")
        for topic in GuideTopic.allCases {
            let page = topic.page
            let pictures = ([page.hero].compactMap { $0 }) + page.blocks.compactMap { block -> GuidePicture? in
                switch block {
                case .picture(let picture, _, _), .beside(let picture, _, _): return picture
                default: return nil
                }
            }
            for picture in pictures {
                switch picture {
                case .still(let name): XCTAssertNotNil(GuideStill.image(name), "\(topic): \(name)")
                case .clip(let clip): XCTAssertNotNil(clip.poster, "\(topic): \(clip)")
                case .layout(let composition): XCTAssertNotNil(OnboardingStill.layout(composition), "\(topic): \(composition)")
                case .appIcon, .discord: break
                }
            }
        }
    }

    /// Every "Settings › …" the guide prints names a real page, then real
    /// sections or settings on it (a value may follow a setting's name).
    func testEverySettingsPathIsReal() {
        var paths: [String] = []
        for topic in GuideTopic.allCases {
            for words in topic.page.blocks.flatMap(\.words) {
                var rest = Substring(words)
                while let range = rest.range(of: "Settings › ") {
                    // Not System Settings: those are macOS's own.
                    let before = rest[rest.startIndex..<range.lowerBound]
                    let after = rest[range.upperBound...]
                    if !before.hasSuffix("System ") { paths.append(String(after).components(separatedBy: "Settings › ")[0]) }
                    rest = after
                }
            }
        }
        XCTAssertGreaterThan(paths.count, 15)
        for path in paths {
            XCTAssertTrue(Self.isReal(path), "Settings › \(path)")
        }
    }

    /// Walks "Look › Text › Lyric size" against the window's places, or
    /// "Advanced › Timing and sources › Sources" against the full pages and
    /// the settings catalogue. The last part may run on into a sentence.
    static func isReal(_ path: String) -> Bool {
        var parts = path.components(separatedBy: " › ")
        guard let place = SettingsPlace.rows.first(where: { parts[0].hasPrefix($0.title) }) else { return false }
        parts.removeFirst()
        switch place {
        case .song: return parts.isEmpty
        case .app: return parts.allSatisfy { part in AppPage.Name.all.contains { part.hasPrefix($0) } }
        case .look:
            guard let first = parts.first else { return true }
            guard let tab = LookTab.allCases.first(where: { first.hasPrefix($0.title) }) else { return false }
            let names: [LookTab: [String]] = [.lyrics: ["Action words", "Shown with the lyrics"] + LyricComposition.allCases.map(\.title), .text: ["Lyric size", "Colour"]]
            return parts.dropFirst().allSatisfy { part in names[tab, default: []].contains { part.hasPrefix($0) } }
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

    func testSearchFindsPagesByAnyWordOnThem() {
        let model = GuideModel()
        XCTAssertEqual(model.matches, GuideTopic.allCases)
        model.query = "romaji"
        XCTAssertTrue(model.matches.contains(.readings))
        model.query = "Cheer Pad"
        XCTAssertTrue(model.matches.contains(.karaokeNight))
        XCTAssertFalse(model.matches.contains(.layouts))
        model.query = "zzzz"
        XCTAssertTrue(model.matches.isEmpty)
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
