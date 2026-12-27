import SwiftUI

// MARK: - Where in Settings one is
//
// The owner, 24 Dec 2026: "make it nice and easy to use and simple so people
// dont get hyper confused because its so complicated". Settings is three
// places: Look, This song and App, with the few things most people change.
// Everything else is behind Advanced: the pages Settings had before
// (`SettingsPage`), as they were, and a search over every setting on them.

/// A place in the Settings window.
enum SettingsPlace: Hashable {
    case look, song, app, advanced
    /// One of the full pages, under Advanced.
    case page(SettingsPage)

    /// The sidebar's rows, top to bottom; Advanced stands at its foot.
    static let rows: [SettingsPlace] = [.look, .song, .app, .advanced]
    /// With the wallpaper alone there is no song to be about.
    static func rows(alone: Bool) -> [SettingsPlace] { alone ? rows.filter { $0 != .song } : rows }

    /// The row it is under.
    var row: SettingsPlace { if case .page = self { return .advanced }; return self }

    var title: String {
        switch self {
        case .look: return "Look"
        case .song: return "This song"
        case .app: return "App"
        case .advanced: return "Advanced"
        case .page(let page): return page.title
        }
    }
    var symbol: String {
        switch self {
        case .look: return "paintbrush.fill"
        case .song: return "music.note"
        case .app: return "macwindow"
        case .advanced: return "slider.horizontal.3"
        case .page(let page): return page.symbol
        }
    }

    /// What `custom.settingsPlace` stores.
    static let key = "custom.settingsPlace"
    var stored: String {
        switch self {
        case .look: return "look"
        case .song: return "song"
        case .app: return "app"
        case .advanced: return "advanced"
        case .page(let page): return "page." + page.rawValue
        }
    }
    init(stored: String) {
        switch stored {
        case "song": self = .song
        case "app": self = .app
        case "advanced": self = .advanced
        default:
            if stored.hasPrefix("page."), let page = SettingsPage(rawValue: String(stored.dropFirst(5))) { self = .page(page) } else { self = .look }
        }
    }

    /// Where another surface's destination opens: the simple place when it
    /// has what was asked for, else the full page.
    init(_ destination: SettingsDestination) {
        switch destination {
        case .wallpaper, .layout, .lyricStyle: self = .look
        case .timing: self = .song
        case .general, .menuBarAndShortcuts: self = .app
        case .musicResponse, .animatedCovers, .readings, .performance, .players, .about, .sharing: self = .page(SettingsPage(destination))
        }
    }
}

/// The four things to choose on Look.
enum LookTab: String, CaseIterable, Identifiable {
    case ready, lyrics, background, text
    var id: String { rawValue }
    static let key = "custom.settingsLookTab"

    var title: String {
        switch self {
        case .ready: return "Ready-made"
        case .lyrics: return "Lyrics"
        case .background: return "Background"
        case .text: return "Text"
        }
    }
    /// What is selected on the picture meanwhile.
    var object: LookObject {
        switch self {
        case .ready, .background: return .wallpaper
        case .lyrics: return .animation
        case .text: return .lyrics
        }
    }
    init(_ object: LookObject) {
        switch object {
        case .wallpaper, .covers: self = .background
        case .animation: self = .lyrics
        case .lyrics: self = .text
        }
    }
    init?(_ destination: SettingsDestination) {
        switch destination {
        case .wallpaper: self = .background
        case .layout: self = .lyrics
        case .lyricStyle: self = .text
        default: return nil
        }
    }
}

// MARK: - The sidebar

/// Three places, and Advanced at the foot. ↑ and ↓ go through them; ⌘F goes
/// to Advanced, where the search is.
@MainActor
struct SettingsSidebar: View {
    @Binding var place: SettingsPlace
    /// ⌘F: Advanced, with its search field ready to type in.
    let search: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @ObservedObject private var alone = WallpaperOnly.shared

    static let width: CGFloat = 188
    /// Room for the window's buttons above the first row.
    static let topInset: CGFloat = 50

    /// The item `step` rows from `current` among `items`, held at either
    /// end; the first (or last) when `current` isn't among them.
    static func page<Item: Equatable>(from current: Item, by step: Int, in items: [Item]) -> Item? {
        guard !items.isEmpty else { return nil }
        guard let index = items.firstIndex(of: current) else { return step < 0 ? items.last : items.first }
        return items[min(items.count - 1, max(0, index + step))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            row(.look)
            if !alone.isOn { row(.song) }
            row(.app)
            Spacer(minLength: 12)
            row(.advanced)
        }
        .padding(.horizontal, 12)
        .padding(.top, Self.topInset)
        .padding(.bottom, 14)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.studio(.sidebar))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard press.modifiers.isEmpty, let next = Self.page(from: place.row, by: press.key == .upArrow ? -1 : 1, in: SettingsPlace.rows(alone: alone.isOn)) else { return .ignored }
            place = next
            return .handled
        }
        .background {
            Button("Search Settings", action: search)
                .keyboardShortcut("f", modifiers: .command)
                .frame(width: 0, height: 0).opacity(0)
                .accessibilityHidden(true)
        }
    }

    private func row(_ row: SettingsPlace) -> some View {
        let on = place.row == row
        return Button {
            place = row
            focused = true
        } label: {
            HStack(spacing: 9) {
                Image(systemName: row.symbol).font(.system(size: 13)).frame(width: 20).accessibilityHidden(true)
                Text(row.title).font(.system(size: 13, weight: on ? .semibold : .medium)).lineLimit(1)
            }
            .foregroundStyle(on ? Color.white : row == .advanced ? Color.studio(.ink2) : Color.studio(.ink))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Color.studio(.accent) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - The pieces the simple pages are made of

/// A group of rows on a soft ground.
struct SimpleCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.studio(.control).opacity(0.62)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
    }
}

/// A row of a card: what it is, a word about it, and its control.
struct SimpleRow<Control: View>: View {
    let title: String
    var note: String?
    /// The line under it, between it and the next.
    var last = false
    @ViewBuilder let control: Control

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.studio(.ink)).fixedSize(horizontal: false, vertical: true)
                    if let note {
                        Text(note).font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                control.fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            if !last { Rectangle().fill(Color.studio(.separator)).frame(height: 1).padding(.leading, 14) }
        }
    }
}

/// A row with a switch.
struct SimpleSwitch: View {
    let title: String
    var note: String?
    var last = false
    @Binding var isOn: Bool

    var body: some View {
        SimpleRow(title: title, note: note, last: last) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Color.studio(.accent))
                .accessibilityHint(note ?? "")
        }
    }
}

/// A pill: `main` for the one that matters.
struct SimpleButtonStyle: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(main ? Color.white : Color.studio(.ink))
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(height: 28)
            .background(Capsule().fill(main ? Color.studio(.accent) : Color.studio(.ink).opacity(0.11)))
            .overlay(Capsule().strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

/// "More in Advanced ›": the full page behind a simple one.
struct MoreInAdvanced: View {
    var title = "More in Advanced"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { Text(title); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).accessibilityHidden(true) }
                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.studio(.accentText)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
