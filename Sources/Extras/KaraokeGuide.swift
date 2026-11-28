import AppKit
import Combine
import SwiftUI

// MARK: - Karaoke follows AirPlay

/// Karaoke mode is for singing over a song whose vocals are turned down,
/// which the Mac can't do itself: an iPhone or iPad with Apple Music's Sing,
/// AirPlayed here, or a karaoke video. So turning Karaoke on sets Player to
/// AirPlay (the system Now Playing alone), and turning it off puts back the
/// player that was chosen before. A player picked by hand while Karaoke is
/// on is kept when it goes off.
enum KaraokePlayerSwapRule {
    /// Karaoke turned on or off: the choice to set (nil: leave it), and the
    /// choice to remember for later.
    static func karaoke(_ on: Bool, choice: PlayerOptions.Choice,
                        remembered: PlayerOptions.Choice?) -> (set: PlayerOptions.Choice?, remember: PlayerOptions.Choice?) {
        if on {
            // Already AirPlay: nothing to put back later.
            return choice == .airPlay ? (nil, nil) : (.airPlay, choice)
        }
        guard let remembered, choice == .airPlay else { return (nil, nil) }
        return (remembered, nil)
    }

    /// The player changed while Karaoke is `on`: what is still remembered.
    /// A hand-picked player other than AirPlay stays after Karaoke.
    static func choiceChanged(to choice: PlayerOptions.Choice, karaokeOn on: Bool,
                              remembered: PlayerOptions.Choice?) -> PlayerOptions.Choice? {
        on && choice != .airPlay ? nil : remembered
    }
}

/// Applies `KaraokePlayerSwapRule` as Karaoke and the player change, and
/// shows the how-to (`KaraokeGuideWindowController`) when Karaoke is turned
/// on, unless it was asked not to. Only changes count: Karaoke left on from
/// the last session changes nothing at launch.
@MainActor
final class KaraokePlayerSwap {
    static let shared = KaraokePlayerSwap()

    static let rememberedKey = "custom.karaoke.playerBefore"
    static let guideHiddenKey = "custom.karaoke.guideHidden"

    private let extras: LunalyrExtras
    private let players: PlayerOptions
    private let defaults: UserDefaults
    private let showGuide: @MainActor () -> Void
    private var karaokeOn: Bool
    private var cancellables: Set<AnyCancellable> = []

    init(extras: LunalyrExtras = .shared, players: PlayerOptions = .shared, defaults: UserDefaults = .standard,
         showGuide: @escaping @MainActor () -> Void = { KaraokeGuideWindowController.shared.show() }) {
        self.extras = extras
        self.players = players
        self.defaults = defaults
        self.showGuide = showGuide
        karaokeOn = extras.karaoke
    }

    var remembered: PlayerOptions.Choice? {
        get { defaults.string(forKey: Self.rememberedKey).flatMap(PlayerOptions.Choice.init(rawValue:)) }
        set {
            if let newValue { defaults.set(newValue.rawValue, forKey: Self.rememberedKey) }
            else { defaults.removeObject(forKey: Self.rememberedKey) }
        }
    }

    var guideHidden: Bool {
        get { defaults.bool(forKey: Self.guideHiddenKey) }
        set { defaults.set(newValue, forKey: Self.guideHiddenKey) }
    }

    func start() {
        guard cancellables.isEmpty else { return }
        karaokeOn = extras.karaoke
        extras.$karaoke.removeDuplicates().dropFirst()
            .sink { [weak self] on in self?.karaokeChanged(on) }
            .store(in: &cancellables)
        players.$choice.removeDuplicates().dropFirst()
            .sink { [weak self] choice in self?.choiceChanged(choice) }
            .store(in: &cancellables)
    }

    func karaokeChanged(_ on: Bool) {
        guard on != karaokeOn else { return }
        karaokeOn = on
        let step = KaraokePlayerSwapRule.karaoke(on, choice: players.choice, remembered: remembered)
        remembered = step.remember
        if let next = step.set, next != players.choice { players.choice = next }
        if on, !guideHidden { showGuide() }
    }

    func choiceChanged(_ choice: PlayerOptions.Choice) {
        remembered = KaraokePlayerSwapRule.choiceChanged(to: choice, karaokeOn: karaokeOn, remembered: remembered)
    }
}

// MARK: - How to sing along

/// The words of the how-to, kept together so tests and VoiceOver read the same.
enum KaraokeGuideCopy {
    static let title = "Sing along with Karaoke"
    static let lead = "Your Mac can’t lower a song’s vocals by itself. Play the song where it can, and Lunalyr shows the words."
    static let steps: [(title: String, detail: String)] = [
        ("Turn on Sing on an iPhone or iPad",
         "Play the song in Apple Music, then turn on Sing to lower the vocals."),
        ("AirPlay it to this Mac",
         "Open Control Center, tap AirPlay and choose this Mac. If your Mac isn’t listed, turn on AirPlay Receiver in System Settings › General › AirDrop & Handoff."),
        ("Lunalyr follows along",
         "While Karaoke is on, Player is set to AirPlay and the words appear in time. Your player comes back when you turn Karaoke off.")
    ]
    static let youTube = "A karaoke or instrumental video works too: play it in a browser on this Mac, and Lunalyr follows it the same way."
    static let dontShow = "Don’t show this again"
    static let done = "Done"
    /// Where it can be opened again.
    static let reopen = "How to Sing Along…"
}

/// The how-to, in a small window of its own: it leaves the wallpaper and
/// the lyrics uncovered, and closes with Done or Esc.
struct KaraokeGuideView: View {
    @State private var dontShow: Bool
    var onDone: (_ dontShowAgain: Bool) -> Void

    init(dontShowAgain: Bool = false, onDone: @escaping (_ dontShowAgain: Bool) -> Void = { _ in }) {
        _dontShow = State(initialValue: dontShowAgain)
        self.onDone = onDone
    }

    static let width: CGFloat = 440
    /// Room for the see-through title bar's close button.
    static let titleBarInset: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: LunalyrDesign.Spacing.large) {
            VStack(alignment: .leading, spacing: LunalyrDesign.Spacing.small) {
                Text(KaraokeGuideCopy.title)
                    .lunalyrText(.title)
                    .accessibilityAddTraits(.isHeader)
                Text(KaraokeGuideCopy.lead)
                    .lunalyrText(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: LunalyrDesign.Spacing.medium) {
                ForEach(Array(KaraokeGuideCopy.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: LunalyrDesign.Spacing.medium) {
                        Text("\(index + 1)")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.accentColor))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).lunalyrText(.emphasis)
                            Text(step.detail)
                                .lunalyrText(.body)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Step \(index + 1): \(step.title). \(step.detail)")
                }
            }
            Text(KaraokeGuideCopy.youTube)
                .lunalyrText(.caption)
            Divider()
            HStack {
                Toggle(KaraokeGuideCopy.dontShow, isOn: $dontShow)
                    .toggleStyle(.checkbox)
                Spacer()
                Button(KaraokeGuideCopy.done) { onDone(dontShow) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(LunalyrDesign.Spacing.window)
        .padding(.top, Self.titleBarInset)
        .frame(width: Self.width)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { onDone(dontShow) }
    }
}

/// One how-to window per app, brought forward if open. Nothing opens in tests.
@MainActor
final class KaraokeGuideWindowController: NSObject, NSWindowDelegate {
    static let shared = KaraokeGuideWindowController()

    private var window: NSWindow?

    /// The heading inside says what it is: the title bar stays plain, with
    /// only the close button (as onboarding's). The title still names the
    /// window for VoiceOver and the Window menu.
    static func configure(_ window: NSWindow) {
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = KaraokeGuideCopy.title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
    }

    func show() {
        guard !AppRuntime.isUnitTesting else { return }
        LunalyrNavigation.dismissMenuBarPanel()
        let swap = KaraokePlayerSwap.shared
        let view = KaraokeGuideView(dontShowAgain: swap.guideHidden) { [weak self] dontShow in
            swap.guideHidden = dontShow
            self?.window?.close()
        }
        if let window {
            (window.contentViewController as? NSHostingController<KaraokeGuideView>)?.rootView = view
        } else {
            let host = NSHostingController(rootView: view)
            host.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: host)
            Self.configure(window)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
