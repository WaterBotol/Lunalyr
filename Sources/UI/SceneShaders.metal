#include <metal_stdlib>
using namespace metal;

// The visualisers in the album's colours, drawn by Lunalyr's own Metal view
// (`ShaderBackgroundRenderer`) in the passes `SceneProgram` lists. Each picks
// its colours from the cover's five, in linear light, and is made of the
// sound itself (`WLSound`): the spectrum now and over the last six seconds,
// the instruments apart, the tune the voice has sung, and every hit with its
// age, all on springs (`SceneSound`), so nothing in a scene jumps. `u.flow`
// runs with the music: slowly through a quiet passage, fast through a full
// one. A kick pushes outwards from the middle, hats glint, the bass moves what
// is large and slow, the voice is something bright that goes as high as the
// note, and chords set the light.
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
    float drive;    // how far the music has carried the scene; it never jumps
    float spare;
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
/// An OKLab colour in linear light: its own hue, with its lightness drawn to
/// what the scene asks for. Gold in the shade is amber: kept at its own hue
/// it would be olive.
static float3 lit(float3 c, float light) {
    float own = c.x; c.x = mix(own, light, 0.8); c.yz *= clamp(c.x / max(own, 0.2), 0.7, 1.5);
    float turn = -1.25 * max(0.0, 0.80 - c.x) * smoothstep(0.80, 0.96, c.z / max(length(c.yz), 1e-3)), x = cos(turn), y = sin(turn);
    c.yz = float2(c.y * x - c.z * y, c.y * y + c.z * x); return linearLab(c);
}
/// One of the album's colours, `t` of them round, at `light` (OKLab).
static float3 album(Stops stops, float t, float light) {
    t = fract(t / 5.0) * 5.0; int k = int(t); float f = smoothstep(0.0, 1.0, t - float(k));
    float3 c = mix(stops[k % 5].xyz, stops[(k + 1) % 5].xyz, f);
    return lit(c, light);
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
    float4 hits[24];       // age, strength, kind (0 kick, 1 snare, 2 hat), its own 0...1
    float4 info;           // how far into the next row, the newest row, how full the music is, how far it has carried the scene
    float kick, snare, hat, bass, vocal, pad, pitch, rise;  // the instruments apart; how high the lead is
    float2 melody[160];    // the tune, row by row: how high, how strong
    float history[160 * 64];
};
typedef constant WLSound &S;
static float bandAt(S s, float x) { x = clamp(x, 0.0, 1.0) * 63.0; int k = int(x); return mix(s.bands[k], s.bands[min(63, k + 1)], x - float(k)); }
/// Rows of history a second (`SceneSound.rate`).
constant float rowRate = 26.0;
static float rowAt(S s, int back, float x) { if (back < 0) return bandAt(s, x); int r = (int(s.info.y) - min(back, 158) + 320) % 160; x = clamp(x, 0.0, 1.0) * 63.0; int k = int(x);
    return mix(s.history[r * 64 + k], s.history[r * 64 + min(63, k + 1)], x - float(k)); }
/// How loud band `x` (0 low, 1 high) was `ago` seconds back.
static float heard(S s, float ago, float x) { float r = max(0.0, ago) * rowRate - s.info.x; int k = int(floor(r)); return mix(rowAt(s, k, x), rowAt(s, k + 1, x), r - floor(r)); }
/// How brightly what is numbered `own` (0...1) glints: `share` of them light
/// up with each of the last hats, and go out again softly.
static float glint(S s, float own, float share) {
    float g = 0.0; for (int k = 16; k < 20; k++) { float4 e = s.hits[k]; if (e.x > 0.9 || e.y <= 0.0) continue; g = max(g, e.y * step(1.0 - share, fract(own * 17.0 + e.w * 7.3)) * smoothstep(0.0, 0.09, e.x) * exp(-e.x * 4.5)); }
    return g;
}
/// Peaks stand out of the bed of sound under them.
static float crisp(float v) { return v * v * (1.6 - 0.6 * v); }

/// The album's colours from dark to light: four of them on the way, and
/// nearly white at the very top.
static float3 ramp(Stops stops, float x) {
    x = clamp(x, 0.0, 1.0); float3 a = album(stops, 3.0, 0.17) * 0.5, b = album(stops, 0.0, 0.42), c = album(stops, 2.0, 0.57), d = album(stops, 1.0, 0.74), e = mix(album(stops, 1.0, 0.93), float3(1.0), 0.35);
    return x < 0.30 ? mix(a, b, smoothstep(0.0, 0.30, x)) : x < 0.55 ? mix(b, c, smoothstep(0.30, 0.55, x)) : x < 0.80 ? mix(c, d, smoothstep(0.55, 0.80, x)) : mix(d, e, smoothstep(0.80, 1.0, x));
}
/// Its colours round (`t`, 0...1 through all five and back to the first),
/// each as light as `x` asks: where something is says which colour it has,
/// and how loud it is how bright.
static float3 tint(Stops stops, float t, float x) { x = clamp(x, 0.0, 1.0); return mix(album(stops, fract(t) * 5.0, 0.30 + 0.52 * x) * (0.45 + 0.75 * x), float3(1.0), 0.40 * smoothstep(0.82, 1.0, x)); }
/// A dark ground that goes from one of them to another across the screen.
static float3 ground(Stops stops, float2 p) { return mix(album(stops, 3.0, 0.20) * 0.24, album(stops, 2.0, 0.24) * 0.26, smoothstep(-0.8, 0.8, p.x + p.y * 0.5)) + album(stops, 4.0, 0.24) * 0.07 * smoothstep(0.1, 0.6, -p.y); }
/// What moves a scene's pieces on by one step (`SceneBodies.Plate`): `first`
/// is 1 on the first of a frame's steps, which is when a hit lands.
struct Plate { float step, first; uint tick; float pad; };
struct Cam { float3 eye, x, y, z; float focal, aspect; };
static Cam look(float3 eye, float3 at, float focal, U u) { Cam c; c.eye = eye; c.z = normalize(eye - at); c.x = normalize(cross(float3(0, 1, 0), c.z)); c.y = cross(c.z, c.x); c.focal = focal; c.aspect = u.size.x / u.size.y; return c; }
static float4 seen(Cam c, float3 p) { float3 d = p - c.eye; float z = -dot(d, c.z), n = 0.05, f = 80.0; return float4(dot(d, c.x) * c.focal / c.aspect, dot(d, c.y) * c.focal, (z - n) * f / (f - n), z); }
static float tall(U u) { return u.size.y * u.pixelScale.y; }
struct Dot { float4 position [[position]]; float size [[point_size]]; float3 ink; float strength; };

#define SCENE(name) fragment half4 name##Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]])

/// The tune `ago` seconds back: how high (0...1) and how strong.
static float2 tune(S s, float ago) { float r = clamp(ago * rowRate - s.info.x, 0.0, 157.0); int k = int(r), a = (int(s.info.y) - k + 320) % 160, b = (a + 159) % 160; return mix(s.melody[a], s.melody[b], r - float(k)); }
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
        float path = q.x + 0.16 * (noise1(float2(q.y * 7.0, e.w * 90.0)) - 0.5) + 0.06 * (noise1(float2(q.y * 23.0, e.w * 50.0)) - 0.5); float reach = smoothstep(0.55, 0.15, abs(q.y)), flick = e.y * exp(-e.x * 5.0);
        bolt += flick * (reach * 0.010 / (abs(path) + 0.006) + 0.55 * exp(-dot(q, q) * 5.0)); }
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 2.2 || e.y <= 0.0) continue; float r = length(p + (float2(b, a) - 0.5) * 1.1) - e.x * 0.95; inside += 0.55 * e.y * exp(-r * r * 9.0) * exp(-e.x * 1.4); }
    c *= 1.0 + 1.1 * inside; c += album(stops, a * 6.0 + 0.5, 0.72) * inside * inside * (0.05 + 0.55 * body * body) * smoothstep(0.30, 0.62, dust);
    c += sung + mix(album(stops, 2.0, 0.9), float3(1.0), 0.6) * bolt * (0.30 + 0.9 * body);
    // Hats bring up the finest of the gas.
    c += album(stops, 1.0, 0.88) * s.hat * 0.85 * pow(smoothstep(0.52, 0.80, layers<3>(p * 9.0 + float2(b, a) * 3.0 + u.flow * 0.08)), 2.0) * body;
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
        float across = p.x / (u.size.x / u.size.y) + 0.5, part = 1.0 - near, look = clamp(part * 0.82 + 0.16 * (0.5 + 0.5 * sin(across * 6.2831853 * (0.8 + 0.25 * n) + n * 1.9)), 0.0, 1.0); band = heard(s, across * 0.55, look); crest += (0.018 + 0.052 * near) * band * band * (0.55 + 0.45 * sin(p.x * k1 * 3.3 - m.drive * 0.4 + n * 3.0));
        crest += near * near * (0.060 * s.bass * sin(p.x * 1.3 - u.flow * 0.5 + n) + 0.085 * s.kick * exp(-pow((p.x - 0.5 * sin(n * 5.0)) * 1.6, 2.0)));
        // A snare lifts mist off the crests, a hat a glint along them.
        float over = p.y - crest; if (over > 0.0 && over < 0.12) c += pale * s.snare * (0.10 + 0.30 * near) * exp(-over * 38.0) * (0.35 + 1.3 * noise1(float2(p.x * 9.0 + n * 5.0, over * 30.0 - u.flow * 1.5)));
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
    r *= 1.0 - 0.13 * s.bass * sin(a * 6.28318 * 3.0 + u.flow * 0.7) * smoothstep(0.05, 0.5, r); float deep = 0.30 / r, t = u.flow * 0.32 + m.drive * 0.45, z = deep + t, twist = a + deep * 0.055 + u.flow * 0.008;
    // Seamless round the tunnel: the noise is read off a cylinder.
    float2 round = float2(cos(twist * 6.28318), sin(twist * 6.28318));
    float wall = layers<4>(round * 1.7 + float2(z * 0.55, -z * 0.35)), fine = layers<3>(round * 4.0 + float2(z * 1.2, z * 0.9) + 7.0);
    float fog = exp(-deep * 0.34), body = smoothstep(0.30, 0.72, wall);
    // The sound goes away down it: low notes at the foot, high ones overhead.
    float part = 0.5 + 0.5 * sin(twist * 6.2831853 + 0.9 * sin(deep * 0.5 + u.flow * 0.1)), gone = heard(s, clamp((deep - 0.3) * 0.16, 0.0, 3.8), 0.06 + 0.88 * part); gone = gone * gone * (1.4 - 0.4 * gone);
    float3 c = album(stops, wall * 5.0 + z * 0.12 + twist * 5.0, 0.54) * (0.10 + 0.75 * body * (0.6 + 0.8 * fine)) * fog;
    float n = 56.0, line = floor(twist * n), f = fract(twist * n) - 0.5, h = hash1(float2(line - n * floor(line / n), 3.0));
    float streak = step(0.62, h) * exp(-f * f * 30.0) * pow(fract(z * (0.10 + 0.12 * h) + h * 9.0), 5.0) * smoothstep(1.0, 0.90, fract(z * (0.10 + 0.12 * h) + h * 9.0)) * 1.5;
    c += mix(album(stops, h * 5.0, 0.80), float3(1.0), 0.12) * streak * fog * (0.55 + 3.2 * s.hat + 0.6 * m.treble);
    // The tune winds away down the wall as a ribbon of light; a snare lights whole staves of it.
    float2 note = tune(s, clamp((deep - 0.25) * 0.20, 0.0, 3.8)); float place = fract(0.12 + 0.62 * note.x + deep * 0.03 + u.flow * 0.01), off = abs(fract(a + 0.5 - place) - 0.5);
    c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.4) * note.y * exp(-pow(off * 26.0, 2.0)) * fog * 1.5 * smoothstep(0.05, 0.14, r);
    { float ray = a * 30.0, own = hash1(float2(floor(ray), 5.0)), f1 = fract(ray) - 0.5, lit_ = 0.0; for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x < 1.2) lit_ = max(lit_, e.y * step(0.66, fract(own * 9.0 + e.w * 5.0)) * smoothstep(0.0, 0.10, e.x) * exp(-e.x * 3.5)); } c += album(stops, 2.0, 0.85) * lit_ * exp(-f1 * f1 * 26.0) * fog * (0.5 + 0.9 * own) * smoothstep(0.05, 0.25, r); }
    for (int k = 0; k < 3; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float pulse = 0.30 / r - 0.25 - 5.0 * (1.0 - exp(-e.x * 1.5)); c += album(stops, 1.0, 0.8) * e.y * exp(-e.x * 1.6) * exp(-pulse * pulse * 5.0) * 0.8; }
    c *= 0.62 + 1.55 * gone * smoothstep(0.03, 0.12, r); c += album(stops, wall * 5.0 + z * 0.12 + twist * 5.0 + 0.6, 0.70) * gone * gone * fog * 0.22 * smoothstep(0.03, 0.14, r);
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
    float3 c = ground(stops, p) + mix(album(stops, 0.0, 0.32), album(stops, 1.0, 0.36), 0.5 + 0.9 * p.x) * 0.17 * exp(-r * r * 3.0) * (0.6 + 0.7 * m.bass);
    return finish(c, in.position, u);
}
static float3 fibonacci(uint n, float count) { float y = 1.0 - 2.0 * (float(n) + 0.5) / count, a = fract(float(n) * 0.61803398875) * 6.2831853; float r = sqrt(max(0.0, 1.0 - y * y)); return float3(cos(a) * r, y, sin(a) * r); }
static float3 aim(float seed, float k) { float a = fract(seed + k * 0.37) * 6.2831853, h = 0.75 * (fract(seed * 5.3 + k * 0.21) * 2.0 - 1.0); return normalize(float3(cos(a) * 0.8, h, 0.55 + 0.35 * sin(a))); }
VERT(wlPulseVertex, Dot) {
    const float count = 17000.0; float3 d = fibonacci(n, count), fixed_ = d;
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
    // Its colours lie round it like a globe's, and turn with it.
    o.ink = tint(stops, atan2(fixed_.z, fixed_.x) / 6.2831853 + fixed_.y * 0.22 + 0.06 * sin(fixed_.y * 7.0), 0.30 + 0.62 * high + 0.30 * ring) * (0.20 + 0.95 * front * front) * (0.65 + 0.6 * high + 0.7 * ring);
    o.size = tall(u) * (0.0036 + 0.0030 * high + 0.0022 * ring) * 4.4 / o.position.w * mix(0.65, 1.0, front); o.strength = mix(0.35, 1.0, front);
    return o;
}

// ---------------------------------------------------------------- ripple
// A dark pool set out in dots. Every hit drops into it, and the rings cross.
static float pool(float2 q, S s, Stops stops, thread float &lit, thread float3 &wash) {
    float h = 0.0; lit = 0.0; wash = 0.0;
    for (int k = 0; k < 24; k++) {
        float4 e = s.hits[k]; if (e.x > 4.2 || e.y <= 0.0) continue;
        float2 at = float2((fract(e.w * 17.3 + 0.13) - 0.5) * (e.z < 0.5 ? 3.4 : 6.0), -0.4 - (fract(e.w * 7.9) - 0.5) * (e.z < 0.5 ? 2.2 : 3.6));
        float speed = 1.15, wide = e.z < 0.5 ? 0.13 : e.z < 1.5 ? 0.075 : 0.032, high = (e.z < 0.5 ? 0.26 : e.z < 1.5 ? 0.13 : 0.050) * e.y;
        float r = length(q - at), front = (r - e.x * speed) / wide; if (front > 3.5) continue;
        float fade = exp(-e.x * (e.z < 0.5 ? 0.85 : e.z < 1.5 ? 1.2 : 2.6)) / sqrt(0.5 + r * 1.4);
        // The crest, and the smaller ones that follow it in.
        float wave = exp(-front * front) + 0.62 * exp(-pow(front + 3.0, 2.0) * 0.8) + 0.34 * exp(-pow(front + 5.8, 2.0) * 0.7) - 0.42 * exp(-pow(front + 1.5, 2.0));
        float glow = max(0.0, wave) * fade * e.y * (e.z < 0.5 ? 1.5 : e.z < 1.5 ? 1.15 : 0.8); h += wave * high * fade; lit += glow; wash += album(stops, floor(e.w * 5.0) + 0.05, 0.76) * glow;
    }
    return h;
}
FRAG(wlRippleGround, WLSceneVertex) { float2 p = at2(in.position, u); return finish(ground(stops, p) * 0.75 + mix(album(stops, 0.0, 0.34), album(stops, 1.0, 0.34), 0.5 + 0.8 * p.x) * (0.05 + 0.10 * s.pad) * smoothstep(0.0, 0.5, p.y), in.position, u); }
VERT(wlRippleVertex, Dot) {
    const uint across = 250; float2 g = float2(float(n % across), float(n / across));
    float2 q = float2((g.x / 249.0 - 0.5) * 9.6, 2.0 - g.y / 169.0 * 6.6);
    float lit; float3 wash; float h = pool(q, s, stops, lit, wash);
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
    o.ink = (tint(stops, 0.5 + q.x * 0.085 + q.y * 0.045, 0.46 + 0.36 * min(1.0, up)) * (1.45 + 0.8 * swell) + wash * 1.25 + mix(album(stops, 1.0, 0.92), float3(1.0), 0.3) * wake * 0.55 + album(stops, 4.0, 0.82) * leap * 2.2 + float3(1.1 * glint(s, hash1(g), 0.035))) * fog;
    o.size = tall(u) * 0.0130 * (0.62 + 0.80 * min(1.0, up)) * 1.75 / near; o.strength = smoothstep(4.8, 3.3, abs(q.x)) * smoothstep(-4.6, -3.0, q.y); return o;
}

// ---------------------------------------------------------------- ridges
// The last seconds of sound as country: a new ridge rises in front of you
// with every moment and goes away towards the horizon.
static float3 ridgeSky(float2 p, Stops stops, M m) { float up = p.y - 0.10; return mix(album(stops, 3.0, 0.20) * 0.20, album(stops, 2.0, 0.26) * 0.26, smoothstep(0.55, 0.05, up)) + mix(album(stops, 0.0, 0.46), album(stops, 1.0, 0.50), 0.5 + 0.9 * p.x) * 0.42 * exp(-max(0.0, up) * 7.5) * (0.6 + 0.5 * m.level); }
struct Land { float4 position [[position]]; float3 at; float row, high, x; };
static float landAt(S s, float x, float ago) { float a = abs(x), band = 1.0 - a; float side = smoothstep(0.0, 0.62, a); float b = clamp(band * 1.04 - 0.02, 0.0, 1.0), v = 0.5 * heard(s, ago, b) + 0.25 * (heard(s, ago, b - 0.022) + heard(s, ago, b + 0.022)); return v * v * (1.3 - 0.4 * v) * (0.14 + 0.86 * side) * (1.0 - 0.45 * smoothstep(0.72, 1.0, a)); }
FRAG(wlRidgesGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = ridgeSky(p, stops, m) * (0.8 + 0.6 * s.pad);
    // The tune is written across the sky, now at the right.
    float wide = u.size.x / u.size.y, ago = (0.46 - p.x / wide) * 4.0; if (ago > 0.0 && ago < 3.8) { float2 note = tune(s, ago), next = tune(s, ago + 0.03); float y = 0.17 + 0.27 * note.x, slope = (next.x - note.x) * 0.27 / (0.03 * wide / 4.0), d = abs(p.y - y) / sqrt(1.0 + slope * slope), fade = note.y * smoothstep(3.8, 2.0, ago);
        c += (mix(album(stops, 1.0, 0.92), float3(1.0), 0.35) * smoothstep(0.0050, 0.0018, d) * 1.4) * fade; }
    return finish(c, in.position, u);
}
VERT(wlRidgesVertex, Land) {
    // `n` is a row of quads; the first is the nearest. The rows stay where
    // they are and the land runs through them: moving, their lines went past
    // thirteen a second, which is a flicker.
    const uint across = 160; uint k = v / 6, c6 = v % 6; float2 corner = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : 0.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : 0.0);
    float back = float(n) + corner.y, x = (float(k) + corner.x) / float(across) * 2.0 - 1.0, ago = back / rowRate;
    float h = landAt(s, x, ago) * 1.25 * (0.35 + 0.65 * smoothstep(0.0, 12.0, back));
    // A kick runs away down the valley as a step in the ground, the bass heaves the near of it, a snare cracks peaks up at the sides.
    for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; if (e.x > 2.0 || e.y <= 0.0) continue; float d = back - e.x * 2.0 * rowRate; h += 0.20 * e.y * exp(-d * d / 60.0) * exp(-e.x * 0.8); }
    h += 0.14 * s.bass * (0.5 + 0.5 * cos(x * 5.0)) * exp(-back * 0.03);
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 1.5 || e.y <= 0.0) continue; float at = (fract(e.w * 17.3) < 0.5 ? -1.0 : 1.0) * (0.45 + 0.45 * fract(e.w * 7.9)), row = 14.0 + 60.0 * fract(e.w * 31.0); h += 0.55 * e.y * exp(-pow((x - at) * 9.0, 2.0) - pow((back - row) / 10.0, 2.0)) * smoothstep(0.0, 0.16, e.x) * exp(-e.x * 3.2); }
    Land o; o.at = float3(x * (3.0 + back * 0.030), h, 2.55 - back * 0.068); o.row = back; o.high = h; o.x = x;
    Cam c = alive(look(float3(0.0, 1.10, 3.2), float3(0.0, 0.58, -2.0), 1.45, u), u, s, 0.6); o.position = seen(c, o.at); return o;
}
FRAG(wlRidgesFragment, Land) {
    float w = fwidth(in.row), line = 1.0 - smoothstep(0.0, 1.25, abs(fract(in.row / 2.0 + 0.5) - 0.5) * 2.0 / max(w, 1e-4) * 0.72); line = mix(line, 0.42, smoothstep(0.35, 1.1, w));
    float3 nx = normalize(cross(dfdx(in.at), dfdy(in.at))); if (nx.y < 0.0) nx = -nx;
    float light = clamp(dot(nx, normalize(float3(-0.4, 0.55, 0.5))), 0.0, 1.0), far = exp(-max(0.0, 0.6 - in.at.z) * 0.27);
    float high = clamp(in.high * 1.25, 0.0, 1.0); float hue = 0.04 + 0.86 * (1.0 - abs(in.x)); float3 ink = tint(stops, hue, 0.34 + 0.62 * high);
    float3 c = album(stops, hue * 5.0, 0.30 + 0.20 * high) * (0.08 + 0.26 * light) + ink * line * (0.42 + 0.95 * high + 2.2 * glint(s, hash1(float2(floor(in.x * 80.0), 3.0)), 0.10));
    float ran = 0.0; for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; float d = in.row - e.x * 2.0 * rowRate; ran += e.y * exp(-d * d / 24.0) * exp(-e.x * 0.8); } c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.4) * line * ran * 1.1;
    c = mix(ridgeSky(float2(at2(in.position, u).x, 0.10), stops, m), c, far); return finish(c, in.position, u);
}

// ---------------------------------------------------------------- blocks
// A floor of blocks in patches, each patch a colour of the album's and a part
// of the sound, and all of them melting into their neighbours as biomes do.
// The sound comes up in each and travels outwards. A kick rings out from the
// middle, a snare raises a mound, and the voice is a hill that moves by the
// note. All of it slowly: it is ground.
struct Block { float4 position [[position]]; float3 normal; float2 face; float high, under, own; float3 at, lab; };
constant int blockWide = 124, blockDeep = 116;
/// The patches about `q`: how much of each colour (OKLab) is here, and which
/// part of the sound (`w`). Neighbours, corners too, never share a colour.
static float4 biome(float2 q, Stops stops) {
    q += 9.0 * (float2(noise1(q * 0.055 + 3.0), noise1(q * 0.055 + 47.0)) - 0.5) + 3.0 * (float2(noise1(q * 0.17 + 9.0), noise1(q * 0.17 + 71.0)) - 0.5);
    float2 cell = floor(q / 23.0); float near = 1e3, d[9]; float4 mine[9]; int k = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++, k++) {
        float2 c = cell + float2(x, y), at = (c + 0.5 + 0.62 * (hash2(c + 19.0) - 0.5)) * 23.0; int colour = ((int(c.x) + 2 * int(c.y)) % 5 + 5) % 5;
        d[k] = length(q - at); near = min(near, d[k]); mine[k] = float4(stops[colour].xyz, clamp(length(at) / 62.0 + 0.34 * (hash1(c + 5.0) - 0.5), 0.0, 1.0));
    }
    float4 sum = 0.0; float all = 0.0, rich = 0.0; for (k = 0; k < 9; k++) { float w = exp(-(d[k] - near) * 0.42); sum += mine[k] * w; rich += length(mine[k].yz) * w; all += w; }
    sum /= all; rich /= all; sum.yz *= clamp(0.85 * rich / max(length(sum.yz), 1e-3), 1.0, 1.8); return sum;
}
static float2 onFloor(int2 g) { return float2(g) - float2(float(blockWide) * 0.5 - 0.5, float(blockDeep) * 0.5); }
static float blockHigh(int2 g, float part, S s) {
    float2 q = onFloor(g); float r = length(q * float2(0.86, 1.0)), lie = noise1(q * 0.115 + 13.0), v = heard(s, r * 0.050 + 0.10 * lie, part);
    float h = (0.42 + 0.95 * lie * lie) * pow(smoothstep(0.26, 1.08, v), 1.4) * (1.0 - 0.35 * smoothstep(14.0, 60.0, r)) + 0.16 * s.bass * exp(-r * r / 420.0);
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 2.8 || e.y <= 0.0) continue; float d = r - e.x * 23.0; h += 0.30 * e.y * exp(-d * d / 60.0) * smoothstep(0.0, 0.30, e.x) * exp(-e.x * 0.9); }
    // A snare is a mound that comes up somewhere and goes down again.
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 2.0 || e.y <= 0.0) continue; float2 at = (float2(fract(e.w * 17.3), fract(e.w * 7.9)) - 0.5) * float2(76.0, 52.0); h += 0.34 * e.y * exp(-dot(q - at, q - at) / 70.0) * smoothstep(0.0, 0.25, e.x) * exp(-e.x * 1.9); }
    float2 sung = q - float2(mix(-34.0, 34.0, s.pitch), 11.0); return h + 0.62 * s.vocal * exp(-dot(sung, sung) / 46.0);
}
VERT(wlBlocksVertex, Block) {
    int2 g = int2(int(n) % blockWide, int(n) / blockWide); float4 here = biome(onFloor(g), stops); float h = blockHigh(g, here.w, s) * 7.0 + 0.16 * hash1(float2(g));
    uint face = v / 6, c6 = v % 6; float2 f = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : -1.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : -1.0); float3 p, nrm;
    if (face == 0) { p = float3(f.x, 1.0, -f.y); nrm = float3(0, 1, 0); } else if (face == 1) { p = float3(f.x, f.y, 1.0); nrm = float3(0, 0, 1); }
    else { float side = face == 2 ? 1.0 : -1.0; p = float3(side, f.y, -f.x * side); nrm = float3(side, 0, 0); }
    float2 q = onFloor(g); float3 at = float3(q.x, 0, q.y), w = at + float3(p.x * 0.462, p.y > 0.0 ? h : -1.6, p.z * 0.462); w.xz = turn2(w.xz, 0.42); nrm.xz = turn2(nrm.xz, 0.42);
    Cam c = look(float3(0.0, 40.0, 36.0), float3(0.0, 0.0, 1.0), 2.2, u); c.focal *= 1.0 + 0.02 * s.kick; Block o; o.position = seen(c, w); o.normal = nrm; o.face = f; o.high = h / 7.0; o.at = w; o.lab = here.xyz; o.own = hash1(float2(g) + 3.0);
    // (Its neighbours lie in the same patch, or near enough.)
    float around = max(max(blockHigh(g + int2(1, 0), here.w, s), blockHigh(g + int2(-1, 0), here.w, s)), blockHigh(g + int2(0, 1), here.w, s)) * 7.0; o.under = clamp((around - w.y) * 0.5, 0.0, 1.0); return o;
}
FRAG(wlBlocksGround, WLSceneVertex) { return finish(ground(stops, at2(in.position, u)) * 0.5, in.position, u); }
FRAG(wlBlocksFragment, Block) {
    float light = max(0.0, dot(in.normal, normalize(float3(-0.45, 0.8, 0.42)))), high = clamp(in.high, 0.0, 1.0);
    float3 ink = mix(lit(in.lab, 0.36 + 0.44 * smoothstep(0.0, 0.85, high) + 0.045 * (in.own - 0.5)), float3(1.0), 0.22 * smoothstep(0.75, 1.0, high));
    if (in.normal.y > 0.5) ink += mix(lit(in.lab, 0.92), float3(1.0), 0.4) * 0.8 * glint(s, in.own, 0.035);
    float2 e = 1.0 - abs(in.face); float edge = in.normal.y > 0.5 ? smoothstep(0.10, 0.02, min(e.x, e.y)) : smoothstep(0.06, 0.0, e.x) * 0.5;
    float3 c = ink * (0.18 + 0.80 * light) * (1.0 - 0.62 * in.under) + ink * edge * 0.26 * light;
    c *= in.normal.y > 0.5 ? 1.0 : mix(0.25, 1.0, clamp(in.at.y * 0.45 + 0.35, 0.0, 1.0)); c *= 0.72 + 0.50 * high;
    float r = length(in.at.xz * float2(0.8, 1.0)); return finish(c * smoothstep(66.0, 26.0, r), in.position, u);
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
    // The voice draws a crest out of it, towards where the note is high or low.
    float v = -0.9 + 1.8 * s.pitch; float3 to = normalize(float3(sin(t * 0.45) * 0.8, v, cos(t * 0.45) * 0.8)); float near = max(0.0, dot(d, to)); h += s.vocal * (0.34 * pow(near, 14.0) + 0.16 * pow(near, 5.0));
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
/// A dark studio with long lamps, one in each of the album's colours.
static float3 studio(float3 r, Stops stops, M m, S s) {
    float3 c = album(stops, 3.0, 0.24) * 0.06 * (1.0 + r.y); float a = atan2(r.x, r.z);
    float top = smoothstep(0.62, 0.86, r.y) * smoothstep(0.9, 0.2, abs(r.x)), left = smoothstep(0.46, 0.18, abs(a + 1.35)) * smoothstep(0.75, 0.35, abs(r.y - 0.05)), right = smoothstep(0.36, 0.12, abs(a - 1.15)) * smoothstep(0.65, 0.3, abs(r.y - 0.1)), low = smoothstep(-0.40, -0.85, r.y), slip = smoothstep(0.20, 0.08, abs(a - 0.10 + 0.5 * r.y)) * smoothstep(0.55, 0.2, abs(r.y + 0.05));
    return c + mix(album(stops, 1.0, 0.9), float3(1.0), 0.35) * top * (1.3 + 0.7 * s.hat) + album(stops, 0.0, 0.70) * left * (1.3 + 0.6 * s.bass) + album(stops, 2.0, 0.70) * right * (1.0 + 0.9 * s.pad) + album(stops, 4.0, 0.62) * low * (0.7 + 0.8 * s.kick) + mix(album(stops, 3.0, 0.80), float3(1.0), 0.15) * slip * (0.5 + 1.0 * s.vocal);
}
FRAG(wlFerroGround, WLSceneVertex) { float2 p = at2(in.position, u); float r = length(p * float2(0.8, 1.0)); return finish(ground(stops, p) * 0.9 + mix(album(stops, 0.0, 0.36), album(stops, 2.0, 0.36), 0.5 + 0.9 * p.x) * (0.15 + 0.12 * s.bass) * exp(-r * r * 3.0), in.position, u); }
FRAG(wlFerroFragment, Bead) {
    float3 n = normalize(in.normal), v = normalize(in.facing), r = reflect(-v, n); float fresnel = 0.10 + 0.90 * pow(1.0 - max(0.0, dot(n, v)), 4.0);
    float3 c = studio(r, stops, m, s) * mix(0.34, 1.0, fresnel); return finish(c, in.position, u);
}

// ----------------------------------------------------------------- paper
// Sheets of cut paper, one on another. Bass opens the hollows and the rest
// of the sound moves the edges.
static float hollow(float2 p, S s, U u) {
    float h = 0.30 + 0.50 * noise1(p * 1.5 + float2(u.flow * 0.03, 3.0)) + 0.24 * noise1(p * 3.1 - u.flow * 0.04);
    for (int k = 0; k < 6; k++) { float f = float(k); float2 o = float2(1.55 * (fract(f * 0.618 + 0.17) - 0.5) + 0.10 * sin(u.flow * 0.11 + f), 0.86 * (fract(f * 0.414 + 0.31) - 0.5) + 0.06 * cos(u.flow * 0.13 + f * 2.0));
        float loud = mix(0.16, 0.74, crisp(bandAt(s, (f + 0.5) / 6.0))); float d = length((p - o) * float2(0.9, 1.1)); h -= (0.10 + 0.62 * loud) * exp(-d * d * (16.0 - 6.0 * loud)); }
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
// High up between towers at night, looking down on a road (a photograph:
// see THIRD_PARTY_NOTICES). Its windows are the photograph's own, and they are
// the visualiser: the tower on the right is lit floor over floor by the
// spectrum, low notes at its left and high at its right, the bass climbs the
// one on the left, and the far ones glimmer with the highs, all in patches of
// neon that drift over the city. The trails on the road are the photograph's too,
// as tangled as they are there, with light running through them both ways and a
// few wild ones across them: more and faster the fuller the music. (The owner,
// of clean lanes drawn in their place: "too basic and fake feeling i liked the
// chaotic bit".) A kick runs away down the road, and one bright rider is the
// voice. There is a breath of fog, and it rains a little.
constant float cityWide = 1.5;   // the photograph's shape
/// The road at height `y` of the picture (0 top): its left edge and its right.
static float2 roadAt(float y) {
    const float ys[10] = { 0.268, 0.30, 0.35, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 1.0 };
    const float ls[10] = { 0.5120, 0.4680, 0.4180, 0.3800, 0.3270, 0.2930, 0.2760, 0.2755, 0.2830, 0.2960 }, rs[10] = { 0.5180, 0.5155, 0.4900, 0.4630, 0.4240, 0.4070, 0.4030, 0.4080, 0.4210, 0.4400 };
    int k = 0; while (k < 8 && y > ys[k + 1]) k++;
    // (Through its points smoothly: a road has no corners.)
    int a = max(0, k - 1), d = min(9, k + 2); float t = clamp((y - ys[k]) / (ys[k + 1] - ys[k]), 0.0, 1.0), w = ys[k + 1] - ys[k], t2 = t * t, t3 = t2 * t;
    float2 p0 = float2(ls[k], rs[k]), p1 = float2(ls[k + 1], rs[k + 1]), m0 = (p1 - float2(ls[a], rs[a])) / (ys[k + 1] - ys[a]) * w, m1 = (float2(ls[d], rs[d]) - p0) / (ys[d] - ys[k]) * w;
    return (2.0 * t3 - 3.0 * t2 + 1.0) * p0 + (t3 - 2.0 * t2 + t) * m0 + (-2.0 * t3 + 3.0 * t2) * p1 + (t3 - t2) * m1;
}
/// As strong a colour as light can be.
static float3 vivid(float3 c) { float g = dot(c, float3(0.30, 0.55, 0.15)); return max(0.0, g + (c - g) * 1.75); }
/// How far down the road height `y` is, in widths of it (0 at the bottom).
static float down(float y) { return 3.83 * (1.0 - y) + 0.425 * (1.0 / max(0.030, y - 0.20) - 1.25); }
/// Neon in patches: which of the album's colours is at `p`, moving over the city.
static float3 neon(float2 p, Stops stops, U u, float light, float strong) {
    float w = noise1(p * float2(3.4, 2.6) + float2(u.flow * 0.045, 4.0)) * 0.65 + noise1(p * float2(7.5, 5.0) - float2(3.0, u.flow * 0.060)) * 0.35;
    float3 c = album(stops, w * 9.0 + u.flow * 0.035, light); return mix(c, vivid(c), strong);
}
/// Where `CityRoad` lies in the picture.
constant float4 cityRoad = float4(0.19, 0.22, 0.36, 0.78);
/// Light that runs along the road: how much of it is at `across` and `along`
/// now, `way` 1 for what comes and -1 for what goes. Nothing in it keeps step
/// with anything else, as in traffic.
static float running(float across, float along, float way, float t) {
    float a = noise1(float2(across * 17.0 + 3.0, along * 0.75 + way * t * 0.95)), b = noise1(float2(across * 43.0 + 40.0, along * 1.35 + way * t * 1.75)), c = noise1(float2(across * 90.0 + 90.0, along * 2.5 + way * t * 3.0));
    // (Mostly dark between: light that is everywhere is not seen to move.)
    return 2.3 * smoothstep(0.52, 0.92, a) + 1.9 * smoothstep(0.60, 0.95, b) + 1.2 * smoothstep(0.64, 0.95, c);
}
/// The traffic: the trails in the photograph, as tangled as they are (`shot`,
/// its colours there), and some that cut across them.
static float3 traffic(float3 shot, float along, float across, float inside, float px, Stops stops, U u, S s) {
    float full = s.info.z, t = u.flow, surge = 0.0; float3 c = 0.0;
    // A kick runs away down the road.
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 1.8 || e.y <= 0.0) continue; float d = (along + 0.3 - e.x * 5.0) / (0.45 + 0.6 * e.x); surge += e.y * exp(-d * d) * exp(-e.x * 1.1); }
    // White lamps come, red ones go, and what is orange is the road under its street lamps.
    shot *= shot; float white = min(shot.r, min(shot.g, shot.b)), red = max(0.0, shot.r - shot.g * 1.35), amber = max(0.0, min(shot.r, shot.g * 1.7) - shot.b * 1.25);
    float going = smoothstep(0.30, 0.44, across), part = heard(s, clamp(along, 0.0, 12.0) * 0.16, clamp(0.10 + 0.75 * across, 0.0, 1.0)), run = running(across, along, going > 0.5 ? -1.0 : 1.0, t);
    float lamp = white + 0.55 * red, lit_ = lamp * (0.030 + 0.045 * full + (0.35 + 1.1 * part) * run * (0.35 + 0.75 * full) + 0.9 * surge);
    float hue = noise1(float2(across * 7.0 + 5.0, along * 0.22 + t * 0.05)); float3 comes = mix(vivid(album(stops, 1.0 + 1.4 * hue, 0.84)), float3(1.0), 0.34), goes = vivid(album(stops, 2.7 + 2.4 * hue, 0.64));
    c += mix(comes, mix(goes, float3(1.0), 0.45 * smoothstep(0.25, 0.9, white)), going) * lit_ * 2.0 + goes * red * 0.8 * (0.05 + run * (0.35 + 0.7 * part) * (0.35 + 0.75 * full) + surge);
    c += mix(album(stops, 3.0, 0.62), album(stops, 1.0, 0.70), 0.4) * amber * (0.16 + 0.34 * s.pad + 0.20 * s.bass);
    // The wild ones: they change lanes, cross, swell and thin out, and some flicker.
    if (inside > 0.0) for (int k = 0; k < 16; k++) {
        float f = float(k), own = hash1(float2(f, 31.0)), other = hash1(float2(f, 57.0)), way = own < 0.45 ? 1.0 : -1.0, z = along + 0.6 * other;
        float lane = mix(0.02, 0.98, fract(own * 7.3)) + 0.085 * sin(z * (0.45 + 0.75 * other) + f * 2.1 + t * 0.10 * way) + 0.030 * sin(z * (1.5 + 0.9 * own) - f - t * 0.17);
        float wide = across - lane; if (abs(wide) > 0.09) continue;
        float at = z * (0.20 + 0.14 * other) + way * t * (0.26 + 0.26 * own) + own * 9.0, cell = floor(at), in_ = fract(at), car = hash1(float2(cell, f + 20.0)); if (way < 0.0) in_ = 1.0 - in_;
        float body = smoothstep(0.92 - 0.62 * full, 1.0 - 0.55 * full, car + 0.10) * smoothstep(0.0, 0.11, in_) * exp(-max(0.0, in_ - 0.09) * (2.4 + 4.0 * other)) * smoothstep(1.0, 0.7, in_) * (0.4 + 1.0 * car);
        float thin = max((0.0015 + 0.0036 * other * other) * (0.5 + 0.9 * noise1(float2(z * 1.8, f))) * (0.45 + 0.55 * smoothstep(0.02, 0.16, in_)), px * 0.70), pair = 0.006 + 0.012 * own, blink = own > 0.80 ? step(0.45, fract(z * 4.5)) : 1.0;
        float drawn = (exp(-pow((wide - pair) / thin, 2.0)) + 0.8 * exp(-pow((wide + pair) / thin, 2.0))) * min(1.0, 0.0030 / thin + 0.35), head = exp(-pow((in_ - 0.10) * 22.0, 2.0)) * (exp(-pow((wide - pair) / (thin * 1.7), 2.0)) + exp(-pow((wide + pair) / (thin * 1.7), 2.0)));
        float3 ink = way > 0.0 ? mix(vivid(album(stops, 1.0 + own * 2.0, 0.84)), float3(1.0), 0.35) : vivid(album(stops, 2.4 + 3.0 * other, 0.66));
        float loud = 0.55 + 1.5 * heard(s, clamp(along, 0.0, 12.0) * 0.16, fract(own * 3.7)) + 0.9 * surge; c += (ink * drawn * blink * body * 1.5 + mix(ink, float3(1.0), 0.6) * head * body * 1.1 + ink * body * exp(-wide * wide * 900.0) * 0.045) * loud * inside;
    }
    // The rider: the voice, weaving through them.
    if (inside > 0.0) { float2 note = tune(s, clamp(along * 0.30, 0.0, 3.5)); float lane = 0.50 + 0.70 * (note.x - 0.5) + 0.05 * sin(along * 0.9 - t * 0.6), at = 9.5 - fract(t * 0.10) * 10.5, d = along - at, tail = d > 0.0 ? exp(-d * 0.85) : exp(-d * d * 60.0), wide = across - lane; c += mix(album(stops, 1.0, 0.95), float3(1.0), 0.5) * s.vocal * tail * (2.4 * exp(-wide * wide / max(0.00007, px * px)) + 0.20 * exp(-wide * wide * 260.0)) * inside; }
    return c;
}
/// Fog at `q`, `deep` its layer (0 far, 1 near): how thick.
static float fogAt(float2 q, float deep, float t) {
    float2 p = q * mix(3.4, 1.5, deep) + float2(t * mix(0.030, 0.075, deep), t * 0.012 - deep * 7.0); float bend = noise1(p * 0.7 + t * 0.02);
    return smoothstep(0.34, 0.74, layers<3>(p + bend * 0.9));
}
fragment half4 wlLightTrails(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> photo [[texture(0)]], texture2d<float> windows [[texture(1)]], texture2d<float> trails [[texture(2)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), whole(filter::nearest, address::clamp_to_edge);
    float full = s.info.z, dot_ = 1.0 / (u.size.y * u.pixelScale.y);
    // The picture fills the screen, and leans in slowly.
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, fit = max(wide / cityWide, 1.0), near = 0.950 - 0.010 * s.bass + 0.022 * sin(u.time * 0.045);
    float2 uv = float2(p.x / cityWide, -p.y) / fit * near + 0.5 + float2(0.007 * sin(u.time * 0.061), 0.018 + 0.007 * cos(u.time * 0.083)), q = float2(uv.x * cityWide, uv.y);
    float seen = photo.sample(fine, uv).r, soft = photo.sample(fine, uv, level(3.0)).r, wash = photo.sample(fine, uv, level(5.2)).r, sky = photo.sample(fine, uv, level(6.6)).r; seen *= seen; soft *= soft; wash *= wash;
    float window = windows.sample(whole, uv).r, own = hash1(float2(window * 255.0, 3.0));
    // With its lights out.
    float dark = 0.055 * (1.0 - exp(-seen / 0.055)); float3 c = album(stops, 3.0, 0.42) * dark * 0.55 + ground(stops, p) * 0.08;
    // The road, and how far this is from it.
    float2 edge = roadAt(clamp(uv.y, 0.268, 1.0)); float span = max(1e-3, edge.y - edge.x), across = (uv.x - edge.x) / span; bool below = uv.y > 0.262;
    float out = below ? max(0.0, max(edge.x - uv.x, uv.x - edge.y)) : length((uv - float2(0.515, 0.268)) * float2(1.0, 0.8)), px = dot_ / (cityWide * span) * near / fit;
    float road = below ? smoothstep(-0.10, 0.0, across) * smoothstep(1.10, 1.0, across) : 0.0;
    // The windows. Which tower, and how high in it.
    float high = clamp((0.98 - uv.y) / 0.94, 0.0, 1.0), odd = own - 0.5;
    float right = smoothstep(0.518, 0.530, uv.x), left = smoothstep(0.250, 0.238, uv.x), far = (1.0 - right) * (1.0 - left);
    float column = floor((uv.x - 0.53) / 0.029) * 0.029 / 0.47, bar = 0.92 * bandAt(s, 0.03 + 0.92 * clamp(column, 0.0, 1.0)) + 0.10 * full + 0.15 * odd, up = smoothstep(-0.05, 0.10, bar - high * 0.96), top = exp(-pow((bar - high * 0.96) * 11.0, 2.0));
    float climb = heard(s, high * 1.5, 0.10 + 0.05 * odd), glimmer = heard(s, 0.7 * abs(uv.y - 0.27) + 0.25 * own, 0.55 + 0.42 * own);
    float on = right * (up * (0.62 + 0.30 * bar) + 0.55 * top) + left * (0.95 * climb * climb + 0.25 * smoothstep(0.55, 0.9, climb + 0.4 * odd)) + far * smoothstep(0.20, 0.85, glimmer + 0.35 * odd + 0.15 * full);
    // (Someone is always up.)
    float awake = step(0.86, fract(own * 5.0)) * (0.30 + 0.12 * sin(u.time * 0.4 + own * 40.0));
    float rise = 0.0; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 2.2 || e.y <= 0.0) continue; float d = out - 0.02 - e.x * 0.36; rise += e.y * exp(-d * d * 80.0) * exp(-e.x * 1.3); }
    float3 tone = neon(q, stops, u, 0.74, 1.0), glass = mix(tone, float3(1.0), 0.04 + 0.30 * step(0.90, fract(own * 7.0)) + 0.18 * top * right);
    float light = max(0.0, seen - 0.035), halo = max(0.0, soft - 0.02), lamp = 0.045 + awake + 1.45 * on + 0.55 * rise + 1.4 * glint(s, own, 0.07);
    c += glass * light * lamp * 3.5 + tone * halo * (0.04 + 0.3 * awake + 0.95 * on + 0.45 * rise) * 0.90;
    // Its dark rooms, floor over floor, for the spectrum to light as well.
    if (uv.x > 0.532 && uv.x < 0.915) { float2 g = float2((uv.x - 0.532) / 0.01450, uv.y / 0.0263), cell = floor(g), in_ = fract(g); float room = hash1(cell + 5.0), part = clamp((cell.x * 0.0145 + 0.004) / 0.47, 0.0, 1.0);
        float bar2 = 0.92 * bandAt(s, 0.03 + 0.92 * part) + 0.10 * full, up2 = smoothstep(-0.03, 0.07, bar2 - high * 0.96), top2 = exp(-pow((bar2 - high * 0.96) * 14.0, 2.0));
        // (Each is one of the photograph's own windows, at random.)
        const float4 real[12] = { float4(1193, 241, 32, 34), float4(1246, 243, 36, 38), float4(1331, 328, 34, 32), float4(1403, 252, 32, 30), float4(1241, 476, 34, 38), float4(1206, 922, 40, 34), float4(1322, 628, 34, 34), float4(1318, 592, 32, 28), float4(1350, 932, 40, 28), float4(1362, 786, 40, 30), float4(966, 266, 38, 26), float4(1046, 556, 32, 28) };
        float4 one = real[int(hash1(cell + 13.0) * 11.99)] / float4(1640, 1090, 1640, 1090); float2 size_ = float2(0.62 + 0.26 * hash1(cell + 9.0), 0.66 + 0.14 * room), at_ = (in_ - 0.5 - float2(0.10, 0.06) * (float2(room, hash1(cell + 21.0)) - 0.5)) / size_ + 0.5;
        if (all(at_ > 0.0) && all(at_ < 1.0)) { if (fract(room * 9.0) > 0.5) at_.x = 1.0 - at_.x; float pane = photo.sample(fine, one.xy + at_ * one.zw, level(0.0)).r; pane *= pane; float2 rim = smoothstep(0.0, 0.10, at_) * smoothstep(1.0, 0.90, at_);
            c += mix(tone, float3(1.0), 0.10 * step(0.8, fract(room * 5.0))) * pane * rim.x * rim.y * step(0.30, room) * smoothstep(0.10, 0.02, soft) * (0.02 + (0.55 + 1.5 * room * room) * up2 + 1.3 * top2) * smoothstep(0.532, 0.545, uv.x); } }
    // The sign on the roof, and tubes of neon up the edges of the towers as high as the tune.
    { float sign = smoothstep(0.918, 0.925, uv.x) * smoothstep(0.245, 0.225, uv.y) * smoothstep(0.085, 0.11, uv.y); c += vivid(album(stops, uv.x * 9.0 - uv.y * 6.0 + u.flow * 0.10, 0.70)) * sign * (0.10 + 0.75 * s.vocal * (0.6 + 0.4 * sin(uv.x * 60.0 - u.flow * 1.6))) * (0.35 + 1.6 * soft); }
    { const float3 tubes[5] = { float3(0.1990, -0.1, 1.1), float3(0.2455, 0.17, 1.1), float3(0.5262, 0.42, 0.93), float3(0.9205, -0.1, 0.24), float3(0.4995, 0.05, 0.20) }; for (int k = 0; k < 5; k++) {
        float3 t = tubes[k]; float d = abs(uv.x - t.x) * cityWide, ends = smoothstep(t.y, t.y + 0.015, uv.y) * smoothstep(t.z, t.z - 0.015, uv.y), reach = smoothstep(t.y - 0.10, t.y + 0.16, uv.y) * smoothstep(t.z + 0.10, t.z - 0.16, uv.y);
        float2 note = tune(s, 0.10 * float(k)); float level_ = smoothstep(-0.05, 0.10, 0.18 + 0.80 * note.x * note.y - (t.z - uv.y) / (t.z - t.y)), power = 0.10 + (0.30 + 0.75 * note.y) * level_ + 0.25 * s.bass;
        float3 ink = vivid(album(stops, float(k) + u.flow * 0.06 + uv.y * 0.8, 0.70)); float core = max(0.0011, 0.7 * dot_); c += (mix(ink, float3(1.0), 0.18) * exp(-d * d / (core * core)) * 1.5 * ends + ink * (0.20 * exp(-d * 95.0) + 0.07 * exp(-d * 20.0)) * reach) * power; } }
    // The road, with its traffic.
    { float2 on = (uv - cityRoad.xy) / cityRoad.zw; if (all(on > 0.0) && all(on < 1.0)) {
        float3 shot = trails.sample(fine, on).rgb, blur = trails.sample(fine, on, level(3.5)).rgb; c *= 1.0 - 0.85 * smoothstep(0.02, 0.25, max(shot.r, blur.r));
        // (The road that joins it from the left runs the other way about.)
        float joins = smoothstep(0.02, 0.05, edge.x - uv.x) * smoothstep(0.60, 0.54, uv.y + 0.35 * max(0.0, uv.x - 0.30)), a_ = mix(down(clamp(uv.y, 0.262, 1.0)), 2.0 + (uv.x - 0.24) * 16.0, joins), b_ = mix(across, 0.10 + (uv.y + (uv.x - 0.245) * 0.98 - 0.56) * 3.0, joins);
        float fade = smoothstep(0.266, 0.300, uv.y); c += traffic(shot, a_, b_, road * fade * (1.0 - joins), px, stops, u, s);
        blur *= blur; c += mix(vivid(album(stops, 1.3, 0.74)), vivid(album(stops, 3.4, 0.62)), smoothstep(0.30, 0.44, across)) * max(blur.r, blur.b) * (0.03 + 0.09 * full + 0.20 * s.kick + 0.10 * s.bass); } }
    // The traffic's light on what stands beside it.
    float3 spill = vivid(mix(album(stops, 1.0, 0.70), album(stops, 3.0, 0.62), smoothstep(edge.x, edge.y, uv.x))); float busy = 0.25 + 0.75 * full; c += spill * exp(-out * 22.0) * (1.0 - road) * (0.020 + 0.080 * s.bass + 0.06 * s.kick) * busy * (0.35 + 7.0 * dark);
    // Things that fly between the towers, on their own slow ways, blinking.
    for (int k = 0; k < 5; k++) { float f = float(k), t = u.time * (0.018 + 0.005 * f) + f * 0.37, go = fract(t), back = fmod(f, 2.0) < 0.5 ? 1.0 : -1.0; float2 at = float2(back > 0.0 ? go : 1.0 - go, 0.16 + 0.13 * f + 0.05 * sin(t * 9.0 + f)); at.x = 0.20 + at.x * 0.36; float2 d = (uv - at) * float2(cityWide, 1.0); float tail = d.x * back < 0.0 ? exp(d.x * back * 46.0) : 0.0, blink = 0.55 + 0.45 * sin(u.time * (2.0 + 0.4 * f) + f * 2.0); float thin = max(0.0016, 1.1 * dot_), ends = smoothstep(0.0, 0.08, go) * smoothstep(1.0, 0.92, go);
        c += vivid(album(stops, f * 1.3 + 0.4, 0.78)) * (exp(-dot(d, d) / (thin * thin * 2.0)) * (0.7 + 0.9 * blink) + 0.30 * tail * exp(-d.y * d.y / (thin * thin * 0.6))) * ends * (0.5 + 0.7 * s.pad); }
    // Fog, in two banks, thickest down in the street and far off, lit by what is under it.
    float3 pale = album(stops, 1.0, 0.72); float3 under = mix(neon(q * 0.35 + 2.0, stops, u, 0.62, 0.0), float3(dot(pale, float3(0.33))), 0.38) * (0.16 + 1.3 * sky * sky) * (0.55 + 0.6 * full + 0.5 * s.pad) + spill * exp(-out * 6.5) * (0.05 + 0.16 * busy * (0.4 + s.bass + 0.5 * s.kick));
    float street = exp(-pow((uv.x - 0.39) * 3.0, 2.0)); for (int k = 0; k < 2; k++) { float deep = float(k); float thick = fogAt(q, deep, u.time) * mix(0.30 + 0.55 * street * smoothstep(0.95, 0.15, uv.y), 0.26 + 0.40 * smoothstep(0.45, 1.05, uv.y), deep) * mix(1.10, 0.70, full); thick *= 0.42; c = c * (1.0 - 0.55 * min(1.0, thick)) + under * thick * 0.80; }
    // A little rain, seen where there is light behind it.
    { float lit_ = clamp(dot(c, float3(0.4)) * 1.6, 0.0, 1.0), drops = 0.0; for (int k = 0; k < 2; k++) { float f = float(k); float2 g = float2(p.x + p.y * 0.10, p.y) * float2(150.0 - 50.0 * f, 5.5 - 1.8 * f); g.y += u.time * (9.0 + 3.0 * f); float line = floor(g.x), h = hash1(float2(line, f + 2.0)); g.y += h * 31.0; float2 in_ = float2(fract(g.x) - 0.5, fract(g.y)); float there = step(0.86, hash1(float2(line, floor(g.y) + 7.0 * f))); drops += there * exp(-in_.x * in_.x * 26.0) * smoothstep(0.0, 0.25, in_.y) * smoothstep(0.75, 0.30, in_.y); } c += (0.012 + 0.11 * lit_) * drops * mix(float3(0.7), tone, 0.5); }
    c *= 1.0 - 0.40 * dot(p, p) / (0.25 * (wide * wide + 1.0)); return finish(c, in.position, u);
}

// ------------------------------------------------------------- jellyfish
// Down in the dark. They swim by themselves, music or none: each goes its own
// slow way through the water, squeezes, surges and glides, and its arms come
// after it. Each is an instrument too. When that plays it swims harder and
// lights up, and the light runs down its arms and into the water round it.
struct Jelly { float4 position [[position]]; float3 at, normal, facing; float2 on; float who, glow; };
struct Swimmer { float3 at, axis; float size, play, stroke; };
/// The time they live by: their own, and a little of the music's.
static float seaTime(U u, S s) { return 0.70 * u.time + 0.45 * s.info.w; }
/// Strokes a second: the small ones are quick.
static float strokes(int i) { const float all[7] = { 0.30, 0.40, 0.36, 0.55, 0.60, 0.27, 0.66 }; return all[i]; }
/// Where jellyfish `i` is `t` into its way round, before its strokes.
static float3 wayOf(int i, float t) {
    const float3 mid[7] = { float3(-0.35, -0.05, 0.0), float3(-1.70, 0.10, -0.9), float3(1.55, -0.10, 0.4), float3(-2.3, -0.55, -2.3), float3(2.5, 0.35, -1.9), float3(0.5, 0.60, -3.1), float3(0.9, -0.95, -2.7) }, wide[7] = { float3(1.55, 0.62, 0.20), float3(1.45, 0.75, 0.25), float3(1.40, 0.70, 0.25), float3(2.2, 1.05, 0.2), float3(1.9, 1.0, 0.2), float3(2.7, 0.75, 0.2), float3(2.9, 1.0, 0.2) };
    float f = float(i), pace = 0.105 + 0.018 * fract(f * 0.618); return mid[i] + wide[i] * float3(sin(t * pace + f * 2.4), sin(t * pace * 1.37 + f * 1.1 + 0.6), sin(t * pace * 0.8 + f));
}
/// How far closed the bell is at `down` its side: it closes from the top.
static float closing(int i, float t, float down) { float c = 0.5 + 0.5 * cos(6.2831853 * (t * strokes(i) + float(i) * 0.37 - 0.20 - 0.10 * down)); return c * c * (0.35 + 0.65 * c); }
static float playing(int i, M m, S s) { const float all[7] = { 0.65 * s.bass + 0.35 * s.kick, 0.75 * m.mid + 0.25 * s.snare, s.vocal, m.treble, m.treble, s.pad, 0.5 * (m.mid + m.treble) }; return clamp(all[i], 0.0, 1.0); }
static Swimmer swimmer(int i, float t, M m, S s) {
    const float sizes[7] = { 0.66, 0.42, 0.46, 0.25, 0.25, 0.58, 0.21 }; Swimmer w; w.size = sizes[i]; w.play = playing(i, m, s);
    // It surges as it closes and glides as it opens, further when it plays.
    float beat = strokes(i), push = (0.60 + 0.35 * w.play) * sin(6.2831853 * (t * beat + float(i) * 0.37 - 0.32)) / (6.2831853 * beat), at = t + push;
    w.at = wayOf(i, at); float3 on = wayOf(i, at + 0.6) - w.at; w.at.y += 0.05 * sin(6.2831853 * (t * beat + float(i) * 0.37 - 0.36)) * (1.0 + 1.2 * w.play); if (i == 2) w.at.y += 0.34 * (s.pitch - 0.5);
    // Its crown leans the way it goes, and mostly up.
    w.axis = normalize(float3(0.0, 0.62, 0.0) + on * float3(3.6, 2.4, 2.0)); w.stroke = 0.17 + 0.27 * w.play; return w;
}
/// `p`, given for a jellyfish that stands upright, for one that leans.
static float3 leaned(float3 p, float3 axis) { float3 side = normalize(cross(axis, float3(0.0, 0.0, 1.0))), front = cross(side, axis); return side * p.x + axis * p.y + front * p.z; }
static float3 bell(int i, Swimmer w, float a, float down, float t) {
    float shut = w.stroke * closing(i, t, down), r = sin(min(1.0, down * 1.06) * 1.70) * (1.0 - 1.25 * shut * down * down + 0.05 * down), lobes = 1.0 + 0.045 * cos(a * 8.0) * smoothstep(0.6, 1.0, down);
    float y = cos(down * 1.62) * (0.80 + 0.50 * shut) - 0.05 * smoothstep(0.82, 1.0, down) * sin(t * 1.4 + a * 2.0); return float3(cos(a) * r * lobes, y, sin(a) * r * lobes);
}
static Cam deepCam(U u, S s) { return look(float3(0.12 * sin(u.time * 0.05), 0.15 + 0.08 * sin(u.time * 0.07), 5.2), float3(0.0), 1.9, u); }
static float3 jellyInk(float who, Stops stops) { return album(stops, who < 0.5 ? 0.0 : who < 1.5 ? 2.0 : who < 2.5 ? 1.0 : who < 3.5 ? 4.0 : who < 4.5 ? 3.0 : who < 5.5 ? 4.0 : 2.0, who < 2.5 && who > 1.5 ? 0.76 : 0.70); }
FRAG(wlJellyGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = mix(album(stops, 3.0, 0.18) * 0.16, mix(album(stops, 0.0, 0.34), album(stops, 2.0, 0.34), 0.5 + 0.8 * p.x) * 0.32, smoothstep(-0.55, 0.60, p.y)); float x = p.x + (0.6 - p.y) * 0.24; float rays = smoothstep(0.42, 0.86, layers<3>(float2(x * 2.4 + u.time * 0.012, u.time * 0.03))) * smoothstep(-0.45, 0.6, p.y);
    c += album(stops, 1.0, 0.72) * rays * (0.05 + 0.20 * s.pad);
    // The water takes a little of each one's light.
    float t = seaTime(u, s); Cam cam = deepCam(u, s); for (int i = 0; i < 7; i++) { Swimmer w = swimmer(i, t, m, s); float4 q = seen(cam, w.at - w.axis * w.size * 0.3); float2 on = q.xy / q.w * 0.5 * float2(u.size.x / u.size.y, 1.0); float d = length(p - on) * q.w / (w.size * 5.2); c += jellyInk(float(i), stops) * w.play * w.play * 0.085 * exp(-d * d * 3.2) * exp(-max(0.0, q.w - 5.2) * 0.24); }
    return finish(c, in.position, u);
}
VERT(wlJellyVertex, Jelly) {
    // Furthest first: they are seen through.
    int order[7] = { 5, 6, 3, 4, 1, 0, 2 }; int i = order[n / 20]; float strip = float(n % 20), a = float(v / 2) / 56.0 * 6.2831853, down = (strip + float(v & 1)) / 20.0, t = seaTime(u, s); Swimmer w = swimmer(i, t, m, s);
    float3 p = bell(i, w, a, down, t), side = bell(i, w, a + 0.03, down, t) - p, under = bell(i, w, a, down + 0.02, t) - p, nrm = normalize(cross(side, under)); if (dot(nrm, float3(p.x, 0.3, p.z)) < 0.0) nrm = -nrm; p = leaned(p, w.axis) * w.size + w.at; nrm = leaned(nrm, w.axis);
    Cam c = deepCam(u, s); Jelly o; o.position = seen(c, p); o.at = p; o.normal = nrm; o.facing = normalize(c.eye - p); o.on = float2(a, down); o.who = float(i); o.glow = w.play; return o;
}
FRAG(wlJellyFragment, Jelly) {
    float rim = pow(1.0 - abs(dot(normalize(in.normal), normalize(in.facing))), 2.2), veins = pow(0.5 + 0.5 * cos(in.on.x * 16.0), 14.0) * smoothstep(0.1, 0.5, in.on.y), heart = exp(-pow((in.on.y - 0.42) * 5.0, 2.0)) * (0.5 + 0.5 * cos(in.on.x * 4.0)); float far = exp(-max(0.0, in.position.w - 5.2) * 0.24), hem = smoothstep(0.86, 1.0, in.on.y), lit_ = in.glow * in.glow;
    // Light goes round it from the crown to the hem as it plays.
    float band = exp(-pow((in.on.y - fract(u.time * 0.22 + in.who * 0.3) * 1.5 + 0.25) * 4.5, 2.0));
    float3 ink = jellyInk(in.who, stops), c = ink * (0.09 + 0.62 * rim + 0.20 * veins + 0.45 * hem) * (0.42 + 0.95 * lit_) + ink * heart * (0.10 + 0.85 * lit_) + mix(ink, float3(1.0), 0.25) * band * lit_ * (0.12 + 0.45 * veins); c *= far;
    half4 o = finish(c, in.position, u); float al = clamp(0.10 + 0.55 * rim + 0.18 * hem + 0.15 * lit_ * heart, 0.0, 0.8) * far; return half4(o.rgb, half(al * 0.55));
}
VERT(wlJellyArms, Jelly) {
    int order[7] = { 5, 6, 3, 4, 1, 0, 2 }; int i = order[n / 14], arm = int(n % 14); float f = float(arm), along = float(v / 2) / 47.0, side = float(v & 1) * 2.0 - 1.0; bool frill = arm >= 10; float a = f * (frill ? 1.57 : 0.628) + 0.3, t = seaTime(u, s);
    // Each part of an arm is where the bell was a moment ago.
    Swimmer w = swimmer(i, t, m, s), was = swimmer(i, t - along * (frill ? 1.0 : 1.9), m, s); float3 top = frill ? float3(cos(a) * 0.18, 0.15, sin(a) * 0.18) : bell(i, w, a, 0.97, t);
    float x = frill ? 0.12 + 0.10 * (f - 10.0) : 0.16 + 0.08 * f, light = heard(s, along * 1.5, x), reach = (frill ? 1.6 : 2.9) * along; light = light * light * (0.35 + 0.65 * w.play);
    float wave = along * (0.17 * sin(t * 0.9 - along * 4.4 + f * 1.3) + 0.10 * closing(i, t - along * 1.5, 1.0) + 0.10 * w.play * sin(t * 1.7 - along * 7.0 + f * 2.1));
    float3 hang = normalize(-was.axis + float3(0.0, -0.55, 0.0)), p = leaned(float3(top.x * (1.0 - 0.5 * along), top.y, top.z * (1.0 - 0.5 * along)), w.axis) * w.size + mix(w.at, was.at, along * 0.85) + hang * reach * w.size + float3(wave, 0.0, wave * cos(f)) * w.size;
    float broad = (frill ? 0.075 * (1.0 - along) * (1.0 + 0.6 * sin(along * 24.0 - t * 2.0)) : 0.012 * (1.0 - 0.7 * along)) * (1.0 + 0.9 * light); p.x += side * broad * w.size;
    Cam c = deepCam(u, s); Jelly o; o.position = seen(c, p); o.at = p; o.normal = float3(0, 0, 1); o.facing = float3(0, 0, 1); o.on = float2(side, along); o.who = float(i); o.glow = light; return o;
}
FRAG(wlJellyArmsFragment, Jelly) { float far = exp(-max(0.0, in.position.w - 5.2) * 0.24), al = (1.0 - in.on.y) * (0.26 + 0.9 * in.glow) * far; half4 o = finish(jellyInk(in.who, stops) * (0.38 + 1.9 * in.glow) * far, in.position, u); al = clamp(al, 0.0, 0.88); return half4(o.rgb * half(al), half(al * 0.8)); }

// ----------------------------------------------------------------- flock
// Starlings at dusk, thousands of them. The music is the wind they turn on.
struct Bird { float4 at, way; };
static float3 airflow(float3 p, float t) { return float3(noise1(p.yz * 0.9 + float2(t, 3.0)) - noise1(p.zy * 0.9 + float2(5.0, -t)), noise1(p.zx * 0.9 + float2(-t, 11.0)) - noise1(p.xz * 0.9 + float2(2.0, t)), noise1(p.xy * 0.9 + float2(t, 17.0)) - noise1(p.yx * 0.9 + float2(-t, 7.0))); }
kernel void wlFlockStep(device Bird *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= 26000) return; Bird b = all[n]; float2 h = hash2(float2(float(n % 991), float(n / 991))), k = hash2(h * 91.0 + 3.0); float t = s.info.w;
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
    float2 p = at2(in.position, u); float up = clamp(p.y + 0.5, 0.0, 1.0); float3 low = mix(album(stops, 1.0, 0.80), float3(1.0), 0.10), mid = album(stops, 0.0, 0.60), high = album(stops, 2.0, 0.40), c = mix(mix(low * 0.80, mid * 0.66, smoothstep(0.12, 0.55, up)), high * 0.52, smoothstep(0.50, 1.0, up)); float2 sun = p - float2(-0.42 + 0.0, -0.20); c += mix(low, float3(1.0), 0.5) * (0.42 + 0.35 * s.pad) * exp(-length(sun) * 3.4) + mix(low, float3(1.0), 0.6) * 0.9 * smoothstep(0.066, 0.058, length(sun));
    float cloud = layers<4>(float2(p.x * 1.4 + u.flow * 0.02, p.y * 5.5 + 3.0)); c = mix(c, mix(low, album(stops, 4.0, 0.66), 0.7) * 0.75, 0.55 * smoothstep(0.46, 0.78, cloud) * smoothstep(-0.35, 0.1, p.y));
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
