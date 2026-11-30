import AppKit
import SwiftUI
@testable import VersoCustom

// When Karaoke's score card comes in: as the last line goes (2.3.0) or at
// Karaoke's pause at the song's end (the owner, 1 Dec 2026: "Yes, at the
// pause"). A timeline of one song with a long outro, worked out by the real
// schedule and constants. Synthetic data only.
//
//   Scripts/render-ui.sh <absolute outdir> karaoke-score/timing dark

extension UISnapshotCatalogue {
    static var karaokeCardTiming: [UISnapshotCase] {
        [UISnapshotCase("karaoke-score/timing-card-at-the-pause",
                        note: "When the score card comes in: 2.3.0 (as the last line goes) and now (at the end pause)",
                        chrome: .plain, size: .frame(CGSize(width: 960, height: 400)), looks: [.dark],
                        view: { _ in KaraokeCardTimingRender.view() })]
    }
}

@MainActor
enum KaraokeCardTimingRender {
    /// A 3:30 song whose last line goes at 2:58: a 32 s outro.
    static let duration = 210.0
    static let lastLineGone = 178.0
    static var pause: Double { duration - KaraokeSongEndRule.lead }

    static func view() -> some View {
        Canvas { context, size in
            let left: CGFloat = 150, right = size.width - 40
            func x(_ t: Double) -> CGFloat { left + (right - left) * CGFloat(t / duration) }
            func text(_ s: String, _ p: CGPoint, size: CGFloat = 15, weight: Font.Weight = .regular,
                      colour: Color = .white, anchor: UnitPoint = .leading) {
                context.draw(Text(s).font(.system(size: size, weight: weight)).foregroundStyle(colour), at: p, anchor: anchor)
            }
            text("When the score card comes in", CGPoint(x: 40, y: 40), size: 22, weight: .bold)
            text("A 3:30 song: singing until 2:58, then a 32 s outro. Karaoke pauses it 0.75 s before its end.",
                 CGPoint(x: 40, y: 72), size: 14, colour: .white.opacity(0.7))
            for (row, label, card) in [(0, "2.3.0", lastLineGone), (1, "Now", pause - KaraokeScoringModel.endCardSettle)] {
                let y: CGFloat = 150 + CGFloat(row) * 110
                text(label, CGPoint(x: 40, y: y + 12), size: 17, weight: .semibold)
                // The song: singing, then the outro.
                let bar = CGRect(x: left, y: y, width: right - left, height: 24)
                context.fill(Path(roundedRect: CGRect(x: x(0), y: y, width: x(lastLineGone) - x(0), height: 24),
                                  cornerRadius: 5), with: .color(KaraokeColours.karaokeBlue.opacity(0.85)))
                context.fill(Path(roundedRect: CGRect(x: x(lastLineGone), y: y, width: x(duration) - x(lastLineGone),
                                                      height: 24), cornerRadius: 5), with: .color(.white.opacity(0.16)))
                _ = bar
                text("singing", CGPoint(x: x(60), y: y + 12), size: 13, colour: .white)
                text("outro", CGPoint(x: (x(lastLineGone) + x(duration)) / 2, y: y + 12), size: 13,
                     colour: .white.opacity(0.8), anchor: .center)
                // Mics close as the last line goes, in both.
                let mic = Path { p in p.move(to: CGPoint(x: x(lastLineGone), y: y - 8))
                    p.addLine(to: CGPoint(x: x(lastLineGone), y: y + 32)) }
                context.stroke(mic, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                text("mics close, score made", CGPoint(x: x(lastLineGone) - 6, y: y - 16), size: 12,
                     colour: .white.opacity(0.65), anchor: .trailing)
                // The pause.
                let stop = Path { p in p.move(to: CGPoint(x: x(pause), y: y - 8)); p.addLine(to: CGPoint(x: x(pause), y: y + 32)) }
                context.stroke(stop, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5))
                // The card.
                let cardX = x(card)
                let badge = CGRect(x: cardX - 6, y: y + 36, width: 12, height: 12)
                context.fill(Path(ellipseIn: badge), with: .color(KaraokeColours.bandGold))
                text(row == 0 ? "card comes in (during the outro)" : "card comes in at the pause",
                     CGPoint(x: cardX + (row == 0 ? 0 : 4), y: y + 62), size: 14, weight: .semibold,
                     colour: KaraokeColours.bandGold, anchor: row == 0 ? .center : .trailing)
            }
            text("0:00", CGPoint(x: left, y: 368), size: 12, colour: .white.opacity(0.65), anchor: .center)
            text("3:30, the pause just before it", CGPoint(x: right, y: 368), size: 12, colour: .white.opacity(0.65), anchor: .trailing)
        }
        .frame(width: 960, height: 400)
        .background(Color(red: 0.07, green: 0.07, blue: 0.1))
    }
}
