import AppKit
import SwiftUI

// MARK: - The guide's look: onboarding's "Stage" (direction C), as a book
//
// Always dark: near-black ground, SF Pro Expanded titles, one peach accent
// for where you are and what you can press. A sidebar of pages on the left
// (search at its top), and the page on the right: its picture edge to edge
// under the see-through title bar, then its words on the dark ground, never
// over the picture.
//
//   window    940 x 660, at least 820 x 560 (`GuideWindowController`)
//   sidebar   228 wide, 52 pt clear of the traffic lights; rows 26 high,
//             the open page white semibold with a peach bar at its edge
//   page      44 pt from the sides, text at most 620 wide; hero 300 high
//             (the app icon 220, the Discord status 150)
//   type      page titles SF Pro Expanded semibold 28, block labels as
//             onboarding's kicker; text SF Pro 13, notes 13 / 12
//
// Every picture is the app itself (`GuidePicture`); recordings play muted,
// only while the window is active, never under Reduce Motion.

/// Which page is open, what the search says, and which questions are open.
@MainActor
final class GuideModel: ObservableObject {
    @Published var topic: GuideTopic
    @Published var query = ""
    @Published var openQuestions: Set<String> = []

    init(topic: GuideTopic = .welcome) {
        self.topic = topic
    }

    /// The pages whose words contain every word typed, in book order.
    var matches: [GuideTopic] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return GuideTopic.allCases }
        return GuideTopic.allCases.filter { topic in
            let text = topic.page.searchText
            return words.allSatisfy(text.contains)
        }
    }

    func open(_ topic: GuideTopic) {
        self.topic = topic
    }
}

enum GuideLayout {
    static let window = CGSize(width: 940, height: 660)
    static let minimum = CGSize(width: 820, height: 560)
    static let sidebar: CGFloat = 228
    static let side: CGFloat = 44
    static let measure: CGFloat = 620
    static let titleBar: CGFloat = 52

    /// The tallest a page's picture gets; below that it shows whole.
    static let heroMax: CGFloat = 430

    /// A picture's width over its height, to show it whole across the page.
    @MainActor static func heroAspect(_ picture: GuidePicture) -> CGFloat? {
        switch picture {
        case .clip(let clip): return clip.aspect
        case .still(let name):
            guard let size = GuideStill.image(name)?.size, size.height > 0 else { return nil }
            return size.width / size.height
        case .layout: return 1.6
        case .appIcon, .discord: return nil
        }
    }

    @MainActor static func heroHeight(_ picture: GuidePicture, width: CGFloat) -> CGFloat {
        switch picture {
        case .appIcon: return 220
        case .discord: return 150
        default:
            let aspect = heroAspect(picture) ?? 1.6
            return min(heroMax, (width / aspect).rounded())
        }
    }
}

/// The guide's whole window.
struct GuideView: View {
    @ObservedObject var model: GuideModel

    var body: some View {
        HStack(spacing: 0) {
            GuideSidebar(model: model)
                .frame(width: GuideLayout.sidebar)
            Rectangle().fill(Onstage.rule).frame(width: 1)
            GuidePageView(page: model.topic.page, model: model)
                .id(model.topic)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Onstage.ground)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .background(OnstageDarkWindow())
        .tint(Onstage.accent)
    }
}

// MARK: - The sidebar

struct GuideSidebar: View {
    @ObservedObject var model: GuideModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Lunalyr Guide")
                .font(Onstage.title(15))
                .foregroundStyle(Onstage.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 18)
                .padding(.top, GuideLayout.titleBar)
            GuideSearchField(text: $model.query)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    let matches = model.matches
                    if matches.isEmpty {
                        Text("No page mentions “\(model.query)”.")
                            .font(Onstage.small)
                            .foregroundStyle(Onstage.ink2)
                            .padding(.horizontal, 18)
                            .padding(.top, 10)
                    }
                    ForEach(GuideSection.allCases) { section in
                        let topics = section.topics.filter(matches.contains)
                        if !topics.isEmpty {
                            OnstageLabel(section.title)
                                .padding(.horizontal, 18)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                            ForEach(topics) { topic in
                                GuideSidebarRow(topic: topic, chosen: topic == model.topic) { model.open(topic) }
                            }
                        }
                    }
                }
                .padding(.bottom, 18)
            }
            .scrollIndicators(.automatic)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.025))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Guide pages")
    }
}

struct GuideSidebarRow: View {
    let topic: GuideTopic
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(topic.shortTitle)
                .font(.system(size: 13, weight: chosen ? .semibold : .regular))
                .foregroundStyle(chosen ? Onstage.ink : Onstage.ink2)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                .padding(.leading, 18)
                .overlay(alignment: .leading) {
                    Capsule().fill(Onstage.accent).frame(width: 3, height: 16).opacity(chosen ? 1 : 0)
                        .padding(.leading, 7)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(OnstagePressStyle())
        .accessibilityLabel(topic.title)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }
}

/// A search field on the grouped fill.
struct GuideSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Onstage.ink2)
            TextField("Search the guide", text: $text)
                .textFieldStyle(.plain)
                .font(Onstage.small)
                .foregroundStyle(Onstage.ink)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Onstage.ink2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Onstage.group))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Onstage.rule, lineWidth: 1))
    }
}

// MARK: - A page

struct GuidePageView: View {
    let page: GuidePage
    @ObservedObject var model: GuideModel
    /// False draws the whole page at its own height (the snapshots).
    var scrolls = true
    /// The page's width, for the picture's height (the window's, less the sidebar).
    @State private var width: CGFloat = GuideLayout.window.width - GuideLayout.sidebar - 1
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        if scrolls {
            ScrollView(.vertical) { content }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
                .scrollIndicators(.automatic)
                .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { titleFocused = true } }
        } else {
            content
        }
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                if let hero = page.hero {
                    GuideHero(picture: hero)
                        .frame(maxWidth: .infinity)
                        .frame(height: GuideLayout.heroHeight(hero, width: width))
                        .clipped()
                }
                VStack(alignment: .leading, spacing: 0) {
                    OnstageLabel(page.topic.section.title)
                    Text(page.topic.title)
                        .font(Onstage.title(28))
                        .foregroundStyle(Onstage.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                        .padding(.top, 6)
                    OnstageText(page.lede, font: .system(size: 14.5))
                        .padding(.top, 10)
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(page.blocks.enumerated()), id: \.offset) { _, block in
                            GuideBlockView(block: block, model: model)
                        }
                    }
                    .padding(.top, 24)
                    if let next = page.topic.next {
                        GuideNextButton(topic: next) { model.open(next) }
                            .padding(.top, 36)
                    }
                }
                .frame(maxWidth: GuideLayout.measure, alignment: .leading)
                .padding(.horizontal, GuideLayout.side)
                .padding(.top, page.hero == nil ? GuideLayout.titleBar + 8 : 26)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
    }
}

/// "Next  Layouts  →" at a page's foot.
struct GuideNextButton: View {
    let topic: GuideTopic
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text("NEXT")
                    .font(Onstage.kicker)
                    .tracking(1.6)
                    .foregroundStyle(Onstage.ink2)
                HStack(spacing: 8) {
                    Text(topic.title).font(Onstage.title(15)).foregroundStyle(Onstage.accent)
                    Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Onstage.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .overlay(alignment: .top) { Rectangle().fill(Onstage.rule).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(OnstagePressStyle())
        .accessibilityLabel("Next: \(topic.title)")
    }
}

// MARK: - Pictures

/// Stills bundled for the guide and onboarding.
@MainActor
enum GuideStill {
    private static var cache: [String: NSImage?] = [:]

    nonisolated static func url(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "jpg")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Guide")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Onboarding")
    }

    static func image(_ name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        let image = url(name).flatMap(NSImage.init(contentsOf:))
        cache[name] = image
        return image
    }
}

/// A page's picture, edge to edge.
struct GuideHero: View {
    let picture: GuidePicture

    var body: some View {
        switch picture {
        case .appIcon:
            Image(nsImage: NSApp?.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 136, height: 136)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 20)
                .accessibilityHidden(true)
        case .discord:
            DiscordStatusPicture()
                .frame(width: DiscordStatusPicture.size.width + 32, height: DiscordStatusPicture.size.height + 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 24)
                .accessibilityHidden(true)
        default:
            GuidePictureView(picture: picture, cornerRadius: 0, bordered: false)
        }
    }
}

/// A picture of the app: a recording (its poster, playing while it may),
/// a still or a layout's still, filling its box.
struct GuidePictureView: View {
    let picture: GuidePicture
    var cornerRadius: CGFloat = 8
    var bordered = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunalyrRendersLiveContent) private var live
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(bordered ? Color.lunalyrContrastBorder : .clear, lineWidth: 1))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch picture {
        case .clip(let clip):
            let plays = OnboardingClip.plays(live: live, reduceMotion: reduceMotion, windowActive: activeState != .inactive)
            GeometryReader { proxy in
                let frame = clip.frame(in: proxy.size)
                ZStack(alignment: .topLeading) {
                    if let poster = clip.poster {
                        Image(nsImage: poster)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                    }
                    if let url = clip.videoURL, plays {
                        LoopingClipVideo(url: url, clip: clip)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
            .background(Color.black)
        case .still(let name):
            OnboardingStillView(image: GuideStill.image(name))
        case .layout(let composition):
            LayoutPictureTile(composition: composition)
        case .appIcon, .discord:
            GuideHero(picture: picture)
        }
    }
}

// MARK: - Blocks

struct GuideBlockView: View {
    let block: GuideBlock
    @ObservedObject var model: GuideModel
    @Environment(\.lunalyrModels) private var models

    var body: some View {
        switch block {
        case .text(let text):
            OnstageText(text)
        case .label(let text):
            OnstageLabel(text).padding(.top, 6)
        case .notes(let notes):
            GuideNotes(notes: notes)
        case .picture(let picture, let aspect, let caption):
            VStack(alignment: .leading, spacing: 8) {
                GuidePictureView(picture: picture)
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                if let caption {
                    Text(caption).font(Onstage.caption).foregroundStyle(Onstage.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .beside(let picture, let size, let notes):
            HStack(alignment: .top, spacing: 24) {
                GuidePictureView(picture: picture, cornerRadius: 10)
                    .frame(width: size.width, height: size.height)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(notes, id: \.self) { OnstageNote(title: $0.title, text: $0.text) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        case .steps(let steps):
            GuideSteps(steps: steps)
        case .code(let text):
            GuideCode(text: text)
        case .place(let path, let link):
            GuidePlace(path: path, link: link) { follow($0) }
        case .chips(let names):
            GuideChips(names: names)
        case .tip(let text):
            OnstageGroup {
                Label {
                    Text(text).font(Onstage.small).foregroundStyle(Onstage.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lightbulb").foregroundStyle(Onstage.accent)
                }
            }
        case .layouts:
            GuideLayouts()
        case .typefaces:
            GuideTypefaces()
        case .karaokeLooks:
            GuideKaraokeLooks()
        case .keyboardShortcuts:
            GuideKeyboardShortcuts()
        case .intents:
            GuideChips(names: GuideBook.intentTitles)
        case .sources:
            GuideSources()
        case .permissions(let rows):
            GuidePermissions(rows: rows) { follow(.system($0)) }
        case .faq(let questions):
            GuideFAQ(questions: questions, model: model)
        }
    }

    /// Only ever from a button the person clicked.
    private func follow(_ link: GuideLink) {
        let navigation = models.resolved.navigation
        switch link {
        case .settings(let destination): navigation.openSettings(destination)
        case .system(let pane): navigation.openSystemSettings(pane)
        case .karaokeControls: KaraokeControlsWindowController.shared.show()
        case .releases: navigation.openURL(GuideLink.releasesURL)
        case .bugReport: navigation.openURL(GuideLink.bugReportURL)
        }
    }
}

/// Facts in two columns.
struct GuideNotes: View {
    let notes: [GuideNote]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 28, verticalSpacing: 16) {
            ForEach(Array(stride(from: 0, to: notes.count, by: 2)), id: \.self) { index in
                GridRow {
                    OnstageNote(title: notes[index].title, text: notes[index].text)
                    if index + 1 < notes.count {
                        OnstageNote(title: notes[index + 1].title, text: notes[index + 1].text)
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
            }
        }
    }
}

/// Numbered steps, the numbers in peach.
struct GuideSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(Onstage.title(13))
                        .foregroundStyle(Onstage.accent)
                        .frame(width: 16, alignment: .trailing)
                    Text(step)
                        .font(Onstage.body)
                        .foregroundStyle(Onstage.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A Terminal command: selectable, monospaced, with Copy.
struct GuideCode: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Onstage.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            }
            .controlSize(.small)
            .help("Copy to paste into Terminal")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Onstage.rule, lineWidth: 1))
    }
}

/// Where a setting is, and a peach button that goes there.
struct GuidePlace: View {
    let path: String
    let link: GuideLink?
    let follow: (GuideLink) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Onstage.ink2)
                .accessibilityHidden(true)
            Text(path)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Onstage.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let link {
                Button(link.title) { follow(link) }
                    .buttonStyle(GuideLinkStyle())
            }
        }
    }
}

/// A word button in peach, dimming while pressed.
struct GuideLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Onstage.accent)
            .lineLimit(1)
            .fixedSize()
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Names in soft chips that wrap.
struct GuideChips: View {
    let names: [String]

    var body: some View {
        OnstageFlow(spacing: 8, lineSpacing: 8) {
            ForEach(names, id: \.self) { name in
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Onstage.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Onstage.group))
                    .overlay(Capsule().strokeBorder(Onstage.rule, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Blocks read from the app

/// Every layout's still, three to a row, its name and what it does.
struct GuideLayouts: View {
    private let columns = [GridItem(.adaptive(minimum: 176, maximum: 260), spacing: 18, alignment: .top)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            ForEach(LyricComposition.allCases) { composition in
                VStack(alignment: .leading, spacing: 7) {
                    GuidePictureView(picture: .layout(composition), cornerRadius: 7)
                        .aspectRatio(1.6, contentMode: .fit)
                    Text(composition.title).font(Onstage.rowTitle).foregroundStyle(Onstage.ink)
                    Text(composition.detail)
                        .font(Onstage.caption)
                        .foregroundStyle(Onstage.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The sample line in each typeface the welcome offers.
struct GuideTypefaces: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(OnboardingTypefaces.offered(), id: \.self) { choice in
                HStack(alignment: .firstTextBaseline) {
                    Text("Every summer goes too fast")
                        .font(OnboardingTypefaces.font(choice, size: 22))
                        .foregroundStyle(Onstage.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 12)
                    Text(OnboardingTypefaces.name(choice))
                        .font(Onstage.caption)
                        .foregroundStyle(Onstage.ink2)
                }
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(Onstage.rule).frame(height: 1) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OnboardingTypefaces.name(choice))
            }
        }
    }
}

/// Karaoke's looks, with what each is.
struct GuideKaraokeLooks: View {
    var body: some View {
        GuideNotes(notes: KaraokeLook.allCases.map { GuideNote($0.title, Self.detail($0)) })
    }

    static func detail(_ look: KaraokeLook) -> String {
        switch look {
        case .stage: return "Two staggered lines in karaoke blue, with a 3-2-1 countdown into each verse."
        case .neon: return "White tube letters that glow pink as they’re sung."
        case .band: return "Gold, on a dark band along the foot, the next line under it."
        case .scroll: return "Rolling lines in your own lyric colours."
        case .textMessages: return "The chat thread, each bubble swept as it’s sung."
        }
    }
}

/// The global shortcuts, each with its keys as keycaps, and whether it is on.
struct GuideKeyboardShortcuts: View {
    @Model(\.hotkeys) private var hotkeys
    @Model(\.extras) private var extras

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(GlobalHotkeys.Action.allCases) { action in
                HStack(spacing: 12) {
                    Text(action.title)
                        .font(Onstage.body)
                        .foregroundStyle(Onstage.ink)
                    if !action.isOnByDefault {
                        Text("switch on to use")
                            .font(Onstage.caption)
                            .foregroundStyle(Onstage.ink2)
                    }
                    Spacer(minLength: 12)
                    if let shortcut = GlobalHotkeys.shortcut(for: action) {
                        GuideKeys(keys: hotkeys.modifiers.symbols.map(String.init) + [GlobalHotkeys.keyName(shortcut)])
                    }
                }
                .padding(.vertical, 7)
                .overlay(alignment: .bottom) { Rectangle().fill(Onstage.rule).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
            Text(extras.shortcutsEnabled ? "Shortcuts are on." : "Shortcuts are off: turn on Use global shortcuts first.")
                .font(Onstage.caption)
                .foregroundStyle(Onstage.ink2)
                .padding(.top, 8)
        }
    }
}

/// Keys as small caps.
struct GuideKeys: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Onstage.ink)
                    .frame(minWidth: 22, minHeight: 22)
                    .padding(.horizontal, 3)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.09)))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Onstage.rule, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys.joined())
    }
}

/// The lyric sources in their recommended order, two columns.
struct GuideSources: View {
    var body: some View {
        let sources = LyricSourceOptions.recommendedOrder
        let half = (sources.count + 1) / 2
        HStack(alignment: .top, spacing: 28) {
            column(Array(sources.prefix(half)), from: 1)
            column(Array(sources.dropFirst(half)), from: half + 1)
        }
    }

    private func column(_ sources: [LyricSourceID], from first: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sources.enumerated()), id: \.element) { index, source in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(first + index)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Onstage.accent)
                        .frame(width: 16, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(source.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Onstage.ink)
                        Text(source.timing).font(Onstage.caption).foregroundStyle(Onstage.ink2)
                    }
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Each permission on the grouped fill, with the pane that changes it.
struct GuidePermissions: View {
    let rows: [GuidePermission]
    let open: (SystemSettingsPane) -> Void

    var body: some View {
        OnstageGroup {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { OnstageDivider() }
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Onstage.accent)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(row.name).font(Onstage.rowTitle).foregroundStyle(Onstage.ink)
                            Text(row.need).font(Onstage.caption).foregroundStyle(Onstage.ink2)
                        }
                        Text(row.text).font(Onstage.small).foregroundStyle(Onstage.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if let pane = row.pane {
                        Button("Open") { open(pane) }
                            .buttonStyle(GuideLinkStyle())
                            .help("Opens this pane of System Settings")
                            .accessibilityLabel("Open \(row.name) in System Settings")
                    }
                }
            }
        }
    }
}

/// Questions that open to their answers.
struct GuideFAQ: View {
    let questions: [GuideQuestion]
    @ObservedObject var model: GuideModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(questions) { question in
                let open = model.openQuestions.contains(question.id)
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        withAnimation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion)) {
                            if open { model.openQuestions.remove(question.id) } else { model.openQuestions.insert(question.id) }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text(question.question)
                                .font(Onstage.rowTitle)
                                .foregroundStyle(Onstage.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(open ? Onstage.accent : Onstage.ink2)
                                .rotationEffect(.degrees(open ? 90 : 0))
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(OnstagePressStyle())
                    .accessibilityAddTraits(open ? [.isSelected] : [])
                    .accessibilityHint(open ? "Hides the answer" : "Shows the answer")
                    if open {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(question.answer.enumerated()), id: \.offset) { _, block in
                                GuideBlockView(block: block, model: model)
                            }
                        }
                        .padding(.bottom, 14)
                    }
                }
                .overlay(alignment: .bottom) { Rectangle().fill(Onstage.rule).frame(height: 1) }
            }
        }
    }
}
