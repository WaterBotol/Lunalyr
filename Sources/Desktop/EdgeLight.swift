import AppKit
import Combine

/// A thin light round the edge of every screen, over the windows, in the colours of the song: for whoever works in
/// windows that cover the wallpaper (the owner, 27 Dec 2026: "yeah just do that stuff", of "a soft light around the
/// screen edge … for when windows cover the wallpaper"). Off until it is switched on.
///
/// Four strips to a screen and not one window over all of it, which macOS would have to blend with everything under it.
/// The colours travel round by an animation macOS runs by itself, fifteen times a second; the app only sets how strong
/// the light is, and only while the sound is being listened to for a visualiser anyway.
enum EdgeLight {
    enum Side: CaseIterable { case top, right, bottom, left
        var lies: Bool { self == .top || self == .bottom }
    }
    /// How far in from the edge it reaches.
    static let depth: CGFloat = 30
    /// How strong it is across, from the edge in: a fine line, and what falls off from it.
    static let falls: [(at: Double, strength: Double)] = [(0, 1), (0.05, 0.52), (0.16, 0.28), (0.42, 0.10), (0.72, 0.025), (1, 0)]
    /// Once round takes so long.
    static let round: CFTimeInterval = 48
    /// Under the menu bar and the Dock, over every ordinary window.
    static let level = NSWindow.Level.floating

    /// Where a side's strip lies on a screen. The upright ones stop short of the corners, which the others have.
    static func frame(_ side: Side, on screen: CGRect) -> CGRect {
        let d = min(depth, screen.width / 4, screen.height / 4)
        switch side {
        case .top: return CGRect(x: screen.minX, y: screen.maxY - d, width: screen.width, height: d)
        case .bottom: return CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: d)
        case .left: return CGRect(x: screen.minX, y: screen.minY, width: d, height: screen.height)
        case .right: return CGRect(x: screen.maxX - d, y: screen.minY, width: d, height: screen.height)
        }
    }

    /// Four of the cover's colours (`ColorExtractor`'s, hue, saturation, brightness), the fullest first and each apart
    /// from the others, made light enough to be a light. A cover with next to none has the lyrics' own faint blue.
    static func colours(_ grid: [SIMD3<Double>]) -> [SIMD3<Double>] {
        var found: [SIMD3<Double>] = []
        for colour in grid.sorted(by: { $0.y * $0.z > $1.y * $1.z }) where colour.y > 0.12 && found.count < 4 {
            let apart = found.allSatisfy { other in let d = abs(other.x - colour.x); return min(d, 1 - d) > 0.05 }
            if apart { found.append(SIMD3(colour.x, min(0.85, max(0.45, colour.y)), max(0.88, colour.z))) }
        }
        if found.isEmpty { found = [SIMD3(0.58, 0.35, 1)] }
        // One hue goes on to its neighbours, as in the wallpapers: no light is all of one colour.
        var turn = 0.07
        while found.count < 4 { found.append(SIMD3((found[0].x + turn + 1).truncatingRemainder(dividingBy: 1), found[0].y * 0.9, found[0].z)); turn = turn > 0 ? -turn : 0.13 }
        return found
    }

    /// How strong it is: with the sound where that is heard (`level` and `bass`, 0 to 1), by itself where it is not.
    static func strength(level: Double, bass: Double) -> Double {
        min(1, 0.42 + 0.30 * min(1, max(0, level)) + 0.38 * min(1, max(0, bass)) * min(1, max(0, bass)))
    }
}

/// One strip: colours that travel along it, under what lets them fall off from the edge.
final class EdgeLightView: NSView {
    private let along = CAGradientLayer(), fall = CAGradientLayer(), ends = CAGradientLayer(), holder = CALayer(), light = CALayer()
    private let side: EdgeLight.Side
    private var colours: [SIMD3<Double>] = []

    init(side: EdgeLight.Side, frame: CGRect) {
        self.side = side
        super.init(frame: frame)
        layer = CALayer(); wantsLayer = true
        light.opacity = 0
        holder.addSublayer(along); holder.mask = fall
        light.addSublayer(holder); light.mask = ends
        layer?.addSublayer(light)
        fall.colors = EdgeLight.falls.map { CGColor(gray: 1, alpha: $0.strength) }; fall.locations = EdgeLight.falls.map { NSNumber(value: $0.at) }
        // From the edge in.
        let from: CGPoint, to: CGPoint
        switch side {
        case .top: (from, to) = (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))
        case .bottom: (from, to) = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
        case .left: (from, to) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        case .right: (from, to) = (CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5))
        }
        fall.startPoint = from; fall.endPoint = to
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let b = bounds, long = side.lies ? b.width : b.height
        for part in [light, holder, fall, ends] { part.frame = b }
        // The upright ones come up out of the corners the others have.
        let clear = side.lies ? 0 : Double(min(0.4, EdgeLight.depth * 1.6 / max(1, long)))
        ends.startPoint = side.lies ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0); ends.endPoint = side.lies ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 1)
        ends.colors = [clear > 0 ? 0 : 1, 1, 1, clear > 0 ? 0 : 1].map { CGColor(gray: 1, alpha: $0) }; ends.locations = [0, clear, 1 - clear, 1].map { NSNumber(value: $0) }
        // The colours twice over, on a stretch twice as long: gone half of it they are where they began.
        along.frame = side.lies ? CGRect(x: -b.width, y: 0, width: b.width * 2, height: b.height) : CGRect(x: 0, y: -b.height, width: b.width, height: b.height * 2)
        along.startPoint = side.lies ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0); along.endPoint = side.lies ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 1)
        CATransaction.commit()
        travel()
    }

    private func travel() {
        along.removeAnimation(forKey: "round")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, bounds.width > 0, bounds.height > 0 else { return }
        // All round one way: along the top to the right, down, back along the foot, and up.
        let goes = CABasicAnimation(keyPath: side.lies ? "transform.translation.x" : "transform.translation.y"), way = side.lies ? bounds.width : bounds.height
        let onward = side == .top || side == .left
        goes.fromValue = onward ? 0 : way; goes.toValue = onward ? way : 0
        goes.duration = EdgeLight.round; goes.repeatCount = .infinity
        goes.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 15)
        along.add(goes, forKey: "round")
    }

    func show(_ colours: [SIMD3<Double>], fades: Bool) {
        guard colours != self.colours else { return }
        self.colours = colours
        let stops = (colours + colours + [colours[0]]).map { NSColor(hue: $0.x, saturation: $0.y, brightness: $0.z, alpha: 1).cgColor }
        CATransaction.begin(); CATransaction.setAnimationDuration(fades ? 1.4 : 0); CATransaction.setDisableActions(!fades)
        along.colors = stops
        CATransaction.commit()
    }

    /// `over`: how long it takes to get there.
    func set(_ strength: Double, over seconds: Double) {
        CATransaction.begin(); CATransaction.setAnimationDuration(seconds)
        light.opacity = Float(strength)
        CATransaction.commit()
    }
    var strength: Double { Double(light.opacity) }
}

/// Puts the light on every screen while a song plays and it is switched on, and takes it away again.
@MainActor
final class EdgeLightController {
    static let shared = EdgeLightController()
    static let windowTitle = "Lunalyr edge light"
    private var strips: [CGDirectDisplayID: [(side: EdgeLight.Side, window: NSPanel, view: EdgeLightView)]] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private var timer: Timer?
    private var colours = EdgeLight.colours([]), shown = false, quiet = 0

    func start() {
        guard cancellables.isEmpty else { return }
        DesktopOptions.shared.$lightsEdges.removeDuplicates()
            .combineLatest(NowPlayingMonitor.shared.$isPlaying.removeDuplicates(), DesktopCoverageMonitor.shared.$systemHidden.removeDuplicates())
            .map { on, plays, asleep in on && plays && !asleep }.removeDuplicates()
            .sink { on in Task { @MainActor in EdgeLightController.shared.show(on) } }
            .store(in: &cancellables)
        FloatingLyricsPalette.shared.$grid.removeDuplicates()
            .sink { grid in Task { @MainActor in EdgeLightController.shared.take(grid) } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { _ in Task { @MainActor in EdgeLightController.shared.place() } }
            .store(in: &cancellables)
    }

    private func take(_ grid: [SIMD3<Double>]) {
        colours = EdgeLight.colours(grid)
        for strip in strips.values.joined() { strip.view.show(colours, fades: shown) }
    }

    private func show(_ on: Bool) {
        guard on != shown else { return }
        shown = on
        timer?.invalidate(); timer = nil
        guard on else {
            for strip in strips.values.joined() { strip.view.set(0, over: 0.8) }
            // Gone once it is dark, unless it is wanted again by then: nothing is left for macOS to lay over the screen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { MainActor.assumeIsolated { if !EdgeLightController.shared.shown { EdgeLightController.shared.clear() } } }
            return
        }
        place()
        for strip in strips.values.joined() { strip.view.set(EdgeLight.strength(level: 0.4, bass: 0.2), over: 1.0) }
        let timer = Timer(timeInterval: 1.0 / 12, repeats: true) { _ in MainActor.assumeIsolated { EdgeLightController.shared.step() } }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// With the sound, a dozen times a second; where none is heard it stays as it is.
    private func step() {
        let sound = VisualizerAudio.shared.latest(), level = Double(sound.level), bass = Double(sound.bass)
        quiet = level < 0.02 ? quiet + 1 : 0
        guard quiet < 12 else { if quiet == 12 { for strip in strips.values.joined() { strip.view.set(EdgeLight.strength(level: 0.4, bass: 0.2), over: 1.5) } }; return }
        let strength = EdgeLight.strength(level: level, bass: bass)
        for strip in strips.values.joined() where abs(strip.view.strength - strength) > 0.02 { strip.view.set(strength, over: strength > strip.view.strength ? 0.08 : 0.30) }
    }

    private func clear() {
        for strip in strips.values.joined() { strip.window.orderOut(nil) }
        strips = [:]
    }

    /// A strip on each side of each screen there is.
    private func place() {
        guard shown else { return }
        var there: Set<CGDirectDisplayID> = []
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            there.insert(id)
            if let have = strips[id] {
                for strip in have { let frame = EdgeLight.frame(strip.side, on: screen.frame); if strip.window.frame != frame { strip.window.setFrame(frame, display: true) } }
                continue
            }
            strips[id] = EdgeLight.Side.allCases.map { side in
                let window = Self.window(EdgeLight.frame(side, on: screen.frame)), view = EdgeLightView(side: side, frame: CGRect(origin: .zero, size: window.frame.size))
                view.autoresizingMask = [.width, .height]
                view.show(colours, fades: false)
                window.contentView = view
                window.orderFrontRegardless()
                return (side, window, view)
            }
        }
        for (id, gone) in strips where !there.contains(id) { gone.forEach { $0.window.orderOut(nil) }; strips[id] = nil }
    }

    static func window(_ frame: CGRect) -> NSPanel {
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.setFrame(frame, display: false)
        window.level = EdgeLight.level
        // Nothing of it can be clicked, dragged or reached.
        window.ignoresMouseEvents = true
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.hidesOnDeactivate = false; window.canHide = false; window.isMovable = false; window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        // On every Space but full-screen ones (a film, a game), and out of Mission Control's way.
        window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]
        window.title = windowTitle
        window.isExcludedFromWindowsMenu = true
        window.setAccessibilityElement(false)
        return window
    }
}
