import SwiftUI

// MARK: - Karaoke Controls › Cheer Pad
//
// The design (round2/features C3): four big sound tiles and the Sound volume
// slider (Off until set), four silent round emoji buttons that float on the
// TV, and the automatic cheer's switch (off). In the left column, after the
// microphones.

enum KaraokeCheerCopy {
    static let title = "Cheer Pad"
    static let place = "sounds on this Mac"
    static let volume = "Sound volume"
    static let volumeCaption = "Short sounds play through this Mac, mixed with the song. Off until you set a volume."
    static let float = "Float on the TV"
    static let floatCaption = "Emoji rise up the right edge of the TV for 3 seconds. Silent."
    static let floatOff = "Emoji show on the karaoke screen while Karaoke is on."
    static let auto = "Cheer when a score is \(KaraokeAutoCheerGate.threshold) or more"
    static let autoCaption = "Plays Applause and floats \(KaraokeCheer.autoBurst.prefix(2).joined(separator: " ")) as the end card shows the score."
}

struct KaraokeCheerSection: View {
    @ObservedObject var options: KaraokeOptions
    let cheer: KaraokeCheer
    @Model(\.extras) private var extras

    var body: some View {
        let silent = options.cheerVolume < 0.005
        VStack(alignment: .leading, spacing: 12) {
            ThemedSectionHeader(KaraokeCheerCopy.title, value: KaraokeCheerCopy.place)
            HStack(spacing: 10) {
                ForEach(KaraokeCheerSound.allCases) { sound in
                    Button { cheer.play(sound) } label: {
                        VStack(spacing: 8) {
                            Image(systemName: sound.symbol).font(.system(size: 26, weight: .semibold))
                            Text(sound.title).font(.system(size: 13, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity).frame(height: 84)
                    }
                    .buttonStyle(KaraokeCheerTileStyle())
                    .help(silent ? "Set a Sound volume to play \(sound.title)" : "Play \(sound.title) through this Mac")
                    .accessibilityLabel("Play \(sound.title)")
                }
            }
            .disabled(silent)
            VStack(alignment: .leading, spacing: 4) {
                ValueSlider(KaraokeCheerCopy.volume, value: $options.cheerVolume, in: 0...1,
                            format: KaraokeControlsCopy.percent)
                    .accessibilityHint("How loud the Cheer pad's sounds are through this Mac")
                InspectorCaption(KaraokeCheerCopy.volumeCaption)
            }
            .padding(.top, 2)
            Divider().padding(.vertical, 2)
            HStack(spacing: 10) {
                Text(KaraokeCheerCopy.float)
                Spacer(minLength: 8)
                ForEach(KaraokeCheer.emoji, id: \.emoji) { item in
                    Button { cheer.float(item.emoji) } label: {
                        Text(item.emoji).font(.system(size: 24)).frame(width: 44, height: 44)
                    }
                    .buttonStyle(KaraokeCheerEmojiStyle())
                    .help("Float \(item.emoji) up the TV")
                    .accessibilityLabel("Float \(item.name) on the TV")
                }
            }
            .disabled(!extras.karaoke)
            InspectorCaption(extras.karaoke ? KaraokeCheerCopy.floatCaption : KaraokeCheerCopy.floatOff)
            Divider().padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: $options.cheerAuto) { Text(KaraokeCheerCopy.auto) }
                InspectorCaption(KaraokeCheerCopy.autoCaption)
            }
        }
    }
}

/// A sound tile: a rounded square on the track colour, darker while pressed.
struct KaraokeCheerTileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        configuration.label
            .foregroundStyle(Color.studio(.ink))
            .background(Color.studio(configuration.isPressed ? .separator : .track), in: shape)
            .overlay(shape.strokeBorder(Color.studio(.separator), lineWidth: 1))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.45)
    }
}

/// An emoji button: round, on the track colour.
struct KaraokeCheerEmojiStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.studio(configuration.isPressed ? .separator : .track), in: Circle())
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(enabled ? 1 : 0.45)
    }
}
