import AppKit
import SwiftUI

// MARK: - The guide's look
//
// Settings' own: its sidebar, its colours, its cards and buttons, so it
// follows light, dark and Increase Contrast with it. A list of pages on the
// left; on the right a title, a film where one helps, and a few sentences.

/// Which page is open.
@MainActor
final class GuideModel: ObservableObject {
    @Published var topic: GuideTopic

    init(topic: GuideTopic = .look) { self.topic = topic }

    /// ↑ and ↓ in the list, held at either end.
    func move(by step: Int) {
        if let next = SettingsSidebar.page(from: topic, by: step, in: GuideTopic.allCases) { topic = next }
    }
}

enum GuideLayout {
    static let window = CGSize(width: 880, height: 680)
    static let minimum = CGSize(width: 780, height: 520)
    static let sidebar: CGFloat = 246
    static let side: CGFloat = 36
    /// The widest the words, and a film, get.
    static let measure: CGFloat = 560
    static let titleBar: CGFloat = 50
}

/// The guide's whole window.
struct GuideView: View {
    @ObservedObject var model: GuideModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            GuideSidebar(model: model)
            GuidePageView(page: model.topic.page)
                .id(model.topic)
                .transition(.opacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: model.topic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.studio(.window))
        .ignoresSafeArea()
        .tint(Color.studio(.accent))
    }
}

/// Follows a page's button. Only ever because the person clicked it.
@MainActor
private func follow(_ link: GuideLink, _ models: LunalyrModels?) {
    let navigation = models.resolved.navigation
    switch link {
    case .settings(let destination): navigation.openSettings(destination)
    case .system(let pane): navigation.openSystemSettings(pane)
    case .karaokeControls: KaraokeControlsWindowController.shared.show()
    case .help: navigation.openURL(GuideLink.helpURL)
    case .bugReport: navigation.openURL(GuideLink.bugReportURL)
    case .listenAlong: navigation.openRelaySetup()
    case .relay: navigation.openURL(GuideLink.relayURL)
    }
}

// MARK: - The sidebar

/// The pages in their groups; at the foot, more help and a way to report a
/// problem. ↑ and ↓ go through the pages.
struct GuideSidebar: View {
    @ObservedObject var model: GuideModel
    @Environment(\.lunalyrModels) private var models
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(GuideSection.allCases) { section in
                        Text(section.title)
                            .font(LunalyrDesign.Studio.TypeScale.sidebarGroup)
                            .foregroundStyle(Color.studio(.ink2))
                            .accessibilityAddTraits(.isHeader)
                            .padding(.leading, 10)
                            .padding(.top, section == GuideSection.allCases.first ? 0 : 12)
                            .padding(.bottom, 4)
                        ForEach(section.topics) { row($0) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard press.modifiers.isEmpty else { return .ignored }
                model.move(by: press.key == .upArrow ? -1 : 1)
                return .handled
            }
            .onAppear { focused = true }
            VStack(alignment: .leading, spacing: 9) { link(.help); link(.bugReport) }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
        }
        .padding(.top, GuideLayout.titleBar)
        .frame(width: GuideLayout.sidebar)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.studio(.sidebar))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Guide pages")
    }

    private func row(_ topic: GuideTopic) -> some View {
        let on = topic == model.topic
        return Button {
            model.topic = topic
            focused = true
        } label: {
            Text(topic.title)
                .font(.system(size: 13, weight: on ? .semibold : .medium))
                .foregroundStyle(on ? Color.white : Color.studio(.ink))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 27)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.studio(.accent) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func link(_ link: GuideLink) -> some View {
        Button(link.title) { follow(link, models) }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.studio(.accentText))
            .help("Opens GitHub in your browser")
    }
}

// MARK: - A page

struct GuidePageView: View {
    let page: GuidePage
    /// False draws the whole page at its own height (the snapshots).
    var scrolls = true
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        if scrolls {
            ScrollView(.vertical) { content }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { titleFocused = true } }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.topic.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color.studio(.ink))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            if let clip = page.shownClip {
                AppClipView(clip: clip)
                    .aspectRatio(clip.size.width / clip.size.height, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.studio(.separator), lineWidth: 1))
                    .padding(.top, 14)
            }
            VStack(alignment: .leading, spacing: 11) {
                ForEach(Array(page.blocks.enumerated()), id: \.offset) { _, block in GuideBlockView(block: block) }
            }
            .padding(.top, page.shownClip == nil ? 12 : 18)
        }
        .frame(maxWidth: GuideLayout.measure, alignment: .leading)
        .padding(.horizontal, GuideLayout.side)
        .padding(.top, GuideLayout.titleBar - 6)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Words with **bold** in them, for reading.
private struct GuideText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
            .font(.system(size: 14))
            .lineSpacing(3)
            .foregroundStyle(Color.studio(.ink))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GuideBlockView: View {
    let block: GuideBlock
    @Environment(\.lunalyrModels) private var models

    var body: some View {
        switch block {
        case .text(let text): GuideText(text)
        case .heading(let text):
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.studio(.ink))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 14)
        case .steps(let steps): GuideSteps(steps: steps)
        case .code(let text): GuideCode(text: text)
        case .link(let link):
            Button(link.title) { follow(link, models) }.buttonStyle(SimpleButtonStyle()).padding(.top, 3)
        case .shortcuts: GuideShortcuts()
        case .browsers:
            let installed = PlayerKind.browsers.filter(models.resolved.installedPlayers.contains)
            ForEach(GuideBlock.steps(for: installed.isEmpty ? PlayerKind.browsers : installed), id: \.self) { GuideText($0) }
        case .permissions(let rows): GuidePermissions(rows: rows) { follow(.system($0), models) }
        }
    }
}

/// Numbered steps.
private struct GuideSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text("\(index + 1).")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.studio(.ink2))
                    GuideText(step)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A Terminal command: selectable, monospaced, with Copy.
private struct GuideCode: View {
    let text: String
    @State private var copied = false

    var body: some View {
        SimpleCard {
            HStack(alignment: .center, spacing: 12) {
                Text(text)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color.studio(.ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + LunalyrDesign.Motion.Hold.confirm) { copied = false }
                }
                .buttonStyle(SimpleButtonStyle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }
}

/// The global shortcuts with their keys, and which have a switch to turn on.
private struct GuideShortcuts: View {
    @Model(\.hotkeys) private var hotkeys

    var body: some View {
        SimpleCard {
            let actions = GlobalHotkeys.Action.allCases
            ForEach(actions) { action in
                SimpleRow(title: action.title, note: action.isOnByDefault ? nil : "Off until you turn it on", last: action == actions.last) {
                    if let shortcut = GlobalHotkeys.shortcut(for: action) {
                        Text(hotkeys.modifiers.symbols + GlobalHotkeys.keyName(shortcut))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.studio(.ink2))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Each permission, with a button to the pane that changes it.
private struct GuidePermissions: View {
    let rows: [GuidePermission]
    let open: (SystemSettingsPane) -> Void

    var body: some View {
        SimpleCard {
            ForEach(rows, id: \.self) { row in
                SimpleRow(title: row.name, note: row.text, last: row == rows.last) {
                    Button("Open") { open(row.pane) }
                        .buttonStyle(SimpleButtonStyle())
                        .accessibilityLabel("Open \(row.name) in System Settings")
                }
            }
        }
    }
}
