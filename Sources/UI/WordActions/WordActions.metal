#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Action words whose ink behaves as a material does (`LivelyMaterial`).
// Each works on the word's own picture: nothing is drawn beside it that is
// not the word itself burning, freezing, running or breaking.
//
// `box` the view's bounds (the word with `more.y` points round it), `a` the
// type size in points, seconds since the onset, the strength (0...1) and
// whether the word is ink on paper (Book: the picture is multiplied into the
// page, so nothing can be lighter than it), `k` what each one moves by, all
// worked out in Swift. `more` a seed, the margin, and 1 for right to left.

static float waHash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
static float2 waHash2(float2 p) {
    float3 q = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}
static float waNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(waHash(i), waHash(i + float2(1, 0)), f.x), mix(waHash(i + float2(0, 1)), waHash(i + float2(1, 1)), f.x), f.y);
}
static float waFbm(float2 p) {
    float sum = 0.0, much = 0.5;
    for (int i = 0; i < 4; i++) {
        sum += much * waNoise(p);
        p = float2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y) * 2.03 + 17.3;
        much *= 0.5;
    }
    return sum / 0.9375;
}
/// Which way the edge of the letter faces here, none in its middle: from how
/// the ink thins away within `reach` points.
static float2 waSlope(SwiftUI::Layer layer, float2 p, float reach) {
    float2 slope = float2(0);
    for (int i = 0; i < 8; i++) {
        float2 way = float2(cos(float(i) * 0.785398), sin(float(i) * 0.785398));
        slope -= way * float(layer.sample(p + way * reach * 0.5).a + layer.sample(p + way * reach).a);
    }
    return clamp(slope * 0.30, -1.0, 1.0);
}
/// The ink round a place, softened over `reach` points.
static half4 waSoft(SwiftUI::Layer layer, float2 p, float reach) {
    half4 sum = layer.sample(p);
    for (int i = 0; i < 28; i++) {
        float angle = float(i) * 2.39996, r = sqrt((float(i) + 0.5) / 28.0) * reach;
        sum += layer.sample(p + float2(cos(angle), sin(angle)) * r);
    }
    return sum / 29.0h;
}
/// The word's own rectangle in the view.
static float4 waWord(float4 box, float margin) { return float4(box.xy + margin, box.xy + box.zw - margin); }

/// Fade: the word goes out of focus and thins to a breath of itself, its
/// start first, drifting a little, and gathers again. `k.x` how far gone.
[[ stitchable ]] half4 wlActFade(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, seed = more.x;
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    float along = (p.x - word.x) / max(1.0, word.z - word.x);
    if (more.z > 0.5) { along = 1.0 - along; }
    float when = 0.55 * along + 0.35 * waNoise(u * 0.9 + seed);
    float q = smoothstep(0.0, 1.0, (k.x * 1.8 - when) / 0.9);
    if (q <= 0.0) { return layer.sample(p); }
    float2 flow = float2(waNoise(u * 0.8 + float2(seed, a.y * 0.3)), waNoise(u * 0.8 + float2(40.0, seed - a.y * 0.3))) - 0.5;
    float2 from = p - em * (float2(0.10, -0.12) * q + flow * 0.30 * q);
    return waSoft(layer, from, em * (a.w > 0.5 ? 0.075 : 0.15) * q) * half(mix(1.0, a.w > 0.5 ? 0.24 : 0.17, q));
}

/// How far the fire has got at a place, below nothing where it has not come:
/// it climbs from the foot, quicker in some places than others. (ems)
static float waFire(float2 u, float high, float reach, float seed) {
    float up = 1.0 - u.y / high;
    return reach * 1.9 - up * 0.95 - waFbm(u * 2.3 + seed) * 0.8 - (waNoise(u * 9.0 + seed) - 0.5) * 0.10;
}

/// What iron looks like at a heat: black red, through orange, to white.
static half3 waHeat(float h) {
    half3 c = mix(half3(0.30, 0.035, 0.02), half3(0.80, 0.11, 0.02), half(smoothstep(0.0, 0.30, h)));
    c = mix(c, half3(1.0, 0.42, 0.07), half(smoothstep(0.25, 0.58, h)));
    c = mix(c, half3(1.0, 0.78, 0.38), half(smoothstep(0.52, 0.82, h)));
    return mix(c, half3(1.0, 0.97, 0.88), half(smoothstep(0.78, 1.0, h)));
}

/// Burn. On paper a thin line of fire climbs the letters and leaves them
/// coals, the glow in their cracks, cooling until they are ink again. Where
/// the letters are light they are iron in a fire: heat comes up through them
/// from the foot, white to orange to red, moving, and dies away. `k.x` how far it has climbed, `k.y` how alight it all still is.
[[ stitchable ]] half4 wlActBurn(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, A = a.z, seed = more.x;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float high = (word.w - word.y) / em;
    float2 u = (p - word.xy) / em;
    // The air over it bends what is seen through it, very little.
    float heat = k.y * A * smoothstep(0.0, 0.5, k.x);
    float2 air = float2(waNoise(float2(u.x * 5.0, u.y * 4.0 + t * 2.6)), waNoise(float2(u.x * 5.0 + 30.0, u.y * 4.0 + t * 2.4))) - 0.5;
    half4 ink = layer.sample(p + air * em * 0.022 * heat);
    if (ink.a <= 0.0h) { return ink; }
    float s = waFire(u, high, k.x, seed);
    if (s <= 0.0) { return ink; }
    if (!paper) {
        // Hottest just behind where it has reached and at the foot, in the draught.
        float draught = waNoise(float2(u.x * 1.1 - t * 0.35 + seed, u.y * 0.9 + t * 0.95)) * 0.7 + waNoise(float2(u.x * 2.3 + t * 0.2, u.y * 1.8 + t * 1.5 + seed)) * 0.3;
        float h = 0.12 + 0.62 * exp(-s * 1.9) + 0.52 * draught + 0.16 * (u.y / high - 0.5);
        h = clamp(h * (0.45 + 0.55 * k.y), 0.0, 1.0);
        half into = half(smoothstep(0.0, 0.30, s) * smoothstep(0.0, 0.55, k.y) * min(1.0, A * 1.5));
        return half4(mix(ink.rgb, waHeat(h) * ink.a, into), ink.a);
    }
    // Cracks: where two folds of noise meet, a fine net of them.
    float2 w = u * 5.2 + (float2(waFbm(u * 4.0 + seed), waFbm(u * 4.0 + seed + 9.0)) - 0.5) * 1.6;
    float net = 1.0 - abs(2.0 * waNoise(w + seed) - 1.0), fine = 1.0 - abs(2.0 * waNoise(w * 2.3 + 40.0) - 1.0);
    float crack = pow(net, 5.0) + 0.45 * pow(fine, 6.0);
    // Breathed on, here and there; and cooling as it goes on.
    float breath = smoothstep(0.25, 0.75, waNoise(float2(u.x * 1.3 + t * 0.9, u.y * 1.6 - t * 0.7 + seed)));
    float glow = clamp(crack * (0.35 + 0.9 * breath) + 0.16 * breath + 0.7 * exp(-s * 3.2), 0.0, 1.0);
    half3 cold = half3(0.15, 0.09, 0.07);
    half3 coal = mix(cold, half3(0.80, 0.17, 0.02), half(smoothstep(0.05, 0.45, glow)));
    coal = mix(coal, half3(1.0, 0.50, 0.11), half(smoothstep(0.40, 0.85, glow)));
    // The line of fire itself.
    half3 burning = mix(half3(1.0, 0.58, 0.16), coal, half(smoothstep(0.02, 0.13, s)));
    half much = half(k.y * min(1.0, A * 1.5) * smoothstep(0.0, 0.025, s));
    return half4(mix(ink.rgb, burning * ink.a, much), ink.a);
}

/// Freeze: ice takes the letters from the first to the last, smooth and a
/// little cloudy, and a fine fur of frost grows on them and off their edges.
/// (There were facets with white seams, and thick needles: the owner, 24 Dec
/// 2026, did not "like the cracks", and the fuzz was not "fine enough".)
/// `k.x` how far it has spread, `k.y` how much of it is left.
[[ stitchable ]] half4 wlActFrost(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, seed = more.x;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    float along = (p.x - word.x) / max(1.0, word.z - word.x);
    if (more.z > 0.5) { along = 1.0 - along; }
    float set = smoothstep(0.0, 0.34, k.x * 1.85 - along - 0.40 * waFbm(u * 2.2 + seed)) * k.y;
    half4 ink = layer.sample(p);
    if (set <= 0.001) { return ink; }
    half4 out = ink;
    // How deep inside the letter this is: frost lies thickest at its edges.
    if (ink.a > 0.0h) {
        float inside = 0.0;
        for (int i = 0; i < 20; i++) {
            float angle = float(i) * 2.39996 + 6.2832 * waHash(floor(p)), r = sqrt((float(i) + 0.5) / 20.0) * 0.085 * em;
            inside += float(layer.sample(p + float2(cos(angle), sin(angle)) * r).a);
        }
        inside /= 20.0;
        float cloud = waFbm(u * float2(2.6, 3.4) + seed), grain = waNoise(p * 1.7 + seed) * 0.6 + waNoise(p * 0.8 + 31.0) * 0.4;
        float rime = clamp((1.0 - inside) * 1.7, 0.0, 1.0);
        float white = clamp(0.20 + 0.42 * cloud + 0.60 * rime + 0.22 * (grain - 0.5) + 0.18 * (1.0 - u.y), 0.0, 1.0);
        half cover = half(set * A);
        if (paper) {
            half3 cold = mix(half3(0.17, 0.30, 0.45), half3(0.50, 0.66, 0.79), half(white));
            out = mix(ink, half4(cold * ink.a, ink.a), cover);
        } else {
            half3 ice = mix(half3(0.42, 0.66, 0.86), half3(0.95, 0.985, 1.0), half(smoothstep(0.05, 0.95, white)));
            out = mix(ink, half4(ice * ink.a, ink.a), cover);
        }
    }
    // The fur: hairs about a point wide, leaning every way off the edge.
    if (out.a < 0.99h) {
        float lanes = clamp(em / 1.15, 34.0, 150.0), grown = 0.0;
        for (int i = 0; i < 16; i++) {
            float angle = (float(i) + 0.37) * 0.392699;
            float2 way = float2(cos(angle), sin(angle));
            float across = dot(u, float2(-way.y, way.x)) * lanes, lane = floor(across), mid = abs(across - lane - 0.5) * 2.0;
            float h = waHash(float2(lane, float(i) * 7.0 + seed));
            float length_ = (0.014 + 0.070 * h * h * h + 0.026 * waNoise(u * 5.0 + seed)) * set * A;
            float near = float(layer.sample(p - way * length_ * 0.45 * em).a), far = float(layer.sample(p - way * length_ * em).a);
            // Thick at the root and nothing at the tip.
            float hair = near * (1.0 - smoothstep(0.35, 1.0, mid)) + (1.0 - near) * far * 0.55 * (1.0 - smoothstep(0.10, 0.80, mid));
            grown += hair * step(0.42, waHash(float2(lane + 5.0, float(i))));
        }
        half hoar = half((1.0 - exp(-grown * 0.72)) * set);
        half3 white = paper ? half3(0.45, 0.60, 0.72) : half3(0.93, 0.975, 1.0);
        half much = hoar * (paper ? 0.50h : 0.80h);
        out = out + half4(white * much, much) * (1.0h - out.a);
    }
    return out;
}

/// Bleed: the ink lets go of its letters and soaks out round them, as red in
/// wet paper: along the fibres, thin, its outer edge a little darker where it
/// dries. `k.x` how far it has turned, `k.y` how far it reaches (ems), `k.z`
/// how much of it is left.
[[ stitchable ]] half4 wlActBleed(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, seed = more.x;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    half4 ink = layer.sample(p);
    float turned = smoothstep(0.0, 0.45, k.x * 1.7 - waFbm(u * 1.4 + seed)) * k.z * min(1.0, A * 1.6);
    // Which way the paper draws it, and how readily.
    float2 draw = (float2(waFbm(u * 2.2 + seed), waFbm(u * 2.2 + seed + 31.0)) - 0.5) * 1.5
        + (float2(waFbm(u * 7.0 + seed), waFbm(u * 7.0 + seed + 13.0)) - 0.5) * 0.55;
    float reach = k.y;
    float near = 0.0;
    if (reach > 0.004) {
        float2 from = p + draw * reach * em * 0.85 - float2(0.0, 0.10) * reach * em;
        for (int i = 0; i < 28; i++) {
            float angle = float(i) * 2.39996, r = sqrt((float(i) + 0.5) / 28.0);
            near += float(layer.sample(from + float2(cos(angle), sin(angle)) * r * reach * em).a) * (1.25 - 0.5 * r);
        }
        near /= 28.0;
    }
    // On paper it stops at an edge; in the dark, as in water, it only thins.
    float wet = paper ? smoothstep(0.03, 0.17, near) : near * 1.9, tide = paper ? wet * (1.0 - smoothstep(0.17, 0.34, near)) : 0.0;
    half3 red = paper ? half3(0.70, 0.07, 0.10) : half3(0.72, 0.04, 0.09), deep = paper ? half3(0.42, 0.01, 0.05) : half3(0.86, 0.09, 0.14);
    half4 out = half4(mix(ink.rgb, deep * ink.a, half(turned)), ink.a);
    float grain = 0.86 + 0.28 * (waNoise(u * 30.0) - 0.5);
    half stain = half((wet * (0.20 + 0.42 * smoothstep(0.1, 0.75, near)) + 0.13 * tide) * grain * k.z * min(1.0, A * 1.6) * smoothstep(0.0, 0.2, k.x));
    return out + half4(red * stain, stain) * (1.0h - out.a);
}

/// Dark: the light goes off the word, a soft edge of shadow crossing it, and
/// comes back. `k.x` where the edge is (0 the leading side, 1 the far one),
/// `k.y` how dark, `k.z` 1 with dark letters.
[[ stitchable ]] half4 wlActDark(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float4 word = waWord(box, more.y);
    float along = (p.x - word.x) / max(1.0, word.z - word.x) + 0.12 * (p.y - word.y) / max(1.0, word.w - word.y);
    if (more.z > 0.5) { along = 1.0 - along; }
    half4 ink = layer.sample(p);
    float gone = smoothstep(0.0, 0.42, k.x - along) * k.y;
    // The last of the light catches the letters' rims.
    float rim = clamp(float(ink.a - layer.sample(p + float2(0.05, -0.035) * a.x).a), 0.0, 1.0);
    // (Dusk, not night: the word is still read against a dark wallpaper.)
    half3 night = ink.rgb * half3(0.36, 0.39, 0.50) + half3(0.42, 0.47, 0.60) * half(rim * 0.45) * ink.a;
    if (k.z > 0.5) { return ink * half(1.0 - 0.8 * gone); }
    return half4(mix(ink.rgb, night, half(gone)), ink.a * half(1.0 - 0.08 * gone));
}

/// Break: the word snaps across in two places, clean and jagged as a plate
/// does, and its pieces come away from each other, tip and hang there, and
/// are set together again. `k.x` how far apart, `k.y` how far they have
/// dropped, `k.z` how far down the cracks have run.
static float waCrack(float y, float at, float seed) {
    // Straight runs between turns, leaning: a break, not a wave.
    float lean = (waHash(float2(seed, 7.0)) - 0.5) * 0.55, d = y * 2.3 + seed, i = floor(d), f = d - i;
    float zig = mix(waHash(float2(i, seed)), waHash(float2(i + 1.0, seed)), f) - 0.5;
    float e = y * 13.0 + seed, n = floor(e);
    float chip = mix(waHash(float2(n, seed + 3.0)), waHash(float2(n + 1.0, seed + 3.0)), e - n) - 0.5;
    return at + lean * (y - 0.6) + zig * 0.26 + chip * 0.012;
}
[[ stitchable ]] half4 wlActShatter(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, seed = more.x;
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    float one = size.x * (0.27 + 0.13 * waHash(float2(seed, 1.0))), two = size.x * (0.62 + 0.13 * waHash(float2(seed, 2.0)));
    float open = k.x * A;
    half4 out = half4(0);
    for (int i = 0; i < 3; i++) {
        float side = float(i) - 1.0;
        float2 luck = waHash2(float2(seed + float(i) * 3.0, 5.0)) - 0.5;
        float from = i == 0 ? 0.0 : i == 1 ? one : two, to = i == 0 ? one : i == 1 ? two : size.x;
        float2 mid = float2((from + to) / 2.0, size.y * 0.6);
        float2 move = float2(side * 0.17 + luck.x * 0.05, i == 1 ? 0.10 : -0.05 + luck.y * 0.10) * open + float2(0.0, k.y * A * (i == 1 ? 0.55 : 0.26));
        float turn = (side * 0.15 + (i == 1 ? (luck.x < 0.0 ? -0.10 : 0.10) : luck.y * 0.08)) * open;
        float2 q = u - mid - move;
        float c = cos(turn), sn = sin(turn);
        q = mid + float2(c * q.x + sn * q.y, -sn * q.x + c * q.y);
        // Each side of a crack is its own piece's; a hair is lost between.
        float left = q.x - waCrack(q.y, one, seed), right = q.x - waCrack(q.y, two, seed + 11.0);
        float run = 0.018 * smoothstep(0.0, 0.25, k.z * (size.y + 0.4) - q.y) * min(1.0, k.z * 3.0) * min(1.0, A * 1.6);
        float inside = i == 0 ? -left : i == 1 ? min(left, -right) : right;
        float soft = 0.6 / em;
        half cover = half(smoothstep(-soft, soft, inside - run));
        if (cover <= 0.0h) { continue; }
        half4 ink = layer.sample(word.xy + q * em) * cover;
        out = ink + out * (1.0h - ink.a);
    }
    // Before it is struck the three meet exactly.
    return mix(layer.sample(p), out, half(smoothstep(0.0, 0.06, k.z)));
}

/// Cut: one clean slice, a little off the level, and the top slides along
/// it. `k.x` how far (ems), `k.y` how far through the blade is, `k.z` 0...1
/// for the hair of light between.
[[ stitchable ]] half4 wlActCut(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, seed = more.x, side = more.z > 0.5 ? -1.0 : 1.0;
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    // Through the middle of the small letters, falling a little as it goes.
    float lean = side * min(0.16, 0.20 / max(1.0, size.x));
    float2 mid = float2(size.x * 0.5, size.y * (0.54 + 0.05 * (waHash(float2(seed, 4.0)) - 0.5)));
    float2 way = normalize(float2(1.0, lean)), off = float2(-way.y, way.x);
    float gap = (0.016 * k.y + 0.030 * k.z) * min(1.0, A * 1.6);
    float2 slide = way * side * k.x * A - off * gap;
    float soft = 0.55 / em;
    // Behind the blade only.
    float along = side > 0.0 ? u.x / size.x : 1.0 - u.x / size.x;
    float done = smoothstep(0.0, 0.10, k.y * 1.12 - clamp(along, 0.0, 1.0));
    float2 top = u - slide;
    float over = dot(top - mid, off), under = dot(u - mid, off);
    half4 upper = layer.sample(word.xy + top * em) * half(smoothstep(soft, -soft, over));
    half4 lower = layer.sample(p) * half(smoothstep(-soft, soft, under - gap * 0.5));
    half4 out = upper + lower * (1.0h - upper.a);
    return mix(layer.sample(p), out, half(done));
}

/// Tear: it is ripped along its length, from the first letter to the last:
/// the two halves curl away from each other behind the rip, their edges
/// ragged, with the ink gone from the torn fibre. `k.x` how far along,
/// `k.y` how wide it hangs open, `k.z` whether the edge shows.
static float waRip(float x, float seed) {
    return (waNoise(float2(x * 1.3 + seed, 2.0)) - 0.5) * 0.30 + (waNoise(float2(x * 5.0 + seed, 9.0)) - 0.5) * 0.10
        + (waNoise(float2(x * 21.0 + seed, 5.0)) - 0.5) * 0.034;
}
[[ stitchable ]] half4 wlActTear(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, seed = more.x;
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    bool back = more.z > 0.5;
    float x = back ? size.x - u.x : u.x;
    float reach = k.x * (size.x + 0.9), mid = size.y * 0.55;
    // Widest where it began, shut where the rip has got to.
    float behind = max(0.0, reach - x) / (size.x + 0.9);
    float open = 0.27 * A * k.y * pow(behind, 1.35) * (1.0 + 0.25 * size.x / (size.x + 1.5));
    half4 out = half4(0);
    float soft = 0.55 / em;
    for (int i = 0; i < 2; i++) {
        float way = i == 0 ? -1.0 : 1.0;
        // Each half bends away, and a little back along itself.
        float2 q = u - float2((back ? 1.0 : -1.0) * 0.10 * open, way * open);
        float rip = mid + waRip(q.x, seed), past = (q.y - rip) * way;
        // The fibre: a pale ragged margin on the lower half, a hair on the upper.
        float torn = (i == 0 ? 0.016 : 0.050) * (0.45 + 1.1 * waNoise(float2(q.x * 15.0 + seed, 31.0))) * k.z * smoothstep(0.0, 0.16, behind) * min(1.0, A * 1.6);
        half cover = half(smoothstep(-soft, soft, past));
        half inked = half(mix(0.22, 1.0, smoothstep(torn - 0.012, torn + 0.012, past + 0.0001)));
        if (torn < 0.0005) { inked = 1.0h; }
        half4 ink = layer.sample(word.xy + q * em) * cover * inked;
        out = ink + out * (1.0h - ink.a);
    }
    return mix(layer.sample(p), out, half(smoothstep(0.0, 0.05, behind) * smoothstep(0.0, 0.05, k.y)));
}

/// Slow: as slow motion looks: it goes, and where it has just been is still
/// there, fainter and fainter. `k` how far off its place it is now, and was.
[[ stitchable ]] half4 wlActSlow(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, side = more.z > 0.5 ? -1.0 : 1.0;
    float2 way = float2(side * 0.92, -0.52) * em;
    half4 out = half4(0);
    // (All in one place, they are one word: laid over it, they thickened its edges.)
    half apart = half(smoothstep(0.0, 0.03, max(max(k.x, k.y), max(k.z, k.w))));
    // Between the moments kept there are others: no steps to be counted.
    for (int i = 9; i >= 0; i--) {
        float f = float(i) / 3.0, g = f - floor(f);
        int n = int(floor(f));
        float at = n >= 3 ? k.w : mix(n == 0 ? k.x : n == 1 ? k.y : k.z, n == 0 ? k.y : n == 1 ? k.z : k.w, g);
        half much = i == 0 ? 1.0h : apart * half(0.20 * pow(0.80, float(i - 1)));
        half4 ink = layer.sample(p - way * at) * much;
        out = ink + out * (1.0h - ink.a);
    }
    return out;
}

/// Melt: the letters go soft as warm wax: they slump, their corners round
/// off, their feet run together, and they set again. `k.x` how soft.
[[ stitchable ]] half4 wlActMelt(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, seed = more.x, soft = k.x;
    if (soft <= 0.0005) { return layer.sample(p); }
    float4 word = waWord(box, more.y);
    float high = (word.w - word.y) / em;
    float2 u = (p - word.xy) / em;
    float x = u.x + (waNoise(float2(u.x * 1.2 + seed, u.y * 0.9)) - 0.5) * 0.16 * soft * smoothstep(0.25, 0.85, u.y / high);
    // Broad, heavy runs, never thin ones.
    float run = smoothstep(0.35, 0.95, waNoise(float2(x * 2.3 + seed, 1.0)));
    float sag = soft * (0.07 + 0.36 * run), foot = high * 0.80;
    float y = u.y;
    for (int i = 0; i < 6; i++) {
        float down = clamp((y - high * 0.18) / (foot - high * 0.18), 0.0, 1.0);
        y = u.y - sag * down * down * down - 0.05 * soft;
    }
    // Rounded as surface tension has it: softened, then drawn to an edge again.
    float2 at = word.xy + float2(x, y) * em;
    bool paper = a.w > 0.5;
    float round = (paper ? 0.035 : 0.075) * soft * em;
    half4 ink = waSoft(layer, at, round);
    float edge = mix(0.5, 0.10, smoothstep(0.0, 0.35, soft));
    half cover = half(smoothstep((paper ? 0.38 : 0.46) - edge, (paper ? 0.38 : 0.46) + edge, float(ink.a)));
    half4 plain = layer.sample(at);
    half4 shaped = ink.a > 0.001h ? ink / ink.a * cover : half4(0);
    return mix(plain, shaped, half(smoothstep(0.0, 0.12, soft)));
}

/// Sink: water closes over the word; under it the letters waver, drift down
/// and grow dim. `k.x` how high it stands (0 at the foot, 1 over the top),
/// `k.y` how far the word has drifted down (ems).
[[ stitchable ]] half4 wlActSink(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, A = a.z;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float high = (word.w - word.y) / em;
    float2 u = (p - word.xy) / em;
    float swell = 0.030 * sin(u.x * 2.6 - t * 3.1) + 0.018 * sin(u.x * 5.7 + t * 4.3);
    float surface = mix(high + 0.12, -0.10, k.x) + swell * smoothstep(0.0, 0.08, k.x);
    float deep = u.y - surface;
    float2 drift = float2(0.0, k.y);
    if (deep <= 0.0) { return layer.sample(p - drift * em); }
    // Seen through a moving surface: everything shifts, more the deeper it is.
    float slide = (sin(u.y * 8.0 + t * 4.2) * 0.5 + sin(u.y * 15.0 - t * 5.3 + u.x * 2.0) * 0.28 + (waNoise(float2(u.x * 2.0 + t * 0.8, u.y * 5.0 - t * 1.4)) - 0.5) * 1.1);
    float bend = A * (0.022 + 0.045 * smoothstep(0.0, 0.8, deep));
    float2 off = float2(slide * bend + 0.02 * A, (waNoise(float2(u.x * 4.0 - t, u.y * 3.0)) - 0.5) * bend * 1.4);
    float2 from = p - (drift - off) * em;
    float blur = em * 0.022 * A * smoothstep(0.1, 1.1, deep);
    half4 sum = layer.sample(from) * 2.0h;
    sum += layer.sample(from + float2(blur, blur)) + layer.sample(from + float2(-blur, blur));
    sum += layer.sample(from + float2(blur, -blur)) + layer.sample(from - float2(blur, blur));
    sum /= 6.0h;
    // The light that reaches it, moving in nets.
    float net = 1.0 - abs(2.0 * waNoise(float2(u.x * 2.3 + t * 0.55, u.y * 2.9 - t * 0.4)) - 1.0);
    net *= 1.0 - abs(2.0 * waNoise(float2(u.x * 2.9 - t * 0.45, u.y * 2.1 + t * 0.5) + 20.0) - 1.0);
    float light = mix(0.80, 0.40, smoothstep(0.0, high * 1.1, deep));
    half3 sea = paper ? half3(0.12, 0.30, 0.42) : half3(0.42, 0.74, 0.92);
    half much = half(smoothstep(0.0, 0.06, deep) * min(1.0, A * 1.2));
    half4 under = half4(mix(sum.rgb, sea * sum.a, 0.55h) * half(paper ? 1.0 : 0.80 + 0.75 * pow(net, 3.0)), sum.a);
    under.rgb = min(under.rgb, half3(under.a));
    return mix(sum, under * half(light), much);
}

/// Moonlight: the room's light goes and the moon's comes: the word pale and
/// cold in it, its long soft shadow swinging across the page as the moon goes
/// over. `k.x`, `k.y` the way to the moon, `k.z` how much light, `k.w` how
/// long the shadow.
[[ stitchable ]] half4 wlActMoon(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z;
    bool paper = a.w > 0.5;
    half4 ink = layer.sample(p);
    float4 word = waWord(box, more.y);
    float lit = k.z * min(1.0, A * 1.4);
    float2 way = k.xy;
    half4 out = ink;
    if (ink.a > 0.0h) {
        // Its light falls off across the word, from the side it is on.
        float along = dot((p - (word.xy + word.zw) / 2.0) / max(1.0, word.z - word.x), float2(way.x, 0.0));
        half fall = half(clamp(0.80 + 0.42 * along, 0.0, 1.0));
        half3 pale = paper ? mix(half3(0.16, 0.20, 0.32), half3(0.36, 0.43, 0.58), fall) : half3(0.74, 0.83, 1.0) * fall;
        out.rgb = mix(ink.rgb, pale * ink.a, half(lit));
    }
    if (ink.a < 0.99h) {
        float shade = 0.0, jitter = waHash(p);
        for (int i = 0; i < 26; i++) {
            float d = (float(i) + jitter) / 26.0;
            // Softer the further it falls.
            float2 side = float2(-way.y, way.x) * (waHash(p + float(i) * 1.7) - 0.5) * 0.20 * d;
            shade += float(layer.sample(p + (way * d * 1.05 * k.w + side) * em).a) * (1.0 - d);
        }
        shade = 1.0 - exp(-shade * 0.30);
        half dark = half(shade * lit * (paper ? 0.40 : 0.60));
        half3 night = paper ? half3(0.20, 0.24, 0.40) : half3(0.01, 0.015, 0.05);
        out = out + half4(night * dark, dark) * (1.0h - out.a);
    }
    return out;
}

/// Rush: what an open shutter catches of a word going past. `k.x` how far
/// it went while open (ems), `k.y` how far it leans into it.
[[ stitchable ]] half4 wlActRush(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x;
    float4 word = waWord(box, more.y);
    float up = (word.w - p.y) / em;
    float lean = k.y * up;
    float2 at = p - float2(lean * em, 0.0);
    if (abs(k.x) < 0.004) { return layer.sample(at); }
    half4 sum = half4(0);
    float weights = 0.0, jitter = waHash(p) - 0.5;
    for (int i = 0; i < 24; i++) {
        // Sharpest where it is now, thinning back along the way it came.
        float d = (float(i) + 0.5 + jitter * 0.8) / 24.0, w = (1.0 - d) * (1.0 - d) + 0.12;
        sum += layer.sample(at + float2(d * k.x * em, 0.0)) * half(w);
        weights += w;
    }
    half4 blurred = sum / half(weights);
    half4 sharp = layer.sample(at);
    // The word itself stays readable in it.
    half keep = half(1.0 - 0.62 * smoothstep(0.02, 0.45, abs(k.x)));
    return max(blurred, sharp * keep);
}

/// Glitch: a picture that slips: for a moment at a time a few bands of it are
/// out of place, clean across, and one of them held from a moment ago.
/// `k.x` this moment's number, `k.y` how much of it is lost.
[[ stitchable ]] half4 wlActGlitch(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, step = k.x, seed = more.x;
    float4 word = waWord(box, more.y);
    if (k.y <= 0.0) { return layer.sample(p); }
    float high = (word.w - word.y) / em, y = (p.y - word.y) / em;
    // Cut afresh each moment, in four to six bands of uneven height.
    float bands = 4.0 + floor(3.0 * waHash(float2(step, seed))), at = y / high * bands;
    float cut = floor(at + 0.55 * (waHash(float2(floor(at), step + seed)) - 0.5));
    float luck = waHash(float2(cut, step * 1.7 + seed));
    float slip = 0.0;
    if (luck < k.y * 0.75) { slip = (waHash(float2(cut + 9.0, step + seed)) - 0.5) * 1.0 * A * k.y; }
    // Whole pixels of a coarse screen, so it is cut, never blurred.
    slip = floor(slip * 18.0 + 0.5) / 18.0;
    float2 from = p - float2(slip * em, 0.0);
    if (luck < k.y * 0.18) { from.y -= (waHash(float2(cut, step + 4.0)) - 0.5) * 0.5 * A * em; }
    return layer.sample(from);
}

/// Shine: the word turned in the light: it goes quiet, and a soft band of
/// light passes along its letters. `k.x` where the light is (0 before the
/// word, 1 past it), `k.y` how quiet the rest is, `k.z` where a second, fainter
/// one is.
[[ stitchable ]] half4 wlActShine(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    half4 ink = layer.sample(p);
    float em = a.x, A = min(1.0, a.z * 1.4);
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float wide = (word.z - word.x) / em, x = (p.x - word.x) / em + (p.y - word.y) / em * 0.34;
    if (more.z > 0.5) { x = wide - (p.x - word.x) / em + (p.y - word.y) / em * 0.34; }
    float half_ = 0.42 + 0.10 * wide;
    float first = (x - mix(-half_ * 1.6, wide + half_ * 1.8, k.x)) / half_, second = (x - mix(-half_ * 1.6, wide + half_ * 1.8, k.z)) / (half_ * 0.6);
    // Brightest just behind its leading edge, as a reflection is.
    float light = exp(-first * first * 2.6) + 0.55 * exp(-second * second * 2.6);
    float edge = ink.a > 0.0h ? length(waSlope(layer, p, em * 0.04)) : 0.0;
    light = clamp(light * (0.86 + 0.5 * edge), 0.0, 1.0);
    if (paper) {
        // Foil: dark, and as bright as the page where it catches it.
        half v = half(light * 0.86 * k.y * A);
        half3 foil = mix(ink.rgb / max(ink.a, 0.01h), half3(0.93, 0.90, 0.84), v);
        return half4(foil * ink.a, ink.a) * (1.0h - v * 0.25h);
    }
    float quiet = mix(1.0, 0.64 + 0.36 * light, k.y * A);
    half4 out = ink * half(quiet);
    // And a little of it spills round the letters where it is brightest.
    float spill = pow(clamp(exp(-first * first * 3.4), 0.0, 1.0), 2.0) * k.y * A;
    if (spill > 0.02) {
        half4 near = waSoft(layer, p, em * 0.16);
        out += near * half(0.30 * spill) * (1.0h - out.a);
    }
    return out;
}

/// Rain. Light letters lie in a puddle: each drop that lands sends rings out
/// through them, and they bend as the rings go by. Ink on a page is rained
/// on: where a drop lands the ink runs, and dries with an edge.
/// `k.x` how wet it all is.
[[ stitchable ]] half4 wlActRain(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, seed = more.x, wet = k.x;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    half4 plain = layer.sample(p);
    if (wet <= 0.001) { return plain; }
    if (paper) {
        float in = 0.0, tide = 0.0;
        for (int i = 0; i < 9; i++) {
            float2 luck = waHash2(float2(float(i) * 3.1, seed));
            float age = t - 0.02 - 0.15 * float(i);
            if (age <= 0.0) { continue; }
            float2 at = float2((fract(float(i) * 0.618 + luck.x * 0.2)) * size.x, size.y * (0.30 + 0.48 * luck.y));
            float2 d = u - at;
            float r = (0.15 + 0.16 * luck.x) * (1.0 - exp(-age * 6.0));
            float rim = r * (1.0 + 0.30 * (waFbm(u * 5.0 + float(i) * 7.0) - 0.5)) - length(d);
            in = max(in, smoothstep(0.0, 0.035, rim));
            tide = max(tide, smoothstep(-0.008, 0.004, rim) * (1.0 - smoothstep(0.004, 0.035, rim)));
        }
        in *= wet; tide *= wet;
        half4 run = waSoft(layer, p + float2(0.0, -0.02) * em * in, em * 0.085 * in + 0.01);
        half4 ink = mix(plain, run * 0.92h, half(in));
        half damp = half(0.07 * in + 0.13 * tide);
        return ink + half4(half3(0.34, 0.36, 0.42) * damp, damp) * (1.0h - ink.a);
    }
    // Rings from each drop, one after another, wider and weaker as they go.
    float2 bend = float2(0);
    float shade = 0.0;
    for (int i = 0; i < 12; i++) {
        float2 luck = waHash2(float2(float(i) * 3.1, seed));
        float age = t - 0.04 - 0.19 * float(i);
        if (age <= 0.0) { continue; }
        float2 at = float2(fract(float(i) * 0.618 + luck.x * 0.25) * size.x, size.y * (0.22 + 0.56 * luck.y));
        float2 d = u - at;
        float l = max(0.001, length(d)), front = age * 0.95;
        float behind = front - l;
        float ring = smoothstep(-0.05, 0.05, behind) * exp(-max(0.0, behind) * 5.0);
        float high = ring * sin(behind * 30.0) * exp(-age * 1.7) * min(1.0, age * 9.0);
        bend += d / l * high;
        shade += high;
    }
    half4 out = layer.sample(p + bend * em * 0.085 * wet);
    out.rgb *= half(1.0 - 0.34 * wet * clamp(shade, -0.4, 1.0));
    return out;
}

/// Cry: the ink runs. Every letter lets its ink down the page in long thin
/// washes, here more and there less. `k.x` how far they have run (0...1),
/// `k.y` how much of it is left.
[[ stitchable ]] half4 wlActCry(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, seed = more.x, run = k.x, left = k.y;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    half4 ink = layer.sample(p);
    if (run * left <= 0.002) { return ink; }
    float x = u.x + (waNoise(float2(u.x * 3.0 + seed, u.y * 2.2)) - 0.5) * 0.05;
    float many = pow(waNoise(float2(x * 8.5 + seed, 2.0)), 1.6) * 0.75 + 0.25 * waNoise(float2(x * 21.0, seed));
    float far = run * (0.10 + 0.95 * many);
    half4 sum = half4(0);
    float jitter = waHash(p), weights = 0.0;
    for (int i = 0; i < 22; i++) {
        float d = (float(i) + jitter) / 22.0, w = pow(1.0 - d, 0.7);
        sum += layer.sample(p - float2((u.x - x) * d, d * far) * em) * half(w);
        weights += w;
    }
    half4 wash = sum / half(weights);
    // Fullest near the letter, thin at the end of its run.
    wash *= half((paper ? 1.25 : 1.35) * left * (0.35 + 0.65 * many) * smoothstep(0.0, 0.12, run));
    wash = wash / max(1.0h, wash.a);
    // What has run is gone from the letter.
    ink *= half(1.0 - 0.34 * run * left * waNoise(float2(u.x * 7.0 + seed, u.y * 3.0)));
    return ink + wash * (1.0h - ink.a);
}

/// Smoke: the word goes up in it: the letters thin from the top and drift
/// off upward in slow folds. `k.x` how much of them has gone, `k.y` how high
/// the smoke stands (ems).
[[ stitchable ]] half4 wlActSmoke(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, seed = more.x, gone = k.x;
    bool paper = a.w > 0.5;
    half4 ink = layer.sample(p);
    if (gone <= 0.002) { return ink; }
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    float high = (word.w - word.y) / em;
    float eaten = smoothstep(0.15, 0.85, gone * 1.25 - 0.55 * u.y / high + 0.5 * (waFbm(u * 2.2 + float2(seed, t * 0.5)) - 0.5) + 0.15);
    half4 letters = ink * half(1.0 - 0.80 * eaten * gone);
    // Softened further the higher it has got, and drifting as it goes.
    float dense = 0.0, weights = 0.0, jitter = waHash(p) - 0.5;
    for (int i = 0; i < 30; i++) {
        float d = (float(i) + 0.5 + jitter) / 30.0, angle = float(i) * 2.39996 + jitter * 2.0;
        float2 drift = float2(waNoise(float2(u.x * 0.8 + seed, u.y * 1.1 + t * 0.8)) - 0.42, 0.0) * 0.75 * d;
        float2 round_ = float2(cos(angle), sin(angle)) * (0.02 + 0.24 * d) * sqrt(fract(float(i) * 0.618));
        float w = pow(1.0 - d, 1.4);
        dense += float(layer.sample(p + (drift + round_ + float2(0.0, d * k.y)) * em).a) * w;
        weights += w;
    }
    dense /= weights;
    // Torn into wisps, thinner the higher.
    float2 fold = float2(waNoise(float2(u.x * 1.4 + seed, u.y * 1.2 + t * 0.9)), waNoise(float2(u.x * 1.4 + 20.0, u.y * 1.2 + t * 0.7 + seed))) - 0.5;
    float wisp = waFbm(float2(u.x * 1.9, u.y * 1.15 + t * 0.95) + fold * 1.7 + seed);
    float aloft = clamp(1.0 - u.y / high, 0.0, 2.0);
    float veil = smoothstep(0.22 + 0.16 * aloft, 0.72 + 0.10 * aloft, wisp);
    half much = half(clamp((1.0 - exp(-dense * 3.4)) * veil * gone * (paper ? 0.66 : 0.80), 0.0, 1.0));
    half3 grey = paper ? half3(0.30, 0.28, 0.27) : half3(0.86, 0.88, 0.92);
    return letters + half4(grey * much, much) * (1.0h - letters.a);
}

/// Wind: a gust goes through the letters as through long grass: they are
/// held at the foot and bend over, one after another. `k.x` how hard it blows.
[[ stitchable ]] half4 wlActWind(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, seed = more.x;
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    float high = (word.w - word.y) / em, up = clamp((high * 0.80 - u.y) / 0.72, 0.0, 1.6);
    float way = more.z > 0.5 ? -1.0 : 1.0;
    float gust = 0.35 + 1.05 * waNoise(float2(u.x * 0.85 * way - t * 2.3 + seed, seed));
    float flutter = 0.16 * sin(u.x * 5.0 * way - t * 15.0) * waNoise(float2(u.x * way - t * 3.0, 4.0));
    float lean = k.x * (gust + flutter);
    float2 off = float2(way * 0.36 * lean * pow(up, 1.45), 0.075 * lean * lean * up * up);
    return layer.sample(p - off * em);
}

/// Mirror: the word stands at the edge of still water. `k.x` how far its
/// reflection has come (0...1), `k.y` how much the water moves.
[[ stitchable ]] half4 wlActMirror(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y;
    bool paper = a.w > 0.5;
    half4 ink = layer.sample(p);
    if (k.x <= 0.002) { return ink; }
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    float line = (word.w - word.y) / em * 0.815, down = u.y - line;
    if (down <= 0.0) { return ink; }
    float deep = down / (0.78 * k.x);
    if (deep >= 1.0) { return ink; }
    float ripple = sin(down * 34.0 - t * 4.2) * 0.6 + sin(down * 19.0 + u.x * 2.4 - t * 2.7) * 0.4;
    float2 from = float2(u.x + ripple * k.y * (0.006 + 0.075 * down), line - down * 1.06 - 0.01);
    half4 back = waSoft(layer, word.xy + from * em, em * (0.008 + 0.055 * down));
    back *= half((paper ? 0.46 : 0.52) * pow(1.0 - deep, 1.25) * smoothstep(0.0, 0.25, k.x));
    if (paper) { back.rgb = mix(back.rgb, half3(0.16, 0.24, 0.34) * back.a, 0.6h); }
    return ink + back * (1.0h - ink.a);
}

/// Woozy: seen double, and swimming. `k.x` how far gone.
[[ stitchable ]] half4 wlActWoozy(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, far = k.x;
    if (far <= 0.001) { return layer.sample(p); }
    float2 u = (p - waWord(box, more.y).xy) / em;
    float2 swim = float2(sin(u.y * 3.1 + t * 2.3) * 0.045, sin(u.x * 1.7 + t * 1.9) * 0.075) * far;
    float2 apart = float2(0.155 * (0.75 + 0.25 * sin(t * 1.5)), 0.055 * sin(t * 2.1)) * far;
    half much = half(mix(1.0, 0.60, smoothstep(0.0, 0.5, far)));
    half4 one = waSoft(layer, p + (swim - apart) * em, em * 0.014 * far) * much;
    half4 two = waSoft(layer, p + (swim + apart) * em, em * 0.014 * far) * much;
    return one + two * (1.0h - one.a);
}

// Six more, 25 Dec 2026.

/// Blink: two lids close over the word, the ink pressed thin between them,
/// down to the curve of a shut eye, and open. `k.x` how far shut.
[[ stitchable ]] half4 wlActBlink(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, shut = clamp(k.x, 0.0f, 1.0f);
    if (shut <= 0.001) { return layer.sample(p); }
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    float across = clamp(2.0 * u.x / max(0.1, size.x) - 1.0, -1.15, 1.15), arch = 1.0 - across * across;
    // Where the lids meet: a shut eye's curve hangs lower in its middle.
    float meet = size.y * 0.56 + 0.13 * arch * shut * min(1.0, size.x / 1.6);
    float tall = size.y * 0.80 * (1.0 - shut) + 0.034 * shut;
    // The eye's corners shut first.
    float gap = tall * mix(1.0, 0.45 + 0.55 * arch, smoothstep(0.0, 0.55, shut));
    float press = mix(1.0, 0.075, shut * shut);
    float y = size.y * 0.56 + (u.y - meet) / press;
    half4 ink = layer.sample(word.xy + float2(u.x, y) * em);
    float open = smoothstep(gap + 0.8 / em, gap - 0.4 / em, abs(u.y - meet));
    return mix(layer.sample(p), ink * half(open), half(smoothstep(0.0, 0.04, shut)));
}

/// Fill: the word is a glass: what was in it runs out, and it is filled
/// again; the surface slops from end to end and settles. `k.x` the level (0
/// empty, 1 full), `k.y` how high the surface slops (ems), `k.z` 0...1.
[[ stitchable ]] half4 wlActFill(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, seed = more.x;
    half4 plain = layer.sample(p);
    if (k.z <= 0.001) { return plain; }
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    float across = u.x / max(0.1, size.x) - 0.5;
    // From the tails' foot to over the tallest letter.
    float foot = size.y * 0.98, brim = size.y * 0.06;
    float surface = mix(foot, brim, k.x) + k.y * (1.5 * across * sin(t * 6.1) + 0.42 * sin(u.x * 5.2 - t * 7.4 + seed) + 0.20 * sin(u.x * 11.0 + t * 9.7));
    float under = u.y - surface, soft = 0.7 / em;
    float full = smoothstep(-soft, soft, under);
    // In it, the letters bend a little; empty, only their glass is left.
    float2 bend = float2(sin(u.y * 9.0 + t * 5.0), 0.0) * 0.020 * full * smoothstep(0.0, 0.10, k.y) * smoothstep(0.5, 0.0, under);
    half4 wet = layer.sample(p + bend * em);
    // Its skin, a shade deeper.
    float skin = full * smoothstep(0.055, 0.0, under);
    wet.rgb *= half(1.0 - (a.w > 0.5 ? 0.0 : 0.30) * skin);
    half4 glass = plain * half(a.w > 0.5 ? 0.24 : 0.20);
    return mix(plain, mix(glass, wet, half(full)), half(k.z));
}

/// Secret: invisible ink, as Messages has it: the word is a cloud of fine
/// grains that glint and drift, until it is wiped and there to read. `k.x` how
/// covered, `k.y` how far along it is wiped.
[[ stitchable ]] half4 wlActSecret(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, t = a.y, seed = more.x;
    half4 plain = layer.sample(p);
    if (k.x <= 0.001) { return plain; }
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    float along = clamp(u.x / max(0.1, size.x), -0.1, 1.1);
    if (more.z > 0.5) { along = 1.0 - along; }
    // The finger's edge is not a straight one.
    float wiped = smoothstep(0.0, 0.16, k.y - along - 0.06 * (waNoise(float2(u.y * 3.0, seed)) - 0.5) - 0.02);
    float cover = k.x * (1.0 - wiped);
    if (cover <= 0.001) { return plain; }
    // Where there is ink near by, and its colour.
    half4 near = waSoft(layer, p, em * 0.30);
    float there = smoothstep(0.02, 0.30, float(near.a));
    half3 colour = near.a > 0.004h ? near.rgb / near.a : half3(a.w > 0.5 ? 0.0 : 1.0);
    // Two sizes of grain, each with a place, a pace and a glint of its own.
    float grains = 0.0;
    for (int i = 0; i < 2; i++) {
        float fine = i == 0 ? 30.0 : 47.0;
        float2 drift = float2(sin(t * 0.9 + float(i) * 2.0), cos(t * 0.7 + float(i))) * 0.05;
        float2 q = (u + drift) * fine, cell = floor(q);
        float2 luck = waHash2(cell + seed + float(i) * 31.0);
        float2 at = 0.5 + 0.34 * (luck - 0.5) + 0.16 * float2(sin(t * (2.0 + 3.0 * luck.x) + 6.3 * luck.y), cos(t * (2.0 + 3.0 * luck.y) + 6.3 * luck.x));
        float glint = pow(0.5 + 0.5 * sin(t * (4.0 + 5.0 * luck.y) + 40.0 * luck.x), 2.0);
        float radius = 0.20 + 0.20 * luck.x;
        grains = max(grains, smoothstep(radius + 0.16, radius - 0.10, length(fract(q) - at)) * (0.18 + 0.82 * glint));
    }
    half dust = half(there * grains * (a.w > 0.5 ? 0.85 : 0.95));
    return mix(plain, half4(colour * dust, dust), half(smoothstep(0.0, 1.0, cover)));
}

/// Colour: every colour there is goes through the letters. `k.x` how far
/// along it has come in, `k.y` how far it has gone out, `k.z` how much,
/// `k.w` 1 for dark type.
[[ stitchable ]] half4 wlActHue(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    half4 ink = layer.sample(p);
    if (ink.a <= 0.002h || k.x <= 0.001) { return ink; }
    float em = a.x, t = a.y, seed = more.x;
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    float along = clamp(u.x / max(0.1, size.x), 0.0, 1.0);
    if (more.z > 0.5) { along = 1.0 - along; }
    float in = smoothstep(0.0, 0.34, k.x - along), out = smoothstep(0.0, 0.34, k.y - along);
    float much = in * (1.0 - out) * k.z;
    float hue = (more.z > 0.5 ? -1.0 : 1.0) * u.x * 0.21 + u.y * 0.12 - t * 0.42 + seed;
    // Round the colours at one lightness, so none of them shouts.
    bool deep = a.w > 0.5 || k.w > 0.5;
    float light = deep ? 0.47 : 0.80, chroma = deep ? 0.150 : 0.145, turn = hue * 6.28318;
    float A = chroma * cos(turn), B = chroma * sin(turn);
    float l = light + 0.3963377774 * A + 0.2158037573 * B, m = light - 0.1055613458 * A - 0.0638541728 * B, s = light - 0.0894841775 * A - 1.2914855480 * B;
    l = l * l * l; m = m * m * m; s = s * s * s;
    float3 rgb = float3(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
    rgb = pow(clamp(rgb, 0.0f, 1.0f), float3(1.0 / 2.2));
    return half4(mix(ink.rgb, half3(rgb) * ink.a, half(much)), ink.a);
}

/// Search: a reading glass goes along the word and back: the letters under
/// it stand up large, and bend away at its rim. `k.x` where it is along the
/// word, `k.y` how strong, `k.z` how far over or under the middle (ems).
[[ stitchable ]] half4 wlActLoupe(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x;
    if (k.y <= 0.001) { return layer.sample(p); }
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    float at = more.z > 0.5 ? 1.0 - k.x : k.x;
    float2 centre = float2(at * size.x, size.y * 0.56 + k.z);
    float2 d = u - centre;
    float radius = 0.92, r = length(d) / radius;
    if (r >= 1.0) { return layer.sample(p); }
    // Flat in the middle, all of the bending at the rim, and none past it.
    float bulge = 1.0 - smoothstep(0.35, 1.0, r);
    float zoom = 1.0 / (1.0 + 0.62 * k.y * bulge);
    return layer.sample(word.xy + (centre + d * zoom) * em);
}

/// Fold: a strip of paper folded this way and that: the leaves turn from the
/// light and to it, and it shuts up narrower. `k.x` how far each is turned.
[[ stitchable ]] half4 wlActFold(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, turn = k.x;
    if (turn <= 0.001) { return layer.sample(p); }
    float4 word = waWord(box, more.y);
    float2 size = (word.zw - word.xy) / em, u = (p - word.xy) / em;
    // An even number of leaves, each about as wide as a letter or two.
    float leaves = max(2.0, 2.0 * round(size.x / 1.7)), wide = size.x / leaves;
    float narrow = cos(turn), from = size.x * 0.5 * (1.0 - narrow);
    float x = (u.x - from) / narrow;
    if (x < -0.12 || x > size.x + 0.12) { return half4(0); }
    float leaf = clamp(floor(x / wide), 0.0, leaves - 1.0), along = x / wide - leaf;
    bool odd = fmod(leaf, 2.0) > 0.5;
    // Every other fold comes towards the eye.
    float near = (odd ? 1.0 - along : along) * sin(turn) * wide;
    float grow = 1.0 + 0.30 * near, mid = size.y * 0.56;
    half4 ink = layer.sample(word.xy + float2(x, mid + (u.y - mid) / grow) * em);
    float shade = odd ? 0.46 * sin(turn) : 0.06 * sin(turn);
    if (a.w > 0.5) { return ink * half(1.0 - 0.5 * shade); }
    ink.rgb *= half(1.0 - shade);
    return ink;
}
