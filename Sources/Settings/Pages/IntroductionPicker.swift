import SwiftUI

/// How each song begins (`SongIntroduction`).
@MainActor
struct IntroductionPicker: View {
    /// Says what it is for: it stands under no title that does.
    var titled = true
    @Model(\.settings) private var s

    var body: some View {
        let picker = Picker("Start each song with", selection: $s.introduction) { ForEach(SongIntroduction.allCases) { Text($0.name).tag($0) } }
        if titled { picker } else { picker.pickerStyle(.segmented).labelsHidden().accessibilityLabel("Start each song with") }
        InspectorCaption(s.introduction.detail)
    }
}
