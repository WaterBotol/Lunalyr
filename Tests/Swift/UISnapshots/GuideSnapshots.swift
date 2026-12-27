import SwiftUI
@testable import VersoCustom

/// The guide: each page in its window (880 x 680), and the whole of the
/// longer ones at their own height. See UISnapshotTests.swift for how to add
/// a case.
@MainActor
extension UISnapshotCatalogue {
    static var guide: [UISnapshotCase] {
        let windows = GuideTopic.allCases.enumerated().map { index, topic in
            window(String(format: "guide/%02d-", index + 1) + topic.rawValue, topic.title, topic: topic)
        }
        let whole = [GuideTopic.discord, .noLyrics, .shortcuts, .updates].map { topic in
            UISnapshotCase("guide/whole-\(topic.rawValue)", note: "The whole of \(topic.title), at its own height",
                           chrome: .plain, size: .fitting(width: GuideLayout.window.width - GuideLayout.sidebar), player: .playing,
                           view: { _ in GuidePageView(page: topic.page, scrolls: false).background(Color.studio(.window)) })
        }
        return windows + whole + [
            window("guide/minimum", "The smallest window", topic: .timing, size: GuideLayout.minimum),
            window("guide/contrast", "Increase Contrast", topic: .privacy, looks: [.lightContrast, .darkContrast]),
        ]
    }

    private static func window(_ name: String, _ note: String, topic: GuideTopic, size: CGSize = GuideLayout.window,
                               looks: [UISnapshotRenderer.Look] = [.light, .dark]) -> UISnapshotCase {
        UISnapshotCase(name, note: note,
                       chrome: .window(styleMask: GuideWindowController.styleMask,
                                       configure: { GuideWindowController.configure($0) }),
                       size: .frame(size), looks: looks, player: .playing,
                       view: { _ in GuideView(model: GuideModel(topic: topic)) })
    }
}
