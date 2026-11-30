import CoreText
import SwiftUI

// MARK: - Backing vocals in a lane of their own (Stage, Neon)
//
// The owner asked on 1 Dec 2026 for backing vocals to be "a separate line
// that has its own countdown to it too", and picked "B · own lane" from the
// renders (work/karaoke-lyrics-missing-renders/backing-B-*). The backing
// words a line carries in brackets (KaraokeBacking.swift) leave the line
// and are set together on a lane above the two rows, centred, at 0.8 of the
// rows' size, light grey wiping aqua (Band: above the line being sung, on
// its band, which reaches up over the lane in such a song). Each comes in with a 3, 2, 1 badge in
// aqua beside it, counting into its first word as a verse's countdown
// counts, so the backing singer knows when to come in. One backing line at
// a time: the next takes the lane once the one before has been sung. A
// line made only of backing words is still set in its row, where the lead
// would go. Band joined Stage and Neon on the owner's "do whatever" (it is
// their look); Scroll and Text messages keep theirs as before.

struct KaraokeBackingLane: Equatable {
    struct Item: Equatable {
        /// The song line the backing words came from.
        var line: Int
        var words: [LyricsFetcher.Word]
        var text: String
        var start: Double
        var end: Double
        var appear: Double
        var leave: Double
        /// The next backing line took the lane (a quick swap, not a fade).
        var replaced = false
    }

    var items: [Item]

    /// The lane's type, as a share of the rows'.
    static let size: CGFloat = 0.8
    /// The lane's baseline above the top row's, in the rows' type sizes:
    /// clear of the top row's capitals. Neon's and Band's verse badges sit
    /// centred above the line, so their lane goes above the badge (Band's
    /// above the line being sung, its band reaching over the lane).
    static func rise(_ look: KaraokeLook) -> CGFloat { look == .neon || look == .band ? 2.6 : 1.55 }
    /// A backing line comes in this long before its first word: room for
    /// the whole countdown.
    static let lead = Double(KaraokeSchedule.countFrom) + 0.2
    /// After the line before on the lane has been sung, the next takes at
    /// least this long to come in.
    static let swap = KaraokeSchedule.swap

    init(items: [Item] = []) { self.items = items }

    /// The lane for a song's lifted backing words, by line.
    init(backing: [Int: KaraokeBacking]) {
        var items: [Item] = backing.keys.sorted().compactMap { line in
            guard let lifted = backing[line], !lifted.lead.words.isEmpty else { return nil }
            let words = lifted.groups.flatMap(\.words)
            guard let first = words.first, let last = words.last else { return nil }
            let end = max(last.end, first.start + 0.1)
            return Item(line: line, words: words, text: lifted.groups.map(\.text).joined(separator: " "),
                        start: first.start, end: end, appear: first.start - Self.lead,
                        leave: end + KaraokeSchedule.linger)
        }
        items.sort { $0.start < $1.start }
        for index in items.indices.dropFirst() {
            let before = items[index - 1]
            // As the rows take turns: once the line before has been sung
            // and has lingered, sooner when that would leave too little
            // notice, but never over it while it is still being sung.
            var appear = max(items[index].appear, before.end + KaraokeSchedule.linger)
            appear = min(appear, items[index].start - KaraokeSchedule.shortestLead)
            items[index].appear = min(max(appear, before.end + Self.swap), items[index].start)
            if items[index].appear < before.leave {
                items[index - 1].leave = items[index].appear
                items[index - 1].replaced = true
            }
        }
        self.items = items
    }

    /// How present `item` is at `time`, 0...1.
    static func presence(_ item: Item, at time: Double) -> Double {
        Easing.smoothstep((time - item.appear) / KaraokeSchedule.fadeIn)
            * (1 - Easing.smoothstep((time - item.leave)
                                     / (item.replaced ? KaraokeSchedule.swapOut : KaraokeSchedule.fadeOut)))
    }

    /// The countdown into `item` at `time`: 3, 2, 1, one a second, as far
    /// as its notice allows (none under a second), each popping in, the
    /// last fading as the line starts.
    static func count(_ item: Item, at time: Double) -> KaraokeSchedule.Count? {
        let remaining = item.start - time
        guard remaining <= Double(KaraokeSchedule.countFrom), remaining > -KaraokeSchedule.countFade,
              time >= item.appear else { return nil }
        let room = item.start - item.appear
        guard room >= 1 else { return nil }
        let number = max(1, Int(ceil(remaining)))
        guard Double(number) <= room + 0.01 else { return nil }
        let into = Double(number) - remaining
        let scale = 1 + 0.18 * (1 - Easing.smoothstep(into / KaraokeSchedule.countPop))
        let opacity = remaining <= 0 ? 1 - Easing.smoothstep(-remaining / KaraokeSchedule.countFade) : 1
        return KaraokeSchedule.Count(number: number, scale: scale, opacity: opacity)
    }

    /// Whether the lane moves at `time`: a line coming in or going, or a
    /// count ticking (the wipe is the schedule's: backing words count in
    /// its lines' singing).
    func moves(at time: Double) -> Bool {
        let early = 0.15
        return items.contains { item in
            let arriving = time >= item.appear - early && time <= item.appear + KaraokeSchedule.fadeIn + 0.05
            let going = time >= item.leave - early && time <= item.leave + KaraokeSchedule.fadeOut + 0.05
            let counting = time >= item.start - Double(KaraokeSchedule.countFrom) - early && time <= item.start + 0.25
                && item.start - item.appear >= 1
            return arriving || going || counting
        }
    }
}

extension KaraokeStage {
    /// The backing lane above the rows (Stage, Neon), its baseline
    /// `rise` type sizes above the top row's.
    func drawLane(_ context: GraphicsContext, stage: CGSize, type: CGFloat, topBaseline: CGFloat) {
        guard !schedule.lane.items.isEmpty else { return }
        let size = (type * KaraokeBackingLane.size).rounded()
        let baseline = topBaseline - type * KaraokeBackingLane.rise(look)
        // Centred, clear of a verse badge at Stage's left margin, with room
        // for its own badge.
        let room = stage.width * (1 - 2 * Self.margin) - 2 * type * 2.4
        for item in schedule.lane.items where time >= item.appear - 0.05
            && time <= item.leave + KaraokeSchedule.fadeOut + 0.05 {
            let presence = KaraokeBackingLane.presence(item, at: time)
            guard presence > 0.002 else { continue }
            let text = cache.text(item.text, words: item.words, start: item.start, end: item.end, size: size, font: font)
            let fit = min(1, room / max(text.width, 1))
            let x = (stage.width - text.width * fit) / 2
            let at = CGPoint(x: x, y: baseline)
            if look == .neon {
                KaraokePainter.drawNeon(text, at: at, scale: fit, opacity: presence, wipe: text.wipe(at: time),
                                        glow: KaraokeColours.backingAqua, in: context)
            } else {
                KaraokePainter.draw(text, at: at, scale: fit, opacity: presence, wipe: text.wipe(at: time),
                                    colours: .backing, in: context)
            }
            if let count = KaraokeBackingLane.count(item, at: time) {
                let numeral = cache.text("\(count.number)", words: [], start: 0, end: 1, size: size, font: font)
                KaraokePainter.countdownBadge(numeral, at: CGPoint(x: x - size * 1.2, y: baseline - size * 0.36),
                                              type: size, scale: count.scale, fill: KaraokeColours.backingAqua,
                                              glow: look == .neon ? KaraokeColours.backingAqua : nil,
                                              opacity: count.opacity * presence, in: context)
            }
        }
    }

    /// Whether `entry`'s backing words are set under it (Band, Scroll, and
    /// a line made only of backing words), rather than on the lane.
    func backingUnderLine(_ entry: KaraokeSchedule.Entry) -> Bool {
        guard let backing = schedule.backing[entry.line] else { return false }
        return !look.hasBackingLane || backing.lead.words.isEmpty
    }
}

extension KaraokeLook {
    /// The looks that set backing words on a lane of their own.
    var hasBackingLane: Bool { self == .stage || self == .neon || self == .band }
}
