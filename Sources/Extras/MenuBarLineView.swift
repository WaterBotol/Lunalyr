import AppKit
import QuartzCore

/// The lyric in the menu bar, word by word (the owner, 24 Dec 2026: it "should
/// have its own cool animation and word by wording too"). A new line rolls in
/// one word behind the other, tilting up from under the edge as if on a wheel,
/// while the last one rolls off over the top. Its words wait faintly, and each
/// lights up with a small hop as it is sung. Every cue is handed to Core
/// Animation as the line is shown, so nothing wakes the Mac between lines.
@MainActor
final class MenuBarLineView: NSView {
    /// A word as it is drawn, with the space after it, and when it is sung
    /// (playback seconds; nil, not timed).
    struct Piece: Equatable {
        var text: String
        var start: Double?
    }

    /// How strongly a word waits.
    static let waiting: Float = 0.42
    /// From one word to the next as a line rolls in, and at most in all.
    static let stagger = 0.03, longest = 0.24
    static let hop: CGFloat = 2.2

    private(set) var words: [NSView] = []
    private(set) var pieces: [Piece] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        var eye = CATransform3DIdentity
        eye.m34 = -1 / 90
        layer?.sublayerTransform = eye
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }

    /// One word. Not an `NSTextField`: with a second display macOS keeps a
    /// copy of the item for its menu bar, made again whenever a view in it
    /// asks to be drawn, and a text field asks to be drawn each time it is
    /// copied. That went round for ever, on half a processor core.
    final class Word: NSView {
        let text: NSAttributedString

        init(_ string: String, font: NSFont, colour: NSColor) {
            text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: colour])
            let size = text.size()
            // (Two points at each side, as a label has.)
            super.init(frame: NSRect(x: 0, y: 0, width: ceil(size.width) + 4, height: ceil(size.height)))
            wantsLayer = true
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { nil }

        override var allowsVibrancy: Bool { true }
        override func draw(_ dirty: NSRect) { text.draw(with: bounds.insetBy(dx: 2, dy: 0), options: .usesLineFragmentOrigin) }
    }

    // Clicks are the status item's.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows `pieces` as of playback time `time`. `rolls`: a new line, which
    /// comes in as the old one goes; otherwise the same line, timed afresh (a
    /// scrub) or stopped.
    func show(_ pieces: [Piece], font: NSFont, dimmed: Bool, playing: Bool, at time: Double, rolls: Bool, reduceMotion: Bool,
              now: CFTimeInterval = CACurrentMediaTime()) {
        let old = words
        self.pieces = pieces
        // Set by the whole line's own measure, so words stand as they would in one string.
        let line = pieces.map(\.text).joined() as NSString, attributes: [NSAttributedString.Key: Any] = [.font: font]
        let whole = line.size(withAttributes: attributes)
        var place = 0, x = ((bounds.width - whole.width) / 2).rounded()
        words = pieces.map { piece in
            let label = Word(piece.text, font: font, colour: dimmed ? .secondaryLabelColor : .labelColor)
            let before = line.substring(to: place) as NSString
            place += (piece.text as NSString).length
            let left = x + before.size(withAttributes: attributes).width
            let holder = NSView(frame: NSRect(x: left - 2, y: ((bounds.height - label.frame.height) / 2).rounded(), width: label.frame.width, height: label.frame.height))
            holder.wantsLayer = true
            holder.addSubview(label)
            addSubview(holder)
            return holder
        }
        x = 0
        for (index, holder) in words.enumerated() {
            guard let label = holder.subviews.first?.layer else { continue }
            if let start = pieces[index].start, start > time {
                guard playing else { label.opacity = Self.waiting; continue }
                let cue = now + (start - time)
                let light = CABasicAnimation(keyPath: "opacity")
                light.fromValue = Self.waiting; light.toValue = 1
                light.beginTime = label.convertTime(cue, from: nil); light.duration = 0.16; light.fillMode = .backwards
                // (Kept: cues on a menu bar that is hidden just now would
                // otherwise be dropped at once, and every word stand lit.)
                light.isRemovedOnCompletion = false
                label.add(light, forKey: "light")
                if !reduceMotion {
                    let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
                    hop.values = [0, Self.hop, 0]; hop.keyTimes = [0, 0.32, 1]
                    hop.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
                    hop.beginTime = label.convertTime(cue, from: nil); hop.duration = 0.36; hop.isRemovedOnCompletion = false
                    label.add(hop, forKey: "hop")
                }
            }
        }
        guard rolls else { old.forEach { $0.removeFromSuperview() }; return }
        let step = min(Self.stagger, Self.longest / Double(max(1, words.count)))
        for (index, holder) in words.enumerated() { roll(holder, after: Double(index) * step + (old.isEmpty ? 0 : 0.05), comes: true, reduceMotion: reduceMotion, now: now) }
        let gone = min(Self.stagger, Self.longest / Double(max(1, old.count))) * 0.6
        for (index, holder) in old.enumerated() {
            roll(holder, after: Double(index) * gone, comes: false, reduceMotion: reduceMotion, now: now)
            // (Only its animation shows it from here on: the copy in the other
            // display's menu bar has none, and showed one line over the other.)
            holder.alphaValue = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { old.forEach { $0.removeFromSuperview() } }
    }

    private func roll(_ holder: NSView, after delay: Double, comes: Bool, reduceMotion: Bool, now: CFTimeInterval) {
        guard let layer = holder.layer else { return }
        let begin = layer.convertTime(now + delay, from: nil), high = bounds.height
        func add(_ key: String, _ from: Double, _ to: Double, spring: Bool) {
            let move: CABasicAnimation
            if spring {
                let s = CASpringAnimation(keyPath: key)
                s.mass = 1; s.stiffness = 260; s.damping = 23; s.duration = min(0.6, s.settlingDuration)
                move = s
            } else {
                move = CABasicAnimation(keyPath: key)
                move.duration = reduceMotion ? 0.2 : 0.22
                move.timingFunction = CAMediaTimingFunction(name: comes ? .easeOut : .easeIn)
            }
            move.fromValue = from; move.toValue = to
            move.beginTime = begin; move.fillMode = .both; move.isRemovedOnCompletion = false
            layer.add(move, forKey: "roll." + key)
        }
        add("opacity", comes ? 0 : 1, comes ? 1 : 0, spring: false)
        guard !reduceMotion else { return }
        add("transform.translation.y", comes ? -Double(high) * 0.62 : 0, comes ? 0 : Double(high) * 0.62, spring: comes)
        add("transform.rotation.x", comes ? 1.25 : 0, comes ? 0 : -1.25, spring: comes)
    }

    /// `text`, as `pages` show it, parted at its timed words; nil for a page
    /// that cannot be (shortened to fit, or its words are not in it), which is
    /// then one piece that lights up whole.
    static func pieces(_ text: String, words: [LyricsFetcher.Word], pages: [String]) -> [[Piece]] {
        let whole = pages.map { [Piece(text: $0, start: nil)] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count > 1 else { return whole }
        // Where each word begins.
        var starts: [(at: String.Index, time: Double)] = [], from = trimmed.startIndex
        for word in words {
            let sung = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sung.isEmpty else { continue }
            guard let found = trimmed.range(of: sung, range: from..<trimmed.endIndex) else { return whole }
            starts.append((starts.isEmpty ? trimmed.startIndex : found.lowerBound, word.start)); from = found.upperBound
        }
        var result: [[Piece]] = [], page = trimmed.startIndex
        for (number, shown) in pages.enumerated() {
            guard !shown.hasSuffix("…") || trimmed.hasSuffix("…"), let range = trimmed.range(of: shown, range: page..<trimmed.endIndex) else { return whole }
            page = range.upperBound
            let mine = starts.filter { range.contains($0.at) }
            guard let first = mine.first else { result.append(whole[number]); continue }
            result.append(mine.indices.map { k in
                let lower = k == 0 ? range.lowerBound : mine[k].at, upper = k + 1 < mine.count ? mine[k + 1].at : range.upperBound
                return Piece(text: String(trimmed[lower..<upper]), start: k == 0 ? first.time : mine[k].time)
            })
        }
        return result
    }
}
