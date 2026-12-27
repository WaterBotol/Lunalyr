import SwiftUI
import simd

/// Dynamic's path: a verse written along one way through a space with no edges, the view riding along with the word being sung.
/// Its shape turns every line or two: along, down, down a stair, up one, on its end, over a wave, larger with every word, in huge
/// stamps, over an arch, round a wheel. A line is worked out about its own beginning; where it lies from the one before it both
/// lines work out alike (`DynamicLayout.link`).
extension DynamicLayout.Setter {
    typealias Pose = DynamicLayout.Pose
    typealias Key = DynamicLayout.Key

    /// Sets the line on the path. The first letter's foot is at the origin.
    mutating func path() {
        axis = 0
        let screen = room.screen, tall = screen.height * room.share, wide = room.wide.width, form = cue.form, key = DynamicLayout.longest(line)
        var own = Dice("path", cue.run); let face = own.pick([DynamicLayout.Face.block, .block, .heavy, .tall])
        /// An em of a word whose letters are `cap` tall, less where it would be too wide to be read as it goes by.
        func size(_ i: Int, _ cap: Double, most: Double = 0.66) -> Double { let m = measure(items([i], face)); return min(cap / m.up, wide * most / m.wide) }
        func high(_ i: Int, _ size: Double) -> Double { measure(items([i], face)).up * size }
        func across(_ i: Int, _ size: Double) -> Double { measure(items([i], face)).wide * size }
        var mids: [PosterPoint] = [], turns: [Double] = [], look = PosterPoint(0.41, 0.50), hard = false
        let cap = 0.150 * face.fills * tall, star = 1.45

        switch form {
        case .along, .growing:
            var x = 0.0, last = 0.0
            for i in ids {
                let grows = form == .growing, share = n > 1 ? Double(i) / Double(n - 1) : 1, one = grows ? i == n - 1 : i == key
                let em = size(i, grows ? (0.080 + 0.200 * share) * face.fills * tall : one ? cap * star : cap), up = high(i, em), w = across(i, em)
                if i > 0 { x += 0.42 * max(up, last) }
                put(items([i], face, one ? .key : .plain), em, PosterPoint(x, 0), lean: 0, apart: true, foot: true)
                mids.append(PosterPoint(x + w / 2, grows ? -up / 2 : -cap / 2)); x += w; last = up
            }
            page.on = PosterPoint(x + 0.55 * last, 0); page.end = PosterPoint(x, 0)
            if form == .growing { look.y = 0.55 }

        case .descent, .ascent:
            // (A word begins two thirds of the way along the one before, clear of its letters.)
            var x = 0.0, y = 0.0, up = 0.0, end = 0.0
            for i in ids {
                let em = size(i, i == key ? cap * 1.30 : cap), w = across(i, em), tall = high(i, em)
                if i > 0 { y += form == .descent ? tall * 1.10 : -up * 1.10 }
                put(items([i], face, i == key ? .key : .plain), em, PosterPoint(x, y), lean: 0, apart: true, foot: true)
                mids.append(PosterPoint(x + w / 2, y - tall / 2)); end = x + w; x += w * 0.66; up = tall
            }
            page.on = PosterPoint(x, y + (form == .descent ? cap * 1.10 : -up * 1.10)); page.end = PosterPoint(end, y)
            look = PosterPoint(0.42, form == .descent ? 0.47 : 0.54)

        case .down:
            var y = 0.0, most = 0.0
            let sizes = ids.map { size($0, 0.200 * face.fills * tall, most: 0.30) }
            for i in ids { most = max(most, across(i, sizes[i])) }
            for i in ids {
                let up = high(i, sizes[i]), foot = DynamicLayout.Setter.down(type(items([i], face)[0])) * sizes[i]
                if i > 0 { y += up }
                put(items([i], face, i == key ? .key : i % 3 == 2 ? .hollow : .plain), sizes[i], PosterPoint(0, y), lean: 0, apart: true, foot: true)
                mids.append(PosterPoint(most / 2, y - up / 2)); y += foot * 0.8 + 0.030 * tall
            }
            page.on = PosterPoint(0, y + 0.200 * face.fills * tall); page.end = PosterPoint(most, y)
            look = PosterPoint(0.44, 0.50)

        case .upright:
            var y = 0.0, last = 0.0, most = 0.0
            for i in ids {
                let em = size(i, i == key ? cap * 1.35 : cap * 1.05, most: min(0.36, 0.52 * screen.height / wide)), up = high(i, em), w = across(i, em)
                if i > 0 { y += 0.36 * max(up, last) }
                put(items([i], face, i == key ? .key : .plain), em, PosterPoint(0, y), lean: 0, angle: .pi / 2, apart: true)
                mids.append(PosterPoint(0, y + w / 2)); y += w; last = up; most = max(most, up)
            }
            page.on = PosterPoint(0, y + 0.45 * last); page.end = PosterPoint(most, y)
            look = PosterPoint(0.50, 0.38)

        case .swell:
            let ems = ids.map { size($0, $0 == key ? cap * 1.3 : cap) }, ups = ids.map { high($0, ems[$0]) }, long = ids.reduce(0) { $0 + across($1, ems[$1]) + 0.52 * ups[$1] }
            // (Whole waves, so that the next line goes on where this one ends.)
            let waves = max(1, (long / (2 * tall)).rounded()), rise = 0.110 * tall
            var x = 0.0
            for i in ids {
                let w = across(i, ems[i]), u = (x + w / 2) / long * waves * 2 * .pi, slope = -rise * waves * 2 * .pi / long * cos(u)
                let mid = PosterPoint(x + w / 2, -rise * sin(u) - cap / 2)
                put(items([i], face, i == key ? .key : .plain), ems[i], mid, angle: min(0.23, max(-0.23, 0.70 * atan(slope))), apart: true)
                mids.append(PosterPoint(mid.x, -cap / 2 + (mid.y + cap / 2) * 0.45)); x += w + 0.52 * ups[i]
            }
            page.on = PosterPoint(long, 0); page.end = PosterPoint(long, 0)

        case .stamps:
            var y = 0.0, most = 0.0
            let all = ids.map { items([$0], face, $0 % 2 == 0 ? .key : .hollow) }, ems = all.map { let m = measure($0); return min(0.60 * wide / m.wide, 0.34 * face.fills * tall / m.up) }
            for i in ids { most = max(most, measure(all[i]).wide * ems[i]) }
            for i in ids {
                let m = measure(all[i]), up = m.up * ems[i], mid = PosterPoint(most / 2, y + up / 2)
                put(all[i], ems[i], mid, apart: true); mids.append(mid); y += up + m.down * ems[i] + 0.045 * tall
            }
            page.on = PosterPoint(0, y); page.end = PosterPoint(most, y); look = PosterPoint(0.5, 0.5); hard = true

        case .bow:
            // (Its ends no steeper than can be read from side to side.)
            let ems = ids.map { size($0, 0.105 * tall) }, gap = 0.050 * tall, long = ids.reduce(0) { $0 + across($1, ems[$1]) } + gap * Double(n - 1)
            let ends = max(0.3, 1 - min(across(0, ems[0]), across(n - 1, ems[n - 1])) / long), bend = min(100, 84 / ends) * .pi / 180, radius = long / bend, hub = PosterPoint(radius * sin(bend / 2), radius * cos(bend / 2))
            var along = 0.0
            for i in ids {
                let w = across(i, ems[i]), a = (along + w / 2) / radius - bend / 2, mid = hub + PosterPoint(sin(a), -cos(a)) * radius; along += w + gap
                put(items([i], face, i == key ? .key : .plain), ems[i], mid, angle: a, apart: true); mids.append(mid)
            }
            page.on = PosterPoint(2 * hub.x + 0.20 * tall, 0); page.end = PosterPoint(2 * hub.x, 0); look = PosterPoint(0.5, 0.46)

        default:
            // A wheel: the view stands, and the wheel turns until the word being sung is at its top.
            var radius = 0.26 * tall
            let caps = 0.105 * tall, each = ids.map { across($0, size($0, caps)) }, long = each.reduce(0, +) + 0.045 * tall * Double(n), share = min(1, 0.82 * 2 * .pi * 0.40 * tall / long)
            radius = max(radius, long * share / (0.82 * 2 * .pi))
            // (All of it lies beyond where the line begins.)
            let hub = PosterPoint(radius + 0.16 * tall, radius)
            var along = -each[0] * share / 2
            for i in ids {
                let a = (along + each[i] * share / 2) / radius; along += (each[i] + 0.045 * tall) * share
                put(items([i], face, i == key ? .key : .plain), size(i, caps) * share, hub + PosterPoint(sin(a), -cos(a)) * radius, angle: a, apart: true); mids.append(hub); turns.append(-a)
            }
            page.hub = hub; page.round = turns.map { -$0 }
            page.on = PosterPoint(hub.x + radius + 0.10 * wide, radius); page.end = page.on; look = PosterPoint(0.5, 0.54)
        }

        page.on = mirrored(page.on); page.end = mirrored(page.end)
        // (The words of a path come on as those of any verse do, each from its own side. They only faded in here, and the owner saw
        // it, 28 Dec 2026.)
        page.entrance = cue.entrance.flatMap { DynamicLayout.entrances(.verse).contains($0) ? $0 : nil } ?? .fade
        let seen = PosterPoint(screen.minX + screen.width * (right ? 1 - look.x : look.x), screen.minY + screen.height * look.y)
        page.keys = ids.map { i in
            let next = i + 1 < n ? words[i + 1].start - words[i].start : 0.6, takes = hard ? 0.19 : min(0.62, max(0.28, 0.80 * next))
            return Key(at: words[i].start - 0.10, takes: takes, pose: Pose(centre: mirrored(mids[i]), seen: seen, turn: turns.isEmpty ? 0 : turns[i]))
        }
    }

    // MARK: Close to the words of a page

    /// How the words come on, and whether the view is close on them.
    mutating func stage() {
        page.entrance = cue.entrance ?? dice.pick(DynamicLayout.entrances(part))
        // (Letters that hang into one another do not come one by one; words timed as one do not rush at each other.)
        if [.ripple, .cascade].contains(page.entrance), right || page.cuts.contains(where: { $0.pictured }) { page.entrance = .fade }
        if page.entrance == .collide, page.blocks.count < 2 || !line.timed { page.entrance = .zoom }
        guard cue.close, line.timed, n >= 4, !page.form.isTitle, let first = page.cuts.first(where: { $0.word.id == 0 }) else { return }
        let most = page.blocks.reduce(CGSize.zero) { CGSize(width: max($0.width, $1.frame.width), height: max($0.height, $1.frame.height)) }
        let zoom = min(1.6, 0.80 * room.wide.width / max(1, most.width), 0.62 * room.screen.height / max(1, most.height))
        guard zoom >= 1.3 else { return }
        let wanted: DynamicLayout.Shot
        switch page.form {
        case .arc, .wave, .spiral, .fan, .zigzag, .climb, .stair, .corner, .frame, .ring: wanted = dice.chance(0.25) ? .open : .words
        case .stack, .column, .caps, .pyramid, .diamond, .tilt, .ransom, .quote, .typewriter, .flow, .sandwich, .grid: wanted = dice.chance(0.34) ? .open : .crane
        case .centre, .diagonal, .echo, .mirror: wanted = dice.chance(0.5) ? .open : .dolly
        default: wanted = dice.pick([.words, .open, .dolly])
        }
        let screen = room.screen, middle = PosterPoint(screen.midX, area.midY), frame = page.frame, on = words.map(\.start)
        // (Where each word is: the first letter of an initial is not one of them.)
        let mids = ids.map { i in page.cuts.last { $0.word.id == i }?.mid ?? first.mid }
        func keys(_ shot: DynamicLayout.Shot) -> [Key] {
            func close(_ p: PosterPoint) -> Pose { shot == .crane ? Pose(centre: PosterPoint(frame.midX, p.y), seen: PosterPoint(min(max(frame.midX, screen.midX - 0.16 * screen.width), screen.midX + 0.16 * screen.width), middle.y), zoom: zoom) : Pose(centre: p, seen: middle, zoom: zoom) }
            // (All of the first row is seen where the view opens from there: it goes nowhere else for the words of it.)
            var keys = [Key(at: -.infinity, takes: 0.01, pose: close(shot == .open || shot == .crane ? page.blocks[first.block].mid : mids[0]))]
            switch shot {
            case .open: keys.append(Key(at: on[0], takes: min(3.2, max(1.4, 0.70 * (line.end - on[0]))), pose: DynamicLayout.home(area), soft: true))
            case .dolly: keys.append(Key(at: on[0] - 0.3, takes: max(1.2, 0.82 * (line.end - on[0])), pose: close(mids[n - 1]), soft: true))
            default:
                var now = mids[0]
                for i in ids.dropFirst() where shot == .words || abs(mids[i].y - now.y) > 0.02 * screen.height {
                    let next = i + 1 < n ? on[i + 1] - on[i] : 0.6, takes = min(0.62, max(0.28, 0.85 * next))
                    // (Words that stand along the edges of the screen would be left cut in two: all of it is seen with the last.)
                    if i == n - 1, [.frame, .ring].contains(page.form) { keys.append(Key(at: on[i] - 0.10, takes: 0.62, pose: DynamicLayout.home(area), soft: true)); break }
                    keys.append(Key(at: on[i] - 0.10, takes: takes, pose: close(mids[i]), soft: true)); now = mids[i]
                    // (On a word that is held it drifts on.)
                    if i + 1 < n, next > 1.1 { keys.append(Key(at: on[i] - 0.10 + takes, takes: next - takes, pose: close(mids[i] + PosterPoint(0.022, 0.012) * screen.height), soft: true)) }
                }
            }
            return keys
        }
        /// Whether every word is on the screen as it is sung.
        func sees(_ keys: [Key]) -> Bool {
            page.cuts.allSatisfy { cut in
                (page.form == .initial && cut.block == 0) || [(0.12, 0.62), (0.28, 0.94)].allSatisfy { late, least in
                    guard let box = DynamicLayout.view(keys, cut.word.start + late).map({ cut.frame.applying($0.transform) }) else { return false }
                    let part = box.intersection(screen); return !part.isNull && part.width * part.height >= least * box.width * box.height
                }
            }
        }
        // (The one this line would have; where that loses a word, another; where all do, the page is seen from where it stands.)
        for shot in [wanted, .words, .crane] { let all = keys(shot); if sees(all) { page.shot = shot; page.keys = all; page.zoom = zoom; return } }
    }
}
