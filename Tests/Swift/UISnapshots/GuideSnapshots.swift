import SwiftUI
@testable import VersoCustom

/// The guide (Sources/UI/Guide): each page in its window (940 x 660, the
/// see-through title bar), the whole of each page at its own height, and the
/// search and the open FAQ. Always dark, so drawn dark (and dark with
/// Increase Contrast where it matters). See UISnapshotTests.swift for how to
/// add a case.
@MainActor
extension UISnapshotCatalogue {
    static var guide: [UISnapshotCase] {
        let windows = GuideTopic.allCases.map { topic in
            window("guide/window-\(topic.rawValue)", "The guide open at \(topic.title)", topic: topic)
        }
        let pages = GuideTopic.allCases.map { topic in
            UISnapshotCase("guide/page-\(topic.rawValue)", note: "The whole of \(topic.title), at its own height",
                           chrome: .plain, size: .fitting(width: GuideLayout.window.width - GuideLayout.sidebar - 1),
                           looks: [.dark], player: .playing,
                           view: { _ in
                               GuidePageView(page: topic.page, model: GuideModel(topic: topic), scrolls: false)
                                   .background(Onstage.ground)
                                   .environment(\.colorScheme, .dark)
                           })
        }
        let states: [UISnapshotCase] = [
            window("guide/search-karaoke", "Searching for “karaoke”: only the pages that mention it", topic: .karaoke,
                   query: "karaoke"),
            window("guide/search-nothing", "A search no page matches", topic: .welcome, query: "zzzz"),
            window("guide/faq-open", "FAQ with No lyrics appear open", topic: .faq, open: ["No lyrics appear"]),
            window("guide/minimum-layouts", "Layouts at the smallest window", topic: .layouts, size: GuideLayout.minimum),
            window("guide/contrast-permissions", "Permissions with Increase Contrast", topic: .permissions,
                   looks: [.darkContrast]),
            window("guide/shortcuts-on", "Shortcuts on, with ⌃⇧⌘", topic: .shortcuts, prepare: { scene in
                scene.extras.shortcutsEnabled = true
                scene.hotkeys.modifiers = .controlShiftCommand
            }),
        ]
        return windows + pages + states
    }

    private static func window(_ name: String, _ note: String, topic: GuideTopic, query: String = "",
                               open: Set<String> = [], size: CGSize = GuideLayout.window,
                               looks: [UISnapshotRenderer.Look] = [.dark],
                               prepare: @escaping @MainActor (UISnapshotScene) -> Void = { _ in }) -> UISnapshotCase {
        UISnapshotCase(name, note: note,
                       chrome: .window(styleMask: GuideWindowController.styleMask,
                                       configure: { GuideWindowController.configure($0) }),
                       size: .frame(size), looks: looks, player: .playing, prepare: prepare,
                       view: { _ in
                           let model = GuideModel(topic: topic)
                           model.query = query
                           model.openQuestions = open
                           return GuideView(model: model)
                       })
    }
}
