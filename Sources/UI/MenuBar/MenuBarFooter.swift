import AppKit
import SwiftUI

/// The foot of the menu-bar panel, one line: Settings, Guide and More, and
/// Quit at the far end. More has what is set once and left: the player
/// Lunalyr follows, the Discord status and Check for Updates…. ⌘?, ⌘, and ⌘Q
/// work while the panel is open.
struct MenuBarFooter: View {
    @Model(\.updates) private var updates
    @Model(\.players) private var players
    @Model(\.extras) private var extras
    @Environment(\.lunalyrModels) private var models
    @State private var anchor = MenuPanelMenuAnchor.Handle()

    static let discordTitle = "Show Song on Discord"
    static let updatesTitle = "Check for Updates…"

    var body: some View {
        HStack(spacing: 2) {
            Button { models.resolved.navigation.openSettings() } label: { Label("Settings", systemImage: "gearshape") }
                .keyboardShortcut(",", modifiers: .command)
                .help("\(LunalyrExtras.Titles.settings) (⌘,)")
            Button { models.resolved.navigation.openGuide() } label: { Label("Guide", systemImage: "questionmark.circle") }
                .keyboardShortcut("?", modifiers: .command)
                .help("How to do things, and what to do if something’s wrong (⌘?)")
            Button { anchor.popUp(items) } label: { Label("More", systemImage: "ellipsis.circle") }
                .background(MenuPanelMenuAnchor(handle: anchor))
                .help(WallpaperOnly.shared.isOn ? "Updates" : "The player to follow, Discord and updates")
                .accessibilityHint("Opens a menu of choices")
            Spacer(minLength: 0)
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
                .help("Quit Lunalyr (⌘Q)")
                .accessibilityLabel("Quit Lunalyr")
        }
        .buttonStyle(MenuPanelFootButtonStyle())
        .padding(.horizontal, MenuPanel.inset - 7)
        .padding(.vertical, 1)
    }

    private var items: [MenuPanelMenuItem] {
        // Wallpaper only has no player and no song to show.
        if WallpaperOnly.shared.isOn {
            return Array(Self.items(players: [], discord: false, toggleDiscord: {}, canUpdate: !updates.buttonDisabled, update: { updates.check() }).suffix(1))
        }
        let choices = PlayerOptions.Choice.offered(installed: Set(models.resolved.installedPlayers), current: players.choice,
                                                   webPlayers: players.followsWebPlayers, localPlayers: players.followsLocalPlayers)
        return Self.items(players: choices.map { choice in ("\(choice)", choice.title, players.choice == choice, { players.choice = choice }) },
                          discord: extras.showsDiscordPresence, toggleDiscord: { extras.showsDiscordPresence.toggle() },
                          canUpdate: !updates.buttonDisabled, update: { updates.check() })
    }

    static func items(players: [(id: String, title: String, checked: Bool, choose: () -> Void)], discord: Bool,
                      toggleDiscord: @escaping () -> Void, canUpdate: Bool, update: @escaping () -> Void) -> [MenuPanelMenuItem] {
        [.header("Player to Follow", id: "player")]
            + players.map { MenuPanelMenuItem(id: "player.\($0.id)", title: $0.title, checked: $0.checked, action: $0.choose) }
            + [.separator("discord"), MenuPanelMenuItem(id: "discord", title: discordTitle, checked: discord,
                                                         help: "Shows the song playing as your Discord status", action: toggleDiscord),
               .separator("updates"), MenuPanelMenuItem(id: "updates", title: updatesTitle, enabled: canUpdate,
                                                         help: canUpdate ? nil : "Available once the update service has started", action: update)]
    }
}

/// A small word with its symbol, lit under the pointer.
private struct MenuPanelFootButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { FootBody(configuration: configuration) }

    private struct FootBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .labelStyle(FootLabelStyle())
                .font(.system(size: 12))
                .foregroundStyle(hovering ? Color.studio(.ink) : Color.menuPanel(.secondary))
                .padding(.horizontal, 7)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.menuPanel(.highlight).opacity(hovering ? (configuration.isPressed ? 1.6 : 1) : 0)))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .onDisappear { hovering = false }
        }
    }

    private struct FootLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) { configuration.icon.font(.system(size: 12, weight: .medium)); configuration.title }
        }
    }
}
