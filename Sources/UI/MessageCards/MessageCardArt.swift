import SwiftUI

// The message cards' pictures. Each is drawn at `MessageCardArt.reference` and
// scaled to its bubble, and is a function of `t`, its own clock
// (`MessageCard.clock`).

/// A card's picture, filling `width` by its share of it.
struct MessageCardArt: View {
    let kind: MessageCard.Kind
    /// The picture it needs (`MessageCardPictures.picture`).
    let picture: NSImage?
    let caller: MessageCard.Caller
    let t: Double
    let width: CGFloat

    static let reference = CGSize(width: 506.5, height: 215.5)

    var body: some View {
        let scale = width / Self.reference.width
        MessageCardScene(kind: kind, picture: picture ?? NSImage(), caller: caller, t: t)
            .frame(width: Self.reference.width, height: Self.reference.height)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: Self.reference.height * scale, alignment: .topLeading)
    }
}

private struct MessageCardScene: View {
    let kind: MessageCard.Kind
    let picture: NSImage
    let caller: MessageCard.Caller
    let t: Double
    private var size: CGSize { MessageCardArt.reference }

    var body: some View {
        switch kind {
        case .place(let place): PlaceArt(map: picture, symbol: place.symbol, t: t, size: size)
        case .rain: RainArt(t: t, size: size)
        case .time(let minutes, let alarm): TimeArt(t: t, size: size, target: minutes, alarm: alarm)
        case .call: CallArt(t: t, size: size, caller: caller)
        case .day(let day): DayArt(t: t, size: size, day: day)
        case .sea: AerialArt(picture: picture, t: t, size: size, from: UnitPoint(x: 0.45, y: 0.7), drift: CGSize(width: -3, height: 1))
        case .drive: DriveArt(picture: picture, t: t, size: size)
        case .flight: AerialArt(picture: picture, t: t, size: size, from: UnitPoint(x: 0.52, y: 0.55), drift: CGSize(width: 3, height: 0))
        case .heart: HeartArt(t: t, size: size)
        case .money: MoneyArt(t: t, size: size)
        case .moon: MoonArt(picture: picture, t: t, size: size)
        case .snow: SnowArt(picture: picture, t: t, size: size)
        case .fire: FlameArt(picture: picture, t: t, size: size, at: UnitPoint(x: 0.62, y: 0.47), zoom: 1.12, depth: 0.13)
        case .birthday: FlameArt(picture: picture, t: t, size: size, at: UnitPoint(x: 0.5, y: 0.45), zoom: 1, depth: 0.06)
        }
    }
}

/// A fixed scatter: the same drop or flake is always in the same place.
private func rnd(_ i: Int, _ k: Int) -> Double { let x = sin(Double(i) * 127.1 + Double(k) * 311.7) * 43758.5453; return x - floor(x) }

/// The place from above: the camera comes in and the pin drops on its sight.
private struct PlaceArt: View {
    let map: NSImage; let symbol: String; let t: Double, size: CGSize
    var body: some View {
        let push = TextThread.glideOut(t / 1.4), slow = min(1, t / 6)
        let fall = min(1, max(0, (t - 0.32) / 0.26)), since = t - 0.58
        ZStack {
            Image(nsImage: map).resizable().interpolation(.high).frame(width: size.width * 1.35, height: size.width * 0.9)
                .scaleEffect(1.55 - 0.42 * push + 0.12 * slow).offset(x: -10 * slow, y: 4)
                .saturation(0.85).contrast(1.05)
            LinearGradient(stops: [.init(color: .black.opacity(0.18), location: 0), .init(color: .clear, location: 0.35), .init(color: .black.opacity(0.3), location: 1)], startPoint: .top, endPoint: .bottom)
            if since > 0 { ForEach(0..<2, id: \.self) { i in
                let p = min(1, max(0, (since - Double(i) * 0.22) / 0.9)), e = 1 - pow(1 - p, 3)
                Ellipse().stroke(.white.opacity(0.9 * (1 - p)), lineWidth: 3 - 2 * p).frame(width: 190 * e, height: 74 * e) } }
            if fall > 0 {
                let squash = since > 0 ? 0.2 * exp(-8 * since) * cos(17 * since) : 0
                Ellipse().fill(.black.opacity(0.4 * fall)).frame(width: 34 * fall, height: 12 * fall).blur(radius: 3)
                ZStack(alignment: .top) {
                    Path { p in
                        p.move(to: CGPoint(x: 5, y: 40)); p.addQuadCurve(to: CGPoint(x: 31, y: 80), control: CGPoint(x: 22, y: 58)); p.addQuadCurve(to: CGPoint(x: 57, y: 40), control: CGPoint(x: 40, y: 58)); p.closeSubpath()
                    }.fill(Color(red: 0.90, green: 0.18, blue: 0.16))
                    Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.42, blue: 0.34), Color(red: 0.91, green: 0.19, blue: 0.17)], startPoint: .top, endPoint: .bottom)).frame(width: 62, height: 62)
                    Image(systemName: symbol).font(.system(size: 25, weight: .semibold)).foregroundStyle(.white).frame(width: 62, height: 62)
                }.frame(width: 62, height: 80).scaleEffect(x: 1 + squash, y: 1 - squash, anchor: .bottom)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
                    .offset(y: -40 - 190 * (1 - fall * fall)).opacity(min(1, fall * 4))
            }
            MapsMark().frame(width: size.width, height: size.height)
        }
    }
}

/// Rain outside, and drops running down the glass.
private struct RainArt: View {
    let t: Double, size: CGSize
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.13, green: 0.18, blue: 0.29), Color(red: 0.28, green: 0.38, blue: 0.52), Color(red: 0.47, green: 0.55, blue: 0.64)], startPoint: .top, endPoint: .bottom)
            ForEach(0..<9, id: \.self) { i in
                let w = size.width * (0.35 + 0.3 * rnd(i, 1))
                Ellipse().fill(Color(white: 0.8 - 0.4 * rnd(i, 2)).opacity(0.42)).frame(width: w, height: w * 0.36).blur(radius: 44)
                    .position(x: size.width * rnd(i, 3) + (12 + 10 * rnd(i, 5)) * t, y: size.height * (0.02 + 0.3 * rnd(i, 4)))
            }
            Canvas { c, s in
                for layer in 0..<3 {
                    let near = Double(layer) / 2
                    for i in 0..<(80 - layer * 22) {
                        let speed = 520 + 520 * near + 120 * rnd(i, 7 + layer)
                        let h = s.height + 80, y = (rnd(i, 8 + layer) * h + speed * t).truncatingRemainder(dividingBy: h) - 50
                        let x = rnd(i, 9 + layer) * (s.width + 60) - y * 0.14, len = 14 + 30 * near
                        var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - len * 0.14, y: y + len))
                        c.stroke(p, with: .color(.white.opacity(0.16 + 0.3 * near)), style: StrokeStyle(lineWidth: 0.9 + 0.9 * near, lineCap: .round))
                    }
                }
            }
            // Drops running down the glass.
            Canvas { c, s in
                for i in 0..<16 {
                    let y0 = rnd(i, 21) * s.height, run = max(0, t - 0.4 - rnd(i, 22) * 4), y = y0 + 46 * run * run, r = 1.8 + 2.6 * rnd(i, 23), x = rnd(i, 24) * s.width
                    let grow = min(1, max(0, (t - rnd(i, 25)) / 0.3))
                    let rect = CGRect(x: x - r * grow, y: y - r * grow, width: 2 * r * grow, height: 2.4 * r * grow)
                    c.fill(Path(ellipseIn: rect), with: .linearGradient(Gradient(colors: [.black.opacity(0.22), .white.opacity(0.55)]), startPoint: CGPoint(x: x, y: rect.minY), endPoint: CGPoint(x: x, y: rect.maxY)))
                }
            }
        }
    }
}

/// Apple's critically damped spring: no bounce, settles softly.
private func spring(_ t: Double, _ response: Double) -> Double { let w = 2 * .pi / response, x = max(0, t); return 1 - exp(-w * x) * (1 + w * x) }

private struct MapsMark: View {
    var body: some View {
        HStack(spacing: 3) { Image(systemName: "apple.logo"); Text("Maps") }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.95))
            .shadow(color: .black.opacity(0.5), radius: 2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(12)
    }
}

/// A real view from above: comes down, then drifts on as Apple TV's aerials do.
private struct AerialArt: View {
    let picture: NSImage; let t: Double, size: CGSize; let from: UnitPoint, drift: CGSize
    var body: some View {
        let down = spring(t, 1.5)
        ZStack {
            Image(nsImage: picture).resizable().interpolation(.high).frame(width: size.width, height: size.height)
                .scaleEffect(1.42 - 0.26 * down + 0.012 * t, anchor: from).offset(x: drift.width * t, y: drift.height * t)
            LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)
            MapsMark()
        }
    }
}

/// The route and the arrow as Maps draws them, on a real road.
private struct DriveArt: View {
    let picture: NSImage; let t: Double, size: CGSize
    static let road: [CGPoint] = [(140, 503), (210, 420), (270, 348), (318, 283), (358, 224), (392, 184), (425, 150), (452, 128), (482, 110), (522, 92), (558, 78), (584, 62), (599, 44), (601, 24), (588, 2), (578, -14)].map { CGPoint(x: $0.0, y: $0.1) }
    static func at(_ u: Double) -> CGPoint {
        let x = min(Double(road.count - 1) - 1e-6, max(0, u * Double(road.count - 1))), k = Int(x), f = x - Double(k)
        let p = (-1...2).map { road[min(road.count - 1, max(0, k + $0))] }
        func c(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat, _ e: CGFloat) -> CGFloat { 0.5 * (2 * b + (d - a) * f + (2 * a - 5 * b + 4 * d - e) * f * f + (3 * b - a - 3 * d + e) * f * f * f) }
        return CGPoint(x: c(p[0].x, p[1].x, p[2].x, p[3].x), y: c(p[0].y, p[1].y, p[2].y, p[3].y))
    }
    var body: some View {
        let k = size.width / 1140, down = spring(t, 1.5), here = 0.10 + 0.055 * t, shown = here + (1.02 - here) * spring(t - 0.25, 1.3)
        let p = Self.at(here), q = Self.at(here + 0.02), angle = atan2(q.y - p.y, q.x - p.x) + .pi / 2, pop = spring(t - 0.15, 0.45)
        ZStack {
            ZStack {
                Image(nsImage: picture).resizable().interpolation(.high)
                Canvas { c, _ in
                    for (extra, color) in [(2.4, Color(red: 0.03, green: 0.30, blue: 0.78)), (0, Color(red: 0.16, green: 0.56, blue: 1))] {
                        c.drawLayer { l in
                            for i in 0...900 { let u = Double(i) / 900; if u < here || u > shown { continue }
                                let g = Self.at(u), lift: CGFloat = max(0, g.y) / 486, w: CGFloat = 5 + 10 * lift + CGFloat(extra)
                                l.fill(Path(ellipseIn: CGRect(x: g.x * k - w / 2 * k, y: g.y * k - w / 2 * k, width: w * k, height: w * k)), with: .color(color)) }
                        }
                    }
                }
                ZStack {
                    Circle().fill(.white).shadow(color: .black.opacity(0.4), radius: 5, y: 2)
                    Circle().fill(LinearGradient(colors: [Color(red: 0.25, green: 0.62, blue: 1), Color(red: 0.03, green: 0.44, blue: 0.96)], startPoint: .top, endPoint: .bottom)).padding(3)
                    Image(systemName: "location.north.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).offset(y: -1).rotationEffect(.radians(angle))
                }.frame(width: 37, height: 37).scaleEffect(pop).position(x: p.x * k, y: p.y * k)
            }.frame(width: size.width, height: size.height).scaleEffect(1.95 - 0.4 * down, anchor: .init(x: 0.22, y: 0.72))
            LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)
            MapsMark()
        }
    }
}

/// As Apple Watch's ECG draws: the trace runs across, the heart beats with it.
private struct HeartArt: View {
    let t: Double, size: CGSize
    static func ecg(_ x: Double) -> Double {
        let p = x - floor(x); func g(_ c: Double, _ w: Double, _ a: Double) -> Double { a * exp(-pow((p - c) / w, 2)) }
        return g(0.22, 0.035, 0.13) - g(0.36, 0.012, 0.18) + g(0.40, 0.014, 1) - g(0.44, 0.014, 0.3) + g(0.64, 0.05, 0.22)
    }
    var body: some View {
        let beat = t / 0.85, p = (beat - floor(beat)) - 0.4, since = p < 0 ? p + 1 : p, thump = exp(-5.5 * since) * min(1, since / 0.07)
        let red = Color(red: 1, green: 0.18, blue: 0.33), head = min(1, t / 2.6) * size.width * 0.94
        ZStack {
            Color.black
            Canvas { c, s in
                let g = s.width / 28
                for i in 0...28 { var l = Path(); l.move(to: CGPoint(x: Double(i) * g, y: 0)); l.addLine(to: CGPoint(x: Double(i) * g, y: s.height)); c.stroke(l, with: .color(red.opacity(i % 4 == 0 ? 0.26 : 0.11)), lineWidth: 1) }
                for i in 0...Int(s.height / g) { var l = Path(); l.move(to: CGPoint(x: 0, y: Double(i) * g)); l.addLine(to: CGPoint(x: s.width, y: Double(i) * g)); c.stroke(l, with: .color(red.opacity(i % 4 == 0 ? 0.26 : 0.11)), lineWidth: 1) }
                var line = Path(); let y = { (x: Double) in s.height * 0.70 - s.height * 0.42 * Self.ecg((x / (s.width * 0.94)) * 2.6 / 0.85) }
                line.move(to: CGPoint(x: 0, y: y(0))); var x = 0.0; while x < head { x = min(head, x + 1); line.addLine(to: CGPoint(x: x, y: y(x))) }
                c.stroke(line, with: .color(red), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                c.fill(Path(ellipseIn: CGRect(x: head - 5, y: y(head) - 5, width: 10, height: 10)), with: .color(.white))
            }
            Image(systemName: "heart.fill").font(.system(size: 40)).foregroundStyle(red).scaleEffect(1 + 0.2 * thump)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(18)
        }
    }
}

/// As paying with Wallet looks: the card comes up, then the tick draws itself.
private struct MoneyArt: View {
    let t: Double, size: CGSize
    var body: some View {
        let up = spring(t, 0.7), h = size.height * 0.80, w = h * 1.586, paid = spring(t - 1.0, 0.5), tick = Easing.smoothstep((t - 1.15) / 0.3)
        let blue = Color(red: 0.04, green: 0.52, blue: 1)
        ZStack {
            Color(white: 0.11)
            HStack(spacing: size.width * 0.07) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.84), Color(white: 0.93)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.9), location: 0.5), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: w * 0.35).rotationEffect(.degrees(20)).scaleEffect(1.6).offset(x: w * (-0.9 + 1.9 * spring(t - 0.35, 1.6)))
                    Image(systemName: "wave.3.right").font(.system(size: 20, weight: .semibold)).foregroundStyle(.black.opacity(0.55)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(15)
                    Text("\u{2022}\u{2022}\u{2022}\u{2022}").font(.system(size: 22, weight: .bold)).foregroundStyle(.black.opacity(0.5)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(15)
                }.frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)).shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                    .offset(y: (1 - up) * size.height).scaleEffect(1 - 0.04 * (1 - up))
                VStack(spacing: 9) {
                    ZStack {
                        Circle().trim(from: 0, to: paid).stroke(blue, style: StrokeStyle(lineWidth: 4.5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Path { p in p.move(to: CGPoint(x: 19, y: 35)); p.addLine(to: CGPoint(x: 29, y: 46)); p.addLine(to: CGPoint(x: 48, y: 22)) }.trim(from: 0, to: tick).stroke(blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }.frame(width: 66, height: 66)
                    Text("Done").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white).opacity(tick)
                }
            }
        }
    }
}

/// A real photo, filling the card: eases in, then drifts.
private struct PhotoFill: View {
    let picture: NSImage; let t: Double, size: CGSize; let at: UnitPoint; var zoom = 1.0
    var body: some View {
        let k = picture.size.height / picture.size.width, h = size.width * k, down = spring(t, 1.5)
        Image(nsImage: picture).resizable().interpolation(.high).frame(width: size.width, height: h)
            .scaleEffect(zoom * (1.2 - 0.14 * down + 0.01 * t), anchor: at).offset(y: (h - size.height) * (0.5 - at.y))
            .frame(width: size.width, height: size.height)
    }
}

/// NASA's moon, from Lunar Reconnaissance Orbiter data, coming up.
private struct MoonArt: View {
    let picture: NSImage; let t: Double, size: CGSize
    var body: some View {
        let up = spring(t, 2.2), d = size.height * 1.72
        ZStack {
            Color.black
            Canvas { c, s in for i in 0..<70 { let r = 0.4 + 0.7 * pow(rnd(i, 3), 3); c.fill(Path(ellipseIn: CGRect(x: rnd(i, 1) * s.width, y: rnd(i, 2) * s.height, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.25 + 0.5 * rnd(i, 4)))) } }
            Circle().fill(.white.opacity(0.13 * up)).frame(width: d * 0.97, height: d * 0.97).blur(radius: 26).offset(y: size.height * (1.15 - 0.72 * up) - 1.2 * t)
            Image(nsImage: picture).resizable().interpolation(.high).frame(width: d, height: d).clipShape(Circle().inset(by: d * 0.027)).brightness(0.06).contrast(1.08)
                .offset(y: size.height * (1.15 - 0.72 * up) - 1.2 * t)
        }
    }
}

/// Snow falling in front of a photograph of it.
private struct SnowArt: View {
    let picture: NSImage; let t: Double, size: CGSize
    var body: some View {
        ZStack {
            PhotoFill(picture: picture, t: t, size: size, at: .init(x: 0.5, y: 0.62))
            Canvas { c, s in
                for layer in 0..<3 {
                    let near = Double(layer) / 2
                    c.drawLayer { l in
                        l.addFilter(.blur(radius: 0.5 + 1.5 * near))
                        for i in 0..<(90 - 34 * layer) {
                            let h = s.height + 30, v = 26 + 44 * near + 12 * rnd(i, 61 + layer), y = (rnd(i, 62 + layer) * h + v * t).truncatingRemainder(dividingBy: h) - 15
                            let x = rnd(i, 63 + layer) * (s.width + 40) - 20 + sin(t * (0.5 + 0.5 * rnd(i, 64)) + Double(i)) * (4 + 6 * near), r = 0.8 + 1.7 * near + 0.6 * rnd(i, 65)
                            l.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.85 - 0.25 * near)))
                        }
                    }
                }
            }
        }
    }
}

/// Firelight: the photo's own light breathes.
private struct FlameArt: View {
    let picture: NSImage; let t: Double, size: CGSize; let at: UnitPoint; let zoom: Double, depth: Double
    var body: some View {
        let f = 0.5 * sin(t * 7.3) + 0.3 * sin(t * 12.9 + 1) + 0.2 * sin(t * 19.7 + 2)
        ZStack {
            PhotoFill(picture: picture, t: t, size: size, at: at, zoom: zoom)
            PhotoFill(picture: picture, t: t, size: size, at: at, zoom: zoom).blur(radius: 14).blendMode(.screen).opacity(0.28 + depth * f)
        }.compositingGroup()
    }
}

/// StandBy at the bedside: the hands wind round to the hour and the digits roll with them.
private struct TimeArt: View {
    let t: Double, size: CGSize; let target: Int, alarm: Bool
    static let orange = Color(red: 1, green: 0.62, blue: 0.04)
    /// A watch hand: a thin neck, then a rounded body.
    private func hand(_ length: CGFloat, _ width: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(.white).frame(width: width * 0.36, height: length * 0.3)
            Capsule().fill(.white).frame(width: width, height: length * 0.82).offset(y: -length * 0.18)
        }.frame(height: length, alignment: .bottom).offset(y: -length / 2).shadow(color: .black.opacity(0.5), radius: 3)
    }
    private func digits(_ minutes: Double, _ px: CGFloat) -> some View {
        // Each digit rolls up out of the way of the next, as a timer's do.
        let h = floor(minutes / 60), m = minutes - h * 60, f = Font.system(size: px, weight: .semibold, design: .rounded).monospacedDigit()
        func roll(_ value: Double, _ base: Int, from first: Int = 0) -> some View {
            let k = floor(value), raw = value - k, x = Easing.smoothstep((raw - 0.35) / 0.65)
            return ZStack {
                Text("\((Int(k) - first) % base + first)").offset(y: -px * 0.5 * x).opacity(1 - x * 1.4).blur(radius: x * 5)
                Text("\((Int(k) + 1 - first) % base + first)").offset(y: px * 0.5 * (1 - x)).opacity(x * 1.4 - 0.4).blur(radius: (1 - x) * 5)
            }
        }
        let hour = h + max(0, (m - 58) / 2), ten = floor(m / 10) + max(0, (m.truncatingRemainder(dividingBy: 10) - 9))
        return HStack(spacing: 0) { roll(hour, 12, from: 1); Text(":").offset(y: -px * 0.06); roll(ten, 6); roll(m.truncatingRemainder(dividingBy: 10), 10) }
            .font(f).foregroundStyle(.white)
    }
    var body: some View {
        let p = min(1, max(0, (t - 0.25) / 1.7)), wound = 1 - pow(1 - p, 2.3)
        // Half a day on, so an hour before twelve is still above nought.
        let end = Double(target) + 720, minutes = p >= 1 ? end : end - 60 + 60 * wound, r = size.height * 0.43
        let wake = spring(t - 1.95, 0.5), since = max(0, t - 1.95)
        let shake = alarm ? sin(since * 40) * 11 * exp(-since.truncatingRemainder(dividingBy: 1.4) * 4.5) : 0
        ZStack {
            Color.black
            HStack(spacing: size.width * 0.075) {
                ZStack {
                    ForEach(0..<60, id: \.self) { i in
                        Capsule().fill(.white.opacity(i % 5 == 0 ? 0.95 : 0.34)).frame(width: i % 5 == 0 ? 2.8 : 1.6, height: i % 5 == 0 ? r * 0.11 : r * 0.07).offset(y: -r * 0.95).rotationEffect(.degrees(Double(i) * 6))
                    }
                    ForEach(1..<13, id: \.self) { n in
                        let a = Double(n) * .pi / 6
                        Text("\(n)").font(.system(size: r * 0.21, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.95)).offset(x: sin(a) * r * 0.73, y: -cos(a) * r * 0.73)
                    }
                    hand(r * 0.50, r * 0.10).rotationEffect(.degrees(minutes / 2))
                    hand(r * 0.80, r * 0.10).rotationEffect(.degrees(minutes * 6))
                    Capsule().fill(Self.orange).frame(width: 2, height: r * 1.12).offset(y: -r * 0.38).rotationEffect(.degrees(t * 6 + 205))
                    Circle().fill(Self.orange).frame(width: r * 0.11, height: r * 0.11); Circle().fill(.black).frame(width: r * 0.045, height: r * 0.045)
                }.frame(width: r * 2, height: r * 2)
                VStack(alignment: .leading, spacing: -2) {
                    HStack(spacing: 5) {
                        Image(systemName: alarm ? "alarm.fill" : "clock.fill").rotationEffect(.degrees(shake))
                        Text(alarm ? "Alarm" : "Clock")
                    }.font(.system(size: 19, weight: .semibold)).foregroundStyle(Self.orange.opacity(0.35 + 0.65 * wake))
                    digits(minutes, size.height * (target / 60 == 0 || target / 60 >= 10 ? 0.35 : 0.42))
                }.fixedSize()
            }
        }
    }
}

/// The song's cover on the call, or a note where it has none.
private struct CallCover: View {
    let cover: NSImage?, side: CGFloat
    var body: some View {
        ZStack {
            Color(white: 0.24)
            if let cover {
                Image(nsImage: cover).resizable().interpolation(.high).scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: side * 0.42, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
            }
        }.frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: side * 0.17, style: .continuous))
    }
}

/// An iPhone call: the Dynamic Island opens into it. The picture and the
/// name are the song's cover and artist.
private struct CallArt: View {
    let t: Double, size: CGSize; let caller: MessageCard.Caller
    private func button(_ symbol: String, _ color: Color, _ angle: Double, _ pop: Double) -> some View {
        ZStack { Circle().fill(color); Image(systemName: symbol).font(.system(size: 25, weight: .semibold)).foregroundStyle(.white).rotationEffect(.degrees(angle)) }
            .frame(width: 58, height: 58).scaleEffect(0.4 + 0.6 * pop).opacity(min(1, pop * 1.4))
    }
    var body: some View {
        // The Island's own spring: a little give, then still.
        let x = max(0, t - 0.28), w = 2 * Double.pi / 0.55, z = 0.74, d = w * sqrt(1 - z * z)
        let open = 1 - exp(-z * w * x) * (cos(d * x) + z * w / d * sin(d * x)), inside = spring(t - 0.42, 0.5)
        let ring = (t - 1).truncatingRemainder(dividingBy: 2), shake = t > 1 ? sin(ring * 38) * 13 * exp(-ring * 3.2) : 0
        let small = CGSize(width: 126, height: 36), big = CGSize(width: size.width * 0.90, height: 96)
        let pw = small.width + (big.width - small.width) * open, ph = small.height + (big.height - small.height) * open
        ZStack {
            LinearGradient(colors: [Color(red: 0.20, green: 0.28, blue: 0.44), Color(red: 0.42, green: 0.36, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let cover = caller.cover {
                Image(nsImage: cover).resizable().interpolation(.high).scaledToFill().frame(width: size.width * 1.3, height: size.width * 0.554)
                    .blur(radius: 24).saturation(1.35).brightness(-0.04).offset(x: -6 * t)
                    .frame(width: size.width, height: size.height).clipped()
            }
            ZStack {
                RoundedRectangle(cornerRadius: min(ph / 2, 46), style: .continuous).fill(.black).shadow(color: .black.opacity(0.35 * min(1, open)), radius: 18, y: 8)
                HStack(spacing: 13) {
                    CallCover(cover: caller.cover, side: 64)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("mobile").font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
                        Text(caller.artist).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                    button("phone.down.fill", Color(red: 1, green: 0.23, blue: 0.19), 0, spring(t - 0.5, 0.4))
                    button("phone.fill", Color(red: 0.19, green: 0.82, blue: 0.35), shake, spring(t - 0.58, 0.4))
                }.padding(.leading, 23).padding(.trailing, 19).frame(width: big.width, height: big.height)
                    .scaleEffect(0.86 + 0.14 * inside).blur(radius: 9 * (1 - inside)).opacity(inside)
            }.frame(width: pw, height: ph).clipShape(RoundedRectangle(cornerRadius: min(ph / 2, 46), style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 7)
        }.frame(width: size.width, height: size.height)
    }
}

/// Calendar's tiles: the week slides along to the day.
private struct DayArt: View {
    let t: Double, size: CGSize; let day: Int
    static let days = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
    var body: some View {
        let from: Double = day < 3 ? 6 : 0
        let at = from + (Double(day) - from) * Easing.smoothstep((t - 0.15) / 1.1), w = size.height * 0.62
        ZStack {
            LinearGradient(colors: [Color(red: 0.23, green: 0.20, blue: 0.48), Color(red: 0.55, green: 0.33, blue: 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ForEach(0..<7, id: \.self) { i in
                let off = Double(i) - at, near = max(0, 1 - abs(off))
                VStack(spacing: 0) {
                    Text(Self.days[i]).font(.system(size: w * 0.19, weight: .bold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: w * 0.3).background(Color(red: 0.95, green: 0.27, blue: 0.27))
                    Text("\(8 + i)").font(.system(size: w * 0.52, weight: .medium)).foregroundStyle(.black.opacity(0.88)).frame(maxHeight: .infinity)
                }
                .frame(width: w, height: w).background(.white).clipShape(RoundedRectangle(cornerRadius: w * 0.2, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
                .scaleEffect(0.72 + 0.4 * near).opacity(max(0, 1 - 0.3 * abs(off)) * (0.55 + 0.45 * near)).offset(x: off * w * 1.08)
            }
        }
    }
}
