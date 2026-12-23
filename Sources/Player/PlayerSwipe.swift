import AppKit
import SwiftUI

/// Two fingers up on the desktop player for the next song, down for the
/// last one. One swipe is one song however long it is, and what the trackpad
/// rolls on with after the fingers have left it counts for nothing.
struct PlayerSwipeReader {
    /// How far the fingers travel for a song, in points.
    static let far: CGFloat = 55

    enum Step: Equatable { case moved(CGFloat), skip(forward: Bool), ended, ignored }

    private var x: CGFloat = 0, y: CGFloat = 0
    private var following = false, done = false

    /// `up` is how far the fingers have moved up the trackpad since the last
    /// event, whichever way the user has scrolling set.
    mutating func read(up: CGFloat, across: CGFloat, began: Bool, ended: Bool, rolling: Bool) -> Step {
        guard !rolling else { return .ignored }
        if began { x = 0; y = 0; following = true; done = false }
        guard following else { return .ignored }
        if ended { following = false; return .ended }
        x += across; y += up
        guard !done else { return .ignored }
        if abs(y) >= Self.far, abs(y) > abs(x) * 1.5 {
            done = true
            return .skip(forward: y > 0)
        }
        return .moved(y)
    }
}

/// The swipes on every display's player, and how far its card gives to one.
@MainActor
final class PlayerSwipe: ObservableObject {
    static let shared = PlayerSwipe()
    /// The card leans after the fingers by this much (points, down).
    @Published private(set) var lean: CGFloat = 0
    private(set) var display: CGDirectDisplayID?
    private var reader = PlayerSwipeReader()

    /// True when the scroll was the player's; a list open in the card keeps
    /// its own scrolling.
    func take(_ event: NSEvent, on displayID: CGDirectDisplayID) -> Bool {
        // A mouse's wheel has no beginning and no end: not a swipe.
        guard event.hasPreciseScrollingDeltas, event.phase != [] || event.momentumPhase != [],
              PlayerKeyboard.shared.takesSwipes(on: displayID) else {
            settle()
            return false
        }
        display = displayID
        let way: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        switch reader.read(up: event.scrollingDeltaY * way, across: event.scrollingDeltaX, began: event.phase.contains(.began),
                           ended: !event.phase.isDisjoint(with: [.ended, .cancelled]), rolling: event.momentumPhase != []) {
        case .moved(let up): lean = -Self.give(up)
        case .skip(let forward):
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            PlayerKeyboard.shared.skip(forward: forward, on: displayID)
            settle()
        case .ended: settle()
        case .ignored: break
        }
        return true
    }

    /// The card holds back more the further it is pulled.
    static func give(_ up: CGFloat) -> CGFloat { 16 * up / (abs(up) + 40) }

    private func settle() {
        guard lean != 0 else { return }
        withAnimation(LunalyrDesign.Motion.standard) { lean = 0 }
    }
}

/// The card moved after a swipe on its display.
struct PlayerSwipeLean: ViewModifier {
    let displayID: CGDirectDisplayID
    let on: Bool
    @ObservedObject private var swipe = PlayerSwipe.shared

    func body(content: Content) -> some View {
        content.offset(y: on && swipe.display == displayID ? swipe.lean : 0)
    }
}
