import SwiftUI

// MARK: - Shaders that run every frame
//
// SwiftUI draws whatever a shader, a blur or a blend is on into a surface of
// its own, kept in a pool (RenderBox's `SurfacePool`). Two things make that
// pool misbehave when it happens in every frame, both found on 22 and 23
// December 2026, when Lunalyr was using more than two processor cores after a
// day and a half with 52,000 timers waiting:
//
// - Once more than 64 MB of surfaces lie idle, the pool sets a timer to
//   collect them at once, even with one already waiting; and every timer that
//   fires sets another for as long as the pool holds anything. So each such
//   moment is one more timer for good. A stage on a Retina display is 31 MB,
//   and there are three of each: one full-size layer keeps under the limit,
//   two do not. Book's paper, its page and its ribbon were three.
// - What changes size from frame to frame is a new surface every time.
//
// So a stage that runs shaders is drawn as one layer (`drawnAsOne`), and
// what goes under a shader covers the same area in every frame
// (`steadyForShader`).

extension View {
    /// Draws all of this into one surface, instead of one for each part of
    /// it that needs one. Not for anything that hosts a view of AppKit's
    /// (video, web pages), which can't be drawn so.
    func drawnAsOne(opaque: Bool = false) -> some View { drawingGroup(opaque: opaque) }

    /// Covers its frame and `margin` points around it, no more and no less,
    /// whatever moves in it. `film`: what the empty parts are filled with, far
    /// too thin to see.
    func steadyForShader(margin: CGFloat = 0, film: Color = .gray) -> some View {
        background { Rectangle().fill(film.opacity(0.004)).padding(-margin) }
            .clipShape(Rectangle().inset(by: -margin))
    }
}

/// A stage of lyrics: one surface as large as the layer, that lasts while lines, breaks and layouts come and go in it.
///
/// Each of them is a canvas of its own, and macOS gives a canvas a surface just as large as what is drawn in it at the
/// moment. What moves is never twice the same size, so it was given new ones all the time, and there were two sets of
/// them whenever one line took over from another: 11,000 timers after forty minutes with two displays, and four more
/// every second (27 Dec 2026, Test Build 284; the same as Book's in the days before). Measured in a program of its own
/// with both displays, for half a minute: +24 timers a second as it was, +20 with every canvas held to the layer's size,
/// none with this (over longer the timers there are make more of themselves all the same: `SurfaceKeeper` sees to that),
/// and a quarter of the processor's work, for no surface has to be made.
/// In the lyric layer itself, twenty seconds of each layout on both displays: from 10 to 27 more a second to none, with 11
/// to 30 % less work in moving type, and what is drawn the same to the pixel.
struct LastingStage: ViewModifier {
    /// The whole layer's; the type's own stage lies in its middle.
    let size: CGSize, on: Bool

    func body(content: Content) -> some View {
        if on, size.width >= 1, size.height >= 1 {
            content
                .frame(width: size.width, height: size.height)
                // (Comes to nothing in eight bits, and holds the surface at its size.)
                .background(Color.black.opacity(0.0005))
                .drawnAsOne()
        } else { content }
    }
}

enum SteadyEffect {
    /// `length` rounded up to a whole number of `step`s, for a reach that
    /// changes a little all the time.
    static func stepped(_ length: CGFloat, by step: CGFloat = 64) -> CGFloat {
        guard length.isFinite, length > 0 else { return 0 }
        return (length / step).rounded(.up) * step
    }
}
