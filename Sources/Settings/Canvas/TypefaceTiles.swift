import SwiftUI

/// "Aa" in a typeface choice's own face.
enum TypefaceSpecimen {
    static func font(_ face: Settings.FontChoice, size: CGFloat) -> Font {
        switch face {
        case .auto, .appleMusic, .google, .installed: return .system(size: size, weight: .bold)
        case .manrope: return .custom("Manrope", size: size).weight(.bold)
        case .sans: return .custom("Avenir Next", size: size).weight(.semibold)
        case .serif: return .custom("Charter", size: size).weight(.bold)
        case .slab: return .custom("Rockwell", size: size).weight(.bold)
        case .soft: return .system(size: size, weight: .semibold, design: .rounded)
        }
    }
}

/// Typeface as specimen tiles: Match, the built-in faces,
/// Google (a Google Fonts family) and Installed (a font on this Mac,
/// picked from `InstalledFontPicker`). Selecting one is
/// the old Typeface menu's choice (`selectFontChoice`).
@MainActor
struct TypefaceTiles: View {
    var columns = 4
    var tileHeight: CGFloat = 38
    let width: CGFloat
    @Model(\.settings) private var settings
    static let gap: CGFloat = 10

    var body: some View {
        let tile = ((width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
        VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(Array(ChoiceGridMetrics.rows(LookChoices.typefaces, count: columns).enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: Self.gap) {
                    ForEach(row) { face in self.tile(face, width: tile) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Typeface")
    }

    private func tile(_ face: Settings.FontChoice, width: CGFloat) -> some View {
        let chosen = settings.fontChoice == face
        return Button {
            settings.selectFontChoice(face)
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.studio(.control))
                    specimen(face).foregroundStyle(Color.studio(.ink))
                }
                .frame(width: width, height: tileHeight)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.lunalyrContrastBorder, lineWidth: 1))
                .modifier(ChosenRing(chosen: chosen, radius: 7))
                Text(LookChoices.shortName(face))
                    .font(.system(size: 11, weight: chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? Color.studio(.ink) : Color.studio(.ink2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(width: width)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChoiceTilePressStyle())
        .help(face.title)
        .accessibilityElement(children: .ignore)
        // (An element of its own loses the button's press.)
        .accessibilityAction { settings.selectFontChoice(face) }
        .accessibilityLabel(face.title)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private func specimen(_ face: Settings.FontChoice) -> some View {
        switch face {
        case .auto: Image(systemName: "wand.and.stars").font(.system(size: tileHeight * 0.4, weight: .medium))
        case .google: Image(systemName: "globe").font(.system(size: tileHeight * 0.4, weight: .medium))
        case .installed: Image(systemName: "laptopcomputer").font(.system(size: tileHeight * 0.4, weight: .medium))
        default: Text("Aa").font(TypefaceSpecimen.font(face, size: tileHeight * 0.47))
        }
    }
}
