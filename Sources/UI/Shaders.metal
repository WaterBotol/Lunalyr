#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

// ------------------------------------------------- Text messages' top edge
/// One pass of a blur that deepens with height, as under an iPhone app's
/// header: none `zone` points down from `top`, `radius` at the top itself.
/// `axis` is (1, 0) and then (0, 1); the second pass also fades the last
/// `fade` points out (0 on the first, for no fade).
[[ stitchable ]] half4 wlThreadEdge(float2 position, SwiftUI::Layer layer,
                                    float top, float zone, float fade, float radius, float2 axis) {
    float y = position.y - top;
    if (y >= zone) { return layer.sample(position); }
    if (fade > 0 && y <= 0) { return half4(0); }
    float up = saturate(1 - y / zone);
    float sigma = radius * pow(up, 1.5);
    half4 sum = layer.sample(position);
    if (sigma > 0.15) {
        float total = 1;
        for (int i = 1; i <= 12; i++) {
            float at = float(i) * 0.21;                 // out to 2.5 sigma
            float weight = exp(-0.5 * at * at);
            sum += half(weight) * (layer.sample(position + axis * at * sigma)
                                   + layer.sample(position - axis * at * sigma));
            total += 2 * weight;
        }
        sum /= half(total);
    }
    return fade > 0 ? sum * half(smoothstep(0.0, fade, y)) : sum;
}

// MARK: - Book layout

static float wlBookHash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float wlBookNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3 - 2 * f);
    return mix(mix(wlBookHash(i), wlBookHash(i + float2(1, 0)), u.x),
               mix(wlBookHash(i + float2(0, 1)), wlBookHash(i + float2(1, 1)), u.x), u.y);
}

static float wlBookFbm(float2 p) {
    float sum = 0, amplitude = 0.5;
    for (int i = 0; i < 4; i++) {
        sum += amplitude * wlBookNoise(p);
        p = p * 2.03 + 17.1;
        amplitude *= 0.5;
    }
    return sum;
}

/// One of the pictures of the paper there are in `layers` (Tools/book-paper.swift),
/// by its place there, mirrored from tile to tile so no seam shows.
static float wlBookLayer(texture2d<half> layers, float2 uv, float2 place) {
    constexpr sampler plain(address::clamp_to_edge, filter::linear);
    float2 at = 1.0 - abs(2.0 * fract(uv * 0.5) - 1.0), edge = 1.0 / float2(layers.get_width(), layers.get_height());
    return float(layers.sample(plain, (clamp(at, edge, 1.0 - edge) + place) * 0.5).r) - 0.5;
}

/// The Book layout's paper, as a page of a printed book looks close up:
/// the cloudy formation of the pulp, fine fibres lying every which way, a
/// tooth and the odd speck. `origin` is where the
/// page's own origin is, `scale` its points to an em, so the texture
/// travels with the page. `layers` has the scan it is made from, the same out
/// of focus, and the clouds; `tiles`, how many ems across the scan and the
/// clouds are.
[[ stitchable ]] half4 wlBookPaper(float2 position, half4 color, float2 origin, float scale, float4 turn, float2 move, float4 lean, float4 lens, float2 motion,
                                   texture2d<half> layers, float2 tiles, float strength) {
    // Where on the sheet this is, the sheet being moved about on the stage
    // and leaning back from the camera just as its type does
    // (`wlBookSheetAt`): on a flat sheet the paper went by at one pace and
    // the lines at another.
    float2 on = float2(turn.x * position.x + turn.z * position.y, turn.y * position.x + turn.w * position.y) + move;
    float away = on.y - lean.x, flat = away / max(0.05, lean.w + away * lean.z);
    on = float2(lean.y + (on.x - lean.y) * max(0.2, 1.0 - flat * lean.z), lean.x + flat);
    float wide = float(max(1u, layers.get_width())), high = float(max(1u, layers.get_height()));
    float2 p = (on - origin) / max(scale, 1.0) * float2(1.0, wide / high), uv = p / tiles.x;
    // Formation: soft clouds at two sizes, broader than one scan.
    float clouds = wlBookLayer(layers, p / tiles.y, float2(1, 1)) / 0.6;
    // The tooth, fibres and specks of a real sheet: a scan of paper, its
    // grain stretched about mid-grey.
    float grain = wlBookLayer(layers, uv, float2(0, 0));
    // Out of focus with the type (`lens`: the line in focus, the sharp band
    // about it, how fast it softens and the most it does, in points), and
    // with the camera going by.
    float soft = min(lens.w, max(0.0, abs(position.y - lens.x) - lens.y) * lens.z), smear = 0.5 * length(motion), both = max(soft, smear);
    if (both > 0.4) {
        // How wide that is on the scan, between the two there are of it so.
        float radius = soft / max(scale, 1.0) / tiles.x * wide * 0.5, some = wlBookLayer(layers, uv, float2(1, 0));
        float blurred = radius < 4.0 ? mix(grain, some, radius / 4.0) : mix(some, wlBookLayer(layers, uv, float2(0, 1)), saturate((radius - 4.0) / 8.0));
        if (smear > 0.4) {
            // Smeared along, from the softer of them: it needs few steps.
            float2 step = motion / max(scale, 1.0) / tiles.x * float2(1.0, wide / high) / 7.0;
            float sum = some;
            for (int i = 1; i <= 3; i++) { sum += wlBookLayer(layers, uv + step * float(i), float2(1, 0)) + wlBookLayer(layers, uv - step * float(i), float2(1, 0)); }
            blurred = mix(blurred, sum / 7.0, saturate(smear / max(soft, 1.0)));
        }
        // (A little of its tooth is left, as a photograph has.)
        grain = mix(grain, blurred, 0.88 * smoothstep(0.4, 3.0, both));
    }
    float shade = 1.0 + clouds * 0.055 + grain * strength;
    return half4(half3(color.rgb) * half(shade), color.a);
}

/// A highlighter's stroke: `corner` the ems at the view's corner, `scale`
/// points an em; `run` where the stroke is (from, to, top, bottom, in ems);
/// `hand` its seed, whether the pen has lifted, where its ink is dry up to,
/// and how much ink. Outside it nothing. The ink is a dye: twice as much of
/// it takes the light out twice (`pow`).
[[ stitchable ]] half4 wlBookInk(float2 position, float2 corner, float scale, float4 run, float4 hand, half4 ink,
                                 texture2d<half> scan, float tile) {
    float2 p = corner + position / max(scale, 1.0);
    constexpr sampler mirror(address::mirrored_repeat, filter::linear);
    float2 size = float2(max(1.0, float(scan.get_width())), max(1.0, float(scan.get_height())));
    float grain = (float(scan.sample(mirror, p / float2(tile, tile * size.y / size.x)).r) - 0.5) * 2.0;
    float seed = hand.x, u = p.x - run.x, high = run.w - run.z;
    // The hand: a slow rise and fall, a little unsteadiness, and the ink
    // creeping along the paper's fibres at the rim.
    float sway = (wlBookNoise(float2(u * 0.17 + seed, seed)) - 0.5) * 0.10 + (wlBookNoise(float2(u * 0.9 + seed, 7.0)) - 0.5) * 0.035;
    float creep = (wlBookNoise(p * 23.0) - 0.5) * 0.012 + grain * 0.009;
    float top = run.z + sway + (wlBookNoise(float2(u * 1.7, seed + 3.0)) - 0.5) * 0.03 + creep;
    float low = run.w + sway + (wlBookNoise(float2(u * 1.5, seed + 9.0)) - 0.5) * 0.03 - creep;
    // The chisel tip, cut at a slant, comes down and lifts at an angle.
    float across = clamp((p.y - top) / max(low - top, 0.001), 0.0, 1.0);
    float slant = min(0.17, high * 0.18);
    float from = run.x + slant * (1.0 - across) + creep, to = run.y - slant * across - creep;
    float2 middle = float2((from + to) / 2.0, (top + low) / 2.0), half2size = float2(max(0.01, (to - from) / 2.0), (low - top) / 2.0);
    float round = min(0.055, min(half2size.x, half2size.y));
    float2 away = abs(p - middle) - half2size + round;
    float inside = round - length(max(away, 0.0)) - min(max(away.x, away.y), 0.0);
    float soft = 0.010 + 0.6 / max(scale, 1.0);
    float cover = smoothstep(-soft, soft, inside);
    if (cover <= 0.0) { return half4(0); }
    // The felt's fibres: long fine streaks along the stroke, a few of them dry.
    float lane = (p.y - sway - run.z) / max(high, 0.05);
    float streak = wlBookNoise(float2(u * 0.35 + seed, lane * 30.0 + seed)) * 0.6 + wlBookNoise(float2(u * 0.8 - seed, lane * 71.0)) * 0.4;
    float amount = 1.0 + (streak - 0.5) * 0.36;
    amount -= 0.22 * smoothstep(0.70, 0.88, wlBookNoise(float2(u * 0.55 + seed * 2.0, lane * 19.0 + 4.0)));
    // The hand's pressure, and where it slows.
    amount += (wlBookNoise(float2(u * 0.6 + seed, 21.0)) - 0.5) * 0.30;
    // Pooled along the rim, where it came down, and where it lifted.
    amount += 0.42 * exp(-max(inside, 0.0) / 0.022);
    amount += 0.50 * exp(-max(p.x - from, 0.0) / 0.07) + hand.y * 0.42 * exp(-max(to - p.x, 0.0) / 0.06);
    // Wet behind the pen.
    amount += 0.38 * smoothstep(hand.z, max(run.y, hand.z + 0.001), p.x) * (1.0 - hand.y * 0.4);
    // In the paper's hollows there is more, on its tooth less.
    amount *= 1.0 - clamp(grain, -1.0, 1.0) * 0.34;
    half3 through = pow(max(ink.rgb, half3(0.02)), half3(half(max(0.0, amount) * hand.w)));
    return half4(through * half(cover), half(cover));
}

/// Fire taking a line of type: how far (ems) inside what it has reached a
/// place is, below nothing where it has not come yet. `p` is in ems from the
/// line's own start, y from its baseline. It catches at a point in every
/// `shape.y` ems, each at its own moment of `time` (0...1, all of it by 1)
/// and height, and spreads raggedly from there (`shape`: raggedness, how
/// far apart, how uneven in time).
static float wlBookFire(float2 p, float time, float seed, float4 shape) {
    float apart = shape.y;
    // Licks of flame: the edge is pulled about, coarse and fine.
    float2 pull = float2(wlBookFbm(p * 2.7 + seed), wlBookFbm(p * 2.7 + seed + 41.0)) - 0.5;
    float2 at = p + pull * 0.75 * shape.x;
    float torn = ((wlBookFbm(p * 6.5 + seed * 1.3) - 0.5) * 0.42 + (wlBookNoise(p * 21.0 + seed) - 0.5) * 0.12) * shape.x;
    float cell = floor(at.x / apart), reached = -9.0;
    for (int i = -3; i <= 3; i++) {
        float2 key = float2(cell + float(i), seed);
        float2 spot = float2((cell + float(i) + 0.1 + 0.8 * wlBookHash(key)) * apart, -0.72 + 0.82 * wlBookHash(key + 17.0));
        float late = shape.z * wlBookHash(key + 53.0);
        float grown = clamp((time - late) / (1.0 - late), 0.0, 1.0);
        if (grown <= 0.0) { continue; }
        // Slow to take, then quick.
        float far = (apart + 1.25) * grown * (0.35 + 0.65 * grown);
        reached = max(reached, far - length((at - spot) * float2(1.0, 0.92)));
    }
    return time <= 0.0 ? -9.0 : time >= 1.0 ? 9.0 : reached - torn - 0.03;
}

/// The colour of ink (premultiplied) `s` ems inside its burning edge: white
/// hot at the very edge, through orange and a deep red to the ink itself.
/// `burn`: how strong, how wide.
static half4 wlBookEmber(half4 ink, float s, float4 burn) {
    float in = s / burn.y;
    half3 fire = mix(half3(1.0, 0.70, 0.22), half3(1.0, 0.36, 0.04), half(smoothstep(0.0, 0.45, in)));
    fire = mix(fire, half3(0.42, 0.07, 0.02), half(smoothstep(0.45, 1.3, in)));
    half hot = half(clamp(burn.x, 0.0, 1.0) * (1.0 - smoothstep(0.7, 2.0, in)));
    return half4(mix(ink.rgb, fire * ink.a, hot), ink.a);
}

/// A word's letters, burning in or out: `state` how far, whether it is
/// coming, its seed, and the face's ascent.
[[ stitchable ]] half4 wlBookBurn(float2 position, half4 colour, float scale, float4 state, float4 shape, float4 burn) {
    if (colour.a <= 0.0h) { return colour; }
    float2 p = position / max(scale, 1.0) - float2(0.0, state.w);
    float s = wlBookFire(p, state.x, state.z, shape);
    if (state.y < 0.5) { s = -s; }
    float fine = max(0.010, 0.7 / max(scale, 1.0));
    return wlBookEmber(colour, s, burn) * half(smoothstep(-fine, fine, s));
}

/// The paper beside a burning word, scorched (`BookBurn.scorch`; none as it
/// is set).
[[ stitchable ]] half4 wlBookScorch(float2 position, float2 corner, float scale, float2 word, float4 state, float4 shape, float4 burn) {
    float2 p = corner + position / max(scale, 1.0) - float2(0.0, state.w);
    float s = wlBookFire(p, state.x, state.z, shape);
    float across = max(word.x - p.x, p.x - word.x - word.y), down = abs(p.y + 0.28) - 0.5;
    float near = (1.0 - smoothstep(0.0, 0.3, across)) * (1.0 - smoothstep(0.0, 0.26, down));
    near *= smoothstep(0.0, 0.16, state.x) * (1.0 - smoothstep(0.78, 1.0, state.x));
    return half4(0.36h, 0.19h, 0.07h, 1.0h) * half(near * burn.z * exp(-pow(s / 0.12, 2.0)));
}

/// The page's words fading out for the song's introduction (or, `coming`,
/// back in after it), taken by fire as a lyric's words are: `leading` ems
/// from line to line, `scale` points an em.
[[ stitchable ]] half4 wlBookVeil(float2 position, half4 colour, float2 origin, float scale, float leading,
                                  float since, float spread, float soak, float coming, float4 shape, float4 burn) {
    if (colour.a <= 0.006h) { return colour; }
    float2 p = (position - origin) / max(scale, 1.0);
    // Its line, from the foot of the one above to its own.
    float row = floor(p.y / leading - 0.3) + 1.0;
    // Every place on the page catches within `spread`, and is gone `soak`
    // after: lines and stretches of them earlier and later.
    float when = spread * wlBookNoise(float2(p.x * 0.23 + row * 7.3, row * 3.1));
    float time = clamp((since - when) / soak, 0.0, 1.0);
    float s = wlBookFire(float2(p.x, p.y - row * leading), time, fmod(abs(row) * 5.77, 211.0), shape);
    if (coming < 0.5) { s = -s; }
    float fine = max(0.010, 0.7 / max(scale, 1.0));
    return wlBookEmber(colour, s, burn) * half(smoothstep(-fine, fine, s));
}

/// Fire taking something as wide as it is high (a picture, a border, a line
/// of the introduction): as `wlBookFire`, but catching at points all over.
static float wlBookBlaze(float2 p, float time, float seed, float4 shape) {
    const float apart = 1.1;
    float2 pull = float2(wlBookFbm(p * 2.7 + seed), wlBookFbm(p * 2.7 + seed + 41.0)) - 0.5;
    float2 at = p + pull * 0.75 * shape.x;
    float torn = ((wlBookFbm(p * 6.5 + seed * 1.3) - 0.5) * 0.42 + (wlBookNoise(p * 21.0 + seed) - 0.5) * 0.12) * shape.x;
    float2 cell = floor(at / apart);
    float reached = -9.0;
    for (int j = -2; j <= 2; j++) {
        for (int i = -2; i <= 2; i++) {
            float2 own = cell + float2(float(i), float(j)), key = own + seed;
            float late = shape.z * wlBookHash(key + 53.0);
            float grown = clamp((time - late) / (1.0 - late), 0.0, 1.0);
            if (grown <= 0.0) { continue; }
            float2 spot = (own + 0.15 + 0.7 * float2(wlBookHash(key), wlBookHash(key + 17.0))) * apart;
            float far = (apart + 0.95) * grown * (0.35 + 0.65 * grown);
            reached = max(reached, far - length(at - spot));
        }
    }
    return time <= 0.0 ? -9.0 : time >= 1.0 ? 9.0 : reached - torn - 0.03;
}

/// A part of the song's introduction burning onto the page, or off it.
/// `run`: seconds since it began, within how many every place catches, how
/// many each then takes, and whether it is coming.
[[ stitchable ]] half4 wlBookLeaf(float2 position, half4 colour, float scale, float4 run, float seed, float4 shape, float4 burn) {
    if (colour.a <= 0.006h) { return colour; }
    float2 p = position / max(scale, 1.0);
    float when = run.y * wlBookNoise(p * 0.31 + seed);
    float s = wlBookBlaze(p, clamp((run.x - when) / run.z, 0.0, 1.0), seed, shape);
    if (run.w < 0.5) { s = -s; }
    float fine = max(0.010, 0.7 / max(scale, 1.0));
    return wlBookEmber(colour, s, burn) * half(smoothstep(-fine, fine, s));
}

/// The Book layout's lens: the depth of field, each pixel gathering a disc
/// whose radius grows with the distance from `focusY` past `band` (`far`
/// points a point above, `near` below, at most `softest`), weighted to its
/// middle as a soft lens draws it; and `motion` (points), the smear of the
/// camera's travel while the shutter is open. The taps are turned per
/// pixel by interleaved gradient noise, which spreads their gaps evenly
/// rather than as grain.
///
/// The camera is in it too: `back` and `shift.xy` undo its zoom, sway and
/// turn, and `lean` (the height in focus, the middle across, the lean's sine
/// over the camera's distance, its cosine) the page's leaning back. Type in
/// focus is taken from the sheet sharply (`shift.z`, a pixel in points).
/// Each line leans as one (`rows`: the page's top and the way from line to
/// line), so its letters stand straight: leant point by point, those at the
/// sides of the page slanted like italics.
static float2 wlBookSheetAt(float2 p, float4 back, float2 shift, float4 lean, float2 rows) {
    float2 q = float2(back.x * p.x + back.z * p.y, back.y * p.x + back.w * p.y) + shift;
    float away = q.y - lean.x;
    float flat = away / max(0.05, lean.w + away * lean.z);
    float line = rows.x + (floor((lean.x + flat - rows.x) / rows.y - 0.3) + 1.0) * rows.y - lean.x;
    float small = max(0.2, 1.0 - line * lean.z);
    return float2(lean.y + (q.x - lean.y) * small, lean.x + line + (away - line * lean.w / small) * small);
}

/// The sheet between its pixels by Catmull-Rom, in nine reads: plain
/// averaging softened small type.
static half4 wlBookSharp(SwiftUI::Layer layer, float2 at, float pixel) {
    float2 p = at / pixel, middle = floor(p - 0.5) + 0.5, f = p - middle;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    float2 w12 = w1 + w2;
    float2 where[3] = { middle - 1.0, middle + w2 / w12, middle + 2.0 };
    float2 much[3] = { w0, w12, w3 };
    half4 sum = half4(0);
    for (int y = 0; y < 3; y++) {
        for (int x = 0; x < 3; x++) {
            sum += layer.sample(float2(where[x].x, where[y].y) * pixel) * half(much[x].x * much[y].y);
        }
    }
    half a = clamp(sum.a, 0.0h, 1.0h);
    return half4(clamp(sum.rgb, half3(0), half3(a)), a);
}

/// The lens's samples over its disc, a sunflower's seeds (√(i + ½) out, a
/// golden angle on each time).
/// How many times as finely `wlBookSettle` has a long smear as the lens.
constant float wlBookFill = 5.0;
constant float2 wlBookSeeds[48] = {
    float2(0.7071, 0.0000), float2(-0.9031, 0.8273), float2(0.1382, -1.5751), float2(1.1383, 1.4847), float2(-2.0889, -0.3695), float2(1.9788, -1.2587),
    float2(-0.6619, 2.4621), float2(-1.2622, -2.4304), float2(2.7386, 1.0001), float2(-2.8490, 1.1760), float2(1.3734, -2.9349), float2(1.0149, 3.2357),
    float2(-3.0590, -1.7727), float2(3.5885, -0.7889), float2(-2.1900, 3.1151), float2(-0.5059, -3.9044), float2(3.1060, 2.6178), float2(-4.1797, 0.1728),
    float2(3.0488, -3.0340), float2(-0.2040, 4.4112), float2(-2.9009, -3.4763), float2(4.5954, 0.6183), float2(-3.8937, 2.7091), float2(1.0640, -4.7295),
    float2(2.4609, 4.2946), float2(-4.8109, -1.5348), float2(4.6731, -2.1591), float2(-2.0245, 4.8375), float2(-1.8068, -5.0235), float2(4.8078, 2.5268),
    float2(-5.3403, 1.4077), float2(3.0354, -4.7208), float2(0.9656, 5.6185), float2(-4.5761, -3.5440), float2(5.8536, -0.4850), float2(-4.0461, 4.3737),
    float2(0.0295, -6.0415), float2(4.1144, 4.5356), float2(-6.1784, -0.5726), float2(5.0063, -3.7996), float2(-1.1390, 6.2612), float2(-3.4311, -5.4523),
    float2(6.2874, 1.7231), float2(-5.8679, 3.0113), float2(2.3189, -6.2548), float2(2.5433, 6.2475), float2(-6.1621, -2.9203), float2(6.5861, -2.0306)
};

/// What goes by while the shutter is open (`MixSeamPose.smear`): the same type at even steps along the way it goes, those
/// in the middle the most, each pixel's a little off its neighbour's, so that a long smear is a smear and not a row of copies.
[[ stitchable ]] half4 wlWhip(float2 position, SwiftUI::Layer layer, float2 motion) {
    const int taps = int(clamp(length(motion) / 7.0, 8.0, 36.0));
    const float each = 1.0 / float(taps), off = fract(52.9829189 * fract(dot(floor(position), float2(0.06711056, 0.00583715))));
    half4 sum = half4(0); float weights = 0.0;
    for (int i = 0; i < taps; i++) { float x = (float(i) + off) * each - 0.5, w = 1.0 - 1.6 * x * x; sum += layer.sample(position + x * motion) * half(w); weights += w; }
    return sum / half(weights);
}


[[ stitchable ]] half4 wlBookLens(float2 position, SwiftUI::Layer layer,
                                  float focusY, float band, float far, float near, float softest, float2 motion,
                                  float4 back, float3 shift, float4 lean, float2 rows, float2 stage) {
    // (The sheet is larger than the stage, for the lens to reach into.)
    if (any(position < -1.0) || any(position > stage + 1.0)) { return half4(0); }
    float distance = position.y - focusY;
    float beyond = max(0.0, abs(distance) - band);
    float radius = min(softest, beyond * (distance < 0 ? far : near));
    float smear = length(motion);
    if (radius < 0.35 && smear < 0.75) {
        return wlBookSharp(layer, wlBookSheetAt(position, back, shift.xy, lean, rows), shift.z);
    }
    // As many samples as the disc or the smear needs and no more, and as
    // little sum for each as there can be: this is most of what Book asks
    // of the graphics chip.
    // (`wlBookSettle` then has nine pixels' together.) Of a long smear it
    // takes every fifth, and `wlBookSettle` those between.
    float along = 0.3 * smear / shift.z;
    const bool fills = along > 8.0;
    const int taps = int(clamp(max(6.0 + 0.25 * radius / shift.z, fills ? along / wlBookFill : along), 8.0, 48.0));
    float turn = 6.2831853 * fract(52.9829189 * fract(dot(floor(position), float2(0.06711056, 0.00583715))));
    float c, si = sincos(turn, c);
    float each = 1.0 / float(taps), out = radius * sqrt(each);
    float2 across = float2(c, -si) * out, down = float2(si, c) * out;
    // Where the pixel is on the leant page; round about it the lean is
    // taken as even, but for each line's own size (`wlBookSheetAt`).
    float2 q = float2(back.x * position.x + back.z * position.y, back.y * position.x + back.w * position.y) + shift.xy - float2(lean.y, lean.x);
    float under = 1.0 / max(0.05, lean.w + q.y * lean.z), flat = q.y * under, slope = lean.w * under * under;
    float top = rows.x - lean.x, less = 1.0 / rows.y, rest = 1.0 - lean.w;
    if (fills) {
        // Evenly along the travel, but not in order: from the middle of the
        // disc to its edge they are from all of it.
        half4 all = half4(0);
        const int stride = taps % 5 != 0 ? 5 : taps % 7 != 0 ? 7 : 11;
        int place = taps / 2;
        for (int i = 0; i < taps; i++) {
            float2 off = float2(dot(across, wlBookSeeds[i]), dot(down, wlBookSeeds[i])) + ((float(place) + 0.5) * each - 0.5) * motion;
            off = float2(back.x * off.x + back.z * off.y, back.y * off.x + back.w * off.y);
            float line = top + (floor((flat + off.y * slope - top) * less - 0.3) + 1.0) * rows.y, small = 1.0 - line * lean.z;
            all += layer.sample(float2(lean.y + (q.x + off.x) * small, lean.x + (q.y + off.y) * small + line * rest));
            place = (place + stride) % taps;
        }
        return all / half(taps);
    }
    float w = exp(-0.8 * each), fade = w * w, weights = 0.0;
    half4 sum = half4(0);
    for (int i = 0; i < taps; i++) {
        float2 seed = wlBookSeeds[i];
        // Along the travel at even steps, the same for every pixel: a
        // per-pixel scatter here left moving type in scratchy stripes.
        float2 off = float2(dot(across, seed), dot(down, seed)) + (fract(float(i) * 0.6180340) - 0.5) * motion;
        off = float2(back.x * off.x + back.z * off.y, back.y * off.x + back.w * off.y);
        float line = top + (floor((flat + off.y * slope - top) * less - 0.3) + 1.0) * rows.y;
        float small = 1.0 - line * lean.z;
        sum += layer.sample(float2(lean.y + (q.x + off.x) * small, lean.x + (q.y + off.y) * small + line * rest)) * half(w);
        weights += w;
        w *= fade;
    }
    return sum / half(weights);
}

/// The lens's last step: every pixel out of focus with the eight about it.
/// The lens turns its samples differently in each pixel of a block of three
/// by three (interleaved gradient noise), so that nine together have the
/// disc nine times as finely sampled: the grain it left in the blur goes,
/// and the blur is as wide as it was. What is in focus is left alone.
[[ stitchable ]] half4 wlBookSettle(float2 position, SwiftUI::Layer layer, float focusY, float band, float far, float near,
                                    float softest, float2 motion, float pixel) {
    float smear = length(motion), along = 0.3 * smear / pixel;
    float distance = position.y - focusY;
    float radius = min(softest, max(0.0, abs(distance) - band) * (distance < 0 ? far : near));
    float much = smoothstep(1.2, 4.0, max(radius / pixel, along));
    half4 own = layer.sample(position);
    if (much <= 0.0) { return own; }
    // Three pixels each way, alike, in four reads: half way between two
    // of them, and on the third.
    const float2 at = float2(-0.5, 1.0) * pixel;
    if (along > 8.0) {
        // Between the samples the lens took along a smear, too: one at each
        // fifth of the way from one to the next.
        float2 gap = motion / float(int(clamp(max(6.0 + 0.25 * radius / pixel, along / wlBookFill), 8.0, 48.0))) / wlBookFill;
        half4 sum = layer.sample(position);
        sum += layer.sample(position - 2.0 * gap + at.xx) + layer.sample(position - gap + at.yx) + layer.sample(position + gap + at.xy) + layer.sample(position + 2.0 * gap + at.xx);
        return mix(own, sum / 5.0h, half(much));
    }
    const half2 weight = half2(2.0h / 3.0h, 1.0h / 3.0h);
    half4 all = (layer.sample(position + at.xx) * weight.x + layer.sample(position + at.yx) * weight.y) * weight.x
        + (layer.sample(position + at.xy) * weight.x + layer.sample(position + at.yy) * weight.y) * weight.y;
    return mix(own, all, half(much));
}

/// A value from `count` along a length (`u` 0...1), smoothly between them.
static float wlRibbonAt(device const float *values, int count, float u) {
    float x = clamp(u, 0.0, 1.0) * float(count - 1);
    int i = clamp(int(x), 0, count - 2);
    float f = x - float(i);
    float a = values[max(i - 1, 0)], b = values[i], c = values[i + 1], d = values[min(i + 2, count - 1)];
    return b + 0.5 * f * (c - a + f * (2.0 * a - 5.0 * b + 4.0 * c - d + f * (3.0 * (b - c) + d - a)));
}

/// How far `p` is from the thread from `ends.xy` to `ends.zw`, which hangs
/// `bow` to the side half way down (it is as good as upright).
static float wlBookThreadAway(float2 p, float4 ends, float bow) {
    float high = max(ends.w - ends.y, 1.0), t = clamp((p.y - ends.y) / high, 0.0, 1.0), middle = (ends.x + ends.z) * 0.5 + bow;
    float x = mix(mix(ends.x, middle, t), mix(middle, ends.z, t), t), slope = 2.0 * mix(middle - ends.x, ends.z - middle, t) / high;
    float past = p.y - ends.y - high * t;
    return length(float2((p.x - x) / sqrt(1.0 + slope * slope), past));
}

/// The thread of Book's tag, plain linen, lit along one side, and its thin
/// shadow on the page beside it. `set`: its bow, points to one of the tag's own
/// (`BookTag.scale`), and a pixel in points.
[[ stitchable ]] half4 wlBookThread(float2 position, float4 ends, float3 set) {
    float scale = set.y, pixel = set.z, light = 1.0;
    float shade = wlBookThreadAway(position - float2(5.0, 7.0) * scale, ends, set.x);
    // (How wide, and how dark, each pass of the shadow is.)
    const float2 passes[3] = { float2(7.0, 0.05), float2(4.6, 0.09), float2(2.6, 0.13) };
    for (int i = 0; i < 3; i++) { light *= 1.0 - passes[i].y * saturate((0.5 * passes[i].x * scale - shade) / pixel + 0.5); }
    float body = saturate((1.15 * scale - wlBookThreadAway(position, ends, set.x)) / pixel + 0.5);
    float lit = saturate((0.55 * scale - wlBookThreadAway(position + float2(0.35 * scale, 0.0), ends, set.x)) / pixel + 0.5);
    half4 drawn = half4(0, 0, 0, half(1.0 - light));
    drawn = mix(drawn, half4(0.42h, 0.36h, 0.29h, 1.0h), half(body));
    return mix(drawn, half4(0.74h, 0.67h, 0.56h, 1.0h), half(lit));
}

/// The shadow of Book's tag on the page: `size` the view's, `reach` half
/// the tag's, `corners` the radii of its top and its foot, `cast` where it
/// falls (points) and how much softer than hanging still. Three together: the
/// long soft one, its core, and the dark right under the card's edge; each
/// longer and softer to the foot, which hangs further off the page.
[[ stitchable ]] half4 wlBookTagShadow(float2 position, float2 size, float2 reach, float2 corners, float3 cast) {
    float2 from = position - size / 2.0;
    float down = clamp(0.5 + 0.5 * from.y / reach.y, 0.0, 1.2), dark = 1.0;
    // How far each falls and softens, against `cast`; and its strength.
    const float3 casts[3] = { float3(1.45, 34.0, 0.24), float3(0.80, 15.0, 0.27), float3(0.16, 4.0, 0.30) };
    for (int i = 0; i < 3; i++) {
        float hangs = i == 2 ? 1.0 : 0.45 + 0.75 * down, soft = casts[i].y * hangs * cast.z;
        float2 q = from - cast.xy * casts[i].x * hangs;
        float round = q.y < 0.0 ? corners.x : corners.y;
        float2 d = abs(q) - reach + round;
        float away = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - round;
        float t = clamp(0.5 - away / (2.0 * soft), 0.0, 1.0);
        dark *= 1.0 - casts[i].z * t * t * (3.0 - 2.0 * t);
    }
    return half4(0, 0, 0, half(1.0 - dark));
}
