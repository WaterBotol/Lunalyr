import AppKit
import AVFoundation
import SwiftUI

// MARK: - My videos
//
// Karaoke mode's "My videos" background: the owner's own folder of clips,
// played one after another in a shuffled order, round and round, always
// muted (the song comes from the music app). Nothing is shipped or fetched:
// the owner supplies the files (research round2/research-fullscreen-
// footage.md, B4).

/// The folder side: which files play and in what order. Pure, so tests
/// exercise it without a player.
enum KaraokeVideoFolder {
    /// The file types AVFoundation plays everywhere, lowercased.
    static let extensions: Set<String> = ["mp4", "mov", "m4v"]

    /// The videos directly in `folder` (not in folders inside it), hidden
    /// files skipped, sorted by name as Finder sorts them. Empty when the
    /// folder is missing or unreadable.
    static func videos(in folder: URL, fileManager: FileManager = .default) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let items = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                               options: [.skipsHiddenFiles]) else { return [] }
        return items.filter { url in
            guard !url.lastPathComponent.hasPrefix("."),
                  extensions.contains(url.pathExtension.lowercased()) else { return false }
            let values = try? url.resourceValues(forKeys: Set(keys))
            return values?.isRegularFile == true && values?.isHidden != true
        }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Whether `folder` has anything to play. When it has not, the
    /// background shows nothing (clear) and the panel can say so.
    static func isUsable(_ folder: URL?, fileManager: FileManager = .default) -> Bool {
        guard let folder else { return false }
        return !videos(in: folder, fileManager: fileManager).isEmpty
    }

    /// One pass through `videos` in a shuffled order. With more than one,
    /// the pass never starts with `last` (the video just played), so the
    /// seam between passes never repeats a clip.
    static func order<G: RandomNumberGenerator>(_ videos: [URL], after last: URL?,
                                                using generator: inout G) -> [URL] {
        var pass = videos.shuffled(using: &generator)
        if pass.count > 1, let last, pass.first == last {
            pass.swapAt(0, Int.random(in: 1..<pass.count, using: &generator))
        }
        return pass
    }

    static func order(_ videos: [URL], after last: URL?) -> [URL] {
        var generator = SystemRandomNumberGenerator()
        return order(videos, after: last, using: &generator)
    }

    /// Asks the owner for a folder (folders only). Never called by tests.
    @MainActor
    static func pick(startingAt folder: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose"
        panel.message = "Choose a folder of videos to play, muted, behind the lyrics."
        if let folder { panel.directoryURL = folder }
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// The owner's videos filling the frame (aspect fill, cropped), muted,
/// shuffled and looping. Shows nothing while the folder has no videos.
struct KaraokeVideoLoop: NSViewRepresentable {
    let folder: URL?
    var paused = false

    func makeNSView(context: Context) -> KaraokeVideoLoopView {
        let view = KaraokeVideoLoopView()
        view.update(folder: folder, paused: paused)
        return view
    }

    func updateNSView(_ view: KaraokeVideoLoopView, context: Context) {
        view.update(folder: folder, paused: paused)
    }

    static func dismantleNSView(_ view: KaraokeVideoLoopView, coordinator: ()) {
        view.stop()
    }
}

@MainActor
final class KaraokeVideoLoopView: NSView {
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    private var folder: URL?
    private var paused = false
    private var queue: [URL] = []
    private var current: URL?
    /// Videos in a row that could not play; a whole pass of them stops the
    /// loop rather than spinning through broken files.
    private var failures = 0
    private var passLength = 0
    private var observers: [NSObjectProtocol] = []
    private var status: NSKeyValueObservation?

    init() {
        super.init(frame: .zero)
        // Muted before any item exists, and again before every play.
        player.isMuted = true
        player.volume = 0
        player.actionAtItemEnd = .pause
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = .clear
        playerLayer.isHidden = true
        let host = CALayer()
        host.masksToBounds = true
        host.backgroundColor = .clear
        layer = host
        wantsLayer = true
        host.addSublayer(playerLayer)
        observers.append(NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in self?.itemEnded(item, failed: false) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in self?.itemEnded(item, failed: true) }
        })
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    /// A new folder starts again (and is the only thing that restarts a
    /// loop that stopped for want of playable videos).
    func update(folder: URL?, paused: Bool) {
        let pauseChanged = paused != self.paused
        self.paused = paused
        let standardized = folder?.standardizedFileURL
        if standardized != self.folder {
            self.folder = standardized
            queue = []
            current = nil
            failures = 0
            advance()
        } else if pauseChanged {
            applyPause()
        }
    }

    func stop() {
        player.pause()
        status = nil
        player.replaceCurrentItem(with: nil)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func applyPause() {
        guard player.currentItem != nil else { return }
        if paused {
            player.pause()
        } else {
            player.isMuted = true
            player.volume = 0
            player.play()
        }
    }

    /// The next video, reading the folder again at the end of each pass so
    /// clips added or removed are noticed.
    private func advance() {
        if queue.isEmpty {
            let videos = folder.map { KaraokeVideoFolder.videos(in: $0) } ?? []
            queue = KaraokeVideoFolder.order(videos, after: current)
            passLength = queue.count
        }
        guard !queue.isEmpty, failures < max(1, passLength) else { return clear() }
        let next = queue.removeFirst()
        if next == current, let item = player.currentItem {
            // The only video: round again.
            item.seek(to: .zero, completionHandler: nil)
            applyPause()
            return
        }
        current = next
        let item = AVPlayerItem(asset: AVURLAsset(url: next))
        status = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else {
                if item.status == .readyToPlay { Task { @MainActor [weak self] in self?.failures = 0 } }
                return
            }
            Task { @MainActor [weak self] in self?.itemEnded(item, failed: true) }
        }
        player.isMuted = true
        player.volume = 0
        player.replaceCurrentItem(with: item)
        playerLayer.isHidden = false
        applyPause()
    }

    private func itemEnded(_ item: AVPlayerItem?, failed: Bool) {
        guard let item, item === player.currentItem else { return }
        if failed { failures += 1 }
        advance()
    }

    private func clear() {
        player.pause()
        status = nil
        player.replaceCurrentItem(with: nil)
        playerLayer.isHidden = true
        current = nil
    }
}
