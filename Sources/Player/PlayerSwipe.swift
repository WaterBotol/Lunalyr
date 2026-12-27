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
    private(set) var following = false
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
        // (Sideways is not for good: a thumb's first few points often are.)
        if upright != true, max(abs(x), abs(y)) > 5 { upright = abs(y) > abs(x) * (upright == nil ? 1 : 1.5) }
        return upright == true ? .moved(y) : .ignored
    }
}

/// The swipes on every display's player, and every other song change while a
/// player shows (the owner, 25 Dec 2026: "play the swipe up/down animation
/// just whenever song is skipped/previoused and player is visible"): up and
/// off for the next song, down from above for the one before. What moves are
/// whole cards, pictures on the display's `PlayerSwipeStage`; the player's
/// own waits under them until it shows the new song, cover and all.
@MainActor
final class PlayerSwipe: ObservableObject {
    static let shared = PlayerSwipe()

    struct Pose: Equatable {
        /// Down from its place, in points.
        var y: CGFloat = 0
        /// How far back among the songs to come: 1 is the first of them.
        var behind: CGFloat = 0
        /// How far the card this swipe brings has come (0...1): the next
        /// song's forward from behind, the last one's down from above.
        var reach: CGFloat = 0
    }
    /// The card a swipe brings, and which way.
    struct Coming: Equatable {
        var face: PlayerFace
        var forward: Bool
    }
    /// What a display's player says of its songs.
    struct Player {
        /// The song on it, the ones after it as far as their order is known,
        /// and the one before.
        var current: String
        var ahead: [PlayerFaces.Song]
        var before: PlayerFaces.Song?
        /// It is up, with a song on it and no list open.
        var takes: () -> Bool
        /// A song's whole card, and the player's own as it is now.
        var face: (PlayerFaces.Song) -> PlayerFace?
        /// A song's cover, standing behind the card.
        var sleeve: @MainActor (PlayerFaces.Song) -> CGImage? = { PlayerFaces.shared.face($0.key)?.sleeve }
        var picture: () -> PlayerFace?
    }
    var players: [CGDirectDisplayID: Player] = [:]
    var stages: [CGDirectDisplayID: PlayerSwipeStage] = [:]

    /// How far the song on each player had got when last seen: the card it
    /// leaves on says so.
    var elapsed: [CGDirectDisplayID: (song: String, elapsed: Double)] = [:]

    /// The display whose own card is out of sight under the ones that move.
    @Published private(set) var covered: CGDirectDisplayID?
    private(set) var pose = Pose()
    private(set) var coming: Coming?
    /// The card in front: the one leaving while it is under the fingers, the
    /// new one from the moment it is on its way.
    private(set) var front: PlayerFace?
    private(set) var isHeld = false
    private(set) var display: CGDirectDisplayID?

    private var reader = PlayerSwipeReader()
    private var ticked = false
    private var frontItem: PlayerSwipeStage.Item?, comingItem: PlayerSwipeStage.Item?
    /// What stands behind, the nearest first.
    private var sleeves: [PlayerSwipeStage.Item] = []
    /// Where the front card was as the fingers came down on it, and when.
    private var caught: (place: PlayerSwipeStage.Place, at: TimeInterval)?
    /// Sent away with nothing known to bring: which way.
    private var awaited: Bool?
    /// A song that has come on and whose cover has not.
    private var pending: (song: String, forward: Bool, made: () -> PlayerFace?)?
    /// A song that came on while the fingers held another's card.
    private var missed: (song: String, made: () -> PlayerFace?)?
    /// How to make the card brought again: its cover may come after it.
    private var remake: (song: String, made: () -> PlayerFace?)?
    /// The song whose card left last.
    private var left: String?
    /// A card has come on under fingers that were already moving.
    private var joins = false
    /// The gesture under way began in a list, which keeps it.
    private var elsewhere = false
    /// Songs gone by before the player got to them: it may still say so.
    private var passed: Set<String> = []
    /// What each player last showed, and since when it has shown it whole.
    private var shows: [CGDirectDisplayID: (song: String, whole: TimeInterval?)] = [:]
    private var landing: TimeInterval = 0
    /// The last skip asked for in Lunalyr, and whether it is being sent now.
    private var asked: (forward: Bool, at: TimeInterval)?
    private var sending = false
    private var later: Task<Void, Never>?

    /// Something of a swipe is on screen.
    var isMoving: Bool { covered != nil }

    /// The card gone, and how long the next song is waited for: a restarted
    /// song, or the last in the queue, comes back as it was.
    static let gone = 0.26, patience = 0.75
    /// The card brought is home this long after it was let go, and the
    /// player's own has this long to come up to it once it shows its song
    /// whole (its cover fades in), or this long in all.
    static let lands = 0.42, settles = 0.45, waits = 2.5
    /// How long a new song's cover is waited for before its card comes without.
    /// (Not as long where no card is left standing: it comes, and its cover
    /// follows.)
    static let forCover = 0.9, forCoverAlone = 0.25
    /// How far the fingers go for the next card to be all the way forward.
    static let span: CGFloat = 420, drop: CGFloat = 300
    /// The pace of a card nobody threw (points a second).
    static let own: CGFloat = 1700

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var stage: PlayerSwipeStage? { display.flatMap { stages[$0] } }
    private var player: Player? { display.flatMap { players[$0] } }

    // MARK: The fingers

    /// True when the scroll was the player's; a list open in the card keeps
    /// its own scrolling.
    func take(_ event: NSEvent, on displayID: CGDirectDisplayID) -> Bool {
        // A mouse's wheel has no beginning and no end: not a swipe.
        guard event.hasPreciseScrollingDeltas, event.phase != [] || event.momentumPhase != [],
              PlayerKeyboard.shared.takesSwipes(on: displayID) else {
            if event.phase != [] { elsewhere = event.phase.contains(.began) || event.phase.contains(.changed) }
            if isHeld { reader = .init(); rest() }
            return false
        }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { elsewhere = false }
        // Its beginning may have gone to the desktop, the player not up yet.
        let began = event.phase.contains(.began) || (event.phase.contains(.changed) && !reader.following && !elsewhere)
        if began {
            if display != displayID { close(); display = displayID }
            ticked = false; isHeld = true; pose = Pose(); joins = false
            // Caught on its way in, a card is taken from where it is. (With
            // none there, the one awaited still comes, under the fingers.)
            if let frontItem, let stage {
                later?.cancel()
                if let pending { missed = (pending.song, pending.made) }
                pending = nil
                caught = (stage.seen(frontItem), now)
            } else { caught = nil }
        }
        let way: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        switch reader.read(up: event.scrollingDeltaY * way, across: event.scrollingDeltaX, at: event.timestamp, began: began,
                           ended: event.phase.contains(.ended), cancelled: event.phase.contains(.cancelled), rolling: event.momentumPhase != []) {
        case .moved(let up):
            // (Not the card that left a moment ago, its place empty still.)
            if frontItem == nil, up != 0, awaited == nil { open(displayID, player?.picture()) }
            if frontItem != nil, up != 0, coming?.forward != (up > 0) || coming == nil { bring(forward: up > 0) }
            pose = Self.held(up)
            hold()
            // A tick as it comes far enough to go.
            if (abs(up) >= PlayerSwipeReader.far) != ticked {
                ticked.toggle()
                if ticked { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            }
        case .thrown(let pace?):
            isHeld = false
            // (With no card known on that side, the song that comes on is
            // brought in from there all the same.)
            asked = (pace > 0, now)
            send(forward: pace > 0, pace: abs(pace))
            sending = true
            PlayerKeyboard.shared.skip(forward: pace > 0, on: displayID)
            sending = false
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

    private func hold() {
        guard let stage, let frontItem else { return }
        var place = PlayerSwipeStage.Place(y: pose.y, back: pose.behind)
        if joins {
            joins = false
            let seen = stage.seen(frontItem)
            caught = (.init(y: seen.y - place.y, back: seen.back - place.back), now)
        }
        if let caught {
            let left = CGFloat(exp(-(now - caught.at) / 0.07))
            place.y += caught.place.y * left; place.back += caught.place.back * left
        }
        stage.set(frontItem, place)
        let forward = coming?.forward ?? (pose.behind == 0)
        for (k, sleeve) in sleeves.enumerated() {
            let stepped: CGFloat = !forward ? pose.behind : coming == nil ? 0 : -pose.reach
            let back: CGFloat = CGFloat(k + 1) + stepped
            stage.set(sleeve, .init(back: back), opacity: Self.opacity(k, back, giving: forward && coming != nil ? pose.reach : 0))
        }
        guard let comingItem else { return }
        stage.set(comingItem, forward ? .init(back: 1 - pose.reach) : .init(y: -stage.above * (1 - pose.reach)))
    }

    /// The cover in front of the stack gives way to its song's whole card as
    /// that comes forward; one pushed off the back of the stack fades.
    private static func opacity(_ k: Int, _ back: CGFloat, giving reach: CGFloat) -> Float {
        let kept: CGFloat = min(1, max(0, CGFloat(PlayerSleeves.shown) + 1 - back))
        let given: CGFloat = k == 0 && reach > 0 ? max(0, 1 - reach / 0.12) : 1
        return Float(kept * given)
    }

    /// Let go too soon: everything goes back.
    private func rest() {
        isHeld = false; joins = false
        // (With no card there, the one awaited is on its way still.)
        guard let stage, let frontItem else { return }
        let home = PlayerSwipeStage.Curve.spring(response: 0.36, damping: 0.82)
        stage.send(frontItem, to: .init(), home)
        for (k, sleeve) in sleeves.enumerated() { stage.send(sleeve, to: .init(back: CGFloat(k + 1)), home) }
        if let comingItem, let coming { stage.send(comingItem, to: coming.forward ? .init(back: 1) : .init(y: -stage.above), opacity: coming.forward ? 0 : 1, home); stage.remove(comingItem, after: 0.5) }
        coming = nil; comingItem = nil; pose = Pose(); caught = nil
        landing = now + 0.38
        // The song changed by itself meanwhile.
        if let missed, missed.song != front?.song, !passed.contains(missed.song) {
            self.missed = nil
            if let face = PlayerFaces.shared.face(missed.song) ?? missed.made() { go(to: face, forward: way(to: missed.song), made: missed.made); return }
        }
        missed = nil
        if let remake { dresses(remake.song) }
        settle()
    }

    // MARK: Cards

    /// The stage up, with this card on it in the player's own place.
    private func open(_ displayID: CGDirectDisplayID, _ face: PlayerFace?) {
        if covered != nil, display != displayID { close() }
        guard let stage = stages[displayID], let face else { return }
        display = displayID
        front = face
        frontItem = stage.card(face, at: .init(), z: 0)
        passed = []
        stack(appearing: false)
        covered = displayID
    }

    /// The covers behind the front card, two of them where they are known.
    private func stack(appearing: Bool) {
        guard let stage, let frontItem, var song = front?.song else { return }
        for _ in sleeves {
            guard let next = neighbour(forward: true, of: song)?.key else { return }
            song = next
        }
        while sleeves.count < PlayerSleeves.shown, let next = neighbour(forward: true, of: song), let cover = player?.sleeve(next) {
            let k = CGFloat(sleeves.count), place = PlayerSwipeStage.Place(back: k + 1)
            let item = stage.sleeve(cover, of: next.key, at: place, z: frontItem.layer.zPosition - 0.25 - 0.5 * k, opacity: appearing ? 0 : 1)
            if appearing { stage.send(item, to: place, .timing(CAMediaTimingFunction(name: .easeOut), 0.3)) }
            sleeves.append(item)
            song = next.key
        }
    }

    /// The song after or before one, by the player's queue as it was last
    /// read: on a player that has not caught up, a few skips on from its own.
    private func neighbour(forward: Bool, of song: String) -> PlayerFaces.Song? {
        guard let player else { return nil }
        if song == player.current { return forward ? player.ahead.first : player.before }
        guard let at = player.ahead.firstIndex(where: { $0.key == song }) else {
            return forward && song == player.before?.key ? known(player.current) : nil
        }
        if forward { return at + 1 < player.ahead.count ? player.ahead[at + 1] : nil }
        return at > 0 ? player.ahead[at - 1] : known(player.current)
    }
    /// The player's own song by its key: its card is always made.
    private func known(_ key: String) -> PlayerFaces.Song? { PlayerFaces.shared.song(key) }

    /// The card on the way in from one side or the other, where its song is known.
    private func bring(forward: Bool) {
        if let comingItem { stage?.remove(comingItem) }
        coming = nil; comingItem = nil
        guard let song = front?.song, let next = neighbour(forward: forward, of: song), let player, let face = player.face(next) else { return }
        bring(face, forward: forward, made: { player.face(next) })
    }
    private func bring(_ face: PlayerFace, forward: Bool, made: @escaping () -> PlayerFace?) {
        guard let stage else { return }
        coming = Coming(face: face, forward: forward)
        remake = (face.song, made)
        let z = frontItem?.layer.zPosition ?? 0
        comingItem = stage.card(face, at: forward ? .init(back: 1) : .init(y: -stage.above), z: forward ? z - 0.5 : z + 1)
    }

    /// The front card on its way out and the one brought on its way in.
    private func send(forward: Bool, pace: CGFloat) {
        guard let stage, let out = frontItem else {
            // (The last card has left and none has come yet: two skips on.)
            if awaited != nil { awaited = forward; if pending == nil { waitsForSong() } }
            return
        }
        later?.cancel()
        landing = now + Self.lands
        caught = nil; missed = nil; joins = false
        if let song = front?.song { passed.insert(song); left = song }
        let spring = PlayerSwipeStage.Curve.spring(response: forward ? 0.36 : 0.40, damping: 0.92)
        let arriving = coming?.forward == forward ? comingItem : nil
        if arriving == nil, let comingItem { stage.remove(comingItem) }
        if forward {
            // Off the top at the pace it was let go at.
            let way = max(stage.bounds.height, 900) + pose.y
            let lasts: Double = min(0.34, max(Self.gone, Double(way / max(pace, 1))))
            let slope: CGFloat = min(2.2, max(0.5, pace * CGFloat(lasts) / max(way, 1)))
            stage.send(out, to: .init(y: pose.y - way), .timing(CAMediaTimingFunction(controlPoints: 0.3, Float(0.3 * slope), 0.7, 1), lasts))
            stage.remove(out, after: lasts + 0.05)
            if arriving != nil {
                // (Its cover gives way at once: it is the card that comes.)
                if let first = sleeves.first { stage.send(first, to: first.place, opacity: 0, .timing(CAMediaTimingFunction(name: .easeOut), 0.06)); stage.remove(first, after: 0.1); sleeves.removeFirst() }
                for (k, sleeve) in sleeves.enumerated() { stage.send(sleeve, to: .init(back: CGFloat(k + 1)), spring) }
            }
        } else {
            let back = PlayerSwipeStage.Curve.timing(CAMediaTimingFunction(name: .easeOut), 0.2)
            stage.send(out, to: .init(back: 1), back)
            sleeves.insert(out, at: 0)
            for (k, sleeve) in sleeves.enumerated().dropFirst() { stage.send(sleeve, to: .init(back: CGFloat(k + 1)), opacity: k < PlayerSleeves.shown ? 1 : 0, back) }
            for gone in sleeves.dropFirst(PlayerSleeves.shown) { stage.remove(gone, after: 0.3) }
            sleeves = Array(sleeves.prefix(PlayerSleeves.shown))
        }
        frontItem = arriving; front = arriving == nil ? nil : coming?.face
        comingItem = nil; coming = nil; pose = Pose()
        if let arriving {
            // (No faster than the eye can follow, and no bounce: a card laid down.)
            stage.send(arriving, to: .init(), spring)
            awaited = nil
            stack(appearing: true)
            if let remake { dresses(remake.song) }
            settle()
        } else {
            awaited = forward
            waitsForSong()
        }
    }

    /// Nothing comes of it: the card that left comes back as it is.
    private func waitsForSong() {
        wait(Self.patience) { [weak self] in self?.arrive(self?.player?.picture()) }
    }

    /// The new song's card, on a stage the last one has left.
    private func arrive(_ face: PlayerFace?, made: @escaping () -> PlayerFace? = { nil }) {
        guard let forward = awaited, let stage, let face else { close(fading: 0.18); return }
        // (The player says what comes from here: a song gone by may be next.)
        awaited = nil; pending = nil; passed = []
        let start: PlayerSwipeStage.Place = forward ? .init(back: 1) : .init(y: -stage.above)
        let item = stage.card(face, at: start, z: (sleeves.first?.layer.zPosition ?? 0) + 0.25, opacity: forward ? 0 : 1)
        front = face; frontItem = item
        remake = (face.song, made)
        landing = now + Self.lands
        stage.send(item, to: .init(), .spring(response: forward ? 0.40 : 0.46, damping: 0.86))
        stack(appearing: true)
        // Under the fingers, it goes with them from here.
        if isHeld { joins = true; later?.cancel() } else { settle() }
    }

    /// A song's cover has come, and its card is here without it, or in another.
    func dresses(_ song: String) {
        guard !isHeld, PlayerFaces.shared.holds(song), let remake, remake.song == song, let stage, let frontItem, front?.song == song,
              let face = remake.made(), face.sleeve != nil, face.picture !== front?.picture else { return }
        front = face
        stage.dress(frontItem, in: face)
    }

    // MARK: The player catching up

    /// A skip asked for in Lunalyr, from wherever: the player's buttons and
    /// keys, the menu bar. Where the song it brings is known its card comes
    /// at once, as it does for the fingers; else once the song has changed.
    func skips(forward: Bool) {
        guard !sending, !isHeld else { return }
        asked = (forward, now)
        guard let id = players.first(where: { $0.value.takes() && stages[$0.key] != nil })?.key else { return }
        if covered != nil, display != id { close() }
        display = id
        guard awaited == nil, neighbour(forward: forward, of: front?.song ?? players[id]?.current ?? "") != nil else { return }
        if frontItem == nil { open(id, players[id]?.picture()) }
        guard frontItem != nil else { return }
        pending = nil
        bring(forward: forward)
        guard coming != nil else { settle(); return }
        send(forward: forward, pace: Self.own)
    }

    /// The song on a player has changed, or its cover has come (`whole`).
    /// `was`: the card as it was until now; `made`: the new song's.
    func shows(_ song: String, whole: Bool, on displayID: CGDirectDisplayID, was: () -> PlayerFace?, made: @escaping () -> PlayerFace?) {
        let last = shows[displayID], changed = last?.song != song
        shows[displayID] = (song, whole ? (changed ? nil : last?.whole) ?? now : nil)
        guard players[displayID]?.takes() ?? false, stages[displayID] != nil else { if covered == displayID { close() }; return }
        if covered == displayID {
            // The card under the fingers stays there until they let go.
            if isHeld, frontItem != nil { missed = (song, made); return }
            // The song whose card is there already, or one gone by on the way to it.
            if song == front?.song {
                pending = nil
                if whole { remake = (song, made); dresses(song) }
                settle(); return
            }
            if awaited == nil, pending == nil, passed.contains(song) { return }
            // Music says the song that is leaving once more on its way back to
            // the last one: that is not the song awaited.
            if awaited != nil, song == left { return }
        } else {
            // Another cover for the same song is not another song.
            guard changed else { return }
            open(displayID, was())
            guard frontItem != nil else { return }
        }
        guard pending?.song != song || whole else { return }
        let forward = awaited ?? pending?.forward ?? way(to: song)
        guard let face = PlayerFaces.shared.face(song) ?? (whole || PlayerFaces.shared.holds(song) ? made() : nil) else {
            // It comes whole, or waits: its cover is on its way.
            pending = (song, forward, made)
            wait(awaited == nil ? Self.forCover : Self.forCoverAlone) { [weak self] in
                guard let self, let pending = self.pending else { return }
                self.go(to: pending.made(), forward: pending.forward, made: pending.made)
            }
            return
        }
        go(to: face, forward: forward, made: made)
    }

    private func go(to face: PlayerFace?, forward: Bool, made: @escaping () -> PlayerFace?) {
        pending = nil
        guard let face else { close(fading: 0.18); return }
        if awaited != nil { arrive(face, made: made); return }
        if let comingItem { stage?.remove(comingItem) }
        // Back to the song before, its own cover steps in behind.
        bring(face, forward: forward, made: made)
        if forward, let first = sleeves.first, first.song != face.song { sleeves.forEach { stage?.remove($0) }; sleeves = [] }
        send(forward: forward, pace: Self.own)
    }

    /// Which way a song nobody here asked for lies: back for the one before,
    /// else on.
    private func way(to song: String) -> Bool {
        if let asked, now - asked.at < 4 { return asked.forward }
        guard let player, player.ahead.first?.key != song else { return true }
        let faces = PlayerFaces.shared
        return !(song == player.before?.key || song == faces.last?.key || (song == faces.playing?.key && faces.wentBack))
    }

    /// Takes the cards off once the player's own shows the same, whole and at rest.
    private func settle() {
        guard let display, let front else { return }
        let left = max(0, landing - now)
        // (Nothing said yet of the first song there is: it is on the player.)
        guard let shown = shows[display] ?? player.map({ ($0.current, 0) }), shown.song == front.song else { wait(left + Self.waits) { [weak self] in self?.close(fading: 0.18) }; return }
        guard let whole = shown.whole else { wait(left + Self.waits) { [weak self] in self?.close(fading: 0.18) }; return }
        wait(max(left, Self.settles - (now - whole))) { [weak self] in self?.asked = nil; self?.close(fading: 0.18) }
    }

    private func wait(_ seconds: Double, then act: @escaping @MainActor () -> Void) {
        later?.cancel()
        later = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            if !Task.isCancelled { act() }
        }
    }

    /// The player's own card again, the pictures fading off it.
    func close(fading: Double = 0) {
        later?.cancel()
        stage?.close(fading: fading)
        covered = nil
        front = nil; frontItem = nil; coming = nil; comingItem = nil; sleeves = []
        awaited = nil; pending = nil; missed = nil; remake = nil; left = nil; caught = nil; passed = []; pose = Pose(); isHeld = false; joins = false
    }

    /// The player has gone from a display, or a list has opened in it.
    func leaves(_ displayID: CGDirectDisplayID) {
        if covered == displayID { close(fading: 0.16) }
    }
}

/// The player's own card, or what stands behind it: out of sight while its
/// pictures move. (Not at nothing: it still takes the clicks. And twice over:
/// macOS 15 passes over a view that is less than about 3 % there, and
/// asks each opacity by itself, so two that are more than that leave 0.4 %.)
struct PlayerSwipeCover: ViewModifier {
    let displayID: CGDirectDisplayID
    @ObservedObject private var swipe = PlayerSwipe.shared

    func body(content: Content) -> some View {
        let each = swipe.covered == displayID ? 0.063 : 1.0
        content.opacity(each).opacity(each)
    }
}
