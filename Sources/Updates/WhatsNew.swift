import AppKit
import SwiftUI

// MARK: - What's new
//
// After an update, a small card at the top of the menu-bar panel (the
// place a waiting update is shown) names a few of the release's new
// things. It stays there, launch after launch, until it is closed; a brief
// note under the menu bar says it is there on the first launch only. It
// never blocks: no window opens. About Lunalyr keeps a "What's New in
// <version>" link to read it again. A fresh install never sees it: the
// welcome does that job.

/// A release's notes: the version they belong to and a few items, named as
/// the features are named in the app.
struct WhatsNewNotes: Equatable {
    struct Item: Equatable, Identifiable {
        let title: String
        let detail: String
        let symbol: String
        var id: String { title }
    }

    let version: String
    let items: [Item]

    /// The release these notes are written for. Taken from CHANGELOG.md's
    /// Unreleased section; shown only once the app's own version reaches it.
    static let current = WhatsNewNotes(version: "2.5.0", items: [
        Item(title: "A simpler Settings",
             detail: "Look, This song and App. Everything else is under Advanced, with one search over every setting.",
             symbol: "slider.horizontal.3"),
        Item(title: "Visualisers made of the sound",
             detail: "Twelve new ones, from a neon city to swimming jellyfish, each part moved by its own instrument.",
             symbol: "waveform"),
        Item(title: "Layouts, brought to life",
             detail: "Carousel is new; Mosaic, Portal, Hinge and Echo are redrawn, and Book opens on a title page.",
             symbol: "textformat"),
        Item(title: "Sixty-six action words",
             detail: "Rain ripples, a rocket takes off, a secret is written in invisible ink.",
             symbol: "sparkles"),
        Item(title: "A desktop player to flick through",
             detail: "It’s the album cover now: swipe up with two fingers for the next song.",
             symbol: "rectangle.stack"),
    ])

    var headline: String { "New in Lunalyr \(version)" }
}

/// Whether the card shows this launch. Pure, so tests give the versions.
enum WhatsNew {
    /// The notes' version whose card was closed (or skipped on a fresh
    /// install): the card stays in the panel until this reaches the notes.
    static let seenKey = "custom.whatsNew.seen"
    /// The notes' version the note under the menu bar was shown for, so it
    /// shows on the first launch only while the card stays.
    static let announcedKey = "custom.whatsNew.announced"

    enum Decision: Equatable {
        /// After updating to the notes' version, until the card is closed.
        case show
        /// Nothing to show, but remember these notes as seen (a fresh
        /// install, which has the welcome instead).
        case markSeen
        case nothing
    }

    /// - Parameters:
    ///   - hasOnboarded: read at launch, before the welcome runs: false on
    ///     a fresh install.
    ///   - seen: the notes' version last closed or skipped; nil before this
    ///     card existed (an update from 2.2.0 or earlier) and on a fresh install.
    ///   - running: the app's own version.
    static func decide(hasOnboarded: Bool, seen: String?, running: String, notes: String) -> Decision {
        // Notes for a version not reached yet (a build before the bump).
        guard compare(running, notes) != .orderedAscending else { return .nothing }
        if let seen, compare(seen, notes) != .orderedAscending { return .nothing }
        return hasOnboarded ? .show : .markSeen
    }

    /// "2.10.0" after "2.9.1"; missing parts count as 0.
    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func parts(_ text: String) -> [Int] {
            text.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(lhs), b = parts(rhs)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    /// The app's own version, "2.3.0".
    static var runningVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}

/// Whether the card is up, and the one place that marks the notes seen.
@MainActor
final class WhatsNewState: ObservableObject {
    static let shared = WhatsNewState(defaults: .standard)

    /// The card is at the top of the menu-bar panel.
    @Published private(set) var showsCard = false
    /// This launch is the first to show the card: the note under the menu
    /// bar says it is there.
    private(set) var announces = false
    let notes: WhatsNewNotes
    private let defaults: UserDefaults
    private let running: () -> String

    init(defaults: UserDefaults, notes: WhatsNewNotes = .current, running: @escaping () -> String = { WhatsNew.runningVersion }) {
        self.defaults = defaults
        self.notes = notes
        self.running = running
    }

    /// Notes only for this version or older are offered in About.
    var notesApply: Bool { WhatsNew.compare(running(), notes.version) != .orderedAscending }

    /// At launch, before the welcome. Returns whether the card is up. The
    /// card stays, launch after launch, until it is closed, so it isn't
    /// missed when the panel isn't opened; the note under the menu bar
    /// comes with the first of those launches only.
    @discardableResult
    func launched(hasOnboarded: Bool, announces mayAnnounce: Bool = true) -> Bool {
        let seen = defaults.string(forKey: WhatsNew.seenKey)
        announces = false
        switch WhatsNew.decide(hasOnboarded: hasOnboarded, seen: seen, running: running(), notes: notes.version) {
        case .show:
            showsCard = true
            let announced = defaults.string(forKey: WhatsNew.announcedKey)
            announces = mayAnnounce
                && (announced.map { WhatsNew.compare($0, notes.version) == .orderedAscending } ?? true)
            if announces { defaults.set(notes.version, forKey: WhatsNew.announcedKey) }
        case .markSeen:
            markSeen()
        case .nothing:
            break
        }
        return showsCard
    }

    /// The card's close button.
    func close() {
        showsCard = false
        markSeen()
    }

    /// For the snapshots: the card up without a launch.
    func showForPreview() { showsCard = true }

    private func markSeen() {
        defaults.set(notes.version, forKey: WhatsNew.seenKey)
    }

    /// The note under the menu bar on the first launch that shows the card.
    static func launchNote(_ notes: WhatsNewNotes) -> String {
        "Lunalyr \(notes.version) is here. See what’s new in the menu bar."
    }

    /// Called from the app delegate. `announces` false keeps the note under
    /// the menu bar back (onboarding is showing after the update instead);
    /// the card still shows, and the note waits for a later launch.
    static func appLaunched(hasOnboarded: Bool, announces: Bool = true) {
        let state = WhatsNewState.shared
        guard announces else {
            state.launched(hasOnboarded: hasOnboarded, announces: false)
            return
        }
        guard state.launched(hasOnboarded: hasOnboarded), state.announces else { return }
        // A moment after launch, so the menu bar has settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            ActionHUD.shared.show(launchNote(state.notes), symbol: "sparkles")
        }
    }
}

// MARK: - Which state

private struct WhatsNewKey: EnvironmentKey {
    static let defaultValue: WhatsNewState? = nil
}

extension EnvironmentValues {
    /// The What's new state the panel shows; nil reads the app's own.
    var lunalyrWhatsNew: WhatsNewState? {
        get { self[WhatsNewKey.self] }
        set { self[WhatsNewKey.self] = newValue }
    }
}

// MARK: - The card

/// The notes' items: a glyph, the feature's name and a line about it.
/// In the menu-bar panel (`compact`) each item is its name alone, the line
/// about it in its tooltip and to VoiceOver, so the card stays small.
struct WhatsNewList: View {
    let notes: WhatsNewNotes
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            ForEach(notes.items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.studio(.accentText))
                        .frame(width: MenuPanelStatus<EmptyView>.glyphWidth)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 12.5, weight: compact ? .regular : .semibold))
                            .foregroundStyle(Color.studio(.ink))
                            .lineLimit(1)
                        if !compact {
                            Text(item.detail)
                                .font(LunalyrDesign.Studio.TypeScale.caption)
                                .foregroundStyle(Color.menuPanel(.secondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .help(compact ? item.detail : "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.title). \(item.detail)")
            }
        }
    }
}

/// The card at the top of the menu-bar panel: the headline, a close
/// button, the items.
struct MenuBarWhatsNewCard: View {
    @ObservedObject var state: WhatsNewState

    var body: some View {
        if state.showsCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.studio(.accentText))
                        .frame(width: MenuPanelStatus<EmptyView>.glyphWidth)
                        .accessibilityHidden(true)
                    Text(state.notes.headline)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.studio(.ink))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 6)
                    Button {
                        state.close()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.menuPanelMini)
                    .help("Close. About Lunalyr keeps this list.")
                    .accessibilityLabel("Close what’s new")
                }
                WhatsNewList(notes: state.notes, compact: true)
                    .padding(.leading, 2)
            }
            .padding(.horizontal, MenuPanel.inset - 4)
            .padding(.top, 6)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(state.notes.headline)
        }
    }
}

/// "What's New in 2.4.0" under the version in About, showing the list in a
/// popover. Only once the app has reached the notes' version.
struct AboutWhatsNewLink: View {
    @Environment(\.lunalyrWhatsNew) private var injected
    @State private var showing = false

    var body: some View {
        let state = injected ?? .shared
        if state.notesApply {
            Button("What’s New in \(state.notes.version)") { showing = true }
                .buttonStyle(.plain)
                .font(LunalyrDesign.Studio.TypeScale.row)
                .foregroundStyle(Color.studio(.accentText))
                .help("The new things in this version")
                .popover(isPresented: $showing, arrowEdge: .bottom) { WhatsNewPopover(notes: state.notes) }
        }
    }
}

/// The list as About's popover shows it.
struct WhatsNewPopover: View {
    let notes: WhatsNewNotes

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(notes.headline)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.studio(.ink))
                .accessibilityAddTraits(.isHeader)
            WhatsNewList(notes: notes)
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }
}

/// The card and the separator under it, in the menu-bar panel; nothing
/// while the card is closed, or while a newer update is waiting (its row
/// comes first, and the two together would crowd the panel; About keeps
/// the list).
struct WhatsNewSlot: View {
    @ObservedObject var state: WhatsNewState
    @Model(\.updates) private var updates

    var body: some View {
        if state.showsCard, !updates.badge.showsBadge {
            MenuBarWhatsNewCard(state: state)
                .focusSection()
                .transition(.opacity)
            MenuPanelSeparator()
        }
    }
}
