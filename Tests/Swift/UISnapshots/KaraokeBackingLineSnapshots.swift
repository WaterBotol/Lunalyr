import AppKit
import CoreText
import SwiftUI
@testable import VersoCustom

// Backing vocals as a line of their own, with their own countdown: the
// owner's request of 1 Dec 2026 ("lyrics that are like backing vocals should
// a separate line that has its own countdown to it too"). Directions for the
// owner to pick from, drawn with Karaoke's real type, colours, rows and
// countdown badge over the synthetic backdrop. Each picture is four moments
// of one song: the backing line counting in (3, then 1), being sung, and the
// next line. Synthetic data only.
//
//   Scripts/render-ui.sh <absolute outdir> karaoke-backing/ dark

extension UISnapshotCatalogue {
    static var karaokeBacking: [UISnapshotCase] {
        typealias B = KaraokeBackingLineRenders
        func frame<V: View>(_ name: String, _ note: String, _ view: @escaping @MainActor () -> V) -> UISnapshotCase {
            UISnapshotCase("karaoke-backing/\(name)", note: note, chrome: .plain,
                           size: .frame(KaraokeLyricsRenders.storyboard), looks: [.dark], view: { _ in view() })
        }
        return [
            frame("built-stage", "As built (B): Stage's backing line on its own lane with its own 3-2-1, the real KaraokeStage") {
                B.storyboard(.today)
            },
            frame("A-own-row", "A: the backing line takes its turn in the two rows, full size, aqua, its own 3-2-1") {
                B.storyboard(.ownRow)
            },
            frame("B-backing-lane", "B: a lane of its own above the rows, smaller, aqua, its own 3-2-1 beside it") {
                B.storyboard(.lane)
            },
        ] + big
    }

    /// Each direction as one 1080p frame: the backing line counting in, then being sung.
    private static var big: [UISnapshotCase] {
        typealias B = KaraokeBackingLineRenders
        let directions: [(B.Direction, String)] = [(.today, "built-stage"), (.builtNeon, "built-neon"), (.builtBand, "built-band"),
                                                   (.ownRow, "A"), (.lane, "B")]
        let moments: [(Double, String, String)] = [(B.backingStart - 0.6, "count", "1 to go"),
                                                   (B.backingStart + 0.9, "sung", "being sung")]
        var cases: [UISnapshotCase] = []
        for (direction, name) in directions {
            for (time, tag, words) in moments {
                cases.append(UISnapshotCase("karaoke-backing/\(name)-big-\(tag)",
                                            note: "\(name), one 1080p frame, the backing line \(words)",
                                            chrome: .plain, size: .frame(KaraokeLyricsRenders.size), looks: [.dark],
                                            view: { _ in
                    KaraokeLyricsRenders.tv(B.scene(direction, at: time, size: KaraokeLyricsRenders.size), at: time,
                                            caption: "\(B.label(direction)) · backing line \(words)")
                }))
            }
        }
        return cases
    }
}

@MainActor
enum KaraokeBackingLineRenders {
    typealias K = KaraokeLyricsRenders

    /// `today` and `builtNeon` draw the bracketed song through the real
    /// stage, which now sets its backing on the lane; `ownRow` and `lane`
    /// are the mock-ups the owner picked from.
    enum Direction { case today, builtNeon, builtBand, ownRow, lane }

    static func label(_ direction: Direction) -> String {
        switch direction {
        case .today: return "Built · Stage"
        case .builtNeon: return "Built · Neon"
        case .builtBand: return "Built · Band"
        case .ownRow: return "A · own row"
        case .lane: return "B · own lane"
        }
    }

    static func words(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }

    /// The lead line, its backing answer 0.2 s after it, then two more lines.
    static let lead = K.timed("Calling out your name", words("Calling out your name"), start: 3.0, each: 0.4, hold: 1.2)
    static let backingStart = (lead.words.last?.end ?? 5.4) + 0.2
    static let backing: LyricsFetcher.Line = {
        var line = K.timed("ooh, calling out your name", ["ooh,", "calling", "out", "your", "name"], start: backingStart,
                           each: 0.45, hold: 0.9)
        line.end = line.words.last?.end ?? line.end
        return line
    }()
    static let next = K.timed("Every night the same", words("Every night the same"), start: backing.end + 0.5,
                              each: 0.4, hold: 1.2)
    static let last = K.timed("I hear it in the rain", words("I hear it in the rain"), start: K.after(next),
                              each: 0.36, hold: 1.2)

    /// Today's lines: the backing in brackets inside the lead line.
    static let bracketed: [LyricsFetcher.Line] = {
        var line = lead
        line.text += " (" + backing.text + ")"
        for (index, word) in backing.words.enumerated() {
            var text = word.text
            if index == 0 { text = "(" + text }
            if index == backing.words.count - 1 { text += ")" }
            line.words.append(LyricsFetcher.Word(text: text, start: word.start, end: word.end))
        }
        line.end = backing.end + 0.3
        return [line, next, last]
    }()

    /// The four moments: 3 to go, 1 to go, being sung, the next line.
    static let moments: [(time: Double, label: String)] = [
        (backingStart - 2.5, "3 to go"), (backingStart - 0.5, "1 to go"),
        (backingStart + 0.7, "backing sung"), (next.start + 0.6, "next line"),
    ]

    static func storyboard(_ direction: Direction) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) { cellView(direction, moments[0]); cellView(direction, moments[1]) }
            HStack(spacing: 0) { cellView(direction, moments[2]); cellView(direction, moments[3]) }
        }
        .frame(width: K.storyboard.width, height: K.storyboard.height)
    }

    /// One moment at half of 1080p, as a quarter of the storyboard.
    static func cellView(_ direction: Direction, _ moment: (time: Double, label: String)) -> some View {
        let size = CGSize(width: K.storyboard.width / 2, height: K.storyboard.height / 2)
        return K.tv(scene(direction, at: moment.time, size: size), at: moment.time, caption: moment.label, size: size)
            .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    static func scene(_ direction: Direction, at time: Double, size: CGSize) -> some View {
        switch direction {
        case .today:
            K.stage(bracketed, at: time).frame(width: size.width, height: size.height)
        case .builtNeon:
            K.stage(bracketed, at: time, look: .neon).frame(width: size.width, height: size.height)
        case .builtBand:
            K.stage(bracketed, at: time, look: .band).frame(width: size.width, height: size.height)
        case .ownRow:
            ownRow(at: time, size: size)
        case .lane:
            lane(at: time, size: size)
        }
    }

    // MARK: A: its own turn in the rows

    static func ownRow(at time: Double, size: CGSize) -> some View {
        let lines = [lead, backing, next, last]
        let schedule = KaraokeSchedule(lines: lines)
        let cache = KaraokeTextCache()
        return ZStack {
            KaraokeStage(lines: lines, schedule: schedule, time: time, font: K.font, readingFont: K.readingFont,
                         cache: cache, partColours: [1: KaraokeColours.backingAqua])
            Canvas(rendersAsynchronously: false) { context, stage in
                let type = KaraokeStage.typeSize(height: stage.height, scale: 1)
                let margin = stage.width * KaraokeStage.margin
                let baselines = KaraokeStage.baselines(height: stage.height, type: type, readings: false, footInset: 0)
                guard let entry = schedule.entries.first(where: { $0.line == 1 }) else { return }
                let text = cache.text(backing.text, words: backing.words, start: entry.start, end: entry.end,
                                      size: type, font: K.font)
                let fit = min(1, (stage.width - 2 * margin) / max(text.width, 1))
                let x = entry.row == 0 ? margin : stage.width - margin - text.width * fit
                // Above a top-row line, as a verse's badge; beside a
                // bottom-row one, clear of the line above it.
                let centre = entry.row == 0
                    ? KaraokeStage.badgeCentre(x: x, baseline: baselines[0], type: type)
                    : CGPoint(x: x - type * 0.95, y: baselines[1] - type * 0.36)
                badge(at: centre, start: entry.start, time: time, type: type, cache: cache, in: context)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: B: a lane of its own above the rows

    static func lane(at time: Double, size: CGSize) -> some View {
        let lines = [lead, next, last]
        let schedule = KaraokeSchedule(lines: lines)
        let cache = KaraokeTextCache()
        return ZStack {
            KaraokeStage(lines: lines, schedule: schedule, time: time, font: K.font, readingFont: K.readingFont,
                         cache: cache)
            Canvas(rendersAsynchronously: false) { context, stage in
                let type = KaraokeStage.typeSize(height: stage.height, scale: 1)
                let size = (type * 0.8).rounded()
                let baselines = KaraokeStage.baselines(height: stage.height, type: type, readings: false, footInset: 0)
                let baseline = baselines[0] - type * 1.55
                let appear = backing.start - Double(KaraokeSchedule.countFrom) - 0.2
                let leave = backing.end + KaraokeSchedule.linger
                let presence = Easing.smoothstep((time - appear) / KaraokeSchedule.fadeIn)
                    * (1 - Easing.smoothstep((time - leave) / KaraokeSchedule.fadeOut))
                guard presence > 0.002 else { return }
                let text = cache.text(backing.text, words: backing.words, start: backing.start, end: backing.end,
                                      size: size, font: K.font)
                let x = (stage.width - text.width) / 2
                KaraokePainter.draw(text, at: CGPoint(x: x, y: baseline), scale: 1, opacity: presence,
                                    wipe: text.wipe(at: time), colours: .backing, in: context)
                badge(at: CGPoint(x: x - type * 0.95, y: baseline - size * 0.36), start: backing.start, time: time,
                      type: type * 0.8, cache: cache, in: context)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: The countdown into the backing line

    /// 3, 2, 1 into `start`, in the backing aqua, as the verse countdown
    /// counts (one a second, popping in, fading as the line starts).
    static func badge(at centre: CGPoint, start: Double, time: Double, type: CGFloat, cache: KaraokeTextCache,
                      in context: GraphicsContext) {
        let remaining = start - time
        guard remaining <= Double(KaraokeSchedule.countFrom), remaining > -KaraokeSchedule.countFade else { return }
        let number = max(1, Int(ceil(remaining)))
        let into = Double(number) - remaining
        let scale = 1 + 0.18 * (1 - Easing.smoothstep(into / KaraokeSchedule.countPop))
        let opacity = remaining <= 0 ? 1 - Easing.smoothstep(-remaining / KaraokeSchedule.countFade) : 1
        let numeral = cache.text("\(number)", words: [], start: 0, end: 1, size: type, font: K.font)
        KaraokePainter.countdownBadge(numeral, at: centre, type: type, scale: scale, fill: KaraokeColours.backingAqua,
                                      glow: nil, opacity: opacity, in: context)
    }
}
