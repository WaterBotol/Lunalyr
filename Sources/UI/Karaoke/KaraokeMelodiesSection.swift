import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Karaoke Controls › Song Melodies
//
// What the pitch strip knows of the songs' tunes ahead (`KaraokeTuneStore`):
// those learned as songs play, and the UltraStar charts added here. In the
// right column, between Karaoke Settings and Top Scores.

enum KaraokeMelodiesCopy {
    static let title = "Song Melodies"
    static let caption = "The pitch strip shows the notes ahead for songs it knows. Lunalyr learns a song’s tune when you sing it with the vocal audible. It saves notes, never sound, on this Mac."
    static let learn = "Learn tunes while I listen"
    static let learnCaption = "Also learns songs you just play in Music or Spotify, with Karaoke off too. It hears only that app, and stops once it knows a song, after about \(KaraokeTune.mostTakes) plays. Uses a little more power; pauses in Low Power Mode."
    static let add = "Add UltraStar Charts…"
    static let addForSong = "Add for This Song…"
    static let find = "Find Chart on USDB"
    static let findHelp = "Opens USDB, a community library of UltraStar charts, in your browser, with this song’s title copied to search for. It needs a free account."
    static let site = URL(string: "https://usdb.animux.de/")!
    static let clear = "Clear…"
    static let clearTitle = "Clear every song melody?"
    static let clearMessage = "The learned melodies and the added charts are removed from this Mac. Your original chart files stay where they are."

    /// "12 learned, 3 charts".
    static func count(learned: Int, charts: Int) -> String? {
        let parts = [learned > 0 ? "\(learned) learned" : nil, charts > 0 ? "\(charts) chart\(charts == 1 ? "" : "s")" : nil]
        let text = parts.compactMap { $0 }.joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    /// What learning while listening is doing.
    static func learning(_ status: KaraokeTuneLearner.Status) -> String? {
        switch status {
        case .off, .waiting: return nil
        case .notPermitted: return "Lunalyr can’t hear your music yet. Choose Show Welcome Again… and allow System audio."
        case .unheard: return "Nothing is coming through from your music app. Check that Lunalyr is on under System Settings › Privacy & Security › Screen & System Audio Recording."
        case .listening: return "Learning this song now."
        case .known: return "This song is already learned."
        }
    }

    /// What is known of the song being scored.
    static func status(_ status: KaraokeScoringModel.GuideStatus) -> String? {
        switch status {
        case .none: return nil
        case .chart: return "This song: notes from your UltraStar chart."
        case .learned: return "This song: notes learned from an earlier play."
        case .chartDoesNotFit(let learned):
            return "This song: your chart’s timing doesn’t fit this version, so it isn’t used."
                + (learned ? " The notes learned from an earlier play are." : "")
        }
    }

    /// What to do in the browser, while a chart is looked for: the caption
    /// folds after its first sentence.
    static func finding(_ title: String) -> String {
        "Copy a chart’s whole text for “\(title)” on USDB, then click Paste. The title is copied already, to paste in USDB’s title search once you are signed in."
    }

    /// What pasting a chart did; `chart` is what the text calls its song.
    static func pasted(_ outcome: Result<KaraokeTune, KaraokeUltraStar.Failure>, for title: String) -> String {
        switch outcome {
        case .success(let chart):
            let named = chart.title.isEmpty || LyricQuery.normalize(chart.title) == LyricQuery.normalize(title) ? "" : " It calls the song “\(chart.title)”."
            return "Chart added for “\(title)”.\(named)"
        case .failure(.notAChart): return "That isn’t an UltraStar chart. Copy all of the chart’s text on USDB, from #TITLE to the E at the end."
        case .failure(let failure): return "Not added: the chart \(failure.localizedDescription)."
        }
    }

    /// What adding charts did.
    static func added(_ result: (added: Int, problems: [String])) -> String {
        let added = result.added == 1 ? "1 chart added." : "\(result.added) charts added."
        guard !result.problems.isEmpty else { return added }
        let shown = result.problems.prefix(3).joined(separator: "; ")
        let more = result.problems.count > 3 ? "; and \(result.problems.count - 3) more" : ""
        return (result.added > 0 ? added + " Not added: " : "Not added: ") + shown + more + "."
    }
}

struct KaraokeMelodiesSection: View {
    let sources: KaraokeControlsSources
    @ObservedObject private var guides: KaraokeTuneStore
    @ObservedObject private var options: KaraokeOptions
    @State private var learning = KaraokeTuneLearner.Status.off
    @State private var status = KaraokeScoringModel.GuideStatus.none
    @State private var result: String?
    @State private var confirmClear = false
    /// The song a chart is being looked for, kept while others play.
    @State private var finding: KaraokeControlsSources.Song?

    init(sources: KaraokeControlsSources) {
        self.sources = sources
        _guides = ObservedObject(wrappedValue: sources.guides)
        _options = ObservedObject(wrappedValue: sources.options)
        _finding = State(initialValue: sources.finding)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ThemedSectionHeader(KaraokeMelodiesCopy.title,
                                value: KaraokeMelodiesCopy.count(learned: guides.learnedCount, charts: guides.chartCount))
            InspectorCaption(KaraokeMelodiesCopy.caption)
            if let line = KaraokeMelodiesCopy.status(status) { InspectorCaption(line) }
            Toggle(isOn: $options.learnTunes) { Text(KaraokeMelodiesCopy.learn) }
            InspectorCaption(KaraokeMelodiesCopy.learnCaption)
            if options.learnTunes, let line = KaraokeMelodiesCopy.learning(learning) { InspectorCaption(line) }
            HStack(spacing: 8) {
                Button(KaraokeMelodiesCopy.add) { add(forSong: false) }
                    .help("Choose UltraStar .txt files, or a folder of them. Each is matched to songs by its title and artist.")
                Button(KaraokeMelodiesCopy.addForSong) { add(forSong: true) }
                    .help("Choose the chart for the song playing now, even if its title is spelled another way")
            }
            HStack(spacing: 8) {
                Button(KaraokeMelodiesCopy.find) { find() }
                    .help(KaraokeMelodiesCopy.findHelp)
                Spacer(minLength: 8)
                Button(KaraokeMelodiesCopy.clear) { confirmClear = true }
                    .disabled(guides.learnedCount + guides.chartCount == 0)
            }
            if let finding {
                InspectorCaption(KaraokeMelodiesCopy.finding(finding.title))
                HStack(spacing: 8) {
                    // The system's own button: macOS asks nothing before it reads what was copied.
                    PasteButton(payloadType: String.self) { texts in
                        Task { @MainActor in paste(texts.first ?? "", for: finding) }
                    }
                    Button("Cancel") { self.finding = nil }
                }
            }
            if let result { InspectorCaption(result) }
        }
        .onReceive(sources.guideStatus) { status = $0 }
        .onReceive(sources.learning) { learning = $0 }
        .alert(KaraokeMelodiesCopy.clearTitle, isPresented: $confirmClear) {
            Button("Clear Melodies", role: .destructive) {
                guides.clear()
                result = nil
                sources.guidesChanged()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(KaraokeMelodiesCopy.clearMessage)
        }
    }

    /// Opens USDB with the song's title copied, ready to search for; with
    /// nothing playing, just the site.
    private func find() {
        result = nil
        finding = sources.song().map { .init(title: $0.title, artist: $0.artist) }
        if let finding {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(finding.title, forType: .string)
        }
        NSWorkspace.shared.open(KaraokeMelodiesCopy.site)
    }

    private func paste(_ text: String, for song: KaraokeControlsSources.Song) {
        let outcome = guides.addChart(text: text, as: (song.title, song.artist))
        result = KaraokeMelodiesCopy.pasted(outcome, for: song.title)
        guard case .success = outcome else { return }
        finding = nil
        sources.guidesChanged()
    }

    private func add(forSong: Bool) {
        let song = forSong ? sources.song() : nil
        if forSong, song == nil { result = "Play the song first, then add its chart."; return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = !forSong
        panel.allowsMultipleSelection = !forSong
        panel.allowedContentTypes = [.plainText]
        panel.prompt = "Add"
        panel.message = song.map { "Choose the UltraStar chart (.txt) for “\($0.title)”." }
            ?? "Choose UltraStar charts (.txt), or a folder of them."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        result = KaraokeMelodiesCopy.added(guides.addCharts(panel.urls, as: song))
        sources.guidesChanged()
    }
}
