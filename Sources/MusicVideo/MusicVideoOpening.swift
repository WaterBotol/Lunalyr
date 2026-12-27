import CoreGraphics
import CoreImage
import Foundation

// MARK: - A song's opening
//
// (Made for music videos, whose names it keeps; since 26 Dec 2026 every
// wallpaper has it. The owner: "introductions/transitions they should be for
// all wallpapers too".)
//
// A music video on the wallpaper begins badly: the page loads, a first
// picture comes, it jumps to where the song is, and settles. The owner, 25
// Dec 2026: "how about just adding an introduction/transition phase ... this
// way we can cover up the uglies of the mv wallpaper". So the song opens on
// its cover: the last picture gives way to the cover's own photograph, far
// out of focus, with the cover, the title and the artist in the middle. Behind
// it the video finds its place. About four seconds in, and only once the
// video plays in time, the cover becomes the video and opens out to the
// screen's edges, and the title goes to its usual corner.
//
// Words come first: where singing starts sooner, the middle is given up in
// time, or never taken. The cover is in its corner then, the lyrics stand on
// the soft cover, and the wallpaper opens out of the corner's cover instead
// (the owner, 26 Dec 2026: "react to songs with immediate lyrics better").
//
// Any other wallpaper is there already, in the new song's colours by the time
// the cover turns: nothing is waited for, so it turns a second sooner, and
// opens on to it as a window does (`onVideo`).
//
// This file has the rules and the shapes, `MusicVideoOpeningRun` follows a
// song by them, and `MusicVideoOpeningStage` has the layers.

enum MusicVideoOpening {
    static let key = "custom.musicVideoOpening"
    static let caption = "Each song opens on its cover, title and artist, over the cover’s own colours, and the cover then opens out into your wallpaper. Where singing starts at once, the words have the middle and it opens from the corner instead. The Book layout has its own title page."

    // Seconds.

    /// The cover becomes the video no sooner than this into the song.
    static let turnsAt = 4.0
    /// Another wallpaper has nothing to load.
    static let turnsSooner = 3.0
    static func turnsAt(onVideo: Bool) -> Double { onVideo ? turnsAt : turnsSooner }
    /// The cover is up at least this long before it does: a whole
    /// introduction, whenever in the song it began. (A player whose songs run
    /// into one another tells of the next one when it is two seconds in.)
    static let shortest = 3.0
    /// Past that, how long the cover waits for a video that is not in step
    /// before the wallpaper goes on as it does without an opening.
    static let patience = 4.5
    /// A video, or its cover, found later than this into the song: the song
    /// is under way, and opens as it does without an opening.
    static let latestStart = 3.0
    /// How long the corner's card waits for a cover that is still to come.
    static let expects = 1.2
    /// The middle is worth taking only for this long: the cover is in after
    /// half a second, the title and the artist after one.
    static let worthTaking = 1.2
    /// The cover and title take this long to clear the middle.
    static let tuckTime = 0.55
    /// And the words and the corner's card show again this long after it starts.
    static let tuckedWordsBack = 0.40
    /// At once, when a word is due already: lyrics found late.
    static let tuckedWordsDue = 0.08
    /// An early turn, for singing that starts soon: this long before the
    /// middle has to be clear. As late as it can be: the cover opens out in
    /// the time it would take to go to its corner.
    static let earlyTurn = 0.15
    /// Words over the soft cover, the cover and the title in their corner: as
    /// long as any other introduction. (It was a second: a flash of colour,
    /// and then the opening. The owner, 28 Dec 2026: "sometimes it just
    /// doesn't play the full intro and only expands into it".)
    static let shortestWords = shortest
    /// Fading to the video, or to the wallpaper as it is.
    static let fadeOut = 0.9
    /// The position jumped by more than this between two looks: a scrub. (A
    /// new song is taken to be at its beginning until its player says where it
    /// is, and that puts it right by two seconds. At 1.5 this was a scrub, and
    /// every song that ran on from the one before lost its introduction.)
    static let scrub = 6.0

    /// The song and its video, as seen at one look.
    struct Moment: Equatable {
        /// Song position.
        var song: Double
        var playing = true
        /// The video plays in time underneath, and has for a moment.
        var ready = false
        /// Where in the song singing starts, once known.
        var words: Double?
        /// Words are on screen from the start (lyrics with no timing).
        var wordsShowing = false
    }

    struct State: Equatable {
        /// The cover and title hold the middle; otherwise only the soft
        /// cover is up, under the words.
        var centred: Bool
        /// Time up while the song played.
        var up = 0.0
        var lastSong: Double
        /// It opens on to a video, which has to come into step first.
        var onVideo = true
        /// The cover is on its way to its corner until this long up.
        var tucked = 0.0
        var turnsAt: Double { MusicVideoOpening.turnsAt(onVideo: onVideo) }
    }

    enum Step: Equatable {
        case none
        /// The cover becomes the video.
        case turn
        /// The cover and title clear the middle for the words.
        case tuck
        /// The middle was the words' own: the wallpaper opens from the corner's cover, or fades in with none there.
        case fade
        /// The video never came into step: on to the wallpaper as it is.
        case giveUp
    }

    /// When the middle has to be clear for a first line at `words`.
    static func clear(for words: Double) -> Double { OpeningTitle.deadline(firstLine: words, previewLead: 0.45) }

    /// Whether the middle is worth taking for a song `song` seconds in.
    static func takesMiddle(song: Double, words: Double?, wordsShowing: Bool) -> Bool {
        guard !wordsShowing else { return false }
        guard let words else { return true }
        return clear(for: words) - tuckTime - song >= worthTaking
    }

    /// What to do now. `state.up` counts only time the song plays: a paused
    /// song holds its cover as a paused video holds its frame.
    static func step(_ state: State, _ now: Moment) -> Step {
        guard now.playing else { return .none }
        let scrubbed = abs(now.song - state.lastSong) > scrub
        guard state.centred else {
            if now.ready, state.up >= max(shortestWords, state.tucked) { return .fade }
            return state.up >= state.turnsAt + patience ? .giveUp : .none
        }
        if scrubbed || now.wordsShowing { return .tuck }
        if let words = now.words {
            let tuckAt = clear(for: words) - tuckTime
            // (Not once a word is due already: that is not kept waiting.)
            if now.ready, (tuckAt - earlyTurn...tuckAt + 0.05).contains(now.song), state.up >= worthTaking - 0.2 { return .turn }
            if now.song >= tuckAt { return .tuck }
        }
        if now.ready, now.song >= state.turnsAt, state.up >= shortest { return .turn }
        return state.up >= max(shortest, state.turnsAt) + patience ? .giveUp : .none
    }

    // MARK: In step

    /// Whether the video has settled: playing at the song's position, look
    /// after look, long enough that no correction is still to come.
    struct Steadiness: Equatable {
        /// Off by no more than this. YouTube is sought to within 0.3.
        static let drift = 0.35
        /// For this long.
        static let settles = 0.9

        private(set) var since: TimeInterval?

        mutating func note(playing: Bool, buffering: Bool, drift: Double?, at now: TimeInterval) {
            guard playing, !buffering, let drift, abs(drift) <= Self.drift else { since = nil; return }
            if since == nil { since = now }
        }

        func holds(at now: TimeInterval) -> Bool { since.map { now - $0 >= Self.settles } ?? false }
    }

    // MARK: Shapes

    /// Everything on a screen of `size`, from its top left corner: the cover
    /// large, and the title, the artist and the album beside it, the two as
    /// one group in the middle; on a tall screen, under it. (It was a smaller
    /// cover with its title under it, and most of a wide screen was left with
    /// nothing in it. The owner, 26 Dec 2026: "make the negative space of
    /// introduction/transition to be better".)
    struct Places: Equatable {
        var size: CGSize
        var beside: Bool
        /// The cover, before it has come all the way forward.
        var square: CGRect
        var titleSize: CGFloat
        var artistSize: CGFloat
        var albumSize: CGFloat
        /// The most room a line has.
        var widest: CGFloat
        private var gap: CGFloat

        /// `text`: how wide the lines beside the cover are.
        init(_ size: CGSize, text: CGFloat = 0) {
            self.size = size
            beside = size.width >= size.height * 1.2
            let short = min(size.height, size.width * (beside ? 0.64 : 0.72)), side = (short * (beside ? 0.54 : 0.50)).rounded()
            gap = beside ? short * 0.075 : short * 0.070
            titleSize = short * (beside ? 0.104 : 0.080)
            artistSize = short * (beside ? 0.050 : 0.042)
            albumSize = short * (beside ? 0.033 : 0.030)
            widest = beside ? min(size.width * 0.48, size.width * 0.90 - side - gap) : size.width * 0.8
            let whole = beside ? side + gap + min(widest, text > 0 ? text : widest * 0.7) : side
            square = CGRect(x: (size.width - whole) / 2, y: beside ? size.height * 0.49 - side / 2 : size.height * 0.42 - side / 2, width: side, height: side).integral
        }

        /// The title's, the artist's and the album's places, for lines this large.
        func lines(_ sizes: [CGSize]) -> [CGRect] {
            let between = [0, artistSize * 0.30, albumSize * 0.55], tall = zip(sizes, between).reduce(0) { $0 + $1.0.height + ($1.0.height > 0 ? $1.1 : 0) }
            var y = beside ? square.midY - tall / 2 : square.maxY + gap
            return zip(sizes, between).map { size, space in
                if size.height > 0 { y += space }
                defer { y += size.height }
                return CGRect(x: beside ? square.maxX + gap : (self.size.width - size.width) / 2, y: y, width: size.width, height: size.height)
            }
        }

        static let radiusShare: CGFloat = 0.040
        /// How far the cover comes forward while it waits, and over how long.
        static let forward: CGFloat = 1.05
        static let forwardTime = 8.0

        /// The cover after `up` seconds.
        func square(after up: Double) -> CGRect {
            let grown = 1 + (Self.forward - 1) * CGFloat(min(1, max(0, up / Self.forwardTime)))
            return square.insetBy(dx: -square.width * (grown - 1) / 2, dy: -square.height * (grown - 1) / 2)
        }
    }

    /// Where the title card's cover stands in its corner (`OpeningTitleCard`),
    /// for the cover to go to and the wallpaper to open from.
    struct Corner: Equatable {
        var cover: CGRect

        init(size: CGSize, baseSize: CGFloat, placement: OpeningTitle.Placement, compact: Bool, look: TitleCardStyle = .classic) {
            let box = OpeningTitle.box(in: size, baseSize: baseSize, placement: placement, look: look)
            if look != .classic, let place = look.coverPlace(in: box, unit: baseSize * CGFloat(placement.scale), compact: compact) { cover = place; return }
            let unit = (compact ? baseSize * 0.8 : baseSize) * CGFloat(placement.scale), nominal = unit * (compact ? 0.72 : 0.92)
            let side = nominal * OpeningTitle.coverShare(compact: compact)
            cover = CGRect(x: box.minX, y: box.maxY - side, width: side, height: side)
        }
    }

    // MARK: The turn

    /// The cover gives way to the video in its place, then the square opens.
    enum Turn {
        static let dissolve = 0.5
        static let opensAt = 0.42
        static let opening = 1.15
        static let length = opensAt + opening
        /// When the words and the corner's card may show again.
        static let wordsBack = opensAt + 0.50

        /// How far the square has opened, 0...1: from rest, and to rest.
        static func opened(_ age: Double) -> Double {
            let x = min(1, max(0, (age - opensAt) / opening)), rate = 8.0
            func settle(_ x: Double) -> Double { 1 - (1 + rate * x) * exp(-rate * x) }
            return settle(x) / settle(1)
        }

        /// One moment of it. Rects from the screen's top left.
        struct Pose: Equatable {
            var window: CGRect
            var radius: CGFloat
            var cover: Double
            var shadow: Double
            /// The video's size against its own on the screen.
            var video: CGFloat
            /// The lines beside the cover: gone before the square reaches them.
            var text: Double
        }

        static func pose(_ age: Double, from square: CGRect, in size: CGSize) -> Pose {
            let open = opened(age), e = CGFloat(open)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * e }
            let window = CGRect(x: mix(square.minX, 0), y: mix(square.minY, 0), width: mix(square.width, size.width), height: mix(square.height, size.height))
            // As large as it has to be to fill the square, and no larger.
            let small = max(square.width / max(1, size.width), square.height / max(1, size.height))
            return Pose(window: window, radius: square.width * Places.radiusShare * (1 - e),
                        cover: 1 - Easing.smoothstep(age / dissolve), shadow: 1 - open, video: mix(small, 1),
                        text: 1 - Easing.smoothstep(age / 0.38))
        }
    }

    // MARK: The soft cover

    /// The cover's own photograph, far out of focus and dark enough to read
    /// white type on, for a screen of `size`; and the cover, no larger than
    /// it is shown.
    struct Pictures: @unchecked Sendable {
        var soft: CGImage
        var cover: CGImage
        /// The last video's picture, out of focus: what the cover comes over.
        var last: CGImage?
    }

    private static let context = CIContext(options: [.cacheIntermediates: false, .allowLowPower: true])
    /// The brightest the soft cover's light parts are left (light itself, not
    /// a pixel's number): white type on it reads at better than 4.5 to 1.
    static let brightest = 0.175

    /// The last video's picture going out of focus, as dark as it stood on
    /// the wallpaper (`shade` is what lay over it, 0...1).
    static func unfocused(_ last: CGImage, shade: Double) -> CGImage? {
        let source = CIImage(cgImage: last), width: CGFloat = 320
        guard source.extent.width > 8, source.extent.height > 8 else { return nil }
        let k = width / source.extent.width, lit = 1 - min(1, max(0, shade)), frame = CGRect(x: 0, y: 0, width: width, height: (source.extent.height * k).rounded())
        // (A pixel's number is not its light: the shade lies on the numbers.)
        let light = pow(lit, 2.2)
        let soft = source.transformed(by: CGAffineTransform(scaleX: k, y: k)).clampedToExtent().applyingGaussianBlur(sigma: 7).cropped(to: frame)
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: light, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: light, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: light, w: 0)])
        return context.createCGImage(soft, from: frame)
    }

    static func pictures(_ cover: CGImage, for size: CGSize, scale: CGFloat, last: CGImage? = nil, shade: Double = 0) -> Pictures? {
        let source = CIImage(cgImage: cover), side = min(source.extent.width, source.extent.height)
        guard side > 8, size.width > 8, size.height > 8 else { return nil }
        let square = source.cropped(to: CGRect(x: source.extent.midX - side / 2, y: source.extent.midY - side / 2, width: side, height: side))
        func sized(_ image: CIImage, _ width: CGFloat) -> CIImage {
            let k = width / image.extent.width
            return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k))
        }
        // Small first: out of focus, there is nothing finer to keep. (Out of
        // focus, not a mist: its shapes are there still, in its own colours.
        // Three times as far out it was one grey-brown shade.)
        let small: CGFloat = 160, tiny = coloured(sized(square, small), side: Int(small))
        let blurred = tiny.applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.28, "inputContrast": 1.04]).clampedToExtent()
            .applyingGaussianBlur(sigma: 6.2).cropped(to: CGRect(x: 0, y: 0, width: small, height: small))
        let light = lightest(blurred, side: Int(small))
        let dim = min(0.80, brightest / max(0.01, light))
        let wide: CGFloat = 960, tall = (wide * size.height / size.width).rounded(), fill = max(wide, tall)
        // (Once more at this size, or the small picture's points show in it.)
        var soft = sized(blurred, fill).clampedToExtent().applyingGaussianBlur(sigma: Double(fill / small) * 1.3).cropped(to: CGRect(x: 0, y: 0, width: fill, height: fill))
        soft = soft.transformed(by: CGAffineTransform(translationX: (wide - fill) / 2, y: (tall - fill) / 2))
        let frame = CGRect(x: 0, y: 0, width: wide, height: tall)
        soft = soft.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: dim, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: dim, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: dim, w: 0)])
        // Falling off to the corners, as light through a lens does.
        let edge = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: wide * 0.5, y: tall * 0.42), "inputRadius0": wide * 0.20, "inputRadius1": wide * 0.74,
                                                                   "inputColor0": CIColor.white, "inputColor1": CIColor(red: 0.42, green: 0.42, blue: 0.42)])?.outputImage
        if let edge { soft = edge.cropped(to: frame).applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": soft]) }
        // A trace of grain, so so slow a shade does not band.
        let grain = CIFilter(name: "CIRandomGenerator")?.outputImage?.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.012, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.012, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0.012, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)])
        if let grain { soft = grain.cropped(to: frame).applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": soft]) }
        let shown = min(side, Places(size).square.width * Places.forward * scale)
        guard let softImage = context.createCGImage(soft, from: frame),
              let coverImage = context.createCGImage(sized(square, shown.rounded()), from: CGRect(x: 0, y: 0, width: shown.rounded(), height: shown.rounded())) else { return nil }
        return Pictures(soft: softImage, cover: coverImage, last: last.flatMap { unfocused($0, shade: shade) })
    }

    /// A small picture with its greys taking on the colour there is in it: a
    /// white sleeve with a blue drawing on it lies in blue, where white made
    /// as dark as it has to be was a plain grey. A picture with no colour at
    /// all stays as it is.
    static func coloured(_ image: CIImage, side: Int) -> CIImage {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        context.render(image, toBitmap: &pixels, rowBytes: side * 4, bounds: CGRect(x: 0, y: 0, width: side, height: side), format: .RGBA8, colorSpace: space)
        func colour(_ k: Int) -> SIMD3<Double> { SIMD3(Double(pixels[k]), Double(pixels[k + 1]), Double(pixels[k + 2])) / 255 }
        func strength(_ c: SIMD3<Double>) -> Double { c.max() > 0.04 ? (c.max() - c.min()) / c.max() : 0 }
        var sum = SIMD3<Double>(repeating: 0), all = 0.0
        for k in stride(from: 0, to: pixels.count, by: 4) { let c = colour(k), weight = strength(c) * strength(c) * c.max(); sum += c * weight; all += weight }
        let there = Easing.smoothstep((all / Double(side * side) - 0.004) / 0.03)
        guard there > 0.01, all > 0 else { return image }
        // (No stronger than a colour is on a wall: four fifths of its own.)
        let own = sum / all, tint = 0.2 + 0.8 * own / max(0.05, own.max())
        for k in stride(from: 0, to: pixels.count, by: 4) {
            let c = colour(k), grey = 0.85 * there * (1 - min(1, 2.2 * strength(c))), out = c * (1 - grey) + c * tint * grey
            for n in 0..<3 { pixels[k + n] = UInt8(min(255, max(0, out[n] * 255))) }
        }
        return CIImage(bitmapData: Data(pixels), bytesPerRow: side * 4, size: CGSize(width: side, height: side), format: .RGBA8, colorSpace: space)
    }

    /// How light the lightest tenth of a small picture is, 0...1.
    private static func lightest(_ image: CIImage, side: Int) -> Double {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        context.render(image, toBitmap: &pixels, rowBytes: side * 4, bounds: CGRect(x: 0, y: 0, width: side, height: side), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var lights: [Double] = []
        lights.reserveCapacity(side * side)
        for k in 0..<(side * side) {
            let red = Double(pixels[4 * k]) / 255, green = Double(pixels[4 * k + 1]) / 255, blue = Double(pixels[4 * k + 2]) / 255
            lights.append(LyricLegibility.luminance(SIMD3(red, green, blue)))
        }
        lights.sort()
        return lights[Int(Double(lights.count - 1) * 0.9)]
    }
}
