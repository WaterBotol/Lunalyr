import AppKit
import SwiftUI

// MARK: - This song
//
// What can be wrong with one song's lyrics, and the button for it: they are
// late or early, they are the wrong ones, they need a translation. The lyrics
// are beside it, so a change is heard and seen at once.

@MainActor
struct SongPage: View {
    let open: (SettingsPage) -> Void
    @Environment(\.lunalyrModels) private var models
    @Model(\.nowPlaying) private var playing
    @Model(\.offsets) private var offsets
    @Model(\.lyrics) private var lyrics
    @Model(\.extras) private var extras
    @Model(\.readings) private var readings
    @ObservedObject private var taps = LyricTapSyncController.shared
    @State private var choosing = false
    @State private var message: String?

    private var query: LyricQuery? { models.resolved.currentQuery }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if AutomationStatusBanner.content(for: playing) != nil { AutomationStatusBanner() }
            HStack(alignment: .top, spacing: 14) {
                ScrollView {
                    VStack(spacing: 14) { timing; wrong; languages; keep; MoreInAdvanced(title: "Sources and more in Advanced") { open(.lyrics) }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4) }
                        .padding(.bottom, 24)
                }
                .scrollIndicators(.never)
                .frame(maxWidth: 430)
                SongLines(query: query)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 26)
        .frame(maxWidth: 1080, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.studio(.window))
        .sheet(isPresented: $choosing) { OtherLyricsSheet(openAll: { choosing = false; open(.lyrics) }) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ArtworkView(image: playing.currentTrackArtwork, placeholderSymbol: "music.note", size: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(playing.current?.title ?? "Nothing playing").font(.system(size: 20, weight: .bold)).foregroundStyle(Color.studio(.ink)).lineLimit(1)
                Text(byline).font(.system(size: 13)).foregroundStyle(Color.studio(.ink2)).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button { extras.copyLyricCard() } label: { Label("Make a lyric card", systemImage: "square.and.arrow.up") }
                .buttonStyle(SimpleButtonStyle()).disabled(playing.current == nil)
                .help("A picture or a clip of a few lines, to share")
        }
    }
    private var byline: String {
        guard let track = playing.current else { return "Play a song to fix its lyrics here." }
        let found = lyrics.isLoading ? "Looking for lyrics…" : lyrics.lines.isEmpty ? (lyrics.plainLines.isEmpty ? "No lyrics found" : "Lyrics without timing") : lyrics.provenance.map { "\($0.precision) from \($0.source)" } ?? "Timed lyrics"
        return [track.artist, found].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var timing: some View {
        SimpleCard {
            VStack(spacing: 11) {
                Text("Are the lyrics in time?").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    Button { models.resolved.nudgeSongOffset(by: SongOffsets.step) } label: { Label("They’re late", systemImage: "backward.fill") }
                        .help("Brings the lyrics in a little earlier")
                    Button { models.resolved.nudgeSongOffset(by: -SongOffsets.step) } label: { Label("They’re early", systemImage: "forward.fill") }
                        .help("Holds the lyrics back a little")
                }
                .buttonStyle(SimpleButtonStyle()).disabled(query == nil)
                let offset = query.map { offsets.offset(for: $0) } ?? 0
                HStack(spacing: 6) {
                    Text(Self.moved(offset)).foregroundStyle(Color.studio(.ink2)).contentTransition(.numericText(value: offset))
                    if offset != 0 { Button("Reset") { models.resolved.resetSongOffset() }.buttonStyle(.plain).foregroundStyle(Color.studio(.accentText)) }
                }
                .font(.system(size: 12)).frame(height: 16)
                HStack(spacing: 8) {
                    Button { taps.toggle() } label: { Label(taps.isListening ? "Stop" : "Tap along to fix it", systemImage: "hand.tap.fill") }
                        .buttonStyle(SimpleButtonStyle(main: true)).disabled(query == nil)
                    if taps.canUndo { Button("Undo") { taps.undo() }.buttonStyle(SimpleButtonStyle()) }
                }
                if taps.isListening { Text("Press any key each time a new line starts.").font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2)) }
            }
            .frame(maxWidth: .infinity).padding(16)
        }
    }
    /// "0.25 s earlier, for this song".
    static func moved(_ offset: Double) -> String {
        offset == 0 ? "As they came" : String(format: "%.2f s %@, for this song", abs(offset), offset > 0 ? "earlier" : "later")
    }

    private var wrong: some View {
        SimpleCard {
            SimpleRow(title: "Wrong lyrics?", note: others) { Button("Choose") { choosing = true }.buttonStyle(SimpleButtonStyle()).disabled(query == nil) }
            SimpleRow(title: "Use my own file", note: message ?? "LRC or TTML", last: !lyrics.pinnedMatch) { Button("Import…", action: importFile).buttonStyle(SimpleButtonStyle()).disabled(query == nil) }
            if lyrics.pinnedMatch {
                SimpleRow(title: "Using the ones you chose", last: true) { Button("Choose for me") { lyrics.forgetSelection() }.buttonStyle(SimpleButtonStyle()) }
            }
        }
    }
    private var others: String {
        let count = lyrics.candidates.count
        return query == nil ? "Other versions of the song playing" : count > 1 ? "\(count - 1) other \(count == 2 ? "version" : "versions") found" : "Search for others"
    }
    private func importFile() {
        switch InspectorImport.lyrics(title: "Import lyrics for the playing song") {
        case nil: return
        case .failure(let failure)?: message = failure.localizedDescription
        case .success(let text)?: message = lyrics.importLyrics(text) ? nil : lyrics.cacheMessage
        }
    }

    private var languages: some View {
        SimpleCard {
            SimpleSwitch(title: "Translation", note: "Under the lyrics, for songs in another language", isOn: $extras.showsTranslations)
            SimpleRow(title: "Romaji and other readings", note: "How to say Japanese, Korean and Chinese lyrics", last: true) {
                Toggle("Romaji and other readings", isOn: Binding(get: { readings.display != .off }, set: { readings.display = $0 ? .below : .off }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Color.studio(.accent))
            }
        }
    }

    private var keep: some View {
        SimpleCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Keep this look for").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.studio(.ink))
                KeepLook(titled: false)
            }
            .padding(14)
        }
    }
}

/// The song's lines, the one being sung lit. A click plays from there.
@MainActor
private struct SongLines: View {
    let query: LyricQuery?
    @Model(\.nowPlaying) private var playing
    @Model(\.lyrics) private var lyrics
    @Model(\.offsets) private var offsets
    @Model(\.settings) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunalyrRendersLiveContent) private var live

    var body: some View {
        SimpleCard {
            VStack(alignment: .leading, spacing: 0) {
                Text("Lyrics").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.ink)).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                if lyrics.lines.isEmpty {
                    ScrollView {
                        Text(lyrics.plainLines.isEmpty ? (playing.current == nil ? "The song’s lyrics show here." : lyrics.isLoading ? "Looking…" : "No lyrics for this song yet. Try Choose, or import a file.") : lyrics.plainLines.joined(separator: "\n"))
                            .font(.system(size: 13)).lineSpacing(6).foregroundStyle(Color.studio(.ink2)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 16)
                    }
                } else if live {
                    // Four times a second is plenty for which line it is.
                    TimelineView(.periodic(from: .now, by: 0.25)) { _ in list(now: line) }
                } else { list(now: line) }
                Text("Click a line to play from there.").font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2)).padding(.horizontal, 16).padding(.vertical, 10)
                    .opacity(lyrics.lines.isEmpty ? 0 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    private var shift: Double { settings.lyricOffset + (query.map { offsets.offset(for: $0) } ?? 0) }
    private var line: Int? { lyrics.activeLineIndex(at: playing.playbackTime() + shift) }

    private func list(now: Int?) -> some View { LineList(lines: lyrics.lines, now: now, reduceMotion: reduceMotion) { playing.seek(to: max(0, $0 - shift)) } }

    /// (Apart, so that only a new line draws it again.)
    private struct LineList: View {
        let lines: [LyricsFetcher.Line]
        let now: Int?
        let reduceMotion: Bool
        let play: (Double) -> Void
        var body: some View {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(lines.indices, id: \.self) { index in
                            Button { play(lines[index].start) } label: {
                                Text(lines[index].text.isEmpty ? "♪" : lines[index].text)
                                    .font(.system(size: 13.5, weight: index == now ? .semibold : .medium))
                                    .foregroundStyle(index == now ? Color.studio(.ink) : Color.studio(.ink2))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(index == now ? Color.studio(.ink).opacity(0.09) : .clear))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityHint("Plays from this line").accessibilityAddTraits(index == now ? .isSelected : [])
                            .id(index)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .onAppear { if let now { proxy.scrollTo(now, anchor: .center) } }
                .onChange(of: now) { _, now in
                    guard let now else { return }
                    withAnimation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion)) { proxy.scrollTo(now, anchor: .center) }
                }
            }
        }
    }
}

/// The other lyrics found for the song playing, and a search for more.
@MainActor
private struct OtherLyricsSheet: View {
    let openAll: () -> Void
    @Environment(\.lunalyrModels) private var models
    @Environment(\.dismiss) private var dismiss
    @Model(\.lyrics) private var lyrics
    @State private var title = ""
    @State private var artist = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Other lyrics for this song").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.studio(.ink))
            HStack(spacing: 8) {
                TextField("Song", text: $title).onSubmit(search)
                TextField("Artist", text: $artist).onSubmit(search)
                Button("Search", action: search).buttonStyle(SimpleButtonStyle()).disabled(lyrics.isLoading)
                if lyrics.isLoading || lyrics.isRefining { ProgressView().controlSize(.small) }
            }
            .textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(lyrics.candidates) { candidate in CandidateCard(candidate: candidate, reason: nil) { lyrics.select(candidate); dismiss() } }
                    ForEach(lyrics.nearMisses) { miss in CandidateCard(candidate: miss.candidate, reason: miss.reason) { lyrics.select(miss.candidate); dismiss() } }
                    if lyrics.candidates.isEmpty && lyrics.nearMisses.isEmpty {
                        Text(lyrics.isLoading ? "Looking…" : "Nothing found yet. Try fewer words, or the song’s original title.").font(.system(size: 13)).foregroundStyle(Color.studio(.ink2))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { MoreInAdvanced(title: "Lyric sources", action: openAll); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(22)
        .frame(width: 560, height: 440)
        .onAppear { if let query = models.resolved.currentQuery { title = query.title; artist = query.artist } }
    }
    private func search() { lyrics.refresh(force: true, title: title, artist: artist) }
}
