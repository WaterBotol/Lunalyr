import AppKit
import QuartzCore
import SwiftUI

/// The layers of a music video's opening (`MusicVideoOpening`), over the
/// wallpaper and under the words. They are pictures made once; every movement
/// is handed to macOS whole, so the song changing under it (a page loading,
/// lyrics arriving) never holds a frame up. The video is not in here: the
/// stage cuts a window in its own soft cover, and has the video's own view
/// grow with it.
final class MusicVideoOpeningStage: NSView {
    /// What an opening shows.
    struct Card {
        var pictures: MusicVideoOpening.Pictures
        /// The title's, the artist's and the album's lines, as pictures, with
        /// their sizes in points.
        var lines: [(image: CGImage, size: CGSize)?] = []
        /// Where the cover goes; nil: no card in the corner to go to.
        var corner: MusicVideoOpening.Corner?
        var width: CGFloat { lines.compactMap { $0?.size.width }.max() ?? 0 }
    }

    private let root = CALayer()
    /// All of it, in one layer of its own to fade (the view's belongs to whoever hosts it).
    private let scene = CALayer()
    /// The soft cover and the square's shadow, with the window cut in them.
    private let ground = CALayer()
    /// The last video, out of focus.
    private let last = CALayer()
    private let soft = CALayer()
    private let under = CALayer()
    private let cover = CALayer()
    private let lines = [CALayer(), CALayer(), CALayer()]
    private let opened = CAShapeLayer()
    private var card: Card?
    /// Shown in the middle, or the soft cover alone.
    private(set) var centred = false
    /// When it came up.
    private var begunAt: CFTimeInterval = 0
    /// Core Animation's clock; a film made for looking at runs its own.
    var clock: () -> CFTimeInterval = CACurrentMediaTime
    /// The same stage in the strip over the menu bar, whose window lies over
    /// this one's: told everything this one is, at the same moments, so the
    /// two are one picture down to the opening's own edge. (The strip had the
    /// soft cover on a fade of its own: once it was as deep as macOS's band,
    /// it stayed as a pale band across the top while the wallpaper was
    /// already opening below it. The owner, 26 Dec 2026.)
    private(set) lazy var twin: MusicVideoOpeningStage = {
        let twin = MusicVideoOpeningStage(frame: .zero)
        twin.catchesUp = true
        twin.still = still
        twin.clock = clock
        twin.needsWindow = needsWindow
        return twin
    }()
    private var twins = false
    /// Brings the twin into being, for a strip that is there.
    func pair() -> MusicVideoOpeningStage {
        if !twins { twins = true; if let last = told { for each in last { twin.told(each.act, at: each.at) } } }
        return twin
    }
    /// What it was told since it was last empty, and when.
    private var told: [(at: CFTimeInterval, act: (MusicVideoOpeningStage) -> Void)]?
    /// A twin: may come into its window late, and then takes up where the other is.
    private var catchesUp = false
    private var moment: CFTimeInterval?
    /// Now, or when what is being caught up on happened.
    private var now: CFTimeInterval { moment ?? clock() }
    /// Waiting for a window and a size to begin with: movement given to layers
    /// that are on no screen yet is lost.
    private var pending: (() -> Void)?
    private var missed: [(at: CFTimeInterval, act: (MusicVideoOpeningStage) -> Void)] = []

    /// Something for the twin to do as well.
    private func tell(fresh: Bool = false, _ act: @escaping (MusicVideoOpeningStage) -> Void) {
        guard !catchesUp else { return }
        let at = now
        told = (fresh ? [] : told ?? []) + [(at, act)]
        if twins { twin.told(act, at: at) }
    }
    private func told(_ act: @escaping (MusicVideoOpeningStage) -> Void, at: CFTimeInterval) {
        guard isReady else { missed.append((at, act)); return }
        moment = at
        act(self)
        moment = nil
    }
    /// Pictures of it are made with no window.
    var needsWindow = true
    private var isReady: Bool { bounds.width > 1 && bounds.height > 1 && (window != nil || !needsWindow) }
    /// It has opened: what is left of it is behind the video.
    private var turned = false
    /// No movement, only dissolves (Reduce Motion).
    var still = false { didSet { if twins { twin.still = still } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = root
        wantsLayer = true
        root.masksToBounds = true
        let none: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "opacity": NSNull(), "transform": NSNull(),
                                        "sublayers": NSNull(), "hidden": NSNull(), "mask": NSNull(), "path": NSNull(), "shadowPath": NSNull(), "cornerRadius": NSNull()]
        for each in [root, scene, ground, last, soft, under, cover, opened] + lines { each.actions = none }
        root.addSublayer(scene)
        scene.addSublayer(ground)
        ground.addSublayer(last)
        ground.addSublayer(soft)
        ground.addSublayer(under)
        for each in [last, soft] { each.contentsGravity = .resizeAspectFill }
        last.masksToBounds = true
        under.shadowColor = .black
        under.shadowOpacity = 0.5
        cover.masksToBounds = true
        cover.contentsGravity = .resizeAspectFill
        for each in [cover] + lines { scene.addSublayer(each) }
        opened.fillRule = .evenOdd
        for each in [last, soft, under, cover] + lines { each.opacity = 0 }
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var places: MusicVideoOpening.Places { .init(bounds.size, text: card?.width ?? 0) }
    private func up(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height) }

    private func set(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        guard bounds.width > 1, bounds.height > 1 else { return }
        set { place() }
        start()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        start()
    }

    private func start() {
        guard isReady else { return }
        let due = missed
        missed = []
        for each in due { told(each.act, at: each.at) }
        guard let begin = pending else { return }
        pending = nil
        begin()
    }

    /// Everything where it stands before anything moves.
    private func place() {
        scene.frame = bounds
        ground.frame = bounds
        last.frame = bounds
        soft.bounds = CGRect(origin: .zero, size: bounds.size)
        soft.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let places = self.places, square = up(places.square)
        cover.bounds = CGRect(origin: .zero, size: square.size)
        cover.position = CGPoint(x: square.midX, y: square.midY)
        cover.cornerRadius = square.width * MusicVideoOpening.Places.radiusShare
        under.bounds = cover.bounds
        under.position = cover.position
        under.shadowRadius = square.width * 0.075
        under.shadowOffset = CGSize(width: 0, height: -square.width * 0.030)
        under.shadowPath = CGPath(roundedRect: under.bounds, cornerWidth: cover.cornerRadius, cornerHeight: cover.cornerRadius, transform: nil)
        for (line, seat) in zip(lines, places.lines(lines.indices.map { n in card.flatMap { $0.lines.indices.contains(n) ? $0.lines[n]?.size : nil } ?? .zero })) {
            line.bounds = CGRect(origin: .zero, size: seat.size)
            line.position = CGPoint(x: (seat.minX.rounded() + seat.width / 2), y: bounds.height - (seat.minY.rounded() + seat.height / 2))
        }
    }

    // MARK: Movements

    /// Plays `values` (one a sixtieth of a second) on `path`, and leaves the
    /// layer at the last of them.
    private func play(_ layer: CALayer, _ path: String, _ values: [Any], over duration: Double, key: String? = nil) {
        guard let last = values.last else { return }
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.duration = duration
        animation.calculationMode = .linear
        animation.beginTime = now
        animation.fillMode = .backwards
        layer.setValue(last, forKeyPath: path)
        layer.add(animation, forKey: key ?? path)
    }
    /// `at`: 0...1 through it.
    private func play(_ layer: CALayer, _ path: String, over duration: Double, after delay: Double = 0, _ at: (Double) -> Any) {
        let whole = duration + delay, count = max(2, Int((whole * 60).rounded(.up)))
        play(layer, path, (0...count).map { at(min(1, max(0, (Double($0) / Double(count) * whole - delay) / duration))) }, over: whole)
    }
    private func fade(_ layer: CALayer, from: Double, to: Double, over duration: Double, after delay: Double = 0) {
        play(layer, "opacity", over: duration, after: delay) { Float(from + (to - from) * Easing.smoothstep($0)) }
    }

    /// The cover comes forward over the last picture. With another opening
    /// still up (a quick skip), its soft cover gives way to this one's.
    func begin(_ card: Card, centred: Bool) {
        guard isReady else { pending = { [weak self] in self?.begin(card, centred: centred) }; return }
        tell(fresh: self.card == nil || turned) { $0.begin(card, centred: centred) }
        let was = self.card == nil || turned ? 0 : softNow * sceneNow, over = was > 0.02 ? soft.contents : nil
        self.card = card
        self.centred = centred
        turned = false
        begunAt = now
        dissolves = nil
        softFrom = was
        set {
            for each in [scene, last, soft, under, cover, opened] + lines { each.removeAllAnimations() }
            ground.mask = nil
            scene.opacity = 1
            soft.contents = card.pictures.soft
            last.contents = card.pictures.last
            last.opacity = 0
            cover.contents = card.pictures.cover
            for (n, line) in lines.enumerated() { line.contents = card.lines.indices.contains(n) ? card.lines[n]?.image : nil }
            for each in [soft, under, cover] + lines { each.transform = CATransform3DIdentity; each.opacity = 0 }
            place()
            if over != nil {
                let change = CABasicAnimation(keyPath: "contents")
                change.fromValue = over
                change.duration = 0.7
                change.beginTime = now
                change.fillMode = .backwards
                soft.add(change, forKey: "contents")
            }
            // The last picture goes out of focus, and this one comes over it.
            blurs = card.pictures.last != nil && over == nil
            if blurs { fade(last, from: 0, to: 1, over: 0.45) }
            fade(soft, from: was, to: 1, over: Self.softOver, after: softAfter)
            // It goes by slowly behind the cover, as what is far off does
            // past something near: never a still picture.
            if !still {
                let far = bounds.width * 0.045
                play(soft, "transform", over: 12) { x in
                    let on = CGFloat(x), k = 1.16 - 0.04 * on
                    return CATransform3DScale(CATransform3DMakeTranslation(far * (0.5 - on), 0, 0), k, k, 1)
                }
            }
            guard centred else { return }
            for each in [cover, under] {
                fade(each, from: 0, to: 1, over: Self.coverOver, after: Self.coverAfter)
                if !still {
                    let forward = MusicVideoOpening.Places.forwardTime
                    play(each, "transform", over: forward, after: Self.coverAfter) { x in
                        let k = Self.coverScale(x * forward)
                        return CATransform3DMakeScale(k, k, 1)
                    }
                }
            }
            // The lines come out from behind the cover, one after another.
            for (n, line) in lines.enumerated() {
                let delay = Self.lineAfter(n)
                fade(line, from: 0, to: 1, over: Self.typeOver, after: delay)
                if !still {
                    let way = places.titleSize * 0.42, beside = places.beside
                    play(line, "transform", over: 0.9, after: delay) {
                        let left = -way * CGFloat(1 - Easing.settle($0 * 0.9, 0.9))
                        return CATransform3DMakeTranslation(beside ? left : 0, beside ? 0 : left * 0.5, 0)
                    }
                }
            }
        }
    }

    // When each part comes, and over how long. What has come by now is
    // worked out from these, never asked of the screen.
    private static let coverAfter = 0.12, coverOver = 0.4, typeOver = 0.45, softOver = 0.7
    private static func lineAfter(_ n: Int) -> Double { 0.42 + 0.10 * Double(n) }
    private var softFrom = 0.0, blurs = false, dissolves: (at: CFTimeInterval, over: Double)?
    private var softAfter: Double { blurs ? 0.22 : 0 }
    private var age: Double { now - begunAt }
    private var softNow: Double { softFrom + (1 - softFrom) * Easing.smoothstep((age - softAfter) / Self.softOver) }
    private var sceneNow: Double { dissolves.map { 1 - Easing.smoothstep((now - $0.at) / $0.over) } ?? 1 }
    private func cameBy(_ delay: Double, _ over: Double) -> Double { Easing.smoothstep((age - delay) / over) }

    /// The cover's size `age` seconds after it starts to come: forward to its
    /// place, and then on, hardly to be noticed.
    private static func coverScale(_ age: Double) -> CGFloat {
        let near = CGFloat(Easing.settle(age, 1.1)), on = CGFloat(min(1, max(0, age / MusicVideoOpening.Places.forwardTime)))
        return (0.90 + 0.10 * near) * (1 + (MusicVideoOpening.Places.forward - 1) * on)
    }

    /// The square the cover fills just now, from the screen's top left.
    private var squareNow: CGRect {
        let k = still ? 1 : Self.coverScale(age - Self.coverAfter), own = places.square
        return own.insetBy(dx: own.width * (1 - k) / 2, dy: own.height * (1 - k) / 2)
    }

    private func hole(_ window: CGRect, _ radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addRect(bounds.insetBy(dx: -2, dy: -2))
        let r = max(0.01, min(radius, min(window.width, window.height) / 2))
        path.addRoundedRect(in: up(window), cornerWidth: r, cornerHeight: r)
        return path
    }

    /// Whether there is a cover in the corner to open from, with the middle the words' own.
    var opensBeside: Bool { !centred && card?.corner != nil && !still }

    /// The cover becomes the video, and opens. `video`: the view it plays in,
    /// which grows with the square; nil: it stays as large as it is. With the
    /// words in the middle it opens from behind the corner's own cover, at once.
    func turn(video: NSView?) {
        tell { $0.turn(video: nil) }
        let beside = opensBeside, square = beside ? card?.corner?.cover ?? squareNow : squareNow, size = bounds.size
        let first = beside ? MusicVideoOpening.Turn.opensAt : 0, whole = MusicVideoOpening.Turn.length, length = whole - first
        turned = true
        set {
            pose(at: first, from: square, middle: !beside)
            ground.mask = opened
            let ages = stride(from: first, through: whole, by: 1 / 60.0).map { $0 } + [whole]
            let poses = ages.map { MusicVideoOpening.Turn.pose($0, from: square, in: size) }
            play(opened, "path", poses.map { hole($0.window, $0.radius) }, over: length)
            if !beside {
                play(cover, "opacity", poses.map { Float($0.cover) }, over: length)
                play(under, "opacity", poses.map { Float($0.shadow) }, over: length)
                for line in lines { play(line, "opacity", poses.map { Float($0.text) }, over: length) }
            }
            if let video, let layer = video.layer, let parent = layer.superlayer {
                play(layer, "transform", poses.map { self.zoom(layer, in: parent, to: $0) }, over: length, key: "opening")
            }
        }
    }

    /// `age` seconds into the turn, standing still: the first of it, and for
    /// pictures of it in tests.
    func pose(at age: Double, from square: CGRect? = nil, middle: Bool = true) {
        let square = square ?? places.square(after: MusicVideoOpening.shortest)
        let pose = MusicVideoOpening.Turn.pose(age, from: square, in: bounds.size)
        opened.removeAllAnimations()
        opened.frame = bounds
        opened.path = hole(pose.window, pose.radius)
        guard middle else { return }
        for each in [cover, under] + lines { each.removeAllAnimations() }
        let k = square.width / max(1, places.square.width)
        for each in [cover, under] { each.transform = CATransform3DMakeScale(k, k, 1) }
        cover.opacity = Float(pose.cover)
        under.opacity = Float(pose.shadow)
        for line in lines { line.opacity = Float(pose.text); line.transform = CATransform3DIdentity }
    }

    /// The video's own layer at a pose: about its middle, whatever point it
    /// turns about and whichever way up its parent counts.
    func zoom(_ layer: CALayer, in parent: CALayer, to pose: MusicVideoOpening.Turn.Pose) -> CATransform3D {
        let own = CGPoint(x: layer.position.x + (0.5 - layer.anchorPoint.x) * layer.bounds.width, y: layer.position.y + (0.5 - layer.anchorPoint.y) * layer.bounds.height)
        // The square's middle goes to the screen's as it opens.
        let square = up(pose.window), middle = parent.convert(CGPoint(x: square.midX, y: square.midY), from: root), whole = parent.convert(CGPoint(x: bounds.midX, y: bounds.midY), from: root)
        let s = pose.video, off = CGPoint(x: own.x - whole.x, y: own.y - whole.y)
        let wanted = CGPoint(x: middle.x + off.x * s, y: middle.y + off.y * s)
        let shift = CGPoint(x: wanted.x - layer.position.x - s * (own.x - layer.position.x), y: wanted.y - layer.position.y - s * (own.y - layer.position.y))
        return CATransform3DScale(CATransform3DMakeTranslation(shift.x, shift.y, 0), s, s, 1)
    }

    /// The cover and title leave the middle to the words: to their corner,
    /// where the card takes their place, or away.
    func tuck() {
        guard centred else { return }
        tell { $0.tuck() }
        centred = false
        let length = MusicVideoOpening.tuckTime, from = squareNow, own = places.square
        let corner = still ? nil : card?.corner, goal = corner?.cover ?? from.insetBy(dx: from.width * 0.03, dy: from.height * 0.03)
        set {
            for each in [cover, under] {
                play(each, "transform", over: length) { x in
                    let e = CGFloat(Easing.settle(x, 1)), width = from.width + (goal.width - from.width) * e
                    let x = from.midX + (goal.midX - from.midX) * e - own.midX, y = own.midY - (from.midY + (goal.midY - from.midY) * e)
                    return CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), width / own.width, width / own.width, 1)
                }
            }
            let wait = corner == nil ? 0 : length - 0.22, there = cameBy(Self.coverAfter, Self.coverOver)
            for each in [cover, under] { fade(each, from: there, to: 0, over: 0.22, after: wait) }
            for (n, line) in lines.enumerated() { fade(line, from: cameBy(Self.lineAfter(n), Self.typeOver), to: 0, over: 0.2) }
        }
    }

    /// Clears the middle at once: another song is on its way.
    func clear() {
        guard centred else { return }
        tell { $0.clear() }
        centred = false
        set {
            for each in [cover, under] { fade(each, from: cameBy(Self.coverAfter, Self.coverOver), to: 0, over: 0.25) }
            for (n, line) in lines.enumerated() { fade(line, from: cameBy(Self.lineAfter(n), Self.typeOver), to: 0, over: 0.25) }
        }
    }

    /// All of it goes, over `duration`.
    func dissolve(over duration: Double) {
        tell { $0.dissolve(over: duration) }
        dissolves = (now, duration)
        set { fade(scene, from: 1, to: 0, over: duration) }
    }

    /// Nothing is left up.
    func end() {
        told = nil
        missed = []
        if twins { twin.end() }
        pending = nil
        card = nil
        centred = false
        turned = false
        dissolves = nil
        softFrom = 0
        set {
            for each in [scene, last, soft, under, cover, opened] + lines { each.removeAllAnimations(); each.contents = nil }
            ground.mask = nil
            scene.opacity = 1
            for each in [last, soft, under, cover] + lines { each.opacity = 0; each.transform = CATransform3DIdentity }
        }
    }

    /// A line of type as a picture: as large as `type` where it fits `width`,
    /// on two lines and a little smaller where it does not, and cut short
    /// past that.
    @MainActor static func line(_ text: String, type: CGFloat, width: CGFloat, scale: CGFloat, leading: Bool = false, look: (CGFloat) -> AnyView) -> (image: CGImage, size: CGSize)? {
        guard !text.isEmpty else { return nil }
        func picture(_ view: some View, in room: CGFloat? = nil) -> (image: CGImage, size: CGSize)? {
            let renderer = ImageRenderer(content: view)
            renderer.scale = scale
            renderer.proposedSize = .init(width: room, height: nil)
            return renderer.cgImage.map { ($0, CGSize(width: CGFloat($0.width) / scale, height: CGFloat($0.height) / scale)) }
        }
        guard let whole = picture(look(type).lineLimit(1).fixedSize()) else { return nil }
        if whole.size.width <= width { return whole }
        let share = whole.size.width / width, smaller = type * (share < 1.25 ? 0.99 / share : min(0.84, max(0.5, 1.7 / share)))
        return picture(look(smaller).lineLimit(share < 1.25 ? 1 : 2).multilineTextAlignment(leading ? .leading : .center), in: width)
    }
}

/// The stage in the wallpaper: the run's own, kept from song to song.
struct MusicVideoOpeningView: NSViewRepresentable {
    let stage: MusicVideoOpeningStage
    func makeNSView(context: Context) -> MusicVideoOpeningStage { stage }
    func updateNSView(_ view: MusicVideoOpeningStage, context: Context) {}
}
