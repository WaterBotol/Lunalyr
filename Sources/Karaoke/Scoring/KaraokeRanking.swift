import Combine
import Foundation

// MARK: - Karaoke scoring: the top scores of the last 30 days
//
// One entry per song card: the song's one score, its title and artist, the
// names of the mics that sang (as they were named then) and the date. Kept
// on this Mac only, in the app's preferences as JSON, for a rolling 30 days:
// older entries drop off. No audio is ever kept. Clear Ranking empties it.

/// One song's place in the ranking.
struct KaraokeRankingEntry: Codable, Equatable, Identifiable {
    var id: UUID
    /// The song's one score (0…100).
    var score: Int
    var title: String
    var artist: String
    /// Who sang, in mic order, by the names they had then.
    var singers: [String]
    var date: Date

    init(id: UUID = UUID(), score: Int, title: String, artist: String, singers: [String], date: Date) {
        self.id = id
        self.score = score
        self.title = title
        self.artist = artist
        self.singers = singers
        self.date = date
    }

    /// "Lead & Alto".
    var who: String { KaraokeSongResult.joined(singers) }
}

/// The ranking: pure functions over entries, and a store that keeps them
/// in a `UserDefaults` (none: in memory only, as in the test host).
@MainActor
final class KaraokeRanking: ObservableObject {
    typealias Entry = KaraokeRankingEntry

    /// The UserDefaults key: the entries as JSON (dates in seconds since 1970).
    nonisolated static let key = "custom.karaoke.ranking"
    /// How long an entry is kept.
    nonisolated static let keptDays = 30
    nonisolated static var keptSeconds: TimeInterval { TimeInterval(keptDays) * 86_400 }
    /// How many the card lists.
    nonisolated static let cardCount = 5

    /// The app's, saved in its preferences; in memory only in the test host,
    /// whose preferences are not the owner's.
    static let shared = KaraokeRanking(defaults: AppRuntime.isUnitTesting ? nil : .standard)

    /// Every kept entry, best first.
    @Published private(set) var entries: [Entry] = []
    /// When Karaoke was last turned on: entries since are "Tonight". Kept
    /// in memory (a relaunch with Karaoke on starts a new night then).
    @Published private(set) var tonightSince: Date?

    private let defaults: UserDefaults?
    private let now: () -> Date

    init(defaults: UserDefaults?, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        let stored = defaults?.data(forKey: Self.key).map(Self.decode) ?? []
        entries = Self.ranked(Self.kept(stored, now: now()))
        // Entries past 30 days are dropped from the saved list too.
        if entries.count != stored.count { save() }
    }

    // MARK: The store

    /// Adds a song's score, and returns its entry.
    @discardableResult
    func add(score: Int, title: String, artist: String, singers: [String], date: Date? = nil) -> Entry {
        let entry = Entry(score: score, title: title, artist: artist, singers: singers, date: date ?? now())
        entries = Self.ranked(Self.kept(entries + [entry], now: now()))
        save()
        return entry
    }

    /// Takes an entry out (a song skipped back and sung again: its new score
    /// takes the place of the first).
    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    /// The best `count` entries of the last 30 days.
    func top(_ count: Int) -> [Entry] { Self.top(entries, count: count, now: now()) }

    /// The 1-based place of an entry among the last 30 days, or nil.
    func rank(of id: UUID) -> Int? { Self.rank(of: id, in: entries, now: now()) }

    /// Drops entries past 30 days (when Karaoke turns on; adding and reading
    /// also leave them out).
    func prune() {
        let kept = Self.ranked(Self.kept(entries, now: now()))
        guard kept != entries else { return }
        entries = kept
        save()
    }

    /// Karaoke turned on: a new night starts now.
    func startTonight() { tonightSince = now() }

    /// Clear Ranking: empties it, saved too.
    func clear() {
        entries = []
        defaults?.removeObject(forKey: Self.key)
    }

    private func save() {
        guard let defaults else { return }
        if entries.isEmpty { defaults.removeObject(forKey: Self.key) }
        else if let data = Self.encode(entries) { defaults.set(data, forKey: Self.key) }
    }

    // MARK: Pure

    /// The entries no older than 30 days at `now` (and none from the future
    /// by more than a day, a clock set wrong).
    nonisolated static func kept(_ entries: [Entry], now: Date) -> [Entry] {
        entries.filter { now.timeIntervalSince($0.date) <= keptSeconds && $0.date.timeIntervalSince(now) <= 86_400 }
    }

    /// Best first; on a tie, the earlier entry first.
    nonisolated static func ranked(_ entries: [Entry]) -> [Entry] {
        entries.enumerated().sorted { a, b in
            if a.element.score != b.element.score { return a.element.score > b.element.score }
            if a.element.date != b.element.date { return a.element.date < b.element.date }
            return a.offset < b.offset
        }.map(\.element)
    }

    nonisolated static func top(_ entries: [Entry], count: Int, now: Date) -> [Entry] {
        Array(ranked(kept(entries, now: now)).prefix(max(0, count)))
    }

    nonisolated static func rank(of id: UUID, in entries: [Entry], now: Date) -> Int? {
        ranked(kept(entries, now: now)).firstIndex { $0.id == id }.map { $0 + 1 }
    }

    /// Whether an entry is from tonight: since Karaoke was last turned on.
    nonisolated static func isTonight(_ entry: Entry, since: Date?) -> Bool {
        guard let since else { return false }
        return entry.date >= since
    }

    nonisolated static func encode(_ entries: [Entry]) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(entries)
    }

    /// The saved entries; unreadable data reads as none.
    nonisolated static func decode(_ data: Data) -> [Entry] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode([Entry].self, from: data)) ?? []
    }
}

// MARK: - The ranking as a list (Karaoke Controls)

/// One row of "Top Scores · last 30 days": rank, score, song, and under it
/// who sang, with the date for rows before tonight ("Alto · Sat 22 Nov");
/// tonight's rows carry a "Tonight" tag instead.
struct KaraokeRankingRow: Equatable, Identifiable {
    var id: UUID
    var rank: Int
    var score: Int
    var title: String
    /// "Lead & Alto" tonight; "Lead & Alto · Sat 22 Nov" before.
    var detail: String
    var tonight: Bool
    /// The song just sung (the score card's entry), highlighted.
    var isNew: Bool

    /// The best `count` of the last 30 days at `now`, as rows.
    static func rows(_ entries: [KaraokeRankingEntry], count: Int = KaraokeRanking.cardCount, now: Date,
                     tonightSince: Date?, newest: UUID?, locale: Locale = .current,
                     timeZone: TimeZone = .current) -> [KaraokeRankingRow] {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return KaraokeRanking.top(entries, count: count, now: now).enumerated().map { index, entry in
            let tonight = KaraokeRanking.isTonight(entry, since: tonightSince)
            let who = entry.who
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            var detail = who
            if !tonight {
                let date = formatter.string(from: entry.date)
                detail = who.isEmpty ? date : "\(who) · \(date)"
            }
            return KaraokeRankingRow(id: entry.id, rank: index + 1, score: entry.score,
                                     title: title.isEmpty ? "Unknown Song" : title, detail: detail,
                                     tonight: tonight, isNew: entry.id == newest)
        }
    }
}
