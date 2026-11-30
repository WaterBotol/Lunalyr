import AppKit
import AVFoundation
import Combine
import SwiftUI

// MARK: - Sound access: the microphone and system audio
//
// Onboarding's Sound step asks for the two other permissions Lunalyr uses,
// after Your music's players:
//
//     System audio   what this Mac plays, for the visualisers and Karaoke's
//                    Pitch part (Privacy & Security › System Audio Recording)
//     Microphone     Karaoke scoring and Hear mics (Privacy & Security ›
//                    Microphone)
//
// Looking never asks. macOS's prompts come only from a row's Allow Access…
// or from Continue on the step (which says so), one after the other.
//
// System audio has no question to read the answer from: Lunalyr starts a
// quiet tap of its own (`AudioReactiveController.askToListen`), which makes
// macOS ask, and remembers that it asked. The row says Allowed only once
// that tap has heard sound; until then a refusal and silence look alike.

enum MicrophoneAccess: Equatable {
    case granted, denied, notDetermined
}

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
        var microphone: @MainActor () -> MicrophoneAccess
        /// macOS's microphone prompt where it hasn't asked; `done` on the main
        /// thread once it has an answer.
        var requestMicrophone: @MainActor (_ done: @escaping @MainActor () -> Void) -> Void
        var systemAudio: @MainActor () -> SystemAudioAccess
        /// Starts the quiet tap that has macOS ask.
        var askSystemAudio: @MainActor () -> Void
        var stopSystemAudio: @MainActor () -> Void
        /// Repeats `action` every `interval` seconds until released.
        var every: @MainActor (_ interval: Double, _ action: @escaping @MainActor () -> Void) -> AnyCancellable
    }

    @Published private(set) var microphone: MicrophoneAccess
    @Published private(set) var systemAudio: SystemAudioAccess
    /// macOS's microphone prompt is up (Allow Access… or Continue).
    @Published private(set) var askingMicrophone = false
    /// The quiet tap is running, waiting for macOS's answer and then for
    /// sound to prove it.
    @Published private(set) var askingSystemAudio = false

    private let environment: Environment
    private var poll: AnyCancellable?
    private var askedAt: Date?

    /// The tap gives up waiting for sound after this long.
    static let systemAudioWait: TimeInterval = 180
    static let pollInterval = 1.0

    init(environment: Environment) {
        self.environment = environment
        microphone = environment.microphone()
        systemAudio = environment.systemAudio()
    }

    /// Reads both again. Never asks.
    func refresh() {
        let mic = environment.microphone()
        if mic != microphone { microphone = mic }
        let audio = environment.systemAudio()
        if audio != systemAudio { systemAudio = audio }
        if askingSystemAudio {
            if audio == .heard || Date().timeIntervalSince(askedAt ?? .distantPast) > Self.systemAudioWait {
                stopAsking()
            }
        }
    }

    /// What Continue would ask about: those macOS hasn't asked about and
    /// that aren't being asked already.
    var undecided: (microphone: Bool, systemAudio: Bool) {
        (microphone == .notDetermined && !askingMicrophone, systemAudio == .notAsked && !askingSystemAudio)
    }

    /// Continue: asks about each undecided one, the microphone first, then
    /// system audio once that prompt is answered, so they never stack.
    func askUndecided() {
        let todo = undecided
        if todo.microphone {
            askMicrophone { [weak self] in
                guard let self, self.undecided.systemAudio else { return }
                self.askSystemAudio()
            }
        } else if todo.systemAudio {
            askSystemAudio()
        }
    }

    func askMicrophone(then next: @escaping @MainActor () -> Void = {}) {
        guard microphone == .notDetermined, !askingMicrophone else { next(); return }
        askingMicrophone = true
        environment.requestMicrophone { [weak self] in
            guard let self else { return }
            self.askingMicrophone = false
            self.refresh()
            next()
        }
    }

    func askSystemAudio() {
        guard systemAudio != .heard, !askingSystemAudio else { return }
        askingSystemAudio = true
        askedAt = Date()
        environment.askSystemAudio()
        poll = environment.every(Self.pollInterval) { [weak self] in self?.refresh() }
    }

    /// Onboarding closed, or sound was heard: the quiet tap stops.
    func stopAsking() {
        poll = nil
        guard askingSystemAudio else { return }
        askingSystemAudio = false
        environment.stopSystemAudio()
    }
}

extension SoundAccess {
    /// The listener id of onboarding's quiet tap.
    static let listenerID = "onboarding.ask"

    static let live = SoundAccess(environment: Environment(
        microphone: {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: return .granted
            case .notDetermined: return .notDetermined
            default: return .denied
            }
        },
        requestMicrophone: { done in
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { done(); return }
            // macOS shows its microphone prompt (NSMicrophoneUsageDescription).
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { done() } }
            }
        },
        systemAudio: {
            let audio = AudioReactiveController.shared
            return audio.listenerConfirmed ? .heard : audio.listenerAsked ? .asked : .notAsked
        },
        askSystemAudio: { AudioReactiveController.shared.askToListen(as: listenerID) },
        stopSystemAudio: { AudioReactiveController.shared.listen(false, as: listenerID) },
        every: { interval, action in AudioCaptureEnvironment.scheduleOnMain(after: interval, repeating: interval, action) }))

    /// Fixed answers, for tests and the snapshot harness: asking only
    /// records what was asked (and, for the microphone, answers `answer`).
    static func fixed(microphone: MicrophoneAccess = .notDetermined, systemAudio: SystemAudioAccess = .notAsked,
                      answer: MicrophoneAccess = .granted, log: SoundAccessLog = SoundAccessLog()) -> SoundAccess {
        var mic = microphone
        return SoundAccess(environment: Environment(
            microphone: { mic },
            requestMicrophone: { done in log.asked.append("microphone"); mic = answer; done() },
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

// MARK: - Rows

extension MicrophoneAccess {
    var summary: String {
        switch self {
        case .granted: return "Allowed."
        case .denied: return "Not allowed. Turn it on in Privacy & Security › Microphone."
        case .notDetermined: return "macOS hasn’t asked yet. Allow Access asks now."
        }
    }

    var symbol: String {
        switch self {
        case .granted: return "checkmark.circle.fill"
        case .denied: return "xmark.octagon.fill"
        case .notDetermined: return "questionmark.circle.fill"
        }
    }

    var lunalyrStatus: LunalyrStatus {
        switch self {
        case .granted: return .success
        case .denied: return .warning
        case .notDetermined: return .info
        }
    }
}

extension SystemAudioAccess {
    var summary: String {
        switch self {
        case .heard: return "Allowed."
        case .asked: return "Asked. If you didn’t allow it, turn it on in Privacy & Security › System Audio Recording Only."
        case .notAsked: return "macOS hasn’t asked yet. Allow Access asks now."
        }
    }

    var symbol: String {
        switch self {
        case .heard: return "checkmark.circle.fill"
        case .asked: return "checkmark.circle"
        case .notAsked: return "questionmark.circle.fill"
        }
    }

    var lunalyrStatus: LunalyrStatus {
        switch self {
        case .heard: return .success
        // Not known to be allowed: a refusal and silence look alike.
        case .asked: return .neutral
        case .notAsked: return .info
        }
    }
}

/// The microphone and system audio, each with what it's for, its access
/// and its fix. Kept current while shown; never asks on its own.
struct SoundAccessList: View {
    @ObservedObject var access: SoundAccess
    var openSettings: (SystemSettingsPane) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: LunalyrDesign.Spacing.medium) {
            SoundAccessRow(title: "System audio", purpose: OnboardingCopy.systemAudioPurpose,
                           symbol: access.systemAudio.symbol, status: access.systemAudio.lunalyrStatus,
                           summary: access.systemAudio.summary,
                           action: systemAudioAction, asking: access.askingSystemAudio && access.systemAudio == .notAsked)
            SoundAccessRow(title: "Microphone", purpose: OnboardingCopy.microphonePurpose,
                           symbol: access.microphone.symbol, status: access.microphone.lunalyrStatus,
                           summary: access.microphone.summary,
                           action: microphoneAction, asking: access.askingMicrophone)
        }
        .onAppear { access.refresh() }
        // Back from System Settings, or after macOS's prompt was answered.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access.refresh()
        }
    }

    private var systemAudioAction: SoundAccessRow.Action? {
        switch access.systemAudio {
        case .notAsked: return .allow { access.askSystemAudio() }
        case .asked: return .openSettings { openSettings(.systemAudioRecording) }
        case .heard: return nil
        }
    }

    private var microphoneAction: SoundAccessRow.Action? {
        switch access.microphone {
        case .notDetermined: return .allow { access.askMicrophone() }
        case .denied: return .openSettings { openSettings(.microphone) }
        case .granted: return nil
        }
    }
}

/// One permission: its name, what it's for, its access, and its fix.
struct SoundAccessRow: View {
    enum Action {
        case allow(() -> Void)
        case openSettings(() -> Void)
    }

    let title: String
    let purpose: String
    let symbol: String
    let status: LunalyrStatus
    let summary: String
    var action: Action?
    var asking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: LunalyrDesign.Spacing.small) {
            Image(systemName: symbol)
                .foregroundStyle(status.text)
                .contentTransition(LunalyrDesign.Motion.symbolSwap(reduceMotion: reduceMotion))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lunalyrText(.emphasis)
                Text(purpose).lunalyrText(.caption)
                Text(summary).lunalyrText(.caption)
                    .foregroundStyle(status == .warning ? status.text : Color.studio(.ink2))
                    .contentTransition(.opacity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title), \(purpose) \(summary)")
            Spacer(minLength: LunalyrDesign.Spacing.small)
            if asking {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(PlayerAccessRow.askingTitle).lunalyrText(.caption)
                }
                .accessibilityElement(children: .combine)
                .transition(.opacity)
            } else {
                switch action {
                case .allow(let allow)?:
                    Button("Allow Access…", action: allow)
                        .help("macOS asks whether Lunalyr may use the \(title.lowercased())")
                        .transition(.opacity)
                case .openSettings(let open)?:
                    Button("Open Privacy Settings", action: open)
                        .transition(.opacity)
                case nil:
                    EmptyView()
                }
            }
        }
        .controlSize(.small)
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion),
                   value: [summary, asking ? "asking" : ""])
    }
}
