import SwiftUI
import XCTest
@testable import VersoCustom

/// Action words: the 27 Nov 2026 audit fixes (smoothness, Hide, phrases in
/// other languages, right-to-left Rush, Reduce Motion cues, Dark).
@MainActor
final class ActionWordSmoothnessTests: XCTestCase {
    typealias L = LivelyAction

    // MARK: Spin

    /// The line leaving mid-spin no longer changes the number of turns, so
    /// the turn never snaps (it jumped 64-299° in one frame).
    func testSpinKeepsItsTurnsAsTheLineLeaves() {
        for hold in [0.9, 1.2, 2.5] {
            let D = L.duration(.spin, hold: hold)
            for exit in stride(from: 0.2, through: 1.4, by: 0.2) {
                var previous: Double?
                for k in 0...Int(D * 960) {
                    let t = Double(k) / 960
                    let settling = WordActionEffect.settling(at: t, lineExit: exit)
                    let A = L.intensity(amount: settling, hold: hold)
                    let steady = L.intensity(amount: 1, hold: hold)
                    let pose = LivelyPose.make(.spin, t: t, duration: D, intensity: A, hold: hold, steady: steady)
                    if let previous, t < D - 0.01 {
                        XCTAssertLessThan(abs(pose.turn - previous), 3, "hold \(hold) exit \(exit) t \(t)")
                    }
                    previous = pose.turn
                }
            }
        }
    }

    /// After the turn, the lift no longer bobs with the swing past: it
    /// rises once and comes down once.
    func testSpinLiftRisesOnceAndSettlesOnce() {
        for hold in [0.6, 1.2, 2.5] {
            let D = L.duration(.spin, hold: hold)
            let A = L.intensity(amount: 1, hold: hold)
            var reversals = 0, lastSign = 0
            var previous = LivelyPose.make(.spin, t: 0.4, duration: D, intensity: A, hold: hold).dy
            for k in 1...Int((D - 0.4) * 240) {
                let dy = LivelyPose.make(.spin, t: 0.4 + Double(k) / 240, duration: D, intensity: A, hold: hold).dy
                let d = dy - previous
                if abs(d) > 1e-6 {
                    let sign = d > 0 ? 1 : -1
                    if lastSign != 0, sign != lastSign { reversals += 1 }
                    lastSign = sign
                }
                previous = dy
            }
            XCTAssertLessThanOrEqual(reversals, 1, "hold \(hold)")
        }
    }
}
