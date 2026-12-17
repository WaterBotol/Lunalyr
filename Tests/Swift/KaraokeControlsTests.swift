import AVFoundation
import Combine
import XCTest
@testable import VersoCustom

/// Karaoke Controls, the Microphones menu and Hear mics through this Mac:
/// the pure rules and the monitor behind fake chains. No microphone, no
/// output and no real preferences are ever opened.
@MainActor
final class KaraokeControlsTests: XCTestCase {
    // MARK: The window never sits on the raised display

    private typealias Placement = KaraokeControlsPlacement
    /// A laptop (1470 × 956, menu bar and Dock) with a TV to its right.
    private let laptop = Placement.Screen(frame: NSRect(x: 0, y: 0, width: 1470, height: 956),
                                          visible: NSRect(x: 0, y: 66, width: 1470, height: 853))
    private let tv = Placement.Screen(frame: NSRect(x: 1470, y: 0, width: 1920, height: 1080),
                                      visible: NSRect(x: 1470, y: 0, width: 1920, height: 1080))

    func testAWindowOffTheRaisedDisplayStays() {
        let window = NSRect(x: 100, y: 120, width: 960, height: 720)
        XCTAssertEqual(Placement.place(window, raised: nil, screens: [laptop, tv]), .stay, "nothing raised")
        XCTAssertEqual(Placement.place(window, raised: tv.frame, screens: [laptop, tv]), .stay)
        // Touching the TV's edge is not on it.
        let touching = NSRect(x: 1470 - 960, y: 100, width: 960, height: 720)
        XCTAssertEqual(Placement.place(touching, raised: tv.frame, screens: [laptop, tv]), .stay)
    }

    func testAWindowOnTheRaisedDisplayMovesToTheMiddleOfAnother() {
        let onTV = NSRect(x: 1700, y: 200, width: 960, height: 720)
        // Centred on the laptop's visible frame: x 255, y 66 + (853 − 720)/2.
        XCTAssertEqual(Placement.place(onTV, raised: tv.frame, screens: [laptop, tv]),
                       .move(NSRect(x: 255, y: 133, width: 960, height: 720)))
        // A sliver over the edge counts as on it.
        let sliver = NSRect(x: 1470 - 950, y: 100, width: 960, height: 720)
        XCTAssertEqual(Placement.place(sliver, raised: tv.frame, screens: [laptop, tv]),
                       .move(NSRect(x: 255, y: 133, width: 960, height: 720)))
        // The order of the screens doesn't matter: the TV is never the target.
        XCTAssertEqual(Placement.place(onTV, raised: tv.frame, screens: [tv, laptop]),
                       .move(NSRect(x: 255, y: 133, width: 960, height: 720)))
    }

    func testTheLaptopRaisedSendsItToTheTV() {
        let onLaptop = NSRect(x: 100, y: 100, width: 960, height: 720)
        XCTAssertEqual(Placement.place(onLaptop, raised: laptop.frame, screens: [laptop, tv]),
                       .move(NSRect(x: 1470 + 480, y: 180, width: 960, height: 720)))
    }

    func testAWindowTooBigForTheOtherDisplayShrinksToFit() {
        let small = Placement.Screen(frame: NSRect(x: -800, y: 0, width: 800, height: 600),
                                     visible: NSRect(x: -800, y: 0, width: 800, height: 575))
        let big = NSRect(x: 1600, y: 100, width: 960, height: 720)
        // 800 − 40 by 575 − 40, centred.
        XCTAssertEqual(Placement.place(big, raised: tv.frame, screens: [tv, small]),
                       .move(NSRect(x: -780, y: 20, width: 760, height: 535)))
    }

    func testWithNoOtherDisplayItIsPutAway() {
        let window = NSRect(x: 100, y: 100, width: 960, height: 720)
        XCTAssertEqual(Placement.place(window, raised: laptop.frame, screens: [laptop]), .hide)
        // A mirrored TV is the same display: still nowhere else to go.
        let mirror = Placement.Screen(frame: laptop.frame, visible: laptop.visible)
        XCTAssertEqual(Placement.place(window, raised: laptop.frame, screens: [laptop, mirror]), .hide)
        // Full screen over: it comes back where it was.
        XCTAssertEqual(Placement.place(window, raised: nil, screens: [laptop]), .stay)
    }

    // MARK: Sliders to audio units

    func testTheSlidersMapToTheAudioUnits() {
        let off = KaraokeEffectParameters(.off)
        XCTAssertEqual(off.gain, 0)
        XCTAssertTrue(off.delayBypass)
        XCTAssertTrue(off.reverbBypass)
        XCTAssertEqual(off.delayTime, 0.28)
        XCTAssertEqual(off.reverbRoom, .mediumRoom)

        let hall = KaraokeEffectParameters(KaraokeMicEffects(volume: 0.7, echo: 0.2, reverb: 0.35, preset: .hall))
        XCTAssertEqual(hall.gain, 0.49, accuracy: 1e-6, "gain = volume²")
        XCTAssertEqual(hall.delayTime, 0.28)
        XCTAssertEqual(hall.delayFeedback, 8, accuracy: 1e-5, "40 % × echo")
        XCTAssertEqual(hall.delayMix, 10, accuracy: 1e-5, "50 % × echo")
        XCTAssertEqual(hall.delayLowPass, 6_000)
        XCTAssertFalse(hall.delayBypass)
        XCTAssertEqual(hall.reverbRoom, .largeHall)
        XCTAssertEqual(hall.reverbMix, 17.5, accuracy: 1e-5, "50 % × reverb")
        XCTAssertFalse(hall.reverbBypass)

        let full = KaraokeEffectParameters(KaraokeMicEffects(volume: 1, echo: 1, reverb: 1, preset: .stadium))
        XCTAssertEqual(full.gain, 1, "never louder than the mic")
        XCTAssertEqual(full.delayFeedback, 40)
        XCTAssertEqual(full.delayMix, 50, "the dry voice stays at least as loud as its echo")
        XCTAssertEqual(full.reverbMix, 50)
        XCTAssertEqual(full.reverbRoom, .cathedral)
        XCTAssertEqual(KaraokeEffectParameters(KaraokeMicEffects(reverb: 0.5, preset: .room)).reverbRoom, .mediumRoom)
    }

    func testValuesAreClampedAndPresetsSetEchoAndReverb() {
        let wild = KaraokeMicEffects(volume: 3, echo: -1, reverb: .nan)
        XCTAssertEqual(wild, KaraokeMicEffects(volume: 1, echo: 0, reverb: 0))
        let mine = KaraokeMicEffects(volume: 0.6, echo: 0.9, reverb: 0.1)
        XCTAssertEqual(mine.choosing(.hall), KaraokeMicEffects(volume: 0.6, echo: 0.2, reverb: 0.35, preset: .hall),
                       "a preset sets Echo and Reverb and keeps Volume")
        XCTAssertEqual(mine.choosing(.room), KaraokeMicEffects(volume: 0.6, echo: 0.1, reverb: 0.25, preset: .room))
        XCTAssertEqual(mine.choosing(.stadium), KaraokeMicEffects(volume: 0.6, echo: 0.3, reverb: 0.5, preset: .stadium))
        XCTAssertEqual(mine.choosing(.none), KaraokeMicEffects(volume: 0.6, preset: .none))
        XCTAssertEqual(KaraokeEffectPreset.allCases.map(\.title), ["None", "Hall", "Room", "Stadium"])
    }

    func testTheLevelMeter() {
        XCTAssertEqual(KaraokeLevelMeter.lit(rms: 0), 0)
        XCTAssertEqual(KaraokeLevelMeter.lit(rms: 1), 16)
        XCTAssertEqual(KaraokeLevelMeter.lit(rms: 0.1), 11, "−20 dBFS: 40/60 of 16")
        XCTAssertEqual(KaraokeLevelMeter.lit(rms: 0.0001), 0, "below −60 dB")
        XCTAssertEqual(KaraokeLevelMeter.decibels(rms: .infinity), -60)
        let colours = (0..<16).map(KaraokeLevelMeter.colour(index:))
        XCTAssertEqual(colours.filter { $0 == .green }.count, 12)
        XCTAssertEqual(colours.filter { $0 == .amber }.count, 3, "from −12 dB")
        XCTAssertEqual(colours.last, .red, "from −3 dB")
    }

    // MARK: When the mics are heard

    func testTheMicsAreHeardOnlyWithHearMicsKaraokeAndAVolume() {
        let lead = KaraokeMicPick(uid: "usb"), alto = KaraokeMicPick(uid: "iface", channel: 1)
        let loud = ["usb": KaraokeMicEffects(volume: 0.5), "iface#1": KaraokeMicEffects(volume: 0.3)]
        XCTAssertEqual(KaraokeMonitorRule.heard(hearMics: true, karaoke: true, picks: [lead, alto], effects: loud), [lead, alto])
        XCTAssertEqual(KaraokeMonitorRule.heard(hearMics: false, karaoke: true, picks: [lead, alto], effects: loud), [])
        XCTAssertEqual(KaraokeMonitorRule.heard(hearMics: true, karaoke: false, picks: [lead, alto], effects: loud), [])
        XCTAssertEqual(KaraokeMonitorRule.heard(hearMics: true, karaoke: true, picks: [], effects: loud), [])
        XCTAssertEqual(KaraokeMonitorRule.heard(hearMics: true, karaoke: true, picks: [lead, alto],
                                                effects: ["usb": KaraokeMicEffects(volume: 0.5)]), [lead, alto],
                       "a mic with no settings is heard at 70 %")
        XCTAssertEqual(KaraokeMonitorRule.heard(hearMics: true, karaoke: true, picks: [lead, alto],
                                                effects: ["usb": KaraokeMicEffects(volume: 0.5), "iface#1": .off]), [lead],
                       "a mic turned down to Off isn't opened")
    }

    func testTheMonitorOpensRetunesAndClosesChains() {
        let rig = MonitorRig()
        let lead = KaraokeMicPick(uid: "usb", name: "Lead"), alto = KaraokeMicPick(uid: "iface", channel: 1)
        rig.picks = [lead, alto]
        rig.effects = ["usb": KaraokeMicEffects(volume: 0.5), "iface#1": KaraokeMicEffects(volume: 0.3, echo: 0.5)]
        rig.monitor.refresh()
        XCTAssertEqual(rig.monitor.status, .off, "Hear mics is off by default")
        XCTAssertTrue(rig.chains.isEmpty, "nothing made while off")

        rig.hear = true
        rig.monitor.refresh()
        XCTAssertEqual(rig.monitor.status, .hearing(2))
        XCTAssertEqual(rig.monitor.heardIDs, ["iface#1", "usb"])
        XCTAssertEqual(rig.authorizations, 1, "macOS is asked once")
        let altoChain = try? XCTUnwrap(rig.chains["iface#1"])
        XCTAssertEqual(altoChain?.started.last?.pick.channel, 1)
        XCTAssertEqual(altoChain?.started.last?.parameters, KaraokeEffectParameters(KaraokeMicEffects(volume: 0.3, echo: 0.5)))

        // A slider moved: retuned, not reopened.
        rig.effects["iface#1"] = KaraokeMicEffects(volume: 0.3, echo: 0.5, reverb: 0.4)
        rig.monitor.refresh()
        XCTAssertEqual(altoChain?.started.count, 1)
        XCTAssertEqual(altoChain?.applied.last?.reverbMix ?? 0, 20, accuracy: 1e-5)

        // Its volume to Off: closed. Karaoke off: everything closed.
        rig.effects["usb"] = KaraokeMicEffects()
        rig.monitor.refresh()
        XCTAssertEqual(rig.monitor.heardIDs, ["iface#1"])
        XCTAssertEqual(rig.chains["usb"]?.stops ?? 0, 1)
        rig.karaoke = false
        rig.monitor.refresh()
        XCTAssertEqual(rig.monitor.status, .off)
        XCTAssertEqual(rig.monitor.heardIDs, [])
    }

    func testTheMonitorReportsDeniedAccessAndFailures() {
        let rig = MonitorRig()
        rig.hear = true
        rig.picks = [KaraokeMicPick(uid: "gone", name: "Bass")]
        rig.effects = ["gone": KaraokeMicEffects(volume: 1)]
        rig.granted = false
        rig.monitor.refresh()
        XCTAssertEqual(rig.monitor.status, .denied)
        XCTAssertNotNil(rig.monitor.status.caption)

        // Turned off and on again: asked again; now the device is missing.
        rig.hear = false
        rig.monitor.refresh()
        rig.hear = true
        rig.granted = true
        rig.failing = ["gone"]
        rig.monitor.refresh()
        XCTAssertEqual(rig.authorizations, 2)
        XCTAssertEqual(rig.monitor.status, .failed("Bass: The microphone isn't connected."))
        XCTAssertEqual(rig.monitor.failures["gone"], "Bass: The microphone isn't connected.")
    }

    func testAChainThatStopsByItselfIsReopenedAFewTimes() throws {
        let rig = MonitorRig()
        rig.hear = true
        rig.picks = [KaraokeMicPick(uid: "usb")]
        rig.effects = ["usb": KaraokeMicEffects(volume: 1)]
        rig.monitor.refresh()
        let chain = try XCTUnwrap(rig.chains["usb"])
        for _ in 0..<KaraokeMonitor.maximumRestarts { chain.endByItself() }
        XCTAssertEqual(chain.started.count, 1 + KaraokeMonitor.maximumRestarts)
        XCTAssertEqual(rig.monitor.status, .hearing(1))
        chain.endByItself()
        XCTAssertEqual(chain.started.count, 1 + KaraokeMonitor.maximumRestarts, "given up")
        XCTAssertEqual(rig.monitor.status, .failed("Mic 1: the microphone stopped. Check it is connected, then turn Hear mics off and on."))
    }

    func testALongRunStartsTheRestartCountAgain() throws {
        let rig = MonitorRig()
        rig.hear = true
        rig.picks = [KaraokeMicPick(uid: "usb")]
        rig.effects = ["usb": KaraokeMicEffects(volume: 1)]
        rig.monitor.refresh()
        let chain = try XCTUnwrap(rig.chains["usb"])
        // Headphones swapped every few minutes all evening: never given up.
        for _ in 0..<(KaraokeMonitor.maximumRestarts * 3) {
            rig.time += KaraokeMonitor.stableRun
            chain.endByItself()
        }
        XCTAssertEqual(rig.monitor.status, .hearing(1))
        XCTAssertEqual(chain.started.count, 1 + KaraokeMonitor.maximumRestarts * 3)
    }

    func testLevelsComeFromTheChainAndFallAway() {
        let levels = KaraokeMicLevels()
        levels.report(0.2, for: "usb", now: 10)
        levels.report(0.05, for: "usb", now: 10.01)
        XCTAssertEqual(levels.level("usb"), 0.2, "the louder of two reports at once")
        levels.report(0.05, for: "usb", now: 10.1)
        XCTAssertEqual(levels.level("usb"), 0.05)
        levels.expire(now: 10.2)
        XCTAssertEqual(levels.level("usb"), 0.05)
        levels.expire(now: 10.5)
        XCTAssertEqual(levels.level("usb"), 0, "silent once nothing reports")
        levels.report(4, for: "x", now: 11)
        XCTAssertEqual(levels.level("x"), 1)
        levels.expire(now: 20)
    }

    func testTheTestHostsMonitorCanNeverPlay() throws {
        let chain = KaraokeSilentChain()
        var answer: Bool?
        chain.authorize { answer = $0 }
        XCTAssertEqual(answer, false)
        XCTAssertThrowsError(try chain.start(pick: KaraokeMicPick(uid: "x"), parameters: .init(.off), level: { _ in }, stopped: {}))
        XCTAssertFalse(chain.isRunning)
    }

    // MARK: The route (no device is opened)

    func testAHeardMicIsJoinedToTheMacsOutputMicFirst() throws {
        let description = try XCTUnwrap(KaraokeMonitorRoute.description(micUID: "usb-mic", outputUID: "speakers", uid: "route"))
        XCTAssertEqual(description[kAudioAggregateDeviceIsPrivateKey] as? Bool, true, "no other app sees it")
        XCTAssertEqual(description[kAudioAggregateDeviceMainSubDeviceKey] as? String, "speakers", "the output is the clock")
        let subs = try XCTUnwrap(description[kAudioAggregateDeviceSubDeviceListKey] as? [[String: Any]])
        XCTAssertEqual(subs.compactMap { $0[kAudioSubDeviceUIDKey] as? String }, ["usb-mic", "speakers"],
                       "the engine reads its input from the first device, so the mic comes first")
        XCTAssertEqual(subs[0][kAudioSubDeviceDriftCompensationKey] as? Bool, true, "the mic follows the output's clock")
        XCTAssertNil(KaraokeMonitorRoute.description(micUID: "headset", outputUID: "headset", uid: "route"),
                     "a mic that is the output is used as it is")
    }

    func testTheMixNeverPlaysIntoTheMicsOwnOutputs() {
        XCTAssertEqual(KaraokeMonitorRoute.outputMap(micOutputs: 0, outputs: 2), [0, 1], "a mic without outputs")
        XCTAssertEqual(KaraokeMonitorRoute.outputMap(micOutputs: 2, outputs: 2), [-1, -1, 0, 1], "a mic with a headphone jack")
        XCTAssertEqual(KaraokeMonitorRoute.outputMap(micOutputs: 1, outputs: 1), [-1, 0], "a mono output")
        XCTAssertEqual(KaraokeMonitorRoute.outputMap(micOutputs: 0, outputs: 8), [0, 1, -1, -1, -1, -1, -1, -1],
                       "a TV's surround output gets the stereo mix on its front pair")
    }

    // MARK: Saved settings

    func testHearMicsAndEffectsDefaultToOffAndAreSaved() throws {
        try withDefaults { defaults in
            let options = KaraokeOptions(defaults: defaults)
            XCTAssertFalse(options.hearMics, "off by default")
            XCTAssertEqual(options.micEffects, [:])
            let lead = KaraokeMicPick(uid: "usb", device: "USB Mic")
            options.addMicrophone(lead)
            XCTAssertEqual(options.effects(for: lead), .fresh, "a new mic is heard at 70 %")
            XCTAssertEqual(KaraokeMicEffects.fresh.volume, 0.7)
            options.hearMics = true
            options.setEffects(KaraokeMicEffects(volume: 0.7, echo: 0.2, reverb: 0.35, preset: .hall), for: lead)
            let reread = KaraokeOptions(defaults: defaults)
            XCTAssertTrue(reread.hearMics)
            XCTAssertEqual(reread.effects(for: lead), KaraokeMicEffects(volume: 0.7, echo: 0.2, reverb: 0.35, preset: .hall))
            XCTAssertEqual(reread.microphones, [lead])
            // Turned down to Off: kept, so it stays off.
            reread.setEffects(.off, for: lead)
            XCTAssertEqual(KaraokeOptions(defaults: defaults).effects(for: lead), .off)
            // Back to a fresh mic's settings: nothing kept for it.
            reread.setEffects(.fresh, for: lead)
            XCTAssertNil(defaults.object(forKey: KaraokeOptions.Keys.micEffects))
        }
    }

    func testRemovingAPickDropsItsEffectsAndRenamesAreTrimmed() throws {
        try withDefaults { defaults in
            let options = KaraokeOptions(defaults: defaults)
            let lead = KaraokeMicPick(uid: "usb"), alto = KaraokeMicPick(uid: "iface", channel: 1)
            options.addMicrophone(lead)
            options.addMicrophone(alto)
            options.addMicrophone(KaraokeMicPick(uid: "usb", name: "again"))
            XCTAssertEqual(options.microphones.map(\.id), ["usb", "iface#1"], "picked once")
            options.setEffects(KaraokeMicEffects(volume: 0.5), for: alto)
            options.renameMicrophone(id: "iface#1", to: "  Alto ")
            XCTAssertEqual(options.microphones[1].name, "Alto")
            options.renameMicrophone(id: "iface#1", to: "   ")
            XCTAssertNil(options.microphones[1].name, "blank: back to Mic 2")
            options.removeMicrophone(id: "iface#1")
            XCTAssertEqual(options.microphones, [lead])
            XCTAssertEqual(options.micEffects, [:])
        }
    }

    func testSavedEffectsSurviveDamageAndMissingFields() throws {
        try withDefaults { defaults in
            defaults.set(Data(#"{"usb":{"volume":0.4,"preset":"disco"},"x":{"echo":"loud","reverb":0.3}}"#.utf8),
                         forKey: KaraokeOptions.Keys.micEffects)
            let effects = KaraokeOptions.loadEffects(defaults)
            XCTAssertEqual(effects["usb"], KaraokeMicEffects(volume: 0.4), "an unknown preset reads as None")
            XCTAssertEqual(effects["x"], KaraokeMicEffects(reverb: 0.3), "an unreadable field reads as Off")
            defaults.set(Data("not json".utf8), forKey: KaraokeOptions.Keys.micEffects)
            XCTAssertEqual(KaraokeOptions.loadEffects(defaults), [:])
            // An install from before: the old single microphone migrates,
            // and hearing stays off.
            defaults.removeObject(forKey: KaraokeOptions.Keys.micEffects)
            defaults.set("old-usb", forKey: KaraokeOptions.Keys.legacyMicrophone)
            let options = KaraokeOptions(defaults: defaults)
            XCTAssertEqual(options.microphones, [KaraokeMicPick(uid: "old-usb")])
            XCTAssertFalse(options.hearMics)
            XCTAssertEqual(options.effects(for: options.microphones[0]), .fresh)
        }
    }

    func testEffectsAreSavedAsSortedJSON() throws {
        try withDefaults { defaults in
            KaraokeOptions.saveEffects(["b": KaraokeMicEffects(volume: 1), "a": KaraokeMicEffects(echo: 0.5, preset: .room)],
                                       to: defaults)
            let data = try XCTUnwrap(defaults.data(forKey: KaraokeOptions.Keys.micEffects))
            XCTAssertEqual(String(data: data, encoding: .utf8),
                           #"{"a":{"echo":0.5,"preset":"room","reverb":0,"volume":0},"b":{"echo":0,"preset":"none","reverb":0,"volume":1}}"#)
        }
    }

    // MARK: The Microphones menu

    private let shure = KaraokeInputDevice(uid: "shure", name: "Shure MV7", channels: 1, transport: .usb)
    private let builtIn = KaraokeInputDevice(uid: "built-in", name: "MacBook Air Microphone", channels: 3, transport: .builtIn)
    private let airPods = KaraokeInputDevice(uid: "airpods", name: "AirPods Pro", channels: 1, transport: .bluetooth)
    private let scarlett = KaraokeInputDevice(uid: "scarlett", name: "Scarlett 4i4", channels: 4, transport: .usb)

    private func shape(_ entries: [KaraokeMicMenu.Entry]) -> [String] {
        entries.map { entry in
            switch entry.kind {
            case .header: return "# \(entry.title)"
            case .separator: return "---"
            case .item:
                var line = (entry.checked ? "✓ " : "  ") + entry.title
                if let badge = entry.badge { line += " [\(badge)]" }
                if !entry.enabled { line += " (off)" }
                if entry.greyed { line += " (grey)" }
                return line
            }
        }
    }

    func testTheMenuAsDesigned() {
        let picks = [KaraokeMicPick(uid: "shure", device: "Shure MV7"),
                     KaraokeMicPick(uid: "scarlett", channel: 1, name: "Alto", device: "Scarlett 4i4")]
        let entries = KaraokeMicMenu.entries(devices: [shure, builtIn, airPods, scarlett], picks: picks, mode: .toggle)
        XCTAssertEqual(shape(entries), [
            "# Microphones",
            "✓ Shure MV7 [Mic 1]",
            "  MacBook Air Microphone",
            "  AirPods Pro",
            "---",
            "# Scarlett 4i4 (4 inputs)",
            "  Scarlett 4i4 · Input 1",
            "✓ Scarlett 4i4 · Input 2 [Mic 2]",
            "  Scarlett 4i4 · Input 3",
            "  Scarlett 4i4 · Input 4",
        ])
        // Choosing an unpicked input adds it with its device's name.
        let input3 = entries.first { $0.title == "Scarlett 4i4 · Input 3" }
        XCTAssertEqual(input3?.pick, KaraokeMicPick(uid: "scarlett", channel: 2, device: "Scarlett 4i4"))
        // A picked one carries the pick as saved (its name), to remove it.
        XCTAssertEqual(entries.first { $0.badge == "Mic 2" }?.pick?.name, "Alto")
    }

    func testAddMicrophoneDisablesPicksAndUnpluggedPicksAreGreyed() {
        let picks = [KaraokeMicPick(uid: "old-mic", device: "Yeti"),
                     KaraokeMicPick(uid: "scarlett", device: "Scarlett 4i4"),
                     KaraokeMicPick(uid: "gone-iface", channel: 3, device: "Volt 4")]
        let entries = KaraokeMicMenu.entries(devices: [airPods, scarlett], picks: picks, mode: .add)
        XCTAssertEqual(shape(entries), [
            "# Microphones",
            "  AirPods Pro",
            "---",
            "# Scarlett 4i4 (4 inputs)",
            "✓ Scarlett 4i4 · All Inputs [Mic 2] (off)",
            "  Scarlett 4i4 · Input 1",
            "  Scarlett 4i4 · Input 2",
            "  Scarlett 4i4 · Input 3",
            "  Scarlett 4i4 · Input 4",
            "---",
            "✓ Yeti (not connected) [Mic 1] (off) (grey)",
            "✓ Volt 4 · Input 4 (not connected) [Mic 3] (off) (grey)",
        ])
        let toggled = KaraokeMicMenu.entries(devices: [airPods, scarlett], picks: picks, mode: .toggle)
        XCTAssertTrue(toggled.filter(\.greyed).allSatisfy(\.enabled), "the panel can unpick an unplugged mic")
        XCTAssertEqual(KaraokeMicMenu.connected(picks, devices: [airPods, scarlett]), ["scarlett"])
    }

    func testNoDevicesAndPlainDeviceInputsPickedBefore() {
        XCTAssertEqual(shape(KaraokeMicMenu.entries(devices: [], picks: [], mode: .toggle)),
                       ["# Microphones", "  No Microphones Found (off)"])
        // A stereo mic on Bluetooth or built in is picked whole; an input of
        // it picked from the old list stays listed under it.
        let entries = KaraokeMicMenu.entries(devices: [builtIn], picks: [KaraokeMicPick(uid: "built-in", channel: 1)],
                                             mode: .toggle)
        XCTAssertEqual(shape(entries), ["# Microphones", "  MacBook Air Microphone",
                                        "✓ MacBook Air Microphone · Input 2 [Mic 1]"])
        XCTAssertFalse(builtIn.isInterface)
        XCTAssertTrue(scarlett.isInterface)
        XCTAssertFalse(KaraokeInputDevice(uid: "a", name: "Aggregate", channels: 4).isInterface)
        XCTAssertEqual(KaraokeInputDevice.Transport(kAudioDeviceTransportTypeThunderbolt), .thunderbolt)
    }

    func testChoosingAddsOrRemoves() throws {
        try withDefaults { defaults in
            let options = KaraokeOptions(defaults: defaults)
            let entries = KaraokeMicMenu.entries(devices: [shure, scarlett], picks: [], mode: .toggle)
            KaraokeMicMenu.choose(try XCTUnwrap(entries.first { $0.title == "Scarlett 4i4 · Input 2" }), options: options)
            KaraokeMicMenu.choose(try XCTUnwrap(entries.first { $0.title == "Shure MV7" }), options: options)
            XCTAssertEqual(options.microphones.map(\.id), ["scarlett#1", "shure"], "numbered in the order picked")
            XCTAssertEqual(options.microphones[0].sourceLine(index: 0), "Mic 1 · Scarlett 4i4 · Input 2")
            let again = KaraokeMicMenu.entries(devices: [shure, scarlett], picks: options.microphones, mode: .toggle)
            KaraokeMicMenu.choose(try XCTUnwrap(again.first { $0.badge == "Mic 1" }), options: options)
            XCTAssertEqual(options.microphones.map(\.id), ["shure"])
        }
    }

    func testThePanelsMicrophonesValue() {
        // A pick saved before device names (the old single mic) reads its
        // device's name while connected.
        let old = KaraokeMicPick(uid: "shure")
        XCTAssertEqual(KaraokeControlsCopy.source(old, index: 0, device: "Shure MV7", connected: true), "Mic 1 · Shure MV7")
        XCTAssertEqual(KaraokeControlsCopy.source(old, index: 0, device: nil, connected: false),
                       "Mic 1 · Unknown Microphone (not connected)")
        XCTAssertEqual(KaraokeControlsCopy.source(KaraokeControlsTests.altoPick, index: 1, device: nil, connected: false),
                       "Mic 2 · Scarlett 4i4 · Input 2 (not connected)")
        XCTAssertEqual(MenuBarKaraokeSection.microphonesValue([]), "None")
        XCTAssertEqual(MenuBarKaraokeSection.microphonesValue([KaraokeMicPick(uid: "a", device: "Shure MV7")]), "Shure MV7")
        XCTAssertEqual(MenuBarKaraokeSection.microphonesValue([KaraokeMicPick(uid: "a", name: "Lead")]), "Lead")
        XCTAssertEqual(MenuBarKaraokeSection.microphonesValue([KaraokeMicPick(uid: "a")]), "Mic 1")
        XCTAssertEqual(MenuBarKaraokeSection.microphonesValue([KaraokeMicPick(uid: "a"), KaraokeMicPick(uid: "b")]), "2 Mics")
        XCTAssertTrue(MenuBarKaraokeSection.privacyLine.contains("Scoring or Hear mics"))
    }

    // MARK: The ranking list

    func testRankingRowsMarkTonightAndDateTheRest() {
        let now = Date(timeIntervalSince1970: 1_795_900_000) // Sat 28 Nov 2026, 9 pm in London
        let tonight = now.addingTimeInterval(-3 * 3600)
        func entry(_ score: Int, _ title: String, _ singers: [String], daysAgo: Double, hoursAgo: Double = 0) -> KaraokeRankingEntry {
            KaraokeRankingEntry(score: score, title: title, artist: "Lunar Tides", singers: singers,
                                date: now.addingTimeInterval(-daysAgo * 86_400 - hoursAgo * 3600))
        }
        let older = entry(98, "Neon Harbour", ["Alto"], daysAgo: 7)
        let duet = entry(96, "City Lights", ["Lead", "Alto"], daysAgo: 0, hoursAgo: 1)
        let gone = entry(100, "Too Old", ["Bass"], daysAgo: 31)
        let earlier = entry(94, "Paper Moon Radio", ["Lead", "Alto"], daysAgo: 0, hoursAgo: 2)
        let rows = KaraokeRankingRow.rows([earlier, older, gone, duet] + (0..<4).map { entry(50 + $0, "Filler \($0)", ["Bass"], daysAgo: 20) },
                                          now: now, tonightSince: tonight, newest: duet.id,
                                          locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "Europe/London")!)
        XCTAssertEqual(rows.count, 5, "the top five")
        XCTAssertEqual(rows.map(\.rank), [1, 2, 3, 4, 5])
        XCTAssertEqual(rows.map(\.score), [98, 96, 94, 53, 52], "past 30 days left out")
        XCTAssertEqual(rows[0].detail, "Alto · Sat 21 Nov")
        XCTAssertFalse(rows[0].tonight)
        XCTAssertEqual(rows[1].detail, "Lead & Alto")
        XCTAssertTrue(rows[1].tonight)
        XCTAssertTrue(rows[1].isNew)
        XCTAssertTrue(rows[2].tonight)
        XCTAssertFalse(rows[2].isNew)
        XCTAssertEqual(rows[3].detail, "Bass · Sun 8 Nov")
        // Before Karaoke is turned on, nothing is tonight.
        XCTAssertTrue(KaraokeRankingRow.rows([duet], now: now, tonightSince: nil, newest: nil).allSatisfy { !$0.tonight })
        XCTAssertEqual(KaraokeRankingRow.rows([], now: now, tonightSince: tonight, newest: nil), [])
    }

    func testTonightStartsWhenKaraokeTurnsOn() {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let ranking = KaraokeRanking(defaults: nil, now: { now })
        XCTAssertNil(ranking.tonightSince)
        let before = ranking.add(score: 80, title: "Before", artist: "", singers: ["Lead"])
        now += 60
        ranking.startTonight()
        now += 60
        let after = ranking.add(score: 70, title: "After", artist: "", singers: ["Lead"])
        XCTAssertFalse(KaraokeRanking.isTonight(before, since: ranking.tonightSince))
        XCTAssertTrue(KaraokeRanking.isTonight(after, since: ranking.tonightSince))
    }

    // MARK: The window's words and choices

    func testScoringCaption() {
        typealias Copy = KaraokeControlsCopy
        XCTAssertEqual(Copy.scoring(on: true, karaoke: true, picks: 2, status: .listening),
                       "Listening to 2 microphones. Nothing is recorded or leaves this Mac.")
        XCTAssertEqual(Copy.scoring(on: true, karaoke: true, picks: 0, status: .noMicrophone),
                       "On, but not listening: no microphone is picked.")
        XCTAssertEqual(Copy.scoring(on: true, karaoke: true, picks: 1, status: .waiting),
                       "Listens to 1 microphone while a song with timed lyrics plays. Nothing is recorded or leaves this Mac.")
        XCTAssertEqual(Copy.scoring(on: true, karaoke: true, picks: 1, status: .denied), KaraokeScoringModel.Status.denied.caption)
        XCTAssertTrue(Copy.scoring(on: false, karaoke: true, picks: 1, status: .off).hasPrefix("Off."))
        XCTAssertEqual(Copy.percent(0), "Off")
        XCTAssertEqual(Copy.percent(0.7), SettingsFormat.percent(0.7))
    }

    func testFullScreenAndBackgroundChoices() throws {
        let tvDisplay = KaraokeScreen.Display(uuid: "tv", id: 2, name: "LG TV", builtIn: false)
        XCTAssertEqual(KaraokeControlsCopy.fullScreen(chosen: "tv", displays: [tvDisplay]), "LG TV")
        XCTAssertEqual(KaraokeControlsCopy.fullScreen(chosen: "tv", displays: []), "Off", "not connected")
        XCTAssertEqual(KaraokeControlsCopy.fullScreen(chosen: nil, displays: [tvDisplay]), "Off")
        try withDefaults { defaults in
            let options = KaraokeOptions(defaults: defaults)
            XCTAssertEqual(KaraokeBackgroundChoice.current(options), .musicVideo)
            KaraokeBackgroundChoice.dramas.apply(to: options)
            XCTAssertEqual(options.background, .dramas)
            XCTAssertEqual(KaraokeBackgroundChoice.current(options).title(options), "Dramas")
            KaraokeBackgroundChoice.wallpaper.apply(to: options)
            XCTAssertEqual(KaraokeBackgroundChoice.current(options), .wallpaper)
            XCTAssertEqual(KaraokeBackgroundChoice.all.map { $0.title(options) },
                           ["Music Video", "Dramas", "My Videos", "My Wallpaper"], "no drawn scenes")
        }
    }

    // MARK: Helpers

    static let altoPick = KaraokeMicPick(uid: "scarlett", channel: 1, device: "Scarlett 4i4")

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "karaoke-controls-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }
}

/// A monitor over fake chains and plain values.
@MainActor
private final class MonitorRig {
    var hear = false
    var karaoke = true
    var picks: [KaraokeMicPick] = []
    var effects: [String: KaraokeMicEffects] = [:]
    var granted = true
    var failing: Set<String> = []
    var authorizations = 0
    var time: TimeInterval = 1_000
    var chains: [String: FakeChain] = [:]
    lazy var monitor = KaraokeMonitor(hearMics: { [unowned self] in self.hear }, karaoke: { [unowned self] in self.karaoke },
                                      picks: { [unowned self] in self.picks }, effects: { [unowned self] in self.effects },
                                      makeChain: { [unowned self] pick in
                                          let chain = FakeChain(rig: self)
                                          self.chains[pick.id] = chain
                                          return chain
                                      }, clock: { [unowned self] in self.time })

    final class FakeChain: KaraokeMonitorChain {
        unowned let rig: MonitorRig
        var running = false
        var started: [(pick: KaraokeMicPick, parameters: KaraokeEffectParameters)] = []
        var applied: [KaraokeEffectParameters] = []
        var stops = 0
        private var stopped: (() -> Void)?

        init(rig: MonitorRig) { self.rig = rig }

        var isRunning: Bool { running }

        func authorize(_ done: @escaping (Bool) -> Void) {
            MainActor.assumeIsolated { rig.authorizations += 1 }
            done(MainActor.assumeIsolated { rig.granted })
        }

        func start(pick: KaraokeMicPick, parameters: KaraokeEffectParameters,
                   level: @escaping (Double) -> Void, stopped: @escaping () -> Void) throws {
            if MainActor.assumeIsolated({ rig.failing.contains(pick.id) }) {
                throw KaraokeMicrophoneError(message: "The microphone isn't connected.")
            }
            started.append((pick, parameters))
            running = true
            self.stopped = stopped
        }

        func apply(_ parameters: KaraokeEffectParameters) { applied.append(parameters) }

        func stop() {
            stops += 1
            running = false
        }

        /// The device went away.
        func endByItself() {
            running = false
            stopped?()
        }
    }
}
