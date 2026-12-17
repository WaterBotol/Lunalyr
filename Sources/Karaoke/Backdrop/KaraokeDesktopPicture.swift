import AppKit
import SwiftUI

/// "Your wallpaper" drawn by Lunalyr where Karaoke keeps the wallpaper window
/// opaque (`KaraokeBackdrop.drawsDesktopPicture`): the display's desktop
/// picture, filling the screen, over `standIn` (the cover's colours). The
/// stand-in is all that shows while the picture is read, and when it can't
/// be (a dynamic or aerial wallpaper macOS keeps elsewhere), so this is
/// never black.
struct KaraokeDesktopPicture: View {
    let url: URL?
    let standIn: LinearGradient
    /// Called once the picture shows, or can't be read.
    var onFirstFrame: (() -> Void)? = nil
    /// A picture already read (the snapshot renders).
    var picture: NSImage? = nil
    @State private var decoded: NSImage?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                standIn
                if let image = picture ?? decoded {
                    Image(nsImage: image).resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                }
            }
        }
        .task(id: url) {
            guard picture == nil else { return }
            guard let url else {
                decoded = nil
                onFirstFrame?()
                return
            }
            let image = await CustomWallpaperView.decode(url)
            guard !Task.isCancelled else { return }
            decoded = image
            onFirstFrame?()
        }
    }
}
