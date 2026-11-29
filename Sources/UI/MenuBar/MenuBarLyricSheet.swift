import SwiftUI

// MARK: - The lyric sheet in the menu-bar panel
//
// Every line of the song, the one being sung marked; a click plays from that
// line. Collapsed by default: a small button at the end of the song's
// progress row opens it under the line being sung, and only while the song
// has timed lyrics that may be shown (never while they are hidden, by the
// person or for a mirrored display). It is also the way to read the whole
// song with the keyboard and VoiceOver, as the wallpaper is hidden from
// assistive technology. Seeking goes through the player's own seek
// (`NowPlayingMonitor.seek(to:)`), the one the desktop scrubber uses.

/// The song's lines as the sheet lists them. A value, so a view can be drawn
/// from a fixed one (the snapshots), like `LyricNow`.
struct LyricSheet: Equatable {
    struct Line: Equatable, Identifiable {
        /// The line's index in the lyrics, so a line sung twice stays two rows.
        let index: Int
        let text: String
        /// Where the line starts, in lyric time (the lyrics' own clock).
        let start: Double
        var id: Int { index }
    }

    var lines: [Line] = []
    /// The index of the line being sung, when it is in `lines`.
    var current: Int?
    /// "LRCLIB · Word by word".
    var source: String?

    static let empty = LyricSheet()

    var isEmpty: Bool { lines.isEmpty }

    /// From the app's lyric view model and the playback clock, with readings
    /// shown in place of the lyrics as the panel's line shows them.
    /// Instrumental breaks and production credits are left out.
    @MainActor
    static func live(_ models: LunalyrModels) -> LyricSheet {
        let model = models.lyrics
        guard models.nowPlaying.current != nil, !model.lines.isEmpty else { return .empty }
        let replace = models.readings.display == .replace
        var lines: [Line] = []
        for (index, line) in model.lines.enumerated() where !line.isInstrumental && line.credit != true {
            let words = replace ? model.romanized[index] : nil
            let raw = words.map { $0.map(\.text).joined(separator: " ") } ?? line.text
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            lines.append(Line(index: index, text: text, start: line.start))
        }
        let time = models.nowPlaying.playbackTime() + models.settings.lyricOffset + models.songOffset
        let active = model.activeLineIndex(at: time)
        let current = active.flatMap { index in lines.contains { $0.index == index } ? index : nil }
        let source = model.provenance.map { [$0.source, $0.precision].joined(separator: " · ") }
        return LyricSheet(lines: lines, current: current, source: source)
    }

    /// The player position that shows `line` starting: lyric time less the
    /// global and per-song offsets (positive offsets show lyrics earlier,
    /// `LyricNow.live`), never before the song's start.
    static func playerTime(forLineStart start: Double, lyricOffset: Double, songOffset: Double) -> Double {
        var time = start
        time -= lyricOffset
        time -= songOffset
        return max(0, time)
    }

    /// Plays from `line` through the player's own seek.
    @MainActor
    static func play(from line: Line, models: LunalyrModels) {
        let time = playerTime(forLineStart: line.start, lyricOffset: models.settings.lyricOffset,
                              songOffset: models.songOffset)
        models.nowPlaying.seek(to: time)
    }
}

// MARK: - Which sheet

private struct LyricSheetSourceKey: EnvironmentKey {
    static let defaultValue: (@MainActor (LunalyrModels) -> LyricSheet)? = nil
}

private struct LyricSheetOpenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Where the sheet's lines come from. Nil: the app's own lyrics
    /// (`LyricSheet.live`); the snapshots give fixed ones, as the lyric
    /// view model is the app's shared one.
    var lunalyrLyricSheet: (@MainActor (LunalyrModels) -> LyricSheet)? {
        get { self[LyricSheetSourceKey.self] }
        set { self[LyricSheetSourceKey.self] = newValue }
    }

    /// Draws the panel with the sheet open (the snapshots); in the app it
    /// opens only from its button.
    var lunalyrLyricSheetOpen: Bool {
        get { self[LyricSheetOpenKey.self] }
        set { self[LyricSheetOpenKey.self] = newValue }
    }
}

// MARK: - Views

/// The button at the end of the progress row that opens and closes the
/// sheet. Takes no room while there is nothing to list.
/// Opens the chat screen's window (Up next as conversations, the song
/// playing with its video, the lyrics as a text thread). A small button
/// beside the transport, so the panel keeps its height and it is there
/// with nothing playing too.
struct MenuBarChatScreenButton: View {
    static let label = "Chat screen"

    var body: some View {
        Button {
            DispatchQueue.main.async { ChatScreenWindowController.shared.show() }
        } label: {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.menuPanel(.secondary))
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open the chat screen: Up next, the song playing with its video, and the lyrics as a text thread")
        .accessibilityLabel(Self.label)
        .accessibilityHint("Opens a window")
    }
}

struct MenuBarLyricSheetToggle: View {
    @Binding var isOpen: Bool
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lunalyrLyricSheet) private var injected
    @Model(\.lyrics) private var lyrics
    @Model(\.extras) private var extras
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let models = models.resolved
        let available = extras.lyricsVisible && !(injected ?? LyricSheet.live)(models).isEmpty
        if available {
            Button {
                withAnimation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion)) {
                    isOpen.toggle()
                }
            } label: {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOpen ? Color.studio(.accentText) : Color.menuPanel(.secondary))
                    .frame(width: 22, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isOpen ? Color.studio(.accent).opacity(0.16) : Color.clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Hide the lyric sheet" : "Show every line of this song; click one to play from there")
            .accessibilityLabel("Lyric sheet")
            .accessibilityValue(isOpen ? "Shown" : "Hidden")
            .accessibilityHint("Lists every line of this song")
        }
    }
}

/// The sheet itself, under the line being sung: where the lyrics came from,
/// then the lines in a fixed-height list that keeps the line being sung in
/// view.
struct MenuBarLyricSheet: View {
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lunalyrLyricSheet) private var injected
    @Model(\.nowPlaying) private var playing
    /// Observed so new lyrics show at once.
    @Model(\.lyrics) private var lyrics
    @Model(\.extras) private var extras
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The list's height: about nine lines, so the panel grows by one
    /// known amount however long the song is.
    static let listHeight: CGFloat = 188

    var body: some View {
        if extras.lyricsVisible {
            let models = models.resolved
            TimelineView(.periodic(from: .now, by: playing.isPlaying ? 0.5 : 30)) { _ in
                let sheet = (injected ?? LyricSheet.live)(models)
                if !sheet.isEmpty { content(sheet, models: models) }
            }
        }
    }

    private func content(_ sheet: LyricSheet, models: LunalyrModels) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MenuBarLyricSheetHeader(source: sheet.source)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(sheet.lines) { line in
                            row(line, current: line.index == sheet.current, models: models)
                                .id(line.index)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: Self.listHeight)
                .scrollIndicators(.automatic)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.menuPanel(.fill).opacity(0.6)))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .onAppear { if let current = sheet.current { reader.scrollTo(current, anchor: .center) } }
                .onChange(of: sheet.current) { _, current in
                    guard let current else { return }
                    withAnimation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion)) {
                        reader.scrollTo(current, anchor: .center)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Lyric sheet")
        }
        .transition(.opacity)
    }

    private func row(_ line: LyricSheet.Line, current: Bool, models: LunalyrModels) -> some View {
        Button {
            LyricSheet.play(from: line, models: models)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Capsule()
                    .fill(current ? Color.studio(.accent) : Color.clear)
                    .frame(width: 3, height: 12)
                    .accessibilityHidden(true)
                Text(line.text)
                    .font(.system(size: 12.5, weight: current ? .semibold : .regular))
                    .foregroundStyle(current ? Color.studio(.ink) : Color.menuPanel(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuBarLyricSheetRowStyle())
        .help("Play from this line")
        .accessibilityLabel(line.text)
        .accessibilityHint("Plays from this line")
        .accessibilityAddTraits(current ? [.isSelected] : [])
    }
}

/// "From LRCLIB · Word by word" over the list.
struct MenuBarLyricSheetHeader: View {
    let source: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(source.map { "From \($0)" } ?? "Lyrics")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.menuPanel(.secondary))
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel(source.map { "Lyrics from \($0)" } ?? "Lyrics")
            Spacer(minLength: 6)
            // Other lyrics found for this song (MenuBarLyricChoices.swift).
            MenuBarWrongLyricsMenu()
        }
    }
}

/// A row's hover and press: a faint fill, as menu rows have.
struct MenuBarLyricSheetRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuBarLyricSheetRowBody(configuration: configuration)
    }
}

private struct MenuBarLyricSheetRowBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.studio(.ink).opacity(configuration.isPressed ? 0.12 : hovering ? 0.06 : 0)))
            .onHover { hovering = $0 }
    }
}
