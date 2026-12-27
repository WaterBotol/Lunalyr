import SwiftUI

/// The Layout inspector, beside the layouts to choose from: how words enter (and, under More options, how
/// early the next word's preview appears), the dots in instrumental breaks,
/// word symbols and action words. Like Text, it edits the Desktop or
/// the Floating style, as the switch under the picture says; word controls
/// are kept per layout, chosen under the picture.
@MainActor
struct AnimationPage: View {
    @Model(\.settings) private var s
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var floating: FloatingLyricsOptions

    init(floating: FloatingLyricsOptions? = nil) {
        self.floating = floating ?? .shared
    }

    /// The layout the word controls read from. Custom Mix saves them
    /// for every layout it picks; Scattered, its general-purpose pick, stands
    /// in when reading them back.
    private var style: LyricComposition { s.lyricComposition ?? .scattered }
    private var automatic: Bool { s.lyricComposition == nil }

    var body: some View {
        LookInspectorForm {
            InspectorTitle(title: "Layout",
                           subtitle: floating.isFloating ? "The Floating style. The desktop keeps its own." : nil)
            InspectorSection("Speed") {
                speed("Layout speed", $s.layoutSpeeds, s.layoutSpeedKey)
                    .help("How fast the layout's own moves play")
                InspectorCaption("\(s.lyricComposition?.title ?? LyricMix.title(s.lyricMix) ?? "Custom Mix") only: every layout keeps its own speed. Words still land as they are sung.")
            }
            wordEntrances
            InspectorSection("Instrumental breaks") {
                Toggle("Show typing dots during instrumental breaks", isOn: $s.showInterludes)
                    .toggleStyle(StudioCheckboxStyle())
            }
            if s.lyricComposition == .textMessages || automatic {
                InspectorSection("Text messages") {
                    Toggle("Picture cards", isOn: $s.messageCards)
                        .toggleStyle(StudioCheckboxStyle())
                    InspectorCaption("A line about a place, the rain, a call and so on arrives with a picture. Views from above come from Apple Maps, which is sent only the spot to show.")
                }
            }
            WordAccentsSection()
        }
        // Sub-options glide in and out with the choice that shows them.
        .lunalyrReveal(s.lyricComposition)
        .lunalyrReveal(floating.surface)
        .lunalyrReveal(s.wordSymbols)
        .lunalyrReveal(s.actionWords)
        .lunalyrReveal(s.previewsNextWord(in: style))
        .lunalyrReveal(EntranceSupport.note(selected: s.arrival(in: style), layout: s.lyricComposition, mix: chosenMix))
    }

    private func layoutHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.studio(.ink2))
            .accessibilityAddTraits(.isHeader)
    }

    /// A speed kept by layout or by entrance; at 1 none is kept.
    private func speed(_ title: String, _ speeds: Binding<[String: Double]>, _ key: String) -> some View {
        ValueSlider(title, value: Binding(get: { LyricTempo.kept(speeds.wrappedValue[key]) },
                                          set: { let speed = LyricTempo.kept($0); speeds.wrappedValue[key] = speed == 1 ? nil : speed }),
                    in: LyricTempo.range, step: LyricTempo.step, minimumLabel: "Slower", maximumLabel: "Faster",
                    format: SettingsFormat.multiplier, spoken: { $0.formatted(.number.precision(.fractionLength(0...2))) + " times" })
    }

    private var wordEntrances: some View {
        InspectorSection("Word entrances") {
            ChoiceMenu("Entrance", selection: Binding(get: { s.arrival(in: style) },
                                                      set: { s.wordArrivalByStyle[s.wordControlsKey] = $0.rawValue }),
                       selectedTitle: \.title) {
                // An entrance this layout leaves out for word-timed lyrics is
                // marked (lines without word timing still enter with it), or,
                // in Road, not listed unless chosen.
                let choices = EntranceSupport.menuChoices(in: s.lyricComposition, selected: s.arrival(in: style))
                ForEach(EntranceSupport.groups(choices), id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.choices) { Text(EntranceSupport.menuTitle($0, in: s.lyricComposition)).tag($0) }
                    }
                }
            }
            if let note = EntranceSupport.note(selected: s.arrival(in: style), layout: s.lyricComposition,
                                               mix: chosenMix) {
                InspectorCaption(note)
                    .revealRow()
            }
            if reduceMotion {
                InspectorCaption(WorkspaceCopy.reduceMotionEntrances)
            }
            if s.arrival(in: style) == .mix {
                ForEach(EntranceSupport.groups(WordArrival.mixChoices), id: \.title) { group in
                layoutHeader(group.title)
                ForEach(group.choices) { option in
                    Toggle(option.title, isOn: Binding(
                        get: { s.wordEntranceMix.contains(option.rawValue) },
                        set: { enabled in
                            if enabled { s.wordEntranceMix.append(option.rawValue) }
                            else { s.wordEntranceMix.removeAll { $0 == option.rawValue } }
                        }
                    ))
                    .toggleStyle(StudioCheckboxStyle())
                }
                }
            }
            if EntranceSupport.playsEntrances(style) {
                speed("Entrance speed", $s.entranceSpeeds, s.entranceSpeedKey(in: style))
                    .help("How fast a word makes its entrance, on top of the layout's speed")
                    .revealRow()
            }
            // Checkboxes, as every other on/off row on this page (22 Nov #18).
            Toggle("Reveal sung words", isOn: Binding(get: { s.revealsWords(in: style) },
                                                       set: { s.wordRevealByStyle[s.wordControlsKey] = $0 }))
                .toggleStyle(StudioCheckboxStyle())
                .disabled(s.requiresWordEntrances(in: style))
            if let reason = WorkspaceCopy.revealLockReason(s.wordRevealLock(in: style)) {
                DisabledReason(reason)
            }
            // (Book has the whole line on the page before it is sung.)
            let previews = style != .book && s.previewsNextWord(in: style)
            if style != .book {
                Toggle("Faint next-word preview", isOn: Binding(get: { s.previewsNextWord(in: style) },
                                                                 set: { s.nextWordPreviewByStyle[s.wordControlsKey] = $0 }))
                    .toggleStyle(StudioCheckboxStyle())
            }
            InspectorCaption(automatic ? "Reveal and preview apply to every layout Custom Mix picks; a layout you choose keeps its own."
                                       : "Reveal and preview apply to this layout only; each layout keeps its own.")
            if previews {
                MoreOptions {
                    ValueSlider("Preview lead", value: $s.nextWordPreviewLead, in: 0.15...1.25, step: 0.05,
                                format: SettingsFormat.seconds,
                                spoken: { SettingsFormat.spokenSeconds($0) + " before the next word" })
                        .help("How long before each word its faint preview appears")
                }
                .revealRow()
            }
        }
    }

    /// The custom mix's entrances, in the order the page lists them.
    private var chosenMix: [WordArrival] {
        WordArrival.mixChoices.filter { s.wordEntranceMix.contains($0.rawValue) }
    }

}
