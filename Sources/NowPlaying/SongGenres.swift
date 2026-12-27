import Foundation

/// The genre of a song whose player names none (Spotify, a browser), from
/// Apple's public song search. For Matched to the song alone, which picks its
/// mix by it. (The owner, 27 Dec 2026: "and yes look up genre".)
///
/// A song is asked about once, by its title and artist, and the answer is
/// remembered on this Mac, "none found" as well. No account is involved.
@MainActor
final class SongGenres: ObservableObject {
    static let shared = SongGenres()
    static let storeKey = "custom.songGenres"
    static let capacity = 600

    /// By song (`key`); an empty one: asked, and none found.
    @Published private(set) var known: [String: String]
    private var asking: Set<String> = []
    /// Oldest first.
    private var order: [String]
    private let defaults: UserDefaults
    private let find: @Sendable (String, String) async -> Answer
    static let styleKey = "custom.artistStyles"
    /// By artist: what their styles amount to (`MusicKind.of(styles:)`); empty where they have none.
    @Published private(set) var styled: [String: String]
    private var styleOrder: [String]
    private let styles: @Sendable (String) async -> [String: Int]?
    /// MusicBrainz is often too busy to answer: asked again after so many seconds, then not for a while.
    private let retries: [Double]

    enum Answer: Equatable, Sendable {
        case genre(String), none
        /// No answer (offline): it may be asked again later.
        case failed
    }

    init(defaults: UserDefaults = .standard, find: (@Sendable (String, String) async -> Answer)? = nil,
         styles: (@Sendable (String) async -> [String: Int]?)? = nil, retries: [Double] = [2.5, 5, 10, 20]) {
        self.defaults = defaults
        // (Tests never reach the network.)
        self.find = find ?? (AppRuntime.isUnitTesting ? { _, _ in .failed } : { await ArtworkProvider.shared.genre(title: $0, artist: $1) })
        self.styles = styles ?? (AppRuntime.isUnitTesting ? { _ in nil } : { await ArtistAliases.shared.styles(of: ArtworkProvider.primaryArtist($0)) })
        self.retries = retries
        let artists = (defaults.array(forKey: Self.styleKey) as? [[String]] ?? []).filter { $0.count == 2 }
        styleOrder = artists.map { $0[0] }
        styled = Dictionary(artists.map { ($0[0], $0[1]) }, uniquingKeysWith: { _, last in last })
        let stored = defaults.array(forKey: Self.storeKey) as? [[String]] ?? []
        let pairs = stored.filter { $0.count == 2 }
        order = pairs.map { $0[0] }
        known = Dictionary(pairs.map { ($0[0], $0[1]) }, uniquingKeysWith: { _, last in last })
    }

    static func key(title: String, artist: String) -> String {
        ArtworkProvider.normalize(ArtworkProvider.primaryArtist(artist)) + "|" + ArtworkProvider.normalize(title)
    }

    /// The song's genre, if it is known by now. If not, it is asked for, and published when it comes.
    func genre(title: String, artist: String) -> String? {
        let key = Self.key(title: title, artist: artist)
        if let genre = known[key] { return genre.isEmpty ? nil : genre }
        guard !key.hasPrefix("|"), !key.hasSuffix("|"), asking.insert(key).inserted else { return nil }
        Task { [weak self, find] in
            let answer = await find(title, artist)
            guard let self else { return }
            switch answer {
            case .genre(let genre): self.keep(genre, for: key)
            case .none: self.keep("", for: key)
            // (Not before a while: the lyric view asks on every frame.)
            case .failed:
                try? await Task.sleep(for: .seconds(120))
                self.asking.remove(key)
            }
        }
        return nil
    }

    /// What kind of music a song is: `genre`, or where that says as little as "Alternative", the artist's styles, once
    /// they are known. They are asked for then, once per artist, and remembered.
    func kind(_ genre: String?, artist: String) -> MusicKind? {
        guard let kind = MusicKind.of(genre), kind == .indie else { return MusicKind.of(genre) }
        return style(of: artist) ?? .indie
    }
    private func style(of artist: String) -> MusicKind? {
        let key = ArtworkProvider.normalize(ArtworkProvider.primaryArtist(artist))
        if let known = styled[key] { return MusicKind(rawValue: known) }
        guard !key.isEmpty, asking.insert("style|" + key).inserted else { return nil }
        Task { [weak self, styles, retries] in
            for wait in [0] + retries {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard let found = await styles(artist) else { continue }
                self?.keepStyle(MusicKind.of(styles: found)?.rawValue ?? "", for: key); return
            }
            try? await Task.sleep(for: .seconds(300))
            self?.asking.remove("style|" + key)
        }
        return nil
    }
    private func keepStyle(_ kind: String, for key: String) {
        asking.remove("style|" + key)
        if styled[key] == nil { styleOrder.append(key) }
        styled[key] = kind
        while styleOrder.count > Self.capacity { styled[styleOrder.removeFirst()] = nil }
        defaults.set(styleOrder.map { [$0, styled[$0] ?? ""] }, forKey: Self.styleKey)
    }

    private func keep(_ genre: String, for key: String) {
        asking.remove(key)
        if known[key] == nil { order.append(key) }
        known[key] = genre
        while order.count > Self.capacity { known[order.removeFirst()] = nil }
        defaults.set(order.map { [$0, known[$0] ?? ""] }, forKey: Self.storeKey)
    }
}

extension ArtworkProvider {
    /// What Apple's song search files the song under: the genre most of this artist's songs of that name have,
    /// or, where none is found of that name, most of the artist's.
    func genre(title: String, artist: String) async -> SongGenres.Answer {
        guard let found = await results(term: "\(Self.primaryArtist(artist)) \(title)") else { return .failed }
        return Self.genre(in: found, title: title, artist: artist).map { .genre($0) } ?? .none
    }

    static func genre(in results: [Result], title: String, artist: String) -> String? {
        let own = results.filter { artistMatches($0.artistName, wanted: artist) && !($0.primaryGenreName ?? "").isEmpty }, wanted = normalize(title)
        let named = own.filter { normalize($0.trackName ?? "") == wanted }, from = named.isEmpty ? own : named
        // (The search's order settles a tie; it knows which is the best known.)
        var counts: [String: Int] = [:]
        for result in from { counts[result.primaryGenreName ?? "", default: 0] += 1 }
        let most = counts.values.max() ?? 0
        return from.first { counts[$0.primaryGenreName ?? ""] == most }?.primaryGenreName
    }
}
