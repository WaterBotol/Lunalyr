import Combine
import CoreGraphics
import Foundation

// MARK: - The Cheer pad
//
// Karaoke Controls › Cheer Pad (features README §5; motion round2e spec f):
// four sound tiles, four silent emoji that float up the TV, and an
// automatic cheer when the end card shows a score of 90 or more. Sounds and
// emoji are separate, so a room can have either without the other.
//
// The emoji are drawn on the karaoke screen (`KaraokeCheerLayer`) from the
// board's floats and the wall clock alone, so any frame is a pure function
// of its time.

/// One emoji in the air: what, when it was sent (wall clock,
/// `timeIntervalSinceReferenceDate`) and its place in the lane.
struct KaraokeCheerFloat: Equatable, Identifiable {
    let id: Int
    let emoji: String
    let born: Double
    /// 0 ..< 1: where in the lane it rises, and its sway's phase.
    let seed: Double
}

/// Where the emoji rise: a lane at the right edge of the layer (round2e f),
/// with its foot kept above the lyric rows and its head below the corner
/// title.
struct KaraokeCheerLane: Equatable {
    /// The emoji's centre runs between these (before its sway).
    var minX: CGFloat
    var maxX: CGFloat
    /// The centre starts at `bottom` and rises to `top`.
    var bottom: CGFloat
    var top: CGFloat
    /// The emoji's size, and its sway either side.
    var size: CGFloat
    var sway: CGFloat

    /// Lane, as shares of the width; path, as shares of the height.
    static let left: CGFloat = 0.885
    static let right: CGFloat = 0.965
    static let from: CGFloat = 0.585
    static let to: CGFloat = 0.10
    /// Where the lane stops with the corner title top right.
    static let toUnderTitle: CGFloat = 0.16
    static let sizeShare: CGFloat = 0.068
    /// ±18 px at 1080p.
    static let swayShare: CGFloat = 18.0 / 1080
    /// Room kept between an emoji's ink and the lyrics' (share of height).
    static let gapShare: CGFloat = 0.012
    /// Half an emoji's ink, tilted and at full size, against its size.
    static let inkHalf: CGFloat = 0.56

    /// The lane in a layer of `layer`. `lyricTop` is the highest the lyric
    /// rows' ink reaches in the lane's columns (nil: none there), and the
    /// lane's foot stays above it; the head stops lower under a title in the
    /// top-right corner.
    init(layer: CGSize, lyricTop: CGFloat?, titleTopRight: Bool = false, topInset: CGFloat = 0) {
        let w = layer.width, h = layer.height
        size = h * Self.sizeShare
        sway = h * Self.swayShare
        // On a screen narrower than 16:9 the emoji (sized by the height)
        // would sway past the right edge: the lane's far side comes in.
        maxX = min(w * Self.right, w - sway - size * Self.inkHalf)
        minX = min(w * Self.left, maxX)
        top = h * (titleTopRight ? Self.toUnderTitle : Self.to) + topInset
        var foot = h * Self.from
        if let lyricTop { foot = min(foot, lyricTop - h * Self.gapShare - size * Self.inkHalf) }
        // Lyrics set very high leave no room to rise: the emoji fade where
        // they are rather than cross the words.
        bottom = max(top, foot)
    }

    /// Whether Stage or Neon sets its rows wider apart: a song with
    /// readings or backing lines (as `KaraokeStage.draw` decides).
    static func spaced(_ schedule: KaraokeSchedule, readings: [Int: [LyricsFetcher.Word]]) -> Bool {
        !schedule.backing.isEmpty || schedule.entries.contains { readings[$0.line] != nil }
    }

    /// The highest the lyrics' ink reaches in the lane's columns, for
    /// `look` in a layer `height` tall: the top row's capitals (and kanji,
    /// with their edge) for Stage, its glow for Neon, the band's soft top
    /// for Band. Scroll's lines end at 0.7·w, short of the lane: nil.
    /// `plan` is the song's row spacing as the stage set it, when known
    /// (deep stacks of readings, translations and backing lift the rows).
    /// A song with backing words on their own lane (Stage, Neon) reaches
    /// up to the lane's capitals (`lane`).
    static func lyricTop(look: KaraokeLook, height: CGFloat, scale: CGFloat, spaced: Bool,
                         plan: KaraokeStackPlan? = nil, lane: Bool = false) -> CGFloat? {
        let type = KaraokeStage.typeSize(look, height: height, scale: scale)
        func topRow() -> CGFloat {
            if let plan { return KaraokeStage.baselines(height: height, type: type, plan: plan, footInset: 0)[0] }
            return KaraokeStage.baselines(height: height, type: type, readings: spaced, footInset: 0)[0]
        }
        let laneTop = lane && look.hasBackingLane
            ? type * (KaraokeBackingLane.rise(look) + KaraokeBackingLane.size * 0.9) : 0
        switch look {
        case .stage:
            return topRow() - max(type * 0.9, laneTop)
        case .neon:
            return topRow() - max(type * 1.0, laneTop)
        case .band:
            let bandTop = height * (1 - KaraokeStage.bandShare * scale.squareRoot())
            // The band reaches over a backing lane (KaraokeBackingLane).
            if lane, let plan {
                let main = KaraokeStage.bandMain(top: bandTop, foot: height, type: type, plan: plan)
                return min(bandTop, main - type * (KaraokeBackingLane.rise(.band) + KaraokeBackingLane.size * 1.15))
                    - height * 0.05
            }
            return bandTop - height * 0.05
        case .scroll, .textMessages:
            // Text messages' thread fills the layer, rows and all: the
            // floats rise from the foot, as over Scroll.
            return nil
        }
    }
}

/// The float's motion (round2e spec f), a pure function of its age.
enum KaraokeCheerMotion {
    /// Each float lives 3 s and never loops.
    static let life = 3.0
    static let popIn = 0.28
    static let popFrom: CGFloat = 0.55
    static let fadeIn = 0.12
    static let fadeOut = 0.6
    static let swayHz = 0.55
    static let tilt = 8.0
    /// Reduce Motion: a fade in at a fixed spot, a hold, a fade out.
    static let calmIn = 0.18
    static let calmHold = 1.2
    static let calmOut = 0.18
    static var calmLife: Double { calmIn + calmHold + calmOut }

    static func life(reduceMotion: Bool) -> Double { reduceMotion ? calmLife : life }

    struct Pose: Equatable {
        var centre: CGPoint
        /// Against the lane's size.
        var scale: CGFloat
        var opacity: Double
        /// Degrees.
        var tilt: Double
    }

    /// The rise along the path at `u` (0…1 of the life): 1 − (1 − u)^1.4.
    static func rise(_ u: Double) -> Double {
        let t = min(max(u, 0), 1)
        return 1 - pow(1 - t, 1.4)
    }

    /// Where a float `age` seconds old is drawn, or nil before it is sent
    /// and after it has gone.
    static func pose(age: Double, seed: Double, lane: KaraokeCheerLane, reduceMotion: Bool) -> Pose? {
        guard age >= 0, age < life(reduceMotion: reduceMotion) else { return nil }
        let x = lane.minX + (lane.maxX - lane.minX) * CGFloat(seed)
        if reduceMotion {
            // A fixed spot in the lane, spread by the seed so floats sent
            // together don't sit on one another.
            let spot = 0.2 + 0.6 * fract(seed * 7.31)
            let y = lane.bottom + (lane.top - lane.bottom) * CGFloat(spot)
            let opacity = min(1, age / calmIn) * min(1, (calmLife - age) / calmOut)
            return Pose(centre: CGPoint(x: x, y: y), scale: 1, opacity: max(0, opacity), tilt: 0)
        }
        let u = age / life
        let y = lane.bottom + (lane.top - lane.bottom) * CGFloat(rise(u))
        let phase = 2 * Double.pi * (swayHz * age + seed * 3)
        let pop = min(1, age / popIn)
        let scale = popFrom + (1 - popFrom) * CGFloat(1 - pow(1 - pop, 3))
        let opacity = min(1, age / fadeIn) * min(1, (life - age) / fadeOut)
        return Pose(centre: CGPoint(x: x + lane.sway * CGFloat(sin(phase)), y: y),
                    scale: scale, opacity: max(0, opacity), tilt: tilt * cos(phase))
    }

    /// The `n`th float's seed: golden-ratio steps, so floats sent one after
    /// another take different places in the lane.
    static func seed(_ n: Int) -> Double { fract(0.5 + Double(n) * 0.618_033_988_75) }

    static func fract(_ x: Double) -> Double { x - x.rounded(.down) }
}

/// The emoji in the air, shared by every karaoke surface.
@MainActor
final class KaraokeCheerBoard: ObservableObject {
    /// At most this many at once; another drops the oldest.
    static let cap = 24

    @Published private(set) var floats: [KaraokeCheerFloat] = []
    private var sent = 0

    /// Sends `emoji` up the lane at `time` (wall clock; may be a moment
    /// ahead, for a burst).
    func add(_ emoji: String, at time: Double) {
        var next = floats.filter { $0.born + KaraokeCheerMotion.life > time }
        next.append(KaraokeCheerFloat(id: sent, emoji: emoji, born: time, seed: KaraokeCheerMotion.seed(sent)))
        sent += 1
        if next.count > Self.cap { next.removeFirst(next.count - Self.cap) }
        floats = next
    }

    /// The floats drawn at `time`.
    func alive(at time: Double, reduceMotion: Bool) -> [KaraokeCheerFloat] {
        let life = KaraokeCheerMotion.life(reduceMotion: reduceMotion)
        return floats.filter { time >= $0.born && time < $0.born + life }
    }

    /// When the last float ends, or nil with none.
    func end(reduceMotion: Bool) -> Double? {
        floats.map(\.born).max().map { $0 + KaraokeCheerMotion.life(reduceMotion: reduceMotion) }
    }
}

/// Decides when the automatic cheer goes off: once per song, as its result
/// arrives (the end card coming in), when the score is `threshold` or more
/// and the switch is on. A song starting (no result) arms it again.
struct KaraokeAutoCheerGate: Equatable {
    static let threshold = 90
    private var armed = true

    /// Feed it every published result's score (nil: no result yet). True
    /// when the cheer should go off now.
    mutating func observe(total: Int?, enabled: Bool) -> Bool {
        guard let total else {
            armed = true
            return false
        }
        guard armed else { return false }
        armed = false
        return enabled && total >= Self.threshold
    }
}

/// The Cheer pad: sounds at the Cheer volume, emoji on the board, and the
/// automatic cheer.
@MainActor
final class KaraokeCheer {
    static let shared = KaraokeCheer()

    /// The four silent emoji (features README §5), with their spoken names.
    static let emoji: [(emoji: String, name: String)] = [
        ("👏", "clapping hands"), ("🔥", "fire"), ("❤️", "heart"), ("😂", "tears of joy"),
    ]
    /// The automatic cheer: Applause, and 👏 🔥 floated in turn.
    static let autoSound = KaraokeCheerSound.applause
    static let autoBurst = ["👏", "🔥", "👏", "🔥"]
    /// Seconds between the burst's floats.
    static let burstStep = 0.35

    let board: KaraokeCheerBoard
    private let options: KaraokeOptions
    private let now: () -> Double
    private let makePlayer: @MainActor () -> KaraokeCheerPlaying
    private var player: KaraokeCheerPlaying?
    private var gate = KaraokeAutoCheerGate()
    private var following: AnyCancellable?

    init(options: KaraokeOptions, board: KaraokeCheerBoard? = nil,
         now: @escaping () -> Double = { Date().timeIntervalSinceReferenceDate },
         makePlayer: @escaping @MainActor () -> KaraokeCheerPlaying) {
        self.options = options
        self.board = board ?? KaraokeCheerBoard()
        self.now = now
        self.makePlayer = makePlayer
    }

    /// The app's: the real player, made at the first sound; in the test
    /// host one that plays nothing.
    convenience init() {
        self.init(options: .shared, makePlayer: Self.livePlayer)
    }

    /// The app's player: the engine, or in the test host one that plays
    /// nothing, so no test can open an output through it.
    static func livePlayer() -> KaraokeCheerPlaying {
        AppRuntime.isUnitTesting ? KaraokeCheerSilentPlayer() : KaraokeCheerEnginePlayer()
    }

    /// A tile: plays `sound` at the Cheer volume (nothing while it is Off).
    func play(_ sound: KaraokeCheerSound) {
        let volume = options.cheerVolume
        guard volume > 0.005 else { return }
        let player = self.player ?? makePlayer()
        self.player = player
        player.play(sound, volume: volume)
    }

    /// An emoji button: floats `emoji` up the TV. Silent.
    func float(_ emoji: String) { board.add(emoji, at: now()) }

    /// A song's score as it arrives (nil: none yet, a song starting).
    func scored(_ total: Int?) {
        guard gate.observe(total: total, enabled: options.cheerAuto) else { return }
        play(Self.autoSound)
        let start = now()
        for (index, emoji) in Self.autoBurst.enumerated() {
            board.add(emoji, at: start + Double(index) * Self.burstStep)
        }
    }

    /// Follows scoring's results (`scores`: each result's total, nil when
    /// none). Started by the app delegate.
    func follow(_ scores: AnyPublisher<Int?, Never>) {
        following = scores.sink { [weak self] total in self?.scored(total) }
    }

    func start() {
        guard following == nil else { return }
        follow(KaraokeScoringModel.shared.$result.map { $0?.total }.eraseToAnyPublisher())
    }
}
