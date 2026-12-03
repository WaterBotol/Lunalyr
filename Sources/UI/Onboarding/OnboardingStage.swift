import AppKit
import SwiftUI

// MARK: - Onboarding's look: "Stage" (direction C)
//
// Dark and cinematic, whatever the system appearance: the picture is the
// window. Each step opens on a real recording or still of Lunalyr, edge to
// edge under the see-through title bar, and its words sit below on near
// black, never over a lyric. Titles are SF Pro Expanded; one warm peach
// accent, taken from Sung sweep, marks progress, the chosen thing and
// Continue. Progress is a row of thin segments at the top, clear of the
// close button.
//
//   window      640 x 540; the picture from the very top
//   page        40 pt from the sides, 22 pt under the picture
//   foot        Back and Continue, 66 pt: 10 above a 34-pt row, 22 below
//   progress    7 segments 22 x 3, 4 apart, centred 13 pt from the top
//   type        titles SF Pro Expanded semibold 24 (Welcome 26), kicker 10.5
//               expanded tracked 2; text SF Pro 13, small 12, captions 11.5
//   colours     ground #09090B, ink white, ink2 white 62% (78% with Increase
//               Contrast), hairlines white 12%, grouped rows white 6%,
//               accent #FFB89E (Continue's text is black on it)
//
// Every face ships with macOS. Pictures are never darkened: no scrim, no
// fade, no text on them.

enum Onstage {
    // MARK: Colours

    static let ground = hex(0x09090B)
    static let ink = Color.white
    static let ink2 = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(white: 1, alpha: LunalyrAppearance(appearance).increaseContrast ? 0.78 : 0.62)
    })
    static let rule = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(white: 1, alpha: LunalyrAppearance(appearance).increaseContrast ? 0.4 : 0.12)
    })
    /// Behind grouped rows (the access steps).
    static let group = Color.white.opacity(0.06)
    static let accent = hex(0xFFB89E)
    /// The progress segments still to come.
    static let unlit = Color.white.opacity(0.18)

    // MARK: Measurements

    static let side: CGFloat = 40
    static let pageTop: CGFloat = 22
    /// Under the progress segments, for a step with no picture.
    static let bareTop: CGFloat = 44
    static let segment = CGSize(width: 22, height: 3)

    /// Each step's picture, from the window's top; 0: none.
    static func picture(_ step: OnboardingFlow.Step) -> CGFloat {
        switch step {
        case .welcome: return 340
        // The access list needs the room; the chat screen is in the welcome.
        case .music: return 0
        case .sound: return 112
        case .look: return 0
        case .lyrics: return 170
        // Room for the Learn tunes switch, whole.
        case .karaoke: return 214
        case .extras: return 0
        }
    }

    // MARK: Type

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold).width(.expanded) }
    static let headline = title(24)
    static let kicker = Font.system(size: 10.5, weight: .semibold).width(.expanded)
    static let body = Font.system(size: 13)
    static let small = Font.system(size: 12)
    static let caption = Font.system(size: 11.5)
    static let rowTitle = Font.system(size: 13, weight: .semibold)
    static let tab = Font.system(size: 12.5)

    static func hex(_ value: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255, opacity: alpha)
    }
}

typealias OnboardingTitleFocus = AccessibilityFocusState<OnboardingFlow.Step?>.Binding

// MARK: - The spread

/// A step: its picture, edge to edge from the window's top, then its page on
/// the dark ground. The page scrolls only if larger text makes it taller
/// than the window.
struct OnstageSpread<Picture: View, Content: View>: View {
    let step: OnboardingFlow.Step
    let picture: Picture
    let content: Content

    init(step: OnboardingFlow.Step, @ViewBuilder picture: () -> Picture, @ViewBuilder content: () -> Content) {
        self.step = step
        self.picture = picture()
        self.content = content()
    }

    var body: some View {
        let height = Onstage.picture(step)
        VStack(spacing: 0) {
            if height > 0 {
                picture
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                    .accessibilityHidden(true)
            }
            GeometryReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) { content }
                        .padding(.horizontal, Onstage.side)
                        .padding(.top, height > 0 ? Onstage.pageTop : Onstage.bareTop)
                        .padding(.bottom, LunalyrDesign.Spacing.small)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.automatic)
            }
        }
    }
}

extension OnstageSpread where Picture == EmptyView {
    init(step: OnboardingFlow.Step, @ViewBuilder content: () -> Content) {
        self.init(step: step, picture: { EmptyView() }, content: content)
    }
}

/// A page's title: SF Pro Expanded, a header, and where VoiceOver lands when
/// the step appears.
struct OnstageHeadline: View {
    let step: OnboardingFlow.Step
    let text: String
    var size: CGFloat = 24
    var focus: OnboardingTitleFocus

    var body: some View {
        Text(text)
            .font(Onstage.title(size))
            .foregroundStyle(Onstage.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused(focus, equals: step)
    }
}

/// A title with its paragraph under it: the head of most pages.
struct OnstageHead: View {
    let step: OnboardingFlow.Step
    let title: String
    let text: String
    var focus: OnboardingTitleFocus

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OnstageHeadline(step: step, text: title, focus: focus)
            OnstageText(text)
        }
    }
}

/// A paragraph in ink2.
struct OnstageText: View {
    let text: String
    var font: Font = Onstage.body

    init(_ text: String, font: Font = Onstage.body) {
        self.text = text
        self.font = font
    }

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(Onstage.ink2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small upper-case label over a block.
struct OnstageLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(Onstage.kicker)
            .tracking(1.6)
            .foregroundStyle(Onstage.ink2)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Choices

/// A row of words over a hairline, the open or chosen one in white with a
/// peach rule under it: the look step's parts, karaoke's looks, and short
/// choices (framing, readings, Discord).
struct OnstageTabs<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    var font: (Item) -> Font = { _ in Onstage.tab }
    var hint: (Item) -> String? = { _ in nil }
    let selection: Item
    let select: (Item) -> Void
    /// A hairline under the whole row (tabs) or none (a choice).
    var underline = true
    var spacing: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        OnstageFlow(spacing: spacing, lineSpacing: 8) {
            ForEach(items, id: \.self) { item in
                let chosen = item == selection
                Button {
                    select(item)
                } label: {
                    Text(title(item))
                        .font(font(item))
                        .fontWeight(chosen ? .semibold : .regular)
                        .foregroundStyle(chosen ? Onstage.ink : Onstage.ink2)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.bottom, 5)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(Onstage.accent).frame(height: 2).opacity(chosen ? 1 : 0)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(OnstagePressStyle())
                .help(hint(item) ?? title(item))
                .accessibilityLabel(title(item))
                .accessibilityHint(hint(item) ?? "")
                .accessibilityAddTraits(chosen ? [.isSelected] : [])
            }
        }
        .padding(.bottom, underline ? 1 : 0)
        .overlay(alignment: .bottom) {
            if underline { Rectangle().fill(Onstage.rule).frame(height: 1) }
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: selection)
        .accessibilityElement(children: .contain)
    }
}

/// A word or tile dims a little while pressed, so the click registers.
struct OnstagePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A picture to choose, its name under it; the chosen one ringed in peach.
struct OnstageTile<Picture: View>: View {
    let title: String
    let chosen: Bool
    let size: CGSize
    var hint: String?
    let action: () -> Void
    let picture: Picture

    init(title: String, chosen: Bool, size: CGSize, hint: String? = nil, action: @escaping () -> Void,
         @ViewBuilder picture: () -> Picture) {
        self.title = title
        self.chosen = chosen
        self.size = size
        self.hint = hint
        self.action = action
        self.picture = picture()
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(chosen ? Onstage.accent : .clear, lineWidth: 2).padding(-4))
                Text(title)
                    .font(.system(size: 11, weight: chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? Onstage.ink : Onstage.ink2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: size.width + 6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(OnstagePressStyle())
        .help(hint ?? title)
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }
}

/// Wraps its items onto as many lines as they need, bottoms aligned.
struct OnstageFlow: Layout {
    var spacing: CGFloat = 14
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * lineSpacing
        return CGSize(width: proposal.width.map { min(width, $0) } ?? width, height: height)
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

// MARK: - Rows

/// A switch at the trailing edge with its name and caption: to VoiceOver,
/// the switch named by its title, with the caption as a hint.
struct OnstageSwitch: View {
    let title: String
    var caption: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: LunalyrDesign.Spacing.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Onstage.rowTitle)
                    .foregroundStyle(Onstage.ink)
                if let caption {
                    Text(caption)
                        .font(Onstage.caption)
                        .foregroundStyle(Onstage.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityHint(caption ?? "")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A short title and its text: a fact on a page, no control.
struct OnstageNote: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Onstage.rowTitle).foregroundStyle(Onstage.ink)
            Text(text)
                .font(Onstage.small)
                .foregroundStyle(Onstage.ink2)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

/// Rows on a soft grouped fill, as System Settings groups them: for the
/// access steps' live states and fixes.
struct OnstageGroup<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Onstage.group))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
    }
}

/// A hairline between grouped rows.
struct OnstageDivider: View {
    var body: some View {
        Rectangle().fill(Onstage.rule).frame(height: 1).padding(.vertical, 10)
    }
}

/// "ⓘ macOS asks about … when you continue."
struct OnstageAsks: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(Onstage.caption)
            .foregroundStyle(Onstage.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}

/// Keeps the window dark whatever the system appearance, so AppKit's own
/// controls (switches, pop-up menus, buttons) draw for the dark ground too.
struct OnstageDarkWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> DarkWindowView { DarkWindowView() }
    func updateNSView(_ view: DarkWindowView, context: Context) {}

    final class DarkWindowView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.appearance = NSAppearance(named: Self.dark(highContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
                                                                || window?.effectiveAppearance.name.rawValue.contains("HighContrast") == true))
        }

        static func dark(highContrast: Bool) -> NSAppearance.Name {
            highContrast ? .accessibilityHighContrastDarkAqua : .darkAqua
        }
    }
}
