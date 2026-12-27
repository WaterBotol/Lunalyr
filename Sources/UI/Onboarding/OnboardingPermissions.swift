import AVFoundation
import AppKit
import SwiftUI

// MARK: - Everything macOS asks, on one page
//
// The owner, 25 Dec 2026: "put all permission seeking together". One row for
// each thing macOS asks about: what it is for, how it stands, and one button.
// The music apps are needed; everything else is optional and says so.
//
// Looking never asks. macOS's prompts come from a row's own Allow…, and from
// Continue for the music apps only, which the page says. Every other prompt
// waits for its button (or for the feature that needs it, later).

/// The microphone: only Karaoke uses it.
@MainActor
final class MicrophoneAccess: ObservableObject {
    enum State: Equatable { case allowed, refused, notAsked }

    /// Everything outside: the app's is `live`; tests and the snapshots pass
    /// a fixed answer, so they never raise a prompt.
    struct Environment {
        var state: @MainActor () -> State
        var ask: @MainActor (_ done: @escaping @MainActor () -> Void) -> Void
    }

    @Published private(set) var state: State
    @Published private(set) var asking = false
    private let environment: Environment

    init(environment: Environment) {
        self.environment = environment
        state = environment.state()
    }

    /// Reads it again. Never asks.
    func refresh() {
        let now = environment.state()
        if now != state { state = now }
    }

    func ask() {
        guard state == .notAsked, !asking else { return }
        asking = true
        environment.ask { [weak self] in
            self?.asking = false
            self?.refresh()
        }
    }

    static let live = MicrophoneAccess(environment: Environment(
        state: {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: return .allowed
            case .notDetermined: return .notAsked
            default: return .refused
            }
        },
        ask: { done in AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { MainActor.assumeIsolated { done() } } } }))

    /// A fixed answer: asking only counts.
    static func fixed(_ state: State = .notAsked, asked: @escaping @MainActor () -> Void = {}) -> MicrophoneAccess {
        MicrophoneAccess(environment: Environment(state: { state }, ask: { done in asked(); done() }))
    }
}

// MARK: - A row

/// How one permission stands, whatever it is for.
enum AccessState: Equatable {
    case allowed
    case refused
    case notAsked
    /// macOS has its question up.
    case asking
    /// macOS asks later, when this happens.
    case later(String)
    /// Asked, and there is no telling what was answered.
    case asked
    case checking

    init(_ status: PlayerAccessStatus) {
        switch status {
        case .granted: self = .allowed
        case .denied: self = .refused
        case .notDetermined: self = .notAsked
        case .notRunning: self = .later("Asked when you open it")
        case .notInstalled: self = .later("Not installed")
        case .unknown: self = .checking
        }
    }
    init(_ access: SystemAudioAccess, asking: Bool) {
        switch access {
        case .heard: self = .allowed
        case .asked: self = .asked
        case .notAsked: self = asking ? .asking : .notAsked
        }
    }
    init(_ state: MicrophoneAccess.State, asking: Bool) {
        switch state {
        case .allowed: self = .allowed
        case .refused: self = .refused
        case .notAsked: self = asking ? .asking : .notAsked
        }
    }

    /// The word beside a row with nothing left to press.
    var words: String? {
        switch self {
        case .allowed: return "Allowed"
        case .later(let when): return when
        case .checking: return "Checking…"
        case .asking: return "Asking…"
        case .refused, .notAsked, .asked: return nil
        }
    }
    /// The one button: ask, or go to where it is changed.
    var button: String? {
        switch self {
        case .notAsked: return "Allow…"
        case .refused, .asked: return "Open Privacy Settings"
        default: return nil
        }
    }
    /// What the note says instead of what it is for.
    var trouble: String? {
        switch self {
        case .refused: return "Not allowed. Turn it on in Privacy Settings."
        case .asked: return "Asked. If you didn’t allow it, turn it on in Privacy Settings."
        default: return nil
        }
    }
}

/// What it is, what it's for, how it stands and one button.
struct AccessRow: View {
    let title: String
    let use: String
    let state: AccessState
    var last = false
    let allow: () -> Void
    let openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SimpleRow(title: title, note: state.trouble ?? use, last: last) {
            Group {
                if let button = state.button {
                    Button(button) { state == .notAsked ? allow() : openSettings() }
                        .buttonStyle(SimpleButtonStyle())
                        .accessibilityLabel(state == .notAsked ? "Allow \(title)" : "Open Privacy Settings for \(title)")
                } else if let words = state.words {
                    HStack(spacing: 5) {
                        if state == .allowed { Image(systemName: "checkmark.circle.fill").foregroundStyle(LunalyrStatus.success.text) }
                        if state == .asking { ProgressView().controlSize(.mini) }
                        Text(words).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.studio(.ink2))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(title): \(words)")
                }
            }
            .transition(.opacity)
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: state)
    }
}

// MARK: - The page

struct PermissionsStep: View {
    @ObservedObject var flow: OnboardingFlow
    @ObservedObject private var sound: SoundAccess
    @ObservedObject private var microphone: MicrophoneAccess
    @StateObject private var access = PlayerAccessModel()
    var focus: OnboardingTitleFocus
    @Model(\.nowPlaying) private var playing
    @Model(\.players) private var players

    init(flow: OnboardingFlow, focus: OnboardingTitleFocus) {
        self.flow = flow
        sound = flow.soundAccess
        microphone = flow.microphone
        self.focus = focus
    }

    /// The music apps on this Mac.
    static func needed(installed: [PlayerKind]) -> [PlayerKind] { installed.filter { $0.family == .musicApp } }
    /// Browsers and players of files, only while they are followed.
    static func others(installed: [PlayerKind], followed: [PlayerKind]) -> [PlayerKind] {
        PlayerAccessList.shown(installed: installed, followed: followed).filter { $0.family != .musicApp }
    }

    private var musicApps: [PlayerKind] { Self.needed(installed: flow.models.installedPlayers) }
    private var others: [PlayerKind] { Self.others(installed: flow.models.installedPlayers, followed: players.followedPlayers) }

    var body: some View {
        WelcomePage(step: .permissions, text: OnboardingCopy.permissions, focus: focus) {
            VStack(alignment: .leading, spacing: 12) {
                group(OnboardingCopy.needed) {
                    if musicApps.isEmpty {
                        SimpleRow(title: "Music or Spotify", note: "Neither is on this Mac. You can still play music in a browser.", last: true) { EmptyView() }
                    }
                    ForEach(musicApps) { player($0, last: $0 == musicApps.last) }
                }
                group(OnboardingCopy.optional) {
                    SimpleSwitch(title: OnboardingCopy.browser, note: OnboardingCopy.browserNote, isOn: $players.followsWebPlayers)
                    ForEach(others) { player($0, last: false) }
                    AccessRow(title: "System audio", use: OnboardingCopy.soundUse, state: AccessState(sound.systemAudio, asking: sound.asking),
                              allow: { sound.ask() }, openSettings: { open(.systemAudioRecording) })
                    AccessRow(title: "Microphone", use: OnboardingCopy.microphoneUse, state: AccessState(microphone.state, asking: microphone.asking), last: true,
                              allow: { microphone.ask() }, openSettings: { open(.microphone) })
                }
                let asking = flow.playersMacOSWillAsk
                if !asking.isEmpty { AsksNote(text: OnboardingCopy.asksOnContinue(asking)) }
            }
        }
        .task(id: musicApps + others) { await refresh() }
        .onChange(of: playing.automation) { _, _ in Task { await refresh() } }
        // Back from System Settings, or after macOS's prompt was answered.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            sound.refresh()
            microphone.refresh()
            Task { await refresh() }
        }
    }

    private func refresh() async { await access.refresh(musicApps + others, monitor: playing) }
    private func open(_ pane: SystemSettingsPane) { flow.models.navigation.openSystemSettings(pane) }

    private func player(_ kind: PlayerKind, last: Bool) -> some View {
        AccessRow(title: kind.displayName, use: kind.family == .browser ? OnboardingCopy.browserUse : OnboardingCopy.playerUse,
                  state: AccessState(access.status(of: kind)), last: last,
                  allow: { playing.requestAutomationAccess(for: kind) }, openSettings: { open(.automation) })
    }

    private func group(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(LunalyrDesign.Studio.TypeScale.sidebarGroup)
                .foregroundStyle(Color.studio(.ink2))
                .accessibilityAddTraits(.isHeader)
            SimpleCard { rows() }
        }
    }
}
