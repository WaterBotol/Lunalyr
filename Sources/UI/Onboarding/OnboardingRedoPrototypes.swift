import AppKit
import SwiftUI

// MARK: - Onboarding redo: three design directions (PROTOTYPE, not shipped)
//
// Design phase only. Three directions for a rebuilt first run, each drawn for
// three representative steps (Welcome, Look, Karaoke) at the onboarding
// window's real size, 640 x 540 with its see-through title bar. Nothing here
// is reachable from the app: the shipping flow (OnboardingFlow / OnboardingView)
// is untouched, and these views only appear in the UI snapshot harness
// (Tests/Swift/UISnapshots/OnboardingRedoSnapshots.swift, cases
// "onboarding-redo/…"). Controls are bound to constants: nothing here writes a
// setting or asks macOS for anything.
//
//   A  "System"     quiet native macOS: a Setup Assistant sidebar of steps,
//                   grouped rows, SF Pro, the system blue.
//   B  "Editorial"  a full-bleed picture band over a paper page, New York
//                   display type, typographic choice lists, Lunalyr violet.
//   C  "Stage"      always dark and cinematic: the picture is the window,
//                   SF Pro Expanded titles, one warm peach accent.
//
// Every face ships with macOS (SF Pro and its Expanded width, New York, and
// the lyric faces Avenir Next Condensed, Charter and Rockwell), so nothing is
// downloaded or bundled. Lyrics in the pictures are never darkened: UI text
// sits on its own solid ground, never on a scrim over a lyric.

enum OnboardingRedo {
    static let window = LunalyrDesign.Layout.onboarding

    /// The sample song every picture sings.
    static let song = "Golden Hour Static"
    static let artist = "Lunar Tides"
    static let lyric: [[String]] = [["Static", "on", "the", "radio,"], ["gold", "across", "the", "bay"]]

    /// Each direction's proposed steps (also in the renders' README).
    static let stepsA = ["Welcome", "Your music", "Sound", "Look", "Lyrics", "Karaoke", "Extras", "Menu bar"]
    static let stepsB = ["Welcome", "Your music", "Sound", "Look", "Lyrics", "Karaoke", "Everywhere else"]
    static let stepsC = ["Welcome", "Music", "Sound", "Look", "Lyrics", "Karaoke", "Encore"]

    /// The wallpaper types and lyric typefaces the Look steps list.
    static let wallpapers = ["Custom Mix", "Visualisers", "GPU effects", "Your wallpaper", "Music video", "Image or video"]
    static let layouts: [LyricComposition] = [.hinge, .portal, .mosaic, .textMessages]
    static let faces: [Settings.FontChoice] = [.appleMusic, .sans, .serif, .slab, .soft]

    static func hex(_ value: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255, opacity: alpha)
    }

    /// A colour that follows light and dark mode.
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = LunalyrAppearance(appearance).dark ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                           blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        })
    }
}

/// What the prototypes say. Kept apart from `OnboardingCopy`, which the
/// shipping flow and its tests own.
enum RedoCopy {
    // Welcome
    static let welcomeTitleA = "Welcome to Lunalyr"
    static let welcomeA = "The lyrics of whatever you’re playing, timed word by word, right on your desktop."
    static let sweepTitle = "Sung sweep"
    static let sweep = "Words wait in grey, then fill with soft colours from the album cover as they’re sung."
    static let backdropTitle = "Over anything"
    static let backdrop = "Your wallpaper, a visualiser, or the song’s own music video."

    static let welcomeTitleB = "Your desktop sings along."
    static let welcomeB = "Lunalyr puts the lyrics of whatever you’re playing on your desktop, timed word by word, over your wallpaper, a visualiser or the song’s own music video."
    static let welcomeB2 = "This is Sung sweep: each word waits in grey, then fills with soft colours from the album cover as it’s sung."

    static let welcomeKickerC = "Lunalyr"
    static let welcomeTitleC = "Every word, right on time."
    static let welcomeC = "Lyrics timed word by word on your desktop, over your wallpaper, a visualiser or the music video. Each word fills with the cover’s colours as it’s sung."

    // Look
    static let lookTitleA = "Look"
    static let lookA = "What sits behind the lyrics, how they’re laid out, and their typeface. All of it stays in Settings › Look."
    static let textMessages = "Text messages sets the lyrics as a chat thread and turns the wallpaper into a chat screen."
    static let videosTitle = "Music videos"
    static let videos = "Play the song’s video behind its lyrics, muted."

    static let lookTitleB = "Make it yours."
    static let lookB = "Text messages sets the lyrics as a chat thread and turns the wallpaper into the chat screen. Change any of it later in Settings › Look."

    static let lookTitleC = "Your look"
    static let lookC = "Text messages: the lyrics as a chat thread, the wallpaper as the chat screen."

    // Karaoke
    static let karaokeTitleA = "Karaoke"
    static let karaokeA = "Sing along on a TV or a second display, and get scored."
    static let karaokeRowsA: [(symbol: String, title: String, text: String)] = [
        ("menubar.rectangle", "Start from the menu bar",
         "Switch Karaoke on in Lunalyr’s menu. The lyrics go full screen on the display you pick."),
        ("textformat.size", "Five looks", "Stage, Neon, Band, Scroll and Text messages."),
        ("mic", "Scoring", "Pick the microphones that sing, and each voice gets a score."),
        ("slider.horizontal.3", "Karaoke Controls", "In the Window menu: Hear mics through the speakers, and the Cheer pad."),
        ("airplayaudio", "Sing from your iPhone", "AirPlay a song from iPhone or iPad to this Mac and its lyrics come too."),
    ]

    static let karaokeTitleB = "Sing it on the big screen."
    static let karaokeColumnsB: [(title: String, text: String)] = [
        ("Switch it on", "Karaoke in Lunalyr’s menu goes full screen on a TV or second display."),
        ("Pick a look", "Stage, Neon, Band, Scroll or Text messages."),
        ("Get scored", "Choose your mics. Hear mics and the Cheer pad are in Window › Karaoke Controls."),
    ]
    static let karaokeB = "Singing from an iPhone or iPad? AirPlay the song to this Mac and the lyrics follow."

    static let karaokeTitleC = "Karaoke night"
    static let karaokeC = "Switch Karaoke on in the menu bar and the lyrics go full screen on your TV or second display. Pick your mics to be scored; Hear mics and the Cheer pad are in Window › Karaoke Controls."
    static let karaokeLooksC = ["Stage", "Neon", "Band", "Scroll", "Text messages"]
    static let karaokeAirPlayC = "From iPhone or iPad? AirPlay the song to this Mac."
}

// MARK: - Shared pictures

/// Sung sweep's colours: grey until sung, then a step between two close
/// pastels from the cover, by the word's place on the line.
enum RedoSweep {
    static let unsung = Color.white.opacity(0.46)
    static let from = OnboardingRedo.hex(0xFFC9AE)
    static let to = OnboardingRedo.hex(0xF6B0D6)

    static func colour(_ index: Int, of count: Int) -> Color {
        let share = count > 1 ? Double(index) / Double(count - 1) : 0
        let a = NSColor(from).usingColorSpace(.sRGB) ?? .white, b = NSColor(to).usingColorSpace(.sRGB) ?? .white
        return Color(.sRGB, red: a.redComponent + (b.redComponent - a.redComponent) * share,
                     green: a.greenComponent + (b.greenComponent - a.greenComponent) * share,
                     blue: a.blueComponent + (b.blueComponent - a.blueComponent) * share, opacity: 1)
    }
}

/// Lines of the sample lyric in Sung sweep, `sung` words in (counted across
/// lines), the next one `partial` swept.
struct RedoSweepLyric: View {
    var lines: [[String]] = OnboardingRedo.lyric
    var sung: Int
    var partial: CGFloat = 0.5
    var size: CGFloat
    var alignment: HorizontalAlignment = .center
    var font: Font?

    var body: some View {
        VStack(alignment: alignment, spacing: size * 0.08) {
            ForEach(lines.indices, id: \.self) { row in
                let first = lines[..<row].reduce(0) { $0 + $1.count }
                HStack(spacing: size * 0.24) {
                    ForEach(lines[row].indices, id: \.self) { column in
                        word(lines[row][column], index: first + column, inLine: column, count: lines[row].count)
                    }
                }
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    private func word(_ text: String, index: Int, inLine: Int, count: Int) -> some View {
        let fill: CGFloat = index < sung ? 1 : (index == sung ? partial : 0)
        let type = Text(text).font(font ?? .system(size: size, weight: .heavy))
        return type.foregroundStyle(RedoSweep.unsung)
            .overlay(alignment: .leading) {
                type.foregroundStyle(RedoSweep.colour(inLine, of: count))
                    .mask(alignment: .leading) {
                        GeometryReader { proxy in Rectangle().frame(width: proxy.size.width * fill) }
                    }
            }
    }
}

/// A desktop in miniature: the sample wallpaper, a menu bar, and whatever is
/// laid over it (the lyrics).
struct RedoDesktop<Content: View>: View {
    var menuBar = true
    let content: Content

    init(menuBar: Bool = true, @ViewBuilder content: () -> Content) {
        self.menuBar = menuBar
        self.content = content()
    }

    var body: some View {
        GeometryReader { proxy in
            let bar = max(6, proxy.size.height * 0.045)
            ZStack(alignment: .top) {
                SampleWallpaper()
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                if menuBar {
                    HStack(spacing: bar * 0.7) {
                        Spacer()
                        ForEach(0..<4, id: \.self) { _ in
                            Circle().fill(.white.opacity(0.75)).frame(width: bar * 0.38, height: bar * 0.38)
                        }
                        Capsule().fill(.white.opacity(0.75)).frame(width: bar * 2.2, height: bar * 0.38)
                    }
                    .padding(.horizontal, bar)
                    .frame(height: bar)
                    .background(Color.black.opacity(0.22))
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }
}

/// The wallpaper turned chat screen, as the Text messages layout draws it:
/// a sidebar of songs, the song as the conversation, sung lines as bubbles
/// (the one being sung sweeping), backing vocals replying.
struct RedoChatScreen: View {
    var sidebar = true
    /// The Mac's menu bar along the top, when the picture is a whole desktop.
    var menuBar = false

    var body: some View {
        GeometryReader { proxy in
            let u = proxy.size.height / 100
            VStack(spacing: 0) {
                if menuBar {
                    HStack(spacing: u * 2.4) {
                        Spacer()
                        ForEach(0..<4, id: \.self) { _ in
                            Circle().fill(.white.opacity(0.7)).frame(width: u * 1.5, height: u * 1.5)
                        }
                        Capsule().fill(.white.opacity(0.7)).frame(width: u * 8, height: u * 1.5)
                    }
                    .padding(.horizontal, u * 4)
                    .frame(height: u * 5)
                    .background(OnboardingRedo.hex(0x060607))
                }
                chat(u: u, width: proxy.size.width)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    private func chat(u: CGFloat, width: CGFloat) -> some View {
            HStack(spacing: 0) {
                if sidebar {
                    VStack(alignment: .leading, spacing: u * 4) {
                        ForEach(0..<4, id: \.self) { row in
                            HStack(spacing: u * 2.5) {
                                RoundedRectangle(cornerRadius: u * 1.6, style: .continuous)
                                    .fill(row == 0 ? AnyShapeStyle(cover) : AnyShapeStyle(Color.white.opacity(0.10)))
                                    .frame(width: u * 9, height: u * 9)
                                VStack(alignment: .leading, spacing: u * 1.6) {
                                    Capsule().fill(.white.opacity(row == 0 ? 0.7 : 0.25)).frame(width: u * 14, height: u * 1.8)
                                    Capsule().fill(.white.opacity(0.18)).frame(width: u * 9, height: u * 1.6)
                                }
                            }
                        }
                        Spacer()
                    }
                    .padding(.top, u * 12)
                    .padding(.horizontal, u * 4)
                    .frame(width: width * 0.27, alignment: .leading)
                    .frame(maxHeight: .infinity)
                    .background(OnboardingRedo.hex(0x1A1A1E))
                }
                VStack(spacing: 0) {
                    HStack(spacing: u * 2.5) {
                        Circle().fill(cover).frame(width: u * 8, height: u * 8)
                        Text(OnboardingRedo.song).font(.system(size: u * 4, weight: .semibold)).foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.horizontal, u * 5)
                    .frame(height: u * 15)
                    .padding(.top, u * 4)
                    .background(OnboardingRedo.hex(0x18181B))
                    VStack(alignment: .leading, spacing: u * 2.6) {
                        Spacer(minLength: 0)
                        bubble("Wires hum, the city sleeps", u: u)
                        bubble("Static on the radio,", u: u, sweeping: true)
                        HStack {
                            Spacer()
                            Text("(radio)")
                                .font(.system(size: u * 4.4, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, u * 3.4)
                                .padding(.vertical, u * 2)
                                .background(Capsule().fill(OnboardingRedo.hex(0x0A84FF)))
                        }
                    }
                    .padding(.horizontal, u * 5)
                    .padding(.bottom, u * 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                .background(OnboardingRedo.hex(0x101012))
            }
    }

    private var cover: LinearGradient {
        LinearGradient(colors: [SampleWallpaper.rgb(0.98, 0.62, 0.38), SampleWallpaper.rgb(0.85, 0.30, 0.48),
                                SampleWallpaper.rgb(0.24, 0.16, 0.42)], startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private func bubble(_ text: String, u: CGFloat, sweeping: Bool = false) -> some View {
        Group {
            if sweeping {
                RedoSweepLyric(lines: [text.split(separator: " ").map(String.init)], sung: 2, partial: 0.6, size: u * 5.6)
            } else {
                Text(text).font(.system(size: u * 5.6, weight: .heavy)).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, u * 4)
        .padding(.vertical, u * 2.6)
        .background(RoundedRectangle(cornerRadius: u * 5, style: .continuous).fill(OnboardingRedo.hex(0x2C2C31)))
    }
}

/// A lyric layout's thumbnail `width` wide (16:9-ish): the real layout as the
/// look step draws it, or the chat screen for Text messages.
struct RedoLayoutThumb: View {
    let layout: LyricComposition
    let width: CGFloat

    var body: some View {
        let base = LunalyrDesign.Onboarding.layoutThumb
        let height = width * base.height / base.width
        Group {
            if layout == .textMessages {
                RedoChatScreen(sidebar: false)
            } else {
                LayoutThumbnail(composition: layout).scaleEffect(width / base.width)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// A karaoke screen drawn without the stage engine: the snapshot cases pass
/// the real `KaraokeStage` instead, and this stands in elsewhere.
struct RedoKaraokeTV: View {
    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [OnboardingRedo.hex(0x1A1438), OnboardingRedo.hex(0x3A1838), OnboardingRedo.hex(0x0F1A28)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading, spacing: h * 0.03) {
                    RedoSweepLyric(lines: [["We", "sing", "it", "loud", "tonight"]], sung: 2, size: h * 0.075)
                    RedoSweepLyric(lines: [["Under", "every", "city", "light"]], sung: 0, partial: 0, size: h * 0.075)
                        .padding(.leading, h * 0.25)
                }
                .padding(.bottom, h * 0.12)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Wraps its items onto as many lines as they need (B's typographic lists).
struct RedoFlow: Layout {
    var spacing: CGFloat = 14
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * lineSpacing
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + row.height - size.height), anchor: .topLeading,
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if !current.items.isEmpty && needed > width {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current = (current.items + [index], needed, max(current.height, size.height))
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - A · System

/// Direction A: quiet native macOS, like Setup Assistant and System Settings.
/// A sidebar lists every step (done ones ticked); the pane holds a title, a
/// line, one picture and grouped rows; Back and Continue sit bottom right.
enum RedoA {
    static let sidebarWidth: CGFloat = 188
    static let pad: CGFloat = 32
    static var paneWidth: CGFloat { OnboardingRedo.window.width - sidebarWidth - pad * 2 }
    static let accent = Color.studio(.accent)
    static let title = Font.system(size: 22, weight: .bold)
    static let body = Font.system(size: 13)
    static let rowTitle = Font.system(size: 13, weight: .semibold)
    static let caption = Font.system(size: 11.5)
    static let groupFill = OnboardingRedo.dynamic(light: 0xF4F4F6, dark: 0x2A2A2D)

    /// The window: sidebar, pane, buttons.
    struct Shell<Content: View>: View {
        let current: Int
        let content: Content

        init(current: Int, @ViewBuilder content: () -> Content) {
            self.current = current
            self.content = content()
        }

        var body: some View {
            HStack(spacing: 0) {
                Sidebar(current: current)
                VStack(alignment: .leading, spacing: 0) {
                    content
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        Spacer()
                        if current > 0 { Button("Back") {}.controlSize(.large) }
                        Button("Continue") {}
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)
                            .tint(RedoA.accent)
                            .frame(minWidth: 96)
                    }
                    .padding(.bottom, 20)
                }
                .padding(.horizontal, RedoA.pad)
                .padding(.top, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.studio(.window))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
        }
    }

    struct Sidebar: View {
        let current: Int

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 26, height: 26)
                    Text("Lunalyr").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.ink))
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 14)
                ForEach(OnboardingRedo.stepsA.indices, id: \.self) { index in
                    row(index)
                }
                Spacer()
            }
            .padding(.top, 50)
            .padding(.horizontal, 10)
            .frame(width: RedoA.sidebarWidth, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(Color.studio(.sidebar))
        }

        private func row(_ index: Int) -> some View {
            let isCurrent = index == current
            return HStack(spacing: 8) {
                ZStack {
                    if index < current {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(RedoA.accent)
                    } else {
                        Circle()
                            .strokeBorder(isCurrent ? RedoA.accent : Color.studio(.ink2).opacity(0.5), lineWidth: 1.5)
                            .frame(width: 13, height: 13)
                    }
                }
                .font(.system(size: 14))
                .frame(width: 16)
                Text(OnboardingRedo.stepsA[index])
                    .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(index > current ? Color.studio(.ink2) : Color.studio(.ink))
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isCurrent ? Color.studio(.sidebarSelected) : .clear))
        }
    }

    /// A title and its line.
    struct Header: View {
        let title: String
        let text: String

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(RedoA.title).foregroundStyle(Color.studio(.ink))
                Text(text).font(RedoA.body).foregroundStyle(Color.studio(.ink2)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Rows grouped on a soft fill, divided by hairlines, as System Settings does.
    struct Grouped<Content: View>: View {
        let content: Content
        init(@ViewBuilder content: () -> Content) { self.content = content() }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RedoA.groupFill))
        }
    }

    struct Hairline: View {
        var body: some View {
            Rectangle().fill(Color.studio(.separator)).frame(height: 1).padding(.leading, 12)
        }
    }

    /// A symbol, a name and a line: a row explaining a feature.
    struct InfoRow: View {
        let symbol: String
        let title: String
        let text: String

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(RedoA.accent)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(RedoA.rowTitle).foregroundStyle(Color.studio(.ink))
                    Text(text).font(RedoA.caption).foregroundStyle(Color.studio(.ink2))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: Steps

    struct Welcome: View {
        var body: some View {
            Shell(current: 0) {
                Header(title: RedoCopy.welcomeTitleA, text: RedoCopy.welcomeA)
                RedoDesktop {
                    RedoSweepLyric(sung: 5, partial: 0.55, size: 22).offset(y: 8)
                }
                .frame(width: RedoA.paneWidth, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.top, 20)
                Grouped {
                    InfoRow(symbol: "paintbrush.pointed", title: RedoCopy.sweepTitle, text: RedoCopy.sweep)
                    Hairline()
                    InfoRow(symbol: "rectangle.on.rectangle", title: RedoCopy.backdropTitle, text: RedoCopy.backdrop)
                }
                .padding(.top, 18)
            }
        }
    }

    struct Look: View {
        var body: some View {
            Shell(current: 3) {
                HStack(alignment: .top, spacing: 18) {
                    Header(title: RedoCopy.lookTitleA, text: RedoCopy.lookA)
                    RedoChatScreen()
                        .frame(width: 150, height: 94)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Grouped {
                    menuRow("Wallpaper", value: "Custom Mix", options: OnboardingRedo.wallpapers)
                    Hairline()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Layout").font(RedoA.body).foregroundStyle(Color.studio(.ink))
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(OnboardingRedo.layouts) { layout in layoutTile(layout) }
                        }
                        Text(RedoCopy.textMessages).font(RedoA.caption).foregroundStyle(Color.studio(.ink2))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    Hairline()
                    menuRow("Typeface", value: "SF Pro", options: OnboardingRedo.faces.map(OnboardingTypefaces.name))
                    Hairline()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(RedoCopy.videosTitle).font(RedoA.body).foregroundStyle(Color.studio(.ink))
                            Text(RedoCopy.videos).font(RedoA.caption).foregroundStyle(Color.studio(.ink2))
                        }
                        Spacer()
                        Toggle(RedoCopy.videosTitle, isOn: .constant(false)).labelsHidden().toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .padding(.top, 16)
                .tint(RedoA.accent)
            }
        }

        private func menuRow(_ title: String, value: String, options: [String]) -> some View {
            HStack {
                Text(title).font(RedoA.body).foregroundStyle(Color.studio(.ink))
                Spacer()
                Picker(title, selection: .constant(value)) {
                    ForEach(options, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
        }

        private func layoutTile(_ layout: LyricComposition) -> some View {
            let chosen = layout == .textMessages
            return VStack(spacing: 5) {
                RedoLayoutThumb(layout: layout, width: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(chosen ? RedoA.accent : .clear, lineWidth: 2).padding(-3))
                Text(layout.title)
                    .font(.system(size: 11, weight: chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? Color.studio(.ink) : Color.studio(.ink2))
                    .lineLimit(1)
            }
        }
    }

    struct Karaoke: View {
        var stage = AnyView(RedoKaraokeTV())

        var body: some View {
            Shell(current: 5) {
                HStack(alignment: .top, spacing: 18) {
                    Header(title: RedoCopy.karaokeTitleA, text: RedoCopy.karaokeA)
                    stage
                        .frame(width: 168, height: 94.5)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Grouped {
                    ForEach(RedoCopy.karaokeRowsA.indices, id: \.self) { index in
                        let row = RedoCopy.karaokeRowsA[index]
                        if index > 0 { Hairline() }
                        InfoRow(symbol: row.symbol, title: row.title, text: row.text)
                    }
                }
                .padding(.top, 18)
            }
        }
    }
}

// MARK: - B · Editorial

/// Direction B: a magazine spread. A full-bleed picture band runs under the
/// title bar; below it, on a paper page, a large New York title beside the
/// text, and choices as typographic lists rather than tiles. A hairline
/// progress rule and "03 / 07" sit by the buttons.
enum RedoB {
    static let paper = OnboardingRedo.dynamic(light: 0xFBF9F6, dark: 0x1B1A19)
    static let ink = OnboardingRedo.dynamic(light: 0x1A1918, dark: 0xF3F1EE)
    static let ink2 = OnboardingRedo.dynamic(light: 0x6B6762, dark: 0xA8A49E)
    static let rule = OnboardingRedo.dynamic(light: 0xE4E0DA, dark: 0x34322F)
    static let accent = Color.lunalyrAccent
    static let accentText = Color.lunalyrAccentText
    static let side: CGFloat = 40

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static let body = Font.system(size: 13.5)
    static let small = Font.system(size: 12)
    static let label = Font.system(size: 10.5, weight: .semibold)

    struct Shell<Picture: View, Content: View>: View {
        let step: Int
        let pictureHeight: CGFloat
        let picture: Picture
        let content: Content

        init(step: Int, pictureHeight: CGFloat, @ViewBuilder picture: () -> Picture, @ViewBuilder content: () -> Content) {
            self.step = step
            self.pictureHeight = pictureHeight
            self.picture = picture()
            self.content = content()
        }

        var body: some View {
            VStack(spacing: 0) {
                picture
                    .frame(width: OnboardingRedo.window.width, height: pictureHeight)
                    .clipped()
                VStack(alignment: .leading, spacing: 0) {
                    content
                    Spacer(minLength: 0)
                    footer
                }
                .padding(.horizontal, RedoB.side)
                .padding(.top, 26)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RedoB.paper)
            .ignoresSafeArea()
        }

        private var footer: some View {
            let count = OnboardingRedo.stepsB.count
            return HStack(spacing: 14) {
                Text(String(format: "%02d / %02d", step + 1, count))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(RedoB.ink2)
                ZStack(alignment: .leading) {
                    Rectangle().fill(RedoB.rule).frame(width: 120, height: 1)
                    Rectangle().fill(RedoB.accent).frame(width: 120 * CGFloat(step + 1) / CGFloat(count), height: 2)
                }
                Spacer()
                if step > 0 {
                    Button("Back") {}.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(RedoB.ink2)
                        .padding(.trailing, 8)
                }
                Button {} label: {
                    HStack(spacing: 6) {
                        Text("Continue")
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 32)
                    .background(Capsule().fill(RedoB.accent))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A small-caps label over a block.
    static func label(_ text: String) -> some View {
        Text(text.uppercased()).font(label).tracking(1.1).foregroundStyle(ink2)
    }

    // MARK: Steps

    struct Welcome: View {
        var body: some View {
            Shell(step: 0, pictureHeight: 280) {
                RedoDesktop {
                    RedoSweepLyric(sung: 5, partial: 0.55, size: 40, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 64)
                        .offset(y: 14)
                }
            } content: {
                HStack(alignment: .top, spacing: 32) {
                    Text(RedoCopy.welcomeTitleB)
                        .font(RedoB.display(32))
                        .foregroundStyle(RedoB.ink)
                        .lineSpacing(-2)
                        .frame(width: 236, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(RedoCopy.welcomeB).font(RedoB.body).foregroundStyle(RedoB.ink)
                        Text(RedoCopy.welcomeB2).font(RedoB.small).foregroundStyle(RedoB.ink2)
                    }
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    struct Look: View {
        var body: some View {
            Shell(step: 3, pictureHeight: 226) {
                RedoChatScreen(menuBar: true)
            } content: {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(RedoCopy.lookTitleB).font(RedoB.display(28)).foregroundStyle(RedoB.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(RedoCopy.lookB).font(RedoB.small).foregroundStyle(RedoB.ink2).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 200, alignment: .leading)
                    VStack(alignment: .leading, spacing: 14) {
                        list("Wallpaper", OnboardingRedo.wallpapers.prefix(5).map { ($0, Font.system(size: 13.5)) },
                             chosen: "Custom Mix")
                        list("Layout", OnboardingRedo.layouts.map { ($0.title, Font.system(size: 13.5)) } + [("6 more", .system(size: 13.5))],
                             chosen: LyricComposition.textMessages.title)
                        list("Typeface", OnboardingRedo.faces.map { (OnboardingTypefaces.name($0), OnboardingTypefaces.font($0, size: 15)) },
                             chosen: "SF Pro")
                    }
                }
            }
        }

        private func list(_ title: String, _ items: [(String, Font)], chosen: String) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                RedoB.label(title)
                RedoFlow(spacing: 14, lineSpacing: 4) {
                    ForEach(items, id: \.0) { item in
                        let isChosen = item.0 == chosen
                        Text(item.0)
                            .font(item.1)
                            .foregroundStyle(isChosen ? RedoB.accentText : (item.0.hasSuffix("more") ? RedoB.ink2 : RedoB.ink))
                            .padding(.bottom, 3)
                            .overlay(alignment: .bottom) {
                                if isChosen { Rectangle().fill(RedoB.accentText).frame(height: 1.5) }
                            }
                    }
                }
            }
        }
    }

    struct Karaoke: View {
        var stage = AnyView(RedoKaraokeTV())

        var body: some View {
            Shell(step: 5, pictureHeight: 250) {
                stage
            } content: {
                Text(RedoCopy.karaokeTitleB).font(RedoB.display(28)).foregroundStyle(RedoB.ink)
                HStack(alignment: .top, spacing: 24) {
                    ForEach(RedoCopy.karaokeColumnsB.indices, id: \.self) { index in
                        let column = RedoCopy.karaokeColumnsB[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(index + 1)").font(RedoB.display(15)).foregroundStyle(RedoB.accentText)
                            Text(column.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(RedoB.ink)
                            Text(column.text).font(RedoB.small).foregroundStyle(RedoB.ink2).lineSpacing(1.5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .padding(.top, 14)
                Text(RedoCopy.karaokeB).font(RedoB.small).foregroundStyle(RedoB.ink2)
                    .padding(.top, 12)
            }
        }
    }
}

// MARK: - C · Stage

/// Direction C: dark and cinematic whatever the system appearance. The
/// picture is the window, edge to edge; titles in SF Pro Expanded; one warm
/// peach accent taken from Sung sweep; progress as thin segments at the top.
enum RedoC {
    static let black = OnboardingRedo.hex(0x09090B)
    static let ink = Color.white
    static let ink2 = Color.white.opacity(0.62)
    static let accent = OnboardingRedo.hex(0xFFB89E)
    static let side: CGFloat = 40

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold).width(.expanded) }
    static let kicker = Font.system(size: 10.5, weight: .semibold).width(.expanded)
    static let body = Font.system(size: 13)

    struct Shell<Content: View>: View {
        let step: Int
        let content: Content

        init(step: Int, @ViewBuilder content: () -> Content) {
            self.step = step
            self.content = content()
        }

        var body: some View {
            ZStack(alignment: .top) {
                RedoC.black
                content
                progress.padding(.top, 13)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
        }

        private var progress: some View {
            HStack(spacing: 4) {
                ForEach(OnboardingRedo.stepsC.indices, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? RedoC.accent : Color.white.opacity(0.18))
                        .frame(width: 22, height: 3)
                }
            }
        }
    }

    /// Back and Continue: a quiet text button and a peach capsule.
    struct Buttons: View {
        var back = true

        var body: some View {
            HStack(spacing: 18) {
                if back {
                    Button("Back") {}.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(RedoC.ink2)
                }
                Button {} label: {
                    Text("Continue")
                        .font(.system(size: 13, weight: .semibold).width(.expanded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .frame(height: 34)
                        .background(Capsule().fill(RedoC.accent))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Welcome's stage: near-black, a haze of the cover's colours high up,
    /// the lyrics in the middle, clear of the words below.
    struct StageBackdrop: View {
        var body: some View {
            ZStack {
                RedoC.black
                RadialGradient(colors: [SampleWallpaper.rgb(0.88, 0.32, 0.52).opacity(0.55), .clear],
                               center: UnitPoint(x: 0.32, y: 0.12), startRadius: 0, endRadius: 330)
                RadialGradient(colors: [SampleWallpaper.rgb(0.42, 0.30, 0.86).opacity(0.50), .clear],
                               center: UnitPoint(x: 0.78, y: 0.22), startRadius: 0, endRadius: 300)
                RadialGradient(colors: [SampleWallpaper.rgb(0.99, 0.58, 0.34).opacity(0.28), .clear],
                               center: UnitPoint(x: 0.55, y: 0.48), startRadius: 0, endRadius: 260)
            }
        }
    }

    // MARK: Steps

    struct Welcome: View {
        var body: some View {
            Shell(step: 0) {
                ZStack(alignment: .bottomLeading) {
                    StageBackdrop()
                    RedoSweepLyric(sung: 5, partial: 0.55, size: 44)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 120)
                        .frame(maxHeight: .infinity, alignment: .top)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(RedoCopy.welcomeKickerC.uppercased()).font(RedoC.kicker).tracking(2).foregroundStyle(RedoC.accent)
                            Text(RedoCopy.welcomeTitleC).font(RedoC.title(26)).foregroundStyle(RedoC.ink).fixedSize()
                            Text(RedoCopy.welcomeC).font(RedoC.body).foregroundStyle(RedoC.ink2).lineSpacing(2)
                                .frame(width: 380, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Buttons(back: false)
                    }
                    .padding(.horizontal, RedoC.side)
                    .padding(.bottom, 30)
                }
            }
        }
    }

    struct Look: View {
        var body: some View {
            Shell(step: 3) {
                VStack(spacing: 0) {
                    RedoChatScreen(menuBar: true)
                        .frame(width: 416, height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1))
                        .padding(.top, 40)
                    HStack(alignment: .firstTextBaseline) {
                        Text(RedoCopy.lookTitleC).font(RedoC.title(20)).foregroundStyle(RedoC.ink)
                        Spacer()
                        HStack(spacing: 18) {
                            ForEach(["Wallpaper", "Layout", "Typeface", "Video"], id: \.self) { tab in
                                Text(tab)
                                    .font(.system(size: 12.5, weight: tab == "Layout" ? .semibold : .regular))
                                    .foregroundStyle(tab == "Layout" ? RedoC.ink : RedoC.ink2)
                                    .padding(.bottom, 4)
                                    .overlay(alignment: .bottom) {
                                        if tab == "Layout" { Capsule().fill(RedoC.accent).frame(height: 2) }
                                    }
                            }
                        }
                    }
                    .padding(.top, 22)
                    HStack(spacing: 12) {
                        ForEach(OnboardingRedo.layouts) { layout in
                            let chosen = layout == .textMessages
                            VStack(spacing: 6) {
                                RedoLayoutThumb(layout: layout, width: 104)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(chosen ? RedoC.accent : .clear, lineWidth: 2).padding(-4))
                                Text(layout.title).font(.system(size: 11, weight: chosen ? .semibold : .regular))
                                    .foregroundStyle(chosen ? RedoC.ink : RedoC.ink2)
                            }
                        }
                        Text("+6").font(.system(size: 13, weight: .semibold).width(.expanded)).foregroundStyle(RedoC.ink2)
                            .frame(width: 56, height: 61)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.07)))
                            .padding(.bottom, 19)
                    }
                    .padding(.top, 14)
                    Spacer(minLength: 0)
                    HStack(alignment: .center) {
                        Text(RedoCopy.lookC).font(.system(size: 12)).foregroundStyle(RedoC.ink2)
                            .frame(width: 300, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Buttons()
                    }
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, RedoC.side)
            }
        }
    }

    struct Karaoke: View {
        var stage = AnyView(RedoKaraokeTV())

        var body: some View {
            Shell(step: 5) {
                VStack(alignment: .leading, spacing: 0) {
                    stage.frame(width: OnboardingRedo.window.width, height: 300).clipped()
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(RedoCopy.karaokeTitleC).font(RedoC.title(24)).foregroundStyle(RedoC.ink)
                            Spacer()
                            // The looks as a rail of tabs, as on Look: choosing one
                            // would switch the picture above.
                            HStack(spacing: 16) {
                                ForEach(RedoCopy.karaokeLooksC, id: \.self) { look in
                                    let chosen = look == RedoCopy.karaokeLooksC[0]
                                    Text(look)
                                        .font(.system(size: 12.5, weight: chosen ? .semibold : .regular))
                                        .foregroundStyle(chosen ? RedoC.ink : RedoC.ink2)
                                        .padding(.bottom, 4)
                                        .overlay(alignment: .bottom) {
                                            if chosen { Capsule().fill(RedoC.accent).frame(height: 2) }
                                        }
                                }
                            }
                        }
                        Text(RedoCopy.karaokeC).font(RedoC.body).foregroundStyle(RedoC.ink2).lineSpacing(2)
                            .frame(width: 470, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                        Spacer(minLength: 0)
                        HStack(alignment: .center) {
                            Label(RedoCopy.karaokeAirPlayC, systemImage: "airplayaudio")
                                .font(.system(size: 12))
                                .foregroundStyle(RedoC.ink2)
                            Spacer()
                            Buttons()
                        }
                    }
                    .padding(.horizontal, RedoC.side)
                    .padding(.top, 22)
                    .padding(.bottom, 22)
                }
            }
        }
    }
}
