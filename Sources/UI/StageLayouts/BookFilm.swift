import AVFoundation
import os
import simd
import VideoToolbox

// MARK: - The film of a book closing
//
// Book's own player is a real book on a real desk: bound, laid among a few
// things, lit and filmed in Blender (Tools/book-player), once for each desk
// (`BookAtmosphere`). Its cloth is filmed in a middling grey. Each frame of a
// film has the picture above and, below it at half the size, where it is
// bookcloth: `BookTable` puts the album's cloth there, and the album's cover on
// the front.
//
// Every desk has two reels, the book closing and the same backwards, as a
// film is quick to read only forwards.

/// Where everything is in a frame of the film, in points of the stage from
/// its middle.
struct BookShot: Decodable, Equatable {
    /// The front cover's corners: the spine's at the head, round to the
    /// spine's at the foot.
    var cover: [[Double]]
    /// Four places on the desk, twenty units by sixteen about its middle (for tests).
    var desk: [[Double]]
    /// How far the front board is from shut (radians).
    var angle: Double
    /// How far away the eye is, against the first frame (1 there).
    var near: Double

    /// How far shut the page on the stage has given way to the film.
    static let page = 0.115
    static func readsPage(_ shut: Double) -> Bool { shut < page }

    static let all: [BookShot] = {
        guard let url = Bundle.main.url(forResource: "BookFilm", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([BookShot].self, from: data)) ?? []
    }()
    static var last: Int { max(0, all.count - 1) }
    static func number(_ shut: Double) -> Int { Int((min(1, max(0, shut)) * Double(last)).rounded()) }

    /// From a point of the stage to where it is on a flat thing with these
    /// corners: 0...1 along it and down it.
    static func flat(_ corners: [[Double]]) -> simd_float3x3 {
        let p = corners.map { SIMD2($0[0], $0[1]) }
        guard p.count == 4 else { return matrix_identity_float3x3 }
        // The square's corners to the quad's (Heckbert), turned round.
        let s = p[0] - p[1] + p[2] - p[3], a = p[1] - p[2], b = p[3] - p[2], d = a.x * b.y - b.x * a.y
        let g = abs(d) < 1e-9 ? 0 : (s.x * b.y - b.x * s.y) / d, h = abs(d) < 1e-9 ? 0 : (a.x * s.y - s.x * a.y) / d
        let m = simd_double3x3(columns: (SIMD3(p[1].x - p[0].x + g * p[1].x, p[1].y - p[0].y + g * p[1].y, g),
                                         SIMD3(p[3].x - p[0].x + h * p[3].x, p[3].y - p[0].y + h * p[3].y, h),
                                         SIMD3(p[0].x, p[0].y, 1)))
        guard abs(m.determinant) > 1e-6 else { return simd_float3x3(0) }
        let i = m.inverse
        return simd_float3x3(columns: (SIMD3<Float>(i.columns.0), SIMD3<Float>(i.columns.1), SIMD3<Float>(i.columns.2)))
    }
}

/// Reads the film: the frame asked for if it is ready, else the nearest one
/// before it, and the next few made ready off the main thread.
final class BookFilm: @unchecked Sendable {
    static let shared = BookFilm()

    struct Frame { var number: Int; var picture: CVPixelBuffer }

    private final class Reel {
        let samples: [CMSampleBuffer], keys: [Int]
        var session: VTDecompressionSession?
        /// The sample read last.
        var at = -1
        init?(_ name: String) {
            guard let url = Bundle.main.url(forResource: name, withExtension: "mp4"), let reader = try? AVAssetReader(asset: AVURLAsset(url: url)),
                  let track = Self.track(of: reader.asset) else { return nil }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { return nil }
            var samples: [CMSampleBuffer] = [], keys: [Int] = []
            while let sample = output.copyNextSampleBuffer() {
                guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
                let notes = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
                if notes?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true { keys.append(samples.count) }
                samples.append(sample)
            }
            guard let format = samples.first.flatMap(CMSampleBufferGetFormatDescription), keys.first == 0 else { return nil }
            self.samples = samples; self.keys = keys
            let wanted: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
                                           kCVPixelBufferMetalCompatibilityKey: true]
            guard VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: wanted as CFDictionary,
                                               outputCallback: nil, decompressionSessionOut: &session) == noErr else { return nil }
        }
        deinit { if let session { VTDecompressionSessionInvalidate(session) } }

        private static func track(of asset: AVAsset) -> AVAssetTrack? {
            let found = OSAllocatedUnfairLock<AVAssetTrack?>(uncheckedState: nil), done = DispatchSemaphore(value: 0)
            asset.loadTracks(withMediaType: .video) { tracks, _ in found.withLockUnchecked { $0 = tracks?.first }; done.signal() }
            done.wait()
            return found.withLockUnchecked { $0 }
        }

        /// Reads sample `n`, from the last whole picture before it if need be.
        func read(_ n: Int) -> CVPixelBuffer? {
            guard samples.indices.contains(n), let session else { return nil }
            var from = at + 1
            let key = keys.last { $0 <= n } ?? 0
            if n <= at || key > from { from = key }
            var picture: CVPixelBuffer?
            for k in from...n {
                VTDecompressionSessionDecodeFrame(session, sampleBuffer: samples[k], flags: k == n ? [] : ._DoNotOutputFrame, infoFlagsOut: nil) { _, _, image, _, _ in
                    if let image { picture = image }
                }
            }
            VTDecompressionSessionWaitForAsynchronousFrames(session)
            at = n
            return picture
        }
    }

    private let work = DispatchQueue(label: "local.verso.custom.book-film", qos: .userInteractive)
    private let lock = NSLock()
    private var ready: [Int: CVPixelBuffer] = [:]
    private var wanted = (number: 0, closing: true, ahead: 1)
    private var busy = false
    /// The frame last asked for and shown.
    private var given: Frame?
    /// Whose film `ready` and `given` are of.
    private var desk = BookAtmosphere.noir
    // On `work` alone.
    private var closing: Reel?, opening: Reel?, reels = BookAtmosphere.noir

    /// How many frames are made ready ahead, and kept behind.
    private static let ahead = 5, behind = 2

    /// Has the first frames of a closing (or of an opening) ready.
    /// (One, while it waits: each is some seventeen megabytes.)
    /// The other reel, and what reading it takes, goes meanwhile.
    func prepare(shut: Bool, on desk: BookAtmosphere) {
        ask(shut ? BookShot.last : 0, closing: !shut, on: desk, ahead: 1)
        work.async { if shut { self.closing = nil } else { self.opening = nil } }
    }

    /// No page and no player: the film's memory goes.
    func forget() {
        lock.lock(); ready = [:]; given = nil; lock.unlock()
        work.async { self.closing = nil; self.opening = nil }
    }

    /// The film at `number`, as the book is closing or opening.
    func frame(_ number: Int, closing: Bool, on desk: BookAtmosphere) -> Frame? {
        ask(number, closing: closing, on: desk)
        lock.lock(); defer { lock.unlock() }
        if let picture = ready[number] { given = Frame(number: number, picture: picture); return given }
        // Behind it on its way: a frame late, never one too far.
        let best = ready.keys.filter { closing ? $0 <= number : $0 >= number }.min { abs($0 - number) < abs($1 - number) } ?? ready.keys.min { abs($0 - number) < abs($1 - number) }
        // (With none, the one before it stays: never a desk without its book.)
        if let best, let picture = ready[best], given.map({ abs($0.number - number) > abs(best - number) }) ?? true { given = Frame(number: best, picture: picture) }
        return given
    }

    /// The same, waited for (stills, tests).
    func exactly(_ number: Int, on desk: BookAtmosphere) -> Frame? {
        work.sync { read(number, closing: true, on: desk) }.map { Frame(number: number, picture: $0) }
    }

    private func ask(_ number: Int, closing: Bool, on desk: BookAtmosphere, ahead: Int = BookFilm.ahead) {
        lock.lock()
        // (Another desk: nothing of the last one's film is of use.)
        if desk != self.desk { self.desk = desk; ready = [:]; given = nil }
        wanted = (number, closing, ahead)
        let idle = !busy
        busy = true
        lock.unlock()
        if idle { work.async { self.fill() } }
    }

    private func fill() {
        while true {
            lock.lock()
            let (number, closing, ahead) = wanted, desk = self.desk, way = closing ? 1 : -1
            let next = (0...ahead).map { number + way * $0 }.first { (0...BookShot.last).contains($0) && ready[$0] == nil }
            ready = ready.filter { ((-Self.behind)...ahead).contains(($0.key - number) * way) }
            if next == nil { busy = false }
            lock.unlock()
            guard let next else { return }
            guard let picture = read(next, closing: closing, on: desk) else { lock.lock(); busy = false; lock.unlock(); return }
            lock.lock(); if desk == self.desk { ready[next] = picture }; lock.unlock()
        }
    }

    private func read(_ number: Int, closing way: Bool, on desk: BookAtmosphere) -> CVPixelBuffer? {
        if desk != reels { reels = desk; closing = nil; opening = nil }
        if way {
            if closing == nil { closing = Reel("BookClosing-\(desk.rawValue)") }
            return closing?.read(number)
        }
        if opening == nil { opening = Reel("BookOpening-\(desk.rawValue)") }
        return opening?.read(BookShot.last - number)
    }
}
