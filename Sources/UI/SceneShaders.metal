#include <metal_stdlib>
using namespace metal;

// The visualisers in the album's colours, drawn by Lunalyr's own Metal view
// (`ShaderBackgroundRenderer`) in the passes `SceneProgram` lists. Each picks
// its colours from the cover's five, in linear light, and is made of the
// sound itself (`WLSound`): the spectrum now and over the last four seconds,
// and every hit with its age. Without System audio a slow swell stands in.
// (The owner, 24 Dec 2026, of the twelve there were for a day: all but
// Nebula, Wormhole and Waves "look really bad", and "none of them are truly
// visualisers". They had six numbers to go by, and were fog with a pulse.)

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
struct WLSound {
    float bands[64];
    float wave[256];
    float4 hits[24];       // age, strength, kind (0 kick, 1 snare, 2 hat), its own 0...1
    float4 info;           // how far into the next row, the newest row
    float history[160 * 64];
};
typedef constant WLSound &S;
static float bandAt(S s, float x) { x = clamp(x, 0.0, 1.0) * 63.0; int k = int(x); return mix(s.bands[k], s.bands[min(63, k + 1)], x - float(k)); }
static float rowAt(S s, int back, float x) { if (back < 0) return bandAt(s, x); int r = (int(s.info.y) - min(back, 158) + 320) % 160; x = clamp(x, 0.0, 1.0) * 63.0; int k = int(x);
    return mix(s.history[r * 64 + k], s.history[r * 64 + min(63, k + 1)], x - float(k)); }
/// How loud band `x` (0 low, 1 high) was `ago` seconds back.
static float heard(S s, float ago, float x) { float r = max(0.0, ago) * 40.0 - s.info.x; int k = int(floor(r)); return mix(rowAt(s, k, x), rowAt(s, k + 1, x), r - floor(r)); }
/// Peaks stand out of the bed of sound under them.
static float crisp(float v) { return v * v * (1.6 - 0.6 * v); }

/// One run of the album's colours for a scene, dark to light: its first
/// colour, then its second, and nearly white at the very top.
static float3 ramp(Stops stops, float x) {
    x = clamp(x, 0.0, 1.0); float3 a = album(stops, 3.0, 0.17) * 0.5, b = album(stops, 0.0, 0.44), c = album(stops, 1.0, 0.72), d = mix(album(stops, 1.0, 0.93), float3(1.0), 0.35);
    return x < 0.38 ? mix(a, b, smoothstep(0.0, 0.38, x)) : x < 0.76 ? mix(b, c, smoothstep(0.38, 0.76, x)) : mix(c, d, smoothstep(0.76, 1.0, x));
}
struct Cam { float3 eye, x, y, z; float focal, aspect; };
static Cam look(float3 eye, float3 at, float focal, U u) { Cam c; c.eye = eye; c.z = normalize(eye - at); c.x = normalize(cross(float3(0, 1, 0), c.z)); c.y = cross(c.z, c.x); c.focal = focal; c.aspect = u.size.x / u.size.y; return c; }
static float4 seen(Cam c, float3 p) { float3 d = p - c.eye; float z = -dot(d, c.z), n = 0.05, f = 80.0; return float4(dot(d, c.x) * c.focal / c.aspect, dot(d, c.y) * c.focal, (z - n) * f / (f - n), z); }
static float tall(U u) { return u.size.y * u.pixelScale.y; }
struct Dot { float4 position [[position]]; float size [[point_size]]; float3 ink; float strength; };

#define SCENE(name) fragment half4 name##Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]])

// ---------------------------------------------------------------- nebula
// Clouds of gas folded into each other, with dust across them. Each part of
// the sound lights the gas from inside in a place of its own, and a kick
// goes out through it. (There were stars behind until the owner had them out.)
SCENE(wlNebula) {
    float2 p = at2(in.position, u) * 1.5; float t = u.flow * 0.02 + m.drive * 0.03;
    float a = layers<4>(p * 1.1 + float2(t, -t * 0.6)), b = layers<4>(p * 1.4 + a * 1.9 + float2(-t * 0.7, 4.0));
    float gas = layers<5>(p * 1.7 + float2(b, a) * 2.3 + t * 0.5), dust = layers<4>(p * 2.6 + b * 2.0 + 9.0);
    float body = smoothstep(0.34, 0.78, gas), heart = pow(smoothstep(0.45, 0.85, b * 0.55 + gas * 0.5), 2.0);
    float3 c = album(stops, 0.4, 0.16) * 0.35;
    c += album(stops, a * 6.0, 0.62) * body * 0.58;
    c += album(stops, b * 5.0 + 2.0, 0.8) * heart * 0.8;
    c *= mix(0.22, 1.0, smoothstep(0.30, 0.58, dust));
    float inside = 0.0;
    for (int k = 0; k < 7; k++) {
        float f = float(k), x = (f + 0.5) / 7.0; float2 o = float2((fract(f * 0.618 + 0.21) - 0.5) * 2.5 + 0.12 * sin(u.flow * 0.07 + f * 2.0), (fract(f * 0.414 + 0.47) - 0.5) * 1.25);
        float d = length(p + (float2(a, b) - 0.5) * 0.9 - o), v = crisp(bandAt(s, x)); inside += v * exp(-d * d * (4.5 + 7.0 * x));
    }
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 2.2 || e.y <= 0.0) continue; float r = length(p + (float2(b, a) - 0.5) * 1.1) - e.x * 0.95; inside += 0.55 * e.y * exp(-r * r * 9.0) * exp(-e.x * 1.4); }
    c *= 1.0 + 1.1 * inside; c += album(stops, a * 6.0 + 0.5, 0.72) * inside * inside * (0.05 + 0.55 * body * body) * smoothstep(0.30, 0.62, dust);
    return finish(c, in.position, u);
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
        // Each range carries its own octave across the screen, running along it.
        float across = p.x / (u.size.x / u.size.y) + 0.5, part = 1.0 - near, look = clamp(part * 0.82 + 0.16 * (0.5 + 0.5 * sin(across * 6.2831853 * (0.8 + 0.25 * n) + n * 1.9)), 0.0, 1.0); band = heard(s, across * 0.55, look); crest += (0.018 + 0.052 * near) * band * band * (0.55 + 0.45 * sin(p.x * k1 * 3.3 - m.drive * 0.8 + n * 3.0));
        float d = crest - p.y; if (d < 0.0) continue;
        float3 ink = album(stops, 0.4 + n * 0.62, mix(0.62, 0.26, near)) * mix(0.9, 0.62, near);
        ink = mix(ink, pale * 0.6, 0.55 * (1.0 - near) * (1.0 - near));
        c = mix(c, ink * (0.62 + 0.55 * exp(-d * 13.0)) + pale * 0.42 * exp(-d * 95.0) * (0.55 + 0.9 * band), smoothstep(0.0, 0.0022, d));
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
    // The sound goes away down it: low notes at the foot, high ones overhead.
    float part = 0.5 + 0.5 * sin(twist * 6.2831853 + 0.9 * sin(deep * 0.5 + u.flow * 0.1)), gone = heard(s, clamp((deep - 0.3) * 0.16, 0.0, 3.8), 0.06 + 0.88 * part); gone = gone * gone * (1.4 - 0.4 * gone);
    float3 c = album(stops, wall * 5.0 + z * 0.12, 0.56) * (0.10 + 0.75 * body * (0.6 + 0.8 * fine)) * fog;
    float n = 56.0, line = floor(twist * n), f = fract(twist * n) - 0.5, h = hash1(float2(line - n * floor(line / n), 3.0));
    float streak = step(0.62, h) * exp(-f * f * 30.0) * pow(fract(z * (0.10 + 0.12 * h) + h * 9.0), 5.0) * smoothstep(1.0, 0.90, fract(z * (0.10 + 0.12 * h) + h * 9.0)) * 1.5;
    c += mix(album(stops, h * 5.0, 0.85), float3(1.0), 0.4) * streak * fog * (0.9 + 1.8 * m.treble);
    float pulse = 0.30 / r - 0.25 - 5.0 * (1.0 - exp(-m.kickAge * 2.6)); c += album(stops, 1.0, 0.8) * m.kick * exp(-pulse * pulse * 9.0) * 0.8;
    c *= 0.62 + 1.55 * gone * smoothstep(0.03, 0.12, r); c += album(stops, wall * 5.0 + z * 0.12 + 0.6, 0.74) * gone * gone * fog * 0.24 * smoothstep(0.03, 0.14, r);
    c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.5) * (0.055 / (r * r * 30.0 + 0.045)) * (0.55 + 0.9 * m.bass);
    return finish(c, in.position, u);
}

#define VERT(name, Out) vertex Out name(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]])
#define FRAG(name, In) fragment half4 name(In in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]])

fragment half4 wlDotFragment(Dot in [[stage_in]], float2 at [[point_coord]], U u [[buffer(0)]]) {
    float d = length(at - 0.5) * 2.0, soft = 1.5 / max(in.size, 1.0), a = smoothstep(1.0 + soft, 1.0 - soft, d) * in.strength;
    if (a < 0.004) discard_fragment();
    half4 c = finish(in.ink, in.position, u); return half4(c.rgb * half(a), half(a));
}

// ----------------------------------------------------------------- pulse
// A ball of dots. Each part of the sound has its own swell on it, low ones
// broad and high ones fine, and every hit runs over it from where it landed.
FRAG(wlPulseGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float r = length(p - float2(0.0, 0.02));
    float3 c = ramp(stops, 0.02) * 0.55 + album(stops, 0.0, 0.30) * 0.16 * exp(-r * r * 3.0) * (0.6 + 0.7 * m.bass);
    return finish(c, in.position, u);
}
static float3 fibonacci(uint n, float count) { float y = 1.0 - 2.0 * (float(n) + 0.5) / count, a = fract(float(n) * 0.61803398875) * 6.2831853; float r = sqrt(max(0.0, 1.0 - y * y)); return float3(cos(a) * r, y, sin(a) * r); }
static float3 aim(float seed, float k) { float a = fract(seed + k * 0.37) * 6.2831853, h = 0.75 * (fract(seed * 5.3 + k * 0.21) * 2.0 - 1.0); return normalize(float3(cos(a) * 0.8, h, 0.55 + 0.35 * sin(a))); }
VERT(wlPulseVertex, Dot) {
    const float count = 17000.0; float3 d = fibonacci(n, count);
    float t = u.flow * 0.10; d.xz = turn2(d.xz, t);
    // Lobes: eight parts of the sound, each a wave round the ball in its own direction.
    float out = 0.0;
    for (int k = 0; k < 8; k++) {
        float f = float(k), x = (f + 0.5) / 8.0, a = f * 2.399 + 0.4; float3 way = normalize(float3(cos(a), sin(f * 1.7) * 0.8, sin(a)));
        float w = sin(dot(d, way) * (2.6 + f * 2.6) + u.flow * (0.35 + 0.12 * f) + f * 2.0);
        out += crisp(bandAt(s, x)) * w * (0.26 / (1.0 + 0.40 * f));
    }
    float ring = 0.0;
    for (int k = 0; k < 14; k++) {
        float4 h = s.hits[k]; if (h.x > 1.9 || h.y <= 0.0) continue;
        float kick = h.z < 0.5 ? 1.0 : 0.0, away = acos(clamp(dot(d, aim(h.w, h.z)), -1.0, 1.0)), front = away - h.x * (1.9 + 0.7 * h.z);
        ring += h.y * (0.55 + 0.45 * kick) * exp(-front * front * (55.0 + 60.0 * h.z)) * exp(-h.x * 1.5);
    }
    float radius = 0.92 + 0.10 * m.bass + out + 0.17 * ring;
    float3 p = d * radius; Cam c = look(float3(0.0, 0.25, 4.4), float3(0.0, 0.0, 0.0), 2.0, u);
    Dot o; o.position = seen(c, p); float facing = dot(d, normalize(c.eye - p)), front = smoothstep(-0.9, 0.7, facing);
    float high = clamp(0.35 + out * 1.6 + 0.30 * ring, 0.0, 1.0);
    o.ink = ramp(stops, 0.30 + 0.62 * high + 0.30 * ring) * (0.20 + 0.95 * front * front) * (0.65 + 0.6 * high + 0.7 * ring);
    o.size = tall(u) * (0.0036 + 0.0030 * high + 0.0022 * ring) * 4.4 / o.position.w * mix(0.65, 1.0, front); o.strength = mix(0.35, 1.0, front);
    return o;
}

// ---------------------------------------------------------------- ripple
// A dark pool set out in dots. Every hit drops into it, and the rings cross.
static float pool(float2 q, S s, thread float &lit) {
    float h = 0.0; lit = 0.0;
    for (int k = 0; k < 24; k++) {
        float4 e = s.hits[k]; if (e.x > 4.2 || e.y <= 0.0) continue;
        float2 at = float2((fract(e.w * 17.3 + 0.13) - 0.5) * (e.z < 0.5 ? 3.4 : 6.0), -0.4 - (fract(e.w * 7.9) - 0.5) * (e.z < 0.5 ? 2.2 : 3.6));
        float speed = 1.15, wide = e.z < 0.5 ? 0.13 : e.z < 1.5 ? 0.075 : 0.032, high = (e.z < 0.5 ? 0.26 : e.z < 1.5 ? 0.13 : 0.050) * e.y;
        float r = length(q - at), front = (r - e.x * speed) / wide; if (front > 3.5) continue;
        float fade = exp(-e.x * (e.z < 0.5 ? 0.85 : e.z < 1.5 ? 1.2 : 2.6)) / sqrt(0.5 + r * 1.4);
        // The crest, and the smaller ones that follow it in.
        float wave = exp(-front * front) + 0.62 * exp(-pow(front + 3.0, 2.0) * 0.8) + 0.34 * exp(-pow(front + 5.8, 2.0) * 0.7) - 0.42 * exp(-pow(front + 1.5, 2.0));
        h += wave * high * fade; lit += max(0.0, wave) * fade * e.y * (e.z < 0.5 ? 1.5 : e.z < 1.5 ? 1.15 : 0.8);
    }
    return h;
}
FRAG(wlRippleGround, WLSceneVertex) { float2 p = at2(in.position, u); return finish(ramp(stops, 0.03) * 0.5 + album(stops, 0.0, 0.3) * 0.10 * smoothstep(0.1, 0.55, p.y), in.position, u); }
VERT(wlRippleVertex, Dot) {
    const uint across = 250; float2 g = float2(float(n % across), float(n / across));
    float2 q = float2((g.x / 249.0 - 0.5) * 9.6, 2.0 - g.y / 169.0 * 6.6);
    float lit, h = pool(q, s, lit); float sound = 0.0; h += 0.05 * m.bass * sin(q.x * 1.3 + u.flow * 0.5) * cos(q.y * 1.1 - u.flow * 0.4);
    Cam c = look(float3(0.0, 2.3, 3.0), float3(0.0, 0.0, -0.55), 1.6, u); float3 p = float3(q.x, h, q.y);
    Dot o; o.position = seen(c, p); float near = o.position.w, fog = exp(-max(0.0, near - 2.8) * 0.36);
    float up = clamp(lit * 1.1 + 0.35 * crisp(sound), 0.0, 1.6);
    o.ink = ramp(stops, 0.34 + 0.64 * min(1.0, up)) * (0.62 + 1.0 * up) * fog;
    o.size = tall(u) * 0.0118 * (0.62 + 0.80 * min(1.0, up)) * 1.75 / near; o.strength = 1.0; return o;
}

// ---------------------------------------------------------------- ridges
// The last seconds of sound as country: a new ridge rises in front of you
// with every moment and goes away towards the horizon.
static float3 ridgeSky(float y, Stops stops, M m) { float up = y - 0.10; return ramp(stops, 0.03) * 0.45 + album(stops, 0.0, 0.42) * 0.42 * exp(-max(0.0, up) * 8.5) * (0.7 + 0.5 * m.level); }
struct Land { float4 position [[position]]; float3 at; float row, high, x; };
static float landAt(S s, float x, float ago) { float a = abs(x), band = 1.0 - a; float side = smoothstep(0.0, 0.62, a); float b = clamp(band * 1.04 - 0.02, 0.0, 1.0), v = 0.5 * heard(s, ago, b) + 0.25 * (heard(s, ago, b - 0.022) + heard(s, ago, b + 0.022)); return v * v * (1.3 - 0.4 * v) * (0.14 + 0.86 * side) * (1.0 - 0.45 * smoothstep(0.72, 1.0, a)); }
FRAG(wlRidgesGround, WLSceneVertex) {
    float2 p = at2(in.position, u); return finish(ridgeSky(p.y, stops, m), in.position, u);
}
VERT(wlRidgesVertex, Land) {
    // `n` is a row of quads; the first is the nearest.
    const uint across = 160; uint k = v / 6, c6 = v % 6; float2 corner = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : 0.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : 0.0);
    float back = max(0.0, float(n) + corner.y - s.info.x), x = (float(k) + corner.x) / float(across) * 2.0 - 1.0, ago = back / 40.0;
    float h = landAt(s, x, ago) * 1.25 * (0.35 + 0.65 * smoothstep(0.0, 12.0, back));
    Land o; o.at = float3(x * (3.0 + back * 0.030), h, 2.55 - back * 0.068); o.row = back + s.info.x; o.high = h; o.x = x;
    Cam c = look(float3(0.0, 1.10, 3.2), float3(0.0, 0.58, -2.0), 1.45, u); o.position = seen(c, o.at); return o;
}
FRAG(wlRidgesFragment, Land) {
    float w = fwidth(in.row), line = 1.0 - smoothstep(0.0, 1.25, abs(fract(in.row / 2.0 + 0.5) - 0.5) * 2.0 / max(w, 1e-4) * 0.72); line = mix(line, 0.42, smoothstep(0.35, 1.1, w));
    float3 nx = normalize(cross(dfdx(in.at), dfdy(in.at))); if (nx.y < 0.0) nx = -nx;
    float light = clamp(dot(nx, normalize(float3(-0.4, 0.55, 0.5))), 0.0, 1.0), far = exp(-max(0.0, 0.6 - in.at.z) * 0.27);
    float high = clamp(in.high * 1.25, 0.0, 1.0); float3 ink = ramp(stops, 0.34 + 0.62 * high);
    float3 c = ramp(stops, 0.10 + 0.25 * high) * (0.12 + 0.35 * light) + ink * line * (0.42 + 0.95 * high);
    c = mix(ridgeSky(0.10, stops, m), c, far); return finish(c, in.position, u);
}

// ---------------------------------------------------------------- blocks
// A floor of blocks. The sound comes up in the middle and travels outwards,
// low notes one side and high the other, as a wave through a crowd.
struct Block { float4 position [[position]]; float3 normal; float2 face; float high, under, ink; float3 at; };
constant int blockWide = 124, blockDeep = 116;
static float blockHigh(int2 g, S s) { float2 q = float2(g) - float2(float(blockWide) * 0.5 - 0.5, float(blockDeep) * 0.5); float r = length(q * float2(0.86, 1.0)), a = fract(atan2(q.x, -q.y) / 6.2831853 + 0.36 + r * 0.013 + 0.05 * sin(r * 0.13) + 0.10 * (noise1(q * 0.07 + 5.0) - 0.5)); float x = a < 0.62 ? a / 0.62 : (1.0 - a) / 0.38;
    float v = heard(s, r * 0.024, clamp(x * 0.96 + 0.02, 0.0, 1.0)); return pow(smoothstep(0.34, 1.10, v), 1.5) * (1.0 - 0.40 * smoothstep(10.0, 58.0, r)); }
VERT(wlBlocksVertex, Block) {
    int2 g = int2(int(n) % blockWide, int(n) / blockWide); float h = blockHigh(g, s) * 7.0 + 0.16 * hash1(float2(g));
    uint face = v / 6, c6 = v % 6; float2 f = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : -1.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : -1.0); float3 p, nrm;
    if (face == 0) { p = float3(f.x, 1.0, -f.y); nrm = float3(0, 1, 0); } else if (face == 1) { p = float3(f.x, f.y, 1.0); nrm = float3(0, 0, 1); }
    else { float side = face == 2 ? 1.0 : -1.0; p = float3(side, f.y, -f.x * side); nrm = float3(side, 0, 0); }
    float3 at = float3(float(g.x) - float(blockWide) * 0.5 + 0.5, 0, float(g.y) - float(blockDeep) * 0.5); float3 w = at + float3(p.x * 0.462, p.y > 0.0 ? h : -1.6, p.z * 0.462); w.xz = turn2(w.xz, 0.42); nrm.xz = turn2(nrm.xz, 0.42);
    Cam c = look(float3(0.0, 40.0, 36.0), float3(0.0, 0.0, 1.0), 2.2, u);
    Block o; o.position = seen(c, w); o.normal = nrm; o.face = f; o.high = h / 7.0; o.at = w; o.ink = hash1(float2(g) + 3.0);
    float around = max(max(blockHigh(g + int2(1, 0), s), blockHigh(g + int2(-1, 0), s)), blockHigh(g + int2(0, 1), s)) * 7.0; o.under = clamp((around - w.y) * 0.5, 0.0, 1.0); return o;
}
FRAG(wlBlocksGround, WLSceneVertex) { return finish(ramp(stops, 0.0) * 0.3, in.position, u); }
FRAG(wlBlocksFragment, Block) {
    float3 key = normalize(float3(-0.45, 0.8, 0.42)); float light = max(0.0, dot(in.normal, key));
    float3 ink = ramp(stops, 0.20 + 0.74 * in.high + 0.05 * (in.ink - 0.5));
    float2 e = 1.0 - abs(in.face); float edge = in.normal.y > 0.5 ? smoothstep(0.10, 0.02, min(e.x, e.y)) : smoothstep(0.06, 0.0, e.x) * 0.5;
    float3 c = ink * (0.16 + 0.78 * light) * (1.0 - 0.62 * in.under) + ink * edge * 0.28 * light;
    c *= in.normal.y > 0.5 ? 1.0 : mix(0.25, 1.0, clamp(in.at.y * 0.45 + 0.35, 0.0, 1.0));
    c *= 0.62 + 0.55 * in.high; float r = length(in.at.xz * float2(0.8, 1.0)); return finish(c * smoothstep(64.0, 24.0, r), in.position, u);
}

// ----------------------------------------------------------------- ferro
// A bead of magnetic liquid. Each spike is one note's part of the sound.
struct Bead { float4 position [[position]]; float3 at, normal, facing; float high; };
constant float spikes = 96.0;
/// How far the spikes round a direction lift the liquid there, one running
/// into the next.
static float spiked(float3 d, S s, thread float &tall) {
    float h = 0.0, y = clamp((1.0 - d.y) * 0.5 * spikes - 0.5, 0.0, spikes - 1.0); tall = 0.0; int from = max(0, int(y) - 16), to = min(int(spikes) - 1, int(y) + 17);
    for (int k = from; k <= to; k++) {
        float3 own = fibonacci(uint(k), spikes); float gone = 1.0 - acos(min(1.0, dot(d, own))) / 0.30; if (gone <= 0.0) continue;
        float x = clamp(0.5 + 0.42 * own.x + 0.22 * own.y * own.z + 0.10 * sin(float(k) * 2.4), 0.0, 1.0), loud = bandAt(s, x); loud = loud * loud * (1.4 - 0.4 * loud);
        h += loud * (0.60 * pow(gone, 4.2) + 0.10 * gone * gone * gone * (4.0 - 3.0 * gone)); tall = max(tall, loud * gone);
    }
    return h;
}
static float3 beadAt(float3 d, S s, M m, float t, thread float &tall) {
    float swell = 0.05 * sin(d.y * 3.0 + t * 0.9) * m.bass + 0.03 * sin(d.x * 4.0 - t) * m.mid, h = spiked(d, s, tall);
    for (int k = 0; k < 8; k++) { float4 e = s.hits[k]; if (e.x > 0.9 || e.y <= 0.0) continue; h += 0.05 * e.y * exp(-e.x * 5.0); }
    return d * (0.80 + swell + h);
}
VERT(wlFerroVertex, Bead) {
    // `n` is a band round the bead, drawn as one strip.
    const uint across = 360, down = 200; float2 g = float2(float(v / 2), float(n + (v & 1)));
    float a = g.x / float(across) * 6.2831853, b = (g.y / float(down)) * 3.14159265, t = u.flow * 0.5; float3 d = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b));
    float high, other; float3 p = beadAt(d, s, m, t, high); float3 side = normalize(cross(d, abs(d.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0))), up = cross(side, d); const float e = 0.012;
    float3 nrm = normalize(cross(beadAt(normalize(d + side * e), s, m, t, other) - p, beadAt(normalize(d + up * e), s, m, t, other) - p)); if (dot(nrm, d) < 0.0) nrm = -nrm;
    float spin = u.flow * 0.12, tilt = 0.45; p.xz = turn2(p.xz, spin); nrm.xz = turn2(nrm.xz, spin); p.yz = turn2(p.yz, tilt); nrm.yz = turn2(nrm.yz, tilt);
    Cam c = look(float3(0.0, 0.0, 4.6), float3(0.0), 2.6, u); Bead o; o.position = seen(c, p); o.at = p; o.normal = nrm; o.facing = normalize(c.eye - p); o.high = high; return o;
}
/// A dark studio with long lamps in the album's colours.
static float3 studio(float3 r, Stops stops, M m) {
    float3 c = album(stops, 3.0, 0.2) * 0.05 * (1.0 + r.y);
    float a = atan2(r.x, r.z); float top = smoothstep(0.55, 0.85, r.y) * smoothstep(0.9, 0.2, abs(r.x));
    float left = smoothstep(0.42, 0.18, abs(a + 1.35)) * smoothstep(0.75, 0.35, abs(r.y - 0.05)), right = smoothstep(0.30, 0.12, abs(a - 1.15)) * smoothstep(0.65, 0.3, abs(r.y - 0.1)), low = smoothstep(-0.45, -0.95, r.y);
    return c + mix(album(stops, 1.0, 0.9), float3(1.0), 0.45) * top * 1.7 + album(stops, 0.0, 0.70) * left * 1.7 + album(stops, 1.0, 0.70) * right * 1.4 + album(stops, 4.0, 0.5) * low * 0.35;
}
FRAG(wlFerroGround, WLSceneVertex) { float2 p = at2(in.position, u); float r = length(p * float2(0.8, 1.0)); return finish(album(stops, 0.0, 0.34) * 0.24 * exp(-r * r * 3.4) + ramp(stops, 0.0) * 0.4, in.position, u); }
FRAG(wlFerroFragment, Bead) {
    float3 n = normalize(in.normal), v = normalize(in.facing), r = reflect(-v, n); float fresnel = 0.10 + 0.90 * pow(1.0 - max(0.0, dot(n, v)), 4.0);
    float3 c = studio(r, stops, m) * mix(0.34, 1.0, fresnel); return finish(c, in.position, u);
}

// ----------------------------------------------------------------- paper
// Sheets of cut paper, one on another. Bass opens the hollows and the rest
// of the sound moves the edges.
static float hollow(float2 p, S s, U u) {
    float h = 0.30 + 0.50 * noise1(p * 1.5 + float2(u.flow * 0.03, 3.0)) + 0.24 * noise1(p * 3.1 - u.flow * 0.04);
    for (int k = 0; k < 6; k++) { float f = float(k); float2 o = float2(1.55 * (fract(f * 0.618 + 0.17) - 0.5) + 0.10 * sin(u.flow * 0.11 + f), 0.86 * (fract(f * 0.414 + 0.31) - 0.5) + 0.06 * cos(u.flow * 0.13 + f * 2.0));
        float loud = crisp(bandAt(s, (f + 0.5) / 6.0)); float d = length((p - o) * float2(0.9, 1.1)); h -= (0.10 + 0.62 * loud) * exp(-d * d * (16.0 - 6.0 * loud)); }
    for (int k = 0; k < 8; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float r = length(p - 0.35 * (float2(fract(e.w * 17.3), fract(e.w * 7.9)) - 0.5)) - e.x * 0.75; h += 0.09 * e.y * exp(-r * r * 90.0) * exp(-e.x * 1.6); }
    return h;
}
FRAG(wlPaperGround, WLSceneVertex) {
    float2 p = at2(in.position, u); const float sheets = 9.0; float h = hollow(p, s, u) * sheets, level = floor(h), f = h - level; float slope = length(float2(dfdx(h), dfdy(h))) + 1e-4;
    // Shade falls on a sheet from the ones above it, towards the light.
    float shade = 0.0; float2 to = float2(-0.55, 0.83); for (int k = 1; k <= 5; k++) { float reach = float(k) * 0.0075; float above = floor(hollow(p + to * reach, s, u) * sheets) - level; shade = max(shade, clamp(above, 0.0, 1.6) * (1.0 - float(k - 1) / 5.0)); }
    float x = clamp(level / sheets, 0.0, 1.0); float3 ink = ramp(stops, 0.14 + 0.80 * x); float grain = 0.94 + 0.06 * noise1(p * 420.0) + 0.05 * (noise1(p * float2(90.0, 160.0)) - 0.5);
    float rim = smoothstep(2.2, 0.6, f / slope) * 0.22; float3 c = ink * grain * (0.72 - 0.50 * shade * 0.75) + ink * rim; return finish(c, in.position, u);
}

// ---------------------------------------------------------- light trails
// A road at night, the shutter left open. The sound goes by as traffic: each
// lane is one part of it, brightest where it was loudest.
struct Trail { float4 position [[position]]; float across, lane, loud, far, bounce; };
static float3 road(float z) { return float3(-0.55 + 0.030 * z * z - 0.00072 * z * z * z, 0.10 * sin(z * 0.2), -z); }
VERT(wlLightTrailsVertex, Trail) {
    const int lanes = 44; int l = int(n) % lanes; bool wet = int(n) >= lanes; float x = (float(l) + 0.5) / float(lanes); uint k = v / 2; float z = -1.0 + pow(float(k) / 119.0, 1.7) * 30.0, side = float(v & 1) * 2.0 - 1.0;
    bool coming = l % 2 == 0; float place = (0.35 + 1.75 * hash1(float2(float(l), 3.0))) * (coming ? -1.0 : 1.0), high = 0.10 + 0.34 * hash1(float2(float(l), 8.0)) * hash1(float2(float(l), 5.0));
    float3 p = road(z), ahead = road(z + 0.1) - p, right = normalize(cross(ahead, float3(0, 1, 0))); float ago = coming ? (z + 1.0) * 0.085 : (31.0 - (z + 1.0)) * 0.035;
    ago = (z + 1.0) * (coming ? 0.10 : 0.075); float loud = crisp(heard(s, ago, x)); float w = 0.006 + 0.020 * loud + 0.0011 * (z + 1.5);
    p += right * place; p.y += (wet ? -high : high); Cam c = look(float3(-0.25, 1.35, 2.0), float3(1.10, 0.10, -7.0), 1.5, u);
    Trail o; float4 q = seen(c, p); float3 edge = p + float3(0, 1, 0) * w; float4 q2 = seen(c, edge); o.position = q; o.position.y += (q2.y / max(q2.w, 0.05) - q.y / max(q.w, 0.05)) * side * q.w * (wet ? 3.0 : 1.0) * 1.0;
    o.across = side; o.lane = x + (coming ? 0.0 : 10.0); o.loud = loud; o.far = z; o.bounce = wet ? 1.0 : 0.0; return o;
}
FRAG(wlLightTrailsGround, WLSceneVertex) { float2 p = at2(in.position, u); float3 c = ramp(stops, 0.02) * 0.45 + album(stops, 0.0, 0.36) * 0.26 * exp(-abs(p.y - 0.115) * (p.y > 0.115 ? 7.0 : 22.0)); return finish(c, in.position, u); }
FRAG(wlLightTrailsFragment, Trail) {
    bool coming = in.lane < 5.0; float x = coming ? in.lane : in.lane - 10.0; float3 ink = coming ? mix(album(stops, 1.0, 0.88), float3(1.0), 0.45) : album(stops, x < 0.5 ? 0.0 : 4.0, 0.60);
    float a = exp(-in.across * in.across * 3.5) * (0.05 + 1.5 * in.loud) * exp(-max(0.0, in.far) * 0.045); if (in.bounce > 0.5) a *= 0.16;
    half4 c = finish(ink * a, in.position, u); return half4(c.rgb, 1.0h);
}

// ------------------------------------------------------------------ sand
// Sand on a metal plate that the music shakes. It is thrown off wherever the
// plate moves and gathers where it is still, as Chladni drew it; another
// note, another figure.
struct Grain { float2 at; float high, rise; };
struct Plate { float4 figure; float mix, shake, kick, step; float wide; uint tick; float2 pad; };
static float shaken(float2 p, float2 nm) { float2 q = (p * 0.5 + 0.5) * 3.14159265; return cos(nm.x * q.x) * cos(nm.y * q.y) + cos(nm.y * q.x) * cos(nm.x * q.y); }
static float plateAt(float2 p, constant Plate &plate) { return mix(shaken(p, plate.figure.xy), shaken(p, plate.figure.zw), plate.mix); }
kernel void wlSandStep(device Grain *sand [[buffer(0)]], constant Plate &plate [[buffer(1)]], uint n [[thread_position_in_grid]]) {
    Grain g = sand[n]; float2 h = hash2(float2(float(n % 1024) + float(plate.tick % 977) * 1.37, float(n / 1024) + float(plate.tick % 611) * 2.11)), k = hash2(h * 311.7 + float2(float(n) * 0.013, 5.0));
    const float e = 0.004; float f = plateAt(g.at, plate); float2 slope = float2(plateAt(g.at + float2(e, 0), plate) - f, plateAt(g.at + float2(0, e), plate) - f) / e;
    float a = h.x * 6.2831853, far = sqrt(-2.0 * log(max(1e-4, h.y))); float2 jump = float2(cos(a), sin(a)) * far;
    // Thrown at random, as hard as the plate moves there, and on the whole downhill.
    g.at += (jump * (0.075 + abs(f)) * 0.075 * sqrt(plate.step) - clamp(f * slope, -3.0, 3.0) * 0.16 * plate.step) * plate.shake;
    if (plate.kick > 0.0 && k.x < 0.5) g.rise = max(g.rise, plate.kick * (0.35 + 0.65 * k.y) * (0.25 + abs(f)) * 0.9);
    g.high = max(0.0, g.high + g.rise * plate.step); g.rise = g.high > 0.0 ? g.rise - 3.2 * plate.step : 0.0;
    if (abs(g.at.x) > 1.0 || abs(g.at.y) > 1.0) g.at = float2(h.x, k.x) * 2.0 - 1.0;
    sand[n] = g;
}
struct Speck { float4 position [[position]]; float size [[point_size]]; float3 ink; float strength; };
static float3 onPlate(float2 at, float high) { return float3(at.x * 3.05, high, at.y * 3.05 * 0.60); }
static Cam sandCam(U u) { return look(float3(0.0, 4.4, 2.1), float3(0.0, 0.0, 0.05), 2.65, u); }
vertex Dot wlSandShadow(uint n [[instance_id]], U u [[buffer(0)]], const device Grain *sand [[buffer(4)]]) { Grain g = sand[n]; Dot o; o.position = seen(sandCam(u), onPlate(g.at + float2(0.0030 + g.high * 0.25, 0.0036 + g.high * 0.15), 0.0)); o.size = tall(u) * 0.0040 * (1.0 + g.high * 3.0); o.ink = 0.0; o.strength = 0.55 / (1.0 + g.high * 10.0); return o; }
vertex Dot wlSandVertex(uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], const device Grain *sand [[buffer(4)]]) {
    Grain g = sand[n]; float2 h = hash2(float2(float(n % 512), float(n / 512))); Dot o; o.position = seen(sandCam(u), onPlate(g.at, g.high)); o.size = tall(u) * (0.0022 + 0.0016 * h.x) * (1.0 + g.high * 0.6);
    float light = 0.75 + 0.35 * (0.5 - 0.5 * g.at.x) + 0.5 * (h.y - 0.5); o.ink = ramp(stops, 0.62 + 0.34 * h.y) * light; o.strength = 1.0; return o;
}
FRAG(wlSandGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float brushed = noise1(float2(p.x * 3.0, p.y * 700.0)) * 0.6 + noise1(float2(p.x * 9.0 + 4.0, p.y * 330.0)) * 0.4; float shine = exp(-pow((p.x + 0.35 + p.y * 0.3) * 1.5, 2.0));
    float3 c = ramp(stops, 0.10) * (0.32 + 0.16 * brushed) + mix(album(stops, 0.0, 0.42), float3(0.5), 0.35) * shine * (0.10 + 0.07 * brushed); return finish(c * (1.0 - 0.5 * dot(p, p)), in.position, u);
}
