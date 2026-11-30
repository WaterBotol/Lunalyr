import AppKit
import SwiftUI

@main
struct VersoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var nowPlaying = NowPlayingMonitor.shared
    /// For the icon, which says when the wallpaper is paused.
    @StateObject private var extras = LunalyrExtras.shared
    /// For the icon, which changes while an update waits.
    @StateObject private var updates = AppUpdates.shared

    init() {
        // One music-video Framing since 27 Nov 2026: a library-only choice
        // is carried over where YouTube's was never set.
        if !AppRuntime.isUnitTesting { LibraryVideoFramingRetirement.run(.standard) }
        // Before any store reads the preferences: an install from before
        // the November 2026 defaults keeps its old ones. Never in the test
        // host, whose preferences are not the user's.
        if !AppRuntime.isUnitTesting {
            DefaultsMigration.run(.standard)
            // Then a cut layout's settings move to the layout it became.
            LayoutCutMigration.run(.standard)
            // "Low power visuals" was retired (27 Nov 2026): its key is
            // removed, and every wallpaper stays as it was chosen.
            LowPowerVisualsRetirement.run(.standard)
        }
    }

    var body: some Scene {
        // The XCTest host is this app: without this, every test run put a
        // second Lunalyr icon in the menu bar beside the real one.
        MenuBarExtra(isInserted: .constant(!AppRuntime.isUnitTesting)) {
            MenuBarView()
                .environmentObject(nowPlaying)
        } label: {
            let paused = extras.wallpaperPaused, update = updates.badge.showsBadge
            let icon = Self.icon(paused: paused, updateAvailable: update)
            // The update icon is in colour: drawn as it is, not as a template.
            Image(nsImage: icon)
                .renderingMode(icon.isTemplate ? .template : .original)
                .accessibilityLabel(MenuBarView.accessibilityLabel(paused: paused, updateAvailable: update))
        }
        .menuBarExtraStyle(.window)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Lunalyr Settings…") { LunalyrNavigation.shared.openSettings() }
                    .keyboardShortcut(",", modifiers: .command)
            }
            // Help › Lunalyr Guide (while a window keeps Lunalyr in the Dock;
            // the menu-bar panel has it always).
            CommandGroup(replacing: .help) {
                Button(GuideWindowController.title) { LunalyrNavigation.shared.openGuide() }
                    .keyboardShortcut("?", modifiers: .command)
            }
            // The Window menu (while a window keeps Lunalyr in the Dock).
            CommandGroup(before: .windowList) {
                Button(KaraokeControlsWindowController.title + "…") { KaraokeControlsWindowController.shared.show() }
                Divider()
            }
        }
    }

    /// The mark from the wordmark's "o", carrying shape in alpha only.
    ///
    /// The asset is named with a `Template` suffix, which is what makes AppKit
    /// treat it as a template image: the system supplies the colour, so one
    /// file reads correctly in light mode, in dark mode, and inverted while
    /// the menu is open. A coloured icon would have to fight all three.
    private static let menuBarIcon: NSImage = {
        let image = NSImage(named: "MenuBarIconTemplate") ?? NSImage()
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        // VoiceOver names the status item by this; the glyph alone says nothing.
        image.accessibilityDescription = "Lunalyr"
        return image
    }()

    /// Plain, paused, update waiting, and both: drawn once each.
    private static let icons: [[NSImage]] = [false, true].map { paused in
        [false, true].map { MenuBarView.badgedIcon(from: menuBarIcon, paused: paused, updateAvailable: $0) }
    }

    private static func icon(paused: Bool, updateAvailable: Bool) -> NSImage {
        icons[paused ? 1 : 0][updateAvailable ? 1 : 0]
    }
}
