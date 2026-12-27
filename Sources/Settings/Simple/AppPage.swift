import SwiftUI

// MARK: - App
//
// Where the lyrics are, what Lunalyr listens to, and how it behaves on the
// Mac: one switch each.

/// "Where should lyrics show?", as a person would say it: `DisplayLyrics`
/// for every monitor at once, and the song title by itself.
enum LyricPlace: String, CaseIterable, Identifiable {
    case desktop, windows, both, title
    var id: String { rawValue }
    var name: String {
        switch self {
        case .desktop: return "On the desktop"
        case .windows: return "Over my windows"
        case .both: return "Both"
        case .title: return "Song title only"
        }
    }
    var shows: DisplayLyrics {
        switch self {
        case .desktop: return .desktop
        case .windows, .title: return .floating
        case .both: return .both
        }
    }

    /// The place in use; nil when the monitors differ, or show none.
    @MainActor static func current(_ options: FloatingLyricsOptions, displays: [String]) -> LyricPlace? {
        let choices = Set(displays.map(options.choice(for:)))
        guard choices.count == 1, let choice = choices.first else { return nil }
        switch choice {
        case .desktop: return .desktop
        case .floating: return options.showsLyrics ? .windows : .title
        case .both: return .both
        case .none: return nil
        }
    }
    @MainActor func choose(_ options: FloatingLyricsOptions, displays: [String]) {
        options.showsLyrics = self != .title
        for display in displays { options.setChoice(shows, for: display) }
    }
}

@MainActor
struct AppPage: View {
    /// What the guide calls these too.
    enum Name {
        static let place = "Where should lyrics show?"
        static let player = "Player on the desktop"
        static let hideMenuBar = "Hide the menu bar"
        static let shortcuts = "Keyboard shortcuts"
        static let wallpaperOnly = "Wallpaper only"
        static let all = [place, player, hideMenuBar, shortcuts, "Lyrics in the menu bar", "Guide and help"]
    }

    let open: (SettingsPage) -> Void
    @Environment(\.lunalyrModels) private var models
    @Environment(\.lookFloatingOptions) private var floatingOverride
    @Model(\.settings) private var s
    @Model(\.extras) private var extras
    @Model(\.desktop) private var desktop
    @Model(\.players) private var players
    @ObservedObject private var alone = WallpaperOnly.shared

    @ViewBuilder var body: some View { if alone.isOn { wallpaperOnly } else { everything } }

    /// Lunalyr as just a wallpaper: what is left to set.
    private var wallpaperOnly: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Just the wallpaper").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
                SimpleCard { onlySwitch }
                SimpleCard {
                    SimpleSwitch(title: "Move to the music", note: "Listens to your Mac’s sound. macOS asks the first time.", isOn: Binding(get: { alone.hearsMusic }, set: { $0 ? models.resolved.audio.start() : models.resolved.audio.stop() }))
                    SimpleRow(title: "Smoothness", note: alone.frameRate == .balanced ? "30 frames a second is easy on your battery" : alone.frameRate == .smooth ? "Uses about twice the power of 30" : "Uses the least power") {
                        Menu {
                            Picker("Smoothness", selection: $alone.frameRate) { ForEach(Settings.AnimationRate.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline)
                        } label: { ThemedPopUpLabel(alone.frameRate.title) }
                            .menuStyle(.button).buttonStyle(ThemedPopUpButtonStyle()).menuIndicator(.hidden).accessibilityLabel("Smoothness").accessibilityValue(alone.frameRate.title)
                    }
                    SimpleSwitch(title: "Save battery when unplugged", note: s.onBattery == .full ? nil : s.onBattery.title, isOn: battery)
                    SimpleSwitch(title: "Pause the wallpaper", last: true, isOn: $extras.wallpaperPaused)
                }
                SimpleCard {
                    SimpleSwitch(title: Name.hideMenuBar, note: "When no windows are open", isOn: $desktop.hidesMenuBar)
                    SimpleSwitch(title: "Open when I log in", note: s.launchAtLoginError, isOn: $s.launchAtLogin)
                    SimpleRow(title: "Guide and help", last: true) { Button("Open") { models.resolved.navigation.openGuide() }.buttonStyle(SimpleButtonStyle()) }
                }
            }
            .padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 24)
            .frame(maxWidth: 560, alignment: .leading)
            .holdsColumnWidth()
        }
        .background(Color.studio(.window))
    }

    private var onlySwitch: some View {
        SimpleSwitch(title: Name.wallpaperOnly, note: alone.isOn ? "Turn it off and your lyrics come back as you had them" : "No lyrics, just a moving background", last: true, isOn: $alone.isOn)
    }

    private var battery: Binding<Bool> { Binding(get: { s.onBattery != .full }, set: { s.onBattery = $0 ? .lightEffects : .full }) }

    private var everything: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(Name.place).font(.system(size: 18, weight: .bold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
                PlaceTiles(options: floatingOverride ?? .shared)
                if AutomationStatusBanner.content(for: models.resolved.nowPlaying) != nil { AutomationStatusBanner() }
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 14) { music; screen; SimpleCard { onlySwitch } }.frame(maxWidth: .infinity)
                    VStack(spacing: 14) { friends; mac }.frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 24)
            .frame(maxWidth: 940, alignment: .leading)
            .holdsColumnWidth()
        }
        .background(Color.studio(.window))
    }

    private var music: some View {
        SimpleCard {
            SimpleRow(title: "Music player", note: players.choice == .automatic ? "Whichever is playing" : nil) {
                let offered = PlayerOptions.Choice.offered(installed: Set(models.resolved.installedPlayers), current: players.choice, webPlayers: players.followsWebPlayers, localPlayers: players.followsLocalPlayers)
                Menu {
                    Picker("Music player", selection: $players.choice) { ForEach(offered) { Text($0.title).tag($0) } }.pickerStyle(.inline)
                } label: { ThemedPopUpLabel(players.choice.title) }
                    .menuStyle(.button).buttonStyle(ThemedPopUpButtonStyle()).menuIndicator(.hidden).accessibilityLabel("Music player").accessibilityValue(players.choice.title)
            }
            SimpleSwitch(title: "Follow web players", note: "YouTube Music, SoundCloud", isOn: $players.followsWebPlayers)
            SimpleRow(title: Name.player, note: "When you point at it", last: true) {
                Menu {
                    Picker("Player on the desktop", selection: playerStyle) {
                        Text("Off").tag("off"); Text("Automatic").tag("auto")
                        ForEach(PlayerStyle.allCases) { Text($0.title).tag($0.rawValue) }
                    }.pickerStyle(.inline)
                } label: { ThemedPopUpLabel(!desktop.showsControlsOnHover ? "Off" : desktop.playerStyle?.title ?? "Automatic") }
                    .menuStyle(.button).buttonStyle(ThemedPopUpButtonStyle()).menuIndicator(.hidden).accessibilityLabel("Player on the desktop")
            }
        }
    }
    private var playerStyle: Binding<String> {
        Binding(get: { !desktop.showsControlsOnHover ? "off" : desktop.playerStyle?.rawValue ?? "auto" }, set: { choice in
            desktop.showsControlsOnHover = choice != "off"
            if choice != "off" { desktop.playerStyle = PlayerStyle(rawValue: choice) }
        })
    }

    private var screen: some View {
        SimpleCard {
            SimpleRow(title: "Karaoke", note: extras.karaoke ? "On now" : "Sing along, full screen") {
                Button { extras.karaoke.toggle() } label: { Label(extras.karaoke ? "Stop" : "Start", systemImage: extras.karaoke ? "stop.fill" : "music.mic") }.buttonStyle(SimpleButtonStyle())
            }
            SimpleSwitch(title: "Lyrics in the menu bar", isOn: $extras.showsMenuBarLine)
            SimpleSwitch(title: Name.hideMenuBar, note: "When no windows are open", isOn: $desktop.hidesMenuBar)
            SimpleSwitch(title: DesktopInteractionRows.edgeLightTitle, note: "In the song's colours, over your windows", isOn: $desktop.lightsEdges)
            SimpleSwitch(title: "Hide the lyrics", note: "Leaves the background", isOn: $extras.lyricsHidden).disabled(extras.karaoke)
            SimpleSwitch(title: "Pause the wallpaper", last: true, isOn: $extras.wallpaperPaused)
        }
    }

    private var friends: some View {
        SimpleCard {
            SimpleSwitch(title: "Show my music on Discord", note: extras.showsDiscordPresence ? ShareStatusRow.discord(extras.discordStatus).text : nil, isOn: $extras.showsDiscordPresence)
            if extras.listenAlongAvailable {
                SimpleSwitch(title: "Listen along with friends", last: true, isOn: $extras.listenSharing)
            } else {
                SimpleRow(title: "Listen along with friends", note: "Needs setting up once", last: true) { Button("Set up…") { models.resolved.navigation.openRelaySetup() }.buttonStyle(SimpleButtonStyle()) }
            }
        }
    }

    private var mac: some View {
        SimpleCard {
            SimpleSwitch(title: "Save battery when unplugged", note: s.onBattery == .full ? nil : s.onBattery.title, isOn: battery)
            SimpleSwitch(title: Name.shortcuts, note: "From any app", isOn: $extras.shortcutsEnabled)
            SimpleSwitch(title: "Open when I log in", note: s.launchAtLoginError, isOn: $s.launchAtLogin)
            SimpleRow(title: "Guide and help", last: true) { Button("Open") { models.resolved.navigation.openGuide() }.buttonStyle(SimpleButtonStyle()) }
        }
    }
}

/// The four places, drawn as the desktop with them on it.
@MainActor
private struct PlaceTiles: View {
    @ObservedObject var options: FloatingLyricsOptions
    @State private var displays = FloatingDisplayChoice.connected().map(\.key)

    var body: some View {
        let current = LyricPlace.current(options, displays: displays)
        VStack(alignment: .leading, spacing: 10) {
            // Four of the larger are wider than the smallest windows' page.
            ViewThatFits(in: .horizontal) {
                tiles(CGSize(width: 156, height: 92), current: current)
                tiles(CGSize(width: 138, height: 82), current: current)
            }
            if current == nil {
                Text(displays.count > 1 ? "Your monitors show different things now. Choosing here sets them all; Look sets each one." : "Lyrics are off on this screen.")
                    .font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2))
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Where should lyrics show?")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in displays = FloatingDisplayChoice.connected().map(\.key) }
    }

    private func tiles(_ size: CGSize, current: LyricPlace?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(LyricPlace.allCases) { place in
                ChoiceTile(name: place.name, chosen: current == place, size: size, radius: 10, nameFont: 12.5, action: { place.choose(options, displays: displays) }) { PlacePicture(place: place) }
            }
        }
        .padding(4)
    }
}

private struct PlacePicture: View {
    let place: LyricPlace
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                SampleWallpaper()
                if place == .desktop { words(17) }
                if place != .desktop {
                    if place == .both { words(12).offset(x: -w * 0.16, y: -h * 0.36) }
                    window.frame(width: w * 0.62, height: h * 0.62).offset(x: place == .both ? w * 0.12 : 0, y: place == .both ? h * 0.10 : -h * 0.03)
                    Group {
                        if place == .title {
                            HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(Color.orange.gradient).frame(width: 13, height: 13); Text("Golden Hour").font(.system(size: 8.5, weight: .semibold)) }
                                .padding(.horizontal, 6).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.black.opacity(0.72)))
                        } else { words(10).padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.black.opacity(0.62))) }
                    }
                    .foregroundStyle(.white).offset(x: place == .title ? -w * 0.2 : place == .both ? w * 0.12 : 0, y: h * 0.33)
                }
            }
            .frame(width: w, height: h).clipped()
        }
        .environment(\.colorScheme, .dark).accessibilityHidden(true)
    }
    private func words(_ size: CGFloat) -> some View { Text("neon dreams").font(.system(size: size, weight: .heavy)).foregroundStyle(.white) }
    private var window: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(white: 0.96)).shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            .overlay(alignment: .topLeading) { HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(white: 0.72)).frame(width: 4, height: 4) } }.padding(5) }
    }
}
