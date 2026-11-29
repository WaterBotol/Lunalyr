import SwiftUI

// MARK: - Karaoke Controls: its smaller parts

/// Now Playing: cover, title, artist, progress, and Pause and Next through
/// the player's own transport (hidden for a song Lunalyr can't control,
/// such as one AirPlayed from an iPhone).
struct KaraokeControlsNowPlaying: View {
    @Model(\.nowPlaying) private var playing

    var body: some View {
        let track = playing.current
        VStack(alignment: .leading, spacing: 12) {
            ThemedSectionHeader("Now Playing")
            HStack(spacing: 14) {
                ArtworkView(image: playing.currentTrackArtwork,
                            placeholderSymbol: TrackSummary<EmptyView>.placeholderSymbol(for: track),
                            size: 56, cornerRadius: LunalyrDesign.Radius.artwork)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track?.title ?? "Nothing playing")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle(track))
                        .foregroundStyle(Color.studio(.ink2))
                        .lineLimit(1)
                    if let track, track.duration > 0 {
                        KaraokeControlsProgress(duration: track.duration)
                            .padding(.top, 2)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if playing.canControlPlayback {
                    transport
                }
            }
        }
    }

    private func subtitle(_ track: NowPlayingMonitor.Track?) -> String {
        guard let track else { return "Play a song to sing along" }
        return MenuBarNowPlaying.withSource(track.artist, playing.systemSource)
    }

    private var transport: some View {
        HStack(spacing: 8) {
            Button {
                playing.playPause()
            } label: {
                Image(systemName: playing.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 15)).frame(width: 30, height: 22)
            }
            .help(TransportControls.title(playing: playing.isPlaying))
            .accessibilityLabel(TransportControls.title(playing: playing.isPlaying))
            Button {
                playing.nextTrack()
            } label: {
                Image(systemName: "forward.fill").font(.system(size: 15)).frame(width: 30, height: 22)
            }
            .help("Next track")
            .accessibilityLabel("Next track")
        }
        .disabled(playing.awaitsConsent)
    }
}

/// Elapsed and total time either side of a bar, read once a second while
/// the music plays.
struct KaraokeControlsProgress: View {
    let duration: Double
    @Model(\.nowPlaying) private var playing

    var body: some View {
        TimelineView(.periodic(from: .now, by: playing.isPlaying ? 1 : 30)) { _ in
            let elapsed = min(max(playing.playbackPosition(), 0), duration)
            HStack(spacing: 8) {
                Text(MenuBarProgress.time(elapsed))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.studio(.track))
                        Capsule().fill(Color.studio(.ink2))
                            .frame(width: proxy.size.width * MenuBarProgress.fraction(elapsed, of: duration))
                    }
                }
                .frame(height: 4)
                Text(MenuBarProgress.time(duration))
            }
            .font(LunalyrDesign.Studio.TypeScale.value)
            .foregroundStyle(Color.studio(.ink2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue("\(MenuBarProgress.time(elapsed)) of \(MenuBarProgress.time(duration))")
        }
    }
}

/// A pick's name, saved when typing ends (Return, or leaving the field);
/// blank goes back to "Mic N".
struct KaraokeMicNameField: View {
    let id: String
    let placeholder: String
    let options: KaraokeOptions
    @State private var text: String
    @FocusState private var focused: Bool

    init(id: String, name: String, placeholder: String, options: KaraokeOptions) {
        self.id = id
        self.placeholder = placeholder
        self.options = options
        _text = State(initialValue: name)
    }

    var body: some View {
        TextField("Name", text: $text, prompt: Text(placeholder).foregroundStyle(Color.studio(.ink2)))
            .focused($focused)
            .onSubmit(save)
            .onChange(of: focused) { _, now in if !now { save() } }
            .onDisappear(perform: save)
            .accessibilityLabel("Name of \(placeholder)")
    }

    private func save() { options.renameMicrophone(id: id, to: text) }
}

/// A pick's live level, 16 segments. Watches the levels on its own, so the
/// window around it isn't redrawn with each one.
struct KaraokeMicMeter: View {
    let id: String
    @ObservedObject var levels: KaraokeMicLevels

    var body: some View {
        let lit = KaraokeLevelMeter.lit(rms: levels.level(id))
        HStack(spacing: 2) {
            ForEach(0..<KaraokeLevelMeter.segments, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(index < lit ? Self.colour(KaraokeLevelMeter.colour(index: index)) : Color.studio(.track))
            }
        }
        .accessibilityValue(lit == 0 ? "silent" : "\(Int(KaraokeLevelMeter.decibels(rms: levels.level(id)).rounded())) dB")
    }

    static func colour(_ colour: KaraokeLevelMeter.Colour) -> Color {
        switch colour {
        case .green: return Color.studio(.success)
        case .amber: return Color.studio(.warning)
        case .red: return .red
        }
    }
}

/// One ranking row: rank, score, song with its "Tonight" tag, who and when.
struct KaraokeRankingRowView: View {
    let row: KaraokeRankingRow

    var body: some View {
        HStack(spacing: 10) {
            Text("\(row.rank)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.studio(.ink2))
                .frame(width: 14, alignment: .trailing)
            Text("\(row.score)")
                .font(.system(size: 15, weight: .bold).monospacedDigit())
                .frame(width: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(row.title).lineLimit(1)
                    if row.tonight {
                        Text("Tonight")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color.studio(.accent), in: Capsule())
                            .fixedSize()
                    }
                }
                Text(row.detail)
                    .font(LunalyrDesign.Studio.TypeScale.caption)
                    .foregroundStyle(Color.studio(.ink2))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(row.isNew ? Color.studio(.accent).opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(row.rank), \(row.score), \(row.title), \(row.detail)\(row.tonight ? ", tonight" : "")")
    }
}
