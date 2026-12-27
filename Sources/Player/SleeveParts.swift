import AppKit
import SwiftUI

private typealias P = LunalyrDesign.Player

// The pieces of the desktop player's card: what the cover melts into, the
// note over it, and the search and queue that open in it.
// `DesktopPlayerView` lays them out.

// MARK: - Card

/// Behind the cover and past its foot: the same artwork, drawn out to the
/// card's height and blurred until only its colours are left, deepened with the
/// album's dark shade so white type reads on any cover. With search or the
/// queue open (`open`), all of it is deep. Without artwork, a plain dusk.
struct PlayerBackdrop: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    let open: Bool
    var moving = false

    var body: some View {
        let width = DesktopPlayerView.width, height = DesktopPlayerView.height
        ZStack {
            palette.deepColor
            if let artwork {
                Image(nsImage: artwork).resizable()
                    .frame(width: width, height: height)
                    .blur(radius: 34, opaque: true)
                    .saturation(1.25)
                PlayerGround(artwork: artwork, palette: palette, moving: moving && open).opacity(open ? P.Fill.list : 0)
            } else {
                LinearGradient(colors: [palette.accentColor.opacity(0.30), .clear], startPoint: .top, endPoint: .bottom)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The ground the song is written on (`PlayerGround`): none over the picture, deep at the foot
/// of the card, over the cover and what it melts into alike, so where one
/// ends can't be seen.
struct PlayerFoot: View {
    let artwork: NSImage?
    let palette: ArtworkPalette
    var moving = false

    var body: some View {
        PlayerGround(artwork: artwork, palette: palette, moving: moving)
            .mask {
                LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.34),
                                       .init(color: .black.opacity(0.06), location: 0.42),
                                       .init(color: .black.opacity(0.24), location: 0.50),
                                       .init(color: .black.opacity(0.56), location: 0.60),
                                       .init(color: .black.opacity(0.80), location: 0.67),
                                       .init(color: .black.opacity(P.Fill.foot), location: 0.73),
                                       .init(color: .black.opacity(0.95), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: DesktopPlayerView.width, height: DesktopPlayerView.height)
            .allowsHitTesting(false)
    }
}

/// The cover's own melt into the colours under it, or (`whole` false) none.
struct PlayerCoverMelt: View {
    let whole: Bool

    var body: some View {
        LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: whole ? 0.52 : 1),
                               .init(color: .white.opacity(whole ? 0.55 : 1), location: whole ? 0.74 : 1),
                               .init(color: .white.opacity(whole ? 0 : 1), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// A short note over the card about the song just picked: that it plays
/// alone and why, or that it could not be played. Long enough to read.
struct PlayerNoteToast: View {
    let note: String?
    /// Bumped when the note should show (once per note).
    let trigger: Int
    /// Previews: shown whenever there is a note.
    var alwaysShown = false
    /// Reads the note to VoiceOver: once for all displays
    /// (`DesktopPlayerModel.speak`), as each draws this toast.
    var announce: (String) -> Void = { _ in }
    @Environment(\.playerLook) private var look
    @State private var shown = false
    @State private var shownFor = 0

    /// Long enough to read the note: 2.5 s for a short one, up to 7 s.
    nonisolated static func noteSeconds(_ note: String?) -> Double {
        min(7, max(2.5, Double(note?.count ?? 0) / 14))
    }

    var body: some View {
        ZStack {
            if let note, shown || alwaysShown {
                Text(note).font(P.TypeScale.note).foregroundStyle(P.Ink.primary.color(look))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .playerCapsule(look)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(shown ? P.Motion.feedback : P.Motion.feedbackOut, value: shown)
        .allowsHitTesting(false)
        .onChange(of: trigger) { _, trigger in
            shown = true
            shownFor = trigger
            // The capsule isn't in VoiceOver's way; its words are read out
            // (22 Nov #15), once however many displays show it (review 2, #3).
            if let note, !alwaysShown { announce(note) }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Self.noteSeconds(note) * 1_000_000_000))
                // A newer note keeps its own time on screen.
                if shownFor == trigger { shown = false }
            }
        }
    }
}

/// The small × that closes the search or the queue (Esc does too).
struct PaneCloseButton: View {
    let label: String
    let action: () -> Void
    @Environment(\.playerLook) private var look

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(P.Glyph.icon)
                .frame(width: P.Glyph.button, height: P.Glyph.button)
                .contentShape(Rectangle())
        }
        .buttonStyle(TransportButtonStyle())
        .foregroundStyle(P.Ink.secondary.color(look))
        .help("\(label) (Esc)")
        .accessibilityLabel(label)
    }
}

// MARK: - Search

/// Which player the search talks to, as a segmented capsule. It only
/// steers the search: the transport and the queue follow what is playing.
struct PlayerPicker: View {
    let kinds: [PlayerKind]
    let selected: PlayerKind
    let onSelect: (PlayerKind) -> Void
    @Environment(\.playerLook) private var look

    var body: some View {
        HStack(spacing: 2) {
            ForEach(kinds) { kind in
                let on = kind == selected
                Button { onSelect(kind) } label: {
                    HStack(spacing: 5) {
                        Circle().fill(kind.tint).frame(width: 6, height: 6)
                        Text(kind.shortName).font(P.TypeScale.label).lineLimit(1)
                    }
                    .foregroundStyle(on ? Color.black : P.Ink.secondary.color(look))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(on ? Color.white : .clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(kind.isBrowser ? "Search \(kind.shortName) in \(kind.shortBrowserName)" : "Search and play in \(kind.shortName)")
                .accessibilityLabel("Search \(kind.shortName)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(P.Fill.well)))
        .overlay(Capsule().strokeBorder(P.Line.hairline(look), lineWidth: P.Line.width))
        .fixedSize()
        .animation(P.Motion.feedback, value: selected)
    }
}

/// The search box: a magnifier, the text, a clear button; a white rim while
/// it has the keyboard. Return plays the selected result.
struct PlayerSearchField: View {
    @Binding var query: String
    var focused: FocusState<Bool>.Binding
    let player: PlayerKind
    /// Drawn as having the keyboard (a preview says so itself).
    let shownFocused: Bool
    let onSubmit: () -> Void
    @Environment(\.playerPreview) private var preview
    @Environment(\.playerLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: P.Radius.control, style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(P.Glyph.icon).foregroundStyle(P.Ink.tertiary.color(look))
            if preview != nil {
                HStack(spacing: 1) {
                    Text(query.isEmpty ? "Search \(player.shortName)" : query).font(P.TypeScale.field)
                        .foregroundStyle((query.isEmpty ? P.Ink.tertiary : P.Ink.primary).color(look))
                    if shownFocused { Rectangle().fill(.white).frame(width: 1.5, height: 17) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Search \(player.shortName)", text: $query)
                    .textFieldStyle(.plain).font(P.TypeScale.field)
                    .focused(focused)
                    .onSubmit(onSubmit)
            }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(P.Ink.tertiary.color(look))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(shape.fill(Color.black.opacity(P.Fill.well)))
        .overlay(shape.strokeBorder(shownFocused ? P.Line.focus(look) : P.Line.hairline(look),
                                    lineWidth: shownFocused ? P.Line.focusWidth : P.Line.width))
        .animation(P.Motion.feedback, value: shownFocused)
    }
}

/// The search results; the selected one (↑ ↓) is lit and plays on Return.
struct PlayerResultsList: View {
    let results: [PlayerSearchResult]
    let status: DesktopPlayerModel.Status
    let selection: Int
    let player: PlayerKind
    /// Reads a search's outcome to VoiceOver: once for all displays
    /// (`DesktopPlayerModel.speak`), as each draws this list.
    var announce: (String) -> Void = { _ in }
    let onPlay: (PlayerSearchResult) -> Void
    @Environment(\.playerPreview) private var preview
    @Environment(\.playerMaskRender) private var maskRender
    @Environment(\.playerLook) private var look

    var body: some View {
        if maskRender {
            Color.clear
        } else if preview != nil {
            VStack(alignment: .leading, spacing: 2) { rows }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) { rows }
                }
                .scrollIndicators(.never)
                .onChange(of: selection) { _, index in
                    guard results.indices.contains(index) else { return }
                    proxy.scrollTo(results[index].id)
                }
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        statusLine
            .onChange(of: status) { _, status in
                if preview == nil, let text = Self.announcement(for: status) { announce(text) }
            }
        ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
            row(result, selected: index == selection).id(result.id)
        }
    }

    /// A search's outcome ("No results", "Couldn't search…") is read out,
    /// as the line appears without VoiceOver noticing (22 Nov #15).
    nonisolated static func announcement(for status: DesktopPlayerModel.Status) -> String? {
        if case .message(let text) = status, !text.isEmpty { return text }
        return nil
    }

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .searching: Text("Searching\u{2026}").font(P.TypeScale.meta).foregroundStyle(P.Ink.tertiary.color(look)).padding(8)
        case .message(let text): Text(text).font(P.TypeScale.meta).foregroundStyle(P.Ink.secondary.color(look)).padding(8)
                .fixedSize(horizontal: false, vertical: true)
        case .idle: EmptyView()
        }
    }

    private func row(_ result: PlayerSearchResult, selected: Bool) -> some View {
        Button { onPlay(result) } label: {
            HStack(spacing: 10) {
                Group {
                    if let image = preview?.covers[result.id] {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else if preview != nil {
                        Color.white.opacity(P.Fill.placeholder)
                    } else {
                        RemoteCover(url: result.artworkURL, symbol: result.kind == .album ? "square.stack" : "music.note",
                                    lookup: result.artworkURL == nil && player == .appleMusic ? PlayerFaces.Song(title: result.title, artist: result.artist, album: result.album).track : nil,
                                    persistentID: { if case .libraryTrack(let id) = result.target { return id } else { return nil } }())
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: P.Radius.thumb, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(result.title).font(P.TypeScale.rowTitle).lineLimit(1)
                    Text(subtitle(result)).font(P.TypeScale.rowSubtitle)
                        .foregroundStyle(P.Ink.secondary.color(look)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let tag = tag(result) {
                    Text(tag).font(P.TypeScale.tag)
                        .foregroundStyle(P.Ink.tertiary.color(look))
                }
                if selected {
                    Image(systemName: "return").font(P.TypeScale.tag)
                        .foregroundStyle(P.Ink.secondary.color(look))
                        .frame(width: 22, height: 18)
                        .accessibilityHidden(true)
                }
            }
            .padding(6).contentShape(Rectangle())
            .background(selected ? Color.white.opacity(P.Fill.selected) : Color.clear,
                        in: RoundedRectangle(cornerRadius: P.Radius.row, style: .continuous))
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityHint(selected ? "Selected. Return plays it" : "")
    }

    private func tag(_ result: PlayerSearchResult) -> String? {
        if result.inLibrary { return "Library" }
        return result.kind == .album ? "Album" : nil
    }

    private func subtitle(_ result: PlayerSearchResult) -> String {
        if result.kind == .album || result.album.isEmpty || result.album == result.title { return result.artist }
        return "\(result.artist) \u{00B7} \(result.album)"
    }
}

// MARK: - Queue

/// The queue as a list: songs that played (faded), the one playing (lit),
/// and what comes next, each a click away. Opens on the song playing.
struct PlayerQueueList: View {
    let items: [PlayerQueueItem]
    /// The row a Next press moved to, shown as current until the player answers.
    var optimisticCurrent: String?
    let isPlaying: Bool
    /// The playing song's cover, for its row when the library has no id for it.
    var artwork: NSImage?
    /// Under the list: why there is nothing more (Spotify shares only the song playing).
    var footnote: String?
    let onTap: (PlayerQueueItem) -> Void
    @Environment(\.playerPreview) private var preview
    @Environment(\.playerMaskRender) private var maskRender
    @Environment(\.playerLook) private var look

    private var currentID: String? {
        if let optimisticCurrent, items.contains(where: { $0.id == optimisticCurrent }) { return optimisticCurrent }
        return items.first(where: \.isCurrent)?.id
    }

    var body: some View {
        if maskRender {
            Color.clear
        } else if preview != nil {
            VStack(alignment: .leading, spacing: 2) { rows }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) { rows }
                }
                .scrollIndicators(.never)
                .task(id: currentID) {
                    // Laid out lazily: give it a moment before scrolling to the song playing.
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    guard !Task.isCancelled, let currentID else { return }
                    withAnimation(look.reduceMotion ? nil : LunalyrDesign.Motion.standard) {
                        proxy.scrollTo(currentID, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        let current = currentID.flatMap { id in items.firstIndex { $0.id == id } }
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            if index == 0, let current, current > 0 { section("Earlier") }
            if let current, index == current + 1 { section("Up next") }
            row(item, place: current.map { index < $0 ? .earlier : index == $0 ? .now : .next } ?? .next)
                .id(item.id)
        }
        if let footnote {
            Text(footnote).font(P.TypeScale.rowSubtitle).foregroundStyle(P.Ink.tertiary.color(look))
                .padding(.horizontal, 6).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private enum Place { case earlier, now, next }

    private func section(_ title: String) -> some View {
        Text(title).font(P.TypeScale.tag)
            .foregroundStyle(P.Ink.tertiary.color(look))
            .padding(.top, 4).padding(.horizontal, 6)
            .accessibilityAddTraits(.isHeader)
    }

    /// An earlier row recedes without dropping its words below 4.5:1: the
    /// cover dims to 55 % (75 % under Increase Contrast) and the title and
    /// artist take tertiary ink, the lowest text level (22 Nov #10). Dimming
    /// the whole row to 55 % left the artist at 3.4:1.
    nonisolated static func earlierCoverOpacity(increaseContrast: Bool) -> Double { increaseContrast ? 0.75 : 0.55 }
    nonisolated static func titleInk(earlier: Bool) -> LunalyrDesign.Player.Ink { earlier ? .tertiary : .primary }
    nonisolated static func artistInk(earlier: Bool) -> LunalyrDesign.Player.Ink { earlier ? .tertiary : .secondary }

    private func row(_ item: PlayerQueueItem, place: Place) -> some View {
        let current = place == .now, earlier = place == .earlier
        return Button { onTap(item) } label: {
            HStack(spacing: 10) {
                cover(item)
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: P.Radius.thumb, style: .continuous))
                    .opacity(earlier ? Self.earlierCoverOpacity(increaseContrast: look.increaseContrast) : 1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(P.TypeScale.rowTitle).lineLimit(1)
                        .foregroundStyle(Self.titleInk(earlier: earlier).color(look))
                    Text(item.artist).font(P.TypeScale.rowSubtitle)
                        .foregroundStyle(Self.artistInk(earlier: earlier).color(look)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if current {
                    Image(systemName: isPlaying ? "waveform" : "pause.fill").font(P.TypeScale.tag)
                } else if item.index > 0 {
                    Text("\(item.index)").font(P.TypeScale.time).foregroundStyle(P.Ink.tertiary.color(look))
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .contentShape(Rectangle())
            .background(current ? Color.white.opacity(P.Fill.selected) : Color.clear,
                        in: RoundedRectangle(cornerRadius: P.Radius.row, style: .continuous))
        }
        .buttonStyle(RowButtonStyle())
        .disabled(!item.isPlayable)
        .opacity(item.isPlayable ? 1 : 0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.artist.isEmpty ? item.title : "\(item.title) by \(item.artist)")
        .accessibilityHint(current ? "Now playing" : place == .earlier ? "Played earlier" : "Up next")
        .accessibilityAddTraits(.isButton)
        // (An element of its own loses the button's press.)
        .accessibilityAction { onTap(item) }
        .accessibilityAction(named: current ? (isPlaying ? "Pause" : "Play") : "Play") { onTap(item) }
    }

    @ViewBuilder
    private func cover(_ item: PlayerQueueItem) -> some View {
        if let image = preview?.covers[item.id] {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else if item.id == currentID, item.persistentID == nil, let artwork {
            Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
        } else if preview != nil {
            Color.white.opacity(P.Fill.placeholder)
        } else {
            RemoteCover(url: nil, symbol: "music.note", lookup: PlayerFaces.Song(item).track, persistentID: item.persistentID)
        }
    }
}
