import AppKit
import CryptoKit

/// A cover's bytes, decoded and ready to draw. Made off the main thread.
struct DecodedCover: @unchecked Sendable {
    let data: Data
    let picture: CGImage
    /// The picture drawn 32 points small, to tell one from another by.
    let print: [UInt8]

    init?(_ data: Data?) {
        guard let data, let picture = ArtworkImage.decode(data) else { return nil }
        self.data = data
        self.picture = picture
        print = Self.print(of: picture)
    }

    /// The same on a background thread, for callers on the main actor.
    static func make(_ data: Data?) async -> DecodedCover? {
        guard let data else { return nil }
        return await Task.detached(priority: .userInitiated) { DecodedCover(data) }.value
    }

    private static func print(of picture: CGImage) -> [UInt8] {
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        bytes.withUnsafeMutableBytes { memory in
            guard let context = CGContext(data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return bytes
    }

    /// The same picture, saved twice or at two sizes. (An edition's small
    /// badge in a corner makes it another.)
    static func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        var sum = 0, far = 0
        for (x, y) in zip(a, b) {
            let apart = abs(Int(x) - Int(y))
            sum += apart
            if apart > 48 { far += 1 }
        }
        return sum < 5 * a.count && far * 200 < a.count
    }
}

/// A song's cover. One picture is one `NSImage` for as long as it is in hand:
/// whatever draws it goes by that, and a new one is a new cover to it.
@MainActor
final class SongCover {
    let image: NSImage
    let data: Data
    private let print: [UInt8]
    /// Where it was published, for players that publish covers.
    let address: URL?
    var pixels: Int { Int(image.size.width * image.size.height) }

    init(_ decoded: DecodedCover, address: URL? = nil) {
        image = ArtworkImage.image(decoded.picture)
        data = decoded.data
        print = decoded.print
        self.address = address
    }

    func isSamePicture(as other: SongCover) -> Bool {
        self === other || data == other.data || DecodedCover.same(print, other.print)
    }
}

/// The covers of the songs that have played and of the next ones, each kept
/// under the very song it is for: a cover used to be looked up by title and
/// artist, and a song's single, its album and a hits collection share those.
/// In memory, and those that were shown on disk, so a song played before has
/// its cover at once.
@MainActor
final class SongCovers {
    typealias Track = NowPlayingMonitor.Track

    static let shared = SongCovers(
        folder: AppRuntime.isUnitTesting ? nil : CoverFolder(CoverFolder.standard),
        library: { await LibraryArtwork.data(persistentID: $0) },
        catalogue: { await ArtworkProvider.shared.artworkData(title: $0.title, artist: $0.artist, album: $0.album, duration: $0.duration) })

    struct Kept {
        let cover: SongCover
        /// It came from the player, or was shown as the song's once. Without
        /// that it is the catalogue's, for a song that may have its own.
        let own: Bool
        fileprivate let bytes: Int

        @MainActor fileprivate init(_ cover: SongCover, own: Bool) {
            self.cover = cover
            self.own = own
            bytes = cover.pixels * 4 + cover.data.count
        }
    }

    /// Decoded covers held: about a dozen large ones.
    nonisolated static let capacity = 24, bytes = 80_000_000
    private var held = BoundedCache<String, Kept>(capacity: SongCovers.capacity, maxCost: SongCovers.bytes) { $0.bytes }
    private let folder: CoverFolder?
    private let library: @Sendable (String) async -> Data?
    private let catalogue: @Sendable (Track) async -> Data?

    nonisolated init(folder: CoverFolder? = nil, library: @escaping @Sendable (String) async -> Data? = { _ in nil },
         catalogue: @escaping @Sendable (Track) async -> Data? = { _ in nil }) {
        self.folder = folder
        self.library = library
        self.catalogue = catalogue
    }

    // MARK: Whose it is

    /// What a song's cover is kept under: its title, artist, album and length,
    /// and without an album the player's own identifier, if it has one. The
    /// first is the song's own; the others allow for the few seconds by which
    /// the queue and the player differ on a length.
    nonisolated static func keys(for track: Track) -> [String] {
        func plain(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard !track.isStream, !plain(track.title).isEmpty else { return [] }
        let album = plain(track.album ?? ""), names = [plain(track.title), plain(track.artist), album].joined(separator: "\u{1}")
        if album.isEmpty, let id = track.persistentID { return ["\(names)\u{1}#\(id)"] }
        let length = Int(track.duration.rounded())
        return [0, 1, -1, 2, -2, 3, -3].map { "\(names)\u{1}\(length + $0)" }
    }

    /// Two songs on one album, which has one cover.
    nonisolated static func shareAlbum(_ a: Track, _ b: Track) -> Bool {
        let album = ArtworkProvider.release(a.album)
        guard !a.isStream, !b.isStream, !album.isEmpty, album == ArtworkProvider.release(b.album) else { return false }
        return a.artist == b.artist || ArtworkProvider.artistMatches(a.artist, wanted: b.artist)
    }

    // MARK: Kept

    /// The song's cover, if it is in memory.
    func kept(for track: Track) -> Kept? {
        for key in Self.keys(for: track) { if let kept = held.value(for: key) { return kept } }
        return nil
    }

    /// The song's cover from memory, else from disk.
    func find(_ track: Track) async -> Kept? {
        if let kept = kept(for: track) { return kept }
        let keys = Self.keys(for: track)
        guard let folder, !keys.isEmpty, let decoded = await folder.cover(keys) else { return nil }
        // (The player's own may have come meanwhile.)
        if let kept = kept(for: track) { return kept }
        let found = Kept(SongCover(decoded), own: true)
        held.insert(found, for: keys[0])
        return found
    }

    /// `own`: it is the song's own, or has been shown as it.
    func keep(_ cover: SongCover, for track: Track, own: Bool) {
        guard let key = Self.keys(for: track).first else { return }
        let before = kept(for: track)
        guard own || before?.own != true else { return }
        held.insert(Kept(cover, own: own), for: key)
        if own, before?.own != true || before?.cover.data != cover.data { folder?.write(cover.data, under: key) }
    }

    // MARK: Ahead

    /// The cover of a song that is not on yet, only where it is surely that
    /// song's: kept from before, its own in the library, the album's that is
    /// on (`beside`), else the catalogue's for the same song on the same album.
    func ahead(of track: Track, beside: Track? = nil) async -> SongCover? {
        if let kept = await find(track) { return kept.cover }
        if let id = track.persistentID, let decoded = await DecodedCover.make(await library(id)) {
            // (An album's songs carry a copy each: one of them does for all.)
            let own = SongCover(decoded), album = beside.flatMap { Self.shareAlbum($0, track) ? kept(for: $0)?.cover : nil }
            keep(album.map { $0.isSamePicture(as: own) && $0.pixels >= own.pixels ? $0 : own } ?? own, for: track, own: true)
            return kept(for: track)?.cover
        }
        if let beside, Self.shareAlbum(beside, track), let kept = kept(for: beside) { return kept.cover }
        guard !Task.isCancelled, let decoded = await DecodedCover.make(await catalogue(track)) else { return kept(for: track)?.cover }
        keep(SongCover(decoded), for: track, own: false)
        return kept(for: track)?.cover
    }
}

/// Covers on disk, in the app's Caches folder: the files' names say nothing of
/// the songs, and the oldest go once there are many.
final class CoverFolder: @unchecked Sendable {
    /// Files and bytes kept, and the largest cover saved.
    static let most = 400, mostBytes = 120_000_000, largest = 8_000_000

    static var standard: URL {
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.verso.custom", isDirectory: true)
            .appendingPathComponent("Covers", isDirectory: true)
    }

    private let folder: URL
    private let queue = DispatchQueue(label: "local.verso.custom.covers", qos: .userInitiated)

    init(_ folder: URL) { self.folder = folder }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    /// The cover under the first of these keys that has one.
    func cover(_ keys: [String]) async -> DecodedCover? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                for file in keys.map(file) {
                    guard let decoded = DecodedCover(try? Data(contentsOf: file)) else { continue }
                    try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                    continuation.resume(returning: decoded)
                    return
                }
                continuation.resume(returning: nil)
            }
        }
    }

    func write(_ data: Data, under key: String) {
        guard data.count <= Self.largest else { return }
        queue.async(qos: .utility) { [self] in
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file(key), options: .atomic)
            prune()
        }
    }

    private func prune() {
        let wanted: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(wanted)) else { return }
        var left = files.compactMap { file in (try? file.resourceValues(forKeys: wanted)).map { (file: file, at: $0.contentModificationDate ?? .distantPast, size: $0.fileSize ?? 0) } }
            .sorted { $0.at < $1.at }
        var bytes = left.reduce(0) { $0 + $1.size }
        while left.count > Self.most || bytes > Self.mostBytes, let oldest = left.first {
            try? FileManager.default.removeItem(at: oldest.file)
            bytes -= oldest.size
            left.removeFirst()
        }
    }
}
