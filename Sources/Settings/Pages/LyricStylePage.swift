import SwiftUI

/// The Text inspector: the Looks (or, in the Floating view, what the
/// Floating style is), then the style (layout notes and remembered styles),
/// size and place, the typeface, the colours, how the lyrics stay readable
/// and what shows with them. Each section's rarer options are under More
/// options. The typeface is chosen on the canvas (`TypefaceChoices`), the
/// layout under Layout.
/// How the words move is on Animation (`AnimationPage`).
@MainActor
struct LyricStylePage: View {
    @Model(\.settings) private var s
    @State private var familyDraft = ""
    @ObservedObject private var floating: FloatingLyricsOptions

    init(floating: FloatingLyricsOptions? = nil) {
        self.floating = floating ?? .shared
    }

    /// The layout the controls read from. Custom Mix saves them for every
    /// layout it picks; Scattered, its general-purpose pick, stands in when
    /// reading them back.
    private var style: LyricComposition { s.lyricComposition ?? .scattered }
    private var automatic: Bool { s.lyricComposition == nil }

    var body: some View {
        LookInspectorForm {
            if floating.isFloating {
                InspectorTitle(title: "Floating lyrics",
                               subtitle: "The Floating style, for every floating window. The desktop lyrics keep their own.")
                    .revealRow()
            } else {
                LooksSection()
                    .revealRow()
                InspectorTitle(title: "Text")
            }
            DisplayLyricsSection(options: floating)
            styleSection
            sizeAndPlace
            typeface
            LyricColourSection()
            ReadabilitySection(floating: floating.isFloating ? floating : nil)
            shownWithLyrics
        }
        // Sub-options glide in and out with the choice that shows them.
        .lunalyrReveal(s.lyricComposition)
        .lunalyrReveal(floating.surface)
        .lunalyrReveal(rotateLayouts)
        .lunalyrReveal(backingLayer)
        .lunalyrReveal(s.fontVariety)
        .lunalyrReveal(keepsOpeningTitle)
        .lunalyrReveal(showOpeningTitle)
        .lunalyrReveal(s.fontChoice)
        .lunalyrReveal(s.googleFontState)
        .onAppear { familyDraft = s.googleFontFamily }
        .onChange(of: s.googleFontFamily) { _, family in familyDraft = family }
    }

    @AppStorage(LyricLayoutRotation.enabledKey) private var rotateLayouts = true
    @AppStorage(BackingVocals.settingKey) private var backingLayer = true
    @AppStorage(BackingVocals.styleKey) private var backingStyle = ShippedDefaults.backingVocalStyle.rawValue
    @AppStorage(LyricCreditCues.settingKey) private var showCredits = true
    @AppStorage(OpeningTitle.settingKey) private var showOpeningTitle = true
    @AppStorage(OpeningTitle.coverKey) private var showOpeningCover = true
    @AppStorage(OpeningTitle.alwaysKey) private var keepsOpeningTitle = ShippedDefaults.openingTitleAlways
    @AppStorage(OpeningTitle.customColoursKey) private var titleCustomColours = false
    @AppStorage(OpeningTitle.titleColourKey) private var titleColourHex = OpeningTitle.whiteHex
    @AppStorage(OpeningTitle.artistColourKey) private var artistColourHex = OpeningTitle.whiteHex
    @AppStorage(OpeningTitle.albumColourKey) private var albumColourHex = OpeningTitle.whiteHex
    @AppStorage(OpeningTitle.Placement.leftKey) private var titleLeft: Double?
    @AppStorage(OpeningTitle.Placement.liftKey) private var titleLift: Double?
    @AppStorage(OpeningTitle.Placement.scaleKey) private var titleScale: Double?
    @AppStorage(OpeningTitle.strengthKey) private var titleStrength: Double = ShippedDefaults.openingTitleStrength
    @ObservedObject private var rotation = LyricLayoutRotation.shared

    /// What the chosen layout does, a style remembered for this song, the
    /// remembered-styles menu, and the rotation's counts (the switch for it
    /// sits by the layout tiles) under More options.
    private var styleSection: some View {
        InspectorSection("Style") {
            InspectorCaption(automatic ? WorkspaceCopy.automaticLayoutDetail : style.detail)
            RememberedStyleNote(aspect: .layout)
            LyricStyleMemorySection()
            if automatic && rotateLayouts {
                MoreOptions {
                    Text("Layouts in the rotation")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.studio(.ink2))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(LyricLayoutRotation.order) { layout in
                        Stepper(value: Binding(get: { rotation.count(for: layout) },
                                               set: { rotation.setCount($0, for: layout) }),
                                in: 0...LyricLayoutRotation.maximumCount) {
                            HStack {
                                Text(layout.title)
                                Spacer()
                                Text(rotationLabel(rotation.count(for: layout)))
                                    .lunalyrText(.caption)
                            }
                        }
                    }
                    InspectorCaption("Songs in a row per layout. 0 leaves one out.", more: "How many songs in a row each layout gets before the next one. 0 leaves a layout out.")
                }
                .revealRow()
            }
        }
    }

    private func rotationLabel(_ count: Int) -> String {
        if count == 0 { return "Never" }
        return count == 1 ? "1 song" : "\(count) songs in a row"
    }

    /// Lyric size on the desktop; in the Floating view, the window's size
    /// and place.
    private var sizeAndPlace: some View {
        InspectorSection("Size and place", value: floating.isFloating ? floating.placement.title : nil) {
            if floating.isFloating {
                FloatingSizeAndPlace(options: floating)
            } else {
                ValueSlider("Lyric size", value: $s.lyricScale, in: LyricSizeDrag.range, step: 0.01,
                            format: SettingsFormat.percent)
                    .help("Drag a corner of the line on the picture to change it there too")
            }
        }
    }

    /// The layers shown with the lyrics: the song title as one choice, the
    /// rest checkboxes, as related options; Title strength, how backing
    /// vocals move and Editorial typography under More options.
    /// A colour well for one line of the song title, kept as a hex string.
    private func titleColourWell(_ label: String, hex: Binding<String>) -> some View {
        ColorPicker(label, selection: Binding(
            get: { LyricColourOptions.oklab(hex: hex.wrappedValue).map { Perceptual.color($0) } ?? .white },
            set: { hex.wrappedValue = LyricColourOptions.hex($0) ?? OpeningTitle.whiteHex }),
                    supportsOpacity: false)
            .fixedSize()
    }

    /// "Song title": the two stored switches (`OpeningTitle.settingKey`,
    /// `alwaysKey`) as one choice. Off leaves "whole song" as it was, so
    /// turning the title back on returns to the last choice's keys as set.
    private var songTitle: Binding<SongTitleShowing> {
        Binding(get: { SongTitleShowing(shows: showOpeningTitle, keeps: keepsOpeningTitle) },
                set: { choice in
                    switch choice {
                    case .off: showOpeningTitle = false
                    case .atStart: showOpeningTitle = true; keepsOpeningTitle = false
                    case .wholeSong: showOpeningTitle = true; keepsOpeningTitle = true
                    }
                })
    }

    private var shownWithLyrics: some View {
        InspectorSection("Shown with the lyrics") {
            ChoiceMenu("Song title", selection: songTitle, selectedTitle: \.title) {
                ForEach(SongTitleShowing.allCases) { Text($0.title).tag($0) }
            }
            .help("At the start: the title and artist appear low on the left as the song begins, in the lyrics’ typeface, and leave before the first line is sung. Whole song: the title stays, quieter once the singing starts, so you always know what’s playing; with floating lyrics, in the song title card.")
            VStack(alignment: .leading, spacing: 7) {
                Toggle("Show the album cover", isOn: $showOpeningCover)
                    .padding(.leading, 23)
                    .disabled(!showOpeningTitle)
                Toggle("Use my own title colours", isOn: $titleCustomColours)
                    .padding(.leading, 23)
                    .disabled(!showOpeningTitle)
                    .help("The song title is white and glows white. Turn this on to pick a colour for the title, the artist and the album; each line glows in its own colour. The lyrics’ colour never changes it.")
                if titleCustomColours && showOpeningTitle {
                    HStack(spacing: 14) {
                        titleColourWell("Title", hex: $titleColourHex)
                        titleColourWell("Artist", hex: $artistColourHex)
                        titleColourWell("Album", hex: $albumColourHex)
                    }
                    .padding(.leading, 46)
                    .revealRow()
                }
                if floating.isFloating {
                    Toggle("Show the floating lyrics", isOn: Binding(
                        get: { floating.showsLyrics },
                        set: { shows in
                            // Something has to be left to float.
                            if !shows { showOpeningTitle = true }
                            floating.showsLyrics = shows
                        }))
                        .help("Turn this off to float only the song title card. It then stays for the whole song, and shows for songs without lyrics too. The lyrics on the desktop don’t change.")
                        .revealRow()
                    // The floating lyrics' card has a window of its own.
                    Toggle("Show the song title card", isOn: $floating.showsTitleCard)
                        .padding(.leading, 23)
                        .disabled(!showOpeningTitle || !floating.showsLyrics)
                        .help("The song title floats in a small window of its own, just above the lyrics to begin with. Drag it on the picture, or with Edit position, to put it anywhere; drag its corner to resize it. When it’s small, it becomes a single line.")
                        .revealRow()
                }
                Button("Reset title position") {
                    if floating.isFloating {
                        floating.resetTitleFrames()
                    } else {
                        titleLeft = nil
                        titleLift = nil
                        titleScale = nil
                    }
                }
                .padding(.leading, 23)
                .disabled(!showOpeningTitle || (floating.isFloating ? !floating.titleIsPlacedByHand
                    : OpeningTitle.Placement.resolved(left: titleLeft, lift: titleLift, scale: titleScale).isStandard))
                .help(floating.isFloating
                      ? "Puts the song title card back just above the floating lyrics, at its usual size, on every display."
                      : "Drag the song title on the picture to move it, or its corner to resize it. This puts it back low on the left at its usual size.")
                Toggle("Show credits in the background", isOn: $showCredits)
                    .help("Lines like “Produced by: …” appear one at a time behind the lyrics.")
                Toggle("Backing vocals in the background", isOn: $backingLayer)
                    .help("Bracketed backing words like (oh oh) sit small and soft behind the lead.")
            }
            .toggleStyle(StudioCheckboxStyle())
            // Editorial typography moved to Typeface › Font variety (C4), so
            // what is left here comes and goes with its switch.
            if (keepsOpeningTitle && showOpeningTitle) || backingLayer {
                MoreOptions {
                    shownWithLyricsMore
                }
                .revealRow()
            }
        }
    }

    @ViewBuilder private var shownWithLyricsMore: some View {
        if keepsOpeningTitle && showOpeningTitle {
            ValueSlider("Title strength", value: $titleStrength, in: OpeningTitle.strengthRange, step: 0.01,
                        format: SettingsFormat.percent)
                .help("How strong the song title stays once the singing has started. 100% keeps it fully solid.")
                .revealRow()
        }
        if backingLayer {
            ChoiceMenu("Backing vocals animate like", selection: $backingStyle,
                       selectedTitle: { $0.isEmpty ? "The lead’s layout" : (LyricComposition.saved($0)?.title ?? "The lead’s layout") }) {
                Text("The lead’s layout").tag("")
                ForEach(BackingVocals.choices) { Text($0.title).tag($0.rawValue) }
            }
            .revealRow()
        }
    }

    private var typeface: some View {
        InspectorSection("Typeface", value: s.fontChoice.title) {
            RememberedStyleNote(aspect: .font)
            // One menu for Randomise lyric fonts, Add Editorial typography
            // and Editorial amount (27 Nov 2026, C4).
            ChoiceMenu("Font variety", selection: $s.fontVariety, selectedTitle: \.title) {
                ForEach(FontVariety.allCases) { Text($0.title).tag($0) }
            }
            if s.fontVariety == .random {
                InspectorCaption(s.fontVariety.caption,
                                 more: s.fontVariety.caption + " " + WorkspaceCopy.randomisedTypeface)
            } else {
                InspectorCaption(s.fontVariety.caption)
            }
            if s.fontChoice == .google {
                Group {
                    ChoiceMenu("Google Fonts family",
                               selection: Binding(get: { s.googleFontFamily }, set: { s.applyGoogleFont(family: $0) }),
                               selectedTitle: { $0.isEmpty ? "Select a family" : $0 }) {
                        if !GoogleFontsCatalog.allFamilies.contains(s.googleFontFamily) {
                            Text(s.googleFontFamily.isEmpty ? "Select a family" : s.googleFontFamily).tag(s.googleFontFamily)
                        }
                        ForEach(GoogleFontsCatalog.groups) { group in
                            Section(group.name) {
                                ForEach(group.families, id: \.self) { family in Text(family).tag(family) }
                            }
                        }
                    }
                    LabeledContent("Any family") {
                        HStack(spacing: LunalyrDesign.Spacing.small) {
                            TextField("Any family", text: $familyDraft, prompt: Text("Family name"))
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(applyFamilyDraft)
                            // The current family can be asked for again after
                            // it failed, but not re-fetched once it works.
                            Button("Use", action: applyFamilyDraft)
                                .disabled(s.googleFontState == .loading
                                          || Settings.normalizedFontFamily(familyDraft) == nil
                                          || (Settings.normalizedFontFamily(familyDraft) == s.googleFontFamily && s.googleRegular != nil))
                                .help("Use this family for the lyrics")
                        }
                    }
                    InspectorCaption("Type a Google Fonts or installed family.", more: "Type a family from fonts.google.com or one installed on this Mac.")
                    if let message = s.googleStatus {
                        GoogleFontStatus(state: s.googleFontState, message: message)
                            .id(s.googleFontState)
                            .transition(.opacity)
                    }
                }
                .revealRow()
            }
            if s.fontChoice == .installed {
                InstalledFontPicker()
                    .revealRow()
            }
        }
    }

    private func applyFamilyDraft() {
        guard let typed = Settings.normalizedFontFamily(familyDraft) else { return }
        let family = GoogleFontsCatalog.canonicalName(typed) ?? typed
        familyDraft = family
        s.applyGoogleFont(family: family)
    }
}

/// The chosen family's load: a spinner while it downloads, a tick once in
/// use, and a warning when it can't be used, so a failure no longer reads
/// like a note.
private struct GoogleFontStatus: View {
    let state: GoogleFontState
    let message: String

    var body: some View {
        switch state {
        case .failed:
            WarningCaption(message)
        case .loading:
            HStack(spacing: LunalyrDesign.Spacing.small) {
                DelayedSpinner()
                Text(message).lunalyrText(.caption).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        case .ready:
            Label {
                Text(message).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(LunalyrStatus.success.text)
            }
            .labelStyle(CaptionLabelStyle())
            .accessibilityElement(children: .combine)
        case .idle:
            InspectorCaption(message)
        }
    }
}

/// Text › Shown with the lyrics › Song title: when the song title shows.
enum SongTitleShowing: String, CaseIterable, Identifiable {
    case off, atStart, wholeSong
    var id: String { rawValue }

    init(shows: Bool, keeps: Bool) {
        self = !shows ? .off : keeps ? .wholeSong : .atStart
    }

    var title: String {
        switch self {
        case .off: return "Off"
        case .atStart: return "At the start"
        case .wholeSong: return "Whole song"
        }
    }
}
