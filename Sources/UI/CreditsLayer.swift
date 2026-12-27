import SwiftUI

// MARK: - Production credits
//
// Lyric services publish credits ("Produced by: …", "作词 : …") as timed rows
// ahead of the lyric. They are not sung, so the lead layer skips them
// (`Line.credit`), but they are worth showing: set as a film's opening
// credits are, small in a corner, what someone did over their name
// (`CreditsLayer`). Text messages has them as messages, and Book on its title
// page. (Until 24 Dec 2026 each came through like a line of the lyric, as big
// and as bright, across the top or the foot.)

enum LyricCreditCues {
    static let settingKey = "custom.creditsLayer"

    static var isOn: Bool { isOn(in: .standard) }
    /// In one lyric style's preferences (`LyricStyle`).
    static func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: settingKey) as? Bool ?? true }

    struct Cue: Identifiable, Equatable {
        var id: Int
        var text: String
        var start: Double
        var end: Double
        var words: [LyricsFetcher.Word]
        /// By the clock of a layout that plays at `tempo` (`LyricTempo`).
        func paced(_ tempo: Double) -> Cue {
            guard tempo != 1 else { return self }
            return Cue(id: id, text: text, start: start * tempo, end: end * tempo, words: words.map { .init(text: $0.text, start: $0.start * tempo, end: $0.end * tempo) })
        }
    }

    /// Time between one credit arriving and the next, and how long each stays.
    static let stagger = 8.0
    static let minimumHold = 11.0
    static let fadeIn = 0.5
    static let fadeOut = 1.5

    /// One cue per credit line. Credits that share a time (or have none to
    /// speak of) arrive one after another instead of piling up, and none
    /// before `notBefore` (the song's opening title, `OpeningTitle`, has
    /// the screen until then).
    static func cues(in lines: [LyricsFetcher.Line], title: String = "", artist: String = "",
                     notBefore: Double = 0) -> [Cue] {
        var cues: [Cue] = []
        var cursor = notBefore
        // The song's own title and artist are the opening title's: the lyric
        // file's headings, bare names and repeated credits are dropped.
        let names = LyricCredits.TrackNames(title: title, artist: artist)
        var seenText = Set<String>()
        // A song not sung in Chinese shows its Chinese-labelled credits in
        // English, and none of a Chinese catalogue's notices.
        let translate = LyricCredits.sungInAnotherLanguage(lines)
        for line in lines where line.credit == true {
            guard !names.isHeading(line.text), !names.isLoneName(line.text) else { continue }
            guard let shown = translate ? LyricCredits.englishCredit(line.text) : line.text else { continue }
            guard seenText.insert(LyricQuery.normalize(shown)).inserted else { continue }
            let text = shown.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, line.start.isFinite else { continue }
            let start = max(line.start, cursor)
            cursor = start + stagger
            let spell = min(3.5, 0.2 * Double(text.count))
            // From its last word arriving to leaving takes half what it used to.
            let hold = 0.2 + max(0.4, spell) + (minimumHold + min(5.0, Double(text.count) * 0.12) - 0.2 - max(0.4, spell)) / 2
            let words = LyricsFetcher.distributeWords(in: text, from: start + 0.2, to: start + 0.2 + max(0.4, spell))
            guard !words.isEmpty else { continue }
            cues.append(Cue(id: cues.count, text: text, start: start, end: start + hold, words: words))
        }
        return cues
    }

    /// 0...1: eases in, holds, then fades out slowly.
    static func level(of cue: Cue, at time: Double) -> Double {
        if time < cue.start { return 0 }
        if time < cue.start + fadeIn { return Easing.smoothstep((time - cue.start) / fadeIn) }
        if time <= cue.end { return 1 }
        return 1 - Easing.smoothstep((time - cue.end) / fadeOut)
    }

    /// 0 while the cue is up, then 0...1 as it leaves.
    static func exitProgress(of cue: Cue, at time: Double) -> Double {
        time <= cue.end ? 0 : Easing.smoothstep((time - cue.end) / fadeOut)
    }
}

/// The credits of the songs on screen, worked out once a song. Every lyric
/// frame used to do it afresh: each name through the word splitter, which for
/// a Japanese or Chinese one opens a dictionary's files, was a quarter of
/// the main thread for the whole of such a song (measured 25 Dec 2026).
@MainActor
final class LyricCreditMemo {
    struct Key: Equatable {
        /// The lyrics (`LyricSceneKey.fingerprint`) and their credit lines.
        var fingerprint: Int
        var credits: [LyricsFetcher.Line]
        var title: String, artist: String
        var notBefore: Double
    }
    struct Credits {
        var cues: [LyricCreditCues.Cue]
        var pages: [CreditTitles.Page]
        static let none = Credits(cues: [], pages: [])
    }
    /// The song playing and those leaving after it.
    private static let kept = 4
    private var memo: [(key: Key, value: Credits)] = []
    private(set) var builds = 0

    func credits(in lines: [LyricsFetcher.Line], fingerprint: Int, title: String, artist: String, notBefore: Double) -> Credits {
        let credits = lines.filter { $0.credit == true }
        guard !credits.isEmpty else { return .none }
        let key = Key(fingerprint: fingerprint, credits: credits, title: title, artist: artist, notBefore: notBefore)
        if let known = memo.first(where: { $0.key == key }) { return known.value }
        let cues = LyricCreditCues.cues(in: lines, title: title, artist: artist, notBefore: notBefore)
        let value = Credits(cues: cues, pages: CreditTitles.pages(cues))
        memo.insert((key, value), at: 0)
        if memo.count > Self.kept { memo.removeLast() }
        builds += 1
        return value
    }
}

/// The credits as a film sets them.
enum CreditTitles {
    struct Title: Identifiable, Equatable {
        var id: Int
        var role: String
        var names: String
    }
    /// What is up at one time: one title, or up to three of a long list.
    struct Page: Identifiable, Equatable {
        var id: Int
        var titles: [Title]
        var start: Double
        var end: Double
    }

    /// Someone who did several things is named once.
    static let nouns: [String: String] = [
        "written": "Written", "lyrics": "Lyrics", "words": "Lyrics", "composed": "Music", "music": "Music", "produced": "Production", "prod.": "Production", "prod": "Production",
        "arranged": "Arrangement", "mixed": "Mixing", "mastered": "Mastering", "engineered": "Engineering", "recorded": "Recording", "performed": "Performance",
    ]

    static func title(_ text: String, id: Int) -> Title {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var role = "", names = line
        if let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            role = String(line[..<colon])
            names = String(line[line.index(after: colon)...])
        } else if let by = line.range(of: " by ", options: .caseInsensitive) {
            role = String(line[..<by.upperBound])
            names = String(line[by.upperBound...])
        }
        role = role.trimmingCharacters(in: .whitespacesAndNewlines)
        // "A/B" and "A / B" as a list of people.
        names = names.components(separatedBy: CharacterSet(charactersIn: "/／、")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
        return names.isEmpty ? Title(id: id, role: "", names: role) : Title(id: id, role: role, names: names)
    }

    /// A role on its own, as it is written beside others ("Produced by" and
    /// "Mixed by" as "Production · Mixing").
    static func noun(_ role: String) -> String {
        guard role.lowercased().hasSuffix(" by") else { return role }
        let word = String(role.dropLast(3))
        return nouns[word.lowercased()] ?? word
    }

    static func titles(_ cues: [LyricCreditCues.Cue]) -> [Title] {
        var order: [String] = [], roles: [String: [String]] = [:], names: [String: String] = [:]
        for cue in cues {
            let title = title(cue.text, id: 0), key = LyricQuery.normalize(title.names).isEmpty ? title.names : LyricQuery.normalize(title.names)
            if names[key] == nil { order.append(key); names[key] = title.names }
            if !title.role.isEmpty, !(roles[key] ?? []).contains(where: { noun($0).caseInsensitiveCompare(noun(title.role)) == .orderedSame }) { roles[key, default: []].append(title.role) }
        }
        return order.enumerated().map { index, key in
            let done = roles[key] ?? []
            return Title(id: index, role: done.count == 1 ? done[0] : done.map(noun).joined(separator: " · "), names: names[key] ?? "")
        }
    }

    static let between = 0.45, fadeIn = 0.55, fadeOut = 0.5

    /// One title at a time, or three where there are many: never two pages
    /// together, and a long list is over in half the time it took.
    static func pages(_ cues: [LyricCreditCues.Cue]) -> [Page] {
        guard let first = cues.first else { return [] }
        let titles = titles(cues), each = titles.count > 4 ? 3 : 1
        var at = first.start, pages: [Page] = []
        for start in stride(from: 0, to: titles.count, by: each) {
            let shown = Array(titles[start..<min(titles.count, start + each)])
            let read = 3.6 + min(3.0, 0.045 * Double(shown.map { $0.names.count + $0.role.count }.reduce(0, +)))
            pages.append(Page(id: pages.count, titles: shown, start: at, end: at + read))
            at += read + between
        }
        return pages
    }

    /// 0...1 for the title `place` down its page: each a moment after the one over it.
    static func level(of page: Page, place: Int, at time: Double) -> Double {
        let after = 0.14 * Double(place)
        return Easing.smoothstep((time - page.start - after) / fadeIn) * (1 - Easing.smoothstep((time - page.end) / fadeOut))
    }
}

struct CreditsLayer: View {
    let pages: [CreditTitles.Page]
    let time: Double
    let stageSize: CGSize
    let baseSize: CGFloat
    /// Low on the right, unless the song's title card is there.
    var onLeft = false
    /// At the head, while a translation or a romanisation runs along the foot.
    var atTop = false
    let mood: TrackMood
    @SurfaceStyle private var surfaceStyle
    @Environment(\.lyricInk) private var ink
    @Environment(\.lyricReduceMotion) private var reduceMotion

    static let nameShare: CGFloat = 0.44, roleShare: CGFloat = 0.25

    var body: some View {
        let side: HorizontalAlignment = onLeft ? .leading : .trailing
        ZStack(alignment: Alignment(horizontal: side, vertical: atTop ? .top : .bottom)) {
            Color.clear
            ForEach(pages) { page in
                if time > page.start, time < page.end + CreditTitles.fadeOut {
                    VStack(alignment: side, spacing: baseSize * 0.20) {
                        ForEach(Array(page.titles.enumerated()), id: \.element.id) { place, title in
                            titleView(title, side: side, level: CreditTitles.level(of: page, place: place, at: time), leaving: time > page.end)
                        }
                    }
                    .frame(maxWidth: stageSize.width * 0.34, alignment: Alignment(horizontal: side, vertical: .center))
                }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func titleView(_ title: CreditTitles.Title, side: HorizontalAlignment, level: Double, leaving: Bool) -> some View {
        let settings = surfaceStyle.settings, colour = ink.base.sweeps ? ink.base.sung : ink.base.rest, text: TextAlignment = side == .leading ? .leading : .trailing
        return VStack(alignment: side, spacing: baseSize * 0.035) {
            if !title.role.isEmpty {
                Text(title.role).font(settings.lyricFont(size: max(12, baseSize * Self.roleShare), hero: false, mood: mood))
                    .foregroundStyle(colour.opacity(0.66)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(title.names).font(settings.lyricFont(size: max(17, baseSize * Self.nameShare), hero: false, mood: mood))
                .foregroundStyle(colour).lineLimit(2).minimumScaleFactor(0.6)
        }
        .multilineTextAlignment(text)
        .lyricShadow(0.35, radius: 5, y: 1)
        .opacity(level)
        .offset(y: reduceMotion || leaving ? 0 : baseSize * 0.10 * (1 - level))
    }
}
