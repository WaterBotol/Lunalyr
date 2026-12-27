import AppKit
import SwiftUI

// The accent (`Color.lunalyrAccent`, `LunalyrAccent`) lives with the other
// design tokens in Sources/UI/Design/DesignTokens.swift.

/// The Settings window: the sidebar's three places and Advanced, and the one
/// chosen beside it. The place, and the choice on Look, are remembered between
/// openings. Other surfaces open a place through `LunalyrNavigation`
/// (`openSettings(_:)`); the window follows each request, to the full page
/// under Advanced, and its section, when that is where the setting is.
@MainActor
struct SettingsWindowView: View {
    typealias Page = SettingsPage

    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    @AppStorage(SettingsPlace.key) private var stored = SettingsPlace.look.stored
    @AppStorage(LookTab.key) private var tab: LookTab = .ready
    @Model(\.navigation) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollRequest: SettingsScrollRequest?
    @State private var scrollSerial = 0
    @State private var searchRequest = 0
    /// Where each page was scrolled to, so a page revisited opens there.
    @State private var scrollMemory = FormScrollMemory()

    private var place: SettingsPlace { SettingsPlace(stored: stored) }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(place: Binding(get: { place }, set: { go($0) }), search: { searchRequest += 1; go(.advanced) })
            // (From 0: a page wider than its room can't push the sidebar out.)
            detail
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .environment(\.formScrollMemory, scrollMemory)
                .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: stored)
        }
        .background(Color.studio(.window))
        .ignoresSafeArea(.container, edges: .top)
        // The studio accent, as every Settings control draws it, so standard
        // popups and links agree with them (22 Nov #4); the violet stays in
        // the lyric card and music-video search windows.
        .tint(Color.studio(.accentText))
        .frame(minWidth: SettingsWindowController.minimumWidth, minHeight: SettingsWindowController.minimumHeight)
        .onAppear { followNavigation() }
        .onChange(of: navigation.settingsRequest) { _, _ in followNavigation() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            previewDisplay.refresh()
        }
        // Each Space can have its own desktop picture.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in
            previewDisplay.refresh()
        }
    }

    @ViewBuilder private var detail: some View {
        switch place {
        case .look: SimpleLookPage(tab: $tab, previewDisplay: previewDisplay, open: { go(.page($0)) }).transition(.opacity)
        case .song: SongPage(open: { go(.page($0)) }).transition(.opacity)
        case .app: AppPage(open: { go(.page($0)) }).transition(.opacity)
        case .advanced: AdvancedPage(open: { go(.page($0)) }, searchRequest: searchRequest).transition(.opacity)
        case .page(let page):
            AdvancedDetail(page: page, previewDisplay: previewDisplay, scrollRequest: scrollRequest, select: { go(.page($0)) }, back: { go(.advanced) })
                .transition(.opacity)
        }
    }

    /// A section another surface asked for was for that one visit: later
    /// visits open where the page was left.
    private func go(_ next: SettingsPlace) {
        scrollRequest = nil
        if next != .advanced { searchRequest = 0 }
        stored = next.stored
    }

    /// Shows the place another surface asked for, scrolled to its section
    /// when the destination names one.
    private func followNavigation() {
        guard let destination = navigation.consumeSettingsRequest() else { return }
        if let asked = LookTab(destination) { tab = asked }
        let next = SettingsPlace(destination)
        stored = next.stored
        if case .page = next, let anchor = SettingsAnchor(destination) {
            scrollSerial += 1
            scrollRequest = SettingsScrollRequest(anchor: anchor, serial: scrollSerial)
        } else {
            scrollRequest = nil
        }
    }
}

/// The detail beside the sidebar: for a Look page, the picture and its
/// inspector (`LookWorkspace`); for any other page, its title in a 56-point
/// band and the page in one column, 40 points from the sidebar and at most
/// 600 wide (spec §8).
@MainActor
struct SettingsDetail: View {
    let page: SettingsPage
    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    let scrollRequest: SettingsScrollRequest?
    let select: (SettingsPage) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The page column's width and its distance from the sidebar.
    static let columnWidth: CGFloat = 600
    static let columnInset: CGFloat = 40
    /// `ThemedForm` pads its content by this much on each side.
    static let formPadding: CGFloat = 20

    /// The scroll content's side margins in a detail `width` wide: the
    /// column starts 40 from the sidebar and stops at 600 wide.
    static func margins(for width: CGFloat) -> (leading: CGFloat, trailing: CGFloat) {
        let leading = columnInset - formPadding
        let trailing = max(leading, width - columnInset - columnWidth - formPadding)
        return (leading, trailing)
    }

    var body: some View {
        Group {
            if let object = LookObject(page: page) {
                LookWorkspace(object: object, previewDisplay: previewDisplay, scrollRequest: scrollRequest, select: select)
                    .transition(.opacity)
            } else {
                pageWithTitle
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion),
                   value: LookObject(page: page) == nil ? page.rawValue : "look")
    }

    private var pageWithTitle: some View {
        GeometryReader { proxy in
            let margins = Self.margins(for: proxy.size.width)
            // The window draws the page's title in its band; Timing & sources,
            // split into "This song" and "Every song", has none (SPEC §8).
            // `ThemedForm` lays out its own 600 pt column 40 from the sidebar;
            // only the split page needs the leading margin here. It sizes its
            // own trailing column (up to 480 wide, 24 from the edge), so no
            // trailing margin: one for a 600 pt column squeezed it to ~200.
            let showsTitle = page != .lyrics
            let drawsOwnColumn = page != .lyrics
            VStack(alignment: .leading, spacing: 0) {
                if showsTitle {
                    Text(page.title)
                        .font(LunalyrDesign.Studio.TypeScale.title)
                        .foregroundStyle(Color.studio(.ink))
                        .accessibilityAddTraits(.isHeader)
                        .frame(height: 56)
                        .padding(.leading, Self.columnInset)
                        .padding(.top, 12)
                }
                SettingsStatusHeader()
                pageContent
                    .contentMargins(.leading, drawsOwnColumn ? 0 : margins.leading, for: .scrollContent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .focusSection()
        }
        .background(Color.studio(.window))
    }

    @ViewBuilder private var pageContent: some View {
        Group {
            switch page {
            case .lyrics: TimingPage()
            case .readings: ReadingsPage()
            case .general: GeneralPage(scrollRequest: scrollRequest)
            case .share: ShareInspector()
            case .performance: PerformancePage()
            case .wallpaper, .typography, .animation, .covers: EmptyView()
            }
        }
        .id(page)
        .environment(\.formScrollKey, page.rawValue)
        .environment(\.formScrollRestores, scrollRequest == nil)
    }
}

/// On a page without a picture, what the picture would have said: the
/// paused or hidden lyrics chip and Music's access banner, above the page.
@MainActor
private struct SettingsStatusHeader: View {
    @Model(\.extras) private var extras
    @Model(\.nowPlaying) private var playing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chip = WallpaperStateNote.state(paused: extras.wallpaperPaused, hiddenByMirroring: extras.hiddenByMirroring)
        let banner = AutomationStatusBanner.content(for: playing) != nil
        // Always here, so the chip and banner fade in and out as on the stage.
        VStack(spacing: 0) {
            if chip != nil || banner {
                VStack(alignment: .leading, spacing: LunalyrDesign.Spacing.medium) {
                    if chip != nil { WallpaperStateNote().transition(.opacity) }
                    if banner { AutomationStatusBanner().transition(.opacity) }
                }
                .frame(maxWidth: SettingsDetail.columnWidth, alignment: .leading)
                .padding(.horizontal, SettingsDetail.columnInset)
                .padding(.bottom, LunalyrDesign.Spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                .transition(.opacity)
            }
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion), value: chip)
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion), value: banner)
    }
}

/// Workspace wording that depends on settings, kept out of the views so
/// tests can hold it to what the renderer actually does.
@MainActor
enum WorkspaceCopy {
    /// What Custom Mix does with the layout.
    static let automaticLayoutDetail =
        "Picks Spoken or Scattered to suit each track’s energy and feel."

    /// Why "Reveal sung words" cannot be switched off, if it cannot.
    static func revealLockReason(_ lock: Settings.WordRevealLock?) -> String? {
        switch lock {
        case .layout(let style)?: return "\(style.title) builds each line from the words as they’re sung, so they’re always revealed."
        case .entrance(let arrival)?: return "\(arrival.title) unveils each word as it’s sung, so this stays on."
        case .mix?: return "Your mixed entrances include ones that unveil each word as it’s sung, so this stays on."
        case nil: return nil
        }
    }

    /// Why the Darkening slider starts higher under Increase Contrast, and
    /// whether a lighter choice is waiting for it to be switched off.
    static func increasedContrastDarkening(preferred: Double, increaseContrast: Bool) -> String? {
        guard increaseContrast else { return nil }
        let start = "Increase Contrast is on, so Darkening starts at a stronger setting."
        return preferred < Settings.increasedContrastScrimFloor
            ? start + " Your lighter setting returns when it’s off."
            : start
    }

    /// Why no animated cover is looked up for the playing song, when none
    /// is: covers come from Apple Music and are looked up only for songs
    /// playing in Music (`usesAppleCatalogue`), never for a stream. Saying
    /// "no animated cover found" there would claim a search that never ran.
    static func coverLookupSkipped(track: NowPlayingMonitor.Track, player: PlayerKind?) -> String? {
        if let player, !player.backend.usesAppleCatalogue {
            return "Animated covers come from Apple Music, so they play only for songs playing in Music."
        }
        return track.isStream ? "Radio streams have no animated cover." : nil
    }

    /// The same page with nothing playing. Telling someone who follows
    /// Spotify alone to play an album in Music would send them to a player
    /// Lunalyr doesn't read.
    static func coverIdlePrompt(followed: [PlayerKind]) -> String {
        followed.contains { $0.backend.usesAppleCatalogue }
            ? "Play an album in Music to check its cover."
            : "Animated covers come from Apple Music, and Lunalyr follows \(PlayerKind.names(followed)) only."
    }

    /// What becomes of an imported picture or video. Reduce Motion holds a
    /// video on a still frame, so the caption says that instead of
    /// promising a loop.
    static func importedWallpaperDetail(reduceMotion: Bool) -> String {
        let videos = reduceMotion ? "Reduce Motion is on, so videos hold on a still frame." : "Videos loop silently."
        return "Images stay still. \(videos) Lunalyr keeps a copy so moving the original won’t break your wallpaper."
    }

    /// The imported file's name under File, or why there is none to show.
    static func importedFileLabel(name: String, path: String,
                                  available: (String) -> Bool = CustomWallpaperStore.isAvailable) -> String {
        if path.isEmpty { return "None chosen" }
        if !available(path) {
            return name.isEmpty ? "The imported file is missing. Choose it again."
                : "“\(name)” is missing. Choose it again."
        }
        return name.isEmpty ? "Imported file" : name
    }

    /// Under System audio while power saving shows another wallpaper type:
    /// capture only runs while a visualiser is on screen.
    static func systemAudioWaits(showing effective: Settings.BackgroundMode) -> String {
        "Available once Visualisers return; power saving is showing \(effective.title) for now."
    }

    static let reduceMotionEntrances = "Reduce Motion is on, so every entrance plays as a simple fade."
    /// The wallpaper shows the album's still cover instead of its animation.
    static let reduceMotionCovers = "Reduce Motion is on, so animated covers show as stills."
    static let randomisedTypeface = "While Font variety is Random, synced lyrics use the mix; this typeface still sets titles, unsynced lyrics and the hover controls."
}
