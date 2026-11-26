import Foundation

/// Puts a song picked in the desktop player at the head of Music's Up Next,
/// as Music's own Play Next does, so Lunalyr can skip to it and the rest of
/// Up Next stays queued. It goes through the queue helper
/// (`lunalyr_queue_insert` in LunalyrQueue.m, run by `/usr/bin/perl` like
/// the queue reader), because Music's AppleScript has no Up Next.
///
/// MediaRemote's insert is private API. Anything short of "the song is now
/// next" is reported as such, and the caller plays the song the old way.
enum MusicPlayNext {
    /// A song as MediaRemote's insert names it.
    enum Song: Equatable, Sendable {
        /// A library song: its persistent ID, in decimal.
        case library(String)
        /// An Apple Music catalogue song: its store ID.
        case catalogue(String)

        var kind: String {
            switch self {
            case .library: return "library"
            case .catalogue: return "catalogue"
            }
        }

        var id: String {
            switch self {
            case .library(let id), .catalogue(let id): return id
            }
        }
    }

    /// How the insert went.
    enum Outcome: Equatable, Sendable {
        /// The song is now the one after the playing song.
        case next
        /// MediaRemote answered with this status, and the song is not next
        /// (status 0: it was added, but somewhere else).
        case notNext(status: Int)
        /// The helper could not do it (missing, timed out, or this reason).
        case failed(String)

        var logText: String {
            switch self {
            case .next: return "next"
            case .notNext(let status): return "status \(status), not next"
            case .failed(let why): return why
            }
        }
    }

    /// The song for a search result: a library song by its persistent ID, a
    /// catalogue song by the store ID in its address. Albums and anything
    /// else have none (they play the old way).
    static func song(for result: PlayerSearchResult) -> Song? {
        guard result.kind == .song else { return nil }
        switch result.target {
        case .libraryTrack(let id): return librarySong(persistentID: id)
        case .address(let url): return storeID(in: url).map(Song.catalogue)
        case .spotifySearch: return nil
        }
    }

    /// Music's AppleScript gives a persistent ID as 16 hex digits; MediaRemote
    /// takes the same number in decimal.
    static func librarySong(persistentID hex: String) -> Song? {
        let trimmed = hex.trimmingCharacters(in: .whitespaces)
        guard (1...16).contains(trimmed.count), let value = UInt64(trimmed, radix: 16), value > 0 else { return nil }
        return .library(String(value))
    }

    /// A catalogue song's store ID: the `i` of an album address
    /// (`…/album/name/123?i=456`), or the number ending a song address
    /// (`…/song/name/456`).
    static func storeID(in url: URL) -> String? {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let item = components?.queryItems?.first(where: { $0.name == "i" })?.value, isStoreID(item) {
            return item
        }
        let parts = url.path.split(separator: "/").map(String.init)
        if parts.contains("song"), let last = parts.last, isStoreID(last) { return last }
        return nil
    }

    private static func isStoreID(_ text: String) -> Bool {
        (1...20).contains(text.count) && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The helper's one line of answer.
    static func parse(_ line: String) -> Outcome {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return .failed("unreadable answer") }
        if type == "error" { return .failed("helper: \(object["code"] as? String ?? "error")") }
        guard type == "inserted", let status = (object["status"] as? NSNumber)?.intValue else {
            return .failed("unreadable answer")
        }
        if status == 0, (object["next"] as? Bool) == true { return .next }
        return .notNext(status: status)
    }

    /// What runs the helper: perl with the library in the app, or, in tests,
    /// a stand-in. Nil arguments: there is nothing to run.
    struct Command: Sendable {
        var executable: URL
        var arguments: @Sendable () -> [String]?

        static let perl = Command(executable: URL(fileURLWithPath: "/usr/bin/perl")) {
            guard let helper = MusicQueueReader.helperURL, FileManager.default.fileExists(atPath: helper.path) else {
                return nil
            }
            return ["-e", MusicQueueReader.loader, helper.path, "lunalyr_queue_insert"]
        }
    }

    /// The helper waits up to ~6 s for MediaRemote and ~3 s for the song to
    /// show up; a run longer than this is stopped.
    static let timeout: TimeInterval = 12

    /// Inserts the song; never throws and never runs on the main thread.
    static func insert(_ song: Song, command: Command = .perl, timeout: TimeInterval = timeout) async -> Outcome {
        guard FileManager.default.isExecutableFile(atPath: command.executable.path),
              let arguments = command.arguments() else { return .failed("helper missing") }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: run(command.executable, arguments, song: song, timeout: timeout))
            }
        }
    }

    /// The helper's output, handed from the reading queue (read only after
    /// the semaphore says it is written).
    private final class OutputBox: @unchecked Sendable {
        var data = Data()
    }

    private static func run(_ executable: URL, _ arguments: [String], song: Song, timeout: TimeInterval) -> Outcome {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        // Nothing from Lunalyr's environment (PERL5LIB and the like) reaches perl.
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8",
                               "LUNALYR_INSERT_KIND": song.kind, "LUNALYR_INSERT_ID": song.id]
        let output = Pipe()
        process.standardOutput = output
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return .failed("helper did not start") }
        // Read while it runs, so a full pipe can't stall it.
        let box = OutputBox()
        let read = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            box.data = output.fileHandleForReading.readDataToEndOfFile()
            read.signal()
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = read.wait(timeout: .now() + 1)
            return .failed("timed out")
        }
        _ = read.wait(timeout: .now() + 1)
        let lines = String(decoding: box.data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let last = lines.last else { return .failed("no answer (exit \(process.terminationStatus))") }
        return parse(String(last))
    }
}
