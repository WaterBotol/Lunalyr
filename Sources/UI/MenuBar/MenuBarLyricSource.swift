import SwiftUI

// MARK: - "Lyrics" in the menu-bar panel
//
// In the Look switcher's place (owner, 29 Nov: "remove the looks stuff and
// replace it for lyric sourcing stuff"): where the playing song's lyrics
// came from, the other lyrics the lookup found to pick from (saved for this
// recording, as "Wrong lyrics?" does), and a fresh search of every source.
// Looks stay in Settings. Only while a song is playing.

struct MenuBarLyricSource: View {
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lunalyrLyricChoices) private var injected
    @Model(\.lyrics) private var lyrics

    var body: some View {
        let models = models.resolved
        let choices = (injected ?? LyricChoices.live)(models)
        VStack(alignment: .leading, spacing: 0) {
            MenuPanelLabel("Lyrics") {
                if let status = Self.status(choices) {
                    Text(status)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.menuPanel(.secondary))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, MenuPanel.inset)
            .padding(.top, 4)
            .padding(.bottom, 3)
            MenuPanelSubmenuRow("Source", value: Self.source(choices)) {
                Self.items(choices, use: { LyricChoices.use($0, models: models) },
                           automatic: { LyricChoices.returnToAutomatic(models: models) },
                           settings: { models.navigation.openSettings(.timing) })
            }
            .help(choices.otherCount > 0 ? "Pick other lyrics found for this song" : "Search again, or find lyrics in Settings")
            MenuPanelRow("Search every source again") { LyricChoices.searchAgain(models: models) }
                .disabled(choices.searching)
        }
        // A song heard before shows its saved lyrics and asks no source:
        // they are asked now, as the panel opens, so there is a list.
        .task(id: lyrics.provenance?.source) { if injected == nil { lyrics.findOthers() } }
    }

    /// The row's value: the lyrics showing ("LRCLIB · Word by word").
    static func source(_ choices: LyricChoices) -> String {
        if let current = choices.choices.first(where: \.isCurrent)?.title ?? choices.showing { return current }
        return choices.searching ? "Searching…" : "None found"
    }

    /// Beside "Lyrics": the lookup's state, or how many others were found.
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
    /// with why they weren't used, then the ways out.
    static func items(_ choices: LyricChoices, use: @escaping (String) -> Void, automatic: @escaping () -> Void,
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
        items.append(MenuPanelMenuItem(id: "lyrics.settings", title: "Find Lyrics in Settings…", action: settings))
        return items
    }
}
