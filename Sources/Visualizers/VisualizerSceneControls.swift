import SwiftUI

/// The visualiser's own rows in the Wallpaper inspector, under the scene
/// picker. Everything here reads `VisualizerPreferences`, so the shared
/// inspector only needs to place this view.
@MainActor
struct VisualizerSceneControls: View {
    /// Nil with a scene in the album's colours.
    let style: AudioVisualizerStyle?
    @Model(\.visualizer) private var preferences
    @ObservedObject private var safety = VisualizerSafety.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calm: Bool { reduceMotion || safety.dimFlashingLights }

    var body: some View {
        if let style, style == .starTrails {
            ChoiceMenu("Colours", selection: $preferences.starTrailsColours,
                       selectedTitle: { $0 == .album ? "Album cover" : "Original \(style.title)" }) {
                Text("Album cover").tag(VisualizerSceneColours.album)
                Text("Original \(style.title)").tag(VisualizerSceneColours.original)
            }
        }
        ValueSlider("Beat punch", value: $preferences.punch, in: VisualizerPreferences.punchRange,
                    minimumLabel: "Off", maximumLabel: "Strong",
                    format: { calm ? "Off" : SettingsFormat.percent($0) },
                    spoken: { calm ? "Off while Reduce Motion or Dim Flashing Lights is on" : SettingsFormat.percent($0) })
            .disabled(calm)
        Text(calm
            ? "Reduce Motion or Dim Flashing Lights is on, so beat flashes are off and brightness changes are limited."
            : "Visualisers pulse with the beat; how fast the built-in scenes may brighten is limited. Reduce Motion or Dim Flashing Lights in System Settings › Accessibility › Display removes beat flashes and limits brightness further.")
            .font(.caption).foregroundStyle(.secondary)
    }
}
