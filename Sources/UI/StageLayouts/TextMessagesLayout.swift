import AppKit
import SwiftUI

/// Text messages: the lyrics as a chat thread (owner note 4, picked 29 Nov
/// 2026). Each line is a message bubble that grows word by word as it is
/// sung, each word making its entrance into a bubble already its whole
/// size. Earlier bubbles scroll up and fade at the top. The singer changes
/// side each verse or chorus (`Sides`): grey on the left, as received
/// messages, violet on the right, as sent ones. Bracketed backing vocals
/// reply at full size from across their line's bubble. A gap in the
/// singing shows a typing bubble with three dots before the next line.
/// Word symbols become one colour-emoji reaction per bubble, on its corner.
///
/// It moves as Messages does (25 Dec 2026): the typing bubble itself grows
/// into the message, corners and all; the thread is pushed up from its foot,
/// each bubble a moment behind the one under it; a line of a word or two now
/// and then slams down, and knocks the thread; a held word swells its bubble;
/// and the sent side's colour belongs to the screen, so it shifts as a bubble
/// goes up it.
///
/// The bubble's shape and the reaction badge follow a common chat look:
/// big round corners, tight corners where one side's bubbles stack, and a
/// pill-shaped badge overlapping the bubble's outer bottom corner, ringed by a
/// gap cut through the bubble. Nothing else is borrowed: no names, avatars,
/// header, input bar or receipts.
///
/// Pure model first (`TextThread`), then the views. Every motion is a
/// function of the song's time, so a frame is the same however it is drawn.
enum TextThread {
    /// One word or glued run in a bubble.
    struct Word: Equatable {
        var text: String
        var start: Double
        var end: Double
        /// The key its accent and reading are planned under (the run's first visible token).
        var key: TimedWordKey
        var accent: WordAccent? = nil
        var reading: String? = nil

        var source: LyricsFetcher.Word { LyricsFetcher.Word(text: text, start: start, end: end) }
    }

    /// One bubble: a line's lead words, or one of its backing groups.
    struct Message: Equatable {
        var line: Int
        /// 0 for the lead words; 1, 2… for backing groups.
        var part: Int
        var words: [Word]
        var backing: Bool
        var wordTimed: Bool
        /// A translation's own bubble (`part` is `translationPart`): what it
        /// says. It replies from across its line's bubble, so it counts as
        /// `backing`, has no words, and arrives at `arrive`.
        var translation: String? = nil
        /// When the line it translates is sung until.
        var translates: Double? = nil
        /// What that line says, shown faintly over its reply (`ReplyQuote`).
        var quote: String? = nil
        /// Karaoke: when the whole bubble arrives, ahead of its singing
        /// (`KaraokeSchedule.Entry.appear`); nil arrives with its first word.
        var arrive: Double? = nil
        /// Karaoke: when the count of 3, 2, 1 into this line starts.
        var countdown: Double? = nil
        /// On the sent side (the right, violet). The thread sets it from the
        /// song's `Sides`; on its own a lead bubble is received and a
        /// backing reply or credit sent.
        var sent = false
        /// The song's chunk (verse or chorus) it belongs to (`Sides`): a
        /// reaction looks back only within it.
        var chunk = 0

        var start: Double { words.first?.start ?? arrive ?? 0 }
        /// Shown whole when it arrives (karaoke, or timed only by the line);
        /// otherwise it grows word by word.
        var whole: Bool { arrive != nil || !wordTimed }
        var end: Double { words.map(\.end).max() ?? start }
        var id: Int { line &* 32 &+ part }
    }

    struct Reaction: Equatable {
        var symbol: String
        var start: Double
        /// The word's action, if any: the emoji makes that action's symbol entrance.
        var action: WordAction? = nil
        var emoji: String? { TextThread.emoji(for: symbol) }
    }

    enum Element: Equatable {
        case message(Int)
        case typing(from: Double, to: Double)
    }

    // MARK: Building

    /// One line's bubbles: its lead words, then each bracketed backing
    /// group as a reply of its own (when the Backing vocals setting lifts
    /// them out). `accents` and `readings` are keyed as the line's planner
    /// keys them: by the first visible token of each glued run.
    /// Its translation is a reply too, across from the line (owner, 3 Dec:
    /// "reply to the original on the other side instead of being under it"),
    /// a moment after the line begins, in the order the replies come, with
    /// what it answers over it, as Instagram shows a reply. One
    /// that only repeats the line is left out.
    static func messages(line index: Int, words: [LyricsFetcher.Word], glue: [Bool], wordTimed: Bool,
                         liftsBacking: Bool, accents: WordAccentPlan = .none, readings: [TimedWordKey: String] = [:],
                         translation: String? = nil) -> [Message] {
        let parts: [(words: [LyricsFetcher.Word], glue: [Bool], backing: Bool)]
        if liftsBacking && wordTimed {
            let split = BackingVocals.split(words, glue: glue)
            parts = [(split.main, split.mainGlue, false)] + split.backing.map { ($0.words, $0.glue, true) }
        } else {
            parts = [(words, glue, false)]
        }
        var out: [Message] = []
        for (offset, part) in parts.enumerated() {
            let runs = Self.runs(part.words, glue: part.glue, accents: part.backing ? .none : accents,
                                 readings: part.backing ? [:] : readings)
            guard !runs.isEmpty else { continue }
            out.append(Message(line: index, part: offset, words: runs, backing: part.backing, wordTimed: wordTimed,
                               sent: part.backing))
        }
        if let lead = out.first(where: { !$0.backing }),
           let note = translation?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty,
           normalised(note) != normalised(words.map(\.text).joined()) {
            let reply = Message(line: index, part: translationPart, words: [], backing: true, wordTimed: false,
                                translation: note, translates: lead.end, quote: quoted(lead), arrive: lead.start + translationDelay, sent: true)
            out.insert(reply, at: out.firstIndex { $0.backing && $0.start > appear(reply) } ?? out.count)
        }
        return out
    }
    /// A bubble's words as one line of text: no spaces inside Japanese,
    /// Chinese or Thai.
    static func quoted(_ message: Message) -> String {
        message.words.reduce(into: "") { text, word in
            let joins = text.isEmpty || (LyricRuns.writtenWithoutSpaces(word.text) && LyricRuns.writtenWithoutSpaces(String(text.suffix(1))))
            text += (joins ? "" : " ") + word.text
        }
    }
    /// A translation's reply comes this long after its line's first word.
    static let translationDelay = 0.3
    /// Its part in its line, past any backing group's.
    static let translationPart = 31

    /// Glued tokens joined into one bubble word each (a syllable-timed
    /// "beau·ti·ful", a character-timed 夜空に); runs with nothing to read
    /// are left out.
    static func runs(_ words: [LyricsFetcher.Word], glue: [Bool], accents: WordAccentPlan,
                     readings: [TimedWordKey: String]) -> [Word] {
        LyricRuns.ranges(glue, count: words.count).compactMap { range in
            let tokens = Array(words[range])
            let text = tokens.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            guard LyricRuns.isVisible(text), let first = tokens.first, let last = tokens.last else { return nil }
            let lead = tokens.first { LyricRuns.isVisible($0.text) } ?? first
            // Each share already carries the space before it
            // (`LyricReadingPairs.shares`): joined with another, the romaji
            // was set with double spaces.
            let reading = tokens.compactMap { readings[$0.presentationID] }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Word(text: text, start: first.start, end: max(last.end, first.start), key: lead.presentationID,
                        accent: accents[lead.presentationID] ?? accents[first.presentationID],
                        reading: reading.isEmpty ? nil : reading)
        }
    }

    /// Karaoke: the bubbles of the lines that have arrived at `time` (at
    /// most `keep` back) and the next one, each arriving whole at its
    /// schedule's time, the lead with its countdown. Backing replies are
    /// lifted out as in the lyric layout; there are no reactions or action
    /// words in Karaoke. `songStart`: the first line is among them.
    static func karaoke(_ lines: [LyricsFetcher.Line], readings: [Int: [LyricsFetcher.Word]],
                        schedule: KaraokeSchedule, time: Double, keep: Int,
                        sides: Sides? = nil) -> (messages: [Message], songStart: Bool) {
        let entries = schedule.entries
        let arrived = entries.lastIndex { $0.appear <= time } ?? -1
        let low = max(0, arrived - keep), high = min(entries.count - 1, arrived + 1)
        guard !entries.isEmpty, low <= high else { return ([], true) }
        var messages: [Message] = []
        for entry in entries[low...high] where lines.indices.contains(entry.line) {
            let line = lines[entry.line]
            let glue = LyricRuns.glue(line: line, words: line.words)
            let pairs = LyricReadingPairs.shares(readings[entry.line], to: line.words, glue: glue)
            for var message in Self.messages(line: entry.line, words: line.words, glue: glue,
                                             wordTimed: line.wordTimed, liftsBacking: true, readings: pairs) {
                message.arrive = entry.appear
                message.countdown = message.backing ? nil : entry.countdown
                if let sides { message = sides.placed(message) }
                messages.append(message)
            }
        }
        return (messages, low == 0)
    }

    /// Which side each bubble of a song takes (owner, 1 Dec: "always
    /// alternate every like verse", and "credits, backing, duet always the
    /// opposite side of the main"). The main voice goes back and forth by
    /// chunk (`mainSent`); a backing reply, a credit and a duet's second
    /// singer always sit across from wherever the main voice is.
    struct Sides: Equatable {
        /// Sung rows whose main voice is on the sent side.
        var mainSent: Set<Int> = []
        /// Rows sung by a duet's second singer (`Line.Part.duet`).
        var duet: Set<Int> = []
        /// Each sung row's chunk, counting from 0.
        var chunks: [Int: Int] = [:]
        /// The row whose lead bubble a row's backing vocals answer: its own,
        /// or, for a row that is all backing vocals, the last one sung with
        /// lead words.
        var leads: [Int: Int] = [:]
        /// The sung rows and their starts, in order: a credit has no row,
        /// so it goes by the line being sung when it comes.
        var rows: [Int] = []
        var starts: [Double] = []

        /// Whether the main voice is on the sent side at `time`: the last
        /// sung row begun by then (the first, before the song starts).
        func mainSent(at time: Double) -> Bool {
            guard let first = rows.first else { return false }
            let index = starts.lastIndex { $0 <= time + 0.05 }
            return mainSent.contains(index.map { rows[$0] } ?? first)
        }

        /// `message` with its side and chunk set.
        func placed(_ message: Message) -> Message {
            var message = message
            message.sent = sent(message)
            message.chunk = message.line >= TextThread.creditLines ? 0 : chunks[message.line] ?? 0
            return message
        }

        /// Whether `message` sits on the sent side: a backing reply across
        /// from the lead bubble it answers (owner, 2 Dec: "on the opposite
        /// side to the corresponding main line"), whoever sings that one.
        func sent(_ message: Message) -> Bool {
            if message.line >= TextThread.creditLines { return !mainSent(at: message.start) }
            if message.backing { return !leadSent(leads[message.line] ?? message.line) }
            return leadSent(message.line)
        }

        /// Whether `row`'s lead bubble is sent: the main voice's side, or the
        /// other for a duet's second singer.
        func leadSent(_ row: Int) -> Bool {
            let main = mainSent.contains(row)
            return duet.contains(row) ? !main : main
        }
    }

    /// The song's sides. Its sung lines fall into chunks, and every other
    /// chunk's main voice is sent. A chunk ends at an instrumental or blank
    /// row, a gap of `typingGap` or more, or where the lines turn from a
    /// chorus (lines the song sings more than once) to a verse or back for
    /// at least two lines: a lone repeated line in a verse (or a lone new
    /// one in a chorus) stays with its chunk, so the sides don't ping-pong.
    /// A duet's singers never start a chunk: the second singer just takes
    /// the other side.
    static func sides(_ lines: [LyricsFetcher.Line]) -> Sides {
        let sung = lines.indices.filter { !lines[$0].isInstrumental && lines[$0].credit != true && !lines[$0].words.isEmpty }
        func key(_ row: Int) -> String { normalised(lines[row].text) }
        var counts: [String: Int] = [:]
        for row in sung { counts[key(row), default: 0] += 1 }
        let chorus = sung.map { (counts[key($0)] ?? 0) > 1 }
        // Where a block (between rests and long gaps) begins.
        var startsBlock = [Bool](repeating: false, count: sung.count)
        for i in sung.indices.dropFirst() {
            let previous = sung[i - 1], row = sung[i]
            let rest = (previous + 1..<row).contains { lines[$0].isInstrumental || lines[$0].text.trimmingCharacters(in: .whitespaces).isEmpty }
            startsBlock[i] = rest || lines[row].start - lines[previous].end >= typingGap
        }
        /// Whether line `i` and the next, in the same block, are alike.
        func pairs(_ i: Int) -> Bool { i + 1 < sung.count && !startsBlock[i + 1] && chorus[i + 1] == chorus[i] }
        /// A block's kind (chorus or verse): its first run of two or more
        /// alike, else its first line's.
        func kind(from start: Int) -> Bool {
            var j = start
            while j + 1 < sung.count, !startsBlock[j + 1] {
                if pairs(j) { return chorus[j] }
                j += 1
            }
            return chorus[start]
        }
        var result = Sides()
        var sent = false
        var current = false
        var chunk = 0
        var lastLead: Int?
        for (i, row) in sung.enumerated() {
            if i == 0 {
                current = kind(from: 0)
            } else if startsBlock[i] {
                sent.toggle()
                chunk += 1
                current = kind(from: i)
            } else if chorus[i] != current, pairs(i) {
                sent.toggle()
                chunk += 1
                current = chorus[i]
            }
            result.chunks[row] = chunk
            if sent { result.mainSent.insert(row) }
            if lines[row].part == .duet { result.duet.insert(row) }
            if hasLead(lines[row]) { lastLead = row }
            result.leads[row] = hasLead(lines[row]) ? row : lastLead ?? row
            result.rows.append(row)
            result.starts.append(lines[row].start)
        }
        return result
    }

    /// Whether a line has words of its own outside its brackets (a line
    /// that is all backing vocals has none).
    static func hasLead(_ line: LyricsFetcher.Line) -> Bool {
        guard line.wordTimed else { return true }
        let split = BackingVocals.split(line.words, glue: LyricRuns.glue(line: line, words: line.words))
        return split.main.contains { LyricRuns.isVisible($0.text) }
    }

    /// Lower-case letters and digits only: how lines are told apart.
    static func normalised(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// The song's credits as replies (owner, 30 Nov: "the same as backing
    /// vocals"): each credit cue (`LyricCreditCues`) a small bubble across
    /// from the main voice (`Sides`),
    /// its words arriving as the cue spells them.
    static func credits(_ cues: [LyricCreditCues.Cue]) -> [Message] {
        cues.compactMap { cue in
            let runs = Self.runs(cue.words, glue: [Bool](repeating: false, count: cue.words.count), accents: .none, readings: [:])
            guard !runs.isEmpty else { return nil }
            return Message(line: creditLines + cue.id, part: 0, words: runs, backing: true, wordTimed: true, sent: true)
        }
    }
    /// Credit bubbles' line numbers start here, clear of the song's.
    static let creditLines = 1_000_000

    /// The bubble's one reaction: of its words with a symbol, the first
    /// with a strong one (`LyricWordIcons.strong`), else the first. Backing
    /// replies wear none.
    static func reaction(for message: Message) -> Reaction? {
        guard !message.backing else { return nil }
        let marked = message.words.filter { $0.accent?.symbol != nil }
        let strong = marked.first { LyricWordIcons.entry(for: $0.text)?.strong == true }
        guard let word = strong ?? marked.first, let symbol = word.accent?.symbol else { return nil }
        return Reaction(symbol: symbol, start: word.start, action: word.accent?.action)
    }

    /// How many lead bubbles back a reaction looks.
    static let reactionRun = 4

    /// The thread's reactions, by message id (owner, 1 Dec: the same ☎️
    /// under eight "Send the call out" bubbles in a row). A lead bubble
    /// that repeats, word for word, one of the `reactionRun` lead bubbles
    /// before it in its chunk wears none; any other wears its first strong
    /// word's emoji (else its first's) that none of those bubbles would
    /// wear, or none. A new chunk starts afresh: a chorus coming back
    /// after a verse wears its emoji again.
    /// Each bubble is judged by what the ones before it would wear on their
    /// own (`reaction(for:)`), not by what they show, so a bubble's
    /// reaction never changes as earlier lines scroll out of the thread:
    /// give it the `reactionRun` lead bubbles before the first drawn.
    static func reactions(_ messages: [Message]) -> [Int: Reaction] {
        var out: [Int: Reaction] = [:]
        var recent: [(text: String, emoji: String?)] = []
        var chunk: Int?
        for message in messages where !message.backing {
            if message.chunk != chunk { recent.removeAll() }
            chunk = message.chunk
            let text = normalised(message.words.map(\.text).joined(separator: " "))
            let worn = Set(recent.compactMap(\.emoji))
            if !recent.contains(where: { $0.text == text }) {
                let marked = message.words.filter { $0.accent?.symbol != nil }
                let ordered = marked.filter { LyricWordIcons.entry(for: $0.text)?.strong == true }
                    + marked.filter { LyricWordIcons.entry(for: $0.text)?.strong != true }
                if let word = ordered.first(where: { !worn.contains(reactionKey($0.accent?.symbol ?? "")) }),
                   let symbol = word.accent?.symbol {
                    out[message.id] = Reaction(symbol: symbol, start: word.start, action: word.accent?.action)
                }
            }
            recent.append((text, reaction(for: message).map { reactionKey($0.symbol) }))
            if recent.count > reactionRun { recent.removeFirst() }
        }
        return out
    }

    /// What a reaction looks like: its emoji (moon and moon.stars are both
    /// 🌙), else its symbol without ".fill".
    static func reactionKey(_ symbol: String) -> String {
        emoji(for: symbol) ?? (symbol.hasSuffix(".fill") ? String(symbol.dropLast(5)) : symbol)
    }

    // MARK: Timing

    /// A gap before a sung line at least this long shows the typing bubble.
    static let typingGap = 2.2
    /// The typing bubble arrives this long after the last line ends.
    static let typingDelay = 0.45

    /// When a bubble pops in: with its first word's entrance, so it is never
    /// an empty pill for long.
    static func appear(_ message: Message) -> Double { message.arrive ?? message.start - 0.04 }

    /// Karaoke: the number counting into `message` at `time` (3, 2, 1), or nil.
    static func count(_ message: Message, at time: Double) -> Int? {
        guard let from = message.countdown, time >= from, time < message.start else { return nil }
        return min(KaraokeSchedule.countFrom, max(1, Int((message.start - time).rounded(.up))))
    }

    /// Karaoke: whether the typing bubble is up at `time` (the frame clock
    /// keeps its dots moving), by the schedule's arrival times.
    static func typing(_ schedule: KaraokeSchedule, at time: Double) -> Bool {
        var end = 0.0
        for entry in schedule.entries {
            if entry.appear - end >= typingGap, time >= end + typingDelay, time < entry.appear + 0.2 { return true }
            end = max(end, entry.sungUntil)
        }
        return false
    }

    /// The thread's elements in order: each bubble, with a typing bubble
    /// before a lead bubble that follows a long enough gap (and before the
    /// song's first line). Backing replies never get one.
    static func elements(_ messages: [Message], typing: Bool, songStart: Bool) -> [Element] {
        var out: [Element] = []
        var previousEnd: Double? = songStart ? 0 : nil
        for (index, message) in messages.enumerated() {
            let arrives = appear(message)
            if typing, !message.backing, let previousEnd, arrives - previousEnd >= typingGap {
                out.append(.typing(from: previousEnd + typingDelay, to: arrives))
            }
            out.append(.message(index))
            if message.translation == nil { previousEnd = max(previousEnd ?? message.end, message.end) }
        }
        return out
    }

    /// Whether the typing bubble is up at `time` (the frame clock keeps its
    /// dots moving): between two sung lines far enough apart.
    static func typing(_ lines: [LyricsFetcher.Line], at time: Double) -> Bool {
        let sung = lines.filter { !$0.isInstrumental && $0.credit != true && !$0.words.isEmpty }
        guard let next = sung.firstIndex(where: { $0.start > time }) else { return false }
        let end = next > 0 ? sung[next - 1].words.map(\.end).max() ?? sung[next - 1].end : 0
        let arrives = sung[next].start - 0.04
        return arrives - end >= typingGap && time >= end + typingDelay && time < arrives + 0.2
    }

    /// 1 - (1 - from) e^(-9t) cos(13t): a quick spring with a small overshoot.
    static func spring(_ elapsed: Double, from: Double) -> Double {
        guard elapsed > 0 else { return from }
        return 1 - (1 - from) * exp(-9 * elapsed) * cos(13 * elapsed)
    }

    /// A bubble's or typing bubble's pose at `time`: the room it takes in
    /// the thread, how it stands against its place, and whether it is drawn
    /// at all. The defaults are a settled bubble.
    struct Pose: Equatable {
        var room = 1.0
        var opacity = 1.0
        /// Its size across and up, from its side's bottom corner.
        var width = 1.0
        var height = 1.0
        /// Degrees, its inner end swinging down.
        var tilt = 0.0
        /// Ems towards its own edge of the stage.
        var out = 0.0
        /// Below its place: in its own heights, then in ems.
        var drop = 0.0
        var dropEms = 0.0
        /// Above its place, in stage heights.
        var lift = 0.0
        /// Ems.
        var blur = 0.0
        var shown = true
        /// How far the bubble has grown to its own size, from the typing
        /// bubble it was (`Sections.dots`) or a small pill.
        var open = 1.0

        /// The same for a bubble that is a picture, which comes up whole.
        var scaledOpen: Pose {
            var pose = self
            pose.width *= 0.55 + 0.45 * open; pose.height *= 0.55 + 0.45 * open
            return pose
        }
    }

    /// How a bubble comes in (owner, 3 Dec: "i dont like how they come in n
    /// out"; 30 Nov: "not springy"). It grows out of the typing bubble, or
    /// from a small pill under its place, while the thread glides up; a
    /// section's first bubble flies in from below and outside instead. It
    /// starts this long before its first word, so it has all but landed as
    /// that is sung.
    static let openLead = 0.2
    static let openSpan = 0.5
    /// From rest to rest, never past it: the thread makes room as it grows.
    static func opening(_ elapsed: Double, flies: Bool = false) -> Double {
        flies ? glideOut(elapsed / flySpan) : elapsed >= openSpan ? 1 : StageCurve.spring(elapsed, 18) / StageCurve.spring(openSpan, 18)
    }
    /// Each bubble starts up this long after the one under it.
    static let chainLag = 0.018

    /// A line of a word or two, held a while, comes down like Messages' Slam:
    /// from this much larger, landing as it is sung.
    static let slamFrom = 1.7, slamSpan = 0.2
    /// At most one bubble in this many.
    static let slamEvery = 5
    static func slams(_ messages: [Message]) -> Set<Int> {
        // (Two bubbles at least stand over the first, to be knocked.)
        var out: Set<Int> = [], last = 2 - slamEvery
        for (index, message) in messages.enumerated() where index - last >= slamEvery {
            guard message.line < creditLines, message.translation == nil, !message.backing, !message.whole, (1...2).contains(message.words.count),
                  message.words.reduce(0, { $0 + $1.text.count }) <= 12, message.end - message.start >= 0.45 else { continue }
            out.insert(index); last = index
        }
        return out
    }
    /// The jolt a slam sends up the thread, 0...1: one push, and settled.
    static func knock(_ elapsed: Double) -> Double { elapsed <= 0 ? 0 : elapsed / 0.06 * exp(1 - elapsed / 0.06) }

    /// How far a held word swells its bubble.
    static let heldSwell = 0.035
    static func swell(_ message: Message, at time: Double) -> Double {
        guard !message.whole, let word = message.words.last(where: { $0.start <= time }) else { return 0 }
        return StageCurve.held(from: word.start, to: word.end, at: time, over: 1.0)
    }
    static let flySpan = 0.46
    /// One that flies in has further to go, so it sets off sooner.
    static let flyLead = 0.3

    /// When a bubble starts to come in. Karaoke's and a translation's
    /// arrive on their own time, with nothing sung as they land.
    static func opens(_ message: Message, flies: Bool = false) -> Double {
        message.arrive ?? message.start - (flies ? flyLead : openLead)
    }

    /// Where a thread's sections (verses and choruses, `Message.chunk`)
    /// turn over: the old section's bubbles whip up and away together, and
    /// the new one's first flies in.
    struct Sections: Equatable {
        /// When each message starts to leave; nil stays.
        var leaves: [Double?] = []
        /// Messages that fly in.
        var flies: Set<Int> = []
        /// Messages the typing bubble grows into, and those that slam.
        var dots: Set<Int> = [], slams: Set<Int> = []
        func fliesIn(_ index: Int) -> Bool { flies.contains(index) && !dots.contains(index) }

        static let none = Sections()

        func leave(_ index: Int) -> Double? { leaves.indices.contains(index) ? leaves[index] : nil }
    }

    /// The old section goes this long before the new one's first word (or
    /// once its own last word is sung, if that is later), over this long.
    static let leaveLead = 0.44
    static let leaveSpan = 0.36

    /// `songStart`: the first message is the song's first, and flies in.
    /// `clears`: the old section leaves; the chat screen keeps it, as a chat
    /// keeps its history.
    static func sections(_ messages: [Message], songStart: Bool = false, clears: Bool = true) -> Sections {
        var out = Sections(leaves: [Double?](repeating: nil, count: messages.count))
        // A credit has no chunk of its own: it goes with the bubbles it came among.
        var chunk = messages.first { $0.line < creditLines }?.chunk ?? 0
        var old: [Int] = []
        if songStart, !messages.isEmpty { out.flies.insert(0) }
        for (index, message) in messages.enumerated() {
            if message.line < creditLines, message.chunk != chunk {
                chunk = message.chunk
                let sung = old.filter { messages[$0].line < creditLines }
                    .map { messages[$0].translates ?? messages[$0].end }.max() ?? -.infinity
                let leave = max(appear(message) - leaveLead, sung + 0.04)
                // A credit still being spelled out finishes first.
                if clears { for i in old { out.leaves[i] = messages[i].line < creditLines ? leave : max(leave, messages[i].end + 0.3) } }
                old.removeAll()
                out.flies.insert(index)
            }
            old.append(index)
        }
        return out
    }

    /// Fast in, gliding to a stop: 1 - (1 - t)^4.
    static func glideOut(_ t: Double) -> Double { 1 - pow(1 - min(1, max(0, t)), 4) }

    /// Whether the room `element` takes may be changing at `time`, or was a
    /// moment ago.
    static func moving(_ element: Element, messages: [Message], sections: Sections, at time: Double) -> Bool {
        let since: Double = Double(TextThreadView.kept) * chainLag
        switch element {
        case .message(let index): return time - opens(messages[index], flies: sections.fliesIn(index)) < openSpan + since
        case .typing: return true
        }
    }

    static func pose(_ element: Element, messages: [Message], time: Double, reduceMotion: Bool,
                     sections: Sections = .none) -> Pose {
        switch element {
        case .message(let index):
            let message = messages[index]
            let flies = sections.fliesIn(index)
            let elapsed = time - opens(message, flies: flies)
            guard elapsed >= 0 else { return Pose(room: 0, opacity: 0, shown: false) }
            var pose = Pose()
            if reduceMotion {
                pose.room = Easing.smoothstep(elapsed / 0.14)
                pose.opacity = Easing.smoothstep(elapsed / 0.25)
            } else {
                let left = 1 - opening(elapsed, flies: flies)
                pose.room = 1 - left
                pose.opacity = sections.dots.contains(index) ? 1 : Easing.smoothstep(elapsed / 0.12)
                let swell = 1 + heldSwell * swell(message, at: time)
                if sections.slams.contains(index), !sections.dots.contains(index), !flies {
                    let toLand = message.start - time, landed = -toLand
                    let above: Double = toLand > 0 ? pow(min(1, toLand / slamSpan), 1.6) : 0
                    pose.width = (1 + (slamFrom - 1) * above - 0.05 * knock(landed)) * swell
                    pose.height = pose.width
                    // About its middle, so that it isn't over the one above.
                    pose.drop = 0.5 * (slamFrom - 1) * above
                    pose.out = 0.4 * above
                    pose.tilt = -2.5 * above
                } else if flies {
                    pose.width = 1 - 0.12 * left
                    pose.height = pose.width
                    pose.tilt = 9 * left
                    pose.out = 4 * left
                    pose.dropEms = 5 * left
                    pose.blur = 0.5 * left
                } else {
                    // Its top edge stays under the bubble above, which rises as it opens.
                    pose.open = 1 - left
                    pose.width = swell; pose.height = swell
                    if !sections.dots.contains(index) { pose.dropEms = 1.2 * left * left; pose.tilt = 2 * left }
                }
                // A slam further down the thread knocks it, the nearest first.
                for hit in sections.slams where hit > index && !sections.fliesIn(hit) && !sections.dots.contains(hit) {
                    pose.dropEms -= 0.3 * knock(time - messages[hit].start - 0.03 * Double(hit - index - 1)) / (1 + 0.35 * Double(hit - index - 1))
                }
            }
            if let leave = sections.leave(index), time > leave {
                let gone = (time - leave) / leaveSpan
                guard gone < 1 else { return Pose(room: pose.room, opacity: 0, shown: false) }
                pose.opacity *= 1 - Easing.smoothstep((gone - (reduceMotion ? 0 : 0.3)) / (reduceMotion ? 1 : 0.7))
                if !reduceMotion {
                    // Faster all the way, stretched and blurred by its speed.
                    pose.lift = 0.75 * pow(gone, 2.4)
                    pose.height *= 1 + 0.22 * gone * gone
                    pose.blur += 0.45 * pow(gone, 1.4)
                }
            }
            return pose
        case .typing(let from, let to):
            // It gives up its room exactly as its bubble takes it, so the
            // thread above doesn't hop.
            let next = messages.firstIndex { !$0.backing && appear($0) == to }
            let flies = next.map { sections.fliesIn($0) } ?? false
            let grows = next.map { sections.dots.contains($0) } ?? false
            let out: Double = next.map { opens(messages[$0], flies: flies) } ?? to
            let span: Double = reduceMotion ? 0.14 : flies ? flySpan : openSpan
            let arrive = reduceMotion ? Easing.smoothstep((time - from) / 0.3) : glideOut((time - from) / 0.4)
            let taken = reduceMotion ? Easing.smoothstep((time - out) / span) : time <= out ? 0 : opening(time - out, flies: flies)
            // (The bubble it grows into stands in its place at once.)
            let leave = grows && !reduceMotion ? (time < out ? 1 : 0) : 1 - Easing.smoothstep((time - out) / 0.12)
            var pose = Pose(room: arrive * (1 - taken), opacity: Easing.smoothstep((time - from) / 0.2) * leave,
                            shown: time >= from && time < out + span)
            if !reduceMotion {
                pose.width = 0.5 + 0.5 * arrive
                pose.height = (0.6 + 0.4 * arrive) * (0.7 + 0.3 * leave)
                // Going, it stays where it was rather than riding up on its
                // bubble into the one above.
                pose.dropEms = 0.6 * (1 - arrive) + 2.5 * taken
                pose.blur = 0.25 * (1 - arrive)
            }
            return pose
        }
    }

    /// The thread's top edge: going up through `zone` the bubbles blur more
    /// and more, and fade out over the last `fade` of it.
    struct TopEdge: Equatable {
        let zone, fade, radius: CGFloat
        /// The chat screen: three or four bubbles under its header.
        static func docked(em: CGFloat, height: CGFloat) -> TopEdge {
            TopEdge(zone: min(em * 12, height * 0.45), fade: min(em * 3.6, height * 0.15), radius: em * 0.5)
        }
        /// On the wallpaper, over the top of the thread's own height; a short
        /// thread keeps its newest bubbles sharp.
        /// `card`: how far its newest bubble is a picture card, which is taller.
        static func free(em: CGFloat, height: CGFloat, card: Double = 0) -> TopEdge {
            let sharp = em * (8 + (MessageCard.sharpEms - 8) * CGFloat(card))
            return TopEdge(zone: max(height * 0.2, min(height * 0.56, height - sharp)), fade: height * 0.22, radius: em * 0.4)
        }
    }

    // MARK: Look

    /// The singer's bubble: the colour the owner picked (29 Nov 2026), drawn as picked.
    static let violet = Color(.sRGB, red: 0x74 / 255.0, green: 0x7A / 255.0, blue: 0xF2 / 255.0)
    /// What it has become at the top of the screen, as Instagram's shifts.
    static let violetTop = Color(.sRGB, red: 0xB0 / 255.0, green: 0x68 / 255.0, blue: 0xEE / 255.0)
    /// The backing replies' bubble and the reaction badge.
    static let glass = Color(white: 0.15)
    static let badge = Color(white: 0.3)
    /// The reaction badge: a dark pill, wider than tall, as a chat app's
    /// (owner, 30 Nov), in ems of the bubble's type.
    static let reactionFill = Color(white: 0.2)
    static let reactionHeight: CGFloat = 1.2
    static let reactionWidth: CGFloat = 1.8
    static func reactionShape(_ size: CGFloat, grow: CGFloat = 0) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: size * reactionHeight * 0.45 + grow, style: .continuous)
    }
    /// Bubble type against the stage's base size.
    static let typeShare: CGFloat = 0.54

    /// The bubbles' type size: `typeShare` of the base, but small enough
    /// that a small stage (the floating lyrics, a narrow display) still
    /// holds a readable bubble and a few of them.
    static func typeSize(base: CGFloat, stage: CGSize) -> CGFloat {
        min(base * typeShare, stage.width / 18, stage.height / 7)
    }
    /// Credits against the singer's type. Backing replies are full size
    /// (owner, 2 Dec: "why cant it just be normal sized").
    static let backingShare: CGFloat = 0.78
    /// Translations against the line's type (owner, 3 Dec: "quite small
    /// compared to the normal lyric line").
    static let translationShare: CGFloat = 0.58

    /// The type size of `message`'s bubble.
    static func size(of message: Message, em: CGFloat) -> CGFloat {
        if message.translation != nil { return em * translationShare }
        return message.line >= creditLines ? em * backingShare : em
    }
    /// The widest bubble: at most this share of the stage, or this many ems.
    static let bubbleStageShare: CGFloat = 0.62
    static let bubbleEms: CGFloat = 17.3
    /// The thread's column against the widest bubble: room on the left for
    /// backing replies.
    static let columnShare: CGFloat = 1.3

    /// The song's first side: 0, the left, where a chat's received messages
    /// sit (the song is sent to the listener). The main voice changes side
    /// by chunk (`Sides`); backing replies, credits and a duet's second
    /// singer take whichever side it is not on.
    static let singerSide = 0

    /// The widest bubble, the column, and how far the column sits right of
    /// the stage's centre: the singer's widest bubble is centred on the
    /// stage (they are most of the thread), and replies reach further out
    /// on the other side.
    /// The replies' side keeps 5 % of the stage clear at its edge: where
    /// the column is that wide, the singer's bubbles give up a little of
    /// their centring.
    static func geometry(stage: CGSize, em: CGFloat) -> (maxBubble: CGFloat, column: CGFloat, offset: CGFloat) {
        let maxBubble = min(stage.width * bubbleStageShare, em * bubbleEms)
        let column = min(stage.width * 0.9, maxBubble * columnShare)
        let reach = min((column - maxBubble) / 2, max(0, (stage.width * 0.9 - column) / 2))
        return (maxBubble, column, singerSide == 0 ? reach : -reach)
    }

    /// The type: the system face, regular, as a chat app's messages are
    /// set (Instagram's DMs use the phone's own system font). It does not
    /// follow the lyric font.
    static func font(size: CGFloat) -> Font { .system(size: size, weight: .regular) }
    static func cardFont(size: CGFloat) -> Font { .system(size: size, weight: .semibold) }

    /// How far the newest of the drawn `elements` is a picture card (0…1),
    /// following its pose and the next bubble's, so the top edge glides.
    static func newestCard(_ visible: [Int], elements: [Element], poses: [Pose], messages: [Message],
                           cards: [Int: MessageCard]) -> Double {
        func card(_ place: Int) -> Bool {
            guard place >= 0, case .message(let index) = elements[visible[place]] else { return false }
            return cards[messages[index].id] != nil
        }
        guard !visible.isEmpty, !cards.isEmpty else { return 0 }
        let last = visible.count - 1
        let room = min(1, max(0, poses[visible[last]].room))
        return (card(last) ? room : 0) + (card(last - 1) ? 1 - room : 0)
    }

    /// How a word comes into its bubble with Match the style (owner, 30
    /// Nov: soft, "not springy", in "continual motion rather than just
    /// stopping before the word's even sung"): it fades in softly and keeps
    /// gliding up into place, and growing the last hair, for as long as it
    /// is sung, arriving as it ends. The span is the word's own length,
    /// 0.2 to 1.6 s.
    static let glideSpan = 0.2...1.6
    /// A previewed word glides in from its preview: at least this faint
    /// (and no more than its preview was) until its fade passes it.
    static let previewGhost = 0.3
    /// Where it starts: this far below its place, at this size.
    static let glideDrop: CGFloat = 0.6
    /// How much of that a word with a reading under it takes: the whole drop
    /// put the reading over the bubble's foot.
    static let readingDropShare: CGFloat = 0.45
    static let glideFrom: CGFloat = 0.8
    /// It comes out of a blur this wide (in ems), sharpening as it glides.
    static let glideBlur: CGFloat = 0.12
    /// How much of the span the fade takes.
    static let glideFade = 0.35
    /// The glow round sung words: its opacity and radius (in ems).
    static let glowOpacity = 0.55
    static let glowRadius: CGFloat = 0.16

    struct WordGlide: Equatable {
        var scale: CGFloat
        /// In ems, downward.
        var drop: CGFloat
        var opacity: Double
        /// In ems.
        var blur: CGFloat = 0
    }

    /// The word's progress through its glide: 0 at its onset, 1 as it ends.
    static func glide(_ word: Word, at time: Double) -> Double {
        let span = min(glideSpan.upperBound, max(glideSpan.lowerBound, word.end - word.start))
        return min(1, max(0, (time - word.start) / span))
    }

    /// Eased out all the way (no overshoot, no stop before the end).
    static func glidePose(_ progress: Double) -> WordGlide {
        guard progress > 0 else { return WordGlide(scale: glideFrom, drop: glideDrop, opacity: 0, blur: glideBlur) }
        let eased = 1 - pow(1 - progress, 3)
        let fade = 1 - pow(1 - min(1, progress / glideFade), 2)
        return WordGlide(scale: glideFrom + (1 - glideFrom) * CGFloat(eased),
                         drop: glideDrop * CGFloat(1 - eased), opacity: fade, blur: glideBlur * CGFloat(1 - eased))
    }

    /// Docked: the thread laid out as a chat app lays out a desktop
    /// conversation (the chat screen; owner, 30 Nov: "lined up" with
    /// Instagram's messages, "about 1.4x" their size, then "too small by a
    /// bit": 1.6x). Received bubbles
    /// start after a picture column at the chat's left edge, sent ones end
    /// at its right edge, the newest at the foot, the oldest going back under the header. Sizes are
    /// the chat app's (15 pt text, 16 pt margins, a 28 pt picture 8 pt from
    /// its bubble) times `dockScale`.
    static let dockScale: CGFloat = 2
    static let dockType: CGFloat = 15 * dockScale
    static let dockEdge: CGFloat = 16 * dockScale
    static let dockAvatar: CGFloat = 28 * dockScale
    static let dockAvatarGap: CGFloat = 8 * dockScale
    /// The widest bubble against the chat's width.
    static let dockBubbleShare: CGFloat = 0.6

    /// Docked: the widest bubble, the column the bubbles sit in, and the
    /// room before it (the edge and the picture column), for a chat
    /// `width` wide with type `em` (the size slider scales it all).
    static func dockGeometry(width: CGFloat, em: CGFloat) -> (maxBubble: CGFloat, column: CGFloat, leading: CGFloat) {
        let scale = em / dockType
        let leading = (dockEdge + dockAvatar + dockAvatarGap) * scale
        let column = max(0, width - leading - dockEdge * scale)
        return (min(column, width * dockBubbleShare), column, leading)
    }

    /// Bubble corners in ems of the bubble's type: round, short of a pill,
    /// and tight where one side's bubbles stack.
    static let cornerEms: CGFloat = 0.55
    static let tightEms: CGFloat = 0.2

    /// A reaction comes in lively (owner, 30 Nov): its emoji pops up big
    /// just above the bubble with a wobble, then drops into its badge, which pops
    /// as it lands, and the emoji settles there with a bounce.
    struct ReactionFlight: Equatable {
        var shown: Bool
        /// Against the emoji's size in its badge.
        var scale: CGFloat
        /// 0 over the bubble, 1 in the badge.
        var travel: Double
        /// Degrees.
        var angle: Double
    }

    /// When the flying emoji reaches its badge, and when it is gone (the
    /// badge's own emoji takes over), in seconds after its word's onset.
    static let reactionLand = 0.6
    static let flightEnd = 0.72
    /// The flying emoji's size at its biggest, against the badge's.
    static let flightScale: CGFloat = 2.4

    static func flight(_ t: Double) -> ReactionFlight {
        guard t >= 0, t < flightEnd else { return ReactionFlight(shown: false, scale: 0, travel: 1, angle: 0) }
        let travel = Easing.smoothstep((t - 0.4) / (reactionLand - 0.4))
        let size = flightScale + (1 - flightScale) * CGFloat(travel)
        let angle = 16 * exp(-5 * t) * sin(17 * t)
        return ReactionFlight(shown: true, scale: max(0, CGFloat(spring(t, from: 0))) * size, travel: travel, angle: angle)
    }

    /// A colour emoji for a word symbol: the default lists' SF Symbols
    /// (`LyricWordIcons`, `defaultSymbolList`), outline or filled alike.
    /// Nil for a symbol of the user's own with no match: the badge then
    /// shows the symbol itself.
    static func emoji(for symbol: String) -> String? {
        let base = symbol.hasSuffix(".fill") ? String(symbol.dropLast(5)) : symbol
        return emojiByBase[base]
    }

    /// Keyed by the symbol's name without ".fill". The phone is the red ☎️:
    /// 📞 is a dark receiver that disappears on the dark badge.
    static let emojiByBase: [String: String] = [
        "airplane": "✈️", "beach.umbrella": "🏖️", "bed.double": "🛏️", "bell": "🔔", "bird": "🐦", "bolt": "⚡️",
        "book": "📖", "bubble.left": "💬", "building.2": "🏙️", "camera": "📷", "camera.macro": "🌸", "car": "🚗",
        "cat": "🐱", "clock": "⏰", "cloud": "☁️", "cloud.bolt": "🌩️", "cloud.bolt.rain": "⛈️", "cloud.rain": "🌧️",
        "crown": "👑", "cup.and.saucer": "☕️", "diamond": "💎", "dog": "🐶", "dollarsign": "💵",
        "door.left.hand.open": "🚪", "drop": "💧", "envelope": "✉️", "eye": "👀", "ferry": "🛳️", "figure.dance": "💃",
        "figure.run": "🏃", "figure.stand": "👨", "figure.stand.dress": "👩", "figure.walk": "🚶", "flame": "🔥",
        "gamecontroller": "🎮", "gift": "🎁", "globe": "🌍", "hand.raised": "✋", "heart": "❤️", "heart.slash": "💔",
        "house": "🏠", "iphone": "📱", "key": "🔑", "leaf": "🍃", "lightbulb": "💡", "link": "🔗", "lock": "🔒",
        "message": "💬", "moon": "🌙", "moon.stars": "🌙", "moon.zzz": "💤", "mountain.2": "⛰️", "mouth": "💋",
        "music.note": "🎵", "party.popper": "🎉", "person": "🧍", "phone": "☎️", "photo": "🖼️", "radio": "📻",
        "rainbow": "🌈", "road.lanes": "🛣️", "sailboat": "⛵️", "smoke": "🌫️", "snowflake": "❄️", "sparkles": "✨",
        "star": "⭐️", "sun.max": "☀️", "theatermasks": "🎭", "tram": "🚆", "tree": "🌳", "wand.and.stars": "🪄",
        "water.waves": "🌊", "waveform.path": "〰️", "wind": "💨", "window.vertical.closed": "🪟", "wineglass": "🍷",
    ]
}

// MARK: - Layouts

private struct ThreadSide: LayoutValueKey { static let defaultValue = 0 }
/// How much of its room a bubble takes: now, and as the bubbles further up
/// see it, each `TextThread.chainLag` later than the one before.
private struct ThreadRoom: LayoutValueKey { static let defaultValue: [CGFloat] = [1] }
private struct ThreadGap: LayoutValueKey { static let defaultValue: CGFloat = 0 }

/// Stacks the thread upwards from the bottom. Each element takes room by
/// its pose, so a new bubble pushes the thread up smoothly, the nearest
/// bubble first. 0 is the left side, 1 the right.
struct ThreadStack: Layout {
    var maxBubble: CGFloat
    var bottomInset: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var under: [(height: CGFloat, rooms: [CGFloat])] = []
        for sub in subviews.reversed() {
            let offer = ProposedViewSize(width: maxBubble, height: nil)
            let size = sub.sizeThatFits(offer)
            var y = bounds.maxY - bottomInset
            for (below, one) in under.enumerated() {
                let away = under.count - 1 - below
                y -= one.height * (one.rooms[min(away, one.rooms.count - 1)])
            }
            // Placed with the width it was measured at (a tighter one can wrap
            // a line that only just fitted), from its own edge.
            let right = sub[ThreadSide.self] == 1
            sub.place(at: CGPoint(x: right ? bounds.maxX : bounds.minX, y: y - size.height),
                      anchor: right ? .topTrailing : .topLeading,
                      proposal: ProposedViewSize(width: maxBubble, height: size.height))
            under.append((size.height + sub[ThreadGap.self], sub[ThreadRoom.self]))
        }
    }
}

/// A bubble's words, wrapped into rows from the leading edge.
struct ThreadFlow: Layout {
    var spacing: CGFloat
    var rowSpacing: CGFloat

    /// A row may run over by this much and still fit: SwiftUI measures a
    /// bubble again at exactly its own width, and the sum of its words can
    /// come out a hair over it.
    static let slack: CGFloat = 1

    static func rows(_ widths: [CGFloat], maxWidth: CGFloat, spacing: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [[]]
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            let add = (rows[rows.count - 1].isEmpty ? 0 : spacing) + width
            if !rows[rows.count - 1].isEmpty, used + add > maxWidth + slack {
                rows.append([index]); used = width
            } else {
                rows[rows.count - 1].append(index); used += add
            }
        }
        return rows
    }

    private func measure(_ maxWidth: CGFloat, _ sizes: [CGSize]) -> (rows: [[Int]], widths: [CGFloat], heights: [CGFloat]) {
        let rows = Self.rows(sizes.map(\.width), maxWidth: maxWidth, spacing: spacing)
        let widths = rows.map { row in row.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(0, row.count - 1)) }
        let heights = rows.map { row in row.map { sizes[$0].height }.max() ?? 0 }
        return (rows, widths, heights)
    }

    /// Each word at its own width; only a word wider than the bubble is
    /// offered the row, and shrinks to fit it (`FitWord`).
    private func sizes(_ subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { sub in
            let ideal = sub.sizeThatFits(.unspecified)
            guard width.isFinite, width > 0, ideal.width > width else { return ideal }
            return sub.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = sizes(subviews, width: proposal.width ?? .infinity)
        let m = measure(proposal.width ?? .infinity, sizes)
        return CGSize(width: m.widths.max() ?? 0,
                      height: m.heights.reduce(0, +) + rowSpacing * CGFloat(max(0, m.rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(subviews, width: bounds.width)
        let m = measure(bounds.width, sizes)
        var y = bounds.minY
        for (r, row) in m.rows.enumerated() {
            var x = bounds.minX
            for index in row {
                subviews[index].place(at: CGPoint(x: x, y: y + m.heights[r] - sizes[index].height), anchor: .topLeading,
                                      proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += m.heights[r] + rowSpacing
        }
    }
}

// MARK: - Views

/// The colours of one side's bubbles.
struct ThreadBubbleStyle {
    var fill: Color
    /// The fill at the top of the screen, if it shifts on the way up it.
    var fillTop: Color? = nil
    var stroke: Color
    /// A word before the sweep reaches it, and once it has.
    var rest: Color
    var sung: Color
    var reading: Color
    var dots: Color
    var sweeps: Bool
    /// A reading's strength against its word's.
    static let readingShare = 0.8

    /// Backing replies (the sent side): violet, or with Custom gradient the
    /// user's own first colour (held, not drifting through the others).
    /// The type is plain white, as a chat app sets it (owner, 30 Nov: "text
    /// colour boring like Instagram"): no lyric colours, no sweep. Karaoke
    /// still sweeps, faint to white: the words ahead are the ones to sing.
    static func violet(_ ink: LyricInk, karaoke: Bool = false) -> ThreadBubbleStyle {
        let fill = ink.mode == .customGradient ? Perceptual.color(ink.stops.0) : TextThread.violet
        return ThreadBubbleStyle(fill: fill, fillTop: ink.mode == .customGradient || karaoke ? nil : TextThread.violetTop, stroke: .clear,
                                 rest: .white.opacity(LyricHighlight.unsweptText), sung: .white,
                                 reading: .white.opacity(0.75), dots: .white.opacity(0.8), sweeps: true)
    }

    /// Karaoke's singer: dark glass, Sung sweep's grey swept white.
    static var karaokeGrey: ThreadBubbleStyle {
        let colours = KaraokeColours.scrollDefault
        return ThreadBubbleStyle(fill: TextThread.glass.opacity(0.85), stroke: .white.opacity(0.07),
                                 rest: colours.rest, sung: colours.sung, reading: colours.rest,
                                 dots: colours.rest, sweeps: true)
    }

    /// The singer (the received side): dark glass with plain white type, as
    /// a chat app sets it, whatever the lyric colours (owner, 30 Nov). Words
    /// still come in one by one as they are sung.
    static func grey(_ ink: LyricInk) -> ThreadBubbleStyle {
        ThreadBubbleStyle(fill: TextThread.glass.opacity(0.85), stroke: .white.opacity(0.07),
                          rest: .white.opacity(LyricHighlight.unsweptText), sung: .white, reading: .white.opacity(0.7),
                          dots: .white.opacity(0.55), sweeps: true)
    }
}

/// One word in a bubble: its entrance, Sung sweep, action and lift.
private struct ThreadWordView: View {
    let word: TextThread.Word
    let time: Double
    let font: Font
    let style: ThreadBubbleStyle
    let size: CGFloat
    let presentation: WordPresentation
    let arrival: WordArrival
    /// Glided in (`TextThread.glidePose`), as Match the style has it here,
    /// rather than the chosen entrance.
    var typed = false
    /// Show next word is on here.
    var previewed = false
    /// It comes down with its bubble (a slam), there already.
    var lands = false
    /// On a picture card: a word rises from less far down, clear of the caption.
    var onCard = false
    /// When "Cutout · Highlight"'s tile leaves: the bubble's last word's end.
    let release: Double
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricReduceMotion) private var reduceMotion

    var body: some View {
        let progress = min(1, max(0, (time - word.start) / max(0.12, word.end - word.start)))
        // "Cutout · Highlight": a tile presses in behind the sung word and
        // leaves as the bubble's line ends (`LyricHighlightTiming`).
        let tile = arrival.highlightsSungWords
            ? LyricHighlightTiming.pose(time: time, onset: word.start, release: release, reduceMotion: reduceMotion) : .hidden
        let onTile = tile.isVisible ? tile.textOpacity(switchAt: ink.tileTextSwitch) : 0
        // An action's letters may leave the word's place, or its ink run past it.
        let acts = word.accent?.action != nil && !reduceMotion && time > word.start && time < LyricLayer.actionEnds(start: word.start, end: word.end)
        // A chosen entrance's letters (the bubble's own is the typed glide).
        let whole = typed || reduceMotion || tile.isVisible || word.accent?.action != nil
        let letters = LetterEntrance.make(arrival, text: word.text, start: word.start, end: word.end, at: time, size: size,
            seed: UInt64(max(0, word.start) * 100), whole: whole, previewed: previewed)
        VStack(spacing: size * 0.02) {
            ZStack {
                Text(word.text).font(font).foregroundStyle(style.sweeps ? style.rest : style.sung).livelyLetters().modifier(FitWord())
                if style.sweeps {
                    Text(word.text).font(font).foregroundStyle(style.sung).livelyLetters(particles: false, sweep: progress).modifier(FitWord())
                        .modifier(EntranceSweep(progress: progress, rightToLeft: false, feather: LyricSweepMask.colourFeather,
                                                active: acts, pad: size * 2))
                        // A soft glow round what is sung (owner, 30 Nov).
                        .shadow(color: style.sung.opacity(TextThread.glowOpacity), radius: size * TextThread.glowRadius)
                }
                if onTile > 0.001 {
                    Text(word.text).font(font).foregroundStyle(ink.tileText).livelyLetters(particles: false).modifier(FitWord()).opacity(onTile)
                }
            }
            .background {
                if tile.isVisible {
                    RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                        .fill(ink.tileColour)
                        .padding(.horizontal, -size * 0.1)
                        .scaleEffect(x: CGFloat(tile.width), y: 1, anchor: .leading)
                        .scaleEffect(CGFloat(tile.scale))
                        .blur(radius: CGFloat(tile.blur) * size)
                        .opacity(tile.opacity)
                }
            }
            .wordAction(word.accent, start: word.start, end: word.end, time: time, size: size, glow: style.sung)
            .environment(\.lyricActionOnCard, tile.isVisible)
        }
        .modifier(ThreadWordEntrance(typed: typed, glide: lands ? 1 : TextThread.glide(word, at: time), previewed: previewed,
                                     dropShare: !onCard ? 1 : TextThread.readingDropShare,
                                     size: size, presentation: presentation, arrival: arrival, byLetters: LetterEntrance.applies(arrival, text: word.text, whole: whole)))
        .environment(\.lyricEntrance, letters)
    }
}

/// A word of a message's romanisation.
private struct ThreadReading: View {
    let text: String
    let font: Font
    let style: ThreadBubbleStyle
    let sung: Double

    var body: some View {
        ZStack {
            Text(text).font(font).foregroundStyle(style.sweeps ? style.rest.opacity(ThreadBubbleStyle.readingShare) : style.reading).modifier(FitWord())
            if style.sweeps, sung > 0 {
                Text(text).font(font).foregroundStyle(style.sung.opacity(ThreadBubbleStyle.readingShare)).modifier(FitWord())
                    .mask(LyricSweepMask(progress: sung, feather: LyricSweepMask.colourFeather))
            }
        }
    }
}

/// One line, its own width, shrunk (never wrapped) when it is wider than
/// the bubble: a very long word or link.
private struct FitWord: ViewModifier {
    func body(content: Content) -> some View {
        content.lineLimit(1).minimumScaleFactor(0.25).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ThreadCorners {
    var topLeading: CGFloat, bottomLeading: CGFloat, bottomTrailing: CGFloat, topTrailing: CGFloat
    var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: topLeading, bottomLeadingRadius: bottomLeading,
                               bottomTrailingRadius: bottomTrailing, topTrailingRadius: topTrailing, style: .continuous)
    }
}

/// The reaction badge, a dark pill: the word's colour emoji (its symbol
/// where there is none).
private struct ReactionBadge: View {
    let reaction: TextThread.Reaction
    let size: CGFloat
    let time: Double

    var body: some View {
        ZStack {
            TextThread.reactionShape(size).fill(TextThread.reactionFill)
            ReactionGlyph(reaction: reaction, size: size, elapsed: time - reaction.start - TextThread.flightEnd)
        }
        .frame(width: size * TextThread.reactionWidth, height: size * TextThread.reactionHeight)
    }
}

/// The emoji (or symbol) itself.
private struct ReactionEmoji: View {
    let reaction: TextThread.Reaction
    let size: CGFloat

    var body: some View {
        if let emoji = reaction.emoji {
            Text(emoji).font(.system(size: size * 0.8))
        } else {
            Image(systemName: reaction.symbol).font(.system(size: size * 0.54, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

/// The emoji in its badge: it takes over from the flying one as that lands
/// and settles with a bounce; under Reduce Motion (no flight) it fades in.
private struct ReactionGlyph: View {
    let reaction: TextThread.Reaction
    let size: CGFloat
    /// Seconds since the flight ended.
    let elapsed: Double
    @Environment(\.lyricReduceMotion) private var reduceMotion

    var body: some View {
        let since = elapsed + TextThread.flightEnd - TextThread.reactionLand
        ReactionEmoji(reaction: reaction, size: size)
            .scaleEffect(reduceMotion ? 1 : (elapsed < 0 ? 0 : TextThread.spring(elapsed, from: 1.3)))
            .opacity(reduceMotion ? Easing.smoothstep(since / 0.25) : (elapsed < 0 ? 0 : 1))
    }
}

/// The emoji's flight from over the bubble into its badge
/// (`TextThread.flight`), drawn over the bubble.
private struct ReactionFlightView: View {
    let reaction: TextThread.Reaction
    let time: Double
    let size: CGFloat
    let left: Bool

    var body: some View {
        let flight = TextThread.flight(time - reaction.start)
        GeometryReader { geo in
            let badge = size * TextThread.reactionHeight, ring = size * 0.13
            let landX = size * 0.35 + (size * TextThread.reactionWidth + ring * 2) / 2
            let to = CGPoint(x: left ? landX : geo.size.width - landX,
                             y: geo.size.height - (badge + ring * 2) / 2 + badge * 0.74)
            // It pops up just above the bubble, towards its outer side, so
            // the words stay readable, then drops to the badge.
            let from = CGPoint(x: left ? min(geo.size.width * 0.35, size * 3) : max(geo.size.width * 0.65, geo.size.width - size * 3),
                               y: -size * 0.75)
            let t = CGFloat(flight.travel)
            if flight.shown {
                ReactionEmoji(reaction: reaction, size: size)
                    .scaleEffect(flight.scale)
                    .rotationEffect(.degrees(flight.angle))
                    .shadow(color: .black.opacity(0.25), radius: size * 0.12, y: size * 0.05)
                    .position(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A bubble's picture card as it stands now.
private struct ThreadCard {
    let card: MessageCard
    let picture: NSImage?
    let caller: MessageCard.Caller
    /// Its picture's clock (`MessageCard.clock`).
    let t: Double
    let width: CGFloat
}

/// The small line under a card's words.
private struct MessageCardCaption: View {
    let card: MessageCard
    let size: CGFloat

    var body: some View {
        let caption = card.caption
        HStack(spacing: size * 0.18) {
            Image(systemName: caption.symbol).font(.system(size: size * 0.46))
            Text(caption.text).font(.system(size: size * 0.52, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white.opacity(0.62))
    }
}

/// One message bubble.
private struct MessageBubble: View {
    let message: TextThread.Message
    let time: Double
    let size: CGFloat
    let style: ThreadBubbleStyle
    let corners: ThreadCorners
    /// How far it has grown, and whether from the typing bubble.
    var open = 1.0
    var fromDots = false
    /// It slams, its first word in it.
    var slams = false
    var stageHeight: CGFloat = 0
    /// 0 left, 1 right: the reaction sits on the outer corner.
    let side: Int
    /// Docked: the singer's picture beside this bubble, at its foot.
    var avatar: ThreadElementView.Avatar? = nil
    /// Its reaction, as the thread decides it (`TextThread.reactions`).
    let reaction: TextThread.Reaction?
    /// Its picture, drawn over the words, if it is a card.
    var card: ThreadCard? = nil
    @Environment(\.lyricReduceMotion) private var reduceMotion

    var body: some View {
        let settings = Settings.shared
        let wordSize = card == nil ? size : size * MessageCard.wordShare
        let font = card == nil ? TextThread.font(size: size) : TextThread.cardFont(size: wordSize)
        let readingFont = TextThread.font(size: size * 0.62)
        let count = TextThread.count(message, at: time)
        let entries = shownWords(settings)
        // Match the style types each word in; a chosen entrance plays as chosen.
        let typed = !message.whole && settings.arrival(in: .textMessages) == .automatic
        let previewed = settings.previewsNextWord(in: .textMessages)
        let badge = size * TextThread.reactionHeight, ring = size * 0.13
        // The badge pops as the flying emoji lands in it.
        let pop = reaction.map { r in
            reduceMotion ? (time < r.start ? 0 : Easing.smoothstep((time - r.start) / 0.2))
                : (time < r.start + TextThread.reactionLand ? 0
                   : TextThread.spring(time - r.start - TextThread.reactionLand, from: 0.4))
        } ?? 0
        let room = reaction.map { r in
            badge * 0.6 * CGFloat(Easing.smoothstep((time - r.start - (reduceMotion ? 0 : TextThread.reactionLand - 0.25)) / 0.2))
        } ?? 0
        let left = side == 0
        VStack(alignment: .leading, spacing: 0) {
        if let card {
            MessageCardArt(kind: card.card.kind, picture: card.picture, caller: card.caller, t: card.t, width: card.width)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: corners.topLeading, topTrailingRadius: corners.topTrailing,
                                                  style: .continuous))
        }
        VStack(alignment: .leading, spacing: size * 0.18) {
            if !entries.isEmpty {
                ThreadFlow(spacing: size * 0.27, rowSpacing: size * 0.04) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { at, entry in
                        let lands = slams && at == 0 && typed && !reduceMotion
                        ThreadWordView(word: entry.word, time: time, font: font, style: style,
                                       size: wordSize, presentation: entry.presentation, arrival: entry.arrival,
                                       typed: typed, previewed: previewed, lands: lands, onCard: card != nil, release: message.end)
                            .opacity(entry.shown || lands ? 1 : 0)
                    }
                }
                // Its romanisation is a line of its own under the message, as
                // Messages sets a translation, lit with the words over it.
                if entries.contains(where: { $0.word.reading != nil }) {
                    ThreadFlow(spacing: size * 0.20, rowSpacing: size * 0.02) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                            if let reading = entry.word.reading {
                                ThreadReading(text: reading, font: readingFont, style: style, sung: SungCaption.sung(.init(id: 0, text: reading, start: entry.word.start, end: entry.word.end), at: time))
                                    .opacity(entry.shown ? Easing.smoothstep((time - entry.word.start + 0.25) / 0.25) : 0)
                            }
                        }
                    }
                }
            }
            if let translation = message.translation {
                // Set as running text: a translation into Chinese or Thai
                // has no spaces to wrap its rows at.
                Text(translation)
                    .font(font)
                    .foregroundStyle(style.sung)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, size * 0.66)
        .padding(.top, size * 0.4)
        .padding(.bottom, size * (card == nil ? 0.4 : 0.16))
        .frame(minWidth: size * 1.6, minHeight: card == nil ? size * 2.04 : 0)
        if let card {
            MessageCardCaption(card: card.card, size: size)
                .opacity(Easing.smoothstep((card.t - 0.35) / 0.35))
                .padding(.horizontal, size * 0.66)
                .padding(.bottom, size * 0.5)
        }
        }
        .frame(width: card?.width, alignment: .leading)
        // Its words wait for the bubble to be there.
        .opacity(open >= 1 ? 1 : Easing.smoothstep((open - 0.5) / 0.4))
        .background {
            let shape = ThreadOpening(corners: corners, left: left, open: CGFloat(open), seed: fromDots ? TypingBubble.size(size) : CGSize(width: size * 2, height: size * 1.1))
            ZStack {
                if card == nil { ThreadFill(shape: shape, style: style, stageHeight: stageHeight) } else { corners.shape.fill(MessageCard.fill) }
                if card == nil { shape.strokeBorder(style.stroke, lineWidth: 1) }
            }
        }
        .overlay(alignment: left ? .bottomLeading : .bottomTrailing) {
            // The dots go as it grows out of their bubble.
            if fromDots, open < 0.45 { TypingDots(time: time, since: 0, size: size, colour: style.dots).opacity(1 - Easing.smoothstep(open / 0.45)) }
        }
        .overlay {
            // Over the picture too, or a dark one has no edge.
            if card != nil { corners.shape.strokeBorder(.white.opacity(0.1), lineWidth: 1) }
        }
        .overlay(alignment: left ? .bottomLeading : .bottomTrailing) {
            if let reaction, pop > 0.001 {
                ZStack {
                    // The ring is a gap cut through the bubble, so it is the
                    // wallpaper's own colour, whatever is behind.
                    TextThread.reactionShape(size, grow: ring)
                        .frame(width: size * TextThread.reactionWidth + ring * 2, height: badge + ring * 2)
                        .blendMode(.destinationOut)
                    ReactionBadge(reaction: reaction, size: size, time: time)
                }
                .scaleEffect(pop)
                .offset(x: left ? size * 0.35 : -size * 0.35, y: badge * 0.74)
            }
        }
        .compositingGroup()
        .overlay {
            if let reaction, !reduceMotion {
                ReactionFlightView(reaction: reaction, time: time, size: size, left: left)
            }
        }
        .overlay(alignment: left ? .topLeading : .topTrailing) {
            // Karaoke: 3, 2, 1 into the line, on its top outer corner.
            if let count {
                // Each number pops in as it comes up.
                let since = time - max(message.countdown ?? -.infinity, message.start - Double(count))
                Text("\(count)")
                    .font(.system(size: size * 0.62, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size * 1.1, height: size * 1.1)
                    .background(Circle().fill(TextThread.badge))
                    .scaleEffect(reduceMotion ? 1 : TextThread.spring(since, from: 0.6))
                    .offset(x: left ? -size * 0.3 : size * 0.3, y: -size * 0.4)
            }
        }
        .overlay(alignment: left ? .bottomLeading : .bottomTrailing) {
            if let avatar {
                ThreadAvatar(image: avatar.image, size: avatar.size)
                    .opacity(avatar.opacity)
                    .offset(x: (avatar.size + avatar.gap) * (left ? -1 : 1))
            }
        }
        .padding(.bottom, room)
    }

    private struct Entry {
        var word: TextThread.Word
        var presentation: WordPresentation
        var arrival: WordArrival
        /// False for a word still to come: laid out (the bubble is its whole
        /// size from the start) but not drawn.
        var shown = true
    }

    /// The bubble's words: a word-timed bubble is laid out whole from the
    /// start and its words come in one by one as they are sung (a previewed
    /// next word joins faintly), each with its entrance; a line-timed one
    /// shows whole.
    private func shownWords(_ settings: Settings) -> [Entry] {
        var out: [Entry] = []
        for (index, word) in message.words.enumerated() {
            let source = word.source
            let arrival = settings.arrival(in: .textMessages, for: source)
            guard !message.whole else {
                out.append(Entry(word: word, presentation: .init(progress: 1, arrival: 1, opacity: 1, preview: false),
                                 arrival: arrival))
                continue
            }
            let eligible = index > 0 ? message.words[index - 1].start : TextThread.appear(message)
            // The word after the last begun may preview faintly (Show next word).
            let next = message.words.firstIndex { $0.start > time }
            let presentation = WordPresentation.make(word: source, index: index, nextIndex: next, time: time,
                                                     composition: .textMessages, eligibleSince: eligible, inRuns: true,
                                                     settings: settings)
            out.append(Entry(word: word, presentation: presentation, arrival: arrival,
                             shown: time >= word.start || presentation.opacity > 0.001))
        }
        return out
    }
}

/// What a reply answers, over its bubble, as Instagram shows it: a tiny
/// label, then the line small and faint with a bar down its outer edge.
private struct ReplyQuote: View {
    let text: String
    let size: CGFloat
    /// 0 left, 1 right.
    let side: Int

    var body: some View {
        let left = side == 0
        VStack(alignment: left ? .leading : .trailing, spacing: size * 0.16) {
            Text(left ? "Replied to you" : "You replied")
                .font(TextThread.font(size: size * 0.62))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, size * 0.42)
            HStack(spacing: size * 0.2) {
                if left { bar }
                Text(text)
                    .font(TextThread.font(size: size * 0.8))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, size * 0.44)
                    .padding(.vertical, size * 0.26)
                    .background(RoundedRectangle(cornerRadius: size * 0.42, style: .continuous).fill(TextThread.glass.opacity(0.5)))
                if !left { bar }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .shadow(color: .black.opacity(0.25), radius: size * 0.08)
        .padding(.bottom, size * 0.14)
    }

    private var bar: some View {
        Capsule().fill(.white.opacity(0.35)).frame(width: max(2, size * 0.08))
    }
}

/// A bubble on its way from a small one to its own size, from its outer
/// bottom corner: its corners stay round all the way.
private struct ThreadOpening: InsettableShape {
    let corners: ThreadCorners
    let left: Bool
    let open: CGFloat
    let seed: CGSize
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> ThreadOpening { var shape = self; shape.inset += amount; return shape }

    func path(in rect: CGRect) -> Path {
        guard open < 1 else { return corners.shape.inset(by: inset).path(in: rect) }
        let width = seed.width + (rect.width - seed.width) * open, height = seed.height + (rect.height - seed.height) * open
        return corners.shape.inset(by: inset).path(in: CGRect(x: left ? rect.minX : rect.maxX - width, y: rect.maxY - height, width: width, height: height))
    }
}

/// A bubble's colour: one, or the screen's own from its foot to its top, of
/// which the bubble shows the part it is over.
private struct ThreadFill<S: Shape>: View {
    let shape: S
    let style: ThreadBubbleStyle
    let stageHeight: CGFloat
    static var space: String { "thread" }

    var body: some View {
        if let top = style.fillTop, stageHeight > 0 {
            GeometryReader { proxy in
                let place = proxy.frame(in: .named(Self.space)), tall = max(1, place.height)
                shape.fill(LinearGradient(colors: [top, style.fill], startPoint: UnitPoint(x: 0.5, y: -place.minY / tall),
                                          endPoint: UnitPoint(x: 0.5, y: (stageHeight * 0.8 - place.minY) / tall)))
            }
        } else { shape.fill(style.fill) }
    }
}

/// The typing bubble's three dots, in turn.
private struct TypingDots: View {
    let time: Double
    let since: Double
    let size: CGFloat
    let colour: Color
    @Environment(\.lyricReduceMotion) private var reduceMotion

    var body: some View {
        let dot = size * 0.3
        HStack(spacing: size * 0.2) {
            ForEach(0..<3, id: \.self) { index in
                let phase = (time - since - Double(index) * 0.16) / 1.1
                let wave = max(0, sin(2 * .pi * phase))
                Circle().fill(colour)
                    .frame(width: dot, height: dot)
                    .opacity(0.4 + 0.6 * wave)
                    .offset(y: reduceMotion ? 0 : -size * 0.16 * CGFloat(wave))
            }
        }
        .frame(height: size * 1.2)
        .padding(.horizontal, size * 0.62)
        .padding(.vertical, size * 0.4)
    }
}

/// The typing bubble.
private struct TypingBubble: View {
    let time: Double
    let since: Double
    let size: CGFloat
    let style: ThreadBubbleStyle
    var stageHeight: CGFloat = 0

    /// Its size for type `size`: what a message grows from.
    static func size(_ size: CGFloat) -> CGSize { CGSize(width: size * 2.54, height: size * 2) }

    var body: some View {
        TypingDots(time: time, since: since, size: size, colour: style.dots)
            .background { ThreadFill(shape: RoundedRectangle(cornerRadius: size * TextThread.cornerEms, style: .continuous), style: style, stageHeight: stageHeight) }
    }
}

/// The thread at `time`: its bubbles stacked up from the stage's foot in a
/// centred column, fading out at the top.
struct TextThreadView: View {
    let messages: [TextThread.Message]
    let time: Double
    let stageSize: CGSize
    /// The stage's base type size (the size slider included).
    let baseSize: CGFloat
    var mood: TrackMood = .neutral
    /// Typing bubbles in the gaps (the Interludes setting).
    var typing = true
    /// Whether `messages` begins with the song's first line: a typing bubble
    /// waits in the lead-in.
    var songStart = false
    /// Room kept at the foot, clear of a kept title card.
    var footInset: CGFloat = 0
    /// Karaoke mode: words always swept, the singer in Sung sweep's grey.
    var karaoke = false
    /// The type size, when the caller sets it (Karaoke's); nil works it
    /// out from `baseSize` and the stage.
    var typeSize: CGFloat? = nil
    /// The bubbles' reactions by message id, worked out with the bubbles
    /// before `messages` (`TextThread.reactions`); nil works them out from
    /// `messages` alone.
    var reactions: [Int: TextThread.Reaction]? = nil
    /// Picture cards by message id, and who the call card names.
    var cards: [Int: MessageCard] = [:]
    var caller = MessageCard.Caller()
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricReduceMotion) private var reduceMotion
    @Environment(\.textThreadDocked) private var docked
    @Environment(\.textThreadAvatar) private var avatar

    /// How many of the newest elements are kept laid out.
    static let kept = 9
    /// Docked, enough to fill a tall chat to its top.
    static let keptDocked = 40

    var body: some View {
        let elements = TextThread.elements(messages, typing: typing, songStart: songStart)
        // Karaoke keeps still around the singer.
        let sections = Self.sections(elements, messages: messages, songStart: songStart, docked: docked, karaoke: karaoke)
        let poses = elements.map {
            TextThread.pose($0, messages: messages, time: time, reduceMotion: reduceMotion, sections: sections)
        }
        // Each bubble's room as those further and further up the thread see it.
        let rooms: [[CGFloat]] = elements.indices.map { index in
            guard !reduceMotion, poses[index].shown, TextThread.moving(elements[index], messages: messages, sections: sections, at: time) else { return [CGFloat(poses[index].room)] }
            return (0..<Self.kept).map { CGFloat(TextThread.pose(elements[index], messages: messages, time: time - Double($0) * TextThread.chainLag, reduceMotion: false, sections: sections).room) }
        }
        let visible = Array(elements.indices.filter { poses[$0].shown }.suffix(docked ? Self.keptDocked : Self.kept))
        let reactions = reactions ?? TextThread.reactions(messages)
        // Received grey on the left, sent violet on the right.
        let lead = karaoke ? ThreadBubbleStyle.karaokeGrey : ThreadBubbleStyle.grey(ink)
        let backing = ThreadBubbleStyle.violet(ink, karaoke: karaoke)
        if docked {
            // A chat app's conversation: the edges, the picture column, the
            // newest at the foot, older ones going back under the header.
            let em = TextThread.dockType * LyricLayer.karaokeScale(Settings.shared.lyricScale)
            let dock = TextThread.dockGeometry(width: stageSize.width, em: em)
            ThreadStack(maxBubble: dock.maxBubble, bottomInset: TextThread.dockEdge * em / TextThread.dockType + footInset) {
                ForEach(visible, id: \.self) { index in
                    ThreadElementView(index: index, elements: elements, poses: poses, rooms: rooms[index], isTop: visible.first == index,
                                      messages: messages, time: time, em: em, lead: lead, backing: backing,
                                      reactions: reactions, avatar: ThreadElementView.Avatar(image: avatar, size: TextThread.dockAvatar * em / TextThread.dockType,
                                                                       gap: TextThread.dockAvatarGap * em / TextThread.dockType),
                                      sections: sections, stageHeight: stageSize.height,
                                      cards: cards, caller: caller, maxBubble: dock.maxBubble)
                }
            }
            .frame(width: dock.column, height: stageSize.height)
            .padding(.leading, dock.leading)
            .frame(width: stageSize.width, height: stageSize.height, alignment: .leading)
            .coordinateSpace(name: ThreadFill<Rectangle>.space)
            .modifier(ThreadTopEdge(edge: .docked(em: em, height: stageSize.height), top: 0, still: reduceMotion))
            .clipped()
        } else {
            let em = typeSize ?? TextThread.typeSize(base: baseSize, stage: stageSize)
            let (maxBubble, column, offset) = TextThread.geometry(stage: stageSize, em: em)
            let height = max(0, stageSize.height - em * 0.5)
            // A small floating panel has no room for pictures.
            let cards = stageSize.height - footInset >= em * MessageCard.stageEms ? cards : [:]
            let tall = TextThread.newestCard(visible, elements: elements, poses: poses, messages: messages, cards: cards)
            ThreadStack(maxBubble: maxBubble, bottomInset: em * 0.75 + footInset) {
                ForEach(visible, id: \.self) { index in
                    ThreadElementView(index: index, elements: elements, poses: poses, rooms: rooms[index], isTop: visible.first == index,
                                      messages: messages, time: time, em: em, lead: lead, backing: backing,
                                      reactions: reactions, sections: sections, stageHeight: stageSize.height,
                                      cards: cards, caller: caller, maxBubble: maxBubble)
                }
            }
            .frame(width: column, height: height)
            .offset(x: offset)
            .frame(width: stageSize.width, height: stageSize.height)
            .coordinateSpace(name: ThreadFill<Rectangle>.space)
            .modifier(ThreadTopEdge(edge: .free(em: em, height: height, card: tall), top: (stageSize.height - height) / 2, still: reduceMotion))
        }
    }

    static func sections(_ elements: [TextThread.Element], messages: [TextThread.Message], songStart: Bool, docked: Bool, karaoke: Bool) -> TextThread.Sections {
        // Karaoke keeps still around the singer.
        guard !karaoke else { return .none }
        var sections = TextThread.sections(messages, songStart: songStart, clears: !docked)
        sections.slams = TextThread.slams(messages)
        for (index, element) in elements.enumerated() where index > 0 {
            if case .message(let m) = element, case .typing = elements[index - 1] { sections.dots.insert(m) }
        }
        return sections
    }

    /// The received side (the left) or the sent one, as the song's sides
    /// have it (`TextThread.Sides`).
    static func side(_ message: TextThread.Message) -> Int {
        message.sent ? 1 - TextThread.singerSide : TextThread.singerSide
    }
}

/// Draws `TextThread.TopEdge` over the whole thread (`wlThreadEdge`): the blur
/// follows the height on screen, so it builds up across bubbles and within one.
struct ThreadTopEdge: ViewModifier {
    let edge: TextThread.TopEdge
    let top: CGFloat
    /// Reduce Motion: it only fades.
    let still: Bool

    func body(content: Content) -> some View {
        content
            // (Room for a bubble flying in from under the stage.)
            .steadyForShader(margin: SteadyEffect.stepped(edge.radius * 10))
            .layerEffect(pass(CGPoint(x: 1, y: 0), fade: 0), maxSampleOffset: CGSize(width: reach, height: 0), isEnabled: !still)
            .layerEffect(pass(CGPoint(x: 0, y: 1), fade: edge.fade), maxSampleOffset: CGSize(width: 0, height: reach))
            .drawnAsOne()
    }

    private var reach: CGFloat { edge.radius * 2.6 }
    private func pass(_ axis: CGPoint, fade: CGFloat) -> Shader {
        ShaderLibrary.wlThreadEdge(.float(top), .float(edge.zone), .float(fade), .float(still ? 0 : edge.radius), .float2(axis))
    }
}

/// A bubble against its place, as its pose has it.
private struct BubbleMotion: GeometryEffect {
    let pose: TextThread.Pose
    /// 0 left, 1 right.
    let side: Int
    let em: CGFloat
    let stageHeight: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let outward: CGFloat = side == 0 ? -1 : 1
        let anchor = CGPoint(x: side == 0 ? 0 : size.width, y: size.height)
        let down = CGFloat(pose.drop) * size.height + CGFloat(pose.dropEms) * em - CGFloat(pose.lift) * stageHeight
        return ProjectionTransform(CGAffineTransform(translationX: anchor.x + outward * CGFloat(pose.out) * em, y: anchor.y + down)
            .rotated(by: -outward * CGFloat(pose.tilt) * .pi / 180)
            .scaledBy(x: CGFloat(pose.width), y: CGFloat(pose.height))
            .translatedBy(x: -anchor.x, y: -anchor.y))
    }
}

/// One element of the thread: a bubble with its grouped corners, or the
/// typing bubble. (A view of its own: a branching helper returning
/// `some View` inside a body can crash the Release compiler.)
private struct ThreadElementView: View {
    let index: Int
    let elements: [TextThread.Element]
    let poses: [TextThread.Pose]
    let rooms: [CGFloat]
    let isTop: Bool
    let messages: [TextThread.Message]
    let time: Double
    let em: CGFloat
    /// The received side's colours and the sent side's.
    let lead: ThreadBubbleStyle
    let backing: ThreadBubbleStyle
    let reactions: [Int: TextThread.Reaction]
    /// Docked: the singer's picture, beside the last bubble of each run.
    var avatar: Avatar? = nil
    var sections = TextThread.Sections.none
    var stageHeight: CGFloat = 0
    var cards: [Int: MessageCard] = [:]
    var caller = MessageCard.Caller()
    var maxBubble: CGFloat = .infinity
    @Environment(\.lyricReduceMotion) private var reduceMotion

    /// The picture on this element's message, `m`.
    private func card(_ m: Int) -> ThreadCard? {
        guard let card = cards[messages[m].id] else { return nil }
        let opened = TextThread.opens(messages[m], flies: sections.fliesIn(m))
        let picture = MessageCardPictures.picture(for: card.kind).flatMap { MessageCardPictures.shared.image($0) }
        return ThreadCard(card: card, picture: picture, caller: caller,
                          t: MessageCard.clock(time - opened, still: reduceMotion),
                          width: min(em * MessageCard.widthEms, maxBubble))
    }

    /// Whether the element above is drawn and in the same section: a
    /// section leaves without changing the next one's corners or gaps.
    private var joinsAbove: Bool {
        guard !isTop, index > 0 else { return false }
        guard case .message(let above) = elements[index - 1], case .message(let here) = elements[index] else { return true }
        return messages[here].quote == nil && sections.leave(above) == sections.leave(here)
    }

    private var joinsBelow: Bool {
        guard index + 1 < elements.count else { return false }
        guard case .message(let below) = elements[index + 1], case .message(let here) = elements[index] else { return true }
        return messages[below].quote == nil && sections.leave(below) == sections.leave(here)
    }

    struct Avatar {
        var image: NSImage?
        var size: CGFloat
        var gap: CGFloat
        /// Fades over to the next bubble of the run as that one arrives,
        /// rather than jumping there.
        var opacity: Double = 1
    }

    /// The singer's picture on this element: the last of a run of the
    /// singer's bubbles (a typing bubble after them carries it on), fading
    /// out as the next one of the run comes in.
    private func avatarHere(side: Int, backing: Bool) -> Avatar? {
        guard var avatar, !backing, side == TextThread.singerSide else { return nil }
        guard index + 1 < elements.count else { return avatar }
        let next = elements[index + 1]
        let continues: Bool
        switch next {
        case .typing: continues = true
        case .message(let m): continues = TextThreadView.side(messages[m]) == side && !messages[m].backing
        }
        guard continues else { return avatar }
        avatar.opacity = max(0, 1 - poses[index + 1].opacity)
        return avatar.opacity > 0.001 ? avatar : nil
    }

    /// The side of the next bubble, for a typing bubble.
    private var nextSide: Int? {
        guard index + 1 < elements.count, case .message(let m) = elements[index + 1] else { return nil }
        return TextThreadView.side(messages[m])
    }

    var body: some View {
        let pose = poses[index]
        switch elements[index] {
        case .message(let m):
            let message = messages[m]
            let side = TextThreadView.side(message)
            let sameAbove = Self.sameSide(joinsAbove ? elements[index - 1] : nil, side: side, messages: messages)
            let below: Double = joinsBelow
                && Self.sameSide(elements[index + 1], side: side, messages: messages) ? poses[index + 1].room : 0
            let size = TextThread.size(of: message, em: em)
            let card = card(m)
            VStack(alignment: side == 0 ? .leading : .trailing, spacing: 0) {
                if let quote = message.quote { ReplyQuote(text: quote, size: size, side: side) }
                MessageBubble(message: message, time: time, size: size, style: side == TextThread.singerSide ? lead : backing,
                              corners: Self.corners(side: side, size: size, sameAbove: sameAbove, sameBelow: below),
                              open: card == nil ? pose.open : 1, fromDots: sections.dots.contains(m), slams: sections.slams.contains(m) && !sections.fliesIn(m) && !sections.dots.contains(m), stageHeight: stageHeight,
                              side: side, avatar: avatarHere(side: side, backing: message.backing),
                              reaction: card == nil ? reactions[message.id] : nil, card: card)
            }
                .blur(radius: pose.blur * em)
                .modifier(BubbleMotion(pose: card == nil ? pose : pose.scaledOpen, side: side, em: em, stageHeight: stageHeight))
                .opacity(card == nil ? pose.opacity : min(pose.opacity, Easing.smoothstep(pose.open / 0.35)))
                .layoutValue(key: ThreadSide.self, value: side)
                .layoutValue(key: ThreadRoom.self, value: rooms)
                .layoutValue(key: ThreadGap.self, value: sameAbove ? em * 0.12 : em * 0.5)
        case .typing(let from, _):
            // On the side of the bubble it waits for.
            let side = nextSide ?? TextThread.singerSide
            TypingBubble(time: time, since: from, size: em, style: side == TextThread.singerSide ? lead : backing, stageHeight: stageHeight)
                .overlay(alignment: .bottomLeading) {
                    if let avatar = avatarHere(side: side, backing: false) {
                        ThreadAvatar(image: avatar.image, size: avatar.size)
                            .opacity(avatar.opacity)
                            .offset(x: -(avatar.size + avatar.gap))
                    }
                }
                .blur(radius: pose.blur * em)
                .modifier(BubbleMotion(pose: pose, side: side, em: em, stageHeight: stageHeight))
                .opacity(pose.opacity)
                .layoutValue(key: ThreadSide.self, value: side)
                .layoutValue(key: ThreadRoom.self, value: rooms)
                .layoutValue(key: ThreadGap.self, value: em * 0.5)
        }
    }

    /// Whether `element` is a bubble on `side` (consecutive bubbles there group).
    static func sameSide(_ element: TextThread.Element?, side: Int, messages: [TextThread.Message]) -> Bool {
        if case .message(let m)? = element { return TextThreadView.side(messages[m]) == side }
        return false
    }

    /// Big round corners; tight ones on the sender's side where the bubble
    /// meets another from the same side (easing in as the one below arrives).
    static func corners(side: Int, size: CGFloat, sameAbove: Bool, sameBelow: Double) -> ThreadCorners {
        let big = size * TextThread.cornerEms, tight = size * TextThread.tightEms
        let top = sameAbove ? tight : big
        let bottom = big + (tight - big) * CGFloat(sameBelow)
        return side == 0
            ? ThreadCorners(topLeading: top, bottomLeading: bottom, bottomTrailing: big, topTrailing: big)
            : ThreadCorners(topLeading: big, bottomLeading: big, bottomTrailing: bottom, topTrailing: top)
    }
}

/// The thread drawn docked, as a chat app's conversation (`TextThread.dock*`):
/// set by the chat screen for its chat.
private struct TextThreadDockedKey: EnvironmentKey { static let defaultValue = false }
/// The picture beside the singer's bubbles when docked: the song's cover.
private struct TextThreadAvatarKey: EnvironmentKey { static let defaultValue: NSImage? = nil }

extension EnvironmentValues {
    var textThreadDocked: Bool {
        get { self[TextThreadDockedKey.self] }
        set { self[TextThreadDockedKey.self] = newValue }
    }
    var textThreadAvatar: NSImage? {
        get { self[TextThreadAvatarKey.self] }
        set { self[TextThreadAvatarKey.self] = newValue }
    }
}

/// The singer's picture beside the last bubble of each of their runs, when
/// docked: the song's cover, square as the chat screen's covers are.
private struct ThreadAvatar: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
        ZStack {
            shape.fill(Color(white: 0.2))
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}

/// A word's entrance in a bubble: the glide (`TextThread.glidePose`) with
/// Match the style, else the chosen word entrance.
private struct ThreadWordEntrance: ViewModifier {
    let typed: Bool
    let glide: Double
    /// Show next word is on: the word was there faintly before.
    let previewed: Bool
    var dropShare: CGFloat = 1
    let size: CGFloat
    let presentation: WordPresentation
    let arrival: WordArrival
    var byLetters = false
    @Environment(\.lyricReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if typed {
            // Before its onset (Show next word): faintly where its glide
            // starts, below its place and small, not where it will settle
            // (owner, 1 Dec). From its onset that same copy glides up into
            // place, no fainter than its preview was. It is already there to
            // read, so it doesn't come out of a blur.
            let pose = TextThread.glidePose(glide)
            let opacity = glide <= 0 ? presentation.opacity
                : previewed ? max(pose.opacity, min(presentation.opacity, TextThread.previewGhost)) : pose.opacity
            content
                .scaleEffect(reduceMotion ? 1 : pose.scale, anchor: .bottomLeading)
                .offset(y: reduceMotion ? 0 : pose.drop * dropShare * size)
                .blur(radius: reduceMotion || previewed ? 0 : pose.blur * size)
                .opacity(opacity)
        } else {
            content.modifier(WordEntrance(progress: presentation.progress, style: arrival, size: size, direction: 1,
                                          visibility: presentation.opacity, arrival: presentation.arrival, byLetters: byLetters))
        }
    }
}
