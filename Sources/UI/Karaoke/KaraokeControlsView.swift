import AppKit
import Combine
import SwiftUI

// MARK: - Karaoke Controls: the window's content
//
// Left: Now Playing, Scoring, Microphones (Hear mics through this Mac, then
// each pick with its name, level, effects and sliders, then Add
// Microphone ›). Right: Karaoke Settings, Song Melodies (the tunes known
// ahead and the UltraStar charts) and Top Scores · last 30 days.
// Standard controls in the Settings window's language, in the system font.
// Every store comes in through `KaraokeControlsSources`, so the snapshot
// draws it from isolated ones and never lists the real devices or displays.

/// What the window reads and changes.
@MainActor
struct KaraokeControlsSources {
    var options: KaraokeOptions
    var ranking: KaraokeRanking
    var monitor: KaraokeMonitor
    var levels: KaraokeMicLevels
    /// Scoring's status, and the entry its last song made (highlighted).
    var initialStatus: KaraokeScoringModel.Status
    var status: AnyPublisher<KaraokeScoringModel.Status, Never>
    var newest: AnyPublisher<UUID?, Never>
    /// The input devices, read when the window opens and when Add
    /// Microphone opens (it lists them only).
    var devices: () -> [KaraokeInputDevice]
    var displays: () -> [KaraokeScreen.Display]
    var chooseDisplay: (KaraokeScreen.Display?) -> Void
    /// The Cheer pad (its sounds, emoji and automatic cheer).
    var cheer: KaraokeCheer = .shared
    /// The tunes kept on this Mac, what is known of this song's, the song
    /// playing, and what to call when the kept tunes change.
    var guides: KaraokeTuneStore = .shared
    var guideStatus: AnyPublisher<KaraokeScoringModel.GuideStatus, Never> = Empty().eraseToAnyPublisher()
    var learning: AnyPublisher<KaraokeTuneLearner.Status, Never> = Empty().eraseToAnyPublisher()
    var song: () -> (title: String, artist: String)? = { nil }
    var guidesChanged: () -> Void = {}
    var now: () -> Date = Date.init
    var locale: Locale = .current
    var timeZone: TimeZone = .current

    /// The app's own.
    static var live: KaraokeControlsSources {
        let scoring = KaraokeScoringModel.shared
        return KaraokeControlsSources(options: .shared, ranking: scoring.ranking, monitor: .shared, levels: .shared,
                                      initialStatus: scoring.status,
                                      status: scoring.$status.removeDuplicates().eraseToAnyPublisher(),
                                      newest: scoring.$rankedEntry.map { $0?.id }.removeDuplicates().eraseToAnyPublisher(),
                                      devices: KaraokeMicrophone.inputDevices,
                                      displays: { KaraokeScreen.displays() },
                                      chooseDisplay: { KaraokeScreen.shared.choose($0) },
                                      guideStatus: scoring.$guideStatus.removeDuplicates().eraseToAnyPublisher(),
                                      learning: KaraokeTuneLearner.shared.$status.removeDuplicates().eraseToAnyPublisher(),
                                      song: {
                                          guard let track = NowPlayingMonitor.shared.current, !track.title.isEmpty else { return nil }
                                          return (track.title, track.artist)
                                      },
                                      guidesChanged: {
                                          scoring.guidesChanged()
                                          KaraokeTuneLearner.shared.tunesChanged()
                                      })
    }
}

/// The mics' colours, in pick order: the Stage look's accent family
/// (karaoke blue, aqua, violet, sky), as the screen draws each mic.
enum KaraokeMicSwatch {
    static let colours: [Color] = [KaraokeColours.karaokeBlue,
                                   Color(hue: 0.49, saturation: 0.85, brightness: 0.92),
                                   Color(hue: 0.75, saturation: 0.62, brightness: 1.0),
                                   Color(hue: 0.56, saturation: 0.35, brightness: 1.0)]

    static func colour(index: Int) -> Color {
        colours[KaraokeMicPick.colourIndex(index: index, paletteCount: colours.count)]
    }
}

/// The window's words and choices (pure).
enum KaraokeControlsCopy {
    static let hearMics = "Hear mics through this Mac"
    static let hearMicsCaption = "Use headphones or speakers away from the mics. Bluetooth adds a delay."
    static let noMicrophone = "Pick at least one microphone to start scoring"
    static let eachMic = "Each mic is scored on its own and shows by its name on the screen."
    static let addMicrophone = "Add Microphone"
    static let topScores = "Top Scores"
    static let lastDays = "last \(KaraokeRanking.keptDays) days"
    static let noScores = "No scores yet. Each song’s score lands here when its card shows."
    static let clearRanking = "Clear Ranking…"
    static let clearTitle = "Clear the ranking?"
    static let clearMessage = "Every score of the last \(KaraokeRanking.keptDays) days is removed from this Mac. This can’t be undone."

    /// The caption under the Scoring switch.
    static func scoring(on: Bool, karaoke: Bool, picks: Int, status: KaraokeScoringModel.Status) -> String {
        guard on else { return "Off. Scores each song from the picked microphones while Karaoke is on." }
        guard picks > 0 else { return "On, but not listening: no microphone is picked." }
        guard karaoke else { return "Listens while Karaoke is on. Nothing is recorded or leaves this Mac." }
        let mics = picks == 1 ? "1 microphone" : "\(picks) microphones"
        switch status {
        case .listening: return "Listening to \(mics). Nothing is recorded or leaves this Mac."
        case .asking, .denied, .failed: return status.caption ?? ""
        case .off, .noMicrophone, .waiting:
            return "Listens to \(mics) while a song with timed lyrics plays. Nothing is recorded or leaves this Mac."
        }
    }

    /// The line under a mic's name: "Mic 2 · Scarlett 4i4 · Input 2", by
    /// the device's name now (`device`) or the one saved with the pick,
    /// and "(not connected)" while it isn't.
    static func source(_ pick: KaraokeMicPick, index: Int, device: String?, connected: Bool) -> String {
        pick.sourceLine(index: index, connected: device) + (connected ? "" : " (not connected)")
    }

    /// "70%", or "Off" at 0.
    static func percent(_ value: Double) -> String { value < 0.005 ? "Off" : SettingsFormat.percent(value) }

    /// The Full screen pop-up's value: the chosen display while connected.
    static func fullScreen(chosen: String?, displays: [KaraokeScreen.Display]) -> String {
        guard let chosen, let display = displays.first(where: { $0.uuid == chosen }) else { return "Off" }
        return display.name
    }
}

/// The Background pop-up's choices: the music video (a scene while there is
/// none), one scene only, my videos, or my wallpaper.
enum KaraokeBackgroundChoice: Hashable {
    case musicVideo
    case dramas
    case scene(KaraokeScene)
    case myVideos
    case wallpaper

    static let all: [KaraokeBackgroundChoice] = [.musicVideo, .dramas] + KaraokeScene.allCases.map { .scene($0) } + [.myVideos, .wallpaper]

    @MainActor static func current(_ options: KaraokeOptions) -> KaraokeBackgroundChoice {
        switch options.background {
        case .musicVideo: return .musicVideo
        case .dramas: return .dramas
        case .scene: return .scene(options.scene)
        case .myVideos: return .myVideos
        case .wallpaper: return .wallpaper
        }
    }

    @MainActor func title(_ options: KaraokeOptions) -> String {
        switch self {
        case .musicVideo: return "Music Video"
        case .dramas: return "Dramas"
        case .scene(let scene): return scene.title
        case .myVideos: return options.videoFolder?.lastPathComponent ?? "My Videos"
        case .wallpaper: return "My Wallpaper"
        }
    }

    /// Chooses it. My Videos without a usable folder asks for one first.
    @MainActor func apply(to options: KaraokeOptions) {
        switch self {
        case .musicVideo: options.background = .musicVideo
        case .dramas: options.background = .dramas
        case .scene(let scene):
            options.scene = scene
            options.background = .scene
        case .myVideos:
            if KaraokeVideoFolder.isUsable(options.videoFolder) {
                options.background = .myVideos
            } else if let folder = KaraokeVideoFolder.pick() {
                options.videoFolder = folder
                options.background = .myVideos
            }
        case .wallpaper: options.background = .wallpaper
        }
    }
}

// MARK: - The view

struct KaraokeControlsView: View {
    let sources: KaraokeControlsSources
    @ObservedObject private var options: KaraokeOptions
    @ObservedObject private var ranking: KaraokeRanking
    @ObservedObject private var monitor: KaraokeMonitor
    @Model(\.extras) private var extras
    @State private var status: KaraokeScoringModel.Status
    @State private var newest: UUID?
    @State private var devices: [KaraokeInputDevice] = []
    @State private var displays: [KaraokeScreen.Display] = []
    @State private var confirmClear = false
    @State private var addMenu = MenuPanelMenuAnchor.Handle()

    /// The left column's width (round 2c: 500 pt).
    static let leftWidth: CGFloat = 500

    init(sources: KaraokeControlsSources) {
        self.sources = sources
        _options = ObservedObject(wrappedValue: sources.options)
        _ranking = ObservedObject(wrappedValue: sources.ranking)
        _monitor = ObservedObject(wrappedValue: sources.monitor)
        _status = State(initialValue: sources.initialStatus)
        _devices = State(initialValue: sources.devices())
        _displays = State(initialValue: sources.displays())
    }

    var body: some View {
        GeometryReader { proxy in
        ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 22) {
                    KaraokeControlsNowPlaying()
                    scoringRow
                    microphones
                    KaraokeCheerSection(options: options, cheer: sources.cheer)
                }
                .frame(width: Self.leftWidth, alignment: .topLeading)
                .padding(.leading, 28).padding(.trailing, 24)
                Rectangle().fill(Color.studio(.separator)).frame(width: 1).padding(.bottom, 16)
                VStack(alignment: .leading, spacing: 26) {
                    settings
                    KaraokeMelodiesSection(sources: sources)
                    rankingSection
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.leading, 24).padding(.trailing, 28)
            }
            .padding(.top, 24)
            .padding(.bottom, 20)
            // The column rule runs to the foot of the window.
            .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
        .frame(minWidth: KaraokeControlsWindowController.minimumSize.width,
               minHeight: KaraokeControlsWindowController.minimumSize.height)
        .background(Color.studio(.window))
        .themedFormControls()
        .onReceive(sources.status) { status = $0 }
        .onReceive(sources.newest) { newest = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = sources.displays()
        }
        .alert(KaraokeControlsCopy.clearTitle, isPresented: $confirmClear) {
            Button("Clear Ranking", role: .destructive) { ranking.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(KaraokeControlsCopy.clearMessage)
        }
    }

    // MARK: Scoring

    private var scoringRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $options.scoring) { Text("Scoring") }
                .accessibilityLabel("Karaoke scoring")
            InspectorCaption(KaraokeControlsCopy.scoring(on: options.scoring, karaoke: extras.karaoke,
                                                         picks: KaraokeMicPick.unique(options.microphones).count,
                                                         status: status))
        }
    }

    // MARK: Microphones

    private var microphones: some View {
        let picks = KaraokeMicPick.unique(options.microphones)
        let connected = KaraokeMicMenu.connected(picks, devices: devices)
        return VStack(alignment: .leading, spacing: 10) {
            ThemedSectionHeader("Microphones", value: picks.isEmpty ? nil : "\(picks.count) picked")
            if picks.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.studio(.warning))
                        .accessibilityHidden(true)
                    Text(KaraokeControlsCopy.noMicrophone)
                }
                .font(LunalyrDesign.Studio.TypeScale.row)
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $options.hearMics) { Text(KaraokeControlsCopy.hearMics) }
                    InspectorCaption(KaraokeControlsCopy.hearMicsCaption)
                    if options.hearMics, let caption = monitor.status.caption { WarningCaption(caption) }
                }
                ForEach(Array(picks.enumerated()), id: \.element.id) { index, pick in
                    micRow(pick, index: index, connected: connected.contains(pick.id),
                           device: devices.first { $0.uid == pick.uid }?.name)
                }
            }
            addButton
            if picks.isEmpty { InspectorCaption(KaraokeControlsCopy.eachMic) }
        }
    }

    private func micRow(_ pick: KaraokeMicPick, index: Int, connected: Bool, device: String?) -> some View {
        let effects = options.effects(for: pick)
        let name = pick.displayName(index: index)
        let hearing = options.hearMics
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Circle().fill(KaraokeMicSwatch.colour(index: index)).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1))
                    .padding(.top, 6)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    KaraokeMicNameField(id: pick.id, name: pick.name ?? "", placeholder: KaraokeMicPick.defaultName(index: index),
                                        options: options)
                        .frame(width: 130)
                    Text(KaraokeControlsCopy.source(pick, index: index, device: device, connected: connected))
                        .font(LunalyrDesign.Studio.TypeScale.caption)
                        .foregroundStyle(Color.studio(.ink2))
                        .lineLimit(1)
                        .fixedSize()
                }
                KaraokeMicMeter(id: pick.id, levels: sources.levels)
                    .frame(height: 10)
                    .padding(.top, 8)
                    .accessibilityLabel("\(name) level")
                Menu {
                    Picker("Effects", selection: Binding(get: { effects.preset }, set: { preset in
                        options.setEffects(options.effects(for: pick).choosing(preset), for: pick)
                    })) {
                        ForEach(KaraokeEffectPreset.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    ThemedPopUpLabel(effects.preset.title)
                }
                .menuStyle(.button)
                .buttonStyle(ThemedPopUpButtonStyle())
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Effects for \(name): a preset sets Echo and Reverb")
                .accessibilityLabel("Effects for \(name)")
                .accessibilityValue(effects.preset.title)
                .disabled(!hearing)
                Button {
                    options.removeMicrophone(id: pick.id)
                } label: {
                    Image(systemName: "minus").frame(width: 14, height: 18)
                }
                .help("Remove \(name)")
                .accessibilityLabel("Remove \(name)")
            }
            HStack(spacing: 16) {
                slider("Volume", pick: pick, \.volume)
                    .accessibilityHint("How loud \(name) is through this Mac")
                slider("Echo", pick: pick, \.echo)
                slider("Reverb", pick: pick, \.reverb)
            }
            .padding(.leading, 24)
            .disabled(!hearing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    /// A 0…1 slider over one of a pick's effects, "Off" at 0.
    private func slider(_ title: String, pick: KaraokeMicPick,
                        _ key: WritableKeyPath<KaraokeMicEffects, Double>) -> some View {
        let options = options
        return ValueSlider(title, value: Binding(get: { options.effects(for: pick)[keyPath: key] }, set: { value in
            var next = options.effects(for: pick)
            next[keyPath: key] = KaraokeMicEffects.unit(value)
            options.setEffects(next, for: pick)
        }), in: 0...1, format: KaraokeControlsCopy.percent)
            .frame(maxWidth: .infinity)
    }

    private var addButton: some View {
        Button {
            devices = sources.devices()
            let options = options
            addMenu.popUp(KaraokeMicMenu.menuItems(KaraokeMicMenu.entries(devices: devices, picks: options.microphones,
                                                                          mode: .add)) {
                KaraokeMicMenu.choose($0, options: options)
            })
        } label: {
            HStack(spacing: 5) {
                Text(KaraokeControlsCopy.addMicrophone)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
            }
        }
        .background(MenuPanelMenuAnchor(handle: addMenu))
        .help("Lists every input device, and each input of an audio interface")
        .accessibilityLabel(KaraokeControlsCopy.addMicrophone)
        .accessibilityHint("Opens a menu of microphones")
    }

    // MARK: Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            ThemedSectionHeader("Karaoke Settings")
            ChoiceMenu("Layout", selection: $options.look, selectedTitle: \.title, oneLine: true) {
                ForEach(KaraokeLook.allCases) { Text($0.title).tag($0) }
            }
            ChoiceMenu("Font", selection: $options.usesLyricFont, selectedTitle: { $0 ? "My Lyric Font" : "Karaoke" },
                       oneLine: true) {
                Text("Karaoke").tag(false)
                Text("My Lyric Font").tag(true)
            }
            ChoiceMenu("Title", selection: $options.title, selectedTitle: \.title, oneLine: true) {
                ForEach(KaraokeTitleMode.allCases) { Text($0.title).tag($0) }
            }
            ChoiceMenu("Background", selection: Binding(get: { KaraokeBackgroundChoice.current(options) },
                                                        set: { $0.apply(to: options) }),
                       selectedTitle: { $0.title(options) }, oneLine: true) {
                ForEach(KaraokeBackgroundChoice.all, id: \.self) { Text($0.title(options)).tag($0) }
            }
            ChoiceMenu("Full screen", selection: Binding(get: { options.screen }, set: { uuid in
                sources.chooseDisplay(displays.first { $0.uuid == uuid })
            }), selectedTitle: { KaraokeControlsCopy.fullScreen(chosen: $0, displays: displays) }, oneLine: true) {
                Text("Off").tag(String?.none)
                ForEach(displays, id: \.uuid) { Text($0.name).tag(String?.some($0.uuid)) }
            }
        }
    }

    // MARK: Ranking

    private var rankingSection: some View {
        let rows = KaraokeRankingRow.rows(ranking.entries, now: sources.now(), tonightSince: ranking.tonightSince,
                                          newest: newest, locale: sources.locale, timeZone: sources.timeZone)
        return VStack(alignment: .leading, spacing: 8) {
            ThemedSectionHeader(KaraokeControlsCopy.topScores, value: KaraokeControlsCopy.lastDays)
            if rows.isEmpty {
                Text(KaraokeControlsCopy.noScores)
                    .font(LunalyrDesign.Studio.TypeScale.caption)
                    .foregroundStyle(Color.studio(.ink2))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
            }
            ForEach(rows) { row in KaraokeRankingRowView(row: row) }
            HStack {
                Spacer()
                Button(KaraokeControlsCopy.clearRanking) { confirmClear = true }
                    .disabled(ranking.entries.isEmpty)
            }
            .padding(.top, 2)
        }
    }
}
