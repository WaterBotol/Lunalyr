import XCTest
@testable import VersoCustom

/// The test build's RMVPE shadow, where its model has been put in the Debug
/// folder (it isn't in the app); skipped elsewhere.
final class KaraokeRMVPEShadowTests: XCTestCase {
    /// A sung-like tone through the pieces and their seams comes out as one
    /// frame every 10 ms, at its pitch, with nothing doubled or lost.
    func testAToneIsHeardEvenlyAcrossPieces() throws {
        // Application Support is redirected under test: the real one.
        guard let home = getpwuid(getuid())?.pointee.pw_dir.map({ String(cString: $0) }) else { throw XCTSkip("no home") }
        let folder = URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Lunalyr/Debug", isDirectory: true)
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("RMVPE.mlpackage").path) ||
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("RMVPE.mlmodelc").path)
        else { throw XCTSkip("no RMVPE model in the Debug folder") }
        let shadow = try XCTUnwrap(KaraokeRMVPEShadow(folder: folder))
        let rate = KaraokeSongVoice.rate, seconds = 13.0
        let count = Int(seconds * rate)
        // 220 Hz for 6 s, then 330 Hz.
        var phase = 0.0
        let tone: [Float] = (0..<count).map { index in
            let hz = Double(index) / rate < 6 ? 220.0 : 330.0
            phase += 2 * .pi * hz / rate
            return Float((1...8).reduce(0.0) { $0 + sin(Double($1) * phase) / Double($1) } * 0.15)
        }
        // In uneven pieces, as SCNet gives them.
        var at = 0
        for size in [100_000, 363_825, 7_000, 200_000] where at < count {
            let end = min(count, at + size)
            shadow.push(mix: Array(tone[at..<end]), voice: Array(tone[at..<end]))
            at = end
        }
        if at < count { shadow.push(mix: Array(tone[at...]), voice: Array(tone[at...])) }
        let frames = shadow.finish()
        XCTAssertEqual(Double(frames.count), seconds * 100, accuracy: 2)
        for (a, b) in zip(frames, frames.dropFirst()) { XCTAssertEqual(b.time - a.time, 0.01, accuracy: 1e-6) }
        func pitch(at time: Double) -> Float { frames.min { abs($0.time - time) < abs($1.time - time) }!.mixHz }
        for time in [0.5, 3.0, 4.6, 5.5] { XCTAssertEqual(pitch(at: time), 220, accuracy: 4, "at \(time) s") }
        for time in [6.5, 8.3, 10.0, 12.5] { XCTAssertEqual(pitch(at: time), 330, accuracy: 6, "at \(time) s") }
        XCTAssertEqual(frames[300].mixHz, frames[300].voiceHz, accuracy: 0.01)
        XCTAssertGreaterThan(frames[300].mixPeak, 0.5)
    }
}
