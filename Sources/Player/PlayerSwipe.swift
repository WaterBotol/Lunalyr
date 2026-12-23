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
        /// How far the card this swipe brings has come (0...1): the next
        /// song's forward from behind, the last one's down from above.
        var reach: CGFloat = 0
    }
    @Published private(set) var pose = Pose()
    /// The card this swipe brings, where it is known, and which way.
    struct Coming: Equatable {
        var face: PlayerFace
        var forward: Bool
    }
    @Published private(set) var coming: Coming?
    /// The new song's card, lying over the player's own until that has
    /// caught up with it.
    @Published private(set) var standIn: PlayerFace?
    /// The covers behind stay as they are from the first touch until the
    /// next card covers them: the one waiting there is the one that comes.
    @Published private(set) var holdsSleeves = false
    /// The card that drew back is the first of the songs to come now.
    @Published private(set) var stepsBack = false
    private(set) var display: CGDirectDisplayID?
    private var reader = PlayerSwipeReader()
    /// The way the card has been sent, until the next song is on it.
    private var sent: (forward: Bool, at: TimeInterval)?
    private var arrival: Task<Void, Never>?
    private var clearing: Task<Void, Never>?
    private var ticked = false
    /// The card a swipe either way would bring (`PlayerFaces`), by display.
    var brings: [CGDirectDisplayID: (_ forward: Bool) -> PlayerFace?] = [:]

    /// Something of a swipe is still moving.
    var isMoving: Bool { pose != Pose() || sent != nil || standIn != nil }

    /// The card gone, and how long the next song is waited for: a restarted
    /// song, or the last in the queue, comes back as it was.
    static let gone = 0.26, patience = 0.75
    /// The card brought is home this long after it was let go, and the
    /// player's own has this long to come up to it once its song changes
    /// (its cover fades in), or this long in all.
    static let lands = 0.42, settles = 0.45, waits = 2.5
    /// How far the fingers go for the next card to be all the way forward.
    static let span: CGFloat = 420, drop: CGFloat = 300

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
            // Caught on its way in: it is there, and the next swipe starts
            // from it.
            if sent != nil, coming != nil { land() }
            arrival?.cancel(); sent = nil; ticked = false
            if display != displayID { pose = Pose(); standIn = nil }
            coming = nil; stepsBack = false
            holdsSleeves = true
            display = displayID
        }
        let way: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        switch reader.read(up: event.scrollingDeltaY * way, across: event.scrollingDeltaX, at: event.timestamp, began: began,
                           ended: event.phase.contains(.ended), cancelled: event.phase.contains(.cancelled), rolling: event.momentumPhase != []) {
        case .moved(let up):
            if up != 0, coming?.forward != (up > 0) {
                coming = brings[displayID]?(up > 0).map { Coming(face: $0, forward: up > 0) }
            }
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

    /// The card under the fingers. Up, it is in them, a point for a point,
    /// and the next one comes forward as it leaves. Down, it draws back among
    /// the songs to come, to make way for the song before, which comes down
    /// over it.
    static func held(_ up: CGFloat) -> Pose {
        up < 0 ? Pose(behind: -up / (-up + 90), reach: min(1, -up / drop)) : Pose(y: -up, reach: min(1, up / span))
    }

    private func rest() {
        holdsSleeves = false
        guard pose != Pose() else { coming = nil; return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) { pose = Pose() }
        arrival?.cancel()
        arrival = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            self?.coming = nil
        }
    }

    private func send(forward: Bool, pace: CGFloat, on displayID: CGDirectDisplayID) {
        sent = (forward, ProcessInfo.processInfo.systemUptime)
        clearing?.cancel()
        if forward {
            // Off the top at the pace it was let go at.
            let way = max(CGFloat(CGDisplayPixelsHigh(displayID)), 900) + pose.y
            let lasts = min(0.34, max(Self.gone, Double(way / max(pace, 1)))), slope = min(2.2, max(0.5, pace * CGFloat(lasts) / way))
            withAnimation(.timingCurve(0.3, 0.3 * slope, 0.7, 1, duration: lasts)) { pose.y -= way }
        } else {
            withAnimation(.easeOut(duration: 0.2)) { pose.behind = 1 }
        }
        if let coming, coming.forward == forward {
            // (No faster than the eye can follow, and no bounce: a card laid down.)
            withAnimation(.spring(response: forward ? 0.36 : 0.40, dampingFraction: 0.92)) { pose.reach = 1 }
            PlayerKeyboard.shared.skip(forward: forward, on: displayID)
            arrival?.cancel()
            arrival = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.lands * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.land()
            }
        } else {
            coming = nil
            PlayerKeyboard.shared.skip(forward: forward, on: displayID)
            arrive(after: Self.patience)
        }
    }

    /// The card brought is in its place: the player's own is put back under
    /// it, out of sight, and what was behind steps up.
    private func land() {
        guard let coming else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            standIn = coming.face
            pose = Pose()
            stepsBack = !coming.forward
            self.coming = nil
            sent = nil
            if coming.forward { holdsSleeves = false }
        }
        clear(after: Self.waits)
    }

    /// Takes the new song's card off the player's own, which shows the same by then.
    private func clear(after wait: Double) {
        clearing?.cancel()
        clearing = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.18)) { self.standIn = nil }
            guard self.sent == nil, self.pose == Pose() else { return }
            self.holdsSleeves = false
            self.stepsBack = false
        }
    }

    /// The song on the player has changed, or its cover: the card comes in
    /// with it, once the last one is out of the way.
    func songChanged(on displayID: CGDirectDisplayID) {
        guard display == displayID else { return }
        if coming != nil || standIn != nil {
            let left = sent.map { max(0, Self.lands - (ProcessInfo.processInfo.systemUptime - $0.at)) } ?? 0
            clear(after: left + Self.settles)
            return
        }
        guard let sent else { return }
        arrive(after: max(0, Self.gone - (ProcessInfo.processInfo.systemUptime - sent.at)))
    }

    private func arrive(after wait: Double) {
        arrival?.cancel()
        arrival = Task { @MainActor [weak self] in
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
    /// The song on the card, and its cover.
    let song: String
    var cover: ObjectIdentifier? = nil
    /// Whether the songs to come stand behind it.
    let stacked: Bool
    let on: Bool
    @ObservedObject private var swipe = PlayerSwipe.shared
    @Environment(\.playerStyle) private var style

    func body(content: Content) -> some View {
        let mine = on && swipe.display == displayID, pose = mine ? swipe.pose : .init(), behind = pose.behind
        content
            // (Glass shows what is under it: never two cards at once.)
            .opacity(style == .glass && mine && swipe.standIn != nil ? 0 : 1)
            .overlay { if mine, let face = swipe.standIn { PlayerFacePicture(face: face, lies: false).transition(.opacity) } }
            // In the shade of the one in front, as they are.
            .overlay {
                if behind > 0 {
                    style.shape.fill(.black.opacity(PlayerSleeves.shade * Double(behind)))
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(1 - PlayerSleeves.smaller * behind, anchor: .top)
            // (With none behind it, it fades as it goes back.)
            .opacity(stacked ? pose.opacity : pose.opacity * Double(1 - behind))
            .offset(y: pose.y - PlayerSleeves.step * behind)
            // The song before, coming down over it from the top of the screen.
            .overlay(alignment: .top) {
                if mine, let coming = swipe.coming, !coming.forward {
                    PlayerFacePicture(face: coming.face)
                        .shadow(color: style != .standard ? .clear : LunalyrDesign.Player.Shadow.cardColor, radius: LunalyrDesign.Player.Shadow.cardRadius, y: LunalyrDesign.Player.Shadow.cardY)
                        .offset(y: -Self.above * (1 - pose.reach))
                }
            }
            .onChange(of: song) { _, _ in if on { swipe.songChanged(on: displayID) } }
            .onChange(of: cover) { _, _ in if on { swipe.songChanged(on: displayID) } }
    }

    /// How far up the song before starts: its foot is still out of sight.
    private static let above: CGFloat = 1100
}

/// The songs to come behind the card, held as they are while it is swiped.
struct PlayerSwipeSleeves: View {
    let items: [PlayerQueueItem]
    /// The song playing, as the queue has it.
    var playing: PlayerQueueItem? = nil
    let covers: [String: NSImage]?
    let displayID: CGDirectDisplayID
    let reduceMotion: Bool
    @ObservedObject private var swipe = PlayerSwipe.shared
    @State private var kept: (items: [PlayerQueueItem], playing: PlayerQueueItem?)?

    var body: some View {
        let mine = swipe.display == displayID && !reduceMotion, holds = swipe.holdsSleeves && mine
        let coming = mine ? swipe.coming.flatMap { $0.forward ? $0.face : nil } : nil
        // The card that drew back stands first, the others a step further.
        let shown = kept.map { held in
            mine && swipe.stepsBack ? Array(([held.playing].compactMap { $0 } + held.items).prefix(PlayerSleeves.shown)) : held.items
        } ?? items
        PlayerSleeves(items: shown, covers: covers, face: coming, reach: coming == nil ? 0 : swipe.pose.reach)
            .animation(mine && swipe.stepsBack ? nil : LunalyrDesign.Motion.animation(LunalyrDesign.Motion.emphasised, reduceMotion: reduceMotion), value: shown)
            .onChange(of: holds) { _, holds in kept = holds ? (items, playing) : nil }
    }
}

/// What lies under a card that is not the standard one: the rest of the book,
/// or the glass's shadow. It goes with the card.
struct PlayerSwipeGround: View {
    let displayID: CGDirectDisplayID
    let palette: ArtworkPalette
    let height: CGFloat
    let on: Bool
    @ObservedObject private var swipe = PlayerSwipe.shared
    @Environment(\.playerStyle) private var style

    var body: some View {
        let pose = on && swipe.display == displayID ? swipe.pose : .init()
        Group {
            if style == .book { PlayerBookBody(palette: palette) } else { PlayerGlassShadow() }
        }
        .frame(width: DesktopPlayerView.width, height: height)
        .scaleEffect(1 - PlayerSleeves.smaller * pose.behind, anchor: .top)
        .opacity(pose.opacity * Double(1 - pose.behind))
        .offset(y: pose.y - PlayerSleeves.step * pose.behind)
    }
}
