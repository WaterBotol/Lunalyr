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

/// Freeze: the letters turn to clear ice from the first to the last: seen
/// through, bright along their edges where the light bends, clouded and
/// cracked a little inside. `k.x` how far it has spread, `k.y` how much is left.
[[ stitchable ]] half4 wlActFrost(float2 p, SwiftUI::Layer layer, float4 box, float4 a, float4 k, float4 more) {
    float em = a.x, A = a.z, seed = more.x;
    bool paper = a.w > 0.5;
    float4 word = waWord(box, more.y);
    float2 u = (p - word.xy) / em;
    half4 ink = layer.sample(p);
    if (ink.a <= 0.0h) { return ink; }
    float along = (p.x - word.x) / max(1.0, word.z - word.x);
    if (more.z > 0.5) { along = 1.0 - along; }
    float front = k.x * 1.7 - along - 0.40 * waFbm(u * 3.2 + seed) - 0.10 * waNoise(u * 26.0);
    float set = smoothstep(0.0, 0.16, front) * k.y * min(1.0, A * 1.5);
    if (set <= 0.001) { return ink; }
    float2 n = waSlope(layer, p, em * 0.055);
    float edge = smoothstep(0.10, 0.85, length(n));
    // Light from above, bent through: bright where it enters and leaves.
    float lit = pow(clamp(dot(n, normalize(float2(-0.45, -0.9))), 0.0, 1.0), 1.5) + 0.65 * pow(clamp(dot(n, normalize(float2(0.45, 0.9))), 0.0, 1.0), 2.0);
    float cloud = waFbm(float2(u.x * 2.6 + u.y * 1.1, u.y * 1.7) + seed);
    float2 bent = u * 1.5 + (float2(waFbm(u * 2.0 + 3.0), waFbm(u * 2.0 + 8.0)) - 0.5) * 0.5 + seed;
    float crack = smoothstep(0.965, 0.995, 1.0 - abs(2.0 * waNoise(bent) - 1.0));
    // The rime where it is just setting.
    float rime = smoothstep(0.0, 0.05, front) * (1.0 - smoothstep(0.05, 0.30, front)) * k.y;
    float body, shine;
    half3 ice;
    if (paper) {
        // On a page: water-clear, its outline drawn by its own shadow.
        body = 0.26 + 0.20 * cloud + 0.42 * edge * (1.0 - 0.6 * lit) + 0.30 * crack;
        ice = mix(half3(0.24, 0.42, 0.56), half3(0.12, 0.24, 0.36), half(edge));
        shine = 0.0;
    } else {
        body = 0.16 + 0.26 * cloud * cloud + 0.18 * edge + 0.35 * crack + 0.5 * rime;
        shine = clamp(lit * 1.05 + 0.22 * edge, 0.0, 1.0);
        ice = mix(half3(0.72, 0.87, 0.97), half3(1.0), half(clamp(shine + crack, 0.0, 1.0)));
    }
    half cover = ink.a * half(clamp(body + shine * 0.85, 0.0, 1.0));
    return mix(ink, half4(ice * cover, cover), half(set));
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
    half3 night = ink.rgb * half3(0.085, 0.09, 0.13) + half3(0.30, 0.34, 0.46) * half(rim * 0.22) * ink.a;
    if (k.z > 0.5) { return ink * half(1.0 - 0.8 * gone); }
    return half4(mix(ink.rgb, night, half(gone)), ink.a * half(1.0 - 0.25 * gone));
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
    float quiet = mix(1.0, 0.40 + 0.60 * light, k.y * A);
    half4 out = ink * half(quiet);
    // And a little of it spills round the letters where it is brightest.
    float spill = pow(clamp(exp(-first * first * 3.4), 0.0, 1.0), 2.0) * k.y * A;
    if (spill > 0.02) {
        half4 near = waSoft(layer, p, em * 0.16);
        out += near * half(0.30 * spill) * (1.0h - out.a);
    }
    return out;
}
