import AppKit
import QuartzCore
import SwiftUI

/// The title an introduction shows (`TitleOpening`), over the wallpaper and where the words will be. All of it is pictures made
/// once, moved by macOS: nothing is drawn again while it holds, only how bright its light is goes with the music.
final class TitleOpeningStage: NSView {
    /// What is shown.
    struct Card: Equatable {
        var title: String, artist: String
        var look: TitleOpening.Look
        /// The cover's colour for it, sRGB; nil: not known (yet).
        var colour: SIMD3<Double>?
        /// How bright the wallpaper is there, 0 to 1.
        var behind = 0.0
    }

    /// One title, on its way on, holding, or on its way off.
    private final class Page {
        let all = CALayer(), light = CAGradientLayer(), body = CALayer(), glow = CALayer(), word = CALayer(), small: [CALayer]
        var slices: [CALayer] = []
        /// The letters' own height, for them to come up out of their foot.
        var rises = false, tall: CGFloat = 0
        /// Read from the right.
        var right = false
        init(small: Int) { self.small = (0..<small).map { _ in CALayer() } }
    }

    private let root = CALayer()
    private var page: Page?
    private(set) var card: Card?
    private var pending = false
    /// Core Animation's clock; a film made for looking at runs its own.
    var clock: () -> CFTimeInterval = CACurrentMediaTime
    /// Pictures of it are made with no window.
    var needsWindow = true
    /// No movement, only dissolves (Reduce Motion).
    var still = false
    var scale: CGFloat = 2

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = root; wantsLayer = true
        root.masksToBounds = true
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); if pending { start() } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if pending { start() } }

    // MARK: What it is told

    func begin(_ card: Card) { self.card = card; pending = true; start() }

    private func start() {
        guard let card, bounds.width > 1, bounds.height > 1, window != nil || !needsWindow else { return }
        pending = false
        guard let page = Self.page(card, bounds.size, scale) else { return }
        self.page = page
        set { page.all.frame = bounds; root.addSublayer(page.all) }
        comeOn(page)
    }

    /// The song's colours have come: the title turns to them.
    func recolour(_ colour: SIMD3<Double>) {
        guard var card, card.colour != colour else { return }
        card.colour = colour; self.card = card
        guard let page, let fresh = Self.page(card, bounds.size, scale) else { return }
        let turn = CATransition(); turn.type = .fade; turn.duration = 0.5
        set {
            for (old, new) in zip([page.glow, page.word] + page.slices, [fresh.glow, fresh.word] + fresh.slices) { old.contents = new.contents; old.add(turn, forKey: "colour") }
            page.light.colors = fresh.light.colors
        }
    }

    /// How strong the music is, 0 to 1.
    func light(_ energy: Double) {
        guard let page else { return }
        CATransaction.begin(); CATransaction.setAnimationDuration(0.22)
        page.light.opacity = Float(0.45 + 0.55 * energy)
        page.glow.opacity = Float(0.62 + 0.38 * energy)
        CATransaction.commit()
    }

    /// Off, in `time`.
    func leave(over time: Double) {
        pending = false
        guard let page else { return }
        self.page = nil; card = nil
        goOff(page, time)
        let all = page.all, clock = clock, ends = clock() + time
        DispatchQueue.main.asyncAfter(deadline: .now() + time + 0.05) { if clock() >= ends - 0.05 { all.removeFromSuperlayer() } }
    }

    func end() { pending = false; page = nil; card = nil; set { root.sublayers = nil } }

    // MARK: Movement

    private func set(_ change: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); change(); CATransaction.commit() }

    /// Plays from the first of `values` to the last, `delay` from now, and stays there.
    private func play(_ layer: CALayer, _ path: String, _ from: Any, _ to: Any, _ time: Double, after delay: Double = 0, _ curve: CAMediaTimingFunction = settle, holds: Bool = true) {
        let move = CABasicAnimation(keyPath: path)
        move.fromValue = from; move.toValue = to; move.duration = time; move.beginTime = clock() + delay; move.timingFunction = curve
        move.fillMode = .both; move.isRemovedOnCompletion = false
        layer.add(move, forKey: path)
    }
    private static let settle = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1), even = CAMediaTimingFunction(name: .easeInEaseOut), away = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.9, 0.5)

    private func comeOn(_ page: Page) {
        guard !still else { play(page.all, "opacity", 0, 1, 0.6, Self.even); return }
        play(page.light, "transform.scale", 0.7, 1, 1.4)
        play(page.all, "opacity", 0, 1, 0.25, Self.even)
        play(page.body, "transform.scale", 1.035, 1, 1.6)
        // The glow comes up as the letters are there.
        play(page.glow.superlayer!, "opacity", 0, 1, 0.8, after: 0.38, Self.even)
        if page.rises {
            // Out of their own foot, one after another.
            let each = min(0.055, 0.45 / Double(max(1, page.slices.count)))
            for (n, letter) in page.slices.enumerated() { play(letter, "transform.translation.y", -page.tall, 0, 0.62, after: 0.04 + each * Double(n)) }
        } else { wipe(page.word, right: page.right, goes: false, over: 0.85, after: 0.05) }
        for (n, line) in page.small.enumerated() { play(line, "opacity", 0, line.opacity, 0.5, after: 0.50 + 0.12 * Double(n), Self.even) }
        // It is never quite still: it leans a little to and fro, all of it together.
        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        sway.values = [0, 0.0062, 0, -0.0062, 0]; sway.keyTimes = [0, 0.25, 0.5, 0.75, 1]; sway.duration = 24; sway.repeatCount = .infinity
        sway.timingFunctions = Array(repeating: Self.even, count: 4); sway.beginTime = clock()
        page.body.add(sway, forKey: "sway")
    }

    private func goOff(_ page: Page, _ time: Double) {
        let shown = page.all.presentation()?.opacity ?? 1
        guard !still else { play(page.all, "opacity", shown, 0, time, Self.even); return }
        play(page.all, "opacity", shown, 0, time * 0.7, after: time * 0.3, Self.even)
        play(page.glow.superlayer!, "opacity", page.glow.superlayer!.presentation()?.opacity ?? 1, 0, time * 0.6, Self.even)
        if page.rises {
            let each = 0.35 * time / Double(max(1, page.slices.count))
            for (n, letter) in page.slices.enumerated() { play(letter, "transform.translation.y", letter.presentation()?.value(forKeyPath: "transform.translation.y") ?? 0, -page.tall, time * 0.65, after: each * Double(n), Self.away) }
        } else { wipe(page.word, right: page.right, goes: true, over: time, after: 0) }
        for line in page.small { play(line, "opacity", line.presentation()?.opacity ?? line.opacity, 0, time * 0.5, Self.even) }
    }

    /// A soft edge goes along the word as it is read, uncovering it or taking it away.
    private func wipe(_ layer: CALayer, right: Bool, goes: Bool, over time: Double, after delay: Double) {
        let mask = CAGradientLayer(), box = layer.bounds, soft = 0.10, clear = CGColor(gray: 0, alpha: 0), full = CGColor(gray: 0, alpha: 1)
        mask.frame = box; mask.startPoint = CGPoint(x: right ? 1 : 0, y: 0.5); mask.endPoint = CGPoint(x: right ? 0 : 1, y: 0.5)
        mask.colors = goes ? [clear, full] : [full, clear]
        let begins = [-soft, 0].map { NSNumber(value: $0) }, ends = [1, 1 + soft].map { NSNumber(value: $0) }
        set { mask.locations = ends; layer.mask = mask }
        play(mask, "locations", begins, ends, time, after: delay, Self.even)
        // (A mask costs a layer of its own at every frame: none once the word is there.)
        if !goes { DispatchQueue.main.asyncAfter(deadline: .now() + time + delay + 0.1) { [weak layer] in if layer?.mask === mask { CATransaction.begin(); CATransaction.setDisableActions(true); layer?.mask = nil; CATransaction.commit() } } }
    }

    // MARK: What stands where

    /// Whether there is anything to draw of it: a title may be only an emoji.
    static func draws(_ title: String, _ look: TitleOpening.Look) -> Bool {
        PosterType.set(TitleOpening.parts(title).word, look.face.font, tracking: 0, curve: 4).letters.contains { !$0.outline.isEmpty }
    }

    /// The page of a title on a screen of `size`; nil where it has no letters to be drawn.
    private static func page(_ card: Card, _ size: CGSize, _ scale: CGFloat) -> Page? {
        let look = card.look, parts = TitleOpening.parts(card.title), face = look.face, text = face.capitals ? parts.word.uppercased() : parts.word
        let type = PosterType.set(text, face.font, tracking: face.tracking, curve: 26), box = type.box
        guard type.letters.contains(where: { !$0.outline.isEmpty }), box.width > 0.05, box.height > 0.05 else { return nil }
        let em = TitleOpening.size(wide: box.width, tall: box.height, tilt: look.tilt, on: size)
        let line = look.outlined ? min(8, max(2, em * 0.015)) : 0, room = em * 0.42 + line
        let white = SIMD3(0.965, 0.955, 0.93), colour = card.colour ?? white, ink = look.coloured ? colour : white
        // From the first letter's edge and the tallest one's top, `room` about it, y upwards.
        let letters = CGMutablePath()
        for letter in type.letters { for contour in letter.outline where contour.count > 2 {
            letters.addLines(between: contour.map { CGPoint(x: ($0.x + letter.x - box.minX) * em + room, y: (box.maxY - $0.y) * em + room) }); letters.closeSubpath()
        } }
        // (A typeface that can take any weight is drawn of pieces that lie over each other: an outline shows each.)
        let path = look.outlined ? letters.normalized(using: .winding) : letters
        let whole = CGSize(width: box.width * em + 2 * room, height: box.height * em + 2 * room)
        func cg(_ c: SIMD3<Double>, _ a: Double = 1) -> CGColor { CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: a) }
        func picture(_ scale: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
            guard let c = CGContext(data: nil, width: Int((whole.width * scale).rounded(.up)), height: Int((whole.height * scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.scaleBy(x: scale, y: scale); draw(c); return c.makeImage()
        }
        guard let word = picture(scale, { c in
            c.addPath(path)
            if look.outlined { c.setStrokeColor(cg(ink)); c.setLineWidth(line); c.setLineJoin(.round); c.strokePath() } else { c.setFillColor(cg(ink)); c.fillPath() }
        }) else { return nil }
        // Its light: a close one, and a wide soft one. Over a bright wallpaper a dark one first, or white letters are lost.
        let half: CGFloat = 0.5, dark = Easing.smoothstep((card.behind - 0.42) / 0.35)
        let glow = picture(half) { c in
            let away = whole.width * 2
            func shine(_ colour: CGColor, _ blur: Double, _ fat: Double) {
                c.saveGState(); c.setShadow(offset: CGSize(width: away * half, height: 0), blur: blur * half, color: colour); c.translateBy(x: -away, y: 0)
                c.addPath(path); c.setLineJoin(.round); c.setLineWidth(max(line, em * fat)); c.setStrokeColor(.black); c.setFillColor(.black)
                if look.outlined { c.strokePath() } else { c.drawPath(using: .fillStroke) }
                c.restoreGState()
            }
            if dark > 0.01 { shine(CGColor(gray: 0, alpha: 0.55 * dark), em * 0.34, 0.03) }
            shine(cg(colour, 0.85), em * 0.30, look.outlined ? 0.055 : 0.02); shine(cg(colour, 0.9), em * 0.09, look.outlined ? 0.03 : 0.01)
        }

        let lines = [(parts.before, TitleOpening.small, 0.92), (parts.after, TitleOpening.small, 0.92), (card.artist, TitleOpening.artist, 0.62)]
        let drawn = lines.map { text, cap, _ in caption(text, cap * size.height, size.width * 0.8, scale, dark) }
        let page = Page(small: drawn.compactMap { $0 }.count), middle = CGPoint(x: size.width / 2, y: size.height * 0.52)
        for layer in [page.all, page.body, page.glow, page.word] + page.small { layer.contentsScale = scale }
        page.all.frame = CGRect(origin: .zero, size: size)
        let reach = CGSize(width: size.height * 1.5, height: size.height * 0.94)
        page.light.type = .radial; page.light.startPoint = CGPoint(x: 0.5, y: 0.5); page.light.endPoint = CGPoint(x: 1, y: 1)
        page.light.colors = [0.34, 0.20, 0.07, 0].map { cg(colour, $0) }; page.light.locations = [0, 0.3, 0.65, 1]
        page.light.bounds = CGRect(origin: .zero, size: reach); page.light.position = middle; page.light.opacity = 0.5
        page.all.addSublayer(page.light)
        page.body.bounds = page.all.bounds; page.body.position = middle; page.body.anchorPoint = CGPoint(x: 0.5, y: middle.y / size.height)
        page.all.addSublayer(page.body)

        // The word leans; its small lines stand straight.
        let leaning = CALayer(), under = CALayer()
        leaning.bounds = CGRect(origin: .zero, size: whole); leaning.position = middle; leaning.transform = CATransform3DMakeRotation(-look.tilt, 0, 0, 1)
        leaning.allowsEdgeAntialiasing = true
        page.body.addSublayer(leaning)
        for layer in [under, page.glow, page.word] { layer.frame = leaning.bounds }
        page.glow.contents = glow; page.glow.opacity = 0.75
        under.addSublayer(page.glow); leaning.addSublayer(under); leaning.addSublayer(page.word)
        page.rises = !look.outlined; page.right = LyricScript.isRightToLeft(text); page.tall = box.height * em + line
        if page.rises {
            // Each letter in a window of its own, cut where it meets the next.
            let inks: [ClosedRange<Double>] = type.letters.compactMap { letter in
                let xs = letter.outline.joined().map(\.x); guard let a = xs.min(), let b = xs.max() else { return nil }; return (a + letter.x)...(b + letter.x)
            }.sorted { $0.lowerBound < $1.lowerBound }
            var cuts = [0.0]
            for (a, b) in zip(inks, inks.dropFirst()) { cuts.append(max(cuts.last!, ((a.upperBound + b.lowerBound) / 2 - box.minX) * em + room)) }
            cuts.append(whole.width)
            for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 0.5 {
                let window = CALayer(), letter = CALayer(); window.frame = CGRect(x: a, y: 0, width: b - a, height: whole.height).insetBy(dx: 0, dy: room - line - 1); window.masksToBounds = true
                letter.contentsScale = scale; letter.frame = CGRect(x: 0, y: -(room - line - 1), width: b - a, height: whole.height)
                letter.contents = word; letter.contentsRect = CGRect(x: a / whole.width, y: 0, width: (b - a) / whole.width, height: 1)
                window.addSublayer(letter); page.word.addSublayer(window); page.slices.append(letter)
            }
        } else { page.word.contents = word }

        // The small lines: over it, under it, and the artist's under that.
        // (As far off as the leaning word is where they are, not at its ends.)
        func high(_ wide: CGFloat) -> CGFloat { box.height * em / 2 / cos(look.tilt) + min(wide, box.width * em) / 2 * tan(abs(look.tilt)) }
        let gap = size.height * 0.045
        var n = 0, foot = middle.y - high(drawn.dropFirst().compactMap { $0?.size.width }.first ?? 0) - gap
        for (k, one) in drawn.enumerated() {
            guard let one else { continue }
            let layer = page.small[n]; n += 1
            layer.contents = one.image; layer.bounds = CGRect(origin: .zero, size: one.size); layer.opacity = Float(lines[k].2)
            if k == 0 { layer.position = CGPoint(x: middle.x, y: middle.y + high(one.size.width) + gap + one.size.height / 2) } else { layer.position = CGPoint(x: middle.x, y: foot - one.size.height / 2); foot -= one.size.height + gap * 0.3 }
            page.body.addSublayer(layer)
        }
        return page
    }

    /// Small capitals set wide apart, their height `cap`.
    private static func caption(_ text: String, _ cap: CGFloat, _ widest: CGFloat, _ scale: CGFloat, _ dark: Double) -> (image: CGImage, size: CGSize)? {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        func line(_ points: CGFloat) -> CTLine {
            let font = NSFont.monospacedSystemFont(ofSize: points, weight: .medium)
            return CTLineCreateWithAttributedString(NSAttributedString(string: text.uppercased(), attributes: [.font: font, .kern: points * 0.30, .foregroundColor: NSColor(srgbRed: 0.965, green: 0.955, blue: 0.93, alpha: 1)]))
        }
        var points = cap / 0.70, set = line(points), wide = CTLineGetTypographicBounds(set, nil, nil, nil)
        if wide > widest { points *= max(0.5, widest / wide); set = line(points); wide = CTLineGetTypographicBounds(set, nil, nil, nil)
            if wide > widest, let short = CTLineCreateTruncatedLine(set, widest, .end, nil) { set = short; wide = CTLineGetTypographicBounds(set, nil, nil, nil) } }
        let edge = points * 0.5, size = CGSize(width: (wide - points * 0.30 + 2 * edge).rounded(.up), height: (points * 1.25 + 2 * edge).rounded(.up))
        guard let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.setShadow(offset: .zero, blur: points * 0.4 * scale, color: CGColor(gray: 0, alpha: 0.35 + 0.35 * dark))
        c.textPosition = CGPoint(x: edge, y: edge + points * 0.28); CTLineDraw(set, c)
        return c.makeImage().map { ($0, size) }
    }
}

/// The stage in the wallpaper: the run's own, kept from song to song.
struct TitleOpeningView: NSViewRepresentable {
    let stage: TitleOpeningStage
    func makeNSView(context: Context) -> TitleOpeningStage { stage }
    func updateNSView(_ view: TitleOpeningStage, context: Context) {}
}
