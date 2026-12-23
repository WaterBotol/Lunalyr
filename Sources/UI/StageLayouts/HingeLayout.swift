import CoreText
import SwiftUI

// Hinge: one of the six stage layouts drawn by `StageLyricView`. Shared pieces
// (StageRun, StageMotion, StageLayout, the helpers) are in StageLyricStyles.swift.

extension StageLyricView {
    /// Hinge's entry point, called by the dispatcher (`StageLyricView.layout`):
    /// `runs` is the whole line; every page is typeset from the start, and a
    /// word shows from its own onset, so `shown` is not needed.
    func hingeBody(runs: [StageRun], shown: [StageRun]) -> some View {
        hinge(runs)
    }

    /// Hinge draws Reduce Motion itself: no turns or swings, the pages and
    /// words cross-fade (see `hingeInstances`).
    static let hingeOwnsReduceMotion = true

    // MARK: Hinge
    //
    // An open book seen straight on. The spine is a vertical axis; each
    // phrase (`StagePhrases`) is one page of heavy caps: its focal word set
    // huge and flush to the spine, the words before it a small line of type
    // along the page's head, the words after it a small line at its foot.
    // The page being sung is the right-hand page (left, for a right-to-left
    // line). When the next phrase starts, the page turns over on the spine
    // and lands, dimmed, on the other side; the new phrase is set on the
    // fresh page beneath it, and the page before is covered. One axis, one
    // move at two scales: the focal word swings open on the spine as it is
    // sung, the page turns on it at each phrase, and the line leaves by
    // closing the book: both pages fold shut onto the spine, accelerating,
    // and the closed book recedes in the reading direction; the next line's
    // book arrives still moving that way. The focal word bursts in
    // oversized and blurred as it swings, and settles; small content words
    // flip open on the spine with the same spring, a quick run as one
    // group; function words just ink. A held focal word grows a little from
    // the spine as it is held.

    /// Which side of the spine a page sits on.
    enum HingeSide: Equatable { case left, right }

    /// How a word arrives on its page (from its role in `StagePhrasing`).
    enum HingeEntrance: Equatable {
        /// The focal word: it swings open on the spine.
        case swing
        /// A content word or a member of a quick run: flips open on the spine (a run as one group).
        case flip
        /// A function word: inks in place.
        case ink
    }

    static func hingeEntrance(_ info: StageWordInfo) -> HingeEntrance {
        if info.isFocal { return .swing }
        if info.isFunction, info.runGroup == nil { return .ink }
        return .flip
    }

    /// The phrases on each page: one phrase a page for a word-timed line; a
    /// line-timed line opens as one spread, its phrases split over two pages.
    static func hingePages(_ phrasing: StagePhrasing) -> [[Int]] {
        let count = phrasing.phrases.count
        guard count > 0 else { return [] }
        if phrasing.lineTimed, count > 1 {
            let half = (count + 1) / 2
            return [Array(0..<half), Array(half..<count)]
        }
        return (0..<count).map { [$0] }
    }

    /// Whether a line shares its spine with a neighbour in its run.
    static func hingeCarries(_ carry: StageCarry?) -> Bool {
        carry?.incoming != nil || carry?.outgoing != nil
    }

    /// The spine's x: the stage's centre for a spread, at the left third
    /// (right third, right-to-left) when the line is a single page.
    static func hingeSpine(width: CGFloat, single: Bool, rightToLeft: Bool) -> CGFloat {
        guard single else { return width / 2 }
        let margin = width * StageMotion.hingeMargin
        let x = margin + (width - 2 * margin) * 0.3
        return rightToLeft ? width - x : x
    }

    /// The room a page has between the spine's gutter and the 5% margin.
    static func hingePageWidth(width: CGFloat, spine: CGFloat, side: HingeSide, unit u: CGFloat) -> CGFloat {
        let margin = width * StageMotion.hingeMargin
        let gutter = u * StageMotion.hingeGutter
        let room = side == .right ? width - margin - spine - gutter : spine - margin - gutter
        return max(u * 2, room)
    }

    /// A reading's size against its word's on Hinge: as Fable sets them,
    /// smaller than the other stages' (0.45). Under Hinge's big capitals
    /// the romaji at 0.45 read nearly as heavy as the word itself.
    static let hingeReadingRatio: CGFloat = 0.36

    /// The small type of a page's head and foot lines.
    static func hingeSmallSize(unit u: CGFloat) -> CGFloat { u * 0.62 }

    /// The focal word's type size on a page: larger for a held focal word,
    /// and never so large that the page (its slabs, their small lines and
    /// every reading) is taller than 88% of the stage.
    /// `slabs` gives, per slab: whether it has a head line, a foot line, a
    /// reading under the focal word, and a reading under any small word.
    static func hingeFocalSize(slabs: [(head: Bool, foot: Bool, focalReading: Bool, smallReading: Bool)], held: Bool,
                               unit u: CGFloat, stageHeight: CGFloat) -> CGFloat {
        let small = hingeSmallSize(unit: u)
        let smallLine = small * 1.2
        var fixed: CGFloat = 0
        var perFocal: CGFloat = 0
        for slab in slabs {
            let lines = CGFloat((slab.head ? 1 : 0) + (slab.foot ? 1 : 0))
            fixed += lines * (smallLine + (slab.smallReading ? readingSlot(small, ratio: hingeReadingRatio) : 0)) + u * 0.12
            // A reading under the focal word: about half its size (`readingSlot`).
            perFocal += 1.18 + (slab.focalReading ? readingSlot(100, ratio: hingeReadingRatio) / 100 : 0)
        }
        fixed += CGFloat(max(0, slabs.count - 1)) * u * 0.5
        let fits = (stageHeight * 0.88 - fixed) / max(perFocal, 0.1)
        let wanted = u * (held ? 3.0 : 2.5)
        return max(u * 0.9, min(wanted, fits))
    }

    /// How far each page has turned over, 0 (flat on its own side) to 1
    /// (flat on the other side, read). A page turns as the next page's first
    /// word is about to be sung; a line-timed spread opens from the spine at
    /// once. The last page never turns: the line leaves by closing the book
    /// (`hingeExit`). Eased in and out: a page is a big, heavy thing.
    ///
    /// Inside a run (`carry` with a hand-over to the next line) the last page
    /// turns too, as the next line's first word is about to be sung
    /// (`StageMotion.hingeHandover`): it turns over onto the next line's
    /// first page as a page turns within a line, instead of the book closing.
    static func hingeTurns(pageStarts: [Double], lineTimed: Bool, exitStart: Double, at time: Double,
                           speed: Double, carry: StageCarry? = nil) -> [Double] {
        let count = pageStarts.count
        guard count > 0 else { return [] }
        let pace = 1 + (min(3, max(1, speed)) - 1) * 0.4
        let span = StageMotion.hingeTurn / pace
        func turning(from start: Double, span: Double) -> Double {
            hingeEaseInOut((time - start) / span)
        }
        let handover = carry?.outgoing.map { StageMotion.hingeHandoverTurn($0, at: time) }
        if lineTimed {
            let first = pageStarts.min() ?? 0
            return (0..<count).map { k in
                let open = hingeEaseOut((time - (first - StageMotion.lead) - StageMotion.hingeSpreadStagger * Double(k))
                                        / StageMotion.hingeSwing)
                let onOwnSide = k == count - 1
                if onOwnSide { return 0.5 - 0.5 * open + (handover ?? 0) }
                return 0.5 + 0.5 * open
            }
        }
        return (0..<count).map { k in
            if k + 1 < count {
                return turning(from: pageStarts[k + 1] - StageMotion.lead - StageMotion.hingeTurnLead, span: span)
            }
            return handover ?? 0
        }
    }

    /// One drawn copy of a page: on its own side (`back` false) or turned over.
    struct HingeInstance: Equatable, Identifiable {
        var page: Int
        var back: Bool
        /// The page's angle about the spine, in degrees (0 flat).
        var angle: Double
        var opacity: Double
        var z: Double
        var id: Int { page * 2 + (back ? 1 : 0) }
    }

    /// How the line leaves: the book closes. Both pages fold shut onto the
    /// spine, accelerating (`fold`, 0...1 of the way shut), the read page
    /// gone in the first moments (`readFade`); the closed book is already
    /// moving off in the reading direction and, once shut, recedes quickly
    /// (`travel`, 0...1 of `StageMotion.hingeExitTravel`; `opacity`).
    ///
    /// A line that hands its last page on to the next line in a run
    /// (`carried`) does not close: once that page has landed (`exitStart`)
    /// it fades where it lies, under the next line's book.
    static func hingeExit(exitStart: Double, at time: Double, carried: Bool = false)
        -> (fold: Double, readFade: Double, travel: Double, opacity: Double) {
        guard time > exitStart else { return (0, 1, 0, 1) }
        if carried {
            return (0, 1, 0, 1 - Easing.smoothstep((time - exitStart) / StageMotion.hingeCarryFade))
        }
        let age = time - exitStart
        let fold = hingeEaseIn(age / StageMotion.hingeClose)
        let travel = hingeEaseIn(age / (StageMotion.hingeClose + StageMotion.hingeRecede))
        let opacity = 1 - Easing.smoothstep((age - StageMotion.hingeClose + 0.03) / StageMotion.hingeRecede)
        let readFade = 1 - Easing.smoothstep(age / StageMotion.hingeReadGone)
        return (fold, readFade, travel, opacity)
    }

    /// How far (0...1 of `StageMotion.hingeExitTravel`) a line's book is
    /// still short of its place as it arrives: it comes in already moving
    /// the way the last line left, and decelerates (never from rest).
    static func hingeEntry(firstStart: Double, at time: Double) -> Double {
        let t = min(max((time - (firstStart - StageMotion.lead)) / StageMotion.hingeArrive, 0), 1)
        return (1 - t) * (1 - t) * (1 - t)
    }

    /// The drawn copies of each page at its turn, faded edge-on so no page
    /// is seen squashed to a sliver, dimmed once read, and gone once the
    /// next page lands on it. As the line leaves (`exit`, from `hingeExit`)
    /// both pages fold shut onto the spine and the read page fades at once.
    /// Under Reduce Motion a turn is a cross-fade between the two sides.
    /// `begun` says which pages have their first word sung (a page not yet
    /// begun is not drawn); nil takes every page as begun.
    static func hingeInstances(turns: [Double], begun: [Bool]? = nil,
                               exit: (fold: Double, readFade: Double)? = nil,
                               reduceMotion: Bool) -> [HingeInstance] {
        let fold = reduceMotion ? 0 : exit?.fold ?? 0
        let readFade = exit?.readFade ?? 1
        var result: [HingeInstance] = []
        for k in turns.indices {
            if let begun, begun.indices.contains(k), !begun[k] { continue }
            let turn = min(max(turns[k], 0), 1)
            let next = k + 1 < turns.count ? min(max(turns[k + 1], 0), 1) : 0
            let covered = Easing.smoothstep((next - 0.55) / 0.35)
            func backOpacity(_ landed: Double) -> Double {
                (1 - (1 - StageMotion.hingeReadDim) * landed) * readFade
            }
            if reduceMotion {
                // A step at the turn's start, cross-faded.
                let mix = turn <= 0 ? 0 : turn >= 1 ? 1 : Easing.smoothstep(turn / 0.3)
                let front = (1 - mix) * (1 - covered)
                let back = mix * backOpacity(mix) * (1 - covered)
                if front > 0.001 { result.append(HingeInstance(page: k, back: false, angle: 0, opacity: front, z: 1)) }
                if back > 0.001 { result.append(HingeInstance(page: k, back: true, angle: 0, opacity: back, z: 0)) }
                continue
            }
            let degrees = 180 * turn
            let edgeOn = abs(cos(degrees * .pi / 180))
            // Closing, a page stays seen to the end, as the book's thin spine.
            let visible = fold > 0 ? 1 : Easing.smoothstep((edgeOn - 0.1) / 0.35)
            let shut = StageMotion.hingeShutAngle * fold
            let moving = turn > 0 && turn < 1
            if turn < 0.5 {
                let opacity = visible * (1 - covered)
                if opacity > 0.001 {
                    result.append(HingeInstance(page: k, back: false, angle: min(degrees + shut, 90), opacity: opacity,
                                                z: moving ? 2 : 1))
                }
            } else {
                let landed = Easing.smoothstep((turn - 0.5) / 0.5)
                let opacity = visible * backOpacity(landed) * (1 - covered)
                if opacity > 0.001 {
                    result.append(HingeInstance(page: k, back: true, angle: max(degrees - 180 - shut, -90), opacity: opacity,
                                                z: moving ? 2 : 0))
                }
            }
        }
        return result
    }

    /// A word's pose as it arrives: its ink (opacity), its swing about the
    /// spine (degrees, 0 flat; the spring takes it a little past flat and
    /// back), its scale (the focal word bursts in oversized and settles,
    /// then grows a little while held) and its blur (0...1, the burst's
    /// speed). Each lands on the word's onset; `groupStart` is when the
    /// quick run it belongs to swings in as one (its own onset otherwise).
    static func hingePose(_ entrance: HingeEntrance, start: Double, groupStart: Double, held: Double?, at time: Double,
                          speed: Double, reduceMotion: Bool)
        -> (ink: Double, swing: Double, grow: CGFloat, blur: Double) {
        let age = time - (start - StageMotion.lead)
        if reduceMotion {
            return (Easing.smoothstep(age / WallpaperMotion.reducedDissolve), 0, 1, 0)
        }
        let pace = 1 + (min(3, max(1, speed)) - 1) * 0.5
        let inked = Easing.smoothstep(age / (StageMotion.hingeInk / pace))
        switch entrance {
        case .ink:
            return (inked, 0, 1, 0)
        case .flip:
            // The shared arrival spring: a quick flip open with a little overshoot.
            let open = StageMotion.arrival(groupStart, at: time, speed: speed)
            return (inked, StageMotion.hingeFlipAngle * (1 - open), 1, 0)
        case .swing:
            let open = hingeSpring(age, rise: StageMotion.arrivalRise / StageMotion.hingeSwingPace / pace)
            let t = min(max(age / (StageMotion.hingeSwing / pace), 0), 1)
            let settle = 1 - (1 - t) * (1 - t) * (1 - t)
            var grow = 1 + StageMotion.hingeBurst * CGFloat(1 - settle)
            if let held, held > 0 {
                grow *= 1 + StageMotion.hingeHeldGrowth * CGFloat(hingeEaseInOut((time - start) / held))
            }
            // Inked by the first third of the swing, eased into full strength
            // (clipped, it stopped there at up to 20 a second in one frame).
            return (Easing.smoothstep(max(0, open) * 3), StageMotion.hingeSwingAngle * (1 - open), grow, 1 - settle)
        }
    }

    /// The arrival spring (as `StageMotion.arrival`: about 8% overshoot,
    /// from rest) with its own rise time.
    static func hingeSpring(_ age: Double, rise: Double) -> Double {
        vc_spring_step(age, VCSpring(omega: 3.36 / max(rise, 0.01), zeta: StageMotion.arrivalDamping))
    }

    /// Ease-in (cubic): the book closing and leaving, accelerating.
    static func hingeEaseIn(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t
    }

    /// Ease-out (exponential): arrivals.
    static func hingeEaseOut(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t >= 1 ? 1 : 1 - pow(2, -10 * t)
    }

    /// Ease-in-out (cubic): turns, and a held word's growth.
    static func hingeEaseInOut(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    func hinge(_ runs: [StageRun]) -> some View {
        let phrasing = phrasing(runs)
        let pages = Self.hingePages(phrasing)
        let rtl = phrasing.rightToLeft
        let u = unit
        let width = stageSize.width, height = stageSize.height
        // Inside a run every line opens on the same spine, in the middle, so
        // a page turning over from one line lands on the spine the next
        // line's page lies against.
        let spine = Self.hingeSpine(width: width, single: pages.count == 1 && !Self.hingeCarries(carry),
                                    rightToLeft: rtl)
        // The side a page is sung on, and the side it turns over to.
        let own: HingeSide = rtl ? .left : .right
        let other: HingeSide = rtl ? .right : .left
        let speed = lineSpeed
        let starts: [Double] = pages.map { page in page.map { phrasing.phrases[$0].start }.min() ?? 0 }
        let turns = Self.hingeTurns(pageStarts: starts, lineTimed: phrasing.lineTimed, exitStart: exitStart, at: time,
                                    speed: speed, carry: carry)
        let exit = Self.hingeExit(exitStart: exitStart, at: time, carried: carry?.outgoing != nil)
        let begun = starts.map { phrasing.lineTimed || time >= $0 - StageMotion.lead }
        let instances = Self.hingeInstances(turns: turns, begun: begun, exit: (exit.fold, exit.readFade),
                                            reduceMotion: reduceMotion)
            .sorted { $0.z < $1.z }
        // The book moves only in the reading direction: in, still moving,
        // as the line arrives; off, accelerating, as it leaves.
        let entry = carry?.incoming == nil ? Self.hingeEntry(firstStart: starts.min() ?? 0, at: time) : 0
        let drift = reduceMotion ? 0 : CGFloat(entry - exit.travel) * width * StageMotion.hingeExitTravel * (rtl ? -1 : 1)
        // A turn swings the page's free edge up out of the stage, over the spine.
        let sign: Double = rtl ? -1 : 1
        return ZStack(alignment: .topLeading) {
            ForEach(instances) { instance in
                let side = instance.back ? other : own
                let room = Self.hingePageWidth(width: width, spine: spine, side: side, unit: u)
                let gutter = u * StageMotion.hingeGutter
                let pageWidth = room + gutter
                let minX = side == .right ? spine : spine - pageWidth
                hingePage(pages[instance.page], runs: runs, phrasing: phrasing, side: side, room: room,
                          live: !instance.back, speed: speed)
                    .padding(side == .right ? .leading : .trailing, gutter)
                    .frame(width: pageWidth, height: height, alignment: side == .right ? .leading : .trailing)
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : sign * instance.angle), axis: (x: 0, y: 1, z: 0),
                                      anchor: side == .right ? .leading : .trailing, perspective: 0.45)
                    .opacity(instance.opacity)
                    .offset(x: minX)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .offset(x: drift)
        // Reduce Motion: no fold or travel; the line fades as every other does.
        .opacity(reduceMotion ? 1 - leave : exit.opacity)
        // Inside a run this line's page lies under the last line's turning
        // page, drawn above it, and shows as that page lifts off.
        .opacity(carry?.incoming.map { StageMotion.hingeUncovered($0, at: time) } ?? 1)
    }

    /// One page: its slabs (one phrase each) stacked, flush to the spine.
    /// `live` is false on a page that has turned over: its words are drawn
    /// settled (they were all sung before it turned).
    private func hingePage(_ page: [Int], runs: [StageRun], phrasing: StagePhrasing, side: HingeSide, room: CGFloat,
                           live: Bool, speed: Double) -> some View {
        let u = unit
        let alignment: HorizontalAlignment = side == .right ? .leading : .trailing
        let slabs = page.map { phrasing.phrases[$0] }
        let shape = slabs.map { phrase -> (head: Bool, foot: Bool, focalReading: Bool, smallReading: Bool) in
            let others = phrase.runs.filter { $0 != phrase.focal }
            return (phrase.focal > phrase.runs.lowerBound, phrase.focal < phrase.runs.upperBound - 1,
                    Self.reading(of: runs[phrase.focal], in: readings) != nil,
                    others.contains { Self.reading(of: runs[$0], in: readings) != nil })
        }
        let held = slabs.count == 1 && phrasing.words.indices.contains(slabs[0].focal) && phrasing.words[slabs[0].focal].isHeld
        let focalSize = Self.hingeFocalSize(slabs: shape, held: held, unit: u, stageHeight: stageSize.height)
        return VStack(alignment: alignment, spacing: u * 0.5) {
            ForEach(slabs, id: \.index) { phrase in
                VStack(alignment: alignment, spacing: u * 0.06) {
                    if phrase.focal > phrase.runs.lowerBound {
                        hingeLine(Array(phrase.runs.lowerBound..<phrase.focal), runs: runs, phrasing: phrasing, side: side,
                                  room: room, live: live, speed: speed)
                    }
                    hingeWord(runs[phrase.focal], runs: runs, phrasing: phrasing, size: focalSize, side: side, room: room, live: live,
                              speed: speed)
                    if phrase.focal < phrase.runs.upperBound - 1 {
                        hingeLine(Array((phrase.focal + 1)..<phrase.runs.upperBound), runs: runs, phrasing: phrasing,
                                  side: side, room: room, live: live, speed: speed)
                    }
                }
            }
        }
    }

    /// A small line of type at a page's head or foot, in reading order.
    private func hingeLine(_ ids: [Int], runs: [StageRun], phrasing: StagePhrasing, side: HingeSide, room: CGFloat,
                           live: Bool, speed: Double) -> some View {
        let small = Self.hingeSmallSize(unit: unit)
        let ordered = phrasing.rightToLeft ? Array(ids.reversed()) : ids
        return HStack(alignment: .top, spacing: small * 0.34) {
            ForEach(ordered, id: \.self) { id in
                hingeWord(runs[id], runs: runs, phrasing: phrasing, size: small, side: side, room: room, live: live, speed: speed)
            }
        }
        .frame(maxWidth: room, alignment: side == .right ? .leading : .trailing)
    }

    /// One word, set in caps at `size`, arriving by its role.
    private func hingeWord(_ run: StageRun, runs: [StageRun], phrasing: StagePhrasing, size: CGFloat, side: HingeSide, room: CGFloat,
                           live: Bool, speed: Double) -> some View {
        let info = phrasing.words.indices.contains(run.id) ? phrasing.words[run.id] : nil
        let entrance = info.map(Self.hingeEntrance) ?? .ink
        // As small as it must be: a long compound or a link used to end in "…".
        let shrink: CGFloat = StageWordFit.floor
        let groupStart: Double = {
            guard let group = info?.runGroup else { return run.start }
            return phrasing.words.filter { $0.runGroup == group && runs.indices.contains($0.run) }
                .map { runs[$0.run].start }.min() ?? run.start
        }()
        let held: Double? = info.flatMap { $0.isHeld ? $0.duration : nil }
        let pose: (ink: Double, swing: Double, grow: CGFloat, blur: Double) = phrasing.lineTimed || !live
            ? (time >= run.start - StageMotion.lead ? 1 : 0, 0, held == nil ? 1 : 1 + StageMotion.hingeHeldGrowth, 0)
            : Self.hingePose(entrance, start: run.start, groupStart: groupStart, held: held, at: time, speed: speed,
                             reduceMotion: reduceMotion)
        let sample = sample(run, of: phrasing.words.count)
        let tile = tiled(run)
        let spineAnchor: UnitPoint = side == .right ? .leading : .trailing
        let swingSign: Double = side == .right ? -1 : 1
        return HingeCap(limit: room) {
            withReading(run, size: size, colour: sample.reading, alignment: side == .right ? .leading : .trailing,
                        maxWidth: room, ratio: Self.hingeReadingRatio) {
                ZStack {
                    // Sung sweep: grey, swept white as it is sung.
                    if let swept = sweep(run, sample, tile: tile), swept < 1 {
                        word(run, tile ? tileRest(run, sample, ink.tileText) : sample.rest, uppercase: true, size: size).livelyLetters()
                        word(run, tile ? ink.tileText : sample.sung, uppercase: true, size: size).livelyLetters(particles: false)
                            .stageSweep(swept, text: run.text, moving: moves(run), size: size)
                    } else {
                        word(run, tile ? ink.tileText : sample.sung, uppercase: true, size: size).livelyLetters()
                    }
                }
                    .font(font(size, hero: true, id: run.id))
                    .lineLimit(1).minimumScaleFactor(shrink)
                    .background { tileBackground(tile, size: size, run: run) }
                    .highlightLayer(tile)
            }
        }
        .lyricShadow(tile ? 0 : 0.3, radius: max(2, size * 0.06), y: 2)
        // An action travels in ems of the word as drawn: a word too wide for
        // its page is drawn smaller than `size`, and moved by `size` it
        // dipped off the stage and leapt onto the line above.
        .wordAction(accent(run), start: run.start, end: run.end, time: time,
                    size: hingeDrawnSize(run, size: size, room: room, shrink: shrink), glow: sample.glow)
        // On its tile or pill, that moves, not the letters off it.
        .environment(\.lyricActionOnCard, tile)
        // Word presence, about the word's centre with its action; a word Hinge
        // swings or flips in keeps only its swell and leave.
        .modifier(entrance == .ink ? presence(run, size: size, speed: speed, live: live && !phrasing.lineTimed)
                  : landedPresence(run, size: size, live: live && !phrasing.lineTimed))
        // The burst grows about a point a quarter in from the spine, so a big
        // word does not run far past the page's outer margin.
        .scaleEffect(pose.grow, anchor: UnitPoint(x: side == .right ? 0.25 : 0.75, y: 0.6))
        .blur(radius: pose.blur > 0.01 ? size * 0.07 * CGFloat(pose.blur) : 0)
        .rotation3DEffect(.degrees(swingSign * pose.swing), axis: (x: 0, y: 1, z: 0), anchor: spineAnchor,
                          perspective: 0.5)
        .opacity(pose.ink)
    }

}

extension StageLyricView {
    /// The size a word is drawn at on its page: `size`, shrunk to fit
    /// `room` (to no less than `shrink` of it) when its capitals are wider,
    /// as `minimumScaleFactor` shrinks it. Measured in the word's own face.
    func hingeDrawnSize(_ run: StageRun, size: CGFloat, room: CGFloat, shrink: CGFloat) -> CGFloat {
        let face = settings.lyricMeasureFace(size: size, hero: true, mood: mood, seed: UInt64(abs(seed &+ run.id)),
                                             text: run.text)
        return Self.hingeFitted(size: size, width: Self.typeWidth(run.text.uppercased(), face: face), room: room,
                                shrink: shrink)
    }

    static func hingeFitted(size: CGFloat, width: CGFloat, room: CGFloat, shrink: CGFloat) -> CGFloat {
        guard width > room, width > 0, room > 0 else { return size }
        return size * max(shrink, room / width)
    }

    static func typeWidth(_ text: String, face: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): face]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}

/// Hinge: a word at its own width, never wider than `limit` (its page):
/// a word too wide is offered the limit and shrinks to it. Its reading
/// is then measured under the word, not across the whole page.
struct HingeCap: Layout {
    var limit: CGFloat

    private func width(_ subview: LayoutSubview) -> CGFloat {
        min(subview.sizeThatFits(.unspecified).width, limit)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        return subview.sizeThatFits(ProposedViewSize(width: width(subview), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                      proposal: ProposedViewSize(width: width(subview), height: nil))
    }
}

extension StageMotion {
    /// Hinge: a page turning over on the spine.
    static let hingeTurn = 0.62
    /// Hinge's exit: the pages folding shut (accelerating), how far shut
    /// they fold (a hair short of edge-on, so the closed spine is seen), the
    /// read page fading as the fold starts, and the closed book receding.
    static let hingeClose = 0.4
    static let hingeShutAngle = 86.0
    static let hingeReadGone = 0.15
    static let hingeRecede = 0.15
    /// Hinge: how far (a share of the stage's width) the book travels as it
    /// leaves, and as the next line's book arrives, decelerating.
    static let hingeExitTravel: CGFloat = 0.12
    static let hingeArrive = 0.45
    /// Hinge: a page starts to turn this long before the next page's first word arrives.
    static let hingeTurnLead = 0.12
    /// Hinge: the focal word's burst settling (scale and blur), and its
    /// swing's pace against the shared arrival spring (a big word swings a
    /// little slower than a small one flips).
    static let hingeSwing = 0.42
    static let hingeSwingPace = 0.75
    /// Hinge: the focal word's starting angle, standing out of the page,
    /// and how oversized it bursts in.
    static let hingeSwingAngle = 84.0
    static let hingeBurst: CGFloat = 0.4
    /// Hinge: a small content word's flip, and any small word's ink.
    static let hingeFlipAngle = 70.0
    static let hingeInk = 0.1
    /// Hinge: how much a held focal word grows over its held time.
    static let hingeHeldGrowth: CGFloat = 0.045
    /// Hinge: the two pages of a line-timed spread open this far apart.
    static let hingeSpreadStagger = 0.08
    /// Hinge: a page once read (turned over), and the 5% safe margin, and
    /// the gutter on each side of the spine (in type units).
    static let hingeReadDim = 0.38
    static let hingeMargin: CGFloat = 0.05
    static let hingeGutter: CGFloat = 0.18
}
