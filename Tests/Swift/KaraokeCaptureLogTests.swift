import XCTest
@testable import VersoCustom

/// Test Build 192: "i dont think scoring is working but its detecting mic
/// inputs". The meters can move from Hear mics alone, and nothing said what
/// scoring's own capture delivered, so each song now logs it per mic.
final class KaraokeCaptureLogTests: XCTestCase {
    /// The cause (found by the build session on the owner's USB mic): macOS
    /// sends a configuration notice about a second after the engine starts,
    /// with the engine still running. Closing on it closed every capture
    /// right after it opened. Only a notice that stopped the engine closes.
    func testASettlingNoticeKeepsTheCaptureOpen() {
        XCTAssertFalse(KaraokeDeviceCapture.closesOnConfigurationChange(engineRunning: true))
        XCTAssertTrue(KaraokeDeviceCapture.closesOnConfigurationChange(engineRunning: false))
        let capture = KaraokeDeviceCapture(uid: "test-device")
        XCTAssertFalse(capture.configurationChanged(engineRunning: true), "still running: kept")
        XCTAssertTrue(capture.configurationChanged(engineRunning: false), "stopped: closed, so the model reopens it")
    }

    func testTheStatsCountFramesVoicingAndLevel() throws {
        var stats = KaraokeCaptureStats()
        stats.add(KaraokePitchReading(hz: 220, clarity: 0.95, rms: 0.1))
        stats.add(KaraokePitchReading(hz: nil, clarity: 0.4, rms: 0.01))
        stats.add(KaraokePitchReading(hz: nil, clarity: 0.6, rms: 0.001))
        stats.dropped = 5
        XCTAssertEqual(stats.frames, 3)
        XCTAssertEqual(stats.voiced, 1)
        XCTAssertEqual(try XCTUnwrap(stats.medianRMS), 0.01, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(stats.maxRMS), 0.1, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(stats.medianUnvoicedClarity), 0.6, accuracy: 1e-6)
    }

    func testTheStatsCountShortDropoutsAndLateness() throws {
        var stats = KaraokeCaptureStats()
        func add(_ voiced: Bool, _ count: Int) {
            for _ in 0..<count { stats.add(KaraokePitchReading(hz: voiced ? 220 : nil, clarity: 0.5, rms: 0.1), late: 0.05) }
        }
        add(false, 3); add(true, 5); add(false, 4); add(true, 5); add(false, 30); add(true, 2); add(false, 2)
        XCTAssertEqual(stats.dropouts, 1, "4 frames lost inside a note; not the rest, the start or the end")
        XCTAssertEqual(try XCTUnwrap(stats.medianLateness), 0.05, accuracy: 1e-6)
    }

    func testTheLogLineSaysWhatTheMicDelivered() {
        var stats = KaraokeCaptureStats()
        for _ in 0..<10 { stats.add(KaraokePitchReading(hz: nil, clarity: 0.3, rms: 0.01)) }
        let text = KaraokeLog.captureText(mic: 1, stats: stats, opens: 2, restarts: 1, failure: nil, hearMics: true)
        XCTAssertEqual(text, "mic 1: 10 frames, 0 voiced, 0 while paused; level median -40 dBFS, loudest -40 dBFS; "
                       + "unvoiced clarity median 0.30; 0 short dropouts; 0 ms late, slowest 0; opened 2, restarts 1, failure none; Hear mics on")
        let empty = KaraokeLog.captureText(mic: 2, stats: KaraokeCaptureStats(), opens: 0, restarts: 0,
                                           failure: "gone", hearMics: false)
        XCTAssertTrue(empty.hasPrefix("mic 2: 0 frames, 0 voiced"), empty)
        XCTAssertTrue(empty.contains("level median -"), empty)
        XCTAssertTrue(empty.contains("failure yes"), empty)
    }
}
