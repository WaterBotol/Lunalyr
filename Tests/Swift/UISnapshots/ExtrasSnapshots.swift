import SwiftUI
@testable import VersoCustom

/// The release extras, each drawn in the surface it lives in: Share a Look
/// (the Looks grid in the Wallpaper and Text inspectors, and its code sheet).
/// See UISnapshotTests.swift for how to add a case.
@MainActor
extension UISnapshotCatalogue {
    static var extras: [UISnapshotCase] {
        lookSharing
    }

    // MARK: Share a Look

    private static var lookSharing: [UISnapshotCase] {
        let width = LunalyrDesign.Studio.Layout.inspectorWidth
        return [
            UISnapshotCase("extras/looks-before-import", note: "the Looks at the top of the inspector, Matched chosen",
                           chrome: .plain, size: .fitting(width: width), player: .playing,
                           prepare: { chooseMatched($0) }, view: looksSection),
            UISnapshotCase("extras/looks-after-import", note: "a Look added from a shared file: a tile of its own, nothing applied",
                           chrome: .plain, size: .fitting(width: width), player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               let values = LookValues(wallpaper: .visualizer, layout: .spoken, typeface: .serif,
                                                       entrance: .glide, highlight: .complement)
                               looks(for: scene).importLooks(LookShare(looks: [.init(name: "Late night", values: values)]))
                           }, view: looksSection),
            UISnapshotCase("extras/look-code-sheet", note: "Add Look from Code…, from a Look tile's context menu",
                           chrome: .plain, size: .fitting(width: 360), view: { _ in LookCodeSheet { _ in } }),
        ]
    }

    private static func looksSection(_ scene: UISnapshotScene) -> some View {
        LooksSection(store: looks(for: scene))
            .padding(20)
            .frame(width: LunalyrDesign.Studio.Layout.inspectorWidth)
    }
}
