import AppKit

// MARK: - Hiding macOS's own menu bar, one display at a time
//
// The owner (26 Dec 2026): "werent we gonna find a way to just hide the
// menubar", "is there NO other way to do per screen to save on performance".
// A strip of wallpaper over the menu bar has to be drawn or copied every
// frame. The window server keeps a strength for each Space's menu bar, and
// each display shows a Space of its own, so the bar itself can be faded on
// one display and nothing is drawn at all.

/// The window server's calls for it. They are not in any public header:
/// looked up by name, and nil on a macOS without them, where the strip does
/// the work (`MenuBarCoverController`). The window server puts every menu
/// bar back by itself when the app that faded it goes, however it goes.
@MainActor
struct MenuBarStrength {
    /// The Space a display is showing.
    let space: (CGDirectDisplayID) -> UInt64?
    /// How strongly that Space's menu bar shows, 0...1; nil hands it back to macOS.
    let set: (UInt64, Double?) -> Void

    static let system: MenuBarStrength? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let connection = dlsym(library, "SLSMainConnectionID"),
              let current = dlsym(library, "SLSManagedDisplayGetCurrentSpace"),
              let strength = dlsym(library, "SLSSetMenuBarSystemOverrideAlpha") else { return nil }
        typealias Connection = @convention(c) () -> Int32
        typealias Current = @convention(c) (Int32, CFString) -> UInt64
        typealias Strength = @convention(c) (Int32, UInt64, Float) -> Int32
        let app = unsafeBitCast(connection, to: Connection.self)()
        let currentSpace = unsafeBitCast(current, to: Current.self), setStrength = unsafeBitCast(strength, to: Strength.self)
        guard app != 0 else { return nil }
        return MenuBarStrength(
            space: { display in
                guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue(),
                      let name = CFUUIDCreateString(nil, uuid) else { return nil }
                let space = currentSpace(app, name)
                return space == 0 ? nil : space
            },
            // Space 0 would mean every one of them.
            set: { space, value in if space != 0 { _ = setStrength(app, space, value.map { Float($0) } ?? -1) } })
    }()
}

/// One menu bar on its way out or back, from wherever it was.
struct MenuBarFade: Equatable {
    var from: Double
    var hiding: Bool
    var start: TimeInterval
    var duration: TimeInterval

    func value(at now: TimeInterval) -> Double {
        let t = duration > 0 ? min(1, max(0, (now - start) / duration)) : 1
        // Away gently at both ends; back at once, easing in.
        let eased = hiding ? t * t * (3 - 2 * t) : 1 - (1 - t) * (1 - t)
        return from + ((hiding ? 0 : 1) - from) * eased
    }

    func isOver(at now: TimeInterval) -> Bool { now - start >= duration }
}

/// Fades the menu bars of the displays it is given, and back.
@MainActor
final class MenuBarFader {
    private struct Bar {
        var space: UInt64
        var fade: MenuBarFade
    }

    private let strength: MenuBarStrength
    private var bars: [CGDirectDisplayID: Bar] = [:]
    private var timer: Timer?
    /// A menu bar is all the way back.
    var returned: (() -> Void)?

    init(_ strength: MenuBarStrength) { self.strength = strength }

    /// Displays whose menu bar is away, or on its way out or back.
    var displays: Set<CGDirectDisplayID> { Set(bars.keys) }

    /// These menu bars away, every other one back. Said again now and then
    /// while they are away, it also follows a display to another Space.
    func hide(_ wanted: Set<CGDirectDisplayID>, reduceMotion: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        for display in wanted {
            guard let space = strength.space(display) else { continue }
            if let bar = bars[display], bar.space != space {
                strength.set(bar.space, nil)
                bars[display] = nil
            }
            turn(display, on: space, hiding: true, reduceMotion: reduceMotion, now: now)
        }
        for (display, bar) in bars where !wanted.contains(display) {
            turn(display, on: bar.space, hiding: false, reduceMotion: reduceMotion, now: now)
        }
        step(now: now)
    }

    private func turn(_ display: CGDirectDisplayID, on space: UInt64, hiding: Bool, reduceMotion: Bool, now: TimeInterval) {
        guard bars[display]?.fade.hiding != hiding else { return }
        let fade = MenuBarFade(from: bars[display]?.fade.value(at: now) ?? 1, hiding: hiding, start: now,
                               duration: MenuBarCoverMotion.duration(covering: hiding, reduceMotion: reduceMotion))
        bars[display] = Bar(space: space, fade: fade)
    }

    /// Every bar to where it is by now.
    func step(now: TimeInterval) {
        var back = false
        for (display, bar) in bars {
            if !bar.fade.hiding, bar.fade.isOver(at: now) {
                strength.set(bar.space, nil)
                bars[display] = nil
                back = true
            } else {
                strength.set(bar.space, bar.fade.value(at: now))
            }
        }
        run(bars.values.contains { !$0.fade.isOver(at: now) })
        if back { returned?() }
    }

    /// Only while one is moving.
    private func run(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let made = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step(now: ProcessInfo.processInfo.systemUptime) }
        }
        RunLoop.main.add(made, forMode: .common)
        timer = made
    }
}
