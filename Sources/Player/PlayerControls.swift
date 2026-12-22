import AppKit
import SwiftUI

private typealias P = LunalyrDesign.Player

/// The row under the seek bar: the transport in the middle, search and the
/// queue at its ends. The player switch is not here: it only steers
/// search, so it sits by the search box.
struct PlayerControlsRow<Transport: View>: View {
    let searchOpen: Bool
    let queueOpen: Bool
    let onSearch: () -> Void
    let onQueue: () -> Void
    @ViewBuilder let transport: () -> Transport

    var body: some View {
        HStack(spacing: 0) {
            PlayerIconButton(symbol: "magnifyingglass", on: searchOpen, label: "Search",
                             help: "Search and play a song (\u{2318}F)", action: onSearch)
            Spacer(minLength: 0)
            transport()
            Spacer(minLength: 0)
            PlayerIconButton(symbol: "list.bullet", on: queueOpen, label: "Queue",
                             help: "What played and what plays next", action: onQueue)
        }
        // (The icons' glyphs, not their round targets, stand on the column's edges.)
        .padding(.horizontal, -8)
        .frame(height: PlayerTransportRowHeight.value)
    }
}

/// The transport row's height.
enum PlayerTransportRowHeight {
    static let value: CGFloat = 52
}

/// Previous, play, next, as plain glyphs. Large under the seek bar, small
/// beside the song while search or the queue is open.
struct PlayerTransport: View {
    enum Size {
        case large, small

        /// Each button's target, and the glyphs in them.
        var cell: CGFloat { self == .large ? 52 : 34 }
        var play: CGFloat { self == .large ? 36 : 20 }
        var glyph: CGFloat { self == .large ? 23 : 14 }
    }

    let size: Size
    let canControl: Bool
    let hasSong: Bool
    let isPlaying: Bool
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    @Environment(\.playerLook) private var look

    var body: some View {
        HStack(spacing: size == .large ? 18 : 2) {
            Button(action: onPrevious) { glyph("backward.fill") }
                .buttonStyle(TransportButtonStyle(haloSize: size.cell))
                .opacity(hasSong ? 1 : P.Ink.quaternary.opacity(increaseContrast: false))
                .disabled(!hasSong)
                .help("Previous").accessibilityLabel("Previous track")
            Button(action: onPlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size.play, weight: .medium))
                    .contentTransition(look.reduceMotion ? .opacity : .symbolEffect(.replace))
                    .frame(width: size.cell, height: size.cell)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TransportButtonStyle(haloSize: size.cell))
            .help(isPlaying ? "Pause" : "Play").accessibilityLabel(isPlaying ? "Pause" : "Play")
            Button(action: onNext) { glyph("forward.fill") }
                .buttonStyle(TransportButtonStyle(haloSize: size.cell))
                .opacity(hasSong ? 1 : P.Ink.quaternary.opacity(increaseContrast: false))
                .disabled(!hasSong)
                .help("Next").accessibilityLabel("Next track")
        }
        .disabled(!canControl)
        .opacity(canControl ? 1 : 0.6)
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: size.glyph, weight: .medium))
            .frame(width: size.cell, height: size.cell)
            .contentShape(Rectangle())
    }
}

/// One of the row's round icon buttons: lit while what it opens is open.
struct PlayerIconButton: View {
    let symbol: String
    let on: Bool
    let label: String
    let help: String
    let action: () -> Void
    @Environment(\.playerLook) private var look

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(P.Glyph.icon)
                .foregroundStyle((on ? P.Ink.primary : P.Ink.secondary).color(look))
                .frame(width: P.Glyph.button, height: P.Glyph.button)
                .background(Circle().fill(.white.opacity(on ? P.Fill.selected : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(TransportButtonStyle())
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Highlight on mouse-down, a quick press-in and a release that settles
/// without overshoot. A faint circle on hover.
struct TransportButtonStyle: ButtonStyle {
    /// The faint circle behind on hover.
    var haloSize = P.Glyph.button

    func makeBody(configuration: Configuration) -> some View {
        TransportButtonBody(configuration: configuration, haloSize: haloSize)
    }
}

private struct TransportButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let haloSize: CGFloat
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.playerLook) private var look
    @Environment(\.playerPreview) private var preview
    @Environment(\.playerMaskRender) private var maskRender

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .background {
                Circle().fill(.white.opacity(pressed ? P.Fill.selected : hovering && enabled ? P.Fill.hover : 0))
                    .frame(width: haloSize, height: haloSize)
                    .animation(hovering ? P.Motion.feedback : P.Motion.feedbackOut, value: hovering)
            }
            .scaleEffect(pressed && !look.reduceMotion ? P.Motion.pressScale : 1)
            .animation(look.reduceMotion ? nil : pressed ? P.Motion.press : P.Motion.release,
                       value: pressed)
            .background { if preview == nil && !maskRender { PointerHover { hovering = $0 } } }
            .onChange(of: pressed) { _, down in if down { PlayerInteraction.shared.noteClick() } }
    }
}

/// Hover that also works while Lunalyr is in the background and its panel
/// is not key: an AppKit tracking area with `.activeAlways`. It takes no
/// clicks (it is invisible to hit testing).
struct PointerHover: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> PointerHoverView {
        let view = PointerHoverView()
        view.changed = changed
        return view
    }

    func updateNSView(_ view: PointerHoverView, context: Context) { view.changed = changed }

    final class PointerHoverView: NSView {
        var changed: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?
        private var inside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) { set(true) }
        override func mouseExited(with event: NSEvent) { set(false) }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { set(false) }
        }

        private func set(_ value: Bool) {
            guard value != inside else { return }
            inside = value
            changed?(value)
        }
    }
}
