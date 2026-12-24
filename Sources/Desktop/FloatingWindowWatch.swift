import AppKit

/// Which of the displays set to Both have no app window open, so their
/// floating lyrics can leave the desktop's to be read. The window list (which
/// needs no permission) is read off the main thread: after the events that
/// change it, and once a second for those nothing announces (a window closed
/// from the keyboard). Nothing runs while no display asks (`watch`).
@MainActor
final class FloatingWindowWatch {
    /// The watched displays with no app window over the wallpaper.
    private(set) var bare: Set<CGDirectDisplayID> = []
    /// Called when `bare` changes.
    var changed: () -> Void = {}

    static let interval: TimeInterval = 1
    /// A display must stay bare this long before it counts, so the lyrics do
    /// not blink as one window closes and the next opens. A window opening
    /// counts at once.
    nonisolated static let settle: TimeInterval = 0.6

    private var watched: Set<CGDirectDisplayID> = []
    private var bareSince: [CGDirectDisplayID: TimeInterval] = [:]
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var releaseMonitor: Any?
    private var generation = 0
    private let queue = DispatchQueue(label: "local.verso.custom.floating-windows", qos: .utility)

    /// Follows `displays` alone; none stops everything.
    func watch(_ displays: Set<CGDirectDisplayID>) {
        guard displays != watched else { return }
        watched = displays
        bareSince = bareSince.filter { displays.contains($0.key) }
        // (Not announced: the caller is reading `bare` as it asks.)
        bare.formIntersection(displays)
        if displays.isEmpty { stop() } else { start(); look() }
    }

    private func start() {
        guard timer == nil else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lookSoon() }
            })
        }
        releaseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookSoon() }
        }
        let made = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        made.tolerance = Self.interval / 4
        RunLoop.main.add(made, forMode: .common)
        timer = made
    }

    private func stop() {
        generation += 1
        timer?.invalidate(); timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        if let releaseMonitor { NSEvent.removeMonitor(releaseMonitor) }
        releaseMonitor = nil
    }

    /// A new window is listed a moment after its app comes forward.
    private func lookSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    private func look() {
        guard !watched.isEmpty else { return }
        let screens = NSScreen.screens
        let displays = DesktopCoverage.displayRecords(
            screens.compactMap { screen in
                screen.versoDisplayID.map { (id: $0, frame: screen.frame, visibleFrame: screen.visibleFrame) }
            },
            primaryHeight: screens.first?.frame.height ?? 0,
            wallpapers: DesktopWallpaperController.shared.wallpaperWindows)
        let own = DesktopWallpaperController.shared.windowIDs.union(ControlPanelController.shared.windowIDs)
            .union(FloatingLyricsController.shared.windowIDs).union(ChatChromeController.shared.windowIDs)
        generation += 1
        let token = generation
        queue.async { [weak self] in
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            let readings = MenuBarCover.readings(displays, windows: DesktopCoverage.records(from: list), ownWindows: own,
                                                 stageManager: DesktopCoverage.stageManagerEnabled, coversShade: false)
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.take(Set(readings.filter { $0.value.bare }.keys), at: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    private func take(_ now: Set<CGDirectDisplayID>, at time: TimeInterval) {
        let read = Self.settled(now.intersection(watched), since: &bareSince, at: time)
        // Seen bare for the first time: looked at again once it has settled.
        if bareSince.count > read.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle + 0.05) { [weak self] in
                MainActor.assumeIsolated { self?.look() }
            }
        }
        guard read != bare else { return }
        bare = read
        changed()
    }

    /// The displays bare for `settle` seconds, `since` kept from one look to the next.
    nonisolated static func settled(_ bare: Set<CGDirectDisplayID>, since: inout [CGDirectDisplayID: TimeInterval],
                                    at time: TimeInterval) -> Set<CGDirectDisplayID> {
        since = since.filter { bare.contains($0.key) }
        for display in bare where since[display] == nil { since[display] = time }
        return Set(since.filter { time - $0.value >= settle }.keys)
    }
}
