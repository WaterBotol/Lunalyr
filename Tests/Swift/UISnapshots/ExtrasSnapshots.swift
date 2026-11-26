import SwiftUI
@testable import VersoCustom

/// The release extras, each drawn in the surface it lives in: Share a Look
/// (the Looks grid in the Wallpaper and Text inspectors, and its code sheet).
/// See UISnapshotTests.swift for how to add a case.
@MainActor
extension UISnapshotCatalogue {
    static var extras: [UISnapshotCase] {
        lookSharing + whatsNew
    }

    // MARK: What's new

    /// A What's new state over the scene's suite, for the release the notes are for.
    static func whatsNewState(_ scene: UISnapshotScene, showing: Bool) -> WhatsNewState {
        let state = WhatsNewState(defaults: scene.defaults, notes: .current, running: { WhatsNewNotes.current.version })
        if showing { state.showForPreview() }
        whatsNewStates.append(state)
        return state
    }

    private static var whatsNewStates: [WhatsNewState] = []

    private static var whatsNew: [UISnapshotCase] {
        [
            UISnapshotCase("extras/menu-bar-whats-new", note: "the first launch after the update: the card at the top of the panel",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                           },
                           view: { scene in menuBarPanel(scene).environment(\.lunalyrWhatsNew, whatsNewState(scene, showing: true)) }),
            UISnapshotCase("extras/menu-bar-whats-new-and-update", note: "an update waiting as well: only the update row shows",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                               scene.updates.receive(.found(version: "2.3.1", userInitiated: false, sparkleShowsIt: false))
                           },
                           view: { scene in menuBarPanel(scene).environment(\.lunalyrWhatsNew, whatsNewState(scene, showing: true)) }),
            UISnapshotCase("extras/about-whats-new", note: "About Lunalyr: the What's New link under the version",
                           chrome: .plain, size: .frame(CGSize(width: 520, height: 600)),
                           view: { scene in AboutSheet().environment(\.lunalyrWhatsNew, whatsNewState(scene, showing: false)) }),
            UISnapshotCase("extras/about-whats-new-popover", note: "the link's popover",
                           chrome: .plain, size: .fitting(width: 320),
                           view: { _ in WhatsNewPopover(notes: .current) }),
        ]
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
