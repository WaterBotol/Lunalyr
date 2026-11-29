import AppKit
import SwiftUI
@testable import VersoCustom

/// Karaoke's drama backdrop, cropped (`KaraokeDramaCrop`): a test card with
/// a fake burned-in caption band stands in for the YouTube picture (no
/// player, no network). Each screen shape is drawn as the viewer sees it,
/// and as a diagram of the whole picture with the part on screen outlined.
/// See UISnapshotTests.swift for how to add a case.
@MainActor
extension UISnapshotCatalogue {
    static var karaokeBackdrop: [UISnapshotCase] {
        let shapes: [(name: String, size: CGSize)] = [
            ("16x9", CGSize(width: 1920, height: 1080)),
            ("21x9", CGSize(width: 2560, height: 1080)),
        ]
        return shapes.flatMap { shape in
            [
                UISnapshotCase("karaoke/drama-crop-\(shape.name)",
                               note: "the dramas on a \(shape.name) screen: the caption band is off the foot",
                               chrome: .plain, size: .frame(shape.size), looks: [.dark],
                               view: { _ in
                                   KaraokeDramaBackground(hold: .live, placeholder: DramaTestCard.image)
                                       .frame(width: shape.size.width, height: shape.size.height)
                               }),
                UISnapshotCase("karaoke/drama-crop-\(shape.name)-geometry",
                               note: "the whole picture; the outline is the \(shape.name) screen",
                               chrome: .plain, size: .frame(CGSize(width: 960, height: 640)), looks: [.dark],
                               view: { _ in DramaCropDiagram(screen: shape.size, label: shape.name) }),
            ]
        }
    }
}

/// A 16:9 test card: colour bars, a grid, a centre circle, YouTube's title
/// strip at the top, and a burned-in caption in the bottom 16 %.
@MainActor
enum DramaTestCard {
    static let size = CGSize(width: 1600, height: 900)

    static let image: NSImage = NSImage(size: size, flipped: true) { rect in
        let width = rect.width, height = rect.height
        NSColor(white: 0.18, alpha: 1).setFill()
        rect.fill()
        // Colour bars over the upper two thirds.
        let bars: [NSColor] = [.white, .systemYellow, .cyan, .systemGreen, .magenta, .systemRed, .systemBlue]
        let barWidth = width / CGFloat(bars.count)
        for (index, colour) in bars.enumerated() {
            colour.withAlphaComponent(0.85).setFill()
            NSRect(x: CGFloat(index) * barWidth, y: height * 0.08, width: barWidth, height: height * 0.56).fill()
        }
        // A grid every tenth.
        NSColor(white: 1, alpha: 0.25).setStroke()
        for step in 1..<10 {
            let x = width * CGFloat(step) / 10, y = height * CGFloat(step) / 10
            let vertical = NSBezierPath(); vertical.move(to: NSPoint(x: x, y: 0)); vertical.line(to: NSPoint(x: x, y: height))
            let horizontal = NSBezierPath(); horizontal.move(to: NSPoint(x: 0, y: y)); horizontal.line(to: NSPoint(x: width, y: y))
            vertical.lineWidth = 1; horizontal.lineWidth = 1
            vertical.stroke(); horizontal.stroke()
        }
        // The centre.
        NSColor.white.setStroke()
        let circle = NSBezierPath(ovalIn: NSRect(x: width / 2 - height * 0.2, y: height * 0.3, width: height * 0.4, height: height * 0.4))
        circle.lineWidth = 4
        circle.stroke()
        // YouTube's title strip.
        NSColor(white: 0, alpha: 0.55).setFill()
        NSRect(x: 0, y: 0, width: width, height: height * 0.055).fill()
        draw("YouTube title strip (pushed off the top)", at: NSPoint(x: 24, y: height * 0.012), size: 26, colour: .white)
        draw("TEST CARD 16:9", at: NSPoint(x: width / 2 - 150, y: height * 0.47), size: 40, colour: .black)
        // The crop line at 84 %, and the caption band under it.
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 0, y: height * 0.84)); line.line(to: NSPoint(x: width, y: height * 0.84))
        line.lineWidth = 3
        line.setLineDash([18, 10], count: 2, phase: 0)
        NSColor.systemOrange.setStroke()
        line.stroke()
        NSColor(red: 0.35, green: 0.1, blue: 0.1, alpha: 1).setFill()
        NSRect(x: 0, y: height * 0.84, width: width, height: height * 0.16).fill()
        NSColor(white: 0, alpha: 0.7).setFill()
        NSRect(x: width * 0.2, y: height * 0.87, width: width * 0.6, height: height * 0.09).fill()
        draw("자막 CAPTION BAND — must not show", at: NSPoint(x: width * 0.24, y: height * 0.885), size: 44, colour: .white)
        return true
    }

    private static func draw(_ text: String, at point: NSPoint, size: CGFloat, colour: NSColor) {
        NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: colour])
            .draw(at: point)
    }
}

/// The whole picture with the part a `screen`-shaped display sees outlined
/// (`KaraokeDramaCrop.visibleShare`).
private struct DramaCropDiagram: View {
    let screen: CGSize
    let label: String

    var body: some View {
        let seen = KaraokeDramaCrop.visibleShare(in: screen)
        let picture = CGSize(width: 800, height: 450)
        VStack(alignment: .leading, spacing: 14) {
            Text("\(label) screen \(Int(screen.width)) × \(Int(screen.height)) pt: the picture is \(percent(seen.width)) wide on screen; rows \(percent(seen.minY))–\(percent(seen.maxY)) of its height show")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            ZStack(alignment: .topLeading) {
                Image(nsImage: DramaTestCard.image).resizable().frame(width: picture.width, height: picture.height)
                    .opacity(0.45)
                Image(nsImage: DramaTestCard.image).resizable().frame(width: picture.width, height: picture.height)
                    .mask(alignment: .topLeading) {
                        Rectangle().frame(width: seen.width * picture.width, height: seen.height * picture.height)
                            .offset(x: seen.minX * picture.width, y: seen.minY * picture.height)
                    }
                Rectangle().stroke(Color.yellow, lineWidth: 3)
                    .frame(width: seen.width * picture.width, height: seen.height * picture.height)
                    .offset(x: seen.minX * picture.width, y: seen.minY * picture.height)
            }
            .frame(width: picture.width, height: picture.height, alignment: .topLeading)
            Text("Caption crop \(percent(KaraokeDramaCrop.captionShare)) of the height at least; title strip \(Int(KaraokeDramaCrop.titleStrip)) pt off the top")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.8))
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(white: 0.08))
    }

    private func percent(_ value: CGFloat) -> String { "\(Int((value * 100).rounded())) %" }
}
