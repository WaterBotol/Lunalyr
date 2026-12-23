import AppKit
import SwiftUI

/// Two fingers up on the desktop player for the next song, down for the
/// last one, as cards are thrown out of the iPhone's app switcher: the card
/// goes with the fingers, and whether it goes for good is settled as they
/// let go, by how far it has come and how fast it is going.
struct PlayerSwipeReader {
    /// How far the card is, or is on its way to, for a song (points).
    static let far: CGFloat = 90
    /// A throw carries it on for this long at the pace it has.
    static let carry = 0.14

    enum Step: Equatable {
        /// The fingers have moved this far up.
        case moved(CGFloat)
        /// They have let go: a throw (points a second), or nil to go back.
        case thrown(CGFloat?)
        case ignored
    }

    private var x: CGFloat = 0, y: CGFloat = 0, pace: CGFloat = 0
    private var last: TimeInterval = 0
    private var following = false
    /// Which way the swipe goes, once it has gone far enough to say.
    private var upright: Bool?

    /// `up` is how far the fingers have moved up the trackpad since the last
    /// event, whichever way the user has scrolling set.
    mutating func read(up: CGFloat, across: CGFloat, at time: TimeInterval, began: Bool = false, ended: Bool = false,
                       cancelled: Bool = false, rolling: Bool = false) -> Step {
        // What the trackpad rolls on with after the fingers have left it.
        guard !rolling else { return .ignored }
        if began { self = .init(); following = true; last = time }
        guard following else { return .ignored }
        if ended || cancelled {
            following = false
            // Held still before letting go, it is not thrown.
            let pace = time - last > 0.09 ? 0 : self.pace, going = y + pace * Self.carry
            guard upright == true, !cancelled, abs(going) >= Self.far, abs(y) > 16, (going > 0) == (y > 0) else { return .thrown(nil) }
            return .thrown(y > 0 ? max(pace, 1) : min(pace, -1))
        }
        x += across; y += up
        let gone = max(time - last, 1.0 / 240)
        pace += (up / CGFloat(gone) - pace) * CGFloat(1 - exp(-gone / 0.035))
        last = time
        if upright == nil, max(abs(x), abs(y)) > 5 { upright = abs(y) > abs(x) }
        return upright == true ? .moved(y) : .ignored
    }
}

/// The swipes on every display's player, and where they have its card.
@MainActor
final class PlayerSwipe: ObservableObject {
    static let shared = PlayerSwipe()

    struct Pose: Equatable {
        /// Down from its place, in points.
        var y: CGFloat = 0
        /// How far back among the songs to come: 1 is the first of them.
        var behind: CGFloat = 0
        var opacity = 1.0
    }
    @Published private(set) var pose = Pose()
    /// The covers behind stay as they are from the first touch until the
    /// next card covers them: the one waiting there is the one that comes.
    @Published private(set) var holdsSleeves = false
    private(set) var display: CGDirectDisplayID?
    private var reader = PlayerSwipeReader()
    /// The way the card has been sent, until the next song is on it.
    private var sent: (forward: Bool, at: TimeInterval)?
    private var coming: Task<Void, Never>?
    private var ticked = false

    /// The card gone, and how long the next song is waited for: a restarted
    /// song, or the last in the queue, comes back as it was.
    static let gone = 0.26, patience = 0.75

    /// True when the scroll was the player's; a list open in the card keeps
    /// its own scrolling.
    func take(_ event: NSEvent, on displayID: CGDirectDisplayID) -> Bool {
        // A mouse's wheel has no beginning and no end: not a swipe.
        guard event.hasPreciseScrollingDeltas, event.phase != [] || event.momentumPhase != [],
              PlayerKeyboard.shared.takesSwipes(on: displayID) else {
            if sent == nil { rest() }
            return false
        }
        let began = event.phase.contains(.began)
        if began {
            // Caught on its way in: the next swipe starts from there.
            coming?.cancel(); sent = nil; ticked = false
            if display != displayID { pose = Pose() }
            holdsSleeves = true
            display = displayID
        }
        let way: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        switch reader.read(up: event.scrollingDeltaY * way, across: event.scrollingDeltaX, at: event.timestamp, began: began,
                           ended: event.phase.contains(.ended), cancelled: event.phase.contains(.cancelled), rolling: event.momentumPhase != []) {
        case .moved(let up):
            pose = Self.held(up)
            // A tick as it comes far enough to go.
            if (abs(up) >= PlayerSwipeReader.far) != ticked {
                ticked.toggle()
                if ticked { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            }
        case .thrown(let pace?): send(forward: pace > 0, pace: abs(pace), on: displayID)
        case .thrown(nil): rest()
        case .ignored: break
        }
        return true
    }

    /// The card under the fingers. Up, it is in them, a point for a point.
    /// Down, it draws back among the songs to come, to make way for the
    /// song before, which comes down over it.
    static func held(_ up: CGFloat) -> Pose {
        up < 0 ? Pose(behind: -up / (-up + 90)) : Pose(y: -up)
    }

    private func rest() {
        holdsSleeves = false
        guard pose != Pose() else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) { pose = Pose() }
    }

    private func send(forward: Bool, pace: CGFloat, on displayID: CGDirectDisplayID) {
        sent = (forward, ProcessInfo.processInfo.systemUptime)
        if forward {
            // Off the top at the pace it was let go at.
            let way = max(CGFloat(CGDisplayPixelsHigh(displayID)), 900) + pose.y
            let lasts = min(0.34, max(Self.gone, Double(way / max(pace, 1)))), slope = min(2.2, max(0.5, pace * CGFloat(lasts) / way))
            withAnimation(.timingCurve(0.3, 0.3 * slope, 0.7, 1, duration: lasts)) { pose.y -= way }
        } else {
            withAnimation(.easeOut(duration: 0.2)) { pose = Pose(behind: 1) }
        }
        PlayerKeyboard.shared.skip(forward: forward, on: displayID)
        arrive(after: Self.patience)
    }

    /// The song on the player has changed: the card comes in with it, once
    /// the last one is out of the way.
    func songChanged(on displayID: CGDirectDisplayID) {
        guard let sent, display == displayID else { return }
        arrive(after: max(0, Self.gone - (ProcessInfo.processInfo.systemUptime - sent.at)))
    }

    private func arrive(after wait: Double) {
        coming?.cancel()
        coming = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self, let sent = self.sent, let display = self.display else { return }
            // The next song from behind where the last one was, the song
            // before back down from where it was thrown.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                self.pose = sent.forward ? Pose(behind: 1, opacity: 0) : Pose(y: -max(CGFloat(CGDisplayPixelsHigh(display)), 900) * 0.7)
                // (The one that drew back is the first of them now.)
                if !sent.forward { self.holdsSleeves = false }
            }
            try? await Task.sleep(nanoseconds: 17_000_000)
            guard !Task.isCancelled else { return }
            self.sent = nil
            withAnimation(.easeOut(duration: 0.12)) { self.pose.opacity = 1 }
            withAnimation(.spring(response: sent.forward ? 0.4 : 0.46, dampingFraction: 0.82)) { self.pose.y = 0; self.pose.behind = 0 }
            guard sent.forward else { return }
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            self.holdsSleeves = false
        }
    }
}

/// The card where the swipes on its display have it. What is behind it (the
/// songs to come) stays.
struct PlayerSwipeCard: ViewModifier {
    let displayID: CGDirectDisplayID
    /// The song on the card.
    let song: String
    /// Whether the songs to come stand behind it.
    let stacked: Bool
    let on: Bool
    @ObservedObject private var swipe = PlayerSwipe.shared

    func body(content: Content) -> some View {
        let pose = on && swipe.display == displayID ? swipe.pose : .init(), behind = pose.behind
        content
            // In the shade of the one in front, as they are.
            .overlay {
                if behind > 0 {
                    RoundedRectangle(cornerRadius: DesktopPlayerView.radius, style: .continuous).fill(.black.opacity(PlayerSleeves.shade * Double(behind)))
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(1 - PlayerSleeves.smaller * behind, anchor: .top)
            // (With none behind it, it fades as it goes back.)
            .opacity(stacked ? pose.opacity : pose.opacity * Double(1 - behind))
            .offset(y: pose.y - PlayerSleeves.step * behind)
            .onChange(of: song) { _, _ in if on { swipe.songChanged(on: displayID) } }
    }
}

/// The songs to come behind the card, held as they are while it is swiped.
struct PlayerSwipeSleeves: View {
    let items: [PlayerQueueItem]
    let covers: [String: NSImage]?
    let displayID: CGDirectDisplayID
    let reduceMotion: Bool
    @ObservedObject private var swipe = PlayerSwipe.shared
    @State private var kept: [PlayerQueueItem]?

    var body: some View {
        let holds = swipe.holdsSleeves && swipe.display == displayID && !reduceMotion
        PlayerSleeves(items: kept ?? items, covers: covers)
            .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.emphasised, reduceMotion: reduceMotion), value: kept ?? items)
            .onChange(of: holds) { _, holds in kept = holds ? items : nil }
    }
}
