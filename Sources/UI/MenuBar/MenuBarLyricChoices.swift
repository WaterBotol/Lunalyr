import SwiftUI

// MARK: - "Wrong lyrics?" in the menu-bar panel
//
// Where the panel says where the lyrics came from (the lyric sheet's
// "From LRCLIB · Word by word"), a "Wrong lyrics?" menu lists the other
// lyrics the lookup found for this song and uses the one picked, saved for
// this recording, exactly as Settings › Timing & sources › Find lyrics'
// "Use for This Song" does (`LyricsViewModel.select`). The same menu is on
// the line being sung's context menu. Only while the song has lyrics showing.

/// The lyrics found for the playing song, as the menu lists them. A value,
/// so a view can be drawn from a fixed one (the snapshots).
struct LyricChoices: Equatable {
    struct Choice: Equatable, Identifiable {
        /// The source's id (`LyricCandidate.id`).
        let id: String
        /// "LRCLIB · Line by line".
        let title: String
        /// The title and artist the source matched.
        let detail: String
        /// The lyrics showing now.
        let isCurrent: Bool
        /// Why it failed the recording check, for a close match not used.
        var reason: String?
    }

    var choices: [Choice] = []
    var closeMatches: [Choice] = []
    /// A choice is saved for this recording ("Return to Automatic").
    var pinned = false
    /// A lookup is still running.
    var searching = false
    /// The lyrics showing, when they are not among `choices`: saved for this
    /// recording, with no source asked yet.
    var showing: String?

    static let none = LyricChoices()

    /// How many lyrics other than the ones showing can be picked.
    var otherCount: Int { choices.filter { !$0.isCurrent }.count + closeMatches.count }

    static func choice(_ candidate: LyricCandidate, showing: String?, reason: String? = nil) -> Choice {
        let provenance = candidate.provenance
        var detail = [candidate.title, candidate.artist].filter { !$0.isEmpty }.joined(separator: " · ")
        if let duration = candidate.duration, duration > 0 { detail += " · " + LyricQuery.clock(duration) }
        return Choice(id: candidate.id, title: "\(candidate.source.title) · \(provenance.precision)", detail: detail,
                      isCurrent: reason == nil && provenance.source == showing, reason: reason)
    }

    /// The candidates in the lookup's order, the ones showing marked.
    static func make(candidates: [LyricCandidate], nearMisses: [LyricRejection], showing: String?, precision: String? = nil,
                     pinned: Bool, searching: Bool) -> LyricChoices {
        let choices = candidates.map { choice($0, showing: showing) }
        let listed = choices.contains(where: \.isCurrent)
        return LyricChoices(choices: choices,
                            closeMatches: nearMisses.map { choice($0.candidate, showing: showing, reason: $0.reason) },
                            pinned: pinned, searching: searching,
                            showing: listed ? nil : showing.map { source in precision.map { "\(source) · \($0)" } ?? source })
    }

    @MainActor
    static func live(_ models: LunalyrModels) -> LyricChoices {
        let model = models.lyrics
        guard models.nowPlaying.current != nil else { return .none }
        return make(candidates: model.candidates, nearMisses: model.nearMisses, showing: model.provenance?.source,
                    precision: model.provenance?.precision, pinned: model.pinnedMatch,
                    searching: model.isLoading || model.isRefining || model.isFindingOthers)
    }

    // MARK: Actions, on the app's lyric view model

    /// Uses the lyrics `id` found for this song, saved for this recording.
    @MainActor
    static func use(_ id: String, models: LunalyrModels) {
        let model = models.lyrics
        if let candidate = model.candidates.first(where: { $0.id == id }) {
            model.select(candidate)
        } else if let miss = model.nearMisses.first(where: { $0.id == id }) {
            model.select(miss.candidate)
        }
    }

    /// Asks every enabled source again for the playing song, as Settings'
    /// Search does with the song's own title and artist.
    @MainActor
    static func searchAgain(models: LunalyrModels) {
        models.lyrics.refresh(force: true)
    }

    @MainActor
    static func returnToAutomatic(models: LunalyrModels) {
        models.lyrics.forgetSelection()
    }
}

// MARK: - Which choices

private struct LyricChoicesSourceKey: EnvironmentKey {
    static let defaultValue: (@MainActor (LunalyrModels) -> LyricChoices)? = nil
}

extension EnvironmentValues {
    /// Where the menu's lyrics come from. Nil: the app's own lookup
    /// (`LyricChoices.live`); the snapshots give fixed ones.
    var lunalyrLyricChoices: (@MainActor (LunalyrModels) -> LyricChoices)? {
        get { self[LyricChoicesSourceKey.self] }
        set { self[LyricChoicesSourceKey.self] = newValue }
    }
}

// MARK: - Views

/// The menu's items, for the button and for the line's context menu.
struct WrongLyricsMenuItems: View {
    let choices: LyricChoices
    let models: LunalyrModels

    var body: some View {
        if choices.choices.isEmpty && choices.closeMatches.isEmpty {
            Text(choices.searching ? "Still looking…" : "No other lyrics found yet")
        }
        if !choices.choices.isEmpty {
            Section("Lyrics found for this song") {
                ForEach(choices.choices) { choice in item(choice) }
            }
        }
        if !choices.closeMatches.isEmpty {
            Section("Close matches not used") {
                ForEach(choices.closeMatches) { choice in item(choice) }
            }
        }
        Divider()
        Button("Search Every Source Again") { LyricChoices.searchAgain(models: models) }
        if choices.pinned {
            Button("Return to Automatic") { LyricChoices.returnToAutomatic(models: models) }
        }
        Button("Find Lyrics in Settings…") { models.navigation.openSettings(.timing) }
    }

    @ViewBuilder private func item(_ choice: LyricChoices.Choice) -> some View {
        Button {
            LyricChoices.use(choice.id, models: models)
        } label: {
            if choice.isCurrent {
                Label(choice.title, systemImage: "checkmark")
            } else {
                Text(choice.title)
            }
            Text(choice.reason.map { "\(choice.detail) — \($0)" } ?? choice.detail)
        }
        .disabled(choice.isCurrent)
        .accessibilityLabel(choice.isCurrent ? "\(choice.title), showing now" : "Use \(choice.title)")
    }
}

/// "Wrong lyrics?" as a small menu button.
struct MenuBarWrongLyricsMenu: View {
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lunalyrLyricChoices) private var injected
    @Model(\.lyrics) private var lyrics

    var body: some View {
        let models = models.resolved
        let choices = (injected ?? LyricChoices.live)(models)
        Menu {
            WrongLyricsMenuItems(choices: choices, models: models)
        } label: {
            Text("Wrong lyrics?")
                .font(.system(size: 11.5))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .tint(Color.studio(.accentText))
        .help(choices.otherCount > 0
              ? "Pick other lyrics found for this song"
              : "Search again, or find lyrics in Settings")
        .accessibilityLabel("Wrong lyrics?")
        .accessibilityHint("Lists other lyrics found for this song")
    }
}

/// The same items on the line being sung's context menu, while it shows lyrics.
struct WrongLyricsContextMenu: ViewModifier {
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lunalyrLyricChoices) private var injected
    @Model(\.extras) private var extras
    @Model(\.lyrics) private var lyrics

    func body(content: Content) -> some View {
        let models = models.resolved
        content.contextMenu {
            if extras.lyricsVisible, models.nowPlaying.current != nil, lyrics.provenance != nil || injected != nil {
                WrongLyricsMenuItems(choices: (injected ?? LyricChoices.live)(models), models: models)
            }
        }
    }
}
