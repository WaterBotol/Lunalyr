import AppKit
import Combine
import SwiftUI

// MARK: - Sound access: hearing what this Mac plays
//
// The welcome's permissions page (`PermissionsStep`) has a row for System
// audio (Privacy & Security › System Audio Recording): what the moving
// backgrounds and learned tunes hear. It is optional.
//
// Looking never asks. macOS's prompt comes only from the row's Allow….
//
// System audio has no question to read the answer from: Lunalyr starts a
// quiet tap of its own (`AudioReactiveController.askToListen`), which makes
// macOS ask, and remembers that it asked. The row says Allowed only once
// that tap has heard sound; until then a refusal and silence look alike.

enum SystemAudioAccess: Equatable {
    /// A tap has heard sound on this Mac: allowed.
    case heard
    /// macOS has asked; nothing heard yet, so it may have been refused.
    case asked
    /// macOS hasn't asked.
    case notAsked
}

@MainActor
final class SoundAccess: ObservableObject {
    /// Everything outside: the app's is `live`; tests and the snapshot
    /// harness pass fixed answers, so they never raise a prompt.
    struct Environment {
        var systemAudio: @MainActor () -> SystemAudioAccess
        /// Starts the quiet tap that has macOS ask.
        var askSystemAudio: @MainActor () -> Void
        var stopSystemAudio: @MainActor () -> Void
        /// Repeats `action` every `interval` seconds until released.
        var every: @MainActor (_ interval: Double, _ action: @escaping @MainActor () -> Void) -> AnyCancellable
    }

    @Published private(set) var systemAudio: SystemAudioAccess
    /// The quiet tap is running, waiting for macOS's answer and then for
    /// sound to prove it.
    @Published private(set) var asking = false

    private let environment: Environment
    private var poll: AnyCancellable?
    private var askedAt: Date?

    /// The tap gives up waiting for sound after this long.
    static let wait: TimeInterval = 180
    static let pollInterval = 1.0

    init(environment: Environment) {
        self.environment = environment
        systemAudio = environment.systemAudio()
    }

    /// Reads it again. Never asks.
    func refresh() {
        let audio = environment.systemAudio()
        if audio != systemAudio { systemAudio = audio }
        if asking, audio == .heard || Date().timeIntervalSince(askedAt ?? .distantPast) > Self.wait { stopAsking() }
    }

    /// Never asked for in the welcome.
    var undecided: Bool { systemAudio == .notAsked && !asking }

    func ask() {
        guard systemAudio != .heard, !asking else { return }
        asking = true
        askedAt = Date()
        environment.askSystemAudio()
        poll = environment.every(Self.pollInterval) { [weak self] in self?.refresh() }
    }

    /// The welcome closed, or sound was heard: the quiet tap stops.
    func stopAsking() {
        poll = nil
        guard asking else { return }
        asking = false
        environment.stopSystemAudio()
    }
}

extension SoundAccess {
    /// The listener id of the welcome's quiet tap.
    static let listenerID = "onboarding.ask"

    static let live = SoundAccess(environment: Environment(
        systemAudio: {
            let audio = AudioReactiveController.shared
            return audio.listenerConfirmed ? .heard : audio.listenerAsked ? .asked : .notAsked
        },
        askSystemAudio: { AudioReactiveController.shared.askToListen(as: listenerID) },
        stopSystemAudio: { AudioReactiveController.shared.listen(false, as: listenerID) },
        every: { interval, action in AudioCaptureEnvironment.scheduleOnMain(after: interval, repeating: interval, action) }))

    /// A fixed answer, for tests and the snapshot harness: asking only
    /// records that it was asked.
    static func fixed(_ systemAudio: SystemAudioAccess = .notAsked, log: SoundAccessLog = SoundAccessLog()) -> SoundAccess {
        SoundAccess(environment: Environment(
            systemAudio: { systemAudio },
            askSystemAudio: { log.asked.append("systemAudio") },
            stopSystemAudio: { log.asked.append("stop") },
            every: { _, _ in AnyCancellable {} }))
    }
}

/// What a `SoundAccess.fixed` was asked, in order.
@MainActor
final class SoundAccessLog {
    var asked: [String] = []
    nonisolated init() {}
}
