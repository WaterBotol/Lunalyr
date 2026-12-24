#include <metal_stdlib>
using namespace metal;

// The scenes drawn in the album's colours: one fragment each, drawn by
// Lunalyr's own Metal view (`ShaderBackgroundRenderer`). Each picks its own
// colours from the cover's five, in linear light, and answers the music
// (`WLMusic`), which is all zero without System audio: it then drifts by
// itself. (The owner, 24 Dec 2026: "All the GPU effects need huge rebuilds
// ... give gpu effects visualiser ability too"; of the 27 there were, 12
// were kept. Until then an effect gave only light and dark, and one wash of
// the album's colours lay over the whole screen.)

struct WLSceneVertex { float4 position [[position]]; };

vertex WLSceneVertex wlSceneVertex(uint vid [[vertex_id]]) {
    float2 corner = float2(float((vid << 1) & 2), float(vid & 2));
    WLSceneVertex out;
    out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

struct WLSceneUniforms {
    float2 size;        // points
    float2 pixelScale;  // drawable pixels per point
    float time;
    float flow;
    float vividness;
    float padding;
    float4 tintA;
    float4 tintB;
};

/// Mirrors `ShaderBackgroundRenderer.Music`. The first six are 0...1.
struct WLMusic {
    float bass, mid, treble, level, kick, hat;
    float drive;    // grows with the loudness, and never jumps
    float kickAge;  // seconds
};

typedef constant WLSceneUniforms &U;
typedef constant float4 *Stops;
typedef constant WLMusic &M;

static float2 at2(float4 position, U u) { float2 p = position.xy / u.pixelScale; p = (p - 0.5 * u.size) / u.size.y; return float2(p.x, -p.y); }
static float2 turn2(float2 p, float a) { float s = sin(a), c = cos(a); return float2(p.x * c - p.y * s, p.x * s + p.y * c); }
static float hash1(float2 p) { float3 q = fract(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float2 hash2(float2 p) { return float2(hash1(p), hash1(p + 71.3)); }
static float noise1(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(hash1(i), hash1(i + float2(1, 0)), f.x), mix(hash1(i + float2(0, 1)), hash1(i + float2(1, 1)), f.x), f.y);
}
template <int N> static float layers(float2 p) {
    float sum = 0.0, amount = 0.5;
    for (int k = 0; k < N; k++) { sum += amount * noise1(p); p = float2(p.x * 1.6 - p.y * 1.2, p.x * 1.2 + p.y * 1.6) + 17.3; amount *= 0.5; }
    return sum;
}

static float3 linearLab(float3 c) {
    float l = c.x + 0.3963377774 * c.y + 0.2158037573 * c.z, m = c.x - 0.1055613458 * c.y - 0.0638541728 * c.z, s = c.x - 0.0894841775 * c.y - 1.2914855480 * c.z;
    l = l * l * l; m = m * m * m; s = s * s * s;
    return max(0.0, float3(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                           -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s));
}
/// One of the album's colours, `t` of them round, at `light` (OKLab).
static float3 album(Stops stops, float t, float light) {
    t = fract(t / 5.0) * 5.0; int k = int(t); float f = smoothstep(0.0, 1.0, t - float(k));
    float3 c = mix(stops[k % 5].xyz, stops[(k + 1) % 5].xyz, f);
    // Its own hue, with its lightness drawn to what the scene asks for.
    float own = c.x; c.x = mix(own, light, 0.8); c.yz *= clamp(c.x / max(own, 0.2), 0.7, 1.5);
    return linearLab(c);
}
static half4 finish(float3 c, float4 position, U u) {
    c = 1.0 - exp(-max(c, 0.0) * 1.15);
    float grey = dot(c, float3(0.2126, 0.7152, 0.0722)); c = max(0.0, mix(float3(grey), c, u.vividness));
    c = select(1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c * 12.92, c <= 0.0031308);
    c += (hash1(position.xy) - 0.5) / 255.0;
    return half4(half3(clamp(c, 0.0, 1.0)), 1.0h);
}
/// Points of light: at most one to a cell, twinkling.
static float stars(float2 p, float scale, float few, float time, float hat) {
    p *= scale; float2 cell = floor(p), f = fract(p) - 0.5, h = hash2(cell);
    float there = step(1.0 - few, h.x); float2 d = f - (hash2(cell + 9.1) - 0.5) * 0.7;
    float twinkle = 0.6 + 0.4 * sin(time * (0.8 + 2.0 * h.y) + 40.0 * h.y);
    return there * exp(-dot(d, d) * 260.0) * (twinkle + 1.4 * hat * step(0.6, h.y));
}

#define SCENE(name) fragment half4 name##Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]])

// ---------------------------------------------------------------- nebula
// Clouds of gas folded into each other, dust across them, stars behind.
SCENE(wlNebula) {
    float2 p = at2(in.position, u) * 1.5; float t = u.flow * 0.02 + m.drive * 0.03;
    float a = layers<4>(p * 1.1 + float2(t, -t * 0.6)), b = layers<4>(p * 1.4 + a * 1.9 + float2(-t * 0.7, 4.0));
    float gas = layers<5>(p * 1.7 + float2(b, a) * 2.3 + t * 0.5), dust = layers<4>(p * 2.6 + b * 2.0 + 9.0);
    float body = smoothstep(0.34, 0.78, gas), heart = pow(smoothstep(0.45, 0.85, b * 0.55 + gas * 0.5), 2.0);
    float3 c = album(stops, 0.4, 0.16) * 0.35;
    c += album(stops, a * 6.0, 0.62) * body * (0.55 + 0.35 * m.mid);
    c += album(stops, b * 5.0 + 2.0, 0.8) * heart * (0.75 + 0.9 * m.bass + 0.4 * m.kick);
    c *= mix(0.22, 1.0, smoothstep(0.30, 0.58, dust));
    float sky = 1.0 - 0.7 * body;
    c += (stars(p, 16.0, 0.10, u.time, m.hat) * 0.8 + stars(p + 3.7, 34.0, 0.12, u.time, m.hat) * 0.4) * sky;
    return finish(c, in.position, u);
}

// ---------------------------------------------------------- light trails
// Traffic at night, the shutter left open: two streams round a long bend.
SCENE(wlLightTrails) {
    float2 p = at2(in.position, u); float t = u.flow * 0.10 + m.drive * 0.22;
    float haze = layers<3>(p * 1.6 + float2(-t * 0.2, 0.0));
    float3 c = album(stops, 1.0, 0.2) * (0.10 + 0.20 * haze) + album(stops, 3.0, 0.3) * 0.10 * smoothstep(0.5, -0.6, p.y);
    // The road comes from far off on the left and sweeps past on the right.
    float along = p.x + 0.95, near = 0.05 + 0.42 * along * along * step(0.0, along);
    float bend = -0.10 + 0.20 * sin(p.x * 1.5 + 0.7) - 0.14 * along * along * 0.55;
    for (int k = 0; k < 10; k++) {
        float n = float(k), stream = k < 5 ? 1.0 : -1.0, lane = (stream * (0.22 + 0.17 * fmod(n, 5.0))) * (1.0 + 0.03 * sin(u.flow * 0.2 + n));
        float line = bend + lane * near, d = abs(p.y - line) / max(near, 0.03);
        float speed = 0.5 + 0.35 * hash1(float2(n, 2.0)), run = fract(stream * t * speed - log(along + 0.35) * 0.42 * 1.0 + n * 0.37);
        float car = smoothstep(0.0, 0.08, run) * exp(-run * (3.2 - 1.6 * m.level)) * smoothstep(1.0, 0.72, run);
        float thin = 0.010 + 0.010 * m.bass, core = exp(-pow(d / thin, 2.0)), glow = 0.05 / (1.0 + pow(d / 0.045, 2.0));
        float3 ink = album(stops, (stream > 0.0 ? 0.0 : 2.4) + 0.12 * n, 0.74);
        c += (ink * (core * 1.6 + glow * 2.0) + core * 0.5 * car) * (0.16 + 1.25 * car * (1.0 + 0.7 * m.kick)) * smoothstep(-0.02, 0.25, along);
    }
    return finish(c, in.position, u);
}

// ---------------------------------------------------------------- ripple
// The moon over the sea, its light broken up on the swell.
SCENE(wlRipple) {
    float2 p = at2(in.position, u); float horizon = -0.06, t = u.flow * 0.5 + m.drive * 0.3;
    float2 moon = float2(0.42, 0.20); float dm = length(p - moon), size = 0.068;
    float3 high = album(stops, 0.0, 0.2) * 0.45, low = album(stops, 2.0, 0.5) * 0.55, white = mix(album(stops, 1.0, 0.92), float3(1.0), 0.55);
    float up = clamp((p.y - horizon) / 0.6, 0.0, 1.0);
    float3 sky = mix(low, high, pow(up, 0.55));
    float cloud = layers<4>(float2(p.x * 1.5 + u.flow * 0.02, p.y * 5.0)); sky += low * 0.5 * smoothstep(0.45, 0.8, cloud) * (1.0 - up);
    sky += white * (0.24 * exp(-dm * 6.0) + 0.10 * exp(-dm * 2.2)) * (1.0 + 0.5 * m.level);
    float face = 0.86 + 0.14 * noise1((p - moon) * 38.0) ;
    float3 c = mix(sky, white * face * 1.7, smoothstep(size, size - 0.003, dm));
    c += stars(p, 22.0, 0.07, u.time, m.hat) * 0.5 * up * smoothstep(size, size * 2.5, dm);
    if (p.y < horizon) {
        float far = 0.045 / (horizon - p.y + 0.012); float2 w = float2(p.x * far * 34.0, far * 62.0);
        float lift = 1.0 + 1.3 * m.bass;
        float slope = (noise1(w * float2(0.9, 0.7) + float2(t * 0.6, t)) - 0.5) * 1.1 * lift + (noise1(w * float2(2.3, 1.7) - float2(t, -t * 1.6)) - 0.5) * 0.55 * lift + (noise1(w * float2(5.2, 3.4) + t * 2.0) - 0.5) * 0.28;
        slope *= clamp(1.25 / (1.0 + far * 1.4), 0.16, 1.0);
        // A ring runs out over the water from a kick.
        float2 q = float2(p.x - 0.05, (p.y + 0.30) * 3.2); float ring = length(q) - m.kickAge * 0.75;
        slope += m.kick * 0.7 * exp(-ring * ring * 260.0) * sin(ring * 60.0);
        float3 water = mix(album(stops, 3.0, 0.16) * 0.35, low * 0.75, clamp(0.12 + 0.55 * exp((p.y - horizon) * 7.0) + slope * 0.30, 0.0, 1.0));
        float path = exp(-pow((p.x - moon.x) / (0.045 + 0.30 * (horizon - p.y)), 2.0));
        float sparkle = pow(clamp(0.5 + slope * 0.95, 0.0, 1.0), 9.0);
        c = water + white * sparkle * (path * 5.5 + 0.10) * (1.0 + 0.9 * m.treble) + white * path * 0.05;
    }
    return finish(c, in.position, u);
}

// ---------------------------------------------------------------- galaxy
// A spiral seen from above and to one side, turning.
SCENE(wlGalaxy) {
    float2 p = turn2(at2(in.position, u), -0.32), q = float2(p.x, p.y / 0.46); float r = length(q) + 1e-4, a = atan2(q.y, q.x);
    float t = u.flow * 0.05 + m.drive * 0.06, wind = a - 2.6 * log(r + 0.05) - t * 1.4;
    float2 stuff = turn2(q, -t * 0.9 / (0.35 + r)); float grain = layers<4>(stuff * 5.0), fine = layers<3>(stuff * 15.0 + 4.0);
    float arm = pow(0.5 + 0.5 * cos(wind * 2.0 + (grain - 0.5) * 2.2), 2.2), reach = exp(-r * 2.5);
    float lane = smoothstep(0.35, 0.75, 0.5 + 0.5 * cos(wind * 2.0 + 1.1 + (grain - 0.5) * 3.0)) * smoothstep(0.10, 0.3, r);
    float3 c = album(stops, 3.0, 0.14) * 0.22;
    c += album(stops, 0.3 + r * 2.2, 0.66) * arm * reach * (0.55 + 1.5 * fine) * (1.5 + 1.0 * m.mid);
    c += album(stops, 1.8, 0.5) * reach * 0.38; c *= 1.0 - 0.62 * lane * exp(-r * 1.2);
    float3 heart = mix(album(stops, 1.0, 0.9), float3(1.0), 0.5); c += heart * (1.5 * exp(-r * 15.0) + 0.42 * exp(-r * 5.0)) * (1.0 + 0.7 * m.bass + 0.3 * m.kick);
    c += (stars(stuff, 26.0, 0.30, u.time, m.hat) * arm * 1.7 * exp(-r * 1.2) + stars(p, 18.0, 0.07, u.time, m.hat) * 0.5) * mix(float3(1.0), album(stops, r * 4.0, 0.9), 0.5);
    return finish(c, in.position, u);
}

// ---------------------------------------------------------------- clouds
// Above the clouds as the sun goes down: tops lit, folds in shade.
static float cloudTop(float2 p) { float a = layers<3>(p * 0.8), billow = 1.0 - abs(2.0 * layers<4>(p * 1.3 + a) - 0.95); return 0.55 * layers<4>(p * 0.9 + a * 0.6) + 0.45 * billow; }
SCENE(wlClouds) {
    float2 p = at2(in.position, u); float edge = 0.17, t = u.flow * 0.03 + m.drive * 0.03;
    float2 sun = float2(-0.38, 0.23); float ds = length(p - sun);
    float3 warm = mix(album(stops, 1.0, 0.9), float3(1.0), 0.35), low = album(stops, 1.0, 0.66), high = album(stops, 0.0, 0.34), shade = album(stops, 3.0, 0.32);
    float3 c = mix(low * 0.9, high * 0.6, smoothstep(edge - 0.05, 0.55, p.y)) + warm * (0.55 * exp(-ds * 5.5) * (1.0 + 0.6 * m.level) + 1.6 * smoothstep(0.052, 0.040, ds));
    float under = edge + 0.035 * (noise1(float2(p.x * 3.0 + t * 2.0, 1.0)) - 0.5) + 0.02 * (noise1(float2(p.x * 9.0 + t * 3.0, 5.0)) - 0.5);
    if (p.y < under) {
        float far = 0.30 / (under - p.y + 0.10); float2 q = float2((p.x) * far * 1.5 + 3.0, far * 2.4 + t * 3.0);
        float h = cloudTop(q), toSun = cloudTop(q + float2(-0.10, 0.13));
        float lit = clamp(0.42 + (h - toSun) * 4.2, 0.0, 1.0), deep = smoothstep(0.22, 0.62, h + 0.10 * m.bass);
        float3 cloud = mix(shade * 0.45, low * 0.95, deep * 0.55 + 0.30 * lit) + warm * pow(lit, 2.2) * deep * (0.55 + 0.5 * m.bass);
        cloud = mix(cloud, float3(dot(cloud, float3(0.3, 0.55, 0.15))) * float3(1.12, 1.08, 1.1), 0.42);
        c = mix(cloud, low * 0.95 + warm * 0.28 * exp(-ds * 3.0), smoothstep(1.0, 2.9, far));
    }
    return finish(c, in.position, u);
}

// --------------------------------------------------------------- bubbles
// Soap bubbles: clear in the middle, the album's colours swimming in the skin.
SCENE(wlBubbles) {
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, t = u.flow * 0.045 + m.drive * 0.03;
    float3 c = mix(album(stops, 3.0, 0.16) * 0.4, album(stops, 0.0, 0.36) * 0.5, smoothstep(-0.6, 0.6, p.y + 0.25 * p.x)) + album(stops, 1.0, 0.5) * 0.22 * exp(-3.0 * length(p - float2(0.5, 0.45)));
    for (int k = 0; k < 13; k++) {
        float n = float(k); float2 h = hash2(float2(n, 3.0)); float size = 0.035 + 0.15 * h.x * h.x + 0.012 * m.bass * (1.0 + h.y);
        float rise = fract(h.y + t * (0.55 + 0.5 * (1.0 - h.x))); float2 o = float2((hash1(float2(n, 8.0)) - 0.5) * wide * 1.05 + 0.05 * sin(u.flow * 0.22 + n * 2.0), mix(-0.5 - size, 0.5 + size, rise));
        float2 d = p - o; float wobble = 1.0 + 0.018 * (1.0 + 2.5 * m.mid) * sin(atan2(d.y, d.x) * 3.0 + u.time * 1.3 + n); float r = length(d) / (size * wobble);
        if (r > 1.02) continue;
        float2 f = d / size; float edge = smoothstep(1.0, 0.985, r), skin = pow(r, 5.0) * 0.85 + 0.05;
        float swim = f.y * 1.6 + 0.9 * noise1(f * 1.8 + float2(u.flow * 0.10, n * 5.0)) + n * 0.7 + r * r * 1.5;
        float3 film = album(stops, swim * 1.6, 0.76);
        float window = smoothstep(0.17, 0.10, length((f - float2(-0.42, 0.50)) * float2(1.0, 1.5))) + 0.45 * smoothstep(0.10, 0.05, length((f - float2(0.46, -0.55)) * float2(1.0, 1.6)));
        c = mix(c, c * 0.82, edge * 0.4) + edge * (film * skin * (1.05 + 0.6 * m.treble) + window * (0.55 + 0.5 * m.hat));
    }
    return finish(c, in.position, u);
}

// ---------------------------------------------------------------- liquid
// A lava lamp: slow glossy wax, lit from below.
SCENE(wlLiquid) {
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, t = u.flow * 0.16 + m.drive * 0.16;
    float field = 0.0; float2 slope = 0.0; float3 ink = 0.0;
    for (int k = 0; k < 11; k++) {
        float n = float(k); float2 h = hash2(float2(n, 5.0)); float2 o = float2((n + 0.5) / 11.0 * wide - wide * 0.5 + 0.10 * sin(t * (0.5 + h.x) + n), 0.62 * sin(t * (0.35 + 0.35 * h.y) + n * 1.9));
        float size = (0.085 + 0.075 * h.x) * (1.0 + 0.16 * m.bass + 0.08 * m.kick); float2 d = p - o; d.y *= 0.86; float own = dot(d, d) + 0.62 * size * size, e = size * size * 1.42 / own;
        field += e; slope += -2.0 * d * e / own; ink += album(stops, h.y * 5.0, 0.66) * e;
    }
    // Pools at the top and the foot.
    float pool = 0.020 / (pow(abs(abs(p.y) - 0.60), 2.0) + 0.012) * 0.5; field += pool; ink += album(stops, p.y > 0.0 ? 2.0 : 0.0, 0.62) * pool; slope.y += sign(p.y) * pool * 4.0;
    ink /= max(field, 1e-3); float edge = smoothstep(0.97, 1.05, field), thick = smoothstep(1.0, 3.6, field);
    float3 normal = normalize(float3(-slope / max(field, 0.2) * 0.060, 1.0)), light = normalize(float3(-0.35, 0.75, 0.75));
    float shine = pow(max(dot(normal, normalize(light + float3(0, 0, 1))), 0.0), 150.0), rim = pow(1.0 - normal.z, 1.5), below = clamp(0.62 - p.y * 0.7, 0.2, 1.2);
    float3 back = mix(album(stops, 3.0, 0.24) * 0.55, album(stops, 1.0, 0.13) * 0.3, smoothstep(-0.5, 0.5, p.y)) + ink * 0.10 * smoothstep(0.3, 1.0, field);
    float3 wax = ink * (0.32 + 0.62 * max(dot(normal, light), 0.0)) * below + ink * rim * 0.30 + shine * 0.45;
    return finish(mix(back, wax, edge), in.position, u);
}

// ----------------------------------------------------------------- waves
// Range behind range of swell, each in its own colour, the far ones pale.
SCENE(wlWaves) {
    float2 p = at2(in.position, u); float3 pale = album(stops, 1.0, 0.8);
    float3 c = mix(pale * 0.62, album(stops, 0.0, 0.42) * 0.6, smoothstep(0.02, 0.55, p.y)) + mix(pale, float3(1.0), 0.4) * 0.35 * exp(-7.0 * length(p - float2(0.30, 0.23)));
    for (int k = 0; k < 7; k++) {
        float n = float(k), near = n / 6.0, t = u.flow * (0.10 + 0.16 * near) + m.drive * 0.12;
        float band = k < 2 ? m.treble : k < 5 ? m.mid : m.bass, high = 0.020 + 0.050 * near + (0.030 + 0.045 * near) * band, k1 = mix(5.2, 1.7, near);
        float crest = 0.13 - 0.105 * n + high * (sin(p.x * k1 + t + n * 2.1) + 0.45 * sin(p.x * k1 * 2.3 - t * 1.4 + n) + 0.20 * sin(p.x * k1 * 5.1 + t * 2.1 + n * 4.0));
        float d = crest - p.y; if (d < 0.0) continue;
        float3 ink = album(stops, 0.4 + n * 0.62, mix(0.62, 0.26, near)) * mix(0.9, 0.62, near);
        ink = mix(ink, pale * 0.6, 0.55 * (1.0 - near) * (1.0 - near));
        c = mix(c, ink * (0.62 + 0.55 * exp(-d * 13.0)) + pale * 0.42 * exp(-d * 95.0) * (0.55 + 0.9 * band), smoothstep(0.0, 0.0022, d));
    }
    return finish(c, in.position, u);
}

// --------------------------------------------------------------- voronoi
// Leaded glass with the light behind it; panes light up with the music.
SCENE(wlVoronoi) {
    float2 p = at2(in.position, u) * 4.2, cell = floor(p), f = fract(p); float t = u.flow * 0.14; float2 best = 0.0, id = 0.0; float near = 9.0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 g = float2(x, y), h = hash2(cell + g), o = g + 0.5 + 0.36 * sin(t + 6.2831 * h) - f; float d = dot(o, o); if (d < near) { near = d; best = o; id = cell + g; } }
    float lead = 9.0;
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) { float2 g = float2(x, y), h = hash2(cell + g), o = g + 0.5 + 0.36 * sin(t + 6.2831 * h) - f; float2 d = o - best; if (dot(d, d) > 1e-4) lead = min(lead, dot(0.5 * (o + best), normalize(d))); }
    float2 h = hash2(id + 4.0); float band = h.x < 0.34 ? m.bass : h.x < 0.67 ? m.mid : m.treble;
    float2 screen = at2(in.position, u); float behind = 0.55 + 0.75 * exp(-2.2 * length(screen - float2(0.35 * sin(u.flow * 0.05), 0.16)));
    float glass = 0.80 + 0.30 * noise1(p * 2.3 + h * 9.0) + 0.10 * noise1(p * 11.0);
    float3 pane = album(stops, h.y * 5.0, 0.44 + 0.20 * h.x) * glass * behind * (0.62 + 0.18 * sin(u.time * 0.4 + h.y * 30.0) + 1.0 * band);
    pane *= 0.80 + 0.35 * smoothstep(0.0, 0.25, lead);
    float3 metal = float3(0.012) + 0.05 * smoothstep(0.018, 0.034, lead) * smoothstep(0.050, 0.034, lead);
    return finish(mix(metal, pane, smoothstep(0.040, 0.052, lead)), in.position, u);
}

// ------------------------------------------------------------------ orbs
// City lights thrown out of focus.
SCENE(wlOrbs) {
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y;
    float3 c = mix(album(stops, 3.0, 0.15) * 0.35, album(stops, 0.0, 0.32) * 0.45, smoothstep(0.5, -0.5, p.y));
    for (int k = 0; k < 30; k++) {
        float n = float(k); float2 h = hash2(float2(n, 7.0)), g = hash2(float2(n, 19.0)); float depth = h.x, size = mix(0.018, 0.115, depth * depth);
        float band = g.x < 0.34 ? m.bass : g.x < 0.67 ? m.mid : m.treble; size *= 1.0 + 0.22 * band;
        float2 o = float2((fract(n * 0.75488 + 0.06 * h.y + u.flow * 0.0035 * (0.4 + depth)) - 0.5) * (wide + 0.3), (fract(n * 0.56984 + 0.06 * g.y) - 0.5) * 1.0 + 0.02 * sin(u.flow * 0.17 + n));
        float d = length(p - o) / size, soft = mix(0.10, 0.30, depth), disc = smoothstep(1.0, 1.0 - soft, d);
        if (d > 1.0) continue;
        float ring = smoothstep(1.0 - soft * 2.6, 1.0 - soft, d) * disc;
        float on = 0.55 + 0.25 * sin(u.time * 0.5 * (0.5 + g.x) + n * 3.0) + 1.1 * band;
        c += album(stops, g.x * 5.0, 0.70) * (disc * 0.32 + ring * 0.24) * on * mix(1.5, 0.62, depth);
    }
    return finish(c, in.position, u);
}

// ----------------------------------------------------------------- helix
// Two strands wound round each other, with rungs between, turning.
SCENE(wlHelix) {
    float2 p = turn2(at2(in.position, u), 0.30); float t = u.flow * 0.30 + m.drive * 0.35, k = 4.6, high = 0.20 + 0.035 * m.bass;
    float3 c = album(stops, 3.0, 0.15) * 0.35 + album(stops, 0.0, 0.42) * 0.30 * exp(-p.y * p.y * 9.0) * (1.0 + 0.6 * m.level);
    c += stars(p, 20.0, 0.06, u.time, m.hat) * 0.4;
    float a = p.x * k + t;
    for (int pass = 0; pass < 2; pass++) {
        // The far half first, then the near one over it.
        float step1 = 0.36, cell = floor(p.x / step1 + t / (k * step1) + 0.5);
        if (pass == 1) {
            for (int j = -1; j <= 1; j++) {
                float x = (cell + float(j)) * step1 - t / k, b = x * k + t, y = sin(b) * high, d = abs(p.x - x), w = 0.0085;
                if (abs(p.y) > abs(y) || d > w) continue;
                float round = sqrt(max(0.0, 1.0 - d * d / (w * w))), side = p.y * y > 0.0 ? 0.0 : 2.2;
                float band = fract(cell * 0.37 + float(j) * 0.37) < 0.5 ? m.mid : m.treble;
                c = mix(c, album(stops, side + 0.5, 0.62) * (0.20 + 0.65 * round) * (0.65 + 1.2 * band), smoothstep(w, w * 0.7, d));
            }
        }
        for (int s = 0; s < 2; s++) {
            float b = a + float(s) * 3.14159, depth = cos(b); if ((depth > 0.0) != (pass == 1)) continue;
            float y = sin(b) * high, w = 0.034 * (1.0 + 0.30 * depth) * (1.0 + 0.15 * m.kick), tilt = 1.0 / sqrt(1.0 + pow(cos(b) * high * k, 2.0)), d = (p.y - y) * tilt / w;
            if (abs(d) > 1.0) continue;
            float round = sqrt(1.0 - d * d), lit = clamp(0.25 + 0.55 * round + 0.35 * d, 0.0, 1.0), shine = pow(clamp(round * 0.86 + d * 0.5, 0.0, 1.0), 26.0);
            float3 ink = album(stops, float(s) * 2.2 + 0.35 * sin(p.x), 0.66);
            c = mix(c, (ink * lit * 0.95 + shine * 0.42) * mix(0.30, 1.0, depth * 0.5 + 0.5), smoothstep(1.0, 0.90, abs(d)));
        }
    }
    return finish(c, in.position, u);
}

// -------------------------------------------------------------- wormhole
// Down a turning tunnel of light, towards its far end.
SCENE(wlWormhole) {
    float2 p = at2(in.position, u) - 0.05 * float2(sin(u.flow * 0.11), cos(u.flow * 0.13)); float r = length(p) + 1e-3, a = atan2(p.y, p.x) / 6.28318;
    float deep = 0.30 / r, t = u.flow * 0.32 + m.drive * 0.8, z = deep + t, twist = a + deep * 0.055 + u.flow * 0.008;
    // Seamless round the tunnel: the noise is read off a cylinder.
    float2 round = float2(cos(twist * 6.28318), sin(twist * 6.28318));
    float wall = layers<4>(round * 1.7 + float2(z * 0.55, -z * 0.35)), fine = layers<3>(round * 4.0 + float2(z * 1.2, z * 0.9) + 7.0);
    float fog = exp(-deep * 0.34), body = smoothstep(0.30, 0.72, wall);
    float3 c = album(stops, wall * 5.0 + z * 0.12, 0.56) * (0.10 + 0.75 * body * (0.6 + 0.8 * fine)) * fog * (0.85 + 0.7 * m.mid);
    float n = 56.0, line = floor(twist * n), f = fract(twist * n) - 0.5, h = hash1(float2(line - n * floor(line / n), 3.0));
    float streak = step(0.62, h) * exp(-f * f * 30.0) * pow(fract(z * (0.10 + 0.12 * h) + h * 9.0), 5.0) * smoothstep(1.0, 0.90, fract(z * (0.10 + 0.12 * h) + h * 9.0)) * 1.5;
    c += mix(album(stops, h * 5.0, 0.85), float3(1.0), 0.4) * streak * fog * (0.9 + 1.8 * m.treble);
    float pulse = 0.30 / r - 0.25 - 5.0 * (1.0 - exp(-m.kickAge * 2.6)); c += album(stops, 1.0, 0.8) * m.kick * exp(-pulse * pulse * 9.0) * 0.8;
    c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.5) * (0.055 / (r * r * 30.0 + 0.045)) * (0.55 + 0.9 * m.bass);
    return finish(c, in.position, u);
}
