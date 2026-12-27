import XCTest
@testable import VersoCustom

/// The typing dots that stand for an instrumental break (`InterludeDots`):
/// how they hop, gather before the next line, answer the music and take the
/// lyric colours.
final class InterludeDotsTests: XCTestCase {
    private let album: [SIMD3<Float>] = [SIMD3(0.12, 0.55, 0.85), SIMD3(0.75, 0.25, 0.6), SIMD3(0.95, 0.6, 0.2),
                                         SIMD3(0.1, 0.1, 0.2), SIMD3(0.3, 0.75, 0.55)]

    private func cue(_ gap: VCVocalGap, _ time: Double, lead: Double = 1,
                     audio: InterludeDots.Audio? = nil) throws -> InstrumentalCue {
        try XCTUnwrap(gap.instrumentalCue(at: time, previewLead: lead, audio: audio))
    }

    private func pose(_ cue: InstrumentalCue, reduceMotion: Bool = false) -> InterludeDots.Pose {
        InterludeDots.pose(cue, reduceMotion: reduceMotion)
    }

    private func focus(_ cue: InstrumentalCue) -> Double {
        InterludeDots.focus(elapsed: cue.elapsed, span: cue.span)
    }

    // MARK: Break style

    /// The orbs and their "Break style" went on 3 Dec 2026. A style saved by
    /// an earlier build is never read, and a kept lyric style drops it.
    @MainActor
    func testASavedBreakStyleIsIgnored() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.BreakStyle")
        for key in ["custom.interlude.style", "custom.thinkingOrb.style"] {
            defaults.set("weaving", forKey: key)
            XCTAssertFalse(LyricStyleProfiles.keys.contains(key))
            XCTAssertFalse(SettingsCatalogue.keys.contains(key))
            XCTAssertNil(ShippedDefaults.floatingStyle[key])
            XCTAssertNil(LyricStyleProfiles(defaults: defaults).current()[key])
        }
        let settings = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        settings.reloadLyricStyle()
        XCTAssertTrue(settings.showInterludes)
        settings.showInterludes = false
        XCTAssertFalse(VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter()).showInterludes,
                       "the on/off switch stays")
    }

    // MARK: Hops

    /// The dots light in turn, and are small: they never stand in the way of the wallpaper.
    func testTheTypingDotsHopInTurn() throws {
        let peaks = (0..<3).map { index in
            stride(from: 0.0, through: 1.2, by: 0.01).max {
                InterludeDots.wave(index: index, elapsed: $0) < InterludeDots.wave(index: index, elapsed: $1)
            }!
        }
        XCTAssertEqual(peaks, peaks.sorted())
        XCTAssertEqual(peaks[1] - peaks[0], InterludeDots.stagger, accuracy: 0.011)
        XCTAssertEqual(InterludeDots.wave(index: 2, elapsed: 0), 0)
        // (The owner, 28 Dec 2026: "supposed to be unobtrusive".)
        for size in [30.0, 40, 90, 150] {
            XCTAssertLessThanOrEqual(InterludeDots.dot(baseSize: size), max(InterludeDots.minDot, size * 0.2) + 0.001)
        }
        XCTAssertEqual(InterludeDots.dot(baseSize: 1000), InterludeDots.maxDot)
    }

    // MARK: Focus

    func testOpenBreakNeitherFocusesNorEnds() throws {
        XCTAssertEqual(InterludeDots.focus(elapsed: 100, span: nil), 0)
        let open = try cue(VCVocalGap(start: 10, end: -1, nextVocal: -1), 40)
        XCTAssertEqual(focus(open), 0)
        XCTAssertEqual(pose(open).scale, 1)
    }

    func testTheDotsGatherInTheLastTwoSeconds() throws {
        XCTAssertEqual(InterludeDots.focusWindow, 2)
        XCTAssertEqual(InterludeDots.focusScale, 0.86)
        let span = 20.0, end = span - WallpaperMotion.interludeOut
        XCTAssertEqual(InterludeDots.focus(elapsed: end - 2.01, span: span), 0)
        XCTAssertEqual(InterludeDots.focus(elapsed: end - 1, span: span), 0.5, accuracy: 1e-9)
        XCTAssertEqual(InterludeDots.focus(elapsed: end, span: span), 1)
        XCTAssertEqual(InterludeDots.focus(elapsed: span, span: span), 1)
        // A 3 s break focuses over its last 1.5 s.
        XCTAssertEqual(InterludeDots.focus(elapsed: 3 - 0.4 - 1.5 - 0.01, span: 3), 0)
        XCTAssertGreaterThan(InterludeDots.focus(elapsed: 3 - 0.4 - 1.4, span: 3), 0)

        let gap = VCVocalGap(start: 10, end: 30, nextVocal: 1)   // up until 29
        XCTAssertEqual(pose(try cue(gap, 18)).scale, 1)
        let crossing = pose(try cue(gap, 27.6)).scale
        XCTAssertLessThan(crossing, 1)
        XCTAssertGreaterThan(crossing, InterludeDots.focusScale)
        XCTAssertEqual(pose(try cue(gap, 28.6)).scale, InterludeDots.focusScale, accuracy: 1e-9)
    }

    // MARK: Motion

    func testReduceMotionKeepsTheDotsTheirSize() throws {
        let gap = VCVocalGap(start: 10, end: 30, nextVocal: 1)
        let loud = InterludeDots.Audio(level: 1, onset: 1)
        let poses = try [10.6, 11.0, 14.0, 17.3, 22.9].map { pose(try cue(gap, $0, audio: loud), reduceMotion: true) }
        for pose in poses {
            XCTAssertEqual(pose.scale, 1, "no growing in, gathering or shrinking away")
            XCTAssertEqual(pose.dotScale, 1, "the music does not swell them")
        }
        // Arrival and leaving are opacity alone.
        XCTAssertLessThan(poses.first!.opacity, 1)
        XCTAssertEqual(poses[2].opacity, 1)
        XCTAssertLessThan(pose(try cue(gap, 28.85), reduceMotion: true).opacity, 1)
        XCTAssertEqual(pose(try cue(gap, 28.85), reduceMotion: true).scale, 1)
    }

    func testEaseInAndShrinkAwayTiming() throws {
        let gap = VCVocalGap(start: 10, end: 30, nextVocal: 1)
        let lead = 1.0, cueEnd = 30 - lead
        let delay = WallpaperMotion.interludeInDelay, ease = WallpaperMotion.interludeIn
        XCTAssertEqual(ease, 0.5)
        XCTAssertEqual(WallpaperMotion.interludeOut, 0.4)
        XCTAssertNil(gap.instrumentalCue(at: 10 + delay, previewLead: lead), "nothing before the delay")
        XCTAssertEqual(try cue(gap, 10 + delay + ease / 2).entering, 0.5, accuracy: 1e-9)
        XCTAssertEqual(try cue(gap, 10 + delay + ease).entering, 1, accuracy: 1e-9)
        XCTAssertEqual(try cue(gap, 10 + delay + ease).leaving, 0)
        XCTAssertEqual(try cue(gap, 12).span, 19)
        XCTAssertEqual(try XCTUnwrap(try cue(gap, 12).remaining), 17, accuracy: 1e-9)
        XCTAssertEqual(InterludeDots.enterScale, 0.55)
        XCTAssertEqual(InterludeDots.exitScale, 0.30)
        // Grows from 55% as it fades in.
        let start = pose(try cue(gap, 10 + delay + 0.001))
        XCTAssertEqual(start.scale, InterludeDots.enterScale, accuracy: 0.03)
        // Shrinks to 30% (of its focused size) and fades over the 0.4 s
        // before the next line's preview.
        let half = try cue(gap, cueEnd - WallpaperMotion.interludeOut / 2)
        XCTAssertEqual(half.leaving, 0.5, accuracy: 1e-9)
        XCTAssertEqual(half.opacity, 0.5, accuracy: 1e-9)
        let leaving = pose(try cue(gap, cueEnd - 0.01))
        XCTAssertEqual(leaving.scale, InterludeDots.exitScale * InterludeDots.focusScale, accuracy: 0.03)
        XCTAssertLessThan(leaving.opacity, 0.01)
        XCTAssertNil(gap.instrumentalCue(at: cueEnd, previewLead: lead))
        let open = try cue(VCVocalGap(start: 10, end: -1, nextVocal: -1), 40)
        XCTAssertEqual(open.leaving, 0)
        XCTAssertNil(open.remaining)
    }

    // MARK: Audio

    func testAudioSmoothingAttacksIn60msAndReleasesIn250ms() {
        XCTAssertEqual(InterludeDots.attack, 0.06)
        XCTAssertEqual(InterludeDots.release, 0.25)
        var follower = InterludeDots.AudioFollower()
        _ = follower.step(level: 0, onset: 0, wall: 100)
        var audio = InterludeDots.Audio(level: 0, onset: 0)
        for frame in 1...6 { audio = follower.step(level: 1, onset: 1, wall: 100 + Double(frame) / 100) }
        XCTAssertEqual(audio.level, 1 - exp(-1), accuracy: 0.01, "63% of a step in one attack time")
        XCTAssertEqual(audio.onset, 1 - exp(-1), accuracy: 0.01)
        for frame in 7...200 { audio = follower.step(level: 1, onset: 1, wall: 100 + Double(frame) / 100) }
        XCTAssertEqual(audio.level, 1, accuracy: 1e-6)
        let top = 102.0
        for frame in 1...25 { audio = follower.step(level: 0, onset: 0, wall: top + Double(frame) / 100) }
        XCTAssertEqual(audio.level, exp(-1), accuracy: 0.01, "falls to 37% in one release time")
        // The same frame twice changes nothing.
        let again = follower.step(level: 1, onset: 1, wall: top + 0.25)
        XCTAssertEqual(again, audio)
        // A stall is one short step, not a jump.
        let stalled = follower.step(level: 1, onset: 1, wall: top + 5)
        XCTAssertLessThan(stalled.level, 1)
        // At 24 fps (a break's frame rate) it lands in the same place.
        var slow = InterludeDots.AudioFollower(), fast = InterludeDots.AudioFollower()
        _ = slow.step(level: 0, onset: 0, wall: 0); _ = fast.step(level: 0, onset: 0, wall: 0)
        var a = slow.audio, b = fast.audio
        for frame in 1...24 { a = slow.step(level: 0.8, onset: 0, wall: Double(frame) / 24) }
        for frame in 1...120 { b = fast.step(level: 0.8, onset: 0, wall: Double(frame) / 120) }
        XCTAssertEqual(a.level, b.level, accuracy: 1e-6)
    }

    func testTheMusicSwellsTheDots() throws {
        XCTAssertEqual(InterludeDots.targets(rms: 0.1, bass: 0.2, pulse: 0.5).level, 0.42, accuracy: 1e-9)
        XCTAssertEqual(InterludeDots.targets(rms: 1, bass: 1, pulse: 3).level, 1)
        XCTAssertEqual(InterludeDots.targets(rms: 1, bass: 1, pulse: 3).onset, 1)

        let gap = VCVocalGap(start: 10, end: 30, nextVocal: 1)
        let quiet = pose(try cue(gap, 16))
        let loud = pose(try cue(gap, 16, audio: .init(level: 1, onset: 1)))
        XCTAssertEqual(quiet.dotScale, 1)
        XCTAssertEqual(loud.dotScale, 1 + 0.12 + 0.25, accuracy: 1e-9)
        XCTAssertEqual(loud.scale, quiet.scale, "the dots swell where they are")
    }

    // MARK: Colour

    @MainActor
    private func ink(backdrop: Double, mode: LyricColourMode = .albumDrift, increaseContrast: Bool = false,
                     ownDark: Bool = false) -> LyricInk {
        let director = LyricInkDirector()
        var ink = LyricInk.white
        // The user's own dark colours (Pastel off): the only way to dark lyrics.
        let picked = [OKLab(l: 0.40, chroma: 0.15, hue: 4.6), OKLab(l: 0.42, chroma: 0.16, hue: 5.6),
                      OKLab(l: 0.38, chroma: 0.14, hue: 2.4)]
        for frame in 0..<300 {
            var inputs = LyricInkDirector.Inputs(mode: ownDark ? .customGradient : mode, custom: ownDark ? picked : [],
                                                 album: album, backdrop: backdrop, increaseContrast: increaseContrast,
                                                 accent: Perceptual.oklab(sRGB: SIMD3(0.95, 0.6, 0.2)))
            inputs.pastel = !ownDark
            ink = director.ink(inputs, wall: Double(frame) / 60)
        }
        return ink
    }

    @MainActor
    func testDarkLyricsGiveDeepDots() {
        // Automatic colours stay light on a light wallpaper, dots included.
        XCTAssertEqual(ink(backdrop: 0.85).dark, 0)
        let deep = ink(backdrop: 0.85, ownDark: true)
        XCTAssertEqual(deep.dark, 1)
        XCTAssertEqual(deep.interludeDots.count, 3)
        for dot in deep.interludeDots {
            XCTAssertLessThan(dot.l, 0.6, "a deep dot")
            XCTAssertGreaterThanOrEqual(Perceptual.contrast(Perceptual.luminance(dot), 0.85), 2.95)
        }
        // Their colours are the palette's, not one hue three times.
        XCTAssertNotEqual(deep.interludeDots[1], deep.interludeDots[2])
        // The highlight in the middle, its neighbours either side.
        let shown = InterludeDotsView.colours(ink: deep, accent: .red)
        XCTAssertEqual(shown.dots, [1, 0, 2].map { Perceptual.color(deep.interludeDots[$0]) })
        XCTAssertEqual(shown.shade, .white.opacity(0.35), "a light shade under deep dots")

        let bright = ink(backdrop: 0.05)
        XCTAssertEqual(bright.dark, 0)
        for dot in bright.interludeDots {
            XCTAssertGreaterThanOrEqual(Perceptual.contrast(Perceptual.luminance(dot), 0.05), 2.95)
        }
        XCTAssertEqual(InterludeDotsView.colours(ink: bright, accent: .red).shade, .black.opacity(0.25))
        // Ink no director made: the album accent.
        XCTAssertEqual(InterludeDotsView.colours(ink: .white, accent: .red).dots, [.red, .red, .red])
        // Every colour mode gives them colours, Static white and its deep neutral included.
        for mode in LyricColourMode.allCases {
            XCTAssertEqual(ink(backdrop: 0.05, mode: mode).interludeDots.count, 3, mode.rawValue)
            XCTAssertEqual(ink(backdrop: 0.85, mode: mode).interludeDots.count, 3, mode.rawValue)
        }
    }

    @MainActor
    func testIncreaseContrastHoldsTheDotColoursToFourAndAHalf() {
        let ink = ink(backdrop: 0.05, increaseContrast: true)
        XCTAssertEqual(ink.interludeDots.count, 3)
        for dot in ink.interludeDots {
            XCTAssertGreaterThanOrEqual(Perceptual.contrast(Perceptual.luminance(dot), ink.backdrop), 4.45)
        }
    }
}
