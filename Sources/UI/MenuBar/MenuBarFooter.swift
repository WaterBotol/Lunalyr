import AppKit
import SwiftUI

/// The foot of the menu-bar panel, like the end of a menu: Settings… ⌘,
/// (with the guide's ? button), Check for Updates… and Quit Lunalyr ⌘Q as
/// rows that highlight under the pointer, their keys at the trailing edge.
/// ⌘?, ⌘, and ⌘Q work while the panel is open.
struct MenuBarFooter: View {
    @Model(\.updates) private var updates
    @Environment(\.lunalyrModels) private var models

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuPanelRow(LunalyrExtras.Titles.settings, value: "⌘,") { models.resolved.navigation.openSettings() }
                .keyboardShortcut(",", modifiers: .command)
                // The guide, as macOS's own help button, on Settings' row:
                // the panel's height budget has no room for a row of its own.
                .overlay(alignment: .trailing) {
                    MenuBarGuideButton { models.resolved.navigation.openGuide() }
                        .padding(.trailing, MenuPanel.inset + 22)
                }
            MenuPanelRow("Check for Updates…") { updates.check() }
                .disabled(updates.buttonDisabled)
                .help(updates.buttonDisabled ? "Available once the update service has started" : "")
            MenuPanelRow("Quit Lunalyr", value: "⌘Q") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
    }
}

/// Lunalyr Guide as a round ? button, as macOS draws help buttons. ⌘?.
struct MenuBarGuideButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(hovering ? Color.studio(.ink) : Color.menuPanel(.secondary))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("?", modifiers: .command)
        .onHover { hovering = $0 }
        .help("\(GuideWindowController.title)  ⌘?")
        .accessibilityLabel(GuideWindowController.title)
        .accessibilityHint("Every feature, explained")
    }
}
