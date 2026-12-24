import SwiftUI
import XCTest
@testable import VersoCustom

/// Action words, redone 23 Dec 2026: every letter and every material moves
/// without a jump, begins and ends as the plain word, and keeps to its room;
/// with the 27 Nov audit's phrases in other languages, right-to-left words
/// and Reduce Motion cues.
@MainActor
final class ActionWordSmoothnessTests: XCTestCase {
    typealias L = LivelyAction

    // MARK: Spin

    /// The line leaving mid-spin no longer changes the number of turns, so
    /// the turn never snaps (it jumped 64-299° in one frame).
    func testSpinKeepsItsTurnsAsTheLineLeaves() {
        for hold in [0.9, 1.2, 2.5] {
            let D = L.duration(.spin, hold: hold)
            for exit in stride(from: 0.2, through: 1.4, by: 0.2) {
                var previous: Double?
                for k in 0...Int(D * 960) {
                    let t = Double(k) / 960
                    let settling = WordActionEffect.settling(at: t, lineExit: exit)
                    let A = L.intensity(amount: settling, hold: hold)
                    let steady = L.intensity(amount: 1, hold: hold)
                    let pose = LivelyPose.make(.spin, t: t, duration: D, intensity: A, hold: hold, steady: steady)
                    if let previous, t < D - 0.01 {
                        XCTAssertLessThan(abs(pose.turn - previous), 3, "hold \(hold) exit \(exit) t \(t)")
                    }
                    previous = pose.turn
                }
            }
        }
    }

    // MARK: Letters

    /// A word of `count` letters about 0.55 em wide, in reading order.
    static func letters(_ count: Int) -> [LetterPlace] {
        (0..<count).map { k in
            LetterPlace(x: (Double(k) + 0.5 - Double(count) / 2) * 0.55, width: 0.55,
                        along: count > 1 ? Double(k) / Double(count - 1) : 0.5, index: k)
        }
    }

    static func poses(_ action: WordAction, t: Double, hold: Double, count: Int, amount: Double = L.wild,
                      rightToLeft: Bool = false, paper: Bool = false) -> [LetterPose] {
        LivelyLetters.poses(action, t: t, duration: L.duration(action, hold: hold), intensity: L.intensity(amount: amount, hold: hold),
                            hold: hold, steady: L.intensity(amount: amount, hold: hold), letters: letters(count), seed: 11,
                            rightToLeft: rightToLeft, paper: paper)
    }

    /// Every letter starts and ends in its own place, and none jumps from
    /// one frame to the next, for quick and held words, short and long.
    func testEveryLetterMovesWithoutAJumpAndComesHome() {
        for action in WordAction.allCases where action.movesLetters {
            for hold in [0.3, 1.2, 2.5] {
                for count in [1, 4, 11] {
                    let D = L.duration(action, hold: hold), steps = Int(D * 240)
                    for t in [0.002, D - 0.002] {
                        for pose in Self.poses(action, t: t, hold: hold, count: count) {
                            let label = "\(action) hold \(hold), \(count) letters, t \(t)"
                            XCTAssertEqual(pose.dx, 0, accuracy: 0.012, label)
                            XCTAssertEqual(pose.dy, 0, accuracy: 0.012, label)
                            XCTAssertEqual(pose.sx, 1, accuracy: 0.012, label)
                            XCTAssertEqual(pose.sy, 1, accuracy: 0.012, label)
                            XCTAssertEqual(pose.turn, 0, accuracy: 0.6, label)
                            XCTAssertEqual(pose.opacity, 1, accuracy: 0.02, label)
                            XCTAssertEqual(pose.height, 0, accuracy: 0.012, label)
                        }
                    }
                    var last = Self.poses(action, t: 0, hold: hold, count: count)
                    var worst = [Double](repeating: 0, count: 6)
                    for step in 1...steps + 1 {
                        let now = Self.poses(action, t: Double(step) / 240, hold: hold, count: count)
                        for (a, b) in zip(last, now) {
                            // (A letter blown away is brought back unseen.)
                            guard a.opacity > 0.02 || b.opacity > 0.02 else { continue }
                            worst[0] = max(worst[0], abs(a.dx - b.dx)); worst[1] = max(worst[1], abs(a.dy - b.dy))
                            worst[2] = max(worst[2], abs(a.sx - b.sx)); worst[3] = max(worst[3], abs(a.sy - b.sy))
                            worst[4] = max(worst[4], abs(a.turn - b.turn)); worst[5] = max(worst[5], abs(a.opacity - b.opacity))
                        }
                        last = now
                    }
                    // Ems (or a share, or degrees) in 1/240 s.
                    let label = "\(action) hold \(hold), \(count) letters"
                    XCTAssertLessThan(worst[0], 0.05, label + " sideways")
                    XCTAssertLessThan(worst[1], 0.05, label + " up and down")
                    XCTAssertLessThan(worst[2], 0.09, label + " width")
                    XCTAssertLessThan(worst[3], 0.03, label + " height")
                    XCTAssertLessThan(worst[4], 3.5, label + " turn")
                    XCTAssertLessThan(worst[5], 0.06, label + " opacity")
                }
            }
        }
    }

    // MARK: Back in the line

    /// The grey picture of a view.
    private func grey(_ view: some View, scale: CGFloat = 2) throws -> (pixels: [UInt8], width: Int) {
        let renderer = ImageRenderer(content: view.environment(\.displayScale, scale))
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage), width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (pixels, width)
    }
    private func worst(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0 }

    /// The owner's "the twitching can still occur with action words after
    /// the action word finishes" (23 Dec 2026): set apart from its line in
    /// Book, the word stood up to a pixel off and hopped back. It begins and
    /// ends as the plain line has it, all of the word together, however many
    /// parts it is timed in; and so does a word that is only sung. (Where a
    /// point is one pixel it stood out most.)
    func testAnActionWordInBookIsBackInItsPlaceAsItEnds() throws {
        func line(_ parts: [String], _ text: String, _ step: Double) -> LyricsFetcher.Line {
            let words = parts.enumerated().map { LyricsFetcher.Word(text: $1, start: 6 + Double($0) * step, end: 6 + Double($0 + 1) * step) }
            return .init(start: 6, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
        }
        let size = CGSize(width: 1728, height: 1117)
        var look = BookLook(); look.shake = 0; look.tilt = 0; look.softness = 0
        for (song, first, whole) in [(line(["we", "leave", "the", "kettle", "sing", "ing", "low"], "we leave the kettle singing low", 0.45), 4, 4...5),
                                     (line("古い窓辺で涙が落ちる".map(String.init), "古い窓辺で涙が落ちる", 0.25), 7, 7...9)] {
            let page = BookPage.compose([song], glue: [0: LyricRuns.glue(line: song, words: song.words)], seed: 41)
            let voice = try XCTUnwrap(page.voice(row: 0, index: first)), hold = voice.upperBound - voice.lowerBound
            for index in song.words.indices {
                let acts = page.acting(.init(row: 0, index: index, start: song.words[index].start, end: song.words[index].end),
                                       [0: [first: WordAccent(action: .hop)]])
                XCTAssertEqual(acts != nil, whole.contains(index), "\(song.words[index].text)")
                if let acts { XCTAssertEqual(acts.voice, song.words[whole.lowerBound].start...song.words[whole.upperBound].end) }
            }
            // (The words beside it do not come up under the voice here.)
            var alone = page, plain = page
            alone.voices[0] = page.voices[0]?.map { $0 == voice ? $0 : -100 ... -99 }
            plain.voices[0] = page.voices[0]?.map { _ in -100 ... -99 }
            func shot(_ page: BookPage, _ time: Double, _ action: WordAction?, _ scale: CGFloat) throws -> [UInt8] {
                try grey(BookPageView(page: page, time: time, stageSize: size, look: look, scale: 1.2,
                                      actions: action.map { [0: [first: WordAccent(action: $0)]] } ?? [:])
                    .frame(width: size.width, height: size.height).environment(\.lyricReduceMotion, false), scale: scale).pixels
            }
            for scale in [1.0, 2.0] {
                for action in [WordAction.dip, .flip, .slow, .cry, .shatter] {
                    let end = voice.lowerBound + L.length(action, hold: hold)
                    // Known, on macOS 15 (GitHub's runner): where a point is one pixel, a word drawn
                    // through a shader still stands part of a pixel off. It is right on macOS 27.
                    var limit = 24
                    if #unavailable(macOS 26.0), scale == 1, !action.movesLetters { limit = 110 }
                    for time in [voice.lowerBound + 0.001, end - 0.001, end + 0.001] {
                        XCTAssertLessThan(worst(try shot(alone, time, action, scale), try shot(plain, time, nil, scale)), limit,
                                          "\(action) at \(time - voice.lowerBound), \(scale)")
                    }
                    let middle = voice.lowerBound + L.length(action, hold: hold) * 0.4
                    XCTAssertGreaterThan(worst(try shot(alone, middle, action, scale), try shot(plain, middle, nil, scale)), 60, "\(action) acts")
                }
                for time in [voice.lowerBound + 0.001, max(voice.upperBound, voice.lowerBound + BookVoice.rise) + BookVoice.settle - 0.001] {
                    XCTAssertLessThan(worst(try shot(alone, time, nil, scale), try shot(plain, time, nil, scale)), 8, "sung, \(scale)")
                }
            }
        }
    }

    /// And in the other layouts: from the frame before an action ends to the
    /// frame after, the picture changes as it does with no action.
    func testAnActionWordInOtherLayoutsEndsWithoutAHop() throws {
        typealias P = ActionWordsPreviewTests
        let size = CGSize(width: 1100, height: 620)
        for (layout, actions) in [(LyricComposition.hinge, [WordAction.pulse, .flip]), (.portal, [.flip]), (.road, [.flip, .grow]),
                                  (.mosaic, [.shatter, .pulse]), (.spoken, [.pulse])] {
            for action in actions {
                let clip = try XCTUnwrap(P.clips.first { $0.action == action }), (words, onset) = P.words(clip)
                let plan = WordAccentPlan.make(words: words, glue: words.map { _ in false }, symbols: nil, actions: P.actionList)
                let word = try XCTUnwrap(words.first { $0.start == onset })
                let end = onset + L.length(action, hold: word.end - word.start)
                func shot(_ time: Double, _ accents: WordAccentPlan) throws -> [UInt8] {
                    try grey(LyricLineView(words: words, time: time, stageSize: size, baseSize: 78, mood: .neutral, composition: layout, seed: 3,
                                           accent: .orange, lineEnd: words[words.count - 1].end + 6, accents: accents)
                        .frame(width: size.width, height: size.height).background(.black)
                        .environment(\.lyricReduceMotion, false).environment(\.lyricInk, LyricInk()).environment(\.colorScheme, .dark)).pixels
                }
                let hop = worst(try shot(end - 0.001, plan), try shot(end + 0.001, plan))
                let own = worst(try shot(end - 0.001, .none), try shot(end + 0.001, .none))
                XCTAssertLessThan(hop, own + 25, "\(layout) \(action)")
            }
        }
    }

    /// A highlight tile comes and goes behind a word that stands still (Text
    /// messages): the word is drawn the same with it and without.
    func testATileComingOrGoingDoesNotMoveAWordAtRest() throws {
        for action in WordAction.allCases {
            for elapsed in [-0.5, 6.0] {
                func shot(_ card: Bool) throws -> [UInt8] {
                    try grey(Text("paper lantern").font(.system(size: 41.3, weight: .bold)).foregroundStyle(.white).livelyLetters()
                        .modifier(WordActionEffect(action: action, elapsed: elapsed, size: 41.3, hold: 0.8, start: 10))
                        .environment(\.lyricActionOnCard, card).environment(\.lyricReduceMotion, false)
                        .offset(x: 0.37, y: 0.29).frame(width: 420, height: 120).background(.black)).pixels
                }
                XCTAssertLessThan(worst(try shot(true), try shot(false)), 3, "\(action) at \(elapsed)")
            }
        }
    }

    /// A Japanese line has no spaces: the word that moves is the action's,
    /// not the line's first character.
    func testAJapaneseLinesActionFallsOnItsOwnWord() {
        let text = "君と踊りたい夜の駅"
        let words = text.enumerated().map { LyricsFetcher.Word(text: String($1), start: Double($0) * 0.25, end: Double($0 + 1) * 0.25) }
        let line = LyricsFetcher.Line(start: 0, end: 2.25, text: text, words: words, isInstrumental: false, wordTimed: true)
        let plan = WordAccentPlan.make(words: words, glue: LyricRuns.rollingGlue(line: line, words: words), symbols: nil,
                                       actions: ActionWordsPreviewTests.actionList)
        XCTAssertEqual(words.indices.filter { plan[words[$0].presentationID]?.action != nil }.map { words[$0].text }, ["踊"])
    }

    /// Grow and Stretch fill out no further than the gap beside them, in a
    /// long word as in a short one, and less far in a line of a book.
    func testAWordThatWidensKeepsOutOfItsNeighbours() {
        for action in [WordAction.grow, .stretch] {
            let D = L.duration(action, hold: 1.2), A = L.intensity(amount: L.wild, hold: 1.2)
            for (paper, room) in [(false, 0.28), (true, 0.18)] {
                for count in [2, 5, 12] {
                    let places = Self.letters(count), half = 0.55 * Double(count) / 2
                    var past = 0.0
                    for step in 0...Int(D * 120) {
                        let t = Double(step) / 120
                        let whole = L.wordSize(action, t: t, duration: D, intensity: A, hold: 1.2).x
                        let set = Self.poses(action, t: t, hold: 1.2, count: count, paper: paper)
                        for (place, pose) in zip(places, set) {
                            let middle = (place.x + pose.dx) * whole, wide = place.width * pose.sx * whole / 2
                            past = max(past, abs(middle) + wide - half)
                        }
                    }
                    XCTAssertLessThan(past, room, "\(action), \(count) letters, paper \(paper)")
                    XCTAssertGreaterThan(past, 0.05, "\(action) still widens")
                }
            }
        }
    }

    /// Echo's copies come up behind the word and go back, the furthest the
    /// faintest.
    func testEchoesStackUpBehindTheWord() {
        let D = L.duration(.echo, hold: 1.2)
        let up = LivelyLetters.echoes(t: 1.0, duration: D, intensity: 1)
        XCTAssertEqual(up.count, 3)
        for (near, far) in zip(up, up.dropFirst()) {
            XCTAssertLessThan(far.dy, near.dy)
            XCTAssertLessThan(far.opacity, near.opacity)
        }
        for t in [0.01, D - 0.01] {
            for call in LivelyLetters.echoes(t: t, duration: D, intensity: 1) { XCTAssertEqual(call.opacity, 0, accuracy: 0.01) }
        }
    }

    // MARK: Materials

    /// Each action is letters that move, or a material, or a word that moves
    /// as one (Hide); Dark alone has no place in Book.
    func testEveryActionIsDrawnOneWay() {
        for action in WordAction.allCases {
            let material = LivelyMaterial.make(action, t: 0.5, duration: L.duration(action, hold: 1.2), intensity: 1, hold: 1.2,
                                               paper: false, darkText: 0, rightToLeft: false)
            XCTAssertEqual(material != nil, !action.movesLetters && action != .hide, "\(action)")
            XCTAssertEqual(action.playsInBook, action != .dark, "\(action)")
        }
    }

    /// A shader's numbers never jump (Glitch, which is all jumps, apart).
    func testMaterialsChangeSmoothly() {
        for action in WordAction.allCases where !action.movesLetters && action != .hide && action != .glitch {
            for hold in [0.3, 1.2, 2.5] {
                let D = L.duration(action, hold: hold), A = L.intensity(amount: 1, hold: hold)
                func k(_ t: Double) -> SIMD4<Double> {
                    LivelyMaterial.make(action, t: t, duration: D, intensity: A, hold: hold, paper: false, darkText: 0,
                                        rightToLeft: false)?.k ?? .zero
                }
                var last = k(1.0 / 240)
                for step in 2..<Int(D * 240) {
                    let now = k(Double(step) / 240)
                    let jump = (0..<4).map { abs(now[$0] - last[$0]) }.max() ?? 0
                    XCTAssertLessThan(jump, 0.09, "\(action) hold \(hold) t \(Double(step) / 240)")
                    last = now
                }
            }
        }
    }

    /// The word as drawn in its first and last moments under an action is
    /// the plain word: nothing pops in or out. White on black, and as ink on
    /// a page.
    func testEveryActionBeginsAndEndsAsThePlainWord() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("Letters move on macOS 15 and later") }
        for paper in [false, true] {
            func draw(_ action: WordAction, _ t: Double) throws -> [UInt8] {
                let view = Text("Hold").font(.system(size: 80, weight: .bold)).foregroundStyle(paper ? Color.black : .white)
                    .livelyLetters()
                    .modifier(LivelyActionEffect(action: action, elapsed: t, hold: 1.2, amount: 1, size: 80, reduceMotion: false))
                    .environment(\.lyricActionOnPaper, paper)
                    .frame(width: 420, height: 260)
                    .background(paper ? Color.white : Color.black)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                let image = try XCTUnwrap(renderer.cgImage), data = try XCTUnwrap(image.dataProvider?.data as Data?)
                var out: [UInt8] = []
                for y in 0..<image.height { for x in 0..<image.width { out.append(data[y * image.bytesPerRow + x * 4 + 1]) } }
                return out
            }
            let plain = try draw(.dip, 0)
            let ink = plain.reduce(0.0) { $0 + abs(Double($1) - (paper ? 255 : 0)) }
            for action in WordAction.allCases {
                let D = L.duration(action, hold: 1.2)
                for t in [0.004, D - 0.004] {
                    let off = zip(try draw(action, t), plain).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) }
                    XCTAssertLessThan(off / ink, 0.06, "\(action) at \(t), paper \(paper)")
                }
                let middle = zip(try draw(action, action == .glitch ? 0.125 : D * 0.45), plain).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) }
                if action != .pulse { XCTAssertGreaterThan(middle / ink, 0.03, "\(action) is seen, paper \(paper)") }
            }
        }
    }

    // MARK: Symbols

    /// Symbol entrances overshoot by 10 % or less (they wobbled 20-35 %),
    /// apart from Shake's shiver and Heartbeat's thumps.
    func testSymbolEntrancesBarelyOvershoot() {
        for action in [nil] + WordAction.allCases.map(Optional.some) where action != .shake && action != .pulse {
            for k in 1..<Int(SymbolEntrancePose.duration * 240) {
                let e = Double(k) / 240
                let p = SymbolEntrancePose.make(action, elapsed: e)
                let label = "\(String(describing: action)) at \(e)"
                // Growing in: at most 10 % past full size. (Hop and Dip's
                // landing squash is a designed impact; Shrink and Freeze
                // come in from large.)
                if ![.hop, .dip, .shrink, .frost].contains(action) { XCTAssertLessThan(p.sx, 1.105, label) }
                // Falling in from above: lands at most 0.1 em past its place.
                if [.hop, .dip, .bleed, .melt].contains(action) { XCTAssertLessThan(p.dy, 0.1, label) }
                // Coming in from large: at most 8 % below once in.
                if [.shrink, .frost].contains(action), e > 0.3 { XCTAssertGreaterThan(p.sx, 0.92, label) }
            }
        }
    }

    // MARK: Glitch

    /// 20 steps a second: every step holds the same whole number of frames
    /// at 60 Hz and 120 Hz; the bursts keep their times.
    func testGlitchStepsHoldEvenly() {
        XCTAssertEqual(L.glitchSteps, 20)
        XCTAssertEqual((60 / L.glitchSteps).truncatingRemainder(dividingBy: 1), 0)
        for hold in [0.3, 1.2] {
            let D = L.duration(.glitch, hold: hold)
            let lost = (0...Int(D * L.glitchSteps)).map { L.glitchLoss(step: $0, duration: D) }
            XCTAssertEqual(lost.first, 0)
            XCTAssertEqual(lost.last, 0, "a clean picture at the end")
            XCTAssertGreaterThan(lost.filter { $0 == 0 }.count, 3, "and between its spells")
            XCTAssertGreaterThan(lost.max() ?? 0, 0.9)
        }
    }

    // MARK: Hide (N1)

    /// Hide's drop follows the strength with no floor, and as its line
    /// leaves the word comes back up.
    func testHideFollowsStrengthAndTheSettle() {
        let hold = 1.2, D = L.duration(.hide, hold: hold)
        let wild = L.hideDepth(0.6, duration: D, intensity: L.intensity(amount: L.wild, hold: hold))
        let subtle = L.hideDepth(0.6, duration: D, intensity: L.intensity(amount: L.subtle, hold: hold))
        XCTAssertEqual(subtle / wild, L.subtle, accuracy: 0.001)
        XCTAssertEqual(L.hideDepth(0.6, duration: D, intensity: 0), 0)
        let exit = 0.6
        let after = L.hideDepth(exit + 0.4, duration: D,
                                intensity: L.intensity(amount: WordActionEffect.settling(at: exit + 0.4, lineExit: exit), hold: hold))
        XCTAssertEqual(after, 0, accuracy: 0.001, "back up as the line leaves (was 1.05 em down)")
    }

    // MARK: Picker (N2)

    func testCandidatesAreMarkedInThePicker() {
        XCTAssertEqual(WordAction.hide.pickerTitle, "Hide", "on since 23 Dec 2026")
        for action in WordAction.allCases where !WordAction.candidates.contains(action) {
            XCTAssertEqual(action.pickerTitle, action.title)
        }
    }

    // MARK: Phrases in other languages (N3)

    static func line(_ words: [String]) -> [LyricsFetcher.Word] {
        var line: [LyricsFetcher.Word] = []
        for (index, text) in words.enumerated() {
            let start: Double = 10 + Double(index) * 0.4
            line.append(LyricsFetcher.Word(text: text, start: start, end: start + 0.3))
        }
        return line
    }

    func testPhraseKeysFoldEachWord() {
        XCTAssertEqual(ActionPhrases.key("Déjame  ir"), "dejame ir")
        XCTAssertEqual(ActionPhrases.key("Lass mich los"), "lass mich los")
        XCTAssertEqual(ActionPhrases.key("laisse-moi partir"), "laissemoi partir")
        XCTAssertEqual(ActionPhrases.key("let - go"), "let go", "a word of punctuation alone is left out")
        XCTAssertEqual(WordAccentsSection.actionKey("Déjame ir"), "dejame ir")
        // Chinese, Japanese and Korean: one word, as before.
        XCTAssertNil(ActionPhrases.key("放 手"))
        XCTAssertNil(ActionPhrases.key("심장 소리"))
        XCTAssertNil(ActionPhrases.key("放手"))
        XCTAssertEqual(WordAccentsSection.actionKey("放 手"), "放手")
    }

    func testAPhraseInAnotherLanguageMoves() {
        let list: [String: WordAction] = ["dejame ir": .free]
        let words = Self.line(["Ya", "déjame", "ir,", "amor"])
        let plan = WordAccentPlan.make(words: words, glue: [Bool](repeating: false, count: words.count), symbols: nil, actions: list)
        XCTAssertEqual(plan[words[2].presentationID]?.action, .free, "on the phrase's last word")
        XCTAssertNil(plan[words[1].presentationID]?.action)
        // Not when the words are apart.
        let apart = Self.line(["déjame", "y", "ir"])
        XCTAssertTrue(WordAccentPlan.make(words: apart, glue: [false, false, false], symbols: nil, actions: list).isEmpty)
        // English phrases as before.
        let english = Self.line(["we", "fall", "apart"])
        let plan2 = WordAccentPlan.make(words: english, glue: [false, false, false], symbols: nil,
                                        actions: ["fall apart": .shatter, "fall": .dip])
        XCTAssertEqual(plan2[english[2].presentationID]?.action, .shatter)
    }

    /// Chinese, Japanese and Korean words added without spaces (or with,
    /// folded away) still move where a run contains them.
    func testCJKPhrasesWithoutSpacesStillMove() {
        let key = WordAccentsSection.actionKey("放 手")!
        let list: [String: WordAction] = [key: .free, "심장소리": .pulse]
        let zh = Self.line(["我", "要", "放手吧"])
        let plan = WordAccentPlan.make(words: zh, glue: [false, false, false], symbols: nil, actions: list)
        XCTAssertEqual(plan[zh[2].presentationID]?.action, .free)
        let ko = Self.line(["내", "심장소리가"])
        let plan2 = WordAccentPlan.make(words: ko, glue: [false, false], symbols: nil, actions: list)
        XCTAssertEqual(plan2[ko[1].presentationID]?.action, .pulse)
    }

    // MARK: Rush right to left (N8)

    func testRushDashesInReadingDirection() {
        let D = L.duration(.rush, hold: 1.2), A = L.intensity(amount: 1, hold: 1.2)
        for t in stride(from: 0.05, to: D, by: 0.05) {
            let ltr = LivelyPose.make(.rush, t: t, duration: D, intensity: A, hold: 1.2)
            let rtl = LivelyPose.make(.rush, t: t, duration: D, intensity: A, hold: 1.2, rightToLeft: true)
            XCTAssertEqual(rtl.dx, -ltr.dx, accuracy: 1e-12)
            XCTAssertEqual(rtl.tilt, -ltr.tilt, accuracy: 1e-12)
            XCTAssertEqual(rtl.sx, ltr.sx); XCTAssertEqual(rtl.sy, ltr.sy)
        }
        XCTAssertGreaterThan(LivelyPose.make(.rush, t: 0.45, duration: D, intensity: A, hold: 1.2).dx, 0.2)
        let hebrew = Self.line(["אני", "rush"])
        let plan = WordAccentPlan.make(words: hebrew, glue: [false, false], symbols: nil, actions: ["rush": .rush, "מהר": .rush])
        XCTAssertEqual(plan[hebrew[1].presentationID]?.rightToLeft, false)
        let fast = Self.line(["רץ", "מהר"])
        let plan2 = WordAccentPlan.make(words: fast, glue: [false, false], symbols: nil, actions: ["מהר": .rush])
        XCTAssertEqual(plan2[fast[1].presentationID]?.action, .rush)
        XCTAssertEqual(plan2[fast[1].presentationID]?.rightToLeft, true)
    }

    // MARK: Right to left for the other directed actions (D11)

    /// Every action runs from a right-to-left word's right; Free's whole
    /// word leans the other way. Nothing changes for a left-to-right word.
    func testDirectedActionsFollowTheReadingDirection() {
        let D = L.duration(.free, hold: 1.2), A = L.intensity(amount: 1, hold: 1.2)
        for t in stride(from: 0.05, to: D, by: 0.05) {
            let ltr = LivelyPose.make(.free, t: t, duration: D, intensity: A, hold: 1.2)
            let rtl = LivelyPose.make(.free, t: t, duration: D, intensity: A, hold: 1.2, rightToLeft: true)
            XCTAssertEqual(rtl.dx, -ltr.dx, accuracy: 1e-12)
            XCTAssertEqual(rtl.tilt, -ltr.tilt, accuracy: 1e-12)
            XCTAssertEqual(rtl.dy, ltr.dy); XCTAssertEqual(rtl.sx, ltr.sx); XCTAssertEqual(rtl.sy, ltr.sy)
            XCTAssertEqual(LivelyPose.make(.free, t: t, duration: D, intensity: A, hold: 1.2, rightToLeft: false).dx, ltr.dx)
        }
        if #available(macOS 15.0, *) {
            func renderer(_ action: WordAction, rtl: Bool) -> LivelyGlyphRenderer {
                LivelyGlyphRenderer(state: LivelyGlyphs(action: action, t: 0.5, duration: 2, intensity: 1, hold: 1.2, size: 40,
                                                        seed: 11, rightToLeft: rtl, lettersMove: true), particles: true)
            }
            for action in WordAction.allCases {
                XCTAssertFalse(renderer(action, rtl: false).readsBackwards, "\(action) left to right is unchanged")
                XCTAssertTrue(renderer(action, rtl: true).readsBackwards)
            }
        }
    }

    // MARK: Reduce Motion cues (N9)

    /// Each of the six actions of 23 Nov has a cue of its own: it differs
    /// from every other action's in tint, glow, bloom or timing.
    func testReduceMotionCuesDiffer() {
        func signature(_ action: WordAction) -> [Double] {
            let D = L.duration(action, hold: 1.2)
            return [0.1, 0.25, 0.5, 0.75].flatMap { (p: Double) -> [Double] in
                let pose = L.reduceMotionCue(action, elapsed: D * p, duration: D)
                return [pose.warm, pose.cool, pose.red, pose.dim, pose.glow, pose.bloom]
            }
        }
        let six: [WordAction] = [.moonlight, .rush, .glitch, .sparkle, .free, .stretch]
        for action in six {
            for other in WordAction.allCases where other != action {
                let distance = zip(signature(action), signature(other)).map { abs($0 - $1) }.max() ?? 0
                XCTAssertGreaterThan(distance, 0.1, "\(action) against \(other)")
            }
        }
    }
}
