import SwiftUI

// MARK: - "Lyrics" in the menu-bar panel
//
// Where the playing song's lyrics came from, as one row: its menu has the
// other lyrics the lookup found to pick from (saved for this recording, as
// "Wrong lyrics?" does), a fresh search of every source, and Tap to sync.
// Looks stay in Settings. Only while a song is playing.

struct MenuBarLyricSource: View {
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lunalyrLyricChoices) private var injected
    @Model(\.lyrics) private var lyrics
    @ObservedObject private var tapSync = LyricTapSyncController.shared

    var body: some View {
        let models = models.resolved
        let choices = (injected ?? LyricChoices.live)(models)
        MenuPanelSubmenuRow("Lyrics", value: Self.source(choices)) {
            Self.items(choices, use: { LyricChoices.use($0, models: models) },
                       automatic: { LyricChoices.returnToAutomatic(models: models) },
                       again: { LyricChoices.searchAgain(models: models) },
                       tapSync: (tapSync.actionTitle, { tapSync.toggle() }),
                       undo: tapSync.canUndo ? { tapSync.undo() } : nil,
                       settings: { models.navigation.openSettings(.timing) })
        }
        .help(Self.status(choices).map { "\($0). Pick other lyrics, search again or tap to sync" } ?? "Search again, tap to sync, or find lyrics in Settings")
        // A song heard before shows its saved lyrics and asks no source:
        // they are asked now, as the panel opens, so there is a list.
        .task(id: lyrics.provenance?.source) { if injected == nil { lyrics.findOthers() } }
    }

    /// The row's value: the lyrics showing ("LRCLIB · Word by word").
    static func source(_ choices: LyricChoices) -> String {
        if let current = choices.choices.first(where: \.isCurrent)?.title ?? choices.showing { return current }
        return choices.searching ? "Searching…" : "None found"
    }

    /// The lookup's state, or how many others were found.
    static func status(_ choices: LyricChoices) -> String? {
        if choices.searching { return "Searching…" }
        if choices.pinned { return "Chosen for this song" }
        switch choices.otherCount {
        case 0: return nil
        case 1: return "1 other found"
        case let n: return "\(n) others found"
        }
    }

    /// The menu: every lyrics found (the showing one checked), close matches
    /// with why they weren't used, then what else can be done about them.
    static func items(_ choices: LyricChoices, use: @escaping (String) -> Void, automatic: @escaping () -> Void,
                      again: @escaping () -> Void, tapSync: (title: String, action: () -> Void), undo: (() -> Void)? = nil,
                      settings: @escaping () -> Void) -> [MenuPanelMenuItem] {
        var items = choices.choices.map { choice in
            MenuPanelMenuItem(id: "lyrics.\(choice.id)", title: choice.title, checked: choice.isCurrent,
                              enabled: !choice.isCurrent, help: choice.detail) { use(choice.id) }
        }
        if !choices.closeMatches.isEmpty {
            items.append(.separator("close"))
            items += choices.closeMatches.map { choice in
                MenuPanelMenuItem(id: "lyrics.close.\(choice.id)",
                                  title: choice.reason.map { "\(choice.title) — \($0)" } ?? choice.title,
                                  help: choice.detail) { use(choice.id) }
            }
        }
        if choices.choices.isEmpty && choices.closeMatches.isEmpty {
            items.append(MenuPanelMenuItem(id: "lyrics.none", title: choices.searching ? "Still looking…" : "No other lyrics found yet",
                                           enabled: false) {})
        }
        items.append(.separator("actions"))
        if choices.pinned {
            items.append(MenuPanelMenuItem(id: "lyrics.automatic", title: "Return to Automatic", action: automatic))
        }
        items.append(MenuPanelMenuItem(id: "lyrics.again", title: "Search Every Source Again", enabled: !choices.searching, action: again))
        items.append(MenuPanelMenuItem(id: "lyrics.tap", title: tapSync.title,
                                       help: "Press any key each time a lyric line starts; Lunalyr sets this song’s timing from the taps",
                                       action: tapSync.action))
        if let undo {
            items.append(MenuPanelMenuItem(id: "lyrics.undoTap", title: "Undo Tap to Sync", help: "Back to the timing from before the last tap to sync",
                                           action: undo))
        }
        items.append(MenuPanelMenuItem(id: "lyrics.settings", title: "Find Lyrics in Settings…", action: settings))
        return items
    }
}
