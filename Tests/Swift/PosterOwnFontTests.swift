import CoreText
import SwiftUI
import XCTest
@testable import VersoCustom

/// The user's own typeface in the layouts of moving type (the owner, 26 Dec
/// 2026: "allow custom installed fonts to work on the layouts").
@MainActor
final class PosterOwnFontTests: XCTestCase {
    private func room(_ own: PosterOwn?) -> PosterRoom { PosterRoom(stage: CGSize(width: 1280, height: 648), reach: CGSize(width: 160, height: 126), unit: 88.3, own: own) }

    /// Every layout of moving type is drawn in it: not as it is without, and with nothing left out.
    func testEveryLayoutIsSetInIt() throws {
        let words = ["Paper", "boats", "don’t", "sink"].enumerated().map { LyricsFetcher.Word(text: $1, start: 1 + Double($0) * 0.5, end: 1.45 + Double($0) * 0.5) }
        let settings = VersoCustom.Settings.shared, saved = (settings.fontChoice, settings.installedFontFamily)
        defer { settings.applyInstalledFont(family: ""); settings.installedFontFamily = saved.1; settings.fontChoice = saved.0 }
        func picture(_ layout: LyricComposition) throws -> [UInt8] {
            let view = LyricLineView(words: words, time: 2.3, stageSize: CGSize(width: 640, height: 324), baseSize: 44, composition: layout, seed: 1)
                .environment(\.lyricGround, .none).environment(\.lyricInk, LyricInk()).frame(width: 720, height: 400).background(.black)
            let renderer = ImageRenderer(content: view); renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 720 * 400)
            CGContext(data: &bytes, width: 720, height: 400, bitsPerComponent: 8, bytesPerRow: 720, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 720, height: 400))
            return bytes
        }
        for layout in LyricComposition.allCases where layout.isPoster {
            settings.fontChoice = .appleMusic; let plain = try picture(layout)
            XCTAssertNil(settings.posterOwn, "any other choice leaves a layout its own")
            settings.applyInstalledFont(family: "Didot"); XCTAssertEqual(settings.posterOwn?.name, "Didot-Bold")
            let own = try picture(layout)
            XCTAssertGreaterThan(own.filter { $0 > 60 }.count, 400, "\(layout.title) draws its words")
            XCTAssertGreaterThan(zip(plain, own).filter { abs(Int($0) - Int($1)) > 60 }.count, 400, "\(layout.title) in the user's typeface")
        }
    }

    /// The heaviest upright cut of the family, whichever of it was chosen; the most a flowing one has.
    func testItsHeaviestCutIsUsed() {
        XCTAssertEqual(PosterOwn.heaviest(like: "AvenirNext-Regular").name, "AvenirNext-Heavy")
        XCTAssertEqual(PosterOwn.heaviest(like: "Didot").name, "Didot-Bold")
        XCTAssertNil(PosterOwn.heaviest(like: "Didot").weight)
        XCTAssertFalse(PosterOwn.heaviest(like: "HelveticaNeue-Italic").name.contains("Italic"))
    }

    /// It is there only while a plan is made for it, and the plan is kept apart from the layout's own.
    func testPlansAreKeptApart() {
        let line = PosterStageTests.line("paper boats"), own = PosterOwn.heaviest(like: "Didot")
        XCTAssertNil(PosterFace.own)
        let plain = PosterPlans.plan(HeavyLayout.self, line, in: room(nil)), set = PosterPlans.plan(HeavyLayout.self, line, in: room(own))
        XCTAssertNil(PosterFace.own, "put back")
        XCTAssertNotEqual(plain.words.map { $0.type.box.width }, set.words.map { $0.type.box.width })
        XCTAssertEqual(PosterFace.with(own) { CTFontCopyPostScriptName(PosterFace.named("AvenirNext-Heavy")) as String }, "Didot-Bold")
        XCTAssertEqual(CTFontCopyPostScriptName(PosterFace.named("AvenirNext-Heavy")) as String, "AvenirNext-Heavy")
    }

    /// A mark it has not is put in from another; a script it has not is set in the system's.
    func testWhatItHasNot() {
        PosterFace.with(PosterOwn.heaviest(like: "Didot")) {
            let face = PosterFace.named("AvenirNext-Heavy")
            XCTAssertEqual(CTFontCopyPostScriptName(PosterFace.covering("boats", face)) as String, "Didot-Bold")
            XCTAssertNotEqual(CTFontCopyPostScriptName(PosterFace.covering("夜空", face)) as String, "Didot-Bold")
            XCTAssertFalse(PosterType.set("夜空", face).letters.flatMap(\.outline).isEmpty)
            XCTAssertGreaterThan(PosterType.set("BOATS", face).cap, 0.5)
        }
    }

    // (The owner, 26 Dec 2026: "squeeze doesnt squeeze non default font".)

    /// Its letters go as narrow and as wide as SF Pro's do, and no taller.
    func testItsLettersAreBent() throws {
        for name in ["Didot-Bold", "ChalkboardSE-Bold", "Rockwell-Bold"] {
            PosterFace.with(PosterOwn(name: name)) {
                let type = FlowType("BOATS"), narrow = type.at(weight: 1000, width: 30), usual = type.at(weight: 1000, width: 100), wide = type.at(weight: 1000, width: 150)
                XCTAssertNil(type.plain, name)
                XCTAssertLessThan(narrow.box.width, usual.box.width * 0.7); XCTAssertGreaterThan(wide.box.width, usual.box.width * 1.2)
                XCTAssertEqual(narrow.box.height, wide.box.height, accuracy: 0.001)
                let set = PosterType.set("BOATS", PosterFace.named("AvenirNext-Heavy"))
                XCTAssertEqual(usual.box.width, set.box.width, accuracy: 0.02, "\(name) as it is drawn, kerning and all"); XCTAssertEqual(usual.cap, set.cap)
                XCTAssertEqual(type.wide(weight: 1000, width: type.width(for: type.wide(weight: 1000, width: 100) * 0.8, weight: 1000)), type.wide(weight: 1000, width: 100) * 0.8, accuracy: 0.01)
            }
        }
        PosterFace.with(PosterOwn(name: "Didot-Bold")) { XCTAssertNotNil(FlowType("夜空").plain, "a script it has not stays whole") }
        XCTAssertNil(FlowType("BOATS").plain); XCTAssertEqual(FlowType("BOATS").cap, 0.705, accuracy: 0.02, "SF Pro is as it was")
    }

    /// The word being sung presses the others flat, in any typeface.
    func testSqueezeSqueezesIt() throws {
        let line = PosterStageTests.line("paper boats don’t sink")
        for own in [nil, PosterOwn(name: "Didot-Bold"), PosterOwn(name: "ChalkboardSE-Bold")] {
            let room = room(own), plan = PosterPlans.plan(SqueezeLayout.self, line, in: room)
            XCTAssertTrue(plan.cells.allSatisfy { $0.form == .letters }, "\(own?.name ?? "its own")")
            let word = line.words[1], stage = PosterStage(time: word.start + 0.2, line: line, before: nil, after: nil, comes: nil, goes: nil, exitStart: line.end + 1, room: room, reduceMotion: false)
            let poses = SqueezeLayout.pose(of: plan, before: nil, after: nil, on: stage), sung = try XCTUnwrap(poses.first { $0.index == 1 }).box, waiting = try XCTUnwrap(poses.first { $0.index == 3 }).box
            XCTAssertGreaterThan(sung.width, waiting.width * 4, "\(own?.name ?? "its own")")
            for pose in poses {
                let type = SqueezeLayout.set(plan.cells[pose.index], in: pose.box, stands: pose.stands, plan: plan), ink = PosterType.inked(type.letters)
                XCTAssertEqual(ink.minX, pose.box.minX, accuracy: 2); XCTAssertEqual(ink.maxX, pose.box.maxX, accuracy: 2)
                XCTAssertGreaterThan(ink.height, pose.box.height * 0.9, "as tall as its row"); XCTAssertLessThan(ink.height, pose.box.height * 1.05)
            }
        }
    }

    /// Pressed letters stand as close as they did, and words are still apart.
    func testShearPressesTheSpacingToo() {
        PosterFace.with(PosterOwn(name: "Didot-Bold")) {
            let type = PosterType.set("BOATS", PosterFace.named("AvenirNext-Heavy")), half = type.pressed(0.5)
            XCTAssertEqual(half.box.width, type.box.width / 2, accuracy: 0.001); XCTAssertEqual(half.advance, type.advance / 2, accuracy: 0.001)
            XCTAssertEqual(PosterType.inked(half.letters).width, half.box.width, accuracy: 0.001); XCTAssertEqual(half.box.height, type.box.height)
            let press = PosterFace.press(to: 36)
            XCTAssertTrue((0.5...1).contains(press)); XCTAssertLessThanOrEqual(press, PosterFace.press(to: 66))
        }
        XCTAssertEqual(PosterFace.press(to: 36), 1, "a layout's own face is never pressed")
    }
}
