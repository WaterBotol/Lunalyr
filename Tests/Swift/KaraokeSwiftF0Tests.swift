import Accelerate
import CryptoKit
import XCTest
@testable import VersoCustom

/// SwiftF0 in the app (`KaraokeSwiftF0`, `KaraokeStemPitch`): the port
/// against ONNX Runtime, in pieces against all at once, its 16 ms frames on
/// the 10 ms grid, and the level gate. Which way a listen goes is in
/// KaraokeSongVoiceTests; how much better it hears, in KaraokeMelodyTrialTests.
final class KaraokeSwiftF0Tests: XCTestCase {
    struct Reference { var every: Int; var hz: [Double]; var confidence: [Double] }

    /// SwiftF0's model.onnx in ONNX Runtime 1.32 (the package's own
    /// windowing and silence rule), on the offline trial's test signals,
    /// made again below bit for bit: every `every`th frame, of 187.
    static let references: [String: Reference] = [
        "glide": Reference(every: 2,
                         hz: [
                             150.279, 155.447, 157.253, 155.944, 155.526, 158.757, 164.885, 170.197, 171.051, 169.695, 170.507, 175.223,
                             181.56, 185.829, 185.615, 184.65, 186.241, 192.998, 199.863, 202.136, 201.253, 200.652, 204.358, 211.721,
                             218.607, 219.969, 218.678, 218.532, 224.205, 234.236, 239.067, 239.368, 237.458, 239.305, 247.046, 256.464,
                             260.285, 259.037, 257.759, 261.707, 272.404, 281.35, 283.728, 281.312, 281.078, 289.085, 300.196, 307.194,
                             308.042, 304.958, 307.516, 316.951, 330.056, 335.331, 333.916, 330.958, 337.05, 349.664, 361.163, 363.523,
                             361.189, 360.982, 369.614, 385.085, 394.986, 395.43, 392.468, 396.028, 408.667, 422.238, 431.157, 428.838,
                             425.698, 433.157, 450.184, 465.48, 469.036, 465.63, 464.62, 473.839, 494.068, 508.657, 508.682, 504.68,
                             508.494, 524.145, 545.586, 554.439, 551.716, 548.766, 555.29, 576.842, 598.429, 604.185
                         ],
                         confidence: [
                             0.07460, 0.99570, 0.99602, 0.99640, 0.99836, 0.99892, 0.99871, 0.99764, 0.99690, 0.99640, 0.99745, 0.99872,
                             0.99874, 0.99794, 0.99641, 0.99687, 0.99725, 0.99689, 0.99726, 0.99729, 0.99373, 0.99621, 0.99773, 0.99815,
                             0.99710, 0.99616, 0.99264, 0.99513, 0.99543, 0.99604, 0.99519, 0.99312, 0.99152, 0.99721, 0.99843, 0.99791,
                             0.99710, 0.99595, 0.99523, 0.99806, 0.99750, 0.99626, 0.99436, 0.99307, 0.99646, 0.99732, 0.99645, 0.99156,
                             0.98821, 0.98966, 0.99293, 0.99578, 0.99652, 0.98998, 0.98615, 0.98926, 0.99605, 0.99763, 0.99665, 0.99273,
                             0.99286, 0.99672, 0.99836, 0.99832, 0.99658, 0.99497, 0.99138, 0.99755, 0.99797, 0.99770, 0.99463, 0.99050,
                             0.98853, 0.99641, 0.99800, 0.99585, 0.99051, 0.98727, 0.99433, 0.99900, 0.99907, 0.99695, 0.99445, 0.99291,
                             0.99655, 0.99881, 0.99763, 0.99334, 0.98989, 0.99550, 0.99823, 0.99737, 0.99053, 0.21366
                         ]),
        "tone_65": Reference(every: 2,
                         hz: [
                             64.9993, 64.9717, 65.0571, 65.0321, 65.0613, 65.0652, 65.0692, 65.067, 65.0664, 65.0638, 65.0629, 65.0586,
                             65.0577, 65.0589, 65.0577, 65.065, 65.0646, 65.0636, 65.0663, 65.0678, 65.0652, 65.0641, 65.0624, 65.0608,
                             65.0593, 65.0562, 65.0576, 65.0631, 65.0643, 65.0647, 65.0652, 65.0691, 65.067, 65.0664, 65.0638, 65.0629,
                             65.0585, 65.0577, 65.0589, 65.0578, 65.0649, 65.0646, 65.0636, 65.0662, 65.0677, 65.0651, 65.0641, 65.0624,
                             65.0607, 65.0595, 65.0563, 65.0576, 65.063, 65.0643, 65.0648, 65.0651, 65.0692, 65.067, 65.0664, 65.0639,
                             65.0632, 65.0586, 65.0579, 65.0589, 65.0578, 65.0649, 65.0648, 65.0637, 65.0663, 65.0677, 65.0651, 65.0641,
                             65.0626, 65.0608, 65.0594, 65.0562, 65.0576, 65.0628, 65.0643, 65.0649, 65.0652, 65.0692, 65.0669, 65.0663,
                             65.0637, 65.0631, 65.0585, 65.0578, 65.0588, 65.0564, 65.0602, 64.9946, 65.0022, 65.0158
                         ],
                         confidence: [
                             0.04055, 0.99732, 0.99676, 0.99786, 0.99841, 0.99847, 0.99844, 0.99846, 0.99853, 0.99862, 0.99873, 0.99886,
                             0.99892, 0.99892, 0.99885, 0.99874, 0.99863, 0.99852, 0.99844, 0.99844, 0.99848, 0.99858, 0.99868, 0.99879,
                             0.99889, 0.99894, 0.99889, 0.99878, 0.99868, 0.99857, 0.99848, 0.99844, 0.99846, 0.99853, 0.99863, 0.99873,
                             0.99886, 0.99892, 0.99892, 0.99885, 0.99874, 0.99863, 0.99852, 0.99844, 0.99844, 0.99848, 0.99858, 0.99868,
                             0.99879, 0.99889, 0.99894, 0.99889, 0.99879, 0.99868, 0.99857, 0.99848, 0.99844, 0.99846, 0.99853, 0.99863,
                             0.99873, 0.99886, 0.99892, 0.99892, 0.99885, 0.99874, 0.99863, 0.99852, 0.99844, 0.99844, 0.99848, 0.99858,
                             0.99868, 0.99879, 0.99889, 0.99894, 0.99889, 0.99878, 0.99868, 0.99857, 0.99848, 0.99844, 0.99846, 0.99853,
                             0.99862, 0.99873, 0.99886, 0.99892, 0.99892, 0.99883, 0.99843, 0.99781, 0.99674, 0.04062
                         ]),
        "tone_146": Reference(every: 2,
                         hz: [
                             146.634, 146.544, 146.58, 146.542, 146.543, 146.541, 146.543, 146.54, 146.535, 146.539, 146.545, 146.544,
                             146.539, 146.54, 146.537, 146.542, 146.536, 146.537, 146.539, 146.536, 146.546, 146.553, 146.552, 146.537,
                             146.528, 146.534, 146.532, 146.534, 146.54, 146.527, 146.536, 146.542, 146.544, 146.54, 146.534, 146.542,
                             146.54, 146.536, 146.539, 146.532, 146.539, 146.548, 146.555, 146.556, 146.548, 146.54, 146.537, 146.536,
                             146.545, 146.541, 146.536, 146.531, 146.533, 146.541, 146.545, 146.542, 146.541, 146.536, 146.539, 146.535,
                             146.536, 146.538, 146.536, 146.544, 146.554, 146.553, 146.536, 146.527, 146.535, 146.534, 146.537, 146.54,
                             146.528, 146.534, 146.542, 146.544, 146.541, 146.539, 146.543, 146.539, 146.535, 146.539, 146.535, 146.54,
                             146.546, 146.555, 146.556, 146.55, 146.54, 146.537, 146.553, 146.618, 146.679, 147.23
                         ],
                         confidence: [
                             0.06391, 0.98917, 0.98507, 0.99121, 0.99573, 0.99653, 0.99654, 0.99650, 0.99645, 0.99641, 0.99644, 0.99638,
                             0.99641, 0.99646, 0.99646, 0.99654, 0.99652, 0.99648, 0.99646, 0.99643, 0.99649, 0.99645, 0.99646, 0.99651,
                             0.99645, 0.99651, 0.99652, 0.99653, 0.99653, 0.99645, 0.99645, 0.99639, 0.99639, 0.99645, 0.99642, 0.99648,
                             0.99651, 0.99652, 0.99654, 0.99647, 0.99648, 0.99644, 0.99642, 0.99650, 0.99644, 0.99645, 0.99647, 0.99650,
                             0.99657, 0.99653, 0.99651, 0.99646, 0.99643, 0.99647, 0.99640, 0.99642, 0.99647, 0.99647, 0.99653, 0.99651,
                             0.99650, 0.99649, 0.99645, 0.99651, 0.99645, 0.99645, 0.99651, 0.99646, 0.99652, 0.99654, 0.99655, 0.99654,
                             0.99645, 0.99645, 0.99641, 0.99640, 0.99645, 0.99640, 0.99646, 0.99649, 0.99651, 0.99656, 0.99651, 0.99649,
                             0.99644, 0.99642, 0.99650, 0.99642, 0.99643, 0.99631, 0.99483, 0.99099, 0.99605, 0.26918
                         ]),
        "tone_1046": Reference(every: 2,
                         hz: [
                             1038.29, 1047.6, 1045.42, 1046.13, 1046.65, 1046.73, 1046.69, 1046.78, 1046.68, 1046.71, 1046.69, 1046.68,
                             1046.73, 1046.77, 1046.79, 1046.78, 1046.76, 1046.73, 1046.75, 1046.77, 1046.77, 1046.75, 1046.75, 1046.75,
                             1046.79, 1046.81, 1046.87, 1046.84, 1046.74, 1046.74, 1046.73, 1046.75, 1046.75, 1046.75, 1046.75, 1046.73,
                             1046.75, 1046.78, 1046.79, 1046.78, 1046.72, 1046.69, 1046.71, 1046.71, 1046.71, 1046.66, 1046.7, 1046.64,
                             1046.71, 1046.7, 1046.69, 1046.68, 1046.71, 1046.69, 1046.71, 1046.76, 1046.77, 1046.76, 1046.75, 1046.73,
                             1046.74, 1046.75, 1046.75, 1046.74, 1046.76, 1046.78, 1046.78, 1046.76, 1046.78, 1046.8, 1046.76, 1046.72,
                             1046.73, 1046.75, 1046.77, 1046.75, 1046.74, 1046.74, 1046.74, 1046.75, 1046.78, 1046.77, 1046.74, 1046.68,
                             1046.68, 1046.69, 1046.67, 1046.69, 1046.65, 1046.67, 1046.62, 1046.04, 1046.88, 1043.39
                         ],
                         confidence: [
                             0.03936, 0.98832, 0.99407, 0.99713, 0.99737, 0.99741, 0.99740, 0.99748, 0.99740, 0.99742, 0.99735, 0.99740,
                             0.99731, 0.99734, 0.99729, 0.99730, 0.99721, 0.99725, 0.99725, 0.99728, 0.99721, 0.99720, 0.99720, 0.99725,
                             0.99725, 0.99725, 0.99723, 0.99719, 0.99719, 0.99721, 0.99723, 0.99720, 0.99720, 0.99718, 0.99722, 0.99722,
                             0.99728, 0.99726, 0.99732, 0.99725, 0.99729, 0.99727, 0.99735, 0.99732, 0.99736, 0.99730, 0.99738, 0.99740,
                             0.99746, 0.99741, 0.99747, 0.99742, 0.99743, 0.99734, 0.99734, 0.99725, 0.99729, 0.99724, 0.99728, 0.99725,
                             0.99726, 0.99722, 0.99724, 0.99725, 0.99726, 0.99725, 0.99726, 0.99723, 0.99722, 0.99724, 0.99723, 0.99720,
                             0.99718, 0.99724, 0.99725, 0.99726, 0.99725, 0.99729, 0.99722, 0.99725, 0.99726, 0.99733, 0.99729, 0.99733,
                             0.99726, 0.99732, 0.99732, 0.99742, 0.99743, 0.99753, 0.99764, 0.99684, 0.98794, 0.22473
                         ]),
        "noise": Reference(every: 4,
                         hz: [
                             1457.62, 2058.61, 160.106, 1019.47, 1228.47, 1243.15, 2065.75, 100.726, 1926.81, 76.0366, 1176.82, 114.252,
                             55.0711, 2082.91, 2075.48, 1026.14, 85.9684, 1937.58, 106.06, 1703.74, 2071.24, 2080.03, 1402.22, 2077.84,
                             2073.87, 1254.45, 1281.41, 2081.29, 2085.03, 1408.37, 1396.25, 104.549, 104.675, 96.9067, 83.7824, 2075.59,
                             2017.2, 76.6992, 77.9959, 1347.67, 1089, 2078.03, 1574.96, 1646.33, 1702.63, 1661.73, 242.755
                         ],
                         confidence: [
                             0.00423, 0.00628, 0.00697, 0.00264, 0.00928, 0.00974, 0.00585, 0.00521, 0.00367, 0.00428, 0.04097, 0.01890,
                             0.01705, 0.04052, 0.00778, 0.00351, 0.00321, 0.00491, 0.00718, 0.00548, 0.00496, 0.00733, 0.00830, 0.00432,
                             0.00399, 0.02494, 0.08976, 0.02266, 0.03091, 0.03409, 0.01628, 0.01529, 0.03514, 0.00938, 0.01949, 0.02298,
                             0.00435, 0.04916, 0.02961, 0.01341, 0.00497, 0.00594, 0.00319, 0.00530, 0.01214, 0.00893, 0.08301
                         ])
    ]

    /// The trial's random numbers (xorshift64, Box–Muller).
    struct XorShift {
        var s: UInt64
        mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
        mutating func uniform() -> Double { Double(next() >> 11) / Double(1 << 53) }
        mutating func gauss() -> Double { sqrt(-2 * log(max(1e-12, uniform()))) * cos(2 * .pi * uniform()) }
    }

    static let length = 48_000

    /// 3 s at 16 kHz of a tone with harmonics up to 7.5 kHz, falling as 1/h.
    static func tone(_ hz: Double) -> [Float] {
        var x = [Float](repeating: 0, count: length)
        var phase = [Double](repeating: 0, count: 30)
        for i in 0..<length {
            var s = 0.0
            for h in 1...30 where Double(h) * hz < 7_500 {
                phase[h - 1] += 2 * .pi * hz * Double(h) / 16_000
                s += sin(phase[h - 1]) / Double(h)
            }
            x[i] = Float(0.2 * s)
        }
        return x
    }

    /// Noise, then a glide from 150 to 600 Hz with vibrato and a little noise.
    static func noiseAndGlide() -> (noise: [Float], glide: [Float]) {
        var random = XorShift(s: 12_345)
        let noise = (0..<length).map { _ in Float(0.1 * random.gauss()) }
        var glide = [Float](repeating: 0, count: length), phase = 0.0
        for i in 0..<length {
            let t = Double(i) / 16_000
            let hz = 150 * pow(4, t / 3) * pow(2, 0.4 / 12 * sin(2 * .pi * 5.5 * t))
            phase += 2 * .pi * hz / 16_000
            var s = 0.0
            for h in 1...20 where Double(h) * hz < 7_500 { s += sin(Double(h) * phase) / Double(h) }
            glide[i] = Float(0.2 * s + 0.01 * random.gauss())
        }
        return (noise, glide)
    }

    static func signals() -> [String: [Float]] {
        let made = noiseAndGlide()
        return ["glide": made.glide, "noise": made.noise, "tone_65": tone(65), "tone_146": tone(146.8), "tone_1046": tone(1_046.5)]
    }

    func testTheWeightsAreInTheApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "SwiftF0", withExtension: "weights"))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.count, 12 + 4 * KaraokeSwiftF0.count)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "c29c5dfbf402c3f142dfe78101ccf29c34a122f52b6355cfbe0d46f35c31ae48", "ThirdParty/SwiftF0/convert.py's output")
        XCTAssertNotNil(KaraokeSwiftF0.shared)
        XCTAssertEqual(KaraokeTuneFeed.stemHearing, KaraokeTune.stemHearing)
        XCTAssertThrowsError(try KaraokeSwiftF0(data: data.prefix(1_000)))
        var wrong = data
        wrong[0] = 0
        XCTAssertThrowsError(try KaraokeSwiftF0(data: wrong))
    }

    func testItMatchesONNXRuntime() throws {
        let model = try XCTUnwrap(KaraokeSwiftF0.shared)
        for (name, x) in Self.signals().sorted(by: { $0.key < $1.key }) {
            let reference = try XCTUnwrap(Self.references[name])
            let found = model.detect(x)
            XCTAssertEqual(found.count, 187, name)
            for (i, k) in stride(from: 0, to: found.count, by: reference.every).enumerated() {
                XCTAssertEqual(found[k].confidence, reference.confidence[i], accuracy: 0.005, "\(name), frame \(k)")
                guard reference.confidence[i] > 0.5 else { continue }
                let cents = 1_200 * log2(found[k].hz / reference.hz[i])
                XCTAssertEqual(cents, 0, accuracy: 0.5, "\(name), frame \(k)")
            }
        }
    }

    func testInPiecesItIsTheWhole() throws {
        let model = try XCTUnwrap(KaraokeSwiftF0.shared)
        let x = Self.noiseAndGlide().glide
        let whole = model.detect(x)
        let stream = KaraokeSwiftF0.Stream(model: model)
        var pieces: [KaraokeSwiftF0.Estimate] = []
        var at = 0, turn = 0
        let sizes = [1, 777, 4_097, 100, 13_000, 256, 9]
        while at < x.count {
            let count = min(sizes[turn % sizes.count], x.count - at)
            pieces += stream.push(Array(x[at..<(at + count)]))
            at += count
            turn += 1
        }
        pieces += stream.finish()
        XCTAssertEqual(pieces.count, whole.count)
        for (a, b) in zip(pieces, whole) {
            XCTAssertEqual(a.confidence, b.confidence, accuracy: 1e-4)
            XCTAssertEqual(a.hz, b.hz, accuracy: b.hz * 1e-5)
        }
        // Frames come once their look-ahead has: none from the first 0.1 s.
        let late = KaraokeSwiftF0.Stream(model: model)
        XCTAssertTrue(late.push(Array(x[..<1_600])).isEmpty)
        XCTAssertEqual(late.push(Array(x[1_600..<16_000])).count, (16_000 - KaraokeSwiftF0.reach) / KaraokeSwiftF0.hop - KaraokeSwiftF0.halo + 1)
        XCTAssertTrue(model.detect([]).isEmpty)
        XCTAssertTrue(model.detect([Float](repeating: 0, count: 16_000)).allSatisfy { $0.confidence == 0 })
    }

    // MARK: 16 ms frames on the 10 ms grid

    func testTheNearest16msFrame() {
        XCTAssertEqual((0..<9).map(KaraokeStemPitch.nearest), [0, 1, 1, 2, 3, 3, 4, 4, 5])
        for j in 0..<1_000 {
            XCTAssertLessThanOrEqual(abs(Double(KaraokeStemPitch.nearest(j)) * 0.016 - Double(j) * 0.01), 0.008 + 1e-9)
        }
    }

    func testTheResamplerKeepsTime() throws {
        let n = 44_100 * 3
        let x: [Float] = (0..<n).map { i in (44_100..<88_200).contains(i) ? Float(0.3 * sin(2 * Double.pi * 440 * Double(i) / 44_100)) : 0 }
        let whole = try XCTUnwrap(KaraokeMonoResampler(from: 44_100, to: 16_000))
        let once = whole.push(x) + whole.finish()
        XCTAssertEqual(once.count, 48_000)
        XCTAssertEqual(once.firstIndex { abs($0) > 0.05 } ?? 0, 16_000, accuracy: 2)
        XCTAssertEqual(once.lastIndex { abs($0) > 0.05 } ?? 0, 32_000, accuracy: 2)
        var pieces: [Float] = [], at = 0
        for size in [1_000, 4_410, 70_000, 7, 20_000, 40_000] where at < n {
            let count = min(size, n - at)
            pieces += whole.push(Array(x[at..<(at + count)]))
            at += count
        }
        pieces += whole.finish()
        XCTAssertEqual(pieces, once, "in pieces, and used again after finish")
    }

    /// 3 s with a sung A3 (five harmonics) from 1 s to 2 s.
    static func burst(_ gain: Float = 1) -> [Float] {
        let rate = KaraokeSongVoice.rate
        return (0..<(3 * 44_100)).map { (i: Int) -> Float in
            guard (44_100..<88_200).contains(i) else { return 0 }
            var s = 0.0
            for h in 1...5 { s += sin(2 * .pi * 220 * Double(h) * Double(i) / rate) / Double(h) }
            return gain * Float(0.1 * s)
        }
    }

    static func run(_ voice: [Float], mix: [Float], sizes: [Int]) throws -> [KaraokeMelody.Frame] {
        let tracker = try XCTUnwrap(KaraokeStemPitch())
        var frames: [KaraokeMelody.Frame] = [], at = 0, turn = 0
        while at < voice.count {
            let count = min(sizes[turn % sizes.count], voice.count - at)
            frames += tracker.push(voice: Array(voice[at..<(at + count)]), mix: Array(mix[at..<(at + count)]),
                                   host: 100 + Double(at) / KaraokeSongVoice.rate)
            at += count
            turn += 1
        }
        return frames + tracker.flush()
    }

    /// A sung A3 from 1 s to 2 s of 3: a frame every 10 ms on the dot, none
    /// twice or missing across the pieces, and the note heard where it is.
    /// The band (a loud tone at the top of the spectrum) keeps every piece
    /// as loud as a record, so none is raised for SwiftF0 (`loudness`).
    func testFramesLineUpWithTheSound() throws {
        let n = 3 * 44_100
        let voice = Self.burst()
        let band = (0..<n).map { (i: Int) -> Float in i % 2 == 0 ? 0.4 : -0.4 }
        let mix = vDSP.add(voice, band)
        func run(_ sizes: [Int]) throws -> [KaraokeMelody.Frame] { try Self.run(voice, mix: mix, sizes: sizes) }
        let frames = try run([4_410, 1_000, 30_001, 7, 50_000])
        XCTAssertEqual(frames.count, 300)
        for (j, frame) in frames.enumerated() { XCTAssertEqual(frame.time, 100 + Double(j) * 0.01, accuracy: 1e-6) }
        let sure = frames.filter(\.confident)
        XCTAssertEqual(sure.first?.time ?? 0, 101, accuracy: 0.03)
        XCTAssertEqual(sure.last?.time ?? 0, 102, accuracy: 0.03)
        XCTAssertEqual(Double(sure.count) * KaraokePitch.hopSeconds, 1, accuracy: 0.06)
        for frame in sure { XCTAssertEqual(frame.midi ?? 0, 57, accuracy: 0.1) }
        XCTAssertTrue(frames.filter { $0.time < 100.95 || $0.time > 102.05 }.allSatisfy { !$0.confident && $0.rejected == .unpitched })
        let once = try run([n])
        XCTAssertEqual(once.map(\.time), frames.map(\.time))
        XCTAssertEqual(once.map(\.confident), frames.map(\.confident))
        // A gap in the stamps starts a stretch of its own.
        let tracker = try XCTUnwrap(KaraokeStemPitch())
        let part = Array(voice[44_100..<88_200]), under = Array(mix[44_100..<88_200])
        var split = tracker.push(voice: part, mix: under, host: 0)
        split += tracker.push(voice: part, mix: under, host: 5)
        split += tracker.flush()
        XCTAssertEqual(split.count, 200)
        XCTAssertEqual(split[100].time, 5, accuracy: 1e-9)
    }

    /// SwiftF0 is surer of louder sound, so a song played quietly is raised
    /// for it: the same song 20 dB down gives the same frames.
    func testAQuietSongIsHeardAsALoudOne() throws {
        let band = (0..<(3 * 44_100)).map { (i: Int) -> Float in i % 2 == 0 ? 0.4 : -0.4 }
        func heard(_ gain: Float) throws -> [KaraokeMelody.Frame] {
            let voice = Self.burst(gain)
            return try Self.run(voice, mix: vDSP.add(voice, vDSP.multiply(gain, band)), sizes: [3 * 44_100])
        }
        let louder = try heard(0.5), quieter = try heard(0.05)
        XCTAssertGreaterThan(louder.filter(\.confident).count, 90)
        XCTAssertEqual(quieter.map(\.confident), louder.map(\.confident))
        for (a, b) in zip(quieter, louder) where a.confident { XCTAssertEqual(a.midi ?? 0, b.midi ?? 0, accuracy: 0.01) }
        XCTAssertGreaterThan(KaraokeStemPitch.mostBoost * 0.4 * 0.05, KaraokeStemPitch.loudness, "within the most it raises")
    }

    /// SwiftF0's confidence first, then the level gate, as YIN's.
    func testTheGate() throws {
        let tracker = try XCTUnwrap(KaraokeStemPitch())
        func judged(_ confidence: Double, voice: Double = 0.1, mix: Double = 0.1) -> (frame: KaraokeMelody.Frame, middling: Bool) {
            tracker.frame(time: 1, KaraokeSwiftF0.Estimate(hz: 220, confidence: confidence), voice: voice, mix: mix)
        }
        func frame(_ confidence: Double, voice: Double = 0.1, mix: Double = 0.1) -> KaraokeMelody.Frame {
            judged(confidence, voice: voice, mix: mix).frame
        }
        XCTAssertTrue(judged(0.84).middling)
        XCTAssertFalse(judged(0.95).middling)
        XCTAssertFalse(judged(0.3).middling)
        XCTAssertFalse(judged(0.84, voice: 0.01, mix: 0.1).middling, "middling only through the level gate")
        let kept = frame(0.95)
        XCTAssertTrue(kept.confident)
        XCTAssertNil(kept.rejected)
        XCTAssertEqual(kept.midi ?? 0, 57, accuracy: 1e-9)
        XCTAssertEqual(kept.margin, 0, accuracy: 1e-9)
        XCTAssertEqual(kept.confidence, 0.5 * (0.1 / 0.15) + 0.5, accuracy: 1e-9)
        XCTAssertEqual(frame(0.84).rejected, .clarity)
        XCTAssertNotNil(frame(0.84).midi)
        XCTAssertEqual(frame(0.3).rejected, .unpitched)
        XCTAssertNil(frame(0.3).midi)
        XCTAssertEqual(frame(0.95, voice: 0.001, mix: 0.001).rejected, .quiet)
        XCTAssertEqual(frame(0.95, voice: 0.01, mix: 0.1).rejected, .margin, "20 dB under the mix")
        XCTAssertTrue(frame(0.95, voice: 0.02, mix: 0.1).confident, "14 dB under it")
        XCTAssertEqual(frame(0.95, voice: 0, mix: 0).margin, -120)
        XCTAssertTrue([frame(0.3), frame(0.84), frame(0.95, voice: 0.001, mix: 0.001)].allSatisfy { $0.confidence == 0 && !$0.confident })
    }

    /// Middling frames (0.5 to 0.85) count only in a run with a sure one,
    /// before it or after it, while the pitch moves under 0.75 semitone.
    func testRunsTakeInMiddlingFramesNextToSureOnes() {
        func frame(_ t: Double, _ midi: Double?, sure: Bool) -> KaraokeMelody.Frame {
            KaraokeMelody.Frame(time: t, midi: midi, confidence: sure ? 0.9 : 0, confident: sure, margin: 0, rejected: sure ? nil : .clarity)
        }
        var runs = KaraokeStemPitch.Runs()
        var out: [KaraokeMelody.Frame] = []
        // Middling, middling, sure, middling, a leap, middling, unpitched, middling.
        out += runs.push(frame(0.00, 60, sure: false), middling: true)
        out += runs.push(frame(0.01, 60.3, sure: false), middling: true)
        XCTAssertTrue(out.isEmpty, "waiting for a sure frame")
        out += runs.push(frame(0.02, 60.2, sure: true), middling: false)
        out += runs.push(frame(0.03, 60.4, sure: false), middling: true)
        out += runs.push(frame(0.04, 62, sure: false), middling: true)
        out += runs.push(frame(0.05, 62.1, sure: false), middling: true)
        out += runs.push(KaraokeMelody.Frame(time: 0.06, midi: nil, confidence: 0, confident: false, margin: 0, rejected: .unpitched),
                         middling: false)
        out += runs.push(frame(0.07, 62, sure: false), middling: true)
        out += runs.end()
        XCTAssertEqual(out.map(\.time), [0, 0.01, 0.02, 0.03, 0.04, 0.05, 0.06, 0.07], "every frame once, in order")
        XCTAssertEqual(out.map(\.confident), [true, true, true, true, false, false, false, false])
        XCTAssertEqual(out[0].rejected, nil)
        XCTAssertEqual(out[4].rejected, .clarity, "after a leap a run starts over")
        XCTAssertGreaterThan(out[0].confidence, 0)
        // Middling frames with no sure one never count, however many.
        var long = KaraokeStemPitch.Runs()
        var waited: [KaraokeMelody.Frame] = []
        for k in 0..<(KaraokeStemPitch.Runs.longest + 10) { waited += long.push(frame(Double(k) * 0.01, 60, sure: false), middling: true) }
        XCTAssertEqual(waited.count, 10, "at most 5 s wait")
        waited += long.end()
        XCTAssertTrue(waited.allSatisfy { !$0.confident })
    }
}
