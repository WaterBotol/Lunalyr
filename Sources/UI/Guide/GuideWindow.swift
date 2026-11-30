import AppKit
import SwiftUI

/// The guide's window. Optional by design: nothing opens it but the person,
/// from the ? on the menu-bar panel's Settings… row, Help › Lunalyr Guide, Settings
/// › General or the welcome's last step (`LunalyrNavigation.openGuide`).
///
/// While it is up, Lunalyr is a regular app (Dock icon, working menu bar,
/// the Help menu), as with Settings and Karaoke Controls; closing it returns
/// Lunalyr to the menu bar unless another of its windows is still open.
@MainActor
final class GuideWindowController: NSObject, NSWindowDelegate {
    static let shared = GuideWindowController()

    static let title = "Lunalyr Guide"
    static let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    /// Where AppKit keeps the frame between openings.
    static let frameName = "custom.guideWindow"

    /// Everything about the window except its content and frame; the UI
    /// snapshot harness draws the guide in a window configured by this too.
    static func configure(_ window: NSWindow) {
        window.title = title
        window.styleMask = styleMask
        // The pages carry their own titles; the bar stays, see-through.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.contentMinSize = GuideLayout.minimum
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
    }

    private var window: NSWindow?
    private var model: GuideModel?

    var isOpen: Bool { window != nil }

    /// Opens the guide, at `topic` when one is given; an open guide comes
    /// forward and turns to that page.
    func show(_ topic: GuideTopic? = nil, models: LunalyrModels? = nil) {
        guard !AppRuntime.isUnitTesting else { return }
        NSApp.setActivationPolicy(.regular)
        if window == nil { make(models: models ?? .live) }
        if let topic { model?.open(topic) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func make(models: LunalyrModels) {
        let model = GuideModel()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: GuideLayout.window), styleMask: Self.styleMask,
                              backing: .buffered, defer: false)
        Self.configure(window)
        let hosting = NSHostingView(rootView: GuideView(model: model).lunalyrModels(models))
        hosting.sizingOptions = []
        window.contentView = hosting
        window.setContentSize(GuideLayout.window)
        if !window.setFrameUsingName(Self.frameName) { window.center() }
        _ = window.setFrameAutosaveName(Self.frameName)
        window.delegate = self
        self.model = model
        self.window = window
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        closing.saveFrame(usingName: Self.frameName)
        // After the close event, as Settings and Karaoke Controls do.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window === closing, !closing.isVisible else { return }
            closing.contentView = nil
            _ = closing.setFrameAutosaveName("")
            self.window = nil
            self.model = nil
            let others = NSApp.windows.filter { $0 !== closing }.map {
                OpenWindow(visible: $0.isVisible, titled: $0.styleMask.contains(.titled), panel: $0 is NSPanel)
            }
            if Self.returnsToMenuBar(others: others) { NSApp.setActivationPolicy(.accessory) }
        }
    }

    /// Whether closing the guide leaves Lunalyr in the menu bar only: no
    /// other titled window of its own (Settings, the welcome, Karaoke
    /// Controls) is on screen. Panels and the wallpaper don't count.
    static func returnsToMenuBar(others: [OpenWindow]) -> Bool {
        !others.contains { $0.visible && $0.titled && !$0.panel }
    }

    /// What closing the guide needs to know about another window.
    struct OpenWindow {
        let visible: Bool
        let titled: Bool
        let panel: Bool
    }
}
