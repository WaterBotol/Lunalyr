import AppKit
import Combine
import SwiftUI
import WebKit

// MARK: - The dramas on screen

/// The dramas behind the karaoke lyrics: the reel's part in YouTube's
/// embedded player (the music video's page: muted, no controls, a private
/// web view), cropped by `KaraokeDramaCrop` and dimmed as the music video
/// is. Under Reduce Motion, the video's still and no player. Never a player
/// inside the unit-test host.
@MainActor
struct KaraokeDramaBackground: View {
    let hold: MusicVideoHold
    var dim: Double = 0
    /// Reduce Motion: the video's still instead of the moving video.
    var still = false
    /// See `MusicVideoBackground`.
    var revealsAtOnce = false
    var onFirstFrame: (() -> Void)?
    /// Renders: a picture drawn where the player goes, in place of any player.
    var placeholder: NSImage?
    var reel: KaraokeDramaReel = .shared
    @State private var videoID: String?

    var body: some View {
        GeometryReader { proxy in
            let rect = KaraokeDramaCrop.playerRect(in: proxy.size)
            Color.black
                .overlay(alignment: .topLeading) {
                    if let placeholder {
                        Image(nsImage: placeholder).resizable()
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                    } else if !AppRuntime.isUnitTesting {
                        if still {
                            if let videoID {
                                YouTubeThumbnail(videoID: videoID, large: true, onLoaded: onFirstFrame)
                                    .frame(width: rect.width, height: rect.height)
                                    .offset(x: rect.minX, y: rect.minY)
                            }
                        } else {
                            KaraokeDramaPlayerView(hold: hold, reel: reel, revealsAtOnce: revealsAtOnce,
                                                   onFirstFrame: onFirstFrame)
                                .frame(width: proxy.size.width, height: proxy.size.height)
                        }
                    }
                }
                .overlay { Color.black.opacity(min(Settings.musicVideoDimRange.upperBound, max(0, dim))) }
                .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            // Nothing will report a picture: no player in the test host.
            if placeholder != nil || AppRuntime.isUnitTesting { onFirstFrame?() }
        }
        .onReceive(reel.cuts.map { $0?.videoID }.removeDuplicates()) { videoID = $0 }
    }
}

struct KaraokeDramaPlayerView: NSViewRepresentable {
    let hold: MusicVideoHold
    let reel: KaraokeDramaReel
    var revealsAtOnce = false
    var onFirstFrame: (() -> Void)?

    func makeCoordinator() -> KaraokeDramaCoordinator { KaraokeDramaCoordinator(reel: reel) }

    func makeNSView(context: Context) -> KaraokeDramaHostView {
        let coordinator = context.coordinator
        let host = KaraokeDramaHostView(frame: .zero)
        coordinator.host = host
        coordinator.revealsAtOnce = revealsAtOnce
        coordinator.onFirstFrame = onFirstFrame
        coordinator.director.setHold(hold)
        coordinator.start()
        return host
    }

    func updateNSView(_ host: KaraokeDramaHostView, context: Context) {
        let coordinator = context.coordinator
        coordinator.revealsAtOnce = revealsAtOnce
        coordinator.onFirstFrame = onFirstFrame
        coordinator.director.setHold(hold)
    }

    static func dismantleNSView(_ host: KaraokeDramaHostView, coordinator: KaraokeDramaCoordinator) {
        coordinator.tearDown()
    }
}

/// Holds the player's web view at `KaraokeDramaCrop.playerRect` (clipped to
/// the screen), the picture held over a cut, and the frozen frame of a
/// pause, all in the same frame. Takes no clicks.
@MainActor
final class KaraokeDramaHostView: NSView {
    let frozenFrame = MusicVideoFrozenFrameView(frame: .zero)
    private let cutLayer = CALayer()
    private let cutView = NSView(frame: .zero)
    private weak var webView: WKWebView?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        cutLayer.contentsGravity = .resize
        cutLayer.opacity = 0
        cutView.layer = cutLayer
        cutView.wantsLayer = true
        addSubview(cutView)
        addSubview(frozenFrame)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Under the cut's picture and the frozen frame.
    func install(_ webView: WKWebView) {
        webView.autoresizingMask = []
        addSubview(webView, positioned: .below, relativeTo: cutView)
        self.webView = webView
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        let rect = KaraokeDramaCrop.playerRect(in: bounds.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        webView?.frame = rect
        cutView.frame = rect
        cutLayer.frame = cutView.bounds
        frozenFrame.frame = rect
        CATransaction.commit()
    }

    /// The last part's picture, held over the player at once.
    func showCut(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cutLayer.contents = image
        cutLayer.opacity = 1
        CATransaction.commit()
    }

    /// Gone at once: the cut.
    func hideCut() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cutLayer.opacity = 0
        cutLayer.contents = nil
        CATransaction.commit()
    }
}

// MARK: - Steering

/// A drama player the director steers: YouTube's, or a fake in tests.
@MainActor
protocol KaraokeDramaSurface: AnyObject {
    /// Shows `cut`: a seek, in the video loaded already; else that video,
    /// cued at the part's start. The picture on screen holds until the new
    /// part plays, then gives way at once (a hard cut).
    func show(_ cut: KaraokeDramaReel.Cut, sameVideo: Bool)
    /// The video's position and state, and its length once known.
    func sample(_ done: @escaping @MainActor (MusicVideoDrift.Sample?, Double?) -> Void)
    func playVideo()
    /// A pause that keeps the frame takes it first (`MusicVideoFrozenFrame`).
    func pauseVideo()
    /// Told on every check, before the sample.
    func noteHold(_ hold: MusicVideoHold)
}

/// Twice a second: shows the reel's new part, plays the video while the
/// music plays on a live wallpaper and holds it still otherwise, and tells
/// the reel how long the part has played (so it cuts every 20–30 s of play,
/// never while frozen). No song clock: the video goes its own way.
@MainActor
final class KaraokeDramaDirector {
    static let interval: TimeInterval = 0.5
    weak var surface: KaraokeDramaSurface?
    let reel: KaraokeDramaReel
    private(set) var hold: MusicVideoHold = .live
    /// The part last handed to the surface.
    private(set) var shown: KaraokeDramaReel.Cut?
    /// Where the video was at the last sample.
    private(set) var position: TimeInterval?
    private var lastPlayedAt: TimeInterval?
    private var inFlight = false
    private let uptime: () -> TimeInterval

    init(reel: KaraokeDramaReel, uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.reel = reel
        self.uptime = uptime
    }

    func setHold(_ hold: MusicVideoHold) {
        guard hold != self.hold else { return }
        self.hold = hold
        lastPlayedAt = nil
        tick()
    }

    /// One check. Public for tests.
    func tick() {
        guard let surface else { return }
        surface.noteHold(hold)
        // The first part shows at once; later ones only while live, so a
        // frozen frame is never swapped for another part.
        if let cut = reel.cut, cut != shown, shown == nil || hold == .live {
            surface.show(cut, sameVideo: shown?.videoID == cut.videoID)
            shown = cut
            position = cut.start
            lastPlayedAt = nil
        }
        guard !inFlight else { return }
        inFlight = true
        surface.sample { [weak self] sample, duration in
            guard let self else { return }
            self.inFlight = false
            guard let sample, let shown = self.shown else {
                self.lastPlayedAt = nil
                return
            }
            if let duration { self.reel.noteLength(duration, of: shown.videoID) }
            self.position = sample.videoTime
            guard self.hold == .live else {
                self.lastPlayedAt = nil
                if sample.videoPlaying || sample.buffering { surface.pauseVideo() }
                return
            }
            guard sample.videoPlaying, !sample.buffering else {
                self.lastPlayedAt = nil
                // Nothing to play once the reel has dropped the part (a failure).
                if !sample.videoPlaying, !sample.buffering, self.reel.cut != nil { surface.playVideo() }
                return
            }
            self.reel.notePlaying(shown.videoID)
            let now = self.uptime()
            if let last = self.lastPlayedAt { self.reel.notePlayed(now - last, at: sample.videoTime) }
            self.lastPlayedAt = now
        }
    }
}

// MARK: - YouTube

/// The dramas' YouTube player: the music video's page and its rules
/// (`YouTubeEmbed`, `YouTubeEmbedSession`), its frozen frame for pauses
/// (`MusicVideoFrozenFrame`), and a held picture for each cut. No captions,
/// no song clock, and its failures go to the reel, never to
/// `MusicVideoController`. Its page is never parked for a music video.
@MainActor
final class KaraokeDramaCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler,
                                     KaraokeDramaSurface, MusicVideoFreezeHost {
    let session = YouTubeEmbedSession()
    let freeze = MusicVideoFrozenFrame()
    let director: KaraokeDramaDirector
    weak var host: KaraokeDramaHostView?
    var revealsAtOnce = false
    var onFirstFrame: (() -> Void)?
    private weak var view: WKWebView?
    private var navigation: WKNavigation?
    private var timer: Timer?
    /// The page's player is up and well: another video switches inside it.
    private var pageReady = false
    private var playerVisible = false
    private var pendingHide: DispatchWorkItem?
    /// The part asked for, and where its video was last seen.
    private var cut: KaraokeDramaReel.Cut?
    private var lastTime: TimeInterval?
    /// A cut's held picture is up until the new part plays.
    private var cutting = false
    private var cutRelease: DispatchWorkItem?
    private var reportedFirstFrame = false

    init(reel: KaraokeDramaReel = .shared) {
        director = KaraokeDramaDirector(reel: reel)
        super.init()
        director.surface = self
        session.onEffect = { [weak self] in self?.perform($0) }
        freeze.host = self
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: KaraokeDramaDirector.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.director.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        director.tick()
    }

    func tearDown() {
        timer?.invalidate()
        timer = nil
        session.stop()
        freeze.reset()
        cutRelease?.cancel()
        cutRelease = nil
        cutting = false
        host?.hideCut()
        run("window.lunalyrPause && window.lunalyrPause()")
        closeWebView()
    }

    // MARK: KaraokeDramaSurface

    func show(_ cut: KaraokeDramaReel.Cut, sameVideo: Bool) {
        self.cut = cut
        lastTime = cut.start
        holdPicture { [weak self] in
            guard let self, self.cut == cut else { return }
            if sameVideo, self.pageReady, self.session.ready, self.view != nil {
                self.run(String(format: "window.lunalyrSeek(%.2f)", cut.start))
            } else {
                if self.view == nil { self.openWebView() }
                self.perform(self.session.attach(cut.videoID))
            }
        }
    }

    func sample(_ done: @escaping @MainActor (MusicVideoDrift.Sample?, Double?) -> Void) {
        guard session.ready, let view else { done(nil, nil); return }
        view.callAsyncJavaScript("return window.lunalyrSample()", arguments: [:], in: nil, in: .page) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, case .success(let value) = result,
                      let (sample, duration) = YouTubeEmbed.sample(from: value) else {
                    done(nil, nil)
                    return
                }
                // Also from each sample, in case a state message was missed.
                let showing = YouTubeEmbed.showsVideo(sample: sample)
                self.setVisible(showing, buffering: sample.buffering)
                let shouldPlay = self.director.hold == .live && self.director.reel.cut != nil
                let stuck = self.session.notePlayback(shouldPlay: shouldPlay, playing: showing,
                                                      now: ProcessInfo.processInfo.systemUptime)
                if stuck != .none {
                    self.perform(stuck)
                    done(nil, nil)
                    return
                }
                self.lastTime = sample.videoTime
                done(sample, duration)
            }
        }
    }

    func playVideo() { run("window.lunalyrPlay && window.lunalyrPlay()") }
    func pauseVideo() { freeze.pause() }
    func noteHold(_ hold: MusicVideoHold) { freeze.noteHold(hold) }

    // MARK: The page

    private func openWebView() {
        guard let host else { return }
        let configuration = YouTubeEmbed.configuration()
        configuration.userContentController.add(WeakScriptHandler(self), name: YouTubeEmbed.messageName)
        let view = BackgroundYouTubeView(frame: .zero, configuration: configuration)
        view.alphaValue = 0
        playerVisible = false
        view.underPageBackgroundColor = .black
        view.allowsMagnification = false
        view.navigationDelegate = self
        host.install(view)
        self.view = view
        pageReady = false
    }

    private func closeWebView() {
        cancelPendingHide()
        playerVisible = false
        pageReady = false
        guard let view else { return }
        view.configuration.userContentController.removeScriptMessageHandler(forName: YouTubeEmbed.messageName)
        view.navigationDelegate = nil
        view.stopLoading()
        view.removeFromSuperview()
        self.view = nil
        navigation = nil
    }

    private func loadPage(videoID: String, start: Double, page: Int) {
        guard let view else { return }
        pageReady = false
        let html = YouTubeEmbed.html(videoID: videoID, start: start, page: page, overscan: 1, box: nil, captions: nil)
        navigation = view.loadHTMLString(html, baseURL: YouTubeEmbed.baseURL)
    }

    private func perform(_ effect: YouTubeEmbedSession.Effect, buffering: Bool = false) {
        switch effect {
        case .none:
            break
        case .ready:
            pageReady = true
            director.tick()
        case .load(let videoID, let page):
            guard let view else { return }
            let start = cut?.videoID == videoID ? (lastTime ?? cut?.start ?? 0) : 0
            if YouTubePlayerReuse.load(hasView: true, pageReady: pageReady) == .switchVideo {
                setVisible(false)
                let script = YouTubeEmbed.switchScript(videoID: videoID, start: start, page: page, captions: nil)
                view.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { [weak self] result in
                    MainActor.assumeIsolated {
                        guard let self, self.session.videoID == videoID, self.session.page == page else { return }
                        if case .success(let value) = result, (value as? Bool) == true { return }
                        // The player was not up after all: a new page.
                        self.loadPage(videoID: videoID, start: start, page: page)
                    }
                }
            } else {
                loadPage(videoID: videoID, start: start, page: page)
            }
        case .visible(let visible):
            setVisible(visible, buffering: buffering)
        case .fail(let videoID, let failure):
            pageReady = false
            setVisible(false)
            freeze.reset()
            run("window.lunalyrPause && window.lunalyrPause()")
            director.reel.reportFailure(videoID, failure == .refused ? .refused : .transient)
        }
    }

    // MARK: Showing and hiding

    /// The player shows only while it plays (YouTube draws its title and a
    /// pause button over it otherwise); a stall hides it after a short
    /// grace. A part that starts after a cut shows at once, and the held
    /// picture goes once the page's own fade-in is over: a hard cut.
    private func setVisible(_ visible: Bool, buffering: Bool = false) {
        if visible {
            cancelPendingHide()
            guard !playerVisible else { return }
            freeze.notePlayer(showing: true)
            let first = !reportedFirstFrame
            fade(visible: true, atOnce: cutting || (first && revealsAtOnce))
            if cutting { releaseCut() }
            if first {
                reportedFirstFrame = true
                onFirstFrame?()
            }
            return
        }
        let delay = YouTubeEmbed.hideDelay(buffering: buffering, hold: director.hold, hasFrame: freeze.image != nil)
        if delay > 0, playerVisible {
            guard pendingHide == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pendingHide = nil
                    self.freeze.notePlayer(showing: false)
                    self.fade(visible: false)
                }
            }
            pendingHide = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return
        }
        cancelPendingHide()
        freeze.notePlayer(showing: false)
        fade(visible: false)
    }

    private func cancelPendingHide() {
        pendingHide?.cancel()
        pendingHide = nil
    }

    private func fade(visible: Bool, atOnce: Bool = false) {
        playerVisible = visible
        guard let view else { return }
        let alpha: CGFloat = visible ? 1 : 0
        guard view.alphaValue != alpha else { return }
        guard !atOnce else {
            view.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = visible ? WallpaperMotion.mediaReveal : WallpaperMotion.mediaHide
            context.timingFunction = visible ? LunalyrDesign.Motion.CA.easeOut : LunalyrDesign.Motion.CA.easeIn
            view.animator().alphaValue = alpha
        }
    }

    /// Before a cut: the picture on screen is taken and held over the
    /// player, which hides at once; then the cut is sent. Nothing on screen
    /// (the first part, a paused or hidden player): sent at once.
    private func holdPicture(_ then: @escaping @MainActor () -> Void) {
        guard playerVisible, view != nil else { then(); return }
        cutRelease?.cancel()
        cutRelease = nil
        captureFrame { [weak self] image in
            guard let self else { return }
            if let image {
                self.host?.showCut(image)
                self.cutting = true
            }
            self.cancelPendingHide()
            self.freeze.notePlayer(showing: false)
            self.fade(visible: false, atOnce: true)
            then()
        }
    }

    /// The held picture goes once the new part has shown for the page's
    /// fade-in, unless the player hid again meanwhile.
    private func releaseCut() {
        cutRelease?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cutRelease = nil
                guard self.playerVisible else { return }
                self.cutting = false
                self.host?.hideCut()
            }
        }
        cutRelease = work
        DispatchQueue.main.asyncAfter(deadline: .now() + MusicVideoFrozenFrameView.handOverDelay, execute: work)
    }

    private func run(_ script: String) {
        view?.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: MusicVideoFreezeHost

    func captureFrame(_ done: @escaping @MainActor (CGImage?) -> Void) {
        guard let view, view.bounds.width > 0, view.bounds.height > 0 else { done(nil); return }
        view.takeSnapshot(with: WKSnapshotConfiguration()) { image, _ in
            MainActor.assumeIsolated {
                let picture = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                done(picture.flatMap { MusicVideoFrozenFrame.looksBlank($0) ? nil : $0 })
            }
        }
    }

    func showFrozenFrame(_ image: CGImage) { host?.frozenFrame.show(image) }
    func hideFrozenFrame(handOver: Bool) { host?.frozenFrame.hide(handOver: handOver) }
    func sendPause() { run("window.lunalyrPause && window.lunalyrPause()") }

    /// A long pause: the page is closed; the part and where it was are kept.
    func releasePlayer() {
        session.stop()
        run("window.lunalyrPause && window.lunalyrPause()")
        closeWebView()
    }

    /// Playing again after a long pause: a new page where the video was.
    func recreatePlayer() {
        guard let cut else { return }
        if view == nil { openWebView() }
        perform(session.attach(cut.videoID))
    }

    // MARK: Messages and navigation

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let parsed = YouTubeEmbedSession.Message(body: message.body) else { return }
        let origin = message.frameInfo.securityOrigin
        let trusted = message.webView === view
            && YouTubeEmbed.trusts(mainFrame: message.frameInfo.isMainFrame, scheme: origin.protocol, host: origin.host)
        var buffering = false
        if case .state(3) = parsed.kind { buffering = true }
        perform(session.receive(parsed, trusted: trusted), buffering: buffering)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let main = action.targetFrame?.isMainFrame ?? true
        decisionHandler(YouTubeEmbed.allows(mainFrame: main, url: action.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard navigation === self.navigation else { return }
        perform(session.navigationFailed(error))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard navigation === self.navigation else { return }
        perform(session.navigationFailed(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageReady = false
        perform(session.contentProcessTerminated())
    }
}
