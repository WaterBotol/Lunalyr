import AppKit
import Combine
import Foundation

/// What the Mac's system Now Playing (Control Center's) reports: AirPlay
/// from an iPhone or iPad, which Control Center receives and reports, or any
/// other app that tells macOS what it plays. Read by the helper's
/// `lunalyr_nowplaying_watch` (Helpers/QueueReader/LunalyrNowPlaying.m).
struct SystemNowPlaying: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String?
    var duration: Double
    /// Seconds into the song at `timestamp` (Unix seconds); without a
    /// timestamp, at the moment the helper read it.
    var elapsed: Double?
    var timestamp: Double?
    var rate: Double
    var playing: Bool
    /// The reporting app's bundle ID, and its app's for a helper process
    /// (a browser's media process).
    var client: String?
    var parent: String?
    /// Its display name ("Music" for AirPlay from an iPhone's Music).
    var name: String?
    /// MediaRemote's id for the queue item. Not a song's identity: it is
    /// not kept as one (it may change while the same song plays).
    var identifier: String?
    /// Changes with the cover; nil when there is none.
    var artworkKey: String?

    /// Control Center reports what an iPhone, iPad or other Mac AirPlays here.
    static let airPlayReceiver = "com.apple.controlcenter"

    var isAirPlay: Bool { client == Self.airPlayReceiver || parent == Self.airPlayReceiver }

    /// The app the song comes from.
    var appBundleID: String? { parent ?? client }

    /// What Lunalyr calls the source: "AirPlay", else the app's name.
    var sourceName: String {
        if isAirPlay { return "AirPlay" }
        if let name, !name.isEmpty { return name }
        if let id = appBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return "Another app"
    }
}

/// One line from the helper.
enum SystemNowPlayingMessage: Equatable, Sendable {
    case ready
    case nowPlaying(SystemNowPlaying)
    case artwork(key: String, data: Data)
    /// Nothing reports a song.
    case nothing
    case error(String)

    static func parse(_ line: some StringProtocol) -> SystemNowPlayingMessage? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("{"), let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String else { return nil }
        func number(_ key: String) -> Double? {
            guard let value = (object[key] as? NSNumber)?.doubleValue, value.isFinite else { return nil }
            return value
        }
        func string(_ key: String) -> String? {
            guard let value = object[key] as? String, !value.isEmpty else { return nil }
            return String(value.prefix(500))
        }
        switch type {
        case "ready": return .ready
        case "none": return .nothing
        case "error": return .error(string("code").map { String($0.prefix(40)) } ?? "unknown")
        case "artwork":
            guard let key = string("key"), let encoded = object["data"] as? String,
                  let bytes = Data(base64Encoded: encoded), !bytes.isEmpty else { return nil }
            return .artwork(key: key, data: bytes)
        case "nowplaying":
            guard (object["v"] as? NSNumber)?.intValue == 1, let title = string("title") else { return nil }
            let duration = number("duration") ?? 0
            return .nowPlaying(SystemNowPlaying(
                title: title, artist: string("artist") ?? "", album: string("album"),
                duration: duration > 0 ? duration : 0, elapsed: number("elapsed"), timestamp: number("timestamp"),
                rate: number("rate") ?? 0, playing: (object["playing"] as? NSNumber)?.boolValue ?? false,
                client: string("client"), parent: string("parent"), name: string("name"), identifier: string("id"),
                artworkKey: string("art")))
        default: return nil
        }
    }
}

/// Which system Now Playing songs Lunalyr follows.
enum SystemNowPlayingFilter {
    /// Apps that report what they play but don't play songs.
    static let notMusic: Set<String> = [
        "com.apple.podcasts", "com.apple.TV", "com.apple.iBooksX", "com.apple.FaceTime", "com.apple.VoiceMemos"
    ]

    /// The song to follow from `reading`, or nil when it is not one:
    /// - an app Lunalyr already follows itself (it reads Music, Spotify and
    ///   the rest directly, with their own clock and transport);
    /// - Lunalyr itself (the music-video wallpaper plays YouTube);
    /// - podcasts, TV, books and the like;
    /// - anything without a title, an artist and a length (a live stream or
    ///   a video with no song details).
    /// With no player followed (Player: AirPlay, which Karaoke switches to)
    /// the Mac's own music players are left out too: Music, Spotify and the
    /// rest playing here are not what was chosen. AirPlay, and a karaoke
    /// video in a browser, still count.
    static func song(from reading: SystemNowPlaying, followed: [PlayerKind]) -> NowPlayingMonitor.Track? {
        let ids = [reading.client, reading.parent].compactMap { $0 }
        let ignored = followed.isEmpty ? PlayerKind.apps : followed
        let ignoredIDs = Set(ignored.map(\.bundleID))
        if !reading.isAirPlay, ids.contains(where: ignoredIDs.contains) { return nil }
        if ids.contains(where: isLunalyr) { return nil }
        if ids.contains(where: notMusic.contains) { return nil }
        var title = reading.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = reading.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if ids.contains(where: isBrowser) { (title, artist) = videoSong(title: title, channel: artist) }
        guard !title.isEmpty, !artist.isEmpty, reading.duration > 0 else { return nil }
        let album = reading.album?.trimmingCharacters(in: .whitespacesAndNewlines)
        return NowPlayingMonitor.Track(title: title, artist: artist, duration: reading.duration, genre: nil,
                                       album: album?.isEmpty == false ? album : nil)
    }

    /// Browsers (and WebKit's media process), whose Now Playing is a web
    /// page's: a video's title and its channel.
    static func isBrowser(_ bundleID: String) -> Bool {
        PlayerKind.browsers.contains { $0.bundleID == bundleID }
            || ["com.apple.WebKit.GPU", "com.apple.WebKit.WebContent", "org.mozilla.firefox", "com.vivaldi.Vivaldi",
                "com.operasoftware.Opera", "com.operasoftware.OperaGX"].contains(bundleID)
    }

    /// Words in brackets that describe the video, not the song.
    static let videoWords = ["karaoke", "instrumental", "inst.", "off vocal", "lyrics", "lyric", "official", "video",
                             "audio", "mv", "m/v", "sing along", "backing track", "hd", "4k", "visualizer", "visualiser"]

    /// Where the artist ends: a spaced hyphen, en dash or em dash.
    static let videoDashes = [" - ", " – ", " — "]

    /// A bare note about the video at the end of its title.
    static let videoTails = [" karaoke version", " karaoke", " instrumental version", " instrumental", " off vocal"]

    /// What a removed note can leave hanging at either end ("Song -",
    /// "Song /"): spaces and the marks that join a note to a title. Not
    /// tildes, which Japanese titles wrap around words ("～English ver.～").
    static let videoNoteJoins = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—/／|｜:："))

    /// The song a video names: "YOASOBI - Idol (Karaoke Version)" on a
    /// karaoke channel is YOASOBI's "Idol". In order:
    /// 1. anything after " | " is dropped;
    /// 2. bracketed notes about the video ("Karaoke Version", "Official
    ///    Video", "[MV]"), in ( ) [ ] 【 】 （ ） ［ ］, are dropped wherever
    ///    they are, the artist's side included;
    /// 3. the part before the first dash (whichever kind comes first) is the
    ///    artist when there is one, else the channel (without " - Topic" or
    ///    "VEVO"). Artists rarely have a spaced dash in their name, while
    ///    titles often do ("Song - Live"), so "A — B - C" is A's "B - C";
    /// 4. a bare "Karaoke Version", "Instrumental" or "Off Vocal" at the
    ///    end of the title is dropped, again and again.
    /// After a note is dropped, any dash, slash, bar or colon left
    /// at either end goes with it ("Song - Karaoke Version" is "Song").
    static func videoSong(title: String, channel: String) -> (title: String, artist: String) {
        var name = title
        if let bar = name.range(of: " | ") { name = String(name[..<bar.lowerBound]) }
        // Bracketed notes about the video, wherever they are.
        let pattern = #"\s*[\(\[【（［]([^\)\]】）］]*)[\)\]】）］]"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = name as NSString
            var kept = ""
            var last = 0
            for match in regex.matches(in: name, range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: match.range(at: 1)).lowercased()
                guard videoWords.contains(where: { word in
                    inner.range(of: "(^|[^a-z0-9])" + NSRegularExpression.escapedPattern(for: word) + "($|[^a-z0-9])",
                                options: .regularExpression) != nil
                }) else { continue }
                kept += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                last = match.range.location + match.range.length
            }
            if last > 0 {
                kept += ns.substring(from: last)
                name = kept.trimmingCharacters(in: videoNoteJoins)
            }
        }
        var artist = channel
        let dashes = videoDashes.compactMap { name.range(of: $0) }
        if let first = dashes.min(by: { $0.lowerBound < $1.lowerBound }) {
            let left = name[..<first.lowerBound].trimmingCharacters(in: .whitespaces)
            if !left.isEmpty {
                artist = left
                name = String(name[first.upperBound...])
            }
        }
        // A bare "Karaoke Version" or "Instrumental" at the end.
        while let tail = videoTails.first(where: { name.lowercased().hasSuffix($0) }) {
            name = String(name.dropLast(tail.count)).trimmingCharacters(in: videoNoteJoins)
        }
        for suffix in [" - Topic", "VEVO"] where artist.hasSuffix(suffix) && artist.count > suffix.count {
            artist = String(artist.dropLast(suffix.count))
        }
        return (name.trimmingCharacters(in: .whitespacesAndNewlines),
                artist.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func isLunalyr(_ bundleID: String) -> Bool {
        bundleID == "local.verso.custom" || bundleID.hasPrefix("local.verso.custom.")
            || bundleID == Bundle.main.bundleIdentifier
    }

    /// Where the song is at `now` (the monitor's uptime), as a sample: its
    /// elapsed time at the moment MediaRemote stamped it. `nowDate` is the
    /// wall clock at `now`. A reading without a timestamp counts as taken
    /// at `now`, an estimate.
    static func sample(of reading: SystemNowPlaying, now: TimeInterval, nowDate: Date)
        -> (position: TimeInterval, time: TimeInterval, estimate: Bool)? {
        guard let elapsed = reading.elapsed, elapsed.isFinite else { return nil }
        guard let stamp = reading.timestamp else { return (elapsed, now, true) }
        let age = nowDate.timeIntervalSince1970 - stamp
        // A stamp from the future, or from a day ago, is not to be trusted.
        guard age.isFinite, age > -5, age < 86_400 else { return (elapsed, now, true) }
        return (elapsed, now - age, false)
    }
}

/// Runs the helper's watch mode while the system Now Playing is followed
/// (`PlayerOptions.followsSystemNowPlaying`, under Automatic), and hands
/// each change to `onChange`. Like `MusicQueueReader`, every failure is
/// retried later with a growing pause. Nothing here plays or skips; it
/// pauses only when asked (`pause()`, Karaoke at the end of a song).
@MainActor
final class SystemNowPlayingReader {
    static let shared = SystemNowPlayingReader()

    /// The reading (nil: nothing reports a song) and its cover, if any.
    var onChange: ((SystemNowPlaying?, Data?) -> Void)?

    private var active = false
    private var process: Process?
    private var input: FileHandle?
    private var generation = 0
    private var failures = 0
    private var restart: Task<Void, Never>?
    private var reading: SystemNowPlaying?
    private var artwork: (key: String, data: Data)?

    func setActive(_ active: Bool) {
        guard !AppRuntime.isUnitTesting, active != self.active else { return }
        self.active = active
        if active {
            failures = 0
            launch()
        } else {
            restart?.cancel()
            restart = nil
            stopProcess()
            if reading != nil {
                reading = nil
                onChange?(nil, nil)
            }
        }
    }

    /// Asks the helper to read again (Lunalyr woke, or its displays did).
    func refresh() {
        if let input { try? input.write(contentsOf: Data("refresh\n".utf8)) }
    }

    /// Pauses what the system Now Playing plays (AirPlay from an iPhone
    /// pauses on the iPhone), through the helper's MediaRemote.
    func pause() {
        if let input { try? input.write(contentsOf: Data("pause\n".utf8)) }
    }

    private func launch() {
        restart = nil
        guard active, process == nil, let helper = MusicQueueReader.helperURL,
              FileManager.default.fileExists(atPath: helper.path) else { return }
        generation += 1
        let ticket = generation
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", MusicQueueReader.loader, helper.path, "lunalyr_nowplaying_watch"]
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
        let output = Pipe(), input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        let lines = LockedLines()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            let messages = lines.append(data).compactMap(SystemNowPlayingMessage.parse)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.receive(messages, ticket: ticket) }
            }
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                MainActor.assumeIsolated { self?.ended(ticket: ticket, status: status) }
            }
        }
        self.process = process
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        self.input = input.fileHandleForWriting
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                try process.run()
            } catch {
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.ended(ticket: ticket, status: -1) }
                }
            }
        }
    }

    private func receive(_ messages: [SystemNowPlayingMessage], ticket: Int) {
        guard ticket == generation else { return }
        var changed = false
        for message in messages {
            switch message {
            case .ready:
                failures = 0
            case .artwork(let key, let data):
                artwork = (key, data)
            case .nowPlaying(let next):
                failures = 0
                if next != reading { reading = next; changed = true }
            case .nothing:
                if reading != nil { reading = nil; changed = true }
            case .error:
                break
            }
        }
        guard changed else { return }
        let cover = reading?.artworkKey.flatMap { key in artwork?.key == key ? artwork?.data : nil }
        onChange?(reading, cover)
    }

    private func ended(ticket: Int, status: Int32) {
        guard ticket == generation else { return }
        process = nil
        try? input?.close()
        input = nil
        guard active else { return }
        failures += 1
        if reading != nil {
            reading = nil
            onChange?(nil, nil)
        }
        let pause = MusicQueueReader.pause(after: failures)
        LookAheadLog.failure("now-playing helper ended (status \(status)); trying again in \(Int(pause)) s")
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause))
            guard let self, !Task.isCancelled else { return }
            self.launch()
        }
    }

    private func stopProcess() {
        generation += 1
        try? input?.close()
        input = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
    }
}

/// `LineBuffer` for an output handler, which runs on a background queue.
private final class LockedLines: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = LineBuffer()

    func append(_ data: Data) -> [String] { lock.withLock { buffer.append(data) } }
}
