import SwiftUI
@testable import VersoCustom

/// The release extras, each drawn in the surface it lives in: Share a Look
/// (the Looks grid in the Wallpaper and Text inspectors, and its code sheet).
/// See UISnapshotTests.swift for how to add a case.
@MainActor
extension UISnapshotCatalogue {
    static var extras: [UISnapshotCase] {
        lookSharing + whatsNew + lyricSheet + lyricChoices + karaoke
    }

    // MARK: Karaoke follows AirPlay

    private static var karaoke: [UISnapshotCase] {
        [
            UISnapshotCase("extras/karaoke-guide", note: "the how-to shown when Karaoke is turned on",
                           chrome: .window(styleMask: [.titled, .closable, .fullSizeContentView],
                                           configure: { KaraokeGuideWindowController.configure($0) }),
                           size: .fitting(width: KaraokeGuideView.width),
                           view: { _ in KaraokeGuideView() }),
            UISnapshotCase("extras/karaoke-panel", note: "Karaoke on: Player is AirPlay, an iPhone AirPlaying, How to Sing Along…",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .paused,
                           prepare: { scene in
                               scene.extras.karaoke = true
                               scene.players.choice = .airPlay
                               scene.harness.scheduler.drain()
                               scene.harness.monitor.receiveSystem(SystemNowPlaying(
                                   title: "Encore", artist: "YOASOBI", album: "THE BOOK", duration: 271.44, elapsed: 63,
                                   timestamp: Date().timeIntervalSince1970, rate: 1, playing: true,
                                   client: SystemNowPlaying.airPlayReceiver, parent: nil, name: "Music",
                                   identifier: "776", artworkKey: nil), artwork: nil)
                               scene.lyricNow = menuBarSinging
                           }, view: menuBarPanel),
            UISnapshotCase("extras/karaoke-settings", note: "General › On screen with Karaoke on: the caption and How to Sing Along…",
                           chrome: .settingsWindow, size: .settingsPage, player: .paused,
                           prepare: { scene in
                               scene.extras.karaoke = true
                               scene.players.choice = .airPlay
                               scene.showSettingsPage("general", preview: false)
                           }, view: settingsWindow),
        ]
    }

    // MARK: Wrong lyrics?

    static let choicesSample = LyricChoices(choices: [
        .init(id: "lrclib", title: "LRCLIB · Word by word", detail: "Golden Hour Static · Lunar Tides · 3:34", isCurrent: true),
        .init(id: "netease", title: "NetEase · Line by line", detail: "Golden Hour Static · Lunar Tides · 3:35", isCurrent: false),
    ])

    private static var lyricChoices: [UISnapshotCase] {
        [
            UISnapshotCase("extras/menu-bar-lyric-source", note: "the panel's Lyrics section: where the lyrics came from, one other found",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                           },
                           view: { scene in
                               menuBarPanel(scene)
                                   .environment(\.lunalyrLyricChoices, { _ in choicesSample })
                           }),
            UISnapshotCase("extras/menu-bar-wrong-lyrics", note: "the lyric sheet's header: where the lyrics came from, and Wrong lyrics?",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                           },
                           view: { scene in
                               menuBarPanel(scene)
                                   .environment(\.lunalyrLyricSheet, { _ in sheetSample })
                                   .environment(\.lunalyrLyricChoices, { _ in choicesSample })
                                   .environment(\.lunalyrLyricSheetOpen, true)
                           }),
        ]
    }

    // MARK: Lyric sheet

    /// A song's lines, the fifth being sung.
    static let sheetSample: LyricSheet = {
        let texts = ["Static on the radio, gold across the bay", "We were never meant to stay",
                     "Headlights on the water", "Counting every mile", "Static on the radio, gold across the bay",
                     "Hold the line a little while", "Paper moons and porchlight", "Everything we said",
                     "Turn it up, the night is young", "Static on the radio", "Gold across the bay",
                     "We were never meant to stay"]
        var lines: [LyricSheet.Line] = []
        for (index, text) in texts.enumerated() {
            var start: Double = Double(index)
            start *= 6.5
            start += 12
            lines.append(LyricSheet.Line(index: index, text: text, start: start))
        }
        return LyricSheet(lines: lines, current: 4, source: "LRCLIB · Word by word")
    }()

    private static var lyricSheet: [UISnapshotCase] {
        [
            UISnapshotCase("extras/menu-bar-lyric-sheet-closed", note: "a song with lyrics: the sheet's button at the end of the progress row",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                           },
                           view: { scene in
                               menuBarPanel(scene).environment(\.lunalyrLyricSheet, { _ in sheetSample })
                           }),
            UISnapshotCase("extras/menu-bar-lyric-sheet-open", note: "the sheet open: every line, the one being sung marked",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                           },
                           view: { scene in
                               menuBarPanel(scene)
                                   .environment(\.lunalyrLyricSheet, { _ in sheetSample })
                                   .environment(\.lunalyrLyricSheetOpen, true)
                           }),
            UISnapshotCase("extras/menu-bar-lyric-sheet-hidden-lyrics", note: "lyrics hidden: no sheet and no button, even asked open",
                           chrome: .menuBarPanel, size: .menuBarPanel, player: .playing,
                           prepare: { scene in
                               chooseMatched(scene)
                               scene.lyricNow = menuBarSinging
                               scene.extras.lyricsHidden = true
                           },
                           view: { scene in
                               menuBarPanel(scene)
                                   .environment(\.lunalyrLyricSheet, { _ in sheetSample })
                                   .environment(\.lunalyrLyricSheetOpen, true)
                           }),
        ]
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
