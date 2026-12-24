import SwiftUI

// MARK: - Advanced
//
// Every setting there is: the full pages, and a search over all of them.

@MainActor
struct AdvancedPage: View {
    let open: (SettingsPage) -> Void
    /// Changes when ⌘F asks for the search field.
    let searchRequest: Int
    @State private var query = ""
    @FocusState private var searching: Bool

    /// The full pages in the order they are listed, with what is on each.
    static let pages: [(page: SettingsPage, title: String, about: String)] = [
        (.wallpaper, "Wallpaper", "Visualisers, music videos, patterns"),
        (.typography, "Text and colour", "Fonts, sweep colours, shadows, titles"),
        (.animation, "Word effects", "Entrances, symbols, action words"),
        (.lyrics, "Timing and sources", "Where lyrics come from, offsets"),
        (.readings, "Readings and translation", "Languages, tone marks"),
        (.covers, "Animated covers", "Moving album art from Apple Music"),
        (.general, "General and shortcuts", "Players, menu bar, keys, updates"),
        (.share, "Discord and sharing", "Status, listen along, lyric cards"),
        (.performance, "Performance", "Frame rate, battery, sound problems"),
    ]
    static func title(_ page: SettingsPage) -> String { pages.first { $0.page == page }?.title ?? page.title }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Advanced").font(.system(size: 22, weight: .bold)).foregroundStyle(Color.studio(.ink)).accessibilityAddTraits(.isHeader)
                field
                if query.trimmingCharacters(in: .whitespaces).isEmpty { cards } else { results }
            }
            .padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 24)
            .frame(maxWidth: 940, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.studio(.window))
        .onAppear { if searchRequest > 0 { searching = true } }
        .onChange(of: searchRequest) { _, _ in searching = true }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Color.studio(.ink2)).accessibilityHidden(true)
            TextField("Search every setting", text: $query, prompt: Text("Search every setting").foregroundStyle(Color.studio(.ink2)))
                .textFieldStyle(.plain).font(.system(size: 14)).focused($searching)
                .onSubmit { if let first = SettingsCatalogue.search(query).first { open(first.page) } }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.studio(.ink2)).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.studio(.searchFill)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
    }

    private var cards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(Self.pages, id: \.page) { item in
                Button { open(item.page) } label: { AdvancedCard(symbol: item.page.symbol, title: item.title, about: item.about) }.buttonStyle(ChoiceTilePressStyle())
            }
        }
    }

    @ViewBuilder private var results: some View {
        let found = Array(SettingsCatalogue.search(query).prefix(40))
        if found.isEmpty {
            Text("Nothing is called “\(query)”. Try another word for it.").font(.system(size: 13)).foregroundStyle(Color.studio(.ink2))
        } else {
            SimpleCard {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, entry in
                    Button { open(entry.page) } label: {
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Image(systemName: entry.page.symbol).font(.system(size: 13)).foregroundStyle(Color.studio(.accentText)).frame(width: 22).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.studio(.ink))
                                    Text("\(Self.title(entry.page)) › \(entry.section)").font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2))
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.studio(.ink2)).accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            if index < found.count - 1 { Rectangle().fill(Color.studio(.separator)).frame(height: 1).padding(.leading, 48) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct AdvancedCard: View {
    let symbol: String, title: String, about: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Color.studio(.accentText)).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.studio(.ink))
                Text(about).font(LunalyrDesign.Studio.TypeScale.caption).foregroundStyle(Color.studio(.ink2)).lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.studio(.ink2)).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).frame(height: 62)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.studio(.control).opacity(0.62)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A full page under Advanced, with the way back above it.
@MainActor
struct AdvancedDetail: View {
    let page: SettingsPage
    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    let scrollRequest: SettingsScrollRequest?
    let select: (SettingsPage) -> Void
    let back: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(action: back) {
                    HStack(spacing: 4) { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)); Text("Advanced") }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.accentText)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).keyboardShortcut("[", modifiers: .command).help("Back to Advanced (⌘[)")
                Text("› \(AdvancedPage.title(page))").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.studio(.ink2)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22).frame(height: 40)
            .background(LookObject(page: page) == nil ? Color.studio(.window) : Color.studio(.canvas))
            SettingsDetail(page: page, previewDisplay: previewDisplay, scrollRequest: scrollRequest, select: select)
        }
    }
}
