import AppKit
import XCTest
@testable import VersoCustom

/// The November 2026 defaults (`ShippedDefaults`): each key read through
/// its real store on empty preferences, the expected values written out
/// from the owner's settings rather than read from the constants; the
/// migration that keeps an existing install's old defaults; and the
/// defaults that must stay off for privacy. Throwaway preferences only.
@MainActor
final class ShippedDefaultsTests: XCTestCase {
    private func suite() -> UserDefaults { LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.Defaults") }

    private func settings(_ defaults: UserDefaults) -> VersoCustom.Settings {
        VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
    }

    private func styles(_ defaults: UserDefaults, settings: VersoCustom.Settings) -> LyricStyles {
        LyricStyles(defaults: defaults, edited: LyricStyle(settings: settings, colours: LyricColourOptions(defaults: defaults),
                                                          highlights: LyricHighlightOptions(defaults: defaults),
                                                          defaults: defaults),
                    notifications: NotificationCenter())
    }

    // MARK: - New installs

    func testANewInstallStartsWithTheOwnersWallpaperAndBehaviour() {
        let s = settings(suite())
        XCTAssertEqual(s.backgroundMode, .visualizer)
        XCTAssertEqual(s.audioVisualizerStyle, .starTrails)
        XCTAssertEqual(s.patternStyle?.rawValue, 9)
        XCTAssertEqual(s.shaderStyle?.rawValue, "flock")
        XCTAssertEqual(s.preferredScrimStrength, 0.77, accuracy: 1e-9)
        XCTAssertEqual(s.motionPlacement, .fit)
        XCTAssertFalse(s.useMotionArtwork)
        XCTAssertTrue(s.audioReactiveEnabled)
        XCTAssertEqual(s.audioSensitivity, 3.0)
        XCTAssertEqual(s.noLyrics, .trackName)
        XCTAssertEqual(s.onBattery, .lightEffects, "the wallpaper stays on battery, at 30 frames a second")
        XCTAssertEqual(s.animationRate, .smooth)
        XCTAssertEqual(s.effectSpeed, 0.95)
        XCTAssertEqual(s.musicVideoFallback, .shader); XCTAssertEqual(s.musicVideoDim, 0.14); XCTAssertEqual(s.musicVideoBlur, 6); XCTAssertEqual(s.musicVideoFraming, .ambient)
        XCTAssertFalse(s.musicVideoOnline, "looking for videos online is asked for")
        // Unchanged, and the owner's too.
        XCTAssertEqual(s.patternOpacity, 0.85)
        XCTAssertEqual(s.vividness, 1.0)
        XCTAssertEqual(s.motionBlur, 5.0)
        XCTAssertTrue(s.respectLowPower)
        XCTAssertTrue(s.pauseWhenCovered)
        XCTAssertEqual(s.motionExclusions, [])
        XCTAssertEqual(s.actionWordStrength, .wild, "left as it was")
        XCTAssertTrue(s.advancedIsDefault, "Reset Adjustments' values are the shipped ones")
    }

    func testANewInstallStartsWithTheOwnersDesktopLyricStyle() {
        let d = suite()
        let s = settings(d)
        assertOwnersDesktopStyle(s, LyricColourOptions(defaults: d), LyricHighlightOptions(defaults: d), d)
        // The same through `reloadLyricStyle`, after a style with other values.
        let other = suite()
        let reloaded = settings(other)
        other.set("torque", forKey: "lyricComposition")
        other.set(0.9, forKey: "lyricScale")
        other.set("slab", forKey: "fontChoice")
        reloaded.reloadLyricStyle()
        XCTAssertEqual(reloaded.lyricComposition, .torque)
        for key in LyricStyleProfiles.keys { other.removeObject(forKey: key) }
        reloaded.reloadLyricStyle()
        assertOwnersDesktopStyle(reloaded, LyricColourOptions(defaults: other), LyricHighlightOptions(defaults: other), other)
    }

    private func assertOwnersDesktopStyle(_ s: VersoCustom.Settings, _ colours: LyricColourOptions,
                                          _ highlights: LyricHighlightOptions, _ d: UserDefaults,
                                          line: UInt = #line) {
        XCTAssertEqual(s.fontChoice, .appleMusic, line: line)
        XCTAssertEqual(s.lyricComposition, .book, line: line)
        XCTAssertEqual(s.lyricScale, 1.5, line: line)
        XCTAssertEqual(s.nextWordPreviewLead, 0.25, line: line)
        XCTAssertEqual(s.wordEntranceMix, ["satinRibbon", "domino", "drop"], line: line)
        XCTAssertTrue(s.wordEntranceMix.allSatisfy { WordArrival(rawValue: $0) != nil }, line: line)
        XCTAssertEqual(s.wordArrivalByStyle["cutout"], "cutoutSlide", line: line)
        XCTAssertEqual(s.wordArrivalByStyle["automatic"], "automatic", line: line)
        XCTAssertNil(s.wordArrivalByStyle["constellation"], "merged into Scattered", line: line)
        XCTAssertEqual(s.wordArrivalByStyle.count, 6, line: line)
        XCTAssertTrue(s.wordArrivalByStyle.values.allSatisfy { WordArrival(rawValue: $0) != nil }, line: line)
        XCTAssertEqual(s.wordRevealByStyle, ["scattered": true], line: line)
        XCTAssertEqual(s.nextWordPreviewByStyle, ["cutout": true, "scattered": true], line: line)
        // Every entry names a layout there is (or Custom Mix's "automatic").
        let named = Set(s.wordArrivalByStyle.keys).union(s.wordRevealByStyle.keys).union(s.nextWordPreviewByStyle.keys)
        XCTAssertEqual(named.filter { $0 != "automatic" && LyricComposition(rawValue: $0) == nil }, [], line: line)
        XCTAssertFalse(s.editorialTypography, line: line)
        XCTAssertEqual(s.editorialAmount, 1.0, line: line)
        XCTAssertFalse(s.randomizeLyricFonts, line: line)
        XCTAssertTrue(s.showInterludes, line: line)
        XCTAssertTrue(s.messageCards, line: line)
        XCTAssertEqual(colours.mode, .sungSweep, line: line)
        XCTAssertEqual(colours.speed, 0.8259117625584113, accuracy: 1e-9, line: line)
        XCTAssertEqual(colours.strength, 2.0, line: line)
        XCTAssertFalse(colours.pastel, line: line)
        XCTAssertEqual(highlights.mode, .album, line: line)
        XCTAssertTrue(BackingVocals.isOn(in: d), line: line)
        XCTAssertTrue(LyricCreditCues.isOn(in: d), line: line)
        XCTAssertTrue(OpeningTitle.isOn(in: d), line: line)
        XCTAssertTrue(OpeningTitle.showsCover(in: d), line: line)
        let style = LyricStyle(settings: s, colours: colours, highlights: highlights, defaults: d)
        XCTAssertEqual(style.readingDisplay, .below, line: line)
        XCTAssertTrue(style.showsTranslations, line: line)
    }

    func testANewInstallStartsWithTheOwnersOtherStores() {
        let d = suite()
        let visualizer = VisualizerPreferences(defaults: d)
        XCTAssertEqual(visualizer.punch, 2.0)
        XCTAssertEqual(visualizer.starTrailsColours, .album)
        XCTAssertTrue(visualizer.heavyScenesOnMainDisplayOnly)

        let desktop = DesktopOptions(defaults: d)
        XCTAssertFalse(desktop.automaticTextBacking)
        XCTAssertEqual(desktop.textBacking, 0.0)
        XCTAssertTrue(desktop.showsControlsOnHover)
        XCTAssertEqual(desktop.playerStyle, .framed); XCTAssertTrue(desktop.hidesMenuBar)
        desktop.playerStyle = nil
        XCTAssertNil(DesktopOptions(defaults: d).playerStyle, "by the layout under it, once chosen, is kept")

        let floating = FloatingLyricsOptions(defaults: d)
        XCTAssertEqual(floating.textSize, 52.0)
        XCTAssertEqual(floating.backdrop, 0.0)

        let extras = LunalyrExtras(defaults: d)
        XCTAssertEqual(extras.lyricCardComposition, .torque)
        XCTAssertTrue(extras.showsMenuBarLine); XCTAssertEqual(extras.menuBarLength, 64)
        XCTAssertTrue(extras.hidesWhileMirroring)
        XCTAssertTrue(extras.showsTranslations)

        XCTAssertTrue(MachineTranslationOptions(defaults: d).enabled)

        let rotation = LyricLayoutRotation(defaults: d)
        XCTAssertEqual(rotation.count(for: .spoken), 3, "with Cascade's song since the merge")
        XCTAssertEqual(rotation.count(for: .torque), 2)
        XCTAssertEqual(rotation.count(for: .scattered), 2)
        XCTAssertEqual(rotation.count(for: .cutout), 1)
        XCTAssertEqual(rotation.count(for: .hinge), 1)
        XCTAssertEqual(rotation.count(for: .road), 0)
        XCTAssertEqual(rotation.sequence.count, 9, "songs a round")

        XCTAssertTrue(OpeningTitle.keeps(in: d))
        XCTAssertEqual(OpeningTitle.keptStrength(d), 1.0)
        let place = OpeningTitle.Placement.stored(d)
        XCTAssertEqual(Double(place.corner?.x ?? -9), 0.06243578529434372, accuracy: 1e-9)
        XCTAssertEqual(Double(place.corner?.y ?? -9), 0.08067447569994231, accuracy: 1e-9)
        XCTAssertEqual(place.scale, 0.8931764417736521, accuracy: 1e-9)
        XCTAssertTrue(place.isStandard)

        let card = cardModel(d)
        XCTAssertEqual(card.aspect, .landscape)
        XCTAssertEqual(card.formats, [.gif])
        XCTAssertEqual(card.textScale, 1.1, accuracy: 1e-9)
        XCTAssertFalse(card.useSong)
    }

    private func cardModel(_ defaults: UserDefaults) -> LyricCardPopoutModel {
        LyricCardPopoutModel(source: LyricCardSource(
            trackKey: { "" }, title: { "" }, artist: { "" }, hasSong: { false }, rows: { [] }, activeRow: { nil },
            content: { _, _, _ in nil }, composition: { nil }, setComposition: { _ in },
            export: { _, _, _, _, _, _ in [] },
            pasteboard: NSPasteboard(name: NSPasteboard.Name("ShippedDefaultsTests.\(UUID().uuidString)")),
            defaults: defaults, followsTheSong: false))
    }

    /// "Let the track pick" and "follow the lyrics" are kept once chosen,
    /// though nothing stored now means a pinned one.
    /// Beat punch's default moved from 2.0 to 1.0 on 27 Nov 2026: a value
    /// anyone set is kept, and an existing install was given 1.0 already.
    func testAStoredBeatPunchIsKept() {
        for stored in [0.0, 0.6, 2.0] {
            let d = suite()
            d.set(stored, forKey: VisualizerPreferences.Key.punch)
            XCTAssertEqual(VisualizerPreferences(defaults: d).punch, stored)
        }
        XCTAssertEqual(DefaultsMigration.legacy[VisualizerPreferences.Key.punch] as? Double, 1.0)
    }

    func testChoosingNoPinIsKept() {
        let d = suite()
        let s = settings(d)
        s.patternStyle = nil
        s.shaderStyle = nil
        let extras = LunalyrExtras(defaults: d)
        extras.lyricCardComposition = nil
        d.set("", forKey: BackingVocals.styleKey)
        let again = settings(d)
        XCTAssertNil(again.patternStyle)
        XCTAssertNil(again.shaderStyle)
        XCTAssertNil(LunalyrExtras(defaults: d).lyricCardComposition)
        // A pin is kept as before.
        again.patternStyle = .ripples
        again.shaderStyle = .paper
        XCTAssertEqual(settings(d).patternStyle, .ripples)
        XCTAssertEqual(settings(d).shaderStyle, .paper)
    }

    func testTheTitlePlaceResetsToTheShippedPlace() {
        let d = suite()
        OpeningTitle.Placement(corner: CGPoint(x: 0.2, y: 0.3), scale: 1.2).store(d)
        XCTAssertFalse(OpeningTitle.Placement.stored(d).isStandard)
        OpeningTitle.Placement.reset(d)
        XCTAssertTrue(OpeningTitle.Placement.stored(d).isStandard)
        // The worked-out place, an older install's, is stored as such.
        OpeningTitle.Placement(corner: nil, scale: 1).store(d)
        XCTAssertNil(OpeningTitle.Placement.stored(d).corner)
        XCTAssertEqual(OpeningTitle.Placement.stored(d).scale, 1)
    }

    /// A new install's Floating style is the owner's own; the Desktop
    /// style is the defaults.
    func testANewInstallGetsTheOwnersFloatingStyle() {
        let d = suite()
        XCTAssertFalse(DefaultsMigration.run(d))
        XCTAssertEqual(d.string(forKey: DefaultsMigration.doneKey), "new")
        XCTAssertNil(d.object(forKey: "backgroundMode"), "the new defaults are read, not written")
        let s = settings(d)
        let both = styles(d, settings: s)
        let floating = both.style(for: .floating)
        XCTAssertEqual(floating.settings.lyricComposition, .hinge)
        XCTAssertEqual(floating.settings.lyricScale, 1.0)
        XCTAssertTrue(floating.settings.editorialTypography)
        XCTAssertEqual(floating.settings.wordArrivalByStyle["spoken"], "mix")
        XCTAssertEqual(floating.colours.speed, 2.0)
        XCTAssertTrue(floating.colours.pastel)
        XCTAssertEqual(floating.colours.mode, .sungSweep)
        XCTAssertEqual(floating.highlights.mode, .album)
        XCTAssertEqual(floating.settings.fontChoice, .appleMusic)
        let desktop = both.style(for: .desktop)
        XCTAssertEqual(desktop.settings.lyricComposition, .book)
        XCTAssertEqual(desktop.settings.lyricScale, 1.5)
        XCTAssertFalse(desktop.colours.pastel)
    }

    /// Book is for new installs only (25 Dec 2026). One from before, which
    /// never chose a layout and has nothing stored for it, goes on showing
    /// Custom Mix: on the style in use, both kept ones and every monitor's.
    func testAnInstallFromBeforeBookKeepsItsLayoutEverywhere() {
        let d = suite()
        d.set("new", forKey: DefaultsMigration.doneKey) // 2.5.0's, a new install then
        d.set(true, forKey: "hasOnboarded")
        d.set(["lyricScale": 1.2], forKey: LyricStyleProfiles.storeKey(.desktop))
        d.set(["lyricComposition": "hinge"], forKey: LyricStyleProfiles.storeKey(.floating))
        let second = MonitorLookSlots.storeKey(LookSlot(display: "second", surface: .desktop))
        let third = MonitorLookSlots.storeKey(LookSlot(display: "third", surface: .desktop))
        d.set(["backgroundMode": "pattern"], forKey: second)
        d.set(["lyricComposition": "torque"], forKey: third)
        XCTAssertFalse(DefaultsMigration.run(d))
        XCTAssertNil(settings(d).lyricComposition)
        XCTAssertEqual(d.dictionary(forKey: LyricStyleProfiles.storeKey(.desktop))?["lyricComposition"] as? String, "automatic")
        XCTAssertEqual(d.dictionary(forKey: LyricStyleProfiles.storeKey(.floating))?["lyricComposition"] as? String, "hinge")
        XCTAssertEqual(d.dictionary(forKey: second)?["lyricComposition"] as? String, "automatic")
        XCTAssertEqual(d.dictionary(forKey: third)?["lyricComposition"] as? String, "torque")
        // Once: a layout taken away later by hand reads as a new install's.
        d.removeObject(forKey: "lyricComposition")
        XCTAssertFalse(DefaultsMigration.run(d))
        XCTAssertNil(d.object(forKey: "lyricComposition"))

        let chosen = suite()
        chosen.set("new", forKey: DefaultsMigration.doneKey)
        chosen.set("torque", forKey: "lyricComposition")
        DefaultsMigration.run(chosen)
        XCTAssertEqual(settings(chosen).lyricComposition, .torque)
    }

    /// The owner's look of 26 Dec 2026 is for new installs only: one from
    /// before goes on as it was, what it had chosen and what it never had.
    func testAnInstallFromBeforeTheOwnersLookKeepsItsOwn() {
        let d = suite()
        d.set("new", forKey: DefaultsMigration.doneKey); d.set("started", forKey: DefaultsMigration.bookKey) // 2.5.0's
        d.set(0.6, forKey: "custom.nextWordPreviewLead")
        let second = MonitorLookSlots.storeKey(LookSlot(display: "second", surface: .desktop)), third = MonitorLookSlots.storeKey(LookSlot(display: "third", surface: .floating))
        d.set(["effectSpeed": 1.4], forKey: second); d.set(["lyricScale": 1.0], forKey: third)
        DefaultsMigration.run(d)
        let s = settings(d), desktop = DesktopOptions(defaults: d), extras = LunalyrExtras(defaults: d)
        XCTAssertEqual(s.shaderStyle, .lightTrails); XCTAssertEqual(s.effectSpeed, 1); XCTAssertEqual(s.nextWordPreviewLead, 0.6); XCTAssertEqual(s.musicVideoDim, 0.35); XCTAssertEqual(s.musicVideoFraming, .fill)
        XCTAssertEqual(s.wordEntranceMix, ["cutoutHighlight", "orbit", "lift", "fade"]); XCTAssertEqual(s.wordArrivalByStyle["spoken"], "fade")
        XCTAssertNil(desktop.playerStyle); XCTAssertFalse(desktop.hidesMenuBar); XCTAssertFalse(extras.showsMenuBarLine); XCTAssertEqual(extras.menuBarLength, 36); XCTAssertEqual(extras.lyricCardComposition, .scattered); XCTAssertEqual(FloatingLyricsOptions(defaults: d).textSize, 93); XCTAssertEqual(VisualizerPreferences(defaults: d).punch, 1)
        XCTAssertEqual(d.dictionary(forKey: second)?["effectSpeed"] as? Double, 1.4); XCTAssertEqual(d.dictionary(forKey: second)?["shaderStyle"] as? String, "lightTrails")
        XCTAssertEqual(d.dictionary(forKey: third)?["custom.nextWordPreviewLead"] as? Double, 0.45); XCTAssertNil(d.dictionary(forKey: third)?["shaderStyle"], "a lyric style holds no wallpaper")
        // Once: and a new install is never given the old ones.
        d.removeObject(forKey: "effectSpeed"); DefaultsMigration.run(d); XCTAssertNil(d.object(forKey: "effectSpeed"))
        let new = suite(); DefaultsMigration.run(new); new.set(true, forKey: "hasOnboarded"); DefaultsMigration.run(new)
        XCTAssertNil(new.object(forKey: "shaderStyle")); XCTAssertEqual(settings(new).shaderStyle, .flock)
    }

    /// A new install stays one on its second launch.
    func testANewInstallStaysOnBook() {
        let d = suite()
        DefaultsMigration.run(d)
        d.set(true, forKey: "hasOnboarded")
        DefaultsMigration.run(d)
        XCTAssertNil(d.object(forKey: "lyricComposition"))
        XCTAssertEqual(settings(d).lyricComposition, .book)
    }

    // MARK: - Existing installs

    func testAnExistingInstallKeepsEveryOldDefault() {
        let d = suite()
        d.set(true, forKey: "hasOnboarded")
        d.set("pattern", forKey: "backgroundMode") // chosen: kept
        d.set(0.5, forKey: "scrimStrength")
        XCTAssertTrue(DefaultsMigration.run(d))
        XCTAssertEqual(d.string(forKey: DefaultsMigration.doneKey), "kept")
        XCTAssertNil(d.object(forKey: LyricStyleProfiles.storeKey(.floating)), "no new Floating style")

        let s = settings(d)
        XCTAssertEqual(s.backgroundMode, .pattern)
        XCTAssertEqual(s.preferredScrimStrength, 0.5)
        XCTAssertEqual(s.audioVisualizerStyle, .aurora, "in Silk Ribbons' place")
        XCTAssertNil(s.patternStyle)
        XCTAssertNil(s.shaderStyle)
        XCTAssertEqual(s.motionPlacement, .fill)
        XCTAssertTrue(s.useMotionArtwork)
        XCTAssertFalse(s.audioReactiveEnabled)
        XCTAssertEqual(s.audioSensitivity, 1.0)
        XCTAssertEqual(s.noLyrics, .notice)
        XCTAssertEqual(s.onBattery, .lightEffects)
        XCTAssertEqual(s.animationRate, .balanced)
        assertOldStyle(s, LyricColourOptions(defaults: d), LyricHighlightOptions(defaults: d), d)

        let visualizer = VisualizerPreferences(defaults: d)
        XCTAssertEqual(visualizer.punch, 1.0)
        XCTAssertFalse(visualizer.heavyScenesOnMainDisplayOnly)
        let desktop = DesktopOptions(defaults: d)
        XCTAssertTrue(desktop.automaticTextBacking)
        XCTAssertEqual(desktop.textBacking, 0.35)
        let floating = FloatingLyricsOptions(defaults: d)
        XCTAssertEqual(floating.textSize, 44)
        XCTAssertEqual(floating.backdrop, 0.6)
        let extras = LunalyrExtras(defaults: d)
        XCTAssertNil(extras.lyricCardComposition)
        XCTAssertFalse(MachineTranslationOptions(defaults: d).enabled)
        let rotation = LyricLayoutRotation(defaults: d)
        // Layouts added since are left out until the user adds them.
        XCTAssertTrue(LyricLayoutRotation.order.allSatisfy { rotation.count(for: $0) == (LyricLayoutRotation.optIn.contains($0) ? 0 : 1) })
        XCTAssertFalse(OpeningTitle.keeps(in: d))
        XCTAssertEqual(OpeningTitle.keptStrength(d), OpeningTitle.restOpacity)
        XCTAssertNil(OpeningTitle.Placement.stored(d).corner, "the place worked out from the screen")
        XCTAssertEqual(OpeningTitle.Placement.stored(d).scale, 1)
        let card = cardModel(d)
        XCTAssertEqual(card.aspect, .portrait)
        XCTAssertEqual(card.formats, [.mp4, .png])
        XCTAssertEqual(card.textScale, 0.85, accuracy: 1e-9)
    }

    private func assertOldStyle(_ s: VersoCustom.Settings, _ colours: LyricColourOptions,
                                _ highlights: LyricHighlightOptions, _ d: UserDefaults, line: UInt = #line) {
        XCTAssertEqual(s.fontChoice, .manrope, line: line)
        // Constellation, read as Scattered since the merge (27 Nov 2026).
        XCTAssertEqual(s.lyricComposition, .scattered, line: line)
        XCTAssertEqual(s.wordEntranceMix, ["fade", "lift", "cutoutFold"], line: line)
        XCTAssertEqual(s.wordArrivalByStyle, [:], line: line)
        XCTAssertEqual(s.wordRevealByStyle, [:], line: line)
        XCTAssertEqual(s.nextWordPreviewByStyle, [:], line: line)
        XCTAssertEqual(colours.mode, .albumDrift, line: line)
        XCTAssertEqual(colours.speed, 1.0, line: line)
        XCTAssertEqual(colours.strength, 1.0, line: line)
        XCTAssertTrue(colours.pastel, line: line)
        XCTAssertEqual(highlights.mode, .complement, line: line)
    }

    /// The kept styles hold only what was set when they were kept: the
    /// old defaults are written into them too, and the parked style reads
    /// them.
    func testAnExistingInstallsKeptStylesKeepTheirOldDefaults() {
        let d = suite()
        d.set(1.3, forKey: "lyricScale")
        d.set(["lyricScale": 1.3], forKey: LyricStyleProfiles.storeKey(.desktop))
        d.set(["lyricScale": 0.8, "fontChoice": "serif"], forKey: LyricStyleProfiles.storeKey(.floating))
        XCTAssertTrue(DefaultsMigration.run(d), "a stored setting marks an existing install")
        let floatingKept = d.dictionary(forKey: LyricStyleProfiles.storeKey(.floating)) ?? [:]
        XCTAssertEqual(floatingKept["fontChoice"] as? String, "serif", "a value set stays")
        XCTAssertEqual(floatingKept["lyricScale"] as? Double, 0.8)
        XCTAssertEqual(floatingKept["lyricComposition"] as? String, "constellation")
        let s = settings(d)
        XCTAssertEqual(s.lyricScale, 1.3)
        let both = styles(d, settings: s)
        let floating = both.style(for: .floating)
        XCTAssertEqual(floating.settings.fontChoice, .serif)
        XCTAssertEqual(floating.settings.lyricScale, 0.8)
        XCTAssertEqual(floating.settings.lyricComposition, .scattered)
        assertOldStyle(both.style(for: .desktop).settings, both.style(for: .desktop).colours,
                       both.style(for: .desktop).highlights, d)
        XCTAssertEqual(floating.colours.mode, .albumDrift)
        XCTAssertEqual(floating.highlights.mode, .complement)
    }

    /// An existing install that never kept a Floating style starts it from
    /// the desktop's, as before, with the old defaults.
    func testAnExistingInstallsFirstFloatingStyleIsTheOldOne() {
        let d = suite()
        d.set(true, forKey: "hasOnboarded")
        DefaultsMigration.run(d)
        let s = settings(d)
        let floating = styles(d, settings: s).style(for: .floating)
        XCTAssertEqual(floating.settings.lyricComposition, .scattered)
        XCTAssertEqual(floating.settings.lyricScale, 1.0)
        XCTAssertEqual(floating.settings.fontChoice, .manrope)
        XCTAssertEqual(floating.colours.mode, .albumDrift)
    }

    func testTheMigrationRunsOnce() {
        let d = suite()
        XCTAssertFalse(DefaultsMigration.run(d))
        d.set(true, forKey: "hasOnboarded")
        XCTAssertFalse(DefaultsMigration.run(d), "a new install that has since onboarded is not migrated")
        XCTAssertNil(d.object(forKey: "backgroundMode"))
        XCTAssertEqual(settings(d).backgroundMode, .visualizer)
    }

    func testEveryLegacyValueDecodes() {
        let d = suite()
        d.set(true, forKey: "hasOnboarded")
        DefaultsMigration.run(d)
        // Every changed key was written, and only those.
        for key in DefaultsMigration.legacy.keys {
            XCTAssertNotNil(d.object(forKey: key), key)
        }
        XCTAssertNil(d.object(forKey: "custom.musicVideoOnline"))
        XCTAssertNil(d.object(forKey: LunalyrExtras.Keys.hideWhileMirroring), "an unchanged default is not written")
    }

    // MARK: - Privacy and consent

    func testWhatSendsDataOffTheMacStaysOff() {
        let d = suite()
        DefaultsMigration.run(d)
        let s = settings(d)
        XCTAssertFalse(s.musicVideoOnline, "YouTube search sends the song's title and artist")
        XCTAssertNotEqual(s.backgroundMode, .musicVideo)
        let extras = LunalyrExtras(defaults: d)
        XCTAssertFalse(extras.showsDiscordPresence)
        // (The menu bar's lyric is on since 26 Dec 2026: it is drawn here and goes nowhere.)
        // On-device: Apple's Translation, installed language pairs only.
        XCTAssertTrue(MachineTranslationOptions(defaults: d).enabled)
        XCTAssertTrue(MachineTranslationCopy.about.contains("Lyrics are never sent anywhere to be translated"))
        // System audio waits for the welcome, and macOS's own prompt.
        XCTAssertFalse(AppDelegate.capturesAudioAtLaunch(hasOnboarded: false))
        XCTAssertTrue(AppDelegate.capturesAudioAtLaunch(hasOnboarded: true))
    }

    func testTheMigrationKeyIsCatalogued() {
        XCTAssertNotNil(SettingsCatalogue.excludedKeys[DefaultsMigration.doneKey])
        XCTAssertNotNil(SettingsCatalogue.excludedKeys[DefaultsMigration.bookKey])
        XCTAssertNotNil(SettingsCatalogue.excludedKeys[DefaultsMigration.lookKey])
    }
}
