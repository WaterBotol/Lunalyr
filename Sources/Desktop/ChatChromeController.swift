import AppKit
import Combine
import SwiftUI

/// A panel over the chat screen's sidebar or header: takes clicks without
/// activating Lunalyr, and the keyboard only when the search box needs it
/// (`becomesKeyOnlyIfNeeded`), so a click on a song or a button leaves the
/// app in front with its keyboard.
private final class ChatChromePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc, when the search box isn't taking it: out of full screen.
    override func cancelOperation(_ sender: Any?) {
        guard !(firstResponder is NSText), let display = screen?.versoDisplayID else { return }
        Task { @MainActor in
            let key = FloatingFrame.cachedKey(display)
            if ChatFullScreen.shared.raised.contains(key) { ChatFullScreen.shared.leave(key) }
        }
    }
}

/// The first click on a song or a button acts, rather than only bringing
/// the panel forward.
private final class ChatChromeHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Makes the chat screen's sidebar and header clickable and its search
/// typeable, as the desktop player's panel makes the player (owner, 30
/// Nov). On each display showing the chat screen (`ChatScreenState`), one
/// panel covers the sidebar and one the header, where `ChatScreen.layout`
/// puts them on the wallpaper, just above the desktop icons (as the
/// player's panel sits) and taking clicks over their whole area: they are
/// solid, always shown, so no hit mask or hover is needed. App windows stay
/// above them. The wallpaper draws the same parts beneath.
@MainActor
final class ChatChromeController {
    static let shared = ChatChromeController()
    static let windowTitle = "Lunalyr chat screen"

    private struct Panels {
        var sidebar: NSPanel?
        var header: NSPanel
    }

    private var panels: [CGDirectDisplayID: Panels] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private var started = false
    private var sidebarShown = UserDefaults.standard.object(forKey: ChatScreen.sidebarKey) as? Bool ?? true

    var windowIDs: Set<CGWindowID> {
        Set(panels.values.flatMap { [$0.sidebar, $0.header].compactMap { $0?.windowServerID } })
    }

    func start() {
        guard !started else { return }
        started = true
        ChatScreenState.shared.$displays.removeDuplicates().dropFirst()
            .sink { _ in Task { @MainActor in ChatChromeController.shared.rebuild() } }
            .store(in: &cancellables)
        // Full screen moves the panels up into the menu bar's room, above the raised wallpaper.
        ChatFullScreen.shared.$raised.removeDuplicates().dropFirst()
            .sink { _ in Task { @MainActor in ChatChromeController.shared.rebuild() } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { _ in Task { @MainActor in ChatChromeController.shared.rebuild() } }
            .store(in: &cancellables)
        // The sidebar's hide button (any display's) moves the header.
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { _ in
                MainActor.assumeIsolated {
                    let shown = UserDefaults.standard.object(forKey: ChatScreen.sidebarKey) as? Bool ?? true
                    guard shown != ChatChromeController.shared.sidebarShown else { return }
                    ChatChromeController.shared.sidebarShown = shown
                    ChatChromeController.shared.rebuild()
                }
            }
            .store(in: &cancellables)
        rebuild()
    }

    /// Where a part of the layout sits on `screen`, in AppKit's coordinates.
    nonisolated static func frame(of rect: CGRect, on screen: CGRect) -> CGRect {
        CGRect(x: screen.minX + rect.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The menu bar's height on a screen: the wallpaper keeps the same room.
    nonisolated static func menuBarHeight(frame: CGRect, visibleFrame: CGRect) -> CGFloat {
        max(0, frame.maxY - visibleFrame.maxY)
    }

    func rebuild() {
        for set in panels.values {
            for panel in [set.sidebar, set.header].compactMap({ $0 }) {
                panel.orderOut(nil)
                panel.contentView = nil
                panel.close()
            }
        }
        panels.removeAll()
        let showing = ChatScreenState.shared.displays
        guard !showing.isEmpty else { return }
        for screen in NSScreen.screens {
            guard let displayID = screen.versoDisplayID, showing.contains(FloatingFrame.cachedKey(displayID)) else { continue }
            let key = FloatingFrame.cachedKey(displayID)
            let full = ChatFullScreen.shared.raised.contains(key)
            let top = full ? 0 : Self.menuBarHeight(frame: screen.frame, visibleFrame: screen.visibleFrame)
            let layout = ChatScreen.layout(in: screen.frame.size, top: top, sidebarShown: sidebarShown)
            let sidebar = layout.sidebar.map { rect in
                Self.panel(Self.frame(of: rect, on: screen.frame), screen: screen, fullScreen: full,
                           content: ChatSidebar(search: .shared, player: .shared, compact: layout.compact,
                                                hide: { UserDefaults.standard.set(false, forKey: ChatScreen.sidebarKey) }))
            }
            let header = Self.panel(Self.frame(of: layout.header, on: screen.frame), screen: screen, fullScreen: full,
                                    content: ChatHeader(sidebarHidden: layout.sidebar == nil,
                                                        showSidebar: { UserDefaults.standard.set(true, forKey: ChatScreen.sidebarKey) },
                                                        display: key))
            panels[displayID] = Panels(sidebar: sidebar, header: header)
        }
    }

    /// Over a full-screen chat screen: just above its raised wallpaper.
    static let fullScreenLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

    private static func panel(_ frame: CGRect, screen: NSScreen, fullScreen: Bool, content: some View) -> NSPanel {
        let panel = ChatChromePanel(contentRect: NSRect(origin: .zero, size: frame.size),
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false, screen: screen)
        panel.setFrame(frame, display: false)
        // Where the desktop player's panel sits: over the desktop icons,
        // under every app window; full screen, over the raised wallpaper.
        panel.level = fullScreen ? fullScreenLevel : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.title = windowTitle
        panel.isExcludedFromWindowsMenu = true
        panel.appearance = NSAppearance(named: .darkAqua)
        let hosting = ChatChromeHostingView(rootView: AnyView(content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.colorScheme, .dark)
            .environmentObject(NowPlayingMonitor.shared)))
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.orderFrontRegardless()
        return panel
    }

    /// Gives the keyboard back to the app in front once the search is done
    /// with (Esc, a song picked, the box losing focus), as the desktop
    /// player does: out and straight back in, never during a click.
    func releaseKeyboard(attempt: Int = 0) {
        let keyed = panels.values.flatMap { [$0.sidebar, $0.header].compactMap { $0 } }.filter(\.isKeyWindow)
        guard !keyed.isEmpty else { return }
        guard NSEvent.pressedMouseButtons == 0 else {
            if attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    MainActor.assumeIsolated { ChatChromeController.shared.releaseKeyboard(attempt: attempt + 1) }
                }
            }
            return
        }
        for panel in keyed {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }
}
