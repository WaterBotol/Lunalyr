import AppKit
import QuartzCore
import SwiftUI

// MARK: - The cards that move
//
// A swipe used to move the player's own card, a view SwiftUI lays out and
// steps on the main thread, which draws the lyrics and the visualiser as well
// and has a whole song to change at that very moment: every hold-up there was
// a frozen card (the owner, 25 Dec 2026: "super duper laggy and buggy"). The
// cards that move are finished pictures now, in layers of their own over the
// player, and macOS runs them: once a card is sent on its way nothing the app
// does can hold it up. The player's own card waits under them, out of sight,
// until it shows the new song.

final class PlayerSwipeStage: NSView {
    /// Where a card is: down from its place (points), and how far back among
    /// the songs to come (1 is the first of them).
    struct Place: Equatable {
        var y: CGFloat = 0
        var back: CGFloat = 0

        /// Smaller and higher the further back, from the middle of its top edge.
        var transform: CATransform3D {
            let scale = 1 - PlayerSleeves.smaller * back
            return CATransform3DScale(CATransform3DMakeTranslation(0, PlayerSleeves.step * back - y, 0), scale, scale, 1)
        }
        /// In the shade of the ones in front.
        var shade: Double {
            let back = Double(max(0, back))
            return back <= 1 ? back * PlayerSleeves.shade : PlayerSleeves.shade + 0.16 * (back - 1)
        }
    }

    enum Curve {
        case spring(response: Double, damping: Double)
        case timing(CAMediaTimingFunction, Double)
    }

    /// A card, or a cover standing behind it, in its own layer.
    final class Item {
        let song: String
        let layer = CALayer()
        fileprivate let shade = CALayer(), picture = CALayer()
        fileprivate(set) var place = Place()
        fileprivate(set) var opacity: Float = 1

        fileprivate init(song: String) { self.song = song }
    }

    private(set) var items: [Item] = []
    private let root = CALayer()
    private static let radius = DesktopPlayerView.radius

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = root
        wantsLayer = true
        root.isHidden = true
        root.actions = ["hidden": NSNull(), "opacity": NSNull(), "sublayers": NSNull()]
    }
    required init?(coder: NSCoder) { nil }

    /// Clicks are the player's.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }
    var isOpen: Bool { !root.isHidden }

    /// How far up a card is out of sight, foot, shadow and all.
    var above: CGFloat {
        DesktopPlayerView.cardTop(panelHeight: bounds.height) + DesktopPlayerView.height + 70
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Coming and going

    /// A song's whole card. `z`: over those with less.
    func card(_ face: PlayerFace, at place: Place, z: CGFloat, opacity: Float = 1) -> Item {
        let item = Item(song: face.song), size = CGSize(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
        still {
            seat(item, size: size, z: z)
            if let shadow = PlayerSwipeShadow.picture(scale: scale) {
                let under = CALayer(), out = PlayerSwipeShadow.out
                under.contents = shadow
                under.frame = CGRect(origin: .zero, size: size).insetBy(dx: -out, dy: -out)
                item.layer.addSublayer(under)
            }
            item.picture.contents = face.picture
            item.picture.frame = CGRect(origin: .zero, size: size)
            item.layer.addSublayer(item.picture)
            cover(item, CGRect(origin: .zero, size: size))
            set(item, place, opacity: opacity)
        }
        return item
    }

    /// The card's cover has come: over it, wherever the card is by now.
    func dress(_ item: Item, in face: PlayerFace) {
        let fade = CABasicAnimation(keyPath: "contents")
        fade.fromValue = item.picture.contents; fade.toValue = face.picture; fade.duration = 0.22
        still { item.picture.contents = face.picture }
        item.picture.add(fade, forKey: "cover")
    }

    /// The cover of a song to come, as `PlayerSleeves` has it.
    func sleeve(_ sleeve: CGImage, of song: String, at place: Place, z: CGFloat, opacity: Float = 1) -> Item {
        let item = Item(song: song), side = DesktopPlayerView.width, out = PlayerFace.sleeveOut
        still {
            seat(item, size: CGSize(width: side, height: DesktopPlayerView.height), z: z)
            let square = CGRect(x: 0, y: DesktopPlayerView.height - side, width: side, height: side)
            item.picture.contents = sleeve
            item.picture.frame = square.insetBy(dx: -out, dy: -out)
            item.layer.addSublayer(item.picture)
            cover(item, square)
            set(item, place, opacity: opacity)
        }
        return item
    }

    /// Every card hangs from the middle of its top edge.
    private func seat(_ item: Item, size: CGSize, z: CGFloat) {
        if !isOpen { root.removeAnimation(forKey: "fade"); root.opacity = 1; root.isHidden = false }
        item.layer.bounds = CGRect(origin: .zero, size: size)
        item.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        item.layer.position = CGPoint(x: bounds.midX, y: bounds.height - DesktopPlayerView.cardTop(panelHeight: bounds.height))
        item.layer.zPosition = z
        root.addSublayer(item.layer)
        items.append(item)
    }

    private func cover(_ item: Item, _ frame: CGRect) {
        item.shade.frame = frame
        item.shade.backgroundColor = .black
        item.shade.cornerRadius = Self.radius
        item.shade.cornerCurve = .continuous
        item.shade.zPosition = 1
        item.layer.addSublayer(item.shade)
    }

    func remove(_ item: Item, after wait: Double = 0) {
        items.removeAll { $0 === item }
        if wait <= 0 { still { item.layer.removeFromSuperlayer() }; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [layer = item.layer] in layer.removeFromSuperlayer() }
    }

    /// Everything off, at once or fading as the player's own card shows.
    func close(fading: Double = 0) {
        let leaving = items.map(\.layer)
        items = []
        guard fading > 0, isOpen else {
            still { leaving.forEach { $0.removeFromSuperlayer() }; root.isHidden = true }
            return
        }
        for layer in leaving {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
            fade.toValue = 0; fade.duration = fading; fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            still { layer.opacity = 0 }
            layer.add(fade, forKey: "fade")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + fading + 0.03) { [weak self] in
            leaving.forEach { $0.removeFromSuperlayer() }
            guard let self, self.items.isEmpty else { return }
            self.still { self.root.isHidden = true }
        }
    }

    // MARK: Moving

    /// Put there, under the fingers.
    func set(_ item: Item, _ place: Place, opacity: Float = 1) {
        still {
            item.layer.removeAllAnimations(); item.shade.removeAllAnimations()
            item.layer.transform = place.transform
            item.layer.opacity = opacity
            item.shade.opacity = Float(place.shade)
        }
        item.place = place; item.opacity = opacity
    }

    /// Sent there, from wherever it is on screen. macOS runs it from here.
    func send(_ item: Item, to place: Place, opacity: Float = 1, _ curve: Curve) {
        func animation(_ path: String) -> CABasicAnimation {
            switch curve {
            case .spring(let response, let damping):
                let spring = CASpringAnimation(keyPath: path), quick = 2 * Double.pi / response
                spring.mass = 1; spring.stiffness = quick * quick; spring.damping = 2 * damping * quick
                spring.duration = spring.settlingDuration
                return spring
            case .timing(let function, let duration):
                let move = CABasicAnimation(keyPath: path)
                move.timingFunction = function; move.duration = duration
                return move
            }
        }
        let seen = item.layer.presentation(), dim = item.shade.presentation()
        let move = animation("transform"), shade = animation("opacity"), fade = animation("opacity")
        move.fromValue = NSValue(caTransform3D: seen?.transform ?? item.layer.transform)
        move.toValue = NSValue(caTransform3D: place.transform)
        shade.fromValue = dim?.opacity ?? item.shade.opacity; shade.toValue = Float(place.shade)
        fade.fromValue = seen?.opacity ?? item.layer.opacity; fade.toValue = opacity
        still {
            item.layer.transform = place.transform
            item.layer.opacity = opacity
            item.shade.opacity = Float(place.shade)
        }
        item.layer.add(move, forKey: "move")
        item.shade.add(shade, forKey: "shade")
        if item.layer.opacity != seen?.opacity { item.layer.add(fade, forKey: "show") }
        item.place = place; item.opacity = opacity
    }

    /// Where a card is on screen now, on its way or not.
    func seen(_ item: Item) -> Place {
        guard let now = item.layer.presentation()?.transform else { return item.place }
        let back = (1 - now.m11) / PlayerSleeves.smaller
        return Place(y: PlayerSleeves.step * back - now.m42, back: back)
    }
}

/// The shadow every card casts, once for each scale.
@MainActor
enum PlayerSwipeShadow {
    private static var made: [CGFloat: CGImage] = [:]
    /// How far it reaches past the card.
    static let out: CGFloat = 80

    static func picture(scale: CGFloat) -> CGImage? {
        if let picture = made[scale] { return picture }
        typealias Shadow = LunalyrDesign.Player.Shadow
        let renderer = ImageRenderer(content: RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous).fill(.black)
            .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
            .shadow(color: Shadow.cardColor, radius: Shadow.cardRadius, y: Shadow.cardY)
            .padding(out)
            // (Only the shadow: a card with a clear corner shows none of this.)
            .overlay { RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous).inset(by: 1).padding(out).blendMode(.destinationOut) }
            .compositingGroup())
        renderer.scale = scale
        made[scale] = renderer.cgImage
        return made[scale]
    }
}
