#include <metal_stdlib>
using namespace metal;

// The visualisers in the album's colours, drawn by Lunalyr's own Metal view
// (`ShaderBackgroundRenderer`) in the passes `SceneProgram` lists. Each picks
// its colours from the cover's five, in linear light, and is made of the
// sound itself (`WLSound`): the spectrum now and over the last four seconds,
// the instruments apart, the tune the voice has sung, and every hit with its
// age. Without System audio a slow swell stands in. In all of them a kick
// strikes from the middle, a snare bursts or scatters something, hats
// glitter, the bass moves what is large, the voice is something bright that
// goes as high as the note, and chords set the light.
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
    float kick, snare, hat, bass, vocal, pad, pitch, rise;  // the instruments apart; how high the lead is
    float2 melody[160];    // the tune, row by row: how high, how strong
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

/// The tune `ago` seconds back: how high (0...1) and how strong.
static float2 tune(S s, float ago) { float r = clamp(ago * 40.0 - s.info.x, 0.0, 157.0); int k = int(r), a = (int(s.info.y) - k + 320) % 160, b = (a + 159) % 160; return mix(s.melody[a], s.melody[b], r - float(k)); }
/// A camera that breathes, and leans in a little on a kick.
static Cam alive(Cam c, U u, S s, float much) { float far = length(c.eye); c.focal *= 1.0 + 0.045 * much * s.kick; c.eye += (c.x * sin(u.flow * 0.21) * 0.030 + c.y * sin(u.flow * 0.27 + 1.0) * 0.020) * far * much; return c; }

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
    // The bass swells the deep clouds; the voice is a light that climbs and falls among them.
    float2 tip = float2(1.05 * sin(u.flow * 0.23) , mix(-0.62, 0.62, s.pitch)); float dv = length((p + (float2(a, b) - 0.5) * 0.8 - tip) * float2(0.8, 1.0));
    float3 sung = mix(album(stops, 1.0, 0.92), float3(1.0), 0.35) * s.vocal * (0.85 * exp(-dv * dv * 7.0) + 0.25 * exp(-dv * 2.2)) * (0.25 + body);
    inside += 0.75 * s.bass * exp(-pow(length(p - float2(0.0, -0.45)) * 0.9, 2.0) * 1.6);
    // A snare is lightning somewhere inside.
    float bolt = 0.0;
    for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 0.5 || e.y <= 0.0) continue; float2 o = float2((fract(e.w * 17.3) - 0.5) * 2.2, (fract(e.w * 7.9) - 0.5) * 1.1), q = p - o; float ang = e.w * 40.0; q = turn2(q, ang);
        float path = q.x + 0.16 * (noise1(float2(q.y * 7.0, e.w * 90.0)) - 0.5) + 0.06 * (noise1(float2(q.y * 23.0, e.w * 50.0)) - 0.5); float reach = smoothstep(0.55, 0.15, abs(q.y)), flick = e.y * exp(-e.x * 9.0) * (0.65 + 0.35 * sin(e.x * 90.0));
        bolt += flick * (reach * 0.010 / (abs(path) + 0.006) + 0.55 * exp(-dot(q, q) * 5.0)); }
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 2.2 || e.y <= 0.0) continue; float r = length(p + (float2(b, a) - 0.5) * 1.1) - e.x * 0.95; inside += 0.55 * e.y * exp(-r * r * 9.0) * exp(-e.x * 1.4); }
    c *= 1.0 + 1.1 * inside; c += album(stops, a * 6.0 + 0.5, 0.72) * inside * inside * (0.05 + 0.55 * body * body) * smoothstep(0.30, 0.62, dust);
    c += sung + mix(album(stops, 2.0, 0.9), float3(1.0), 0.6) * bolt * (0.30 + 0.9 * body);
    // Hats bring up the finest of the gas.
    c += album(stops, 1.0, 0.88) * s.hat * 0.85 * pow(smoothstep(0.52, 0.80, layers<3>(p * 9.0 + float2(b, a) * 3.0 + s.hits[16].w * 3.0)), 2.0) * body;
    c *= 1.0 + 0.22 * s.pad;
    return finish(c, in.position, u);
}

// ----------------------------------------------------------------- waves
// Range behind range of swell, each in its own colour, the far ones pale.
SCENE(wlWaves) {
    float2 p = at2(in.position, u); float3 pale = album(stops, 1.0, 0.8);
    float3 c = mix(pale * 0.62, album(stops, 0.0, 0.42) * 0.6, smoothstep(0.02, 0.55, p.y)) + mix(pale, float3(1.0), 0.4) * (0.30 + 0.55 * s.vocal) * exp(-(7.0 - 2.0 * s.vocal) * length(p - float2(0.30, 0.10 + 0.30 * s.pitch)));
    for (int k = 0; k < 7; k++) {
        float n = float(k), near = n / 6.0, t = u.flow * (0.10 + 0.16 * near) + m.drive * 0.12;
        float band = k < 2 ? m.treble : k < 5 ? m.mid : m.bass, high = 0.020 + 0.050 * near + (0.030 + 0.045 * near) * band, k1 = mix(5.2, 1.7, near);
        float crest = 0.13 - 0.105 * n + high * (sin(p.x * k1 + t + n * 2.1) + 0.45 * sin(p.x * k1 * 2.3 - t * 1.4 + n) + 0.20 * sin(p.x * k1 * 5.1 + t * 2.1 + n * 4.0));
        // Each range carries its own octave across the screen, running along it.
        float across = p.x / (u.size.x / u.size.y) + 0.5, part = 1.0 - near, look = clamp(part * 0.82 + 0.16 * (0.5 + 0.5 * sin(across * 6.2831853 * (0.8 + 0.25 * n) + n * 1.9)), 0.0, 1.0); band = heard(s, across * 0.55, look); crest += (0.018 + 0.052 * near) * band * band * (0.55 + 0.45 * sin(p.x * k1 * 3.3 - m.drive * 0.8 + n * 3.0));
        crest += near * near * (0.060 * s.bass * sin(p.x * 1.3 - u.flow * 0.5 + n) + 0.085 * s.kick * exp(-pow((p.x - 0.5 * sin(n * 5.0)) * 1.6, 2.0)));
        // A snare throws spray off the crests, a hat a glint along them.
        float over = p.y - crest; if (over > 0.0 && over < 0.10) { float spray = 0.0; for (int j = 8; j < 11; j++) { float4 e = s.hits[j]; if (e.x > 0.7 || e.y <= 0.0) continue; float2 cell = floor(float2(p.x * 210.0, (over - e.x * 0.09 + e.x * e.x * 0.10) * 210.0) + e.w * 99.0); spray += e.y * step(0.90, hash1(cell + n * 7.0)) * exp(-e.x * 4.0) * smoothstep(0.075 * min(1.0, e.x * 8.0), 0.0, over); } c += pale * spray * (0.35 + 0.8 * near); }
        float d = crest - p.y; if (d < 0.0) continue;
        float3 ink = album(stops, 0.4 + n * 0.62, mix(0.62, 0.26, near)) * mix(0.9, 0.62, near);
        ink = mix(ink, pale * 0.6, 0.55 * (1.0 - near) * (1.0 - near));
        c = mix(c, ink * (0.62 + 0.55 * exp(-d * 13.0)) + pale * 0.42 * exp(-d * 95.0) * (0.55 + 0.9 * band + 3.0 * s.hat * pow(noise1(float2(p.x * 26.0 + n * 9.0 - u.time * 3.0, n)), 5.0)), smoothstep(0.0, 0.0022, d));
    }
    return finish(c, in.position, u);
}

// -------------------------------------------------------------- wormhole
// Down a turning tunnel of light, towards its far end.
SCENE(wlWormhole) {
    float2 p = at2(in.position, u) - 0.05 * float2(sin(u.flow * 0.11), cos(u.flow * 0.13)); float r = length(p) + 1e-3, a = atan2(p.y, p.x) / 6.28318;
    r *= 1.0 - 0.13 * s.bass * sin(a * 6.28318 * 3.0 + u.flow * 0.7) * smoothstep(0.05, 0.5, r); float deep = 0.30 / r, t = u.flow * 0.32 + m.drive * 0.8, z = deep + t, twist = a + deep * 0.055 + u.flow * 0.008;
    // Seamless round the tunnel: the noise is read off a cylinder.
    float2 round = float2(cos(twist * 6.28318), sin(twist * 6.28318));
    float wall = layers<4>(round * 1.7 + float2(z * 0.55, -z * 0.35)), fine = layers<3>(round * 4.0 + float2(z * 1.2, z * 0.9) + 7.0);
    float fog = exp(-deep * 0.34), body = smoothstep(0.30, 0.72, wall);
    // The sound goes away down it: low notes at the foot, high ones overhead.
    float part = 0.5 + 0.5 * sin(twist * 6.2831853 + 0.9 * sin(deep * 0.5 + u.flow * 0.1)), gone = heard(s, clamp((deep - 0.3) * 0.16, 0.0, 3.8), 0.06 + 0.88 * part); gone = gone * gone * (1.4 - 0.4 * gone);
    float3 c = album(stops, wall * 5.0 + z * 0.12, 0.56) * (0.10 + 0.75 * body * (0.6 + 0.8 * fine)) * fog;
    float n = 56.0, line = floor(twist * n), f = fract(twist * n) - 0.5, h = hash1(float2(line - n * floor(line / n), 3.0));
    float streak = step(0.62, h) * exp(-f * f * 30.0) * pow(fract(z * (0.10 + 0.12 * h) + h * 9.0), 5.0) * smoothstep(1.0, 0.90, fract(z * (0.10 + 0.12 * h) + h * 9.0)) * 1.5;
    c += mix(album(stops, h * 5.0, 0.85), float3(1.0), 0.4) * streak * fog * (0.55 + 3.2 * s.hat + 0.6 * m.treble);
    // The tune winds away down the wall as a ribbon of light; a snare lights whole staves of it.
    float2 note = tune(s, clamp((deep - 0.25) * 0.20, 0.0, 3.8)); float place = fract(0.12 + 0.62 * note.x + deep * 0.03 + u.flow * 0.01), off = abs(fract(a + 0.5 - place) - 0.5);
    c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.4) * note.y * exp(-pow(off * 26.0, 2.0)) * fog * 1.5 * smoothstep(0.05, 0.14, r);
    { float ray = a * 30.0, own = hash1(float2(floor(ray), floor(s.hits[8].w * 97.0))), f1 = fract(ray) - 0.5; c += album(stops, 2.0, 0.85) * s.snare * step(0.66, own) * exp(-f1 * f1 * 26.0) * fog * (0.5 + 0.9 * own) * smoothstep(0.05, 0.25, r); }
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
constant uint ballDots = 17000;
VERT(wlPulseVertex, Dot) {
    Cam c = alive(look(float3(0.0, 0.55, 4.6), float3(0.0), 2.0, u), u, s, 1.0); Dot o; float own = hash1(float2(float(n % 997), float(n / 997)));
    if (n >= ballDots) {
        // The ring round it is the whole spectrum, low at the front to high behind, both ways round.
        uint k = n - ballDots; float a = (float(k % 420) + 0.5) / 420.0, lane = float(k / 420), x = abs(a * 2.0 - 1.0), v = heard(s, lane * 0.035, 1.0 - x); v = v * v * (1.5 - 0.5 * v);
        float radius = 1.62 + lane * 0.055, turn = a * 6.2831853 + 1.5708 + u.flow * 0.05; float3 p = float3(cos(turn) * radius, 0.34 * v * (1.0 - lane / 26.0) - 0.05, sin(turn) * radius); p.xy = turn2(p.xy, 0.20);
        o.position = seen(c, p); o.ink = ramp(stops, 0.30 + 0.66 * v) * (0.35 + 1.1 * v + 0.25 * s.pad); o.size = tall(u) * (0.0026 + 0.0034 * v) * 4.6 / o.position.w; o.strength = clamp(0.30 + v, 0.0, 1.0) * (1.0 - lane / 22.0); return o;
    }
    float3 d = fibonacci(n, float(ballDots)); d.xz = turn2(d.xz, u.flow * 0.14);
    float out = 0.0;
    for (int k = 0; k < 8; k++) {
        float f = float(k), x = (f + 0.5) / 8.0, a = f * 2.399 + 0.4; float3 way = normalize(float3(cos(a), sin(f * 1.7) * 0.8, sin(a)));
        out += crisp(bandAt(s, x)) * sin(dot(d, way) * (2.4 + f * 2.8) + u.flow * (0.5 + 0.2 * f) + f * 2.0) * (0.20 / (1.0 + 0.34 * f));
    }
    out += 0.17 * s.bass * sin(d.y * 2.6 + d.x * 1.4 + u.flow * 0.9);
    // The voice is a band round it, as high as the note.
    float belt = exp(-pow((d.y - mix(-0.80, 0.80, s.pitch)) * 6.5, 2.0)) * s.vocal; out += belt * (0.24 + 0.05 * sin(atan2(d.z, d.x) * 14.0 - u.flow * 7.0));
    float ring = 0.0, spray = 0.0;
    for (int k = 0; k < 5; k++) { float4 h = s.hits[k]; if (h.x > 1.6 || h.y <= 0.0) continue; float front = acos(clamp(dot(d, aim(h.w, 0.0)), -1.0, 1.0)) - h.x * 2.6; ring += h.y * exp(-front * front * 38.0) * exp(-h.x * 1.6); }
    // A snare knocks a third of the dots off, and they fall back.
    for (int k = 8; k < 12; k++) { float4 h = s.hits[k]; if (h.x > 1.1 || h.y <= 0.0) continue; float part = fract(own * 7.0 + h.w); if (part < 0.34) spray += h.y * (0.25 + 2.2 * part) * h.x * 3.6 * exp(-h.x * 3.6); }
    float spark = s.hat * step(0.90, fract(own * 13.0 + s.hits[16].w * 7.0));
    float3 p = d * (0.86 + 0.13 * s.kick + out + 0.20 * ring + spray + 0.10 * spark); o.position = seen(c, p); float facing = dot(d, normalize(c.eye - p)), front = smoothstep(-0.9, 0.7, facing);
    float high = clamp(0.32 + out * 1.9 + 0.35 * ring, 0.0, 1.0);
    float3 ink = mix(ramp(stops, 0.28 + 0.60 * high + 0.25 * ring), album(stops, 2.0, 0.80), clamp(spray * 2.2, 0.0, 0.85)); ink = mix(ink, mix(album(stops, 1.0, 0.93), float3(1.0), 0.4), clamp(belt * 0.9 + spark, 0.0, 1.0));
    o.ink = ink * (0.22 + 0.95 * front * front) * (0.65 + 0.6 * high + 0.8 * ring + 1.2 * spark + 0.5 * belt);
    o.size = tall(u) * (0.0036 + 0.0030 * high + 0.0030 * ring + 0.0040 * spark) * 4.6 / o.position.w * mix(0.65, 1.0, front); o.strength = mix(0.35, 1.0, front); return o;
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
    float lit, h = pool(q, s, lit);
    // The bass is a long swell under it all, and the voice a boat: it steers by the tune and leaves its wake.
    float swell = sin(q.x * 0.9 + q.y * 0.7 - u.flow * 1.1) * (0.085 * s.bass + 0.03 * s.pad); h += swell; lit += max(0.0, swell) * 1.6; float wake = 0.0;
    for (int k = 0; k < 26; k++) { float ago = float(k) * 0.075; float2 note = tune(s, ago), at = float2(mix(-3.6, 3.6, note.x), 0.75 - ago * 1.5), d2 = q - at; float wide = 0.055 + ago * 0.13; float d = abs(length(d2) - ago * 0.42); wake += note.y * exp(-d * d / (wide * wide)) * exp(-ago * 1.2) * (k == 0 ? 2.2 : 0.42); }
    h += wake * 0.075; lit += wake * 0.55;
    // Its splash: a snare throws a crown of drops up.
    float leap = 0.0; for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 0.75 || e.y <= 0.0) continue; float2 at = float2((fract(e.w * 17.3 + 0.13) - 0.5) * 6.0, -0.4 - (fract(e.w * 7.9) - 0.5) * 3.6); float d = abs(length(q - at) - 0.16 - e.x * 0.55); float own = hash1(g + e.w * 31.0); if (d < 0.10 && own > 0.45) leap = max(leap, e.y * own * (e.x * 3.4 - e.x * e.x * 4.6)); }
    h += max(0.0, leap); lit += leap * 1.2;
    Cam c = alive(look(float3(0.0, 1.9, 3.0), float3(0.0, 0.10, -0.65), 1.65, u), u, s, 0.7); float3 p = float3(q.x, h, q.y);
    Dot o; o.position = seen(c, p); float near = o.position.w, fog = exp(-max(0.0, near - 2.8) * 0.36);
    float up = clamp(lit * 1.1, 0.0, 1.6);
    o.ink = mix(ramp(stops, 0.34 + 0.64 * min(1.0, up)), album(stops, 2.0, 0.82), clamp(leap * 2.0 + wake * 0.9, 0.0, 0.85)) * (0.80 + 1.35 * up + 1.3 * s.hat * step(0.965, hash1(g + floor(s.hits[16].w * 91.0)))) * fog;
    o.size = tall(u) * 0.0130 * (0.62 + 0.80 * min(1.0, up)) * 1.75 / near; o.strength = 1.0; return o;
}

// ---------------------------------------------------------------- ridges
// The last seconds of sound as country: a new ridge rises in front of you
// with every moment and goes away towards the horizon.
static float3 ridgeSky(float y, Stops stops, M m) { float up = y - 0.10; return ramp(stops, 0.03) * 0.45 + album(stops, 0.0, 0.42) * 0.42 * exp(-max(0.0, up) * 8.5) * (0.7 + 0.5 * m.level); }
struct Land { float4 position [[position]]; float3 at; float row, high, x; };
static float landAt(S s, float x, float ago) { float a = abs(x), band = 1.0 - a; float side = smoothstep(0.0, 0.62, a); float b = clamp(band * 1.04 - 0.02, 0.0, 1.0), v = 0.5 * heard(s, ago, b) + 0.25 * (heard(s, ago, b - 0.022) + heard(s, ago, b + 0.022)); return v * v * (1.3 - 0.4 * v) * (0.14 + 0.86 * side) * (1.0 - 0.45 * smoothstep(0.72, 1.0, a)); }
FRAG(wlRidgesGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = ridgeSky(p.y, stops, m) * (0.8 + 0.6 * s.pad);
    // The tune is written across the sky, now at the right.
    float wide = u.size.x / u.size.y, ago = (0.46 - p.x / wide) * 4.0; if (ago > 0.0 && ago < 3.8) { float2 note = tune(s, ago), next = tune(s, ago + 0.03); float y = 0.17 + 0.27 * note.x, slope = (next.x - note.x) * 0.27 / (0.03 * wide / 4.0), d = abs(p.y - y) / sqrt(1.0 + slope * slope), fade = note.y * smoothstep(3.8, 2.0, ago);
        c += (mix(album(stops, 1.0, 0.92), float3(1.0), 0.35) * smoothstep(0.0050, 0.0018, d) * 1.4) * fade; }
    return finish(c, in.position, u);
}
VERT(wlRidgesVertex, Land) {
    // `n` is a row of quads; the first is the nearest.
    const uint across = 160; uint k = v / 6, c6 = v % 6; float2 corner = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : 0.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : 0.0);
    float back = max(0.0, float(n) + corner.y - s.info.x), x = (float(k) + corner.x) / float(across) * 2.0 - 1.0, ago = back / 40.0;
    float h = landAt(s, x, ago) * 1.25 * (0.35 + 0.65 * smoothstep(0.0, 12.0, back));
    // A kick runs away down the valley as a step in the ground, the bass heaves the near of it, a snare cracks peaks up at the sides.
    for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; if (e.x > 2.0 || e.y <= 0.0) continue; float d = back - e.x * 78.0; h += 0.20 * e.y * exp(-d * d / 26.0) * exp(-e.x * 0.8); }
    h += 0.14 * s.bass * (0.5 + 0.5 * cos(x * 5.0)) * exp(-back * 0.03);
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 0.6 || e.y <= 0.0) continue; float at = (fract(e.w * 17.3) < 0.5 ? -1.0 : 1.0) * (0.45 + 0.45 * fract(e.w * 7.9)), row = 14.0 + 60.0 * fract(e.w * 31.0); h += 0.95 * e.y * exp(-pow((x - at) * 16.0, 2.0) - pow((back - row) / 7.0, 2.0)) * exp(-e.x * 5.0); }
    Land o; o.at = float3(x * (3.0 + back * 0.030), h, 2.55 - back * 0.068); o.row = back + s.info.x; o.high = h; o.x = x;
    Cam c = alive(look(float3(0.0, 1.10, 3.2), float3(0.0, 0.58, -2.0), 1.45, u), u, s, 0.6); o.position = seen(c, o.at); return o;
}
FRAG(wlRidgesFragment, Land) {
    float w = fwidth(in.row), line = 1.0 - smoothstep(0.0, 1.25, abs(fract(in.row / 2.0 + 0.5) - 0.5) * 2.0 / max(w, 1e-4) * 0.72); line = mix(line, 0.42, smoothstep(0.35, 1.1, w));
    float3 nx = normalize(cross(dfdx(in.at), dfdy(in.at))); if (nx.y < 0.0) nx = -nx;
    float light = clamp(dot(nx, normalize(float3(-0.4, 0.55, 0.5))), 0.0, 1.0), far = exp(-max(0.0, 0.6 - in.at.z) * 0.27);
    float high = clamp(in.high * 1.25, 0.0, 1.0); float3 ink = ramp(stops, 0.34 + 0.62 * high);
    float3 c = ramp(stops, 0.10 + 0.25 * high) * (0.12 + 0.35 * light) + ink * line * (0.42 + 0.95 * high + 2.6 * s.hat * step(0.90, hash1(float2(floor(in.x * 80.0), floor(in.row * 0.5) + floor(s.hits[16].w * 77.0)))));
    float ran = 0.0; for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; float d = in.row - e.x * 78.0; ran += e.y * exp(-d * d / 10.0) * exp(-e.x * 0.8); } c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.4) * line * ran * 1.1;
    c = mix(ridgeSky(0.10, stops, m), c, far); return finish(c, in.position, u);
}

// ---------------------------------------------------------------- blocks
// A floor of blocks. The sound comes up in the middle and travels outwards,
// low notes one side and high the other, as a wave through a crowd.
struct Block { float4 position [[position]]; float3 normal; float2 face; float high, under, ink; float3 at; };
constant int blockWide = 124, blockDeep = 116;
static float blockHigh(int2 g, S s) { float2 q = float2(g) - float2(float(blockWide) * 0.5 - 0.5, float(blockDeep) * 0.5); float r = length(q * float2(0.86, 1.0)), a = fract(atan2(q.x, -q.y) / 6.2831853 + 0.36 + r * 0.013 + 0.05 * sin(r * 0.13) + 0.10 * (noise1(q * 0.07 + 5.0) - 0.5)); float x = a < 0.62 ? a / 0.62 : (1.0 - a) / 0.38;
    float v = heard(s, r * 0.024, clamp(x * 0.96 + 0.02, 0.0, 1.0)); float h = 0.72 * pow(smoothstep(0.30, 1.10, v), 1.6) * (1.0 - 0.40 * smoothstep(10.0, 58.0, r));
    // The bass lifts the middle; a kick is a ring out from it.
    h += 0.42 * s.bass * exp(-r * r / 420.0); for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 1.5 || e.y <= 0.0) continue; float d = r - 4.0 - e.x * 46.0; h += 0.62 * e.y * exp(-d * d / 26.0) * exp(-e.x * 1.5); }
    // A snare throws up blocks here and there, and the voice draws its tune across the floor.
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 0.8 || e.y <= 0.0) continue; if (hash1(float2(g) + floor(e.w * 91.0)) > 0.93) h += 1.05 * e.y * e.x * 9.0 * exp(-e.x * 8.0); }
    float2 note = tune(s, clamp((50.0 - q.x) * 0.030, 0.0, 3.6)); float off = q.y - mix(26.0, -30.0, note.x); h += 0.80 * note.y * exp(-off * off / 4.5);
    return h; }
VERT(wlBlocksVertex, Block) {
    int2 g = int2(int(n) % blockWide, int(n) / blockWide); float h = blockHigh(g, s) * 7.0 + 0.16 * hash1(float2(g));
    uint face = v / 6, c6 = v % 6; float2 f = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : -1.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : -1.0); float3 p, nrm;
    if (face == 0) { p = float3(f.x, 1.0, -f.y); nrm = float3(0, 1, 0); } else if (face == 1) { p = float3(f.x, f.y, 1.0); nrm = float3(0, 0, 1); }
    else { float side = face == 2 ? 1.0 : -1.0; p = float3(side, f.y, -f.x * side); nrm = float3(side, 0, 0); }
    float3 at = float3(float(g.x) - float(blockWide) * 0.5 + 0.5, 0, float(g.y) - float(blockDeep) * 0.5); float3 w = at + float3(p.x * 0.462, p.y > 0.0 ? h : -1.6, p.z * 0.462); w.xz = turn2(w.xz, 0.42); nrm.xz = turn2(nrm.xz, 0.42);
    Cam c = alive(look(float3(14.0 * sin(u.flow * 0.05), 40.0, 36.0), float3(0.0, 0.0, 1.0), 2.2, u), u, s, 0.8);
    Block o; o.position = seen(c, w); o.normal = nrm; o.face = f; o.high = h / 7.0; o.at = w; o.ink = hash1(float2(g) + 3.0);
    float around = max(max(blockHigh(g + int2(1, 0), s), blockHigh(g + int2(-1, 0), s)), blockHigh(g + int2(0, 1), s)) * 7.0; o.under = clamp((around - w.y) * 0.5, 0.0, 1.0); return o;
}
FRAG(wlBlocksGround, WLSceneVertex) { return finish(ramp(stops, 0.0) * 0.3, in.position, u); }
FRAG(wlBlocksFragment, Block) {
    float3 key = normalize(float3(-0.45, 0.8, 0.42)); float light = max(0.0, dot(in.normal, key));
    float3 ink = mix(ramp(stops, 0.20 + 0.74 * in.high + 0.05 * (in.ink - 0.5)), album(stops, 2.0, 0.40 + 0.35 * in.high), 0.55 * step(0.86, in.ink)); if (in.normal.y > 0.5) ink += mix(album(stops, 1.0, 0.95), float3(1.0), 0.5) * s.hat * 1.3 * step(0.955, fract(in.ink * 17.0 + s.hits[16].w * 5.0));
    float2 e = 1.0 - abs(in.face); float edge = in.normal.y > 0.5 ? smoothstep(0.10, 0.02, min(e.x, e.y)) : smoothstep(0.06, 0.0, e.x) * 0.5;
    float3 c = ink * (0.16 + 0.78 * light) * (1.0 - 0.62 * in.under) + ink * edge * 0.28 * light;
    c *= in.normal.y > 0.5 ? 1.0 : mix(0.25, 1.0, clamp(in.at.y * 0.45 + 0.35, 0.0, 1.0));
    c *= 0.50 + 0.50 * in.high; float r = length(in.at.xz * float2(0.8, 1.0)); return finish(c * smoothstep(64.0, 24.0, r), in.position, u);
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
    float swell = 0.15 * sin(d.y * 2.6 + t * 1.6) * s.bass + 0.03 * sin(d.x * 4.0 - t) * m.mid, h = spiked(d, s, tall);
    // The voice draws a crest out of it, towards where the note is high or low; hats shiver the skin.
    float v = -0.9 + 1.8 * s.pitch; float3 to = normalize(float3(sin(t * 0.45) * 0.8, v, cos(t * 0.45) * 0.8)); float near = max(0.0, dot(d, to)); h += s.vocal * (0.34 * pow(near, 14.0) + 0.16 * pow(near, 5.0));
    h += 0.008 * s.hat * sin(d.x * 30.0 + t * 40.0) * sin(d.y * 27.0 - t * 33.0);
    float3 p = d * (0.74 + swell + h); p *= float3(1.0 + 0.13 * s.kick, 1.0 - 0.17 * s.kick, 1.0 + 0.13 * s.kick); return p;
}
VERT(wlFerroVertex, Bead) {
    // `n` is a band round the bead, drawn as one strip.
    const uint across = 360, down = 200; float2 g = float2(float(v / 2), float(n + (v & 1)));
    float a = g.x / float(across) * 6.2831853, b = (g.y / float(down)) * 3.14159265, t = u.flow * 0.5; float3 d = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b));
    float high, other; float3 p = beadAt(d, s, m, t, high); float3 side = normalize(cross(d, abs(d.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0))), up = cross(side, d); const float e = 0.012;
    float3 nrm = normalize(cross(beadAt(normalize(d + side * e), s, m, t, other) - p, beadAt(normalize(d + up * e), s, m, t, other) - p)); if (dot(nrm, d) < 0.0) nrm = -nrm;
    float spin = u.flow * 0.12, tilt = 0.45; p.xz = turn2(p.xz, spin); nrm.xz = turn2(nrm.xz, spin); p.yz = turn2(p.yz, tilt); nrm.yz = turn2(nrm.yz, tilt);
    Cam c = alive(look(float3(0.0, 0.0, 4.6), float3(0.0), 2.6, u), u, s, 1.0); Bead o; o.position = seen(c, p); o.at = p; o.normal = nrm; o.facing = normalize(c.eye - p); o.high = high; return o;
}
/// Drops a snare shakes off it, that fall back in.
vertex Bead wlFerroDrops(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    uint k = n / 12, strip = n % 12; float4 e = s.hits[8 + k % 3]; float2 h = hash2(float2(float(k) + 3.0, floor(e.w * 97.0))); float t = e.x, life = 0.95; float3 way = normalize(float3(h.x * 2.0 - 1.0, h.y * 1.4 - 0.5, 0.35 + fract(h.x * 7.0)));
    float out = 0.72 + 3.1 * t * (0.45 + 0.55 * h.y) * exp(-t * 0.9) - 2.3 * t * t, size = e.y * (0.030 + 0.050 * fract(h.y * 9.0)) * smoothstep(life, 0.55, t) * step(t, life) * smoothstep(0.0, 0.05, t);
    float a = float(v / 2) / 20.0 * 6.2831853, b = float(strip + (v & 1)) / 12.0 * 3.14159265; float3 d = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b)); Cam c = alive(look(float3(0.0, 0.0, 4.6), float3(0.0), 2.6, u), u, s, 1.0);
    float3 p = way * max(out, 0.0) + d * size * float3(1.0, 1.0 + 0.5 * exp(-t * 6.0), 1.0); Bead o; o.position = seen(c, p); o.at = p; o.normal = d; o.facing = normalize(c.eye - p); o.high = 0.0; if (size < 0.002) o.position = float4(0, 0, 2, 1); return o;
}
/// A dark studio with long lamps in the album's colours.
static float3 studio(float3 r, Stops stops, M m) {
    float3 c = album(stops, 3.0, 0.2) * 0.05 * (1.0 + r.y);
    float a = atan2(r.x, r.z); float top = smoothstep(0.55, 0.85, r.y) * smoothstep(0.9, 0.2, abs(r.x));
    float left = smoothstep(0.42, 0.18, abs(a + 1.35)) * smoothstep(0.75, 0.35, abs(r.y - 0.05)), right = smoothstep(0.30, 0.12, abs(a - 1.15)) * smoothstep(0.65, 0.3, abs(r.y - 0.1)), low = smoothstep(-0.45, -0.95, r.y);
    return c + mix(album(stops, 1.0, 0.9), float3(1.0), 0.45) * top * (1.4 + 0.6 * m.hat) + album(stops, 0.0, 0.70) * left * 1.7 + album(stops, 1.0, 0.70) * right * (0.9 + 1.0 * m.level) + album(stops, 4.0, 0.5) * low * 0.35;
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
    h -= 0.30 * s.bass * exp(-dot(p - float2(-0.15, -0.12), p - float2(-0.15, -0.12)) * 5.0);
    for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 0.9 || e.y <= 0.0) continue; float2 o = float2((fract(e.w * 17.3) - 0.5) * 1.5, (fract(e.w * 7.9) - 0.5) * 0.8), d = p - o; float star = 0.15 * (0.75 + 0.5 * fract(e.w * 23.0)); h -= 0.62 * e.y * smoothstep(star, star * 0.55, length(d)) * smoothstep(0.0, 0.05, e.x) * exp(-e.x * 3.4); }
    float wide = u.size.x / u.size.y, ago = (0.5 - p.x / wide) * 3.4; float2 note = tune(s, clamp(ago, 0.0, 3.7)); float strip = p.y - mix(-0.38, 0.38, note.x); h += 0.34 * note.y * smoothstep(0.050, 0.030, abs(strip));
    for (int k = 0; k < 6; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float r = length(p - 0.35 * (float2(fract(e.w * 17.3), fract(e.w * 7.9)) - 0.5)) - e.x * 0.75; h += 0.09 * e.y * exp(-r * r * 90.0) * exp(-e.x * 1.6); }
    return h;
}
FRAG(wlPaperGround, WLSceneVertex) {
    float2 p = at2(in.position, u); const float sheets = 9.0; float h = hollow(p, s, u) * sheets, level = floor(h), f = h - level; float slope = length(float2(dfdx(h), dfdy(h))) + 1e-4;
    // Shade falls on a sheet from the ones above it, towards the light.
    float shade = 0.0; float2 to = float2(-0.55, 0.83); for (int k = 1; k <= 5; k++) { float reach = float(k) * 0.0075; float above = floor(hollow(p + to * reach, s, u) * sheets) - level; shade = max(shade, clamp(above, 0.0, 1.6) * (1.0 - float(k - 1) / 5.0)); }
    float x = clamp(level / sheets, 0.0, 1.0); float3 ink = mix(ramp(stops, 0.14 + 0.80 * x), album(stops, level * 1.0 + 0.5, mix(0.26, 0.74, x)), 0.55);
    float2 cell = floor(p * 26.0), f2 = fract(p * 26.0) - 0.5; float punched = 0.0; for (int k = 16; k < 20; k++) { float4 e = s.hits[k]; if (e.x > 0.5 || e.y <= 0.0) continue; punched = max(punched, step(0.955, hash1(cell + floor(e.w * 83.0))) * e.y * exp(-e.x * 5.0)); } float grain = 0.94 + 0.06 * noise1(p * 420.0) + 0.05 * (noise1(p * float2(90.0, 160.0)) - 0.5);
    float rim = smoothstep(2.2, 0.6, f / slope) * 0.22; float3 c = ink * grain * (0.72 - 0.50 * shade * 0.75) + ink * rim; c = mix(c, mix(album(stops, 1.0, 0.95), float3(1.0), 0.4), smoothstep(0.36 * sqrt(punched), 0.30 * sqrt(punched), length(f2)) * step(0.02, punched)); return finish(c * (0.92 + 0.14 * s.pad), in.position, u);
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
    ago = (z + 1.0) * (coming ? 0.10 : 0.075); float loud = crisp(heard(s, ago, x)); if (l == 0) { float2 note = tune(s, (z + 1.0) * 0.085); place = mix(-1.9, 1.9, note.x); high = 0.42; loud = note.y * 1.15; } // One rider weaves by the tune.
    for (int j = 0; j < 4; j++) { float4 e = s.hits[coming ? j : 8 + j]; if (e.x > 1.4 || e.y <= 0.0) continue; float d = z - (coming ? 26.0 - e.x * 24.0 : e.x * 24.0); loud += 0.95 * e.y * exp(-d * d / 6.0) * step(0.35, hash1(float2(float(l), 4.0))); }
    float w = 0.006 + 0.020 * loud + 0.0011 * (z + 1.5);
    p += right * place; p.y += (wet ? -high : high); Cam c = alive(look(float3(-0.25, 1.35 + 0.10 * s.bass, 2.0), float3(1.10, 0.10, -7.0), 1.5, u), u, s, 0.6);
    Trail o; float4 q = seen(c, p); float3 edge = p + float3(0, 1, 0) * w; float4 q2 = seen(c, edge); o.position = q; o.position.y += (q2.y / max(q2.w, 0.05) - q.y / max(q.w, 0.05)) * side * q.w * (wet ? 3.0 : 1.0) * 1.0;
    o.across = side; o.lane = x + (coming ? 0.0 : 10.0); o.loud = loud; o.far = z; o.bounce = wet ? 1.0 : 0.0; return o;
}
FRAG(wlLightTrailsGround, WLSceneVertex) { float2 p = at2(in.position, u); float3 c = ramp(stops, 0.02) * 0.45 + album(stops, 0.0, 0.36) * 0.26 * exp(-abs(p.y - 0.115) * (p.y > 0.115 ? 7.0 - 3.5 * s.pad : 22.0)) * (0.7 + 0.8 * s.bass);
    // The town along the horizon: each window its own part of the sound, and hats set them glittering.
    float x = p.x * 95.0, col = floor(x), tower = 0.012 + 0.050 * hash1(float2(col, 2.0)) * hash1(float2(floor(col / 5.0), 7.0)); if (p.y > 0.108 && p.y < 0.108 + tower) { float row = floor((p.y - 0.108) * 330.0), w = hash1(float2(col, row)); float v = crisp(bandAt(s, w)); c += mix(album(stops, 1.0, 0.85), album(stops, 2.0, 0.75), step(0.7, w)) * step(0.42, hash1(float2(row, col + 5.0))) * (0.06 + 0.75 * v + 1.2 * s.hat * step(0.85, fract(w * 31.0 + s.hits[16].w * 9.0))) * step(0.22, fract(x)); } return finish(c, in.position, u); }
FRAG(wlLightTrailsFragment, Trail) {
    bool coming = in.lane < 5.0; float x = coming ? in.lane : in.lane - 10.0; float3 ink = coming ? (x < 0.03 ? album(stops, 2.0, 0.85) * 1.5 : mix(album(stops, 1.0, 0.88), float3(1.0), 0.45)) : album(stops, x < 0.5 ? 0.0 : 4.0, 0.60);
    float a = exp(-in.across * in.across * 3.5) * (0.05 + 1.5 * in.loud) * exp(-max(0.0, in.far) * 0.045); if (in.bounce > 0.5) a *= 0.16;
    half4 c = finish(ink * a, in.position, u); return half4(c.rgb, 1.0h);
}

// ------------------------------------------------------------------ sand
// Sand on a metal plate that the music shakes. It is thrown off wherever the
// plate moves and gathers where it is still, as Chladni drew it; another
// note, another figure.
struct Grain { float2 at; float high, rise; };
struct Plate { float4 figure; float mix, shake, kick, step, first; uint tick; float2 pad; };
static float shaken(float2 p, float2 nm) { float2 q = (p * 0.5 + 0.5) * 3.14159265; return cos(nm.x * q.x) * cos(nm.y * q.y) + cos(nm.y * q.x) * cos(nm.x * q.y); }
static float plateAt(float2 p, constant Plate &plate) { return mix(shaken(p, plate.figure.xy), shaken(p, plate.figure.zw), plate.mix); }
kernel void wlSandStep(device Grain *sand [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= 60000) return;
    Grain g = sand[n]; float2 h = hash2(float2(float(n % 1024) + float(plate.tick % 977) * 1.37, float(n / 1024) + float(plate.tick % 611) * 2.11)), k = hash2(h * 311.7 + float2(float(n) * 0.013, 5.0));
    const float e = 0.004; float f = plateAt(g.at, plate); float2 slope = float2(plateAt(g.at + float2(e, 0), plate) - f, plateAt(g.at + float2(0, e), plate) - f) / e;
    float a = h.x * 6.2831853, far = sqrt(-2.0 * log(max(1e-4, h.y))); float2 jump = float2(cos(a), sin(a)) * far;
    // Thrown at random, as hard as the plate moves there, and on the whole downhill.
    g.at += (jump * (0.075 + abs(f)) * 0.075 * sqrt(plate.step) - clamp(f * slope, -3.0, 3.0) * 0.16 * plate.step) * plate.shake;
    // A snare flings a handful away from one spot, and a hat makes all of it hiss.
    if (plate.first > 0.5) for (int j = 8; j < 10; j++) { float4 e = s.hits[j]; if (e.x > 0.034 || e.y <= 0.0) continue; float2 from = float2(fract(e.w * 17.3), fract(e.w * 7.9)) * 1.4 - 0.7, d = g.at - from; float r = length(d) + 1e-3; if (r < 0.46) { g.at += d / r * (0.46 - r) * (0.35 + 0.6 * k.y) * e.y; g.rise = max(g.rise, (0.46 - r) * 3.2 * k.x * e.y); } }
    if (s.hat > 0.3 && k.y < 0.05) { g.rise = max(g.rise, 0.26 * s.hat); g.at += (h - 0.5) * 0.012; }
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
    float light = 0.75 + 0.35 * (0.5 - 0.5 * g.at.x) + 0.5 * (h.y - 0.5); o.ink = (h.x > 0.80 ? album(stops, 2.0, 0.78) : ramp(stops, 0.62 + 0.34 * h.y)) * light * (1.0 + 1.5 * g.high); o.strength = 1.0; return o;
}
FRAG(wlSandGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float brushed = noise1(float2(p.x * 3.0, p.y * 700.0)) * 0.6 + noise1(float2(p.x * 9.0 + 4.0, p.y * 330.0)) * 0.4; float shine = exp(-pow((p.x + 0.35 + p.y * 0.3) * 1.5, 2.0));
    float3 c = ramp(stops, 0.10) * (0.32 + 0.16 * brushed) + mix(album(stops, 0.0, 0.42), float3(0.5), 0.35) * shine * (0.10 + 0.07 * brushed) * (0.7 + 0.9 * s.pad); float2 lamp = p - float2(mix(-0.7, 0.7, s.pitch), 0.10); c += album(stops, 1.0, 0.8) * s.vocal * (0.16 + 0.12 * brushed) * exp(-dot(lamp, lamp) * 5.0); return finish(c * (1.0 - 0.5 * dot(p, p)), in.position, u);
}

// ------------------------------------------------------------- fireworks
// Over the water at night. A kick is a great round shell, a snare a crackling
// one, hats small change between them; the voice climbs as a comet, and
// along the barges the whole spectrum stands up as fountains.
static float shoreY() { return -0.30; }
static float3 dusk(float2 p, Stops stops, S s) { return ramp(stops, 0.02) * 0.42 + album(stops, 3.0, 0.22) * 0.20 * smoothstep(0.5, -0.3, p.y) + album(stops, 0.0, 0.34) * (0.05 + 0.13 * s.pad) * exp(-abs(p.y - shoreY()) * 5.0); }
FRAG(wlFireworksGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = dusk(p, stops, s);
    // Each burst lights the smoke round it.
    for (int k = 0; k < 14; k++) { float4 e = s.hits[k]; if (e.x > 1.4 || e.y <= 0.0) continue; float2 o = float2((fract(e.w * 17.3 + 0.4) - 0.5) * 1.35, 0.02 + 0.34 * fract(e.w * 7.9)); float d = length(p - o); c += album(stops, floor(e.w * 5.0) + 0.1, 0.66) * e.y * exp(-e.x * 3.2) * (k < 8 ? 0.34 : 0.16) * exp(-d * d * 6.0) * step(shoreY(), p.y); }
    if (p.y < shoreY()) { float deep = shoreY() - p.y; float2 q = float2(p.x + (noise1(float2(p.x * 9.0, deep * 60.0 - u.flow * 1.6)) - 0.5) * 0.10 * (0.3 + deep * 4.0), shoreY() + deep); c = dusk(q, stops, s) * 0.55; for (int k = 0; k < 14; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float2 o = float2((fract(e.w * 17.3 + 0.4) - 0.5) * 1.35, 0.0); c += album(stops, floor(e.w * 5.0) + 0.1, 0.66) * e.y * exp(-e.x * 2.6) * 0.42 * exp(-pow((q.x - o.x) * 3.4, 2.0)) * (0.5 + 0.8 * noise1(float2(q.x * 30.0, deep * 170.0 - u.flow * 3.0))); }
        c += album(stops, 1.0, 0.8) * 0.10 * s.bass * smoothstep(0.10, 0.0, deep); }
    return finish(c, in.position, u);
}
/// Where a spark is `t` after its shell broke.
static float2 flung(float2 way, float reach, float drag, float fall, float t) { return way * reach * (1.0 - exp(-t * drag)) - float2(0.0, fall * t * t); }
struct Streak { float4 position [[position]]; float2 on; float3 ink; float light; };
constant uint shells = 8 * 130, cracks = 8 * 150, pops = 8 * 26, comets = 260, jets = 80 * 26;
VERT(wlFireworksVertex, Streak) {
    Streak o; o.position = float4(0, 0, 2, 1); o.on = 0.0; o.ink = 0.0; o.light = 0.0; const uint all = shells + cracks + pops + comets + jets; bool mirrored = n >= all; uint k = mirrored ? n - all : n; float2 h = hash2(float2(float(k % 971), float(k / 971) + 3.0)); float wide = u.size.x / u.size.y;
    float2 head = 0.0, tail = 0.0; float light = 0.0, thick = 0.0016; float3 ink = 0.0;
    if (k < shells + cracks + pops) {
        int kind = k < shells ? 0 : k < shells + cracks ? 1 : 2; uint per = kind == 0 ? 130 : kind == 1 ? 150 : 26, j = k - (kind == 0 ? 0 : kind == 1 ? shells : shells + cracks); float4 e = s.hits[kind * 8 + j / per]; uint own = j % per; float life = kind == 0 ? 2.0 : kind == 1 ? 1.25 : 0.55; if (e.x > life || e.y <= 0.0) return o;
        float2 centre = kind == 2 ? float2((fract(e.w * 17.3) - 0.5) * 1.6, 0.42 * fract(e.w * 7.9)) : float2((fract(e.w * 17.3 + 0.4) - 0.5) * 1.35, 0.04 + 0.30 * fract(e.w * 7.9)), hh = hash2(float2(float(own) + 1.0, e.w * 61.0)); float hue = floor(e.w * 5.0) + 0.1, gone = 1.0 - e.x / life;
        float a = hh.x * 6.2831853, up = hh.y * 2.0 - 1.0; float3 ball = float3(cos(a) * sqrt(1.0 - up * up), up, sin(a) * sqrt(1.0 - up * up));
        if (kind == 0) {
            // A round shell, some with a heart of another colour, some rings.
            float form = fract(e.w * 29.0); bool heart = own % 4 == 0; float2 way = form > 0.66 ? float2(cos(float(own) / 130.0 * 6.2831853), 0.42 * sin(float(own) / 130.0 * 6.2831853)) : ball.xy; float reach = (heart ? 0.17 : 0.36) * (0.62 + 0.50 * e.y); head = centre + flung(way, reach, 3.2, 0.075, e.x); tail = centre + flung(way, reach, 3.2, 0.075, form > 0.66 && !heart ? e.x * 0.84 : max(0.0, e.x - 0.05 - 0.16 * gone));
            light = pow(gone, 1.5) * (0.75 + 0.5 * fract(hh.x * 13.0)) * (e.x > 1.1 ? 0.55 + 0.9 * step(0.5, fract(hh.y * 17.0 + floor(e.x * 22.0) * 0.37)) : 1.0); light *= 0.06 + 0.94 * smoothstep(0.02, 0.24, e.x); // (All of them lie on each other as it breaks.)
            ink = mix(album(stops, heart ? hue + 2.0 : hue, 0.74), float3(1.0), 0.65 * exp(-e.x * 4.5)); thick = 0.0021;
        } else if (kind == 1) {
            // A crackling one: short bright bits that go out at random.
            float reach = 0.26 * (0.25 + 0.75 * fract(hh.x * 9.0)) * (0.6 + 0.6 * e.y); float t = e.x; head = centre + flung(ball.xy, reach, 5.0, 0.12, t); float2 bit = float2(cos(a * 7.0), sin(a * 7.0)) * 0.010; tail = head - bit; light = 1.5 * gone * step(0.52, fract(hh.y * 31.0 + floor(t * 28.0) * 0.37)); ink = mix(album(stops, hue + 1.0, 0.88), float3(1.0), 0.55); thick = 0.0024;
        } else { head = centre + flung(ball.xy, 0.075, 7.0, 0.10, e.x); tail = centre + flung(ball.xy, 0.075, 7.0, 0.10, max(0.0, e.x - 0.09)); light = 1.2 * gone * gone; ink = album(stops, 1.0, 0.90); thick = 0.0017; }
    } else if (k < shells + cracks + pops + comets) {
        float j = float(k - shells - cracks - pops) / float(comets), ago = j * 1.9; float2 now = float2(0.34 * wide * sin((u.time - ago) * 0.45), mix(-0.10, 0.42, tune(s, ago).x)); float2 drift = (h - 0.5) * (0.004 + ago * 0.06) - float2(0.0, ago * ago * 0.03); head = now + drift; tail = head + (h.yx - 0.5) * 0.008 - float2(0.0, 0.006 + 0.010 * ago);
        light = tune(s, ago).y * exp(-ago * 1.8) * (0.7 + 0.9 * h.x) * (k % 26 == 0 ? 1.6 : 1.0); ink = mix(album(stops, 1.0, 0.90), float3(1.0), 0.6 * exp(-ago * 4.0)); thick = 0.0024 * (1.0 - 0.5 * j);
    } else {
        // Fountains, the low notes in the middle and the high ones at the ends.
        uint j = k - shells - cracks - pops - comets, jet = j % 80; float x = (float(jet) + 0.5) / 80.0, side = abs(x * 2.0 - 1.0), phase = fract(h.x + u.time * 1.15), t = phase * 0.72, v = heard(s, t * 0.8, side); v = v * v * (1.4 - 0.4 * v); float2 push = float2((h.y - 0.5) * 0.10, 1.10 * v * (0.86 + 0.14 * h.y)); float2 from = float2((x - 0.5) * wide * 1.02, shoreY());
        head = from + push * t - float2(0.0, 0.95 * t * t); float t2 = max(0.0, t - 0.055); tail = from + push * t2 - float2(0.0, 0.95 * t2 * t2); if (head.y < shoreY()) return o; light = 0.95 * (1.0 - phase) * smoothstep(0.03, 0.14, v); ink = mix(ramp(stops, 0.60 + 0.35 * v), album(stops, side * 4.0, 0.76), 0.6); thick = 0.0017;
    }
    if (mirrored) { if (head.y < shoreY()) return o; float d1 = (head.y - shoreY()) * 0.60, d2 = (max(tail.y, shoreY()) - shoreY()) * 0.60; float sway = (noise1(float2(head.x * 9.0, d1 * 60.0 - u.flow * 1.6)) - 0.5) * 0.05; head = float2(head.x + sway, shoreY() - d1 - 0.004); tail = float2(tail.x + sway * 0.7, shoreY() - d2 - 0.004); light *= 0.34 * smoothstep(0.22, 0.0, d1); thick *= 1.5; }
    if (light < 0.012) return o; float2 f = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0), way = head - tail; float long_ = max(length(way), 1e-4); way /= long_; float room = thick * 3.2; float2 at = mix(tail - way * room, head + way * room, f.y) + float2(-way.y, way.x) * f.x * room;
    o.position = float4(at.x * 2.0 / wide, at.y * 2.0, 0.0, 1.0); o.on = float2(f.x, f.y); o.ink = ink; o.light = light; return o;
}
FRAG(wlFireworksFragment, Streak) { float core = exp(-in.on.x * in.on.x * 9.0), end = smoothstep(0.0, 0.75, in.on.y) * smoothstep(1.0, 0.90, in.on.y); half4 c = finish(in.ink * in.light * core * end * 2.3 + float3(1.0) * in.light * pow(core, 5.0) * end * 0.55, in.position, u); return half4(c.rgb, 1.0h); }

// ------------------------------------------------------------------ city
// Up the avenue at night. Every building is one part of the sound, lit as
// high as it is loud.
struct Tower { float4 position [[position]]; float3 at, normal; float2 wall; float band, high, own, far; };
constant int cityWide = 26;   // (and 44 rows)
VERT(wlCityVertex, Tower) {
    int2 g = int2(int(n) % cityWide, int(n) / cityWide); float roll = u.flow * 0.55, z0 = floor(roll); float row = float(g.y) + z0; float2 h = hash2(float2(float(g.x) + 7.0, row)); float x = float(g.x) - float(cityWide) * 0.5 + 0.5; x += x < 0.0 ? -0.9 : 0.9;
    float centre = exp(-pow((abs(x) - 4.5) / 4.5, 2.0)), high = (0.7 + 3.6 * h.x * h.x * centre + 1.2 * h.y) * (1.0 + 0.05 * s.kick * step(0.5, h.y)), half_ = 0.34 + 0.10 * h.y;
    uint face = v / 6, c6 = v % 6; float2 f = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : -1.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : -1.0); float3 p, nrm;
    if (face == 0) { p = float3(f.x, 1.0, -f.y); nrm = float3(0, 1, 0); } else if (face == 1) { p = float3(f.x, f.y, 1.0); nrm = float3(0, 0, 1); } else { float side = face == 2 ? 1.0 : -1.0; p = float3(side, f.y, -f.x * side); nrm = float3(side, 0, 0); }
    float3 w = float3(x + p.x * half_, p.y > 0.0 ? high : 0.0, 3.0 - (float(g.y) - (roll - z0)) + p.z * half_);
    Cam c = alive(look(float3(0.45 * sin(u.flow * 0.17), 2.05 + 0.10 * s.bass, 4.6), float3(0.0, 1.75, -6.0), 1.45, u), u, s, 0.5);
    Tower o; o.position = seen(c, w); o.at = w; o.normal = nrm; o.wall = float2(face == 0 ? 0.0 : (f.x * 0.5 + 0.5) * 6.0, w.y * 7.0); o.high = high; o.own = h.x * 7.0 + h.y; o.far = o.position.w;
    // Low notes near the avenue, high ones out to the sides.
    o.band = clamp((abs(x) - 1.0) / 12.0 + 0.10 * (h.y - 0.5), 0.0, 1.0); return o;
}
static float3 cityFog(Stops stops, S s) { return album(stops, 0.0, 0.32) * (0.15 + 0.17 * s.pad) + ramp(stops, 0.02) * 0.25; }
FRAG(wlCityGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float up = p.y - 0.03; float3 c = mix(cityFog(stops, s), ramp(stops, 0.02) * 0.40, smoothstep(0.0, 0.42, up));
    // Searchlights: the tune turns them. A snare is lightning behind the towers.
    for (int k = 0; k < 3; k++) { float f = float(k) - 1.0, a = (tune(s, float(k) * 0.12).x - 0.5) * 1.9 + f * 0.42; float2 o = p - float2(f * 0.42, -0.02), way = float2(sin(a), cos(a)); float along = dot(o, way), off = abs(dot(o, float2(way.y, -way.x))); c += mix(album(stops, 1.0, 0.9), float3(1.0), 0.4) * s.vocal * 0.42 * smoothstep(0.012 + along * 0.075, 0.0, off) * smoothstep(0.0, 0.06, along) * exp(-along * 1.5); }
    float4 e = s.hits[8]; c += mix(album(stops, 2.0, 0.85), float3(1.0), 0.5) * s.snare * 0.30 * exp(-pow((p.x - (fract(e.w * 17.3) - 0.5) * 1.4) * 2.2, 2.0)) * smoothstep(-0.1, 0.35, up);
    if (up < 0.0) c = cityFog(stops, s); return finish(c, in.position, u);
}
FRAG(wlCityFragment, Tower) {
    float fog = exp(-max(0.0, in.far - 3.0) * 0.085); float3 wall = ramp(stops, 0.06) * 0.35 + album(stops, 0.0, 0.3) * 0.05 * (in.normal.z > 0.5 ? 1.0 : 0.5), c = wall;
    if (in.normal.y < 0.5) {
        float2 id = floor(in.wall), f = fract(in.wall); float floors = in.high * 7.0, own = hash1(id + floor(in.own * 31.0)), v = heard(s, max(0.0, in.far - 3.0) * 0.018, in.band); v = v * v * (1.4 - 0.4 * v);
        float lit = smoothstep(0.9, -0.6, id.y - floors * (0.10 + 0.95 * v)), on = step(0.22, own); float pane = smoothstep(0.10, 0.20, f.x) * smoothstep(0.90, 0.80, f.x) * smoothstep(0.16, 0.28, f.y) * smoothstep(0.86, 0.74, f.y);
        float3 lamp = own > 0.82 ? album(stops, 2.0, 0.74) : mix(album(stops, 1.0, 0.80), album(stops, 0.0, 0.66), step(0.55, own)); float glint = s.hat * step(0.90, fract(own * 19.0 + s.hits[16].w * 7.0));
        c += lamp * pane * on * (0.030 + 1.15 * lit + 2.2 * glint); c += lamp * 0.35 * exp(-pow((id.y - floors * (0.10 + 0.95 * v)) * 0.8, 2.0)) * pane;
    } else c = wall * 1.3 + album(stops, 4.0, 0.6) * s.snare * 0.5 * step(0.75, fract(in.own * 5.0));
    // A kick runs up the avenue as a light in the street.
    float run = 0.0; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float d = (3.5 - in.at.z) - e.x * 24.0; run += e.y * exp(-d * d * 0.35) * exp(-e.x * 1.1); }
    c += album(stops, 1.0, 0.78) * (run * 1.5 + 0.16 * s.bass) * exp(-in.at.y * 1.5) * exp(-max(0.0, abs(in.at.x) - 1.2) * 1.1); return finish(mix(cityFog(stops, s), c, fog), in.position, u);
}
struct Street { float4 position [[position]]; float3 at; };
VERT(wlCityStreet, Street) { float2 q = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); Cam c = alive(look(float3(0.45 * sin(u.flow * 0.17), 2.05 + 0.10 * s.bass, 4.6), float3(0.0, 1.75, -6.0), 1.45, u), u, s, 0.5); Street o; o.at = float3(q.x * 16.0, 0.0, 4.4 - q.y * 44.0); o.position = seen(c, o.at); return o; }
FRAG(wlCityStreetFragment, Street) {
    float far = 4.6 - in.at.z, fog = exp(-max(0.0, far - 3.0) * 0.085); float3 c = ramp(stops, 0.05) * 0.30; float roll = u.flow * 0.55;
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float d = (3.5 - in.at.z) - e.x * 24.0; c += album(stops, 1.0, 0.80) * e.y * exp(-d * d * 0.35) * exp(-e.x * 1.1) * exp(-pow(in.at.x / 1.4, 2.0)) * 1.4; }
    // Cars: one way white, the other red, more of them the busier the highs.
    for (int l = 0; l < 6; l++) { float f = float(l), x = (f - 2.5) * 0.34, way = l < 3 ? 1.0 : -1.0, z = in.at.z - roll + way * u.time * (2.2 + 0.5 * f), cell = floor(z / 2.3), q = fract(z / 2.3); float here = step(0.45, hash1(float2(cell, f))); float body = exp(-pow((in.at.x - x) / 0.055, 2.0)) * smoothstep(0.0, 0.02, q) * exp(-(way > 0.0 ? q : 1.0 - q) * 7.0); c += (l < 3 ? album(stops, 4.0, 0.60) : mix(album(stops, 1.0, 0.9), float3(1.0), 0.5)) * here * body * (0.55 + 1.6 * heard(s, 0.0, 0.62 + 0.06 * f)); }
    return finish(mix(cityFog(stops, s), c, fog), in.position, u);
}

// ------------------------------------------------------------- jellyfish
// Down in the dark. Each of them is one instrument: it swims when that is
// played, and the sound runs down its arms.
struct Jelly { float4 position [[position]]; float3 at, normal, facing; float2 on; float who, glow; };
struct Swimmer { float3 at; float size, beat, tilt; int part; };
static Swimmer swimmer(int i, U u, S s) {
    Swimmer w; float f = float(i), t = u.flow; float3 homes[7] = { float3(0.0, 0.10, 0.0), float3(-1.75, 0.45, -0.8), float3(1.55, 0.0, 0.3), float3(-2.6, -0.45, -2.2), float3(2.7, 0.75, -1.8), float3(-0.85, 1.05, -3.0), float3(0.95, -0.75, -2.6) }; float sizes[7] = { 0.62, 0.40, 0.42, 0.24, 0.24, 0.55, 0.20 };
    float play[7] = { s.kick, s.snare, s.vocal, s.hat, s.hat, s.pad, s.hat }; w.beat = play[i]; w.size = sizes[i]; w.at = homes[i] + float3(0.16 * sin(t * 0.21 + f * 2.0), 0.11 * sin(t * 0.33 + f * 1.3), 0.0); if (i == 2) w.at.y = mix(-0.75, 0.95, s.pitch) * 0.85; w.at.y += 0.10 * w.beat; w.tilt = 0.16 * sin(t * 0.27 + f * 3.0); w.part = i; return w;
}
static float3 bell(Swimmer w, float a, float down, float t) {
    float squeeze = 0.34 * w.beat, r = sin(min(1.0, down * 1.06) * 1.70) * (1.0 - squeeze * down * down), lobes = 1.0 + 0.045 * cos(a * 8.0) * smoothstep(0.6, 1.0, down); float y = cos(down * 1.62) * (0.80 + 0.42 * squeeze) - 0.12 * smoothstep(0.82, 1.0, down) * sin(t * 2.0 + a * 2.0) * 0.5;
    return float3(cos(a) * r * lobes, y, sin(a) * r * lobes);
}
static Cam deepCam(U u, S s) { return alive(look(float3(0.0, 0.15, 5.2), float3(0.0, 0.0, 0.0), 1.9, u), u, s, 0.45); }
FRAG(wlJellyGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = mix(ramp(stops, 0.0) * 0.32, album(stops, 0.0, 0.32) * 0.34, smoothstep(-0.55, 0.60, p.y)); float x = p.x + (0.6 - p.y) * 0.24; float rays = smoothstep(0.46, 0.80, layers<3>(float2(x * 3.4 + u.flow * 0.03, u.flow * 0.06))) * smoothstep(-0.5, 0.6, p.y);
    c += album(stops, 1.0, 0.72) * rays * (0.06 + 0.26 * s.pad); return finish(c * (1.0 + 0.28 * s.bass * smoothstep(0.4, -0.5, p.y)), in.position, u);
}
VERT(wlJellyVertex, Jelly) {
    // Furthest first: they are seen through.
    int order[7] = { 5, 6, 3, 4, 1, 0, 2 }; int i = order[n / 20]; float strip = float(n % 20), a = float(v / 2) / 56.0 * 6.2831853, down = (strip + float(v & 1)) / 20.0; Swimmer w = swimmer(i, u, s); float t = u.flow;
    float3 p = bell(w, a, down, t), side = bell(w, a + 0.03, down, t) - p, under = bell(w, a, down + 0.02, t) - p, nrm = normalize(cross(side, under)); if (dot(nrm, float3(p.x, 0.3, p.z)) < 0.0) nrm = -nrm; p.xy = turn2(p.xy, w.tilt); nrm.xy = turn2(nrm.xy, w.tilt); p = p * w.size + w.at;
    Cam c = deepCam(u, s); Jelly o; o.position = seen(c, p); o.at = p; o.normal = nrm; o.facing = normalize(c.eye - p); o.on = float2(a, down); o.who = float(i); o.glow = w.beat; return o;
}
static float3 jellyInk(float who, Stops stops) { return who < 0.5 ? album(stops, 0.0, 0.70) : who < 1.5 ? album(stops, 2.0, 0.76) : who < 2.5 ? album(stops, 1.0, 0.84) : who < 4.5 || who > 5.5 ? album(stops, 1.0, 0.80) : album(stops, 4.0, 0.62); }
FRAG(wlJellyFragment, Jelly) {
    float rim = pow(1.0 - abs(dot(normalize(in.normal), normalize(in.facing))), 2.2), veins = pow(0.5 + 0.5 * cos(in.on.x * 16.0), 14.0) * smoothstep(0.1, 0.5, in.on.y), heart = exp(-pow((in.on.y - 0.42) * 5.0, 2.0)) * (0.5 + 0.5 * cos(in.on.x * 4.0)); float far = exp(-max(0.0, in.position.w - 5.2) * 0.24);
    float3 ink = jellyInk(in.who, stops); float hem = smoothstep(0.86, 1.0, in.on.y); float3 c = ink * (0.10 + 0.75 * rim + 0.22 * veins + 0.40 * heart * (0.4 + 1.4 * in.glow) + 0.5 * hem) * (0.55 + 1.15 * in.glow) * far;
    half4 o = finish(c, in.position, u); float a = clamp(0.10 + 0.55 * rim + 0.18 * hem, 0.0, 0.75) * far; return half4(o.rgb, half(a * 0.55));
}
VERT(wlJellyArms, Jelly) {
    int order[7] = { 5, 6, 3, 4, 1, 0, 2 }; int i = order[n / 14], arm = int(n % 14); Swimmer w = swimmer(i, u, s); float f = float(arm), along = float(v / 2) / 47.0, side = float(v & 1) * 2.0 - 1.0; bool frill = arm >= 10; float a = f * (frill ? 1.57 : 0.628) + 0.3, t = u.flow;
    float3 top = frill ? float3(cos(a) * 0.18, 0.15, sin(a) * 0.18) : bell(w, a, 0.97, t); float x = frill ? 0.12 + 0.10 * (f - 10.0) : 0.16 + 0.08 * f, v1 = heard(s, along * 0.95, x), reach = (frill ? 1.7 : 2.7) * along; v1 = v1 * v1; float sway = along * (0.18 * sin(t * 1.1 - along * 5.0 + f) + 0.46 * v1 * sin(along * 13.0 - t * 5.0 + f * 1.7));
    float3 p = float3(top.x * (1.0 - 0.45 * along) + sway, top.y - reach, top.z * (1.0 - 0.45 * along) + 0.5 * sway * cos(f)); float wide = (frill ? 0.075 * (1.0 - along) * (1.0 + 0.6 * sin(along * 30.0 - t * 3.0)) : 0.012 * (1.0 - 0.7 * along)) * (1.0 + 1.4 * v1); p.x += side * wide; p.xy = turn2(p.xy, w.tilt * (1.0 + along)); p = p * w.size + w.at;
    Cam c = deepCam(u, s); Jelly o; o.position = seen(c, p); o.at = p; o.normal = float3(0, 0, 1); o.facing = float3(0, 0, 1); o.on = float2(side, along); o.who = float(i); o.glow = v1; return o;
}
FRAG(wlJellyArmsFragment, Jelly) { float far = exp(-max(0.0, in.position.w - 5.2) * 0.24), a = (1.0 - in.on.y) * (0.24 + 0.9 * in.glow) * far; half4 o = finish(jellyInk(in.who, stops) * (0.45 + 1.5 * in.glow) * far, in.position, u); a = clamp(a, 0.0, 0.85); return half4(o.rgb * half(a), half(a * 0.8)); }
VERT(wlJellyMotes, Dot) { float2 h = hash2(float2(float(n), 4.0)), k = hash2(float2(float(n), 9.0)); float3 p = float3((h.x - 0.5) * 9.0, fract(h.y + u.flow * (0.006 + 0.012 * k.x)) * 5.4 - 2.7, k.y * 5.0 - 3.5); p.x += 0.2 * sin(u.flow * 0.3 + h.x * 30.0); Cam c = deepCam(u, s); Dot o; o.position = seen(c, p); float on = s.hat * step(0.86, fract(h.x * 17.0 + s.hits[16].w * 9.0)); o.ink = mix(album(stops, 1.0, 0.8), float3(1.0), 0.4 * on) * (0.35 + 1.8 * on); o.size = tall(u) * (0.0026 + 0.0030 * k.x + 0.0040 * on) * 5.0 / o.position.w; o.strength = 0.22 + 0.7 * on; return o; }

// --------------------------------------------------------------- marbles
// Glass marbles on a drum. The big ones jump to the kick and the bass, the
// middling to the snare and the voice, the beads to the hats.
struct Marble { float4 now; float4 home; };   // height, speed, heat, turn; across, away, size, kind + its part of the sound
constant float drum = 4.45;
static float skinAt(float2 at, S s) { float r = length(at) / drum, h = 0.0; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 0.9 || e.y <= 0.0) continue; h += 0.20 * e.y * cos(r * 6.0 - e.x * 24.0) * exp(-e.x * 5.5) * (1.0 - r * r); } return h; }
kernel void wlMarbleStep(device Marble *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= 404) return; Marble b = all[n]; if (b.home.z <= 0.0) return; int kind = int(b.home.w); float own = fract(b.home.w), band = kind == 0 ? 0.02 + 0.20 * own : kind == 1 ? 0.26 + 0.42 * own : 0.70 + 0.29 * own; float2 h = hash2(float2(float(n), float(plate.tick % 1013))); float now = bandAt(s, band), was = heard(s, 0.05, band);
    if (plate.first > 0.5) {
        for (int j = kind * 8; j < kind * 8 + 2; j++) { float4 e = s.hits[j]; if (e.x > 0.034 || e.y <= 0.0) continue; float2 from = (float2(fract(e.w * 17.3), fract(e.w * 7.9)) - 0.5) * 5.0; float near = kind == 0 ? 0.70 + 0.30 * h.y : exp(-length(b.home.xy - from) * (kind == 1 ? 0.28 : 0.15)); if (b.now.x < 0.45) { b.now.y = max(b.now.y, (kind == 0 ? 4.6 : kind == 1 ? 6.0 : 4.2) * e.y * near * (0.65 + 0.6 * h.x)); b.now.z = max(b.now.z, near * e.y); } }
        // And whenever its own part of the sound comes up.
        if (now - was > 0.20 && b.now.x < 0.05) { b.now.y = max(b.now.y, (now - was) * (kind == 0 ? 3.6 : 5.6)); b.now.z = max(b.now.z, now); }
    }
    b.now.y -= 14.0 * plate.step; b.now.x += b.now.y * plate.step; b.now.w += b.now.y * plate.step * 1.4; if (b.now.x < 0.0) { b.now.x = 0.0; b.now.y = b.now.y < -0.7 ? -b.now.y * 0.45 : 0.0; } b.now.z += (0.60 * now * now - b.now.z) * (1.0 - exp(-plate.step / 0.20)); all[n] = b;
}
static Cam trayCam(U u, S s) { float a = u.flow * 0.045; return alive(look(float3(8.3 * sin(a) * 0.35, 5.2, 7.6), float3(0.0, 0.35, 0.15), 2.05, u), u, s, 0.5); }
FRAG(wlMarblesGround, WLSceneVertex) { float2 p = at2(in.position, u); float r = length((p - float2(0.0, -0.05)) * float2(0.55, 1.0)); return finish((album(stops, 3.0, 0.20) * 0.20 + album(stops, 0.0, 0.30) * (0.05 + 0.08 * s.pad) * exp(-r * r * 3.0)), in.position, u); }
struct Skin { float4 position [[position]]; float3 at, normal; float rim; };
VERT(wlDrumVertex, Skin) {
    // 40 rings of skin, then the rim: up its inside, over and down.
    float a = float(v / 2) / 96.0 * 6.2831853; Skin o; Cam c = trayCam(u, s); float3 p, nrm = float3(0, 1, 0); if (n < 40) { float r = (float(n) + float(v & 1)) / 40.0 * drum; float2 q = float2(cos(a), sin(a)) * r; p = float3(q.x, skinAt(q, s), q.y); o.rim = 0.0; } else { float t = (float(n - 40) + float(v & 1)) / 10.0 * 3.14159265 * 1.15 - 0.2; float2 k = float2(-cos(t), sin(t)); float r = drum + 0.16 + 0.16 * k.x; p = float3(cos(a) * r, 0.02 + 0.22 * k.y, sin(a) * r); nrm = float3(cos(a) * k.x, k.y, sin(a) * k.x); o.rim = 1.0; }
    o.position = seen(c, p); o.at = p; o.normal = nrm; return o;
}
FRAG(wlDrumFragment, Skin) {
    float3 key = normalize(float3(-0.5, 0.75, 0.5)); if (in.rim > 0.5) { float3 nrm = normalize(in.normal); float shine = pow(max(0.0, dot(nrm, normalize(key + float3(0, 0.45, 0.8)))), 40.0); return finish(album(stops, 1.0, 0.62) * (0.14 + 0.50 * max(0.0, dot(nrm, key))) + float3(1.0) * shine * 0.7, in.position, u); }
    float r = length(in.at.xz) / drum; float3 nrm = normalize(cross(dfdx(in.at), dfdy(in.at))); if (nrm.y < 0.0) nrm = -nrm; float wave = 0.0; for (int k = 0; k < 3; k++) { float4 e = s.hits[k]; if (e.x > 0.8 || e.y <= 0.0) continue; float d = r - e.x * 1.7; wave += e.y * exp(-d * d * 90.0) * exp(-e.x * 3.0); }
    float3 c = album(stops, 3.0, 0.30) * (0.16 + 0.45 * max(0.0, dot(nrm, key))) + album(stops, 0.0, 0.42) * (0.10 + 0.35 * s.bass) * exp(-r * r * 2.2) + album(stops, 1.0, 0.75) * wave * 0.45; c *= 0.92 + 0.08 * noise1(in.at.xz * 40.0); return finish(c * (1.0 - 0.45 * r * r), in.position, u);
}
vertex Dot wlMarbleShadow(uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]], const device Marble *all [[buffer(4)]]) { Marble b = all[n]; Dot o; o.position = float4(0, 0, 2, 1); o.size = 1.0; o.ink = 0.0; o.strength = 0.0; if (b.home.z <= 0.0) return o; float y = b.now.x; Cam c = trayCam(u, s); o.position = seen(c, float3(b.home.x + b.home.z * 0.30 + y * 0.35, skinAt(b.home.xy, s) + 0.01, b.home.y - b.home.z * 0.10 + y * 0.10)); o.size = tall(u) * b.home.z * 1.35 * c.focal / o.position.w * (1.0 + 0.6 * y); o.strength = 0.62 / (1.0 + 2.2 * y); return o; }
fragment half4 wlSoftFragment(Dot in [[stage_in]], float2 at [[point_coord]]) { float d = length((at - 0.5) * float2(2.0, 3.0)); return half4(0.0h, 0.0h, 0.0h, half(in.strength * smoothstep(1.0, 0.15, d))); }
struct Ball { float4 position [[position]]; float size [[point_size]]; float3 ink; float heat, own, px; };
vertex Ball wlMarblesVertex(uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], const device Marble *all [[buffer(4)]]) {
    Marble b = all[n]; Ball o; o.position = float4(0, 0, 2, 1); o.size = 1.0; o.px = 1.0; o.ink = 0.0; o.heat = 0.0; o.own = 0.0; if (b.home.z <= 0.0) return o; int kind = int(b.home.w); Cam c = trayCam(u, s); float3 p = float3(b.home.x, b.home.z + b.now.x + skinAt(b.home.xy, s), b.home.y); o.position = seen(c, p); o.size = tall(u) * b.home.z * c.focal / o.position.w; o.px = o.size; float h = hash1(float2(float(n), 6.0));
    o.ink = kind == 0 ? album(stops, h < 0.6 ? 0.0 : 4.0, 0.48) : kind == 1 ? album(stops, h < 0.45 ? 2.0 : h < 0.75 ? 0.0 : 4.0, 0.60) : album(stops, h < 0.6 ? 1.0 : 2.0, 0.76); o.heat = clamp(b.now.z, 0.0, 1.2); o.own = h + b.now.w; return o;
}
fragment half4 wlMarblesFragment(Ball in [[stage_in]], float2 at [[point_coord]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    float2 q = (at - 0.5) * 2.0; q.y = -q.y; float d = length(q), soft = clamp(3.0 / max(in.px, 3.0), 0.01, 0.5), a = smoothstep(1.0, 1.0 - soft, d); if (a < 0.01) discard_fragment(); float z = sqrt(max(0.0, 1.0 - d * d)); float3 nrm = float3(q, z), key = normalize(float3(-0.5, 0.75, 0.6)); float lit = max(0.0, dot(nrm, key)), rim = pow(1.0 - z, 3.0);
    // Glass: dark where the light goes in, bright where it comes out, a twist of colour inside.
    float2 swirl = turn2(q, in.own * 6.0); float twist = smoothstep(0.30, 0.0, abs(swirl.y - 0.35 * sin(swirl.x * 3.0))) * (1.0 - d), through = pow(max(0.0, dot(nrm, normalize(float3(0.55, -0.7, 0.35)))), 2.0);
    float3 c = in.ink * (0.06 + 0.26 * lit + 0.85 * through + 1.30 * in.heat * (0.25 + 0.75 * z)) + mix(in.ink, float3(1.0), 0.45) * twist * (0.30 + 0.9 * in.heat); float shine = smoothstep(0.965, 0.990, dot(nrm, normalize(key + float3(0, 0, 1))));
    c += shine * 0.95 + rim * album(stops, 1.0, 0.7) * 0.28; half4 o = finish(c, in.position, u); return half4(o.rgb * half(a), half(a));
}

// ----------------------------------------------------------------- flock
// Starlings at dusk, thousands of them. The music is the wind they turn on.
struct Bird { float4 at, way; };
static float3 airflow(float3 p, float t) { return float3(noise1(p.yz * 0.9 + float2(t, 3.0)) - noise1(p.zy * 0.9 + float2(5.0, -t)), noise1(p.zx * 0.9 + float2(-t, 11.0)) - noise1(p.xz * 0.9 + float2(2.0, t)), noise1(p.xy * 0.9 + float2(t, 17.0)) - noise1(p.yx * 0.9 + float2(-t, 7.0))); }
kernel void wlFlockStep(device Bird *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= 26000) return; Bird b = all[n]; float2 h = hash2(float2(float(n % 991), float(n / 991))), k = hash2(h * 91.0 + 3.0); float t = float(plate.tick) / 60.0;
    if (b.way.w < 0.5) { b.at = float4((h.x - 0.5) * 1.6, (h.y - 0.5) * 0.7, (k.x - 0.5) * 0.9, k.y); b.way = float4(0.6, 0.0, 0.2, 1.0); }
    // Where the flock is making for: the voice takes it up and down. Each
    // bird keeps a place in it, and the whole of it turns, stretches and folds.
    float lag = h.x * 0.9, tt = t - lag; float3 to = float3(0.95 * sin(tt * 0.50) + 0.35 * sin(tt * 1.13), 0.10 + mix(-0.30, 0.55, tune(s, lag).x) * (0.35 + 0.65 * tune(s, lag).y) + 0.16 * sin(tt * 0.71), 0.35 * cos(tt * 0.43));
    float a = k.y * 6.2831853, up = h.y * 2.0 - 1.0, r = pow(k.x, 0.62); float3 place = float3(cos(a) * sqrt(1.0 - up * up), up, sin(a) * sqrt(1.0 - up * up)) * r; place *= float3(0.95 + 0.25 * sin(t * 0.37), 0.34 + 0.12 * cos(t * 0.53) + 0.10 * s.pad, 0.55) * (0.74 + 0.30 * s.bass);
    float twist = t * 0.55 + place.x * 1.9; place.yz = turn2(place.yz, twist); place.xy = turn2(place.xy, 0.55 * sin(t * 0.41)); place += (airflow(place * 2.2 + float3(0, 0, t * 0.16), t * 0.30)) * 0.30;
    for (int j = 0; j < 3; j++) { float4 e = s.hits[j]; if (e.x < 1.0 && e.y > 0.0) { float d = r - e.x * 1.7; place *= 1.0 + 0.62 * e.y * exp(-d * d * 14.0) * exp(-e.x * 1.3); } float4 f = s.hits[8 + j]; if (f.x < 0.9 && f.y > 0.0) { float half_ = fract(k.x * 7.0 + f.w * 3.0) < 0.5 ? 1.0 : -1.0; place.y += half_ * f.y * 0.95 * f.x * exp(-f.x * 3.4); place.x += half_ * f.y * 0.55 * f.x * exp(-f.x * 3.4); } }
    float3 d = to + place - b.at.xyz; float3 v = b.way.xyz + (d * 26.0 - b.way.xyz * 6.4 + (float3(k, h.y) - 0.5) * s.hat * 26.0) * plate.step; float speed = length(v); v *= min(speed, 4.2) / max(speed, 1e-3); b.way.xyz = v; b.at.xyz += v * plate.step; b.at.w += plate.step * (6.0 + 5.0 * k.x + 9.0 * s.hat); all[n] = b;
}
FRAG(wlFlockGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float up = clamp(p.y + 0.5, 0.0, 1.0); float3 low = mix(album(stops, 1.0, 0.80), float3(1.0), 0.10), high = album(stops, 0.0, 0.46), c = mix(low * 0.80, high * 0.55, smoothstep(0.05, 0.95, up)); float2 sun = p - float2(-0.42 + 0.0, -0.20); c += mix(low, float3(1.0), 0.5) * (0.42 + 0.35 * s.pad) * exp(-length(sun) * 3.4) + mix(low, float3(1.0), 0.6) * 0.9 * smoothstep(0.066, 0.058, length(sun));
    float cloud = layers<4>(float2(p.x * 1.4 + u.flow * 0.02, p.y * 5.5 + 3.0)); c = mix(c, mix(low, album(stops, 2.0, 0.6), 0.6) * 0.75, 0.55 * smoothstep(0.46, 0.78, cloud) * smoothstep(-0.35, 0.1, p.y));
    // The far shore carries the spectrum as a line of trees.
    float x = p.x / (u.size.x / u.size.y) + 0.5, v = heard(s, 0.0, abs(x * 2.0 - 1.0)), tree = 0.018 + 0.085 * v * v * (0.75 + 0.25 * noise1(float2(p.x * 160.0, 2.0))) + 0.010 * noise1(float2(p.x * 60.0, 1.0)); float shore = -0.375 + tree; c = mix(c, album(stops, 3.0, 0.16) * 0.35, smoothstep(0.002, -0.002, p.y - shore));
    if (p.y < -0.375) { float deep = -0.375 - p.y; float rip = noise1(float2(p.x * 7.0, deep * 90.0 - u.flow * 1.2)); c = mix(low * 0.62, high * 0.40, smoothstep(0.0, 0.14, deep)) * (0.72 + 0.35 * rip + 0.25 * s.bass * rip) + low * 0.5 * exp(-pow((p.x + 0.42) * 6.0, 2.0)) * rip; } return finish(c, in.position, u);
}
struct Wing { float4 position [[position]]; float dark; };
vertex Wing wlFlockVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]], const device Bird *all [[buffer(4)]]) {
    Bird b = all[n]; float3 way = normalize(b.way.xyz + float3(0.05, 0.0, 0.0)), side = normalize(cross(way, float3(0, 1, 0))), up = cross(side, way); float flap = 0.55 * sin(b.at.w * 3.0), size = 0.0105 + 0.005 * hash1(float2(float(n), 2.0)); uint k = v % 3; float w = v < 3 ? 1.0 : -1.0; float3 p = b.at.xyz + (k == 0 ? way * size * 0.9 : k == 1 ? -way * size * 0.6 : side * w * size * 1.55 + up * flap * size * 1.4 - way * size * 0.3);
    Cam c = alive(look(float3(0.0, -0.20, 4.4), float3(0.0, 0.16, 0.0), 2.05, u), u, s, 0.4); Wing o; o.position = seen(c, p); o.dark = clamp(1.25 - (o.position.w - 2.6) * 0.22, 0.35, 1.0); return o;
}
FRAG(wlFlockFragment, Wing) { half4 c = finish(album(stops, 3.0, 0.14) * 0.22, in.position, u); return half4(c.rgb * half(in.dark), half(in.dark)); }
